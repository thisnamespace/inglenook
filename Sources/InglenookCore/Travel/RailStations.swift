import Foundation

/// National Rail's three-letter codes for the busiest stations, so that most ways need none typed. A station that
/// isn't here asks for its code. The answer to a look-up names both stations, and one that names another is never
/// used (`RailBoard.read`), so a wrong code here can't say something about the wrong trains.
public enum RailStations {
    /// The station a person named: by its name, one of its other names, or its code in capitals.
    public static func find(_ said: String) -> RailStation? {
        var text = MealText.oneLine(said)
        if text.count == 3, text == text.uppercased(), let code = RailStation.cleaned(text) {
            return RailStation(name: byCode[code] ?? code, code: code)
        }
        if text.lowercased().hasPrefix("the ") { text.removeFirst(4) }
        if text.lowercased().hasSuffix(" station") { text.removeLast(8) }
        guard let code = byName[key(text)], let name = byCode[code] else { return nil }
        return RailStation(name: name, code: code)
    }

    /// The station with its code if it is known here, or without one. Nil when it isn't a name at all.
    public static func station(_ said: String) -> RailStation? {
        if let known = find(said) { return known }
        var text = MealText.oneLine(said)
        if text.lowercased().hasPrefix("the ") { text.removeFirst(4) }
        if text.lowercased().hasSuffix(" station") { text.removeLast(8) }
        return RailStation(name: text)
    }

    /// "Kings Cross", "King's Cross" and "London Kings Cross" are one.
    static func key(_ name: String) -> String {
        let plain = name.replacingOccurrences(of: "'", with: "").replacingOccurrences(of: "\u{2019}", with: "")
        let words = SameEvent.tidied(plain).split(separator: " ").filter { $0 != "and" }
        let short = words.first == "london" && words.count > 1 ? words.dropFirst() : words[...]
        return short.joined(separator: " ")
    }

    /// True when National Rail's name for a station is the one that was meant.
    static func isSame(_ theirs: String, _ ours: RailStation) -> Bool {
        // Typed as a code alone, so there is no name to hold it to.
        if ours.name == ours.code { return true }
        let first = Set(key(theirs).split(separator: " ")), second = Set(key(ours.name).split(separator: " "))
        guard !first.isEmpty, !second.isEmpty else { return false }
        return first.isSubset(of: second) || second.isSubset(of: first)
    }

    private static let byCode: [String: String] = Dictionary(list.map { ($0.0, $0.1) }, uniquingKeysWith: { first, _ in first })

    private static let byName: [String: String] = {
        var names: [String: String] = [:]
        for (code, name, others) in list {
            for one in [name] + others where names[key(one)] == nil { names[key(one)] = code }
        }
        return names
    }()

