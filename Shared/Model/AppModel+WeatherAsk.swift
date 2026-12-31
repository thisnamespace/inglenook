import CoreLocation
import Foundation
import InglenookCore
import WeatherKit

// "What's the weather?" in Ask and hands-free (Michael, 27 Dec 2026). Plain code reads the question
// and Apple Weather answers it, so there is no brain and no web search to wait for. With no place in
// it, it is about home.

/// A turn about the weather. In memory only.
struct WeatherTurn {
    var question: WeatherQuestion
    /// Weather is off: a button under the turn switches it on.
    var isOff = false
    /// Inglenook asked which town home is, so the next turn may be the answer.
    var askedForHome = false
    /// The place wasn't sent, and home was offered instead: `question` is the one about home.
    var offersHome = false
    /// A place that isn't home was named, so Apple Maps was asked where it is.
    var named = false
}

/// A forecast asked for in Ask, and when.
struct FoundWeather {
    var at: Date
    var now: WeatherNow
    var days: [WeatherDay]
}

extension AppModel {
    /// How long a forecast answers the same question again.
    private static let weatherGoodFor: TimeInterval = 15 * 60

    /// Answers a turn about the weather, or one that says where home is. Returns false when it is
    /// neither, for web search or the brain to answer as before.
    func answerWeather(_ text: String, exchange id: Exchange.ID, spoken: Bool) async -> Bool {
        let before = exchanges.firstIndex { $0.id == id }.flatMap { $0 > 0 ? exchanges[$0 - 1].weather : nil }
        if let town = HomeWords.town(in: text, asked: before?.askedForHome == true) {
            return await saveHome(town: town, waiting: before?.askedForHome == true ? before?.question : nil, in: id, spoken: spoken)
        }
        // "Yes", or "home", said to "Shall I give you the weather at home instead?"
        if let before, before.offersHome, weatherOn {
            switch WebSearchIntent.answer(text) {
            case .yes: return await look(up: before.question, text: text, in: id, spoken: spoken)
            case .no:
                tellWeather("OK. Nothing was sent.", to: id, WeatherTurn(question: before.question), spoken: spoken)
                return true
            case nil: break
            }
        }
        guard let asked = WeatherAsk.read(text, after: before?.question, people: vault.webSearchPeople(query: text),
                                          area: vault.profiles.homeArea, address: vault.travel.home?.name) else { return false }
        let question: WeatherQuestion
        switch asked {
        case .look(let named): question = named
        case .held(let held, let home):
            // A town in the question is always looked up, home's own or not. A name or an address never is, and it
            // isn't handed to web search with a gap where the place was (30 Dec 2026).
            guard weatherOn else {
                question = home
                break
            }
            tellWeather(WeatherAsk.words(held), to: id, WeatherTurn(question: home, offersHome: true), spoken: spoken)
            return true
        }
        guard weatherOn else {
            tellWeather("Weather is off, so I can't look. Switch it on and Apple Weather answers: Apple gets the place, to about a kilometre, and nothing about you.",
                        to: id, WeatherTurn(question: question, isOff: true), spoken: spoken)
            return true
        }
        return await look(up: question, text: text, in: id, spoken: spoken)
    }

    /// The button under a turn that found Weather off.
    func switchOnWeather(for exchange: Exchange) async {
        guard let turn = exchange.weather, turn.isOff else { return }
        let mark = openMark
        await setGrant(Grant(access: .read), for: .weather)
        guard stillOpen(mark), weatherOn else { return }
        _ = await look(up: turn.question, text: exchange.question, in: exchange.id, spoken: false)
    }

    /// The button under a turn that held a place back: the same as saying yes.
    func weatherAtHome(for exchange: Exchange) async {
        guard let turn = exchange.weather, turn.offersHome, weatherOn else { return }
        let next = Exchange(question: "The weather at home", brain: brain(for: .ask))
        appendExchange(next)
        _ = await look(up: turn.question, text: next.question, in: next.id, spoken: false)
    }

    /// Finds the place, asks Apple Weather and answers. False only when web search should try instead.
    private func look(up question: WeatherQuestion, text: String, in id: Exchange.ID, spoken: Bool, opening: String = "") async -> Bool {
        let mark = openMark
        doing(.weather)
        do {
            let point = try await point(for: question)
            guard stillOpen(mark) else { return true }
            let found = try await forecast(at: WeatherRules.area(point))
            guard stillOpen(mark) else { return true }
            let words = WeatherAnswer.words(question, now: found.now, forecast: found.days, home: vault.profiles.homeArea,
                                            today: Date(), calendar: .current)
            tellWeather(opening + words, to: id, WeatherTurn(question: question, named: isElsewhere(question)), spoken: spoken,
                        sentTo: ConnectorManifest.appleWeatherDestination)
        } catch PlaceProblem.noArea {
            guard stillOpen(mark) else { return true }
            tellWeather(HomeWords.ask, to: id, WeatherTurn(question: question, askedForHome: true), spoken: spoken)
        } catch let problem as PlaceProblem {
            guard stillOpen(mark) else { return true }
            tellWeather(opening + (question.place.map { "Apple Maps couldn't find \($0). Is there a bigger town nearby?" } ?? problem.localizedDescription),
                        to: id, WeatherTurn(question: question), spoken: spoken,
                        sentTo: isElsewhere(question) ? ConnectorManifest.appleMapsDestination : nil)
        } catch {
            guard stillOpen(mark) else { return true }
            // Apple Weather didn't answer. A question that names its place can still go to the web,
            // when web search is on; one about home can't, since the search wouldn't say where.
            if let place = question.place, opening.isEmpty, webSearchProblem == nil {
                // "And tomorrow?" names no place of its own, so the search says it.
                await search(text.localizedCaseInsensitiveContains(place) ? text : "weather in \(place), \(text)", in: id, spoken: spoken)
            } else {
                tellWeather(opening + "Apple Weather couldn't answer. Try again in a minute.", to: id, WeatherTurn(question: question), spoken: spoken)
            }
        }
        return true
    }

