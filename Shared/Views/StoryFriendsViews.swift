import CoreGraphics
import InglenookCore
import PhotosUI
import SwiftUI

// Story friends (`StoryFriends`): made together on a grown-up's device, the grown-up holding it and the child doing
// the inventing. Nothing here fills in an answer or suggests one.

/// Bedtime stories: make one, the ones made, then every friend in the order they were made and the three ways to begin another.
struct StoryFriendsView: View {
    @Environment(AppModel.self) private var model
    @State private var making: StoryFriendForm.Subject?
    @State private var opened: HomeStory.ID?

    var body: some View {
        List {
            if !model.mayKeepStoryFriends {
                Section { NoticeRow("This is for the grown-ups, on their own devices.") }.lookRows()
            } else {
                let friends = model.vault.storyFriends.friends
                HomeStoriesSection(makeFriend: { making = StoryFriendForm.Subject(start: .telling) }, opened: $opened)
                Section {
                    if friends.isEmpty {
                        EmptyState(title: "No friends yet", systemImage: "face.smiling",
                                   message: "Make one below. You hold the phone, and they do the inventing.")
                    }
                    ForEach(friends) { friend in
                        NavigationLink { StoryFriendCard(friendID: friend.id) } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                if let drawing = friend.drawing { StoryDrawingView(id: drawing, height: 100) }
                                Text(friend.title).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                } header: {
                    SectionHeader("Story friends")
                } footer: {
                    FooterText("Made together: you hold the phone, they do the inventing.")
                }
                .lookRows()
                Section {
                    ForEach(FriendQuestions.Start.allCases) { start in
                        Button(start.words, systemImage: Self.symbol(start)) { making = StoryFriendForm.Subject(start: start) }
                            .accessibilityIdentifier("friend-start-\(start.rawValue)")
                    }
                } header: {
                    SectionHeader("Make a friend")
                } footer: {
                    FooterText("Their words are kept as they say them. An AI is told what a friend is like only when you make a story, and sees a drawing only if you send it for a painted picture.")
                }
                .lookRows()
            }
        }
        .navigationDestination(item: $opened) { HomeStoryPage(storyID: $0) }
        .sheet(item: $making) { StoryFriendForm(subject: $0).talksInFront() }
        .pushedTitle("Bedtime stories")
        .lookPage()
    }

    private static func symbol(_ start: FriendQuestions.Start) -> String {
        switch start {
        case .telling: "bubble.left"
        case .drawing: "pencil.tip"
        case .silly: "face.smiling"
        }
    }
}

/// A drawing, read from its sealed file as it comes on screen. One that isn't there takes no room.
struct StoryDrawingView: View {
    @Environment(AppModel.self) private var model
    let id: ItemPicture.ID
    let height: CGFloat
    var label = "Their drawing"
    @State private var image: CGImage?

    var body: some View {
        VStack(spacing: 0) {
            if let image {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: height)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .accessibilityElement()
                    .accessibilityLabel(label)
                    .accessibilityAddTraits(.isImage)
            } else {
                Color.clear.frame(height: 0)
            }
        }
        .frame(maxWidth: .infinity)
        // Nothing to hear until there is a picture to see: VoiceOver stopped on the empty row.
        .accessibilityHidden(image == nil)
        .task(id: id) {
            let found = await model.storyDrawing(id, longestSide: Int(height * 3))
            guard !Task.isCancelled else { return }
            image = found
        }
    }
}

