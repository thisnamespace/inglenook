import InglenookCore
import SwiftUI

struct SkillsView: View {
    @Environment(AppModel.self) private var model

    private func skills(_ status: Skill.Status) -> [Skill] {
        model.vault.skills.filter { $0.status == status }
    }

    // Shown from Settings, inside its navigation stack.
    var body: some View {
        List {
            if model.vault.skills.isEmpty {
                EmptyState(
                    title: "No skills yet",
                    systemImage: "list.bullet.rectangle",
                    message: "Ask the AI to set one up, for example: \"Every Sunday at 6pm, check next week for clashes.\" It will appear here for you to approve.")
            }
            section("Waiting for approval", skills(.proposed))
            section("Running", skills(.approved))
            section("Paused", skills(.paused))
        }
        .pushedTitle("Skills")
        .saysWhatHappened()
        .lookPage()
    }

    @ViewBuilder
    private func section(_ title: String, _ list: [Skill]) -> some View {
        if !list.isEmpty {
            Section {
                ForEach(list) { skill in
                    SkillRow(skill: skill)
                        .swipeActions {
                            Button("Delete", role: .destructive) { model.deleteWithUndo(skill.draft.name, from: \.skills) { model.deleteSkill(skill.id) } }
                        }
                        .contextMenu {
                            Button("Delete", role: .destructive) { model.deleteWithUndo(skill.draft.name, from: \.skills) { model.deleteSkill(skill.id) } }
                        }
                }
            } header: {
                SectionHeader(title)
            }
            .lookRows()
        }
    }
}

struct SkillRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    let skill: Skill
    @State private var output: String?

    private var problems: [String] { SkillBook.problems(with: skill.draft, policy: model.vault.policy) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(skill.draft.name).font(.headline)
            Text(skill.draft.instruction)
            // The second line: when it runs, and what it may propose.
            if let scheduleText {
                Text(scheduleText)
                    .font(.footnote)
                    .foregroundStyle(Brand.inkMuted)
            }
            // An action there isn't has no name to show: the line under this says it can't be done.
            let may = skill.draft.tools.compactMap { ToolDescriptor.descriptor($0)?.summary }
            if !may.isEmpty {
                Text("May propose: " + may.joined(separator: ", "))
                    .font(.footnote)
                    .foregroundStyle(Brand.inkMuted)
            }
            // A skill waiting for approval: the family sets or changes when it runs, then approves.
            if skill.status == .proposed {
                SkillScheduleEditor(skill: skill)
            }
            if let needs = skill.draft.schedule.needsSentence {
                NoticeRow(needs, kind: .warning).font(.footnote)
            }
            // What the schedule still needs is said once, above.
            ForEach(problems.filter { $0 != skill.draft.schedule.needsSentence }, id: \.self) { problem in
                NoticeRow(problem, kind: .warning).font(.footnote)
            }
            // Side by side, or one under the other at the largest text sizes.
            let buttons = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
            buttons {
                switch skill.status {
                case .proposed, .paused:
                    Button("Approve") { model.setSkillStatus(skill.id, .approved) }
                        .buttonStyle(.tile)
                        .disabled(!problems.isEmpty)
                    // Always there on a proposal, so one that can't be approved can still be sent away.
                    // A paused skill is deleted with a swipe or a long press, as before.
                    if skill.status == .proposed {
                        Button("Don't add", role: .destructive) { model.deleteWithUndo(skill.draft.name, from: \.skills) { model.deleteSkill(skill.id) } }
                            .buttonStyle(.bordered)
                            .accessibilityLabel("Don't add \(skill.draft.name)")
                    }
                case .approved:
                    Button("Run now") { Task { output = await model.runNow(skill) } }
                        .buttonStyle(.bordered)
                    Button("Pause") { model.setSkillStatus(skill.id, .paused) }
                        .buttonStyle(.bordered)
                }
            }
            if let output {
                Text(output).font(.callout)
            }
        }
        .padding(.vertical, 4)
    }

    /// When the skill runs, in words. Nothing for a schedule still to be chosen: the notice says so.
    private var scheduleText: String? {
        let s = skill.draft.schedule
        guard s.isValid else { return nil }
        let time = String(format: "%02d:%02d", s.hour ?? 0, s.minute ?? 0)
        switch s.kind {
        case .manual: return "Runs when you tap Run now"
        case .daily: return "Every day at \(time)"
        case .weekly:
            let names = Calendar.current.weekdaySymbols
            return "Every \(names[(s.weekday ?? 1) - 1]) at \(time)"
        }
    }
}

