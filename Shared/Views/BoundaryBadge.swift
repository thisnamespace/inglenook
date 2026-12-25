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

    /// Half the height of a badge on one line, so a badge that wraps has the same corners as the
    /// capsule it would be on one line. It grows with the text, as the capsule does.
    @ScaledMetric(relativeTo: .caption) private var wrappedRadius: CGFloat = 12

    var body: some View {
        // The system's capsule while the words fit on one line. At large text sizes they wrap, and
        // a capsule that tall would cut into them, so the corners keep the one-line radius.
        ViewThatFits(in: .horizontal) {
            content.fixedSize().background(fill, in: Capsule())
            content.background(fill, in: RoundedRectangle(cornerRadius: wrappedRadius, style: .continuous))
        }
        // The same gap from the words above and below, whatever stack it sits in.
        .padding(.vertical, 4)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var leaves: Bool { destination != nil }

    private var fill: Color { leaves ? Brand.brassWash : Brand.tileWash }

    /// The symbol and the words, a fixed step apart at every size, as a `Label` with the brand's
    /// smallest space between them.
    private var content: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Image(systemName: leaves ? "arrow.up.right" : "lock")
                .foregroundStyle(leaves ? Brand.brassInk : Brand.tileInk)
                .accessibilityHidden(true)
            Text((by.map { $0 + " \u{00B7} " } ?? "") + (destination.map { "Leaves this device: \($0)" } ?? "On this device"))
                .foregroundStyle(Color.primary)
        }
        .font(.caption.weight(.medium))
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}
