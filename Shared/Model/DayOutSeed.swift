#if DEBUG
import Foundation
import InglenookCore

/// "-InglenookSeedDayOut" beside "-InglenookSeedBoard": Days out, Weather and web search on, an invented home and Juno,
/// who naps, and a few things in to make something with. "-InglenookSeedDayOut evening" also has a day chosen for tomorrow with half the bag packed, which Home shows
/// whatever the time, and "-InglenookSeedDayOut draft" one left half-way with two places to choose from. All invented, and only in the throwaway vault a UI test runs with (rule 7). Apple Maps, Apple Weather
/// and the web are never asked: `OutingSearch`, `TravelTimes`, `forecast` and `searchForPrices` answer with made-up places.
enum DayOutSeed {
    private static let arguments = ProcessInfo.processInfo.arguments
    static let isOn = BoardSeed.isOn && arguments.contains("-InglenookSeedDayOut")
    static let isTheEveningBefore = follows("evening")
    private static let isLeftHalfWay = follows("draft")

    private static func follows(_ word: String) -> Bool {
        guard isOn, let flag = arguments.firstIndex(of: "-InglenookSeedDayOut"), flag + 1 < arguments.count else { return false }
        return arguments[flag + 1] == word
    }

    static func vault(_ fresh: Vault, now: Date) -> Vault {
        var vault = fresh
        let calendar = Calendar.current
        var juno = FamilyProfile(name: "Juno", stage: .child, birthMonth: 1, birthYear: calendar.component(.year, from: now) - 2,
                                 allergies: [ProfileTag(text: "milk")], likes: [ProfileTag(text: "animals")])
        juno.nap = NapTime()
        juno.bedtime = 19 * 60
        vault.profiles.people.append(juno)
        vault.policy.set(Grant(access: .read), for: .daysOut)
        vault.policy.set(Grant(access: .read), for: .weather)
        vault.policy.set(Grant(access: .readWrite), for: .calendar)
        if let point = GeoPoint(latitude: 52.0, longitude: -1.0) { vault.travel.home = SavedPlace(name: "Sampleton", point: point) }
        vault.brain = BrainSettings(kind: .claude)
        vault.setBrainKey("seed", for: .claude)
        vault.agreeToWebSearch(.claude, perQuestion: 3, perDay: 20, at: now)
        vault.outings.wishes.keepUnderPence = 4_000
        vault.outings.take("Binoculars", to: .woodland)
        for material in [CraftMaterial.paper, .crayons, .tape, .scissors, .boxes, .tubes, .leaves, .flour, .salt] { vault.outings.crafts.say(material, isIn: true) }
        vault.outings.crafts.keep(Craft(id: "brain-paperowl", name: "Paper owl", ages: 4...10, minutes: 20, mess: .clean, needs: [.paper, .glue],
                                        steps: ["Roll a sheet of paper into a tube and glue it.", "Press the top down to make two ears."], by: "Claude"))
        if let before = calendar.date(byAdding: .day, value: -1, to: now) {
            vault.outings.crafts.note(CraftMade(craft: "paperchain", name: "Paper chains", day: MealDay.stamp(before, calendar: calendar)))
        }
        if isTheEveningBefore, let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) {
            var outing = Outing(place: OutingPlace(name: "Thornby Castle", kind: .castle), day: MealDay.stamp(tomorrow, calendar: calendar),
                                who: vault.profiles.people.map(\.id))
            outing.pack = [PackItem(name: "Nappies and wipes", isIn: true), PackItem(name: "Spare clothes", isIn: true), PackItem(name: "Membership cards"),
                           PackItem(name: "Water and snacks")]
            outing.leaveAt = 9 * 60 + 45
            vault.outings.set(outing)
        }
        if isLeftHalfWay { vault.outings.draft = draft(for: vault.profiles.people, now: now, calendar: calendar) }
        return vault
    }

    /// Ten till four, twelve days from now.
    private static func draft(for people: [FamilyProfile], now: Date, calendar: Calendar) -> DayOutDraft? {
        guard let day = calendar.date(byAdding: .day, value: 12, to: now), let start = calendar.date(bySettingHour: 10, minute: 0, second: 0, of: day),
              let end = calendar.date(bySettingHour: 16, minute: 0, second: 0, of: day), let point = GeoPoint(latitude: 52.05, longitude: -1.0) else { return nil }
        let plan = OutingPlan(going: people, start: start, end: end)
        let days = [OutingPlace(name: "Thornby Castle", kind: .castle, point: point), OutingPlace(name: "Bracken Wood", kind: .woodland, point: point)].compactMap { place in
            DayOutClock.times(for: place.kind, minutes: 28, by: .driving, plan: plan, calendar: calendar).map {
                DayOut(place: place, going: people, mode: .driving, minutes: 28, times: $0, reasons: [], beenBefore: false)
            }
        }
        return DayOutDraft(id: UUID(), plan: plan, mode: .driving, days: days, savedAt: now)
    }
}
#endif
