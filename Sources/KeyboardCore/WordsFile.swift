import Foundation

/// Reads and writes words files in the open `hex.words` format, version 1,
/// published by the Hex project (docs/words-file.md gives the source and what
/// TabForge does with each part). The reader is TabForge's own, written from
/// the format's public description. A file is untrusted input: nothing in it
/// is run, followed, logged or kept, and nothing is applied until the person
/// has reviewed it.
public enum WordsFile {
    public static let formatName = "hex.words"
    public static let fileExtension = "hexwords"
    public static let maximumBytes = 8 << 20
    public static let maximumDepth = 8
    public static let maximumTerms = 500
    public static let maximumTermLength = 64
    public static let maximumSpellings = 16
    public static let maximumWords = 8
    public static let maximumReplacements = 1_000
    public static let maximumHeardLength = 128
    public static let maximumWriteLength = 1_000

    /// Why a whole file was refused. Nothing from a refused file is kept.
    public enum Refusal: String, Error, Sendable {
        case tooLarge, notUTF8, empty, tooDeep, duplicateKey, notJSON, notAnObject, notHexWords, badVersion

        public var message: String {
            switch self {
            case .tooLarge: "That file is larger than 8 MB, so it was not opened."
            case .notUTF8: "That file is not UTF-8 text."
            case .empty: "That file is empty."
            case .tooDeep, .duplicateKey, .notJSON, .notAnObject: "That file is not a valid words file."
            case .notHexWords: "That file is a different kind of file, not a words file."
            case .badVersion: "That words file does not say which version it is."
            }
        }
    }

    public enum SkipReason: String, Sendable {
        case badPart, badEntry, badField, unknownField, hiddenCharacters, noLetters, tooLong, tooManyWords
        case duplicate, sameAsTerm, overLimit

        /// Why an entry was left out, in plain words.
        public var message: String {
            switch self {
            case .badPart, .badEntry, .badField: "Not in the expected form"
            case .unknownField: "A field TabForge does not know"
            case .hiddenCharacters: "Contains hidden characters"
            case .noLetters: "Has no letters or digits"
            case .tooLong: "Too long"
            case .tooManyWords: "Too many words"
            case .duplicate: "Listed more than once"
            case .sameAsTerm: "The same as its word"
            case .overLimit: "More entries than the format allows"
            }
        }
    }

    public struct Skipped: Equatable, Sendable {
        public var path: String
        public var reason: SkipReason
    }

    public struct Term: Equatable, Sendable {
        public var term: String
        public var soundsLike: [String] = []
    }

    public struct Replacement: Equatable, Sendable {
        public var heard: String
        public var write: String
        public var learned = false
    }

    public struct Contents: Equatable, Sendable {
        public var version = 1
        public var isNewerVersion: Bool { version > 1 }
        /// The file's own claim about what wrote it. Shown, never trusted.
        public var madeByApp: String?
        public var madeByVersion: String?
        public var vocabulary: [Term] = []
        public var replacements: [Replacement] = []
        public var skipped: [Skipped] = []
    }

    // MARK: Cleaning

    private static let whitespace: Set<UInt32> = Set(
        Array(0x9...0xD) + [0x20, 0x85, 0xA0, 0x1680] + Array(0x2000...0x200A) + [0x2028, 0x2029, 0x202F, 0x205F, 0x3000])

    private static func isHidden(_ value: UInt32, allowLineAndTab: Bool) -> Bool {
        switch value {
        case 0x9, 0xA: !allowLineAndTab
        case 0x0...0x1F, 0x7F...0x9F: true
        case 0xAD, 0x61C, 0x180E, 0x200B, 0x200E, 0x200F: true
        case 0x202A...0x202E, 0x2066...0x2069, 0x2060...0x2064, 0xFEFF, 0xFFF9...0xFFFB: true
        default: false
        }
    }

    /// Composes the text and, unless `keepSpaces`, turns each run of white
    /// space into one space and trims the ends.
    static func clean(_ text: String, keepSpaces: Bool = false) -> String {
        let composed = text.precomposedStringWithCanonicalMapping
        if keepSpaces {
            return composed.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        }
        var result = String.UnicodeScalarView(), pending = false
        for scalar in composed.unicodeScalars {
            if whitespace.contains(scalar.value) { pending = !result.isEmpty; continue }
            if pending { result.append(" "); pending = false }
            result.append(scalar)
        }
        return String(result)
    }

