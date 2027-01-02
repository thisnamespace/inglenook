import Foundation

// The guides for check-ins, the house, and bills and budgets. See `EverydayGuide`.

enum CheckInGuide {
    private struct Idea {
        let id: String, title: String, line: String, question: String
        let time: Int
        var weekdays = Set(1...7)
        var isMedication = false
    }

    private static let ideas = [
        Idea(id: "medicine", title: "Taking medicine", line: "It can't be marked as taken twice in a day.", question: "Medicine taken?", time: 8 * 60, isMedication: true),
        Idea(id: "teeth", title: "Brushing teeth", line: "Before leaving the house.", question: LittleJob.teeth.question, time: LittleJob.teeth.minutes),
        Idea(id: "water", title: "Drinking enough", line: "Once, in the middle of the morning.", question: "Had a glass of water?", time: 11 * 60),
        Idea(id: "lunch", title: "Stopping for lunch", line: "", question: "Stopped for lunch?", time: 12 * 60 + 30),
        Idea(id: "pet", title: "Feeding the pet", line: "", question: "Has the pet been fed?", time: 17 * 60),
        // Sunday to Thursday, for the day after.
        Idea(id: "bag", title: "Packing for tomorrow", line: "On the evening before a weekday.", question: "Is the bag packed for tomorrow?", time: 19 * 60, weekdays: [1, 2, 3, 4, 5]),
        Idea(id: "plants", title: "Watering the plants", line: "Once a week, on Sunday.", question: "Plants watered?", time: 10 * 60, weekdays: [1]),
        Idea(id: "doors", title: "Locking up", line: "Doors, windows and the cooker.", question: "Doors locked and cooker off?", time: 21 * 60 + 30),
        Idea(id: "bed", title: "Winding down for bed", line: "", question: "Ready for bed?", time: 21 * 60)
    ]

    static func questions(_ answers: GuideAnswers, in world: GuideWorld) -> [GuideQuestion] {
        var all = [GuideQuestion(.want, "What would you like to be asked about?", "Tick any. A check-in asks, and you tap Done.", kind: .many,
                                 ideas.map { GuideChoice($0.id, $0.title, $0.line) })]
        if world.people.count > 1 {
            all.append(GuideQuestion(.who, "Who is it about?", "It asks on this device, whoever it is about.",
                                     world.people.map { GuideChoice($0.id.uuidString, $0.name) } + [GuideChoice("nobody", "Nobody in particular")]))
        }
        all.append(GuideQuestion(.matters, "How much does it matter if one is missed?", "You can change this for each one later.", [
            GuideChoice("gentle", "Not much", "It asks once."),
            GuideChoice("usual", "I'd like a second chance", "It asks up to 3 times, half an hour apart."),
            GuideChoice("must", "It mustn't be missed", "It asks every 10 minutes for up to an hour and a half, and says it aloud."),
            .unsure
        ]))
        return all
    }

    static func items(_ answers: GuideAnswers, in world: GuideWorld) -> [GuideItem] {
        let person = world.people.first { answers.has($0.id.uuidString, for: .who) }?.name
        let there = Set(world.vault.checkIns.compactMap { one -> String? in
            guard case .own(let question) = one.subject, one.person == person else { return nil }
            return MealText.folded(question)
        })
        let matters = answers.one(.matters)
        let value = switch matters {
        case "must": "Asks until you answer"
        case "usual": "Asks up to 3 times"
        default: "Asks once"
        }
        var items = ideas.filter { answers.has($0.id, for: .want) && !there.contains(MealText.folded($0.question)) }.map { idea in
            GuideItem(idea.id, in: person.map { "For \($0)" } ?? "Check-ins", idea.question, value: "\(days(idea.weekdays, world.calendar)). \(value).", time: idea.time,
                      .checkIn(checkIn(idea, matters: matters, person: person, world: world)))
        }
        // Asking more than once, and aloud, are parts of Extra support.
        let wanted: Set<ExtraSupportFeature> = matters == "must" ? [.keepAsking, .ladder] : matters == "usual" ? [.keepAsking] : []
        let missing = wanted.subtracting(world.vault.extraSupport.features)
        if !items.isEmpty, !missing.isEmpty {
            items.append(GuideItem("support", in: "Extra support", "Ask again until it is answered",
                                   why: "This switches on \(Recipients.list(wanted.sorted { $0.rawValue < $1.rawValue }.map(\.title))) in Extra support. Without it, each asks once.", .support(missing)))
        }
        return items
    }

