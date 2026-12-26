import InglenookCore
import SwiftUI

/// Settings, Voice: the voices made here, which one speaks, and Make a voice. Each made voice is kept
/// in the vault and listed here, to change or delete (rule 6).
struct MadeVoicesSection: View {
    @Environment(AppModel.self) private var model

    private var speaksWith: Binding<MadeVoice.ID?> {
        Binding(
            get: { model.vault.voice.madeVoice?.id },
            set: { id in model.update { $0.voice.speaksWith = id } })
    }

    var body: some View {
        Section {
            if !model.vault.voice.made.isEmpty {
                Picker("Speaks with", selection: speaksWith) {
                    Text("A voice on this device").tag(MadeVoice.ID?.none)
                    ForEach(model.vault.voice.made) { voice in
                        Text(voice.name).tag(MadeVoice.ID?.some(voice.id))
                    }
                }
            }
            ForEach(model.vault.voice.made) { voice in
                NavigationLink {
                    MakeVoiceView(editing: voice)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(voice.name)
                        Text(MakeVoiceView.summary(of: voice))
                            .foregroundStyle(Brand.inkMuted)
                    }
                }
            }
            .onDelete { offsets in
                let ids = offsets.map { model.vault.voice.made[$0].id }
                model.update { vault in ids.forEach { vault.voice.deleteMade($0) } }
            }
            if model.vault.voice.made.count < VoiceSettings.mostMade {
                NavigationLink("Make a voice") { MakeVoiceView(editing: nil) }
            }
        } header: {
            SectionHeader("Made voices")
        } footer: {
            FooterText(footer)
        }
        // Loads the voice model in the background, so Hear it and the next answer start quickly.
        .task { AnswerSpeaker.shared.prepare() }
    }

    private var footer: String {
        var kept = "A made voice is a mix of the voices that come with Inglenook, made and spoken on this device. Nothing is recorded, and nothing it says leaves the device. Made voices are kept in the vault; swipe one to delete it."
        if KokoroSpeechEngine.hasFamilyVoice {
            kept += " Family voice was made outside Inglenook, with the agreement of the person it came from, and is only in this copy."
        }
        guard KokoroSpeechEngine.isInApp else {
            return kept + " This copy of Inglenook was built without the voice model, so a voice on this device reads instead."
        }
        return kept + " On a device too slow for the voice model, a voice on this device reads instead."
    }
}

