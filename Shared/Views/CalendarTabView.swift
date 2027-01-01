import InglenookCore
import SwiftUI

// Calendar (Michael, 30 Dec 2026): Day, Week and Everyone, in place of Today's own screen, the Board and This week
// on Home. It opens on the week. Finding a time, sharing the day and Calendar's own settings are in its menu, and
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
    @Binding var shows: CalendarShow
    /// The day on show, which Day, Week and Everyone share. Nil for today. In memory only.
    @State private var day: Date?
    @State private var sheet: CalendarSheet?
    @State private var namingWeeks = false
    /// Held while Everyone is on screen, for an iPad left open in the kitchen.
    @State private var keepsAwake = false

    private var calendarOn: Bool { model.vault.policy.allows(.read, on: .calendar) }

    var body: some View {
        NavigationStack {
            Group {
                switch shows {
                case .day: CalendarDayView(chosenDay: $day, goToDate: { sheet = .goToDate })
                case .week: CalendarWeekView(day: $day)
                case .everyone: EveryoneView(chosenDay: $day)
                }
            }
            // One title on all three, and each says its day or week on its own page, so the control under the bar stays put.
            .navigationTitle(MainPlace.calendar.title)
            .safeAreaInset(edge: .top, spacing: 0) { CalendarShowPicker(shows: $shows) }
            // Whichever way it is shown, for an event added, changed or deleted here.
            .saysWhatHappened()
            // The same ground as the lists on the other tabs, with the cards raised on it.
            .background(Surface.page)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            // Held while Everyone is on screen, and held again on coming back from another tab.
            .onChange(of: keepsAwake) { _, on in ScreenAwake.board(keepOn: on, onScreen: shows == .everyone) }
            .onChange(of: shows) { _, now in ScreenAwake.board(keepOn: keepsAwake, onScreen: now == .everyone) }
            .onAppear { ScreenAwake.board(keepOn: keepsAwake, onScreen: shows == .everyone) }
            .onDisappear { ScreenAwake.board(keepOn: keepsAwake, onScreen: false) }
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
                        // The day moves to the one the event is on, so it is there to see.
                        EventEditorView(seed: seed, onSaved: { show($0) })
                    case .goToDate:
                        GoToDateSheet(day: day ?? Date()) { picked in
                            show(picked)
                            shows = .day
                        }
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
                if shows == .day {
                    Button("Hear the day", systemImage: "speaker.wave.2") { model.hear(.morning) }
                        .accessibilityHint("Says the day aloud, in under a minute")
                }
            }
            #if os(iOS)
            if shows == .everyone { Toggle("Keep screen on", systemImage: "sun.max", isOn: $keepsAwake) }
            #endif
            Divider()
            Button("Week names", systemImage: "textformat.abc") { namingWeeks = true }
        } label: {
            Label("Calendar choices", systemImage: "ellipsis.circle")
        }
        .accessibilityIdentifier("calendar-menu")
    }
}

/// Day, Week or Everyone, over the page. A segmented control stays small while the text round it grows, so at the
/// accessibility sizes it is a menu that says which is on show.
private struct CalendarShowPicker: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Binding var shows: CalendarShow

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                Menu {
                    ForEach(CalendarShow.allCases) { show in
                        Button { shows = show } label: {
                            if show == shows { Label(show.title, systemImage: "checkmark") } else { Text(show.title) }
                        }
                    }
                } label: {
                    HStack(spacing: 8) {
                        Text(shows.title).foregroundStyle(Color.primary)
                        Spacer(minLength: 8)
                        Image(systemName: "chevron.up.chevron.down").accessibilityHidden(true)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.bordered)
                .accessibilityLabel("Show")
                .accessibilityValue(shows.title)
            } else {
                Picker("Show", selection: $shows) {
                    ForEach(CalendarShow.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: 560)
            }
        }
        .accessibilityIdentifier("calendar-show")
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(Brand.page)
    }
}

/// The week, a day under a day on an iPhone and seven columns where there is room. A tap on an event opens it.
private struct CalendarWeekView: View {
    @Environment(AppModel.self) private var model
    @Binding var day: Date?
    @State private var viewing: FamilyEvent?

    var body: some View {
        GeometryReader { proxy in
            ScrollViewReader { reader in
                ScrollView {
                    WeekBoardView(width: max(proxy.size.width - 32, 0), now: Date(), open: { viewing = $0 }, day: $day)
                        .padding()
                }
                .refreshable { await model.refresh() }
                // A day picked in Day or Everyone is in view here too, once the week has its events.
                .task {
                    guard let day else { return }
                    try? await Task.sleep(for: .milliseconds(100))
                    // Only as far as it takes, so a week that shows it already stays at its top.
                    reader.scrollTo(day)
                }
            }
        }
        .opensEvents($viewing)
    }
}
