#if DEBUG
import Foundation

/// What the pretend home can do through the services it holds (`PretendHome`), by the rules the real one keeps. Debug
/// builds only. Every title, person and place is invented, and the pictures are drawn by whoever sets them.
public struct PretendAbilities: Sendable {
    /// What was done, by its word, and whether it was taken back.
    struct Done: Sendable {
        var ability: String
        var undone = false
    }

    public var list: [[String: Any]] { (isEmpty ? [] : Self.everything + photos) + more }
    /// It offers nothing but what was added.
    public var isEmpty = false
    /// Added to the list, or in the place of one with the same id, to try a home that changes its mind.
    public var added = "[]"
    /// Small pictures, by the name of what each is of. A test's are a few bytes, and the seed's are drawn.
    public var pictures: [String: Data] = [:]
    public var hasPhotos = true
    public private(set) var changes: [String] = []
    /// What was sent back about photos, by photo.
    public private(set) var words: [String: String] = [:]
    public private(set) var albums: [String] = []
    public private(set) var resting: Set<String> = []
    private var skipped: Set<String> = []
    private var done: [String: Done] = [:]
    /// How many abilities go in one page.
    public var perPage = 5

    // Logos: whose site each id has, and how many have been looked for.
    public private(set) var sites: [(id: String, site: String)] = []
    public var ready = 0
    public private(set) var found: [String] = []
    /// Each message about logos, as it was asked.
    public private(set) var logoAsks: [String] = []

    public init() {}

    private var more: [[String: Any]] { (try? JSONSerialization.jsonObject(with: Data(added.utf8)) as? [[String: Any]]) ?? [] }

    private static func ability(_ id: String, _ name: String, _ about: String, _ sort: String, say: [String], needs: [[String: Any]] = [], change: Bool = false,
                                undo: Bool = false) -> [String: Any] {
        ["id": id, "v": 1, "name": name, "about": about, "sort": sort, "say": say, "needs": needs, "does": change ? "change" : "read", "undo": undo]
    }

    private static func need(_ id: String, _ kind: String, _ name: String, must: Bool = false, _ more: [String: Any] = [:]) -> [String: Any] {
        more.merging(["id": id, "is": kind, "name": name, "must": must]) { _, new in new }
    }

    private static let moods = [["id": "funny", "name": "Something funny"], ["id": "gentle", "name": "Something gentle"], ["id": "new", "name": "Something new"]]

    private static var everything: [[String: Any]] {
        [
            ability("watch.pick", "What shall we watch", "Suggests films and programmes you have, to suit an age and the time you've got.", "watching",
                    say: ["what shall we watch", "what can we watch", "find us a film"],
                    needs: [need("age", "age", "Age it has to suit", must: true, ["least": 0, "most": 18]), need("minutes", "minutes", "Longest", ["least": 10, "most": 300]),
                            need("mood", "choice", "Kind of thing", ["choices": moods])]),
            ability("watch.lately", "Watched lately", "What was watched lately on this home's film service, by whose profile it was.", "watching", say: ["what have we been watching"]),
            ability("coming.week", "Coming up", "New episodes and films due in the next seven days.", "coming", say: ["any new episodes", "what is new this week"]),
            ability("downloads.now", "Downloads", "How far along each download is.", "downloads", say: ["how are the downloads", "is it downloaded yet"]),
            ability("downloads.pause", "Pause downloads", "Pauses every download until you start them again.", "downloads", say: ["pause the downloads"], change: true, undo: true),
            ability("requests.film", "Ask for a film", "Asks your home to get a film you haven't got.", "requests", say: ["ask for the film {title}", "can we get the film {title}"],
                    needs: [need("title", "words", "Film", must: true)], change: true, undo: true),
            ability("garden.beds", "The garden", "Which beds are dry, and when each was last watered.", "garden", say: ["how is the garden", "does the garden need water"]),
            ability("garden.water", "Water a bed", "Waters one bed for ten minutes.", "garden", say: ["water the {bed}"],
                    needs: [need("bed", "choice", "Bed", must: true, ["choices": [["id": "beans", "name": "Beans"], ["id": "roses", "name": "Roses"]]])], change: true, undo: true),
            ability("energy.today", "Energy today", "How much electricity the house has used today.", "energy", say: ["how much electricity have we used"]),
            // A sort this version has never heard of.
            ability("bins.next", "Bins", "Which bins go out next.", "bins", say: ["which bins go out next"]),
        ]
    }

