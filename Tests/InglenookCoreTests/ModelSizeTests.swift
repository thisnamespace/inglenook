import Foundation
import Testing
@testable import InglenookCore
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Choose the model for me: how well a size is picked, and that picking one changes nothing about who is sent what.
/// Every question, name and price paid here is invented (rule 7).
@Suite("Choosing the model")
struct ModelSizeTests {
    static let calendar = CostLimitTests.london
    static let now = CostLimitTests.at(2027, 1, 12)
    static let guess = CostEstimate.question(characters: 60)
    static let own = BrainSettings(kind: .claude, model: "claude-sonnet-5-5")

    static func size(_ words: String) -> ModelSize { SizeChooser.size(SizeChooser.guess(SizeAsk(words))) }

    /// Claude on an invented key, with choosing on.
    static func vault(listing models: [String] = []) -> Vault {
        var vault = Vault.fresh
        vault.brain = own
        vault.setBrainKey("not-a-real-key", for: .claude)
        vault.setOfferedModels(models, for: .claude)
        vault.sizing.set(true, for: .claude)
        return vault
    }

    // MARK: How good plain code is

    #if DEBUG
    struct Score {
        var right = 0, small = 0, big = 0, missed: [String] = []

        init(_ questions: [SizeQuestion]) {
            for question in questions {
                let got = ModelSizeTests.size(question.words)
                if got == question.size { right += 1 } else { missed.append("\(question.words): needs \(question.size.rawValue), got \(got.rawValue)") }
                if got < question.size { small += 1 }
                if got > question.size { big += 1 }
            }
        }
    }

    @Test func theQuestionsCoverEveryKindAndSize() {
        #expect(SizeQuestion.first.count == 120 && SizeQuestion.heldBack.count == 36)
        #expect(Set(SizeQuestion.all.map(\.words)).count == SizeQuestion.all.count, "One is there twice")
        for job in JobKind.allCases where job != .other {
            #expect(SizeQuestion.all.contains { $0.job == job }, "Nothing asks for \(job.name)")
        }
        for size in ModelSize.allCases {
            #expect(SizeQuestion.heldBack.contains { $0.size == size })
        }
        #expect(SizeQuestion.all.allSatisfy { !$0.why.isEmpty })
    }

    /// The questions the rules were written with. A change to a rule can't quietly make them worse.
    @Test func plainCodeHoldsItsFloor() {
        let score = Score(SizeQuestion.first)
        #expect(score.right >= 110, "\(score.right) right. \(score.missed.joined(separator: "\n"))")
        #expect(score.small <= 4, "\(score.small) too small. \(score.missed.joined(separator: "\n"))")
    }

    /// The ones written after the rules were left alone, so this is how it does with words it hasn't met. Don't change a
    /// rule to suit one of these: write new ones, and move these up with the others.
    @Test func plainCodeHoldsItsFloorOnQuestionsItHasNotMet() {
        let score = Score(SizeQuestion.heldBack)
        #expect(score.right >= 21, "\(score.right) right. \(score.missed.joined(separator: "\n"))")
        #expect(score.small <= 10, "\(score.small) too small. \(score.missed.joined(separator: "\n"))")
    }
    #endif

    // MARK: Deciding

    @Test func whatThePersonSaysAboutItWins() {
        for words in ["What time is the dentist? Think hard", "Think carefully: is it Tuesday or Wednesday?"] {
            let guess = SizeChooser.guess(SizeAsk(words))
            #expect(guess.size == .large && guess.wasAsked, "\(words)")
        }
        let quick = SizeChooser.guess(SizeAsk("Quick question, should we move Ella to another school?"))
        #expect(quick.size == .small && quick.wasAsked)
        // How to do something quickly is not how hard to think about it.
        #expect(!SizeChooser.guess(SizeAsk("How can I quickly clean the oven?")).wasAsked)
        // Nor are words Siri or a Shortcut handed over.
        let handed = SizeChooser.guess(SizeAsk("What time is the dentist? Think hard", isOwnWords: false))
        #expect(handed.size == .small && !handed.wasAsked)
    }

