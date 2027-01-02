import InglenookCore
import SwiftUI

// Settings (agreed 1 Jan 2027): what only changes things for you, which is under your face too (`YouView`), then how the
// household is set up. A setting for one feature is on that feature's own page, and the search here, in Everyday and in
// Family finds all of them.

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var widthClass
    #endif
    @State private var typed = ""

    var body: some View {
        NavigationStack {
            Form {
                if typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { rows } else { FamilySearchResults(typed: typed) }
            }
            .searchable(text: $typed, placement: .alwaysThere, prompt: typeSize.isAccessibilitySize ? "Find" : "Find a setting")
            .lookPage()
            #if DEBUG
            // "-InglenookOpenSetting calendar", for a screenshot of that screen. Test mode only.
            .opensSettingForTest()
            #endif
            // Test mode only: "-InglenookOpenSettings sent" opens that screen for a screenshot.
            .opensAskedScreen(in: .settings)
            .reopensKeptPlace()
            .navigationTitle(MainPlace.settings.title)
            #if os(iOS)
            // Large, in the bar itself. Nothing else is in it, so a title under it left an empty band above. An iPad has
            // its tabs there, and a large one sat at the window's edge, away from the rows.
            .toolbarTitleDisplayMode(widthClass == .regular ? .inline : .inlineLarge)
            #endif
            .solidHeader()
        }
    }

    @ViewBuilder private var rows: some View {
        Section {
            JustForYouRows(prefix: "settings-you", isSheet: false) { IntentInbox.shared.pendingAsk = .onlyOpens }
        } header: {
            SectionHeader("Just for you")
        }
        .lookRows()
        Section {
            row("People and invites", value: "\(model.vault.profiles.people.count)", systemImage: "person.2", id: "people") { PeopleView() }
            row("Connections", value: connectionsSummary, systemImage: "switch.2", id: "connections") { ConnectionsView() }
            if HomeLink.isShown {
                row("Home Assistant", value: homeSummary, systemImage: "house.and.flag", id: "home") { HomeAssistantSettingsView() }
            }
            row("AI", value: brainSummary, systemImage: "sparkles", id: "ai") { BrainSettingsView() }
            #if os(iOS)
            row("Screens", value: screensSummary, systemImage: "ipad.and.iphone", id: "screens") { ScreensSettingsView() }
            #endif
            row("Privacy", systemImage: "hand.raised", id: "privacy") { PrivacySettingsView() }
            #if os(iOS)
            // iPhone and iPad for now: the Mac's sandbox has no entitlement for the open and save panels, and
            // adding one is a decision of its own.
            row("Backup", value: EncryptedCopyReminder.rowValue(last: model.vault.lastEncryptedCopyAt, due: model.encryptedCopyDue),
                systemImage: "lock.doc", id: "backup") { BackupView() }
            #endif
            row("Help", systemImage: "questionmark.circle", id: "help") { HelpSettingsView() }
        } header: {
            SectionHeader("For the household")
        }
        .lookRows()
    }

    private func row(_ title: String, value: String? = nil, systemImage: String, id: String, @ViewBuilder page: () -> some View) -> some View {
        NavigationLink(destination: page) { PlaceRow(title, value: value, systemImage: systemImage) }
            .accessibilityIdentifier("settings-\(id)")
    }

    private var connectionsSummary: String {
        let on = ConnectorManifest.all.filter { $0.status != .planned && model.vault.isOn($0.id) }.count
        return on == 0 ? "All off" : "\(on) on"
    }

    private var homeSummary: String {
        guard model.vault.homeLink != nil else { return "Not linked" }
        let waiting = model.homeLinkActivity.questions.count
        if waiting > 0 { return "\(waiting) waiting for you" }
        return model.vault.homeLinkOn ? "Linked" : "Paused"
    }

    /// The AI most of it uses, and how many features have one of their own.
    private var brainSummary: String {
        let own = BrainFeature.allCases.filter { model.vault.brainChoice(for: $0) != nil }.count
        let standard = model.vault.brain.kind.name
        return own == 0 ? standard : "\(standard), \(own) other\(own == 1 ? "" : "s")"
    }

    #if os(iOS)
    private var screensSummary: String? { model.vault.watchOn ? "Watch" : nil }
    #endif
}

// MARK: Home Assistant

/// The link with the home, and what the home can answer. Its rooms are in The house. Hidden while this build hides it.
struct HomeAssistantSettingsView: View {
    var body: some View {
        Form { HomeLinkSettingsSection() }
            .pushedTitle("Home Assistant")
            .lookPage()
    }
}

// MARK: AI