    private static func checkIn(_ idea: Idea, matters: String?, person: String?, world: GuideWorld) -> CheckIn {
        let (span, gap, tries): (Int, Int, Int) = switch matters {
        case "must": (90, 10, 10)
        case "usual": (60, 30, 3)
        default: (60, 30, 1)
        }
        return CheckIn(subject: .own(question: idea.question), person: person, weekdays: idea.weekdays, start: idea.time, lastAsk: idea.time + span, gap: gap,
                       maxTries: tries, keepAsking: tries > 1, steps: matters == "must" ? [.banner, .voice, .voiceTwice] : [.banner],
                       isMedication: idea.isMedication, created: world.now)
    }

    static func days(_ weekdays: Set<Int>, _ calendar: Calendar) -> String {
        weekdays.count == 7 ? "Every day" : Recipients.list(WorkoutGuide.week.filter(weekdays.contains).map { calendar.standaloneWeekdaySymbols[$0 - 1] })
    }
}

extension CheckIn {
    /// Moved to another time of day, asking for as long as it did. Ends by midnight.
    public func moved(to minutes: Int) -> CheckIn {
        var copy = self
        let span = lastAsk - start
        copy.start = min(max(minutes, 0), 24 * 60 - 1)
        copy.lastAsk = min(copy.start + span, 24 * 60 - 1)
        return copy
    }
}

enum HouseGuide {
    private struct Thing {
        let id: String, title: String, name: String
        let every: HouseEvery
        let why: String
        /// How many days until it is first due. A safety check is soon, since nobody has said when it was last done.
        let first: Int
        var housesOnly = false
    }

    private static let things = [
        Thing(id: "smoke", title: "Smoke alarms", name: "Test the smoke alarms", every: HouseEvery(1, .months), why: "Fire services say to test them at least once a month.", first: 2),
        Thing(id: "co", title: "Carbon monoxide alarm", name: "Test the carbon monoxide alarm", every: HouseEvery(1, .months), why: "Press the button once a month. You need one near a boiler, a fire or a stove.", first: 2),
        Thing(id: "boiler", title: "Gas boiler", name: "Boiler service", every: HouseEvery(1, .years), why: "Once a year, by a Gas Safe engineer.", first: 30),
        Thing(id: "fuse", title: "Fuse box", name: "Test the fuse box safety switch", every: HouseEvery(6, .months), why: "Press the button marked T, twice a year. The power goes off until you switch it back.", first: 14),
        Thing(id: "filter", title: "Water filter", name: ReplaceIdea.waterFilter.name, every: ReplaceIdea.waterFilter.every, why: "Yours may say sooner. Many jugs say every 4 weeks.", first: 30),
        Thing(id: "brush", title: "Electric toothbrushes", name: ReplaceIdea.toothbrushes.name, every: ReplaceIdea.toothbrushes.every, why: "Every 3 months, or sooner if the bristles splay.", first: 30),
        Thing(id: "washer", title: "Washing machine", name: "Clean the washing machine", every: HouseEvery(1, .months), why: "A hot wash with nothing in it, and wipe the seal and the drawer.", first: 7),
        Thing(id: "dryer", title: "Tumble dryer", name: "Clean the tumble dryer's filters", every: HouseEvery(1, .months), why: "Empty the fluff after every load too. Fluff can catch fire.", first: 7),
        Thing(id: "dishwasher", title: "Dishwasher", name: "Clean the dishwasher filter", every: HouseEvery(1, .months), why: "Once a month keeps it draining, and the smell away.", first: 7),
        Thing(id: "hood", title: "Cooker hood", name: "Clean the cooker hood filter", every: HouseEvery(3, .months), why: "Every 3 months or so, and more if you fry a lot.", first: 14),
        Thing(id: "gutters", title: "Gutters", name: "Have the gutters cleared", every: HouseEvery(1, .years), why: "Once a year, after the leaves are down.", first: 30, housesOnly: true),
        Thing(id: "chimney", title: "Open fire or stove", name: "Have the chimney swept", every: HouseEvery(1, .years), why: "At least once a year, and twice if you burn wood often.", first: 30, housesOnly: true)
    ]

