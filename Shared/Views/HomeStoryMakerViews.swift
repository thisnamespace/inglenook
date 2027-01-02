import InglenookCore
import SwiftUI

// Making a story: who is in it, where and what goes wrong, then a way it could go that the child picks. Nothing the AI
// wrote is on these screens until it has passed every check (`StoryWriter`), and a whole story never is: that is for
// `HomeStoryReadFirst`, which only the grown-up sees.

struct HomeStoryMaker: View {
    /// Every box, kept across a lock. Words of the kind `StoryWorry` notices are left out of what is written.
    private struct Typed: Codable, Equatable {
        var wish = StoryWish()
        var place = ""
        var trouble = ""
        /// One line for each thing to leave out.
        var leaveOut: [String] = []
        var visitor = ""
        /// Not there in one kept by an older build.
        var author: String?
        var own = ""

        enum CodingKeys: String, CodingKey { case wish, place, trouble, leaveOut, visitor, author, own }

        init(_ wish: StoryWish) {
            self.wish = wish
            place = wish.place ?? ""
            trouble = wish.trouble ?? ""
            leaveOut = wish.leaveOut
            visitor = wish.visitors.first ?? ""
            author = wish.author
        }

        func encode(to encoder: Encoder) throws {
            func kept(_ words: String) -> String { StoryWorry.found(in: words) ? "" : words }
            var c = encoder.container(keyedBy: CodingKeys.self)
            // The words below say these, and hold what was last typed.
            var bare = wish
            (bare.place, bare.trouble, bare.leaveOut, bare.visitors, bare.author) = (nil, nil, [], [], nil)
            try c.encode(bare, forKey: .wish)
            try c.encode(kept(place), forKey: .place)
            try c.encode(kept(trouble), forKey: .trouble)
            try c.encode(leaveOut.filter { !StoryWorry.found(in: $0) }, forKey: .leaveOut)
            try c.encode(kept(visitor), forKey: .visitor)
            try c.encodeIfPresent(author.map(kept), forKey: .author)
            try c.encode(kept(own), forKey: .own)
        }

        /// What is asked for.
        var chosen: StoryWish {
            func said(_ words: String) -> String? {
                let words = words.trimmingCharacters(in: .whitespacesAndNewlines)
                return words.isEmpty ? nil : words
            }
            var wish = wish
            wish.place = said(place)
            wish.trouble = said(trouble)
            wish.leaveOut = StoryWish.lines(leaveOut)
            wish.visitors = StoryVisitors.areOffered ? [visitor].compactMap(said) : []
            wish.author = author.flatMap(said)
            wish.isTheirWorld = wish.isTheirWorld && !wish.visitors.isEmpty
            return wish
        }
    }

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var typed: Typed
    @State private var helping = false

    init(wish: StoryWish) { _typed = State(initialValue: Typed(wish)) }

    private var making: StoryMaking { model.storyMaking }
    /// The ways on screen were thought of for something else.
    private var hasChanged: Bool { making.wish != typed.chosen }