    private var photos: [[String: Any]] {
        guard hasPhotos else { return [] }
        let text = [Self.need("words", "words", "Who or what"), Self.need("from", "day", "From"), Self.need("until", "day", "Until"), Self.need("place", "words", "Place")]
        let photo = Self.need("photo", "thing", "Photo", must: true)
        return [
            Self.ability("photos.search", "Look for photos", "Finds photos in the albums you share, by words, day or place.", "photos",
                         say: ["photos of {words}", "photos from {from}", "show me photos of {words}", "pictures of {words}"], needs: text),
            Self.ability("photos.this_day", "This day in other years", "Photos taken on this day in other years.", "photos", say: ["photos on this day"], needs: [Self.need("day", "day", "Day", must: true)]),
            Self.ability("photos.albums", "Albums worth making", "Days with enough photos for an album.", "photos", say: ["suggest an album"]),
            Self.ability("photos.make_album", "Make an album", "Makes a shared album from one of those days.", "photos", say: [],
                         needs: [Self.need("group", "thing", "Photos", must: true), Self.need("name", "words", "Name", must: true)], change: true, undo: true),
            Self.ability("photos.ask", "Remember this?", "A few photos with something your home doesn't know about each.", "photos", say: ["remember this"]),
            Self.ability("photos.describe", "Keep your words with a photo", "Saves what you said as the photo's description.", "photos", say: [],
                         needs: [photo, Self.need("words", "words", "Your words", must: true)], change: true, undo: true),
            Self.ability("photos.dont_ask", "Don't ask about a photo", "Leaves one photo out of Remember this?.", "photos", say: [], needs: [photo], change: true, undo: true),
            Self.ability("photos.rest", "Don't bring somebody up", "Leaves somebody's photos out unless you look for them.", "photos", say: [],
                         needs: [Self.need("person", "thing", "Person"), Self.need("photo", "thing", "Photo")], change: true, undo: true),
            Self.ability("photos.picture", "One photo, larger", "Shows one photo larger.", "photos", say: [], needs: [photo]),
        ]
    }

    // MARK: Answers

    mutating func answer(_ kind: HomeLinkKind, _ plain: Data, now: Date, calendar: Calendar) throws -> [String: Any] {
        switch kind {
        case .abilities: return try page(JSONDecoder().decode(HomeAbilities.Ask.self, from: plain).from)
        case .logos: return try logos(JSONDecoder().decode(HomeLogos.Ask.self, from: plain))
        default: return try run(JSONDecoder().decode(HomeDo.Body.self, from: plain), now: now, calendar: calendar)
        }
    }

    private var current: [[String: Any]] {
        var ids: [String] = [], latest: [String: [String: Any]] = [:]
        for one in list {
            guard let id = one["id"] as? String else { continue }
            if latest[id] == nil { ids.append(id) }
            latest[id] = one
        }
        return ids.compactMap { latest[$0] }
    }

    private func page(_ from: Int) -> [String: Any] {
        let all = current, some = Array(all.dropFirst(max(from, 0)).prefix(perPage))
        var fields: [String: Any] = ["list": some, "of": all.count]
        if from + some.count < all.count { fields["next"] = from + some.count }
        if from == 0 { fields["people"] = [["id": "p-sam", "name": "Sam"], ["id": "p-robin", "name": "Robin"], ["id": "p-ella", "name": "Ella"]] }
        return fields
    }

    private mutating func run(_ ask: HomeDo.Body, now: Date, calendar: Calendar) throws -> [String: Any] {
        func no(_ why: String) -> [String: Any] { ["result": ["ok": false, "why": why] as [String: Any]] }
        guard let ability = current.first(where: { $0["id"] as? String == ask.id }) else { return no("no_such_thing") }
        guard ability["v"] as? Int == ask.v else { return no("changed") }
        let with = ask.with ?? [:]
        if let word = ask.undo {
            guard ask.once?.isEmpty == false, var before = done[word], before.ability == ask.id, !before.undone else { return no("too_late") }
            before.undone = true
            done[word] = before
            changes.append("undo " + ask.id)
            if ask.id == "photos.make_album" { _ = albums.popLast() }
            if ask.id == "photos.rest" { resting = [] }
            if ask.id == "photos.describe" { words = [:] }
            if ask.id == "photos.dont_ask" { skipped = [] }
            return ["result": ["ok": true]]
        }
        guard ability["does"] as? String == "change" else { return show(ask, with, now: now, calendar: calendar) }
        guard let word = ask.once, !word.isEmpty else { return no("not_clear") }
        if done[word] != nil { return ["result": ["ok": true, "again": true]] }
        done[word] = Done(ability: ask.id)
        changes.append(([ask.id] + with.sorted { $0.key < $1.key }.map(\.value)).joined(separator: " "))
        switch ask.id {
        case "photos.describe": words[with["photo"] ?? ""] = with["words"]
        case "photos.dont_ask": skipped.insert(with["photo"] ?? "")
        case "photos.rest": resting.insert(with["person"] ?? "")
        case "photos.make_album": albums.append(with["name"] ?? "")
        default: break
        }
        return ["result": ["ok": true]]
    }

