import Foundation

public enum ToolEffect: String, Codable, Sendable {
    case read
    case write
}

/// A built-in action the brain may ask for. The brain never runs anything itself:
/// it names a tool, and Inglenook checks the user's grant before doing it.
public struct ToolDescriptor: Sendable, Hashable, Identifiable {
    public let id: String
    public let connector: ConnectorID
    public let effect: ToolEffect
    public let summary: String
    /// Argument names and what they hold, shown to the brain in its instructions.
    public let arguments: [String: String]
    /// Always waits for the user's Confirm tap, whatever their approval choice, and whichever
    /// brain or AI app proposed it. Rule 4: deletes, and anything that leaves the house.
    public let alwaysConfirm: Bool

    /// Where the action goes when it leaves the device ("Messages", "Mail", "Shortcuts"), for the
    /// "Leaves this device" badge. Nil for an action that stays on the device.
    public var leavesDeviceTo: String? {
        effect == .write ? ConnectorManifest.manifest(for: connector).leavesDeviceThrough : nil
    }

    /// True for an action that keeps something Inglenook learned: a fact, or a tag on a profile.
    /// It follows the learning switches in What Inglenook knows rather than an approval choice (rule 6).
    public var learns: Bool { id == MemoryItem.saveTool || id == ProfileBook.addTool }

    /// True when the user may choose "Allow and tell me" for this action.
    public var mayRunWithoutAsking: Bool { effect == .write && !alwaysConfirm }

    init(id: String, connector: ConnectorID, effect: ToolEffect, summary: String,
         arguments: [String: String], alwaysConfirm: Bool = false) {
        self.id = id
        self.connector = connector
        self.effect = effect
        self.summary = summary
        self.arguments = arguments
        self.alwaysConfirm = alwaysConfirm
    }

