import Foundation

public enum CodeLanguage: String, Codable, CaseIterable, Sendable {
    case swift = "Swift", python = "Python", javascript = "JavaScript"
    case typescript = "TypeScript", shell = "Shell", json = "JSON"

    public var fileExtension: String {
        switch self {
        case .swift: "swift"
        case .python: "py"
        case .javascript: "js"
        case .typescript: "ts"
        case .shell: "sh"
        case .json: "json"
        }
    }

    public var keywords: [String] { Self.keywordLists[self] ?? [] }

    private static let keywordLists = Dictionary(uniqueKeysWithValues: allCases.map { ($0, $0.makeKeywords()) })
    private func makeKeywords() -> [String] {
        switch self {
        case .swift: "let var func return import struct class enum protocol extension guard if else switch case for while async await throws try catch print public private static self nil true false some View String Int Double Bool Task actor override init deinit weak final where in is as break continue do defer set get typealias associatedtype mutating nonisolated".components(separatedBy: " ")
        case .python: "def class return import from as if elif else for while in is not and or try except finally with yield lambda async await print range self None True False pass break continue raise global nonlocal assert del enumerate len list dict str int float open super property".components(separatedBy: " ")
        case .javascript, .typescript: "const let var function return import export default class extends new this if else for while async await try catch throw finally console log typeof instanceof null undefined true false interface type enum implements public private readonly string number boolean Promise void never any unknown switch case break continue yield of in map filter reduce".components(separatedBy: " ")
        case .shell: "echo printf export source cd ls pwd mkdir touch cat grep find sed awk git ssh curl chmod chown sudo if then else elif fi for do done while case esac in function return exit read set unset alias local test true false pushd popd python swift node npm docker kubectl".components(separatedBy: " ")
        case .json: ["true", "false", "null"]
        }
    }

    public var sample: String {
        switch self {
        case .swift: "// A little less reaching. A lot more coding.\nimport Foundation\n\nfunc greet(_ name: String) {\n    let message = \"Hello, \\(name)!\"\n    print(message)\n}\n\ngreet(\"world\")\n"
        case .python: "# Small screen. Real code.\ndef greet(name):\n    message = f\"Hello, {name}!\"\n    print(message)\n\ngreet(\"world\")\n"
        case .javascript, .typescript: "// Your next idea starts here.\nasync function greet(name) {\n    const message = `Hello, ${name}!`;\n    console.log(message);\n}\n\ngreet(\"world\");\n"
        case .shell: "#!/bin/sh\n\nname=\"world\"\nprintf 'Hello, %s!\\n' \"$name\"\n\n# Try your next command below.\n"
        case .json: "{\n    \"name\": \"Script Keyboard\",\n    \"madeFor\": [\"code\", \"terminals\", \"you\"],\n    \"onDevice\": true\n}\n"
        }
    }
}

public enum Indentation: String, Codable, CaseIterable, Sendable {
    case twoSpaces = "2 spaces", fourSpaces = "4 spaces", tabs = "Tab character"
    public var unit: String { self == .tabs ? "\t" : String(repeating: " ", count: width) }
    public var width: Int { self == .twoSpaces ? 2 : 4 }
    public var shortLabel: String { self == .tabs ? "Tab" : "\(width) sp" }
}

public enum CompatibilityMode: String, Codable, CaseIterable, Sendable {
    case editor = "Code editor", terminal = "Terminal · ANSI", remoteDesktop = "Remote desktop"
    public var detail: String {
        switch self {
        case .editor: "Smart pairs, indentation, and local cursor movement for text fields and editors."
        case .terminal: "Literal Tab, CR return, ANSI arrows, Escape, and ASCII Control codes. Enable only in terminals that accept control text."
        case .remoteDesktop: "Literal characters and tabs with smart edits disabled. Shortcuts and navigation depend on your remote client’s text input support."
        }
    }
    public var shortLabel: String {
        switch self { case .editor: "Code"; case .terminal: "ANSI"; case .remoteDesktop: "Remote" }
    }
}

public enum KeyboardAppearance: String, Codable, CaseIterable, Sendable {
    case system = "System", light = "Light", dark = "Dark"
}

public enum KeyboardTheme: String, Codable, CaseIterable, Sendable {
    case standard = "iOS Standard", darcula = "Darcula", dracula = "Dracula", nord = "Nord"
    public var usesDarkPalette: Bool { self != .standard }
}

