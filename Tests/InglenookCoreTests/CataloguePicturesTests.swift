import Foundation
import Testing
@testable import InglenookCore

// Pictures cut from a catalogue. Every name, code and page is invented (rule 7).

private let page = PageBox(x: 0, y: 0, width: 600, height: 840)

private func code(_ text: String) -> ProductCode { ProductCode(printed: text)! }
private func box(_ x: Double, _ y: Double, _ width: Double, _ height: Double) -> PageBox { PageBox(x: x, y: y, width: width, height: height) }
private func spot(_ text: String, _ x: Double, _ y: Double, width: Double = 24, height: Double = 10) -> CatalogueLayout.Spot {
    .init(code: code(text), box: box(x, y, width, height))
}

/// The pairs as "4531": where its picture starts.
private func matched(_ spots: [CatalogueLayout.Spot], _ pictures: [PageBox]) -> [String: PageBox] {
    Dictionary(CatalogueLayout.pairs(spots, pictures: pictures, page: page).map { ($0.code.value, $0.picture) }) { first, _ in first }
}

@Suite("Catalogue pages: which picture is of which code")
struct CatalogueLayoutTests {
    /// Three across and four down, each code a few points under its picture, or over it.
    private func grid(codeAbove: Bool, gap: Double = 6, without: Set<Int> = []) -> (spots: [CatalogueLayout.Spot], pictures: [PageBox], own: [String: PageBox]) {
        var spots: [CatalogueLayout.Spot] = [], pictures: [PageBox] = [], own: [String: PageBox] = [:]
        for index in 0..<12 {
            let x = 40 + Double(index % 3) * 180, y = 60 + Double(index / 3) * 190
            let picture = box(x, y, 150, 120), number = "\(4_501 + index)"
            spots.append(spot(number, x + 2, codeAbove ? y - gap - 10 : y + 120 + gap))
            if !without.contains(index) { pictures.append(picture); own[number] = picture }
        }
        return (spots, pictures, own)
    }

    @Test func aGridWithEachCodeUnderItsPicture() {
        let page = grid(codeAbove: false)
        #expect(matched(page.spots, page.pictures) == page.own)
        // The order they are found in makes no difference.
        #expect(matched(page.spots.reversed(), page.pictures.shuffled()) == page.own)
    }

    @Test func aGridWithEachCodeOverItsPicture() {
        let page = grid(codeAbove: true)
        #expect(matched(page.spots, page.pictures) == page.own)
    }

    /// The code is as near to the next row's picture as to its own: the whole page says which way it goes.
    @Test(arguments: [true, false]) func aTightGridIsReadFromThePageAsAWhole(codeAbove: Bool) {
        let page = grid(codeAbove: codeAbove, gap: 30)
        #expect(matched(page.spots, page.pictures) == page.own)
    }

    @Test func aThingWhosePictureIsMissingGetsNobodyElses() {
        let page = grid(codeAbove: false, without: [4, 11])
        let found = matched(page.spots, page.pictures)
        #expect(found == page.own)
        #expect(found["4505"] == nil && found["4512"] == nil)
    }

    @Test func twoColumnsWithTheWordsBesideThePicture() {
        var spots: [CatalogueLayout.Spot] = [], pictures: [PageBox] = [], own: [String: PageBox] = [:]
        for index in 0..<10 {
            let x = index % 2 == 0 ? 30.0 : 320.0, y = 40 + Double(index / 2) * 150
            let picture = box(x, y, 110, 110)
            pictures.append(picture)
            spots.append(spot("\(6_000 + index)", x + 122, y + 30))
            own["\(6_000 + index)"] = picture
        }
        #expect(matched(spots, pictures) == own)
    }

    @Test func theWordsMayComeBeforeThePicture() {
        let pictures = (0..<4).map { box(400, 40 + Double($0) * 190, 150, 150) }
        let spots = (0..<4).map { spot("\(710 + $0)", 350, 100 + Double($0) * 190) }
        #expect(matched(spots, pictures) == ["710": pictures[0], "711": pictures[1], "712": pictures[2], "713": pictures[3]])
    }