    public static let all: [ToolDescriptor] = [
        ToolDescriptor(id: "calendar.create", connector: .calendar, effect: .write,
                       summary: "Add an event",
                       arguments: ["title": "text",
                                   "start": "ISO 8601 date and time, or the date alone as yyyy-MM-dd for an all-day event",
                                   "end": "ISO 8601 date and time; for an all-day event, its last day as yyyy-MM-dd",
                                   "person": "optional family member's name",
                                   EventRepeat.argument: "optional: daily, weekly, fortnightly, monthly or yearly; nothing else",
                                   EventRepeat.untilArgument: "optional: the last day it repeats, as yyyy-MM-dd; only with repeats"]),
        // Changing what is already there (Michael, 24 Dec 2026): a new title, a new time, or both. It
        // writes over what was there and an event's guests may be told, so it always waits for a tap, or for the
        // person's yes where they asked for it themselves and nobody is invited (`SpokenYes`).
        ToolDescriptor(id: "calendar.update", connector: .calendar, effect: .write,
                       summary: "Change an event's title, time or repeat",
                       arguments: ["eventID": "id from the context, copied whole with its date", "title": "optional new title",
                                   "start": "optional new ISO 8601 date and time",
                                   "end": "optional new ISO 8601 date and time",
                                   EventRepeat.argument: "optional: daily, weekly, fortnightly, monthly, yearly, or never to stop it repeating",
                                   EventRepeat.untilArgument: "optional: the last day it repeats, as yyyy-MM-dd; only with repeats"],
                       alwaysConfirm: true),
        ToolDescriptor(id: "calendar.delete", connector: .calendar, effect: .write,
                       summary: "Delete an event", arguments: ["eventID": "id from the context, copied whole with its date"],
                       alwaysConfirm: true),
        // Tidy (roadmap 3.6). Never in a read-only, subscribed or birthday calendar, never a repeating event.
        ToolDescriptor(id: "calendar.deleteMany", connector: .calendar, effect: .write,
                       summary: "Delete several events",
                       arguments: ["eventIDs": "comma-separated ids from the context"],
                       alwaysConfirm: true),
        // Only calendars with nothing in them 12 months either side of today.
        ToolDescriptor(id: "calendar.deleteCalendars", connector: .calendar, effect: .write,
                       summary: "Delete unused calendars",
                       arguments: ["calendarIDs": "comma-separated calendar ids"],
                       alwaysConfirm: true),
        ToolDescriptor(id: "reminders.create",connector: .reminders, effect: .write,
                       summary: "Add a reminder",
                       arguments: ["title": "text",
                                   "due": "optional ISO 8601 date and time, or the date alone as yyyy-MM-dd for a day with no time",
                                   "list": "optional list name"]),
        ToolDescriptor(id: "reminders.complete", connector: .reminders, effect: .write,
                       summary: "Tick off a reminder", arguments: ["reminderID": "id from the context"]),
        ToolDescriptor(id: "reminders.update", connector: .reminders, effect: .write,
                       summary: "Change a reminder's title or due date",
                       arguments: ["reminderID": "id from the context", "title": "optional new title",
                                   "due": "optional new ISO 8601 date and time, or the date alone as yyyy-MM-dd for a day with no time"],
                       alwaysConfirm: true),
        ToolDescriptor(id: "reminders.deleteMany", connector: .reminders, effect: .write,
                       summary: "Delete several reminders",
                       arguments: ["reminderIDs": "comma-separated ids from the context"],
                       alwaysConfirm: true),
        // Only lists with no reminders in them, open or ticked off.
        ToolDescriptor(id: "reminders.deleteLists", connector: .reminders, effect: .write,
                       summary: "Delete empty reminder lists",
                       arguments: ["listIDs": "comma-separated list ids"],
                       alwaysConfirm: true),
        ToolDescriptor(id: "memory.save", connector: .memory, effect: .write,
                       summary: "Remember a fact or preference", arguments: ["text": "one sentence"]),
        // Follows the learning switches, as memory.save does. Only adds: removing a tag is the family's own tap.
        ToolDescriptor(id: "profiles.add", connector: .profiles, effect: .write,
                       summary: "Add something to a family member's profile",
                       arguments: ["person": "a name or label from the profiles in the context, such as Child B",
                                   "field": "one of likes, dislikes, food, allergies, access, memberships",
                                   "text": "a word or two, such as climbing"]),
        // Collections (Michael, 26 Dec 2026). Only adds: deleting a thing or a collection is the family's own tap.
        ToolDescriptor(id: CollectionBuild.tool, connector: .profiles, effect: .write,
                       summary: "Build or add to a family member's collection",
                       arguments: ["name": "what they collect, such as Lego Botanical",
                                   "person": "whose it is, as a name or label such as Child B",
                                   "text": "optional: the things they have, one on each line",
                                   "wants": "optional: the things they want, one on each line",
                                   "needs": "optional: the other things in the range, one on each line; only ones you are sure exist",
                                   "fixes": "optional: names you were shown to put right, one on each line, as: the name now => the right name"]),
        // Ask AI to build it (Michael, 27 Dec 2026). A person only adds: it never removes or renames,
        // and never changes an age or stage already set. It always waits for a tap, since a wrong
        // allergy is worse than none (rule 4). Its tags are the family's own words, not learned.
        ToolDescriptor(id: BuildTools.person, connector: .profiles, effect: .write,
                       summary: "Add a family member's profile, or more to one",
                       arguments: ["name": "their name, or a label such as Child B for someone already there",
                                   "stage": "adult or child",
                                   "born": "optional: the month they were born, as yyyy-MM",
                                   "likes": "optional: what they like, one on each line",
                                   "dislikes": "optional: what they dislike, one on each line",
                                   "food": "optional: how they eat, such as vegetarian, one on each line",
                                   "allergies": "optional: only allergies they were said to have, one on each line"],
                       alwaysConfirm: true),
        // Someone the family already put in People who visit (29 Dec 2026). No brain is shown who they are, and
        // it always waits for a tap: a wrong day would have the family shop for no one.
        ToolDescriptor(id: VisitBuild.tool, connector: .profiles, effect: .write,
                       summary: "Put down when a visitor is coming",
                       arguments: ["name": "who is coming to see the family, exactly as they said it",
                                   "day": "the day as yyyy-MM-dd"],
                       alwaysConfirm: true),
        // A family aim (health plan, H5, 28 Dec 2026). It only starts one, for an adult to confirm: no brain is shown
        // an aim or its total, or can tick one.
        ToolDescriptor(id: AimBuild.tool, connector: .profiles, effect: .write,
                       summary: "Suggest something for the family to do together, a number of times by a day",
                       arguments: ["title": "what they'd do, such as Family walks; never about weight, calories or eating less",
                                   "times": "how many times for the whole family together, as a whole number",
                                   "due": "optional: the last day, as yyyy-MM-dd",
                                   "person": "optional: who is taking part, as names or labels separated by commas; leave out for everyone"],
                       alwaysConfirm: true),
        // Chores and bills are reminders. A brain may suggest a chore's stars, 1 to 5 (Michael,
        // 27 Dec 2026), but never sees a total, a reward or what was earned. No price: no brain sees one.
        ToolDescriptor(id: BuildTools.chore, connector: .reminders, effect: .write,
                       summary: "Add a repeating chore",
                       arguments: ["title": "the chore, such as Empty the dishwasher",
                                   "person": "optional: who does it, as a name or label such as Child B",
                                   "repeats": "daily, weekly, fortnightly or monthly",
                                   "due": "optional: the first day, as yyyy-MM-dd",
                                   "stars": "optional: the stars for ticking it off, a whole number from 1 for a quick job to 5 for a big one"]),
        ToolDescriptor(id: BuildTools.bill, connector: .reminders, effect: .write,
                       summary: "Add a bill or renewal",
                       arguments: ["title": "what it is, such as Car insurance",
                                   "kind": "bill, mot, insurance, passport, renewal, subscription or trial",
                                   "due": "the next day it is due, as yyyy-MM-dd",
                                   "repeats": "optional: weekly, monthly, quarterly or yearly"]),
        // Meals (roadmap 2.14). Both add; taking a dish off the plan or deleting a recipe is the family's own tap.
        ToolDescriptor(id: MealProposal.planTool, connector: .meals, effect: .write,
                       summary: "Put a dish on the meal plan",
                       arguments: ["day": "the day as yyyy-MM-dd",
                                   "slot": "breakfast, lunch, dinner or snack",
                                   "title": "the dish; use a recipe's exact title from the context when it is one of the family's",
                                   "person": "optional: who it is for, as names or labels separated by commas; leave out for everyone"]),
        ToolDescriptor(id: MealProposal.recipeTool, connector: .meals, effect: .write,
                       summary: "Save a recipe to the family's recipe book",
                       arguments: ["title": "the recipe's name",
                                   "text": "the ingredients, one on each line, each with its amount, such as 500 g mince",
                                   "body": "optional: the method, one step on each line",
                                   "serves": "optional: how many it serves, as a number"]),
        // Only adds to Inglenook's own shopping list: no brain is shown the list, and taking a thing
        // off is the family's own tap.
        ToolDescriptor(id: MealProposal.shopTool, connector: .meals, effect: .write,
                       summary: "Add to the family's shopping list",
                       arguments: ["text": "what to add: one thing, or several separated by commas, such as milk, eggs"]),
        // Answers with photo ids, dates and labels only: never pixels, places or text found in a photo.
        ToolDescriptor(id: "photos.find", connector: .photos, effect: .read,
                       summary: "Find photos by date, type or label",
                       arguments: ["query": "words such as \"screenshots last week\" or \"dog\""]),
        // iOS shows its own alert as well, and the photos go to Recently Deleted.
        ToolDescriptor(id: "photos.delete", connector: .photos, effect: .write,
                       summary: "Move photos to Recently Deleted",
                       arguments: ["photoIDs": "comma-separated photo ids from photos.find"],
                       alwaysConfirm: true),
        // Anything that leaves the house always waits for a tap (rule 4). Each only fills in iOS's own
        // sheet or opens Shortcuts: the message, email or invite goes when the user taps Send there.
        ToolDescriptor(id: "messages.draft", connector: .messages, effect: .write,
                       summary: "Write a message for you to send",
                       arguments: ["to": "family member's name, or a phone number from the context; comma-separated for more than one",
                                   "body": "the message"],
                       alwaysConfirm: true),
        ToolDescriptor(id: "mail.draft", connector: .mail, effect: .write,
                       summary: "Write an email for you to send",
                       arguments: ["to": "email address from the context; comma-separated for more than one",
                                   "subject": "text", "body": "the email"],
                       alwaysConfirm: true),
        ToolDescriptor(id: "calendar.invite", connector: .invites, effect: .write,
                       summary: "Share an event as an invite",
                       arguments: ["eventID": "id from the context, copied whole with its date"],
                       alwaysConfirm: true),
        ToolDescriptor(id: "shortcuts.run", connector: .shortcuts, effect: .write,
                       summary: "Run one of your Shortcuts",
                       arguments: ["name": "a Shortcut name from the list you were given"],
                       alwaysConfirm: true),
        // A suggestion, never a change made for you: it waits for a tap, then runs as a 7 day trial
        // (roadmap 8.9). Only when a check-in asks: nothing here can touch a dose.
        ToolDescriptor(id: CheckInChange.tool, connector: .checkIns, effect: .write,
                       summary: "Suggest one change to when a check-in asks, tried for 7 days",
                       arguments: ["checkInID": "id from the context",
                                   "firstAsk": "new first ask, 24-hour HH:mm; fill only one of firstAsk, lastAsk and gap",
                                   "lastAsk": "new last ask, 24-hour HH:mm",
                                   "gap": "new minutes between asks, 5 to 120"],
                       alwaysConfirm: true),
        // Controlling the home (Michael's decision, 30 Dec 2026). A brain gives only words, which plain code
        // reads against the home's own list. A brain is never told that list.
        ToolDescriptor(id: HomeTools.control, connector: .homeControl, effect: .write,
                       summary: "Change lights, music, heating, blinds or a scene at home",
                       arguments: ["text": "the change in plain words with the room, such as: turn off the kitchen lights"]),
        // Always a tap, and Face ID with it.
        ToolDescriptor(id: HomeTools.secure, connector: .homeControl, effect: .write,
                       summary: "Change a lock, a garage door or the alarm at home",
                       arguments: ["text": "the change in plain words, such as: lock the front door"], alwaysConfirm: true),
        // It changes what happens later by itself, so it always waits.
        ToolDescriptor(id: HomeTools.automate, connector: .homeControl, effect: .write,
                       summary: "Make an automation at home",
                       arguments: ["text": "one change and when, such as: turn on the hall light at sunset every weekday"], alwaysConfirm: true)
    ]

