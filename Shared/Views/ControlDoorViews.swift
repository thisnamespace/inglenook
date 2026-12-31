import InglenookCore
import SwiftUI

// Where the controls lead once Inglenook is unlocked (`ControlIntents.swift`): the same doors Siri and a tap on Home use.

/// On the home screen, which holds the sheets.
struct OpensFromControls: ViewModifier {
    @Environment(AppModel.self) private var model
    let door: HomeDoor
    @State private var captureOff = false

    func body(content: Content) -> some View {
        content
            #if os(iOS)
            .onChange(of: wanted, initial: true) { _, place in
                // Looked at again: a form put back after a lock may have opened in the same moment.
                guard let place, mayOpen(place) else { return }
                ControlDoor.shared.wanted = nil
                open(place)
            }
            #endif
            #if os(iOS) && DEBUG
            // A UI test can't press a control, so "-InglenookControl capture" stands in for one.
            .onAppear { if let place = Self.takeAsked() { ControlDoor.shared.wanted = place } }
            #endif
            .alert("Capture is off", isPresented: $captureOff) {
                Button("OK") {}
            } message: {
                Text("To use it, turn on Capture in Settings, Connections.")
            }
    }

    #if os(iOS)
    /// What a control asked for, once no form put back after a lock is in front of it.
    private var wanted: ControlPlace? { ControlDoor.shared.wanted.flatMap { mayOpen($0) ? $0 : nil } }

    /// Talking opens nothing, so it never waits.
    private func mayOpen(_ place: ControlPlace) -> Bool { place == .talk || model.sheetTurns.mayOpen(.asked) }

    private func show(_ sheet: HomeSheet) {
        model.sheetTurns.take(.asked)
        door.sheet = sheet
    }

    private func open(_ place: ControlPlace) {
        switch place {
        case .talk: IntentInbox.shared.startTalking = true
        case .capture:
            if model.captureOn { show(.capture) } else { captureOff = true }
        case .next:
            // With calendars off there is nothing to say of what is next, and Home says how to put that right.
            if model.vault.policy.allows(.read, on: .calendar), !model.systemRefusesCalendars { show(.now) } else { door.sheet = nil }
        case .eat: show(.whatToEat)
        }
    }

    #if DEBUG
    private static var taken = false

    private static func takeAsked() -> ControlPlace? {
        let arguments = ProcessInfo.processInfo.arguments
        guard !taken, arguments.contains("-InglenookUITestMode"), let flag = arguments.firstIndex(of: "-InglenookControl"), flag + 1 < arguments.count else { return nil }
        taken = true
        return ControlPlace(rawValue: arguments[flag + 1])
    }
    #endif
    #endif
}

/// What can be put where, in Notifications: the widgets, the controls, Siri and the share sheet.
struct OutsidePlacesView: View {
    var body: some View {
        Form {
            ForEach(OutsidePlaces.places(hasActionButton: AppModel.familyDeviceKind == "iPhone")) { place in
                Section {
                    ForEach(place.things, id: \.name) { thing in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(thing.name)
                            Text(thing.does).font(.footnote).foregroundStyle(Brand.inkMuted)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityElement(children: .combine)
                    }
                } header: {
                    SectionHeader(place.name)
                } footer: {
                    FooterText(place.how)
                }
                .lookRows()
            }
        }
        .pushedTitle("Where to put Inglenook")
        .lookPage()
    }
}
