import Foundation

/// How wide a list's rows go in a wide window, so a value sits near its name and a line can be read without losing the
/// place (`ReadingList` and `keptToReadingWidth` in the app).
public enum ReadingListMetrics {
    /// The margin an inset grouped list keeps at each side on its own.
    static let edge: CGFloat = 20

    /// The room outside a pair of columns: what is left once each has its reading width and its own
    /// margins, and never less than a little, so the pair doesn't sit against the screen's edge.
    public static func outer(width: CGFloat, reading: CGFloat) -> CGFloat {
        max(12, (width - 2 * (reading + 2 * edge)) / 2)
    }

    /// The room outside one list, at each side, that keeps its rows to the reading width. None where that would move them
    /// only a little: the list is then in line with its title.
    public static func outside(width: CGFloat, reading: CGFloat) -> CGFloat {
        let margin = (width - reading) / 2
        return margin > 3 * edge ? margin - edge : 0
    }

    /// Where to split sections of these sizes, in order, so the two columns are as even as they
    /// can be. The first column takes the extra when they can't be even, as a newspaper's does.
    public static func balancedSplit(_ sizes: [Int]) -> Int {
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
