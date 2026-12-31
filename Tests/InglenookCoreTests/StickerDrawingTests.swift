import Foundation
import Testing
@testable import InglenookCore
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Drawing a new sticker: what goes to Claude, and that what comes back can only be a few plain shapes.
/// Invented family: Sam, Ella and Percy (rule 7).
@Suite("Drawing a sticker")
struct StickerDrawingTests {
    static let dragon = """
    {"shapes": [
      {"type": "ellipse", "cx": 50, "cy": 60, "rx": 30, "ry": 22, "fill": "#7B3FE4", "stroke": "#000000", "stroke-width": 2},
      {"type": "circle", "cx": 62.25, "cy": 40, "r": 4, "fill": "#ffffff"},
      {"type": "rect", "x": 20, "y": 70, "width": 10, "height": 16, "rx": 3, "fill": "#7B3FE4"},
      {"type": "polygon", "points": "40,30 50,12 60,30", "fill": "#FFCC00"},
      {"type": "path", "d": "M20 50 C10,40 12-5 30 20 Q 5.5.5 40 40 H50 V60 L20 50 Z", "fill": "none", "stroke": "#1A7F37"}
    ]}
    """

    static func shape(_ text: String) -> Data { Data("{\"shapes\": [\(text)]}".utf8) }

    static func refusal(_ data: Data) -> StickerDrawing.Refusal? {
        do {
            _ = try StickerDrawing(json: data)
            return nil
        } catch { return error as? StickerDrawing.Refusal }
    }

    // MARK: What is drawn

