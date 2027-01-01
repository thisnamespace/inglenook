import InglenookCore
import SwiftUI

/// What a question about an earlier conversation was answered from (`PastSearch`), for the line under the answer.
struct PastShown {
    var found = PastFound()
    /// The AI that answered.
    let asked: BrainKind
    /// Past conversations is off, which is said once.
    var isOff = false

    /// As it is once the answer is here: only what that AI was really shown counts as where it came from. Nil with
    /// nothing to say: nothing was found, and the question may have been about the conversation it was asked in.
    func keeping(_ visible: [ContextItem], saidBefore: Bool) -> PastShown? {
        var copy = self
        copy.found.from = found.from.filter { place in
            let id = "past-" + String(place.id.uuidString.prefix(8)).lowercased() + "-"
            return visible.contains { $0.source == .conversations && $0.id.hasPrefix(id) }
        }
        return copy.found.isEmpty && saidBefore && !isOff ? nil : copy
    }
}

extension AppModel {
    /// What to show the AI for a question about what was said before. Nil for any other question, and where the
    /// source is off and that has been said. Read here for this question only: nothing of it is kept.
    func lookBack(for question: String, brain: BrainKind) -> PastShown? {
        guard state == .unlocked, PastSearch.isAbout(question) else { return nil }
        guard vault.policy.allows(.read, on: .conversations) else {
            return saidPastIsOff || vault.conversations.listed.isEmpty ? nil : PastShown(asked: brain, isOff: true)
        }
        let found = PastSearch.found(question, in: vault.conversations, brain: brain, policy: vault.policy, keep: vault.app.keepConversations,
                                     now: Date(), names: vault.people + vault.profiles.people.map(\.name))
        return PastShown(found: found, asked: brain)
    }
}

/// "From your conversation on 12 December", which opens it. Under it, any the AI wasn't shown.
struct PastFoundRow: View {
    @Environment(AppModel.self) private var model
    let past: PastShown

    var body: some View {
        if past.isOff {
            Text(PastWords.off)
            SourceSettingsLink(id: .conversations) { Text("Past conversations") }
                .accessibilityIdentifier("past-source")
        } else if past.found.isEmpty {
            Text(PastWords.nothing)
                .accessibilityIdentifier("past-nothing")
        } else {
            ForEach(past.found.from) { place in
                let words = PastWords.from(place, now: Date(), calendar: .current)
                // Opening one would end a private chat, so there it only says where the answer came from.
                if model.privateChat == nil {
                    Button(words) { model.openConversation(place.id) }
                        .accessibilityHint("Opens \u{201C}\(place.title)\u{201D}")
                        .accessibilityIdentifier("past-from")
                } else {
                    Text(words)
                }
            }
            if let place = past.found.elsewhere.first {
                Text(PastWords.elsewhere(place, asked: past.asked))
                if model.privateChat == nil {
                    Button("Open it") { model.openConversation(place.id) }
                        .accessibilityLabel("Open \u{201C}\(place.title)\u{201D}")
                        .accessibilityIdentifier("past-elsewhere")
                }
            }
        }
    }
}
