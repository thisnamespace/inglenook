import Foundation

// Recently deleted (Pip's decision, 2 Jan 2027). What the person deletes from Inglenook goes here for 30 days, so it can
// be put back: recipes, gift ideas, collections, books, firsts, stories, visitors, family aims, people and reminders.
// Events have had a list of their own since 1 Jan (`DeletedEvents`), and past conversations theirs (`ConversationShelf`).
// Like those, this is in the vault on this device only: no brain, no other device, no encrypted copy, no widget and no
// search. Listed in What Inglenook knows, with Clear (rule 6).

/// How often a deleted reminder came round, as it can be written down. The numbers are EventKit's own.
public struct KeptRepeat: Codable, Sendable, Equatable {
    public struct Weekday: Codable, Sendable, Equatable {
        public var day: Int
        /// The week of the month or year: 1 is the first, -1 the last, 0 every one.
        public var week: Int
        public init(day: Int, week: Int) { self.day = day; self.week = week }
    }

    public var frequency: Int
    public var interval: Int
    public var weekdays: [Weekday]
    public var daysOfMonth: [Int]
    public var months: [Int]
    public var weeksOfYear: [Int]
    public var daysOfYear: [Int]
    public var positions: [Int]
    public var until: Date?
    public var times: Int?

    public init(frequency: Int, interval: Int, weekdays: [Weekday] = [], daysOfMonth: [Int] = [], months: [Int] = [], weeksOfYear: [Int] = [],
                daysOfYear: [Int] = [], positions: [Int] = [], until: Date? = nil, times: Int? = nil) {
        self.frequency = frequency
        self.interval = interval
        self.weekdays = weekdays
        self.daysOfMonth = daysOfMonth
        self.months = months
        self.weeksOfYear = weeksOfYear
        self.daysOfYear = daysOfYear
        self.positions = positions
        self.until = until
        self.times = times
    }
}

/// A reminder as it was just before it was deleted: everything iOS shows of it that can be put back.
public struct DeletedReminderCopy: Codable, Sendable, Equatable {
    public var title: String
    public var listID: String
    public var listName: String
    public var due: DateComponents?
    public var start: DateComponents?
    public var notes: String?
    public var location: String?
    public var url: String?
    public var timeZoneID: String?
    public var priority: Int
    public var alarms: [KeptAlarm]
    public var repeats: [KeptRepeat]
    public var completed: Date?
    /// Inglenook's own note, where it was a bill. With the money lock on it has no amount in it, only where they are.
    public var billNote: DueExtras?

    public init(title: String, listID: String, listName: String, due: DateComponents? = nil, start: DateComponents? = nil, notes: String? = nil,
                location: String? = nil, url: String? = nil, timeZoneID: String? = nil, priority: Int = 0, alarms: [KeptAlarm] = [],
                repeats: [KeptRepeat] = [], completed: Date? = nil, billNote: DueExtras? = nil) {
        self.title = title
        self.listID = listID
        self.listName = listName
        self.due = due
        self.start = start
        self.notes = notes
        self.location = location
        self.url = url
        self.timeZoneID = timeZoneID
        self.priority = priority
        self.alarms = alarms
        self.repeats = repeats
        self.completed = completed
        self.billNote = billNote
    }
}

/// Something deleted, whole.
public struct DeletedThing: Codable, Sendable, Equatable, Identifiable {
    /// A dish on the meal plan that was cooked from a deleted recipe, and its swaps that were.
    public struct RecipeLinks: Codable, Sendable, Equatable {
        var dishes: [UUID] = []
        var swaps: [UUID] = []
        var favourites: [UUID] = []
    }

    public struct Person: Codable, Sendable, Equatable {
        var profile: FamilyProfile
        var index: Int
        var wishes: [Wish]
        var clothes: ChildClothes?
        var outgrown: [GrownOutOf]
        /// The calendars that were theirs, by identifier.
        var calendars: [String]
    }

