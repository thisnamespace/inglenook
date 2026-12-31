import Foundation

// Which everyday questions are asked about before they go (Michael, 31 Dec 2026: ordinary web questions and chats go at
// once, and only a high-risk one needs a yes). Plain code, with no model. An ordinary question has contact details,
// addresses, cards, accounts and names taken out by plain code and is sent. A high-risk one also goes through Apple's
// on-device step, and then waits for "Send to Claude" with what will go on screen. If that step can't run, nothing goes.
// Telling a public figure from someone they know rests on the personal words: "my", "our", "his teacher".

public enum EverydayRisk {
    public enum Kind: String, CaseIterable, Sendable, Hashable {
        case health, mentalHealth, pregnancy, sexuality, religion, immigration, crime, abuse, dispute
        case knownPerson, money, password, pasted, file, face, page

        /// Why it asked, said on the card.
        public var reason: String {
            switch self {
            case .health: "This looks like it's about someone's health"
            case .mentalHealth: "This looks like it's about someone's mental health"
            case .pregnancy: "This looks like it's about a pregnancy"
            case .sexuality: "This looks like it's about someone's sex life or sexuality"
            case .religion: "This looks like it's about someone's religion"
            case .immigration: "This looks like it's about someone's immigration status"
            case .crime: "This looks like it's about a crime or the police"
            case .abuse: "This looks like it's about someone being hurt"
            case .dispute: "This looks like it's about a family or work dispute"
            case .knownPerson: "This looks like it names someone you know"
            case .money: "This looks like it's about your own money"
            case .password: "This looks like it has a password or sign-in in it"
            case .pasted: "This looks like a pasted letter or document"
            case .file: "This has a file with it"
            case .face: "There is a face or a person in the picture"
            case .page: "The picture is of a page of writing"
            }
        }
    }

    /// What is high risk in a question, with the earlier turns that go with it. Empty for an ordinary one.
    /// - Parameters:
    ///   - names: the family's and visitors' names.
    ///   - pasted: the question was pasted or handed over, not typed or said.
    public static func found(question: String, history: [ConversationTurn] = [], names: [String] = [], pasted: Bool = false,
                             files: [AskAttachment] = []) -> Set<Kind> {
        var found = Set<Kind>()
        for text in [question] + history.map(\.text) {
            found.formUnion(read(text, names: names))
        }
        if pasted, question.count > 200 { found.insert(.pasted) }
        for file in files {
            switch file.content {
            case .words, .scan: found.insert(.file)
            case .picture:
                if file.hasPerson { found.insert(.face) }
                if file.hasPage { found.insert(.page) }
            }
        }
        return found
    }

    /// The one reason shown: the first in the list above.
    public static func reason(_ kinds: Set<Kind>) -> String {
        Kind.allCases.first(where: kinds.contains)?.reason ?? ""
    }

    // MARK: Reading the words

    private static func has(_ pattern: String, _ line: String) -> Bool {
        line.range(of: pattern, options: .regularExpression) != nil
    }

    private static let relation = "(?:son|daughter|child|children|kid|kids|baby|toddler|teenager|mum|mom|mother|dad|father|parents?|sister|brother|sibling|wife|husband|partner|boyfriend|girlfriend|fianc\u{00E9}e?|ex|gran|granny|grandad|grandma|grandpa|grandson|granddaughter|grandmother|grandfather|nan|nana|aunt|auntie|uncle|cousin|niece|nephew|stepson|stepdaughter|stepmum|stepdad|in-laws?|family|friend|mate|boss|manager|teacher|headteacher|neighbour|neighbor|colleague|coworker|landlord|tenant|flatmate|lodger|carer|childminder|nanny)"

