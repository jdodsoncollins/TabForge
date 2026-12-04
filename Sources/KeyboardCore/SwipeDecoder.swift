import Foundation

public struct SwipePoint: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public init(x: Double, y: Double) { self.x = x; self.y = y }
    func distance(to point: Self) -> Double { hypot(x - point.x, y - point.y) }
}

/// Offline geometric recognizer. Keep one instance while swipe is enabled, then
/// discard it on dismissal or memory pressure. No gesture or document text is retained.
///
/// Each candidate word's ideal path through its key centers is compared with the
/// drawn path, and that fit is weighed against how common the word is, and how
/// often it follows the word before: a noisy-channel model, like tap correction.
/// The weights below were tuned on real people's swipes; see
/// docs/swipe-accuracy.md for the data, method and measured results.
public struct SwipeDecoder: Sendable {
    private let lexicon: Lexicon
    /// Lexicon indices grouped by first and last letter.
    private let endpoints: [UInt16: [UInt32]]

    /// Points each path is resampled to, by arc length, so drawing speed never matters.
    static let samples = 32
    /// How far, in key pitches, a word's first and last keys may be from where the swipe starts and ends.
    static let endpointRadius = 1.6
    /// Words whose ideal path is farther than this from the swipe on average, in key pitches, are skipped.
    static let shapeLimit = 1.3
    /// How many of the best rough matches get the slower elastic comparison.
    static let shortlist = 64
    /// Cost per key pitch between where the swipe starts (ends) and the word's first (last)
    /// key. People start a swipe on the key far more reliably than they end it.
    static let startWeight = 0.3, endWeight = 0.1
    /// How much word frequency counts, per Zipf step (a factor of ten in use).
    static let priorWeight = 0.12
    /// How much the chance of following the word before counts, per factor of ten beyond
    /// ``TouchCorrector/contextFreeCost``. It replaces the frequency only when that helps.
    static let contextWeight = 0.14

    /// Bundled English words plus programming terms. Loading is local and deterministic.
    /// Decoders share the compact ``Lexicon`` instead of this list.
    public static var vocabulary: [String] {
        guard let url = Bundle.module.url(forResource: "swipe-english", withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return Lexicon.codeVocabulary }
        return Lexicon.codeVocabulary + text.split(separator: "\n").filter { !$0.hasPrefix("#") }.map(String.init)
    }

    /// Shares an already loaded lexicon, including its word frequencies.
    public init(lexicon: Lexicon) {
        var endpoints: [UInt16: [UInt32]] = [:]
        for index in 0..<lexicon.count {
            let word = lexicon.word(at: index)
            guard let first = word.first, let last = word.last, Self.letterCount(word) >= 2 else { continue }
            endpoints[Self.key(first, last), default: []].append(UInt32(index))
        }
        self.lexicon = lexicon
        self.endpoints = endpoints
    }

    /// Uses the given words without frequencies, or the bundled lexicon when nil.
    public init(words: [String]? = nil) {
        let lexicon = words.map { Lexicon(words: $0) } ?? Lexicon.bundled() ?? Lexicon(words: Lexicon.codeVocabulary)
        self.init(lexicon: lexicon)
    }

    private static func key(_ first: UInt8, _ last: UInt8) -> UInt16 { UInt16(first) << 8 | UInt16(last) }

    /// Letters a path visits: a repeated letter is visited once.
    private static func letterCount(_ word: some Collection<UInt8>) -> Int {
        var count = 0, last: UInt8 = 0
        for letter in word where letter != last { count += 1; last = letter }
        return count
    }

    public static func candidates(trace: [SwipePoint], centers: [Character: SwipePoint], words: [String]? = nil) -> [String] {
        Self(words: words).candidates(trace: trace, centers: centers)
    }

