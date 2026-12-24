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
                    message: "Ask the brain to set one up, for example: \"Every Sunday at 6pm, check next week for clashes.\" It will appear here for you to approve.")
            }
            section("Waiting for approval", skills(.proposed))
            section("Running", skills(.approved))
            section("Paused", skills(.paused))
        }
        .navigationTitle("Skills")
    }

    @ViewBuilder
    private func section(_ title: String, _ list: [Skill]) -> some View {
        if !list.isEmpty {
            Section {
                ForEach(list) { skill in
                    SkillRow(skill: skill)
                        .swipeActions {
                            Button("Delete", role: .destructive) { model.deleteSkill(skill.id) }
                        }
                        .contextMenu {
                            Button("Delete", role: .destructive) { model.deleteSkill(skill.id) }
                        }
                }
            } header: {
                SectionHeader(title)
            }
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
            if !skill.draft.tools.isEmpty {
                Text("May propose: " + skill.draft.tools.map { ToolDescriptor.descriptor($0)?.summary ?? $0 }.joined(separator: ", "))
                    .font(.footnote)
                    .foregroundStyle(Brand.inkMuted)
            }
            if !skill.draft.schedule.isValid {
                NoticeRow("The time this skill asked to run isn't a real day or time, so it can't be approved. Choose Don't add, then ask the brain for it again with a day and a time.",
                          kind: .warning)
                    .font(.footnote)
            }
            // The schedule's problem is said in full above.
            ForEach(problems.filter { $0 != Self.scheduleProblem }, id: \.self) { problem in
                NoticeRow(problem, kind: .warning).font(.footnote)
            }
            // Side by side, or one under the other at the largest text sizes.
            let buttons = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
            buttons {
                switch skill.status {
                case .proposed, .paused:
                    Button("Approve") { model.setSkillStatus(skill.id, .approved) }
                        .buttonStyle(.borderedProminent)
                        .foregroundStyle(Brand.onTile)
                        .disabled(!problems.isEmpty)
                    // Always there on a proposal, so one that can't be approved can still be sent away.
                    // A paused skill is deleted with a swipe or a long press, as before.
                    if skill.status == .proposed {
                        Button("Don't add", role: .destructive) { model.deleteSkill(skill.id) }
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

    /// The line `SkillBook.problems` gives for a schedule that isn't a real time.
    private static let scheduleProblem = "Its schedule is not a real time"

    /// When the skill runs, in words. Nothing for a schedule that isn't a real time: the notice says so.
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
