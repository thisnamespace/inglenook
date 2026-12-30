import Foundation
import Testing
@testable import InglenookCore

/// A picture pinned to the screens at home. The home is played here, every picture is made byte by byte, and every name,
/// number and address is invented.
@Suite("Pictures pinned at home")
struct HomePinTests {
    static let now = HomeLinkTests.now
    static let calendar = HomeLinkTests.calendar

    /// An adult's phone, linked to a home with two screens that lets it pin.
    static func linked(also: Set<String> = ["pin"]) throws -> (phone: HomeLinkState, home: PretendHome) {
        var (phone, home) = try HomeLinkTests.linked()
        phone.choose { $0 = HomeLinkChoices() }
        home.things = PretendHome.seaview(now: now)
        home.things.also = also
        home.extras.calendar = calendar
        home.extras.pins.screens = [HomePinScreen(id: "kitchen", name: "Kitchen screen"), HomePinScreen(id: "hall", name: "Hall")]
        return (phone, home)
    }

    static func look(_ phone: inout HomeLinkState, _ home: inout PretendHome, now: Date = HomePinTests.now) throws -> HomePins {
        try HomeLinkAnswer.read(HomePins.self, from: try HomeLinkTests.ask(.pin, HomePinChange.read(), &phone, &home, now: now))
    }

    static func change(_ change: HomePinChange, once: String = UUID().uuidString, _ phone: inout HomeLinkState, _ home: inout PretendHome) throws -> HomePins {
        try HomeLinkAnswer.read(HomePins.self, from: try HomeLinkTests.ask(.pin, try change.plain(once: once), &phone, &home))
    }

    static func picture(_ note: String = "", width: Int = 40) throws -> HomePinPicture {
        try #require(HomePinPicture(drawn: FoodPhotoTests.photo(width: width, note: note)))
    }

    static func ready(in pins: HomePins, draft: UUID = UUID(), title: String = "Swimming gala", until: String? = "2027-01-14", screens: Set<String> = ["kitchen"],
                      looked: Bool = true) throws -> HomePinToSend {
        try HomePinToSend(try Self.picture(), draft: draft, title: title, until: until, screens: screens, looked: looked, in: pins, now: now, calendar: calendar)
    }

    // MARK: The same bytes on both sides

    @Test func theVectorOpensAndReadsAsWritten() throws {
        let V = HomeLinkVectors.self
        let home = HomeLinkKeys(seal: HomeLinkTests.hex(V.homeSealPrivate), sign: HomeLinkTests.hex(V.homeSignPrivate))
        let phone = HomeLinkKeys(seal: HomeLinkTests.hex(V.phoneSealPrivate), sign: HomeLinkTests.hex(V.phoneSignPrivate))
        let sent = try JSONDecoder().decode(HomeLinkEnvelope.self, from: Data(V.pinEnvelope.utf8))
        #expect(sent.kind == .pin && sent.kind.path == "/api/inglenook/phone/pin")
        #expect(HomeLinkSeal.header(.toHome, kind: .pin, phone: sent.phone, n: sent.n, t: sent.t) == Data(V.pinHeader.utf8))
        let theirs = try phone.publicKeys()
        let opened = try HomeLinkSeal.open(sent, .toHome, from: theirs, with: home)
        #expect(opened == Data(V.pinPlain.utf8))

        // What this version writes is what it holds.
        let held = try JSONDecoder().decode(HomePinChange.Body.self, from: opened)
        let jpeg = try #require(held.jpeg.flatMap(HomeLinkSeal.data))
        let picture = try #require(HomePinPicture(drawn: jpeg))
        #expect(picture.width == 16 && picture.height == 12 && picture.bytes == jpeg)
        let draft = try #require(UUID(uuidString: "0f9d2c4b-7a61-4d3e-8b5c-1e2f3a4b5c6d"))
        let pins = HomePins(pins: [], screens: [HomePinScreen(id: "kitchen", name: "Kitchen"), HomePinScreen(id: "hall", name: "Hall")])
        let pin = try HomePinToSend(picture, draft: draft, title: "Swimming gala", until: "2027-01-14", screens: ["kitchen"], looked: true, in: pins,
                                    now: Self.now, calendar: Self.calendar)
        let written = try HomePinChange.put(pin).plain(once: "6c1e9f0a-2b4d-4e8f-9a7b-3c5d7e9f1a2b")
        let ours = try #require(JSONSerialization.jsonObject(with: written) as? NSDictionary)
        let wanted = try #require(JSONSerialization.jsonObject(with: opened) as? NSDictionary)
        #expect(ours == wanted)
    }

