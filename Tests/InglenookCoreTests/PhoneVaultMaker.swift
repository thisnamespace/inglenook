import Foundation
import Testing
@testable import InglenookCore

/// Not a test of anything: prints a vault with something in every part of it, saved by this build's
/// own code, so a later build can prove it still opens. Every name in it is invented.
@Suite struct PhoneVaultMaker {
    @Test func printAFullVault() throws {
        let day = Date(timeIntervalSince1970: 1_798_000_000)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        func id(_ n: Int) -> UUID { UUID(uuidString: String(format: "00000000-0000-4000-8000-%012d", n))! }

        var policy = AccessPolicy(allowedShortcuts: ["Leaving home"])
        policy.set(Grant(access: .readWrite, cloudVisibility: .full, approvals: ["calendar.create": .allowAndTell, "calendar.delete": .never], cloudMayAct: true), for: .calendar)
        policy.set(Grant(access: .readWrite, cloudVisibility: .summary), for: .reminders)
        policy.set(Grant(access: .read, cloudVisibility: .summary), for: .profiles)
        policy.set(Grant(access: .readWrite, cloudVisibility: .full, cloudMayAct: true), for: .memory)
        policy.learning.set(.off, for: .email)

        var vault = Vault(policy: policy, brain: BrainSettings(kind: .claude, ollamaHost: "192.168.1.20:11434"),
                          homeAssistantHost: "homeassistant.local:8123", personTags: ["cal-1": "Ella", "cal-2": "Sam"])
        vault.homeAssistantToken = "invented-token"
        vault.setBrainKey("sk-invented-123", for: .claude)
        vault.setBrain(BrainChoice(kind: .onDevice), for: .mealIdeas)
        vault.skills = [
            Skill(id: id(1), draft: SkillDraft(name: "Sunday look ahead", instruction: "Read the week and list clashes.", tools: ["reminders.create"],
                                               schedule: SkillSchedule(kind: .weekly, weekday: 1, hour: 18, minute: 30)),
                  status: .approved, origin: .brain, createdAt: day, lastRun: day.addingTimeInterval(3600)),
            Skill(id: id(2), draft: SkillDraft(name: "Bins", instruction: "Say which bin goes out."), status: .paused, origin: .user, createdAt: day),
        ]
        vault.memory = [
            MemoryItem(id: id(3), text: "Sam swims on Tuesdays", origin: .brain, createdAt: day, source: .ask, learnedBy: "Claude (Anthropic)", edited: true),
            MemoryItem(id: id(4), text: "The spare key is with Gran", origin: .user, createdAt: day),
        ]
        vault.record(EgressRecord(id: id(5), date: day, host: "api.anthropic.com", purpose: "Ask", sources: [.calendar, .reminders], bytesSent: 812))
        vault.record(ActionRecord(id: id(6), date: day, tool: "calendar.create", by: "Apple's on-device brain", undone: true))
        vault.localConnectorEnabled = true
        vault.briefing = BriefingSettings(level: .details, hour: 6, minute: 45)
        vault.readAnswersAloud = true
        vault.voice = VoiceSettings(identifier: "com.apple.voice.premium.en-GB.Serena")
        vault.markMailHandled("mail-1")
        vault.nudges = NudgeSettings(newClash: true, choresOverdue: true, birthday: true, leaveBy: true)
        vault.nudgeHistory = NudgeHistory(knownClashes: ["clash-1"], scheduled: ["birthday-1": day])
        vault.removeLocationWhenSharing = false
        let tablets = CheckIn(id: "check-1", subject: .own(question: "Have you had your vitamins?"), person: "Sam", weekdays: [2, 4, 6], start: 480,
                              lastAsk: 600, gap: 15, maxTries: 4, keepAsking: true, steps: [.banner, .voice, .alarm], shrinkingGap: true,
                              isMedication: true, created: day, routine: ["Breakfast", "Teeth"], afterLastEvent: true, planned: 12)
        vault.checkIns = [tablets, CheckIn(id: "check-2", subject: .reminder(id: "rem-9"), start: 1080, lastAsk: 1200, created: day)]
        vault.checkInLog = CheckInLog(
            entries: [CheckInEntry(checkInID: "check-1", day: "2026-12-21", outcome: .done, at: day, asks: 2, putOffs: 1, addedLater: true, note: "After breakfast", planned: 12),
                      CheckInEntry(checkInID: "check-2", day: "2026-12-21", outcome: .notMarked)],
            open: [CheckInToday(checkInID: "check-2", day: "2026-12-22", laterUntil: day, asked: 1, scheduled: [day], putOffs: 1, stepsDone: 1)],
            pauses: [CheckInPause(from: day, until: day.addingTimeInterval(86_400))])
        vault.checkInHistory = CheckInHistoryLength.allCases.last!
        vault.extraSupport = ExtraSupport(asked: true, features: Set(ExtraSupportFeature.allCases))
        vault.sitSessions = [SitSession(id: "sit-1", task: "Washing up", planned: 20, started: day, ended: day.addingTimeInterval(1300), done: true, note: "Quicker with music")]
        vault.suggestionSkips = ["check-1": day]
        vault.checkInTrials = [CheckInTrial(checkInID: "check-1", change: .gap(30), before: .gap(20), started: day)]
        vault.taskTimer = TaskTimer(reminderID: "rem-9", minutes: 10, started: day)
        vault.sharedWithOthers = ["cal-2"]
        vault.profiles = try ProfileTests.book()
        let robin = vault.profiles.people[0].id, pip = vault.profiles.people[1].id
        vault.profiles.owner = robin
        vault.profiles.people[1].likes[0].source = .ask
        vault.profiles.people[1].likes[0].learnedBy = "Claude (Anthropic)"
        vault.agree(to: ConsentBook.summary(policy: vault.policy, settings: vault.brain)!, at: day)
        vault.captureInboxKey = Data("an invented key of 32 bytes long!".utf8)
        vault.travel.home = SavedPlace(name: "1 Sample Lane", point: GeoPoint(latitude: 51.5, longitude: -2.5)!)
        vault.travel.start = .home
        vault.travel.usualMode = .transit
        vault.travel.marginMinutes = 15
        vault.travel.apps.set(.appleMaps, for: .driving)
        vault.app.answered = ["people", "calendars"]
        vault.app.showTips = false
        vault.app.welcomeSeen = true
        vault.app.keepConversations = .oneWeek
        vault.weekCycle = WeekCycle(names: ["Week A", "Week B"], anchor: "2026-01-05", on: true)
        vault.stars = StarBook(on: true, people: ["Pip"])
        vault.stars.setValue(4, for: "rem-1")
        vault.stars.setGoal(StarGoal(person: "Pip", name: "Cinema trip", target: 20), for: "Pip")
        vault.stars.award(for: "rem-1", person: "Pip", on: day, calendar: calendar)
        vault.stars.award(for: "rem-2", person: "Pip", on: day, calendar: calendar)
        let pie = try vault.meals.save(Recipe(id: id(7), title: "Cottage pie", serves: 4,
                                              ingredients: [Ingredient(id: id(8), name: "mince", amount: 500, note: "lean", brand: "Sample Farm"), Ingredient(id: id(9), name: "potato", amount: 6)],
                                              steps: ["Fry the mince", "Top with mash"], minutes: 60, tags: ["freezes well"], source: .capture, sourceNote: "A page", createdAt: day))
        vault.meals.plan.add(Dish(id: id(10), recipeID: pie.id, title: "Cottage pie", eaters: [robin, pip], portions: [pip: 0.6],
                                  swaps: [DishSwap(id: id(11), eaters: [pip], title: "Veggie pie", without: ["mince"], with: [Ingredient(id: id(12), name: "lentils", amount: 200)])]),
                             on: "2026-12-22", at: .dinner)
        vault.meals.list = GroceryList(items: [
            GroceryItem(id: id(13), name: "Mince", amount: GroceryAmount(grams: 500), brand: "Sample Farm", reasons: [.meal(day: "2026-12-22", slot: .dinner, dish: "Cottage pie")], fromPlan: true, addedAt: day),
            GroceryItem(id: id(14), name: "Loo roll", reasons: [.added(by: "Sam"), .outside(list: "Shopping")], ticked: true, addedAt: day),
        ])
        vault.meals.cupboard = ["salt", "oil"]
        vault.meals.shops = ShopRules(shops: [.tesco, .asda], rules: [ShopRule(id: id(15), subject: .item, value: "oat milk", shops: [.tesco, .asda], cheapest: true)])
        vault.meals.prices = [PriceSeen(itemKey: "oat milk", shop: .tesco, pence: 180, unitPence: 18, seenAt: day)]
        vault.meals.tracking.set(PersonTracking(picks: [.variety, .protein], sources: [.iron], targets: ["protein": TrackTarget(kind: .atLeast, amount: 60)]), for: vault.profiles.people[0])
        vault.meals.portions = PortionSizes(sizes: [pip: 0.6, robin: 1])
        vault.meals.thisPerson = robin
        vault.meals.outsideLists = [OutsideList(kind: .reminders, listID: "list-1", name: "Shopping", access: .bothWays, links: ["out-1": id(13)])]
        vault.meals.priceChecks = PriceCheckSettings(on: true, weekday: 5, lastChecked: day)
        vault.meals.eaten = [id(10)]
        vault.meals.labels = [FoodLabel(barcode: "5000000000000", name: "Oat drink", brand: "Sample", quantity: "1 l",
                                        figures: LabelFigures(kcal: 46, protein: 1, fat: 1.5, salt: 0.1), allergens: [.cereals], traces: [.treeNuts], standsFor: "oat milk", seenAt: day)]
        vault.keptPlace = KeptPlaceTests.place
        vault.keptThread = KeptThreadTests.thread
        vault.hiddenCalendars = HiddenCalendars(hidden: ["cal-8": "cal-9"], shownAgain: ["cal-7"], toTell: ["cal-8"])

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(vault)
        #expect(try JSONDecoder().decode(Vault.self, from: data).profiles == vault.profiles)
        let text = data.base64EncodedString()
        var index = text.startIndex, line = 0
        while index < text.endIndex {
            let end = text.index(index, offsetBy: 400, limitedBy: text.endIndex) ?? text.endIndex
            print("PHONEVAULT \(String(format: "%03d", line)) \(text[index..<end])")
            index = end
            line += 1
        }
    }
}
