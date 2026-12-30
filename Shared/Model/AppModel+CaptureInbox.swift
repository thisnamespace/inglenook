import CryptoKit
import Foundation
import InglenookCore

/// Capture's sealed inbox, from the app's side (rule 10; docs/plans/capture.md, option D).
/// The share extension seals what it read to the public key; only the vault's private key opens it.
extension AppModel {
    /// The inbox in the app group, or nil on the Mac and in UI tests, which never touch disk.
    var captureInbox: CaptureInboxFolder? {
        guard !isUITest, let root = CaptureInboxLocation.root else { return nil }
        return CaptureInboxFolder(root: root)
    }

    /// At launch and on coming to the front, before unlock: deletes anything over 24 hours old,
    /// unread. Needs no key.
    func sweepCaptureInbox(now: Date = Date()) {
        captureInbox?.deleteExpired(now: now)
        quietInbox?.deleteExpired(now: now)
    }

    /// What the Save for Inglenook Shortcuts action left, beside Capture's own inbox.
    var quietInbox: QuietInboxFolder? { captureInbox.map { QuietInboxFolder(root: $0.root) } }

    /// The user's choice of how much may wait, and for how long.
    func setQuietLimits(_ limits: QuietInbox.Limits) {
        var limits = limits
        limits.payments = savingPayments
        try? quietInbox?.setLimits(limits, now: Date())
    }

    /// After Face ID, and whenever Capture is switched on or off. With Capture on: makes the key pair
    /// if there isn't one, leaves the public key for the extension, then reads each item waiting,
    /// deletes its file and hands the text to Capture, in memory only (as `IntentInbox` holds it).
    /// With Capture off: deletes the public key, the inbox and the private key.
    func syncCaptureInbox(now: Date = Date()) {
        guard state == .unlocked, let inbox = captureInbox else { return }
        guard captureOn else {
            inbox.erase()
            if vault.captureInboxKey != nil { update { $0.captureInboxKey = nil } }
            quietWaiting = 0
            savedEmails.clear()
            savedDetails.clear()
            savingPayments = false
            QuietNotice.clear()
            return
        }
        let key: Curve25519.KeyAgreement.PrivateKey
        if let raw = vault.captureInboxKey, let saved = try? Curve25519.KeyAgreement.PrivateKey(rawRepresentation: raw) {
            key = saved
        } else {
            key = CaptureInbox.newPrivateKey()
            // Anything sealed to a key that is gone can't be read: start empty.
            inbox.erase()
            update { $0.captureInboxKey = key.rawRepresentation }
        }
        try? inbox.publish(key.publicKey)
        takeInPayments(with: key, now: now)
        // Emails stay sealed until they are asked for. Home says how many.
        countSavedEmails()
        countSavedDetails()

        let shared = inbox.drain(with: key, now: now)
        // Then what a Shortcut saved, as much as Capture reads at once. The rest stays sealed, and
        // Capture offers it next.
        let room = CaptureInbox.maxCharacters - (CaptureInbox.handoverText(shared)?.count ?? 0)
        let quiet = quietInbox.map { $0.drain(with: key, now: now, mostCharacters: max(room, 0)) }
        quietMissed += quiet?.missed ?? 0
        quietWaiting = quietInbox?.waiting().count ?? 0
        QuietNotice.clear()
        let items = shared + (quiet?.items ?? [])
        guard let text = CaptureInbox.handoverText(items) else { return }
        IntentInbox.shared.pendingPictures += items.filter { !$0.pictures.isEmpty }
            .map { CapturePictureText(text: $0.text, pictures: $0.pictures) }
        // Something from Shortcuts may be waiting too: the sheet reads both together.
        let pending = IntentInbox.shared.pendingCapture
        let joined = [pending?.text, text].compactMap { $0 }.joined(separator: "\n\n")
        // Both were screened already, the shared text by the extension, which never seals a line
        // with a code (answer 36), so nothing more is left out here.
        if case .success(var handover) = CaptureHandover.make(text: joined, file: pending?.file, readCodes: true) {
            handover.leftOut = pending?.leftOut ?? 0
            IntentInbox.shared.pendingCapture = handover
        }
    }

    /// Erase everything: the inbox and its public key go with the vault.
    func eraseCaptureInbox() {
        captureInbox?.erase()
        savingPayments = false
    }
}
