import Foundation
import InglenookCore
#if os(iOS)
import UIKit
#endif

/// Inglenook on Apple Watch, from the vault's side: the switch, its two choices, and when the watch is told
/// (`WatchLink`). What may go there is in `WatchRules`, and the design at the top of `WatchPage.swift`.
extension AppModel {
    /// Only an iPhone has a watch.
    static var offersWatch: Bool {
        #if os(iOS)
        UIDevice.current.userInterfaceIdiom == .phone
        #else
        false
        #endif
    }

    func setWatch(on: Bool) async {
        await setGrant(Grant(access: on ? .read : .off), for: .watch)
    }

    /// Switching one off reaches the small file outside the vault and the watch at once. Switching one on goes with
    /// the next page.
    func setWatchChoices(_ change: (inout WatchChoices) -> Void) {
        let before = vault.app.watch
        update { change(&$0.app.watch) }
        #if os(iOS)
        guard state == .unlocked, !isUITest, vault.app.watch.isLess(than: before) else { return }
        var outside = LockScreenStore.load()
        if outside.watch != nil {
            outside.watch?.shopping = vault.app.watch.shopping
            outside.watch?.speaks = vault.app.watch.speaks
            LockScreenStore.save(outside)
        }
        WatchLink.shared.waiting?.cancel()
        syncWatch()
        #endif
    }

    /// After any change, a moment later, so a run of them goes to the watch once. Straight away when less may show
    /// than did: the level was lowered, or the watch was switched off.
    func watchChanged() {
        #if os(iOS)
        guard state == .unlocked, !isUITest, Self.offersWatch else { return }
        let link = WatchLink.shared, isOn = vault.watchOn, level = vault.lockScreenSettings.level
        guard isOn || link.isShowing else { return }
        if isOn, !vault.app.watch.mayHoldPage {
            // Written down before the first page goes. This comes round again from `update`.
            update { $0.app.watch.mayHoldPage = true }
            return
        }
        link.waiting?.cancel()
        if link.isShowing, !isOn || OutsideLevelChange(from: link.level, to: level).lowered {
            syncWatch()
            return
        }
        link.waiting = Task {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            // Locked meanwhile: what the widget reads is still there to be read.
            if state == .unlocked { syncWatch() } else { link.syncWhileLocked() }
        }
        #endif
    }

    /// The calendars and reminders were just read, and the small file outside the vault written from them.
    func watchMayRead() {
        #if os(iOS)
        WatchLink.shared.readSince = openMark
        watchChanged()
        #endif
    }

    /// Brings the watch up to date now. The small file outside the vault is written first, since the page is made from it.
    func syncWatch() {
        #if os(iOS)
        guard state == .unlocked, !isUITest, Self.offersWatch else { return }
        let link = WatchLink.shared
        guard vault.watchOn else {
            link.sync(on: false, settings: .off, shopping: nil)
            if vault.app.watch.mayHoldPage, !link.mayHoldPage { update { $0.app.watch.mayHoldPage = false } }
            return
        }
        // Just unlocked, with nothing read yet: the file is as it was left, and isn't written from an empty day.
        guard let read = link.readSince, stillOpen(read) else {
            link.syncWhileLocked()
            return
        }
        link.takeHeldTicks()
        syncLockScreenFile()
        link.sync(on: true, settings: LockScreenStore.load(), shopping: vault.shoppingForWatch)
        #endif
    }

    /// After Face ID, before anything writes the small file: what went to the watch while Inglenook was locked goes in
    /// the Sent log. With Apple Watch off, an empty page that couldn't go before is tried again.
    func watchUnlocked() {
        #if os(iOS)
        guard !isUITest else { return }
        var outside = LockScreenStore.load()
        if let sends = outside.watch?.sends, !sends.isEmpty {
            update { $0.recordWatchSends(sends, calendar: .current) }
            saveNow()
            outside.watch?.sends = []
            LockScreenStore.save(outside)
        }
        guard !vault.watchOn else { return }
        keepWatchToClear()
        if vault.app.watch.mayHoldPage { WatchLink.shared.openToClear() }
        #endif
    }

    /// After Erase or Start again the vault is a new one, so it is told if the watch may still hold a page.
    func keepWatchToClear() {
        #if os(iOS)
        guard WatchLink.shared.mayHoldPage, !vault.app.watch.mayHoldPage else { return }
        update { $0.app.watch.mayHoldPage = true }
        #endif
    }
}

#if DEBUG
/// "-InglenookSeedWatch" beside "-InglenookUITestMode": Apple Watch on, with the briefing at Titles, times and names,
/// or at what "-InglenookWatchLevel" says (off, summary). Test mode only, in its throwaway vault. Opens with
/// "-InglenookOpenSettings applewatch".
enum WatchSeed {
    private static var arguments: [String] { ProcessInfo.processInfo.arguments }

    static var isOn: Bool { arguments.contains("-InglenookSeedWatch") }

    private static var level: BriefingLevel {
        guard let flag = arguments.firstIndex(of: "-InglenookWatchLevel"), flag + 1 < arguments.count else { return .details }
        return BriefingLevel(rawValue: arguments[flag + 1]) ?? .details
    }

    static func vault(_ fresh: Vault) -> Vault {
        var vault = fresh
        vault.policy.set(Grant(access: .read), for: .calendar)
        vault.policy.set(Grant(access: .read), for: .watch)
        vault.briefing = BriefingSettings(level: level)
        vault.app.watch.shopping = true
        return vault
    }
}
#endif
