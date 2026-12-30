import Foundation

// How big an AI a question needs (Michael, 30 Dec 2026: "switching models based on the complexity of the question"). Plain
// code decides what it can from the words and what it knows, in the order below, and says when it isn't sure. Apple's
// on-device AI may then be asked for one label, but only once it has been shown to be good enough (`SizeByDevice`), and
// a small model may hand a question up before it writes anything (`HandUp`). Nothing here sends anything, changes what is
// sent or picks another company: it only names a size, and `ModelSizing` says which of the same company's models that is.

/// Three sizes of one company's models.
public enum ModelSize: String, Codable, Sendable, CaseIterable, Comparable {
    case small, middle, large

    private var place: Int {
        switch self {
        case .small: 0
        case .middle: 1
        case .large: 2
        }
    }

    public static func < (left: ModelSize, right: ModelSize) -> Bool { left.place < right.place }

    /// The next size up, or nil at the largest.
    public var next: ModelSize? {
        switch self {
        case .small: .middle
        case .middle: .large
        case .large: nil
        }
    }

    /// The next size down, or nil at the smallest.
    public var smaller: ModelSize? {
        switch self {
        case .small: nil
        case .middle: .small
        case .large: .middle
        }
    }

    public var name: String {
        switch self {
        case .small: "Small"
        case .middle: "Middle"
        case .large: "Large"
        }
    }
}

/// The kind of job a question is. Kept only as a count (`ModelSizing`), never with a word of the question.
public enum JobKind: String, Codable, Sendable, CaseIterable, Hashable {
    case rewording, sorting, pickingOut, change, quickFact, comparing, planning, weighingUp, sums, ideas, chat, other

    public var name: String {
        switch self {
        case .rewording: "Rewording"
        case .sorting: "Sorting"
        case .pickingOut: "Finding something"
        case .change: "Making a change"
        case .quickFact: "Quick facts"
        case .comparing: "Comparing"
        case .planning: "Planning"
        case .weighingUp: "Weighing up"
        case .sums: "Sums"
        case .ideas: "Ideas"
        case .chat: "Chat"
        case .other: "Everything else"
        }
    }
}

/// What is known about a question before it goes.
public struct SizeAsk: Sendable, Equatable {
    public var words: String
    /// Which feature asked. One of Inglenook's own instructions is told by its feature, not by its words.
    public var feature: BrainFeature
    /// Letters in the earlier turns that go with it, and how many turns there are.
    public var earlierLetters: Int
    public var earlierTurns: Int
    public var hasPicture: Bool
    /// False for words Siri or a Shortcut handed over or that were pasted: "think hard" in those is not the person's to pay for.
    public var isOwnWords: Bool

    public init(_ words: String, feature: BrainFeature = .ask, earlierLetters: Int = 0, earlierTurns: Int = 0, hasPicture: Bool = false,
                isOwnWords: Bool = true) {
        self.words = words
        self.feature = feature
        self.earlierLetters = earlierLetters
        self.earlierTurns = earlierTurns
        self.hasPicture = hasPicture
        self.isOwnWords = isOwnWords
    }
}

/// What plain code makes of it.
public struct SizeGuess: Sendable, Equatable {
    public var job: JobKind
    public var size: ModelSize
    /// False when the words fit none of the kinds it knows. The size is then the middle one, unless something better says.
    public var isSure: Bool
    /// The least it may be, whatever Apple's on-device AI says: a picture or a long conversation is more than a small one should carry.
    public var least: ModelSize
    /// The person said how hard to think, so the size is theirs and not a guess.
    public var wasAsked: Bool

    public init(job: JobKind, size: ModelSize, isSure: Bool = true, least: ModelSize = .small, wasAsked: Bool = false) {
        self.job = job
        self.size = size
        self.isSure = isSure
        self.least = least
        self.wasAsked = wasAsked
    }
}

