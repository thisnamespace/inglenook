import Foundation

/// Where an iPad's tabs go. Along the top they share the row with each page's own buttons, and when five don't fit
/// iOS hides the last, Settings, behind a small arrow: on an iPad mini held upright it did so at the usual text size
/// (2 Jan 2027). There the tabs go along the foot, as on an iPhone, where all five always show.
public enum TabBarFit {
    public enum Text: CaseIterable, Sendable {
        /// Up to the size iOS starts at.
        case usual
        /// Larger than that, short of the accessibility sizes.
        case large
        case accessibility
    }

    /// Whether the tabs go along the foot of a window this wide. A width not yet known is left to iOS.
    public static func goesAtTheFoot(width: Double, text: Text) -> Bool {
        guard width > 0 else { return false }
        return switch text {
        case .usual: width < 900
        case .large: width < 1100
        case .accessibility: true
        }
    }
}