    var body: some View {
        NavigationStack {
            Form {
                who
                whereAndWhat
                kind
                style
                leftOut
                if StoryVisitors.areOffered { visitors }
                asking
                if !hasChanged { ways }
            }
            .disabled(making.isWorking)
            .safeAreaInset(edge: .bottom) { if let doing = making.doing { working(doing) } else if let problem = making.problem { wentWrong(problem) } }
            .wayOut(keeping: $typed, as: .homeStory, isDone: making.made != nil) { _ in "" }
            .lookPage()
            .navigationTitle("Make a story")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .cloudConsentSheet(for: .inPlace, model: model, when: making.isWorking)
            .background {
                Color.clear.sheet(item: Binding(get: { making.going }, set: { if $0 == nil { making.answer(false) } })) { StoryGoingSheet(going: $0) }
            }
            .background {
                Color.clear.sheet(isPresented: $helping) { DistressCardView(carryOn: nil).environment(model) }
            }
        }
        .onAppear { making.open() }
        #if os(iOS)
        // Nobody touches it while a story is written, and a phone that went to sleep would lock Inglenook and stop it.
        .onChange(of: making.isWorking) { _, working in if working { ScreenAwake.hold(.story) } else { ScreenAwake.release(.story) } }
        .onDisappear { ScreenAwake.release(.story) }
        #endif
        // It doesn't go on without the sheet: a story that was made already stays, to be read.
        .onDisappear { if making.isWorking { making.clear() } }
        .onChange(of: making.made) { _, made in if made != nil { dismiss() } }
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 600)
        #endif
    }

    // MARK: What the child chooses

    private var who: some View {
        let book = model.vault.storyFriends
        let named = book.friends.filter { $0.name != nil }
        return Section {
            if !model.firstsChildren.isEmpty {
                Picker("Whose story is it?", selection: Binding(get: { typed.wish.madeBy }, set: { child in
                    // That child's own list, with anything typed before anyone was chosen. A friend who isn't theirs comes out.
                    let typedFirst = typed.wish.madeBy == nil ? typed.leaveOut : []
                    typed.wish.madeBy = child
                    // Worked out here, and only the group goes.
                    if let years = child.flatMap({ model.vault.profiles.profile($0)?.age(on: Date(), calendar: .current) }) { typed.wish.age = StoryAge(years: years) }
                    typed.leaveOut = StoryWish.lines((child.flatMap { book.leaveOut[$0] } ?? []) + typedFirst)
                    typed.wish.friends.removeAll { id in book.friend(id).map { !book.mayBeIn($0, storyBy: child) } ?? true }
                })) {
                    Text("Nobody").tag(FamilyProfile.ID?.none)
                    ForEach(model.firstsChildren) { Text($0.name).tag(FamilyProfile.ID?.some($0.id)) }
                }
            }
            ForEach(named) { friend in
                Toggle(friend.title, isOn: Binding(get: { typed.wish.friends.contains(friend.id) }, set: { on in
                    typed.wish.friends.removeAll { $0 == friend.id }
                    if on { typed.wish.friends.append(friend.id) }
                }))
                .disabled(!book.mayBeIn(friend, storyBy: typed.wish.madeBy)
                          || (!typed.wish.friends.contains(friend.id) && typed.wish.friends.count >= StoryWish.mostFriends))
                .accessibilityIdentifier("story-who")
            }
        } header: {
            SectionHeader("Who is in it?")
        } footer: {
            FooterText(named.contains { !book.mayBeIn($0, storyBy: typed.wish.madeBy) }
                       ? "A friend you can't pick is another child's. Ask them first, then switch on Others may use them in stories on that friend's page."
                       : "Up to \(StoryWish.mostFriends).")
        }
        .lookRows()
    }

    private var whereAndWhat: some View {
        Group {
            idea("Where are they?", $typed.place, identifier: "story-where")
            idea("What goes wrong?", $typed.trouble, identifier: "story-trouble")
        }
    }

    private func idea(_ question: String, _ words: Binding<String>, identifier: String) -> some View {
        Section {
            TextField("In their words", text: words, axis: .vertical)
                .accessibilityLabel(question)
                .accessibilityIdentifier(identifier)
            Button("Surprise us", systemImage: words.wrappedValue.isEmpty ? "checkmark" : "sparkles") { words.wrappedValue = "" }
                .accessibilityValue(words.wrappedValue.isEmpty ? "Chosen" : "")
        } header: {
            SectionHeader(question)
        }
        .lookRows()
    }

    private var kind: some View {
        Section {
            Picker("Make", selection: $typed.wish.form) { ForEach(StoryBookForm.allCases) { Text($0.words).tag($0) } }
                .accessibilityIdentifier("story-form")
            Picker("For", selection: $typed.wish.age) { ForEach(StoryAge.allCases) { Text($0.words).tag($0) } }
            Picker("About", selection: $typed.wish.theme) { ForEach(StoryLesson.allCases) { Text($0.words).tag($0) } }
            Picker("Length", selection: $typed.wish.length) { ForEach(StoryLength.allCases) { Text($0.words).tag($0) } }
                .accessibilityIdentifier("story-length")
            Toggle("A bedtime story", isOn: $typed.wish.isBedtime)
        } header: {
            SectionHeader("What kind of story?")
        } footer: {
            FooterText((model.storyBrain.kind == .onDevice ? "Apple's AI on this device can only write 4 or 5 pages. " : typed.chosen.howLong + " ") + "A child's age in People picks the group for you, and you can change it. An AI is told the group, and never their age. A bedtime story is calmer, and ends with everyone asleep.")
        }
        .lookRows()
    }

    private var style: some View {
        Section {
            Picker("Style", selection: $typed.wish.style) { ForEach(StoryStyle.allCases) { Text($0.words).tag($0) } }
                .accessibilityIdentifier("story-style")
            TextField("An author you like", text: Binding(get: { typed.author ?? "" }, set: { typed.author = $0 }))
                .accessibilityIdentifier("story-author")
        } header: {
            SectionHeader("How is it written?")
        } footer: {
            FooterText("An author is for the feel: the rhythm, the humour and the pace. The story is new, with none of their words or characters, and their name isn't in it.")
        }
        .lookRows()
    }

    private var hasVisitor: Bool { !typed.visitor.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private var leftOut: some View {
        Section {
            StoryLeaveOutRows(lines: $typed.leaveOut)
        } header: {
            SectionHeader("Leave out")
        } footer: {
            FooterText(typed.wish.madeBy == nil ? "Such as thunderstorms or the dark. For this story only."
                                                : "Such as thunderstorms or the dark. Kept for their next story too. The AI is told what, and never whose.")
        }
        .lookRows()
    }

    private var visitors: some View {
        Section {
            TextField("Their name", text: $typed.visitor).accessibilityLabel("A favourite from a book, film or programme")
            if hasVisitor {
                Toggle("Set the story in their world", isOn: $typed.wish.isTheirWorld)
                    .accessibilityIdentifier("story-their-world")
            }
        } header: {
            SectionHeader("A favourite from a book, film or programme")
        } footer: {
            FooterText((typed.wish.isTheirWorld && hasVisitor ? "Everyone from that world may be in it, in a new story of its own, and your own friends only if you pick them. "
                                                               : "They visit for a page or two. Or use one of your own friends instead. ") + "With a favourite in it the story is just for home, for good: it can't be saved or shared. They are painted only if you switch that on, with its pictures.")
        }
        .lookRows()
    }

    // MARK: Asking

    private var asking: some View {
        Section {
            Button(making.ways.isEmpty || hasChanged ? "Think of ways it could go" : "Think of three more", systemImage: "lightbulb") { think() }
                .disabled(typed.wish.friends.isEmpty && !(typed.wish.isTheirWorld && hasVisitor))
                .accessibilityIdentifier("story-ways")
            HowThisWorksLink("How stories are kept safe", paragraphs: StorySafety.told)
            SourceSettingsLink(id: .storyBooks) { Text("Which AI, and what it is told") }
        } footer: {
            FooterText(writer)
        }
        .lookRows()
    }

    private var writer: String {
        let kind = model.storyBrain.kind
        if let why = model.vault.storyProblem(with: kind) { return why }
        return kind == .onDevice ? "Written by \(kind.noun). Nothing leaves it."
                                 : model.vault.storyFriends.wordsRead.contains(kind) ? "Written by \(kind.noun). Afterwards, See what went shows the exact words." : "Written by \(kind.noun). You see the exact words before the first ones go."
    }

    private var ways: some View {
        Section {
            if making.waysAreUnchecked { NoticeRow(StoryWays.unchecked, kind: .warning) }
            ForEach(Array(making.ways.enumerated()), id: \.offset) { index, way in
                Button { model.writeStory(way: way, own: false) } label: {
                    Text(way).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                }
                .accessibilityHint("Writes this one")
                .accessibilityIdentifier("story-way-\(index + 1)")
            }
            TextField("Or their own idea", text: $typed.own, axis: .vertical)
                .accessibilityIdentifier("story-own-way")
            if !typed.own.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Button("Write theirs", systemImage: "pencil") { model.writeStory(way: typed.own, own: true) }
                    .accessibilityIdentifier("story-write-own")
            }
            if let went = making.went { StoryWentButton(went: went) }
        } header: {
            SectionHeader("How could it go?")
        } footer: {
            FooterText("Let them pick, or say their own. Then it is written and checked, and you read it first.")
        }
        .lookRows()
    }

    /// At the foot of the screen, wherever they had got to: further up, nobody saw it.
    private func wentWrong(_ problem: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            NoticeRow(problem, kind: making.isWorry ? .warning : .problem)
            if making.isWorry { Button("Who can help") { helping = true } }
            if let instead = making.onDeviceInstead {
                Button("Use Apple's AI on this device", systemImage: "iphone") { instead() }
                    .accessibilityHint("Nothing leaves this device. The story is shorter.")
                    .accessibilityIdentifier("story-on-device")
            }
            Button("OK") { making.forgetProblem() }.accessibilityIdentifier("story-problem-ok")
        }
        .buttonStyle(.bordered)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Brand.page)
    }

    private func working(_ doing: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ThinkingRow(words: doing)
            Text("Keep Inglenook open until it's done. A long book can take a few minutes, and the screen stays on.")
                .font(.footnote)
                .foregroundStyle(Color.primary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Stop") { making.clear() }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("story-stop-making")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Brand.page)
    }

    private func think() {
        let wish = typed.chosen
        // The list is the child's, so it is there for the next story.
        if let child = wish.madeBy { model.changeStoryFriends { $0.setLeaveOut(wish.leaveOut, for: child) } }
        model.findStoryWays(wish)
    }
}

