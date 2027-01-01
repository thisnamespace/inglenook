import Foundation

/// Why Apple's model on this device gave nothing, in words that say what to do. Apple's own say "unsafe content" of a
/// shopping list, and the same words asked again get the same answer.
public enum OnDeviceStop: Error, Equatable, Sendable, LocalizedError {
    case tooLong, busy, declined

    /// Read from Apple's name for the error, since the type it comes in has changed between versions of iOS.
    public init(_ error: Error) {
        let name = String(describing: error).lowercased()
        self = if name.contains("contextwindow") || name.contains("contextsize") { .tooLong }
            else if name.contains("ratelimited") || name.contains("concurrentrequests") || name.contains("assetsunavailable") { .busy }
            else { .declined }
    }

    public var errorDescription: String? {
        switch self {
        case .tooLong: "That's too long for Apple's AI on this device. Ask about less at once, or choose another AI in Settings, AI."
        case .busy: "Apple's AI is busy just now. Try again in a moment."
        case .declined: "Apple's AI wouldn't answer that one, though nothing is wrong with what you asked. Say it another way, or choose another AI in Settings, AI."
        }
    }
}
