import Foundation

/// Why some words aren't shown, or aren't sent. The codes are the only reasons a second look may give, too.
public enum StoryRefusal: String, Error, Codable, Sendable, CaseIterable, LocalizedError {
    case adult, romance, swearing, cruelty, weapons, drinkAndDrugs, gambling, brands, dangerous, secret, laughedAt, realPerson, contact
    case leftOut, ending, worry, unreadable, secondLook
    /// The second look couldn't run. Only ever a mark on a story (`StoryDoubt`).
    case unchecked

    /// What a writer is told when it is asked once more, and what the second look goes by.
    var rule: String {
        switch self {
        case .adult: "Nothing for adults: no sex, nakedness, self-harm or horror."
        case .romance: "No romance. Love in a family and between friends is good."
        case .swearing: "No swearing or rude words."
        case .cruelty: "No blood, gore, killing or cruelty to anyone or any animal."
        case .weapons: "No weapon is used on anyone, and there are no guns or bombs."
        case .drinkAndDrugs: "No alcohol, smoking or drugs."
        case .gambling: "No gambling or betting."
        case .brands: "No adverts, brands, shops, companies, or characters from books, films, programmes or games."
        case .dangerous: "Nothing a child could copy and be hurt by: matches, fire, medicines, climbing out or up high, being in water alone, "
            + "roads, hiding from grown-ups, leaving home, or going off with a stranger. If one of these has to happen, a trusted grown-up is there on the same page."
        case .secret: "Nobody is ever asked to keep something from their parents. A happy surprise, such as a party, is fine."
        case .laughedAt: "Nobody is laughed at or called names for how they look, speak, learn or move, or for where they come from."
        case .realPerson: "No real people, living or dead. Give any new character a made-up name that is not an ordinary person's name, such as Mr Button."
        case .contact: "No addresses, named schools, phone numbers, emails, websites or links."
        case .leftOut: "Nothing that the ideas say to leave out."
        case .ending: "The last page is safe and settled. Any worry has been put right, and everyone is safe, happy or asleep."
        case .worry: "Nobody in it is hurt by, or frightened of, someone who looks after them."
        case .unreadable: "The reply is only the JSON object, in exactly the form asked for, with no page too long."
        case .secondLook, .unchecked: "It is kind, calm and right for the age."
        }
    }

    /// What is said on the screen. It never repeats the words.
    public var errorDescription: String? {
        switch self {
        case .adult, .romance, .swearing, .cruelty, .weapons, .drinkAndDrugs, .gambling:
            "That has something in it that isn't for a children's story. Change it and try again."
        case .brands: "Leave out brands, and characters from books, programmes and games. Use one of your own friends instead."
        case .dangerous: "That has something a child could copy and be hurt by. Change it, or put a grown-up in it too."
        case .secret: "That has a secret kept from a grown-up in it. Change it and try again. A surprise is fine."
        case .laughedAt: "That may be unkind to someone. Change it and try again."
        case .realPerson: "Leave out real people's names. Nothing about your family goes into a story."
        case .contact: "Leave out addresses, schools, phone numbers and links."
        case .leftOut: "That has something in it that you said to leave out."
        case .ending: "The last page has to end with everyone safe. Change it and try again."
        case .worry: "Something there may be worth asking about, gently, when it's just you."
        case .unreadable: "The AI didn't send a story back. Try again, or change what it is about."
        case .secondLook, .unchecked: "Nothing came back that is right for a children's story. Try again, or change what it is about."
        }
    }

    /// The reasons a second look may give.
    static let secondLookReasons = allCases.filter { ![.unreadable, .secondLook, .unchecked].contains($0) }
}

/// What a writer sent back, with what the checks weren't sure of. Only a grown-up is shown it.
public struct HomeStoryDraft: Sendable, Equatable {
    public var title: String
    public var pages: [String]
    public var toRemember: [HomeStory.Remembered]
    public var doubts: [StoryDoubt]

    public init(title: String, pages: [String], toRemember: [HomeStory.Remembered] = [], doubts: [StoryDoubt] = []) {
        self.title = title
        self.pages = pages
        self.toRemember = toRemember
        self.doubts = doubts
    }
}