    @Test func aCodePrintedOnItsPicture() {
        let pictures = (0..<4).map { box(40 + Double($0 % 2) * 280, 60 + Double($0 / 2) * 300, 240, 260) }
        let spots = pictures.enumerated().map { spot("\(820 + $0.offset)", $0.element.x + 10, $0.element.maxY - 20) }
        #expect(matched(spots, pictures) == ["820": pictures[0], "821": pictures[1], "822": pictures[2], "823": pictures[3]])
    }

    @Test func aFewCodesInOneCaptionShareThePicture() {
        let picture = box(100, 100, 200, 160)
        let spots = [spot("4601", 104, 268), spot("4602", 104, 282), spot("4603", 104, 296)]
        #expect(matched(spots, [picture]) == ["4601": picture, "4602": picture, "4603": picture])
        // Along one line too: "4601 4602 4603".
        #expect(matched([spot("4601", 104, 268), spot("4602", 140, 268)], [picture]).count == 2)
    }

    @Test func aListBesideAPictureIsNotOfIt() {
        let picture = box(40, 100, 250, 300)
        let list = (0..<9).map { spot("\(4_700 + $0)", 310, 110 + Double($0) * 14) }
        #expect(matched(list, [picture]).isEmpty)
        let under = (0..<9).map { spot("\(4_700 + $0)", 60, 410 + Double($0) * 14) }
        #expect(matched(under, [picture]).isEmpty)
    }

    @Test func twoCodesApartBesideOnePictureAreOfNeither() {
        #expect(matched([spot("4701", 310, 120), spot("4702", 310, 330)], [box(40, 100, 250, 300)]).isEmpty)
    }

    @Test func aPageWithNoPictures() {
        #expect(matched([spot("4531", 40, 40), spot("4532", 40, 60)], []).isEmpty)
        #expect(CatalogueLayout.pairs([], pictures: [box(40, 40, 100, 100)], page: page).isEmpty)
    }

    @Test func backgroundsRulesAndTinyMarksAreNoPictures() {
        let marks = [box(0, 0, 600, 840), box(30, 52, 540, 2), box(40, 40, 9, 9), box(20, 30, 560, 40)]
        #expect(matched([spot("4531", 40, 56)], marks).isEmpty)
        // A tinted panel behind two pictures isn't one, and they still are.
        let left = box(60, 120, 180, 180), right = box(320, 120, 180, 180)
        #expect(matched([spot("4531", 62, 306), spot("4532", 322, 306)], [box(40, 100, 500, 240), left, right]) == ["4531": left, "4532": right])
    }

    @Test func halfwayBetweenTwoPicturesIsNeither() {
        // Level between two rows, with nothing else on the page to say which way round it goes.
        #expect(matched([spot("4531", 100, 210)], [box(60, 60, 140, 140), box(60, 230, 140, 140)]).isEmpty)
        // And between two side by side.
        #expect(matched([spot("4531", 238, 206, width: 24)], [box(100, 60, 150, 140), box(250, 60, 150, 140)]).isEmpty)
    }

    @Test func oneCodeByTwoPicturesIsLeft() {
        #expect(matched([spot("4531", 62, 206), spot("4531", 322, 206)], [box(60, 60, 180, 140), box(320, 60, 180, 140)]).isEmpty)
    }

    @Test func aLargeThingAtTheTopAndAGridUnderIt() {
        let top = box(40, 40, 260, 200)
        var spots = [spot("9001", 312, 60)], pictures = [top], own = ["9001": top]
        for index in 0..<6 {
            let picture = box(40 + Double(index % 3) * 180, 300 + Double(index / 3) * 190, 140, 120)
            pictures.append(picture)
            spots.append(spot("\(9_010 + index)", picture.x, picture.maxY + 6))
            own["\(9_010 + index)"] = picture
        }
        #expect(matched(spots, pictures) == own)
    }

