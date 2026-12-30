import Foundation

// "Turn off the kitchen lights", "make it 20 in the lounge", "turn on the hall light at sunset", understood by
// plain code against the names the home gave. No brain is needed, and none is told the names. A sentence counts
// only when all of it is understood: anything else goes on as it always did.
//
// What is understood is a reading, not an action. A lock, a garage door or the alarm reads as something to put on
// a card, and so does an automation.
public enum HomeSpeech {
    public enum Reading: Sendable, Equatable {
        /// Not about the home, or not wholly understood.
        case none
        /// About the home, and something is missing or can't be done. The words to say.
        case say(String)
        /// Goes straight away when the person's own words asked for it.
        case commands([HomeCommand])
        /// Only ever a card, with a tap and Face ID.
        case secure(HomeSecureCommand)
        /// Only ever a card, with a tap.
        case automation(HomeAutomation)
    }

    static let longest = 200

    // MARK: Before the home is asked for its list

    /// Whether words may be for the home, so it is worth asking for its list. Loose: `read` decides.
    public static func couldBe(_ text: String) -> Bool {
        let said = plain(text)
        guard !said.isEmpty, said.count <= longest else { return false }
        if has("^(?:turn|switch) (?:on|off) |^(?:turn|switch) .+ (?:on|off)$", said) { return true }
        if has("^make it \\d{1,2}\\b.* in |^(?:set|make|turn) .+ to \\d{1,3}\\b", said) { return true }
        return has(starts, said) && has(nouns, said)
    }

    /// Whether words are plainly for the home, so that not reaching it is worth saying.
    public static func isPlainly(_ text: String) -> Bool {
        let said = plain(text)
        return said.count <= longest && has(starts, said) && has("\\b(?:lights?|lamps?|heating|thermostat|blinds?|curtains?|garage|alarm off|disarm|lock|unlock)\\b", said)
    }

    /// A verb first, or a time and then a verb: "remind me to lock the garage" isn't for the home.
    private static let starts = "^\(verbs)|^(?:at|when|every|on|daily) .*\(verbs)"
    private static let verbs = "\\b(?:turn|switch|put|dim|brighten|set|make|open|close|shut|raise|lower|play|pause|stop|resume|skip|next|lock|unlock|arm|disarm|start|run)\\b"
    private static let nouns = "\\b(?:lights?|lamps?|heating|heat|thermostat|radiators?|temperature|degrees|blinds?|curtains?|shutters?|music|volume|speakers?|track|song|lock|unlock|garage|gate|alarm|disarm|scene)\\b"

    // MARK: Reading

    public static func read(_ text: String, in home: HomeThings) -> Reading {
        let said = plain(text)
        guard home.on, !said.isEmpty, said.count <= longest else { return .none }
        if let found = automation(said, home) { return found }
        if let found = secure(said, home) { return found }
        return everyday(said, home)
    }

    // MARK: Locks, garage doors and the alarm

    private static func secure(_ said: String, _ home: HomeThings) -> Reading? {
        func one(_ act: HomeSecureAct, _ target: String, _ kind: HomeThingKind) -> Reading? {
            switch resolve(target, [kind], home) {
            case .none: return nil
            case .say(let words): return .say(words)
            case .things(let things):
                guard things.count == 1, let thing = things.first else {
                    return .say("Say which one: \(HomeCommands.join(things.map(\.name))). Each needs its own tap.")
                }
                do { return .secure(try HomeSecureCommand.make(act, for: thing)) } catch { return .say(message(error)) }
            }
        }
        if let found = groups("^(lock|unlock) (.+)$", said) { return one(found[0] == "lock" ? .lock : .unlock, found[1], .lock) }
        if let found = groups("^(open|close|shut) (.+)$", said) {
            if let garage = one(found[0] == "open" ? .open : .close, found[1], .garage) { return garage }
            // "Open the front door" could mean unlock it, so it says which words do that.
            if found[0] == "open", case .things(let doors) = resolve(found[1], [.lock], home), let door = doors.first, doors.count == 1 {
                return .say("Say \u{201C}unlock \(door.name)\u{201D}. It needs your tap and Face ID.")
            }
            return nil
        }
        let house = "(?:(?:house|home|burglar) )?alarm"
        if has("^(?:disarm(?: \(house))?|(?:turn|switch) off \(house)|(?:turn|switch) \(house) off)$", said) { return one(.disarm, "alarm", .alarm) }
        if let found = groups("^(?:arm|set)(?: \(house))(?: (?:to|for))?(?: (away|home|night))?$", said)
            ?? groups("^(?:turn|switch) on \(house)(?: (?:to|for))?(?: (away|home|night))?$", said) {
            guard !found[0].isEmpty else { return hasAlarm(home) ? .say("Say \u{201C}set the alarm to away\u{201D} or \u{201C}set the alarm to home\u{201D}.") : nil }
            return one(found[0] == "away" ? .armAway : .armHome, "alarm", .alarm)
        }
        return nil
    }

