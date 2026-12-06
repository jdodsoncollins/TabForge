import Foundation
import Testing
@testable import KeyboardCore

@Suite @MainActor
struct AutocorrectionTests {
    private func engine(_ document: any TextDocument) -> EditingEngine {
        var settings = KeyboardSettings()
        settings.autocorrectProse = true
        let result = EditingEngine(document: document, settings: settings)
        result.correctionProvider = { word in ["teh": "the", "Teh": "the", "recieve": "receive", "pritn": "print", "helo": "hello"][word] }
        return result
    }

    @Test func defaultAndHostOptOutNeverConsultSpellingService() {
        let document = MemoryDocument(text: "teh")
        document.allowsAutocorrection = true
        let editor = EditingEngine(document: document)
        var calls = 0
        editor.correctionProvider = { _ in calls += 1; return "the" }
        editor.type(" ")
        #expect(document.text == "teh ")
        #expect(calls == 0)
        document.insert("teh")
        editor.settings.autocorrectProse = true
        document.allowsAutocorrection = false
        editor.type(" ")
        #expect(document.text == "teh teh ")
        #expect(calls == 0)
    }

    @Test(arguments: [CompatibilityMode.terminal, .remoteDesktop])
    func terminalAndRemoteStayLiteral(_ profile: CompatibilityMode) {
        let document = MemoryDocument(text: "teh")
        document.allowsAutocorrection = true
        let editor = engine(document)
        editor.settings.compatibility = profile
        editor.type(" ")
        #expect(document.text == "teh ")
    }

    @Test(arguments: [("teh", "the "), ("Teh", "The "), ("Please recieve", "Please receive "), ("This is teh", "This is the ")])
    func correctsOrdinaryEnglishAtSpace(_ example: (String, String)) {
        let document = MemoryDocument(text: example.0)
        document.allowsAutocorrection = true
        engine(document).type(" ")
        #expect(document.text == example.1)
    }

    @Test(arguments: ["let value = teh", "let teh", "var teh", "  func teh", "def teh", "const value teh", "return teh", "if teh", "throw teh", "git teh", "sudo teh", "echo teh", "some_teh", "someTeh", "TEH", "value2teh", "https://teh", "/usr/teh", "name@teh", "\"teh", "'teh", "`teh", "teh-value", "pritn", "teh[0]", String(repeating: "a", count: 33)])
    func unsafeTokensRemainLiteral(_ source: String) {
        let document = MemoryDocument(text: source)
        document.allowsAutocorrection = true
        engine(document).type(" ")
        #expect(document.text == source + " ")
    }

    /// Contractions, possessives and numbers are prose. Before, one of them
    /// anywhere on the line turned correction off for the rest of it.
    @Test(arguments: [("I'm going to teh", "I'm going to the "), ("Don't recieve", "Don't receive "),
                      ("It\u{2019}s teh", "It\u{2019}s the "), ("Jeremy's teh", "Jeremy's the "),
                      ("Meet at 5 teh", "Meet at 5 the ")])
    func contractionsAndNumbersKeepTheLineCorrectable(_ example: (String, String)) {
        let document = MemoryDocument(text: example.0)
        document.allowsAutocorrection = true
        engine(document).type(" ")
        #expect(document.text == example.1)
    }

    /// Quotes and syntax around a word still opt the line out.
    @Test(arguments: ["say 'hi' teh", "the dogs' teh", "f(x) teh", "x = 2 teh", "'s teh"])
    func quotesAndSyntaxStillKeepTheLineLiteral(_ source: String) {
        let document = MemoryDocument(text: source)
        document.allowsAutocorrection = true
        engine(document).type(" ")
        #expect(document.text == source + " ")
    }

    /// "and", "with" and "this" are code keywords too. In the Everyday style
    /// they are English, so a slip can be corrected to them; Code keeps them out.
    @Test(arguments: [(KeyboardStyle.everyday, "We met adn talked", "We met and talked "), (.code, "We met adn talked", "We met adn talked ")])
    func keywordCorrectionsFollowTheStyle(_ example: (KeyboardStyle, String, String)) {
        let document = MemoryDocument(text: String(example.1.dropLast(" talked".count)))
        document.allowsAutocorrection = true
        let editor = engine(document)
        editor.settings.style = example.0
        editor.correctionProvider = { ["adn": "and"][$0] }
        editor.type(" ")
        document.insert("talked")
        editor.type(" ")
        #expect(document.text == example.2)
    }

