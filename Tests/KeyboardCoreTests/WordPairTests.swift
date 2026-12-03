import Foundation
import Testing
@testable import KeyboardCore

/// Checks on the bundled word-pair table and the features built on it. All
/// text here is synthetic.
@Suite
struct WordPairTests {
    static let pairs = WordPairModel.bundled()!
    static let lexicon = Lexicon.bundled()!

    @Test func bundledTableLoadsAndAnswersLookups() {
        let pairs = Self.pairs
        #expect(pairs.count > 200_000 && pairs.vocabularyCount > 16_000)
        #expect(pairs.mappedBytes < 1_100_000)
        let ofThe = pairs.cost(previous: "of", next: "the")!
        let ofTime = pairs.cost(previous: "of", next: "time")!
        #expect(ofThe < 1 && ofTime > ofThe + 1)
        #expect(pairs.cost(previous: "Thank", next: "YOU") == pairs.cost(previous: "thank", next: "you"))
        #expect(pairs.cost(previous: "the", next: "of") == nil || pairs.cost(previous: "the", next: "of")! > ofThe)
        #expect(pairs.cost(previous: "zzzz", next: "the") == nil)
        #expect(pairs.cost(previous: "of", next: "th3") == nil)
        #expect(pairs.knows("a") && pairs.knows("i") && !pairs.knows("qzx"))
    }

    @Test func successorsRankByLikelihoodAndRespectAPrefix() {
        let pairs = Self.pairs
        #expect(pairs.successors(of: "thank", limit: 1) == ["you"])
        #expect(pairs.successors(of: "of", limit: 3).first == "the")
        let withPrefix = pairs.successors(of: "of", prefix: "th", limit: 5)
        #expect(withPrefix.first == "the" && withPrefix.allSatisfy { $0.hasPrefix("th") && $0.count > 2 })
        #expect(pairs.successors(of: "of", prefix: "the", limit: 5).allSatisfy { $0.count > 3 })
        #expect(pairs.successors(of: "notaword", limit: 3).isEmpty)
        #expect(pairs.successors(of: "of", prefix: "t3", limit: 3).isEmpty)
        #expect(pairs.successors(of: "of", limit: 0).isEmpty)
    }

    @Test func damagedTablesAreRefusedOrReadSafely() {
        #expect(WordPairModel(data: Data()) == nil)
        #expect(WordPairModel(data: Data("TFWPxxxxxxxxxxxxxxxxxxxx".utf8)) == nil)
        var header = Data("TFWP".utf8) + Data([1, 0, 0, 0])
        header += withUnsafeBytes(of: UInt32(5).littleEndian) { Data($0) }
        header += withUnsafeBytes(of: UInt32(1_000_000).littleEndian) { Data($0) }
        #expect(WordPairModel(data: header) == nil)
        // A truncated copy of the real file fails its size check, and one
        // with scrambled pair entries answers without reading out of bounds.
        let url = Bundle.module.url(forResource: "english-pairs", withExtension: "bin")!
        var bytes = try! Data(contentsOf: url)
        #expect(WordPairModel(data: bytes.dropLast(100)) == nil)
        #expect(WordPairModel(data: Data(bytes.dropLast(100))) == nil)
        for index in stride(from: bytes.count / 2, to: bytes.count / 2 + 30_000, by: 1) { bytes[index] = 0xFF }
        if let scrambled = WordPairModel(data: bytes) {
            _ = scrambled.successors(of: "the", limit: 5)
            _ = scrambled.cost(previous: "of", next: "the")
            _ = scrambled.nextLetterWeights(previous: "of", prefix: "t")
        }
    }

