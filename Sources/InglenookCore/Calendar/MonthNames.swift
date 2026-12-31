import Foundation

/// The months by name, for a word that stands alone, such as in a picker or a heading: "December". A calendar made from its
/// kind has no language, and calls it "M12", so the person's own is always given to it.
public enum MonthNames {
    /// All twelve, January first, whichever calendar the device counts its days in.
    public static func all(_ locale: Locale = .current) -> [String] {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale
        let names = calendar.standaloneMonthSymbols
        // A device with no language to give still has the app's own.
        return names.count == 12 && !names.contains("M12") ? names : CostDay.months
    }

    /// One month, from 1 to 12.
    public static func name(_ month: Int, _ locale: Locale = .current) -> String? {
        (1...12).contains(month) ? all(locale)[month - 1] : nil
    }
}
