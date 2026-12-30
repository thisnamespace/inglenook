import InglenookCore
import PhotosUI
import SwiftUI

// Stories (asked for by Michael, 30 Dec 2026): a gentle timeline for a child, for you or for the family. Reached from
// Home's More menu, Settings, People and What Inglenook knows, or by saying it. The words are the family's own, a picture
// is only drawn from where it is kept, and one chapter at a time is suggested, on the story's own screen and nowhere else.
// Playing one, and printing or saving it, are in StoryBookViews.swift.

/// All of them over home, with a way out.
struct StoriesSheet: View {
    var body: some View {
        NavigationStack {
            StoriesView().wayOut(.close)
        }
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 560)
        #endif
    }
}

struct StoriesView: View {
    @Environment(AppModel.self) private var model
    @State private var starting: StoryForm.Subject?
    @State private var problem: String?

    var body: some View {
        let book = model.vault.stories
        let ideas = model.mayKeepStories ? book.ideas(from: model.vault.storyHoldings, now: Date(), calendar: .current) : []
        List {
            if !model.mayKeepStories {
                Section { NoticeRow("This is for the grown-ups, on their own devices.") }.lookRows()
            } else {
                StoriesLeftBehindSection()
                Section {
                    if book.stories.isEmpty {
                        EmptyState(title: "No stories yet", systemImage: "book.pages",
                                   message: "Start one below, and Inglenook suggests a chapter at a time from what you've already kept.")
                    }
                    ForEach(book.stories) { story in
                        NavigationLink(story.title) { StoryView(storyID: story.id) }
                    }
                    if !book.stories.isEmpty {
                        NavigationLink { StoryLookBackView() } label: { Label("A year ago today", systemImage: "clock.arrow.circlepath") }
                    }
                    if let problem { NoticeRow(problem, kind: .problem) }
                } header: {
                    SectionHeader("Stories")
                } footer: {
                    FooterText("Or say it: \u{201C}Add to \(ideas.first?.title ?? book.stories.first?.title ?? "our story"): she sang to the ducks today.\u{201D}")
                }
                .lookRows()
                Section {
                    ForEach(ideas) { idea in
                        Button(idea.title, systemImage: "plus") { problem = model.changeStories { try $0.start(idea, profiles: model.vault.profiles, now: Date()) } }
                            .accessibilityHint("Starts it")
                    }
                    Button("Something else", systemImage: "square.and.pencil") { starting = StoryForm.Subject() }
                        .accessibilityIdentifier("story-new")
                } header: {
                    SectionHeader("Start one")
                } footer: {
                    FooterText("For you, the children in People, or the whole family. One about another grown-up needs their own yes, on their own device, so it isn't here yet.")
                }
                .lookRows()
                Section {
                    NavigationLink("Someone who has died") { RememberedView() }
                } footer: {
                    FooterText("Kept in the vault, for the grown-ups. No AI is shown a story, except Apple's own on this device if you ask it to name a chapter. Nothing is learned from one, and it never shows outside Inglenook, on the Board or at home.")
                }
                .lookRows()
            }
        }
        .sheet(item: $starting) { StoryForm(subject: $0).talksInFront() }
        .pushedTitle("Stories")
        .lookPage()
    }
}

/// One story: play it, a chapter to keep, and its moments.
struct StoryView: View {
    @Environment(AppModel.self) private var model
    let storyID: FamilyStory.ID
    @State private var editing: StoryMomentForm.Subject?
    @State private var changing: StoryForm.Subject?
    /// Just kept from a suggestion, while Undo is offered.
    @State private var justKept: [StoryMoment.ID] = []
    @State private var problem: String?

    var body: some View {
        if model.mayKeepStories, let story = model.vault.stories.story(storyID) {
            list(story)
        } else {
            List { Section { Text("This story has been deleted.").foregroundStyle(Brand.inkMuted) }.lookRows() }
                .pushedTitle("Stories")
                .lookPage()
        }
    }

