/// When a screen that holds amounts of its own is covered. Money locks itself while such a screen is up, and every
/// amount goes in the same moment as the cover comes: here, on the screen under a sheet, and with nothing fading out.
public struct MoneyCovering: Sendable, Hashable {
    /// Covered too when money was locked already as the screen came up. False for a screen that may be used while it is
    /// locked, such as adding a bill.
    public let fromTheStart: Bool
    private var wasOpen = false

    public init(fromTheStart: Bool = true) {
        self.fromTheStart = fromTheStart
    }

    /// The screen has been up with money open, so it may hold an amount.
    public mutating func seen(locked: Bool) {
        if !locked { wasOpen = true }
    }

    /// Worked out from the lock each time the screen is drawn, never a moment later.
    public func covers(locked: Bool) -> Bool {
        locked && (fromTheStart || wasOpen)
    }

    /// Whether amounts may come or go with an animation. Never as money locks: a row sliding away is still there to read.
    public static func animates(toLocked: Bool) -> Bool { !toLocked }
}
