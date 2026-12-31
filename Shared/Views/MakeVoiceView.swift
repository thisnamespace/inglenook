import InglenookCore
import SwiftUI
import UniformTypeIdentifiers

/// Look and voice, Reading voice, first (design pass, round 2, item 2): the voices as a list, each with Hear it where it can be heard, then
/// Make a voice. The voices made here come first, then the starters and any private voice in this build
/// not made yet. Tapping one makes it the voice that reads; a starter is saved as a made voice to do so.
/// Each made voice is kept in the vault and listed here, to change or delete (rule 6).
struct MadeVoicesSection: View {
    @Environment(AppModel.self) private var model
    /// False where the speech model can't run, so Apple's voice reads whatever is chosen here.
    let modelRuns: Bool
    /// The made voice to open in Make a voice. The screen's Form opens it, outside the list.
    @Binding var changing: MadeVoice?
    @State private var deleting: MadeVoice?
    @State private var picking = false
    @State private var found: MadeVoice?
    @State private var problem: String?

    /// The made voices, then the voices that come with Inglenook that aren't made yet.
    private var listed: [MadeVoice] {
        let made = model.vault.voice.made
        guard KokoroSpeechEngine.isInApp else { return made }
        let names = Set(made.map(\.name))
        return made + KokoroSpeechEngine.offeredVoices.filter { !names.contains($0.name) }
    }

    private var reading: MadeVoice? { model.vault.voice.readingVoice(language: VoiceLibrary.language) }

    var body: some View {
        Section {
            ForEach(listed) { voice in
                // Where the model can't run, Apple's voice reads whatever is chosen, so no row is
                // ticked: the tick would disagree with the Voice picker below.
                VoiceRow(voice: voice, made: isMade(voice), reads: modelRuns && reading?.id == voice.id,
                         choose: { choose(voice) }, hear: modelRuns ? { hear(voice) } : nil,
                         change: { changing = voice }, delete: { deleting = voice })
            }
            if KokoroSpeechEngine.isInApp, model.vault.voice.made.count < VoiceSettings.mostMade {
                NavigationLink("Make a voice") { MakeVoiceView(editing: nil) }
                Button("Add a voice pack") { picking = true }
                    .accessibilityHint("Opens a file with a voice made outside Inglenook.")
                    .fileImporter(isPresented: $picking, allowedContentTypes: [.json], onCompletion: read)
                    .sheet(item: $found) { AddVoicePackView(voice: $0).talksInFront() }
            }
            if let problem { NoticeRow(problem, kind: .problem) }
        } header: {
            SectionHeader("Voices")
        } footer: {
            FooterText(footer)
        }
        .lookRows()
        .confirmationDialog("Delete this voice?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible, presenting: deleting) { voice in
            Button("Delete", role: .destructive) { model.update { $0.voice.deleteMade(voice.id) } }
        } message: { _ in
            Text("If it was the voice that reads, the voice Inglenook starts with reads again.")
        }
        // Loads the voice model in the background, so Hear it and the next answer start quickly.
        .task { AnswerSpeaker.shared.prepare() }
    }

    /// Reads the file on this device and shows what is in it. Nothing is kept until Add.
    private func read(_ result: Result<URL, Error>) {
        problem = nil
        do {
            let url = try result.get()
            let opened = url.startAccessingSecurityScopedResource()
            defer { if opened { url.stopAccessingSecurityScopedResource() } }
            // The size first, so a recording picked by mistake is never read into memory.
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size <= VoicePack.maxFileBytes else { throw VoicePackProblem.tooBig }
            found = try VoicePack.read(Data(contentsOf: url), family: model.vault.people + model.vault.profiles.people.map(\.name))
        } catch {
            problem = error.localizedDescription
        }
    }

    private func isMade(_ voice: MadeVoice) -> Bool {
        model.vault.voice.made.contains { $0.id == voice.id }
    }

    /// Makes it the voice that reads: a made one by its id, a starter by saving a copy first.
    private func choose(_ voice: MadeVoice) {
        model.update { vault in
            if vault.voice.made.contains(where: { $0.id == voice.id }) || vault.voice.save(voice) {
                vault.voice.speaksWith = voice.id
            }
        }
    }

    private func hear(_ voice: MadeVoice) {
        AnswerSpeaker.shared.hear(VoiceSettingsSection.sample, by: voice, fallback: model.vault.voice.identifier)
    }

    private var footer: String {
        var kept = "Spoken on this device. Nothing is recorded, and nothing it says leaves the device."
        if !KokoroSpeechEngine.privateVoicesFound.isEmpty {
            kept += " The family voices were made outside Inglenook, with the agreement of the people they came from, and are only in this copy."
        }
        guard modelRuns else {
            return kept + (KokoroSpeechEngine.isInApp
                ? " This device is too slow for these voices, so Apple's voice below reads instead."
                : " This copy of Inglenook was built without these voices, so Apple's voice below reads instead.")
        }
        return kept
    }
}

