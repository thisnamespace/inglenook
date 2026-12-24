import InglenookCore
import SwiftUI
#if os(iOS)
import UIKit
#endif

/// The family board: today and tomorrow at a glance, one card per person, made for an iPad on
/// the kitchen wall or a Mac window left open. Works on iPhone as a single column.
struct BoardView: View {
    @Environment(AppModel.self) private var model
    @State private var reminders: [ContextItem] = []
    @State private var keepAwake = false
    @Environment(\.horizontalSizeClass) private var widthClass

    private var calendarOn: Bool { model.vault.policy.grant(for: .calendar).access >= .read }

    private var upcoming: [FamilyEvent] {
        let start = Calendar.current.startOfDay(for: Date())
        let end = Calendar.current.date(byAdding: .day, value: 2, to: start) ?? start
        return model.events.filter { $0.end > Date() && $0.start < end }.sorted { $0.start < $1.start }
    }

    struct Column: Identifiable {
        let name: String
        let events: [FamilyEvent]
        var id: String { name }
    }

    /// One column per family member, then "Everyone" for untagged calendars.
    private var personColumns: [Column] {
        let groups = Dictionary(grouping: upcoming) { $0.person ?? "Everyone" }
        let people = model.vault.people.filter { groups[$0] != nil }
        let order = people + (groups["Everyone"] == nil ? [] : ["Everyone"])
        return order.map { Column(name: $0, events: groups[$0] ?? []) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    TimelineView(.everyMinute) { context in
                        VStack(alignment: .leading, spacing: 4) {
                            // The brand's display serif: New York, the system's own.
                            Text(context.date, format: .dateTime.weekday(.wide).day().month(.wide))
                                .font(.system(.largeTitle, design: .serif, weight: .semibold))
                                .accessibilityIdentifier("board.date")
                            Text(context.date, format: .dateTime.hour().minute())
                                .font(.title2.monospacedDigit())
                                .foregroundStyle(Brand.inkMuted)
                                .accessibilityIdentifier("board.time")
                            if let weekName = model.weekName(on: context.date) {
                                Text(weekName)
                                    .font(.title3)
                                    .foregroundStyle(Brand.inkMuted)
                                    .accessibilityIdentifier("board.weekName")
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }

                    if !calendarOn {
                        EmptyState(
                            title: "Calendars are off",
                            systemImage: "calendar.badge.exclamationmark",
                            message: "Turn them on in Settings, Connections, and the board fills in.")
                    } else {
                        if !model.clashes.isEmpty { clashCard }
                        if personColumns.isEmpty {
                            EmptyState(title: "Nothing on today or tomorrow", systemImage: "sun.max",
                                       message: "Enjoy it.")
                        }
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 280), spacing: 16, alignment: .top)],
                                  alignment: .leading, spacing: 16) {
                            ForEach(personColumns) { column in
                                PersonCard(name: column.name, events: column.events,
                                           person: column.name == EventRowStyle.everyone ? nil : column.name,
                                           slot: EventRowStyle.colourSlot(
                                               for: column.name == EventRowStyle.everyone ? nil : column.name,
                                               among: model.vault.people),
                                           clashes: model.clashes, leaveBy: model.leaveByTimes)
                            }
                        }
                    }

                    if !todaysMeals.isEmpty { mealsCard }
                    if !reminders.isEmpty { remindersCard }
                }
                // The other tabs' margin on an iPhone, and more room on an iPad or a Mac.
                .padding(widthClass == .compact ? 16 : 24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            // The same ground as the lists on the other tabs, with the cards raised on it.
            .background(Surface.page)
            .navigationTitle("Board")
            .asksFromHere()
            #if os(iOS)
            // The date below is the Board's headline, so the bar's own title stays small.
            .navigationBarTitleDisplayMode(.inline)
            #endif
            #if os(iOS)
            .toolbar {
                Toggle(isOn: $keepAwake) {
                    Label("Keep screen on", systemImage: keepAwake ? "sun.max.fill" : "sun.max")
                }
                .toggleStyle(.button)
            }
            .onChange(of: keepAwake) { _, on in UIApplication.shared.isIdleTimerDisabled = on }
            .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
            #endif
            .task { reminders = await model.openReminderItems() }
            .refreshable {
                await model.refresh()
                reminders = await model.openReminderItems()
            }
        }
    }

    private var clashCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label {
                Text("Clashes")
            } icon: {
                Image(systemName: "exclamationmark.triangle").foregroundStyle(Brand.ember)
            }
            .font(.title2.bold())
            ForEach(model.clashes) { clash in
                Text("\(clash.person): \(clash.first.title) overlaps \(clash.second.title)")
                    .font(.title3)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Surface.card, in: RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .combine)
    }

    /// Today's meals for the whole family: the Board is everyone's, so each dish says who it is for.
    private var todaysMeals: [MealLine] {
        model.meals.lines(on: MealDay.stamp(Date(), calendar: .current), for: nil, people: model.mealPeople)
    }

    private var mealsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Meals", systemImage: "fork.knife").font(.title2.bold())
            ForEach(todaysMeals) { line in
                VStack(alignment: .leading, spacing: 2) {
                    Text(line.slot.label)
                        .font(.body)
                        .foregroundStyle(Brand.inkMuted)
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(line.title).font(.title3)
                        if line.shared {
                            Image(systemName: "person.2.fill")
                                .accessibilityHidden(true)
                        }
                    }
                    if let with = line.with {
                        Text(with).font(.body).foregroundStyle(Brand.inkMuted)
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(line.spoken)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Surface.card, in: RoundedRectangle(cornerRadius: 16))
    }

    private var remindersCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Reminders", systemImage: "checklist").font(.title2.bold())
            ForEach(reminders.prefix(12)) { item in
                // The To do circle, as on To do. The Board only shows: ticking is on To do.
                Label {
                    Text(item.title)
                } icon: {
                    Image(systemName: "circle").foregroundStyle(Brand.inkMuted)
                }
                .font(.title3)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Surface.card, in: RoundedRectangle(cornerRadius: 16))
    }
}

