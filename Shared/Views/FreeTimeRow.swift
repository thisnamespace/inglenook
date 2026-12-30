import InglenookCore
import SwiftUI

/// Under "What could we do on Saturday?": Days out, opened at the time that was asked about, for places to go
/// with the drive there and back. Under a whole day out, the one it offered, with one tap to go with it.
struct FreeTimeRow: View {
    @Environment(AppModel.self) private var model
    let exchange: AppModel.Exchange

    var body: some View {
        if exchange.result != nil, model.crafts.turn == exchange.id {
            CraftTurnRows()
        } else if Self.offered(in: exchange, model: model) {
            OfferedDayRows()
        } else if let time = Self.time(of: exchange, model: model) {
            NavigationLink("Open Days out") { DaysOutView(from: time.start, to: time.end, who: time.who) }
                .accessibilityHint("Places that suit who is going, with the drive")
                .accessibilityIdentifier("open-days-out")
        }
    }

    /// Whether this turn is the last that offered a day out, something small or something to make.
    @MainActor static func offered(in exchange: AppModel.Exchange, model: AppModel) -> Bool {
        guard exchange.result != nil else { return false }
        return model.crafts.turn == exchange.id || (model.dayOuts.turn == exchange.id && !(model.dayOuts.days.isEmpty && model.dayOuts.small.isEmpty))
    }

    /// The time it asked about, while there is some of it left. Only for a turn plain code answered.
    @MainActor static func time(of exchange: AppModel.Exchange, model: AppModel) -> FreeTimeQuestion? {
        guard exchange.result != nil, exchange.plainly else { return nil }
        // As it was read when it was asked: without "Hey Mary" in front.
        let asked = AssistantName.removingAddress(from: exchange.question, name: model.vault.app.assistantName)
        return FreeTimeQuestion.read(asked, people: model.vault.profiles.people, now: Date(), calendar: .current)
    }
}

/// The day out the conversation has just offered, or the small idea. Said aloud, "plan that one" and "the next" do
/// the same, but for the calendar, which needs this tap.
struct OfferedDayRows: View {
    @Environment(AppModel.self) private var model
    @State private var done: String?

    var body: some View {
        let found = model.dayOuts
        if found.days.indices.contains(found.place), found.small.isEmpty {
            let day = found.days[found.place], isPlanned = found.chosen?.id == day.id
            Text(DayOutWords.order(day.times, calendar: .current)).font(.headline)
            if let parking = DayOutWords.parking(day) { Text(parking) }
            if !(isPlanned && (found.chosen?.event != nil || !model.canWriteCalendar)) {
                Button(isPlanned ? "Add to the calendar" : "Go with this one") { done = model.goWith(day, inCalendar: true) }
                    .accessibilityIdentifier("day-out-go")
            }
            if found.days.count > 1, !isPlanned { Button("Hear the next") { Task { await model.say("The next one") } } }
            again
            NavigationLink("See the whole day") { DaysOutView(from: found.plan?.start ?? day.times.leave, to: found.plan?.end ?? day.times.home, who: day.going.map(\.id)) }
        } else if found.small.indices.contains(found.place) {
            let small = found.small[found.place]
            if let check = small.check { Text(check) }
            if model.canWriteCalendar, found.chosen?.id != small.id {
                Button("Add to the calendar") { done = model.goWith(small) }
            }
            again
        }
    }

    /// What was done, with the one Undo.
    @ViewBuilder private var again: some View {
        if let done { Label(done, systemImage: "checkmark.circle") }
        if model.canUndoDayOut { Button("Undo") { Task { done = await model.undoDayOut() } } }
    }
}