    /// Up to three words, best first. Words from `document` can be produced in
    /// their document spelling, such as `userName`, and rank like common words.
    /// `previous` is the word before the swipe in the same sentence, in any case;
    /// with `pairs`, words that often follow it rank higher.
    public func candidates(trace: [SwipePoint], centers: [Character: SwipePoint],
                           document: DocumentVocabulary = .init(),
                           previous: String? = nil, pairs: WordPairModel? = nil) -> [String] {
        guard (2...4096).contains(trace.count), trace.allSatisfy({ $0.x.isFinite && $0.y.isFinite }),
              let firstSample = trace.first, let lastSample = trace.last,
              let geometry = KeyGeometry(centers: centers) else { return [] }
        let path = trace.map(geometry.normalize)
        let length = zip(path, path.dropFirst()).reduce(0.0) { $0 + $1.0.distance(to: $1.1) }
        guard length.isFinite, length > 0.5 else { return [] }
        var sampled = [SwipePoint](repeating: SwipePoint(x: 0, y: 0), count: Self.samples)
        Self.resample(path, into: &sampled)
        let start = geometry.normalize(firstSample), end = geometry.normalize(lastSample)
        let keys = geometry.letterCenters
        let starts = keys.compactMap { key -> (UInt8, Double)? in
            let distance = start.distance(to: key.1)
            return distance < Self.endpointRadius ? (key.0, distance) : nil
        }
        let ends = keys.compactMap { key -> (UInt8, Double)? in
            let distance = end.distance(to: key.1)
            return distance < Self.endpointRadius ? (key.0, distance) : nil
        }

        // Document words count as common. Those the lexicon lacks join the
        // same endpoint buckets as extra candidates.
        var documentWords = Set<Int>()
        var extras: [(spelling: String, letters: [UInt8])] = []
        var extraBuckets: [UInt16: [Int]] = [:]
        for spelling in document.letterWords {
            if let index = lexicon.index(of: spelling) { documentWords.insert(index); continue }
            let folded = Array(spelling.lowercased().utf8)
            guard folded.count >= 2, let first = folded.first, let last = folded.last else { continue }
            extraBuckets[Self.key(first, last), default: []].append(extras.count)
            extras.append((spelling, folded))
        }
        // How unlikely each word is to follow the previous one, by lexicon index.
        var following: [Int: Double] = [:]
        if let pairs, let previous = previous?.lowercased(), !previous.isEmpty {
            pairs.forEachSuccessor(of: previous) { word, cost in
                if let index = lexicon.index(ofLowercase: word) { following[index] = min(following[index] ?? cost, cost) }
            }
        }
        func language(zipf: Double, index: Int?) -> Double {
            var cost = Self.priorWeight * max(0, Lexicon.maximumZipf - zipf)
            if let index, let pair = following[index] {
                cost = min(cost, Self.contextWeight * max(0, pair - TouchCorrector.contextFreeCost))
            }
            return cost
        }

        // A candidate is a lexicon index, or `lexicon.count` plus an extra's index.
        struct Rough { let candidate: Int; let rough: Double; let fixed: Double }
        var rough: [Rough] = []
        var letters: [SwipePoint] = []
        letters.reserveCapacity(33)
        var template = sampled
        /// Resamples the word's path into `template`. False when a letter has no key.
        func fill<Word: Collection>(_ word: Word) -> Bool where Word.Element == UInt8 {
            letters.removeAll(keepingCapacity: true)
            var last: UInt8 = 0
            for letter in word where letter != last {
                guard let point = geometry.center(letter) else { return false }
                letters.append(point); last = letter
            }
            guard letters.count >= 2 else { return false }
            Self.resample(letters, into: &template)
            return true
        }
        let limit = Self.shapeLimit * Double(Self.samples)
        /// Mean distance between matching samples, or nil once it exceeds the limit.
        func shape() -> Double? {
            var total = 0.0
            for index in 0..<Self.samples {
                total += sampled[index].distance(to: template[index])
                if total >= limit { return nil }
            }
            return total / Double(Self.samples)
        }
        // End-point buckets avoid scanning and resampling the entire dictionary per gesture.
        for (first, startDistance) in starts {
            for (last, endDistance) in ends {
                let key = Self.key(first, last)
                let placement = Self.startWeight * startDistance + Self.endWeight * endDistance
                for index in endpoints[key] ?? [] {
                    let index = Int(index)
                    guard fill(lexicon.word(at: index)), let shape = shape() else { continue }
                    let zipf = documentWords.contains(index) ? max(lexicon.zipf(at: index), TouchCorrector.documentZipf) : lexicon.zipf(at: index)
                    let fixed = placement + language(zipf: zipf, index: index)
                    rough.append(Rough(candidate: index, rough: shape + fixed, fixed: fixed))
                }
                for extra in extraBuckets[key] ?? [] {
                    guard fill(extras[extra].letters), let shape = shape() else { continue }
                    let fixed = placement + language(zipf: TouchCorrector.documentZipf, index: nil)
                    rough.append(Rough(candidate: lexicon.count + extra, rough: shape + fixed, fixed: fixed))
                }
            }
        }
        // Arc-length samples align rounded corners poorly. Rescore a bounded
        // shortlist with elastic alignment, allowing a corner to occur a few
        // samples earlier or later. The root mean square keeps a careful swipe
        // through every key decisive, while sloppy swipes lean on frequency.
        rough.sort { $0.rough == $1.rough ? $0.candidate < $1.candidate : $0.rough < $1.rough }
        var scored: [(word: String, score: Double, candidate: Int)] = []
        for entry in rough.prefix(Self.shortlist) {
            let isExtra = entry.candidate >= lexicon.count
            let filled = isExtra ? fill(extras[entry.candidate - lexicon.count].letters) : fill(lexicon.word(at: entry.candidate))
            guard filled else { continue }
            let elastic = Self.elasticDistance(sampled, template).squareRoot()
            let word = isExtra ? extras[entry.candidate - lexicon.count].spelling : lexicon.string(at: entry.candidate)
            let spelling = isExtra ? word : document.spelling(of: word).flatMap { $0.allSatisfy(\.isLetter) ? $0 : nil }
            scored.append((spelling ?? word, elastic + entry.fixed, entry.candidate))
        }
        var seen = Set<String>()
        return scored.sorted { $0.score == $1.score ? $0.candidate < $1.candidate : $0.score < $1.score }
            .filter { seen.insert($0.word).inserted }.prefix(3).map(\.word)
    }

