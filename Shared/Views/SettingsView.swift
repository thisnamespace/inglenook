import InglenookCore
import SwiftUI
import UserNotifications
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Every source, each with its own switch. Off until the user turns it on (AGENTS.md rule 3).
/// Grouped by where a source lives, with the ones not built yet last.
struct ConnectionsView: View {
    @Environment(AppModel.self) private var model

    private enum Kind: CaseIterable {
        case apple, own, beyond, later

        var title: String {
            switch self {
            case .apple: "Apple apps on this device"
            case .own: "Inglenook's own"
            case .beyond: "Beyond this device"
            case .later: "Coming later"
            }
        }

        var footer: String {
            switch self {
            case .apple: "Read on this device, through iOS. Messages, Mail, Event invites and Shortcuts only hand over something for you to send."
            case .own: "Kept in Inglenook's vault on this device."
            case .beyond: "Each reaches only the places its screen names, and sends only what it says: your own Home Assistant, Gmail, Open Food Facts, Open Library, Apple Maps, Transport for London, National Rail, well-known companies' own sites for their logos, your own Apple Watch, or the AI you chose."
            case .later: "Planned for a later version. Nothing is read or sent."
            }
        }

        /// The square behind a row's symbol: grey for the device's own apps, the tint for
        /// Inglenook's, brass for anything that reaches off the device (brand.md).
        var tint: Color {
            switch self {
            case .apple, .later: .gray
            case .own: .accentColor
            case .beyond: Brand.brass
            }
        }
    }

    var body: some View {
        Form {
            ForEach(Kind.allCases, id: \.self) { group in
                // The link with the home isn't named at all while this build hides it.
                // Nor is Company logos where the app came with them, unless it was switched on before.
                let sources = ConnectorManifest.all.filter { Self.group(of: $0) == group && (![.homeLink, .homeControl, .homeAbilities].contains($0.id) || HomeLink.isShown) }
                    .filter { $0.id != .companyLogos || model.offersLogoDownload || model.vault.companyLogosOn }
                    // Only an iPhone has a watch.
                    .filter { $0.id != .watch || AppModel.offersWatch }
                    // A child is never offered it.
                    .filter { $0.id != .placeLogos || model.offersPlaceLogos }
                if !sources.isEmpty {
                    Section {
                        ForEach(sources) { manifest in
                            NavigationLink {
                                ConnectorView(manifest: manifest)
                            } label: {
                                SettingsRow(manifest.name, value: status(for: manifest),
                                            systemImage: Self.symbol(for: manifest.id), tint: group.tint)
                            }
                        }
                    } header: {
                        SectionHeader(group.title)
                    } footer: {
                        FooterText(group.footer)
                    }
                    .lookRows()
                }
            }
        }
        .navigationTitle("Connections")
        .lookPage()
    }

    /// Off, Read, or Read and write. A planned source says nothing: its section does.
    private func status(for manifest: ConnectorManifest) -> String? {
        if !manifest.isSwitchable { return nil }
        if manifest.id == .webSearch { return model.vault.webSearchOn ? "On" : "Off" }
        if manifest.id == .newStickers { return model.vault.newStickersOn ? "On" : "Off" }
        if manifest.id == .productPictures { return model.vault.productPicturesOn ? "On" : "Off" }
        if manifest.id == .placeSorting { return model.vault.placeSortingOn ? "On" : "Off" }
        if manifest.id == .companyLogos { return model.vault.companyLogosOn ? "On" : "Off" }
        if manifest.id == .news { return model.vault.newsOn ? "On" : "Off" }
        if manifest.id == .placeLogos { return model.vault.placeLogosOn ? "On" : "Off" }
        if manifest.id == .watch { return model.vault.watchOn ? "On" : "Off" }
        // Not set up in this build, or signed out by Google.
        if manifest.id == .gmail, let value = model.mailState.rowValue { return value }
        return manifest.label(for: model.vault.policy.grant(for: manifest.id).access)
    }

    private static func group(of manifest: ConnectorManifest) -> Kind {
        // Listed only where it can be linked, so never as coming later.
        if [.homeLink, .homeControl, .homeAbilities].contains(manifest.id) { return .beyond }
        if manifest.status == .planned { return .later }
        // A source with a host, or that reaches the user's own network, goes off the device.
        if !manifest.hosts.isEmpty || manifest.userSuppliedHost { return .beyond }
        switch manifest.id {
        case .calendar, .reminders, .photos, .health, .healthSteps, .healthStanding, .healthActivity, .healthWeight, .messages, .mail, .invites, .shortcuts: return .apple
        // Apple Maps gets the start and end of each journey.
        case .travel, .weather, .daysOut: return .beyond
        // Another device, though it is yours.
        case .watch: return .beyond
        default: return .own
        }
    }

