import Foundation

// The one review at the end of Fix and of Find pictures (Michael, 30 Dec 2026): each thing with its picture, its
// name and its number, what changed, what is new and what wasn't found. Everything is ticked; what is wrong is
// unticked, a rough name nobody can be sure of is there to choose for, and nothing is changed before the one tap on Add.

public struct CollectionReview: Codable, Sendable, Hashable {
    /// Where the names and the rest of the range came from.
    public enum Source: Codable, Sendable, Hashable {
        /// Only pictures were looked for.
        case none
        /// Only prices were.
        case prices
        /// Pages the web search found, with the site that lists the range.
        case web(site: String?)
        /// What an AI remembers, by its name.
        case memory(String)
    }

    /// What was made of a rough name.
    public enum Choice: Codable, Sendable, Hashable {
        /// Nothing yet: with suggestions, it is there to be chosen.
        case open
        case leftAsItIs
        case one(RangeEntry)
        /// Two things in one line.
        case both(RangeEntry, RangeEntry)
    }

    public struct Row: Codable, Sendable, Hashable, Identifiable {
        public let id: CollectionItem.ID
        /// As it was, or nil for one that is new.
        public let before: CollectionItem?
        public var name: String
        /// A number to add, which a page showed beside the name. Nil when it has one of its own.
        public var number: ProductCode?
        /// A picture was found and is waiting.
        public var hasFoundPicture = false
        public var isOn = true
        /// What it might be, best first: up to three.
        public var suggestions: [RangeEntry] = []
        /// The two things its words may be, run together.
        public var pair: [RangeEntry] = []
        public var choice = Choice.open
        /// A price a page gave, to keep.
        public var price: ShopPrice?
        /// Why there is no picture, or no price when only prices were looked for.
        public var outcome: PictureOutcome?
        /// Another row has turned out to be this one, so it isn't there twice.
        public internal(set) var isTaken = false

        public var isNew: Bool { before == nil }
        /// "Orkid", when the name is put right.
        public var was: String? { before.flatMap { $0.name == name ? nil : $0.name } }
        /// Its own number, or the one to add.
        public var code: ProductCode? { before?.code ?? number }
        public var needsPicture: Bool { before?.picture == nil && !isTaken }
        /// The second of two run together, which is added beside it.
        public var second: RangeEntry? { if case .both(_, let other) = choice { other } else { nil } }
        /// Waiting for the person to say which it is.
        public var needsChoice: Bool { choice == .open && !isTaken && (!suggestions.isEmpty || !pair.isEmpty) }
        public var hasChange: Bool { !isTaken && (isNew || was != nil || number != nil || hasFoundPicture || price != nil || second != nil) }
        public var standIn: String { CollectionItem(name: name, code: code).standIn }
        /// "3 to choose from".
        public var choiceWords: String { suggestions.count == 1 && pair.isEmpty ? "Is it this one?" : "\(suggestions.count + (pair.isEmpty ? 0 : 1)) to choose from" }
    }

    public var rows: [Row]
    public var source: Source
    /// Names may be put right. Not by Find pictures or Check prices: what a rough name is matched to gives its
    /// picture and its price there, and the name stays for Fix.
    public private(set) var takesNames = true

    /// Only pictures: the things with none, or those of them asked for.
    public init(picturesFor collection: ItemCollection, only: Set<CollectionItem.ID>? = nil) {
        source = .none
        takesNames = false
        rows = collection.items.filter { $0.picture == nil && only?.contains($0.id) != false }.map { Row(id: $0.id, before: $0, name: $0.name) }
    }

    /// Only prices: what is still to find, or those asked for.
    public init(pricesFor collection: ItemCollection, only: Set<CollectionItem.ID>? = nil) {
        source = .prices
        takesNames = false
        rows = collection.items.filter { item in only?.contains(item.id) ?? (item.state != .have && item.bought == nil) }.map { Row(id: $0.id, before: $0, name: $0.name) }
    }

