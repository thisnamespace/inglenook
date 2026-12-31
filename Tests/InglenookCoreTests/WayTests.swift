import Foundation
import Testing
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import InglenookCore

// Invented families, places and delays (rule 7). The lines and stations are real ones, since those are what can be asked about.

@Suite("How we get there, as it is said")
struct WayReaderTests {
    static func read(_ text: String, known: [String] = []) -> ReadWay? {
        WayReader.read(text) { name in known.contains(name.lowercased()) }
    }

    static func station(_ name: String) throws -> RailStation { try #require(RailStations.find(name)) }

    @Test func theWaysMichaelSaidAreRead() throws {
        let bus = try #require(WayStep.bus("43"))
        let ballet = try #require(Self.read("We get to ballet on the 43 bus"))
        #expect(ballet == ReadWay(name: "ballet", steps: [bus], problem: nil))
        // Where it ends is part of the way, so it asks where that is for.
        let line = try #require(Self.read("I take the Northern line to Moorgate, then walk."))
        #expect(line == ReadWay(name: nil, steps: [.line(.northern, to: "Moorgate"), .walk()], problem: nil))
        let drive = try #require(Self.read("we drive"))
        #expect(drive == ReadWay(name: nil, steps: [.drive()], problem: nil))
    }

    @Test(arguments: [
        ("I get the 43 bus to work", "work", "43 bus"),
        ("To get to work I take the Northern line to Moorgate then walk", "work", "Northern line to Moorgate, then walk"),
        ("We go to the shops on foot", "shops", "walk"),
        ("For ballet we drive", "ballet", "drive"),
        ("The way to work is the 43 bus then the DLR to Bank", "work", "43 bus, then DLR to Bank"),
        ("We get to football by bike", "football", "cycle"),
        ("I take the Lizzie line to work", "work", "Elizabeth line"),
        ("we take the bus number 12 to choir", "choir", "12 bus"),
        ("I usually take the N29 to work", "work", "N29 bus"),
        ("We get to Gran\u{2019}s by train from Leeds to York", "Gran's", "train from Leeds to York")
    ])
    func otherWaysOfSayingIt(said: String, name: String, words: String) throws {
        let read = try #require(Self.read(said))
        #expect(read.name == name)
        #expect(read.steps.map(\.words).joined(separator: ", then ") == words)
    }

    /// Anything not wholly understood goes on as it did before.
    @Test(arguments: [
        "We walk the dog", "I take the lift to the third floor", "We go to Spain by plane", "I get the 8.15 train from Leeds to York",
        "We drive to Gran's on Saturday", "We walk to school", "I walk to clear my head", "Do we drive to school?", "How do we get to ballet?",
        "I take my tablets then walk", "What's on tomorrow", "Add ballet at 4pm", "", "We go to ballet tomorrow by car"
    ])
    func nothingElseIsTakenForAWay(said: String) { #expect(Self.read(said) == nil) }

    @Test func goingOnFootSomewhereKnownIsAWay() throws {
        let read = try #require(Self.read("We walk to school", known: ["school"]))
        #expect(read == ReadWay(name: "school", steps: [.walk()], problem: nil))
        #expect(Self.read("We drive to swimming", known: ["swimming"])?.steps == [.drive()])
    }

    @Test func whatCannotBeOneStepIsAskedAbout() {
        #expect(Self.read("I take the Overground to work")?.problem == WayReader.whichOverground)
        #expect(Self.read("I get the train to work")?.problem == WayReader.whichStations)
    }

    @Test func theNextWordsSayWhichPlace() {
        #expect(WayReader.place(answering: "It's for work") == "work")
        #expect(WayReader.place(answering: "The ballet.") == "ballet")
        for words in ["What's on today", "how are the trains", "Ballet tomorrow", "Add milk", "It's the place where we went that time with everyone"] {
            #expect(WayReader.place(answering: words) == nil, "\(words)")
        }
    }

    /// A way opens for changing as its own words, so they have to come back as the same steps.
    @Test func everyStepIsReadBackFromItsOwnWords() throws {
        var ways: [[WayStep]] = TransitLine.allCases.map { [.line($0, to: "Sampleton"), .walk()] }
        ways += TransitLine.allCases.map { [.line($0)] }
        let bus = try #require(WayStep.bus("SL8", to: "the station"))
        ways.append([bus, .train(from: try Self.station("Hitchin"), to: try Self.station("King's Cross")), .walk(to: "the office")])
        ways.append([.drive(to: "the station"), .train(from: try Self.station("Highbury and Islington"), to: try Self.station("Harrow & Wealdstone")), .cycle()])
        let halt = try #require(RailStation(name: "Little Sampleton"))
        ways.append([.train(from: halt, to: try Self.station("Leeds"))])
        for steps in ways {
            let way = try #require(Way(name: "work", steps: steps))
            #expect(WayReader.steps(in: way.words).steps == steps, "\(way.words)")
        }
    }

    static let questions: [(String, WayQuestion)] = [
        ("How are the trains?", .all), ("How are the trains today", .all), ("Any delays?", .all), ("How's the tube this morning?", .all),
        ("Any problems getting to work?", .way("work")), ("Are there any delays on the way to ballet today?", .way("ballet")), ("Will we get to ballet on time?", .way("ballet")),
        ("How\u{2019}s the Northern line?", .line(.northern)), ("Any delays on the Victoria line today?", .line(.victoria)), ("Is the DLR running", .line(.dlr)),
        ("How's the Hammersmith & City line?", .line(.hammersmithCity)), ("Is the 43 running?", .bus("43")), ("How's the 43 bus?", .bus("43")),
        ("How do we get to ballet?", .howTo("ballet"))
    ]

    @Test(arguments: WayReaderTests.questions)
    func questionsAreRead(said: String, question: WayQuestion) { #expect(WayQuestion.read(said) == question) }

    @Test(arguments: ["How's my train set?", "Is 7 ok?", "How is 10?", "Any problems?", "Any trouble with the bins?", "Is the train set complete?", "What's the weather?",
                      "How do I make a bus out of boxes", "Any news on the bill"])
    func otherQuestionsAreNot(said: String) { #expect(WayQuestion.read(said) == nil) }
}

@Suite("Ways, as they are kept")
struct WayBookTests {
    static func way(_ name: String, _ steps: [WayStep] = [.walk()], london: Bool = false, usual: Int? = nil, tells: Bool = false) throws -> Way {
        try #require(Way(name: name, steps: steps, londonBuses: london, usualMinutes: usual, tells: tells))
    }

    static func event(_ title: String, place: String? = nil, inHours hours: Double = 1, now: Date = WayNewsTests.now) -> FamilyEvent {
        DayDetailsTests.event(title, title, now.addingTimeInterval(hours * 3600), place: place)
    }

    @Test func aWayFitsAnEventByItsTitleOrPlaceAsWholeWords() throws {
        let pool = try Self.way("the Leisure Centre")
        #expect(pool.leads(to: Self.event("Swimming", place: "Leisure centre, 12 Mill Lane")))
        #expect(!pool.leads(to: Self.event("Swimming", place: "Garden centre")))
        #expect(try !Self.way("art").leads(to: Self.event("Party")))
        #expect(try Self.way("Ballet").leads(to: Self.event("Ella: ballet class")))
    }

    @Test func theFullestNameWinsAndOneNameHasOneWay() throws {
        var book = WayBook.empty
        book.set(try Self.way("ballet", [.walk()]))
        book.set(try Self.way("ballet show", [.drive()]))
        #expect(book.way(for: Self.event("Ballet show"))?.steps == [.drive()])
        #expect(book.way(for: Self.event("Ballet"))?.steps == [.walk()])
        book.set(try Self.way("the Ballet", [.cycle()]))
        #expect(book.ways.count == 2)
        #expect(book.way(named: "Ballet")?.steps == [.cycle()])
        #expect(book.knows("choir", events: [Self.event("Choir practice")]))
        #expect(!book.knows("chess", events: [Self.event("Choir practice")]))
    }

    @Test func aBlankNameOrNoStepsIsNoWay() {
        #expect(Way(name: "  ", steps: [.walk()]) == nil)
        #expect(Way(name: "\u{1F600}", steps: [.walk()]) == nil)
        #expect(Way(name: "work", steps: []) == nil)
        #expect(Way(name: "work", steps: [.drive()], usualMinutes: 9_999)?.usualMinutes == Way.usualRange.upperBound)
    }

    @Test func aFreshInstallHasNoneAndAsksNobody() {
        #expect(Vault.fresh.ways == .empty)
        #expect(!Vault.fresh.tflStatusOn && !Vault.fresh.nationalRailOn)
        #expect(Vault.fresh.wayGuard(for: .line(.northern)).allowedHosts.isEmpty)
        #expect(Vault.fresh.wayGuard(for: .trains(from: "LDS", to: "YRK")).allowedHosts.isEmpty)
    }

    @Test func itSurvivesTheVaultAndAnOlderOneOpens() throws {
        var vault = Vault.fresh
        let bus = try #require(WayStep.bus("43"))
        vault.ways.set(try Self.way("school", [bus, .walk()], london: true, tells: true))
        vault.ways.set(try Self.way("choir", [.drive()], usual: 25))
        vault.ways.setRailKey(" abc-123_X ")
        let read = try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault))
        #expect(read.ways == vault.ways)
        #expect(read.ways.railKey == "abc-123_X")

        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(vault)) as? [String: Any])
        json["ways"] = nil
        let older = try JSONDecoder().decode(Vault.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(older.ways == .empty)
        #expect(older.travel == vault.travel)
        json["ways"] = "later"
        let odd = try JSONDecoder().decode(Vault.self, from: JSONSerialization.data(withJSONObject: json))
        #expect(odd.ways == .empty)
    }

    /// A step from a newer version drops that way, and the vault says it couldn't read all of it.
    @Test func aWayFromANewerVersionIsDroppedAndNoticed() throws {
        let text = #"{"ways":[{"id":"5B1C0E9E-0000-4000-8000-000000000001","name":"work","steps":[{"kind":"hovercraft"}]},{"id":"5B1C0E9E-0000-4000-8000-000000000002","name":"school","steps":[{"kind":"walk"}]}]}"#
        let book = try JSONDecoder().decode(WayBook.self, from: Data(text.utf8))
        #expect(book.ways.map(\.name) == ["school"])
        #expect(VaultLoss.sections["ways"] == "How we get there")
    }

    @Test func aCopyCarriesTheWaysAndNeverTheKey() throws {
        var vault = Vault.fresh
        vault.ways.set(try Self.way("work"))
        vault.ways.setRailKey("railkeycanary")
        let copy = vault.forAnotherDevice()
        #expect(copy.ways.ways == vault.ways.ways)
        #expect(copy.ways.railKey == nil)
        #expect(!String(decoding: try JSONEncoder().encode(copy), as: UTF8.self).contains("railkeycanary"))
        var other = Vault.fresh
        other.ways.setRailKey("mine")
        let restored = other.restoring(vault)
        #expect(restored.ways.railKey == "mine")
        #expect(restored.ways.ways == vault.ways.ways)
        #expect(OwnDeviceSection(rawValue: "ways") == nil)
    }

    @Test func aKeyIsOnlyWhatAKeyIsMadeOf() {
        for bad in ["two words", "key\r\nHost: evil.example", "k\u{0}y", "caf\u{E9}", String(repeating: "a", count: 300)] {
            #expect(WayBook.cleanedKey(bad) == nil)
        }
        var book = WayBook.empty
        book.setRailKey("good")
        let took = book.setRailKey("not good")
        #expect(!took && book.railKey == "good")
        book.setRailKey("")
        #expect(book.railKey == nil)
    }

    @Test func everyStationHasACodeOfItsOwn() {
        let codes = RailStations.list.map(\.0)
        #expect(Set(codes).count == codes.count)
        #expect(codes.allSatisfy { RailStation.cleaned($0) == $0 })
        #expect(RailStations.find("London King\u{2019}s Cross station")?.code == "KGX")
        #expect(RailStations.find("YRK")?.name == "York")
        #expect(RailStations.find("Little Sampleton") == nil)
        #expect(RailStations.station("Little Sampleton station")?.name == "Little Sampleton")
    }

    @Test func aCodeTypedForAStationIsUsed() throws {
        let halt = try #require(RailStation(name: "Little Sampleton")), leeds = try #require(RailStations.find("Leeds"))
        let step = WayStep.train(from: halt, to: leeds)
        #expect(Way.stationsWithNoCode(in: [step]) == ["Little Sampleton"])
        #expect(WayNews.checks(for: try Self.way("work", [step])).isEmpty)
        let coded = step.withCodes(["Little Sampleton": "lsm"])
        #expect(WayNews.checks(for: try Self.way("work", [coded])) == [.trains(from: "LSM", to: "LDS")])
        #expect(step.withCodes(["Little Sampleton": "../x"]) == step)
    }

    /// No brain is shown a way, or what is wrong on it (Michael, 30 Dec 2026).
    @Test func noBrainIsShownAWay() throws {
        for id in [ConnectorID.tflStatus, .nationalRail] {
            let manifest = ConnectorManifest.manifest(for: id)
            #expect(manifest.maxCloudVisibility == .none && manifest.ownKeyMaxCloudVisibility == .none && manifest.maxAccess == .read)
            #expect(ToolDescriptor.all.allSatisfy { $0.connector != id })
        }
        let app = try OutsideClearingSourceTests.source("Shared/Model/AppModel.swift")
        // Answered before any brain is asked, and never put in what one is shown.
        let answered = try #require(app.range(of: "await answerWay("))
        let asked = try #require(app.range(of: "try await ask(asked, feature: feature, using: settings"))
        #expect(answered.lowerBound < asked.lowerBound)
        #expect(!app.contains("vault.ways"))
        // The spoken morning may say how the trains are, and then it isn't kept with the conversation either.
        let heard = try OutsideClearingSourceTests.source("Shared/Model/AppModel+Heard.swift")
        let news = try OutsideClearingSourceTests.source("Shared/Model/AppModel+News.swift")
        #expect(heard.contains("staysHere: !wayMorning(") && news.contains("if staysHere { keepHere(id) }"))
    }
}

@Suite("Lines and trains, and what goes")
struct WayStatusTests {
    static let calendar = DayDetailsTests.calendar
    static let now = WayNewsTests.now

