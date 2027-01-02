import Foundation

// The guides for children's chores, days out, and mornings and evenings. See `EverydayGuide`.

/// Chores that suit each child's age. Nothing says what a child should manage, and children are never compared.
enum ChoreGuide {
    private struct Chore {
        let title: String
        let from: Int
        var repeats = ReminderRepeat.daily
    }

    private static let areas: [(id: String, title: String, line: String, chores: [Chore])] = [
        ("own", "Their own things", "Toys, their bed, their room", [Chore(title: "Put your toys away", from: 3), Chore(title: "Make your bed", from: 6), Chore(title: "Tidy your room", from: 9, repeats: .weekly)]),
        ("meals", "Mealtimes", "The table, the dishes, cooking", [Chore(title: "Put the spoons on the table", from: 3), Chore(title: "Lay the table", from: 6), Chore(title: "Empty the dishwasher", from: 9), Chore(title: "Cook dinner with a grown-up", from: 12, repeats: .weekly)]),
        ("clothes", "Clothes and washing", "", [Chore(title: "Put your clothes in the washing basket", from: 3), Chore(title: "Put your clean clothes away", from: 7, repeats: .weekly), Chore(title: "Do a load of washing", from: 13, repeats: .weekly)]),
        ("house", "The house", "Dusting, hoovering, the rubbish", [Chore(title: "Help dust a room", from: 4, repeats: .weekly), Chore(title: "Hoover a room", from: 9, repeats: .weekly)]),
        ("ready", "Getting ready", "Coats, shoes and bags", [Chore(title: "Put your shoes by the door", from: 3), Chore(title: "Hang up your coat and bag", from: 5), Chore(title: "Pack your bag for tomorrow", from: 8)]),
        ("pets", "A pet", "", [Chore(title: "Help feed the pet", from: 4), Chore(title: "Feed the pet", from: 8)])
    ]
    /// With no birthday in People.
    private static let usualAge = 6
    private static let most = 3

    private static func children(_ answers: GuideAnswers, in world: GuideWorld) -> [FamilyProfile] {
        let picked = world.children.filter { answers.has($0.id.uuidString, for: .who) }
        return picked.isEmpty ? world.children : picked
    }

    static func questions(_ answers: GuideAnswers, in world: GuideWorld) -> [GuideQuestion] {
        guard !world.children.isEmpty else { return [] }
        var all: [GuideQuestion] = []
        if world.children.count > 1 {
            all.append(GuideQuestion(.who, "Who are they for?", "Everyone, if you skip this.", kind: .many, world.children.map { GuideChoice($0.id.uuidString, $0.name) }))
        }
        all.append(GuideQuestion(.want, "What would you like a hand with?", "Inglenook picks a chore of each kind that suits their age.", kind: .many,
                                 areas.map { GuideChoice($0.id, $0.title, $0.line) }))
        if children(answers, in: world).contains(where: { !world.vault.stars.collects($0.name) }) {
            all.append(GuideQuestion(.stars, "Would stars help?", "A chore ticked off earns some, to save up for something you choose together.", [
                GuideChoice("yes", "Yes, collect stars"), GuideChoice("no", "No, just the chores")
            ]))
        }
        return all
    }

    static func items(_ answers: GuideAnswers, in world: GuideWorld) -> [GuideItem] {
        // Skipped, it is the two every home has.
        let wanted = answers.hasPick(.want) ? answers.all(.want) : ["own", "meals"]
        return children(answers, in: world).flatMap { child -> [GuideItem] in
            let age = child.age(on: world.now, calendar: world.calendar)
            let collects = world.vault.stars.collects(child.name) || answers.has("yes", for: .stars)
            var chores = areas.filter { wanted.contains($0.id) }.compactMap { area -> GuideItem? in
                guard let chore = area.chores.last(where: { $0.from <= age ?? usualAge }), !world.has(chore.title, for: child.name) else { return nil }
                let stars = chore.repeats == .daily ? 1 : 3
                return GuideItem("chore-\(child.id.uuidString)-\(area.id)", in: child.name, chore.title,
                                 value: chore.repeats.label + (collects ? ", \(PlanWords.count(stars, "star"))" : ""), .chore(person: child.name, repeats: chore.repeats, stars: collects ? stars : 1))
            }
            // A few that get done beat a long list. The rest are there to tick.
            for index in chores.indices.dropFirst(most) { chores[index].isOn = false }
            guard !chores.isEmpty, collects, !world.vault.stars.collects(child.name) else { return chores }
            return chores + [GuideItem("stars-\(child.id.uuidString)", in: child.name, "Collect stars", why: "No AI sees them, and children are never compared.", .collectStars(child.name))]
        }
    }
}

