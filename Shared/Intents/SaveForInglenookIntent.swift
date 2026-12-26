#if os(iOS)
import AppIntents
import Foundation
import InglenookCore
import UniformTypeIdentifiers

/// "Save for Inglenook" (Michael, 26 Dec 2026): a Shortcuts action that keeps text, a link or the words
/// in a picture without opening the app, for a shortcut that runs by itself. It seals them to Capture's
/// public key and never sees the vault, a brain or the network. Nothing is proposed until Inglenook is
/// opened and unlocked (rules 4 and 10). It says what happened as its result, never with a pop-up.
struct SaveForInglenookIntent: AppIntent {
    static let title: LocalizedStringResource = "Save for Inglenook"
    static let description = IntentDescription(
        "Keeps text, a link or the words in a picture, sealed, for Inglenook to read when you next open it. It never opens the app.")
    static let openAppWhenRun = false
    // It runs while the phone is locked: it can add a sealed item and read nothing.
    static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

    @Parameter(title: "Text", description: "Some text, such as a message.", inputConnectionBehavior: .connectToPreviousIntentResult)
    var text: String?

    @Parameter(title: "Link")
    var link: URL?

    @Parameter(title: "Picture", description: "Its words are read on this device and the picture is dropped.",
               supportedContentTypes: [.image])
    var picture: IntentFile?

    static var parameterSummary: some ParameterSummary {
        Summary("Save \(\.$text) for Inglenook") {
            \.$link
            \.$picture
        }
    }

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        guard let root = CaptureInboxLocation.root else { return .result(value: QuietInbox.Refusal.notWritten.message) }
        var words = [text].compactMap { $0 }.filter { !$0.isEmpty }
        if let data = picture?.data, data.count <= CaptureHandover.maxFileBytes,
           let read = try? await CaptureImageText.text(in: data, longestSide: 2000) {
            words.append(read)
        }
        let inbox = QuietInboxFolder(root: root)
        let refused = inbox.put(text: words.isEmpty ? nil : words.joined(separator: "\n"), link: link?.absoluteString, now: Date())
        await QuietNotice.sendIfDue(inbox)
        return .result(value: refused?.message ?? "Saved for Inglenook.")
    }
}
#endif
