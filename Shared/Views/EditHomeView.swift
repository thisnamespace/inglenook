import InglenookCore
import SwiftUI

// What Home shows (Michael, 29 and 30 Dec 2026): more of a card, less of it, always there or never, for this device.
// `HomeLayout`, in InglenookCore, holds the choices. Opened by holding any card on Home, and from Settings. What Home
// learned by itself is listed under it, with the switch, and in What Inglenook knows (rule 6).

/// Over Home. On an iPhone it is half the screen to start with, so each change shows behind it.
struct EditHomeSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        NavigationStack {
            EditHomeView()
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                }
        }
        // At the largest text half the screen holds a row or two.
        .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.medium, .large])
        // A scroll moves the list, and not the sheet over what is being changed.
        .presentationContentInteraction(.scrolls)
        #if os(iOS)
        // Opaque: at half height iOS's glass let home's teal Talk bar and cards show through the rows,
        // and their words failed contrast (29 Dec 2026). Home still shows above the sheet.
        .presentationBackground { Color(uiColor: .systemGroupedBackground) }
        #endif
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 560)
        #endif
    }
}

/// Each kind of card, and what was chosen for it.
struct EditHomeView: View {
    @Environment(AppModel.self) private var model
    @State private var confirmingReset = false

    var body: some View {
        let layout = model.vault.homeLayout, use = model.vault.whatIUse
        let parts = HomePart.allCases.filter { use.uses(anyOf: $0.areas) || layout.choice(for: .part($0)) != nil }
        // A question or an offer is only listed once something was chosen for it, by holding it on Home.
        let asides = layout.all.filter { $0.homePart == nil }
        List {
            Section {
                ForEach(parts) { part in HomeChoiceRow(id: .part(part), note: part.usually, choices: part.choices) }
                ForEach(asides) { id in HomeChoiceRow(id: id, note: nil, choices: HomeChoice.allCases) }
            } footer: {
                FooterText("Home shows your day and up to three cards, whatever helps most just now. The rest wait under one line. You can also hold any card there to choose.")
            }
            .lookRows()

            HomeLearningSection(isWhole: false)

            Section {
                WhatIUseSettingsRow()
                NavigationLink { ExtraSupportView() } label: { ValueRow("Extra support", value: model.extraSupport.isOn ? "On" : "Off") }
                    .accessibilityIdentifier("edit-home-support")
            } footer: {
                FooterText("What you want a hand with. The rest is out of sight, here too. Extra support is more help with remembering and starting things.")
            }
            .lookRows()

            Section {
                Button { confirmingReset = true } label: {
                    Text("Reset")
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .disabled(layout.all.isEmpty)
                .accessibilityHint("Takes back every choice here")
                .accessibilityIdentifier("edit-home-reset")
                .alert("Take back every choice here?", isPresented: $confirmingReset) {
                    Button("Reset Home", role: .destructive) { model.update { $0.homeLayout = .standard } }
                    Button("Cancel", role: .cancel) {}
                }
            } footer: {
                FooterText(HomeLayout.alwaysShown)
            }
            .lookRows()
        }
        // Room at the foot, so Reset and what always shows scroll clear of the tab bar, as on a child's stars.
        .contentMargins(.bottom, 32, for: .scrollContent)
        .lookPage()
        .navigationTitle("What Home shows")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

/// A kind of card, when it shows, and a menu to choose from.
private struct HomeChoiceRow: View {
    @Environment(AppModel.self) private var model
    let id: HomeCardID
    let note: String?
    let choices: [HomeChoice]

    var body: some View {
        // One this card no longer offers, as an older version could leave it, reads as nothing chosen.
        Picker(selection: Binding(get: { model.vault.homeLayout.choice(for: id).flatMap { choices.contains($0) ? $0 : nil } },
                                  set: { choice in model.update { $0.homeLayout.choose(choice, for: id) } })) {
            Text("When it helps").tag(HomeChoice?.none)
            ForEach(choices) { Text($0.value).tag(HomeChoice?.some($0)) }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(id.title).foregroundStyle(Color.primary)
                if let note { Text(note).font(.footnote).foregroundStyle(Brand.inkMuted) }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityIdentifier("home-shows-\(id.id)")
    }
}

// MARK: What it learned

/// What Home learned from what is opened, each with Delete, and the switch. In What Inglenook knows the counts are
/// listed too, with Clear (rule 6).
struct HomeLearningSection: View {
    @Environment(AppModel.self) private var model
    /// In What Inglenook knows, where everything kept is listed.
    let isWhole: Bool

    var body: some View {
        let habits = model.vault.homeHabits
        Section {
            if !isWhole {
                // What Inglenook knows has every switch in one place.
                Picker("Learn from what I open", selection: Binding(
                    get: { model.homeLearning },
                    set: { mode in model.update { $0.policy.learning.set(mode, for: .home) } })) {
                    ForEach(LearningSource.home.modes, id: \.self) { Text($0.label).tag($0) }
                }
                .accessibilityIdentifier("home-learning")
            }
            ForEach(habits.learned) { one in
                VStack(alignment: .leading, spacing: 4) {
                    Text(one.words).fixedSize(horizontal: false, vertical: true)
                    Button("Delete", role: .destructive) { model.changeHomeHabits { $0.refuse(one, now: Date(), calendar: .current) } }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Delete: \(one.words)")
                }
            }
            if isWhole {
                ForEach(habits.listings, id: \.self) { Text($0).font(.subheadline).foregroundStyle(Brand.inkMuted) }
                Button("Clear what Home learned", role: .destructive) { model.update { $0.homeHabits = .empty } }
                    .accessibilityHint("Deletes every count and change")
                    .accessibilityIdentifier("home-habits-clear")
            }
        } header: {
            SectionHeader(isWhole ? "Home, from what you open" : "Getting better")
        } footer: {
            FooterText("Home counts which kinds of card you open, by weekday and time of day, and never what is in them. It changes one thing a week at most and says so.")
        }
        .lookRows()
    }
}

// MARK: Settings

/// What Inglenook knows, Home: what was chosen for it, and what it learned (rule 6).
struct HomeLayoutKnownSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let layout = model.vault.homeLayout
        if !layout.listings.isEmpty {
            Section {
                ForEach(layout.listings, id: \.self) { Text($0) }
                NavigationLink("What Home shows") { EditHomeView() }
                Button("Delete", role: .destructive) { model.update { $0.homeLayout = .standard } }
                    .accessibilityHint("Takes back every choice you made for Home")
            } header: {
                SectionHeader("Home")
            } footer: {
                FooterText("What you chose for Home, on this device only.")
            }
            .lookRows()
        }
        if !model.vault.homeHabits.isEmpty { HomeLearningSection(isWhole: true) }
    }
}
