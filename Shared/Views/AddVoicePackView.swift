import InglenookCore
import SwiftUI

/// What is in a voice pack, before it is added (Michael, 26 Dec 2026): hear it, read what it may say, and
/// confirm whose voice it is.
struct AddVoicePackView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let voice: MadeVoice
    @State private var agreed = false
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ValueRow("Name", value: voice.name)
                    ValueRow("Accent", value: voice.accent.label)
                    Button("Hear it") {
                        AnswerSpeaker.shared.hear(VoiceSettingsSection.sample, by: voice, fallback: model.vault.voice.identifier)
                    }
                } footer: {
                    FooterText("Spoken on this device from the numbers in the file. There is no recording in it, and nothing leaves the device.")
                }
                .lookRows()

                if let phrases = voice.pack?.phrases {
                    Section {
                        ForEach(phrases.openers, id: \.self) { ValueRow("Before an answer", value: $0) }
                        ForEach(phrases.closers, id: \.self) { ValueRow("After an answer", value: $0) }
                    } header: {
                        SectionHeader("What it may say")
                    } footer: {
                        FooterText("With some answers, and never with health, bad news or a change waiting for you. The answer itself is always said word for word.")
                    }
                    .lookRows()
                }

                Section {
                    Toggle(isOn: $agreed) { Text(VoicePack.statement).fixedSize(horizontal: false, vertical: true) }
                    if let problem { NoticeRow(problem, kind: .problem) }
                } header: {
                    SectionHeader("Whose voice it is")
                } footer: {
                    FooterText("Kept in the vault with the date you agreed. Delete the voice in Look and voice, under your face on Home, to take it back.")
                }
                .lookRows()
            }
            .navigationTitle("Add a voice pack")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Add", action: add).disabled(!agreed) }
            }
            .lookPage()
        }
        .onDisappear { AnswerSpeaker.shared.stop() }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 400)
        #endif
    }

    /// Adding it doesn't change the voice that reads: that is a tap on its row.
    private func add() {
        var settings = model.vault.voice
        do {
            try settings.add(voice, agreed: agreed, at: Date())
            model.update { $0.voice = settings }
            dismiss()
        } catch {
            problem = error.localizedDescription
        }
    }
}