/// See what went, under what came back.
struct StoryWentButton: View {
    let went: StoryMaking.Going
    @State private var showing = false

    var body: some View {
        Button("See what went", systemImage: "doc.text.magnifyingglass") { showing = true }
            .accessibilityIdentifier("story-went")
            .sheet(isPresented: $showing) { StoryGoingSheet(going: went).talksInFront() }
    }
}

/// The exact words before they go to an AI off this device, the first time, or after they have gone.
struct StoryGoingSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let going: StoryMaking.Going

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(going.words)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                        .accessibilityIdentifier("story-words")
                    if going.isOurCheck { OurCheckNotice() }
                    if going.keptBack > 0 {
                        NoticeRow(going.keptBack == 1 ? "1 line about a friend stays here. It names someone, or isn't right for a story."
                                                      : "\(going.keptBack) lines about your friends stay here. They name someone, or aren't right for a story.", kind: .note)
                    }
                } header: {
                    SectionHeader(going.hasGone ? "What went to \(going.recipient)" : "What goes to \(going.recipient)")
                } footer: {
                    FooterText("Names are put back on this device. Inglenook's rules for stories go with it, the same every time. The story that comes back goes again, to be looked at and for any doubtful page to be put right."
                               + (going.hasGone ? "" : " You are asked this once. After that it just goes, and See what went shows the words."))
                }
                .lookRows()
                Section {
                    if !going.hasGone {
                        Button("Send", systemImage: "paperplane") { model.storyMaking.answer(true) }
                            .accessibilityIdentifier("story-send")
                    }
                    HowThisWorksLink("How stories are kept safe", paragraphs: StorySafety.told)
                }
                .lookRows()
            }
            .lookPage()
            .navigationTitle(going.hasGone ? "What went" : "Before it goes")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .wayOut(.cancel(hasChanges: false)) { if going.hasGone { dismiss() } else { model.storyMaking.answer(false) } }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 480)
        #endif
    }
}

