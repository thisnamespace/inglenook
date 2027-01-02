import InglenookCore
import SwiftUI

// Gift ideas (Michael, 26 Dec 2026): for anyone, with only a name. Yours alone: never shared, never
// shown to a brain, and nothing of them on the Board, the lock screen or the widget. Reached from
// each person's page in Family, and from Home.

/// Everyone gifts are for, with a line to add an idea in a sentence.
struct GiftsView: View {
    @Environment(AppModel.self) private var model
    @State private var sentence = ""
    @State private var draft: DraftSheet?
    @State private var newPerson = ""
    @State private var addingPerson = false

    struct DraftSheet: Identifiable {
        let id = UUID()
        var draft: GiftDraft
    }

    var body: some View {
        let book = model.vault.gifts
        List {
            Section {
                AddRow("Add an idea", text: $sentence, addLabel: "Read the idea", wraps: true,
                       fieldLabel: "A gift idea") {
                    let words = sentence.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !words.isEmpty else { return }
                    draft = DraftSheet(draft: GiftSentence.read(words, book: book))
                    sentence = ""
                }
            } footer: {
                // The example is here, not in the field, where the largest text cut it to "Such as Mu".
                // With Your devices on, they go to your other devices too: gifts are one of the parts
                // that travel (`OwnDeviceSection`). Seen in the two-device test, 28 Dec 2026.
                let whereKept = model.vault.ownDevices == nil
                    ? "Only on this device and only for you."
                    : "Only for you, on this device and your others that keep in step."
                FooterText("Such as \u{201C}Mum said she'd like a blue scarf\u{201D}. \(whereKept) No AI sees them.")
            }
            .lookRows()
            Section {
                ForEach(book.people.sorted { $0.name.localizedCompare($1.name) == .orderedAscending }) { person in
                    NavigationLink { GiftPersonView(personID: person.id) } label: {
                        ValueRow(person.name, value: summary(person, book))
                    }
                }
                // The family first, by name, so nobody in People is typed again.
                let family = model.vault.familyWithoutGifts
                if family.isEmpty {
                    // A button, not a second field: the page had two add fields, each with its own
                    // button, and the idea above adds its person anyway (two-device test, 28 Dec 2026).
                    Button("Add someone with no ideas yet") { addingPerson = true }
                } else {
                    Menu("Add someone with no ideas yet") {
                        ForEach(family) { person in
                            Button(person.name) { model.update { vault in _ = vault.gifts.addPerson(named: person.name, profiles: vault.profiles) } }
                        }
                        Button("Someone else") { addingPerson = true }
                    }
                }
            } header: {
                SectionHeader("Who for")
            }
            .lookRows()
            Section { WishListsLink() }
                .lookRows()
            if !book.ideas.isEmpty {
                Section {
                    ShareLink("Export as a spreadsheet", item: book.exportCSV())
                } footer: {
                    FooterText("Holds every idea, and what you have bought. It goes wherever you send it.")
                }
                .lookRows()
            }
        }
        .pushedTitle("Gift ideas")
        .sheet(item: $draft) { GiftDraftView(draft: $0.draft).talksInFront() }
        .alert("Add someone", isPresented: $addingPerson) {
            TextField("Their name", text: $newPerson)
            Button("Add") {
                let name = newPerson
                model.update { vault in _ = vault.gifts.addPerson(named: name, profiles: vault.profiles) }
                newPerson = ""
            }
            Button("Cancel", role: .cancel) { newPerson = "" }
        }
        .lookPage()
    }

    private func summary(_ person: GiftPerson, _ book: GiftBook) -> String {
        let ideas = book.ideas(for: person.id).filter { $0.status == .idea }.count
        return ideas == 0 ? "No ideas yet" : ideas == 1 ? "1 idea" : "\(ideas) ideas"
    }
}

