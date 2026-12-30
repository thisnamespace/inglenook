import Foundation
import Testing
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import InglenookCore

/// Telling a place at a glance (Michael, 30 Dec 2026): matching a statement's words to the fixed list, the tiles that are
/// always there, and that asking for logos says nothing about where anybody spends.
@Suite("Company logos: which place is it")
struct KnownPlacesTests {
    static let lines: [(String, String?)] = [
        // The ways a statement writes one.
        ("TESCO STORES 3021", "Tesco"), ("CARD PAYMENT TO TESCO PFS 2231 ON 12 DEC", "Tesco"), ("WWW.TESCO.COM", "Tesco"), ("Tesco", "Tesco"),
        ("TESCO MOBILE", "Tesco Mobile"), ("SAINSBURY'S S/MKT", "Sainsbury's"), ("SAINSBURY\u{2019}S 0412", "Sainsbury's"), ("M&S SIMPLY FOOD", "Marks & Spencer"),
        ("MARKS&SPENCER PLC", "Marks & Spencer"), ("B & Q 1221", "B&Q"), ("AMAZON.CO.UK*AB12", "Amazon"), ("AMZNPRIME UK*1", "Amazon Prime"),
        ("UBER *TRIP", "Uber"), ("UBER   *EATS", "Uber Eats"), ("CO-OP GROUP 123", "Co-op"), ("DOMINO'S PIZZA", "Domino's"), ("CAFFÈ NERO", "Caffè Nero"),
        ("CARD FACTORY 22", "Card Factory"), ("THE WORKS", "The Works"), ("APPLE.COM/BILL", "Apple"), ("DD EE LIMITED", "EE"), ("E.ON NEXT LTD", "E.ON"),
        ("Sky TV", "Sky"), ("BOOTS 1234", "Boots"), ("NEXT RETAIL LTD", "Next"), ("THREE 0800", "Three"), ("JOHN LEWIS 0044", "John Lewis"),
        // Money taken for someone else.
        ("PAYPAL *SPOTIFY", "Spotify"), ("GOOGLE *YouTube", "YouTube"), ("PAYPAL *OTTILIESHOP", "PayPal"), ("SUMUP *GREGGS", "Greggs"),
        // The fuel station, and not everyone with a shell.
        ("SHELL 1234 SEATON", "Shell"), ("Shell", "Shell"), ("SHELL SHOP SEATON", nil), ("SHELL BAY CAFE", nil), ("PAYPAL *SHELL SHOP", "PayPal"),
        // A word others use too.
        ("THREE BEARS TOYS", nil), ("NEXT DOOR CAFE", nil), ("ICELAND HOLIDAYS", nil), ("SKY LARK TOYS", nil), ("BOOTS AND SADDLES", nil),
        ("JOHN LEWIS PLUMBING", nil), ("COSTA DEL SOL VILLAS", nil), ("APPLE BLOSSOM NURSERY", nil), ("BP GARAGE HILL", nil), ("PRET 2 GO", nil),
        ("HALIFAX TAXIS", nil), ("M AND S BUILDERS", nil), ("MCDONALD PLUMBING", nil), ("THE RANGE COOKER REPAIRS", nil),
        // Whole words only, and only at the start.
        ("ASDALE JOINERY", nil), ("LIDLINGTON VILLAGE HALL", nil), ("OLD TESCO CAR PARK", nil), ("QUAYSIDE GIFTS", nil), ("", nil), ("4417", nil)
    ]

    @Test(arguments: lines) func aStatementsWordsAreMatchedOnlyWhenPlain(line: String, name: String?) {
        #expect(KnownPlaces.find(line)?.name == name)
    }

