import AppIntents
import Foundation
import InglenookCore
import Observation
import UniformTypeIdentifiers

/// Holds what Siri heard until Inglenook is unlocked. In memory only: never written to disk.
@MainActor
@Observable
final class IntentInbox {
    static let shared = IntentInbox()
    var pendingPhrase: String?
    /// A question for Ask written by Inglenook around someone's words, such as "Break this down" on
    /// a to-do, with the feature whose brain answers it. Whatever it leads to waits for your Confirm.
    var pendingAsk: HandedAsk?
    /// From "Add a chore in Inglenook": a title for the reminder form, which you check and save.
    var pendingChore: String?
    /// From "Talk to Inglenook": Ask starts a hands-free conversation once Inglenook is unlocked.
    var startTalking = false
    /// A part of the day to be heard, from a tap, the evening's notification or a Shortcut (`HeardPart`).
    var pendingHeard: HeardPart?
    /// From "Read this in Inglenook": text, a picture or a PDF for the Capture sheet. Read only once
    /// Inglenook is unlocked; dropped unread if Capture is off.
    var pendingCapture: CaptureHandover?
    /// Pictures shared through the share extension, with the text read from them, so Capture can
    /// offer to delete the originals once everything found in them is dealt with. Memory only.
    var pendingPictures: [CapturePictureText] = []
}

/// The text read from some shared pictures, and their fingerprints.
struct CapturePictureText: Equatable {
    let text: String
    let pictures: [CapturePicture]
}

/// A question Inglenook wrote for Ask, and the feature it is for, so that feature's brain answers.
struct HandedAsk: Equatable {
    let prompt: String
    let feature: BrainFeature

    init(_ prompt: String, for feature: BrainFeature) {
        self.prompt = prompt
        self.feature = feature
    }

    /// Nothing to ask: it only brings the conversation forward, from the speaking mark.
    /// On Home the day may be on show, and choosing the tab alone leaves it there.
    static let onlyOpens = HandedAsk("", for: .ask)
}

/// "Add a family event in Inglenook". Siri asks for the event, then opens Inglenook. The app
/// unlocks with Face ID, works the event out with the brain you chose, and shows it for you
/// to confirm. Nothing is added from the lock screen.
struct AddFamilyEventIntent: AppIntent {
    static let title: LocalizedStringResource = "Add a family event"
    static let description = IntentDescription(
        "Hands what you say to Inglenook, which works out the event and asks you to confirm it.")
    static let openAppWhenRun = true

    @Parameter(title: "Event", requestValueDialog: "What's the event?")
    var phrase: String

    @MainActor
    func perform() async throws -> some IntentResult {
        IntentInbox.shared.pendingPhrase = phrase
        return .result()
    }
}

/// "Talk to Inglenook". Opens Inglenook, which unlocks with Face ID and starts listening on Ask.
/// You speak, it answers aloud, then listens again. Siri hands nothing over: the conversation,
/// the brain and the vault stay in the app (rule 10).
struct TalkIntent: AppIntent {
    static let title: LocalizedStringResource = "Talk to Inglenook"
    static let description = IntentDescription(
        "Opens Inglenook and starts a spoken conversation with your assistant.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        IntentInbox.shared.startTalking = true
        return .result()
    }
}

/// "Good morning Inglenook", and an action for Shortcuts, such as when an alarm is stopped. Opens Inglenook, which
/// unlocks with Face ID and says the day aloud. Siri is handed nothing of the family's (rule 10).
struct GoodMorningIntent: AppIntent {
    static let title: LocalizedStringResource = "Good morning"
    static let description = IntentDescription("Opens Inglenook and says the day aloud, in under a minute.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        IntentInbox.shared.pendingHeard = .morning
        IntentInbox.shared.startTalking = true
        return .result()
    }
}

/// "What's on today in Inglenook". Siri reads the briefing at the level chosen in Settings,
/// Briefing: nothing, counts only, or details. The phone must be unlocked.
struct TodayBriefingIntent: AppIntent {
    static let title: LocalizedStringResource = "What's on today"
    static let description = IntentDescription(
        "Reads today's family briefing at the level you chose in Inglenook.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let settings = LockScreenStore.load()
        guard settings.level != .off else {
            return .result(dialog: "Briefings are off. In Inglenook, tap your face on Home, then Notifications, and choose what Siri may read out.")
        }
        guard let briefing = BriefingReader.today(settings: settings) else {
            return .result(dialog: "Inglenook can't read your calendars. Open Inglenook and check Settings, Connections.")
        }
        return .result(dialog: "\(briefing.spoken)")
    }
}

