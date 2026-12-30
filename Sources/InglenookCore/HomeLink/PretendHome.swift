#if DEBUG
import Foundation

/// The home's half of the link, played on this device: for the core tests, and for the UI tests' throwaway
/// vault, where nothing is sent anywhere. Debug builds only. It follows the same rules the real home must.
public struct PretendHome: Sendable {
    public struct Phone: Sendable {
        public var name: String
        public var keys: HomeLinkPublicKeys
        public var last: Int
        public var fridge: HomeLinkFridge?
    }

    public let keys: HomeLinkKeys
    public var name: String
    public var address: String
    public var away: String?
    public var code: String
    public var until: Date
    public private(set) var phones: [String: Phone] = [:]
    /// Which phone used the code, which may ask again until it runs out.
    private var usedBy: String?
    public private(set) var changes: [HomeLinkChange] = []
    /// The shopping and chores as the home puts them together from every phone.
    public private(set) var lines: [String: HomeLinkFridge.Line] = [:]
    public private(set) var chores: [String: HomeLinkFridge.Chore] = [:]
    /// False until the administrator says yes to a phone that has linked: no changes go out, and nothing may be
    /// controlled.
    public var saidYes = true
    /// Things still moving when the home has to answer, by id.
    public var slow: Set<String> = []
    /// What each phone may control, and what was changed. The same for every phone here.
    public var things = HomeThings(on: false, rooms: [], things: [])
    /// Things that don't answer, by id.
    public var broken: Set<String> = []
    public private(set) var automations: [HomeAutomation] = []
    /// The pass each phone was given last: what for, and until when.
    private var passes: [String: (pass: String, thing: String, act: HomeSecureAct, until: Date)] = [:]
    /// Envelopes left for another phone, by mailbox. In memory only, as the real home's must be.
    public private(set) var letters: [String: (from: String, envelope: StepsEnvelope)] = [:]
    /// False for a home built before `steps`.
    public var knowsSteps = true
    /// The charts, the stays and what was asked aloud. Which of them a phone may have is `things.also`.
    public var extras = PretendExtras()
    /// What it can do through the services it holds, and the logos it collected.
    public var abilities = PretendAbilities()
    /// False for a home built before all of those, or with linked phones switched off.
    public var knowsExtras = true
    /// Asked for again in the next answer.
    public var again: [HomeLinkPart] = []

    public init(name: String = "Seaview", address: String = "http://homeassistant.local:8123", away: String? = nil, code: String = "aW52ZW50ZWQtY29kZQ",
                until: Date, keys: HomeLinkKeys = .make()) {
        self.name = name
        self.address = address
        self.away = away
        self.code = code
        self.until = until
        self.keys = keys
    }

    /// A small invented home: a kitchen, a lounge and a hall, with a lock, a garage door and an alarm.
    public static func seaview(now: Date) -> HomeThings {
        func thing(_ id: String, _ room: String?, _ name: String, _ kind: HomeThingKind, _ state: HomeThingState, _ can: Set<String>,
                   _ limits: HomeLimits? = nil) -> HomeThing {
            HomeThing(id: id, room: room, name: name, kind: kind, state: state, at: now.addingTimeInterval(-120), can: can, limits: limits)
        }
        let light: Set<String> = ["on", "off", "brightness"]
        return HomeThings(rooms: [HomeRoom(id: "kitchen", name: "Kitchen"), HomeRoom(id: "lounge", name: "Lounge"), HomeRoom(id: "hall", name: "Hall")], things: [
            thing("l1", "kitchen", "Kitchen ceiling light", .light, .init(on: true, brightness: 80), light),
            thing("l2", "kitchen", "Worktop lamp", .light, .init(on: true, brightness: 40), light),
            thing("l3", "lounge", "Corner lamp", .light, .init(on: false), light.union(["colour"])),
            thing("m1", "lounge", "Lounge speaker", .music, .init(playing: true, volume: 30), ["play", "pause", "next", "volume"]),
            thing("h1", "lounge", "Lounge radiator", .heating, .init(temperature: 18.5, target: 18), ["temperature"], HomeLimits(min: 12, max: 24, step: 0.5)),
            thing("b1", "lounge", "Lounge blind", .blind, .init(open: 100), ["open", "close", "stop", "position"]),
            thing("l4", "hall", "Hall light", .light, .init(on: false), ["on", "off"]),
            thing("k1", "hall", "Front door", .lock, .init(secure: true), ["lock", "unlock"]),
            thing("g1", nil, "Garage door", .garage, .init(secure: true), ["open", "close"]),
            thing("a1", nil, "House alarm", .alarm, .init(mode: "off"), ["arm_home", "arm_away", "disarm"]),
            thing("s1", nil, "Film night", .scene, .init(), ["start"]),
        ], triggers: ["time", "sun", "home"])
    }