    @Test func everyLineOfTheListIsReadAndNothingIsThereTwice() {
        let lines = KnownPlaces.table.split(separator: "\n")
        #expect(KnownPlaces.all.count == lines.count && lines.count > 200 && lines.count <= CompanyLogos.most)
        #expect(Set(KnownPlaces.all.map(\.domain)).count == KnownPlaces.all.count)
        #expect(Set(KnownPlaces.all.map { $0.name.lowercased() }).count == KnownPlaces.all.count)
        let patterns = KnownPlaces.entries.flatMap(\.patterns)
        #expect(Set(patterns.map(\.words)).count == patterns.count, "Two places with the same words")
        #expect(patterns.allSatisfy { !$0.words.isEmpty })
        for line in lines {
            let parts = line.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
            #expect(parts.count == 4 && (parts[2] == "-" || MoneyCategory(rawValue: parts[2])?.isSpending == true), "\(line)")
        }
        for place in KnownPlaces.all {
            #expect(place.domain == place.domain.lowercased() && place.domain.contains(".") && !place.domain.contains("/") && !place.domain.contains(" "), "\(place.domain)")
        }
    }

    /// Each is found by its own name, however common the word.
    @Test func everyPlaceIsFoundByEachOfItsOwnWords() {
        for entry in KnownPlaces.entries {
            for pattern in entry.patterns { #expect(KnownPlaces.find(pattern.words.joined(separator: " ")) == entry.place, "\(pattern.words)") }
        }
    }

    @Test func aKnownPlaceHasABetterNameAndAFirstKind() {
        #expect(PayeeRules.guess(payee: "DELIVEROO") == .eatingOut && PayeeRules.guess(payee: "SHELL 1234") == .transport)
        // Told already by its words, so the list isn't asked.
        #expect(PayeeRules.guess(payee: "COSTA COFFEE") == .eatingOut && PayeeRules.guess(payee: "NETFLIX") == .subscriptions)
        // A bank, and a shop that sells food and clothes, are left for the person.
        #expect(PayeeRules.guess(payee: "MONZO") == .other && PayeeRules.guess(payee: "M&S SIMPLY FOOD") == .other)
        #expect(PayeeRules.guess(payee: "SHELL SHOP SEATON") == .shopping && PayeeRules.guess(payee: "QUAYSIDE TRADING") == .other)
        func paid(_ payee: String) -> Payment {
            Payment(origin: .bill(payee), day: SavingsTests.day(12, 1), payee: payee, pence: -500, kind: .card)
        }
        let places = StatementWork.places(["DELIVEROO 77", "ESSO NORTH ROAD", "ESSO SOUTH ROAD", "QUAYSIDE TRADING"].map(paid), categories: [:])
        // Two of one name keep the statement's words, or nobody could tell them apart.
        #expect(Set(places.map(\.name)) == ["Deliveroo", "ESSO NORTH ROAD", "ESSO SOUTH ROAD", "QUAYSIDE TRADING"])
        #expect(Set(places.compactMap { PlaceFace($0).domain }) == ["deliveroo.co.uk", "esso.co.uk"], "One company is one logo, whatever name it is under")
    }

    /// An account named after a bank is still the family's own, so money paid into it isn't spending.
    @Test func anAccountNamedAfterABankIsStillYourOwn() {
        let line = StatementLine(id: 0, day: SavingsTests.day(12, 1), description: "MONZO", pence: -5_000, kind: .card)
        #expect(MoneyMonths.markingOwn(Statement(layout: "", lines: [line]), accounts: ["Monzo"]).lines.first?.kind == .transfer)
    }
}

@Suite("Company logos: the tile that is always there")
struct PlaceTileTests {
    @Test func whiteReadsOnEveryColour() {
        for colour in TileColour.allCases { #expect(colour.colour.contrast(with: LookColour("#FFFFFF")) >= 4.5, "\(colour)") }
        #expect(Set(TileColour.allCases.map(\.colour)).count == TileColour.allCases.count)
    }

    @Test func aNameHasTheSameTileEveryTime() {
        // Spelt out, so a change to how it is worked out is seen: every tile on every phone would change with it.
        #expect(PlaceTile(name: "Quayside Gifts").sign == .letters("QG"))
        #expect(PlaceTile(name: "Quayside Gifts").colour == TileColour.of("quayside gifts") && TileColour.of("quayside gifts") == TileColour.of("Quayside Gifts"))
        #expect(PlaceTile(name: "QUAYSIDE GIFTS LTD 0042") == PlaceTile(name: "Quayside Gifts"))
        #expect(PlaceTile(name: "  ").sign == .symbol("tag.fill"))
        let colours = Set((0..<60).map { TileColour.of("Shop \($0)") })
        #expect(colours.count > 6 && !colours.contains(.slate), "They hardly differ")
    }

    @Test func everyKindHasASymbolAndAColour() {
        let kinds = MoneyCategory.allCases.filter { $0.isSpending && ![.cash, .fees, .other].contains($0) }
        #expect(Set(kinds.map(\.tileColour)).count == kinds.count, "Two kinds share a colour")
        #expect(Set(MoneyCategory.allCases.map(\.symbol)).count == MoneyCategory.allCases.count, "Two kinds share a symbol")
        #expect(Set(MoneyGroup.allCases.map(\.tile)).count == MoneyGroup.allCases.count)
        #expect(Set(DueKind.allCases.map(\.tile)).count == DueKind.allCases.count)
    }

    @Test func whatStandsForEachThing() {
        #expect(PlaceFace(payee: "CORNER SHOP").tile == MoneyCategory.groceries.tile && PlaceFace(payee: "CORNER SHOP").domain == nil)
        #expect(PlaceFace(payee: "QUAYSIDE GIFTS").tile.sign == .letters("QG") && PlaceFace(payee: "QUAYSIDE GIFTS").key == "quayside gifts")
        #expect(PlaceFace(payee: "QUAYSIDE GIFTS", category: .leisure).tile == MoneyCategory.leisure.tile, "The person's own choice of kind shows")
        #expect(PlaceFace(kind: .bill, names: ["Council tax"]).tile == MoneyCategory.household.tile)
        #expect(PlaceFace(kind: .bill, names: ["Ottilie's flute"]).tile == DueKind.bill.tile && PlaceFace(kind: .mot, names: ["MOT for the car"]).tile == DueKind.mot.tile)
        let bill = SavingsTests.bill("Films", 1_099, words: "netflix")
        #expect(PlaceFace(bill).domain == "netflix.com" && PlaceFace(bill).key == "netflix", "By the statement's words for it")
        #expect(PlaceFace(account: "Monzo").domain == "monzo.com" && PlaceFace(account: "Joint account").domain == nil)
    }
}

@Suite("Company logos: what is asked for, and what is kept")
struct CompanyLogosTests {
    // MARK: Nothing of the family's changes what is asked

