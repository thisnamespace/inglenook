import Foundation
import Testing
@testable import InglenookCore

// Web search's switch-on screen and what the vault gives a search (Michael's decisions of 25 and
// 26 Dec 2026). Everything here is invented (rule 7).

@Suite("Web search: switching on")
struct WebSearchSwitchOnTests {
    @Test(arguments: [(BrainKind.claude, "Anthropic"), (.openAI, "OpenAI"), (.gemini, "Google")])
    func theScreenNamesTheCompany(kind: BrainKind, company: String) throws {
        let facts = WebSearch.switchOnFacts(kind).joined(separator: " ")
        #expect(facts.contains(try #require(WebSearch.provider(kind))))
        #expect(facts.contains(company))
        #expect(WebSearch.switchOnTitle(kind) == "Search with \(try #require(WebSearch.searcher(kind)))")
    }

    @Test func theScreenSaysWhatGoesAndTheHealthRule() {
        let facts = WebSearch.switchOnFacts(.claude).joined(separator: " ")
        for words in ["a 9-year-old who likes swimming", "autism friendly cinema", "wheelchair accessible",
                      "my son has autism", "any offers on Calpol", "a swimming club", "not the same as anonymous",
                      "search anyway", "30 days", "What did you send?", "never buys"] {
            #expect(facts.contains(words), "\(words)")
        }
        #expect(!facts.contains("\u{2014}"), "no em dashes")
    }

    @Test func agreeingSwitchesOnForOneBrainAndOffAgain() {
        var vault = Vault()
        vault.brain = BrainSettings(kind: .openAI)
        vault.agreeToWebSearch(.openAI, perQuestion: 2, perDay: 10, at: ShieldFamily.now)
        #expect(vault.webSearchOn)
        #expect(vault.webSearch.kind == .openAI)
        #expect(vault.webSearch.perQuestion == 2 && vault.webSearch.perDay == 10)
        #expect(vault.webSearchGuard(searchingWith: .openAI).allowedHosts == ["api.openai.com"])
        #expect(vault.webSearchGuard(searchingWith: .claude).allowedHosts.isEmpty)
        vault.switchOffWebSearch()
        #expect(!vault.webSearchOn)
        #expect(vault.policy.grant(for: .webSearch).access == .off)
        #expect(vault.webSearchGuard(searchingWith: .openAI).allowedHosts.isEmpty)
    }

    @Test func aBrainThatCantSearchIsNeverAgreedTo() {
        var vault = Vault()
        vault.agreeToWebSearch(.onDevice, perQuestion: 3, perDay: 20)
        #expect(!vault.webSearchOn)
    }

    @Test func theScreenAsksAgainAfterAChangeOfBrain() throws {
        let agreed = WebSearchSettings(kind: .claude, agreedAt: ShieldFamily.now)
        let reason = try #require(WebSearch.askAgainReason(agreed, ask: .gemini))
        #expect(reason.contains("Claude") && reason.contains("Gemini") && reason.contains("Google"))
        #expect(WebSearch.askAgainReason(agreed, ask: .claude) == nil)
        #expect(WebSearch.askAgainReason(WebSearchSettings(kind: .claude), ask: .gemini) == nil, "never agreed")
    }

    @Test func theHomeAreaAndAddressNeverGo() throws {
        let point = try #require(GeoPoint(latitude: 53.8, longitude: -1.57))
        var vault = Vault()
        vault.profiles.homeArea = "LS6"
        vault.travel.home = SavedPlace(name: "14 Larch Grove, Leeds", point: point)
        // The street and the postcode go. The town is only ever there because the question named it.
        #expect(vault.webSearchPlaces == ["LS6", "14 Larch Grove"])
        vault.travel.home = SavedPlace(name: "Where I was", point: point)
        #expect(vault.webSearchPlaces == ["LS6"])
    }

    /// "What's the weather in East Grinstead?" lost its town when that was the home area, and the
    /// search answered for London (Michael, 27 Dec 2026).
    @Test func aTownNamedInTheQuestionStaysEvenWhenItIsHome() throws {
        let point = try #require(GeoPoint(latitude: 53.8, longitude: -1.57))
        var vault = Vault()
        vault.profiles.homeArea = "Thornbury"
        vault.travel.home = SavedPlace(name: "The Laurels, Larch Grove, Thornbury, LS6 1AA", point: point)
        #expect(vault.webSearchPlaces == ["The Laurels", "Larch Grove", "LS6 1AA"])
        let search = SearchShield.scrub("swimming lessons in Thornbury near Larch Grove", people: [], places: vault.webSearchPlaces)
        #expect(search.text.contains("Thornbury") && !search.text.contains("Larch"))
        #expect(search.removed == [.address])
        // Never put in by Inglenook: a question without it says nothing.
        #expect(!SearchShield.scrub("swimming lessons near me", people: [], places: vault.webSearchPlaces).text.contains("Thornbury"))
        // A home typed as only the town, and the town first when it is the home area.
        vault.travel.home = SavedPlace(name: "Thornbury, Kent", point: point)
        #expect(vault.webSearchPlaces.isEmpty)
        // A street typed where the town should be is still private.
        vault.profiles.homeArea = "Larch Grove"
        #expect(vault.webSearchPlaces.contains("Larch Grove"))
    }

    @Test func everyNameIsReplacedWhateverProfilesAllows() {
        var vault = Vault()
        vault.profiles = ProfileBook(people: [FamilyProfile(name: "Isla Okafor", stage: .child, birthMonth: 6, birthYear: 2017)])
        // Profiles off: Isla is still known to the shield, only as "a child".
        let people = vault.webSearchPeople(query: "wellies for Isla", now: ShieldFamily.now, calendar: ShieldFamily.calendar)
        #expect(people.first?.names.contains("Isla Okafor") == true)
        #expect(people.first?.description == "a child")
    }

    @Test(arguments: ["search the web for wellies", "Ingle, search online for a cinema", "google kids' wellies"])
    func askingForTheWebInSoManyWords(text: String) {
        #expect(WebSearchIntent.asksForTheWeb(text))
    }

    @Test(arguments: ["what's on tomorrow?", "how much is a Lego set", "find me a free evening"])
    func otherQuestionsDont(text: String) {
        #expect(!WebSearchIntent.asksForTheWeb(text))
    }
}
