import Foundation
import InglenookCore
#if canImport(FoundationModels)
import FoundationModels

/// What Apple's model fills in for one email, by guided generation. Plain code checks every field
/// afterwards (`MailExtraction.suggestion(from:for:...)`), as it does a rules draft.
@available(iOS 26.0, macOS 26.0, *)
@Generable(description: "The one event or reminder with a date in an email")
struct MailExtractionGuided {
    @Guide(description: "event; reminder for something to bring, return or do by a date; or none when the email has no date",
           .anyOf(["event", "reminder", "none"]))
    var kind: String
    @Guide(description: "A short title with no links, such as Year 3 class assembly. Empty when the kind is none.")
    var title: String
    @Guide(description: "ISO 8601 local time such as 2027-03-12T09:00:00, or a date alone such as 2027-03-12 for all day. Empty when the kind is none.")
    var start: String
    @Guide(description: "ISO 8601 local end time, or empty")
    var end: String
    @Guide(description: "What the email says to wear that day, in its own words with commas between, such as fairy outfit. Empty when it doesn't say.")
    var wear: String
    @Guide(description: "What the email says to bring that day, in its own words with commas between, such as a drink, a towel. Empty when it doesn't say.")
    var bring: String

    /// Low, as for `GuidedReply`: it should copy what the email says, not invent.
    static let options = GenerationOptions(temperature: 0.2)
}
#endif

/// Apple's model reading one email on this device. It gets the message fenced as data, no tools
/// and no other context, and nothing leaves the device. Needs iOS 26 with Apple Intelligence on;
/// without it the plain-code rules read the message instead (rule 12).
enum MailOnDevice {
    /// The reader to hand `MailExtraction`, or nil when Apple's model can't be used. A UI test's
    /// stand-in brain never reads mail.
    static var reader: MailExtraction.Reader? {
        #if DEBUG
        if UITestBrain.mode != nil { return nil }
        #endif
        guard OnDeviceBrain.isAvailable else { return nil }
        return { instructions, prompt in try await found(instructions: instructions, prompt: prompt) }
    }

    static func found(instructions: String, prompt: String) async throws -> MailExtraction.Found? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *) {
            // No tools are passed, so the model can only write the fields above.
            let session = OnDeviceModel.session(instructions: instructions)
            let response = try await session.respond(to: prompt, generating: MailExtractionGuided.self,
                                                     options: MailExtractionGuided.options)
            let item = response.content
            return MailExtraction.Found(kind: item.kind, title: item.title, start: item.start, end: item.end,
                                         wear: item.wear, bring: item.bring)
        }
        #endif
        throw BrainError.unreadableResponse(OnDeviceBrain.unavailableReason)
    }

    /// How much of one email fits in a question to Apple's model on this phone. The same budget as a capture.
    static var characterLimit: Int { CaptureOnDevice.characterLimit }
}