/// One friend: the drawing, what was said, what never changes and what they remember.
struct StoryFriendCard: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let friendID: StoryFriend.ID
    @State private var changing: StoryFriendForm.Subject?
    @State private var confirmingDelete = false
    @State private var problem: String?

    var body: some View {
        let friend = model.mayKeepStoryFriends ? model.vault.storyFriends.friend(friendID) : nil
        List {
            if let friend { card(friend) } else {
                Section { Text("They have been deleted.") }.lookRows()
            }
        }
        .sheet(item: $changing) { StoryFriendForm(subject: $0).talksInFront() }
        .pushedTitle(friend?.title ?? "Story friend")
        .lookPage()
    }

    @ViewBuilder private func card(_ friend: StoryFriend) -> some View {
        Section {
            if let drawing = friend.drawing { StoryDrawingView(id: drawing, height: 320) }
            Button(friend.drawing == nil ? "Add their drawing" : "Change the drawing", systemImage: "pencil.tip") {
                change(friend, .drawing)
            }
            .accessibilityIdentifier("friend-change-drawing")
        }
        .lookRows()
        if model.offersStoryPictures || friend.painted != nil || friend.paintedToSee != nil {
            StoryPaintRows(subject: .friend(friend.id), agreed: friend.painted, toSee: friend.paintedToSee, drawing: friend.drawing, label: "\(friend.title), painted")
        }
        Section {
            ForEach(FriendQuestions.order(.telling)) { question in
                Button { change(friend, .question(question)) } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(FriendQuestions.words(for: question)).font(.subheadline).foregroundStyle(Brand.inkMuted)
                        Text(friend.answers[question] ?? (friend.notYet.contains(question) ? "I don't know yet" : "Not asked yet"))
                            .foregroundStyle(Color.primary)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .accessibilityHint("Changes it")
            }
        } footer: {
            FooterText("Tap one to change it.")
        }
        .lookRows()
        if !friend.isSettled {
            Section {
                Button("Yes, that's them", systemImage: "checkmark") {
                    problem = model.changeStoryFriends { try $0.change(friend.id, now: Date()) { $0.isSettled = true } }
                }
                .accessibilityIdentifier("friend-settle")
                if let problem { NoticeRow(problem, kind: .problem) }
            } header: {
                SectionHeader("Is that them?")
            } footer: {
                FooterText("Or change something above, one thing at a time.")
            }
            .lookRows()
        } else {
            lines("What never changes", friend.neverChanges, friend: friend, step: .neverChanges,
                  footer: "Things that are true in every story, such as one red welly, left foot.")
        }
        lines("Things they remember", friend.remembers, friend: friend, step: .remembers, footer: "Nothing yet unless you write it here.")
        if !model.firstsChildren.isEmpty {
            Section {
                Picker("Made by", selection: Binding(get: { friend.madeBy }, set: { child in
                    problem = model.changeStoryFriends { try $0.change(friend.id, now: Date()) { $0.madeBy = child } }
                })) {
                    Text("Nobody").tag(FamilyProfile.ID?.none)
                    ForEach(model.firstsChildren) { Text($0.name).tag(FamilyProfile.ID?.some($0.id)) }
                }
                if friend.madeBy != nil {
                    Toggle("Others may use them in stories", isOn: Binding(get: { friend.othersMayUse }, set: { on in
                        problem = model.changeStoryFriends { try $0.change(friend.id, now: Date()) { $0.othersMayUse = on } }
                    }))
                    .accessibilityIdentifier("friend-others-may-use")
                }
            } footer: {
                if friend.madeBy != nil { FooterText("For a brother or sister's story. Ask whoever made them first.") }
            }
            .lookRows()
        }
        Section {
            DangerButton("Delete friend") { confirmingDelete = true }
                .confirmationDialog("Delete \(friend.title)?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                    Button("Delete", role: .destructive) {
                        model.deleteStoryFriend(friend.id)
                        dismiss()
                    }
                } message: {
                    Text("Their drawing goes with them, and any painted picture. It can't be put back.")
                }
        }
        .lookRows()
    }

    private func lines(_ title: String, _ lines: [String], friend: StoryFriend, step: StoryFriendForm.Step, footer: String) -> some View {
        Section {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                Text(line).fixedSize(horizontal: false, vertical: true)
            }
            Button(lines.isEmpty ? "Write one" : "Change these", systemImage: "square.and.pencil") { change(friend, step) }
                .accessibilityIdentifier(step == .remembers ? "friend-remembers" : "friend-never-changes")
        } header: {
            SectionHeader(title)
        } footer: {
            FooterText(footer)
        }
        .lookRows()
    }

    private func change(_ friend: StoryFriend, _ step: StoryFriendForm.Step) {
        changing = StoryFriendForm.Subject(friend: friend, step: step)
    }
}

/// Making a friend one question at a time, or changing one thing about one.
struct StoryFriendForm: View {
    enum Step: Codable, Equatable {
        case question(StoryFriend.Question)
        case drawing, review, neverChanges, remembers
    }

    struct Subject: Identifiable {
        let id = UUID()
        /// Nil for a new one.
        var friend: StoryFriend?
        /// Which one thing is being changed. A new one goes through them all.
        var step: Step?
        var start = FriendQuestions.Start.telling
    }

