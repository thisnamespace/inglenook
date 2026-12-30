import Foundation

// Asking the home to run one of its abilities (30 Dec 2026). What goes is the ability's id, the version that was agreed to
// and what it needs, each as text. Who is asking never goes: an age and a number of minutes stand in for them. A change
// carries a word of its own, so it is done once however many times it is asked for (`HomeOnce`), and taking one back names
// that word.

/// What an ability is told, by the id of each need.
public typealias HomeValues = [String: String]

public struct HomeDo: Sendable, Equatable {
    static let longestWords = 200

    public let ability: HomeAbility
    public let values: HomeValues
    /// Where to carry on from, for a longer list.
    public let from: Int?

    struct Body: Codable, Sendable, Equatable {
        var id: String
        var v: Int
        var with: HomeValues?
        var from: Int?
        var once: String?
        /// The word of the change to take back.
        var undo: String?
    }

    /// Checked against what the ability says it needs. It refuses in words, and nothing that isn't asked for goes.
    public static func make(_ ability: HomeAbility, _ given: HomeValues, from: Int? = nil) throws -> HomeDo {
        guard !HomeAbilityRules.isRefused(ability) else { throw HomeRefusal(HomeAbilityWords.never) }
        var values: HomeValues = [:]
        for need in ability.needs {
            let text = HomeLinkText.line(given[need.id] ?? "", most: longestWords)
            guard !text.isEmpty else {
                guard !need.must else { throw HomeRefusal("Say or type this first: \(need.name.lowercased()).") }
                continue
            }
            switch need.kind {
            case .words:
                // Whatever the home calls it, words that order a lock, a gate or the alarm aren't passed on.
                // The words for a photo are only kept beside it.
                guard HomePhotoAbility(rawValue: ability.id) != nil || !HomeAbilityRules.isSecureOrder(text) else { throw HomeRefusal(HomeAbilityWords.never) }
                values[need.id] = text
            case .thing:
                guard text.utf8.count <= HomeAbility.longestID else { throw HomeRefusal("Your home has changed, so nothing was done. Look again.") }
                values[need.id] = text
            case .day:
                guard HomeAnswer.isDay(text) else { throw HomeRefusal("Choose a day for \(need.name.lowercased()).") }
                values[need.id] = text
            case .number, .minutes, .age:
                guard let number = Int(text), (need.least...need.most).contains(number) else {
                    throw HomeRefusal("Choose from \(need.least) to \(need.most) for \(need.name.lowercased()).")
                }
                values[need.id] = String(number)
            case .choice:
                guard need.choices.contains(where: { $0.id == text }) else { throw HomeRefusal("Choose one for \(need.name.lowercased()).") }
                values[need.id] = text
            }
        }
        return HomeDo(ability: ability, values: values, from: from)
    }

    private init(ability: HomeAbility, values: HomeValues, from: Int?) {
        self.ability = ability
        self.values = values
        self.from = from
    }

    private func body(once: String?) -> Body {
        Body(id: ability.id, v: ability.version, with: values.isEmpty ? nil : values, from: from, once: once)
    }

    /// A read. A change can't be sent without its word.
    public func plain() throws -> Data {
        guard !ability.changes else { throw HomeRefusal(HomeAbilityWords.needsTap) }
        return try HomeLink.json().encode(body(once: nil))
    }

    public func plain(once: String) throws -> Data { try HomeLink.json().encode(body(once: ability.changes ? once : nil)) }

    /// Taking back the change with that word.
    public static func undo(_ ability: HomeAbility, change: String, once: String) throws -> Data {
        guard ability.undoes else { throw HomeRefusal("That can't be taken back from here.") }
        return try HomeLink.json().encode(Body(id: ability.id, v: ability.version, once: once, undo: change))
    }

    /// The same for the same change, to know it by if it is tapped again.
    public var key: String { HomeLinkSeal.hash((try? HomeLink.json().encode(body(once: nil))) ?? Data()) }

    /// What a card says will happen, with everything that goes: "Ask for a film. Film: Harbour Lights."
    public var sentence: String {
        let parts = ability.needs.compactMap { need -> String? in
            guard let value = values[need.id], need.kind != .thing else { return nil }
            return "\(need.name): \(need.choices.first { $0.id == value }?.name ?? value)."
        }
        return ([ability.name + "."] + parts).joined(separator: " ")
    }
}

public enum HomeAbilityWords {
    public static let never = "Locks, garage doors, gates and alarms aren't worked this way. Use Rooms, with your tap and Face ID."
    public static let needsTap = "That changes something at home, so it needs your tap."
    public static let off = "That's off on this phone. Switch it on in Settings, Home Assistant, From your home."
    public static let changed = "What your home can do has changed, so this was switched off. Read what it does now in Settings, Home Assistant, From your home."
    public static let newer = "Part of the answer needs a newer Inglenook."
    public static let forAdults = "On a child's phone your home can only help choose something to watch."

    /// Why the home didn't do it.
    public static func why(_ result: HomeResult) -> String {
        switch result.why {
        case "changed": changed
        case "no_such_thing": "That isn't at home any more. Look again."
        case "not_reached": "Your home couldn't reach what does that. Try again later."
        case "needs": "Your home needs to be told more before it can do that."
        case "too_late": "It's too late to take that back."
        default: result.words
        }
    }
}

// MARK: Whether it may go

