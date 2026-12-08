import Foundation

/// Optional language features, from least to most memory.
public enum LanguageFeatureTier: Int, Comparable, Sendable {
    /// Only the system spelling service; no bundled word list, swipe, or tap learning.
    case minimal
    /// The bundled word list: touch-aware correction and English suggestions.
    case standard
    /// Also swipe typing.
    case full

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// Chooses which optional features fit. Apple does not publish a memory limit
/// for keyboard extensions, and a keyboard over its limit is terminated by the
/// system. The keyboard runs in its own process, so this protects the keyboard;
/// the app being typed into has its own separate allowance.
public enum MemoryBudget {
    /// Assumed limit when the system reports only current use. Measured
    /// keyboard limits have been higher; this errs low.
    public static let assumedLimit: UInt64 = 48 << 20
    /// Free memory to keep before loading the word list and swipe index
    /// (together about 1–2 MB, plus short-lived work while decoding).
    public static let fullHeadroom: UInt64 = 16 << 20
    public static let standardHeadroom: UInt64 = 8 << 20
    /// Devices below this much RAM skip swipe, since the system reclaims
    /// memory from background and extension processes sooner on them.
    public static let swipeMinimumPhysicalMemory: UInt64 = 3 << 30

    /// - Parameters:
    ///   - available: The system's report of memory this process may still use,
    ///     or nil/zero when unavailable.
    ///   - footprint: This process's current memory footprint, if known.
    ///   - physicalMemory: Device RAM, or zero if unknown.
    public static func tier(available: UInt64?, footprint: UInt64?, physicalMemory: UInt64) -> LanguageFeatureTier {
        let headroom: UInt64? = if let available, available > 0 {
            available
        } else if let footprint {
            assumedLimit > footprint ? assumedLimit - footprint : 0
        } else {
            nil
        }
        let measured: LanguageFeatureTier = switch headroom {
        case nil: .full
        case let value? where value >= fullHeadroom: .full
        case let value? where value >= standardHeadroom: .standard
        default: .minimal
        }
        guard physicalMemory == 0 || physicalMemory >= swipeMinimumPhysicalMemory else { return min(measured, .standard) }
        return measured
    }
}

/// One measurement of this process's memory, taken by the platform layer.
public struct MemoryReading: Equatable, Sendable {
    /// Memory the system says this process may still use; nil or zero when unknown.
    public var available: UInt64?
    /// This process's current footprint, if known.
    public var footprint: UInt64?
    /// Device RAM, or zero if unknown.
    public var physicalMemory: UInt64

    public init(available: UInt64?, footprint: UInt64?, physicalMemory: UInt64) {
        self.available = available; self.footprint = footprint; self.physicalMemory = physicalMemory
    }

    /// The limit iOS appears to apply to this process: what it uses plus what
    /// it may still use. Apple does not publish the number, and it differs by
    /// device and system version, so this is measured rather than assumed.
    public var measuredLimit: UInt64? {
        guard let available, available > 0, let footprint else { return nil }
        return available + footprint
    }

    /// Memory this process can still take before reaching its limit.
    public var headroom: UInt64? {
        if let available, available > 0 { return available }
        guard let footprint else { return nil }
        return MemoryBudget.assumedLimit > footprint ? MemoryBudget.assumedLimit - footprint : 0
    }

    public var tier: LanguageFeatureTier {
        MemoryBudget.tier(available: available, footprint: footprint, physicalMemory: physicalMemory)
    }

    /// A short line for the diagnostics menu. Contains only numbers.
    public var summary: String {
        func megabytes(_ bytes: UInt64) -> String { "\(Int((Double(bytes) / 1_048_576).rounded())) MB" }
        var parts: [String] = []
        if let footprint { parts.append("using \(megabytes(footprint))") }
        if let available, available > 0 { parts.append("\(megabytes(available)) free") }
        if let measuredLimit { parts.append("limit about \(megabytes(measuredLimit))") }
        return parts.isEmpty ? "Memory: not reported" : "Memory: " + parts.joined(separator: ", ")
    }
}

/// Optional features that take memory. Each is loaded only when the current
/// reading leaves enough room, and released first when the system warns.
public enum MemoryFeature: String, CaseIterable, Sendable {
    case wordList, wordPairs, emoji, swipe, dictation

    /// Free memory to keep before turning the feature on.
    public var headroom: UInt64 {
        switch self {
        case .wordList: MemoryBudget.standardHeadroom
        case .emoji: 10 << 20
        case .wordPairs: 12 << 20
        case .swipe: MemoryBudget.fullHeadroom
        case .dictation: 40 << 20
        }
    }

    /// Devices with less RAM than this skip the feature.
    public var minimumPhysicalMemory: UInt64 {
        switch self {
        case .wordList, .wordPairs, .emoji: 0
        case .swipe: MemoryBudget.swipeMinimumPhysicalMemory
        case .dictation: 5 << 30
        }
    }
}

extension MemoryBudget {
    /// Whether the feature fits right now. An unknown reading allows the
    /// light features and refuses dictation, which is too large to guess about.
    public static func allows(_ feature: MemoryFeature, reading: MemoryReading) -> Bool {
        if reading.physicalMemory > 0, reading.physicalMemory < feature.minimumPhysicalMemory { return false }
        guard let headroom = reading.headroom else { return feature != .dictation }
        return headroom >= feature.headroom
    }

    /// Whether this device has too little RAM for the feature however much is
    /// free, so the keyboard can say so once and for all instead of leaving a
    /// switch that looks on and does nothing.
    public static func deviceIsTooSmall(for feature: MemoryFeature, reading: MemoryReading) -> Bool {
        reading.physicalMemory > 0 && reading.physicalMemory < feature.minimumPhysicalMemory
    }
}