/// The foot of AI: the routines it proposed, and on a Mac the AI apps that may use Inglenook.
struct AIMoreSections: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Section {
            NavigationLink { SkillsView() } label: { ValueRow("Skills", value: skillsSummary) }
                .accessibilityIdentifier("ai-skills")
        } footer: {
            FooterText("Routines AI proposed. None runs until you approve it.")
        }
        .lookRows()
        Section {
            // A row for each, so a long choice wraps at the largest text instead of being cut in a menu.
            Picker("When I ask", selection: Binding(
                get: { model.vault.app.whenIAsk },
                set: { choice in model.update { $0.app.choose(choice) } })) {
                ForEach(WhenIAsk.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } header: {
            SectionHeader("When I ask")
        } footer: {
            FooterText(model.vault.app.whenIAsk.footer(model.vault.app.spokenYes))
        }
        .lookRows()
        Section {
            NavigationLink(AppleSharing.title) { AppleSharingView() }
                .accessibilityIdentifier("ai-apple-sharing")
        } footer: {
            FooterText("Which of Apple's own settings to turn off, step by step.")
        }
        .lookRows()
        #if os(macOS)
        Section {
            Toggle("Let AI apps on this Mac use Inglenook", isOn: Binding(
                get: { model.vault.localConnectorEnabled },
                set: { on in model.update { $0.localConnectorEnabled = on } }))
            // Plain text: the Mac flow test reads this row as it stands.
            Text(connectorStatus).foregroundStyle(Brand.inkMuted)
            NavigationLink("Connect Claude Desktop") { ConnectorHelpView() }
        } header: {
            SectionHeader("AI apps on this Mac")
        } footer: {
            FooterText("Claude Desktop, or any app that supports MCP connectors, can then read the sources switched on in Settings, Connections, each at its cloud AI setting, using your normal plan. Anything it proposes waits for you on Home. It only works while Inglenook is open and unlocked.")
        }
        .lookRows()
        #endif
    }

    private var skillsSummary: String {
        let skills = model.vault.skills
        let waiting = skills.filter { $0.status == .proposed }.count
        if waiting > 0 { return "\(waiting) waiting for approval" }
        let running = skills.filter { $0.status == .approved }.count
        return running == 0 ? "None running" : "\(running) running"
    }

    #if os(macOS)
    private var connectorStatus: String {
        if let error = model.connectorError { return error }
        if !model.vault.localConnectorEnabled { return "Off" }
        return model.connectorRunning ? "On: AI apps on this Mac can connect now" : "Starting"
    }
    #endif
}

// MARK: Screens

#if os(iOS)
/// Everywhere Inglenook shows besides this app: widgets and buttons, the Board on an iPad, and a watch.
struct ScreensSettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Form {
            Section {
                NavigationLink { OutsidePlacesView() } label: {
                    SettingsRow("Where to put Inglenook", systemImage: "square.grid.2x2", tint: .accentColor)
                }
                .accessibilityIdentifier("screens-places")
                DockedBoardSettingsRow()
                WatchSettingsRow()
                // Stage 3, switched off in this build: shown only when `MultiDevice` allows it.
                if model.ownDevicesAvailable {
                    NavigationLink { OwnDevicesView() } label: {
                        SettingsRow("Your devices", value: model.vault.ownDevices == nil ? "Off" : "On",
                                    systemImage: "laptopcomputer.and.iphone", tint: .gray)
                    }
                }
            } footer: {
                FooterText("How much they say is in Notifications, under your face on Home.")
            }
            .lookRows()
        }
        .pushedTitle("Screens")
        .lookPage()
    }
}
#endif

// MARK: Privacy

