import Foundation

// Looks (Michael, 26 Dec 2026, design pass group 7). The standard look stays the default and is
// Apple's own: with it Inglenook sets no colour, and the system draws every page. The others lay a
// page, a card and an accent colour over it, and set the few display titles their own way. Each
// suggests two voices, a woman's and a man's. A look is data, not code, so the contrast of every
// pair is checked in a test (`LookTests`), and the words are the same in every look.
//
// The choice is this device's own, kept in the vault with the app's other settings (`AppSettings`).
// It is a name and nothing about the family (rules 6 and 10). The widget keeps the standard look.

/// A colour as red, green and blue from 0 to 255, so it can be checked without a drawing framework.
public struct LookColour: Codable, Sendable, Hashable {
    public var red: Int
    public var green: Int
    public var blue: Int

    /// From "#RRGGBB". Anything else is black, so a typo shows up in the contrast test.
    public init(_ hex: String) {
        let digits = hex.hasPrefix("#") ? String(hex.dropFirst()) : hex
        let value = digits.count == 6 ? Int(digits, radix: 16) ?? 0 : 0
        red = (value >> 16) & 0xFF
        green = (value >> 8) & 0xFF
        blue = value & 0xFF
    }

    public var hex: String { String(format: "#%02X%02X%02X", red, green, blue) }

    /// The relative luminance WCAG 2.1 uses, from 0 for black to 1 for white.
    public var luminance: Double {
        func channel(_ value: Int) -> Double {
            let c = Double(value) / 255
            return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(red) + 0.7152 * channel(green) + 0.0722 * channel(blue)
    }

    /// The contrast ratio against another colour, from 1 to 21.
    public func contrast(with other: LookColour) -> Double {
        let a = luminance, b = other.luminance
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    /// The hue in degrees, 0 to 360, or nil for a grey.
    public var hue: Double? {
        let r = Double(red) / 255, g = Double(green) / 255, b = Double(blue) / 255
        let high = max(r, g, b), low = min(r, g, b), range = high - low
        guard range > 0.0001 else { return nil }
        var degrees: Double
        if high == r {
            degrees = 60 * ((g - b) / range).truncatingRemainder(dividingBy: 6)
        } else if high == g {
            degrees = 60 * ((b - r) / range + 2)
        } else {
            degrees = 60 * ((r - g) / range + 4)
        }
        if degrees < 0 { degrees += 360 }
        return degrees
    }
}

/// One colour in the light and the dark appearance.
public struct LookPair: Codable, Sendable, Hashable {
    public var light: LookColour
    public var dark: LookColour

    public init(_ light: String, _ dark: String) {
        self.light = LookColour(light)
        self.dark = LookColour(dark)
    }

    public func colour(dark isDark: Bool) -> LookColour { isDark ? dark : light }
}

/// The colours a look sets. Standard's are the system's own, given here only so the test can check
/// them: the app never sets them.
public struct LookColours: Sendable, Hashable {
    /// Behind the rows and cards.
    public var page: LookPair
    /// Rows and the cards Inglenook draws.
    public var card: LookPair
    /// The tint: fills and symbols for your decision.
    public var accent: LookPair
    /// Tinted text, such as a link or the label of a plain button.
    public var accentInk: LookPair
    /// Text and symbols on an accent fill.
    public var onAccent: LookPair
    /// A quiet accent ground, such as the On this device badge.
    public var accentWash: LookPair
}

/// The colours every look shares: text, the outline of a control, and the four that carry meaning,
/// which keep their hue whatever the look (docs/design/tokens.json).
public enum LookInk {
    public static let ink = LookPair("#000000", "#FFFFFF")
    public static let inkMuted = LookPair("#55555A", "#BABABF")
    /// With Increase Contrast on, muted text is the label colour (the InkMuted colour set).
    public static let inkMutedHigh = LookPair("#000000", "#FFFFFF")
    public static let borderControl = LookPair("#77777C", "#8E8E93")

    /// Waiting for you.
    public static let ember = LookPair("#C9481C", "#FF8656")
    public static let emberInk = LookPair("#9A3410", "#FFA27C")
    /// Leaves this device.
    public static let brass = LookPair("#A37808", "#E0B43C")
    public static let brassInk = LookPair("#6E5208", "#EBC65C")
    /// Delete or denied. Used as text and as a fill.
    public static let danger = LookPair("#A3161F", "#FF8E8A")
    /// The clash marker is ember, beside its word.
    public static let clash = ember

    /// A family member's six, for a disc with their letter on it. The dark one is mid-toned: it stands out on a card of
    /// any look and still holds a white letter, so it is also the bar beside an event, in light and in dark.
    public static let people = [
        LookPair("#CFE6E4", "#377E81"), LookPair("#F6D9CB", "#AC5F3F"), LookPair("#EFE0B0", "#897123"),
        LookPair("#E3D6EC", "#8367A5"), LookPair("#D7E4C4", "#5D7D3B"), LookPair("#D5DCE6", "#5F7594")
    ]

    /// How much of its own colour the square behind a row's symbol has in dark, where the symbol takes the colour. A full
    /// one for each row was a column of bright squares.
    public static let squareInDark = 0.2

    /// The four meanings' fills, by name, for the hue test.
    public static let meanings: [(name: String, colour: LookPair)] = [
        ("waiting for you", ember), ("leaves this device", brass), ("delete or denied", danger), ("clash", clash)
    ]
}

/// The voices a look suggests: a woman's and a man's, each a list of names in order of preference.
/// A name this build hasn't got is passed over quietly, and with none found that voice isn't offered.
public struct LookVoices: Sendable, Hashable {
    public var woman: [String]
    public var man: [String]
    /// True when the woman's is the voice chosen now, if one is, and her names only otherwise.
    public var womanKeepsChosen: Bool

    public init(woman: [String], man: [String], womanKeepsChosen: Bool = false) {
        self.woman = woman
        self.man = man
        self.womanKeepsChosen = womanKeepsChosen
    }

    /// The first of the names among the voices given, or nil if none is there.
    public static func first(of names: [String], among voices: [MadeVoice] = MadeVoice.starters) -> MadeVoice? {
        for name in names {
            if let voice = voices.first(where: { $0.name == name }) { return voice }
        }
        return nil
    }
}

/// A look: how Inglenook sits on the system, chosen in Look and voice.
/// Light, dark or as the device is set (Michael, 26 Dec 2026). Any look works with any of them.
public enum LookAppearance: String, Codable, Sendable, CaseIterable, Identifiable {
    case automatic, light, dark

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .automatic: "Automatic"
        case .light: "Light"
        case .dark: "Dark"
        }
    }
}

