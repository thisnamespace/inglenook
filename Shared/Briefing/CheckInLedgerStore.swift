import Foundation
import InglenookCore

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
            return true
        } catch {
            return false
        }
    }
}
