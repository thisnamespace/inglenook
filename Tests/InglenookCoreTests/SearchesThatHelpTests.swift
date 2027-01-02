import Foundation
import Testing
@testable import InglenookCore

/// Web searches the person typed (rule 8, agreed 2 Jan 2027). Every name and school is invented.
@Suite("Searches that help")
struct SearchesThatHelpTests {
    private static let people = [ShieldPerson(names: ["Percy Larch"], description: "a 6-year-old", mask: "my child"),
                                 ShieldPerson(names: ["Ottilie Larch"], description: "an adult", mask: "a relative")]
    private static let finds: @Sendable (String) async throws -> ShieldModelResult = { _ in ShieldModelResult(found: []) }
    private struct Broken: Error {}

    private func search(_ words: String, own: Bool = true, adult: Bool = true, apple: Bool = true) async -> ShieldOutcome {
        await WebSearchShield.clean(words, people: Self.people, ownWords: own, isAdult: adult,
                                    model: apple ? Self.finds : { _ in throw Broken() })
    }
    private func sent(_ outcome: ShieldOutcome) -> String? { if case .ready(let search) = outcome { search.text } else { nil } }

    @Test(arguments: ["chickenpox symptoms in a 3 year old", "can you take ibuprofen with antihistamines", "asthma inhaler side effects",
                      "how much calpol for a 7 year old", "best shoes for plantar fasciitis", "is the flu jab free at 50"])
    func aHealthSearchThatNamesNobodyGoesAsTyped(_ words: String) async {
        #expect(await sent(search(words)) == words)
        // The same where Apple's model can't look: plain code has.
        #expect(await sent(search(words, apple: false)) == words)
    }

    @Test func aNameStillGoesAndTheHealthWordStays() async {
        #expect(await sent(search("chickenpox symptoms for Percy")) == "chickenpox symptoms")
        #expect(await sent(search("does Percy have chickenpox")).map { $0.contains("chickenpox") && !$0.contains("Percy") } == true)
    }

    @Test func aSourcesHealthWordStillGoesOut() async {
        if let words = await sent(search("asthma clinic parking", own: false)) { #expect(!words.contains("asthma")) }
    }

    @Test(arguments: ["Percy Pig price", "percy pigs multipack", "Percy Pig's birthday cake"])
    func aWellKnownNameStays(_ words: String) async {
        #expect(await sent(search(words)) == words)
    }

    @Test func theSameFirstNameByItselfDoesnt() async {
        let words = await sent(search("Percy Pig cake for Percy"))
        #expect(words?.hasPrefix("Percy Pig cake") == true)
        #expect(words?.components(separatedBy: "Percy").count == 2)
        // Nor a well-known name that is also someone here.
        let sam = [ShieldPerson(names: ["Sam Smith"], description: "an adult")]
        #expect(!SearchShield.scrub("Sam Smith tickets", people: sam, ownWords: true).text.contains("Smith"))
    }

    @Test func aSchoolsNameTakesAnAdultsTap() async {
        for words in ["Hillside Primary School term dates", "uniform shop near Hillside Primary School"] {
            guard case .blocked(let block) = await search(words) else { Issue.record("it went"); continue }
            #expect(block.reason == .schoolNamed && block.withSchool?.text == words)
            #expect(block.withSchool?.removed.contains(.school) == false)
            #expect(block.fallback?.text.contains("Hillside") != true)
            #expect(block.spoken.contains("Nothing was sent"))
            // A yes in words never sends the name.
            #expect(await WebSearchShield.send(.blocked(block), anyway: true) { $0.text }?.contains("Hillside") != true)
            // On a child's device, and for words nobody typed here, there is no such tap.
            for other in [await search(words, adult: false), await search(words, own: false)] {
                switch other {
                case .ready(let search): #expect(!search.text.contains("Hillside"))
                case .blocked(let block): #expect(block.withSchool == nil && block.fallback?.text.contains("Hillside") != true)
                }
            }
        }
        // Everything else is still taken out of it.
        guard case .blocked(let block) = await search("Is Percy in at Hillside Primary School, ring 07700 900123") else { Issue.record("it went"); return }
        #expect(block.withSchool.map { !$0.text.contains("Percy") && !$0.text.contains("07700") } == true)
    }

    @Test func aSearchNobodyTypedStillWaitsWhenAppleCantFinish() async {
        guard case .blocked(let block) = await search("trampoline prices", own: false, apple: false) else { Issue.record("it went"); return }
        #expect(block.reason == .modelFailed)
    }

    @Test func anIntroducedNameIsFoundWithoutApple() async {
        #expect(await sent(search("present for my friend called Karen", apple: false))?.contains("Karen") == false)
    }
}