    @Test func theWholeListIsAskedForInItsOwnOrder() {
        let list = KnownPlaces.all.map(\.domain)
        #expect(CompanyLogos.toAsk(LogoBook()) == list)
        // Carrying on leaves out what was answered, with a logo or without, and keeps the order.
        var book = LogoBook()
        book.keep(Data([1]), for: list[0])
        book.keep(nil, for: list[2])
        let rest = [list[1]] + Array(list[3...])
        #expect(CompanyLogos.toAsk(book) == rest)
        // Again is the whole of it, with the old ones there until the new ones come.
        book.askAgain()
        #expect(CompanyLogos.toAsk(book) == list && book.logos.count == 1)
        // Nothing but the list can get in.
        book.keep(Data([1]), for: "quayside-gifts.example")
        #expect(book.logos.count == 1)
    }

    /// The vault of a family with bills, statements and choices of its own asks for the same thing in the same words as a
    /// new one: nothing in it reaches the list, and the code that asks is given none of it.
    @Test func theRunIsNeverHandedAPaymentAPlaceOrABill() throws {
        let source = try OutsideClearingSourceTests.source("Shared/Model/AppModel+CompanyLogos.swift")
        let run = try #require(OutsideClearingSourceTests.body(of: "private func runCompanyLogos(again: Bool) async", in: source))
        #expect(run.contains("let list = CompanyLogos.toAsk(book)") && run.contains("for domain in list"))
        for word in ["PlaceTotal", "Payment", "pence", "moneyMonths", "moneyOpen", "dueItems", "billNotes", "reminders", "placeLooks", "KnownPlaces.find"] {
            #expect(!run.contains(word), "The run mentions \(word)")
        }
        // Only the switch's own screen starts one, never a row that shows a place.
        let starters = try RepositoryRulesTests.swiftFiles(in: ["Shared"]).filter { $0.source.contains("askForCompanyLogos(") }.map(\.path)
        #expect(Set(starters.map { $0.split(separator: "/").last.map(String.init) ?? "" }) == ["AppModel+CompanyLogos.swift", "CompanyLogosView.swift"])
    }

