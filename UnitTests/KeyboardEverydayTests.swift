import UIKit
import Testing
import KeyboardCore
@testable import ScriptKeyboard

/// The Everyday style, the suggestion bar, and waiting dictation. Synthetic
/// text only.
@Suite @MainActor
struct KeyboardEverydayTests {
    private func make(text: String = "", width: CGFloat = 390,
                      configure: (inout KeyboardSettings) -> Void = { _ in }) -> (CodingKeyboardView, PreferencesStore, MemoryDocument) {
        let store = PreferencesStore(local: nil)
        var settings = store.settings
        configure(&settings)
        store.settings = settings
        let document = MemoryDocument(text: text)
        let keyboard = CodingKeyboardView(document: document, preferences: store)
        keyboard.frame = CGRect(x: 0, y: 0, width: width, height: keyboard.desiredHeight)
        keyboard.layoutIfNeeded()
        return (keyboard, store, document)
    }

    private func find(_ id: String, in view: UIView) -> UIView? {
        if view.accessibilityIdentifier == id { return view }
        for child in view.subviews { if let found = find(id, in: child) { return found } }
        return nil
    }

    private func chips(in keyboard: CodingKeyboardView) -> [UIButton] {
        (0..<8).compactMap { find("keyboard.suggestion.\($0)", in: keyboard) as? UIButton }.filter { !$0.isHidden }
    }

    private func relayout(_ keyboard: CodingKeyboardView) {
        keyboard.frame.size.height = keyboard.desiredHeight
        keyboard.setNeedsLayout(); keyboard.layoutIfNeeded()
    }

    @Test func theCodeStyleKeepsItsToolbarAndTheBarIsOptional() throws {
        let (keyboard, store, _) = make()
        #expect(find("keyboard.toolbar", in: keyboard)?.isHidden == false)
        #expect(find("keyboard.suggestions", in: keyboard)?.isHidden != false)
        let plain = keyboard.desiredHeight
        store.settings.suggestionBar = true
        relayout(keyboard)
        #expect(find("keyboard.suggestions", in: keyboard)?.isHidden == false)
        #expect(keyboard.desiredHeight == plain + SuggestionBar.height)
    }

    @Test func theEverydayStyleShowsTheBarInsteadOfTheToolbar() throws {
        let (keyboard, _, document) = make { $0.style = .everyday }
        #expect(find("keyboard.toolbar", in: keyboard)?.isHidden == true)
        let bar = try #require(find("keyboard.suggestions", in: keyboard) as? SuggestionBar)
        #expect(!bar.isHidden)
        // Without the toolbar, the bar carries the gear.
        #expect(!bar.menuButton.isHidden && bar.menuButton.menu != nil)
        let key = try #require(find("key.q", in: keyboard) as? UIButton)
        key.sendActions(for: .touchDown); key.sendActions(for: .touchUpInside)
        #expect(document.text == "q")
        // Every key stays inside the keyboard and below the bar.
        for letter in "qwertyuiopasdfghjklzxcvbnm" {
            let frame = try #require(find("key.\(letter)", in: keyboard)).frame
            #expect(keyboard.bounds.contains(frame) && frame.minY >= bar.frame.maxY)
        }
    }

    @Test func terminalAndRemoteProfilesKeepTheCodeRows() {
        for profile in [CompatibilityMode.terminal, .remoteDesktop] {
            let (keyboard, _, _) = make { $0.style = .everyday; $0.compatibility = profile }
            #expect(find("keyboard.toolbar", in: keyboard)?.isHidden == false)
        }
    }

    @Test func theBarAnswersArithmeticAndATapWritesTheResult() throws {
        let (keyboard, _, document) = make(text: "total = 12 * 3") { $0.style = .everyday }
        keyboard.refreshContext()
        let bar = try #require(find("keyboard.suggestions", in: keyboard) as? SuggestionBar)
        bar.touchGuard = 0
        let chip = try #require(chips(in: keyboard).first)
        #expect(chip.title(for: .normal) == "= 36")
        chip.sendActions(for: .touchUpInside)
        #expect(document.text.contains("36") && document.text != "total = 12 * 3")
    }

    private func tap(_ id: String, in keyboard: CodingKeyboardView) throws {
        let key = try #require(find(id, in: keyboard) as? UIButton)
        key.sendActions(for: .touchDown); key.sendActions(for: .touchUpInside)
    }

