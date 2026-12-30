import CryptoKit
import Foundation
import InglenookCore
import Observation

/// Emails that came by themselves, through an Email automation in Shortcuts (30 Dec 2026). The rules are `SavedEmail`
/// and `EmailWatch` in InglenookCore. How many are waiting is known without opening one. A tap opens them, deletes the
/// sealed copies and hands them to Capture, where every date found waits for Add (rule 4).
@MainActor
@Observable
final class SavedEmailDesk {
    var waiting = 0
    /// Opened, until Capture takes them. In memory only, and gone at a lock.
    var opened: [SavedEmail] = []
    /// The guide is on screen, or was when Inglenook locked: making the automation means going to Shortcuts and back,
    /// so it opens there again. In memory only, and it says nothing of the family's.
    var guideIsOpen = false
    /// Invented ones, in place of the inbox a UI test never touches (`EmailsSeed`).
    @ObservationIgnored var seeded: [SavedEmail] = []

    func clear() {
        waiting = 0
        opened = []
    }
}

extension AppModel {
    /// How many are waiting, and when the last one came. Opens none.
    func countSavedEmails() {
        guard state == .unlocked, captureOn else {
            savedEmails.waiting = 0
            return
        }
        if isUITest {
            savedEmails.waiting = savedEmails.seeded.count
            return
        }
        guard let news = quietInbox?.emailsNews() else { return }
        if savedEmails.waiting != news.count { savedEmails.waiting = news.count }
        if let newest = news.newest, newest > (vault.emailWatch.lastCame ?? .distantPast) {
            update { $0.emailWatch.came(at: newest) }
        }
    }

    /// The tap on Home's card, or in Capture.
    func openSavedEmails() {
        guard state == .unlocked, captureOn else { return }
        // The last one's time is known before its file goes.
        countSavedEmails()
        var found: [SavedEmail] = []
        if isUITest {
            found = savedEmails.seeded
            savedEmails.seeded = []
        } else if let inbox = quietInbox, let raw = vault.captureInboxKey,
                  let key = try? Curve25519.KeyAgreement.PrivateKey(rawRepresentation: raw) {
            found = inbox.takeEmails(with: key, now: Date())
        }
        savedEmails.opened += found
        countSavedEmails()
    }

    /// The dates in one, found by plain code on this device.
    func drafts(in email: SavedEmail) -> [CaptureDraft] {
        email.drafts(people: vault.people, now: Date(), calendar: .current, detect: CaptureDetector.dates)
    }

    // MARK: The senders to copy from

    /// Adds one. Returns why not, or nil.
    func addWatchedSender(_ text: String, isYou: Bool = false) -> String? {
        do {
            let sender = try WatchedSender.read(text, isYou: isYou)
            var watch = vault.emailWatch
            try watch.add(sender)
            update { $0.emailWatch = watch }
            return nil
        } catch {
            return (error as? WatchedSender.Problem ?? .noAddress).message
        }
    }

    func removeWatchedSender(_ id: WatchedSender.ID) { update { $0.emailWatch.remove(id) } }
}
