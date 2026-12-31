import Foundation

// Text copied from a screenshot brings the phone's own screen with it: the clock, the battery and the names of buttons
// (Michael's recording, 31 Dec 2026, where a pasted list began with the time and ended "Ask Claude"). They are nobody's
// words, so they are dropped before a pasted message goes to an AI. Only from the top and the bottom, and only when the
// top reads as a status bar: a time or a percentage among the words is the person's own. Plain code, with no model.

public enum ScreenWords {
    private static func has(_ pattern: String, _ line: String) -> Bool {
        line.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// A line that is all status bar, such as "20:56" or "5G 87%".
    static func isStatusBar(_ line: String) -> Bool {
        let words = line.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty, words.count <= 4 else { return false }
        let isTimeOrCharge = { (word: String) -> Bool in has(#"^(?:\d{1,2}[:.]\d{2}|\d{1,3}%)$"#, word) }
        return words.contains(where: isTimeOrCharge)
            && words.allSatisfy { isTimeOrCharge($0) || has(#"^(?:[345]g\+?|lte|wi-?fi|sos|vpn)$"#, $0) }
    }

    /// What a button or a box on the phone's screen says. Whole lines only.
    private static let buttons: Set<String> = [
        "ask claude", "ask inglenook", "ask anything", "ask", "send", "cancel", "done", "back", "search", "share", "edit",
        "close", "copy", "select all", "look up", "reply", "message", "imessage", "text message", "type a message"
    ]

    static func isButton(_ line: String) -> Bool { buttons.contains(line.lowercased()) }

    /// The words without the screen's own lines. Unchanged when they don't read as copied from a screenshot.
    public static func tidied(_ text: String) -> String {
        let lines = text.components(separatedBy: .newlines)
        let written = lines.indices.filter { !lines[$0].trimmingCharacters(in: .whitespaces).isEmpty }
        let plain = written.map { lines[$0].trimmingCharacters(in: .whitespaces) }
        var head = 0, statusWords = 0, buttonsFound = 0
        while head < plain.count, isStatusBar(plain[head]) {
            statusWords += plain[head].split(whereSeparator: \.isWhitespace).count
            head += 1
        }
        guard head > 0 else { return text }
        while head < plain.count, isButton(plain[head]) {
            buttonsFound += 1
            head += 1
        }
        var tail = 0
        while head + tail < plain.count, isButton(plain[plain.count - 1 - tail]) {
            buttonsFound += 1
            tail += 1
        }
        // One time on a line could be the start of a timetable. Two pieces of a status bar, or a button as well, is a screen.
        guard statusWords >= 2 || buttonsFound > 0, head + tail < plain.count else { return text }
        return lines[written[head]...written[plain.count - 1 - tail]].joined(separator: "\n")
    }
}