    @Test func aPictureOrALongConversationIsAtLeastTheMiddle() {
        let words = "What time is the dentist?"
        #expect(SizeChooser.guess(SizeAsk(words)).size == .small)
        #expect(SizeChooser.guess(SizeAsk(words, hasPicture: true)).size == .middle)
        #expect(SizeChooser.guess(SizeAsk(words, earlierTurns: SizeChooser.longTurns)).size == .middle)
        #expect(SizeChooser.guess(SizeAsk(words, earlierLetters: SizeChooser.longLetters)).size == .middle)
        #expect(SizeChooser.guess(SizeAsk("Any bills, emails or reminders about dinner on Friday?")).size >= .middle)
    }

    @Test func whenItIsNotSureTheMiddleAnswers() {
        let guess = SizeGuess(job: .other, size: .middle, isSure: false)
        #expect(SizeChooser.size(guess) == .middle)
        #expect(SizeChooser.size(guess, label: .small) == .small && SizeChooser.size(guess, label: .large) == .large)
        let heavy = SizeGuess(job: .other, size: .middle, isSure: false, least: .middle)
        #expect(SizeChooser.size(heavy, label: .small) == .middle)
        // Where plain code is sure, a label changes nothing.
        #expect(SizeChooser.size(SizeGuess(job: .change, size: .small), label: .large) == .small)
    }

    @Test func aKindOfJobStartsBiggerOnlyOnceSaidYesTo() {
        var sizing = ModelSizing.off
        for _ in 0..<6 { sizing.noteAsked(.planning, .middle) }
        for _ in 0..<2 { sizing.noteBetter(.planning, .middle) }
        #expect(sizing.offer(learning: .askMe) == nil)
        sizing.noteBetter(.planning, .middle)
        #expect(sizing.offer(learning: .askMe) == .planning && sizing.offers(.planning, learning: .askMe))
        #expect(sizing.offer(learning: .off) == nil)
        let guess = SizeGuess(job: .planning, size: .middle)
        #expect(SizeChooser.size(guess, bigger: sizing.biggerJobs) == .middle, "Not by itself")
        sizing.start(.planning, bigger: true)
        #expect(SizeChooser.size(guess, bigger: sizing.biggerJobs) == .large)
        #expect(sizing.offer(learning: .askMe) == nil)
        sizing.start(.planning, bigger: false)
        #expect(sizing.biggerJobs.isEmpty && sizing.offer(learning: .askMe) == nil, "A no is remembered")
        #expect(LearningSource.modelSizes.modes == [.off, .askMe] && LearningSettings.standard.mode(for: .modelSizes) == .askMe)
    }

    // MARK: Cost comes first

    private func allowed(_ book: CostBook, wasAsked: Bool = false, _ wanted: ModelSize = .large) -> ModelSize {
        SizeLimit.allowed(SizeGuess(job: .planning, size: wanted, wasAsked: wasAsked), wanted, kind: .claude, guess: Self.guess, book: book,
                          now: Self.now, calendar: Self.calendar) { ModelSizes.standard($0, .claude) }
    }

    /// $100 for the month, 11 days gone: about $5 a day, so $2 of it for the largest.
    @Test func theLargestHasOnlyItsPartOfTheDay() {
        var book = CostLimitTests.book()
        #expect(allowed(book) == .large)
        let use = CostUse(at: Self.now, day: CostDay(Self.now, calendar: Self.calendar), what: .questions, kind: .claude, model: "claude-opus-5-6",
                          tokensIn: 1, tokensOut: 1, cost: 2 * CostLimitTests.dollar)
        book.record(use, keyMark: "aabbccdd", deviceName: "Sam's iPhone")
        #expect(allowed(book) == .middle)
        #expect(allowed(book, wasAsked: true) == .large, "They asked for it, and the limits still look at it")
        // With no limit for the month there is still a part it keeps to.
        var unlimited = CostBook.empty
        #expect(allowed(unlimited) == .large)
        unlimited.record(use, keyMark: "aabbccdd", deviceName: "Sam's iPhone")
        #expect(allowed(unlimited) == .middle)
    }

