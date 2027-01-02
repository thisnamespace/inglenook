import Foundation
import Testing

/// A conversation out loud carries on under a sheet, so every sheet shows what it may have to ask and
/// the way to end it. Read from the source, since a sheet that forgot it looks right until you talk.
@Suite struct TalksInFrontTests {
    private static let views = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appending(path: "Shared/Views")

    /// Sheets left as they are, by file, and how many.
    private static let left: [String: Int] = [
        // The camera and the share sheet are iOS's own, with nothing of Inglenook's drawn in them.
        "CollectionShelfViews.swift": 1, "CollectionItemViews.swift": 1, "CleanForClaudeView.swift": 1,
        "ContinueInClaude.swift": 1, "PhotoShareSection.swift": 1, "FoodLabelViews.swift": 1,
        // The distress card itself, and food photos' camera.
        "FoodPhotoViews.swift": 2, "RoughDayView.swift": 1, "SitWithMeView.swift": 1, "HealthPlanViews.swift": 2,
        // The camera again.
        "FridgePhotoViews.swift": 1, "RecipePageViews.swift": 1, "BooksMoreViews.swift": 1, "BooksViews.swift": 1, "HomePinViews.swift": 1,
        "CaptureView.swift": 1,
        // The camera, what was found in a picture, which `HomeTalkSheets` itself shows over whatever is in front, as it does
        // the consent sheet, and the crop over that.
        "AskFilesViews.swift": 3,
        // The distress card's own, and a place to talk that is named after a sheet and isn't one.
        "HomeTalk.swift": 2,
        // The conversation's own sheet, which has it inside.
        "AskFromHere.swift": 1, "DaysOutView.swift": 1,
        // The same one, opened from a thing's own page.
        "AskAboutViews.swift": 1,
        // Over the whole app, outside a window's conversation.
        "OutboundSheet.swift": 1, "StickerSheet.swift": 1, "FamilyInviteSheet.swift": 1,
        // The aim form's distress card, and the camera that reads the home's code.
        "AimViews.swift": 1, "HomeLinkViews.swift": 1,
        // The distress card, over the question about next week.
        "NextWeekViews.swift": 1,
        // The exact words before a story is asked for, which needs an answer first, and the distress card.
        "HomeStoryMakerViews.swift": 2,
        // A guide's distress card.
        "SetupGuideView.swift": 1,
        // The page that names the company, which needs an answer first.
        "ConnectSeveralViews.swift": 1,
        // The exact words Inglenook checked by itself, which need an answer first, as the consent sheet beside them does.
        "CloudConsentSheet.swift": 1,
        // Not a sheet at all: the sums for a plate.
        "HealthMealViews.swift": 1,
    ]

    @Test func everySheetInsideATabKeepsTheConversationInReach() throws {
        let files = try FileManager.default.contentsOfDirectory(at: Self.views, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" }
        #expect(files.count > 50)
        for file in files {
            let source = try String(contentsOf: file, encoding: .utf8)
            let sheets = [".sheet(", ".fullScreenCover(", ".popover("].map { source.components(separatedBy: $0).count - 1 }
                .reduce(0, +)
            let kept = source.components(separatedBy: ".talksInFront(").count - 1
            let own = Self.left[file.lastPathComponent] ?? 0
            // Ask's sheet puts it on itself, so the file that has it counts one more.
            let extra = file.lastPathComponent == "AskFromHere.swift" ? 1 : 0
            #expect(kept - extra + own == sheets, "\(file.lastPathComponent): \(sheets) sheets, \(kept) with talksInFront")
        }
    }

    @Test func aSheetHasAWayToEndTheConversation() throws {
        let home = try String(contentsOf: Self.views.appending(path: "HomeTalk.swift"), encoding: .utf8)
        #expect(home.contains("modifier(TalkBarInSheet()).modifier(HomeTalkSheets(isSheet: true))"))
        let bar = try String(contentsOf: Self.views.appending(path: "TalkBarInSheet.swift"), encoding: .utf8)
        // Not where the sheet shows a Talk button of its own (`TalkControlTests`).
        #expect(bar.contains("if isTalking, talk.layers.control(in: sheet) == .sheetBar { TalkBarOverSheet() }"))
        #expect(bar.contains("Button(\"Stop talking\", systemImage: \"stop.fill\") { TalkNow.stop() }"))
        #expect(bar.contains("await HandsFreeCall.shared.end()"))
        #expect(bar.contains("if HandsFreeCall.shared.dimmed { HandsFreeCallScreen() }"))
    }
}
