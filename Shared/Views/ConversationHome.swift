import InglenookCore
import SwiftUI

// Conversation first (Michael, 26 Dec 2026; docs/plans/conversation-first.md, steps 1 to 3): one
// home screen with the conversation and, beside it, the stage showing what it is about. It is the first
// tab for everyone, in place of Today and Ask, with no switch (Michael, 29 Dec 2026). The Lock Screen
// control and widgets opening it (step 4) are not built.

/// Whether the home screen shows in place of Today, and what a screenshot asks the stage to show.
enum ConversationHome {
    /// Always, but for a debug run that asked otherwise with "-InglenookConversationFirst NO", and for UI
    /// tests that don't ask: most were written for the Today and Ask tabs, and move over one by one.
    static let isOn: Bool = {
        #if DEBUG
        if let asked = argument(after: "-InglenookConversationFirst") { return ["yes", "true", "1"].contains(asked.lowercased()) }
        return !ProcessInfo.processInfo.arguments.contains("-InglenookUITestMode")
        #else
        return true
        #endif
    }()

    #if DEBUG
    /// "-InglenookStageShow meals" (or "day:tomorrow", "person:Ella", any name from
    /// `StageView.names`) opens the stage on that view in UI test mode, for a screenshot with no taps.
    static var stageAsked: String? { argument(after: "-InglenookStageShow") }

    /// "-InglenookStageSplit all" opens the stage over the conversation on an iPhone, and is what the
    /// largest text sizes show first. "-InglenookStageSplit conversation" is the conversation.
    static var stageOpenAsked: Bool? { argument(after: "-InglenookStageSplit").map { $0 == "all" } }

    private static func argument(after flag: String) -> String? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: flag), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }
    #endif
}

