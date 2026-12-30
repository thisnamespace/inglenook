import InglenookCore
import SwiftUI

// The money lock's screens (Michael, 27 Dec 2026): Settings, Money lock, the sheet that opens it, the
// one that sets a PIN or password, and the recovery code, shown once. What they do is in
// `AppModel+Money.swift`. The PIN, the password and the code are typed here and kept nowhere.

/// Settings, Money lock.
struct MoneyLockView: View {
    @Environment(AppModel.self) private var model
    @State private var sheet: MoneySheet?
    @State private var problem: String?
    @State private var turningOff = false
    @State private var settingAside = false
    @State private var deleting = false

    var body: some View {
        List {
            if model.moneyIsSetAside {
                Section {
                    Button("Bring it back", systemImage: "lock") { model.bringLockedMoneyBack() }
                    Button("Delete for good", role: .destructive) { deleting = true }
                } header: {
                    SectionHeader("Set aside")
                } footer: {
                    FooterText("The locked prices are still on this device, and nobody can read them. Bring the lock back if you remember the PIN or find the recovery code. To set up a new lock, bring this one back or delete it first.")
                }
                .lookRows()
            } else if !model.moneyLockIsOn {
                Section {
                    EmptyState(title: "Put money behind its own lock", systemImage: "lock",
                               message: "What your bills and subscriptions cost can have a PIN or password of its own, so opening Inglenook doesn't show it.")
                    Button("Set up the lock") { sheet = .setUp(changing: false) }
                }
                .lookRows()
            } else if model.moneyIsLocked {
                codeNotKept
                Section {
                    Button("Unlock", systemImage: "lock.open") { sheet = .unlock }
                } header: {
                    SectionHeader("Locked")
                } footer: {
                    FooterText("Unlock it to change the PIN or password, make a new recovery code or turn the lock off.")
                }
                .lookRows()
                Section {
                    Button("I can't open it") { settingAside = true }
                } footer: {
                    FooterText("Without the PIN or password, \(model.moneyBiometrics.map { $0 + " " } ?? "")or the recovery code, nobody can open it, Inglenook included.")
                }
                .lookRows()
            } else {
                codeNotKept
                Section {
                    Button("Lock now", systemImage: "lock") { model.closeMoney() }
                } header: {
                    SectionHeader("Open")
                } footer: {
                    FooterText("It locks by itself when you leave Inglenook, and 5 minutes after you unlocked it.")
                }
                .lookRows()
                Section {
                    if let name = AppModel.biometricsName {
                        Toggle("Open with \(name)", isOn: Binding(
                            get: { model.vault.moneyLock?.biometrics == true },
                            set: { on in attempt { try model.setMoneyBiometrics(on) } }))
                    }
                    Button("Change the PIN or password") { sheet = .setUp(changing: true) }
                    Button("Turn the lock off") { turningOff = true }
                } footer: {
                    FooterText("Changing it makes a new recovery code too, and the old one stops working.")
                }
                .lookRows()
            }
            if let problem {
                Section { NoticeRow(problem, kind: .problem) }
                .lookRows()
            }
            Section {
                HowThisWorksLink("What this protects", paragraphs: [
                    "Prices, every payment on the statements you keep, monthly totals and budgets are kept in a file of their own, sealed with a key that needs both your PIN or password and this device. Your passcode doesn't open it.",
                    "A bill's name and date are in Apple's Reminders, so anyone who can open Reminders can still see those.",
                    "A deleted bill's price goes a month after the bill does, in case the bill comes back.",
                    "After 5 wrong tries you wait longer each time. After 10 the PIN or password stops and you need the recovery code\(AppModel.biometricsName.map { " or " + $0 } ?? ""). Wrong tries never delete anything.",
                    "It can't protect against someone looking over your shoulder, or against a device that has been hacked while it is open."
                ])
            }
            .lookRows()
        }
        .pushedTitle("Money lock")
        .lookPage()
        .moneySheet($sheet)
        .confirmationDialog("Turn the money lock off?", isPresented: $turningOff, titleVisibility: .visible) {
            Button("Turn off") { attempt { try model.unlockMoneyForGood() } }
        } message: {
            Text("Prices, monthly totals and budgets go back with the rest of what Inglenook keeps, and show whenever Inglenook is open. Every payment kept is deleted, with any picture you chose for a place, since only the money lock may hold them. You can read the statements again.")
        }
        .confirmationDialog("Set the lock aside?", isPresented: $settingAside, titleVisibility: .visible) {
            Button("Set it aside") { Task { await model.setLockedMoneyAside() } }
        } message: {
            Text("Nothing is deleted. The locked prices stay sealed on this device, and you can give your bills new prices in the meantime.")
        }
        // An alert, as Erase is, so there is a Cancel on an iPhone too (Michael, 29 Dec 2026).
        .alert("Delete the locked prices?", isPresented: $deleting) {
            Button("Cancel", role: .cancel) {}
            Button("Delete for good", role: .destructive) { Task { await model.deleteLockedMoney() } }
        } message: {
            Text("Every price, monthly total and budget behind the lock goes and can't be brought back. Your bills, their dates and everything else stay.")
        }
    }

