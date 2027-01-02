import InglenookCore
import SwiftUI

// Calendar (Pip, 2 Jan 2027): one day at a time, with the names over it to choose whose events show, in place of Day,
// Week and Everyone. Any other day is on the week over it. Finding a time, sharing the day and Calendar's own settings are in its menu, and
// plus adds an event on the day on show.

/// A sheet over Calendar.
private enum CalendarSheet: Identifiable {
    case newEvent(EditorSeed), goToDate, findTime, shareDay

    var id: String {
        switch self {
        case .newEvent(let seed): "event \(seed.id)"
        case .goToDate: "go to date"
        case .findTime: "find a time"
        case .shareDay: "share the day"
        }
    }
}

struct CalendarTabView: View {
    @Environment(AppModel.self) private var model
    /// The day on show. Nil for today. In memory only.
    @State private var day: Date?
    /// Whose events show. In memory only, so after a lock it is everyone's again.
    @State private var whose = WhoseEvents()
    @State private var sheet: CalendarSheet?
    @State private var namingWeeks = false

    private var calendarOn: Bool { model.vault.policy.allows(.read, on: .calendar) }

    var body: some View {
        NavigationStack {
            let choices = calendarOn ? WhoseEvents.choices(people: model.vault.everyone) : []
            CalendarDayView(chosenDay: $day, whose: whose.among(choices), choices: choices, goToDate: { sheet = .goToDate })
                .navigationTitle(MainPlace.calendar.title)
                .safeAreaInset(edge: .top, spacing: 0) {
                    // Nobody to choose between until the family has people.
                    if !choices.isEmpty { WhoseEventsBar(choices: choices, whose: $whose) }
                }
                // For an event added, changed or deleted here.
                .saysWhatHappened()
                // The same ground as the lists on the other tabs, with the cards raised on it.
                .background(Surface.page)
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .solidHeader()
                .settingsWithinReach()
                .yourFaceInBar()
                .toolbar {
                    // The way back from another day, in words, only while one is on show.
                    if calendarOn, let day, !Calendar.current.isDateInToday(day) {
                        ToolbarItem(placement: .navigation) {
                            Button("Today") { self.day = nil }
                                .accessibilityIdentifier("today.back")
                                .accessibilityHint("Goes back to today")
                        }
                    }
                    ToolbarItemGroup(placement: .primaryAction) {
                        menu
                        if calendarOn {
                            Button {
                                // On the day on show, so an event for Saturday starts on Saturday.
                                sheet = .newEvent(EditorSeed(draft: model.blankDraft(on: day ?? Date())))
                            } label: {
                                Label("Add event", systemImage: "plus")
                            }
                            .keyboardShortcut("n")
                        }
                    }
                }
                .navigationDestination(isPresented: $namingWeeks) { WeekNamesView() }
                .sheet(item: $sheet) { sheet in
                    Group {
                        switch sheet {
                        case .newEvent(let seed):
                            // The day moves to the one the event is on, and everyone's show, so it is there to see.
                            EventEditorView(seed: seed, onSaved: { saved in
                                whose = WhoseEvents()
                                show(saved)
                            })
                        case .goToDate:
                            GoToDateSheet(day: day ?? Date()) { show($0) }
                        case .findTime: FindTimeView().onDisappear { Task { await model.refresh() } }
                        case .shareDay: DayShareSheet()
                        }
                    }
                    .talksInFront()
                }
                // Test mode only: "-InglenookOpenSettings weeknames" opens that page here, for a screenshot.
                .opensAskedScreen(in: .calendar)
                .reopensKeptPlace()
        }
    }

    private func show(_ picked: Date) {
        day = WeekStrip.kept(picked, now: Date(), calendar: .current)
    }

    private var menu: some View {
        Menu {
            if calendarOn {
                Button("Find a time", systemImage: "calendar.badge.clock") { sheet = .findTime }
                    .accessibilityHint("Finds when everyone is free")
                Button("Share the day", systemImage: "square.and.arrow.up") { sheet = .shareDay }
                Button("Go to date", systemImage: "calendar") { sheet = .goToDate }
                Button("Hear the day", systemImage: "speaker.wave.2") { model.hear(.morning) }
                    .accessibilityHint("Says the day aloud, in under a minute")
            }
            Divider()
            Button("Week names", systemImage: "textformat.abc") { namingWeeks = true }
        } label: {
            Label("Calendar choices", systemImage: "ellipsis.circle")
        }
        .accessibilityIdentifier("calendar-menu")
    }
}

/// Whose events show, over the day: Everyone, each person, and what is for the whole family. A tap on a name adds it or
/// takes it off. At the accessibility sizes it is a menu that says who is on show.
private struct WhoseEventsBar: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let choices: [WhoseEvents.Choice]
    @Binding var whose: WhoseEvents

    /// Without anyone picked who has since left the family.
    private var shown: WhoseEvents { whose.among(choices) }

    private func tap(_ choice: WhoseEvents.Choice) {
        var next = shown
        next.tap(choice)
        whose = next
    }

    private func title(_ choice: WhoseEvents.Choice) -> String {
        switch choice {
        case .everyone: EventRowStyle.everyone
        case .person(let name): name
        case .wholeFamily: "Whole family"
        }
    }

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize { menu } else { names }
        }
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(Brand.page)
    }

    private var names: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(choices) { choice in
                    let isOn = shown.isOn(choice)
                    Button { tap(choice) } label: {
                        Text(title(choice))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(isOn ? Brand.onTile : Color.primary)
                            .padding(.horizontal, 14)
                            .frame(minHeight: 44)
                            .background(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(Surface.card), in: Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                    .accessibilityIdentifier("whose-\(choice.id)")
                }
            }
            .padding(.horizontal, 16)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Whose events")
        .accessibilityIdentifier("calendar-whose")
    }

    private var menu: some View {
        Menu {
            ForEach(choices) { choice in
                Button { tap(choice) } label: {
                    if shown.isOn(choice) { Label(title(choice), systemImage: "checkmark") } else { Text(title(choice)) }
                }
            }
        } label: {
            HStack(spacing: 8) {
                Text(words).foregroundStyle(Color.primary)
                Spacer(minLength: 8)
                Image(systemName: "chevron.up.chevron.down").accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.bordered)
        .accessibilityLabel("Whose events")
        .accessibilityValue(words)
        .accessibilityIdentifier("calendar-whose")
        .padding(.horizontal, 16)
    }

    private var words: String { shown.words(in: choices).map { $0.prefix(1).uppercased() + $0.dropFirst() } ?? EventRowStyle.everyone }
}
