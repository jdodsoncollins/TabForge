import Foundation

/// Ways to write a name made of several words.
public enum CaseStyle: String, CaseIterable, Sendable {
    case camel, pascal, snake, kebab, constant

    public var title: String {
        switch self {
        case .camel: "camelCase"
        case .pascal: "PascalCase"
        case .snake: "snake_case"
        case .kebab: "kebab-case"
        case .constant: "CONSTANT_CASE"
        }
    }
}

public enum CaseConverter {
    /// The words in a name or phrase: split at spaces, underscores, hyphens,
    /// and capital letters. A run of capitals stays together, so
    /// "parseHTTPResponse" is parse, HTTP, Response. Digits stay with the
    /// letters before them.
    public static func words(in text: String) -> [String] {
        var words: [String] = []
        var current: [Character] = []
        func flush() {
            if !current.isEmpty { words.append(String(current)); current = [] }
        }
        let characters = Array(text)
        for (index, character) in characters.enumerated() {
            if character == "_" || character == "-" || character.isWhitespace { flush(); continue }
            if character.isUppercase, let previous = current.last {
                let next = index + 1 < characters.count ? characters[index + 1] : nil
                // "aB" starts a word; so does the last capital of "HTTPResponse".
                if previous.isLowercase || previous.isNumber || (previous.isUppercase && next?.isLowercase == true) { flush() }
            }
            current.append(character)
        }
        flush()
        return words
    }

    public static func convert(_ text: String, to style: CaseStyle) -> String {
        let words = words(in: text)
        guard !words.isEmpty else { return text }
        func capitalized(_ word: String) -> String { word.prefix(1).uppercased() + word.dropFirst().lowercased() }
        switch style {
        case .camel: return words[0].lowercased() + words.dropFirst().map(capitalized).joined()
        case .pascal: return words.map(capitalized).joined()
        case .snake: return words.map { $0.lowercased() }.joined(separator: "_")
        case .kebab: return words.map { $0.lowercased() }.joined(separator: "-")
        case .constant: return words.map { $0.uppercased() }.joined(separator: "_")
        }
    }

    /// The style a name is already written in, when that is clear.
    public static func style(of text: String) -> CaseStyle? {
        CaseStyle.allCases.first { convert(text, to: $0) == text && words(in: text).count > 1 }
            ?? (text.contains(where: \.isLetter) && text == text.uppercased() ? .constant : nil)
    }

    /// The next style in the cycle camel, snake, kebab, constant, Pascal.
    public static func next(after text: String) -> CaseStyle {
        let cycle: [CaseStyle] = [.camel, .snake, .kebab, .constant, .pascal]
        guard let current = style(of: text), let index = cycle.firstIndex(of: current) else {
            // A single lowercase word reads as camelCase already; start at snake.
            return words(in: text).count > 1 ? .camel : .snake
        }
        return cycle[(index + 1) % cycle.count]
    }
}

extension EditingEngine {
    /// The name or phrase a case change would rewrite: the selection, or the
    /// identifier (letters, digits, `_`, `-`) that ends at the cursor.
    public var caseTarget: String? {
        if let selected = document.selectedText { return selected.count <= 256 ? selected : nil }
        guard let before = document.contextBeforeInput(maximumCharacters: 65) else { return nil }
        let token = String(before.reversed().prefix { $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" }.reversed())
        let trimmed = String(token.drop { $0 == "-" })
        // A name that fills the whole window may continue before it.
        guard !trimmed.isEmpty, trimmed.count <= 64, token.count < before.count || before.count < 65,
              trimmed.contains(where: \.isLetter) else { return nil }
        return trimmed
    }

    /// Rewrites the selection or the name before the cursor. With no style,
    /// moves to the next one in the cycle. Returns the style applied.
    @discardableResult
    public func convertCase(to style: CaseStyle? = nil) -> CaseStyle? {
        invalidateAutocorrection()
        guard settings.compatibility == .editor, let target = caseTarget else { return nil }
        let chosen = style ?? CaseConverter.next(after: target)
        let converted = CaseConverter.convert(target, to: chosen)
        guard converted != target else { return chosen }
        if document.selectedText != nil {
            document.insert(converted)
            return chosen
        }
        return document.replaceTextBeforeCursor(target, with: converted) ? chosen : nil
    }
}
