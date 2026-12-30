import SwiftUI
import InglenookCore

/// Under an answer about the weather: Apple's mark, which WeatherKit asks for wherever its forecast
/// shows, or the button that switches Weather on, or asks about home when the place wasn't sent.
struct WeatherTurnRows: View {
    @Environment(AppModel.self) private var model
    let exchange: AppModel.Exchange
    let turn: WeatherTurn
    var disabled = false

    var body: some View {
        if turn.isOff {
            Button("Switch on Weather") { Task { await model.switchOnWeather(for: exchange) } }
                .disabled(disabled || model.weatherOn)
        } else if turn.offersHome {
            Button("The weather at home") { Task { await model.weatherAtHome(for: exchange) } }
                .disabled(disabled)
        } else if exchange.result?.sentTo == ConnectorManifest.appleWeatherDestination {
            AppleWeatherLink()
        }
    }
}
