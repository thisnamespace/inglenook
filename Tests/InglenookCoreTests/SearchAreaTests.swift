import Foundation
import Testing
@testable import InglenookCore

// What a search near you may say about where you are (Michael, 26 Dec 2026). Places are invented
// addresses in real towns (rule 7).

@Suite("Web search: near me")
struct SearchAreaTests {
    static let area = SearchArea(town: "Leeds", address: "14 Larch Grove, Leeds, LS6 2QT, England")!

    static func clean(_ text: String) -> CleanSearch { CleanSearch(text: text, removed: [], byModel: true) }

    @Test func onlyTheTownAndTheFirstHalfOfThePostcodeAreKept() {
        #expect(Self.area.town == "Leeds")
        #expect(Self.area.postcodeStart == "LS6")
        #expect(SearchArea(town: "14 Larch Grove", address: "14 Larch Grove") == nil)
        #expect(SearchArea(town: "King's Lynn", address: nil)?.town == "King's Lynn")
        #expect(SearchArea(town: nil, address: "1 Sample Road, London SW1A 1AA")?.postcodeStart == "SW1A")
    }

    @Test func theTownStandsInForAPostcodeButNeverTheOtherWay() {
        #expect(SearchArea(town: "Leeds", address: nil)?.words(.postcodeStart) == "Leeds")
        #expect(SearchArea(town: nil, address: "LS6 2QT")?.words(.town) == nil)
        #expect(Self.area.words(.nothing) == nil)
    }

    @Test(arguments: [("soft play near me", "soft play near LS6"), ("cinemas nearby", "cinemas near LS6"),
                      ("pantomimes in our area", "pantomimes near LS6"), ("Castle events around here on Saturday", "Castle events near LS6 on Saturday")])
    func nearMeBecomesTheArea(asked: String, sent: String) {
        #expect(SearchArea.isWanted(by: asked))
        let done = Self.area.put(in: Self.clean(asked), level: .postcodeStart)
        #expect(done.text == sent)
        #expect(done.area == "LS6")
    }

    @Test(arguments: ["cinemas in Harrogate", "wellies size 12", "what time is it in New York", "local authority websites"])
    func aSearchThatIsNotNearbyHasNoArea(asked: String) {
        #expect(!SearchArea.isWanted(by: asked))
    }

    @Test func nothingIsSaidUntilItIsChosen() throws {
        #expect(WebSearchSettings().nearby == .nothing)
        #expect(Self.area.put(in: Self.clean("soft play near me"), level: .nothing) == Self.clean("soft play near me"))
        let old = Data(#"{"kind":"claude","perQuestion":3,"perDay":20}"#.utf8)
        #expect(try JSONDecoder().decode(WebSearchSettings.self, from: old).nearby == .nothing)
        let newer = Data(#"{"kind":"claude","nearby":"street"}"#.utf8)
        #expect(try JSONDecoder().decode(WebSearchSettings.self, from: newer).nearby == .nothing)
    }

    @Test func aHealthWordKeepsItToTheTown() {
        #expect(Self.area.put(in: Self.clean("autism friendly cinema near me"), level: .postcodeStart).text == "autism friendly cinema near Leeds")
    }

    @Test func theShieldLeavesNearMeAndStillTakesTheHomeAreaOut() {
        let near = SearchShield.scrub("soft play near me", people: [], places: ["LS6"])
        #expect(near.text == "soft play near me")
        let typed = SearchShield.scrub("soft play near LS6", people: [], places: ["LS6"])
        #expect(!typed.text.contains("LS6"))
    }

    @Test func aFollowUpStartsFromNearMeAgain() {
        let sent = Self.area.put(in: Self.clean("soft play near me"), level: .town)
        #expect(sent.text == "soft play near Leeds")
        #expect(SearchArea.withoutArea(sent) == "soft play near me")
        #expect(SearchArea.withoutArea(Self.clean("soft play")) == "soft play")
    }

    @Test func whatsOnNamesTheInterestAndTheDay() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let day = calendar.date(from: DateComponents(year: 2027, month: 1, day: 2, hour: 10))!
        let words = SearchArea.whatsOn("National Trust", day: day, calendar: calendar)
        #expect(words == "Search the web for National Trust events near me on Saturday 2 January")
        #expect(SearchArea.isWanted(by: words))
        #expect(WebSearchIntent.asksForTheWeb(words))
        #expect(SearchShield.scrub(words, people: [], now: day, calendar: calendar).text.contains("2 January"))
    }
}
