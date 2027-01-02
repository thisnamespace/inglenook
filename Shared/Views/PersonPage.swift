import InglenookCore
import SwiftUI

// One page for each person (Michael, 30 Dec 2026), opened from their face in Family: a way in to everything
// Inglenook has about them, wherever it is kept. Edit is their profile. Nothing is kept here that isn't already.

struct PersonPage: View {
    @Environment(AppModel.self) private var model
    let personID: FamilyProfile.ID
    /// The words of the row that opened it, when that isn't their name.
    var title: String?

    var body: some View {
        Group {
            if let person = model.vault.profiles.profile(personID) {
                page(person)
            } else {
                Text("This person has been deleted.").navigationTitle("Family")
            }
        }
        // Deleted on their profile, which comes back to this, with Undo.
        .saysWhatHappened()
    }

    private func page(_ person: FamilyProfile) -> some View {
        let isYou = person.id == model.vault.profiles.owner, isChild = person.stage == .child
        return List {
            Section { PersonHeader(person: person, line: line(person, isYou: isYou)) }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
                .lookRows()
            Section {
                NavigationLink { PersonFoodPage(personID: person.id) } label: {
                    PlaceRow("Food and allergies", value: person.allergies.isEmpty ? nil : person.allergies.map(\.text).formatted(.list(type: .and)),
                             systemImage: "leaf")
                }
                .accessibilityIdentifier("person-food")
                NavigationLink { PersonCalendarPage(personID: person.id) } label: { PlaceRow(PersonCalendarPage.title(for: person.name, isYou: isYou), systemImage: "calendar") }
                    .accessibilityIdentifier("person-calendar")
                if isChild { childRows(person) }
                presents(person, isYou: isYou)
                collections(person)
                if !model.vault.outings.outings(for: person.id).isEmpty {
                    NavigationLink { PersonOutingsPage(person: person) } label: { PlaceRow("Days out", systemImage: "map") }
                        .accessibilityIdentifier("person-outings")
                }
                if isYou {
                    if model.mayKeepStories, !stories(person).isEmpty {
                        NavigationLink { PersonMomentsPage(person: person) } label: { PlaceRow("Memories", systemImage: "book.pages") }
                            .accessibilityIdentifier("person-stories")
                    }
                    NavigationLink { BooksView() } label: {
                        PlaceRow("My books", value: model.vault.booksAreYours && model.booksOpen ? "\(model.vault.books.books.count)" : "Off", systemImage: "books.vertical")
                    }
                    .accessibilityIdentifier("person-books")
                }
            }
            .lookRows()
            // Only once two adults have joined their phones, which this build may not offer.
            if model.familySettingsAvailable {
                Section {
                    NavigationLink { FamilySettingsView() } label: { PlaceRow("What the family shares", systemImage: "person.2") }
                }
                .lookRows()
            }
        }
        .lookPage()
        .navigationTitle(title ?? person.name)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .solidHeader()
        // The name is large on the page itself, beside the face.
        .toolbar(removing: .title)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                NavigationLink("Edit") { ProfileEditor(profileID: person.id) }
                    .accessibilityHint("Name, birthday, likes and notes")
                    .accessibilityIdentifier("person-edit")
            }
        }
    }

    // MARK: Rows

    @ViewBuilder private func childRows(_ child: FamilyProfile) -> some View {
        let stars = model.vault.stars
        if stars.on, stars.people.contains(child.name) {
            NavigationLink { ChildChoresView(person: child.name) } label: {
                PlaceRow(StarBook.title(for: child.name), value: "\(stars.total(for: child.name))", systemImage: "star")
            }
            .accessibilityIdentifier("person-stars")
        } else {
            NavigationLink { StarsSettingsView() } label: { PlaceRow(SettingsPlace.stars.title, value: "Off", systemImage: "star") }
                .accessibilityIdentifier("person-stars")
        }
        if model.clothesChildren.contains(where: { $0.id == child.id }) {
            NavigationLink { ChildClothesView(childID: child.id) } label: {
                PlaceRow(ChildClothesView.title(for: child.name), value: ClothesSays.summary(model.clothes.child(child.id)), systemImage: "tshirt")
            }
            .accessibilityIdentifier("person-clothes")
        }
        if model.mayKeepFirsts {
            NavigationLink { PersonMomentsPage(person: child) } label: { PlaceRow("Firsts and memories", systemImage: "flag") }
                .accessibilityIdentifier("person-firsts")
            let waiting = model.vault.firsts.waiting().filter { $0.childID == nil || $0.childID == child.id }.count
            NavigationLink { QuestionsView(who: nil) } label: {
                PlaceRow("Questions to ask", value: waiting == 0 ? nil : "\(waiting)", systemImage: "questionmark.bubble")
            }
            .accessibilityIdentifier("person-questions")
        }
    }

    /// Your own is only the list you wrote. Ideas for you are nobody's business on this phone.
    @ViewBuilder private func presents(_ person: FamilyProfile, isYou: Bool) -> some View {
        let wishes = model.vault.wishes.open(for: person.id).count
        if isYou {
            NavigationLink { WishListView(personID: person.id) } label: {
                PlaceRow(WishListView.title(for: person, isYours: true), value: wishes == 0 ? nil : "\(wishes)", systemImage: "gift")
            }
            .accessibilityIdentifier("person-presents")
        } else {
            NavigationLink { PersonPresentsPage(person: person) } label: { PlaceRow("Presents", systemImage: "gift") }
                .accessibilityIdentifier("person-presents")
        }
    }

    private func collections(_ person: FamilyProfile) -> some View {
        let count = model.collections(for: person).count
        return NavigationLink { PersonCollectionsPage(person: person) } label: {
            PlaceRow("Collections", value: count == 0 ? nil : "\(count)", systemImage: "square.stack.3d.up")
        }
        .accessibilityIdentifier("person-collections")
    }

    private func stories(_ person: FamilyProfile) -> [FamilyStory] { model.vault.stories.stories.filter { $0.people.contains(person.id) } }

    /// "7. School until 15:15", from what is known and what the calendar says now.
    private func line(_ person: FamilyProfile, isYou: Bool) -> String? {
        let age = person.age(on: Date(), calendar: .current).map { "\($0)" }
        let parts = [isYou ? "You" : age, now(person)].compactMap { $0 }
        return parts.isEmpty ? person.stageSaid?.label : parts.joined(separator: ". ")
    }

    private func now(_ person: FamilyProfile) -> String? {
        guard model.vault.policy.allows(.read, on: .calendar), !model.systemRefusesCalendars else { return nil }
        let now = Date()
        let theirs = model.events.filter { $0.person == person.name && !$0.isAllDay && $0.end > now && Calendar.current.isDateInToday($0.start) }
            .sorted { $0.start < $1.start }
        guard let next = theirs.first else { return nil }
        let time = Date.FormatStyle.dateTime.hour().minute()
        return next.start <= now ? "\(next.title) until \(next.end.formatted(time))" : "\(next.title) at \(next.start.formatted(time))"
    }
}