    @Test func plainShapesInPlainColoursAreRead() throws {
        let drawing = try StickerDrawing(json: Data(Self.dragon.utf8))
        #expect(drawing.shapes.count == 5)
        #expect(drawing.shapes[0].form == .ellipse(centre: StickerPoint(50, 60), across: 30, down: 22))
        #expect(drawing.shapes[0].lineWidth == 2)
        #expect(drawing.shapes[1].form == .ellipse(centre: StickerPoint(62.3, 40), across: 4, down: 4))
        #expect(drawing.shapes[1].fill == StickerColour("#FFFFFF") && drawing.shapes[1].line == nil)
        #expect(drawing.shapes[4].fill == nil && drawing.shapes[4].line == StickerColour("#1A7F37"))
        #expect(drawing.shapes[4].form == .path([
            .move(StickerPoint(20, 50)), .curve(StickerPoint(10, 40), StickerPoint(12, -5), StickerPoint(30, 20)),
            .bend(StickerPoint(5.5, 0.5), StickerPoint(40, 40)), .line(StickerPoint(50, 40)), .line(StickerPoint(50, 60)),
            .line(StickerPoint(20, 50)), .close,
        ]))
        // It comes back from the vault as it was, and is small.
        let kept = try JSONEncoder().encode(drawing)
        #expect(try JSONDecoder().decode(StickerDrawing.self, from: kept) == drawing)
        #expect(kept.count < 2_000)
    }

    // MARK: Each kind of bad drawing

    static let bad: [(String, StickerDrawing.Refusal)] = [
        (##"{"type": "text", "x": 1, "y": 1, "fill": "#000000"}"##, .shape("text")),
        (##"{"type": "image", "x": 1, "y": 1}"##, .shape("image")),
        (##"{"type": "script"}"##, .shape("script")),
        (##"{"type": "use", "href": "#a"}"##, .shape("use")),
        (##"{"type": "g", "shapes": []}"##, .shape("g")),
        (##"{"type": "circle", "cx": 5, "cy": 5, "r": 5, "fill": "#000000", "href": "https://example.com"}"##, .part("href")),
        (##"{"type": "circle", "cx": 5, "cy": 5, "r": 5, "fill": "#000000", "onclick": "x()"}"##, .part("onclick")),
        (##"{"type": "circle", "cx": 5, "cy": 5, "r": 5, "fill": "#000000", "transform": "scale(9)"}"##, .part("transform")),
        (##"{"type": "circle", "cx": 5, "cy": 5, "r": 5, "fill": "#000000", "d": "M0 0"}"##, .part("d")),
        (##"{"type": "circle", "cx": 5, "cy": 5, "r": 5, "fill": "url(https://example.com/a.png)"}"##, .colour),
        (##"{"type": "circle", "cx": 5, "cy": 5, "r": 5, "fill": "red"}"##, .colour),
        (##"{"type": "circle", "cx": 5, "cy": 5, "r": 5, "fill": 7}"##, .colour),
        (##"{"type": "circle", "cx": 5, "cy": 5, "r": 5}"##, .colour),
        (##"{"type": "circle", "cx": 5, "cy": 5, "r": 5, "fill": "none"}"##, .colour),
        (##"{"type": "circle", "cx": 500, "cy": 5, "r": 5, "fill": "#000000"}"##, .number),
        (##"{"type": "circle", "cx": 5, "cy": 5, "r": 0, "fill": "#000000"}"##, .number),
        (##"{"type": "circle", "cx": 5, "cy": 5, "r": 900, "fill": "#000000"}"##, .number),
        (##"{"type": "circle", "cx": "5px", "cy": 5, "r": 5, "fill": "#000000"}"##, .number),
        (##"{"type": "circle", "cx": 5, "cy": 5, "fill": "#000000"}"##, .number),
        (##"{"type": "circle", "cx": 5, "cy": 5, "r": 5, "stroke": "#000000", "stroke-width": 90}"##, .number),
        (##"{"type": "rect", "x": 0, "y": 0, "width": -5, "height": 5, "fill": "#000000"}"##, .number),
        (##"{"type": "polygon", "points": "1,2 3,4", "fill": "#000000"}"##, .path),
        (##"{"type": "polygon", "points": "1,2 3,4 5", "fill": "#000000"}"##, .path),
        (##"{"type": "polygon", "points": "1,2 3,4 5,1e9", "fill": "#000000"}"##, .path),
        (##"{"type": "path", "d": "M0 0 A5 5 0 0 1 9 9", "fill": "#000000"}"##, .path),
        (##"{"type": "path", "d": "m0 0 l5 5", "fill": "#000000"}"##, .path),
        (##"{"type": "path", "d": "L5 5 L6 6", "fill": "#000000"}"##, .path),
        (##"{"type": "path", "d": "M0 0 L5", "fill": "#000000"}"##, .path),
        (##"{"type": "path", "d": "M0 0", "fill": "#000000"}"##, .path),
        (##"{"type": "path", "d": "M0 0 L url(#a)", "fill": "#000000"}"##, .path),
        (##"{"type": "path", "d": "", "fill": "#000000"}"##, .path),
        (##""circle""##, .unreadable),
        (##"{"cx": 5}"##, .unreadable),
    ]

    @Test(arguments: bad)
    func anythingElseRefusesTheWholeDrawing(text: String, refusal: StickerDrawing.Refusal) {
        // Even beside a shape that is fine.
        let fine = ##"{"type": "circle", "cx": 50, "cy": 50, "r": 5, "fill": "#000000"}"##
        #expect(Self.refusal(Self.shape(fine + ", " + text)) == refusal, "\(text)")
    }

    @Test func tooManyOrTooMuchIsRefused() {
        let one = ##"{"type": "circle", "cx": 50, "cy": 50, "r": 5, "fill": "#000000"}"##
        func many(_ count: Int) -> Data { Self.shape(Array(repeating: one, count: count).joined(separator: ",")) }
        #expect(Self.refusal(many(StickerDrawing.maxShapes)) == nil)
        #expect(Self.refusal(many(StickerDrawing.maxShapes + 1)) == .tooManyShapes)
        #expect(Self.refusal(Data("{\"shapes\": []}".utf8)) == .empty)
        let points = Array(repeating: "5,5", count: StickerDrawing.maxPoints + 1).joined(separator: " ")
        #expect(Self.refusal(Self.shape("{\"type\": \"polygon\", \"points\": \"\(points)\", \"fill\": \"#000000\"}")) == .tooBig)
        let closes = String(repeating: "Z", count: StickerDrawing.maxPoints + 1)
        #expect(Self.refusal(Self.shape("{\"type\": \"path\", \"d\": \"M0 0\(closes)\", \"fill\": \"#000000\"}")) == .tooBig)
        #expect(Self.refusal(Data(repeating: 0x20, count: StickerDrawing.maxBytes + 1)) == .tooBig)
        #expect(Self.refusal(Data("<svg><script>x()</script></svg>".utf8)) == .unreadable)
        #expect(Self.refusal(Data(##"{"shapes": [{"type": "circle", "cx": 5, "cy": 5, "r": 5, "fill": "#000000"}], "style": "x"}"##.utf8)) == .part("style"))
    }

    /// One written by hand into the vault or another phone's record is checked as one from Claude is.
    @Test func aKeptDrawingIsCheckedAgainAsItIsOpened() throws {
        let drawing = try StickerDrawing(json: Data(Self.dragon.utf8))
        let text = String(decoding: try JSONEncoder().encode(drawing), as: UTF8.self)
        for (old, new) in [("#7B3FE4", "url(x)"), ("[50,60]", "[5000,60]")] {
            #expect(text.contains(old))
            #expect(throws: (any Error).self) {
                try JSONDecoder().decode(StickerDrawing.self, from: Data(text.replacingOccurrences(of: old, with: new).utf8))
            }
        }
    }

    // MARK: What goes

    static func family() -> Vault {
        var vault = StickersTests.vault()
        vault.profiles.people = [FamilyProfile(name: "Sam"), FamilyProfile(name: "Ella"), FamilyProfile(name: "Percy", stage: .child)]
        vault.setBrainKey("sk-test-canary", for: .claude)
        vault.policy.set(Grant(access: .read), for: .newStickers)
        return vault
    }

    @Test func onlyTheDescriptionGoes() throws {
        var vault = Self.family()
        StickersTests.earn("bed-canary", "unicorn", in: &vault, at: StickersTests.start)
        let words = try vault.stickerWords("  a purple   dragon ").get()
        #expect(words == "a purple dragon")
        let request = try StickerArtist.request(words: words, on: vault.newStickersOn, apiKey: vault.brainKey(for: .claude))
        #expect(request.url?.absoluteString == "https://api.anthropic.com/v1/messages")
        let sent = try #require(request.httpBody)
        let body = try #require(JSONSerialization.jsonObject(with: sent) as? [String: Any])
        #expect(Set(body.keys) == ["model", "max_tokens", "system", "messages"])
        let messages = try #require(body["messages"] as? [[String: String]])
        #expect(messages == [["role": "user", "content": "a purple dragon"]])
        // The instructions are the same for everyone, every time.
        #expect(body["system"] as? String == StickerArtist.system)
        let all = String(decoding: sent, as: UTF8.self)
        for word in ["Percy", "Ella", "Sam", "Cinema", "canary", "chore", "unicorn"] { #expect(!all.contains(word), "\(word)") }
    }

    static let refused: [(String, StickerArtist.Refusal)] = [
        ("", .empty), ("   ", .empty),
        ("a very big purple dragon with wings and a hat and a long green tail", .tooLong),
        ("a dragon for Percy", .mayBePrivate), ("percy's dragon", .mayBePrivate),
        ("a dragon for my girl", .aboutSomeone), ("a cake because she tidied up", .aboutSomeone), ("a dragon for a 6 year old", .aboutSomeone),
        ("a cat at pat@example.com", .mayBePrivate),
        ("Elsa", .character("an ice queen with a long plait")), ("a Spider-Man mask", .character("a hero in a red mask")),
    ]

    @Test(arguments: refused)
    func wordsAboutSomeoneOrACharacterDontGo(typed: String, refusal: StickerArtist.Refusal) {
        #expect(Self.family().stickerWords(typed) == .failure(refusal), "\(typed)")
    }

    @Test(arguments: ["a purple dragon", "a birthday cake", "a school bus", "two cats in a boat", "a red rose", "a snowman in a top hat"])
    func anOrdinaryDescriptionGoesAsItIs(typed: String) {
        #expect(Self.family().stickerWords(typed) == .success(typed))
    }

    // MARK: Off until switched on

    @Test func nothingGoesUntilItIsSwitchedOn() throws {
        var vault = Vault.fresh
        #expect(!vault.newStickersOn)
        #expect(vault.networkGuard.allowedHosts.isEmpty && vault.newStickersGuard.allowedHosts.isEmpty)
        #expect(throws: StickerArtist.Refusal.off) { try StickerArtist.request(words: "a cat", on: vault.newStickersOn, apiKey: "key") }
        vault.policy.set(Grant(access: .read), for: .newStickers)
        #expect(throws: StickerArtist.Refusal.noKey) { try StickerArtist.request(words: "a cat", on: vault.newStickersOn, apiKey: " ") }
        #expect(vault.newStickersGuard.allowedHosts.isEmpty, "Without a key it is off")
        vault.setBrainKey("sk-invented", for: .claude)
        // Only Claude's host, whatever else is on.
        vault.policy.set(Grant(access: .read), for: .foodLabels)
        #expect(vault.newStickersGuard.allowedHosts == ["api.anthropic.com"])
        // And no brain is ever shown it as a source.
        #expect(ConnectorManifest.manifest(for: .newStickers).maxCloudVisibility == .none)
        #expect(ConnectorManifest.manifest(for: .newStickers).ownKeyMaxCloudVisibility == .none)
    }

    // MARK: What comes back

    static func reply(_ text: String) throws -> Data {
        try JSONSerialization.data(withJSONObject: ["content": [["type": "text", "text": text]]])
    }

    @Test func aReplyIsADrawingOrAnOriginalIdeaAndNothingElse() throws {
        guard case .drawing(let drawing) = try StickerArtist.answer(from: Self.reply(Self.dragon)) else {
            Issue.record("not a drawing")
            return
        }
        #expect(drawing.shapes.count == 5)
        #expect(try StickerArtist.answer(from: Self.reply("```json\n" + Self.dragon + "\n```")) == .drawing(drawing))
        #expect(try StickerArtist.answer(from: Self.reply(##"{"instead": "a brave blue puppy."}"##)) == .instead("a brave blue puppy"))
        for bad in ["Here is your dragon: <svg/>", ##"{"instead": "go to https://example.com"}"##, ##"{"instead": ""}"##, "[1, 2]",
                    ##"{"instead": "a cat", "shapes": []}"##] {
            #expect(throws: StickerDrawing.Refusal.self) { try StickerArtist.answer(from: Self.reply(bad)) }
        }
    }

    // MARK: Kept only once approved

    @Test func aDrawingIsKeptOnlyByUseItAndUpToALimit() throws {
        var vault = Self.family()
        let drawing = try StickerDrawing(json: Data(Self.dragon.utf8))
        #expect(vault.stickers.drawn.isEmpty)
        let dragon = DrawnSticker(words: "a purple dragon", drawing: drawing, at: StickersTests.start)
        let kept = vault.stickers.keep(dragon)
        #expect(kept)
        #expect(vault.stickers.spoken(dragon.name, pack: .empty) == "a purple dragon")
        StickersTests.earn("bed", dragon.name, in: &vault, at: StickersTests.start)
        #expect(vault.stickers.favourites(of: "Percy", pack: .empty) == [dragon.name])
        // Deleting it leaves its spot blank, and the step on the path stays.
        vault.stickers.deleteDrawing(dragon.id)
        #expect(vault.stickers.spoken(dragon.name, pack: .empty) == nil)
        #expect(vault.stickers.path(for: "Percy", stars: vault.stars)?.steps.count == 1)
        for index in 0..<DrawnSticker.most {
            let one = vault.stickers.keep(DrawnSticker(words: "cat \(index)", drawing: drawing, at: StickersTests.start))
            #expect(one)
        }
        let oneTooMany = vault.stickers.keep(dragon)
        #expect(!oneTooMany)
        #expect(vault.stickers.drawn.count == DrawnSticker.most)
    }

    /// The most a family can have still fits in one record between a person's own devices.
    @Test func everythingKeptStaysSmallEnoughToSync() throws {
        var book = StickerBook()
        for index in 0..<StickerBook.maxPlacements {
            book.place("umbrella-with-rain-drops", person: "Ottilie", choreID: UUID().uuidString, externalID: UUID().uuidString,
                       day: "2026-12-29", at: StickersTests.later(Double(index)))
        }
        let points = (0..<StickerDrawing.maxPoints).map { "\(Double($0 % 90) + 0.5),\(Double($0 % 70) + 0.5)" }.joined(separator: " ")
        let drawing = try StickerDrawing(json: Self.shape("{\"type\": \"polygon\", \"points\": \"\(points)\", \"fill\": \"#000000\"}"))
        for index in 0..<DrawnSticker.most { book.keep(DrawnSticker(words: "cat \(index)", drawing: drawing, at: StickersTests.start)) }
        #expect(try JSONEncoder().encode(book).count < 450 * 1024)
    }
}
