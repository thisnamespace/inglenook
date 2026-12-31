import Foundation
import InglenookCore

// The setup one person's devices share (Michael's yes, 31 Dec 2026). What is in it and how it is settled are in
// `InglenookCore` (`SetupBook`). This is the app's side: what this device can't switch on by itself, what follows
// a change that arrived, and the person's answers.

extension AppModel {
    /// Sources that iOS, or Apple Health's own sheet, has to be asked about here before they can be on. A source
    /// switched on elsewhere stays off here until the person does that (`Vault.setupToFinish`).
    var setupNeeds: Set<ConnectorID> {
        // Apple Health never says whether it may be read, so each kind is asked for here.
        var needs: Set<ConnectorID> = [.health, .healthSteps, .healthStanding, .healthActivity, .healthWeight]
        if !sources.calendarAllowed { needs.insert(.calendar) }
        if !sources.remindersAllowed { needs.insert(.reminders) }
        if !photos.allowed { needs.insert(.photos) }
        if !locationFinder.isAllowed {
            if !knowsHome { needs.formUnion(ConnectionRun.placeKinds) }
            if vault.travel.start == .currentLocation { needs.insert(.travel) }
        }
        return needs
    }

    /// Does `change` to the vault, then what a changed setting brings with it on this device, as switching it on
    /// the screen would. Nothing here asks iOS for anything.
    func takeSetup(_ change: (inout Vault) -> Void) {
        let brains = BrainFeature.allCases.map { vault.brain(for: $0) }
        let logos = vault.policy.grant(for: .companyLogos).access
        let gmail = vault.policy.grant(for: .gmail).access
        update(change)
        // No earlier turn goes to a new AI.
        startNewSessions(for: zip(BrainFeature.allCases, brains).filter { vault.brain(for: $0.0) != $0.1 }.map(\.0))
        syncCaptureInbox()
        if logos > .off, vault.policy.grant(for: .companyLogos).access == .off { forgetCompanyLogos() }
        if gmail > .off, vault.policy.grant(for: .gmail).access == .off, vault.mail.isSignedIn {
            Task { await signOutOfGoogle() }
        }
    }

    /// "Which setup do you want to keep?"
    func chooseSetup(keepMine: Bool) {
        guard state == .unlocked, !OwnDevicesActivity.shared.syncing else { return }
        let needs = setupNeeds
        takeSetup { $0.chooseSetup(keepMine: keepMine, needing: needs) }
        syncOwnDevicesNow()
        Task { await refresh() }
    }

    /// Back to how this device was: it stops syncing first, as with Stop syncing on this device, and nothing put
    /// back is sent. Back to how the others were: every device follows.
    func goBackSetup() async {
        guard state == .unlocked, !OwnDevicesActivity.shared.syncing, let aside = vault.setupHere.aside else { return }
        var needs = setupNeeds
        if aside.wasThisDevice {
            if vault.ownDevices != nil { await switchOffOwnDevices() }
            guard state == .unlocked, vault.ownDevices == nil else { return }
            // Apple Health was asked about here already, for what was on then.
            needs.subtract([.health, .healthSteps, .healthStanding, .healthActivity, .healthWeight])
        }
        takeSetup { $0.goBackSetup(needing: needs) }
        if !aside.wasThisDevice { syncOwnDevicesNow() }
        await refresh()
    }

    func forgetSetupAside() {
        update { $0.setupHere.aside = nil }
    }

    func setSharesAIKeys(_ share: Bool) {
        update { $0.setupHere.shareKeys = share }
        syncOwnDevicesNow()
    }

    /// Finishes one source that is on for the group: iOS asks, or the sign-in opens, as for any switch.
    func finishSetup(_ id: ConnectorID) async {
        let grant = vault.setupGrant(for: id)
        // Asked first, as when several are switched on together (`ConnectionRun`). A no still goes on.
        if ConnectionRun.placeKinds.contains(id), !isUITest { _ = await locationFinder.allow() }
        await setGrant(grant, for: id)
        syncOwnDevicesNow()
    }
}
