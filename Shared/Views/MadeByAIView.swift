import InglenookCore
import SwiftUI

/// The mark on anything AI added: words until someone has looked at it, and the symbol alone after that.
struct AIMark: View {
    let item: AIMade

    var body: some View {
        Group {
            if item.decision == nil {
                Label("Made by AI", systemImage: "sparkles")
            } else {
                Image(systemName: "sparkles").accessibilityLabel("Made by AI")
            }
        }
        .font(.footnote)
        .foregroundStyle(Brand.inkMuted)
    }
}

/// Settings, Privacy, Made by AI (Michael, 27 Dec 2026): everything a brain added, to keep, put right or remove,
/// and what those decisions have taught it.
struct MadeByAIView: View {
    @Environment(AppModel.self) private var model
    @State private var problem: String?

    private var book: MadeByAIBook { model.vault.madeByAI }
    private var mode: LearningMode { model.vault.policy.learning.mode(for: .reviews) }

    var body: some View {
        List {
            if let problem {
                Section { NoticeRow(problem, kind: .problem) }
                .lookRows()
            }
            waiting
            lessons
            looked
        }
        .pushedTitle("Made by AI")
        .lookPage()
        .onAppear { model.forgetGoneMade() }
    }

    @ViewBuilder private var waiting: some View {
        let items = book.waiting
        Section {
            if items.isEmpty {
                EmptyState(title: "Nothing to check", systemImage: "sparkles",
                           message: "Anything AI adds is listed here, so you can keep it, put it right or remove it.")
            }
            ForEach(items) { item in
                VStack(alignment: .leading, spacing: 8) {
                    MadeRow(item: item)
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 12) { buttons(item) }
                        VStack(alignment: .leading, spacing: 8) { buttons(item) }
                    }
                }
                .padding(.vertical, 2)
            }
            if items.count > 1 {
                Button("Keep all \(items.count)") { for item in items { model.decideMade(item.id, .kept) } }
            }
        } header: {
            SectionHeader("To check")
        }
        .lookRows()
    }

    @ViewBuilder private func buttons(_ item: AIMade) -> some View {
        Button("Keep", systemImage: "checkmark") { model.decideMade(item.id, .kept) }
            .accessibilityLabel("Keep \(model.madeTitle(item) ?? "it")")
        Menu("Not right", systemImage: "xmark") {
            Button("I've put it right") { model.decideMade(item.id, .corrected) }
            Divider()
            ForEach(AIMade.Reason.allCases) { reason in
                Button("Remove: \(reason.label.prefix(1).lowercased() + reason.label.dropFirst())", role: .destructive) {
                    Task { problem = await model.removeMade(item, because: reason) }
                }
            }
        }
        .accessibilityLabel("Not right, \(model.madeTitle(item) ?? "it")")
    }

    private var lessons: some View {
        let asking = book.lessonsToAsk(mode), using = book.lessons(mode)
        return Section {
            Picker("Learn from what I decide", selection: Binding(
                get: { mode },
                set: { mode in model.update { $0.policy.learning.set(mode, for: .reviews) } })) {
                ForEach(LearningSource.reviews.modes, id: \.self) { Text($0.label).tag($0) }
            }
            ForEach(asking) { lesson in
                VStack(alignment: .leading, spacing: 8) {
                    LessonWords(lesson: lesson)
                    HStack(spacing: 12) {
                        Button("Tell AI this") { model.update { $0.madeByAI.answer(lesson.id, use: true) } }
                        Button("Don't") { model.update { $0.madeByAI.answer(lesson.id, use: false) } }
                    }
                    .buttonStyle(.bordered)
                }
            }
            ForEach(using) { lesson in
                LessonWords(lesson: lesson)
                    .swipeActions {
                        Button("Forget", role: .destructive) { model.update { $0.madeByAI.forgetLesson(lesson.id) } }
                    }
                    .contextMenu {
                        Button("Forget", systemImage: "trash", role: .destructive) { model.update { $0.madeByAI.forgetLesson(lesson.id) } }
                    }
            }
        } header: {
            SectionHeader("What it has learned")
        } footer: {
            FooterText(footer(using: !using.isEmpty))
        }
        .lookRows()
    }

    private func footer(using: Bool) -> String {
        switch mode {
        case .off: "Off: AI is told nothing about what you keep or remove."
        case .askMe, .learnAndShow:
            "After three or more decisions about the same kind of thing, Inglenook can tell AI what you tend to do. "
                + "It counts your decisions and keeps no names or titles. "
                + (using ? "The sentences above are given to the brain you use, word for word. Swipe one to forget it."
                         : "You'll see the exact sentence here.")
        }
    }

    @ViewBuilder private var looked: some View {
        let items = book.looked
        if !items.isEmpty {
            Section {
                ForEach(items) { MadeRow(item: $0) }
            } header: {
                SectionHeader("Checked")
            } footer: {
                FooterText("What you removed stays here for 30 days, without its name.")
            }
            .lookRows()
        }
    }
}

/// What it is, which brain made it and when, and what was decided.
private struct MadeRow: View {
    @Environment(AppModel.self) private var model
    let item: AIMade

    private var what: String { ToolDescriptor.descriptor(item.tool)?.summary ?? "Something AI added" }

    private var decided: String? {
        switch item.decision {
        case nil: nil
        case .kept: "Kept"
        case .corrected: "You put it right"
        case .removed(let reason): "Removed. \(reason.label)"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(model.madeTitle(item) ?? what)
            Text([BrainKind.inSentence(item.by), item.date.formatted(.dateTime.day().month(.abbreviated).hour().minute())].joined(separator: ", "))
                .font(.footnote)
                .foregroundStyle(Brand.inkMuted)
            if let decided { Text(decided).font(.footnote).foregroundStyle(Brand.inkMuted) }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct LessonWords: View {
    let lesson: AILesson

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(lesson.words)
            Text(lesson.why).font(.footnote).foregroundStyle(Brand.inkMuted)
        }
        .accessibilityElement(children: .combine)
    }
}
