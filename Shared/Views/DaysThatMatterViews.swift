import InglenookCore
import SwiftUI

/// On Home, under the date: what a day that matters needs said now, and nothing on any other day. The day before a
/// booked visit, its time and where that time came from.
struct DaysThatMatterSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let visits = model.visitsTomorrow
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
