import Foundation
@testable import InglenookCore
import Testing

/// One control for a conversation out loud, wherever you are (Michael, 30 Dec 2026).
@Suite("The one control for talking") struct TalkControlTests {
    /// Every kind of screen, what it has of its own, and the control it should show.
    static let screens: [(name: String, hasOwn: Bool, isSheet: Bool, shows: TalkControl)] = [
        ("Home", true, false, .own),
        ("Home beside the conversation, on an iPad", true, false, .own),
        ("To do", true, false, .own),
        ("The Board", true, false, .own),
        ("The conversation", true, false, .own),
        ("Settings", false, false, .tile),
        ("A page opened from Settings", false, false, .tile),
        ("A page opened from home, To do or the Board", false, false, .tile),
        ("Past conversations", false, false, .tile),
        ("Quick add, with no brain", false, false, .tile),
        ("The conversation in a sheet", true, true, .own),
        ("A sheet with a foot of its own", true, true, .own),
        ("A form in a sheet", false, true, .sheetBar),
        ("A page opened from the conversation's sheet", false, true, .sheetBar)
    ]

    @Test func everyScreenShowsItsOneControl() {
        for screen in Self.screens {
            var layers = TalkLayers()
            let sheet = screen.isSheet ? UUID() : nil
            // Home's own bar is still under a sheet, and doesn't count for it.
            if let sheet {
                layers.ownCame(UUID(), in: nil)
                layers.sheetCame(sheet)
            }
            if screen.hasOwn { layers.ownCame(UUID(), in: sheet) }
            #expect(layers.inFront == screen.shows, "\(screen.name)")
        }
    }

    @Test func movingBetweenScreensNeverLeavesTwoOrNone() {
        var layers = TalkLayers()
        let home = UUID(), board = UUID()
        #expect(layers.inFront == .tile)
        layers.ownCame(home, in: nil)
        // The Board comes before home says it has gone.
        layers.ownCame(board, in: nil)
        layers.ownWent(home)
        #expect(layers.inFront == .own)
        // To Settings, and back.
        layers.ownWent(board)
        #expect(layers.inFront == .tile)
        layers.ownCame(home, in: nil)
        #expect(layers.inFront == .own)
    }

    @Test func aSheetHasItsOwnUntilItGoes() {
        var layers = TalkLayers()
        let bar = UUID(), sheet = UUID(), box = UUID(), form = UUID()
        layers.ownCame(bar, in: nil)
        layers.sheetCame(sheet)
        layers.sheetCame(sheet)
        #expect(layers.sheets.count == 1)
        #expect(layers.inFront == .sheetBar)
        layers.ownCame(box, in: sheet)
        #expect(layers.inFront == .own)
        // A form over the conversation's sheet: its bar, and the conversation's box under it.
        layers.sheetCame(form)
        #expect(layers.inFront == .sheetBar)
        #expect(layers.control(in: sheet) == .own)
        layers.sheetWent(form)
        #expect(layers.inFront == .own)
        // Its box goes with it, though it never said so.
        layers.sheetWent(sheet)
        #expect(layers.inFront == .own)
        layers.ownWent(bar)
        #expect(layers.inFront == .tile)
    }

    @Test func theWordsAndTheTapFollowWhatIsGoingOn() {
        func standing(_ isOn: Bool, _ answering: Bool, _ speaking: Bool, _ queued: Bool = false) -> TalkStanding {
            .of(isOn: isOn, answering: answering, speaking: speaking, hasQueued: queued)
        }
        #expect(standing(false, false, false) == .idle)
        #expect(standing(true, false, false) == .listening)
        #expect(standing(true, true, false) == .thinking)
        #expect(standing(true, true, true) == .speaking)
        #expect(standing(true, true, true, true) == .gotThat)
        // An answer read out with no conversation going.
        #expect(standing(false, false, true) == .speaking)
        #expect(standing(false, false, true).words == "Speaking")
        #expect(TalkTap.on(isOn: false, answering: false, speaking: false) == .begin)
        #expect(TalkTap.on(isOn: false, answering: false, speaking: true) == .hush)
        #expect(TalkTap.on(isOn: true, answering: false, speaking: false) == .end)
        #expect(TalkTap.on(isOn: true, answering: true, speaking: false) == .interrupt)
        #expect(TalkTap.on(isOn: true, answering: true, speaking: true) == .interrupt)
    }

    // MARK: The views keep to it

    static func source(_ path: String) throws -> String { try OutsideClearingSourceTests.source(path) }

    /// Read from the source: a tile over home looks right until something is said.
    @Test func theTileAsksTheRuleAndNothingElseFloats() throws {
        let mark = try Self.source("Shared/Views/SpeakingMark.swift")
        #expect(mark.contains("if isOn, talk.layers.inFront == .tile {"))
        let app = try Self.source("Shared/InglenookApp.swift")
        #expect(app.components(separatedBy: "SpeakingMarkOverlay(").count == 2)
        // The bar over the tabs did the tile's job a second time.
        #expect(!app.contains("tabViewBottomAccessory"))
        #expect(try !Self.source("Shared/Voice/HandsFree.swift").contains("tabViewBottomAccessory"))
        #expect(try Self.source("Shared/Views/TalkBarInSheet.swift").contains("talk.layers.control(in: sheet) == .sheetBar"))
    }

    /// The foot and the conversation's box each say they are there, and every screen with one has it by
    /// one of those two.
    @Test func everyBarSaysItIsThere() throws {
        let home = try Self.source("Shared/Views/HomeTalk.swift")
        let foot = try #require(home.range(of: "struct HomeTalkBar: View"))
        #expect(home[foot.upperBound...].contains(".isTalkControl()"))
        #expect(try Self.source("Shared/Views/AskBox.swift").contains(".isTalkControl()"))
        #expect(try Self.source("Shared/Views/AskFromHere.swift").contains("HomeTalkBar("))
        #expect(try Self.source("Shared/Views/ConversationHome.swift").contains("HomeTalkBar(isHome: true"))
        // One round each tab's pages, and Home's own. A page inside one never has a second.
        let app = try Self.source("Shared/InglenookApp.swift")
        #expect(app.components(separatedBy: ".asksFromHere()").count == 4)
        for file in try RepositoryRulesTests.swiftFiles(in: ["Shared/Views"]) { #expect(!file.source.contains(".asksFromHere()"), "\(file.path)") }
        // Beside the pages and not over them, so the end of a short page is never under it.
        let bar = try Self.source("Shared/Views/AskFromHere.swift")
        #expect(bar.contains("struct OverTheBar") && !bar.contains("safeAreaInset"))
    }
}
