import InglenookCore
import SwiftUI

// Conversation first (Michael, 26 Dec 2026; docs/plans/conversation-first.md, steps 1 to 3): one
// home screen with the conversation and, beside it, the stage showing what it is about. Not for
// anyone yet: it shows only with "-InglenookConversationFirst YES" in a debug build, in place of
// Today on the first tab, so nothing changes for anyone by default. The Lock Screen control,
// widgets opening it, and making it the first screen (steps 4 and 5) are not built.

/// Whether the home screen shows in place of Today, and what a screenshot asks the stage to show.
enum ConversationHome {
    /// "-InglenookConversationFirst YES", in a debug build only.
    static let isOn: Bool = {
        #if DEBUG
        guard let value = argument(after: "-InglenookConversationFirst") else { return false }
        return ["yes", "true", "1"].contains(value.lowercased())
        #else
        return false
        #endif
    }()

    #if DEBUG
    /// "-InglenookStageShow meals" (or "day:tomorrow", "person:Ella", any name from
    /// `StageView.names`) opens the stage on that view in UI test mode, for a screenshot with no taps.
    static var stageAsked: String? { argument(after: "-InglenookStageShow") }

    /// "-InglenookStageSplit all" or "conversation" opens the iPhone layout with all of the stage or
    /// more of the conversation; "-InglenookStageSplit conversation" at the accessibility sizes opens
    /// on the conversation.
    static var splitAsked: StageSplit? { argument(after: "-InglenookStageSplit").flatMap(StageSplit.init(rawValue:)) }

    private static func argument(after flag: String) -> String? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: flag), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }
    #endif
}

/// How the stage and the conversation share a narrow screen: the stage on top, the conversation
/// under it. Swiping the stage up gives it all the screen; down gives the conversation more.
enum StageSplit: String, CaseIterable {
    case conversation, half, all

    /// The stage's share of the height.
    var stageShare: CGFloat {
        switch self {
        case .conversation: 0.3
        case .half: 0.5
        case .all: 1
        }
    }

    var moreStage: StageSplit {
        switch self {
        case .conversation: .half
        case .half, .all: .all
        }
    }

    var moreConversation: StageSplit {
        switch self {
        case .all: .half
        case .half, .conversation: .conversation
        }
    }

    var spoken: String {
        switch self {
        case .conversation: "More of the conversation"
        case .half: "Half and half"
        case .all: "All of the overview"
        }
    }
}

/// The home screen: the stage and the conversation. Stage on the left and conversation on the right
/// when wide, as on a call; stage above and conversation below when narrow; and at the largest text
/// sizes one at a time, with a clear switch between them.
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
    @State private var split: StageSplit = .half
    /// At the largest text sizes, whether the stage is the one on show.
    @State private var showsStage = true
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
                    conversation
                        .frame(width: conversationWidth(proxy.size.width))
                }
            } else {
                stacked(height: proxy.size.height)
            }
        }
        // While the home screen is up, its conversation shows the consent sheet, not the Ask tab
        // behind it: one request, one sheet, as with Ask over another screen.
        .onAppear { model.askingOverAnotherScreen = true }
        .onDisappear { model.askingOverAnotherScreen = false }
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

    private var stage: some View {
        StagePane(follower: $follower)
    }

    /// Ask, as the tab shows it: the thread, or Quick add with no brain (rule 12).
    private var conversation: some View {
        NavigationStack {
            AskPage(overAnotherScreen: true, focusesField: false)
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
        }
    }

    /// Narrow: the stage on top, the handle, and the conversation under it.
    private func stacked(height: CGFloat) -> some View {
        // Tall enough to be a target of its own (44 points), as the accessibility audit asks.
        let handle: CGFloat = 44
        let stageHeight = split == .all ? max(height - handle, 0) : max((height - handle) * split.stageShare, 0)
        return VStack(spacing: 0) {
            stage
                .frame(height: stageHeight)
            StageHandle(split: $split)
                .frame(height: handle)
            if split != .all {
                conversation
                    .frame(maxHeight: .infinity)
            }
        }
        .animation(.snappy, value: split)
    }

    /// The largest text sizes: one at a time, with a switch that says what it shows.
    private var oneAtATime: some View {
        VStack(spacing: 0) {
            Button {
                showsStage.toggle()
            } label: {
                Label {
                    Text(showsStage ? "Show the conversation" : "Show the overview")
                        .foregroundStyle(Color.primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } icon: {
                    Image(systemName: showsStage ? "bubble.left" : "rectangle.on.rectangle")
                }
            }
            .buttonStyle(.bordered)
            .padding(.horizontal)
            .padding(.vertical, 8)
            .background(Brand.page)
            if showsStage {
                stage
            } else {
                conversation
            }
        }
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
        if let split = ConversationHome.splitAsked {
            self.split = split
            showsStage = split != .conversation
        }
        if let name = ConversationHome.stageAsked,
           let view = StagePicker.view(named: name, in: directory, now: Date(), calendar: .current) {
            follower.tapped(view)
        }
    }
    #endif
}

/// The handle between the stage and the conversation on a narrow screen. Swipe up for all of the
/// stage, down for more of the conversation. VoiceOver adjusts it, and a tap goes back to half.
struct StageHandle: View {
    @Binding var split: StageSplit

    var body: some View {
        Capsule()
            .fill(Brand.inkMuted)
            .frame(width: 40, height: 5)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Brand.page)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 10)
                    .onEnded { value in
                        if value.translation.height < -24 {
                            split = split.moreStage
                        } else if value.translation.height > 24 {
                            split = split.moreConversation
                        }
                    }
            )
            .onTapGesture { split = .half }
            .accessibilityElement()
            .accessibilityLabel("Overview and conversation")
            .accessibilityValue(split.spoken)
            .accessibilityHint("Swipe up or down to share the screen differently")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: split = split.moreStage
                case .decrement: split = split.moreConversation
                @unknown default: break
                }
            }
    }
}
