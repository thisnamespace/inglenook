import Foundation

// What shows outside Inglenook follows iOS where iOS lets people choose (Michael's decision, 26 Dec
// 2026: "lock screens can show same as WhatsApp etc"). Notifications carry the words the briefing
// level allows, and iOS's Show Previews decides whether they show before Face ID: with previews
// hidden, iOS shows the category's placeholder below, which says only what kind of thing it is.
// Some things never go outside Inglenook, whatever either setting says (`NeverOutside`).

/// What is never shown outside Inglenook, whatever the briefing level or iOS's settings: not in a
/// notification, on a widget, in StandBy or by Siri (Michael's decision, 26 Dec 2026).
public enum NeverOutside {
    public enum Kind: String, CaseIterable, Sendable {
        /// Anything marked Only me, and every event or reminder in a calendar or list that is.
        case onlyMe
        /// Ideas for presents and what was bought: kept in the vault alone, and never handed to the lock screen.
        case giftIdeas
        /// People who visit, when they are coming and anything noted about them (`VisitorBook`).
        case visitors
        /// A child's firsts, and questions to ask, which are for the parents and nobody else.
        case firsts
        /// What someone reads and what they thought of it, which is theirs alone (`MyBooks`).
        case books
        /// Stories: whose they are, what is in them, and that there are any.
        case stories
        /// The family's chat: who wrote in it, and what. Only that there is something new may be said (`FamilyChatNotice`).
        case familyChat
        /// Money beyond the bills list: amounts in a title are taken out, and the bills widget and
        /// nudges never carry one (`LockScreenBill`, `BillNudges`).
        case money
        /// Apple Health's figures, which are read live on the device, and what another adult shared of their steps.
        case health
        /// One-time codes and sign-in messages (`SecurityCodes`): a title holding one isn't said.
        case securityCodes

        public var label: String {
            switch self {
            case .onlyMe: "Anything marked Only me"
            case .giftIdeas: "Ideas for gifts"
            case .visitors: "People who visit, and what is noted about them"
            case .firsts: "Children's firsts, and questions to ask"
            case .books: "Your books, and what you thought of them"
            case .stories: "Your family's stories"
            case .familyChat: "Your family chat, beyond that there's a new message"
            case .money: "Amounts of money, beyond which bills are due"
            case .health: "Health figures"
            case .securityCodes: "Security codes"
            }
        }
    }

    /// Said in place of a title that can't go outside: the word a calendar uses for an event with
    /// none, so nothing says that something was left out.
    public static let withheld = "Untitled"

    /// A title as it may go outside: one holding a security code becomes `withheld`, and any amount
    /// of money is taken out. Everything that puts a title outside the lock passes through here,
    /// through `BriefingBuilder.short`.
    public static func title(_ text: String) -> String {
        guard !text.isEmpty else { return text }
        if SecurityCodes.isSecurityLine(text) { return withheld }
        guard hasAmount(text) else { return text }
        let cut = amountRemoved(from: text)
        let tidy = cut.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            .replacingOccurrences(of: " ,", with: ",")
            .trimmingCharacters(in: CharacterSet(charactersIn: " ,;:-–"))
        return tidy.isEmpty ? withheld : tidy
    }

    /// True when the text holds an amount of money, such as "£250", "€12.50", "50p" or "300 pounds".
    public static func hasAmount(_ text: String) -> Bool {
        amountMatch(in: text)
    }

    // "£250", "$1,200.50", "€ 3k", "GBP 40", "50p" (never "5 p.m."), "300 pounds", "20 quid".
    private static let amountPattern = #"(?:[£$€¥]\s?\d(?:,?\d)*(?:\.\d+)?(?:\s?(?:k|m|bn)\b)?)"#
        + #"|(?:\b(?:gbp|usd|eur)\s?\d(?:,?\d)*(?:\.\d+)?)"#
        + #"|(?:\b\d(?:,?\d)*(?:\.\d+)?\s?(?:p(?![.]?m)|pence|pounds?|quid|dollars?|euros?|gbp|usd|eur)\b)"#

    /// Built once. An `NSRegularExpression` is safe to use from any thread, and is never changed.
    private struct Amount: @unchecked Sendable {
        let regex = try? NSRegularExpression(pattern: amountPattern, options: [.caseInsensitive])
    }
    private static let amountBox = Amount()

    private static func amountMatch(in text: String) -> Bool {
        amountBox.regex?.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    private static func amountRemoved(from text: String) -> String {
        guard let regex = amountBox.regex else { return text }
        return regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "")
    }
}

