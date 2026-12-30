import Foundation

/// Why "Invite an adult" couldn't get the invite ready, or "Start a family" couldn't start, in words that say what to do
/// about it (30 Dec 2026). iCloud's own
/// errors are matched to these in the app (`FamilyInviteTroubles.swift`): the words, and which reason wins, are here.
public enum FamilyInviteTrouble: String, Error, Equatable, Sendable, CaseIterable {
    /// The Apple Account's own sign-in has lapsed, so iCloud answers nothing until they sign in.
    case signInAgain
    case signedOut
    /// Screen Time, or whoever manages the device.
    case restricted
    /// iCloud wants to check who this is.
    case needsVerification
    case offline
    case busy
    case tookTooLong
    case storageFull
    /// iCloud wants a newer Inglenook than this one.
    case needsUpdate
    case notAllowed
    /// The family's space isn't there, so there is nothing to invite anyone to.
    case spaceGone
    /// The invite is made, and iCloud hasn't given its link yet. The sheet has nothing to show without one.
    case noLink
    /// Inglenook locked while it was getting ready.
    case locked
    case other

    public var words: String {
        switch self {
        case .signInAgain: "iCloud needs you to sign in again. Open Settings and tap your name."
        case .signedOut: "This device isn't using iCloud. Open the Settings app, sign in at the top, check iCloud is on for Inglenook, then try again."
        case .restricted: "iCloud is restricted on this device, by Screen Time or by whoever manages it, so it can't share with your family."
        case .needsVerification: "iCloud needs to check it's you first. Open the Settings app, tap your name and follow what it asks, then try again."
        case .offline: "Inglenook can't reach iCloud just now. Check your connection, then try again."
        case .busy: "iCloud is busy just now. Try again in a few minutes."
        case .tookTooLong: "iCloud is taking too long to answer. Check your connection, then try again."
        case .storageFull: "Your iCloud storage is full, so this can't be saved. Make some room, then try again."
        case .needsUpdate: "iCloud needs a newer version of Inglenook for this. Update Inglenook, then try again."
        case .notAllowed: "iCloud wouldn't make the invite. In the Settings app, check iCloud is on for Inglenook, then try again."
        case .spaceGone: "The family's space in iCloud isn't there just now. Tap Sync now, then try again."
        case .noLink: "iCloud hasn't made the invite's link yet. Wait a moment, then try again."
        case .locked: "Inglenook locked before the invite was ready. Try again."
        case .other: "The invite couldn't be made ready. Try again in a moment."
        }
    }

    /// Whether its words are about an invite, so nothing else says them.
    public var isAboutTheInvite: Bool {
        switch self {
        case .notAllowed, .spaceGone, .noLink, .locked, .other: true
        case .signInAgain, .signedOut, .restricted, .needsVerification, .offline, .busy, .tookTooLong, .storageFull, .needsUpdate: false
        }
    }

    /// The reason to give once the Apple Account has been looked at too. A lapsed sign-in can reach Inglenook as a
    /// refusal, or as no answer at all, so what the account says wins unless this reason is plain in itself.
    public func given(_ account: ICloudStanding) -> FamilyInviteTrouble {
        switch self {
        case .offline, .storageFull, .needsUpdate, .needsVerification, .locked, .noLink, .signedOut, .restricted: self
        case .signInAgain, .busy, .tookTooLong, .notAllowed, .spaceGone, .other: account.trouble ?? self
        }
    }
}

extension FamilyInviteTrouble: LocalizedError {
    /// The Mac's own share sheet shows this.
    public var errorDescription: String? { words }
}

/// How this device's Apple Account stands with iCloud.
public enum ICloudStanding: Sendable, Equatable, CaseIterable {
    case ready
    /// Signed in, and iCloud can't be used until the person signs in again.
    case signInAgain
    case signedOut
    case restricted
    case unknown

    /// Why no invite can be made. Nil when one may be, or when only trying will tell.
    public var trouble: FamilyInviteTrouble? {
        switch self {
        case .ready, .unknown: nil
        case .signInAgain: .signInAgain
        case .signedOut: .signedOut
        case .restricted: .restricted
        }
    }
}
