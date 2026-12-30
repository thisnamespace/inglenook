import Foundation

// What the person chose for one place: a symbol and a colour, or a photo of their own. A place in here is
// somewhere they spend, so it is only ever in the money lock's file (`MoneyStore`), and goes with it.

public struct PlaceLook: Codable, Sendable, Hashable {
    /// One of `PlaceLooks.symbols`.
    public var symbol: String?
    public var colour: TileColour?
    /// The person's own photo, cut square and drawn again as a small JPEG, with nothing else of the photo's (Michael's
    /// decision, 30 Dec 2026). It goes with this, and when photos for places is switched off.
    public var photo: Data?

    public init(symbol: String, colour: TileColour) {
        self.symbol = symbol
        self.colour = colour
    }

    public init(photo: Data) { self.photo = photo }

    /// Nil for a photo, and for a symbol this build hasn't got.
    public var tile: PlaceTile? {
        guard let symbol, let colour, PlaceLooks.symbols.contains(where: { $0.name == symbol }) else { return nil }
        return PlaceTile(symbol: symbol, colour: colour)
    }
}

public struct PlaceLooks: Codable, Sendable, Hashable {
    /// By the place's plain words (`PaymentKey.payee`).
    public private(set) var byPlace: [String: PlaceLook] = [:]
    /// Whether the person may choose photos of their own. Off until they switch it on.
    public private(set) var usesPhotos = false

    public init() {}

    enum CodingKeys: String, CodingKey { case byPlace, usesPhotos }

    /// One this build can't read is left out, never the money beside it.
    public init(from decoder: Decoder) throws {
        let c = try? decoder.container(keyedBy: CodingKeys.self)
        let photos = (try? c?.decodeIfPresent(Bool.self, forKey: .usesPhotos)) ?? false
        usesPhotos = photos
        // One that is empty was a logo looked up at Logo.dev, which is no longer a source.
        byPlace = ((try? c?.decodeIfPresent([String: Lenient<PlaceLook>].self, forKey: .byPlace)) ?? [:]).compactMapValues(\.value)
            .filter { $0.value.photo == nil ? $0.value.symbol != nil : photos }
    }

    /// Nil puts it back as it was. A photo is kept only while they are switched on.
    public mutating func set(_ look: PlaceLook?, for place: String) {
        guard !place.isEmpty, look?.photo == nil || usesPhotos else { return }
        byPlace[place] = look
    }

    /// Off deletes every photo. A symbol stays.
    public mutating func setUsesPhotos(_ on: Bool) {
        usesPhotos = on
        if !on { byPlace = byPlace.filter { $0.value.photo == nil } }
    }

    /// Nothing chosen and nothing switched on, so there is nothing to keep.
    var isEmpty: Bool { byPlace.isEmpty && !usesPhotos }

    /// A symbol that may be chosen, with its name for VoiceOver.
    public struct Symbol: Sendable, Hashable, Identifiable {
        public let name: String
        public let label: String
        public var id: String { name }
    }

    public static let symbols: [Symbol] = [
        Symbol(name: "cart.fill", label: "Trolley"), Symbol(name: "bag.fill", label: "Shopping bag"), Symbol(name: "fork.knife", label: "Knife and fork"), Symbol(name: "cup.and.saucer.fill", label: "Cup"),
        Symbol(name: "house.fill", label: "House"), Symbol(name: "bolt.fill", label: "Lightning"), Symbol(name: "drop.fill", label: "Water drop"), Symbol(name: "wifi", label: "Wi-Fi"),
        Symbol(name: "car.fill", label: "Car"), Symbol(name: "fuelpump.fill", label: "Fuel pump"), Symbol(name: "tram.fill", label: "Train"), Symbol(name: "airplane", label: "Plane"),
        Symbol(name: "book.fill", label: "Book"), Symbol(name: "ticket.fill", label: "Ticket"), Symbol(name: "tv.fill", label: "Television"), Symbol(name: "music.note", label: "Music"),
        Symbol(name: "gamecontroller.fill", label: "Game controller"), Symbol(name: "figure.walk", label: "Someone walking"), Symbol(name: "teddybear.fill", label: "Teddy bear"), Symbol(name: "gift.fill", label: "Gift"),
        Symbol(name: "pawprint.fill", label: "Paw print"), Symbol(name: "leaf.fill", label: "Leaf"), Symbol(name: "scissors", label: "Scissors"), Symbol(name: "wrench.and.screwdriver.fill", label: "Tools"),
        Symbol(name: "heart.fill", label: "Heart"), Symbol(name: "star.fill", label: "Star"), Symbol(name: "creditcard.fill", label: "Card"), Symbol(name: "tag.fill", label: "Tag")
    ]
}

extension MoneyStore {
    public mutating func setLook(_ look: PlaceLook?, for place: String) {
        var all = looks ?? PlaceLooks()
        all.set(look, for: place)
        looks = all.isEmpty ? nil : all
    }

    /// The switch for the person's own photos of places. Off deletes them.
    public mutating func setUsesPhotos(_ on: Bool) {
        var all = looks ?? PlaceLooks()
        all.setUsesPhotos(on)
        looks = all.isEmpty ? nil : all
    }

    /// The months with payments, added up again once where this build knows more places than the one that kept them, so a
    /// month's totals and its payments always say the same.
    public mutating func addUpWithNewRules(bills: [DueItem]) {
        guard rules != PayeeRules.version else { return }
        rules = PayeeRules.version
        if payments?.payments.isEmpty == false { sort([:], bills: bills) }
    }
}