    private static let topics: [(Kind, String)] = [
        (.health, #"autis\w+|adhd|diagnos\w+|cancer\w*|tumour|diabet\w+|epilep\w+|seizures?|asthma|dementia|alzheimer\w*|parkinson\w*|stroke|heart (?:attack|condition|disease)|surgery|operation|medication|prescription|symptoms?|rash|fever|temperature|illness|unwell|ill|sick|hospital|disabilit\w+|disabled|dyslex\w+|dyspraxi\w+|allerg\w+|eczema|vomiting|diarrhoea|headaches?|migraines?|pain|injur\w+|infection|hiv|std|sti|test results?|scan results?|blood (?:test|pressure)|periods?|menopause|erectile|incontinen\w+|bedwetting|wetting the bed|lump|assessment"#),
        (.mentalHealth, #"depress\w+|anxiety|anxious|self[- ]harm\w*|suicid\w+|bipolar|schizo\w+|psychosis|eating disorder|anorexi\w+|bulimi\w+|panic attacks?|mental health|ptsd|ocd|addict\w+|alcoholi\w+|drinking too much|gambling|therapy|therapist|counsell\w+|breakdown"#),
        (.pregnancy, #"pregnan\w+|miscarr\w+|abortion|ivf|fertility|contracepti\w+"#),
        (.sexuality, #"gay|lesbian|bisexual|transgender|trans|queer|coming out|came out|sexuality|gender identity|non-binary|sex life|having sex|sexual"#),
        (.religion, #"religion|religious|muslim|islam|christian|jewish|judaism|hindu|sikh|buddhist|atheist|converting|converted|faith"#),
        (.immigration, #"visa|immigration|asylum|deport\w+|citizenship|settled status|leave to remain|work permit|refugee|overstay\w*|home office"#),
        (.crime, #"arrest\w*|police|court|convict\w+|criminal record|prison|bail|police caution|offence|charged|shoplift\w+|stole|stolen|stealing|assault\w*|drink[- ]driving|drugs"#),
        (.abuse, #"abus\w+|hits? (?:me|her|him|them)|hitting|violent|violence|bull(?:y|ies|ied|ying)|harass\w+|groom\w+|neglect\w*|safeguarding|stalk\w+|controlling|raped?|touched"#),
        (.dispute, #"custody|divorc\w+|separat(?:ed|ing|ion)|solicitor|tribunal|dispute|evict\w+|an affair|cheating on|child maintenance|restraining order|grievance|disciplinary|fired|sacked|redundan\w+|access to (?:the )?(?:kids|children)"#)
    ]

    /// Said of oneself, these are asked about as a relation's are. Milder ones, such as a headache, aren't.
    private static let ownSerious = #"autis\w+|adhd|diagnos\w+|cancer|tumour|diabet\w+|epilep\w+|hiv|std|sti|lump|test results?|scan results?|erectile|depress\w+|anxiety|self[- ]harm\w*|suicid\w+|bipolar|schizo\w+|psychosis|eating disorder|anorexi\w+|bulimi\w+|panic attacks?|mental health|ptsd|ocd|addict\w+|alcoholi\w+|drinking too much|therapist|pregnan\w+|miscarr\w+|abortion|ivf|gay|lesbian|bisexual|transgender|coming out|sexuality|gender identity|visa|asylum|deport\w+|immigration status|leave to remain|arrested|convict\w+|criminal record|court case|abus\w+|harassed|harassing me|bullied|custody|divorce|separation|solicitor|tribunal|evict\w+|disciplinary|grievance|sacked|redundan\w+"#

    /// Conditions named after someone, which aren't a person.
    private static let eponyms: Set<String> = ["alzheimer", "parkinson", "crohn", "down", "asperger", "tourette", "raynaud", "hodgkin", "huntington", "addison", "bell", "coeliac", "graves", "paget", "meniere", "sjogren", "st", "what", "that", "it", "there", "here", "let", "who", "where", "how", "today", "tomorrow", "yesterday", "everyone", "someone", "britain", "england", "scotland", "wales", "london", "why", "when", "which", "if", "and", "but", "so", "one", "nothing", "anyone", "nobody", "everybody", "somebody", "christmas", "easter", "christianity"]

    private static func read(_ text: String, names: [String]) -> Set<Kind> {
        let straight = text.replacingOccurrences(of: "\u{2019}", with: "'")
        let line = straight.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
        var found = Set<Kind>()

        let mine = #"\b(?:my|our|his|her|their) (?:[\w-]+ ){0,2}?"# + relation + #"(?:'s|s')?\b"#
        // "Sarah's divorce" and "Tom has been diagnosed".
        let possessive = #"\b([A-Z][a-z]+)'s (?:[\w-]+ )?(?i:"# + topics.map(\.1).joined(separator: "|") + #")\b"#
        let doing = #"\b([A-Z][a-z]+) (?:has|is|was|got|keeps|had) (?:been |being )?(?:a |an |some )?(?i:"# + topics.map(\.1).joined(separator: "|") + #")\b"#
        let named = [possessive, doing].contains { pattern in
            guard let range = straight.range(of: pattern, options: .regularExpression) else { return false }
            let first = straight[range].prefix { $0.isLetter }.lowercased()
            // "Depression is a..." and "Islam is a..." are about the thing, not someone of that name.
            return !eponyms.contains(first) && !["she", "he", "they", "this"].contains(first)
                && !topics.contains { has(#"^(?:"# + $0.1 + #")$"#, first) }
        }
        let person = has(mine, line) || named
            || has(#"\b(?:his|her) (?:[\w-]+ )?(?:"# + topics.map(\.1).joined(separator: "|") + #")\b"#, line)
            || has(#"\b(?:he|she)(?:'s| is| has| was| keeps) (?:[\w-]+ ){0,2}?(?:"# + topics.map(\.1).joined(separator: "|") + #")\b"#, line)
            || names.contains { EverydayQuestion.isNamed($0, in: text) }
        if person {
            for (kind, words) in topics where has(#"\b(?:"# + words + #")\b"#, line) { found.insert(kind) }
        }
        let own = #"(?:\b(?:i am|i'm|i've been|i have been|i was|i have|i've got|i've had|i got) (?:[\w-]+ ){0,2}?|\bmy (?:[\w-]+ )?)(?:"# + ownSerious + #")\b"#
        if has(own, line) {
            for (kind, words) in topics where has(#"\b(?:"# + words + #")\b"#, line) && has(#"\b(?:"# + ownSerious + #")\b"#, line) { found.insert(kind) }
        }

        // Someone they know by name: a name beside "my boss", "our neighbour" and the like.
        let name = #"(?!(?:I|I'm|And|The|Is|Has|What|How|Can|Should|Would|Will|For|On|In|At|To|Who|Christmas|Easter|Halloween|Monday|Tuesday|Wednesday|Thursday|Friday|Saturday|Sunday|January|February|March|April|May|June|July|August|September|October|November|December|New|TV|NHS)\b)[A-Z][a-z]+\b"#
        if has(#"\b(?i:my|our|his|her|their) (?:(?i:[\w-]+) ){0,1}?(?i:"# + relation + #"),? (?:(?i:called|named) )?"# + name, straight)
            || has(name + #",? (?i:my|our) (?i:"# + relation + #")\b"#, straight)
            || (has(#"\b(?:my|our) "#, line) && has(#"\b(?:Mr|Mrs|Ms|Miss|Mx)\.? [A-Z][a-z]+"#, straight)) {
            found.insert(.knownPerson)
        }

        if has(#"\b(?:my|our) (?:[\w-]+ )?(?:salary|wages?|pay ?slip|pay(?: rise| cut)?|debts?|overdraft|loan|arrears|benefits?|universal credit|tax (?:bill|return|code)|bank (?:account|statement|balance)|savings account|credit (?:card|score|report|file)|pension|income|mortgage (?:balance|payment|arrears)|p60|p45)\b"#, line)
            || has(#"\b(?:i|we) (?:earn|earns|owe|get paid|am paid|are paid|claim)\b"#, line)
            || has(#"\b(?:i'm|i am|we're|we are) (?:in debt|behind on|overdrawn|on benefits)\b"#, line) {
            found.insert(.money)
        }
        let secretWord = "(?:password|passcode|pin|pin number|login|log-in|sign-in|username|security answer)"
        if has(#"\b"# + secretWord + #"(?: is| ?[:=])\s*\S"#, line)
            || (has(#"\b(?:my|our|his|her|their) (?:[\w-]+ )?"# + secretWord + #"\b"#, line) && !has(#"\b(?:reset|change|changing|forgot|forgotten|recover)\b"#, line)) {
            found.insert(.password)
        }
        let isLetter = has(#"\b(?:dear [a-z]+|yours sincerely|yours faithfully|kind regards|best regards|subject:|from: \S+@)"#, line)
        let isDocument = has(#"\b(?:here(?:'s| is)|this is|below is) (?:the|a|my|our) (?:[\w-]+ )?(?:letter|email|message|contract|statement|report|payslip|agreement)\b"#, line)
        if (isLetter && text.count > 120) || (isDocument && text.count > 200)
            || (text.count > 400 && text.contains("\n") && has(#"\b(?:contract|statement|report|agreement|invoice|tenancy)\b"#, line)) {
            found.insert(.pasted)
        }
        return found
    }
}

/// What the person has said yes to in this conversation. A yes covers that message, and a follow-up about the same
/// thing doesn't ask again unless a new kind of risk comes. A new picture asks for itself. In memory only.
public struct EverydayApproval: Sendable, Equatable {
    private var kinds: Set<EverydayRisk.Kind> = []
    private var files: Set<UUID> = []

    public init() {}

    /// What still needs a yes: empty when it may go.
    public func needed(_ found: Set<EverydayRisk.Kind>, files going: [AskAttachment] = []) -> Set<EverydayRisk.Kind> {
        var needed = found.subtracting(kinds)
        for file in going where !files.contains(file.id) {
            if found.contains(.file), !file.isPicture { needed.insert(.file) }
            if found.contains(.face), file.hasPerson { needed.insert(.face) }
            if found.contains(.page), file.hasPage { needed.insert(.page) }
        }
        return needed
    }

    public mutating func yes(_ found: Set<EverydayRisk.Kind>, files going: [AskAttachment] = []) {
        kinds.formUnion(found)
        files.formUnion(going.map(\.id))
    }
}

/// The card under a question that waits for a yes.
public struct EverydaySendCheck: Sendable, Equatable {
    public var kinds: Set<EverydayRisk.Kind>
    /// The question as it would go, with its labels.
    public var goes: String
    /// How many earlier messages go with it.
    public var earlier: Int
    /// "1 picture", or empty.
    public var attached: String
    /// The kinds of detail swapped for labels.
    public var removed: [ShieldDetail]

    public init(kinds: Set<EverydayRisk.Kind>, goes: String, earlier: Int = 0, attached: String = "", removed: [ShieldDetail] = []) {
        self.kinds = kinds
        self.goes = goes
        self.earlier = earlier
        self.attached = attached
        self.removed = removed
    }

    public static let send = "Send to Claude"
    public static let dontSend = "Don't send"
    public static let change = "Change it"

    public var reason: String { EverydayRisk.reason(kinds) + "." }

    /// What goes with it, besides the words shown.
    public var alsoGoes: String? {
        var parts: [String] = []
        if !attached.isEmpty { parts.append(attached) }
        if earlier > 0 { parts.append(earlier == 1 ? "1 earlier message" : "\(earlier) earlier messages") }
        return parts.isEmpty ? nil : "With it: " + parts.joined(separator: " and ") + "."
    }

    /// Said under the question, and out loud. A face or a page is named. For words, it says they were looked through.
    public var asks: String {
        if kinds.contains(.face) { return AskAttachments.personLine + " Send it to Claude?" }
        if kinds.contains(.page) { return "This picture is of a page of writing. Send it to Claude?" }
        let taken = removed.isEmpty ? "" : " I've taken out the private details I found."
        return "This looks personal." + taken + " Send it to Claude?"
    }
}

extension CloudShield {
    /// The everyday lane's shield. An ordinary question has plain code's swaps and goes at once. A high-risk one has
    /// Apple's on-device step too, and nothing goes if that can't run.
    public func cleanEveryday(_ words: CloudWords, risk: Set<EverydayRisk.Kind>,
                              model: (@Sendable (String) async throws -> ShieldModelResult)?) async throws -> CloudShielded {
        risk.isEmpty ? try plainClean(words) : try await clean(words, model: model)
    }
}
