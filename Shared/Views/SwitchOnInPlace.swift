import InglenookCore
import SwiftUI
#if os(iOS)
import UIKit
#endif

// What a tab shows when the source it needs is off or read only, from what the walk-through's
// answers already decide (`SetupAnswers.swift` in core). Never asked: the same choice the
// walk-through offers, in place, so there is no trip to Settings. Off by choice: a line, and
// nothing to tap. A tap here is the person's own switch, written by `setGrant` as Settings writes
// it, and iOS asks at that moment (rules 1 and 3). What a cloud brain may see is not touched.

private extension ConnectorID {
    /// "Calendars are off", the title every screen and test knows it by.
    var offTitle: String { self == .reminders ? "Reminders are off" : "Calendars are off" }
    var offSymbol: String { self == .reminders ? "checklist" : "calendar.badge.exclamationmark" }
    var things: String { self == .reminders ? "reminders" : "calendars" }
}

/// The choices that switch a source on, as rows: Read only, and Read and write, each with the
/// walk-through's line on what it means.
private struct SwitchOnChoices: View {
    @Environment(AppModel.self) private var model
    let id: ConnectorID
    @Binding var refused: Bool

    var body: some View {
        let manifest = ConnectorManifest.manifest(for: id)
        ForEach(manifest.accessChoices.filter { $0 > .off }, id: \.self) { level in
            ChoiceRow(title: manifest.label(for: level),
                      line: OnboardingStep.accessLine(level, reminders: id == .reminders,
                                                      grant: model.vault.policy.grant(for: id),
                                                      brains: model.vault.brainsInUse.map(\.kind))) {
                Task {
                    var grant = model.vault.policy.grant(for: id)
                    grant.access = level
                    await model.setGrant(grant, for: id)
                    refused = model.vault.policy.grant(for: id).access == .off
                }
            }
        }
    }
}

/// Said when iOS or macOS wouldn't let Inglenook read a source the person just chose.
struct SystemRefusedRows: View {
    @Environment(\.openURL) private var openURL
    let id: ConnectorID

    var body: some View {
        NoticeRow("This device isn't letting Inglenook read your \(id == .reminders ? "reminders" : "calendars"). Allow it in the Settings app, then choose again.",
                  kind: .problem)
        #if os(iOS)
        // A link the user taps: it opens Inglenook's page in the Settings app and sends nothing (rule 1).
        Button("Open the Settings app") {
            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
        }
        #endif
    }
}

/// Rows for a list whose source is off. Nothing while the source may be read.
struct SourceOffRows: View {
    @Environment(AppModel.self) private var model
    let id: ConnectorID
    /// Today has more to show than the calendar, so there a source off by choice is one line.
    var brief = false
    @State private var refused = false

    var body: some View {
        switch model.vault.whyOff(id) {
        case nil:
            EmptyView()
        case .chosen:
            if brief {
                Text(id.offTitle).foregroundStyle(Brand.inkMuted)
            } else {
                EmptyState(title: id.offTitle, systemImage: id.offSymbol, message: "You chose to leave them off.")
            }
        case .notAsked:
            EmptyState(title: id.offTitle, systemImage: id.offSymbol,
                       message: PrivacyLines.readLine(for: id, policy: model.vault.policy,
                                                         brains: model.vault.brainsInUse.map(\.kind)))
            SwitchOnChoices(id: id, refused: $refused)
            if refused { SystemRefusedRows(id: id) }
        }
    }
}

/// The same, as a card for the Board, which is not a list.
struct SourceOffCard: View {
    @Environment(AppModel.self) private var model
    let id: ConnectorID
    @State private var refused = false

    var body: some View {
        switch model.vault.whyOff(id) {
        case nil:
            EmptyView()
        case .chosen:
            EmptyState(title: id.offTitle, systemImage: id.offSymbol, message: "You chose to leave them off.")
        case .notAsked:
            VStack(alignment: .leading, spacing: 16) {
                EmptyState(title: id.offTitle, systemImage: id.offSymbol,
                           message: PrivacyLines.readLine(for: id, policy: model.vault.policy,
                                                         brains: model.vault.brainsInUse.map(\.kind)))
                VStack(alignment: .leading, spacing: 16) {
                    SwitchOnChoices(id: id, refused: $refused)
                        .frame(minHeight: 44)
                    if refused { SystemRefusedRows(id: id) }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Surface.card, in: RoundedRectangle(cornerRadius: 16))
            }
        }
    }
}

/// Rows for a screen that adds or changes something in a source Inglenook may not write to: what
/// is so, and the change in place. Where the person chose Read only in the walk-through and the
/// screen is only showing, `offers` is false and it says so without asking again.
struct AllowWritingRows: View {
    @Environment(AppModel.self) private var model
    let id: ConnectorID
    /// A form the person opened to add something always offers the change.
    var always = false
    @State private var refused = false

    var body: some View {
        let access = model.vault.policy.grant(for: id).access
        if access < .readWrite {
            Label(access == .off
                  ? "\(id.things.capitalized) are off in Inglenook, so nothing can be added here."
                  : "\(id.things.capitalized) are read only in Inglenook, so nothing can be added or \(id == .reminders ? "ticked off" : "changed") here.",
                  systemImage: "lock")
            if always || model.vault.whyReadOnly(id) != .chosen {
                Button(id == .reminders ? "Let Inglenook add and tick off reminders" : "Let Inglenook add and change events") {
                    Task {
                        var grant = model.vault.policy.grant(for: id)
                        grant.access = .readWrite
                        await model.setGrant(grant, for: id)
                        refused = model.vault.policy.grant(for: id).access == .off
                    }
                }
            }
            if refused { SystemRefusedRows(id: id) }
        }
    }
}

/// Whose each calendar or list is, picked from the names already given, so nobody types a name
/// twice. Shown in the walk-through once the source is on. Settings, People has the same choice.
struct WhoseSection: View {
    @Environment(AppModel.self) private var model
    let id: ConnectorID

    var body: some View {
        let names = model.familyNames
        let calendars = model.sources.calendars(for: id)
        if !names.isEmpty, !calendars.isEmpty {
            Section {
                ForEach(calendars) { calendar in
                    Picker(calendar.title, selection: Binding(
                        get: { model.vault.personTags[calendar.id] },
                        set: { model.setPerson($0, forCalendar: calendar.id) })) {
                        Text("Everyone").tag(String?.none)
                        ForEach(names, id: \.self) { Text($0).tag(String?.some($0)) }
                    }
                    // The value in the muted ink, as in Connections.
                    .tint(Brand.inkMuted)
                }
            } header: {
                SectionHeader(id == .reminders ? "Whose is each list?" : "Whose is each calendar?")
            } footer: {
                FooterText((id == .reminders
                            ? "A name puts the list's to-dos under that person in To do."
                            : "A name puts the calendar's events on that person's card on the Board, and in clashes.")
                           + " Only the name is kept, in Inglenook's vault on this device.")
            }
        }
    }
}