/// What it keeps, what it sent, what AI did, and how to be rid of all of it.
struct PrivacySettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var confirmErase = false
    /// A shorter time chosen for conversations, waiting for a yes because it deletes some.
    @State private var shorter: ConversationKeep?

    var body: some View {
        let servers = model.vault.allowedServers
        Form {
            Section {
                // Brass: the record of what left this device (brand.md).
                NavigationLink { LedgerView() } label: {
                    SettingsRow("Sent log", systemImage: "arrow.up.right", tint: Brand.brass)
                }
                NavigationLink { KnowsView() } label: {
                    SettingsRow("What Inglenook knows", systemImage: "book.closed", tint: .accentColor)
                }
                NavigationLink { OnlyMeView() } label: {
                    SettingsRow("Only me", value: "\(model.vault.onlyMe.calendars.count + model.vault.onlyMe.marks.count)", systemImage: OnlyMeView.systemImage, tint: .accentColor)
                }
                NavigationLink { MadeByAIView() } label: {
                    SettingsRow("Made by AI", value: model.vault.madeByAI.waiting.isEmpty ? nil : "\(model.vault.madeByAI.waiting.count) to check",
                                systemImage: "sparkles", tint: .accentColor)
                }
                NavigationLink { ActionLogView() } label: {
                    SettingsRow("Done without asking", systemImage: "clock.arrow.circlepath", tint: .accentColor)
                }
            } footer: {
                // True whichever AI is chosen.
                FooterText(BrainSends.privacyLine(for: model.vault.brainsInUse, noServers: servers.isEmpty) { model.vault.brainKey(for: $0) != nil })
            }
            .lookRows()

            Section {
                // How long a conversation lasts across a lock (Michael's decision, 24 Dec 2026). The label is its own
                // text, so it grows and wraps: a menu picker's own label measured 0 points high at an accessibility
                // text size in the audit. The picker keeps the name too, so its button says what it changes.
                LabeledContent {
                    Picker("Keep conversations for", selection: Binding(
                        get: { model.vault.app.keepConversations },
                        set: { keep in
                            // A shorter time deletes what is older, so it says how many first.
                            if model.vault.conversations.wouldGo(keeping: keep, now: Date()) > 0 { shorter = keep } else { model.setKeepConversations(keep) }
                        })) {
                        ForEach(ConversationKeep.allCases) { Text($0.label).tag($0) }
                    }
                    .labelsHidden()
                } label: {
                    Text("Keep conversations for")
                }
                .confirmationDialog("Delete older conversations?", isPresented: Binding(get: { shorter != nil }, set: { if !$0 { shorter = nil } }),
                                    titleVisibility: .visible, presenting: shorter) { keep in
                    Button("Keep for \(keep.label.lowercased()), and delete \(model.vault.conversations.wouldGo(keeping: keep, now: Date()))", role: .destructive) {
                        model.setKeepConversations(keep)
                    }
                } message: { _ in
                    Text("Past conversations older than that go now, and can't be put back.")
                }
            } footer: {
                FooterText(model.vault.app.keepConversations.footer)
            }
            .lookRows()

            // Each host on a row of its own, never in a footer, where iOS may hyphenate one into
            // a different address (Michael's answer 97, 27 Dec 2026).
            if !servers.isEmpty {
                Section {
                    ForEach(servers.hosts, id: \.self) { HostRow(host: $0) }
                    ForEach(servers.sites, id: \.self) { Text($0).fixedSize(horizontal: false, vertical: true) }
                } header: {
                    SectionHeader("The only servers Inglenook may contact")
                }
                .lookRows()
            }

            Section { HowThisWorksLink(paragraphs: ConversationKeep.howItWorks) }.lookRows()

            // Alone, and last. Text only: a list button with a symbol is reported as clipped by the audit.
            Section {
                DangerButton("Erase all Inglenook data") { confirmErase = true }
            } footer: {
                FooterText("Asks first, then for Face ID, Touch ID or your passcode. Your calendars and reminders are not touched.")
            }
            .lookRows()
        }
        .pushedTitle("Privacy")
        // What was deleted elsewhere has nothing left to check, so the count beside Made by AI leaves it out.
        .onAppear { model.forgetGoneMade() }
        // An alert, not a confirmation dialog: on an iPhone the dialog opened as a popover with
        // no Cancel, its arrow at the row above (simulator check, 28 Dec 2026). The way out of
        // erasing everything should be a button.
        .alert("Erase everything Inglenook has stored on this device?", isPresented: $confirmErase) {
            Button("Cancel", role: .cancel) {}
            Button("Erase", role: .destructive) { Task { await model.eraseEverythingIfOwnerAgrees() } }
        } message: {
            Text("People, meals, collections, gift ideas, stars, check-ins, conversations, settings and AI keys are all deleted. If you want to keep them, make an encrypted copy first. Your calendars, reminders and photos are not touched.")
        }
        .lookPage()
    }
}

// MARK: Help

/// What you'd like a hand with, the short tips, and the version.
struct HelpSettingsView: View {
    @Environment(AppModel.self) private var model

    /// What there is to help, and where: nothing here that isn't said more fully on the page it names.
    private static let findingThings = [
        "Type a word in the search at the top of Everyday, Family or Settings, such as bills or bedtime. It finds every page and setting, and says where each one is.",
        "Ask in the conversation, such as \u{201C}What's on tomorrow?\u{201D} or \u{201C}Add milk to the shopping list\u{201D}.",
        "How this works, at the foot of many pages, says what that page keeps and what it sends.",
        "What has been sent is in Settings, Privacy, Sent log. What is kept is in What Inglenook knows, beside it."
    ]

    var body: some View {
        Form {
            ShowAroundHelpSection()
            Section {
                HowThisWorksLink("Finding things", paragraphs: Self.findingThings)
                #if os(iOS)
                NavigationLink("Where to put Inglenook") { OutsidePlacesView() }
                #endif
            }
            .lookRows()
            Section { WhatIUseSettingsRow() } footer: {
                if !model.vault.whatIUse.putAway.isEmpty { FooterText("The rest is off Home, and still in Everyday and Family.") }
            }
            .lookRows()
            Section {
                // The short how-to lines under lists. What says where something goes stays.
                Toggle("Show tips", isOn: Binding(
                    get: { model.vault.app.showTips },
                    set: { on in model.update { $0.app.showTips = on } }))
                // The version, and the notices for the voice model and its dictionaries.
                NavigationLink("About") { AboutView() }
            }
            .lookRows()
        }
        .pushedTitle("Help")
        .lookPage()
    }
}

// MARK: People

/// At the foot of People: the way to join the other adult's phone. Nothing where this build has no family sharing.
struct FamilySharingLinkSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if MultiDevice.allows(.family, switchedOn: true) {
            Section {
                NavigationLink { FamilyView() } label: { ValueRow("Share with another adult", value: model.vault.family == nil ? "Off" : "On") }
                    .accessibilityIdentifier("people-family")
            }
            .lookRows()
        }
    }
}
