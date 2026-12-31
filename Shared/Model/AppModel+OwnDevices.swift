import Foundation
import InglenookCore
import Observation
#if os(iOS)
import UIKit
#endif

// One person's own devices kept in step through their own iCloud, sealed (approved by Michael on
// 26 Dec 2026; stage 3, switched off in this build). The joining, sealing and merging are in
// `InglenookCore` (`OwnDeviceState`, `OwnDeviceSync`). This is the app's side:
// - a sync runs only while Inglenook is unlocked (rule 10), one at a time: after unlocking, on coming
//   back to the foreground, on Sync now, a few seconds after a change made here, and when a look at
//   the zone finds something while Inglenook is open (`OwnDevicePace`);
// - nothing makes a CloudKit container unless `MultiDevice.allows` says yes;
// - each sync that sends anything writes one Sent log line, with sizes and no contents (rule 1);
// - what arrived goes into the vault part by part, skills as proposed (rule 4).

/// Whether a sync is out, and what went wrong last, for Settings' screen. Not kept.
@MainActor
@Observable
final class OwnDevicesActivity {
    static let shared = OwnDevicesActivity()

    var syncing = false
    /// Asked for again while one was out: runs once it ends.
    var again = false
    var problem: String?

    /// The sync is writing to the vault itself, which isn't a change to send.
    @ObservationIgnored var applying = false
    /// The first change made here since the last send was arranged, and the send waiting for a pause.
    @ObservationIgnored var changedAt: Date?
    @ObservationIgnored var sending: Task<Void, Never>?
    /// Looks at the zone now and then while Inglenook is open and unlocked.
    @ObservationIgnored var looking: Task<Void, Never>?
}

extension AppModel {
    /// Whether Settings may offer it at all in this build.
    var ownDevicesAvailable: Bool { MultiDevice.allows(.ownDevices, switchedOn: true) }

    var ownDevicesActivity: OwnDevicesActivity { OwnDevicesActivity.shared }

    func syncOwnDevicesIfOn() {
        guard MultiDevice.allows(.ownDevices, switchedOn: vault.ownDevices != nil) else { return }
        guard state == .unlocked, !isUITest else { return }
        #if canImport(CloudKit)
        keepLookingForOwnDevices()
        let activity = OwnDevicesActivity.shared
        guard !activity.syncing else {
            activity.again = true
            return
        }
        guard let transport = OwnDevicesCloudKit.make(switchedOn: true) else { return }
        activity.syncing = true
        Task { @MainActor in
            repeat {
                activity.again = false
                await runOwnDevicesSync(over: transport)
            } while activity.again && state == .unlocked && vault.ownDevices != nil
            activity.syncing = false
        }
        #endif
    }

    #if canImport(CloudKit)
    private func runOwnDevicesSync(over transport: OwnDevicesCloudKit) async {
        guard state == .unlocked else { return }
        var claimed = vault
        let activity = OwnDevicesActivity.shared
        if claimed.claimCheckIns() {
            activity.applying = true
            update { $0.claimCheckIns() }
            activity.applying = false
        }
        guard let ready = vault.readyToSync() else { return }
        var own = ready.state
        let local = ready.local
        if own.phase == .starting { try? await transport.makeZone() }
        let setup = vault.setupValues()
        var report = await OwnDeviceSync.run(&own, local: local, setup: setup, over: transport)
        if report.zoneMissing {
            try? await transport.makeZone()
            let again = await OwnDeviceSync.run(&own, local: local, setup: setup, over: transport)
            report.sends += again.sends
            report.offline = again.offline
            report.stopped = again.stopped
            report.zoneMissing = again.zoneMissing
        }
        // Locked while it was out: the vault is sealed, so nothing is written, and the next sync
        // settles the same changes again. Switched off meanwhile: nothing comes back either.
        guard state == .unlocked, vault.ownDevices?.deviceID == own.deviceID else { return }
        let settled = own
        var arrived: [OwnDeviceSection] = []
        var news: [String] = []
        let needs = setupNeeds
        activity.applying = true
        takeSetup { vault in
            vault.ownDevices = settled
            arrived = OwnDeviceSync.applyArrivals(to: &vault)
            news = OwnDeviceSync.applySetup(to: &vault, needing: needs)
            if let line = report.sentLog(at: Date()) { vault.record(line) }
        }
        activity.applying = false
        // Changes made on two devices were combined here: the others get the result now.
        if !report.offline, vault.ownDevices?.hasCombined == true { OwnDevicesActivity.shared.again = true }
        OwnDevicesActivity.shared.problem = report.offline
            ? "Inglenook couldn't reach iCloud. Check you're signed in to iCloud and online. Your changes wait here and go next time."
            : nil
        // Said once, quietly, and it goes by itself.
        if !news.isEmpty { ResultDesk.shared.say(news.joined(separator: ". ")) }
        // One answered on another device stops asking here, and one given to this device starts.
        if !Set(arrived).isDisjoint(with: [.checkIns, .checkInLog, .extraSupport]) { await syncCheckIns() }
    }