    @Test func aRequestHoldsTheAddressAndTheKeyAndNothingElse() throws {
        let request = try #require(CompanyLogos.request(domain: "tesco.com", key: "sk_test"))
        #expect(request.url?.absoluteString == "https://api.logo.dev/v2/brands/logo?domain=tesco.com" && request.httpBody == nil)
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer sk_test")
        let named = try #require(CompanyLogos.request(name: "quayside gifts", key: "sk_test"))
        #expect(named.url?.query == "name=quayside%20gifts")
        #expect(CompanyLogos.purpose(asking: KnownPlaces.all.count).contains("the whole list of \(KnownPlaces.all.count)"))
        #expect(CompanyLogos.purpose(asking: 3) == "Company logos, the last 3 of the list")
    }

    @Test func onlyLogoDevsOwnPictureIsFollowed() throws {
        func read(_ text: String) -> CompanyLogos.Answer { CompanyLogos.read(Data(text.utf8)) }
        guard case let .picture(url) = read(#"{"data":{"status":"ready","url":"https://img.logo.dev/assets/abc?size=600"}}"#) else {
            Issue.record("The picture wasn't read")
            return
        }
        #expect(url.absoluteString == "https://img.logo.dev/assets/abc?size=128&format=jpg")
        #expect(CompanyLogos.request(picture: url).value(forHTTPHeaderField: "Authorization") == nil, "The key goes to the first address only")
        #expect(read(#"{"data":{"object":"image","status":"not_indexed"}}"#) == .notYet)
        for other in [#"{"data":{"url":"https://example.com/a.jpg"}}"#, #"{"data":{"url":"http://img.logo.dev/a"}}"#, #"{"data":{"url":"https://img.logo.dev:8443/a"}}"#,
                      #"{"data":{"url":"https://me@img.logo.dev/a"}}"#, #"{"data":{}}"#, "not json"] {
            #expect(read(other) == .nothing, "\(other)")
        }
        #expect(CompanyLogos.isPicture(Data([0xFF, 0xD8, 0xFF, 0xE0])) && !CompanyLogos.isPicture(Data("<svg>".utf8)))
        #expect(!CompanyLogos.isPicture(Data([0xFF, 0xD8, 0xFF]) + Data(count: 300_000)))
    }

    @Test func theWrongKindOfKeyIsSaidSo() throws {
        #expect(try CompanyLogos.key(typed: " sk_abc \n") == "sk_abc")
        #expect(throws: CompanyLogos.KeyProblem.publishable) { try CompanyLogos.key(typed: "pk_abc") }
        #expect(throws: CompanyLogos.KeyProblem.missing) { try CompanyLogos.key(typed: "  ") }
        #expect(CompanyLogos.stops(status: 402) != nil && CompanyLogos.stops(status: 404) == nil && CompanyLogos.stops(status: 500) == nil)
    }

    // MARK: Off, and off again

    @Test func aFreshInstallMayAskNobody() {
        #expect(!Vault.fresh.companyLogosOn && Vault.fresh.companyLogosGuard.allowedHosts.isEmpty && Vault.fresh.companyLogos == nil)
        var vault = Vault.fresh
        vault.policy.set(Grant(access: .read), for: .companyLogos)
        #expect(vault.companyLogosGuard.allowedHosts == ["api.logo.dev", "img.logo.dev"])
        #expect(ConnectorManifest.manifest(for: .companyLogos).ownKeyMaxCloudVisibility == .none)
        #expect(ToolDescriptor.all.allSatisfy { $0.connector != .companyLogos })
    }