/// The face, the name and a line about now.
private struct PersonHeader: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    let person: FamilyProfile
    let line: String?

    var body: some View {
        HStack(spacing: 14) {
            // At the largest text sizes the name has the room.
            if !typeSize.isAccessibilitySize {
                PersonAvatar(person: person.name, slot: EventRowStyle.colourSlot(for: person.name, among: model.vault.people))
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(person.name)
                    .font(BrandLook.shared.display(.title, weight: .bold))
                    .foregroundStyle(Color.primary)
                if let line { Text(line).foregroundStyle(Brand.inkMuted) }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("person-header")
    }
}

// MARK: What each row opens

/// What they can't have, what they like to eat, and the meals they have somewhere else.
private struct PersonFoodPage: View {
    @Environment(AppModel.self) private var model
    let personID: FamilyProfile.ID

    var body: some View {
        Form {
            if let person = model.vault.profiles.profile(personID) {
                tags(person.tags(.allergies), "Allergies")
                tags(person.tags(.food), "Food")
                Section { NavigationLink("Change") { ProfileEditor(profileID: person.id) } }
                    .lookRows()
                if model.mealPeople.contains(where: { $0.id == person.id }) {
                    let count = model.meals.eatsElsewhere.filter { $0.person == person.id }.count
                    Section {
                        NavigationLink { EatsElsewhereView(person: person.id) } label: { ValueRow("Eats elsewhere", value: count == 0 ? "No" : "\(count)") }
                            .accessibilityIdentifier("person-eats-elsewhere")
                    } footer: {
                        let isYou = person.id == model.vault.profiles.owner
                        TipText(count == 0 ? "Meals \(isYou ? "you have" : "they have") at nursery, school or work, so the family meal is planned without \(isYou ? "you" : "them")."
                                : "The family meal is planned without \(isYou ? "you" : "them") then.")
                    }
                    .lookRows()
                }
            }
        }
        .pushedTitle("Food and allergies")
        .lookPage()
    }

    private func tags(_ tags: [ProfileTag], _ title: String) -> some View {
        Section {
            if tags.isEmpty { Text("Nothing entered").foregroundStyle(Brand.inkMuted) }
            ForEach(tags) { Text($0.text) }
        } header: {
            SectionHeader(title)
        }
        .lookRows()
    }
}

/// Their week and what they have to do.
private struct PersonCalendarPage: View {
    /// Not Calendar, which is the tab.
    static func title(for name: String, isYou: Bool) -> String { isYou ? "Your week" : "\(Possessive.of(name)) week" }

    @Environment(AppModel.self) private var model
    let personID: FamilyProfile.ID
    @State private var viewing: FamilyEvent?
    @State private var problem: String?

    var body: some View {
        let name = model.vault.profiles.profile(personID)?.name ?? ""
        let calendarOn = model.vault.policy.allows(.read, on: .calendar)
        let events = calendarOn ? model.events.filter { $0.person == name } : []
        let toDo = model.toDoBoard(for: name).sections.filter { $0.kind != .done }.flatMap(\.items)
        List {
            Section {
                if !calendarOn {
                    SourceOffRows(id: .calendar, brief: true)
                } else if model.systemRefusesCalendars {
                    SystemRefusedRows(id: .calendar, chooseAgain: false)
                } else if events.isEmpty {
                    Text("Nothing on in the next seven days").foregroundStyle(Brand.inkMuted)
                }
                ForEach(events) { event in
                    EventRow(event: event, showsDay: true, onOpen: { viewing = event })
                }
            } header: {
                SectionHeader("This week")
            }
            .lookRows()
            if !toDo.isEmpty {
                Section {
                    ForEach(toDo) { reminder in
                        ReminderRow(reminder: reminder, showsPerson: false, onError: { problem = $0 })
                    }
                } header: {
                    SectionHeader("To do")
                }
                .lookRows()
            }
        }
        .pushedTitle(Self.title(for: name, isYou: personID == model.vault.profiles.owner))
        .opensEvents($viewing)
        .saysWhatHappened()
        .stageProblem($problem)
        .lookPage()
    }
}

/// A child's firsts, and the stories someone is in.
private struct PersonMomentsPage: View {
    @Environment(AppModel.self) private var model
    let person: FamilyProfile

    var body: some View {
        let stories = model.mayKeepStories ? model.vault.stories.stories.filter { $0.people.contains(person.id) } : []
        Form {
            if person.stage == .child {
                Section {
                    NavigationLink { ChildFirstsView(childID: person.id) } label: {
                        ValueRow("\(Possessive.of(person.name)) firsts", value: "\(model.vault.firsts.firsts(of: person.id).count)")
                    }
                    .accessibilityIdentifier("person-all-firsts")
                }
                .lookRows()
            }
            Section {
                if stories.isEmpty { Text("No memories yet").foregroundStyle(Brand.inkMuted) }
                ForEach(stories) { story in NavigationLink(story.title) { StoryView(storyID: story.id) } }
            } header: {
                SectionHeader("Memories")
            } footer: {
                FooterText("Start one in Family, Memories.")
            }
            .lookRows()
        }
        .pushedTitle(person.stage == .child ? "Firsts and memories" : "Memories")
        .lookPage()
    }
}

/// Your ideas for them, which only you see, and the list they'd show anyone.
private struct PersonPresentsPage: View {
    @Environment(AppModel.self) private var model
    let person: FamilyProfile

    var body: some View {
        let gifts = model.vault.gifts, wishes = model.vault.wishes.open(for: person.id).count
        Form {
            Section {
                if let known = gifts.people.first(where: { $0.profileID == person.id }) {
                    let ideas = gifts.ideas(for: known.id).filter { $0.status == .idea }.count
                    NavigationLink { GiftPersonView(personID: known.id) } label: { ValueRow("Ideas for \(person.name)", value: ideas == 0 ? "None yet" : "\(ideas)") }
                        .accessibilityIdentifier("person-gift-ideas")
                }
                NavigationLink(SettingsPlace.gifts.title) { GiftsView() }
                    .accessibilityIdentifier("person-all-gifts")
            } footer: {
                FooterText("Only for you. Never shared with your family, and no AI sees them.")
            }
            .lookRows()
            Section {
                NavigationLink { WishListView(personID: person.id) } label: { ValueRow(WishListView.title(for: person, isYours: false), value: wishes == 0 ? "Nothing yet" : "\(wishes)") }
                    .accessibilityIdentifier("person-wish-list")
                WishListsLink()
            } footer: {
                FooterText("What they would like, in their own words.")
            }
            .lookRows()
        }
        .pushedTitle("Presents")
        .lookPage()
    }
}

/// Theirs, with a way to start one, and everyone's.
private struct PersonCollectionsPage: View {
    let person: FamilyProfile

    var body: some View {
        Form {
            PersonCollectionsSection(profile: person)
            Section { NavigationLink(SettingsPlace.collections.title) { AllCollectionsView() } }
                .lookRows()
        }
        .pushedTitle("Collections")
        .lookPage()
    }
}

/// Where they have been, and how they liked it.
private struct PersonOutingsPage: View {
    let person: FamilyProfile

    var body: some View {
        Form { PersonOutingsSection(person: person.id) }
            .pushedTitle("Days out")
            .lookPage()
    }
}
