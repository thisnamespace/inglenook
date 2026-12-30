import InglenookCore
import SwiftUI

// One question a week (agreed by Michael, 30 Dec 2026): "What would make next week easier?" A single line on Home
// from the evening chosen, skipped with a tap, and nothing made of the answer but what the person taps. No score,
// no chart, and nothing about the other adult.

/// Home's card: whether last week's answer helped, once, and then this week's question.
struct NextWeekHomeSection: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeDoor.self) private var door
    let now: Date

    var body: some View {
        if let asking = model.nextWeekAsking(now: now) {
            Section {
                switch asking {
                case .helped(let answer):
                    HelpedRows(answer: answer)
                case .question:
                    // Over the whole of home, not from this card, which goes as soon as it is answered.
                    Button(NextWeekBook.question) { door.sheet = .nextWeek }
                        .accessibilityHint("Opens somewhere to say it, in a line")
                        .accessibilityIdentifier("home-next-week")
                    Button("Not this week") { model.setNextWeek { $0.skip(now: Date(), calendar: .current) } }
                        .accessibilityHint("It isn't asked again until next week")
                }
            } header: {
                SectionHeader("Next week")
            }
            .lookRows()
        }
    }
}

/// "Did it help?", whatever is said to it. What was said isn't kept, and the answer goes.
private struct HelpedRows: View {
    @Environment(AppModel.self) private var model
    let answer: NextWeekAnswer

    var body: some View {
        Text(NextWeekWords.helped(answer))
        ForEach(["Yes", "No", "Skip"], id: \.self) { words in
            Button(words) { model.setNextWeek { $0.forgetAnswer() } }
                .accessibilityHint("What you say to this isn't kept")
        }
    }
}

/// Saying it in a line, and what it could become.
struct NextWeekSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var words: String
    @State private var kept: String?
    @State private var offers: [NextWeekOffer] = []
    @State private var isHard = false
    @State private var isNothing = false
    @State private var problem: String?
    @State private var card: DistressCardRequest?
    @State private var aboutEating = false
    @State private var ask = InlineAsk()
    @FocusState private var typing: Bool

    /// For a shot: the words are answered as it opens.
    private let answersAtOnce: Bool

    init(words: String = "", answersAtOnce: Bool = false) {
        self.answersAtOnce = answersAtOnce
        _words = State(initialValue: words)
    }

    var body: some View {
        NavigationStack {
            Form {
                if isHard {
                    Section {
                        Text(NextWeekWords.hard)
                        SupportRows()
                    } footer: {
                        FooterText("Nothing you wrote has been kept or sent. " + NextWeekWords.someoneToTalkTo)
                    }
                    .lookRows()
                } else if isNothing {
                    Section { Text(NextWeekWords.nothing) }.lookRows()
                } else if let kept {
                    after(kept)
                } else {
                    asking
                }
            }
            .lookPage()
            .navigationTitle("Next week")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                if kept != nil || isHard || isNothing {
                    ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
                } else {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) { Button("Keep it", action: keep).accessibilityIdentifier("next-week-keep") }
                }
            }
            .onAppear { if answersAtOnce, kept == nil, !isHard { keep() } }
            .sheet(item: $card) { DistressCardView(carryOn: $0.carryOn, about: aboutEating ? .eating : .distress) }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 420)
        #endif
    }

    private var asking: some View {
        Section {
            TextField("Such as fewer clubs, or a big shop on Sunday", text: $words, axis: .vertical)
                .focused($typing)
                .accessibilityLabel(NextWeekBook.question)
                .accessibilityIdentifier("next-week-words")
            if let problem { NoticeRow(problem, kind: .problem) }
            Button("Not this week") {
                model.setNextWeek { $0.skip(now: Date(), calendar: .current) }
                dismiss()
            }
        } header: {
            SectionHeader(NextWeekBook.question)
        } footer: {
            FooterText("One line is plenty. It's yours alone: it stays on this device, and no AI sees it unless you ask for ideas.")
        }
        .lookRows()
    }

    @ViewBuilder private func after(_ kept: String) -> some View {
        Section {
            Text("\u{201C}\(kept)\u{201D}")
            ForEach(offers) { NextWeekOfferRow(offer: $0) }
        } footer: {
            FooterText(offers.isEmpty ? NextWeekWords.noted : NextWeekWords.noted + " Nothing here is done until you tap it, and you can leave them all.")
        }
        .lookRows()
        if model.brainAvailable(for: .ask) {
            Section {
                Button("Ask for ideas", systemImage: "sparkles") { ask.start(Self.prompt(kept), for: .ask, model: model) }
                    .disabled(ask.isWorking)
                    .hosts(ask, model: model)
                    .accessibilityIdentifier("next-week-ideas")
                InlineAskRows(ask: ask)
            } footer: {
                FooterText("Sends what you said to \(model.brain(for: .ask).kind.noun), with what Settings lets it see. Any change it suggests waits for your tap.")
            }
            .lookRows()
        }
        Section {
            ShareLink("Share what I said", item: kept)
        } footer: {
            FooterText("Nobody else sees it unless you send it.")
        }
        .lookRows()
    }

    /// Fixed words round the person's own line.
    private static func prompt(_ words: String) -> String {
        "I was asked what would make next week easier, and said: \u{201C}\(words)\u{201D}. Suggest up to three small, practical changes to next week, "
            + "from what you can see of the calendar and reminders. Propose each as a change for me to confirm. Don't say how anyone is doing, "
            + "don't compare people, and leave health out of it."
    }

    private func keep() {
        typing = false
        // Clear words about harm or eating show the calm card, here as in the conversation, and nothing is made of them.
        let isDistress = DistressCheck.spots(words)
        if isDistress || EatingSupport.spots(words) {
            aboutEating = !isDistress
            if aboutEating { HealthNumbers.shared.hide() }
            card = DistressCardRequest()
            return
        }
        switch model.answerToNextWeek(words) {
        case .kept(let found):
            offers = found
            kept = words.trimmingCharacters(in: .whitespacesAndNewlines)
        case .nothing: isNothing = true
        case .hard: isHard = true
        case .problem(let why): problem = why
        }
    }
}