    private static func offered(_ answers: GuideAnswers, in world: GuideWorld) -> [Thing] {
        let there = Set(world.vault.house.replacing.map { MealText.folded($0.name) })
        return things.filter { !there.contains(MealText.folded($0.name)) && !($0.housesOnly && answers.has("flat", for: .home)) }
    }

    static func questions(_ answers: GuideAnswers, in world: GuideWorld) -> [GuideQuestion] {
        var all = [
            GuideQuestion(.home, "What kind of home is it?", kind: .one, [GuideChoice("house", "A house"), GuideChoice("flat", "A flat")]),
            GuideQuestion(.rents, "Do you rent it?", "A landlord has to do some of this for you.", [GuideChoice("own", "No"), GuideChoice("rent", "Yes")])
        ]
        let offered = offered(answers, in: world)
        if !offered.isEmpty {
            all.append(GuideQuestion(.have, "Which of these do you have?", "Inglenook says when each is due to be tested, cleaned or changed.", kind: .many,
                                     offered.map { GuideChoice($0.id, $0.title) }))
        }
        all.append(GuideQuestion(.binDay, "Which day are the bins collected?", "Your council's website says.",
                                 WorkoutGuide.week.map { GuideChoice(String($0), world.calendar.standaloneWeekdaySymbols[$0 - 1]) } + [GuideChoice("none", "Leave the bins out of it")]))
        if answers.one(.binDay).flatMap(Int.init) != nil {
            all.append(GuideQuestion(.bins, "Do they take turns?", kind: .one, [
                GuideChoice("same", "No, the same every week"),
                GuideChoice("rubbish", "Yes, and it's rubbish next"),
                GuideChoice("recycling", "Yes, and it's recycling next")
            ]))
        }
        return all
    }

    static func items(_ answers: GuideAnswers, in world: GuideWorld) -> [GuideItem] {
        let rents = answers.has("rent", for: .rents)
        var items = offered(answers, in: world).filter { answers.has($0.id, for: .have) }.map { thing in
            GuideItem(thing.id, in: "To look after", thing.name, value: SearchShield.capitalisedFirst(thing.every.words),
                      why: thing.id == "boiler" && rents ? "Your landlord has to have it checked once a year, and give you the record." : thing.why,
                      day: world.day(after: thing.first), .replace(thing.every))
        }
        if !world.children.isEmpty, answers.isAnswered(.have) {
            let there = Set(world.vault.house.replacing.map { MealText.folded($0.name) })
            let young = world.children.contains { ($0.age(on: world.now, calendar: world.calendar) ?? 0) < 12 }
            for idea in [ReplaceIdea.shoes, .carSeat] where !there.contains(MealText.folded(idea.name)) && (idea == .shoes || young) {
                items.append(GuideItem(idea.rawValue, in: "For the children", idea.name, value: SearchShield.capitalisedFirst(idea.every.words),
                                       why: idea == .shoes ? "Young feet can grow a size in a few months." : "Children need one until they are 12 or 135 cm tall. Look at the label on yours.",
                                       day: world.day(after: 14), .replace(idea.every)))
            }
        }
        if let day = answers.one(.binDay).flatMap(Int.init), !world.has(LittleJob.bins.title) {
            let names = switch answers.one(.bins) {
            case "rubbish": ["rubbish", "recycling"]
            case "recycling": ["recycling", "rubbish"]
            default: [String]()
            }
            let evening = world.calendar.standaloneWeekdaySymbols[(day + 5) % 7]
            if !names.contains(where: { world.has("Put out the \($0)") }) {
                items.append(GuideItem("bins", in: "Bins", LittleJob.bins.title, value: names.isEmpty ? "Every \(evening) evening" : "Every \(evening) evening, \(names[0]) first, then \(names[1])",
                                       time: LittleJob.bins.minutes, .bins(BinDays(collected: day, bins: names))))
            }
        }
        return items
    }
}

