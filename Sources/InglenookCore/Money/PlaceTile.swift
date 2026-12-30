import Foundation

// How a place, a payment, a bill, an account or a kind of spending is told at a glance (Michael, 30 Dec 2026). There is
// always a tile, made on the device with no network: a symbol on its colour, or a name's first letters. A logo, where
// there is one, goes in its place (`CompanyLogos`). The name is always beside it, so colour is never the only sign.

/// The colours a tile may have. White on each is at least 4.5 to 1.
public enum TileColour: String, Codable, Sendable, CaseIterable, Identifiable {
    case leaf, rust, sky, plum, teal, rose, indigo, red, amber, moss, slate, cocoa

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .leaf: "Green"
        case .rust: "Orange"
        case .sky: "Blue"
        case .plum: "Purple"
        case .teal: "Teal"
        case .rose: "Pink"
        case .indigo: "Indigo"
        case .red: "Red"
        case .amber: "Gold"
        case .moss: "Olive"
        case .slate: "Grey"
        case .cocoa: "Brown"
        }
    }

    public var colour: LookColour {
        switch self {
        case .leaf: LookColour("#2E7D32")
        case .rust: LookColour("#B5470E")
        case .sky: LookColour("#1D6FB8")
        case .plum: LookColour("#7B3FA0")
        case .teal: LookColour("#0F766E")
        case .rose: LookColour("#B4235A")
        case .indigo: LookColour("#4A4FB5")
        case .red: LookColour("#B3261E")
        case .amber: LookColour("#8A5A00")
        case .moss: LookColour("#5B6B1E")
        case .slate: LookColour("#566573")
        case .cocoa: LookColour("#795548")
        }
    }

    /// The same colour for the same name, on every device and every day. Swift's own hashing changes each time the app opens.
    static func of(_ name: String) -> TileColour {
        let hash = name.lowercased().utf8.reduce(UInt64(0xcbf2_9ce4_8422_2325)) { ($0 ^ UInt64($1)) &* 0x100_0000_01b3 }
        // Grey is for a kind that isn't known, so no name is given it.
        let colours = allCases.filter { $0 != .slate }
        return colours[Int(hash % UInt64(colours.count))]
    }
}

/// A symbol or one or two letters, in white on a colour.
public struct PlaceTile: Sendable, Hashable {
    public enum Sign: Sendable, Hashable { case symbol(String), letters(String) }

    public let sign: Sign
    public let colour: TileColour

    public init(symbol: String, colour: TileColour) {
        sign = .symbol(symbol)
        self.colour = colour
    }

    /// A name's first letters: "Quayside Gifts" is QG. A name with none gets a tag.
    init(name: String) {
        let words = name.lowercased().filter { $0 != "'" && $0 != "\u{2019}" }.split { !$0.isLetter && !$0.isNumber }.map(String.init)
        let plain = words.filter { !PaymentKey.noise.contains($0) && !$0.allSatisfy(\.isNumber) }
        let letters = String((plain.isEmpty ? words : plain).prefix(2).compactMap(\.first)).uppercased()
        sign = letters.isEmpty ? .symbol("tag.fill") : .letters(letters)
        colour = letters.isEmpty ? .slate : .of(plain.isEmpty ? words.joined(separator: " ") : plain.joined(separator: " "))
    }
}

extension MoneyCategory {
    public var symbol: String {
        switch self {
        case .groceries: "cart.fill"
        case .eatingOut: "fork.knife"
        case .household: "house.fill"
        case .subscriptions: "repeat"
        case .transport: "car.fill"
        case .shopping: "bag.fill"
        case .technology: "desktopcomputer"
        case .health: "cross.case.fill"
        case .children: "teddybear.fill"
        case .leisure: "ticket.fill"
        case .holidays: "airplane"
        case .cash: "banknote.fill"
        case .fees: "percent"
        case .transfers: "arrow.left.arrow.right"
        case .moneyIn: "arrow.down.to.line"
        case .other: "tag.fill"
        }
    }

    public var tileColour: TileColour {
        switch self {
        case .groceries: .leaf
        case .eatingOut: .rust
        case .household: .sky
        case .subscriptions: .plum
        case .transport: .teal
        case .shopping: .rose
        case .technology: .indigo
        case .health: .red
        case .children: .amber
        case .leisure: .moss
        case .holidays: .cocoa
        case .cash, .fees, .transfers, .moneyIn, .other: .slate
        }
    }

