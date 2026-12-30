#if os(iOS)
import AppIntents
import Foundation
import InglenookCore

// "Add details to Inglenook" (30 Dec 2026): Siri or a Shortcut fills a field for each thing about one day, and Siri
// reads them back before it hands them over. It seals them to Capture's public key and never sees the vault, a brain
// or the network. They wait for a tap in Inglenook, and only the form's own Save adds them (rules 4 and 10).
//
// Siri runs it when someone says "Add details to Inglenook", on any iOS 27. For Siri AI to fill the fields by itself,
// from an email it found, the intent has to be a tool: part of Apple's Siri AI Developer Preview, on iOS 27.3 or later
// and only in a build signed for development or given to TestFlight's internal testers. Once an app has one tool, its
// App Shortcuts phrases stop working with Siri. So it is off unless Config/Local.xcconfig switches it on (Config/Local.xcconfig.example),
// which needs Xcode 27.3 or later. Without it nothing here needs more than iOS 27's first SDK.
#if INGLENOOK_SIRI_TOOL && compiler(>=6.4)
@AppIntent(.tool)
#endif
struct AddDetailsIntent: AppIntent {
    static let title: LocalizedStringResource = "Add details to Inglenook"
    static let description = IntentDescription(
        "Hands Inglenook the details of one event or thing to remember, such as a dress-up day found in an email from school. Give only the details, never the email's text. Use it once for each day. Nothing is added to a calendar until the person opens Inglenook and saves it.")
    static let openAppWhenRun = false
    // It reads back words that may be from an email, so the phone is unlocked first.
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "What it is", description: "A short name for it, such as Dress-up day or Ballet show. A few words, not a sentence.",
               requestValueDialog: "What is it?")
    var what: String

    @Parameter(title: "Day", description: "The day it is on, with the right year. For something to hand in, the day it is due.",
               kind: .date, requestValueDialog: "Which day is it?")
    var day: Date

    @Parameter(title: "Time", description: "The time it starts. Leave it out if no time was given.", kind: .time)
    var time: Date?

    @Parameter(title: "Place", description: "Where it is, such as Town Hall. Leave it out if no place was given.")
    var place: String?

    @Parameter(title: "Who it's for", description: "The first name of the family member it is for. Leave it out if that isn't clear.")
    var who: String?

    @Parameter(title: "What to bring", description: "Things to bring, pay or hand in, each a few words, with commas between them.")
    var bring: String?

    @Parameter(title: "What to wear", description: "Things to wear, each a few words, with commas between them.")
    var wear: String?

    @Parameter(title: "Where it came from", description: "Where the details were found, in a few words, such as ballet email. Not the email's text, and no link.")
    var cameFrom: String?

    static var parameterSummary: some ParameterSummary {
        Summary("Add \(\.$what) on \(\.$day) to Inglenook") {
            \.$time
            \.$place
            \.$who
            \.$bring
            \.$wear
            \.$cameFrom
        }
    }

    func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let root = CaptureInboxLocation.root else { return .result(dialog: "\(QuietInbox.Refusal.notWritten.message)") }
        let inbox = QuietInboxFolder(root: root)
        // Capture off, or no room: said before anything is asked.
        if let refusal = inbox.detailsRefusal(now: Date()) { return .result(dialog: "\(refusal.message)") }
        let details: SavedDetails
        switch SavedDetails.read(what: what, day: day, time: time, place: place, who: who, bring: bring, wear: wear, cameFrom: cameFrom, now: Date()) {
        case .success(let read): details = read
        case .failure(let refusal): return .result(dialog: "\(refusal.message)")
        }
        // Exactly what will be handed over. No ends it here, with nothing kept.
        let words = details.readBack(now: Date(), calendar: .current)
        try await requestConfirmation(actionName: .continue, dialog: "\(words)")
        if let refusal = inbox.saveDetails(details, now: Date()) { return .result(dialog: "\(refusal.message)") }
        await QuietNotice.sendIfDue(inbox)
        return .result(dialog: "\(SavedDetails.handedOver)")
    }
}
#endif
