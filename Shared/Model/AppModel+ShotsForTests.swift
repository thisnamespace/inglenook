#if DEBUG
import Foundation
import InglenookCore

// Launch arguments for screenshots of what no tap-free launch could reach: the lock screen, a form
// put back after a lock, and the consent sheet. UI test mode only, where the vault is a throwaway
// one in memory. None of this is in a release build.
extension AppModel {
    /// "-InglenookStartLocked": opens on the lock screen and stays there.
    static var startsLockedForTest: Bool {
        ProcessInfo.processInfo.arguments.contains("-InglenookStartLocked")
    }

    /// Runs once the tabs are on screen.
    /// - "-InglenookComeBack event" or "reminder": as after Face ID, with that form part-way
    ///   through when Inglenook locked. It goes through `restoreKeptPlace`, as an unlock does.
    /// - "-InglenookShowConsent": the sheet before the first send to a cloud brain. Use with
    ///   "-InglenookSeedCloudBrain -InglenookOpenTab Ask".
    func openForScreenshot() async {
        guard isUITest else { return }
        let arguments = ProcessInfo.processInfo.arguments
        // A sheet opened as the tabs appear is sometimes dropped.
        try? await Task.sleep(for: .seconds(0.7))
        if let flag = arguments.firstIndex(of: "-InglenookComeBack"), flag + 1 < arguments.count {
            let soon = Date().addingTimeInterval(26 * 60 * 60)
            let form: KeptForm = arguments[flag + 1] == "reminder"
                ? .reminder(KeptReminder(existingID: nil, person: "Ella", title: "Pack swimming kit", hasDue: true,
                                         hasTime: true, due: soon, repeats: .never, listID: ""))
                : .event(KeptEvent(existingID: nil, title: "Swimming gala", location: "Leisure centre",
                                   isAllDay: false, start: soon, end: soon.addingTimeInterval(60 * 60),
                                   person: "Ella", calendarID: ""))
            update { $0.keptPlace = KeptPlace(savedAt: Date(), form: form) }
            await restoreKeptPlace()
        }
        if arguments.contains("-InglenookShowConsent") {
            try? await requireConsent(from: .ask, settings: vault.brain)
        }
    }
}
#endif