    private func picture(_ name: String) -> Any { pictures[name].map { HomeLinkSeal.text($0) } ?? NSNull() }

    private func film(_ id: String, _ title: String, _ note: String, age: Int, minutes: Int, kinds: [String], whose: String? = nil) -> [String: Any] {
        var item: [String: Any] = ["id": id, "title": title, "note": note, "age": age, "minutes": minutes, "kinds": kinds, "picture": picture("film")]
        item["whose"] = whose
        return item
    }

    private func show(_ ask: HomeDo.Body, _ with: HomeValues, now: Date, calendar: Calendar) -> [String: Any] {
        func day(_ offset: Int) -> String { MealDay.stamp(calendar.date(byAdding: .day, value: offset, to: now) ?? now, calendar: calendar) }
        switch ask.id {
        case "watch.pick":
            let all = [film("f1", "The Paper Rocket", "A boy builds a rocket out of newspaper.", age: 0, minutes: 84, kinds: ["space films"]),
                       film("f2", "Moon Harbour", "Three friends and a lighthouse on the moon.", age: 7, minutes: 96, kinds: ["space films"]),
                       film("f3", "Otter Street", "The otters move in next door.", age: 0, minutes: 25, kinds: ["animal programmes"]),
                       film("f4", "The Long Tide", "A quiet drama by the sea.", age: 15, minutes: 128, kinds: ["dramas"])]
            let age = with["age"].flatMap { Int($0) } ?? 0, longest = with["minutes"].flatMap { Int($0) } ?? 1_000
            return ["show": [["is": "list", "title": "You could watch", "items": all.filter { ($0["age"] as? Int ?? 18) <= age && ($0["minutes"] as? Int ?? 0) <= longest }] as [String: Any]]]
        case "watch.lately":
            return ["show": [["is": "list", "title": "Lately", "items": [
                film("w1", "Moon Harbour", "Finished", age: 7, minutes: 96, kinds: ["space films"], whose: "p-ella"),
                film("w2", "The Paper Rocket", "Finished", age: 0, minutes: 84, kinds: ["space films"], whose: "p-ella"),
                film("w3", "Stars for Breakfast", "Half way", age: 0, minutes: 50, kinds: ["space films"], whose: "p-ella"),
                film("w4", "The Long Tide", "Finished", age: 15, minutes: 128, kinds: ["dramas"], whose: "p-robin"),
                film("w5", "Allotment Rescue", "Finished", age: 0, minutes: 45, kinds: ["gardening programmes"], whose: "p-sam")]] as [String: Any]]]
        case "coming.week":
            let days: [[String: Any]] = (0..<7).map { offset in
                let items: [[String: Any]] = offset == 2 ? [["id": "c1", "title": "Otter Street, series 2"]] : offset == 5 ? [["id": "c2", "title": "The Clockwork Kite"], ["id": "c3", "title": "Allotment Rescue"]] : []
                return ["day": day(offset), "items": items]
            }
            return ["show": [["is": "week", "title": "New this week", "days": days] as [String: Any]]]
        case "downloads.now":
            return ["show": [["is": "progress", "name": "The Clockwork Kite", "done": 62, "note": "About 10 minutes left"] as [String: Any], ["is": "line", "text": "One more is waiting."] as [String: Any]]]
        case "garden.beds":
            return ["show": [["is": "list", "title": "Dry beds", "items": [["id": "b1", "title": "Beans", "note": "Watered 3 days ago"], ["id": "b2", "title": "Roses", "note": "Watered yesterday"]]] as [String: Any]]]
        case "energy.today":
            return ["show": [["is": "figure", "name": "Used today", "value": 7.4, "unit": "kWh", "note": "The dishwasher was a fifth of it."] as [String: Any]]]
        case "bins.next":
            return ["show": [["is": "line", "text": "Recycling goes out on Thursday."], ["is": "map", "text": "A shape from later"]]]
        case "photos.search":
            var some = album(now: now, calendar: calendar)
            if let from = with["from"] { some = some.filter { ($0["day"] as? String ?? "") >= from && ($0["day"] as? String ?? "") <= (with["until"] ?? from) } }
            if let place = with["place"] { some = some.filter { ($0["place"] as? String ?? "").lowercased().contains(place.lowercased()) } }
            let start = max(ask.from ?? 0, 0), few = Array(some.dropFirst(start).prefix(4))
            var fields: [String: Any] = ["show": [["is": "list", "items": few] as [String: Any]]]
            if start + few.count < some.count { fields["next"] = start + few.count }
            return fields
        case "photos.this_day":
            return ["show": [["is": "list", "title": "On this day", "items": Array(album(now: now, calendar: calendar).suffix(2))] as [String: Any]]]
        case "photos.albums":
            let groups: [[String: Any]] = [
                ["id": "g1", "title": "", "day": day(-138), "until": day(-136), "place": "Sandy Bay", "count": 42, "type": "album", "shared": true, "picture": picture("sea")],
                ["id": "g2", "title": "", "day": day(-40), "place": "Harbour Farm", "count": 18, "type": "album", "shared": true, "picture": picture("hill")]]
            return ["show": [["is": "list", "title": "Albums worth making", "items": groups] as [String: Any]]]
        case "photos.ask":
            let all = album(now: now, calendar: calendar), ella: [String: Any] = ["id": "u-ella", "name": "Ella"], somebody: [String: Any] = ["id": "u-7", "name": ""]
            var first = all[0], second = all[1], third = all[2]
            first["people"] = [ella, somebody]
            second["place"] = nil
            third["people"] = [ella, ["id": "u-9", "name": ""] as [String: Any]]
            let questions: [[String: Any]] = [["is": "question", "about": "who", "photo": first, "unknown": 1, "child": false], ["is": "question", "about": "where", "photo": second],
                                              // It can't tell whether this is somebody's child, so the app mustn't ask who.
                                              ["is": "question", "about": "who", "photo": third, "unknown": 1]]
            return ["show": questions.filter { question in
                let photo = question["photo"] as? [String: Any], people = photo?["people"] as? [[String: Any]] ?? []
                return !skipped.contains(photo?["id"] as? String ?? "") && people.allSatisfy { !resting.contains($0["id"] as? String ?? "") }
            }]
        case "photos.picture":
            guard let one = album(now: now, calendar: calendar).first(where: { $0["id"] as? String == with["photo"] }) else { return ["result": ["ok": false, "why": "no_such_thing"] as [String: Any]] }
            return ["show": [["is": "thing", "item": one] as [String: Any]]]
        default:
            return ["result": ["ok": false, "why": "no_such_thing"] as [String: Any]]
        }
    }