    private func titles(in keyboard: CodingKeyboardView) -> [String] {
        chips(in: keyboard).compactMap { $0.title(for: .normal) }
    }

    /// "Please teh" in a field that allows correction, with a spelling service
    /// that knows one slip.
    private func correcting() throws -> (CodingKeyboardView, MemoryDocument, SuggestionBar) {
        let (keyboard, _, document) = make(text: "Please teh") { $0.style = .everyday; $0.autocorrectProse = true }
        document.allowsAutocorrection = true
        keyboard.engine.correctionProvider = { ["teh": "the"][$0] }
        // Ask at once; the wait for a pause in typing has its own test.
        keyboard.correctionPreviewDelay = .zero
        keyboard.refreshContext()
        let bar = try #require(find("keyboard.suggestions", in: keyboard) as? SuggestionBar)
        bar.touchGuard = 0
        return (keyboard, document, bar)
    }

    /// Finding a correction can take a pass over the whole word list, so the
    /// bar asks only once typing pauses, never between two key presses.
    @Test func theBarWorksOutTheCorrectionOnlyAfterTypingPauses() async throws {
        let (keyboard, _, document) = make(text: "Please te") { $0.style = .everyday; $0.autocorrectProse = true }
        document.allowsAutocorrection = true
        var asked: [String] = []
        keyboard.engine.correctionProvider = { asked.append($0); return ["teh": "the"][$0] }
        keyboard.correctionPreviewDelay = .milliseconds(50)
        try tap("key.h", in: keyboard)
        #expect(document.text == "Please teh")
        #expect(asked.isEmpty && !titles(in: keyboard).contains("the"))
        try await Task.sleep(for: .milliseconds(500))
        #expect(asked == ["teh"])
        #expect(Array(titles(in: keyboard).prefix(2)) == ["“teh”", "the"])
        // A key pressed before the pause is over drops the question: Space
        // corrects at once, and nothing is asked about the old text later.
        try tap("key.space", in: keyboard)
        for key in ["key.t", "key.e", "key.h", "key.space"] { try tap(key, in: keyboard) }
        #expect(document.text == "Please the the ")
        let afterTyping = asked
        try await Task.sleep(for: .milliseconds(500))
        #expect(asked == afterTyping)
        #expect(asked == ["teh", "teh", "teh"])
    }

    @Test func theBarSaysWhatSpaceWillChangeBeforeItHappens() throws {
        var (keyboard, document, _) = try correcting()
        #expect(Array(titles(in: keyboard).prefix(2)) == ["“teh”", "the"])
        #expect(document.text == "Please teh")
        // Space does what the bar said, and the bar then offers the way back.
        try tap("key.space", in: keyboard)
        #expect(document.text == "Please the ")
        #expect(titles(in: keyboard).first == "↩ “teh”")
        // Tapping the correction is the same as Space.
        (keyboard, document, _) = try correcting()
        chips(in: keyboard)[1].sendActions(for: .touchUpInside)
        #expect(document.text == "Please the ")
        // With autocorrect off, Space changes nothing, so nothing is announced.
        let (plain, _, text) = make(text: "Please teh") { $0.style = .everyday }
        text.allowsAutocorrection = true
        plain.engine.correctionProvider = { ["teh": "the"][$0] }
        plain.refreshContext()
        #expect(!titles(in: plain).contains("the"))
    }

    /// What the space bar shows, the value VoiceOver reads for it, and
    /// whether the key is outlined.
    private func spaceBar(in keyboard: CodingKeyboardView) throws -> (legend: String?, value: String?, outlined: Bool) {
        let space = try #require(find("key.space", in: keyboard) as? UIButton)
        return (space.subviews.compactMap { $0 as? UILabel }.first?.text, space.accessibilityValue, space.layer.borderWidth > 0)
    }

