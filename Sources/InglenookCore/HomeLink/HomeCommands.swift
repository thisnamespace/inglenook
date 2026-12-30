import Foundation

// What a phone may ask the home to do. A command is made only from a thing on the home's own list, for
// something that thing can do, within its limits. `HomeCommand` can't be made for a lock, a garage door or the
// alarm at all: those are `HomeSecureCommand`, which goes only with a Face ID made for that one command a few
// seconds before, and a pass the home gave for it.

/// Why something can't be asked for, in words to show.
public struct HomeRefusal: Error, Equatable, Sendable {
    public let message: String

    init(_ message: String) { self.message = message }

    /// Nothing is wrong: there is more to pick.
    public static let choose = HomeRefusal("Choose what to change, and it says here exactly what will happen.")
}

/// The colours that can be asked for by name.
public enum HomeColour: String, Sendable, CaseIterable, Hashable {
    case warmWhite = "#ffd6a5", white = "#ffffff", red = "#ff0000", orange = "#ff8000", yellow = "#ffd500", green = "#00c853",
         blue = "#0050ff", purple = "#8000ff", pink = "#ff4fa3"

    public var label: String {
        switch self {
        case .warmWhite: "Warm white"
        case .white: "White"
        case .red: "Red"
        case .orange: "Orange"
        case .yellow: "Yellow"
        case .green: "Green"
        case .blue: "Blue"
        case .purple: "Purple"
        case .pink: "Pink"
        }
    }
}

/// What goes straight away.
public enum HomeAct: Sendable, Hashable {
    case on, off
    case brightness(Int)
    case colour(HomeColour)
    case play, pause, next
    case volume(Int)
    case temperature(Double)
    case open, close, stop
    case position(Int)
    case start

    /// As it is in a thing's `can`, and in the message.
    public var name: String {
        switch self {
        case .on: "on"
        case .off: "off"
        case .brightness: "brightness"
        case .colour: "colour"
        case .play: "play"
        case .pause: "pause"
        case .next: "next"
        case .volume: "volume"
        case .temperature: "temperature"
        case .open: "open"
        case .close: "close"
        case .stop: "stop"
        case .position: "position"
        case .start: "start"
        }
    }

    /// The kind of thing it is for.
    var kind: HomeThingKind {
        switch self {
        case .on, .off, .brightness, .colour: .light
        case .play, .pause, .next, .volume: .music
        case .temperature: .heating
        case .open, .close, .stop, .position: .blind
        case .start: .scene
        }
    }

    /// The figure asked for, when it is one that a finger drags or steps through (`HomeFigures`).
    public var figure: Double? {
        switch self {
        case .brightness(let figure), .volume(let figure), .position(let figure): Double(figure)
        case .temperature(let degrees): degrees
        case .on, .off, .colour, .play, .pause, .next, .open, .close, .stop, .start: nil
        }
    }

    fileprivate var value: String? {
        switch self {
        case .brightness(let figure), .volume(let figure), .position(let figure): String(figure)
        case .colour(let colour): colour.rawValue
        case .temperature(let degrees): HomeCommand.number(degrees)
        case .on, .off, .play, .pause, .next, .open, .close, .stop, .start: nil
        }
    }

    fileprivate init?(name: String, value: String?) {
        switch (name, value) {
        case ("on", nil): self = .on
        case ("off", nil): self = .off
        case ("play", nil): self = .play
        case ("pause", nil): self = .pause
        case ("next", nil): self = .next
        case ("open", nil): self = .open
        case ("close", nil): self = .close
        case ("stop", nil): self = .stop
        case ("start", nil): self = .start
        case ("brightness", let text?): guard let figure = Int(text) else { return nil }; self = .brightness(figure)
        case ("volume", let text?): guard let figure = Int(text) else { return nil }; self = .volume(figure)
        case ("position", let text?): guard let figure = Int(text) else { return nil }; self = .position(figure)
        case ("temperature", let text?): guard let degrees = Double(text) else { return nil }; self = .temperature(degrees)
        case ("colour", let text?): guard let colour = HomeColour(rawValue: text) else { return nil }; self = .colour(colour)
        default: return nil
        }
    }
}

/// One change to one light, speaker, heater, blind or scene.
public struct HomeCommand: Codable, Sendable, Hashable {
    public let thing: String
    public let act: String
    /// A figure or a colour, always as text.
    public let to: String?

    private init(thing: String, act: String, to: String?) {
        self.thing = thing
        self.act = act
        self.to = to
    }

