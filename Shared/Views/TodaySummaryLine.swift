import InglenookCore
import SwiftUI

/// The short line at the top of Today: "3 things on. Piano lesson and Vet clash at 16:30. 2 to-dos
/// overdue." Each sentence is a link that opens what it names. Worked out from `TodaySummary`
/// each time it is drawn, from what was read live, and kept nowhere (rule 6). Plain code, so it is
/// there with no brain (rule 12). Today hides it when there is nothing to say.
struct TodaySummaryLine: View {
    let parts: [TodaySummary.Part]
    let onOpen: (TodaySummary.Target) -> Void

    var body: some View {
        // One run of text, each sentence a link, so the line wraps as words do and stays one or two
        // lines high. As buttons, each sentence needed a 44-point row of its own, and the stacked
        // rows pushed the first event out of the top quarter of the screen (25 Dec 2026).
        parts.indices.reduce(Text("")) { line, index in
            line + (index == 0 ? Text("") : Text(" ")) + sentence(index)
        }
        // Footnote, so a day with a clash still says it on one line at the default size.
        .font(.footnote.weight(.semibold))
        .foregroundStyle(Brand.tileInk)
        .tint(Brand.tileInk)
        .fixedSize(horizontal: false, vertical: true)
        .environment(\.openURL, OpenURLAction { url in
            guard url.scheme == Self.scheme, let index = Int(url.lastPathComponent),
                  parts.indices.contains(index) else { return .discarded }
            onOpen(parts[index].target)
            return .handled
        })
    }

    private static let scheme = "inglenook-summary"

    /// A sentence as a link. A clash or something overdue starts with a warning symbol in ember,
    /// never the colour alone: the words say it.
    private func sentence(_ index: Int) -> Text {
        let part = parts[index]
        var words = AttributedString("\(part.text).")
        words.link = URL(string: "\(Self.scheme)://part/\(index)")
        guard part.needsYou else { return Text(words) }
        return Text(Image(systemName: "exclamationmark.triangle.fill")).foregroundStyle(Brand.emberInk)
            + Text(" ") + Text(words)
    }
}
