import InglenookCore
import SwiftUI

// Comparing the safety code when a device joins, for your own devices and for a family. The new
// device shows the whole code. The one that approves it shows six groups and takes the last two
// typed, so it never shows what it asks for (`TypedCode`).

/// A safety code or part of one, in groups of five, read out a digit at a time.
struct SafetyCodeText: View {
    let code: String
    var label = "Safety code"

    var body: some View {
        Text(code)
            .font(.title3.monospacedDigit())
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityLabel("\(label): \(TypedCode.spoken(code))")
    }
}

/// On the approving device: the first six groups to compare, then a field for the last two.
struct SafetyCodeEntry: View {
    /// The first six groups (`codeToCompare`).
    let shown: String
    /// The device asking, such as "Sam's iPad".
    let deviceName: String
    @Binding var typed: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Check these six groups are the same on \(deviceName).")
                .fixedSize(horizontal: false, vertical: true)
            SafetyCodeText(code: shown, label: "First six groups of the safety code")
            Text("Then type the last two groups from its screen.")
                .fixedSize(horizontal: false, vertical: true)
            // Grows downwards, so the digits wrap at the largest text sizes.
            TextField("10 digits", text: $typed, axis: .vertical)
                .font(.title3.monospacedDigit())
                .plainInput()
                #if os(iOS)
                .keyboardType(.numberPad)
                .numberPadDone()
                // Read from the other screen, so iOS isn't told it is a code it could fill in.
                .textContentType(nil)
                #endif
                .accessibilityLabel("Last ten digits of the code on \(deviceName)")
        }
    }
}
