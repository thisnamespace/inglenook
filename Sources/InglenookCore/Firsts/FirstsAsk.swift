import Foundation

// Firsts and questions, said or typed in the conversation (agreed by Michael, 30 Dec 2026), read by plain code on
// the device before any brain is asked: "Ottilie took her first steps today", "Question for the health visitor:
// is she having enough naps?", "Read me my questions". What it reads here goes to no brain, and the turn isn't
// kept with the conversation or told to one later. Anything it doesn't wholly understand goes on as usual.

/// A first as it was said, before it is kept.
public struct FirstDraft: Sendable, Hashable {
    public var line: String
    /// "yyyy-MM-dd".
    public var day: String
    /// Nil when it could be one of several, or someone who isn't in People.
    public var childID: FamilyProfile.ID?

    public init(line: String, day: String, childID: FamilyProfile.ID?) {
        self.line = line
        self.day = day
        self.childID = childID
    }
}

/// A question as it was said.
public struct QuestionDraft: Sendable, Hashable {
    public var text: String
    public var to: QuestionFor
    public var childID: FamilyProfile.ID?

    public init(text: String, to: QuestionFor, childID: FamilyProfile.ID?) {
        self.text = text
        self.to = to
        self.childID = childID
    }
}

public enum FirstsAsk: Sendable, Hashable {
    case keep(FirstDraft)
    case add(QuestionDraft)
    /// "Read me my questions", for one person or all of them.
    case readOut(QuestionFor?)
    /// "What was she doing a year ago?"
    case lookBack(FamilyProfile.ID)
    /// "When did Ottilie take her first steps?" Not sure: only answered when something kept fits.
    case find(String, FamilyProfile.ID, sure: Bool)
    /// "Is this normal?" It is never judged. The question, when there is enough of one to add to the list.
    case cannotJudge(QuestionDraft?, urgent: Bool)

    /// - Parameters:
    ///   - people: everyone in People. Only a child has firsts.
    ///   - follows: the turn before was about firsts or questions, or there is none, so "is this normal?" by itself
    ///     can only be about a child.
    public static func read(_ text: String, people: [FamilyProfile], follows: Bool, now: Date, calendar: Calendar) -> FirstsAsk? {
        guard text.count <= 500 else { return nil }
        let line = ProfileText.oneLine(text.replacingOccurrences(of: "\u{2019}", with: "'"))
        guard !line.isEmpty else { return nil }
        let who = Whose(line, people: people)
        if let asked = readQuestions(line) { return asked }
        if let draft = question(line, who) { return .add(draft) }
        if let judged = judging(line, who, follows: follows) { return judged }
        if let back = looking(line, who) { return back }
        return first(line, Whose(line, people: people, strict: true), now: now, calendar: calendar).map { .keep($0) }
    }

    // MARK: Whose

    /// Which child a line is about.
    struct Whose {
        let children: [FamilyProfile]
        /// The one child named, or the only child there is where the line says "she", "he" or "the baby".
        let child: FamilyProfile?
        /// A child is named or meant, whether or not it is clear which.
        let meansAChild: Bool
        let namesAnAdult: Bool
        /// The names the child goes by, as a pattern.
        let names: String

        /// - Parameter strict: only "she" or "he" doing it counts, and not "her": "Juno took her first steps" isn't
        ///   about the one child in People when that isn't Juno.
        init(_ line: String, people: [FamilyProfile], strict: Bool = false) {
            let words = " " + DistressCheck.normalise(line) + " "
            func isNamed(_ person: FamilyProfile) -> Bool {
                Self.called(person).contains { name in words.contains(" " + name + " ") || words.contains(" " + name + "s ") }
            }
            children = people.filter { $0.stage == .child }
            let named = children.filter(isNamed)
            namesAnAdult = people.contains { $0.stage == .adult && isNamed($0) }
            let little = [" baby ", " the little one ", " my daughter ", " my son ", " our daughter ", " our son ", " toddler "].contains { words.contains($0) }
            let doing = [" she ", " he ", " they ", " shes ", " hes ", " theyve ", " theyre "]
            let pronoun = (strict ? doing : doing + [" her ", " his ", " their "]).contains { words.contains($0) }
            if named.count == 1 {
                child = named[0]
            } else if named.isEmpty, children.count == 1, little || (pronoun && !namesAnAdult) {
                child = children[0]
            } else {
                child = nil
            }
            meansAChild = !named.isEmpty || little || (pronoun && !namesAnAdult && !children.isEmpty)
            let all = child.map(Self.spelt) ?? children.flatMap(Self.spelt)
            names = all.isEmpty ? #"(?:\b\B)"# : "(?:" + all.sorted { $0.count > $1.count }.map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|") + ")"
        }

