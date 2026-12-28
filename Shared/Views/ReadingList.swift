import SwiftUI

/// Which column of a wide window a section goes in. `ReadingList` reads it.
enum ReadingColumn: Hashable {
    case first, second
}

extension ContainerValues {
    @Entry var readingColumn: ReadingColumn?
}

extension View {
    /// Puts this section in the first or second column when a `ReadingList` has room for two.
    /// Only a `Section` can carry it: put it on the section, not on a row.
    func readingColumn(_ column: ReadingColumn) -> some View {
        containerValue(\.readingColumn, column)
    }
}

/// A list for reading, as Today and To do are, that keeps its rows from stretching across a wide
/// window. The rows stop at a reading width and sit in the middle, as Settings does on an iPad;
/// the grouped background still reaches the window's edges.
///
/// Where the window is wide enough for two, it shows two lists side by side, each kept to the
/// reading width and the pair kept together in the middle. Today puts the day in the first and
/// the rest in the second; To do shares its sections out between them, in order. VoiceOver reads
/// the first column, then the second, as the eye does.
///
/// It stays one list on an iPhone, in a narrow iPad window and at the accessibility text sizes,
/// where two would leave each too little room. That one list is the content as it is, in a
/// plain `List`, so nothing about it changes there.
struct ReadingList<Content: View>: View {
    enum Split {
        /// Sections marked `.readingColumn(.first)` in the first column, the rest in the second.
        case marked
        /// The sections in order, the first ones in the first column, so the two hold about as many rows.
        case balanced
    }

    let split: Split
    @ViewBuilder let content: Content

    @State private var width: CGFloat = 0
    /// The widest a column's rows go. SwiftUI has no readable content guide, so this is the width
    /// UIKit's `readableContentGuide` gives at the default text size, scaled with the text as that
    /// guide is, so the same words take the same number of lines at every size.
    @ScaledMetric(relativeTo: .body) private var readingWidth: CGFloat = 672
    /// The narrowest window that has two columns, each well over a phone's width.
    @ScaledMetric(relativeTo: .body) private var twoColumnWidth: CGFloat = 960
    @Environment(\.dynamicTypeSize) private var typeSize
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

    init(split: Split, @ViewBuilder content: () -> Content) {
        self.split = split
        self.content = content()
    }

    private var hasRoomForTwo: Bool {
        #if os(iOS)
        guard sizeClass == .regular else { return false }
        #endif
        return !typeSize.isAccessibilitySize && width >= twoColumnWidth
    }

    var body: some View {
        Group {
            if hasRoomForTwo {
                Group(sections: content) { sections in
                    let (first, second) = columns(Array(sections))
                    if first.isEmpty || second.isEmpty {
                        // Everything belongs in one column for now, such as Today with calendars off.
                        column(first + second)
                            .keptToReadingWidth(outside)
                    } else {
                        // Each list keeps the system's own margins, as Settings does, and the room
                        // left over goes outside the pair. Margins set by hand on each list left the
                        // first column against the edge of a 12.9-inch iPad (Michael, 26 Dec 2026).
                        HStack(spacing: 0) {
                            column(first)
                            column(second)
                        }
                        .padding(.horizontal, ReadingListMetrics.outer(width: width, reading: readingWidth))
                        .background { Brand.page.ignoresSafeArea() }
                    }
                }
            } else {
                List { content }
                    .lookPage()
                    .keptToReadingWidth(outside)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    /// One column's list, built again from the sections it was given. A section with no header
    /// or footer is built without one, so it doesn't take the space of an empty one.
    private func column(_ sections: [SectionConfiguration]) -> some View {
        List {
            ForEach(sections) { section in
                switch (section.header.isEmpty, section.footer.isEmpty) {
                case (true, true):
                    Section { section.content }
                    .lookRows()
                case (false, true):
                    Section { section.content } header: { section.header }
                    .lookRows()
                case (true, false):
                    Section { section.content } footer: { section.footer }
                    .lookRows()
                case (false, false):
                    Section { section.content } header: { section.header } footer: { section.footer }
                    .lookRows()
                }
            }
        }
        .lookPage()
    }

    /// The room outside one list that keeps its rows to the reading width. None where that would move
    /// them only a little: the list is then in line with its title and with Settings.
    private var outside: CGFloat {
        ReadingListMetrics.single(width: width, reading: readingWidth).map { $0 - ReadingListMetrics.edge } ?? 0
    }

    private func columns(_ sections: [SectionConfiguration]) -> ([SectionConfiguration], [SectionConfiguration]) {
        switch split {
        case .marked:
            return (sections.filter { $0.containerValues.readingColumn == .first },
                    sections.filter { $0.containerValues.readingColumn != .first })
        case .balanced:
            // A header counts as a row, so a column of many short sections is not made longer.
            let sizes = sections.map { $0.content.count + ($0.header.isEmpty ? 0 : 1) }
            let at = ReadingListMetrics.balancedSplit(sizes)
            return (Array(sections[..<at]), Array(sections[at...]))
        }
    }
}

private extension View {
    /// Room each side of a list, with the page's own colour in it. Outside the list and not its content
    /// margins: beside the sidebar on a 12.9-inch iPad only the trailing one was kept, and the card sat
    /// against the sidebar (Michael, 28 Dec 2026).
    func keptToReadingWidth(_ outside: CGFloat) -> some View {
        padding(.horizontal, outside)
            .background { if outside > 0 { Brand.page.ignoresSafeArea() } }
    }
}

enum ReadingListMetrics {
    /// The margin an inset grouped list keeps at each side on its own.
    static let edge: CGFloat = 20

    /// The room outside a pair of columns: what is left once each has its reading width and its own
    /// margins, and never less than a little, so the pair doesn't sit against the screen's edge.
    static func outer(width: CGFloat, reading: CGFloat) -> CGFloat {
        max(12, (width - 2 * (reading + 2 * edge)) / 2)
    }

    /// The margin of one list kept to the reading width, or nil to leave the system's.
    static func single(width: CGFloat, reading: CGFloat) -> CGFloat? {
        let margin = (width - reading) / 2
        return margin > 3 * edge ? margin : nil
    }

    /// Where to split sections of these sizes, in order, so the two columns are as even as they
    /// can be. The first column takes the extra when they can't be even, as a newspaper's does.
    static func balancedSplit(_ sizes: [Int]) -> Int {
        guard sizes.count > 1 else { return sizes.count }
        let total = sizes.reduce(0, +)
        var best = 1
        var bestGap = Int.max
        var running = 0
        for index in 0..<(sizes.count - 1) {
            running += sizes[index]
            let gap = abs(total - 2 * running)
            // On a tie the later split wins, which leaves the extra in the first column.
            if gap <= bestGap {
                best = index + 1
                bestGap = gap
            }
        }
        return best
    }
}
