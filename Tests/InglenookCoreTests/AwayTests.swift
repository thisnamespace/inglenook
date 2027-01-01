#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif
import Foundation
@testable import InglenookCore
import Testing

/// What goes on while the person is away (Michael's decision, 30 Dec 2026). Everything here is invented.
@Suite struct AwayTests {
    static let now = Date(timeIntervalSince1970: 1_798_700_000)

    // MARK: Taking turns

    @Test func oneBrainIsAskedOneThingAtATime() {
        var queue = AwayQueue()
        let fix = AwayJob(kind: .collection, lane: "claude", now: Self.now), prices = AwayJob(kind: .prices, lane: "claude", now: Self.now)
        let other = AwayJob(kind: .prices, lane: "openAI", now: Self.now), pages = AwayJob(kind: .recipes, now: Self.now)
        let first = queue.add(fix, now: Self.now), second = queue.add(prices, now: Self.now)
        #expect(first == [fix.id] && second.isEmpty, "The second waits for the same brain")
        let third = queue.add(other, now: Self.now), fourth = queue.add(pages, now: Self.now)
        #expect(third == [other.id] && fourth == [pages.id], "Another brain and plain code wait for nothing")
        let again = queue.add(fix, now: Self.now)
        #expect(again.isEmpty && queue.jobs.count == 4)
        let next = queue.end(fix.id, now: Self.now)
        #expect(next == [prices.id] && queue.isWorking(prices.id))
        // Stopped before its turn, it lets the one after it go.
        var line = AwayQueue()
        let jobs = (0..<3).map { _ in AwayJob(kind: .collection, lane: "claude", now: Self.now) }
        for job in jobs { _ = line.add(job, now: Self.now) }
        let none = line.end(jobs[1].id, now: Self.now), last = line.end(jobs[0].id, now: Self.now)
        #expect(none.isEmpty && last == [jobs[2].id])
    }

    @Test func theCountGoesOnUntilAllOfItIsDone() {
        var queue = AwayQueue()
        let pages = AwayJob(kind: .recipes, total: 4, now: Self.now)
        _ = queue.add(pages, now: Self.now)
        queue.report(pages.id, done: 3, of: 4, now: Self.now)
        #expect(queue.progress(at: Self.now).count == "3 of 4 done")
        let prices = AwayJob(kind: .prices, now: Self.now)
        _ = queue.add(prices, now: Self.now)
        #expect(queue.progress(at: Self.now).count == "0 of 2 done")
        _ = queue.end(pages.id, now: Self.now)
        #expect(queue.progress(at: Self.now).count == "1 of 2 done")
        _ = queue.end(prices.id, now: Self.now)
        // With nothing left, the next one starts a count of its own.
        _ = queue.add(AwayJob(kind: .prices, now: Self.now), now: Self.now)
        #expect(queue.progress(at: Self.now).count == "0 of 1 done")
    }

    /// iOS stops a task whose progress stands still, and one answer can take minutes. It never looks finished before it is.
    @Test func aLongStepMovesALittleAndNeverToItsEnd() {
        var queue = AwayQueue()
        let job = AwayJob(kind: .question, now: Self.now)
        _ = queue.add(job, now: Self.now)
        var last: Int64 = -1
        for seconds in stride(from: 0, through: 240, by: 20) {
            let progress = queue.progress(at: Self.now.addingTimeInterval(Double(seconds)))
            #expect(progress.completed > last && progress.completed < progress.total, "After \(seconds) seconds")
            last = progress.completed
        }
        let later = queue.progress(at: Self.now.addingTimeInterval(3_600))
        #expect(later.completed < later.total)
        // A clock put back gives nothing below nothing.
        #expect(queue.progress(at: Self.now.addingTimeInterval(-3_600)).completed == 0)
    }

