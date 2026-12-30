import Foundation

// Automations the home runs by itself, made on this phone. They are data from a fixed list: one thing to wait
// for, and up to 10 of the changes that go straight away. Never code, never a template, and never a lock, a
// garage door or the alarm, which `HomeCommand` can't hold. Each changes what happens later by itself, so each
// waits for a tap on a sentence that says exactly what it will do (rule 4).

/// What an automation waits for.
public struct HomeTrigger: Codable, Sendable, Hashable {
    public enum Kind: String, Codable, Sendable, CaseIterable, Hashable {
        case time, sun, home
    }

    public var type: Kind
    /// For a time: "07:00", by the home's own clock.
    public var at: String?
    /// For the sun: "sunset" or "sunrise". For home: "first_in" or "last_out".
    public var event: String?
    /// For the sun: minutes after it, or before it when less than nothing.
    public var offset: Int?
    /// "mon" to "sun", in order. Empty is every day.
    public var days: [String]

    static let week = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"]
    static let names = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]

    public init(type: Kind, at: String? = nil, event: String? = nil, offset: Int? = nil, days: [String] = []) {
        self.type = type
        self.at = at
        self.event = event
        self.offset = offset
        let chosen = Self.week.filter(days.contains)
        self.days = chosen.count == Self.week.count ? [] : chosen
    }

    public static func time(hour: Int, minute: Int, days: [String] = []) -> HomeTrigger {
        func two(_ value: Int) -> String { value < 10 ? "0\(value)" : "\(value)" }
        return HomeTrigger(type: .time, at: two(hour) + ":" + two(minute), days: days)
    }

    public static func sun(_ event: String, offset: Int = 0, days: [String] = []) -> HomeTrigger {
        HomeTrigger(type: .sun, event: event, offset: offset, days: days)
    }

    public static func home(_ event: String) -> HomeTrigger { HomeTrigger(type: .home, event: event) }

    var isValid: Bool {
        guard days.allSatisfy(Self.week.contains) else { return false }
        switch type {
        case .time:
            let parts = (at ?? "").split(separator: ":")
            guard at?.count == 5, parts.count == 2, let hour = Int(parts[0]), let minute = Int(parts[1]) else { return false }
            return (0...23).contains(hour) && (0...59).contains(minute) && event == nil && offset == nil
        case .sun: return ["sunset", "sunrise"].contains(event ?? "") && (-120...120).contains(offset ?? 0) && at == nil
        case .home: return ["first_in", "last_out"].contains(event ?? "") && at == nil && offset == nil && days.isEmpty
        }
    }

    /// "Every weekday at 07:00", "Every day, 30 minutes before sunset", "When the last person leaves".
    public var words: String {
        let when: String
        switch days {
        case []: when = "Every day"
        case ["mon", "tue", "wed", "thu", "fri"]: when = "Every weekday"
        case ["sat", "sun"]: when = "Every Saturday and Sunday"
        default: when = "Every " + HomeCommands.join(days.compactMap { Self.week.firstIndex(of: $0).map { Self.names[$0] } })
        }
        switch type {
        case .time: return "\(when) at \(at ?? "")"
        case .sun:
            let minutes = offset ?? 0
            guard minutes != 0 else { return "\(when) at \(event ?? "")" }
            return "\(when), \(abs(minutes)) minutes \(minutes < 0 ? "before" : "after") \(event ?? "")"
        case .home: return event == "first_in" ? "When the first person gets home" : "When the last person leaves"
        }
    }
}

public struct HomeAutomation: Codable, Sendable, Hashable, Identifiable {
    static let mostSteps = 10
    /// The home keeps no more than this for one phone.
    public static let most = 30

    public let id: String
    public let when: HomeTrigger
    public let `do`: [HomeCommand]
    public var paused: Bool

    private init(id: String, when: HomeTrigger, do steps: [HomeCommand], paused: Bool) {
        self.id = id
        self.when = when
        self.do = steps
        self.paused = paused
    }

