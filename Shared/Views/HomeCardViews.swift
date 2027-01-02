import InglenookCore
import SwiftUI

// The cards on Home: which there are is `HomeJudge`, and how each is drawn is here (30 Dec 2026). Most are one thing, a
// line or two and one button (`HomeNoteCard`). A list of things to tick is a section made for a list, as a card (`HomeCards`).
// A card that only leads somewhere is a symbol, its name and one line.
// Holding any of them says why it is there and lets the person ask for more or less of it.

/// What a card draws from, worked out once for the whole screen.
struct HomeCardContext {
    let now: Date
    /// The phone has gone quiet, so a card says what must be seen and asks for nothing.
    let isQuiet: Bool
    /// The to-dos with a row, and how many there are.
    let rows: [FamilyReminder]
    let toDoCount: Int
    let waiting: StageWaiting
    let show: (StageView) -> Void
    /// Opens an event over the whole of Home, so that what follows stays when its card has gone.
    let open: (FamilyEvent) -> Void
}

struct HomeCardView: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeDoor.self) private var door
    let id: HomeCardID
    /// Nil for one dealt with while Home is on screen, which keeps its place.
    let card: HomeCard?
    let context: HomeCardContext
    @Binding var problem: String?

    private var isNever: Bool { model.vault.homeLayout.choice(for: id) == .never }

    var body: some View {
        Group {
            switch id {
            case .part(let part): self.part(part)
            case .aside(let aside): self.aside(aside)
            }
        }
        // Only that something on this kind of card was tapped (`HomeHabits`).
        .simultaneousGesture(TapGesture().onEnded { model.homeUsed(id) })
    }

    @ViewBuilder private func part(_ part: HomePart) -> some View {
        switch part {
        case .toDos: HomeToDoCard(card: card, context: context, problem: $problem)
        // Never on Home, only what must be seen.
        case .checkIns:
            let isWhole = !isNever && model.vault.whatIUse.uses(anyOf: part.areas)
            HomeCards(card: card) { CheckInSection(open: checkIn, only: isWhole ? nil : model.checkInsAskingNow + model.missedMedicines(now: context.now)) }
        // An allergy is said before anything else about anyone who is coming.
        case .visitors: HomeVisitCard(card: card, warningsOnly: model.visitWarning != nil || isNever, isQuiet: context.isQuiet)
        case .house: HomeHouseCard(card: card, now: context.now)
        case .aims:
            if !model.aimsShowing(now: context.now).isEmpty || model.hasStepsFromOthers(now: context.now) { HomeAimsCard(card: card, now: context.now) }
        case .movement: if model.stepsOn || model.standingOn { HomeMovementCard().homeMenu(card) }
        case .support: HomeHardDayButtons(now: context.now).homeMenu(card)
        // In the day.
        case .meals: EmptyView()
        case .shopping, .bills, .money, .chores, .daysOut, .collections, .gifts:
            if let feature = part.feature { self.feature(feature).homeMenu(card).accessibilityIdentifier("home-card-\(part.rawValue)") }
        }
    }

    /// The way in to one of the family's own places. The lists open here, with Back to Home. No amount is ever said.
    @ViewBuilder private func feature(_ feature: HouseFeature) -> some View {
        let label = HomeDoorLabel(title: feature.title, line: line(feature), systemImage: feature.systemImage)
        switch feature {
        case .shopping: Button { context.show(.shoppingList) } label: { label }.buttonStyle(.plain)
        case .bills: Button { context.show(.bills) } label: { label }.buttonStyle(.plain)
        case .meals: Button { context.show(.meals) } label: { label }.buttonStyle(.plain)
        case .daysOut: Button { door.sheet = .daysOut } label: { label }.buttonStyle(.plain)
        case .money, .chores, .collections, .gifts:
            NavigationLink { feature.destination } label: { label }.buttonStyle(.plain)
        }
    }

    /// "6 to buy", "Council tax, tomorrow", or what a tap does where there is nothing yet.
    private func line(_ feature: HouseFeature) -> String {
        let house = AroundTheHouse(model.aroundTheHouseState, now: context.now, calendar: .current)
        guard let row = house.rows.first(where: { $0.feature == feature }) else { return feature.firstTap }
        if feature == .collections, let count = row.value { return count == "1" ? "1 collection" : "\(count) collections" }
        return row.value ?? feature.line
    }

    /// Each draws nothing once there is nothing in it.
    @ViewBuilder private func aside(_ aside: HomeAside) -> some View {
        switch aside {
        case .timer:
            HomeCards(card: card, also: [HomeNoteChoice("Stop the timer", "stop") { Task { await model.stopTimer() } }]) {
                TaskTimerSection(isOnHome: true, onError: { problem = $0 })
            }
        case .sitter, .goodMorning, .covers, .visitTomorrow, .occasions: HomeDayMatterCard(card: card, aside: aside, now: context.now)
        case .packing: HomePackingCard(card: card, now: context.now)
        case .away: HomeAwayCard(card: card)
        case .whatIUse: HomeWhatIUseCard(card: card)
        case .clashes: HomeClashCard(card: card, now: context.now, open: context.open)
        case .skills: HomeSkillCard(card: card)
        case .mailDates: HomeCards(card: card) { MailFoundSection() }
        case .dinnerTonight: if model.offersDinnerTonight { WhatToEatButton { door.sheet = .whatToEat }.homeMenu(card) }
        case .afterDinner: HomeAfterDinnerCard(card: card)
        case .outing: HomeOutingCard(card: card, now: context.now)
        case .craft: HomeCraftCard(card: card, now: context.now)
        case .gifts: HomeGiftCard(card: card)
        case .questions, .lookBack: HomeFirstsCard(card: card, now: context.now, isLookBack: aside == .lookBack)
        case .nextWeek: HomeNextWeekCard(card: card, now: context.now)
        case .statement: HomeStatementCard(card: card, now: context.now) { context.show(.bills) }
        case .hiddenCalendars: HomeHiddenCalendarsCard(card: card)
        case .extraSupport: HomeExtraSupportCard(card: card)
        case .nextThing: HomeNextThingCard(card: card, now: context.now)
        }
    }

    /// `CheckInSection` opens a check-in through a binding, as Calendar's own sheet does.
    private var checkIn: Binding<CheckIn?> {
        Binding(get: { nil }, set: { checkIn in checkIn.map { door.sheet = .checkIn($0) } })
    }
}