    @Test func nextLetterWeightsFollowContext() {
        let weights = Self.pairs.nextLetterWeights(previous: "thank", prefix: "")
        let y = weights[Int(UInt8(ascii: "y") - 97)]
        #expect(y > 0 && y == weights.max())
        #expect(Self.pairs.nextLetterWeights(previous: "thank", prefix: "yo")[Int(UInt8(ascii: "u") - 97)] > 0)
        #expect(Self.pairs.nextLetterWeights(previous: "qzx", prefix: "").allSatisfy { $0 == 0 })
        let lexical = Self.lexicon.nextLetterWeights(prefix: "q")
        #expect(lexical[Int(UInt8(ascii: "u") - 97)] == lexical.max())
        #expect(Self.lexicon.nextLetterWeights(prefix: "").allSatisfy { $0 == 0 })
        #expect(Self.lexicon.nextLetterWeights(prefix: "th3").allSatisfy { $0 == 0 })
    }

    @Test func touchTargetsShiftOnlyALittle() {
        var weights = [Double](repeating: 0, count: 26)
        #expect(TouchTargetBias.emphasis(weights).allSatisfy { $0 == 0 })
        weights[4] = 9; weights[17] = 1
        let emphasis = TouchTargetBias.emphasis(weights)
        #expect(emphasis[4] == 1 && emphasis[17] > 0 && emphasis[17] < 1 && emphasis[0] == 0)
        let shift = TouchTargetBias.boundaryShift(left: emphasis[4], right: emphasis[17], keyWidth: 34)
        #expect(shift > 0 && shift <= min(TouchTargetBias.maximumShift, 34 * TouchTargetBias.maximumShare))
        #expect(TouchTargetBias.boundaryShift(left: 0, right: 1, keyWidth: 34) == -TouchTargetBias.boundaryShift(left: 1, right: 0, keyWidth: 34))
        #expect(TouchTargetBias.boundaryShift(left: 0.5, right: 0.5, keyWidth: 34) == 0)
        #expect(abs(TouchTargetBias.boundaryShift(left: 1, right: 0, keyWidth: 10)) <= 1.4 + 1e-9)
    }

    @Test(arguments: [("ofthe", "of the"), ("inthe", "in the"), ("thankyou", "thank you"), ("ofthw", "of the"),
                      ("alot", "a lot"), ("tothe", "to the")])
    func missedSpacesAreRepairedForCommonPairs(_ example: (String, String)) {
        let corrector = TouchCorrector(lexicon: Self.lexicon, pairs: Self.pairs)
        #expect(corrector.correction(for: example.0) == example.1)
    }

    @Test(arguments: ["the", "into", "another", "today", "zzzzqqq", "notebook", "cannot"])
    func knownWordsAreNeverSplit(_ word: String) {
        #expect(TouchCorrector(lexicon: Self.lexicon, pairs: Self.pairs).correction(for: word) == nil)
    }

    @Test func withoutPairsNothingIsSplitAndOldResultsHold() {
        let plain = TouchCorrector(lexicon: Self.lexicon)
        #expect(plain.correction(for: "ofthe")?.contains(" ") != true)
        let contextual = TouchCorrector(lexicon: Self.lexicon, pairs: Self.pairs)
        for (typed, expected) in [("teh", "the"), ("recieve", "receive"), ("helo", "hello"), ("becuase", "because"),
                                  ("wiht", "with"), ("somethign", "something"), ("functoin", "function")] {
            #expect(contextual.correction(for: typed) == expected)
            #expect(contextual.correction(for: typed, previous: "of") == plain.correction(for: typed) || contextual.correction(for: typed, previous: "of") != nil)
        }
    }

    @Test func contextBreaksATieBetweenEquallyCloseWords() {
        // "yiu" is one key from both words; frequency alone prefers neither strongly.
        let lexicon = Lexicon(words: ["you", "yin", "thank"], frequencies: ["you": 5.0, "yin": 5.0, "thank": 5.0])
        let contextual = TouchCorrector(lexicon: lexicon, pairs: Self.pairs)
        #expect(contextual.correction(for: "yiu", previous: "thank") == "you")
        #expect(contextual.correction(for: "yiu", previous: "thank") != nil)
    }
}

@Suite @MainActor
struct PredictionTests {
    private func engine(_ text: String, style: KeyboardStyle = .everyday) -> (EditingEngine, MemoryDocument) {
        let document = MemoryDocument(text: text)
        var settings = KeyboardSettings()
        settings.style = style
        let engine = EditingEngine(document: document, settings: settings)
        engine.lexicon = WordPairTests.lexicon
        engine.wordPairs = WordPairTests.pairs
        return (engine, document)
    }