/// What Extra support has for a hard day, and someone to talk to: what the app offers now, and no planning.
private struct SupportRows: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeTalk.self) private var talk
    @State private var sitting = false
    @State private var rough: RoughDayProposal?

    var body: some View {
        if model.extraSupport.has(.sitWithMe) {
            Button("Sit with me") { sitting = true }
                .accessibilityHint("A timed session for one task, with Inglenook counting down beside you")
                .sheet(isPresented: $sitting) { SitWithMeView().talksInFront() }
        }
        if model.extraSupport.has(.roughDay), !model.roughDayProposal().isEmpty {
            Button("Rough day?") { rough = model.roughDayProposal() }
                .accessibilityHint("Moves what can wait to tomorrow")
                .sheet(item: $rough) { RoughDaySheet(proposal: $0).talksInFront() }
        }
        Button(DistressCard.linkTitle) { talk.distressCard = DistressCardRequest() }
            .accessibilityIdentifier("next-week-talk")
    }
}

/// One thing an answer could become. A to-do, a job or a move opens its form filled in, and taking something out
/// of the calendar asks first, so nothing happens on this tap alone.
private struct NextWeekOfferRow: View {
    @Environment(AppModel.self) private var model
    let offer: NextWeekOffer
    @State private var reminder: ReminderSeed?
    @State private var event: EditorSeed?
    @State private var dropping: FamilyEvent?
    @State private var outcome: String?

    var body: some View {
        if let outcome {
            NoticeRow(outcome, kind: .note)
        } else {
            // Only what this one opens is on its button: two sheets on one view get in each other's way.
            switch offer {
            case .toDo, .job:
                button.sheet(item: $reminder) { seed in ReminderEditorView(seed: seed, onSaved: { outcome = "Added to To do" }).talksInFront() }
            case .move:
                button.sheet(item: $event) { seed in EventEditorView(seed: seed, onSaved: { _ in outcome = "Changed in the calendar" }).talksInFront() }
            case .drop:
                button.confirmationDialog("Delete \(dropping?.title ?? "this")?", isPresented: Binding(get: { dropping != nil }, set: { if !$0 { dropping = nil } }),
                                          titleVisibility: .visible, presenting: dropping) { event in
                    Button("Delete from the calendar", role: .destructive) { Task { outcome = await model.deleteEvent(event) } }
                } message: { _ in
                    Text("This one time only. Anyone who shares the calendar loses it too.")
                }
            }
        }
    }

    private var button: some View { Button(offer.title, systemImage: symbol, action: open) }

    private var symbol: String {
        switch offer {
        case .toDo: "checklist"
        case .job: "person.crop.circle.badge.checkmark"
        case .move: "calendar"
        case .drop: "calendar.badge.minus"
        }
    }

