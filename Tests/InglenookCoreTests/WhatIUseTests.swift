import Foundation
import Testing
@testable import InglenookCore

// What a person has a hand with: the choices, the short set-up that makes them, and asking for one in words. Every name
// is invented (rule 7).

@Suite("What I use")
struct WhatIUseTests {
    private func reopened(_ use: WhatIUse) throws -> WhatIUse { try JSONDecoder().decode(WhatIUse.self, from: JSONEncoder().encode(use)) }
    private func policy(on: [ConnectorID] = []) -> AccessPolicy {
        var policy = AccessPolicy()
        for id in on { policy.set(Grant(access: .read), for: id) }
        return policy
    }

    // MARK: What shows

    @Test("Until something is chosen everything shows, as it did before there was a choice")
    func everything() {
        let use = WhatIUse.everything
        #expect(use.chosen == nil && use.putAway.isEmpty && use.isOffered && use.listings.isEmpty)
        for area in HelpArea.allCases { #expect(use.uses(area)) }
        for part in HomePart.allCases { #expect(use.uses(anyOf: part.areas)) }
    }

    @Test("The row and the question agree on how much is in use")
    func howMuch() {
        #expect(WhatIUse.inUse(nil) == "Everything" && WhatIUse.inUse(Set(HelpArea.allCases)) == "Everything")
        #expect(WhatIUse.inUse([.meals, .days]) == "2 of 8")
        #expect(WhatIUse.choosingDetail(chosen: nil).hasPrefix("Everything shows until you choose."))
        #expect(!WhatIUse.choosingDetail(chosen: [.meals]).contains("Everything"))
    }

    @Test("There are eight choices at most, each in plain words")
    func choices() {
        #expect(HelpArea.allCases.count == 8)
        for area in HelpArea.allCases {
            #expect(!area.title.isEmpty && area.line.count < 70 && !area.line.contains("\u{2014}"))
        }
        #expect(HelpArea.list([.house, .meals, .money]) == "Meals and shopping, the house and money")
        #expect(HelpArea.list([.daysOut]) == "Days out")
    }

    @Test("Something for two things shows with either, and something for none always does")
    func either() {
        let use = WhatIUse([.house])
        #expect(use.uses(anyOf: HomePart.chores.areas) && use.uses(anyOf: HomePart.visitors.areas))
        #expect(!use.uses(anyOf: HomePart.meals.areas) && !use.uses(anyOf: HomeAside.gifts.areas))
        #expect(use.uses(anyOf: HomeAside.timer.areas) && use.uses(anyOf: HomeAside.mailDates.areas))
        #expect(use.putAway.count == 7 && !use.isOffered)
    }

    @Test("Every part of home belongs to something that can be chosen, so none is lost for good")
    func everyPart() {
        for part in HomePart.allCases { #expect(!part.areas.isEmpty, "\(part)") }
        for feature in HouseFeature.allCases { #expect(feature.areas == HomePart(feature).areas) }
    }

    // MARK: The short set-up

    @Test("The first time, one list of everything follows the choices, and what is on it is answered together")
    func oneList() {
        var use = WhatIUse()
        use.begin()
        for area in [HelpArea.days, .meals, .money, .remembering] { use.tick(area, true) }
        #expect(use.page(policy()) == .choose)
        use.confirm()
        #expect(use.page(policy()) == .connect)
        let list = use.toList(policy())
        #expect(list == ConnectionRun.offered)
        #expect(use.toAsk(policy()) == [.calendar, .reminders])
        // Ticked or left, it is all answered by going past it.
        use.answered(list: list)
        #expect(use.page(policy(on: [.calendar])) == .done)
        #expect(use.leftOff(policy(on: [.calendar])) == [.reminders])
        use.finish()
        #expect(use.stage == nil && use.chosen == [.days, .meals, .money, .remembering])
    }

    @Test("One that is on already isn't on the list, and later the list is only what something new needs")
    func onlyWhatIsNeeded() {
        var use = WhatIUse()
        use.begin()
        use.tick(.house, true)
        use.confirm()
        #expect(!use.toList(policy(on: [.calendar, .weather])).contains(.calendar))
        #expect(use.page(policy(on: ConnectionRun.offered)) == .done)
        // Someone who had chosen before is shown what a new choice needs, and nothing else.
        use = WhatIUse([.house])
        use.begin()
        use.tick(.daysOut, true)
        use.confirm()
        #expect(use.toList(policy()) == [.daysOut] && use.page(policy()) == .connect)
        use = WhatIUse([.house])
        use.begin()
        use.tick(.meals, true)
        use.confirm()
        #expect(use.page(policy()) == .done)
        // Everything any choice needs is on the list, with a switch and a line of its own.
        for id in Set(HelpArea.allCases.flatMap(\.needs)) {
            #expect(ConnectionRun.offered.contains(id) && ConnectorManifest.manifest(for: id).isSwitchable)
        }
    }

    @Test("Left part-way it is kept, and picked up where it was")
    func pickedUp() throws {
        var use = WhatIUse()
        use.begin()
        use.tick(.meals, true)
        use.leave()
        use = try reopened(use)
        #expect(use.isPartWay(policy()) && !use.isOffered)
        #expect(use.ticks == [.meals])
        use.begin()
        #expect(use.ticks == [.meals])
        use.tick(.days, true)
        use.confirm()
        use.leave()
        use = try reopened(use)
        #expect(use.isPartWay(policy()))
        #expect(use.page(policy()) == .connect)
        #expect(use.chosen == [.days, .meals])
        // Locked part-way through the prompts: the list opens again on what is left.
        #expect(use.toList(policy(on: [.calendar])) == ConnectionRun.offered.filter { $0 != .calendar })
        // Everything went on meanwhile, in Settings.
        #expect(!use.isPartWay(policy(on: ConnectionRun.offered)))
    }

    @Test("Nothing ticked goes nowhere, and Skip leaves everything on show and isn't asked again")
    func skips() {
        var use = WhatIUse()
        use.begin()
        use.confirm()
        #expect(use.stage == .choosing && use.chosen == nil)
        use.skip()
        #expect(use.chosen == nil && !use.isOffered && !use.isPartWay(policy()))
    }

    @Test("Changed later, it starts from what is chosen, and closing it changes nothing")
    func changesLater() {
        var use = WhatIUse([.days, .house])
        use.begin()
        #expect(use.ticks == [.days, .house])
        use.tick(.house, false)
        use.leave()
        #expect(use.chosen == [.days, .house] && use.stage == nil)
        use.begin()
        use.tick(.house, false)
        use.tick(.money, true)
        use.confirm()
        #expect(use.chosen == [.days, .money])
        use.goBack()
        #expect(use.page(policy()) == .choose && use.ticks == [.days, .money])
        use.showEverything()
        #expect(use.chosen == nil && !use.isOffered)
    }

    // MARK: Kept

    @Test("An older vault opens with everything on show, and one that can't be read doesn't stop it opening")
    func olderVault() throws {
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(Vault.fresh)) as? [String: Any])
        json["whatIUse"] = nil
        func opened() throws -> Vault { try JSONDecoder().decode(Vault.self, from: JSONSerialization.data(withJSONObject: json)) }
        #expect(try opened().whatIUse == .everything)
        json["whatIUse"] = 3
        #expect(try opened().whatIUse == .everything)
        json["whatIUse"] = ["chosen": ["meals"], "ticked": 7]
        #expect(try opened().whatIUse.chosen == [.meals])
    }

    @Test("One from a newer version is still there when that version is back")
    func newer() throws {
        var use = try JSONDecoder().decode(WhatIUse.self, from: Data(#"{"chosen":["meals","garden"]}"#.utf8))
        #expect(use.chosen == [.meals])
        use.add(.money)
        use.remove(.meals)
        let kept = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(use)) as? [String: Any])
        #expect(kept["chosen"] as? [String] == ["money", "garden"])
    }

    @Test("It stays on this device")
    func thisDeviceOnly() {
        var vault = Vault.fresh
        vault.whatIUse = WhatIUse([.meals])
        #expect(vault.forAnotherDevice().whatIUse == .everything)
        #expect(vault.restoring(.fresh).whatIUse == vault.whatIUse)
        #expect(!OwnDeviceSection.allCases.map(\.rawValue).contains("whatIUse"))
        #expect(vault.whatIUse.listings == ["You chose: Meals and shopping"])
    }

    // MARK: In words

    @Test("Choices are heard in a sentence", arguments: [
        ("meals and the house", [HelpArea.meals, .house]), ("Um, the kids, days out and money please", [.children, .daysOut, .money]),
        ("give me a hand with my calendar and to-dos", [.days, .remembering]), ("everything except money", [.days, .meals, .house, .children, .daysOut, .myself, .remembering]),
        ("looking after myself", [.myself]), ("dinner, not days out", [.meals]), ("the weather in Sampleton", [])
    ] as [(String, [HelpArea])])
    func heard(_ words: String, _ areas: [HelpArea]) {
        #expect(HelpWords.choices(in: words).on == Set(areas), "\(words)")
    }

    @Test("Adding and leaving out are said plainly, and anything more is a question")
    func commands() {
        let use = WhatIUse([.days, .money])
        func read(_ words: String) -> HelpWords.Command? { HelpWords.command(words, using: use) }
        #expect(read("Change what I use") == .choose)
        #expect(read("What can you help with?") == .choose)
        #expect(read("I'd like a hand with meals and the house") == .add([.meals, .house]))
        #expect(read("Add the shopping to home, please") == .add([.meals]))
        #expect(read("I don't use money") == .remove([.money]))
        #expect(read("Take bills off home") == .remove([.money]))
        // What is there already, what isn't, and what only sounds like it.
        #expect(read("Add bills to home") == nil && read("Hide the meals from home") == nil)
        for words in ["Add milk", "Add shopping", "Put the bins out", "Give me a hand with Sam's homework", "Remove the dentist from home", "Take the kids to swimming",
                      "I want help with dinner for six on Saturday"] {
            #expect(read(words) == nil, "\(words)")
        }
        #expect(HelpWords.command("Add meals to home", using: .everything) == nil)
        #expect(HelpWords.command("I don't use money", using: .everything) == .remove([.money]))
    }

    @Test("Something out of sight is offered once when it is asked about")
    func offeredOnce() throws {
        var use = WhatIUse([.days])
        #expect(HelpWords.asked(about: "What's for dinner?", using: use) == .meals)
        #expect(HelpWords.asked(about: "What shall we eat tonight?", using: use) == .meals)
        #expect(HelpWords.asked(about: "Any clashes on Friday?", using: use) == nil)
        #expect(HelpWords.asked(about: "What bills are due for dinner?", using: use) == nil)
        #expect(HelpWords.asked(about: "What's for dinner?", using: .everything) == nil)
        let first = use.offers(.meals)
        use = try reopened(use)
        let second = use.offers(.meals), notHidden = use.offers(.days)
        #expect(first && !second && !notHidden)
        use.add(.meals)
        #expect(use.uses(.meals) && use.chosen == [.days, .meals])
    }

    @Test("Every offer and answer reads as a sentence")
    func words() {
        #expect(HelpWords.offer(.meals) == "Meals and shopping aren't on your Home. Shall I add them?")
        #expect(HelpWords.offer(.house) == "The house isn't on your Home. Shall I add it?")
        #expect(HelpWords.added([.money]) == "Money is on your Home now.")
        #expect(HelpWords.removed([.money, .house]).hasPrefix("The house and money are out of sight."))
    }

    @Test("The offer takes a yes in words")
    func yes() {
        let offer = SpokenOffer(.addToHome)
        #expect(OfferAnswer.read("yes please", to: offer, isOwnWords: true) == .yes([]))
        #expect(OfferAnswer.read("add them", to: offer, isOwnWords: true) == .yes([]))
        #expect(OfferAnswer.read("no thanks", to: offer, isOwnWords: true) == .no)
    }

    // MARK: Elsewhere

    @Test("Questions to start from are about what was chosen")
    func starters() {
        #expect(AskStarters.questions(policy: policy(), using: WhatIUse([.meals, .house])) == ["What shall we eat?", "When should I do the washing?"])
        let all = AskStarters.questions(policy: policy(on: [.calendar, .reminders, .daysOut]), using: WhatIUse(Set(HelpArea.allCases)))
        #expect(all.count == 4 && all.first == "What's on this week?")
        // With calendars on and the family's days not chosen, the week isn't suggested.
        #expect(!AskStarters.questions(policy: policy(on: [.calendar]), using: WhatIUse([.meals])).contains("What's on this week?"))
    }

    @Test("Every setting can be found by name and by what people call it")
    func findsSettings() {
        for place in SettingsPlace.allCases { #expect(SettingsPlace.find(place.title).contains(place), "\(place)") }
        #expect(SettingsPlace.find("").count == SettingsPlace.allCases.count)
        #expect(SettingsPlace.find("laun") == [.house])
        #expect(SettingsPlace.find("bills").first == .bills)
        #expect(SettingsPlace.find("zebra").isEmpty && SettingsPlace.sources(for: "zebra").isEmpty && SettingsPlace.sources(for: "").isEmpty)
        // A person's choice never hides the screens that say what is kept and sent.
        for place in [SettingsPlace.sentLog, .knows, .connections, .whatIUse, .people, .lock] { #expect(place.areas.isEmpty) }
    }

    @Test("Ordinary words find the setting they are for", arguments: [
        ("notifications", .briefing), ("notification", .briefing), ("alerts", .briefing), ("email", .emails), ("emails", .emails),
        ("trains", .ways), ("tube", .ways), ("backup", .backup), ("back up", .backup), ("new phone", .backup), ("devices", .backup),
        ("private chat", .privateChats), ("history", .pastConversations), ("invite", .people), ("partner", .people), ("kids", .people),
        ("alarm", .checkIns), ("tablets", .checkIns), ("keys", .brain), ("api key", .brain), ("budgets", .money), ("bank", .money),
        ("weight", .healthPlan), ("diet", .healthPlan), ("dark mode", .look), ("theme", .look), ("lock when you leave", .lock), ("passcode", .lock),
        ("face id", .lock), ("face id", .moneyLock), ("where I live", .people), ("postcode", .people), ("allergies", .people),
        ("how do I turn off notifications", .briefing), ("change my town", .people), ("read aloud", .voice), ("presents", .gifts),
        ("set up", .whatIUse), ("version", .about), ("cookery book", .recipes), ("card payments", .savePayments), ("privacy", .knows)
    ] as [(String, SettingsPlace)])
    func ordinaryWords(_ typed: String, _ place: SettingsPlace) {
        #expect(SettingsPlace.find(typed).contains(place), "\(typed)")
    }

    @Test("What people type for the pages and for what isn't a setting", arguments: [
        ("erase", .privacy), ("delete everything", .privacy), ("reset", .privacy), ("privacy", .privacy), ("keep conversations", .privacy),
        ("tips", .help), ("help", .help), ("lock now", .lock), ("private chat", .privateChats), ("private chats", .privateChats),
        ("the board", .screens), ("screens", .screens), ("kitchen screen", .screens), ("iPad", .screens), ("control centre", .screens),
        ("action button", .screens), ("eats elsewhere", .eatsElsewhere), ("alexa", .addByVoice), ("shared calendar", .calendars),
        ("whose calendar", .calendars), ("find a time", .findTime), ("share the day", .shareDay), ("crafts", .crafts), ("invite my wife", .people),
        ("spending", .spending), ("ai costs", .spending), ("tokens", .spending)
    ] as [(String, SettingsPlace)])
    func ordinaryWordsForPages(_ typed: String, _ place: SettingsPlace) {
        #expect(SettingsPlace.find(typed).contains(place), "\(typed)")
    }

    /// The page of that name comes before one that only has the word.
    @Test func aPageComesFirstByItsName() {
        #expect(SettingsPlace.find("private chat").first == .privateChats && !SettingsPlace.find("private chat").contains(.pastConversations))
        #expect(SettingsPlace.find("screens").first == .screens && SettingsPlace.find("privacy").first == .privacy)
        // A sheet has no page to push, so the search opens it over itself.
        #expect(SettingsPlace.allCases.filter { $0.isASheet } == [.whatIUse, .findTime, .shareDay])
    }

    @Test("A source in Connections is found the same way", arguments: [
        ("web", .webSearch), ("google", .gmail), ("email", .mail), ("news", .news), ("trains", .nationalRail), ("bus", .tflStatus), ("capture", .capture),
        ("school letter", .capture), ("invites", .invites), ("camera", .photos), ("barcode", .foodLabels), ("location", .travel), ("weather", .weather),
        ("hide a calendar", .calendar), ("find a time", .calendar), ("read a letter", .capture), ("smart lights", .homeAssistant), ("text", .messages), ("steps", .healthSteps), ("weight", .healthWeight)
    ] as [(String, ConnectorID)])
    func ordinaryWordsForSources(_ typed: String, _ id: ConnectorID) {
        #expect(SettingsPlace.sources(for: typed).contains(id), "\(typed)")
    }
}
