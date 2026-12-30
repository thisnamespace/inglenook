import InglenookCore
import SwiftUI

/// Under an answer about the state of the calendar: Hide for a calendar that holds what another does, each
/// clash to open, and Tidy for what only a delete puts right. Nothing here changes a calendar.
struct CalendarCheckRows: View {
    @Environment(AppModel.self) private var model
    let turn: CalendarCheckTurn
    @State private var viewing: FamilyEvent?
    /// The most clashes with a row of their own.
    private static let most = 5

    private var check: CalendarCheck { turn.check }
    private var doubled: [CalendarCheck.Doubled] { turn.question.onlyClashes ? [] : check.doubled }
    private static func needsTidy(_ turn: CalendarCheckTurn) -> Bool {
        !turn.question.onlyClashes && turn.check.extras + turn.check.unused > 0
    }

    static func hasAny(_ turn: CalendarCheckTurn) -> Bool {
        !turn.check.overlaps.isEmpty || turn.check.nobodySet || needsTidy(turn) || (!turn.question.onlyClashes && !turn.check.doubled.isEmpty)
    }

    var body: some View {
        ForEach(doubled) { pair in
            if model.isHidden(pair.hide.id) {
                VStack(alignment: .leading, spacing: 4) {
                    Label("\(pair.hide.title) is hidden in Inglenook", systemImage: "eye.slash")
                    Text("The Calendar app still shows both. Untick one there under Calendars.")
                        .font(.footnote)
                        .foregroundStyle(Brand.inkMuted)
                }
                .fixedSize(horizontal: false, vertical: true)
                Button("Show it again") { Task { await model.showCalendarAgain(pair.hide.id) } }
                    .accessibilityIdentifier("calendar-check-show")
            } else {
                Button("Hide \(pair.hide.title)", systemImage: "eye.slash") {
                    Task { await model.hideCalendar(pair.hide.id, keeping: pair.keep.id) }
                }
                .accessibilityHint("Hides it in Inglenook only. Nothing in the calendar changes.")
                .accessibilityIdentifier("calendar-check-hide")
            }
        }
        ForEach(check.overlaps.prefix(Self.most)) { overlap in
            Button { viewing = overlap.clash.second } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(overlap.clash.person): \(CalendarCheckAnswer.title(overlap.clash.first)) and \(CalendarCheckAnswer.title(overlap.clash.second))")
                        .foregroundStyle(Color.primary)
                    Text(when(overlap)).font(.footnote).foregroundStyle(Brand.inkMuted)
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityHint("Opens it, to move or change")
            // On the row and not the section: a section's modifiers go on every row in it.
            .background { if overlap.id == check.overlaps.first?.id { Color.clear.opensEvents($viewing, mayDelete: false) } }
        }
        if check.overlaps.count > Self.most {
            Text("And \(check.overlaps.count - Self.most) more after those.").foregroundStyle(Brand.inkMuted)
        }
        if Self.needsTidy(turn) { NavigationLink("Open Tidy") { TidyView() } }
        if check.nobodySet {
            NavigationLink("Say whose each calendar is") { ConnectorView(manifest: ConnectorManifest.manifest(for: .calendar)) }
        }
    }

    private func when(_ overlap: CalendarCheck.Overlap) -> String {
        let start = overlap.clash.second.start.formatted(.dateTime.weekday(.wide).day().month(.wide).hour().minute())
        return overlap.times > 1 ? "\(start), and \(TidyRules.count(overlap.times - 1, "more time", "more times"))" : start
    }
}
