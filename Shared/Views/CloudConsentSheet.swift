import InglenookCore
import SwiftUI

/// Shown before the first send to a brain off the device, and again if it would see more than you
/// agreed to (Apple's guideline 5.1.2(i)). It says who gets your data, which sources at what level,
/// and what they keep. Nothing goes until Agree and send.
struct CloudConsentSheet: View {
    @Environment(AppModel.self) private var model
    let summary: ConsentSummary

    var body: some View {
        NavigationStack {
            List {
                Section {
                    // The lead names the host the question goes to: kept whole, never hyphenated.
                    Text(lead.addressesKeptWhole)
                        .accessibilityLabel(lead)
                } footer: {
                    FooterText("Inglenook has no server and sees none of it.")
                }
                .lookRows()
                Section {
                    if summary.shares.isEmpty {
                        Text("Nothing from your sources, only what you ask")
                    } else {
                        ForEach(summary.shares) { share in
                            ValueRow(share.name, value: ConnectorManifest.manifest(for: share.source).label(for: share.visibility))
                        }
                    }
                    Text(summary.namesLine)
                    if let pays = model.familyKeyConsentLine(summary.brain) { Text(pays) }
                } header: {
                    SectionHeader("With each question")
                } footer: {
                    FooterText("Change what each AI sees in Settings, Connections. Each send is listed in Settings, Privacy, Sent log, without the text.")
                }
                .lookRows()
                Section {
                    ForEach(summary.keeps, id: \.self) { Text($0) }
                } header: {
                    SectionHeader("What \(summary.recipient) keeps")
                } footer: {
                    FooterText(summary.brain == .ollama
                        ? "You can take this back in Settings, AI."
                        : "These are \(summary.recipient)'s terms, not Inglenook's. You can take this back in Settings, AI.")
                }
                .lookRows()
            }
            .lookPage()
            .navigationTitle("Send to \(summary.recipient)?")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .wayOut(.answer("Don't send")) { model.answerConsent(false) }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Agree and send") { model.answerConsent(true) }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 440)
        #endif
    }

    private var lead: String {
        switch summary.brain {
        case .privateCloud:
            "Your question goes to Apple's servers, one question at a time."
        case .ollama:
            "Your question goes to \(summary.destination), on your network."
        default:
            "Your question goes to \(summary.recipient), at \(summary.destination), with \(model.vault.keyPayer(for: summary.brain) == .family ? "the family's" : "your own") key."
        }
    }
}

extension View {
    /// Shows the consent sheet when a send from this screen is waiting for it. `active` is false
    /// while another screen is showing the same origin's sheet, so one request never opens two.
    func cloudConsentSheet(for origin: AppModel.ConsentOrigin, model: AppModel, when active: Bool = true) -> some View {
        sheet(item: Binding(
            get: { active && model.consentRequest?.origin == origin ? model.consentRequest : nil },
            // Swiping the sheet away counts as Don't send.
            set: { if $0 == nil { model.answerConsent(false) } }
        )) { request in
            CloudConsentSheet(summary: request.summary)
                .environment(model)
        }
        .background {
            Color.clear.sheet(item: Binding(
                get: { active && model.standInRequest?.origin == origin ? model.standInRequest : nil },
                set: { if $0 == nil { model.answerStandIn(false) } }
            )) { request in
                OurCheckSheet(request: request)
                    .environment(model)
                    .onAppear { model.standInSeen = request.id }
            }
        }
    }
}
