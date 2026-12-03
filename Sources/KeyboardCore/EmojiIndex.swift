import Foundation

/// Emoji by shortcode name, such as `rocket`, from a bundled list (see
/// docs/emoji-shortcodes.md). Small enough to hold in memory: about 35 KB.
public final class EmojiIndex: Sendable {
    private let aliases: [String]
    private let emoji: [String]

    public var count: Int { aliases.count }

    public static func bundled() -> EmojiIndex? {
        guard let url = Bundle.module.url(forResource: "emoji-shortcodes", withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        return EmojiIndex(text: text)
    }

    /// Lines of `alias<TAB>emoji`, sorted by alias. `#` starts a comment.
    /// Returns nil when the list is empty or out of order.
    public init?(text: String) {
        var aliases: [String] = [], emoji: [String] = []
        for line in text.split(separator: "\n") where !line.hasPrefix("#") {
            let parts = line.split(separator: "\t", maxSplits: 1)
            guard parts.count == 2, !parts[1].isEmpty else { return nil }
            if let last = aliases.last, !last.utf8.lexicographicallyPrecedes(parts[0].utf8) { return nil }
            aliases.append(String(parts[0]))
            emoji.append(String(parts[1]))
        }
        guard !aliases.isEmpty else { return nil }
        self.aliases = aliases
        self.emoji = emoji
    }

    private func lowerBound(_ key: String) -> Int {
        var low = 0, high = aliases.count
        while low < high {
            let middle = (low + high) / 2
            if aliases[middle].utf8.lexicographicallyPrecedes(key.utf8) { low = middle + 1 } else { high = middle }
        }
        return low
    }

    public func emoji(named alias: String) -> String? {
        let index = lowerBound(alias)
        return index < aliases.count && aliases[index] == alias ? emoji[index] : nil
    }

    /// Emoji whose shortcode begins with `prefix`: an exact match first, then
    /// shorter names before longer ones.
    public func matches(prefix: String, limit: Int) -> [(alias: String, emoji: String)] {
        guard limit > 0, !prefix.isEmpty else { return [] }
        var found: [Int] = []
        var index = lowerBound(prefix)
        while index < aliases.count, aliases[index].hasPrefix(prefix), found.count < 64 {
            found.append(index)
            index += 1
        }
        found.sort { aliases[$0].count == aliases[$1].count ? $0 < $1 : aliases[$0].count < aliases[$1].count }
        return found.prefix(limit).map { (aliases[$0], emoji[$0]) }
    }

    /// The shortcode being typed at the end of `text`: a colon at the start of
    /// a word, then two or more name characters. Returns the name without the colon.
    public static func query(before text: String) -> String? {
        let name = text.reversed().prefix { $0.isASCII && ($0.isLowercase || $0.isNumber || $0 == "_" || $0 == "+" || $0 == "-") }
        guard name.count >= 2, name.count <= 40 else { return nil }
        let rest = text.dropLast(name.count)
        guard rest.last == ":" else { return nil }
        let boundary = rest.dropLast().last
        guard boundary == nil || boundary!.isWhitespace else { return nil }
        return String(name.reversed())
    }
}

extension EditingEngine {
    /// Replaces the `:name` before the cursor with an emoji.
    @discardableResult
    public func acceptEmoji(_ emoji: String, for name: String) -> Bool {
        invalidateAutocorrection()
        return document.replaceTextBeforeCursor(":" + name, with: emoji)
    }
}