    /// The Code style has no bar unless it is turned on, and a short keyboard
    /// never has one, so the space bar itself says what it is about to change.
    @Test(arguments: [KeyboardStyle.code, .everyday])
    func theSpaceBarSaysWhatItWillChangeTheWordTo(_ style: KeyboardStyle) throws {
        let (keyboard, _, document) = make(text: "Please teh") { $0.style = style; $0.autocorrectProse = true }
        document.allowsAutocorrection = true
        keyboard.engine.correctionProvider = { ["teh": "the"][$0] }
        keyboard.correctionPreviewDelay = .zero
        let plain = try spaceBar(in: keyboard)
        #expect(plain.value == nil && !plain.outlined && keyboard.spacePreview == nil)
        keyboard.refreshContext()
        #expect(keyboard.spacePreview == "the")
        var shown = try spaceBar(in: keyboard)
        #expect(shown.legend == "→ the" && shown.value == "Changes the word to the" && shown.outlined)
        // Saying so changes nothing.
        #expect(document.text == "Please teh")
        // Space does what its label said, and the label goes back.
        try tap("key.space", in: keyboard)
        #expect(document.text == "Please the ")
        shown = try spaceBar(in: keyboard)
        #expect(shown.legend == plain.legend && shown.value == nil && !shown.outlined && keyboard.spacePreview == nil)
        // The same slip typed again is announced again, and one more letter
        // makes it another word, so the promise is withdrawn at once.
        for key in ["key.t", "key.e", "key.h"] { try tap(key, in: keyboard) }
        #expect(document.text == "Please the teh")
        #expect(try spaceBar(in: keyboard).legend == "→ the")
        try tap("key.m", in: keyboard)
        #expect(document.text == "Please the tehm")
        shown = try spaceBar(in: keyboard)
        #expect(shown.legend == plain.legend && shown.value == nil && !shown.outlined && keyboard.spacePreview == nil)

        // With autocorrect off, Space changes nothing, so it promises nothing.
        let (off, _, text) = make(text: "Please teh") { $0.style = style }
        text.allowsAutocorrection = true
        off.engine.correctionProvider = { ["teh": "the"][$0] }
        off.correctionPreviewDelay = .zero
        off.refreshContext()
        #expect(off.spacePreview == nil)
        #expect(try spaceBar(in: off).value == nil)
    }

    @Test func theSpaceBarSaysItOnAShortKeyboardWhichHasNoBar() throws {
        let (keyboard, _, document) = make(text: "Please teh") { $0.autocorrectProse = true }
        document.allowsAutocorrection = true
        keyboard.engine.correctionProvider = { ["teh": "the"][$0] }
        keyboard.correctionPreviewDelay = .zero
        keyboard.refreshContext()
        #expect(try spaceBar(in: keyboard).legend == "→ the")
        // A phone turned on its side: the keys are rebuilt and the label stays.
        keyboard.availableHostSize = CGSize(width: 852, height: 393)
        keyboard.frame = CGRect(x: 0, y: 0, width: 852, height: keyboard.desiredHeight)
        keyboard.layoutIfNeeded()
        relayout(keyboard)
        #expect(keyboard.isCompactHeight)
        #expect(find("keyboard.suggestions", in: keyboard)?.isHidden != false)
        let shown = try spaceBar(in: keyboard)
        #expect(shown.legend == "→ the" && shown.value == "Changes the word to the" && shown.outlined)
        try tap("key.space", in: keyboard)
        #expect(document.text == "Please the ")
        let after = try spaceBar(in: keyboard)
        #expect(after.value == nil && !after.outlined)
    }

    /// Like the bar, the space bar asks only once typing pauses, never
    /// between two key presses.
    @Test func theSpaceBarWaitsForAPauseInTyping() async throws {
        let (keyboard, _, document) = make(text: "Please te") { $0.autocorrectProse = true }
        document.allowsAutocorrection = true
        var asked: [String] = []
        keyboard.engine.correctionProvider = { asked.append($0); return ["teh": "the"][$0] }
        keyboard.correctionPreviewDelay = .milliseconds(50)
        try tap("key.h", in: keyboard)
        #expect(document.text == "Please teh")
        #expect(asked.isEmpty && keyboard.spacePreview == nil)
        try await Task.sleep(for: .milliseconds(500))
        #expect(asked == ["teh"] && keyboard.spacePreview == "the")
        #expect(try spaceBar(in: keyboard).legend == "→ the")
        // Typing on before a pause never asks about the words in between.
        try tap("key.space", in: keyboard)
        for key in ["key.t", "key.e", "key.h", "key.space"] { try tap(key, in: keyboard) }
        #expect(document.text == "Please the the ")
        #expect(keyboard.spacePreview == nil)
        let afterTyping = asked
        try await Task.sleep(for: .milliseconds(500))
        #expect(asked == afterTyping)
        #expect(asked == ["teh", "teh", "teh"])
        #expect(keyboard.spacePreview == nil)
    }

