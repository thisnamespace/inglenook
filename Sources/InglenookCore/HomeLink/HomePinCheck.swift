import Foundation

// What is pointed out before a picture goes up where anyone in the room can see it. Plain code on this phone: Vision finds
// faces, codes and words, and this says what they may mean. It points out and never decides, since only the person knows
// whose face it is. A picture with nothing pointed out isn't promised to be fine, and nothing says that it is.

/// What was found in the very bytes that would go. Nil means that check failed, which isn't the same as finding nothing.
public struct HomePinFindings: Sendable, Equatable {
    /// Which picture was checked.
    public var picture: HomePinPicture.ID
    public var faces: Int?
    /// What each QR code or barcode says.
    public var codes: [String]?
    /// The words on it, a line for each.
    public var text: String?

    public init(picture: HomePinPicture.ID, faces: Int? = nil, codes: [String]? = nil, text: String? = nil) {
        self.picture = picture
        self.faces = faces
        self.codes = codes
        self.text = text
    }
}

public enum HomePinWarning: Sendable, Hashable {
    /// One of the checks couldn't run.
    case notChecked
    case faces(Int)
    case password, phone, address, away

    public var words: String {
        switch self {
        case .notChecked: "Inglenook couldn't check all of this picture, so look it over yourself."
        case .faces(let count):
            count == 1 ? "There's a face in it. If it's a child from another family, ask their grown-up first."
                : "There are \(count) faces in it. If any is a child from another family, ask their grown-up first."
        case .password: "It may show a password, a door code or a Wi-Fi key."
        case .phone: "There's a phone number on it."
        case .address: "There's an address on it."
        case .away: "It may say when you're away."
        }
    }
}

public enum HomePinCheck {
    private static let secrets = "\\b(pass ?(?:word|code|phrase)s?|network (?:key|name)|security key|wi-? ?fi (?:key|code|pass)|ssid|wpa ?[23]?"
        + "|(?:door|gate|alarm|entry|key ?safe|lock ?box) (?:code|pin|number)|pin(?: (?:code|number|is))? ?[:=]? ?\\d{4,8})\\b"
    /// A trip the school makes isn't the family being away.
    private static let notAway = "\\b(school|class|nursery|day|field|coach|museum|zoo|theatre|swimming|cubs?|brownies?|year \\d{1,2}) trips?\\b|\\bstay in touch\\b"
    /// Said of going away, beside the words the week's events are left out by (`HomeLinkTrips`).
    private static let flying = "\\b(flights?|flying (?:to|from|home)|villa|cruise|abroad|eurostar)\\b"

    /// What to point out, the most telling first. Findings for another picture, such as the one before a crop, count for nothing.
    public static func warnings(_ findings: HomePinFindings?, for picture: HomePinPicture) -> [HomePinWarning] {
        guard let findings, findings.picture == picture.id else { return [.notChecked] }
        let text = findings.text ?? "", lines = text.split(whereSeparator: \.isNewline).map(String.init)
        var warnings: [HomePinWarning] = []
        if let faces = findings.faces, faces > 0 { warnings.append(.faces(faces)) }
        let wifi = (findings.codes ?? []).contains { $0.uppercased().hasPrefix("WIFI:") }
        if wifi || CaptureReader.match(secrets, in: text) != nil || SecurityCodes.screen(text).leftOut > 0 { warnings.append(.password) }
        if holds([.phone], in: lines) { warnings.append(.phone) }
        if holds([.address, .postcode], in: lines) { warnings.append(.address) }
        if lines.contains(where: saysAway) { warnings.append(.away) }
        if findings.faces == nil || findings.codes == nil || findings.text == nil { warnings.append(.notChecked) }
        return warnings
    }

    /// The same patterns the shield takes contact details out by (`CloudShield`).
    private static func holds(_ kinds: Set<ShieldDetail>, in lines: [String]) -> Bool {
        CloudShield.contactRules.filter { kinds.contains($0.kind) }.contains { rule in
            lines.contains { line in
                var found = false
                _ = rule.pattern.replacing(in: line) { (piece: String) -> String? in
                    if rule.kind != .postcode || SearchShield.isPostcode(piece) { found = true }
                    return nil
                }
                return found
            }
        }
    }

    private static func saysAway(_ line: String) -> Bool {
        guard CaptureReader.match(notAway, in: line) == nil else { return false }
        return HomeLinkTrips.saysTrip(line) || CaptureReader.match(flying, in: line) != nil
    }
}
