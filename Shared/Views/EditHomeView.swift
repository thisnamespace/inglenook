import InglenookCore
import SwiftUI

// Edit home (Michael, 29 Dec 2026: "let people configure their own Home Screen like apple does with
// widgets"): what is on home and in what order, for this device. `HomeLayout`, in InglenookCore, holds the
// rules. Opened by a touch and hold on any card, from home's More menu, and from What Inglenook knows.
// Every move has a button as well as a drag, so nothing needs a drag.

/// Edit home over home. On an iPhone it is half the screen to start with, so each change shows behind it.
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

/// The list: what is on home, to move or take off, and what isn't, to put back.
struct EditHomeView: View {
    @Environment(AppModel.self) private var model
    @State private var confirmingReset = false

    var body: some View {
        let layout = model.vault.homeLayout
        let now = Date()
        let holds = model.homeHolds(house: model.aroundTheHouse(now: now), now: now)
        let use = model.vault.whatIUse
        let drawn = layout.drawn(with: holds, using: use)
        // What isn't in use stays where it was in the order, and isn't listed. What was pinned always is.
        let unseen = Set(layout.shown.filter { !use.uses(anyOf: $0.areas) && !layout.isPinned($0) })
        let shown = layout.shown.filter { !unseen.contains($0) }
        let removed = layout.removed.filter { use.uses(anyOf: $0.areas) }
        let reasons = model.homeReasons(now: now)
        List {
            Section {
                ForEach(shown) { part in
                    EditHomeRow(part: part, place: shown.firstIndex(of: part) ?? 0, count: shown.count,
                                note: note(part, layout, isDrawn: drawn.contains(part), reason: reasons[part]), isPinned: layout.isPinned(part),
                                unseen: unseen)
                }
                .onMove { source, destination in
                    model.update { $0.homeLayout.move(fromOffsets: source, toOffset: destination, leaving: unseen) }
                }
                if shown.isEmpty { Text("Nothing but what always shows").foregroundStyle(Brand.inkMuted) }
            } header: {
                SectionHeader("On home")
            } footer: {
                FooterText("Home shows your day and two other things, whatever helps most just now. The rest wait under the line at its foot, in this order. Choose Always show from a part's menu to keep it in front, over today if you move it there. \(Self.dragging) to change the order, or use the menu on each.")
            }
            .lookRows()

            Section {
                ForEach(removed) { part in
                    Button {
                        model.update { $0.homeLayout.add(part, isEmpty: !holds.contains(part)) }
                        AccessibilityNotification.Announcement("\(part.title) is on home").post()
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "plus.circle.fill")
                                .font(.title3)
                                .foregroundStyle(Brand.tileInk)
                                .frame(minWidth: 44, minHeight: 44)
                                .accessibilityHidden(true)
                            Text(part.title)
                                .foregroundStyle(Color.primary)
                                .multilineTextAlignment(.leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Add \(part.title) to home")
                    .accessibilityIdentifier("edit-home-add-\(part.rawValue)")
                }
                if removed.isEmpty { Text("Everything is on home").foregroundStyle(Brand.inkMuted) }
            } header: {
                SectionHeader("More to add")
            } footer: {
                FooterText("Taken off home, each is still in Calendar or Family.")
            }
            .lookRows()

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
                .disabled(layout == .standard)
                .accessibilityHint("Puts home back as it started")
                .accessibilityIdentifier("edit-home-reset")
                .confirmationDialog("Put home back as it started?", isPresented: $confirmingReset, titleVisibility: .visible) {
                    Button("Reset", role: .destructive) { model.update { $0.homeLayout = .standard } }
                } message: {
                    Text("Every part goes back on, in the order it started. Nothing in them changes.")
                }
            } footer: {
                FooterText(HomeLayout.alwaysShown)
            }
            .lookRows()
        }
        // Room at the foot, so Reset and what always shows scroll clear of the tab bar, as on a child's stars.
        .contentMargins(.bottom, 32, for: .scrollContent)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .navigationTitle("Edit home")
        .lookPage()
    }

    /// A row is dragged by any part of it, so there are none of iOS's own handles, which have no name and are small
    /// to hit (30 Dec 2026). On an iPhone or iPad a drag starts with a hold, so a scroll never moves one.
    private static let dragging: String = {
        #if os(iOS)
        return "Touch and hold a row, then drag it,"
        #else
        return "Drag a row"
        #endif
    }()

    /// Whether a part is in front now and why, that it is kept there, or why there is nothing of it to see.
    private func note(_ part: HomePart, _ layout: HomeLayout, isDrawn: Bool, reason: String?) -> String? {
        if layout.isPinned(part) { return "Always on home" }
        return isDrawn ? reason : part.whenEmpty
    }
}

