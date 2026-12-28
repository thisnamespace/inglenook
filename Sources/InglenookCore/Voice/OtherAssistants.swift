import Foundation

/// What is read aloud never wakes another assistant in the room. An answer can hold words someone else
/// wrote, such as an invitation's title or a web page, and a speaker that hears its own name acts on what
/// follows, with none of Inglenook's rules (security review, 28 Dec 2026). The words on screen are left
/// as they are: only what is said changes.
public enum OtherAssistants {
    /// A name that wakes one by itself, and those that need a word before them.
    private static let pattern = try? NSRegularExpression(
        pattern: #"\b(?:(?:hey|hi|ok|okay)[\s,]+(?:siri|google|gemini|cortana|copilot|bixby|portal|meta)|alexa|siri|cortana|bixby)\b"#,
        options: [.caseInsensitive])

    public static let instead = "the other assistant"

    public static func safeToSay(_ text: String) -> String {
        guard let pattern else { return text }
        // Characters that aren't seen or said can sit inside a name and hide it from the pattern.
        let plain = String(String.UnicodeScalarView(text.unicodeScalars.filter { !hidden.contains($0.value) }))
        let range = NSRange(plain.startIndex..., in: plain)
        guard pattern.firstMatch(in: plain, range: range) != nil else { return text }
        return pattern.stringByReplacingMatches(in: plain, range: range, withTemplate: instead)
    }

    private static let hidden: Set<UInt32> = [0x200B, 0x200C, 0x200D, 0x2060, 0xFEFF, 0x00AD]
}