    private static func hasAlarm(_ home: HomeThings) -> Bool { home.things.contains { $0.kind == .alarm } }

    // MARK: Straight away

    private static func everyday(_ said: String, _ home: HomeThings) -> Reading {
        // Relative volume, before "turn … up" can be taken for a name.
        if let found = groups("^turn (?:(up|down) (?:volume|music)|(?:volume|music) (up|down))(?: in (.+))?$", said) {
            let step = (found[0] + found[1]) == "up" ? 10 : -10
            return act(on: "music", room: found[2], [.music], home) { .volume(min(100, max(0, ($0.state.volume ?? 30) + step))) }
        }
        if let found = groups("^(?:set|turn|put) volume(?: (?:to|at))? (\\d{1,3})(?: ?%)?(?: in (.+))?$", said), let figure = Int(found[0]) {
            return act(on: "music", room: found[1], [.music], home) { _ in .volume(figure) }
        }
        if let found = groups("^(play|resume|pause|stop)(?: (music|songs?))?(?: in (.+))?$", said), !found[1].isEmpty || !found[2].isEmpty {
            let act: HomeAct = found[0] == "play" || found[0] == "resume" ? .play : .pause
            return Self.act(on: "music", room: found[2], [.music], home) { _ in act }
        }
        if let found = groups("^(?:next|skip)(?: this| to next)? (?:song|track|tune)(?: in (.+))?$", said) {
            return act(on: "music", room: found[0], [.music], home) { _ in .next }
        }
        if let found = groups("^(?:set|turn|make|put|open|close|dim|brighten) (.+?)(?: (?:to|at))? (\\d{1,3}) ?%(?: brightness| bright| open)?(?: in (.+))?$", said),
           let figure = Int(found[1]) {
            return act(on: found[0], room: found[2], [.light, .blind, .music], home) { thing in
                switch thing.kind {
                case .light: .brightness(figure)
                case .music: .volume(figure)
                default: .position(figure)
                }
            }
        }
        // "Make it 20 in the lounge", "set the heating to 20.5 degrees".
        if let found = groups("^(?:set|make|turn|put) (.+?)(?: (?:to|at))? (\\d{1,2}(?:\\.\\d)?)(?: ?(?:degrees?|c|celsius))?(?: in (.+))?$", said),
           let degrees = Double(found[1]), found[0] != "it" || !found[2].isEmpty {
            let target = found[0] == "it" ? "heating" : found[0]
            // Only a room this home has: "make it 6 in the morning" isn't one.
            guard found[2].isEmpty || room(found[2], home) != nil else { return .none }
            return act(on: target, room: found[2], [.heating], home) { _ in .temperature(degrees) }
        }
        let colours = HomeColour.allCases.map { $0.label.lowercased() }.sorted { $0.count > $1.count }.joined(separator: "|")
        if let found = groups("^(?:set|turn|make|put) (.+?)(?: to)? (\(colours))(?: in (.+))?$", said),
           let colour = HomeColour.allCases.first(where: { $0.label.lowercased() == found[1] }) {
            return act(on: found[0], room: found[2], [.light], home) { _ in .colour(colour) }
        }
        if let found = groups("^(?:dim|brighten) (.+?) to (\\d{1,3})$", said), let figure = Int(found[1]) {
            return act(on: found[0], room: "", [.light], home) { _ in .brightness(figure) }
        }
        if let found = groups("^(dim|brighten) (.+)$", said) {
            return act(on: found[1], room: "", [.light], home) { _ in .brightness(found[0] == "dim" ? 30 : 100) }
        }
        if let found = groups("^(open|close|shut|raise|lower|stop) (.+)$", said) {
            let act: HomeAct = ["open", "raise"].contains(found[0]) ? .open : found[0] == "stop" ? .stop : .close
            return Self.act(on: found[1], room: "", [.blind], home) { _ in act }
        }
        if let found = groups("^(?:turn|switch|put) (on|off) (.+)$", said) ?? groups("^(?:turn|switch|put) (.+) (on|off)$", said).map({ [$0[1], $0[0]] }) {
            let on = found[0] == "on"
            let done = act(on: found[1], room: "", [.light, .music], home) { $0.kind == .music ? (on ? .play : .pause) : (on ? .on : .off) }
            if done != .none { return done }
            if case .things = resolve(found[1], [.heating], home) {
                return .say("Heating is set by its temperature here. Say something like \u{201C}make it 18 in the \(home.rooms.first?.name.lowercased() ?? "lounge")\u{201D}.")
            }
            return on ? scene(found[1], home) : .none
        }
        if let found = groups("^(?:start|run|set|do) (.+?)(?: scene)?$", said) { return scene(found[0], home) }
        return .none
    }

