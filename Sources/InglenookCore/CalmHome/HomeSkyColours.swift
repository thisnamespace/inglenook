import Foundation

/// The colours of the picture at the top of Home, for one part of the day in light or dark mode. Flat, and every one is
/// from the brand's own families. In dark mode the morning and the day are a calmer blue-green than in light mode, and
/// still plainly day: only the evening and the night are nearly black.
public struct HomeSkyColours: Sendable, Equatable {
    public let sky, orb, far, near, wall, roof, door: LookColour
    /// Light words go on the sky.
    public let isDark: Bool
    /// The words on it: the date, the sentence and the line under it.
    public var ink: LookColour { LookInk.ink.colour(dark: isDark) }

    public init(_ scene: HomeScene, darkMode: Bool) {
        isDark = darkMode || scene.isDark
        wall = LookColour("#F4F2ED")
        roof = LookColour(isDark ? "#06282B" : "#0E5A61")
        switch scene {
        case .morning:
            sky = LookColour(darkMode ? "#35747A" : "#CFE6E4")
            orb = LookColour(darkMode ? "#FFA27C" : "#FFB38F")
            far = LookColour(darkMode ? "#1C666D" : "#9CCBC7")
            near = LookColour(darkMode ? "#0E5A61" : "#6FAFAB")
            door = LookColour("#C9481C")
        case .day:
            sky = LookColour(darkMode ? "#2A7A80" : "#D8EAE8")
            orb = LookColour(darkMode ? "#EBC65C" : "#E0B43C")
            far = LookColour(darkMode ? "#1C666D" : "#9CCBC7")
            near = LookColour(darkMode ? "#0E5A61" : "#6FAFAB")
            door = LookColour("#C9481C")
        case .evening:
            sky = LookColour("#0B2A2E")
            orb = LookColour("#F4F2ED")
            far = LookColour("#123D42")
            near = LookColour("#0E5A61")
            // Someone is in.
            door = LookColour("#FF8656")
        case .night:
            sky = LookColour("#06282B")
            orb = LookColour("#F4F2ED")
            far = LookColour("#0E3438")
            near = LookColour("#143A3D")
            door = LookColour("#123D42")
        }
    }
}