    /// The code is shown once, and leaving to put it somewhere closes it. Until it is said to be kept, this says so.
    @ViewBuilder private var codeNotKept: some View {
        if model.vault.moneyLock?.hasKeptCode == false {
            Section {
                NoticeRow("You haven't said you kept your recovery code.", kind: .warning)
                    .accessibilityIdentifier("money-code-not-kept")
                if model.moneyIsLocked {
                    Button("Unlock to make a new one") { sheet = .unlock }
                } else {
                    Button("Make a new one") { sheet = .newCode }
                        .accessibilityIdentifier("money-new-code")
                }
                Button("I've kept it") { model.setMoneyCodeKept(true) }
            } header: {
                SectionHeader("Recovery code")
            } footer: {
                FooterText("It opens money if you forget the PIN or password. A new one takes the place of the old one.")
            }
            .lookRows()
        }
    }

    private func attempt(_ change: () throws -> Void) {
        problem = nil
        do { try change() } catch { problem = error.localizedDescription }
    }
}

/// At the top of each money screen while the lock is on: open it, or lock it again.
/// The sheet belongs to the screen, since this row goes as soon as money opens.
struct MoneyLockedSection: View {
    @Environment(AppModel.self) private var model
    @Binding var sheet: MoneySheet?

    var body: some View {
        Section {
            if model.moneyIsLocked {
                Button("Unlock to see prices", systemImage: "lock") { sheet = .unlock }
                    .accessibilityLabel("Unlock to see prices")
                    .accessibilityIdentifier("money-unlock")
            } else {
                // Said in words: VoiceOver read the open lock's own name, "Unlock" (30 Dec 2026).
                Button("Lock prices now", systemImage: "lock") { model.closeMoney() }
                    .accessibilityLabel("Lock prices now")
                    .accessibilityIdentifier("money-lock")
            }
        }
        .lookRows()
    }
}

enum MoneySheet: Identifiable, Hashable {
    case unlock
    case setUp(changing: Bool)
    /// A new recovery code, for one that was never kept.
    case newCode
    var id: Self { self }
}

extension View {
    func moneySheet(_ sheet: Binding<MoneySheet?>) -> some View {
        self.sheet(item: sheet) { which in
            Group {
                switch which {
                case .unlock: MoneyUnlockSheet()
                case .setUp(let changing): MoneySecretSheet(changing: changing)
                case .newCode: MoneyNewCodeSheet()
                }
            }
            .talksInFront()
        }
    }
}

