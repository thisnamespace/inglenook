import InglenookCore
import SwiftUI

// One person who is in People twice (2 Jan 2027). Inglenook says who it thinks is the same and why, and asks. Nothing is
// joined until the person has read what it does and said yes, and Undo is offered after. The rules are `SamePerson.swift`,
// in InglenookCore.

/// "Is Robin you?" and "Are Sam and Sam Reed the same person?". Nothing when there is nobody to ask about.
struct SamePersonSection: View {
    @Environment(AppModel.self) private var model
    /// Fewer, where the page is about something else.
    var most = Int.max

    var body: some View {
        let questions = model.vault.samePersonQuestions.prefix(most)
        if !questions.isEmpty {
            let clues = model.samePersonClues
            Section {
                ForEach(questions) { question in
                    switch question {
                    case .you(let me, let choices):
                        if let likely = model.vault.likelyYou(among: choices, clues: clues) {
                            SamePersonRow(one: me, other: likely, why: model.vault.whySame(me, likely, clues: clues))
                        } else {
                            WhichIsYouRow(me: me, choices: choices)
                        }
                    case .same(let one, let other):
                        SamePersonRow(one: one, other: other, why: model.vault.whySame(one, other, clues: clues))
                    }
                }
            } header: {
                SectionHeader("The same person?")
            } footer: {
                FooterText("Nobody is joined to anyone else until you say.")
            }
            .lookRows()
        }
    }
}

/// One suggestion, with why, and yes or no.
private struct SamePersonRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    let one: FamilyProfile.ID
    let other: FamilyProfile.ID
    let why: String?
    @State private var asking: SamePersonAsk?
    @State private var problem: String?

    var body: some View {
        if let title = model.vault.joinWords(one, other)?.title {
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                    if let why { Text(why).font(.footnote).foregroundStyle(Brand.inkMuted) }
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
                let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
                layout {
                    Button("Yes") { asking = SamePersonAsk(one: one, other: other) }
                        .accessibilityLabel("Yes. \(title)")
                        .accessibilityIdentifier("same-yes")
                    Button("No") { model.keepApart(one, [other]) }
                        .accessibilityLabel("No. \(title)")
                        .accessibilityIdentifier("same-no")
                }
                // Bordered, so each is a button of its own in the row.
                .buttonStyle(.bordered)
                if let problem { NoticeRow(problem, kind: .problem) }
            }
            .asksToJoin($asking, problem: $problem)
        }
    }
}

/// Several could be you and nothing says which, so they are picked from.
private struct WhichIsYouRow: View {
    @Environment(AppModel.self) private var model
    let me: FamilyProfile.ID
    let choices: [FamilyProfile.ID]
    @State private var asking: SamePersonAsk?
    @State private var problem: String?

    private enum Answer: Hashable { case person(FamilyProfile.ID), nobody }

    var body: some View {
        Picker("Which one is you?", selection: Binding(
            get: { Answer?.none },
            set: { answer in
                switch answer {
                case .person(let id): asking = SamePersonAsk(one: me, other: id)
                case .nobody: model.keepApart(me, choices)
                case nil: break
                }
            })) {
            Text("Choose").tag(Answer?.none)
            ForEach(choices.compactMap(model.vault.profiles.profile)) { Text($0.name).tag(Answer?.some(.person($0.id))) }
            Text("None of them").tag(Answer?.some(.nobody))
        }
        .tint(Brand.inkMuted)
        .accessibilityIdentifier("same-which")
        .asksToJoin($asking, problem: $problem)
        if let problem { NoticeRow(problem, kind: .problem) }
    }
}

/// On someone's page: they are in People twice, under a name Inglenook couldn't have known.
struct SamePersonPicker: View {
    @Environment(AppModel.self) private var model
    let personID: FamilyProfile.ID
    /// Told who they are now.
    let joined: (FamilyProfile.ID) -> Void
    @State private var asking: SamePersonAsk?
    @State private var problem: String?

    var body: some View {
        let others = model.vault.profiles.people.filter { $0.id != personID }
        if !others.isEmpty {
            Section {
                Picker("The same person as", selection: Binding(
                    get: { FamilyProfile.ID?.none },
                    set: { id in if let id { asking = SamePersonAsk(one: personID, other: id) } })) {
                    Text("Nobody else").tag(FamilyProfile.ID?.none)
                    ForEach(others) { Text($0.name).tag(FamilyProfile.ID?.some($0.id)) }
                }
                .tint(Brand.inkMuted)
                .accessibilityIdentifier("same-as")
                .asksToJoin($asking, problem: $problem, joined: joined)
                if let problem { NoticeRow(problem, kind: .problem) }
            } header: {
                SectionHeader("In People twice?")
            } footer: {
                FooterText("Makes the two one person. It asks you first.")
            }
            .lookRows()
        }
    }
}

/// "Could be Robin's too", under Robin: calendars nobody has yet whose titles point to someone here.
struct FoundCalendarsRow: View {
    @Environment(AppModel.self) private var model
    let found: FoundPerson
    let titles: [String: String]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Could be \(Possessive.of(found.name)) too: \(Set(found.calendars.compactMap { titles[$0] }).sorted().formatted(.list(type: .and)))")
                .font(.footnote)
                .foregroundStyle(Brand.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
            Button("Add to \(found.name)") {
                model.update { try? $0.add(found, stage: .adult) }
                Task { await model.refresh() }
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("calendars-add-\(found.name)")
        }
    }
}

// MARK: Asking

/// Two to join, once the person has read what it does.
struct SamePersonAsk: Equatable {
    let one: FamilyProfile.ID
    let other: FamilyProfile.ID
}

private struct AsksToJoin: ViewModifier {
    @Environment(AppModel.self) private var model
    @Binding var asking: SamePersonAsk?
    @Binding var problem: String?
    let joined: (FamilyProfile.ID) -> Void

    func body(content: Content) -> some View {
        let words = asking.flatMap { model.vault.joinWords($0.one, $0.other) }
        content.alert(words?.title ?? "", isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }), presenting: asking) { ask in
            Button("Cancel", role: .cancel) {}
            Button("Yes, make them one") { join(ask) }
        } message: { _ in
            Text(words?.message ?? "")
        }
    }

    private func join(_ ask: SamePersonAsk) {
        Task {
            problem = await model.makeOnePerson(ask.one, ask.other)
            guard problem == nil else { return }
            joined(model.vault.profiles.profile(ask.one) == nil ? ask.other : ask.one)
        }
    }
}

private extension View {
    func asksToJoin(_ asking: Binding<SamePersonAsk?>, problem: Binding<String?>, joined: @escaping (FamilyProfile.ID) -> Void = { _ in }) -> some View {
        modifier(AsksToJoin(asking: asking, problem: problem, joined: joined))
    }
}