    public static func descriptor(_ id: String) -> ToolDescriptor? {
        all.first { $0.id == id }
    }
}

/// An action the brain asked for, before it has been checked.
public struct ProposedAction: Codable, Sendable, Hashable, Identifiable {
    public var id: UUID
    public var tool: String
    public var arguments: [String: String]
    /// True when the action came from an email, or from a brain that was shown one.
    /// Such actions always wait for the user, whatever the grant says.
    public var fromMail: Bool
    /// True when the brain that proposed it was shown something another person wrote, such as an
    /// invitation. Such actions always wait for the user too. Set by `MailRule.actions` only: it
    /// is not read from a brain's reply, so a brain can't clear it.
    public var fromOthers = false

    public init(id: UUID = UUID(), tool: String, arguments: [String: String], fromMail: Bool = false) {
        self.id = id
        self.tool = tool
        self.arguments = arguments
        self.fromMail = fromMail
    }

    enum CodingKeys: String, CodingKey { case tool, arguments, fromMail }

    /// The action with only the arguments its tool declares. For anything a brain, a pasted
    /// answer or an AI app proposes: they are told those arguments and no others, so an extra
    /// one, such as notes on a new event, is dropped unread. An unknown tool is left as it is,
    /// and `ActionValidator` refuses it.
    public var keepingDeclaredArguments: ProposedAction {
        guard let descriptor = ToolDescriptor.descriptor(tool) else { return self }
        var copy = self
        copy.arguments = arguments.filter { descriptor.arguments[$0.key] != nil }
        return copy
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = UUID()
        tool = try container.decode(String.self, forKey: .tool)
        arguments = try container.decodeIfPresent([String: ArgumentValue].self, forKey: .arguments)?
            .compactMapValues(\.text) ?? [:]
        // A brain can only set this, never clear it: `MailRule.actions` marks the reply after it is parsed.
        fromMail = try container.decodeIfPresent(Bool.self, forKey: .fromMail) ?? false
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(tool, forKey: .tool)
        try container.encode(arguments, forKey: .arguments)
        if fromMail { try container.encode(true, forKey: .fromMail) }
    }
}