    // MARK: Putting up and taking down

    @Test func aPictureGoesUpOnceAndComesDown() throws {
        var (phone, home) = try Self.linked()
        var pins = try Self.look(&phone, &home)
        #expect(pins.pins.isEmpty && pins.screens.map(\.name) == ["Kitchen screen", "Hall"] && pins.most == 12 && pins.result == nil)

        let change = HomePinChange.put(try Self.ready(in: pins))
        #expect(!change.isSeen(in: pins))
        pins = try Self.change(change, once: "one", &phone, &home)
        #expect(pins.result?.ok == true && pins.result?.again == nil && change.isSeen(in: pins))
        // The answer was lost, and it is asked for again with the same word.
        pins = try Self.change(change, once: "one", &phone, &home)
        #expect(pins.result?.again == true && pins.pins.count == 1)
        let up = try #require(pins.pins.first)
        #expect(up.name == "Swimming gala" && up.from == "Robin's iPhone" && up.canTakeDown)
        #expect(up.about(in: pins, calendar: Self.calendar) == "Comes down after 14 January. On Kitchen screen. From Robin's iPhone.")

        // The home shows the very bytes that were on this phone's screen.
        let answer = try HomeLinkTests.ask(.pin, try HomePinChange.picture(up.id), &phone, &home)
        let sent = try Self.picture()
        #expect(try HomePinChange.picture(from: answer) == sent.bytes)

        let down = HomePinChange.takeDown(up.id)
        pins = try Self.change(down, &phone, &home)
        #expect(pins.pins.isEmpty && down.isSeen(in: pins) && pins.result?.ok == true)
        // Somebody else had it down first: that is what was wanted.
        pins = try Self.change(down, &phone, &home)
        #expect(pins.result?.ok == true)
    }

    @Test func itComesDownAfterItsLastDay() throws {
        var (phone, home) = try Self.linked()
        let pins = try Self.look(&phone, &home)
        _ = try Self.change(.put(try Self.ready(in: pins, until: "2026-12-31")), &phone, &home)
        _ = try Self.change(.put(try Self.ready(in: pins, title: "A drawing", until: nil)), &phone, &home)
        let lastDay = try #require(Self.calendar.date(byAdding: .day, value: 1, to: Self.now))
        let after = try #require(Self.calendar.date(byAdding: .day, value: 2, to: Self.now))
        let onTheDay = try Self.look(&phone, &home, now: lastDay)
        #expect(onTheDay.pins.count == 2)
        let later = try Self.look(&phone, &home, now: after)
        #expect(later.pins.map(\.name) == ["A drawing"])
        #expect(later.pins.first?.about(in: later, calendar: Self.calendar).hasPrefix("Up until someone takes it down.") == true)
    }