/// A part on home: a minus to take it off, its name, a menu that moves it, and a sign that it drags.
private struct EditHomeRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    let part: HomePart
    let place: Int
    let count: Int
    let note: String?
    let isPinned: Bool
    /// The parts on home that aren't in the list, which a move leaves alone.
    let unseen: Set<HomePart>

    var body: some View {
        // At the largest text sizes the menu goes under the name, so neither is squeezed.
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 8))
        HStack(alignment: typeSize.isAccessibilitySize ? .top : .center, spacing: 8) {
            Button(action: remove) {
                Image(systemName: "minus.circle.fill")
                    .font(.title3)
                    .foregroundStyle(Brand.danger)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Remove \(part.title) from home")
            .accessibilityIdentifier("edit-home-remove-\(part.rawValue)")
            layout {
                VStack(alignment: .leading, spacing: 2) {
                    Text(part.title).foregroundStyle(Color.primary)
                    if let note { Text(note).font(.footnote).foregroundStyle(Brand.inkMuted) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
                .accessibilityValue("\(place + 1) of \(count)")
                .accessibilityIdentifier("edit-home-row-\(part.rawValue)")
                .accessibilityActions { actions }
                Menu {
                    actions
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.title3)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Move or change \(part.title)")
                .accessibilityIdentifier("edit-home-menu-\(part.rawValue)")
            }
            Image(systemName: "line.3.horizontal")
                .foregroundStyle(Brand.inkMuted)
                .frame(minHeight: 44)
                .accessibilityHidden(true)
        }
    }

    @ViewBuilder private var actions: some View {
        if place > 0 {
            Button("Move up", systemImage: "arrow.up") { move(to: place - 1) }
            Button("Move to the top", systemImage: "arrow.up.to.line") { move(to: 0) }
        }
        if place < count - 1 {
            Button("Move down", systemImage: "arrow.down") { move(to: place + 1) }
        }
        if part.canBePinned {
            Button(isPinned ? "Show only when it helps" : "Always show", systemImage: isPinned ? "pin.slash" : "pin") {
                model.update { $0.homeLayout.pin(part, !isPinned) }
            }
        }
        Button("Remove from home", systemImage: "minus.circle", action: remove)
    }

    private func move(to new: Int) {
        model.update { $0.homeLayout.move(part, to: new, leaving: unseen) }
        AccessibilityNotification.Announcement("\(part.title), \(new + 1) of \(count)").post()
    }

    private func remove() {
        model.update { $0.homeLayout.hide(part) }
        AccessibilityNotification.Announcement("\(part.title) is off home").post()
    }
}

// MARK: On home itself

/// What a touch and hold on a card offers, as on the Home Screen of the phone. VoiceOver has it as actions.
private struct HomeCardMenu: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(HomeDoor.self) private var door
    /// Nil for what always shows.
    let part: HomePart?

    func body(content: Content) -> some View {
        content
            #if os(iOS)
            .contentShape(.contextMenuPreview, .rect(cornerRadius: 20))
            #endif
            .contextMenu {
                Button("Edit home", systemImage: "square.grid.2x2") {
                    door.removed = nil
                    door.sheet = .editHome
                }
                if let part {
                    if part.canBePinned {
                        let isKept = model.vault.homeLayout.isPinned(part)
                        Button(isKept ? "Show only when it helps" : "Always show", systemImage: isKept ? "pin.slash" : "pin") {
                            model.update { $0.homeLayout.pin(part, !isKept) }
                        }
                    }
                    Button("Remove from home", systemImage: "minus.circle") {
                        model.update { $0.homeLayout.hide(part) }
                        door.removed = part
                    }
                }
            }
    }
}

/// "Removed Meals from home", with Undo, which puts it back where it was.
private struct RemovedPartBanner: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(HomeDoor.self) private var door

    func body(content: Content) -> some View {
        // Put back another way, there is nothing left to undo.
        let removed = door.removed.flatMap { model.vault.homeLayout.isShown($0) ? nil : $0 }
        content.resultBanner(
            Binding(get: { removed.map { "Removed \($0.title) from home" } },
                    set: { new in if new == nil { door.removed = nil } }),
            undo: removed.map { part -> () -> Void in { model.update { $0.homeLayout.show(part) } } })
    }
}

extension View {
    /// A card's menu on home: Edit home, and Remove from home for a part that can go.
    func homeMenu(_ part: HomePart?) -> some View { modifier(HomeCardMenu(part: part)) }

    /// Shows the part just taken off by its own menu, with Undo.
    func undoesRemovedPart() -> some View { modifier(RemovedPartBanner()) }
}

// MARK: Settings

/// What Inglenook knows, Home: how it is arranged, once it has been changed (rule 6).
struct HomeLayoutKnownSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let layout = model.vault.homeLayout
        if layout != .standard {
            Section {
                ForEach(layout.listings, id: \.self) { Text($0) }
                NavigationLink("Edit home") { EditHomeView() }
                Button("Delete", role: .destructive) { model.update { $0.homeLayout = .standard } }
                    .accessibilityHint("Puts home back as it started")
            } header: {
                SectionHeader("Home")
            } footer: {
                FooterText("How you arranged home, on this device only.")
            }
            .lookRows()
        }
    }
}
