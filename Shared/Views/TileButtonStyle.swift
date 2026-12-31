import SwiftUI

/// The system's prominent button, with a label that can be read on it. The system writes in white on the tint, which in
/// dark is a pale colour, so the label is `Brand.onTile`. While the button can't be used the system's fill is a grey, and
/// the label is in the muted ink: one meant for the tint was dark on dark there (Michael's iPad, 31 Dec 2026).
///
/// Every prominent button in the tint is one of these: `.buttonStyle(.tile)`.
struct TileButtonStyle: PrimitiveButtonStyle {
    func makeBody(configuration: PrimitiveButtonStyleConfiguration) -> some View {
        TileButton(configuration: configuration)
    }
}

private struct TileButton: View {
    @Environment(\.isEnabled) private var isEnabled
    let configuration: PrimitiveButtonStyleConfiguration

    /// A destructive one is the system's red, which has white words.
    private var ink: Color {
        guard isEnabled else { return Brand.inkMuted }
        return configuration.role == .destructive ? .white : Brand.onTile
    }

    var body: some View {
        Button(configuration)
            .buttonStyle(.borderedProminent)
            .foregroundStyle(ink)
    }
}

extension PrimitiveButtonStyle where Self == TileButtonStyle {
    static var tile: TileButtonStyle { TileButtonStyle() }
}
