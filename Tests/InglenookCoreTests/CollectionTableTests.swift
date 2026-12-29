import Foundation
import Testing
@testable import InglenookCore

// The table on an iPad and a Mac. Every name, code and price is invented (rule 7).

@Suite("Collections: the table")
struct CollectionTableTests {
    private func item(_ name: String, code: String? = nil, price: Int? = nil, _ state: CollectionItem.State = .missing, count: Int? = nil,
                      note: String? = nil, bought: Bool = false) -> CollectionTableRow {
        var item = CollectionItem(name: name, code: code.flatMap(ProductCode.init(printed:)), pricePence: price, state: state,
                                  bought: bought ? BoughtMark(on: Date(timeIntervalSince1970: 0)) : nil)
        item.count = count
        item.note = note
        return CollectionTableRow(item)
    }

    private var rows: [CollectionTableRow] {
        [item("Sticker 10", code: "10", price: 300, .have, count: 3), item("Sticker 9", code: "9", .want, note: "From Gran"),
         item("élan wagon", code: "FS-53", price: 1_200, bought: true), item("Tunnel", .have)]
    }

    private func sorted(_ column: CollectionTableRow.Column, descending: Bool = false) -> [String] {
        rows.sorted { $0.compare($1, by: column, descending: descending) == .orderedAscending }.map(\.name)
    }

    @Test func eachHeadingSorts() {
        #expect(sorted(.name) == ["élan wagon", "Sticker 9", "Sticker 10", "Tunnel"])
        #expect(sorted(.name, descending: true) == ["Tunnel", "Sticker 10", "Sticker 9", "élan wagon"])
        #expect(sorted(.status) == ["Sticker 10", "Tunnel", "Sticker 9", "élan wagon"])
        #expect(sorted(.count, descending: true) == ["Sticker 10", "Tunnel", "élan wagon", "Sticker 9"])
    }

    @Test func whatHasNothingInAColumnIsLastEitherWay() {
        #expect(sorted(.code) == ["Sticker 9", "Sticker 10", "élan wagon", "Tunnel"])
        #expect(sorted(.code, descending: true) == ["élan wagon", "Sticker 10", "Sticker 9", "Tunnel"])
        #expect(sorted(.price) == ["Sticker 10", "élan wagon", "Sticker 9", "Tunnel"])
        #expect(sorted(.price, descending: true) == ["élan wagon", "Sticker 10", "Sticker 9", "Tunnel"])
        #expect(sorted(.note).first == "Sticker 9" && sorted(.note, descending: true).first == "Sticker 9")
    }

    @Test func whatARowSays() {
        #expect(rows.map(\.count) == [3, 0, 0, 1])
        #expect(rows.map(\.price) == ["£3", "", "£12", ""])
        #expect(rows.map(\.status) == ["Has it", "Wanted", "Still needed, bought by you", "Has it"])
        #expect(rows[1].note == "From Gran" && rows[3].code.isEmpty)
    }

    /// A gift you have bought is never in what the person or the family sees.
    @Test func boughtIsNotInASharedRow() {
        let shared = ItemCollection(name: "Row", owner: "Ella", items: rows.map(\.item)).forSharing
        #expect(!shared.items.contains { CollectionTableRow($0).status.contains("ought") })
    }

    @Test func theTableNeedsRoom() {
        #expect(CollectionLayout.offered(hasRoom: false) == [.pictures, .list])
        #expect(CollectionLayout.offered(hasRoom: true) == [.pictures, .list, .table])
        #expect(CollectionLayout.table.shown(hasRoom: false) == .pictures && CollectionLayout.table.shown(hasRoom: true) == .table)
        #expect(CollectionLayout.list.shown(hasRoom: false) == .list)
    }

    @Test func theChoiceIsKeptAndAnOlderVaultOpens() throws {
        var vault = Vault()
        #expect(vault.app.collectionLayout == .pictures)
        vault.app.collectionLayout = .table
        #expect(try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault)).app.collectionLayout == .table)
        for app in ["{}", #"{"collectionLayout":"shelves","showTips":false}"#] {
            let read = try JSONDecoder().decode(Vault.self, from: Data(#"{"version":1,"app":\#(app)}"#.utf8))
            #expect(read.app.collectionLayout == .pictures)
        }
    }
}
