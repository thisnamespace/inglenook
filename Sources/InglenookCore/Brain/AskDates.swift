import Foundation

/// The days a question in Ask names, past or future: "last Tuesday", "on the 14th", "next month",
/// "14 January", "2027-01-14". Plain code on the device. The app reads those days live from the
/// calendar, as Today does when it pages to another week, and holds them only for the question:
/// nothing is copied or kept (rule 6).
public enum AskDates {
    /// The most days one range may cover, so "next month" is read but a question can't ask for a year.
    public static let maxDays = 31
    /// The most ranges one question reads.
    public static let maxRanges = 3

    /// Each range runs from the start of its first day to the start of the day after its last.
    /// In the order the question names them, with repeats left out.
    public static func ranges(in question: String, now: Date, calendar: Calendar) -> [DateInterval] {
        let reader = Reader(text: question, now: now, calendar: calendar)
        var found: [DateInterval] = []
        for range in reader.read() where !found.contains(range) {
            found.append(clamped(range, calendar: calendar))
            if found.count == maxRanges { break }
        }
        return found
    }

    static func clamped(_ range: DateInterval, calendar: Calendar) -> DateInterval {
        guard let last = calendar.date(byAdding: .day, value: maxDays, to: range.start), range.end > last else { return range }
        return DateInterval(start: range.start, end: last)
    }

    /// Ranges put together where they meet or overlap, in date order: what a brain is told it can see.
    public static func merged(_ ranges: [DateInterval]) -> [DateInterval] {
        var result: [DateInterval] = []
        for range in ranges.sorted(by: { $0.start < $1.start }) {
            if let last = result.last, range.start <= last.end {
                result[result.count - 1] = DateInterval(start: last.start, end: max(last.end, range.end))
            } else {
                result.append(range)
            }
        }
        return result
    }

    /// "Sat 26 Dec to Fri 1 Jan 2027", or "Mon 14 Dec" for one day. The year shows when it isn't
    /// this one.
    public static func words(_ range: DateInterval, now: Date, calendar: Calendar) -> String {
        let last = range.end.addingTimeInterval(-1)
        let first = day(range.start, now: now, calendar: calendar)
        guard !calendar.isDate(last, inSameDayAs: range.start) else { return first }
        return first + " to " + day(last, now: now, calendar: calendar)
    }

    static func day(_ date: Date, now: Date, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_GB")
        formatter.dateFormat = calendar.component(.year, from: date) == calendar.component(.year, from: now)
            ? "EEE d MMM" : "EEE d MMM yyyy"
        return formatter.string(from: date)
    }

    /// Reads the words of one question.
    private struct Reader {
        let words: [String]
        let text: String
        let now: Date
        let calendar: Calendar
        let today: Date

        init(text: String, now: Date, calendar: Calendar) {
            self.text = text.lowercased()
            self.words = self.text.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(String.init)
            self.now = now
            self.calendar = calendar
            self.today = calendar.startOfDay(for: now)
        }

        static let weekdays = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]
        static let months = ["january", "february", "march", "april", "may", "june", "july", "august",
                             "september", "october", "november", "december"]
        static let shortMonths = ["jan": 1, "feb": 2, "mar": 3, "apr": 4, "jun": 6, "jul": 7, "aug": 8,
                                  "sep": 9, "sept": 9, "oct": 10, "nov": 11, "dec": 12]

        func read() -> [DateInterval] {
            var found = written()
            var index = 0
            while index < words.count {
                let word = words[index]
                let before = index > 0 ? words[index - 1] : ""
                let after = index + 1 < words.count ? words[index + 1] : ""
                switch word {
                case "today", "tonight":
                    found.append(days(today, 1))
                case "tomorrow":
                    // "the day after tomorrow"
                    let offset = before == "after" && index >= 2 && words[index - 2] == "day" ? 2 : 1
                    found.append(days(shift(today, offset), 1))
                case "yesterday":
                    let offset = before == "before" && index >= 2 && words[index - 2] == "day" ? -2 : -1
                    found.append(days(shift(today, offset), 1))
                case "weekend":
                    found.append(weekend(before))
                case "week" where ["this", "next", "last", "past", "previous"].contains(before):
                    if let range = period(.weekOfYear, before) { found.append(range) }
                case "month" where ["this", "next", "last", "past", "previous"].contains(before):
                    if let range = period(.month, before) { found.append(range) }
                default:
                    if let weekday = Self.weekdays.firstIndex(of: Self.singular(word)) {
                        found.append(days(weekdayDate(weekday + 1, before), 1))
                    } else if let month = month(word, before: before, after: after) {
                        if let range = monthDay(month, at: index) {
                            found.append(range)
                        } else if let range = wholeMonth(month, before) {
                            found.append(range)
                        }
                    } else if let day = Self.ordinal(word), !isNextToMonth(index) {
                        if let date = nearest(day: day) { found.append(days(date, 1)) }
                    }
                }
                index += 1
            }
            return found
        }