    /// An engine for `text` in the given style, with autocorrect on. The
    /// spelling service knows only the slips in `slips`.
    private func fixture(_ text: String, style: KeyboardStyle = .everyday,
                         slips: [String: String] = ["teh": "the"]) -> (EditingEngine, MemoryDocument) {
        let document = MemoryDocument(text: text)
        document.allowsAutocorrection = true
        let result = engine(document)
        result.settings.style = style
        result.correctionProvider = { slips[$0] }
        return (result, document)
    }

    /// A contraction typed without its apostrophe has one right answer, so it
    /// needs no spelling service, in either style.
    @Test(arguments: [("dont", "don't "), ("Dont", "Don't "), ("I cant", "I can't "), ("youre", "you're "),
                      ("Youre", "You're "), ("ive", "I've "), ("Ive", "I've "), ("so thats", "so that's "),
                      ("we shouldve", "we should've "), ("yall", "y'all ")], [KeyboardStyle.code, .everyday])
    func contractionsTypedWithoutTheApostropheGetIt(_ example: (String, String), style: KeyboardStyle) {
        let (editor, document) = fixture(example.0, style: style, slips: [:])
        editor.type(" ")
        #expect(document.text == example.1)
    }

    /// Spellings that are words themselves, and shouted or mixed capitals, stay as typed.
    @Test(arguments: ["its", "well", "were", "ill", "id", "wed", "shed", "hell", "shell", "lets", "DONT", "dOnt", "hi'm"])
    func ambiguousSpellingsAreLeftToThePerson(_ word: String) {
        let (editor, document) = fixture(word, slips: [:])
        editor.type(" ")
        #expect(document.text == word + " ")
    }

    /// A person's own word wins over the built-in contractions.
    @Test func aSavedWordIsNotTurnedIntoAContraction() {
        let (editor, document) = fixture("wont", slips: [:])
        editor.vocabulary = UserVocabulary(["wont"])
        editor.type(" ")
        #expect(document.text == "wont ")
    }

    /// In the Everyday style "i" is the pronoun. In code it is a loop
    /// counter, and "im" may be a name, so the Code style leaves both alone.
    @Test(arguments: [("i", "I "), ("then i", "then I "), ("im", "I'm "), ("Im", "I'm "), ("i'm", "I'm "),
                      ("i\u{2019}m", "I\u{2019}m "), ("i'll", "I'll "), ("i've", "I've "), ("i'd", "I'd ")])
    func theLonePronounIsCapitalizedInEverydayOnly(_ example: (String, String)) {
        let (everyday, prose) = fixture(example.0, slips: [:])
        everyday.type(" ")
        #expect(prose.text == example.1)
        let (code, source) = fixture(example.0, style: .code, slips: [:])
        code.type(" ")
        #expect(source.text == example.0 + " ")
    }

    /// Sentence punctuation ends a word in Everyday as Space does. In code a
    /// period or a colon is syntax, so only Space corrects there.
    @Test(arguments: [".", ",", "!", "?", ";", ":"])
    func punctuationCorrectsTheWordBeforeItInEverydayOnly(_ mark: String) {
        let (everyday, prose) = fixture("Please teh")
        everyday.type(mark)
        #expect(prose.text == "Please the" + mark)
        let (code, source) = fixture("Please teh", style: .code)
        code.type(mark)
        #expect(source.text == "Please teh" + mark)
    }

    @Test func aCorrectionMadeByPunctuationCanBeTakenBackWithItsMark() {
        let (backspaced, first) = fixture("Please teh")
        backspaced.type(".")
        #expect(first.text == "Please the.")
        #expect(backspaced.revertibleCorrection?.original == "teh")
        backspaced.backspace()
        #expect(first.text == "Please teh")
        // The declined spelling is kept by the next mark, as by the next space.
        backspaced.type(".")
        #expect(first.text == "Please teh.")
        let (reverted, second) = fixture("Please teh")
        reverted.type(",")
        #expect(reverted.revertCorrection())
        #expect(second.text == "Please teh,")
        #expect(reverted.revertibleCorrection == nil)
    }

