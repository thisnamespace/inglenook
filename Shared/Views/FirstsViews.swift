import InglenookCore
import SwiftUI

// Firsts, and questions to ask (agreed by Michael, 30 Dec 2026): a private place for each child, for the parents.
// Reached from Home's More menu, Settings, People and What Inglenook knows, or by saying it. Nothing here counts,
// scores or compares, and no screen says what should have happened. Printed or shared only by the person's own tap.

/// Both halves over home, with a way out.
struct FirstsSheet: View {
    var body: some View {
        NavigationStack {
            FirstsView().wayOut(.close)
        }
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 560)
        #endif
    }
}

/// Each child's firsts, and the questions waiting to be asked.
struct FirstsView: View {
    @Environment(AppModel.self) private var model
    @State private var adding: FirstForm.Subject?
    @State private var asking: QuestionForm.Subject?

    var body: some View {
        let children = model.firstsChildren
        let waiting = model.vault.firsts.waiting().count
        List {
            if !model.mayKeepFirsts {
                Section { NoticeRow("This is for the grown-ups, on their own devices.") }.lookRows()
            } else {
                Section {
                    if children.isEmpty {
                        EmptyState(title: "Who is it for?", systemImage: "book.closed",
                                   message: "Add a child in Settings, People, and you can keep the things they do for the first time.")
                        NavigationLink("Open People") { PeopleView() }
                    } else {
                        ForEach(children) { child in
                            NavigationLink(child.name) { ChildFirstsView(childID: child.id) }
                        }
                        Button("Add a first", systemImage: "plus") { adding = FirstForm.Subject() }
                            .accessibilityIdentifier("firsts-add")
                    }
                    ForEach(model.vault.firsts.childrenLeftBehind(profiles: model.vault.profiles), id: \.self) { child in
                        NavigationLink("Someone who isn't in People now") { ChildFirstsView(childID: child) }
                    }
                } header: {
                    SectionHeader("Firsts")
                } footer: {
                    FooterText("Or say it: \u{201C}\(children.first?.name ?? "Ottilie") took her first steps today.\u{201D}")
                }
                .lookRows()
                Section {
                    NavigationLink { QuestionsView(who: nil) } label: { ValueRow("Questions to ask", value: waiting == 0 ? "None waiting" : "\(waiting) waiting") }
                    Button("Add a question", systemImage: "plus") { asking = QuestionForm.Subject() }
                        .accessibilityIdentifier("question-add")
                } header: {
                    SectionHeader("For the health visitor, nursery or doctor")
                } footer: {
                    FooterText("Or say it: \u{201C}Question for the health visitor: is she having enough naps?\u{201D} With Calendars on, Home reminds you in the days before you see them.")
                }
                .lookRows()
                Section {
                    EmptyView()
                } footer: {
                    FooterText("Kept in the vault, for the grown-ups. No AI is shown any of it, nothing is learned from it, and it never shows outside Inglenook, on the Board or at home.")
                }
                .lookRows()
            }
        }
        .sheet(item: $adding) { FirstForm(subject: $0).talksInFront() }
        .sheet(item: $asking) { QuestionForm(subject: $0).talksInFront() }
        .pushedTitle("Firsts and questions")
        .lookPage()
    }
}

/// One child's, the latest first, to look through by words or by what they are about.
struct ChildFirstsView: View {
    @Environment(AppModel.self) private var model
    let childID: FamilyProfile.ID
    @State private var query = ""
    @State private var kind: FirstKind?
    @State private var editing: FirstForm.Subject?

