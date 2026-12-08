import Foundation

/// A feature that iOS allows a keyboard extension only with Full Access.
///
/// TabForge asks for Full Access as an option and works fully without it.
/// Each feature has its own switch in the keyboard. Most stay off until the
/// person turns them on (`KeyboardSettings.enabledFullAccessFeatures`).
/// Dictation in the keyboard is the exception: it is what people allow Full
/// Access for, so it works as soon as Full Access is granted, until turned
/// off (`startsOn`). Even with Full Access the keyboard makes no network
/// requests.
public enum FullAccessFeature: String, CaseIterable, Sendable {
    /// Taptic feedback on key presses. Without Full Access iOS keeps a
    /// keyboard from vibrating, so TabForge plays the system key click instead.
    case haptics
    /// A key that inserts the clipboard's text when pressed.
    case pasteKey
    /// Copies words added in the keyboard to the companion app's list.
    case saveWords
    /// Records speech in the keyboard itself, showing a listening strip.
    case dictation

    public var title: String {
        switch self {
        case .haptics: "Haptic feedback"
        case .pasteKey: "Paste key"
        case .saveWords: "Save added words to the app"
        case .dictation: "Dictate inside the keyboard"
        }
    }

    public var detail: String {
        switch self {
        case .haptics: "iOS lets a keyboard vibrate only with Full Access. Key click sounds work without it."
        case .pasteKey: "Reads the clipboard only at the moment you press Paste, and inserts its text. Nothing is kept."
        case .saveWords: "Words you add from the suggestion bar are written to the file TabForge shares with its app, so they appear in the app’s list. Without this they stay in the keyboard."
        case .dictation: "On when Full Access is on, which is also when the Dictate key appears. It records right in the keyboard with on-device recognition and shows a live line while it listens. Turn it off to have Dictate open the TabForge app instead."
        }
    }

    /// Whether the feature works as soon as Full Access is granted, until the
    /// person turns it off. Every other feature waits to be turned on.
    public var startsOn: Bool { self == .dictation }

    /// What the feature touches, shown beside its switch.
    public var access: String {
        switch self {
        case .haptics: "Uses: the Taptic Engine"
        case .pasteKey: "Uses: the clipboard, when you press the key"
        case .saveWords: "Uses: the shared TabForge settings folder"
        case .dictation: "Uses: the microphone and on-device speech recognition"
        }
    }
}

/// Where a keyboard view runs, which decides what it may do.
public enum KeyboardHost: Equatable, Sendable {
    /// The companion app's previews. They are ordinary app code, which iOS
    /// does not restrict the way it restricts keyboard extensions.
    case companionApp
    /// The keyboard extension in another app.
    case keyboardExtension(hasFullAccess: Bool)
}

/// The single check for features that need Full Access.
public struct KeyboardCapabilities: Equatable, Sendable {
    /// Mirrors `RequestsOpenAccess` in the keyboard's Info.plist. A hosted
    /// test fails if the two disagree, so turning this on is a deliberate,
    /// reviewed change that must also update PRIVACY.md and the website policy.
    public static let requestsFullAccess = true

    public var host: KeyboardHost

    public init(host: KeyboardHost) { self.host = host }

    public var hasFullAccess: Bool {
        switch host {
        case .companionApp: false
        case .keyboardExtension(let granted): granted
        }
    }

    public func allows(_ feature: FullAccessFeature, in settings: KeyboardSettings) -> Bool {
        switch host {
        case .companionApp:
            switch feature {
            case .haptics: settings.haptics
            // The previews have no host clipboard, shared words or recorder to act on.
            case .pasteKey, .saveWords, .dictation: false
            }
        case .keyboardExtension(let granted):
            granted && settings.wantsFullAccessFeature(feature)
        }
    }
}