    static func hasHidden(_ text: String, allowLineAndTab: Bool = false) -> Bool {
        text.unicodeScalars.contains { isHidden($0.value, allowLineAndTab: allowLineAndTab) }
    }

    static func hasLetterOrDigit(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            switch scalar.properties.generalCategory {
            case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter,
                 .decimalNumber, .letterNumber, .otherNumber: true
            default: false
            }
        }
    }

    static func wordCount(_ cleaned: String) -> Int { cleaned.isEmpty ? 0 : cleaned.split(separator: " ", omittingEmptySubsequences: false).count }

    /// What two strings are compared by: cleaned, lowercased, final sigma folded.
    public static func key(_ text: String) -> String {
        clean(text).lowercased().replacingOccurrences(of: "\u{3C2}", with: "\u{3C3}")
    }

    // MARK: Reading

    public static func read(_ data: Data) -> Result<Contents, Refusal> {
        guard data.count <= maximumBytes else { return .failure(.tooLarge) }
        var bytes = [UInt8](data)
        if bytes.starts(with: [0xEF, 0xBB, 0xBF]) { bytes.removeFirst(3) }
        guard String(validating: bytes, as: UTF8.self) != nil else { return .failure(.notUTF8) }
        guard bytes.contains(where: { $0 != 0x20 && $0 != 0x9 && $0 != 0xA && $0 != 0xD }) else { return .failure(.empty) }
        var parser = StrictJSON(bytes: bytes)
        let document: StrictJSON.Value
        do { document = try parser.document() } catch {
            switch error {
            case StrictJSON.Failure.tooDeep: return .failure(.tooDeep)
            case StrictJSON.Failure.duplicateKey: return .failure(.duplicateKey)
            default: return .failure(.notJSON)
            }
        }
        guard case .object(let top) = document else { return .failure(.notAnObject) }
        func member(_ name: String) -> StrictJSON.Value? { top.first { $0.0 == name }?.1 }
        guard case .string(let format)? = member("format"), format == formatName else { return .failure(.notHexWords) }
        guard case .number(let number)? = member("version"), number >= 1, number == number.rounded(), number < 1e9 else {
            return .failure(.badVersion)
        }
        var contents = Contents(version: Int(number))
        for (name, _) in top where !["format", "version", "madeBy", "vocabulary", "replacements"].contains(name) {
            contents.skipped.append(Skipped(path: name, reason: .unknownField))
        }
        if let madeBy = member("madeBy") {
            if case .object(let fields) = madeBy {
                for (name, value) in fields {
                    let limit = name == "app" ? 64 : name == "version" ? 32 : 0
                    guard limit > 0 else { contents.skipped.append(Skipped(path: "madeBy.\(name)", reason: .unknownField)); continue }
                    guard case .string(let raw) = value else { contents.skipped.append(Skipped(path: "madeBy.\(name)", reason: .badField)); continue }
                    let text = clean(raw)
                    guard !text.isEmpty, text.unicodeScalars.count <= limit, !hasHidden(text) else {
                        contents.skipped.append(Skipped(path: "madeBy.\(name)", reason: .badField)); continue
                    }
                    if name == "app" { contents.madeByApp = text } else { contents.madeByVersion = text }
                }
            } else {
                contents.skipped.append(Skipped(path: "madeBy", reason: .badField))
            }
        }
        if let vocabulary = member("vocabulary") {
            if case .array(let entries) = vocabulary { readVocabulary(entries, into: &contents) }
            else { contents.skipped.append(Skipped(path: "vocabulary", reason: .badPart)) }
        }
        if let replacements = member("replacements") {
            if case .array(let entries) = replacements { readReplacements(entries, into: &contents) }
            else { contents.skipped.append(Skipped(path: "replacements", reason: .badPart)) }
        }
        return .success(contents)
    }

    private static func readVocabulary(_ entries: [StrictJSON.Value], into contents: inout Contents) {
        var keys = Set<String>()
        for (index, entry) in entries.enumerated() {
            let path = "vocabulary[\(index)]"
            func skip(_ reason: SkipReason) { contents.skipped.append(Skipped(path: path, reason: reason)) }
            if contents.vocabulary.count >= maximumTerms { skip(.overLimit); continue }
            guard case .object(let fields) = entry,
                  case .string(let raw)? = fields.first(where: { $0.0 == "term" })?.1 else { skip(.badEntry); continue }
            let term = clean(raw)
            if hasHidden(term) { skip(.hiddenCharacters); continue }
            if !hasLetterOrDigit(term) { skip(.noLetters); continue }
            if term.unicodeScalars.count > maximumTermLength { skip(.tooLong); continue }
            let termKey = key(term)
            guard keys.insert(termKey).inserted else { skip(.duplicate); continue }
            var accepted = Term(term: term)
            for (name, value) in fields where name != "term" {
                guard name == "soundsLike" else {
                    contents.skipped.append(Skipped(path: "\(path).\(name)", reason: .unknownField)); continue
                }
                guard case .array(let spellings) = value else {
                    contents.skipped.append(Skipped(path: "\(path).soundsLike", reason: .badField)); continue
                }
                var spellingKeys = Set<String>()
                for (position, spelling) in spellings.enumerated() {
                    let spellingPath = "\(path).soundsLike[\(position)]"
                    func skipSpelling(_ reason: SkipReason) { contents.skipped.append(Skipped(path: spellingPath, reason: reason)) }
                    if accepted.soundsLike.count >= maximumSpellings { skipSpelling(.overLimit); continue }
                    guard case .string(let rawSpelling) = spelling else { skipSpelling(.badEntry); continue }
                    let text = clean(rawSpelling)
                    if hasHidden(text) { skipSpelling(.hiddenCharacters); continue }
                    if !hasLetterOrDigit(text) { skipSpelling(.noLetters); continue }
                    if text.unicodeScalars.count > maximumTermLength { skipSpelling(.tooLong); continue }
                    if wordCount(text) > maximumWords { skipSpelling(.tooManyWords); continue }
                    let spellingKey = key(text)
                    if spellingKey == termKey { skipSpelling(.sameAsTerm); continue }
                    guard spellingKeys.insert(spellingKey).inserted else { skipSpelling(.duplicate); continue }
                    accepted.soundsLike.append(text)
                }
            }
            contents.vocabulary.append(accepted)
        }
    }

    private static func readReplacements(_ entries: [StrictJSON.Value], into contents: inout Contents) {
        var keys = Set<String>()
        for (index, entry) in entries.enumerated() {
            let path = "replacements[\(index)]"
            func skip(_ reason: SkipReason) { contents.skipped.append(Skipped(path: path, reason: reason)) }
            if contents.replacements.count >= maximumReplacements { skip(.overLimit); continue }
            guard case .object(let fields) = entry,
                  case .string(let rawHeard)? = fields.first(where: { $0.0 == "heard" })?.1,
                  case .string(let rawWrite)? = fields.first(where: { $0.0 == "write" })?.1 else { skip(.badEntry); continue }
            let heard = clean(rawHeard), write = clean(rawWrite, keepSpaces: true)
            if hasHidden(heard) || hasHidden(write, allowLineAndTab: true) { skip(.hiddenCharacters); continue }
            if !hasLetterOrDigit(heard) { skip(.noLetters); continue }
            if heard.unicodeScalars.count > maximumHeardLength || write.unicodeScalars.count > maximumWriteLength { skip(.tooLong); continue }
            if wordCount(heard) > maximumWords { skip(.tooManyWords); continue }
            guard keys.insert(key(heard)).inserted else { skip(.duplicate); continue }
            var accepted = Replacement(heard: heard, write: write)
            for (name, value) in fields where name != "heard" && name != "write" {
                guard name == "learned" else {
                    contents.skipped.append(Skipped(path: "\(path).\(name)", reason: .unknownField)); continue
                }
                if case .bool(let learned) = value { accepted.learned = learned }
                else { contents.skipped.append(Skipped(path: "\(path).learned", reason: .badField)) }
            }
            contents.replacements.append(accepted)
        }
    }

    /// One term per line, for plain text lists. Unusable lines are dropped.
    public static func readPlainText(_ text: String) -> [String] {
        var vocabulary = UserVocabulary()
        for line in text.split(whereSeparator: \.isNewline).prefix(4_000) {
            let term = clean(String(line))
            if !hasHidden(term), hasLetterOrDigit(term) { vocabulary.add(term) }
        }
        return vocabulary.terms
    }

    /// A plain list as file contents, so both kinds of file share one review.
    public static func contents(plainText text: String) -> Contents {
        Contents(vocabulary: readPlainText(text).map { Term(term: $0) })
    }

    /// A replacement typed by hand, cleaned and checked the way a file's
    /// entries are. Nil when it could not be written to a words file. The
    /// text to write may be empty, which removes the heard words.
    public static func replacement(heard: String, write: String) -> WordReplacement? {
        let heard = clean(heard), write = clean(write, keepSpaces: true)
        guard !hasHidden(heard), !hasHidden(write, allowLineAndTab: true), hasLetterOrDigit(heard),
              heard.unicodeScalars.count <= maximumHeardLength, write.unicodeScalars.count <= maximumWriteLength,
              wordCount(heard) <= maximumWords else { return nil }
        return WordReplacement(heard: heard, write: write)
    }

    // MARK: Writing

    /// A version 1 file holding the two lists. Entries a reader would skip are
    /// left out; `omitted` says how many.
    public static func write(vocabulary: [String], replacements: [WordReplacement], appVersion: String) -> (data: Data, omitted: Int) {
        var omitted = 0
        var termKeys = Set<String>(), terms: [[String: Any]] = []
        for raw in vocabulary {
            let term = clean(raw)
            guard terms.count < maximumTerms, !hasHidden(term), hasLetterOrDigit(term),
                  term.unicodeScalars.count <= maximumTermLength, termKeys.insert(key(term)).inserted else { omitted += 1; continue }
            terms.append(["term": term])
        }
        var heardKeys = Set<String>(), pairs: [[String: Any]] = []
        for raw in replacements {
            let heard = clean(raw.heard), write = clean(raw.write, keepSpaces: true)
            guard pairs.count < maximumReplacements, !hasHidden(heard), !hasHidden(write, allowLineAndTab: true),
                  hasLetterOrDigit(heard), heard.unicodeScalars.count <= maximumHeardLength,
                  write.unicodeScalars.count <= maximumWriteLength, wordCount(heard) <= maximumWords,
                  heardKeys.insert(key(heard)).inserted else { omitted += 1; continue }
            pairs.append(["heard": heard, "write": write])
        }
        let version = clean(appVersion)
        let object: [String: Any] = [
            "format": formatName, "version": 1,
            "madeBy": ["app": "TabForge", "version": version.isEmpty ? "0" : String(version.unicodeScalars.prefix(32))],
            "vocabulary": terms, "replacements": pairs
        ]
        let data = (try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])) ?? Data()
        return (data, omitted)
    }

    // MARK: Merging

    public struct Clash: Equatable, Sendable {
        public var heard: String
        public var mine: String
        public var theirs: String
    }

    public struct Merge: Equatable, Sendable {
        public var vocabulary: [String]
        public var replacements: [WordReplacement]
        public var addedTerms = 0
        public var addedReplacements = 0
        public var alreadyThere = 0
        public var clashes: [Clash] = []
        /// Entries that did not fit this device's lists.
        public var overLimit = 0

        public var changesAnything: Bool { addedTerms > 0 || addedReplacements > 0 }

        public var summary: String {
            var parts: [String] = []
            if addedTerms > 0 { parts.append("\(addedTerms) word\(addedTerms == 1 ? "" : "s")") }
            if addedReplacements > 0 { parts.append("\(addedReplacements) replacement\(addedReplacements == 1 ? "" : "s")") }
            guard !parts.isEmpty else { return "No new words in that file" }
            var line = "Added " + parts.joined(separator: " and ")
            if alreadyThere > 0 { line += " · \(alreadyThere) already there" }
            if !clashes.isEmpty { line += " · \(clashes.count) differ from yours" }
            return line
        }
    }

    /// Adds a file's entries to the person's lists. Nothing is removed. A
    /// term's alternate spellings become replacements that write the term.
    /// Where the file and the person replace the same words differently, the
    /// person's version stays unless `preferFile` is set.
    public static func merge(
        _ contents: Contents,
        vocabulary: [String],
        replacements: [WordReplacement],
        includeVocabulary: Bool = true,
        includeReplacements: Bool = true,
        preferFile: Bool = false
    ) -> Merge {
        var merge = Merge(vocabulary: vocabulary, replacements: replacements)
        if includeVocabulary {
            var existing = UserVocabulary(vocabulary)
            var keys = Set(existing.terms.map(key))
            for entry in contents.vocabulary {
                if keys.contains(key(entry.term)) { merge.alreadyThere += 1; continue }
                guard existing.add(entry.term) else { merge.overLimit += 1; continue }
                keys.insert(key(entry.term))
                merge.addedTerms += 1
            }
            merge.vocabulary = existing.terms
        }
        if includeReplacements {
            var incoming = contents.replacements.map { WordReplacement(heard: $0.heard, write: $0.write) }
            var seen = Set(incoming.map { key($0.heard) })
            for entry in contents.vocabulary {
                for spelling in entry.soundsLike where seen.insert(key(spelling)).inserted {
                    incoming.append(WordReplacement(heard: spelling, write: entry.term))
                }
            }
            var positions = Dictionary(merge.replacements.enumerated().map { (key($1.heard), $0) }, uniquingKeysWith: { first, _ in first })
            for entry in incoming {
                if let position = positions[key(entry.heard)] {
                    let mine = merge.replacements[position].write
                    if mine.precomposedStringWithCanonicalMapping == entry.write { merge.alreadyThere += 1; continue }
                    merge.clashes.append(Clash(heard: entry.heard, mine: mine, theirs: entry.write))
                    if preferFile { merge.replacements[position].write = entry.write }
                    continue
                }
                guard merge.replacements.count < maximumReplacements else { merge.overLimit += 1; continue }
                positions[key(entry.heard)] = merge.replacements.count
                merge.replacements.append(entry)
                merge.addedReplacements += 1
            }
        }
        return merge
    }

    /// Applies replacements to dictated text: each heard phrase is matched as
    /// whole words, ignoring case, and replaced literally.
    public static func apply(_ replacements: [WordReplacement], to text: String) -> String {
        var result = text
        for replacement in replacements {
            let heard = clean(replacement.heard)
            guard !heard.isEmpty else { continue }
            var searchStart = result.startIndex
            while searchStart < result.endIndex,
                  let range = result.range(of: heard, options: [.caseInsensitive], range: searchStart..<result.endIndex) {
                let before = range.lowerBound > result.startIndex ? result[result.index(before: range.lowerBound)] : " "
                let after = range.upperBound < result.endIndex ? result[range.upperBound] : " "
                guard !(before.isLetter || before.isNumber), !(after.isLetter || after.isNumber) else {
                    searchStart = result.index(after: range.lowerBound); continue
                }
                let offset = result.distance(from: result.startIndex, to: range.lowerBound)
                result.replaceSubrange(range, with: replacement.write)
                searchStart = result.index(result.startIndex, offsetBy: offset + replacement.write.count)
            }
        }
        return result
    }
}