    @Test func switchingItOffDeletesTheLogosAndTheKey() throws {
        var vault = Vault.fresh
        vault.policy.set(Grant(access: .read), for: .companyLogos)
        var state = CompanyLogosState()
        state.apiKey = "sk_canary"
        state.fileKey = SealedPicture.newKey()
        vault.companyLogos = state
        vault.policy.set(.off, for: .companyLogos)
        vault.forgetCompanyLogos()
        #expect(vault.companyLogos == nil && vault.companyLogosGuard.allowedHosts.isEmpty)
        let kept = String(decoding: try JSONEncoder().encode(vault), as: UTF8.self)
        #expect(!kept.contains("sk_canary"))
        // One looked up for a place goes as the money lock next opens. What the person drew stays.
        var store = MoneyStore()
        store.setLook(PlaceLook(logo: Data([1])), for: "harbour cinema")
        store.setLook(PlaceLook(symbol: "star.fill", colour: .teal), for: "quayside gifts")
        store.forgetLogos()
        #expect(store.looks?.byPlace.keys.sorted() == ["quayside gifts"])
        // And the app does each of them.
        let app = try OutsideClearingSourceTests.source("Shared/Model/AppModel.swift")
        #expect(app.contains("if id == .companyLogos, grant.access == .off { forgetCompanyLogos() }") && app.contains("eraseCompanyLogos()"))
        let logos = try OutsideClearingSourceTests.source("Shared/Model/AppModel+CompanyLogos.swift")
        let forget = try #require(OutsideClearingSourceTests.body(of: "func forgetCompanyLogos()", in: logos))
        for part in ["eraseCompanyLogos()", "$0.forgetCompanyLogos()", "$0.forgetLogos()"] { #expect(forget.contains(part), "\(part)") }
        #expect(try OutsideClearingSourceTests.source("Shared/Model/AppModel+Money.swift").contains("if !vault.companyLogosOn { open.store.forgetLogos() }"))
    }

    // MARK: Kept

    @Test func theFileOpensOnlyWithItsKeyAndHoldsNoNameOutside() throws {
        var book = LogoBook()
        book.keep(Data([1, 2, 3]), for: "tesco.com")
        let key = SealedPicture.newKey(), sealed = try book.sealed(key: key)
        #expect(try LogoBook.open(sealed, key: key) == book)
        #expect(throws: LogoBook.Problem.cannotOpen) { try LogoBook.open(sealed, key: SealedPicture.newKey()) }
        #expect(throws: LogoBook.Problem.badKey) { try book.sealed(key: Data([1])) }
        #expect(sealed.range(of: Data("tesco".utf8)) == nil)
    }

    @Test func itIsThisDevicesOwnAndAnOlderVaultOpens() throws {
        var vault = Vault.fresh
        vault.policy.set(Grant(access: .read), for: .companyLogos)
        vault.companyLogos = CompanyLogosState()
        vault.companyLogos?.apiKey = "sk_canary"
        vault.companyLogos?.count = 12
        #expect(try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault)).companyLogos == vault.companyLogos)
        #expect(vault.forAnotherDevice().companyLogos == nil)
        // A copy neither brings a switch nor takes the one that is here.
        #expect(vault.restoring(.fresh).companyLogos == vault.companyLogos && vault.restoring(.fresh).companyLogosOn)
        #expect(!Vault.fresh.restoring(vault).companyLogosOn)
        #expect(OwnDeviceSection(rawValue: "companyLogos") == nil)
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(vault)) as? [String: Any])
        json["companyLogos"] = nil
        #expect(try JSONDecoder().decode(Vault.self, from: JSONSerialization.data(withJSONObject: json)).companyLogos == nil)
        json["companyLogos"] = "later"
        #expect(try JSONDecoder().decode(Vault.self, from: JSONSerialization.data(withJSONObject: json)).companyLogos == nil)
    }