    /// The Lock Screen and the Dynamic Island have a count, at every briefing level, and never what it is for (rule 10).
    @Test func theLockScreenSaysOnlyThatItIsWorking() throws {
        #expect(AwayProgress.title == "Inglenook is working")
        for kind in AwayKind.allCases {
            var queue = AwayQueue()
            _ = queue.add(AwayJob(kind: kind, total: 12, now: Self.now), now: Self.now)
            let letters = queue.progress(at: Self.now).count.filter { !$0.isNumber }
            #expect(letters == " of  done", "\(kind)")
        }
        let source = try OutsideClearingSourceTests.source("Shared/Model/AwayWork.swift")
        #expect(source.contains("title: AwayProgress.title, subtitle: progress.count)") && source.contains("updateTitle(AwayProgress.title, subtitle: now.count)"))
        // It is the only thing that asks iOS for the time, so nothing else can say more there.
        for file in try RepositoryRulesTests.swiftFiles(in: RepositoryRulesTests.appFolders) where !file.path.hasSuffix("/AwayWork.swift") {
            #expect(!file.source.contains("BGContinuedProcessing"), "\(file.path)")
        }
    }

    // MARK: Sealed at a lock

    private static let record = EgressRecord(date: now, host: "api.example.invalid", purpose: "Price check", sources: [.meals], bytesSent: 40, outcome: .sending)
    private static func prices(_ id: UUID = UUID(), stop: AwayStop? = nil) -> AwayResult {
        AwayResult(id: id, kind: .prices, name: "Shop prices", startedAt: now, total: 2, found: 1, sources: [.meals], stop: stop,
                   finding: .prices([PriceSeen(itemKey: "oats", shop: .tesco, pence: 145, seenAt: now)],
                                    asked: [PriceQuery(itemKey: "oats", name: "Plumtree oats", shops: [.tesco, .asda])]), again: .prices)
    }

    private static func open() -> Vault {
        var vault = Vault()
        for id in [ConnectorID.meals, .capture, .webSearch, .productPictures, .bookDetails] { vault.policy.set(Grant(access: .read), for: id) }
        return vault
    }

    /// An idea for something to make waits to be looked at, and goes if Profiles, whose age band it was asked with, is off.
    @Test func anIdeaToMakeWaitsToBeLookedAt() throws {
        let idea = Craft(id: "new-hedgehog", name: "Paper hedgehog", ages: 4...9, minutes: 20, mess: .clean, needs: [.paper, .glue],
                         steps: ["Fold a sheet into a fan."], by: "Claude")
        let job = AwayResult(kind: .craft, name: "Something new to make", startedAt: Self.now, sources: [.profiles])
        let found = job.ended(.craft(idea, children: [UUID()]), found: 1, at: Self.now)
        #expect(found.line == "An idea to look at" && found.hasReview && !found.canCarryOn)
        #expect(job.ended(nil, stop: .failed, at: Self.now).line == "It didn't finish.")
        #expect(try JSONDecoder().decode(AwayResult.self, from: JSONEncoder().encode(found)) == found)
        var vault = Self.open()
        vault.policy.set(Grant(access: .read), for: .profiles)
        vault.away.put(found)
        vault.settleAway(now: Self.now)
        #expect(vault.away.results == [found] && vault.outings.crafts.kept.isEmpty)
        vault.policy.set(Grant(access: .off), for: .profiles)
        vault.settleAway(now: Self.now)
        #expect(vault.away.results.isEmpty)
    }

