import Foundation
import InglenookCore

/// Finding a date in one email. The Gmail reader hands each message here once Gmail can be signed
/// in to (roadmap 4.3's app part). The message stays in memory (rule 6), and the suggestion waits
/// for the user's Add tap (rule 4).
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
}