    /// A scene goes only by its whole name.
    private static func scene(_ name: String, _ home: HomeThings) -> Reading {
        guard let thing = home.things.first(where: { $0.kind == .scene && key($0.name) == key(name) }) else { return .none }
        do { return .commands([try HomeCommand.make(.start, for: thing)]) } catch { return .say(message(error)) }
    }

    /// The same change to each thing the words name.
    private static func act(on target: String, room: String, _ kinds: [HomeThingKind], _ home: HomeThings, _ act: (HomeThing) -> HomeAct) -> Reading {
        switch resolve(room.isEmpty ? target : target + " in " + room, kinds, home) {
        case .none: return .none
        case .say(let words): return .say(words)
        case .things(let things):
            var commands: [HomeCommand] = []
            var refusal: String?
            for thing in things {
                do { commands.append(try HomeCommand.make(act(thing), for: thing)) } catch { refusal = message(error) }
            }
            // A lamp that has no colour is left out of "turn the lounge lights blue", but one asked for alone says so.
            return commands.isEmpty ? .say(refusal ?? "Your home doesn't let this phone do that.") : .commands(Array(commands.prefix(HomeCommands.most)))
        }
    }

    // MARK: Automations

    private static let dayNames = "monday|tuesday|wednesday|thursday|friday|saturday|sunday"