    public static func make(when: HomeTrigger, do steps: [HomeCommand], in home: HomeThings) throws -> HomeAutomation {
        guard when.isValid else { throw HomeRefusal("Inglenook can't tell when that should happen.") }
        guard home.triggers.contains(when.type.rawValue) else { throw HomeRefusal("Your home doesn't offer that as something to wait for.") }
        guard !steps.isEmpty, steps.count <= mostSteps else { throw HomeRefusal("An automation does between 1 and \(mostSteps) things.") }
        guard steps.allSatisfy({ $0.asked(in: home) != nil }) else { throw HomeRefusal("Your home doesn't let this phone do that.") }
        return HomeAutomation(id: try id(when, steps), when: when, do: steps, paused: false)
    }

    /// The same automation has the same id, so asking twice makes one. In the form of a UUID.
    private static func id(_ when: HomeTrigger, _ steps: [HomeCommand]) throws -> String {
        let hash = Array(HomeLinkSeal.hash(try HomeLink.json().encode(HomeAutomation(id: "", when: when, do: steps, paused: false))))
        return [0..<8, 8..<12, 12..<16, 16..<20, 20..<32].map { String(hash[$0]) }.joined(separator: "-")
    }

    /// Exactly what it will do: "Every weekday at 07:00: turn on Hall light and set Lounge heating to 20 degrees."
    public func sentence(in home: HomeThings) -> String { "\(when.words): \(self.do.words(in: home))." }

    func saysTheSame(as other: HomeAutomation) -> Bool { when == other.when && self.do == other.do }

    /// A few to offer, from what the home has. Nothing is made until one is chosen and confirmed.
    public static func ideas(in home: HomeThings, besides made: [HomeAutomation]) -> [HomeAutomation] {
        let everyday = home.things.filter { !$0.kind.isSecure }
        let lights = everyday.filter { $0.kind == .light }
        func steps(_ act: HomeAct, _ things: [HomeThing]) -> [HomeCommand] { things.compactMap { try? HomeCommand.make(act, for: $0) } }
        var ideas: [HomeAutomation?] = []
        if let light = lights.first(where: { $0.can.contains("on") }) {
            ideas.append(try? make(when: .sun("sunset"), do: steps(.on, [light]), in: home))
        }
        ideas.append(try? make(when: .home("last_out"), do: Array(steps(.off, lights).prefix(mostSteps)), in: home))
        ideas.append(try? make(when: .time(hour: 23, minute: 0), do: Array(steps(.off, lights).prefix(mostSteps)), in: home))
        return ideas.compactMap { $0 }.filter { idea in !made.contains { $0.saysTheSame(as: idea) } }
    }
}

/// The home's list of those this phone made.
public struct HomeAutomations: Decodable, Sendable {
    public var automations: [HomeAutomation]

    enum CodingKeys: String, CodingKey { case automations }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        automations = try c.decode([Lenient<HomeAutomation>].self, forKey: .automations).compactMap(\.value)
    }
}

extension HomeControlAsk {
    struct Automations: Codable, Sendable {
        var act: String
        var automation: HomeAutomation?
        var id: String?
    }

    public static func automations() throws -> Data { try HomeLink.json().encode(Automations(act: "list")) }

    /// Only after the person's tap on its sentence.
    public static func add(_ automation: HomeAutomation, in home: HomeThings) throws -> Data {
        // Made again, so nothing that has left the home's list goes.
        let again = try HomeAutomation.make(when: automation.when, do: automation.do, in: home)
        guard again.saysTheSame(as: automation) else { throw HomeRefusal("Your home has changed. Try again.") }
        return try HomeLink.json().encode(Automations(act: "add", automation: automation))
    }

    public static func pause(_ id: String, _ paused: Bool) throws -> Data {
        try HomeLink.json().encode(Automations(act: paused ? "pause" : "resume", id: id))
    }

    public static func delete(_ id: String) throws -> Data { try HomeLink.json().encode(Automations(act: "delete", id: id)) }
}
