import InglenookCore
import SwiftUI

/// The short line at the top of Today: "3 things on. Piano lesson and Vet clash at 16:30. 2 to-dos
/// overdue." Each sentence is a button that opens what it names. Worked out from `TodaySummary`
/// each time it is drawn, from what was read live, and kept nowhere (rule 6). Plain code, so it is
/// there with no brain (rule 12). Today hides it when there is nothing to say.
struct TodaySummaryLine: View {
    let parts: [TodaySummary.Part]
    let onOpen: (TodaySummary.Target) -> Void

    var body: some View {
        // The sentences run on and wrap as words do, so the line grows with the text.
        SentenceFlow(spacing: 6) {
            ForEach(parts) { part in
                Button {
                    onOpen(part.target)
                } label: {
                    sentence(part)
                        // The smallest area the audit accepts for a tap, though the words are smaller.
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(part.text)
                .accessibilityHint(hint(part.target))
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Summary")
    }

    /// The words in the ink of what they mean: a clash or something overdue in ember, beside a
    /// symbol, and the rest in the tint's ink, as a link is. Never the colour alone: the words say it.
    @ViewBuilder private func sentence(_ part: TodaySummary.Part) -> some View {
        if part.needsYou {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .accessibilityHidden(true)
                Text("\(part.text).")
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Brand.emberInk)
        } else {
            Text("\(part.text).")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Brand.tileInk)
        }
    }

    private func hint(_ target: TodaySummary.Target) -> String {
        switch target {
        case .events: "Shows the day's events"
        case .event: "Opens the event"
        case .overdue: "Opens To do at what is overdue"
        case .due: "Shows the day's to-dos"
        }
    }
}

/// Lays its views out in a line, left to right, and starts a new line when the next one would not
/// fit, as words do. Each view keeps its own size: one wider than the line is given the line.
struct SentenceFlow: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let rows = arrange(subviews, width: width)
        let height = rows.map(\.height).reduce(0, +)
        let widest = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? widest, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(subviews, width: bounds.width) {
            var x = bounds.minX
            for (index, size) in zip(row.indices, row.sizes) {
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height
        }
    }

    private struct Row {
        var indices: [Int] = []
        var sizes: [CGSize] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(_ subviews: Subviews, width: CGFloat) -> [Row] {
        var rows: [Row] = []
        var row = Row()
        for (index, subview) in subviews.enumerated() {
            var size = subview.sizeThatFits(.unspecified)
            if size.width > width {
                // Too wide for a line of its own: it wraps inside the width it is given.
                size = subview.sizeThatFits(ProposedViewSize(width: width, height: nil))
            }
            let needed = row.indices.isEmpty ? size.width : row.width + spacing + size.width
            if !row.indices.isEmpty, needed > width {
                rows.append(row)
                row = Row()
            }
            row.width = row.indices.isEmpty ? size.width : row.width + spacing + size.width
            row.height = max(row.height, size.height)
            row.indices.append(index)
            row.sizes.append(size)
        }
        if !row.indices.isEmpty { rows.append(row) }
        return rows
    }
}
