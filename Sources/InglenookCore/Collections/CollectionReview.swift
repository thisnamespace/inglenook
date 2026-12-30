import Foundation

// The one review at the end of Fix and of Find pictures (Michael, 30 Dec 2026): each thing with its picture, its
// name and its number, what changed, what is new and what wasn't found. Everything is ticked; what is wrong is
// unticked, and nothing is changed before the one tap on Add.

public struct CollectionReview: Sendable, Hashable {
    /// Where the names and the rest of the range came from.
    public enum Source: Sendable, Hashable {
        /// Only pictures were looked for.
        case none
        /// Pages the web search found, with the site that lists the range.
        case web(site: String?)
        /// What an AI remembers, by its name.
        case memory(String)
    }

    public struct Row: Sendable, Hashable, Identifiable {
        public let id: CollectionItem.ID
        /// As it was, or nil for one that is new.
        public let before: CollectionItem?
        public var name: String
        /// A number to add, which a page showed beside the name. Nil when it has one of its own.
        public var number: ProductCode?
        /// A picture was found and is waiting.
        public var hasFoundPicture = false
        public var isOn = true

        public var isNew: Bool { before == nil }
        /// "Orkid", when the name is put right.
        public var was: String? { before.flatMap { $0.name == name ? nil : $0.name } }
        /// Its own number, or the one to add.
        public var code: ProductCode? { before?.code ?? number }
        public var needsPicture: Bool { before?.picture == nil }
        public var hasChange: Bool { isNew || was != nil || number != nil || hasFoundPicture }
        public var standIn: String { CollectionItem(name: name, code: code).standIn }
    }

    public var rows: [Row]
    public var source: Source

    /// Only pictures: the things with none, or those of them asked for.
    public init(picturesFor collection: ItemCollection, only: Set<CollectionItem.ID>? = nil) {
        source = .none
        rows = collection.items.filter { $0.picture == nil && only?.contains($0.id) != false }.map { Row(id: $0.id, before: $0, name: $0.name) }
    }

    /// What the web says the range is.
    public init(_ collection: ItemCollection, finds: CollectionSearch.RangeFinds) {
        source = .web(site: finds.site)
        rows = collection.items.map { item in
            Row(id: item.id, before: item, name: finds.known[item.id]?.name ?? item.name, number: finds.known[item.id]?.number)
        }
        add(finds.others.map { ($0.name, $0.number) }, to: collection)
        tidy()
    }

    /// What an AI remembers of the range. It gives no numbers: one from memory is never kept.
    public init(_ collection: ItemCollection, build: CollectionBuild, from brain: String) {
        source = .memory(brain)
        let right = Dictionary(build.fixes.map { (ProfileText.folded($0.was), $0.now) }, uniquingKeysWith: { first, _ in first })
        rows = collection.items.map { Row(id: $0.id, before: $0, name: right[ProfileText.folded($0.name)] ?? $0.name) }
        add(build.all.map { ($0, nil) }, to: collection)
        tidy()
    }

    /// The things that aren't there yet, by name and by number, while there is room.
    private mutating func add(_ others: [(name: String, number: ProductCode?)], to collection: ItemCollection) {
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
        for index in rows.indices where rows[index].before != nil {
            if rows[index].was != nil, rows.indices.contains(where: { $0 != index && Self.key(rows[$0].name) == Self.key(rows[index].name) }) {
                rows[index].name = rows[index].before?.name ?? rows[index].name
            }
            if rows[index].before?.code != nil { rows[index].number = nil }
        }
        for index in rows.indices {
            guard let number = rows[index].number, rows.indices.contains(where: { $0 != index && rows[$0].code == number }) else { continue }
            rows[index].number = nil
        }
    }

    /// The words that tell one thing from another, so "the Orchid" and "orchid" are one.
    private static func key(_ name: String) -> Set<String> {
        let words = CollectionWords.core(name)
        return words.isEmpty ? [ProfileText.folded(name)] : words
    }

    // MARK: As it goes on

    public mutating func setPicture(_ found: Bool, for id: CollectionItem.ID) {
        guard let index = rows.firstIndex(where: { $0.id == id }), rows[index].needsPicture else { return }
        rows[index].hasFoundPicture = found
    }

    /// A number the thing's own page showed. Never over one it has, and never one that something else has.
    public mutating func setNumber(_ number: ProductCode, for id: CollectionItem.ID) {
        guard let index = rows.firstIndex(where: { $0.id == id }), rows[index].before?.code == nil else { return }
        // Two pages that disagree leave it with none.
        if let had = rows[index].number { return rows[index].number = had == number ? had : nil }
        guard !rows.contains(where: { $0.code == number }) else { return }
        rows[index].number = number
    }

    public mutating func setOn(_ on: Bool, for id: CollectionItem.ID) {
        guard let index = rows.firstIndex(where: { $0.id == id }) else { return }
        rows[index].isOn = on
    }

    // MARK: What it says

    /// The ones with something to add or put right: names first, then what is new, then the rest.
    public var shown: [Row] {
        let changed = rows.filter(\.hasChange)
        return changed.filter { $0.was != nil } + changed.filter(\.isNew) + changed.filter { $0.was == nil && !$0.isNew }
    }

    public var isEmpty: Bool { !rows.contains(where: \.hasChange) }
    private var picturesOnly: Bool { source == .none }
    private var wanting: [Row] { rows.filter(\.needsPicture) }
    public var picturesFound: Int { rows.count(where: \.hasFoundPicture) }

    /// "Found 14 of 18. Look through them.", or "2 names put right and 11 new. Look through them."
    public var statusWords: String {
        if isEmpty { return picturesOnly ? "No pictures found." : "Nothing to put right or add." }
        return (picturesOnly ? "Found \(picturesFound) of \(wanting.count)." : Self.sentence(parts(rows.filter(\.hasChange), said: true)) + ".") + " Look through them."
    }

