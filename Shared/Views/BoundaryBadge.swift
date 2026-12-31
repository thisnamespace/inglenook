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
    /// All that shows of something that left, such as "Claude Sonnet 5.6". VoiceOver still hears where it went.
    let showing: String?

    init(leavesTo destination: String?, by: String? = nil, showing: String? = nil) {
        self.destination = destination
        self.by = by
        self.showing = showing
    }

    /// The brand's `radius-sm`, the corners of every badge, at every text size, on one line or
    /// wrapped.
    private static let cornerRadius: CGFloat = 8

    var body: some View {
        let leaves = destination != nil
        let lead = (by.map { $0 + " \u{00B7} " } ?? "") + (destination == nil ? "On this device" : "Leaves this device:")
        let words = lead + (destination.map { " " + $0 } ?? "")
        // The symbol and the words a fixed step apart, `space-1`, at every size.
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Image(systemName: leaves ? "arrow.up.right" : "lock")
                .foregroundStyle(leaves ? Brand.brassInk : Brand.tileInk)
                .accessibilityHidden(true)
            if destination != nil, let showing {
                Text(showing)
                    .foregroundStyle(Color.primary)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(words)
            } else if let destination {
                // Where it goes is never split: not hyphenated, and not broken at a dot ("api." then
                // "anthropic.com" read as two things at the largest sizes on iPad, 28 Dec 2026). Beside
                // the words when it fits, else on a line of its own under them, shortened in the
                // middle if even that is too narrow (Michael's answer 76). VoiceOver hears all of it.
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(lead)
                        Text(destination).fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(lead)
                        Text(destination).lineLimit(1).truncationMode(.middle)
                    }
                }
                .foregroundStyle(Color.primary)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(words)
            } else {
                Text(lead)
                    .foregroundStyle(Color.primary)
            }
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