    public enum What: Codable, Sendable, Equatable {
        case recipe(Recipe, links: RecipeLinks)
        case giftIdea(GiftIdea)
        case giftPerson(GiftPerson, ideas: [GiftIdea])
        case collection(ItemCollection)
        case collectionItem(CollectionItem, collection: UUID, name: String, index: Int)
        case book(Book)
        case first(ChildFirst)
        case question(ChildQuestion)
        case story(FamilyStory, moments: [StoryMoment], passed: [String])
        case moment(StoryMoment, story: String)
        case visitor(Visitor, visits: [Visit], answered: [String])
        case aim(FamilyAim)
        case reminder(DeletedReminderCopy)
        case person(Person)
    }

    public var id: UUID
    public var deletedAt: Date
    public var what: What
    /// Whose device it was deleted on, for what only they may see.
    public var by: FamilyProfile.ID?

    public init(id: UUID = UUID(), deletedAt: Date, what: What, by: FamilyProfile.ID? = nil) {
        self.id = id
        self.deletedAt = deletedAt
        self.what = what
        self.by = by
    }

    /// As the list shows it.
    public var title: String {
        switch what {
        case .recipe(let recipe, _): recipe.title
        case .giftIdea(let idea): idea.what
        case .giftPerson(let person, _): person.name
        case .collection(let collection): collection.name
        case .collectionItem(let item, _, _, _): item.name
        case .book(let book): book.title
        case .first(let first): first.line
        case .question(let question): question.text
        case .story(let story, _, _): story.title
        case .moment(let moment, _): [moment.title, moment.words].first { !$0.isEmpty } ?? "Something from \(moment.when)"
        case .visitor(let visitor, _, _): visitor.name
        case .aim(let aim): aim.title
        case .reminder(let copy): copy.title
        case .person(let person): person.profile.name
        }
    }

    /// What kind of thing it is, under its title.
    public var kind: String {
        switch what {
        case .recipe: "Recipe"
        case .giftIdea: "Gift idea"
        case .giftPerson(_, let ideas): ideas.isEmpty ? "Someone in Gifts" : "Someone in Gifts, with \(ideas.count) \(ideas.count == 1 ? "idea" : "ideas")"
        case .collection(let collection): "Collection, with \(collection.items.count) \(collection.items.count == 1 ? "thing" : "things")"
        case .collectionItem(_, _, let name, _): "From \(name)"
        case .book: "Book"
        case .first: "A first"
        case .question: "Question to ask"
        case .story: "Story"
        case .moment(_, let story): "From \(story)"
        case .visitor: "Visitor"
        case .aim: "Family aim"
        case .reminder(let copy): copy.listName.isEmpty ? "Reminder" : "Reminder, \(copy.listName)"
        case .person: "Person"
        }
    }

    /// Only whoever deleted it may see it: it was marked Only me or Just me.
    public var isPrivate: Bool {
        switch what {
        case .book: true
        case .first(let first): first.justMe
        case .question(let question): question.justMe
        case .story(let story, _, _): story.justMe
        case .moment(let moment, _): moment.justMe
        default: false
        }
    }

    /// What can't be put back with it.
    public var lost: String? {
        switch what {
        case .reminder: "Any tags, pictures and subtasks it had can't be put back: iOS doesn't show them to Inglenook."
        case .person: "Their place in meals, food tracking, days out and family aims can't be put back."
        default: nil
        }
    }

    /// The pictures sealed beside the vault that it still needs.
    var pictureIDs: Set<ItemPicture.ID> {
        switch what {
        case .collection(let collection): CollectionBook(collections: [collection]).pictureIDs
        case .collectionItem(let item, _, let name, _): CollectionBook(collections: [ItemCollection(name: name, owner: "", items: [item])]).pictureIDs
        default: []
        }
    }
}