    /// A change with a time to wait for: "turn on the hall light at sunset every weekday".
    private static func automation(_ said: String, _ home: HomeThings) -> Reading? {
        var rest = said
        var days: [String] = []
        var evening = false, morning = false
        if let found = take("\\b(?:on |at |every )?(?:every )?(weekdays?|weekends?)\\b", from: &rest) {
            days = found[0].hasPrefix("weekday") ? Array(HomeTrigger.week.prefix(5)) : Array(HomeTrigger.week.suffix(2))
        } else if let found = take("\\b(?:on|every) ((?:\(dayNames))s?(?:(?: and| ) ?(?:\(dayNames))s?)*)\\b", from: &rest) {
            days = HomeTrigger.week.enumerated().filter { found[0].contains(HomeTrigger.names[$0.offset].lowercased()) }.map(\.element)
        } else if let found = take("\\b(?:every (?:single )?(day|night|evening|morning)|daily)\\b", from: &rest) {
            evening = ["night", "evening"].contains(found[0])
            morning = found[0] == "morning"
        }
        let trigger: HomeTrigger
        if let found = take("\\b(?:(\\d{1,3}) minutes? (before|after) )?(?:at )?(sunset|sunrise|dusk|dawn)\\b", from: &rest) {
            let minutes = Int(found[0]) ?? 0
            trigger = .sun(["sunset", "dusk"].contains(found[2]) ? "sunset" : "sunrise", offset: found[1] == "before" ? -minutes : minutes, days: days)
        } else if take("\\bwhen (?:i|we|someone|somebody|anyone|first person) (?:gets?|comes?|arrives?|is|are) (?:back )?home\\b", from: &rest) != nil {
            trigger = .home("first_in")
        } else if take("\\bwhen (?:(?:everyone|everybody|last person|we) (?:leaves?|goes out|go out|is out|are out|has left|have left)|no one is home|nobody is home)\\b", from: &rest) != nil {
            trigger = .home("last_out")
        } else if let found = take("\\bat (\\d{1,2})(?:[:.](\\d{2}))? ?(am|pm)?(?: in (morning|evening|afternoon))?\\b", from: &rest), var hour = Int(found[0]), hour <= 23 {
            let later = found[2] == "pm" || ["evening", "afternoon"].contains(found[3]) || (evening && found[2].isEmpty)
            if later, hour < 12 { hour += 12 }
            if hour == 12, found[2] == "am" || (morning && found[2].isEmpty) { hour = 0 }
            trigger = .time(hour: hour, minute: Int(found[1]) ?? 0, days: days)
        } else {
            return nil
        }
        // "At sunset, and turn on …" and "turn on … and".
        for loose in ["^(?:and|then) ", " (?:and|then)$"] { _ = take(loose, from: &rest) }
        rest = spaced(rest)
        if let locked = secure(rest, home) {
            if case .secure = locked { return .say("Locks, the garage and the alarm can't go in an automation. Each needs your tap and Face ID.") }
            return nil
        }
        switch everyday(rest, home) {
        case .commands(let steps):
            do { return .automation(try HomeAutomation.make(when: trigger, do: steps, in: home)) } catch { return .say(message(error)) }
        case .say(let words): return .say(words)
        // "Set the heating at 20" is a figure and not a time, so it is read again without one.
        case .none, .secure, .automation: return nil
        }
    }

    // MARK: Which things

    private enum Found {
        case none
        case say(String)
        case things([HomeThing])
    }

    private static func names(for kind: HomeThingKind) -> Set<String> {
        switch kind {
        case .light: ["light", "lamp"]
        case .music: ["music", "speaker"]
        case .heating: ["heating", "heat", "temperature", "thermostat", "radiator"]
        case .blind: ["blind", "curtain", "shutter"]
        case .scene: []
        case .lock: ["lock", "door"]
        case .garage: ["garage", "garage door", "gate"]
        case .alarm: ["alarm"]
        }
    }

