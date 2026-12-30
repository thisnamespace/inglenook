import Foundation
import InglenookCore
import UserNotifications
#if os(iOS)
import WidgetKit
#endif

/// The ledger's file, beside `lockscreen.json`. Plain file reading and writing, so the widget can
/// add a line too. No vault, no keys, no network (rule 11).
enum CheckInLedgerStore {
    static var fileURL: URL {
        LockScreenStore.fileURL.deletingLastPathComponent().appendingPathComponent("checkin-ledger.jsonl")
    }

    /// Lines moved aside while Inglenook writes them to the vault.
    private static var takingURL: URL { fileURL.appendingPathExtension("taking") }
    private static var movingURL: URL { fileURL.appendingPathExtension("moving") }

    /// Adds a line to the end of the file. False when it couldn't be written, as before the phone's
    /// first unlock after a restart, or when the file is full.
    @discardableResult
    static func append(_ line: CheckInLedger.Line) -> Bool {
        let url = fileURL, files = FileManager.default
        let data = CheckInLedger.encode(line)
        try? files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !files.fileExists(atPath: url.path) {
            return write(data, to: url)
        }
        let size = (try? files.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
        // Nothing pressed on the lock screen can grow the file without end.
        guard size < CheckInLedger.most * data.count, let handle = try? FileHandle(forWritingTo: url) else { return false }
        defer { try? handle.close() }
        do {
            try handle.seekToEnd()
            try handle.write(contentsOf: data)
            // A file written before files were marked is marked now.
            BackupExclusion.exclude(url)
            return true
        } catch {
            return false
        }
    }

    /// The lines waiting, moved aside first so a press that lands meanwhile starts a new file and
    /// isn't lost. Call `clearTaken()` once they are in the vault; until then they are returned
    /// again, which is harmless: a day already answered is passed over.
    static func take() -> [CheckInLedger.Line] {
        let files = FileManager.default
        var data = (try? Data(contentsOf: takingURL)) ?? Data()
        // Left from a take that was cut short.
        fold(into: &data)
        if (try? files.moveItem(at: fileURL, to: movingURL)) != nil { fold(into: &data) }
        return CheckInLedger.lines(from: data)
    }

    /// The lines waiting, left where they are: what the widget and Siri read to see what is ticked.
    static func peek() -> [CheckInLedger.Line] {
        var data = (try? Data(contentsOf: takingURL)) ?? Data()
        for url in [movingURL, fileURL] {
            if let more = try? Data(contentsOf: url) { data.append(more) }
        }
        return CheckInLedger.lines(from: data)
    }

    static func clearTaken() {
        try? FileManager.default.removeItem(at: takingURL)
    }

    /// Erase everything: the file and anything moved aside.
    static func erase() {
        for url in [fileURL, takingURL, movingURL] { try? FileManager.default.removeItem(at: url) }
    }

    private static func fold(into data: inout Data) {
        guard let moved = try? Data(contentsOf: movingURL) else { return }
        data.append(moved)
        if write(data, to: takingURL) { try? FileManager.default.removeItem(at: movingURL) }
    }

    private static func write(_ data: Data, to url: URL) -> Bool {
        do {
            #if os(iOS)
            // Writable after the phone's first unlock, like `lockscreen.json`.
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            #else
            try data.write(to: url, options: [.atomic])
            #endif
            // In no backup, like `lockscreen.json`.
            BackupExclusion.exclude(url)
            return true
        } catch {
            return false
        }
    }
}

/// Done without unlocking, from a notification, the widget or Siri.
enum CheckInTick {
    /// Cancels a check-in's alarm for a day, by its id. The app sets this at launch.
    nonisolated(unsafe) static var cancelAlarm: (@Sendable (_ checkInID: String, _ day: String) async -> Void)?

    /// Tells the watch, once a line is written. The app sets this at launch.
    nonisolated(unsafe) static var recorded: (@Sendable () async -> Void)?

    /// Adds the line to the ledger, then clears that check-in's asks for the day, showing and still
    /// to come, by the id and day they carry, and its alarm. False when the line couldn't be
    /// written, and then the asks and the alarm are left alone to keep asking.
    static func record(checkInID: String, day: String, at: Date = Date()) async -> Bool {
        guard CheckInLedgerStore.append(CheckInLedger.Line(checkIn: checkInID, day: day, at: at)) else { return false }
        await cancelAlarm?(checkInID, day)
        let center = UNUserNotificationCenter.current()
        func matches(_ content: UNNotificationContent) -> Bool {
            content.userInfo["checkIn"] as? String == checkInID && content.userInfo["day"] as? String == day
        }
        let pending = await center.pendingNotificationRequests().filter { matches($0.content) }.map(\.identifier)
        center.removePendingNotificationRequests(withIdentifiers: pending)
        let delivered = await center.deliveredNotifications().filter { matches($0.request.content) }.map(\.request.identifier)
        center.removeDeliveredNotifications(withIdentifiers: delivered)
        #if os(iOS)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
        await recorded?()
        return true
    }

    /// The check-ins due today and not yet ticked, from the file outside the vault.
    static func waiting(now: Date = Date(), started: Bool = false) -> [LockScreenCheckIn] {
        CheckInPlanner.waiting(LockScreenStore.load().checkIns ?? [], ledger: CheckInLedgerStore.peek(), now: now,
                               started: started, calendar: .current)
    }
}
