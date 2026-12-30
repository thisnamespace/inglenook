import InglenookCore
import SwiftUI

/// What a cloud brain gets for one capture, shown in full before anything goes. Nothing is sent
/// until you tap Send, and the send is listed in Settings, Sent log, without the text.
/// What comes back is a list of drafts on the Capture sheet, each waiting for your Add (rule 4).
struct CaptureAskSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    let text: String
    /// Capture's brain, or another the user tapped after it couldn't answer. Changing it shows
    /// what that brain would get before anything goes.
    @State var brain: BrainSettings
    let onFound: ([CaptureDraft]) -> Void

    @State private var sending = false
    @State private var error: String?
    /// After an error, the other brains set up that could answer, offered one tap each.
    @State private var alternatives: [BrainSettings] = []
    /// True when the note says the brain found nothing, which is not a failure.
    @State private var nothingFound = false
    @State private var watch = AwayWatch()

    init(text: String, brain: BrainSettings, onFound: @escaping ([CaptureDraft]) -> Void) {
        self.text = text
        _brain = State(initialValue: brain)
        self.onFound = onFound
    }

    private var share: CaptureBrain.Share? { try? model.captureShare(for: text, brain: brain).get() }

    var body: some View {
        NavigationStack {
            List {
                if let share {
                    Section {
                        Text(share.text)
                            .font(.callout.monospaced())
                        TakenOutLine(details: share.removed)
                        // The host is a row: a footer may hyphenate it (Michael's answer 97, 27 Dec 2026).
                        if brain.kind != .privateCloud { AddressRow("Goes to", address: brain.hosts.first ?? brain.kind.name) }
                    } header: {
                        SectionHeader(share.visibility == .full ? "The text" : "Only the lines with a date")
                    } footer: {
                        FooterText(brain.kind == .privateCloud
                                   ? "Goes to Apple's Private Cloud Compute. Never the picture."
                                   : "Goes to the address above\(brain.kind.usesYourKey ? " with your key" : ""). Never the picture.")
                    }
                    .lookRows()
                    Section {
                        Text("Today's date and your time zone")
                        if !share.people.isEmpty {
                            Text("Family names: \(share.people.joined(separator: ", "))")
                        }
                        Text("Instructions to treat the text as data and find the dates in it. It is given no actions.")
                    } header: {
                        SectionHeader("Also sent")
                    } footer: {
                        FooterText("The send is listed in Settings, Sent log, without the text.")
                    }
                    .lookRows()
                } else if case .failure(let refusal) = model.captureShare(for: text, brain: brain) {
                    Section { NoticeRow(refusal.message, kind: .problem) }
                    .lookRows()
                }
                if let error {
                    Section {
                        NoticeRow(error, kind: nothingFound ? .warning : .problem)
                        // Never switched without asking: each other brain set up, one tap each.
                        // The sheet then shows what that brain would get, and Send sends it.
                        ForEach(alternatives, id: \.self) { other in
                            Button("Ask \(other.kind.noun) instead") {
                                brain = other
                                self.error = nil
                                nothingFound = false
                                alternatives = []
                            }
                        }
                    }
                    .lookRows()
                }
            }
            .lookPage()
            .navigationTitle("Ask \(brain.kind.noun)")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if sending {
                        ProgressView()
                    } else {
                        Button("Send") { Task { await send() } }
                            .disabled(share == nil)
                    }
                }
            }
        }
        .cloudConsentSheet(for: .capture, model: model)
        .waitsWith(watch)
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 400)
        #endif
    }

    private func send() async {
        guard let share else { return }
        sending = true
        defer { sending = false }
        do {
            guard let found = try await model.readLetterInCloud(text, shown: share, brain: brain, for: watch) else { return }
            onFound(found)
            nothingFound = found.isEmpty
            if found.isEmpty {
                error = "\(brain.kind.noun) found no dates in it."
            } else {
                dismiss()
            }
        } catch {
            nothingFound = false
            if let refusal = error as? CaptureBrain.Refusal {
                self.error = refusal.message
            } else if error is AppModel.ConsentError {
                self.error = error.localizedDescription
            } else {
                self.error = BrainRouting.reason(error, brain: brain)
                // Apple's model on this device reads captures on the Capture sheet itself, so only
                // brains off the device are offered here.
                alternatives = model.alternatives(after: error, tried: brain).filter(\.kind.leavesDevice)
            }
        }
    }
}