    @Test func theHomeDecidesWhoMayPinAndHowMany() throws {
        var (phone, home) = try Self.linked(also: ["charts"])
        #expect(!home.things.hasPins)
        #expect(throws: BrainError.provider(status: 403, message: #"{"error":"not_allowed"}"#)) { try Self.look(&phone, &home) }
        home.things.also = ["pin"]
        #expect(home.things.hasPins)
        home.extras.pins.most = 1
        let empty = try Self.look(&phone, &home)
        let first = HomePinChange.put(try Self.ready(in: empty)), second = HomePinChange.put(try Self.ready(in: empty, title: "Another"))
        let one = try Self.change(first, &phone, &home)
        #expect(one.isFull)
        // Refused here before it goes, and at home if it went all the same.
        #expect(throws: HomeRefusal.self) { try Self.ready(in: one) }
        let refused = try Self.change(second, &phone, &home)
        #expect(refused.result == HomeResult(ok: false, why: "full") && refused.pins.count == 1)
        #expect(refused.result?.words == "Your home has as many as it can keep. Take one away first.")
        // A phone that leaves takes its pictures with it.
        _ = try HomeLinkTests.ask(.leave, HomeLinkAsk.leave(), &phone, &home)
        #expect(home.extras.pins.up.isEmpty)
        // A home built before this answers as one does for steps.
        var (another, older) = try Self.linked()
        older.knowsExtras = false
        do {
            _ = try Self.look(&another, &older)
            Issue.record("A home that doesn't know of pins answered.")
        } catch {
            #expect(HomeStepsCarrier.isUnknown(to: error))
        }
    }

    @Test func nothingGoesUntilItHasBeenLookedAt() throws {
        let pins = HomePins(pins: [], screens: [HomePinScreen(id: "kitchen", name: "Kitchen"), HomePinScreen(id: "hall", name: "Hall")])
        #expect(throws: HomeRefusal.self) { try Self.ready(in: pins, looked: false) }
        #expect(throws: HomeRefusal.self) { try Self.ready(in: pins, screens: []) }
        #expect(throws: HomeRefusal.self) { try Self.ready(in: pins, screens: ["attic"]) }
        #expect(throws: HomeRefusal.self) { try Self.ready(in: pins, until: "2026-12-29") }
        #expect(throws: HomeRefusal.self) { try Self.ready(in: pins, until: "2028-12-29") }
        let today = try Self.ready(in: pins, title: "  ", until: "2026-12-30")
        #expect(today.title == nil && today.screens == ["kitchen"])
        // A home with one screen needn't name it.
        let plain = try Self.ready(in: HomePins(pins: []), screens: [])
        #expect(plain.screens == nil)
        let long = try Self.ready(in: pins, title: "The very long name of a school flyer about the swimming gala")
        #expect((long.title?.count ?? 0) <= HomePin.longestTitle)
        // The same picture tapped again is the same change, and another picture is another.
        let draft = UUID()
        let once = HomePinChange.put(try Self.ready(in: pins, draft: draft)), again = HomePinChange.put(try Self.ready(in: pins, draft: draft))
        let other = HomePinChange.put(try Self.ready(in: pins))
        #expect(once.key == again.key && once.key != other.key)
    }

    // MARK: The picture

