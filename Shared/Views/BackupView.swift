import InglenookCore
import SwiftUI
import UniformTypeIdentifiers

/// The copy as a file for iOS's own save sheet, so Inglenook writes it nowhere itself: it goes
/// straight to the place the person picks.
struct EncryptedCopyDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.data] }
    var data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

/// Copies a passphrase or a recovery code, for a password manager. Not passed to the person's other devices,
/// and on iPhone and iPad gone from the clipboard after two minutes.
struct CopySecretButton: View {
    let secret: String
    @State private var copied = false
    #if os(iOS)
    private static let copiedWords = "Copied for 2 minutes"
    #else
    // A Mac's clipboard has no time limit.
    private static let copiedWords = "Copied"
    #endif

    var body: some View {
        Button(copied ? Self.copiedWords : "Copy it", systemImage: copied ? "checkmark" : "doc.on.doc") {
            #if os(iOS)
            UIPasteboard.general.setItems([[UTType.plainText.identifier: secret]],
                                          options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(120)])
            #else
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(secret, forType: .string)
            #endif
            copied = true
        }
    }
}

/// Settings, Encrypted copy: make a copy of what Inglenook has stored, sealed with a passphrase,
/// and restore from one. For moving to a new phone, since the vault is in no backup.
struct BackupView: View {
    @Environment(AppModel.self) private var model
    @State private var passphrase = ""
    @State private var again = ""
    /// A passphrase Inglenook made, shown until the copy is saved. iOS offers its own strong passwords only
    /// to an app tied to a website, which Inglenook isn't.
    @State private var made: String?
    @State private var working = false
    @State private var document: EncryptedCopyDocument?
    @State private var saving = false
    @State private var madeResult: String?
    @State private var madeWorked = false

    @State private var choosing = false
    @State private var chosen: Data?
    @State private var restorePassphrase = ""
    @State private var confirmRestore = false
    @State private var restoreResult: String?
    @State private var restoreWorked = false

