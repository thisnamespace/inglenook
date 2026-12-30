import Foundation

/// "Ella's in age 4 to 5 now", "Ella's shoes are a 9", "Ella's pyjamas are too small", "What size is Ella?": read by
/// plain code, only about a child in People and only when every word is understood.
public enum ClothesWords: Hashable, Sendable {
    case size(FamilyProfile.ID, what: String, size: String)
    case tooSmall(FamilyProfile.ID, what: String)
    case needsMore(FamilyProfile.ID, what: String)
    case stillFits(FamilyProfile.ID, what: ClothesKind)
    case whatSize(FamilyProfile.ID, shoes: Bool)
    case whatIsNeeded(FamilyProfile.ID)

    private static let small: Set<String> = ["too small", "too small now", "getting too small", "too tight", "too short"]
    private static let owners: Set<String> = ["his", "her", "their", "the", "some", "a", "new", "more"]

    /// - Parameter children: from `ClothesBook.children(in:)`, so none on a child's own device.
    public static func read(_ text: String, children: [FamilyProfile]) -> ClothesWords? {
        guard text.count <= HouseWords.maxLength, !children.isEmpty else { return nil }
        let line = HouseWords.plain(text)
        let names = children.flatMap { child in ([child.name] + child.alsoCalled).map { (name: MealText.folded($0), id: child.id) } }
            .filter { !$0.name.isEmpty }.sorted { $0.name.count > $1.name.count }
        for (name, id) in names {
            if let asked = question(line, name: name, id: id) { return asked }
            guard !text.contains("?") else { continue }
            for lead in ["\(name)'s ", "\(name)' "] where line.hasPrefix(lead) {
                let rest = withoutNow(String(line.dropFirst(lead.count)))
                return their(rest, id: id) ?? wearing(rest, id: id)
            }
            if line.hasPrefix(name + " ") { return does(withoutNow(String(line.dropFirst(name.count + 1))), id: id) }
        }
        return nil
    }

    private static func question(_ line: String, name: String, id: FamilyProfile.ID) -> ClothesWords? {
        if ["what size shoes is \(name)", "what size shoe is \(name)", "what size shoes does \(name) take", "what size are \(name)'s shoes", "what is \(name)'s shoe size",
            "what size shoes does \(name) wear"].contains(line) { return .whatSize(id, shoes: true) }
        if ["what size is \(name)", "what size is \(name) in", "what size clothes is \(name) in", "what size does \(name) wear", "what size clothes does \(name) wear"].contains(line) {
            return .whatSize(id, shoes: false)
        }
        return ["what clothes does \(name) need", "what does \(name) need", "what does \(name) need to wear"].contains(line) ? .whatIsNeeded(id) : nil
    }

    /// "Ella's …": something of hers and how it is.
    private static func their(_ rest: String, id: FamilyProfile.ID) -> ClothesWords? {
        for end in [" still fits", " still fit"] where rest.hasSuffix(end) {
            return ClothesKind.of(String(rest.dropLast(end.count))).map { .stillFits(id, what: $0) }
        }
        for verb in [" are ", " is "] {
            guard let split = rest.range(of: verb) else { continue }
            let what = String(rest[..<split.lowerBound]), said = String(rest[split.upperBound...])
            if small.contains(said) { return ClothesKind.isWorn(what) ? .tooSmall(id, what: what) : nil }
            if what == "shoe size" { return sized(said, what: WornSize.shoes, id: id) }
            if what == "size" { return sized(said, what: WornSize.clothes, id: id) }
            guard let kind = ClothesKind.of(what) else { return nil }
            // Trainers and wellies go by the shoes, and a jacket by the coat. Anything else is kept by its own name.
            return sized(said, what: kind == .shoes ? WornSize.shoes : kind == .coat ? WornSize.coat : HouseBook.capitalised(what), id: id)
        }
        return nil
    }

    /// "Ella …": is in a size, has grown out of something, or needs more.
    private static func does(_ rest: String, id: FamilyProfile.ID) -> ClothesWords? {
        if rest.hasPrefix("is ") { return wearing(String(rest.dropFirst(3)), id: id) }
        if rest.hasPrefix("wears ") { return sized(String(rest.dropFirst(6)), what: WornSize.clothes, id: id) }
        for lead in ["has grown out of ", "has outgrown ", "is growing out of ", "needs bigger "] where rest.hasPrefix(lead) {
            return thing(String(rest.dropFirst(lead.count))).map { .tooSmall(id, what: $0) }
        }
        for lead in ["needs new ", "needs more ", "needs some new ", "needs some more ", "needs a new "] where rest.hasPrefix(lead) {
            return thing(String(rest.dropFirst(lead.count))).map { .needsMore(id, what: $0) }
        }
        return nil
    }

    private static func wearing(_ rest: String, id: FamilyProfile.ID) -> ClothesWords? {
        // "Ella's grown out of" is "has", and "Ella's growing out of" is "is".
        for lead in ["growing out of ", "grown out of ", "outgrown "] where rest.hasPrefix(lead) {
            return thing(String(rest.dropFirst(lead.count))).map { .tooSmall(id, what: $0) }
        }
        for lead in ["in ", "now in ", "wearing ", "into "] where rest.hasPrefix(lead) {
            return sized(String(rest.dropFirst(lead.count)), what: WornSize.clothes, id: id)
        }
        return nil
    }

    private static func thing(_ text: String) -> String? {
        let words = text.split(separator: " ").map(String.init).drop { owners.contains($0) }.joined(separator: " ")
        return ClothesKind.isWorn(words) ? words : nil
    }

