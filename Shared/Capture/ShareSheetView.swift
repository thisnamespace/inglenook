import SwiftUI

/// What the share extension's sheet says. Compiled into the share extension and into the app,
/// where UI tests show it for the accessibility audit. SwiftUI only: no vault, no keys, no network.
enum ShareOutcome: Equatable {
    /// Reading the text, on the device.
    case reading
    /// Sealed into the inbox for Inglenook to read once unlocked.
    case kept
    /// Nothing was kept, with why.
    case refused(String)
}

struct ShareSheetView: View {
    let outcome: ShareOutcome
    /// Closes the sheet. While reading, it cancels and nothing is kept.
    let done: () -> Void

    var body: some View {
        NavigationStack {
            List {
                Section {
                    switch outcome {
                    case .reading:
                        HStack(spacing: 12) {
                            ProgressView()
                            Text("Reading the text on this device")
                        }
                    case .kept:
                        Label {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Waiting for Inglenook").font(.headline)
                                Text("Open Inglenook within a day.")
                            }
                        } icon: {
                            Image(systemName: "tray.and.arrow.down")
                        }
                    case .refused(let message):
                        Label(message, systemImage: "exclamationmark.circle")
                    }
                } footer: {
                    if outcome == .kept {
                        Text("Only Inglenook can open it, once you unlock it. Then it proposes events and reminders for you to add. Anything not read within 24 hours is deleted unread. A picture isn't kept, only its text, and links are never opened.")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Inglenook")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: outcome == .reading ? .cancellationAction : .confirmationAction) {
                    Button(outcome == .reading ? "Cancel" : "Done", action: done)
                }
            }
        }
    }
}
