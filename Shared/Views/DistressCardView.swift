import InglenookCore
import SwiftUI

/// A request to show the card. `carryOn` is set when words meant for a brain were held back:
/// "Send it anyway" runs it. Nil when the card was opened from "Need to talk to someone?".
/// Held in the view's memory only, and dropped with the card: nothing is kept or sent.
struct DistressCardRequest: Identifiable {
    let id = UUID()
    var carryOn: (() -> Void)?

    /// The card, holding the send back, when `DistressCheck` spots the words; otherwise nil, and
    /// the caller sends as usual.
    static func holding(_ words: String, send: @escaping () -> Void) -> DistressCardRequest? {
        DistressCheck.spots(words) ? DistressCardRequest(carryOn: send) : nil
    }
}

/// The calm card from `DistressCard`: 999, NHS 111, Samaritans and Shout, each a link the person
/// taps that opens their own Phone or Messages app (rule 1's note). Plain code, no brain. Nothing
/// about it is kept, sent or put in the Sent log.
struct DistressCardView: View {
    let carryOn: (() -> Void)?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(DistressCard.lead(spotted: carryOn != nil))
                }
                .lookRows()
                Section {
                    ForEach(DistressCard.lines) { line in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(line.name)
                                .font(.headline)
                                .accessibilityAddTraits(.isHeader)
                            Text(line.detail)
                            if let url = URL(string: line.link) {
                                Link(line.action, destination: url)
                                    .accessibilityHint(line.opens)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                } footer: {
                    FooterText(DistressCard.footer)
                }
                .lookRows()
                if let carryOn {
                    Section {
                        Button(DistressCard.carryOn) {
                            dismiss()
                            carryOn()
                        }
                        Button(DistressCard.dontSend) { dismiss() }
                    } footer: {
                        FooterText(DistressCard.heldNote)
                    }
                    .lookRows()
                }
            }
            .lookPage()
            .navigationTitle(DistressCard.title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                if carryOn == nil { CloseToolbarItem() }
            }
        }
    }
}