// MARK: What to leave out

private struct StoryLeaveOutRows: View {
    @Binding var lines: [String]

    var body: some View {
        ForEach(lines.indices, id: \.self) { index in
            TextField("Something to leave out", text: Binding(get: { lines.indices.contains(index) ? lines[index] : "" },
                                                              set: { if lines.indices.contains(index) { lines[index] = $0 } }))
                .accessibilityLabel("Something to leave out, \(index + 1)")
                .accessibilityIdentifier("story-leave-out")
        }
        if lines.count < StoryWish.mostLeftOut {
            Button("Add something", systemImage: "plus") { lines.append("") }
                .accessibilityIdentifier("story-leave-out-add")
        }
    }
}

/// One child's list, from What Inglenook knows.
struct StoryLeaveOutView: View {
    @Environment(AppModel.self) private var model
    let childID: FamilyProfile.ID
    @State private var lines: [String] = []
    @State private var hasFilled = false

    var body: some View {
        List {
            Section {
                StoryLeaveOutRows(lines: $lines)
                DangerButton("Clear") { lines = [] }
            } footer: {
                FooterText("Empty one to take it out. An AI writing a story is told what to leave out, and never whose list it is.")
            }
            .lookRows()
        }
        .onAppear {
            guard !hasFilled else { return }
            hasFilled = true
            lines = model.vault.storyFriends.leaveOut[childID] ?? []
        }
        .savesAsItGoes { if hasFilled, model.mayKeepStoryFriends { model.changeStoryFriends { $0.setLeaveOut(lines, for: childID) } } }
        .pushedTitle("Leave out")
        .lookPage()
    }
}

