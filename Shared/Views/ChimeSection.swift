import AVFoundation
import InglenookCore
import SwiftUI

extension CheckInChime {
    /// Where the sound is in the app, or nil in a build without it, when the phone's own plays instead.
    var url: URL? { Bundle.main.url(forResource: rawValue, withExtension: "caf") }
}

/// On a check-in's form: what an ask sounds like before it is said aloud, with a way to hear it.
struct ChimeSection: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Binding var chime: CheckInChime?
    @State private var player: AVAudioPlayer?

    var body: some View {
        Section {
            // A picker's value is cut short at the largest text, so there each choice is a row.
            if typeSize.isAccessibilitySize {
                picker.pickerStyle(.inline).labelsHidden()
            } else {
                picker
            }
            if let chime {
                Button("Hear it", systemImage: "speaker.wave.2") { play(chime) }
                    .accessibilityHint("Plays \(chime.label)")
            }
        } header: {
            if typeSize.isAccessibilitySize { SectionHeader("Sound") }
        } footer: {
            FooterText("Silent mode and a Focus keep it quiet, as they do any notification.")
        }
        .lookRows()
        .onDisappear { player?.stop() }
    }

    private var picker: some View {
        Picker("Sound", selection: $chime) {
            Text("The usual sound").tag(CheckInChime?.none)
            ForEach(CheckInChime.allCases) { Text($0.label).tag(CheckInChime?.some($0)) }
        }
    }

    private func play(_ chime: CheckInChime) {
        guard let url = chime.url, let sound = try? AVAudioPlayer(contentsOf: url) else { return }
        // Held, or it stops as it starts.
        player = sound
        sound.play()
    }
}