    /// A sticker, the foods in a photo and a deal wait to be looked at. Each goes when its source is switched off.
    @Test func theRestWaitToBeLookedAtToo() throws {
        let drawing = try StickerDrawing(json: Data(StickerDrawingTests.dragon.utf8))
        let deal = WebResult(shop: "Meadow Broadband", what: "Full fibre 150", price: nil, url: "https://www.example.com/fibre", seenAt: Self.now)
        let all: [(AwayKind, ConnectorID, AwayFinding, Int, String)] = [
            (.sticker, .newStickers, .sticker(drawing, words: "a purple dragon"), 1, "A drawing to look at"),
            (.fridge, .fridgePhotos, .foods(["Cheddar", "Carrots"], place: .fridge, needUsing: false), 2, "2 foods to confirm"),
            (.deal, .webSearch, .deal([deal], sent: "home broadband deals"), 1, "1 page to look at")
        ]
        for (kind, source, finding, count, line) in all {
            let job = AwayResult(kind: kind, name: "Something", startedAt: Self.now, sources: [source]), found = job.ended(finding, found: count, at: Self.now)
            #expect(found.line == line && found.hasReview && !found.canCarryOn, "\(kind)")
            #expect(!job.ended(nil, at: Self.now).hasReview && !job.ended(nil, at: Self.now).line.isEmpty)
            #expect(try JSONDecoder().decode(AwayResult.self, from: JSONEncoder().encode(found)) == found)
            var vault = Self.open()
            vault.policy.set(Grant(access: .read), for: source)
            vault.away.put(found)
            vault.settleAway(now: Self.now)
            #expect(vault.away.results == [found], "\(kind)")
            vault.policy.set(Grant(access: .off), for: source)
            vault.settleAway(now: Self.now)
            #expect(vault.away.results.isEmpty, "\(kind)")
        }
    }

    /// The foods in a photo of a meal, by the same way. Only for the adult who took it.
    @Test func aPlateWaitsToBeChecked() throws {
        var vault = try FridgeAskTests.vault(on: false)
        vault.policy.set(Grant(access: .read), for: .foodPhotos)
        let owner = try #require(vault.profiles.owner), food = try #require(PlateFood(named: "Tomato soup", grams: 300, kcal: 150))
        let job = AwayResult(kind: .food, name: "A food photo", startedAt: Self.now, sources: [.foodPhotos])
        let found = job.ended(.plate([KeptPlateFood(food)], eaten: Self.now, owner: owner), found: 1, at: Self.now)
        #expect(found.line == "1 food to check" && found.hasReview && !found.canCarryOn)
        #expect(job.ended(nil, at: Self.now).line == "No food was found" && !job.ended(nil, at: Self.now).hasReview)
        #expect(try JSONDecoder().decode(AwayResult.self, from: JSONEncoder().encode(found)) == found)
        _ = vault.takeInAway([.result(found)], now: Self.now)
        #expect(vault.away.results == [found] && vault.foodLog == .empty, "Nothing is logged before a tap")
        vault.settleAway(now: Self.now.addingTimeInterval(3 * 86_400))
        #expect(vault.away.results.isEmpty)
    }

    /// A day out says how many places, and never which, when or who.
    @Test func aDayOutNamesNoPlace() throws {
        let day = try DayOutTests.day(), id = UUID(), now = DayOutTests.at(9, day: 10)
        let draft = try #require(DayOutDraft(id: id, plan: DayOutTests.plan(day.going), mode: .driving, days: [day], savedAt: now))
        let job = AwayResult(id: id, kind: .dayOut, name: "A day out", startedAt: now, sources: [.daysOut], again: .screen)
        let found = job.ended(.dayOut(draft), found: 1, at: now)
        #expect(found.name == "A day out" && found.line == "1 place to look at" && found.hasReview)
        #expect(job.ended(nil, at: now).line == "Nothing was found")
        #expect(try JSONDecoder().decode(AwayResult.self, from: JSONEncoder().encode(found)) == found)
        var vault = Vault()
        vault.profiles.people = day.going
        vault.policy.set(Grant(access: .read), for: .daysOut)
        _ = vault.takeInAway([.result(found)], now: now)
        #expect(vault.away.daysOut().map(\.draft) == [draft] && vault.outings.draft == nil)
        // Chosen since, it has nothing left to offer.
        vault.outings.set(Outing(id: id, place: day.place, day: "2027-05-15", who: day.going.map(\.id)))
        vault.settleAway(now: now)
        #expect(vault.away.results.isEmpty)
    }