public struct DeletedThings: Codable, Sendable, Equatable {
    public static let empty = DeletedThings()
    public static let days = DeletedEvents.days
    /// The most kept. Past it the ones deleted longest ago go first.
    public static let most = 500

    /// In the order they were deleted, so a clock put back changes nothing.
    public private(set) var items: [DeletedThing] = []

    public init() {}

    enum CodingKeys: String, CodingKey { case items }

    /// One this version can't read is dropped, and the rest are kept (`VaultLoss` keeps the file).
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        items = ((try? c.decodeIfPresent([Lenient<DeletedThing>].self, forKey: .items)) ?? []).compactMap(\.value)
    }

    public subscript(_ id: DeletedThing.ID) -> DeletedThing? { items.first { $0.id == id } }

    /// Those this person may see, the newest first. One they can't see still goes when its time is up.
    public func newestFirst(for owner: FamilyProfile.ID?) -> [DeletedThing] {
        items.reversed().filter { !$0.isPrivate || $0.by == owner }
    }

    public mutating func keep(_ thing: DeletedThing) {
        items.removeAll { $0.id == thing.id }
        items.append(thing)
        if items.count > Self.most { items.removeFirst(items.count - Self.most) }
    }

    public mutating func remove(_ id: DeletedThing.ID) { items.removeAll { $0.id == id } }

    /// Clears what this person can see.
    public mutating func clear(for owner: FamilyProfile.ID?) {
        let seen = Set(newestFirst(for: owner).map(\.id))
        items.removeAll { seen.contains($0.id) }
    }

    /// Takes out those whose time is up. One deleted later than now, after the clock was put back, is counted from now.
    public mutating func tidy(now: Date, calendar: Calendar = .current) {
        for index in items.indices where items[index].deletedAt > now { items[index].deletedAt = now }
        items.removeAll { Self.goes($0.deletedAt, calendar: calendar) <= now }
    }

    public static func goes(_ deletedAt: Date, calendar: Calendar = .current) -> Date {
        calendar.date(byAdding: .day, value: days, to: deletedAt) ?? deletedAt.addingTimeInterval(Double(days) * 24 * 60 * 60)
    }

    /// "Goes tomorrow", "12 days left".
    public static func left(_ deletedAt: Date, now: Date, calendar: Calendar = .current) -> String {
        let goes = calendar.startOfDay(for: goes(deletedAt, calendar: calendar)), today = calendar.startOfDay(for: now)
        let count = max(0, calendar.dateComponents([.day], from: today, to: goes).day ?? 0)
        return count == 0 ? "Goes today" : count == 1 ? "Goes tomorrow" : "\(count) days left"
    }

    /// With the money lock on, no bill's amounts stay out here. The locked store has them for a month.
    public mutating func hideAmounts() {
        for index in items.indices {
            guard case .reminder(var copy) = items[index].what, let note = copy.billNote else { continue }
            copy.billNote = MoneyStore.hiding(["note": note])["note"]
            items[index].what = .reminder(copy)
        }
    }

    public static let known = "What you delete in Inglenook is kept for \(days) days on this device, so you can put it back. No AI sees it."
    /// Beside Delete, where there is no second question.
    public static let beside = "It goes to Recently deleted for \(days) days."
}

// MARK: Deleting and putting back

/// Something of Inglenook's own to delete.
public enum Deletion: Sendable, Hashable {
    case recipe(Recipe.ID)
    case giftIdea(GiftIdea.ID)
    case giftPerson(GiftPerson.ID)
    case collection(ItemCollection.ID)
    case collectionItem(CollectionItem.ID, from: ItemCollection.ID)
    case book(Book.ID)
    case first(ChildFirst.ID)
    case question(ChildQuestion.ID)
    case story(FamilyStory.ID)
    case moment(StoryMoment.ID)
    case visitor(Visitor.ID)
    case aim(FamilyAim.ID)
    case person(FamilyProfile.ID)
}