/// The home screen: the stage and the conversation. Stage on the left and conversation on the right
/// when wide, as on a call. On an iPhone the conversation has the screen, with the stage as a slim strip
/// over it that opens to the whole of it (Michael, 27 Dec 2026: half each left neither enough room). It
/// opens on the day, which has a Talk button of its own, so the conversation is a choice and not where
/// you have to go (Michael, 29 Dec 2026: `HomeTalk`).
/// At the largest text sizes it is one at a time, with a clear switch between them. A change waits
/// with its Confirm in the conversation; the stage beside it only marks it, so it isn't asked twice.
struct ConversationHomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif
    /// What the stage shows. In memory only, and gone with the screen as Inglenook locks.
    @State private var follower = StageFollower()
    /// The last answered turn the stage has followed, so each answer moves it once.
    @State private var followed: UUID?
    /// Narrow: whether the stage is open over the conversation.
    @State private var stageOpen = false
    /// At the largest text sizes, whether the stage is the one on show.
    @State private var showsStage = false
    /// Whether the day or the conversation comes first has been chosen for this visit.
    @State private var opened = false
    /// What was said to the Talk button, here or on another screen, which is answered out loud.
    @Environment(HomeTalk.self) private var talk
    /// The sheets the stage's buttons open.
    @State private var door = HomeDoor()
    #if DEBUG
    @State private var seedApplied = false
    #endif

    /// The latest turn with an answer, which the stage follows.
    private var answeredTurn: UUID? {
        model.exchanges.last { $0.result != nil }?.id
    }

    var body: some View {
        GeometryReader { proxy in
            if typeSize.isAccessibilitySize {
                oneAtATime
            } else if isWide(proxy.size.width) {
                HStack(spacing: 0) {
                    stage
                    Divider().ignoresSafeArea()
                    conversation()
                        .frame(width: conversationWidth(proxy.size.width))
                }
            } else {
                narrow
            }
        }
        .environment(door)
        .modifier(HomeSheets(door: door))
        .onAppear(perform: openOnTheDay)
        // Siri or another screen handed something over, or a lock put a screen back: the conversation
        // picks each up, so it has to be there.
        .onChange(of: isWanted, initial: true) { _, wanted in if wanted { showConversation() } }
        .onChange(of: stageOpen) { _, open in if !open { model.sawAwayAnswers() } }
        // Something was asked. Said to the Talk button, on the day or on another screen, it is answered out
        // loud and the day stays. From a to-do or another screen, the conversation is where it is. A
        // thread put back after a lock was asked before, so the day stays.
        .onChange(of: model.exchanges.last?.id) {
            guard let asked = model.exchanges.last, asked.result == nil, asked.error == nil,
                  !talk.wasSaid(asked.question), !seedHoldsStage else { return }
            showConversation()
        }
        .onChange(of: answeredTurn, initial: true) { _, turn in follow(turn) }
        // A new conversation: the stage goes back to today.
        .onChange(of: model.exchanges.isEmpty) { _, empty in
            guard empty else { return }
            follower.startAgain()
            followed = nil
        }
        #if DEBUG
        .task { applySeed() }
        #endif
    }

    /// Something waits that only the conversation takes in.
    private var isWanted: Bool {
        IntentInbox.shared.pendingPhrase != nil || IntentInbox.shared.pendingAsk != nil || model.reopenScreen != nil || model.showsAwayAnswer
    }

    /// The day first, unless a question was half typed as Inglenook locked, or something is handed over.
    private func openOnTheDay() {
        guard !opened else { return }
        opened = true
        let day = model.askDraft.isEmpty && !isWanted
        stageOpen = day
        showsStage = day
    }

    /// Test mode only: a screenshot that asked for the stage keeps it when the seeded thread arrives.
    private var seedHoldsStage: Bool {
        #if DEBUG
        return model.isUITest && ConversationHome.stageOpenAsked == true
        #else
        return false
        #endif
    }

    private func isWide(_ width: CGFloat) -> Bool {
        #if os(iOS)
        return sizeClass == .regular && width >= 700
        #else
        return width >= 700
        #endif
    }

    /// The conversation's side when wide: about two fifths, within reason.
    private func conversationWidth(_ width: CGFloat) -> CGFloat {
        min(max(width * 0.4, 340), 480)
    }

    /// The stage in every layout. Confirm sits in the conversation (Michael's answer 104, 27 Dec 2026),
    /// so the stage only marks a change, even when it is on its own, one tap from the conversation.
    private var stage: some View {
        StagePane(follower: $follower) { EmptyView() }.environment(\.conversationIsBeside, true)
    }

    /// Ask, whole, in place of its tab: the thread, or Quick add with no brain (rule 12), what Siri and
    /// other screens hand over, and the question put back after a lock.
    private func conversation(strip: Bool = false, switcher: Bool = false) -> some View {
        NavigationStack {
            AskPage(overAnotherScreen: false, focusesField: false, title: model.vault.app.assistantName ?? AssistantName.standard)
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .safeAreaInset(edge: .top, spacing: 0) {
                    if strip { StageStripBar(view: follower.showing) { stageOpen = true } }
                    if switcher { switchBar }
                }
                .solidHeader()
                // Its tab is Today's place: there is no Ask tab with this home screen.
                .reopensKeptPlace(.today)
        }
    }

    private func showConversation() {
        model.showsAwayAnswer = false
        model.sawAwayAnswers()
        stageOpen = false
        showsStage = false
    }

    /// An iPhone: the day with its Talk button, or the conversation with the day as a strip over it.
    /// One at a time, and not one behind the other: VoiceOver could reach what was covered (audit, 29 Dec
    /// 2026), and two of them would both take what the microphone heard. The model holds the thread and
    /// the question being typed, so nothing is lost by going between them.
    private var narrow: some View {
        Group {
            if stageOpen {
                day { stageOpen = false }
                    .transition(.move(edge: .top).combined(with: .opacity))
            } else {
                conversation(strip: true)
            }
        }
        .animation(.snappy, value: stageOpen)
    }

    /// The day, or whatever the stage shows, over the Talk button. A change is confirmed here, since the
    /// conversation isn't on show.
    private func day(openConversation: @escaping () -> Void) -> some View {
        StagePane(follower: $follower) { HomeTalkBar(isHome: true, openConversation: openConversation) }
            .environment(\.conversationIsBeside, false)
    }

    /// The largest text sizes: one at a time. The conversation has the switch under its header.
    private var oneAtATime: some View {
        Group {
            if showsStage {
                day { showsStage = false }
            } else {
                conversation(switcher: true)
            }
        }
    }

    /// The way back to the day at the largest sizes: one short word, so it stays on one line.
    private var switchBar: some View {
        Button {
            showsStage = true
        } label: {
            Label {
                Text("Overview")
                    .foregroundStyle(Color.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } icon: {
                Image(systemName: "rectangle.on.rectangle")
            }
        }
        .buttonStyle(.bordered)
        .accessibilityLabel("Show the overview")
        .padding(.horizontal)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .background(Brand.page)
        .overlay(alignment: .bottom) { Divider() }
    }

    /// Moves the stage for a new answer, unless your own tap holds it (`StageFollower`).
    private func follow(_ turn: UUID?) {
        guard let turn, turn != followed,
              let exchange = model.exchanges.first(where: { $0.id == turn }), let result = exchange.result else { return }
        followed = turn
        let proposed = result.proposed.compactMap { id in model.pending.first { $0.id == id }?.action }
        let answer = StageAnswer(question: exchange.pasted ? "" : exchange.question,
                                 mentions: result.mentions, proposed: proposed)
        follower.answered(StagePicker.view(for: answer, in: directory, now: Date(), calendar: .current))
    }

    /// The family's people and collections, and each event's day, from the device's own data.
    private var directory: StageDirectory {
        StageDirectory(
            people: model.vault.profiles.people.map { .init(id: $0.id, names: [$0.name] + $0.alsoCalled) },
            collections: model.vault.collections.collections.map { .init(id: $0.id, name: $0.name, owner: $0.owner) },
            eventDays: Dictionary(model.events.map { ($0.id, MealDay.stamp($0.start, calendar: .current)) },
                                  uniquingKeysWith: { first, _ in first }))
    }

    #if DEBUG
    /// Test mode only: the stage and the split a screenshot asked for (`ConversationHome`).
    private func applySeed() {
        guard model.isUITest, !seedApplied else { return }
        seedApplied = true
        if let open = ConversationHome.stageOpenAsked {
            stageOpen = open
            showsStage = open
        }
        if let name = ConversationHome.stageAsked,
           let view = StagePicker.view(named: name, in: directory, now: Date(), calendar: .current) {
            follower.tapped(view)
        }
    }
    #endif
}