    /// A size said, and nothing else. "Ella's in year 4" is about school.
    private static func sized(_ said: String, what: String, id: FamilyProfile.ID) -> ClothesWords? {
        let shoes = ClothesKind.of(what) == .shoes
        guard !said.hasPrefix("year "), let read = ClothesSize.read(said, shoes: shoes) else { return nil }
        if case .age = read, !said.contains("age") { return nil }
        return .size(id, what: what, size: read.words)
    }

    private static func withoutNow(_ line: String) -> String {
        for end in [" now", " today", " already"] where line.hasSuffix(end) { return String(line.dropLast(end.count)) }
        return line
    }
}

/// What is said about clothes. A size is only a size.
public enum ClothesSays {
    /// "size 9" for shoes, and "age 4 to 5" as it is.
    public static func size(_ size: String, shoes: Bool) -> String { shoes ? "size \(size)" : size }

    /// The next size up from one typed, or nil when it can't be told.
    public static func next(after size: String, what: String) -> String? {
        ClothesSize(size, shoes: ClothesKind.of(what) == .shoes).next?.words
    }

    /// "Age 4 to 5, shoes 9", or nil with none noted.
    public static func summary(_ clothes: ChildClothes) -> String? {
        let parts = [clothes.size(WornSize.clothes)?.size, clothes.size(WornSize.shoes).map { "shoes \($0.size)" }].compactMap { $0 }
        return parts.isEmpty ? nil : HouseBook.capitalised(parts.joined(separator: ", "))
    }

    public static func noted(_ worn: WornSize, calendar: Calendar) -> String? {
        MealDay.date(worn.noted, calendar: calendar).map { "Noted \(DueRules.dayText($0, calendar))" }
    }

    /// "Robin is in age 5 to 6 now. Put away in that size: box in the loft."
    public static func waiting(_ thing: StoredClothes, for name: String) -> String {
        let now = thing.isShoes ? "\(name) is in size \(thing.size) shoes now." : "\(name) is in \(thing.size) now."
        return "\(now) \(putAway([thing]))"
    }

    static func putAway(_ things: [StoredClothes]) -> String {
        "Put away in that size: \(LaundryPlan.inSentence(things.map(\.words).joined(separator: "; ")))."
    }

    public static func grownOutOf(_ old: GrownOutOf, name: String) -> String {
        "\(name) has moved on from \(old.isShoes ? "size \(old.size) shoes" : "\(old.size) clothes")."
    }

    public static func shoes(_ names: [String]) -> String { "Shoes worth a look: \(Recipients.list(names))." }

    // MARK: In the conversation

    public static func answer(size worn: WornSize, name: String, waiting: [StoredClothes]) -> String {
        "Noted: \(name), \(LaundryPlan.inSentence(worn.line))." + (waiting.isEmpty ? "" : " " + putAway(waiting))
    }

    public static func answer(needed thing: NeededThing, name: String) -> String {
        "\(thing.line): on what \(name) needs, in The house." + (thing.size.isEmpty ? " Tell me the size and I'll remember it." : "")
    }

    /// Nil when nothing is noted, so the question goes on as it always did.
    public static func answer(sizeOf clothes: ChildClothes, name: String, shoes: Bool) -> String? {
        if shoes { return clothes.size(WornSize.shoes).map { "\(name) takes a size \($0.size) shoe." } }
        guard !clothes.sizes.isEmpty else { return nil }
        return "\(name): \(clothes.sizes.map { LaundryPlan.inSentence($0.line) }.joined(separator: "; "))."
    }

    public static func answer(needs clothes: ChildClothes, name: String) -> String? {
        if !clothes.needed.isEmpty { return "\(name) needs \(clothes.needed.map { LaundryPlan.inSentence($0.line) }.joined(separator: "; "))." }
        return clothes.isEmpty ? nil : "Nothing is on what \(name) needs to wear."
    }
}

extension ClothesBook {
    /// What Settings, Privacy, What Inglenook knows says is kept.
    /// A child's own device says only that there is something.
    public func listings(profiles: ProfileBook) -> [String] {
        if profiles.ownerProfile?.stage == .child { return self == .empty ? [] : ["Clothes: kept for the grown-ups, and out of sight on a child's own device"] }
        var lines: [String] = []
        for clothes in children {
            let name = profiles.profile(clothes.id)?.name ?? "A child"
            if !clothes.sizes.isEmpty { lines.append("\(name)'s sizes: \(clothes.sizes.map(\.line).joined(separator: "; "))") }
            if !clothes.needed.isEmpty { lines.append("\(name) needs: \(clothes.needed.map(\.line).joined(separator: "; "))") }
            let looked = ClothesKind.allCases.compactMap { kind in clothes.fit(kind).map { "\(kind.label), \($0.label.lowercased())" } }
            if !looked.isEmpty { lines.append("What still fits \(name): \(looked.joined(separator: "; "))") }
            if let weeks = clothes.shoeWeeks { lines.append("\(name)'s shoes, a look every \(weeks) weeks") }
        }
        for thing in stored {
            lines.append("Put away: \(size(thing)), \(LaundryPlan.inSentence(thing.words))" + (thing.forWhom.flatMap(profiles.profile).map { ", for \($0.name)" } ?? ""))
        }
        for old in outgrown { lines.append("Grown out of: \(old.isShoes ? "size \(old.size) shoes" : "\(old.size) clothes")") }
        if saysSeasons { lines.append("A look through before a new term, cold weather and summer") }
        return lines
    }

    private func size(_ thing: StoredClothes) -> String { ClothesSays.size(thing.size, shoes: thing.isShoes) }
}
