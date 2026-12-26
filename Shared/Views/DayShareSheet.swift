import InglenookCore
import SwiftUI

/// Share the day: one person's day, or everyone's, as text for a carer, a grandparent or a partner.
/// The sheet shows exactly what will be sent. It leaves only through the share sheet, on the
/// person's own tap (rule 4), and the text is built here and never saved.
struct DayShareSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var person: String?
    @State private var day: Date
    @State private var includePlaces = false
    @State private var includeLeaveBy = false

    init(person: String? = nil, day: Date = Date()) {
        _person = State(initialValue: person)
        _day = State(initialValue: Calendar.current.startOfDay(for: day))
    }

    private var text: String {
        DayShare.text(events: model.eventsForOthers,
                      options: .init(person: person, day: day, includePlaces: includePlaces, includeLeaveBy: includeLeaveBy),
                      leaveBy: model.leaveByTimes, calendar: .current)
    }

    /// Today and the six days after it, the days Inglenook has read.
    private var days: [Date] {
        let today = Calendar.current.startOfDay(for: Date())
        return (0..<7).compactMap { Calendar.current.date(byAdding: .day, value: $0, to: today) }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Whose day", selection: $person) {
                        Text("Everyone").tag(String?.none)
                        ForEach(model.vault.people, id: \.self) { name in
                            Text(name).tag(Optional(name))
                        }
                    }
                    Picker("Day", selection: $day) {
                        ForEach(days, id: \.self) { date in
                            Text(label(date)).tag(date)
                        }
                    }
                    Toggle("Include places", isOn: $includePlaces)
                    if !model.leaveByTimes.isEmpty {
                        Toggle("Include leave-by times", isOn: $includeLeaveBy)
                    }
                }
                .lookRows()

                Section {
                    Text(text)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } header: {
                    SectionHeader("What they'll get")
                } footer: {
                    FooterText("Never notes, links, who else is invited or which calendar it's in.")
                }
                .lookRows()

                // Share is in the toolbar, as a form's named action. The badge says where it goes.
                Section {
                    BoundaryBadge(leavesTo: "the app you pick")
                } footer: {
                    FooterText("Nothing goes until you tap Share and pick an app.")
                }
                .lookRows()
            }
            .lookPage()
            .navigationTitle("Share the day")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    // Words only: iOS's share sheet opens on the tap (rule 4).
                    ShareLink(item: text) { Text("Share") }
                }
            }
        }
        .presentationDetents([.medium, .large])
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 520)
        #endif
    }

    private func label(_ date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) { return "Today" }
        if calendar.isDateInTomorrow(date) { return "Tomorrow" }
        return date.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }
}
