import Foundation

/// Sentence capitals and the double-space period. Both only change Shift or
/// replace a verified space, so unavailable context is treated conservatively.
public enum ProseInputPolicy {
    /// `before` is the bounded context before the cursor. An empty field
    /// (nil or empty context) starts a sentence: a wrong guess only sets Shift.
    public static func startsSentence(before: String?) -> Bool {
        guard let before, !before.isEmpty else { return true }
        if before.last?.isNewline == true { return true }
        guard before.last?.isWhitespace == true else { return false }
        let trimmed = before.reversed().drop { $0.isWhitespace && !$0.isNewline }
        guard let mark = trimmed.first else { return true }
        return mark.isNewline || ".!?".contains(mark)
    }

    /// A second Space right after a word becomes ". ".
    public static func doubleSpaceMakesPeriod(before: String?) -> Bool {
        guard let before, before.count >= 2, before.last == " " else { return false }
        let previous = before[before.index(before.endIndex, offsetBy: -2)]
        return previous.isLetter || previous.isNumber
    }
}

/// Characters offered when a key is held. The first entry is preselected.
public enum KeyAlternates {
    private static let digits = Dictionary(uniqueKeysWithValues: zip("qwertyuiop".map(String.init), "1234567890".map { [String($0)] }))
    private static let symbols: [String: [String]] = [
        ".": [",", "?", "!", "->", "=>", "..."],
        ",": [";", ":"],
        "=": ["==", "!=", "=>", "+=", "-=", "==="],
        "<": ["<=", "<<", "<-", "</"],
        ">": [">=", ">>", "->", "=>"],
        "-": ["->", "--", "-=", "_"],
        "+": ["++", "+="],
        "/": ["//", "/*", "\\", "|"],
        "|": ["||", "|>"],
        "&": ["&&"],
        ":": ["::", ":="],
        "!": ["!=", "!!"],
        "?": ["??", "?."],
        "'": ["\"", "`"],
        "\"": ["'", "`"],
        "_": ["__", "-"],
        "*": ["**", "*="],
        ";": [":"],
        "$": ["${", "$("]
    ]

    private static let accents: [String: [String]] = [
        "a": ["à", "á", "â", "ä", "æ", "ã", "å"], "c": ["ç", "ć", "č"], "e": ["é", "è", "ê", "ë", "ē", "ę"],
        "i": ["í", "î", "ï", "ì", "ī"], "l": ["ł"], "n": ["ñ", "ń"], "o": ["ó", "ô", "ö", "ò", "œ", "ø", "õ"],
        "s": ["ß", "ś", "š"], "u": ["ú", "û", "ü", "ù", "ū"], "y": ["ÿ", "ý"], "z": ["ž", "ź", "ż"]
    ]
    /// The widest set a narrow phone's popup can show.
    public static let maximumCount = 8

    /// A top-row letter offers its digit first, as before. Letters then offer
    /// their accented forms, in the case of the key.
    public static func alternates(for text: String) -> [String] {
        let lower = text.lowercased()
        if let symbol = symbols[text] { return symbol }
        var result = digits[lower] ?? []
        if let marks = accents[lower] {
            let uppercase = text != lower
            result += marks.map { uppercase && $0 != "ß" ? $0.uppercased() : $0 }
        }
        return Array(result.prefix(maximumCount))
    }
}