public enum SizeChooser {
    /// Plain code's own answer.
    public static func guess(_ ask: SizeAsk) -> SizeGuess {
        var guess = byFeature(ask.feature) ?? byWords(ask.words)
        // More than a small one should carry, whatever the words are.
        let isHeavy = ask.hasPicture || ask.earlierTurns >= longTurns || ask.earlierLetters + ask.words.count >= longLetters
            || sources(in: ask.words) >= 3
        if isHeavy {
            guess.least = .middle
            guess.size = max(guess.size, .middle)
        }
        // What they said about how hard to think comes last, so it wins.
        if ask.isOwnWords, let asked = askedFor(ask.words) {
            guess.size = asked
            guess.isSure = true
            guess.wasAsked = true
        }
        return guess
    }

    /// The size to ask, once everything that may have a say has had it.
    /// - Parameter label: what Apple's on-device AI said, looked at only where plain code isn't sure. Nil for no answer, a
    ///   refusal, a slow one or an odd one, and the middle size stands.
    /// - Parameter bigger: the kinds of job the person has said should start one size up.
    public static func size(_ guess: SizeGuess, label: ModelSize? = nil, bigger: Set<JobKind> = []) -> ModelSize {
        guard !guess.wasAsked else { return guess.size }
        var size = guess.isSure ? guess.size : max(label ?? .middle, guess.least)
        if bigger.contains(guess.job) { size = size.next ?? size }
        return size
    }

    /// Turns and letters after which a conversation is a long one.
    static let longTurns = 14, longLetters = 6_000
    /// Words a question may have and still count as a short one, and how many make a long one.
    static let shortWords = 9, longQuestion = 14

    /// One of Inglenook's own instructions, whose words say more about Inglenook than about the job.
    private static func byFeature(_ feature: BrainFeature) -> SizeGuess? {
        switch feature {
        case .ask, .skills, .capture: nil
        case .breakDown, .sitWithMe: SizeGuess(job: .planning, size: .small)
        case .checkInSuggestions, .mealIdeas: SizeGuess(job: .planning, size: .middle)
        case .priceChecks: SizeGuess(job: .comparing, size: .middle)
        case .mail: SizeGuess(job: .pickingOut, size: .small)
        }
    }

    /// How many of the family's sources the words are about.
    static func sources(in words: String) -> Int {
        let line = Line(words)
        return AskSourcesOff.about(words).count + [mealWords, mailWords, billWords, peopleWords].filter(line.has).count
    }

    /// "Think hard" is the largest and "quick question" the smallest. Nil when nothing was said of it.
    static func askedFor(_ words: String) -> ModelSize? {
        let line = Line(words)
        if line.has(thinkHard) { return .large }
        return line.has(beQuick) || line.starts(quickStarts) || line.ends(quickEnds) ? .small : nil
    }

    // MARK: From the words