    private static func symbol(for id: ConnectorID) -> String {
        switch id {
        case .calendar: "calendar"
        case .reminders: "checklist"
        case .memory: "book.closed"
        case .photos: "photo.on.rectangle"
        case .messages: "message"
        case .mail, .gmail: "envelope"
        case .invites: "calendar.badge.plus"
        case .shortcuts: "square.on.square"
        case .homeAssistant: "house"
        case .family: "person.3"
        case .capture: "square.and.arrow.down"
        case .checkIns: "checkmark.bubble"
        case .profiles: "person.crop.circle"
        case .travel: "car"
        case .weather: "cloud.sun"
        case .daysOut: "figure.walk"
        case .meals: "fork.knife"
        case .health: "heart"
        case .healthSteps: "shoeprints.fill"
        case .healthStanding: "figure.stand"
        case .healthActivity: "figure.run"
        case .healthWeight: "scalemass"
        case .foodLabels: "barcode"
        case .myBooks: "books.vertical"
        case .bookDetails: "text.book.closed"
        case .foodPhotos: "camera"
        case .fridgePhotos: "refrigerator"
        case .productPictures: "photo.badge.magnifyingglass"
        case .webSearch: "magnifyingglass"
        case .ownDevices: "laptopcomputer.and.iphone"
        case .newStickers: "paintbrush"
        case .placeSorting: "tag"
        case .companyLogos: "building.2"
        case .placeLogos: "storefront"
        case .news: "newspaper"
        case .tflStatus: "tram"
        case .nationalRail: "train.side.front.car"
        case .homeLink: "house.and.flag"
        case .homeControl: "lightbulb"
        case .homeAbilities: "play.tv"
        case .watch: "applewatch"
        }
    }
}

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var confirmErase = false
    @State private var showGuide = false
    /// A shorter time chosen for conversations, waiting for a yes because it deletes some.
    @State private var shorter: ConversationKeep?

    var body: some View {
        // What this person has a hand with. The rest is under Find a setting, in Help.
        let use = model.vault.whatIUse, servers = model.vault.allowedServers
        NavigationStack {
            Form {
                Section {
                    NavigationLink {
                        BrainSettingsView()
                    } label: {
                        SettingsRow("Brain", value: brainSummary, systemImage: "brain", tint: .accentColor)
                    }
                    NavigationLink {
                        ConnectionsView()
                    } label: {
                        SettingsRow("Connections", value: connectionsSummary, systemImage: "switch.2", tint: .accentColor)
                    }
                    NavigationLink {
                        SkillsView()
                    } label: {
                        SettingsRow("Skills", value: skillsSummary, systemImage: "list.bullet.rectangle", tint: .accentColor)
                    }
                } header: {
                    SectionHeader("Brain and connections")
                } footer: {
                    // About the brain only, and true whichever brain is chosen. The Sent log is the row below.
                    FooterText(BrainSends.line(for: model.vault.brainsInUse) { model.vault.brainKey(for: $0) != nil })
                }
                .lookRows()

                // Second, so the screens that let you see, correct and delete are in reach without a
                // scroll. The Sent log is first: the line above this section points to it.
                Section {
                    // Brass: the record of what left this device (brand.md).
                    NavigationLink {
                        LedgerView()
                    } label: {
                        SettingsRow("Sent log", systemImage: "arrow.up.right", tint: Brand.brass)
                    }
                    NavigationLink {
                        KnowsView()
                    } label: {
                        SettingsRow("What Inglenook knows", systemImage: "book.closed", tint: .accentColor)
                    }
                    if use.uses(.money) || model.vault.moneyLock != nil {
                        NavigationLink {
                            MoneyLockView()
                        } label: {
                            SettingsRow("Money lock", value: model.moneyLockLabel, systemImage: "lock", tint: .accentColor)
                        }
                    }
                    #if os(iOS)
                    if use.uses(.money) || model.savingPayments {
                        NavigationLink {
                            SavePaymentsView()
                        } label: {
                            SettingsRow("Save payments as you spend", value: model.savingPayments ? "On" : "Off", systemImage: "creditcard", tint: .accentColor)
                        }
                    }
                    NavigationLink {
                        EmailsThatMatterView()
                    } label: {
                        SettingsRow("Emails that matter", systemImage: "envelope", tint: .accentColor)
                    }
                    #endif
                    NavigationLink {
                        MadeByAIView()
                    } label: {
                        SettingsRow("Made by AI", value: model.vault.madeByAI.waiting.isEmpty ? nil : "\(model.vault.madeByAI.waiting.count) to check",
                                    systemImage: "sparkles", tint: .accentColor)
                    }
                    NavigationLink {
                        ActionLogView()
                    } label: {
                        SettingsRow("Done without asking", systemImage: "clock.arrow.circlepath", tint: .accentColor)
                    }
                    // How long Ask's conversation lasts across a lock (Michael's decision, 24 Dec 2026).
                    // The label is its own text, so it grows and wraps: a menu picker's own label
                    // measured 0 points high at an accessibility text size in the audit. The picker
                    // keeps the name too, so its button says what it changes.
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
                    .id(SettingsScreen.keep.row)
                    .confirmationDialog("Delete older conversations?", isPresented: Binding(get: { shorter != nil }, set: { if !$0 { shorter = nil } }),
                                        titleVisibility: .visible, presenting: shorter) { keep in
                        Button("Keep for \(keep.label.lowercased()), and delete \(model.vault.conversations.wouldGo(keeping: keep, now: Date()))", role: .destructive) {
                            model.setKeepConversations(keep)
                        }
                    } message: { _ in
                        Text("Past conversations older than that go now, and can't be put back.")
                    }
                } header: {
                    SectionHeader("Privacy")
                } footer: {
                    VStack(alignment: .leading, spacing: 8) {
                        FooterText(model.vault.app.keepConversations.footer)
                        if servers.isEmpty { FooterText("Inglenook may not contact any server right now.") }
                    }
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
                    FooterText("Claude Desktop, or any app that supports MCP connectors, can then read the sources switched on in Settings, Connections, each at its cloud brain setting, using your normal plan. Anything it proposes waits for you on Home. It only works while Inglenook is open and unlocked.")
                }
                .lookRows()
                #endif

                // The people, apart from the features below.
                Section {
                    // No value, so the row reads as People alone.
                    NavigationLink {
                        PeopleView()
                    } label: {
                        SettingsRow("People", systemImage: "person.2", tint: .accentColor)
                    }
                } header: {
                    SectionHeader("Family")
                }
                .lookRows()

                if HomeLink.isShown { HomeLinkSettingsSection() }

                Section {
                    WhatIUseSettingsRow()
                    NavigationLink {
                        BriefingSettingsView()
                    } label: {
                        SettingsRow("Briefing", value: model.vault.briefing.level.label, systemImage: "sun.horizon", tint: .accentColor)
                    }
                    if use.uses(.remembering) || !model.checkIns.isEmpty {
                        NavigationLink {
                            CheckInsSettingsView()
                        } label: {
                            SettingsRow("Check-ins", value: model.checkIns.isEmpty ? "None" : String(model.checkIns.count),
                                        systemImage: "checkmark.bubble", tint: .accentColor)
                        }
                    }
                    if use.uses(.meals) {
                        NavigationLink {
                            MealsSettingsView()
                        } label: {
                            SettingsRow("Meals", value: RecipesView.count(model.meals.recipes.count), systemImage: "fork.knife", tint: .accentColor)
                        }
                    }
                    if use.uses(.house) { HouseSettingsRow() }
                    if use.uses(.money) {
                        NavigationLink {
                            MoneyView()
                        } label: {
                            SettingsRow("Money", systemImage: "sterlingsign.circle", tint: .accentColor)
                        }
                    }
                    if use.uses(.myself) { HealthPlanSettingsRow() }
                    if use.uses(.days) {
                        NavigationLink {
                            WeekNamesView()
                        } label: {
                            SettingsRow("Week names", value: model.weekName(on: Date()) ?? "Off", systemImage: "calendar", tint: .accentColor)
                        }
                    }
                    if use.uses(anyOf: SettingsPlace.travel.areas) {
                        NavigationLink {
                            TravelSettingsView()
                        } label: {
                            SettingsRow("Travel", value: model.vault.travel.usualMode.label, systemImage: "car", tint: .accentColor)
                        }
                    }
                    if use.uses(anyOf: SettingsPlace.extraSupport.areas) {
                        NavigationLink {
                            ExtraSupportView()
                        } label: {
                            SettingsRow("Extra support", value: model.extraSupport.isOn ? "On" : "Off",
                                        systemImage: "hand.raised", tint: .accentColor)
                        }
                    }
                } header: {
                    SectionHeader("Features")
                }
                .lookRows()

                // In a section of their own, so they are not looked for under This device.
                Section {
                    // The short how-to lines under lists. What says where something goes stays.
                    Toggle("Show tips", isOn: Binding(
                        get: { model.vault.app.showTips },
                        set: { on in model.update { $0.app.showTips = on } }))
                    .id(SettingsScreen.help.row)
                    // Every screen, whether or not it is on this page.
                    NavigationLink("Find a setting") { FindSettingView() }
                    // Who is in the family, what shows while locked and the rest, a question to a screen, as it is set now.
                    Button("Set-up guide") { showGuide = true }
                    // The version, and the notices for the voice model and its dictionaries.
                    NavigationLink("About") { AboutView() }
                } header: {
                    SectionHeader("Help")
                }
                .lookRows()

                Section {
                    // This device's own look: Standard is Apple's, and sets no colour.
                    NavigationLink {
                        LookSettingsView()
                    } label: {
                        SettingsRow("Look", value: model.vault.app.look.name, systemImage: "paintpalette", tint: .gray)
                    }
                    NavigationLink {
                        VoiceSettingsView()
                    } label: {
                        SettingsRow("Voice", value: model.vault.readAnswersAloud ? "Reads answers aloud" : "Off",
                                    systemImage: "speaker.wave.2", tint: .gray)
                    }
                    #if os(iOS)
                    // iPhone and iPad for now: the Mac's sandbox has no entitlement for the open and
                    // save panels, and adding one is a decision of its own.
                    // Brass: the copy is a file that goes where the person saves it.
                    NavigationLink {
                        BackupView()
                    } label: {
                        SettingsRow("Encrypted copy",
                                    value: EncryptedCopyReminder.rowValue(last: model.vault.lastEncryptedCopyAt,
                                                                          due: model.encryptedCopyDue),
                                    systemImage: "lock.doc", tint: Brand.brass)
                    }
                    #endif
                    DockedBoardSettingsRow()
                    WatchSettingsRow()
                    // Stage 3, switched off in this build: shown only when `MultiDevice` allows it,
                    // which a Release build never does until Michael says yes.
                    if model.ownDevicesAvailable {
                        NavigationLink {
                            OwnDevicesView()
                        } label: {
                            SettingsRow("Your devices", value: model.vault.ownDevices == nil ? "Off" : "On",
                                        systemImage: "laptopcomputer.and.iphone", tint: .gray)
                        }
                    }
                    if MultiDevice.allows(.family, switchedOn: true) {
                        NavigationLink {
                            FamilyView()
                        } label: {
                            SettingsRow("Family", value: model.vault.family == nil ? "Off" : "On",
                                        systemImage: "person.2", tint: .gray)
                        }
                    }
                    Picker("Lock when you leave", selection: Binding(
                        get: { model.vault.app.lockAfter },
                        set: { delay in model.update { $0.app.lockAfter = delay } })) {
                        ForEach(LockDelay.allCases) { Text($0.label).tag($0) }
                    }
                    .id(SettingsScreen.device.row)
                    Button("Lock now") { model.lockNow() }
                } header: {
                    SectionHeader("This device")
                } footer: {
                    FooterText(model.vault.app.lockAfter.footer)
                }
                .lookRows()

                // Alone, and last, so it is never beside Lock now. Text only: a list button with a
                // symbol is reported as clipped by the audit.
                Section {
                    Button("Erase all Inglenook data", role: .destructive) { confirmErase = true }
                } footer: {
                    FooterText("Asks first, then for Face ID, Touch ID or your passcode. Your calendars and reminders are not touched.")
                }
                .lookRows()
            }
            .lookPage()
            // After a lock, reopens the screen you were on, where you were (Michael's decision, 23 Dec 2026).
            .reopensKeptPlace(.settings)
            .reopensEmailGuide()
            #if DEBUG
            // "-InglenookOpenSetting calendar", for a screenshot of that screen. Test mode only.
            .opensSettingForTest()
            #endif
            // Test mode only: "-InglenookOpenSettings sent" opens that screen for a screenshot.
            .opensAskedSettingsScreen()
            .navigationTitle("Settings")
            .sheet(isPresented: $showGuide) { OnboardingView().talksInFront() }
            .onChange(of: model.reopenSetUp, initial: true) { _, reopens in if reopens { showGuide = true } }
            // An alert, not a confirmation dialog: on an iPhone the dialog opened as a popover with
            // no Cancel, its arrow at the row above (simulator check, 28 Dec 2026). The way out of
            // erasing everything should be a button.
            .alert("Erase everything Inglenook has stored on this device?", isPresented: $confirmErase) {
                Button("Cancel", role: .cancel) {}
                Button("Erase", role: .destructive) { Task { await model.eraseEverythingIfOwnerAgrees() } }
            } message: {
                Text("People, meals, collections, gift ideas, stars, check-ins, conversations, settings and AI keys are all deleted. If you want to keep them, make an encrypted copy first. Your calendars, reminders and photos are not touched.")
            }
        }
    }

    #if os(macOS)
    private var connectorStatus: String {
        if let error = model.connectorError { return error }
        if !model.vault.localConnectorEnabled { return "Off" }
        return model.connectorRunning ? "On: AI apps on this Mac can connect now" : "Starting"
    }
    #endif

    /// The Standard brain, and how many features have a brain of their own.
    private var brainSummary: String {
        let own = BrainFeature.allCases.filter { model.vault.brainChoice(for: $0) != nil }.count
        let standard = model.vault.brain.kind.name
        return own == 0 ? standard : "\(standard), \(own) other\(own == 1 ? "" : "s")"
    }

    private var skillsSummary: String {
        let skills = model.vault.skills
        let waiting = skills.filter { $0.status == .proposed }.count
        if waiting > 0 { return "\(waiting) waiting for approval" }
        let running = skills.filter { $0.status == .approved }.count
        return running == 0 ? "None running" : "\(running) running"
    }

    private var connectionsSummary: String {
        let on = ConnectorManifest.all.filter {
            $0.status != .planned && model.vault.policy.grant(for: $0.id).access != .off
        }.count
        return on == 0 ? "All off" : "\(on) on"
    }
}

