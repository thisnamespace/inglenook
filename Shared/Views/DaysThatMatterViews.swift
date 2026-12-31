import InglenookCore
import SwiftUI

/// On Home: what a day that matters needs said now, and nothing on any other day. The day before a booked visit, its time
/// and where that time came from.
struct HomeDayMatterCard: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeDoor.self) private var door
    let card: HomeCard?
    /// Which of them it is.
    let aside: HomeAside
    let now: Date

    var body: some View {
        let desk = model.dayDesk
        switch aside {
        case .sitter:
            if let sitter = model.vault.sitterToday(now: now, calendar: .current) {
                HomeNoteCard(card, title: "Sitter's sheet for \(sitter.name)", lines: [HomeNoteLine(words: "Bedtime, meals, allergies and who to call")],
                         identifier: "home-sitter", open: { door.page = .sitter })
            }
        case .goodMorning:
            if model.offersMorning(now: now) {
                Button("Good morning: hear the day") { model.hear(.morning) }
                    .accessibilityHint("Says the day aloud, in under a minute")
                    .accessibilityIdentifier("hear-morning")
                    .frame(minHeight: 32)
                    .homeCard(padding: 14)
                    .homeMenu(card)
            }
        case .covers:
            if let ask = desk.asks.first {
                HomeCoverCard(card: card, ask: ask).id(ask.id)
            } else if let note = desk.note {
                HomeNoteCard(card, title: note, also: []) { Button("OK") { desk.note = nil } }
            }
        case .occasions:
            if let occasion = model.occasionsToSort.first {
                HomeNoteCard(card, title: Occasions.line(occasion, now: now, calendar: .current), also: []) {
                    Button("Sorted") { model.update { $0.daysThatMatter.sort(occasion, now: now) } }
                        .accessibilityHint("\(occasion.title) isn't said again this time")
                }
            }
        case .visitTomorrow:
            let visits = model.visitsTomorrow
            if !visits.isEmpty {
                HomeCards(card: card) {
                    Section {
                        ForEach(visits.prefix(2)) { visit in NoticeRow(BookedVisits.line(visit, calendar: .current, time: CheckInText.time)) }
                    }
                    .lookRows()
                }
            }
        default: EmptyView()
        }
    }
}