    @Test func theTypedWordCanBeKeptFromTheBarOrSavedByHoldingIt() throws {
        var (keyboard, document, bar) = try correcting()
        chips(in: keyboard)[0].sendActions(for: .touchUpInside)
        #expect(document.text == "Please teh ")
        #expect(!titles(in: keyboard).contains("↩ “teh”"))
        // Holding the typed word adds it to the person's words. Nothing is
        // typed, and the word is no longer due to change.
        (keyboard, document, bar) = try correcting()
        #expect(chips(in: keyboard)[0].accessibilityCustomActions?.map(\.name) == ["Add teh to your words"])
        #expect(keyboard.spacePreview == "the")
        bar.onHold?(0)
        #expect(document.text == "Please teh")
        #expect(keyboard.engine.vocabulary.contains("teh"))
        #expect(!titles(in: keyboard).contains("the"))
        #expect(keyboard.spacePreview == nil)
        try tap("key.space", in: keyboard)
        #expect(document.text == "Please teh ")
    }

    @Test func punctuationCorrectsTheWordBeforeIt() throws {
        let (keyboard, document, _) = try correcting()
        try tap("key..", in: keyboard)
        #expect(document.text == "Please the.")
        #expect(titles(in: keyboard).first == "↩ “teh”")
        chips(in: keyboard)[0].sendActions(for: .touchUpInside)
        #expect(document.text == "Please teh.")
    }

    @Test func anApostropheAfterALetterReturnsToTheLetters() throws {
        let (keyboard, _, document) = make(text: "don") { $0.style = .everyday }
        try tap("key.123", in: keyboard)
        #expect(find("key.t", in: keyboard) == nil)
        try tap("key.'", in: keyboard)
        #expect(document.text == "don'")
        #expect(find("key.ABC", in: keyboard) == nil)
        try tap("key.t", in: keyboard)
        #expect(document.text == "don't")
        // Anywhere else an apostrophe opens a quotation, and the page stays.
        try tap("key.space", in: keyboard)
        try tap("key.123", in: keyboard)
        try tap("key.'", in: keyboard)
        #expect(find("key.ABC", in: keyboard) != nil)
    }

    @Test func everydayHidesNumberHintsUntilAskedAndStillOffersTheDigitOnAHold() throws {
        let (keyboard, store, _) = make { $0.style = .everyday }
        func hints() throws -> [String] {
            try #require(find("key.q", in: keyboard) as? UIButton).subviews.compactMap { ($0 as? UILabel)?.text }
        }
        #expect(try !hints().contains("1"))
        #expect(try #require(find("key.q", in: keyboard) as? UIButton).accessibilityCustomActions?.map(\.name).contains("Type 1") == true)
        // The gear offers the Everyday choice while Everyday is showing.
        func menuTitles(_ elements: [UIMenuElement]) -> [String] {
            elements.flatMap { element in [element.title] + menuTitles((element as? UIMenu)?.children ?? []) }
        }
        let bar = try #require(find("keyboard.suggestions", in: keyboard) as? SuggestionBar)
        let offered = menuTitles(bar.menuButton.menu?.children ?? [])
        #expect(offered.contains("Show number hints in Everyday") && !offered.contains("Show number hints"))
        store.settings.showEverydayKeyHints = true
        keyboard.applySettings()
        #expect(try hints().contains("1"))
        // The Code style keeps its own setting, which starts on.
        let (code, _, _) = make()
        #expect((find("key.q", in: code) as? UIButton)?.subviews.compactMap { ($0 as? UILabel)?.text }.contains("1") == true)
    }

