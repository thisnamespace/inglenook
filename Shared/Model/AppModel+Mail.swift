import Foundation
import InglenookCore

/// Finding dates in recent email, when Inglenook is opened and Gmail is on. Each message is read live, held
/// in memory for as long as it takes to look for a date, and dropped (rule 6). Each date found waits for the
/// user's Add tap, which opens the form filled in, and its Save is what adds it (rule 4).
extension AppModel {
    /// True when Apple's model is Mail's brain and ready, so it reads mail too. Mail reaches no
    /// cloud brain (the Gmail manifest's cloud ceiling is Nothing), so with a cloud brain chosen for
    /// Mail the rules read it alone.
    var mailReadsOnDevice: Bool { brain(for: .mail).kind == .onDevice && MailOnDevice.reader != nil }

    /// The suggestion for one message, or nil. Nothing is read while Gmail is off.
    func mailSuggestion(for message: MailSummary, knownSenders: [KnownSender]) async -> MailSuggestion? {
        guard vault.policy.allows(.read, on: .gmail) else { return nil }
        let model = brain(for: .mail).kind == .onDevice ? MailOnDevice.reader : nil
        return await MailExtraction.suggestion(for: message, knownSenders: knownSenders, now: Date(),
                                               calendar: .current, characterLimit: MailOnDevice.characterLimit,
                                               model: model)
    }

    /// As Inglenook opens or comes back: looks again if the last look was a while ago. It runs beside
    /// everything else, so nothing on Home waits for it.
    func lookForMailDatesIfDue() {
        guard state == .unlocked, mailState == .on, MailLook.isDue(last: mail.lookedAt, now: Date()) else { return }
        Task { await lookForMailDates() }
    }

    /// Reads the few emails that match, newest first, and shows each date as it is found.
    func lookForMailDates() async {
        guard state == .unlocked, mailState == .on, !mail.looking else { return }
        let mark = openMark
        mail.looking = true
        mail.lookedAt = Date()
        mail.lookProblem = nil
        defer { if stillOpen(mark) { mail.looking = false } }
        await learnGmailAddress()
        guard stillOpen(mark) else { return }
        let senders = vault.mail.knownSenders
        do {
            let read = try await gmailWork("Looked for dates in recent email") {
                var found: [[String]] = []
                for query in MailLook.queries(senders: senders) {
                    let page = try await gmail { GmailAPI.list(query: query, most: MailLook.most, accessToken: $0) }
                    found.append(try GmailReader.ids(from: page).ids)
                }
                let ids = MailLook.toRead(found, handled: Set(vault.handledMailIDs))
                // Something added, skipped or gone from the inbox since the last look goes.
                mail.finds.removeAll { find in !find.messageIDs.contains(where: ids.contains) }
                for id in ids where !mail.finds.contains(where: { $0.messageIDs.contains(id) }) {
                    try await readForADate(id, senders: senders, mark: mark)
                }
                return ids.count
            }
            guard stillOpen(mark) else { return }
            mail.read = read
        } catch {
            guard stillOpen(mark) else { return }
            mail.lookProblem = MailProblem(error)
        }
    }

    private func readForADate(_ id: String, senders: [KnownSender], mark: LockWatch.Mark) async throws {
        let message: MailSummary
        do {
            let data = try await gmail { token in
                guard let request = GmailAPI.message(id, .whole, accessToken: token) else { throw MailProblem.unreadable }
                return request
            }
            message = try GmailReader.message(from: data)
        } catch where [MailProblem.refused(404), .unreadable].contains(MailProblem(error)) {
            // One email that has gone, or can't be read, doesn't stop the rest.
            return
        }
        let suggestion = await mailSuggestion(for: message, knownSenders: senders)
        guard stillOpen(mark) else { throw MailProblem.lockedMeanwhile }
        // Dealt with while it was being read, on another window.
        guard let suggestion, !vault.isMailHandled(id) else { return }
        mail.finds = MailLook.adding(MailFind(suggestion: suggestion, fromName: message.fromName), to: mail.finds)
    }

    // MARK: Add and Skip

    /// The form Add opened was saved, so it is in the calendar or Reminders. Only the emails' ids are kept.
    func mailFindAdded(_ find: MailFind) {
        mail.offered = vault.mail.senderToOffer(after: find.suggestion, name: find.fromName,
                                                learning: vault.policy.learning.mode(for: .email))
        settle(find)
    }

    func skipMailFind(_ find: MailFind) { settle(find) }

    private func settle(_ find: MailFind) {
        mail.finds.removeAll { $0.id == find.id }
        update { vault in find.messageIDs.forEach { vault.markMailHandled($0) } }
    }

    // MARK: Senders to look out for

    /// Adds a sender the user typed. Returns why not, or nil.
    func addMailSender(_ text: String) -> String? {
        do {
            let sender = try MailSender.read(text)
            var account = vault.mail
            try account.add(sender)
            update { $0.mail = account }
            // The next look takes them in.
            mail.lookedAt = nil
            return nil
        } catch {
            return (error as? MailSender.Problem)?.message ?? MailSender.Problem.noAddress.message
        }
    }

    /// Yes to the sender offered after a date from them was added (rule 6: Email's learning switch).
    func acceptOfferedMailSender() {
        guard let sender = mail.offered else { return }
        mail.offered = nil
        var account = vault.mail
        guard (try? account.add(sender)) != nil else { return }
        update { $0.mail = account }
    }

    func removeMailSender(_ id: MailSender.ID) { update { $0.mail.removeSender(id) } }
}
