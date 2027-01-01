#if os(iOS)
import EventKit
import InglenookCore
import SwiftUI
import UIKit

// The Board as a screen of its own, on an iPad standing on its charger (Michael, 30 Dec 2026). It is only
// ever up while Inglenook is locked, so nothing here reads the vault: what it shows is `DockedBoard`, worked
// out from what the widget may read. A tap can mark a check-in done, as on the widget, and nothing else.
// Leaving it shows the lock screen.

struct DockedBoardView: View {
    @Environment(AppModel.self) private var model
    /// The lock screen in the Board's place, once someone wants to go further.
    @State private var asking = false

    /// Siri, a Shortcut or a tapped notification brought something for Inglenook to open, which needs the lock.
    private var handedOver: Bool {
        let inbox = IntentInbox.shared
        return inbox.pendingPhrase != nil || inbox.pendingAsk != nil || inbox.pendingChore != nil || inbox.startTalking
            || inbox.pendingCapture != nil || ControlDoor.shared.wanted != nil || NotificationResponder.shared.pendingCheckIn != nil || WorkoutDesk.shared.opens
    }

    var body: some View {
        Group {
            if asking {
                DockedBoardUnlock { asking = false }
            } else {
                DockedBoardScreen(isWaiting: handedOver, open: ask)
            }
        }
        .onChange(of: handedOver, initial: true) { _, waiting in
            if waiting { ask() }
        }
    }

    private func ask() {
        guard !asking else { return }
        asking = true
        // The lock screen asks for Face ID by itself the first time. After one was cancelled it waits for a
        // tap, and this was that tap.
        if model.waitsForUnlockTap { Task { await model.unlock(byTap: true) } }
    }
}

/// The lock screen, with a way back. Left alone for a minute, the Board comes back by itself.
private struct DockedBoardUnlock: View {
    @Environment(AppModel.self) private var model
    let back: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            LockView()
            Button(action: back) {
                Text("Back to the Board")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .disabled(model.state == .unlocking)
            .padding([.horizontal, .bottom], 32)
        }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                guard !Task.isCancelled else { return }
                // Not while Face ID is asking, nor over what to do about a vault that can't be opened.
                if model.state != .unlocking, model.vaultFailure == nil {
                    back()
                    return
                }
            }
        }
    }
}

/// Lowers the screen's brightness for the evening and puts it back as it was.
@MainActor
private final class DockedLight {
    private var saved: CGFloat?

    func set(dim: Bool) {
        guard let screen = ScreenDimmer.activeScene?.screen else { return }
        if dim {
            if saved == nil { saved = screen.brightness }
            screen.brightness = min(screen.brightness, ScreenDimmer.dimmedBrightness)
        } else if let saved {
            self.saved = nil
            screen.brightness = saved
        }
    }
}