        /// "2027-01-14", and "14/1" or "14/01/2027" written day first, as in Britain.
        func written() -> [DateInterval] {
            var found: [DateInterval] = []
            for match in matches(#"\b(\d{4})-(\d{1,2})-(\d{1,2})\b"#) {
                if let date = date(year: match[0], month: match[1], day: match[2]) { found.append(days(date, 1)) }
            }
            for match in matches(#"\b(\d{1,2})/(\d{1,2})(?:/(\d{2,4}))?\b"#) {
                guard let day = match[0], let month = match[1] else { continue }
                if let year = match[2] {
                    if let date = date(year: year < 100 ? 2000 + year : year, month: month, day: day) { found.append(days(date, 1)) }
                } else if let date = nearest(month: month, day: day) {
                    found.append(days(date, 1))
                }
            }
            return found
        }

        func matches(_ pattern: String) -> [[Int?]] {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
            let range = NSRange(text.startIndex..., in: text)
            return regex.matches(in: text, range: range).map { match in
                (1..<match.numberOfRanges).map { group in
                    Range(match.range(at: group), in: text).flatMap { Int(text[$0]) }
                }
            }
        }

        // MARK: Pieces

        func days(_ start: Date, _ count: Int) -> DateInterval {
            DateInterval(start: start, end: shift(start, count))
        }

        func shift(_ date: Date, _ days: Int) -> Date {
            calendar.date(byAdding: .day, value: days, to: date) ?? date
        }

        func date(year: Int?, month: Int?, day: Int?) -> Date? {
            guard let year, let month, let day, (1...12).contains(month), (1...31).contains(day) else { return nil }
            let parts = DateComponents(year: year, month: month, day: day)
            guard let date = calendar.date(from: parts),
                  calendar.component(.day, from: date) == day else { return nil }
            return calendar.startOfDay(for: date)
        }

        static func singular(_ word: String) -> String {
            word.hasSuffix("days") ? String(word.dropLast()) : word
        }

        /// "14th", "1st", "22nd", "3rd": the day of the month.
        static func ordinal(_ word: String) -> Int? {
            for suffix in ["st", "nd", "rd", "th"] where word.hasSuffix(suffix) {
                if let day = Int(word.dropLast(2)), (1...31).contains(day) { return day }
            }
            return nil
        }

        /// The month a word names. "May" and "march" are also ordinary words, so they count only beside
        /// a day or after "in", "this", "next", "last" or "of".
        func month(_ word: String, before: String, after: String) -> Int? {
            if let index = Self.months.firstIndex(of: word) {
                guard word == "may" || word == "march" else { return index + 1 }
                let beside = Self.ordinal(before) != nil || Int(before) != nil || Self.ordinal(after) != nil || Int(after) != nil
                return beside || ["in", "this", "next", "last", "of", "during"].contains(before) ? index + 1 : nil
            }
            guard let month = Self.shortMonths[word] else { return nil }
            let beside = Self.ordinal(before) != nil || Int(before) != nil || Self.ordinal(after) != nil || Int(after) != nil
            return beside ? month : nil
        }

        func isNextToMonth(_ index: Int) -> Bool {
            for other in [index - 2, index - 1, index + 1, index + 2] where other >= 0 && other < words.count {
                let before = other > 0 ? words[other - 1] : ""
                let after = other + 1 < words.count ? words[other + 1] : ""
                if month(words[other], before: before, after: after) != nil { return true }
            }
            return false
        }

