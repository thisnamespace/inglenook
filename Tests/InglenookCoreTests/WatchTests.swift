import Foundation
import Testing
@testable import InglenookCore

/// Inglenook on Apple Watch: what may go there at each level, what the phone does with what comes back, and what the
/// watch holds. Invented family (rule 7). Tuesday 8 December, with a clash for Ella.
@Suite("Apple Watch")
struct WatchTests {
    static let utc = DockedBoardTests.utc
    static func date(_ text: String) -> Date { DockedBoardTests.date(text) }
    static let now = DockedBoardTests.now

    /// Everything someone might see in a page, however it is held.
    static func text(_ page: WatchPage) -> String {
        String(decoding: WatchTalk.encode(page) ?? Data(), as: UTF8.self)
    }

    static func settings(_ level: BriefingLevel, choices: WatchChoices = .standard) -> LockScreenSettings {
        var outside = DockedBoardTests.settings(level)
        guard level != .off else { return outside }
        outside.watch = LockScreenWatch(choices)
        let swimming = DockedBoardTests.events[0]
        outside.leaveBy = LeaveByPlanner.lockScreenCopy(events: [swimming], times: [swimming.id: date("2026-12-08T16:40:00Z")], level: level)
        return outside
    }

    static let list: GroceryList = {
        var list = GroceryList()
        list.add("Loo roll", reason: .added(by: "Sam"), at: date("2026-12-07T09:00:00Z"))
        list.add("Carrots", reason: .added(by: "Ella"), at: date("2026-12-07T09:01:00Z"))
        list.add("Bread", reason: .ask, at: date("2026-12-07T09:02:00Z"))
        let bread = list.items[2].id
        list.tick(bread)
        return list
    }()

    static func page(_ level: BriefingLevel, on: Bool = true, choices: WatchChoices = .standard, events: [FamilyEvent]? = DockedBoardTests.events,
                     ledger: [CheckInLedger.Line] = [], shopping: GroceryList? = WatchTests.list, last: WatchPage? = nil,
                     at now: Date = WatchTests.now) -> WatchPage {
        WatchRules.page(on: on, settings: settings(level, choices: choices), events: events, ledger: ledger, shopping: shopping, last: last,
                        now: now, calendar: utc)
    }

    // MARK: What may go

    @Test func aFreshInstallSendsNothingAndKeepsNothingForIt() {
        let fresh = Vault.fresh
        #expect(!fresh.watchOn && fresh.lockScreenWatch == nil && fresh.lockScreenSettings.watch == nil)
        #expect(!fresh.app.watch.shopping && !fresh.app.watch.speaks)
        let manifest = ConnectorManifest.manifest(for: .watch)
        #expect(manifest.hosts.isEmpty && !manifest.userSuppliedHost)
        #expect(manifest.maxCloudVisibility == .none && manifest.ownKeyMaxCloudVisibility == .none)
    }

    @Test func atTitlesTimesAndNamesItShowsWhatTheWidgetDoes() throws {
        let page = Self.page(.details)
        let glance = try #require(page.glances.first)
        #expect(glance.weekday == "Tuesday" && glance.day == "8" && !glance.tomorrow)
        #expect(glance.rows.map(\.title) == ["Swimming", "Piano"])
        #expect(glance.rows.first?.who == "Ella")
        #expect(glance.rows.first?.leave == "Leave by 16:40")
        #expect(glance.rows.first?.clashes == true)
        #expect(glance.line.hasSuffix("1 clash"))
        #expect(glance.leave == nil)
        #expect(glance.soon == Self.date("2026-12-08T16:40:00Z"))
        #expect(page.checkIns.map(\.checkIn) == ["fed", "later"])
        #expect(page.checkIns.first?.title == "Have you fed the fish?")
        #expect(page.empty == nil && page.expires == Self.date("2026-12-10T00:00:00Z"))
    }