/// An idea read from a sentence, to check and finish before it is kept.
struct GiftDraftView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var draft: GiftDraft
    @State private var who = ""
    @State private var what = ""
    @State private var price = ""
    @State private var problem: String?

    private var priceIsWrong: Bool { !price.isEmpty && Bills.pence(from: price) == nil }

    /// Every box on the form, kept across a lock and put back (`KeptTyped`).
    private struct Typed: Codable, Equatable {
        var who: String
        var what: String
        var size: String?
        var price: String
    }

    private var typed: Typed {
        get { Typed(who: who, what: what, size: draft.size, price: price) }
        nonmutating set {
            who = newValue.who
            what = newValue.what
            draft.size = newValue.size
            price = newValue.price
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                if case .whichPerson(let ids) = draft.question {
                    Section {
                        ForEach(ids.compactMap(model.vault.gifts.person)) { person in
                            Button(person.name) {
                                draft.choose(person)
                                who = person.name
                            }
                        }
                    } header: {
                        SectionHeader("Which one do you mean?")
                    }
                    .lookRows()
                }
                Section {
                    TextField("Who it's for", text: $who)
                    let family = who.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? model.vault.ownerChoices.filter { $0.id != model.vault.profiles.owner } : []
                    if !family.isEmpty {
                        Menu("Someone in the family") {
                            ForEach(family) { person in Button(person.name) { who = person.name } }
                        }
                    }
                    TextField("What they'd like", text: $what, axis: .vertical)
                    TextField("Size, if it matters", text: optional(\.size))
                    if (draft.size ?? "").isEmpty, let worn = model.vault.giftSize(for: who, what: what) {
                        Button("Use \(worn), what they wear now") { draft.size = worn }
                            .accessibilityIdentifier("gift-worn-size")
                    }
                    TextField("Price, if you know it", text: $price)
                        #if os(iOS)
                        .keyboardType(.decimalPad)
                        .numberPadDone()
                        #endif
                    if priceIsWrong { NoticeRow("Type an amount such as 24.99.", kind: .warning) }
                }
                .lookRows()
                if let problem { Section { NoticeRow(problem, kind: .problem) }
                .lookRows() }
            }
            .lookPage()
            .navigationTitle("Gift idea")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .wayOut(keeping: Binding(get: { typed }, set: { typed = $0 }), as: .gift, mayKeep: draft.source == .typed) { $0.what }
            .saveButton("Add", missing: WhatIsMissing.gift(who: who, what: what, priceIsWrong: priceIsWrong), action: add)
            .onAppear {
                who = draft.personID.flatMap { model.vault.gifts.person($0)?.name } ?? draft.who
                what = draft.what
                price = draft.pricePence.map { String(GiftPrice.text($0).dropFirst()) } ?? ""
            }
        }
        #if os(macOS)
        .frame(minWidth: 400, minHeight: 320)
        #endif
    }

    private func optional(_ path: WritableKeyPath<GiftDraft, String?>) -> Binding<String> {
        Binding(get: { draft[keyPath: path] ?? "" }, set: { draft[keyPath: path] = $0.isEmpty ? nil : $0 })
    }

    private func add() {
        var done = draft
        // What is in the fields is what is kept, whatever the sentence was read as.
        let person = model.vault.gifts.people(named: who).first { isSame(who, $0.name) }
        done.personID = person?.id
        done.who = who
        done.what = what
        done.pricePence = Bills.pence(from: price)
        done.question = nil
        var added = false
        model.update { vault in added = vault.gifts.add(done, profiles: vault.profiles) != nil }
        if added { dismiss() } else { problem = "Inglenook couldn't keep that. Try a shorter name, or delete an old idea first." }
    }

    /// The same name, whatever its case and spaces.
    private func isSame(_ typed: String, _ name: String) -> Bool {
        typed.trimmingCharacters(in: .whitespacesAndNewlines).localizedCaseInsensitiveCompare(name) == .orderedSame
    }
}