/// "Add a chore in Inglenook". Siri asks for the chore, then opens Inglenook on To do with the
/// form filled in and set to repeat weekly. Nothing is saved until you tap Add.
struct AddChoreIntent: AppIntent {
    static let title: LocalizedStringResource = "Add a chore"
    static let description = IntentDescription(
        "Opens Inglenook with a new chore filled in for you to check and save.")
    static let openAppWhenRun = true

    @Parameter(title: "Chore", requestValueDialog: "What's the chore?")
    var phrase: String

    @MainActor
    func perform() async throws -> some IntentResult {
        IntentInbox.shared.pendingChore = phrase
        return .result()
    }
}

/// "What's left to do in Inglenook". Reads reminders due today and overdue, at the briefing level,
/// and only when Reminders are switched on in Inglenook. The phone must be unlocked.
struct LeftToDoIntent: AppIntent {
    static let title: LocalizedStringResource = "What's left to do"
    static let description = IntentDescription(
        "Reads what's due today and overdue, at the level you chose in Inglenook.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let settings = LockScreenStore.load()
        guard settings.level != .off else {
            return .result(dialog: "Briefings are off. In Inglenook, tap your face on Home, then Notifications, and choose what Siri may read out.")
        }
        guard let briefing = await BriefingReader.leftToDo(settings: settings) else {
            return .result(dialog: "Inglenook can't read your reminders. Open Inglenook and check Settings, Connections.")
        }
        return .result(dialog: "\(briefing.spoken)")
    }
}

/// "Read this in Inglenook". A Shortcuts action, which you can put in the share sheet by turning on
/// Show in Share Sheet for a shortcut that runs it. It hands the text, picture or PDF to Inglenook in
/// memory and opens the app. Nothing is read until Inglenook is unlocked with Face ID: then the Capture
/// sheet finds the dates and proposes events and reminders, each waiting for your tap (rules 4, 6 and 10).
struct ReadInInglenookIntent: AppIntent {
    static let title: LocalizedStringResource = "Read this in Inglenook"
    static let description = IntentDescription(
        "Hands text, a picture or a PDF to Inglenook, which finds the dates in it once unlocked and proposes events and reminders for you to add.")
    static let openAppWhenRun = true
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @available(iOS 26, macOS 26, *)
    static var supportedModes: IntentModes { .foreground(.immediate) }

    @Parameter(title: "File", description: "A picture, a screenshot or a PDF.",
               supportedContentTypes: [.image, .pdf, .plainText],
               inputConnectionBehavior: .connectToPreviousIntentResult)
    var file: IntentFile?

    @Parameter(title: "Text", description: "Some text, such as a message or a letter.")
    var text: String?

    static var parameterSummary: some ParameterSummary {
        Summary("Read \(\.$file) in Inglenook") {
            \.$text
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        var data = file?.data
        var texts = [text].compactMap { $0 }
        // Shared text can arrive as a plain text file. Read it as text.
        if let file, let bytes = data, CaptureHandover.fileKind(of: bytes) == nil,
           file.type?.conforms(to: .plainText) == true, let words = String(data: bytes, encoding: .utf8) {
            texts.append(words)
            data = nil
        }
        let joined = texts.isEmpty ? nil : texts.joined(separator: "\n")
        switch CaptureHandover.make(text: joined, file: data) {
        case .success(let handover):
            IntentInbox.shared.pendingCapture = handover
            return .result()
        case .failure(let problem):
            throw CaptureHandoverError(problem: problem)
        }
    }
}

struct CaptureHandoverError: LocalizedError {
    let problem: CaptureHandover.Problem
    var errorDescription: String? { problem.message }
}

/// A check-in still waiting today, as Siri may name it. Read from the small file outside the
/// vault: the question at Titles, times and names, and only "Check-in" at Counts only.
struct WaitingCheckIn: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Check-in"
    static let defaultQuery = WaitingCheckInQuery()

    /// The check-in's random id, which stays the same from day to day.
    var id: String
    var title: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(title)")
    }
}

