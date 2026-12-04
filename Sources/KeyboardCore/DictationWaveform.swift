import Foundation

/// The loudness readings drawn while the keyboard listens, newest first.
///
/// Holds one number from 0 to 1 per short slice of sound: how loud it was,
/// never the sound itself. The keyboard clears it when listening ends.
public struct DictationWaveform: Equatable, Sendable {
    /// Quieter than this draws nothing: room noise stays a flat line.
    public static let silence: Float = -55
    /// This loud and louder fills the strip. Ordinary speech near a phone
    /// peaks a little below it.
    public static let loud: Float = -12

    public let capacity: Int
    public private(set) var levels: [Float] = []
    private var held: Float = 0

    public init(capacity: Int) { self.capacity = max(1, capacity) }

    /// Maps the root mean square of samples scaled to -1...1 onto 0...1 on a
    /// decibel scale, so quiet speech still moves the line.
    public static func level(rootMeanSquare value: Float) -> Float {
        guard value.isFinite, value > 0 else { return 0 }
        let decibels = 20 * log10(value)
        return min(1, max(0, (decibels - silence) / (loud - silence)))
    }

    /// Adds one reading. A louder reading shows at once and a quieter one
    /// falls back over a few readings, so speech draws as shapes, not flicker.
    public mutating func push(_ level: Float) {
        let clamped = level.isFinite ? min(1, max(0, level)) : 0
        held = max(clamped, held * 0.55)
        if held < 0.01 { held = 0 }
        levels.insert(held, at: 0)
        if levels.count > capacity { levels.removeLast(levels.count - capacity) }
    }

    public mutating func reset() {
        levels.removeAll(keepingCapacity: true)
        held = 0
    }
}
