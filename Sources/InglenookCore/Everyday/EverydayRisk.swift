import Foundation

<<<<<<< HEAD
// How an everyday question is checked before it goes (Michael, 31 Dec 2026: "standard web questions and chats should just
// be allowed"). Plain code, with no model. An ordinary question has contact details, addresses, cards, accounts and
// family names taken out by plain code and is sent. One about someone's health, a dispute, their own money and the like
// also goes through Apple's on-device step first, and if that can't run, nothing goes. Telling a public figure from
// someone they know rests on the personal words: "my", "our", "his teacher". Only the person's own words are judged,
// and only they are read by Apple's step. An AI's own answer goes back to it as it wrote it, but for the family's names
// and words and the details Inglenook put back into it, which plain code takes out again.
=======
// Which everyday questions are asked about before they go (Michael, 31 Dec 2026: ordinary web questions and chats go at
// once, and only a high-risk one needs a yes). Plain code, with no model. An ordinary question has contact details,
// addresses, cards, accounts and names taken out by plain code and is sent. A high-risk one also goes through Apple's
// on-device step, and then waits for "Send to Claude" with what will go on screen. If that step can't run, nothing goes.
// Telling a public figure from someone they know rests on the personal words: "my", "our", "his teacher".
>>>>>>> origin/feat/chat-photos

public enum EverydayRisk {
    public enum Kind: String, CaseIterable, Sendable, Hashable {
        case health, mentalHealth, pregnancy, sexuality, religion, immigration, crime, abuse, dispute
<<<<<<< HEAD
        case knownPerson, money, password, pasted

        /// What it is about, in a few words.
=======
        case knownPerson, money, password, pasted, file, face, page

        /// Why it asked, said on the card.
>>>>>>> origin/feat/chat-photos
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
<<<<<<< HEAD
=======
            case .file: "This has a file with it"
            case .face: "There is a face or a person in the picture"
            case .page: "The picture is of a page of writing"
>>>>>>> origin/feat/chat-photos
            }
        }
    }

