import InglenookCore
import SwiftUI

// Painted pictures for story friends and story books, where a build offers them
// (`StoryPainting.isOffered`). A picture nobody has
// said yes to is shown only here, on the grown-up's own screens, and never in a story.

/// One picture: the agreed one, one waiting for a yes, and the button to ask.
struct StoryPaintRows: View {
    @Environment(AppModel.self) private var model
    let subject: StoryPaintAsk.Subject
    let agreed: ItemPicture.ID?
    let toSee: ItemPicture.ID?
    var drawing: ItemPicture.ID?
    let label: String
    @State private var withDrawing = false
    @State private var confirmingRemove = false

    private var isFriend: Bool { if case .friend = subject { true } else { false } }

    var body: some View {
        let desk = model.storyMaking.painting, isMine = desk.subject == subject
        Section {
            if let agreed { StoryDrawingView(id: agreed, height: 320, label: label) }
            if let toSee {
                NoticeRow("It passed Inglenook's checks. Nobody else sees it unless you say yes.", kind: .note)
                StoryDrawingView(id: toSee, height: 320, label: "The new picture")
                Button(isFriend ? "Yes, that's them" : "Yes, use it", systemImage: "checkmark") { model.answerPainting(true, picture: toSee, of: subject) }
                    .accessibilityIdentifier("painting-yes")
                Button("No, throw it away", systemImage: "xmark") { model.answerPainting(false, picture: toSee, of: subject) }
                    .accessibilityIdentifier("painting-no")
            }
            if model.offersStoryPictures {
                if !model.vault.storyPicturesOn {
                    SourceSettingsLink(id: .storyPictures) { Text("Switch on painted pictures") }
                } else if isMine {
                    NoticeRow("Painting it, then checking it")
                    Button("Stop") { desk.clear() }
                } else {
                    if drawing != nil {
                        Toggle("Send their drawing too", isOn: $withDrawing)
                            .accessibilityHint("You see the exact picture before it goes")
                    }
                    Button(agreed == nil && toSee == nil ? "Paint it" : "Paint another", systemImage: "paintpalette") { model.paint(subject, withDrawing: withDrawing) }
                        .disabled(desk.isBusy)
                        .accessibilityIdentifier("paint")
                }
            }
            if let problem = desk.problem, problem.subject == subject { NoticeRow(problem.words, kind: .problem) }
            if agreed != nil {
                DangerButton("Take the picture off") { confirmingRemove = true }
                    .confirmationDialog("Delete this painted picture?", isPresented: $confirmingRemove, titleVisibility: .visible) {
                        Button("Delete", role: .destructive) { model.removePainting(of: subject) }
                    } message: {
                        Text("It can't be put back. Painting another costs again.")
                    }
            }
        } header: {
            SectionHeader(isFriend ? "Painted" : label)
        } footer: {
            if isFriend { FooterText("Every picture in their stories is made from this one. Their own drawing stays as it is.") }
        }
        .lookRows()
        .background {
            Color.clear.sheet(item: Binding(get: { isMine ? desk.going : nil }, set: { if $0 == nil { desk.answer(false) } })) { StoryPaintGoingSheet(going: $0).talksInFront() }
        }
        #if os(iOS)
        .onChange(of: isMine) { _, working in if working { ScreenAwake.hold(.story) } else { ScreenAwake.release(.story) } }
        #endif
    }
}

/// A story's pages, each with its picture.
struct StoryPagesPaintView: View {
    @Environment(AppModel.self) private var model
    let storyID: HomeStory.ID

    var body: some View {
        let story = model.mayKeepStoryFriends ? model.vault.storyFriends.shelf.first { $0.id == storyID } : nil
        List {
            if let story {
                if model.offersStoryPictures { whole(story) }
                if !story.visitors.isEmpty, model.offersStoryPictures { StoryFavouritesSection(names: story.visitors) }
                StoryPaintRows(subject: .page(storyID, HomeStory.cover), agreed: story.pictures[HomeStory.cover], toSee: story.picturesToSee[HomeStory.cover], label: "The cover")
                ForEach(story.pages.indices, id: \.self) { page in
                    Section { Text(story.pages[page]).fixedSize(horizontal: false, vertical: true) }.lookRows()
                    StoryPaintRows(subject: .page(storyID, page), agreed: story.pictures[page], toSee: story.picturesToSee[page], label: "The picture for page \(page + 1)")
                }
            } else {
                Section { Text("That story isn't here any more.") }.lookRows()
            }
        }
        .pushedTitle("Pictures")
        .lookPage()
    }

    /// The whole book at once, what that would cost, and how it is going.
    @ViewBuilder private func whole(_ story: HomeStory) -> some View {
        let desk = model.storyMaking.painting, left = story.unpainted.count, isMine = desk.book?.story == story.id
        Section {
            Text(cost(left)).fixedSize(horizontal: false, vertical: true)
            if isMine, let book = desk.book {
                NoticeRow(book.done == 0 ? "Getting the pictures ready" : "\(book.done) of \(book.all) done. Painting the next, then checking it")
                Button("Stop") { desk.clear() }.accessibilityIdentifier("paint-book-stop")
            } else if model.vault.storyPicturesOn, left > 1 {
                Button("Paint all \(left)", systemImage: "paintpalette") { model.paintBook(story.id) }
                    .disabled(desk.isBusy)
                    .accessibilityIdentifier("paint-book")
            }
            if let note = desk.bookNote, note.story == story.id { NoticeRow(note.words, kind: note.worked ? .done : .problem) }
        } footer: {
            if isMine { FooterText("Keep Inglenook open. What has been painted already stays if you stop.") }
        }
        .lookRows()
        .background {
            Color.clear.sheet(item: Binding(get: { isMine ? desk.going : nil }, set: { if $0 == nil { desk.answer(false) } })) { StoryPaintGoingSheet(going: $0).talksInFront() }
        }
        #if os(iOS)
        .onChange(of: isMine) { _, working in if working { ScreenAwake.hold(.story) } else { ScreenAwake.release(.story) } }
        #endif
    }

