import Foundation
import Testing
@testable import InglenookCore

/// The weather, answered by plain code. Real towns, no real family (rule 7).
@Suite("Weather questions")
struct WeatherQuestionTests {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        calendar.locale = Locale(identifier: "en_GB")
        calendar.firstWeekday = 2
        return calendar
    }()
    /// Sunday 27 December 2026, 18:15.
    static let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 27, hour: 18, minute: 15))!
    static let today = calendar.startOfDay(for: now)
    static func day(_ ahead: Int) -> Date { calendar.date(byAdding: .day, value: ahead, to: today)! }
    static func read(_ text: String, after last: WeatherQuestion? = nil) -> WeatherQuestion? {
        WeatherQuestion.read(text, after: last, now: now, calendar: calendar)
    }

    @Test(arguments: [
        ("What's the weather in East Grinstead today?", "East Grinstead"),
        ("Ingle, what’s the weather like in Brighton", "Brighton"),
        ("what's the weather in leeds", "leeds"),
        ("London weather", "London"),
        ("Is it cold in Reading?", "Reading"),
        ("Will it rain in Stoke on Trent on Saturday?", "Stoke on Trent"),
        ("What's the forecast for the Lake District this weekend", "the Lake District"),
        ("What's the weather for tomorrow in King's Lynn?", "King's Lynn")
    ])
    func readsThePlace(text: String, place: String) {
        #expect(Self.read(text)?.place == place)
    }

    @Test(arguments: ["What's the weather?", "What's the weather like today", "Will it rain this afternoon?", "Do I need a coat?",
                      "Is it cold outside?", "What's the temperature outside", "weather", "Do we need an umbrella tomorrow morning?",
                      "What's the weather at home", "How hot is it going to be on Saturday?", "What's the weather round here"])
    func withNoPlaceItIsAboutHome(text: String) throws {
        let question = try #require(Self.read(text))
        #expect(question.place == nil)
        #expect(question.isAbout(home: "Leeds"))
    }

    @Test(arguments: [
        "What's on today?", "Who's at swimming on Saturday?", "What's the weather and what's for tea?", "Is it hot in the kitchen?",
        "What temperature for roast chicken?", "Search the web for the weather in Leeds", "Add rain cover to my shopping list",
        "Will it rain at swimming?", "What was the weather yesterday?", "How much is a raincoat?", "Is Percy's coat clean?",
        "What's the weather at 14 Larch Grove", "cold", "Move the picnic if it rains"
    ])
    func leavesTheRestToAsk(text: String) {
        #expect(Self.read(text) == nil)
    }

    @Test func readsTheDays() {
        #expect(Self.read("What's the weather?")?.days == [Self.day(0)])
        #expect(Self.read("What's the weather tomorrow?")?.days == [Self.day(1)])
        #expect(Self.read("Will it rain on Saturday?")?.days == [Self.day(6)])
        // On a Sunday, the week ahead and not the one ending.
        #expect(Self.read("What's the weather this week?")?.days == (0..<7).map(Self.day))
        #expect(Self.read("What's the weather for the next few days?")?.days.count == 5)
        #expect(Self.read("Will it rain on Saturday?")?.about == .rain)
        #expect(Self.read("Will it snow on Saturday?")?.about == .general)
    }

    @Test func aFollowUpKeepsThePlaceOrTheDay() throws {
        let last = try #require(Self.read("What's the weather in Leeds tomorrow?"))
        #expect(Self.read("And Saturday?", after: last) == WeatherQuestion(place: "Leeds", days: [Self.day(6)]))
        #expect(Self.read("What about York?", after: last) == WeatherQuestion(place: "York", days: [Self.day(1)]))
        #expect(Self.read("How about in York on Saturday?", after: last) == WeatherQuestion(place: "York", days: [Self.day(6)]))
        // Without a question before it, or about something else, it isn't one.
        #expect(Self.read("And Saturday?") == nil)
        #expect(Self.read("What about swimming?", after: last) == nil)
        #expect(Self.read("What's on Saturday?", after: last) == nil)
    }

    static let forecast = (0..<10).map {
        WeatherDay(date: day($0), symbol: "cloud", words: $0 == 6 ? "Heavy Rain" : "Mostly Cloudy", high: 11, low: 9, rainChance: $0 == 6 ? 0.8 : 0.1)
    }
    static func answer(_ text: String, home: String = "Leeds") throws -> String {
        WeatherAnswer.words(try #require(read(text)), now: WeatherNow(words: "Cloudy", degrees: 9.6), forecast: forecast, home: home,
                            today: now, calendar: calendar)
    }

    @Test func answersShortlyAndNamesThePlace() throws {
        #expect(try Self.answer("What's the weather in East Grinstead today?")
                == "It's 10° in East Grinstead now: cloudy. Today's high is 11° and the low is 9°. Rain isn't likely.")
        #expect(try Self.answer("What's the weather?").hasPrefix("It's 10° in Leeds now: cloudy."))
        // A postcode district isn't read out.
        #expect(try Self.answer("What's the weather?", home: "LS6").hasPrefix("It's 10° at home now"))
        #expect(try Self.answer("what's the weather in leeds tomorrow")
                == "Tomorrow in Leeds: mostly cloudy, a high of 11° and a low of 9°.")
        #expect(try Self.answer("Will it rain on Saturday?")
                == "Yes, probably. There's an 80% chance on Saturday in Leeds, with a high of 11° and a low of 9°.")
        #expect(try Self.answer("Do I need an umbrella?")
                == "Rain isn't likely. There's a 10% chance today in Leeds, with a high of 11° and a low of 9°.")
        let days = try Self.answer("What's the weather in York for the next few days?")
        #expect(days.hasPrefix("In York: Today, mostly cloudy") && days.contains("Tomorrow, mostly cloudy") && days.contains("Wednesday, "))
        #expect(try Self.answer("What's the weather on 20 January?") == WeatherAnswer.tooFar)
    }

    @Test func homeIsReadFromTheFamilysOwnWords() {
        #expect(HomeWords.town(in: "Home is East Grinstead.") == "East Grinstead")
        #expect(HomeWords.town(in: "We live in Stoke on Trent") == "Stoke on Trent")
        #expect(HomeWords.town(in: "I live in King's Lynn") == "King's Lynn")
        // Only once Inglenook has asked.
        #expect(HomeWords.town(in: "Leeds") == nil)
        #expect(HomeWords.town(in: "Leeds", asked: true) == "Leeds")
        #expect(HomeWords.town(in: "It's Leeds", asked: true) == "Leeds")
        for other in ["Home is where the heart is", "No", "Stop", "Thanks", "What's on today?", "Home is 14 Larch Grove", "Never mind"] {
            #expect(HomeWords.town(in: other, asked: true) == nil, "\(other)")
        }
    }

    /// Home's own town, named in full, is still a place to look up: the shield keeps house and street
    /// names back, not the town (28 Dec 2026).
    @Test func theHomeTownCanBeAskedAboutByName() throws {
        let question = try #require(WeatherQuestion.read("What's the weather in East Grinstead today?"))
        #expect(question.place == "East Grinstead")
        #expect(question.isAbout(home: "East Grinstead"))
        let kept = SearchShield.privateParts(area: "East Grinstead", address: "14 Larch Grove, East Grinstead")
        #expect(SearchShield.check("East Grinstead", people: [], places: kept).isEmpty)
    }
}
