import InglenookCore
import SwiftUI

// You, from your face on Home (Michael, 30 Dec 2026): what only changes things for the person whose device this is.
// How the household is set up is in Settings.

struct YouView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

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
                    row(SettingsPlace.travel.title, systemImage: "car", id: "travel") { TravelSettingsView() }
                    #if os(iOS)
                    row(YourHealth.title, value: healthOn == 0 ? "Off" : "\(healthOn) on", systemImage: "heart", id: "health") { YourHealthView() }
                    #endif
                    if model.brainAvailable, model.vault.offersPrivateChats {
                        row("Private chats", systemImage: "eye.slash", id: "private") { PrivateChatsPage(started: openConversation) }
                    }
                    row("Lock", value: model.vault.app.lockAfter.label, systemImage: "lock", id: "lock") { LockSettingsView() }
                }
                .lookRows()
                if let owner {
                    Section {
                        // Opened here, so Close goes back to the tab you were on.
                        NavigationLink { PersonPage(personID: owner.id, title: Self.yourPage).wayOut(nil, holdsSwipe: true) } label: { PlaceRow(Self.yourPage, systemImage: "person.crop.circle") }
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
            // The name is large on the page itself, or You while there is none.
            .toolbar(removing: .title)
            .solidHeader()
            .toolbar {
                if let owner {
                    ToolbarItem(placement: .primaryAction) {
                        NavigationLink("Edit") { ProfileEditor(profileID: owner.id) }
                            .accessibilityHint("Your name, birthday and what you like")
                            .accessibilityIdentifier("you-edit")
                    }
                }
            }
            .saysWhatHappened()
            .wayOut(.close)
            // Test mode only: "-InglenookOpenSettings look" opens that page here, for a screenshot.
            .opensAskedScreen(in: .you)
        }
        // Page-sized on an iPad: as a form sheet its last row was cut, on a screen with room to spare.
        .presentationSizing(.page)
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

    private func row(_ title: String, value: String? = nil, systemImage: String, id: String, @ViewBuilder page: @escaping () -> some View) -> some View {
        // On a page of it a drag down only scrolls. It closed all of You, and Back was the way meant.
        NavigationLink { page().wayOut(nil, holdsSwipe: true) } label: { PlaceRow(title, value: value, systemImage: systemImage) }
            .accessibilityIdentifier("you-\(id)")
    }

    private static let yourPage = "Your page in Family"

    private var healthOn: Int { YourHealth.sources.filter { model.vault.policy.allows(.read, on: $0) }.count }

    /// Home, on the conversation, which a private chat is one of.
    private func openConversation() {
        dismiss()
        IntentInbox.shared.pendingAsk = .onlyOpens
    }
}

/// What Inglenook may read from Apple Health, for you and nobody else.
enum YourHealth {
    /// Not Health, which is the family's page.
    static let title = "Your Apple Health"
    static let sources = ConnectionRun.healthKinds
}

struct YourHealthView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Form {
            Section {
                ForEach(YourHealth.sources, id: \.self) { id in
                    let manifest = ConnectorManifest.manifest(for: id)
                    NavigationLink { ConnectorView(manifest: manifest, title: ConnectionRun.name(of: id)) } label: {
                        // The page says whose they are and where from, so a row says only which.
                        ValueRow(ConnectionRun.name(of: id), value: manifest.label(for: model.vault.policy.grant(for: id).access))
                    }
                    .accessibilityIdentifier("your-health-\(id.rawValue)")
                }
            } footer: {
                FooterText("Read from Apple Health on this device, when you look. The figures are never kept, and nobody else sees them unless you share your steps.")
            }
            .lookRows()
        }
        .pushedTitle(YourHealth.title)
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
                    let chosen = model.vault.app.lockAfter == delay
                    // What it means is under the one chosen, and not at the foot, where it read as the last one's.
                    ChoiceRow(title: delay.label, line: chosen ? delay.footer : "", selected: chosen) {
                        model.update { $0.app.lockAfter = delay }
                    }
                }
            } header: {
                SectionHeader("Lock when you leave")
            }
            .lookRows()
            Section { Button("Lock now") { model.lockNow() } }.lookRows()
        }
        .pushedTitle(SettingsPlace.lock.title)
        .lookPage()
    }
}