    /// The only way to make one.
    public static func make(_ act: HomeAct, for thing: HomeThing) throws -> HomeCommand {
        guard !thing.kind.isSecure else { throw HomeRefusal("\(thing.name) needs your tap and Face ID.") }
        guard act.kind == thing.kind, thing.can.contains(act.name) else { throw HomeRefusal("\(thing.name) can't do that from this phone.") }
        var act = act
        switch act {
        case .brightness(let figure): guard (1...100).contains(figure) else { throw HomeRefusal("Brightness goes from 1 to 100.") }
        case .volume(let figure): guard (0...100).contains(figure) else { throw HomeRefusal("Volume goes from 0 to 100.") }
        case .position(let figure): guard (0...100).contains(figure) else { throw HomeRefusal("A blind goes from 0 to 100% open.") }
        case .temperature(let degrees):
            guard let limits = thing.limits, limits.isSensible, degrees.isFinite else { throw HomeRefusal("Your home gave no limits for \(thing.name), so it can't be set from here.") }
            guard degrees >= limits.min, degrees <= limits.max else {
                throw HomeRefusal("\(thing.name) can be set from \(number(limits.min)) to \(number(limits.max)) degrees.")
            }
            let steps = ((degrees - limits.min) / limits.step).rounded()
            act = .temperature(min(limits.max, limits.min + steps * limits.step))
        case .on, .off, .colour, .play, .pause, .next, .open, .close, .stop, .start: break
        }
        return HomeCommand(thing: thing.id, act: act.name, to: act.value)
    }

    /// What it asks for, checked again against the list as it is now.
    func asked(in home: HomeThings) -> HomeAct? {
        guard let thing = home.thing(thing), let asked = HomeAct(name: act, value: to),
              let again = try? HomeCommand.make(asked, for: thing), again == self else { return nil }
        return asked
    }

    /// 20 as "20" and 20.5 as "20.5".
    static func number(_ value: Double) -> String {
        let tenths = (value * 10).rounded() / 10
        return tenths == tenths.rounded() ? String(Int(tenths)) : String(tenths)
    }

    /// "turn off Kitchen lights", to go in a sentence.
    public func words(in home: HomeThings) -> String { phrase(in: home, done: false) }

    /// "turned off Kitchen lights", said only once the home has answered. For the next track and a blind's stop the home
    /// knows only that Home Assistant did it without an error, so they say what was asked.
    func doneWords(in home: HomeThings) -> String { phrase(in: home, done: true) }

    private func phrase(in home: HomeThings, done: Bool) -> String {
        guard let thing = home.thing(thing), let act = HomeAct(name: act, value: to) else { return done ? "changed something" : "change something" }
        let name = thing.name
        switch act {
        case .on: return "\(done ? "turned" : "turn") on \(name)"
        case .off: return "\(done ? "turned" : "turn") off \(name)"
        case .brightness(let figure): return "set \(name) to \(figure)%"
        case .colour(let colour): return "\(done ? "turned" : "turn") \(name) \(colour.label.lowercased())"
        case .play: return "\(done ? "started" : "start") \(name)"
        case .pause: return "\(done ? "paused" : "pause") \(name)"
        case .next: return done ? "asked \(name) for the next track" : "skip to the next track on \(name)"
        case .volume(let figure): return "set the volume of \(name) to \(figure)"
        case .temperature(let degrees): return "set \(name) to \(Self.number(degrees)) degrees"
        case .open: return "\(done ? "opened" : "open") \(name)"
        case .close: return "\(done ? "closed" : "close") \(name)"
        case .stop: return done ? "told \(name) to stop" : "stop \(name)"
        case .position(let figure): return "set \(name) to \(figure)% open"
        case .start: return "\(done ? "started" : "start") \(name)"
        }
    }

    /// The command that puts it back as it was, or nil when that can't be told.
    public func undo(from before: HomeThings) -> HomeCommand? {
        guard let thing = before.thing(thing), let act = HomeAct(name: act, value: to) else { return nil }
        let state = thing.state
        let back: HomeAct?
        switch act {
        case .on: back = state.on == false ? .off : nil
        case .off, .brightness:
            if state.on == false {
                back = .off
            } else if let figure = state.brightness, figure > 0, thing.can.contains("brightness") {
                back = .brightness(figure)
            } else {
                back = state.on == true ? .on : nil
            }
        case .colour: back = state.colour.flatMap(HomeColour.init(rawValue:)).map { .colour($0) }
        case .play: back = state.playing == false ? .pause : nil
        case .pause: back = state.playing == true ? .play : nil
        case .volume: back = state.volume.map { .volume($0) }
        case .temperature: back = state.target.map { .temperature($0) }
        case .open, .close, .position:
            if let figure = state.open {
                back = thing.can.contains("position") ? .position(figure) : figure >= 100 ? .open : figure <= 0 ? .close : nil
            } else {
                back = nil
            }
        case .next, .stop, .start: back = nil
        }
        return back.flatMap { try? HomeCommand.make($0, for: thing) }
    }
}