/// One argument as a brain wrote it. Brains are told every argument is text, but some send a number
/// ("serves": 4, "hour": 18), a true or false, or a list of ids. Each is read as the text it stands
/// for, so the action isn't lost for the way it was written. A null, or anything nested deeper, is
/// left out, and the action's own checks then say what is missing.
struct ArgumentValue: Decodable {
    let text: String?

    init(from decoder: Decoder) throws {
        let single = try decoder.singleValueContainer()
        if single.decodeNil() {
            text = nil
        } else if let value = try? single.decode(String.self) {
            text = value
        } else if let value = try? single.decode(Bool.self) {
            text = value ? "true" : "false"
        } else if let value = try? single.decode(Double.self) {
            text = ArgumentValue.number(value)
        } else if let values = try? single.decode([ArgumentValue].self) {
            let parts = values.compactMap(\.text)
            text = parts.isEmpty ? nil : parts.joined(separator: ", ")
        } else {
            text = nil
        }
    }

    /// 4 as "4", not "4.0"; 2.5 as "2.5".
    static func number(_ value: Double) -> String {
        if value.rounded() == value, abs(value) < 1e15 { return String(Int(value)) }
        return String(value)
    }
}

/// Who proposed an action. "Allow and tell me" depends on it. It has a raw value so that a change
/// waiting for a tap can be kept across a lock with its proposer (`KeptPending`).
public enum Proposer: String, Codable, Sendable, Equatable {
    /// Apple's model on this device.
    case onDeviceBrain
    /// Claude, ChatGPT, Gemini or Ollama, through the user's key or host.
    case cloudBrain
    /// A skill the user approved. Its writes always wait.
    case skill
    /// An AI app using Inglenook as a connector on the Mac. Always waits (rule 8).
    case macApp
    /// A "please add this" request from another family member's phone. Always waits, reads
    /// included: nothing from the family channel runs without the user's tap (rule 4).
    case family
    /// Plain code reading something you pasted, picked or dropped on the Capture sheet. The text
    /// is someone else's words (a school letter, a screenshot), so every action waits for your tap.
    case capture
    /// An answer the user pasted into Ask, such as Claude's from the Claude app. Always waits,
    /// reads included. Inglenook sets the proposer, so nothing in the pasted text can change it.
    case pastedAnswer

