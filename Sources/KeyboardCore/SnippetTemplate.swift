import Foundation

/// A snippet with places to stop and fill in. `${1}` is a stop, `${1:name}`
/// a stop with a hint, and `${0}` the place the cursor ends. Write `\${` for a
/// literal `${`. A bare `$1` stays literal so shell and awk snippets keep working.
///
/// A keyboard cannot select text in another app, so stops are inserted empty
/// and the hint is shown in the suggestion bar. Stops are visited from the
/// start of the snippet to its end.
public struct SnippetTemplate: Equatable, Sendable {
    public struct Stop: Equatable, Sendable {
        public var number: Int
        /// UTF-16 offset in `text`, matching text-input cursor movement.
        public var offset: Int
        public var placeholder: String
    }

    /// The text to insert, with the stop markers removed.
    public var text: String
    public var stops: [Stop]

    static let maximumStops = 16
    static let maximumPlaceholder = 40

    public init(_ source: String) {
        var text = "", stops: [Stop] = []
        var rest = Substring(source)
        while let character = rest.first {
            if character == "\\", rest.dropFirst().hasPrefix("${") {
                text += "${"
                rest = rest.dropFirst(3)
                continue
            }
            if character == "$", rest.dropFirst().first == "{", stops.count < Self.maximumStops,
               let close = rest.firstIndex(of: "}") {
                let body = rest[rest.index(rest.startIndex, offsetBy: 2)..<close]
                let digits = body.prefix { $0.isASCII && $0.isNumber }
                let remainder = body.dropFirst(digits.count)
                if !digits.isEmpty, digits.count <= 2, let number = Int(digits),
                   remainder.isEmpty || remainder.first == ":",
                   remainder.count <= Self.maximumPlaceholder + 1, !remainder.contains(where: \.isNewline) {
                    stops.append(Stop(number: number, offset: text.utf16.count, placeholder: String(remainder.dropFirst())))
                    rest = rest[rest.index(after: close)...]
                    continue
                }
            }
            text.append(character)
            rest = rest.dropFirst()
        }
        self.text = text
        self.stops = stops
    }

    public var hasStops: Bool { !stops.isEmpty }
}

/// What the suggestion bar shows while a snippet's stops are being filled.
public struct SnippetHint: Equatable, Sendable {
    public var placeholder: String
    /// One-based position among the stops.
    public var index: Int
    public var count: Int
}

struct SnippetSession {
    /// Literal text between each stop and the next; one fewer than the stops.
    var gaps: [String]
    var placeholders: [String]
    var current = 0
    var identifier: UUID?
}

extension EditingEngine {
    /// Inserts a snippet. In a code editor, a snippet with stops leaves the
    /// cursor at the first one; Tab then moves to the next. Elsewhere the text
    /// is inserted whole, because cursor movement cannot be trusted there.
    public func insertSnippet(_ source: String) {
        invalidateAutocorrection()
        endSnippetSession()
        let template = SnippetTemplate(source)
        guard template.hasStops, settings.compatibility == .editor else {
            document.insert(template.text)
            return
        }
        document.insert(template.text)
        let text = template.text as NSString
        var offsets = template.stops.map(\.offset)
        var placeholders = template.stops.map(\.placeholder)
        // Without a final stop, one more Tab leaves the snippet at its end.
        if offsets.last != text.length {
            offsets.append(text.length)
            placeholders.append("")
        }
        let back = text.length - offsets[0]
        if back > 0 {
            let expected = text.substring(from: offsets[0])
            document.move(by: -back)
            // A host may ignore the move or hide its context. Without proof of
            // where the cursor is, leave the text as inserted.
            let visible = document.contextAfterInput(maximumCharacters: min(expected.count, 64))
            guard let visible, !visible.isEmpty, expected.hasPrefix(visible) else { return }
        }
        guard offsets.count > 1 else { return }
        let gaps = zip(offsets, offsets.dropFirst()).map { text.substring(with: NSRange(location: $0, length: $1 - $0)) }
        snippetSession = SnippetSession(gaps: gaps, placeholders: placeholders,
                                        identifier: document.autocorrectionContextIdentifier)
    }

    public var snippetHint: SnippetHint? {
        guard let session = snippetSession else { return nil }
        return SnippetHint(placeholder: session.placeholders[session.current],
                           index: session.current + 1, count: session.placeholders.count)
    }

    public func endSnippetSession() { snippetSession = nil }

    private func snippetGapIsAhead(_ session: SnippetSession) -> Bool {
        let gap = session.gaps[session.current]
        guard document.selectedText == nil, document.autocorrectionContextIdentifier == session.identifier else { return false }
        if gap.isEmpty { return true }
        guard let after = document.contextAfterInput(maximumCharacters: min(gap.count, 64)), !after.isEmpty else { return false }
        return gap.hasPrefix(after) && (after.count == min(gap.count, 64))
    }

    /// Ends the session when the cursor is no longer inside the snippet.
    public func validateSnippetSession() {
        if let session = snippetSession, !snippetGapIsAhead(session) { snippetSession = nil }
    }

    /// Moves to the next stop. Returns false, ending the session, when the
    /// text after the cursor is not what the snippet put there.
    @discardableResult
    public func advanceSnippet() -> Bool {
        guard var session = snippetSession else { return false }
        guard snippetGapIsAhead(session) else { snippetSession = nil; return false }
        invalidateAutocorrection()
        document.move(by: session.gaps[session.current].utf16.count)
        session.current += 1
        snippetSession = session.current < session.gaps.count ? session : nil
        return true
    }
}
