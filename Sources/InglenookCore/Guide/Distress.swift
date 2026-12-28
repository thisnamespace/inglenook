import Foundation

/// Spots clear words about wanting to die, self-harm, suicide or not being safe, before anything is
/// asked of a brain, in Ask, Sit with me and "Sort into tasks". Plain code on the device: nothing is
/// kept, sent or logged, and nothing about it goes to the brain. Conservative on purpose: only
/// phrases that are hard to read any other way, so "this week is killing me" shows nothing.
/// Written 26 Dec 2026 for Michael to review: change it only with his yes.
public enum DistressCheck {
    /// Each phrase is matched as whole words, after `normalise`: lower case, apostrophes dropped
    /// ("don't" is "dont"), and anything else that isn't a letter or digit read as a space.
    public static let phrases: [String] = [
        // Wanting to die, and suicide
        "want to die", "wanting to die", "wanna die", "want to be dead", "wish i was dead", "wish i were dead",
        "wish i wasnt alive", "dont want to be alive", "do not want to be alive",
        "dont want to exist", "do not want to exist",
        "kill myself", "end my life", "ending my life", "end it all", "take my own life", "taking my own life",
        "suicide", "suicidal", "better off dead", "better off without me", "no reason to live", "nothing to live for",
        // Self-harm
        "self harm", "selfharm", "self harming", "harm myself", "harming myself",
        "want to hurt myself", "wanting to hurt myself", "going to hurt myself", "gonna hurt myself",
        "take an overdose", "took an overdose", "taken an overdose", "taking an overdose",
        // Not being safe
        "not safe at home", "dont feel safe at home", "unsafe at home",
        "scared for my life", "afraid for my life", "fear for my life", "frightened for my life",
    ]

    /// True when the words hold one of the phrases.
    public static func spots(_ text: String) -> Bool {
        let words = " " + normalise(text) + " "
        return phrases.contains { words.contains(" " + normalise($0) + " ") }
    }

    /// Lower case, curly and straight apostrophes dropped, every other run of non-letters and
    /// non-digits one space.
    static func normalise(_ text: String) -> String {
        var out = ""
        var space = false
        for scalar in text.lowercased().unicodeScalars {
            if scalar == "'" || scalar == "\u{2019}" || scalar == "\u{2018}" { continue }
            if CharacterSet.alphanumerics.contains(scalar) {
                out.unicodeScalars.append(scalar)
                space = false
            } else if !space, !out.isEmpty {
                out.append(" ")
                space = true
            }
        }
        return out.trimmingCharacters(in: .whitespaces)
    }
}

/// The calm card shown when `DistressCheck` spots something, or when "Need to talk to someone?" is
/// tapped in Sit with me or Rough day. Numbers checked on nhs.uk, samaritans.org and
/// giveusashout.org (26 Dec 2026). Each is a link the person taps, which opens their own Phone or
/// Messages app with the number filled in: their own act, not a channel (rule 1's note). Nothing
/// is called or sent until they tap.
public enum DistressCard {
    public struct Line: Sendable, Equatable, Identifiable {
        /// Who: "Samaritans".
        public var name: String
        /// When to use it, and how.
        public var detail: String
        /// The button's words: "Call 116 123".
        public var action: String
        /// A `tel:` or `sms:` link.
        public var link: String
        /// What the link opens, for VoiceOver's hint and the card's footer.
        public var opens: String

        public var id: String { link }
    }

    public static let title = "Talk to someone now"

    /// The opening line: one when words were spotted, a gentler one when the person opened the card.
    public static func lead(spotted: Bool) -> String {
        spotted
            ? "It sounds as if things are really hard right now. You don't have to deal with this on your own. These services are free, and someone will listen."
            : "If things feel like too much, you don't have to deal with it on your own. These services are free, and someone will listen."
    }

    public static let lines: [Line] = [
        Line(name: "Emergency", detail: "If your life, or someone else's, is at risk now. Or go to A&E.",
             action: "Call 999", link: "tel:999", opens: "Opens Phone to call 999"),
        Line(name: "NHS 111", detail: "For urgent help with your mental health. Call 111 and choose the mental health option.",
             action: "Call 111", link: "tel:111", opens: "Opens Phone to call 111"),
        Line(name: "Samaritans", detail: "Free, day or night, 365 days a year.",
             action: "Call 116 123", link: "tel:116123", opens: "Opens Phone to call 116 123"),
        Line(name: "Shout", detail: "If you'd rather text. Free, at any time, in the UK.",
             action: "Text SHOUT to 85258", link: "sms:85258&body=SHOUT",
             opens: "Opens Messages with SHOUT ready to send to 85258"),
    ]

    /// Said when the words were spoken, so someone with the phone down or to their ear hears it too. Plain
    /// words from here, never a brain's.
    public static let aloud = "It sounds as if things are really hard right now. You don't have to deal with this on your own. "
        + "If your life is at risk, call 999. You can call Samaritans free, day or night, on 116 123. The numbers are on your screen, and I haven't sent what you said to anyone."

    public static let footer = "Each button opens your Phone or Messages app with the number filled in. Nothing is called or sent until you do it there. Inglenook keeps nothing about this, and sends nothing."

    /// Under the card when it held back words meant for a brain.
    public static let heldNote = "What you wrote hasn't been sent. You can send it anyway, or leave it."
    public static let carryOn = "Send it anyway"
    public static let dontSend = "Don't send it"
    /// When the card was opened from "Need to talk to someone?", with nothing held back.
    public static let close = "Close"
    /// The quiet link in Sit with me and Rough day.
    public static let linkTitle = "Need to talk to someone?"
}