    @Test func whatTheFilePlacedComesFirst() {
        let placed = box(40, 40, 100, 100), found = box(38, 36, 106, 108), other = box(300, 40, 100, 100)
        #expect(CatalogueLayout.together(placed: [placed, box(0, 0, 600, 840)], drawn: [found, other], page: page) == [placed, other])
    }

    @Test func codesAreFoundInWordsAndPricesAreNot() {
        let known: Set = [code("4531"), code("12"), code("FS-53"), code("25/165"), code("399")]
        func found(_ text: String) -> [String] { CatalogueLayout.codes(in: text, known: known).map { ($0.code.value) } }
        #expect(found("Goods wagon 4531, from £399") == ["4531"])
        #expect(found("Acorn cart (fs-53)\n25/165 Percy the badger") == ["FS-53", "25/165"])
        #expect(found("12 Hollow oak\nFor 12 months and over\n#12") == ["12", "12"])
        #expect(found("45310 14531 4531.50").isEmpty)
        let text = "Café ☕️ 4531"
        let range = CatalogueLayout.codes(in: text, known: known)[0].range
        #expect((text as NSString).substring(with: range) == "4531")
    }

    @Test func partOfALine() {
        #expect(box(100, 20, 80, 10).part(NSRange(location: 4, length: 4), of: "4531 453") == box(140, 20, 40, 10))
        #expect(box(100, 20, 80, 10).part(NSRange(location: 0, length: 0), of: "").width == 0)
    }
}

@Suite("Catalogue pages: captions side by side")
struct CatalogueColumnsTests {
    /// Words laid out as "4531 Goods wagon@40 4532 Signal box@240": each part and where it starts, six points to
    /// a letter, ten tall, one row under another. Returns them as PDFKit does, with where each letter is.
    private func laid(_ rows: [[(String, Double)]]) -> (text: String, box: (Int) -> PageBox?) {
        var text = "", boxes: [PageBox?] = []
        for (index, row) in rows.enumerated() {
            for (at, part) in row.enumerated() {
                if at > 0 { text += " "; boxes.append(nil) }
                for (letter, _) in part.0.enumerated() { boxes.append(box(part.1 + Double(letter) * 6, 40 + Double(index) * 14, 6, 10)) }
                text += part.0
            }
            text += "\n"; boxes.append(nil)
        }
        return (text, { boxes.indices.contains($0) ? boxes[$0] : nil })
    }

    @Test func threeCaptionsOnOneRowAreThree() {
        let row = laid([[("4531 Goods wagon £14.00", 40), ("4532 Signal box", 240), ("4535 Footbridge", 440)]])
        let apart = Catalogue.apart(row.text, box: row.box)
        #expect(apart == "4531 Goods wagon £14.00\n4532 Signal box\n4535 Footbridge\n")
        let entries = Catalogue.entries(in: apart)
        #expect(entries.map(\.name) == ["Goods wagon", "Signal box", "Footbridge"] && entries[0].pricePence == 1_400)
    }

    @Test func theNameMayComeFirst() {
        let row = laid([[("Goods wagon", 40), ("4531", 150), ("£14.00", 200), ("Signal box", 300), ("4532", 400), ("£18.50", 460)]])
        #expect(Catalogue.apart(row.text, box: row.box) == "Goods wagon 4531 £14.00\nSignal box 4532 £18.50\n")
    }

    @Test func aTablesRowStaysWhole() {
        let row = laid([[("4531", 40), ("Goods wagon", 120), ("120 pieces", 260), ("£14.00", 440)]])
        #expect(Catalogue.apart(row.text, box: row.box) == row.text)
        // And two codes in one run of words are one caption.
        let together = laid([[("4531 and 4532 Signal box", 40)]])
        #expect(Catalogue.apart(together.text, box: together.box) == together.text)
    }

