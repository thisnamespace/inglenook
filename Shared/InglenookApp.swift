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
                // The look chosen in Look and voice. Standard sets nothing.
                .lookRoot()
                // A month in a date picker starts its weeks on Monday, as every week here does.
                .environment(\.calendar, .mondayFirst)
                // The sheet a child picks a sticker from, after a chore is ticked on any screen.
                .asksForStickers()
                .environment(model)
                // An event added elsewhere, or by someone the calendar is shared with, shows on an
                // open Home or Calendar, and a new day is read as it starts.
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
                // A month in a date picker starts its weeks on Monday, as every week here does.
                .environment(\.calendar, .mondayFirst)
                .environment(model)
                .frame(minWidth: 560, minHeight: 600)
        }
        #endif
    }
}

extension EnvironmentValues {
    /// Switches this window's tab, as tapping it in the tab bar does, or opens a page inside one.
    @Entry var openTab = OpenTabAction(window: nil)
    /// How many times Home's tab was tapped with Home already in front (`WindowTab.homeTaps`).
    @Entry var homeTaps = 0
    /// Opens You, from your face: what only changes things for you.
    @Entry var openYou = OpenYouAction(window: nil)
    /// Starts the tour, over this window's tabs.
    @Entry var startTour = StartTourAction(window: nil)
}

/// Switches a window's tab. It holds the window's own `WindowTab`, compared by identity, rather
/// than a closure: a closure is new on every update, so each view reading it redrew whenever
/// `MainTabs` did.
struct OpenTabAction {
    fileprivate let window: WindowTab?

    @MainActor func callAsFunction(_ tab: AppTab) {
        window?.show(tab)
    }

    /// A feature, on its own tab with the way back to it.
    @MainActor func callAsFunction(_ place: FeaturePlace) {
        window?.open(.place(place))
    }

    /// Calendar, on the day, the week or everyone.
    @MainActor func callAsFunction(_ shows: CalendarShow) {
        window?.calendarShows = shows
        window?.show(.calendar)
    }
}

/// Opens You over the window. It holds the window for the reason `OpenTabAction` does.
struct OpenYouAction {
    fileprivate let window: WindowTab?

    @MainActor func callAsFunction() {
        window?.showsYou = true
    }
}

/// Starts the tour. It holds the window for the reason `OpenTabAction` does.
struct StartTourAction {
    fileprivate let window: WindowTab?

    @MainActor func callAsFunction() {
        window?.tour = .home
    }
}

/// The tab one window shows. Each window has its own, so two windows on a Mac or an iPad can
/// show different tabs.
@MainActor
@Observable
final class WindowTab {
    var selected: AppTab {
        // Home's tab, tapped with Home in front.
        didSet { if oldValue == .today, selected == .today { homeTaps += 1 } }
    }
    /// Counts each tap on Home's tab while Home is in front, which goes back to the day.
    private(set) var homeTaps = 0
    /// Calendar's day, week or everyone, as last chosen in this window.
    var calendarShows = CalendarShow.week
    /// What Everyday and Family were last asked to open from outside. The visit goes up each time, which starts that
    /// tab's pages again from there.
    private(set) var stops: [AppTab: PlaceStop] = [:]
    private(set) var visits: [AppTab: Int] = [:]
    var showsYou = false
    /// Where the tour is, while it is on.
    var tour: TourStop?

    /// - Parameter start: test mode only, where "-InglenookOpenTab" asked to begin.
    init(_ selected: AppTab, start: StartingPlace? = nil) {
        self.selected = selected
        switch start {
        case .calendar(let shows): calendarShows = shows
        case .feature(let place): stops[AppTab(place.tab)] = .place(place)
        case .you: showsYou = true
        default: break
        }
    }

    /// Shows a tab that wasn't tapped, so it isn't counted as a tap on Home's.
    func show(_ tab: AppTab) {
        if selected != tab { selected = tab }
    }

    func open(_ stop: PlaceStop) {
        let tab = AppTab(stop.tab)
        stops[tab] = stop
        visits[tab, default: 0] += 1
        show(tab)
    }
}

/// On an iPad at the accessibility text sizes the top tab bar may have no room for every tab, and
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

/// The focused window's tab and Find, for the menu commands. Find is a counter the window watches,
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
            ForEach(Array(AppTab.allCases.enumerated()), id: \.element) { index, tab in
                Button(tab.title) { selectedTab?.wrappedValue = tab }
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
            // The window opens To do in Everyday with its search open.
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

/// The five tabs (agreed 1 Jan 2027). Home holds the day and the conversation, and You opens from your face.
enum AppTab: Hashable, CaseIterable {
    case today, calendar, everyday, family, settings

    init(_ place: MainPlace) {
        switch place {
        case .home, .you: self = .today
        case .calendar: self = .calendar
        case .everyday: self = .everyday
        case .family: self = .family
        case .settings: self = .settings
        }
    }

    var place: MainPlace {
        switch self {
        case .today: .home
        case .calendar: .calendar
        case .everyday: .everyday
        case .family: .family
        case .settings: .settings
        }
    }

    var title: String { place.title }
}

struct MainTabs: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        // A window opens on the tab the model has: Home after a lock (`packKeptPlace`), from where it goes to the
        // tab of anything that opens again (`reopensKeptForm`), and in a second
        // window the one last in front. Read here, once a window's tabs are made.
        WindowTabs(opening: model.selectedTab, start: model.startingPlace)
    }
}