    private func list(_ story: FamilyStory) -> some View {
        let book = model.vault.stories
        let parts = book.parts(of: storyID)
        let mayChange = model.mayChange(story)
        return List {
            Section {
                if parts.allSatisfy({ $0.moments.isEmpty }) {
                    EmptyState(title: "Nothing in it yet", systemImage: "book.pages", message: "A few words and when it was are enough. A picture can be added too.")
                } else {
                    NavigationLink { StoryPlayView(storyID: storyID) } label: { Label("Play it", systemImage: "play.circle") }
                        .accessibilityHint("Reads it out, with its pictures")
                        .accessibilityIdentifier("story-play")
                }
                if mayChange {
                    Button("Add a moment", systemImage: "plus") { editing = StoryMomentForm.Subject(storyID: storyID) }
                        .accessibilityIdentifier("story-add")
                } else {
                    Text("The other parent shared this with you. Only they can change it.").foregroundStyle(Brand.inkMuted)
                }
                if let problem { NoticeRow(problem, kind: .problem) }
            }
            .lookRows()
            if mayChange { suggestion(story) }
            ForEach(parts) { part in
                Section {
                    ForEach(part.moments) { moment in
                        if mayChange {
                            Button { editing = StoryMomentForm.Subject(storyID: storyID, moment: moment) } label: { StoryMomentRow(moment: moment) }
                                .buttonStyle(.plain)
                                .accessibilityHint("Opens it, to change or take out")
                        } else {
                            StoryMomentRow(moment: moment)
                        }
                    }
                    if part.moments.isEmpty { Text("Nothing in this chapter yet").foregroundStyle(Brand.inkMuted) }
                } header: {
                    if !part.name.isEmpty { SectionHeader(part.name) } else if parts.count > 1 { SectionHeader("Not in a chapter") }
                }
                .lookRows()
            }
            Section {
                if mayChange {
                    NavigationLink("Chapters") { StoryChaptersView(storyID: storyID) }
                    Button("Title and who sees it", systemImage: "square.and.pencil") { changing = StoryForm.Subject(story: story) }
                }
                if !book.partsToLeave(of: storyID).isEmpty {
                    NavigationLink("Print or save it") { StoryLeaveView(storyID: storyID) }
                }
                if !mayChange {
                    Button("Take it off this device", role: .destructive) { model.changeStories { $0.delete(storyID) } }
                }
            }
            .lookRows()
        }
        .sheet(item: $editing) { StoryMomentForm(subject: $0).talksInFront() }
        .sheet(item: $changing) { StoryForm(subject: $0).talksInFront() }
        .pushedTitle(story.title)
        .lookPage()
    }

    /// One chapter it could have, from what is already kept. Only ever here, one at a time.
    @ViewBuilder private func suggestion(_ story: FamilyStory) -> some View {
        let book = model.vault.stories
        if !justKept.isEmpty {
            Section {
                NoticeRow("Kept", kind: .done)
                Button("Undo", systemImage: "arrow.uturn.backward") {
                    let ids = justKept
                    justKept = []
                    model.changeStories { $0.undo(kept: ids, in: storyID, now: Date()) }
                }
                .accessibilityHint("Takes the chapter out again")
            }
            .lookRows()
        } else if let next = book.suggestions(for: storyID, from: model.vault.storyHoldings, now: Date(), calendar: .current).first {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(next.line).font(.headline).foregroundStyle(Color.primary)
                    ForEach(next.moments.prefix(3)) { moment in
                        Text(StoryWords.line(moment)).font(.subheadline).foregroundStyle(Brand.inkMuted)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
                Button("Keep it") {
                    var kept: [StoryMoment.ID] = []
                    problem = model.changeStories { kept = try $0.keep(next, in: storyID, now: Date()) }
                    justKept = kept
                }
                .accessibilityIdentifier("story-keep")
                Button("Not this") { model.changeStories { $0.pass(next, in: storyID) } }
                    .accessibilityHint("It isn't suggested for this story again")
            } header: {
                SectionHeader("A chapter you could keep")
            }
            .lookRows()
        }
    }
}

/// One moment: when, what it was, the words, who said them and the picture, and nothing where there is nothing.
struct StoryMomentRow: View {
    let moment: StoryMoment
    /// "A year ago", on a look back.
    var when: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let when { Text(when).font(.subheadline.weight(.semibold)).foregroundStyle(Brand.tileInk) }
            Text(StoryWords.when(moment.when, calendar: .current)).font(.footnote).foregroundStyle(Brand.inkMuted)
            if !moment.title.isEmpty { Text(moment.title).font(.headline).foregroundStyle(Color.primary) }
            if !moment.words.isEmpty { Text(moment.words).foregroundStyle(Color.primary) }
            if let by = StoryWords.by(moment) { Text(by).font(.footnote).foregroundStyle(Brand.inkMuted) }
            if !moment.liked.isEmpty { Text(moment.liked).font(.subheadline).foregroundStyle(Color.primary) }
            if let picture = moment.picture { StoryPictureView(picture: picture, height: 180) }
            if moment.isQuiet { Text("Not brought up").font(.footnote).foregroundStyle(Brand.inkMuted) }
            if moment.justMe { Text("Just me").font(.footnote).foregroundStyle(Brand.inkMuted) }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// On a look back, beside a child's firsts.
struct StoryLookBackRow: View {
    let look: StoryLookBack

    var body: some View { StoryMomentRow(moment: look.moment, when: look.when) }
}

/// About this time in earlier years, in every story, on a tap.
struct StoryLookBackView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let found = model.mayKeepStories ? model.vault.lookBack(at: nil, now: Date(), calendar: .current).stories : []
        List {
            Section {
                if found.isEmpty {
                    EmptyState(title: "Nothing from about now", systemImage: "clock.arrow.circlepath", message: "What you keep now is here to look back at next year.")
                }
                ForEach(found) { StoryLookBackRow(look: $0) }
            } footer: {
                if !found.isEmpty { FooterText("From about this time of year.") }
            }
            .lookRows()
        }
        .pushedTitle("Looking back")
        .lookPage()
    }
}

