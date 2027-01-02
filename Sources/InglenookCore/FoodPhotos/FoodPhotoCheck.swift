import Foundation

// Food photos: what the phone looks for in a picture before Claude is offered it. The app asks Vision, on
// the device, and hands over what it found. What that means is decided here, in plain code. A face, a person's
// head, a page of writing, a screen or a code is covered first (`PictureCover`), and the covered picture is checked
// again. One with any of those still in it isn't sent, and neither is one with no food in it or one that couldn't be
// checked. There is no way past that: the only thing that can be sent is a `CheckedPicture`, and one can't be made
// without these findings.

/// What the checks on the device found in one picture. Nil means that check failed or couldn't run,
/// which is not the same as finding nothing.
public struct FoodPhotoFindings: Sendable, Equatable {
    /// Which picture was checked.
    public var picture: CleanPicture.ID
    /// What the classifier saw, by its own names, such as "food" or "computer_monitor", from 0 to 1.
    public var labels: [String: Double]?
    public var faces: Int?
    public var people: Int?
    /// How sure the document finder is that there is a page or a card, from 0 to 1.
    public var document: Double?
    /// What each barcode or QR code says. One that couldn't be read is an empty line.
    public var codes: [String]?
    /// The words in it, a line for each piece.
    public var text: [String]?
    /// Where each was, for covering it. `codePlaces` and `textPlaces` are in step with `codes` and `text`.
    public var facePlaces: [SeenBox] = []
    public var peoplePlaces: [SeenBox] = []
    public var codePlaces: [SeenBox] = []
    public var textPlaces: [SeenBox] = []
    public var screenPlaces: [SeenBox] = []
    /// What has been painted over in this picture already.
    public var covered: Set<PictureCovered> = []

    public init(picture: CleanPicture.ID, labels: [String: Double]? = nil, faces: Int? = nil, people: Int? = nil,
                document: Double? = nil, codes: [String]? = nil, text: [String]? = nil) {
        self.picture = picture
        self.labels = labels
        self.faces = faces
        self.people = people
        self.document = document
        self.codes = codes
        self.text = text
    }

    /// The digits of a product's barcode in it, so the label scan can be offered.
    public var productBarcode: String? { codes?.lazy.compactMap(Barcode.clean).first }
}

/// Why a picture can't be sent.
public enum FoodPhotoStop: String, Sendable, CaseIterable, Hashable {
    case notChecked, noFood, face, person, document, screen, code

    public var words: String {
        switch self {
        case .notChecked: "This picture couldn't be checked on this device, so it can't be sent."
        case .noFood: "No food was found in this picture, so it can't be sent."
        case .face: "There is a face in this picture, so it can't be sent."
        case .person: "There is a person in this picture, so it can't be sent."
        case .document: "There is something written, such as a letter or a card, in this picture, so it can't be sent."
        case .screen: "There is a screen in this picture, so it can't be sent."
        case .code: "There is a QR code or a ticket's barcode in this picture, so it can't be sent."
        }
    }
}

public enum FoodPhotoCheck {
    /// How sure the classifier must be. Low on purpose for what stops a send. To be tuned on a phone.
    static let sure = 0.3
    static let documentSure = 0.8
    /// More letters than this is a page and not a packet.
    static let pageOfLetters = 160
    /// With this many, something the document finder is sure of counts as a document. Without them it may be
    /// a tray or a place mat, which it takes for a page.
    static let someLetters = 20

    private static let food: Set<String> = ["food", "meal", "dish", "dessert", "fruit", "vegetable", "salad", "soup", "bread", "drink"]
    private static let person: Set<String> = ["people", "person", "adult", "child", "baby", "toddler", "teen", "man", "woman", "boy",
                                              "girl", "crowd", "selfie", "portrait", "face"]
    private static let document: Set<String> = ["document", "receipt", "letter", "envelope", "passport", "handwriting", "printed", "newspaper",
                                                "form", "ticket", "certificate", "currency", "card", "whiteboard", "calendar", "map", "menu"]
    static let screen: Set<String> = ["screen", "screenshot", "monitor", "television", "tv", "laptop", "computer", "phone",
                                              "cellphone", "smartphone"]

    /// Everything that stops this picture being sent. Empty when it may be offered.
    public static func stops(_ findings: FoodPhotoFindings) -> [FoodPhotoStop] {
        guard let labels = findings.labels, let faces = findings.faces, let people = findings.people,
              let page = findings.document, let codes = findings.codes, let text = findings.text,
              // A classifier that saw nothing at all didn't work.
              !labels.isEmpty, labels.values.allSatisfy(\.isFinite), page.isFinite else { return [.notChecked] }
        let seen = seen(findings)
        // Once the writing has been covered, the classifier still calls a page a page: what can be read decides then.
        let isBlank = text.reduce(0) { $0 + $1.filter(\.isLetter).count } < someLetters
        var stops: [FoodPhotoStop] = []
        if seen.isDisjoint(with: food) { stops.append(.noFood) }
        if faces > 0 { stops.append(.face) }
        if (people > 0 || !seen.isDisjoint(with: person)), !findings.covered.contains(.face) { stops.append(.person) }
        if isPage(findings), !(findings.covered.contains(.page) && isBlank) {
            stops.append(.document)
        }
        if !seen.isDisjoint(with: screen), !(findings.covered.contains(.screen) && isBlank) { stops.append(.screen) }
        // A product's own barcode says nothing about anyone.
        if codes.contains(where: { Barcode.clean($0) == nil }) { stops.append(.code) }
        return stops
    }

    /// What the classifier was sure enough of, as single words.
    static func seen(_ findings: FoodPhotoFindings) -> Set<String> {
        Set((findings.labels ?? [:]).filter { $0.value >= sure }.keys.flatMap(words))
    }

    /// A page of writing, or a card.
    static func isPage(_ findings: FoodPhotoFindings) -> Bool {
        let letters = (findings.text ?? []).reduce(0) { $0 + $1.filter(\.isLetter).count }
        return !seen(findings).isDisjoint(with: document) || letters >= pageOfLetters
            || ((findings.document ?? 0) >= documentSure && letters >= someLetters)
    }

    /// "computer_monitor" is computer and monitor, whatever a later iOS joins them with.
    private static func words(_ label: String) -> [String] {
        label.lowercased().split { !$0.isLetter }.map(String.init)
    }
}

/// A picture that may be offered to Claude: pixels only, checked on this device, with nothing in it that
/// stops it. The one thing `FoodPhotoAsk.request` takes, so nothing else can be sent.
public struct CheckedPicture: Sendable, Equatable, Identifiable {
    public static let maxWordsShown = 6

    public let picture: CleanPicture
    /// Words that can be read in it, such as a packet's, to point out before it goes.
    public let words: [String]
    public var id: CleanPicture.ID { picture.id }

    /// Nil when anything stops it, or when the findings are another picture's, such as the one before a crop.
    public init?(_ picture: CleanPicture, findings: FoodPhotoFindings) {
        guard findings.picture == picture.id, FoodPhotoCheck.stops(findings).isEmpty else { return nil }
        self.picture = picture
        words = (findings.text ?? []).map { String(MealText.oneLine($0).prefix(40)) }
            .filter { $0.contains(where: { $0.isLetter || $0.isNumber }) }.prefix(Self.maxWordsShown).map { $0 }
    }
}