/// One person's ideas, what was bought and what was given, with their birthday.
struct GiftPersonView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let personID: GiftPerson.ID
    @State private var adding: GiftsView.DraftSheet?
    @State private var buying: Buying?
    @State private var confirmingDelete = false
    @State private var budget = ""

    /// An idea about to be marked Bought that they may have already.
    private struct Buying: Identifiable {
        let idea: GiftIdea
        let warning: String
        var id: GiftIdea.ID { idea.id }
    }

    var body: some View {
        if let person = model.vault.gifts.person(personID) {
            list(person)
        } else {
            Text("This person has been deleted.").navigationTitle("Gift ideas")
        }
    }

    private func list(_ person: GiftPerson) -> some View {
        let book = model.vault.gifts
        let ideas = book.ideas(for: person.id)
        let open = ideas.filter { $0.status == .idea }
        let done = ideas.filter { $0.status != .idea }.sorted { ($0.status.date ?? .distantPast) > ($1.status.date ?? .distantPast) }
        return List {
            Section {
                ForEach(open) { idea in
                    VStack(alignment: .leading, spacing: 8) {
                        words(idea)
                        // Under the words: beside them the two wrap badly at large text.
                        Button("I've bought it") { buy(idea) }
                            .buttonStyle(.bordered)
                            .accessibilityLabel("I've bought \(idea.what)")
                    }
                    .padding(.vertical, 4)
                }
                .onDelete { delete($0, from: open) }
                Button("Add an idea", systemImage: "plus") {
                    var draft = GiftSentence.read("", book: book)
                    draft.personID = person.id
                    draft.who = person.name
                    adding = GiftsView.DraftSheet(draft: draft)
                }
            } header: {
                SectionHeader("Ideas")
            }
            .lookRows()
            suggestions(person)
            if !done.isEmpty {
                Section {
                    ForEach(done) { idea in
                        VStack(alignment: .leading, spacing: 8) {
                            words(idea)
                            if case .bought(_, let occasion) = idea.status {
                                Button("I've given it") { model.update { $0.gifts.setStatus(.given(on: Date(), for: occasion), of: idea.id) } }
                                    .buttonStyle(.bordered)
                                    .accessibilityLabel("I've given \(idea.what)")
                            }
                        }
                        .padding(.vertical, 4)
                    }
                    .onDelete { delete($0, from: done) }
                } header: {
                    SectionHeader("Bought and given")
                } footer: {
                    FooterText("Kept so nothing is bought twice.")
                }
                .lookRows()
            }
            birthday(person)
            Section {
                DangerButton("Delete \(Possessive.of(person.name)) gift ideas") { confirmingDelete = true }
            }
            .lookRows()
        }
        .pushedTitle("Ideas for \(person.name)")
        .sheet(item: $adding) { GiftDraftView(draft: $0.draft).talksInFront() }
        .confirmationDialog(buying?.warning ?? "", isPresented: Binding(get: { buying != nil }, set: { if !$0 { buying = nil } }),
                            titleVisibility: .visible, presenting: buying) { buying in
            Button("Mark it bought anyway") { mark(buying.idea) }
        }
        .confirmationDialog("Delete \(person.name) and every idea for them?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                model.update { $0.gifts.deletePerson(person.id) }
                dismiss()
            }
        } message: {
            Text("What you've bought and given goes too. Their profile in People isn't touched.")
        }
        .lookPage()
    }

    /// Plain code on this device: their ideas, gaps in their collections and what they like. The list
    /// shows only once an amount is typed: before that it would repeat the ideas above.
    private func suggestions(_ person: GiftPerson) -> some View {
        let profile = person.profileID.flatMap(model.vault.profiles.profile)
        let gaps = (profile.map(model.collections) ?? []).flatMap { collection in
            collection.missing().map { GiftGap(what: $0.name, pricePence: $0.knownPence, collection: collection.name) }
        }
        let budgetPence = Bills.pence(from: budget)
        let found = GiftPlanner.suggest(for: person, in: model.vault.gifts, budgetPence: budgetPence, gaps: gaps,
                                        profileLikes: (profile?.likes ?? []).map(\.text))
        let typed = budgetPence != nil
        return Section {
            TextField("Most you'd spend", text: $budget)
                #if os(iOS)
                .keyboardType(.decimalPad)
                .numberPadDone()
                #endif
            if typed {
                ForEach(found, id: \.self) { Text($0.line) }
                if found.isEmpty { Text("Nothing to go on yet. Add an idea, or what they like on their page in People.").foregroundStyle(Brand.inkMuted) }
            }
        } header: {
            SectionHeader("What could I get?")
        } footer: {
            if !typed {
                FooterText("Type an amount to see what fits it.")
            }
        }
        .lookRows()
    }

    private func words(_ idea: GiftIdea) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(idea.described)
            Text(detail(idea)).font(.footnote).foregroundStyle(Brand.inkMuted)
        }
        .accessibilityElement(children: .combine)
    }

    /// "£24.99. Said 3 March 2027. You added it", or "Given 25 December 2026, Christmas".
    private func detail(_ idea: GiftIdea) -> String {
        func day(_ date: Date) -> String { date.formatted(.dateTime.day().month(.wide).year()) }
        var parts: [String] = []
        if let date = idea.status.date {
            parts.append("\(idea.status.label) \(day(date))" + (idea.status.occasion.map { ", \($0.label)" } ?? ""))
        } else {
            if let price = idea.pricePence { parts.append(GiftPrice.text(price)) }
            if let said = idea.saidAt { parts.append("Said \(day(said))") }
            parts.append(idea.source.provenance)
        }
        return parts.joined(separator: ". ")
    }

    private static let months = MonthNames.all()

    @ViewBuilder private func birthday(_ person: GiftPerson) -> some View {
        Section {
            Picker("Birthday month", selection: Binding(
                get: { person.birthday?.month },
                set: { month in set(person, day: person.birthday?.day ?? 1, month: month) })) {
                // Home counts down to the calendar's, so this doesn't say there is none.
                let onCalendar = person.birthday == nil ? model.birthdayOnCalendar(of: person) : nil
                Text(onCalendar.map { "\($0.formatted(.dateTime.day().month(.abbreviated))), on your calendar" } ?? "Not set").tag(Int?.none)
                ForEach(1...12, id: \.self) { Text(Self.months[$0 - 1]).tag(Int?.some($0)) }
            }
            if let birthday = person.birthday {
                Stepper(value: Binding(get: { birthday.day }, set: { set(person, day: $0, month: birthday.month) }), in: 1...31) {
                    Text("Day: \(birthday.day)")
                }
            }
        } footer: {
            FooterText("Home reminds you 3 weeks before a birthday, and from the middle of November for Christmas.")
        }
        .lookRows()
    }

    private func set(_ person: GiftPerson, day: Int, month: Int?) {
        // A day the month doesn't have is left as it was.
        let birthday = month.flatMap { GiftBirthday(day: day, month: $0) ?? GiftBirthday(day: 28, month: $0) }
        model.update { vault in
            guard let index = vault.gifts.people.firstIndex(where: { $0.id == person.id }) else { return }
            vault.gifts.people[index].birthday = birthday
        }
    }

    private func buy(_ idea: GiftIdea) {
        let gaps = model.vault.collections.collections.contains {
            $0.profileID != nil && $0.profileID == model.vault.gifts.person(personID)?.profileID && $0.item(matching: idea.what)?.state == .have
        }
        if let warning = model.vault.gifts.warning(beforeBuying: idea.id) {
            buying = Buying(idea: idea, warning: warning)
        } else if gaps {
            buying = Buying(idea: idea, warning: "They already have \(idea.what), going by their collection.")
        } else {
            mark(idea)
        }
    }

    private func mark(_ idea: GiftIdea) {
        model.update { $0.gifts.setStatus(.bought(on: Date(), for: idea.occasion), of: idea.id) }
    }

    private func delete(_ offsets: IndexSet, from ideas: [GiftIdea]) {
        let ids = offsets.map { ideas[$0].id }
        model.update { vault in ids.forEach { vault.gifts.deleteIdea($0) } }
    }
}

/// On Home, only on this device and only while unlocked: a birthday or Christmas coming, for someone
/// with gift ideas. A tap opens their ideas, and it asks once.
struct HomeGiftCard: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeDoor.self) private var door
    let card: HomeCard?

    var body: some View {
        if let prompt = model.giftPrompt {
            HomeNoteCard(card, title: prompt.text, lines: [HomeNoteLine(words: "Only you see this")], identifier: "home-gift", open: { door.page = .gifts(prompt.personID) },
                     also: [HomeNoteChoice("Not now", "clock") { model.update { GiftPrompts.dismiss(prompt, in: &$0.gifts) } }])
        }
    }
}