    public var tile: PlaceTile { PlaceTile(symbol: symbol, colour: tileColour) }
}

extension MoneyGroup {
    public var tile: PlaceTile {
        switch self {
        case .food: PlaceTile(symbol: "basket.fill", colour: .leaf)
        case .home: MoneyCategory.household.tile
        case .subscriptions: MoneyCategory.subscriptions.tile
        case .tech: MoneyCategory.technology.tile
        case .gettingAbout: MoneyCategory.transport.tile
        case .shopping: MoneyCategory.shopping.tile
        case .health: MoneyCategory.health.tile
        case .children: MoneyCategory.children.tile
        case .leisure: PlaceTile(symbol: "figure.walk", colour: .moss)
        case .cash: MoneyCategory.cash.tile
        case .other: MoneyCategory.other.tile
        }
    }
}

extension DueKind {
    var tile: PlaceTile {
        switch self {
        case .bill: PlaceTile(symbol: "doc.text.fill", colour: .sky)
        case .mot: PlaceTile(symbol: "car.fill", colour: .teal)
        case .insurance: PlaceTile(symbol: "shield.fill", colour: .indigo)
        case .passport: PlaceTile(symbol: "person.text.rectangle.fill", colour: .cocoa)
        case .renewal: PlaceTile(symbol: "arrow.clockwise", colour: .sky)
        case .subscription: PlaceTile(symbol: "repeat", colour: .plum)
        case .trial: PlaceTile(symbol: "hourglass", colour: .amber)
        case .library: PlaceTile(symbol: "books.vertical.fill", colour: .moss)
        case .lent: PlaceTile(symbol: "arrow.up.right", colour: .rust)
        case .borrowed: PlaceTile(symbol: "arrow.down.left", colour: .rust)
        case .waiting: PlaceTile(symbol: "clock.fill", colour: .slate)
        }
    }
}

/// What `PlaceMark` draws for one thing: the picture the person chose for it, or the logo kept for `domain`, or `tile`.
public struct PlaceFace: Sendable, Hashable {
    /// Its plain words (`PaymentKey.payee`), which what the person chose is kept under. Nil for what isn't a place.
    public var key: String?
    /// Its web address, for a place on the fixed list.
    public var domain: String?
    public var tile: PlaceTile

    public init(_ tile: PlaceTile) { self.tile = tile }

    /// A place, by a statement's words. In Other, or with no category given, it has its own first letters.
    public init(payee: String, category: MoneyCategory? = nil) {
        let known = KnownPlaces.find(payee), kind = category ?? PayeeRules.guess(payee: payee), key = PaymentKey.payee(payee)
        self.key = key.isEmpty ? nil : key
        domain = known?.domain
        tile = kind == .other ? PlaceTile(name: known?.name ?? payee) : kind.tile
    }

    public init(_ place: PlaceTotal) { self.init(payee: place.payee, category: place.category) }

    public init(_ category: MoneyCategory) { self.init(category.tile) }
    public init(_ group: MoneyGroup) { self.init(group.tile) }

    /// A bill, by its name, or by the statement's words for it once the person has said what they are.
    public init(_ item: DueItem) {
        self.init(kind: item.kind, names: [item.extras.service, item.title, item.extras.onStatement].compactMap { $0 })
        if let words = item.extras.onStatement, !words.isEmpty { key = words }
    }

    /// Names are tried in turn: the first on the fixed list, then the first whose words say what it is for.
    public init(kind: DueKind, names: [String]) {
        self.init(kind.tile)
        domain = names.lazy.compactMap(KnownPlaces.find).first?.domain
        // "Council tax" is a house, not a sheet of paper. An MOT or a passport is what it is.
        if kind == .bill, let guess = names.lazy.map(PayeeRules.guess(payee:)).first(where: { $0 != .other }) { tile = guess.tile }
    }

    /// One of the person's accounts, by the name they gave it: a bank on the list, or a card.
    public init(account: String) {
        self.init(PlaceTile(symbol: "creditcard.fill", colour: .of(account)))
        domain = KnownPlaces.find(account)?.domain
    }
}
