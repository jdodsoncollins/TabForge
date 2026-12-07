import Foundation

/// Whether the keyboard could read the settings file the companion app shares.
public enum SharedSettingsState: String, Sendable {
    /// This build has no shared folder configured.
    case notConfigured
    /// The folder is reachable but the app has not written settings yet.
    case noFile
    case readable
    /// The file exists but could not be read or understood.
    case unreadable

    public var summary: String {
        switch self {
        case .notConfigured: "Shared settings: not set up in this build"
        case .noFile: "Shared settings: nothing saved by the app yet"
        case .readable: "Shared settings: read from the app"
        case .unreadable: "Shared settings: could not be read"
        }
    }
}

/// A fixed step the keyboard can note about itself. Steps never carry typed
/// text, host names, or anything else from the document.
public enum ProbeStep: String, CaseIterable, Sendable {
    case loaded, appeared, disappeared, memoryWarning
    case wordListLoaded, wordListSkipped, wordPairsLoaded, wordPairsSkipped
    case swipeLoaded, swipeSkipped, emojiLoaded, emojiSkipped
    case sharedSettingsRead, sharedSettingsMissing, sharedSettingsUnreadable
    case fullAccessOn, fullAccessOff
    case openedApp, openAppFailed
    case dictationInserted, dictationExpired, dictationSkipped
    case pasted, pasteEmpty, wordsSaved, wordsSaveFailed
    /// iOS has left the request for its names and text shortcuts unanswered
    /// for two seconds. Corrections that need the word list wait for it. New
    /// steps go last: `code` is a position in this list.
    case lexiconUnanswered

    /// A stable single character pair for compact reports.
    var code: String {
        let index = Self.allCases.firstIndex(of: self) ?? 0
        return String(index, radix: 36)
    }
}

/// The most recent steps, with the keyboard's memory footprint at each. Kept
/// in memory only, in the keyboard's own process, and bounded.
public struct ProbeLog: Equatable, Sendable {
    public struct Entry: Equatable, Sendable {
        public var step: ProbeStep
        /// Seconds since the log started.
        public var seconds: Int
        public var footprintMB: Int?
    }

    public static let capacity = 200
    public private(set) var entries: [Entry] = []
    private let start: Date

    public init(start: Date = Date()) { self.start = start }

    public mutating func note(_ step: ProbeStep, footprint: UInt64? = nil, at date: Date = Date()) {
        if entries.count >= Self.capacity { entries.removeFirst(entries.count - Self.capacity + 1) }
        entries.append(Entry(step: step, seconds: max(0, Int(date.timeIntervalSince(start))),
                             footprintMB: footprint.map { Int($0 >> 20) }))
    }

    public var lines: [String] {
        entries.map { entry in
            "+\(entry.seconds)s \(entry.step.rawValue)" + (entry.footprintMB.map { " \($0) MB" } ?? "")
        }
    }

    /// The last few steps in a compact form for a report link.
    func compact(limit: Int = 24) -> String {
        entries.suffix(limit).map { "\($0.step.code).\($0.footprintMB ?? 0)" }.joined(separator: "-")
    }

    static func entries(fromCompact text: String) -> [Entry] {
        text.split(separator: "-").prefix(64).compactMap { item in
            let parts = item.split(separator: ".")
            guard parts.count == 2, let index = Int(parts[0], radix: 36), ProbeStep.allCases.indices.contains(index),
                  let megabytes = Int(parts[1]), (0...4096).contains(megabytes) else { return nil }
            return Entry(step: ProbeStep.allCases[index], seconds: 0, footprintMB: megabytes == 0 ? nil : megabytes)
        }
    }
}

/// What the keyboard measured about the device it runs on. It answers the
/// questions simulators cannot: whether shared settings are readable without
/// Full Access, how much memory iOS allows, and whether the keyboard can open
/// its app. It holds numbers and fixed words only, never typed text.
public struct DeviceCheckReport: Equatable, Sendable {
    public var fullAccess: Bool
    public var sharedSettings: SharedSettingsState
    public var limitMB: Int?
    public var footprintMB: Int?
    public var freeMB: Int?
    public var physicalMemoryMB: Int
    /// Whether key click sounds are turned on in TabForge's settings.
    public var keyClicks: Bool
    public var build: String
    public var system: String
    public var recentSteps: [ProbeLog.Entry]

    public init(
        fullAccess: Bool, sharedSettings: SharedSettingsState, reading: MemoryReading, keyClicks: Bool,
        build: String, system: String, log: ProbeLog = ProbeLog()
    ) {
        func megabytes(_ bytes: UInt64?) -> Int? { bytes.map { Int($0 >> 20) } }
        self.fullAccess = fullAccess
        self.sharedSettings = sharedSettings
        limitMB = megabytes(reading.measuredLimit)
        footprintMB = megabytes(reading.footprint)
        freeMB = megabytes(reading.available.flatMap { $0 > 0 ? $0 : nil })
        physicalMemoryMB = megabytes(reading.physicalMemory) ?? 0
        self.keyClicks = keyClicks
        self.build = Self.safe(build, limit: 16)
        self.system = Self.safe(system, limit: 16)
        recentSteps = ProbeLog.entries(fromCompact: log.compact())
    }

