import InglenookCore
import SwiftUI

// A child's stickers on their own screen, a grown-up's choices for them, and everything kept, to see and
// delete (rule 6). One child at a time: nothing here puts two side by side.

/// On a child's screen, under their stars: the path to the reward they are saving for, a sticker for any
/// chore done lately without one, and Start again once the reward is earned.
struct ChildStickersSection: View {
    @Environment(AppModel.self) private var model
    let person: String
    @State private var starting = false

    var body: some View {
        let stickers = model.vault.stickers
        if stickers.asks(person, stars: model.vault.stars) {
            let path = stickers.path(for: person, stars: model.vault.stars)
            let toChoose = model.stickersToChoose(for: person)
            Section {
                if let path {
                    StickerPathView(path: path)
                        .padding(.vertical, 4)
                } else {
                    NoticeRow("Save for a reward below, and each sticker is a step on the way to it.")
                }
                if !toChoose.isEmpty {
                    Button("Choose a sticker", systemImage: "face.smiling") { model.stickerDesk.open(toChoose) }
                }
                if let path, path.isEarned {
                    Button("Start again", systemImage: "arrow.counterclockwise") { starting = true }
                }
                NavigationLink("Theme and frame") { ChildStickersView(person: person) }
            } header: {
                SectionHeader("Stickers")
            }
            .lookRows()
            .confirmationDialog(path.map { "\(person) has had \($0.reward)?" } ?? "", isPresented: $starting, titleVisibility: .visible) {
                Button("Yes, start again") { Task { _ = await model.startStickersAgain(for: person) } }
            } message: {
                Text(message(path))
            }
        }
    }

    private func message(_ path: StickerPath?) -> String {
        guard let path else { return "" }
        let extra = path.extra == 0 ? "" : path.extra == 1 ? " 1 extra sticker carries over." : " \(path.extra) extra stickers carry over."
        return "A grown-up agrees with Face ID or the passcode. It goes under Traded with the stars it took, and can be undone there.\(extra)"
    }
}

/// One child's theme, their path and a preview of their frame.
struct ChildStickersView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    let person: String

    private var book: StarBook { model.vault.stars }

    var body: some View {
        let stickers = model.vault.stickers
        Form {
            Section {
                ChildFrameView(frame: ChildFrame.build(person, reminders: model.remindersForOthers, stars: book, stickers: stickers,
                                                       now: Date(), calendar: .current))
                    .listRowInsets(EdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 12))
            } header: {
                SectionHeader("Preview")
            } footer: {
                FooterText("How a small frame on the wall would look today. It is only drawn here, and nothing is sent to a frame.")
            }
            .lookRows()

            Section {
                let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
                layout {
                    ForEach(StickerTheme.allCases) { theme in
                        ThemeButton(theme: theme, isChosen: stickers.child(person).theme == theme) {
                            model.setStickers { $0.setTheme(theme, for: person, at: Date()) }
                        }
                    }
                }
                .padding(.vertical, 4)
            } header: {
                SectionHeader("Theme")
            }
            .lookRows()

            Section {
                let rewards = book.rewards(for: person)
                if rewards.isEmpty {
                    NoticeRow("No rewards yet. Add them in Settings, People, Chore stars.")
                } else {
                    Picker("Saving for", selection: Binding(
                        get: { rewards.first { book.isSaving(person, for: $0) }?.id },
                        set: { id in model.setStars { $0.save(person, for: rewards.first { $0.id == id }) } })) {
                        Text("Nothing").tag(StarReward.ID?.none)
                        ForEach(rewards) { Text($0.name).tag(StarReward.ID?.some($0.id)) }
                    }
                }
                if book.goal(for: person) != nil {
                    let needed = stickers.needed(for: person, stars: book)
                    Stepper(value: Binding(get: { needed }, set: { count in model.setStickers { $0.setNeeded(count, for: person, at: Date()) } }),
                            in: ChildStickers.fewest...ChildStickers.most) {
                        Text("\(needed) stickers")
                    }
                }
            } header: {
                SectionHeader("Reward")
            } footer: {
                FooterText("The same reward \(person)'s stars are for. Having it once uses both its stars and its stickers, so it isn't earned twice.")
            }
            .lookRows()

            Section {
                NavigationLink("Stickers chosen") { StickersKnownView(person: person) }
            }
            .lookRows()
        }
        .pushedTitle("\(Possessive.of(person)) stickers")
        .lookPage()
    }
}

/// A theme as its picture, so a child can choose without reading.
private struct ThemeButton: View {
    let theme: StickerTheme
    let isChosen: Bool
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            VStack(spacing: 6) {
                FrameScene(theme: theme)
                    .aspectRatio(5 / 3, contentMode: .fit)
                    .accessibilityHidden(true)
                    .clipShape(.rect(cornerRadius: 10))
                    .overlay {
                        RoundedRectangle(cornerRadius: 10)
                            .strokeBorder(isChosen ? Color.accentColor : Brand.inkMuted.opacity(0.4), lineWidth: isChosen ? 4 : 1)
                    }
                Label(theme.label, systemImage: isChosen ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(Color.primary)
                    .font(.subheadline)
            }
            .contentShape(.rect)
        }
        // Each is its own button in one row of the form.
        .buttonStyle(.borderless)
        // A button labelled with the theme's name. Made one element with its children ignored, the audit
        // read it as text and judged the picture's colours as the words' (29 Dec 2026).
        .accessibilityLabel(theme.label)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

/// In Settings, Chore stars: whose chores ask for a sticker, each child's choices, and new stickers.
struct StickersSettingsSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let stars = model.vault.stars, stickers = model.vault.stickers
        if !stars.people.isEmpty {
            Section {
                ForEach(stars.people.sorted(), id: \.self) { person in
                    Toggle("\(person) picks stickers", isOn: Binding(
                        get: { stickers.people.contains(person) },
                        set: { on in model.setStickers { $0.setAsks(on, for: person) } }))
                    if stickers.people.contains(person) {
                        NavigationLink("\(Possessive.of(person)) theme and frame") { ChildStickersView(person: person) }
                    }
                }
                NavigationLink {
                    NewStickersView()
                } label: {
                    ValueRow("New stickers", value: model.vault.newStickersOn ? "On" : "Off")
                }
            } header: {
                SectionHeader("Stickers")
            } footer: {
                FooterText("After you tick their chore, a sheet opens for them to pick a sticker. Tick several in a row and it waits until you stop. Not now puts it off. No AI sees which they pick.")
            }
            .lookRows()
        }
    }
}

