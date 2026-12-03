import Foundation

/// Turns dictated words into code: "open brace" becomes `{`, "user underscore
/// name" becomes `user_name`, and "camel case user name" becomes `userName`.
/// Works on the transcript only; it has no access to audio.
public enum SpokenCode {
    private enum Spacing { case none, both, after, before }

    private static let symbols: [(phrase: [String], text: String, spacing: Spacing)] = [
        (["open", "angle", "bracket"], "<", .none), (["close", "angle", "bracket"], ">", .none),
        (["open", "square", "bracket"], "[", .none), (["close", "square", "bracket"], "]", .none),
        (["open", "curly", "brace"], "{", .before), (["close", "curly", "brace"], "}", .none),
        (["triple", "equals"], "===", .both), (["double", "equals"], "==", .both),
        (["not", "equals"], "!=", .both), (["not", "equal"], "!=", .both),
        (["plus", "equals"], "+=", .both), (["minus", "equals"], "-=", .both),
        (["less", "than", "or", "equal"], "<=", .both), (["greater", "than", "or", "equal"], ">=", .both),
        (["less", "than"], "<", .both), (["greater", "than"], ">", .both),
        (["fat", "arrow"], "=>", .both), (["thin", "arrow"], "->", .both), (["arrow"], "->", .both),
        (["open", "parenthesis"], "(", .none), (["close", "parenthesis"], ")", .none),
        (["open", "paren"], "(", .none), (["close", "paren"], ")", .none),
        (["open", "bracket"], "[", .none), (["close", "bracket"], "]", .none),
        (["open", "brace"], "{", .before), (["close", "brace"], "}", .none),
        (["double", "quote"], "\"", .none), (["single", "quote"], "'", .none),
        (["new", "line"], "\n", .none), (["newline"], "\n", .none),
        (["question", "mark"], "?", .after), (["exclamation", "mark"], "!", .after), (["exclamation", "point"], "!", .after),
        (["at", "sign"], "@", .none), (["dollar", "sign"], "$", .none), (["percent", "sign"], "%", .none),
        (["double", "ampersand"], "&&", .both), (["double", "pipe"], "||", .both),
        (["double", "colon"], "::", .none), (["double", "slash"], "//", .after),
        (["back", "slash"], "\\", .none), (["forward", "slash"], "/", .none),
        (["semicolon"], ";", .after), (["colon"], ":", .after), (["comma"], ",", .after),
        (["underscore"], "_", .none), (["backtick"], "`", .none), (["equals"], "=", .both),
        (["ampersand"], "&", .both), (["pipe"], "|", .both), (["tab"], "\t", .none),
        (["hash"], "#", .none), (["caret"], "^", .none), (["tilde"], "~", .none),
        (["asterisk"], "*", .both), (["plus"], "+", .both), (["minus"], "-", .both),
        (["hyphen"], "-", .none), (["dash"], "-", .none), (["dot"], ".", .none),
        (["slash"], "/", .none), (["backslash"], "\\", .none), (["bang"], "!", .none),
    ]

    private static let styles: [String: CaseStyle] = [
        "camel": .camel, "pascal": .pascal, "snake": .snake, "kebab": .kebab, "constant": .constant
    ]

    private static func match(_ words: [Substring], at index: Int) -> (count: Int, text: String, spacing: Spacing)? {
        for symbol in symbols where index + symbol.phrase.count <= words.count {
            if zip(symbol.phrase, words[index...]).allSatisfy({ $0 == $1.lowercased() }) {
                return (symbol.phrase.count, symbol.text, symbol.spacing)
            }
        }
        return nil
    }

    public static func convert(_ text: String) -> String {
        var output = ""
        // Whether a space belongs before the next ordinary word.
        var spaceBeforeNext = false
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            if !output.isEmpty { output += "\n"; spaceBeforeNext = false }
            let words = line.split(separator: " ")
            var index = 0
            func append(_ word: String) {
                if spaceBeforeNext, !output.isEmpty, output.last?.isNewline != true, output.last != "\t" { output += " " }
                output += word
                spaceBeforeNext = true
            }
            while index < words.count {
                let word = words[index]
                if let style = styles[word.lowercased()], index + 2 < words.count + 1, index + 1 < words.count,
                   words[index + 1].lowercased() == "case" {
                    // The name runs until a spoken symbol, punctuation, or six words.
                    var name: [String] = []
                    var next = index + 2
                    while next < words.count, name.count < 6, match(words, at: next) == nil,
                          styles[words[next].lowercased()] == nil || next + 1 >= words.count || words[next + 1].lowercased() != "case" {
                        let piece = words[next].trimmingCharacters(in: .punctuationCharacters)
                        if !piece.isEmpty { name.append(piece) }
                        next += 1
                        if words[next - 1].last.map({ ".,;:!?".contains($0) }) == true { break }
                    }
                    if !name.isEmpty {
                        append(CaseConverter.convert(name.joined(separator: " "), to: style))
                        index = next
                        continue
                    }
                }
                if let symbol = match(words, at: index) {
                    switch symbol.spacing {
                    case .both: append(symbol.text)
                    case .before: append(symbol.text); spaceBeforeNext = false
                    case .after: output += symbol.text; spaceBeforeNext = true
                    case .none:
                        output += symbol.text
                        spaceBeforeNext = false
                    }
                    index += symbol.count
                    continue
                }
                append(String(word))
                index += 1
            }
        }
        return output
    }
}