    /// Only names are kept of a photo of the fridge.
    @Test func noPictureIsKeptOfWhatIsInTheFridge() throws {
        let app = try OutsideClearingSourceTests.source("Shared/Model/AppModel+FridgeAsk.swift")
        #expect(app.contains(".foods(finds.finds.map(\\.name), place: place, needUsing: needUsing)"))
        let all = try OutsideClearingSourceTests.source("Sources/InglenookCore/Away/KeptAway.swift")
        #expect(!all.contains("CheckedPicture") && !all.contains("CleanPicture"))
    }

    @Test func onlyTheVaultsHalfOfTheKeyOpensAPiece() throws {
        let key = AwaySeal.newPrivateKey(), other = AwaySeal.newPrivateKey(), found = Self.prices()
        let sealed = try AwaySeal.seal(.result(found), to: key.publicKey)
        for word in ["Plumtree", "oats", "Shop prices"] { #expect(sealed.range(of: Data(word.utf8)) == nil, "\(word) can be read") }
        let opened = try AwaySeal.open(sealed, with: key)
        #expect(opened == .result(found))
        #expect(throws: (any Error).self) { try AwaySeal.open(sealed, with: other) }
        #expect(AwaySeal.open([sealed], with: other.rawRepresentation).isEmpty && AwaySeal.open([sealed], with: nil).isEmpty)
        // One that is damaged doesn't lose the rest.
        #expect(AwaySeal.open([Data("no".utf8), sealed], with: key.rawRepresentation).count == 1)
        // Sealed for this, it opens as nothing else.
        #expect(throws: (any Error).self) { try CaptureInbox.open(sealed: sealed, with: key) }
    }

    @Test func everyKindOfPieceComesBackAsItWas() throws {
        let key = AwaySeal.newPrivateKey(), id = UUID()
        let pieces: [AwayPiece] = [
            .sent(Self.record), .ended(id, outcome: .answered, bytes: 12, searches: ["oats price"]), .ended(id, outcome: nil, bytes: nil, searches: nil),
            .fetched(run: id, host: "thimblerow.example", purpose: "Product page", send: UUID(), bytes: 30, at: Self.now), .searched(3, at: Self.now),
            .picture(ItemPicture(from: .productPage, added: Self.now), jpeg: Data([1, 2, 3])), .result(Self.prices())
        ]
        for piece in pieces {
            let back = try AwaySeal.open(AwaySeal.seal(piece, to: key.publicKey), with: key)
            #expect(back == piece)
        }
    }

    /// After Face ID the Sent log has every line, with how each ended and what was searched for, and what was found waits.
    @Test func whatCameGoesWhereItBelongs() throws {
        var vault = Self.open()
        vault.away.key = Data([1])
        let run = UUID(), send = UUID(), picture = ItemPicture(from: .productPage, added: Self.now), found = Self.prices()
        let pictures = vault.takeInAway([
            .sent(Self.record), .ended(Self.record.id, outcome: .answered, bytes: 44, searches: ["Plumtree oats price"]), .searched(2, at: Self.now),
            .fetched(run: run, host: "thimblerow.example", purpose: "Product page", send: send, bytes: 30, at: Self.now), .ended(send, outcome: .answered, bytes: nil, searches: nil),
            .picture(picture, jpeg: Data([9])), .result(found)
        ], now: Self.now)
        let line = try #require(vault.ledger.first { $0.id == Self.record.id })
        #expect(line.outcome == .answered && line.bytesSent == 44 && line.searches == ["Plumtree oats price"])
        let fetched = try #require(vault.ledger.first { $0.host == "thimblerow.example" })
        #expect(fetched.tallies?.count == 1 && fetched.tallies?.first?.waiting == nil && fetched.tallies?.first?.unanswered == 0)
        #expect(vault.ledger.count == 2 && vault.webSearch.searchesToday == 2)
        #expect(pictures.map(\.picture) == [picture] && pictures.map(\.jpeg) == [Data([9])])
        #expect(vault.away.results == [found] && vault.away.key == nil)
        // Nothing found is on the list, or anywhere else, before somebody taps (rule 4).
        #expect(vault.meals == Self.open().meals && vault.collections == Self.open().collections)
    }

    // MARK: Going on, and stopping

    @Test func aStatementIsSealedToTheMoneyLockAndNotTheVault() throws {
        var store = MoneyStore()
        let key = store.makePaymentsKey()
        let statement = Statement(layout: "Invented", lines: [StatementLine(id: 0, day: StatementDay(year: 2027, month: 1, day: 4)!, description: "PUFFIN CAFE", pence: -420, kind: .card)])
        let sealed = try MoneyLock.sealing([statement], to: key)
        #expect(store.statements(sealed: sealed) == [statement])
        var vault = Self.open()
        vault.away.put(AwayResult(kind: .statement, name: "A bank statement", startedAt: Self.now, found: 1, finding: .behindMoneyLock([sealed], count: 1)))
        #expect(!String(decoding: try JSONEncoder().encode(vault), as: UTF8.self).contains("PUFFIN"))
        // Another lock's key opens none of it, and neither does a payment's own label.
        var another = MoneyStore()
        _ = another.makePaymentsKey()
        #expect(another.statements(sealed: sealed) == nil && MoneyStore().statements(sealed: sealed) == nil)
        let raw = try #require(store.paymentsKey), opener = try Curve25519.KeyAgreement.PrivateKey(rawRepresentation: raw)
        #expect(throws: (any Error).self) { try SpentPayment.openWaiting(sealed, with: opener) }
        // The lock is gone, so nothing can open it, and it goes too.
        vault.settleAway(now: Self.now)
        #expect(vault.away.isEmpty)
    }

    /// Pages come one at a time, each sealed as it is read, and are one row.
    @Test func piecesAddUpAndTheEndSaysHowItWent() {
        func page(_ words: String) -> [PrintedLine] { [PrintedLine(words, box: PageBox(x: 0, y: 0, width: 10, height: 2))] }
        let start = AwayResult(kind: .recipes, name: "Sunday Pots", startedAt: Self.now, again: .screen)
        var kept = KeptAway()
        // As it locked: one page was read, and in case it never gets to its end it says so.
        kept.put(start.ended(.recipes([page("Barley soup")], book: "Sunday Pots"), total: 3, found: 1, stop: .closed, at: Self.now))
        #expect(kept.results[0].line == "Inglenook was closed before it was done. 1 page read so far.")
        kept.put(start.ended(.recipes([page("Plum tart")], book: "Sunday Pots"), total: 3, found: 1, stop: .closed, at: Self.now))
        kept.put(start.ended(nil, total: 3, at: Self.now))
        #expect(kept.results.count == 1 && kept.results[0].line == "2 pages read" && kept.results[0].stop == nil)
        guard case .recipes(let pages, let book)? = kept.results[0].finding else {
            Issue.record("The pages have gone")
            return
        }
        #expect(book == "Sunday Pots")
        #expect(pages.map { $0[0].text } == ["Barley soup", "Plum tart"])
        // One iOS stopped keeps what it had, with Carry on.
        kept.put(start.ended(nil, stop: .ended, at: Self.now))
        #expect(kept.results[0].canCarryOn && kept.results[0].hasReview && kept.results[0].found == 2)
    }

    @Test func aLetterIsOneLetterWhoeverReadIt() {
        func draft(_ title: String) -> CaptureDraft {
            CaptureDraft(kind: .event, title: title, start: Self.now, end: Self.now, isAllDay: true, line: title)
        }
        let start = AwayResult(kind: .letter, name: "Something you gave Capture", startedAt: Self.now, sources: [.capture], again: .screen)
        var kept = KeptAway()
        kept.put(start.ended(.letter(KeptCapture(drafts: [draft("Sports day")])), found: 1, stop: .closed, at: Self.now))
        kept.put(start.ended(.letter(KeptCapture(drafts: [draft("Sports day"), draft("Trip to the farm")])), found: 2, at: Self.now))
        #expect(kept.results[0].line == "2 things found to add")
        // Looked at part-way, only what is left stays.
        kept.leave(start.id, .letter(KeptCapture(drafts: [draft("Trip to the farm")])), found: 1)
        #expect(kept.results[0].line == "1 thing found to add")
        // A line with a security code is dropped, as it is from Capture at a lock.
        #expect(KeptCapture.keeping([draft("Your verification code is 482913")]) == nil)
    }

    @Test func aRowSaysWhatCameOfItInAFewWords() {
        func line(_ kind: AwayKind, total: Int = 1, found: Int = 0, needsYou: Int = 0) -> String {
            AwayResult(kind: kind, name: "It", total: total, found: found, needsYou: needsYou).line
        }
        #expect(line(.collection, total: 12, found: 10, needsYou: 2) == "10 of 12 found, 2 need you")
        #expect(line(.prices, total: 3, found: 3) == "3 of 3 found" && line(.book) == "Nothing was found" && line(.question) == "Answered")
        #expect(line(.statement, total: 4, found: 3) == "3 statements read, 1 couldn't be")
        #expect(AwayResult(kind: .prices, name: "", stop: .refused).line == "iOS didn't let it carry on.")
        for stop in AwayStop.allCases { #expect(stop.words.hasSuffix(".") && !stop.words.contains("\u{2014}")) }
        let long = AwayResult(kind: .question, name: String(repeating: "What about Saturday? ", count: 9))
        #expect(long.name.count <= 61 && long.name.hasSuffix("\u{2026}"))
    }

    // MARK: How long, and what takes it away

    @Test func threeDaysAtMost() {
        var vault = Self.open()
        vault.away.put(Self.prices())
        vault.settleAway(now: Self.now.addingTimeInterval(3 * 86_400 - 1))
        #expect(vault.away.results.count == 1)
        vault.settleAway(now: Self.now.addingTimeInterval(3 * 86_400))
        #expect(vault.away.isEmpty)
        // A date well in the future, which only a wrong clock gives.
        vault.away.put(Self.prices())
        vault.settleAway(now: Self.now.addingTimeInterval(-7_200))
        #expect(vault.away.isEmpty)
    }

    @Test func switchingOffItsSourcePartWayTakesItAway() {
        var vault = Self.open()
        let going = Self.prices(stop: .closed)
        vault.away.put(going)
        vault.policy.set(.off, for: .meals)
        vault.settleAway(now: Self.now)
        #expect(vault.away.isEmpty)
        // It was off by the time the rest came, too.
        _ = vault.takeInAway([.sent(Self.record), .result(Self.prices(going.id))], now: Self.now)
        #expect(vault.away.isEmpty && vault.ledger.count == 1, "What was sent is still in the Sent log")
        // The app looks after every change to the vault, and hands a job nothing that is off.
        let source = try? OutsideClearingSourceTests.source(OutsideClearingSourceTests.model)
        let update = source.flatMap { OutsideClearingSourceTests.body(of: "func update(_ change: (inout Vault) -> Void)", in: $0) }
        #expect(update?.contains("vault.settleAway()") == true)
        vault.policy.set(.off, for: .productPictures)
        #expect(vault.handedToCollectionJob()?.productPicturesOn == false)
    }

    @Test func whatIsStillGoingOnIsNotOnHomeYet() {
        var vault = Self.open(), queue = AwayQueue()
        let done = Self.prices(), going = Self.prices(stop: .closed)
        vault.away.put(done)
        vault.away.put(going)
        _ = queue.add(AwayJob(id: going.id, kind: .prices, now: Self.now), now: Self.now)
        #expect(vault.away.waiting(besides: queue) == [done] && vault.away.waiting().count == 2)
    }

    // MARK: As little as it can

    @Test func aCollectionsJobIsHandedOnlyWhatItNeeds() throws {
        var vault = Self.open()
        vault.brain = BrainSettings(kind: .claude)
        vault.setBrainKey("sk-test-claude", for: .claude)
        vault.setBrainKey("sk-test-openai", for: .openAI)
        vault.homeAssistantToken = "ha-token-canary"
        vault.pictureKey = Data("picture-key-canary".utf8)
        vault.captureInboxKey = Data("capture-key-canary".utf8)
        vault.memory.append(MemoryItem(text: "Ottilie swims on Tuesdays", origin: .user))
        _ = try vault.profiles.addProfile(named: "Ottilie", stage: .child)
        vault.gifts.ideas.append(GiftIdea(personID: UUID(), what: "A kite"))
        vault.collections.collections = [ItemCollection(name: "Thimble Row", owner: "Ella")]
        vault.pictureSites.set("thimblerow.example", allowed: true)
        let given = try #require(vault.handedToCollectionJob())
        #expect(given.brainKey(for: .claude) == "sk-test-claude" && given.productPicturesOn)
        #expect(given.pictureSites == vault.pictureSites && given.policy.allows(.read, on: .webSearch))
        for id in ConnectorID.allCases where ![.webSearch, .productPictures].contains(id) { #expect(given.policy.grant(for: id) == Vault().policy.grant(for: id), "\(id)") }
        let written = String(decoding: try JSONEncoder().encode(given), as: UTF8.self)
        for word in ["sk-test-openai", "ha-token-canary", "Ottilie", "A kite", "Thimble Row", vault.pictureKey!.base64EncodedString(), vault.captureInboxKey!.base64EncodedString()] {
            #expect(!written.contains(word), "\(word) went with it")
        }
    }

    /// The vault's key goes at a lock whatever is going on, and what a job was handed goes once Inglenook is open.
    @Test func theVaultsKeyIsNeverKeptBack() throws {
        let lock = try #require(OutsideClearingSourceTests.body(of: "    func lock() {", in: OutsideClearingSourceTests.source(OutsideClearingSourceTests.model)))
        #expect(lock.contains("\n        key = nil\n") && lock.contains("\n        vault = .fresh\n"))
        let packs = try #require(lock.range(of: "packAway()")), saves = try #require(lock.range(of: "saveNow()")), place = try #require(lock.range(of: "packKeptPlace()"))
        #expect(packs.lowerBound < place.lowerBound && place.lowerBound < saves.lowerBound)
        let collection = try OutsideClearingSourceTests.source("Shared/Model/AppModel+AwayCollection.swift")
        #expect(collection.contains("job.given = nil") && collection.contains("job.clearNames = nil"))
        for path in ["Shared/Model/AwayWork.swift", "Shared/Model/AppModel+Away.swift", "Shared/Model/AppModel+AwayReads.swift", "Shared/Model/AppModel+AwayCollection.swift"] {
            let source = try OutsideClearingSourceTests.source(path)
            for word in [".write(to", "FileManager", "UserDefaults", "print(", "Logger(", "keyVault", "VaultCrypto", "UNUserNotification", "GuardedHTTP", "URLSession"] {
                #expect(!source.contains(word), "\(path) mentions \(word)")
            }
        }
    }

    // MARK: The vault

    @Test func anOlderVaultOpensWithNothingWaiting() throws {
        var json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(Vault())) as? [String: Any])
        json["away"] = nil
        #expect(try JSONDecoder().decode(Vault.self, from: JSONSerialization.data(withJSONObject: json)).away == .nothing)
        // Damaged, only this part is lost.
        json["away"] = "gone"
        #expect(try JSONDecoder().decode(Vault.self, from: JSONSerialization.data(withJSONObject: json)).away == .nothing)
    }

    @Test func oneThisVersionCannotReadIsDroppedAndTheRestKept() throws {
        var kept = KeptAway()
        kept.put(Self.prices())
        kept.key = Data([1, 2])
        var json = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(kept)) as? [String: Any])
        var results = try #require(json["results"] as? [Any])
        results.append(["kind": "somethingNewer"])
        json["results"] = results
        let back = try JSONDecoder().decode(KeptAway.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(back == kept)
    }