public enum KeySize: String, Codable, CaseIterable, Sendable {
    case compact = "Compact", balanced = "Balanced", comfortable = "Comfortable"
    public var height: Double {
        switch self { case .compact: 44; case .balanced: 48; case .comfortable: 54 }
    }
}

public enum HapticStrength: String, Codable, CaseIterable, Sendable {
    case light = "Light", medium = "Medium", strong = "Strong"
}

/// Keys the full-layout toolbar can show, in their fixed left-to-right order.
/// The tools and settings gear always follows them.
public enum ToolbarKey: String, CaseIterable, Sendable {
    case escape, tab, control, option, command, deleteLine, pipe, tilde, backtick, backslash, dollar, left, down, up, right
    /// A globe that switches keyboards, for hosts where iOS's own is hard to find.
    case nextKeyboard
    /// Dictates. Offered only with Full Access: it records in the keyboard,
    /// or opens TabForge and inserts the text on return when recording there
    /// cannot start.
    case dictate
    /// Pastes the clipboard. iOS allows this in a keyboard only with Full Access.
    case paste
    /// Dictate closes the row, beside the gear, so speaking is one tap away
    /// and not a menu away. This fills the toolbar: another key can be added
    /// only in place of one of these.
    public static let defaults: [Self] = [.escape, .control, .option, .command, .deleteLine, .left, .down, .up, .right, .dictate]
    /// Keeps each toolbar target usable on the narrowest supported phone.
    public static let maximumCount = 10
    /// The narrowest a toolbar key may be for the default row to keep its
    /// Dictate key. Below this the default row leaves Dictate to the gear
    /// menu; a row the person chose is shown as chosen.
    public static let minimumDefaultKeyWidth = 30.0
    /// The keys a toolbar `width` points wide shows for `chosen`, which is
    /// drawn with the gear after it. Where Dictate is not offered (a keyboard
    /// without Full Access), no row shows its key, chosen or default.
    public static func shown(_ chosen: [Self], width: Double, offersDictate: Bool) -> [Self] {
        let keys = Array(chosen.prefix(maximumCount))
        guard offersDictate else { return keys.filter { $0 != .dictate } }
        guard keys == defaults, width / Double(keys.count + 1) < minimumDefaultKeyWidth else { return keys }
        return keys.filter { $0 != .dictate }
    }
    public var title: String {
        switch self {
        case .escape: "Esc"
        case .tab: "Tab"
        case .control: "Ctrl"
        case .option: "Option ⌥"
        case .command: "Command ⌘"
        case .deleteLine: "Delete-line key"
        case .pipe: "Pipe |"
        case .tilde: "Tilde ~"
        case .backtick: "Backtick `"
        case .backslash: "Backslash \\"
        case .dollar: "Dollar $"
        case .left: "Left arrow"
        case .down: "Down arrow"
        case .up: "Up arrow"
        case .right: "Right arrow"
        case .nextKeyboard: "Globe · next keyboard"
        case .dictate: "Dictate"
        case .paste: "Paste · needs Full Access"
        }
    }
    /// The literal text for character keys.
    public var text: String? {
        switch self {
        case .pipe: "|"
        case .tilde: "~"
        case .backtick: "`"
        case .backslash: "\\"
        case .dollar: "$"
        default: nil
        }
    }
}

/// Which rows the keyboard shows. Code keeps the developer toolbar and symbol
/// row; Everyday follows Apple's rows, with suggestions in a bar on top.
public enum KeyboardStyle: String, Codable, CaseIterable, Sendable {
    case code = "Code", everyday = "Everyday"
    public var detail: String {
        switch self {
        case .code: "Toolbar, symbol row and letters. Built for editors and terminals."
        case .everyday: "Suggestions, letters and a familiar bottom row. Built for messages and notes."
        }
    }
}

/// Experimental features, all off until turned on. They may change or go away.
public enum LabFeature: String, CaseIterable, Sendable {
    case emojiShortcodes, predictiveTargets, autoStyle

    public var title: String {
        switch self {
        case .emojiShortcodes: "Emoji shortcodes"
        case .predictiveTargets: "Predictive touch targets"
        case .autoStyle: "Match the keyboard to the field"
        }
    }