/// In What Inglenook knows: a row for each child with stickers, and one for the stickers drawn for you.
struct StickersKnownSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let stickers = model.vault.stickers
        let children = Set(stickers.placements.map(\.person)).union(stickers.children.keys).union(stickers.picked.keys).sorted()
        if !children.isEmpty || !stickers.drawn.isEmpty {
            Section {
                ForEach(children, id: \.self) { person in
                    NavigationLink("\(Possessive.of(person)) stickers") { StickersKnownView(person: person) }
                }
                if !stickers.drawn.isEmpty {
                    NavigationLink { NewStickersView() } label: { ValueRow("Stickers drawn for you", value: "\(stickers.drawn.count)") }
                }
            } header: {
                SectionHeader("Stickers")
            } footer: {
                FooterText("The sticker on each chore, by the chore's id and the day, never its title. Also each child's theme and path to a reward. No AI sees these.")
            }
            .lookRows()
        }
    }
}

/// Every sticker one child chose, newest first, to change or delete.
struct StickersKnownView: View {
    @Environment(AppModel.self) private var model
    let person: String
    @State private var clearing = false

    var body: some View {
        let stickers = model.vault.stickers
        let chosen = stickers.placements(of: person)
        let picks = stickers.picks(of: person).sorted { ($0.value, $1.key) > ($1.value, $0.key) }
        List {
            if chosen.isEmpty {
                EmptyState(title: "No stickers yet", systemImage: "face.smiling", message: "One shows here for each chore \(person) picks a sticker for.")
            } else {
                Section {
                    ForEach(chosen) { placement in
                        HStack(spacing: 12) {
                            StickerPicture(name: placement.sticker).frame(width: 44, height: 44)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(title(of: placement))
                                Text(StarWords.day(placement.day)).font(.footnote).foregroundStyle(Brand.inkMuted)
                            }
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel([title(of: placement), spoken(placement.sticker), StarWords.day(placement.day)].joined(separator: ", "))
                    }
                    .onDelete { offsets in
                        let ids = offsets.map { chosen[$0].id }
                        model.setStickers { book in ids.forEach { book.delete($0) } }
                    }
                } header: {
                    SectionHeader("On chores")
                } footer: {
                    FooterText("Deleting one leaves its star.")
                }
                .lookRows()
            }
            if !picks.isEmpty {
                Section {
                    ForEach(picks, id: \.key) { pick in
                        HStack(spacing: 12) {
                            StickerPicture(name: pick.key).frame(width: 44, height: 44)
                            ValueRow(spoken(pick.key), value: pick.value == 1 ? "Once" : pick.value == 2 ? "Twice" : "\(pick.value) times")
                        }
                    }
                } header: {
                    SectionHeader("How often")
                } footer: {
                    FooterText("Counted from the stickers above and older ones no longer listed, to put favourites first.")
                }
                .lookRows()
            }
            if !chosen.isEmpty || !picks.isEmpty || stickers.children[person] != nil {
                Section {
                    Button("Clear \(Possessive.of(person)) stickers", role: .destructive) { clearing = true }
                }
                .lookRows()
            }
        }
        .pushedTitle("Stickers chosen")
        .confirmationDialog("Clear \(Possessive.of(person)) stickers?", isPresented: $clearing, titleVisibility: .visible) {
            Button("Clear", role: .destructive) { model.setStickers { $0.clear(person) } }
        } message: {
            Text("Every sticker chosen, the theme and the path go. Stars and rewards stay.")
        }
        .lookPage()
    }

    /// Read live from Reminders: only the id is kept (rule 6).
    private func title(of placement: StickerPlacement) -> String {
        model.reminders.first { $0.id == placement.choreID || ($0.externalID != nil && $0.externalID == placement.externalID) }?.title ?? "A chore"
    }

    private func spoken(_ sticker: String) -> String {
        model.vault.stickers.spoken(sticker, pack: StickerArt.pack) ?? "a sticker that has gone"
    }
}

/// Family, Stickers: off until each adult switches it on.
struct FamilyStickersChoiceSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Section {
            Toggle("Share the children's stickers", isOn: Binding(get: { model.vault.family?.sharing.stickers == true },
                                                                  set: { on in Task { await model.setFamilyStickers(on) } }))
        } header: {
            SectionHeader("Stickers")
        } footer: {
            FooterText("Each child's stickers, theme, path and the reward they are saving for, the same on both phones once you both switch it on, and any stickers drawn for you. A chore ticked on both has one sticker, the later one. Its title never goes.")
        }
        .lookRows()
    }
}
