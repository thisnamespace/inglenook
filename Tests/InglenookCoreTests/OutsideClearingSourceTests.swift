import Foundation
import Testing
@testable import InglenookCore

/// The app's side of rule 10 when the level outside the lock drops, and on Erase. The app can't be
/// built here, so these read its source, as `RepositoryRulesTests` does. What to clear is decided
/// in core (`OutsideLevelChange`, tested in `OutsideLevelChangeTests`); these check the app asks it.
@Suite("Clearing what shows outside the lock, in the app")
struct OutsideClearingSourceTests {
    static func source(_ path: String) throws -> String {
        try String(contentsOf: RepositoryRulesTests.repo.appendingPathComponent(path), encoding: .utf8)
    }

    /// The body of a method indented four spaces, from its `func` line to its closing brace.
    static func body(of signature: String, in source: String) -> String? {
        guard let start = source.range(of: signature),
              let end = source.range(of: "\n    }\n", range: start.upperBound..<source.endIndex) else { return nil }
        return String(source[start.lowerBound..<end.upperBound])
    }

    static let model = "Shared/Model/AppModel.swift"

    @Test func everyChangeToTheVaultLooksForTheLevelOutsideTheLock() throws {
        let update = try #require(Self.body(of: "func update(_ change: (inout Vault) -> Void)", in: Self.source(Self.model)))
        #expect(update.contains("lockScreenSettings.level"))
        #expect(update.contains("OutsideLevelChange(from:"))
        #expect(update.contains("outsideLevelChanged("))
    }

    @Test func aLevelChangeTakesDownAndRewordsEverySurface() throws {
        let handler = try #require(Self.body(of: "func outsideLevelChanged(", in: Self.source(Self.model)))
        for step in ["removeDeliveredNotifications", "change.delivered(toRemove:", "CheckInAlarmScheduler.cancelAll()", "syncBriefing()", "syncCheckIns()",
                     "TaskTimerScheduler.start(", "SitWithMeActivity.start("] {
            #expect(handler.contains(step), "outsideLevelChanged no longer does \(step)")
        }
    }

    /// If the Keychain refuses a new key, Erase locks at once, and the sync that would rewrite the
    /// lock-screen file never runs. So the file goes before the lock, not in a task after it.
    @Test func eraseClearsTheLockScreenFileBeforeItCanLock() throws {
        let source = try Self.source(Self.model)
        let erase = try #require(Self.body(of: "func eraseEverything()", in: source))
        let cleared = try #require(erase.range(of: "clearOutsideNow()"))
        let locks = try #require(erase.range(of: "lock()", options: .backwards))
        #expect(cleared.upperBound < locks.lowerBound)
        let again = try #require(Self.body(of: "func startAgain()", in: source))
        #expect(again.contains("clearOutsideNow()"))
        let now = try #require(Self.body(of: "private func clearOutsideNow()", in: source))
        #expect(now.contains("LockScreenStore.save(.off)"))
        #expect(now.contains("CheckInClipStore.eraseAll()"))
        #expect(now.contains("CheckInAlarmScheduler.cancelAll()"))
        #expect(now.contains("reloadAllTimelines()"))
    }

    /// iOS's print sheet shows the pages, and its controller lasts as long as the app does.
    @Test func whatIsBeingPrintedGoesAtALock() throws {
        let lock = try #require(Self.body(of: "func lock()", in: Self.source(Self.model)))
        #expect(lock.contains("PlainPaper.putAway()"))
        let paper = try Self.source("Shared/Views/PlainPaper.swift")
        let putAway = try #require(Self.body(of: "static func putAway()", in: paper))
        #expect(putAway.contains(".dismiss(animated: false)") && putAway.contains("letGo()"))
        let letGo = try #require(Self.body(of: "private static func letGo()", in: paper))
        #expect(letGo.contains("printingItem = nil") && letGo.contains("printFormatter = nil"))
        for file in try RepositoryRulesTests.swiftFiles(in: ["Shared"]) where file.source.contains("UIPrintInteractionController") {
            #expect(file.path.hasSuffix("Shared/Views/PlainPaper.swift"))
        }
    }