    @Test func itBelongsToThisDevice() {
        var vault = Self.open()
        vault.away.put(Self.prices())
        #expect(vault.forAnotherDevice().away == .nothing)
        #expect(vault.restoring(Vault()).away == vault.away)
    }

    @Test func whatInglenookKnowsListsEach() {
        var kept = KeptAway()
        kept.put(Self.prices())
        kept.put(AwayResult(kind: .question, name: "What could we cook?", startedAt: Self.now, stop: .closed, again: .question("What could we cook?")))
        #expect(kept.listings == ["Shop prices: 1 of 2 found", "What could we cook?: Inglenook was closed before it was done."])
    }

    // MARK: An answer

    @Test func anAnswerIsKeptWithItsLabels() throws {
        let answer = AwayAnswer(question: "When is Ottilie swimming?", reply: BrainReply(reply: "Child A swims on Tuesday."), labels: ["Child A": "Ottilie"],
                                brain: BrainSettings(kind: .claude), sentTo: "api.example.invalid", sources: [.calendar])
        let back = try JSONDecoder().decode(AwayAnswer.self, from: JSONEncoder().encode(answer))
        #expect(back == answer && back.sawOthers, "What it proposes waits for a tap")
        #expect(back.reply.unmasking(NameMask(labels: back.labels)).reply == "Ottilie swims on Tuesday.")
        // Put in the conversation, it is kept there and not twice.
        var kept = KeptAway()
        let row = AwayResult(kind: .question, name: answer.question, startedAt: Self.now, finding: .question(answer))
        kept.put(row)
        kept.empty(row.id)
        #expect(kept.results[0].finding == nil && kept.results[0].hasReview && kept.results[0].line == "Answered")
    }