/// One voice in Look and voice, Reading voice: its name and mix, a tick when it reads, and Hear it.
private struct VoiceRow: View {
    let voice: MadeVoice
    let made: Bool
    let reads: Bool
    let choose: () -> Void
    /// Nil where this voice can't be heard here.
    let hear: (() -> Void)?
    let change: () -> Void
    let delete: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Button(action: choose) {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(voice.name)
                            .foregroundStyle(Color.primary)
                        Text(MakeVoiceView.summary(of: voice))
                            .font(.footnote)
                            .foregroundStyle(Brand.inkMuted)
                    }
                    // A button's words are in the middle otherwise, once they take two lines.
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Image(systemName: "checkmark")
                        .foregroundStyle(Color.accentColor)
                        .opacity(reads ? 1 : 0)
                        .accessibilityHidden(true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(voice.name)
            .accessibilityValue(reads ? "Reads answers" : "")
            .accessibilityAddTraits(reads ? .isSelected : [])
            .accessibilityHint("Makes this the voice that reads answers.")

            if let hear {
                Button("Hear it", action: hear)
                    .buttonStyle(.borderless)
                    .fixedSize()
                    .accessibilityLabel("Hear \(voice.name)")
            }
        }
        .swipeActions(edge: .trailing) {
            if made {
                Button("Delete", role: .destructive, action: delete)
                Button("Change", action: change)
            }
        }
        .contextMenu {
            if made {
                Button("Change", action: change)
                Button("Delete", role: .destructive, action: delete)
            }
        }
        .accessibilityActions {
            if made {
                Button("Change", action: change)
                Button("Delete", action: delete)
            }
        }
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
    @State private var manner: VoiceManner
    @State private var starter: String
    @State private var confirmDelete = false

    /// The starters, and each private voice whose file is in this build (a debug build only).
    static let starters = KokoroSpeechEngine.offeredVoices

    init(editing voice: MadeVoice?) {
        editing = voice
        let start = voice ?? MadeVoice.starters[0]
        _id = State(initialValue: voice?.id ?? UUID())
        _name = State(initialValue: voice?.name ?? "")
        _parts = State(initialValue: start.parts)
        _accent = State(initialValue: start.accent)
        _pace = State(initialValue: start.pace)
        _pitch = State(initialValue: start.pitch)
        // A Robot saved before it was taken out is edited, and saved, as its plain mix.
        _kind = State(initialValue: start.kind == .robot ? .mix : start.kind)
        _manner = State(initialValue: start.speakingManner)
        _starter = State(initialValue: voice == nil ? start.name : "")
    }

    /// The voice as it stands, with a placeholder name until one is typed.
    private var draft: MadeVoice? {
        MadeVoice(id: id, name: name.isEmpty ? (starter.isEmpty ? "My voice" : starter) : name, parts: parts,
                  accent: accent, pace: pace, pitch: pitch, kind: kind, manner: manner, pack: editing?.pack)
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
                    FooterText("Change anything below.")
                }
                .lookRows()
            }

            if kind == .pack {
                Section {
                    Text("This voice came from a file you added, so it isn't a mix. Its numbers and phrases stay as they were.")
                } header: {
                    SectionHeader("Voice")
                }
                .lookRows()
            } else if kind.isPrivate {
                Section {
                    Text("This family voice is its own voice, not a mix. It is in this copy of Inglenook only, and if it is taken out, Crisp and cheerful speaks instead.")
                } header: {
                    SectionHeader("Voice")
                }
                .lookRows()
            } else {
                mixSection
            }

            Section {
                Picker("Accent", selection: $accent) {
                    ForEach(VoiceAccent.allCases) { Text($0.label).tag($0) }
                }
                Picker("Way of speaking", selection: $manner) {
                    ForEach(VoiceManner.allCases) { Text($0.label).tag($0) }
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
                FooterText("The accent decides how words are said. The way of speaking adds a short phrase to some answers, such as Now then.")
            }
            .lookRows()

            Section {
                TextField("Name", text: $name)
                    #if os(iOS)
                    .textInputAutocapitalization(.sentences)
                    #endif
            } header: {
                SectionHeader("Name")
            } footer: {
                FooterText("Such as Bright and brisk. Not after a real person or a character.")
            }
            .lookRows()

            Section {
                Button("Hear it") {
                    guard let draft else { return }
                    AnswerSpeaker.shared.hear(VoiceSettingsSection.sample, by: draft, fallback: model.vault.voice.identifier)
                }
                Button(editing == nil ? "Save" : "Save changes") { save() }
                    .disabled(draft == nil)
                if editing != nil {
                    DangerButton("Delete voice") { confirmDelete = true }
                }
            }
            .lookRows()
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
        .lookRows()
    }

    private var mixFooter: String {
        let limit = "Up to \(MadeVoice.mostParts) voices. Swipe one to take it out of the mix."
        guard editing?.kind == .robot else { return limit }
        return limit + " Robot voices are out for now, so this one speaks as Crisp and cheerful until it is saved again as a plain mix."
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
        manner = starter.speakingManner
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
        case .pack: "Added from a file. \(voice.accent.label)"
        case .robot: "Robot voices are out for now: Crisp and cheerful speaks instead"
        case .family, .familyMale: KokoroSpeechEngine.privateVoicesFound.contains(voice.kind)
            ? "Its own voice, in this copy only. \(voice.accent.label)"
            : "Not in this copy: Crisp and cheerful speaks instead"
        }
        if voice.pace != 1 { line += ", pace \(voice.pace.formatted(.number.precision(.fractionLength(2))))" }
        if voice.pitch != 1 { line += ", pitch \(voice.pitch.formatted(.number.precision(.fractionLength(2))))" }
        return line + "."
    }
}