/// A picture, drawn from where it is kept as it comes on screen and let go of when it leaves. One that isn't there takes
/// no room, and the words carry on without it. VoiceOver skips it: the words beside it say what there is to say.
struct StoryPictureView: View {
    @Environment(AppModel.self) private var model
    let picture: StoryPicture
    let height: CGFloat
    /// Told whether it could be shown, for the form.
    var onLoad: ((Bool) -> Void)?
    @State private var image: CGImage?

    var body: some View {
        VStack(spacing: 0) {
            if let image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: height)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            } else {
                Color.clear.frame(height: 0)
            }
        }
        .accessibilityHidden(true)
        .task(id: picture) {
            let found = await model.livePicture(picture, side: height * 3)
            guard !Task.isCancelled else { return }
            image = found
            onLoad?(found != nil)
        }
    }
}

// MARK: Forms

/// Starting a story of your own, or changing one's title and who sees it.
struct StoryForm: View {
    struct Subject: Identifiable {
        let id = UUID()
        var story: FamilyStory?
    }

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let subject: Subject
    @State private var title: String
    @State private var justMe: Bool
    @State private var isFamily = false
    @State private var people: Set<FamilyProfile.ID> = []
    @State private var problem: String?
    @State private var confirmingDelete = false

    init(subject: Subject) {
        self.subject = subject
        _title = State(initialValue: subject.story?.title ?? "")
        _justMe = State(initialValue: subject.story?.justMe ?? false)
    }

    /// Every box on the form, kept across a lock and put back (`KeptTyped`).
    private struct Typed: Codable, Equatable {
        var title: String
        var justMe: Bool
        var isFamily: Bool
        var people: Set<UUID>
    }

    private var typed: Typed {
        get { Typed(title: title, justMe: justMe, isFamily: isFamily, people: people) }
        nonmutating set {
            title = newValue.title
            justMe = newValue.justMe
            isFamily = newValue.isFamily
            people = newValue.people
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Such as Our summer", text: $title, axis: .vertical)
                        .accessibilityLabel("Title")
                        .accessibilityIdentifier("story-title")
                    if let problem { NoticeRow(problem, kind: .problem) }
                }
                .lookRows()
                if let story = subject.story { existing(story) } else { who }
            }
            .wayOut(keeping: Binding(get: { typed }, set: { typed = $0 }), as: .story, of: subject.story?.id.uuidString) { $0.title }
            .saveButton(missing: nil, action: save)
            .lookPage()
            .navigationTitle(subject.story == nil ? "A story" : "Change it")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 440)
        #endif
    }

    private var who: some View {
        Section {
            Toggle("The whole family", isOn: $isFamily)
            if !isFamily {
                ForEach(StoryRules.whoItMayBeOf(model.vault.profiles)) { person in
                    Toggle(person.name, isOn: Binding(get: { people.contains(person.id) },
                                                      set: { on in if on { people.insert(person.id) } else { people.remove(person.id) } }))
                }
            }
        } header: {
            SectionHeader("Who it's about")
        } footer: {
            FooterText("Anyone else can be in the words. A story about another grown-up needs their own yes, on their own device.")
        }
        .lookRows()
    }

    @ViewBuilder private func existing(_ story: FamilyStory) -> some View {
        Section {
            if story.fromOther {
                Text("The other parent began this, so you both have it.").foregroundStyle(Brand.inkMuted)
            } else {
                Toggle("Just me", isOn: $justMe)
            }
        } footer: {
            if !story.fromOther { FooterText("A story marked Just me never goes to the other parent's phone. Pictures never go, whichever you choose.") }
        }
        .lookRows()
        Section {
            Button("Delete story", role: .destructive) { confirmingDelete = true }
                .confirmationDialog("Delete \(story.title)?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                    Button("Delete", role: .destructive) {
                        model.changeStories { $0.delete(story.id) }
                        dismiss()
                    }
                } message: {
                    Text(model.vault.family?.sharing.stories == true && !story.justMe
                        ? "Every moment in it goes, from the other parent's phone too. Firsts, days out and photos stay where they are."
                        : "Every moment in it goes. Firsts, days out and photos stay where they are.")
                }
        }
        .lookRows()
    }

    private func save() {
        let now = Date(), profiles = model.vault.profiles
        problem = model.changeStories { book in
            if let story = subject.story {
                try book.change(story.id, title: title, justMe: justMe, now: now)
            } else {
                // In the family's own order.
                let chosen = profiles.people.map(\.id).filter { people.contains($0) }
                try book.start(title, of: chosen, isFamily: isFamily, profiles: profiles, now: now)
            }
        }
        if problem == nil { dismiss() }
    }
}

