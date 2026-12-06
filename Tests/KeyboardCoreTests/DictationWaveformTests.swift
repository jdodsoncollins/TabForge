import Foundation
import Testing
@testable import KeyboardCore

struct DictationWaveformTests {
    private func rms(decibels: Float) -> Float { pow(10, decibels / 20) }

    @Test func mapsLoudnessOnADecibelScale() {
        #expect(DictationWaveform.level(rootMeanSquare: 0) == 0)
        #expect(DictationWaveform.level(rootMeanSquare: -0.5) == 0)
        #expect(DictationWaveform.level(rootMeanSquare: .nan) == 0)
        #expect(DictationWaveform.level(rootMeanSquare: .infinity) == 0)
        #expect(DictationWaveform.level(rootMeanSquare: rms(decibels: -70)) == 0)
        #expect(DictationWaveform.level(rootMeanSquare: rms(decibels: DictationWaveform.silence)) < 0.001)
        #expect(DictationWaveform.level(rootMeanSquare: 1) == 1)
        #expect(DictationWaveform.level(rootMeanSquare: rms(decibels: DictationWaveform.loud)) > 0.999)
        let middle = (DictationWaveform.silence + DictationWaveform.loud) / 2
        #expect(abs(DictationWaveform.level(rootMeanSquare: rms(decibels: middle)) - 0.5) < 0.001)
        // Quieter is always lower.
        let steps = stride(from: Float(-60), through: 0, by: 3).map { DictationWaveform.level(rootMeanSquare: rms(decibels: $0)) }
        #expect(zip(steps, steps.dropFirst()).allSatisfy { $0 <= $1 })
    }

    @Test func risesAtOnceAndFallsGradually() {
        var waveform = DictationWaveform(capacity: 8)
        waveform.push(1)
        #expect(waveform.levels == [1])
        waveform.push(0)
        waveform.push(0)
        #expect(waveform.levels.count == 3)
        #expect(waveform.levels[0] < waveform.levels[1] && waveform.levels[1] < waveform.levels[2])
        #expect(waveform.levels[0] > 0)
        waveform.push(0.9)
        #expect(waveform.levels[0] == 0.9)
        // A long silence settles to a flat line rather than a tiny tail.
        for _ in 0..<12 { waveform.push(0) }
        #expect(waveform.levels.first == 0)
    }

    @Test func keepsOnlyTheNewestReadingsWithinRange() {
        var waveform = DictationWaveform(capacity: 4)
        for level: Float in [0.2, 2, -1, .nan, 0.4, 0.6] { waveform.push(level) }
        #expect(waveform.levels.count == 4)
        #expect(waveform.levels.allSatisfy { $0 >= 0 && $0 <= 1 })
        #expect(waveform.levels[0] == 0.6)
        waveform.reset()
        #expect(waveform.levels.isEmpty)
        waveform.push(0.3)
        #expect(waveform.levels == [0.3])
        #expect(DictationWaveform(capacity: 0).capacity == 1)
    }
}