    /// A new code, for another phone.
    public mutating func showAnother(_ code: String, until: Date) {
        self.code = code
        self.until = until
        usedBy = nil
    }

    /// What its QR code holds.
    public func offer() throws -> String {
        let mine = try keys.publicKeys()
        var fields: [String: Any] = ["inglenook": "home-link", "v": HomeLink.version, "name": name, "address": address, "code": code,
                                     "seal": HomeLinkSeal.text(mine.seal), "sign": HomeLinkSeal.text(mine.sign), "until": HomeLink.stamp(until)]
        fields["away"] = away
        return String(decoding: try JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys, .withoutEscapingSlashes]), as: UTF8.self)
    }

    /// Something someone did at the screen.
    public mutating func happen(_ what: String, _ itemID: String, at: Date, day: String? = nil, text: String? = nil) {
        changes.append(HomeLinkChange(number: (changes.last?.number ?? 0) + 1, at: at, what: what, itemID: itemID, day: day, text: text))
    }

    /// The home's administrator takes a phone's link back.
    public mutating func forget(_ phone: String) {
        phones[phone] = nil
        letters = letters.filter { $0.value.from != phone }
        extras.leave(phone)
    }

    /// Something asked aloud at home, for every phone that may read it.
    public mutating func say(_ question: String, _ answer: String, room: String, at: Date) throws {
        guard things.also.contains(HomeLinkKind.spoken.rawValue) else { return }
        try extras.say(question, answer, room: room, at: at, to: phones.mapValues(\.keys))
    }

    /// A phone's own answer to one message, or the refusal as `GuardedHTTP` reports it.
    public mutating func answer(path: String, body: Data, now: Date) throws -> Data {
        guard let asked = try? JSONDecoder().decode(HomeLinkEnvelope.self, from: body), asked.kind.path == path,
              let sent = HomeLink.date(asked.t) else { throw Self.refusal(400, "bad_message") }
        guard asked.v == HomeLink.version else { throw Self.refusal(426, "version") }
        guard abs(sent.timeIntervalSince(now)) <= 600 else { throw Self.refusal(400, "clock") }
        if asked.kind == .link { return try link(asked, now: now) }
        guard var phone = phones[asked.phone] else { throw Self.refusal(403, "not_linked") }
        guard let plain = try? HomeLinkSeal.open(asked, .toHome, from: phone.keys, with: keys) else { throw Self.refusal(400, "bad_message") }
        guard asked.n > phone.last else { throw Self.refusal(409, "counter", last: phone.last) }
        phone.last = asked.n
        phones[asked.phone] = phone
        switch asked.kind {
        case .link:
            throw Self.refusal(400, "bad_message")
        case .fridge:
            guard let fridge = try? JSONDecoder().decode(HomeLinkFridge.self, from: plain) else { throw Self.refusal(400, "bad_message") }
            take(fridge, from: asked.phone)
            let accepted: [String: Any] = ["events": fridge.events.count, "meals": fridge.meals.count,
                                           "chores": fridge.chores.count, "shopping": fridge.shopping.count]
            let asking = again.map(\.rawValue)
            again = []
            return try reply(["accepted": accepted, "at": HomeLink.stamp(now), "again": asking], to: asked, phone.keys, now)
        case .changes:
            guard let since = try? JSONDecoder().decode(HomeLinkAsk.Since.self, from: plain) else { throw Self.refusal(400, "bad_message") }
            guard saidYes else { return try reply(["changes": [Any](), "last": since.since, "more": false], to: asked, phone.keys, now) }
            let page = changes.filter { $0.number > since.since }.prefix(HomeLinkChanges.most)
            let last = page.last?.number ?? changes.last?.number ?? 0
            let list = try JSONSerialization.jsonObject(with: HomeLink.json().encode(Array(page)))
            return try reply(["changes": list, "last": last, "more": last < (changes.last?.number ?? 0)], to: asked, phone.keys, now)
        case .things:
            guard saidYes else { return try reply(["on": false], to: asked, phone.keys, now) }
            let list = try JSONSerialization.jsonObject(with: HomeLink.json().encode(things)) as? [String: Any] ?? [:]
            return try reply(list, to: asked, phone.keys, now)
        case .control:
            guard let wanted = try? JSONDecoder().decode(HomeControlAsk.Control.self, from: plain) else { throw Self.refusal(400, "bad_message") }
            var results: [[String: Any]] = []
            for command in wanted.do { results.append(try change(command, now: now)) }
            return try reply(["results": results], to: asked, phone.keys, now)
        case .ready:
            guard let wanted = try? JSONDecoder().decode(HomeControlAsk.Ready.self, from: plain),
                  let thing = things.thing(wanted.thing), things.on, thing.can.contains(wanted.act.rawValue), thing.kind == wanted.act.kind else {
                throw Self.refusal(403, "not_allowed")
            }
            let pass = HomeLinkSeal.text(HomeLinkKeys.make().seal)
            passes[asked.phone] = (pass, wanted.thing, wanted.act, now.addingTimeInterval(HomeOwnerCheck.life))
            return try reply(["pass": pass, "life": Int(HomeOwnerCheck.life)], to: asked, phone.keys, now)
        case .secure:
            guard let wanted = try? JSONDecoder().decode(HomeControlAsk.Secure.self, from: plain), wanted.checked == "biometric" else {
                throw Self.refusal(400, "bad_message")
            }
            // Used up whatever happens next, so it can't be tried twice.
            let given = passes.removeValue(forKey: asked.phone)
            guard let given, given.pass == wanted.pass, given.thing == wanted.thing, given.act == wanted.act, now <= given.until else {
                let late: [String: Any] = ["thing": wanted.thing, "ok": false, "why": "expired"]
                return try reply(["results": [late]], to: asked, phone.keys, now)
            }
            let result = try change(wanted.thing, now: now) { state in
                switch wanted.act {
                case .lock, .close: state.secure = true
                case .unlock, .open: state.secure = false
                case .armHome: state.mode = "home"
                case .armAway: state.mode = "away"
                case .disarm: state.mode = "off"
                }
            }
            return try reply(["results": [result]], to: asked, phone.keys, now)
        case .automations:
            guard let wanted = try? JSONDecoder().decode(HomeControlAsk.Automations.self, from: plain) else { throw Self.refusal(400, "bad_message") }
            switch wanted.act {
            case "add":
                guard let new = wanted.automation, automations.count < HomeAutomation.most, new.do.allSatisfy({ $0.asked(in: things) != nil }) else {
                    throw Self.refusal(403, "not_allowed")
                }
                if !automations.contains(where: { $0.id == new.id }) { automations.append(new) }
            case "pause", "resume":
                for index in automations.indices where automations[index].id == wanted.id { automations[index].paused = wanted.act == "pause" }
            case "delete": automations.removeAll { $0.id == wanted.id }
            default: break
            }
            let list = try JSONSerialization.jsonObject(with: HomeLink.json().encode(automations))
            return try reply(["automations": list], to: asked, phone.keys, now)
        case .steps:
            guard knowsSteps, let wanted = try? JSONDecoder().decode(HomeStepsCarrier.Message.self, from: plain) else { throw Self.refusal(400, "bad_message") }
            letters = letters.filter { $0.value.envelope.until > now }
            guard wanted.put.count <= 32, wanted.for.count <= 64 else { throw Self.refusal(413, "too_big") }
            var held: [String] = []
            for envelope in wanted.put where envelope.until > now && envelope.until.timeIntervalSince(now) <= 26 * 3_600 {
                let there = letters[envelope.mailbox]?.envelope
                if let there, there.counter > envelope.counter { continue }
                if there?.counter != envelope.counter { letters[envelope.mailbox] = (asked.phone, envelope) }
                held.append(envelope.mailbox)
            }
            let found = try JSONSerialization.jsonObject(with: HomeLink.json().encode(wanted.for.compactMap { letters[$0]?.envelope }))
            return try reply(["put": held, "found": found], to: asked, phone.keys, now)
        case .charts, .spoken, .visitors, .pin:
            guard knowsExtras else { throw Self.refusal(404, "bad_message") }
            guard saidYes, things.also.contains(asked.kind.rawValue) else { throw Self.refusal(403, "not_allowed") }
            extras.pins.names[asked.phone] = phone.name
            guard let fields = try? extras.answer(asked.kind, plain, phone: asked.phone, now: now) else { throw Self.refusal(400, "bad_message") }
            return try reply(fields, to: asked, phone.keys, now)
        case .abilities, .run, .logos:
            guard knowsExtras else { throw Self.refusal(404, "bad_message") }
            guard saidYes, things.also.contains(asked.kind.rawValue) else { throw Self.refusal(403, "not_allowed") }
            let fields: [String: Any]
            do {
                fields = try abilities.answer(asked.kind, plain, now: now, calendar: extras.calendar)
            } catch HomeLinkError.tooBig {
                throw Self.refusal(413, "too_big")
            } catch {
                throw Self.refusal(400, "bad_message")
            }
            return try reply(fields, to: asked, phone.keys, now)
        case .leave:
            phones[asked.phone] = nil
            extras.leave(asked.phone)
            lines = [:]
            chores = [:]
            automations = []
            letters = letters.filter { $0.value.from != asked.phone }
            return try reply(["deleted": true], to: asked, phone.keys, now)
        }
    }

    private mutating func link(_ asked: HomeLinkEnvelope, now: Date) throws -> Data {
        // The key it is signed with is inside, so it is opened first.
        guard let plain = try? HomeLinkSeal.unseal(asked, .toHome, with: keys),
              let ask = try? JSONDecoder().decode(HomeLinkAsk.Link.self, from: plain),
              let seal = HomeLinkSeal.data(ask.seal), let sign = HomeLinkSeal.data(ask.sign),
              let theirs = try? HomeLinkPublicKeys(seal: seal, sign: sign),
              (try? HomeLinkSeal.check(asked, .toHome, from: theirs)) != nil else { throw Self.refusal(400, "bad_message") }
        guard ask.code == code, now < until, usedBy == nil || usedBy == asked.phone else { throw Self.refusal(403, "code_ended") }
        if let there = phones[asked.phone] {
            guard there.keys == theirs else { throw Self.refusal(403, "code_ended") }
            guard asked.n > there.last else { throw Self.refusal(409, "counter", last: there.last) }
        }
        usedBy = asked.phone
        phones[asked.phone] = Phone(name: ask.phoneName, keys: theirs, last: asked.n, fridge: nil)
        return try reply(["name": name, "voice": "Ingle", "something_new": [1, 2]], to: asked, theirs, now)
    }

    /// An everyday change, checked here as the real home must: a lock sent this way is refused.
    private mutating func change(_ command: HomeCommand, now: Date) throws -> [String: Any] {
        guard let act = command.asked(in: things) else { return ["thing": command.thing, "ok": false, "why": "not_allowed"] }
        return try change(command.thing, now: now) { state in
            switch act {
            case .on: state.on = true
            case .off: state.on = false
            case .brightness(let figure):
                state.on = true
                state.brightness = figure
            case .colour(let colour): state.colour = colour.rawValue
            case .play: state.playing = true
            case .pause: state.playing = false
            case .volume(let figure): state.volume = figure
            case .temperature(let degrees): state.target = degrees
            case .open: state.open = 100
            case .close: state.open = 0
            case .position(let figure): state.open = figure
            case .next, .stop, .start: break
            }
        }
    }

    private mutating func change(_ id: String, now: Date, _ change: (inout HomeThingState) -> Void) throws -> [String: Any] {
        guard things.on, var state = things.thing(id)?.state else { return ["thing": id, "ok": false, "why": "not_allowed"] }
        guard !broken.contains(id) else { return ["thing": id, "ok": false, "why": "unreachable"] }
        let at = HomeLink.stamp(now)
        guard !slow.contains(id) else {
            let last = try JSONSerialization.jsonObject(with: HomeLink.json().encode(state))
            return ["thing": id, "ok": false, "why": "failed", "state": last, "at": at]
        }
        change(&state)
        things.heard(id, state, at: at)
        let said = try JSONSerialization.jsonObject(with: HomeLink.json().encode(state))
        return ["thing": id, "ok": true, "state": said, "at": at]
    }

    /// Events and meals take the place of what the phone sent before; the newest change to a line or chore wins.
    private mutating func take(_ fridge: HomeLinkFridge, from phone: String) {
        phones[phone]?.fridge = fridge
        for line in fridge.shopping where (lines[line.id]?.at ?? "") <= line.at { lines[line.id] = line.gone == true ? nil : line }
        for chore in fridge.chores where (chores[chore.id]?.at ?? "") <= chore.at { chores[chore.id] = chore.gone == true ? nil : chore }
        if !fridge.parts.contains(.shopping) { lines = [:] }
        if !fridge.parts.contains(.chores) { chores = [:] }
    }

    private func reply(_ fields: [String: Any], to asked: HomeLinkEnvelope, _ phone: HomeLinkPublicKeys, _ now: Date) throws -> Data {
        let plain = try JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys, .withoutEscapingSlashes])
        return try HomeLink.json().encode(HomeLinkSeal.seal(plain, .toPhone, kind: asked.kind, phone: asked.phone, n: asked.n, at: now, to: phone, by: keys))
    }

    private static func refusal(_ status: Int, _ code: String, last: Int? = nil) -> BrainError {
        .provider(status: status, message: last.map { "{\"error\":\"\(code)\",\"last\":\($0)}" } ?? "{\"error\":\"\(code)\"}")
    }
}
#endif