    /// Six shared photos, and two that must never be shown.
    private func album(now: Date, calendar: Calendar) -> [[String: Any]] {
        func day(_ offset: Int) -> String { MealDay.stamp(calendar.date(byAdding: .day, value: offset, to: now) ?? now, calendar: calendar) }
        func photo(_ id: String, _ offset: Int, _ place: String, _ drawing: String, _ people: [(String, String)]) -> [String: Any] {
            ["id": id, "title": words[id] ?? "", "day": day(offset), "place": place, "picture": picture(drawing), "type": "photo", "shared": true,
             "people": people.map { ["id": $0.0, "name": $0.1] }]
        }
        var receipt = photo("x1", -10, "Home", "hill", []), hidden = photo("x2", -11, "Home", "hill", [])
        receipt["type"] = "document"
        hidden["shared"] = false
        return [photo("h1", -138, "Sandy Bay", "sea", [("u-ella", "Ella")]), photo("h2", -137, "Sandy Bay", "sea", [("u-gran", "Gran")]),
                photo("h3", -136, "Sandy Bay", "sun", [("u-ella", "Ella"), ("u-gran", "Gran")]), receipt, hidden,
                photo("h4", -40, "Harbour Farm", "hill", [("u-ella", "Ella")]), photo("h5", -365, "The park", "sun", [("u-ella", "Ella")]), photo("h6", -730, "The park", "hill", [("u-gran", "Gran")])]
    }

    // MARK: Logos

    /// A list, a page of it, or a few by their sites.
    private mutating func logos(_ ask: HomeLogos.Ask) throws -> [String: Any] {
        let asked = [ask.list != nil, ask.from != nil, ask.find != nil].filter { $0 }.count
        guard asked == 1 else { throw HomeLinkError.unreadable }
        let png = pictures["logo"].map { HomeLinkSeal.text($0) } ?? ""
        if let list = ask.list {
            logoAsks.append("list \(list.count)")
            guard list.count <= HomeLogos.mostListed else { throw HomeLinkError.tooBig }
            sites = list.map { ($0.id, $0.site) }
            if ready == 0 { ready = sites.count }
            return ["logos": [Any](), "ready": ready, "of": sites.count]
        }
        if let find = ask.find {
            logoAsks.append("find " + find.joined(separator: " "))
            guard find.count <= HomeLogos.mostToFind else { throw HomeLinkError.tooBig }
            found += find
            return ["logos": find.map { ["id": $0, "png": png] }, "ready": ready, "of": sites.count]
        }
        let from = max(ask.from ?? 0, 0)
        logoAsks.append("from \(from)")
        let some = sites.prefix(ready).dropFirst(from).prefix(100)
        var fields: [String: Any] = ["logos": some.map { ["id": $0.id, "png": png] }, "ready": min(ready, sites.count), "of": sites.count]
        if from + some.count < min(ready, sites.count) { fields["next"] = from + some.count }
        return fields
    }
}
#endif
