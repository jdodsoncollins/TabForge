import UIKit
import KeyboardCore

@MainActor
final class KeyboardViewController: UIInputViewController {
    private var keyboard: CodingKeyboardView!
    private var preferences: PreferencesStore!
    private var heightConstraint: NSLayoutConstraint?
    private var lexiconTask: Task<Void, Never>?
    /// Notes in the diagnostics list when iOS leaves `lexiconTask` unanswered.
    private var lexiconWatch: Task<Void, Never>?
    private static let lexiconAllowance: Duration = .seconds(2)
    private var notedFullAccess: Bool?
    /// Made only when in-keyboard dictation is first used.
    private var dictation: KeyboardDictation?
    /// Whether the recording that just ended gave any text to place.
    private var placedDictation = false
    /// The dictation request this keyboard is waiting on: a random number, the
    /// time, and which document asked. Never any text.
    private struct PendingDictation: Codable {
        var request: DictationRequest
        var document: UUID?
    }
    private static let dictationKey = "dictation.request.v1"
    private static let consumedKey = "dictation.consumed.v1"

    override func loadView() {
        // A custom input view adopts UIInputViewAudioFeedback for key clicks.
        let input = KeyClickInputView(frame: .zero, inputViewStyle: .keyboard)
        input.clicksEnabled = { [weak self] in self?.preferences?.settings.keyClicks ?? false }
        view = input
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        inputView?.allowsSelfSizing = true
        inputView?.autoresizingMask = [.flexibleWidth]
        // Leave the system-provided dictation key enabled. TabForge's own
        // Dictate key is offered only with Full Access: it records here, or
        // hands off to the app when recording here cannot start.
        hasDictationKey = false
        primaryLanguage = "en-US"
        // Reads, and never writes, the settings the companion app shares.
        preferences = PreferencesStore(sharing: SharedSettingsFile.appGroup().map(PreferencesStore.Sharing.read) ?? .off)
        keyboard = CodingKeyboardView(document: ProxyDocument(self), preferences: preferences)
        keyboard.hasFullAccess = hasFullAccess
        keyboard.requiresSupplementaryLexicon = true
        keyboard.needsGlobe = needsInputModeSwitchKey
        keyboard.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(keyboard)
        NSLayoutConstraint.activate([
            keyboard.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            keyboard.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            keyboard.topAnchor.constraint(equalTo: view.topAnchor),
            keyboard.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        let constraint = view.heightAnchor.constraint(equalToConstant: keyboard.desiredHeight)
        constraint.priority = .required
        constraint.isActive = true
        heightConstraint = constraint
        keyboard.onHeightChange = { [weak self] height in
            guard let self, self.heightConstraint?.constant != height else { return }
            self.heightConstraint?.constant = height
            self.inputView?.invalidateIntrinsicContentSize()
            self.view.setNeedsLayout()
        }
        keyboard.onInputModeEvent = { [weak self] sender, event in self?.handleInputModeList(from: sender, with: event) }
        keyboard.onNextKeyboard = { [weak self] in self?.advanceToNextInputMode() }
        keyboard.onDismiss = { [weak self] in self?.dismissKeyboard() }
        keyboard.onPrepareAutocorrection = { [weak self] in self?.prepareAutocorrection() }
        keyboard.onOpenLink = { [weak self] link in self?.open(link) }
        keyboard.onDictate = { [weak self] in self?.startDictation() }
        keyboard.onDictationResolved = { [weak self] in self?.finishDictation() }
        keyboard.onDictationControl = { [weak self] finish in
            guard let self else { return }
            if finish { self.finishKeyboardDictation() } else { self.stopKeyboardDictation() }
        }
        keyboard.onWordsChanged = { [weak self] words in
            guard let self, self.hasFullAccess else { return }
            self.keyboard.note(self.preferences.publishSavedWords(words) ? .wordsSaved : .wordsSaveFailed)
        }
        keyboard.note(.loaded)
        // The host app coming forward again is when dictated text arrives.
        NotificationCenter.default.addObserver(forName: .NSExtensionHostDidBecomeActive, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.collectDictation() }
        }
        keyboard.onSnippetEditingChanged = { [weak self] editing in
            guard let self else { return }
            if editing {
                // A snippet draft is not the host's text: never dictate into it.
                self.stopKeyboardDictation()
                self.cancelLexiconRequest()
            } else {
                self.prepareAutocorrection()
            }
        }
    }
    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        preferences.refresh()
        // Full Access is optional. Granting it turns on only dictation inside
        // the keyboard; every other feature stays off until chosen in the gear menu.
        keyboard.hasFullAccess = hasFullAccess
        keyboard.note(.appeared)
        if notedFullAccess != hasFullAccess {
            notedFullAccess = hasFullAccess
            keyboard.note(hasFullAccess ? .fullAccessOn : .fullAccessOff)
            switch preferences.sharedSettingsState {
            case .readable: keyboard.note(.sharedSettingsRead)
            case .noFile: keyboard.note(.sharedSettingsMissing)
            case .unreadable: keyboard.note(.sharedSettingsUnreadable)
            case .notConfigured: break
            }
        }
        keyboard.applySettings()
        // Reopening can attach to a different field without a settings change.
        keyboard.hostContextDidChange()
        keyboard.prepareLanguageResources()
        prepareAutocorrection()
        collectDictation()
    }
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        prepareAutocorrection()
        keyboard.showNextTipIfNeeded()
    }
    override func viewWillLayoutSubviews() {
        // iOS changes this as the device rotates or a Duo folds: in some
        // orientations it draws its own globe below the keyboard, in others it
        // relies on ours. Xcode's keyboard template also reads it here, before
        // each layout, rather than once when the view loads.
        keyboard?.needsGlobe = needsInputModeSwitchKey
        super.viewWillLayoutSubviews()
    }
    override func textDidChange(_ textInput: (any UITextInput)?) {
        super.textDidChange(textInput)
        keyboard?.hostContextDidChange()
    }
    override func textWillChange(_ textInput: (any UITextInput)?) {
        super.textWillChange(textInput)
        keyboard?.engine.invalidateAutocorrection()
        keyboard?.invalidateSwipeContext()
    }
    override func selectionWillChange(_ textInput: (any UITextInput)?) {
        super.selectionWillChange(textInput)
        // UITextInputDelegate reports host-owned changes, such as a tap moving
        // the cursor. A prior correction must never follow the user elsewhere.
        keyboard?.engine.invalidateAutocorrection()
        keyboard?.invalidateSwipeContext()
    }
    override func selectionDidChange(_ textInput: (any UITextInput)?) {
        super.selectionDidChange(textInput)
        keyboard?.hostContextDidChange()
    }
    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        stopKeyboardDictation()
        keyboard?.note(.disappeared)
        keyboard?.releaseTransientResources()
        cancelLexiconRequest()
    }
    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        // Also lowers the optional language features for the rest of this process.
        keyboard?.note(.memoryWarning)
        // A recording stops here to give its memory back. What it had heard
        // is placed as if the check had been tapped, so the words are not lost.
        let wasListening = dictation?.isActive == true
        if wasListening {
            dictation?.finishNow()
            keyboard?.dictationPhase = nil
        } else {
            stopKeyboardDictation()
        }
        dictation = nil
        keyboard?.handleMemoryWarning()
        cancelLexiconRequest()
        // Said after the cleanup, which clears any message on screen: a
        // recording never ends without a reason.
        if wasListening {
            keyboard?.showStatus(placedDictation
                ? "Dictation stopped early: iOS is low on memory. What it heard was kept."
                : "Dictation stopped: iOS is low on memory. Nothing was heard yet.", seconds: 5)
        }
    }
    private func open(_ link: TabForgeLink) {
        if ContainingAppOpener.open(link.url, from: self) {
            keyboard.note(.openedApp)
        } else {
            keyboard.note(.openAppFailed)
            keyboard.showStatus("Couldn’t open TabForge from here. Open the TabForge app yourself.", seconds: 5)
        }
    }

    /// Records in the keyboard, or opens the app to record when its switch is
    /// off or memory is short. For the app, the keyboard keeps only a request
    /// number, the time and which document asked, so the text can be placed
    /// on return.
    private func startDictation() {
        // Without Full Access the keyboard offers no Dictate at all: it cannot
        // record, and iOS may ignore a request to open the app without saying so.
        guard hasFullAccess else { keyboard.showStatus(CodingKeyboardView.dictateNeedsFullAccess, seconds: 5); return }
        // Pressing Dictate again while listening inserts, like the strip's check.
        if dictation?.isActive == true { finishKeyboardDictation(); return }
        if keyboard.canDictateInKeyboard { startKeyboardDictation(); return }
        // Recording in the keyboard is switched on but memory rules it out:
        // say so, so the switch never looks on while the app opens unexplained.
        if let reason = keyboard.dictationMemoryRefusal {
            keyboard.note(.dictationSkipped)
            keyboard.showStatus(reason + " Opening TabForge to dictate instead.", seconds: 5)
        }
        openAppToDictate()
    }

    /// Records in the keyboard, showing the listening strip. Any failure
    /// falls back to the app.
    private func startKeyboardDictation() {
        let recorder = dictation ?? KeyboardDictation()
        dictation = recorder
        let document = textDocumentProxy.documentIdentifier
        recorder.onStarted = { [weak self] in self?.keyboard.dictationPhase = .listening }
        recorder.onLevel = { [weak self] level in self?.keyboard.dictationLevel(level) }
        recorder.onFinished = { [weak self] heard in
            guard let self else { return }
            self.keyboard.dictationPhase = nil
            // The same replacements the app applies to dictated text.
            let text = WordsFile.apply(self.preferences.settings.replacements, to: heard)
            self.placedDictation = !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            guard self.placedDictation else { self.keyboard.showStatus("Nothing was heard"); return }
            // Text goes straight in only where the dictation began.
            if document == self.textDocumentProxy.documentIdentifier {
                self.keyboard.insertDictated(text)
            } else {
                self.keyboard.pendingDictation = text
            }
        }
        recorder.onFailed = { [weak self] failure in
            guard let self else { return }
            self.keyboard.dictationPhase = nil
            self.keyboard.note(.dictationSkipped)
            self.keyboard.showStatus(failure.message + ". Opening TabForge to dictate instead.", seconds: 5)
            self.openAppToDictate()
        }
        placedDictation = false
        keyboard.dictationPhase = .starting
        recorder.start(in: view)
    }

    /// Stops listening and inserts what was heard once the recognizer is done.
    private func finishKeyboardDictation() {
        guard let dictation, dictation.isActive else { return }
        keyboard.dictationPhase = .finishing
        dictation.finish()
    }

    private func stopKeyboardDictation() {
        dictation?.cancel()
        keyboard?.dictationPhase = nil
    }

    private func openAppToDictate() {
        let pending = PendingDictation(request: DictationRequest(), document: textDocumentProxy.documentIdentifier)
        if let data = try? JSONEncoder().encode(pending) { UserDefaults.standard.set(data, forKey: Self.dictationKey) }
        open(.dictate(pending.request.id))
    }

    /// Reads the text the app left for this keyboard's request. It is placed
    /// automatically only in the document that asked; anywhere else the bar
    /// offers it, so text never lands in the wrong field.
    private func collectDictation() {
        guard keyboard != nil, keyboard.pendingDictation == nil,
              let data = UserDefaults.standard.data(forKey: Self.dictationKey),
              let pending = try? JSONDecoder().decode(PendingDictation.self, from: data) else { return }
        guard pending.request.isCurrent() else {
            UserDefaults.standard.removeObject(forKey: Self.dictationKey)
            keyboard.note(.dictationExpired)
            return
        }
        let consumed = UserDefaults.standard.string(forKey: Self.consumedKey).flatMap(UUID.init(uuidString:))
        guard let result = DictationHandoffFile.appGroup()?.read(),
              let text = result.text(for: pending.request, consumed: consumed) else { return }
        if let document = pending.document, document == textDocumentProxy.documentIdentifier,
           (textDocumentProxy.selectedText ?? "").isEmpty {
            textDocumentProxy.insertText(text)
            keyboard.note(.dictationInserted)
            finishDictation()
            keyboard.hostContextDidChange()
        } else {
            keyboard.pendingDictation = text
        }
    }

    /// The text was placed or discarded: never offer it again.
    private func finishDictation() {
        if let data = UserDefaults.standard.data(forKey: Self.dictationKey),
           let pending = try? JSONDecoder().decode(PendingDictation.self, from: data) {
            UserDefaults.standard.set(pending.request.id.uuidString, forKey: Self.consumedKey)
        }
        UserDefaults.standard.removeObject(forKey: Self.dictationKey)
        // iOS lets the keyboard delete the app's file only with Full Access.
        // Without it the text is ignored from here on, and the app deletes
        // the file the next time it opens.
        if hasFullAccess { DictationHandoffFile.appGroup()?.remove() }
    }

    private func prepareAutocorrection() {
        guard preferences.settings.autocorrectProse, lexiconTask == nil,
              keyboard.window != nil, !keyboard.isEditingSnippet else { return }
        lexiconTask = Task { [weak self] in
            guard let self else { return }
            defer { if !Task.isCancelled { self.lexiconTask = nil } }
            guard !Task.isCancelled, self.preferences.settings.autocorrectProse,
                  self.keyboard.window != nil, !self.keyboard.isEditingSnippet else { return }
            let lexicon = await self.requestSupplementaryLexicon()
            guard !Task.isCancelled, self.preferences.settings.autocorrectProse,
                  self.keyboard.window != nil, !self.keyboard.isEditingSnippet else { return }
            self.keyboard.useSupplementaryLexicon(lexicon)
        }
        // iOS does not always answer. Seen in a Simulator just after it
        // started: the request stayed open for as long as the keyboard was
        // showing. Correction still waits, because without the list a name
        // could be changed; showing the keyboard again asks afresh. The
        // diagnostics list records the silence, once for each request, so a
        // device report can show whether a phone does the same.
        lexiconWatch?.cancel()
        lexiconWatch = Task { [weak self] in
            try? await Task.sleep(for: Self.lexiconAllowance)
            guard let self, !Task.isCancelled else { return }
            self.lexiconWatch = nil
            guard self.lexiconTask != nil, self.preferences.settings.autocorrectProse,
                  self.keyboard.window != nil, !self.keyboard.isEditingSnippet else { return }
            self.keyboard.note(.lexiconUnanswered)
        }
    }

    private func cancelLexiconRequest() {
        lexiconTask?.cancel(); lexiconTask = nil
        lexiconWatch?.cancel(); lexiconWatch = nil
    }
}