/// The check every ability passes before anything is asked, whoever or whatever chose it: the counterpart of
/// `ActionValidator`, with the same answers (rule 4). A model may only ever choose which ability is meant.
public enum HomeAbilityGate {
    /// What a change is listed as where actions are.
    public static let tool = "home.ability"

    /// Whose phone it is.
    public enum Phone: Sendable, Equatable { case adult, child }

    /// - Parameters:
    ///   - handedOver: Siri or a Shortcut passed the words, which could be anyone's, so a change waits.
    ///   - guessed: the words didn't plainly ask for this one, and Apple's model on this device chose it. A change waits.
    public static func decide(_ ability: HomeAbility, book: HomeAbilityBook, policy: AccessPolicy, phone: Phone, handedOver: Bool = false,
                              guessed: Bool = false) -> ActionDecision {
        guard !HomeAbilityRules.isRefused(ability) else { return .denied(HomeAbilityWords.never) }
        guard policy.allows(.read, on: .homeAbilities) else { return .denied(HomeAbilityWords.off) }
        guard phone == .adult || HomeAbilityRules.isForAChild(ability) else { return .denied(HomeAbilityWords.forAdults) }
        switch book.standing(of: ability) {
        case .off: return .denied(HomeAbilityWords.off)
        case .changed: return .denied(HomeAbilityWords.changed)
        case .on: break
        }
        guard ability.changes else { return .run }
        guard policy.allows(.write, on: .homeAbilities) else { return .denied("Changes are off for this. Switch on Let it change things in Settings, Home Assistant, From your home.") }
        let mayGo = book.goesByItself(ability) && !HomeAbilityRules.alwaysWaits(ability) && !handedOver && !guessed
        return mayGo ? .runAndTell : .needsConfirmation
    }
}

// MARK: What of an answer this phone may show

/// Who is looking, for leaving out what isn't theirs to see.
public struct HomeLooker: Sendable, Equatable {
    /// The home's profiles that are this person, or a child in the family.
    public var theirs: Set<String>
    /// On a child's phone, their age. Nothing over it is shown, and nothing with no age.
    public var childAge: Int?

    public init(theirs: Set<String> = [], childAge: Int? = nil) {
        self.theirs = theirs
        self.childAge = childAge
    }

    func maySee(_ item: HomeItem) -> Bool {
        if let whose = item.whose, !theirs.contains(whose) { return false }
        guard let childAge else { return true }
        return item.age.map { $0 <= childAge } ?? false
    }
}

extension HomeAnswer {
    /// The answer without anybody else's: what another adult watched, what nobody has said whose it is and, on a child's
    /// phone, anything over their age. Gives how many things were left out.
    public func seen(by looker: HomeLooker) -> (answer: HomeAnswer, leftOut: Int) {
        let before = shapes.flatMap(\.items).count
        var copy = self
        copy.shapes = shapes.compactMap { shape -> HomeShape? in
            // Words by themselves can't be told whose they are or for what age, so a child's phone goes without.
            if looker.childAge != nil, shape.items.isEmpty { return nil }
            return shape.keeping(looker.maySee)
        }
        return (copy, before - copy.shapes.flatMap(\.items).count)
    }

    /// Said for what was left out.
    public static func leftOutWords(_ count: Int, child: Bool) -> String? {
        guard count > 0 else { return nil }
        let some = count == 1 ? "One thing isn't shown" : "\(count) things aren't shown"
        return some + (child ? ": too old for you, or your home didn't say." : ": another adult's, or nobody has said whose.")
    }

    // MARK: Said aloud

    /// The answer in a sentence or two, for saying and for the conversation. The first few things of a long list.
    public func words(calendar: Calendar = .current) -> String {
        var said: [String] = []
        for shape in shapes {
            switch shape {
            case .line(let text): said.append(HomeAnswer.stopped(text))
            case .list(let title, let items):
                guard !items.isEmpty else {
                    said.append(title.map { "\($0): nothing." } ?? "Nothing just now.")
                    continue
                }
                let names = items.prefix(3).map { HomeAnswer.name($0, calendar: calendar) }
                let more = items.count - names.count
                let list = names.joined(separator: ", ") + (more > 0 ? " and \(more) more" : "")
                said.append((title.map { $0 + ": " } ?? "") + list + ".")
            case .thing(let item): said.append(HomeAnswer.stopped([HomeAnswer.name(item, calendar: calendar), item.note].compactMap { $0 }.joined(separator: ", ")))
            case .question(let question): said.append(HomePhotoWords.ask(question))
            case .figure(let figure): said.append(HomeAnswer.stopped("\(figure.name): \(figure.words)"))
            case .progress(let progress): said.append("\(progress.name): \(progress.done)% done.")
            case .week(let title, let days):
                let busy = days.filter { !$0.items.isEmpty }
                let lines = busy.prefix(4).map { day in
                    HomeLinkFridge.dayText(day.day, calendar: calendar) + ", " + day.items.prefix(2).map(\.title).joined(separator: " and ")
                }
                said.append((title.map { $0 + ": " } ?? "") + (lines.isEmpty ? "nothing this week" : lines.joined(separator: "; ")) + ".")
            }
        }
        return said.isEmpty ? "Your home had nothing to show." : said.joined(separator: " ")
    }

    private static func name(_ item: HomeItem, calendar: Calendar) -> String {
        if !item.title.isEmpty { return item.title }
        return item.day.map { HomeLinkFridge.dayText($0, calendar: calendar) } ?? "a picture"
    }

    private static func stopped(_ text: String) -> String { text.last.map { ".!?".contains($0) } == true ? text : text + "." }
}
