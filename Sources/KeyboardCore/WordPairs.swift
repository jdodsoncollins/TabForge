import Foundation

/// How often one English word follows another, read from a bundled,
/// memory-mapped table (see docs/word-pairs.md). It holds no user text and is
/// never written. Only the pages a lookup touches become resident, so a
/// typical session keeps far less than the file's size in memory.
public final class WordPairModel: Sendable {
    private let data: Data
    private let wordCount: Int
    private let pairTotal: Int
    private let wordOffsets: Int, firstPairs: Int, pairs: Int, wordBytes: Int

    public var count: Int { pairTotal }
    public var vocabularyCount: Int { wordCount }
    /// Size of the mapped file. Resident memory is usually much lower.
    public var mappedBytes: Int { data.count }

    public static func bundled() -> WordPairModel? {
        guard let url = Bundle.module.url(forResource: "english-pairs", withExtension: "bin"),
              let data = try? Data(contentsOf: url, options: .alwaysMapped) else { return nil }
        return WordPairModel(data: data)
    }

    /// Returns nil unless the header and section sizes are consistent. Entries
    /// are bounds-checked again on every read, so a damaged file cannot make a
    /// lookup read outside the buffer.
    public init?(data: Data) {
        guard data.count >= 16, data.prefix(4).elementsEqual("TFWP".utf8), data[data.startIndex + 4] == 1 else { return nil }
        let words = Int(Self.u32(data, 8)), pairCount = Int(Self.u32(data, 12))
        guard words > 0, words <= 65_535, pairCount >= 0, pairCount < 16_000_000 else { return nil }
        wordCount = words; pairTotal = pairCount
        wordOffsets = 16
        firstPairs = wordOffsets + (words + 1) * 4
        pairs = firstPairs + (words + 1) * 4
        wordBytes = pairs + pairCount * 3
        guard wordBytes <= data.count else { return nil }
        self.data = data
        guard Int(Self.u32(data, wordOffsets + words * 4)) == data.count - wordBytes,
              Int(Self.u32(data, firstPairs + words * 4)) == pairCount else { return nil }
    }