/// Adding a moment, or changing one: words, when it was, and a picture if there is one. Any of the rest can be left.
struct StoryMomentForm: View {
    struct Subject: Identifiable {
        let id = UUID()
        /// Nil when it was said, and the story it is for may not be there yet.
        var storyID: FamilyStory.ID?
        var moment: StoryMoment?
        /// Said in the conversation, and not kept yet.
        var draft: StoryDraft?
    }

    @Environment(AppModel.self) private var model
    @Environment(HomeTalk.self) private var talk
    @Environment(\.dismiss) private var dismiss
    let subject: Subject
    /// Told once it is kept, so the turn it came from can say so.
    var onSaved: (() -> Void)?
    @State private var words: String
    @State private var title: String
    @State private var saidBy: String
    @State private var day: Date
    @State private var exactness: StoryWhen.Exactness
    @State private var chapterID: StoryChapter.ID?
    @State private var picture: StoryPicture?
    @State private var isQuiet: Bool
    @State private var justMe: Bool
    @State private var picked: PhotosPickerItem?
    @State private var pictureProblem: String?
    @State private var problem: String?

    init(subject: Subject, onSaved: (() -> Void)? = nil) {
        self.subject = subject
        self.onSaved = onSaved
        let moment = subject.moment, when = moment?.when ?? subject.draft?.when
        _words = State(initialValue: moment?.words ?? subject.draft?.words ?? "")
        _title = State(initialValue: moment?.title ?? "")
        _saidBy = State(initialValue: moment?.saidBy ?? subject.draft?.saidBy ?? "")
        _day = State(initialValue: when.flatMap { StoryWhen.start($0, calendar: .current) } ?? Date())
        _exactness = State(initialValue: when.map(StoryWhen.exactness) ?? .day)
        _chapterID = State(initialValue: moment?.chapterID)
        _picture = State(initialValue: moment?.picture)
        _isQuiet = State(initialValue: moment?.isQuiet ?? false)
        _justMe = State(initialValue: moment?.justMe ?? false)
    }

    /// Every box on the form, kept across a lock and put back (`KeptTyped`). The picture by its identifier, as the story keeps it.
    private struct Typed: Codable, Equatable {
        var words: String
        var title: String
        var saidBy: String
        var day: Date
        var exactness: String
        var chapterID: UUID?
        var picture: StoryPicture?
        var isQuiet: Bool
        var justMe: Bool
    }

    private var typed: Typed {
        get {
            Typed(words: words, title: title, saidBy: saidBy, day: day, exactness: exactness.rawValue, chapterID: chapterID, picture: picture,
                  isQuiet: isQuiet, justMe: justMe)
        }
        nonmutating set {
            words = newValue.words
            title = newValue.title
            saidBy = newValue.saidBy
            day = newValue.day
            exactness = StoryWhen.Exactness(rawValue: newValue.exactness) ?? .day
            chapterID = newValue.chapterID
            picture = newValue.picture
            isQuiet = newValue.isQuiet
            justMe = newValue.justMe
        }
    }

    var body: some View {
        let story = subject.storyID.flatMap { model.vault.stories.story($0) }
        NavigationStack {
            Form {
                Section {
                    TextField("What happened, in your words", text: $words, axis: .vertical)
                        .accessibilityLabel("The words")
                        .accessibilityIdentifier("moment-words")
                    TextField("Who said it, if someone did", text: $saidBy, axis: .vertical)
                        .accessibilityLabel("Who said it")
                    TextField("Where or what, if it helps", text: $title, axis: .vertical)
                        .accessibilityLabel("Where or what it was")
                    if let problem { NoticeRow(problem, kind: .problem) }
                } footer: {
                    FooterText("Kept as you write it. Nothing is added.")
                }
                .lookRows()
                Section {
                    Picker("I know", selection: $exactness) {
                        ForEach(StoryWhen.Exactness.allCases) { Text($0.label).tag($0) }
                    }
                    DatePicker(exactness == .day ? "Day" : "Any day in it", selection: $day, in: ...Date(), displayedComponents: .date)
                } footer: {
                    if exactness != .day { FooterText("It will say \(StoryWords.when(StoryWhen.of(day, exactness, calendar: .current), calendar: .current)).") }
                }
                .lookRows()
                pictureSection
                if let story, !story.chapters.isEmpty {
                    Section {
                        Picker("Chapter", selection: $chapterID) {
                            Text("None").tag(StoryChapter.ID?.none)
                            ForEach(story.chapters) { Text($0.name).tag(StoryChapter.ID?.some($0.id)) }
                        }
                    }
                    .lookRows()
                }
                Section {
                    Toggle("Don't bring this up again", isOn: $isQuiet)
                    if subject.moment?.fromOther != true { Toggle("Just me", isOn: $justMe) }
                } footer: {
                    FooterText("Don't bring this up again keeps it in the story, and leaves it out when you play it, look back or print it. Just me keeps it off the other parent's phone, and off paper.")
                }
                .lookRows()
                if let moment = subject.moment { place(moment) }
            }
            .wayOut(keeping: Binding(get: { typed }, set: { typed = $0 }), as: .storyMoment, of: subject.moment?.id.uuidString,
                    within: subject.storyID?.uuidString) { $0.words }
            .saveButton(missing: nil, action: save)
            .lookPage()
            .navigationTitle(subject.moment == nil ? "A moment" : "Change it")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 540)
        #endif
    }