    /// What the web says the range is.
    public init(_ collection: ItemCollection, finds: CollectionSearch.RangeFinds) {
        source = .web(site: finds.site)
        rows = collection.items.map { item in
            Row(id: item.id, before: item, name: finds.known[item.id]?.name ?? item.name, number: finds.known[item.id]?.number)
        }
        add(finds.others.map { ($0.name, $0.number) })
        tidy()
    }

    /// What an AI remembers of the range. It gives no numbers: one from memory is never kept.
    public init(_ collection: ItemCollection, build: CollectionBuild, from brain: String) {
        source = .memory(brain)
        let right = Dictionary(build.fixes.map { (ProfileText.folded($0.was), $0.now) }, uniquingKeysWith: { first, _ in first })
        rows = collection.items.map { Row(id: $0.id, before: $0, name: right[ProfileText.folded($0.name)] ?? $0.name) }
        add(build.all.map { ($0, nil) })
        tidy()
    }

    /// The things that aren't there yet, by name and by number, while there is room.
    public mutating func add(_ others: [(name: String, number: ProductCode?)]) {
        var names = Set(rows.map { Self.key($0.name) } + rows.compactMap { $0.was.map(Self.key) }), codes = Set(rows.compactMap(\.code))
        for other in others where rows.count < ItemCollection.maxItems {
            if let number = other.number, codes.contains(number) { continue }
            guard names.insert(Self.key(other.name)).inserted else { continue }
            if let number = other.number { codes.insert(number) }
            rows.append(Row(id: UUID(), before: nil, name: CollectionItem(name: other.name).name, number: other.number))
        }
    }

    /// Never two things of one name or number, and never a number over one of the person's own.
    private mutating func tidy() {
        let had = hadNames()
        for index in rows.indices where rows[index].before != nil {
            if rows[index].was != nil, had.isHad(rows[index].name, besides: index) {
                rows[index].name = rows[index].before?.name ?? rows[index].name
            }
            if rows[index].before?.code != nil { rows[index].number = nil }
        }
        for index in rows.indices {
            guard let number = rows[index].number, rows.indices.contains(where: { $0 != index && rows[$0].code == number }) else { continue }
            rows[index].number = nil
        }
        settle()
    }

    /// Which rows have each name for good: the things they have, want or wrote on, and the ones put right. Worked out
    /// once, since a list may hold two thousand.
    private struct Had {
        var rows: [Set<String>: Set<Int>] = [:]

        mutating func add(_ name: String, _ index: Int) { rows[CollectionReview.key(name), default: []].insert(index) }
        func isHad(_ name: String, besides index: Int) -> Bool { rows[CollectionReview.key(name)]?.contains { $0 != index } == true }
    }

    private func hadNames() -> Had {
        var had = Had()
        for index in rows.indices {
            guard let before = rows[index].before, rows[index].was != nil || !Self.isOnlyListed(before) else { continue }
            had.add(rows[index].name, index)
        }
        return had
    }

    /// Still to find, with nothing of the person's own on it: a line from a catalogue, which a thing they have by a
    /// rough name can take the place of.
    static func isOnlyListed(_ item: CollectionItem) -> Bool {
        item.state == .missing && item.bought == nil && item.note == nil && item.count == nil && item.picture?.from != .yourPhoto
    }

    /// The words that tell one thing from another, so "the Orchid" and "orchid" are one.
    fileprivate static func key(_ name: String) -> Set<String> {
        let words = CollectionWords.core(name)
        return words.isEmpty ? [ProfileText.folded(name)] : words
    }

    /// Which rows another one has turned out to be: a new one, or a line on the checklist under its right name.
    private mutating func settle() {
        var names: [Set<String>: Int] = [:]
        for index in rows.indices where rows[index].before != nil && rows[index].isOn {
            if rows[index].was != nil { names[Self.key(rows[index].name)] = index }
            if let second = rows[index].second { names[Self.key(second.name)] = index }
        }
        for index in rows.indices {
            let by = names[Self.key(rows[index].name)]
            rows[index].isTaken = by != nil && by != index && rows[index].was == nil && rows[index].before.map(Self.isOnlyListed) != false
        }
    }