enum DayOutGuide {
    private static let spends: [(id: String, title: String, budget: Budget, under: Int?)] = [
        ("free", "Nothing", .free, nil), ("20", "Up to £20", .low, 2_000), ("50", "Up to £50", .any, 5_000), ("100", "Up to £100", .any, 10_000),
        ("any", "It depends on the day", .any, nil)
    ]

    static let questions = [
        GuideQuestion(.travelBy, "How do you usually get about?", "You can pick another way for any one day.", kind: .one,
                      [TravelMode.driving, .transit, .walking, .cycling].map { GuideChoice($0.rawValue, $0.label) }),
        GuideQuestion(.howFar, "How far would you go for a day out?", "Each way.", kind: .one, TravelLimit.allCases.map { GuideChoice($0.rawValue, $0.label) }),
        GuideQuestion(.spend, "What would you like to spend, for everyone?", "Tickets and entry. Inglenook looks for free places too, whatever you pick.",
                      spends.map { GuideChoice($0.id, $0.title) }),
        GuideQuestion(.homeBy, "When do you like to be home?", kind: .one, [16, 17, 18, 19].map { GuideChoice(String($0 * 60), "By \($0):00") } + [GuideChoice("any", "It doesn't matter")])
    ]

    static func start(in world: GuideWorld) -> GuideAnswers {
        var answers = GuideAnswers()
        let wishes = world.vault.outings.wishes, book = world.vault.profiles
        if let mode = wishes.mode { answers.set([mode.rawValue], for: .travelBy) }
        if book.travel != ProfileBook().travel { answers.set([book.travel.rawValue], for: .howFar) }
        if let one = spends.first(where: { $0.budget == book.budget && $0.under == wishes.keepUnderPence }), one.id != "any" { answers.set([one.id], for: .spend) }
        if let tea = wishes.teaAt, questions[3].choices.contains(where: { $0.id == String(tea) }) { answers.set([String(tea)], for: .homeBy) }
        return answers
    }

    static func items(_ answers: GuideAnswers) -> [GuideItem] {
        let group = "How you like a day out"
        var items: [GuideItem] = []
        if let mode = answers.one(.travelBy).flatMap(TravelMode.init(rawValue:)) { items.append(GuideItem("mode", in: group, "Getting there", value: mode.label, .travelBy(mode))) }
        if let limit = answers.one(.howFar).flatMap(TravelLimit.init(rawValue:)) { items.append(GuideItem("far", in: group, "How far", value: limit.label, .travel(limit))) }
        if let spend = spends.first(where: { answers.has($0.id, for: .spend) }) {
            items.append(GuideItem("spend", in: group, "What to spend", value: spend.title, .spend(spend.budget, keepUnderPence: spend.under)))
        }
        if let home = answers.one(.homeBy) {
            let time = Int(home)
            items.append(GuideItem("tea", in: group, "Home by", value: time == nil ? "It doesn't matter" : "", time: time, .homeForTea))
        }
        return items
    }
}

enum MorningGuide {
    /// "06:30".
    static func clockWords(_ minutes: Int) -> String {
        func two(_ value: Int) -> String { value < 10 ? "0\(value)" : "\(value)" }
        return "\(two(minutes / 60)):\(two(minutes % 60))"
    }

    /// Not sure is the middle one, which names nobody.
    private static func level(_ answers: GuideAnswers, in world: GuideWorld) -> BriefingLevel {
        guard let picked = answers.one(.shows) else { return world.vault.briefing.level }
        return BriefingLevel(rawValue: picked) ?? .summary
    }

