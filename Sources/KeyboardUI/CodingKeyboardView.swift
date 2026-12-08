import UIKit
import KeyboardCore

enum ScriptTheme {
    static let accent = UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 0.79, green: 0.94, blue: 0.48, alpha: 1)
        : UIColor(red: 0.26, green: 0.39, blue: 0.07, alpha: 1) }
}

private enum KeyAction: Equatable {
    case text(String), shift, delete, tab, space, enter, mode, symbols, globe, indent, outdent
    case navigation(NavigationKey)
    case line
    case function, modifier(KeyboardModifiers), settings, symbolPage
    case dictate, paste
}

/// What the suggestion bar's entries do when picked.
private enum BarEntry: Equatable {
    case completion(String), swipe(String)
    case emoji(query: String, alias: String, emoji: String)
    case calculation(value: String, result: Calculator.Result)
    case addWord(String), revert(original: String)
    /// What Space is about to do to the word being typed, and the way to decline it.
    case keepTyped(String), correction(String)
    case snippetNext(SnippetHint), snippetDone
    case insertDictation, discardDictation
}

@MainActor
private final class KeyButton: UIButton {
    let action: KeyAction
    let weight: CGFloat
    var touchFrame = CGRect.zero
    /// The touch area from layout alone, before any predictive adjustment.
    var baseTouchFrame = CGRect.zero
    /// Where the current touch began, in the keyboard view's coordinates.
    private(set) var touchDownPoint: CGPoint?
    let legend = UILabel()
    let hint = UILabel()
    /// Room kept between the legend and the key's sides. A key that can show
    /// a word, like the space bar, keeps more, so the word never runs edge to edge.
    var legendInset: CGFloat = 1 { didSet { if oldValue != legendInset { setNeedsLayout() } } }
    var baseColor: UIColor
    var highlightColor: UIColor
    override var isHighlighted: Bool { didSet { backgroundColor = isHighlighted ? highlightColor : baseColor } }

    init(title: String, symbol: String? = nil, hint: String? = nil, action: KeyAction, weight: CGFloat = 1, utility: Bool = false,
         palette: KeyboardPalette, cornerRadius: CGFloat = 7) {
        self.action = action; self.weight = weight
        baseColor = utility ? palette.utility : palette.key
        highlightColor = palette.pressed
        super.init(frame: .zero)
        layer.cornerRadius = cornerRadius
        layer.cornerCurve = .continuous
        backgroundColor = baseColor
        // Each key tracks one finger; separate keys never exclude one another.
        isExclusiveTouch = false
        isMultipleTouchEnabled = false
        legend.textAlignment = .center
        legend.font = .monospacedSystemFont(ofSize: 21, weight: .regular)
        legend.adjustsFontSizeToFitWidth = true
        legend.minimumScaleFactor = 0.55
        legend.textColor = palette.text
        legend.text = title
        legend.isUserInteractionEnabled = false
        addSubview(legend)
        if let symbol {
            legend.text = nil
            setImage(UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .medium)), for: .normal)
            tintColor = palette.text
        }
        self.hint.text = hint
        self.hint.font = .monospacedSystemFont(ofSize: 9, weight: .medium)
        self.hint.textColor = palette.secondary
        self.hint.textAlignment = .right
        addSubview(self.hint)
        accessibilityLabel = title
        accessibilityIdentifier = "key.\(title)"
        isAccessibilityElement = true
        accessibilityTraits.insert(.keyboardKey)
        legend.isAccessibilityElement = false
        self.hint.isAccessibilityElement = false
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        touchDownPoint = superview.map { touch.location(in: $0) }
        return super.beginTracking(touch, with: event)
    }
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        guard let superview, !touchFrame.isEmpty else { return super.point(inside: point, with: event) }
        return touchFrame.contains(convert(point, to: superview))
    }
    override var accessibilityFrame: CGRect {
        get {
            guard let superview, !touchFrame.isEmpty else { return super.accessibilityFrame }
            return UIAccessibility.convertToScreenCoordinates(touchFrame, in: superview)
        }
        set { super.accessibilityFrame = newValue }
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        legend.frame = bounds.insetBy(dx: legendInset, dy: 2)
        hint.frame = CGRect(x: 2, y: 2, width: bounds.width - 6, height: 12)
    }
}

/// Shared by the real keyboard extension and the app's editable playground.
@MainActor
final class CodingKeyboardView: UIView, UIGestureRecognizerDelegate {
    let preferences: PreferencesStore
    let engine: EditingEngine
    private let documentRouter: KeyboardDocumentRouter
    private var snippetDraft: KeyboardSnippetDraft?
    private var snippetPanel: SnippetDraftPanel?
    private var pendingSnippetClose: Bool?
    private var pendingSnippetField: Bool?
    private let cancelledSnippetReleases = NSHashTable<UIButton>.weakObjects()
    var isEditingSnippet: Bool { snippetDraft != nil }
    var onSnippetEditingChanged: ((Bool) -> Void)?
    var isPreview = false { didSet { if oldValue != isPreview { hostChanged(offeredDictate: oldValue || hasFullAccess) } } }
    /// Whether the person granted Full Access, which TabForge requests as an
    /// option. Off until they allow it in Settings.
    var hasFullAccess = false { didSet { if oldValue != hasFullAccess { hostChanged(offeredDictate: isPreview || oldValue) } } }
    /// The menus name the host and its Full Access, and whether Dictate is
    /// offered follows from them.
    private func hostChanged(offeredDictate: Bool) {
        updateMenus()
        guard offeredDictate != offersDictate else { return }
        // The Dictate shortcut is among a letter key's VoiceOver actions, and
        // the toolbar and the bar show or drop their Dictate buttons.
        rebuild(); setNeedsLayout()
    }
    /// Whether Dictate is offered at all: its toolbar key, its button in the
    /// Everyday bar, its gear menu entry and its pull-down shortcut. In another
    /// app that takes Full Access. Without it the keyboard cannot record, and
    /// iOS may refuse to open the app without saying so, which would leave a
    /// key that does nothing; the end of the gear menu says so instead. The
    /// Playground keeps its key, which explains where dictation starts.
    var offersDictate: Bool { isPreview || hasFullAccess }
    static let dictateNeedsFullAccess = "Dictate needs Full Access: Settings, General, Keyboard, Keyboards, TabForge, Allow Full Access."
    /// Previews run as app code; the extension needs Full Access, and the
    /// person's opt-in, for each feature in `FullAccessFeature`.
    private var capabilities: KeyboardCapabilities {
        KeyboardCapabilities(host: isPreview ? .companionApp : .keyboardExtension(hasFullAccess: hasFullAccess))
    }
    var onNextKeyboard: (() -> Void)?
    var onInputModeEvent: ((UIView, UIEvent) -> Void)?
    var onOpenSettings: (() -> Void)?
    /// Opens the companion app at a route. Only the extension supplies this.
    var onOpenLink: ((TabForgeLink) -> Void)?
    /// Starts dictation. The extension hands off to the app or records itself.
    var onDictate: (() -> Void)?
    /// A word was added from the bar; the extension may copy it to the app.
    var onWordsChanged: (([String]) -> Void)?
    /// Dictated text waiting for the person to place it, when it could not be
    /// inserted where the request began. Held in memory only.
    var pendingDictation: String? {
        didSet {
            guard oldValue != pendingDictation else { return }
            // The offer needs the bar, even in a layout that otherwise hides it.
            invalidateIntrinsicContentSize(); onHeightChange?(desiredHeight); setNeedsLayout()
            refreshContext()
            // A short keyboard has no bar, so the menus carry the same offer.
            updateMenus()
            if pendingDictation != nil, isCompactHeight {
                showStatus("Dictation is ready. Open Tools and settings to insert it.", seconds: 6)
            }
        }
    }
    /// Called once the pending dictation was inserted or discarded.
    var onDictationResolved: (() -> Void)?
    /// Set while the keyboard itself is listening. The suggestion bar's place
    /// then shows the listening strip: a live loudness line, Cancel and Insert.
    var dictationPhase: DictationStrip.Phase? {
        didSet {
            guard oldValue != dictationPhase else { return }
            if let dictationPhase {
                if oldValue == nil { dictationStrip.reset() }
                dictationStrip.phase = dictationPhase
            } else {
                dictationStrip.reset()
            }
            guard (oldValue == nil) != (dictationPhase == nil) else { return }
            invalidateIntrinsicContentSize(); onHeightChange?(desiredHeight); setNeedsLayout()
            refreshContext()
        }
    }
    /// Insert (true) or Cancel (false) was chosen while listening.
    var onDictationControl: ((Bool) -> Void)?
    /// One loudness reading, 0 to 1, while listening. Drawn, never kept.
    func dictationLevel(_ level: Float) { dictationStrip.push(level) }
    /// Whether dictation may record in the keyboard right now: Full Access,
    /// whose dictation switch starts on, and enough free memory.
    var canDictateInKeyboard: Bool {
        !isPreview && capabilities.allows(.dictation, in: preferences.settings)
            && MemoryBudget.allows(.dictation, reading: MemoryProbe.reading())
    }
    /// Why Dictate is about to open the app although recording in the
    /// keyboard is switched on: memory. Nil when memory is not the reason.
    var dictationMemoryRefusal: String? {
        guard !isPreview, capabilities.allows(.dictation, in: preferences.settings) else { return nil }
        return Self.dictationMemoryRefusal(reading: MemoryProbe.reading())
    }
    /// The words for a memory reading that keeps dictation out of the
    /// keyboard, or nil when the reading allows it.
    static func dictationMemoryRefusal(reading: MemoryReading) -> String? {
        guard !MemoryBudget.allows(.dictation, reading: reading) else { return nil }
        return MemoryBudget.deviceIsTooSmall(for: .dictation, reading: reading)
            ? dictationTooSmallDevice : "Too little free memory to record in the keyboard right now."
    }
    static let dictationTooSmallDevice = "This device has too little memory to record in the keyboard."
    /// Places dictated text at the cursor.
    func insertDictated(_ text: String) {
        guard !isEditingSnippet, !text.isEmpty else { return }
        engine.invalidateAutocorrection(); invalidateSwipeContext()
        engine.document.insert(text)
        note(.dictationInserted)
        updateAutoCapitalization(); refreshContext()
    }
    /// Fixed steps the keyboard noted about itself, for the diagnostics menu.
    /// Never holds typed text; kept in memory only.
    private(set) var probe = ProbeLog()
    var onDismiss: (() -> Void)?
    var onPrepareAutocorrection: (() -> Void)?
    /// The extension must protect the user's names and shortcuts before making
    /// spelling guesses. Native hosts do not request an extension lexicon.
    var requiresSupplementaryLexicon = false
    var onHeightChange: ((CGFloat) -> Void)?
    /// Stable host geometry, supplied by previews. The extension uses its scene,
    /// never its own requested height, to avoid a height feedback loop.
    var availableHostSize: CGSize? { didSet { if oldValue != availableHostSize { setNeedsLayout() } } }
    private(set) var isCompactHeight = false
    private var prefersCompactHeight = false
    private var functionLayer = false
    /// Whether iOS asks this keyboard for its own globe key. The extension
    /// updates it on every layout pass, because iOS changes it as a device
    /// rotates or a Duo folds.
    var needsGlobe = true { didSet { if oldValue != needsGlobe { rebuild() } } }
    /// iOS's own globe sits outside the keyboard, where some orientations and
    /// Duo postures leave it hard to find, and a closed Duo's outer display has
    /// none for third-party keyboards, though iOS tells the keyboard it needs
    /// none. Every keyboard wider than a phone in portrait, and every short
    /// screen, shows TabForge's globe as well. The closed Duo's keyboard is
    /// 466 pt wide, wider than any phone's 440, even where its insets leave the
    /// phone layout. Taller Face ID phones in portrait keep iOS's globe below.
    private var showsGlobeKey: Bool { needsGlobe || layout != .compact || isShortHost || bounds.width > 440 }
    /// Whether the current key grid includes the globe, so a layout pass can
    /// rebuild it when the rule above changes its answer.
    private var builtWithGlobe = false
    /// Set when a globe press began with iOS's input-mode handler, which then
    /// owns the tap (next keyboard) and the hold (the keyboard list).
    private var globePressHandledBySystem = false
    private var rows: [[KeyButton]] = []
    private let suggestionBar = SuggestionBar()
    private let dictationStrip = DictationStrip()
    private var barEntries: [BarEntry] = []
    /// The style the current key grid was built for.
    private var builtStyle = KeyboardStyle.code
    /// Top of the first key row, set by each layout pass.
    private var keysTop: CGFloat = 0
    /// The focused field's kind when the grid was last matched to it.
    private var matchedField: (identifier: UUID?, kind: HostFieldKind)?
    private struct PullGesture {
        let key: ObjectIdentifier
        let action: GestureAction
        let letter: String
        var armed = false
    }
    private var pull: PullGesture?
    private var pullLabel: UILabel?
    private var trackpadTask: Task<Void, Never>?
    private var trackpadActive = false
    private var trackpadOrigin = CGPoint.zero
    private var trackpadSteps = (x: 0, y: 0)
    /// Words added from the bar in this keyboard, loaded on first use.
    private var localWords: [String]?
    private var appliedVocabulary: [String]?
    private var appliedStarter: Bool?
    private let toolbar = UIView()
    private let gearButton = UIButton(type: .system)
    private let escapeButton = UIButton(type: .system)
    private var quickSettingsItems: [UIMenuElement] = []
    /// The Fn layer's Settings key menu. It leaves out Next keyboard: that layer
    /// only appears in short layouts, which always show the globe key, and a
    /// landscape phone has little height for the menu's quick settings.
    private var compactSettingsMenu: UIMenu?
    private let deleteLineButton = UIButton(type: .system)
    private var navigationButtons: [UIButton] = []
    private var modifierButtons: [(UIButton, KeyboardModifiers)] = []
    private var displayedSuggestions: [String] = []
    private var displayedSwipeGeneration: UInt64?
    private let statusLabel = UILabel()
    private var layout = KeyboardLayout.compact
    private var tabletopHeight: CGFloat?
    private var uppercase = false
    private var capsLock = false
    private var numbers = false
    private var moreSymbols = false
    /// The Compact symbol row's second page of operators and punctuation.
    private var symbolPage = false
    /// Shift was turned on for a sentence start rather than by the user.
    private var autoShifted = false
    private var lastSpaceTime = Date.distantPast
    private var displayedReturnLabel: String?
    private var extraToolbarButtons: [ToolbarKey: UIButton] = [:]
    @MainActor private struct AlternatesPopup {
        weak var key: KeyButton?
        let options: [String]
        let view: UIView
        let labels: [UILabel]
        /// Nil once the finger slides well away; releasing then cancels.
        var selected: Int? = 0
    }
    private var alternatesPopup: AlternatesPopup?
    private var alternatesTask: Task<Void, Never>?
    private var alternatesKey: ObjectIdentifier?
    /// The latest drag position of the key waiting on or showing alternates.
    private var alternatesTouch: CGPoint?
    private var latchedModifiers: KeyboardModifiers = []
    private var heldModifiers: KeyboardModifiers = []
    private var usedHeldModifiers: KeyboardModifiers = []
    private var modifiers: KeyboardModifiers { latchedModifiers.union(heldModifiers) }
    private struct KeyPress {
        let modifiers: KeyboardModifiers
        let uppercase: Bool
    }
    private var activeKeyPresses: Set<ObjectIdentifier> = []
    private var keyPresses: [ObjectIdentifier: KeyPress] = [:]
    /// Held keys already typed because the next key went down. Their own
    /// release ends the press and types nothing more.
    private var committedPresses: Set<ObjectIdentifier> = []
    private var ignoredModifierReleases: KeyboardModifiers = []
    /// How long typing must pause before the bar works out what Space will
    /// change. Finding a correction can take a pass over the whole word list,
    /// which must never sit between two key presses. Zero asks at once.
    var correctionPreviewDelay: Duration = .milliseconds(150)
    private var previewTask: Task<Void, Never>?
    /// The word Space is about to put in place of the one being typed, shown
    /// on the space bar itself, so it is seen in every style and height,
    /// with or without the suggestion bar.
    private(set) var spacePreview: String?
    /// The space bar's own legend, put back when there is nothing to preview.
    private var spaceLegend: String?
    private var needsKeyRebuild = false
    private var shiftHeld = false
    private var shiftUsed = false
    private var lastShiftTap = Date.distantPast
    private var lastSettings: KeyboardSettings?
    private var deleteTask: Task<Void, Never>?
    private var statusTask: Task<Void, Never>?
    private var previewLabel: UILabel?
    private var swipeTrace: [SwipePoint] = []
    private var swipePath = UIBezierPath()
    /// The bundled word list and swipe index, loaded when memory allows.
    let language = LanguageResources()
    /// Optional per-key tap offsets; empty unless the person turns learning on.
    private var touchAdaptation = TouchAdaptation()
    private var touchAdaptationLoaded = false
    private var unsavedTouchSamples = 0
    /// Words tap learning used since the keyboard last appeared, so its
    /// settings can show that it is learning. A count in memory only.
    private var tapLearningWords = 0
    @MainActor private struct SwipeAnchor {
        let identifier: UUID?
        let before: String?
        let after: String?
        init(_ document: any TextDocument) {
            identifier = document.autocorrectionContextIdentifier
            before = document.contextBeforeInput(maximumCharacters: 32)
            after = document.contextAfterInput(maximumCharacters: 32)
        }
        func matches(_ document: any TextDocument) -> Bool {
            identifier == document.autocorrectionContextIdentifier &&
                before == document.contextBeforeInput(maximumCharacters: 32) &&
                after == document.contextAfterInput(maximumCharacters: 32) && document.selectedText == nil
        }
    }
    private var swipeAnchor: SwipeAnchor?
    private var swipeBounds: CGRect?
    private var swipeCenters: [Character: SwipePoint]?
    private var swipeGeneration: UInt64 = 0
    private var swipeReplacementAnchor: SwipeAnchor?
    private var swipeWords: [String] = []
    private var lastSwipeWord: String?
    /// The letter press a swipe starts from, captured at finger-down: by the
    /// time a swipe is recognized, that press has already used a one-shot Shift
    /// and any latched modifier, and UIKit cancels it (the keys may even be
    /// rebuilt). Any other key's touch-down, or a completed press, clears it.
    private struct SwipeOrigin {
        let action: KeyAction
        let press: KeyPress
        let touch: SwipePoint?
        /// The area that received the touch, in this view's coordinates.
        let area: CGRect
    }
    private var swipeOrigin: SwipeOrigin?
    /// Where the current swipe began, and whether the finger has left that key.
    private var swipeStart: SwipeOrigin?
    private var swipeLeftStartKey = false
    private let swipeLayer = CAShapeLayer()
    private var scrubTranslation: CGFloat = 0
    private var isScrubbing = false
    private var palette: KeyboardPalette = .resolve(.standard)
    private var feedback: (generator: UIImpactFeedbackGenerator, strength: HapticStrength)?
    private var proseCorrector: ProseAutocorrector?
    private var correctionDocument: UUID?
    private var supplementaryProtectedWords: Set<String> = []
    private var hasSupplementaryLexicon = false

