import Foundation
import Testing
@testable import InglenookCore

/// Four places, You, and nine more in Family: nothing in two of them, and everything found by ordinary words.
@Suite("Where things are")
struct WhereThingsAreTests {
    @Test func thePlacesAreInTheirOrder() {
        #expect(MainPlace.allCases.map(\.title) == ["Home", "Calendar", "Family", "Settings", "You"])
        #expect(CalendarShow.allCases.map(\.title) == ["Day", "Week", "Everyone"])
        #expect(FamilyPlace.allCases.map(\.title)
            == ["To do", "Shopping list", "Meals", "The house", "Days out", "Money", "Health", "Stories", "Tidy up"])
    }

    @Test func everyPageIsInOneOfThem() {
        let tops = Set(MainPlace.allCases.map(\.title) + ["The conversation"])
        let family = Set(FamilyPlace.allCases.map(\.title) + ["A person's page"])
        for place in SettingsPlace.allCases {
            #expect(tops.contains(place.path.first ?? ""), "\(place)")
            if place.path.first == "Family", place.path.count > 1 { #expect(family.contains(place.path[1]), "\(place)") }
            #expect(!place.path.contains(place.title), "\(place)")
        }
        // How the household is set up is in Settings. What is only yours is in You.
        for place in [SettingsPlace.people, .connections, .brain, .backup, .knows, .sentLog, .about] { #expect(place.path.first == "Settings", "\(place)") }
        for place in [SettingsPlace.briefing, .editHome, .look, .voice, .travel, .lock, .extraSupport] { #expect(place.path.first == "You", "\(place)") }
        #expect(SettingsPlace.sentLog.whereItIs == "Settings, Privacy")
    }

    /// A place in Family with a page of the same name in the finder is listed once, as the place.
    @Test func theSearchListsAPlaceOnce() {
        let paired = SettingsPlace.allCases.compactMap { place in place.familyPlace.map { (place, $0) } }
        #expect(paired.count == 6)
        for (place, family) in paired { #expect(place.title == family.title, "\(place)") }
    }

    /// The same search in both, and what it finds or You opens stays on the tab you were on. Read from the source.
    @Test func whatIsFoundOpensWhereYouAre() throws {
        let family = try OutsideClearingSourceTests.source("Shared/Views/FamilyTabView.swift"), settings = try OutsideClearingSourceTests.source("Shared/Views/SettingsFront.swift")
        for view in [family, settings] { #expect(view.contains("FamilySearchResults(typed: typed)") && view.contains(".searchable(text: $typed")) }
        let you = try OutsideClearingSourceTests.source("Shared/Views/YouView.swift")
        #expect(you.contains("NavigationLink { PersonPage(personID: owner.id, title: Self.yourPage)") && !you.contains("openTab"))
    }

    /// Two things with a name each: what AI costs isn't the family's money, and your Apple Health isn't the family's Health.
    @Test func twoPagesNeverShareAName() {
        #expect(SettingsPlace.spending.title == "AI costs" && SettingsPlace.spending.whereItIs == "Settings, AI")
        let titles = SettingsPlace.allCases.filter { $0.familyPlace == nil }.map(\.title) + FamilyPlace.allCases.map(\.title)
        #expect(Set(titles).count == titles.count)
    }

    @Test func ordinaryWordsFindAPlace() {
        #expect(FamilyPlace.find("").isEmpty && FamilyPlace.find("zebra").isEmpty)
        for place in FamilyPlace.allCases { #expect(FamilyPlace.find(place.title).contains(place), "\(place)") }
        let words: [(String, FamilyPlace)] = [("chores", .toDo), ("groceries", .shopping), ("dinner", .meals), ("laundry", .house),
                                              ("weight", .health), ("duplicates", .tidyUp), ("photos", .tidyUp)]
        for (word, place) in words {
            #expect(FamilyPlace.find(word).contains(place), "\(word)")
        }
    }

    /// The names the app was opened with before still lead somewhere, and to the page that does the same.
    @Test func theOldNamesStillWork() {
        #expect(StartingPlace(named: "Home") == .home)
        #expect(StartingPlace(named: "Today") == .calendar(.day))
        #expect(StartingPlace(named: "Board") == .calendar(.everyone))
        #expect(StartingPlace(named: "To do") == .family(.toDo))
        #expect(StartingPlace(named: "Ask") == .conversation)
        #expect(StartingPlace(named: "Settings") == .settings)
        #expect(StartingPlace(named: "Calendar") == .calendar(.week))
        #expect(StartingPlace(named: "Tidy up") == .family(.tidyUp))
        #expect(StartingPlace(named: "You")?.place == .you)
        #expect(StartingPlace(named: "Attic") == nil)
        for place in FamilyPlace.allCases { #expect(StartingPlace(named: place.title) == .family(place), "\(place)") }
    }
}