    /// Nothing an answer proposes is done as it is put back, whatever the grant says, and no private chat goes on.
    @Test func nothingIsDoneBeforeATap() throws {
        let source = try OutsideClearingSourceTests.source("Shared/Model/AppModel+Away.swift")
        for word in ["perform(", "performMarked(", "confirm(", "setMeals", "finishOutbound"] { #expect(!source.contains(word), "It names \(word)") }
        #expect(source.contains("earlierTurnsSawOthers: true") && source.contains("pending.append(waiting)"))
        let begins = try #require(OutsideClearingSourceTests.body(of: "    func beginAway(", in: source))
        #expect(begins.contains("privateChat == nil, !handedOver, !staysHere, vault.app.keepConversations != .untilLock"))
    }

    // MARK: Home

    @Test func homeHasItAsSomethingToDecide() throws {
        #expect(HomeCard.away([]) == nil)
        let card = try #require(HomeCard.away([Self.prices()]))
        #expect(card.id == .aside(.away) && card.kind == .decision && !card.mustShow && !card.id.isCounted)
        #expect(HomeAside.away.title == "Done while you were away" && HomeAside.away.areas.isEmpty)
        let useful = HomeCard(.part(.shopping), .worthKnowing, when: .today, reason: "There is something to buy.")
        let due = HomeCard(.part(.toDos), .due, when: .today, reason: "It is due today.")
        let deck = HomeJudge.choose([useful, card, due], moment: .day, now: Self.now)
        #expect(deck.cards == [.aside(.away), .part(.toDos), .part(.shopping)] && deck.first.isEmpty, "The first card under the day")
        #expect(HomeJudge.choose([due, card], moment: .evening, now: Self.now).cards.first == .aside(.away))
        // What they chose for it still counts.
        var never = HomeLayout.standard
        never.choose(.never, for: .aside(.away))
        #expect(HomeJudge.choose([card, due], choices: never, moment: .day, now: Self.now).cards == [.part(.toDos)])
        let stopped = try #require(HomeCard.away([Self.prices(stop: .ended)]))
        #expect(stopped.reason.contains("stopped"))
    }
}