    // MARK: Rough names

    /// Sets each name not settled yet against the range's own list. One the web's own answer put right is checked
    /// too: where plain code can't see how the one became the other, it is asked about and not ticked.
    public mutating func sortOut(with range: RangeList, of collection: ItemCollection) {
        guard !range.isEmpty else { return }
        var had = hadNames()
        for index in rows.indices {
            guard let before = rows[index].before, rows[index].choice == .open else { continue }
            if collection.isLeftAsItIs(before) {
                putBack(index)
                rows[index].choice = .leftAsItIs
                continue
            }
            let meant = range.meant(by: before.name, code: before.code)
            let given = rows[index].was == nil ? nil : RangeEntry(name: rows[index].name, number: rows[index].number)
            if let already = meant.already {
                // Right already: at most its capitals change, and a number is filled in.
                if let given, Self.key(given.name) != Self.key(already.name) { putBack(index) }
                fill(index, from: already)
                continue
            }
            let maybe = meant.maybe.filter { !had.isHad($0.name, besides: index) }
            if let given {
                let isNear = maybe.contains { Self.key($0.name) == Self.key(given.name) } || range.score(before.name, given.name) >= RangeList.sure
                let rival = meant.sure.map { Self.key($0.name) != Self.key(given.name) } ?? false
                let same = maybe.first { Self.key($0.name) == Self.key(given.name) } ?? given
                let offered = [same] + maybe.filter { $0.id != same.id && Self.key($0.name) != Self.key(given.name) }
                rows[index].suggestions = Array(offered.prefix(RangeList.mostOffered))
                if isNear, !rival, meant.both.isEmpty { take([same], at: index) } else { putBack(index) }
            } else {
                rows[index].suggestions = maybe
                if let sure = meant.sure, maybe.contains(where: { $0.id == sure.id }) { take([sure], at: index) }
            }
            if meant.both.count == 2, !meant.both.contains(where: { had.isHad($0.name, besides: index) }) { rows[index].pair = meant.both }
            // So two rough names never both turn into one thing.
            if rows[index].was != nil { had.add(rows[index].name, index) }
        }
        tidyNumbers()
        settle()
    }

    /// What a brain picked from the list for the ones still open. Ticked when plain code thought it near too.
    public mutating func pick(_ picked: [CollectionItem.ID: [RangeEntry]], from range: RangeList) {
        var had = hadNames()
        for index in rows.indices {
            guard rows[index].needsChoice, let before = rows[index].before, let chosen = picked[rows[index].id], let first = chosen.first,
                  !chosen.contains(where: { had.isHad($0.name, besides: index) }) else { continue }
            if chosen.count == 2 {
                rows[index].pair = chosen
                continue
            }
            rows[index].suggestions = Array(([first] + rows[index].suggestions.filter { $0.id != first.id }).prefix(RangeList.mostOffered))
            if rows[index].pair.isEmpty, range.score(before.name, first.name) >= 0.5 {
                take([first], at: index)
                if rows[index].was != nil { had.add(rows[index].name, index) }
            }
        }
        tidyNumbers()
        settle()
    }

    /// The rest of the range, from the pages of the site that lists it: its own word for what there is.
    public mutating func addRest(of range: RangeList, listedAt site: String?) {
        guard let site else { return }
        let known = Set(rows.map { range.key($0.name) } + rows.compactMap { $0.was.map(range.key) })
        let room = CollectionSearch.mostNew - rows.count(where: \.isNew)
        guard room > 0 else { return }
        let rest = range.entries.filter { $0.isSold && $0.list.map(ShopAddress.site(of:)) == site && !known.contains(range.key($0.name)) }
        add(rest.prefix(room).map { ($0.name, $0.number) })
        settle()
    }

