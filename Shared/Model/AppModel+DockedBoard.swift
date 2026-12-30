import Foundation
import InglenookCore
#if os(iOS)
import EventKit
import UIKit
#endif

/// The Board as a screen of its own, on an iPad (Michael, 30 Dec 2026). Putting it up locks Inglenook, so
/// the key and everything decrypted leave memory as they do at any lock, and `DockedBoardView` shows what
/// the widget may show, read as the widget reads it. Nothing more is kept outside the vault: only that it
/// is up, how it behaves, and with Weather on its forecast (`LockScreenDocked`).
extension AppModel {
    /// After Face ID: the Board is no longer up, and the file outside the vault stops saying so.
    func dockedBoardEnded() {
        guard let up = docked else { return }
        docked = nil
        // The weather asked for while it was up goes into the Sent log, a line for each day, and is saved before
        // the file that held it is cleared. Stopped in between, the next unlock counts nothing twice.
        if !up.requests.isEmpty {
            update { $0.recordDockedWeather(up, calendar: .current) }
            saveNow()
        }
        guard !isUITest else { return }
        var outside = LockScreenStore.load()
        guard outside.docked != nil else { return }
        outside.docked = nil
        LockScreenStore.save(outside)
    }

    #if os(iOS)
    /// Only an iPad offers it: an iPhone has StandBy, and a Mac its own screen.
    static var offersDockedBoard: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    /// The Board was up when Inglenook last stopped, so it opens on it, still locked.
    static func dockedAtLaunch() -> LockScreenDocked? {
        guard offersDockedBoard else { return nil }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-InglenookUITestMode") {
            return DockedSeed.isUp ? LockScreenDocked(screen: DockedSeed.screen, since: Date()) : nil
        }
        #endif
        return LockScreenStore.load().docked
    }

    /// What it may show now: the briefing's level, or Off with Calendars switched off.
    var dockedLevel: BriefingLevel { vault.lockScreenSettings.level }

    func setDockedScreen(_ change: (inout DockedScreen) -> Void) {
        update { change(&$0.app.dockedScreen) }
    }

    /// Where the app's own forecast is for, if it knows without looking it up. Rounded before it is kept.
    private var knownPoint: GeoPoint? {
        if let home = vault.travel.home { return home.point }
        let area = vault.profiles.homeArea.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let found = weatherAreaFound, !area.isEmpty, found.name == area else { return nil }
        return found.point
    }

    /// Puts the Board up and locks Inglenook. The file outside the vault is written first, while the vault
    /// is still open to write it from, so the screen starts with the meals and check-ins as they are now.
    func showDockedBoard() {
        guard Self.offersDockedBoard, state == .unlocked else { return }
        var outside = lockScreenNow
        guard outside.level != .off else { return }
        let now = Date()
        // It starts with what the app already has. Asking for more is `refreshDockedWeather`.
        let forecast = DockedForecast.make(weatherOn: weatherOn, level: outside.level, days: weatherDays, fetched: weatherFetched,
                                           now: now, calendar: .current)
        let up = LockScreenDocked(screen: vault.app.dockedScreen, since: now, forecast: forecast, point: weatherOn ? knownPoint : nil)
        outside.docked = up
        if !isUITest { LockScreenStore.save(outside) }
        docked = up
        lock()
        #if DEBUG
        lockForTest()
        #endif
    }
    #endif
}

#if os(iOS)
/// What the docked Board shows, read once: the small file outside the vault, the calendar and Reminders.
/// The same reads the widget and Siri make while Inglenook is locked, and held in memory only.
struct DockedReading: Sendable {
    var settings: LockScreenSettings
    /// Nil when iOS won't let the calendars be read.
    var events: [FamilyEvent]?
    /// Nil when Reminders are off in Inglenook.
    var reminders: [FamilyReminder]?
    var remindersReadable = true
    var ledger: [CheckInLedger.Line] = []

    func board(now: Date) -> DockedBoard {
        DockedBoard.build(now: now, settings: settings, events: events, reminders: reminders, remindersReadable: remindersReadable,
                          ledger: ledger, calendar: .current)
    }