    private func open() {
        switch offer {
        case .toDo(let title): reminder = ReminderSeed(title: title)
        case .job(let title, let person): reminder = ReminderSeed(person: person, title: title)
        case .move(let id, _, _):
            guard let found = model.nextWeekEvent(id) else { return gone() }
            event = EditorSeed(moving: found)
        case .drop(let id, _, _):
            guard let found = model.nextWeekEvent(id) else { return gone() }
            dropping = found
        }
    }

    private func gone() { outcome = "It isn't in the calendar any more" }
}

/// Under a turn in the conversation.
struct NextWeekTurnRows: View {
    let turn: NextWeekTurn

    var body: some View {
        ForEach(turn.offers) { NextWeekOfferRow(offer: $0) }
        if turn.isHard { SupportRows() }
    }
}

// MARK: Settings and What Inglenook knows

/// Settings, People, One question a week: off until this adult switches it on, on this device.
struct NextWeekSettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var answering = false

    var body: some View {
        let book = model.vault.nextWeek
        Form {
            Section {
                Toggle("Ask me once a week", isOn: Binding(get: { book.isOn }, set: { on in model.setNextWeek { $0.turn(on: on, now: Date(), calendar: .current) } }))
                    .accessibilityIdentifier("next-week-on")
                if book.isOn {
                    Picker("Evening", selection: Binding(get: { book.weekday }, set: { day in model.setNextWeek { $0.choose(weekday: day, minutes: book.minutes) } })) {
                        ForEach(1...7, id: \.self) { Text(Calendar.current.weekdaySymbols[$0 - 1]).tag($0) }
                    }
                    Picker("From", selection: Binding(get: { book.minutes / 60 }, set: { hour in model.setNextWeek { $0.choose(weekday: book.weekday, minutes: hour * 60) } })) {
                        ForEach(17...22, id: \.self) { Text("\($0):00").tag($0) }
                    }
                }
            } footer: {
                FooterText("\u{201C}\(NextWeekBook.question)\u{201D} It's a line on Home when you next open Inglenook that evening or in the two days after, and you can skip it. The week after, it asks once whether what you said helped.")
            }
            .lookRows()
            if book.isOn {
                Section {
                    Toggle("Send a notification too", isOn: Binding(get: { book.notifies }, set: { on in Task { await model.setNextWeekNudge(on: on) } }))
                    if book.notifies { NudgeProblemRows() }
                } footer: {
                    FooterText("Always the same words, and never what you said.")
                }
                .lookRows()
                Section {
                    Button("Answer it now") { answering = true }
                    if let answer = book.answer { AnswerRows(answer: answer) }
                } footer: {
                    FooterText("Or say \u{201C}Ask me about next week\u{201D} in the conversation. Your answer is yours alone, on this device, until Inglenook has asked whether it helped.")
                }
                .lookRows()
            }
        }
        .sheet(isPresented: $answering) { NextWeekSheet().talksInFront() }
        .pushedTitle("One question a week")
        .lookPage()
    }
}

private struct AnswerRows: View {
    @Environment(AppModel.self) private var model
    let answer: NextWeekAnswer

    var body: some View {
        Text("You said \u{201C}\(answer.words)\u{201D}")
        Button("Delete what I said", role: .destructive) { model.setNextWeek { $0.forgetAnswer() } }
    }
}

/// What Inglenook knows: when it is asked, and the one answer kept (rule 6).
struct NextWeekKnownSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let book = model.vault.nextWeek
        if book != .off {
            Section {
                if model.mayKeepFirsts {
                    if book.isOn { Text("Asked on \(Calendar.current.weekdaySymbols[book.weekday - 1]) evenings") }
                    if let answer = book.answer { AnswerRows(answer: answer) }
                    NavigationLink("Change") { NextWeekSettingsView() }
                }
                Button("Delete all of it", role: .destructive) { model.update { $0.nextWeek = .off } }
                    .accessibilityHint("Switches it off too")
            } header: {
                SectionHeader("One question a week")
            } footer: {
                FooterText("The last thing you said, until Inglenook has asked whether it helped, and not what you said to that. On this device only.")
            }
            .lookRows()
        }
    }
}

/// The question with something said to it, for a shot (`SettingsScreen`).
struct NextWeekShot: View {
    let words: String
    @State private var showing = true

    var body: some View {
        NextWeekSettingsView().sheet(isPresented: $showing) { NextWeekSheet(words: words, answersAtOnce: !words.isEmpty).talksInFront() }
    }
}