public enum PutBackProblem: LocalizedError, Equatable {
    case gone
    case alreadyThere
    case noRoom
    case collectionGone(String)
    case storyGone(String)
    case personGone

    public var errorDescription: String? {
        switch self {
        case .gone: "It isn't in Recently deleted any more."
        case .alreadyThere: "It's there already."
        case .noRoom: "There's no room for it. Delete something of the same kind first."
        case .collectionGone(let name): "\(name) has gone. Put that back first."
        case .storyGone(let name): "\(name) has gone. Put that back first."
        case .personGone: "The person it's for has gone. Put them back first."
        }
    }
}

extension Vault {
    /// Deletes one thing and keeps it in Recently deleted. Nil when it isn't there.
    @discardableResult
    public mutating func delete(_ what: Deletion, now: Date = Date()) -> DeletedThing? {
        guard let taken = take(what) else { return nil }
        let thing = DeletedThing(deletedAt: now, what: taken, by: profiles.owner)
        deletedThings.keep(thing)
        return thing
    }

    /// The same for someone in People, with what Undo needs to put them back as they were.
    public mutating func deletePerson(_ id: FamilyProfile.ID, now: Date = Date()) -> (removed: ProfileBook.Removed, kept: DeletedThing.ID)? {
        let wasOwner = profiles.owner == id
        guard let thing = delete(.person(id), now: now), case .person(let person) = thing.what else { return nil }
        return (ProfileBook.Removed(profile: person.profile, index: person.index, wasOwner: wasOwner), thing.id)
    }

    private mutating func take(_ what: Deletion) -> DeletedThing.What? {
        switch what {
        case .recipe(let id):
            guard let recipe = meals.recipes.first(where: { $0.id == id }) else { return nil }
            let dishes = meals.plan.meals.flatMap(\.dishes)
            let links = DeletedThing.RecipeLinks(dishes: dishes.filter { $0.recipeID == id }.map(\.id),
                                                 swaps: dishes.flatMap(\.swaps).filter { $0.recipeID == id }.map(\.id),
                                                 favourites: meals.favourites.filter { $0.recipeID == id }.map(\.id))
            meals.deleteRecipe(id)
            return .recipe(recipe, links: links)
        case .giftIdea(let id):
            guard let idea = gifts.ideas.first(where: { $0.id == id }) else { return nil }
            gifts.deleteIdea(id)
            return .giftIdea(idea)
        case .giftPerson(let id):
            guard let person = gifts.person(id) else { return nil }
            let ideas = gifts.ideas(for: id)
            gifts.deletePerson(id)
            return .giftPerson(person, ideas: ideas)
        case .collection(let id):
            guard let collection = collections.collections.first(where: { $0.id == id }) else { return nil }
            collections.delete(id)
            return .collection(collection)
        case .collectionItem(let id, let from):
            guard let collection = collections.collections.first(where: { $0.id == from }),
                  let index = collection.items.firstIndex(where: { $0.id == id }) else { return nil }
            collections.deleteItem(id, from: from)
            return .collectionItem(collection.items[index], collection: from, name: collection.name, index: index)
        case .book(let id):
            guard let book = books.books.first(where: { $0.id == id }) else { return nil }
            books.delete(id)
            return .book(book)
        case .first(let id):
            guard let first = firsts.firsts.first(where: { $0.id == id }) else { return nil }
            firsts.delete(id)
            return .first(first)
        case .question(let id):
            guard let question = firsts.questions.first(where: { $0.id == id }) else { return nil }
            firsts.delete(question: id)
            return .question(question)
        case .story(let id):
            guard let story = stories.story(id) else { return nil }
            let moments = stories.moments.filter { $0.storyID == id }, passed = stories.passedOver(in: id)
            stories.delete(id)
            return .story(story, moments: moments, passed: passed)
        case .moment(let id):
            guard let moment = stories.moments.first(where: { $0.id == id }) else { return nil }
            let story = stories.story(moment.storyID)?.title ?? "a story"
            stories.takeOut(id)
            return .moment(moment, story: story)
        case .visitor(let id):
            guard let visitor = visitors.people.first(where: { $0.id == id }) else { return nil }
            let visits = visitors.visits.filter { $0.visitorID == id }
            let answered = visitors.answered.filter { $0.contains(id.uuidString) }.sorted()
            visitors.remove(id)
            return .visitor(visitor, visits: visits, answered: answered)
        case .aim(let id):
            guard let aim = aims.aims.first(where: { $0.id == id }) else { return nil }
            aims.delete(id)
            return .aim(aim)
        case .person(let id):
            let calendars = personTags.filter { $0.value == profiles.profile(id)?.name }.map(\.key).sorted()
            guard let removed = profiles.remove(id) else { return nil }
            let person = DeletedThing.Person(profile: removed.profile, index: removed.index, wishes: wishes.wishes.filter { $0.person == id },
                                             clothes: house.clothes.children.first { $0.id == id },
                                             outgrown: house.clothes.outgrown.filter { $0.child == id }, calendars: calendars)
            wishes.forget(id)
            outings.forget(id)
            return .person(person)
        }
    }