/// A strict RFC 8259 reader that also refuses repeated keys and deep nesting,
/// which Foundation's parser accepts.
struct StrictJSON {
    enum Failure: Error { case tooDeep, duplicateKey, notJSON }
    indirect enum Value {
        case object([(String, Value)]), array([Value]), string(String), number(Double), bool(Bool), null
    }

    let bytes: [UInt8]
    private var index = 0

    init(bytes: [UInt8]) { self.bytes = bytes }

    mutating func document() throws -> Value {
        skipSpace()
        let value = try value(depth: 0)
        skipSpace()
        guard index == bytes.count else { throw Failure.notJSON }
        return value
    }

    private mutating func skipSpace() {
        while index < bytes.count, [0x20, 0x9, 0xA, 0xD].contains(bytes[index]) { index += 1 }
    }

    private mutating func expect(_ literal: String) throws {
        let expected = Array(literal.utf8)
        guard index + expected.count <= bytes.count, bytes[index..<(index + expected.count)].elementsEqual(expected) else { throw Failure.notJSON }
        index += expected.count
    }

    private mutating func value(depth: Int) throws -> Value {
        guard index < bytes.count else { throw Failure.notJSON }
        switch bytes[index] {
        case UInt8(ascii: "{"):
            guard depth < WordsFile.maximumDepth else { throw Failure.tooDeep }
            index += 1
            var members: [(String, Value)] = [], keys = Set<String>()
            skipSpace()
            if index < bytes.count, bytes[index] == UInt8(ascii: "}") { index += 1; return .object(members) }
            while true {
                skipSpace()
                guard index < bytes.count, bytes[index] == UInt8(ascii: "\"") else { throw Failure.notJSON }
                let key = try string()
                guard keys.insert(key).inserted else { throw Failure.duplicateKey }
                skipSpace()
                try expect(":")
                skipSpace()
                members.append((key, try value(depth: depth + 1)))
                skipSpace()
                guard index < bytes.count else { throw Failure.notJSON }
                if bytes[index] == UInt8(ascii: ",") { index += 1; continue }
                try expect("}")
                return .object(members)
            }
        case UInt8(ascii: "["):
            guard depth < WordsFile.maximumDepth else { throw Failure.tooDeep }
            index += 1
            var elements: [Value] = []
            skipSpace()
            if index < bytes.count, bytes[index] == UInt8(ascii: "]") { index += 1; return .array(elements) }
            while true {
                skipSpace()
                elements.append(try value(depth: depth + 1))
                skipSpace()
                guard index < bytes.count else { throw Failure.notJSON }
                if bytes[index] == UInt8(ascii: ",") { index += 1; continue }
                try expect("]")
                return .array(elements)
            }
        case UInt8(ascii: "\""): return .string(try string())
        case UInt8(ascii: "t"): try expect("true"); return .bool(true)
        case UInt8(ascii: "f"): try expect("false"); return .bool(false)
        case UInt8(ascii: "n"): try expect("null"); return .null
        default: return .number(try number())
        }
    }

