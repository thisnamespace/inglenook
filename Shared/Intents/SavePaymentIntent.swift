#if os(iOS)
import AppIntents
import Foundation
import InglenookCore

/// "Save a payment" (Michael, 26 Dec 2026): for the Shortcuts app's Transaction automation, which runs as a card is
/// tapped and hands over the amount, the place and the card. It seals them to Capture's public key and never sees
/// the vault, a brain or the network. It says only whether it worked: never the amount, the place or the card.
/// Off until "Save payments as you spend" is on, and then a payment goes in without a tap, since the person set the
/// automation up to do just that.
struct SavePaymentIntent: AppIntent {
    static let title: LocalizedStringResource = "Save a payment"
    static let description = IntentDescription(
        "Keeps what you paid, sealed, for Inglenook to read when you next open it. For an automation that runs when you tap a card. It never opens the app.")
    static let openAppWhenRun = false
    // It runs while the phone is locked: it can add a sealed payment and read nothing.
    static let authenticationPolicy: IntentAuthenticationPolicy = .alwaysAllowed

    // Text, and none of them needed: the action never stops to ask, and says what is missing instead.
    @Parameter(title: "Amount", description: "The transaction's Amount.")
    var amount: String?

    @Parameter(title: "Place", description: "The transaction's Merchant.")
    var place: String?

    @Parameter(title: "Card", description: "The transaction's Card or Pass.")
    var card: String?

    static var parameterSummary: some ParameterSummary {
        Summary("Save a payment of \(\.$amount) at \(\.$place) with \(\.$card)")
    }

    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        guard let root = CaptureInboxLocation.root else { return .result(value: QuietInbox.Refusal.notWritten.message) }
        let refused = QuietInboxFolder(root: root).savePayment(amount: amount, place: place, card: card, now: Date())
        return .result(value: refused?.message ?? "Saved for Inglenook.")
    }
}
#endif
