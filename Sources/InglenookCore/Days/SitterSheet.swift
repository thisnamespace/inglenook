import Foundation

// One sheet for whoever is looking after the children: made from the profiles the family keeps already, and a few
// lines more. It is shown on the phone behind a screen that has nothing else in it, printed or shared, each on the
// person's own tap. No brain sees it and nothing of it goes outside the lock.

/// The few lines a profile has no place for.
public struct SitterNotes: Codable, Sendable, Hashable {
    public static let longest = 200
    /// "19:30, bath and two stories, night light on".
    public var bedtime: String
    /// "Tea at 17:00, milk at 18:30".
    public var meals: String

    public init(bedtime: String = "", meals: String = "") {
        self.bedtime = String(bedtime.prefix(Self.longest))
        self.meals = String(meals.prefix(Self.longest))
    }

    enum CodingKeys: String, CodingKey { case bedtime, meals }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(bedtime: (try? c.decodeIfPresent(String.self, forKey: .bedtime)) ?? "", meals: (try? c.decodeIfPresent(String.self, forKey: .meals)) ?? "")
    }

    var isEmpty: Bool { ProfileText.oneLine(bedtime).isEmpty && ProfileText.oneLine(meals).isEmpty }
}

public struct SitterCall: Codable, Sendable, Hashable, Identifiable {
    public static let longestNumber = 30
    public var id: UUID
    public var name: String
    public var number: String

    /// Nil without both a name and a number.
    public init?(id: UUID = UUID(), name: String, number: String) {
        let name = ProfileText.oneLine(name), number = ProfileText.oneLine(number)
        guard !name.isEmpty, number.contains(where: \.isNumber) else { return nil }
        self.id = id
        self.name = String(name.prefix(FamilyProfile.maxNameLength))
        self.number = String(number.prefix(Self.longestNumber))
    }
}

public struct SitterSheet: Codable, Sendable, Hashable {
    public static let mostCalls = 6

    /// By the child's profile, never their name.
    public private(set) var children: [String: SitterNotes]
    public private(set) var calls: [SitterCall]
    /// Anything else: the back door, the dog.
    public private(set) var note: String

    public init(children: [String: SitterNotes] = [:], calls: [SitterCall] = [], note: String = "") {
        self.children = children
        self.calls = Array(calls.prefix(Self.mostCalls))
        self.note = String(note.prefix(SitterNotes.longest))
    }

    public static let empty = SitterSheet()

    enum CodingKeys: String, CodingKey { case children, calls, note }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        children = ((try? c.decodeIfPresent([String: Lenient<SitterNotes>].self, forKey: .children)) ?? [:]).compactMapValues(\.value)
        calls = ((try? c.decodeIfPresent([Lenient<SitterCall>].self, forKey: .calls)) ?? []).compactMap(\.value)
        note = (try? c.decodeIfPresent(String.self, forKey: .note)) ?? ""
    }

    public func notes(for child: FamilyProfile.ID) -> SitterNotes { children[child.uuidString] ?? SitterNotes() }

    public mutating func set(_ notes: SitterNotes, for child: FamilyProfile.ID) {
        children[child.uuidString] = notes.isEmpty ? nil : SitterNotes(bedtime: notes.bedtime, meals: notes.meals)
    }

    /// False when there is no room for another.
    @discardableResult
    public mutating func add(_ call: SitterCall) -> Bool {
        guard calls.count < Self.mostCalls else { return false }
        calls.append(call)
        return true
    }

    public mutating func removeCall(_ id: SitterCall.ID) { calls.removeAll { $0.id == id } }
    public mutating func setNote(_ text: String) { note = String(text.prefix(SitterNotes.longest)) }
    /// Someone whose profile was deleted.
    public mutating func forget(person: FamilyProfile.ID) { children[person.uuidString] = nil }
}

/// What the sitter sees: made each time from the profiles as they are now, so an allergy added today is on it tonight.
public struct SitterPage: Sendable, Equatable {
    public struct Line: Sendable, Equatable, Identifiable {
        public var label: String
        public var text: String
        /// An allergy: said first and marked.
        public var isWarning = false
        public var id: String { label + text }
    }

    public struct Part: Sendable, Equatable, Identifiable {
        public var title: String
        public var lines: [Line]
        public var id: String { title }
    }

    public var parts: [Part]

    public static let emergency = "In an emergency, call 999."

    /// - Parameter profiles: only children go on it, and of each only what a sitter needs: never the notes, the birth
    ///   month or what is learned of anyone else.
    public init(sheet: SitterSheet, profiles: [FamilyProfile], now: Date, calendar: Calendar) {
        func tags(_ list: [ProfileTag]) -> String { list.map { ProfileText.oneLine($0.text) }.filter { !$0.isEmpty }.joined(separator: ", ") }
        var parts = profiles.filter { $0.stage == .child }.map { child -> Part in
            let notes = sheet.notes(for: child.id)
            var lines: [Line] = []
            // Never silence: a sheet with nothing about allergies could be taken for an all-clear.
            let allergies = tags(child.allergies)
            if !allergies.isEmpty {
                lines.append(Line(label: "Allergic to", text: allergies, isWarning: true))
            } else if child.noKnownAllergies {
                lines.append(Line(label: "Allergies", text: "None known"))
            } else {
                lines.append(Line(label: "Allergies", text: "None written down. Ask us before giving anything new.", isWarning: true))
            }
            for (label, text) in [("Meals and snacks", ProfileText.oneLine(notes.meals)), ("Food", tags(child.food)), ("Bedtime", ProfileText.oneLine(notes.bedtime).isEmpty ? Self.bedtime(of: child) ?? "" : ProfileText.oneLine(notes.bedtime)),
                                  ("Likes", tags(child.likes)), ("Doesn't like", tags(child.dislikes)), ("Good to know", tags(child.access))] where !text.isEmpty {
                lines.append(Line(label: label, text: text))
            }
            let age = child.age(on: now, calendar: calendar).map { ", \($0)" } ?? ""
            return Part(title: child.name + age, lines: lines)
        }
        let note = ProfileText.oneLine(sheet.note)
        if !note.isEmpty { parts.append(Part(title: "Anything else", lines: [Line(label: "", text: note)])) }
        parts.insert(Part(title: "Who to call", lines: sheet.calls.map { Line(label: $0.name, text: $0.number) } + [Line(label: "", text: Self.emergency)]), at: 0)
        self.parts = parts
    }

    /// The one on their own page, so it needn't be typed again here. What is typed for the sitter says it instead.
    public static func bedtime(of child: FamilyProfile) -> String? {
        child.bedtime.map { String(format: "%d:%02d", $0 / 60, $0 % 60) }
    }

    /// For printing, or for the app you pick to share it.
    public var text: String {
        parts.map { part in
            ([part.title] + part.lines.map { $0.label.isEmpty ? $0.text : "\($0.label): \($0.text)" }).joined(separator: "\n")
        }.joined(separator: "\n\n")
    }
}

extension Vault {
    /// The babysitter coming today, for the sheet to be one tap from Home.
    public func sitterToday(now: Date, calendar: Calendar) -> Visitor? {
        let today = MealDay.stamp(now, calendar: calendar)
        return visitors.visits.lazy.filter { $0.covers(today) }.compactMap { self.visitors.visitor($0.visitorID) }.first { $0.kind == .babysitter }
    }
}