struct PersonCard: View {
    @Environment(AppModel.self) private var model
    let name: String
    let events: [FamilyEvent]
    /// Nil for the Everyone card.
    var person: String?
    /// The person's colour, as on their event rows.
    var slot = EventRowStyle.colourCount
    var clashes: [Clash] = []
    /// Leave-by times by event id, from Travel times.
    var leaveBy: [String: Date] = [:]
    @State private var sharing = false
    @Environment(\.dynamicTypeSize) private var typeSize

    private func time(_ event: FamilyEvent) -> some View {
        Group {
            if event.isAllDay {
                // An all-day event on another day says which, as a timed one does.
                if Calendar.current.isDateInToday(event.start) {
                    Text("All day")
                } else {
                    Text("\(event.start.formatted(.dateTime.weekday(.abbreviated))) all day")
                }
            } else if Calendar.current.isDateInToday(event.start) {
                Text(event.start, format: .dateTime.hour().minute())
            } else {
                Text(event.start, format: .dateTime.weekday(.abbreviated).hour().minute())
            }
        }
        .font(.title3.monospacedDigit())
        .foregroundStyle(Brand.inkMuted)
    }

    /// What VoiceOver reads for one line: "22:00, Piano, Clashes with Swimming".
    private func spoken(_ event: FamilyEvent) -> String {
        var parts: [String] = []
        if event.isAllDay {
            parts.append(Calendar.current.isDateInToday(event.start)
                ? "All day" : "\(event.start.formatted(.dateTime.weekday(.wide))), all day")
        } else if Calendar.current.isDateInToday(event.start) {
            parts.append(event.start.formatted(.dateTime.hour().minute()))
        } else {
            parts.append(event.start.formatted(.dateTime.weekday(.wide).hour().minute()))
        }
        parts.append(event.title)
        if let clash = EventRowStyle.clashLine(for: event, in: clashes) { parts.append(clash) }
        if let leave = leaveBy[event.id] { parts.append(LeaveByPlanner.label(leave, calendar: .current)) }
        return parts.joined(separator: ", ")
    }

    private func details(_ event: FamilyEvent) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(event.title).font(.title3)
            if let clash = EventRowStyle.clashLine(for: event, in: clashes) {
                // Said in words; the colour and the symbol only support it.
                Label {
                    Text(clash)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill")
                }
                .font(.body)
                .foregroundStyle(Brand.emberInk)
            }
            if let leave = leaveBy[event.id] {
                Label(LeaveByPlanner.label(leave, calendar: .current), systemImage: "figure.walk.departure")
                    .font(.body.weight(.semibold))
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // The same disc as on Today's rows; the name beside it says whose card it is.
            HStack(spacing: 12) {
                // At the largest text sizes the name has the room, so a long one isn't split
                // mid-word. The name says whose card it is.
                if !typeSize.isAccessibilitySize {
                    PersonAvatar(person: person, slot: slot)
                }
                Text(name).font(.title2.bold())
                Spacer()
                Button {
                    sharing = true
                } label: {
                    // At least 44 points each way, the smallest area the audit accepts for a tap.
                    Image(systemName: "square.and.arrow.up")
                        .font(.title3)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Share \(name)'s day")
            }
            if let stars = model.starLine(for: person) {
                // The star is the system's symbol, as in Settings, Stars, not a text glyph.
                Text("\(Image(systemName: "star.fill")) \(stars)")
                    .font(.title3.weight(.semibold))
                    .accessibilityLabel("Stars: \(stars)")
            }
            // One column for the times and one for the titles, so every title starts at the same
            // place whether its time reads "22:00", "All day" or "Thu 22:00". At the largest text
            // sizes the time goes above its title instead.
            if typeSize.isAccessibilitySize {
                ForEach(events) { event in
                    VStack(alignment: .leading, spacing: 2) {
                        time(event)
                        details(event)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityAddTraits(.isStaticText)
                    .accessibilityLabel(spoken(event))
                }
            } else {
                Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 12) {
                    ForEach(events) { event in
                        GridRow {
                            // Read as one line with the title beside it.
                            time(event).accessibilityHidden(true)
                            details(event)
                                .accessibilityElement(children: .ignore)
                                .accessibilityAddTraits(.isStaticText)
                                .accessibilityLabel(spoken(event))
                        }
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Surface.card, in: RoundedRectangle(cornerRadius: 16))
        .sheet(isPresented: $sharing) { DayShareSheet(person: person) }
    }
}
