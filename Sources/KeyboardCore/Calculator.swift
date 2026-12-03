import Foundation

/// Arithmetic for the suggestion bar: `+ - * / % **`, bitwise `& | ^ ~ << >>`
/// on whole numbers, parentheses, and decimal, hex (`0xFF`), binary (`0b1010`)
/// and octal (`0o17`) literals. Nothing is evaluated except numbers and
/// operators, and nothing is stored.
public enum Calculator {
    public struct Result: Equatable, Sendable {
        /// The text before the cursor that a chosen value replaces.
        public var expression: String
        /// The answer, then other ways to write it (hex, binary) when relevant.
        public var values: [String]
    }

    enum Value: Equatable {
        case int(Int64), real(Double)
        var double: Double {
            switch self { case .int(let value): Double(value); case .real(let value): value }
        }
    }

    private enum Token: Equatable {
        case number(Value, base: Int)
        case op(String)
        case open, close
    }

    static let maximumLength = 64

    private static func tokens(_ text: String) -> [Token]? {
        let characters = Array(text.utf8)
        var tokens: [Token] = [], index = 0
        func isDigit(_ byte: UInt8) -> Bool { byte >= 48 && byte <= 57 }
        while index < characters.count {
            let byte = characters[index]
            if byte == 32 { index += 1; continue }
            if isDigit(byte) {
                var base = 10
                if byte == 48, index + 1 < characters.count {
                    switch characters[index + 1] {
                    case UInt8(ascii: "x"), UInt8(ascii: "X"): base = 16
                    case UInt8(ascii: "b"), UInt8(ascii: "B"): base = 2
                    case UInt8(ascii: "o"), UInt8(ascii: "O"): base = 8
                    default: break
                    }
                }
                if base != 10 {
                    index += 2
                    var digits = ""
                    while index < characters.count,
                          let digit = Character(UnicodeScalar(characters[index])).hexDigitValue, digit < base || characters[index] == 95 {
                        digits.append(Character(UnicodeScalar(characters[index]))); index += 1
                    }
                    while index < characters.count, characters[index] == 95 { index += 1 }
                    guard !digits.isEmpty, let value = Int64(digits, radix: base) else { return nil }
                    // A letter straight after a literal is a name, not a number.
                    if index < characters.count, Character(UnicodeScalar(characters[index])).isLetter { return nil }
                    tokens.append(.number(.int(value), base: base))
                    continue
                }
                var digits = "", isReal = false
                while index < characters.count, isDigit(characters[index]) || characters[index] == 95 {
                    if characters[index] != 95 { digits.append(Character(UnicodeScalar(characters[index]))) }
                    index += 1
                }
                if index + 1 < characters.count, characters[index] == 46, isDigit(characters[index + 1]) {
                    isReal = true
                    digits.append(".")
                    index += 1
                    while index < characters.count, isDigit(characters[index]) {
                        digits.append(Character(UnicodeScalar(characters[index]))); index += 1
                    }
                }
                // Dates, versions, and zero-padded codes are not arithmetic.
                if index < characters.count, characters[index] == 46 || Character(UnicodeScalar(characters[index])).isLetter { return nil }
                if !isReal, digits.count > 1, digits.hasPrefix("0") { return nil }
                if isReal {
                    guard let value = Double(digits) else { return nil }
                    tokens.append(.number(.real(value), base: 10))
                } else if let value = Int64(digits) {
                    tokens.append(.number(.int(value), base: 10))
                } else if let value = Double(digits) {
                    tokens.append(.number(.real(value), base: 10))
                } else { return nil }
                continue
            }
            let next = index + 1 < characters.count ? characters[index + 1] : 0
            switch byte {
            case UInt8(ascii: "("): tokens.append(.open)
            case UInt8(ascii: ")"): tokens.append(.close)
            case UInt8(ascii: "*") where next == UInt8(ascii: "*"): tokens.append(.op("**")); index += 1
            case UInt8(ascii: "<") where next == UInt8(ascii: "<"): tokens.append(.op("<<")); index += 1
            case UInt8(ascii: ">") where next == UInt8(ascii: ">"): tokens.append(.op(">>")); index += 1
            case UInt8(ascii: "+"), UInt8(ascii: "-"), UInt8(ascii: "*"), UInt8(ascii: "/"), UInt8(ascii: "%"),
                 UInt8(ascii: "&"), UInt8(ascii: "|"), UInt8(ascii: "^"), UInt8(ascii: "~"):
                tokens.append(.op(String(UnicodeScalar(byte))))
            default: return nil
            }
            index += 1
        }
        return tokens
    }