    /// "i.e." and the start of a web address are not sentences ending.
    @Test func abbreviationsAndAddressesStayAsTypedBeforePunctuation() {
        let (abbreviation, first) = fixture("i", slips: [:])
        for text in [".", "e", "."] { abbreviation.type(text) }
        #expect(first.text == "i.e.")
        let (comma, second) = fixture("i", slips: [:])
        comma.type(",")
        #expect(second.text == "I,")
        for (word, mark) in [("www", "."), ("http", ":"), ("https", ":")] {
            let (address, document) = fixture(word, slips: [word: "wow"])
            address.type(mark)
            #expect(document.text == word + mark)
        }
        // A word after a period with no space is part of a name or an address.
        let (domain, third) = fixture("example.teh")
        domain.type(".")
        #expect(third.text == "example.teh.")
    }

    /// "if", "for" and "let" begin statements in code and sentences in a message.
    @Test(arguments: ["if teh", "for teh", "let teh", "return teh", "echo teh"])
    func aSentenceMayBeginWithACodeWordInEveryday(_ source: String) {
        let (everyday, prose) = fixture(source)
        everyday.type(" ")
        #expect(prose.text == String(source.dropLast(3)) + "the ")
        let (code, literal) = fixture(source, style: .code)
        code.type(" ")
        #expect(literal.text == source + " ")
    }

    @Test func aTrackedWordContinuesThroughItsApostrophe() {
        // With no right context, only a word seen typed whole is corrected.
        let document = AutocorrectionProxy("")
        document.omitsRightContext = true
        let editor = engine(document)
        editor.settings.style = .everyday
        for character in "i'm" { editor.type(String(character)) }
        editor.type(" ")
        #expect(document.memory.text == "I'm ")
        // An apostrophe never starts a tracked word.
        let quoted = AutocorrectionProxy("")
        quoted.omitsRightContext = true
        let other = engine(quoted)
        other.settings.style = .everyday
        other.settings.autoPair = false
        for character in "'teh" { other.type(String(character)) }
        other.type(" ")
        #expect(quoted.memory.text == "'teh ")
    }

    @Test func thePendingCorrectionSaysWhatSpaceWillDoWithoutDoingIt() {
        let document = MemoryDocument(text: "Please teh")
        document.allowsAutocorrection = true
        let editor = engine(document)
        var calls = 0, previews = 0
        editor.correctionProvider = { word in
            calls += 1
            if editor.isPreviewingCorrection { previews += 1 }
            return ["teh": "the"][word]
        }
        // The answer needs the spelling service once, and is then kept.
        #expect(!editor.pendingCorrectionIsReady && calls == 0)
        let pending = editor.pendingCorrection
        #expect(pending?.original == "teh" && pending?.corrected == "the")
        #expect(editor.pendingCorrectionIsReady)
        // Asking again for the same text does not consult the service again.
        #expect(editor.pendingCorrection?.corrected == "the")
        #expect(calls == 1 && previews == 1)
        #expect(document.text == "Please teh")
        #expect(!editor.isPreviewingCorrection)
        // Space then does exactly that, as a real correction.
        editor.type(" ")
        #expect(document.text == "Please the ")
        #expect(calls == 2 && previews == 1)
        #expect(editor.pendingCorrection == nil)
        // Fixed spellings are previewed too, and need no service.
        let (fixed, _) = fixture("dont", slips: [:])
        #expect(fixed.pendingCorrection?.corrected == "don't")
    }

