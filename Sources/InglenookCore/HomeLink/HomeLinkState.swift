import Foundation

// What this phone keeps about its home, in the vault only and on this device only: the keys, the
// address, what was chosen, and what the home has already been sent. The last is kept as identifiers
// and fingerprints, never an event, a meal or a chore's words (rule 6). Listed in Settings, What
// Inglenook knows, and deleted by Unlink.

/// Where one chore or shopping line has got to with the home.
struct HomeLinkMark: Codable, Sendable, Hashable {
    /// What it said when it was last looked at.
    var print: String
    /// When that was noticed, in whole seconds. The newest of two phones' wins at the home.
    var at: Date
    /// The home answered for this.
    var sent = false
    /// The home may have it, so it must be told if it goes.
    var known = false
    var gone = false
}

struct HomeLinkMarks: Codable, Sendable, Hashable {
    var items: [String: HomeLinkMark] = [:]

    var waiting: Bool { items.values.contains { !$0.sent } }

    /// Notices what is new, changed or gone since the last look.
    mutating func note(_ now: [String: String], at date: Date) {
        let date = HomeLink.second(date)
        for (id, print) in now {
            let old = items[id]
            if let old, old.print == print, !old.gone { continue }
            // Always after what it takes the place of, whatever this phone's clock says.
            let at = old.map { max(date, $0.at.addingTimeInterval(1)) } ?? date
            items[id] = HomeLinkMark(print: print, at: at, known: old?.known ?? false)
        }
        for (id, mark) in items where now[id] == nil && !mark.gone {
            items[id] = mark.known ? HomeLinkMark(print: "", at: max(date, mark.at.addingTimeInterval(1)), known: true, gone: true) : nil
        }
    }

    /// The next to send, oldest first.
    func next(_ most: Int) -> [String: HomeLinkMark] {
        let waiting = items.filter { !$0.value.sent }.sorted { ($0.value.at, $0.key) < ($1.value.at, $1.key) }
        return Dictionary(uniqueKeysWithValues: waiting.prefix(most).map { ($0.key, $0.value) })
    }

    /// They are on their way, and may arrive even if no answer does.
    mutating func leaving(_ marks: [String: HomeLinkMark]) {
        for id in marks.keys { items[id]?.known = true }
    }

    /// The home answered for these. One changed again meanwhile stays waiting.
    mutating func answered(_ marks: [String: HomeLinkMark]) {
        for (id, mark) in marks {
            guard let now = items[id], now.print == mark.print, now.at == mark.at, now.gone == mark.gone else { continue }
            if now.gone { items[id] = nil } else { items[id]?.sent = true }
        }
    }

    /// Changed here because the home said so: nothing to tell it back.
    mutating func settle(_ id: String, print: String, at date: Date) {
        items[id] = HomeLinkMark(print: print, at: HomeLink.second(date), sent: true, known: true)
    }

    /// The home asked for everything again.
    mutating func again() {
        for id in items.keys { items[id]?.sent = false }
    }
}

/// A message worked out and ready to send.
public struct HomeLinkOutgoing: Sendable, Equatable {
    public var fridge: HomeLinkFridge
    /// Events left out because they may be trips.
    public var leftOut: Int
    /// True when it says something the home hasn't answered for, or the home is due to hear.
    public var isDue: Bool
    var digest: String
    var chores: [String: HomeLinkMark]
    var shopping: [String: HomeLinkMark]

    public func plain() throws -> Data { try HomeLink.json().encode(fridge) }

    /// The same words laid out to read, for See exactly what goes.
    public func readable() -> String {
        let encoder = HomeLink.json()
        encoder.outputFormatting.insert(.prettyPrinted)
        return (try? encoder.encode(fridge)).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }
}

/// The home's answers, each read with anything unknown ignored.
public enum HomeLinkAnswer {
    public struct Linked: Decodable, Sendable {
        public var name: String?
    }

    public struct Accepted: Decodable, Sendable {
        /// The parts the home wants whole again, as after it was set up afresh.
        public var again: [String]?
    }

