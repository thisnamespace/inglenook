import Foundation

// What the person chose for one place: a symbol and a colour, or a logo looked up by its name. A place in here is
// somewhere they spend, so it is only ever in the money lock's file (`MoneyStore`), and goes with it.

public struct PlaceLook: Codable, Sendable, Hashable {
    /// One of `PlaceLooks.symbols`.
    public var symbol: String?
    public var colour: TileColour?
    /// A logo looked up on its own, as a small JPEG. It goes when Company logos is switched off.
    public var logo: Data?

    public init(symbol: String, colour: TileColour) {
        self.symbol = symbol
        self.colour = colour
    }

    public init(logo: Data) { self.logo = logo }

    /// Nil for a logo, and for a symbol this build hasn't got.
    public var tile: PlaceTile? {
        guard let symbol, let colour, PlaceLooks.symbols.contains(where: { $0.name == symbol }) else { return nil }
        return PlaceTile(symbol: symbol, colour: colour)
    }
}

public struct PlaceLooks: Codable, Sendable, Hashable {
    /// By the place's plain words (`PaymentKey.payee`).
    public private(set) var byPlace: [String: PlaceLook] = [:]

    public init() {}

    enum CodingKeys: String, CodingKey { case byPlace }

    /// One this build can't read is left out, never the money beside it.
    public init(from decoder: Decoder) throws {
        let c = try? decoder.container(keyedBy: CodingKeys.self)
        byPlace = ((try? c?.decodeIfPresent([String: Lenient<PlaceLook>].self, forKey: .byPlace)) ?? [:]).compactMapValues(\.value)
    }

    /// Nil puts it back as it was.
    public mutating func set(_ look: PlaceLook?, for place: String) {
        guard !place.isEmpty else { return }
        byPlace[place] = look
    }

    /// Company logos is off: what it brought goes, and what the person drew stays.
    public mutating func forgetLogos() { byPlace = byPlace.filter { $0.value.logo == nil } }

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
        looks = all.byPlace.isEmpty ? nil : all
    }

    /// As the file opens with Company logos off, however long ago it was switched off.
    public mutating func forgetLogos() {
        guard var all = looks else { return }
        all.forgetLogos()
        looks = all.byPlace.isEmpty ? nil : all
    }

    /// The months with payments, added up again once where this build knows more places than the one that kept them, so a
    /// month's totals and its payments always say the same.
    public mutating func addUpWithNewRules(bills: [DueItem]) {
        guard rules != PayeeRules.version else { return }
        rules = PayeeRules.version
        if payments?.payments.isEmpty == false { sort([:], bills: bills) }
    }
}