    @Test func aSizeThatWouldStopToAskGivesWay() {
        let book = CostLimitTests.book(CostLimits(month: 100 * CostLimitTests.dollar, question: .amount(30_000)))
        #expect(allowed(book) == .middle)
        #expect(allowed(book, .small) == .small)
        // And whatever is chosen, today's share stops it as it stops anything.
        let used = CostLimitTests.book(spent: [(Self.now, 90)])
        let job = CostJob(Self.vault().sized(.small, .change, of: Self.own).settings, guess: Self.guess)
        #expect(CostGate.stop(job, book: used, now: Self.now, calendar: Self.calendar) != nil)
    }

    // MARK: Which model

    @Test(arguments: [BrainKind.claude, .openAI, .gemini])
    func everySizeHasAModelAndAPrice(kind: BrainKind) throws {
        let day = CostDay(Self.now, calendar: Self.calendar)
        var last = 0.0
        for size in ModelSize.allCases {
            let model = try #require(ModelSizes.standard(size, kind))
            let price = try #require(ModelPrices.price(model, kind: kind, on: day), "\(model) has no price")
            #expect(price.rates.output > last, "\(model) costs no more than the size below it")
            last = price.rates.output
        }
        for other in [BrainKind.onDevice, .privateCloud, .ollama] { #expect(ModelSizes.standard(.small, other) == nil) }
    }

    @Test func aModelTheKeyIsNotOfferedGivesWayToTheirOwn() {
        #expect(Self.vault().sizedModel(.large, .claude) == "claude-opus-5-6", "Nothing listed yet says nothing")
        let some = Self.vault(listing: ["claude-haiku-5-5-20261201", "claude-sonnet-5-6"])
        #expect(some.sizedModel(.small, .claude) == "claude-haiku-5-5", "A date on the end is the same model")
        #expect(some.sizedModel(.large, .claude) == nil)
        #expect(some.sized(.large, .planning, of: Self.own).settings == Self.own)
        // One the company turned down isn't asked for again, until Check key lists them afresh.
        var refused = Self.vault()
        refused.sizing.noteMissing("claude-opus-5-6", .claude)
        #expect(refused.sizedModel(.large, .claude) == nil)
        refused.setOfferedModels(["claude-opus-5-6"], for: .claude)
        #expect(refused.sizedModel(.large, .claude) == "claude-opus-5-6")
        // The person's own in place of a size, and back.
        refused.sizing.setModel("claude-fable-5-2", for: .large, .claude)
        #expect(refused.sizing.model(.large, .claude) == "claude-fable-5-2")
        refused.sizing.setModel(nil, for: .large, .claude)
        #expect(refused.sizing.model(.large, .claude) == "claude-opus-5-6")
    }

    @Test func aFeatureWithAModelOfItsOwnKeepsIt() {
        var vault = Self.vault()
        #expect(vault.isSized(.ask) && vault.isSized(.mealIdeas))
        vault.setBrain(BrainChoice(kind: .claude, model: "claude-opus-5"), for: .mealIdeas)
        #expect(!vault.isSized(.mealIdeas))
        vault.brain = .onDevice
        #expect(!vault.isSized(.ask), "Never from this device to a company")
        #expect(!Vault.fresh.isSized(.ask) && ModelSizing.off.on.isEmpty, "Off until it is switched on")
        // An older vault keeps the model it was given, whatever a new one starts with.
        #expect(Self.vault().brain.model == "claude-sonnet-5-5" && BrainKind.claude.defaultModel == "claude-sonnet-5-6")
    }

    @Test func strongerGoesUpOneSizeAtATime() throws {
        let vault = Self.vault()
        let small = vault.sized(.small, .change, of: Self.own)
        let middle = try #require(vault.stronger(than: small))
        #expect(middle.size == .middle && middle.settings.model == "claude-sonnet-5-6")
        let large = try #require(vault.stronger(than: middle))
        #expect(large.size == .large && vault.stronger(than: large) == nil)
        // One that isn't offered is passed over.
        let gap = Self.vault(listing: ["claude-haiku-5-5", "claude-opus-5-6"])
        #expect(gap.stronger(than: gap.sized(.small, .change, of: Self.own))?.size == .large)
        // A model they tapped is told by its name, and another company's is none of these.
        #expect(vault.sized(tapped: large.settings, .change, for: .ask)?.isPicked == true)
        #expect(vault.sized(tapped: BrainSettings(kind: .openAI), .change, for: .ask) == nil)
    }

    // MARK: The promise: who is sent what

    /// Only the model's name differs between a request for one size and the same request for the person's own model.
    @Test func choosingChangesNothingButTheModelsName() throws {
        for kind in [BrainKind.claude, .openAI, .gemini] {
            var vault = Self.vault()
            let own = BrainSettings(kind: kind)
            vault.brain = own
            vault.setBrainKey("not-a-real-key", for: kind)
            vault.sizing.set(true, for: kind)
            vault.policy = CloudConsentTests.policy(calendar: .summary, reminders: .none)
            let agreed = try #require(ConsentBook.summary(policy: vault.policy, settings: own))
            vault.agree(to: agreed)
            for size in ModelSize.allCases {
                let sized = vault.sized(size, .planning, of: own).settings
                #expect(sized.kind == own.kind && sized.hosts == own.hosts && sized.ollamaHost == own.ollamaHost && sized.proposer == own.proposer)
                #expect(vault.networkGuard(sendingTo: sized).allowedHosts == vault.networkGuard(sendingTo: own).allowedHosts)
                #expect(ConsentBook.summary(policy: vault.policy, settings: sized) == agreed && !vault.needsCloudConsent(for: sized))

                let first = try BrainRequest.make(settings: own, apiKey: "k", system: "sys", user: "hello", streaming: true)
                let second = try BrainRequest.make(settings: sized, apiKey: "k", system: "sys", user: "hello", streaming: true)
                #expect(second.url?.host == first.url?.host)
                let sent = try Self.withoutModel(second), wouldBe = try Self.withoutModel(first)
                #expect(sent == wouldBe)
            }
            // Agreement taken back stops every size alike.
            vault.withdrawConsent(for: kind)
            #expect(vault.needsCloudConsent(for: vault.sized(.large, .planning, of: own).settings))
        }
    }

    private static func withoutModel(_ request: URLRequest) throws -> Data {
        let body = try #require(request.httpBody)
        var json = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
        json["model"] = nil
        return try JSONSerialization.data(withJSONObject: json, options: [.sortedKeys])
    }

    /// What a brain may see is asked of its company and never of its model, so a hidden source is hidden from every size.
    @Test func aHiddenSourceStaysHidden() {
        var vault = Self.vault()
        vault.policy = CloudConsentTests.policy(calendar: .summary, reminders: .none)
        let items = [ContextItem(id: "c1", source: .calendar, title: "Swimming", when: "Tue 17:30", detail: "Bring goggles"),
                     ContextItem(id: "r1", source: .reminders, title: "Buy stamps"),
                     ContextItem(id: "g1", source: .calendar, title: "Surprise", onlyMe: true)]
        for size in ModelSize.allCases {
            let kind = vault.sized(size, .planning, of: Self.own).settings.kind
            let seen = ContextGate.filter(items, policy: vault.policy, brain: kind)
            #expect(seen.map(\.id) == ["c1"] && seen.first?.detail == nil)
        }
    }

    /// Each try goes by the one way a question goes, so it is in the Sent log and counted. Nothing here sends by itself.
    @Test func everyTryGoesTheWayAQuestionGoes() throws {
        let sizes = try OutsideClearingSourceTests.source("Shared/Model/AppModel+Sizes.swift")
        for word in ["GuardedHTTP", "URLRequest", "BrainRequest", "recordSend", "alternatives("] { #expect(!sizes.contains(word), "It names \(word)") }
        let model = try OutsideClearingSourceTests.source("Shared/Model/AppModel.swift")
        let ask = try #require(OutsideClearingSourceTests.body(of: "    func ask(_ question: String", in: model))
        let consent = try #require(ask.range(of: "checkConsentStillCovers(settings)")), logged = try #require(ask.range(of: "try await logged(record"))
        let counted = try #require(ask.range(of: "result.spent = count(stream, from: counting)")), signal = try #require(ask.range(of: "HandUp.isSignal"))
        #expect(consent.lowerBound < signal.lowerBound && logged.lowerBound < signal.lowerBound && counted.lowerBound < signal.lowerBound)
        // A limit is looked at before the first try and before the second.
        let say = try #require(OutsideClearingSourceTests.body(of: "    func say(_ question: String", in: model))
        let held = try #require(say.range(of: "if holdsForCost(settings")), sent = try #require(say.range(of: "try await askSized("))
        #expect(held.lowerBound < sent.lowerBound && sizes.contains("if holds(next.settings)"))
    }

    // MARK: Handing up

    @Test func onlyTheSignalByItselfHandsUp() {
        for text in [HandUp.signal, "{\"bigger\":true}", "\n ```json\n{ \"bigger\": true }\n```", "{\"bigger\": true}\nIt is a long one."] {
            #expect(HandUp.isSignal(text), "\(text)")
            #expect(PartialReply(in: text) == nil, "Nothing of it is shown")
        }
        for text in ["", "bigger", "{\"bigger\": false}", "{\"reply\": \"A bigger one: true\"}", "{\"reply\": \"Yes\", \"bigger\": true}", "This needs {\"bigger\": true}"] {
            #expect(!HandUp.isSignal(text), "\(text)")
        }
        #expect(HandUp.note.contains(HandUp.signal))
    }

    @Test func thinkHarderIsThoseWordsAndNoOthers() {
        for said in ["Think harder about that", "Can you think harder about that please", "Try a stronger model", "No, think again", "please think harder"] {
            #expect(StrongerWords.asks(said), "\(said)")
        }
        for said in ["Think harder about the party", "I think that's harder", "Try again tomorrow", "think", ""] {
            #expect(!StrongerWords.asks(said), "\(said)")
        }
    }

    // MARK: Apple's on-device AI

    @Test func aLabelIsOneOfThreeOrNothing() {
        #expect(SizeByDevice.read(" Small. ") == .small && SizeByDevice.read("large") == .large)
        for odd in ["", "huge", "small or middle", "I can't help with that"] { #expect(SizeByDevice.read(odd) == nil, "\(odd)") }
        #expect(!SizeByDevice.isOn, "Off until its figures on a real iPhone are good and Michael says so")
        #expect(SizeByDevice.limit == .seconds(1))
    }

    @Test func aRunIsScoredAgainstItsFloor() {
        typealias Try = SizeByDevice.Try
        let quick = Duration.milliseconds(300)
        let mixed = SizeByDevice.Score([Try(needs: .small, said: .small, took: quick), Try(needs: .large, said: .small, took: quick),
                                        Try(needs: .small, said: .middle, took: .milliseconds(1_400)), Try(needs: .middle, said: nil, took: quick)])
        #expect(mixed.asked == 4 && mixed.agreed == 1 && mixed.tooSmall == 1 && mixed.tooBig == 1 && mixed.refused == 1 && mixed.late == 1)
        #expect(mixed.middleTime == quick && mixed.longestTime == .milliseconds(1_400) && mixed.part(mixed.agreed) == 25)
        #expect(!mixed.isGoodEnough && !SizeByDevice.Score([]).isGoodEnough)
        let good = Array(repeating: Try(needs: .small, said: .small, took: quick), count: 96) + Array(repeating: Try(needs: .large, said: .middle, took: quick), count: 4)
        #expect(SizeByDevice.Score(good).isGoodEnough)
        let slip = good + [Try(needs: .large, said: .small, took: quick), Try(needs: .large, said: .small, took: quick)]
        #expect(!SizeByDevice.Score(slip).isGoodEnough)
    }

    // MARK: What is kept

    @Test func savingsAreAnEstimateThatCountsSecondGoesAgainstIt() throws {
        var sizing = ModelSizing.off
        let today = CostDay(Self.now, calendar: Self.calendar)
        sizing.noteCost(.claude, instead: 40_000, spent: 10_000, on: today)
        sizing.noteCost(.claude, instead: nil, spent: 12_000, on: today)
        let saved = sizing.saved(.claude, from: today, before: today.adding(1))
        #expect(saved == SizeSaving(amount: 18_000, answers: 1))
        #expect(sizing.saved(.openAI, from: today, before: today.adding(1)) == SizeSaving())
        let line = try #require(SizeWords.saved(saved, own: "claude-sonnet-5-6"))
        #expect(line == "Choosing the model has saved about $0.02 on Claude Sonnet 5.6 every time, from 1 answer.")
        #expect(SizeWords.saved(SizeSaving(amount: -30_000, answers: 4), own: "claude-sonnet-5-6")?.contains("$0.03 more than") == true)
        #expect(SizeWords.saved(SizeSaving(), own: "claude-sonnet-5-6") == nil)
        // Old days go as new ones come.
        sizing.noteCost(.claude, instead: 1, spent: 0, on: today.adding(ModelSizing.savingDays))
        #expect(sizing.saved(.claude, from: today, before: today.adding(1)) == SizeSaving())
    }

    @Test func aStrongerTrySaysItsCostWhenItIsMoreThanAPennyOrTwo() throws {
        let price = try #require(ModelPrices.price("claude-opus-5-6", kind: .claude, on: CostDay(Self.now, calendar: Self.calendar)))
        #expect(SizeWords.probably(AnswerUsage(input: 1_500, output: 200), with: price) == nil)
        let cost = try #require(SizeWords.probably(AnswerUsage(input: 10_000, output: 1_000), with: price))
        #expect(cost == 70_000 && SizeWords.costs(cost) == "It will probably cost about $0.07.")
    }

    @Test func theBadgeNamesTheModel() {
        #expect(SizeWords.badge("claude-sonnet-5-6", .claude) == "Sonnet 5.6")
        #expect(SizeWords.badge("claude-haiku-5-5-20261201", .claude) == "Haiku 5.5")
        #expect(SizeWords.badge("gemini-3.8-flash", .gemini) == "3.8 Flash")
        #expect(SizeWords.badge("system", .onDevice) == nil)
    }

    /// Only counts by kind of job are kept, and Clear takes them.
    @Test func whatIsKeptHoldsNoWordsAndClears() throws {
        var vault = Self.vault()
        let guess = SizeChooser.guess(SizeAsk("Compare the CANARY cottage with Gran's"))
        vault.sizing.noteAsked(guess.job, guess.size)
        vault.sizing.noteBetter(guess.job, guess.size)
        let kept = String(decoding: try JSONEncoder().encode(vault), as: UTF8.self)
        #expect(!kept.contains("CANARY") && kept.contains("comparing"))
        #expect(vault.sizing.hasCounted && vault.sizing.counted == [.comparing])
        #expect(!String(decoding: try JSONEncoder().encode(vault.lockScreenSettings), as: UTF8.self).contains("comparing"))
        // A copy carries the switch and the models and no count, and no other device is sent any of it.
        let copy = vault.forAnotherDevice()
        #expect(copy.sizing.isOn(.claude) && !copy.sizing.hasCounted)
        #expect(Vault.fresh.restoring(copy).sizing.isOn(.claude) && vault.restoring(copy).sizing == vault.sizing)
        #expect(OwnDeviceSection(rawValue: "sizing") == nil)
        vault.sizing.clear()
        #expect(!vault.sizing.hasCounted && vault.sizing.isOn(.claude))
    }

    @Test func anOlderVaultOpensWithItOff() throws {
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(Self.vault())) as? [String: Any])
        for value in [nil, "later", ["on": "later"]] as [Any?] {
            json["sizing"] = value
            let opened = try JSONDecoder().decode(Vault.self, from: JSONSerialization.data(withJSONObject: json))
            #expect(opened.sizing == .off && opened.brain == Self.own && opened.brainKey(for: .claude) != nil)
        }
        json["sizing"] = ["on": ["claude"], "counts": 7] as [String: Any]
        #expect(try JSONDecoder().decode(Vault.self, from: JSONSerialization.data(withJSONObject: json)).sizing.isOn(.claude))
    }
}
