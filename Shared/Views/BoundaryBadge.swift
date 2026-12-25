import SwiftUI

/// Says which side of the device boundary something sits on (docs/design/components/BoundaryBadge.md).
/// The words do the work: the colour and symbol are support, so it reads the same in greyscale.
/// Brass means leaves this device and nothing else; the tile colours mean on this device.
struct BoundaryBadge: View {
    /// Where it goes, such as "Messages". Nil for the "On this device" form.
    let destination: String?
    /// Who it came from, such as the brain that answered, said first. Under an answer in Ask the
    /// badge is the one place the brain is named (AGENTS.md, The name).
    let by: String?

    init(leavesTo destination: String?, by: String? = nil) {
        self.destination = destination
        self.by = by
    }

    var body: some View {
        let leaves = destination != nil
        let words = (by.map { $0 + " \u{00B7} " } ?? "") + (destination.map { "Leaves this device: \($0)" } ?? "On this device")
        Label {
            // The host whole, never hyphenated at the largest text sizes.
            Text(words.addressesKeptWhole)
                .foregroundStyle(.primary)
                .accessibilityLabel(words)
        } icon: {
            Image(systemName: leaves ? "arrow.up.right" : "lock")
                .foregroundStyle(leaves ? Brand.brassInk : Brand.tileInk)
        }
        .font(.caption.weight(.medium))
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(leaves ? Brand.brassWash : Brand.tileWash))
        .fixedSize(horizontal: false, vertical: true)
    }
}