    /// No letter moves, so a code's place in the words is still its place on the page.
    @Test func everyLetterStaysWhereItWas() {
        let row = laid([[("4531 Café wagon", 40), ("4532 Signal box", 240)]])
        let apart = Catalogue.apart(row.text, box: row.box)
        #expect((apart as NSString).length == (row.text as NSString).length)
        #expect((apart as NSString).range(of: "4532") == (row.text as NSString).range(of: "4532"))
    }

    @Test func aRowOfNamesOverARowOfCodes() {
        let page = laid([[("Goods wagon", 40), ("Signal box", 240), ("Footbridge", 440)], [("4531", 40), ("4532", 240), ("4535", 440)]])
        #expect(Catalogue.hasCodesApart(page.text))
        let entries = Catalogue.entries(placed: [Catalogue.parts(of: page.text, box: page.box)])
        #expect(entries.map(\.name) == ["Goods wagon", "Signal box", "Footbridge"])
        #expect(entries.map(\.code.value) == ["4531", "4532", "4535"])
    }

    @Test func aRowOfCodesOverARowOfNames() {
        let page = laid([[("4531", 40), ("4532", 240), ("4535", 440)], [("Goods wagon", 40), ("Signal box", 240), ("Footbridge", 440)]])
        #expect(Catalogue.entries(placed: [Catalogue.parts(of: page.text, box: page.box)]).map(\.name) == ["Goods wagon", "Signal box", "Footbridge"])
        #expect(!Catalogue.hasCodesApart("Goods wagon 4531\nSignal box 4532\nFootbridge 4535"))
    }
}

@Suite("Catalogue pages: finding pictures by looking")
struct PageInkTests {
    /// A page of plain cells, with patches painted on it. Each picture has two colours, as a real one has more.
    private struct Canvas {
        var cells: [UInt8]
        let columns = 120, rows = 168

        init(_ red: UInt8 = 255, _ green: UInt8 = 255, _ blue: UInt8 = 255) {
            cells = (0..<120 * 168).flatMap { _ in [red, green, blue, 255] }
        }

        mutating func paint(_ x: Int, _ y: Int, _ width: Int, _ height: Int, _ colour: (UInt8, UInt8, UInt8)) {
            for row in y..<y + height {
                for column in x..<x + width {
                    let at = (row * columns + column) * 4
                    cells[at] = colour.0; cells[at + 1] = colour.1; cells[at + 2] = colour.2
                }
            }
        }

        mutating func picture(_ x: Int, _ y: Int, _ width: Int, _ height: Int) {
            paint(x, y, width, height, (180, 60, 40))
            paint(x + width / 4, y + height / 4, width / 2, height / 2, (40, 90, 150))
        }

        /// Five points to a cell.
        func found(words: [PageBox] = []) -> [PageBox] {
            PageInk(rgba: cells, columns: columns, rows: rows)?.pictures(page: page, words: words) ?? []
        }
    }

    @Test func eachPatchIsFoundWhereItIs() {
        var canvas = Canvas()
        canvas.picture(10, 10, 30, 24)
        canvas.picture(60, 10, 30, 24)
        canvas.picture(10, 60, 30, 24)
        #expect(Set(canvas.found()) == [box(50, 50, 150, 120), box(300, 50, 150, 120), box(50, 300, 150, 120)])
    }

    @Test func aPlainPageHasNone() {
        #expect(Canvas().found().isEmpty)
        #expect(Canvas(240, 230, 200).found().isEmpty)
        #expect(PageInk(rgba: [1, 2, 3], columns: 4, rows: 4) == nil)
    }

    @Test func wordsAreNoPicture() {
        var canvas = Canvas()
        canvas.paint(10, 10, 60, 8, (20, 20, 20))
        #expect(canvas.found(words: [box(50, 50, 300, 40)]).isEmpty)
    }

