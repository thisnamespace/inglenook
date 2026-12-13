import SwiftUI

/// The pair under every proposal (docs/design/components/Button.md): a prominent Confirm and a
/// bordered Skip, side by side at equal width, Confirm on the left, both capsules at the large
/// control size. Skip is a normal answer, so it isn't styled as a cancel. At the accessibility
/// text sizes they stack, Confirm on top, so neither label is cut short.
struct ConfirmSkipButtons: View {
    /// Says what happens, such as "Add event". Confirm unless the action has a plainer verb.
    var confirmTitle: LocalizedStringKey = "Confirm"
    let onConfirm: () -> Void
    let onSkip: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 8))
            : AnyLayout(HStackLayout(spacing: 12))
        layout {
            Button(action: onConfirm) {
                Text(confirmTitle).frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .foregroundStyle(Brand.onTile)

            Button(action: onSkip) {
                Text("Skip").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
        }
        .controlSize(.large)
        .buttonBorderShape(.capsule)
    }
}