    /// Something a page showed where one thing was looked for, that isn't clearly it: one more to choose from.
    public mutating func suggest(_ entry: RangeEntry, for id: CollectionItem.ID) {
        guard let index = rows.firstIndex(where: { $0.id == id }), rows[index].before != nil, rows[index].choice == .open,
              rows[index].suggestions.count < RangeList.mostOffered,
              !rows[index].suggestions.contains(where: { Self.key($0.name) == Self.key(entry.name) }),
              !hadNames().isHad(entry.name, besides: index) || !takesNames else { return }
        rows[index].suggestions.append(entry)
    }

    /// The person's own choice for one: a thing in the range, or two.
    public mutating func choose(_ entries: [RangeEntry], for id: CollectionItem.ID) {
        guard let index = rows.firstIndex(where: { $0.id == id }), rows[index].before != nil, (1...2).contains(entries.count) else { return }
        putBack(index)
        rows[index].isOn = true
        take(entries, at: index)
        tidyNumbers()
        settle()
    }

    /// "Leave it as it is".
    public mutating func leave(_ id: CollectionItem.ID) {
        guard let index = rows.firstIndex(where: { $0.id == id }), rows[index].before != nil else { return }
        putBack(index)
        rows[index].choice = .leftAsItIs
        settle()
    }

    private mutating func take(_ entries: [RangeEntry], at index: Int) {
        guard let first = entries.first else { return }
        rows[index].choice = entries.count == 2 && takesNames ? .both(first, entries[1]) : .one(first)
        if takesNames {
            rows[index].name = first.name
            if rows[index].before?.code == nil { rows[index].number = first.number }
        }
        rows[index].price = first.price ?? rows[index].price
    }

    private mutating func fill(_ index: Int, from entry: RangeEntry) {
        rows[index].choice = .one(entry)
        if takesNames, rows[index].before?.code == nil, rows[index].number == nil { rows[index].number = entry.number }
        rows[index].price = entry.price ?? rows[index].price
    }

    /// Its name as it was, with nothing taken from a page.
    private mutating func putBack(_ index: Int) {
        guard let before = rows[index].before else { return }
        rows[index].name = before.name
        rows[index].number = nil
        rows[index].price = nil
        rows[index].hasFoundPicture = false
        rows[index].choice = .open
    }

    private mutating func tidyNumbers() {
        for index in rows.indices where rows[index].before != nil {
            guard let number = rows[index].number,
                  rows.indices.contains(where: { $0 != index && rows[$0].before != nil && rows[$0].code == number && !isListing(rows[$0], of: rows[index]) }) else { continue }
            rows[index].number = nil
        }
    }

    /// The checklist's own line for what a rough name turned out to be.
    private func isListing(_ row: Row, of other: Row) -> Bool {
        other.was != nil && Self.key(row.name) == Self.key(other.name) && row.before.map(Self.isOnlyListed) == true
    }

    // MARK: As it goes on

    public mutating func setPicture(_ found: Bool, for id: CollectionItem.ID) {
        guard let index = rows.firstIndex(where: { $0.id == id }), rows[index].needsPicture else { return }
        rows[index].hasFoundPicture = found
        if found { rows[index].outcome = nil }
    }

    /// A number the thing's own page showed. Never over one it has, and never one that something else has.
    public mutating func setNumber(_ number: ProductCode, for id: CollectionItem.ID) {
        guard let index = rows.firstIndex(where: { $0.id == id }), rows[index].before?.code == nil else { return }
        // Two pages that disagree leave it with none.
        if let had = rows[index].number { return rows[index].number = had == number ? had : nil }
        guard !rows.contains(where: { $0.code == number }) else { return }
        rows[index].number = number
    }

    /// A price a page gave: the first of a run, whose page is the one the thing was matched on best.
    public mutating func setPrice(_ price: ShopPrice, for id: CollectionItem.ID) {
        guard let index = rows.firstIndex(where: { $0.id == id }), rows[index].price == nil else { return }
        rows[index].price = price
        if source == .prices { rows[index].outcome = nil }
    }

