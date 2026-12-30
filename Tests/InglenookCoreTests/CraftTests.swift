import Foundation
import Testing
@testable import InglenookCore

/// Something to make at home. An invented family.
@Suite("Things to make")
struct CraftTests {
    static let utc = DayOutTests.utc
    static let now = DayOutTests.at(10)
    /// 2, 8 and 11 on 15 May 2027.
    static let juno = FamilyProfile(name: "Juno", stage: .child, birthMonth: 3, birthYear: 2025)
    static let ella = FamilyProfile(name: "Ella", stage: .child, birthMonth: 2, birthYear: 2019)
    static let sam = FamilyProfile(name: "Sam", stage: .child, birthMonth: 2, birthYear: 2016)

    static func allergic(_ to: String, birthYear: Int = 2019) -> FamilyProfile {
        FamilyProfile(name: "Robin", stage: .child, birthMonth: 2, birthYear: birthYear, allergies: [ProfileTag(text: to)])
    }

    static func book(_ materials: [CraftMaterial] = CraftMaterial.allCases) -> CraftBook {
        var book = CraftBook()
        for material in materials { book.say(material, isIn: true) }
        return book
    }

    static func ideas(_ children: [FamilyProfile], minutes: Int = 90, mess: CraftMess = .lots, weather: WeatherDay? = nil, book: CraftBook = book(),
                      skipping: Set<Craft.ID> = []) -> [CraftIdea] {
        CraftPicker.ideas(for: children, minutes: minutes, mess: mess, weather: weather, book: book, skipping: skipping, now: now, calendar: utc)
    }

    /// Every one that could ever be offered to these children, a few at a time.
    static func everything(_ children: [FamilyProfile], book: CraftBook = book()) -> [CraftIdea] {
        var seen: Set<Craft.ID> = [], all: [CraftIdea] = []
        while true {
            let some = ideas(children, book: book, skipping: seen)
            if some.isEmpty { return all }
            all += some
            seen.formUnion(some.map(\.id))
        }
    }

    // MARK: Inglenook's own set

    @Test func theSetIsWholeAndPlain() {
        #expect(CraftSet.all.count >= 40)
        #expect(Set(CraftSet.all.map(\.id)).count == CraftSet.all.count)
        for craft in CraftSet.all {
            #expect((2...Craft.mostSteps).contains(craft.steps.count) && !craft.needs.isEmpty, "\(craft.name)")
            #expect(craft.minutes <= 90 && craft.by == nil && craft.alsoNeeds.isEmpty, "\(craft.name)")
            #expect(CraftSafety.refusal(craft) == nil, "\(craft.name)")
            // The age it is written for is already the safe one.
            #expect(CraftSafety.youngest(for: craft) == craft.youngest, "\(craft.name)")
            #expect(craft.steps.allSatisfy { !$0.contains("\u{2014}") }, "\(craft.name)")
        }
        // Enough for someone very small, and enough with no mess.
        #expect(CraftSet.all.filter { $0.youngest < 3 }.count >= 8)
        #expect(CraftSet.all.filter { $0.mess == .clean }.count >= 15)
    }

    // MARK: Safety by age

    @Test func nothingSmallOrLongForUnderThrees() {
        let found = Self.everything([Self.juno])
        #expect(!found.isEmpty)
        for idea in found {
            #expect(Set(EventNeeds.words(idea.craft.allWords)).isDisjoint(with: CraftSafety.notUnderThree), "\(idea.craft.name)")
        }
        // The youngest decides, whoever else is there.
        let mixed = Self.everything([Self.juno, Self.sam])
        #expect(mixed.allSatisfy { $0.craft.youngest <= 2 })
        #expect(Self.everything([Self.sam]).contains { $0.craft.needs.contains(.string) })
    }

    @Test func aChildWithNoBirthYearIsTakenToBeVeryYoung() {
        let unknown = FamilyProfile(name: "Robin", stage: .child)
        #expect(Self.everything([unknown]).allSatisfy { $0.craft.youngest <= 2 })
    }

