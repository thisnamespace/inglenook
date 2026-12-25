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
/// window. The rows stop at a reading width and the list sits in the middle, as Settings does on
/// an iPad; the scroll indicator and the grouped background still reach the window's edges.
///
/// Where the window is wide enough for two, it shows two lists side by side, each with its own
/// reading width. Today puts the day's events in one and the rest in the other; To do shares its
/// sections out between them, in order. It stays one column on iPhone, in a narrow iPad window
/// and at the accessibility text sizes, where two would leave each too little room.
struct ReadingList<Content: View>: View {
    enum Split {
        /// Sections marked `.readingColumn(.first)` on the left, the rest on the right.
        case marked
        /// The sections in order, the first ones on the left, so the two columns hold about as many rows.
        case balanced
    }

    let split: Split
    @ViewBuilder let content: Content

    @State private var width: CGFloat = 0
    /// The widest a column's rows go: about the readable width iOS gives text at this size, and
    /// wider as the text grows, so the same words take the same number of lines.
    @ScaledMetric(relativeTo: .body) private var readingWidth: CGFloat = 680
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
                        column(first + second, width: width)
                    } else {
                        HStack(spacing: 0) {
                            column(first, width: width / 2)
                            column(second, width: width / 2)
                        }
                    }
                }
            } else {
                List { content }
                    .contentMargins(.horizontal, margin(width), for: .scrollContent)
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
    }

    /// One column's list, built again from the sections it was given.
    private func column(_ sections: [SectionConfiguration], width: CGFloat) -> some View {
        List {
            ForEach(sections) { section in
                Section {
                    section.content
                } header: {
                    section.header
                } footer: {
                    section.footer
                }
            }
        }
        .contentMargins(.horizontal, margin(width), for: .scrollContent)
    }

    /// The space each side of a column's rows that keeps them to the reading width, and never
    /// less than the list's own margin.
    private func margin(_ width: CGFloat) -> CGFloat {
        max(ReadingListMetrics.edge, (width - readingWidth) / 2)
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

enum ReadingListMetrics {
    /// The margin an inset grouped list keeps at each side on its own.
    static let edge: CGFloat = 20

    /// Where to split sections of these sizes, in order, so the two columns are as even as they
    /// can be. The first column takes the extra when they can't be even.
    static func balancedSplit(_ sizes: [Int]) -> Int {
        guard sizes.count > 1 else { return sizes.count }
        let total = sizes.reduce(0, +)
        var best = 1
        var bestGap = Int.max
        var running = 0
        for index in 0..<(sizes.count - 1) {
            running += sizes[index]
            let gap = abs(total - 2 * running)
            if gap < bestGap {
                best = index + 1
                bestGap = gap
            }
        }
        return best
    }
}