    /// An AI the person asked, rather than a skill, an app or someone else's words.
    public var isBrain: Bool { self == .onDeviceBrain || self == .cloudBrain }
}

public enum ActionDecision: Sendable, Equatable {
    /// A read: runs, and the answer goes back to the brain.
    case run
    /// A write the user chose to allow: runs, then Inglenook says what it did and offers undo.
    case runAndTell
    case needsConfirmation
    case denied(String)

    /// The same with the person gone from Inglenook and its lock not yet due. Nobody is there to be told, or to undo
    /// it, so what would have run waits on a card.
    public func waiting(ifAway isAway: Bool) -> ActionDecision {
        switch self {
        case .run, .runAndTell: isAway ? .needsConfirmation : self
        case .needsConfirmation, .denied: self
        }
    }
}

public enum ActionValidator {
    /// The most text one action's arguments may hold, names and values together.
    public static let maxArgumentCharacters = 20_000

    /// Decides what happens to an action the brain proposed. Unknown tools and anything
    /// above the user's grant are refused, whatever the brain says. Rule 4.
    public static func decide(_ action: ProposedAction, policy: AccessPolicy, from proposer: Proposer) -> ActionDecision {
        guard let tool = ToolDescriptor.descriptor(action.tool) else {
            return .denied("That isn't something Inglenook can do")
        }
        // An email can run to pages; nothing a brain or an AI app proposes needs more than this.
        guard action.arguments.reduce(0, { $0 + $1.key.count + $1.value.count }) <= maxArgumentCharacters else {
            return .denied("That is too long for Inglenook to act on")
        }
        let name = ConnectorManifest.manifest(for: tool.connector).name
        guard policy.allows(tool.effect, on: tool.connector) else {
            return .denied("\(name) is not set to allow this")
        }
        let grant = policy.grant(for: tool.connector)
        // A fact to remember follows the learning switches instead, so an old approval on it is ignored.
        let learns = tool.learns
        if tool.effect == .write && !learns && grant.approval(for: tool.id) == .never {
            return .denied("\(name) is set to never allow this")
        }
        // Inglenook only opens a Shortcut the user named in Settings (rule 5: data, not code).
        if tool.id == ShortcutLink.tool && policy.allowedShortcut(named: action.arguments["name"] ?? "") == nil {
            return .denied("Shortcuts may only run the Shortcuts on your list in Settings")
        }
        // A fact to remember, or a tag for a profile, follows the learning switch for where it came
        // from (rule 6), in place of the action's own approval. The fixed limits below still apply.
        // A change to a check-in is learning from its history, so it follows that switch too (rule 6).
        if tool.connector == .checkIns && policy.learning.mode(for: .checkIns) == .off {
            return .denied("Not changed: learning from \(LearningSource.checkIns.phrase) is off")
        }
        if learns {
            let source = LearningSource(proposer: proposer, fromMail: action.fromMail)
            switch policy.learning.mode(for: source) {
            case .off: return .denied("Not remembered: learning from \(source.phrase) is off")
            case .askMe: return .needsConfirmation
            case .learnAndShow: break
            }
        }
        // The fixed limits (rule 4). Anything from an email, a capture or another family member's
        // phone waits for a tap, reads included.
        if proposer == .capture && !policy.allows(.read, on: .capture) {
            return .denied("Capture is off")
        }
        // The same goes for a brain that was shown another person's words, such as an invitation.
        if action.fromMail || action.fromOthers || proposer == .capture || proposer == .family { return .needsConfirmation }
        // Anything from a pasted answer waits too, reads included: no grant or choice lifts it.
        if proposer == .pastedAnswer { return .needsConfirmation }
        guard tool.effect == .write else { return .run }
        // Deletes and anything that leaves the house, and anything from a skill or an AI app
        // on the Mac, wait for a tap whatever the choice says.
        if !tool.mayRunWithoutAsking { return .needsConfirmation }
        // A collection's build only adds, unless it puts a name right: that writes over what is there.
        if tool.id == CollectionBuild.tool, action.arguments["fixes"]?.isEmpty == false { return .needsConfirmation }
        switch proposer {
        case .skill, .macApp, .family, .capture, .pastedAnswer: return .needsConfirmation
        case .cloudBrain where !grant.cloudMayAct: return .needsConfirmation
        // At home, a cloud brain waits whatever was chosen (Michael's decision, 30 Dec 2026).
        case .cloudBrain where tool.connector == .homeControl: return .needsConfirmation
        case .onDeviceBrain, .cloudBrain: break
        }
        return learns || grant.approval(for: tool.id) == .allowAndTell ? .runAndTell : .needsConfirmation
    }
}

