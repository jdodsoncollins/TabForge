import Foundation
import KeyboardCore

/// The file that carries dictated text from the companion app to the
/// keyboard. The app writes it after the person reviews the text; the
/// keyboard reads it once. It sits beside the shared settings and is removed
/// by the app when it expires.
struct DictationHandoffFile: Sendable {
    let url: URL

    static func appGroup(in bundle: Bundle = .main) -> DictationHandoffFile? {
        SharedSettingsFile.appGroup(in: bundle).map { DictationHandoffFile(url: $0.sibling(DictationResult.fileName)) }
    }

    func read() -> DictationResult? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: DictationResult.maximumLength * 6 + 513) else { return nil }
        return DictationResult.decode(data)
    }

    /// Replaces the file in one step. Only the app calls this.
    func write(_ result: DictationResult) -> Bool {
        guard let data = result.encoded() else { return false }
        do {
            try data.write(to: url, options: [.atomic, .completeFileProtection])
            return true
        } catch {
            return false
        }
    }

    func remove() { try? FileManager.default.removeItem(at: url) }

    /// Removes text that was never collected, once it has expired.
    func removeIfExpired(at date: Date = Date()) {
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        if read()?.isExpired(at: date) ?? true { remove() }
    }
}