    @Test func aFrameAndAPlainBandAreNone() {
        var canvas = Canvas()
        canvas.paint(8, 8, 50, 1, (0, 0, 0)); canvas.paint(8, 57, 50, 1, (0, 0, 0))
        canvas.paint(8, 8, 1, 50, (0, 0, 0)); canvas.paint(57, 8, 1, 50, (0, 0, 0))
        canvas.picture(20, 16, 24, 24)
        canvas.paint(0, 120, 120, 14, (30, 80, 60))
        #expect(canvas.found() == [box(100, 80, 120, 120)])
    }

    @Test func aPictureOnATintedCardIsCutWithoutTheCard() {
        var canvas = Canvas()
        canvas.paint(10, 10, 44, 60, (225, 215, 190))
        canvas.picture(18, 16, 26, 26)
        canvas.paint(16, 54, 20, 3, (0, 0, 0))
        #expect(canvas.found(words: [box(80, 270, 100, 15)]) == [box(90, 80, 130, 130)])
    }

    /// Looked at and then matched, from the page's colours to the pairs.
    @Test func aPageLookedAtIsMatched() {
        var canvas = Canvas(), spots: [CatalogueLayout.Spot] = []
        for index in 0..<6 {
            let x = 8 + (index % 3) * 36, y = 10 + (index / 3) * 50
            canvas.picture(x, y, 28, 28)
            spots.append(spot("\(4_801 + index)", Double(x * 5), Double((y + 28) * 5 + 8)))
        }
        let pairs = CatalogueLayout.pairs(spots, pictures: canvas.found(words: spots.map(\.box)), page: page)
        #expect(pairs.count == 6)
        #expect(pairs.allSatisfy { pair in spots.first { $0.code == pair.code }?.box.x == pair.picture.x })
    }
}

@Suite("Catalogue pages: what one confirm adds")
struct CataloguePlanTests {
    private let entries = [CatalogueEntry(name: "Goods wagon", code: code("4531"), pricePence: 1_400),
                           CatalogueEntry(name: "Signal box", code: code("4532"), pricePence: nil),
                           CatalogueEntry(name: "Footbridge", code: code("4535"), pricePence: 2_400)]

    private func collection() -> ItemCollection {
        var wagon = CollectionItem(name: "My wagon", code: code("4531"), state: .have, bought: nil)
        wagon.picture = ItemPicture(from: .yourPhoto, added: Date(timeIntervalSince1970: 0))
        return ItemCollection(name: "Train set", owner: "Percy", items: [wagon, CollectionItem(name: "Signal box", code: code("4532"), state: .want)])
    }

    @Test func newThingsAreAddedAndEverythingWithoutAPictureGetsOne() {
        var collection = collection()
        let mine = collection.items[0]
        let plan = CataloguePlan(entries, pictured: [code("4531"), code("4532"), code("4535")], to: collection, from: "/tmp/trains.pdf", picturesOnly: false)
        #expect(plan.adding.map(\.name) == ["Footbridge"] && plan.gaining.map(\.name) == ["Signal box"])
        #expect(plan.confirmWords == "Add 1 thing and 2 pictures" && plan.doneWords == "Added 1 thing and 2 pictures.")
        #expect(plan.pictured[mine.id] == nil)
        collection.add(plan)
        collection.setPictures(plan.pictured.mapValues { _ in ItemPicture(from: .catalogue, added: Date()) })
        #expect(collection.items[0] == mine, "your own photo, and your own name for it, stay")
        #expect(collection.items.map(\.picture?.from) == [.yourPhoto, .catalogue, .catalogue])
        #expect(collection.items[1].state == .want && collection.items[2].state == .missing)
        #expect(collection.catalogue == "trains.pdf")
    }

    @Test func aPhotoTakenWhileTheCatalogueWasReadStillWins() {
        var collection = collection()
        let plan = CataloguePlan([], pictured: [code("4532")], to: collection, from: nil, picturesOnly: true)
        let own = ItemPicture(from: .yourPhoto, added: Date())
        collection.items[1].picture = own
        collection.setPictures(plan.pictured.mapValues { _ in ItemPicture(from: .catalogue, added: Date()) })
        #expect(collection.items[1].picture == own)
    }

