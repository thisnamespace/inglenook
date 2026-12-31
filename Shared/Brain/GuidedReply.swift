#if canImport(FoundationModels)
import FoundationModels
import InglenookCore

/// `BrainReply`'s shape for Apple's models. Guided generation constrains what the model writes to
/// this type, so the answer can't come back as broken JSON. Every action still goes through
/// `ActionValidator` and every skill waits for approval, as with any brain.
@available(iOS 26.0, macOS 26.0, *)
@Generable(description: "Inglenook's answer to the family")
struct GuidedReply {
    @Guide(description: "The answer in a few brief, plain sentences of British English that read well aloud. No JSON, lists or markdown.")
    var reply: String

    @Guide(description: "Ids of the events, reminders or facts the reply talks about, copied from the square brackets in the context, without the source.",
           .maximumCount(6))
    var mentions: [String]

    @Guide(description: "Changes the family asked for, using only the actions listed in the instructions. Empty when they only asked a question.",
           .maximumCount(5))
    var actions: [GuidedAction]

    @Guide(description: "Routines to propose. Usually empty.", .maximumCount(2))
    var skills: [GuidedSkill]

    @Guide(description: "Lasting facts the family told you about themselves, such as who drives on Tuesdays. Never an event, reminder or anything already in the context. Usually empty.",
           .maximumCount(3))
    var memories: [String]

    /// A low temperature: tried on the on-device model, it kept to the actions asked for and stopped
    /// proposing events and memories nobody asked for.
    static let options = GenerationOptions(temperature: 0.2)

    var brainReply: BrainReply {
        BrainReply(reply: reply,
                   actions: actions.map(\.proposed),
                   skills: skills.map(\.draft),
                   memories: memories,
                   mentions: mentions)
    }
}

/// The answer to a question that asks for nothing to be changed (`AskedForChange`): words, and what they are about. The
/// model has far less to read and nowhere to put a change, so it answers sooner.
@available(iOS 26.0, macOS 26.0, *)
@Generable(description: "Inglenook's answer to the family")
struct GuidedWords {
    @Guide(description: "The answer in a few brief, plain sentences of British English that read well aloud. No JSON, lists or markdown.")
    var reply: String

    @Guide(description: "Ids of the events, reminders or facts the reply talks about, copied from the square brackets in the context, without the source.",
           .maximumCount(6))
    var mentions: [String]

    var brainReply: BrainReply { BrainReply(reply: reply, mentions: mentions) }
}