    /// Why one has no picture yet. The reason nearest to one stays.
    public mutating func setOutcome(_ outcome: PictureOutcome, for id: CollectionItem.ID) {
        guard let index = rows.firstIndex(where: { $0.id == id }), rows[index].outcome.map({ $0.rank < outcome.rank }) != false else { return }
        rows[index].outcome = outcome
    }

    /// Before it is looked for again.
    public mutating func clearOutcome(for id: CollectionItem.ID) {
        guard let index = rows.firstIndex(where: { $0.id == id }) else { return }
        rows[index].outcome = nil
    }

    public mutating func setOn(_ on: Bool, for id: CollectionItem.ID) {
        guard let index = rows.firstIndex(where: { $0.id == id }) else { return }
        rows[index].isOn = on
        settle()
    }

    // MARK: What it says

    /// The ones with something to add or put right: names first, then what is new, then the rest.
    public var shown: [Row] {
        let changed = rows.filter { $0.hasChange && !$0.needsChoice }
        return changed.filter { $0.was != nil } + changed.filter(\.isNew) + changed.filter { $0.was == nil && !$0.isNew }
    }

    /// The ones to choose for.
    public var toChoose: [Row] { rows.filter(\.needsChoice) }

    /// The ones still without what was looked for, each with why.
    public var without: [Row] {
        rows.filter { row in
            !row.needsChoice && row.outcome != nil && (source == .prices ? row.price == nil : row.needsPicture && !row.hasFoundPicture)
        }
    }

    private var hasFinds: Bool { rows.contains { $0.hasChange || $0.needsChoice } }
    public var isEmpty: Bool { !hasFinds && without.isEmpty }
    private var picturesOnly: Bool { source == .none }
    private var wanting: [Row] { rows.filter(\.needsPicture) }
    public var picturesFound: Int { rows.count(where: \.hasFoundPicture) }

    /// "Found 14 of 18. Look through them.", or "2 names put right and 11 new. Look through them."
    public var statusWords: String {
        guard hasFinds else { return source == .prices ? "No prices found." : picturesOnly ? "No pictures found." : "Nothing to put right or add." }
        let changed = rows.filter(\.hasChange), choosing = toChoose.count
        var words: [String] = []
        switch source {
        case .prices: words.append("Found \(rows.count { $0.price != nil }) of \(rows.count).")
        case .none: words.append("Found \(picturesFound) of \(wanting.count).")
        case .web, .memory: if !changed.isEmpty { words.append(Self.sentence(parts(changed, said: true)) + ".") }
        }
        if choosing > 0 { words.append("\(choosing) to choose.") }
        return words.joined(separator: " ") + " Look through them."
    }

    /// Where the names came from, said plainly.
    public var sourceWords: String? {
        switch source {
        case .none: nil
        case .prices: "What each shop asks now, from its own page. It isn't what you paid."
        case .web(let site): site.map { "Looked up on the web. The range is listed at \($0)." } ?? "Looked up on the web."
        case .memory(let brain): "This is from \(brain)'s memory, not looked up, so check it. It gives no numbers."
        }
    }

    /// "No picture for 3: Tunnel, Lamp and Bridge."
    public var missingWords: String? {
        guard source != .prices else { return nil }
        let bare = wanting.filter { !$0.hasFoundPicture }
        guard !bare.isEmpty else { return nil }
        return "No picture for \(bare.count)" + (bare.count <= 6 ? ": \(Recipients.list(bare.map(\.name)))." : ".")
    }

    /// The button: "Add 11 things and 14 pictures", "Keep 14 pictures". Nil with nothing ticked.
    public var confirmWords: String? {
        let on = rows.filter { $0.isOn && $0.hasChange }
        guard !on.isEmpty else { return nil }
        if on.allSatisfy({ !$0.isNew && $0.was == nil && $0.number == nil && $0.second == nil }) { return Self.sentence(["Keep"] + parts(on, said: false)) }
        return Self.sentence(["Add"] + parts(on, said: false))
    }

