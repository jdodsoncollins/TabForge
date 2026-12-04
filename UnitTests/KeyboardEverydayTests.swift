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