    private static let precedence: [String: Int] = [
        "|": 1, "^": 2, "&": 3, "<<": 4, ">>": 4, "+": 5, "-": 5, "*": 6, "/": 6, "%": 6, "**": 8
    ]
    private static let unaryPrecedence = 7

    private struct Parser {
        let tokens: [Token]
        var position = 0
        var depth = 0

        mutating func expression(_ minimum: Int) -> Value? {
            depth += 1
            defer { depth -= 1 }
            guard depth <= 24, var left = prefix() else { return nil }
            while position < tokens.count, case .op(let symbol) = tokens[position],
                  let level = Calculator.precedence[symbol], level >= minimum {
                position += 1
                // `**` groups to the right; the others to the left.
                guard let right = expression(symbol == "**" ? level : level + 1),
                      let value = Calculator.apply(symbol, left, right) else { return nil }
                left = value
            }
            return left
        }

        private mutating func prefix() -> Value? {
            guard position < tokens.count else { return nil }
            let token = tokens[position]
            position += 1
            switch token {
            case .number(let value, _): return value
            case .open:
                guard let value = expression(1), position < tokens.count, tokens[position] == .close else { return nil }
                position += 1
                return value
            case .op(let symbol) where symbol == "-" || symbol == "+" || symbol == "~":
                guard let operand = expression(Calculator.unaryPrecedence) else { return nil }
                switch (symbol, operand) {
                case ("+", _): return operand
                case ("-", .int(let value)): return value == .min ? .real(-Double(value)) : .int(-value)
                case ("-", .real(let value)): return .real(-value)
                case ("~", .int(let value)): return .int(~value)
                default: return nil
                }
            default: return nil
            }
        }
    }

    private static func apply(_ symbol: String, _ left: Value, _ right: Value) -> Value? {
        if case .int(let a) = left, case .int(let b) = right {
            switch symbol {
            case "+":
                let (value, overflow) = a.addingReportingOverflow(b)
                return overflow ? .real(Double(a) + Double(b)) : .int(value)
            case "-":
                let (value, overflow) = a.subtractingReportingOverflow(b)
                return overflow ? .real(Double(a) - Double(b)) : .int(value)
            case "*":
                let (value, overflow) = a.multipliedReportingOverflow(by: b)
                return overflow ? .real(Double(a) * Double(b)) : .int(value)
            case "/":
                guard b != 0 else { return nil }
                if a == .min, b == -1 { return .real(-Double(a)) }
                return a % b == 0 ? .int(a / b) : .real(Double(a) / Double(b))
            case "%":
                guard b != 0 else { return nil }
                return b == -1 ? .int(0) : .int(a % b)
            case "**":
                guard b >= 0 else { return .real(pow(Double(a), Double(b))) }
                var result: Int64 = 1
                for _ in 0..<min(b, 64) {
                    let (value, overflow) = result.multipliedReportingOverflow(by: a)
                    if overflow { return .real(pow(Double(a), Double(b))) }
                    result = value
                }
                return b > 64 && abs(a) > 1 ? .real(pow(Double(a), Double(b))) : .int(b > 64 ? (a == -1 && b % 2 == 1 ? -1 : abs(a)) : result)
            case "&": return .int(a & b)
            case "|": return .int(a | b)
            case "^": return .int(a ^ b)
            case "<<": return (0..<63).contains(b) && a >= 0 && a.leadingZeroBitCount > Int(b) ? .int(a << b) : nil
            case ">>": return (0..<64).contains(b) ? .int(a >> b) : nil
            default: return nil
            }
        }
        let a = left.double, b = right.double
        let value: Double
        switch symbol {
        case "+": value = a + b
        case "-": value = a - b
        case "*": value = a * b
        case "/":
            guard b != 0 else { return nil }
            value = a / b
        case "%":
            guard b != 0 else { return nil }
            value = a.truncatingRemainder(dividingBy: b)
        case "**": value = pow(a, b)
        default: return nil
        }
        return value.isFinite ? .real(value) : nil
    }

    static func evaluate(_ expression: String) -> Value? {
        guard let tokens = tokens(expression), !tokens.isEmpty else { return nil }
        var parser = Parser(tokens: tokens)
        guard let value = parser.expression(1), parser.position == tokens.count else { return nil }
        if case .real(let real) = value, !real.isFinite { return nil }
        return value
    }