    /// Every box on the form, kept across a lock and put back (`KeptTyped`). Words a grown-up hasn't said to keep,
    /// of the kind `StoryWorry` notices, are left out of what is written. Where you are in it isn't a change.
    fileprivate struct Typed: Codable, Equatable {
        var answers: [String: String] = [:]
        var notYet: Set<String> = []
        var neverChanges: [String] = []
        var remembers: [String] = []
        var drawing: UUID?
        var madeBy: UUID?
        var step = Step.review
        var start = FriendQuestions.Start.telling
        var cleared: Set<String> = []

        enum CodingKeys: String, CodingKey { case answers, notYet, neverChanges, remembers, drawing, madeBy, step, start }

        init() {}

        func encode(to encoder: Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(answers.filter { mayWrite($0.value) }, forKey: .answers)
            try c.encode(notYet, forKey: .notYet)
            try c.encode(neverChanges.filter(mayWrite), forKey: .neverChanges)
            try c.encode(remembers.filter(mayWrite), forKey: .remembers)
            try c.encodeIfPresent(drawing, forKey: .drawing)
            try c.encodeIfPresent(madeBy, forKey: .madeBy)
            try c.encode(step, forKey: .step)
            try c.encode(start, forKey: .start)
        }

        func mayWrite(_ words: String) -> Bool { cleared.contains(words) || !StoryWorry.found(in: words) }

        static func == (a: Typed, b: Typed) -> Bool {
            a.answers == b.answers && a.notYet == b.notYet && a.neverChanges == b.neverChanges && a.remembers == b.remembers
                && a.drawing == b.drawing && a.madeBy == b.madeBy
        }
    }

    /// The boxes, held where the sketchpad can put a drawing in them as Inglenook locks and it is read at once.
    @MainActor @Observable fileprivate final class Boxes {
        var typed: Typed
        init(_ typed: Typed) { self.typed = typed }
    }

    private enum Over: Identifiable {
        case camera, crop, pad, help
        var id: Self { self }
    }

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let subject: Subject
    @State private var boxes: Boxes
    /// The words a grown-up is being asked about.
    @State private var worry: String?
    @State private var problem: String?
    @State private var over: Over?
    @State private var chosen: PhotosPickerItem?
    @State private var whole: FoodPhotoOnDevice.Drawn?

    init(subject: Subject) {
        self.subject = subject
        var typed = Typed()
        typed.start = subject.start
        if let friend = subject.friend {
            typed.answers = Dictionary(uniqueKeysWithValues: friend.answers.map { ($0.key.rawValue, $0.value) })
            typed.notYet = Set(friend.notYet.map(\.rawValue))
            typed.neverChanges = friend.neverChanges
            typed.remembers = friend.remembers
            typed.drawing = friend.drawing
            typed.madeBy = friend.madeBy
        }
        typed.step = subject.step ?? Self.steps(subject.start).first ?? .review
        if [.neverChanges, .remembers].contains(typed.step) {
            // A box ready to write in.
            if typed.step == .neverChanges, typed.neverChanges.isEmpty { typed.neverChanges = [""] }
            if typed.step == .remembers, typed.remembers.isEmpty { typed.remembers = [""] }
        }
        _boxes = State(initialValue: Boxes(typed))
    }

    private static func steps(_ start: FriendQuestions.Start) -> [Step] {
        let questions = FriendQuestions.order(start).map(Step.question)
        return start == .drawing ? [.drawing] + questions + [.review] : questions + [.drawing, .review]
    }

    private var isNew: Bool { subject.friend == nil }
    private var step: Step { boxes.typed.step }