/// Bills with a reminder, and a budget to start from.
enum BillGuide {
    private struct Idea {
        let id: String, title: String
        var line = ""
        var kind = DueKind.bill
        var repeats = ReminderRepeat.monthly
    }

    private static let ideas = [
        Idea(id: "rent", title: "Rent or mortgage"),
        Idea(id: "council", title: "Council tax", line: "Often 10 payments, April to January."),
        Idea(id: "energy", title: "Gas and electricity"),
        Idea(id: "water", title: "Water"),
        Idea(id: "broadband", title: "Broadband"),
        Idea(id: "mobile", title: "Mobile phone"),
        Idea(id: "childcare", title: "Childcare"),
        Idea(id: "tv", title: "TV Licence", line: "Once a year.", repeats: .yearly),
        Idea(id: "home", title: "Home insurance", line: "Once a year. Inglenook says 4 weeks before, in time to compare.", kind: .insurance, repeats: .yearly),
        Idea(id: "car", title: "Car insurance", line: "Once a year. Inglenook says 4 weeks before, in time to compare.", kind: .insurance, repeats: .yearly),
        Idea(id: "mot", title: "MOT", line: "Once a year. It says a month before.", kind: .mot, repeats: .yearly),
        Idea(id: "tax", title: "Car tax", line: "Once a year.", repeats: .yearly),
        Idea(id: "passport", title: "Passport", line: "It says 3 months before it runs out.", kind: .passport, repeats: .never)
    ]

    /// Monthly take-home pay, in pounds, as a question with no typing.
    private static let pay = [1_500, 2_000, 2_500, 3_000, 4_000, 5_000, 6_000]

    /// What a budget is for, and its share of take-home pay by the common 50/30/20 rule, which leaves a fifth to save:
    /// half for what is needed, of which these two are part, and three tenths for the rest.
    private static let shares: [(category: MoneyCategory, percent: Int, why: String)] = [
        (.groceries, 12, "About 12% of what comes in. Roughly what UK households spend."),
        (.transport, 10, "About 10% of what comes in, for fuel, fares and parking."),
        (.eatingOut, 10, "A third of the 30% that the 50/30/20 rule leaves for things you'd like."),
        (.shopping, 10, "A third of the 30% that the 50/30/20 rule leaves for things you'd like."),
        (.leisure, 10, "A third of the 30% that the 50/30/20 rule leaves for things you'd like.")
    ]

    private static func whole(_ world: GuideWorld) -> [MoneyMonthPage] {
        let parts = world.calendar.dateComponents([.year, .month, .day], from: world.now)
        guard let months = world.months, let today = StatementDay(year: parts.year ?? 0, month: parts.month ?? 0, day: parts.day ?? 0) else { return [] }
        return Array(Savings.wholeMonths(months, today: today).prefix(3))
    }