    /// Puts something back where it was, and takes it out of Recently deleted. A reminder is put back by iOS first
    /// (`AppModel.putBack`), so it is refused here.
    /// - Parameter now: when it came back, which the other parent's phone goes by for what is shared.
    public mutating func putBack(_ id: DeletedThing.ID, now: Date = Date()) throws {
        guard let thing = deletedThings[id] else { throw PutBackProblem.gone }
        switch thing.what {
        case .recipe(let recipe, let links):
            try fits(recipe.id, in: meals.recipes.map(\.id), most: MealBook.maxRecipes)
            meals.putBack(recipe, links: links)
        case .giftIdea(let idea):
            try fits(idea.id, in: gifts.ideas.map(\.id), most: GiftBook.maxIdeas)
            guard gifts.person(idea.personID) != nil else { throw PutBackProblem.personGone }
            gifts.ideas.append(idea)
        case .giftPerson(let person, let ideas):
            try fits(person.id, in: gifts.people.map(\.id), most: GiftBook.maxPeople)
            guard gifts.ideas.count + ideas.count <= GiftBook.maxIdeas else { throw PutBackProblem.noRoom }
            gifts.people.append(person)
            let here = Set(gifts.ideas.map(\.id))
            gifts.ideas += ideas.filter { !here.contains($0.id) }
            gifts.linkProfiles(profiles)
        case .collection(let collection):
            try fits(collection.id, in: collections.collections.map(\.id), most: CollectionBook.maxCollections)
            collections.collections.append(collection)
        case .collectionItem(let item, let from, let name, let index):
            guard let at = collections.collections.firstIndex(where: { $0.id == from }) else { throw PutBackProblem.collectionGone(name) }
            try fits(item.id, in: collections.collections[at].items.map(\.id), most: ItemCollection.maxItems)
            collections.collections[at].items.insert(item, at: min(index, collections.collections[at].items.count))
        case .book(let book):
            try fits(book.id, in: books.books.map(\.id), most: MyBooks.most)
            books.putBack(book)
        case .first(var first):
            try fits(first.id, in: firsts.firsts.map(\.id), most: FirstsBook.mostFirsts)
            first.at = AimBook.after(first.at, now)
            firsts.firsts.append(first)
        case .question(var question):
            try fits(question.id, in: firsts.questions.map(\.id), most: FirstsBook.mostQuestions)
            question.at = AimBook.after(question.at, now)
            firsts.questions.append(question)
        case .story(let story, let moments, let passed):
            try fits(story.id, in: stories.stories.map(\.id), most: StoryBook.mostStories)
            guard stories.moments.count + moments.count <= StoryBook.mostMoments else { throw PutBackProblem.noRoom }
            stories.putBack(story, moments: moments, passed: passed, now: now)
        case .moment(let moment, let story):
            guard stories.story(moment.storyID) != nil else { throw PutBackProblem.storyGone(story) }
            try fits(moment.id, in: stories.moments.map(\.id), most: StoryBook.mostMoments)
            stories.putBack(moment, now: now)
        case .visitor(let visitor, let visits, let answered):
            try fits(visitor.id, in: visitors.people.map(\.id), most: VisitorBook.maxPeople)
            visitors.putBack(visitor, visits: visits, answered: answered)
        case .aim(let aim):
            try fits(aim.id, in: aims.aims.map(\.id), most: AimBook.most)
            aims.putBack(aim, now: now)
        case .person(let person):
            try fits(person.profile.id, in: profiles.people.map(\.id), most: .max)
            putBack(person)
        case .reminder:
            throw PutBackProblem.gone
        }
        deletedThings.remove(id)
    }