public enum Look: String, Codable, Sendable, CaseIterable, Identifiable {
    case standard, warm, future

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .standard: "Standard"
        case .warm: "Warm"
        case .future: "Future"
        }
    }

    /// One line under its name in Look and voice.
    public var summary: String {
        switch self {
        case .standard: "As Apple's own apps look. The system draws every page."
        case .warm: "Cream pages, like a room with the fire lit."
        case .future: "Cool blue pages and a bright blue tint."
        }
    }

    /// False for Standard, which sets no colour of its own.
    public var setsColours: Bool { self != .standard }

    /// The two voices it suggests, a woman's and a man's, for the person to pick from (design pass,
    /// round 2). Each is found by name among `MadeVoice.starters`, the first name this build has.
    public var suggestedVoices: LookVoices {
        switch self {
        case .standard:
            LookVoices(woman: ["Emma"], man: ["George"], womanKeepsChosen: true)
        case .warm:
            // The family voices are in a build that has them, and are never starters anyone sees,
            // so here they are found only once they are.
            LookVoices(woman: ["Family voice 1", "Crisp and cheerful"], man: ["Family voice 2", "Calm and deep"])
        case .future:
            LookVoices(woman: ["Clear and bright"], man: ["Steady and low"])
        }
    }

    public var colours: LookColours {
        switch self {
        case .standard:
            // The system's grouped background and row, and the tile (tokens.json).
            LookColours(page: LookPair("#F2F2F7", "#000000"), card: LookPair("#FFFFFF", "#1C1C1E"),
                        accent: Self.tile.accent, accentInk: Self.tile.accentInk,
                        onAccent: Self.tile.onAccent, accentWash: Self.tile.accentWash)
        case .warm:
            LookColours(page: LookPair("#F7F1E7", "#16120E"), card: LookPair("#FFFEFC", "#26201B"),
                        accent: Self.tile.accent, accentInk: Self.tile.accentInk,
                        onAccent: Self.tile.onAccent, accentWash: Self.tile.accentWash)
        case .future:
            LookColours(page: LookPair("#E8EEFB", "#070B18"), card: LookPair("#FFFFFF", "#141C32"),
                        accent: LookPair("#1F4FC0", "#7FA7FF"), accentInk: LookPair("#1A43A6", "#A3C0FF"),
                        onAccent: LookPair("#FFFFFF", "#06132E"), accentWash: LookPair("#D9E3FA", "#1A2A55"))
        }
    }

    /// True when the look's accent is not the tile, so the app sets its own tint.
    public var setsAccent: Bool { self == .future }

    private static let tile = (accent: LookPair("#0E5A61", "#62C4C4"), accentInk: LookPair("#0B4D53", "#7FD3D2"),
                               onAccent: LookPair("#FFFFFF", "#06282B"), accentWash: LookPair("#D8EAE8", "#143A3D"))
}
