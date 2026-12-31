import Foundation

/// What of Inglenook can be put where on an iPhone or an iPad, and how: the guide in Notifications. Fixed words, with
/// nothing of the family's in them.
public struct OutsidePlaces: Sendable, Hashable, Identifiable {
    public struct Thing: Sendable, Hashable {
        /// As it is named there, so it can be found.
        public let name: String
        public let does: String
    }

    public let name: String
    public let things: [Thing]
    public let how: String
    public var id: String { name }

    /// The controls, in the order they are offered. The same four go in each of the places that take one.
    public static let controls = [
        Thing(name: "Talk to Inglenook", does: "Opens Inglenook and starts listening."),
        Thing(name: "Inglenook Capture", does: "Opens Capture, to read the dates in a letter or a picture."),
        Thing(name: "Inglenook: What's next", does: "Opens what is on now and what comes after."),
        Thing(name: "Inglenook: What to eat", does: "Opens a few dinners to choose from.")
    ]

    public static let all = places(hasActionButton: true)

    /// - Parameter hasActionButton: only an iPhone has one, so an iPad is told nothing of it.
    public static func places(hasActionButton: Bool) -> [OutsidePlaces] {
        let start = "In Control Centre, touch and hold, then Add a Control. On the Lock Screen, touch and hold, Customise, then tap one of the two buttons at the foot."
        let button = " For the Action button, go to the Settings app, Action Button, then Controls."
        let end = " Each one opens Inglenook, which asks for Face ID first if it has locked. None shows anything about your family or changes anything."
        return [OutsidePlaces(name: hasActionButton ? "Control Centre, Lock Screen and Action button" : "Control Centre and Lock Screen", things: controls,
                              how: start + (hasActionButton ? button : "") + end)] + others
    }

    private static let others = [
        OutsidePlaces(name: "Home Screen", things: [
            Thing(name: "Family briefing", does: "Today and what's next, for everyone or one person."),
            Thing(name: "Bills and renewals", does: "What is due next, and when. Never how much.")
        ], how: "Touch and hold the Home Screen, then Edit, Add Widget. They show no more than you choose in Notifications, under your face on Home."),
        OutsidePlaces(name: "Lock Screen widgets", things: [
            Thing(name: "Family briefing", does: "The date and the next event, as a rectangle, a line or a circle."),
            Thing(name: "Bills and renewals", does: "What is due next, as a rectangle.")
        ], how: "Touch and hold the Lock Screen, Customise, then tap under the time. They follow Notifications too, and iOS can hide them until it knows it's you."),
        OutsidePlaces(name: "Share sheet", things: [
            Thing(name: "Inglenook", does: "Hands over text, a link or up to three pictures for Capture to read.")
        ], how: "Tap Share in another app, then Inglenook. Capture has to be on in Settings, Connections.")
    ]
}
