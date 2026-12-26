import CoreLocation
import Foundation
import InglenookCore
import WeatherKit

/// Apple Weather for the family's area, off until switched on (Michael, 26 Dec 2026). WeatherKit
/// makes the request itself, so there is no host for `NetworkGuard`: each look-up is a line in the
/// Sent log (rule 1). The forecast is in memory only, and goes on lock.
extension AppModel {
    var weatherOn: Bool { vault.policy.allows(.read, on: .weather) }

    /// The forecast for a day, or nil when it is off, not known or too far ahead.
    func weather(on day: Date) -> WeatherDay? {
        #if DEBUG
        if BoardSeed.isOn {
            return BoardSeed.hasBills && Calendar.current.isDateInToday(day)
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
        guard let point = await weatherPoint() else { return }
        guard stillOpen(mark) else { return }
        let area = WeatherRules.area(point)
        let line = beginSend(EgressRecord(host: ConnectorManifest.appleWeatherDestination, purpose: "The week's weather",
                                          sources: [.weather], bytesSent: 0))
        do {
            let daily = try await WeatherService.shared.weather(for: CLLocation(latitude: area.latitude, longitude: area.longitude),
                                                                including: .daily)
            finishSend(line, .answered)
            guard stillOpen(mark), weatherOn else { return }
            weatherProblem = nil
            weatherDays = daily.forecast.map {
                WeatherDay(date: Calendar.current.startOfDay(for: $0.date), symbol: $0.symbolName, words: $0.condition.description,
                           high: $0.highTemperature.converted(to: .celsius).value, low: $0.lowTemperature.converted(to: .celsius).value,
                           rainChance: $0.precipitationChance)
            }
        } catch {
            finishSend(line, SendOutcome.of(error))
            guard stillOpen(mark) else { return }
            weatherProblem = "Apple Weather couldn't answer. \(error.localizedDescription)"
        }
    }

    /// Home if it is saved in Settings, Travel, or the home area in People, found once with Apple Maps.
    private func weatherPoint() async -> GeoPoint? {
        if let home = vault.travel.home { return home.point }
        let area = vault.profiles.homeArea?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !area.isEmpty else {
            weatherProblem = "Inglenook doesn't know your area yet. Add a home area in Settings, People."
            return nil
        }
        if let known = weatherAreaFound, known.name == area { return known.point }
        let line = beginSend(EgressRecord(host: ConnectorManifest.appleMapsDestination, purpose: "Finding your area for the weather",
                                          sources: [.weather], bytesSent: 0))
        do {
            let point = try await travelTimes.point(for: area, near: nil)
            finishSend(line, .answered)
            weatherAreaFound = (area, point)
            return point
        } catch {
            finishSend(line, SendOutcome.of(error))
            weatherProblem = "Apple Maps couldn't find \(area)."
            return nil
        }
    }

    /// Drops the forecast and the area, for lock, for erase and when it is switched off.
    func forgetWeather() {
        weatherDays = []
        weatherAsked = nil
        weatherProblem = nil
        weatherAreaFound = nil
    }
}
