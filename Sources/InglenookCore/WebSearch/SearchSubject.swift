import Foundation

/// What a search or a question is about, by plain code (Michael, 30 Dec 2026). "What's the weather in
/// Thornbury today?" is about Thornbury: every other word says only what kind of question it is. So a
/// search the shield has taken the subject out of is held back rather than sent with a hole in it, and
/// "the cheapest one" is known to be about whatever came before.
public enum SearchSubject {
    /// Words that say how something is asked, not what about.
    static let plain: Set<String> = Set("""
    what whats what's which who whos who's where wheres where's when whens when's why how hows how's is are was were be been am \
    do does did done doing can could will would should shall may might must has have had having got get gets getting give \
    i i'm im i'd i'll i've we we're we'd we'll we've you you're your yours he she it its it's they they're them their theirs his her hers \
    him me my mine our ours us this that that's these those there there's here one ones some any all both each every other others another \
    a an the and or but nor so if then than as of off to too in into on onto at by for from with without about under over above below \
    near nearer nearest nearby close closer closest around round between up down out local locally area place places town \
    not no don't dont doesn't doesnt didn't isn't aren't won't can't cannot just only also still even again else instead \
    please thanks thank ok okay yes yeah well right maybe perhaps really very quite much many more most less least few lot lots bit \
    find look looking search searching show tell know need needs want wants wanted like mind care matter bother bothered fussed let lets let's \
    see check say says said ask asks go going goes come comes came take takes make makes made put use used try tried keep buy buying bought sell sells selling \
    good better best bad worse worst great nice new newest old older oldest big bigger biggest small smaller smallest large larger largest \
    long longer longest short shorter shortest different similar same normal usual usually current currently latest \
    cheap cheaper cheapest dear dearer dearest expensive price prices priced cost costs deal deals offer offers sale sales discount \
    stock available delivery deliver order online review reviews rated rating ratings worth recommended \
    shop shops store stores site sites website websites page pages link links web internet google \
    open opens opening opened close closes closing closed time times hour hours address phone number contact details directions \
    term date dates visiting fee fees size sizes colour colours color colors red blue green yellow black white pink purple grey gray brown navy \
    picture pictures photo photos image images pic pics product products item items thing things stuff something anything everything somewhere anywhere \
    today today's tonight tomorrow tomorrow's yesterday now later soon day days week weeks weekend month months year years morning afternoon evening night \
    monday tuesday wednesday thursday friday saturday sunday january february march april june july august september october november december \
    weather forecast rain raining rainy snow snowing sunny wind windy cold hot warm dry wet temperature degrees umbrella coat outside \
    symptom symptoms sign signs treatment treatments dose doses side effect effects cause causes cure safe \
    son daughter husband wife mum dad mother father brother sister gran grandad nan nana baby toddler boy girl man woman \
    old's year-old two three four five six seven eight nine ten person family someone's
    """.split(whereSeparator: \.isWhitespace).map(String.init)).union(SearchShield.generalWords)

    /// The words that say what the text is about, folded, without "'s".
    static func words(in text: String) -> Set<String> {
        Set(SearchShield.words(in: SearchShield.normalised(text)).map(SearchShield.folded)
            .filter { !plain.contains($0) }
            .map { SearchShield.stripPossessive($0, allowBareS: false).0 }
            .filter { $0.count > 1 && !plain.contains($0) && !$0.allSatisfy(\.isNumber) })
    }

    /// True when the text says what it is about. "Something to do on Sunday" does, in plain words.
    public static func isNamed(in text: String) -> Bool {
        !words(in: text).isEmpty
            || text.range(of: #"(?i)\b(?:some|any)?things?\s+to\s+(?:do|see)\b|\bplaces?\s+to\s+(?:go|eat|stay|visit)\b"#, options: .regularExpression) != nil
    }

    /// True when the shield took out everything the search was about, so what is left would find
    /// something else: "opening times for a primary school".
    static func isLost(from asked: String, to cleaned: String) -> Bool {
        let before = words(in: asked)
        return !before.isEmpty && before.isDisjoint(with: words(in: cleaned))
    }
}
