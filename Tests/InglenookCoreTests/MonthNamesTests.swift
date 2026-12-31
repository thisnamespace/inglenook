import Foundation
import Testing
@testable import InglenookCore

/// A month is said by name, in the person's own language, and never as "M12".
@Suite("Month names")
struct MonthNamesTests {
    private static let british = Locale(identifier: "en_GB")

    @Test func monthsAreSaidByName() {
        #expect(MonthNames.name(12, Self.british) == "December")
        #expect(MonthNames.all(Self.british) == CostDay.months)
        #expect(MonthNames.name(0, Self.british) == nil && MonthNames.name(13, Self.british) == nil)
    }

    @Test(arguments: ["en_GB", "en_US", "fr_FR", "pl_PL", "en_US_POSIX", ""])
    func noLanguageGivesANumber(identifier: String) {
        let names = MonthNames.all(Locale(identifier: identifier))
        #expect(names.count == 12)
        #expect(!names.contains("M12"), "\(names)")
    }

    /// Whatever the device is set to when the tests run.
    @Test func theDevicesOwnLanguageGivesNames() {
        let names = MonthNames.all()
        #expect(names.count == 12 && !names.contains("M12"), "\(names)")
    }
}