struct BrainSettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var checking = false
    @State private var checkResult: String?
    @State private var checkWorked = false
    /// The models the provider listed at the last check. In memory only.
    @State private var offered: [String] = []

    var body: some View {
        let brain = model.vault.brain
        Form {
            Section {
                let choice = Binding(
                    get: { brain.kind },
                    set: { kind in model.setStandardBrain { $0 = BrainSettings(kind: kind, ollamaHost: $0.ollamaHost) } }
                )
                // At the accessibility sizes a menu's value is one line, and cut "Apple's on-device
                // brain" to "Apple…brain". There the brains are rows, which wrap.
                if textSize.isAccessibilitySize {
                    Picker("Brain", selection: choice) {
                        ForEach(BrainKind.allCases, id: \.self) { Text($0.name).tag($0) }
                    }
                    .pickerStyle(.inline)
                    // Its own label would be a row of its own; the header already says what it is.
                    .labelsHidden()
                } else {
                    Picker("Brain", selection: choice) {
                        ForEach(BrainKind.allCases, id: \.self) { Text($0.name).tag($0) }
                    }
                }
            } header: {
                SectionHeader("Standard brain")
            } footer: {
                FooterText(footer(for: brain.kind) + " Used by every feature that hasn't a brain of its own below.")
            }
            .lookRows()

            Section {
                ValueRow("Your words go to", value: BrainSends.destination(of: brain))
                NavigationLink("What is taken out first") { ShieldRulesView() }
            } footer: {
                FooterText(brain.kind.leavesDevice
                    ? "Contact details, account numbers, amounts of money and family names are swapped for labels on this device before anything goes, and put back in the answer. If that can't finish, nothing is sent. A price you type in your question goes as you wrote it."
                    : "Nothing leaves with this brain. A brain off this device gets labels in place of contact details, account numbers and family names.")
            }
            .lookRows()

            ModelChoosingLinkSection()
            SpendingLinkSection()

            // No card here of what the brain gives and risks: the two footers above say it, and the
            // card repeated them (design pass, round 2). The set-up guide still shows it.

            if !brain.kind.runsOnAppleModels {
                Section {
                    TextField("Model", text: Binding(
                        get: { brain.model },
                        set: { value in model.setStandardBrain { $0.model = value } }))
                        .plainInput()
                    // Filled by a check below, so a model's name needn't be typed from memory.
                    let listed = offered.isEmpty ? model.vault.offeredModels(for: brain.kind) : offered
                    if !listed.isEmpty {
                        Picker("From \(brain.kind.name)", selection: Binding(
                            get: { brain.model },
                            set: { value in model.setStandardBrain { $0.model = value } })) {
                            if !listed.contains(brain.model) { Text(brain.model).tag(brain.model) }
                            ForEach(listed, id: \.self) { Text($0).tag($0) }
                        }
                    }
                } header: {
                    SectionHeader("Model")
                }
                .lookRows()
            }

            if brain.kind == .ollama {
                Section {
                    TextField("192.168.1.20:11434", text: Binding(
                        get: { brain.ollamaHost },
                        set: { value in model.setStandardBrain { $0.ollamaHost = value } }))
                        .plainInput()
                        .urlKeyboard()
                    Button(checking ? "Checking" : "Check connection") { check() }
                        .disabled(checking || brain.ollamaHost.trimmingCharacters(in: .whitespaces).isEmpty)
                    if let checkResult {
                        NoticeRow(checkResult, kind: checkWorked ? .done : .problem)
                    } else if let problem = HostName.problem(with: brain.ollamaHost) {
                        NoticeRow(problem, kind: .warning)
                    }
                } header: {
                    SectionHeader("Ollama address on your network")
                } footer: {
                    FooterText("At home, the computer's address on your network and its port. Over Tailscale, its address starting with 100 and its port, or its full Tailscale name, which needs HTTPS and Serve turned on in Tailscale. Check connection lists its models.")
                }
                .lookRows()
            }

            if brain.kind.needsAPIKey {
                BrainKeySection(kind: brain.kind) { models in offered = models }
            }

            FeatureBrainsSection()

            Section {
                ForEach(BrainKind.allCases.filter { $0.needsAPIKey && $0 != brain.kind }, id: \.self) { kind in
                    NavigationLink {
                        BrainKeyView(kind: kind)
                    } label: {
                        ValueRow(kind.name, value: model.keyStanding(for: kind))
                    }
                }
            } header: {
                SectionHeader("Other keys")
            } footer: {
                FooterText("A brain with a key can be chosen for any feature above. Adding a key sends nothing.")
            }
            .lookRows()

            // Gap 2 in docs/privacy-tiers.md: what this brain gets, from the same rules as the consent sheet.
            if let summary = ConsentBook.summary(policy: model.vault.policy, settings: brain) {
                Section {
                    if summary.shares.isEmpty {
                        Text("Only what you ask. No source is shared with it yet.")
                    }
                    ForEach(summary.shares) { share in
                        ValueRow(share.name, value: ConnectorManifest.manifest(for: share.source).label(for: share.visibility))
                    }
                } header: {
                    SectionHeader("What \(summary.recipient) gets")
                } footer: {
                    FooterText(summary.withEveryQuestion)
                }
                .lookRows()
            }

            if !model.vault.cloudConsents.isEmpty {
                Section {
                    ForEach(model.vault.cloudConsents, id: \.brain) { consent in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(consent.brain.name)
                                Text("Agreed \(consent.agreedAt.formatted(date: .abbreviated, time: .omitted))")
                                    .font(.footnote)
                                    .foregroundStyle(Brand.inkMuted)
                            }
                            Spacer()
                            Button("Take back") { model.withdrawConsent(for: consent.brain) }
                                .accessibilityLabel("Take back sending to \(consent.brain.name)")
                        }
                    }
                } header: {
                    SectionHeader("Agreed to send to")
                } footer: {
                    FooterText("Taking it back means the next question asks you again before anything goes.")
                }
                .lookRows()
            }
        }
        .navigationTitle("Brain")
        .onChange(of: brain.kind) { _, _ in
            checkResult = nil
            offered = []
        }
        .lookPage()
    }

    /// Checks the connection to Ollama, and fills the model list from the answer.
    private func check() {
        checking = true
        checkResult = nil
        Task {
            let result = await model.checkBrain(typedKey: "")
            checkResult = result.message
            checkWorked = result.message == BrainKeyCheck.worked(model.vault.brain.kind, models: result.models.count)
            offered = result.models
            checking = false
        }
    }

    private func footer(for kind: BrainKind) -> String {
        switch kind {
        case .onDevice:
            return OnDeviceBrain.status.message
        case .privateCloud:
            return PrivateCloudBrain.status == .ready ? PrivateCloudStatus.ready.message : PrivateCloudBrain.unavailableReason
        case .claude, .openAI, .gemini:
            return "Uses your own API key and is billed by the provider. Questions, plus the sources you share with it, go to that company's servers."
        case .ollama:
            return "A brain you run on your own computer. Questions go only to the address you type, at home or over your own Tailscale network."
        }
    }
}

/// One row for each feature that asks a brain, like a source's in Connections: Standard, or one
/// of the brains set up, chosen on the row's own screen. Features that are switched off are left
/// out until they are on, unless they already have a brain of their own. The rows sit under
/// Advanced, in "For each feature", closed until opened, or open when a feature already has a
/// brain of its own. The footer, which says what each feature sends and where, shows either way.
struct FeatureBrainsSection: View {
    @Environment(AppModel.self) private var model
    /// Nil until the person opens or closes it.
    @State private var expanded: Bool?

    var body: some View {
        let vault = model.vault
        let shown = BrainFeature.allCases.filter { vault.brainChoice(for: $0) != nil || isOn($0) }
        let anyChosen = BrainFeature.allCases.contains { vault.brainChoice(for: $0) != nil }
        Section {
            DisclosureGroup(isExpanded: Binding(get: { expanded ?? anyChosen }, set: { expanded = $0 })) {
                ForEach(shown) { feature in
                    NavigationLink {
                        FeatureBrainView(feature: feature)
                    } label: {
                        ValueRow(feature.name, value: vault.brainChoice(for: feature).map { BrainRouting.label($0, in: vault) } ?? "Standard")
                    }
                }
                if model.foodPhotosOn { FoodPhotoModelRow() }
            } label: {
                Text("For each feature")
                    .foregroundStyle(Color.primary)
            }
        } header: {
            SectionHeader("Advanced")
        } footer: {
            FooterText(footer(for: shown))
        }
        .lookRows()
    }

    private func isOn(_ feature: BrainFeature) -> Bool {
        let vault = model.vault
        switch feature {
        case .ask, .skills: return true
        case .breakDown: return model.extraSupport.has(.breakDown)
        case .checkInSuggestions: return model.checkInLearningOn
        case .mealIdeas: return vault.policy.allows(.read, on: .meals)
        case .sitWithMe: return model.extraSupport.has(.sitWithMe)
        case .capture: return model.captureOn
        case .priceChecks: return vault.meals.priceChecks.on
        case .mail: return vault.policy.allows(.read, on: .gmail)
        }
    }

    /// Says which features send off the device and to whom, and what is left out.
    private func footer(for shown: [BrainFeature]) -> String {
        let vault = model.vault
        var lines: [String] = []
        let leaving = shown.filter { vault.brain(for: $0).kind.leavesDevice && $0 != .mail }
        let byRecipient = Dictionary(grouping: leaving) { ConsentBook.summary(policy: vault.policy, settings: vault.brain(for: $0))?.recipient ?? "" }
        for recipient in byRecipient.keys.sorted() where !recipient.isEmpty {
            let names = byRecipient[recipient, default: []].map(\.name)
            // "Your Ollama computer" reads mid-sentence as "your Ollama computer".
            let to = recipient.hasPrefix("Your ") ? "your " + recipient.dropFirst(5) : recipient
            lines.append("\(Self.list(names)) \(names.count == 1 ? "sends" : "send") to \(to).")
        }
        if model.foodPhotosOn {
            lines.append("Food photos names the foods on this device, and sends a picture to Anthropic only when you tap Send under it.")
        }
        if model.fridgePhotosOn { lines.append("Fridge photos sends a picture to Anthropic only when you tap Send under it.") }
        if leaving.isEmpty, !model.foodPhotosOn, !model.fridgePhotosOn {
            lines.append("Every feature here answers on this device.")
        }
        lines.insert("Each feature uses the standard brain, \(vault.brain.kind.noun), unless you choose another for it.", at: 0)
        lines.append("Other features show here once they are on.")
        return lines.joined(separator: " ")
    }