        private static func spelt(_ person: FamilyProfile) -> [String] {
            ([person.name, person.name.split(separator: " ").first.map(String.init) ?? person.name] + person.alsoCalled).filter { !$0.isEmpty }
        }

        private static func called(_ person: FamilyProfile) -> [String] { spelt(person).map(DistressCheck.normalise).filter { !$0.isEmpty } }
    }

    private static func groups(_ pattern: String, _ line: String) -> [String]? { CollectionReading.groups("(?i)" + pattern, line) }
    private static func has(_ pattern: String, _ line: String) -> Bool { line.range(of: "(?i)" + pattern, options: .regularExpression) != nil }

    private static func capitalised(_ text: String) -> String { text.prefix(1).uppercased() + text.dropFirst() }

    // MARK: Questions to ask

    private static let person = #"(?:the\s+|our\s+|my\s+|her\s+|his\s+|their\s+)?(health\s+visitor|hv|midwife|nursery(?:\s+(?:teacher|staff|worker|manager))?|pre-?school|key\s*(?:worker|person)|childminder|doctors?|gp|paediatrician|nurse)"#

    static func to(_ words: String) -> QuestionFor {
        let words = DistressCheck.normalise(words)
        if words.contains("visitor") || words == "hv" { return .healthVisitor }
        if ["nursery", "school", "key", "childminder"].contains(where: { words.contains($0) }) { return .nursery }
        return words.isEmpty ? .anyone : .doctor
    }

