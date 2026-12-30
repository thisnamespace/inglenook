import Foundation
import Testing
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
    private static func on() -> Vault {
        var vault = Vault.fresh
        vault.policy.set(Grant(access: .read), for: .companyLogos)
        vault.companyLogos = CompanyLogosState()
        return vault
    }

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
        let company = try #require(OutsideClearingSourceTests.body(of: "private func findCompanyLogo(", in: source))
        let one = try #require(OutsideClearingSourceTests.body(of: "func findLogo(on domain: String", in: source))
        #expect(run.contains("let list = run.list") && run.contains("let domain = list[next]"))
        for word in ["PlaceTotal", "Payment", "pence", "moneyMonths", "moneyOpen", "dueItems", "billNotes", "reminders", "placeLooks", "KnownPlaces.find"] {
            #expect(!run.contains(word) && !company.contains(word) && !one.contains(word), "The run mentions \(word)")
        }
        // Only the switch's own screen starts one, never a row that shows a place.
        let starters = try RepositoryRulesTests.swiftFiles(in: ["Shared"]).filter { $0.source.contains("askForCompanyLogos(") }.map(\.path)
        #expect(Set(starters.map { $0.split(separator: "/").last.map(String.init) ?? "" }) == ["AppModel+CompanyLogos.swift", "CompanyLogosView.swift"])
        // Wi-Fi only, unless the person said otherwise, and always by way of the one company's own guard.
        #expect(one.contains("request.allowsCellularAccess = mobile") && one.contains("let networkGuard = guarded(at)")
            && one.contains("networkGuard: networkGuard") && company.contains("vault.companyLogosGuard(for: $0, of: domain)"))
        #expect(!CompanyLogosState().usesMobileData)
    }

    @Test func theLogSaysHowManyAndWhereToReadWhich() {
        let all = KnownPlaces.all.count
        #expect(CompanyLogos.sentTo(asking: all) == "\(all) companies' own sites")
        #expect(CompanyLogos.purpose(asking: all).hasPrefix("Company logos, the whole list of \(all).") && CompanyLogos.purpose(asking: all).contains("Settings, Connections"))
        #expect(CompanyLogos.purpose(asking: 3).hasPrefix("Company logos, the last 3 of the list."))
        #expect(CompanyLogos.got(212) == "Got 212 of \(all)")
    }

    // MARK: Off, and off again

    @Test func aFreshInstallMayAskNobody() throws {
        let icon = try #require(URL(string: "https://www.tesco.com/apple-touch-icon.png"))
        #expect(!Vault.fresh.companyLogosOn && Vault.fresh.companyLogosGuard(for: icon, of: "tesco.com").allowedHosts.isEmpty && Vault.fresh.companyLogos == nil)
        let manifest = ConnectorManifest.manifest(for: .companyLogos)
        #expect(manifest.hosts == KnownPlaces.all.map(\.domain), "Every site it may ask is declared, and nothing else")
        #expect(manifest.ownKeyMaxCloudVisibility == .none)
        #expect(ToolDescriptor.all.allSatisfy { $0.connector != .companyLogos })
    }

    /// One host at a time, on the site of the company being asked, and open to nothing else in Inglenook.
    @Test func eachRequestIsLetThroughToItsOwnCompanyOnly() throws {
        let vault = Self.on()
        func allowed(_ text: String, of domain: String = "tesco.com") throws -> Set<String> {
            vault.companyLogosGuard(for: try #require(URL(string: text)), of: domain).allowedHosts
        }
        #expect(try allowed("https://www.tesco.com/apple-touch-icon.png") == ["www.tesco.com"])
        #expect(try allowed("https://tesco.com/") == ["tesco.com"])
        #expect(try allowed("https://www2.hm.com/en_gb/", of: "hm.com") == ["www2.hm.com"])
        for text in ["https://www.asda.com/", "https://tesco.com.example.com/", "https://nottesco.com/", "http://www.tesco.com/", "https://www.tesco.com:8443/", "https://me@www.tesco.com/"] {
            let hosts = try allowed(text)
            #expect(hosts.isEmpty, "\(text)")
        }
        let offTheList = try allowed("https://www.example.com/", of: "example.com")
        #expect(offTheList.isEmpty)
        #expect(vault.networkGuard.allowedHosts.isEmpty, "Switching it on opens the sites to nothing else")
        // Each address on the list is a site by itself, so the check above can tell them apart.
        for place in KnownPlaces.all {
            #expect(ShopAddress.site(ofHost: "www." + place.domain) == place.domain && ShopAddress.site(ofHost: place.domain) == place.domain, "\(place.domain)")
            #expect(LogoHunt(domain: place.domain) != nil, "\(place.domain)")
        }
    }

    @Test func switchingItOffDeletesTheLogosAndTheirKey() throws {
        var vault = Self.on()
        vault.companyLogos?.fileKey = SealedPicture.newKey()
        vault.policy.set(.off, for: .companyLogos)
        vault.forgetCompanyLogos()
        #expect(vault.companyLogos == nil && !vault.companyLogosOn)
        // And the app does each of them.
        let app = try OutsideClearingSourceTests.source("Shared/Model/AppModel.swift")
        #expect(app.contains("if id == .companyLogos, grant.access == .off { forgetCompanyLogos() }") && app.contains("eraseCompanyLogos()"))
        let logos = try OutsideClearingSourceTests.source("Shared/Model/AppModel+CompanyLogos.swift")
        let forget = try #require(OutsideClearingSourceTests.body(of: "func forgetCompanyLogos()", in: logos))
        for part in ["eraseCompanyLogos()", "$0.forgetCompanyLogos()"] { #expect(forget.contains(part), "\(part)") }
    }

    /// A vault from when Logo.dev was the source: it opens, its key is gone, and the new source waits for a yes.
    @Test func aVaultWithALogoDevKeyOpensAndDropsIt() throws {
        let vault = Self.on()
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(vault)) as? [String: Any])
        json["companyLogos"] = ["apiKey": "sk_canary", "count": 12, "left": 3, "fileKey": SealedPicture.newKey().base64EncodedString()] as [String: Any]
        let opened = try JSONDecoder().decode(Vault.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(opened.companyLogos == nil && !opened.companyLogosOn)
        let kept = String(decoding: try JSONEncoder().encode(opened), as: UTF8.self)
        #expect(!kept.contains("sk_canary"))
        // No word of it is left in the app.
        for file in try RepositoryRulesTests.swiftFiles(in: RepositoryRulesTests.appFolders) {
            #expect(!file.source.contains("api.logo.dev") && !file.source.contains("img.logo.dev"), "\(file.path)")
        }
    }

    // MARK: How a run goes

    private func find(_ domain: String, _ end: LogoFind.End) -> LogoFind { LogoFind(domain: domain, end: end, bytes: 10) }

    @Test func aRunCarriesOnPastSitesThatFail() {
        var run = LogoRun(LogoBook())
        let list = run.list
        run.take(find(list[0], .logo(Data([1]))))
        run.take(find(list[1], .nothing))
        run.take(find(list[2], .noAnswer))
        #expect(run.stop == nil && run.done == 3 && run.bytes == 30)
        #expect(CompanyLogos.toAsk(run.book).first == list[2], "Not given up on until another site answers")
        run.take(find(list[3], .logo(Data([1]))))
        #expect(CompanyLogos.toAsk(run.book).first == list[4])
        run.take(find(list[4], .noAnswer))
        run.finish()
        #expect(CompanyLogos.toAsk(run.book).first == list[5] && run.book.logos.count == 2)
    }

    @Test func aLostConnectionIsNotTakenForSitesWithNoLogo() {
        var run = LogoRun(LogoBook())
        let list = run.list
        for domain in list.prefix(CompanyLogos.givesUpAfter) { run.take(find(domain, .noAnswer)) }
        #expect(run.stop == .lost)
        run.finish()
        #expect(CompanyLogos.toAsk(run.book) == list, "All of them are asked again")
        var offline = LogoRun(LogoBook())
        offline.take(find(list[0], .offline))
        #expect(offline.stop == .offline && offline.done == 0)
        #expect(LogoRun.Stop.offline.words(usingMobileData: false).contains("Wi-Fi") && !LogoRun.Stop.offline.words(usingMobileData: true).contains("Wi-Fi"))
        // Again keeps the old ones until new ones come.
        var book = LogoBook()
        book.keep(Data([1]), for: list[0])
        #expect(LogoRun(book, again: true).list == list && LogoRun(book, again: true).book.logos.count == 1 && LogoRun(book).list.count == list.count - 1)
    }

    @Test func eachTroubleIsTakenForWhatItIs() {
        func web(_ code: Int) -> NSError { NSError(domain: NSURLErrorDomain, code: code) }
        #expect(CompanyLogos.trouble(BrainError.provider(status: 404, message: "")) == .notThere)
        #expect(CompanyLogos.trouble(BrainError.provider(status: 403, message: "")) == .leftAlone)
        #expect(CompanyLogos.trouble(BrainError.provider(status: 429, message: "")) == .leftAlone)
        #expect(CompanyLogos.trouble(CompanyLogos.LedAway()) == .notThere)
        #expect(CompanyLogos.trouble(web(NSURLErrorNotConnectedToInternet)) == .offline)
        #expect(CompanyLogos.trouble(web(NSURLErrorTimedOut)) == .timedOut)
        #expect(CompanyLogos.trouble(web(NSURLErrorCannotFindHost)) == .noAnswer)
        #expect(CompanyLogos.trouble(web(NSURLErrorCancelled)) == .stopped && CompanyLogos.trouble(CancellationError()) == .stopped)
        #expect(CompanyLogos.trouble(NetworkGuardError.hostNotAllowed("www.tesco.com")) == .stopped)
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
        var vault = Self.on()
        vault.companyLogos?.count = 12
        vault.companyLogos?.usesMobileData = true
        let back = try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault))
        #expect(back.companyLogos == vault.companyLogos && back.companyLogosOn)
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

    /// The person's own photo of a place (Michael's decision, 30 Dec 2026): off to start with, and gone with Remove, with
    /// another picture for the place, or with the switch.
    @Test func aPhotoForAPlaceIsKeptOnlyWhileItIsWanted() throws {
        let place = "harbour cinema", photo = PlaceLook(photo: Data([7, 7]))
        var store = MoneyStore()
        store.setLook(photo, for: place)
        #expect(store.looks == nil, "Off until switched on")
        store.setUsesPhotos(true)
        store.setLook(photo, for: place)
        #expect(store.looks?.byPlace[place] == photo && photo.tile == nil)
        let back = try JSONDecoder().decode(MoneyStore.self, from: JSONEncoder().encode(store))
        #expect(back == store)
        store.setLook(nil, for: place)
        #expect(store.looks?.byPlace.isEmpty == true && store.looks?.usesPhotos == true)
        store.setLook(photo, for: place)
        store.setLook(PlaceLook(symbol: "star.fill", colour: .teal), for: place)
        #expect(store.looks?.byPlace[place]?.photo == nil, "A symbol takes its place")
        store.setLook(photo, for: "quayside gifts")
        store.setUsesPhotos(false)
        #expect(store.looks?.byPlace.keys.sorted() == [place], "The symbol stays, the photo goes")
        store.setLook(nil, for: place)
        #expect(store.looks == nil)
        // It is never drawn from as it came: the app cuts it square and draws it again first.
        let logos = try OutsideClearingSourceTests.source("Shared/Model/AppModel+CompanyLogos.swift")
        let taking = try #require(OutsideClearingSourceTests.body(of: "func setPlacePhoto(", in: logos))
        #expect(taking.contains("PlacePicture.photo(from: photo)"))
    }

    /// A logo once looked up at Logo.dev is left out, and what stands beside it is read.
    @Test func aLogoLookedUpBeforeIsLeftOut() throws {
        let old = #"{"byPlace":{"harbour cinema":{"logo":"AQ=="},"quayside gifts":{"symbol":"star.fill","colour":"teal"}}}"#
        let looks = try JSONDecoder().decode(PlaceLooks.self, from: Data(old.utf8))
        #expect(looks.byPlace.keys.sorted() == ["quayside gifts"] && !looks.usesPhotos)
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

    // MARK: No company's logo is in the repository

    /// Names and web addresses only. A picture in an asset catalogue, or a drawing, would be somebody's trade mark.
    @Test func noFileIsNamedAfterACompanyOnTheList() throws {
        // "home.bargains" is a company, and "home" is only a word.
        let names = Set(KnownPlaces.all.filter { $0.domain.count > 6 }.map { String($0.domain.split(separator: ".")[0]) }).subtracting(["home"])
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
