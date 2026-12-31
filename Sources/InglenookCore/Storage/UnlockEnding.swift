// How asking for Face ID, Touch ID or the passcode ended, when it didn't open Inglenook, and what the lock screen says of
// it. It asks by itself as Inglenook comes to the front, so most of these are nobody's doing, and then it says nothing: the
// Unlock button is there. Plain code, with the system's own answers turned into these by `KeyVault`.

public enum UnlockEnding: Sendable, Equatable {
    /// Put away, by the person or by iOS.
    case putAway
    /// The face, the finger or the passcode wasn't one it knows, or there was nobody there to look at.
    case notRecognised
    /// The device has no passcode, so there is nothing to keep the family's data behind.
    case noPasscode
    /// Anything else, in iOS's own words.
    case failed(String)

    /// The line for the lock screen. Nil where there is nothing to say.
    /// - Parameter byTap: the person tapped Unlock, and it didn't ask by itself.
    public func line(byTap: Bool) -> String? {
        switch self {
        case .putAway: nil
        case .notRecognised: byTap ? "That didn't match. Try again when you're ready." : nil
        case .noPasscode: "Inglenook needs this device to have a passcode, to protect your data. Set one in the Settings app, then try again."
        case .failed(let reason): "Inglenook couldn't unlock. \(reason)"
        }
    }
}

extension AppSettings {
    /// Whether the short set-up opens by itself over Home: once, on a first run. Never while Inglenook is locked, when what
    /// it has in memory is as empty as a first run's.
    public func opensSetUp(unlocked: Bool) -> Bool { unlocked && !setupHidden && !welcomeSeen }
}
