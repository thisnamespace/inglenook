import Foundation

// What the watch and the phone say to each other, over Apple's WatchConnectivity. Built into the watch app as well as
// InglenookCore, so Foundation alone: see the top of `WatchPage.swift`.

/// Something the watch asks of the phone. The phone checks each one as it would a stranger's (`WatchRules`).
public enum WatchAsk: Codable, Sendable, Equatable {
    /// The day as it is now.
    case page
    /// Done on a check-in: the ledger's own line, and nothing more.
    case done(checkIn: String, day: String, at: Date)
    /// A button on the phone's own notification, pressed on the wrist, that has to wait for Face ID on the phone.
    case press(WatchButton, checkIn: String, day: String, at: Date)
    /// Everything ticked off the shopping list that the phone hasn't taken in.
    case ticks([WatchTick])
    case question(String)
    /// Words for Capture.
    case keep(String)

    /// The most a question or a note may hold.
    public static let mostCharacters = 500

    /// True for what may wait in watchOS's queue until the phone is near: random ids, days and times. Words never
    /// wait, since the queue isn't sealed.
    public var mayWait: Bool {
        switch self {
        case .done, .ticks: true
        case .page, .press, .question, .keep: false
        }
    }
}

/// The buttons on a check-in's notification that open Inglenook on the phone. With the watch app there, watchOS gives
/// them to it when they are pressed on the wrist.
public enum WatchButton: String, Codable, Sendable, CaseIterable {
    case done, later, skip

    /// The phone's own identifier for the button (`CheckInScheduler.Action`).
    public var action: String { "inglenook.checkin." + rawValue }

    public init?(action: String) {
        guard let button = Self.allCases.first(where: { $0.action == action }) else { return nil }
        self = button
    }
}

/// The phone's answer.
public struct WatchReply: Codable, Sendable, Equatable {
    public static let away = "Your iPhone isn't near, so nothing was sent or kept."
    public static let onYourPhone = "It'll be on your phone. Open Inglenook there to see it."
    public static let finishOnYourPhone = "Open Inglenook on your iPhone to finish this."

    /// To show, when there is something to say.
    public var words: String?
    /// The phone says it may be said aloud too.
    public var aloud: Bool
    public var page: WatchPage?

    public init(words: String? = nil, aloud: Bool = false, page: WatchPage? = nil) {
        self.words = words
        self.aloud = aloud
        self.page = page
    }
}

public enum WatchTalk {
    /// The one key in what is handed to WatchConnectivity.
    public static let key = "inglenook"

    public static func encode(_ value: some Encodable) -> Data? { try? JSONEncoder().encode(value) }

    public static func decode<T: Decodable>(_ type: T.Type, from data: Data) -> T? { try? JSONDecoder().decode(type, from: data) }
}
