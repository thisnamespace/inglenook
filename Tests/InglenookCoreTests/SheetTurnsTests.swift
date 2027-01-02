import Foundation
import Testing
@testable import InglenookCore

/// After an unlock a form put back and something asked for from outside open one after the other.
@Suite("One sheet at a time")
struct SheetTurnsTests {
    @Test(arguments: SheetTurns.Asker.allCases)
    func theSecondWaitsForTheFirst(first: SheetTurns.Asker) {
        let second: SheetTurns.Asker = first == .kept ? .asked : .kept
        var turns = SheetTurns()
        #expect(turns.front == nil && turns.mayOpen(first) && turns.mayOpen(second))
        let took = turns.take(first), pushedIn = turns.take(second)
        #expect(took && !pushedIn && turns.front == first && !turns.mayOpen(second))
        // Another of its own is no second sheet: it takes the place of the one there.
        let again = turns.take(first)
        #expect(again)
        // Only its own going frees it.
        turns.closed(second)
        #expect(turns.front == first)
        turns.closed(first)
        let then = turns.take(second)
        #expect(then && turns.front == second)
    }

    private static func source(_ path: String) throws -> String {
        try String(contentsOf: URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appending(path: path), encoding: .utf8)
    }

    /// Both sides ask before they open, and say when they have gone.
    @Test func everySheetAfterAnUnlockAsksFirst() throws {
        let kept = try Self.source("Shared/Views/ReopenKeptPlace.swift"), home = try Self.source("Shared/Views/HomeActions.swift")
        let controls = try Self.source("Shared/Views/ControlDoorViews.swift")
        #expect(kept.contains("sheetTurns.take(.kept)") && kept.contains("sheetTurns.closed(.kept)"))
        #expect(!kept.contains("Bindable(model).reopenSheet") && !kept.contains("Bindable(model).reopenCapture"))
        #expect(home.contains("sheetTurns.mayOpen(.asked)") && home.contains("sheetTurns.closed(.asked)"))
        #expect(controls.contains("sheetTurns.mayOpen(.asked)") && controls.contains("sheetTurns.take(.asked)"))
        // Siri's "Add a chore" opens its form in To do.
        let chore = try Self.source("Shared/Views/ToDoView.swift")
        #expect(chore.contains("sheetTurns.mayOpen(.asked)") && chore.contains("sheetTurns.take(.asked)"))
        #expect(chore.contains("sheetTurns.closed(.asked)") && !chore.contains("onChange(of: IntentInbox.shared.pendingChore"))
    }

    /// The guide to Emails that matter sends you to Shortcuts. It opens again on the tab it was on, after anything
    /// unsaved.
    @Test func theEmailGuideOpensAgainOnItsTab() throws {
        let model = try Self.source("Shared/Model/AppModel.swift")
        let restored = try #require(model.range(of: "await restoreKeptPlace()")), guide = try #require(model.range(of: "reopenEmailGuide()"))
        #expect(restored.lowerBound < guide.lowerBound)
        let screens = try Self.source("Shared/Views/ReopenKeptPlace.swift"), settings = try Self.source("Shared/Views/SettingsFront.swift")
        #expect(screens.contains("case .emailGuide:") && screens.contains("case .shopping:"))
        #expect(!settings.contains("EmailGuide"))
        #expect(try Self.source("Shared/Views/EmailsThatMatterView.swift").contains("savedEmails.guideTab = ownTab"))
    }

    /// What was put back opens on the pages of the tab it was on, so each tab can open it, and only that one does.
    @Test func everyTabCanOpenWhatWasOnItAndOnlyOneDoes() throws {
        for file in ["ConversationStageViews", "CalendarTabView", "FamilyTabView", "SettingsFront"] {
            let source = try Self.source("Shared/Views/\(file).swift")
            #expect(source.components(separatedBy: ".reopensKeptPlace(").count == 2, "\(file)")
        }
        let app = try Self.source("Shared/InglenookApp.swift"), screens = try Self.source("Shared/Views/ReopenKeptPlace.swift")
        #expect(app.components(separatedBy: ".environment(\\.ownTab, tab)").count == 2)
        for tab in ["today", "calendar", "everyday", "family", "settings"] {
            #expect(app.components(separatedBy: ", on: .\(tab))").count == 2, "\(tab)")
        }
        #expect(screens.contains("isOn && ownTab == model.reopenTab") && screens.contains("isReady && isHere && model.reopenScreen != nil"))
        // The tab changes once, and never from under a sheet asked for from outside.
        #expect(screens.contains("model.sheetTurns.front == .asked ? nil : model.tabToShow") && screens.contains("model.tabToShow = nil"))
        // Going to the tab isn't leaving the screen.
        #expect(app.contains("before == model.reopenTab { model.putAwayReopenedScreen() }"))
    }
}