    public var doneWords: String {
        "Done: " + Self.sentence(parts(rows.filter { $0.isOn && $0.hasChange }, said: true)) + "."
    }

    /// What there is, each kind counted: "2 names put right", "11 new things".
    private func parts(_ rows: [Row], said: Bool) -> [String] {
        let fixed = rows.count { $0.was != nil }, new = rows.count(where: \.isNew) + rows.count { $0.second != nil }
        let numbers = rows.count { !$0.isNew && $0.number != nil }, pictures = rows.count(where: \.hasFoundPicture), prices = rows.count { $0.price != nil }
        return [new > 0 ? Self.count(new, said ? "new thing" : "thing") : nil,
                fixed > 0 ? Self.count(fixed, said ? "name" : "corrected name") + (said ? " put right" : "") : nil,
                numbers > 0 ? Self.count(numbers, "number") : nil,
                pictures > 0 ? Self.count(pictures, "picture") : nil,
                prices > 0 ? Self.count(prices, "price") : nil].compactMap { $0 }
    }

    private static func count(_ number: Int, _ word: String) -> String { "\(number) \(word)\(number == 1 ? "" : "s")" }

    /// "Add 2 things, 1 number and 3 pictures": a first word, if there is one, goes before the list.
    private static func sentence(_ parts: [String]) -> String {
        guard let first = parts.first, ["Add", "Keep"].contains(first) else { return Recipients.list(parts) }
        return first + " " + Recipients.list(Array(parts.dropFirst()))
    }

    // MARK: The tap

    /// Whether it changes a name or adds a thing, which is what the grant is asked about.
    public var changesNames: Bool { rows.contains { $0.isOn && $0.hasChange && ($0.isNew || $0.was != nil || $0.second != nil) } }

    /// The same change as a brain's own proposal, for `ActionValidator` to check against the grant (rule 4).
    /// It writes over names, or is built from pages, so it always waits for the tap that this review is.
    public func action(for collection: ItemCollection) -> ProposedAction {
        let on = rows.filter { $0.isOn && $0.hasChange }
        var arguments = ["name": collection.name, "person": collection.owner]
        let fixes = on.compactMap { row in row.was.map { "\($0) \(CollectionBuild.arrow) \(row.name)" } }
        if !fixes.isEmpty { arguments["fixes"] = fixes.joined(separator: "\n") }
        let new = on.filter(\.isNew).map(\.name) + on.compactMap { $0.second?.name }
        if !new.isEmpty { arguments["needs"] = new.joined(separator: "\n") + CollectionBuild.wholeLines }
        var action = ProposedAction(tool: CollectionBuild.tool, arguments: arguments)
        action.fromOthers = true
        return action
    }

    /// Makes what is ticked so. What the person has changed since is left as they have it, and a picture goes on
    /// afterwards, only where there is none (`ItemCollection.setPictures`).
    public func apply(to collection: inout ItemCollection, at now: Date = Date()) {
        // What is there already first, so a new thing that one of them turned out to be isn't added beside it.
        for row in rows where row.isOn && row.hasChange && !row.isNew {
            guard let before = row.before, let index = collection.items.firstIndex(where: { $0.id == row.id }) else { continue }
            if row.was != nil, collection.items[index].name == before.name { rename(index, row, &collection, now) }
            // The place may have moved, when a line of the checklist went.
            guard let at = collection.items.firstIndex(where: { $0.id == row.id }) else { continue }
            if let number = row.number, collection.items[at].code == nil, !collection.items.contains(where: { $0.id != row.id && $0.code == number }) {
                collection.items[at].code = number
            }
            if let price = row.price { collection.items[at].saw(price) }
            let state = collection.items[at].state
            if let second = row.second { add(second.name, second.number, second.price, UUID(), state, to: &collection) }
        }
        for row in rows where row.isOn && row.hasChange && row.isNew { add(row.name, row.number, row.price, row.id, .missing, to: &collection) }
    }

