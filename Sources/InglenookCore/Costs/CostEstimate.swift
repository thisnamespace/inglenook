import Foundation

/// Roughly what something will use, before it goes or when the provider never said. A little on the high
/// side, since an estimate that is too low is the one that runs over.
public enum CostEstimate {
    /// What is taken to have been written when no answer arrived at all.
    public static let unheardAnswer = 1_000
    /// A picture as Inglenook sends one: small, and drawn again.
    static let picture = 1_600

    /// English is about four letters to a token. Three is the careful side of that.
    public static func tokens(in words: String) -> Int { (words.utf8.count + 2) / 3 }

    /// The words of a request, and each picture in it.
    static func tokens(inRequest body: Data?) -> Int {
        guard let body else { return 0 }
        guard let json = try? JSONSerialization.jsonObject(with: body) else { return (body.count + 2) / 3 }
        func count(_ value: Any, under key: String) -> Int {
            if let fields = value as? [String: Any] { return fields.reduce(0) { $0 + count($1.value, under: $1.key) } }
            if let list = value as? [Any] { return list.reduce(0) { $0 + count($1, under: key) } }
            guard let words = value as? String else { return 0 }
            return key == "data" && words.utf8.count > 2_000 ? picture : tokens(in: words)
        }
        return count(json, under: "")
    }

    /// The least and the most something may use.
    public struct Guess: Sendable, Equatable {
        public var least: AnswerUsage
        public var most: AnswerUsage

        init(read: ClosedRange<Int>, written: ClosedRange<Int>, searches: ClosedRange<Int> = 0...0, times: Int = 1) {
            let times = max(times, 1)
            least = AnswerUsage(input: read.lowerBound * times, output: written.lowerBound * times, searches: searches.lowerBound * times, isEstimate: true)
            most = AnswerUsage(input: read.upperBound * times, output: written.upperBound * times, searches: searches.upperBound * times, isEstimate: true)
        }

        /// In millionths of a dollar.
        public func cost(_ price: ModelPrice) -> ClosedRange<Int> {
            let low = price.cost(of: least)
            return low...max(price.cost(of: most), low)
        }
    }

    /// A question, with what goes with it: the instructions, a week of the family's and the conversation so far.
    /// - Parameter characters: of the question and the conversation.
    public static func question(characters: Int) -> Guess {
        Guess(read: (characters / 4 + 1_500)...(characters / 3 + 12_000), written: 150...2_500)
    }

    /// One web search and its answer. What it finds is read by the brain, so that is most of it.
    public static func search(upTo searches: Int) -> Guess {
        Guess(read: 4_000...40_000, written: 200...1_500, searches: 1...max(searches, 1))
    }

    /// Fix or Find pictures on a collection: a search for the range, and one for every ten things.
    public static func collection(things: Int, upTo searches: Int) -> Guess {
        let times = 1 + (max(things, 0) + CollectionSearch.pageBatch - 1) / CollectionSearch.pageBatch
        return Guess(read: 8_000...50_000, written: 500...6_000, searches: 1...max(searches, 1), times: times)
    }

    /// Finding the websites of some places, which runs a search for each, a few to an answer (`PlaceLogos`).
    public static func websites(places: Int) -> Guess {
        let times = (max(places, 1) + PlaceLogos.together - 1) / PlaceLogos.together, each = min(max(places, 1), PlaceLogos.together)
        return Guess(read: 4_000...40_000, written: 60...1_000, searches: 1...each, times: times)
    }

    /// Checking the prices of a list, which runs a search for each shop.
    public static func prices(searches: Int) -> Guess {
        let most = min(max(searches, 1), PriceCheck.maxSearches)
        return Guess(read: (3_000 * most)...(9_000 * most), written: 300...4_000, searches: max(most / 2, 1)...most)
    }

    /// A photo, looked at once.
    public static let photo = Guess(read: 1_000...2_600, written: 60...900)

    /// The ways a story could go or the story itself, with its second look, and its doubtful pages once more and looked at again.
    /// - Parameter words: how long the story may be. None for the ways it could go.
    public static func story(characters: Int, words: Int = 0) -> Guess {
        Guess(read: (characters / 2 + 2_000 + words)...(characters * 3 + 14_000 + words * 6), written: (600 + words)...(9_000 + words * 3))
    }

    /// One painted picture, with the pictures it is made from.
    public static let painting = paintings(1)

    /// Several, as for the pages of a book.
    public static func paintings(_ count: Int) -> Guess { Guess(read: 900...5_500, written: 1_120...2_600, times: count) }

    /// Something short: a few names sorted, a sticker drawn.
    public static func short(characters: Int) -> Guess {
        Guess(read: (characters / 4 + 300)...(characters / 3 + 2_000), written: 100...4_000)
    }
}
