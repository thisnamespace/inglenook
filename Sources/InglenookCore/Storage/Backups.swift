import Foundation

/// Nothing Inglenook writes goes into an iCloud or computer backup. The vault is sealed to a key
/// that never leaves this device, so a backup of it could never be opened; and the four files
/// outside the vault (rule 10) hold what the lock screen needs now, which a backup would only
/// carry to another phone. Each writer marks its file as it writes it.
public enum BackupExclusion {
    /// Marks a file or folder so no backup takes it. False when the mark couldn't be set, or on a
    /// system that has no such mark.
    @discardableResult
    public static func exclude(_ url: URL) -> Bool {
        #if canImport(Darwin)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var url = url
        return (try? url.setResourceValues(values)) != nil
        #else
        return false
        #endif
    }

    /// True once the file or folder is marked. Nil where it can't be told.
    public static func isExcluded(_ url: URL) -> Bool? {
        #if canImport(Darwin)
        return try? url.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup
        #else
        return nil
        #endif
    }
}

/// The encrypted copy is the only way to keep what Inglenook stores if a phone is lost, since the
/// vault is in no backup. Settings shows when the last one was made, and suggests a new one now and
/// then.
public enum EncryptedCopyReminder {
    /// How long after the last copy a new one is suggested.
    public static let suggestAfterDays = 30

    /// What Settings says about the vault and backups, beside the copy.
    public static let vaultBackupLine =
        "What Inglenook stores is in no iCloud or computer backup, and its key never leaves this device, so a backup can't bring it back. An encrypted copy is how you keep it."

    /// Added while this device keeps in step with the person's other devices (stage 3, switched
    /// off in this build): what travels between them is in their iCloud, sealed.
    public static let ownDevicesLine =
        "While your devices keep in step, what they share is also sealed in your iCloud, opened only on your devices. If you lose all of them, nothing can open it, so an encrypted copy is still how you keep it."

    /// The line for Settings, with the own-devices line when that is switched on.
    public static func vaultBackupLine(ownDevicesOn: Bool) -> String {
        ownDevicesOn ? vaultBackupLine + " " + ownDevicesLine : vaultBackupLine
    }

    /// True when a copy is worth suggesting: there is something to keep, and no copy yet, or the
    /// last is over `suggestAfterDays` old.
    public static func isDue(last: Date?, hasSomethingToKeep: Bool, now: Date = Date()) -> Bool {
        guard hasSomethingToKeep else { return false }
        guard let last else { return true }
        return now.timeIntervalSince(last) > Double(suggestAfterDays) * 86_400
    }

    /// True when the vault holds anything a copy would keep: anything beyond a fresh install,
    /// leaving out what a copy never carries.
    public static func hasSomethingToKeep(_ vault: Vault) -> Bool {
        vault.forAnotherDevice() != Vault.fresh.forAnotherDevice()
    }

    /// Settings' row: "Made 20 Dec 2026", or that none has been made, and when one is due, that it is.
    public static func rowValue(last: Date?, due: Bool = false, calendar: Calendar = .current) -> String {
        guard let last else { return due ? "None yet, make one" : "None yet" }
        let made = "Made \(dayText(last, calendar: calendar))"
        return due ? made + ", time for another" : made
    }

    /// Under the button: when the last copy was made, and a nudge when one is due.
    public static func status(last: Date?, hasSomethingToKeep: Bool, now: Date = Date(),
                              calendar: Calendar = .current) -> String {
        let made = last.map { "Your last copy was made on \(dayText($0, calendar: calendar))." } ?? "You haven't made a copy on this device yet."
        guard isDue(last: last, hasSomethingToKeep: hasSomethingToKeep, now: now) else { return made }
        return made + " It's worth making a new one now and then, so losing this device doesn't lose what Inglenook knows."
    }

    static func dayText(_ date: Date, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_GB")
        formatter.dateFormat = "d MMM yyyy"
        return formatter.string(from: date)
    }
}
