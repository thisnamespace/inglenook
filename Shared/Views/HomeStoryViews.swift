import InglenookCore
import SwiftUI

// Story books: the shelf, a story a grown-up reads first, one being read, and how each leaves Inglenook. Only
// `HomeStoryReadFirst` shows a story nobody has said yes to.

/// Make a story and the shelf, at the top of Bedtime stories.
struct HomeStoriesSection: View {
    @Environment(AppModel.self) private var model
    /// Make a story, before there is anyone for it to be about.
    let makeFriend: () -> Void
    /// A cover that was tapped. The page it is on opens it, since a list can't.
    @Binding var opened: HomeStory.ID?
    @State private var making: Making?
    @State private var reading: Reading?
    /// The rest are in the library, so that the friends are never far down.
    private static let mostCovers = 6

    private struct Making: Identifiable {
        let id = UUID()
        let wish: StoryWish
    }

    private struct Reading: Identifiable { let id: HomeStory.ID }

    var body: some View {
        let book = model.vault.storyFriends
        if !book.toRead.isEmpty {
            Section {
                ForEach(book.toRead) { story in
                    Button(story.title, systemImage: "eyeglasses") { reading = Reading(id: story.id) }
                        .accessibilityHint("Opens it for you to read first")
                        .accessibilityIdentifier("story-to-read")
                }
            } header: {
                SectionHeader("For you to read first")
            } footer: {
                FooterText("Nobody else sees one until you've said yes. One you haven't read goes after \(HomeStory.unreadDays) days.")
            }
            .lookRows()
        }
        Section {
            Button("Make a story", systemImage: "wand.and.stars") {
                if book.friends.contains(where: { $0.name != nil }) { making = Making(wish: model.vault.newStory(now: Date(), calendar: .current)) } else { makeFriend() }
            }
                .accessibilityIdentifier("make-a-story")
                // Each sheet on a view of its own: two on one view get in each other's way.
                .sheet(item: $making, onDismiss: openMade) { HomeStoryMaker(wish: $0.wish).talksInFront() }
            HowThisWorksLink("How stories are kept safe", paragraphs: StorySafety.told)
                .sheet(item: $reading, onDismiss: startAgain) { HomeStoryReadFirst(storyID: $0.id).talksInFront() }
        } footer: {
            FooterText(book.friends.contains { $0.name != nil } ? "A new story about your own story friends. You read it before anyone else does."
                                                                 : "First you make up someone for it to be about, and give them a name. Then the story can begin.")
        }
        .lookRows()
        if !book.shelf.isEmpty {
            Section {
                StoryCoverGrid(stories: Array(book.shelf.prefix(Self.mostCovers))) { opened = $0 }
                if book.shelf.count > Self.mostCovers {
                    NavigationLink("See all \(book.shelf.count)") { HomeStoryLibrary() }.accessibilityIdentifier("story-library")
                }
            } header: {
                SectionHeader("Your library")
            }
            .lookRows()
        }
    }

    /// The story that was just made, once the sheet it was made on has gone.
    private func openMade() {
        guard let made = model.storyMaking.made else { return }
        if model.vault.storyFriends.story(made)?.state == .toRead { reading = Reading(id: made) }
    }

    /// Try again, from the sheet it was read on.
    private func startAgain() {
        guard let wish = HomeStoryAgain.shared.take() else { return }
        making = Making(wish: wish)
    }
}

/// Books by their covers, as many across as fit.
struct StoryCoverGrid: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let stories: [HomeStory]
    let open: (HomeStory.ID) -> Void

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: typeSize.isAccessibilitySize ? 260 : 140, maximum: 320), spacing: 16, alignment: .top)], alignment: .leading, spacing: 20) {
            ForEach(stories) { story in
                Button { open(story.id) } label: { StoryCover(story: story) }
                    .buttonStyle(.plain)
                    .accessibilityHint("Opens it")
            }
        }
        .padding(.vertical, 4)
    }
}

/// One book: its painted cover, or a friend in it until there is one, and its title.
private struct StoryCover: View {
    @Environment(AppModel.self) private var model
    let story: HomeStory

    var body: some View {
        // The child's name is in it on the shelf too, as it is when it is read.
        let title = model.vault.reading(story).title
        let friend = story.friends.lazy.compactMap { model.vault.storyFriends.friend($0) }.compactMap { $0.painted ?? $0.drawing }.first
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 10).fill(Brand.page)
                Image(systemName: story.isPictureBook ? "photo.on.rectangle" : "book.closed").font(.largeTitle).foregroundStyle(Brand.inkMuted)
                if let picture = story.pictures[HomeStory.cover] ?? friend { StoryDrawingView(id: picture, height: 240) }
            }
            .aspectRatio(4 / 3, contentMode: .fit)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline).foregroundStyle(Color.primary)
                Text(story.isPictureBook ? "Picture book" : "Story").font(.subheadline).foregroundStyle(Brand.inkMuted)
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(story.isPictureBook ? "Picture book" : "Story")
    }
}

