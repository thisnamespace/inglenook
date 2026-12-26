import Foundation
import Testing
@testable import InglenookCore

/// Nothing Inglenook writes goes into a backup, and Settings says when the last encrypted copy was
/// made and suggests another now and then.
@Suite("Backups and the encrypted copy")
struct BackupsTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func aFileIsMarkedForNoBackup() throws {
        #if canImport(Darwin)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("lockscreen.json")
        try Data("{}".utf8).write(to: file)
        #expect(BackupExclusion.isExcluded(file) == false)
        #expect(BackupExclusion.exclude(file))
        #expect(BackupExclusion.isExcluded(file) == true)
        #else
        #expect(BackupExclusion.exclude(URL(fileURLWithPath: "/tmp/none")) == false)
        #endif
    }

    @Test func aCopyIsSuggestedOnlyWhenThereIsSomethingToKeep() {
        #expect(!EncryptedCopyReminder.hasSomethingToKeep(.fresh))
        #expect(!EncryptedCopyReminder.isDue(last: nil, hasSomethingToKeep: false, now: now))
        var vault = Vault()
        vault.memory.append(MemoryItem(text: "Ottilie swims on Tuesdays", origin: .user))
        #expect(EncryptedCopyReminder.hasSomethingToKeep(vault))
        #expect(EncryptedCopyReminder.isDue(last: nil, hasSomethingToKeep: true, now: now))
        // What a copy never carries, such as the Sent log, doesn't count.
        var logged = Vault()
        logged.record(EgressRecord(host: "api.anthropic.com", purpose: "Ask", sources: [], bytesSent: 1))
        #expect(!EncryptedCopyReminder.hasSomethingToKeep(logged))
    }

    @Test func aCopyIsSuggestedAgainAfterThirtyDays() {
        let days = Double(EncryptedCopyReminder.suggestAfterDays)
        #expect(!EncryptedCopyReminder.isDue(last: now.addingTimeInterval(-(days - 1) * 86_400), hasSomethingToKeep: true, now: now))
        #expect(EncryptedCopyReminder.isDue(last: now.addingTimeInterval(-(days + 1) * 86_400), hasSomethingToKeep: true, now: now))
    }

    @Test func settingsShowsTheDateOfTheLastCopy() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        #expect(EncryptedCopyReminder.rowValue(last: nil, calendar: calendar) == "None yet")
        #expect(EncryptedCopyReminder.rowValue(last: now, calendar: calendar) == "Made 15 Jan 2027")
        #expect(EncryptedCopyReminder.rowValue(last: now, due: true, calendar: calendar) == "Made 15 Jan 2027, time for another")
        let status = EncryptedCopyReminder.status(last: now, hasSomethingToKeep: true, now: now.addingTimeInterval(40 * 86_400),
                                                  calendar: calendar)
        #expect(status.hasPrefix("Your last copy was made on 15 Jan 2027."))
        #expect(status.contains("now and then"))
        #expect(!EncryptedCopyReminder.status(last: now, hasSomethingToKeep: true, now: now, calendar: calendar).contains("now and then"))
    }

    /// The date belongs to this device, like the Sent log: a copy doesn't carry it, and restoring
    /// one keeps this device's.
    @Test func theDateStaysOnThisDevice() throws {
        var vault = Vault()
        vault.lastEncryptedCopyAt = now
        #expect(vault.forAnotherDevice().lastEncryptedCopyAt == nil)
        #expect(vault.restoring(Vault()).lastEncryptedCopyAt == now)
        let back = try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault))
        #expect(back.lastEncryptedCopyAt == now)
    }
}