    private func fits(_ id: UUID, in here: [UUID], most: Int) throws {
        if here.contains(id) { throw PutBackProblem.alreadyThere }
        if here.count >= most { throw PutBackProblem.noRoom }
    }

    /// Never made "you" again by this: that is chosen in People, with its own check (`OwnerChange`).
    private mutating func putBack(_ person: DeletedThing.Person) {
        restoreProfile(ProfileBook.Removed(profile: person.profile, index: person.index, wasOwner: false))
        wishes.putBack(person.wishes)
        house.changeClothes { $0.putBack(person.clothes, outgrown: person.outgrown) }
        // Any given to someone else meanwhile stays theirs.
        for calendar in person.calendars where personTags[calendar] == nil { personTags[calendar] = person.profile.name }
        gifts.linkProfiles(profiles)
    }
}

extension MealBook {
    /// The dishes that were cooked from it are again, where nobody has chosen another recipe or title since.
    mutating func putBack(_ recipe: Recipe, links: DeletedThing.RecipeLinks) {
        recipes.append(recipe)
        plan.link(recipe: recipe, to: links)
        for index in favourites.indices where links.favourites.contains(favourites[index].id) && favourites[index].recipeID == nil {
            favourites[index].recipeID = recipe.id
        }
    }
}

extension MyBooks {
    mutating func putBack(_ book: Book) { restore(book) }
}

extension StoryBook {
    /// What was passed over for one story, as it is kept beside it.
    func passedOver(in id: FamilyStory.ID) -> [String] { passed.filter { $0.hasPrefix(id.uuidString + "|") }.sorted() }

    mutating func putBack(_ story: FamilyStory, moments back: [StoryMoment], passed over: [String], now: Date) {
        var story = story
        story.at = AimBook.after(story.at, now)
        stories.append(story)
        let here = Set(moments.map(\.id))
        moments += back.filter { !here.contains($0.id) }.map { moment in
            var moment = moment
            moment.at = AimBook.after(moment.at, now)
            return moment
        }
        passed.remove(Self.putAway(story.id))
        passed.formUnion(over)
    }

    mutating func putBack(_ moment: StoryMoment, now: Date) {
        var moment = moment
        moment.at = AimBook.after(moment.at, now)
        moments.append(moment)
        if let source = moment.source { passed.remove(moment.storyID.uuidString + "|" + source) }
    }
}

extension AimBook {
    mutating func putBack(_ aim: FamilyAim, now: Date) {
        var aim = aim
        aim.at = Self.after(aim.at, now)
        aims.append(aim)
    }
}

extension ClothesBook {
    mutating func putBack(_ clothes: ChildClothes?, outgrown back: [GrownOutOf]) {
        if let clothes, !children.contains(where: { $0.id == clothes.id }) { children.append(clothes) }
        let here = Set(outgrown.map(\.id))
        outgrown += back.filter { !here.contains($0.id) }
    }
}
