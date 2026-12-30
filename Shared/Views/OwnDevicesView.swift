import InglenookCore
import SwiftUI

/// Settings, Screens, Your devices: one person's own iPhone, iPad and Mac kept in step through their own
/// iCloud, sealed so only their devices can open it (stage 3, switched off in this build; approved
/// by Michael on 26 Dec 2026). Settings links here only while `MultiDevice` allows it.
struct OwnDevicesView: View {
    @Environment(AppModel.self) private var model
    @State private var confirmOn = false
    @State private var confirmOff = false
    @State private var confirmStartOver = false
    @State private var removing: OwnDevice?
    @State private var notice: String?
    @State private var noticeKind: NoticeRow.Kind = .note

    private var own: OwnDeviceState? { model.vault.ownDevices }
    private var busy: Bool { model.ownDevicesActivity.syncing }
    private var isMember: Bool { if case .member = own?.phase { true } else { false } }

    var body: some View {
        Form {
            Section {
                Toggle("Keep my devices in step", isOn: Binding(
                    get: { own != nil },
                    set: { on in if on { confirmOn = true } else { confirmOff = true } }
                ))
                .disabled(busy || !model.ownDevicesAvailable)
                if let notice { NoticeRow(notice, kind: noticeKind) }
            } footer: {
                FooterText(Self.whatTravels)
            }
            .lookRows()

            if let own {
                switch own.phase {
                case .starting:
                    Section {
                        NoticeRow("Looking for your other devices in iCloud.", kind: .note)
                        syncNowButton
                    }
                    .lookRows()
                case .joining:
                    joiningSection(own)
                case .member:
                    memberSections(own)
                case .stopped(let words):
                    Section {
                        NoticeRow(words, kind: .warning)
                    }
                    .lookRows()
                }
            }
        }
        // What was said while joining ("Thanks… once one of them approves it") is out of date once
        // another device has approved this one: it stayed after that (two-device test, 28 Dec 2026).
        .onChange(of: isMember) { _, member in if member, noticeKind == .done { notice = nil } }
        .pushedTitle("Your devices")
        .confirmationDialog("Keep this device in step with your others?", isPresented: $confirmOn, titleVisibility: .visible) {
            Button("Keep in step") { model.switchOnOwnDevices() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("If another of your devices is in step already, what the two hold is combined. Something changed on both keeps what the other device has.")
        }
        .confirmationDialog("Stop keeping this device in step?", isPresented: $confirmOff, titleVisibility: .visible) {
            Button("Stop", role: .destructive) { Task { await model.switchOffOwnDevices() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("What this device holds stays here. Your other devices stop seeing its changes, and change their key.")
        }
        .confirmationDialog("Start again from this device?", isPresented: $confirmStartOver, titleVisibility: .visible) {
            Button("Start again", role: .destructive) { run { try model.startOwnDevicesOver() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Only if you no longer have any device that's in step. What they put in iCloud can't be opened, so it's replaced by what this device holds. Any device still in step has to switch off and on again.")
        }
        .confirmationDialog(removing.map { "Remove \($0.name)?" } ?? "", isPresented: Binding(
            get: { removing != nil }, set: { if !$0 { removing = nil } }
        ), titleVisibility: .visible) {
            Button("Remove", role: .destructive) {
                if let device = removing { run { try model.removeOwnDevice(device.id) } }
                removing = nil
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("It stops getting changes, and your devices change their key so it can't open anything new. What it holds stays on it.")
        }
        .lookPage()
    }

    // MARK: Joining

    @ViewBuilder
    private func joiningSection(_ own: OwnDeviceState) -> some View {
        Section {
            if let code = own.safetyCode {
                SafetyCodeText(code: code)
                Button("The codes match") {
                    if model.confirmOwnDeviceCode(code) {
                        show("Thanks. This device opens what the others hold once one of them approves it.", .done)
                    } else {
                        show("The code changed. Compare the new one.", .warning)
                    }
                }
                .disabled(busy)
            } else {
                NoticeRow("Reaching your other devices in iCloud.", kind: .note)
            }
            syncNowButton
        } header: {
            SectionHeader("Approve this device")
        } footer: {
            FooterText("On a device that's in step already, open Settings, Screens, Your devices. It shows the first six groups of this code. Check each is the same as here, type the last two groups there and approve this device. Then tap The codes match here.")
        }
        .lookRows()

        Section {
            Button("Start again from this device", role: .destructive) { confirmStartOver = true }
                .disabled(busy)
        } header: {
            SectionHeader("Lost your other devices?")
        } footer: {
            FooterText("Only your devices hold the key, so if you've lost every one, nothing can open what they put in iCloud. Restore your encrypted copy in Settings, Backup first, then start again here.")
        }
        .lookRows()
    }

    // MARK: In step

    @ViewBuilder
    private func memberSections(_ own: OwnDeviceState) -> some View {
        let joins = own.pendingJoins
        if !joins.isEmpty {
            Section {
                ForEach(joins) { join in
                    OwnDeviceJoinRow(join: join) { words in
                        if let words { show(words, .problem) } else { notice = nil }
                    }
                }
            } header: {
                SectionHeader("Waiting to join")
            } footer: {
                FooterText("Approve only if all six groups are the same on the new device. If they aren't, someone else's device may be asking: decline it. Five wrong tries at the last ten digits decline it too.")
            }
            .lookRows()
        }

        Section {
            ValueRow("This device", value: own.deviceName.isEmpty ? "This device" : own.deviceName)
            if own.otherDevices.isEmpty {
                Text("No other devices yet. Switch this on in Inglenook on your other device, and approve it here.")
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(own.otherDevices) { device in
                HStack {
                    Text(device.name)
                    Spacer(minLength: 16)
                    Button("Remove", role: .destructive) { removing = device }
                        .buttonStyle(.borderless)
                        .disabled(busy)
                        .accessibilityLabel("Remove \(device.name)")
                }
            }
        } header: {
            SectionHeader("Devices in step")
        }
        .lookRows()

        Section {
            ValueRow("Last synced", value: own.lastSynced.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "Not yet")
            if own.waitingToSend > 0 {
                ValueRow("Waiting to send", value: own.waitingToSend == 1 ? "1 change" : "\(own.waitingToSend) changes")
            }
            if let problem = model.ownDevicesActivity.problem { NoticeRow(problem, kind: .warning) }
            if let update = own.updateNote { NoticeRow(update, kind: .warning) }
            ForEach(own.refusedReasons, id: \.self) { reason in NoticeRow(reason, kind: .warning) }
            syncNowButton
        } header: {
            SectionHeader("Sync")
        } footer: {
            FooterText("While Inglenook is open, a change goes to your other devices within a few seconds, and it looks for theirs about every 20 seconds, or every minute when it's quiet. It never syncs while it's locked, so a change waits until you next open Inglenook. Everything sent is listed in the Sent log, with its size.")
        }
        .lookRows()
    }

    private var syncNowButton: some View {
        Button(busy ? "Syncing" : "Sync now") { model.syncOwnDevicesNow() }
            .disabled(busy)
    }

    // MARK: Helpers

    private func run(_ action: () throws -> Void) {
        do {
            try action()
            notice = nil
        } catch OwnDeviceError.refused(let words), OwnDeviceError.notReady(let words) {
            show(words, .problem)
        } catch {
            show(error.localizedDescription, .problem)
        }
    }

    private func show(_ words: String, _ kind: NoticeRow.Kind) {
        notice = words
        noticeKind = kind
    }

    static let whatTravels = "Your settings, people, skills, check-ins, meals, gifts, wish lists and what Inglenook knows go to your other devices, sealed in your iCloud so only they can open it. Apple sees only sizes and times. Your brain keys, grants, the Sent log, conversations and which person is you stay on each device. A skill from another device waits for your approval here. Each check-in asks on one device, chosen on its own screen, and an answer on any of them counts once they're in step. With Money lock on, prices stay on that device. Pictures in collections don't travel yet."
}

/// "Sam's iPad wants to keep in step": six groups to compare, the last two to type, then approve.
private struct OwnDeviceJoinRow: View {
    @Environment(AppModel.self) private var model
    let join: OwnDevicePendingJoin
    /// Words for the top of the screen once this row has gone, or nil to clear them.
    let tell: (String?) -> Void
    @State private var typed = ""
    @State private var problem: String?

    private var busy: Bool { model.ownDevicesActivity.syncing }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(join.title).fixedSize(horizontal: false, vertical: true)
            if let shown = model.vault.ownDevices?.codeToCompare(for: join) {
                SafetyCodeEntry(shown: shown, deviceName: join.name, typed: $typed)
                if let problem { NoticeRow(problem, kind: .problem) }
                Button("Approve") { approve() }
                    .disabled(busy || !TypedCode.isComplete(typed))
                    .accessibilityLabel("Approve \(join.name)")
            }
            Button("Decline", role: .destructive) { model.declineOwnDevice(join) }
                .disabled(busy)
                .accessibilityLabel("Decline \(join.name)")
        }
        .buttonStyle(.borderless)
    }

    private func approve() {
        do {
            try model.approveOwnDevice(join, typed: typed)
            problem = nil
            tell(nil)
        } catch OwnDeviceError.refused(let words) {
            // Cleared, so a second tap can't use up another try on the same digits.
            typed = ""
            show(words)
        } catch OwnDeviceError.notReady(let words) {
            show(words)
        } catch {
            show(error.localizedDescription)
        }
    }

    /// Beside the field while the request is still here, and at the top once it was declined.
    private func show(_ words: String) {
        let waiting = model.vault.ownDevices?.pendingJoins.contains { $0.id == join.id } == true
        problem = waiting ? words : nil
        tell(waiting ? nil : words)
        AccessibilityNotification.Announcement(words).post()
    }
}
