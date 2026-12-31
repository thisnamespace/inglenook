import InglenookCore
import SwiftUI

// You, from your face on Home (Michael, 30 Dec 2026): what only changes things for the person whose device this is.
// How the household is set up is in Settings.

struct YouView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openTab) private var openTab

    var body: some View {
        let owner = model.vault.profiles.ownerProfile
        NavigationStack {
            List {
                Section { header(owner) }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
                    .lookRows()
                Section {
                    row("Notifications", value: model.vault.briefing.level.label, systemImage: "bell", id: "notifications") { BriefingSettingsView() }
                    row("What Home shows", systemImage: "slider.horizontal.3", id: "home") { EditHomeView() }
                    row("Look and voice", systemImage: "paintpalette", id: "look") { LookSettingsView() }
                    row("Home, work and travel", systemImage: "car", id: "travel") { TravelSettingsView() }
                    #if os(iOS)
                    row("Health", value: healthOn == 0 ? "Off" : "\(healthOn) on", systemImage: "heart", id: "health") { YourHealthView() }
                    #endif
                    if model.brainAvailable, model.vault.offersPrivateChats {
                        row("Private chats", systemImage: "eye.slash", id: "private") { PrivateChatsPage(started: openConversation) }
                    }
                    row("Lock", value: model.vault.app.lockAfter.label, systemImage: "lock", id: "lock") { LockSettingsView() }
                }
                .lookRows()
                if let owner {
                    Section {
                        Button {
                            dismiss()
                            openTab(person: owner.id)
                        } label: {
                            PlaceRow("Your page in Family", systemImage: "person.crop.circle")
                        }
                        .accessibilityIdentifier("you-page")
                    } footer: {
                        FooterText("Food, presents and stories.")
                    }
                    .lookRows()
                }
            }
            .lookPage()
            .navigationTitle(MainPlace.you.title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                if let owner {
                    ToolbarItem(placement: .primaryAction) {
                        NavigationLink("Edit") { ProfileEditor(profileID: owner.id) }
                            .accessibilityHint("Your name, birthday and what you like")
                            .accessibilityIdentifier("you-edit")
                    }
                }
            }
            .wayOut(.close)
            // Test mode only: "-InglenookOpenSettings look" opens that page here, for a screenshot.
            .opensAskedScreen(in: .you)
        }
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 560)
        #endif
    }

    private func header(_ owner: FamilyProfile?) -> some View {
        let name = owner?.name ?? "You"
        return HStack(spacing: 14) {
            PersonAvatar(person: name, slot: EventRowStyle.colourSlot(for: name, among: model.vault.people))
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .font(BrandLook.shared.display(.title, weight: .bold))
                    .foregroundStyle(Color.primary)
                Text("Only changes things for you").foregroundStyle(Brand.inkMuted)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("you-header")
    }

    private func row(_ title: String, value: String? = nil, systemImage: String, id: String, @ViewBuilder page: () -> some View) -> some View {
        NavigationLink(destination: page) { PlaceRow(title, value: value, systemImage: systemImage) }
            .accessibilityIdentifier("you-\(id)")
    }

    private var healthOn: Int { YourHealth.sources.filter { model.vault.policy.allows(.read, on: $0) }.count }

    /// Home, on the conversation, which a private chat is one of.
    private func openConversation() {
        dismiss()
        IntentInbox.shared.pendingAsk = .onlyOpens
    }
}

/// What Inglenook may read from Apple Health, for you and nobody else.
enum YourHealth {
    static let sources: [ConnectorID] = [.healthSteps, .healthStanding, .healthActivity, .healthWeight, .health]
}

struct YourHealthView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Form {
            Section {
                ForEach(YourHealth.sources, id: \.self) { id in
                    let manifest = ConnectorManifest.manifest(for: id)
                    NavigationLink { ConnectorView(manifest: manifest) } label: {
                        ValueRow(manifest.name, value: manifest.label(for: model.vault.policy.grant(for: id).access))
                    }
                    .accessibilityIdentifier("your-health-\(id.rawValue)")
                }
            } footer: {
                FooterText("Read from Apple Health on this device, when you look. Never kept, and never shown to the family.")
            }
            .lookRows()
        }
        .pushedTitle("Health")
        .lookPage()
    }
}

/// When Inglenook locks, on this device.
struct LockSettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Form {
            Section {
                ForEach(LockDelay.allCases) { delay in
                    ChoiceRow(title: delay.label, line: "", selected: model.vault.app.lockAfter == delay) {
                        model.update { $0.app.lockAfter = delay }
                    }
                }
            } header: {
                SectionHeader("Lock when you leave")
            } footer: {
                FooterText(model.vault.app.lockAfter.footer)
            }
            .lookRows()
            Section { Button("Lock now") { model.lockNow() } }.lookRows()
        }
        .pushedTitle("Lock")
        .lookPage()
    }
}