    @Test func aPictureForAPlaceIsOnlyInTheMoneyLocksFile() throws {
        var store = MoneyStore()
        let before = String(decoding: try JSONEncoder().encode(store), as: UTF8.self)
        #expect(!before.contains("looks"))
        store.setLook(PlaceLook(symbol: "star.fill", colour: .teal), for: "quayside gifts")
        #expect(try JSONDecoder().decode(MoneyStore.self, from: JSONEncoder().encode(store)) == store)
        #expect(store.looks?.byPlace["quayside gifts"]?.tile == PlaceTile(symbol: "star.fill", colour: .teal))
        // One from a newer build is left out, and the money beside it still opens.
        let text = String(decoding: try JSONEncoder().encode(store), as: UTF8.self).replacingOccurrences(of: "\"teal\"", with: "\"ultraviolet\"")
        #expect(try JSONDecoder().decode(MoneyStore.self, from: Data(text.utf8)).looks?.byPlace.isEmpty == true)
        store.setLook(nil, for: "quayside gifts")
        #expect(store.looks == nil)
        #expect(PlaceLook(symbol: "not.a.symbol", colour: .teal).tile == nil)
        #expect(Set(PlaceLooks.symbols.map(\.name)).count == PlaceLooks.symbols.count)
    }

    @Test func monthsAreAddedUpOnceWhenMorePlacesAreKnown() throws {
        var store = try SavingsTests.locked()
        let before = try #require(store.months)
        store.addUpWithNewRules(bills: [])
        let after = try #require(store.months)
        #expect(store.rules == PayeeRules.version && after.months == before.months)
        let again = store
        store.addUpWithNewRules(bills: SavingsTests.bills)
        #expect(store == again, "Only the once")
    }

    // MARK: One place by its name

    @Test func aNameIsLookedUpOnlyWhereATillGaveItAndItSaysNothingPrivate() {
        let shield = Vault.fresh.appShield(now: Date(timeIntervalSince1970: 1_798_000_000)), day = SavingsTests.day(12, 1)
        func may(_ payee: String, _ origin: PaymentOrigin = .kept(UUID(), account: "Puffin card"), _ kind: PaymentKind = .card) -> Bool {
            CompanyLogos.mayLookUp(payee, payments: [Payment(origin: origin, day: day, payee: payee, pence: -500, kind: kind)], shield: shield)
        }
        #expect(may("SPARROW AND SONS 0042") && may("SPARROW AND SONS", .spent(UUID(), card: "Puffin card")))
        #expect(!may("TESCO STORES 3021"), "On the list, so it is never asked for by itself")
        #expect(!may("SPARROW AND SONS", .spent(UUID(), card: nil)), "Typed by hand")
        #expect(!may("WREN BUILDING", .kept(UUID(), account: "Joint account"), .other), "A bank transfer may be to a person")
        #expect(!may("MEADOW FERTILITY CLINIC") && !may("ST CLARE CHURCH"))
        #expect(!CompanyLogos.mayLookUp("SPARROW AND SONS", payments: [], shield: shield))
    }

    // MARK: No company's logo is in the repository

    /// Names and web addresses only. A picture in an asset catalogue, or a drawing, would be somebody's trade mark.
    @Test func noFileIsNamedAfterACompanyOnTheList() throws {
        let names = Set(KnownPlaces.all.filter { $0.domain.count > 6 }.map { String($0.domain.split(separator: ".")[0]) })
        for folder in ["Shared", "Assets", "Widget", "Tests", "UITests"] {
            let root = RepositoryRulesTests.repo.appendingPathComponent(folder)
            guard let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else { continue }
            while let next = walker.nextObject() {
                guard let file = next as? URL, ["png", "jpg", "jpeg", "svg", "pdf", "webp", "imageset"].contains(file.pathExtension.lowercased()) else { continue }
                let name = file.deletingPathExtension().lastPathComponent.lowercased()
                #expect(!names.contains(name), "\(file.path) is named after a company")
            }
        }
    }
}