    public var detail: String {
        switch self {
        case .emojiShortcodes: "Type a colon and a name, such as :rocket, and pick the emoji from the suggestion bar."
        case .predictiveTargets: "Letters that are likely to come next get a slightly larger touch area. Keys never move or change size on screen."
        case .autoStyle: "Use the Everyday style in message and note fields that ask for sentence capitals, and the Code style elsewhere."
        }
    }
}

/// A spoken or typed form and the text to write instead, used after dictation.
public struct WordReplacement: Codable, Equatable, Sendable {
    public var heard: String
    public var write: String
    public init(heard: String, write: String) { self.heard = heard; self.write = write }
}

public enum KeyboardHeightMode: String, Codable, CaseIterable, Sendable {
    case automatic = "Automatic", compact = "Compact", full = "Full"
}

public enum KeyboardHeightPolicy {
    /// `availableHeight` must describe the host's usable area, never the keyboard's
    /// own height. A dedicated tabletop panel has room for the full keyboard.
    public static func resolve(
        mode: KeyboardHeightMode,
        availableHeight: Double?,
        compactVertical: Bool,
        tabletop: Bool
    ) -> Bool {
        guard !tabletop else { return false }
        switch mode {
        case .full: return false
        case .compact: return true
        case .automatic:
            if compactVertical { return true }
            guard let availableHeight, availableHeight.isFinite, availableHeight > 0 else { return false }
            return availableHeight <= 500
        }
    }
}

public enum KeyboardLayout: String, CaseIterable, Sendable {
    case compact = "Compact", widePhone = "Wide phone", expanded = "Expanded", studio = "Studio", tabletop = "Tabletop"
    public static func resolve(width: Double) -> Self {
        // Capacity, rather than device names: also adapts to floating and split keyboards.
        width >= 768 ? .studio : width >= 650 ? .expanded : width >= 460 ? .widePhone : .compact
    }
    public var hasFullSymbolRow: Bool { self == .expanded || self == .studio || self == .tabletop }
}