    private static func u32(_ data: Data, _ offset: Int) -> UInt32 {
        guard offset >= 0, offset + 4 <= data.count else { return 0 }
        return data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in bytes.loadUnaligned(fromByteOffset: offset, as: UInt32.self) }.littleEndian
    }

    private func u32(_ offset: Int) -> Int { Int(Self.u32(data, offset)) }

    private func wordRange(_ id: Int) -> Range<Int>? {
        let start = u32(wordOffsets + id * 4), end = u32(wordOffsets + (id + 1) * 4)
        guard start <= end, wordBytes + end <= data.count else { return nil }
        return (wordBytes + start)..<(wordBytes + end)
    }

    private func word(_ id: Int) -> String? {
        guard id >= 0, id < wordCount, let range = wordRange(id) else { return nil }
        return data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in String(decoding: bytes[range], as: UTF8.self) }
    }

    private func compare(_ id: Int, _ key: [UInt8], prefixOnly: Bool = false) -> Int {
        guard let range = wordRange(id) else { return 1 }
        return data.withUnsafeBytes { (buffer: UnsafeRawBufferPointer) -> Int in
            let word = buffer[range]
            var index = 0
            for byte in word {
                if index == key.count { return prefixOnly ? 0 : 1 }
                if byte != key[index] { return byte < key[index] ? -1 : 1 }
                index += 1
            }
            return index == key.count ? 0 : -1
        }
    }

    /// The first word not ordered before `key`.
    private func lowerBound(_ key: [UInt8]) -> Int {
        var low = 0, high = wordCount
        while low < high {
            let middle = (low + high) / 2
            if compare(middle, key) < 0 { low = middle + 1 } else { high = middle }
        }
        return low
    }

    private static func key(_ word: String) -> [UInt8]? {
        var result: [UInt8] = []
        for byte in word.utf8 {
            switch byte {
            case 97...122: result.append(byte)
            case 65...90: result.append(byte + 32)
            default: return nil
            }
        }
        return (1...32).contains(result.count) ? result : nil
    }

    private func id(_ word: String) -> Int? {
        guard let key = Self.key(word) else { return nil }
        let index = lowerBound(key)
        return index < wordCount && compare(index, key) == 0 ? index : nil
    }

    private func pairRange(_ id: Int) -> Range<Int> {
        let start = u32(firstPairs + id * 4), end = u32(firstPairs + (id + 1) * 4)
        return start <= end && end <= pairTotal ? start..<end : 0..<0
    }

    private func pair(_ index: Int) -> (word: Int, tenths: UInt8) {
        let offset = pairs + index * 3
        // Apple's Foundation also has an older typed-pointer overload, so the
        // closure names the raw buffer it means.
        return data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) -> (word: Int, tenths: UInt8) in
            (Int(bytes[offset]) | Int(bytes[offset + 1]) << 8, bytes[offset + 2])
        }
    }

    /// How unlikely `next` is directly after `previous`: minus the base-10
    /// logarithm of the chance, so 0 is certain and 3 is one time in a
    /// thousand. Nil when the pair is not listed.
    public func cost(previous: String, next: String) -> Double? {
        guard let first = id(previous), let second = id(next) else { return nil }
        var range = pairRange(first)
        while !range.isEmpty {
            let middle = (range.lowerBound + range.upperBound) / 2
            let entry = pair(middle)
            if entry.word == second { return Double(entry.tenths) / 10 }
            range = entry.word < second ? (middle + 1)..<range.upperBound : range.lowerBound..<middle
        }
        return nil
    }

    public func contains(previous: String, next: String) -> Bool { cost(previous: previous, next: next) != nil }

    /// Whether the word starts or ends any pair. One-letter "a" and "i" are included.
    public func knows(_ word: String) -> Bool { id(word) != nil }

    /// The words that most often follow `previous`, most likely first. With
    /// a prefix, only words that begin with it and are longer than it.
    public func successors(of previous: String, prefix: String = "", limit: Int) -> [String] {
        guard limit > 0, let first = id(previous) else { return [] }
        let key = prefix.isEmpty ? [] : Self.key(prefix)
        guard let key else { return [] }
        var best: [(tenths: UInt8, word: Int)] = []
        for index in pairRange(first) {
            let entry = pair(index)
            guard entry.word < wordCount else { continue }
            if !key.isEmpty {
                guard compare(entry.word, key, prefixOnly: true) == 0,
                      let range = wordRange(entry.word), range.count > key.count else { continue }
            }
            if best.count == limit, let last = best.last, last.tenths <= entry.tenths { continue }
            let position = best.firstIndex { $0.tenths > entry.tenths } ?? best.count
            best.insert((entry.tenths, entry.word), at: position)
            if best.count > limit { best.removeLast() }
        }
        return best.compactMap { word($0.word) }
    }

    /// Calls `body` with each word that follows `previous`, as lowercase
    /// ASCII bytes, and its cost. The bytes are valid only during the call.
    func forEachSuccessor(of previous: String, _ body: (Slice<UnsafeRawBufferPointer>, Double) -> Void) {
        guard let first = id(previous) else { return }
        let range = pairRange(first)
        data.withUnsafeBytes { (buffer: UnsafeRawBufferPointer) in
            for index in range {
                let offset = pairs + index * 3
                let word = Int(buffer[offset]) | Int(buffer[offset + 1]) << 8
                guard word < wordCount, let bytes = wordRange(word) else { continue }
                body(buffer[bytes], Double(buffer[offset + 2]) / 10)
            }
        }
    }

    /// Relative likelihood of each letter a–z coming next, given the word
    /// before and the letters typed so far. All zeros when nothing is known.
    public func nextLetterWeights(previous: String, prefix: String) -> [Double] {
        var weights = [Double](repeating: 0, count: 26)
        let key = prefix.isEmpty ? [] : Self.key(prefix)
        guard let key else { return weights }
        forEachSuccessor(of: previous) { word, cost in
            guard word.count > key.count, word.starts(with: key) else { return }
            let letter = word[word.startIndex + key.count]
            if (97...122).contains(letter) { weights[Int(letter - 97)] += pow(10, -cost) }
        }
        return weights
    }
}
