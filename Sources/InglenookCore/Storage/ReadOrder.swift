/// Which of several reads of the same thing is held, when they run beside each other and can end in any order. A read that
/// ends after a newer one has been held is left out, so what a calendar held a moment ago never takes the place of what it
/// holds now.
public struct ReadOrder: Sendable, Equatable {
    private var begun = 0
    private var held = 0

    public init() {}

    /// Taken as a read begins, and handed to `holds(_:)` with what it found.
    public mutating func begin() -> Int {
        begun += 1
        return begun
    }

    /// True when what this read found is to be held: nothing newer is.
    public mutating func holds(_ read: Int) -> Bool {
        guard read > held else { return false }
        held = read
        return true
    }
}
