import Foundation

// Health words in a web search (Michael's decision of 26 Dec 2026). A health word stays only when it
// describes a place or a product: "autism friendly cinema", "coeliac friendly cake", "wheelchair
// accessible". Then the search says nothing of who it is for: no age, no likes, no "for Isla".
// Anywhere else it describes a person, a condition, a medicine or a symptom, and it goes.
// Plain code knows the common words below; Apple's on-device model finds the rest in step 2.

extension SearchShield {
    /// Words after a health word that make it describe a place or a product.
    static let describingWords = ["friendly", "accessible", "aware", "inclusive", "safe", "suitable", "adapted"]

    /// Common conditions, medicines, aids and symptoms. Longer phrases come first when matching.
    static let healthWords: [String] = [
        "autism", "autistic", "asd", "adhd", "asthma", "asthmatic", "eczema", "psoriasis", "epilepsy", "epileptic",
        "diabetes", "diabetic", "type 1 diabetes", "type 2 diabetes", "coeliac", "coeliac disease", "celiac", "dyslexia",
        "dyslexic", "dyspraxia", "dyscalculia", "cerebral palsy", "down syndrome", "down's syndrome", "cystic fibrosis",
        "arthritis", "migraine", "migraines", "anxiety", "depression", "ocd", "ptsd", "dementia", "alzheimer's",
        "alzheimers", "parkinson's", "parkinsons", "cancer", "leukaemia", "crohn's", "colitis", "ibs", "endometriosis",
        "pcos", "menopause", "pregnancy", "pregnant", "hearing loss", "deaf", "deafness", "visual impairment",
        "visually impaired", "hay fever", "hayfever", "nut allergy", "peanut allergy", "food allergy", "allergy",
        "allergies", "allergic", "lactose intolerance", "lactose intolerant", "gluten intolerance", "intolerance",
        "sensory processing disorder", "tourette's", "tourettes", "scoliosis", "spina bifida", "broken arm",
        "broken leg", "broken wrist", "broken ankle", "sprained ankle", "concussion", "ear infection", "chest infection",
        "tonsillitis", "chickenpox", "chicken pox", "measles", "flu", "covid", "norovirus", "conjunctivitis",
        "head lice", "nits", "threadworm", "threadworms", "verruca", "verrucas", "rash", "fever", "cough", "sore throat",
        "headache", "headaches", "insomnia", "bedwetting", "constipation", "diarrhoea", "vomiting", "reflux", "colic",
        "wheelchair", "wheelchair user", "hearing aid", "hearing aids", "speech therapy", "speech and language therapy",
        "physiotherapy", "occupational therapy", "insulin", "inhaler", "inhalers", "epipen", "epi-pen", "epipens",
        "adrenaline pen", "ritalin", "methylphenidate", "melatonin", "antihistamine", "antihistamines", "cetirizine",
        "ibuprofen", "paracetamol", "antibiotics", "amoxicillin", "hydrocortisone", "steroid cream", "emollient",
        "sertraline", "fluoxetine", "metformin", "chemotherapy", "dialysis", "stoma", "catheter"
    ]

    static let healthPattern: String = {
        let phrases = healthWords.sorted { $0.count > $1.count }.map { phrase in
            phrase.split(separator: " ").map { NSRegularExpression.escapedPattern(for: String($0)) }.joined(separator: #"\s+"#)
        }
        // Not "Fever-Tree", unless the hyphen leads to "friendly" and the like; not a charity's name,
        // such as "Cancer Research".
        let describing = describingWords.joined(separator: "|")
        return #"(?<![\p{L}\p{N}-])(?:"# + phrases.joined(separator: "|") + #")(?![\p{L}\p{N}])(?!-(?!(?:"# + describing + #")\b))"#
            + #"(?!\s+(?:Research|Trust|UK|Society|Foundation|Charity|Association|Action|Awareness Week)\b)"#
    }()

    static let describingPattern = #"^[\s-]+(?:"# + describingWords.joined(separator: "|") + #")\b"#

    /// True when the health word ending at `end` is followed by "friendly" and the like.
    static func describesAThing(_ text: String, after end: String.Index) -> Bool {
        text[end...].range(of: describingPattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// The text with health words that describe a person taken out, and whether one that describes
    /// a place or a product stayed, in which case who it is for must go too.
    static func removingHealth(from text: String) -> (text: String, removed: Bool, keptDescribing: Bool) {
        guard let regex = try? NSRegularExpression(pattern: healthPattern, options: [.caseInsensitive]) else { return (text, false, false) }
        var result = text
        var removed = false, kept = false
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            guard let range = Range(match.range, in: text) else { continue }
            if describesAThing(text, after: range.upperBound) {
                kept = true
            } else {
                result.replaceSubrange(range, with: " \(removedMark) ")
                removed = true
            }
        }
        return (result, removed, kept)
    }

    /// True when a health word that describes a person is still in the text, for step 3.
    static func hasPersonalHealth(_ text: String) -> Bool {
        removingHealth(from: text).removed
    }

    /// With a health word kept, the search says nothing of who it is for: people are already the
    /// removed mark, and their "for", their ages and "for my son" go with them.
    static func withoutWhoItsFor(_ text: String) -> String {
        let mark = NSRegularExpression.escapedPattern(for: removedMark)
        var t = text
        let rules: [(String, String)] = [
            (mark + #"'s?"#, removedMark),
            (#"(?i)\b(?:aged?|age:)\s*\d{1,2}\b"#, removedMark),
            (#"(?i)\b(?:a|an|the|my|our)?\s*\d{1,2}[\s-]*(?:year|yr)s?[\s-]*olds?\b"#, removedMark),
            (#"(?i)\b(?:for|with)\s+(?:my|our|the|a)\s+(?:son|daughter|child|children|kids?|boys?|girls?|toddler|baby|husband|wife|partner|mum|dad|mother|father|grandad|grandma|nan|granny|grandson|granddaughter|niece|nephew|brother|sister|friend)\b"#, removedMark),
            (#"(?i)\b(?:for|with|to|from|by)\s+(?="# + mark + ")", ""),
            (mark + #"\s*(?:,|and|or|&)\s*"# + mark, removedMark)
        ]
        for _ in 0..<3 {
            for (pattern, template) in rules {
                t = t.replacingOccurrences(of: pattern, with: template, options: .regularExpression)
            }
        }
        return t
    }
}