    init(document: any TextDocument, preferences: PreferencesStore) {
        self.preferences = preferences
        let router = KeyboardDocumentRouter(host: document)
        self.documentRouter = router
        self.engine = EditingEngine(document: router, settings: preferences.settings)
        // The extension controller / text-input host owns the input-view shell.
        // A plain renderer also avoids creating UIKit input-service content for
        // every settings preview or layout demo.
        super.init(frame: CGRect(x: 0, y: 0, width: 390, height: 350))
        router.onLocalChange = { [weak self] in
            guard let self, let draft = self.snippetDraft else { return }
            self.snippetPanel?.update(draft)
        }
        router.onLimit = { [weak self] in self?.showStatus("Snippet names allow 80 characters; text allows 4,096") }
        engine.correctionProvider = { [weak self] word in
            guard let self else { return nil }
            guard !self.isEditingSnippet else { return nil }
            guard !self.requiresSupplementaryLexicon || self.hasSupplementaryLexicon else {
                // Loading is asynchronous; keep this word literal and retry
                // preparation after dismissal or memory-pressure cleanup.
                if !self.engine.isPreviewingCorrection { self.onPrepareAutocorrection?() }
                return nil
            }
            let identifier = self.engine.document.autocorrectionContextIdentifier
            if self.proseCorrector == nil || self.correctionDocument != identifier {
                self.proseCorrector = ProseAutocorrector(protectedWords: self.supplementaryProtectedWords)
                self.correctionDocument = identifier
            }
            return self.correction(for: word)
        }
        language.onChange = { [weak self] in
            guard let self else { return }
            self.engine.lexicon = self.language.lexicon
            self.engine.wordPairs = self.preferences.settings.contextPrediction ? self.language.pairs : nil
            self.refreshContext()
        }
        language.onStep = { [weak self] step in self?.note(step) }
        accessibilityIdentifier = "keyboard.surface"
        accessibilityValue = layout.rawValue
        autoresizingMask = [.flexibleWidth]
        isMultipleTouchEnabled = true
        toolbar.isMultipleTouchEnabled = true
        applyBackground()
        toolbar.accessibilityIdentifier = "keyboard.toolbar"
        addSubview(toolbar)
        suggestionBar.isHidden = true
        suggestionBar.onSelect = { [weak self] index in self?.selectBarEntry(index) }
        suggestionBar.onHold = { [weak self] index in self?.holdBarEntry(index) }
        suggestionBar.dictateButton.addAction(UIAction { [weak self] _ in self?.startDictation() }, for: .touchUpInside)
        addSubview(suggestionBar)
        dictationStrip.isHidden = true
        dictationStrip.onCancel = { [weak self] in self?.onDictationControl?(false) }
        dictationStrip.onFinish = { [weak self] in self?.onDictationControl?(true) }
        addSubview(dictationStrip)
        gearButton.tintColor = .label
        gearButton.showsMenuAsPrimaryAction = true
        toolbar.addSubview(gearButton)
        gearButton.setImage(UIImage(systemName: "gearshape"), for: .normal)
        gearButton.accessibilityLabel = "Tools and settings"
        gearButton.accessibilityIdentifier = "keyboard.quickSettings"
        escapeButton.setTitle("Esc", for: .normal)
        escapeButton.titleLabel?.font = .monospacedSystemFont(ofSize: 12, weight: .medium)
        escapeButton.titleLabel?.adjustsFontSizeToFitWidth = true
        escapeButton.titleLabel?.minimumScaleFactor = 0.7
        escapeButton.accessibilityLabel = "Escape"
        escapeButton.accessibilityUserInputLabels = ["Esc", "Escape"]
        escapeButton.accessibilityIdentifier = "keyboard.escape"
        escapeButton.accessibilityTraits.insert(.keyboardKey)
        escapeButton.isExclusiveTouch = false
        escapeButton.addAction(UIAction { [weak self, weak escapeButton] _ in
            guard let self, let button = escapeButton else { return }; self.beginToolbarPress(button)
        }, for: .touchDown)
        escapeButton.addAction(UIAction { [weak self, weak escapeButton] _ in
            guard let self, let button = escapeButton else { return }; self.finishToolbarPress(button, action: .navigation(.escape))
        }, for: .touchUpInside)
        escapeButton.addAction(UIAction { [weak self, weak escapeButton] _ in
            guard let self, let button = escapeButton else { return }; self.finishToolbarPress(button, cancelled: true)
        }, for: [.touchCancel, .touchUpOutside])
        toolbar.addSubview(escapeButton)
        for key in ToolbarKey.allCases where key == .tab || key.text != nil {
            let button = UIButton(type: .system)
            let name = String(key.title.split(separator: " ").first ?? "")
            if let text = key.text {
                button.setTitle(text, for: .normal)
                button.titleLabel?.font = .monospacedSystemFont(ofSize: 18, weight: .medium)
                button.accessibilityUserInputLabels = [name, text]
            } else {
                button.setImage(UIImage(systemName: "arrow.right.to.line", withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .medium)), for: .normal)
            }
            button.accessibilityLabel = name
            button.accessibilityIdentifier = "keyboard.toolbar.\(key.rawValue)"
            button.accessibilityTraits.insert(.keyboardKey)
            button.isExclusiveTouch = false
            let action: KeyAction = key.text.map { .text($0) } ?? .tab
            button.addAction(UIAction { [weak self, weak button] _ in
                guard let self, let button else { return }; self.beginToolbarPress(button)
            }, for: .touchDown)
            button.addAction(UIAction { [weak self, weak button] _ in
                guard let self, let button else { return }; self.finishToolbarPress(button, action: action)
            }, for: .touchUpInside)
            button.addAction(UIAction { [weak self, weak button] _ in
                guard let self, let button else { return }; self.finishToolbarPress(button, cancelled: true)
            }, for: [.touchCancel, .touchUpOutside])
            button.isHidden = true
            toolbar.addSubview(button); extraToolbarButtons[key] = button
        }
        // An optional globe in the toolbar, which stays in view in every
        // full-height layout. It behaves like the globe key.
        let globe = UIButton(type: .system)
        globe.setImage(UIImage(systemName: "globe", withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .medium)), for: .normal)
        globe.accessibilityLabel = "Next keyboard"
        globe.accessibilityUserInputLabels = ["Next keyboard", "Globe"]
        globe.accessibilityIdentifier = "keyboard.toolbar.\(ToolbarKey.nextKeyboard.rawValue)"
        globe.accessibilityTraits.insert(.keyboardKey)
        globe.isExclusiveTouch = false
        globe.addAction(UIAction { [weak self, weak globe] _ in
            guard let self, let globe else { return }; self.beginToolbarPress(globe, consumesModifiers: false)
        }, for: .touchDown)
        globe.addAction(UIAction { [weak self, weak globe] _ in
            guard let self, let globe else { return }; self.finishToolbarPress(globe, action: .globe)
        }, for: .touchUpInside)
        globe.addAction(UIAction { [weak self, weak globe] _ in
            guard let self, let globe else { return }; self.finishToolbarPress(globe, cancelled: true)
        }, for: [.touchCancel, .touchUpOutside])
        globe.addTarget(self, action: #selector(globeEvent(_:event:)), for: .allTouchEvents)
        globe.isHidden = true
        toolbar.addSubview(globe); extraToolbarButtons[.nextKeyboard] = globe
        let tools: [(ToolbarKey, String, String, KeyAction)] = [
            (.dictate, "mic", "Dictate", .dictate), (.paste, "doc.on.clipboard", "Paste", .paste)
        ]
        for (key, symbol, name, action) in tools {
            let button = UIButton(type: .system)
            button.setImage(UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .medium)), for: .normal)
            button.accessibilityLabel = name
            button.accessibilityIdentifier = "keyboard.toolbar.\(key.rawValue)"
            button.accessibilityTraits.insert(.keyboardKey)
            button.isExclusiveTouch = false
            button.addAction(UIAction { [weak self, weak button] _ in
                guard let self, let button else { return }; self.beginToolbarPress(button, consumesModifiers: false)
            }, for: .touchDown)
            button.addAction(UIAction { [weak self, weak button] _ in
                guard let self, let button else { return }; self.finishToolbarPress(button, action: action)
            }, for: .touchUpInside)
            button.addAction(UIAction { [weak self, weak button] _ in
                guard let self, let button else { return }; self.finishToolbarPress(button, cancelled: true)
            }, for: [.touchCancel, .touchUpOutside])
            button.isHidden = true
            toolbar.addSubview(button); extraToolbarButtons[key] = button
        }
        deleteLineButton.tintColor = .label
        deleteLineButton.accessibilityIdentifier = "keyboard.deleteLine"
        deleteLineButton.isExclusiveTouch = false
        deleteLineButton.addAction(UIAction { [weak self] _ in
            guard let self else { return }; self.beginToolbarPress(self.deleteLineButton)
        }, for: .touchDown)
        deleteLineButton.addAction(UIAction { [weak self] _ in
            guard let self else { return }; self.finishToolbarPress(self.deleteLineButton, action: .line)
        }, for: .touchUpInside)
        deleteLineButton.addAction(UIAction { [weak self] _ in
            guard let self else { return }; self.finishToolbarPress(self.deleteLineButton, cancelled: true)
        }, for: [.touchCancel, .touchUpOutside])
        toolbar.addSubview(deleteLineButton)
        for (key, symbol) in [(NavigationKey.left, "arrow.left"), (.down, "arrow.down"), (.up, "arrow.up"), (.right, "arrow.right")] {
            let button = UIButton(type: .system)
            button.setImage(UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .medium)), for: .normal)
            button.accessibilityLabel = key.rawValue.capitalized + " arrow"
            button.accessibilityIdentifier = "keyboard.arrow.\(key.rawValue)"
            button.accessibilityTraits.insert(.keyboardKey)
            button.isExclusiveTouch = false
            button.addAction(UIAction { [weak self, weak button] _ in
                guard let self, let button else { return }; self.beginToolbarPress(button)
            }, for: .touchDown)
            button.addAction(UIAction { [weak self, weak button] _ in
                guard let self, let button else { return }; self.finishToolbarPress(button, action: .navigation(key))
            }, for: .touchUpInside)
            button.addAction(UIAction { [weak self, weak button] _ in
                guard let self, let button else { return }; self.finishToolbarPress(button, cancelled: true)
            }, for: [.touchCancel, .touchUpOutside])
            toolbar.addSubview(button); navigationButtons.append(button)
        }
        for (modifier, title, name) in [(KeyboardModifiers.control, "Ctrl", "Control"), (.option, "⌥", "Option"), (.command, "⌘", "Command")] {
            let button = UIButton(type: .system)
            button.setTitle(title, for: .normal)
            button.titleLabel?.font = .systemFont(ofSize: title == "Ctrl" ? 12 : 22, weight: .medium)
            button.titleLabel?.adjustsFontSizeToFitWidth = true
            button.layer.cornerRadius = 6
            button.accessibilityLabel = name
            button.accessibilityIdentifier = "keyboard.modifier.\(name.lowercased())"
            button.isAccessibilityElement = true
            button.accessibilityTraits.insert([.button, .keyboardKey])
            button.accessibilityUserInputLabels = [title, name]
            button.titleLabel?.isAccessibilityElement = false
            button.accessibilityHint = "Tap for the next key, or hold while pressing other keys. Tap again to cancel. Support depends on the input profile and host app."
            button.isExclusiveTouch = false
            button.addAction(UIAction { [weak self, weak button] _ in
                guard let self, let button else { return }; self.beginToolbarPress(button, consumesModifiers: false); self.beginModifier(modifier)
            }, for: .touchDown)
            button.addAction(UIAction { [weak self, weak button] _ in
                guard let self, let button else { return }; self.finishToolbarPress(button, action: .modifier(modifier))
            }, for: .touchUpInside)
            button.addAction(UIAction { [weak self, weak button] _ in
                guard let self, let button else { return }; self.finishToolbarPress(button, action: .modifier(modifier), cancelled: true)
            }, for: [.touchCancel, .touchUpOutside])
            toolbar.addSubview(button); modifierButtons.append((button, modifier))
        }
        statusLabel.accessibilityIdentifier = "keyboard.status"
        statusLabel.isUserInteractionEnabled = false
        statusLabel.font = .systemFont(ofSize: 11, weight: .medium)
        statusLabel.numberOfLines = 2
        statusLabel.textAlignment = .center
        statusLabel.textColor = palette.accent
        statusLabel.backgroundColor = palette.callout
        statusLabel.layer.cornerRadius = 10
        statusLabel.layer.cornerCurve = .continuous
        statusLabel.clipsToBounds = true
        statusLabel.isHidden = true
        toolbar.addSubview(statusLabel)
        swipeLayer.strokeColor = palette.accent.resolvedColor(with: traitCollection).cgColor
        swipeLayer.lineWidth = 3
        swipeLayer.fillColor = UIColor.clear.cgColor
        swipeLayer.lineCap = .round
        swipeLayer.actions = ["path": NSNull(), "strokeColor": NSNull()]
        layer.addSublayer(swipeLayer)
        let pan = UIPanGestureRecognizer(target: self, action: #selector(handleSwipe(_:)))
        pan.delegate = self
        pan.maximumNumberOfTouches = 1
        pan.delaysTouchesBegan = false
        pan.delaysTouchesEnded = false
        addGestureRecognizer(pan)
        registerForTraitChanges([UITraitUserInterfaceStyle.self, UITraitLegibilityWeight.self, UITraitPreferredContentSizeCategory.self]) { (view: CodingKeyboardView, _: UITraitCollection) in
            view.swipeLayer.strokeColor = view.palette.accent.resolvedColor(with: view.traitCollection).cgColor
            view.updateKeyFonts()
            view.updateModifierButtons()
            view.showSpacePreview()
            if let draft = view.snippetDraft {
                view.snippetPanel?.update(draft); view.setNeedsLayout()
                view.onHeightChange?(view.desiredHeight)
            }
        }
        applySettings()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric, height: desiredHeight)
    }
    var desiredHeight: CGFloat {
        // Keep the requested height independent from any temporary host clipping.
        tabletopHeight ?? ((prefersCompactHeight ? 4 * (44 + 4) : chromeHeight + CGFloat(fullRowCount) * (rowKeyHeight + 6)) + 8 + safeAreaInsets.top + safeAreaInsets.bottom + snippetPanelHeight)
    }
    private var snippetPanelHeight: CGFloat { snippetPanel?.preferredHeight ?? 0 }
    private var fullRowCount: Int {
        if activeStyle == .everyday { return 4 + (showsNumberRow ? 1 : 0) }
        return 5 + (layout == .tabletop ? 1 : 0) + (showsNumberRow ? 1 : 0)
    }
    /// The rows in use. Everyday applies to the Code editor profile only: its
    /// rows have no Tab, Escape or modifiers for a terminal. A Duo's lower
    /// panel and the snippet editor keep the Code rows.
    private var activeStyle: KeyboardStyle {
        let settings = preferences.settings
        guard !isEditingSnippet, settings.compatibility == .editor, tabletopHeight == nil else { return .code }
        if settings.labs.contains(.autoStyle) {
            return engine.document.capitalizesSentences ? .everyday : .code
        }
        return settings.style
    }
    /// Whether the suggestion bar belongs in a full-height layout.
    private var wantsBar: Bool {
        !isEditingSnippet && (activeStyle == .everyday || preferences.settings.suggestionBar || pendingDictation != nil || dictationPhase != nil)
    }
    private var showsBar: Bool { wantsBar && !isCompactHeight }
    /// Height above the key rows in a full-height layout: the Code toolbar,
    /// the suggestion bar, or both.
    private var chromeHeight: CGFloat {
        (activeStyle == .code ? 44 : 0) + (wantsBar ? SuggestionBar.height : 0)
    }
    /// The settings the engine works with: the person's, in the active style.
    private var effectiveSettings: KeyboardSettings {
        var settings = preferences.settings
        settings.style = activeStyle
        return settings
    }
    /// Host height in points, when the scene reports one.
    private var hostHeight: CGFloat?
    /// The automatic number row needs a tall host as well as a wide one. A
    /// wide but short screen, such as a closed Duo, keeps the q–p digits.
    private var showsNumberRow: Bool {
        guard !numbers else { return false }
        if preferences.settings.showNumberRow { return true }
        return layout != .compact && !isShortHost
    }
    private var isShortHost: Bool { (hostHeight ?? .infinity) < 760 }
    /// A phone-width keyboard at least as wide as the largest iPhones', where
    /// the system keyboard spaces its rows 56 pt apart. A closed Duo is one.
    private var isWideHost = false
    /// Short screens (an iPhone SE or a closed Duo) trade 6 pt per row for
    /// editor space in the Code style; the chosen key size still orders the
    /// three options. Everyday has one row fewer and no toolbar, so it keeps
    /// full-size rows there, and on a wide short screen the Balanced size
    /// matches the system keyboard's 56 pt from one row to the next.
    private var rowKeyHeight: CGFloat {
        let size = CGFloat(preferences.settings.keySize.height)
        guard isShortHost else { return size }
        return activeStyle == .everyday ? size + (isWideHost ? 2 : 0) : size - 6
    }
    /// The System appearance follows the trait collection iOS gives the
    /// keyboard, which changes live with the system keyboard's glass. Pinning a
    /// style from the host's `keyboardAppearance` went stale when the device
    /// switched between light and dark with the keyboard open.
    private func applyAppearance() {
        switch preferences.settings.theme.usesDarkPalette ? .dark : preferences.settings.appearance {
        case .system: overrideUserInterfaceStyle = .unspecified
        case .light: overrideUserInterfaceStyle = .light
        case .dark: overrideUserInterfaceStyle = .dark
        }
    }
    func applySettings() {
        // SwiftUI updates the editor for cursor and focus changes as well as
        // preferences. Avoid touching every control or rescanning suggestions
        // when no preference changed; text/selection events refresh context.
        guard preferences.settings != lastSettings else { return }
        invalidateSwipeContext()
        if !preferences.settings.learnTapPositions {
            touchAdaptation = TouchAdaptation(); unsavedTouchSamples = 0; tapLearningWords = 0
            // Also on the first pass in a new process: the app may have turned
            // learning off while the keyboard was closed, and off means erased.
            if lastSettings?.learnTapPositions != false { preferences.eraseTouchAdaptation() }
        }
        if !preferences.settings.swipeTyping || !preferences.settings.smartEditingEnabled { language.dropSwipeIndex() }
        if !needsLanguageResources { language.release() }
        applyVocabulary()
        engine.invalidateAutocorrection()
        if !preferences.settings.autocorrectProse {
            proseCorrector = nil; correctionDocument = nil; supplementaryProtectedWords = []
            hasSupplementaryLexicon = false
        } else if lastSettings?.autocorrectProse != true && !isEditingSnippet { onPrepareAutocorrection?() }
        engine.settings = isEditingSnippet ? snippetInputSettings : effectiveSettings
        if lastSettings?.theme != preferences.settings.theme { palette = .resolve(preferences.settings.theme) }
        suggestionBar.apply(palette)
        dictationStrip.apply(palette)
        applyAppearance()
        applyBackground()
        for button in allToolbarButtons { button.tintColor = palette.text }
        statusLabel.textColor = palette.accent
        statusLabel.backgroundColor = palette.callout
        swipeLayer.strokeColor = palette.accent.resolvedColor(with: traitCollection).cgColor
        if lastSettings?.compatibility != preferences.settings.compatibility { clearModifiers() }
        updateModifierButtons()
        if preferences.settings != lastSettings {
            lastSettings = preferences.settings
            rebuild()
            updateMenus()
        }
        if window != nil { prepareLanguageResources() }
        refreshContext()
    }

    /// Whether any feature that is turned on uses the bundled word list.
    private var needsLanguageResources: Bool {
        let settings = preferences.settings
        guard settings.smartEditingEnabled else { return false }
        return settings.autocorrectProse || settings.swipeTyping
            || (settings.suggestions && (wantsBar || activeStyle == .everyday))
            || settings.labs.contains(.predictiveTargets) || settings.labs.contains(.emojiShortcodes)
    }

    /// The person's words from the app, the words added in this keyboard, and
    /// the starter terms when they are on.
    private func applyVocabulary() {
        let settings = preferences.settings
        if localWords == nil { localWords = isPreview ? [] : preferences.loadLocalWords() }
        // A word the app's list now holds no longer needs the keyboard's copy.
        let shared = UserVocabulary(settings.vocabulary)
        if let local = localWords, local.contains(where: shared.contains) {
            localWords = local.filter { !shared.contains($0) }
            preferences.saveLocalWords(localWords ?? [])
        }
        let own = settings.vocabulary + (localWords ?? [])
        guard own != appliedVocabulary || appliedStarter != settings.starterVocabulary else { return }
        appliedVocabulary = own; appliedStarter = settings.starterVocabulary
        var vocabulary = UserVocabulary(own)
        if settings.starterVocabulary { vocabulary = vocabulary.merging(.starter) }
        engine.vocabulary = vocabulary
        language.setExtraWords(vocabulary.lexiconWords)
    }

    /// Adds a word from the suggestion bar. In the app's previews it joins
    /// the app's list; in the keyboard it stays in the keyboard's own storage
    /// unless the person turned on saving to the app with Full Access.
    /// Places or drops dictated text that was waiting for the person's choice.
    private func resolvePendingDictation(insert: Bool) {
        guard let text = pendingDictation else { return }
        if insert {
            engine.invalidateAutocorrection(); invalidateSwipeContext()
            engine.document.insert(text)
        }
        note(insert ? .dictationInserted : .dictationSkipped)
        pendingDictation = nil
        onDictationResolved?()
    }

    private func addWord(_ word: String) {
        guard let cleaned = UserVocabulary.cleaned(word), !engine.vocabulary.contains(cleaned) else { return }
        if isPreview {
            preferences.settings.vocabulary.append(cleaned)
            applySettings()
        } else {
            var words = localWords ?? preferences.loadLocalWords()
            guard words.count < UserVocabulary.maximumTerms else { showStatus("Your word list is full"); return }
            words.append(cleaned)
            localWords = words
            preferences.saveLocalWords(words)
            applyVocabulary()
            if capabilities.allows(.saveWords, in: preferences.settings) { onWordsChanged?(words) }
        }
        showStatus("Added “\(cleaned)” to your words")
    }

    /// Notes a fixed step for the diagnostics menu, with current memory use.
    func note(_ step: ProbeStep) { probe.note(step, footprint: MemoryProbe.footprint()) }

    private func makeKey(_ title: String, symbol: String? = nil, hint: String? = nil, _ action: KeyAction, weight: CGFloat = 1, utility: Bool = false) -> KeyButton {
        let key = KeyButton(title: title, symbol: symbol, hint: preferences.settings.showsKeyHints(in: builtStyle) ? hint : nil, action: action, weight: weight,
                            utility: utility, palette: palette, cornerRadius: keyCornerRadius)
        if case .text(let value) = action, "{}[]<>()".contains(value) { key.legend.textColor = palette.accent }
        let names = ["{": "Open brace", "}": "Close brace", "[": "Open square bracket", "]": "Close square bracket", "<": "Less than", ">": "Greater than", "(": "Open parenthesis", ")": "Close parenthesis"]
        key.accessibilityLabel = names[title] ?? title
        key.accessibilityUserInputLabels = [title, key.accessibilityLabel ?? title]
        if action == .settings {
            key.showsMenuAsPrimaryAction = true
            key.menu = compactSettingsMenu
            key.accessibilityLabel = "Tools and settings"
            key.accessibilityUserInputLabels = [title, "Tools and settings"]
        }
        if case .modifier(let modifier) = action {
            key.accessibilityLabel = modifier == .control ? "Control" : title
            key.accessibilityUserInputLabels = [title, key.accessibilityLabel ?? title]
            key.accessibilityHint = "Tap for the next key, or hold while pressing other keys. Tap again to cancel."
        }
        if case .text(let value) = action, !utility {
            let options = KeyAlternates.alternates(for: value)
            if !options.isEmpty {
                key.accessibilityCustomActions = options.map { option in
                    UIAccessibilityCustomAction(name: "Type " + option) { [weak self] _ in
                        self?.perform(.text(option), capturedModifiers: [], capturedUppercase: false); return self != nil
                    }
                }
            }
        }
        if case .text(let value) = action, !utility, value.count == 1, !isEditingSnippet {
            // The pull-down shortcut, for people who do not use the gesture.
            let letter = value.lowercased()
            let gesture = gestureAction(for: letter, settings: engine.settings)
            if let label = KeyGestureMap.label(for: gesture, letter: letter) {
                key.accessibilityCustomActions = (key.accessibilityCustomActions ?? []) + [
                    UIAccessibilityCustomAction(name: "Shortcut: " + label) { [weak self] _ in
                        self?.runGesture(gesture, letter: letter); return self != nil
                    }
                ]
            }
        }
        if action == .symbolPage {
            key.accessibilityLabel = symbolPage ? "Brackets" : "More symbols"
            key.accessibilityUserInputLabels = [title, key.accessibilityLabel ?? title]
            key.accessibilityHint = "Switch the symbol row between brackets and operators."
            key.accessibilityIdentifier = "key.symbolPage"
        }
        if action == .function {
            key.accessibilityLabel = "Function layer"
            key.accessibilityUserInputLabels = ["Fn", "Function layer"]
            key.accessibilityHint = "Switch between typing and editing keys without changing keyboard height."
            key.accessibilityValue = functionLayer ? "Editing keys" : "Typing keys"
            if functionLayer { key.accessibilityTraits.insert(.selected) }
        }
        if action == .shift {
            key.accessibilityHint = "Double-tap for Caps Lock, or use the Caps Lock accessibility action."
            key.accessibilityCustomActions = [UIAccessibilityCustomAction(name: capsLock ? "Turn Caps Lock off" : "Turn Caps Lock on") { [weak self] _ in
                self?.toggleCapsLock(); return self != nil
            }]
        }
        key.addAction(UIAction { [weak self, weak key] _ in
            guard let self, let key else { return }
            if self.consumeCancelledSnippetRelease(key) { self.finishPress(key); return }
            // Typed already, when the next key went down. That key may be
            // showing its preview now, so leave the preview alone.
            if self.committedPresses.contains(ObjectIdentifier(key)) { self.finishPress(key); return }
            self.hidePreview()
            if self.finishAlternates(for: key) { return }
            if self.finishPull(for: key) || self.endTrackpad(for: key) { return }
            if key.action == .shift {
                self.shiftHeld = false
                if !self.shiftUsed { self.perform(.shift) }
                else { self.needsKeyRebuild = true }
                self.shiftUsed = false
            } else if case .modifier(let modifier) = key.action {
                self.endModifier(modifier, cancelled: false)
            } else {
                let press = self.keyPresses[ObjectIdentifier(key)]
                self.perform(key.action, capturedModifiers: press?.modifiers, capturedUppercase: press?.uppercase,
                             touch: self.tapPoint(key))
            }
            self.finishPress(key)
        }, for: .touchUpInside)
        key.addAction(UIAction { [weak self, weak key] _ in
            guard let self, let key else { return }
            self.suggestionBar.noteKeyTouch()
            self.dictationStrip.noteKeyTouch()
            // The click comes first, so typing a held key never delays it.
            self.playKeyFeedback()
            self.commitHeldKeys(before: key)
            self.beginPress(key)
            self.showPreview(for: key)
            if key.action == .delete, self.keyPresses[ObjectIdentifier(key)]?.modifiers.isEmpty == true { self.startDeleting() }
            self.scheduleAlternates(for: key)
            self.beginPull(for: key)
            self.scheduleTrackpad(for: key)
        }, for: .touchDown)
        key.addAction(UIAction { [weak self, weak key] _ in
            guard let self, let key else { return }
            if self.committedPresses.contains(ObjectIdentifier(key)) { self.finishPress(key); return }
            self.cancelPress(key)
        }, for: .touchCancel)
        key.addAction(UIAction { [weak self, weak key] _ in
            guard let self, let key else { return }
            if self.committedPresses.contains(ObjectIdentifier(key)) { self.finishPress(key); return }
            // Sliding onto the alternates callout leaves the key's own area.
            if !self.consumeCancelledSnippetRelease(key), self.finishAlternates(for: key) { return }
            // A pull ends below the key, and the trackpad wanders anywhere.
            if self.finishPull(for: key) || self.endTrackpad(for: key) { return }
            self.cancelPress(key)
        }, for: .touchUpOutside)
        key.addTarget(self, action: #selector(keyDragged(_:event:)), for: [.touchDragInside, .touchDragOutside])
        if action == .globe { key.addTarget(self, action: #selector(globeEvent(_:event:)), for: .allTouchEvents) }
        if action == .space {
            let pan = UIPanGestureRecognizer(target: self, action: #selector(scrubCursor(_:)))
            pan.delegate = self
            pan.maximumNumberOfTouches = 1
            pan.delaysTouchesBegan = false
            pan.delaysTouchesEnded = false
            key.addGestureRecognizer(pan)
        }
        addSubview(key)
        return key
    }

    private func textKeys(_ values: [String]) -> [KeyButton] { values.map { makeKey($0, .text($0)) } }

    /// Keys that take part in rollover: the ones that type a character.
    private static func typesCharacter(_ action: KeyAction) -> Bool {
        if case .text = action { return true }
        return action == .space
    }

    /// Rollover. A character key still held when the next key goes down is
    /// typed at that moment, as on the system keyboard, so two thumbs that
    /// overlap cannot swap two letters, and a first finger that slides off its
    /// key afterwards cannot drop one. A key held for its alternates, a pull
    /// that has armed its shortcut, the space-bar trackpad and a key pressed
    /// with a modifier keep their own endings.
    private func commitHeldKeys(before next: KeyButton) {
        guard Self.typesCharacter(next.action) || next.action == .delete || next.action == .enter,
              !activeKeyPresses.isEmpty else { return }
        for key in rows.flatMap({ $0 }) where key !== next {
            let id = ObjectIdentifier(key)
            guard activeKeyPresses.contains(id), !committedPresses.contains(id), Self.typesCharacter(key.action),
                  !cancelledSnippetReleases.contains(key),
                  let press = keyPresses[id], press.modifiers.isEmpty,
                  alternatesPopup?.key !== key, !(pull?.key == id && pull?.armed == true),
                  !(key.action == .space && (trackpadActive || isScrubbing)) else { continue }
            committedPresses.insert(id)
            hidePreview()
            if alternatesKey == id { alternatesTask?.cancel(); alternatesTask = nil; alternatesKey = nil; alternatesTouch = nil }
            if pull?.key == id { pull = nil; hidePullLabel() }
            if key.action == .space { cancelTrackpad() }
            perform(key.action, capturedModifiers: press.modifiers, capturedUppercase: press.uppercase, touch: tapPoint(key))
        }
    }

    private func cancelPress(_ key: KeyButton) {
        if key.action == .shift { shiftHeld = false; shiftUsed = false; updateLetterLegends() }
        if case .modifier(let modifier) = key.action { endModifier(modifier, cancelled: true) }
        hidePreview(); finishPress(key)
    }

    /// Holding a key with alternates shows a callout; sliding picks one.
    private func scheduleAlternates(for key: KeyButton) {
        alternatesTask?.cancel(); alternatesTask = nil; alternatesKey = nil; alternatesTouch = nil
        guard case .text(let text) = key.action, keyPresses[ObjectIdentifier(key)]?.modifiers.isEmpty == true else { return }
        let options = KeyAlternates.alternates(for: text)
        guard !options.isEmpty else { return }
        alternatesKey = ObjectIdentifier(key)
        alternatesTask = Task { [weak self, weak key] in
            try? await Task.sleep(for: .milliseconds(380))
            guard !Task.isCancelled, let self, let key, self.activeKeyPresses.contains(ObjectIdentifier(key)),
                  !self.isScrubbing, self.swipeTrace.isEmpty else { return }
            self.showAlternates(options, for: key)
        }
    }
    private func showAlternates(_ options: [String], for key: KeyButton) {
        hidePreview(); hideAlternates()
        // A still hold chose the callout; a later slide picks from it.
        if pull?.key == ObjectIdentifier(key) { pull = nil; hidePullLabel() }
        let cellWidth = max(key.frame.width, 36)
        let height: CGFloat = 46
        let width = cellWidth * CGFloat(options.count)
        // Stay within the safe area and on the key's side of any fold.
        let row = CGRect(x: safeAreaInsets.left + 2, y: key.frame.minY, width: max(0, bounds.width - safeAreaInsets.left - safeAreaInsets.right - 4), height: key.frame.height)
        let area = usableSegments(in: row).first { $0.minX <= key.frame.midX && key.frame.midX <= $0.maxX } ?? row
        var options = options
        var x = max(area.minX, min(area.maxX - width, key.frame.midX - cellWidth / 2))
        var y = key.frame.minY - height - 4
        let top = safeAreaInsets.top + snippetPanelHeight
        if key.frame.minY - height >= top {
            y = max(top, y)
            if key.frame.midX - cellWidth / 2 + width > area.maxX {
                // Near the trailing edge, grow leftward so the first entry stays
                // over the key and a plain hold always picks it.
                options.reverse()
                x = max(area.minX, key.frame.midX + cellWidth / 2 - width)
            }
        } else if key.frame.maxX + 4 + width <= area.maxX {
            // No room above (compact height): sit beside the key instead of over it.
            y = key.frame.minY; x = key.frame.maxX + 4
        } else {
            // On the key's left, mirror the order so the first entry stays nearest.
            y = key.frame.minY; x = max(area.minX, key.frame.minX - 4 - width)
            options.reverse()
        }
        let container = UIView(frame: CGRect(x: x, y: y, width: width, height: height))
        container.backgroundColor = palette.callout
        container.layer.cornerRadius = palette.matchesSystem ? 14 : 10
        container.layer.cornerCurve = .continuous
        container.layer.shadowColor = UIColor.black.cgColor
        container.layer.shadowOpacity = 0.25
        container.layer.shadowRadius = 4
        container.layer.shadowOffset = CGSize(width: 0, height: 1)
        container.isUserInteractionEnabled = false
        container.accessibilityElementsHidden = true
        container.accessibilityIdentifier = "keyboard.alternates"
        let labels = options.enumerated().map { index, option in
            let label = UILabel(frame: CGRect(x: CGFloat(index) * cellWidth + 2, y: 3, width: cellWidth - 4, height: height - 6))
            label.text = option
            label.textAlignment = .center
            label.font = legendFont(ofSize: option.count > 2 ? 15 : (palette.matchesSystem ? 22 : 20), weight: palette.matchesSystem ? .regular : .medium)
            label.adjustsFontSizeToFitWidth = true
            label.minimumScaleFactor = 0.6
            label.layer.cornerRadius = 7
            label.layer.cornerCurve = .continuous
            label.clipsToBounds = true
            container.addSubview(label)
            return label
        }
        addSubview(container)
        alternatesPopup = AlternatesPopup(key: key, options: options, view: container, labels: labels)
        // Preselect the entry under the finger, even when the callout shifted to fit.
        let underKey = Int(((key.frame.midX - x) / cellWidth).rounded(.down))
        selectAlternate(min(max(underKey, 0), options.count - 1))
        // A callout that opens after the finger already slid away selects nothing.
        if let alternatesTouch, alternateIndex(at: alternatesTouch) == nil { selectAlternate(nil) }
        if capabilities.allows(.haptics, in: preferences.settings) { feedback?.generator.impactOccurred(intensity: 0.6) }
    }
    private func selectAlternate(_ index: Int?) {
        guard var popup = alternatesPopup else { return }
        popup.selected = index
        alternatesPopup = popup
        for (position, label) in popup.labels.enumerated() {
            label.backgroundColor = position == index ? palette.accent : .clear
            label.textColor = position == index ? palette.onAccent : palette.text
        }
    }
    @objc private func keyDragged(_ sender: UIControl, event: UIEvent) {
        guard let touch = event.touches(for: sender)?.first else { return }
        let location = touch.location(in: self)
        if let key = sender as? KeyButton {
            if trackpadActive, key.action == .space { moveTrackpad(to: location); return }
            updatePull(for: key, at: location)
        }
        guard alternatesKey == ObjectIdentifier(sender) || alternatesPopup?.key === sender else { return }
        alternatesTouch = location
        guard let popup = alternatesPopup, popup.key === sender else { return }
        let index = alternateIndex(at: location)
        if index != popup.selected { selectAlternate(index) }
    }
    /// The callout entry under a point, or nil when the point is well away
    /// from both the held key and its callout.
    private func alternateIndex(at location: CGPoint) -> Int? {
        guard let popup = alternatesPopup, let key = popup.key else { return nil }
        let cell = popup.view.frame.width / CGFloat(popup.options.count)
        guard popup.view.frame.union(key.frame).insetBy(dx: -cell / 2, dy: -cell / 2).contains(location) else { return nil }
        let index = Int(((location.x - popup.view.frame.minX) / cell).rounded(.down))
        return min(max(index, 0), popup.options.count - 1)
    }
    /// Ends a hold whose callout is open: types the selected entry, or cancels
    /// when nothing is selected. Returns false when no callout is open.
    private func finishAlternates(for key: KeyButton) -> Bool {
        guard let popup = alternatesPopup, popup.key === key else { return false }
        hideAlternates()
        if let selected = popup.selected {
            perform(.text(popup.options[selected]), capturedModifiers: [], capturedUppercase: false)
            finishPress(key)
        } else {
            cancelPress(key)
        }
        return true
    }
    private func hideAlternates() {
        alternatesPopup?.view.removeFromSuperview(); alternatesPopup = nil
    }
    private func consumeCancelledSnippetRelease(_ button: UIButton) -> Bool {
        let cancelled = cancelledSnippetReleases.contains(button)
        cancelledSnippetReleases.remove(button)
        return cancelled
    }
    private func playKeyFeedback() {
        let settings = preferences.settings
        if settings.keyClicks { UIDevice.current.playInputClick() }
        guard capabilities.allows(.haptics, in: settings) else { feedback = nil; return }
        // Reuse one generator per strength rather than creating one per key.
        if feedback?.strength != settings.hapticStrength {
            let style: UIImpactFeedbackGenerator.FeedbackStyle = switch settings.hapticStrength {
            case .light: .light
            case .medium: .medium
            case .strong: .heavy
            }
            feedback = (UIImpactFeedbackGenerator(style: style, view: self), settings.hapticStrength)
        }
        feedback?.generator.impactOccurred()
        feedback?.generator.prepare()
    }
    private func beginToolbarPress(_ button: UIButton, consumesModifiers: Bool = true) {
        playKeyFeedback()
        let id = ObjectIdentifier(button)
        cancelledSnippetReleases.remove(button); activeKeyPresses.insert(id)
        keyPresses[id] = KeyPress(modifiers: modifiers, uppercase: false)
        if consumesModifiers {
            usedHeldModifiers.formUnion(heldModifiers)
            latchedModifiers = []; updateModifierButtons()
        }
    }
    private func finishToolbarPress(_ button: UIButton, action: KeyAction? = nil, cancelled: Bool = false) {
        let id = ObjectIdentifier(button)
        let suppressed = consumeCancelledSnippetRelease(button)
        let press = keyPresses.removeValue(forKey: id)
        activeKeyPresses.remove(id)
        if case .modifier(let modifier) = action { endModifier(modifier, cancelled: cancelled || suppressed) }
        else if let action, !cancelled, !suppressed { perform(action, capturedModifiers: press?.modifiers) }
        if activeKeyPresses.isEmpty, needsKeyRebuild { needsKeyRebuild = false; rebuild() }
        completePendingSnippetAction()
    }
    private func beginPress(_ key: KeyButton) {
        cancelledSnippetReleases.remove(key)
        // Primary-action menus own their tracking lifecycle and may present
        // without a matching touchUpInside from UIKit.
        if key.action == .settings { return }
        activeKeyPresses.insert(ObjectIdentifier(key))
        if key.action == .shift {
            shiftHeld = true; shiftUsed = false; updateLetterLegends()
        } else if case .modifier(let modifier) = key.action {
            beginModifier(modifier)
        } else if ![.mode, .symbols, .function, .settings, .symbolPage].contains(key.action) {
            // Capture a chord at finger-down, so releasing its modifier before
            // this finger lifts cannot turn it into an ordinary character.
            let press = KeyPress(modifiers: modifiers, uppercase: uppercase || shiftHeld)
            keyPresses[ObjectIdentifier(key)] = press
            swipeOrigin = isLetterKey(key) ? SwipeOrigin(action: key.action, press: press, touch: tapPoint(key), area: touchArea(key)) : nil
            usedHeldModifiers.formUnion(heldModifiers)
            if !latchedModifiers.isEmpty {
                latchedModifiers = []; updateModifierButtons()
            }
            if shiftHeld { shiftUsed = true }
            if case .text = key.action, uppercase && !capsLock && !shiftHeld {
                uppercase = false; needsKeyRebuild = true; updateLetterLegends()
            }
        }
    }

    private func finishPress(_ key: KeyButton) {
        if pull?.key == ObjectIdentifier(key) { pull = nil; hidePullLabel() }
        if key.action == .space { cancelTrackpad() }
        if alternatesKey == ObjectIdentifier(key) { alternatesTask?.cancel(); alternatesTask = nil; alternatesKey = nil; alternatesTouch = nil }
        if alternatesPopup?.key === key || alternatesPopup?.key == nil { hideAlternates() }
        activeKeyPresses.remove(ObjectIdentifier(key))
        keyPresses.removeValue(forKey: ObjectIdentifier(key))
        committedPresses.remove(ObjectIdentifier(key))
        // Releasing a letter must not cancel a different finger's held Delete.
        if key.action == .delete { stopDeleting() }
        if activeKeyPresses.isEmpty, needsKeyRebuild { needsKeyRebuild = false; rebuild() }
        completePendingSnippetAction()
    }

    private func updateLetterLegends() {
        for key in rows.flatMap({ $0 }) {
            if key.action == .shift {
                key.accessibilityValue = capsLock ? "Caps lock" : (uppercase || shiftHeld ? "On for next key" : "Off")
                if uppercase || shiftHeld { key.accessibilityTraits.insert(.selected) }
                else { key.accessibilityTraits.remove(.selected) }
            }
            if case .text(let text) = key.action, text.count == 1, text.first?.isLetter == true {
                let displayed = uppercase || shiftHeld ? text.uppercased() : text.lowercased()
                key.legend.text = displayed
                key.accessibilityLabel = displayed
                key.accessibilityUserInputLabels = [displayed]
            }
        }
    }

    private func rebuild() {
        // Replacing a pressed UIControl cancels its other in-flight touches.
        // Finish all independent presses before replacing the grid.
        guard activeKeyPresses.isEmpty else { needsKeyRebuild = true; return }
        stopDeleting(); hidePreview(); hideAlternates()
        let focusedAction = rows.flatMap { $0 }.first { $0.accessibilityElementIsFocused() }?.action
        rows.flatMap { $0 }.forEach { $0.removeFromSuperview() }
        rows = []
        pull = nil; hidePullLabel(); cancelTrackpad()
        let everyday = activeStyle == .everyday
        // The gear offers the number-hint choice of the style in use.
        let styleChanged = builtStyle != activeStyle
        builtStyle = activeStyle
        if isCompactHeight && functionLayer {
            rows.append([makeKey("Esc", .navigation(.escape), utility: true),
                makeKey("Left", symbol: "arrow.left", .navigation(.left), utility: true),
                makeKey("Down", symbol: "arrow.down", .navigation(.down), utility: true),
                makeKey("Up", symbol: "arrow.up", .navigation(.up), utility: true),
                makeKey("Right", symbol: "arrow.right", .navigation(.right), utility: true),
                makeKey("Home", .navigation(.home), utility: true), makeKey("End", .navigation(.end), utility: true)])
            rows.append([makeKey("Ctrl", .modifier(.control), utility: true),
                makeKey("Option", symbol: "option", .modifier(.option), utility: true),
                makeKey("Command", symbol: "command", .modifier(.command), utility: true),
                makeKey("Outdent", symbol: "decrease.indent", .outdent, utility: true),
                makeKey("Indent", symbol: "increase.indent", .indent, utility: true),
                makeKey("Delete line", symbol: "text.badge.minus", .line, utility: true)])
            rows.append(textKeys(["{", "}", "[", "]", "<", ">", "(", ")"]) + [
                makeKey("Settings", symbol: "gearshape", .settings, utility: true)])
        } else {
            if !isCompactHeight && !everyday {
                var symbols: [KeyButton] = []
                if layout == .tabletop {
                    // The toolbar is visible above this row, so skip the keys it already shows.
                    let toolbarKeys = Set(preferences.settings.toolbarKeys.prefix(ToolbarKey.maximumCount))
                    var navigation: [KeyButton] = []
                    if !toolbarKeys.contains(.escape) { navigation.append(makeKey("Esc", .navigation(.escape), utility: true)) }
                    navigation += [makeKey("Outdent", symbol: "decrease.indent", .outdent, utility: true),
                        makeKey("Indent", symbol: "increase.indent", .indent, utility: true),
                        makeKey("Home", .navigation(.home), utility: true), makeKey("End", .navigation(.end), utility: true)]
                    if preferences.settings.compatibility == .terminal {
                        navigation.append(makeKey("Page Up", symbol: "arrow.up.to.line", .navigation(.pageUp), utility: true))
                        if !toolbarKeys.contains(.up) { navigation.append(makeKey("Up", symbol: "arrow.up", .navigation(.up), utility: true)) }
                        if !toolbarKeys.contains(.down) { navigation.append(makeKey("Down", symbol: "arrow.down", .navigation(.down), utility: true)) }
                        navigation.append(makeKey("Page Down", symbol: "arrow.down.to.line", .navigation(.pageDown), utility: true))
                    }
                    if !toolbarKeys.contains(.deleteLine) {
                        let line = makeKey("Delete line", symbol: "text.badge.minus", .line, utility: true)
                        line.isEnabled = preferences.settings.compatibility != .remoteDesktop
                        line.accessibilityLabel = preferences.settings.compatibility == .terminal ? "Send Ctrl-U" : "Delete line"
                        navigation.append(line)
                    }
                    rows.append(navigation)
                } else {
                    symbols = [makeKey("Outdent", symbol: "decrease.indent", .outdent, utility: true), makeKey("Indent", symbol: "increase.indent", .indent, utility: true)]
                }
                if layout == .compact {
                    // Most iPhones in portrait use this layout. A second page puts
                    // the most-typed operators one tap away instead of on 123.
                    symbols += textKeys(symbolPage ? ["=", "\"", "'", ";", ":", "/", "-", "_"] : ["{", "}", "[", "]", "<", ">", "(", ")"])
                    symbols.append(makeKey(symbolPage ? "{}" : "=;", .symbolPage, weight: 0.9, utility: true))
                } else {
                    symbols += textKeys(["{", "}", "[", "]", "<", ">", "(", ")"])
                }
                if layout == .widePhone { symbols += textKeys(["=", "_"]) }
                if layout.hasFullSymbolRow { symbols += textKeys(["=", "_", ":", ";", "/", "|"]) }
                if layout == .studio || layout == .tabletop { symbols += textKeys(["&", "!", "~", "?"]) }
                rows.append(symbols)
            }
            if !isCompactHeight && showsNumberRow {
                rows.append(textKeys(Array("1234567890").map(String.init) + (!everyday && (layout == .studio || layout == .tabletop) ? ["-", "+", "*", "%"] : [])))
            }
            if numbers {
                if moreSymbols {
                    rows.append(textKeys(["[", "]", "{", "}", "#", "%", "^", "*", "+", "="]))
                    rows.append(textKeys(["_", "\\", "|", "~", "<", ">", "`", "$", ":", ";"]))
                } else {
                    rows.append(textKeys(Array("1234567890").map(String.init)))
                    rows.append(textKeys(["@", "#", "$", "%", "&", "-", "+", "=", "/", "\\"]))
                }
                rows.append([makeKey(moreSymbols ? "123" : "#+=", .symbols, weight: 1.4, utility: true)]
                    + textKeys(["!", "?", "'", "\"", ",", ".", "/"])
                    + [makeKey("Delete", symbol: "delete.left", .delete, weight: 1.4, utility: true)])
            } else {
                let letterRows = ["qwertyuiop", "asdfghjkl", "zxcvbnm"]
                for (index, letters) in letterRows.enumerated() {
                    var keys = Array(letters).enumerated().map { position, letter in
                        let title = uppercase ? String(letter).uppercased() : String(letter)
                        // The number row already shows these digits.
                        let digit = index == 0 && (isCompactHeight || !showsNumberRow) ? String((position + 1) % 10) : nil
                        return makeKey(title, hint: digit, .text(title))
                    }
                    // Everyday keeps Apple's plain letter rows on every width.
                    let wide = !isCompactHeight && layout.hasFullSymbolRow && !everyday
                    if wide, index == 0 { keys += textKeys(["-", "+"]) }
                    if wide, index == 1 { keys += textKeys([";", "'", "\\"]) }
                    if index == 2 {
                        if wide { keys += textKeys([",", ".", "/"]) }
                        let shift = makeKey(capsLock ? "Caps lock" : "Shift", symbol: capsLock ? "capslock.fill" : uppercase ? "shift.fill" : "shift", .shift, weight: 1.4, utility: true)
                        keys.insert(shift, at: 0)
                        keys.append(makeKey("Delete", symbol: "delete.left", .delete, weight: 1.4, utility: true))
                    }
                    rows.append(keys)
                }
            }
        }
        var bottom = [makeKey(numbers ? "ABC" : "123", .mode, weight: 1.2, utility: true)]
        builtWithGlobe = showsGlobeKey
        if builtWithGlobe { bottom.append(makeKey("Next keyboard", symbol: "globe", .globe, utility: true)) }
        if isCompactHeight { bottom.append(makeKey("Fn", .function, utility: true)) }
        if everyday {
            // Web and email fields trade the comma for the character they need.
            let lead = switch engine.document.fieldKind {
            case .url: "/"
            case .email: "@"
            case .text, .number: ","
            }
            bottom.append(makeKey(lead, .text(lead)))
        } else {
            bottom.append(makeKey("Tab", symbol: "arrow.right.to.line", .tab, utility: true))
        }
        let space = makeKey("space", .space, weight: isCompactHeight || layout == .compact ? 3.5 : 6)
        // Like the system keyboard, only phone-sized layouts label the space bar.
        if palette.matchesSystem && !isCompactHeight && layout.hasFullSymbolRow { space.legend.text = nil }
        spaceLegend = space.legend.text
        space.legendInset = 6
        // A long correction may shrink further here before it is cut short.
        space.legend.minimumScaleFactor = 0.45
        bottom.append(space)
        if !isCompactHeight || everyday { bottom.append(makeKey(".", .text("."))) }
        // On the narrowest wide layout the globe would squeeze five keys to
        // about 31 pt, so the arrows stay in the toolbar when it has both.
        let toolbarArrows = Set(preferences.settings.toolbarKeys.prefix(ToolbarKey.maximumCount)).isSuperset(of: [.left, .right])
        if !everyday && !isCompactHeight && layout != .compact && !(layout == .widePhone && builtWithGlobe && toolbarArrows) {
            bottom += [makeKey("Left", symbol: "arrow.left", .navigation(.left), utility: true), makeKey("Right", symbol: "arrow.right", .navigation(.right), utility: true)]
        }
        let returnLabel = isEditingSnippet ? nil : engine.document.returnKeyLabel
        displayedReturnLabel = returnLabel
        let enter = returnLabel.map { makeKey($0, .enter, weight: 1.5, utility: true) }
            ?? makeKey("Return", symbol: "return", .enter, weight: 1.5, utility: true)
        // Keep one identifier whatever the host's title.
        enter.accessibilityIdentifier = "key.Return"
        returnKeyFilled = nil
        bottom.append(enter)
        // The outer bottom corners follow the display's rounded corners.
        let radius = keyCornerRadius
        bottom.first?.cornerConfiguration = .corners(topLeftRadius: .fixed(radius), topRightRadius: .fixed(radius),
            bottomLeftRadius: .containerConcentric(minimum: radius), bottomRightRadius: .fixed(radius))
        bottom.last?.cornerConfiguration = .corners(topLeftRadius: .fixed(radius), topRightRadius: .fixed(radius),
            bottomLeftRadius: .fixed(radius), bottomRightRadius: .containerConcentric(minimum: radius))
        rows.append(bottom)
        updateReturnKeyFill()
        updateLetterLegends()
        updateKeyFonts()
        updateModifierButtons()
        showSpacePreview()
        for key in rows.flatMap({ $0 }) where key.action == .line {
            key.isEnabled = preferences.settings.compatibility != .remoteDesktop
            key.accessibilityLabel = preferences.settings.compatibility == .terminal ? "Send Ctrl-U" : "Delete line"
        }
        layer.addSublayer(swipeLayer)
        bringSubviewToFront(toolbar)
        if let focusedAction, let replacement = rows.flatMap({ $0 }).first(where: { $0.action == focusedAction }) {
            UIAccessibility.post(notification: .layoutChanged, argument: replacement)
        }
        invalidateIntrinsicContentSize()
        setNeedsLayout()
        onHeightChange?(desiredHeight)
        if styleChanged { updateMenus() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        var lowerPanelHeight: CGFloat?
        if #available(iOS 27.1, *), let window {
            lowerPanelHeight = KeyboardGeometry.tabletopHeight(in: window.bounds,
                divisions: window.reservedRegions(kind: .division).filter(\.isActive).map(\.frame))
                .map { max(260, $0 - window.safeAreaInsets.bottom) }
        }
        let usableWidth = bounds.width - safeAreaInsets.left - safeAreaInsets.right
        let fullLayout = lowerPanelHeight != nil || (usableWidth >= 650 && preferences.settings.showNavigationRow)
        let resolved = fullLayout ? KeyboardLayout.tabletop : KeyboardLayout.resolve(width: Double(usableWidth))
        let heightChanged = tabletopHeight != lowerPanelHeight
        tabletopHeight = lowerPanelHeight
        var sceneSize = window?.windowScene?.effectiveGeometry.coordinateSpace.bounds.size
        if let size = sceneSize, window?.windowScene?.effectiveGeometry.interfaceOrientation.isLandscape == true, size.width < size.height {
            sceneSize = CGSize(width: size.height, height: size.width)
        }
        let hostSize = availableHostSize ?? sceneSize
        let roomChanged = ((hostHeight ?? .infinity) >= 760) != ((hostSize?.height ?? .infinity) >= 760)
        hostHeight = hostSize?.height
        let widthChanged = isWideHost != (usableWidth >= 440)
        isWideHost = usableWidth >= 440
        let previouslyPreferredCompact = prefersCompactHeight
        prefersCompactHeight = KeyboardHeightPolicy.resolve(mode: preferences.settings.heightMode,
            availableHeight: hostSize.map { Double($0.height) },
            compactVertical: traitCollection.verticalSizeClass == .compact, tabletop: lowerPanelHeight != nil)
        let minimumFullHeight = chromeHeight + 8 + CGFloat(fullRowCount) * 34 + safeAreaInsets.top + safeAreaInsets.bottom + snippetPanelHeight
        // A host may temporarily force less space than requested. Page the extra
        // controls away before allowing the full grid's targets to become tiny.
        let compact = prefersCompactHeight || (lowerPanelHeight == nil && bounds.height < minimumFullHeight)
        let compactChanged = compact != isCompactHeight
        isCompactHeight = compact
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--layout-diagnostics"), #available(iOS 27.1, *), let window {
            let divisions = window.reservedRegions(kind: .division).filter(\.isActive).map(\.frame)
            let horizontal = divisions.contains { $0.width >= window.bounds.width * 0.8 && $0.width > $0.height }
            accessibilityValue = "\(resolved.rawValue) horizontalDivision=\(horizontal) local=\(bounds) window=\(window.bounds) divisions=\(divisions)"
        }
        #endif
        if resolved != layout || compactChanged || roomChanged || builtWithGlobe != showsGlobeKey || builtStyle != activeStyle {
            layout = resolved
            if !compact { functionLayer = false }
            if !isEditingSnippet, engine.settings.style != activeStyle { engine.settings = effectiveSettings }
            if !ProcessInfo.processInfo.arguments.contains("--layout-diagnostics") { accessibilityValue = resolved.rawValue }
            rebuild()
        } else if heightChanged || widthChanged || previouslyPreferredCompact != prefersCompactHeight {
            invalidateIntrinsicContentSize()
            onHeightChange?(desiredHeight)
        }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--layout-diagnostics") {
            accessibilityValue = "\(resolved.rawValue) horizontalDivision=\(lowerPanelHeight != nil) compact=\(isCompactHeight) preferred=\(prefersCompactHeight) requested=\(desiredHeight) bounds=\(bounds) host=\(String(describing: hostSize)) vertical=\(traitCollection.verticalSizeClass.rawValue)"
        }
        #endif
        if let snippetPanel {
            let rect = CGRect(x: safeAreaInsets.left + 5, y: safeAreaInsets.top, width: max(0, usableWidth - 10), height: snippetPanelHeight)
            snippetPanel.frame = usableSegments(in: rect).max(by: { $0.width < $1.width }) ?? .zero
        }
        let contentTop = safeAreaInsets.top + snippetPanelHeight
        let barHeight: CGFloat = showsBar ? SuggestionBar.height : 0
        let toolbarShown = !isCompactHeight && builtStyle == .code
        let chromeRect = CGRect(x: safeAreaInsets.left + 6, y: contentTop, width: bounds.width - safeAreaInsets.left - safeAreaInsets.right - 12, height: barHeight)
        let dictating = dictationPhase != nil
        // While listening, the strip takes the bar's place.
        suggestionBar.isHidden = !showsBar || dictating
        dictationStrip.isHidden = !dictating
        if showsBar {
            suggestionBar.frame = usableSegments(in: chromeRect).max(by: { $0.width < $1.width }) ?? chromeRect
            // Without the toolbar, the bar carries the gear and, with Full
            // Access, the Dictate key.
            suggestionBar.menuButton.isHidden = toolbarShown
            suggestionBar.dictateButton.isHidden = toolbarShown || isPreview || !hasFullAccess
            suggestionBar.setNeedsLayout()
            dictationStrip.frame = suggestionBar.frame
        }
        toolbar.frame = CGRect(x: chromeRect.minX, y: contentTop + barHeight, width: chromeRect.width, height: 44)
        toolbar.isHidden = !toolbarShown
        if toolbarShown { arrangeToolbar() }
        let dictateShown = toolbarShown ? extraToolbarButtons[.dictate]?.isHidden == false : showsBar && !isPreview && hasFullAccess
        if dictateShown != dictateButtonShown {
            dictateButtonShown = dictateShown
            updateMenus()
        }
        if !toolbarShown && statusLabel.superview !== self { addSubview(statusLabel) }
        if toolbarShown && statusLabel.superview !== toolbar { toolbar.addSubview(statusLabel) }
        if !toolbarShown && !isCompactHeight { statusLabel.frame = suggestionBar.frame }
        // Hosts can compress input views during rotations and keyboard transitions.
        let toolbarHeight: CGFloat = (toolbarShown ? 44 : 0) + barHeight
        keysTop = contentTop + toolbarHeight
        let gap: CGFloat = isCompactHeight ? 4 : 6
        let available = max(0, bounds.height - contentTop - safeAreaInsets.bottom - toolbarHeight - 8)
        let fittedHeight = max(0, available / CGFloat(max(1, rows.count)) - gap)
        let preferredHeight: CGFloat = isCompactHeight ? 44 : rowKeyHeight
        let height = tabletopHeight == nil ? min(preferredHeight, fittedHeight) : fittedHeight
        for (index, row) in rows.enumerated() {
            var rect = CGRect(x: safeAreaInsets.left + 5, y: contentTop + toolbarHeight + 2 + CGFloat(index) * (height + gap), width: max(0, usableWidth - 10), height: height)
            let outer = CGRect(x: safeAreaInsets.left, y: rect.minY, width: max(0, usableWidth), height: height)
            if !functionLayer, !numbers, (isCompactHeight || layout == .compact || builtStyle == .everyday), row.count == 9 { rect = rect.insetBy(dx: rect.width * 0.045, dy: 0) }
            arrange(row, in: rect, outer: outer)
        }
        applyTouchBias()
        if isCompactHeight, let space = rows.last?.first(where: { $0.action == .space }) {
            // Without the toolbar, messages sit over the space bar, at least
            // 240 pt wide for two lines, so the letters stay in view.
            // Touches pass through to the keys below.
            let row = CGRect(x: safeAreaInsets.left + 5, y: space.frame.minY, width: max(0, usableWidth - 10), height: space.frame.height)
            let width = min(row.width, max(space.frame.width, 240))
            statusLabel.frame = CGRect(x: min(max(row.minX, space.frame.midX - width / 2), row.maxX - width), y: row.minY, width: width, height: row.height)
            // A short keyboard has no bar, so the listening strip covers the
            // bottom row the same way while it lasts.
            if dictating { dictationStrip.frame = statusLabel.frame }
        }
        var elements: [Any] = []
        if let snippetPanel { elements.append(snippetPanel) }
        if dictating { elements.append(contentsOf: dictationStrip.controls) } else if showsBar { elements.append(suggestionBar) }
        if toolbarShown { elements.append(contentsOf: toolbarControls.filter { !$0.isHidden }) }
        elements.append(contentsOf: rows.flatMap { $0 }.filter { !$0.isHidden })
        accessibilityElements = elements
        if dictating { bringSubviewToFront(dictationStrip) }
        if !statusLabel.isHidden { statusLabel.superview?.bringSubviewToFront(statusLabel) }
        swipeLayer.frame = bounds
    }

    private func usableSegments(in rect: CGRect) -> [CGRect] {
        if #available(iOS 27.1, *) {
            let regions = reservedRegions(kind: .division) + reservedRegions(kind: .occlusion)
            return KeyboardGeometry.horizontalSegments(in: rect, excluding: regions.filter(\.isActive).map(\.frame))
        }
        return [rect]
    }

    /// `outer` is the row from one safe-area edge to the other. The first and
    /// last keys take touches out to it, so no touch lands in a dead margin.
    private func arrange(_ keys: [KeyButton], in rect: CGRect, outer: CGRect) {
        let segments = usableSegments(in: rect)
        guard !segments.isEmpty else { keys.forEach { $0.isHidden = true }; return }
        let outerSegments = usableSegments(in: outer)
        let totalWidth = segments.reduce(0) { $0 + $1.width }
        var offset = 0
        for (index, segment) in segments.enumerated() {
            let remaining = keys.count - offset
            let count = index == segments.count - 1 ? remaining : min(remaining, max(1, Int((CGFloat(keys.count) * segment.width / totalWidth).rounded())))
            guard count > 0 else { continue }
            let group = Array(keys[offset..<(offset + count)])
            let totalWeight = group.reduce(CGFloat.zero) { $0 + $1.weight }
            let unit = max(0, segment.width - CGFloat(count - 1) * 5) / totalWeight
            var x = segment.minX
            for key in group {
                key.isHidden = false
                key.frame = CGRect(x: x, y: segment.minY, width: unit * key.weight, height: segment.height).integral
                x += unit * key.weight + 5
            }
            for (keyIndex, key) in group.enumerated() {
                var left = keyIndex == 0 ? segment.minX : (group[keyIndex - 1].frame.maxX + key.frame.minX) / 2
                var right = keyIndex == group.count - 1 ? segment.maxX : (key.frame.maxX + group[keyIndex + 1].frame.minX) / 2
                if keyIndex == 0, index == 0, let edge = outerSegments.first?.minX { left = min(left, edge) }
                if keyIndex == group.count - 1, index == segments.count - 1, let edge = outerSegments.last?.maxX { right = max(right, edge) }
                let start = keysTop
                let top = max(start, segment.minY - (isCompactHeight ? 2 : 3))
                let target = CGRect(x: left, y: top, width: right - left, height: segment.maxY + (isCompactHeight ? 2 : 3) - top)
                let allowed = CGRect(x: min(left, segment.minX), y: start, width: max(right, segment.maxX) - min(left, segment.minX),
                    height: max(0, bounds.height - safeAreaInsets.bottom - start))
                // Recheck the expanded region against folds/cameras.
                key.touchFrame = usableSegments(in: target.intersection(allowed)).first(where: { $0.contains(CGPoint(x: key.frame.midX, y: key.frame.midY)) }) ?? key.frame
                key.baseTouchFrame = key.touchFrame
            }
            offset += count
        }
    }

    private var toolbarControls: [UIButton] {
        // Desktop order by default: Escape at the leading edge, then modifiers,
        // with the arrows toward the trailing side, then Dictate and settings.
        // A toolbar too narrow for the default row leaves Dictate to the gear,
        // and without Full Access no row shows it.
        let width = usableSegments(in: toolbar.frame).reduce(CGFloat.zero) { $0 + $1.width }
        return ToolbarKey.shown(preferences.settings.toolbarKeys, width: Double(width), offersDictate: offersDictate)
            .compactMap(toolbarButton) + [gearButton]
    }
    /// Whether a Dictate button is on screen: in the toolbar, or in the
    /// suggestion bar where there is no toolbar. The gear menu offers Dictate
    /// only when none is.
    private var dictateButtonShown = false
    private var allToolbarButtons: [UIButton] {
        navigationButtons + modifierButtons.map(\.0) + [deleteLineButton, escapeButton, gearButton] + Array(extraToolbarButtons.values)
    }
    private func toolbarButton(_ key: ToolbarKey) -> UIButton? {
        switch key {
        case .escape: escapeButton
        case .deleteLine: deleteLineButton
        case .control: modifierButtons.first { $0.1 == .control }?.0
        case .option: modifierButtons.first { $0.1 == .option }?.0
        case .command: modifierButtons.first { $0.1 == .command }?.0
        case .left: navigationButtons[0]
        case .down: navigationButtons[1]
        case .up: navigationButtons[2]
        case .right: navigationButtons[3]
        default: extraToolbarButtons[key]
        }
    }

    private func arrangeToolbar() {
        let segments = usableSegments(in: toolbar.frame)
        let controls = toolbarControls
        for button in allToolbarButtons where !controls.contains(button) { button.isHidden = true }
        let totalWidth = segments.reduce(CGFloat.zero) { $0 + $1.width }
        var offset = 0
        for (index, segment) in segments.enumerated() {
            let remaining = controls.count - offset
            guard remaining > 0 else { break }
            let count = index == segments.count - 1 ? remaining
                : min(remaining, max(1, Int((CGFloat(controls.count) * segment.width / totalWidth).rounded())))
            for number in 0..<count {
                let button = controls[offset + number]
                button.isHidden = false
                // Adjacent hit targets fill the toolbar without dead gaps.
                let left = max(segment.minX, (segment.minX + CGFloat(number) * segment.width / CGFloat(count)).rounded(.down))
                let right = min(segment.maxX, (segment.minX + CGFloat(number + 1) * segment.width / CGFloat(count)).rounded(.down))
                button.frame = toolbar.convert(CGRect(x: left, y: segment.minY, width: right - left, height: segment.height), from: self)
            }
            offset += count
        }
        controls.dropFirst(offset).forEach { $0.isHidden = true }
        statusLabel.frame = toolbar.convert(segments.max(by: { $0.width < $1.width }) ?? .zero, from: self)
    }

    private func clearModifiers() {
        ignoredModifierReleases.formUnion(heldModifiers)
        latchedModifiers = []; heldModifiers = []; usedHeldModifiers = []
    }

    private func beginModifier(_ modifier: KeyboardModifiers) {
        ignoredModifierReleases.remove(modifier)
        heldModifiers.insert(modifier)
        usedHeldModifiers.remove(modifier)
        updateModifierButtons()
    }

    private func endModifier(_ modifier: KeyboardModifiers, cancelled: Bool) {
        if ignoredModifierReleases.contains(modifier) {
            ignoredModifierReleases.remove(modifier); return
        }
        let wasUsed = usedHeldModifiers.contains(modifier)
        heldModifiers.remove(modifier); usedHeldModifiers.remove(modifier)
        if wasUsed { latchedModifiers.remove(modifier) }
        else if !cancelled { latchedModifiers.formSymmetricDifference(modifier) }
        updateModifierButtons()
    }

    private func updateModifierButtons() {
        let gridModifiers = rows.flatMap { $0 }.compactMap { key -> (UIButton, KeyboardModifiers)? in
            if case .modifier(let modifier) = key.action { return (key, modifier) }
            return nil
        }
        for (button, modifier) in modifierButtons + gridModifiers {
            let active = modifiers.contains(modifier)
            button.isSelected = active
            button.backgroundColor = active ? palette.accent.withAlphaComponent(0.25) : .clear
            // Use the normal text color over the selected fill for contrast.
            button.tintColor = palette.text
            if let key = button as? KeyButton {
                key.legend.textColor = palette.text
                key.baseColor = active ? palette.accent.withAlphaComponent(0.25) : palette.utility
                key.backgroundColor = key.baseColor
            }
            button.layer.borderWidth = active ? 2 : 0
            button.layer.borderColor = palette.text.resolvedColor(with: traitCollection).cgColor
            button.accessibilityValue = active ? "On for next key" : "Off"
            if active { button.accessibilityTraits.insert(.selected) }
            else { button.accessibilityTraits.remove(.selected) }
        }
        for key in rows.flatMap({ $0 }) where key.action == .function {
            let names = [(KeyboardModifiers.control, "Control"), (.option, "Option"), (.command, "Command")]
                .filter { modifiers.contains($0.0) }.map(\.1)
            key.hint.text = [(KeyboardModifiers.control, "⌃"), (.option, "⌥"), (.command, "⌘")]
                .filter { modifiers.contains($0.0) }.map(\.1).joined()
            key.accessibilityValue = (functionLayer ? "Editing keys" : "Typing keys")
                + (names.isEmpty ? "" : ", " + names.joined(separator: ", ") + " on for next key")
            key.layer.borderWidth = functionLayer || !names.isEmpty ? 2 : 0
            key.layer.borderColor = palette.text.resolvedColor(with: traitCollection).cgColor
        }
    }

    /// iOS Standard uses the system keyboard's font; code palettes stay monospaced.
    private func legendFont(ofSize size: CGFloat, weight: UIFont.Weight) -> UIFont {
        palette.matchesSystem ? .systemFont(ofSize: size, weight: weight) : .monospacedSystemFont(ofSize: size, weight: weight)
    }
    /// Single characters on the system keyboard are much larger than its word
    /// labels. Size them from the key, like the system's iPhone and iPad layouts.
    private var characterLegendSize: CGFloat {
        guard palette.matchesSystem else { return 21 }
        if isCompactHeight || layout == .compact { return 23 }
        return min(28, max(23, rowKeyHeight * 0.6))
    }
    private var keyCornerRadius: CGFloat {
        // The system's keys are about three times as tall as their corner radius.
        palette.matchesSystem ? min(14, (isCompactHeight ? 44 : rowKeyHeight) / 3) : 7
    }

    private func updateKeyFonts() {
        let bold = traitCollection.legibilityWeight == .bold
        let metrics = UIFontMetrics(forTextStyle: .body)
        let system = palette.matchesSystem
        escapeButton.titleLabel?.font = metrics.scaledFont(for: legendFont(ofSize: system ? 15 : 12, weight: bold ? .bold : .medium),
                                                           maximumPointSize: system ? 19 : 16, compatibleWith: traitCollection)
        for button in extraToolbarButtons.values where button.title(for: .normal) != nil {
            button.titleLabel?.font = metrics.scaledFont(for: legendFont(ofSize: system ? 20 : 18, weight: bold ? .bold : .medium), maximumPointSize: 24, compatibleWith: traitCollection)
        }
        let characterSize = characterLegendSize
        for key in rows.flatMap({ $0 }) {
            let word = (key.legend.text ?? key.accessibilityLabel ?? "").count > 1
            let baseSize: CGFloat = if [.function, .modifier(.control), .enter, .symbolPage].contains(key.action) {
                system ? 16 : 14
            } else if system {
                word ? 17 : characterSize
            } else {
                21
            }
            key.legend.font = metrics.scaledFont(for: legendFont(ofSize: baseSize, weight: bold ? .bold : .regular),
                                                 maximumPointSize: baseSize + 5, compatibleWith: traitCollection)
            key.hint.font = legendFont(ofSize: system ? 11 : 9, weight: bold ? .bold : .medium)
            key.setPreferredSymbolConfiguration(UIImage.SymbolConfiguration(pointSize: system ? 19 : 18, weight: bold ? .bold : system ? .regular : .medium), forImageIn: .normal)
        }
        for (button, modifier) in modifierButtons {
            let baseSize: CGFloat = modifier == .control ? (system ? 15 : 12) : 22
            button.titleLabel?.font = metrics.scaledFont(for: legendFont(ofSize: baseSize, weight: bold ? .bold : system ? .medium : .semibold),
                                                         maximumPointSize: baseSize + 4, compatibleWith: traitCollection)
        }
    }

    private func perform(_ action: KeyAction, capturedModifiers: KeyboardModifiers? = nil, capturedUppercase: Bool? = nil,
                         touch: SwipePoint? = nil) {
        defer { completePendingSnippetAction() }
        if isEditingSnippet {
            if action == .enter, snippetDraft?.editingName == true { selectSnippetField(name: false); return }
            if action == .navigation(.escape) { finishSnippetEditing(save: false); return }
            if action == .globe { finishSnippetEditing(save: false); if !isEditingSnippet { onNextKeyboard?() }; return }
        }
        if action == .globe {
            // Pending modifiers never block switching. A press iOS tracked has
            // already switched (or shown the list); switching again would skip one.
            if !globePressHandledBySystem { onNextKeyboard?() }
            return
        }
        if isScrubbing { isScrubbing = false; return }
        statusTask?.cancel(); statusLabel.isHidden = true
        swipeOrigin = nil
        if action == .delete, (capturedModifiers ?? modifiers).isEmpty, deleteSwipedWord() { return }
        invalidateSwipeContext()
        if action == .dictate { startDictation(); return }
        if action == .paste { pasteFromClipboard(); updateAutoCapitalization(); refreshContext(); return }
        // Changing character pages or Shift must preserve the pending chord.
        if [.mode, .symbols, .shift, .function, .symbolPage].contains(action) {
            switch action {
            case .mode: numbers.toggle(); moreSymbols = false; functionLayer = false
            case .symbols: moreSymbols.toggle()
            case .function: functionLayer.toggle()
            case .symbolPage: symbolPage.toggle()
            default:
                autoShifted = false
                if Date().timeIntervalSince(lastShiftTap) < 0.35 { capsLock = true; uppercase = true }
                else { uppercase.toggle(); capsLock = false }
                lastShiftTap = Date()
            }
            // A sentence's capital belongs to the letters. It is dropped on the
            // way to another page, so work it out again on the way back.
            if action == .mode || action == .function { updateAutoCapitalization() }
            rebuild()
            if action == .shift { updateCombinedMenu() }
            refreshContext(); return
        }
        if action == .settings { return }
        let pending = capturedModifiers ?? modifiers
        if capturedModifiers == nil {
            usedHeldModifiers.formUnion(heldModifiers)
            if !latchedModifiers.isEmpty {
                latchedModifiers = []; updateModifierButtons()
            }
        }
        let outputText: (String) -> String = { [self] text in
            guard text.count == 1, text.first?.isLetter == true else { return text }
            return (capturedUppercase ?? (uppercase || shiftHeld)) ? text.uppercased() : text.lowercased()
        }
        var handled = true
        if !pending.isEmpty {
            switch action {
            case .text(let text): handled = engine.sendShortcut(outputText(text), modifiers: pending)
            case .space: handled = engine.sendShortcut(" ", modifiers: pending)
            case .tab: handled = engine.sendShortcut("\t", modifiers: pending)
            case .enter: handled = engine.sendShortcut("\r", modifiers: pending)
            case .navigation(let key): handled = engine.navigate(key, modifiers: pending)
            case .delete: handled = engine.sendShortcut("\u{7F}", modifiers: pending)
            default: handled = false
            }
        } else {
            switch action {
            case .text(let text): engine.type(outputText(text), touch: touch)
            case .delete: engine.backspace()
            case .line: performLineAction()
            case .tab: engine.tab()
            case .space: typeSpace()
            case .enter: engine.newline()
            case .indent: engine.indent()
            case .outdent:
                if engine.settings.compatibility == .remoteDesktop { showStatus("Use the client’s Shift-Tab") }
                else { engine.outdent() }
            case .navigation(let key): handled = engine.navigate(key)
            default: break
            }
        }
        if !handled { showStatus(pending.isEmpty ? "Host limits cursor movement" : "Shortcut unavailable · use the client’s keys") }
        if action != .space || !pending.isEmpty { lastSpaceTime = .distantPast }
        if case .text(let text) = action, text == "'", pending.isEmpty, numbers, !functionLayer,
           engine.settings.smartEditingEnabled, matchedField?.kind != .number,
           let before = engine.document.contextBeforeInput(maximumCharacters: 2), before.count == 2,
           before.last == "'", before.first?.isLetter == true {
            // An apostrophe right after a letter is a contraction or a
            // possessive, so a letter comes next: go back to the letters.
            numbers = false; moreSymbols = false; rebuild()
        }
        if case .text = action, capturedUppercase == nil {
            if shiftHeld { shiftUsed = true }
            if uppercase && !capsLock { uppercase = false; autoShifted = false; rebuild() }
        }
        updateAutoCapitalization()
        refreshContext()
    }

    private var proseInputActive: Bool {
        !isEditingSnippet && engine.settings.smartEditingEnabled && engine.document.capitalizesSentences
    }
    /// A quick second Space after a word becomes ". ", replacing only a verified space.
    private func typeSpace() {
        if preferences.settings.periodShortcut, proseInputActive,
           Date().timeIntervalSince(lastSpaceTime) < 1.5,
           ProseInputPolicy.doubleSpaceMakesPeriod(before: engine.document.contextBeforeInput(maximumCharacters: 2)) {
            engine.invalidateAutocorrection()
            if engine.document.replaceTextBeforeCursor(" ", with: ". ") { lastSpaceTime = .distantPast; return }
        }
        engine.type(" ")
        lastSpaceTime = Date()
    }
    private func updateAutoCapitalization() {
        let wanted = preferences.settings.autoCapitalize && proseInputActive && !numbers && !functionLayer && !capsLock
            && engine.document.selectedText == nil
            && ProseInputPolicy.startsSentence(before: engine.document.contextBeforeInput(maximumCharacters: 8))
        if wanted {
            guard !uppercase else { return }
            uppercase = true; autoShifted = true; rebuild()
        } else if autoShifted {
            autoShifted = false
            if uppercase && !capsLock { uppercase = false; rebuild() }
        }
    }
    /// The host changed its text, selection or field: re-evaluate sentence
    /// capitals before refreshing suggestions and the return key.
    func hostContextDidChange() {
        matchFieldAndStyle()
        updateAutoCapitalization()
        refreshContext()
    }

    /// Follows the focused field: a number field opens on the digits, a web
    /// or email field changes one Everyday key, and with the Labs option the
    /// rows follow whether the field is for sentences.
    private func matchFieldAndStyle() {
        guard !isEditingSnippet else { return }
        let document = engine.document
        let field = (identifier: document.autocorrectionContextIdentifier, kind: document.fieldKind)
        var changed = false
        if matchedField?.identifier != field.identifier || matchedField?.kind != field.kind {
            let previous = matchedField?.kind
            matchedField = field
            if field.kind == .number, !numbers {
                numbers = true; moreSymbols = false; changed = true
            } else if previous == .number, field.kind != .number, numbers {
                numbers = false; changed = true
            }
            if builtStyle == .everyday, previous != field.kind { changed = true }
        }
        if activeStyle != builtStyle {
            engine.settings = effectiveSettings
            changed = true
        }
        if changed { rebuild() }
    }

    func refreshContext() {
        if let draft = snippetDraft {
            if spacePreview != nil { spacePreview = nil; showSpacePreview() }
            snippetPanel?.update(draft); return
        }
        if engine.document.returnKeyLabel != displayedReturnLabel { rebuild() } else { updateReturnKeyFill() }
        if preferences.settings.autocorrectProse { engine.validateAutocorrectionContext() }
        engine.validateSnippetSession()
        let completions = engine.completions
        // The text may have changed: a preview still waiting is for old text.
        previewTask?.cancel(); previewTask = nil
        let pending = dictationPhase == nil ? pendingCorrectionWhenReady() : nil
        updateBar(completions: completions, pending: pending)
        if pending?.corrected != spacePreview {
            spacePreview = pending?.corrected
            showSpacePreview()
        }
        applyTouchBias()
        // Without the bar, suggestions remain available in the shared tools
        // and settings menu.
        let words = swipeWords.isEmpty ? completions : swipeWords
        let generation = swipeWords.isEmpty ? nil : swipeGeneration
        guard words != displayedSuggestions || generation != displayedSwipeGeneration else { return }
        displayedSuggestions = words
        displayedSwipeGeneration = generation
        updateCombinedMenu()
    }

    /// Chooses what the suggestion bar offers for the text at the cursor.
    private func updateBar(completions: [String], pending: (original: String, corrected: String)?) {
        guard wantsBar else {
            if !barEntries.isEmpty { barEntries = []; suggestionBar.show([]) }
            return
        }
        let settings = engine.settings
        var entries: [BarEntry] = []
        if dictationPhase != nil {
            // The listening strip covers the bar and offers Cancel and Insert.
            entries = []
        } else if let hint = engine.snippetHint {
            entries = [.snippetNext(hint), .snippetDone]
        } else if pendingDictation != nil {
            entries = [.insertDictation, .discardDictation]
        } else if !swipeWords.isEmpty {
            let current = lastSwipeWord?.lowercased()
            entries = swipeWords.filter { $0.lowercased() != current }.prefix(3).map(BarEntry.swipe)
        } else {
            if settings.labs.contains(.emojiShortcodes), settings.smartEditingEnabled, let index = language.emoji,
               let query = EmojiIndex.query(before: engine.document.contextBeforeInput(maximumCharacters: 48) ?? "") {
                entries = index.matches(prefix: query, limit: 5).map { .emoji(query: query, alias: $0.alias, emoji: $0.emoji) }
            }
            if entries.isEmpty, let result = engine.calculation {
                entries = result.values.prefix(3).map { .calculation(value: $0, result: result) }
            }
            if entries.isEmpty {
                if let correction = engine.revertibleCorrection {
                    entries.append(.revert(original: correction.original))
                    entries += completions.map(BarEntry.completion)
                } else if let pending {
                    // Space is about to change this word: say to what, with the
                    // word as typed beside it, before it happens.
                    entries = [.keepTyped(pending.original), .correction(pending.corrected)]
                    let shown = pending.corrected.lowercased()
                    entries += completions.filter { $0.lowercased() != shown }.prefix(1).map(BarEntry.completion)
                } else {
                    if let word = wordToOffer() { entries.append(.addWord(word)) }
                    entries += completions.map(BarEntry.completion)
                }
            }
        }
        guard entries != barEntries else { return }
        barEntries = entries
        suggestionBar.show(entries.map(barItem))
    }

    /// Writes on the space bar what pressing it will change the word being
    /// typed to, or puts its own legend back. The bar can be hidden (the Code
    /// style's default, and every short keyboard), and a correction should
    /// never come as a surprise there.
    private func showSpacePreview() {
        guard let space = rows.last?.first(where: { $0.action == .space }) else { return }
        // A snippet being edited has its own text; the preview is not about it.
        if let spacePreview, !isEditingSnippet {
            space.legend.text = "→ " + spacePreview
            space.legend.textColor = palette.accent
            // The Code style's bracket keys are in the accent color too, so
            // an outline marks the one key that is about to change something.
            space.layer.borderWidth = 2
            space.layer.borderColor = palette.accent.resolvedColor(with: traitCollection).cgColor
            space.accessibilityValue = "Changes the word to " + spacePreview
        } else {
            space.legend.text = spaceLegend
            space.legend.textColor = palette.text
            space.layer.borderWidth = 0
            space.accessibilityValue = nil
        }
    }

    /// What Space will change the word being typed to, when that is known or
    /// costs nothing to find. Otherwise nil for now: the bar and the space
    /// bar keep their usual look, and the answer is worked out once typing
    /// pauses.
    private func pendingCorrectionWhenReady() -> (original: String, corrected: String)? {
        if engine.pendingCorrectionIsReady || correctionPreviewDelay <= .zero { return engine.pendingCorrection }
        let delay = correctionPreviewDelay
        previewTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            self.previewTask = nil
            // The engine keeps the answer for this text, so the refresh shows it.
            _ = self.engine.pendingCorrection
            self.refreshContext()
        }
        return nil
    }

    /// A word the spelling checker does not know, which the person may want
    /// kept as typed from now on.
    private func wordToOffer() -> String? {
        guard engine.settings.autocorrectProse, engine.document.allowsAutocorrection, let prose = proseCorrector,
              let word = engine.wordBeforeCursor, word.count >= 3, !engine.vocabulary.contains(word),
              prose.isMisspelled(word) else { return nil }
        return word
    }

    private func barItem(_ entry: BarEntry) -> SuggestionBar.Item {
        switch entry {
        case .completion(let word), .swipe(let word):
            return .init(title: word, spoken: word)
        case .emoji(_, let alias, let emoji):
            return .init(title: emoji, spoken: alias.replacingOccurrences(of: "_", with: " "))
        case .calculation(let value, _):
            return .init(title: "= " + value, spoken: "Result " + value, emphasized: true)
        case .addWord(let word):
            return .init(title: "+ “\(word)”", spoken: "Add \(word) to your words", emphasized: true)
        case .revert(let original):
            return .init(title: "↩ “\(original)”", spoken: "Undo the correction and keep \(original)", emphasized: true)
        case .keepTyped(let word):
            return .init(title: "“\(word)”", spoken: "Keep \(word) as typed", holdHint: "Add \(word) to your words")
        case .correction(let word):
            return .init(title: word, spoken: "\(word). Space changes the word to this.", emphasized: true)
        case .snippetNext(let hint):
            let name = hint.placeholder.isEmpty ? "Next stop" : hint.placeholder
            return .init(title: "\(name) ⇥ \(hint.index)/\(hint.count)",
                         spoken: "Go to the next snippet stop. This is stop \(hint.index) of \(hint.count).", emphasized: true)
        case .snippetDone:
            return .init(title: "Done", spoken: "Finish the snippet")
        case .insertDictation:
            return .init(title: "Insert dictation", spoken: "Insert the dictated text here", emphasized: true)
        case .discardDictation:
            return .init(title: "Discard", spoken: "Discard the dictated text")
        }
    }

    private func selectBarEntry(_ index: Int) {
        guard barEntries.indices.contains(index), !isEditingSnippet else { return }
        statusTask?.cancel(); statusLabel.isHidden = true
        switch barEntries[index] {
        case .completion(let word):
            guard lastSwipeWord == nil else { break }
            accept(word)
        case .swipe(let word):
            guard lastSwipeWord != nil else { break }
            accept(word)
        case .emoji(let query, _, let emoji):
            engine.acceptEmoji(emoji, for: query)
        case .calculation(let value, let result):
            engine.acceptCalculation(value, for: result)
        case .addWord(let word):
            addWord(word)
        case .revert:
            engine.revertCorrection()
        case .keepTyped:
            engine.keepTypedWord()
        case .correction:
            // The same as Space: the correction, then one space.
            engine.type(" ")
        case .snippetNext:
            engine.advanceSnippet()
        case .snippetDone:
            engine.endSnippetSession()
        case .insertDictation:
            resolvePendingDictation(insert: true)
        case .discardDictation:
            resolvePendingDictation(insert: false)
        }
        playKeyFeedback()
        lastSpaceTime = .distantPast
        updateAutoCapitalization()
        refreshContext()
    }

    /// Holding the word as typed adds it to the person's words, so it is
    /// never corrected again. Any other entry acts as it does on a tap.
    private func holdBarEntry(_ index: Int) {
        guard barEntries.indices.contains(index), !isEditingSnippet else { return }
        guard case .keepTyped(let word) = barEntries[index] else { selectBarEntry(index); return }
        addWord(word)
        playKeyFeedback()
        refreshContext()
    }

    // MARK: Pull-down shortcuts

    private func beginPull(for key: KeyButton) {
        pull = nil
        let settings = engine.settings
        // Swipe typing owns finger movement across the letters, so the two
        // are not offered together.
        guard !isEditingSnippet, !numbers, !functionLayer, settings.keyGestures,
              !(settings.swipeTyping && settings.smartEditingEnabled),
              !UIAccessibility.isVoiceOverRunning, !UIAccessibility.isSwitchControlRunning,
              case .text(let text) = key.action, text.count == 1,
              keyPresses[ObjectIdentifier(key)]?.modifiers.isEmpty == true else { return }
        let letter = text.lowercased()
        let action = gestureAction(for: letter, settings: settings)
        guard action != .off else { return }
        pull = PullGesture(key: ObjectIdentifier(key), action: action, letter: letter)
    }

    /// What pulling down on `letter` does here. The Dictate shortcut is left
    /// out where Dictate is not offered, so the pull types the letter.
    private func gestureAction(for letter: String, settings: KeyboardSettings) -> GestureAction {
        let action = KeyGestureMap.action(for: letter, settings: settings)
        return action == .command(.dictate) && !offersDictate ? .off : action
    }

    /// Arms the shortcut once the finger has moved clearly downward from where
    /// it landed, and disarms it again if the finger wanders sideways or far away.
    private func updatePull(for key: KeyButton, at location: CGPoint) {
        guard var current = pull, current.key == ObjectIdentifier(key), alternatesPopup == nil,
              let start = key.touchDownPoint else { return }
        let dx = abs(location.x - start.x), dy = location.y - start.y
        let height = max(key.frame.height, 30)
        let armed = dy >= max(26, 0.6 * height) && dx <= max(22, 0.6 * dy) && dy <= 2.2 * height + 26
        guard armed != current.armed else { return }
        current.armed = armed
        pull = current
        if armed {
            alternatesTask?.cancel(); alternatesTask = nil; alternatesKey = nil; alternatesTouch = nil
            hidePreview()
            showPullLabel(KeyGestureMap.label(for: current.action, letter: current.letter) ?? "", for: key)
            if capabilities.allows(.haptics, in: preferences.settings) { feedback?.generator.impactOccurred(intensity: 0.6) }
        } else {
            hidePullLabel()
        }
    }

    /// Ends a press that armed a shortcut by running it instead of typing.
    /// Returns false, changing nothing else, for an ordinary press.
    private func finishPull(for key: KeyButton) -> Bool {
        guard let current = pull, current.key == ObjectIdentifier(key) else { return false }
        pull = nil; hidePullLabel()
        guard current.armed else { return false }
        hidePreview()
        finishPress(key)
        runGesture(current.action, letter: current.letter)
        return true
    }

    private func runGesture(_ action: GestureAction, letter: String) {
        statusTask?.cancel(); statusLabel.isHidden = true
        invalidateSwipeContext()
        switch action {
        case .command(.paste): pasteFromClipboard()
        case .command(.dictate): startDictation()
        default:
            if !engine.run(action, letter: letter) { showStatus("That shortcut isn’t available here") }
        }
        lastSpaceTime = .distantPast
        updateAutoCapitalization()
        refreshContext()
    }

    private func showPullLabel(_ text: String, for key: KeyButton) {
        hidePullLabel()
        let label = UILabel()
        label.text = text
        label.font = .systemFont(ofSize: 14, weight: .semibold)
        label.textAlignment = .center
        label.backgroundColor = palette.callout; label.textColor = palette.accent
        label.layer.cornerRadius = 10; label.layer.cornerCurve = .continuous
        label.clipsToBounds = true
        label.isUserInteractionEnabled = false
        label.isAccessibilityElement = false
        label.accessibilityIdentifier = "keyboard.shortcut"
        let width = min(max(0, bounds.width - 8), max(64, label.intrinsicContentSize.width + 20))
        let x = max(4, min(bounds.width - width - 4, key.frame.midX - width / 2))
        label.frame = CGRect(x: x, y: max(safeAreaInsets.top, key.frame.minY - 38), width: width, height: 34)
        addSubview(label); pullLabel = label
    }
    private func hidePullLabel() { pullLabel?.removeFromSuperview(); pullLabel = nil }

    // MARK: Space bar trackpad

    /// A still hold on the space bar turns the keyboard into a trackpad: the
    /// cursor then follows the finger in both directions until it lifts.
    private func scheduleTrackpad(for key: KeyButton) {
        trackpadTask?.cancel(); trackpadTask = nil
        guard key.action == .space, !isEditingSnippet, preferences.settings.cursorScrubbing,
              preferences.settings.compatibility != .terminal,
              keyPresses[ObjectIdentifier(key)]?.modifiers.isEmpty == true,
              !UIAccessibility.isVoiceOverRunning, !UIAccessibility.isSwitchControlRunning else { return }
        trackpadOrigin = key.touchDownPoint ?? CGPoint(x: key.frame.midX, y: key.frame.midY)
        trackpadTask = Task { [weak self, weak key] in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled, let self, let key, self.activeKeyPresses.contains(ObjectIdentifier(key)),
                  !self.isScrubbing else { return }
            self.trackpadTask = nil
            self.trackpadActive = true
            self.trackpadSteps = (0, 0)
            self.invalidateSwipeContext(); self.engine.invalidateAutocorrection(); self.hidePreview()
            self.setLegendsDimmed(true)
            if self.capabilities.allows(.haptics, in: self.preferences.settings) { self.feedback?.generator.impactOccurred(intensity: 0.7) }
        }
    }

    private func moveTrackpad(to location: CGPoint) {
        let wantedX = Int((location.x - trackpadOrigin.x) / 9), wantedY = Int((location.y - trackpadOrigin.y) / 22)
        while trackpadSteps.x != wantedX {
            let step = wantedX > trackpadSteps.x ? 1 : -1
            engine.navigate(step > 0 ? .right : .left)
            trackpadSteps.x += step
        }
        while trackpadSteps.y != wantedY {
            let step = wantedY > trackpadSteps.y ? 1 : -1
            engine.navigate(step > 0 ? .down : .up)
            trackpadSteps.y += step
        }
    }

    /// Ends a space-bar press that became the trackpad, without typing a space.
    private func endTrackpad(for key: KeyButton) -> Bool {
        guard key.action == .space, trackpadActive else { return false }
        finishPress(key)
        lastSpaceTime = .distantPast
        refreshContext()
        return true
    }

    private func cancelTrackpad() {
        trackpadTask?.cancel(); trackpadTask = nil
        guard trackpadActive else { return }
        trackpadActive = false
        setLegendsDimmed(false)
    }

    private func setLegendsDimmed(_ dimmed: Bool) {
        let alpha: CGFloat = dimmed ? 0.2 : 1
        for key in rows.flatMap({ $0 }) {
            key.legend.alpha = alpha; key.hint.alpha = alpha; key.imageView?.alpha = alpha
        }
    }

    // MARK: Dictation and paste

    func startDictation() {
        guard !isEditingSnippet else { showStatus("Finish the snippet before dictating"); return }
        guard !isPreview, let onDictate else {
            showStatus("Dictation starts from the keyboard in other apps, with Full Access. Here, use Voice in the playground.")
            return
        }
        // Nothing on screen offers Dictate without Full Access. A shortcut
        // that still reaches here gets the reason, never silence.
        guard hasFullAccess else { showStatus(Self.dictateNeedsFullAccess, seconds: 5); return }
        engine.invalidateAutocorrection(); invalidateSwipeContext()
        onDictate()
    }

    /// Inserts the clipboard's text. The clipboard is read only at this
    /// press, and nothing read from it is kept.
    private func pasteFromClipboard() {
        guard capabilities.allows(.pasteKey, in: preferences.settings) else {
            showStatus(isPreview ? "Paste works in the keyboard in other apps, with Full Access"
                : hasFullAccess ? "Turn on the Paste key under Full Access features in the gear menu"
                : "Paste needs Full Access. Without it, touch and hold the text to paste.")
            return
        }
        guard UIPasteboard.general.hasStrings, let text = UIPasteboard.general.string, !text.isEmpty else {
            note(.pasteEmpty); showStatus("Nothing to paste"); return
        }
        engine.invalidateAutocorrection(); invalidateSwipeContext()
        engine.document.insert(String(text.prefix(100_000)))
        note(.pasted)
    }

    /// Makes the touch areas of likely next letters a few points larger, at
    /// the cost of unlikely neighbors. A Labs option; keys never move on screen.
    private func applyTouchBias() {
        let keys = rows.flatMap { $0 }
        for key in keys where !key.baseTouchFrame.isEmpty && key.touchFrame != key.baseTouchFrame { key.touchFrame = key.baseTouchFrame }
        guard preferences.settings.labs.contains(.predictiveTargets), !numbers, !functionLayer, !isEditingSnippet,
              let weights = engine.nextLetterWeights() else { return }
        let emphasis = TouchTargetBias.emphasis(weights)
        func value(_ key: KeyButton) -> Double? {
            guard !key.isHidden, case .text(let text) = key.action, text.count == 1,
                  let scalar = text.lowercased().unicodeScalars.first, (97...122).contains(scalar.value) else { return nil }
            return emphasis[Int(scalar.value) - 97]
        }
        for row in rows {
            for (left, right) in zip(row, row.dropFirst()) {
                guard let leftValue = value(left), let rightValue = value(right),
                      abs(left.baseTouchFrame.maxX - right.baseTouchFrame.minX) < 1 else { continue }
                let shift = CGFloat(TouchTargetBias.boundaryShift(left: leftValue, right: rightValue, keyWidth: Double(left.frame.width)))
                guard shift != 0 else { continue }
                left.touchFrame.size.width += shift
                right.touchFrame.origin.x += shift
                right.touchFrame.size.width -= shift
            }
        }
    }

    /// Loads the bundled word list, and the word pairs and emoji names that
    /// are turned on, in the background when a feature needs them and memory allows.
    func prepareLanguageResources() {
        let settings = preferences.settings
        guard !isEditingSnippet, needsLanguageResources else { return }
        language.prepare(pairs: settings.contextPrediction, emoji: settings.labs.contains(.emojiShortcodes))
    }

    /// Frees the word list and swipe index, and lowers the features allowed
    /// for the rest of this process. Called on a system memory warning.
    func handleMemoryWarning() {
        language.memoryWarning()
        releaseTransientResources()
    }

    /// A key's touch-down point in the same width-normalized space as
    /// `swipeKeyCenters()`. Kept only while the current word is tracked.
    private func tapPoint(_ key: KeyButton) -> SwipePoint? {
        guard bounds.width > 0, let point = key.touchDownPoint, key.superview === self else { return nil }
        return SwipePoint(x: Double(point.x / bounds.width), y: Double(point.y / bounds.width))
    }

    /// The system spelling checker decides which words are misspelled. When the
    /// bundled list is loaded, the replacement is chosen from it and the
    /// document's own words by tap position and frequency; otherwise from the
    /// checker's guesses, as before.
    private func correction(for word: String) -> String? {
        guard let prose = proseCorrector else { return nil }
        guard language.tier >= .standard else { language.release(); return prose.correction(for: word) }
        guard let lexicon = language.lexicon else { prepareLanguageResources(); return prose.correction(for: word) }
        let corrector = TouchCorrector(lexicon: lexicon, pairs: preferences.settings.contextPrediction ? language.pairs : nil)
        let document = engine.documentVocabulary()
        let geometry = KeyGeometry(centers: swipeKeyCenters())
        let touches = geometry == nil ? [] : engine.correctionTouches
        if corrector.isKnown(word, document: document) {
            // The bar's preview asks about a word still being typed: no word
            // has been accepted yet, so there is nothing to learn from.
            if let geometry, !engine.isPreviewingCorrection { learnTaps(word, touches: touches, geometry: geometry) }
            return nil
        }
        guard prose.isMisspelled(word) else { return nil }
        return corrector.correction(for: word, touches: touches, geometry: geometry ?? .qwerty,
                                    adaptation: currentTouchAdaptation(), document: document,
                                    previous: engine.correctionPreviousWord)
    }

    private func currentTouchAdaptation() -> TouchAdaptation? {
        guard preferences.settings.learnTapPositions else { return nil }
        if !touchAdaptationLoaded { touchAdaptation = preferences.loadTouchAdaptation(); touchAdaptationLoaded = true }
        return touchAdaptation
    }

    /// With learning on, a listed word accepted as typed confirms which key
    /// each tap meant. Only per-key average offsets are kept, never the word.
    private func learnTaps(_ word: String, touches: [SwipePoint?], geometry: KeyGeometry) {
        guard touches.count == word.count, currentTouchAdaptation() != nil else { return }
        let wasInUse = touchAdaptation.isInUse
        var learned = false
        for (letter, touch) in zip(word, touches) {
            if let touch, touchAdaptation.record(letter: letter, touch: touch, geometry: geometry) { learned = true }
        }
        guard learned else { return }
        tapLearningWords += 1
        unsavedTouchSamples += 1
        if unsavedTouchSamples >= 20 { saveTouchAdaptation() }
        if !wasInUse && touchAdaptation.isInUse {
            showStatus("Tap learning: autocorrect now uses where you tap. Progress is in Editing preferences.", seconds: 5)
        }
    }

    private enum TapLearningState {
        case off, needsAutocorrect, needsEditorProfile, editingSnippet, pausedInField, pausedForMemory, learning
    }

    /// Whether tap learning can learn right now, in this field.
    private var tapLearningState: TapLearningState {
        let settings = preferences.settings
        guard settings.learnTapPositions else { return .off }
        guard settings.smartEditingEnabled else { return .needsEditorProfile }
        guard settings.autocorrectProse else { return .needsAutocorrect }
        if isEditingSnippet { return .editingSnippet }
        guard engine.document.allowsAutocorrection else { return .pausedInField }
        guard language.tier >= .standard else { return .pausedForMemory }
        return .learning
    }

    /// Tap learning's switch, with whether it is learning in this field and
    /// what it has learned, measured when the menu opens.
    func tapLearningMenu() -> UIMenu {
        let settings = preferences.settings
        func line(_ text: String, _ detail: String? = nil) -> UIAction {
            let action = UIAction(title: text, attributes: .disabled) { _ in }
            action.subtitle = detail
            return action
        }
        let canLearn = settings.smartEditingEnabled && settings.autocorrectProse
        let toggle = UIAction(title: "Learn my tap positions",
            attributes: canLearn ? [] : .disabled,
            state: settings.learnTapPositions ? .on : .off) { [weak self] _ in
                guard let self else { return }
                self.preferences.settings.learnTapPositions.toggle()
                self.applySettings()
                if self.isPreview { return }
                switch self.tapLearningState {
                case .off: self.showStatus("Tap learning is off. What it learned was erased.")
                case .learning: self.showStatus("Learning from words you tap and keep. Progress is in Editing preferences.", seconds: 5)
                default: self.showStatus("Tap learning is on. It starts in a field that allows autocorrect.", seconds: 5)
                }
            }
        // Say why the switch is greyed out instead of leaving it looking broken.
        toggle.subtitle = !settings.smartEditingEnabled
            ? "Works in the Code editor input profile, with Autocorrect prose on."
            : settings.autocorrectProse
                ? "Sharpens autocorrect. Stays on this device; turning it off erases it."
                : "Turn on Autocorrect prose first, in Editing preferences."
        var items: [UIMenuElement] = [toggle]
        let menuSubtitle: String
        if isPreview {
            // Autocorrect, and so learning, stays off in the playground.
            items.append(line("Learns in TabForge in other apps", "Open its gear menu there to see what it has learned."))
            menuSubtitle = settings.learnTapPositions ? "On" : canLearn ? "Off" : "Off · needs Autocorrect prose"
        } else if !settings.learnTapPositions {
            menuSubtitle = canLearn ? "Off" : "Off · needs Autocorrect prose"
        } else {
            let adaptation = currentTouchAdaptation() ?? TouchAdaptation()
            let summary = adaptation.summary
            let state = tapLearningState
            let now: String, short: String
            switch state {
            case .learning:
                now = "Learning in this field"
                short = summary.isInUse
                    ? "Learning · \(summary.tunedLetters.count) of \(TapLearningSummary.letterCount) letters tuned"
                    : "Learning · getting started"
            case .pausedInField: now = "Paused: this field turns autocorrect off"; short = "On · paused in this field"
            case .pausedForMemory: now = "Paused: iOS is short on memory"; short = "On · paused to save memory"
            case .needsAutocorrect: now = "Paused: turn on Autocorrect prose"; short = "On · needs Autocorrect prose"
            case .needsEditorProfile: now = "Paused: works in the Code editor profile"; short = "On · needs the Code editor profile"
            case .editingSnippet: now = "Paused while you edit a snippet"; short = "On · paused"
            case .off: now = "Off"; short = "Off"
            }
            let words = tapLearningWords
            var status: [UIMenuElement] = [
                line(now, "Learns from words you tap out, spelled right, and finish with Space."),
                line(words == 0
                     ? "No words yet since the keyboard opened"
                     : "Learned from \(words) \(words == 1 ? "word" : "words") since the keyboard opened"),
                line(summary.progress, summary.remaining)
            ]
            if let habit = summary.habit { status.append(line(habit)) }
            items.append(UIMenu(options: .displayInline, children: status))
            let forget = UIAction(title: "Forget what it learned", image: UIImage(systemName: "trash"),
                                  attributes: adaptation.isEmpty ? .disabled : .destructive) { [weak self] _ in
                guard let self else { return }
                self.touchAdaptation = TouchAdaptation(); self.touchAdaptationLoaded = true
                self.unsavedTouchSamples = 0; self.tapLearningWords = 0
                self.preferences.eraseTouchAdaptation()
                self.showStatus("Tap positions forgotten. Learning starts over.")
            }
            forget.subtitle = "Learning stays on and starts again."
            items.append(UIMenu(options: .displayInline, children: [forget]))
            menuSubtitle = short
        }
        items.append(line("Suggestions don’t learn from typing", "They use nearby text, built-in lists and words you add with + in the bar."))
        let menu = UIMenu(title: "Tap learning", image: UIImage(systemName: "hand.tap"), children: items)
        menu.subtitle = menuSubtitle
        return menu
    }

    private func saveTouchAdaptation() {
        guard unsavedTouchSamples > 0, touchAdaptationLoaded else { return }
        preferences.saveTouchAdaptation(touchAdaptation)
        unsavedTouchSamples = 0
    }

    /// Use iOS's keyboard lexicon to leave names and text-shortcut inputs alone.
    /// Keep only bounded words in memory; never persist or log the lexicon.
    func useSupplementaryLexicon(_ lexicon: UILexicon) {
        guard !isEditingSnippet, preferences.settings.autocorrectProse else { return }
        supplementaryProtectedWords = Set(lexicon.entries.prefix(4096).flatMap { [$0.userInput, $0.documentText] }
            .filter { !$0.isEmpty && $0.count <= 64 }.map { $0.lowercased() })
        hasSupplementaryLexicon = true
        proseCorrector?.protectedWords = supplementaryProtectedWords
    }
    private func accept(_ word: String) {
        guard !isEditingSnippet else { return }
        engine.invalidateAutocorrection()
        latchedModifiers = []; usedHeldModifiers.formUnion(heldModifiers); updateModifierButtons()
        if let last = lastSwipeWord {
            // A verified native replacement temporarily selects its source.
            // Preserve alternatives across those synchronous host callbacks.
            let alternatives = swipeWords
            // An alternative keeps the capitals the swiped word was given.
            let cased = last.count > 1 && last == last.uppercased() && last != last.lowercased() ? word.uppercased()
                : last.first?.isUppercase == true ? word.prefix(1).uppercased() + word.dropFirst() : word
            guard swipeReplacementAnchor?.matches(engine.document) == true,
                  engine.document.replaceTextBeforeCursor(last, with: cased) else {
                invalidateSwipeContext(); refreshContext(); return
            }
            lastSwipeWord = cased
            swipeWords = alternatives
            swipeReplacementAnchor = SwipeAnchor(engine.document)
            swipeGeneration &+= 1
            // Every retained alternative belongs to the source word and anchor
            // shown when its menu was built. Refresh them after replacement.
            updateCombinedMenu()
        } else { engine.complete(word) }
        refreshContext()
    }

    /// Delete right after a swipe removes the whole swiped word, as on the
    /// system keyboard. Only the verified word at the same cursor is removed;
    /// otherwise Delete removes one character as usual.
    private func deleteSwipedWord() -> Bool {
        guard let word = lastSwipeWord, swipeReplacementAnchor?.matches(engine.document) == true else { return false }
        engine.invalidateAutocorrection()
        guard engine.document.replaceTextBeforeCursor(word, with: "") else { return false }
        invalidateSwipeContext()
        lastSpaceTime = .distantPast
        updateAutoCapitalization()
        refreshContext()
        return true
    }

    private var snippetInputSettings: KeyboardSettings {
        var settings = preferences.settings
        settings.compatibility = .editor
        settings.autoPair = false; settings.skipClosingDelimiter = false
        settings.smartIndent = false; settings.autocorrectProse = false
        settings.suggestions = false; settings.swipeTyping = false
        return settings
    }

    func beginSnippetEditing(_ snippet: CodeSnippet?) {
        guard !isEditingSnippet, activeKeyPresses.isEmpty, keyPresses.isEmpty else { showStatus("Release the keys before editing a snippet"); return }
        if let snippet, snippet.name.count > 80 || snippet.text.count > 4096 {
            showStatus("This snippet exceeds the editor limit. Names allow 80 characters; text allows 4,096."); return
        }
        releaseTransientResources()
        let draft = KeyboardSnippetDraft(snippet: snippet)
        snippetDraft = draft
        documentRouter.local = draft.document; documentRouter.localLimit = draft.limit
        engine.settings = snippetInputSettings
        let panel = SnippetDraftPanel()
        panel.tintColor = ScriptTheme.accent
        panel.onCancel = { [weak self] in self?.finishSnippetEditing(save: false) }
        panel.onSave = { [weak self] in self?.finishSnippetEditing(save: true) }
        panel.onField = { [weak self] name in self?.selectSnippetField(name: name) }
        panel.onClear = { [weak self] in
            guard let self, let draft = self.snippetDraft, self.activeKeyPresses.isEmpty, self.keyPresses.isEmpty else { return }
            draft.document.selection = NSRange(location: 0, length: draft.document.text.utf16.count)
            self.documentRouter.insert("")
        }
        snippetPanel = panel; addSubview(panel); panel.update(draft)
        onSnippetEditingChanged?(true)
        rebuild(); updateMenus(); setNeedsLayout()
        onHeightChange?(desiredHeight)
        UIAccessibility.post(notification: .layoutChanged, argument: panel)
    }

    func selectSnippetField(name: Bool) {
        guard let draft = snippetDraft else { return }
        guard activeKeyPresses.isEmpty, keyPresses.isEmpty else { pendingSnippetField = name; snippetPanel?.update(draft); return }
        stopDeleting(); clearModifiers()
        draft.editingName = name
        documentRouter.local = draft.document; documentRouter.localLimit = draft.limit
        snippetPanel?.update(draft)
    }

    func finishSnippetEditing(save: Bool) {
        guard let draft = snippetDraft else { return }
        guard activeKeyPresses.isEmpty, keyPresses.isEmpty else { pendingSnippetClose = save; return }
        if save {
            guard let snippet = draft.snippet else { showStatus("Enter a name and snippet text before saving"); return }
            if let index = preferences.settings.snippets.firstIndex(where: { $0.id == snippet.id }) { preferences.settings.snippets[index] = snippet }
            else { preferences.settings.snippets.append(snippet) }
        }
        closeSnippetDraft()
        showStatus(save ? "Snippet saved. Choose it from Snippets to insert." : "Snippet changes discarded")
    }

    private func completePendingSnippetAction() {
        guard isEditingSnippet, activeKeyPresses.isEmpty, keyPresses.isEmpty else { return }
        if let save = pendingSnippetClose { pendingSnippetClose = nil; finishSnippetEditing(save: save) }
        else if let name = pendingSnippetField { pendingSnippetField = nil; selectSnippetField(name: name) }
    }

    private func closeSnippetDraft() {
        guard isEditingSnippet else { return }
        stopDeleting(); hidePreview(); clearModifiers()
        engine.invalidateAutocorrection()
        documentRouter.local = nil
        snippetDraft = nil; snippetPanel?.removeFromSuperview(); snippetPanel = nil
        pendingSnippetClose = nil; pendingSnippetField = nil
        uppercase = false; capsLock = false; shiftHeld = false; shiftUsed = false
        engine.settings = effectiveSettings
        rebuild(); updateMenus(); setNeedsLayout()
        onHeightChange?(desiredHeight)
        onSnippetEditingChanged?(false)
    }

    private var storageDescription: String {
        if isPreview {
            return preferences.sharesWithKeyboard
                ? "Changes here also apply to TabForge in other apps"
                : "Changes here last until the app closes"
        }
        let access = hasFullAccess
            ? " Full Access is on; each feature that uses it has its own switch. Dictation inside the keyboard is on until you turn it off; the others are off until you turn them on."
            : " Full Access is off, so the Dictate key is hidden. Nothing else here needs it."
        return (preferences.readsFromApp
            ? "Saved in this keyboard, with changes from the TabForge app."
            : "Saved in this keyboard.") + access
    }

    private func updateMenus() {
        let settings = preferences.settings
        let terminal = engine.settings.compatibility == .terminal
        deleteLineButton.setImage(terminal ? nil : UIImage(systemName: "text.badge.minus"), for: .normal)
        deleteLineButton.setTitle(terminal ? "^U" : nil, for: .normal)
        deleteLineButton.titleLabel?.font = .monospacedSystemFont(ofSize: 14, weight: .semibold)
        deleteLineButton.accessibilityLabel = terminal ? "Send Ctrl-U" : "Delete line"
        deleteLineButton.accessibilityHint = terminal
            ? "Sends the terminal's line clearing command. Behavior depends on the shell."
            : "Deletes the current line when the app exposes its boundaries. Use Delete for selected text."
        deleteLineButton.isEnabled = settings.compatibility != .remoteDesktop
        func toggle(_ title: String, _ keyPath: WritableKeyPath<KeyboardSettings, Bool>) -> UIAction {
            UIAction(title: title, state: settings[keyPath: keyPath] ? .on : .off) { [weak self] _ in
                guard let self else { return }
                self.preferences.settings[keyPath: keyPath].toggle(); self.applySettings()
            }
        }
        let autocorrect = UIAction(title: "Autocorrect prose (English)",
            attributes: settings.smartEditingEnabled ? [] : .disabled,
            state: settings.autocorrectProse ? .on : .off) { [weak self] _ in
                guard let self else { return }
                self.preferences.settings.autocorrectProse.toggle()
                self.applySettings()
                if self.preferences.settings.autocorrectProse && !self.engine.document.allowsAutocorrection {
                    self.showStatus("Autocorrect is unavailable in this field")
                }
            }
        // Built when Editing preferences opens, so its status is current.
        let tapLearning = UIDeferredMenuElement.uncached { [weak self] completion in
            MainActor.assumeIsolated {
                guard let menu = self?.tapLearningMenu() else { completion([]); return }
                completion([menu])
            }
        }
        autocorrect.subtitle = "On Space in supported prose fields. Delete immediately to undo."
        let hapticsAllowed = capabilities.allows(.haptics, in: settings)
        let haptics: UIAction
        if isPreview {
            haptics = toggle("Haptic feedback", \.haptics)
            haptics.subtitle = "In this app. In other apps, the keyboard needs Full Access to vibrate."
        } else {
            // Without Full Access iOS ignores a keyboard's haptics, so say so
            // instead of offering a switch that does nothing.
            haptics = UIAction(title: FullAccessFeature.haptics.title, attributes: hasFullAccess ? [] : .disabled,
                               state: hapticsAllowed ? .on : .off) { [weak self] _ in
                guard let self, self.hasFullAccess else { return }
                self.preferences.settings.enabledFullAccessFeatures.formSymmetricDifference([.haptics])
                self.applySettings()
            }
            haptics.subtitle = hasFullAccess
                ? "Uses Full Access. Off until you turn it on."
                : "Needs Full Access, which is off. Key click sounds work without it."
        }
        let resetAction = UIAction(title: "Reset keyboard preferences and snippets", attributes: .destructive) { [weak self] _ in
            guard let self, self.activeKeyPresses.isEmpty, self.keyPresses.isEmpty else { return }
            self.preferences.reset(); self.applySettings(); self.showStatus("Keyboard preferences and snippets reset")
        }
        if isPreview && preferences.sharesWithKeyboard {
            resetAction.subtitle = "Also resets TabForge in other apps the next time it opens."
        }
        let enabledToolbarKeys = settings.toolbarKeys
        let toolbarKeys = UIMenu(title: "Toolbar keys", children: ToolbarKey.allCases.map { key in
            let on = enabledToolbarKeys.contains(key)
            let full = !on && enabledToolbarKeys.count >= ToolbarKey.maximumCount
            let action = UIAction(title: key.title, attributes: full ? .disabled : [], state: on ? .on : .off) { [weak self] _ in
                guard let self else { return }
                var keys = self.preferences.settings.toolbarKeys
                if let index = keys.firstIndex(of: key) { keys.remove(at: index) } else { keys.append(key) }
                self.preferences.settings.toolbarKeys = keys; self.applySettings()
            }
            if full { action.subtitle = "Turn another key off first" }
            else if key == .dictate && !offersDictate { action.subtitle = "Shown when Full Access is on" }
            return action
        } + [UIAction(title: "Restore default toolbar", image: UIImage(systemName: "arrow.counterclockwise")) { [weak self] _ in
            self?.preferences.settings.toolbarKeys = ToolbarKey.defaults; self?.applySettings()
        }])
        let size = UIMenu(title: "Key size", children: KeySize.allCases.map { size in
            UIAction(title: size.rawValue, state: settings.keySize == size ? .on : .off) { [weak self] _ in
                self?.preferences.settings.keySize = size; self?.applySettings()
            }
        })
        let style = UIMenu(title: "Keyboard style · " + settings.style.rawValue, image: UIImage(systemName: "rectangle.3.group"), children: KeyboardStyle.allCases.map { style in
            let action = UIAction(title: style.rawValue, state: settings.style == style ? .on : .off) { [weak self] _ in
                self?.preferences.settings.style = style; self?.applySettings()
            }
            action.subtitle = style.detail
            return action
        })
        let pullGestures = toggle("Pull down on a letter for its shortcut", \.keyGestures)
        pullGestures.subtitle = settings.swipeTyping && settings.smartEditingEnabled
            ? "Paused while swipe typing is on, which uses the same movement."
            : "Change what each letter does in the TabForge app."
        let labs = UIMenu(title: "Labs", image: UIImage(systemName: "flask"), children: LabFeature.allCases.map { feature in
            let action = UIAction(title: feature.title, state: settings.labs.contains(feature) ? .on : .off) { [weak self] _ in
                self?.preferences.settings.labs.formSymmetricDifference([feature]); self?.applySettings()
            }
            action.subtitle = feature.detail
            return action
        })
        var extras: [UIMenuElement] = [labs]
        if !isPreview {
            // Each feature has a switch here. Dictation starts on with Full
            // Access; the others stay off until turned on.
            let features = FullAccessFeature.allCases.filter { $0 != .haptics }.map { feature in
                let action = UIAction(title: feature.title, attributes: hasFullAccess ? [] : .disabled,
                                      state: capabilities.allows(feature, in: settings) ? .on : .off) { [weak self] _ in
                    guard let self, self.hasFullAccess else { return }
                    let wanted = self.preferences.settings.wantsFullAccessFeature(feature)
                    self.preferences.settings.setWantsFullAccessFeature(feature, !wanted)
                    self.applySettings()
                }
                // A device too small to record in the keyboard says so beside
                // the switch, which otherwise looks on and does nothing.
                let tooSmall = feature == .dictation && hasFullAccess
                    && MemoryBudget.deviceIsTooSmall(for: .dictation, reading: MemoryProbe.reading())
                action.subtitle = !hasFullAccess ? "Needs Full Access, which is off."
                    : tooSmall ? CodingKeyboardView.dictationTooSmallDevice + " Dictate opens the TabForge app instead."
                    : feature.access
                return action
            }
            extras.append(UIMenu(title: "Full Access features · " + (hasFullAccess ? "on" : "off"), image: UIImage(systemName: "lock.open"), children: features + [
                UIAction(title: "What Full Access allows", image: UIImage(systemName: "info.circle")) { [weak self] _ in self?.onOpenLink?(.fullAccess) }
            ]))
        }
        var wordItems: [UIMenuElement] = [toggle("Built-in programming terms", \.starterVocabulary)]
        if !isPreview {
            let added = localWords?.count ?? 0
            wordItems.append(UIAction(title: "Edit your words in the TabForge app", image: UIImage(systemName: "arrow.up.forward.app")) { [weak self] _ in self?.onOpenLink?(.words) })
            wordItems.append(UIMenu(title: "Added in this keyboard: \(added)", children: [
                UIAction(title: "Forget the words added here", attributes: added == 0 ? .disabled : .destructive) { [weak self] _ in
                    guard let self else { return }
                    self.localWords = []; self.preferences.saveLocalWords([])
                    self.applyVocabulary(); self.updateMenus(); self.refreshContext()
                    self.showStatus("Words added in this keyboard were forgotten")
                }
            ]))
        }
        extras.append(UIMenu(title: "Your words", image: UIImage(systemName: "character.book.closed"), children: wordItems))
        extras.append(UIMenu(title: "Diagnostics", image: UIImage(systemName: "stethoscope"), children: [
            // Measured when the menu opens, so the figures are current.
            UIDeferredMenuElement.uncached { [weak self] completion in
                MainActor.assumeIsolated { completion(self?.diagnosticItems() ?? []) }
            }
        ]))
        var items: [UIMenuElement] = [
            style,
            UIMenu(title: "Language · " + settings.language.rawValue, image: UIImage(systemName: "chevron.left.forwardslash.chevron.right"), children: CodeLanguage.allCases.map { language in
                UIAction(title: language.rawValue, state: settings.language == language ? .on : .off) { [weak self] _ in
                    self?.preferences.settings.language = language; self?.applySettings()
                }
            }),
            UIMenu(title: "Input profile", image: UIImage(systemName: "terminal"), children: CompatibilityMode.allCases.map { mode in
                let action = UIAction(title: mode.rawValue, state: settings.compatibility == mode ? .on : .off) { [weak self] _ in
                    self?.preferences.settings.compatibility = mode; self?.applySettings()
                }
                action.subtitle = mode.detail
                return action
            }),
            UIMenu(title: "Indentation", image: UIImage(systemName: "increase.indent"), children: Indentation.allCases.map { indentation in
                UIAction(title: indentation.rawValue, state: settings.indentation == indentation ? .on : .off) { [weak self] _ in
                    self?.preferences.settings.indentation = indentation; self?.applySettings()
                }
            }),
            UIMenu(title: "Keyboard height", image: UIImage(systemName: "rectangle.compress.vertical"), children: KeyboardHeightMode.allCases.map { mode in
                UIAction(title: mode.rawValue, state: settings.heightMode == mode ? .on : .off) { [weak self] _ in
                    self?.preferences.settings.heightMode = mode; self?.applySettings()
                }
            }),
            UIMenu(title: "Keyboard theme", image: UIImage(systemName: "paintpalette"), children: KeyboardTheme.allCases.map { theme in
                UIAction(title: theme.rawValue, state: settings.theme == theme ? .on : .off) { [weak self] _ in
                    self?.preferences.settings.theme = theme; self?.applySettings()
                }
            }),
            UIMenu(title: "Appearance", children: KeyboardAppearance.allCases.map { appearance in
                UIAction(title: appearance.rawValue, attributes: settings.theme.usesDarkPalette ? .disabled : [], state: settings.appearance == appearance ? .on : .off) { [weak self] _ in
                    self?.preferences.settings.appearance = appearance; self?.applySettings()
                }
            }),
            UIMenu(title: "Editing preferences", image: UIImage(systemName: "text.cursor"), children: [
                toggle("Pair brackets & quotes", \.autoPair), toggle("Skip existing closing delimiter", \.skipClosingDelimiter),
                toggle("Automatic indentation", \.smartIndent), toggle("Code suggestions", \.suggestions), autocorrect, tapLearning,
                toggle("Auto-capitalization", \.autoCapitalize), toggle("“.” shortcut", \.periodShortcut),
                toggle("Swipe typing · beta", \.swipeTyping),
                toggle("Suggestion bar above the toolbar", \.suggestionBar),
                toggle("Use the previous word for suggestions", \.contextPrediction),
                toggle("Calculator in the suggestion bar", \.calculator)
            ]),
            UIMenu(title: "Layout & keys", image: UIImage(systemName: "keyboard"), children: [
                size, toggle("Show number row in full layouts", \.showNumberRow),
                toggle("Extra editing row on wide layouts", \.showNavigationRow),
                // Each style keeps its own choice; the menu shows the one in use.
                activeStyle == .everyday ? toggle("Show number hints in Everyday", \.showEverydayKeyHints)
                    : toggle("Show number hints", \.showKeyHints),
                toggle("Key press previews", \.keyPreviews), toolbarKeys
            ]),
            UIMenu(title: "Gestures & feedback", children: [
                toggle("Drag space to move cursor", \.cursorScrubbing), pullGestures, toggle("Hold Delete to repeat", \.repeatDelete), toggle("Key click sounds", \.keyClicks), haptics,
                UIMenu(title: "Haptic strength", children: HapticStrength.allCases.map { strength in
                    UIAction(title: strength.rawValue, attributes: hapticsAllowed ? [] : .disabled, state: settings.hapticStrength == strength ? .on : .off) { [weak self] _ in
                        self?.preferences.settings.hapticStrength = strength; self?.applySettings()
                    }
                })
            ]),
            UIMenu(title: "Terminal · ANSI", image: UIImage(systemName: "terminal"), children: [
                toggle("Return sends carriage return (CR)", \.terminalReturnIsCR),
                toggle("Delete sends DEL instead of BS", \.terminalDeleteIsDEL), toggle("Application cursor mode (SS3)", \.terminalApplicationCursor)
            ]),
        ]
        items += extras
        items += [
            UIMenu(title: "Reset settings & snippets", image: UIImage(systemName: "arrow.counterclockwise"), children: [
                resetAction
            ]),
            UIMenu(options: .displayInline, children: [
                UIAction(title: isPreview ? "About these settings" : "Where settings are stored", image: UIImage(systemName: "info.circle")) { [weak self] _ in
                    guard let self else { return }
                    self.showStatus(self.storageDescription)
                },
                UIAction(title: "Dismiss keyboard", image: UIImage(systemName: "keyboard.chevron.compact.down")) { [weak self] _ in self?.onDismiss?() }
            ])
        ]
        if !offersDictate {
            // Dictate is hidden without Full Access, so the end of the list
            // says why, and how to turn it on.
            let note = UIAction(title: "Dictate needs Full Access", image: UIImage(systemName: "mic.slash")) { [weak self] _ in
                self?.showStatus(CodingKeyboardView.dictateNeedsFullAccess, seconds: 6)
            }
            note.subtitle = "The Dictate key is hidden while Full Access is off. Tap for how to turn it on."
            items.append(UIMenu(options: .displayInline, children: [note]))
        }
        quickSettingsItems = items
        updateCombinedMenu()
    }

    private static let buildDescription: String = {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] as? String ?? "?") (\(info?["CFBundleVersion"] as? String ?? "?"))"
    }()

    /// What this keyboard measured about itself: numbers and fixed words
    /// only, never anything typed.
    func deviceCheckReport() -> DeviceCheckReport {
        DeviceCheckReport(fullAccess: hasFullAccess, sharedSettings: preferences.sharedSettingsState,
                          reading: MemoryProbe.diagnosticReading(), keyClicks: preferences.settings.keyClicks,
                          build: Self.buildDescription, system: UIDevice.current.systemVersion, log: probe)
    }

    private func diagnosticItems() -> [UIMenuElement] {
        let report = deviceCheckReport()
        func line(_ text: String) -> UIAction { UIAction(title: text, attributes: .disabled) { _ in } }
        var loaded: [String] = []
        if language.lexicon != nil { loaded.append("word list") }
        if language.pairs != nil { loaded.append("word pairs") }
        if language.emoji != nil { loaded.append("emoji names") }
        var items: [UIMenuElement] = report.lines.map(line)
        items.append(line("Loaded now: " + (loaded.isEmpty ? "nothing optional" : loaded.joined(separator: ", "))))
        if !language.optionalFeaturesAllowed { items.append(line("iOS warned about memory, so optional features are paused")) }
        if !isPreview {
            items.append(UIAction(title: "Send this report to the TabForge app", image: UIImage(systemName: "arrow.up.forward.app")) { [weak self] _ in
                self?.onOpenLink?(.checks(report))
            })
        }
        items.append(UIAction(title: "Type this report here", image: UIImage(systemName: "text.append")) { [weak self] _ in
            guard let self else { return }
            self.engine.invalidateAutocorrection(); self.invalidateSwipeContext()
            self.engine.document.insert(report.lines.joined(separator: "\n") + "\n")
            self.refreshContext()
        })
        return items
    }

    private func updateCombinedMenu() {
        let settings = preferences.settings
        let terminal = settings.compatibility == .terminal
        let navigation = NavigationKey.allMenuKeys.map { key, title in
            let terminalOnly = [.pageUp, .pageDown].contains(key)
            return UIAction(title: title, attributes: terminalOnly && settings.compatibility != .terminal ? .disabled : []) { [weak self] _ in self?.perform(.navigation(key)) }
        }
        let isSwipeAlternative = !swipeWords.isEmpty
        let expectedGeneration = swipeGeneration
        let expectedWord = lastSwipeWord
        let expectedAnchor = swipeReplacementAnchor
        let suggestions = UIMenu(title: isSwipeAlternative ? "Swipe alternatives" : "Code suggestions", children: displayedSuggestions.map { word in
            UIAction(title: word) { [weak self] _ in
                guard let self else { return }
                if isSwipeAlternative {
                    // A menu can outlive a host callback or another gesture.
                    // Never reinterpret an old swipe alternative as a completion.
                    guard self.swipeGeneration == expectedGeneration,
                          let expectedWord, self.lastSwipeWord == expectedWord,
                          expectedAnchor?.matches(self.engine.document) == true else { return }
                } else {
                    guard self.lastSwipeWord == nil else { return }
                }
                self.accept(word)
            }
        })
        let editing = UIMenu(title: "Editing actions", image: UIImage(systemName: "text.cursor"), children: [
            UIAction(title: capsLock ? "Turn Caps Lock off" : "Turn Caps Lock on", image: UIImage(systemName: "capslock")) { [weak self] _ in self?.toggleCapsLock() },
            UIAction(title: "Modifier key help", image: UIImage(systemName: "info.circle")) { [weak self] _ in
                self?.showStatus(terminal ? "Ctrl: control codes · ⌥: Meta · ⌘: client only" : "⌥ ←/→: word · ⌘ ←/→: line · Ctrl: ANSI mode")
            },
            UIMenu(options: .displayInline, children: [
                UIAction(title: "Delete line", image: UIImage(systemName: "text.badge.minus"), attributes: settings.compatibility == .editor ? .destructive : .disabled) { [weak self] _ in self?.performLineAction() },
                UIAction(title: "Clear toward line start · Ctrl-U", attributes: terminal ? [] : .disabled) { [weak self] _ in self?.engine.control("u"); self?.refreshContext() },
                UIAction(title: "Clear toward line end · Ctrl-K", attributes: terminal ? [] : .disabled) { [weak self] _ in self?.engine.control("k"); self?.refreshContext() }
            ]),
            UIMenu(title: "Cursor & terminal keys", children: navigation),
            UIMenu(title: "Control codes · ANSI only", children: ["c", "d", "z", "a", "e", "l", "r", "u", "w", "k"].map { letter in
                UIAction(title: "Ctrl-" + letter.uppercased(), attributes: settings.compatibility == .terminal ? [] : .disabled) { [weak self] _ in self?.engine.control(letter) }
            }),
            UIAction(title: "Reindent selection", image: UIImage(systemName: "text.alignleft"), attributes: settings.smartEditingEnabled ? [] : .disabled) { [weak self] _ in self?.formatSelection() },
            UIMenu(title: "Convert case", image: UIImage(systemName: "textformat"), children: CaseStyle.allCases.map { style in
                UIAction(title: style.title, attributes: settings.compatibility == .editor ? [] : .disabled) { [weak self] _ in
                    guard let self else { return }
                    if self.engine.convertCase(to: style) == nil { self.showStatus("Select a name, or put the cursor right after one") }
                    self.refreshContext()
                }
            })
        ])
        let management = UIMenu(title: "Manage snippets", children: [
            UIAction(title: "Add snippet", image: UIImage(systemName: "plus")) { [weak self] _ in self?.beginSnippetEditing(nil) }
        ] + settings.snippets.map { snippet in
            UIMenu(title: snippet.name, children: [
                UIAction(title: "Edit snippet", image: UIImage(systemName: "pencil")) { [weak self] _ in self?.beginSnippetEditing(snippet) },
                UIMenu(title: "Delete snippet", children: [UIAction(title: "Delete “" + snippet.name + "”", attributes: .destructive) { [weak self] _ in
                    self?.preferences.settings.snippets.removeAll { $0.id == snippet.id }; self?.applySettings()
                }])
            ])
        })
        let snippets = UIMenu(title: "Snippets", image: UIImage(systemName: "text.badge.plus"), children: [
            UIMenu(options: .displayInline, children: settings.snippets.map { snippet in
                UIAction(title: snippet.name) { [weak self] _ in self?.engine.insertSnippet(snippet.text); self?.refreshContext() }
            }), management
        ])
        // Reuse the settings actions while typing: only completion-dependent
        // tools need to refresh when the text context changes.
        gearButton.isEnabled = !isEditingSnippet
        // Switching keyboards comes first, beside the gear, so it is one tap
        // away even where the globe is hard to find.
        let nextKeyboard = UIAction(title: "Next keyboard", image: UIImage(systemName: "globe")) { [weak self] _ in self?.onNextKeyboard?() }
        var quick: [UIMenuElement] = [nextKeyboard]
        // Dictate has its own button in the toolbar or the bar. The menu
        // offers it only where neither shows one, and never without Full
        // Access, where the end of the list explains instead.
        if !isPreview && hasFullAccess && !dictateButtonShown {
            quick.append(UIAction(title: "Dictate", image: UIImage(systemName: "mic")) { [weak self] _ in self?.startDictation() })
        }
        let switching = UIMenu(options: .displayInline, children: quick)
        // Dictated text that is waiting can be placed from the menus too,
        // which is the only place a short keyboard can offer it.
        var waiting: [UIMenuElement] = []
        if pendingDictation != nil {
            waiting = [UIMenu(options: .displayInline, children: [
                UIAction(title: "Insert dictation", image: UIImage(systemName: "text.insert")) { [weak self] _ in self?.resolvePendingDictation(insert: true) },
                UIAction(title: "Discard dictation", image: UIImage(systemName: "trash"), attributes: .destructive) { [weak self] _ in self?.resolvePendingDictation(insert: false) }
            ])]
        }
        let title = isPreview ? "Playground preview" : "Keyboard settings"
        var shared: [UIMenuElement] = waiting
        shared += [editing, suggestions, snippets]
        shared += quickSettingsItems
        gearButton.menu = isEditingSnippet ? nil : UIMenu(title: title, children: [switching] + shared)
        suggestionBar.menuButton.menu = gearButton.menu
        suggestionBar.menuButton.isEnabled = !isEditingSnippet
        compactSettingsMenu = isEditingSnippet ? nil : UIMenu(title: title, children: shared)
        for key in rows.flatMap({ $0 }) where key.action == .settings { key.menu = compactSettingsMenu; key.isEnabled = !isEditingSnippet }
    }

    private func toggleCapsLock() {
        capsLock.toggle(); uppercase = capsLock; lastShiftTap = .distantPast
        rebuild(); updateCombinedMenu()
    }

    private func performLineAction() {
        if engine.settings.compatibility == .terminal {
            engine.control("u")
        } else if !engine.deleteLine() {
            showStatus(engine.document.selectedText == nil ? "Host limits line editing" : "Use Delete for selected text")
        }
        lastSwipeWord = nil; swipeWords = []
        refreshContext()
    }

    private func formatSelection() {
        engine.invalidateAutocorrection()
        guard let selected = engine.document.selectedText, !selected.isEmpty else { showStatus("Select code first"); return }
        do {
            let formatted = try CodeFormatter.format(selected, language: preferences.settings.language, indentation: preferences.settings.indentation)
            engine.document.insert(formatted)
            showStatus("Selection formatted")
        } catch { showStatus(preferences.settings.language == .json ? "Check JSON syntax" : "Use the indent keys here") }
    }
    func showStatus(_ message: String, seconds: Int = 3) {
        statusTask?.cancel()
        statusLabel.text = message; statusLabel.isHidden = false
        statusLabel.superview?.bringSubviewToFront(statusLabel)
        UIAccessibility.post(notification: .announcement, argument: message)
        statusTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.statusLabel.isHidden = true
        }
    }
    private static let tips = [
        "Tip: hold q–p for numbers, or hold a symbol for related operators",
        "Tip: =; switches the symbol row to operators",
        "Tip: drag the space bar to move the cursor",
        "Tip: the gear holds snippets, themes, toolbar keys and settings",
        "Tip: hold the globe to choose any keyboard, or use Next keyboard in the gear",
        "Tip: pull down on a letter for a shortcut, such as A for the start of the line",
        "Tip: hold the space bar still, then move, to steer the cursor in any direction"
    ]
    /// Shows each one-time tip once, on a later keyboard appearance each.
    func showNextTipIfNeeded() {
        guard !isPreview, !isEditingSnippet, window != nil else { return }
        var index = preferences.settings.tipsShown
        // The symbol-page tip only makes sense where that key is shown.
        if index == 1 && (layout != .compact || isCompactHeight) { index += 1 }
        guard Self.tips.indices.contains(index) else { return }
        preferences.settings.tipsShown = index + 1
        showStatus(Self.tips[index], seconds: 6)
    }
    /// Forwards a globe press to iOS, which switches on a tap and lists every
    /// keyboard on a hold, following the finger to the chosen one. A press
    /// that begins while a snippet is open, an accessibility activation without
    /// a touch, and previews instead switch through `perform(.globe)`.
    @objc private func globeEvent(_ sender: UIView, event: UIEvent?) {
        guard let event, let touch = event.touches(for: sender)?.first else { return }
        if touch.phase == .began { globePressHandledBySystem = onInputModeEvent != nil && !isEditingSnippet }
        guard globePressHandledBySystem else { return }
        onInputModeEvent?(sender, event)
        if touch.phase == .ended || touch.phase == .cancelled {
            // The key's own release handler runs in this same dispatch, in an
            // order UIKit does not promise, and must still see this press as iOS's.
            DispatchQueue.main.async { [weak self] in self?.globePressHandledBySystem = false }
        }
    }
    private func startDeleting() {
        guard preferences.settings.repeatDelete, modifiers.isEmpty else { return }
        deleteTask?.cancel()
        deleteTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            while !Task.isCancelled {
                if let self { self.engine.backspace(); self.refreshContext() }
                else { return }
                try? await Task.sleep(for: .milliseconds(75))
            }
        }
    }
    private func stopDeleting() { deleteTask?.cancel(); deleteTask = nil }
    /// Whether the return key currently shows the primary-action fill.
    private var returnKeyFilled: Bool?
    /// Like the system keyboard, fill the return key when the host names an
    /// action (Go, Search, Send…), except while a field that enables its return
    /// key automatically is still empty: Apple's key is grey there.
    private func updateReturnKeyFill() {
        guard let enter = rows.last?.first(where: { $0.action == .enter }) else { return }
        var fill: UIColor?
        if let primary = palette.primaryAction, let label = displayedReturnLabel, label != "Next" {
            let document = engine.document
            let empty = document.returnKeyRequiresText && document.selectedText == nil
                && (document.contextBeforeInput(maximumCharacters: 1) ?? "").isEmpty
                && (document.contextAfterInput(maximumCharacters: 1) ?? "").isEmpty
            fill = empty ? nil : primary
        }
        guard returnKeyFilled != (fill != nil) else { return }
        returnKeyFilled = fill != nil
        enter.baseColor = fill ?? palette.utility
        enter.highlightColor = fill?.withAlphaComponent(0.6) ?? palette.pressed
        if !enter.isHighlighted { enter.backgroundColor = enter.baseColor }
        let foreground = fill == nil ? palette.text : .white
        enter.legend.textColor = foreground; enter.tintColor = foreground
    }
    /// A keyboard-style input view (the extension's, or the playground's) sits
    /// on the system keyboard's own material; previews elsewhere do not.
    private var hostedBySystemKeyboard: Bool {
        (superview as? UIInputView)?.inputViewStyle == .keyboard
    }
    /// iOS drops a keyboard extension's touches on pixels it leaves fully
    /// clear, so a tap in the gap between keys would type nothing. Where the
    /// system material should show through, paint a fill too faint to see.
    static let touchableClear = UIColor(white: 1, alpha: 0.01)
    private func applyBackground() {
        let hosted = hostedBySystemKeyboard
        let surface = palette.surface(hostedBySystemKeyboard: hosted)
        backgroundColor = surface.resolvedColor(with: traitCollection).cgColor.alpha == 0 ? Self.touchableClear : surface
        isOpaque = !(palette.matchesSystem && hosted)
    }
    override func didMoveToSuperview() {
        super.didMoveToSuperview()
        applyBackground()
    }
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { releaseTransientResources() } else { prepareLanguageResources() }
    }
    /// The keyboard process may stay alive after dismissal. Keep only its small
    /// reusable key grid and saved preferences, not gesture or timer state.
    func releaseTransientResources() {
        if isEditingSnippet {
            for button in allToolbarButtons + rows.flatMap({ $0 }) {
                let id = ObjectIdentifier(button)
                if activeKeyPresses.contains(id) || keyPresses[id] != nil { cancelledSnippetReleases.add(button) }
            }
            closeSnippetDraft()
        }
        engine.invalidateAutocorrection()
        proseCorrector = nil; correctionDocument = nil
        supplementaryProtectedWords = []
        hasSupplementaryLexicon = false
        stopDeleting(); hidePreview(); hideAlternates()
        alternatesTask?.cancel(); alternatesTask = nil; alternatesKey = nil; alternatesTouch = nil
        statusTask?.cancel(); statusTask = nil
        statusLabel.isHidden = true
        invalidateSwipeContext()
        saveTouchAdaptation()
        touchAdaptation = TouchAdaptation(); touchAdaptationLoaded = false
        tapLearningWords = 0
        language.release()
        feedback = nil
        engine.forgetDeclinedCorrections(); engine.endSnippetSession()
        pull = nil; hidePullLabel(); cancelTrackpad()
        barEntries = []; suggestionBar.show([])
        spacePreview = nil; showSpacePreview()
        // Not resolved: the text is offered again while its request is current.
        pendingDictation = nil
        clearModifiers(); isScrubbing = false
        activeKeyPresses = []; keyPresses = [:]; committedPresses = []; shiftHeld = false; shiftUsed = false
        previewTask?.cancel(); previewTask = nil
        if needsKeyRebuild { needsKeyRebuild = false; rebuild() }
        updateLetterLegends()
        updateModifierButtons()
        displayedSuggestions = []; updateCombinedMenu()
    }
    override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        invalidateIntrinsicContentSize()
        onHeightChange?(desiredHeight)
        setNeedsLayout()
    }
    private func showPreview(for key: KeyButton) {
        guard preferences.settings.keyPreviews, case .text(let text) = key.action, text.count == 1 else { return }
        hidePreview()
        let preview = UILabel(frame: CGRect(x: max(2, min(bounds.width - 54, key.frame.midX - 26)), y: max(builtStyle == .everyday ? safeAreaInsets.top : 44, key.frame.minY - 42), width: 52, height: 52))
        let upper = keyPresses[ObjectIdentifier(key)]?.uppercase ?? (uppercase || shiftHeld)
        preview.text = upper ? text.uppercased() : text
        preview.textAlignment = .center
        preview.font = legendFont(ofSize: 30, weight: palette.matchesSystem ? .regular : .medium)
        preview.backgroundColor = palette.callout; preview.textColor = palette.accent
        preview.layer.cornerRadius = palette.matchesSystem ? 14 : 10; preview.layer.cornerCurve = .continuous
        preview.clipsToBounds = true
        preview.isUserInteractionEnabled = false
        preview.isAccessibilityElement = false
        preview.accessibilityElementsHidden = true
        addSubview(preview); previewLabel = preview
    }
    private func hidePreview() { previewLabel?.removeFromSuperview(); previewLabel = nil }

    @objc private func scrubCursor(_ gesture: UIPanGestureRecognizer) {
        guard !isEditingSnippet else { return }
        guard !UIAccessibility.isVoiceOverRunning, !UIAccessibility.isSwitchControlRunning,
            preferences.settings.cursorScrubbing, preferences.settings.compatibility != .terminal, modifiers.isEmpty else { return }
        if gesture.state == .began { cancelTrackpad(); invalidateSwipeContext(); scrubTranslation = 0; isScrubbing = true; hidePreview() }
        let x = gesture.translation(in: self).x
        let steps = Int((x - scrubTranslation) / 12)
        if steps != 0 {
            for _ in 0..<abs(steps) { engine.navigate(steps > 0 ? .right : .left) }
            scrubTranslation += CGFloat(steps) * 12
        }
        if gesture.state == .ended || gesture.state == .cancelled { isScrubbing = false; refreshContext() }
    }
    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard !isEditingSnippet, alternatesPopup == nil else { return false }
        guard !UIAccessibility.isVoiceOverRunning, !UIAccessibility.isSwitchControlRunning else { return false }
        if let key = gestureRecognizer.view as? KeyButton {
            // A space already typed by rollover is finished: it does not also move the cursor.
            if committedPresses.contains(ObjectIdentifier(key)) { return false }
            // Once the hold has become the trackpad, the key keeps the touch.
            return !trackpadActive && preferences.settings.cursorScrubbing && preferences.settings.compatibility != .terminal && modifiers.isEmpty
        }
        // A letter already typed by rollover cannot also start a swipe.
        guard committedPresses.isEmpty else { return false }
        guard preferences.settings.swipeTyping, preferences.settings.smartEditingEnabled, !numbers, !functionLayer, modifiers.isEmpty else { return false }
        guard letterKey(at: gestureRecognizer.location(in: self)) != nil else { return false }
        // A letter pressed with a modifier is a shortcut, not the start of a swipe.
        if let origin = swipeOrigin, !origin.press.modifiers.isEmpty { return false }
        return true
    }
    private func touchArea(_ key: KeyButton) -> CGRect {
        key.touchFrame.isEmpty ? key.frame : key.frame.union(key.touchFrame)
    }
    private func isLetterKey(_ key: KeyButton) -> Bool {
        if case .text(let value) = key.action { return value.count == 1 && value.first?.isLetter == true }
        return false
    }
    private func letterKey(at point: CGPoint) -> KeyButton? {
        rows.flatMap { $0 }.first { !$0.isHidden && isLetterKey($0) && $0.frame.contains(point) }
    }
    private func swipeStartPoint(_ gesture: UIPanGestureRecognizer) -> CGPoint {
        let point = gesture.location(in: self), translation = gesture.translation(in: self)
        return CGPoint(x: point.x - translation.x, y: point.y - translation.y)
    }
    /// Host-owned cursor/field changes must not carry a gesture or replacement into another input.
    func invalidateSwipeContext() {
        swipeGeneration &+= 1
        swipeTrace = []; swipePath = UIBezierPath(); swipeLayer.path = nil
        swipeAnchor = nil; swipeBounds = nil; swipeCenters = nil; swipeReplacementAnchor = nil
        swipeWords = []; lastSwipeWord = nil
        swipeStart = nil; swipeLeftStartKey = false
    }

    private func swipeKeyCenters() -> [Character: SwipePoint] {
        guard bounds.width > 0 else { return [:] }
        var centers: [Character: SwipePoint] = [:]
        for key in rows.flatMap({ $0 }) where !key.isHidden {
            if case .text(let text) = key.action, text.count == 1,
               let letter = text.lowercased().first, letter.isLetter {
                centers[letter] = SwipePoint(x: Double(key.frame.midX / bounds.width), y: Double(key.frame.midY / bounds.width))
            }
        }
        return centers
    }

    @objc private func handleSwipe(_ gesture: UIPanGestureRecognizer) {
        guard !isEditingSnippet, preferences.settings.swipeTyping, preferences.settings.smartEditingEnabled,
              !numbers, modifiers.isEmpty, !functionLayer, bounds.width > 0, gesture.numberOfTouches <= 1 else { invalidateSwipeContext(); return }
        // When the press that starts a swipe uses a one-shot Shift, UIKit's cancel of
        // that press rebuilds the keys, possibly just before this call. Lay them out
        // now so key centers are never read from keys that have no frames yet.
        layoutIfNeeded()
        let point = gesture.location(in: self)
        let normalized = SwipePoint(x: Double(point.x / bounds.width), y: Double(point.y / bounds.width))
        switch gesture.state {
        case .began:
            invalidateSwipeContext()
            guard engine.document.selectedText == nil else { return }
            swipeAnchor = SwipeAnchor(engine.document)
            swipeBounds = bounds
            swipeCenters = swipeKeyCenters()
            hidePreview()
            let startPoint = swipeStartPoint(gesture)
            // The letter that received this finger's touch-down, or the one under
            // the start point when there was none (an assistive or test gesture).
            if let origin = swipeOrigin {
                swipeStart = origin
            } else if let key = letterKey(at: startPoint) {
                swipeStart = SwipeOrigin(action: key.action, press: KeyPress(modifiers: modifiers, uppercase: uppercase || shiftHeld),
                                         touch: SwipePoint(x: Double(startPoint.x / bounds.width), y: Double(startPoint.y / bounds.width)),
                                         area: touchArea(key))
            }
            swipeOrigin = nil
            swipeLeftStartKey = swipeStart?.area.contains(point) != true
            swipeTrace = [SwipePoint(x: Double(startPoint.x / bounds.width), y: Double(startPoint.y / bounds.width)), normalized]
            swipePath = UIBezierPath()
            swipePath.move(to: startPoint)
            swipePath.addLine(to: point)
            swipeLayer.path = swipePath.cgPath
        case .changed:
            guard swipeBounds == bounds, swipeCenters == swipeKeyCenters(),
                  swipeAnchor?.matches(engine.document) == true else { invalidateSwipeContext(); return }
            // Long or stalled gestures must not grow an unbounded path/array.
            if swipeTrace.count >= 256 {
                swipeTrace = stride(from: 0, to: swipeTrace.count, by: 2).map { swipeTrace[$0] }
                swipePath = UIBezierPath()
                for (index, sample) in swipeTrace.enumerated() {
                    let location = CGPoint(x: sample.x * bounds.width, y: sample.y * bounds.width)
                    if index == 0 { swipePath.move(to: location) } else { swipePath.addLine(to: location) }
                }
            }
            swipeTrace.append(normalized)
            swipePath.addLine(to: point)
            swipeLayer.path = swipePath.cgPath
            if swipeStart?.area.contains(point) != true { swipeLeftStartKey = true }
        case .ended:
            guard swipeBounds == bounds, let centers = swipeCenters, centers == swipeKeyCenters(),
                  swipeAnchor?.matches(engine.document) == true else { invalidateSwipeContext(); return }
            let start = swipeStart
            // A tap whose finger slid a little but never left its key is still
            // that key's tap, with the Shift and modifiers it had at finger-down.
            if let start, !swipeLeftStartKey, start.area.contains(point) {
                invalidateSwipeContext()
                perform(start.action, capturedModifiers: start.press.modifiers, capturedUppercase: start.press.uppercase, touch: start.touch)
                return
            }
            engine.invalidateAutocorrection()
            swipeTrace.append(normalized)
            guard let decoder = language.swipeDecoder() else {
                showStatus("Swipe is paused to save memory")
                invalidateSwipeContext(); return
            }
            let context = engine.swipeContext()
            let candidates = decoder.candidates(trace: swipeTrace, centers: centers, document: engine.documentVocabulary(),
                                                previous: context?.previous, pairs: context?.pairs)
            if let word = candidates.first {
                let prefix = engine.document.contextBeforeInput(maximumCharacters: 1)?.last
                if prefix?.isLetter == true || prefix?.isNumber == true { engine.document.insert(" ") }
                // The Shift that was on when the finger went down applies, even
                // though the press that started the swipe has already used it.
                let capitals = start?.press.uppercase ?? uppercase
                let output = capsLock ? word.uppercased() : capitals ? word.prefix(1).uppercased() + word.dropFirst() : word
                engine.document.insert(output); lastSwipeWord = output
                swipeWords = candidates
                swipeReplacementAnchor = SwipeAnchor(engine.document)
                if uppercase && !capsLock { uppercase = false; rebuild() }
            } else { showStatus("No swipe match") }
            swipeLayer.path = nil; swipeTrace = []; swipePath = UIBezierPath()
            swipeAnchor = nil; swipeBounds = nil; swipeCenters = nil
            refreshContext()
        case .cancelled, .failed: invalidateSwipeContext()
        default: break
        }
    }
}

private extension NavigationKey {
    static let allMenuKeys: [(NavigationKey, String)] = [(.left, "← Left"), (.right, "→ Right"), (.home, "Home"), (.end, "End"), (.up, "↑ Up"), (.down, "↓ Down"), (.pageUp, "Page Up · ANSI"), (.pageDown, "Page Down · ANSI"), (.escape, "Escape")]
}