/// Opens money: Face ID first where it is on, then the PIN or password, or the recovery code.
private struct MoneyUnlockSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var secret = ""
    @State private var code = ""
    @State private var usingCode = false
    @State private var working = false
    @State private var problem: String?
    /// Opened with the recovery code: a new PIN comes next, since the old one is forgotten.
    @State private var choosesAgain = false

    private var kind: StoreSecret.Kind { model.vault.moneyLock?.lock.kind ?? .pin }

    var body: some View {
        if choosesAgain {
            MoneySecretSheet(changing: true)
        } else {
            NavigationStack {
                Form {
                    if usingCode {
                        Section {
                            TextField("Recovery code", text: $code, axis: .vertical)
                                .plainInput()
                                .font(.body.monospaced())
                            Button("Open with the code", action: openWithCode).disabled(code.isEmpty)
                        } footer: {
                            FooterText("25 letters and numbers, in fives. Dashes and spaces don't matter. You'll choose a new PIN or password next.")
                        }
                        .lookRows()
                        Section {
                            Button(kind == .pin ? "Use the PIN instead" : "Use the password instead") {
                                problem = nil
                                code = ""
                                usingCode = false
                            }
                            .accessibilityIdentifier("money-use-secret")
                        }
                        .lookRows()
                    } else {
                        Section {
                            MoneySecretField(title: kind == .pin ? "PIN" : "Password", kind: kind, text: $secret)
                                .onSubmit(open)
                            Button(working ? "Opening" : "Unlock", action: open)
                                .disabled(working || secret.isEmpty || model.moneyWait != nil)
                                .accessibilityIdentifier("money-unlock-open")
                            if let name = model.moneyBiometrics {
                                Button("Use \(name)") { Task { await openWithBiometrics() } }
                            }
                        } footer: {
                            // Counts down by the minute, so Unlock comes back by itself.
                            TimelineView(.periodic(from: .now, by: 15)) { _ in
                                FooterText(model.moneyWait ?? "This is the \(kind == .pin ? "PIN" : "password") you chose for money, not this device's passcode.")
                            }
                        }
                        .lookRows()
                        Section {
                            Button("Use the recovery code") {
                                problem = nil
                                usingCode = true
                            }
                        }
                        .lookRows()
                    }
                    if let problem {
                        Section { NoticeRow(problem, kind: .problem) }
                        .lookRows()
                    }
                }
                .numberPadDone()
                .lookPage()
                .navigationTitle("Unlock money")
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .wayOut(.cancel(hasChanges: false))
            }
            .task { if model.moneyBiometrics != nil { await openWithBiometrics() } }
            #if os(macOS)
            .frame(minWidth: 420, minHeight: 320)
            #endif
        }
    }

    private func open() {
        guard !working, !secret.isEmpty else { return }
        let typed = secret
        secret = ""
        working = true
        problem = nil
        Task {
            defer { working = false }
            do {
                try await model.openMoney(with: typed)
                dismiss()
            } catch {
                problem = error.localizedDescription
            }
        }
    }

    private func openWithBiometrics() async {
        do {
            if try await model.openMoneyWithBiometrics() { dismiss() }
        } catch KeyVaultError.cancelled {
            // They chose not to: the field is there.
        } catch {
            problem = error.localizedDescription
        }
    }

    private func openWithCode() {
        problem = nil
        guard let typed = RecoveryCode(typed: code) else {
            return problem = "That isn't a recovery code, or one character is wrong. Check it and try again."
        }
        do {
            try model.openMoney(with: typed)
            code = ""
            choosesAgain = true
        } catch {
            problem = error.localizedDescription
        }
    }
}

/// Chooses the PIN or password, the first time or a new one, then shows the recovery code.
private struct MoneySecretSheet: View {
    let changing: Bool
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var kind = StoreSecret.Kind.pin
    @State private var secret = ""
    @State private var again = ""
    @State private var biometrics = true
    @State private var working = false
    @State private var problem: String?
    @State private var code: RecoveryCode?

    var body: some View {
        NavigationStack {
            Group {
                if let code { RecoveryCodeView(code: code) { dismiss() } } else { form }
            }
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 420)
        #endif
    }

    private var form: some View {
        Form {
            Section {
                Picker("Lock with", selection: $kind) {
                    Text("PIN").tag(StoreSecret.Kind.pin)
                    Text("Password").tag(StoreSecret.Kind.password)
                }
                MoneySecretField(title: kind == .pin ? "PIN" : "Password", kind: kind, text: $secret, isNew: true)
                    // Pasted or filled in whole, so there is no slip in typing for the second box to catch.
                    .onChange(of: secret) { before, now in
                        if kind == .password, now.count - before.count >= 8 { again = now }
                    }
                MoneySecretField(title: kind == .pin ? "PIN again" : "Password again", kind: kind, text: $again, isNew: true)
                if let problem { NoticeRow(problem, kind: .problem) }
            } footer: {
                FooterText(kind == .pin
                    ? "6 to 12 digits. Don't use this device's passcode, a birthday or a pattern."
                    : "At least 10 characters. Three or four unrelated words are easy to remember and hard to guess.")
            }
            .lookRows()
            .onChange(of: kind) {
                secret = ""
                again = ""
                problem = nil
            }
            if !changing, let name = AppModel.biometricsName {
                Section {
                    Toggle("Open with \(name) too", isOn: $biometrics)
                } footer: {
                    FooterText("\(name) opens it day to day, and the PIN or password is there when it can't. A face or finger added to this device later won't open it.")
                }
                .lookRows()
            }
        }
        .numberPadDone()
        .lookPage()
        .navigationTitle(changing ? "New PIN or password" : "Money lock")
        // Left while it saves, the lock may be on with its code unseen: Money lock then says so and offers a new one.
        .wayOut(.cancel(hasChanges: false), holdsSwipe: working)
        .saveButton(working ? "Saving" : "Next",
                    missing: WhatIsMissing.moneySecret(length: secret.count, again: again.count, isPIN: kind == .pin)) {
            if !working { save() }
        }
    }

