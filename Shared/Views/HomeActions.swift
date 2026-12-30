import InglenookCore
import SwiftUI

// What Today's own screen could do and the home screen couldn't, so that home can take its place for
// everyone (Michael, 29 Dec 2026: "remove the switch for new home just make it the default"): the
// walk-through on a first run, what Siri or a Shortcut hands over, adding an event, and the More menu.
// The sheets hang from the whole home screen and not from the stage, which an iPhone doesn't always draw.

/// A sheet over the home screen, asked for by a button on the stage.
enum HomeSheet: Identifiable {
    case newEvent(EditorSeed), reminder(ReminderSeed), checkIn(CheckIn), roughDay(RoughDayProposal)
    case findTime, daysOut, planADay, crafts, shareDay, capture, sitWithMe, now, editHome, brainDump, whatToEat, firsts, nextWeek, books, stories, whatIUse
    case tool(AskShortcut)

    var id: String {
        switch self {
        case .newEvent(let seed): "event \(seed.id)"
        case .reminder(let seed): "reminder \(seed.id)"
        case .checkIn(let checkIn): "check-in \(checkIn.id)"
        case .roughDay: "rough day"
        case .findTime: "find a time"
        case .daysOut: "days out"
        case .planADay: "plan a day"
        case .crafts: "things to make"
        case .shareDay: "share the day"
        case .capture: "capture"
        case .sitWithMe: "sit with me"
        case .now: "now"
        case .editHome: "edit home"
        case .brainDump: "what's on my mind"
        case .whatToEat: "what to eat"
        case .firsts: "firsts"
        case .nextWeek: "next week"
        case .books: "books"
        case .stories: "stories"
        case .whatIUse: "what I use"
        case .tool(let tool): "tool \(tool.menuTitle)"
        }
    }
}

/// Which sheet is open, shared by the stage's buttons and the home screen that shows it.
@MainActor
@Observable
final class HomeDoor {
    var sheet: HomeSheet?
    /// The part last taken off by its own menu, while Undo is offered.
    var removed: HomePart?
}

/// The home screen's sheets, the first run's walk-through, and what is handed over from outside.
struct HomeSheets: ViewModifier {
    @Environment(AppModel.self) private var model
    @Bindable var door: HomeDoor
    @State private var captureOff = false

    func body(content: Content) -> some View {
        content
            .modifier(OpensFromControls(door: door))
            .sheet(item: $door.sheet) { sheet in
                Group {
                    switch sheet {
                    case .newEvent(let seed): EventEditorView(seed: seed)
                    case .reminder(let seed): ReminderEditorView(seed: seed)
                    case .checkIn(let checkIn): CheckInSheet(checkIn: checkIn)
                    case .roughDay(let proposal): RoughDaySheet(proposal: proposal)
                    case .findTime: FindTimeView().onDisappear { Task { await model.refresh() } }
                    case .daysOut: DaysOutView(inSheet: true)
                    case .planADay: DaysOutView(inSheet: true, findsNow: true)
                    case .crafts: CraftsView(inSheet: true)
                    case .shareDay: DayShareSheet()
                    case .capture: CaptureView()
                    case .sitWithMe: SitWithMeView()
                    case .now: NowView()
                    case .editHome: EditHomeSheet()
                    case .brainDump: BrainDumpSheet()
                    case .whatToEat: WhatToEatSheet()
                    case .firsts: FirstsSheet()
                    case .nextWeek: NextWeekSheet()
                    case .books: BooksSheet()
                    case .stories: StoriesSheet()
                    case .whatIUse: WhatIUseView()
                    case .tool(let tool): HomeToolSheet(tool: tool)
                    }
                }
                // A conversation carries on under any of these.
                .talksInFront()
            }
            // The short set-up, once, on the first run. Putting it away any way counts as seen. The longer guide is in
            // Settings, Help.
            .sheet(isPresented: Binding(
                get: { !model.vault.app.setupHidden && !model.vault.app.welcomeSeen },
                set: { if !$0 { model.update { $0.app.welcomeSeen = true } } }
            )) { WhatIUseView().talksInFront() }
            // "Read this in Inglenook": Capture picks the item up. If Capture is off, it is dropped unread.
            .onChange(of: IntentInbox.shared.pendingCapture != nil, initial: true) { _, pending in
                guard pending else { return }
                if model.captureOn {
                    door.sheet = .capture
                } else {
                    IntentInbox.shared.pendingCapture = nil
                    captureOff = true
                }
            }
            .alert("Capture is off", isPresented: $captureOff) {
                Button("OK") {}
            } message: {
                Text("Inglenook didn't read what you shared and hasn't kept it. To use Read this in Inglenook, turn on Capture in Settings, Connections.")
            }
    }
}

/// Clean up, Find or Tidy: screens made to be pushed, so here they have a bar and a way out of their own.
private struct HomeToolSheet: View {
    let tool: AskShortcut

    var body: some View {
        NavigationStack {
            Group {
                switch tool {
                case .cleanUpPhotos: PhotoCleanupView()
                case .findPhotos: PhotoFindView()
                case .tidy: TidyView()
                case .mailDates: MailDatesView()
                case .cleanUpMail: MailCleanUpView()
                case .pinAtHome: HomePinsView()
                }
            }
            .toolbar { CloseToolbarItem() }
        }
        #if os(macOS)
        .frame(minWidth: 520, minHeight: 560)
        #endif
    }
}

