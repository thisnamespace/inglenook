import Foundation
import Testing
@testable import InglenookCore

@Suite("How wide a list's rows go")
struct ReadingListMetricsTests {
    private let reading: CGFloat = 672

    @Test("On an iPad the rows stop at the reading width, in the middle")
    func wide() {
        // 11 and 13 inch iPads, upright, turned, and beside the sidebar.
        for width: CGFloat in [834, 890, 1024, 1194, 1366] {
            let rows = width - 2 * ReadingListMetrics.outside(width: width, reading: reading) - 2 * ReadingListMetrics.edge
            #expect(rows == reading, "\(width) points wide has rows of \(rows)")
        }
    }

    @Test("An iPhone, a sheet and an iPad mini keep the list as it is, and so does a list already kept to the width")
    func narrow() {
        for width: CGFloat in [0, 375, 440, 704, 712, 744] {
            #expect(ReadingListMetrics.outside(width: width, reading: reading) == 0)
        }
        // At the largest text the reading width is wider than any screen.
        #expect(ReadingListMetrics.outside(width: 1366, reading: 2_000) == 0)
    }

    @Test("Two columns hold about as many rows each")
    func split() {
        #expect(ReadingListMetrics.balancedSplit([3, 3]) == 1)
        #expect(ReadingListMetrics.balancedSplit([1, 1, 6]) == 2)
        #expect(ReadingListMetrics.balancedSplit([4]) == 1)
    }
}