    var body: some View {
        let name = model.vault.profiles.profile(childID)?.name
        let all = model.mayKeepFirsts ? model.vault.firsts.firsts(of: childID) : []
        let shown = model.mayKeepFirsts ? model.vault.firsts.search(query, kind: kind, of: childID) : []
        List {
            Section {
                if all.isEmpty {
                    EmptyState(title: "Nothing kept yet", systemImage: "book.closed",
                               message: "A line and the day is enough. There's no list to get through.")
                }
                if name != nil {
                    Button("Add a first", systemImage: "plus") { editing = FirstForm.Subject(childID: childID) }
                        .accessibilityIdentifier("firsts-add")
                }
                if !all.isEmpty {
                    NavigationLink { LookBackView(childID: childID) } label: { Label("A year ago", systemImage: "clock.arrow.circlepath") }
                        .accessibilityHint("Shows what you kept about this time in earlier years")
                }
            }
            .lookRows()
            if !all.isEmpty {
                Section {
                    Picker("Show", selection: $kind) {
                        Text("Everything").tag(FirstKind?.none)
                        ForEach(FirstKind.allCases) { Text($0.label).tag(FirstKind?.some($0)) }
                    }
                    if shown.isEmpty { Text("Nothing with that in it").foregroundStyle(Brand.inkMuted) }
                    ForEach(shown) { first in
                        Button { editing = FirstForm.Subject(first: first) } label: { FirstRow(first: first) }
                            .buttonStyle(.plain)
                            .accessibilityHint("Opens it, to change or delete")
                    }
                }
                .lookRows()
                LeavesByHandSection(text: FirstsWords.paper(FirstsWords.mayLeave(all), name: name ?? "Firsts", calendar: .current),
                                    isEmpty: FirstsWords.mayLeave(all).isEmpty)
            }
        }
        .searchable(text: $query, prompt: "Search firsts")
        .sheet(item: $editing) { FirstForm(subject: $0).talksInFront() }
        .pushedTitle(name.map { "\(Possessive.of($0)) firsts" } ?? "Firsts")
        .lookPage()
    }
}

/// One first in a list: what happened, the day, and a few words more.
private struct FirstRow: View {
    let first: ChildFirst
    /// "A year ago", on a look back.
    var when: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let when { Text(when).font(.subheadline.weight(.semibold)).foregroundStyle(Brand.tileInk) }
            Text(first.line).foregroundStyle(Color.primary)
            Text(FirstsWords.day(first.day, calendar: .current)).font(.footnote).foregroundStyle(Brand.inkMuted)
            if !first.words.isEmpty { Text(first.words).font(.subheadline).foregroundStyle(Color.primary) }
            if first.justMe { Text("Just me").font(.footnote).foregroundStyle(Brand.inkMuted) }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// About this time in earlier years, on a tap or on the birthday.
struct LookBackView: View {
    @Environment(AppModel.self) private var model
    let childID: FamilyProfile.ID

    var body: some View {
        let back = model.mayKeepFirsts ? model.vault.lookBack(at: childID, now: Date(), calendar: .current) : LookBack()
        let found = back.firsts
        let earliest = model.mayKeepFirsts ? model.vault.firsts.firsts(of: childID).last : nil
        List {
            if !back.isEmpty {
                Section {
                    ForEach(back.stories) { StoryLookBackRow(look: $0) }
                    ForEach(found) { FirstRow(first: $0.first, when: $0.when) }
                } footer: {
                    FooterText("From about this time of year.")
                }
                .lookRows()
            } else if let earliest {
                Section {
                    FirstRow(first: earliest, when: "The earliest you kept")
                } footer: {
                    FooterText("Nothing is kept from about this time in an earlier year.")
                }
                .lookRows()
            } else {
                Section {
                    EmptyState(title: "Nothing kept yet", systemImage: "book.closed", message: "What you keep now is here to look back at next year.")
                }
                .lookRows()
            }
        }
        .pushedTitle("Looking back")
        .lookPage()
    }
}

/// Adding a first, or changing one: a line, whose it was and the day. The rest can be left.
struct FirstForm: View {
    struct Subject: Identifiable {
        let id = UUID()
        var first: ChildFirst?
        var childID: FamilyProfile.ID?
        /// Said in the conversation, and not kept yet.
        var draft: FirstDraft?
    }

    @Environment(AppModel.self) private var model
    @Environment(HomeTalk.self) private var talk
    @Environment(\.dismiss) private var dismiss
    let subject: Subject
    /// Told once it is kept, so the turn it came from can say so.
    var onSaved: (() -> Void)?
    @State private var line: String
    @State private var words: String
    @State private var day: Date
    /// Nil until one is chosen: then it follows the words.
    @State private var kind: FirstKind?
    @State private var childID: FamilyProfile.ID?
    @State private var justMe: Bool
    @State private var problem: String?
    @State private var confirmingDelete = false

