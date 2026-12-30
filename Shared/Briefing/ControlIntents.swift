#if os(iOS)
import AppIntents
import Observation

// The controls for Control Centre, the Lock Screen and the Action button (22 Dec 2026). Each one only opens Inglenook at a
// place. iOS brings the app forward, so whoever tapped has unlocked the phone, and Inglenook then asks for Face ID as it
// always does. Nothing is read, shown or changed before that (rule 10): this file is built into the widget too, and all it
// holds is which place was asked for (rule 11).

/// Where a control opens Inglenook. The names are the controls' own, so they say nothing about the family.
enum ControlPlace: String, AppEnum {
    case talk, capture, next, eat

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Place"
    static let caseDisplayRepresentations: [ControlPlace: DisplayRepresentation] = [
        .talk: "Talk to Inglenook",
        .capture: "Capture",
        .next: "What's next",
        .eat: "What shall we eat?"
    ]
}

/// Opens Inglenook at a place. It is built into the app and the widget, as iOS needs to open the app from a control, and it
/// runs in the app alone.
struct OpenAtPlaceIntent: OpenIntent {
    static let title: LocalizedStringResource = "Open Inglenook"
    // Only the controls use it. Shortcuts has actions of its own (`InglenookIntents.swift`).
    static let isDiscoverable = false
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    static var allowedExecutionTargets: IntentExecutionTargets { .main }

    @Parameter(title: "Place")
    var target: ControlPlace

    init() {}

    init(_ place: ControlPlace) {
        target = place
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        ControlDoor.shared.wanted = target
        return .result()
    }
}

/// The place a control asked for, until Inglenook is unlocked. In memory only, and never written anywhere.
@MainActor
@Observable
final class ControlDoor {
    static let shared = ControlDoor()
    var wanted: ControlPlace?
}
#endif
