import Observation
import SwiftUI

/// The brand's colours (docs/design/brand.md), from the colour sets in each target's asset
/// catalogue. Here because Shared/Briefing is the one folder the widget shares with the apps.
///
/// Four colours carry meaning, and each always sits beside its word or symbol:
/// the tint for your decision, ember for waiting for you, brass for leaves this device, and
/// danger for delete or denied. Surfaces and text use the system's own colours.
enum Brand {
    /// Your decision, as tinted text on plaster or `tileWash`. The tint itself is `Color.accentColor`.
    /// A look with its own accent (Future) sets these; the others keep the tile.
    static var tileInk: Color { BrandLook.shared.accentInk ?? Color("TileInk") }
    static var tileWash: Color { BrandLook.shared.accentWash ?? Color("TileWash") }
    /// Text and icons on a tile fill, such as the label of a prominent button.
    static var onTile: Color { BrandLook.shared.onAccent ?? Color("OnTile") }
    /// Waiting for you: the dot on a proposal, a clash marker.
    static let ember = Color("Ember")
    /// Clash and overdue wording.
    static let emberInk = Color("EmberInk")
    static let emberWash = Color("EmberWash")
    /// Leaves this device.
    static let brass = Color("Brass")
    static let brassInk = Color("BrassInk")
    static let brassWash = Color("BrassWash")
    /// Denied, and the label of a destructive button in a list, where the system's red is too light.
    /// Destructive buttons still take `role: .destructive`.
    static let danger = Color("Danger")
    static let dangerWash = Color("DangerWash")
    /// Secondary text on the system's surfaces: footers, a row's second line, a value beside its
    /// label. A little stronger than the system's secondary label, which misses 4.5:1 on a grouped
    /// background and fails the accessibility audit. With Increase Contrast on it is the label colour.
    static let inkMuted = Color("InkMuted")
    /// A family member's colour, `person-1` to `person-6`, for an avatar disc. Text on it is the
    /// system's label colour. Slot 6 is also Everyone's.
    static func person(_ slot: Int) -> Color {
        Color("Person\(min(max(slot, 1), 6))")
    }
    /// The page behind the cards and rows: the platform's grouped background, as `brand.md` says
    /// backgrounds are, unless a look other than Standard is chosen. Every page colour Inglenook
    /// sets itself is this one, so a change to the page is a change here and nowhere else.
    static var page: Color {
        BrandLook.shared.page ?? systemPage
    }

    /// The platform's own page, whatever the look.
    static var systemPage: Color {
        #if os(iOS)
        Color(uiColor: .systemGroupedBackground)
        #else
        Color(nsColor: .windowBackgroundColor)
        #endif
    }
}

/// The colours of the look chosen in Settings, Look, or nil for each the system draws. The app sets
/// them as the vault opens; the widget and the share extension never do, so they keep the standard
/// look. Kept free of InglenookCore, since the share extension compiles this file without it.
/// Observable, so a view that read a colour is drawn again when the look changes.
@Observable
final class BrandLook: @unchecked Sendable {
    static let shared = BrandLook()

    /// Behind the rows and cards. Nil with Standard.
    var page: Color?
    /// The cards Inglenook draws. Nil with Standard.
    var card: Color?
    /// The tint and its partners, set only by a look with its own accent.
    var accent: Color?
    var accentInk: Color?
    var onAccent: Color?
    var accentWash: Color?
    /// True when display titles are set in San Francisco's expanded width, not New York.
    var expandedTitles = false

    /// The font for a display title: New York, or the look's own.
    func display(_ style: Font.TextStyle, weight: Font.Weight) -> Font {
        expandedTitles ? .system(style, weight: weight).width(.expanded) : .system(style, design: .serif, weight: weight)
    }
}