    static func format(_ value: Value) -> String {
        switch value {
        case .int(let value): return String(value)
        case .real(let value):
            if value == value.rounded(), abs(value) < 1e15 { return String(Int64(value)) }
            var text = String(format: "%.10g", value)
            if text.contains("."), !text.contains("e") {
                while text.hasSuffix("0") { text.removeLast() }
                if text.hasSuffix(".") { text.removeLast() }
            }
            return text
        }
    }

    /// The answer to an expression, for tests and the companion app.
    public static func answer(_ expression: String) -> String? { evaluate(expression).map(format) }

    private static let expressionCharacters = Set("0123456789abcdefABCDEFxXoO._ +-*/%&|^~<>()")

    /// Arithmetic that ends at the cursor, with its answer. An optional `=`
    /// may follow it. Returns nil for plain numbers, names, dates, versions,
    /// and anything that is part of a longer word.
    public static func result(before text: String) -> Result? {
        var tail = Substring(text.suffix(maximumLength + 2))
        var trailer = ""
        if tail.last == "=" {
            tail = tail.dropLast()
            trailer = "="
            while tail.last == " " { tail = tail.dropLast(); trailer = " " + trailer }
        }
        guard let last = tail.last, last.isHexDigit || last == ")" else { return nil }
        let run = tail.suffix(while: expressionCharacters.contains)
        guard !run.isEmpty, run.count <= maximumLength else { return nil }
        // The longest stretch that starts at a word boundary and parses.
        var start = run.startIndex
        while start < run.endIndex {
            defer {
                // Try again after the next space.
                start = run[start...].firstIndex(of: " ").map { run.index(after: $0) } ?? run.endIndex
            }
            let candidate = run[start...].drop { $0 == " " }
            guard let first = candidate.first, first.isNumber || first == "(" || first == "-" || first == "~" else { continue }
            let leading = text[..<candidate.startIndex]
            if let previous = leading.last,
               previous.isLetter || previous.isNumber || previous == "_" || previous == "." || previous == "$" { continue }
            // The expression must not be the tail of a longer one, and a
            // leading minus must clearly be a sign rather than a subtraction.
            let context = leading.last { $0 != " " }
            if let context, "+-*/%&|^~<>)".contains(context) { continue }
            if first == "-" || first == "~", let context, !"=(,:[{".contains(context), !context.isNewline { continue }
            let expression = String(candidate)
            guard let tokens = tokens(expression), let value = evaluate(expression) else { continue }
            let operators = tokens.contains { if case .op = $0 { true } else { false } }
            let bases = Set(tokens.compactMap { if case .number(_, let base) = $0 { base } else { nil } })
            guard operators || bases != [10], tokens.count > 1 || bases != [10] else { continue }
            var values = [format(value)]
            if case .int(let whole) = value, whole >= 0 {
                let hex = "0x" + String(whole, radix: 16, uppercase: true)
                let binary = "0b" + String(whole, radix: 2)
                if bases.contains(16) { values.append(operators ? hex : binary) }
                if bases.contains(2) { values.append(operators ? binary : hex) }
                if bases.contains(8), operators { values.append("0o" + String(whole, radix: 8)) }
            }
            values = values.filter { $0 != expression }
            guard !values.isEmpty else { continue }
            return Result(expression: expression + trailer, values: values)
        }
        return nil
    }
}

private extension Substring {
    func suffix(while predicate: (Character) -> Bool) -> Substring {
        var index = endIndex
        while index > startIndex, predicate(self[self.index(before: index)]) { index = self.index(before: index) }
        return self[index...]
    }
}

extension EditingEngine {
    /// The calculator suggestion for the text before the cursor, if any.
    public var calculation: Calculator.Result? {
        guard settings.calculator, settings.compatibility == .editor, document.selectedText == nil,
              let before = document.contextBeforeInput(maximumCharacters: Calculator.maximumLength + 4) else { return nil }
        return Calculator.result(before: before)
    }

    /// Replaces the expression before the cursor with one of its values.
    @discardableResult
    public func acceptCalculation(_ value: String, for result: Calculator.Result) -> Bool {
        invalidateAutocorrection()
        guard result.values.contains(value) else { return false }
        return document.replaceTextBeforeCursor(result.expression, with: value)
    }
}
