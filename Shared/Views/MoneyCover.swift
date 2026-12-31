import InglenookCore
import SwiftUI

// What shows once money locks itself (30 Dec 2026: a statement being read went on showing its amounts). A screen with
// amounts of its own, held for as long as it is open and not read from the locked file each time, is covered. It stays
// where it was underneath, hidden from sight and from VoiceOver, so unlocking puts the person back.

/// In place of the amounts: what happened, and the way back.
private struct MoneyCover: View {
    let unlock: () -> Void

    var body: some View {
        List {
            Section {
                EmptyState(title: "Money is locked", systemImage: "lock",
                           message: "Unlock it to see the amounts and carry on. Nothing you were doing here is lost.")
                Button("Unlock", systemImage: "lock.open", action: unlock)
                    .accessibilityIdentifier("money-cover-unlock")
            }
            .lookRows()
        }
        .lookPage()
    }
}

private struct MoneyCovered: ViewModifier {
    @Environment(AppModel.self) private var model
    @State private var covering: MoneyCovering
    @State private var sheet: MoneySheet?

    init(fromTheStart: Bool) {
        _covering = State(initialValue: MoneyCovering(fromTheStart: fromTheStart))
    }

    func body(content: Content) -> some View {
        let covers = covering.covers(locked: model.moneyIsLocked)
        content
            .opacity(covers ? 0 : 1)
            .allowsHitTesting(!covers)
            // While it is covered the page gives VoiceOver no rows, a list's included, and the cover is the only thing there.
            .accessibilityElement(children: covers ? .ignore : .contain)
            .accessibilityHidden(covers)
            .overlay {
                if covers {
                    MoneyCover { sheet = .unlock }
                        .accessibilityElement(children: .contain)
                        .accessibilityAddTraits(.isModal)
                }
            }
            .onAppear { covering.seen(locked: model.moneyIsLocked) }
            .onChange(of: model.moneyIsLocked) { _, locked in
                covering.seen(locked: locked)
                if locked { putKeyboardAway() }
            }
            .moneySheet($sheet)
    }
}

extension View {
    /// On a screen that holds amounts of its own, after `lookPage()`: covers it while money is locked. With
    /// `fromTheStart` false, only once money locks itself while the screen is up, for one that may be used while it is
    /// locked, such as adding a bill.
    func coversMoney(fromTheStart: Bool = true) -> some View { modifier(MoneyCovered(fromTheStart: fromTheStart)) }
}