    private static func question(_ line: String, _ who: Whose) -> QuestionDraft? {
        // "Question for the health visitor: is she having enough naps?"
        let ask: String = #"^(?:please\s+)?(?:(?:add|keep|save|note|write\s+down|i\s+have|i've\s+got|here's)\s+)?(?:a\s+|another\s+|my\s+)?question\s+for\s+"# + person
            + #"(?:\s+about\s+"# + who.names + #")?\s*[:,.-]*\s*(?:that\s+is\s+)?(.{3,})$"#
        if let found = groups(ask, line), found.count == 2 { return draft(found[1], to: found[0], who) }

        // "Remind me to ask the nursery about naps". With a day or a time in it, it is a reminder, and goes on as one.
        let remember: String = #"^(?:please\s+)?((?:remind\s+me|remember|don't\s+let\s+me\s+forget)\s+to\s+|(?:i|we)(?:'ve|\s+have|\s+want|\s+need|\s+must|\s+should|\s+ought)?(?:\s+got)?(?:\s+to)?\s+|next\s+time,?\s+)?ask\s+"# + person
            + #"\s+(about|if|whether|why|how|what|when|where|who|which)\s+(.{2,})$"#
        if let found = groups(remember, line), found.count == 4 {
            let isReminder = has(#"^remind"#, found[0]) && has(#"\b(?:today|tonight|tomorrow|(?:on|next|this)\s+(?:mon|tues|wednes|thurs|fri|satur|sun)day|at\s+\d|in\s+(?:an?|\d+)\s+(?:minute|hour|day|week)s?)\b"#, found[3])
            return isReminder ? nil : draft(found[2] + " " + found[3], to: found[1], who)
        }

        // "Add how much milk she needs to my questions for the health visitor".
        let list: String = #"^(?:please\s+)?(?:add|put)\s+(.{3,}?)\s+(?:to|on|in)\s+(?:my|the|our)\s+(?:list\s+of\s+)?questions(?:\s+(?:for|to\s+ask)\s+"# + person + #")?[.!]?$"#
        if let found = groups(list, line), found.count == 2, !has(#"^(?:this|that|it|these|those)$"#, found[0]) { return draft(found[0], to: found[1], who) }
        return nil
    }

    private static func draft(_ text: String, to person: String, _ who: Whose) -> QuestionDraft? {
        let text = capitalised(text.trimmingCharacters(in: CharacterSet(charactersIn: " :,-\"\u{201C}\u{201D}")))
        guard text.contains(where: \.isLetter) else { return nil }
        return QuestionDraft(text: text, to: to(person), childID: who.child?.id)
    }

    private static func readQuestions(_ line: String) -> FirstsAsk? {
        let end: String = #"(?:\s+(?:for|to\s+ask)(?:\s+"# + person + #")?)?\s*[?.!]?$"#
        let patterns: [String] = [
            #"^(?:please\s+)?(?:can\s+you\s+|could\s+you\s+)?(?:read|tell|show|give)(?:\s+(?:me|us))?(?:\s+out)?\s+(?:my|our)\s+questions"# + end,
            #"^what(?:'s|\s+are|\s+were)\s+(?:my|our)\s+questions"# + end,
            #"^what\s+(?:did|do)\s+(?:i|we)\s+(?:want|need|have|mean)\s+to\s+ask(?:\s+"# + person + #")?\s*[?.!]?$"#,
            #"^what\s+questions\s+(?:do|did|have)\s+(?:i|we)\s+(?:have|got|want|need)"# + end,
            #"^(?:do\s+i\s+have\s+|have\s+i\s+got\s+)?any\s+questions\s+for\s+"# + person + #"\s*[?.!]?$"#,
        ]
        for pattern in patterns {
            if let found = groups(pattern, line) {
                let person = found.last ?? ""
                return .readOut(person.isEmpty ? nil : to(person))
            }
        }
        return nil
    }

    // MARK: "Is this normal?"

    /// Words about growing up, so "is it OK that she isn't talking yet?" is one of these and "is it OK for her to go
    /// swimming?" isn't.
    private static let growing = #"\b(?:walk|talk|crawl|roll|sit|stand|speak|smil|teeth|tooth|babbl|point|potty|sleep|nap|eat|feed|wean|grow|weigh|height|tall|small|heavy|rash|temperature|fever|cough|poo|wee|develop|word)"#
    private static let doing = #"(?:walk|talk|crawl|roll|sitt?|stand|speak|smil|teeth|babbl|point|wean|sleep(?:ing)?\s+through|us(?:e|ing)\s+(?:the\s+)?potty)"#
    private static let anyChild = #"(?:bab(?:y|ies)|toddlers?|child(?:ren)?|kids|newborns?|(?:\d{1,2}|one|two|three|four|five|six|nine|twelve|eighteen)[\s-]*(?:year|month|week)s?[\s-]*olds?)"#
    /// Something that may be happening now. It says nothing of what it is: only that 999 comes first.
    private static let urgent = #"\b(?:(?:not|isn't|stopped|struggling\s+to|can't|trouble|hard\s+to)\s+breath\w*|breathing\s+(?:fast|funny|badly)|(?:gone|going|turned|turning|lips\s+(?:are|look)|looks?)\s+blue|blue\s+lips|unconscious|unresponsive|won't\s+wake|can't\s+wake|(?:having|had)\s+a\s+fit|seizure|convuls\w+|(?:is|gone)\s+(?:all\s+)?floppy|choking|swallowed)\b"#

    private static func judging(_ line: String, _ who: Whose, follows: Bool) -> FirstsAsk? {
        let opens = #"^(?:(?:hey|so|and|but|um|er|please)\s+)*(?:is|isn't|are|aren't|should|shouldn't|what|when|how|why|does|doesn't|do|can|could|will|would|am|has|hasn't|was)\b"#
        let isWorried = has(#"\b(?:i'm|i\s+am|we're)\s+(?:a\s+bit\s+|really\s+|so\s+)?worried\b"#, line)
        guard line.hasSuffix("?") || isWorried || has(opens, line) else { return nil }
        // By itself, it is about a child only where nothing else was being talked about.
        if has(#"^(?:is|isn't)\s+(?:this|that|it)\s+(?:all\s+)?(?:normal|usual|typical|right|ok|okay)\s*\??$"#, line) {
            return follows && !who.children.isEmpty ? .cannotJudge(nil, urgent: false) : nil
        }
        guard who.meansAChild || has(#"\b"# + anyChild + #"\b"#, line) else { return nil }
        let isUrgent = has(urgent, line)
        let someone: String = "(?:" + who.names + "|she|he|they|(?:a|the|my|our)\\s+" + anyChild + "|" + anyChild + ")"
        let always: [String] = [
            #"\b(?:ab)?normal(?:ly)?\b(?!\s+(?:time|hours?|day|days|place|room|price|one|size|week|clothes|uniform))"#,
            #"\b(?:typical\s+for|usual\s+for|average\s+for|on\s+track|percentiles?|centiles?|developmental(?:ly)?|delayed|a\s+late\s+(?:walker|talker)|(?:hit|meet|reach)\w*\s+(?:\w+\s+)?milestones?|milestones?\s+should)\b"#,
            #"\bthan\s+(?:other|most)\s+"# + anyChild + #"\b"#,
            #"\b(?:compared\s+(?:with|to)|like)\s+other\s+"# + anyChild + #"\b"#,
            #"\bshould(?:n't)?\s+"# + someone + #"\s+(?:not\s+)?(?:be\s+)?(?:able\s+to\s+)?"# + doing,
            #"\b(?:behind|slow|late)\s+(?:(?:to|at|with|in|on)\s+)?"# + doing + #"\w*"#,
            #"^when\s+(?:should|do|does|will)\s+(?:a\s+)?"# + anyChild + #"\b"#
        ]
        // Only of growing up: "for her age" is as likely to be about a present.
        let ifGrowing: [String] = [
            #"\bis\s+it\s+(?:ok|okay|all\s+right|right|bad|worrying)\s+(?:that|if)\b"#,
            #"\b(?:for|at)\s+(?:her|his|their|that|this)\s+age\b"#,
            #"^why\s+(?:isn't|doesn't|hasn't|won't|can't|is|does)\s+.*\byet\b"#
        ]
        let isJudgement = always.contains { has($0, line) } || (has(growing, line) && (isWorried || ifGrowing.contains { has($0, line) }))
        guard isJudgement || (isUrgent && who.meansAChild) else { return nil }
        return .cannotJudge(QuestionDraft(text: capitalised(line), to: .anyone, childID: who.child?.id), urgent: isUrgent)
    }

    // MARK: Looking back

    private static func looking(_ line: String, _ who: Whose) -> FirstsAsk? {
        guard let child = who.child else { return nil }
        let whose = "(?:" + who.names + "|she|he|they|the\\s+baby)"
        if has(#"^what\s+(?:was|were)\s+"# + whose + #"\s+(?:doing|up\s+to|like)\s+(?:(?:a|one|two|three|\d+)\s+years?\s+ago|this\s+time\s+last\s+year|last\s+year)\s*\??$"#, line)
            || has(#"^(?:can\s+we\s+|let's\s+|please\s+)?look\s+back\s+(?:at|on|over)\s+"# + whose + #"(?:'s?)?(?:\s+firsts)?\s*[.?]?$"#, line) {
            return .lookBack(child.id)
        }
        // "When did Ottilie take her first steps?"
        guard has(#"^when\s+(?:did|was|were)\s+"#, line), has(#"\b"# + whose + #"\b"#, line), !has(#"\b(?:last|next)\b"#, line) else { return nil }
        let rest = line.replacingOccurrences(of: #"(?i)\b"# + who.names + #"(?:'s)?\b"#, with: " ", options: .regularExpression)
        guard !FirstsWords.subject(rest).isEmpty else { return nil }
        return .find(rest, child.id, sure: has(#"\bfirst\s+(?:steps?|words?|tooth|smile|giggle|laugh|crawl|haircut|solid\s+food)\b"#, line))
    }

    // MARK: A first

    /// Things that happened, so "Ottilie's first day is on Monday" isn't one.
    private static let done = #"(?:took|had|said|ate|tried|did|slept|rode|walked|lost|got|cut|made|used|went|crawled|smiled|laughed|giggled|rolled|sat|stood|clapped|waved|swam|climbed|drew|wrote|read|counted|sang|danced|jumped|hopped|ran|held|fed|pointed|kicked|threw|caught|drank|built|put|came|wore|asked|called|spoke|saw|met|played|tasted|dressed|brushed)"#
    /// Things only a small child does for the first time, so they are kept from every brain even when the child isn't in People.
    private static let little = #"\b(?:first\s+(?:steps?|words?|tooth|smile|giggle|crawl|solid\s+food)|rolled\s+over|slept\s+(?:right\s+)?through\s+(?:the\s+night|last\s+night))\b"#
    /// Without the word "first".
    private static let milestone = #"\b(?:rolled\s+over|sat\s+up\s+(?:by|on|unaided|without|for)|crawled|stood\s+(?:up\s+)?(?:by|on\s+(?:her|his|their)\s+own|unaided|without)|slept\s+(?:right\s+)?through\s+(?:the\s+night|last\s+night|till|until)|pulled\s+(?:herself|himself|themselves|themself)\s+up|lost\s+(?:a|another|her|his|their)\s+(?:\w+\s+)?tooth|(?:has|have|got|cut)\s+(?:a|another)\s+(?:new\s+)?tooth|walked\s+(?:by|on\s+(?:her|his|their)\s+own|unaided|across\s+the)|can\s+(?:walk|crawl|sit\s+up|roll\s+over|stand|talk|clap|wave)\s+now)\b"#
    private static let toCome = #"\b(?:tomorrow|will|won't|going\s+to|gonna|wants?\s+to|needs?\s+to|has\s+to|next\s+(?:week|month|year|monday|tuesday|wednesday|thursday|friday|saturday|sunday)|cancel\w*|booked|please|can\s+you|could\s+you|remind|calendar)\b"#

    private static func first(_ line: String, _ who: Whose, now: Date, calendar: Calendar) -> FirstDraft? {
        // "Add a first for Ottilie: laughed at the dog". Said so plainly, it is taken as it is.
        let plainly = #"^(?:please\s+)?(?:(?:add|keep|save|note|log|record|write\s+down)\s+)?(?:a\s+|another\s+)?(?:new\s+)?(?:first|milestone)\s+for\s+"# + who.names + #"\s*[:,.-]*\s*(.{3,})$"#
        if let child = who.child, let found = groups(plainly, line), let words = found.first, !has(#"^(?:on|at|tomorrow|next)\b"#, words) {
            return made(words, child, now: now, calendar: calendar)
        }
        guard !line.hasSuffix("?"),
              !has(#"^(?:when|what|how|did|does|do|is|are|should|can|could|will|would|has|who|where|why|which|add|book|put|remind|schedule|move|cancel|delete|plan|buy|order|tell|send|find|search|look|show|make|create|set)\b"#, line),
              !has(toCome, line) else { return nil }
        let isFirst = has(#"\b"# + done + #"\b.*\b(?:(?:her|his|their|a|the)\s+(?:very\s+)?first\s+(?!and\b|then\b|aid\b|class\b|thing\b|half\b|day\s+back\b)|for\s+the\s+(?:very\s+)?first\s+time\b)"#, line)
            || has(#"\bfirst\s+(?:tooth|word|smile|laugh|giggle|steps?|haircut)\b.*\b(?:came|come|is\s+through|has\s+come|arrived|appeared|happened|was|fell|popped)\b"#, line)
            || has(milestone, line)
        guard isFirst else { return nil }
        // Someone grown up, or nobody Inglenook knows: only what a small child does is taken.
        guard who.meansAChild || (!who.namesAnAdult && has(little, line)) else { return nil }
        return made(line, who.child, now: now, calendar: calendar)
    }

    private static func made(_ words: String, _ child: FamilyProfile?, now: Date, calendar: Calendar) -> FirstDraft {
        let said = Self.day(in: words, now: now, calendar: calendar)
        var line = said.left
        func take(_ pattern: String) { line = line.replacingOccurrences(of: "(?i)" + pattern, with: "", options: .regularExpression).trimmingCharacters(in: .whitespaces) }
        take(#"^(?:please\s+)?(?:(?:note|write\s+down|remember|keep|record|log)\s+(?:down\s+)?(?:that\s+)?|guess\s+what,?\s+|oh,?\s+)"#)
        if let child {
            let names = Whose(child.name, people: [child]).names
            take("^" + names + #"(?:'s)?\s+(?:has\s+|have\s+)?(?=\w)"#)
        }
        take(#"^(?:she|he|they|the\s+baby|my\s+(?:son|daughter)|our\s+(?:son|daughter))(?:'s|\s+has|\s+have)?\s+"#)
        line = line.trimmingCharacters(in: CharacterSet(charactersIn: " ,.!"))
        if !line.contains(where: \.isLetter) { line = words }
        return FirstDraft(line: String(capitalised(line).prefix(ChildFirst.maxLineLength)), day: MealDay.stamp(said.day, calendar: calendar), childID: child?.id)
    }

    /// The day it was said to have happened, today when it doesn't say, and the words without it.
    static func day(in words: String, now: Date, calendar: Calendar) -> (day: Date, left: String) {
        let today = calendar.startOfDay(for: now)
        func back(_ days: Int) -> Date { calendar.date(byAdding: .day, value: -days, to: today) ?? today }
        func without(_ pattern: String) -> String {
            // At the start or the end only: "slept through last night for the first time" keeps its middle.
            words.replacingOccurrences(of: #"(?i)(?:^"# + pattern + #"[,:]?\s+|[,]?\s+"# + pattern + #"[.!]*$)"#, with: "", options: .regularExpression)
        }
        let numbers = ["two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "2": 2, "3": 3, "4": 4, "5": 5, "6": 6]
        let weekdays = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]
        let plain: [(String, Int)] = [
            (#"the\s+day\s+before\s+yesterday"#, 2), (#"yesterday(?:\s+(?:morning|afternoon|evening))?"#, 1), (#"last\s+night"#, 1),
            (#"(?:today|tonight|this\s+(?:morning|afternoon|evening)|just\s+now)"#, 0), (#"(?:a\s+week\s+ago|last\s+week)"#, 7)
        ]
        for (pattern, days) in plain where has(#"\b"# + pattern + #"\b"#, words) { return (back(days), without(pattern)) }
        if let found = groups(#"\b(two|three|four|five|six|[2-6])\s+days\s+ago\b"#, words), let days = found.first.flatMap({ numbers[$0.lowercased()] }) {
            return (back(days), without(#"(?:two|three|four|five|six|[2-6])\s+days\s+ago"#))
        }
        if let found = groups(#"\b(?:on|last)\s+(sunday|monday|tuesday|wednesday|thursday|friday|saturday)\b"#, words),
           let wanted = found.first.flatMap({ weekdays.firstIndex(of: $0.lowercased()) }) {
            let since = (calendar.component(.weekday, from: today) - (wanted + 1) + 7) % 7
            return (back(since == 0 && has(#"\blast\s+\w+day\b"#, words) ? 7 : since), without(#"(?:on|last)\s+\w+day"#))
        }
        let month = #"(?:jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|aug(?:ust)?|sept?(?:ember)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)"#
        let dated = #"on\s+(?:the\s+)?\d{1,2}(?:st|nd|rd|th)?\s+(?:of\s+)?"# + month
        if has(#"\b"# + dated + #"\b"#, words), let range = AskDates.ranges(in: words, now: now, calendar: calendar).first {
            var day = range.start
            // It has happened, so a day still to come this year was last year's.
            if day > today { day = calendar.date(byAdding: .year, value: -1, to: day) ?? today }
            return (min(day, today), without(dated))
        }
        return (today, words)
    }
}
