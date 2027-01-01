import Foundation

// What Apple may be sent about Siri and Apple Intelligence, and how to turn it off (asked for by Michael, 1 Jan 2027).
// iOS lets no app read these settings, change them or open their page, so this is a list to work through by hand, and
// Inglenook never says that it has checked. The words follow Apple's own pages on Apple Intelligence and privacy and on
// Improve Siri & Apple Intelligence, read on 1 Jan 2027: look again when iOS changes.

public enum AppleSharing {
    /// One thing to do in Apple's Settings app.
    public struct Step: Identifiable, Sendable, Equatable {
        public let id: String
        public let title: String
        public let why: String
    }

    public static let title = "What Apple may be sent"
    public static let intro = "Apple's AI on this device works out its answers here, and your question isn't sent to Apple. Two settings of Apple's can share other things. You choose both, and turning them off changes nothing in Inglenook."
    public static let cannotSee = "iOS doesn't let Inglenook see or change these, so the ticks are only for you. They go when Inglenook closes."

    public static func steps(isMac: Bool) -> [Step] {
        let settings = isMac ? "System Settings" : "the Settings app"
        return [
            Step(id: "open", title: "Open \(settings), then Privacy & Security, then Analytics & Improvements",
                 why: "Both settings are on that page."),
            Step(id: "analytics", title: isMac ? "Turn off Share Mac Analytics" : "Turn off the one that shares this device's analytics",
                 why: (isMac ? "" : "It is at the top, such as Share iPhone Analytics. ")
                    + "With it on, Apple may collect general trends, some of them about what Apple Intelligence worked on, without saying who you are."),
            Step(id: "improve", title: "Turn off Improve Siri & Apple Intelligence",
                 why: "With it on, Apple may keep samples of what you ask Siri and dictate, and people may review some of them. It may be called Improve Siri & Dictation."),
            Step(id: "report", title: "Go back to Privacy & Security and look at Apple Intelligence Report",
                 why: "It lists what was sent to Apple's Private Cloud Compute, by any app. Apple says it doesn't keep or see those requests.")
        ]
    }
}