extension View {
    /// The header in the page's own colour, so nothing scrolled under it shows through, even at the
    /// largest text sizes. Without the system's effect at the edge of what scrolls: that paints on below
    /// the bar, and hid the date for about 50 points once home had moved (29 Dec 2026).
    func solidHeader() -> some View {
        #if os(iOS)
        self
            .toolbarBackground(Brand.page, for: .navigationBar)
            .toolbarBackgroundVisibility(.visible, for: .navigationBar)
            .scrollEdgeEffectHidden(true, for: .top)
        #else
        self
        #endif
    }
}

extension View {
    /// On one thing that scrolls, straight under a solid header: it fades out below the header once it has
    /// moved, as iOS's own soft edge does. Without it the date was cut in half by a hard line (Michael's
    /// iPhone, 30 Dec 2026). Nothing is painted over it at rest.
    func fadesUnderHeader() -> some View { modifier(FadesUnderHeader()) }
}

private struct FadesUnderHeader: ViewModifier {
    @State private var hasMoved = false

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > 1 } action: { _, moved in
                hasMoved = moved
            }
            .overlay(alignment: .top) {
                LinearGradient(colors: [Brand.page, Brand.page.opacity(0)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 28)
                    .opacity(hasMoved ? 1 : 0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
    }
}

/// The slim strip over the conversation on an iPhone: what the stage would show, in a line. A tap or a
/// pull down opens it. One line at most, cut with an ellipsis, and whole for VoiceOver.
struct StageStripBar: View {
    @Environment(AppModel.self) private var model
    let view: StageView
    let open: () -> Void

    var body: some View {
        let title = StageTitle.words(view, model: model)
        let detail = detail
        Button(action: open) {
            HStack(spacing: 8) {
                Text(title)
                    .fontWeight(.semibold)
                    .foregroundStyle(Color.primary)
                    .layoutPriority(1)
                if let detail {
                    Text(detail).foregroundStyle(Brand.inkMuted)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.down")
                    .foregroundStyle(Brand.inkMuted)
            }
            .font(.subheadline)
            .lineLimit(1)
            .truncationMode(.tail)
            .padding(.horizontal)
            // A target of its own (44 points), as the accessibility audit asks.
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(Brand.page)
        .overlay(alignment: .bottom) { Divider() }
        .simultaneousGesture(DragGesture(minimumDistance: 12).onEnded { if $0.translation.height > 24 { open() } })
        .accessibilityLabel([title, detail].compactMap { $0 }.joined(separator: ", "))
        .accessibilityHint("Shows it in full")
    }

    /// "4 things on, 1 clash". Only for a day: the rest say enough by their names.
    private var detail: String? {
        guard model.vault.policy.allows(.read, on: .calendar), !model.systemRefusesCalendars else { return nil }
        let day: Date
        switch view {
        case .today: day = Date()
        case .day(let stamp):
            // Only the week Inglenook holds: another is read as its day comes on show.
            guard let date = MealDay.date(stamp, calendar: .current),
                  WeekStrip.page(of: date, now: Date(), calendar: .current) == 0 else { return nil }
            day = date
        default: return nil
        }
        return StageStrip.words(day: day, now: Date(), events: model.events, clashes: model.clashes, reminders: model.reminders,
                                calendar: .current)
    }
}