    private static func byWords(_ words: String) -> SizeGuess {
        let line = Line(words)
        let limits = line.count(limitWords), stakes = line.has(stakeWords)
        let isLong = line.has(longSpans)

        if line.has(rewordWords) || line.starts(rewordStarts) || line.has(longWriting) && line.starts(needStarts) {
            return SizeGuess(job: .rewording, size: line.has(longWriting) || line.words.count > 60 ? .middle : .small)
        }
        if line.has(sortWords) || line.starts(sortStarts) {
            return SizeGuess(job: .sorting, size: line.has(judgeWords) ? .middle : .small)
        }
        // "Remind me", "Add", "Move": one change is small, and moving everything is a plan.
        if line.starts(changeStarts), !line.starts(findStarts) {
            return line.has(wholesale) ? SizeGuess(job: .planning, size: limits > 1 ? .large : .middle) : SizeGuess(job: .change, size: .small)
        }
        // A plan is told by its verb, wherever numbers and choices come into it.
        if line.has(planWords) || line.starts(planStarts) {
            if line.has(packWords) { return SizeGuess(job: .planning, size: limits > 1 ? .middle : .small) }
            return SizeGuess(job: .planning, size: isLong && limits > 0 || limits > 1 ? .large : .middle)
        }
        // How much of a medicine is a sum where a slip matters, however short the question.
        if line.has(medicineWords) { return SizeGuess(job: .sums, size: .middle) }
        // Two figures with a rate among them are about money, whatever else is said.
        let isMoney = line.has(moneyWords) || line.numbers > 1 && line.words.contains { $0.hasSuffix("%") }
        if line.has(sumWords) && line.numbers > 0 || isMoney && (line.numbers > 0 || line.has(sumWords)) {
            if line.has(longSums), line.numbers > 1 { return SizeGuess(job: .sums, size: .large) }
            let isOneStep = line.numbers <= 2 && !line.has(stepWords)
            return SizeGuess(job: .sums, size: isOneStep ? .small : .middle)
        }
        if line.has(affordWords) { return SizeGuess(job: .sums, size: .middle) }
        if line.has(weighWords) || line.starts(weighStarts) {
            return SizeGuess(job: .weighingUp, size: stakes ? .large : line.has(smallChoices) ? .small : .middle)
        }
        if line.has(compareWords) || line.starts(compareStarts) && line.has(["or", "between"]) {
            if limits > 1, stakes { return SizeGuess(job: .weighingUp, size: .large) }
            // "Butter or margarine" is a quick one, and what one of you should do isn't.
            let isPlain = line.words.count <= 9 && !line.has(ourWords) && !line.starts(["should"]) && !stakes
            return SizeGuess(job: .comparing, size: isPlain ? .small : .middle)
        }
        if line.starts(findStarts) || line.has(findWords) { return SizeGuess(job: .pickingOut, size: .small) }
        // The rest are easy when they are short and nothing hangs on them.
        let isInvolved = stakes || limits > 0 || line.words.count > longQuestion
        if line.has(ideaWords) { return SizeGuess(job: .ideas, size: isInvolved ? .middle : .small) }
        if line.starts(factStarts) { return SizeGuess(job: .quickFact, size: isInvolved || line.has(careWords) ? .middle : .small) }
        if line.has(chatWords) || line.starts(chatStarts), !isInvolved, !line.has(hardWords) { return SizeGuess(job: .chat, size: .small) }
        // Something short with nothing at stake in it, however it was put.
        if line.words.count <= shortWords, limits == 0, !stakes, !isLong, line.numbers < 2, !line.has(judgeWords), !line.has(careWords), !line.has(hardWords) {
            return SizeGuess(job: .other, size: .small)
        }
        return SizeGuess(job: .other, size: .middle, isSure: false)
    }

    /// Words as they are looked at: lower case, no punctuation but in "4.5%", and one space each side of each.
    struct Line {
        let words: [String]
        private let text: String
        /// The same without "Can you", "Please" and the like at the front.
        private let bare: String

        init(_ said: String) {
            let letters = Array(said.lowercased().replacingOccurrences(of: "\u{2019}", with: "'"))
            var out = ""
            for (index, letter) in letters.enumerated() {
                let isInNumber = index > 0 && index + 1 < letters.count && letters[index - 1].isNumber && letters[index + 1].isNumber
                if letter.isLetter || letter.isNumber || letter == "'" || letter == "%" || letter == "." && isInNumber {
                    out.append(letter)
                } else if !(letter == "," && isInNumber) {
                    out.append(" ")
                }
            }
            words = out.split(separator: " ").map(String.init)
            text = " " + words.joined(separator: " ") + " "
            var rest = text
            while let opening = SizeChooser.openings.first(where: { rest.hasPrefix(" " + $0 + " ") }) { rest = String(rest.dropFirst(opening.count + 1)) }
            bare = rest
        }

        var numbers: Int { words.filter { $0.first?.isNumber == true }.count }
        func has(_ phrases: [String]) -> Bool { phrases.contains { text.contains(" " + $0 + " ") } }
        func starts(_ phrases: [String]) -> Bool { phrases.contains { text.hasPrefix(" " + $0 + " ") || bare.hasPrefix(" " + $0 + " ") } }
        func ends(_ phrases: [String]) -> Bool { phrases.contains { text.hasSuffix(" " + $0 + " ") } }
        func count(_ phrases: [String]) -> Int { phrases.filter { text.contains(" " + $0 + " ") }.count }
    }

    // MARK: The words

