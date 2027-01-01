import InglenookCore
import SwiftUI

// Something to make at home (Michael, 30 Dec 2026): three ideas at most, from what is in, safe for whoever is home.
// Chosen, it is one step at a time, read aloud if wanted, so nobody has to hold a phone.

struct CraftsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var inSheet = false
    @State private var minutes = 60
    @State private var chosen: Set<UUID> = []
    @State private var making: CraftIdea?
    @State private var notice: String?

    private var children: [FamilyProfile] { model.vault.profiles.people.filter { $0.stage == .child } }

    var body: some View {
        if inSheet {
            NavigationStack { page }
            #if os(macOS)
            .frame(minWidth: 480, minHeight: 560)
            #endif
        } else {
            page
        }
    }

    private var page: some View {
        Form {
            if !model.craftBook.hasSaid {
                Section {
                    NoticeRow("Tick what you usually have in, once, and ideas will need nothing bought.")
                    NavigationLink("What we have") { CraftMaterialsView() }
                }
                .lookRows()
            }
            ideas
            Section {
                Picker("Time", selection: $minutes) {
                    ForEach([20, 30, 45, 60, 90], id: \.self) { Text(FindATime.lengthLabel(minutes: $0)).tag($0) }
                }
                Picker("Most mess", selection: Binding(get: { model.craftBook.mostMess }, set: { mess in model.update { $0.outings.crafts.mostMess = mess } })) {
                    ForEach(CraftMess.allCases) { Text($0.label).tag($0) }
                }
                ForEach(children) { child in
                    Toggle(child.name, isOn: Binding(get: { chosen.contains(child.id) }, set: { on in if on { chosen.insert(child.id) } else { chosen.remove(child.id) } }))
                }
            } header: {
                SectionHeader("Who and how long")
            } footer: {
                FooterText(children.contains { $0.age(on: Date(), calendar: .current) == nil }
                           ? "Without a birth year, a child is taken to be under 3, to be safe. Add it in Settings, People and invites."
                           : "Every idea is safe for the youngest.")
            }
            .lookRows()
            somethingNew
            Section {
                NavigationLink("What we have") { CraftMaterialsView() }
                NavigationLink("Made and kept") { CraftsKnownView() }
            } footer: {
                FooterText("The ideas are Inglenook's own, and nothing is looked up.")
            }
            .lookRows()
        }
        .lookPage()
        .navigationTitle("Things to make")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .wayOut(inSheet ? .close : nil)
        .resultBanner($notice)
        .navigationDestination(item: $making) { CraftStepsView(idea: $0) }
        .onAppear(perform: start)
        .onChange(of: minutes) { _, _ in find() }
        .onChange(of: chosen) { _, _ in find() }
        .onChange(of: model.craftBook.mostMess) { _, _ in find() }
        .onChange(of: model.craftBook.have) { _, _ in find() }
    }

    @ViewBuilder private var ideas: some View {
        let found = model.crafts.ideas
        if found.isEmpty {
            Section { NoticeRow(CraftWords.nothing) }
            .lookRows()
        }
        ForEach(found) { idea in
            Section { CraftRows(idea: idea, hasSaid: model.craftBook.hasSaid, onMake: { making = idea }, onNote: { notice = $0 }) }
            .lookRows()
        }
        if !found.isEmpty {
            Section { Button("Something else") { find(more: true) } }
            .lookRows()
        }
    }

    /// Asks the brain for Questions, on a tap, with exactly what goes shown first.
    private var somethingNew: some View {
        Section {
            if let idea = model.crafts.thought {
                CraftRows(idea: idea, hasSaid: true, onMake: { making = idea }, onNote: { notice = $0 })
                Button("Keep this idea") {
                    model.keepCraft(idea.craft)
                    notice = "Kept with the rest."
                }
            }
            if let why = model.craftBrainProblem {
                Text(why).foregroundStyle(Brand.inkMuted)
            } else {
                DisclosureGroup("Think of something new") {
                    let prompt = model.craftPrompt
                    Text(prompt).font(.callout).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    Button(model.crafts.isAsking ? "Asking" : "Ask \(model.craftBrain.kind.noun)") { Task { await model.thinkOfACraft(prompt) } }
                        .disabled(model.crafts.isAsking)
                        .accessibilityIdentifier("craft-ask")
                        .cloudConsentSheet(for: .inPlace, model: model, when: model.crafts.isAsking)
                }
            }
            if let problem = model.crafts.problem { NoticeRow(problem, kind: .warning) }
        } header: {
            SectionHeader("Something new")
        } footer: {
            FooterText("Only what is shown goes. Never a name, a birthday or an allergy. Inglenook checks what comes back itself.")
        }
        .lookRows()
    }

    private func start() {
        guard chosen.isEmpty else { return }
        // Asked in the conversation, it opens on what was found there.
        guard model.crafts.ideas.isEmpty else {
            minutes = [20, 30, 45, 60, 90].first { $0 >= model.crafts.minutes } ?? 60
            chosen = Set(model.crafts.children.map(\.id))
            return
        }
        chosen = Set(model.childrenHome().map(\.id))
        find()
    }

    private func find(more: Bool = false) {
        let who = children.filter { chosen.contains($0.id) }
        // The same ideas are left as they are, so opening the screen doesn't change what the conversation offered.
        let isSame = Set(model.crafts.children.map(\.id)) == chosen && model.crafts.minutes == minutes && !model.crafts.ideas.isEmpty
            && model.crafts.ideas.allSatisfy { $0.craft.mess <= model.craftBook.mostMess } && model.crafts.ideas.allSatisfy { $0.missing == missing($0.craft) }
        guard more || !isSame else { return }
        model.findCrafts(for: who, minutes: minutes, more: more)
    }

    private func missing(_ craft: Craft) -> [CraftMaterial] { model.craftBook.hasSaid ? craft.needs.filter { !model.craftBook.have.contains($0) } : [] }
}