    private var pictureSection: some View {
        Section {
            if let picture {
                StoryPictureView(picture: picture, height: 220) { found in
                    pictureProblem = found ? nil : "Inglenook can't show that picture now. It may be only in iCloud, or gone. The words stay either way."
                }
                Button("Take the picture off", role: .destructive) {
                    self.picture = nil
                    pictureProblem = nil
                }
            }
            if model.vault.policy.allows(.read, on: .photos) {
                // With the library, so a picked photo carries its Photos id. The photo itself is never handed over.
                PhotosPicker(selection: $picked, matching: .images, photoLibrary: .shared()) {
                    Label(picture == nil ? "Choose a photo" : "Choose another photo", systemImage: "photo.on.rectangle")
                }
                .accessibilityIdentifier("moment-photo")
                .onChange(of: picked) { _, item in choose(item) }
            } else {
                SourceSettingsLink(id: .photos) { Text("Switch on Photos to add a picture") }
            }
            if let pictureProblem { NoticeRow(pictureProblem, kind: .warning) }
        } header: {
            SectionHeader("Picture")
        } footer: {
            FooterText("The photo stays in Photos. Inglenook keeps only which one it is, and shows it from there.")
        }
        .lookRows()
    }

    private func choose(_ item: PhotosPickerItem?) {
        guard let item else { return }
        picked = nil
        guard let id = item.itemIdentifier else {
            pictureProblem = "Photos didn't say which photo that was, so it wasn't added."
            return
        }
        pictureProblem = nil
        picture = StoryPicture(.photos, id: id)
    }

    private func place(_ moment: StoryMoment) -> some View {
        Section {
            Button("Move it earlier", systemImage: "arrow.up") { model.changeStories { $0.move(moment.id, by: -1, now: Date()) } }
            Button("Move it later", systemImage: "arrow.down") { model.changeStories { $0.move(moment.id, by: 1, now: Date()) } }
            Button("Take it out", role: .destructive) {
                model.changeStories { $0.takeOut(moment.id) }
                dismiss()
            }
            .accessibilityIdentifier("moment-take-out")
        } footer: {
            FooterText(moment.source == nil ? "Taken out, it's gone." : "Taken out of the story, it stays where it came from.")
        }
        .lookRows()
    }

    private func save() {
        // Words about a hard time show the calm card, here as in the conversation, and nothing is made of them.
        if DistressCheck.spots(words) {
            talk.distressCard = DistressCardRequest()
            return
        }
        let calendar = Calendar.current, now = Date(), profiles = model.vault.profiles
        let draft = StoryMoment.Draft(when: StoryWhen.of(day, exactness, calendar: calendar), title: title, words: words, saidBy: saidBy, picture: picture,
                                      chapterID: chapterID, isQuiet: isQuiet, justMe: justMe)
        problem = model.changeStories { book in
            if let moment = subject.moment {
                try book.change(moment.id, to: draft, now: now, calendar: calendar)
            } else if let storyID = subject.storyID {
                try book.add(draft, to: storyID, now: now, calendar: calendar)
            } else if let target = subject.draft?.target {
                let story = try book.storyToAddTo(target, profiles: profiles, now: now)
                try book.add(draft, to: story.id, now: now, calendar: calendar)
            }
        }
        guard problem == nil else { return }
        onSaved?()
        dismiss()
    }
}

// MARK: Chapters

struct StoryChaptersView: View {
    @Environment(AppModel.self) private var model
    let storyID: FamilyStory.ID
    @State private var newName = ""
    @State private var problem: String?

    var body: some View {
        let story = model.mayKeepStories ? model.vault.stories.story(storyID) : nil
        List {
            Section {
                ForEach(story?.chapters ?? []) { chapter in
                    NavigationLink(chapter.name) { StoryChapterView(storyID: storyID, chapterID: chapter.id) }
                }
                AddRow("A chapter's name", text: $newName, addLabel: "Add chapter", add: add)
                if let problem { NoticeRow(problem, kind: .problem) }
            } footer: {
                FooterText("Open one to rename it or move it. A moment goes in a chapter on its own screen.")
            }
            .lookRows()
        }
        .pushedTitle("Chapters")
        .lookPage()
    }

    private func add() {
        let name = newName
        problem = model.changeStories { try $0.addChapter(name, to: storyID, now: Date()) }
        if problem == nil { newName = "" }
    }
}

