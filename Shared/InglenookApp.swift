import EventKit
import InglenookCore
import SwiftUI
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

@main
struct InglenookApp: App {
    @State private var model = AppModel()
    #if os(iOS)
    /// Receives a family invite someone tapped, which SwiftUI can't.
    @UIApplicationDelegateAdaptor(FamilyInviteAppDelegate.self) private var inviteDelegate
    #endif
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // Before launch finishes, so a check-in button that launched Inglenook isn't missed.
        NotificationResponder.shared.install()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                // The look chosen in Settings, Look. Standard sets nothing.
                .lookRoot()
                // The sheet a child picks a sticker from, after a chore is ticked on any screen.
                .asksForStickers()
                .environment(model)
                // An event added elsewhere, or by someone the calendar is shared with, shows on an
                // open Today or Board, and a new day is read as it starts.
                .onReceive(NotificationCenter.default.publisher(for: .EKEventStoreChanged).receive(on: RunLoop.main)) { _ in
                    model.calendarStoreChanged()
                }
                .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in
                    Task { await model.refresh() }
                }
                #if os(iOS)
                // Hides content from the app switcher snapshot. The overlay covers the screen
                // underneath; the cover's own window is above any sheet that is open. Both wait behind a
                // permission prompt Inglenook just asked for, and never in the background (`CoverHold`).
                .overlay {
                    if PermissionPrompt.shared.hold.covers(isUnlocked: model.state == .unlocked, isActive: scenePhase == .active,
                                                           inBackground: scenePhase == .background, at: PermissionPrompt.now) {
                        PrivacyCover()
                    }
                }
                .onAppear {
                    PrivacyCoverWindows.shared.install { [model] in model.state == .unlocked }
                }
                // The phone is locking with Inglenook still running: it locks too, whatever grace
                // is set in Settings. A suspended app isn't told, so the grace's own time is the
                // limit then.
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataWillBecomeUnavailableNotification)) { _ in
                    model.deviceLocked()
                }
                #elseif os(macOS)
                // Quitting doesn't take a Mac's app to the background, so a save still waiting
                // for its second is written now.
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
                    model.saveWaitingChanges()
                }
                #endif
        }
        #if os(macOS)
        .defaultSize(width: 1100, height: 760)
        #endif
        // The menu bar on the Mac, and the shortcut list on an iPad with a keyboard.
        .commands { InglenookCommands() }
        #if os(iOS)
        // A new clash added while Inglenook is closed. Reads only the calendar and the small
        // file outside the vault, never the vault itself.
        .backgroundTask(.appRefresh(BackgroundNudges.identifier)) {
            await BackgroundNudges.run()
        }
        #endif
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background:
                // Locks at once unless a grace is set in Settings, which starts the clock instead.
                model.leftForeground()
                #if os(iOS)
                BackgroundNudges.schedule()
                #endif
            case .inactive:
                // On the way back from the background, behind the cover: lock if the grace is over.
                model.cameToForeground()
            case .active:
                model.cameToForeground()
                model.sweepCaptureInbox()
                // Siri may have handed something over while Inglenook was open.
                if model.state == .unlocked {
                    model.countSavedDetails()
                    model.countSavedEmails()
                }
                model.syncDevicesIfOn()
                Task { await model.refresh() }
            default: break
            }
        }

        #if os(macOS)
        // Inglenook, Settings, or Command-comma. The same screen as the Settings tab, and locked
        // whenever the app is.
        Settings {
            RootView(unlocked: { SettingsView() })
                .lookRoot()
                .environment(model)
                .frame(minWidth: 560, minHeight: 600)
        }
        #endif
    }
}

extension EnvironmentValues {
    /// Switches this window's tab, as tapping it in the tab bar does.
    @Entry var openTab = OpenTabAction(window: nil)
    /// How many times Home's tab was tapped with Home already in front (`WindowTab.homeTaps`).
    @Entry var homeTaps = 0
}

