import Foundation

/// A deliberately small prose policy: code, commands, identifiers, and unknown
/// host traits remain literal. The platform layer supplies the spelling data.
enum AutocorrectionPolicy {
    static let contextLimit = 256
    static let anchorLimit = 32
    private static let keywords = Set(CodeLanguage.allCases.flatMap(\.keywords).map { $0.lowercased() })
    private static let codePrefixWords: Set<String> = Set(CodeLanguage.shell.keywords).union([
        "let", "var", "const", "func", "function", "def", "class", "struct", "enum", "import", "export",
        "protocol", "interface", "typealias", "typedef", "namespace", "package", "using",
        "return", "if", "elif", "else", "for", "while", "switch", "case", "guard", "throw", "try", "catch",
        "break", "continue", "yield", "raise", "assert", "del", "with", "await"
    ])

    static func isASCIILetter(_ character: Character) -> Bool {
        guard character.unicodeScalars.count == 1, let scalar = character.unicodeScalars.first else { return false }
        return (65...90).contains(scalar.value) || (97...122).contains(scalar.value)
    }

    static func isApostrophe(_ character: Character) -> Bool { character == "'" || character == "\u{2019}" }

    /// Sentence punctuation that ends a word in the Everyday style, the way
    /// Space does in every style.
    static let sentencePunctuation: Set<Character> = [".", ",", "!", "?", ";", ":"]

    /// Whether typing `text` ends the word before the cursor, so that word is
    /// checked first. In code a period or colon is more often syntax.
    static func endsWord(_ text: String, prose: Bool) -> Bool {
        if text == " " { return true }
        guard prose, text.count == 1, let character = text.first else { return false }
        return sentencePunctuation.contains(character)
    }

    /// Words that begin a web address when a period or colon follows. They
    /// are left as typed before punctuation.
    static let addressPrefixes: Set<String> = ["www", "http", "https", "ftp", "mailto"]

    /// Contractions people type without the apostrophe. Spellings that are
    /// common words themselves ("its", "well", "were", "ill", "id", "wed",
    /// "shed", "hell", "shell", "lets") are left to the person.
    private static let contractions: [String: String] = [
        "dont": "don't", "doesnt": "doesn't", "didnt": "didn't", "isnt": "isn't", "arent": "aren't",
        "wasnt": "wasn't", "werent": "weren't", "hasnt": "hasn't", "havent": "haven't", "hadnt": "hadn't",
        "cant": "can't", "couldnt": "couldn't", "shouldnt": "shouldn't", "wouldnt": "wouldn't", "wont": "won't",
        "mustnt": "mustn't", "neednt": "needn't", "aint": "ain't",
        "im": "I'm", "ive": "I've",
        "youre": "you're", "youve": "you've", "youll": "you'll", "youd": "you'd",
        "theyre": "they're", "theyve": "they've", "theyll": "they'll", "theyd": "they'd",
        "weve": "we've", "hes": "he's", "shes": "she's", "itll": "it'll",
        "thats": "that's", "thatll": "that'll", "whats": "what's", "whos": "who's", "theres": "there's",
        "heres": "here's", "wheres": "where's", "hows": "how's",
        "couldve": "could've", "shouldve": "should've", "wouldve": "would've", "mightve": "might've", "mustve": "must've",
        "yall": "y'all", "oclock": "o'clock"
    ]
    private static let pronounTails: Set<String> = ["m", "ll", "ve", "d"]

    /// A spelling with one right answer, which needs no dictionary: a
    /// contraction typed without its apostrophe, and in prose a lone "i" or a
    /// lowercase "i'm". `prose` is the Everyday style; in code "i" and "im"
    /// are ordinary names.
    static func fixedSpelling(for word: String, prose: Bool) -> String? {
        if prose {
            if word == "i" { return "I" }
            if word.first == "i", let mark = word.dropFirst().first, isApostrophe(mark),
               pronounTails.contains(String(word.dropFirst(2))) {
                return "I" + word.dropFirst()
            }
        }
        guard hasOrdinaryCase(word), let fixed = contractions[word.lowercased()], prose || word.count >= 3 else { return nil }
        if fixed.first == "I" || word.first?.isUppercase != true { return fixed }
        return fixed.prefix(1).uppercased() + fixed.dropFirst()
    }