    private static func list(_ names: [String]) -> String {
        guard names.count > 1, let last = names.last else { return names.first ?? "" }
        return names.dropLast().joined(separator: ", ") + " and " + last
    }
}

/// The brain for one feature: Standard, then each brain set up, one row each, with the model when
/// a brain offers more than one. A new choice starts a new conversation for that feature.
struct FeatureBrainView: View {
    @Environment(AppModel.self) private var model
    let feature: BrainFeature

    var body: some View {
        let vault = model.vault
        let current = vault.brainChoice(for: feature)
        var choices = BrainRouting.choices(in: vault, available: model.canRun)
        // A brain chosen before its key was removed stays listed, so the screen says what is chosen.
        if let current, !choices.contains(current) { choices.append(current) }
        return Form {
            Section {
                row("Standard, \(vault.brain.kind.name)", chosen: current == nil) { model.setBrain(nil, for: feature) }
                ForEach(choices, id: \.self) { choice in
                    row(BrainRouting.label(choice, in: vault), chosen: current == choice) { model.setBrain(choice, for: feature) }
                }
            } footer: {
                FooterText(feature.summary + " " + footer)
            }
            .lookRows()
        }
        .pushedTitle(feature.name)
        .lookPage()
    }

    private var footer: String {
        let others = BrainKind.allCases.filter { $0.needsAPIKey && model.brainKey(for: $0) == nil }
        let more = others.isEmpty ? "" : " To offer another brain here, add its key in Settings, Brain."
        let chosen = model.vault.isSized(feature) ? " Inglenook is choosing the model here. The one ticked answers when a size isn't to be had." : ""
        return "Choosing another brain starts a new conversation, so nothing said before goes to it. What it sees is set in Settings, Connections." + chosen + more
    }

    /// A choice that wraps at large text, with a tick on the one chosen.
    private func row(_ title: String, chosen: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title)
                    .foregroundStyle(Color.primary)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                if chosen {
                    Image(systemName: "checkmark")
                        .foregroundStyle(Color.accentColor)
                        .accessibilityHidden(true)
                }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

/// A brain's key: saved in the vault on this device only, checked on request.
struct BrainKeySection: View {
    @Environment(AppModel.self) private var model
    let kind: BrainKind
    /// The models the provider listed at a check.
    var onModels: ([String]) -> Void = { _ in }
    @State private var apiKey = ""
    @State private var checking = false
    @State private var checkResult: String?
    @State private var checkWorked = false
    @FocusState private var keyFocused: Bool

    var body: some View {
        let saved = model.vault.ownBrainKey(for: kind) != nil
        let hosts = BrainSettings(kind: kind).hosts.joined(separator: ", ")
        Section {
            if kind == .gemini {
                NoticeRow(ConsentBook.geminiFreeTierWarning, kind: .warning)
            }
            // A state, not a button: the key is here, and is never shown again.
            if saved { NoticeRow("Saved", kind: .done) }
            KeyPaysRows(kind: kind)
            SecureField("API key", text: $apiKey)
                .plainInput()
                .focused($keyFocused)
            if !apiKey.isEmpty {
                Button("Save key", action: save)
            }
            Button(checking ? "Checking" : "Check key") { check() }
                .disabled(checking || (apiKey.isEmpty && !saved))
            if let checkResult { NoticeRow(checkResult, kind: checkWorked ? .done : .problem) }
            // One line, shortened in the middle if it must be, and whole on its own screen and for
            // VoiceOver (Michael's answer 76). Stacked under its label it was cut off at the largest
            // sizes on iPhone (audit, 28 Dec 2026).
            AddressRow("Sent only to", address: hosts)
            HowThisWorksLink("How your key is used", paragraphs: [
                "Kept in Inglenook's encrypted vault on this device only, behind Face ID.",
                "It's sent to \(hosts) with each question, and nowhere else.",
                "Check key asks which models the key can use: it sends the key and nothing else, and is listed in the Sent log.",
                "What it costs is added up in Settings, Brain, Spending, where you can set a limit for the month."
            ])
            if saved {
                Button("Remove key", role: .destructive) {
                    model.setBrainKey(nil, for: kind)
                    checkResult = nil
                }
            }
        } header: {
            SectionHeader("Your key")
        } footer: {
            FooterText("Kept in Inglenook's encrypted vault on this device only, and sent only to the address above.")
        }
        .onChange(of: kind) { _, _ in
            apiKey = ""
            checkResult = nil
        }
        .lookRows()
    }

    private func save() {
        guard !apiKey.isEmpty else { return }
        guard !model.vault.isFamilyAIKey(apiKey) else {
            checkResult = FamilyKeyWords.isTheFamilys
            checkWorked = false
            return
        }
        model.setBrainKey(apiKey, for: kind)
        apiKey = ""
        // Nothing is left to type once the key is saved, so the keyboard goes and the tab bar shows.
        keyFocused = false
    }

    private func check() {
        checking = true
        checkResult = nil
        let typed = apiKey
        // The model already chosen for this brain, if it is the Standard one, so the check is of that.
        let settings = model.vault.brain.kind == kind ? model.vault.brain : BrainSettings(kind: kind)
        Task {
            let result = await model.checkBrain(settings, typedKey: typed)
            checkResult = result.message
            checkWorked = result.message == BrainKeyCheck.worked(kind, models: result.models.count)
            onModels(result.models)
            checking = false
        }
    }
}

/// A key for a brain other than Standard, so it can be chosen for a feature.
struct BrainKeyView: View {
    let kind: BrainKind
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        Form {
            // A large title doesn't wrap, so at the accessibility sizes "ChatGPT (OpenAI)" was cut
            // to "ChatGPT (Op…". There the title goes inline and the whole name is a heading here.
            if textSize.isAccessibilitySize {
                Text(kind.name)
                    .font(.title.bold())
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
            }
            BrainKeySection(kind: kind)
        }
        .lookPage()
        .navigationTitle(kind.name)
        #if os(iOS)
        .navigationBarTitleDisplayMode(textSize.isAccessibilitySize ? .inline : .automatic)
        #endif
    }
}

struct ConnectorView: View {
    @Environment(AppModel.self) private var model
    let manifest: ConnectorManifest
    @State private var newShortcut = ""

    /// The changes the brain may propose for this source, each with its own approval choice.
    private var writeTools: [ToolDescriptor] {
        // Remembering a fact follows the learning switches in What Inglenook knows instead.
        ToolDescriptor.all.filter { $0.connector == manifest.id && $0.effect == .write && !$0.learns }
    }

    var body: some View {
        // Web search is switched on from its own screen, which names the company, wherever it is
        // opened from: its plain Off and Read picker would skip what that screen says.
        if manifest.id == .webSearch {
            WebSearchSettingsView()
        } else if manifest.id == .foodPhotos {
            // The same for food photos: its screen says what may go to Claude, and when.
            FoodPhotosView()
        } else if manifest.id == .fridgePhotos {
            FridgePhotosView()
        } else if manifest.id == .newStickers {
            NewStickersView()
        } else if manifest.id == .productPictures {
            ProductPicturesView()
        } else if manifest.id == .placeSorting {
            PlaceSortingView(places: [], payments: []) { _ in }
        } else if manifest.id == .companyLogos {
            CompanyLogosView()
        } else if manifest.id == .placeLogos {
            PlaceLogosView(places: [], payments: [])
        } else if manifest.id == .news {
            NewsHeadlinesView()
        } else if manifest.id == .tflStatus || manifest.id == .nationalRail {
            WaySourceView(id: manifest.id)
        } else if manifest.id == .watch {
            WatchSettingsView()
        } else if manifest.id == .homeLink || manifest.id == .homeControl {
            HomeLinkView()
        } else if manifest.id == .homeAbilities {
            // With no home linked there is nothing to ask, so its screen starts with linking one.
            if model.vault.homeLink == nil { HomeLinkView() } else { HomeAbilitiesView() }
        } else {
            standard
        }
    }