/// One proposed change. Each argument any action takes has its own field, so the model can only
/// fill real argument names. The list is `GuidedActionFields.names` in InglenookCore, which a test
/// keeps in step with `ToolDescriptor`: add a field here when a tool gains an argument.
@available(iOS 26.0, macOS 26.0, *)
@Generable
struct GuidedAction {
    @Guide(description: "An action id from the list in the instructions", .anyOf(ToolDescriptor.offered.map(\.id)))
    var tool: String
    @Guide(description: "Fill only the arguments this action lists in the instructions; leave the rest empty.")
    var title: String?
    @Guide(description: "ISO 8601 date and time in the family's time zone, such as 2026-12-12T20:00:00, or the date alone, such as 2026-12-12, for an all-day event")
    var start: String?
    @Guide(description: "ISO 8601 date and time in the family's time zone, such as 2026-12-12T20:00:00, or for an all-day event its last day alone, such as 2026-12-12")
    var end: String?
    var person: String?
    var eventID: String?
    var eventIDs: String?
    var calendarIDs: String?
    @Guide(description: "ISO 8601 date and time in the family's time zone, such as 2026-12-12T20:00:00, or the date alone, such as 2026-12-12, for a day with no time")
    var due: String?
    var list: String?
    var reminderID: String?
    var reminderIDs: String?
    var listIDs: String?
    var text: String?
    var query: String?
    var photoIDs: String?
    var to: String?
    var subject: String?
    var body: String?
    var name: String?
    var checkInID: String?
    @Guide(description: "24-hour time, such as 08:30")
    var firstAsk: String?
    @Guide(description: "24-hour time, such as 11:00")
    var lastAsk: String?
    @Guide(description: "Minutes, such as 30")
    var gap: String?
    @Guide(description: "For profiles.add only: likes, dislikes, food, allergies, access or memberships")
    var field: String?
    @Guide(description: "For meals.plan only: the day as yyyy-MM-dd")
    var day: String?
    @Guide(description: "For meals.plan only: breakfast, lunch, dinner or snack")
    var slot: String?
    @Guide(description: "For meals.saveRecipe only: how many it serves, as a number")
    var serves: String?
    @Guide(description: "For calendar.create, calendar.update, chores.add and bills.add only: how often it comes round, as that action lists, or never on a change. Leave empty for a one-off.")
    var repeats: String?
    @Guide(description: "For calendar.create and calendar.update only: the last day it repeats, as yyyy-MM-dd. Only with repeats.")
    var repeatsUntil: String?
    @Guide(description: "For collections.build only: the things they want, one on each line")
    var wants: String?
    @Guide(description: "For collections.build only: the other things in the range, one on each line. Only ones you are sure exist.")
    var needs: String?
    @Guide(description: "For collections.build only: names you were shown to put right, one on each line, as: the name now => the right name")
    var fixes: String?
    @Guide(description: "For profiles.build only: adult or child")
    var stage: String?
    @Guide(description: "For profiles.build only: the month they were born, as yyyy-MM")
    var born: String?
    @Guide(description: "For profiles.build only: what they like, one on each line")
    var likes: String?
    @Guide(description: "For profiles.build only: what they dislike, one on each line")
    var dislikes: String?
    @Guide(description: "For profiles.build only: how they eat, such as vegetarian, one on each line")
    var food: String?
    @Guide(description: "For profiles.build only: allergies they were said to have, one on each line. Never guess one.")
    var allergies: String?
    @Guide(description: "For bills.add only: bill, mot, insurance, passport, renewal, subscription or trial")
    var kind: String?
    @Guide(description: "For chores.add only: the stars for ticking it off, 1 for a quick job to 5 for a big one")
    var stars: String?
    @Guide(description: "For aims.add only: how many times for the whole family together, as a whole number")
    var times: String?

    var proposed: ProposedAction {
        let values: [(String, String?)] = [
            ("title", title), ("start", start), ("end", end), ("person", person), ("eventID", eventID),
            ("eventIDs", eventIDs), ("calendarIDs", calendarIDs), ("due", due), ("list", list), ("reminderID", reminderID),
            ("reminderIDs", reminderIDs), ("listIDs", listIDs), ("text", text), ("query", query), ("photoIDs", photoIDs),
            ("to", to), ("subject", subject), ("body", body), ("name", name), ("checkInID", checkInID),
            ("firstAsk", firstAsk), ("lastAsk", lastAsk), ("gap", gap), ("field", field),
            ("day", day), ("slot", slot), ("serves", serves), ("repeats", repeats), ("repeatsUntil", repeatsUntil),
            ("wants", wants), ("needs", needs), ("fixes", fixes), ("stage", stage), ("born", born), ("likes", likes),
            ("dislikes", dislikes), ("food", food), ("allergies", allergies), ("kind", kind), ("stars", stars), ("times", times)
        ]
        var arguments: [String: String] = [:]
        for (name, value) in values {
            if let value, !value.trimmingCharacters(in: .whitespaces).isEmpty { arguments[name] = value }
        }
        return ProposedAction(tool: tool, arguments: arguments)
    }
}

@available(iOS 26.0, macOS 26.0, *)
@Generable
struct GuidedSkill {
    var name: String
    var instruction: String
    @Guide(description: "Action ids from the list in the instructions")
    var tools: [String]
    @Guide(.anyOf(["manual", "daily", "weekly"]))
    var schedule: String
    @Guide(description: "1 is Sunday to 7 is Saturday. Only for weekly.")
    var weekday: Int?
    @Guide(description: "0 to 23, the time the family gave. For daily and weekly. Never invent one: ask instead.")
    var hour: Int?
    @Guide(description: "0 to 59")
    var minute: Int?

    var draft: SkillDraft {
        let kind = SkillSchedule.Kind(rawValue: schedule) ?? .manual
        return SkillDraft(name: name, instruction: instruction, tools: tools,
                          schedule: SkillSchedule(kind: kind, weekday: weekday, hour: hour, minute: minute))
    }
}
#endif
