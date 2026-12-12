#if os(iOS)
import AppIntents
import Foundation

/// The widget's tick on a check-in. Recorded without unlocking, through the ledger (rule 10).
/// It runs in Inglenook itself, not the widget, because only the app can clear its own
/// notifications. Inglenook isn't opened and the vault stays shut.
struct TickCheckInIntent: AppIntent {
    static let title: LocalizedStringResource = "Mark a check-in done"
    static let isDiscoverable = false
    static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed
    static var supportedModes: IntentModes { .background }
    static var allowedExecutionTargets: IntentExecutionTargets { .main }

    /// The check-in's random id and the day, as the widget read them.
    @Parameter(title: "Check-in")
    var checkIn: String
    @Parameter(title: "Day")
    var day: String

    init() {}

    init(checkIn: String, day: String) {
        self.checkIn = checkIn
        self.day = day
    }

    func perform() async throws -> some IntentResult {
        _ = await CheckInTick.record(checkInID: checkIn, day: day)
        return .result()
    }
}
#endif