    /// `prose` is the Everyday style. There a first word such as "if", "for"
    /// or "let" starts a sentence, not a statement, and the short spellings
    /// in `fixedSpelling` are corrected too.
    static func candidate(before: String, after: String?, completeStart: Bool, trackedWord: String?, prose: Bool = false) -> String? {
        guard after == nil || after?.isEmpty == true || after?.first?.isWhitespace == true else { return nil }
        var word = String(before.reversed().prefix(while: isASCIILetter).reversed())
        if prose, pronounTails.contains(word) {
            // A lowercase "i'm" is taken whole, so its "i" can be capitalized.
            let head = before.dropLast(word.count).suffix(2)
            if head.count == 2, head.first == "i", let mark = head.last, isApostrophe(mark) { word = String(head) + word }
        }
        let fixed = fixedSpelling(for: word, prose: prose) != nil
        guard fixed || ((3...32).contains(word.count) && hasOrdinaryCase(word)), !keywords.contains(word.lowercased()) else { return nil }
        // Some hosts omit the right context at EOF. Only a word observed being
        // typed by this keyboard can use that ambiguous, stable nil context.
        guard after != nil || trackedWord == word else { return nil }
        let prefix = before.dropLast(word.count)
        if let boundary = prefix.last {
            guard boundary.isWhitespace else { return nil }
        } else {
            // Proxy context can begin halfway through an identifier. Its edge
            // is safe only when we observed this entire word being typed.
            guard completeStart || trackedWord == word else { return nil }
        }
        let line = before.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).last ?? ""
        if !prose, let firstWord = line.split(whereSeparator: \.isWhitespace).first,
           codePrefixWords.contains(String(firstWord)) { return nil }
        guard isProseLine(line) else { return nil }
        return word
    }

    /// Whether a line reads as prose. Sentence punctuation, digits ("at 5")
    /// and an apostrophe between two letters ("don't", "it’s") are prose.
    /// Syntax punctuation, quotes, URLs, paths, interpolation and underscore
    /// names opt the whole line out.
    static func isProseLine(_ line: some StringProtocol) -> Bool {
        var previous: Character?
        var pendingApostrophe = false
        for character in line {
            if pendingApostrophe {
                // The apostrophe counts only when a letter follows it.
                guard character.isLetter else { return false }
                pendingApostrophe = false
            } else if isApostrophe(character) {
                guard previous?.isLetter == true else { return false }
                pendingApostrophe = true
            } else if !(character.isLetter || character.isWhitespace || ("0"..."9").contains(character) || ".,!?;:-".contains(character)) {
                return false
            }
            previous = character
        }
        return !pendingApostrophe
    }

    /// The word before the one being corrected, in lowercase, when only
    /// spaces separate them. Punctuation or a line break starts afresh.
    static func previousWord(before context: some StringProtocol) -> String? {
        let trimmed = context.reversed().drop { $0 == " " }
        guard trimmed.count < context.count else { return nil }
        let word = String(trimmed.prefix { isASCIILetter($0) || $0 == "'" }.reversed())
        guard (1...32).contains(word.count), word.allSatisfy(isASCIILetter) else { return nil }
        if let boundary = trimmed.dropFirst(word.count).first, !boundary.isWhitespace { return nil }
        return word.lowercased()
    }

    /// Accepts two words in place of one only when the letters are the same
    /// apart from the added space and at most one changed letter.
    private static func splitCorrection(_ proposed: String, for word: String) -> String? {
        let parts = proposed.split(separator: " ", omittingEmptySubsequences: false).map { $0.lowercased() }
        guard parts.count == 2, proposed.count <= 33,
              parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(isASCIILetter) }),
              parts.joined().count == word.count,
              zip(parts.joined(), word.lowercased()).filter({ $0 != $1 }).count <= 1 else { return nil }
        var first = parts[0] == "i" ? "I" : parts[0]
        let second = parts[1] == "i" ? "I" : parts[1]
        if word.first?.isUppercase == true { first = first.prefix(1).uppercased() + first.dropFirst() }
        return first + " " + second
    }

    /// `allowsKeywords` is for prose styles: there "and", "with", "this" and
    /// "from" are English words, not code keywords to keep out of corrections.
    static func correction(_ proposed: String, for word: String, allowsKeywords: Bool = false) -> String? {
        if proposed.contains(" ") { return splitCorrection(proposed, for: word) }
        guard (3...32).contains(proposed.count), proposed.allSatisfy(isASCIILetter), hasOrdinaryCase(proposed) else { return nil }
        let lower = proposed.lowercased()
        guard lower != word.lowercased(), allowsKeywords || !keywords.contains(lower),
              editDistance(word.lowercased(), lower) <= (word.count >= 5 ? 2 : 1) else { return nil }
        if word.first?.isUppercase == true { return lower.prefix(1).uppercased() + lower.dropFirst() }
        return lower
    }

    private static func hasOrdinaryCase(_ word: String) -> Bool {
        word.allSatisfy(\.isLowercase) || (word.first?.isUppercase == true && word.dropFirst().allSatisfy(\.isLowercase))
    }

    /// Adjacent transpositions count as one edit, so common slips such as
    /// "teh" can be corrected without accepting unrelated spelling guesses.
    private static func editDistance(_ lhs: String, _ rhs: String) -> Int {
        let left = Array(lhs), right = Array(rhs)
        var rows = Array(repeating: Array(repeating: 0, count: right.count + 1), count: left.count + 1)
        for index in 0...left.count { rows[index][0] = index }
        for index in 0...right.count { rows[0][index] = index }
        for l in 1...left.count {
            for r in 1...right.count {
                rows[l][r] = min(rows[l - 1][r] + 1, rows[l][r - 1] + 1,
                                 rows[l - 1][r - 1] + (left[l - 1] == right[r - 1] ? 0 : 1))
                if l > 1, r > 1, left[l - 1] == right[r - 2], left[l - 2] == right[r - 1] {
                    rows[l][r] = min(rows[l][r], rows[l - 2][r - 2] + 1)
                }
            }
        }
        return rows[left.count][right.count]
    }
}