/// One window's tabs. The tab bar is bound straight to the window's own `WindowTab`, and the
/// model hears of a change after it. A binding made by hand, which wrote to the model from inside
/// the tab bar's update, made SwiftUI warn of changes published within a view update and redraw.
private struct WindowTabs: View {
    @Environment(AppModel.self) private var model
    @State private var window: WindowTab
    @State private var findRequest = 0
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var width: CGFloat = 0
    #endif
    /// Test mode only: where "-InglenookOpenTab" asked to begin.
    private let start: StartingPlace?

    init(opening tab: AppTab, start: StartingPlace?) {
        self.start = start
        _window = State(initialValue: WindowTab(tab, start: start))
    }

    private var selection: Binding<AppTab> { Bindable(window).selected }

    /// Shows the conversation itself, the way a question handed over does: Home may be on the day.
    private func openConversation() {
        window.show(.today)
        if IntentInbox.shared.pendingAsk == nil { IntentInbox.shared.pendingAsk = .onlyOpens }
    }

    /// Something was handed over from outside, and shows on this tab. What was put back after a lock leaves the tab alone.
    private func comeHome() {
        model.tookHandedOver = true
        window.show(.today)
    }

    #if os(iOS)
    /// The width the tab bar is told it has. Told an iPad is narrow, iOS puts the tabs along the foot, all five of
    /// them (`TabBarFit`). Only the bar is told so: each page inside it still has the iPad's own width.
    private var barSizeClass: UserInterfaceSizeClass? {
        let text: TabBarFit.Text = typeSize.isAccessibilitySize ? .accessibility : typeSize > .large ? .large : .usual
        return sizeClass == .regular && TabBarFit.goesAtTheFoot(width: width, text: text) ? .compact : sizeClass
    }
    #endif

    /// What every tab's page is told: which tab it is on, and the window's own width, whatever the bar was told.
    private func page(_ content: some View, on tab: AppTab) -> some View {
        content
            .environment(\.ownTab, tab)
            #if os(iOS)
            .environment(\.horizontalSizeClass, sizeClass)
            #endif
    }

