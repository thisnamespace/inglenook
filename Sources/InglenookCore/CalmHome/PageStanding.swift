// Where a page that scrolls stands against what is on it. A page that gets shorter while it is scrolled down can be left
// past its own end, with nothing on screen, and `PageReturn` says when to bring it back. Plain numbers, so it is tested.

public enum PageStanding: Equatable, Sendable {
    case onIt
    /// Past the end of a page taller than the screen: its end belongs at the foot.
    case pastItsEnd
    /// Moved up though all of it fits: its top belongs under the header.
    case pastAShortPage

    /// - Parameters:
    ///   - offset: how far down it is, which is minus `top` at rest at the top.
    ///   - top: what covers the top: the header, and the spinner while a pull refreshes.
    ///   - bottom: what covers the foot.
    ///   - screen: the height of the whole of what scrolls, under those two as well.
    public static func of(offset: Double, page: Double, top: Double, bottom: Double, screen: Double) -> PageStanding {
        let end = page + bottom - screen
        // A point's grace, for rounding.
        if offset <= max(end, -top) + 1 { return .onIt }
        return end > -top ? .pastItsEnd : .pastAShortPage
    }
}

/// How far through itself a page is, from 0 at its top to 1 at its end, so that Home can be put back where it was left
/// after another page had its place.
public enum PagePlace {
    /// - Parameters: as `PageStanding.of` has them.
    public static func through(offset: Double, page: Double, top: Double, bottom: Double, screen: Double) -> Double {
        let length = page + bottom - screen + top
        // All of it fits, so there is only its top.
        guard length > 1 else { return 0 }
        return min(max((offset + top) / length, 0), 1)
    }
}

/// Brings a page back once for each time it is left past its end, so that a page that won't move is never asked over and
/// over.
public struct PageReturn: Equatable, Sendable {
    private var hasAsked = false

    public init() {}

    /// Whether to bring it back now.
    /// - Parameter resting: where it came to rest. Nil while a finger is on it, or it still moves.
    public mutating func goesBack(from resting: PageStanding?) -> Bool {
        guard let resting else { return false }
        guard resting != .onIt else {
            hasAsked = false
            return false
        }
        guard !hasAsked else { return false }
        hasAsked = true
        return true
    }

    /// A finger is on it, so where it is left next is a new case.
    public mutating func touched() { hasAsked = false }
}
