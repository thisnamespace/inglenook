#if os(iOS)
import CoreLocation
import Foundation
import InglenookCore
import WeatherKit

/// The docked Board's weather, refreshed while Inglenook is locked (Michael's decision, 30 Dec 2026). The one
/// request Inglenook makes while locked, and only while the Board is up and in front: `DockedBoardView` alone
/// calls it. It knows the rounded area and nothing else (`LockScreenDocked`).
extension AppModel {
    /// Asks Apple Weather if it is time to. True when what the Board shows may have changed.
    func refreshDockedWeather() async -> Bool {
        guard !isUITest, state != .unlocked, let up = docked, let area = up.area, up.weatherIsDue(at: Date()) else { return false }
        // Written before it goes, so a restart doesn't lose the line (rule 1).
        guard let id = docked?.beginRequest(at: Date()) else { return false }
        keepDocked()
        do {
            let daily = try await WeatherService.shared.weather(for: CLLocation(latitude: area.latitude, longitude: area.longitude),
                                                                including: .daily)
            let now = Date()
            let fresh = DockedForecast.make(weatherOn: true, level: LockScreenStore.load().level, days: daily.forecast.map(WeatherDay.init),
                                            fetched: now, now: now, calendar: .current)
            return endDockedRequest(id, .answered, forecast: fresh)
        } catch {
            return endDockedRequest(id, SendOutcome.of(error) ?? .failed)
        }
    }

    /// Unlocked while it waited: the forecast is dropped, and the line, by then in the Sent log, says how it ended.
    private func endDockedRequest(_ id: UUID, _ outcome: SendOutcome, forecast: DockedForecast? = nil) -> Bool {
        guard docked?.endRequest(id, outcome) == true else {
            finishSend(id, outcome)
            return false
        }
        if let forecast { docked?.forecast = forecast }
        keepDocked()
        return true
    }

    /// Writes `docked` to the small file outside the vault, read again first, as the background check may have changed it.
    private func keepDocked() {
        guard let docked else { return }
        var outside = LockScreenStore.load()
        guard outside.level != .off else { return }
        outside.docked = docked
        LockScreenStore.save(outside)
    }
}
#endif
