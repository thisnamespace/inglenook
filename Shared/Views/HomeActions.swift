import InglenookCore
import SwiftUI

// What Today's own screen could do and the home screen couldn't, so that home can take its place for
// everyone (Michael, 29 Dec 2026: "remove the switch for new home just make it the default"): the
// short set-up on a first run, and what Siri or a Shortcut hands over. Everything else there is to do is
// in Calendar, Family, Settings and You, or a question away: Home has no menus (Michael, 30 Dec 2026).
// The sheets hang from the whole home screen and not from the stage, which an iPhone doesn't always draw.

/// A sheet over the home screen, asked for by a button on the stage.
enum HomeSheet: Identifiable {
    case newEvent(EditorSeed), reminder(ReminderSeed), checkIn(CheckIn), roughDay(RoughDayProposal)
    case daysOut, capture, sitWithMe, now, editHome, whatToEat, nextWeek, whatIUse
    case tool(AskShortcut)
    /// Something that finished while the person was away (`HomeAwayCard`).
    case away(AppModel.AwayReview)
    /// How a day out was, from its card.
    case outing(Outing)

    var id: String {
        switch self {
        case .newEvent(let seed): "event \(seed.id)"
        case .reminder(let seed): "reminder \(seed.id)"
        case .checkIn(let checkIn): "check-in \(checkIn.id)"
        case .roughDay: "rough day"
        case .daysOut: "days out"
        case .capture: "capture"
        case .sitWithMe: "sit with me"
        case .now: "now"
        case .editHome: "what home shows"
        case .whatToEat: "what to eat"
        case .nextWeek: "next week"
        case .whatIUse: "what I use"
        case .tool(let tool): "tool \(tool.menuTitle)"
        case .away(let review): "away \(review.id)"
        case .outing(let outing): "outing \(outing.id)"
        }
    }
}

/// Which sheet is open, shared by the stage's buttons and the home screen that shows it.
@MainActor
@Observable
final class HomeDoor {
    var sheet: HomeSheet?
    /// The page a card opened, over Home with the way back to it.
    var page: HomePage?
    /// The guide a card opened.
    var guide: SetupGuide?
    /// What the last tap on Home did, while Undo is offered.
    var done: HomeDone?
    /// The card asked "Why is this here?", and the answer.
    var why: HomeWhy?

    // Where Home was left, for as long as Inglenook stays unlocked. Another page or the conversation takes Home's place and
    // not a place over it, so it is drawn afresh as it comes back.

    /// Whether what waits under "more" is open.
    var isOpen = HomeShot.startsOpen
    /// How far down it was (`PagePlace`).
    @ObservationIgnored var through = 0.0
    /// Goes up as Home's own tab is tapped, which is the one thing that starts Home again from its top.
    private(set) var starts = 0

    func startAgain() {
        isOpen = HomeShot.startsOpen
        through = 0
        starts += 1
    }
}

/// What a tap on Home did, in a few words, and how to take it back.
struct HomeDone: Identifiable {
    let id = UUID()
    let words: String
    let undo: () -> Void
}

struct HomeWhy: Identifiable {
    let id: HomeCardID
    let words: String
}

/// The home screen's sheets, the first run's short set-up, and what is handed over from outside.
struct HomeSheets: ViewModifier {
    @Environment(AppModel.self) private var model
    @Bindable var door: HomeDoor
    @State private var captureOff = false

    /// Something was handed over, and no form put back after a lock is in front of it.
    private var capturesNow: Bool { IntentInbox.shared.pendingCapture != nil && model.sheetTurns.mayOpen(.asked) }

    func body(content: Content) -> some View {
        content
            .modifier(OpensFromControls(door: door))
            // One of Home's is in front, so a form put back after a lock waits until it has gone, and the other way round.
            .onChange(of: door.sheet != nil) { _, isUp in if isUp { model.sheetTurns.take(.asked) } }
            .sheet(item: $door.sheet, onDismiss: { if door.sheet == nil { model.sheetTurns.closed(.asked) } }) { sheet in
                Group {
                    switch sheet {
                    case .newEvent(let seed): EventEditorView(seed: seed)
                    case .reminder(let seed): ReminderEditorView(seed: seed)
                    case .checkIn(let checkIn): CheckInSheet(checkIn: checkIn)
                    case .roughDay(let proposal): RoughDaySheet(proposal: proposal)
                    case .daysOut: DaysOutView(inSheet: true)
                    case .capture: CaptureView()
                    case .sitWithMe: SitWithMeView()
                    case .now: NowView()
                    case .editHome: EditHomeSheet()
                    case .whatToEat: WhatToEatSheet()
                    case .nextWeek: NextWeekSheet()
                    case .whatIUse: WhatIUseView()
                    case .tool(let tool): HomeToolSheet(tool: tool)
                    case .away(let review): AwayReviewSheet(review: review)
                    case .outing(let outing): OutingForm(outing: outing)
                    }
                }
                // A conversation carries on under any of these.
                .talksInFront()
            }
            // The set-up, once, on the first run. Putting it away any way counts as seen. Only while unlocked: as Inglenook
            // locks, the vault in memory is a fresh one, and this opened over the lock screen for someone long set up.
            .sheet(isPresented: Binding(
                get: { model.vault.app.opensSetUp(unlocked: model.state == .unlocked) },
                set: { if !$0, model.state == .unlocked { model.update { $0.app.welcomeSeen = true } } }
            )) { WhatIUseView().talksInFront() }
            // "Read this in Inglenook": Capture picks the item up. If Capture is off, it is dropped unread.
            .onChange(of: capturesNow, initial: true) { _, pending in
                // Looked at again, as a form put back after a lock may have opened in the same moment.
                guard pending, capturesNow else { return }
                if model.captureOn {
                    model.sheetTurns.take(.asked)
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
            .wayOut(.close)
        }
        #if os(macOS)
        .frame(minWidth: 520, minHeight: 560)
        #endif
    }
}

/// Sections made for a list, each as one of the home screen's cards: its header and its rows inside, with a line between
/// them, and its footer under it. One with nothing in it draws nothing.
struct HomeCards<Content: View>: View {
    /// The card they are, for the menu a touch and hold opens. Nil for what isn't one, such as a save that failed.
    var card: HomeCard?
    /// What else there is to do about it, in the same menu.
    var also: [HomeNoteChoice] = []
    @ViewBuilder let content: Content

    var body: some View {
        Group(sections: content) { sections in
            ForEach(sections) { section in
                VStack(alignment: .leading, spacing: 0) {
                    VStack(alignment: .leading, spacing: 10) {
                        if !section.header.isEmpty {
                            section.header
                                .environment(\.headingInInk, true)
                                .font(.headline)
                                .foregroundStyle(Color.primary)
                                .accessibilityAddTraits(.isHeader)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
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
                .homeMenu(card, also: also)
            }
        }
    }
}

extension EnvironmentValues {
    /// True for the headings in the home screen's cards, which are all in ink. In a list a section's
    /// header is muted (`SectionHeader`).
    @Entry var headingInInk = false
}