/// One chapter: its name, with a suggestion from Apple's on-device model where it may give one, and its place.
struct StoryChapterView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let storyID: FamilyStory.ID
    let chapterID: StoryChapter.ID
    @State private var name = ""
    @State private var isThinking = false
    @State private var note: String?
    @State private var problem: String?

    var body: some View {
        let story = model.mayKeepStories ? model.vault.stories.story(storyID) : nil
        let chapters = story?.chapters ?? []
        let index = chapters.firstIndex { $0.id == chapterID }
        let moments = model.vault.stories.moments(in: chapterID, of: storyID)
        Form {
            if let index {
                Section {
                    TextField("Name", text: $name, axis: .vertical)
                        .accessibilityLabel("The chapter's name")
                        .accessibilityIdentifier("chapter-name")
                    Button("Save the name") { save() }
                        .disabled(name == chapters[index].name)
                    if model.mayNameChapter(moments) {
                        Button(isThinking ? "Looking at the words" : "Suggest a name") { Task { await suggest(moments) } }
                            .disabled(isThinking)
                    }
                    if let note { NoticeRow(note) }
                    if let problem { NoticeRow(problem, kind: .problem) }
                } footer: {
                    if model.mayNameChapter(moments) { FooterText("A suggestion comes from Apple's own AI on this device, and uses only words that are in the chapter.") }
                }
                .lookRows()
                Section {
                    Button("Move it earlier", systemImage: "arrow.up") { move(-1) }.disabled(index == 0)
                    Button("Move it later", systemImage: "arrow.down") { move(1) }.disabled(index == chapters.count - 1)
                    Button("Take the chapter away", role: .destructive) {
                        model.changeStories { $0.removeChapter(chapterID, from: storyID, now: Date()) }
                        dismiss()
                    }
                } footer: {
                    FooterText("Its moments stay in the story.")
                }
                .lookRows()
            } else {
                Section { Text("This chapter has been taken away.").foregroundStyle(Brand.inkMuted) }.lookRows()
            }
        }
        .onAppear { if let index, name.isEmpty { name = chapters[index].name } }
        .pushedTitle("Chapter")
        .lookPage()
    }

    private func move(_ step: Int) { model.changeStories { $0.moveChapter(chapterID, in: storyID, by: step, now: Date()) } }

    private func save() {
        problem = model.changeStories { try $0.rename(chapterID, in: storyID, to: name, now: Date()) }
        if problem == nil { note = "Saved." }
    }

    private func suggest(_ moments: [StoryMoment]) async {
        isThinking = true
        defer { isThinking = false }
        if let found = await model.chapterName(for: moments) {
            name = found
            note = "Change it as you like, then save it."
        } else {
            note = "It had no name to suggest."
        }
    }
}

// MARK: Someone who has died

struct RememberedView: View {
    @Environment(AppModel.self) private var model
    /// Asked once before it is marked, since a name is easy to touch by accident.
    private struct Asking: Identifiable {
        let name: String
        let profile: FamilyProfile.ID?
        var id: String { name }
    }

    @State private var name = ""
    @State private var problem: String?
    @State private var asking: Asking?

    var body: some View {
        let book = model.vault.stories
        let people = model.vault.profiles.people.filter { $0.id != model.vault.profiles.owner && !book.hasDied($0.id) }
        let others = model.vault.visitors.byName.map(\.name).filter { visitor in !book.remembered.contains { $0.name == visitor } }
        List {
            if !book.remembered.isEmpty {
                Section {
                    ForEach(book.remembered) { person in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(person.name).foregroundStyle(Color.primary)
                            Button("This was a mistake") { model.changeStories { $0.unmark(person.id) } }
                                .buttonStyle(.borderless)
                                .frame(minHeight: 44)
                                .accessibilityLabel("\(person.name), this was a mistake")
                        }
                    }
                } footer: {
                    FooterText("Everything you've kept of them is still in its story. Ask for it, and it's there.")
                }
                .lookRows()
            }
            Section {
                ForEach(people) { person in
                    Button(person.name) { asking = Asking(name: person.name, profile: person.id) }
                }
                ForEach(others, id: \.self) { visitor in
                    Button(visitor) { asking = Asking(name: visitor, profile: nil) }
                }
                AddRow("Someone else's name", text: $name, addLabel: "Save the name") {
                    save(name, nil)
                    if problem == nil { name = "" }
                }
                if let problem { NoticeRow(problem, kind: .problem) }
            } header: {
                SectionHeader("Who has died")
            } footer: {
                FooterText(StoryWords.remembering)
            }
            .lookRows()
        }
        .alert("Has \(asking?.name ?? "") died?", isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }), presenting: asking) { person in
            Button("Cancel", role: .cancel) {}
            Button("Yes") { save(person.name, person.profile) }
        } message: { _ in
            Text("Nothing you've kept is taken away.")
        }
        .pushedTitle("Someone who has died")
        .lookPage()
    }

    private func save(_ name: String, _ profile: FamilyProfile.ID?) {
        problem = model.changeStories { try $0.remember(name, profileID: profile) }
    }
}