    private func save() {
        problem = StoreSecret.problem(secret, again: again, kind: kind, avoiding: model.moneyDigitsToAvoid)
        guard problem == nil else { return }
        let chosen = secret
        working = true
        Task {
            defer { working = false }
            do {
                let made = changing
                    ? try await model.changeMoneySecret(kind, secret: chosen)
                    : try await model.lockMoney(kind, secret: chosen, biometrics: biometrics && AppModel.biometricsName != nil)
                secret = ""
                again = ""
                code = made
            } catch {
                problem = error.localizedDescription
            }
        }
    }
}

/// A new recovery code for the lock as it is, when the last one wasn't kept. The old one stops working.
private struct MoneyNewCodeSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var code: RecoveryCode?
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            Group {
                if let code {
                    RecoveryCodeView(code: code) { dismiss() }
                } else {
                    Form {
                        Section { if let problem { NoticeRow(problem, kind: .problem) } }
                            .lookRows()
                    }
                    .lookPage()
                    .navigationTitle("New recovery code")
                    .wayOut(.close)
                }
            }
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
        }
        .onAppear {
            guard code == nil else { return }
            do { code = try model.newMoneyRecoveryCode() } catch { problem = error.localizedDescription }
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 420)
        #endif
    }
}

/// The recovery code, shown this once.
private struct RecoveryCodeView: View {
    @Environment(AppModel.self) private var model
    let code: RecoveryCode
    let done: () -> Void
    @State private var kept = false

    var body: some View {
        Form {
            Section {
                // On one line where it fits, else two groups or one to a line: the text's own
                // wrapping broke a group in two at the largest size ("4WS" / "4C", 28 Dec 2026),
                // and a code copied down wrong locks the family out.
                ViewThatFits(in: .horizontal) {
                    Text(code.shown)
                    lines(of: 2)
                    lines(of: 1)
                }
                    .font(.title3.monospaced())
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .ignore)
                    .accessibilityAddTraits(.isStaticText)
                    .privacySensitive()
                    // Letter by letter, so it can be written down from VoiceOver.
                    .accessibilityLabel("Recovery code: " + code.shown.map(String.init).joined(separator: " "))
                    .accessibilityIdentifier("recovery-code")
                CopySecretButton(secret: code.shown)
            } header: {
                SectionHeader("Your recovery code")
            } footer: {
                FooterText("Write it down, or keep it in your password manager. It opens money if you forget the PIN or password. Inglenook shows it this once and doesn't keep it.")
            }
            .lookRows()
            Section {
                Toggle("I've kept it somewhere safe", isOn: $kept)
                    .onChange(of: kept) { _, isKept in model.setMoneyCodeKept(isKept) }
            } footer: {
                FooterText("Not in a photo or a note on this device: anyone who can open it could read it. Until this is on, Money lock offers you a new code.")
            }
            .lookRows()
        }
        .lookPage()
        .navigationTitle("Keep this code")
        // A swipe is too easy to do by accident over something shown once.
        .wayOut(.close, holdsSwipe: true, leave: done)
    }

    /// The code's groups, `each` to a line, joined as they are on one line.
    private func lines(of each: Int) -> some View {
        let groups = code.shown.split(separator: "-").map(String.init)
        let rows = stride(from: 0, to: groups.count, by: each).map { start in
            groups[start..<min(start + each, groups.count)].joined(separator: "-")
                + (start + each < groups.count ? "-" : "")
        }
        return VStack(alignment: .leading, spacing: 2) {
            ForEach(rows, id: \.self) { Text($0).fixedSize() }
        }
    }
}

private struct MoneySecretField: View {
    let title: String
    let kind: StoreSecret.Kind
    @Binding var text: String
    var isNew = false

    var body: some View {
        SecureField(title, text: $text)
            .plainInput()
            #if os(iOS)
            .keyboardType(kind == .pin ? .numberPad : .default)
            // Not offered as this app's saved password: it isn't one, and iOS would fill it for anyone
            // who can unlock the phone.
            .textContentType(isNew ? .oneTimeCode : nil)
            #endif
    }
}