    @Test func nothingIsPendingWhereSpaceWouldCorrectNothing() {
        let (known, _) = fixture("Please the")
        #expect(known.pendingCorrection == nil)
        let (off, _) = fixture("Please teh")
        off.settings.autocorrectProse = false
        #expect(off.pendingCorrectionIsReady && off.pendingCorrection == nil)
        let (code, _) = fixture("let teh", style: .code)
        #expect(code.pendingCorrection == nil)
        let (changed, document) = fixture("Please teh")
        #expect(changed.pendingCorrection != nil)
        // The answer follows the text, not the last question.
        document.insert("m")
        #expect(!changed.pendingCorrectionIsReady)
        #expect(changed.pendingCorrection == nil)
        document.deleteBackward()
        #expect(changed.pendingCorrection?.corrected == "the")
        changed.vocabulary = UserVocabulary(["teh"])
        #expect(changed.pendingCorrection == nil)
    }

    @Test func keepingTheTypedWordDeclinesTheCorrection() {
        let (editor, document) = fixture("Please teh")
        #expect(editor.keepTypedWord())
        #expect(document.text == "Please teh ")
        #expect(editor.revertibleCorrection == nil)
        // Declined once: the same slip is still corrected next time.
        document.insert("teh")
        #expect(editor.pendingCorrection?.corrected == "the")
        // Declined twice: it is not offered again.
        #expect(editor.keepTypedWord())
        document.insert("teh")
        #expect(editor.pendingCorrection == nil)
        editor.type(" ")
        #expect(document.text == "Please teh teh teh ")
        // With nothing to decline, nothing is typed.
        let (plain, text) = fixture("Please the")
        #expect(!plain.keepTypedWord())
        #expect(text.text == "Please the")
    }

    @Test func selectionUnavailableContextAndAdjacentWordStayLiteral() {
        let selected = MemoryDocument(text: "teh", selection: NSRange(location: 0, length: 3))
        selected.allowsAutocorrection = true
        engine(selected).type(" ")
        #expect(selected.text == " ")
        let hidden = MemoryDocument(text: "teh")
        hidden.allowsAutocorrection = true
        hidden.exposesContext = false
        engine(hidden).type(" ")
        #expect(hidden.text == "teh ")
        let middle = MemoryDocument(text: "tehsuffix", cursor: 3)
        middle.allowsAutocorrection = true
        engine(middle).type(" ")
        #expect(middle.text == "teh suffix")
    }

    @Test(arguments: ["other", "teh value", "🧑🏽‍💻", "theValue", "TEH", "print", "there"])
    func unexpectedProviderResultsCannotReplaceText(_ proposed: String) {
        let document = MemoryDocument(text: "teh")
        document.allowsAutocorrection = true
        let editor = engine(document)
        editor.correctionProvider = { _ in proposed }
        editor.type(" ")
        #expect(document.text == "teh ")
    }

    @Test func immediateBackspaceRestoresOriginalAndRejectsTheGuessOnce() {
        let document = MemoryDocument(text: "Please teh")
        document.allowsAutocorrection = true
        let editor = engine(document)
        editor.type(" ")
        #expect(document.text == "Please the ")
        editor.backspace()
        #expect(document.text == "Please teh")
        editor.type(" ")
        #expect(document.text == "Please teh ")
        editor.backspace()
        #expect(document.text == "Please teh")
        editor.type(" ")
        #expect(document.text == "Please the ")
    }

    @Test func laterTypingNavigationAndFocusChangesInvalidateCorrectionUndo() {
        for change in 0..<4 {
            let document = MemoryDocument(text: "teh")
            document.allowsAutocorrection = true
            let editor = engine(document)
            editor.type(" ")
            switch change {
            case 0: editor.type("a")
            case 1: _ = editor.navigate(.left); _ = editor.navigate(.right)
            case 2: document.autocorrectionContextIdentifier = UUID()
            default: editor.invalidateAutocorrection()
            }
            editor.backspace()
            #expect(document.text == (change == 0 ? "the " : "the"))
        }
    }

    @Test func changedAnchorsPreventUndoOfAnUnrelatedWord() {
        let document = MemoryDocument(text: "first teh second", cursor: 9)
        document.allowsAutocorrection = true
        let editor = engine(document)
        editor.type(" ")
        document.insert("changed")
        editor.backspace()
        #expect(document.text == "first the change second")
    }