public struct KeyboardSettings: Codable, Equatable, Sendable {
    public var language: CodeLanguage = .swift
    public var indentation: Indentation = .fourSpaces
    public var compatibility: CompatibilityMode = .editor
    public var appearance: KeyboardAppearance = .system
    // Optional storage lets existing preference records decode without losing
    // their settings when the theme field is absent.
    private var selectedTheme: KeyboardTheme?
    public var theme: KeyboardTheme {
        get { selectedTheme ?? .standard }
        set { selectedTheme = newValue == .standard ? nil : newValue }
    }
    public var keySize: KeySize = .balanced
    private var selectedHeightMode: KeyboardHeightMode?
    public var heightMode: KeyboardHeightMode {
        get { selectedHeightMode ?? .automatic }
        set { selectedHeightMode = newValue == .automatic ? nil : newValue }
    }
    public var autoPair = true
    public var skipClosingDelimiter = true
    public var smartIndent = true
    public var suggestions = true
    private var proseAutocorrection: Bool?
    /// Off by default for source code; the host must also permit correction.
    public var autocorrectProse: Bool {
        get { proseAutocorrection ?? false }
        set { proseAutocorrection = newValue ? true : nil }
    }
    private var tapLearning: Bool?
    /// Off by default. When on, the keyboard keeps average tap offsets per key
    /// on this device to sharpen autocorrect; turning it off erases them.
    public var learnTapPositions: Bool {
        get { tapLearning ?? false }
        set { tapLearning = newValue ? true : nil }
    }
    public var swipeTyping = false
    public var cursorScrubbing = true
    public var haptics = true
    private var selectedHapticStrength: HapticStrength?
    public var hapticStrength: HapticStrength {
        get { selectedHapticStrength ?? .light }
        set { selectedHapticStrength = newValue == .light ? nil : newValue }
    }
    private var keyClickSounds: Bool?
    /// Plays the system keyboard click, which also follows the user's
    /// Sounds › Keyboard Clicks setting and needs no Full Access.
    public var keyClicks: Bool {
        get { keyClickSounds ?? true }
        set { keyClickSounds = newValue ? nil : false }
    }
    public var keyPreviews = true
    private var sentenceCapitalization: Bool?
    /// Applies only in prose fields whose host asks for sentence capitals.
    public var autoCapitalize: Bool {
        get { sentenceCapitalization ?? true }
        set { sentenceCapitalization = newValue ? nil : false }
    }
    private var doubleSpacePeriod: Bool?
    public var periodShortcut: Bool {
        get { doubleSpacePeriod ?? true }
        set { doubleSpacePeriod = newValue ? nil : false }
    }
    // Raw values keep a record readable if a later version adds a key.
    private var selectedToolbarKeys: [String]?
    public var toolbarKeys: [ToolbarKey] {
        get { selectedToolbarKeys.map { $0.compactMap(ToolbarKey.init(rawValue:)) } ?? ToolbarKey.defaults }
        set {
            let ordered = ToolbarKey.allCases.filter(newValue.contains)
            selectedToolbarKeys = ordered == ToolbarKey.defaults ? nil : ordered.map(\.rawValue)
        }
    }
    private var shownTips: Int?
    /// How many one-time keyboard tips have been shown.
    public var tipsShown: Int {
        get { shownTips ?? 0 }
        set { shownTips = newValue == 0 ? nil : newValue }
    }
    public var showNumberRow = false
    private var extraEditingRow: Bool?
    public var showNavigationRow: Bool {
        get { extraEditingRow ?? false }
        set { extraEditingRow = newValue ? true : nil }
    }
    public var showKeyHints = true
    private var everydayHints: Bool?
    /// Number hints on the top letter row in the Everyday style. Off by
    /// default, so the row reads like the system keyboard's; holding a key
    /// still offers its number.
    public var showEverydayKeyHints: Bool {
        get { everydayHints ?? false }
        set { everydayHints = newValue ? true : nil }
    }
    /// Whether the rows built for `style` carry number hints.
    public func showsKeyHints(in style: KeyboardStyle) -> Bool {
        style == .everyday ? showEverydayKeyHints : showKeyHints
    }
    public var repeatDelete = true
    public var terminalReturnIsCR = true
    public var terminalDeleteIsDEL = true
    public var terminalApplicationCursor = false
    public var snippets: [CodeSnippet] = CodeSnippet.defaults
    private var fullAccessOptIns: [String]?
    private var fullAccessOptOuts: [String]?
    /// Features the person turned on that need Full Access. Empty by default,
    /// so granting Full Access turns none of these on by itself. Only the
    /// keyboard changes this, because only it can tell whether access is granted.
    /// Features that start on (`FullAccessFeature.startsOn`) are never listed.
    public var enabledFullAccessFeatures: Set<FullAccessFeature> {
        get { Set((fullAccessOptIns ?? []).compactMap(FullAccessFeature.init(rawValue:)).filter { !$0.startsOn }) }
        set {
            let names = FullAccessFeature.allCases.filter { !$0.startsOn && newValue.contains($0) }.map(\.rawValue)
            fullAccessOptIns = names.isEmpty ? nil : names
        }
    }
    /// Features that start on with Full Access and that the person turned off.
    /// Local to the keyboard, like the opt-ins.
    public var disabledFullAccessFeatures: Set<FullAccessFeature> {
        get { Set((fullAccessOptOuts ?? []).compactMap(FullAccessFeature.init(rawValue:)).filter(\.startsOn)) }
        set {
            let names = FullAccessFeature.allCases.filter { $0.startsOn && newValue.contains($0) }.map(\.rawValue)
            fullAccessOptOuts = names.isEmpty ? nil : names
        }
    }
    /// Whether the person wants the feature, before asking whether Full Access
    /// is granted. `KeyboardCapabilities.allows` asks both.
    public func wantsFullAccessFeature(_ feature: FullAccessFeature) -> Bool {
        feature.startsOn ? !disabledFullAccessFeatures.contains(feature) : enabledFullAccessFeatures.contains(feature)
    }
    public mutating func setWantsFullAccessFeature(_ feature: FullAccessFeature, _ wanted: Bool) {
        if feature.startsOn {
            if wanted { disabledFullAccessFeatures.remove(feature) } else { disabledFullAccessFeatures.insert(feature) }
        } else {
            if wanted { enabledFullAccessFeatures.insert(feature) } else { enabledFullAccessFeatures.remove(feature) }
        }
    }
    private var selectedStyle: KeyboardStyle?
    public var style: KeyboardStyle {
        get { selectedStyle ?? .code }
        set { selectedStyle = newValue == .code ? nil : newValue }
    }
    private var barVisible: Bool?
    /// Shows the suggestion bar above the Code style's toolbar. The Everyday
    /// style always shows it.
    public var suggestionBar: Bool {
        get { barVisible ?? false }
        set { barVisible = newValue ? true : nil }
    }
    private var wordPairs: Bool?
    /// Uses the word before the cursor to rank corrections and offer next
    /// words. Skipped automatically when memory is short.
    public var contextPrediction: Bool {
        get { wordPairs ?? true }
        set { wordPairs = newValue ? nil : false }
    }
    private var vocabularyTerms: [String]?
    /// Words the person added. They are never corrected, and their capitals
    /// are restored when typed in lowercase.
    public var vocabulary: [String] {
        get { vocabularyTerms ?? [] }
        set {
            let cleaned = UserVocabulary(newValue).terms
            vocabularyTerms = cleaned.isEmpty ? nil : cleaned
        }
    }
    private var starterTerms: Bool?
    /// Includes TabForge's built-in list of programming terms.
    public var starterVocabulary: Bool {
        get { starterTerms ?? true }
        set { starterTerms = newValue ? nil : false }
    }
    private var replacementPairs: [WordReplacement]?
    /// Applied to dictated text in the companion app.
    public var replacements: [WordReplacement] {
        get { replacementPairs ?? [] }
        set { replacementPairs = newValue.isEmpty ? nil : Array(newValue.prefix(WordsFile.maximumReplacements)) }
    }
    private var pullGestures: Bool?
    /// Pulling down on a letter key runs its shortcut.
    public var keyGestures: Bool {
        get { pullGestures ?? true }
        set { pullGestures = newValue ? nil : false }
    }
    private var gestureMap: [String: String]?
    /// Letters whose pull-down action differs from the default, as
    /// `GestureAction` raw strings keyed by lowercase letter.
    public var gestureOverrides: [String: String] {
        get { gestureMap ?? [:] }
        set {
            let valid = newValue.filter { KeyGestureMap.letters.contains($0.key) && GestureAction(rawValue: $0.value) != nil }
            gestureMap = valid.isEmpty ? nil : valid
        }
    }
    private var barCalculator: Bool?
    /// Offers the result of arithmetic typed before the cursor in the bar.
    public var calculator: Bool {
        get { barCalculator ?? true }
        set { barCalculator = newValue ? nil : false }
    }
    private var labFeatures: [String]?
    public var labs: Set<LabFeature> {
        get { Set((labFeatures ?? []).compactMap(LabFeature.init(rawValue:))) }
        set {
            let names = LabFeature.allCases.filter(newValue.contains).map(\.rawValue)
            labFeatures = names.isEmpty ? nil : names
        }
    }
    public init() {}
    public var smartEditingEnabled: Bool { compatibility == .editor }
    /// Whether the suggestion bar is part of the layout.
    public var showsSuggestionBar: Bool { style == .everyday || suggestionBar }

