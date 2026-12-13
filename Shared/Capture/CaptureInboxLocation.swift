import Foundation

/// Where Capture's sealed inbox lives: the app group shared by Inglenook and its share extension.
/// Compiled into both, so it uses nothing but Foundation. Nil on the Mac, which has no share
/// extension yet, and wherever the app group is missing.
enum CaptureInboxLocation {
    static let appGroup = "group.com.thisnamespace.inglenook"

    static var root: URL? {
        #if os(iOS)
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)
        #else
        nil
        #endif
    }
}