<<<<<<< HEAD
    /// What is high risk in a question, with the person's own earlier messages that go with it. Empty for an ordinary one.
    /// - Parameters:
    ///   - names: the family's and visitors' names.
    ///   - pasted: the question was pasted or handed over, not typed or said.
    public static func found(question: String, history: [ConversationTurn] = [], names: [String] = [], pasted: Bool = false) -> Set<Kind> {
        var found = Set<Kind>()
        for text in [question] + history.filter({ $0.role == .user }).map(\.text) {
            found.formUnion(read(text, names: names))
        }
        // A paste isn't high risk for being long (Michael, 31 Dec 2026): what it says decides.
        if pasted, readsAsPapers(question) { found.insert(.pasted) }
        return found
    }

    // MARK: A paste

    /// Whether pasted words read as someone's letter, email, chat, contract, statement or health papers. Told by their own
    /// marks and never by their length (Michael, 31 Dec 2026): a parts list, code, a recipe or an article has none.
    static func readsAsPapers(_ text: String) -> Bool {
        let lines = text.replacingOccurrences(of: "\u{2019}", with: "'").split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }.filter { !$0.isEmpty }
        guard lines.count > 1 else { return false }
        // An email's own headers.
        if lines.contains(where: { has(#"^(?:from|to|cc|bcc|reply-to): .*@|^(?:subject|sent): \S"#, $0) }) { return true }
        // A letter or a message, by how it opens or how it closes.
        if has(#"^(?:dear|hi|hello|hey|good (?:morning|afternoon|evening))(?: [\p{L}' .-]{1,30})?,$"#, lines[0]) { return true }
        let closes = #"^(?:yours (?:sincerely|faithfully|truly)|(?:kind|best|warm|many) regards|regards|many thanks|best wishes|all the best|lots of love|sent from my \w+)[,.!]?$|^(?:thanks|thank you|cheers|love),$"#
        if lines.dropFirst().suffix(4).contains(where: { has(closes, $0) }) { return true }
        // A chat that was copied out: each line starts with its day and time.
        if lines.filter({ has(#"^\[?\d{1,2}[/.]\d{1,2}[/.]\d{2,4},? \d{1,2}:\d{2}"#, $0) }).count >= 2 { return true }
        // A statement: lines with a day and an amount.
        let day = #"\b(?:0?[1-9]|[12]\d|3[01])/(?:0?[1-9]|1[0-2])(?:/\d{2,4})?\b|\b\d{1,2} (?:jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\b"#
        let amount = #"[£$€] ?\d|\b\d+\.\d{2}\b"#
        if lines.filter({ has(day, $0) && has(amount, $0) }).count >= 3 { return true }
        let whole = lines.joined(separator: " ")
        if has(#"\b(?:sort code|account (?:number|no)|iban|nhs number|national insurance (?:number|no)|date of birth|opening balance|closing balance|statement period|net pay|gross pay|payslip|discharge summary|patient name|policy number|claim number|case number)\b"#, whole) { return true }
        // A contract, by two or more of its turns of phrase.
        let legal = ["this agreement", "hereinafter", "the tenant", "the landlord", "the employer", "the employee", "the parties",
                     "terms and conditions", "tenancy agreement", "notice period", "governing law", "without prejudice"]
        return legal.filter { whole.contains($0) }.count >= 2
=======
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
>>>>>>> origin/feat/chat-photos
    }

    // MARK: Reading the words

    private static func has(_ pattern: String, _ line: String) -> Bool {
        line.range(of: pattern, options: .regularExpression) != nil
    }

    private static let relation = "(?:son|daughter|child|children|kid|kids|baby|toddler|teenager|mum|mom|mother|dad|father|parents?|sister|brother|sibling|wife|husband|partner|boyfriend|girlfriend|fianc\u{00E9}e?|ex|gran|granny|grandad|grandma|grandpa|grandson|granddaughter|grandmother|grandfather|nan|nana|aunt|auntie|uncle|cousin|niece|nephew|stepson|stepdaughter|stepmum|stepdad|in-laws?|family|friend|mate|boss|manager|teacher|headteacher|neighbour|neighbor|colleague|coworker|landlord|tenant|flatmate|lodger|carer|childminder|nanny)"

<<<<<<< HEAD
    /// "Charged with theft" and "has been charged", not a phone that was charged or a fee someone was charged.
    private static let chargedWithAnOffence = #"charged (?:with|over|by the police)|(?:(?<=been )|(?<=was )|(?<=were )|(?<=got )|(?<=being )|(?<=getting ))charged(?! up\b| for\b| a\b| an\b| full| fully| twice| extra| overnight| [£$€0-9])"#

    /// Everyday phrases that hold one of the words below with another meaning, such as bread, cooking or a battery.
    private static let otherMeanings = #"(?i)\b(?:pains? (?:au chocolat|aux raisins?|au levain|au lait|de campagne|perdu)|(?:wood|gas|coal|oil)[- ]fired|trans[- ]fat(?:s|ty acids?)?|(?:swimming|rowing) strokes?|(?:oven|cooking|roasting|baking) temperatures?|temperature (?:should|do|would) (?:i|we) (?:roast|cook|bake)|(?:time|historical|history) periods?|(?:what|which) period (?:was|were) the|(?:be|become|becoming) (?:a )?police (?:officer|constable)|(?:tablet|phone|laptop|ipad|kindle|battery|toothbrush)(?: is| has been| was| been)? (?:fully )?charged(?! with))\b"#

    private static let topics: [(Kind, String)] = [
        (.health, #"autis\w+|adhd|diagnos\w+|cancer\w*|tumour|diabet\w+|epilep\w+|seizures?|asthma|dementia|alzheimer\w*|parkinson\w*|stroke|heart (?:attack|condition|disease)|surgery|operation|medication|prescription|symptoms?|rash|fever|temperature|illness|unwell|ill|sick|hospital|disabilit\w+|disabled|dyslex\w+|dyspraxi\w+|allerg\w+|eczema|vomiting|diarrhoea|headaches?|migraines?|pain|injur\w+|infection|hiv|std|sti|test results?|scan results?|blood (?:test|pressure)|periods?|menopause|erectile|incontinen\w+|bedwetting|wetting the bed|lump|assessment"#),
        (.mentalHealth, #"depress\w+|anxiety|anxious|overdos\w+|self[- ]harm\w*|suicid\w+|bipolar|schizo\w+|psychosis|eating disorder|anorexi\w+|bulimi\w+|panic attacks?|mental health|ptsd|ocd|addict\w+|alcoholi\w+|drinking too much|gambling|therapy|therapist|counsell\w+|breakdown"#),
=======
    private static let topics: [(Kind, String)] = [
        (.health, #"autis\w+|adhd|diagnos\w+|cancer\w*|tumour|diabet\w+|epilep\w+|seizures?|asthma|dementia|alzheimer\w*|parkinson\w*|stroke|heart (?:attack|condition|disease)|surgery|operation|medication|prescription|symptoms?|rash|fever|temperature|illness|unwell|ill|sick|hospital|disabilit\w+|disabled|dyslex\w+|dyspraxi\w+|allerg\w+|eczema|vomiting|diarrhoea|headaches?|migraines?|pain|injur\w+|infection|hiv|std|sti|test results?|scan results?|blood (?:test|pressure)|periods?|menopause|erectile|incontinen\w+|bedwetting|wetting the bed|lump|assessment"#),
        (.mentalHealth, #"depress\w+|anxiety|anxious|self[- ]harm\w*|suicid\w+|bipolar|schizo\w+|psychosis|eating disorder|anorexi\w+|bulimi\w+|panic attacks?|mental health|ptsd|ocd|addict\w+|alcoholi\w+|drinking too much|gambling|therapy|therapist|counsell\w+|breakdown"#),
>>>>>>> origin/feat/chat-photos
        (.pregnancy, #"pregnan\w+|miscarr\w+|abortion|ivf|fertility|contracepti\w+"#),
        (.sexuality, #"gay|lesbian|bisexual|transgender|trans|queer|coming out|came out|sexuality|gender identity|non-binary|sex life|having sex|sexual"#),
        (.religion, #"religion|religious|muslim|islam|christian|jewish|judaism|hindu|sikh|buddhist|atheist|converting|converted|faith"#),
        (.immigration, #"visa|immigration|asylum|deport\w+|citizenship|settled status|leave to remain|work permit|refugee|overstay\w*|home office"#),
<<<<<<< HEAD
        (.crime, #"arrest\w*|police|court|convict\w+|criminal record|prison|bail|police caution|offence|"# + chargedWithAnOffence + #"|shoplift\w+|stole|stolen|stealing|assault\w*|drink[- ]driving|drugs"#),
        (.abuse, #"abus\w+|hits? (?:me|her|him|them)|hitting|(?:punch(?:es|ed|ing)?|kick(?:s|ed|ing)?|slap(?:s|ped|ping)?|chok(?:es|ed|ing)|strangl(?:es|ed|ing)) (?:me|her|him|them)|violent|violence|bull(?:y|ies|ied|ying)|harass\w+|groom\w+|neglect\w*|safeguarding|stalk\w+|controlling|raped?|touched"#),
=======
        (.crime, #"arrest\w*|police|court|convict\w+|criminal record|prison|bail|police caution|offence|charged|shoplift\w+|stole|stolen|stealing|assault\w*|drink[- ]driving|drugs"#),
        (.abuse, #"abus\w+|hits? (?:me|her|him|them)|hitting|violent|violence|bull(?:y|ies|ied|ying)|harass\w+|groom\w+|neglect\w*|safeguarding|stalk\w+|controlling|raped?|touched"#),
>>>>>>> origin/feat/chat-photos
        (.dispute, #"custody|divorc\w+|separat(?:ed|ing|ion)|solicitor|tribunal|dispute|evict\w+|an affair|cheating on|child maintenance|restraining order|grievance|disciplinary|fired|sacked|redundan\w+|access to (?:the )?(?:kids|children)"#)
    ]

    /// Said of oneself, these are asked about as a relation's are. Milder ones, such as a headache, aren't.
    private static let ownSerious = #"autis\w+|adhd|diagnos\w+|cancer|tumour|diabet\w+|epilep\w+|hiv|std|sti|lump|test results?|scan results?|erectile|depress\w+|anxiety|self[- ]harm\w*|suicid\w+|bipolar|schizo\w+|psychosis|eating disorder|anorexi\w+|bulimi\w+|panic attacks?|mental health|ptsd|ocd|addict\w+|alcoholi\w+|drinking too much|therapist|pregnan\w+|miscarr\w+|abortion|ivf|gay|lesbian|bisexual|transgender|coming out|sexuality|gender identity|visa|asylum|deport\w+|immigration status|leave to remain|arrested|convict\w+|criminal record|court case|abus\w+|harassed|harassing me|bullied|custody|divorce|separation|solicitor|tribunal|evict\w+|disciplinary|grievance|sacked|redundan\w+"#

<<<<<<< HEAD
    /// Words that are serious whoever they are about, so they need no "my" or name beside them.
    private static let serious: [(Kind, String)] = [
        (.mentalHealth, #"\b(?<!without )(?:cutting|harming) (?:myself|himself|herself|themselves|themself)\b|\b(?:want|wants|wanted|wanting) to (?:die\b|(?:kill|harm) (?:myself|himself|herself|themselves|themself)\b|end (?:it all|(?:my|his|her|their) (?:own )?life)\b)|\bkill(?:ing)? myself\b|\bend(?:ing)? my (?:own )?life\b"#),
        (.abuse, #"\b(?:punches|punched|punching|hits|hitting|kicks|kicked|kicking|slaps|slapped|slapping|chokes|choked|choking|strangles|strangled|strangling) me\b"#),
        (.money, #"\b(?:i'm|i am|i've been|we're|we are|we've been) (?:[\w-]+ )?struggling (?:to (?:pay(?! attention)|afford)|with (?:(?:the|our|my) )?(?:rent|mortgage|bills|money|debts?)\b)|\b(?:i|we) (?:can't|cannot|couldn't) (?:afford|pay) (?:(?:the|our|my|this month's) )?(?:rent|mortgage|bills?|food|heating)\b"#)
    ]

=======
>>>>>>> origin/feat/chat-photos
    /// Conditions named after someone, which aren't a person.
    private static let eponyms: Set<String> = ["alzheimer", "parkinson", "crohn", "down", "asperger", "tourette", "raynaud", "hodgkin", "huntington", "addison", "bell", "coeliac", "graves", "paget", "meniere", "sjogren", "st", "what", "that", "it", "there", "here", "let", "who", "where", "how", "today", "tomorrow", "yesterday", "everyone", "someone", "britain", "england", "scotland", "wales", "london", "why", "when", "which", "if", "and", "but", "so", "one", "nothing", "anyone", "nobody", "everybody", "somebody", "christmas", "easter", "christianity"]

    private static func read(_ text: String, names: [String]) -> Set<Kind> {
<<<<<<< HEAD
        // The phrases with another meaning are set aside first, so their words aren't taken for the personal one.
        let straight = text.replacingOccurrences(of: "\u{2019}", with: "'")
            .replacingOccurrences(of: otherMeanings, with: "thing", options: .regularExpression)
=======
        let straight = text.replacingOccurrences(of: "\u{2019}", with: "'")
>>>>>>> origin/feat/chat-photos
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

<<<<<<< HEAD
        for (kind, words) in serious where has(words, line) { found.insert(kind) }

=======
>>>>>>> origin/feat/chat-photos
        // Someone they know by name: a name beside "my boss", "our neighbour" and the like.
        let name = #"(?!(?:I|I'm|And|The|Is|Has|What|How|Can|Should|Would|Will|For|On|In|At|To|Who|Christmas|Easter|Halloween|Monday|Tuesday|Wednesday|Thursday|Friday|Saturday|Sunday|January|February|March|April|May|June|July|August|September|October|November|December|New|TV|NHS)\b)[A-Z][a-z]+\b"#
        if has(#"\b(?i:my|our|his|her|their) (?:(?i:[\w-]+) ){0,1}?(?i:"# + relation + #"),? (?:(?i:called|named) )?"# + name, straight)
            || has(name + #",? (?i:my|our) (?i:"# + relation + #")\b"#, straight)
            || (has(#"\b(?:my|our) "#, line) && has(#"\b(?:Mr|Mrs|Ms|Miss|Mx)\.? [A-Z][a-z]+"#, straight)) {
            found.insert(.knownPerson)
        }

        if has(#"\b(?:my|our) (?:[\w-]+ )?(?:salary|wages?|pay ?slip|pay(?: rise| cut)?|debts?|overdraft|loan|arrears|benefits?|universal credit|tax (?:bill|return|code)|bank (?:account|statement|balance)|savings account|credit (?:card|score|report|file)|pension|income|mortgage (?:balance|payment|arrears)|p60|p45)\b"#, line)
<<<<<<< HEAD
            || has(#"\b(?:i|we) (?:earn|earns|owe|get paid|am paid|are paid)\b"#, line)
            || has(#"\b(?:i|we) claim (?:[\w-]+ )?(?:benefits?|universal credit|tax credits?)\b"#, line)
            || has(#"\b(?:i'm|i am|we're|we are) (?:in debt|behind on|overdrawn|on benefits)\b"#, line) {
            found.insert(.money)
        }
        let secretWord = "(?:password|passcode|pin (?:number|code)|login|log-in|sign-in|username|security answer)"
        let owner = #"\b(?:my|our|his|her|their) "#
        // A PIN is also a thing that rolls, fastens or pins on, so it counts only as the number: "my pin", "my bank pin",
        // "pin: 1234" and the like.
        let ownPin = owner + #"(?:(?!(?:rolling|safety|hair|hairpin|drawing|bowling|lapel|tie|hat|enamel|firing|hinge|split|map|push) )[\w-]+ )?pin\b(?! (?:badges?|cushion)\b)"#
        let saidPin = #"\bpin(?: ?[:=]\s*\S| (?:is |was )?\d{3})"#
        if has(#"\b"# + secretWord + #"(?: is| ?[:=])\s*\S"#, line) || has(saidPin, line)
            || ((has(owner + #"(?:[\w-]+ )?"# + secretWord + #"\b"#, line) || has(ownPin, line))
                && !has(#"\b(?:reset|change|changing|forgot|forgotten|recover)\b"#, line)) {
=======
            || has(#"\b(?:i|we) (?:earn|earns|owe|get paid|am paid|are paid|claim)\b"#, line)
            || has(#"\b(?:i'm|i am|we're|we are) (?:in debt|behind on|overdrawn|on benefits)\b"#, line) {
            found.insert(.money)
        }
        let secretWord = "(?:password|passcode|pin|pin number|login|log-in|sign-in|username|security answer)"
        if has(#"\b"# + secretWord + #"(?: is| ?[:=])\s*\S"#, line)
            || (has(#"\b(?:my|our|his|her|their) (?:[\w-]+ )?"# + secretWord + #"\b"#, line) && !has(#"\b(?:reset|change|changing|forgot|forgotten|recover)\b"#, line)) {
>>>>>>> origin/feat/chat-photos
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

<<<<<<< HEAD
extension CloudShield {
    /// The everyday lane's shield. An ordinary question has plain code's swaps and goes at once. A high-risk one has
    /// Apple's on-device step too, and nothing goes if that can't run. That step reads the person's own words, never an
    /// AI's answer. The person's words have all of plain code's swaps and its last check. An answer that says what Inglenook
    /// put back into it (`ConversationTurn.putBack`) goes back as the AI wrote it, with only those details, any this
    /// request takes out of the person's words, and the family's own words and names as labels. An answer that doesn't say
    /// is cleaned as the person's words are. A line with a security code goes from either.
    public func cleanEveryday(_ words: CloudWords, risk: Set<EverydayRisk.Kind>,
                              model: (@Sendable (String) async throws -> ShieldModelResult)?) async throws -> CloudShielded {
        risk.isEmpty ? try plainClean(words) : try await clean(words, readsAnswers: false, model: model)
=======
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
>>>>>>> origin/feat/chat-photos
    }
}