    static func questions(_ answers: GuideAnswers, in world: GuideWorld) -> [GuideQuestion] {
        func clock(_ times: [Int]) -> [GuideChoice] { times.map { GuideChoice(String($0), MorningGuide.clockWords($0)) } }
        var all = [GuideQuestion(.shows, "How much may Inglenook say before you unlock it?", "In notifications, in widgets and through Siri. Anything private stays inside, whatever you pick.", [
            GuideChoice(BriefingLevel.details.rawValue, "What's on, and who it's for", "Such as \u{201C}Sam, swimming, 16:00\u{201D}."),
            GuideChoice(BriefingLevel.summary.rawValue, "Only how many", "Such as \u{201C}3 events and a clash\u{201D}."),
            GuideChoice(BriefingLevel.off.rawValue, "Nothing", "No morning message either."),
            .unsure
        ])]
        if level(answers, in: world) != .off {
            all += [
                GuideQuestion(.up, "When would you like to hear about the day?", "One notification, each morning.", clock([6 * 60, 6 * 60 + 30, 7 * 60, 7 * 60 + 30, 8 * 60, 9 * 60])),
                GuideQuestion(.nudges, "What else would you like to hear about?", "Tick any. They go in that one message, and only time to leave comes by itself.", kind: .many,
                              kinds(in: world).map { GuideChoice($0.rawValue, $0.label) } + [GuideChoice("none", "None of these", isAlone: true)]),
                GuideQuestion(.tomorrow, "Would a line about tomorrow help, in the evening?", kind: .one, [
                    GuideChoice("yes", "Yes, once each evening"), GuideChoice("no", "No")
                ])
            ]
        }
        all.append(GuideQuestion(.quiet, "When should it all go quiet?", "Until 07:00. A check-in you set for later than this still asks.", clock([20 * 60, 20 * 60 + 30, 21 * 60, 21 * 60 + 30, 22 * 60])))
        return all
    }

    /// Time to leave needs Travel times, which is a source of its own.
    private static func kinds(in world: GuideWorld) -> [NudgeKind] {
        NudgeKind.allCases.filter { $0 != .leaveBy || world.vault.policy.grant(for: .travel).access >= .read }
    }

    static func start(in world: GuideWorld) -> GuideAnswers {
        var answers = GuideAnswers()
        let briefing = world.vault.briefing, evening = world.vault.daysThatMatter.evening
        if briefing.level != .off {
            answers.set([briefing.level.rawValue], for: .shows)
            answers.set([String(briefing.hour * 60 + briefing.minute)], for: .up)
        }
        let on = kinds(in: world).filter(world.vault.nudges.isOn)
        if !on.isEmpty { answers.set(on.map(\.rawValue), for: .nudges) }
        if evening.tomorrowAt != nil { answers.set(["yes"], for: .tomorrow) }
        if evening.quietFrom != EveningSettings.standard.quietFrom { answers.set([String(evening.quietFrom)], for: .quiet) }
        return answers
    }

    static func items(_ answers: GuideAnswers, in world: GuideWorld) -> [GuideItem] {
        let level = level(answers, in: world), now = world.vault.briefing
        var items: [GuideItem] = []
        if level != .off {
            items.append(GuideItem("morning", in: "Mornings", "The day, each morning", value: level.label, time: answers.one(.up).flatMap(Int.init) ?? now.hour * 60 + now.minute, .morning(level)))
            items += kinds(in: world).filter { answers.has($0.rawValue, for: .nudges) && !world.vault.nudges.isOn($0) }.map { GuideItem("nudge-\($0.rawValue)", in: "Mornings", $0.label, .nudge($0)) }
            if answers.has("yes", for: .tomorrow) {
                items.append(GuideItem("tomorrow", in: "Evenings", "A line about tomorrow", time: world.vault.daysThatMatter.evening.tomorrowAt ?? EveningSettings.usualTomorrow, .tomorrow))
            }
        } else if now.level != .off {
            items.append(GuideItem("morning", in: "Mornings", "Nothing outside Inglenook", value: "No morning message", .morning(.off)))
        }
        if let quiet = answers.one(.quiet).flatMap(Int.init) {
            items.append(GuideItem("quiet", in: "Evenings", "Go quiet at", why: "Until 07:00, on this device only.", time: quiet, .quiet))
        }
        return items
    }
}
