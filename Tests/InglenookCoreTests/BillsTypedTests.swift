import Foundation
@testable import InglenookCore
import Testing

/// Bills typed or said in a sentence, read by plain code. All invented.
@Suite("Bills typed in a sentence") struct BillsTypedTests {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        calendar.locale = Locale(identifier: "en_GB")
        return calendar
    }()

    static func day(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    /// A Sunday.
    let now = day(2026, 12, 27, 14)

    func bills(_ text: String) -> [String] {
        BillsTyped.read(text, now: now, calendar: Self.calendar).map { bill in
            let due = bill.due.map { ProposedDay.text($0, Self.calendar) } ?? "no date"
            return "\(bill.title) | \(bill.kind.rawValue) | \(due) | \(bill.extras.price?.text ?? "no price")"
        }
    }

    enum ProposedDay {
        static func text(_ date: Date, _ calendar: Calendar) -> String {
            let parts = calendar.dateComponents([.year, .month, .day], from: date)
            return "\(parts.year!)-\(parts.month!)-\(parts.day!)"
        }
    }

    @Test func aSentenceBecomesAListOfBills() {
        #expect(bills("Netflix £10.99 a month on the 14th, car insurance runs out 3 March and council tax £180 a month, from 1 April") == [
            "Netflix | subscription | 2027-1-14 | £10.99 a month",
            "Car insurance | insurance | 2027-3-3 | no price",
            "Council tax | bill | 2027-4-1 | £180 a month"
        ])
        #expect(bills("home and contents insurance £1,240 a year due 9 May 2027") == [
            "Home and contents insurance | insurance | 2027-5-9 | £1240 a year"
        ])
    }

    @Test func eachLineIsItsOwn() {
        #expect(bills("MOT 10 June\nSam's passport expires 2 February 2029\nrent 950 pounds on the 1st\nSpotify trial ends 5 January; TV licence") == [
            "MOT | mot | 2027-6-10 | no price",
            "Sam's passport | passport | 2029-2-2 | no price",
            "Rent | bill | 2027-1-1 | £950 a month",
            "Spotify trial | trial | 2027-1-5 | no price",
            "TV licence | bill | no date | no price"
        ])
    }

    @Test func aMonthAloneIsItsFirstDayAndWordsWithNothingDueAreLeft() {
        #expect(bills("car insurance in March") == ["Car insurance | insurance | 2027-3-1 | no price"])
        #expect(bills("hello there").isEmpty)
        #expect(bills("£5").isEmpty)
        #expect(BillsTyped.read(String(repeating: "Gym £9 a month\n", count: 200), now: now, calendar: Self.calendar).count == BillsTyped.maxBills)
    }
}