    static func tfl(_ id: String, _ statuses: [(Int, String?)]) -> Data {
        let list = statuses.map { status -> [String: Any] in
            var one: [String: Any] = ["statusSeverity": status.0, "statusSeverityDescription": "Something"]
            if let reason = status.1 { one["reason"] = reason }
            return one
        }
        let line: [String: Any] = ["id": id, "name": id, "lineStatuses": list]
        return (try? JSONSerialization.data(withJSONObject: [line])) ?? Data()
    }

    static func train(_ due: String, _ expected: String, cancelled: Bool = false, why: String? = nil) -> [String: Any] {
        var one: [String: Any] = ["std": due, "etd": expected, "isCancelled": cancelled]
        if let why { one[cancelled ? "cancelReason" : "delayReason"] = why }
        return one
    }

    static func board(_ trains: [[String: Any]], from: String = "Leeds", to: String = "York", notes: [String] = []) -> Data {
        let board: [String: Any] = ["locationName": from, "crs": "LDS", "filterLocationName": to, "trainServices": trains, "nrccMessages": notes.map { ["Value": $0] }]
        return (try? JSONSerialization.data(withJSONObject: board)) ?? Data()
    }

    static let trains = WayCheck.trains(from: "LDS", to: "YRK")

    static func read(_ data: Data, _ check: WayCheck = trains, names: (from: String, to: String)? = ("Leeds", "York")) throws -> WayFinding {
        try WayStatus.read(data, for: check, names: names, at: now, calendar: calendar)
    }