/// Every book a grown-up has said yes to, by its cover.
struct HomeStoryLibrary: View {
    @Environment(AppModel.self) private var model
    @State private var form: StoryBookForm?
    @State private var opened: HomeStory.ID?

    var body: some View {
        let all = model.mayKeepStoryFriends ? model.vault.storyFriends.shelf : []
        let hasBoth = all.contains(where: \.isPictureBook) && all.contains { !$0.isPictureBook }
        let shown = all.filter { !hasBoth || form == nil || $0.isPictureBook == (form == .pictureBook) }
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if all.isEmpty { EmptyState(title: "No books yet", systemImage: "books.vertical", message: "Make a story, and its cover goes here once you've said yes to it.") }
                if hasBoth {
                    Picker("Show", selection: $form) {
                        Text("Everything").tag(StoryBookForm?.none)
                        Text("Picture books").tag(StoryBookForm?.some(.pictureBook))
                        Text("Stories").tag(StoryBookForm?.some(.story))
                    }
                    .accessibilityIdentifier("story-library-show")
                }
                StoryCoverGrid(stories: shown) { opened = $0 }
            }
            .padding(20)
            .frame(maxWidth: 1_200)
            .frame(maxWidth: .infinity)
        }
        .background(Brand.page.ignoresSafeArea())
        .navigationDestination(item: $opened) { HomeStoryPage(storyID: $0) }
        .pushedTitle("Your library")
    }
}

/// What to begin again with, from the sheet that closes to the one that opens. In memory, and taken once.
@MainActor
final class HomeStoryAgain {
    static let shared = HomeStoryAgain()
    private var wish: StoryWish?

    func put(_ wish: StoryWish) { self.wish = wish }

    func take() -> StoryWish? {
        defer { wish = nil }
        return wish
    }
}

/// A story that has been checked, with anything doubtful marked, for the grown-up to read, change and say yes or no to.
struct HomeStoryReadFirst: View {
    private struct Typed: Codable, Equatable {
        var title = ""
        var pages: [String] = []
        var ticked: [HomeStory.Remembered] = []
    }

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let storyID: HomeStory.ID
    @State private var typed = Typed()
    @State private var hasFilled = false
    @State private var isDone = false
    @State private var problem: String?
    @State private var asking: Asking?

    private enum Asking { case again, delete }

