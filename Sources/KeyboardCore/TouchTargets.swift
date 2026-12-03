import Foundation

/// Invisible touch-target resizing. A letter that is likely to come next
/// takes a few points of touch area from a neighbor that is unlikely. Keys
/// never move or change size on screen, and every key keeps most of its area.
public enum TouchTargetBias {
    /// The most a shared edge moves, in points.
    public static let maximumShift = 5.0
    /// The most a shared edge moves as a share of the key's width.
    public static let maximumShare = 0.14
    /// A letter with at least this share of the likelihood has full emphasis.
    static let fullShare = 0.25

    /// Each letter's emphasis from 0 to 1.
    public static func emphasis(_ weights: [Double]) -> [Double] {
        let total = weights.reduce(0, +)
        guard total > 0, weights.count == 26 else { return [Double](repeating: 0, count: 26) }
        return weights.map { min(1, max(0, $0 / total) / fullShare) }
    }

    /// How far the edge between two side-by-side keys moves. Positive moves
    /// it toward the right-hand key, enlarging the left-hand key's target.
    public static func boundaryShift(left: Double, right: Double, keyWidth: Double) -> Double {
        let limit = min(maximumShift, keyWidth * maximumShare)
        return max(-limit, min(limit, (left - right) * limit))
    }
}
