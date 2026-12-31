import AVFoundation
import InglenookCore
import SwiftUI

/// Look and voice, Reading voice: its own screen, under This device, since the voices are the device's own.
struct VoiceSettingsView: View {
    @Environment(AppModel.self) private var model
    /// Where the speech model can't run, Apple's voices are the only ones that read.
    @State private var modelRuns = KokoroSpeechEngine.shared.mightRun
    @State private var changing: MadeVoice?

    var body: some View {
        Form {
            AssistantNameSection()
            FamilyVoiceSection()
            // One order, whether or not the model runs: the answer comes a moment after the screen
            // opens, and swapping the sections then moved the rows under the user's finger.
            // A copy built without the voices lists none it can't speak with, but for any made here, to change or delete.
            if KokoroSpeechEngine.isInApp || !model.vault.voice.made.isEmpty {
                MadeVoicesSection(modelRuns: modelRuns, changing: $changing)
            }
            VoiceSettingsSection(modelRuns: modelRuns)
        }
        .pushedTitle(SettingsPlace.voice.title)
        .navigationDestination(item: $changing) { MakeVoiceView(editing: $0) }
        .lookPage()
        .task { modelRuns = await KokoroSpeechEngine.shared.runs() }
        .onDisappear { AnswerSpeaker.shared.stopSample() }
    }
}

/// Look and voice, Reading voice: the family's voice (stage 3, switched off in this build). On the organiser's phone,
/// sharing the voice that reads; on another adult's, the organiser's voice offered, used only on a tap
/// (rule 4). Nothing shows outside a family.
private struct FamilyVoiceSection: View {
    @Environment(AppModel.self) private var model
    @State private var problem: String?
    @State private var working = false

    var body: some View {
        if let offer = model.familyVoiceOffer {
            Section {
                Text(offer.title)
                Text(offer.detail)
                    .font(.footnote)
                    .foregroundStyle(Brand.inkMuted)
                Button("Use this voice") { problem = model.useFamilyVoice(offer) }
                Button("Not now") {
                    problem = nil
                    model.declineFamilyVoice(offer)
                }
                if let problem { NoticeRow(problem, kind: .warning) }
            } header: {
                SectionHeader("From your family")
            }
            .lookRows()
        } else if let voice = model.familyVoiceToShare {
            Section {
                if let shared = model.familyVoiceShared {
                    ValueRow("Shared", value: shared.name)
                }
                if model.familyVoiceShared.map({ !$0.isSame(as: voice) }) ?? true {
                    Button("Share \(voice.name) with the family") { run { await model.shareFamilyVoice() } }
                        .disabled(working)
                }
                if model.familyVoiceShared != nil {
                    Button("Stop sharing") { run { await model.stopSharingFamilyVoice() } }
                        .disabled(working)
                }
                if let problem { NoticeRow(problem, kind: .problem) }
            } header: {
                SectionHeader("Your family")
            } footer: {
                FooterText(FamilyVoiceWords.shareFooter)
            }
            .lookRows()
        }
    }

    private func run(_ change: @escaping () async -> String?) {
        working = true
        Task {
            problem = await change()
            working = false
        }
    }
}

/// Look and voice, Reading voice: what the assistant is called. Checked as it is entered, and saved only if it passes.
private struct AssistantNameSection: View {
    @Environment(AppModel.self) private var model
    @State private var typed = ""
    @State private var problem: String?

    var body: some View {
        Section {
            AddRow(AssistantName.standard, text: $typed, addLabel: "Save the name", fieldLabel: "The assistant's name", add: save)
            if let problem { NoticeRow(problem, kind: .warning) }
            if model.vault.app.assistantName != nil {
                Button("Go back to Inglenook") {
                    model.update { $0.app.assistantName = nil }
                    typed = ""
                    problem = nil
                }
            }
        } header: {
            SectionHeader("Name")
        } footer: {
            FooterText("Siri still needs \u{201C}Inglenook\u{201D}, and every answer still says which AI gave it. A cloud AI is told the name.")
        }
        .lookRows()
        .onAppear { typed = model.vault.app.assistantName ?? "" }
    }

    private func save() {
        do {
            let name = try AssistantName.checked(typed, family: model.vault.people + model.vault.profiles.people.map(\.name))
            model.update { $0.app.assistantName = name }
            typed = name ?? ""
            problem = nil
        } catch {
            problem = (error as? AssistantName.Problem)?.message
        }
    }
}