    public static func read<Answer: Decodable>(_ type: Answer.Type, from plain: Data) throws -> Answer {
        do { return try JSONDecoder().decode(type, from: plain) } catch { throw HomeLinkError.unreadable }
    }
}

/// What this phone asks and says, each sealed as it is.
public enum HomeLinkAsk {
    struct Link: Codable, Sendable {
        var code: String
        var phoneName: String
        var seal: String
        var sign: String

        enum CodingKeys: String, CodingKey { case code, phoneName = "phone_name", seal, sign }
    }

    struct Since: Codable, Sendable { var since: Int }

    public static func link(code: String, phoneName: String, keys: HomeLinkPublicKeys) throws -> Data {
        let name = HomeLinkText.line(phoneName, most: 60)
        return try HomeLink.json().encode(Link(code: code, phoneName: name.isEmpty ? "Phone" : name,
                                               seal: HomeLinkSeal.text(keys.seal), sign: HomeLinkSeal.text(keys.sign)))
    }

    public static func changes(since: Int) throws -> Data { try HomeLink.json().encode(Since(since: since)) }

    public static func leave() -> Data { Data("{}".utf8) }
}

/// The link itself. Nil in the vault until a home is linked.
public struct HomeLinkState: Codable, Sendable, Equatable {
    /// A random id for this link, new each time.
    public let phone: String
    public let keys: HomeLinkKeys
    public let home: HomeLinkPublicKeys
    public let address: String
    /// The same home over the person's Tailscale. Nil when its code gave none, as every older link.
    public let away: String?
    public internal(set) var name: String
    public let linkedAt: Date
    public private(set) var choices = HomeLinkChoices()
    /// The counter of the last message sent, whatever kind it was.
    public private(set) var counter: Int
    /// When the home last answered for the fridge.
    public private(set) var lastSent: Date?
    /// The home said this phone isn't linked. Nothing more goes until the person tries again.
    public var isRefused = false
    /// The home has shown that someone there said yes to this phone.
    public private(set) var heardYes = false
    /// What was asked aloud at home, for this adult to look back on. Here, so that Unlink deletes it, and no copy or other
    /// device gets it, as with the rest of the link.
    public var spoken = SpokenAtHome()
    /// What the home's abilities were said yes to, and what was learned from them. Here, so that Unlink deletes it all.
    public var abilities = HomeAbilityBook()

    /// The events, meals and parts the home last answered for, as a fingerprint.
    var digest: String?
    var chores = HomeLinkMarks()
    var shopping = HomeLinkMarks()
    /// Everything up to here that happened at home has been dealt with, and these after it.
    public private(set) var cursor = 0
    var handled: Set<Int> = []

    public init(phone: String, keys: HomeLinkKeys, home: HomeLinkPublicKeys, address: String, away: String? = nil, name: String, linkedAt: Date, counter: Int) {
        self.phone = phone
        self.keys = keys
        self.home = home
        self.address = address
        self.away = away.flatMap(HomeLink.awayAddress)
        self.name = HomeLinkText.line(name, most: 60)
        self.linkedAt = linkedAt
        self.counter = counter
    }

    enum CodingKeys: String, CodingKey {
        case phone, keys, home, address, away, name, linkedAt, choices, counter, lastSent, isRefused, heardYes, spoken, abilities, digest, chores, shopping, cursor, handled
    }

