import InglenookCore
import SwiftUI

// Wish lists (`WishBook`): what someone would like, the most they'd pay and the prices seen. A price is looked
// for with web search, the way Look for a better deal does it (`AppModel.lookForDeal`), and kept only on a tap.

/// Everyone's wish lists.
struct WishListsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let people = model.vault.profiles.people
        List {
            if people.isEmpty {
                Section {
                    EmptyState(title: "Who is in the family?", systemImage: "person.2", message: "Add people in Settings, People, and each can have a wish list.")
                    NavigationLink("Open People") { PeopleView() }
                }
                .lookRows()
            } else {
                Section {
                    ForEach(people) { person in
                        NavigationLink { WishListView(personID: person.id) } label: {
                            ValueRow(person.name, value: Self.count(model.vault.wishes.open(for: person.id).count))
                        }
                    }
                } footer: {
                    FooterText("Yours to share if you choose. Gift ideas are kept apart, only for you, and never show here.")
                }
                .lookRows()
            }
            LeftBehindWishesSection()
        }
        .pushedTitle("Wish lists")
        .lookPage()
    }

    static func count(_ wishes: Int) -> String { wishes == 0 ? "Nothing yet" : wishes == 1 ? "1 thing" : "\(wishes) things" }
}

/// One person's wish list.
struct WishListView: View {
    @Environment(AppModel.self) private var model
    let personID: FamilyProfile.ID
    @State private var newWish = ""

    var body: some View {
        if let person = model.vault.profiles.profile(personID) {
            list(person)
        } else {
            Text("This person has been deleted.").navigationTitle("Wish list")
        }
    }

    private func list(_ person: FamilyProfile) -> some View {
        let open = model.vault.wishes.open(for: personID), got = model.vault.wishes.got(by: personID)
        return List {
            Section {
                ForEach(open) { wish in
                    NavigationLink { WishView(wishID: wish.id) } label: { WishRow(wish: wish) }
                }
                .onDelete { delete($0, from: open) }
                AddRow("Something they'd like", text: $newWish, addLabel: "Add to the wish list", wraps: true, fieldLabel: "A new wish") {
                    let words = newWish
                    model.update { vault in _ = vault.wishes.add(words, for: personID) }
                    newWish = ""
                }
            } footer: {
                FooterText("Open one to say the most you'd pay and to look for its price. No AI sees the list.")
            }
            .lookRows()
            if !open.isEmpty {
                Section {
                    ShareLink("Share this list", item: model.vault.wishes.shareText(for: person))
                } footer: {
                    FooterText("Sends what is on it and about what each costs, not the most you'd pay. Gift ideas and what anyone has bought are never in it. It goes wherever you send it.")
                }
                .lookRows()
            }
            if !got.isEmpty {
                Section {
                    ForEach(got) { wish in
                        NavigationLink { WishView(wishID: wish.id) } label: { Text(wish.what) }
                    }
                    .onDelete { delete($0, from: got) }
                } header: {
                    SectionHeader("Got it")
                }
                .lookRows()
            }
        }
        .pushedTitle("\(Possessive.of(person.name)) wish list")
        .lookPage()
    }

    private func delete(_ offsets: IndexSet, from wishes: [Wish]) {
        let ids = offsets.map { wishes[$0].id }
        model.update { vault in ids.forEach { vault.wishes.delete($0) } }
    }
}

