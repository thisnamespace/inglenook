import Foundation
import Testing
@testable import InglenookCore

/// Five places, You, and the features in Everyday and Family: nothing in two of them, and everything found by ordinary words.
@Suite("Where things are")
struct WhereThingsAreTests {
    @Test func thePlacesAreInTheirOrder() {
        #expect(MainPlace.allCases.map(\.title) == ["Home", "Calendar", "Everyday", "Family", "Settings", "You"])
        #expect(CalendarShow.allCases.map(\.title) == ["Day", "Week", "Everyone"])
        #expect(PlaceGroup.on(.everyday).map(\.title) == ["Food and lists", "House and money", "Health"])
        #expect(PlaceGroup.on(.family).map(\.title) == ["Do together", "Make and keep"])
        #expect(PlaceGroup.allCases.map { $0.places.map(\.title) } == [
            ["To do", "Shopping list", "Meals", "Recipes"], ["The house", "Bills and renewals", "Money", "Tidy up"],
            ["Home workouts", "Health plan", "Steps and standing", "Food tracking"],
            ["Days out", "Things to make", "Chore stars", "Family aims"],
            ["Bedtime stories", "Memories", "Gift ideas", "Collections", "Firsts and questions", "My books"]
        ])
    }

    /// Each feature is in one part, in the order they are listed in, and says what it is for in a sentence.
    @Test func everyFeatureHasOnePlaceAndALine() {
        #expect(PlaceGroup.allCases.flatMap(\.places) == FeaturePlace.allCases)
        for place in FeaturePlace.allCases { #expect(place.line.hasSuffix(".") && place.line.count < 70, "\(place)") }
    }

    @Test func everyPageIsInOneOfThem() {
        let tops = Set(MainPlace.allCases.map(\.title) + ["The conversation"])
        for place in SettingsPlace.allCases {
            #expect(tops.contains(place.path.first ?? ""), "\(place)")
            if let tab = [MainPlace.everyday, .family].first(where: { $0.title == place.path.first }), place.path.count > 1 {
                let there = PlaceGroup.on(tab).flatMap(\.places).map(\.title) + (tab == .family ? ["A person's page"] : [])
                #expect(there.contains(place.path[1]), "\(place)")
            }
            #expect(!place.path.contains(place.title), "\(place)")
        }
        // How the household is set up is in Settings, and so is what is only yours, which You has too.
        for place in [SettingsPlace.people, .connections, .brain, .backup, .knows, .sentLog, .about, .matters, .briefing, .editHome, .look, .voice, .travel, .lock, .extraSupport] { #expect(place.path.first == "Settings", "\(place)") }
        #expect(SettingsPlace.sentLog.whereItIs == "Settings, Privacy")
    }

    /// A feature with a page of the same name in the finder is listed once, as the place.
    @Test func theSearchListsAPlaceOnce() {
        let paired = SettingsPlace.allCases.compactMap { place in place.feature.map { (place, $0) } }
        #expect(paired.count == 17)
        for (place, feature) in paired { #expect(place.title == feature.title && place.path == [feature.tab.title], "\(place)") }
    }

    /// The same search in both, and what it finds or You opens stays on the tab you were on. Read from the source.
    @Test func whatIsFoundOpensWhereYouAre() throws {
        let family = try OutsideClearingSourceTests.source("Shared/Views/FamilyTabView.swift"), settings = try OutsideClearingSourceTests.source("Shared/Views/SettingsFront.swift")
        for view in [family, settings] { #expect(view.contains("FamilySearchResults(typed: typed)") && view.contains(".searchable(text: $typed")) }
        let you = try OutsideClearingSourceTests.source("Shared/Views/YouView.swift")
        #expect(you.contains("NavigationLink { PersonPage(personID: owner.id, title: Self.yourPage)") && !you.contains("openTab"))
    }

    /// Two things with a name each: what AI costs isn't the family's money, and your Apple Health isn't the health plan.
    @Test func twoPagesNeverShareAName() {
        #expect(SettingsPlace.spending.title == "AI costs" && SettingsPlace.spending.whereItIs == "Settings, AI")
        let titles = SettingsPlace.allCases.filter { $0.feature == nil }.map(\.title) + FeaturePlace.allCases.map(\.title)
        #expect(Set(titles).count == titles.count)
    }

    @Test func ordinaryWordsFindAPlace() {
        #expect(FeaturePlace.find("").isEmpty && FeaturePlace.find("zebra").isEmpty)
        for place in FeaturePlace.allCases { #expect(FeaturePlace.find(place.title).contains(place), "\(place)") }
        let words: [(String, FeaturePlace)] = [("chores", .toDo), ("groceries", .shopping), ("dinner", .meals), ("laundry", .house),
                                              ("weight", .healthPlan), ("exercise", .workouts), ("calories", .food), ("story friends", .storyFriends), ("bedtime", .storyFriends),
                                              ("stories", .stories), ("my story", .stories), ("stories", .storyFriends), ("duplicates", .tidyUp), ("photos", .tidyUp)]
        for (word, place) in words {
            #expect(FeaturePlace.find(word).contains(place), "\(word)")
        }
    }

    /// The names the app was opened with before still lead somewhere, and to the page that does the same.
    @Test func theOldNamesStillWork() {
        #expect(StartingPlace(named: "Home") == .home)
        #expect(StartingPlace(named: "Today") == .calendar(.day))
        #expect(StartingPlace(named: "Board") == .calendar(.everyone))
        #expect(StartingPlace(named: "To do") == .feature(.toDo))
        #expect(StartingPlace(named: "Ask") == .conversation)
        #expect(StartingPlace(named: "Settings") == .settings)
        #expect(StartingPlace(named: "Calendar") == .calendar(.week))
        #expect(StartingPlace(named: "Tidy up") == .feature(.tidyUp))
        #expect(StartingPlace(named: "You")?.place == .you)
        #expect(StartingPlace(named: "Health") == .everyday)
        #expect(StartingPlace(named: "Gift ideas")?.place == .family)
        #expect(StartingPlace(named: "Attic") == nil)
        for place in FeaturePlace.allCases { #expect(StartingPlace(named: place.title) == .feature(place), "\(place)") }
    }
}