    @Test func staleProviderResultsCannotEditAnotherDocument() {
        let document = MemoryDocument(text: "teh")
        document.allowsAutocorrection = true
        let editor = engine(document)
        editor.correctionProvider = { _ in document.autocorrectionContextIdentifier = UUID(); return "the" }
        editor.type(" ")
        #expect(document.text == "teh ")
    }

    @Test func proxyContextEdgeNeedsObservedTyping() {
        let existing = AutocorrectionProxy("prefixteh", limit: 3)
        engine(existing).type(" ")
        #expect(existing.memory.text == "prefixteh ")
        let ownWord = AutocorrectionProxy("")
        let editor = engine(ownWord)
        for letter in "teh" { editor.type(String(letter)) }
        editor.type(" ")
        #expect(ownWord.memory.text == "the ")
        editor.backspace()
        #expect(ownWord.memory.text == "teh")
        let partial = AutocorrectionProxy("t")
        let partialEditor = engine(partial)
        partialEditor.type("e"); partialEditor.type("h"); partialEditor.type(" ")
        #expect(partial.memory.text == "teh ")
    }

    @Test func theFirstWordOfAnEmptyHostFieldIsCorrected() {
        // UIKit reports an empty field, and the end of the text, as missing
        // context rather than as empty context.
        let document = AutocorrectionProxy("")
        document.reportsNothingAsMissing = true
        let editor = engine(document)
        for letter in "teh" { editor.type(String(letter)) }
        editor.type(" ")
        #expect(document.memory.text == "the ")
        editor.backspace()
        #expect(document.memory.text == "teh")
        let chat = AutocorrectionProxy("")
        chat.reportsNothingAsMissing = true
        let prose = engine(chat)
        prose.settings.style = .everyday
        for letter in "Dont" { prose.type(String(letter)) }
        prose.type(".")
        #expect(chat.memory.text == "Don't.")
    }

    @Test func missingContextIsNoWordStartWhenTheHostHadTextThere() {
        // The host shows "pre" only once the first letter is in.
        let document = AutocorrectionProxy("pre")
        document.reportsNothingAsMissing = true
        document.hidesLeftContextUntilTyped = true
        let editor = engine(document)
        for letter in "teh" { editor.type(String(letter)) }
        editor.type(" ")
        #expect(document.memory.text == "preteh ")
        // A host that never shows its text stays literal.
        let hidden = MemoryDocument(text: "")
        hidden.allowsAutocorrection = true
        hidden.exposesContext = false
        let literal = engine(hidden)
        for letter in "teh" { literal.type(String(letter)) }
        literal.type(" ")
        #expect(hidden.text == "teh ")
    }

    @Test func replacingAFieldsOnlyTextEndsAtMissingContext() {
        // A calculator result, an emoji name or a correction can replace
        // everything in the field. Emptied, the field reads as missing.
        let sum = AutocorrectionProxy("2+2")
        sum.reportsNothingAsMissing = true
        #expect(sum.replaceTextBeforeCursor("2+2", with: "4"))
        #expect(sum.memory.text == "4")
        let removed = AutocorrectionProxy("word")
        removed.reportsNothingAsMissing = true
        #expect(removed.replaceTextBeforeCursor("word", with: ""))
        #expect(removed.memory.text.isEmpty)
        // Missing context while part of the text is still expected proves nothing.
        let hidden = AutocorrectionProxy("2+2")
        hidden.reportsNothingAsMissing = true
        hidden.hidesLeftContextAfterDeleting = true
        #expect(!hidden.replaceTextBeforeCursor("2+2", with: "4"))
        #expect(hidden.memory.text == "2+")
    }

    @Test func slidingContextCommitsOneSeparatorAndDeclinesUnverifiedUndo() {
        let document = AutocorrectionProxy("a teh", limit: 4)
        let editor = engine(document)
        editor.type(" ")
        #expect(document.memory.text == "a the ")
        // The old left anchor no longer fits; ordinary Backspace removes space.
        editor.backspace()
        #expect(document.memory.text == "a the")
    }

    @Test func declinedDeletionRollsBackOnlyVerifiedEdits() {
        for failure in 1...3 {
            let document = AutocorrectionProxy("Please teh")
            document.ignoreDeleteAt = failure
            engine(document).type(" ")
            #expect(document.memory.text == "Please teh ")
        }
    }

