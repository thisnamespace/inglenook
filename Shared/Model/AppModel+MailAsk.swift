import Foundation
import InglenookCore

/// "Has the school emailed about the trip?" in the conversation, answered by plain code from Gmail
/// (`MailQuestion`). No brain is asked, on this device or off it. The answer is not history for one, and like
/// one with Apple Health's figures in it, it isn't kept when Inglenook locks (rule 6).
extension AppModel {
    func answerMail(_ text: String, exchange id: Exchange.ID, spoken: Bool) async -> Bool {
        // Off, or not in this build: the question goes the usual way, and nothing is looked up.
        guard vault.policy.allows(.read, on: .gmail), mailState != .notSetUp,
              let question = MailQuestion.read(text) else { return false }
        let senders = vault.mail.knownSenders
        guard let query = question.query(senders: senders) else { return false }
        let mark = openMark
        let words: String
        var asked: String? = GmailAPI.host
        do {
            let found = try await gmailWork("Looked for an email you asked about") {
                let page = try await gmail { GmailAPI.list(query: query, most: MailAnswer.most, accessToken: $0) }
                var messages: [MailSummary] = []
                for id in try GmailReader.ids(from: page).ids.prefix(MailAnswer.most) {
                    let data = try await gmail { token in
                        guard let request = GmailAPI.message(id, .headers, accessToken: token) else { throw MailProblem.unreadable }
                        return request
                    }
                    messages.append(try GmailReader.message(from: data))
                }
                return messages
            }
            words = MailAnswer.words(question, found: found, senders: senders, calendar: .current)
        } catch {
            // Said here, and never handed on: a question about email is not for a cloud brain to guess at.
            let problem = MailProblem(error)
            if [MailProblem.off, .signedOutByGoogle].contains(problem) { asked = nil }
            words = "I couldn't look in your email. " + problem.message
        }
        guard stillOpen(mark), isHere(id) else { return true }
        answer(id, reply: words, web: nil, sentTo: asked, plainly: true, fromMail: true)
        if spoken || vault.readAnswersAloud { AnswerSpeaker.shared.speak(words, voice: vault.voice) }
        return true
    }
}
