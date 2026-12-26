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

        let items = inbox.drain(with: key, now: now)
        guard let text = CaptureInbox.handoverText(items) else { return }
        IntentInbox.shared.pendingPictures += items.filter { !$0.pictures.isEmpty }
            .map { CapturePictureText(text: $0.text, pictures: $0.pictures) }
        // Something from Shortcuts may be waiting too: the sheet reads both together.
        let pending = IntentInbox.shared.pendingCapture
        let joined = [pending?.text, text].compactMap { $0 }.joined(separator: "\n\n")
        // Both were screened already, the shared text by the extension, where Read it anyway may
        // have kept a line on purpose, so nothing more is left out here.
        if case .success(var handover) = CaptureHandover.make(text: joined, file: pending?.file, readCodes: true) {
            handover.leftOut = pending?.leftOut ?? 0
            IntentInbox.shared.pendingCapture = handover
        }
    }

    /// Erase everything: the inbox and its public key go with the vault.
    func eraseCaptureInbox() {
        captureInbox?.erase()
    }
}