    private static func safe(_ text: String, limit: Int) -> String {
        String(text.filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "(" || $0 == ")" || $0 == " ") }.prefix(limit))
    }

    /// Plain sentences for the diagnostics screen and for typing into a note.
    public var lines: [String] {
        var lines = [
            "TabForge \(build) on iOS \(system)",
            "Full Access: \(fullAccess ? "on" : "off")",
            sharedSettings.summary + (fullAccess ? "" : " without Full Access"),
        ]
        var memory: [String] = []
        if let footprintMB { memory.append("using \(footprintMB) MB") }
        if let freeMB { memory.append("\(freeMB) MB free") }
        if let limitMB { memory.append("limit about \(limitMB) MB") }
        lines.append("Keyboard memory: " + (memory.isEmpty ? "not reported" : memory.joined(separator: ", ")))
        if physicalMemoryMB > 0 { lines.append("Device memory: \(physicalMemoryMB) MB") }
        lines.append("Key click setting: \(keyClicks ? "on" : "off")")
        return lines
    }

    var queryItems: [URLQueryItem] {
        var items = [
            URLQueryItem(name: "v", value: "1"),
            URLQueryItem(name: "fa", value: fullAccess ? "1" : "0"),
            URLQueryItem(name: "shared", value: sharedSettings.rawValue),
            URLQueryItem(name: "ram", value: String(physicalMemoryMB)),
            URLQueryItem(name: "clicks", value: keyClicks ? "1" : "0"),
            URLQueryItem(name: "build", value: build),
            URLQueryItem(name: "os", value: system),
        ]
        if let limitMB { items.append(URLQueryItem(name: "limit", value: String(limitMB))) }
        if let footprintMB { items.append(URLQueryItem(name: "used", value: String(footprintMB))) }
        if let freeMB { items.append(URLQueryItem(name: "free", value: String(freeMB))) }
        if !recentSteps.isEmpty {
            let compact = recentSteps.map { "\($0.step.code).\($0.footprintMB ?? 0)" }.joined(separator: "-")
            items.append(URLQueryItem(name: "log", value: compact))
        }
        return items
    }

    init?(queryItems: [URLQueryItem]) {
        var values: [String: String] = [:]
        for item in queryItems { values[item.name] = item.value }
        guard values["v"] == "1", let shared = values["shared"].flatMap(SharedSettingsState.init(rawValue:)) else { return nil }
        func megabytes(_ name: String) -> Int? {
            values[name].flatMap(Int.init).flatMap { (0...1_048_576).contains($0) ? $0 : nil }
        }
        fullAccess = values["fa"] == "1"
        sharedSettings = shared
        limitMB = megabytes("limit")
        footprintMB = megabytes("used")
        freeMB = megabytes("free")
        physicalMemoryMB = megabytes("ram") ?? 0
        keyClicks = values["clicks"] == "1"
        build = Self.safe(values["build"] ?? "", limit: 16)
        system = Self.safe(values["os"] ?? "", limit: 16)
        recentSteps = ProbeLog.entries(fromCompact: values["log"] ?? "")
    }
}

/// Links the keyboard uses to open its companion app. They carry settings
/// routes, a random request number, or measurements; never typed text.
public enum TabForgeLink: Equatable, Sendable {
    case settings
    case fullAccess
    case words
    case dictate(UUID)
    case checks(DeviceCheckReport)

    public static let scheme = "tabforge"

    public init?(url: URL) {
        guard url.scheme == Self.scheme, let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        let items = components.queryItems ?? []
        switch components.host {
        case "settings": self = .settings
        case "full-access": self = .fullAccess
        case "words": self = .words
        case "dictate":
            guard let id = items.first(where: { $0.name == "request" })?.value.flatMap(UUID.init(uuidString:)) else { return nil }
            self = .dictate(id)
        case "checks":
            guard let report = DeviceCheckReport(queryItems: items) else { return nil }
            self = .checks(report)
        default: return nil
        }
    }

    public var url: URL {
        var components = URLComponents()
        components.scheme = Self.scheme
        switch self {
        case .settings: components.host = "settings"
        case .fullAccess: components.host = "full-access"
        case .words: components.host = "words"
        case .dictate(let id):
            components.host = "dictate"
            components.queryItems = [URLQueryItem(name: "request", value: id.uuidString)]
        case .checks(let report):
            components.host = "checks"
            components.queryItems = report.queryItems
        }
        return components.url ?? URL(string: "tabforge://settings")!
    }
}
