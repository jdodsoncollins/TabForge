import Foundation

/// Dictation without Full Access. iOS does not let a keyboard use the
/// microphone unless it has Full Access, so the Dictate key opens the
/// companion app with a random request number. The app records, the person
/// reviews the text, and the app leaves it in the shared folder for the
/// keyboard to insert once.
///
/// The keyboard remembers only the request number and when it asked. The
/// text lives in the shared file until the keyboard's next visit or five
/// minutes pass, whichever comes first; after that the keyboard ignores it
/// and the app deletes it the next time it runs.
public struct DictationRequest: Codable, Equatable, Sendable {
    public var id: UUID
    public var created: Date

    public init(id: UUID = UUID(), created: Date = Date()) {
        self.id = id; self.created = created
    }

    public func isCurrent(at date: Date = Date()) -> Bool {
        let age = date.timeIntervalSince(created)
        return age >= -5 && age <= DictationResult.lifetime
    }
}

public struct DictationResult: Codable, Equatable, Sendable {
    public static let lifetime: TimeInterval = 300
    public static let maximumLength = 20_000
    public static let fileName = "dictation-handoff.v1.json"

    public var id: UUID
    public var text: String
    public var created: Date

    public init(id: UUID, text: String, created: Date = Date()) {
        self.id = id
        self.text = String(text.prefix(Self.maximumLength))
        self.created = created
    }

    public func isExpired(at date: Date = Date()) -> Bool {
        let age = date.timeIntervalSince(created)
        return age < -5 || age > Self.lifetime
    }

    /// The text to insert for `request`, or nil when this result answers a
    /// different request, has expired, or was already used.
    public func text(for request: DictationRequest?, consumed: UUID?, at date: Date = Date()) -> String? {
        guard let request, request.id == id, consumed != id, !isExpired(at: date), request.isCurrent(at: date),
              !text.isEmpty else { return nil }
        return text
    }

    public func encoded() -> Data? { try? JSONEncoder().encode(self) }

    public static func decode(_ data: Data) -> DictationResult? {
        guard data.count <= maximumLength * 6 + 512 else { return nil }
        return try? JSONDecoder().decode(DictationResult.self, from: data)
    }
}

/// Words added in the keyboard, written to the shared folder only when the
/// person has granted Full Access and turned on "Save added words to the app".
public struct SavedWords: Codable, Equatable, Sendable {
    public static let fileName = "keyboard-words.v1.json"
    public var words: [String]

    public init(words: [String]) { self.words = UserVocabulary(words).terms }

    public func encoded() -> Data? { try? JSONEncoder().encode(self) }

    public static func decode(_ data: Data) -> SavedWords? {
        guard data.count <= 256 << 10, let decoded = try? JSONDecoder().decode(SavedWords.self, from: data) else { return nil }
        return SavedWords(words: decoded.words)
    }
}