    var body: some View {
        Form {
            Section {
                // When the last copy was made, and a suggestion when one is due. The vault is in no
                // backup, so this copy is the only way to keep what Inglenook stores.
                Text(EncryptedCopyReminder.status(last: model.vault.lastEncryptedCopyAt,
                                                  hasSomethingToKeep: EncryptedCopyReminder.hasSomethingToKeep(model.vault)))
            } footer: {
                FooterText(EncryptedCopyReminder.vaultBackupLine(ownDevicesOn: model.vault.ownDevices != nil))
            }
            .lookRows()
            Section {
                SecureField("Passphrase", text: $passphrase)
                    .plainInput()
                    // The second box catches a slip in typing. Words that arrive all at once, pasted or
                    // from a password manager, have none, and iOS fills only the box that was tapped.
                    .onChange(of: passphrase) { before, now in
                        if now.count - before.count >= 8 { again = now }
                    }
                SecureField("Passphrase again", text: $again)
                    .plainInput()
                if let made, made == passphrase {
                    Text(made)
                        .font(.body.monospaced())
                        .textSelection(.enabled)
                        .privacySensitive()
                        .accessibilityLabel("The passphrase: " + made.map(String.init).joined(separator: " "))
                    CopySecretButton(secret: made)
                    NoticeRow("Save this in your password manager before you make the copy. Inglenook doesn't keep it.", kind: .warning)
                } else {
                    Button("Make a strong passphrase for me", systemImage: "key") {
                        let phrase = RecoveryCode().shown
                        made = phrase
                        passphrase = phrase
                        again = phrase
                        madeResult = nil
                    }
                }
                Button(working ? "Sealing the copy" : "Make an encrypted copy") { make() }
                    .disabled(working || passphrase.isEmpty || again.isEmpty)
                    // On the button, not the form: two file sheets on one view and only the last works.
                    .fileExporter(isPresented: $saving, document: document, contentType: .data,
                                  defaultFilename: "Inglenook copy") { result in
                        document = nil
                        switch result {
                        case .success:
                            model.encryptedCopySaved()
                            madeResult = "Saved. Keep the passphrase somewhere safe: without it the copy can't be opened by anyone, you included."
                            madeWorked = true
                        case .failure(let error):
                            madeResult = "The copy wasn't saved. \(error.localizedDescription)"
                            madeWorked = false
                        }
                    }
                if model.moneyIsLocked {
                    NoticeRow("Money is locked, so what your bills cost won't be in this copy. To include it, unlock money in Settings, Money lock first.", kind: .warning)
                }
                if let madeResult { NoticeRow(madeResult, kind: madeWorked ? .done : .problem) }
                HowThisWorksLink("What the copy holds", paragraphs: [
                    "The copy holds what Inglenook has stored: your settings, people and profiles, skills, check-ins and their history, and what Inglenook knows.",
                    "It leaves out your brain keys, the Sent log and the list of changes made without asking.",
                    "With the money lock on, what your bills cost goes in only while money is unlocked. In the copy, the passphrase guards it, not the lock.",
                    "It is sealed with your passphrase and saved where you choose.",
                    "Inglenook keeps no copy of the file or the passphrase, and sends it nowhere."
                ])
            } header: {
                SectionHeader("Make a copy")
            } footer: {
                FooterText("Sealed with your passphrase and saved where you choose. Inglenook keeps no copy of the file or the passphrase, and sends it nowhere.")
            }
            .lookRows()

            Section {
                Button(chosen == nil ? "Choose a copy" : "Choose a different copy") { choosing = true }
                    .fileImporter(isPresented: $choosing, allowedContentTypes: [.data]) { result in
                        read(result)
                    }
                if chosen != nil {
                    SecureField("The copy's passphrase", text: $restorePassphrase)
                        .plainInput()
                    Button(working ? "Opening the copy" : "Restore from this copy") { confirmRestore = true }
                        .disabled(working || restorePassphrase.isEmpty)
                }
                if let restoreResult { NoticeRow(restoreResult, kind: restoreWorked ? .done : .problem) }
            } header: {
                SectionHeader("Restore from a copy")
            } footer: {
                FooterText("Restoring replaces what Inglenook has stored on this device with what the copy holds. This device's brain keys and logs stay as they are. iOS asks again for calendars, reminders and photos, because its permissions don't travel.")
            }
            .lookRows()
        }
        .pushedTitle("Encrypted copy")
        .confirmationDialog("Replace what Inglenook has stored on this device?", isPresented: $confirmRestore, titleVisibility: .visible) {
            Button("Restore", role: .destructive) { restore() }
        } message: {
            Text("Settings, people, skills, check-ins and what Inglenook knows are replaced by the copy's. Your calendars, reminders and photos are not touched.")
        }
        .lookPage()
    }

    private func make() {
        if let problem = VaultBackup.passphraseProblem(passphrase, again: again) {
            madeResult = problem
            madeWorked = false
            return
        }
        working = true
        madeResult = nil
        let phrase = passphrase
        Task {
            do {
                document = EncryptedCopyDocument(data: try await model.makeEncryptedCopy(passphrase: phrase))
                passphrase = ""
                again = ""
                made = nil
                saving = true
            } catch {
                madeResult = "The copy couldn't be made. \(error.localizedDescription)"
                madeWorked = false
            }
            working = false
        }
    }

    /// Reads the chosen file into memory. It is still sealed; nothing is opened until Restore.
    private func read(_ result: Result<URL, Error>) {
        restoreResult = nil
        restoreWorked = false
        switch result {
        case .success(let url):
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                chosen = try Data(contentsOf: url)
            } catch {
                chosen = nil
                restoreResult = "That file couldn't be read. \(error.localizedDescription)"
            }
        case .failure(let error):
            restoreResult = "No file was chosen. \(error.localizedDescription)"
        }
    }

    private func restore() {
        guard let file = chosen else { return }
        working = true
        restoreResult = nil
        let phrase = restorePassphrase
        Task {
            var result = await model.restoreEncryptedCopy(file, passphrase: phrase)
            // One Inglenook made, typed by hand without its dashes or in small letters.
            if !result.restored, let code = RecoveryCode(typed: phrase), code.shown != phrase {
                result = await model.restoreEncryptedCopy(file, passphrase: code.shown)
            }
            restoreResult = result.message
            restoreWorked = result.restored
            if result.restored {
                chosen = nil
                restorePassphrase = ""
            }
            working = false
        }
    }
}