    init(subject: Subject, onSaved: (() -> Void)? = nil) {
        self.subject = subject
        self.onSaved = onSaved
        let stamp = subject.first?.day ?? subject.draft?.day
        _line = State(initialValue: subject.first?.line ?? subject.draft?.line ?? "")
        _words = State(initialValue: subject.first?.words ?? "")
        _day = State(initialValue: stamp.flatMap { MealDay.date($0, calendar: .current) } ?? Date())
        _kind = State(initialValue: subject.first?.kind)
        _childID = State(initialValue: subject.first?.childID ?? subject.childID ?? subject.draft?.childID)
        _justMe = State(initialValue: subject.first?.justMe ?? false)
    }

    /// Every box on the form, kept across a lock and put back (`KeptTyped`).
    private struct Typed: Codable, Equatable {
        var line: String
        var words: String
        var day: Date
        var kind: FirstKind?
        var childID: UUID?
        var justMe: Bool
    }

    private var typed: Typed {
        get { Typed(line: line, words: words, day: day, kind: kind, childID: childID, justMe: justMe) }
        nonmutating set {
            line = newValue.line
            words = newValue.words
            day = newValue.day
            kind = newValue.kind
            childID = newValue.childID
            justMe = newValue.justMe
        }
    }

    var body: some View {
        let children = model.firstsChildren
        NavigationStack {
            Form {
                Section {
                    TextField("Such as took her first steps", text: $line, axis: .vertical)
                        .accessibilityLabel("What happened")
                        .accessibilityIdentifier("first-line")
                    if children.count > 1 || childID == nil {
                        Picker("Who", selection: $childID) {
                            if childID == nil { Text("Choose").tag(FamilyProfile.ID?.none) }
                            ForEach(children) { Text($0.name).tag(FamilyProfile.ID?.some($0.id)) }
                        }
                        .accessibilityIdentifier("first-who")
                    }
                    DatePicker("Day", selection: $day, in: ...Date(), displayedComponents: .date)
                    if let problem { NoticeRow(problem, kind: .problem) }
                }
                .lookRows()
                Section {
                    TextField("A few words more", text: $words, axis: .vertical)
                    Picker("About", selection: $kind) {
                        if kind == nil { Text("From the words").tag(FirstKind?.none) }
                        ForEach(FirstKind.allCases) { Text($0.label).tag(FirstKind?.some($0)) }
                    }
                } footer: {
                    FooterText("Both can be left. What it's about only helps you find it again.")
                }
                .lookRows()
                JustMeSection(justMe: $justMe, fromOther: subject.first?.fromOther == true)
                if let first = subject.first {
                    Section {
                        Button("Delete", role: .destructive) { confirmingDelete = true }
                            .confirmationDialog("Delete this first?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                                Button("Delete", role: .destructive) {
                                    model.changeFirsts { $0.delete(first.id) }
                                    dismiss()
                                }
                            } message: {
                                Text(model.vault.family?.sharing.firsts == true ? "It goes from the other parent's phone too. It can't be put back." : "It can't be put back.")
                            }
                    }
                    .lookRows()
                }
            }
            .lookPage()
            .navigationTitle(subject.first == nil ? "A first" : "Change it")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .wayOut(keeping: Binding(get: { typed }, set: { typed = $0 }), as: .first, of: subject.first?.id.uuidString) { $0.line }
            .saveButton(missing: nil, action: save)
            .onAppear {
                if childID == nil, children.count == 1 { childID = children[0].id }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 460)
        #endif
    }