    // MARK: What goes

    @Test func aLineGoesByItsNameAndNothingElse() throws {
        let request = try #require(WayStatus.request(for: .line(.northern), railKey: "secret"))
        #expect(request.url?.absoluteString == "https://api.tfl.gov.uk/Line/northern/Status")
        #expect(request.httpBody == nil && request.httpMethod == "GET")
        #expect(request.value(forHTTPHeaderField: "x-apikey") == nil)
        #expect(Set((request.allHTTPHeaderFields ?? [:]).keys) == ["Accept", "User-Agent"])
        let bus = try #require(WayStatus.request(for: .bus("N29"), railKey: nil))
        #expect(bus.url?.absoluteString == "https://api.tfl.gov.uk/Line/n29/Status")
    }

    @Test func twoStationsGoByTheirCodesWithTheKeyInAHeader() throws {
        let request = try #require(WayStatus.request(for: Self.trains, railKey: "abc"))
        let url = try #require(request.url)
        #expect(url.host == "api1.raildata.org.uk")
        #expect(url.path.hasSuffix("/GetDepBoardWithDetails/LDS"))
        #expect(url.query == "numRows=10&filterCrs=YRK&filterType=to")
        #expect(request.value(forHTTPHeaderField: "x-apikey") == "abc")
        #expect(!url.absoluteString.contains("abc"))
        #expect(WayStatus.request(for: Self.trains, railKey: nil) == nil)
    }