/// Look and voice, Reading voice: reading answers aloud, and Apple's voices on this device. Where the speech model
/// runs, one of these reads only if it is chosen here; where it can't, the best one reads.
struct VoiceSettingsSection: View {
    @Environment(AppModel.self) private var model
    let modelRuns: Bool
    @State private var voices: [VoiceOption] = []
    @State private var personalVoice = AVSpeechSynthesizer.PersonalVoiceAuthorizationStatus.notDetermined

    static let sample = "Swimming is at half past five on Tuesday. Ella's party is on Saturday afternoon."

    /// Choosing one of Apple's voices makes it the voice that reads, so no voice above does; None goes
    /// back to the voice Inglenook starts with.
    private var chosen: Binding<String> {
        Binding(
            get: {
                guard !modelRuns || model.vault.voice.madeVoice == nil else { return "" }
                return model.vault.voice.identifier ?? ""
            },
            set: { id in
                model.update { vault in
                    vault.voice.identifier = id.isEmpty ? nil : id
                    if modelRuns, !id.isEmpty { vault.voice.speaksWith = nil }
                }
            })
    }

    var body: some View {
        Section {
            Toggle("Read answers aloud", isOn: Binding(
                get: { model.vault.readAnswersAloud },
                set: { value in model.update { $0.readAnswersAloud = value } }))
            Toggle("Its own way of speaking", isOn: Binding(
                get: { model.vault.voice.ownManner },
                set: { value in model.update { $0.voice.ownManner = value } }))
            Picker("Voice", selection: chosen) {
                Text(automaticTitle).tag("")
                ForEach(voices) { voice in
                    Text(title(for: voice)).tag(voice.id)
                }
                // A saved voice that has since been deleted still has a row, so the picker has a match.
                if let saved = model.vault.voice.identifier, !voices.contains(where: { $0.id == saved }) {
                    Text("Not on this device").tag(saved)
                }
            }
            Button("Play sample") {
                // The voice that reads answers, whichever it is.
                AnswerSpeaker.shared.hearChosen(Self.sample, voice: model.vault.voice)
            }
            if personalVoice == .notDetermined {
                Button("Use my Personal Voice") {
                    Task {
                        personalVoice = await VoiceLibrary.requestPersonalVoice()
                        reload()
                    }
                }
            }
        } header: {
            SectionHeader(modelRuns ? "Reading aloud, and Apple's voices" : "Reading aloud")
        } footer: {
            FooterText(footer)
        }
        .lookRows()
        .task {
            reload()
            // A voice downloaded in the Settings app shows up here without leaving the screen.
            for await _ in NotificationCenter.default.notifications(named: AVSpeechSynthesizer.availableVoicesDidChangeNotification) {
                reload()
            }
        }
    }

    private func reload() {
        voices = VoiceLibrary.ranked()
        personalVoice = VoiceLibrary.personalVoiceStatus
    }

    private var automaticTitle: String {
        if modelRuns { return "None: a voice above reads" }
        guard let best = voices.first else { return "Best on this device" }
        return "Best on this device (\(best.name))"
    }

    private func title(for voice: VoiceOption) -> String {
        let kind = voice.isPersonal ? "Personal Voice" : voice.quality.name
        let ownRegion = voice.language.caseInsensitiveCompare(VoiceLibrary.language) == .orderedSame
        guard !ownRegion, let place = Locale.current.localizedString(forIdentifier: voice.language) else {
            return "\(voice.name), \(kind)"
        }
        return "\(voice.name), \(kind), \(place)"
    }

    private var footer: String {
        #if os(iOS)
        let download = " For a more natural voice, download an Enhanced or Premium one in the Settings app: Accessibility, Read & Speak, Voices."
        #else
        let download = " For a more natural voice, download an Enhanced or Premium one in System Settings: Accessibility, Read & Speak."
        #endif
        let personal = personalVoice == .denied
            ? " Personal Voice is off for Inglenook. Turn it on in the Settings app, under Accessibility, Personal Voice."
            : ""
        // Downloading one of Apple's voices helps only where the voices above can't run.
        let lead = modelRuns
            ? "Its own way of speaking lets a voice above add a short phrase to some answers, such as Now then. The answer is said word for word, and the screen stays plain. Choose one of Apple's voices here to read instead of the voices above."
            : "Spoken by a voice on this device."
        return "\(lead) What you say to Inglenook is turned into text on this device too: no audio leaves it.\(modelRuns ? "" : download)\(personal)"
    }
}
