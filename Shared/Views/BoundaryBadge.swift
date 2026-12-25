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

    /// The brand's `radius-sm`, the corners of every badge, at every text size, on one line or
    /// wrapped.
    private static let cornerRadius: CGFloat = 8

    var body: some View {
        let leaves = destination != nil
        let words = (by.map { $0 + " \u{00B7} " } ?? "") + (destination.map { "Leaves this device: \($0)" } ?? "On this device")
        // The symbol and the words a fixed step apart, `space-1`, at every size.
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Image(systemName: leaves ? "arrow.up.right" : "lock")
                .foregroundStyle(leaves ? Brand.brassInk : Brand.tileInk)
                .accessibilityHidden(true)
            // The host whole, never hyphenated at the largest text sizes.
            Text(words.addressesKeptWhole)
                .foregroundStyle(Color.primary)
                .accessibilityLabel(words)
        }
        .font(.caption.weight(.medium))
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(leaves ? Brand.brassWash : Brand.tileWash,
                    in: RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous))
        .accessibilityElement(children: .combine)
        // The same gap, `space-1`, from what sits above and below, whatever stack it is in.
        .padding(.vertical, 4)
        .fixedSize(horizontal: false, vertical: true)
    }
}