    static func read(now: Date = Date()) async -> DockedReading {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-InglenookUITestMode") { return DockedSeed.reading(now: now) }
        #endif
        let settings = LockScreenStore.load()
        guard settings.level != .off else { return DockedReading(settings: settings, events: []) }
        var reading = DockedReading(settings: settings, events: BriefingReader.widgetSnapshot(settings: settings, now: now)?.events)
        if settings.remindersReadable {
            reading.remindersReadable = ReminderReader.allowed
            reading.reminders = await ReminderReader.current(store: EKEventStore(), personTags: settings.personTags, now: now,
                                                             leavingOut: settings.onlyMe)
        }
        reading.ledger = CheckInLedgerStore.peek()
        return reading
    }
}
#endif

#if DEBUG && os(iOS)
/// The docked Board for UI tests and screenshots, on an iPad: "-InglenookSeedDocked" beside
/// "-InglenookUITestMode -InglenookSeedBoard" opens on it, with that seed's invented day. Nothing is read
/// from the calendar or written to disk.
/// - "-InglenookDockedLevel summary" (or `details`, which it starts at, or `off`): what may show outside the
///   lock. Without "-InglenookSeedDocked" it sets the briefing's level, so a test can put the Board up itself.
/// - "-InglenookDockedDim": as in the evening, whatever the time. Without it a test's screen never dims.
/// - "-InglenookSeedQuiet" and "-InglenookSeedBills" work as they do on the Board.
enum DockedSeed {
    private static var arguments: [String] { ProcessInfo.processInfo.arguments }

    static var isUp: Bool { arguments.contains("-InglenookSeedDocked") }

    static var level: BriefingLevel? {
        guard let flag = arguments.firstIndex(of: "-InglenookDockedLevel"), flag + 1 < arguments.count else { return isUp ? .details : nil }
        return BriefingLevel(rawValue: arguments[flag + 1])
    }

    /// Dim all day but its last minute, or never.
    static var screen: DockedScreen {
        arguments.contains("-InglenookDockedDim")
            ? DockedScreen(dims: true, dimFrom: 0, dimUntil: DockedScreen.minutesInADay - 1) : DockedScreen(dims: false)
    }

    /// An invented one from two hours ago, so its age shows too.
    private static func forecast(now: Date) -> DockedForecast? {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        let days = (0..<3).compactMap { offset -> WeatherDay? in
            calendar.date(byAdding: .day, value: offset, to: today).map {
                offset == 0 ? WeatherDay(date: $0, symbol: "cloud.rain", words: "Rain", high: 8, low: 3, rainChance: 0.7)
                    : WeatherDay(date: $0, symbol: "sun.max", words: "Clear", high: 10, low: 2, rainChance: 0.1)
            }
        }
        return DockedForecast.make(weatherOn: true, level: level ?? .details, days: days, fetched: now.addingTimeInterval(-2 * 60 * 60),
                                   now: now, calendar: calendar)
    }

    static func reading(now: Date) -> DockedReading {
        var vault = BoardSeed.vault(.fresh, now: now)
        vault.briefing = BriefingSettings(level: level ?? .details)
        var outside = vault.lockScreenSettings
        guard outside.level != .off else { return DockedReading(settings: outside, events: []) }
        outside.meals = vault.meals.lockScreenMeals(people: vault.profiles.people, level: outside.level, now: now, calendar: .current)
        let reminders = vault.onlyMe.forOthers(BoardSeed.reminders(now: now))
        outside.bills = BillsBoard.outside(DueRules.items(in: reminders, extras: vault.due), level: outside.level, now: now, calendar: .current)
        outside.docked = LockScreenDocked(screen: screen, since: now, forecast: BoardSeed.isQuiet ? nil : forecast(now: now))
        if !BoardSeed.isQuiet {
            outside.checkIns = [LockScreenCheckIn(checkIn: "seed-fed", day: CheckInPlanner.stamp(now, .current), from: now.addingTimeInterval(-60),
                                                  title: outside.level == .details ? "Have you fed the fish?" : nil)]
        }
        return DockedReading(settings: outside, events: vault.onlyMe.forOthers(BoardSeed.events(now: now)), reminders: reminders)
    }
}
#endif
