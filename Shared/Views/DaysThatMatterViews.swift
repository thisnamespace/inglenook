import InglenookCore
import SwiftUI

/// On Home, under the date: what a day that matters needs said now, and nothing on any other day. The day before a
/// booked visit, its time and where that time came from.
struct DaysThatMatterSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let visits = model.visitsTomorrow
        let desk = model.dayDesk
        if let sitter = model.vault.sitterToday(now: Date(), calendar: .current) {
            Section {
                NavigationLink { SitterSheetView() } label: { Text("Sitter's sheet for \(sitter.name)") }
                    .accessibilityHint("Bedtime, meals, allergies and who to call, to show, print or share")
            }
            .lookRows()
        }
        if model.offersMorning() {
            Section {
                Button("Good morning: hear the day") { model.hear(.morning) }
                    .accessibilityHint("Says the day aloud, in under a minute")
                    .accessibilityIdentifier("hear-morning")
            }
            .lookRows()
        }
        ForEach(desk.asks) { ask in
            Section { CoverAskRows(ask: ask) }
                .lookRows()
        }
        if let note = desk.note {
            Section {
                NoticeRow(note, kind: .done)
                Button("OK") { desk.note = nil }
            }
            .lookRows()
        }
        let occasions = model.occasionsToSort
        if !occasions.isEmpty {
            Section {
                ForEach(occasions.prefix(2)) { occasion in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(Occasions.line(occasion, now: Date(), calendar: .current)).fixedSize(horizontal: false, vertical: true)
                        Button("Sorted") { model.update { $0.daysThatMatter.sort(occasion, now: Date()) } }
                            .buttonStyle(.borderless)
                            .accessibilityHint("\(occasion.title) isn't said again this time")
                    }
                }
            } header: {
                SectionHeader("Coming up to get ready for")
            }
            .lookRows()
        }
        if !visits.isEmpty {
            Section {
                ForEach(visits.prefix(2)) { visit in
                    NoticeRow(BookedVisits.line(visit, calendar: .current))
                }
            }
            .lookRows()
        }
    }
}
