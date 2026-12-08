import Foundation
import Testing
@testable import KeyboardCore

struct WordsFileTests {
    private func read(_ json: String) -> Result<WordsFile.Contents, WordsFile.Refusal> { WordsFile.read(Data(json.utf8)) }
    private func contents(_ json: String) throws -> WordsFile.Contents { try read(json).get() }
    private func refusal(_ json: String) -> WordsFile.Refusal? {
        if case .failure(let refusal) = read(json) { return refusal }
        return nil
    }

    @Test func readsVocabularyAndReplacements() throws {
        let file = try contents("""
        {"format": "hex.words", "version": 1, "madeBy": {"app": "Example", "version": "3.1.0"},
         "vocabulary": [{"term": "OpenCode", "soundsLike": ["open code", "open coat"]}, {"term": "Rune"}],
         "replacements": [{"heard": "jet hub", "write": "GitHub"}, {"heard": "um", "write": ""},
                          {"heard": "cloud code", "write": "Claude Code", "learned": true}]}
        """)
        #expect(file.version == 1 && !file.isNewerVersion && file.madeByApp == "Example" && file.madeByVersion == "3.1.0")
        #expect(file.vocabulary == [.init(term: "OpenCode", soundsLike: ["open code", "open coat"]), .init(term: "Rune")])
        #expect(file.replacements.map(\.heard) == ["jet hub", "um", "cloud code"])
        #expect(file.replacements.map(\.learned) == [false, false, true] && file.skipped.isEmpty)
        let empty = try contents(#"{"format":"hex.words","version":1.0}"#)
        #expect(empty.vocabulary.isEmpty && empty.replacements.isEmpty)
    }

    @Test(arguments: [
        ("", WordsFile.Refusal.empty), ("  \n\t ", .empty), ("[1]", .notAnObject), ("\"hex.words\"", .notAnObject),
        (#"{"format":"hex.config","version":1}"#, .notHexWords), (#"{"version":1}"#, .notHexWords),
        (#"{"format":"hex.words"}"#, .badVersion), (#"{"format":"hex.words","version":"1"}"#, .badVersion),
        (#"{"format":"hex.words","version":0}"#, .badVersion), (#"{"format":"hex.words","version":1.5}"#, .badVersion),
        (#"{"format":"hex.words","version":true}"#, .badVersion),
        (#"{"format":"hex.words","version":1,"version":1}"#, .duplicateKey),
        (#"{"format":"hex.words","version":1,"version":1}"#, .duplicateKey),
        (#"{"format":"hex.words","version":1,}"#, .notJSON), (#"{'format':'hex.words','version':1}"#, .notJSON),
        (#"{"format":"hex.words","version":01}"#, .notJSON), (#"{"format":"hex.words","version":1} x"#, .notJSON),
        (#"{"format":"hex.words","version":1,"x":1e400}"#, .notJSON), (#"{"format":"hex.words","version":1,"x":NaN}"#, .notJSON),
        (#"{"format":"hex.words","version":1,"x":"\ud800"}"#, .notJSON), ("{\"format\":\"hex.words\",\"version\":1,\"x\":\"a\tb\"}", .notJSON),
        (#"{"format":"hex.words","version":1,"x":[[[[[[[[1]]]]]]]]}"#, .tooDeep),
        (String(repeating: "[", count: 10_000), .tooDeep), (#"{"format":"hex.words","version":1 // note"# + "\n}", .notJSON)
    ])
    func refusesFilesThatAreNotWordsFiles(_ example: (String, WordsFile.Refusal)) {
        #expect(refusal(example.0) == example.1, "\(example.0.prefix(60))")
    }

    @Test func refusesBadBytesAndOversizeFiles() {
        #expect(WordsFile.read(Data([0xFF, 0xFE, 0x7B, 0x00])).failure == .notUTF8)
        #expect(WordsFile.read(Data([0x7B, 0xC0, 0xAF, 0x7D])).failure == .notUTF8)
        #expect(WordsFile.read(Data(repeating: 0x20, count: WordsFile.maximumBytes + 1)).failure == .tooLarge)
        let withMark = Data([0xEF, 0xBB, 0xBF]) + Data(#"{"format":"hex.words","version":2,"later":true}"#.utf8)
        let newer = try! WordsFile.read(withMark).get()
        #expect(newer.isNewerVersion && newer.skipped == [.init(path: "later", reason: .unknownField)])
        let nested = #"{"format":"hex.words","version":1,"x":[[[[[[[1]]]]]]]}"#
        #expect((try? WordsFile.read(Data(nested.utf8)).get()) != nil)
    }

    @Test func skipsEntriesThatBreakARuleAndKeepsTheRest() throws {
        let long = String(repeating: "a", count: 65)
        let file = try contents("""
        {"format":"hex.words","version":1,"colors":1,"madeBy":{"app":7,"extra":1},
         "vocabulary":[{"term":"  Open   Code "},{"term":"open code"},{"term":"!!!"},{"term":"\(long)"},{"term":"zero\\u200bwidth"},
                       7,{"name":"x"},{"term":"Rune","soundsLike":["rune","roon","Roon","one two three four five six seven eight nine",3],"note":1},
                       {"term":"e\\u0301cole"},{"term":"Solo","soundsLike":"x"}],
         "replacements":[{"heard":"jet hub","write":" Git\\r\\nHub "},{"heard":"JET  HUB","write":"x"},{"heard":"um"},
                         {"heard":"...","write":"x"},{"heard":"a b c d e f g h i","write":"x"},{"heard":"ok","write":"y","learned":"yes","more":1},
                         {"heard":"tab","write":"a\\tb"}]}
        """)
        #expect(file.vocabulary.map(\.term) == ["Open Code", "Rune", "école", "Solo"])
        #expect(file.vocabulary[1].soundsLike == ["roon"])
        #expect(file.replacements.map(\.heard) == ["jet hub", "ok", "tab"])
        #expect(file.replacements[0].write == " Git\nHub " && file.replacements[2].write == "a\tb")
        let reasons = Dictionary(uniqueKeysWithValues: file.skipped.map { ($0.path, $0.reason) })
        #expect(reasons["colors"] == .unknownField && reasons["madeBy.app"] == .badField && reasons["madeBy.extra"] == .unknownField)
        #expect(reasons["vocabulary[1]"] == .duplicate && reasons["vocabulary[2]"] == .noLetters && reasons["vocabulary[3]"] == .tooLong)
        #expect(reasons["vocabulary[4]"] == .hiddenCharacters && reasons["vocabulary[5]"] == .badEntry && reasons["vocabulary[6]"] == .badEntry)
        #expect(reasons["vocabulary[7].soundsLike[0]"] == .sameAsTerm && reasons["vocabulary[7].soundsLike[2]"] == .duplicate)
        #expect(reasons["vocabulary[7].soundsLike[3]"] == .tooManyWords && reasons["vocabulary[7].soundsLike[4]"] == .badEntry)
        #expect(reasons["vocabulary[7].note"] == .unknownField && reasons["vocabulary[9].soundsLike"] == .badField)
        #expect(reasons["replacements[1]"] == .duplicate && reasons["replacements[2]"] == .badEntry && reasons["replacements[3]"] == .noLetters)
        #expect(reasons["replacements[4]"] == .tooManyWords && reasons["replacements[5].learned"] == .badField && reasons["replacements[5].more"] == .unknownField)
        let wrongParts = try contents(#"{"format":"hex.words","version":1,"vocabulary":{},"replacements":"x"}"#)
        #expect(Set(wrongParts.skipped.map(\.reason)) == [.badPart] && wrongParts.skipped.count == 2)
    }

    @Test func listsStopAtTheirLimits() throws {
        let terms = (0..<520).map { #"{"term":"term\#($0)"}"# }.joined(separator: ",")
        let file = try contents(#"{"format":"hex.words","version":1,"vocabulary":[\#(terms)]}"#)
        #expect(file.vocabulary.count == 500 && file.skipped.count == 20 && file.skipped.allSatisfy { $0.reason == .overLimit })
    }

    @Test func writesAFileItsOwnReaderAcceptsWhole() throws {
        let replacements = [WordReplacement(heard: "jet hub", write: "GitHub"), WordReplacement(heard: "Jet  Hub", write: "x"),
                            WordReplacement(heard: "path", write: "~/src/")]
        let written = WordsFile.write(vocabulary: ["GitHub", "github", "  tmux ", "!!!", "naïve café"], replacements: replacements, appVersion: "2.0.0")
        #expect(written.omitted == 3)
        let text = String(decoding: written.data, as: UTF8.self)
        #expect(text.contains("naïve café") && text.contains("~/src/") && !text.hasPrefix("\u{FEFF}"))
        let file = try WordsFile.read(written.data).get()
        #expect(file.skipped.isEmpty && file.madeByApp == "TabForge" && file.madeByVersion == "2.0.0")
        #expect(file.vocabulary.map(\.term) == ["GitHub", "tmux", "naïve café"])
        #expect(file.replacements.map(\.write) == ["GitHub", "~/src/"])
        let empty = try WordsFile.read(WordsFile.write(vocabulary: [], replacements: [], appVersion: "").data).get()
        #expect(empty.vocabulary.isEmpty && empty.replacements.isEmpty && empty.skipped.isEmpty)
    }

    @Test func mergingAddsWithoutRemovingAndKeepsMineOnAClash() throws {
        let file = try contents("""
        {"format":"hex.words","version":1,
         "vocabulary":[{"term":"OpenCode","soundsLike":["open code"]},{"term":"tmux"}],
         "replacements":[{"heard":"jet hub","write":"GitHub"},{"heard":"um","write":""},{"heard":"same","write":"same"}]}
        """)
        let mine = [WordReplacement(heard: "Jet Hub", write: "Jethub"), WordReplacement(heard: "same", write: "same")]
        let merge = WordsFile.merge(file, vocabulary: ["TMUX", "mine"], replacements: mine)
        #expect(merge.vocabulary == ["TMUX", "mine", "OpenCode"] && merge.addedTerms == 1)
        #expect(merge.replacements.map(\.heard) == ["Jet Hub", "same", "um", "open code"])
        #expect(merge.replacements[0].write == "Jethub" && merge.replacements[3].write == "OpenCode")
        #expect(merge.clashes == [.init(heard: "jet hub", mine: "Jethub", theirs: "GitHub")])
        #expect(merge.alreadyThere == 2 && merge.addedReplacements == 2 && merge.changesAnything)
        #expect(merge.summary == "Added 1 word and 2 replacements · 2 already there · 1 differ from yours")
        let theirs = WordsFile.merge(file, vocabulary: [], replacements: mine, preferFile: true)
        #expect(theirs.replacements[0].write == "GitHub")
        let wordsOnly = WordsFile.merge(file, vocabulary: [], replacements: mine, includeReplacements: false)
        #expect(wordsOnly.replacements == mine && wordsOnly.addedTerms == 2)
        let nothing = WordsFile.merge(try contents(#"{"format":"hex.words","version":1}"#), vocabulary: ["a1"], replacements: [])
        #expect(!nothing.changesAnything && nothing.summary == "No new words in that file")
    }

    @Test func replacementsMatchWholePhrasesLiterally() {
        let replacements = [WordReplacement(heard: "jet hub", write: "GitHub"), WordReplacement(heard: "um", write: ""),
                            WordReplacement(heard: "a.b", write: "$1")]
        #expect(WordsFile.apply(replacements, to: "Push to Jet Hub, um, now") == "Push to GitHub, , now")
        #expect(WordsFile.apply(replacements, to: "jet hubs and summer") == "jet hubs and summer")
        #expect(WordsFile.apply(replacements, to: "a.b axb") == "$1 axb")
        #expect(WordsFile.apply([WordReplacement(heard: "go", write: "go go")], to: "go") == "go go")
        #expect(WordsFile.readPlainText("GitHub\n\n  tmux  \ngithub\n!!!\n") == ["GitHub", "tmux"])
    }

    @Test func aTypedReplacementIsCleanedAndCheckedLikeAFileEntry() {
        #expect(WordsFile.replacement(heard: "  tab   forge ", write: "TabForge") == WordReplacement(heard: "tab forge", write: "TabForge"))
        #expect(WordsFile.replacement(heard: "um", write: "") == WordReplacement(heard: "um", write: ""))
        #expect(WordsFile.replacement(heard: "...", write: "x") == nil)
        #expect(WordsFile.replacement(heard: "one two three four five six seven eight nine", write: "x") == nil)
        #expect(WordsFile.replacement(heard: "a\u{200B}b", write: "x") == nil)
        #expect(WordsFile.contents(plainText: "GitHub\ntmux\n").vocabulary.map(\.term) == ["GitHub", "tmux"])
        #expect(WordsFile.SkipReason.tooLong.message == "Too long")
    }
}

private extension Result {
    var failure: Failure? {
        if case .failure(let error) = self { return error }
        return nil
    }
}

struct DiagnosticsTests {
    private let reading = MemoryReading(available: 46 << 20, footprint: 31 << 20, physicalMemory: 8 << 30)

    @Test func memoryGatesFollowHeadroomAndDeviceSize() {
        #expect(reading.measuredLimit == 77 << 20 && reading.headroom == 46 << 20)
        #expect(reading.summary == "Memory: using 31 MB, 46 MB free, limit about 77 MB")
        #expect(MemoryFeature.allCases.allSatisfy { MemoryBudget.allows($0, reading: reading) })
        let tight = MemoryReading(available: 9 << 20, footprint: 60 << 20, physicalMemory: 8 << 30)
        #expect(MemoryBudget.allows(.wordList, reading: tight) && !MemoryBudget.allows(.wordPairs, reading: tight))
        #expect(!MemoryBudget.allows(.emoji, reading: tight) && !MemoryBudget.allows(.swipe, reading: tight))
        let small = MemoryReading(available: 60 << 20, footprint: 20 << 20, physicalMemory: 2 << 30)
        #expect(MemoryBudget.allows(.wordPairs, reading: small) && !MemoryBudget.allows(.swipe, reading: small) && !MemoryBudget.allows(.dictation, reading: small))
        // A device under a feature's RAM floor can never run it, which the
        // keyboard says in words. A busy moment on a large device is different.
        #expect(MemoryBudget.deviceIsTooSmall(for: .dictation, reading: small) && MemoryBudget.deviceIsTooSmall(for: .swipe, reading: small))
        #expect(!MemoryBudget.deviceIsTooSmall(for: .wordPairs, reading: small))
        let fourGigabytes = MemoryReading(available: 60 << 20, footprint: 20 << 20, physicalMemory: 4 << 30)
        #expect(MemoryBudget.deviceIsTooSmall(for: .dictation, reading: fourGigabytes) && !MemoryBudget.deviceIsTooSmall(for: .swipe, reading: fourGigabytes))
        #expect(!MemoryBudget.allows(.dictation, reading: tight) && !MemoryBudget.deviceIsTooSmall(for: .dictation, reading: tight))
        #expect(!MemoryBudget.deviceIsTooSmall(for: .dictation, reading: reading))
        let unknown = MemoryReading(available: nil, footprint: nil, physicalMemory: 0)
        #expect(unknown.measuredLimit == nil && unknown.summary == "Memory: not reported")
        #expect(MemoryBudget.allows(.wordPairs, reading: unknown) && !MemoryBudget.allows(.dictation, reading: unknown))
        // An unknown device size is not called too small.
        #expect(!MemoryBudget.deviceIsTooSmall(for: .dictation, reading: unknown))
        let footprintOnly = MemoryReading(available: 0, footprint: 44 << 20, physicalMemory: 0)
        #expect(footprintOnly.headroom == 4 << 20 && !MemoryBudget.allows(.wordList, reading: footprintOnly))
        #expect(footprintOnly.tier == .minimal && reading.tier == .full)
    }

    @Test func probeLogIsBoundedAndHoldsOnlyFixedSteps() {
        let start = Date(timeIntervalSince1970: 1_000)
        var log = ProbeLog(start: start)
        for index in 0..<(ProbeLog.capacity + 50) {
            log.note(index % 2 == 0 ? .appeared : .wordListLoaded, footprint: UInt64(20 + index % 5) << 20, at: start.addingTimeInterval(Double(index)))
        }
        #expect(log.entries.count == ProbeLog.capacity && log.entries.last?.seconds == ProbeLog.capacity + 49)
        #expect(log.lines.last == "+249s wordListLoaded 24 MB")
        #expect(Set(ProbeStep.allCases.map(\.code)).count == ProbeStep.allCases.count)
    }

    @Test func reportRoundTripsThroughItsLinkWithoutFreeText() throws {
        var log = ProbeLog()
        log.note(.loaded, footprint: 18 << 20)
        log.note(.sharedSettingsRead, footprint: 19 << 20)
        log.note(.openedApp)
        let report = DeviceCheckReport(fullAccess: false, sharedSettings: .readable, reading: reading, keyClicks: true,
                                       build: "2.0.0 (23)", system: "27.1", log: log)
        let url = TabForgeLink.checks(report).url
        #expect(url.scheme == "tabforge" && url.host == "checks")
        guard case .checks(let decoded)? = TabForgeLink(url: url) else { Issue.record("not a checks link"); return }
        #expect(decoded == report)
        #expect(decoded.lines.contains("Full Access: off") && decoded.lines.contains("Shared settings: read from the app without Full Access"))
        #expect(decoded.lines.contains("Keyboard memory: using 31 MB, 46 MB free, limit about 77 MB"))
        #expect(decoded.recentSteps.map(\.step) == [.loaded, .sharedSettingsRead, .openedApp])
        // Text smuggled into a link is reduced to a short, plain label.
        var components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
        components.queryItems = components.queryItems?.map { $0.name == "build" ? URLQueryItem(name: "build", value: "<script>alert(1)</script> and a long tail") : $0 }
        guard case .checks(let odd)? = TabForgeLink(url: try #require(components.url)) else { Issue.record("not a checks link"); return }
        #expect(odd.build == "scriptalert(1)sc")
    }

    @Test func linksParseOnlyKnownRoutes() {
        let id = UUID()
        #expect(TabForgeLink(url: TabForgeLink.dictate(id).url) == .dictate(id))
        #expect(TabForgeLink(url: URL(string: "tabforge://settings")!) == .settings)
        #expect(TabForgeLink(url: TabForgeLink.fullAccess.url) == .fullAccess && TabForgeLink(url: TabForgeLink.words.url) == .words)
        for bad in ["https://settings", "tabforge://dictate", "tabforge://dictate?request=nope", "tabforge://checks", "tabforge://checks?v=2&shared=readable", "tabforge://other"] {
            #expect(TabForgeLink(url: URL(string: bad)!) == nil, "\(bad)")
        }
    }
}

struct DictationHandoffTests {
    @Test func resultIsInsertedOnceForItsOwnRequestWhileFresh() {
        let now = Date(timeIntervalSince1970: 10_000)
        let request = DictationRequest(created: now)
        let result = DictationResult(id: request.id, text: "hello world", created: now.addingTimeInterval(20))
        #expect(result.text(for: request, consumed: nil, at: now.addingTimeInterval(30)) == "hello world")
        #expect(result.text(for: request, consumed: request.id, at: now.addingTimeInterval(30)) == nil)
        #expect(result.text(for: DictationRequest(created: now), consumed: nil, at: now.addingTimeInterval(30)) == nil)
        #expect(result.text(for: nil, consumed: nil, at: now) == nil)
        #expect(result.text(for: request, consumed: nil, at: now.addingTimeInterval(400)) == nil)
        #expect(DictationResult(id: request.id, text: "", created: now).text(for: request, consumed: nil, at: now) == nil)
        #expect(result.isExpired(at: now.addingTimeInterval(321)) && !result.isExpired(at: now.addingTimeInterval(319)))
        #expect(!request.isCurrent(at: now.addingTimeInterval(301)) && !request.isCurrent(at: now.addingTimeInterval(-60)))
    }

    @Test func filesRoundTripAndOversizeInputIsRefused() throws {
        let result = DictationResult(id: UUID(), text: String(repeating: "é", count: 30_000), created: Date(timeIntervalSince1970: 5))
        #expect(result.text.count == DictationResult.maximumLength)
        #expect(DictationResult.decode(try #require(result.encoded())) == result)
        #expect(DictationResult.decode(Data(repeating: 0x20, count: 200_000)) == nil && DictationResult.decode(Data("{}".utf8)) == nil)
        let words = SavedWords(words: ["GitHub", "github", " tmux "])
        #expect(words.words == ["GitHub", "tmux"])
        #expect(SavedWords.decode(try #require(words.encoded())) == words)
        #expect(SavedWords.decode(Data(repeating: 0x20, count: 300_000)) == nil)
    }
}

struct SpokenCodeTests {
    @Test(arguments: [
        ("if x open brace new line tab return x semicolon new line close brace", "if x {\n\treturn x;\n}"),
        ("print open parenthesis double quote hello double quote close parenthesis", "print(\"hello\")"),
        ("user underscore name equals five", "user_name = five"),
        ("let camel case user name equals snake case max retry count", "let userName = max_retry_count"),
        ("constant case api key colon string", "API_KEY: string"),
        ("items open bracket zero close bracket dot count", "items[zero].count"),
        ("a plus b greater than or equal c", "a + b >= c"),
        ("x fat arrow x asterisk two", "x => x * two"),
        ("Open Brace", "{"), ("hello world", "hello world"), ("", ""),
        ("pascal case", "pascal case"), ("kebab case my component name comma next", "my-component-name, next"),
        ("double slash to do colon fix", "// to do: fix"), ("home slash user slash docs", "home/user/docs")
    ])
    func convertsSpokenSymbolsAndCases(_ example: (String, String)) {
        #expect(SpokenCode.convert(example.0) == example.1)
    }
}