    @Test func everydayLeavesTheDeletingPullShortcutsOffByDefault() throws {
        func shortcuts(_ id: String, in keyboard: CodingKeyboardView) throws -> [String] {
            (try #require(find(id, in: keyboard) as? UIButton).accessibilityCustomActions ?? [])
                .map(\.name).filter { $0.hasPrefix("Shortcut: ") }
        }
        let (everyday, store, _) = make { $0.style = .everyday }
        for letter in ["d", "w", "k", "u"] { #expect(try shortcuts("key." + letter, in: everyday).isEmpty) }
        #expect(try !shortcuts("key.a", in: everyday).isEmpty)
        // One the person assigns still runs.
        store.settings.gestureOverrides = ["w": GestureAction.command(.deleteWord).rawValue]
        everyday.applySettings()
        #expect(try !shortcuts("key.w", in: everyday).isEmpty)
        let (code, _, _) = make()
        for letter in ["d", "w", "k", "u"] { #expect(try !shortcuts("key." + letter, in: code).isEmpty) }
    }

    @Test func aTapRightAfterAKeyPressDoesNotPickASuggestion() throws {
        let (keyboard, _, document) = make(text: "12 * 3") { $0.style = .everyday }
        keyboard.refreshContext()
        let bar = try #require(find("keyboard.suggestions", in: keyboard) as? SuggestionBar)
        let chip = try #require(chips(in: keyboard).first)
        bar.noteKeyTouch()
        chip.sendActions(for: .touchUpInside)
        #expect(document.text == "12 * 3")
    }

    @Test func waitingDictationIsOfferedEvenInTheCodeStyleAndInsertedOnce() throws {
        let (keyboard, _, document) = make(text: "note: ")
        var resolved = 0
        keyboard.onDictationResolved = { resolved += 1 }
        #expect(find("keyboard.suggestions", in: keyboard)?.isHidden != false)
        keyboard.pendingDictation = "synthetic words"
        relayout(keyboard)
        let bar = try #require(find("keyboard.suggestions", in: keyboard) as? SuggestionBar)
        #expect(!bar.isHidden)
        bar.touchGuard = 0
        let offers = chips(in: keyboard)
        #expect(offers.map { $0.title(for: .normal) } == ["Insert dictation", "Discard"])
        try #require(offers.first).sendActions(for: .touchUpInside)
        #expect(document.text == "note: synthetic words")
        #expect(keyboard.pendingDictation == nil && resolved == 1)
        relayout(keyboard)
        #expect(find("keyboard.suggestions", in: keyboard)?.isHidden != false)
    }

    @Test func discardingWaitingDictationLeavesTheTextAlone() throws {
        let (keyboard, _, document) = make(text: "note: ") { $0.style = .everyday }
        keyboard.pendingDictation = "synthetic words"
        relayout(keyboard)
        let bar = try #require(find("keyboard.suggestions", in: keyboard) as? SuggestionBar)
        bar.touchGuard = 0
        try #require(chips(in: keyboard).last).sendActions(for: .touchUpInside)
        #expect(document.text == "note: " && keyboard.pendingDictation == nil)
    }

    @Test func listeningShowsTheStripInTheBarsPlaceWithCancelAndInsert() throws {
        let (keyboard, _, document) = make(text: "note: ")
        var choices: [Bool] = []
        keyboard.onDictationControl = { choices.append($0) }
        let plain = keyboard.desiredHeight
        keyboard.dictationPhase = .starting
        relayout(keyboard)
        let strip = try #require(find("keyboard.dictation", in: keyboard) as? DictationStrip)
        #expect(!strip.isHidden && strip.bounds.height == SuggestionBar.height)
        #expect(find("keyboard.suggestions", in: keyboard)?.isHidden != false)
        #expect(keyboard.desiredHeight == plain + SuggestionBar.height)
        strip.touchGuard = 0
        keyboard.dictationPhase = .listening
        for level: Float in [0.2, 0.8, 0.4, 0] { keyboard.dictationLevel(level) }
        #expect(find("keyboard.dictation.level", in: keyboard)?.accessibilityValue == "Listening")
        try #require(find("keyboard.dictation.done", in: keyboard) as? UIButton).sendActions(for: .touchUpInside)
        try #require(find("keyboard.dictation.cancel", in: keyboard) as? UIButton).sendActions(for: .touchUpInside)
        #expect(choices == [true, false])
        keyboard.dictationPhase = .finishing
        #expect((find("keyboard.dictation.done", in: keyboard) as? UIButton)?.isEnabled == false)
        keyboard.dictationPhase = nil
        relayout(keyboard)
        #expect(strip.isHidden && keyboard.desiredHeight == plain && document.text == "note: ")
    }

    @Test func fullAccessFeaturesStayOffUntilEachIsTurnedOnExceptDictation() {
        var settings = KeyboardSettings()
        let granted = KeyboardCapabilities(host: .keyboardExtension(hasFullAccess: true))
        let denied = KeyboardCapabilities(host: .keyboardExtension(hasFullAccess: false))
        for feature in FullAccessFeature.allCases {
            #expect(granted.allows(feature, in: settings) == (feature == .dictation) && !denied.allows(feature, in: settings))
        }
        settings.enabledFullAccessFeatures = [.pasteKey]
        settings.setWantsFullAccessFeature(.dictation, false)
        #expect(granted.allows(.pasteKey, in: settings) && !granted.allows(.dictation, in: settings))
        #expect(!denied.allows(.pasteKey, in: settings))
    }

    @Test func dictationRecordsInTheKeyboardOnlyWithFullAccessAndItsSwitch() {
        let (keyboard, store, _) = make()
        #expect(!keyboard.canDictateInKeyboard)
        keyboard.hasFullAccess = true
        // Unless memory is short, granting Full Access is enough.
        #expect(keyboard.canDictateInKeyboard == MemoryBudget.allows(.dictation, reading: MemoryProbe.reading()))
        store.settings.setWantsFullAccessFeature(.dictation, false)
        #expect(!keyboard.canDictateInKeyboard)
        store.settings.setWantsFullAccessFeature(.dictation, true)
        keyboard.isPreview = true
        #expect(!keyboard.canDictateInKeyboard)
    }

    @Test func aMemoryRefusalSaysWhetherItIsTheDeviceOrTheMoment() {
        let fits = MemoryReading(available: 100 << 20, footprint: 30 << 20, physicalMemory: 8 << 30)
        #expect(CodingKeyboardView.dictationMemoryRefusal(reading: fits) == nil)
        // Under the RAM floor, more free memory would not help.
        let small = MemoryReading(available: 100 << 20, footprint: 30 << 20, physicalMemory: 4 << 30)
        #expect(CodingKeyboardView.dictationMemoryRefusal(reading: small) == CodingKeyboardView.dictationTooSmallDevice)
        let busy = MemoryReading(available: 20 << 20, footprint: 60 << 20, physicalMemory: 8 << 30)
        #expect(CodingKeyboardView.dictationMemoryRefusal(reading: busy)?.contains("right now") == true)
        // There is nothing to explain where recording in the keyboard is not
        // switched on: without Full Access, with its switch off, in a preview.
        let (keyboard, store, _) = make()
        #expect(keyboard.dictationMemoryRefusal == nil)
        keyboard.hasFullAccess = true
        store.settings.setWantsFullAccessFeature(.dictation, false)
        #expect(keyboard.dictationMemoryRefusal == nil)
        store.settings.setWantsFullAccessFeature(.dictation, true)
        keyboard.isPreview = true
        #expect(keyboard.dictationMemoryRefusal == nil)
    }

    @Test func dictatedTextIsHandedOverOnceAndExpires() throws {
        let url = URL.temporaryDirectory.appending(path: "handoff-\(UUID().uuidString).json", directoryHint: .notDirectory)
        defer { try? FileManager.default.removeItem(at: url) }
        let file = DictationHandoffFile(url: url)
        let request = DictationRequest()
        #expect(file.read() == nil)
        #expect(file.write(DictationResult(id: request.id, text: "synthetic words")))
        let result = try #require(file.read())
        #expect(result.text(for: request, consumed: nil) == "synthetic words")
        #expect(result.text(for: request, consumed: request.id) == nil)
        #expect(result.text(for: DictationRequest(), consumed: nil) == nil)
        file.removeIfExpired(at: Date().addingTimeInterval(DictationResult.lifetime + 60))
        #expect(file.read() == nil)
    }

    @Test func wordsSavedByTheKeyboardReachTheAppOnceAndTheFileIsRemoved() throws {
        let url = URL.temporaryDirectory.appending(path: "settings-\(UUID().uuidString).json", directoryHint: .notDirectory)
        let shared = SharedSettingsFile(url: url)
        defer {
            try? FileManager.default.removeItem(at: url)
            try? FileManager.default.removeItem(at: shared.sibling(SavedWords.fileName))
        }
        let app = PreferencesStore(local: nil, sharing: .publish(shared))
        app.settings.vocabulary = ["tmux"]
        let keyboard = PreferencesStore(local: nil, sharing: .read(shared))
        #expect(keyboard.publishSavedWords(["tmuxinator", "TMUX"]))
        #expect(app.mergeSavedWords() == 1)
        #expect(app.settings.vocabulary == ["tmux", "tmuxinator"])
        #expect(!FileManager.default.fileExists(atPath: shared.sibling(SavedWords.fileName).path))
        #expect(app.mergeSavedWords() == 0)
        // The app never publishes words through the keyboard's path, and the
        // keyboard never merges.
        #expect(!app.publishSavedWords(["x1"]) && keyboard.mergeSavedWords() == 0)
    }
}
