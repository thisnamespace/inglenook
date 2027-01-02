import Foundation

// Health words in a web search (Michael's decision of 26 Dec 2026). A health word stays only when it
// describes a place or a product: "autism friendly cinema", "coeliac friendly cake", "wheelchair
// accessible". Then the search says nothing of who it is for: no age, no likes, no "for Isla".
// Anywhere else it describes a person, a condition, a medicine or a symptom, and it goes.
// One more case stays: a medicine bought in a shop, searched for as a product ("any offers on
// Calpol", "cheapest ibuprofen"), with the same rule about who it is for. A question about a dose
// isn't shopping, so there the medicine goes, unless the person typed or said the search themselves: then a health
// word stays and any name goes (rule 8, agreed 2 Jan 2027).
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
    ] + shopMedicines

    /// Medicines sold in a shop, which stay as the product when the search is shopping for them.
    static let shopMedicines: [String] = [
        "calpol", "calprofen", "nurofen", "piriton", "piriteze", "clarityn", "benadryl", "sudocrem", "gaviscon",
        "lemsip", "strepsils", "bonjela", "infacol", "dentinox", "anbesol", "e45", "oilatum", "vicks", "olbas",
        "sudafed", "rennie", "imodium", "dioralyte", "savlon", "germolene", "anthisan", "beconase", "otrivine",
        "canesten"
    ]

    /// Generic medicines in `healthWords` that are also sold in a shop.
    static let shopGenerics: Set<String> = [
        "ibuprofen", "paracetamol", "antihistamine", "antihistamines", "cetirizine", "hydrocortisone", "emollient"
    ]

    /// Words that make a search shopping for a product.
    static let shoppingPattern = #"(?i)\b(?:deals?|offers?|sale|buy|buying|prices?|cheapest|cheap|cheaper|in stock|stock|delivery|deliver|shop|shops|pharmacy|chemist|order|multipack|multi-pack|discount|voucher|bulk|pack of|where can i get)\b"#

    /// Words that make it a question about taking a medicine, which is never shopping.
    static let dosePattern = #"(?i)\b(?:dose|doses|dosage|dosing|mg|ml|how much (?:to|should|can|do)|how many|how often|give (?:him|her|them|my|our|a|an)|safe (?:to|for)|side effects?|interact(?:s|ion|ions)?|overdose|take with|every \d+ hours?)\b"#

    /// True when this word is a medicine sold in a shop and the search is shopping for it.
    static func isShopMedicine(_ word: String, in text: String) -> Bool {
        let name = folded(word.trimmingCharacters(in: .whitespacesAndNewlines))
        guard shopMedicines.contains(name) || shopGenerics.contains(name) else { return false }
        return text.range(of: shoppingPattern, options: .regularExpression) != nil
            && text.range(of: dosePattern, options: .regularExpression) == nil
    }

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
    private static let healthRegex = try? NSRegularExpression(pattern: healthPattern, options: [.caseInsensitive])

    static func removingHealth(from text: String) -> (text: String, removed: Bool, keptDescribing: Bool) {
        guard let regex = healthRegex else { return (text, false, false) }
        var result = text
        var removed = false, kept = false
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            guard let range = Range(match.range, in: text) else { continue }
            if describesAThing(text, after: range.upperBound) || isShopMedicine(String(text[range]), in: text) {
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

    /// In a search the person typed or said, a health word stays once nobody is named with it (rule 8, agreed 2 Jan 2027):
    /// "Calpol dose for Isla, 3 years old" goes as "Calpol dose, 3 years old". Only the name goes, and the "for" before it.
    static func withoutNames(_ text: String) -> String {
        let mark = NSRegularExpression.escapedPattern(for: removedMark)
        var t = text
        for (pattern, template) in [(mark + #"'s?"#, removedMark), (#"(?i)\b(?:for|with|to|from|by|does|has|is)\s+(?="# + mark + ")", ""),
                                    (mark + #"\s*(?:,|and|or|&)\s*"# + mark, removedMark)] {
            t = t.replacingOccurrences(of: pattern, with: template, options: .regularExpression)
        }
        return t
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