    private mutating func number() throws -> Double {
        let start = index
        func digit(_ offset: Int) -> Bool { offset < bytes.count && bytes[offset] >= 48 && bytes[offset] <= 57 }
        if index < bytes.count, bytes[index] == UInt8(ascii: "-") { index += 1 }
        guard digit(index) else { throw Failure.notJSON }
        if bytes[index] == 48 { index += 1 } else { while digit(index) { index += 1 } }
        if index < bytes.count, bytes[index] == UInt8(ascii: ".") {
            index += 1
            guard digit(index) else { throw Failure.notJSON }
            while digit(index) { index += 1 }
        }
        if index < bytes.count, bytes[index] == UInt8(ascii: "e") || bytes[index] == UInt8(ascii: "E") {
            index += 1
            if index < bytes.count, bytes[index] == UInt8(ascii: "+") || bytes[index] == UInt8(ascii: "-") { index += 1 }
            guard digit(index) else { throw Failure.notJSON }
            while digit(index) { index += 1 }
        }
        guard let value = Double(String(decoding: bytes[start..<index], as: UTF8.self)), value.isFinite else { throw Failure.notJSON }
        return value
    }

    private mutating func hexUnit() throws -> UInt16 {
        guard index + 4 <= bytes.count,
              let value = UInt16(String(decoding: bytes[index..<(index + 4)], as: UTF8.self), radix: 16),
              bytes[index..<(index + 4)].allSatisfy({ Character(UnicodeScalar($0)).isHexDigit }) else { throw Failure.notJSON }
        index += 4
        return value
    }

