import InglenookCore
import SwiftUI

// Steps together (Michael's decision, 30 Dec 2026): each adult's steps today against their own goal, on Family aims
// and its card on home. In the family's own order, never by steps. No ranking, no winner and no streak, and nothing
// about someone who hasn't shared. Your own is there with nothing switched on but steps.

/// One adult: their name, "6,200 of 8,000" and a bar, and for anyone but you when it was last heard.
struct StepsRowView: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let row: StepsRow

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
            layout {
                Text(row.name).foregroundStyle(Color.primary).frame(maxWidth: .infinity, alignment: .leading)
                Text(StepsWords.count(row.steps)).monospacedDigit().foregroundStyle(Color.primary)
            }
            if let fraction = row.fraction { StarBar(fraction: fraction) }
            if row.hasReached {
                Label { Text(StepsWords.reached) } icon: { Image(systemName: "leaf").foregroundStyle(Brand.tileInk) }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.primary)
            }
            if let under = StepsWords.under(row, calendar: .current) {
                Text(under).font(.footnote).foregroundStyle(Brand.inkMuted)
            }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("steps-row")
    }
}

/// Family aims, Steps today: yours, and each adult's who shares theirs with you.
struct StepsTodaySection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        #if os(iOS)
        if model.planPerson != nil {
            let rows = model.stepsRows()
            Section {
                ForEach(rows) { StepsRowView(row: $0) }
                if model.numbersHidden {
                    NoticeRow("Your health numbers are out of sight, and nobody's steps are shown.")
                } else if !model.stepsOn {
                    SourceSettingsLink(id: .healthSteps) { Text("Switch on steps to see yours") }
                } else if rows.isEmpty {
                    Text(MovementWords.noSteps).foregroundStyle(Brand.inkMuted)
                }
                if model.stepsOn { NavigationLink("Your goal and your week") { MovementView() } }
                if !model.stepsAdults.isEmpty { NavigationLink("Share steps") { StepsTogetherView() } }
            } header: {
                SectionHeader("Steps today")
            } footer: {
                if !model.stepsAdults.isEmpty, model.stepsHome == .notLinked { FooterText(StepsHome.needsHome) }
            }
            .lookRows()
        }
        #endif
    }
}

/// Whom you share your steps with, one switch for each adult, and whether you see theirs. All off to start with.
struct StepsTogetherView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let kept = model.vault.stepsTogether
        Form {
            if model.stepsAdults.isEmpty {
                Section { NoticeRow("Steps are shared between adults in the same family. Join one in Settings, Family first.") }.lookRows()
            } else {
                if let notice = model.stepsHome.notice {
                    Section {
                        NoticeRow(notice, kind: .warning)
                            .accessibilityIdentifier("steps-needs-home")
                        if HomeLink.isShown {
                            NavigationLink(model.stepsHome == .notLinked ? "Link this phone to your home" : "Open your home") { HomeLinkView() }
                        }
                    }
                    .lookRows()
                }

                Section {
                    ForEach(model.stepsAdults) { adult in
                        Toggle("Share my steps with \(adult.name)", isOn: Binding(
                            get: { kept.sharingWith.contains(adult.id) }, set: { on in model.setStepsShared(with: adult.id, on) }))
                        if kept.sharingWith.contains(adult.id) {
                            Toggle("Tell \(adult.name) how many days I reached my goal this week", isOn: Binding(
                                get: { kept.sharingDaysWith.contains(adult.id) }, set: { on in model.setStepDaysShared(with: adult.id, on) }))
                        }
                    }
                    if !kept.sharingWith.isEmpty, !model.stepsOn {
                        SourceSettingsLink(id: .healthSteps) { Text("Steps are off. Switch them on for this to work") }
                    }
                } header: {
                    SectionHeader("What you share")
                } footer: {
                    FooterText("Your steps today and your goal, and nothing else from Apple Health. Switching it off tells their phone to delete it, the next time it asks your home. It goes at midnight in any case.")
                }
                .lookRows()

                Section {
                    Toggle("Show steps shared with me", isOn: Binding(get: { kept.receives }, set: { on in model.setReceivesSteps(on) }))
                } footer: {
                    FooterText("Nobody is told whether you share, or whether you look.")
                }
                .lookRows()

                Section {
                    HowThisWorksLink(paragraphs: [
                        "Your steps go through your home, and no other way, so both phones need to be linked to it. They go sealed, so only the phone you chose can open them. Your home can't open them, and throws them away at midnight.",
                        "They never go through iCloud, or straight from one phone to the other.",
                        "It happens while Inglenook is open and unlocked. Apple Health can't be read while a phone is locked, so each figure says when it was read.",
                        "What someone shares with you is kept on this phone until midnight. It is listed in Settings, What Inglenook knows, where you can clear it. It is never on the Board, a widget, a notification or another of your devices, and no AI sees it."
                    ])
                }
                .lookRows()
            }
        }
        .pushedTitle("Share steps")
        .lookPage()
    }
}

/// What Inglenook knows: what others shared today, until midnight, and whom you share with (rule 6).
struct StepsKnownSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let kept = model.vault.stepsTogether
        if kept != .off {
            let rows = model.stepsRows().filter { !$0.isYou }
            Section {
                ForEach(rows) { row in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(StepsWords.listing(row, calendar: .current))
                        if let under = StepsWords.under(row, calendar: .current) { Text(under).font(.footnote).foregroundStyle(Brand.inkMuted) }
                    }
                    .accessibilityElement(children: .combine)
                }
                if !kept.heard.isEmpty {
                    // Kept all the same, so it is listed and can be cleared.
                    if rows.isEmpty { Text("Someone's steps today, out of sight here") }
                    Button("Clear", role: .destructive) { model.update { $0.stepsTogether.clearHeard() } }
                        .accessibilityHint("Deletes what others shared with you today")
                        .accessibilityIdentifier("steps-clear")
                }
                let names = model.stepsAdults.filter { kept.sharingWith.contains($0.id) }.map(\.name)
                if !names.isEmpty { Text("You share yours with \(Recipients.list(names))") }
                if kept.receives { Text("Steps shared with you are shown") }
                if !model.stepsAdults.isEmpty { NavigationLink("Change") { StepsTogetherView() } }
            } header: {
                SectionHeader("Steps shared with you")
            } footer: {
                FooterText("Kept on this device until midnight, then deleted. Your own steps are read from Apple Health when you look, and never kept.")
            }
            .lookRows()
        }
    }
}