struct WaitingCheckInQuery: EntityStringQuery {
    /// Today's waiting check-ins. At Counts only there are no questions to tell them apart, so
    /// one is offered only when it is the only one.
    static func waiting() -> [WaitingCheckIn] {
        let items = CheckInTick.waiting()
        if items.contains(where: { $0.title == nil }) {
            return items.count == 1 ? [WaitingCheckIn(id: items[0].checkIn, title: "Check-in")] : []
        }
        return items.map { WaitingCheckIn(id: $0.checkIn, title: $0.title ?? "Check-in") }
    }

    func entities(for identifiers: [String]) async throws -> [WaitingCheckIn] {
        Self.waiting().filter { identifiers.contains($0.id) }
    }

    func entities(matching string: String) async throws -> [WaitingCheckIn] {
        Self.waiting().filter { $0.title.localizedCaseInsensitiveContains(string) }
    }

    func suggestedEntities() async throws -> [WaitingCheckIn] {
        Self.waiting()
    }
}

/// "I've done a check-in in Inglenook". Recorded without unlocking, through the ledger (rule 10):
/// a line with the check-in's random id, the day and the time. Inglenook isn't opened.
struct CheckInDoneIntent: AppIntent {
    static let title: LocalizedStringResource = "Mark a check-in done"
    static let description = IntentDescription(
        "Marks one of today's check-ins done without opening Inglenook.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

    @Parameter(title: "Check-in", requestValueDialog: "Which check-in?")
    var checkIn: WaitingCheckIn

    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let item = CheckInTick.waiting().first(where: { $0.checkIn == checkIn.id }) else {
            return .result(dialog: "That check-in isn't waiting today.")
        }
        guard await CheckInTick.record(checkInID: item.checkIn, day: item.day) else {
            return .result(dialog: "Inglenook couldn't record that. Unlock this device and try again.")
        }
        return .result(dialog: "Marked done.")
    }
}

/// The phrases work as soon as the app is installed. The app's name has to be in each one.
/// "Ingle" counts as the name too: `INAlternativeAppNames` in `project.yml` makes it a synonym.
struct InglenookShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: TalkIntent(),
            phrases: [
                "Talk to \(.applicationName)",
                "Wake up \(.applicationName)",
                "Start a conversation with \(.applicationName)"
            ],
            shortTitle: "Talk",
            systemImageName: "waveform")
        AppShortcut(
            intent: GoodMorningIntent(),
            phrases: [
                "Good morning \(.applicationName)",
                "Good morning in \(.applicationName)"
            ],
            shortTitle: "Good morning",
            systemImageName: "sunrise")
        AppShortcut(
            intent: TodayBriefingIntent(),
            phrases: [
                "What's on today in \(.applicationName)",
                "\(.applicationName) briefing"
            ],
            shortTitle: "Today's briefing",
            systemImageName: "calendar")
        AppShortcut(
            intent: AddFamilyEventIntent(),
            phrases: [
                "Add a family event in \(.applicationName)",
                "Add an event to \(.applicationName)"
            ],
            shortTitle: "Add family event",
            systemImageName: "calendar.badge.plus")
        AppShortcut(
            intent: LeftToDoIntent(),
            phrases: [
                "What's left to do in \(.applicationName)",
                "\(.applicationName) to do list"
            ],
            shortTitle: "Left to do",
            systemImageName: "checklist")
        AppShortcut(
            intent: AddChoreIntent(),
            phrases: [
                "Add a chore in \(.applicationName)",
                "Add a chore to \(.applicationName)"
            ],
            shortTitle: "Add chore",
            systemImageName: "checklist.unchecked")
        AppShortcut(
            intent: CheckInDoneIntent(),
            phrases: [
                "I've done a check-in in \(.applicationName)",
                "I've done \(\.$checkIn) in \(.applicationName)",
                "Mark \(\.$checkIn) done in \(.applicationName)"
            ],
            shortTitle: "Check-in done",
            systemImageName: "checkmark.circle")
        #if os(iOS)
        AppShortcut(
            intent: AddDetailsIntent(),
            phrases: [
                "Add details to \(.applicationName)",
                "Give \(.applicationName) some details"
            ],
            shortTitle: "Add details",
            systemImageName: "text.badge.plus")
        #endif
    }
}
