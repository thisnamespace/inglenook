import CoreLocation
import Foundation
import InglenookCore
import WeatherKit

/// Apple Weather for the family's area, off until switched on (Michael, 26 Dec 2026). WeatherKit
/// makes the request itself, so there is no host for `NetworkGuard`: each look-up is a line in the
/// Sent log (rule 1). The forecast is in memory only, and goes on lock, but for the one the Board shows
/// while it is up as a screen on an iPad, which it asks for itself (`AppModel+DockedWeather.swift`).
extension AppModel {
    var weatherOn: Bool { vault.policy.allows(.read, on: .weather) }

    /// The forecast for a day, or nil when it is off, not known or too far ahead.
    func weather(on day: Date) -> WeatherDay? {
        #if DEBUG
        if BoardSeed.isOn {
            if HomeDaySeed.isOn { return Calendar.current.isDate(day, inSameDayAs: HomeClock.now) ? HomeDaySeed.weather(now: HomeClock.now) : nil }
            return BoardSeed.hasBills && Calendar.current.isDate(day, inSameDayAs: HomeClock.now)
                ? WeatherDay(date: day, symbol: "cloud.rain", words: "Rain", high: 8, low: 3, rainChance: 0.7) : nil
        }
        #endif
        return weatherOn ? WeatherRules.day(day, in: weatherDays, calendar: .current) : nil
    }

    /// Asks Apple Weather once an hour at most, while Inglenook is open.
    func syncWeather(now: Date = Date()) async {
        guard state == .unlocked, weatherOn else { return forgetWeather() }
        guard !isUITest, WeatherRules.isDue(last: weatherAsked, now: now) else { return }
        weatherAsked = now
        let mark = openMark
        let point: GeoPoint
        do {
            point = try await familyPoint(for: .weather, purpose: "Finding your area for the weather")
        } catch {
            if stillOpen(mark) { weatherProblem = error.localizedDescription }
            return
        }
        guard stillOpen(mark) else { return }
        let area = WeatherRules.area(point)
        let line = beginSend(EgressRecord(host: ConnectorManifest.appleWeatherDestination, purpose: "The week's weather",
                                          sources: [.weather], bytesSent: 0))
        do {
            // One request for both: the week by the day, and the next day by the hour for Home's one line.
            let (daily, hourly) = try await WeatherService.shared.weather(for: CLLocation(latitude: area.latitude, longitude: area.longitude),
                                                                          including: .daily, .hourly)
            finishSend(line, .answered)
            guard stillOpen(mark), weatherOn else { return }
            weatherProblem = nil
            let hours = hourly.forecast.map {
                WeatherHour(start: $0.date, degrees: $0.temperature.converted(to: .celsius).value, rainChance: $0.precipitationChance)
            }
            weatherDays = daily.forecast.map { forecast in
                var day = WeatherDay(forecast)
                day.hours = hours.filter { Calendar.current.isDate($0.start, inSameDayAs: day.date) }
                return day
            }
            weatherFetched = Date()
        } catch {
            finishSend(line, SendOutcome.of(error))
            guard stillOpen(mark) else { return }
            weatherProblem = "Apple Weather couldn't answer. \(error.localizedDescription)"
        }
    }

    /// Drops the forecast and the area, for lock, for erase and when it is switched off.
    func forgetWeather() {
        weatherDays = []
        weatherFound = [:]
        weatherAsked = nil
        weatherFetched = nil
        weatherProblem = nil
    }
}

extension WeatherDay {
    /// A day as Apple Weather gave it.
    init(_ day: DayWeather) {
        self.init(date: Calendar.current.startOfDay(for: day.date), symbol: day.symbolName, words: day.condition.description,
                  high: day.highTemperature.converted(to: .celsius).value, low: day.lowTemperature.converted(to: .celsius).value,
                  rainChance: day.precipitationChance)
    }
}