/// Manual, Daily or Weekly, the day and the time, on a skill waiting for approval. A day or a time
/// the brain left out or got wrong is blank here until the family chooses it. Changing it runs
/// nothing: the skill still waits for Approve (rule 4).
struct SkillScheduleEditor: View {
    @Environment(AppModel.self) private var model
    let skill: Skill

    private var schedule: SkillSchedule { skill.draft.schedule }

    private func set(_ change: (inout SkillSchedule) -> Void) {
        var copy = schedule
        change(&copy)
        model.setSkillSchedule(skill.id, copy)
    }

    /// Nil while the brain asked for a kind skills can't do, so the family has to pick one.
    private var kind: Binding<SkillSchedule.Kind?> {
        Binding(get: { schedule.unsupportedKind == nil ? schedule.kind : nil },
                set: { value in
                    guard let value else { return }
                    set { $0.kind = value; $0.unsupportedKind = nil }
                })
    }

    private var weekday: Binding<Int?> {
        Binding(get: { (1...7).contains(schedule.weekday ?? 0) ? schedule.weekday : nil },
                set: { value in set { $0.weekday = value } })
    }

    private var hasTime: Bool {
        (0...23).contains(schedule.hour ?? -1) && (0...59).contains(schedule.minute ?? 0)
    }

    private var time: Binding<Date> {
        Binding(get: {
                    Calendar.current.date(bySettingHour: schedule.hour ?? 9, minute: schedule.minute ?? 0, second: 0, of: Date()) ?? Date()
                },
                set: { date in
                    let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                    set { $0.hour = parts.hour; $0.minute = parts.minute }
                })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Runs", selection: kind) {
                if schedule.unsupportedKind != nil {
                    Text("Choose").tag(SkillSchedule.Kind?.none)
                }
                Text("Manual").tag(SkillSchedule.Kind?.some(.manual))
                Text("Daily").tag(SkillSchedule.Kind?.some(.daily))
                Text("Weekly").tag(SkillSchedule.Kind?.some(.weekly))
            }
            .accessibilityLabel("When \(skill.draft.name) runs")
            if schedule.unsupportedKind == nil && schedule.kind == .weekly {
                Picker("Day", selection: weekday) {
                    if weekday.wrappedValue == nil {
                        Text("Choose").tag(Int?.none)
                    }
                    ForEach(1...7, id: \.self) { day in
                        Text(Calendar.current.weekdaySymbols[day - 1]).tag(Int?.some(day))
                    }
                }
            }
            if schedule.unsupportedKind == nil && schedule.kind != .manual {
                if hasTime {
                    DatePicker("Time", selection: time, displayedComponents: .hourAndMinute)
                } else {
                    // No time yet: one is chosen here, never made up.
                    Button("Choose a time") { set { $0.hour = 9; $0.minute = 0 } }
                        .buttonStyle(.bordered)
                        .accessibilityLabel("Choose a time for \(skill.draft.name)")
                }
            }
        }
        .font(.callout)
    }
}

/// On Home: what a scheduled skill said when it last ran, or why it couldn't, with the badge saying where the question
/// went. The start of it, until it is tapped. Held in memory until Inglenook locks (`SkillRunResult`).
struct HomeSkillCard: View {
    @Environment(AppModel.self) private var model
    let card: HomeCard?
    /// Which one is open to read in full.
    @State private var reading: Skill.ID?

    var body: some View {
        let results = model.skillResultsShown
        // One at a time: the next is there once this is put away.
        if let result = results.first {
            let isWhole = reading == result.id, time = result.ran.formatted(date: .omitted, time: .shortened)
            VStack(alignment: .leading, spacing: 8) {
                Button { reading = isWhole ? nil : result.id } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(result.name).fontWeight(.semibold)
                        Text(results.count == 1 ? time : "\(time), the first of \(results.count)").font(.footnote).foregroundStyle(Brand.inkMuted)
                        if let answer = result.answer { Text(answer).lineLimit(isWhole ? nil : 3) }
                    }
                    .foregroundStyle(Color.primary)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(isWhole ? "Shows less of it" : "Shows all of it")
                if let problem = result.problem {
                    NoticeRow("Couldn't run: \(problem)", kind: .problem)
                } else if result.answer != nil {
                    BoundaryBadge(leavesTo: result.sentTo)
                }
                Button("Put away") { model.dismissSkillResult(result.id) }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .accessibilityLabel("Put away \(result.name)")
            }
            .homeCard(padding: 14)
            .homeMenu(card)
        }
    }
}