    /// True for a place that isn't the family's own town.
    private func isElsewhere(_ question: WeatherQuestion) -> Bool {
        !question.isAbout(home: vault.profiles.homeArea, address: vault.travel.home?.name)
    }

    private func point(for question: WeatherQuestion) async throws -> GeoPoint {
        guard let place = question.place, isElsewhere(question) else {
            return try await familyPoint(for: .weather, purpose: "Finding your area for the weather")
        }
        // Home's rough area picks the nearest of two places with one name.
        let near = vault.travel.home.map { WeatherRules.area($0.point) }
        let line = beginSend(EgressRecord(host: ConnectorManifest.appleMapsDestination, purpose: "Finding a place for the weather",
                                          sources: [.weather], bytesSent: 0))
        do {
            let point = try await travelTimes.point(for: place, near: near)
            finishSend(line, .answered)
            return point
        } catch {
            finishSend(line, SendOutcome.of(error))
            throw PlaceProblem.notFound(place)
        }
    }

    /// Apple Weather for an area, or what it said in the last 15 minutes.
    /// - Parameter purpose: what its line in the Sent log says.
    func forecast(at area: GeoPoint, purpose: String = "The weather you asked about") async throws -> FoundWeather {
        if let found = weatherFound[area], abs(found.at.timeIntervalSinceNow) < Self.weatherGoodFor { return found }
        if isUITest {
            // No network in UI tests: a made-up day.
            return FoundWeather(at: Date(), now: WeatherNow(words: "Cloudy", degrees: 10), days: (0..<10).compactMap { ahead in
                Calendar.current.date(byAdding: .day, value: ahead, to: Calendar.current.startOfDay(for: Date())).map {
                    WeatherDay(date: $0, symbol: "cloud", words: "Cloudy", high: 11, low: 6, rainChance: 0.1)
                }
            })
        }
        let mark = openMark
        let line = beginSend(EgressRecord(host: ConnectorManifest.appleWeatherDestination, purpose: purpose,
                                          sources: [.weather], bytesSent: 0))
        do {
            let (current, daily) = try await WeatherService.shared.weather(
                for: CLLocation(latitude: area.latitude, longitude: area.longitude), including: .current, .daily)
            finishSend(line, .answered)
            let found = FoundWeather(at: Date(),
                                     now: WeatherNow(words: current.condition.description,
                                                     degrees: current.temperature.converted(to: .celsius).value),
                                     days: daily.forecast.map(WeatherDay.init))
            if stillOpen(mark), weatherOn { weatherFound[area] = found }
            return found
        } catch {
            finishSend(line, SendOutcome.of(error))
            throw error
        }
    }

    /// "Home is Leeds": the family's own words, saved as the home area, then any question that waited for it.
    private func saveHome(town: String, waiting: WeatherQuestion?, in id: Exchange.ID, spoken: Bool) async -> Bool {
        guard vault.travel.home == nil else {
            answer(id, reply: "Home is already saved as an address. Change it in Settings, People and invites, Where home is.", web: nil, plainly: true)
            if spoken || vault.readAnswersAloud {
                AnswerSpeaker.shared.speak("Home is already saved as an address. Change it in Settings, People and invites, Where home is.", voice: vault.voice)
            }
            return true
        }
        let area = HomeArea.cleaned(town)
        update { $0.profiles.homeArea = area }
        // The forecast was for the area before.
        forgetWeather()
        let saved = "Home is \(area). You can change it in Settings, People and invites, Where home is."
        guard let waiting, weatherOn else {
            answer(id, reply: saved, web: nil, plainly: true)
            if spoken || vault.readAnswersAloud { AnswerSpeaker.shared.speak(saved, voice: vault.voice) }
            return true
        }
        return await look(up: waiting, text: town, in: id, spoken: spoken, opening: saved + " ")
    }

    private func tellWeather(_ words: String, to id: Exchange.ID, _ turn: WeatherTurn, spoken: Bool, sentTo: String? = nil) {
        answer(id, reply: words, web: nil, weather: turn, sentTo: sentTo)
        if spoken || vault.readAnswersAloud { AnswerSpeaker.shared.speak(words, voice: vault.voice) }
    }
}
