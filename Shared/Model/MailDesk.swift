import Foundation
import InglenookCore
import Observation

/// What Inglenook holds of Gmail while it is unlocked: the access token, the dates found, and Clean up's
/// groups and choices. In memory only, and all of it goes at a lock, on Erase and on signing out (rule 6).
@MainActor
@Observable
final class MailDesk {
    /// Google's page in Apple's sheet, while someone is signing in.
    @ObservationIgnored let sheet = GoogleSignInSheet()
    /// The access token lasts about an hour. Only the refresh token is in the vault.
    @ObservationIgnored var tokens: GoogleTokens?
    var signingIn = false
    /// Why the last sign-in or sign-out didn't go as asked, or what it did.
    var note: MailNote?

    // MARK: Dates

    var finds: [MailFind] = []
    var looking = false
    @ObservationIgnored var lookedAt: Date?
    /// Why the last look stopped.
    var lookProblem: MailProblem?
    /// How many emails the last look read, for "Nothing found" to say. Nil before the first.
    var read: Int?
    /// The sender of a date just added, to offer for the list. Asked once.
    var offered: MailSender?

    // MARK: Clean up

    /// The newsletters found, or nil before the first look.
    var groups: [NewsletterGroup]?
    /// The groups ticked, by id.
    var chosen: Set<String> = []
    var scanning = false
    var scanned = (done: 0, total: 0)
    var scanProblem: MailProblem?
    var archiving = false
    /// What the last archive or Undo did.
    var result: String?
    /// The last batch archived, for Undo.
    var archived: Archived?
    /// Senders asked to unsubscribe since Inglenook was unlocked, by group.
    var unsubscribed: Set<String> = []

    struct Archived {
        let ids: [String]
        let labelID: String
        let groups: [NewsletterGroup]
    }

    func clear() {
        sheet.cancel()
        tokens = nil
        signingIn = false
        note = nil
        finds = []
        looking = false
        lookedAt = nil
        lookProblem = nil
        read = nil
        offered = nil
        clearCleanUp()
    }

    func clearCleanUp() {
        groups = nil
        chosen = []
        scanning = false
        scanned = (0, 0)
        scanProblem = nil
        archiving = false
        result = nil
        archived = nil
        unsubscribed = []
    }

    /// The emails that go if Archive is tapped.
    var chosenIDs: [String] { (groups ?? []).filter { chosen.contains($0.id) }.flatMap(\.messageIDs) }
}

struct MailNote: Equatable {
    let text: String
    let worked: Bool
}