struct AutocorrectionState {
    struct Word {
        var original: String
        var corrected: String
        var leftAnchor: String
        var rightAnchor: String?
        var identifier: UUID?
        /// One tap point per typed letter, nil where none was reported.
        var touches: [SwipePoint?] = []
        /// What ended the word: a space, or sentence punctuation in prose.
        var separator = " "
    }
    var typedWord: Word?
    var undo: Word?
    var rejected: Word?
    /// The last answer to "what would Space change here", for the text it was
    /// worked out from. Dropped with the rest of this state.
    var preview: (signature: String, result: Word?)?
}

extension EditingEngine {
    public func invalidateAutocorrection() { autocorrectionState = AutocorrectionState() }

    /// External selection and text callbacks can arrive between key presses.
    /// Once a cursor leaves the verified context, returning to it does not
    /// resurrect an old correction or an observed typing sequence.
    public func validateAutocorrectionContext() {
        if let word = autocorrectionState.typedWord, !matches(word, suffix: word.original) {
            invalidateAutocorrection(); return
        }
        if let word = autocorrectionState.undo, !matches(word, suffix: word.corrected + word.separator) {
            invalidateAutocorrection(); return
        }
        if let word = autocorrectionState.rejected, !matches(word, suffix: word.original) {
            invalidateAutocorrection()
        }
    }

    private var canAutocorrect: Bool {
        settings.autocorrectProse && settings.compatibility == .editor &&
            document.allowsAutocorrection && document.selectedText == nil && correctionProvider != nil
    }

    /// What ending the word before the cursor with `separator` would change it
    /// to, or nil when the word would stay as typed. Changes nothing in the
    /// document. `preview` tells the provider that nothing is being committed.
    private func plannedCorrection(before separator: String, preview: Bool) -> AutocorrectionState.Word? {
        guard canAutocorrect,
              let before = document.contextBeforeInput(maximumCharacters: AutocorrectionPolicy.contextLimit) else { return nil }
        let after = document.contextAfterInput(maximumCharacters: AutocorrectionPolicy.anchorLimit)
        let identifier = document.autocorrectionContextIdentifier
        let typedWord = autocorrectionState.typedWord
        let tracked = typedWord.flatMap { matches($0, suffix: $0.original) ? $0.original : nil }
        let prose = writesProse
        guard let word = AutocorrectionPolicy.candidate(
            before: before, after: after,
            completeStart: document.hasCompleteContext && before.count < AutocorrectionPolicy.contextLimit,
            trackedWord: tracked, prose: prose
        ) else { return nil }
        // "i." begins "i.e." more often than it ends a sentence.
        if word.count == 1, separator == "." { return nil }
        if separator != " ", AutocorrectionPolicy.addressPrefixes.contains(word.lowercased()) { return nil }
        if let rejected = autocorrectionState.rejected, rejected.original == word, matches(rejected, suffix: word) { return nil }
        // A correction the person has declined twice is not offered again.
        if declinedCorrections[word.lowercased(), default: 0] >= 2 { return nil }
        let corrected: String
        if vocabulary.contains(word) {
            // The person's own words are never respelled; only their capitals return.
            guard let cased = vocabulary.preferredCasing(for: word) else { return nil }
            corrected = cased
        } else if let fixed = AutocorrectionPolicy.fixedSpelling(for: word, prose: prose) {
            corrected = fixed
        } else {
            // Tap points are meaningful only when this keyboard typed the whole word.
            correctionTouches = tracked == word ? typedWord.flatMap { $0.touches.count == word.count ? $0.touches : nil } ?? [] : []
            correctionPreviousWord = AutocorrectionPolicy.previousWord(before: before.dropLast(word.count))
            isPreviewingCorrection = preview
            defer { correctionTouches = []; correctionPreviousWord = nil; isPreviewingCorrection = false }
            guard let proposed = correctionProvider?(word),
                  let accepted = AutocorrectionPolicy.correction(proposed, for: word, allowsKeywords: prose) else { return nil }
            corrected = accepted
        }
        let record = AutocorrectionState.Word(
            original: word, corrected: corrected,
            leftAnchor: String(before.dropLast(word.count).suffix(AutocorrectionPolicy.anchorLimit)),
            rightAnchor: after, identifier: identifier, separator: separator
        )
        // Recheck after consulting the provider: adapters and services must not
        // cause a stale spelling result to replace a different selection.
        guard corrected != word, canAutocorrect, matches(record, suffix: word) else { return nil }
        return record
    }