    @Test func picturesOnlyAddsNothingToTheList() {
        var collection = collection()
        let plan = CataloguePlan(entries, pictured: [code("4532"), code("4535")], to: collection, from: "trains.pdf", picturesOnly: true)
        #expect(plan.adding.isEmpty && plan.pictured.count == 1 && plan.confirmWords == "Add 1 picture" && plan.leftWords == nil)
        collection.add(plan)
        #expect(collection.items.count == 2 && collection.catalogue == nil)
        #expect(CataloguePlan(entries, pictured: [code("4535")], to: collection, from: nil, picturesOnly: true).isEmpty)
    }

    @Test func whatHadNoClearPictureIsSaid() {
        let empty = ItemCollection(name: "Train set", owner: "Percy")
        #expect(CataloguePlan(entries, pictured: [code("4531")], to: empty, from: nil, picturesOnly: false).leftWords?.hasPrefix("2 had no clear picture") == true)
        #expect(CataloguePlan(entries, pictured: [], to: empty, from: nil, picturesOnly: false).leftWords?.hasPrefix("No picture was clearly") == true)
        #expect(CataloguePlan(entries, pictured: Set(entries.map(\.code)), to: empty, from: nil, picturesOnly: false).leftWords == nil)
    }

    @Test func aFullCollectionTakesNoMore() {
        let full = ItemCollection(name: "Beads", owner: "Ella", items: (0..<ItemCollection.maxItems - 1).map { CollectionItem(name: "Bead \($0)") })
        let plan = CataloguePlan(entries, pictured: [], to: full, from: nil, picturesOnly: false)
        #expect(plan.adding.count == 1 && plan.noRoom == 2)
        #expect(plan.leftWords?.contains("2 more are left out") == true)
    }

    @Test func aBarcodeFindsItsThingToo() {
        let scanned = ItemCollection(name: "Train set", owner: "Percy", items: [CollectionItem(name: "Tunnel", state: .have, barcode: code("5012345678900"))])
        let plan = CataloguePlan([], pictured: [code("5012345678900")], to: scanned, from: nil, picturesOnly: true)
        #expect(plan.pictured == [scanned.items[0].id: code("5012345678900")])
    }

    @Test func aNameAndItsCodeOnTwoLinesMakeAChecklist() {
        let under = "Sidings 2026\nGoods wagon\n4531 £14.00\nSignal box\n4532\nFootbridge\n4535"
        #expect(Catalogue.entries(in: under).map(\.name) == ["Goods wagon", "Signal box", "Footbridge"])
        #expect(Catalogue.entries(in: under).first?.pricePence == 1_400)
        let over = "4531\nGoods wagon\n4532\nSignal box\n4535\nFootbridge"
        #expect(Catalogue.entries(in: over).map(\.name) == ["Goods wagon", "Signal box", "Footbridge"])
        #expect(Catalogue.entries(in: "Sidings\n4531\nCall us\n0123").isEmpty)
    }

    @Test func whereAPictureIsFromIsKept() throws {
        for from in [ItemPicture.From.yourPhoto, .catalogue, .shelfPhoto] {
            let picture = ItemPicture(from: from, added: Date(timeIntervalSince1970: 1_800_000_000))
            #expect(try JSONDecoder().decode(ItemPicture.self, from: JSONEncoder().encode(picture)) == picture)
        }
        // One from a newer build is taken for your own, and the thing it is on is still read.
        let newer = try JSONEncoder().encode(ItemPicture(from: .catalogue, added: Date()))
        let text = String(decoding: newer, as: UTF8.self).replacingOccurrences(of: "catalogue", with: "hologram")
        #expect(try JSONDecoder().decode(ItemPicture.self, from: Data(text.utf8)).from == .yourPhoto)
    }
}