    /// Records saved before settings were shared gave the built-in snippets a
    /// new random ID on every launch. Matching them by name and text lets the
    /// app and the keyboard refer to the same snippet. Other snippets keep their IDs.
    public mutating func useStableDefaultSnippetIDs() {
        var used = Set(snippets.map(\.id))
        for index in snippets.indices {
            guard let match = CodeSnippet.defaults.first(where: { $0.name == snippets[index].name && $0.text == snippets[index].text }),
                  snippets[index].id != match.id, !used.contains(match.id) else { continue }
            used.insert(match.id)
            snippets[index].id = match.id
        }
    }
}

public struct CodeSnippet: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var text: String
    public init(id: UUID = UUID(), name: String, text: String) {
        self.id = id; self.name = name; self.text = text
    }
    /// Fixed IDs let the companion app and the keyboard recognize the same
    /// built-in snippet when they merge changes.
    public static let defaults = [
        CodeSnippet(id: UUID(uuidString: "54414246-0000-4000-8000-000000000001")!, name: "Arrow", text: " => "),
        CodeSnippet(id: UUID(uuidString: "54414246-0000-4000-8000-000000000002")!, name: "Not equal", text: " != "),
        CodeSnippet(id: UUID(uuidString: "54414246-0000-4000-8000-000000000003")!, name: "Comment", text: "// "),
        CodeSnippet(id: UUID(uuidString: "54414246-0000-4000-8000-000000000004")!, name: "Pipe", text: " | "),
        CodeSnippet(id: UUID(uuidString: "54414246-0000-4000-8000-000000000005")!, name: "Home path", text: "~/")
    ]
}