    @Test func onlyThePixelsGo() throws {
        let picture = try Self.picture("CANARY")
        for word in FoodPhotoTests.secrets + ["CANARY"] { #expect(!FoodPhotoTests.holds(picture.bytes, word), "\(word)") }
        #expect(HomePinPicture(drawn: Data("not a picture".utf8)) == nil)
        #expect(HomePinPicture(drawn: FoodPhotoTests.photo(width: HomePinPicture.longestSide + 1)) == nil)
        // There is no way to put one in the vault, a copy or another device's section.
        #expect(!((picture as Any) is any Encodable))
        let sides = HomePinPicture.drawings.map(\.side)
        #expect(sides.first == HomePinPicture.longestSide && sides == sides.sorted(by: >))
    }

    /// The largest one that may go still fits in a message, sealed, and so does the home's answer with it in.
    @Test func theLargestPictureFits() throws {
        var (phone, home) = try Self.linked()
        let start = FoodPhotoTests.photo(), end = Data([0xFF, 0xD9])
        let small = try #require(HomePinPicture(drawn: start))
        let filler = HomePinPicture.mostBytes - small.bytes.count
        let big = Data(small.bytes.dropLast(2)) + Data(repeating: 0x55, count: filler) + end
        let picture = try #require(HomePinPicture(drawn: big))
        #expect(picture.bytes.count == HomePinPicture.mostBytes)
        #expect(HomePinPicture(drawn: Data(big.dropLast(2)) + Data([0x55]) + end) == nil)
        let pins = try Self.look(&phone, &home)
        let pin = try HomePinToSend(picture, draft: UUID(), title: String(repeating: "Gala ", count: 8), until: "2027-01-14", screens: ["kitchen", "hall"], looked: true,
                                    in: pins, now: Self.now, calendar: Self.calendar)
        let up = try Self.change(.put(pin), &phone, &home)
        #expect(up.result?.ok == true)
        let answer = try HomeLinkTests.ask(.pin, try HomePinChange.picture(pin.id), &phone, &home)
        #expect(try HomePinChange.picture(from: answer) == picture.bytes)
    }

    // MARK: What is pointed out

    static func warnings(_ text: String?, faces: Int? = 0, codes: [String]? = []) throws -> [HomePinWarning] {
        let picture = try Self.picture()
        return HomePinCheck.warnings(HomePinFindings(picture: picture.id, faces: faces, codes: codes, text: text), for: picture)
    }

    @Test(arguments: [
        ("Swimming gala\nThursday 14 January at 10am\nBring a towel", []),
        ("Ring Gran on 07700 900123", [.phone]),
        ("Party at 12 Acacia Avenue", [.address]),
        ("The hall, AB1 2CD", [.address]),
        ("Wi-Fi\nPassword: teapot-blue", [.password]),
        ("Gate code 4821", [.password]),
        ("The alarm PIN is 4821", [.password]),
        ("We're away from Friday", [.away]),
        ("Flights to Spain, Saturday at 9am", [.away]),
        ("School trip to the zoo on Friday", []),
        ("Stay in touch!", [])
    ] as [(String, [HomePinWarning])])
    func whatTheWordsMaySay(text: String, expected: [HomePinWarning]) throws {
        #expect(try Self.warnings(text) == expected, "\(text)")
    }

    @Test func facesCodesAndFailedChecks() throws {
        #expect(try Self.warnings("", faces: 1) == [.faces(1)])
        #expect(try Self.warnings("", codes: ["WIFI:S:Seaview;T:WPA;P:teapot;;"]) == [.password])
        #expect(try Self.warnings("", codes: ["https://school.example/gala"]) == [])
        #expect(try Self.warnings(nil) == [.notChecked])
        #expect(try Self.warnings("Ring 07700 900123", faces: nil) == [.phone, .notChecked])
        let picture = try Self.picture(), other = try Self.picture(width: 41)
        let found = HomePinFindings(picture: other.id, faces: 0, codes: [], text: "")
        // What was found before a crop says nothing about the picture after it.
        #expect(HomePinCheck.warnings(found, for: picture) == [.notChecked] && HomePinCheck.warnings(nil, for: picture) == [.notChecked])
        #expect(HomePinWarning.faces(3).words.contains("3 faces") && HomePinWarning.faces(1).words.contains("a face"))
    }

    // MARK: Its last day, and asking in words

    @Test func itsDateIsOffered() throws {
        let text = "Swimming gala\nThursday 14 January, 10am to 12 noon\nReturn the slip by Friday 8 January"
        let drafts = CaptureReader.read(text, now: Self.now, calendar: Self.calendar)
        #expect(!drafts.isEmpty)
        let day = HomePinDay.offered(for: drafts, now: Self.now, calendar: Self.calendar)
        #expect(day == "2027-01-14" && HomePinDay.words("2027-01-14", calendar: Self.calendar) == "14 January")
        // One that is over offers no day, and neither does a picture with no date.
        let gone = CaptureDraft(kind: .event, title: "Fair", start: Self.now.addingTimeInterval(-5 * 86_400), end: Self.now.addingTimeInterval(-4 * 86_400), isAllDay: true, line: "Fair")
        #expect(HomePinDay.offered(for: [gone], now: Self.now, calendar: Self.calendar) == nil)
        #expect(HomePinDay.offered(for: [], now: Self.now, calendar: Self.calendar) == nil)
    }

    @Test(arguments: ["Pin this to the kitchen", "pin that flyer on the kitchen screen", "Pin my drawing up at home", "Please pin a picture",
                      "Put this letter on the kitchen screen", "Pin the school photo to the fridge"])
    func pinningIsUnderstood(text: String) { #expect(HomePinWords.asks(text), "\(text)") }

    @Test(arguments: ["What's my PIN?", "The pin for the door at home", "What's the alarm pin number at home?", "Pin the tail on the donkey",
                      "Put milk on the shopping list", "Turn off the kitchen lights", "Is the pin in the kitchen drawer?"])
    func aPINIsNotAPicture(text: String) { #expect(!HomePinWords.asks(text), "\(text)") }

    @Test func theScreenNamedIsTheOneChosen() {
        let pins = HomePins(pins: [], screens: [HomePinScreen(id: "k", name: "Kitchen screen"), HomePinScreen(id: "h", name: "Hall")])
        #expect(pins.screens(namedIn: "Pin this to the kitchen") == ["k"] && pins.screens(namedIn: nil) == ["k", "h"])
        #expect(pins.screens(namedIn: "Pin this on the screen") == ["k", "h"])
    }

    @Test func anAnswerWithOddThingsInItIsStillRead() throws {
        let text = #"{"pins":[{"id":"a","title":"Note\nmore","can_take_down":true},{"title":"No id"},4,{"id":"b"}],"screens":[{"id":"k","name":"Kitchen"},{"id":"","name":"x"}],"later":1}"#
        let pins = try HomeLinkAnswer.read(HomePins.self, from: Data(text.utf8))
        #expect(pins.pins.map(\.id) == ["a", "b"] && pins.pins[0].title == "Note more" && pins.pins[1].name == "A picture" && !pins.pins[1].canTakeDown)
        #expect(pins.screens.count == 1 && pins.most == 12)
        #expect(throws: HomeLinkError.unreadable) { try HomeLinkAnswer.read(HomePins.self, from: Data("{}".utf8)) }
    }

    // MARK: Nothing kept, and off to start with

    @Test func aFreshInstallCannotPin() {
        #expect(!HomeLink.inThisBuild)
        #expect(!Vault.fresh.homeControlOn(shown: true) && Vault.fresh.homeControlGuard(shown: true).allowedHosts.isEmpty)
        #expect(!AskShortcut.pinAtHome.isAvailable(policy: AccessPolicy()))
    }

    /// Every copy goes at a lock, nothing is written anywhere, and no brain, share or log is handed the picture.
    @Test func thePictureIsOnlyInMemory() throws {
        let files = try RepositoryRulesTests.swiftFiles(in: ["Shared"]).filter { $0.path.contains("HomePin") }
        #expect(files.count >= 4)
        for file in files {
            for word in [".write(to", "FileManager", "temporaryDirectory", "UserDefaults", "UIPasteboard", "NSPasteboard", "Clipboard.", "PHPhotoLibrary",
                         "UIImageWriteToSavedPhotosAlbum", "performChanges", "CollectionPictureStore", "print(", "Logger(", "keptPlace", "BrainClient",
                         "GuardedHTTP", "foodPhotoRequest", "captureDraftsOnDevice"] {
                #expect(!file.source.contains(word), "\(file.path) mentions \(word)")
            }
        }
        let session = try OutsideClearingSourceTests.source("Shared/Model/HomePinSession.swift")
        let clear = try #require(OutsideClearingSourceTests.body(of: "func clear()", in: session))
        for held in ["whole = nil", "picture = nil", "shown = nil", "findings = nil", "drafts = []", "work?.cancel()", "title = \"\""] {
            #expect(clear.contains(held), "clear() leaves something behind: \(held)")
        }
        let extras = try OutsideClearingSourceTests.source("Shared/Model/AppModel+HomeExtras.swift")
        let gone = try #require(OutsideClearingSourceTests.body(of: "func clear()", in: extras))
        #expect(gone.contains("pins = nil") && gone.contains("HomePinSession.shared.clear()"))
    }
}