/// A symbol, a name and one line, with a sign that it opens something.
struct HomeDoorLabel: View {
    let title: String
    let line: String
    let systemImage: String

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.title3)
                .foregroundStyle(Brand.tileInk)
                .frame(minWidth: 28)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).fontWeight(.semibold).foregroundStyle(Color.primary)
                Text(line).font(.subheadline).foregroundStyle(Brand.inkMuted)
            }
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Brand.inkMuted).accessibilityHidden(true)
        }
        .homeCard(padding: 14)
        .contentShape(.rect(cornerRadius: 16))
        .accessibilityElement(children: .combine)
    }
}

/// What is due today, each with its circle. A tap on the words opens one, and the last line has the rest.
private struct HomeToDoCard: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeDoor.self) private var door
    let card: HomeCard?
    let context: HomeCardContext
    @Binding var problem: String?
    /// A circle was tapped while Reminders may only be read, so the card offers to change that.
    @State private var offersWriting = false

    var body: some View {
        if context.rows.isEmpty {
            // Asked for on a day with nothing due. One just ticked off leaves nothing behind it.
            if model.vault.homeLayout.asksFor(.toDos) || model.vault.homeLayout.picks.contains(.toDo) {
                Button { context.show(.toDos) } label: { HomeDoorLabel(title: "To do", line: model.remindersOn && !model.systemRefusesReminders ? "Nothing is due today" : FeaturePlace.toDo.line, systemImage: "checklist") }
                    .buttonStyle(.plain)
                    .homeMenu(card)
            }
        } else {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(context.rows) { reminder in
                    if reminder.id != context.rows.first?.id { Divider().padding(.leading, 44) }
                    HomeToDoRow(reminder: reminder, openToDo: { context.show(.toDos) }, edit: { door.sheet = .reminder(ReminderSeed(existing: reminder)) },
                                offerWriting: { offersWriting = true }, onError: { problem = $0 })
                    StageRowWaiting(items: context.waiting.under(.reminder(reminder.id)))
                }
                if offersWriting, !model.canWriteReminders {
                    Divider().padding(.leading, 44)
                    VStack(alignment: .leading, spacing: 12) { AllowWritingRows(id: .reminders) }
                        .padding(.leading, 10)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if context.toDoCount > context.rows.count {
                    Divider().padding(.leading, 44)
                    Button { context.show(.toDos) } label: {
                        Text("All \(context.toDoCount) to do")
                            .font(.subheadline)
                            .foregroundStyle(Brand.tileInk)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .padding(.leading, 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("home-all-to-do")
                }
            }
            .padding(.leading, 4)
            .padding(.trailing, 14)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Surface.card, in: .rect(cornerRadius: 16))
            .homeMenu(card)
        }
    }
}

