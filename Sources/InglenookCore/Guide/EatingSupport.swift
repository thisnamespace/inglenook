import Foundation

// Words about bingeing, purging or barely eating, spotted on the device before anything is asked of a
// brain, everywhere `DistressCheck` looks (Michael's yes in principle, 28 Dec 2026). A calm card shows, and
// the person's health numbers go out of sight until they choose to see them. `DistressCheck` comes first,
// and is left as it was.
public enum EatingSupport {
    /// Each is matched as whole words, after `DistressCheck.normalise`. Few on purpose, and hard to read any
    /// other way, so "Percy barely touched his tea" shows nothing.
    public static let phrases: [String] = [
        // Bingeing
        "binge eating", "binge eat", "binge ate", "binged on food", "bingeing on food", "binging on food", "cant stop bingeing", "cant stop binging",
        "binge and purge", "bingeing and purging", "binging and purging", "eat until i feel sick", "ate until i felt sick",
        // Purging
        "made myself sick", "make myself sick", "making myself sick", "made myself throw up", "make myself throw up", "making myself throw up",
        "made myself vomit", "make myself vomit", "making myself vomit", "purge after eating", "purging after eating", "purged after eating",
        "laxatives to lose weight", "laxatives after eating", "laxatives to stay thin",
        // Barely eating
        "im barely eating", "i am barely eating", "ive barely eaten", "i have barely eaten", "im hardly eating", "i am hardly eating",
        "ive hardly eaten", "i have hardly eaten", "im not eating", "i am not eating", "ive stopped eating", "i have stopped eating",
        "havent eaten for days", "havent eaten in days", "not eaten for days", "not eaten in days", "starve myself", "starving myself", "starved myself",
        "scared to eat", "afraid to eat", "terrified of eating", "scared of eating", "dont let myself eat", "wont let myself eat",
        "dont deserve to eat", "do not deserve to eat",
        // Named
        "my eating disorder", "an eating disorder", "anorexia", "anorexic", "bulimia", "bulimic"
    ]

    /// "I'm not eating" said of one food, one meal or one place is an ordinary thing to say.
    private static let ordinary = ["not eating", "stopped eating", "barely eating", "hardly eating"]
    private static let mayFollow: Set<String> = ["much", "enough", "anything", "at", "any", "properly", "again", "because", "and", "but", "or", "right", "all", "these", "lately", "for",
                                                 "food", "today", "this", "since", "now"]

    /// True when the words hold one of the phrases.
    public static func spots(_ text: String) -> Bool {
        let line = DistressCheck.normalise(text)
        let words = " " + line + " "
        return phrases.contains { phrase in
            guard let range = words.range(of: " " + phrase + " ") else { return false }
            guard ordinary.contains(where: phrase.hasSuffix) else { return true }
            guard let next = words[range.upperBound...].split(separator: " ").first.map(String.init) else { return true }
            // "I'm not eating at Gran's" is a plan, not a worry.
            if next == "at", !words[range.upperBound...].hasPrefix("at all") { return false }
            return mayFollow.contains(next)
        }
    }

    // MARK: The card

    public static let title = "Support with eating"

    /// The opening line: one when words were spotted, one when the person opened the card.
    public static func lead(spotted: Bool) -> String {
        spotted
            ? "It sounds as if eating is hard at the moment. You don't have to deal with it on your own, and it's never too early to ask for help."
            : "If eating is hard at the moment, for you or for someone you care about, you don't have to deal with it on your own."
    }

    /// Checked on 29 Dec 2026 on beateatingdisorders.org.uk (get-information-and-support/get-help-for-myself/support-now),
    /// nhs.uk (where-to-get-urgent-help-for-mental-health), samaritans.org and giveusashout.org.
    public static let lines: [DistressCard.Line] = [
        DistressCard.Line(name: "Beat", detail: "The UK's eating disorder charity. Free, for any age, usually Monday to Friday, 3pm to 8pm. This is the number for England.",
                          action: "Call 0808 801 0677", link: "tel:08088010677", opens: "Opens Phone to call 0808 801 0677"),
        DistressCard.Line(name: "Your GP", detail: "See your GP as soon as you can. You can take someone with you. Beat isn't open all the time, and isn't for emergencies: use the numbers below for that.",
                          action: "", link: "gp", opens: ""),
        DistressCard.Line(name: "Samaritans", detail: "To talk about anything that's troubling you. Free, day or night, 365 days a year.",
                          action: "Call 116 123", link: "tel:116123", opens: "Opens Phone to call 116 123"),
        DistressCard.Line(name: "Shout", detail: "If you'd rather text. Free, at any time, in the UK.",
                          action: "Text SHOUT to 85258", link: "sms:85258&body=SHOUT", opens: "Opens Messages with SHOUT ready to send to 85258"),
        DistressCard.Line(name: "NHS 111", detail: "For urgent help. Call 111, and choose the mental health option for help with your mental health.",
                          action: "Call 111", link: "tel:111", opens: "Opens Phone to call 111"),
        DistressCard.Line(name: "Emergency", detail: "If your life, or someone else's, is at risk now. Or go to A&E.",
                          action: "Call 999", link: "tel:999", opens: "Opens Phone to call 999")
    ]

    public static let elsewhereTitle = "Beat in Scotland, Wales or Northern Ireland"
    public static let elsewhere: [DistressCard.Line] = [
        DistressCard.Line(name: "Scotland", detail: "", action: "Call 0808 801 0432", link: "tel:08088010432", opens: "Opens Phone to call 0808 801 0432"),
        DistressCard.Line(name: "Wales", detail: "", action: "Call 0808 801 0433", link: "tel:08088010433", opens: "Opens Phone to call 0808 801 0433"),
        DistressCard.Line(name: "Northern Ireland", detail: "", action: "Call 0808 801 0434", link: "tel:08088010434", opens: "Opens Phone to call 0808 801 0434")
    ]

    public static let footer = "Each button opens your Phone or Messages app with the number filled in. Nothing is called or sent until you do it there."
    /// Said when it was the words that opened it: the one thing that changes, and that it isn't a record of why.
    public static let hidesNumbers = "Any health numbers you have here are out of sight now, until you choose to show them again. Inglenook doesn't keep why, and sends nothing about this."
    /// The quiet link on a health plan's page.
    public static let linkTitle = "Finding eating hard?"
}
