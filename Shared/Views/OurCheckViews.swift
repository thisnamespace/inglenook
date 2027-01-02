import InglenookCore
import SwiftUI

/// Beside words Inglenook checked by itself, before they go (`ShieldStandIn`).
struct OurCheckNotice: View {
    var body: some View {
        NoticeRow(ShieldStandIn.why + " " + ShieldStandIn.misses, kind: .warning)
    }
}

/// Apple's on-device model couldn't finish its check, so Inglenook's own took its place. The person reads exactly what
/// would go, each time, and nothing goes until they tap Send (agreed 2 Jan 2027).
struct OurCheckSheet: View {
    @Environment(AppModel.self) private var model
    let request: AppModel.StandInRequest

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    OurCheckNotice()
                }
                .lookRows()
                Section {
                    Text(request.words)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                        .accessibilityIdentifier("our-check-words")
                } header: {
                    SectionHeader("What goes to \(request.recipient)")
                } footer: {
                    FooterText("Words in square brackets stand for details that stay on this device. They are put back in the answer here.")
                }
                .lookRows()
                Section {
                    Button("Send", systemImage: "paperplane") { model.answerStandIn(true) }
                        .accessibilityIdentifier("our-check-send")
                }
                .lookRows()
            }
            .lookPage()
            .navigationTitle("Before it goes")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .wayOut(.answer("Don't send")) { model.answerStandIn(false) }
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 440)
        #endif
    }
}