/// One to-do on a card, on Home and for each person in Calendar, Everyone: its circle ticks it off and its words open it.
struct HomeToDoRow: View {
    @Environment(AppModel.self) private var model
    let reminder: FamilyReminder
    /// False under a name that says whose it is.
    var showsPerson = true
    let openToDo: () -> Void
    let edit: () -> Void
    let offerWriting: () -> Void
    let onError: (String) -> Void

    private var isTicked: Bool { reminder.isDone || model.ticks.isTicked(reminder.id) }

    private var detail: String {
        [ToDoBoardBuilder.dueLabel(for: reminder, now: HomeClock.now, calendar: .current, time: CheckInText.time),
         showsPerson ? reminder.person : nil,
         reminder.repeats == .never ? nil : reminder.repeats.label].compactMap { $0 }.joined(separator: ", ")
    }

    var body: some View {
        HStack(alignment: .center, spacing: 0) {
            Button(action: toggle) {
                Image(systemName: isTicked ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(isTicked ? AnyShapeStyle(.tint) : AnyShapeStyle(Brand.inkMuted))
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // Felt as it is made. "Done: Bins out", with Undo, follows (`saysWhatHappened`).
            .sensoryFeedback(trigger: isTicked) { _, done in done ? .success : nil }
            .accessibilityLabel(isTicked ? "Mark \(reminder.title) as not done" : "Mark \(reminder.title) as done")
            .accessibilityHint(model.canWriteReminders ? "" : "Shows how to let Inglenook tick it off")
            Button {
                if wordsOpen == .edit { edit() } else { openToDo() }
            } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(reminder.title).fontWeight(.semibold).strikethrough(isTicked).foregroundStyle(Color.primary)
                    if !detail.isEmpty { Text(detail).font(.footnote).foregroundStyle(Brand.inkMuted) }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(wordsOpen == .edit ? "Opens it to change" : "Opens To do")
        }
    }

    private var wordsOpen: HomeTap { .words(mayWrite: model.canWriteReminders, isDone: reminder.isDone) }

    private func toggle() {
        guard HomeTap.circle(mayWrite: model.canWriteReminders) == .tick else { return offerWriting() }
        if model.ticks.isTicked(reminder.id) { return model.undoTick(reminder.id) }
        // Ticking off waits a moment, with Undo. Ticking one back on is written at once.
        guard reminder.isDone else { return model.tick(reminder) }
        do { try model.setReminder(reminder, done: false) } catch { onError(error.localizedDescription) }
    }
}

/// Two things at once: what they are and when, and a tap opens the one that can be moved. The soonest, and how many more.
private struct HomeClashCard: View {
    @Environment(AppModel.self) private var model
    let card: HomeCard?
    let now: Date
    let open: (FamilyEvent) -> Void

    var body: some View {
        let clashes = model.homeClashes(now: now)
        if let clash = clashes.first {
            VStack(alignment: .leading, spacing: 0) {
                Button { open(clash.toOpen { model.canChange($0) }) } label: {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Brand.ember).frame(minWidth: 28).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(EventRowStyle.shortTitle(clash.first.title)) and \(EventRowStyle.shortTitle(clash.second.title)) clash")
                                .fontWeight(.semibold)
                                .foregroundStyle(Color.primary)
                            Text("\(clash.person), \(when(clash))\(clashes.count == 1 ? "" : ", and \(clashes.count - 1) more")").font(.subheadline).foregroundStyle(Brand.inkMuted)
                        }
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.vertical, 8)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
                .accessibilityHint("Opens one of them")
                .accessibilityIdentifier("home-clash")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Surface.card, in: .rect(cornerRadius: 16))
            .homeMenu(card)
        }
    }

