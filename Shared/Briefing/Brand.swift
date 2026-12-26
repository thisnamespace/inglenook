import SwiftUI

/// The brand's colours (docs/design/brand.md), from the colour sets in each target's asset
/// catalogue. Here because Shared/Briefing is the one folder the widget shares with the apps.
///
/// Four colours carry meaning, and each always sits beside its word or symbol:
/// the tint for your decision, ember for waiting for you, brass for leaves this device, and
/// danger for delete or denied. Surfaces and text use the system's own colours.
enum Brand {
    /// Your decision, as tinted text on plaster or `tileWash`. The tint itself is `Color.accentColor`.
    static let tileInk = Color("TileInk")
    static let tileWash = Color("TileWash")
    /// Text and icons on a tile fill, such as the label of a prominent button.
    static let onTile = Color("OnTile")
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
    /// backgrounds are. Every page colour Inglenook sets itself is this one, so a change to the
    /// page is a change here and nowhere else.
    static var page: Color {
        #if os(iOS)
        Color(uiColor: .systemGroupedBackground)
        #else
        Color(nsColor: .windowBackgroundColor)
        #endif
    }
}
