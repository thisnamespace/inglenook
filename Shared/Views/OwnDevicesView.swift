import InglenookCore
import SwiftUI

/// Settings, Your devices: one person's own iPhone, iPad and Mac kept in step through their own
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
        .pushedTitle("Your devices")
        .confirmationDialog("Keep this device in step with your others?", isPresented: $confirmOn, titleVisibility: .visible) {
            Button("Keep in step") { model.switchOnOwnDevices() }
        } message: {
            Text("If another of your devices is in step already, what this device holds is replaced by what that one holds. To keep what is here, make an encrypted copy first.")
        }
        .confirmationDialog("Stop keeping this device in step?", isPresented: $confirmOff, titleVisibility: .visible) {
            Button("Stop", role: .destructive) { Task { await model.switchOffOwnDevices() } }
        } message: {
            Text("What this device holds stays here. Your other devices stop seeing its changes, and change their key.")
        }
        .confirmationDialog("Start again from this device?", isPresented: $confirmStartOver, titleVisibility: .visible) {
            Button("Start again", role: .destructive) { run { try model.startOwnDevicesOver() } }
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
                Text(code)
                    .font(.body.monospacedDigit())
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .accessibilityLabel(Self.spoken(code))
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
            FooterText("On a device that's in step already, open Settings, Your devices. Check its code is the same as this one, digit for digit, then approve this device there and tap The codes match here.")
        }
        .lookRows()

        Section {
            Button("Start again from this device", role: .destructive) { confirmStartOver = true }
                .disabled(busy)
        } header: {
            SectionHeader("Lost your other devices?")
        } footer: {
            FooterText("Only your devices hold the key, so if you've lost every one, nothing can open what they put in iCloud. Restore your encrypted copy in Settings, Encrypted copy first, then start again here.")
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
                    VStack(alignment: .leading, spacing: 8) {
                        Text(join.title)
                        if let code = own.safetyCode(for: join) {
                            Text(code)
                                .font(.body.monospacedDigit())
                                .foregroundStyle(Brand.inkMuted)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityLabel(Self.spoken(code))
                            Button("The codes match, approve") {
                                run { try model.approveOwnDevice(join, code: code) }
                            }
                            .disabled(busy)
                        }
                        Button("Decline", role: .destructive) { model.declineOwnDevice(join) }
                            .disabled(busy)
                    }
                    .buttonStyle(.borderless)
                }
            } header: {
                SectionHeader("Waiting to join")
            } footer: {
                FooterText("Approve only if the code on the new device is the same, digit for digit. If it isn't, someone else's device may be asking: decline it.")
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
            FooterText("Inglenook syncs when you unlock it and when you come back to it, never while it's locked. Each sync is listed in the Sent log, with its size.")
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

    /// Read a group at a time: "40312, 59781, ...".
    static func spoken(_ code: String) -> String {
        code.split(separator: " ").joined(separator: ", ")
    }

    static let whatTravels = "Your settings, people, skills, check-ins, meals, gifts and what Inglenook knows go to your other devices, sealed in your iCloud so only they can open it. Apple sees only sizes and times. Your brain keys, grants, the Sent log, conversations and which person is you stay on each device. A skill from another device waits for your approval here."
}