/// A story of someone deleted from People: kept, made the family's, or deleted, and never lost without a word.
struct StoriesLeftBehindSection: View {
    @Environment(AppModel.self) private var model
    @State private var deleting: FamilyStory?

    var body: some View {
        let left = model.mayKeepStories ? model.vault.stories.leftBehind(profiles: model.vault.profiles) : []
        ForEach(left) { story in
            Section {
                Text("\(story.title) is still here, and someone in it isn't in People now. What would you like to do with it?")
                Button("Keep it as it is") { model.changeStories { $0.keep(story.id, now: Date()) } }
                Button("Make it the whole family's") { model.changeStories { $0.keep(story.id, asTheFamilys: true, now: Date()) } }
                Button("Delete it", role: .destructive) { deleting = story }
                    .confirmationDialog("Delete \(story.title)?", isPresented: Binding(get: { deleting?.id == story.id }, set: { if !$0 { deleting = nil } }),
                                        titleVisibility: .visible) {
                        Button("Delete", role: .destructive) { model.changeStories { $0.delete(story.id) } }
                    } message: {
                        Text(model.vault.family?.sharing.stories == true && !story.justMe
                            ? "Every moment in it goes, from the other parent's phone too. It can't be put back, except from an encrypted copy you saved."
                            : "Every moment in it goes. It can't be put back, except from an encrypted copy you saved.")
                    }
            }
            .lookRows()
        }
    }
}

// MARK: Under a turn in the conversation

/// What goes under a turn about a story: Undo, the form when it isn't clear when, or the way to it.
struct StoryTurnRows: View {
    @Environment(AppModel.self) private var model
    let turn: StoryTurn
    @State private var isSettled = false
    @State private var form: StoryMomentForm.Subject?

    var body: some View {
        switch turn {
        case .kept(let id, let began):
            if let moment = model.vault.stories.moment(id) {
                Button("Add a picture or more", systemImage: "square.and.pencil") { form = StoryMomentForm.Subject(storyID: moment.storyID, moment: moment) }
                    .accessibilityHint("Opens it, to change or add to")
                    .sheet(item: $form) { StoryMomentForm(subject: $0).talksInFront() }
                Button("Undo", systemImage: "arrow.uturn.backward") {
                    model.changeStories { book in
                        book.takeOut(id)
                        // Begun for this alone, it goes too.
                        if let began, book.parts(of: began).allSatisfy({ $0.moments.isEmpty }) { book.delete(began) }
                    }
                }
                .accessibilityHint("Takes it out of the story")
            } else {
                Text("Taken out").foregroundStyle(Brand.inkMuted)
            }
        case .waiting(let draft):
            if isSettled {
                NoticeRow("Kept", kind: .done)
            } else {
                Button("Keep it", systemImage: "plus") { form = StoryMomentForm.Subject(storyID: model.vault.stories.story(for: draft.target)?.id, draft: draft) }
                    .accessibilityHint("Opens the form, to check before it's kept")
                    .sheet(item: $form) { StoryMomentForm(subject: $0, onSaved: { isSettled = true }).talksInFront() }
            }
        case .look(let ids):
            ForEach(stories(of: ids)) { story in
                NavigationLink("See \(story.title)") { StoryView(storyID: story.id) }
            }
        case .story(let id):
            if let story = model.vault.stories.story(id) {
                if !model.vault.stories.partsToPlay(of: id).isEmpty {
                    NavigationLink { StoryPlayView(storyID: id) } label: { Label("Play it", systemImage: "play.circle") }
                }
                NavigationLink("See \(story.title)") { StoryView(storyID: id) }
            }
        case .takeOut(let id):
            if model.vault.stories.moment(id) == nil {
                Text("Taken out").foregroundStyle(Brand.inkMuted)
            } else {
                Button("Take it out", role: .destructive) { model.changeStories { $0.takeOut(id) } }
            }
        case .reworded(let id, let before):
            if isSettled {
                NoticeRow("Put back", kind: .done)
            } else if model.vault.stories.moment(id) != nil {
                Button("Undo", systemImage: "arrow.uturn.backward") {
                    if model.changeStories({ try $0.reword(id, before, now: Date(), calendar: .current) }) == nil { isSettled = true }
                }
                .accessibilityHint("Puts the words back as they were")
            }
        case .plain:
            EmptyView()
        }
    }

    /// The stories these are in, each once.
    private func stories(of ids: [StoryMoment.ID]) -> [FamilyStory] {
        let found = Set(ids.compactMap { model.vault.stories.moment($0)?.storyID })
        return model.vault.stories.stories.filter { found.contains($0.id) }
    }
}

// MARK: What Inglenook knows, and Family

