import InglenookCore
import SwiftUI
#if os(iOS)
import UIKit
#endif

// What a tab shows when the source it needs is off or read only, from what the answers already given
// decide (`SetupAnswers.swift` in core). Never asked: one short line that opens the list of what Inglenook
// may use, to tick and switch on together (`ConnectSeveralView`). Off by choice: a line that
// opens the source's screen in Settings, and asks nothing. Ask offers the choice in place, since the person
// has just asked for what the source holds. A tap on a choice there is the person's
// own switch, written by `setGrant` as Settings writes it, and iOS asks at that moment (rules 1
// and 3). What a cloud brain may see is not touched.

private extension ConnectorID {
    /// "Calendars are off", the title every screen and test knows it by.
    var offTitle: String { self == .reminders ? "Reminders are off" : "Calendars are off" }
    var offSymbol: String { self == .reminders ? "checklist" : "calendar.badge.exclamationmark" }
    var things: String { self == .reminders ? "reminders" : "calendars" }
}

/// The choices that switch a source on, as rows: Read only, and Read and write, each with the
/// line on what it means.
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

/// Said when iOS or macOS wouldn't let Inglenook read a source the person just chose, or one that is on. While that is
/// being checked, just after a launch, it says only that.
struct SystemRefusedRows: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    let id: ConnectorID
    /// True after a choice was refused, so it has to be made again. False where the source is on
    /// in Inglenook and the permission has since been taken away.
    var chooseAgain = true

    private var isChecking: Bool {
        !chooseAgain && (id == .reminders ? model.reminderAccess : model.calendarAccess).answer == .checking
    }

    var body: some View {
        if isChecking {
            Text("Reading your \(id.things)").foregroundStyle(Brand.inkMuted)
        } else {
            refused
        }
    }

    @ViewBuilder private var refused: some View {
        NoticeRow("This device isn't letting Inglenook read your \(id.things). Allow it in the Settings app\(chooseAgain ? ", then choose again" : " to see them here").",
                  kind: .problem)
        #if os(iOS)
        // A link the user taps: it opens Inglenook's page in the Settings app and sends nothing (rule 1).
        Button("Open the Settings app") {
            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
        }
        #endif
    }
}

/// Opens the source's own screen in Settings, Connections, from a note that says it is off or
/// read only by choice. The note doesn't ask again; this is the way to change it, one tap away.
struct SourceSettingsLink<Label: View>: View {
    let id: ConnectorID
    @ViewBuilder var label: Label

    var body: some View {
        NavigationLink {
            ConnectorView(manifest: ConnectorManifest.manifest(for: id))
        } label: {
            label
        }
        .accessibilityHint("Opens \(ConnectorManifest.manifest(for: id).name) in Settings")
    }
}

extension SourceSettingsLink where Label == Text {
    init(id: ConnectorID) {
        self.init(id: id) { Text("Change in Settings") }
    }
}

/// Rows for a list whose source is off. Nothing while the source may be read.
struct SourceOffRows: View {
    @Environment(AppModel.self) private var model
    let id: ConnectorID
    /// Today has more to show than the calendar, so there a source off by choice is one line.
    var brief = false

    /// The way to the list of ticks, wherever a source nobody has been asked about is missing.
    static let tickTitle = "Tick what Inglenook may use"

    var body: some View {
        switch model.vault.whyOff(id) {
        case nil:
            EmptyView()
        case .chosen:
            if brief {
                // The line is the link, so the way back is where it says they are off.
                SourceSettingsLink(id: id) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(id.offTitle)
                        Text("Change in Settings").font(.footnote).foregroundStyle(Brand.inkMuted)
                    }
                }
            } else {
                EmptyState(title: id.offTitle, systemImage: id.offSymbol, message: "You chose to leave them off.")
                SourceSettingsLink(id: id)
            }
        case .notAsked:
            NavigationLink { ConnectSeveralView() } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Self.tickTitle).foregroundStyle(Color.primary)
                    Text(id.offTitle).font(.footnote).foregroundStyle(Brand.inkMuted)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityIdentifier("tick-what-it-may-use")
        }
    }
}

/// The same, as a card for the Board, which is not a list.
struct SourceOffCard: View {
    @Environment(AppModel.self) private var model
    let id: ConnectorID

    var body: some View {
        switch model.vault.whyOff(id) {
        case nil:
            EmptyView()
        case .chosen:
            VStack(alignment: .leading, spacing: 16) {
                EmptyState(title: id.offTitle, systemImage: id.offSymbol, message: "You chose to leave them off.")
                SourceSettingsLink(id: id) {
                    // Full-contrast words with a chevron, as a list's link row has: the Board is not a list.
                    HStack(spacing: 12) {
                        Text("Change in Settings").foregroundStyle(Color.primary)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.forward")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Brand.inkMuted)
                            .accessibilityHidden(true)
                    }
                    .padding(16)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .background(Surface.card, in: RoundedRectangle(cornerRadius: 16))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        case .notAsked:
            NavigationLink { ConnectSeveralView() } label: {
                HomeDoorLabel(title: SourceOffRows.tickTitle, line: id.offTitle, systemImage: "checklist.checked")
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("tick-what-it-may-use")
        }
    }
}

/// Rows for Ask when a source it would answer from is off: Inglenook's own line on what Ask can't
/// see, never the brain's, then the way to switch it on. Under the empty state it asks only when
/// the set-up never did, as the other tabs do. Under an answer about the week, the person has
/// just asked for what the source holds, so the choice is offered there whatever they chose before,
/// as a form they opened to add something offers it. Nothing while the source may be read.
struct AskSourceOffRows: View {
    @Environment(AppModel.self) private var model
    let id: ConnectorID
    /// True under an answer, false under Ask's empty state.
    var underAnswer = false
    @State private var refused = false

    var body: some View {
        if let why = model.vault.whyOff(id) {
            Label(line, systemImage: id.offSymbol)
            if underAnswer || why == .notAsked {
                SwitchOnChoices(id: id, refused: $refused)
                if refused { SystemRefusedRows(id: id) }
            } else {
                // Off by choice: it isn't asked again here, and Settings is one tap away.
                SourceSettingsLink(id: id)
            }
        }
    }

    private var line: String {
        switch (id, underAnswer) {
        case (.reminders, false): "Reminders are off, so Inglenook can't see what's to do."
        case (_, false): "Calendars are off, so Inglenook can't see what's on."
        default: "\(id.offTitle), so this answer couldn't see them."
        }
    }
}

/// Rows for a screen that adds or changes something in a source Inglenook may not write to: what
/// is so, and the change in place. Where the person chose Read only and the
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
                  : "\(id.things.capitalized) are set to Read only in Inglenook, so nothing can be added or \(id == .reminders ? "ticked off" : "changed") here.",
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
            } else {
                // Read only by choice: it isn't asked again here, and Settings is one tap away.
                SourceSettingsLink(id: id)
            }
            if refused { SystemRefusedRows(id: id) }
        }
    }
}