        /// "14 January", "14th of January", "January 14th", with a year if one follows.
        func monthDay(_ month: Int, at index: Int) -> DateInterval? {
            func day(_ i: Int) -> Int? {
                guard i >= 0, i < words.count else { return nil }
                if let ordinal = Self.ordinal(words[i]) { return ordinal }
                if let number = Int(words[i]), (1...31).contains(number) { return number }
                return nil
            }
            let found = day(index - 1) ?? (index >= 2 && words[index - 1] == "of" ? day(index - 2) : nil) ?? day(index + 1)
            guard let found else { return nil }
            let yearIndex = day(index + 1) != nil ? index + 2 : index + 1
            if yearIndex < words.count, let year = Int(words[yearIndex]), (2000...2100).contains(year),
               let date = date(year: year, month: month, day: found) {
                return days(date, 1)
            }
            return nearest(month: month, day: found).map { days($0, 1) }
        }

        // MARK: Choosing which one

        /// A weekday on its own is the next one, today included; after "last" the one before today,
        /// and after "next" the first after today.
        func weekdayDate(_ weekday: Int, _ before: String) -> Date {
            let todayWeekday = calendar.component(.weekday, from: today)
            switch before {
            case "last", "past", "previous":
                let back = (todayWeekday - weekday + 7) % 7
                return shift(today, -(back == 0 ? 7 : back))
            case "next":
                let ahead = (weekday - todayWeekday + 7) % 7
                return shift(today, ahead == 0 ? 7 : ahead)
            default:
                return shift(today, (weekday - todayWeekday + 7) % 7)
            }
        }

        /// Saturday and Sunday: this coming weekend (or this one, at the weekend), the one after it
        /// for "next", or the one before it for "last".
        func weekend(_ before: String) -> DateInterval {
            let todayWeekday = calendar.component(.weekday, from: today)
            // The Saturday of this weekend: today or tomorrow's at the weekend, else the coming one.
            let saturday = todayWeekday == 1 ? shift(today, -1) : shift(today, (7 - todayWeekday) % 7)
            switch before {
            case "next": return days(shift(saturday, 7), 2)
            case "last", "past", "previous": return days(shift(saturday, -7), 2)
            default: return days(saturday, 2)
            }
        }

        func period(_ unit: Calendar.Component, _ before: String) -> DateInterval? {
            let offset = before == "next" ? 1 : (before == "this" ? 0 : -1)
            guard let moved = calendar.date(byAdding: unit, value: offset, to: today) else { return nil }
            return unit == .weekOfYear ? calendar.mondayWeek(of: moved) : calendar.dateInterval(of: unit, for: moved)
        }

        /// A month named on its own: the one before or after for "last" and "next", otherwise the
        /// nearest, so "November" asked in December is the one just gone.
        func wholeMonth(_ month: Int, _ before: String) -> DateInterval? {
            let year = calendar.component(.year, from: today)
            let candidates = [year - 1, year, year + 1].compactMap { date(year: $0, month: month, day: 1) }
                .compactMap { calendar.dateInterval(of: .month, for: $0) }
            switch before {
            case "last", "past", "previous":
                return candidates.last { $0.end <= today }
            case "next":
                return candidates.first { $0.start > today }
            default:
                if let current = candidates.first(where: { $0.contains(today) }) { return current }
                return candidates.min { distance($0.start) < distance($1.start) }
            }
        }

        /// The 14th of the month nearest today: last month's, this month's or next month's.
        func nearest(day: Int) -> Date? {
            let options = [-1, 0, 1].compactMap { offset -> Date? in
                guard let moved = calendar.date(byAdding: .month, value: offset, to: today) else { return nil }
                return date(year: calendar.component(.year, from: moved), month: calendar.component(.month, from: moved), day: day)
            }
            return options.min { distance($0) < distance($1) }
        }

        /// 14 January nearest today: last year's, this year's or next year's.
        func nearest(month: Int, day: Int) -> Date? {
            let year = calendar.component(.year, from: today)
            return [year - 1, year, year + 1].compactMap { date(year: $0, month: month, day: day) }
                .min { distance($0) < distance($1) }
        }

        func distance(_ date: Date) -> TimeInterval { abs(date.timeIntervalSince(today)) }
    }
}