    // Several statements before the view: without @ViewBuilder the property has no single return.
    @ViewBuilder private var standard: some View {
        let grant = model.vault.policy.grant(for: manifest.id)
        // Gmail can't be switched on in a build with no Google client id, or twice at once.
        let ready = manifest.isSwitchable && (manifest.id != .gmail || (model.mailState != .notSetUp && !model.mail.signingIn))
        Form {
            Section {
                Picker("Inglenook may", selection: Binding(
                    get: { grant.access },
                    set: { access in
                        var next = grant
                        next.access = access
                        Task { await model.setGrant(next, for: manifest.id) }
                    })) {
                    ForEach(manifest.accessChoices, id: \.self) { Text(manifest.label(for: $0)).tag($0) }
                }
                // The value in the muted ink, so Off reads as a choice and not as switched off.
                .tint(Brand.inkMuted)
                .disabled(!ready)
            } footer: {
                FooterText(PrivacyLines.accessFooter(for: manifest))
            }
            .lookRows()

            // A source that only acts reads nothing, so there's nothing for a cloud brain to see, and
            // Travel times shows a brain nothing at all.
            if !manifest.actsOnly && manifest.ownKeyMaxCloudVisibility > .none {
                let lines = PrivacyLines.cloudPicker(for: manifest, visibility: grant.cloudVisibility)
                Section {
                    Picker("A cloud brain may see", selection: Binding(
                        get: { grant.cloudVisibility },
                        set: { visibility in
                            var next = grant
                            next.cloudVisibility = visibility
                            Task { await model.setGrant(next, for: manifest.id) }
                        })) {
                        ForEach(manifest.cloudVisibilityChoices, id: \.self) { Text(manifest.label(for: $0)).tag($0) }
                    }
                    .tint(Brand.inkMuted)
                    .disabled(!ready || grant.access == .off)
                    HowThisWorksLink("Which brains this covers", paragraphs: lines.paragraphs)
                } footer: {
                    FooterText(lines.footer)
                }
                .lookRows()
            }

            if grant.access == .readWrite && !writeTools.isEmpty {
                Section {
                    ForEach(writeTools) { tool in
                        Picker(tool.summary, selection: Binding(
                            get: { grant.approval(for: tool.id) },
                            set: { choice in
                                var next = grant
                                next.approvals[tool.id] = choice == .ask ? nil : choice
                                Task { await model.setGrant(next, for: manifest.id) }
                            })) {
                            // Deletes and anything that leaves the house always ask (rule 4).
                            ForEach(tool.mayRunWithoutAsking ? Approval.allCases : [.ask, .never], id: \.self) {
                                Text($0.label).tag($0)
                            }
                        }
                        .tint(Brand.inkMuted)
                    }
                    if writeTools.contains(where: { grant.approval(for: $0.id) == .allowAndTell }) {
                        Toggle("Cloud brains may too", isOn: Binding(
                            get: { grant.cloudMayAct },
                            set: { value in
                                var next = grant
                                next.cloudMayAct = value
                                Task { await model.setGrant(next, for: manifest.id) }
                            }))
                    }
                } header: {
                    SectionHeader("When the brain proposes a change")
                } footer: {
                    FooterText(manifest.actsOnly
                               ? "Anything that leaves the house always waits for you. After Confirm, it goes only when you tap Send."
                               : "Allow and tell me makes the change, then shows it in the conversation with Undo for 5 minutes. It applies to Apple's on-device brain unless you let cloud brains too. \(PrivacyLines.alwaysWaits)")
                }
                .lookRows()
            }

            Section {
                fact("Reads", manifest.reads)
                fact("Writes", manifest.writes)
                fact("Sends to", sendsTo)
            } header: {
                SectionHeader("What it does")
            }
            .lookRows()

            if manifest.id == .memory {
                Section {
                    FooterText("What Inglenook learns, and from where, is set in Settings, What Inglenook knows. You can see, change and delete every fact there.")
                }
                .lookRows()
            }

            if manifest.id == .profiles {
                Section {
                    NavigationLink("People and profiles") { PeopleView() }
                    HowThisWorksLink(paragraphs: [
                        "At Ages and interests, a cloud brain sees each person as a label such as Child B, 9, with their likes, dislikes, food, access needs and memberships, and every allergy, because a suggestion that ignores one is worse than none.",
                        "Names and notes go only to Claude, ChatGPT or Gemini on your own key, and only at Everything.",
                        "Answers still show names on this device.",
                        "With Read and write, the brain can propose adding to a profile, under the learning switches in What Inglenook knows."
                    ])
                } footer: {
                    FooterText("A cloud brain sees each person as a label such as Child B, 9, and every allergy. Names and notes go only at Everything, on your own key.")
                }
                .lookRows()
            }

            if manifest.id == .gmail { MailSourceSections() }

            if manifest.id == .health {
                HealthSourceSection()
            }

            if manifest.id == .healthSteps || manifest.id == .healthStanding {
                MovementSourceSection(isOn: grant.access > .off)
            }

            if manifest.id == .healthActivity || manifest.id == .healthWeight {
                HealthPlanSourceSection()
            }

            if manifest.id == .myBooks || manifest.id == .bookDetails {
                Section {
                    NavigationLink("My books") { BooksView() }
                } footer: {
                    FooterText(manifest.id == .myBooks ? "Every book is Only me to start with, and one that is never goes to a brain off this device, whatever is chosen here. A question about your books shows the AI some of them, at the level you chose, and the answer isn't kept with the conversation."
                               : "One book at a time, when you tap Look up its details. Every look-up is in the Sent log, without the title.")
                }
                .lookRows()
            }

            if manifest.id == .travel {
                Section {
                    NavigationLink("Travel settings") { TravelSettingsView() }
                } footer: {
                    FooterText("No brain sees anything of it. Directions works without it: it only hands a place to the maps app you tap.")
                }
                .lookRows()
            }

            if manifest.id == .weather {
                Section {
                    if let problem = model.weatherProblem { NoticeRow(problem, kind: .warning) }
                    AppleWeatherLink()
                } footer: {
                    FooterText("Shows on Home, the Board and its week, and answers your questions about the weather. Apple gets your area, to about a kilometre, once an hour at most while Inglenook is open, and any other place you ask about."
                               + (DockedBoardSettingsRow.isOffered ? " The Board as a screen has its own choice of how rough your area is." : ""))
                }
                .task(id: grant.access) { await model.syncWeather() }
                .lookRows()
            }

            if manifest.id == .capture {
                Section {
                    HowThisWorksLink(paragraphs: captureFacts)
                    HowThisWorksLink("Share with a shortcut", paragraphs: Self.captureShortcutSteps)
                } footer: {
                    FooterText("Once it's on, Capture is in the More menu on Home. It reads what you paste, pick or share, and each thing it finds waits for your tap.")
                }
                .lookRows()
                #if os(iOS)
                if grant.access > .off { QuietInboxSection() }
                #endif
            }

            if manifest.id == .shortcuts && grant.access > .off {
                shortcutList
            }

            if manifest.id == .photos && grant.access > .off {
                Section {
                    NavigationLink("Clean up") { PhotoCleanupView() }
                    NavigationLink("Find") { PhotoFindView() }
                } footer: {
                    FooterText("Clean up finds old screenshots, extra burst shots, near-duplicates and blurry shots. Find looks photos up by date, type, things in them and words. You choose what goes.")
                }
                .lookRows()
            }

            if (manifest.id == .calendar || manifest.id == .reminders) && grant.access > .off {
                Section {
                    NavigationLink("Shared outside the family") { SharedWithOthersView(lists: manifest.id == .reminders) }
                } footer: {
                    FooterText(manifest.id == .reminders
                               ? "iOS doesn't tell Inglenook which lists you share. Mark any that people outside the family add to, and the brain will ask before acting on what's in them."
                               : "Invitations and subscribed calendars are treated this way already. Mark any other calendar that people outside the family add to.")
                }
                .lookRows()
                if manifest.id == .calendar {
                    HiddenCalendarsSection()
                }
                Section {
                    NavigationLink("Tidy") { TidyView() }
                } footer: {
                    FooterText("Duplicate events, unused calendars, reminders ticked off over a year ago and empty lists. You choose what goes.")
                }
                .lookRows()
            }

        }
        .pushedTitle(manifest.name)
        .lookPage()
    }

    /// One line of What it does: a small muted label over its sentence, both from the leading edge.
    private func fact(_ label: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(.footnote)
                .foregroundStyle(Brand.inkMuted)
            Text(text)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    /// Capture's privacy facts in full, behind How this works: what is read, kept and sent.
    private var captureFacts: [String] {
        var facts = [
            "When it's on, Capture is in the More menu on Home. Paste text, choose a photo or drop something on it, and Inglenook proposes the events and reminders it finds.",
            "Each waits for your tap, and adding them needs Calendars or Reminders set to Read and write.",
            "With Apple's on-device brain as your brain, it reads each capture too, on this device.",
            "A cloud brain sees a capture only if you allow it under A cloud brain may see, and only after you tap Ask on the Capture sheet and see what goes."
        ]
        #if os(iOS)
        facts += [
            "With Capture on, Inglenook appears in the share sheet. In Photos, Safari, Messages or any app, share and choose Inglenook.",
            "It reads the text on this device, drops any picture and seals the text so only Inglenook can open it.",
            "Once you unlock Inglenook, Capture shows what it found, and the sealed copy is deleted. Anything not read within 24 hours is deleted unread, and at most 10 can wait. Links are never opened.",
            "The Save for Inglenook action in Shortcuts keeps text or a link without opening the app, sealed the same way, for up to 3 days.",
            "Turning Capture off deletes anything waiting there, and its key."
        ]
        #endif
        return facts
    }

    /// Sharing through a shortcut of the user's own, step by step.
    private static var captureShortcutSteps: [String] {
        #if os(macOS)
        let second = "2. Open the shortcut's details, turn on Use as Quick Action, then Share Menu. Let it receive images, PDFs and text."
        #else
        let second = "2. Open the shortcut's details and turn on Show in Share Sheet. Let it receive images, PDFs and text."
        #endif
        return [
            "1. In Shortcuts, make a new shortcut and add the action Read this in Inglenook.",
            second,
            "3. Check that the action's File is set to Shortcut Input.",
            "Then, in Photos, Safari or Files, share and choose your shortcut. Inglenook opens, and once you unlock it, Capture shows what it found. Nothing is read before you unlock, and nothing is kept."
        ]
    }

    /// Chosen from the grant and the brains in use, so it never says "stays on this device" of a
    /// source a cloud brain is sent (rule 8).
    private var sendsTo: String {
        PrivacyLines.sendsTo(manifest, policy: model.vault.policy, brains: model.vault.brainsInUse.map(\.kind))
    }

    /// The Shortcuts Inglenook may open, by name. Data, never code (rule 5).
    private var shortcutList: some View {
        let names = model.vault.policy.allowedShortcuts
        return Section {
            ForEach(names, id: \.self) { name in
                HStack {
                    Text(name)
                    #if os(macOS)
                    Spacer()
                    Button(role: .destructive) {
                        setShortcuts(names.filter { $0 != name })
                    } label: {
                        Label("Remove \(name)", systemImage: "minus.circle")
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    #endif
                }
            }
            .onDelete { offsets in
                var next = names
                next.remove(atOffsets: offsets)
                setShortcuts(next)
            }
            AddRow("Name, as in the Shortcuts app", text: $newShortcut, addLabel: "Add Shortcut", add: addShortcut)
                .plainInput()
        } header: {
            SectionHeader("Shortcuts it may open")
        } footer: {
            FooterText("Inglenook opens only these, by name, and tells the brain only these names. Spell each one as it is in the Shortcuts app.")
        }
        .lookRows()
    }

    private func addShortcut() {
        let name = newShortcut.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        setShortcuts(model.vault.policy.allowedShortcuts + [name])
        newShortcut = ""
    }

    private func setShortcuts(_ names: [String]) {
        model.update { $0.policy.setAllowedShortcuts(names) }
    }
}

/// Settings, Calendars, Hidden in Inglenook: subscribed calendars that hold the same events as
/// another, which Inglenook shows through that one. Each can be shown again, and then stays shown.
/// Only the choice is kept, in the vault; the titles are read live (rule 6).
struct HiddenCalendarsSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let rows = model.hiddenCalendarRows
        if !rows.isEmpty {
            Section {
                ForEach(rows) { row in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(row.title)
                        Text("Same events as \(row.keptTitle)").font(.footnote).foregroundStyle(Brand.inkMuted)
                        Button("Show again") { Task { await model.showCalendarAgain(row.id) } }
                            .buttonStyle(.borderless)
                            .accessibilityHint("Shows its events in Inglenook again")
                    }
                    .padding(.vertical, 2)
                }
            } header: {
                SectionHeader("Hidden in Inglenook")
            } footer: {
                FooterText("They stay in Calendar as they are, and any event the calendar used in their place lacks still shows here.")
            }
            .lookRows()
        }
    }
}