    static func questions(_ answers: GuideAnswers, in world: GuideWorld) -> [GuideQuestion] {
        let open = ideas.filter { !world.has($0.title) }
        var all: [GuideQuestion] = []
        if !open.isEmpty {
            all.append(GuideQuestion(.bills, "Which of these do you pay?", "Tick any you'd like a reminder for. Those you have in already aren't here.", kind: .many,
                                     open.map { GuideChoice($0.id, $0.title, $0.line) }))
        }
        if open.contains(where: { $0.repeats == .monthly && answers.has($0.id, for: .bills) }) {
            all.append(GuideQuestion(.billDays, "When do most of the monthly ones go out?", "You can set the day for each in a moment.", [
                GuideChoice("1", "At the start of the month"), GuideChoice("15", "In the middle"), GuideChoice("28", "At the end"), .unsure
            ]))
        }
        guard world.months != nil else { return all }
        if whole(world).isEmpty {
            all.append(GuideQuestion(.takeHome, "Would you like a budget to start from?", "Pick roughly what comes into your home each month, after tax. Your answer isn't kept, and no AI is told it.",
                                     pay.map { GuideChoice(String($0), "About \(MoneyText.pounds($0 * 100))") } + [GuideChoice("none", "No budget for now")]))
        } else {
            all.append(GuideQuestion(.aim, "Would you like a budget?", "From what you spent in the months you have in.", [
                GuideChoice("same", "Keep me where I am", "What you usually spend."),
                GuideChoice("less", "Help me spend a little less", "About a tenth less than usual."),
                GuideChoice("none", "No budget for now")
            ]))
        }
        return all
    }

    static func items(_ answers: GuideAnswers, in world: GuideWorld) -> [GuideItem] {
        let day = answers.one(.billDays).flatMap(Int.init) ?? 1
        let bills = ideas.filter { answers.has($0.id, for: .bills) && !world.has($0.title) }.map { idea in
            GuideItem("bill-\(idea.id)", in: "Bills", idea.title, value: idea.repeats == .never ? "Once" : idea.repeats.label,
                      why: idea.repeats == .monthly ? "" : idea.line,
                      day: idea.repeats == .monthly ? next(day, in: world) : nil, needsDay: true, .bill(DueExtras(kind: idea.kind), repeats: idea.repeats))
        }
        return bills + budgets(answers, in: world)
    }

    /// The next time a day of the month comes round, today included.
    private static func next(_ day: Int, in world: GuideWorld) -> Date? {
        if world.calendar.component(.day, from: world.today) == day { return world.today }
        return world.calendar.nextDate(after: world.today, matching: DateComponents(day: day), matchingPolicy: .nextTime)
    }

    private static func budgets(_ answers: GuideAnswers, in world: GuideWorld) -> [GuideItem] {
        guard let months = world.months else { return [] }
        let found: [(MoneyCategory, Int, String)]
        let pages = whole(world)
        if pages.isEmpty {
            guard let pay = answers.one(.takeHome).flatMap(Int.init) else { return [] }
            found = shares.map { ($0.category, rounded(pay * $0.percent), $0.why) }
        } else {
            guard let aim = answers.one(.aim), aim != "none" else { return [] }
            found = shares.compactMap { share in
                let usual = pages.reduce(0) { sum, page in sum + (page.rows.first { $0.category == share.category }?.pence ?? 0) } / pages.count
                let pence = rounded(aim == "less" ? usual * 9 / 10 : usual)
                return pence > 0 ? (share.category, pence, "You spent about \(MoneyText.pounds(usual / 100 * 100)) a month lately.") : nil
            }
        }
        return found.map { category, pence, why in
            let now = months.budget(category).map { " It is \(MoneyText.pounds($0)) now." } ?? ""
            return GuideItem("budget-\(category.rawValue)", in: "Budget for a month", category.label, value: MoneyText.pounds(pence), why: why + now, .budget(category, pence: pence))
        }
    }

    /// To the nearest £5.
    private static func rounded(_ pence: Int) -> Int { (pence + 250) / 500 * 500 }
}