    private func save() {
        // Words about a hard time show the calm card, here as in the conversation, and nothing is made of them.
        if DistressCheck.spots(line + "\n" + words) {
            talk.distressCard = DistressCardRequest()
            return
        }
        let calendar = Calendar.current, now = Date(), stamp = MealDay.stamp(day, calendar: calendar)
        problem = model.changeFirsts { book in
            if let first = subject.first {
                try book.change(first.id, line: line, words: words, on: stamp, kind: kind ?? .other, for: childID, justMe: justMe, now: now, calendar: calendar)
            } else {
                try book.add(line, words: words, on: stamp, kind: kind, for: childID, justMe: justMe, now: now, calendar: calendar)
            }
        }
        guard problem == nil else { return }
        onSaved?()
        dismiss()
    }
}

/// Whether the other parent may see it. Only worth asking once the family can share, but it is kept from the start.
private struct JustMeSection: View {
    @Binding var justMe: Bool
    let fromOther: Bool

    var body: some View {
        Section {
            if fromOther {
                Text("The other parent added this, so you both have it.").foregroundStyle(Brand.inkMuted)
            } else {
                Toggle("Just me", isOn: $justMe)
            }
        } footer: {
            if !fromOther { FooterText("Never goes to the other parent's phone, and is left out of what you print or share.") }
        }
        .lookRows()
    }
}

// MARK: Questions

/// The questions still to ask, each ticked off as it is asked, and what was said to the rest.
struct QuestionsView: View {
    @Environment(AppModel.self) private var model
    /// Opened for one appointment. Nil for all of them.
    let who: QuestionFor?
    @State private var editing: QuestionForm.Subject?

    var body: some View {
        let book = model.mayKeepFirsts ? model.vault.firsts : .empty
        let waiting = book.waiting(for: who)
        let asked = book.asked.filter { who == nil || $0.to == who || $0.to == .anyone }
        List {
            Section {
                if waiting.isEmpty {
                    EmptyState(title: "Nothing waiting", systemImage: "questionmark.bubble",
                               message: "Add a question when it comes to mind, and it's here when you see them.")
                }
                ForEach(waiting) { row($0) }
                Button("Add a question", systemImage: "plus") { editing = QuestionForm.Subject(to: who) }
                    .accessibilityIdentifier("question-add")
                if !waiting.isEmpty {
                    Button("Read them out", systemImage: "speaker.wave.2") {
                        AnswerSpeaker.shared.speak(FirstsWords.read(waiting, for: who) { name($0) }, voice: model.vault.voice, plainly: true)
                    }
                }
            } footer: {
                FooterText(FirstsWords.notUrgent)
            }
            .lookRows()
            if !asked.isEmpty {
                Section {
                    ForEach(asked) { row($0) }
                } header: {
                    SectionHeader("Asked")
                }
                .lookRows()
            }
            let leaves = FirstsWords.mayLeave(waiting + asked)
            if !(waiting.isEmpty && asked.isEmpty) {
                LeavesByHandSection(text: FirstsWords.paper(leaves) { name($0) }, isEmpty: leaves.isEmpty)
            }
        }
        .sheet(item: $editing) { QuestionForm(subject: $0).talksInFront() }
        .pushedTitle(who == nil || who == .anyone ? "Questions to ask" : "For \(who?.phrase ?? "")")
        .lookPage()
    }

    private func name(_ child: FamilyProfile.ID) -> String? { model.vault.profiles.profile(child)?.name }

    private func row(_ question: ChildQuestion) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Button {
                model.changeFirsts { $0.tick(question.id, asked: !question.isAsked, now: Date(), calendar: .current) }
            } label: {
                Image(systemName: question.isAsked ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(Brand.tileInk)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(question.isAsked ? "Put back, \(question.text)" : "Asked, \(question.text)")
            Button { editing = QuestionForm.Subject(question: question) } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(question.text).foregroundStyle(Color.primary)
                    Text([question.childID.flatMap { name($0) }, question.to.label].compactMap { $0 }.joined(separator: ", "))
                        .font(.footnote)
                        .foregroundStyle(Brand.inkMuted)
                    if !question.answer.isEmpty {
                        Text(question.answer).font(.subheadline).foregroundStyle(Color.primary)
                    } else if question.isAsked {
                        Text("Add what they said").font(.subheadline).foregroundStyle(Brand.tileInk)
                    }
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
                .accessibilityElement(children: .combine)
            }
            .buttonStyle(.borderless)
            .accessibilityHint("Opens it, to change, answer or delete")
        }
    }
}