/// The rest of what there is to do from home, in one menu, as Today had.
struct HomeMoreMenu: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeDoor.self) private var door
    /// Today's own screen, whole.
    let openToday: () -> Void

    var body: some View {
        // Only what this person has a hand with. The rest is in Settings, Find a setting, and there for the asking.
        let use = model.vault.whatIUse
        Menu {
            if model.vault.policy.allows(.read, on: .calendar) {
                if use.uses(.days) {
                    Button("Find a time", systemImage: "calendar.badge.clock") { door.sheet = .findTime }
                        .accessibilityHint("Finds when everyone is free")
                }
                if use.uses(.daysOut) {
                    Button("Days out", systemImage: "figure.walk") { door.sheet = .daysOut }
                        .accessibilityHint("Ideas that suit who is going, with drive times")
                }
                if use.uses(.daysOut), model.daysOutOn {
                    // One tap for the whole day: its words are the question, so ideas are looked for as it opens.
                    let day = DaysOutView.nextDay()
                    Button("What shall we do \(Calendar.current.isDateInToday(day) ? "today" : "on \(day.formatted(.dateTime.weekday(.wide)))")?", systemImage: "map") { door.sheet = .planADay }
                }
                if use.uses(.days) { Button("Share the day", systemImage: "square.and.arrow.up") { door.sheet = .shareDay } }
            }
            if use.uses(anyOf: HomeAside.craft.areas), model.vault.profiles.people.contains(where: { $0.stage == .child }) {
                Button("Something to make", systemImage: "scissors") { door.sheet = .crafts }
                    .accessibilityHint("Easy crafts from what you have in")
            }
            if model.captureOn { Button("Capture", systemImage: "text.viewfinder") { door.sheet = .capture } }
            if use.uses(anyOf: HomePart.support.areas), model.extraSupport.has(.nowView) { Button("Now", systemImage: "clock") { door.sheet = .now } }
            if use.uses(.days) {
                Button("Hear the day", systemImage: "speaker.wave.2") { model.hear(.morning) }
                    .accessibilityHint("Says the day aloud, in under a minute")
            }
            if use.uses(anyOf: HomePart.support.areas), model.extraSupport.has(.breakDown), model.canWriteReminders {
                Button("What's on my mind", systemImage: "text.bubble") { door.sheet = .brainDump }
                    .accessibilityHint("Type everything on your mind and sort it into tasks")
            }
            if use.uses(.children), model.showsFirsts {
                Button("Firsts and questions", systemImage: "book.closed") { door.sheet = .firsts }
                    .accessibilityHint("A child's firsts, and what to ask the health visitor, the nursery or the doctor")
            }
            // Once they have started it. The way in is Settings, People, or saying "my books".
            if model.booksOpen { Button("My books", systemImage: "books.vertical") { door.sheet = .books } }
            if model.showsStories {
                Button("Stories", systemImage: "book.pages") { door.sheet = .stories }
                    .accessibilityHint("Your family's moments, in chapters, to play or add to")
            }
            if model.familyChatOn {
                Button(model.vault.family?.replica?.hasNewInChats == true ? "Family chat, something new" : "Family chat", systemImage: "bubble.left.and.bubble.right") {
                    model.familyChatDesk.opened = FamilyChatDesk.Opened(chat: nil)
                }
                .accessibilityHint("The chats you and the other adults write in")
            }
            let tools = AskShortcut.allCases.filter { $0.isAvailable(policy: model.vault.policy) }
            if !tools.isEmpty {
                Divider()
                ForEach(tools, id: \.self) { tool in
                    Button(tool.menuTitle, systemImage: tool.systemImage) { door.sheet = .tool(tool) }
                }
            }
            Divider()
            Button("Edit home", systemImage: "square.grid.2x2") { door.sheet = .editHome }
                .accessibilityHint("Changes what is on home, and the order")
            Button("Open Today in full", systemImage: "rectangle.portrait", action: openToday)
        } label: {
            Label("More", systemImage: "ellipsis.circle")
        }
        .accessibilityIdentifier("home-more")
    }
}

/// Sections made for a list, each as one of the home screen's cards: its header over it, its rows
/// inside with a line between them, and its footer under it. One with nothing in it draws nothing.
struct HomeCards<Content: View>: View {
    /// The part of home they are, for the menu a touch and hold opens. Nil for what can't be taken off.
    var part: HomePart?
    @ViewBuilder let content: Content

    var body: some View {
        Group(sections: content) { sections in
            ForEach(sections) { section in
                VStack(alignment: .leading, spacing: 0) {
                    if !section.header.isEmpty {
                        section.header.homeHeading()
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(section.content) { row in
                            if row.id != section.content.first?.id { Divider() }
                            row.frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
                        }
                    }
                    .homeCard(padding: 14)
                    if !section.footer.isEmpty { section.footer.padding(.horizontal, 14).padding(.top, 6) }
                }
                // Outside a list, a link centres words that wrap.
                .multilineTextAlignment(.leading)
                .homeMenu(part)
            }
        }
    }
}

extension EnvironmentValues {
    /// True for the headings over the home screen's cards, which are all in ink. In a list a section's
    /// header is muted (`SectionHeader`).
    @Entry var headingInInk = false
}

extension View {
    /// The words over a card on the home screen. Each such row is 44 points at least, with or without a
    /// button beside the words, and the card follows straight on, so every heading sits the same way.
    func homeHeading() -> some View {
        self
            .environment(\.headingInInk, true)
            .font(.headline)
            .foregroundStyle(Color.primary)
            .accessibilityAddTraits(.isHeader)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
    }

    /// The way to all of something, at the end of its heading's row: in line with the card's edge, with
    /// 44 points to tap. They are inside the label, so they are the button's: outside it the frame added
    /// no hit area, and the audit found it too small (29 Dec 2026).
    func homeHeadingButton() -> some View {
        self
            .font(.subheadline.weight(.semibold))
            // Beside a heading that wraps at the largest text, never cut itself.
            .fixedSize(horizontal: true, vertical: false)
            .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
            .contentShape(Rectangle())
    }
}