    static let openings = ["please", "can you", "could you", "would you", "will you", "can you please", "could you please", "i need you to", "i want you to", "i'd like you to", "help me", "ok", "okay", "so", "right", "hey"]
    static let thinkHard = ["think hard", "think harder", "think carefully", "think it through", "think this through", "think about it properly", "take your time", "really think"]
    static let beQuick = ["quick question", "quick answer", "short answer", "don't overthink it", "in a hurry"]
    static let quickStarts = ["quickly", "just quickly", "quick one", "real quick"]
    static let quickEnds = ["quickly please", "just quickly", "be quick"]

    static let mealWords = ["dinner", "dinners", "meal", "meals", "recipe", "recipes", "lunches", "cook"]
    static let mailWords = ["email", "emails", "inbox", "gmail"]
    static let billWords = ["bill", "bills", "renewal", "renewals", "subscription", "subscriptions"]
    static let peopleWords = ["allergy", "allergies", "allergic", "likes", "dislikes"]

    static let rewordWords = ["reword", "rephrase", "rewrite", "shorter", "friendlier", "more kindly", "more politely", "fix the spelling", "the spelling", "the grammar", "proofread",
                              "translate", "soften", "tone down", "word this", "into something i can send", "bullet points", "thank you note", "cover letter"]
    static let rewordStarts = ["write a", "write an", "write to", "write me", "draft a", "draft an", "say this"]
    static let longWriting = ["letter", "speech", "complaint", "essay", "report", "statement", "story", "toast", "eulogy", "application"]
    static let needStarts = ["i need a", "i need an", "i've got to write", "i have to write", "i want a", "we need a"]

    static let changeStarts = ["remind me", "remind us", "add", "move", "take", "change", "book", "cancel", "delete", "remove", "set up", "remember that",
                               "remember", "tick off", "rename", "put", "stick", "pop", "push", "shift", "swap", "bring", "pencil in", "clear", "drop"]
    static let wholesale = ["everything", "all my", "all our", "all the events", "the rest", "my friday", "my day", "my week", "the whole"]

    static let sortWords = ["alphabetical", "alphabetical order", "group these", "sort my", "sort these", "sort the", "sort out my list", "in order of", "sensible order", "into order", "by age"]
    static let sortStarts = ["sort", "arrange these", "arrange my", "arrange the", "group", "order these", "rank", "list my", "put these", "split the list", "divide", "which jobs", "which of my jobs", "what needs doing first", "what should i do first"]
    static let judgeWords = ["matters", "matter", "important", "urgent", "priority", "prioritise", "sensible", "best order", "makes sense", "needs doing first", "do first"]

    static let planWords = ["timetable", "rota", "itinerary", "plan our", "plan the", "plan dinners", "plan meals", "plan a", "rearrange", "reorganise", "organise a", "revision plan", "lunches for",
                            "free evening", "free weekend", "get the house ready", "should i pack", "should we pack", "all be free", "both go out", "running order", "each day", "another slot", "all see", "all meet"]
    static let planStarts = ["plan", "organise", "schedule", "rearrange", "work out a rota", "which weekend", "when could", "when can we", "sketch out", "map out", "get us from", "get us ready"]
    static let packWords = ["pack"]
    static let limitWords = ["around", "given", "without", "so that", "so i", "so we", "so the", "nothing over", "no more than", "avoid", "avoiding", "fairly", "in between", "still", "every day",
                             "every afternoon", "each of", "with two", "with three", "as long as", "at least", "only if", "unless", "and the", "but", "so nobody", "so everyone", "and i still", "from now to", "before the"]
    static let longSpans = ["two weeks", "three weeks", "next month", "the next month", "a month", "ten day", "ten days", "our week", "the summer", "the holidays", "half term", "the year", "the term", "the move"]