    private mutating func string() throws -> String {
        index += 1
        var output: [UInt8] = []
        while index < bytes.count {
            let byte = bytes[index]
            index += 1
            switch byte {
            case UInt8(ascii: "\""):
                return String(decoding: output, as: UTF8.self)
            case 0..<0x20:
                throw Failure.notJSON
            case UInt8(ascii: "\\"):
                guard index < bytes.count else { throw Failure.notJSON }
                let escape = bytes[index]
                index += 1
                switch escape {
                case UInt8(ascii: "\""), UInt8(ascii: "\\"), UInt8(ascii: "/"): output.append(escape)
                case UInt8(ascii: "b"): output.append(0x8)
                case UInt8(ascii: "f"): output.append(0xC)
                case UInt8(ascii: "n"): output.append(0xA)
                case UInt8(ascii: "r"): output.append(0xD)
                case UInt8(ascii: "t"): output.append(0x9)
                case UInt8(ascii: "u"):
                    let first = try hexUnit()
                    var scalar = UInt32(first)
                    if (0xD800...0xDBFF).contains(first) {
                        guard index + 2 <= bytes.count, bytes[index] == UInt8(ascii: "\\"), bytes[index + 1] == UInt8(ascii: "u") else { throw Failure.notJSON }
                        index += 2
                        let second = try hexUnit()
                        guard (0xDC00...0xDFFF).contains(second) else { throw Failure.notJSON }
                        scalar = 0x10000 + ((UInt32(first) - 0xD800) << 10) + (UInt32(second) - 0xDC00)
                    } else if (0xDC00...0xDFFF).contains(first) {
                        throw Failure.notJSON
                    }
                    guard let unicode = UnicodeScalar(scalar) else { throw Failure.notJSON }
                    output.append(contentsOf: String(Character(unicode)).utf8)
                default: throw Failure.notJSON
                }
            default:
                output.append(byte)
            }
        }
        throw Failure.notJSON
    }
}