    @Test func nothingElseCanBePutInARequest() {
        #expect(WayStatus.request(for: .bus("43/Status?home=1"), railKey: nil) == nil)
        #expect(WayStatus.request(for: .bus("../x"), railKey: nil) == nil)
        #expect(WayStatus.request(for: .trains(from: "LDS?x=1", to: "YRK"), railKey: "abc") == nil)
        #expect(WayStep.bus("bus") == nil)
        #expect(RailStation.cleaned("L/S") == nil)
    }

    @Test func eachSourceOpensOnlyItsOwnHostForALook() {
        var vault = Vault.fresh
        vault.policy.set(Grant(access: .read), for: .tflStatus)
        vault.policy.set(Grant(access: .read), for: .foodLabels)
        #expect(vault.wayGuard(for: .bus("43")).allowedHosts == [WayStatus.tflHost])
        #expect(vault.wayGuard(for: Self.trains).allowedHosts.isEmpty)
        for check in [WayCheck.line(.northern), .bus("43"), Self.trains] {
            #expect(ConnectorManifest.manifest(for: check.source).hosts == [check.host])
            // The Sent log's line doesn't name the way.
            #expect(!check.purpose.contains("43") && !check.purpose.contains("orthern") && !check.purpose.contains("LDS"))
            #expect(WayStatus.credit(for: check.source)?.hasPrefix("Powered by") == true)
        }
    }

