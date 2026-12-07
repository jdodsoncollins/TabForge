import Foundation

/// Stops a keyboard and the system from trading the same heights forever.
///
/// The keyboard asks its host for a height that includes the bottom safe-area
/// inset, and UIKit takes that inset from where the keyboard sits on screen.
/// If a height change moves the keyboard so that the inset changes, the
/// request changes with it, and the two can go round without end. Build 25
/// froze the Playground on a closed Duo this way: its host set the input
/// view's frame itself, which pushed a taller keyboard past the bottom of the
/// screen and took the inset away, about a thousand times a second.
///
/// That cause is fixed in the host. This is the backstop for the next one.
/// A host passes every request through `resolve`. A height that is asked for
/// a third time within `window` seconds, with other heights in between, means
/// the requests are going round. The settler then answers with the tallest
/// height in that round, where the keys keep their size, and goes on
/// answering with it until a height from outside the round is asked for or
/// the context (settings, host size) changes.
public struct HeightRequestSettler<Context: Equatable> {
    /// How close together repeated requests must be to count as a round.
    /// A person cannot open and close a panel this often.
    public static var window: TimeInterval { 1 }
    private static var memory: Int { 12 }

    private var recent: [(height: Double, time: TimeInterval)] = []
    private var held: (height: Double, round: Set<Double>)?
    private var context: Context?

    public init() {}

    /// Whether requests are being answered with a held height.
    public var isHolding: Bool { held != nil }

    /// Forgets earlier requests, for a keyboard that is shown again.
    public mutating func reset() {
        recent = []
        held = nil
        context = nil
    }

    /// The height the host should use for a request made at `time`, a
    /// monotonic clock in seconds.
    public mutating func resolve(_ height: Double, in context: Context, at time: TimeInterval) -> Double {
        if self.context != context {
            reset()
            self.context = context
        }
        if let held {
            if held.round.contains(height) { return held.height }
            self.held = nil
            recent = []
        }
        // Layout repeats an unchanged request many times; only changes count.
        guard recent.last?.height != height else { return height }
        recent.removeAll { time - $0.time > Self.window || time < $0.time }
        recent.append((height, time))
        if recent.count > Self.memory { recent.removeFirst(recent.count - Self.memory) }
        let earlier = recent.indices.filter { recent[$0].height == height }
        guard earlier.count >= 3, let first = earlier.first else { return height }
        let round = Set(recent[first...].map { $0.height })
        let tallest = round.max() ?? height
        held = (tallest, round)
        recent = []
        return tallest
    }
}