// MARK: The source

/// Connections, Story books: the switch, and what goes.
struct StoryBooksSourceView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let manifest = ConnectorManifest.manifest(for: .storyBooks), kind = model.brain(for: .ask).kind
        Form {
            Section {
                Toggle("Let your AI write stories", isOn: Binding(
                    get: { model.vault.isOn(.storyBooks) },
                    set: { on in Task { await model.setGrant(on ? Grant(access: .read, cloudVisibility: .full) : .off, for: .storyBooks) } }))
                    .accessibilityIdentifier("story-books-switch")
                if !kind.usesYourKey {
                    NoticeRow("The AI you chose for questions is \(kind.noun). Only Claude, ChatGPT or Gemini on your own key may be told about your story friends.", kind: .note)
                }
            } footer: {
                FooterText("Off until you switch it on. It sends your story friends' descriptions to the AI you chose, on your own key. Never a child's name, age or photo. With it off, Apple's AI on this device can still write a story, where there is one.")
            }
            .lookRows()
            Section {
                fact("Reads", manifest.reads)
                fact("Writes", manifest.writes)
                fact("Sends to", kind.usesYourKey ? "\(kind.noun), on your own key, and only from Make a story" : "Nothing. No AI you use now may be told")
                HowThisWorksLink("How stories are kept safe", paragraphs: StorySafety.told)
            } header: {
                SectionHeader("What it does")
            }
            .lookRows()
        }
        .pushedTitle("Story books")
        .lookPage()
    }

    private func fact(_ title: String, _ words: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline).foregroundStyle(Brand.inkMuted)
            Text(words)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}

// MARK: For a launch argument

/// Story books for a launch argument (`SettingsScreen`): the page of friends with an invented one and a story on the
/// shelf, or with "-InglenookStoryBooksPart" the maker, the words that go, a story to read first, its page, the reader,
/// what one child leaves out or the source.
struct HomeStoriesShot: View {
    @Environment(AppModel.self) private var model
    @State private var showing = true

    private var part: String? {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        guard let flag = arguments.firstIndex(of: "-InglenookStoryBooksPart"), flag + 1 < arguments.count else { return nil }
        return arguments[flag + 1]
        #else
        return nil
        #endif
    }

