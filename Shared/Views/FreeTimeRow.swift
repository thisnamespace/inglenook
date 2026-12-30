import InglenookCore
import SwiftUI

/// Under "What could we do on Saturday?": Days out, opened at the time that was asked about, for places to go
/// with the drive there and back.
struct FreeTimeRow: View {
    @Environment(AppModel.self) private var model
    let exchange: AppModel.Exchange

    var body: some View {
        if let time = Self.time(of: exchange, model: model) {
            NavigationLink("Open Days out") { DaysOutView(from: time.start, to: time.end, who: time.who) }
                .accessibilityHint("Places that suit who is going, with the drive")
                .accessibilityIdentifier("open-days-out")
        }
    }

    /// The time it asked about, while there is some of it left. Only for a turn plain code answered.
    @MainActor static func time(of exchange: AppModel.Exchange, model: AppModel) -> FreeTimeQuestion? {
        guard exchange.result != nil, exchange.plainly else { return nil }
        // As it was read when it was asked: without "Hey Mary" in front.
        let asked = AssistantName.removingAddress(from: exchange.question, name: model.vault.app.assistantName)
        return FreeTimeQuestion.read(asked, people: model.vault.profiles.people, now: Date(), calendar: .current)
    }
}