    /// Without its keys or its address there is no link. Anything else missing only means more is sent again.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        phone = try c.decode(String.self, forKey: .phone)
        keys = try c.decode(HomeLinkKeys.self, forKey: .keys)
        home = try c.decode(HomeLinkPublicKeys.self, forKey: .home)
        address = try c.decode(String.self, forKey: .address)
        away = ((try? c.decodeIfPresent(String.self, forKey: .away)) ?? nil).flatMap(HomeLink.awayAddress)
        name = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? "Home"
        linkedAt = (try? c.decodeIfPresent(Date.self, forKey: .linkedAt)) ?? Date(timeIntervalSince1970: 0)
        choices = (try? c.decodeIfPresent(HomeLinkChoices.self, forKey: .choices)) ?? HomeLinkChoices()
        counter = (try? c.decodeIfPresent(Int.self, forKey: .counter)) ?? 1
        lastSent = try? c.decodeIfPresent(Date.self, forKey: .lastSent)
        isRefused = (try? c.decodeIfPresent(Bool.self, forKey: .isRefused)) ?? false
        heardYes = (try? c.decodeIfPresent(Bool.self, forKey: .heardYes)) ?? false
        spoken = (try? c.decodeIfPresent(SpokenAtHome.self, forKey: .spoken)) ?? SpokenAtHome()
        abilities = (try? c.decodeIfPresent(HomeAbilityBook.self, forKey: .abilities)) ?? HomeAbilityBook()
        digest = try? c.decodeIfPresent(String.self, forKey: .digest)
        chores = (try? c.decodeIfPresent(HomeLinkMarks.self, forKey: .chores)) ?? HomeLinkMarks()
        shopping = (try? c.decodeIfPresent(HomeLinkMarks.self, forKey: .shopping)) ?? HomeLinkMarks()
        cursor = (try? c.decodeIfPresent(Int.self, forKey: .cursor)) ?? 0
        handled = (try? c.decodeIfPresent(Set<Int>.self, forKey: .handled)) ?? []
    }

    // MARK: Linking

    /// The link, made only from an answer that opens with this phone's key and is signed by the home whose code was
    /// shown. Until then nothing may say "linked", since Home Assistant asks whether the phone says so.
    public static func linked(by answer: Data, to message: HomeLinkEnvelope, offer: HomeLinkOffer, keys: HomeLinkKeys, at now: Date) throws -> HomeLinkState {
        guard message.kind == .link else { throw HomeLinkError.notTheAnswer }
        let plain = try HomeLinkSeal.openAnswer(answer, to: message, from: offer.home, with: keys)
        let name = HomeLinkText.line(try HomeLinkAnswer.read(HomeLinkAnswer.Linked.self, from: plain).name ?? "", most: 60)
        return HomeLinkState(phone: message.phone, keys: keys, home: offer.home, address: offer.address, away: offer.away,
                             name: name.isEmpty ? offer.name : name, linkedAt: now, counter: message.n)
    }

    /// How long the linked screen goes on asking for a yes. The home doesn't say when it has had one, and may have
    /// nothing to send that shows it.
    static let mostWaiting: TimeInterval = 24 * 60 * 60

    /// Just linked, and nothing from the home shows yet that someone there said yes. Until they do it sends no changes
    /// and lets this phone control nothing, which isn't a refusal.
    public func mayWaitForYes(now: Date) -> Bool {
        !heardYes && !isRefused && (0..<Self.mostWaiting).contains(now.timeIntervalSince(linkedAt))
    }

    /// Said on the linked screen while it may be waiting.
    public var waitingWords: String {
        "This phone is linked to \(name). Now Home Assistant asks if that's right, so say yes there. Until then nothing ticked off at home comes here, and this phone can't control anything."
    }

    /// The home let this phone control something, so someone said yes.
    public mutating func heard(_ things: HomeThings) {
        if things.on || !things.also.isEmpty { heardYes = true }
    }

    // MARK: The counter

    /// The farthest the home's own count may move this phone's. A refusal isn't sealed, so a number much
    /// higher is a stranger's.
    static let mostCatchingUp = 1_000

    /// The next counter, taken before the message is sealed and saved before it goes, so none is used twice.
    public mutating func nextCounter() -> Int {
        counter += 1
        return counter
    }

    /// The home has seen a higher counter than this phone remembers. True when it is worth trying again.
    public mutating func catchUp(to last: Int?) -> Bool {
        guard let last, last >= counter, last - counter <= Self.mostCatchingUp else { return false }
        counter = last
        return true
    }

    // MARK: Choosing

    /// Changes what is sent. A part switched off is forgotten here, and the home deletes it when it next hears.
    public mutating func choose(_ change: (inout HomeLinkChoices) -> Void) {
        change(&choices)
        if !choices.chores { chores = HomeLinkMarks() }
        if !choices.shopping { shopping = HomeLinkMarks() }
    }

    // MARK: Sending

    /// Works out the next message from what this phone has read, and notes what changed and when.
    public mutating func prepare(_ seen: HomeLinkSeen) -> HomeLinkOutgoing {
        var parts: [HomeLinkPart] = []
        var fridge = HomeLinkFridge(parts: [], events: [], meals: [], chores: [], shopping: [])
        var leftOut = 0
        if !choices.calendars.isEmpty, seen.readsCalendars {
            parts.append(.events)
            (fridge.events, leftOut) = HomeLinkBuilder.events(seen, calendars: choices.calendars)
        }
        if choices.meals {
            parts.append(.meals)
            fridge.meals = HomeLinkBuilder.meals(seen)
        }
        var chores: [String: HomeLinkMark] = [:], shopping: [String: HomeLinkMark] = [:]
        if choices.chores, seen.readsReminders {
            parts.append(.chores)
            let now = HomeLinkBuilder.chores(seen)
            self.chores.note(now.mapValues { HomeLinkBuilder.fingerprint($0, calendar: seen.calendar) }, at: seen.now)
            chores = self.chores.next(HomeLinkBuilder.mostChanges)
            fridge.chores = Self.inOrder(chores).map { id, mark -> HomeLinkFridge.Chore in
                guard let chore = now[id] else {
                    return HomeLinkFridge.Chore(id: id, at: HomeLink.stamp(mark.at), title: nil, who: nil, due: nil, gone: true)
                }
                return HomeLinkBuilder.chore(chore, id: id, at: mark.at, calendar: seen.calendar)
            }
        } else {
            // Reminders is off, so the home drops them all and is told them afresh when it is on again.
            self.chores = HomeLinkMarks()
        }
        if choices.shopping {
            parts.append(.shopping)
            let now = HomeLinkBuilder.shopping(seen.meals, onlyMe: seen.onlyMe)
            self.shopping.note(now.mapValues { HomeLinkBuilder.fingerprint($0) }, at: seen.now)
            shopping = self.shopping.next(HomeLinkBuilder.mostChanges)
            fridge.shopping = Self.inOrder(shopping).map { id, mark -> HomeLinkFridge.Line in
                guard let item = now[id] else {
                    return HomeLinkFridge.Line(id: id, at: HomeLink.stamp(mark.at), text: nil, done: nil, gone: true)
                }
                return HomeLinkBuilder.line(item, at: mark.at)
            }
        }
        fridge.parts = parts
        // The farthest away go first if a message is too long, which only a very full week could be.
        while !fridge.events.isEmpty, ((try? HomeLink.json().encode(fridge))?.count ?? 0) > HomeLink.maxPlain {
            fridge.events.removeLast()
        }
        var lasting = fridge
        lasting.chores = []
        lasting.shopping = []
        let digest = HomeLinkSeal.hash((try? HomeLink.json().encode(lasting)) ?? Data())
        let quiet = lastSent.map { seen.now.timeIntervalSince($0) } ?? .infinity
        let isDue = digest != self.digest || !chores.isEmpty || !shopping.isEmpty || quiet > HomeLink.sayHelloAfter || quiet < 0
        return HomeLinkOutgoing(fridge: fridge, leftOut: leftOut, isDue: isDue, digest: digest, chores: chores, shopping: shopping)
    }

    private static func inOrder(_ marks: [String: HomeLinkMark]) -> [(String, HomeLinkMark)] {
        marks.sorted { ($0.value.at, $0.key) < ($1.value.at, $1.key) }.map { ($0.key, $0.value) }
    }

    /// Just before it goes.
    public mutating func leaving(_ message: HomeLinkOutgoing) {
        chores.leaving(message.chores)
        shopping.leaving(message.shopping)
    }

    /// The home answered for it.
    public mutating func answered(_ message: HomeLinkOutgoing, _ answer: HomeLinkAnswer.Accepted, at now: Date) {
        chores.answered(message.chores)
        shopping.answered(message.shopping)
        digest = message.digest
        lastSent = now
        isRefused = false
        let again = answer.again ?? []
        if again.contains(HomeLinkPart.chores.rawValue) { chores.again() }
        if again.contains(HomeLinkPart.shopping.rawValue) { shopping.again() }
    }

    /// More changes are waiting than went in one message.
    public var hasMore: Bool { chores.waiting || shopping.waiting }

    // MARK: Hearing back

    /// These were dealt with: ticked here, or answered by the person.
    public mutating func deal(with numbers: [Int]) {
        handled.formUnion(numbers.filter { $0 > cursor })
    }

    /// Moves on past everything dealt with. One still waiting for the person's tap is asked for again next time.
    public mutating func moveOn(past seen: [Int], last: Int) {
        // The home's own count started again, as after it was set up afresh.
        guard last >= cursor else {
            cursor = max(0, last)
            handled = []
            return
        }
        // Before the yes the home sends nothing, whatever has happened there. Nothing is passed over meanwhile.
        if !seen.isEmpty { heardYes = true }
        guard heardYes else { return }
        cursor = seen.filter { $0 > cursor && !handled.contains($0) }.min().map { $0 - 1 } ?? last
        handled = handled.filter { $0 > cursor }
    }

    /// Ticks on the shopping list came from the home, so they aren't told back to it.
    mutating func settle(lines: [String: Date], in meals: MealBook, onlyMe: OnlyMe) {
        let now = HomeLinkBuilder.shopping(meals, onlyMe: onlyMe)
        for (id, at) in lines {
            if let item = now[id] { shopping.settle(id, print: HomeLinkBuilder.fingerprint(item), at: at) }
        }
    }
}

