import InglenookCore
import SwiftUI

/// The walk-through that opens over Today on the first run, and again from Settings: the promise,
/// then one decision to a screen, then what was chosen. Each choice is written as it is tapped,
/// the way its own screen in Settings writes it, so nothing is on that wasn't chosen (rules 1 and
/// 3) and iOS asks for calendars, reminders and notifications at the moment each is switched on.
/// Finishing puts the first-run list on Today away. Closing part-way leaves it there.
struct OnboardingView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var step = OnboardingStep.welcome
    @State private var newName = ""
    @State private var nameProblem: String?

    var body: some View {
        NavigationStack {
            Group {
                if step == .welcome {
                    WelcomeIntro { continueButton }
                } else {
                    Form {
                        Section {
                            QuestionHeader(step: step)
                        }
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
                        choices
                    }
                }
            }
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                if let previous = step.previous {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Back") { step = previous }
                    }
                }
                if step != .done {
                    ToolbarItem(placement: .confirmationAction) {
                        // Leaves the first-run list on Today, to carry on from there.
                        Button("Finish later") { dismiss() }
                    }
                }
            }
            // The one prominent button, in reach under every question. The welcome carries its
            // own under the promise: there a line of the promise cut off by a bar fails the
            // audit's contrast check.
            .safeAreaBar(edge: .bottom) {
                if step != .welcome {
                    continueButton
                        .padding(.horizontal, 32)
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity)
                        .background(.background)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 520, minHeight: 600)
        #endif
    }

    private var continueButton: some View {
        Button {
            if let next = step.next {
                step = next
            } else {
                model.update { $0.app.setupHidden = true }
                dismiss()
            }
        } label: {
            Text(continueTitle).frame(maxWidth: 440)
        }
        // Solid, not glass: a label on glass fails the contrast audit.
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
        .foregroundStyle(Brand.onTile)
        .controlSize(.large)
    }

    private var continueTitle: LocalizedStringKey {
        switch step {
        case .welcome: "Get started"
        case .done: "Open Today"
        default: "Continue"
        }
    }

    @ViewBuilder private var choices: some View {
        switch step {
        case .welcome: EmptyView()
        case .people: people
        case .calendars: access(.calendar)
        case .reminders: access(.reminders)
        case .briefing: briefing
        case .brain: brain
        case .lock: lock
        case .done: summary
        }
    }

    private func later(_ step: OnboardingStep) -> some View {
        FooterText(step.changeLater ?? "")
    }

    // MARK: Who is in the family

    private var people: some View {
        Section {
            ForEach(model.vault.profiles.people) { profile in
                Text(profile.name)
            }
            AddRow("Name", text: $newName, addLabel: "Add person") { addPerson() }
            if let nameProblem {
                NoticeRow(nameProblem, kind: .problem)
            }
        } footer: {
            later(.people)
        }
    }

    private func addPerson() {
        var book = model.vault.profiles
        do {
            try book.addProfile(named: newName)
            model.update { $0.profiles = book }
            newName = ""
            nameProblem = nil
        } catch {
            nameProblem = error.localizedDescription
        }
    }

    // MARK: Calendars and reminders

    private func access(_ id: ConnectorID) -> some View {
        let manifest = ConnectorManifest.manifest(for: id)
        let grant = model.vault.policy.grant(for: id)
        return Section {
            ForEach(manifest.accessChoices, id: \.self) { level in
                ChoiceRow(title: manifest.label(for: level),
                          line: OnboardingStep.accessLine(level, reminders: id == .reminders),
                          selected: grant.access == level) {
                    var next = grant
                    next.access = level
                    // iOS asks here, the first time. If it is refused the choice goes back to Off.
                    Task { await model.setGrant(next, for: id) }
                }
            }
        } footer: {
            later(id == .calendar ? .calendars : .reminders)
        }
    }

    // MARK: Outside the lock

    private var briefing: some View {
        let now = model.vault.briefing
        return Section {
            ForEach(BriefingLevel.allCases, id: \.self) { level in
                ChoiceRow(title: level.label, line: OnboardingStep.briefingLine(level), selected: now.level == level) {
                    Task { await model.setBriefing(level: level, hour: now.hour, minute: now.minute) }
                }
            }
        } footer: {
            later(.briefing)
        }
    }

    // MARK: The brain

    private var brain: some View {
        let kind = model.vault.brain.kind
        return Section {
            ValueRow("Answers come from", value: kind.name)
            if !model.brainAvailable {
                NoticeRow("This device can't run Apple's model. Inglenook still shows your day and adds things by hand.", kind: .note)
            }
            NavigationLink("Choose another brain") { BrainSettingsView() }
        } footer: {
            FooterText((kind == .onDevice ? "Apple's model on this device sends nothing anywhere. " : "")
                       + (OnboardingStep.brain.changeLater ?? ""))
        }
    }

    // MARK: Locking

    private var lock: some View {
        let now = model.vault.app.lockAfter
        return Section {
            ForEach(LockDelay.allCases) { delay in
                ChoiceRow(title: delay.label, line: OnboardingStep.lockLine(delay), selected: now == delay) {
                    model.update { $0.app.lockAfter = delay }
                }
            }
        } footer: {
            later(.lock)
        }
    }

    // MARK: What was chosen

    private var summary: some View {
        let vault = model.vault
        let count = vault.profiles.people.count
        return Group {
            Section {
                ValueRow("Family", value: count == 0 ? "No one yet" : count == 1 ? "1 person" : "\(count) people")
                ForEach(SetupStep.allCases) { step in
                    ValueRow(step.title, value: step.status(in: vault))
                }
                ValueRow("Locks", value: vault.app.lockAfter.label)
            } footer: {
                FooterText("All of this can be changed in Settings, and this guide can be opened again from there.")
            }
            Section {
                Toggle("Show tips", isOn: Binding(
                    get: { vault.app.showTips },
                    set: { on in model.update { $0.app.showTips = on } }))
            } footer: {
                FooterText("Short lines under a list that say how it works. Switch them off once you know your way around.")
            }
        }
    }
}

