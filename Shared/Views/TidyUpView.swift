import InglenookCore
import SwiftUI

/// Tidy up, in Family: photos, email, calendars and lists. Each works on a source, and one that is off says so and
/// leads to its switch.
struct TidyUpView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Form {
            section([.findPhotos, .cleanUpPhotos], "Photos", footer: "Nothing is deleted without your tap.")
            section([.tidy], "Calendars and lists", footer: "The same event or reminder twice, side by side.")
            // A build with no way to sign in to Gmail has nothing to switch on.
            if model.mailState != .notSetUp {
                section([.mailDates, .cleanUpMail], "Email", footer: "Nothing is archived without your tap.")
            }
            if HomeLink.isShown { section([.pinAtHome], "At home", footer: "Pictures for the screens at home.") }
        }
        .pushedTitle("Tidy up")
        .lookPage()
    }

    private func section(_ tools: [AskShortcut], _ title: String, footer: String) -> some View {
        Section {
            ForEach(tools) { tool in
                if tool.isAvailable(policy: model.vault.policy) {
                    NavigationLink { tool.page } label: { PlaceRow(tool.menuTitle, systemImage: tool.systemImage) }
                        .accessibilityIdentifier("tidy-\(tool.rawValue)")
                } else if tool == tools.first, let source = tool.sources.first {
                    SourceSettingsLink(id: source) {
                        PlaceRow("Switch on \(ConnectorManifest.manifest(for: source).name)", systemImage: tool.systemImage)
                    }
                }
            }
        } header: {
            SectionHeader(title)
        } footer: {
            FooterText(footer)
        }
        .lookRows()
    }
}

extension AskShortcut {
    /// Its screen, pushed on the pages it was opened from.
    @MainActor @ViewBuilder var page: some View {
        switch self {
        case .cleanUpPhotos: PhotoCleanupView()
        case .findPhotos: PhotoFindView()
        case .tidy: TidyView()
        case .mailDates: MailDatesView()
        case .cleanUpMail: MailCleanUpView()
        case .pinAtHome: HomePinsView()
        }
    }
}
