import UIKit

/// Opens the TabForge app from the keyboard.
///
/// iOS gives a keyboard extension no supported way to open a URL:
/// `extensionContext.open` does nothing in a keyboard. The extension process
/// still has an application object at the end of its responder chain whose
/// `open(_:options:completionHandler:)` works. That method is marked
/// unavailable to extensions at compile time, so it is reached through the
/// Objective-C runtime. Apple does not document this, so every caller treats a
/// false result, or an app that never opens, as normal and tells the person to
/// open TabForge themselves.
///
/// Adapted from Hex's `ContainingAppOpener` (github.com/anomalyco/hex,
/// MIT License, Copyright (c) 2026 Christopher Langton). See
/// THIRD_PARTY_NOTICES.md.
@MainActor
enum ContainingAppOpener {
    private typealias OpenFunction = @convention(c) (AnyObject, Selector, NSURL, NSDictionary, AnyObject?) -> Void

    /// Returns false when no application object could be asked.
    @discardableResult
    static func open(_ url: URL, from responder: UIResponder) -> Bool {
        let selector = NSSelectorFromString("openURL:options:completionHandler:")
        var current: UIResponder? = responder
        while let candidate = current {
            if candidate.isKind(of: UIApplication.self), candidate.responds(to: selector) {
                let function = unsafeBitCast(candidate.method(for: selector), to: OpenFunction.self)
                function(candidate, selector, url as NSURL, NSDictionary(), nil)
                return true
            }
            current = candidate.next
        }
        return false
    }
}