/// The calendars or reminder lists people outside the family add to. iOS has no way to tell an
/// app which are shared, so the user marks them. What is in a marked one counts as someone
/// else's words: when the brain is shown any of it, every change it proposes waits for a tap.
struct SharedWithOthersView: View {
    @Environment(AppModel.self) private var model
    /// Reminder lists, or calendars.
    let lists: Bool

    var body: some View {
        let all = model.sources.calendars().filter { $0.title.hasSuffix(" (reminders)") == lists }
        Form {
            if all.isEmpty {
                Text(lists ? "There are no reminder lists to show." : "There are no calendars to show.")
            }
            Section {
                ForEach(all) { item in
                    Toggle(isOn: Binding(
                        get: { model.vault.sharedWithOthers.contains(item.id) },
                        set: { on in
                            model.update { vault in
                                if on { vault.sharedWithOthers.insert(item.id) } else { vault.sharedWithOthers.remove(item.id) }
                            }
                        })) {
                        VStack(alignment: .leading) {
                            Text(item.title)
                            Text(item.account).font(.footnote).foregroundStyle(Brand.inkMuted)
                        }
                    }
                }
            } footer: {
                FooterText("Turn on each one that someone outside your family can add to. Inglenook still reads it. When the brain is shown anything from it, each change the brain proposes waits for your Confirm, whatever you chose under Allow and tell me.")
            }
            .lookRows()
        }
        .pushedTitle("Shared outside the family")
        .lookPage()
    }
}

struct PeopleView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let calendars = model.sources.calendars()
        Form {
            Section {
                if calendars.isEmpty {
                    NoticeRow("Turn on Calendars or Reminders in Settings, Connections first.")
                }
                ForEach(calendars) { calendar in
                    TextField(calendar.title, text: Binding(
                        get: { model.vault.personTags[calendar.id] ?? "" },
                        set: { name in
                            model.update { vault in
                                let trimmed = name.trimmingCharacters(in: .whitespaces)
                                vault.personTags[calendar.id] = trimmed.isEmpty ? nil : trimmed
                            }
                        // Upright, so a long calendar name's prompt wraps at large text instead of
                        // being cut off (the iPad mini audit, 22 Dec 2026).
                        }), prompt: Text("Who is \(calendar.title) for?"), axis: .vertical)
                }
            } header: {
                SectionHeader("Calendars and lists")
            } footer: {
                TipText("Type a family member's name next to each calendar or list. Clashes and briefings use these names.")
            }
            .lookRows()

            OwnerSection()
            ProfilesSection()
            DaysOutSection()

            Section {
                NavigationLink {
                    OnlyMeView()
                } label: {
                    ValueRow("Only me", value: "\(model.vault.onlyMe.calendars.count + model.vault.onlyMe.marks.count)")
                }
                NavigationLink {
                    VisitorsView()
                } label: {
                    ValueRow("People who visit", value: "\(model.vault.visitors.people.count)")
                }
                NavigationLink {
                    GiftsView()
                } label: {
                    ValueRow("Gift ideas, only for you", value: "\(model.vault.gifts.ideas.count)")
                }
                WishListsLink()
                NavigationLink { BooksView() } label: {
                    ValueRow("My books", value: !model.vault.booksAreYours || !model.booksOpen ? "Off" : "\(model.vault.books.books.count)")
                }
                NavigationLink {
                    StarsSettingsView()
                } label: {
                    ValueRow("Chore stars", value: model.vault.stars.on ? "On" : "Off")
                }
                NavigationLink {
                    AimsView()
                } label: {
                    ValueRow("Family aims", value: "\(model.vault.aims.aims.count)")
                }
                if model.mayKeepFirsts {
                    NavigationLink("Firsts and questions") { FirstsView() }
                    NavigationLink("Stories") { StoriesView() }
                    NavigationLink { NextWeekSettingsView() } label: { ValueRow("One question a week", value: model.vault.nextWeek.isOn ? "On" : "Off") }
                }
            }
            .lookRows()
        }
        .navigationTitle("People")
        // Names feed the briefing, so bring the widget and notifications up to date.
        .onDisappear { Task { await model.refresh() } }
        .lookPage()
    }
}