    var body: some View {
        let story = model.mayKeepStoryFriends ? model.vault.storyFriends.story(storyID) : nil
        NavigationStack {
            Form {
                if let story, story.state == .toRead { words(story) } else {
                    Section { Text("That story isn't here any more.") }.lookRows()
                }
            }
            .wayOut(keeping: $typed, as: .homeStory, of: storyID.uuidString, isDone: isDone || story == nil) { $0.title }
            .lookPage()
            .navigationTitle("Read it first")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
        }
        .onAppear {
            guard !hasFilled, let story else { return }
            hasFilled = true
            // Put back after a lock, its boxes are filled already.
            if typed.pages.isEmpty { typed = Typed(title: story.title, pages: story.pages) }
        }
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 560)
        #endif
    }

    @ViewBuilder private func words(_ story: HomeStory) -> some View {
        Section {
            if let places = story.markedPlaces {
                NoticeRow("Nobody else has seen it. Look at what is marked: \(places). A mark is a doubt and not a no. You decide.", kind: .warning)
            } else if story.doubts.isEmpty {
                NoticeRow("Nobody else has seen it. It passed Inglenook's checks, and yours is the one that counts.", kind: .note)
            } else {
                NoticeRow("Nobody else has seen it. Yours is the check that counts.", kind: .note)
            }
            marks(story, at: nil)
            if story.isJustForHome { NoticeRow("Just for home. It can't be saved or shared.", kind: .note) }
        }
        .lookRows()
        Section {
            TextField("Title", text: $typed.title, axis: .vertical)
                .font(.title3.weight(.semibold))
                .accessibilityIdentifier("story-read-title")
            marks(story, at: HomeStory.cover)
        } header: {
            SectionHeader("Title")
        }
        .lookRows()
        ForEach(typed.pages.indices, id: \.self) { index in
            Section {
                TextField("Page \(index + 1)", text: Binding(get: { typed.pages.indices.contains(index) ? typed.pages[index] : "" },
                                                             set: { if typed.pages.indices.contains(index) { typed.pages[index] = $0 } }), axis: .vertical)
                    .accessibilityLabel("Page \(index + 1)")
                    .accessibilityIdentifier("story-read-page")
                marks(story, at: index)
            } header: {
                SectionHeader("Page \(index + 1)")
            }
            .lookRows()
        }
        if !story.toRemember.isEmpty {
            Section {
                ForEach(story.toRemember, id: \.self) { one in
                    Toggle(isOn: Binding(get: { typed.ticked.contains(one) },
                                         set: { on in if on { typed.ticked.append(one) } else { typed.ticked.removeAll { $0 == one } } })) {
                        Text("\(model.vault.storyFriends.friend(one.friend)?.title ?? "A friend"): \(one.words)").fixedSize(horizontal: false, vertical: true)
                    }
                }
            } header: {
                SectionHeader("Should they remember this?")
            } footer: {
                FooterText("Ticked, it goes on their card, and the next story knows it.")
            }
            .lookRows()
        }
        Section {
            if let problem { NoticeRow(problem, kind: .warning) }
            Button("Yes, it's right for them", systemImage: "checkmark") { approve() }
                .accessibilityIdentifier("story-yes")
            Button("Try again", systemImage: "arrow.clockwise") { asking = .again }
                .accessibilityIdentifier("story-again")
            DangerButton("Delete") { asking = .delete }
            if let went = model.storyMaking.went, model.storyMaking.made == story.id { StoryWentButton(went: went) }
        } footer: {
            FooterText("Written by \(story.brain). Change any words you like: they are checked again. A page with nothing on it is left out.")
        }
        .lookRows()
        .confirmationDialog(asking == .again ? "Throw this one away and make another?" : "Delete this story?",
                            isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }), titleVisibility: .visible, presenting: asking) { what in
            Button(what == .again ? "Throw it away" : "Delete", role: .destructive) { drop(story, what) }
        } message: { _ in
            Text("It can't be put back.")
        }
    }

    /// What a check wasn't sure of, beside the words it is about.
    private func marks(_ story: HomeStory, at place: Int?) -> some View {
        ForEach(story.doubts.filter { $0.place == place }, id: \.self) { NoticeRow($0.words, kind: .warning).accessibilityIdentifier("story-mark") }
    }

    private func approve() {
        problem = model.approveStory(storyID, title: typed.title, pages: typed.pages, remembering: typed.ticked)
        guard problem == nil else { return }
        isDone = true
        dismiss()
    }

    private func drop(_ story: HomeStory, _ what: Asking) {
        if what == .again {
            var wish = StoryWish(again: story)
            // While it is still in memory, where it was and what went wrong are there too.
            if let last = model.storyMaking.wish, model.storyMaking.made == story.id { wish = last }
            HomeStoryAgain.shared.put(wish)
        }
        isDone = true
        model.deleteStory(story.id)
        dismiss()
    }
}