/// Writing a question, changing one, or adding what they said.
struct QuestionForm: View {
    struct Subject: Identifiable {
        let id = UUID()
        var question: ChildQuestion?
        var to: QuestionFor?
        /// Said in the conversation, and not kept yet.
        var draft: QuestionDraft?
    }

    @Environment(AppModel.self) private var model
    @Environment(HomeTalk.self) private var talk
    @Environment(\.dismiss) private var dismiss
    let subject: Subject
    var onSaved: (() -> Void)?
    @State private var text: String
    @State private var to: QuestionFor
    @State private var childID: FamilyProfile.ID?
    @State private var answer: String
    @State private var justMe: Bool
    @State private var problem: String?

    init(subject: Subject, onSaved: (() -> Void)? = nil) {
        self.subject = subject
        self.onSaved = onSaved
        _text = State(initialValue: subject.question?.text ?? subject.draft?.text ?? "")
        _to = State(initialValue: subject.question?.to ?? subject.draft?.to ?? subject.to ?? .healthVisitor)
        _childID = State(initialValue: subject.question?.childID ?? subject.draft?.childID)
        _answer = State(initialValue: subject.question?.answer ?? "")
        _justMe = State(initialValue: subject.question?.justMe ?? false)
    }

    /// Every box on the form, kept across a lock and put back (`KeptTyped`).
    private struct Typed: Codable, Equatable {
        var text: String
        var to: QuestionFor
        var childID: UUID?
        var answer: String
        var justMe: Bool
    }

    private var typed: Typed {
        get { Typed(text: text, to: to, childID: childID, answer: answer, justMe: justMe) }
        nonmutating set {
            text = newValue.text
            to = newValue.to
            childID = newValue.childID
            answer = newValue.answer
            justMe = newValue.justMe
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Your question", text: $text, axis: .vertical)
                        .accessibilityIdentifier("question-text")
                    Picker("For", selection: $to) {
                        ForEach(QuestionFor.allCases) { Text($0.label).tag($0) }
                    }
                    if !model.firstsChildren.isEmpty {
                        Picker("About", selection: $childID) {
                            Text("Not one child").tag(FamilyProfile.ID?.none)
                            ForEach(model.firstsChildren) { Text($0.name).tag(FamilyProfile.ID?.some($0.id)) }
                        }
                    }
                    if let problem { NoticeRow(problem, kind: .problem) }
                } footer: {
                    FooterText(FirstsWords.notUrgent)
                }
                .lookRows()
                if let question = subject.question {
                    Section {
                        TextField("What they said", text: $answer, axis: .vertical)
                            .accessibilityIdentifier("question-answer")
                    } header: {
                        SectionHeader("What they said")
                    }
                    .lookRows()
                    JustMeSection(justMe: $justMe, fromOther: question.fromOther)
                    Section {
                        Button("Delete", role: .destructive) {
                            model.changeFirsts { $0.delete(question: question.id) }
                            dismiss()
                        }
                    }
                    .lookRows()
                } else {
                    JustMeSection(justMe: $justMe, fromOther: false)
                }
            }
            .lookPage()
            .navigationTitle(subject.question == nil ? "A question" : "Your question")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .wayOut(keeping: Binding(get: { typed }, set: { typed = $0 }), as: .question, of: subject.question?.id.uuidString) { $0.text }
            .saveButton(missing: nil, action: save)
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 440)
        #endif
    }

    private func save() {
        if DistressCheck.spots(text + "\n" + answer) {
            talk.distressCard = DistressCardRequest()
            return
        }
        problem = model.changeFirsts { book in
            if let question = subject.question {
                try book.change(question.id, text: text, to: to, about: childID, answer: answer, justMe: justMe, now: Date())
            } else {
                try book.ask(text, to: to, about: childID, justMe: justMe, now: Date())
            }
        }
        guard problem == nil else { return }
        onSaved?()
        dismiss()
    }
}

// MARK: Paper and the share sheet