/// What may show outside Inglenook's lock, and when the morning notification arrives.
struct BriefingSettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL

    /// What to say to Siri, and what each phrase does.
    private static let siriPhrases: [(phrase: String, does: String)] = [
        ("What's on today in Inglenook", "Reads the briefing at the level above."),
        ("Add a family event in Inglenook", "Opens Inglenook, which works the event out and asks you to confirm it."),
        ("What's left to do in Inglenook", "Reads what's due today and overdue, at the level above, when Reminders are on."),
        ("Add a chore in Inglenook", "Opens To do with the chore filled in, for you to check and add.")
    ]

    var body: some View {
        let briefing = model.vault.briefing
        Form {
            Section {
                Picker("Show", selection: Binding(
                    get: { briefing.level },
                    set: { level in Task { await model.setBriefing(level: level, hour: briefing.hour, minute: briefing.minute) } }
                )) {
                    ForEach(BriefingLevel.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                if briefing.level != .off {
                    DatePicker("Morning notification", selection: Binding(
                        get: { Calendar.current.date(bySettingHour: briefing.hour, minute: briefing.minute, second: 0, of: Date()) ?? Date() },
                        set: { date in
                            let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                            Task { await model.setBriefing(level: briefing.level, hour: parts.hour ?? 7, minute: parts.minute ?? 0) }
                        }
                    ), displayedComponents: .hourAndMinute)
                }
                if model.notificationsDenied {
                    Label("Notifications are off for Inglenook in the Settings app, so there's no morning notification. The widget and Siri still work.",
                          systemImage: "bell.slash")
                    #if os(iOS)
                    // A link the user taps: it opens Inglenook's page in the Settings app and sends nothing (rule 1).
                    Button("Open Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                    #endif
                }
            } footer: {
                FooterText(([explanation(for: briefing.level)]
                            + (briefing.level == .off ? [] : [showPreviews?.line, ShowPreviews.widgetsLine].compactMap { $0 }))
                           .joined(separator: " "))
            }
            .lookRows()

            Section {
                ForEach(NudgeKind.allCases, id: \.self) { kind in
                    Toggle(kind.label, isOn: Binding(
                        get: { model.vault.nudges.isOn(kind) },
                        set: { on in Task { await model.setNudge(kind, on: on) } }
                    ))
                }
                HowThisWorksLink("How nudges work", paragraphs: Self.nudgeFacts + [nudgeLevel(briefing.level)])
            } header: {
                SectionHeader("Nudges")
            } footer: {
                FooterText("Each nudge comes once, at the morning notification time. " + nudgeLevel(briefing.level))
            }
            .lookRows()

            Section {
                NavigationLink { EveningsView() } label: {
                    ValueRow("Mornings and evenings", value: "Quiet from \(CheckInText.clock(model.vault.daysThatMatter.evening.quietFrom))")
                }
            }
            .lookRows()

            if model.vault.policy.grant(for: .calendar).access < .read {
                Section {
                    Text("Calendars are off in Settings, Connections, so there's nothing to brief on yet.")
                    SourceSettingsLink(id: .calendar) { Text("Open Calendars") }
                }
                .lookRows()
            } else if let preview = model.briefingPreview {
                Section {
                    Text(preview.title).font(.headline)
                    ForEach(Array(preview.lines.enumerated()), id: \.offset) { _, line in
                        Text(line)
                    }
                } header: {
                    SectionHeader("Today's briefing")
                }
                .lookRows()
            }

            Section {
                ForEach(Self.siriPhrases, id: \.phrase) { item in
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\u{201C}\(item.phrase)\u{201D}")
                        Text(item.does)
                            .font(.footnote)
                            .foregroundStyle(Brand.inkMuted)
                    }
                    .accessibilityElement(children: .combine)
                }
            } header: {
                SectionHeader("Siri")
            }
            .lookRows()

            #if os(iOS)
            Section {
                NavigationLink("Where to put Inglenook") { OutsidePlacesView() }
            } footer: {
                FooterText("Buttons for Control Centre, the Lock Screen and the Action button, and the widgets.")
            }
            .lookRows()
            #endif
        }
        .navigationTitle("Briefing")
        // iOS's Show Previews for Inglenook, read each time the screen opens, since it is changed in
        // the Settings app. Notifications follow it, so this screen says what it is set to.
        .task { showPreviews = await Self.readShowPreviews() }
        .lookPage()
    }

    @State private var showPreviews: ShowPreviews?

    private static func readShowPreviews() async -> ShowPreviews? {
        switch await UNUserNotificationCenter.current().notificationSettings().showPreviewsSetting {
        case .always: .always
        case .whenAuthenticated: .whenUnlocked
        case .never: .never
        @unknown default: nil
        }
    }

    /// What sets a nudge off and when it comes, in full, behind How nudges work.
    private static let nudgeFacts = [
        "A clash that wasn't there before, chores past their date, or a birthday in the next 3 days with nothing else planned.",
        "Each comes once, at the morning notification time, and is worked out when you open Inglenook.",
        "Time to leave comes 10 minutes before the leave-by time for an event with a place, and needs leave-by times on in Settings, Travel.",
        "Bills and renewals come when each one's notice starts, such as 3 days before a bill or 30 before an MOT. They never say an amount."
    ]

    /// How much a nudge says, which follows the briefing level.
    private func nudgeLevel(_ level: BriefingLevel) -> String {
        switch level {
        case .off: "With Show set to Off, no nudge is sent."
        case .summary: "At counts only, no titles or names."
        case .details: "With titles and names, as in the briefing."
        }
    }

    private func explanation(for level: BriefingLevel) -> String {
        switch level {
        case .off:
            return "Off: no briefing, and the widget and Siri show nothing. \(PrivacyLines.briefingOff)"
        case .summary:
            return "Counts only, such as \u{201C}3 events, 1 clash\u{201D}. No titles or names are kept or shown outside the lock."
        case .details:
            return "Titles, times and names show in the notification and on the widget, and Siri reads them out, without unlocking Inglenook. iOS holds the next 7 mornings' notifications until they're due. Your iPhone's own lock still applies."
        }
    }
}

/// Settings, What Inglenook knows (rule 6): every fact it keeps, with where it came from, to edit
/// or delete, and a learning switch for each source. Calendar, reminder, email and photo contents
/// are never copied in: only the fact.
struct KnowsView: View {
    @Environment(AppModel.self) private var model
    @State private var newFact = ""

    var body: some View {
        let memory = model.vault.policy.grant(for: .memory)
        Form {
            Section {
                // The example is in the footer: in the field it was cut short at the default size.
                AddRow("Add a fact", text: $newFact, addLabel: "Remember") {
                    let text = newFact.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !text.isEmpty else { return }
                    model.update { $0.memory.append(MemoryItem(text: text, origin: .user)) }
                    newFact = ""
                }
            } footer: {
                FooterText("Such as who drives on Tuesdays.")
            }
            .lookRows()

            Section {
                if model.vault.memory.isEmpty {
                    Text("Nothing yet")
                        .foregroundStyle(Brand.inkMuted)
                }
                if model.vault.policy.grant(for: .memory).access < .read {
                    SourceSettingsLink(id: .memory) { Text("Open Memory") }
                }
                ForEach(model.vault.memory) { item in
                    NavigationLink {
                        FactEditor(item: item)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.text)
                            Text("\(item.provenance). \(item.createdAt.formatted(date: .abbreviated, time: .omitted))")
                                .font(.footnote)
                                .foregroundStyle(Brand.inkMuted)
                        }
                    }
                }
                .onDelete { offsets in
                    model.update { $0.memory.remove(atOffsets: offsets) }
                }
            } header: {
                SectionHeader("Facts")
            } footer: {
                FooterText(memory.access >= .read
                    ? "Tap a fact to change or delete it. Brains see these as far as Memory allows in Settings, Connections."
                    : "Memory is off in Settings, Connections, so no brain sees these and none can add to them.")
            }
            .lookRows()

            CheckInsKnownSection()
            KnowsProfilesSections()
            VisitorsKnownSection()
            HouseKnownSection()
            DaysKnownSection()
            PlaceWordsKnownSection()
            CostsKnownSection()
            FamilyAIKeyKnownSection()
            SizesKnownSection()
            EventOwnersKnownSection()
            BillsKnownSection()
            MoneyMonthsKnownSection()
            SpentKnownSection()
            CompanyLogosKnownSection()
            MovementKnownSection()
            HomeLayoutKnownSection()
            WhatIUseKnownSection()
            FoodPhotosKnownSection()
            MailKnownSection()
            EmailWatchKnownSection()
            MorningExtrasKnownSection()
            HealthPlanKnownSection()
            StickersKnownSection()
            WishesKnownSection()
            HomeLinkKnownSection()
            HomeAbilitiesKnownSections()
            AimsKnownSection()
            StepsKnownSection()
            FirstsKnownSection()
            StoriesKnownSection()
            JustMeAsideKnownSection()
            NextWeekKnownSection()
            BooksKnownSection()
            WaysKnownSection()
            LeftBehindWishesSection()

            if model.vault.gifts != .empty || model.vault.collections != .empty {
                Section {
                    NavigationLink { GiftsView() } label: { ValueRow("Gift ideas", value: "\(model.vault.gifts.ideas.count)") }
                    ForEach(model.vault.collections.collections) { collection in
                        NavigationLink { CollectionView(collectionID: collection.id) } label: {
                            ValueRow("\(collection.owner): \(collection.name)", value: "\(collection.items.count)")
                        }
                    }
                } header: {
                    SectionHeader("Gifts and collections")
                } footer: {
                    FooterText("What you typed, scanned or read from a catalogue, with the last prices seen and what you said a name means. No AI sees these, except the names and numbers in a collection when you tap Fix or Find pictures on its page. What you've bought is yours alone.")
                }
                .lookRows()
            }

            if model.vault.outings != .empty {
                Section {
                    NavigationLink { OutingHistoryView() } label: {
                        ValueRow("Days out", value: "\(model.vault.outings.outings.count)")
                    }
                    if model.craftBook != CraftBook() { NavigationLink("Things to make") { CraftsView() } }
                } footer: {
                    FooterText("Where you went, who went and how each person liked it, what you take, and ideas you passed over. No AI sees these. Things to make tells one the materials, an age band, the time and the mess, and only when you tap Ask.")
                }
                .lookRows()
            }

            // Where you were when Inglenook locked, waiting to be put back (Michael's decision, 23 Dec 2026).
            if let kept = model.vault.keptPlace {
                Section {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(kept.listings, id: \.self) { Text($0) }
                        Text("Kept \(kept.savedAt.formatted(Date.FormatStyle(date: .abbreviated).hour().minute()))")
                            .font(.footnote)
                            .foregroundStyle(Brand.inkMuted)
                    }
                    Button("Clear", role: .destructive) { model.forgetKeptPlace() }
                } header: {
                    SectionHeader("Where you were")
                } footer: {
                    FooterText("Kept when Inglenook locked, to put back when you can carry on, such as when Photos is on again. Photo ids and ticks, never the pictures, and anything you had typed. Thrown away a day after it was kept.")
                }
                .lookRows()
            }

            AwayKnownSection()

            // The conversation in Ask and the changes waiting for a tap, kept across a lock for as long
            // as Settings says (Michael's decision, 24 Dec 2026).
            if let thread = model.vault.keptThread {
                Section {
                    VStack(alignment: .leading, spacing: 2) {
                        // Kept with labels in place of names; shown with the names.
                        ForEach(thread.named().listings, id: \.self) { Text($0) }
                        Text("Last used \(thread.touchedAt.formatted(Date.FormatStyle(date: .abbreviated).hour().minute()))")
                            .font(.footnote)
                            .foregroundStyle(Brand.inkMuted)
                    }
                    Button("Clear", role: .destructive) { model.forgetKeptThread() }
                } header: {
                    Text("Conversation")
                } footer: {
                    FooterText("Kept when Inglenook locked, for \(model.vault.app.keepConversations.label.lowercased()) after its last message, so it is as you left it. Replies can quote your calendar and reminders. Clear deletes the conversation and the changes waiting for your tap. Answers with your Health figures in them are never kept. Change how long in Settings, Keep conversations for.")
                }
                .lookRows()
            }

            if !model.vault.conversations.isEmpty {
                Section {
                    NavigationLink { PastConversationsView() } label: {
                        ValueRow("Past conversations", value: String(model.vault.conversations.listed.count))
                    }
                    let learned = model.vault.conversations.tidying.learned
                    ForEach(learned, id: \.self) { Text("Clears away by itself: \($0.label.prefix(1).lowercased() + $0.label.dropFirst())") }
                } footer: {
                    FooterText("Open or delete any of them there. Tidying counts what you agree to clear away, and never looks at what was said.")
                }
                .lookRows()
            }
            FamilyChatsKnownSection()

            Section {
                NavigationLink {
                    RecipesView()
                } label: {
                    ValueRow("Recipes", value: RecipesView.count(model.meals.recipes.count))
                }
                NavigationLink { FavouritesView() } label: { ValueRow("Favourite dinners", value: FavouritesView.count(model.meals.favourites.count)) }
                UsualBuysLink()
            } header: {
                SectionHeader("Meals")
            } footer: {
                FooterText("Recipes and favourites you added, and what you usually buy. Tap to change or delete them.")
            }
            .lookRows()
            PantryKnownSection()

            FamilySettingsLinkSection()

            Section {
                // Check-ins learn only with Learning what works on in Extra support; otherwise the switch is absent.
                ForEach(LearningSource.allCases.filter { ($0 != .checkIns || model.extraSupport.has(.learning)) && ($0 != .books || model.booksOpen) }, id: \.self) { source in
                    Picker(source.name, selection: Binding(
                        get: { model.vault.policy.learning.mode(for: source) },
                        set: { mode in model.update { $0.policy.learning.set(mode, for: source) } }
                    )) {
                        ForEach(source.modes, id: \.self) { Text($0.label).tag($0) }
                    }
                }
                if model.vault.policy.learning.mode(for: .ask) == .learnAndShow {
                    Toggle("Cloud brains may learn without asking", isOn: Binding(
                        get: { memory.cloudMayAct },
                        set: { value in model.setCloudMayLearn(value) }))
                }
                HowThisWorksLink("How learning works", paragraphs: [
                    "Ask me puts each new fact under Waiting for you. Learn and show me saves it, then shows it in the conversation with Undo.",
                    "Only your own questions can learn without asking, and only with Apple's on-device brain unless you let cloud brains too.",
                    "Learning keeps the fact, never the event, email or photo it came from.",
                    "Facts need Memory, and profiles need Profiles, set to Read and write in Settings, Connections."
                ] + (model.extraSupport.has(.learning)
                    ? ["Check-ins at Ask me counts patterns in their history and offers changes for you to choose. Off stops the counting and the offers; the history itself is kept."]
                    : []))
            } header: {
                SectionHeader("Learning from")
            } footer: {
                FooterText("Ask me puts each new fact under Waiting for you. Learning keeps the fact, never the event, email or photo it came from.")
            }
            .lookRows()
        }
        .pushedTitle("What Inglenook knows")
        .lookPage()
    }
}