    /// Corrects the word before the cursor, if it needs it, and types
    /// `separator` after it. Returns false, typing nothing, otherwise.
    func autocorrect(before separator: String) -> Bool {
        autocorrectionState.undo = nil
        defer { autocorrectionState.typedWord = nil; autocorrectionState.rejected = nil; autocorrectionState.preview = nil }
        guard let record = plannedCorrection(before: separator, preview: false),
              document.replaceTextBeforeCursor(record.original, with: record.corrected) else { return false }
        // Commit the separator exactly once, even if a proxy supplies less
        // context after replacement or declines to expose an undo anchor.
        document.insert(separator)
        if matches(record, suffix: record.corrected + separator) { autocorrectionState.undo = record }
        return true
    }

    /// What a plain Space would change the word before the cursor to, or nil
    /// when Space would leave it as typed. Changes nothing. The suggestion bar
    /// shows this before it happens.
    public var pendingCorrection: (original: String, corrected: String)? {
        guard canAutocorrect, let signature = previewSignature else { return nil }
        // Several refreshes can follow one key press; work the answer out once.
        let record: AutocorrectionState.Word?
        if let cached = autocorrectionState.preview, cached.signature == signature {
            record = cached.result
        } else {
            record = plannedCorrection(before: " ", preview: true)
            autocorrectionState.preview = (signature, record)
        }
        return record.map { (original: $0.original, corrected: $0.corrected) }
    }

    /// Whether `pendingCorrection` can answer without consulting the spelling
    /// service: nothing here can be corrected, or the answer for this text
    /// was worked out already. Consulting the service can mean a pass over
    /// the whole word list, which a caller keeps away from a key press.
    public var pendingCorrectionIsReady: Bool {
        guard canAutocorrect, let signature = previewSignature else { return true }
        return autocorrectionState.preview?.signature == signature
    }

    /// The text around the cursor that `pendingCorrection` answers for.
    private var previewSignature: String? {
        guard let before = document.contextBeforeInput(maximumCharacters: AutocorrectionPolicy.contextLimit) else { return nil }
        let after = document.contextAfterInput(maximumCharacters: AutocorrectionPolicy.anchorLimit) ?? "\u{0}"
        let field = document.autocorrectionContextIdentifier?.uuidString ?? ""
        return [before, after, field].joined(separator: "\u{0}")
    }

    /// Keeps the word before the cursor as typed and follows it with a space,
    /// declining the correction a plain Space would make. Returns false,
    /// changing nothing, when Space would not correct the word.
    @discardableResult
    public func keepTypedWord() -> Bool {
        guard let record = plannedCorrection(before: " ", preview: true) else { return false }
        autocorrectionState.preview = nil
        autocorrectionState.rejected = record
        if declinedCorrections.count >= 64 { declinedCorrections.removeAll() }
        declinedCorrections[record.original.lowercased(), default: 0] += 1
        type(" ")
        return true
    }

    func undoAutocorrectionOnBackspace() -> Bool {
        let record = autocorrectionState.undo
        invalidateAutocorrection()
        guard let record, canAutocorrect, matches(record, suffix: record.corrected + record.separator),
              document.replaceTextBeforeCursor(record.corrected + record.separator, with: record.original) else { return false }
        // Backspacing a correction rejects that particular guess. A following
        // space or punctuation mark keeps the spelling the user explicitly restored.
        if matches(record, suffix: record.original) { autocorrectionState.rejected = record }
        if declinedCorrections.count >= 64 { declinedCorrections.removeAll() }
        declinedCorrections[record.original.lowercased(), default: 0] += 1
        return true
    }

