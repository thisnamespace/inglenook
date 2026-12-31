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

    /// - Parameter look: one with a tint of its own has the sky, the hills and the roof in it. The sun, the walls and the
    ///   door are the same in every look.
    public init(_ scene: HomeScene, darkMode: Bool, look: Look = .standard) {
        isDark = darkMode || scene.isDark
        wall = LookColour("#F4F2ED")
        let blue = look.setsAccent
        roof = LookColour(isDark ? (blue ? "#06132E" : "#06282B") : (blue ? "#1F4FC0" : "#0E5A61"))
        let ground = blue ? Self.blue(scene, darkMode) : Self.tile(scene, darkMode)
        sky = LookColour(ground.sky)
        far = LookColour(ground.far)
        near = LookColour(ground.near)
        switch scene {
        case .morning:
            orb = LookColour(darkMode ? "#FFA27C" : "#FFB38F")
            door = LookColour("#C9481C")
        case .day:
            orb = LookColour(darkMode ? "#EBC65C" : "#E0B43C")
            door = LookColour("#C9481C")
        case .evening:
            orb = LookColour("#F4F2ED")
            // Someone is in.
            door = LookColour("#FF8656")
        case .night:
            orb = LookColour("#F4F2ED")
            door = LookColour(blue ? "#142450" : "#123D42")
        }
    }

    private typealias Ground = (sky: String, far: String, near: String)

    /// Standard's and Warm's, whose tint is the tile.
    private static func tile(_ scene: HomeScene, _ darkMode: Bool) -> Ground {
        switch scene {
        case .morning: darkMode ? ("#35747A", "#1C666D", "#0E5A61") : ("#CFE6E4", "#9CCBC7", "#6FAFAB")
        case .day: darkMode ? ("#2A7A80", "#1C666D", "#0E5A61") : ("#D8EAE8", "#9CCBC7", "#6FAFAB")
        case .evening: ("#0B2A2E", "#123D42", "#0E5A61")
        case .night: ("#06282B", "#0E3438", "#143A3D")
        }
    }

    /// Future's, whose tint is a bright blue.
    private static func blue(_ scene: HomeScene, _ darkMode: Bool) -> Ground {
        switch scene {
        case .morning: darkMode ? ("#3A62AE", "#2A52A8", "#1A43A6") : ("#CFDCF7", "#A9C0F2", "#7F9FE6")
        case .day: darkMode ? ("#3E6AC2", "#2A52A8", "#1A43A6") : ("#D9E3FA", "#A9C0F2", "#7F9FE6")
        case .evening: ("#0B1838", "#142450", "#1A3A8A")
        case .night: ("#06132E", "#0E1D42", "#1A2A55")
        }
    }
}