    @Test func declinedReplacementRestoresTheOriginalSpelling() {
        let document = AutocorrectionProxy("Please teh")
        document.ignoredInsertion = "the"
        engine(document).type(" ")
        #expect(document.memory.text == "Please teh ")
    }

    @Test func nilRightContextRequiresAnEntireObservedWord() {
        for existing in ["teh", "Please teh"] {
            let document = AutocorrectionProxy(existing)
            document.omitsRightContext = true
            engine(document).type(" ")
            #expect(document.memory.text == existing + " ")
        }
        let document = AutocorrectionProxy("")
        document.omitsRightContext = true
        let editor = engine(document)
        for character in "teh" { editor.type(String(character)) }
        editor.type(" ")
        #expect(document.memory.text == "the ")
        editor.backspace()
        #expect(document.memory.text == "teh")
        editor.type(" ")
        #expect(document.memory.text == "teh ")
    }

    @Test func externalCursorCallbacksInvalidateUndoEvenAfterReturning() {
        let document = MemoryDocument(text: "Please teh")
        document.allowsAutocorrection = true
        let editor = engine(document)
        editor.type(" ")
        document.move(by: -1)
        editor.validateAutocorrectionContext()
        document.move(by: 1)
        editor.validateAutocorrectionContext()
        editor.backspace()
        #expect(document.text == "Please the")
    }

    @Test func externalCursorCallbacksInvalidateObservedTyping() {
        let document = AutocorrectionProxy("")
        document.omitsRightContext = true
        let editor = engine(document)
        for character in "teh" { editor.type(String(character)) }
        document.move(by: -1)
        editor.validateAutocorrectionContext()
        document.move(by: 1)
        editor.validateAutocorrectionContext()
        editor.type(" ")
        #expect(document.memory.text == "teh ")
    }

    @Test func partiallyAcceptedReplacementRollsBackVerifiedInsertedText() {
        let document = AutocorrectionProxy("Please helo")
        document.maximumInsertionLength = 4
        engine(document).type(" ")
        #expect(document.memory.text == "Please helo ")
        #expect(document.deletionCount == 8)
    }

    @Test func fieldCapacityCannotTurnAnAttemptedCorrectionIntoLostSpelling() {
        let document = AutocorrectionProxy("")
        document.capacity = 4
        let editor = engine(document)
        for character in "helo" { editor.type(String(character)) }
        editor.type(" ")
        #expect(document.memory.text == "helo")
        #expect(document.deletionCount == 8)
    }

    @Test func transformedReplacementRollsBackOnlyTheObservedInsertedSegment() {
        let document = AutocorrectionProxy("Please teh")
        document.transformedInsertion = ("the", "THE")
        engine(document).type(" ")
        #expect(document.memory.text == "Please teh ")
        #expect(document.deletionCount == 6)
    }

    @Test func transformedWhitespaceCannotBecomeAFakeRollbackBoundary() {
        let document = AutocorrectionProxy(" teh")
        document.transformedInsertion = ("the", "the ")
        #expect(!document.replaceTextBeforeCursor("teh", with: "the"))
        #expect(document.memory.text == " the ")
        #expect(document.deletionCount == 3)
        let typing = AutocorrectionProxy(" teh")
        typing.transformedInsertion = ("the", "the ")
        engine(typing).type(" ")
        #expect(typing.memory.text == " the  ")
        #expect(typing.deletionCount == 3)
    }

    @Test(arguments: [(" the teh", "next the ", " the next the "), ("  teh", " y", "   y"), ("tehteh", "tehVALUE", "tehtehVALUE")])
    func repeatedAndOverlappingAnchorsDeclineRollback(_ example: (String, String, String)) {
        let document = AutocorrectionProxy(example.0)
        document.transformedInsertion = ("the", example.1)
        #expect(!document.replaceTextBeforeCursor("teh", with: "the"))
        #expect(document.memory.text == example.2)
        #expect(document.deletionCount == 3)
    }