    private func cost(_ left: Int) -> String {
        guard left > 0 else { return "The cover and every page have a picture." }
        guard let one = model.paintingCost(1), let all = model.paintingCost(left) else { return "Each picture is charged to your own key. Inglenook doesn't know the price." }
        return (left == 1 ? "1 picture is still to paint. It costs \(one) on your own key." : "\(left) pictures are still to paint, counting the cover. Each costs \(one) on your own key, so all of them would be \(all).")
            + " Paint as many or as few as you like."
    }
}

/// The switch for painting somebody else's character, on the pages of a story that has one.
private struct StoryFavouritesSection: View {
    @Environment(AppModel.self) private var model
    let names: [String]

    var body: some View {
        Section {
            Toggle("Paint their favourites too", isOn: Binding(get: { model.vault.storyFriends.paintsFavourites },
                                                                set: { on in model.changeStoryFriends { $0.paintsFavourites = on } }))
                .accessibilityIdentifier("paint-favourites")
        } footer: {
            FooterText("Off to start with. On, \(StoryPainting.company.maker) is told \(names.formatted(.list(type: .and))) by name, and may still say no. "
                       + "They belong to whoever made them, so the pictures are only for your own home. This story can't be saved or shared.")
        }
        .lookRows()
    }
}

/// The exact words and pictures, before any of it goes.
private struct StoryPaintGoingSheet: View {
    @Environment(AppModel.self) private var model
    let going: StoryPaintDesk.Going

    var body: some View {
        let company = StoryPainting.company, desk = model.storyMaking.painting
        NavigationStack {
            Form {
                if going.parts.count > 1 {
                    Section {
                        NoticeRow("\(going.parts.count) pictures, one after another. Everything that goes for each is here. Send is at the end.", kind: .note)
                        if let cost = going.cost { ValueRow("Roughly", value: cost) }
                    }
                    .lookRows()
                }
                ForEach(going.parts) { part in
                    Section {
                        Text(part.words)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                        ForEach(part.pictures, id: \.reference.label) { one in
                            FoodPhotoPicture(drawn: one.shown, label: one.reference.what == .drawing ? "Their drawing, which will be sent" : "\(one.reference.label), which will be sent")
                                .frame(maxHeight: part.title == nil ? 420 : 160)
                        }
                    } header: {
                        SectionHeader(part.title ?? "What goes")
                    }
                    .lookRows()
                }
                Section {
                    if going.isOurCheck { OurCheckNotice() }
                    if going.keptBack > 0 {
                        NoticeRow(going.keptBack == 1 ? "1 line stays here. It names someone, or isn't right for a picture."
                                                      : "\(going.keptBack) lines stay here. They name someone, or aren't right for a picture.", kind: .note)
                    }
                    ValueRow("To", value: "\(company.maker), on your own key")
                    AddressRow("At", address: company.host)
                    if let keeps = ConsentBook.keepsInBrief(company.kind) { Text(keeps).fixedSize(horizontal: false, vertical: true) }
                } header: {
                    SectionHeader("Where it goes")
                } footer: {
                    FooterText("Inglenook's rules for pictures go too, the same every time. Any picture here was checked on this device first, and nothing about where or when it was made goes with it. "
                               + "Each painted picture goes back to \(company.maker) once, to be checked. You see it before anyone else. Each send is in the Sent log, without the words or the picture.")
                }
                .lookRows()
                Section {
                    Button("Send", systemImage: "paperplane") { desk.answer(true) }.accessibilityIdentifier("painting-send")
                }
                .lookRows()
            }
            .lookPage()
            .navigationTitle("Before it goes")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .wayOut(.cancel(hasChanges: false)) { desk.answer(false) }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 520)
        #endif
    }
}

/// Connections, Painted pictures: the switch, and what goes.
struct StoryPicturesSourceView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let manifest = ConnectorManifest.manifest(for: .storyPictures), company = StoryPainting.company
        let hasKey = model.vault.ownBrainKey(for: company.kind) != nil
        Form {
            Section {
                Toggle("Let \(company.maker) paint pictures", isOn: Binding(
                    get: { model.vault.storyPicturesOn },
                    set: { on in Task { await model.setGrant(Grant(access: on ? .read : .off), for: .storyPictures) } }))
                    .disabled(!hasKey || !model.offersStoryPictures)
                    .accessibilityIdentifier("story-pictures-switch")
                if !hasKey { NoticeRow(StoryPaintProblem.noKey.localizedDescription, kind: .note) }
                AddressRow("Goes to", address: company.host)
            } footer: {
                FooterText("Off until you switch it on. Each picture is charged to your own key, and you see the exact words and pictures before they go.")
            }
            .lookRows()
            Section {
                fact("Reads", manifest.reads)
                fact("Writes", manifest.writes)
            } header: {
                SectionHeader("What it does")
            }
            .lookRows()
        }
        .pushedTitle("Painted pictures")
        .lookPage()
    }

    private func fact(_ title: String, _ words: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline).foregroundStyle(Brand.inkMuted)
            Text(words).fixedSize(horizontal: false, vertical: true)
        }
    }
}
