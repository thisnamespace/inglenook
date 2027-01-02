import Foundation

// What goes back to an AI with an everyday question (Michael, 31 Dec 2026). The person's own earlier everyday messages
// always go along, whichever AI answered and whether or not it worked, so "Can you see what I pasted?" is never met with
// "You haven't shared anything". An answer goes only to the AI that gave it. Nothing from the family's lane goes: not
// what was asked there, and never what was answered, which may quote the calendar, a list or an email. Plain code, with
// no model. The shield cleans the person's own messages in full before anything leaves. An answer goes back as the AI wrote
// it, but for what Inglenook put into it on this device: `Said.putBack` says what that was (`CloudShield.cleanEveryday`).

public enum EverydayHistory {
    /// One earlier message on the screen.
    public struct Said: Sendable, Equatable {
        /// The person's own words, as they would go.
        public var words: String
        /// It was an everyday message (`EverydayQuestion.lane`): not the family's lane, and not one plain code answered.
        public var isEveryday: Bool
        /// Its answer. Nil when it failed, was stopped or isn't written yet.
        public var reply: String?
        /// The details put back into that answer on this device (`ConversationTurn.putBack`). Nil when that isn't known,
        /// or when Inglenook wrote the words itself: the shield then cleans the answer as it cleans any words.
        public var putBack: [String]?
        /// The AI now being asked gave that answer.
        public var sameBrain: Bool
        /// The shield stopped it, so it has never passed the checks.
        public var wasStopped: Bool
        /// The person typed or said it: not pasted, and not handed over by Siri or a Shortcut (`ConversationTurn.typed`).
        public var typed: Bool

        public init(words: String, isEveryday: Bool, reply: String? = nil, putBack: [String]? = nil, sameBrain: Bool = true, wasStopped: Bool = false, typed: Bool = false) {
            self.words = words
            self.isEveryday = isEveryday
            self.reply = reply
            self.putBack = putBack
            self.sameBrain = sameBrain
            self.wasStopped = wasStopped
            self.typed = typed
        }
    }

    /// What is sent, and how much on the screen isn't.
    public struct Told: Sendable, Equatable {
        /// Oldest first. Two of the person's messages in a row are one turn, so the two sides always take turns.
        public var turns: [ConversationTurn]
        /// Earlier messages on the screen that aren't among them.
        public var leftOut: Int
        /// Answers another AI gave, left out though their questions went.
        public var answersLeftOut: Int

        public init(turns: [ConversationTurn] = [], leftOut: Int = 0, answersLeftOut: Int = 0) {
            self.turns = turns
            self.leftOut = leftOut
            self.answersLeftOut = answersLeftOut
        }

        /// Added to what the AI is told when something on the screen didn't go, so it never says nothing was shared.
        /// Fixed words, with nothing of anyone's in them. Nil when everything went.
        public var note: String? {
            var lines: [String] = []
            if leftOut > 0 {
                lines.append("Some earlier messages on their screen in this conversation were not passed on to you, because they were about their own family or could not be checked. If they ask about something you can't see above, say it wasn't passed on to you and ask them to send it again here. Never say they haven't shared it.")
            }
            if answersLeftOut > 0 {
                lines.append("Some of their earlier messages above were answered by a different assistant, and you are shown the messages without those answers.")
            }
            return lines.isEmpty ? nil : lines.joined(separator: " ")
        }
    }

    /// - Parameters:
    ///   - said: every earlier message on the screen, oldest first.
    ///   - withStopped: false leaves out the ones the shield stopped, for when the check can't pass with them.
    public static func told(_ said: [Said], withStopped: Bool = true) -> Told {
        var told = Told()
        for message in said {
            let words = message.words.trimmingCharacters(in: .whitespacesAndNewlines)
            guard message.isEveryday, !words.isEmpty, withStopped || !message.wasStopped else {
                told.leftOut += 1
                continue
            }
            if let last = told.turns.indices.last, told.turns[last].role == .user {
                told.turns[last].text += "\n\n" + words
                told.turns[last].typed = told.turns[last].typed && message.typed
            } else {
                told.turns.append(ConversationTurn(role: .user, text: words, typed: message.typed))
            }
            guard let reply = message.reply, !reply.isEmpty else { continue }
            if message.sameBrain {
                told.turns.append(ConversationTurn(role: .assistant, text: reply, putBack: message.putBack))
            } else {
                told.answersLeftOut += 1
            }
        }
        return told
    }

    /// The latest of them that fit, starting with one of the person's own.
    public static func latest(_ turns: [ConversationTurn], limit: Int) -> [ConversationTurn] {
        var kept = turns.suffix(limit)
        while kept.first?.role == .assistant { kept = kept.dropFirst() }
        return Array(kept)
    }
}

extension EverydayHandBack {
    /// What an AI other than Claude writes to say a question needs the family's own things. One made-up word, since its
    /// reply already has a form of its own to fill in.
    public static let word = "NEEDS-FAMILY"

    /// What such an AI is told with an everyday question. Fixed words.
    public static let elsewhere = "This question isn't about the family, so you are shown nothing of theirs: no calendar, reminders, lists or people, and you can't add or change anything. Answer it from what you know, at the length it needs. If it can't be answered without their own calendar, reminders, lists or people, such as what they have on, make your whole reply the one word \(word) and nothing else."

    private static let wrapping = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"'`."))

    public static func saysWord(_ reply: String) -> Bool {
        reply.trimmingCharacters(in: wrapping).caseInsensitiveCompare(word) == .orderedSame
    }

    /// Words half written that could still turn out to be it, so they aren't shown yet.
    public static func mayBeWord(_ partial: String) -> Bool {
        let said = partial.trimmingCharacters(in: wrapping).uppercased()
        return said.isEmpty || word.hasPrefix(said)
    }
}
