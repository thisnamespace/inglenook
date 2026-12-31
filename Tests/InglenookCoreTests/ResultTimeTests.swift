import Foundation
import Testing
@testable import InglenookCore

/// The bar that says what just happened goes by itself, and later with VoiceOver.
@Suite("What just happened")
struct ResultTimeTests {
    private static func source(_ path: String) throws -> String {
        try String(contentsOf: URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appending(path: path), encoding: .utf8)
    }

    @Test func everyLineGoesByItself() {
        let plain = ResultTime.lasts(hasUndo: false, voiceOver: false), undo = ResultTime.lasts(hasUndo: true, voiceOver: false)
        #expect(plain > 0 && undo > plain && undo <= 10)
        #expect(ResultTime.lasts(hasUndo: true, voiceOver: true) > undo)
        #expect(ResultTime.lasts(hasUndo: false, voiceOver: true) > plain)
        // Reminders is written as Undo goes, so the two are one time.
        #expect(TickQueue.undoFor == undo)
    }

    @Test func itsTimeWaitsWhileSomethingIsTyped() {
        var clock = ResultClock(lasts: 2)
        clock.passes(1.5, isHidden: false)
        clock.passes(20, isHidden: true)
        #expect(!clock.isOver)
        clock.passes(0.5, isHidden: false)
        #expect(clock.isOver)
    }

    @Test func oneHiddenForLongDoesNotComeBack() {
        var clock = ResultClock(lasts: 8)
        clock.passes(ResultClock.mostHidden, isHidden: true)
        #expect(clock.isOver)
    }

    /// One bar, for events, reminders and people alike: they all say it in the same place, and none draws its own.
    @Test func eventsRemindersAndPeopleSayItTheSameWay() throws {
        let model = try Self.source("Shared/Model/AppModel.swift"), form = try Self.source("Shared/Views/OpensEvents.swift")
        for name in ["func delete(_ asked: EventDelete", "func deleteReminder(", "func deleteProfile("] {
            let start = try #require(model.range(of: name), "\(name)")
            #expect(model[start.lowerBound...].prefix(1_600).contains("ResultDesk.shared.say("), "\(name)")
        }
        #expect(!form.contains("resultBanner"))
    }

    /// The question before a delete is an alert, which has a Cancel on an iPhone too.
    @Test func aDeleteAsksWithCancel() throws {
        for file in ["Shared/Views/OpensEvents.swift", "Shared/Views/ReminderDelete.swift", "Shared/Views/ProfilesView.swift"] {
            let source = try Self.source(file)
            #expect(source.contains(".alert(\"Delete "), "\(file)")
            #expect(source.contains("Button(\"Cancel\", role: .cancel) {}"), "\(file)")
        }
    }
}