/// One idea on its card.
private struct CraftRows: View {
    @Environment(AppModel.self) private var model
    let idea: CraftIdea
    let hasSaid: Bool
    let onMake: () -> Void
    let onNote: (String) -> Void

    var body: some View {
        let craft = idea.craft
        VStack(alignment: .leading, spacing: 8) {
            Text(craft.name).font(.title3.bold()).accessibilityAddTraits(.isHeader)
            Text("About \(FindATime.lengthLabel(minutes: craft.minutes)). \(craft.mess.label). \(craft.isOutdoors ? "Outside." : "Indoors.")").foregroundStyle(Brand.inkMuted)
            Text(craft.needWords)
            if hasSaid { Label(idea.missingWords, systemImage: idea.missing.isEmpty && craft.alsoNeeds.isEmpty ? "checkmark" : "bag").foregroundStyle(Brand.tileInk) }
            ForEach(idea.safety, id: \.self) { Text($0).font(.footnote).foregroundStyle(Brand.inkMuted) }
            if let by = craft.by { Text("Thought of by \(BrainKind.inSentence(by))").font(.footnote).foregroundStyle(Brand.inkMuted) }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        Button("Make this", action: onMake)
            .font(.headline)
            .accessibilityLabel("Make this: \(craft.name)")
            .accessibilityIdentifier("craft-make")
        if idea.missing.contains(where: \.isBought) {
            Button("Add what's missing to the shopping list") { onNote(model.shopForCraft(idea.missing)) }
        }
    }
}

/// The idea a brain thought of while the person was away. It is among the rest only once they keep it.
struct AwayCraftView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let craft: Craft
    let childIDs: [FamilyProfile.ID]
    let resultID: AwayResult.ID
    @State private var making: CraftIdea?
    @State private var notice: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    CraftRows(idea: model.craftIdea(craft, for: childIDs), hasSaid: true, onMake: { making = model.craftIdea(craft, for: childIDs) }, onNote: { notice = $0 })
                    Button("Keep this idea") {
                        model.keepCraft(craft)
                        model.putAwayResult(resultID)
                        dismiss()
                    }
                    .accessibilityIdentifier("away-keep-craft")
                } footer: {
                    FooterText("Kept, it is among the ideas under Things to make. Nothing is kept until you tap.")
                }
                .lookRows()
            }
            .lookPage()
            .navigationTitle("Something new")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .wayOut(.close)
            .resultBanner($notice)
            .navigationDestination(item: $making) { CraftStepsView(idea: $0) }
        }
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 480)
        #endif
    }
}

/// One step at a time, large, and read aloud if wanted.
struct CraftStepsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let idea: CraftIdea
    @State private var step = 0
    @State private var aloud = false

    private var isLast: Bool { step >= idea.craft.steps.count - 1 }

    var body: some View {
        Form {
            if step == 0 {
                Section {
                    Text(idea.craft.needWords)
                    ForEach(idea.safety, id: \.self) { NoticeRow($0, kind: .warning) }
                } header: {
                    SectionHeader("Before you start")
                }
                .lookRows()
            }
            Section {
                Text(idea.craft.steps.indices.contains(step) ? idea.craft.steps[step] : "").font(.title2).fixedSize(horizontal: false, vertical: true)
                if isLast {
                    Button("We made it") {
                        model.madeCraft(idea.craft)
                        dismiss()
                    }
                    .font(.headline)
                    .accessibilityIdentifier("craft-made")
                } else {
                    Button("Next step") { go(to: step + 1) }.font(.headline).accessibilityIdentifier("craft-next")
                }
                if step > 0 { Button("Back a step") { go(to: step - 1) } }
                Toggle("Read the steps aloud", isOn: $aloud)
            } header: {
                SectionHeader("Step \(step + 1) of \(idea.craft.steps.count)")
            } footer: {
                FooterText("Out loud, say \u{201C}yes\u{201D} to an idea, then \u{201C}next\u{201D} after each step.")
            }
            .lookRows()
        }
        .pushedTitle(idea.craft.name)
        .lookPage()
        .onChange(of: aloud) { _, on in
            if on { say() } else { AnswerSpeaker.shared.stop() }
        }
        .onDisappear { if aloud { AnswerSpeaker.shared.stop() } }
    }

    private func go(to number: Int) {
        step = number
        if aloud { say() }
    }

    private func say() {
        guard idea.craft.steps.indices.contains(step) else { return }
        AnswerSpeaker.shared.speak((step == 0 ? idea.safety.joined(separator: " ") + " " : "") + idea.craft.steps[step], voice: model.vault.voice)
    }
}

