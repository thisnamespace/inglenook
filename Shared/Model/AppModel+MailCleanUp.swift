import Foundation
import InglenookCore

/// Clean up for email: newsletters grouped with counts, archived in batches the user approves, and one-click
/// unsubscribe. It reads only who sent each email and its mailing-list headers. It never deletes.
extension AppModel {
    /// Looks through the newest of the inbox for newsletters. In memory only.
    func scanForNewsletters() async {
        guard state == .unlocked, mailState == .on, !mail.scanning else { return }
        let mark = openMark
        mail.scanning = true
        mail.scanned = (0, 0)
        mail.scanProblem = nil
        defer { if stillOpen(mark) { mail.scanning = false } }
        do {
            let found = try await gmailWork("Looked for newsletters in recent email") {
                let page = try await gmail { GmailAPI.list(query: MailCleanUp.query, most: MailCleanUp.most, accessToken: $0) }
                let ids = Array(try GmailReader.ids(from: page).ids.prefix(MailCleanUp.most))
                mail.scanned = (0, ids.count)
                var messages: [MailListMessage] = []
                for id in ids {
                    try Task.checkCancellation()
                    if let message = try await listMessage(id) { messages.append(message) }
                    mail.scanned.done += 1
                }
                return messages
            }
            guard stillOpen(mark) else { return }
            mail.groups = MailCleanUp.groups(found)
            mail.chosen.formIntersection(Set((mail.groups ?? []).map(\.id)))
        } catch {
            // The screen was left part-way: it starts again when it is next opened.
            guard stillOpen(mark), !Task.isCancelled else { return }
            mail.scanProblem = MailProblem(error)
        }
    }

    private func listMessage(_ id: String) async throws -> MailListMessage? {
        do {
            let data = try await gmail { token in
                guard let request = GmailAPI.message(id, .headers, accessToken: token) else { throw MailProblem.unreadable }
                return request
            }
            return try GmailReader.listMessage(from: data)
        } catch where [MailProblem.refused(404), .unreadable].contains(MailProblem(error)) {
            return nil
        }
    }

    /// Why Archive can't be used as things are, or nil.
    var mailArchiveRefusal: String? { MailCleanUp.refusal(policy: vault.policy, granted: vault.mail.granted) }

    /// The batch the user has just said yes to: labelled, and out of the inbox. The grant and its approval
    /// are checked here as well, whatever the screen shows (rule 4).
    func archiveChosenNewsletters() async {
        let ids = mail.chosenIDs, groups = (mail.groups ?? []).filter { mail.chosen.contains($0.id) }
        guard !ids.isEmpty, !mail.archiving else { return }
        if let refusal = mailArchiveRefusal {
            mail.result = refusal + "."
            return
        }
        let mark = openMark
        mail.archiving = true
        mail.result = nil
        defer { if stillOpen(mark) { mail.archiving = false } }
        do {
            let access = vault.mailAccess
            let label = try await gmailWork("Archived \(MailCleanUp.emails(ids.count))") {
                let label = try await noiseLabel(access: access)
                for batch in MailCleanUp.batches(ids) {
                    _ = try await gmail { try MailCleanUp.archiveRequest(ids: batch, labelID: label, accessToken: $0, access: access) }
                }
                return label
            }
            guard stillOpen(mark) else { return }
            mail.archived = MailDesk.Archived(ids: ids, labelID: label, groups: groups)
            mail.groups?.removeAll { group in groups.contains { $0.id == group.id } }
            mail.chosen = []
            mail.result = "Archived \(MailCleanUp.emails(ids.count)). They are in Gmail under \(MailCleanUp.noiseLabel)."
        } catch {
            guard stillOpen(mark) else { return }
            mail.result = "Not archived. " + MailProblem(error).message
        }
    }

    /// The label archived email gets, made the first time.
    private func noiseLabel(access: AccessLevel) async throws -> String {
        let all = try await gmail { GmailAPI.labels(accessToken: $0) }
        if let id = try GmailReader.labelID(named: MailCleanUp.noiseLabel, in: all) { return id }
        return try GmailReader.labelID(ofMade: try await gmail { try GmailAPI.makeLabel(MailCleanUp.noiseLabel, accessToken: $0, access: access) })
    }

    /// Puts the last batch back in the inbox and takes the label off.
    func undoArchive() async {
        guard let last = mail.archived, !mail.archiving else { return }
        let mark = openMark
        mail.archiving = true
        defer { if stillOpen(mark) { mail.archiving = false } }
        do {
            let access = vault.mailAccess
            try await gmailWork("Put \(MailCleanUp.emails(last.ids.count)) back in the inbox") {
                for batch in MailCleanUp.batches(last.ids) {
                    _ = try await gmail { try MailCleanUp.undoRequest(ids: batch, labelID: last.labelID, accessToken: $0, access: access) }
                }
            }
            guard stillOpen(mark) else { return }
            mail.archived = nil
            let back = (mail.groups ?? []) + last.groups
            mail.groups = back.sorted { $0.count > $1.count }
            mail.result = "\(MailCleanUp.emails(last.ids.count)) back in the inbox."
        } catch {
            guard stillOpen(mark) else { return }
            mail.result = "Not put back. " + MailProblem(error).message
        }
    }

    /// Sends the sender's own one-click request, once, to the address the sheet has just named (rule 4).
    /// It goes with no cookies and no sign-in, and a reply that points elsewhere isn't followed.
    /// Returns what happened, and whether it worked.
    func unsubscribe(from group: NewsletterGroup) async -> (message: String, worked: Bool) {
        guard state == .unlocked, let way = group.unsubscribe else { return ("This sender offers no one-click way to unsubscribe.", false) }
        guard mailState == .on else { return (MailProblem.off.message, false) }
        let mark = openMark
        var allowance = OneOffAllowance(for: way)
        let request = way.request()
        do {
            let networkGuard = try allowance.networkGuard(spendingOn: request)
            try await logged(EgressRecord(host: way.host, purpose: "Asked a sender to unsubscribe you", sources: [.gmail],
                                          bytesSent: request.httpBody?.count ?? 0)) {
                #if DEBUG
                // No network in a UI test: the guard still has its say.
                if isUITest { return try networkGuard.check(way.url) }
                #endif
                _ = try await GuardedHTTP.send(request, networkGuard: networkGuard)
            }
            guard stillOpen(mark) else { return ("", true) }
            mail.unsubscribed.insert(group.id)
            return ("Asked \(way.host) to unsubscribe you. It can take a few days.", true)
        } catch {
            if case .provider(let status, _)? = error as? BrainError {
                return ("\(way.host) didn't take the request (\(status)).", false)
            }
            return ("\(way.host) couldn't be reached.", false)
        }
    }
}
