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
    /// Covered too when money was locked already as the screen came up.
    let fromTheStart: Bool
    @State private var wasOpen = false
    @State private var sheet: MoneySheet?

    func body(content: Content) -> some View {
        let covers = model.moneyIsLocked && (fromTheStart || wasOpen)
        content
            .opacity(covers ? 0 : 1)
            .allowsHitTesting(!covers)
            .accessibilityHidden(covers)
            .overlay { if covers { MoneyCover { sheet = .unlock } } }
            .onAppear { if !model.moneyIsLocked { wasOpen = true } }
            .onChange(of: model.moneyIsLocked) { _, locked in
                if locked { putKeyboardAway() } else { wasOpen = true }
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