extension Vault {
    /// True while a home is linked and the person hasn't paused it.
    public var homeLinkOn: Bool { homeLinkOn(shown: HomeLink.isShown) }

    func homeLinkOn(shown: Bool) -> Bool { shown && homeLink != nil && policy.allows(.read, on: .homeLink) }

    /// The guard for a message to the home: its own address, or its two, and nothing else, while the link is on.
    public var homeLinkGuard: NetworkGuard { homeLinkGuard(shown: HomeLink.isShown) }

    func homeLinkGuard(shown: Bool) -> NetworkGuard {
        guard homeLinkOn(shown: shown), let homeLink else { return NetworkGuard(allowing: []) }
        return HomeLink.networkGuard(for: homeLink.address, away: homeLink.away)
    }

    /// True while what was asked aloud at home may be fetched: the link is on, this is an adult's own phone, and they
    /// switched it on.
    public var spokenAtHomeOn: Bool { spokenAtHomeOn(shown: HomeLink.isShown) }

    func spokenAtHomeOn(shown: Bool) -> Bool {
        homeLinkOn(shown: shown) && homeLink?.isRefused == false && isAnAdultsPhone && homeLink?.spoken.isOn == true
    }

    /// Keeps a new link, on, with nothing chosen to send and nothing at home to control.
    public mutating func setHomeLink(_ link: HomeLinkState) {
        homeLink = link
        policy.set(Grant(access: .readWrite), for: .homeLink)
    }

    /// Deletes the keys, the address and everything kept about the home.
    public mutating func forgetHomeLink() {
        forgetHomeRoutines()
        homeLink = nil
        policy.set(.off, for: .homeLink)
        policy.set(.off, for: .homeControl)
        policy.set(.off, for: .homeAbilities)
    }

    /// Ticks lines on the shopping list that were ticked off at home. Never removed, as an outside list's aren't.
    public mutating func tick(_ plan: HomeLinkPlan) {
        for id in plan.tickItems { meals.list.tick(id) }
        let book = meals, marked = onlyMe
        homeLink?.settle(lines: plan.lines, in: book, onlyMe: marked)
    }

    /// The person's own yes to something the home asked for: a line added, or put back.
    public mutating func accept(_ question: HomeLinkQuestion, now: Date = Date()) {
        switch question.what {
        case .add:
            meals.list.add(question.text, reason: .outside(list: homeLink?.name ?? "Home"), at: now)
        case .putBack:
            for item in meals.list.items where item.key == question.itemID && item.ticked && !onlyMe.isMarked(.listItem, item.id.uuidString) {
                meals.list.tick(item.id, false)
            }
        }
        homeLink?.deal(with: [question.number])
    }
}