/// The progress, the question in the brand's serif, and what the choice is for.
private struct QuestionHeader: View {
    let step: OnboardingStep

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let progress = step.progress {
                Text(progress)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Brand.inkMuted)
            }
            // Onboarding is one of the places the serif appears (docs/design/brand.md).
            Text(step.question)
                .font(.system(.title, design: .serif, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
            Text(step.detail)
                .foregroundStyle(Brand.inkMuted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 8)
    }
}

/// One choice of several: what it is, what it means in a line, and a tick on the one chosen.
private struct ChoiceRow: View {
    let title: String
    let line: String
    let selected: Bool
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).foregroundStyle(Color.primary)
                    Text(line).font(.footnote).foregroundStyle(Brand.inkMuted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if selected {
                    Image(systemName: "checkmark")
                        .fontWeight(.semibold)
                        .foregroundStyle(.tint)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// The mark, the name and the promise in three lines: the walk-through's first screen.
private struct WelcomeIntro<Start: View>: View {
    @ViewBuilder let start: Start
    private var symbols: [String] { ["lock.shield", "switch.2", "hand.tap"] }
    @ScaledMetric(relativeTo: .title2) private var iconWidth: CGFloat = 32

    var body: some View {
        // A list, not a scroll view: each line is a row, so one cut off by the sheet's edge on
        // iPad is a row scrolled past the edge, and VoiceOver reads the lines one at a time.
        List {
            Group {
                VStack(spacing: 24) {
                    StillMark()
                        .padding(.top, 24)
                    VStack(spacing: 8) {
                        Text(OnboardingStep.welcome.question)
                            .font(.system(.largeTitle, design: .serif, weight: .semibold))
                            .multilineTextAlignment(.center)
                            .accessibilityAddTraits(.isHeader)
                        Text(OnboardingStep.welcome.detail)
                            .foregroundStyle(Brand.inkMuted)
                            .multilineTextAlignment(.center)
                    }
                }
                .frame(maxWidth: .infinity)
                ForEach(Array(SetupStep.promise.enumerated()), id: \.offset) { index, line in
                    Label {
                        Text(line)
                    } icon: {
                        Image(systemName: symbols[index % symbols.count])
                            .font(.title2)
                            .foregroundStyle(.tint)
                            // One width for all three, so the lines start at the same place.
                            .frame(width: iconWidth)
                    }
                    .accessibilityElement(children: .combine)
                }
                Text("A few questions next, one to a screen. Each can be changed later.")
                    .foregroundStyle(Brand.inkMuted)
                start
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
            }
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 10, leading: 32, bottom: 10, trailing: 32))
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }
}