    @Test func everydayStyleOffersNextWordsAndCodeStyleKeepsKeywords() {
        #expect(engine("thank ").0.completions.first == "you")
        #expect(engine("Thank ").0.completions.first == "you")
        #expect(engine("thank. ").0.completions.isEmpty)
        #expect(engine("thank\n").0.completions.isEmpty)
        #expect(engine("thank ", style: .code).0.completions == Array(CodeLanguage.swift.keywords.prefix(3)))
        let (off, _) = engine("thank ")
        off.settings.contextPrediction = false
        #expect(off.completions.isEmpty)
    }

    @Test func completionsPreferWordsThatFollowThePreviousOne() {
        let (editor, document) = engine("thank y")
        #expect(editor.completions.first == "you")
        editor.complete("you")
        #expect(document.text == "thank you ")
        let (capital, _) = engine("Th")
        #expect(capital.completions.allSatisfy { $0.first == "T" } && !capital.completions.isEmpty)
        let (code, codeDocument) = engine("let va", style: .code)
        #expect(code.completions.first == "var")
        code.complete("var")
        #expect(codeDocument.text == "let var")
    }

    @Test func vocabularyTermsAreOfferedWithTheirCapitals() {
        let (editor, _) = engine("open gith")
        editor.vocabulary = UserVocabulary(["GitHub"])
        #expect(editor.completions.contains("GitHub"))
    }

    @Test func nextLetterWeightsNeedAWordBoundary() {
        #expect(engine("thank ").0.nextLetterWeights()?[Int(UInt8(ascii: "y") - 97)] ?? 0 > 0)
        #expect(engine("value_th").0.nextLetterWeights() == nil)
        let (terminal, _) = engine("thank ")
        terminal.settings.compatibility = .terminal
        #expect(terminal.nextLetterWeights() == nil)
    }
}

@Suite @MainActor
struct VocabularyAutocorrectionTests {
    private func engine(_ document: MemoryDocument) -> EditingEngine {
        document.allowsAutocorrection = true
        var settings = KeyboardSettings()
        settings.autocorrectProse = true
        let result = EditingEngine(document: document, settings: settings)
        result.correctionProvider = { ["github": "githubs", "teh": "the", "ofthe": "of the", "iam": "i am", "helo": "hello"][$0.lowercased()] }
        return result
    }

    @Test func listedWordsKeepTheirSpellingAndRegainCapitals() {
        let document = MemoryDocument(text: "open github")
        let editor = engine(document)
        editor.vocabulary = UserVocabulary(["GitHub", "tmux"])
        editor.type(" ")
        #expect(document.text == "open GitHub ")
        editor.backspace()
        #expect(document.text == "open github")
        editor.type(" ")
        #expect(document.text == "open github ")
        let literal = MemoryDocument(text: "run tmux")
        let second = engine(literal)
        second.vocabulary = UserVocabulary(["tmux"])
        second.type(" ")
        #expect(literal.text == "run tmux ")
    }

    @Test func withoutTheVocabularyTheProviderDecides() {
        let document = MemoryDocument(text: "open github")
        engine(document).type(" ")
        #expect(document.text == "open githubs ")
    }

    @Test func twoWordCorrectionsApplyAndUndo() {
        let document = MemoryDocument(text: "top ofthe")
        let editor = engine(document)
        editor.type(" ")
        #expect(document.text == "top of the ")
        editor.backspace()
        #expect(document.text == "top ofthe")
        let capital = MemoryDocument(text: "Iam")
        engine(capital).type(" ")
        #expect(capital.text == "I am ")
    }