private struct DockedBoardScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Something was handed over and is still waiting for the lock.
    let isWaiting: Bool
    let open: () -> Void

    /// Read live and held here only, so it goes when the Board does.
    @State private var reading: DockedReading?
    /// Goes up each time there may be something new to read.
    @State private var reads = 0
    @State private var touchedAt: Date?
    @State private var scrolledAt: Date?
    @State private var charging = false
    @State private var width: CGFloat = 0
    @State private var light = DockedLight()
    @ScaledMetric(relativeTo: .largeTitle) private var clockSize: CGFloat = 120

    /// More than `DockedShift.most`, so what moves never meets the edge.
    private static let margin: CGFloat = 36
    private static let whole = "docked-board"

    /// Sideways, the day is on the left with the rest beside it. Upright, or at the largest text sizes, it is
    /// one column.
    private var sideBySide: Bool { width >= 900 && !typeSize.isAccessibilitySize }
    private var screen: DockedScreen { model.docked?.screen ?? .standard }

    var body: some View {
        // Each minute: the clock, what is next, whether it is evening, and the small move.
        TimelineView(.everyMinute) { context in
            let dim = screen.isDim(at: context.date, touchedAt: touchedAt, calendar: .current)
            page(now: context.date)
                // Dark in the evening whatever the iPad is set to, so the screen lights the room less.
                .environment(\.colorScheme, dim ? .dark : colorScheme)
                // Brightness is the iPad's, so it is put back whenever Inglenook isn't in front.
                .onChange(of: dim && scenePhase == .active, initial: true) { _, dims in light.set(dim: dims) }
                .onChange(of: context.date) { _, now in
                    // Twice an hour whatever happens, as the widget reads.
                    if Calendar.current.component(.minute, from: now) % 30 == 0 { reads += 1 }
                    refreshWeather()
                }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .task(id: reads) {
            // A sync changes many events at once: read them together.
            if reads > 0 { try? await Task.sleep(for: .milliseconds(500)) }
            guard !Task.isCancelled else { return }
            var fresh = await DockedReading.read()
            guard !Task.isCancelled else { return }
            // A UI test's ticks are only here, as nothing is written to disk.
            if model.isUITest { fresh.ledger = reading?.ledger ?? [] }
            reading = fresh
            refreshWeather()
        }
        .onReceive(NotificationCenter.default.publisher(for: .EKEventStoreChanged).receive(on: RunLoop.main)) { _ in reads += 1 }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in reads += 1 }
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.batteryStateDidChangeNotification).receive(on: RunLoop.main)) { _ in
            readPower()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { reads += 1 }
        }
        .onChange(of: screen.staysAwake(charging: charging), initial: true) { _, awake in
            if awake { ScreenAwake.hold(.docked) } else { ScreenAwake.release(.docked) }
        }
        .onAppear {
            UIDevice.current.isBatteryMonitoringEnabled = true
            readPower()
        }
        .onDisappear {
            UIDevice.current.isBatteryMonitoringEnabled = false
            ScreenAwake.release(.docked)
            light.set(dim: false)
        }
    }

    /// Each minute, and as Inglenook comes to the front: the model asks Apple Weather only once it is due, and
    /// never while Inglenook is behind another app.
    private func refreshWeather() {
        guard scenePhase == .active else { return }
        Task {
            if await model.refreshDockedWeather() { reading?.settings.docked = model.docked }
        }
    }

    /// Not known, as on a simulator, counts as not charging, so the iPad sleeps in its own time.
    private func readPower() {
        let state = UIDevice.current.batteryState
        charging = state == .charging || state == .full
    }

    private func page(now: Date) -> some View {
        let board = reading?.board(now: now)
        let shift = DockedShift.offset(at: now)
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    header(now, weekName: board?.weekName)
                    if let board { content(board, now: now) }
                }
                .padding(Self.margin)
                .frame(maxWidth: .infinity, alignment: .leading)
                .offset(x: shift.x, y: shift.y)
                .id(Self.whole)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { openButton }
            .onScrollPhaseChange { _, phase in
                if phase == .idle { scrolledAt = Date() }
            }
            // Someone looked further down and walked off: back to the top for the next person.
            .onChange(of: now) { _, now in
                guard let last = scrolledAt, now.timeIntervalSince(last) > DockedScreen.brightFor else { return }
                scrolledAt = nil
                proxy.scrollTo(Self.whole, anchor: .top)
            }
        }
        .background(Surface.page.ignoresSafeArea())
        // A touch anywhere brightens a dimmed screen for a minute.
        .simultaneousGesture(TapGesture().onEnded { touchedAt = Date() })
    }

    // MARK: The top

    private func header(_ now: Date, weekName: String?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(now, format: .dateTime.hour().minute())
                // As large as the text size asks for, and never wider than the screen.
                .font(.system(size: min(clockSize, max(72, width * 0.16)), weight: .bold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Text(now, format: .dateTime.weekday(.wide).day().month(.wide))
                .font(BrandLook.shared.display(.largeTitle, weight: .semibold))
            if let weekName {
                Text(weekName)
                    .font(.title2)
                    .foregroundStyle(Brand.inkMuted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("docked-time")
    }

    /// Always in view: it scrolled away with the page, and is the only way out of the Board (30 Dec 2026).
    private var openButton: some View {
        Button(action: open) {
            Label(isWaiting ? "Open Inglenook, something is waiting" : "Open Inglenook", systemImage: "lock")
                .font(.title3)
                // Ink, as the accent on a button's own grey is under 4.5 to 1.
                .foregroundStyle(Color.primary)
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
        .accessibilityHint("Asks for Face ID, Touch ID or your passcode")
        .accessibilityIdentifier("docked-open")
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(Surface.page)
        .overlay(alignment: .top) { Divider() }
    }

    // MARK: What it may show

    @ViewBuilder private func content(_ board: DockedBoard, now: Date) -> some View {
        if let forecast = board.forecast { weather(board, forecast, now: now) }
        if board.level == .details {
            if sideBySide, hasSide(board) {
                HStack(alignment: .top, spacing: 28) {
                    VStack(alignment: .leading, spacing: 28) { days(board, now: now) }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    VStack(alignment: .leading, spacing: 28) { side(board) }
                        .frame(width: width * 0.36, alignment: .leading)
                }
            } else {
                days(board, now: now)
                side(board)
            }
        } else {
            if let unreadable = board.unreadable { Text(unreadable).font(.title2).boardCard() }
            if !board.counts.isEmpty { counts(board.counts) }
            if !board.checkIns.isEmpty { checkIns(board.checkIns) }
        }
        ForEach(board.notes + [board.hint].compactMap { $0 }, id: \.self) { note in
            Text(note)
                .font(.title3)
                .foregroundStyle(Brand.inkMuted)
        }
    }

    /// The last forecast, with its age when a newer one should have come, and Apple's mark and link, which
    /// WeatherKit asks for wherever the weather shows. Never where it is for.
    private func weather(_ board: DockedBoard, _ forecast: DockedForecast, now: Date) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 28))
        return layout {
            if let today = board.weatherToday { weatherDay("Today", today) }
            if let tomorrow = board.weatherTomorrow { weatherDay("Tomorrow", tomorrow) }
            if let age = forecast.age(now: now, calendar: .current, time: { $0.formatted(.dateTime.hour().minute()) }) {
                Text(age)
                    .font(.title3)
                    .foregroundStyle(Brand.inkMuted)
            }
            AppleWeatherLink()
        }
    }

    private func weatherDay(_ name: String, _ day: WeatherDay) -> some View {
        Label {
            Text("\(name) \(day.short)")
        } icon: {
            Image(systemName: day.symbol).foregroundStyle(Brand.inkMuted)
        }
        .font(.title2)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityLabel("\(name): \(day.spoken)")
    }

    private func hasSide(_ board: DockedBoard) -> Bool {
        !board.checkIns.isEmpty || !board.meals.isEmpty || !board.chores.isEmpty || !board.bills.isEmpty
    }

    @ViewBuilder private func days(_ board: DockedBoard, now: Date) -> some View {
        if let unreadable = board.unreadable {
            Text(unreadable).font(.title2).boardCard()
        } else {
            let today = Calendar.current.startOfDay(for: now)
            if !board.next.isEmpty { next(board) }
            BoardSection("Today") {
                events(board.today, more: board.moreToday, note: board.todayNote, on: today, board: board, now: now)
            }
            BoardSection("Tomorrow") {
                events(board.tomorrow, more: board.moreTomorrow, note: board.tomorrowNote,
                       on: Calendar.current.date(byAdding: .day, value: 1, to: today) ?? today, tomorrow: true, board: board, now: now)
            }
        }
    }

    /// What starts next, in the largest type after the clock.
    private func next(_ board: DockedBoard) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(board.nextHeading)
                .font(.title3)
                .foregroundStyle(Brand.inkMuted)
                .accessibilityAddTraits(.isHeader)
            ForEach(board.next) { event in
                VStack(alignment: .leading, spacing: 2) {
                    Text(event.title).font(.largeTitle.bold())
                    Text("\(EventRowStyle.names(for: event)), \(event.start.formatted(.dateTime.hour().minute()))")
                        .font(.title2.monospacedDigit())
                        .foregroundStyle(Brand.inkMuted)
                }
                .accessibilityElement(children: .combine)
            }
        }
        .boardCard()
    }

    private func events(_ events: [FamilyEvent], more: Int, note: String?, on day: Date, tomorrow: Bool = false, board: DockedBoard,
                        now: Date) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if let note { Text(note).font(.title2) }
            ForEach(events) { event in
                if event.id != events.first?.id { Divider() }
                DayEventLine(event: event, now: now, scale: .room, clashes: board.clashes, tomorrow: tomorrow, day: day,
                             leaveTime: board.leaveBy[event.id], people: board.people)
                    .accessibilityAddTraits(.isStaticText)
            }
            if more > 0 { andMore(more) }
        }
        .boardCard()
    }

    private func andMore(_ count: Int) -> some View {
        Text("And \(count) more")
            .font(.title3)
            .foregroundStyle(Brand.inkMuted)
    }

    @ViewBuilder private func side(_ board: DockedBoard) -> some View {
        if !board.checkIns.isEmpty { checkIns(board.checkIns) }
        if !board.meals.isEmpty { meals(board.meals) }
        if !board.chores.isEmpty { chores(board) }
        if !board.bills.isEmpty { bills(board.bills) }
    }

    /// Each a button, as on the widget: a tap writes one line to the check-in ledger and nothing else (rule 10).
    private func checkIns(_ items: [LockScreenCheckIn]) -> some View {
        BoardSection("Check-ins") {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(items) { item in
                    Button {
                        tick(item)
                    } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Image(systemName: "circle")
                                .foregroundStyle(Brand.tileInk)
                                .accessibilityHidden(true)
                            Text(item.title ?? "Check-in")
                                .multilineTextAlignment(.leading)
                        }
                        .font(.title2)
                        .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Mark done: \(item.title ?? "Check-in")")
                }
            }
            .boardCard()
        }
    }

    private func tick(_ item: LockScreenCheckIn) {
        let line = CheckInLedger.Line(checkIn: item.checkIn, day: item.day, at: Date())
        // A UI test writes nothing to disk.
        guard !model.isUITest else {
            reading?.ledger.append(line)
            return
        }
        Task {
            // It stays, still asking, if the line couldn't be written.
            if await CheckInTick.record(checkInID: item.checkIn, day: item.day) { reading?.ledger.append(line) }
        }
    }

    private func meals(_ meals: [WidgetMeal]) -> some View {
        BoardSection("Meals") {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(meals) { meal in
                    if meal.id != meals.first?.id { Divider() }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(meal.label).font(.title3).foregroundStyle(Brand.inkMuted)
                        Text(meal.title).font(.title)
                        if let with = meal.with { Text(with).font(.title3).foregroundStyle(Brand.inkMuted) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .ignore)
                    .accessibilityAddTraits(.isStaticText)
                    .accessibilityLabel(meal.spoken)
                }
            }
            .boardCard()
        }
    }

    /// To read, not to tick: a chore is ticked off in Inglenook, after Face ID.
    private func chores(_ board: DockedBoard) -> some View {
        BoardSection("Chores") {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(board.chores) { chore in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Image(systemName: chore.isDone ? "checkmark.circle.fill" : "circle")
                            .font(.title2)
                            .foregroundStyle(chore.isDone ? Brand.tileInk : Brand.inkMuted)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(chore.title).font(.title2)
                            if let person = chore.person {
                                Text(person).font(.title3).foregroundStyle(Brand.inkMuted)
                            }
                        }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityAddTraits(.isStaticText)
                    .accessibilityLabel([chore.title, chore.person, chore.isDone ? "Done" : nil].compactMap { $0 }.joined(separator: ", "))
                }
                if board.moreChores > 0 { andMore(board.moreChores) }
            }
            .boardCard()
        }
    }

    /// The bills widget's words: what is due and when, never how much.
    private func bills(_ lines: [BillsBoard.Line]) -> some View {
        BoardSection("Coming up") {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(lines) { line in
                    VStack(alignment: .leading, spacing: 0) {
                        Text(line.title).font(.title2)
                        Text(line.when).font(.title3).foregroundStyle(Brand.inkMuted)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .boardCard()
        }
    }

    // MARK: Counts only

    private func counts(_ counts: [DockedBoard.Count]) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            ForEach(counts) { count in
                HStack(alignment: .firstTextBaseline, spacing: 16) {
                    Image(systemName: Self.symbol(for: count.kind))
                        .foregroundStyle(count.kind == .clashes ? Brand.emberInk : Brand.tileInk)
                        .accessibilityHidden(true)
                    Text(count.text)
                }
                .font(.largeTitle)
            }
        }
        .boardCard()
    }

    private static func symbol(for kind: DockedBoard.Count.Kind) -> String {
        switch kind {
        case .today: "calendar"
        case .clashes: "exclamationmark.triangle.fill"
        case .next: "clock"
        case .tomorrow: "sunrise"
        case .meals: "fork.knife"
        case .chores: "checklist"
        case .bills: "doc.text"
        }
    }
}
#endif
