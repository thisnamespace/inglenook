#if DEBUG
import Foundation

/// The pretend home's charts, stays and what was asked aloud (`PretendHome`), by the rules the real one keeps. Debug
/// builds only, and everyone in it is invented.
public struct PretendExtras: Sendable {
    public struct Chart: Sendable {
        public var id: String
        public var name: String
        public var chores: [String]
        public var often: Set<String> = []
        public var known: [String] = []
        /// Stickers by day, then chore.
        public var week: [String: [String: [String]]] = [:]
        public var path: [String] = []
        public var presents: [HomePresent] = []
        public var theme = "space"

        public init(id: String, name: String, chores: [String]) {
            self.id = id
            self.name = name
            self.chores = chores
        }
    }

    struct Said: Sendable {
        var id: String
        var at: String
        var room: String
        /// Sealed for each phone that hasn't collected it.
        var sealed: [String: String]
        var to: [String]
    }

    public var charts: [Chart] = []
    public var stickers: [String: [String]] = ["Space": ["rocket", "comet"], "Animals": ["fox", "cat-face"]]
    public private(set) var own: [(id: String, name: String, png: Data)] = []
    public var rooms: [HomeStayRoom] = []
    public private(set) var stays: [HomeStay] = []
    private(set) var said: [Said] = []
    private var toForget: [String: [String]] = [:]
    /// The pictures that are up (`PretendPins`).
    public var pins = PretendPins()
    /// The words of changes done, by phone.
    private var done: [String: [String]] = [:]
    /// Says it is still doing the next change, this many times.
    public var busyFor = 0
    public var calendar = Calendar.current

    public init() {}

    /// Two children with a week begun, two rooms, and nothing asked aloud.
    public static func seaview(now: Date, calendar: Calendar = .current) -> PretendExtras {
        var extras = PretendExtras()
        extras.calendar = calendar
        extras.stickers = ["Space": ["rocket", "comet", "robot", "full-moon-face"], "Animals": ["fox", "cat-face", "dog-face", "rabbit-face"]]
        var percy = Chart(id: "chart-percy", name: "Percy", chores: ["Brush teeth", "Feed the fish", "Tidy toys"])
        percy.often = ["Brush teeth"]
        percy.known = ["Water plants"]
        percy.presents = [HomePresent(id: "present-1", name: "Swimming with Gran", goal: 5), HomePresent(id: "present-2", name: "New crayons", goal: 10)]
        let today = extras.days(now).last { $0 <= MealDay.stamp(now, calendar: calendar) } ?? MealDay.stamp(now, calendar: calendar)
        percy.week = [today: ["Brush teeth": ["rocket", "fox"], "Feed the fish": ["comet"]]]
        percy.path = ["cat-face", "rocket", "fox", "comet"]
        var ella = Chart(id: "chart-ella", name: "Ella", chores: ["Make bed", "Reading"])
        ella.theme = "sea"
        ella.path = ["fox", "robot", "comet"]
        ella.presents = [HomePresent(id: "present-3", name: "Cinema", goal: 3)]
        extras.charts = [percy, ella]
        extras.rooms = [HomeStayRoom(id: "spare_room", name: "Spare room", min: 12, max: 24), HomeStayRoom(id: "study", name: "Study", min: 12, max: 22)]
        return extras
    }