/// Every argument name an action takes. Apple's models propose actions through a guided type with
/// one field per name (`GuidedAction` in the app), so a test keeps this list in step with the tools.
public enum GuidedActionFields {
    public static let names = ["title", "start", "end", "person", "eventID", "eventIDs", "calendarIDs", "due", "list", "reminderID", "reminderIDs", "listIDs", "text", "query", "photoIDs", "to", "subject", "body", "name", "checkInID", "firstAsk", "lastAsk", "gap", "field", "day", "slot", "serves", "repeats", "repeatsUntil", "wants", "needs", "fixes", "stage", "born", "likes", "dislikes", "food", "allergies", "kind", "stars", "times"]
}

/// Small models sometimes propose adding what they were just shown. A proposal to add an event or
/// reminder the family already has is dropped before it reaches the family, and Ask says so.
public enum RepeatedProposals {
    /// The proposals to go on, and a sentence for each one dropped, to show under the answer: a
    /// proposed change is never dropped without a word.
    public static func sorting(_ actions: [ProposedAction], events: [FamilyEvent], reminderTitles: [String],
                               calendar: Calendar) -> (kept: [ProposedAction], already: [String]) {
        let kept = dropping(actions, events: events, reminderTitles: reminderTitles, calendar: calendar)
        let keptIDs = Set(kept.map(\.id))
        let already = actions.filter { !keptIDs.contains($0.id) }.map { action -> String in
            let title = ProposalSentence.clean(action.arguments["title"] ?? "")
            return action.tool == "reminders.create"
                ? "\(title) is already a reminder, so it wasn't added again"
                : "\(title) is already on the calendar that day, so it wasn't added again"
        }
        return (kept, already)
    }

    /// - Parameters:
    ///   - events: the events Inglenook has read. An event repeats one with the same title on the same day.
    ///   - reminderTitles: open reminders. A reminder repeats one with the same title.
    public static func dropping(_ actions: [ProposedAction], events: [FamilyEvent], reminderTitles: [String],
                                calendar: Calendar) -> [ProposedAction] {
        let reminders = Set(reminderTitles.map(normalised))
        let dayFormatter = DateFormatter()
        dayFormatter.calendar = calendar
        dayFormatter.timeZone = calendar.timeZone
        dayFormatter.locale = Locale(identifier: "en_US_POSIX")
        dayFormatter.dateFormat = "yyyy-MM-dd"
        let eventDays = Set(events.map { normalised($0.title) + "|" + dayFormatter.string(from: $0.start) })
        return actions.filter { action in
            let title = normalised(action.arguments["title"] ?? "")
            switch action.tool {
            case "calendar.create":
                guard let start = action.arguments["start"], start.count >= 10 else { return true }
                return !eventDays.contains(title + "|" + start.prefix(10))
            case "reminders.create":
                return !reminders.contains(title)
            default:
                return true
            }
        }
    }

    private static func normalised(_ title: String) -> String {
        title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }
}