    /// A tab bar on iPhone and a narrow iPad; a sidebar or a bar along the top on a wide iPad and Mac. One bar to ask or tell Inglenook sits above the tabs on
    /// every one of them, and on the pages inside them (`asksFromHere`). Home has it from the same place.
    private var tabs: some View {
        TabView(selection: selection) {
            Tab(AppTab.today.title, systemImage: "house", value: AppTab.today) {
                page(ConversationHomeView().onDisappear { model.homeControl.stopFollowing() }, on: .today)
            }
            // The changes waiting for a tap, so every tab says something waits. Inside the app only: nothing
            // shows while locked (rule 10).
            .badge(model.pending.count)
            Tab(AppTab.calendar.title, systemImage: "calendar", value: AppTab.calendar) {
                page(CalendarTabView(shows: Bindable(window).calendarShows).asksFromHere(), on: .calendar)
            }
            Tab(AppTab.everyday.title, systemImage: "square.grid.2x2", value: AppTab.everyday) {
                page(PlacesTabView(tab: .everyday, stop: window.stops[.everyday]).id(window.visits[.everyday, default: 0]).asksFromHere(), on: .everyday)
            }
            Tab(AppTab.family.title, systemImage: "person.2", value: AppTab.family) {
                page(PlacesTabView(tab: .family, stop: window.stops[.family]).id(window.visits[.family, default: 0]).asksFromHere(), on: .family)
            }
            Tab(AppTab.settings.title, systemImage: "gearshape", value: AppTab.settings) {
                page(SettingsView().asksFromHere(), on: .settings)
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        #if os(iOS)
        .environment(\.horizontalSizeClass, barSizeClass)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        #endif
        // You, over whatever is showing. On a view of its own: two sheets on one view get in each other's way.
        .background {
            Color.clear.sheet(isPresented: Bindable(window).showsYou) { YouView().talksInFront() }
        }
        .environment(\.openTab, OpenTabAction(window: window))
        .environment(\.homeTaps, window.homeTaps)
        .environment(\.openYou, OpenYouAction(window: window))
        .environment(\.startTour, StartTourAction(window: window))
        .overlay(alignment: .bottom) { TourCard(stop: Bindable(window).tour) { window.show(AppTab($0)) } }
    }

    var body: some View {
        tabs
        // The model keeps the tab last in front, for a second window and for the kept place.
        .onChange(of: window.selected, initial: true) { before, tab in
            if before != tab, before == model.reopenTab { model.putAwayReopenedScreen() }
            if model.selectedTab != tab { model.selectedTab = tab }
            // What was said on one tab doesn't follow you to the next.
            if before != tab { ResultDesk.shared.putAway() }
        }
        // Find in To do: Everyday, on To do, with its search open.
        .onChange(of: findRequest) { window.open(.finding) }
        #if DEBUG
        .onAppear {
            // Once: unlocking again returns to where you were.
            model.startingPlace = nil
            if start == .conversation { openConversation() }
        }
        // Test mode only: opens what a screenshot asked for (`AppModel+ShotsForTests.swift`).
        .task { await model.openForScreenshot() }
        #endif
        // Everything was erased: every window goes back to Home, where the welcome opens.
        .onChange(of: model.erasures) { window.show(.today) }
        // After a lock, the event or reminder form you were filling in opens again, over the tab it
        // was on (Michael's decision, 23 Dec 2026).
        .reopensKeptForm(in: window)
        .focusedSceneValue(\.selectedTab, selection)
        .focusedSceneValue(\.findRequest, $findRequest)
        // The speaking mark, on a screen with no bar of its own to say how a conversation stands.
        .overlay(alignment: .topTrailing) {
            SpeakingMarkOverlay(openAsk: openConversation)
                #if os(iOS)
                // It keeps clear of the bar, so it is told what the bar is.
                .environment(\.horizontalSizeClass, barSizeClass)
                #endif
        }
        #if os(iOS)
        // A hands-free conversation carries on from any tab, like a call.
        .handsFreeCall()
        #endif
        // Siri handed over an event to add: show Home, whose conversation picks it up.
        .onChange(of: IntentInbox.shared.pendingPhrase, initial: true) { _, phrase in
            if phrase != nil { comeHome() }
        }
        // "Break this down" on a to-do: show Home, whose conversation asks it.
        .onChange(of: IntentInbox.shared.pendingAsk, initial: true) { _, ask in
            if ask != nil { comeHome() }
        }
        // "Talk to Inglenook": show Home, where the mic starts listening.
        .onChange(of: IntentInbox.shared.startTalking, initial: true) { _, talk in
            if talk { comeHome() }
        }
        // Siri handed over a chore: show To do in Everyday, which opens the form.
        .onChange(of: IntentInbox.shared.pendingChore, initial: true) { _, chore in
            guard chore != nil else { return }
            model.tookHandedOver = true
            window.open(.place(.toDo))
        }
        // A check-in's notification was tapped: show Home and record the button pressed.
        .onChange(of: NotificationResponder.shared.pendingCheckIn, initial: true) { _, response in
            guard response != nil else { return }
            comeHome()
            Task { await model.takeCheckInResponse() }
        }
        // The morning message was tapped: Home, on the day.
        .onChange(of: NotificationResponder.shared.opensDay, initial: true) { _, opens in
            guard opens else { return }
            NotificationResponder.shared.opensDay = false
            comeHome()
        }
        // The morning message counts the changes waiting for a yes.
        .onChange(of: model.pending.count) { _, _ in
            Task { await model.syncBriefing() }
        }
        // Done was pressed on a check-in's notification without opening Inglenook: take it in now
        // if unlocked. Otherwise the next unlock does.
        .onChange(of: NotificationResponder.shared.ledgerTicks) { _, _ in
            Task { await model.syncCheckIns() }
        }
        #if os(iOS)
        // A control was pressed: Home, which opens what it asked for.
        .onChange(of: ControlDoor.shared.wanted, initial: true) { _, place in
            if place != nil { comeHome() }
        }
        #endif
        // "Read this in Inglenook" handed something over: show Home, which opens Capture.
        .onChange(of: IntentInbox.shared.pendingCapture != nil, initial: true) { _, pending in
            if pending { comeHome() }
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
            // Only once something has really failed (`UnlockEnding`). A passcode screen put away is nothing to say.
            if case .failed(let message) = model.state {
                Label(message, systemImage: model.vaultFailure == nil ? "info.circle" : "exclamationmark.octagon")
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
        let copy = "If you saved an encrypted copy, start again, then restore it in Settings, Backup. Your calendars, reminders and photos are not touched."
        switch model.vaultFailure {
        case .keyMissing: return "This happens when the \(AppModel.familyDeviceKind)'s passcode is turned off, which deletes the key. " + copy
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
        // Never turned off, which greyed it under white words: a second tap while it asks does nothing (`unlock`).
        Button {
            Task { await model.unlock(byTap: true) }
        } label: {
            Text(model.state == .unlocking ? "Unlocking…" : model.vaultFailure == nil ? "Unlock" : "Try again")
                .frame(maxWidth: .infinity)
        }
        // Solid, not glass: a label on glass fails the contrast audit.
        .buttonStyle(.tile)
        .buttonBorderShape(.capsule)
        .controlSize(.large)
    }
}