    /// Looks at the zone while Inglenook is open, and syncs when something is there. Ends by itself
    /// on a lock, on switching off, and when this device is taken out.
    private func keepLookingForOwnDevices() {
        let activity = OwnDevicesActivity.shared
        guard activity.looking == nil else { return }
        activity.looking = Task { @MainActor [weak self] in
            var pace = OwnDevicePace()
            while let own = self?.ownDevicesToLookFor {
                try? await Task.sleep(for: .seconds(pace.untilNextLook(joining: own.isPairing)))
                guard !Task.isCancelled, let self else { return }
                pace.looked(await self.lookForOwnDevices())
                guard !Task.isCancelled else { return }
            }
            activity.looking = nil
        }
    }

    private var ownDevicesToLookFor: OwnDeviceState? {
        guard state == .unlocked, let own = vault.ownDevices, !own.isStopped else { return nil }
        return own
    }

    private func lookForOwnDevices() async -> OwnDeviceLook {
        guard let own = ownDevicesToLookFor, !OwnDevicesActivity.shared.syncing,
              let transport = OwnDevicesCloudKit.make(switchedOn: true) else { return .quiet }
        let found = await OwnDeviceSync.look(own, over: transport)
        guard !Task.isCancelled, let now = ownDevicesToLookFor, now.deviceID == own.deviceID else { return .quiet }
        // Back in reach with something still waiting to go counts too.
        if found == .news || (found == .quiet && now.waitingToSend > 0) { syncOwnDevicesIfOn() }
        return found
    }
    #endif