/// A wish, and how its price stands.
private struct WishRow: View {
    let wish: Wish

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(wish.what)
            if let line = wish.priceLine() {
                if wish.isAtTarget {
                    Label(line, systemImage: "checkmark.circle").font(.footnote).foregroundStyle(Brand.tileInk)
                } else {
                    Text(line).font(.footnote).foregroundStyle(Brand.inkMuted)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// One wish: what it is, the most you'd pay, the prices seen, and a look for one.
struct WishView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let wishID: Wish.ID
    @State private var loaded = false
    @State private var what = ""
    @State private var target = ""
    @State private var words = ""
    @State private var looking = false
    @State private var look: AppModel.DealLook?
    @State private var notice: String?

    private var targetIsWrong: Bool { !target.isEmpty && Bills.pence(from: target) == nil }

    var body: some View {
        if let wish = model.vault.wishes.wish(wishID) {
            form(wish)
        } else {
            Text("This has been deleted.").navigationTitle("Wish")
        }
    }

    private func form(_ wish: Wish) -> some View {
        Form {
            Section {
                TextField("What it is", text: $what, axis: .vertical)
                    .onSubmit(save)
                TextField("The most you'd pay, such as 20", text: $target)
                    .accessibilityLabel("The most you'd pay, in pounds")
                    #if os(iOS)
                    .keyboardType(.decimalPad)
                    .numberPadDone()
                    #endif
                    .onChange(of: target) { if loaded, !targetIsWrong { save() } }
                if targetIsWrong { NoticeRow("Type an amount such as 24.99.", kind: .warning) }
                if wish.isAtTarget { NoticeRow("A price seen is within it", kind: .done) }
            }
            .lookRows()

            if !wish.seen.isEmpty {
                let seen = wish.pricesNewestFirst
                Section {
                    ForEach(seen, id: \.self) { price in
                        ValueRow(price.shop, value: "\(GiftPrice.text(price.pence)), \(PriceCheck.dayText(price.seenAt))")
                    }
                    .onDelete { offsets in
                        let gone = offsets.map { seen[$0] }
                        model.update { vault in vault.wishes.change(wishID) { wish in gone.forEach { wish.forget($0) } } }
                    }
                } header: {
                    SectionHeader("Prices seen")
                } footer: {
                    TipText("The last from each shop. Swipe to forget one.")
                }
                .lookRows()
            }

            lookForOne
            switch look {
            case .found(let sent, let results): found(results, sent: sent)
            case .stopped(let why): Section { NoticeRow(why, kind: .problem) }.lookRows()
            case nil: EmptyView()
            }

            Section {
                Button(wish.gotAt == nil ? "They have it now" : "Put it back on the list") {
                    model.update { $0.wishes.change(wishID) { $0.gotAt = $0.gotAt == nil ? Date() : nil } }
                }
                Button("Keep it as a gift idea too") { keepAsGift(wish) }
                if let notice { NoticeRow(notice, kind: .done) }
                Button("Delete", role: .destructive) {
                    model.update { $0.wishes.delete(wishID) }
                    dismiss()
                }
            } footer: {
                FooterText("A gift idea is only for you: nothing about it shows on this list or goes with it.")
            }
            .lookRows()
        }
        .pushedTitle("Wish")
        .scrollDismissesKeyboard(.immediately)
        .onAppear {
            guard !loaded else { return }
            what = wish.what
            target = wish.targetPence.map { String(GiftPrice.text($0).dropFirst()) } ?? ""
            words = wish.searchWords
            // After the fields' own changes, so opening it saves nothing.
            Task { loaded = true }
        }
        .onDisappear(perform: save)
        .lookPage()
    }

    // MARK: A look for its price

    private var lookForOne: some View {
        Section {
            TextField("What to search for", text: $words, axis: .vertical)
                .lineLimit(1...4)
                .accessibilityLabel("Words to search for")
                .accessibilityIdentifier("wish-words")
                .disabled(looking)
            if let problem = model.webSearchProblem, !looking {
                NoticeRow(problem, kind: .warning)
                SourceSettingsLink(id: .webSearch) { Text("Open Web search") }
            } else {
                Button(model.dealSearcher.map { "Look with \($0)" } ?? "Look", systemImage: "magnifyingglass") { Task { await start() } }
                    .disabled(looking || words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityIdentifier("wish-look")
            }
            if looking { ProgressView("Looking") }
        } header: {
            SectionHeader("Look for its price")
        } footer: {
            FooterText("Only these words go. Never who it's for or what you'd pay.")
        }
        .lookRows()
    }

    private func found(_ results: [WebResult], sent: String) -> some View {
        Section {
            if results.isEmpty { Text("Nothing came back with a page to show.") }
            ForEach(results) { result in
                VStack(alignment: .leading, spacing: 2) {
                    Text(result.shop)
                    Text(result.what).foregroundStyle(Brand.inkMuted)
                    Text(result.price ?? "No price shown").foregroundStyle(Brand.inkMuted)
                }
                .accessibilityElement(children: .combine)
                if let url = URL(string: result.url) {
                    Link("See it at \(result.shop)", destination: url)
                        .accessibilityHint("Opens the page in your browser")
                }
                if let pence = result.price.flatMap({ WishPrice.pence(in: $0) }) {
                    Button("Keep this price") {
                        model.update { $0.wishes.change(wishID) { $0.see(WishPrice(pence: pence, shop: result.shop, seenAt: result.seenAt)) } }
                    }
                    .accessibilityLabel("Keep the price at \(result.shop)")
                }
            }
        } header: {
            SectionHeader("Found on the web")
        } footer: {
            FooterText("Sent: \"\(sent)\". Check the price on the page before you buy.")
        }
        .lookRows()
    }

    private func start() async {
        looking = true
        look = nil
        look = await model.lookForDeal(words)
        looking = false
    }

    // MARK: Saving

    private func save() {
        guard loaded, let wish = model.vault.wishes.wish(wishID) else { return }
        var changed = Wish(id: wish.id, person: wish.person, what: what, targetPence: targetIsWrong ? wish.targetPence : Bills.pence(from: target),
                           seen: wish.seen, addedAt: wish.addedAt, gotAt: wish.gotAt)
        if changed.what.isEmpty { changed.what = wish.what }
        guard changed != wish else { return }
        model.update { $0.wishes.change(wishID) { $0 = changed } }
    }

    private func keepAsGift(_ wish: Wish) {
        guard let name = model.vault.profiles.profile(wish.person)?.name else { return }
        var kept = false
        model.update { vault in
            guard let person = vault.gifts.addPerson(named: name, profiles: vault.profiles), vault.gifts.ideas.count < GiftBook.maxIdeas,
                  !vault.gifts.ideas(for: person.id).contains(where: { $0.what == wish.what }) else { return }
            vault.gifts.ideas.append(GiftIdea(personID: person.id, what: wish.what, pricePence: wish.lowest?.pence))
            kept = true
        }
        notice = kept ? "Kept in Gift ideas, only for you" : "It's in Gift ideas already"
    }
}

/// The way in from Settings, People.
struct WishListsLink: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let open = model.vault.wishes.wishes.filter { $0.gotAt == nil }.count
        NavigationLink { WishListsView() } label: { ValueRow("Wish lists", value: open == 0 ? "None yet" : String(open)) }
    }
}

/// On a person's page.
struct PersonWishesSection: View {
    @Environment(AppModel.self) private var model
    let profile: FamilyProfile

