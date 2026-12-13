#if os(iOS)
import ActivityKit
import Foundation

/// What the task timer's Live Activity is given. Here because Shared/Briefing is the one folder
/// the widget shares with the app (rule 11): no vault, no keys, no brain, no network.
///
/// `label` is already worded for outside the lock by `TaskTimer.label`: the to-do's title at
/// Titles, times and names, and "Timer" below that (rule 10). The activity has no buttons, so
/// nothing is written from the Lock Screen: a tap opens Inglenook.
struct TaskTimerAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var ends: Date
    }

    var label: String
    var started: Date
}
#endif