    /// The things words name, among the kinds that would make sense: by a thing's whole name, by a room and what is
    /// in it, or by what it is when there is only one.
    private static func resolve(_ words: String, _ kinds: [HomeThingKind], _ home: HomeThings) -> Found {
        let candidates = home.things.filter { kinds.contains($0.kind) }
        guard !candidates.isEmpty else { return .none }
        var wanted = key(words)
        let named = candidates.filter { key($0.name) == wanted }
        if named.count == 1 { return .things(named) }
        if named.count > 1 { return .say("There is more than one called \(named[0].name). Say which room.") }

        var place: HomeRoom?
        if kinds.contains(where: { names(for: $0).contains(wanted) }) {
            // "The garage" is its door, and not the room of that name.
        } else if let found = groups("^(.+) in (.+)$", wanted), let room = room(found[1], home) {
            place = room
            wanted = found[0]
            let inRoom = candidates.filter { $0.room == room.id && key($0.name) == wanted }
            if inRoom.count == 1 { return .things(inRoom) }
        } else {
            for room in home.rooms.sorted(by: { $0.name.count > $1.name.count }) {
                let start = key(room.name)
                if wanted == start {
                    // "Turn off the kitchen": its lights.
                    place = room
                    wanted = kinds.first.map { names(for: $0).sorted().first ?? "" } ?? ""
                    break
                }
                if wanted.hasPrefix(start + " ") {
                    place = room
                    wanted = String(wanted.dropFirst(start.count + 1))
                    break
                }
            }
        }
        let all = has("^(?:all|every) ", wanted)
        if all { wanted = wanted.replacingOccurrences(of: "^(?:all|every) ", with: "", options: .regularExpression) }
        let kept = candidates.filter { names(for: $0.kind).contains(wanted) }
        guard kinds.contains(where: { names(for: $0).contains(wanted) }) else { return .none }
        if let place {
            let here = kept.filter { $0.room == place.id }
            return here.isEmpty ? .say("There's nothing like that in the \(place.name.lowercased()) that this phone may control.") : .things(here)
        }
        if kept.count == 1 || (all && !kept.isEmpty) { return .things(kept) }
        guard !kept.isEmpty else { return .none }
        return .say("Which one? Say the room, or its name: \(HomeCommands.join(kept.prefix(6).map(\.name))).")
    }

    private static func room(_ words: String, _ home: HomeThings) -> HomeRoom? { home.rooms.first { key($0.name) == key(words) } }

    // MARK: Words

    /// Lower case, one space between words, without "please", "the" and the like.
    static func plain(_ text: String) -> String {
        var said = MealText.folded(text).replacingOccurrences(of: "\u{00B0}", with: " degrees ")
        said = said.replacingOccurrences(of: "\u{2019}", with: "'").replacingOccurrences(of: "per ?cent", with: "%", options: .regularExpression)
        // A full stop stays only inside a figure or a time.
        said = said.replacingOccurrences(of: "\\.(?!\\d)", with: " ", options: .regularExpression)
        said = said.replacingOccurrences(of: "[^a-z0-9%.:' ]", with: " ", options: .regularExpression)
        said = spaced(said)
        said = said.replacingOccurrences(of: "^(?:please |can you |could you |would you |will you |i'd like you to )+", with: "", options: .regularExpression)
        said = said.replacingOccurrences(of: "(?: please| for me| now| thanks| thank you)+$", with: "", options: .regularExpression)
        said = said.replacingOccurrences(of: "\\b(?:the|my|our)\\b", with: " ", options: .regularExpression)
        return spaced(said)
    }

    private static func spaced(_ text: String) -> String { text.split(separator: " ").joined(separator: " ") }

    /// A name for comparing: plain, and each word in the singular.
    private static func key(_ text: String) -> String {
        plain(text).split(separator: " ").map { MealText.singular(String($0)) }.joined(separator: " ")
    }

    private static func message(_ error: Error) -> String { (error as? HomeRefusal)?.message ?? "Your home doesn't let this phone do that." }

    private static func has(_ pattern: String, _ text: String) -> Bool { text.range(of: pattern, options: .regularExpression) != nil }

    /// What each group of the first match holds, with "" for one that took no part.
    private static func groups(_ pattern: String, _ text: String) -> [String]? { match(pattern, text)?.groups }

    private static func match(_ pattern: String, _ text: String) -> (range: Range<String.Index>, groups: [String])? {
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let found = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let range = Range(found.range, in: text) else { return nil }
        let groups = (1..<max(1, found.numberOfRanges)).map { index in Range(found.range(at: index), in: text).map { String(text[$0]) } ?? "" }
        return (range, groups)
    }

    /// Takes the first match out of the words, and says what its groups held.
    private static func take(_ pattern: String, from text: inout String) -> [String]? {
        guard let found = match(pattern, text) else { return nil }
        text = spaced(text.replacingCharacters(in: found.range, with: " "))
        return found.groups
    }
}