/// One story from the shelf: its cover, and the ways to read, save and delete it.
struct HomeStoryPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let storyID: HomeStory.ID
    @State private var confirmingDelete = false
    @State private var asking = false
    @State private var file: StoryFile?
    @State private var saving = false
    @State private var result: (words: String, worked: Bool)?
    /// Its painted pictures, opened for a PDF.
    @State private var pictures: [Int: StoryPageImage] = [:]

    var body: some View {
        let story = model.mayKeepStoryFriends ? model.vault.storyFriends.story(storyID) : nil
        List {
            if let story, story.state == .ready { ready(story) } else if let story { waiting(story) } else {
                Section { Text("That story isn't here any more.") }.lookRows()
            }
        }
        .alert(StoryWords.leavesTitle, isPresented: $asking) {
            Button("Cancel", role: .cancel) {}
            if let story, paper(story).map(\.hasAName) == true {
                Button("With the name in it") { save(named: true) }
                Button("Without a name") { save(named: false) }
            } else {
                Button("Carry on") { save(named: false) }
            }
        } message: {
            Text(story.flatMap { paper($0) }?.hasAName == true ? "A child's name is in it. " + StoryWords.leaves : StoryWords.leaves)
        }
        .fileExporter(isPresented: $saving, document: file, contentType: .pdf, defaultFilename: story?.title ?? "Story") { outcome in
            file = nil
            switch outcome {
            case .success: result = ("Saved where you chose.", true)
            case .failure(let error): result = ("It wasn't saved. \(error.localizedDescription)", false)
            }
        }
        .task(id: story?.pictures ?? [:]) { pictures = await model.storyPageImages(story?.paper(madeBy: nil)?.pictures ?? [:]) }
        .pushedTitle("Story")
        .lookPage()
    }

    private func name(_ story: HomeStory) -> String? { story.madeBy.flatMap { model.vault.profiles.profile($0)?.name } }

    /// With a child's name in it, where there is one.
    private func paper(_ story: HomeStory) -> HomeStoryPaper? { story.paper(madeBy: name(story), as: model.vault.reading(story)) }

    private func share(_ paper: HomeStoryPaper, _ words: String) -> some View {
        ShareLink(item: StoryToShare(paper: paper, pictures: pictures), preview: SharePreview(paper.title)) { Label(words, systemImage: "square.and.arrow.up") }
    }

    /// Whose name goes in it. Nothing here is sent: the name is put in as the book is read.
    private func whose(_ story: HomeStory) -> some View {
        let children = model.firstsChildren, child = story.named.flatMap { named in children.first { $0.id == named.child } }
        let friends = story.friends.compactMap { model.vault.storyFriends.friend($0) }
        return Section {
            Picker("This book belongs to", selection: Binding(get: { child?.id }, set: { id in
                change(story, id.map { HomeStory.Named(child: $0, friend: story.named?.friend) })
            })) {
                Text("Nobody").tag(FamilyProfile.ID?.none)
                ForEach(children) { Text($0.name).tag(FamilyProfile.ID?.some($0.id)) }
            }
            .accessibilityIdentifier("story-belongs")
            if let child {
                Picker("In the story, \(child.name) is", selection: Binding(get: { story.named?.friend }, set: { friend in
                    change(story, HomeStory.Named(child: child.id, friend: friend))
                })) {
                    Text("Not in it").tag(StoryFriend.ID?.none)
                    ForEach(friends) { Text($0.title).tag(StoryFriend.ID?.some($0.id)) }
                }
                .accessibilityIdentifier("story-named-friend")
            }
        } header: {
            SectionHeader("Their name in the book")
        } footer: {
            FooterText("Inglenook puts the name in itself, in place of that friend's. No AI is told it. The pictures stay of the friend.")
        }
        .lookRows()
    }

    private func change(_ story: HomeStory, _ named: HomeStory.Named?) { model.changeStoryFriends { try $0.name(story.id, for: named) } }

    @ViewBuilder private func ready(_ story: HomeStory) -> some View {
        let reading = model.vault.reading(story)
        Section {
            VStack(alignment: .leading, spacing: 8) {
                if let cover = story.pictures[HomeStory.cover] { StoryDrawingView(id: cover, height: 320, label: "The cover") }
                Text(reading.title).font(.largeTitle.weight(.bold)).accessibilityAddTraits(.isHeader)
                if let owner = reading.belongsTo { Text("This book belongs to \(owner)").font(.title3) }
                if let name = name(story) { Text("Made by \(name)").font(.title3) }
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 12)
            NavigationLink { HomeStoryReader(storyID: story.id) } label: { Label("Read it", systemImage: "book") }
                .accessibilityIdentifier("story-read")
        } footer: {
            FooterText("For \(story.age.words)\(story.isBedtime ? ", at bedtime" : ""). Written by \(story.brain), and read first by you.")
        }
        .lookRows()
        if !model.firstsChildren.isEmpty { whose(story) }
        Section {
            if let paper = paper(story) {
                Button("Save as a PDF", systemImage: "doc.richtext") { asking = true }
                    .accessibilityIdentifier("story-save")
                if paper.hasAName, let plain = story.paper(madeBy: nil) {
                    share(paper, "Share it, with the name in it")
                    share(plain, "Share it without a name")
                } else {
                    share(paper, "Share it")
                }
                if let result { NoticeRow(result.words, kind: result.worked ? .done : .problem) }
            } else {
                NoticeRow("Just for home. There's someone else's character in it, so it can't be saved or shared.", kind: .note)
            }
        } footer: {
            if story.paper(madeBy: nil) != nil { FooterText(StoryWords.leaves) }
        }
        .lookRows()
        if model.offersStoryPictures || !story.pictureIDs.isEmpty {
            Section {
                NavigationLink { StoryPagesPaintView(storyID: story.id) } label: { Label("Cover and pictures", systemImage: "paintpalette") }
                    .accessibilityIdentifier("story-pictures")
                if !story.picturesToSee.isEmpty { NoticeRow("There's a picture for you to look at first.", kind: .note) }
            }
            .lookRows()
        }
        delete(story)
    }

    @ViewBuilder private func waiting(_ story: HomeStory) -> some View {
        Section {
            Text("This one is waiting for you to read it. Open it from Story friends, under For you to read first.").fixedSize(horizontal: false, vertical: true)
        }
        .lookRows()
        delete(story)
    }

    private func delete(_ story: HomeStory) -> some View {
        Section {
            DangerButton("Delete story") { confirmingDelete = true }
                .confirmationDialog("Delete \(story.title)?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                    Button("Delete", role: .destructive) {
                        model.deleteStory(story.id)
                        dismiss()
                    }
                } message: {
                    Text("It can't be put back. The friends in it stay.")
                }
        }
        .lookRows()
    }

    private func save(named: Bool) {
        result = nil
        // Asked for again as it is made: only a story that may leave has any paper.
        guard let story = model.vault.storyFriends.story(storyID), let paper = named ? paper(story) : story.paper(madeBy: nil), let pages = StoryPDF.pages(paper, pictures: pictures) else {
            result = ("Inglenook couldn't make the pages.", false)
            return
        }
        file = StoryFile(data: pages)
        saving = true
    }
}