/// Switches a window's tab. It holds the window's own `WindowTab`, compared by identity, rather
/// than a closure: a closure is new on every update, so each view reading it redrew whenever
/// `MainTabs` did.
struct OpenTabAction {
    fileprivate let window: WindowTab?

    @MainActor func callAsFunction(_ tab: AppTab) {
        window?.selected = tab
    }
}

/// The tab one window shows. Each window has its own, so two windows on a Mac or an iPad can
/// show different tabs.
@MainActor
@Observable
final class WindowTab {
    /// With the conversation-first home screen there is no Ask tab: whatever opens Ask opens Home,
    /// where the conversation is.
    var selected: AppTab {
        didSet {
            if ConversationHome.isOn, selected == .ask {
                selected = .today
            } else if oldValue == .today, selected == .today {
                homeTaps += 1
            }
        }
    }
    /// Counts each tap on Home's tab while Home is in front, which goes back to the day.
    private(set) var homeTaps = 0

    init(_ selected: AppTab) {
        self.selected = ConversationHome.isOn && selected == .ask ? .today : selected
    }
}

/// On an iPad at the accessibility text sizes the top tab bar has no room for all five tabs, and
/// Settings went behind its arrow. There, the other tabs' toolbars carry a Settings button. Making
/// the tabs a sidebar instead stopped sheets opening from inside Settings (25 Dec 2026), so the
/// tab bar itself is left as iOS draws it.
struct SettingsWithinReach: ViewModifier {
    var enabled = true
    @Environment(\.openTab) private var openTab
    @Environment(\.dynamicTypeSize) private var typeSize
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

    func body(content: Content) -> some View {
        content.toolbar {
            #if os(iOS)
            if enabled, typeSize.isAccessibilitySize, sizeClass == .regular {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        openTab(.settings)
                    } label: {
                        Label("Settings", systemImage: "gearshape")
                    }
                }
            }
            #endif
        }
    }
}

extension View {
    func settingsWithinReach(_ enabled: Bool = true) -> some View {
        modifier(SettingsWithinReach(enabled: enabled))
    }
}

/// The focused window's tab and Find, for the menu commands. Find is a counter To do watches,
/// not a closure: a closure can't be compared, so it would refresh the menus on every update.
extension FocusedValues {
    @Entry var selectedTab: Binding<AppTab>?
    @Entry var findRequest: Binding<Int>?
}

/// The Go menu, with a shortcut for each tab, and Find. Each needs an unlocked window in front.
struct InglenookCommands: Commands {
    @FocusedValue(\.selectedTab) private var selectedTab
    @FocusedValue(\.findRequest) private var findRequest

    var body: some Commands {
        CommandMenu("Go") {
            ForEach(Array(AppTab.shown.enumerated()), id: \.element) { index, tab in
                Button(tab == .today && ConversationHome.isOn ? "Home" : tab.title) { selectedTab?.wrappedValue = tab }
                    .keyboardShortcut(KeyEquivalent(Character(String(index + 1))))
                    .disabled(selectedTab == nil)
            }
        }
        #if os(iOS)
        // UIKit's own Find also takes Command-F, and which one wins is undefined. Nothing in
        // Inglenook uses UIKit's Find, so Find in To do takes its place.
        CommandGroup(replacing: .textEditing) { findInToDo }
        #else
        // On the Mac this group also holds Spelling, Substitutions and Speech, so it stays.
        CommandGroup(after: .textEditing) { findInToDo }
        #endif
    }
}

extension InglenookCommands {
    private var findInToDo: some View {
        Button("Find in To do") {
            selectedTab?.wrappedValue = .toDo
            findRequest?.wrappedValue += 1
        }
        .keyboardShortcut("f")
        .disabled(findRequest == nil)
    }
}