    var body: some View {
        Section {
            NavigationLink { WishListView(personID: profile.id) } label: {
                ValueRow("Wish list", value: WishListsView.count(model.vault.wishes.open(for: profile.id).count))
            }
        }
        .lookRows()
    }
}

/// What Inglenook knows: everyone's wishes, each list opened to change or delete (rule 6).
struct WishesKnownSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let wishes = model.vault.wishes.wishes
        let people = model.vault.profiles.people.filter { person in wishes.contains { $0.person == person.id } }
        if !people.isEmpty {
            Section {
                ForEach(people) { person in
                    NavigationLink { WishListView(personID: person.id) } label: {
                        ValueRow("\(Possessive.of(person.name)) wish list", value: "\(wishes.filter { $0.person == person.id }.count)")
                    }
                }
            } footer: {
                FooterText("What each person would like, the most you'd pay and the prices you kept. No AI sees these.")
            }
            .lookRows()
        }
    }
}

/// Wishes for someone no longer in People, to read or delete. Nothing there as a rule.
struct LeftBehindWishesSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let wishes = model.vault.wishes.leftBehind(by: model.vault.profiles.people)
        if !wishes.isEmpty {
            Section {
                ForEach(wishes) { wish in
                    NavigationLink { WishView(wishID: wish.id) } label: { Text(wish.what) }
                }
                .onDelete { offsets in
                    let ids = offsets.map { wishes[$0].id }
                    model.update { vault in ids.forEach { vault.wishes.delete($0) } }
                }
            } header: {
                SectionHeader("Wishes for someone you deleted")
            }
            .lookRows()
        }
    }
}

/// The first person's list, or the first thing on it, for a shot (`SettingsScreen`).
struct FirstWishScreen: View {
    @Environment(AppModel.self) private var model
    let whole: Bool

    var body: some View {
        if let wish = model.vault.wishes.wishes.first {
            if whole { WishListView(personID: wish.person) } else { WishView(wishID: wish.id) }
        } else if let person = model.vault.profiles.people.first {
            WishListView(personID: person.id)
        }
    }
}