/// A story a page at a time, in large type, and read aloud when asked. Only one a grown-up has said yes to.
struct HomeStoryReader: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    let storyID: HomeStory.ID
    @State private var player = StoryPlayer()
    @State private var width: CGFloat = 0
    @State private var place = ScrollPosition(edge: .top)

    var body: some View {
        let story = model.mayKeepStoryFriends ? model.vault.storyFriends.shelf.first { $0.id == storyID } : nil
        let reading = story.map { model.vault.reading($0) }
        let pages = reading.map { [$0.title] + $0.pages } ?? []
        ScrollView {
            if pages.indices.contains(player.index) {
                let picture = story?.pictures[player.index - 1]
                // Like an open book where there is room, as on an iPad on its side: the picture on the left, the words on the right.
                let isOpen = picture != nil && width >= 900 && !typeSize.isAccessibilitySize
                let layout = isOpen ? AnyLayout(HStackLayout(alignment: .top, spacing: 32)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 20))
                layout {
                    if let picture { StoryDrawingView(id: picture, height: 520, label: player.index == 0 ? "The cover" : "The picture for this page") }
                    VStack(alignment: .leading, spacing: 20) {
                        Text(pages[player.index])
                            .font(player.index == 0 ? .largeTitle.weight(.bold) : .title)
                            .foregroundStyle(Color.primary)
                        if player.index == 0, let owner = reading?.belongsTo { Text("This book belongs to \(owner)").font(.title2).foregroundStyle(Color.primary) }
                        Text(player.index == 0 ? "The cover" : "Page \(player.index) of \(pages.count - 1)").foregroundStyle(Brand.inkMuted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: isOpen ? 1_200 : 680, alignment: .leading)
                .padding(24)
                .frame(maxWidth: .infinity)
                .id(player.index)
                .accessibilityElement(children: .combine)
            } else {
                EmptyState(title: "Nothing to read", systemImage: "book.pages", message: "That story isn't here any more.")
                    .padding(20)
            }
        }
        .scrollPosition($place)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        // A new page starts at its top, however far down the last one was.
        .onChange(of: player.index) { place.scrollTo(edge: .top) }
        .safeAreaInset(edge: .bottom) { if !pages.isEmpty { controls(count: pages.count) } }
        .background(Brand.page.ignoresSafeArea())
        .pushedTitle(reading?.title ?? "Story")
        .onAppear { player.set(pages, voice: model.vault.voice) }
        .onDisappear { player.stop() }
        .onChange(of: VoicePresence.shared.speaking) { _, speaking in if !speaking { player.voiceWentQuiet() } }
        #if os(iOS)
        .onChange(of: player.isReading, initial: true) { _, reading in
            if reading { ScreenAwake.hold(.story) } else { ScreenAwake.release(.story) }
        }
        .onDisappear { ScreenAwake.release(.story) }
        #endif
    }

    private func controls(count: Int) -> some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            Button { player.step(-1) } label: { Text("Back").frame(maxWidth: .infinity, minHeight: 32) }
                .disabled(player.index == 0)
            Button { if player.isReading { player.stop() } else { player.play(from: player.index == count - 1 ? 0 : nil) } } label: {
                Text(player.isReading ? "Stop" : "Read it aloud").frame(maxWidth: .infinity, minHeight: 32)
            }
            .buttonStyle(.tile)
            .accessibilityIdentifier("story-aloud")
            Button { player.step(1) } label: { Text("Next").frame(maxWidth: .infinity, minHeight: 32) }
                .disabled(player.index >= count - 1)
                .accessibilityIdentifier("story-next-page")
        }
        .buttonStyle(.bordered)
        .padding(12)
        .background(Brand.page)
    }
}