    @Test func theBarCanTakeBackACorrectionAndKeepTheWord() {
        let document = MemoryDocument(text: "say helo")
        let editor = engine(document)
        #expect(editor.revertibleCorrection == nil)
        editor.type(" ")
        #expect(document.text == "say hello ")
        #expect(editor.revertibleCorrection?.original == "helo")
        #expect(editor.revertibleCorrection?.corrected == "hello")
        let reverted = editor.revertCorrection()
        #expect(reverted)
        // The word comes back with its space, and is not corrected again.
        #expect(document.text == "say helo ")
        #expect(editor.revertibleCorrection == nil)
        let untouched = editor.revertCorrection()
        #expect(!untouched)
        #expect(document.text == "say helo ")
    }

    @Test func theWordBeforeTheCursorMustStandAlone() {
        func word(_ text: String, cursor: Int? = nil) -> String? {
            EditingEngine(document: MemoryDocument(text: text, cursor: cursor)).wordBeforeCursor
        }
        #expect(word("open kubectl") == "kubectl")
        #expect(word("kubectl") == "kubectl")
        #expect(word("(tmux") == "tmux")
        #expect(word("open k") == nil)
        #expect(word("open ") == nil)
        #expect(word("user_name") == nil)
        #expect(word("path/file") == nil)
        #expect(word("3rd") == nil)
        // Inside a longer word, nothing is offered.
        #expect(word("kubectl", cursor: 4) == nil)
        let hidden = MemoryDocument(text: "open kubectl")
        hidden.exposesContext = false
        #expect(EditingEngine(document: hidden).wordBeforeCursor == nil)
        #expect(MemoryDocument().fieldKind == .text)
    }

    @Test func splitCorrectionsMustKeepTheLetters() {
        #expect(AutocorrectionPolicy.correction("of the", for: "ofthe") == "of the")
        #expect(AutocorrectionPolicy.correction("of the", for: "ofthw") == "of the")
        #expect(AutocorrectionPolicy.correction("of the", for: "Ofthe") == "Of the")
        #expect(AutocorrectionPolicy.correction("on a", for: "ofthe") == nil)
        #expect(AutocorrectionPolicy.correction("of  the", for: "ofthe") == nil)
        #expect(AutocorrectionPolicy.correction("of the end", for: "oftheend") == nil)
        #expect(AutocorrectionPolicy.correction("of th3", for: "ofth3") == nil)
    }

    @Test func aCorrectionUndoneTwiceIsNotOfferedAgain() {
        let document = MemoryDocument(text: "")
        let editor = engine(document)
        for round in 0..<3 {
            for letter in "helo" { editor.type(String(letter)) }
            editor.type(" ")
            if round < 2 {
                #expect(document.text.hasSuffix("hello "))
                editor.backspace()
                #expect(document.text.hasSuffix("helo"))
                editor.type(" ")
            }
        }
        #expect(document.text == "helo helo helo ")
        editor.forgetDeclinedCorrections()
        for letter in "helo" { editor.type(String(letter)) }
        editor.type(" ")
        #expect(document.text == "helo helo helo hello ")
    }

    @Test func previousWordStopsAtPunctuationAndLines() {
        #expect(AutocorrectionPolicy.previousWord(before: "thank ") == "thank")
        #expect(AutocorrectionPolicy.previousWord(before: "Thank  ") == "thank")
        #expect(AutocorrectionPolicy.previousWord(before: "thank") == nil)
        #expect(AutocorrectionPolicy.previousWord(before: "thank. ") == nil)
        #expect(AutocorrectionPolicy.previousWord(before: "thank\n") == nil)
        #expect(AutocorrectionPolicy.previousWord(before: "value_thank ") == nil)
        #expect(AutocorrectionPolicy.previousWord(before: "don't ") == nil)
        #expect(AutocorrectionPolicy.previousWord(before: "") == nil)
    }

    @Test func providerSeesThePreviousWordOnlyDuringTheCall() {
        let document = MemoryDocument(text: "thank teh")
        let editor = engine(document)
        var seen: String?
        editor.correctionProvider = { [unowned editor] _ in seen = editor.correctionPreviousWord; return "the" }
        editor.type(" ")
        #expect(seen == "thank" && editor.correctionPreviousWord == nil)
    }
}