struct PrivacyCover: View {
    var body: some View {
        ZStack {
            Rectangle().fill(.background)
            VStack(spacing: 16) {
                StillMark()
                Text("Inglenook")
                    .font(BrandLook.shared.display(.title, weight: .semibold))
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// The lock screen until Face ID or Touch ID unlocks the vault, then the app.
struct RootView<Unlocked: View>: View {
    @Environment(AppModel.self) private var model
    let unlocked: () -> Unlocked

    var body: some View {
        #if DEBUG
        // UI tests audit the share extension's sheet here, as the extension can't be driven from them.
        if let outcome = Self.shareSheetPreview {
            ShareSheetView(outcome: outcome) {}
        } else {
            content
        }
        #else
        content
        #endif
    }

    #if DEBUG
    private static var shareSheetPreview: ShareOutcome? {
        let arguments = ProcessInfo.processInfo.arguments
        guard arguments.contains("-InglenookUITestMode") else { return nil }
        if arguments.contains("-InglenookShareSheetKept") { return .kept }
        if arguments.contains("-InglenookShareSheetRefused") {
            return .refused(CaptureInbox.Problem.full.message)
        }
        return nil
    }
    #endif

    @ViewBuilder private var content: some View {
        switch model.state {
        case .unlocked:
            // The sitter's sheet takes the place of everything, so nothing behind it can be reached.
            if let page = model.dayDesk.sitter {
                SitterOnlyView(page: page)
            } else {
                unlocked().modifier(TalksInThisWindow())
            }
        case .locked, .unlocking, .failed:
            #if os(iOS)
            // The Board as a screen on an iPad, up while Inglenook is locked. Anything else on it asks to unlock.
            if model.docked != nil {
                DockedBoardView()
            } else {
                LockView()
            }
            #else
            LockView()
            #endif
        }
    }
}

extension RootView where Unlocked == MainTabs {
    init() { self.init(unlocked: { MainTabs() }) }
}

enum AppTab: Hashable, CaseIterable {
    case today, toDo, board, ask, settings

    var title: String {
        switch self {
        case .today: "Today"
        case .toDo: "To do"
        case .board: "Board"
        case .ask: "Ask"
        case .settings: "Settings"
        }
    }
}

extension AppTab {
    /// The tabs there are. The conversation-first home screen does Ask's job, so Ask has none.
    @MainActor static var shown: [AppTab] { allCases.filter { !($0 == .ask && ConversationHome.isOn) } }
}

struct MainTabs: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        // A window opens on the tab the model has: Home after a lock (`packKeptPlace`), and in a second
        // window the one last in front. Read here, once a window's tabs are made.
        WindowTabs(opening: model.selectedTab)
    }
}

/// One window's tabs. The tab bar is bound straight to the window's own `WindowTab`, and the
/// model hears of a change after it. A binding made by hand, which wrote to the model from inside
/// the tab bar's update, made SwiftUI warn of changes published within a view update and redraw.
private struct WindowTabs: View {
    @Environment(AppModel.self) private var model
    @State private var window: WindowTab
    @State private var findRequest = 0

    init(opening tab: AppTab) {
        _window = State(initialValue: WindowTab(tab))
    }

    private var selection: Binding<AppTab> { Bindable(window).selected }

    /// Shows the conversation itself, the way a question handed over does: Home may be on the day.
    private func openConversation() {
        window.selected = .ask
        if IntentInbox.shared.pendingAsk == nil { IntentInbox.shared.pendingAsk = .onlyOpens }
    }

    var body: some View {
        // A tab bar on iPhone; a sidebar on iPad and Mac.
        TabView(selection: selection) {
            // Five tabs is the most an iPhone shows without a "More" tab. Skills live under Settings.
            // The home screen, with the day and the conversation. Today and Ask are tabs of their own
            // only for UI tests written for them (`ConversationHome`).
            if ConversationHome.isOn {
                Tab("Home", systemImage: "house", value: AppTab.today) { ConversationHomeView().onDisappear { model.homeControl.stopFollowing() } }
                    // As on Ask below, whose place it takes.
                    .badge(model.pending.count)
            } else {
                Tab("Today", systemImage: "calendar", value: AppTab.today) { TodayView().onDisappear { model.homeControl.stopFollowing() } }
            }
            Tab("To do", systemImage: "checklist", value: AppTab.toDo) { ToDoView(findRequest: findRequest) }
            Tab("Board", systemImage: "rectangle.grid.2x2", value: AppTab.board) { BoardView() }
            if !ConversationHome.isOn {
                Tab("Ask", systemImage: "bubble.left", value: AppTab.ask) { AskView().onDisappear { model.homeControl.stopFollowing() } }
                    // The changes waiting for a tap, so every tab says something waits, and Settings
                    // too, which has no Ask bar. Inside the app only: nothing shows while locked (rule 10).
                    .badge(model.pending.count)
            }
            Tab("Settings", systemImage: "gearshape", value: AppTab.settings) { SettingsView() }
        }
        .tabViewStyle(.sidebarAdaptable)
        .environment(\.openTab, OpenTabAction(window: window))
        .environment(\.homeTaps, window.homeTaps)
        // The model keeps the tab last in front, for after a lock and for the kept place.
        .onChange(of: window.selected, initial: true) { before, tab in
            if before != tab { model.putAwayReopenedScreen() }
            if model.selectedTab != tab { model.selectedTab = tab }
        }
        #if DEBUG
        // Test mode only: opens what a screenshot asked for (`AppModel+ShotsForTests.swift`).
        .task { await model.openForScreenshot() }
        #endif
        // Everything was erased: every window goes back to Today, where the welcome opens.
        .onChange(of: model.erasures) { window.selected = .today }
        // After a lock, the event or reminder form you were filling in opens again (Michael's decision, 23 Dec 2026).
        .reopensKeptForm()
        .focusedSceneValue(\.selectedTab, selection)
        .focusedSceneValue(\.findRequest, $findRequest)
        // The speaking mark, on a screen with no bar of its own to say how a conversation stands.
        .overlay(alignment: .topTrailing) {
            SpeakingMarkOverlay(openAsk: openConversation)
        }
        #if os(iOS)
        // A hands-free conversation carries on from any tab, like a call.
        .handsFreeCall()
        #endif
        // Siri handed over an event to add: show Ask, which picks it up.
        .onChange(of: IntentInbox.shared.pendingPhrase, initial: true) { _, phrase in
            if phrase != nil { window.selected = .ask }
        }
        // "Break this down" on a to-do: show Ask, which asks it.
        .onChange(of: IntentInbox.shared.pendingAsk, initial: true) { _, ask in
            if ask != nil { window.selected = .ask }
        }
        // "Talk to Inglenook": show Ask, where the mic starts listening.
        .onChange(of: IntentInbox.shared.startTalking, initial: true) { _, talk in
            if talk { window.selected = .ask }
        }
        // Siri handed over a chore: show To do, which opens the form.
        .onChange(of: IntentInbox.shared.pendingChore, initial: true) { _, chore in
            if chore != nil { window.selected = .toDo }
        }
        // A check-in's notification was tapped: show Today and record the button pressed.
        .onChange(of: NotificationResponder.shared.pendingCheckIn, initial: true) { _, response in
            guard response != nil else { return }
            window.selected = .today
            Task { await model.takeCheckInResponse() }
        }
        // Done was pressed on a check-in's notification without opening Inglenook: take it in now
        // if unlocked. Otherwise the next unlock does.
        .onChange(of: NotificationResponder.shared.ledgerTicks) { _, _ in
            Task { await model.syncCheckIns() }
        }
        #if os(iOS)
        // A control was pressed: Home, which opens what it asked for.
        .onChange(of: ControlDoor.shared.wanted, initial: true) { _, place in
            if place != nil { window.selected = .today }
        }
        #endif
        // "Read this in Inglenook" handed something over: show Today, which opens Capture.
        .onChange(of: IntentInbox.shared.pendingCapture != nil, initial: true) { _, pending in
            if pending { window.selected = .today }
        }
    }
}

struct LockView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @State private var confirmStartAgain = false

    var body: some View {
        VStack(spacing: 24) {
            // The words scroll, centred while they fit, above buttons that stay in reach: at the
            // largest text size the sentence was cut off between two spacers (25 Dec 2026).
            GeometryReader { proxy in
                ScrollView {
                    words
                        .frame(maxWidth: .infinity, minHeight: proxy.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
                // When the words run past the screen, the scroll bar shows that there is more.
                .scrollIndicatorsFlash(onAppear: true)
            }
            buttons
        }
        .padding(32)
        // An alert, as Erase is, so there is a Cancel on an iPhone too (Michael, 29 Dec 2026).
        .alert("Start again with an empty Inglenook?", isPresented: $confirmStartAgain) {
            Button("Cancel", role: .cancel) {}
            Button("Erase and start again", role: .destructive) {
                Task { await model.startAgain() }
            }
        } message: {
            Text("People, meals, collections, gift ideas, stars, check-ins and settings on this device are deleted. They can't be opened as they are. If you saved an encrypted copy, you can restore it next. Your calendars, reminders and photos are not touched.")
        }
        // Face ID can't run while the app is in the background, which is where a lock on leaving
        // happens. So Inglenook asks once it is in front, at launch and on every return.
        .onChange(of: scenePhase, initial: true) { _, phase in
            guard phase == .active, model.state == .locked, !model.staysLocked else { return }
            Task { await model.unlock() }
        }
    }

    private var words: some View {
        VStack(spacing: 24) {
            // The lock screen is one of the places the arch appears (docs/design/brand.md).
            StillMark()
            // A display title: the lock screen is one of the places the name is set large.
            Text(model.vaultFailure == nil ? "Inglenook is locked" : "Inglenook can't open your data")
                .font(BrandLook.shared.display(.title, weight: .semibold))
                .multilineTextAlignment(.center)
            if model.vaultFailure == nil {
                Text("Your family's data is encrypted on this device. Unlock with Face ID, Touch ID or your passcode.")
                    .foregroundStyle(Brand.inkMuted)
                    .multilineTextAlignment(.center)
            }
            if case .failed(let message) = model.state {
                Label(message, systemImage: "exclamationmark.octagon")
                    .multilineTextAlignment(.center)
            }
            if let more = whatToDo {
                Text(more).multilineTextAlignment(.center)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// What happened and what helps, for each way the vault can fail to open.
    private var whatToDo: String? {
        let copy = "If you saved an encrypted copy, start again, then restore it in Settings, Encrypted copy. Your calendars, reminders and photos are not touched."
        switch model.vaultFailure {
        case .keyMissing: return "This happens when the phone's passcode is turned off, which deletes the key. " + copy
        case .cannotOpen: return "The file may be damaged. Try again first. " + copy
        case .unreadable: return "This is Inglenook \(Self.version)."
        case .wrongKeySize, nil: return nil
        }
    }

    private static var version: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] as? String ?? "") (\(info?["CFBundleVersion"] as? String ?? ""))"
    }

    @ViewBuilder
    private var buttons: some View {
        if model.vaultCannotOpen {
            Button {
                confirmStartAgain = true
            } label: {
                Text("Erase and start again")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
        }
        Button {
            Task { await model.unlock() }
        } label: {
            Text(model.state == .unlocking ? "Unlocking…" : model.vaultFailure == nil ? "Unlock" : "Try again")
                .frame(maxWidth: .infinity)
        }
        // Solid, not glass: a label on glass fails the contrast audit.
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
        .foregroundStyle(Brand.onTile)
        .controlSize(.large)
        .disabled(model.state == .unlocking)
    }
}