    /// Something in the vault changed: if it is something that travels, it goes after a short pause.
    func ownDevicesChanged() {
        let activity = OwnDevicesActivity.shared
        guard vault.ownDevices != nil, !activity.applying, state == .unlocked, !isUITest else { return }
        let now = Date()
        let first = activity.changedAt ?? now
        activity.changedAt = first
        activity.sending?.cancel()
        activity.sending = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(OwnDevicePace.untilSend(firstChange: first, now: now)))
            guard !Task.isCancelled else { return }
            activity.sending = nil
            activity.changedAt = nil
            guard let self, self.state == .unlocked, self.vault.hasChangesToSync else { return }
            self.syncOwnDevicesIfOn()
        }
    }

    /// Inglenook left the screen: no more looks until it is back. A change not yet sent goes then.
    func restOwnDevices() {
        let activity = OwnDevicesActivity.shared
        activity.looking?.cancel()
        activity.looking = nil
        activity.sending?.cancel()
        activity.sending = nil
        activity.changedAt = nil
    }

    /// Sync now, from Settings.
    func syncOwnDevicesNow() { syncOwnDevicesIfOn() }

    // MARK: Switching on and off

    /// The first device makes the zone and its key; any later one asks to join and shows its code.
    func switchOnOwnDevices() {
        guard state == .unlocked, ownDevicesAvailable, vault.ownDevices == nil else { return }
        let name = Self.thisDeviceName
        update { $0.ownDevices = OwnDeviceState(deviceName: name) }
        syncOwnDevicesIfOn()
    }

    /// Takes this device off the list, so the others change the key, and forgets the zone here.
    /// What the vault holds stays on this device.
    func switchOffOwnDevices() async {
        guard state == .unlocked, let own = vault.ownDevices, !OwnDevicesActivity.shared.syncing else { return }
        #if canImport(CloudKit)
        if own.isInStep, let transport = OwnDevicesCloudKit.make(switchedOn: true) {
            var leaving = own
            OwnDevicesActivity.shared.syncing = true
            let result = await OwnDeviceSync.leave(&leaving, over: transport)
            OwnDevicesActivity.shared.syncing = false
            if state == .unlocked, let line = result.report.sentLog(at: Date()) { update { $0.record(line) } }
        }
        #endif
        guard state == .unlocked else { return }
        update { $0.ownDevices = nil }
        OwnDevicesActivity.shared.problem = nil
    }

    // MARK: Joining and approving

    /// The person taps that the code on this device matches the other's.
    @discardableResult
    func confirmOwnDeviceCode(_ code: String) -> Bool {
        guard var own = editableOwnDevices else { return false }
        let matched = own.confirmSafetyCode(code)
        if matched {
            let confirmed = own
            update { $0.ownDevices = confirmed }
            syncOwnDevicesIfOn()
        }
        return matched
    }

    /// Approves a new device, given the last ten digits of its code as typed here. Throws
    /// `OwnDeviceError` with the words to show. A wrong try is kept in the vault, so closing
    /// Inglenook doesn't give more of them, and the fifth sends the refusal to the other devices.
    func approveOwnDevice(_ join: OwnDevicePendingJoin, typed: String) throws {
        guard var own = editableOwnDevices else { throw OwnDeviceError.notReady(Self.waitForSync) }
        var refusal: (any Error)?
        do { try own.approve(join, typed: typed) } catch { refusal = error }
        let settled = own
        update { $0.ownDevices = settled }
        if !settled.pendingJoins.contains(where: { $0.id == join.id }) { syncOwnDevicesIfOn() }
        if let refusal { throw refusal }
    }

    func declineOwnDevice(_ join: OwnDevicePendingJoin) {
        guard var own = editableOwnDevices else { return }
        own.decline(join)
        let declined = own
        update { $0.ownDevices = declined }
        syncOwnDevicesIfOn()
    }

    /// Takes another device out. The key changes at the sync this starts.
    func removeOwnDevice(_ id: UUID) throws {
        guard var own = editableOwnDevices else { throw OwnDeviceError.notReady(Self.waitForSync) }
        try own.remove(id)
        let removed = own
        update { $0.ownDevices = removed }
        syncOwnDevicesIfOn()
    }

    /// Every other device is lost: starts the zone again from this device. The screen asks first.
    func startOwnDevicesOver() throws {
        guard var own = editableOwnDevices else { throw OwnDeviceError.notReady(Self.waitForSync) }
        try own.startOver()
        let started = own
        update { $0.ownDevices = started }
        syncOwnDevicesIfOn()
    }

    private static var waitForSync: String { "Wait for the sync to finish, then try again." }

    /// The state to change, only while unlocked and no sync is out, so a sync can't write over a tap.
    private var editableOwnDevices: OwnDeviceState? {
        guard state == .unlocked, !OwnDevicesActivity.shared.syncing else { return nil }
        return vault.ownDevices
    }

    /// What the other devices call this one.
    static var thisDeviceName: String {
        #if os(iOS)
        let name = UIDevice.current.name
        return name.isEmpty ? UIDevice.current.model : name
        #elseif os(macOS)
        return Host.current().localizedName ?? "Mac"
        #else
        return "This device"
        #endif
    }
}