    func days(_ now: Date) -> [String] {
        let start = calendar.startOfDay(for: now)
        let sinceMonday = (calendar.component(.weekday, from: start) + 5) % 7
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0 - sinceMonday, to: start) }.map { MealDay.stamp($0, calendar: calendar) }
    }

    /// Something asked aloud, sealed to each phone as it is asked.
    mutating func say(_ question: String, _ answer: String, room: String, at: Date, to phones: [String: HomeLinkPublicKeys]) throws {
        let id = UUID().uuidString.lowercased().replacingOccurrences(of: "-", with: ""), when = HomeLink.stamp(at)
        let words = try JSONSerialization.data(withJSONObject: ["room": room, "question": question, "answer": answer], options: [.sortedKeys])
        var sealed: [String: String] = [:]
        for (phone, keys) in phones { sealed[phone] = try HomeLinkSeal.sealSaid(words, id: id, at: when, phone: phone, to: keys) }
        said.append(Said(id: id, at: when, room: room, sealed: sealed, to: Array(phones.keys)))
    }

    /// "Forget that", said in a room: the last one from there goes, from the phones that have it too.
    public mutating func forgetLast(in room: String) {
        guard let index = said.lastIndex(where: { $0.room == room }) else { return }
        for phone in said[index].to { toForget[phone, default: []].append(said[index].id) }
        said.remove(at: index)
    }

    mutating func leave(_ phone: String) {
        for index in said.indices { said[index].sealed[phone] = nil }
        toForget[phone] = nil
        pins.up.removeAll { $0.phone == phone }
        done[phone] = nil
    }

    mutating func answer(_ kind: HomeLinkKind, _ plain: Data, phone: String, now: Date) throws -> [String: Any] {
        switch kind {
        case .spoken:
            let ask = try JSONDecoder().decode(SpokenAtHome.Ask.self, from: plain)
            for index in said.indices where ask.got.contains(said[index].id) { said[index].sealed[phone] = nil }
            toForget[phone]?.removeAll { ask.forgot.contains($0) }
            let waiting = said.filter { $0.sealed[phone] != nil }
            return ["spoken": waiting.prefix(40).map { ["id": $0.id, "at": $0.at, "box": $0.sealed[phone] ?? ""] }, "more": waiting.count > 40, "forget": toForget[phone] ?? []]
        case .visitors:
            let ask = try JSONDecoder().decode(HomeStayChange.Body.self, from: plain)
            var fields: [String: Any] = [:]
            if ask.add != nil || ask.end != nil {
                fields["result"] = once(ask.once, phone) { extras in
                    if let stay = ask.add {
                        guard extras.rooms.contains(where: { $0.id == stay.room }) else { return "not_allowed" }
                        extras.stays.removeAll { $0.room == stay.room }
                        extras.stays.append(stay)
                    } else {
                        extras.stays.removeAll { $0.room == ask.end }
                    }
                    return nil
                }
            }
            fields["rooms"] = try Self.object(rooms)
            fields["visitors"] = try Self.object(stays)
            return fields
        case .pin:
            return try answerPins(plain, phone: phone, now: now)
        default:
            let ask = try JSONDecoder().decode(HomeChartChange.Body.self, from: plain.count > 2 ? plain : Data(#"{"do":""}"#.utf8))
            if ask.do == "picture" {
                var fields = try every(now)
                let found = own.first { $0.id == ask.id }
                fields["result"] = found == nil ? ["ok": false, "why": "not_clear"] as [String: Any] : ["ok": true] as [String: Any]
                fields["picture"] = found.map { HomeLinkSeal.text($0.png) }
                return fields
            }
            // Nothing asked for is only a look.
            guard !ask.do.isEmpty else { return try every(now) }
            let result = once(ask.once, phone) { $0.change(ask, now) }
            var fields = try every(now)
            fields["result"] = result
            return fields
        }
    }

    mutating func once(_ word: String?, _ phone: String, _ change: (inout PretendExtras) -> String?) -> [String: Any] {
        guard let word, !word.isEmpty else { return ["ok": false, "why": "not_clear"] }
        if done[phone]?.contains(word) == true { return ["ok": true, "again": true] }
        if busyFor > 0 {
            busyFor -= 1
            return ["ok": false, "why": "doing"]
        }
        if let why = change(&self) { return ["ok": false, "why": why] }
        done[phone, default: []].append(word)
        return ["ok": true]
    }

    private mutating func change(_ ask: HomeChartChange.Body, _ now: Date) -> String? {
        if ask.do == "sticker" {
            guard ask.approved == true else { return "not_approved" }
            guard let id = ask.id, let png = ask.png.flatMap(HomeLinkSeal.data) else { return "not_clear" }
            own.removeAll { $0.id == id }
            own.append((id, ask.name ?? "Our own", png))
            return nil
        }
        if ask.do == "forget_sticker" {
            guard own.contains(where: { $0.id == ask.id }) else { return "not_clear" }
            own.removeAll { $0.id == ask.id }
            return nil
        }
        guard let index = charts.firstIndex(where: { $0.id == ask.child }) else { return "no_such_child" }
        var chart = charts[index]
        let today = MealDay.stamp(now, calendar: calendar), day = ask.day ?? today, chore = ask.chore ?? ""
        switch ask.do {
        case "give":
            guard chart.chores.contains(chore), let sticker = ask.sticker, day <= today, days(now).contains(day),
                  stickers.values.contains(where: { $0.contains(sticker) }) || own.contains(where: { $0.id == sticker }) else { return "failed" }
            var stuck = chart.week[day]?[chore] ?? []
            if chart.often.contains(chore) {
                guard stuck.count < 8 else { return "failed" }
                stuck.append(sticker)
                chart.path.append(sticker)
            } else if let last = stuck.last, let place = chart.path.lastIndex(of: last) {
                chart.path[place] = sticker
                stuck = [sticker]
            } else {
                stuck = [sticker]
                chart.path.append(sticker)
            }
            chart.week[day, default: [:]][chore] = stuck
        case "take_back":
            guard var stuck = chart.week[day]?[chore], let last = stuck.popLast() else { return "failed" }
            chart.week[day]?[chore] = stuck.isEmpty ? nil : stuck
            if let place = chart.path.lastIndex(of: last) { chart.path.remove(at: place) }
        case "chores":
            guard let chores = ask.chores, (1...6).contains(chores.count) else { return "failed" }
            chart.known = chart.chores.filter { !chores.contains($0) } + chart.known.filter { !chores.contains($0) }
            chart.chores = chores
        case "often":
            guard chart.chores.contains(chore), let often = ask.often else { return "failed" }
            if often { chart.often.insert(chore) } else { chart.often.remove(chore) }
        case "presents":
            guard let presents = ask.presents, presents.count <= 6 else { return "not_clear" }
            chart.presents = presents.enumerated().map { HomePresent(id: $1.id ?? "present-new-\($0)", name: $1.name, goal: $1.goal) }
        case "given":
            let goal = chart.presents.first?.goal ?? 10
            guard chart.path.count >= goal else { return "failed" }
            chart.path.removeFirst(goal)
            if !chart.presents.isEmpty { chart.presents.removeFirst() }
        case "theme":
            guard let theme = ask.theme, ["space", "meadow", "sea"].contains(theme) else { return "failed" }
            chart.theme = theme
        default: return "not_clear"
        }
        charts[index] = chart
        return nil
    }

    private func every(_ now: Date) throws -> [String: Any] {
        let days = days(now)
        func row(_ chart: Chart, _ chore: String) -> [String: Any] {
            let stuck = days.map { chart.week[$0]?[chore] ?? [] }
            return ["text": chore, "picture": "star", "week": stuck.map { Self.orNull($0.last) }, "often": chart.often.contains(chore), "many": stuck.map(\.count)]
        }
        let children = try charts.map { chart -> [String: Any] in
            let gone = Set(chart.week.filter { days.contains($0.key) }.values.flatMap(\.keys)).subtracting(chart.chores).sorted()
            return ["id": chart.id, "name": chart.name, "days": days, "today": MealDay.stamp(now, calendar: calendar), "chores": chart.chores.map { row(chart, $0) },
                    "before": gone.map { row(chart, $0) }, "known": chart.known.map { ["text": $0, "picture": "star"] }, "theme": chart.theme,
                    "goal": chart.presents.first?.goal ?? 10, "path": chart.path, "liked": Array(chart.path.suffix(2)), "presents": try Self.object(chart.presents)]
        }
        return ["children": children, "stickers": stickers, "own": own.map { ["id": $0.id, "name": $0.name] }, "themes": ["space", "meadow", "sea"]]
    }

    private static func orNull(_ text: String?) -> Any {
        guard let text else { return NSNull() }
        return text
    }

    static func object<Value: Encodable>(_ value: Value) throws -> Any { try JSONSerialization.jsonObject(with: HomeLink.json().encode(value)) }
}
#endif