/// What Inglenook knows, Who events are for: each choice made on an event's screen, with the
/// event's title read live, to change or delete (rule 6). Only the event's id and the person are kept.
struct EventOwnersKnownSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let rows = model.eventOwnerRows
        if !rows.isEmpty {
            Section {
                ForEach(rows) { row in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(row.title)
                        Text(row.scope).font(.footnote).foregroundStyle(Brand.inkMuted)
                        Picker("For", selection: Binding(
                            get: { row.profile },
                            set: { model.changeEventOwner(row.id, to: $0) })) {
                            ForEach(model.vault.profiles.people) { Text($0.name).tag($0.id) }
                        }
                        Button("Delete", role: .destructive) { model.removeEventOwner(row.id) }
                            .buttonStyle(.borderless)
                            .accessibilityHint("The event is for no one in particular again")
                    }
                    .padding(.vertical, 2)
                }
            } header: {
                SectionHeader("Who events are for")
            } footer: {
                FooterText("Chosen on an event's screen when its calendar is no one's. Inglenook keeps the event's id and the person, nothing else of the event, and deletes the choice with the event, or a week after it goes from the calendar.")
            }
            .lookRows()
        }
    }
}

/// Changes or deletes one fact. Saving a learned fact's new words marks it as edited by you.
struct FactEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let item: MemoryItem
    @State private var text: String
    @State private var confirmingDiscard = false

    init(item: MemoryItem) {
        self.item = item
        _text = State(initialValue: item.text)
    }

    /// New words not yet saved, which Back or Cancel would throw away.
    private var changed: Bool { text != item.text }

    var body: some View {
        Form {
            Section {
                TextField("Fact", text: $text, axis: .vertical)
            } footer: {
                FooterText("\(item.provenance). \(item.createdAt.formatted(date: .long, time: .omitted)).")
            }
            .lookRows()
            Section {
                Button("Delete", role: .destructive) {
                    model.update { $0.memory.removeAll { $0.id == item.id } }
                    dismiss()
                }
            }
            .lookRows()
        }
        .lookPage()
        .navigationTitle("Fact")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        // Back would drop what was typed without a word, so once something differs it is Cancel,
        // as on the recipe form.
        .navigationBarBackButtonHidden(changed)
        .toolbar {
            if changed {
                ToolbarItem(placement: .cancellationAction) {
                    DiscardingCancelButton(hasChanges: changed, isAsking: $confirmingDiscard) { dismiss() }
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save", action: save)
                    .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !changed)
            }
        }
        .asksBeforeDiscarding(changed, isAsking: $confirmingDiscard) { dismiss() }
    }

    private func save() {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return }
        model.update { vault in
            guard let index = vault.memory.firstIndex(where: { $0.id == item.id }) else { return }
            vault.memory[index].text = words
            if vault.memory[index].origin == .brain { vault.memory[index].edited = true }
        }
        dismiss()
    }
}

struct LedgerView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var confirmClear = false

    var body: some View {
        let ledger = SendLog.shown(model.vault.ledger, moneyLocked: model.moneyIsLocked)
        List {
            if ledger.isEmpty {
                EmptyState(title: "Nothing sent", systemImage: "checkmark.shield",
                           message: model.vault.ledgerClearedAt == nil ? "Inglenook hasn't sent anything off this device."
                               : SendLog.emptyText(clearedAt: model.vault.ledgerClearedAt))
            } else {
                // The log in one sentence, worked out from the rows below, and when it was last cleared.
                Section {
                    Text(LedgerSummary.recent(ledger, now: Date()).text)
                    if let cleared = SendLog.clearedText(model.vault.ledgerClearedAt) {
                        Text(cleared).foregroundStyle(Brand.inkMuted)
                    }
                }
                .lookRows()
            }
            ForEach(LedgerSummary.byDay(ledger, calendar: .current)) { day in
                Section(day.day.formatted(.dateTime.weekday(.wide).day().month(.wide))) {
                    ForEach(day.records) { record in
                        VStack(alignment: .leading, spacing: 4) {
                            // Kept whole at the accessibility sizes: a host is never hyphenated.
                            Text(typeSize.isAccessibilitySize ? record.host.addressesKeptWhole : record.host).font(.headline)
                                .accessibilityLabel(record.host)
                            // MapKit and the Mac connector don't count bytes, so none is claimed.
                            Text(record.bytesSent > 0 ? "\(record.purpose), \(record.bytesSent) bytes" : record.purpose)
                            Text(record.sources.isEmpty ? "No sources shared" : "Shared: " + record.sources.map { ConnectorManifest.manifest(for: $0).name }.joined(separator: ", "))
                                .font(.footnote)
                                .foregroundStyle(Brand.inkMuted)
                            // Written before it went, then how it ended.
                            Text(SendLog.outcomeText(record)).font(.footnote)
                            // A day's sends on one line: how many, and the first and the last.
                            if let times = SendLog.timesText(record, time: { $0.formatted(.dateTime.hour().minute()) }) {
                                Text(times).font(.footnote)
                            }
                            // A web search, word for word, kept for 30 days.
                            ForEach(record.searches ?? [], id: \.self) { search in
                                Text("Searched: \u{201C}\(search)\u{201D}").font(.footnote)
                            }
                            if record.tallies == nil {
                                Text(record.date, format: .dateTime).font(.footnote).foregroundStyle(Brand.inkMuted)
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .lookRows()
            }
        }
        .navigationTitle("Sent log")
        .toolbar {
            if !ledger.isEmpty {
                Button("Clear") { confirmClear = true }
            }
        }
        // The log is the proof of what left this device, so clearing it takes a second tap.
        .confirmationDialog("Clear the Sent log?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Clear the log", role: .destructive) { model.update { $0.clearLedger() } }
        } message: {
            Text("The record of what left this device is deleted and can't be brought back. The log then says the day it was cleared. Nothing else changes.")
        }
        .lookPage()
    }
}

#if os(macOS)
/// Steps for adding Inglenook to Claude Desktop. The helper is built from the repository for now.
struct ConnectorHelpView: View {
    static let config = """
    {
      "mcpServers": {
        "inglenook": {
          "command": "/usr/local/bin/inglenook-mcp"
        }
      }
    }
    """

    var body: some View {
        Form {
            Section("1. Install the helper") {
                Text("In a copy of the Inglenook repository, run:")
                Text("swift build -c release --product inglenook-mcp\nsudo cp .build/release/inglenook-mcp /usr/local/bin/")
                    .font(.body.monospaced())
                    .textSelection(.enabled)
            }
            .lookRows()
            Section("2. Add it to Claude Desktop") {
                Text("In Claude Desktop, open Settings, Developer, Edit Config, and add:")
                Text(Self.config)
                    .font(.body.monospaced())
                    .textSelection(.enabled)
                Button("Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(Self.config, forType: .string)
                }
            }
            .lookRows()
            Section("3. Restart Claude Desktop") {
                Text("Keep Inglenook open and unlocked. The first time, macOS may ask whether Claude can use data from Inglenook: that's the helper reaching the connector inside Inglenook's sandbox.")
            }
            .lookRows()
        }
        .formStyle(.grouped)
        .pushedTitle("Connect Claude Desktop")
        .lookPage()
    }
}
#endif

/// Changes made under "Allow and tell me". Like the Sent log: what happened, never what it was about.
struct ActionLogView: View {
    @Environment(AppModel.self) private var model
    @State private var confirmClear = false

    var body: some View {
        List {
            if model.vault.actionLog.isEmpty {
                EmptyState(title: "Nothing yet", systemImage: "checkmark.circle",
                           message: "Every change the brain makes without asking is listed here. Choose which changes may run without asking in Settings, Connections.")
            }
            ForEach(model.vault.actionLog) { record in
                VStack(alignment: .leading, spacing: 4) {
                    Text(record.summary).font(.headline)
                    Text(record.undone ? "\(BrainKind.inSentence(record.by)). Undone" : BrainKind.inSentence(record.by))
                        .foregroundStyle(Brand.inkMuted)
                    Text(record.date, format: .dateTime).font(.footnote).foregroundStyle(Brand.inkMuted)
                }
                .accessibilityElement(children: .combine)
            }
            // What can never be on this list, whatever is chosen in Connections (rule 4). A row,
            // so it scrolls with the list and is never cut by the screen's edge.
            Section {
                FooterText(PrivacyLines.alwaysWaits)
            }
            .lookRows()
        }
        .pushedTitle("Done without asking")
        .toolbar {
            if !model.vault.actionLog.isEmpty {
                Button("Clear") { confirmClear = true }
            }
        }
        .confirmationDialog("Clear this list?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Clear the list", role: .destructive) { model.clearActionLog() }
        } message: {
            Text("The record of changes made without asking is deleted and can't be brought back. The changes themselves stay.")
        }
        .lookPage()
    }
}