/// Print and Share, each the person's own tap. Anything marked Just me is left out before it gets here.
private struct LeavesByHandSection: View {
    let text: String
    let isEmpty: Bool

    var body: some View {
        Section {
            if isEmpty {
                Text("Everything here is marked Just me, so there is nothing to print or share.").foregroundStyle(Brand.inkMuted)
            } else {
                ShareLink("Share", item: text)
                #if os(iOS)
                Button("Print", systemImage: "printer") { PlainPaper.print(text) }
                #endif
            }
        } footer: {
            FooterText("It goes only where you send it. Anything marked Just me is left out.")
        }
        .lookRows()
    }
}

// MARK: Under a turn in the conversation

/// What goes under a turn about firsts or questions: Undo, a child to choose, or the way to the list.
struct FirstsTurnRows: View {
    @Environment(AppModel.self) private var model
    let turn: FirstsTurn
    @State private var isSettled = false

    var body: some View {
        switch turn {
        case .kept(let id):
            if let first = model.vault.firsts.first(id) {
                OpensForm(title: "Add a few words", systemImage: "square.and.pencil", hint: "Opens it, to change or add to") { FirstForm(subject: FirstForm.Subject(first: first)) }
                Button("Undo", systemImage: "arrow.uturn.backward") { model.changeFirsts { $0.delete(id) } }
                    .accessibilityHint("Takes it out of their firsts")
            } else {
                Text("Taken out").foregroundStyle(Brand.inkMuted)
            }
        case .asked(let id):
            if let question = model.vault.firsts.question(id) {
                OpensForm(title: "Change it", systemImage: "square.and.pencil", hint: "Opens the question") { QuestionForm(subject: QuestionForm.Subject(question: question)) }
                Button("Undo", systemImage: "arrow.uturn.backward") { model.changeFirsts { $0.delete(question: id) } }
                    .accessibilityHint("Takes it off your questions")
            } else {
                Text("Taken off").foregroundStyle(Brand.inkMuted)
            }
        case .which(let draft):
            if isSettled {
                NoticeRow("Kept", kind: .done)
            } else {
                OpensForm(title: "Keep it", systemImage: "plus", hint: "Opens the form, to check before it's kept") {
                    FirstForm(subject: FirstForm.Subject(draft: draft), onSaved: { isSettled = true })
                }
            }
        case .waiting(let draft):
            if isSettled {
                NoticeRow("Added to your questions", kind: .done)
            } else {
                OpensForm(title: draft == nil ? "Write a question" : "Add it to my questions", systemImage: "plus", hint: "Opens the form, to say who it's for") {
                    QuestionForm(subject: QuestionForm.Subject(draft: draft), onSaved: { isSettled = true })
                }
            }
        case .child(let id):
            NavigationLink("See all of their firsts") { ChildFirstsView(childID: id) }
        case .questions(let who):
            NavigationLink("See your questions") { QuestionsView(who: who) }
        case .plain:
            EmptyView()
        }
    }
}

/// A row that opens a form over the conversation. The sheet is this row's own: on the group of rows it would be on
/// every one of them.
private struct OpensForm<Content: View>: View {
    let title: String
    let systemImage: String
    let hint: String
    @ViewBuilder let form: () -> Content
    @State private var isOpen = false

    var body: some View {
        Button(title, systemImage: systemImage) { isOpen = true }
            .accessibilityHint(hint)
            .sheet(isPresented: $isOpen) { form().talksInFront() }
    }
}

// MARK: Home, What Inglenook knows and Family

/// Home's two cards, neither of them daily: questions before an appointment in the calendar, and a look back on a
/// birthday. Not now puts one away for that day.
struct FirstsHomeSection: View {
    @Environment(AppModel.self) private var model
    let now: Date
    /// The one of the two that is a card on Home just now (`HomeDeck`). Nil is both.
    var only: HomeAside?