    var body: some View {
        // Never empty, even before the story is there: an empty group never appears, and so never fills itself in.
        ZStack {
            Color.clear
            switch part {
            case "maker": StoryFriendsView().sheet(isPresented: $showing) { HomeStoryMaker(wish: StoryWish()).talksInFront() }
            case "first", "marked": if let story = model.vault.storyFriends.toRead.first { HomeStoryReadFirst(storyID: story.id) }
            case "page": if let story = model.vault.storyFriends.shelf.first { HomeStoryPage(storyID: story.id) }
            case "reader", "longreader": if let story = model.vault.storyFriends.shelf.first { HomeStoryReader(storyID: story.id) }
            case "library": NavigationStack { HomeStoryLibrary() }
            case "pictures": if let story = model.vault.storyFriends.shelf.first { NavigationStack { StoryPagesPaintView(storyID: story.id) } }
            #if DEBUG
            case "words": StoryGoingSheet(going: .shot)
            #endif
            case "source": StoryBooksSourceView()
            case "leaveout": if let child = model.firstsChildren.first { StoryLeaveOutView(childID: child.id) }
            default: StoryFriendsView()
            }
        }
        .task { seed() }
    }

    private func seed() {
        #if DEBUG
        guard model.isUITest, model.vault.storyFriends == .empty else { return }
        model.changeStoryFriends { friends in
            var juno = StoryFriend(now: Date())
            juno.say("Juno", to: .name)
            juno.say("a hedgehog who drives a bus", to: .kind)
            juno.neverChanges = ["one red welly, left foot"]
            juno.isSettled = true
            try friends.add(juno)
        }
        guard part != nil, part != "maker", part != "words", let juno = model.vault.storyFriends.friends.first else { return }
        var wish = StoryWish()
        wish.friends = [juno.id]
        // A long one has as much on each page as one for 5 to 7 is asked for.
        let isLong = ["longreader", "pictures", "library"].contains(part)
        let pages = isLong ? Array(repeating: HomeStorySeed.pages.dropLast().joined(separator: " ") + " " + HomeStorySeed.longer, count: 15) + HomeStorySeed.pages.suffix(1) : HomeStorySeed.pages
        var draft = HomeStoryDraft(title: "The Bus and the Wind", pages: pages.map { $0.replacingOccurrences(of: "Friend A", with: "Juno") },
                                   toRemember: [HomeStory.Remembered(friend: juno.id, words: "The wind is a friend")])
        if part == "marked" {
            draft.pages[1] = "The bus gave one small cough, so Juno lit a match to look inside."
            draft.doubts = [StoryDoubt(place: nil, why: .unchecked), StoryDoubt(place: 1, why: .dangerous)]
        }
        var ready: HomeStory.ID?
        model.changeStoryFriends { friends in
            ready = try friends.keep(draft, wish: wish, brain: "Claude", now: Date())
            try friends.keep(draft, wish: wish, brain: "Claude", now: Date())
        }
        if let ready { _ = model.approveStory(ready, title: draft.title, pages: draft.pages, remembering: []) }
        if isLong, let ready, let image = HomeStorySeed.picture {
            for page in [HomeStory.cover, 0] {
                guard let id = try? model.sealStoryDrawing(image) else { continue }
                model.changeStoryFriends {
                    try $0.keepPainting(id, of: .page(ready, page))
                    _ = try $0.answerPainting(true, picture: id, of: .page(ready, page))
                }
            }
        }
        if part == "library" {
            // One with no cover painted, beside the one that has.
            var short = wish
            short.form = .pictureBook
            var plain: HomeStory.ID?
            model.changeStoryFriends { plain = try $0.keep(HomeStoryDraft(title: "Juno and the Very Long Way Round", pages: draft.pages.suffix(4)), wish: short, brain: "Claude", now: Date()) }
            if let plain { _ = model.approveStory(plain, title: "Juno and the Very Long Way Round", pages: Array(draft.pages.suffix(4)), remembering: []) }
        }
        #endif
    }
}