    private func when(_ clash: Clash) -> String {
        let start = max(clash.first.start, clash.second.start), time = start.formatted(.dateTime.hour().minute())
        switch HomeCard.When.on(start, now: now, calendar: .current) {
        case .today, .beforeLeaving: return "today at \(time)"
        case .tomorrow: return "tomorrow at \(time)"
        case .anytime: return "\(start.formatted(.dateTime.weekday(.wide))) at \(time)"
        }
    }
}

/// The buttons for a hard day, and Now, which shows only this and what is next: there when wanted, and never in front of the day.
private struct HomeHardDayButtons: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeDoor.self) private var door
    @Environment(\.dynamicTypeSize) private var typeSize
    let now: Date

    var body: some View {
        let sits = model.extraSupport.has(.sitWithMe) || SitWithMeSession.shared.phase != .idle
        let rough = model.extraSupport.has(.roughDay) && !model.roughDayProposal(now: now).isEmpty
        let shows = model.extraSupport.has(.nowView)
        if sits || rough || shows {
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
            layout {
                if sits {
                    SitWithMeButton(now: now) { door.sheet = .sitWithMe }
                }
                if rough {
                    Button { door.sheet = .roughDay(model.roughDayProposal()) } label: {
                        Text("Rough day?").foregroundStyle(Brand.tileInk).frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .accessibilityHint("Moves what can wait to tomorrow")
                }
                if shows {
                    Button { door.sheet = .now } label: {
                        Text("Now").foregroundStyle(Brand.tileInk).frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .accessibilityHint("Shows only what is on now and what is next")
                    .accessibilityIdentifier("home-now")
                }
            }
            // All as tall as the tallest, when one's words take two lines.
            .fixedSize(horizontal: false, vertical: true)
            // Their words in the app's colour: in plain ink on iOS's grey they looked turned off.
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .controlSize(.large)
        }
    }
}

// MARK: What it learned

/// The one line about a change Home made, with Undo, or the question about one with the switch at Ask me.
struct HomeLearnedLine: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    let learned: HomeLearned
    let asks: Bool

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            Text(asks ? learned.question : learned.words)
                .font(.subheadline)
                .foregroundStyle(Color.primary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("home-learned")
            HStack(spacing: 4) {
                if asks {
                    button("Yes") { model.changeHomeHabits { $0.accept(learned, now: HomeClock.now, calendar: .current) } }
                    button("No thanks") { refuse() }
                } else {
                    button("Undo") { refuse() }
                    Button { model.changeHomeHabits { $0.putNewsAway() } } label: {
                        Image(systemName: "xmark").font(.footnote.weight(.semibold)).foregroundStyle(Brand.inkMuted)
                            .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("OK")
                    .accessibilityHint("Puts this line away and keeps the change")
                }
            }
        }
        .padding(.leading, 14)
        .padding(.trailing, 6)
        .padding(.vertical, 6)
        .background(Brand.tileWash, in: .rect(cornerRadius: 16))
    }

    private func refuse() { model.changeHomeHabits { $0.refuse(learned, now: HomeClock.now, calendar: .current) } }

    private func button(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Brand.tileInk)
                .fixedSize(horizontal: true, vertical: false).frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: Holding a card

/// What a touch and hold on a card offers: what else can be done about it, then what Home shows. VoiceOver has it as
/// actions. What must be seen only says why it is there.
private struct HomeCardMenu: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(HomeDoor.self) private var door
    /// Nil for what isn't a card, and for one just dealt with: then there is no menu.
    let card: HomeCard?
    let also: [HomeNoteChoice]

    func body(content: Content) -> some View {
        content
            #if os(iOS)
            .contentShape(.contextMenuPreview, .rect(cornerRadius: 16))
            #endif
            .contextMenu {
                ForEach(also) { choice in Button(choice.title, systemImage: choice.systemImage, action: choice.act) }
                if let card {
                    if !also.isEmpty { Divider() }
                    choices(card)
                }
            }
    }

    @ViewBuilder private func choices(_ card: HomeCard) -> some View {
        let current = model.vault.homeLayout.choice(for: card.id)
        Button("Why is this here?", systemImage: "questionmark.circle") {
            door.why = HomeWhy(id: card.id, words: model.homeWhy(card, now: HomeClock.now))
        }
        if !card.mustShow {
            ForEach(card.id.homePart?.choices ?? HomeChoice.allCases) { choice in
                Button(choice.label, systemImage: choice == current ? "checkmark" : choice.systemImage) {
                    choose(choice == current ? nil : choice, for: card.id, was: current)
                }
            }
        }
        Divider()
        Button("What Home shows", systemImage: "slider.horizontal.3") {
            door.done = nil
            door.sheet = .editHome
        }
    }

    /// The same choice again takes it back.
    private func choose(_ choice: HomeChoice?, for id: HomeCardID, was: HomeChoice?) {
        model.update { $0.homeLayout.choose(choice, for: id) }
        door.done = HomeDone(words: choice?.done(id.title) ?? "\(id.title) is back to when it helps") { [model] in
            model.update { $0.homeLayout.choose(was, for: id) }
        }
    }
}