    /// Where the names came from, said plainly.
    public var sourceWords: String? {
        switch source {
        case .none: nil
        case .web(let site): site.map { "Looked up on the web. The range is listed at \($0)." } ?? "Looked up on the web."
        case .memory(let brain): "This is from \(brain)'s memory, not looked up, so check it. It gives no numbers."
        }
    }

    /// "No picture for 3: Tunnel, Lamp and Bridge."
    public var missingWords: String? {
        let bare = wanting.filter { !$0.hasFoundPicture }
        guard !bare.isEmpty else { return nil }
        return "No picture for \(bare.count)" + (bare.count <= 6 ? ": \(Recipients.list(bare.map(\.name)))." : ".")
    }

    /// The button: "Add 11 things and 14 pictures", "Keep 14 pictures". Nil with nothing ticked.
    public var confirmWords: String? {
        let on = rows.filter { $0.isOn && $0.hasChange }
        guard !on.isEmpty else { return nil }
        if on.allSatisfy({ !$0.isNew && $0.was == nil && $0.number == nil }) { return "Keep \(Self.count(on.count(where: \.hasFoundPicture), "picture"))" }
        return Self.sentence(["Add"] + parts(on, said: false))
    }

    public var doneWords: String {
        "Done: " + Self.sentence(parts(rows.filter { $0.isOn && $0.hasChange }, said: true)) + "."
    }

    /// What there is, each kind counted: "2 names put right", "11 new things".
    private func parts(_ rows: [Row], said: Bool) -> [String] {
        let fixed = rows.count { $0.was != nil }, new = rows.count(where: \.isNew)
        let numbers = rows.count { !$0.isNew && $0.number != nil }, pictures = rows.count(where: \.hasFoundPicture)
        return [new > 0 ? Self.count(new, said ? "new thing" : "thing") : nil,
                fixed > 0 ? Self.count(fixed, said ? "name" : "corrected name") + (said ? " put right" : "") : nil,
                numbers > 0 ? Self.count(numbers, "number") : nil,
                pictures > 0 ? Self.count(pictures, "picture") : nil].compactMap { $0 }
    }

    private static func count(_ number: Int, _ word: String) -> String { "\(number) \(word)\(number == 1 ? "" : "s")" }

    /// "Add 2 things, 1 number and 3 pictures": a first word, if there is one, goes before the list.
    private static func sentence(_ parts: [String]) -> String {
        parts.first == "Add" ? "Add " + Recipients.list(Array(parts.dropFirst())) : Recipients.list(parts)
    }

    // MARK: The tap

    /// The same change as a brain's own proposal, for `ActionValidator` to check against the grant (rule 4).
    /// It writes over names, or is built from pages, so it always waits for the tap that this review is.
    public func action(for collection: ItemCollection) -> ProposedAction {
        let on = rows.filter { $0.isOn && $0.hasChange }
        var arguments = ["name": collection.name, "person": collection.owner]
        let fixes = on.compactMap { row in row.was.map { "\($0) \(CollectionBuild.arrow) \(row.name)" } }
        if !fixes.isEmpty { arguments["fixes"] = fixes.joined(separator: "\n") }
        let new = on.filter(\.isNew).map(\.name)
        if !new.isEmpty { arguments["needs"] = new.joined(separator: "\n") + CollectionBuild.wholeLines }
        var action = ProposedAction(tool: CollectionBuild.tool, arguments: arguments)
        action.fromOthers = true
        return action
    }

    /// Makes what is ticked so. What the person has changed since is left as they have it, and a picture goes on
    /// afterwards, only where there is none (`ItemCollection.setPictures`).
    public func apply(to collection: inout ItemCollection) {
        for row in rows where row.isOn && row.hasChange {
            guard let before = row.before else {
                guard collection.items.count < ItemCollection.maxItems,
                      !collection.items.contains(where: { Self.key($0.name) == Self.key(row.name) || ($0.code != nil && $0.code == row.number) }) else { continue }
                collection.items.append(CollectionItem(id: row.id, name: row.name, code: row.number, state: .missing))
                continue
            }
            guard let index = collection.items.firstIndex(where: { $0.id == row.id }) else { continue }
            let others = collection.items.filter { $0.id != row.id }
            if row.was != nil, collection.items[index].name == before.name, !others.contains(where: { ProfileText.folded($0.name) == ProfileText.folded(row.name) }) {
                collection.items[index].name = row.name
            }
            if let number = row.number, collection.items[index].code == nil, !others.contains(where: { $0.code == number }) {
                collection.items[index].code = number
            }
        }
    }
}

/// Where a Fix or a Find pictures has got to, in a few words.
public enum CollectionStep: Sendable, Hashable {
    case range
    case names(Int)
    case pages(Int, of: Int)
    case reading(Int, of: Int)
    case pictures(Int, of: Int)

    public var words: String {
        switch self {
        case .range: "Finding the range"
        case .names(let count): "\(count) \(count == 1 ? "name" : "names")"
        case .pages(let done, let all): "Looking for pages, \(done) of \(all)"
        case .reading(let done, let all): "Reading pages, \(done) of \(all)"
        case .pictures(let done, let all): "Pictures, \(done) of \(all)"
        }
    }

    /// 0 to 1, or nil while there is nothing to count.
    public var progress: Double? {
        switch self {
        case .range, .names: nil
        case .pages(let done, let all), .reading(let done, let all), .pictures(let done, let all): all > 0 ? min(Double(done) / Double(all), 1) : nil
        }
    }
}

/// A picture to try for a thing, and the page that named it.
public struct PictureLead: Sendable, Hashable {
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