    static let moneyWords = ["pounds", "pound", "money", "cost", "costs", "price", "pay", "paying", "spend", "spending", "wage", "wages", "rent", "deposit", "refund", "energy bill", "bills", "budget", "savings", "loan", "mortgage", "interest", "salary", "earn", "earns", "pension", "retirement", "cheaper", "tax"]
    static let sumWords = ["how much", "how many", "split", "share out", "altogether", "half of", "work out", "add up", "total", "percent", "each month", "a month", "a week", "a year", "over a year", "divided by", "times", "plus", "minus",
                           "when will we have", "when will i have"]
    static let longSums = ["mortgage", "overpay", "retirement", "pension", "five years", "ten years", "years", "loan", "interest", "compound"]
    static let stepWords = ["if", "cheaper", "or", "each put", "when will", "in a day", "by next", "by the end", "until"]
    static let affordWords = ["afford", "within our budget", "too expensive for us"]

    static let weighWords = ["decide", "worth it", "worth repairing", "worth", "what would you do", "old enough", "better off", "right thing", "do you think we should", "do you think i should", "what to say to",
                             "forgotten to plan", "have i forgotten", "have we forgotten", "good idea", "bad idea", "mad idea", "silly idea", "how do i handle", "how do we handle", "what should i do about",
                             "what should we do about", "sell up", "stay put"]
    static let weighStarts = ["should we", "should i", "would we be", "would it be"]
    static let stakeWords = ["school", "schools", "exams", "job", "jobs", "part time", "full time", "nursery", "nurseries", "living on her own", "living on his own", "operation", "surgery", "hospital", "divorce",
                             "move house", "selling the car", "selling the house", "sell the house", "care home", "pension", "retire", "resign", "treatment", "adopt", "debt", "keep driving", "stop driving", "sell up", "nearer to work"]
    static let smallChoices = ["umbrella", "coat", "a jumper", "sun cream"]

    static let compareWords = ["compare", "difference between", "pros and cons", "healthier", "versus", "vs", "is better", "it better", "suits us", "suit us", "fits best", "differ", "which of these"]
    static let compareStarts = ["should", "which", "is it better", "would you", "do i want"]
    static let ourWords = ["us", "our", "we", "i", "my", "both our", "for a family", "old"]

    static let findStarts = ["what time", "when is", "when's", "when are", "when did", "where is", "where's", "where are", "who is", "who's", "is there", "are there", "have we got", "have i got", "do we have",
                             "do i have", "find", "show me", "summarise", "sum up", "pull out", "list", "which days", "which day", "which of my", "what's on", "what's for", "what have we got", "have we", "did i", "did we", "what's left", "who's got", "remind me when", "remind me what", "remind me where", "what did i say", "what did we say",
                             "how many events", "give me the gist", "did", "anything", "name of", "whose"]
    static let findWords = ["my reminders", "my notes", "our calendar", "my calendar", "the calendar", "the gist", "doing on", "overdue", "when is it", "what day is it"]
    static let medicineWords = ["dose", "doses", "tablets", "paracetamol", "ibuprofen", "calpol", "insulin", "calories"]
    static let ideaWords = ["ideas", "any idea for", "something fun", "something to do", "suggest", "suggestions", "suggestion", "inspiration", "come up with"]
    static let factStarts = ["how long", "how do", "how does", "how can", "how many", "how old", "how far", "how big", "what is", "what's", "what does", "what are", "what temperature", "what rights", "why", "who wrote", "who was",
                             "who invented", "can you", "can i", "can we", "is it", "are", "does", "do", "explain", "tell me", "define", "when was", "where do", "what happens", "walk me through", "best way to", "whereabouts"]
    static let careWords = ["explain", "tax", "law", "legal", "legally", "rights", "employer", "benefits", "benefit", "maternity", "tenancy", "landlord", "symptoms", "diagnosis", "credit", "visa", "contract", "medicine", "dose"]
    static let hardWords = ["why", "explain", "compare", "plan", "decide", "best", "should", "worried", "not sure"]
    static let chatWords = ["thanks", "thank you", "good night", "good morning", "goodnight", "well done", "tired", "sad", "fed up", "happy", "what do you think", "cheers", "rubbish day", "long day", "bad day", "good day"]
    static let chatStarts = ["hello", "hi", "hey", "i'm", "i am", "i feel", "i've", "lol", "ok", "okay", "great", "lovely"]
}