/// What the family usually has in, ticked once and kept as their own list.
struct CraftMaterialsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let have = model.craftBook.have
        List {
            ForEach(CraftMaterial.Group.allCases) { group in
                Section {
                    ForEach(CraftMaterial.allCases.filter { $0.group == group }) { material in
                        Toggle(Self.title(material), isOn: Binding(get: { have.contains(material) }, set: { model.sayCraftMaterial(material, isIn: $0) }))
                    }
                } header: {
                    SectionHeader(group.label)
                }
                .lookRows()
            }
            Section { Text("Say \u{201C}we've run out of glue\u{201D} and it comes off here, and can go on the shopping list.").foregroundStyle(Brand.inkMuted) }
            .lookRows()
        }
        .pushedTitle("What we have")
        .lookPage()
    }

    private static func title(_ material: CraftMaterial) -> String { material.name.prefix(1).uppercased() + material.name.dropFirst() }
}

/// What was made, how it was, and a brain's ideas that were kept: to see and delete (rule 6).
struct CraftsKnownView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let book = model.craftBook
        List {
            if book.made.isEmpty, book.kept.isEmpty {
                EmptyState(title: "Nothing made yet", systemImage: "scissors", message: "What you make is listed here, so it isn't suggested again too soon.")
            }
            if !book.made.isEmpty {
                Section {
                    ForEach(book.made.reversed()) { one in
                        Picker(one.name, selection: Binding(get: { one.rating }, set: { rating in model.update { $0.outings.crafts.rate(one.id, rating) } })) {
                            Text("Not said").tag(OutingRating?.none)
                            ForEach(OutingRating.allCases) { Text($0.label).tag(OutingRating?.some($0)) }
                        }
                    }
                    .onDelete { offsets in
                        let list = Array(book.made.reversed()), ids = offsets.map { list[$0].id }
                        model.update { vault in ids.forEach { vault.outings.crafts.forget($0) } }
                    }
                } header: {
                    SectionHeader("Made")
                } footer: {
                    FooterText("One you loved can come up again. The rest wait four weeks.")
                }
                .lookRows()
            }
            if !book.kept.isEmpty {
                Section {
                    ForEach(book.kept) { craft in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(craft.name)
                            Text("Thought of by \(craft.by.map(BrainKind.inSentence) ?? "an AI")").font(.footnote).foregroundStyle(Brand.inkMuted)
                        }
                        .accessibilityElement(children: .combine)
                    }
                    .onDelete { offsets in
                        let ids = offsets.map { book.kept[$0].id }
                        model.update { vault in ids.forEach { vault.outings.crafts.drop($0) } }
                    }
                } header: {
                    SectionHeader("Ideas you kept")
                }
                .lookRows()
            }
        }
        .pushedTitle("Made and kept")
        .lookPage()
    }
}

/// On Home, that evening or after: how it was, once.
struct HomeCraftCard: View {
    @Environment(AppModel.self) private var model
    let card: HomeCard?
    let now: Date

    var body: some View {
        if let made = model.craftBook.toAsk(now: now, calendar: .current) {
            HomeNoteCard(card, title: "How was \(made.name.prefix(1).lowercased() + made.name.dropFirst())?", also: []) {
                HomeAnswers(title: "Say how it was", identifier: "home-craft") {
                    ForEach(OutingRating.allCases) { rating in
                        Button(rating == .notForMe ? "Not for us" : rating.label) { model.update { $0.outings.crafts.rate(made.id, rating) } }
                    }
                    Button("Skip") { model.update { $0.outings.crafts.rate(made.id, nil) } }
                }
            }
        }
    }
}

/// Under what the conversation offered: the same thing on a screen.
struct CraftTurnRows: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let found = model.crafts
        if let idea = found.making ?? (found.ideas.indices.contains(found.place) ? found.ideas[found.place] : nil) {
            NavigationLink("See every step") { CraftStepsView(idea: idea) }
            if found.making == nil { Button("Something else") { Task { await model.say("Something else") } } }
        }
        NavigationLink("Things to make") { CraftsView() }
    }
}
