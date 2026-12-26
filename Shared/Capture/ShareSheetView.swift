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
    /// Some lines looked like a one-time code or a sign-in message and were left out. Nothing is
    /// sealed until Done (the rest) or Read it anyway (all of it). Says why (`SecurityCodes.why`).
    case leftOut(String)
}

struct ShareSheetView: View {
    let outcome: ShareOutcome
    /// Closes the sheet. While reading, it cancels and nothing is kept.
    let done: () -> Void
    /// Keeps every line after all, when some were left out. Nil where there is nothing to read again.
    var readAnyway: (() -> Void)? = nil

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
                        Text("Waiting for Inglenook")
                            .font(.headline)
                            .fixedSize(horizontal: false, vertical: true)
                        Text("Open Inglenook within a day.")
                            .fixedSize(horizontal: false, vertical: true)
                    case .refused(let message):
                        Text(message)
                            .fixedSize(horizontal: false, vertical: true)
                    case .leftOut(let why):
                        Text(why)
                            .fixedSize(horizontal: false, vertical: true)
                        if let readAnyway {
                            // `SecurityCodes.readAnyway`: this file is built without InglenookCore.
                            Button("Read it anyway", action: readAnyway)
                        }
                    }
                } footer: {
                    if outcome == .kept {
                        Text("Only Inglenook can open it, once you unlock it. Then it proposes events and reminders for you to add. Anything not read within 24 hours is deleted unread. A picture isn't kept, only its text, and links are never opened.")
                            // Color.primary, as `FooterText` uses in the app: the footer grey fails contrast.
                            .foregroundStyle(Color.primary)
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
