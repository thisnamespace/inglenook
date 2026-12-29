import InglenookCore
import SwiftUI

/// Words meant for a brain that were held back, and what the card is about. Held in the view's memory only.
struct HeldWords {
    enum About { case distress, eating }

    var about = About.distress
    /// "Send it anyway" runs it.
    let send: () -> Void

    func callAsFunction() { send() }
}

/// A request to show the card. `carryOn` is set when words meant for a brain were held back:
/// "Send it anyway" runs it. Nil when the card was opened from "Need to talk to someone?".
/// Held in the view's memory only, and dropped with the card: nothing is kept or sent.
struct DistressCardRequest: Identifiable {
    let id = UUID()
    var carryOn: HeldWords?

    /// The card, holding the send back, when `DistressCheck` or `EatingSupport` spots the words;
    /// otherwise nil, and the caller sends as usual. Words about eating put health numbers out of sight.
    @MainActor static func holding(_ words: String, send: @escaping () -> Void) -> DistressCardRequest? {
        if DistressCheck.spots(words) { return DistressCardRequest(carryOn: HeldWords(send: send)) }
        guard EatingSupport.spots(words) else { return nil }
        HealthNumbers.shared.hide()
        return DistressCardRequest(carryOn: HeldWords(about: .eating, send: send))
    }
}

/// The calm card from `DistressCard`: 999, NHS 111, Samaritans and Shout, each a link the person
/// taps that opens their own Phone or Messages app (rule 1's note). About eating, `EatingSupport`'s, with
/// Beat first. Plain code, no brain. Nothing about it is sent or put in the Sent log.
struct DistressCardView: View {
    let carryOn: HeldWords?
    /// What it is about when nothing was held back.
    var about = HeldWords.About.distress
    @Environment(\.dismiss) private var dismiss

    private var aboutEating: Bool { (carryOn?.about ?? about) == .eating }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(aboutEating ? EatingSupport.lead(spotted: carryOn != nil) : DistressCard.lead(spotted: carryOn != nil))
                }
                .lookRows()
                Section {
                    ForEach(aboutEating ? EatingSupport.lines : DistressCard.lines) { row($0) }
                    if aboutEating {
                        DisclosureGroup(EatingSupport.elsewhereTitle) {
                            ForEach(EatingSupport.elsewhere) { row($0) }
                        }
                    }
                } footer: {
                    FooterText(!aboutEating ? DistressCard.footer
                        : carryOn == nil ? EatingSupport.footer : EatingSupport.footer + " " + EatingSupport.hidesNumbers)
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
            .navigationTitle(aboutEating ? EatingSupport.title : DistressCard.title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                if carryOn == nil { CloseToolbarItem() }
            }
        }
    }

    private func row(_ line: DistressCard.Line) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(line.name)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            if !line.detail.isEmpty { Text(line.detail) }
            if !line.action.isEmpty, let url = URL(string: line.link) {
                Link(line.action, destination: url)
                    .accessibilityHint(line.opens)
            }
        }
        .padding(.vertical, 4)
    }
}