    /// What a lock takes out of memory, Erase does too, so nothing of the old vault is on a screen of the new one.
    @Test func eraseClearsTheMemoryALockDoes() throws {
        let source = try Self.source(Self.model)
        let lock = try #require(Self.body(of: "func lock()", in: source)), erase = try #require(Self.body(of: "func eraseEverything()", in: source))
        for step in ["writeTicksNow()", "ResultDesk.shared.putAway()", "AnswerSpeaker.shared.stop()", "PlainPaper.putAway()", "stopSteps()", "lockWatch.locked()",
                     "events = []", "reminders = []", "pending = []", "undone = []", "skillResults = []", "justKept = nil", "splitDone = nil",
                     "answerConsent(false)", "answerCost(.notNow)", "forgetPrivateChat()", "clearThread()", "shieldReads.clear()", "stickerDesk.clear()",
                     "homeLinkActivity.clear()", "familyChatDesk.clear()", "homeControl.clear()", "mail.clear()", "forgetTravel()", "forgetWeather()"] {
            #expect(lock.contains(step) && erase.contains(step), "\(step)")
        }
        // A tick is written while the vault that says whether it may be is still here.
        let ticks = try #require(erase.range(of: "writeTicksNow()")), fresh = try #require(erase.range(of: "vault = .fresh"))
        #expect(ticks.upperBound < fresh.lowerBound)
    }

    /// An empty page that can't go to the watch now is owed, and tried at each unlock until it does.
    @Test func theWatchIsLeftWithNothingAfterEraseOrOff() throws {
        let erase = try #require(Self.body(of: "func eraseEverything()", in: Self.source(Self.model)))
        let fresh = try #require(erase.range(of: "vault = .fresh"))
        let owed = try #require(erase.range(of: "keepWatchToClear()"))
        let saved = try #require(erase.range(of: "saveNow()"))
        #expect(fresh.upperBound < owed.lowerBound && owed.upperBound < saved.lowerBound)
        let watch = try Self.source("Shared/Model/AppModel+Watch.swift")
        let unlocked = try #require(Self.body(of: "func watchUnlocked()", in: watch))
        #expect(unlocked.contains("keepWatchToClear()") && unlocked.contains("openToClear()"))
        let choices = try #require(Self.body(of: "func setWatchChoices(", in: watch))
        #expect(choices.contains("LockScreenStore.save(") && choices.contains("syncWatch()"))
        #expect(!watch.contains("vault.meals.list"))
    }

    /// Every answer stops a check-in's alarm, Done on the lock screen included, and iOS is asked
    /// whether Inglenook may set alarms only as the switch goes on.
    @Test func anyAnswerCancelsTheAlarmAndOnlyItsSwitchAsksPermission() throws {
        let answer = try #require(Self.body(of: "func answer(_ answer: CheckInAnswer", in: Self.source("Shared/Model/AppModel+CheckIns.swift")))
        #expect(answer.contains("CheckInAlarmScheduler.cancel("))
        let tick = try #require(Self.body(of: "static func record(checkInID:", in: Self.source("Shared/Briefing/CheckInLedgerStore.swift")))
        #expect(tick.contains("cancelAlarm?("))
        #expect(try Self.source("Shared/Model/CheckInScheduler.swift").contains("CheckInTick.cancelAlarm = {"))
        let editor = "Shared/Views/CheckInViews.swift"
        for file in try RepositoryRulesTests.swiftFiles(in: ["Shared"]) where file.source.contains("CheckInAlarmScheduler.askPermission()") {
            #expect(file.path.hasSuffix(editor))
        }
        // AlarmKit asks by itself when an app sets an alarm it hasn't asked about.
        let match = try #require(Self.body(of: "private static func match(", in: Self.source("Shared/Model/CheckInAlarmScheduler.swift")))
        let guarded = try #require(match.range(of: "guard isAllowed else { return }"))
        let schedules = try #require(match.range(of: ".schedule("))
        #expect(guarded.upperBound < schedules.lowerBound)
    }

    /// Delivered notifications are told apart by their identifiers, so the schedulers use core's.
    @Test func theSchedulersUseCoresPrefixes() throws {
        #expect(try Self.source("Shared/Model/BriefingScheduler.swift").contains("prefix = LockScreenItem.briefingPrefix"))
        #expect(try Self.source("Shared/Model/NudgeScheduler.swift").contains("prefix = LockScreenItem.nudgePrefix"))
        #expect(try Self.source("Shared/Model/CheckInScheduler.swift").contains("prefix = LockScreenItem.checkInPrefix"))
    }
}