    var body: some View {
        NavigationStack {
            Form {
                switch step {
                case .question(let question): asking(question)
                case .drawing: drawing
                case .review: review
                case .neverChanges: writing(\.neverChanges, most: StoryFriend.mostNeverChanges, title: "What never changes")
                case .remembers: writing(\.remembers, most: StoryFriend.mostRemembers, title: "Things they remember")
                }
                if worry != nil { worried }
                if let problem { Section { NoticeRow(problem, kind: .problem) }.lookRows() }
                if isNew { moving }
            }
            .wayOut(keeping: Binding(get: { boxes.typed }, set: { boxes.typed = $0 }), as: .storyFriend,
                    of: subject.friend?.id.uuidString) { typed in
                typed.answers[StoryFriend.Question.name.rawValue].flatMap { typed.mayWrite($0) ? $0 : nil } ?? ""
            }
            .saveButton(missing: nil) { save() }
            .lookPage()
            .navigationTitle(isNew ? "Make a friend" : "Change it")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            // The camera is iOS's own, with nothing of Inglenook's drawn in it.
            .sheet(item: $over) { shown in
                if shown == .camera { sheet(shown) } else { sheet(shown).talksInFront() }
            }
            .onChange(of: chosen) { _, picked in
                guard let picked else { return }
                chosen = nil
                Task { await read(try? await picked.loadTransferable(type: Data.self)) }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 520)
        #endif
    }

    // MARK: One question

    private func asking(_ question: StoryFriend.Question) -> some View {
        Section {
            Text(FriendQuestions.words(for: question))
                .font(.title2.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            TextField("In their words", text: Binding(get: { boxes.typed.answers[question.rawValue] ?? "" }, set: { words in
                boxes.typed.answers[question.rawValue] = words.isEmpty ? nil : words
                if !words.isEmpty { boxes.typed.notYet.remove(question.rawValue) }
            }), axis: .vertical)
                .font(.title3)
                .accessibilityLabel(FriendQuestions.words(for: question))
                .accessibilityIdentifier("friend-answer")
            Button("I don't know yet", systemImage: boxes.typed.notYet.contains(question.rawValue) ? "checkmark" : "questionmark") {
                boxes.typed.answers[question.rawValue] = nil
                boxes.typed.notYet.insert(question.rawValue)
                if isNew { forward() }
            }
            .accessibilityIdentifier("friend-dont-know")
        } footer: {
            if question == .name {
                FooterText(StoryFriend.nameFound(in: boxes.typed.answers[question.rawValue] ?? "").map { "In a story they'll be called \($0). The rest is kept too." }
                           ?? "Just their name here. The next questions are about the rest of them.")
            }
        }
        .lookRows()
    }

    // MARK: The drawing

    private var drawing: some View {
        Section {
            if let id = boxes.typed.drawing { StoryDrawingView(id: id, height: 260) }
            #if os(iOS)
            Button("Draw it here", systemImage: "pencil.tip.crop.circle") { over = .pad }
                .accessibilityIdentifier("friend-draw")
            if PhotoTaker.canTake {
                Button("Take a photo", systemImage: "camera") { over = .camera }
            }
            #endif
            PhotosPicker(selection: $chosen, matching: .images) { Label("Choose a photo", systemImage: "photo").tapHeight() }
            if boxes.typed.drawing != nil {
                DangerButton("Remove the drawing") { boxes.typed.drawing = nil }
            }
        } header: {
            SectionHeader("Their drawing")
        } footer: {
            FooterText("A photo is kept small, without where or when it was taken, and only on this device.")
        }
        .lookRows()
    }

    @ViewBuilder private func sheet(_ over: Over) -> some View {
        switch over {
        case .camera:
            #if os(iOS)
            PhotoTaker { photo in
                self.over = nil
                Task { await read(photo) }
            }
            .ignoresSafeArea()
            #else
            EmptyView()
            #endif
        case .crop:
            FoodPhotoCropView(whole: whole, hint: "Drag the corners so only the drawing is left.") { keep(crop: $0) }
                .environment(model)
        case .pad:
            #if os(iOS)
            SketchPad { boxes.typed.drawing = $0 }
                .environment(model)
            #else
            EmptyView()
            #endif
        case .help:
            DistressCardView(carryOn: nil).environment(model)
        }
    }

    private func read(_ photo: Data?) async {
        guard let photo else { return }
        let mark = model.openMark
        let drawn = await FoodPhotoOnDevice.redraw(photo)
        guard model.stillOpen(mark) else { return }
        guard let drawn else {
            problem = AppModel.PictureProblem.unreadable.errorDescription
            return
        }
        whole = drawn
        over = .crop
    }

    private func keep(crop: CropBox) {
        guard let image = whole?.image else { return }
        let box = crop.pixels(width: image.width, height: image.height)
        whole = nil
        do {
            guard let part = image.cropping(to: CGRect(x: box.x, y: box.y, width: box.width, height: box.height)) else { return }
            boxes.typed.drawing = try model.sealStoryDrawing(part)
            problem = nil
        } catch {
            problem = error.localizedDescription
        }
    }

    // MARK: Is that them?

    @ViewBuilder private var review: some View {
        Section {
            if let id = boxes.typed.drawing { StoryDrawingView(id: id, height: 220) }
            ForEach(FriendQuestions.order(.telling)) { question in
                let said = boxes.typed.answers[question.rawValue]
                if said != nil || boxes.typed.notYet.contains(question.rawValue) {
                    Button { boxes.typed.step = .question(question) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(FriendQuestions.words(for: question)).font(.subheadline).foregroundStyle(Brand.inkMuted)
                            Text(said ?? "I don't know yet").foregroundStyle(Color.primary)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .accessibilityHint("Changes it")
                }
            }
            Button("Change the drawing", systemImage: "pencil.tip") { boxes.typed.step = .drawing }
        } header: {
            SectionHeader("Is that them?")
        } footer: {
            FooterText("To change something, tap it. One thing at a time.")
        }
        .lookRows()
        Section {
            if !model.firstsChildren.isEmpty {
                Picker("Made by", selection: Binding(get: { boxes.typed.madeBy }, set: { boxes.typed.madeBy = $0 })) {
                    Text("Nobody").tag(UUID?.none)
                    ForEach(model.firstsChildren) { Text($0.name).tag(UUID?.some($0.id)) }
                }
            }
            Button("Yes, that's them", systemImage: "checkmark") { save(settled: true) }
                .accessibilityIdentifier("friend-yes")
        }
        .lookRows()
    }

    // MARK: Lines

    private func writing(_ lines: WritableKeyPath<Typed, [String]>, most: Int, title: String) -> some View {
        Section {
            ForEach(boxes.typed[keyPath: lines].indices, id: \.self) { index in
                TextField("A short line", text: Binding(
                    get: { boxes.typed[keyPath: lines].indices.contains(index) ? boxes.typed[keyPath: lines][index] : "" },
                    set: { if boxes.typed[keyPath: lines].indices.contains(index) { boxes.typed[keyPath: lines][index] = $0 } }), axis: .vertical)
                    .accessibilityLabel("Line \(index + 1)")
                    .accessibilityIdentifier("friend-line")
            }
            if boxes.typed[keyPath: lines].count < most {
                Button("Add a line", systemImage: "plus") { boxes.typed[keyPath: lines].append("") }
            }
        } header: {
            SectionHeader(title)
        } footer: {
            FooterText("Up to \(most) lines. Empty one to take it out.")
        }
        .lookRows()
    }

    // MARK: Words to ask about

    private var worried: some View {
        Section {
            NoticeRow("Something they said may be worth asking about, gently, when it's just you.", kind: .warning)
            Button("Keep their words") {
                if let worry { boxes.typed.cleared.insert(worry) }
                worry = nil
            }
            .accessibilityIdentifier("friend-keep-words")
            Button("Leave them out") { leaveOut() }
                .accessibilityIdentifier("friend-leave-words")
            Button("Who can help") { over = .help }
        } footer: {
            FooterText("Nothing is noted about this, and nothing is sent.")
        }
        .lookRows()
    }

    private func leaveOut() {
        guard let words = worry else { return }
        boxes.typed.answers = boxes.typed.answers.filter { $0.value != words }
        boxes.typed.neverChanges.removeAll { $0 == words }
        boxes.typed.remembers.removeAll { $0 == words }
        worry = nil
    }

    /// Whether these may go on. When they may not, the grown-up is asked first.
    private func mayGoOn(_ words: [String]) -> Bool {
        worry = words.first { !boxes.typed.mayWrite($0) }
        return worry == nil
    }

    /// The words on the step in front.
    private var wordsHere: [String] {
        switch step {
        case .question(let question): boxes.typed.answers[question.rawValue].map { [$0] } ?? []
        case .neverChanges: boxes.typed.neverChanges
        case .remembers: boxes.typed.remembers
        case .drawing, .review: []
        }
    }

    // MARK: Moving on and saving

    private var moving: some View {
        Section {
            if step != .review {
                Button("Next", systemImage: "arrow.right") { forward() }
                    .accessibilityIdentifier("friend-next")
            }
            if let index = Self.steps(boxes.typed.start).firstIndex(of: step), index > 0 {
                Button("Back", systemImage: "arrow.left") {
                    if mayGoOn(wordsHere) { boxes.typed.step = Self.steps(boxes.typed.start)[index - 1] }
                }
            }
        }
        .lookRows()
    }

    private func forward() {
        guard mayGoOn(wordsHere) else { return }
        let steps = Self.steps(boxes.typed.start)
        guard let index = steps.firstIndex(of: step), index + 1 < steps.count else { return }
        boxes.typed.step = steps[index + 1]
    }

    private func save(settled: Bool = false) {
        let typed = boxes.typed
        let words = isNew ? Array(typed.answers.values) : wordsHere
        guard mayGoOn(words) else { return }
        let before = subject.friend
        problem = model.changeStoryFriends { friends in
            if let before {
                // Only what was being changed, so a form put back a while later undoes nothing else.
                try friends.change(before.id, now: Date()) { friend in
                    switch typed.step {
                    case .question(let question):
                        if typed.notYet.contains(question.rawValue) { friend.dontKnowYet(question) }
                        else { friend.say(typed.answers[question.rawValue] ?? "", to: question) }
                    case .drawing: friend.drawing = typed.drawing
                    case .neverChanges: friend.neverChanges = typed.neverChanges
                    case .remembers: friend.remembers = typed.remembers
                    case .review: break
                    }
                }
            } else {
                var friend = StoryFriend(now: Date())
                for question in StoryFriend.Question.allCases {
                    if typed.notYet.contains(question.rawValue) { friend.dontKnowYet(question) }
                    else { friend.say(typed.answers[question.rawValue] ?? "", to: question) }
                }
                friend.drawing = typed.drawing
                friend.madeBy = typed.madeBy
                friend.isSettled = settled
                try friends.add(friend)
            }
        }
        guard problem == nil else { return }
        if let old = before?.drawing, old != typed.drawing { model.dropStoryDrawings([old]) }
        dismiss()
    }
}

/// What Inglenook knows: the friends, to open or delete (rule 6).
struct StoryFriendsKnownSection: View {
    @Environment(AppModel.self) private var model
    @State private var confirmingDelete = false

    var body: some View {
        let book = model.vault.storyFriends
        if book != .empty {
            Section {
                if model.mayKeepStoryFriends {
                    ForEach(book.friends) { friend in NavigationLink(friend.title) { StoryFriendCard(friendID: friend.id) } }
                    ForEach(book.toRead + book.shelf) { story in
                        NavigationLink { HomeStoryPage(storyID: story.id) } label: {
                            ValueRow(story.title, value: story.state == .ready ? "A story" : "Waiting for you to read")
                        }
                    }
                    ForEach(model.firstsChildren.filter { book.leaveOut[$0.id] != nil }) { child in
                        NavigationLink { StoryLeaveOutView(childID: child.id) } label: {
                            ValueRow("Left out of \(Possessive.of(child.name)) stories", value: book.leaveOut[child.id, default: []].joined(separator: ", "))
                        }
                    }
                } else {
                    Text("Kept for the grown-ups, and out of sight on a child's own device")
                }
                DangerButton("Delete all of it") { confirmingDelete = true }
                    .confirmationDialog("Delete every story friend and story?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                        Button("Delete", role: .destructive) { model.deleteAllStoryFriends() }
                    } message: {
                        Text("Their drawings go with them. They can't be put back.")
                    }
            } header: {
                SectionHeader("Story friends and story books")
            } footer: {
                FooterText("What was said or typed about each friend, their drawing, the stories they are in, and what to leave out for each child. On this device only.")
            }
            .lookRows()
        }
    }
}

/// Story friends for a launch argument (`SettingsScreen`): the list, or with "-InglenookStoryFriendsPart" an invented
/// friend's card, the maker or the sketchpad.
struct StoryFriendsShot: View {
    @Environment(AppModel.self) private var model
    @State private var showing = true

    private var part: String? {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        guard let flag = arguments.firstIndex(of: "-InglenookStoryFriendsPart"), flag + 1 < arguments.count else { return nil }
        return arguments[flag + 1]
        #else
        return nil
        #endif
    }

    var body: some View {
        switch part {
        case "card": card
        case "maker": StoryFriendsView().sheet(isPresented: $showing) { StoryFriendForm(subject: StoryFriendForm.Subject()).talksInFront() }
        #if os(iOS)
        case "pad": StoryFriendsView().sheet(isPresented: $showing) { SketchPad { _ in }.talksInFront() }
        #endif
        default: StoryFriendsView()
        }
    }

    private var card: some View {
        Group {
            if let friend = model.vault.storyFriends.friends.first { StoryFriendCard(friendID: friend.id) } else { Color.clear }
        }
        .task {
            guard model.vault.storyFriends.friends.isEmpty else { return }
            model.changeStoryFriends { friends in
                var friend = StoryFriend(now: Date())
                friend.say("Juno", to: .name)
                friend.say("a hedgehog who drives a bus", to: .kind)
                friend.dontKnowYet(.pocket)
                friend.neverChanges = ["one red welly, left foot"]
                friend.isSettled = true
                friend.drawing = UUID()
                try friends.add(friend)
            }
        }
    }
}