    // MARK: TfL

    static let numbers: [(Int, RunningState)] = [(10, .good), (9, .minor), (6, .severe), (5, .partClosed), (2, .closed), (20, .night), (13, .note), (0, .changed)]

    @Test(arguments: WayStatusTests.numbers)
    func tflsNumbersAreSaidInOurWords(number: Int, state: RunningState) throws {
        let found = try Self.read(Self.tfl("northern", [(number, nil)]), .line(.northern))
        #expect(found.state == state)
        #expect(found.words.hasSuffix(".") && found.words.contains("Northern line"))
    }

    @Test func theWorstOfSeveralIsSaidWithItsReason() throws {
        let found = try Self.read(Self.tfl("43", [(9, "Roadworks"), (6, "A burst pipe on Sample Road"), (10, nil)]), .bus("43"))
        #expect(found.words == "The 43 bus has severe delays.")
        #expect(found.theirs == "A burst pipe on Sample Road")
        #expect(found.extraMinutes == 20)
    }

    @Test func anAnswerAboutAnotherLineIsNotUsed() {
        #expect(throws: WayStatus.Problem.otherPlace) { try Self.read(Self.tfl("central", [(6, nil)]), .line(.northern)) }
    }

    @Test(arguments: ["", "null", "{}", "[]", "<html>", #"[{"id":"northern"}]"#, #"[{"id":"northern","lineStatuses":[{"statusSeverity":"6"}]}]"#,
                      #"[{"id":"northern","lineStatuses":[{"statusSeverity":999}]}]"#])
    func nonsenseFromTfLIsNeverAStatus(text: String) {
        #expect(throws: WayStatus.Problem.unreadable) { try Self.read(Data(text.utf8), .line(.northern)) }
    }

    @Test func theirWordsAreMadePlainAndShort() throws {
        let nasty = "<script>alert(1)</script><p>Delays</p> &amp; more\u{202E}\u{0}\n\nsee <a href=\"https://evil.example/x\">https://evil.example/x</a> " + String(repeating: "word ", count: 400)
        let found = try Self.read(Self.tfl("northern", [(6, nasty)]), .line(.northern))
        let theirs = try #require(found.theirs)
        #expect(theirs.count <= WayStatus.longestNote + 1)
        for bad in ["<", "http", "evil", "\u{202E}", "\n", "\u{0}"] { #expect(!theirs.contains(bad)) }
        #expect(theirs.contains("Delays & more"))
        // And never said aloud.
        #expect(found.words == "The Northern line has severe delays.")
        #expect(WayStatus.plain("<b></b> ") == nil)
    }

    // MARK: National Rail

    @Test func trainsOnTimeAreGood() throws {
        let found = try Self.read(Self.board([Self.train("08:00", "On time"), Self.train("08:20", "On time")]))
        #expect(found.state == .good && found.extraMinutes == nil)
        #expect(found.words == "Trains from Leeds to York are on time.")
    }

    @Test func aLateTrainSaysHowLate() throws {
        let found = try Self.read(Self.board([Self.train("08:00", "08:12", why: "a late running train"), Self.train("08:20", "On time")]))
        #expect(found.state == .minor)
        #expect(found.words == "Trains from Leeds to York are running up to 12 minutes late.")
        #expect(found.extraMinutes == 12)
        #expect(found.theirs == "a late running train")
        // Three minutes is not news.
        #expect(try Self.read(Self.board([Self.train("08:00", "08:03")])).state == .good)
    }

    @Test func aCancelledTrainMeansWaitingForTheNext() throws {
        let found = try Self.read(Self.board([Self.train("08:00", "Cancelled", cancelled: true, why: "a fault"), Self.train("08:30", "08:35"), Self.train("09:00", "On time")]))
        #expect(found.words == "1 of the next 3 trains from Leeds to York is cancelled, and others are up to 5 minutes late.")
        #expect(found.extraMinutes == 35)
        let all = try Self.read(Self.board([Self.train("08:00", "Cancelled", cancelled: true), Self.train("08:30", "Cancelled", cancelled: true)]))
        #expect(all.state == .closed && all.extraMinutes == nil)
        #expect(all.words == "The next 2 trains from Leeds to York are all cancelled.")
    }

    @Test func timesGoRoundMidnight() throws {
        #expect(try Self.read(Self.board([Self.train("23:55", "00:10")])).extraMinutes == 15)
        #expect(RailBoard.minutes(from: 600, to: 590) == 0)
        for bad in ["24:00", "8:00", "08:60", "aa:bb", "", "08:00:00"] { #expect(RailBoard.clock(bad) == nil) }
    }

    @Test func aDelayNobodyHasTimedIsSaidAsThat() throws {
        let found = try Self.read(Self.board([Self.train("08:00", "Delayed")]))
        #expect(found.words == "Trains from Leeds to York are delayed, and National Rail doesn't say by how long.")
        #expect(found.extraMinutes == nil)
    }

    @Test func noTrainsIsNotTheSameAsAllWell() throws {
        let found = try Self.read(Self.board([], notes: ["<p>Buses replace trains.</p>"]))
        #expect(!found.state.isTrouble && found.state != .good)
        #expect(found.words.contains("no direct trains") && found.theirs == "Buses replace trains.")
    }

    /// A code typed wrongly, or wrong in our own list, is found out by the names that come back.
    @Test func anotherStationsTrainsAreNeverUsed() {
        let other = Self.board([Self.train("08:00", "On time")], from: "Lydney")
        #expect(throws: WayStatus.Problem.otherPlace) { try Self.read(other) }
        #expect(throws: WayStatus.Problem.unreadable) { try Self.read(Data("{\"trainServices\":[]}".utf8)) }
        #expect(throws: WayStatus.Problem.unreadable) { try Self.read(Data("[]".utf8)) }
    }

    @Test func londonsLongerNamesAreTheSameStations() throws {
        let data = Self.board([Self.train("08:00", "On time")], from: "Hitchin", to: "London Kings Cross")
        let found = try Self.read(data, .trains(from: "HIT", to: "KGX"), names: ("Hitchin", "King's Cross"))
        #expect(found.state == .good)
    }

    @Test func whyALookGaveNothingIsSaidPlainly() {
        #expect(WayWords.problem(BrainError.provider(status: 401, message: "secret stuff"), for: Self.trains).contains("didn't accept your key"))
        #expect(WayWords.problem(BrainError.provider(status: 500, message: "<b>x"), for: .bus("43")) == "TfL isn't answering at the moment.")
        #expect(WayWords.problem(URLError(.timedOut), for: .bus("43")).contains("didn't answer"))
    }
}

@Suite("What a problem on the way means")
struct WayNewsTests {
    /// Thursday 14 January 2027, 07:10.
    static let now = MailDatesTests.date(2027, 1, 14, 7, 10)
    static let calendar = DayDetailsTests.calendar

    static func event(_ title: String, _ h: Int, _ min: Int = 0, day: Int = 14) -> FamilyEvent {
        DayDetailsTests.event(title, title, MailDatesTests.date(2027, 1, day, h, min), place: "Sample Hall")
    }

    static func finding(_ check: WayCheck, _ state: RunningState, extra: Int? = nil, ago: TimeInterval = 0) -> WayFinding {
        WayFinding(check: check, state: state, words: WayStatus.sentence("the Northern line", state), extraMinutes: extra, at: now.addingTimeInterval(-ago))
    }

    static let northern = WayCheck.line(.northern)

    @Test func onlyTheStepsThatCanBeAskedAboutAre() throws {
        let bus = try #require(WayStep.bus("43"))
        let steps: [WayStep] = [.walk(), bus, .line(.northern), bus, .drive()]
        #expect(WayNews.checks(for: try WayBookTests.way("a", steps, london: true)) == [.bus("43"), Self.northern])
        // The 43 is another bus in every other town.
        #expect(WayNews.checks(for: try WayBookTests.way("a", steps)) == [Self.northern])
    }

    @Test func onlyTodaysWaysAreAskedAboutAndNotTooOften() throws {
        var book = WayBook.empty
        book.set(try WayBookTests.way("Work", [.line(.northern)]))
        let leeds = try #require(RailStations.find("Leeds")), york = try #require(RailStations.find("York"))
        book.set(try WayBookTests.way("Match", [.train(from: leeds, to: york)]))
        func due(_ events: [FamilyEvent], _ known: [WayCheck: WayFinding] = [:], on: Set<ConnectorID> = [.tflStatus, .nationalRail]) -> [WayCheck] {
            WayNews.due(events: events, book: book, known: known, now: Self.now, calendar: Self.calendar) { on.contains($0) }
        }
        #expect(due([Self.event("Work", 9)]) == [Self.northern])
        #expect(due([Self.event("Work", 9, day: 15)]).isEmpty)
        #expect(due([Self.event("Work", 6)]).isEmpty)
        #expect(due([Self.event("Piano", 9)]).isEmpty)
        #expect(due([Self.event("Work", 9)], on: [.nationalRail]).isEmpty)
        // Trains only once they are on the board.
        #expect(due([Self.event("Match", 9)]) == [.trains(from: "LDS", to: "YRK")])
        #expect(due([Self.event("Match", 15)]).isEmpty)
        #expect(due([Self.event("Work", 9)], [Self.northern: Self.finding(Self.northern, .good, ago: 60)]).isEmpty)
        #expect(due([Self.event("Work", 9)], [Self.northern: Self.finding(Self.northern, .good, ago: 900)]) == [Self.northern])
    }

    /// With nothing known, what counts is when it was last asked about.
    @Test func oneThatGaveNothingWaitsItsTurnToo() throws {
        var book = WayBook.empty
        book.set(try WayBookTests.way("Work", [.line(.northern)]))
        func due(triedAgo: TimeInterval, known: [WayCheck: WayFinding] = [:]) -> [WayCheck] {
            WayNews.due(events: [Self.event("Work", 9)], book: book, known: known, tried: [Self.northern: Self.now.addingTimeInterval(-triedAgo)],
                        now: Self.now, calendar: Self.calendar) { _ in true }
        }
        #expect(due(triedAgo: 60).isEmpty)
        #expect(due(triedAgo: WayNews.goodFor) == [Self.northern])
        // An old answer doesn't bring it forward.
        #expect(due(triedAgo: 60, known: [Self.northern: Self.finding(Self.northern, .good, ago: 900)]).isEmpty)
        // The clock was put back.
        #expect(due(triedAgo: -3600) == [Self.northern])
    }

    @Test func goodServiceSaysNothingAndASmallDelayOnlyCloseTo() throws {
        let way = try WayBookTests.way("Work", [.line(.northern)])
        func trouble(_ found: WayFinding, at hour: Int) -> WayTrouble? {
            WayNews.trouble(on: way, to: Self.event("Work", hour).start, travelSeconds: nil, known: [Self.northern: found], now: Self.now)
        }
        #expect(trouble(Self.finding(Self.northern, .good), at: 9) == nil)
        #expect(trouble(Self.finding(Self.northern, .minor, extra: 10), at: 9)?.extraMinutes == 10)
        #expect(trouble(Self.finding(Self.northern, .minor, extra: 10), at: 16) == nil)
        // One that lasts is said all day, with nothing allowed for it yet.
        #expect(trouble(Self.finding(Self.northern, .severe, extra: 20), at: 16)?.extraMinutes == 0)
        #expect(trouble(Self.finding(Self.northern, .closed), at: 9)?.words == "The Northern line is not running. Look for another way.")
        // Too old to say.
        #expect(trouble(Self.finding(Self.northern, .severe, ago: 3600), at: 9) == nil)
    }

    @Test func aDriveIsHeldAgainstItsUsual() throws {
        let way = try WayBookTests.way("Choir", [.drive()], usual: 25)
        #expect(WayNews.slowDrive(way, 45 * 60) == "The drive is 20 minutes longer than usual.")
        #expect(WayNews.slowDrive(way, 30 * 60) == nil)
        #expect(WayNews.slowDrive(way, nil) == nil)
        #expect(WayNews.slowDrive(way, .infinity) == nil)
        #expect(WayNews.slowDrive(try WayBookTests.way("Choir", [.drive()]), 45 * 60) == nil)
        #expect(WayNews.slowDrive(try WayBookTests.way("Far", [.drive()], usual: 200), 211 * 60) == nil)
        let slow = try #require(WayNews.trouble(on: way, to: Self.event("Choir", 9).start, travelSeconds: 45 * 60, known: [:], now: Self.now))
        // Apple Maps' time has the traffic in it already.
        #expect(slow.extraMinutes == 0 && slow.lookedAt == nil)
    }

    @Test func leaveByMovesAndSaysWhy() throws {
        let work = Self.event("Work", 9)
        let home = try #require(GeoPoint(latitude: 51.5, longitude: -0.1))
        let known = [work.id: TravelEstimate(eventID: work.id, eventStart: work.start, mode: .transit, from: home, seconds: 30 * 60, lookedUp: Self.now)]
        // The way there says by public transport, whatever the family usually does.
        let before = LeaveByPlanner.times(events: [work], estimates: known, mode: .driving, marginMinutes: 5, now: Self.now)
        #expect(before.isEmpty)
        let times = LeaveByPlanner.times(events: [work], estimates: known, mode: .driving, modes: [work.id: .transit], sooner: [work.id: 20], marginMinutes: 5, now: Self.now)
        #expect(times[work.id] == MailDatesTests.date(2027, 1, 14, 8, 5))
        let again = LeaveByPlanner.lookups(events: [work], estimates: known, mode: .driving, modes: [work.id: .transit], from: home, now: Self.now)
        #expect(again.isEmpty)
        let trouble = WayTrouble(lines: ["The Northern line has severe delays."], extraMinutes: 20, needsAnotherWay: false, findings: [])
        let clock: (Date) -> String = { BriefingBuilder.time($0, Self.calendar) }
        #expect(WayNews.line(leaveBy: times[work.id], trouble: trouble, time: clock)
            == "Leave by 08:05, 20 minutes sooner than usual. The Northern line has severe delays.")
        #expect(WayNews.line(leaveBy: times[work.id], trouble: nil, time: clock) == "Leave by 08:05")
        #expect(WayNews.line(leaveBy: nil, trouble: nil, time: clock) == nil)
        // On a device set to 12 hours.
        #expect(WayNews.line(leaveBy: times[work.id], trouble: nil, time: { _ in "8:05 AM" }) == "Leave by 8:05 AM")
    }

    @Test func theMorningSaysEachProblemOnce() {
        let trouble = WayTrouble(lines: ["The Northern line has severe delays."], extraMinutes: 20, needsAnotherWay: false, findings: [])
        let lines = WayNews.morning([(event: Self.event("Dentist", 11), trouble: trouble), (event: Self.event("Work", 9), trouble: trouble)])
        #expect(lines == ["The Northern line has severe delays, on the way to Work."])
        #expect(WayNews.morning([]).isEmpty)
    }

    /// Outside the lock: that there was a problem and when Inglenook looked, and never which line, bus or station.
    @Test func theNotificationNamesNoLineAndSaysWhenItLooked() throws {
        let work = Self.event("Work", 12)
        let trouble = WayTrouble(lines: ["The Northern line has severe delays."], extraMinutes: 0, needsAnotherWay: false, findings: [Self.finding(Self.northern, .severe)])
        func nudges(_ level: BriefingLevel, seconds: TimeInterval? = nil) -> [Nudge] {
            WayNews.nudges([(event: work, trouble: trouble)], travelSeconds: seconds.map { [work.id: $0] } ?? [:], level: level, now: Self.now, calendar: Self.calendar)
        }
        #expect(nudges(.off).isEmpty)
        let named = try #require(nudges(.details).first), plain = try #require(nudges(.summary).first)
        #expect(named.body == "At 07:10 there was a problem on the way to Work. Open Inglenook to look again.")
        #expect(plain.body == "At 07:10 there was a problem on the way to your next event. Open Inglenook to look again.")
        #expect(named.fire == MailDatesTests.date(2027, 1, 14, 10, 30))
        #expect(nudges(.details, seconds: 100 * 60).first?.fire == MailDatesTests.date(2027, 1, 14, 9))
        #expect(named.preview == .way)
        for nudge in [named, plain] { #expect(!(nudge.title + nudge.body).contains("line")) }
        #expect(NotificationPreview.way.placeholder == "Something about a journey today")
    }

    @Test func anAnswerPutsTheWorstFirstAndSaysAGoodServiceToo() {
        let good = WayFinding(check: .line(.victoria), state: .good, words: "The Victoria line has a good service.", at: Self.now)
        let words = WayWords.report([good, Self.finding(Self.northern, .severe)], problems: ["National Rail is off, so I can't look."])
        #expect(words == "The Northern line has severe delays. The Victoria line has a good service. National Rail is off, so I can't look.")
        #expect(WayWords.report([]).isEmpty)
    }

    // MARK: Opening the route

    @Test func citymapperIsGivenWhereAndWhenAndNothingElse() throws {
        let point = try #require(GeoPoint(latitude: 51.50809, longitude: -0.12804))
        let gallery = try #require(JourneyDestination(name: "Gallery", point: point))
        let zone = try #require(TimeZone(identifier: "Europe/London"))
        let summer = Date(timeIntervalSince1970: 1_815_163_200)
        let url = try #require(JourneyLink.url(for: .citymapper, to: gallery, by: .transit, arriving: summer, timeZone: zone))
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        #expect(items.map(\.name) == ["endcoord", "endname", "arrival_time"])
        #expect(items.last?.value == JourneyLink.arrivalText(summer, timeZone: zone))
        #expect(url.absoluteString.contains("%2B01:00") || url.absoluteString.contains("%2B01%3A00"))
        #expect(JourneyLink.arrivalText(Self.now, timeZone: zone) == "2027-01-14T07:10+00:00")
        // The other two have no place for a time in their links.
        for app in [JourneyApp.googleMaps, .appleMaps] {
            let link = try #require(JourneyLink.url(for: app, to: gallery, by: .transit, arriving: summer, timeZone: zone))
            #expect(link == JourneyLink.url(for: app, to: gallery, by: .transit))
        }
    }
}
