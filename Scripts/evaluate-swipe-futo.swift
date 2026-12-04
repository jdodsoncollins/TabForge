// Measures the swipe decoder on real people's swipes from FUTO's public
// swipe.futo.org dataset (MIT, https://huggingface.co/datasets/futo-org/swipe.futo.org).
// Download `test.jsonl` (config swipe-1) and `swipe-5/layouts/qwerty.json` yourself;
// this program reads local files only and never opens a network connection.
//
// Build and run from the repository root:
//   swift build -c release --build-system native
//   swiftc -O -parse-as-library -I .build/release/Modules \
//     Scripts/evaluate-swipe-futo.swift .build/release/KeyboardCore.build/*.o \
//     -o /tmp/tabforge-evaluate-swipe-futo
//   /tmp/tabforge-evaluate-swipe-futo test.jsonl qwerty.json --skip 20000 --limit 16830
//
// Rows whose word is not plain ASCII letters, and rows the dataset marks
// invalid, are ignored before counting, so `--skip 20000` leaves out the rows
// the decoder was tuned on (see docs/swipe-accuracy.md). Words outside the
// bundled lexicon are not scored. `--limit N` scores at most N; 16830 stops at
// the end of the documented held-out rows.

import Foundation
import KeyboardCore

@main
struct EvaluateSwipeFUTO {
    struct Row: Decodable {
        struct Sample: Decodable { let x: Double; let y: Double }
        let word: String
        let data: [Sample]
        let canvas_width: Double
        let canvas_height: Double
        let sentence: String
        let word_idx: Int
        let distance: Double
        let potentially_invalid_sentence: Bool
    }
    struct Layout: Decodable {
        struct Key: Decodable { let letter: String; let cx: Double; let cy: Double }
        let keys: [Key]
    }

    static func main() throws {
        let arguments = Array(CommandLine.arguments.dropFirst())
        guard arguments.count >= 2 else {
            print("usage: evaluate-swipe-futo test.jsonl qwerty.json [--skip N] [--limit N]"); exit(2)
        }
        func option(_ name: String) -> Int? {
            arguments.firstIndex(of: name).flatMap { arguments.indices.contains($0 + 1) ? Int(arguments[$0 + 1]) : nil }
        }
        let skip = option("--skip") ?? 0, limit = option("--limit") ?? .max
        let layout = try JSONDecoder().decode(Layout.self, from: Data(contentsOf: URL(fileURLWithPath: arguments[1])))
        guard let lexicon = Lexicon.bundled(), let pairs = WordPairModel.bundled() else { print("missing resources"); exit(1) }
        let decoder = SwipeDecoder(lexicon: lexicon)
        let text = try String(contentsOf: URL(fileURLWithPath: arguments[0]), encoding: .utf8)
        var eligible = 0, scored = 0, outside = 0
        var alone = (first: 0, three: 0), context = (first: 0, three: 0)
        var times: [Double] = []
        for line in text.split(separator: "\n") {
            guard scored < limit, let row = try? JSONDecoder().decode(Row.self, from: Data(line.utf8)) else { continue }
            guard !row.word.isEmpty, row.word.allSatisfy({ $0.isASCII && $0.isLetter }),
                  row.distance < 100_000, !row.potentially_invalid_sentence else { continue }
            eligible += 1
            guard eligible > skip else { continue }
            let word = row.word.lowercased()
            guard lexicon.contains(word) else { outside += 1; continue }
            let width = row.canvas_width, height = row.canvas_height
            var centers: [Character: SwipePoint] = [:]
            for key in layout.keys { if let letter = key.letter.first { centers[letter] = SwipePoint(x: key.cx * width, y: key.cy * height) } }
            let trace = row.data.map { SwipePoint(x: $0.x * width, y: $0.y * height) }
            let tokens = row.sentence.split(separator: " ", omittingEmptySubsequences: false)
            let before = row.word_idx > 0 && row.word_idx <= tokens.count ? tokens[row.word_idx - 1] : ""
            let previous = !before.isEmpty && before.allSatisfy({ $0.isASCII && $0.isLetter }) ? before.lowercased() : nil
            let plain = decoder.candidates(trace: trace, centers: centers)
            let started = Date()
            let ranked = decoder.candidates(trace: trace, centers: centers, previous: previous, pairs: pairs)
            times.append(Date().timeIntervalSince(started) * 1000)
            scored += 1
            if plain.first == word { alone.first += 1 }
            if plain.contains(word) { alone.three += 1 }
            if ranked.first == word { context.first += 1 }
            if ranked.contains(word) { context.three += 1 }
        }
        func percent(_ value: Int) -> String { String(format: "%.1f%%", 100 * Double(value) / Double(max(scored, 1))) }
        times.sort()
        let median = times.isEmpty ? 0 : times[times.count / 2]
        let p95 = times.isEmpty ? 0 : times[min(times.count - 1, times.count * 95 / 100)]
        print("scored \(scored) swipes (\(outside) more had words outside the lexicon)")
        print("alone:            top 1 \(alone.first) (\(percent(alone.first))), top 3 \(alone.three) (\(percent(alone.three)))")
        print("with word before: top 1 \(context.first) (\(percent(context.first))), top 3 \(context.three) (\(percent(context.three)))")
        print(String(format: "decode with word before: median %.2f ms, p95 %.2f ms", median, p95))
    }
}