    @Test func whateverTheAuthorWroteSmallPartsAreForThreeAndUp() {
        for words in ["Thread beads on a string.", "Glue on some buttons.", "Tie a long ribbon round it.", "Drop in a marble."] {
            let craft = Craft(id: "x", name: "Something", ages: 1...9, minutes: 10, mess: .clean, needs: [.paper], steps: ["Fold the paper.", words])
            #expect(CraftSafety.youngest(for: craft) == 3, "\(words)")
            #expect(!CraftSafety.suits(craft, children: [Self.juno], on: Self.now, calendar: Self.utc), "\(words)")
        }
        for words in ["Blow up a balloon.", "Hold it over a candle.", "Stick on a magnet.", "Put in a button battery.", "Use the hot glue."] {
            let craft = Craft(id: "x", name: "Something", ages: 8...12, minutes: 10, mess: .clean, needs: [.paper], steps: ["Fold the paper.", words])
            #expect(CraftSafety.refusal(craft) != nil, "\(words)")
            #expect(!CraftSafety.suits(craft, children: [Self.sam], on: Self.now, calendar: Self.utc), "\(words)")
        }
    }

    @Test func cuttingHeatAndDoughAreSaid() throws {
        func lines(_ id: String, _ children: [FamilyProfile]) throws -> [String] {
            CraftSafety.lines(for: try #require(CraftSet.craft(id)), children: children, on: Self.now, calendar: Self.utc)
        }
        for craft in CraftSet.all where craft.needs.contains(.scissors) {
            #expect(CraftSafety.lines(for: craft, children: [Self.sam], on: Self.now, calendar: Self.utc).contains { $0.hasPrefix("A grown-up does the cutting") }, "\(craft.name)")
        }
        let dough = try lines("saltdough", [Self.ella]), paint = try lines("butterflyblot", [Self.ella]), small = try lines("boxdrum", [Self.juno])
        #expect(dough.contains("A grown-up does anything hot.") && dough.contains { $0.hasPrefix("Not to eat") })
        #expect(paint.contains { $0.hasPrefix("Paint isn't for eating") })
        #expect(small.last == "Stay with them while they make it.")
    }

    @Test func allergiesRuleACraftOutAndAreSaidForFood() throws {
        #expect(Self.everything([Self.allergic("wheat")]).allSatisfy { !$0.craft.needs.contains(.flour) && !$0.craft.needs.contains(.pasta) && !$0.craft.needs.contains(.biscuits) })
        #expect(Self.everything([Self.allergic("eggs")]).allSatisfy { !$0.craft.needs.contains(.eggBoxes) })
        #expect(Self.everything([Self.allergic("milk", birthYear: 2025)]).allSatisfy { !$0.craft.needs.contains(.yoghurt) })
        let nuts = Self.everything([Self.allergic("nuts")]).first { $0.craft.id == "icedbiscuits" }
        #expect(try #require(nuts).safety.contains("Allergies: nuts. Check every packet."))
    }

    // MARK: What we have

    @Test func whatNeedsNothingComesFirstAndNobodyIsSentShopping() {
        let book = Self.book([.paper, .crayons, .tape])
        let found = Self.everything([Self.ella], book: book)
        #expect(found.first?.missing.isEmpty == true)
        #expect(found.map(\.missing.count) == found.map(\.missing.count).sorted())
        #expect(found.allSatisfy { $0.missing.count <= CraftPicker.mostMissing })
        let one = found.first { $0.missing.count == 1 }
        #expect(one?.missingWords.hasPrefix("Needs one thing: ") == true)
        // Before anything is ticked, nothing is said to be missing.
        #expect(Self.ideas([Self.ella], book: CraftBook()).allSatisfy { $0.missing.isEmpty })
    }

    @Test func atMostThreeWithinTheTimeTheMessAndTheWeather() {
        #expect(Self.ideas([Self.ella]).count == CraftPicker.show)
        #expect(Self.ideas([Self.ella], minutes: 20, mess: .clean).allSatisfy { $0.craft.minutes <= 20 && $0.craft.mess == .clean })
        let wet = WeatherDay(date: Self.now, symbol: "cloud.rain", words: "Rain", high: 9, low: 4, rainChance: 0.9)
        var seen: Set<Craft.ID> = []
        for _ in 0..<20 {
            let some = Self.ideas([Self.ella], weather: wet, skipping: seen)
            #expect(some.allSatisfy { !$0.craft.isOutdoors })
            seen.formUnion(some.map(\.id))
        }
    }

    @Test func theSameOneWaitsUnlessItWasLoved() throws {
        var book = Self.book()
        book.note(CraftMade(craft: "planes", name: "Paper aeroplane races", day: "2027-05-10"))
        #expect(!Self.everything([Self.ella], book: book).contains { $0.id == "planes" })
        let id = try #require(book.made.first).id
        book.rate(id, .loved)
        #expect(Self.everything([Self.ella], book: book).contains { $0.id == "planes" })
        book.rate(id, .fine)
        #expect(!Self.everything([Self.ella], book: book).contains { $0.id == "planes" })
        var old = Self.book()
        old.note(CraftMade(craft: "planes", name: "Paper aeroplane races", day: "2027-04-01"))
        #expect(Self.everything([Self.ella], book: old).contains { $0.id == "planes" })
    }

    @Test func howWasItIsAskedOnce() throws {
        var book = CraftBook()
        book.note(CraftMade(craft: "planes", name: "Paper aeroplane races", day: "2027-05-15"))
        #expect(book.toAsk(now: DayOutTests.at(11), calendar: Self.utc) == nil)
        let made = try #require(book.toAsk(now: DayOutTests.at(18), calendar: Self.utc))
        book.rate(made.id, nil)
        #expect(book.toAsk(now: DayOutTests.at(18), calendar: Self.utc) == nil && book.made[0].rating == nil)
    }

    // MARK: Said

    @Test func theQuestionIsReadWhole() throws {
        #expect(CraftQuestion.read("Something to make") == CraftQuestion(who: [], minutes: nil, mess: nil))
        #expect(CraftQuestion.read("What can we make?") != nil && CraftQuestion.read("What can we make with what we've got?") != nil)
        let said = try #require(CraftQuestion.read("What can we make with Ella in half an hour with no mess?", people: [Self.ella]))
        #expect(said.who == [Self.ella.id] && said.minutes == 30 && said.mess == .clean)
        for other in ["What can we make for tea?", "What can we make for dinner tonight?", "Something to make a noise about", "Can we make something for Gran's birthday?"] {
            #expect(CraftQuestion.read(other) == nil, "\(other)")
        }
    }

    @Test func runningOutIsHeard() {
        #expect(CraftStock.read("We've run out of glue.") == .gone([.glue]))
        #expect(CraftStock.read("we have got card, wool and sticky tape") == .have([.card, .wool, .tape]))
        #expect(CraftStock.read("We've run out of milk") == nil && CraftStock.read("We've got swimming on Tuesday") == nil)
        #expect(CraftStock.read("Have we run out of glue?") == nil)
        #expect(CraftStock.read("We've run out of flour")?.isAboutFood == true && CraftStock.read("We've run out of glue")?.isAboutFood == false)
        #expect(!CraftMaterial.leaves.isBought && !CraftMaterial.tubes.isBought && CraftMaterial.glue.isBought)
    }

    @Test func theStepsAreReadOneAtATime() throws {
        let craft = try #require(CraftSet.craft("planes"))
        #expect(CraftWords.step(0, of: craft, safety: ["Careful."]).hasPrefix("Careful. First: "))
        #expect(CraftWords.step(1, of: craft).hasSuffix("Say next when you're ready."))
        #expect(CraftWords.step(craft.steps.count - 1, of: craft).hasPrefix("Last one: "))
        #expect(CraftReply.read("Next, please") == .next && CraftReply.read("yes") == .yes && CraftReply.read("say that again") == .again)
        #expect(CraftReply.read("next Tuesday") == nil)
    }

    // MARK: A brain's idea

    static let materials: [CraftMaterial] = [.paper, .glue, .crayons]

    static func reply(ages: String = "4-9", needs: String = "paper\nglue", steps: String = "Fold a sheet into a fan.\nGlue the ends together.") -> String {
        "NAME: Paper hedgehog\nAGES: \(ages)\nMINUTES: 20\nMESS: none\nNEEDS\n\(needs)\nSTEPS\n\(steps)\nGROWNUP: none"
    }

    static func read(_ reply: String, _ children: [FamilyProfile] = [ella]) -> CraftAsk.Answer {
        CraftAsk.read(reply, from: "Claude", materials: materials, children: children, now: now, calendar: utc)
    }

    @Test func aBrainIsToldFourThingsAndNoMore() {
        let robin = Self.allergic("peanuts")
        let words = CraftAsk.prompt(Self.materials, children: [Self.juno, robin], minutes: 30, mess: .little, on: Self.now, calendar: Self.utc)
        #expect(words == "Ages: under 3, and 8 to 11\nMinutes: 30\nMess: some\nMaterials:\n- paper\n- glue\n- crayons or pens")
        for word in ["Juno", "Robin", "peanut", "2025", "2019"] { #expect(!words.contains(word) && !CraftAsk.system.contains(word)) }
    }

    @Test func aBrainNeedsProfilesShown() {
        var policy = AccessPolicy()
        #expect(CraftAsk.problem(kind: .onDevice, policy: policy, materials: 5) == nil)
        #expect(CraftAsk.problem(kind: .claude, policy: policy, materials: 5) != nil)
        policy.set(Grant(access: .read, cloudVisibility: .summary), for: .profiles)
        #expect(CraftAsk.problem(kind: .claude, policy: policy, materials: 5) == nil)
        #expect(CraftAsk.problem(kind: .claude, policy: policy, materials: 1) != nil)
    }

    @Test func aBrainsIdeaIsHeldToTheSameRules() throws {
        guard case .craft(let craft) = Self.read(Self.reply()) else {
            Issue.record("A plain idea wasn't read")
            return
        }
        #expect(craft.by == "Claude" && craft.needs == [.paper, .glue] && craft.steps.count == 2 && craft.youngest == 4)
        func isRefused(_ reply: String, _ children: [FamilyProfile] = [Self.ella]) -> Bool {
            if case .problem = Self.read(reply, children) { true } else { false }
        }
        // Too young for it, whatever ages the brain wrote.
        #expect(isRefused(Self.reply(), [Self.juno]))
        #expect(isRefused(Self.reply(ages: "1-9", steps: "Fold a sheet.\nGlue on some beads."), [Self.juno]))
        #expect(isRefused(Self.reply(steps: "Fold a sheet.\nHold it near a candle.")))
        #expect(isRefused(Self.reply(needs: "paper\nclay\nfeathers\nsequins")))
        #expect(isRefused(Self.reply(needs: "paper\npeanut butter"), [Self.allergic("peanuts")]))
        #expect(isRefused(Self.reply(steps: "Fold a sheet.\nSpread peanut butter on it."), [Self.allergic("peanuts")]))
        #expect(isRefused("Here is a lovely idea for you.") && isRefused(Self.reply(steps: "Just the one.")))
    }

    @Test func onlyABrainsIdeaIsKept() throws {
        var book = CraftBook()
        book.keep(try #require(CraftSet.all.first))
        #expect(book.kept.isEmpty)
        guard case .craft(let craft) = Self.read(Self.reply()) else { return }
        book.keep(craft)
        book.keep(craft)
        #expect(book.kept.count == 1)
        book.drop(craft.id)
        #expect(book.kept.isEmpty)
    }

    // MARK: Older vaults

    @Test func anOlderVaultOpensAndAnUnknownThingIsLeftOut() throws {
        let old = try JSONDecoder().decode(OutingBook.self, from: Data(#"{"outings":[],"passes":[],"declined":[]}"#.utf8))
        #expect(old.crafts == CraftBook() && !old.crafts.hasSaid)
        let newer = try JSONDecoder().decode(OutingBook.self, from: Data(#"{"crafts":{"hasSaid":true,"have":["paper","moonrock"],"mostMess":9,"made":[{}],"kept":[]}}"#.utf8))
        #expect(newer.crafts.have == [.paper] && newer.crafts.mostMess == .little && newer.crafts.made.isEmpty)
        var book = OutingBook.empty
        book.crafts.say(.glue, isIn: true)
        book.crafts.note(CraftMade(craft: "planes", name: "Planes", day: "2027-05-15", rating: .loved, asked: true))
        #expect(try JSONDecoder().decode(OutingBook.self, from: JSONEncoder().encode(book)) == book)
    }
}