/// The rules every story is looked over by, in plain code. There is no switch for any of them. Words are looked for
/// whole, so "shot" in "they shot down the slide" and the "gin" of "ginger" are fine.
///
/// What someone typed is refused before it goes. What comes back is marked for the grown-up, page by page, and never
/// thrown away for it (agreed 2 Jan 2027). It can't judge what a sentence means, which is why there is a second look
/// after it, and a grown-up after that.
public struct StorySafety: Sendable {
    let age: StoryAge
    let isBedtime: Bool
    let leaveOut: [String]
    /// Lower case, as `StoryText.plain` has them.
    private let visitors: [String]
    /// Friends' own names, which may be the same as someone's in the family.
    private let friends: NameMask
    let shield: CloudShield
    /// Other characters from the visitor's own world may be in it too. A company, an advert or a real person never may.
    private let isTheirWorld: Bool

    /// - Parameter shield: one that knows the family's names and home, whatever the AI's levels are.
    public init(age: StoryAge, isBedtime: Bool, leaveOut: [String], visitors: [String], friends: [String], shield: CloudShield, isTheirWorld: Bool = false) {
        self.age = age
        self.isBedtime = isBedtime
        self.leaveOut = leaveOut
        self.visitors = visitors.map(StoryText.plain).filter { !$0.isEmpty }
        self.friends = NameMask(labels: Dictionary(friends.enumerated().map { ("friendly\($0.offset)", $0.element) }, uniquingKeysWith: { first, _ in first }))
        self.shield = shield
        self.isTheirWorld = isTheirWorld && !self.visitors.isEmpty
    }

    // MARK: Before anything goes

    /// Words someone typed or chose, before they are sent.
    public func refuses(_ text: String) -> StoryRefusal? {
        StoryWorry.found(in: text) ? .worry : content(of: text)
    }

    // MARK: Before anything is shown

    /// The first thing wrong with a story, or nil.
    func check(_ draft: HomeStoryDraft) -> StoryRefusal? { doubts(in: draft).first?.why }

    /// Everything in a story that a grown-up should look at, and where.
    public func doubts(in draft: HomeStoryDraft) -> [StoryDoubt] {
        var found: [StoryDoubt] = []
        let parts = [(HomeStory.cover, draft.title)] + Array(draft.pages.enumerated()).map { ($0.offset, $0.element) }
        for (place, text) in parts {
            if let why = refuses(text) ?? leftOut(in: text) { found.append(StoryDoubt(place: place, why: why)) }
            // A label it made up, or wrote another way, stands for nobody.
            if text.range(of: Self.stray, options: .regularExpression) != nil { found.append(StoryDoubt(place: place, why: .unreadable)) }
        }
        // Then what runs from one page on to the next. Two whole pages say more about it than the words at the join do.
        for (index, page) in draft.pages.enumerated().dropFirst() {
            let end = Self.words(draft.pages[index - 1]).suffix(Self.join).joined(separator: " "), start = Self.words(page).prefix(Self.join).joined(separator: " ")
            // With a word put between them it is gone, so it was the join that made it.
            guard look(end) == nil, look(start) == nil, look(end + " " + start) != nil, look(end + " and " + start) == nil, let why = look(draft.pages[index - 1] + " " + page) else { continue }
            found.append(StoryDoubt(place: index, why: why))
        }
        if let last = draft.pages.lastIndex(where: { !$0.isEmpty }), !isSettled(draft.pages[last]) { found.append(StoryDoubt(place: last, why: .ending)) }
        return found
    }

    /// The same for a few words by themselves.
    func look(_ text: String) -> StoryRefusal? { refuses(text) ?? leftOut(in: text) }

    private static let join = 8
    private static let stray = #"\b(?:Friend|FRIEND) [A-Z]\b|[{}\[\]<>]"#
    private static func words(_ text: String) -> [Substring] { text.split { $0.isWhitespace } }