    @Test func ignoredInsertionWithShrinkingContextCannotClaimSuccess() {
        let document = AutocorrectionProxy("theteh")
        document.ignoredInsertion = "the"
        document.shrunkenLimitAfterIgnoredInsertion = 2
        #expect(!document.replaceTextBeforeCursor("teh", with: "the"))
        // The host hid the full original anchor after the edit. Do not delete
        // or blindly add text to the unverified cursor after that point.
        #expect(document.memory.text == "the")
        #expect(document.deletionCount == 3)
    }

    @Test func ignoredInsertionAtTheStartCanRestoreOriginalWithStableNilRightContext() {
        let document = AutocorrectionProxy("")
        document.omitsRightContext = true
        let editor = engine(document)
        for character in "teh" { editor.type(String(character)) }
        document.ignoredInsertion = "the"
        document.shrunkenLimitAfterIgnoredInsertion = 2
        editor.type(" ")
        #expect(document.memory.text == "teh ")
    }

    @Test func preferenceRecordsWithoutAutocorrectKeepExistingChoices() throws {
        var settings = KeyboardSettings()
        settings.language = .python
        settings.indentation = .tabs
        settings.autocorrectProse = true
        let data = try JSONEncoder().encode(settings)
        #expect(try JSONDecoder().decode(KeyboardSettings.self, from: data).autocorrectProse)
        var legacy = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        legacy.removeValue(forKey: "proseAutocorrection")
        let restored = try JSONDecoder().decode(KeyboardSettings.self, from: JSONSerialization.data(withJSONObject: legacy))
        #expect(!restored.autocorrectProse)
        #expect(restored.language == .python)
        #expect(restored.indentation == .tabs)
    }
}

@MainActor
private final class AutocorrectionProxy: TextDocument {
    let memory: MemoryDocument
    var limit: Int
    var ignoreDeleteAt: Int?
    var ignoredInsertion: String?
    var shrunkenLimitAfterIgnoredInsertion: Int?
    var maximumInsertionLength: Int?
    var capacity: Int?
    var transformedInsertion: (String, String)?
    var omitsRightContext = false
    /// As UIKit does: no text on a side of the cursor reads as missing
    /// context, not as empty context.
    var reportsNothingAsMissing = false
    /// The text before the cursor stays hidden until something is typed.
    var hidesLeftContextUntilTyped = false
    /// The text before the cursor is hidden once anything has been deleted.
    var hidesLeftContextAfterDeleting = false
    private var insertions = 0
    private var deletions = 0
    var deletionCount: Int { deletions }
    var allowsAutocorrection: Bool { true }
    var autocorrectionContextIdentifier: UUID? { memory.autocorrectionContextIdentifier }
    init(_ text: String, limit: Int = 64) {
        memory = MemoryDocument(text: text)
        self.limit = limit
    }
    var before: String? {
        if hidesLeftContextUntilTyped && insertions == 0 { return nil }
        if hidesLeftContextAfterDeleting && deletions > 0 { return nil }
        let visible = memory.before.map { String($0.suffix(limit)) }
        return reportsNothingAsMissing && visible?.isEmpty == true ? nil : visible
    }
    var after: String? {
        if omitsRightContext { return nil }
        let visible = memory.after.map { String($0.prefix(limit)) }
        return reportsNothingAsMissing && visible?.isEmpty == true ? nil : visible
    }
    var selectedText: String? { memory.selectedText }
    func insert(_ text: String) {
        insertions += 1
        if text == ignoredInsertion {
            if let shrunkenLimitAfterIgnoredInsertion { limit = shrunkenLimitAfterIgnoredInsertion }
            return
        }
        var output = transformedInsertion.flatMap { text == $0.0 ? $0.1 : nil } ?? text
        if let maximumInsertionLength { output = String(output.prefix(maximumInsertionLength)) }
        if let capacity { output = String(output.prefix(max(0, capacity - memory.text.count))) }
        memory.insert(output)
    }
    func deleteBackward() {
        deletions += 1
        if deletions != ignoreDeleteAt { memory.deleteBackward() }
    }
    func move(by offset: Int) { memory.move(by: offset) }
}