extension Sequence where Element == HomeCommand {
    /// "turn off Kitchen lights and turn off Hall light": each is said in full.
    public func words(in home: HomeThings) -> String { HomeCommands.join(map { $0.words(in: home) }) }
}

public enum HomeCommands {
    static let most = 40

    static func join(_ parts: [String]) -> String {
        guard let last = parts.last else { return "" }
        return parts.count == 1 ? last : parts.dropLast().joined(separator: ", ") + " and " + last
    }

    static func capital(_ words: String) -> String { words.prefix(1).uppercased() + words.dropFirst() }

    /// "Turn off Kitchen lights", as a card says it.
    public static func sentence(_ commands: [HomeCommand], in home: HomeThings) -> String { capital(commands.words(in: home)) }
}

// MARK: Locks, garage doors and the alarm

public enum HomeSecureAct: String, Codable, Sendable, CaseIterable, Hashable {
    case lock, unlock
    case close, open
    case armHome = "arm_home", armAway = "arm_away", disarm

    var kind: HomeThingKind {
        switch self {
        case .lock, .unlock: .lock
        case .close, .open: .garage
        case .armHome, .armAway, .disarm: .alarm
        }
    }

    /// True for the one that lets someone in.
    public var opensUp: Bool { self == .unlock || self == .open || self == .disarm }
}

/// One change to one lock, garage door or alarm. It says the exact thing's name, and goes only with a
/// `HomeOwnerCheck` made for it.
public struct HomeSecureCommand: Sendable, Hashable, Identifiable {
    public let thing: String
    public let name: String
    public let act: HomeSecureAct

    public var id: String { thing + "/" + act.rawValue }

    public static func make(_ act: HomeSecureAct, for thing: HomeThing) throws -> HomeSecureCommand {
        guard act.kind == thing.kind, thing.can.contains(act.rawValue) else { throw HomeRefusal("\(thing.name) can't do that from this phone.") }
        return HomeSecureCommand(thing: thing.id, name: thing.name, act: act)
    }

    private init(thing: String, name: String, act: HomeSecureAct) {
        self.thing = thing
        self.name = name
        self.act = act
    }

    /// "Unlock Front door", with the thing's own name, for the card, its button and the Face ID prompt.
    public var words: String {
        switch act {
        case .lock: "Lock \(name)"
        case .unlock: "Unlock \(name)"
        case .close: "Close \(name)"
        case .open: "Open \(name)"
        case .armHome: "Set \(name), with someone home"
        case .armAway: "Set \(name), with everyone out"
        case .disarm: "Turn off \(name)"
        }
    }

    var doneWords: String {
        switch act {
        case .lock: "\(name) is locked."
        case .unlock: "\(name) is unlocked."
        case .close: "\(name) is closed."
        case .open: "\(name) is open."
        case .armHome: "\(name) is set, with someone home."
        case .armAway: "\(name) is set, with everyone out."
        case .disarm: "\(name) is off."
        }
    }
}

/// Face ID or Touch ID passed, for one command, at one moment. Made by the app straight after iOS says so, and
/// good for that command only and for a few seconds.
public struct HomeOwnerCheck: Sendable {
    public static let life: TimeInterval = 15

    let command: HomeSecureCommand
    let at: Date

    public init(passedFor command: HomeSecureCommand, at: Date) {
        self.command = command
        self.at = at
    }

    func holds(for command: HomeSecureCommand, now: Date) -> Bool {
        self.command == command && now.timeIntervalSince(at) >= 0 && now.timeIntervalSince(at) <= Self.life
    }
}

// MARK: The messages

public enum HomeControlAsk {
    struct Control: Codable, Sendable { var `do`: [HomeCommand] }

    struct Ready: Codable, Sendable {
        var thing: String
        var act: HomeSecureAct
    }

    struct Secure: Codable, Sendable {
        var thing: String
        var act: HomeSecureAct
        /// The one-time pass the home gave for this thing and this act, a moment ago.
        var pass: String
        /// Says that the phone checked its owner by Face ID or Touch ID, and when.
        var checked: String
        var checkedAt: String

        enum CodingKeys: String, CodingKey { case thing, act, pass, checked, checkedAt = "checked_at" }
    }

    public static func things() -> Data { Data("{}".utf8) }

    /// Everything in it is checked once more against the home's list.
    public static func control(_ commands: [HomeCommand], in home: HomeThings) throws -> Data {
        guard !commands.isEmpty, commands.count <= HomeCommands.most, commands.allSatisfy({ $0.asked(in: home) != nil }) else {
            throw HomeRefusal("Your home doesn't let this phone do that.")
        }
        return try HomeLink.json().encode(Control(do: commands))
    }