    /// The correction just made, while it can still be taken back.
    public var revertibleCorrection: (original: String, corrected: String)? {
        guard let record = autocorrectionState.undo, canAutocorrect,
              matches(record, suffix: record.corrected + record.separator) else { return nil }
        return (record.original, record.corrected)
    }

    /// Puts back the word as typed, followed by the space or punctuation mark
    /// that ended it, and remembers that the correction was declined. The
    /// suggestion bar's way to undo.
    @discardableResult
    public func revertCorrection() -> Bool {
        let separator = autocorrectionState.undo?.separator ?? " "
        guard undoAutocorrectionOnBackspace() else { return false }
        // The declined spelling is kept: this separator does not correct it again.
        type(separator)
        return true
    }

    /// The plain word directly before the cursor, when it stands alone: two
    /// to 64 letters or digits, starting with a letter, not part of a longer
    /// identifier. Used to offer adding it to the person's words.
    public var wordBeforeCursor: String? {
        guard document.selectedText == nil,
              let before = document.contextBeforeInput(maximumCharacters: UserVocabulary.maximumTermLength + 2) else { return nil }
        let word = String(before.reversed().prefix { $0.isLetter || $0.isNumber }.reversed())
        guard (2...UserVocabulary.maximumTermLength).contains(word.count), word.first?.isLetter == true else { return nil }
        if let boundary = before.dropLast(word.count).last, !boundary.isWhitespace, !"([{\"'".contains(boundary) { return nil }
        if let next = document.contextAfterInput(maximumCharacters: 1)?.first, next.isLetter || next.isNumber || next == "_" { return nil }
        return word
    }

    /// Forgets which corrections were undone. Called when the keyboard
    /// releases its transient state.
    public func forgetDeclinedCorrections() { declinedCorrections.removeAll() }

    func prepareAutocorrectionTracking(for text: String, touch: SwipePoint?) -> AutocorrectionState.Word? {
        let previous = autocorrectionState.typedWord
        invalidateAutocorrection()
        let letter = text.count == 1 && text.first.map(AutocorrectionPolicy.isASCIILetter) == true
        // An apostrophe continues a word being typed ("i'm"); it never starts one.
        let apostrophe = previous != nil && text.count == 1 && text.first.map(AutocorrectionPolicy.isApostrophe) == true
        guard canAutocorrect, letter || apostrophe else { return nil }
        // A host reports an empty field as missing context, not as empty
        // context, so the first word of a message begins with nothing to read.
        // The word may start there: `matches` keeps it only while the host
        // shows the typed letters with nothing before them, which a host that
        // hides its text, or had text there after all, never does.
        let before = document.contextBeforeInput(maximumCharacters: AutocorrectionPolicy.anchorLimit + 32) ?? ""
        let after = document.contextAfterInput(maximumCharacters: AutocorrectionPolicy.anchorLimit)
        if var previous, previous.original.count < 32, matches(previous, suffix: previous.original) {
            previous.original += text
            previous.touches.append(touch)
            return previous
        }
        guard letter, before.isEmpty || before.last?.isWhitespace == true else { return nil }
        return AutocorrectionState.Word(
            original: text, corrected: "", leftAnchor: String(before.suffix(AutocorrectionPolicy.anchorLimit)),
            rightAnchor: after, identifier: document.autocorrectionContextIdentifier, touches: [touch]
        )
    }

    func finishAutocorrectionTracking(_ word: AutocorrectionState.Word?) {
        if let word, matches(word, suffix: word.original) { autocorrectionState.typedWord = word }
    }

    private func matches(_ word: AutocorrectionState.Word, suffix: String) -> Bool {
        guard document.selectedText == nil, document.autocorrectionContextIdentifier == word.identifier else { return false }
        // A word with nothing before it must still be all the host shows when
        // asked for one character more: text appearing in front of it means
        // the word never began at the edge it seemed to.
        let length = word.leftAnchor.isEmpty ? suffix.count + 1 : word.leftAnchor.count + suffix.count
        guard document.contextBeforeInput(maximumCharacters: length) == word.leftAnchor + suffix else { return false }
        // Nothing after the cursor reads as missing in one host and as empty
        // in another, and a field can change between the two as it fills.
        return (document.contextAfterInput(maximumCharacters: AutocorrectionPolicy.anchorLimit) ?? "") == (word.rightAnchor ?? "")
    }
}