    /// Counts only: no title, no name, no question, and nothing that says whose.
    @Test func belowTitlesNoTitleOrNameGoes() throws {
        var choices = WatchChoices()
        choices.shopping = true
        choices.speaks = true
        let page = Self.page(.summary, choices: choices)
        let glance = try #require(page.glances.first)
        #expect(glance.line.contains("events") && glance.note == "Next at 17:00")
        #expect(glance.leave == "Leave by 16:40")
        let rows = page.glances.flatMap(\.rows)
        #expect(rows.isEmpty)
        #expect(page.shopping == nil)
        let titles = page.checkIns.compactMap(\.title)
        #expect(page.checkIns.count == 2 && titles.isEmpty)
        let text = Self.text(page)
        for word in ["Swimming", "Piano", "Dentist", "Football", "bracelet", "Ella", "Sam", "Percy", "fish", "Carrots", "Loo roll", "Cottage",
                     "Council", "Mill Lane", "Ottilie"] {
            #expect(!text.contains(word), "\(word) went at Counts only")
        }
    }

    @Test func withTheBriefingOffOrTheWatchOffThePageIsEmpty() {
        let off = Self.page(.off), away = Self.page(.details, on: false), unread = Self.page(.details, events: nil)
        #expect(off.empty == .briefingOff && away.empty == .switchedOff && unread.empty == .noCalendar)
        for page in [off, away, unread] {
            #expect(page.glances.isEmpty && page.checkIns.isEmpty && page.shopping == nil)
        }
        for reason in WatchPage.Empty.allCases { #expect(!reason.line.isEmpty) }
    }

    /// Only me, places, notes, whose calendar, money, meals and bills: none has a way in, at the fullest level.
    @Test func whatNeverGoesOutsideNeverGoesToTheWatch() throws {
        var events = DockedBoardTests.events
        events.append(DockedBoardTests.event("m", "Pay Gran £250 back", "2026-12-08T20:00:00Z", "2026-12-08T20:30:00Z", person: "Sam", calendar: "sam"))
        events.append(DockedBoardTests.event("s", "Your verification code is 551204", "2026-12-08T21:00:00Z", "2026-12-08T21:30:00Z", person: "Sam", calendar: "sam"))
        var choices = WatchChoices()
        choices.shopping = true
        let page = Self.page(.details, choices: choices, events: events)
        let text = Self.text(page)
        #expect(text.contains("Swimming"))
        for word in ["bracelet", "Mill Lane", "bell twice", "Ottilie", "£", "Council", "Cottage", "supper"] {
            #expect(!text.contains(word), "\(word) went to the watch")
        }
        // Looked for in the titles alone: the dates and ids are numbers too.
        let titles = page.glances.flatMap(\.rows).map(\.title).joined(separator: " ")
        #expect(titles.contains("Pay Gran back") && !titles.contains("250") && !titles.contains("551204"))
        // The calendar's own ids stay on the phone.
        #expect(!text.contains("\"calendarID\"") && !text.contains("\"private\""))
    }

    /// The whole of what a page can hold, so nothing new goes without this list being changed.
    @Test func aPageHasNoPlaceForAnythingElse() throws {
        var choices = WatchChoices()
        choices.shopping = true
        let page = Self.page(.details, choices: choices)
        let data = try #require(WatchTalk.encode(page))
        let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(Set(json.keys).isSubset(of: ["version", "made", "expires", "empty", "glances", "checkIns", "shopping", "shoppingRead"]))
        let glance = try #require((json["glances"] as? [[String: Any]])?.first)
        #expect(Set(glance.keys).isSubset(of: ["from", "weekday", "day", "tomorrow", "line", "events", "note", "leave", "soon", "rows", "more"]))
        let row = try #require((glance["rows"] as? [[String: Any]])?.first)
        #expect(Set(row.keys).isSubset(of: ["time", "title", "who", "leave", "clashes"]))
        let item = try #require((json["shopping"] as? [[String: Any]])?.first)
        #expect(Set(item.keys) == ["id", "name"])
        let checkIn = try #require((json["checkIns"] as? [[String: Any]])?.first)
        #expect(Set(checkIn.keys).isSubset(of: ["checkIn", "day", "from", "title"]))
        // Told apart from the vault's own things: the page is made from the outside file, the calendar and the list alone.
        let source = try OutsideClearingSourceTests.source("Shared/Model/WatchLink.swift")
        for word in ["vault.gifts", "vault.firsts", "vault.visitors", "healthPlan", "moneyMonths", "vault.collections", "exchanges"] {
            #expect(!source.contains(word), "WatchLink.swift reads \(word)")
        }
    }

    @Test func theShoppingListNeedsItsSwitchAndTheFullestLevel() {
        var choices = WatchChoices()
        #expect(Self.page(.details, choices: choices).shopping == nil)
        choices.shopping = true
        #expect(Self.page(.summary, choices: choices).shopping == nil)
        // By aisle, with what is bought left out.
        #expect(Self.page(.details, choices: choices).shopping?.map(\.name) == ["Carrots", "Loo roll"])
    }

    /// While Inglenook is locked the list can't be read, so the watch keeps the one it has, for two days at most.
    @Test func whileLockedTheLastShoppingListIsCarriedOn() {
        var choices = WatchChoices()
        choices.shopping = true
        let first = Self.page(.details, choices: choices)
        let later = Self.page(.details, choices: choices, shopping: nil, last: first, at: Self.now.addingTimeInterval(3600))
        #expect(later.shopping == first.shopping && later.shoppingRead == Self.now)
        #expect(Self.page(.details, shopping: nil, last: first).shopping == nil)
        var old = first
        old.shoppingRead = Self.now.addingTimeInterval(-3 * 24 * 3600)
        #expect(Self.page(.details, choices: choices, shopping: nil, last: old).shopping == nil)
        #expect(Self.page(.details, choices: choices, shopping: nil).shopping == nil)
    }

    @Test func whatIsOnlyMeOnTheListStaysOnThePhone() throws {
        var vault = Vault.fresh
        vault.meals.list = Self.list
        #expect(vault.shoppingForWatch == Self.list)
        vault.onlyMe.set(OnlyMeMark(kind: .listItem, itemID: Self.list.items[0].id.uuidString))
        var choices = WatchChoices()
        choices.shopping = true
        let page = Self.page(.details, choices: choices, shopping: vault.shoppingForWatch)
        #expect(page.shopping?.map(\.name) == ["Carrots"])
    }

    /// Off goes to the watch at once, and so does either choice switched off.
    @Test func aChoiceSwitchedOffShowsLess() {
        let both = WatchChoices(shopping: true, speaks: true)
        #expect(WatchChoices(speaks: true).isLess(than: both) && WatchChoices(shopping: true).isLess(than: both))
        #expect(!both.isLess(than: both) && !both.isLess(than: .standard) && !WatchChoices.standard.isLess(than: .standard))
    }

    @Test func theDayMovesOnByItselfUntilThePageRunsOut() throws {
        let page = Self.page(.details)
        let starts = page.glances.map(\.from)
        #expect(starts == starts.sorted() && starts.first == Self.now)
        var shelf = WatchShelf()
        shelf.take(page, now: Self.now)
        // Too late to leave by 16:40, swimming under way, then both over and tomorrow ahead.
        #expect(shelf.glance(now: Self.date("2026-12-08T16:42:00Z"))?.rows.first?.leave == nil)
        #expect(shelf.glance(now: Self.date("2026-12-08T17:10:00Z"))?.note == "Now until 18:00")
        let evening = try #require(shelf.glance(now: Self.date("2026-12-08T21:00:00Z")))
        #expect(evening.tomorrow && evening.rows.map(\.title) == ["Football"])
        let next = try #require(shelf.glance(now: Self.date("2026-12-09T08:00:00Z")))
        #expect(next.weekday == "Wednesday" && !next.tomorrow && next.rows.map(\.title) == ["Football"])
        #expect(shelf.glance(now: page.expires) == nil)
        #expect(shelf.message(now: page.expires) != nil)
        let ran = shelf.dropIfExpired(now: page.expires)
        #expect(ran && shelf == WatchShelf())
        // watchOS hands the last page over again at each launch.
        let again = shelf.take(page, now: page.expires)
        #expect(!again && shelf == WatchShelf())
    }

    /// A very full day is cut short, and the page runs out where it was cut.
    @Test func aBusyDayStaysSmallEnoughToSend() throws {
        let start = Self.date("2026-12-08T17:00:00Z")
        let events = (0..<60).map { index -> FamilyEvent in
            let from = start.addingTimeInterval(Double(index) * 600)
            return FamilyEvent(id: "e\(index)", title: String(repeating: "Long title ", count: 20), start: from, end: from.addingTimeInterval(300),
                               calendarID: "sam", person: "Sam")
        }
        let page = Self.page(.details, events: events)
        #expect(page.glances.count == 32 && page.glances[0].rows.count == 5 && page.glances[0].more > 0)
        let last = try #require(page.glances.last)
        #expect(page.expires > last.from && page.expires < Self.date("2026-12-10T00:00:00Z"))
        // `sendMessageData` takes 65,536 bytes.
        let size = try #require(WatchTalk.encode(page)).count
        #expect(size < 60_000)
    }

    @Test func aCheckInDoneOnThePhoneIsLeftOut() {
        let line = CheckInLedger.Line(checkIn: "fed", day: "2026-12-08", at: Self.now)
        #expect(Self.page(.details, ledger: [line]).checkIns.map(\.checkIn) == ["later"])
    }

    @Test func aPageThatSaysTheSameIsntSentAgain() {
        let one = Self.page(.details), again = Self.page(.details, at: Self.now.addingTimeInterval(30))
        #expect(again.says(sameAs: one))
        #expect(!Self.page(.summary).says(sameAs: one))
        #expect(!Self.page(.details, on: false).says(sameAs: one))
        #expect(!one.says(sameAs: nil))
    }

    // MARK: What the watch holds

    @Test func anEmptyPageLeavesNothingOnTheWatch() {
        var choices = WatchChoices()
        choices.shopping = true
        var shelf = WatchShelf()
        shelf.take(Self.page(.details, choices: choices), now: Self.now)
        if let item = shelf.shopping(now: Self.now)?.first { shelf.toggle(item, at: Self.now) }
        #expect(!shelf.marks.isEmpty)
        let off = Self.page(.off, at: Self.now.addingTimeInterval(5))
        shelf.take(off, now: Self.now.addingTimeInterval(5))
        #expect(shelf.marks.isEmpty && shelf.shopping(now: Self.now) == nil && shelf.glance(now: Self.now) == nil)
        #expect(shelf.message(now: Self.now) == WatchPage.Empty.briefingOff.line)
        // The older page arriving late doesn't bring it back.
        let late = shelf.take(Self.page(.details), now: Self.now.addingTimeInterval(6))
        #expect(!late && shelf.glance(now: Self.now) == nil)
    }

    @Test func aPageFromANewerPhoneIsNotGuessedAt() {
        var page = Self.page(.details)
        page.version = WatchPage.current + 1
        var shelf = WatchShelf()
        shelf.take(page, now: Self.now)
        #expect(shelf.page == nil && shelf.message(now: Self.now) != nil)
    }

    @Test func doneHidesACheckInUntilThePhoneSaysOtherwise() throws {
        var shelf = WatchShelf()
        shelf.take(Self.page(.details), now: Self.now)
        // "later" hasn't asked yet.
        let asking = shelf.checkIns(now: Self.now, calendar: Self.utc)
        #expect(asking.map(\.checkIn) == ["fed"])
        shelf.finish(try #require(asking.first), at: Self.now)
        #expect(shelf.checkIns(now: Self.now, calendar: Self.utc).isEmpty)
        // A page made before the phone wrote it down doesn't bring it back at once, but a lasting one does.
        let soon = Self.now.addingTimeInterval(60), later = Self.now.addingTimeInterval(20 * 60)
        shelf.take(Self.page(.details, at: soon), now: soon)
        #expect(shelf.checkIns(now: soon, calendar: Self.utc).isEmpty)
        shelf.take(Self.page(.details, at: later), now: later)
        #expect(shelf.checkIns(now: later, calendar: Self.utc).count == 1)
    }

    @Test func aTickWaitsUntilThePhoneTakesItIn() throws {
        var choices = WatchChoices()
        choices.shopping = true
        var shelf = WatchShelf()
        shelf.take(Self.page(.details, choices: choices), now: Self.now)
        let carrots = try #require(shelf.shopping(now: Self.now)?.first)
        shelf.toggle(carrots, at: Self.now)
        #expect(shelf.isTicked(carrots))
        shelf.toggle(carrots, at: Self.now)
        #expect(shelf.marks.ticks.isEmpty)
        shelf.toggle(carrots, at: Self.now)

        var list = Self.list
        for id in WatchRules.ticked(shelf.marks.ticks, in: list, choices: choices) { list.tick(id) }
        let after = Self.now.addingTimeInterval(10)
        shelf.take(Self.page(.details, choices: choices, shopping: list, at: after), now: after)
        #expect(shelf.marks.ticks.isEmpty)
        #expect(shelf.shopping(now: after)?.map(\.name) == ["Loo roll"])
        // Ids and times, never a word.
        shelf.toggle(try #require(shelf.shopping(now: after)?.first), at: after)
        let marks = String(decoding: try #require(WatchTalk.encode(shelf.marks)), as: UTF8.self)
        #expect(!marks.contains("Loo"))
    }

    @Test func complicationsChangeWithTheDay() {
        var shelf = WatchShelf()
        #expect(shelf.changes(from: Self.now) == [Self.now])
        shelf.take(Self.page(.details), now: Self.now)
        let moments = shelf.changes(from: Self.now)
        #expect(moments.first == Self.now && moments == moments.sorted())
        #expect(moments.contains(Self.date("2026-12-08T20:00:00Z")) && moments.last == Self.date("2026-12-10T00:00:00Z"))
        #expect(shelf.eventTimes(from: Self.now).first?.end == Self.date("2026-12-08T16:40:00Z"))
        #expect(shelf.checkInTimes(from: Self.now).count == 2)
    }

    // MARK: What comes back

    @Test func doneIsWrittenOnlyForACheckInOutsideTheLockOnItsDay() {
        let settings = Self.settings(.details)
        func may(_ id: String, _ day: String, at: Date = Self.now, _ settings: LockScreenSettings) -> Bool {
            WatchRules.mayTick(checkIn: id, day: day, at: at, settings: settings, now: Self.now, calendar: Self.utc)
        }
        #expect(may("fed", "2026-12-08", settings))
        #expect(may("fed", "2026-12-08", Self.settings(.summary)))
        #expect(!may("fed", "2026-12-08", Self.settings(.off)))
        #expect(!may("nobody", "2026-12-08", settings))
        #expect(!may("fed", "2026-12-07", settings))
        #expect(!may("fed", "2026-12-08", at: Self.now.addingTimeInterval(3600), settings))
        var off = settings
        off.watch = nil
        #expect(!may("fed", "2026-12-08", off))
    }

    @Test func onlyThingsStillToBuyAreTicked() {
        var choices = WatchChoices()
        choices.shopping = true
        let list = Self.list
        let ticks = list.items.map { WatchTick(item: $0.id.uuidString, at: Self.now) }
            + [WatchTick(item: "not an id", at: Self.now), WatchTick(item: UUID().uuidString, at: Self.now)]
        #expect(WatchRules.ticked(ticks, in: list, choices: choices) == [list.items[0].id, list.items[1].id])
        #expect(WatchRules.ticked(ticks, in: list, choices: .standard).isEmpty)
        // Added after the tap: a different thing.
        let early = [WatchTick(item: list.items[0].id.uuidString, at: Self.date("2026-12-01T09:00:00Z"))]
        #expect(WatchRules.ticked(early, in: list, choices: choices).isEmpty)
    }

    @Test func wordsNeverWaitInAQueue() {
        #expect(!WatchAsk.question("What's on today?").mayWait && !WatchAsk.keep("Sam needs boots").mayWait)
        #expect(!WatchAsk.page.mayWait && !WatchAsk.press(.later, checkIn: "fed", day: "2026-12-08", at: Self.now).mayWait)
        #expect(WatchAsk.done(checkIn: "fed", day: "2026-12-08", at: Self.now).mayWait && WatchAsk.ticks([]).mayWait)
        #expect(WatchRules.said("  \n ") == nil)
        #expect(WatchRules.said("Sam needs\nboots ") == "Sam needs boots")
        #expect(WatchRules.said(String(repeating: "a", count: 900))?.count == WatchAsk.mostCharacters)
    }

    @Test func messagesComeBackAsTheyWent() throws {
        let asks: [WatchAsk] = [.page, .done(checkIn: "fed", day: "2026-12-08", at: Self.now), .press(.skip, checkIn: "fed", day: "2026-12-08", at: Self.now),
                                .ticks([WatchTick(item: "x", at: Self.now)]), .question("What's on?"), .keep("Boots")]
        for ask in asks {
            let data = try #require(WatchTalk.encode(ask))
            let back = WatchTalk.decode(WatchAsk.self, from: data)
            #expect(back == ask)
        }
        let reply = WatchReply(words: "Nothing today.", aloud: true, page: Self.page(.details))
        let sent = try #require(WatchTalk.encode(reply))
        #expect(WatchTalk.decode(WatchReply.self, from: sent) == reply)
        #expect(WatchTalk.decode(WatchAsk.self, from: Data("{}".utf8)) == nil)
    }

    // MARK: Questions

    static func ask(_ text: String, _ settings: LockScreenSettings, unlocked: Bool = true) -> DiaryQuestion? {
        WatchRules.question(text, settings: settings, phoneUnlocked: unlocked, now: now, calendar: utc)
    }

    @Test func theWatchIsToldOnlyWhatsOnAndOnlyWhileThePhoneIsUnlocked() throws {
        let settings = Self.settings(.details)
        let question = try #require(Self.ask("What's on today?", settings))
        #expect(Self.ask("What's on today?", settings, unlocked: false) == nil)
        #expect(Self.ask("What's on today?", Self.settings(.summary)) == nil)
        #expect(Self.ask("What's on today?", Self.settings(.off)) == nil)
        // Anything else waits on the phone, for the conversation there.
        for other in ["What can I get Gran for her birthday?", "How much have we spent this month?", "How many steps have I done?",
                      "What did Ella say first?", "What book are we on?"] {
            #expect(Self.ask(other, settings) == nil, "\(other)")
        }
        let words = WatchRules.words(question, events: DockedBoardTests.events, settings: settings, now: Self.now, calendar: Self.utc)
        #expect(words.contains("Swimming at 17:00") && !words.contains("bracelet") && !words.contains("Mill Lane"))
    }

    @Test func anAnswerLeavesOutWhatNeverGoesOutside() throws {
        let settings = Self.settings(.details)
        let tomorrow = try #require(Self.ask("What's on tomorrow?", settings))
        let words = WatchRules.words(tomorrow, events: DockedBoardTests.events, settings: settings, now: Self.now, calendar: Self.utc)
        #expect(words.contains("Football") && !words.contains("12") && !words.contains("£"))
        let toDo = try #require(Self.ask("What's left to do today?", settings))
        let left = WatchRules.words(toDo, reminders: DockedBoardTests.reminders, settings: settings, now: Self.now, calendar: Self.utc)
        #expect(left.contains("Feed the fish") && !left.contains("telescope"))
        var closed = settings
        closed.remindersReadable = false
        #expect(Self.ask("What's left to do today?", closed) == nil)
    }

    // MARK: Kept, and the Sent log

    @Test func anOlderVaultAndFileOpenWithTheWatchOff() throws {
        var vault = Vault.fresh
        vault.policy.set(Grant(access: .read), for: .calendar)
        vault.briefing = BriefingSettings(level: .details)
        vault.policy.set(Grant(access: .readWrite), for: .watch)
        vault.app.watch = WatchChoices(shopping: true, speaks: true)
        vault.app.watch.mayHoldPage = true
        // Capped: there is nothing to write there.
        #expect(vault.policy.grant(for: .watch).access == .read && vault.watchOn)
        #expect(vault.lockScreenWatch == LockScreenWatch(vault.app.watch))
        let back = try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault))
        #expect(back.app.watch == vault.app.watch && back.watchOn)

        var json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(vault.app)) as? [String: Any])
        json["watch"] = nil
        let missing = try JSONDecoder().decode(AppSettings.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(missing.watch == .standard)
        json["watch"] = ["shopping": true]
        let earlier = try JSONDecoder().decode(AppSettings.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(earlier.watch == WatchChoices(shopping: true))
        json["watch"] = "later"
        let unread = try JSONDecoder().decode(AppSettings.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(unread.watch == .standard)

        // Another phone starts with its own off, and a copy restored here doesn't change this one's.
        let other = vault.forAnotherDevice()
        #expect(!other.watchOn && other.app.watch == .standard)
        let restored = vault.restoring(.fresh)
        #expect(restored.watchOn && restored.app.watch == vault.app.watch)
        #expect(!Vault.fresh.restoring(vault).watchOn)

        var outside = vault.lockScreenSettings
        outside.watch = vault.lockScreenWatch
        let file = try JSONEncoder().encode(outside)
        let same = try JSONDecoder().decode(LockScreenSettings.self, from: file)
        #expect(same.watch == outside.watch)
        var older = try #require(try JSONSerialization.jsonObject(with: file) as? [String: Any])
        older["watch"] = nil
        let old = try JSONDecoder().decode(LockScreenSettings.self, from: JSONSerialization.data(withJSONObject: older))
        #expect(old.watch == nil)
    }

    @Test func eachDaysSendsAreOneLineInTheSentLog() throws {
        var held = LockScreenWatch(.standard)
        held.noteSend(at: Self.date("2026-12-08T09:00:00Z"), calendar: Self.utc)
        held.noteSend(at: Self.date("2026-12-08T10:00:00Z"), calendar: Self.utc)
        held.noteSend(at: Self.date("2026-12-09T09:00:00Z"), calendar: Self.utc)
        #expect(held.sends.map(\.count) == [2, 1])

        var vault = Vault.fresh
        vault.recordWatchSends(held.sends, calendar: Self.utc)
        // Handed over again, as when Inglenook stopped before the file was cleared.
        vault.recordWatchSends(held.sends, calendar: Self.utc)
        vault.recordWatchSend(at: Self.date("2026-12-09T12:00:00Z"), calendar: Self.utc)
        #expect(vault.ledger.count == 2)
        #expect(vault.ledger.map(\.sends).sorted() == [2, 2])
        let line = try #require(vault.ledger.first)
        #expect(line.host == "Your Apple Watch" && line.sources == [.calendar, .checkIns])
        #expect(SendLog.outcomeText(line) == "Handed to your watch")

        for day in 0..<40 { held.noteSend(at: Self.date("2026-12-10T09:00:00Z").addingTimeInterval(Double(day) * 86_400), calendar: Self.utc) }
        #expect(held.sends.count == 14)
        #expect(held.sends.reduce(0) { $0 + $1.count } == 43)
    }
}

/// The watch's own code and the phone's side of it, read as text, since neither can be built here.
@Suite("Apple Watch, in the source")
struct WatchSourceTests {
    static let folders = ["Watch", "WatchWidget", "Sources/InglenookCore/Watch"]

    /// Rule 10: the watch has no vault, no key, no brain and no way onto a network.
    @Test func theWatchReachesNoVaultKeysBrainOrNetwork() throws {
        var files = try RepositoryRulesTests.swiftFiles(in: ["Watch", "WatchWidget"])
        #expect(files.count >= 5)
        files += try RepositoryRulesTests.swiftFiles(in: ["Sources/InglenookCore/Watch"]).filter { !$0.path.hasSuffix("WatchRules.swift") }
        let forbidden = ["import InglenookCore", "VaultStore", "KeyVault", "Vault.", "Keychain", "SecItem", "URLSession", "GuardedHTTP",
                         "BrainSettings", "LockScreenSettings.", "EventKit", "HealthKit", "UNNotificationRequest("]
        for file in files {
            for word in forbidden { #expect(!file.source.contains(word), "\(file.path) mentions \(word) (rule 10)") }
        }
        for name in ["WatchPage.swift", "WatchTalk.swift"] {
            let source = try OutsideClearingSourceTests.source("Sources/InglenookCore/Watch/" + name)
            let imports = source.split(separator: "\n").filter { $0.hasPrefix("import ") }
            #expect(imports == ["import Foundation"], "\(name) is built into the watch, so Foundation alone")
        }
    }

    /// Its own scheme builds it, and it goes into the iPhone app only once the line is switched on.
    @Test func theWatchCantBreakTheIPhoneBuild() throws {
        let project = try OutsideClearingSourceTests.source("project.yml")
        #expect(project.contains("com.thisnamespace.inglenook.watchkitapp"))
        #expect(project.contains("WKCompanionAppBundleIdentifier: com.thisnamespace.inglenook"))
        let phone = try #require(project.range(of: "  Inglenook:\n    type: application"))
        let widget = try #require(project.range(of: "\n  InglenookWidget:\n"))
        let lines = project[phone.upperBound..<widget.lowerBound].split(separator: "\n").filter { $0.contains("- target: InglenookWatch") }
        #expect(lines.count == 1, "one line embeds the watch app in the iPhone app")
        let start = try #require(project.range(of: "\nschemes:\n"))
        let schemes = project[start.upperBound...]
        let iPhone = try #require(schemes.range(of: "  Inglenook:\n")), mac = try #require(schemes.range(of: "  InglenookMac:\n"))
        #expect(!schemes[iPhone.upperBound..<mac.lowerBound].contains("InglenookWatch"))
    }

    @Test func theComplicationsCantBeReadWhileTheWatchIsLocked() throws {
        let project = try OutsideClearingSourceTests.source("project.yml")
        let start = try #require(project.range(of: "\n  InglenookWatchWidget:\n"))
        #expect(project[start.upperBound...].contains("com.apple.developer.default-data-protection: NSFileProtectionCompleteUnlessOpen"))
        let shelf = try OutsideClearingSourceTests.source("Watch/ShelfStore.swift")
        #expect(shelf.contains(".completeFileProtectionUnlessOpen"))
        for file in try RepositoryRulesTests.swiftFiles(in: ["Watch", "WatchWidget"]) where file.source.contains(".title") {
            #expect(file.source.contains(".privacySensitive()") || file.path.hasSuffix("ShelfStore.swift"), "\(file.path) shows a title unmarked")
        }
    }

    /// Lowering the level, switching off and Erase each reach the watch, and nothing goes until it is on.
    @Test func thePhoneClearsTheWatchAndStartsOnlyWhenOn() throws {
        let model = try OutsideClearingSourceTests.source(OutsideClearingSourceTests.model)
        let update = try #require(OutsideClearingSourceTests.body(of: "func update(_ change: (inout Vault) -> Void)", in: model))
        #expect(update.contains("watchChanged()"))
        let clear = try #require(OutsideClearingSourceTests.body(of: "private func clearOutsideNow()", in: model))
        #expect(clear.contains("WatchLink.shared.clear()"))
        let app = try OutsideClearingSourceTests.source("Shared/Model/AppModel+Watch.swift")
        #expect(app.contains("OutsideLevelChange(from: link.level, to: level).lowered"))
        let link = try OutsideClearingSourceTests.source("Shared/Model/WatchLink.swift")
        #expect(link.hasPrefix("#if os(iOS)"))
        #expect(link.contains("guard LockScreenStore.load().watch != nil else { return }"))
        // One place sends a page, and each is counted.
        #expect(link.components(separatedBy: "updateApplicationContext(").count == 2)
        // Words go to the conversation or to Capture's sealed inbox, and nowhere else.
        #expect(link.contains("WatchRules.question(") && link.contains("QuietInboxFolder(root:"))
        #expect(!link.contains("model.say(") && !link.contains("model?.say("))
    }

    /// The buttons watchOS hands to the watch app are the phone's own.
    @Test func theButtonsAreThePhones() throws {
        let scheduler = try OutsideClearingSourceTests.source("Shared/Model/CheckInScheduler.swift")
        for button in WatchButton.allCases {
            #expect(scheduler.contains("case \(button.rawValue) = \"\(button.action)\""))
            #expect(WatchButton(action: button.action) == button)
        }
        #expect(WatchButton(action: "inglenook.checkin.tick") == nil)
    }
}