    private func add(_ name: String, _ number: ProductCode?, _ price: ShopPrice?, _ id: UUID, _ state: CollectionItem.State, to collection: inout ItemCollection) {
        if let index = collection.items.firstIndex(where: { Self.key($0.name) == Self.key(name) || ($0.code != nil && $0.code == number) }) {
            // On the checklist already: a second thing they have by a rough name is marked there.
            if state != .missing, collection.items[index].state == .missing { collection.items[index].state = state }
            return
        }
        guard collection.items.count < ItemCollection.maxItems else { return }
        var item = CollectionItem(id: id, name: name, code: number, state: state)
        if let price { item.saw(price) }
        collection.items.append(item)
    }

    /// Puts a name right. A line of the checklist with that name was the same thing all along, so what it knows
    /// comes over and it goes. Anything else of that name stays, and so does the rough one.
    private func rename(_ index: Int, _ row: Row, _ collection: inout ItemCollection, _ now: Date) {
        let said = collection.items[index].name
        let others = collection.items.filter { $0.id != row.id && (Self.key($0.name) == Self.key(row.name) || ProfileText.folded($0.name) == ProfileText.folded(row.name)) }
        guard others.allSatisfy(Self.isOnlyListed) else { return }
        if let listed = others.first {
            collection.items[index].code = collection.items[index].code ?? listed.code
            collection.items[index].barcode = collection.items[index].barcode ?? listed.barcode
            collection.items[index].pricePence = collection.items[index].pricePence ?? listed.pricePence
            collection.items[index].prices = collection.items[index].prices ?? listed.prices
            collection.items[index].picture = collection.items[index].picture ?? listed.picture
        }
        collection.items[index].name = row.name
        collection.items.removeAll { item in others.contains { $0.id == item.id } }
        // So the same words mean it next time, wherever they are typed.
        if Self.key(said) != Self.key(row.name) { collection.remember(said, as: row.id, at: now) }
    }
}

/// Where a Fix or a Find pictures has got to, in a few words.
public enum CollectionStep: Sendable, Hashable {
    case range
    /// The range's own list, and how many things are on it so far.
    case list(Int)
    case names(Int)
    case pages(Int, of: Int)
    case reading(Int, of: Int)
    case pictures(Int, of: Int)

    public var words: String {
        switch self {
        case .range: "Finding the range"
        case .list(let count): count == 0 ? "Reading the range's own list" : "Reading the range's own list, \(count) so far"
        case .names(let count): "\(count) \(count == 1 ? "name" : "names")"
        case .pages(let done, let all): "Looking for pages, \(done) of \(all)"
        case .reading(let done, let all): "Reading pages, \(done) of \(all)"
        case .pictures(let done, let all): "Pictures, \(done) of \(all)"
        }
    }

    /// 0 to 1, or nil while there is nothing to count.
    public var progress: Double? {
        switch self {
        case .range, .list, .names: nil
        case .pages(let done, let all), .reading(let done, let all), .pictures(let done, let all): all > 0 ? min(Double(done) / Double(all), 1) : nil
        }
    }
}

/// A picture to try for a thing, and the page that named it.
public struct PictureLead: Codable, Sendable, Hashable {
    public let picture: URL
    public let page: URL

    public init(picture: URL, page: URL) {
        self.picture = picture
        self.page = page
    }

    /// Without any picture that several pages gave for different things: that is a shop's own badge, or its
    /// "no picture yet", and not the thing.
    public static func withoutShared(_ leads: [CollectionItem.ID: [PictureLead]]) -> [CollectionItem.ID: [PictureLead]] {
        var pages: [URL: Set<URL>] = [:], things: [URL: Set<CollectionItem.ID>] = [:]
        for (id, all) in leads {
            for lead in all {
                pages[lead.picture, default: []].insert(lead.page)
                things[lead.picture, default: []].insert(id)
            }
        }
        return leads.mapValues { all in all.filter { (pages[$0.picture]?.count ?? 0) < 2 || (things[$0.picture]?.count ?? 0) < 2 } }
    }
}
