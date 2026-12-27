import Foundation
@testable import InglenookCore
import Testing

/// Only Apple's on-device model may see an amount of money, never Private Cloud Compute or any other
/// brain (Michael's answer 75, 27 Dec 2026). Every name and figure is invented.
@Suite("No amount reaches a brain off the device")
struct AmountsToBrainsTests {
    static let utc = DueTests.utc
    static let now = utc.date(from: DateComponents(year: 2027, month: 1, day: 4, hour: 12))!

    static func vault() -> Vault {
        var vault = Vault()
        vault.profiles.people = [FamilyProfile(name: "Robin"), FamilyProfile(name: "Pip", stage: .child)]
        return vault
    }

    /// Every brain that leaves the device, and the apps that aren't Inglenook's brains.
    static func shields() -> [CloudShield] {
        let vault = vault()
        return BrainKind.allCases.compactMap { vault.cloudShield(for: $0, now: now, calendar: utc) } + [vault.appShield(now: now, calendar: utc)]
    }

    @Test func onlyApplesOnDeviceBrainHasNoShield() {
        let vault = Self.vault()
        for kind in BrainKind.allCases {
            #expect((vault.cloudShield(for: kind) == nil) == (kind == .onDevice), "\(kind)")
        }
        #expect(BrainKind.privateCloud.leavesDevice)
    }

    @Test(arguments: [
        "Can we afford £1,250.50 for the boiler?", "Rent is £900 a month", "Netflix is £10.99", "Is $40 a lot?",
        "The ticket was €25", "It costs 30 pounds", "Twenty quid for the fair", "a hundred and fifty pounds",
        "Pocket money is 50p", "Lend me a fiver", "The bill is GBP 120", "Council tax 180 quid on the 1st",
    ])
    func anAmountNeverGoes(_ words: String) throws {
        for shield in Self.shields() {
            let clean = try shield.plainClean(CloudWords(question: words))
            #expect(!clean.words.question.contains(where: \.isNumber) || clean.words.question.contains("[amount 1]"), "\(clean.words.question)")
            #expect(clean.words.question.contains("[amount 1]"), "\(words) went as \(clean.words.question)")
            #expect(clean.removed.contains(.amount))
            // The answer has it put back on this device.
            #expect(clean.restoring.unmasking(clean.words.question) == words)
        }
    }

    /// In the context and the conversation so far too: a reminder, a fact and an earlier answer.
    @Test func noAmountInContextOrHistory() throws {
        let items = [ContextItem(id: "r1", source: .reminders, title: "Pay the window cleaner £15", detail: "list: Bills and renewals"),
                     ContextItem(id: "m1", source: .memory, title: "Robin's season ticket is £640 a year"),
                     ContextItem(id: "c1", source: .calendar, title: "Swimming", when: "Tue 17:30", detail: "Bring £3.50")]
        let history = [ConversationTurn(role: .user, text: "How much is the car insurance?"),
                       ConversationTurn(role: .assistant, text: "It renews at £420.")]
        for shield in Self.shields() {
            let clean = try shield.plainClean(CloudWords(question: "What do we owe this week?", items: items, history: history))
            let sent = ([clean.words.question] + clean.words.items.flatMap { [$0.title, $0.detail ?? "", $0.when ?? ""] }
                + clean.words.history.map(\.text)).joined(separator: "\n")
            for figure in ["15", "640", "3.50", "420", "£"] {
                #expect(!sent.contains(figure), "\(figure) went in \(sent)")
            }
        }
    }

    /// Weights, times, ages and counts are not amounts.
    @Test func whatIsNotAnAmountStays() throws {
        for words in ["Buy a pound of mince", "2 pounds of potatoes", "Meet at 12.30", "Party at 5pm",
                      "Pip is 9", "Tickets for 2 adults", "Swimming in lane 3"] {
            for shield in Self.shields() {
                let clean = try shield.plainClean(CloudWords(question: words))
                #expect(!clean.removed.contains(.amount), "\(words) went as \(clean.words.question)")
            }
        }
    }

    /// An amount can't be set to Keep, so no rule in Settings lets one go.
    @Test func anAmountIsNeverKept() throws {
        var rules = ShieldRules()
        rules.set(.keep, for: .amount)
        #expect(rules.chosen(.amount) == nil)
        #expect(ShieldRules.neverKept.contains(.amount))
        for namesGo in [false, true] {
            #expect(rules.treatment(for: .amount, namesGo: namesGo) == .label)
        }
        rules.set(.remove, for: .amount)
        let clean = try CloudShield(rules: rules, names: nil, now: Self.now, calendar: Self.utc).plainClean(CloudWords(question: "Is £45 too much?"))
        #expect(clean.words.question == "Is too much?" && clean.labels.isEmpty)
    }

    /// Inglenook's own figures are never put in front of a brain in the first place: a bill's or a
    /// chore's tool has no price, the chores and bills screens ask for none, the meals and profiles
    /// context holds no price, a supermarket price check sends names only, and a gift search no budget.
    @Test func inglenooksOwnFiguresAreNeverOffered() throws {
        for tool in ToolDescriptor.all {
            for name in tool.arguments.keys {
                #expect(!["price", "amount", "pence", "cost", "budget"].contains(name), "\(tool.id) takes \(name)")
            }
        }
        #expect(try #require(AskToBuild.bills.prompt("car insurance renews in March")).contains("Leave out prices"))

        var book = MealBook()
        book.prices = [PriceSeen(itemKey: "milk", shop: .tesco, pence: 145, seenAt: Self.now)]
        let meals = MealBrief.items(book, profiles: Self.vault().profiles, level: .full, now: Self.now, calendar: Self.utc)
        let profiles = ProfileBrief.items(Self.vault().profiles, level: .full, now: Self.now, calendar: Self.utc)
        for item in meals + profiles {
            #expect(!(item.title + (item.detail ?? "")).contains("1.45") && !(item.title + (item.detail ?? "")).contains("£"))
        }
        let check = PriceCheck.prompt(for: [PriceQuery(itemKey: "milk", name: "Semi-skimmed milk 4 pints", shops: [.tesco, .asda])])
        #expect(!check.contains("£") && !check.contains("145"))

        let person = try #require(GiftFixtures.book().people(named: "Priya Shah").first)
        let query = try #require(GiftPriceQuery.make(GiftSuggestion(kind: .idea(UUID()), what: "green raincoat", pricePence: 3000), person: person))
        #expect(query.text == "green raincoat")
    }
}
