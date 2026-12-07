import Foundation

/// Editing actions a key gesture can run. In a terminal each maps to the
/// control code shells and editors use for the same job.
public enum EditingCommand: String, CaseIterable, Sendable {
    case lineStart, lineEnd, deleteLine, deleteWord, deleteToLineEnd, deleteToLineStart
    case cycleCase, indent, outdent, tab, paste, dictate

    public var title: String {
        switch self {
        case .lineStart: "Line start"
        case .lineEnd: "Line end"
        case .deleteLine: "Delete line"
        case .deleteWord: "Delete word"
        case .deleteToLineEnd: "Delete to line end"
        case .deleteToLineStart: "Delete to line start"
        case .cycleCase: "Change case"
        case .indent: "Indent"
        case .outdent: "Outdent"
        case .tab: "Tab"
        case .paste: "Paste"
        case .dictate: "Dictate"
        }
    }

    /// Commands the keyboard view carries out itself.
    public var needsKeyboard: Bool { self == .paste || self == .dictate }
}

/// What pulling down on a letter key does.
public enum GestureAction: Equatable, Sendable, RawRepresentable {
    case off
    /// Control plus the key's own letter. Sent only in Terminal mode, where
    /// control codes have a defined text form.
    case control
    case command(EditingCommand)
    /// Inserts fixed text.
    case text(String)

    public static let maximumText = 32

    public init?(rawValue: String) {
        if rawValue == "off" { self = .off; return }
        if rawValue == "control" { self = .control; return }
        if rawValue.hasPrefix("command:"), let command = EditingCommand(rawValue: String(rawValue.dropFirst(8))) {
            self = .command(command); return
        }
        if rawValue.hasPrefix("text:") {
            let text = String(rawValue.dropFirst(5))
            guard !text.isEmpty, text.count <= Self.maximumText else { return nil }
            self = .text(text); return
        }
        return nil
    }

    public var rawValue: String {
        switch self {
        case .off: "off"
        case .control: "control"
        case .command(let command): "command:" + command.rawValue
        case .text(let text): "text:" + text
        }
    }
}

public enum KeyGestureMap {
    public static let letters: Set<String> = Set("abcdefghijklmnopqrstuvwxyz".map(String.init))

    private static let editorDefaults: [String: EditingCommand] = [
        "a": .lineStart, "e": .lineEnd, "d": .deleteLine, "w": .deleteWord, "k": .deleteToLineEnd,
        "u": .deleteToLineStart, "c": .cycleCase, "i": .indent, "o": .outdent, "t": .tab, "v": .paste, "m": .dictate
    ]

    /// Defaults the Everyday style leaves out. A thumb that slides down a key
    /// while writing a message must never erase a word or a line. A letter the
    /// person assigned one of these to still runs it.
    public static let everydayExclusions: Set<EditingCommand> = [.deleteLine, .deleteWord, .deleteToLineEnd, .deleteToLineStart]

    /// Terminal: Control plus the letter, as on a hardware keyboard. Code
    /// editor: the familiar readline letters, run as local edits, without the
    /// deleting ones in the Everyday style. Remote desktop: nothing, since
    /// neither form reaches the remote machine reliably.
    public static func defaultAction(for letter: String, compatibility: CompatibilityMode,
                                     style: KeyboardStyle = .code) -> GestureAction {
        let letter = letter.lowercased()
        guard letters.contains(letter) else { return .off }
        switch compatibility {
        case .terminal: return .control
        case .editor:
            guard let command = editorDefaults[letter],
                  style == .code || !everydayExclusions.contains(command) else { return .off }
            return .command(command)
        case .remoteDesktop: return .off
        }
    }

    public static func action(for letter: String, settings: KeyboardSettings) -> GestureAction {
        guard settings.keyGestures else { return .off }
        let letter = letter.lowercased()
        if let override = settings.gestureOverrides[letter].flatMap(GestureAction.init(rawValue:)) { return override }
        return defaultAction(for: letter, compatibility: settings.compatibility, style: settings.style)
    }

    /// A short label for the callout shown while pulling.
    public static func label(for action: GestureAction, letter: String) -> String? {
        switch action {
        case .off: nil
        case .control: "Ctrl " + letter.uppercased()
        case .command(let command): command.title
        case .text(let text): text
        }
    }
}

extension EditingEngine {
    /// Runs a gesture's action. Returns false when it does nothing here, or
    /// when the keyboard view must handle it (paste and dictate).
    @discardableResult
    public func run(_ action: GestureAction, letter: String) -> Bool {
        switch action {
        case .off: return false
        case .control: return settings.compatibility == .terminal && sendShortcut(letter, modifiers: .control)
        case .text(let text):
            invalidateAutocorrection()
            document.insert(text)
            return true
        case .command(let command): return perform(command)
        }
    }

    @discardableResult
    public func perform(_ command: EditingCommand) -> Bool {
        guard !command.needsKeyboard else { return false }
        invalidateAutocorrection()
        switch settings.compatibility {
        case .terminal:
            let codes: String
            switch command {
            case .lineStart: codes = "\u{01}"
            case .lineEnd: codes = "\u{05}"
            case .deleteLine: codes = "\u{05}\u{15}"
            case .deleteWord: codes = "\u{17}"
            case .deleteToLineEnd: codes = "\u{0B}"
            case .deleteToLineStart: codes = "\u{15}"
            case .tab, .indent: codes = "\t"
            case .outdent: codes = "\u{1B}[Z"
            case .cycleCase, .paste, .dictate: return false
            }
            document.insert(codes)
            return true
        case .remoteDesktop:
            guard command == .tab else { return false }
            document.insert("\t")
            return true
        case .editor:
            switch command {
            case .lineStart: return navigate(.home)
            case .lineEnd: return navigate(.end)
            case .deleteLine: return deleteLine()
            case .deleteWord: return deleteWordBackward()
            case .deleteToLineEnd:
                guard document.selectedText == nil, let after = document.contextAfterInput(maximumCharacters: 4096) else { return false }
                let rest = String(after.prefix { !$0.isNewline })
                return !rest.isEmpty && document.deleteSurroundingText(before: "", after: rest)
            case .deleteToLineStart:
                guard document.selectedText == nil, let before = document.contextBeforeInput(maximumCharacters: 4096) else { return false }
                let start = String(before.reversed().prefix { !$0.isNewline }.reversed())
                return !start.isEmpty && document.deleteSurroundingText(before: start, after: "")
            case .cycleCase: return convertCase() != nil
            case .indent: indent(); return true
            case .outdent: outdent(); return true
            case .tab: tab(); return true
            case .paste, .dictate: return false
            }
        }
    }

    /// Deletes the white space and word before the cursor, checking each
    /// character against the host's context as it goes.
    private func deleteWordBackward() -> Bool {
        if document.selectedText != nil { document.deleteBackward(); return true }
        guard let before = document.contextBeforeInput(maximumCharacters: 256), !before.isEmpty else { return false }
        func isWord(_ character: Character) -> Bool { character.isLetter || character.isNumber || character == "_" }
        let reversed = Array(before.reversed())
        let spaces = reversed.prefix { $0.isWhitespace && !$0.isNewline }.count
        let rest = reversed.dropFirst(spaces)
        var count = spaces
        if let first = rest.first, !first.isNewline {
            count += rest.prefix { !$0.isWhitespace && isWord($0) == isWord(first) }.count
        } else if spaces == 0, rest.first?.isNewline == true {
            count = 1
        }
        guard count > 0 else { return false }
        return document.deleteSurroundingText(before: String(before.suffix(count)), after: "")
    }
}