/// Make a voice: start from one of the starters, mix up to three voices, choose the accent, pace and
/// pitch, hear it and name it. Never named after a real person or a character.
struct MakeVoiceView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    private let editing: MadeVoice?

    @State private var id: UUID
    @State private var name: String
    @State private var parts: [MadeVoice.Part]
    @State private var accent: VoiceAccent
    @State private var pace: Double
    @State private var pitch: Double
    @State private var kind: MadeVoice.Kind
    @State private var starter: String
    @State private var confirmDelete = false

    static let sample = "Good morning! Now then, swimming is at half past five on Tuesday, and Ella's party is on Saturday afternoon."

    /// The starters, and the family voice when its file is in this build (a debug build only).
    static let starters = MadeVoice.starters + (KokoroSpeechEngine.hasFamilyVoice ? [MadeVoice.family] : [])

    init(editing voice: MadeVoice?) {
        editing = voice
        let start = voice ?? MadeVoice.starters[0]
        _id = State(initialValue: voice?.id ?? UUID())
        _name = State(initialValue: voice?.name ?? "")
        _parts = State(initialValue: start.parts)
        _accent = State(initialValue: start.accent)
        _pace = State(initialValue: start.pace)
        _pitch = State(initialValue: start.pitch)
        _kind = State(initialValue: start.kind)
        _starter = State(initialValue: voice == nil ? start.name : "")
    }

    /// The voice as it stands, with a placeholder name until one is typed.
    private var draft: MadeVoice? {
        MadeVoice(id: id, name: name.isEmpty ? (starter.isEmpty ? "My voice" : starter) : name, parts: parts,
                  accent: accent, pace: pace, pitch: pitch, kind: kind)
    }

    var body: some View {
        Form {
            if editing == nil {
                Section {
                    Picker("Start from", selection: $starter) {
                        ForEach(Self.starters) { Text($0.name).tag($0.name) }
                    }
                    .onChange(of: starter) { _, chosen in start(from: chosen) }
                } footer: {
                    FooterText("Each starter is somewhere to begin. Change anything below.")
                }
            }

            if kind == .family {
                Section {
                    Text("Family voice is its own voice, not a mix. It is in this copy of Inglenook only, and if it is taken out, Crisp and cheerful speaks instead.")
                } header: {
                    SectionHeader("Voice")
                }
            } else {
                mixSection
            }

            Section {
                Picker("Accent", selection: $accent) {
                    ForEach(VoiceAccent.allCases) { Text($0.label).tag($0) }
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Pace: \(pace.formatted(.number.precision(.fractionLength(2))))")
                    Slider(value: $pace, in: MadeVoice.paces, step: 0.01) {
                        Text("Pace")
                    } minimumValueLabel: {
                        Text("Slower")
                    } maximumValueLabel: {
                        Text("Quicker")
                    }
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Pitch: \(pitch.formatted(.number.precision(.fractionLength(2))))")
                    Slider(value: $pitch, in: MadeVoice.pitches, step: 0.01) {
                        Text("Pitch")
                    } minimumValueLabel: {
                        Text("Lower")
                    } maximumValueLabel: {
                        Text("Higher")
                    }
                }
            } header: {
                SectionHeader("How it speaks")
            } footer: {
                FooterText("The accent decides how words are said, whatever voices are in the mix.")
            }

            Section {
                TextField("Name", text: $name)
                    #if os(iOS)
                    .textInputAutocapitalization(.sentences)
                    #endif
            } header: {
                SectionHeader("Name")
            } footer: {
                FooterText("Name it for how it sounds, such as Bright and brisk. Not after a real person or a character.")
            }

            Section {
                Button("Hear it") {
                    guard let draft else { return }
                    AnswerSpeaker.shared.speak(Self.sample, voice: .made(draft, fallback: model.vault.voice.identifier))
                }
                Button(editing == nil ? "Save" : "Save changes") { save() }
                    .disabled(draft == nil)
                if editing != nil {
                    Button("Delete voice", role: .destructive) { confirmDelete = true }
                }
            }
        }
        .navigationTitle(editing == nil ? "Make a voice" : (editing?.name ?? "Voice"))
        .lookPage()
        .onDisappear { AnswerSpeaker.shared.stop() }
        .confirmationDialog("Delete this voice?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                model.update { $0.voice.deleteMade(id) }
                dismiss()
            }
        } message: {
            Text("If it was the voice that speaks, the voice chosen before it speaks again.")
        }
    }

    private var mixSection: some View {
        Section {
            ForEach($parts) { $part in
                VStack(alignment: .leading, spacing: 8) {
                    Picker("Voice", selection: $part.voice) {
                        ForEach(choices(for: part)) { voice in
                            Text("\(voice.name), \(voice.accent.label)").tag(voice)
                        }
                    }
                    Stepper(value: $part.amount, in: 1...10) {
                        Text("How much: \(part.amount) of 10, \(share(of: part)) of the mix")
                    }
                }
            }
            .onDelete { offsets in
                guard parts.count - offsets.count >= 1 else { return }
                parts.remove(atOffsets: offsets)
            }
            if parts.count < MadeVoice.mostParts, let next = BuiltInVoice.allCases.first(where: { voice in !parts.contains { $0.voice == voice } }) {
                Button("Add a voice") { parts.append(MadeVoice.Part(next, 5)) }
            }
        } header: {
            SectionHeader("Voices in the mix")
        } footer: {
            FooterText(mixFooter)
        }
    }

    private var mixFooter: String {
        let limit = "Up to \(MadeVoice.mostParts) voices. Swipe one to take it out of the mix."
        guard kind == .robot else { return limit }
        return limit + " A robot keeps the tone of its mix, speaks it flatly, and is made to sound like a machine on this device."
    }

    /// The built-in voices this row may be: its own, and any not already in the mix.
    private func choices(for part: MadeVoice.Part) -> [BuiltInVoice] {
        BuiltInVoice.allCases.filter { voice in voice == part.voice || !parts.contains { $0.voice == voice } }
    }

    private func share(of part: MadeVoice.Part) -> String {
        let total = parts.map(\.amount).reduce(0, +)
        return (Double(part.amount) / Double(max(1, total))).formatted(.percent.precision(.fractionLength(0)))
    }

    private func start(from starterName: String) {
        guard let starter = Self.starters.first(where: { $0.name == starterName }) else { return }
        kind = starter.kind
        parts = starter.parts
        accent = starter.accent
        pace = starter.pace
        pitch = starter.pitch
    }

    private func save() {
        guard let draft else { return }
        let isNew = editing == nil
        model.update { vault in
            guard vault.voice.save(draft) else { return }
            // The first voice made starts speaking; after that the choice stays where it is.
            if isNew, vault.voice.made.count == 1 { vault.voice.speaksWith = draft.id }
        }
        dismiss()
    }

    /// "Isabella 55%, Emma 45%. British, pace 1.10."
    static func summary(of voice: MadeVoice) -> String {
        let mix = voice.shares.map { "\($0.voice.name) \($0.share.formatted(.percent.precision(.fractionLength(0))))" }
            .joined(separator: ", ")
        var line = switch voice.kind {
        case .mix: "\(mix). \(voice.accent.label)"
        case .robot: "A robot from \(mix). \(voice.accent.label)"
        case .family: KokoroSpeechEngine.hasFamilyVoice
            ? "Its own voice, in this copy only. \(voice.accent.label)"
            : "Not in this copy: Crisp and cheerful speaks instead"
        }
        if voice.pace != 1 { line += ", pace \(voice.pace.formatted(.number.precision(.fractionLength(2))))" }
        if voice.pitch != 1 { line += ", pitch \(voice.pitch.formatted(.number.precision(.fractionLength(2))))" }
        return line + "."
    }
}
