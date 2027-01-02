import CryptoKit
import Foundation
import InglenookCore
import Observation

/// Emails that came by themselves, through an Email automation in Shortcuts (30 Dec 2026). The rules are `SavedEmail`,
/// `EmailLines` and `EmailWatch` in InglenookCore. How many are waiting is known without opening one. A tap opens them,
/// deletes the sealed copies and shows what each had in it on the Capture sheet, where each thing waits for Add (rule 4).
@MainActor
@Observable
final class SavedEmailDesk {
    var waiting = 0
    /// The ones opened, and what was found in them and is not added or skipped yet. In memory only, and gone at a lock,
    /// but for what the open sheet keeps (`KeptCapture`).
    var read: [SavedEmail] = []
    var things: [EmailThing] = []
    /// How many Apple's on-device brain is looking through.
    var looking = 0
    /// The guide is on screen, or was when Inglenook locked: making the automation means going to Shortcuts and back,
    /// so it opens again on the tab it was on (`reopenEmailGuide`). In memory only, and it says nothing of the family's.
    var guideIsOpen = false
    var guideTab = AppTab.today
    /// Invented ones, in place of the inbox a UI test never touches (`EmailsSeed`).
    @ObservationIgnored var seeded: [SavedEmail] = []

    var isEmpty: Bool { read.isEmpty && things.isEmpty }

    func clear() {
        waiting = 0
        looking = 0
        skipAll()
    }

    /// One is added or skipped. Its email goes with the last of its things.
    func finish(_ thing: EmailThing) {
        things.removeAll { $0.id == thing.id }
        if !things.contains(where: { $0.emailID == thing.emailID }) { read.removeAll { $0.id == thing.emailID } }
    }

    func skipAll() {
        read = []
        things = []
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
        for email in found { look(in: email) }
        countSavedEmails()
    }

    /// Plain code reads it. An email's own words are read by Apple's model on this device too, if it is Capture's brain.
    private func look(in email: SavedEmail) {
        let things = email.things(people: vault.people, now: Date(), calendar: .current, detect: CaptureDetector.dates)
        // A payment made is offered only while payments are saved as they are spent.
        let offered = things.filter { $0.kind != .paid || savingPayments }
        guard !offered.isEmpty || things.isEmpty else { return }
        savedEmails.read.append(email)
        savedEmails.things += offered
        // Apple's model counts "tomorrow" from today, so it reads only what came today.
        guard !email.isLines, captureReadsOnDevice, Calendar.current.isDateInToday(email.cameAt) else { return }
        savedEmails.looking += 1
        let mark = openMark
        Task {
            let found = (try? await captureDraftsOnDevice(from: email.words, readCodes: true)) ?? []
            guard stillOpen(mark) else { return }
            savedEmails.looking = max(savedEmails.looking - 1, 0)
            // Skipped meanwhile, it stays skipped.
            guard savedEmails.read.contains(where: { $0.id == email.id }) else { return }
            let there = Set(savedEmails.things.compactMap(\.draft?.id))
            savedEmails.things += found.filter { $0.isDated && !there.contains($0.id) }.map { EmailThing($0, in: email) }
        }
    }

    // MARK: Bills and payments in them

    /// The bill or renewal one is about, if it is there already.
    func billMatching(_ thing: EmailThing) -> EmailBillMatch? {
        EmailBillMatch.find(thing, in: dueItems, showsPrices: !moneyIsLocked, calendar: .current)
    }

    /// Why a payment isn't offered again: it is saved, or on a statement. Nil when it is new, or money is locked.
    func paymentThere(_ thing: EmailThing) -> String? {
        thing.payment(now: Date(), calendar: .current).flatMap { keptPayments?.alreadyThere($0) }
    }

    /// The person's tap on Add payment. Into the money lock's file, and only while it is open.
    func addPayment(_ thing: EmailThing) -> TypedPayment {
        guard savingPayments, let one = thing.payment(now: Date(), calendar: .current) else { return .problem("There was no amount to add.") }
        if let there = keptPayments?.alreadyThere(one) { return .thereAlready(there) }
        do {
            try changeOpenMoney { $0.takeIn([one]) }
        } catch {
            return .problem(error.localizedDescription)
        }
        // Without the amount, since the sheet stays on show.
        return .added("Added the payment to \(one.placeName).")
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