    var body: some View {
        if only != .lookBack, let visit = model.questionsVisit(now: now) {
            Section {
                NavigationLink { QuestionsView(who: visit.who) } label: { Text(visit.line) }
                    .accessibilityIdentifier("home-questions")
                Button("Not now") { model.putAwayFirstsCard(visit.id) }
                    .accessibilityHint("It isn't said again for this one")
            } header: {
                SectionHeader("Questions to ask")
            }
            .lookRows()
        }
        if only != .questions, let child = model.birthdayLookBack(now: now) {
            Section {
                NavigationLink { LookBackView(childID: child.id) } label: { Text("It's \(Possessive.of(child.name)) birthday. Look back a year?") }
                    .accessibilityIdentifier("home-look-back")
                Button("Not now") { model.putAwayFirstsCard(FirstsBook.birthdayKey(child.id, now: now, calendar: .current)) }
                    .accessibilityHint("It isn't said again today")
            } header: {
                SectionHeader("A look back")
            }
            .lookRows()
        }
    }
}

/// What Inglenook knows: what is kept, to see, change and delete (rule 6). On a child's own device only that there
/// is something, with Delete.
struct FirstsKnownSection: View {
    @Environment(AppModel.self) private var model
    @State private var confirmingDelete = false

    var body: some View {
        let book = model.vault.firsts
        if book.withoutOthers != .empty {
            Section {
                if model.mayKeepFirsts {
                    ForEach(model.firstsChildren.filter { child in book.firsts.contains { $0.childID == child.id } }) { child in
                        NavigationLink("\(Possessive.of(child.name)) firsts") { ChildFirstsView(childID: child.id) }
                    }
                    ForEach(book.childrenLeftBehind(profiles: model.vault.profiles), id: \.self) { child in
                        NavigationLink("Firsts of someone who isn't in People now") { ChildFirstsView(childID: child) }
                    }
                    if !book.questions.isEmpty {
                        NavigationLink { QuestionsView(who: nil) } label: { ValueRow("Questions to ask", value: "\(book.questions.count)") }
                    }
                    Button("Delete all of it", role: .destructive) { confirmingDelete = true }
                        .confirmationDialog("Delete every first and question?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                            Button("Delete", role: .destructive) { model.update { $0.firsts.deleteAll() } }
                        } message: {
                            Text((model.vault.family?.sharing.firsts == true ? "What you share goes from the other parent's phone too. " : "")
                                 + "They can't be put back, except from an encrypted copy you saved.")
                        }
                } else {
                    Text("Kept for the grown-ups, and out of sight on a child's own device")
                    Button("Delete all of it", role: .destructive) { model.update { $0.firsts.deleteAll() } }
                }
            } header: {
                SectionHeader("Firsts and questions")
            } footer: {
                FooterText("What you said or typed, and the day. No AI sees these, nothing is learned from them, and they never show outside Inglenook.")
            }
            .lookRows()
        }
    }
}

/// Family, Firsts and questions: off until each parent switches it on.
struct FamilyFirstsChoiceSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Section {
            Toggle("Share firsts and questions", isOn: Binding(get: { model.vault.family?.sharing.firsts == true },
                                                               set: { on in Task { await model.setFamilyFirsts(on) } }))
        } header: {
            SectionHeader("Firsts and questions")
        } footer: {
            FooterText("Each child's firsts, and questions for the health visitor or the nursery, the same on both phones once you both switch it on. Questions for the doctor, anything with a health detail in it and anything marked Just me stay on the phone they were written on. Switched off, nothing more is shared or taken back, so what the other phone has stays there.")
        }
        .lookRows()
    }
}

/// One of these screens as it is with something in it, for a shot (`SettingsScreen`).
struct FirstsShot: View {
    enum Part { case child, newFirst, lookBack, newQuestion }

    @Environment(AppModel.self) private var model
    let part: Part
    @State private var showing = true

    var body: some View {
        if let child = model.firstsChildren.last {
            switch part {
            case .child: ChildFirstsView(childID: child.id)
            case .lookBack: LookBackView(childID: child.id)
            case .newFirst: FirstsView().sheet(isPresented: $showing) { FirstForm(subject: FirstForm.Subject(childID: child.id)).talksInFront() }
            case .newQuestion: FirstsView().sheet(isPresented: $showing) { QuestionForm(subject: QuestionForm.Subject()).talksInFront() }
            }
        }
    }
}