/// Each kind of notification Inglenook sends, as iOS groups it and hides it. Its category carries
/// `placeholder`, which iOS shows in place of the title and body whenever Show Previews hides them:
/// with Show Previews set to Never, and with When Unlocked (iOS's default) until Face ID or the
/// passcode says the owner is looking. Notifications of a kind share `thread`, so iOS stacks them.
public enum NotificationPreview: String, CaseIterable, Sendable {
    case briefing, tomorrow, newClash, choresOverdue, birthday, leaveBy, bills, checkIn, checkInRoutine, taskTimer, walk, stand, weekBack, nextWeek, workout, way, familyChat

    /// The category's identifier. A check-in's two keep the names they had, so asks already
    /// scheduled keep their buttons.
    public var category: String {
        switch self {
        case .checkIn: "inglenook.checkin"
        case .checkInRoutine: "inglenook.checkin.routine"
        default: "inglenook." + rawValue
        }
    }

    /// The thread iOS stacks a kind's notifications in. A check-in's asks are threaded by check-in.
    public var thread: String { "inglenook." + rawValue }

    /// What iOS shows when previews are hidden: only the kind of thing, or how soon, never a
    /// title, a name, a time or a count of anything private.
    public var placeholder: String {
        switch self {
        case .briefing: "Your morning briefing"
        case .tomorrow: "One line about tomorrow"
        case .newClash: "A new clash in the calendar"
        case .choresOverdue: "Chores are overdue"
        case .birthday: "A birthday is coming up"
        case .leaveBy: "Time to leave soon"
        case .way: "Something about a journey today"
        case .bills: "Something is due soon"
        case .checkIn, .checkInRoutine: "A check-in is waiting"
        case .taskTimer: "Time's up"
        // The same for each, and nothing about health.
        case .walk, .stand, .weekBack, .nextWeek, .workout: "A gentle nudge"
        // All it ever says, with previews shown or hidden.
        case .familyChat: FamilyChatNotice.body
        }
    }

    public init(_ kind: NudgeKind) {
        switch kind {
        case .newClash: self = .newClash
        case .choresOverdue: self = .choresOverdue
        case .birthday: self = .birthday
        case .leaveBy: self = .leaveBy
        case .bills: self = .bills
        }
    }
}

/// The one short line on the first notification Inglenook sends below Titles, times and names,
/// saying how to show more. It goes on whichever of Inglenook's waiting notifications comes first,
/// and once that time has passed it is never added again.
public enum OutsideHint {
    public static let line = "To show more here, open Inglenook, tap your face, then Notifications."

    /// True once the notification that carried the line has come.
    public static func given(hintAt: Date?, now: Date) -> Bool {
        guard let hintAt else { return false }
        return hintAt <= now
    }

    /// The waiting notification to carry the line, by identifier, and when it comes: the earliest
    /// of Inglenook's still to come. Nil at Titles, times and names, once the line has been given,
    /// or with nothing waiting. Only Inglenook's own notifications are picked (`LockScreenItem`).
    public static func carrier(_ pending: [(id: String, fire: Date)], level: BriefingLevel, hintAt: Date?,
                               now: Date) -> (id: String, fire: Date)? {
        guard level != .details, !given(hintAt: hintAt, now: now) else { return nil }
        return pending
            .filter { $0.fire > now && LockScreenItem(notificationID: $0.id) != nil }
            .min { ($0.fire, $0.id) < ($1.fire, $1.id) }
    }

    /// The body with the line added at the end, once.
    public static func body(_ body: String) -> String {
        guard !body.hasSuffix(line) else { return body }
        return body.isEmpty ? line : body + "\n" + line
    }
}

/// iOS's Show Previews for Inglenook, as Notifications describes it.
public enum ShowPreviews: String, Sendable {
    case always, whenUnlocked, never

    /// Widgets and StandBy don't follow Show Previews: iOS has a switch of its own for them.
    public static let widgetsLine = "To hide the widget's words until Face ID knows it's you, switch off Lock Screen Widgets under Allow Access When Locked, in the Settings app, Face ID & Passcode."

    /// What a notification shows with this setting, in a line.
    public var line: String {
        switch self {
        case .always:
            "Show Previews is Always in the Settings app, so notifications show their words on the Lock Screen even before Face ID."
        case .whenUnlocked:
            "Show Previews is When Unlocked in the Settings app, so notifications show their words only once Face ID knows it's you. Before that they say only what kind of thing it is."
        case .never:
            "Show Previews is Never in the Settings app, so notifications say only what kind of thing it is, even once you've unlocked."
        }
    }
}
