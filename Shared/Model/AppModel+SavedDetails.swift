import CryptoKit
import Foundation
import InglenookCore
import Observation

/// What "Add details to Inglenook" handed over, from Siri or a Shortcut (30 Dec 2026). The rules are `SavedDetails` in
/// InglenookCore. How many are waiting is known without opening one. A tap opens them, deletes the sealed copies and
/// hands them to Capture, where each waits for Add (rule 4).
@MainActor
@Observable
final class SavedDetailsDesk {
    var waiting = 0
    /// Opened, until Capture takes them. In memory only, and gone at a lock.
    var opened: [SavedDetails] = []
    /// Invented ones, in place of the inbox a UI test never touches (`DetailsSeed`).
    @ObservationIgnored var seeded: [SavedDetails] = []

    func clear() {
        waiting = 0
        opened = []
    }
}

/// Whether this build lets Siri fill the fields itself (`AddDetailsIntent`).
enum SiriTool {
    #if INGLENOOK_SIRI_TOOL && compiler(>=6.4)
    static let isInThisBuild = true
    #else
    static let isInThisBuild = false
    #endif
}

extension AppModel {
    /// How many are waiting. Opens none.
    func countSavedDetails() {
        guard state == .unlocked, captureOn else {
            savedDetails.waiting = 0
            return
        }
        let count = isUITest ? savedDetails.seeded.count : quietInbox?.detailsWaiting().count ?? 0
        if savedDetails.waiting != count { savedDetails.waiting = count }
    }

    /// The tap on Home's card, or in Capture.
    func openSavedDetails() {
        guard state == .unlocked, captureOn else { return }
        var found: [SavedDetails] = []
        if isUITest {
            found = savedDetails.seeded
            savedDetails.seeded = []
        } else if let inbox = quietInbox, let raw = vault.captureInboxKey,
                  let key = try? Curve25519.KeyAgreement.PrivateKey(rawRepresentation: raw) {
            found = inbox.takeDetails(with: key, now: Date())
        }
        savedDetails.opened += found
        countSavedDetails()
    }

    /// The ones opened, each as an event to add, skip or make a reminder. No brain reads them.
    func takeOpenedDetails() -> [CaptureDraft] {
        let opened = savedDetails.opened
        savedDetails.opened = []
        return opened.compactMap { $0.draft(people: vault.people, calendar: .current) }
    }
}