    /// Code, name, and what else people call it.
    static let list: [(String, String, [String])] = [
        ("KGX", "Kings Cross", []), ("STP", "St Pancras International", ["St Pancras"]), ("EUS", "Euston", []), ("PAD", "Paddington", []),
        ("MYB", "Marylebone", []), ("LST", "Liverpool Street", []), ("FST", "Fenchurch Street", []), ("LBG", "London Bridge", []),
        ("CHX", "Charing Cross", []), ("CST", "Cannon Street", []), ("VIC", "Victoria", []), ("WAT", "Waterloo", []), ("WAE", "Waterloo East", []),
        ("BFR", "Blackfriars", []), ("CTK", "City Thameslink", []), ("ZFD", "Farringdon", []), ("MOG", "Moorgate", []), ("OLD", "Old Street", []),
        ("CLJ", "Clapham Junction", []), ("ECR", "East Croydon", []), ("SRA", "Stratford", []), ("FPK", "Finsbury Park", []), ("WIM", "Wimbledon", []),
        ("RMD", "Richmond", []), ("EAL", "Ealing Broadway", []), ("LEW", "Lewisham", []), ("BMS", "Bromley South", []), ("SUR", "Surbiton", []),
        ("KNG", "Kingston", []), ("HHY", "Highbury & Islington", []), ("SVS", "Seven Sisters", []), ("TOM", "Tottenham Hale", []),
        ("HRW", "Harrow & Wealdstone", []), ("WFJ", "Watford Junction", []), ("RMF", "Romford", []), ("ABW", "Abbey Wood", []),
        ("ORP", "Orpington", []), ("DFD", "Dartford", []),
        ("MAN", "Manchester Piccadilly", ["Manchester"]), ("MCV", "Manchester Victoria", []), ("MCO", "Manchester Oxford Road", []),
        ("MIA", "Manchester Airport", []), ("LDS", "Leeds", []), ("YRK", "York", []), ("BHM", "Birmingham New Street", ["Birmingham", "New Street"]),
        ("BMO", "Birmingham Moor Street", ["Moor Street"]), ("BSW", "Birmingham Snow Hill", ["Snow Hill"]), ("BHI", "Birmingham International", []),
        ("LIV", "Liverpool Lime Street", ["Liverpool", "Lime Street"]), ("LPY", "Liverpool South Parkway", []), ("SHF", "Sheffield", []),
        ("NCL", "Newcastle", []), ("EDB", "Edinburgh", ["Edinburgh Waverley", "Waverley"]), ("HYM", "Haymarket", []),
        ("GLC", "Glasgow Central", []), ("GLQ", "Glasgow Queen Street", []), ("BRI", "Bristol Temple Meads", ["Bristol", "Temple Meads"]),
        ("BPW", "Bristol Parkway", []), ("CDF", "Cardiff Central", ["Cardiff"]), ("SWA", "Swansea", []), ("NWP", "Newport", ["Newport South Wales"]),
        ("RDG", "Reading", []), ("OXF", "Oxford", []), ("CBG", "Cambridge", []), ("CMB", "Cambridge North", []), ("ELY", "Ely", []),
        ("PBO", "Peterborough", []), ("SVG", "Stevenage", []), ("HIT", "Hitchin", []), ("WGC", "Welwyn Garden City", []), ("HAT", "Hatfield", []),
        ("SAC", "St Albans City", ["St Albans"]), ("LUT", "Luton", []), ("LTN", "Luton Airport Parkway", ["Luton Airport"]), ("BDM", "Bedford", []),
        ("MKC", "Milton Keynes Central", ["Milton Keynes"]), ("NMP", "Northampton", []), ("RUG", "Rugby", []), ("COV", "Coventry", []),
        ("WVH", "Wolverhampton", []), ("CRE", "Crewe", []), ("SOT", "Stoke-on-Trent", ["Stoke"]), ("SPT", "Stockport", []), ("MAC", "Macclesfield", []),
        ("PRE", "Preston", []), ("LAN", "Lancaster", []), ("CAR", "Carlisle", []), ("DAR", "Darlington", []), ("DHM", "Durham", []),
        ("DON", "Doncaster", []), ("WKF", "Wakefield Westgate", ["Wakefield"]), ("HUD", "Huddersfield", []), ("BDI", "Bradford Interchange", []),
        ("BDQ", "Bradford Forster Square", []), ("HFX", "Halifax", []), ("HGT", "Harrogate", []), ("HUL", "Hull", []), ("NOT", "Nottingham", []),
        ("DBY", "Derby", []), ("LEI", "Leicester", []), ("LCN", "Lincoln", []), ("GRA", "Grantham", []), ("NNG", "Newark North Gate", []),
        ("KET", "Kettering", []), ("NRW", "Norwich", []), ("IPS", "Ipswich", []), ("COL", "Colchester", []), ("CHM", "Chelmsford", []),
        ("SNF", "Shenfield", []), ("SOC", "Southend Central", []), ("SOV", "Southend Victoria", []), ("SSD", "Stansted Airport", []),
        ("KLN", "Kings Lynn", []), ("BTN", "Brighton", []), ("GTW", "Gatwick Airport", ["Gatwick"]), ("TBD", "Three Bridges", []),
        ("HHE", "Haywards Heath", []), ("LWS", "Lewes", []), ("EBN", "Eastbourne", []), ("HGS", "Hastings", []),
        ("AFK", "Ashford International", ["Ashford"]), ("CBW", "Canterbury West", []), ("CBE", "Canterbury East", []), ("DVP", "Dover Priory", ["Dover"]),
        ("FKC", "Folkestone Central", ["Folkestone"]), ("TBW", "Tunbridge Wells", []), ("SEV", "Sevenoaks", []), ("TON", "Tonbridge", []),
        ("GLD", "Guildford", []), ("WOK", "Woking", []), ("BSK", "Basingstoke", []), ("WIN", "Winchester", []),
        ("SOU", "Southampton Central", ["Southampton"]), ("SOA", "Southampton Airport Parkway", []), ("BMH", "Bournemouth", []), ("POO", "Poole", []),
        ("PMS", "Portsmouth & Southsea", ["Portsmouth"]), ("PMH", "Portsmouth Harbour", []), ("SAL", "Salisbury", []), ("BTH", "Bath Spa", ["Bath"]),
        ("SWI", "Swindon", []), ("KEM", "Kemble", []), ("CNM", "Cheltenham Spa", ["Cheltenham"]), ("GCR", "Gloucester", []),
        ("WOS", "Worcester Shrub Hill", []), ("WOF", "Worcester Foregate Street", []), ("KID", "Kidderminster", []), ("HFD", "Hereford", []),
        ("SHR", "Shrewsbury", []), ("TAU", "Taunton", []), ("EXD", "Exeter St Davids", ["Exeter"]), ("EXC", "Exeter Central", []),
        ("PLY", "Plymouth", []), ("TRU", "Truro", []), ("PNZ", "Penzance", []), ("CTR", "Chester", []), ("HHD", "Holyhead", []),
        ("WGN", "Wigan North Western", ["Wigan"]), ("WGW", "Wigan Wallgate", []), ("BON", "Bolton", []), ("WBQ", "Warrington Bank Quay", []),
        ("WAC", "Warrington Central", []), ("BPN", "Blackpool North", ["Blackpool"]), ("SLO", "Slough", []), ("MAI", "Maidenhead", []),
        ("TWY", "Twyford", []), ("DID", "Didcot Parkway", ["Didcot"]), ("HWY", "High Wycombe", []), ("BAN", "Banbury", []),
        ("LMS", "Leamington Spa", ["Leamington"]), ("STA", "Stafford", []), ("STG", "Stirling", []), ("PTH", "Perth", []), ("DEE", "Dundee", []),
        ("KDY", "Kirkcaldy", []), ("ABD", "Aberdeen", []), ("INV", "Inverness", [])
    ]
}
