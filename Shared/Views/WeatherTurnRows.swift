import SwiftUI
import InglenookCore

/// Under an answer about the weather: Apple's mark, which WeatherKit asks for wherever its forecast
/// shows, or the button that switches Weather on.
struct WeatherTurnRows: View {
    @Environment(AppModel.self) private var model
    let exchange: AppModel.Exchange
    let turn: WeatherTurn
    var disabled = false

    var body: some View {
        if turn.isOff {
            Button("Switch on Weather") { Task { await model.switchOnWeather(for: exchange) } }
                .disabled(disabled || model.weatherOn)
        } else if exchange.result?.sentTo != nil {
            AppleWeatherLink()
        }
    }
}