    /// Mean squared distance after banded dynamic time warping.
    private static func elasticDistance(_ trace: [SwipePoint], _ template: [SwipePoint]) -> Double {
        let count = trace.count
        var previous = [Double](repeating: .infinity, count: count + 1)
        var current = previous
        previous[0] = 0
        for i in 1...count {
            for j in 0...count { current[j] = .infinity }
            for j in max(1, i - 4)...min(count, i + 4) {
                let dx = trace[i - 1].x - template[j - 1].x, dy = trace[i - 1].y - template[j - 1].y
                current[j] = dx * dx + dy * dy + min(previous[j - 1], previous[j], current[j - 1])
            }
            swap(&previous, &current)
        }
        return previous[count] / Double(count)
    }

    /// Writes `result.count` points spaced evenly along the path's length.
    private static func resample(_ points: [SwipePoint], into result: inout [SwipePoint]) {
        let count = result.count
        guard let first = points.first, count > 0 else { return }
        var length = 0.0
        for index in points.indices.dropFirst() { length += points[index - 1].distance(to: points[index]) }
        guard points.count >= 2, length > 0, count > 1 else {
            for index in 0..<count { result[index] = first }
            return
        }
        var segment = 1
        var segmentStart = 0.0
        var segmentLength = points[0].distance(to: points[1])
        for index in 0..<count {
            let target = length * Double(index) / Double(count - 1)
            while segment < points.count - 1 && segmentStart + segmentLength < target {
                segmentStart += segmentLength
                segment += 1
                segmentLength = points[segment - 1].distance(to: points[segment])
            }
            let fraction = segmentLength > 0 ? min(1, max(0, (target - segmentStart) / segmentLength)) : 0
            let a = points[segment - 1], b = points[segment]
            result[index] = SwipePoint(x: a.x + (b.x - a.x) * fraction, y: a.y + (b.y - a.y) * fraction)
        }
    }
}