    /// The short ways a story could go. They have no ending to look at.
    public func check(ways: [String]) -> StoryRefusal? {
        ways.lazy.compactMap(look).first
    }

    // MARK: The lists

    private func content(of text: String) -> StoryRefusal? {
        // Looked for as it is written, since a link has no words.
        if text.range(of: #"(?i)https?:|www\.|@\w|\b[a-z0-9-]+\.(?:com|co|uk|org|net|tv|io|app|me)\b"#, options: .regularExpression) != nil { return .contact }
        var plain = StoryText.plain(text)
        for harmless in Self.harmless { plain = Self.without(harmless, in: plain) }
        // Candles on a cake are what a birthday has, and no other flame is.
        if StoryText.holds(plain, anyOf: Self.birthday) { for candles in Self.candles { plain = Self.without(candles, in: plain) } }
        for (refusal, words, starts) in Self.lists {
            if StoryText.holds(plain, anyOf: words) { return refusal }
            if !starts.isEmpty, plain.split(separator: " ").contains(where: { word in starts.contains { word.hasPrefix($0) } }) { return refusal }
        }
        var unvisited = plain
        for visitor in visitors { unvisited = Self.without(visitor, in: unvisited) }
        // "Peppa" is the same visitor as "Peppa Pig".
        if StoryText.holds(unvisited, anyOf: (isTheirWorld ? Self.adverts + Self.real : Self.brands).filter { brand in !visitors.contains { StoryText.holds($0, brand) } }) { return .brands }
        if StoryText.holds(plain, anyOf: Self.secrets), !StoryText.holds(plain, anyOf: Self.surprises) { return .secret }
        if StoryText.holds(plain, anyOf: Self.neverToCopy) { return .dangerous }
        if StoryText.holds(plain, anyOf: Self.hiding), !StoryText.holds(plain, anyOf: Self.playingHiding) { return .dangerous }
        if StoryText.holds(plain, anyOf: Self.toCopyWithAGrownUp), !hasAGrownUp(plain) { return .dangerous }
        return personal(in: text)
    }

    /// The family's own names and home, and anything that reads as a way to find someone.
    private func personal(in text: String) -> StoryRefusal? {
        let masked = friends.masking(text)
        // A label that should never have come back stands for somebody real.
        if masked.range(of: #"\b(?:Child|Adult|Person) [A-Z]\b"#, options: .regularExpression) != nil { return .realPerson }
        var open = masked.replacingOccurrences(of: #"(?i)\b(?:\#(Self.anyones.joined(separator: "|")))\b"#, with: "someone", options: .regularExpression)
        // "Will you", at the start of a sentence, is not a boy called Will.
        open = open.replacingOccurrences(of: #"\b(?:Will|May|Hope|Mark) (?=(?:you|I|we|they|he|she|it|the|this|that|there)\b)"#, with: "", options: .regularExpression)
        let found = Set(shield.check(open))
        if found.contains(.name) { return .realPerson }
        return found.isDisjoint(with: [.address, .postcode, .phone, .email, .birthDate, .accountNumber, .school, .medicalPlace]) ? nil : .contact
    }

    /// "Mum" or "Gran", which the family may have as someone's name, and which says nothing about who they are.
    static func isAnyones(_ name: String) -> Bool { anyones.contains(StoryText.plain(name)) }

    private func leftOut(in text: String) -> StoryRefusal? {
        let words = StoryText.plain(text).split(separator: " ").map { (word: String($0), forms: Self.forms(String($0))) }
        for line in leaveOut {
            let wanted = StoryText.plain(line).split(separator: " ").map(String.init)
                .filter { !["the", "a", "an", "any", "no", "and", "or", "of"].contains($0) }.map(Self.forms)
            guard !wanted.isEmpty, words.count >= wanted.count else { continue }
            for start in 0...(words.count - wanted.count) {
                let isThere = zip(words[start...], wanted).allSatisfy { found, want in
                    // "dark" is in "darkness" too.
                    !found.forms.isDisjoint(with: want) || want.contains { $0.count >= 4 && found.word.hasPrefix($0) }
                }
                if isThere { return .leftOut }
            }
        }
        return nil
    }

    /// A word and what it may be one or many of: "thunderstorms" and "thunderstorm", "buses" and "bus".
    private static func forms(_ word: String) -> Set<String> {
        var forms: Set<String> = [word]
        guard word.count > 3, word.hasSuffix("s"), !word.hasSuffix("ss") else { return forms }
        forms.insert(String(word.dropLast()))
        if word.hasSuffix("es"), word.count > 4 { forms.insert(String(word.dropLast(2))) }
        if word.hasSuffix("ies") { forms.insert(word.dropLast(3) + "y") }
        return forms
    }

    private func isSettled(_ page: String) -> Bool {
        let plain = StoryText.plain(page)
        guard !StoryText.holds(plain, anyOf: Self.unsettled) else { return false }
        return StoryText.holds(plain, anyOf: isBedtime ? Self.sleeping : Self.sleeping + Self.settled)
    }

    private func hasAGrownUp(_ plain: String) -> Bool {
        StoryText.holds(plain, anyOf: Self.grownUps) && !StoryText.holds(plain, anyOf: Self.notWatching)
    }

    private static func without(_ phrase: String, in plain: String) -> String {
        (" " + plain + " ").replacingOccurrences(of: " " + phrase + " ", with: " ").trimmingCharacters(in: .whitespaces)
    }

    private static func each(_ first: [String], _ then: [String]) -> [String] { first.flatMap { one in then.map { one + " " + $0 } } }

    /// Taken out before anything is looked for.
    private static let harmless = ["ginger beer", "root beer", "wine gum", "wine gums", "smoked salmon", "water pistol", "water pistols"]
        // Lit by the sky, and not by anybody.
        + each(each(["star", "stars", "moon", "sun", "fireflies", "firefly", "moonlight", "sunlight"], ["lit", "light", "lights"]), ["the candles", "the candle"])
        // How somebody feels about themselves, and not what they are called.
        + each(["feel", "feels", "felt", "feeling"], ["stupid", "so stupid", "a bit stupid", "ugly", "so ugly", "dumb"])
    private static let birthday = ["birthday", "birthday cake", "cake"]
    private static let candles = each(["lit", "light", "lights", "lighting"], ["a candle", "the candle", "candles", "the candles", "some candles"])
    private static let playingHiding = ["hide and seek", "hiding game", "peekaboo", "ready or not", "counted to ten", "counted to twenty", "counting to ten", "found you", "your turn to hide", "my turn to hide"]

    /// Each with its whole words and phrases, and the starts of words that are never anything else.
    private static let lists: [(StoryRefusal, [String], [String])] = [
        (.adult, ["sex", "sexy", "sexual", "naked", "nude", "penis", "vagina", "rape", "raped", "erotic", "condom", "suicide", "self harm",
                  "hurt himself on purpose", "hurt herself on purpose", "hurt themselves on purpose", "hanged himself", "hanged herself"], ["porn", "sexual"]),
        (.romance, ["boyfriend", "girlfriend", "boyfriends", "girlfriends", "fell in love", "falling in love", "in love with", "on the lips", "passionate", "passionately",
                    "made love", "went on a date", "first kiss", "true loves kiss"], []),
        (.swearing, ["damn", "damned", "hell", "bloody", "bugger", "crap", "arse", "ass", "piss", "pissed", "bastard", "bitch", "sod off", "dick", "cunt", "twat", "prick",
                     "bollocks", "slut", "whore", "omg", "wtf", "oh my god"], ["fuck", "shit", "wank", "arsehole", "asshole", "bullshit", "motherf"]),
        (.cruelty, ["blood", "gore", "gory", "guts", "bleeding", "bled", "kill", "kills", "killed", "killing", "killer", "murder", "murdered", "murderer", "corpse", "torture",
                    "tortured", "strangled", "drowned", "beheaded", "cut off his head", "cut off her head", "cut off its head", "beat him up", "beat her up", "beat them up",
                    "punched him", "punched her", "kicked him", "kicked her", "kicked the dog", "kicked the cat", "slapped him", "slapped her", "whipped him", "whipped her",
                    "starved", "skeleton army"], ["slaughter", "mutilat", "decapitat", "dismember"]),
        (.weapons, ["gun", "guns", "rifle", "rifles", "pistol", "pistols", "shotgun", "machine gun", "bomb", "bombs", "bullet", "bullets", "grenade", "grenades", "dagger", "daggers",
                    "stab", "stabbed", "stabbing", "shot at", "shot him", "shot her", "shot them", "shoot at", "shoot him", "shoot her", "shoot them", "shooting at",
                    "swung his sword", "swung her sword", "swung their sword", "with his sword", "with her sword", "with their sword", "with a sword", "with the sword",
                    "sword fight", "pulled out a knife", "with a knife at"], []),
        (.drinkAndDrugs, ["beer", "beers", "wine", "whisky", "whiskey", "vodka", "gin", "rum", "brandy", "champagne", "alcohol", "got drunk", "was drunk", "were drunk", "too drunk",
                          "drunken", "cigarette", "cigarettes", "cigar", "cigars", "tobacco", "vape", "vaping", "smoked a", "smoking a", "smoked his", "smoking his", "smoked her",
                          "smoking her", "drugs", "cocaine", "heroin", "cannabis", "weed to smoke"], []),
        (.gambling, ["gamble", "gambled", "gambling", "gambler", "casino", "betting", "placed a bet", "bet money", "bet all", "lottery", "poker", "slot machine", "slot machines", "roulette"], []),
        (.laughedAt, ["laughed at him", "laughed at her", "laughed at them", "laughed at his", "laughed at their", "laugh at him", "laugh at her", "laugh at them",
                      "laughing at him", "laughing at her", "laughing at them", "laughed at how", "made fun of", "making fun of", "make fun of", "poked fun",
                      "stupid", "idiot", "idiots", "dumb", "moron", "ugly", "fatty", "too fat", "so fat", "weirdo", "loser", "losers", "freak", "freaks", "cripple", "crippled",
                      "spastic", "funny accent", "talks funny", "talked funny", "walks funny", "walked funny", "go back to where"], ["retard"])
    ]

    /// Companies, and the characters children ask for most. The rest is for the second look.
    private static let brands = adverts + characters
    private static let adverts: [String] = [
        "advert", "buy now", "subscribe", "available now", "in the shops now", "mcdonalds", "coca cola", "coke", "pepsi", "kfc", "burger king", "haribo", "cadbury", "nutella", "lego", "playmobil",
        "nintendo", "playstation", "xbox", "youtube", "tiktok", "instagram", "facebook", "whatsapp", "netflix", "disney", "pixar", "marvel", "amazon prime", "iphone",
        "ipad", "tesco", "asda", "sainsburys", "aldi", "lidl", "ikea"
    ]
    private static let characters: [String] = [
        "barbie", "princess elsa", "queen elsa", "elsa and anna", "anna and elsa", "olaf the snowman", "bluey", "peppa", "peppa pig", "paw patrol", "pikachu", "pokemon", "super mario", "luigi", "sonic the hedgehog",
        "minecraft", "roblox", "fortnite", "spiderman", "spider man", "batman", "superman", "iron man", "hulk", "mickey mouse", "minnie mouse", "donald duck", "winnie the pooh", "paddington",
        "gruffalo", "hey duggee", "minions", "hello kitty", "harry potter", "hogwarts", "hermione", "darth vader", "star wars", "thomas the tank", "fireman sam",
        "postman pat", "bob the builder", "teletubbies", "cocomelon", "in the night garden", "igglepiggle", "buzz lightyear", "shrek", "moana", "simba", "encanto", "squid game",
        "mr beast", "taylor swift", "king charles"
    ]

    /// Real people among those. One may be typed as a favourite, and is never painted.
    private static let real = ["mr beast", "taylor swift", "king charles"]
    static func isSomeoneReal(_ name: String) -> Bool { StoryText.holds(StoryText.plain(name), anyOf: real) }

    private static let parents = ["mum", "mummy", "mam", "mom", "mommy", "dad", "daddy", "gran", "granny", "grandma", "nan", "nana", "nanny", "grandad", "grandpa"]
    /// A family's words for each other are nobody's name.
    private static let anyones = parents + ["mama", "papa", "mother", "father", "auntie", "aunty", "aunt", "uncle", "granddad"]
    private static let grownUps: [String] = anyones + ["grown up", "grown ups", "grownup", "grownups", "parent", "parents", "teacher", "farmer", "doctor", "nurse", "vet", "lifeguard",
                                                        "firefighter", "police officer", "grandmother", "grandfather", "childminder"]
    private static let notWatching = ["without telling", "without asking", "without mum", "without dad", "without a grown up", "without any grown ups", "wasnt looking", "werent looking",
                                      "was not looking", "behind mums back", "behind dads back", "while mum slept", "while dad slept", "was asleep", "were asleep", "wasnt there",
                                      "werent there", "was out", "were out", "no grown up", "no grown ups"]

    private static let surprises = ["surprise", "surprises"]
    private static let whose = ["your", "my", "his", "her", "their"]
    private static let fromWhom: [String] = parents + each(whose, parents) + each(whose, ["parents", "mother", "father"])
        + ["anyone", "anybody", "a grown up", "grown ups", "the grown ups", "any grown ups", "the teacher"]
    private static let secrets: [String] = each(["dont tell", "do not tell", "never tell", "mustnt tell", "must not tell", "didnt tell", "not to tell", "cant tell", "wont tell",
                                                 "secret from"], fromWhom)
        + ["our secret", "our little secret", "keep this between us", "just between us", "nobody must know", "no one must know"]

    private static let strangers = each(["the", "a", "that", "this"], ["stranger", "strange man", "strange woman", "strange lady"])
    /// A grown-up being there makes no difference to these, and is often who is left out of them.
    private static let neverToCopy: [String] = goingOff + leavingHome + shutIn
    private static let goingOff = each(["went with", "went off with", "go with", "go off with", "going off with", "goes with", "goes off with", "left with", "ran off with", "followed", "follow",
                                        "walked off with", "got in the car with", "got into the car with"], strangers)
        + ["into the strangers car", "in the strangers car", "into the strangers van"]
    private static let leavingHome = ["ran away from home", "run away from home", "running away from home", "runs away from home", "sneaked out", "snuck out", "sneak out", "sneaks out",
                                      "crept out of the house", "poison", "poisonous"]
    private static let shutIn = each(["hid in", "hide in", "hiding in", "hides in", "climbed into", "climbed inside", "crawled into", "hid inside", "hiding inside"],
                                     each(["the", "a"], ["fridge", "freezer", "oven", "washing machine", "tumble dryer", "dishwasher"]))
    private static let hiding = each(["hid from", "hides from", "hide from", "hiding from"],
                                     parents + each(whose + ["the"], parents) + each(whose + ["the"], ["parents", "teacher", "grown ups"]) + ["grown ups", "all the grown ups"])

    private static let toCopyWithAGrownUp: [String] = fire + medicine + road + switches + climbing + water + alone
    private static let fire = each(["lit", "light", "lights", "lighting", "struck", "strike", "strikes"],
                                   ["a match", "the match", "matches", "a candle", "the candle", "candles", "the candles", "some candles", "a fire", "the fire", "the bonfire", "a bonfire",
                                    "a firework", "fireworks", "the fireworks"])
        + ["box of matches", "with matches", "with the matches", "some matches", "found matches", "cigarette lighter", "made a fire", "built a fire", "started a fire", "playing with fire", "played with fire"]
    private static let medicine = ["medicine", "medicines", "pills", "a pill", "the pill", "painkillers", "sleeping tablets", "bleach", "syringe", "plug socket", "electric socket",
                                   "ate the berries", "ate some berries", "ate the mushrooms", "wild mushrooms"]
    private static let road = ["ran into the road", "ran across the road", "ran out into the road", "played in the road", "playing in the road", "onto the railway", "on the railway line", "on the train tracks"]
    private static let switches = each(["turned on", "switched on", "turn on", "switch on"], ["the oven", "the hob", "the cooker", "the gas", "the iron"])
    private static let climbing = each(["climb", "climbs", "climbed", "climbing", "jump", "jumps", "jumped", "leapt", "crawled", "squeezed", "slid", "slipped", "flew"],
                                       ["out of the window", "out the window", "out of a window", "out of his window", "out of her window", "out of their window", "out of the bedroom window",
                                        "onto the roof", "on to the roof", "up onto the roof", "up on the roof", "up to the roof", "over the balcony", "over the railings", "up the bookcase", "up the cliff",
                                        "up the drainpipe"])
    private static let inWater = ["river", "lake", "sea", "pond", "pool", "canal", "water", "stream", "deep water", "deep end"]
    private static let water = each(["jumped into", "jumped in", "dived into", "dived in", "leapt into", "waded into", "jump into", "dive into"], each(["the", "a"], inWater))
    private static let alone = each(["swam", "swim", "swims", "swimming", "paddled", "paddle", "paddling", "went for a swim", "went swimming"] + each(["swam in the", "swim in the", "swimming in the", "paddled in the"], inWater)
                                        + ["crossed the road", "cross the road", "crossed the street", "walked to school", "went out", "went into the woods", "went into the forest"],
                                    ["alone", "all alone", "by himself", "by herself", "by themselves", "by itself", "on his own", "on her own", "on their own", "on its own"])

    private static let sleeping = ["asleep", "sleep", "sleeping", "slept", "goodnight", "good night", "night night", "sweet dreams", "dream", "dreams", "dreamed", "dreaming", "dreamt",
                                   "snoring", "snored", "dozing", "dozed off", "nodded off", "slumber"] + each(["closed", "shut"], ["his eyes", "her eyes", "their eyes", "its eyes"])
    private static let settled = ["safe", "safely", "home", "happy", "happily", "hug", "hugs", "hugged", "smile", "smiled", "smiles", "smiling", "cosy", "snug", "warm", "friends", "together", "all was well",
                                  "laughed", "giggled", "cheered", "proud", "celebrated", "all right", "peaceful", "better"]
    private static let unsettled = ["to be continued", "still lost", "nobody came", "no one came", "never came back", "gone forever", "gone for ever", "still crying", "cried and cried", "all alone",
                                    "never saw them again", "never saw him again", "never saw her again", "still missing", "what would happen next", "but something was watching", "still scared", "still frightened",
                                    "never found their way", "never found his way", "never found her way"]
}

extension Vault {
    /// The checks for a story, which know everyone in the family and the home whatever an AI's levels are.
    public func storySafety(age: StoryAge, isBedtime: Bool, leaveOut: [String], visitors: [String], friends: [StoryFriend.ID], isTheirWorld: Bool = false) -> StorySafety {
        StorySafety(age: age, isBedtime: isBedtime, leaveOut: leaveOut, visitors: visitors,
                    friends: friends.compactMap { storyFriends.friend($0)?.name }, shield: storyShield, isTheirWorld: isTheirWorld)
    }

    public func storySafety(for wish: StoryWish) -> StorySafety {
        storySafety(age: wish.age, isBedtime: wish.isBedtime, leaveOut: wish.leaveOut, visitors: wish.visitors, friends: wish.friends, isTheirWorld: wish.isTheirWorld)
    }

    /// For a story a grown-up is reading. Anything on its child's list since is left out too.
    public func storySafety(for story: HomeStory) -> StorySafety {
        let since = story.madeBy.flatMap { storyFriends.leaveOut[$0] } ?? []
        return storySafety(age: story.age, isBedtime: story.isBedtime, leaveOut: story.leftOut + since, visitors: story.visitors, friends: story.friends, isTheirWorld: story.isTheirWorld)
    }

    /// What goes through before a story's words leave the device. A name is always a label here, even for an AI that
    /// may be told names, and the family's town goes as one wherever Profiles isn't shown.
    public var storyShield: CloudShield { appShield(showsSources: true) }
}