extension HomeChoice {
    var systemImage: String {
        switch self {
        case .more: "plus.circle"
        case .less: "minus.circle"
        case .always: "pin"
        case .never: "eye.slash"
        }
    }
}

/// What the last tap on Home did, with Undo, for a few seconds, and why a card is there.
private struct HomeSays: ViewModifier {
    @Environment(HomeDoor.self) private var door
    @State private var screen = UUID()

    func body(content: Content) -> some View {
        content
            .showsLine(of: screen, undo: door.done.map(\.undo))
            // By what was done and not by its words, which can be the same twice.
            .onChange(of: door.done?.id, initial: true) {
                guard let done = door.done else { return ResultDesk.shared.putAway(from: screen) }
                ResultDesk.shared.say(done.words, on: screen, undo: done.undo) {
                    if door.done?.id == done.id { door.done = nil }
                }
            }
            .alert("Why is this here?", isPresented: Binding(get: { door.why != nil }, set: { if !$0 { door.why = nil } }), presenting: door.why) { _ in
                Button("OK") { door.why = nil }
            } message: { why in
                Text(why.words)
            }
    }
}

extension View {
    /// A card's menu on Home. The view is the same with none, so what a tap on it said stays when the card is dealt with.
    /// - Parameter also: what else can be done about it, first in the menu.
    func homeMenu(_ card: HomeCard?, also: [HomeNoteChoice] = []) -> some View { modifier(HomeCardMenu(card: card, also: also)) }

    /// Shows what the last tap on Home did, with Undo.
    func saysWhatHomeDid() -> some View { modifier(HomeSays()) }
}