/// What Inglenook knows: every story, to see, change and delete, and who was marked as having died (rule 6). On a
/// child's own device only that there is something, with Delete.
struct StoriesKnownSection: View {
    @Environment(AppModel.self) private var model
    @State private var confirmingDelete = false

    var body: some View {
        let book = model.vault.stories
        if book.withoutOthers != .empty {
            Section {
                if model.mayKeepStories {
                    ForEach(book.stories) { story in NavigationLink(story.title) { StoryView(storyID: story.id) } }
                    if !book.remembered.isEmpty { NavigationLink("Someone who has died") { RememberedView() } }
                } else {
                    Text("Kept for the grown-ups, and out of sight on a child's own device")
                }
                Button("Delete all of it", role: .destructive) { confirmingDelete = true }
                    .confirmationDialog("Delete every story?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                        Button("Delete", role: .destructive) { model.update { $0.stories.deleteAll() } }
                    } message: {
                        Text((model.vault.family?.sharing.stories == true ? "What you share goes from the other parent's phone too. " : "")
                             + "They can't be put back, except from an encrypted copy you saved. Firsts, days out and photos stay where they are.")
                    }
            } header: {
                SectionHeader("Stories")
            } footer: {
                FooterText("What you said or typed, when it was, who said it, and which photo goes with it, never the photo. Also what you took out or didn't want in a story, as identifiers, so it isn't suggested again. Nothing is learned from these, and they never show outside Inglenook.")
            }
            .lookRows()
        }
    }
}

/// What Inglenook knows: that something here is someone else's Just me, and out of sight, with a way to say whose it is
/// when nothing does (rule 6). It is never listed, and a child's own device can't claim it.
struct JustMeAsideKnownSection: View {
    @Environment(AppModel.self) private var model
    @State private var confirmingDelete = false
    @State private var asking = false
    @State private var refused = false

    var body: some View {
        let aside = model.vault.justMeAside
        if !aside.isEmpty {
            Section {
                ForEach(aside) { one in Text(one.words) }
                if model.isGrownUpsDevice, aside.contains(where: { $0.person == nil }) {
                    Button("They're mine") { ask { await model.claimJustMe() } }
                        .disabled(asking)
                        .accessibilityHint("Puts them back with your firsts and stories")
                }
                Button("Delete them", role: .destructive) { confirmingDelete = true }
                    .disabled(asking)
                    .confirmationDialog("Delete what someone marked Just me?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                        Button("Delete", role: .destructive) { ask { await model.deleteJustMeAside() } }
                    } message: {
                        Text("It goes from this device for good. It can't be put back, except from an encrypted copy.")
                    }
                if refused { NoticeRow(OwnerChange.refused, kind: .problem) }
            } header: {
                SectionHeader("Just me")
            } footer: {
                FooterText("They came in an encrypted copy, or \u{201C}You are\u{201D} was changed in Settings, People. They show again once \u{201C}You are\u{201D} is the person who wrote them. That, putting them back or deleting them asks for Face ID, Touch ID or your passcode.")
            }
            .lookRows()
        }
    }

    private func ask(_ step: @escaping () async -> Bool) {
        guard !asking else { return }
        asking = true
        refused = false
        Task {
            refused = await !step()
            asking = false
        }
    }
}

/// Family, Stories: off until each parent switches it on.
struct FamilyStoriesChoiceSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Section {
            Toggle("Share stories", isOn: Binding(get: { model.vault.family?.sharing.stories == true },
                                                  set: { on in Task { await model.setFamilyStories(on) } }))
        } header: {
            SectionHeader("Stories")
        } footer: {
            FooterText("Each child's story, the same on both phones once you both switch it on. Your own and the family's go only when you turn off Just me in them. Pictures never go, and nor does anything marked Just me or with a health detail in it. Switched off, nothing more is shared or taken back, so what the other phone has stays there.")
        }
        .lookRows()
    }
}

/// One of these screens as it is with something in it, for a shot (`SettingsScreen`).
struct StoriesShot: View {
    enum Part { case story, moment, newStory, play, save, chapters }

    @Environment(AppModel.self) private var model
    let part: Part
    @State private var showing = true

    var body: some View {
        if let story = model.vault.stories.stories.first {
            switch part {
            case .story: StoryView(storyID: story.id)
            case .moment:
                StoryView(storyID: story.id).sheet(isPresented: $showing) {
                    StoryMomentForm(subject: StoryMomentForm.Subject(storyID: story.id, moment: model.vault.stories.parts(of: story.id).last?.moments.first)).talksInFront()
                }
            case .newStory: StoriesView().sheet(isPresented: $showing) { StoryForm(subject: StoryForm.Subject()).talksInFront() }
            case .play: StoryPlayView(storyID: story.id, startsByItself: false)
            case .save: StoryLeaveView(storyID: story.id)
            case .chapters: StoryChaptersView(storyID: story.id)
            }
        }
    }
}