    /// Asks for a pass. It changes nothing, and is only asked for once Face ID has passed.
    public static func ready(_ command: HomeSecureCommand, check: HomeOwnerCheck, now: Date) throws -> Data {
        guard check.holds(for: command, now: now) else { throw HomeRefusal(tooLate) }
        return try HomeLink.json().encode(Ready(thing: command.thing, act: command.act))
    }

    /// The change itself. It can't be made without a fresh check for this very command.
    public static func secure(_ command: HomeSecureCommand, check: HomeOwnerCheck, pass: String, now: Date) throws -> Data {
        guard check.holds(for: command, now: now), (16...128).contains(pass.count) else { throw HomeRefusal(tooLate) }
        return try HomeLink.json().encode(Secure(thing: command.thing, act: command.act, pass: pass, checked: "biometric",
                                                 checkedAt: HomeLink.stamp(check.at)))
    }

    static let tooLate = "That took too long, so nothing was changed. Try again."
}

/// What the home says about a change.
public struct HomeControlAnswer: Decodable, Sendable {
    public struct Result: Decodable, Sendable {
        public var thing: String
        public var ok: Bool
        public var state: HomeThingState?
        public var at: String?
        public var why: String?
    }

    public struct Pass: Decodable, Sendable { public var pass: String }

    public var results: [Result]

    enum CodingKeys: String, CodingKey { case results }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        results = try c.decode([Lenient<Result>].self, forKey: .results).compactMap(\.value)
    }

    /// Why one didn't happen, in words.
    static func why(_ code: String?, name: String) -> String {
        switch code {
        case "unreachable": "\(name) isn't answering, so nothing changed there."
        case "not_allowed": "Your home doesn't let this phone change \(name)."
        case "jammed": "\(name) is stuck. Check it."
        case "moving": "\(name) is still moving. Look again in a moment."
        case "open": "\(name) can't be set while something is open."
        case "expired": "That took too long, so nothing was changed. Try again."
        // "failed", a reason this version doesn't know, or no word of it. It may have, so it isn't said that nothing
        // happened.
        default: "Your home couldn't confirm \(name). Check it before you try again."
        }
    }
}

/// What happened, worked out only from the home's answer: nothing is said to be done unless it says so.
public struct HomeOutcome: Sendable, Equatable {
    public var message: String
    public var failed: Bool
    /// Set when a lock, a garage door or the alarm hasn't got there yet, to look at it again.
    public var watch: HomeWatch?

    static func of(_ commands: [HomeCommand], _ answer: HomeControlAnswer, in home: inout HomeThings) -> HomeOutcome {
        var done: [String] = [], trouble: [String] = []
        for command in commands {
            let name = home.thing(command.thing)?.name ?? "It"
            let result = answer.results.first { $0.thing == command.thing }
            // How it is, whether or not it changed.
            if let state = result?.state { home.heard(command.thing, state, at: result?.at ?? "") }
            guard result?.ok == true else {
                trouble.append(HomeControlAnswer.why(result?.why, name: name))
                continue
            }
            done.append(command.doneWords(in: home))
        }
        let said = done.isEmpty ? [] : [HomeCommands.capital(HomeCommands.join(done)) + "."]
        return HomeOutcome(message: (said + trouble).joined(separator: " "), failed: !trouble.isEmpty)
    }

    static func of(_ command: HomeSecureCommand, _ answer: HomeControlAnswer, in home: inout HomeThings) -> HomeOutcome {
        let result = answer.results.first { $0.thing == command.thing }
        if let state = result?.state { home.heard(command.thing, state, at: result?.at ?? "") }
        // After 8 seconds the home has to answer, and "failed" is what it says of a door still closing or an alarm still
        // counting down. "moving" is for a home that can tell the two apart.
        if let result, !result.ok, ["failed", "moving"].contains(result.why) {
            let watch = HomeWatch(command)
            return HomeOutcome(message: watch.words, failed: true, watch: watch)
        }
        guard result?.ok == true else { return HomeOutcome(message: HomeControlAnswer.why(result?.why, name: command.name), failed: true) }
        return HomeOutcome(message: command.doneWords, failed: false)
    }
}

extension HomeThings {
    /// Takes in the home's answer and says what happened.
    public mutating func take(_ answer: HomeControlAnswer, to commands: [HomeCommand]) -> HomeOutcome { .of(commands, answer, in: &self) }
    public mutating func take(_ answer: HomeControlAnswer, to command: HomeSecureCommand) -> HomeOutcome { .of(command, answer, in: &self) }
}
