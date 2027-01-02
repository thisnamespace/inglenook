import Foundation
import InglenookCore
import Observation
import UserNotifications
#if os(macOS)
import AppKit
import InglenookSocket
#endif
#if os(iOS)
import WidgetKit
#endif

/// The orchestrator: it holds the unlocked vault, asks the brain, and runs only what the grants allow.
@MainActor
@Observable
final class AppModel {
    enum LockState: Equatable {
        case locked
        case unlocking
        case unlocked
        case failed(String)
    }

    struct PendingAction: Identifiable {
        /// Settable so that one kept across a lock comes back as the same change (`KeptPending`).
        var id = UUID()
        let action: ProposedAction
        let summary: String
        /// Where it came from when not your own question: a skill's name, or an AI app on the Mac.
        let from: String?
        /// Who proposed it. The grant is checked again on Confirm, for the same proposer.
        var proposer: Proposer = .onDeviceBrain
        /// The brain or app behind it, kept with a fact it asks to remember.
        var by: String?
        /// Shopping read out of the person's own words by plain code, with no brain. Their tap adds it as their own hand
        /// would, so it needs no access to Meals. Set in `answerShopping` alone, and never kept across a lock.
        var ownShopping: [String]?
    }

    /// How to take back a change made without asking. Held in memory only, for `undoWindow`.
    enum UndoStep {
        case removeEvent(id: String)
        /// Every day of a repeating event Inglenook added, by its first day.
        case removeSeries(id: String)
        case removeReminder(id: String)
        /// An event or a reminder as it was before it was changed.
        case putBackEvent(DeviceSources.EventBefore)
        case putBackReminder(DeviceSources.ReminderBefore)
        case reopenReminder(id: String)
        /// An event the person's own yes deleted, added back as it was.
        case restoreEvent(DeviceSources.EventCopy, kept: DeletedEvent.ID?)
        case forgetMemory(id: UUID)
        case removeProfileTag(profile: UUID, field: FamilyProfile.Field, tag: UUID)
        case removeDish(id: UUID)
        case deleteRecipe(id: UUID)
        /// Lines a brain added to the shopping list, taken back unless ticked off since.
        case removeGroceryItems(ids: [UUID])
        /// A collection as it was before a brain added to it, or gone if it was new.
        case restoreCollection(id: UUID, before: ItemCollection?)
        /// A profile as it was before a brain's build added to it, or gone if it was new.
        case restoreProfile(id: UUID, before: FamilyProfile?)
        /// Lights and the like, as they were at home before a brain changed them.
        case putHomeBack([HomeCommand])
    }

    /// A change made under "Allow and tell me", or asked for in the person's own words, shown in Ask with an
    /// Undo button.
    struct DoneForYou: Identifiable {
        let id = UUID()
        let summary: String
        let undo: UndoStep?
        /// Its line in Done without asking. Nil when the person asked for it, or said yes.
        var record: ActionRecord.ID?
        /// Its line under Made by AI, so Undo counts as not wanting it.
        var made: AIMade.ID?
        /// The person's own words made it, so nothing says it was done without asking.
        var byWord = false
        /// What was done, while it can still be put right in words: "no, make it ten". In memory only.
        var action: ProposedAction?
        let date = Date()
    }

    /// A draft waiting in iOS's own sheet after Confirm (roadmap 2.7). Held in memory only, and
    /// dropped when the sheet closes or Inglenook locks: never written to the vault (rule 6).
    struct Outbound: Identifiable {
        enum Kind {
            case message(OutgoingMessage)
            case email(OutgoingEmail)
            /// An .ics file in a temporary folder, deleted when the share sheet closes.
            case invite(URL)
        }
        let id = UUID()
        let kind: Kind
    }

    /// How long a change made without asking can be undone from Ask.
    static let undoWindow: TimeInterval = 5 * 60

    struct AskResult {
        var reply: String
        var done: [String] = []
        /// Changes made without asking, each with its Undo.
        var doneForYou: [DoneForYou] = []
        var refused: [String] = []
        /// For a refusal a grant made, by its place in `refused`: the source whose screen in
        /// Settings changes it, so Ask can link there.
        var refusedSources: [Int: ConnectorID] = [:]
        var proposedSkills = 0
        /// What to say of them, as they are on the list now. Nil when nothing there is different.
        var skillLine: String?
        var sentTo: String?
        /// The sources whose items went with the question. Nil for a turn put back after a lock.
        var sentSources: [ConnectorID]?
        /// The events, reminders and facts the answer talks about, from what the brain was shown.
        /// Shown beneath it from Inglenook's own data, never from the brain's words.
        var mentions: [ContextItem] = []
        /// The past conversations a question about what was said before was answered from (`PastSearch`). Nil for any
        /// other question, and for a turn put back after a lock.
        var pastShown: PastShown?
        /// Changes this answer proposed, which wait under it for Confirm or Skip.
        var proposed: [PendingAction.ID] = []
        /// What was said back before the question a yes answers (`SpokenYes`). Nil when only the tap will do.
        var readBack: String?
        /// A high-risk everyday question, which hasn't gone and waits for a yes (`EverydayRisk`).
        var check: EverydaySendCheck?
        /// The brain was shown something another person wrote, such as an invitation.
        var sawOthers = false
        /// The answer holds Apple Health's figures, so it is never kept and goes to no other brain.
        var sawHealth = false
        /// The answer holds something from an email, so it is never kept, and no brain is told of it.
        var sawMail = false
        /// About a child's firsts, a question to ask, a story, what would make next week easier, or how the family gets somewhere: never kept with the conversation, and never handed on.
        var staysHere = false
        /// The kinds of detail the shield took out before the question went. Empty for a turn put
        /// back after a lock.
        var removed: [ShieldDetail] = []
        /// What was taken out of the question that an adult may send after all, one at a time. In memory only.
        var held: [HeldDetail] = []
        /// What it cost on the user's own key, for its badge and the conversation's limit (`CostBook`).
        var spent = CostSum()
        /// What the answer used and the model that wrote it, on the user's own key. In memory only.
        var usage: AnswerUsage?
        /// A small model said it needs a bigger one, before writing anything (`HandUp`).
        var needsBigger = false
        /// Asked as an everyday question, an AI other than Claude said it needs the family's own things
        /// (`EverydayHandBack.word`). Nothing else is in the result.
        var needsFamily = false

        /// Notes a change `ActionValidator` refused, with the source to change if a grant is why.
        mutating func refuse(_ reason: String, changeIn source: ConnectorID?) {
            if let source { refusedSources[refused.count] = source }
            refused.append(reason)
        }
    }

    /// Where a request to a brain was started, so a turn that fails can say whether anything left
    /// the device. `ask` sets it just before the send; nothing is sent before that.
    final class SendMark {
        var host: String?
    }

    private(set) var state: LockState = .locked
    private(set) var vault: Vault = .fresh
    private(set) var events: [FamilyEvent] = [] {
        didSet { clashes = ClashDetector.clashes(in: events) }
    }
    /// The clashes among `events`, worked out as the week is read, since every event's row asks for them.
    private(set) var clashes: [Clash] = []
    /// The day holiday calendars were last compared, so it is done once a day at most. In memory only.
    @ObservationIgnored var holidayCalendarsChecked: Date?
    /// Open reminders and those ticked off today. Held in memory only while unlocked.
    private(set) var reminders: [FamilyReminder] = []
    var pending: [PendingAction] = []
    /// The sheet to show for a confirmed message, email or invite. Nothing goes until Send in it.
    var outbound: Outbound?
    /// The invite file's folder, kept apart from `outbound` so it is deleted however the sheet closes.
    @ObservationIgnored private var outboundFolder: URL?
    /// Ids of changes made without asking that were undone in this session.
    private(set) var undone: Set<DoneForYou.ID> = []
    /// The conversation in Ask. In memory while unlocked. As Inglenook locks it goes into the vault
    /// for as long as Settings says, and is put back after Face ID (rule 6; see `KeptThread`).
    private(set) var conversation = Conversation()
    /// What happened on each of your turns, for the thread in Ask. Cleared with the conversation.
    private(set) var exchanges: [Exchange] = []
    /// What is being done about the last question, shown while it waits.
    private(set) var askStep: AskStep?
    /// The private chat that is open in the ordinary conversation's place, and how the last one ended until that has
    /// been read (`AppModel+PrivateChat.swift`). In memory only, and never written anywhere (`PrivateChat`).
    var privateChat: PrivateChat?
    var privateEnded: PrivateChat.Ended?
    /// When the last turn of the thread was answered, which is what its time in the vault runs from.
    @ObservationIgnored private(set) var threadTouchedAt: Date?
    /// How long each journey takes, from Apple Maps, by event id. In memory only, cleared on lock:
    /// never written to the vault (rule 6).
    var travelEstimates: [String: TravelEstimate] = [:]
    /// The forecast, in memory only (`AppModel+Weather.swift`), and why there is none.
    var weatherDays: [WeatherDay] = []
    var weatherProblem: String?
    /// Forecasts asked for in Ask, by area, so asking again a minute later is instant. In memory only.
    @ObservationIgnored var weatherFound: [GeoPoint: FoundWeather] = [:]
    @ObservationIgnored var weatherAsked: Date?
    /// When `weatherDays` came, which a look-up that failed since doesn't change.
    @ObservationIgnored var weatherFetched: Date?
    /// The home area as Apple Maps found it, for the weather and days out. In memory only.
    @ObservationIgnored var weatherAreaFound: (name: String, point: GeoPoint)?
    /// The town a search "near me" may name, for 10 minutes. In memory only.
    /// What the Save for Inglenook action couldn't keep, said once in Capture, and what is still sealed.
    var quietMissed = 0
    var quietWaiting = 0
    /// "Save payments as you spend" is on (`AppModel+Spent.swift`). Kept in the quiet inbox's settings.
    var savingPayments = false
    @ObservationIgnored var searchAreaFound: (source: SearchAreaSource, area: SearchArea, at: Date)?
    /// Where this device was at the last travel lookup. In memory only.
    var lastLocation: GeoPoint?
    /// Why there are no leave-by times, for Home and travel.
    var travelProblem: String?
    /// How the last sync with each outside shopping list went, by kind. In memory only.
    var outsideListNotes: [String: String] = [:]
    @ObservationIgnored var syncingOutsideLists = false
    /// True while a price check is with the brain, and what the last one found or why it failed.
    var checkingPrices = false
    /// Why Apple Health couldn't be switched on, or what removing Inglenook's entries did.
    var healthNote: String?
    /// Steps and standing (`AppModel+Movement.swift`). In memory only.
    let movement = MovementReads()
    /// A food photo and the meal made from it, gone at a lock (`AppModel+FoodPhotos.swift`). In memory only.
    /// Pictures and files waiting by the box, and the answer on its way. Never kept.
    let askFiles = AskFilesDesk()
    let foodPhoto = FoodPhotoSession()
    /// Gmail's access token, the dates found in email and Clean up's groups, gone at a lock (`AppModel+Mail.swift`).
    /// In memory only.
    let mail = MailDesk()
    /// Emails an automation in Shortcuts handed over (`AppModel+SavedEmails.swift`). In memory only.
    let savedEmails = SavedEmailDesk()
    /// What Siri or a Shortcut handed over about a day (`AppModel+SavedDetails.swift`). In memory only.
    let savedDetails = SavedDetailsDesk()
    /// The BBC's headlines, gone at a lock (`AppModel+News.swift`). In memory only.
    let news = NewsDesk()
    /// The Fix or Find pictures under way in a collection. In memory only.
    let collectionJob = CollectionJob()
    /// Photos of the fridge and the foods found in them, gone at a lock (`AppModel+FridgePhotos.swift`). In memory only.
    let fridgePhoto = FridgePhotoSession()
    /// The whole days out found (`AppModel+DayOut.swift`). In memory only.
    var dayOuts = DayOutSession()
    /// Things to make, and the one being made (`AppModel+Crafts.swift`). In memory only.
    var crafts = CraftSession()
    /// The words of a cookery book's pages, being checked, gone at a lock (`RecipePageSession`). In memory only.
    let recipePages = RecipePageSession()
    /// What waits for an answer about cost, and uses still to be counted (`AppModel+Costs.swift`). In memory only.
    let costs = CostDesk()
    /// What the family sees in place of an event of yours, and what waits for an answer about it, gone at a lock
    /// (`AppModel+Covers.swift`). In memory only.
    let dayDesk = DayDesk()
    /// How the lines and trains on the family's ways are running (`AppModel+Ways.swift`). In memory only, gone at a lock.
    let wayDesk = WayDesk()
    var priceNote: String?
    @ObservationIgnored lazy var travelTimes = TravelTimes(isUITest: isUITest)
    @ObservationIgnored lazy var locationFinder = LocationFinder()

    struct Exchange: Identifiable {
        let id = UUID()
        let question: String
        /// Which feature asked, so a retry goes the same way.
        var feature: BrainFeature = .ask
        /// Siri, a Shortcut or a screen of Inglenook's wrote the words: what it proposes waits.
        var handedOver = false
        /// The brain the turn was sent to.
        var brain: BrainSettings?
        var result: AskResult?
        /// The words so far, while the answer is still being written (`StreamedWords`). In memory only,
        /// and never kept or said to a brain: the whole answer takes its place.
        var partial: String?
        var error: String?
        /// For a turn that failed: the host a request was started to. Nil when none was made.
        var triedHost: String?
        /// After an error, the other brains set up that could answer, offered one tap each.
        var alternatives: [BrainSettings] = []
        /// The shield stopped it: nothing was sent, and the words can be changed and sent again.
        var stoppedByShield = false
        /// The family's key couldn't pay for it, and the person has one of their own to use instead (`FamilyKeyStopped`).
        var offersOwnKey = false
        /// An answer the user pasted back from the Claude app, rather than a question.
        var pasted = false
        /// Put back rather than just answered: after a lock, a private chat, or from Past conversations. The stage
        /// follows an answer as it comes, and never one of these, so Home opens on the day. In memory only.
        var wasPutBack = false
        /// A turn web search answered, or that waits for "yes" or "skip". In memory only.
        var web: WebTurn?
        /// A question Apple Weather answered, or would with Weather on. In memory only.
        var weather: WeatherTurn?
        /// Dinners offered, or just chosen (`AppModel+WhatToEat.swift`). In memory only.
        var eat: EatTurn?
        /// A question about what's on or what's left to do that plain code answered, so "And Sunday?"
        /// can follow it. In memory only.
        var diary: DiaryQuestion?
        /// A question about steps or standing that plain code answered, so "And yesterday?" can follow
        /// it. In memory only.
        var movement: MovementQuestion?
        /// A document made in this turn (`AppModel+Documents.swift`). In memory only.
        var document: DocumentTurn?
        /// Plain code on this device answered it, so no brain is named under it.
        var plainly = false
        /// The whole of an instruction Inglenook wrote for a brain, when `question` is the short form the
        /// thread shows (`ShownAsk`). In memory only: a retry sends this, not the short form.
        var instruction: String?
        /// Something asked for about one of the family's collections. In memory only.
        var collection: CollectionTurn?
        /// What a question about tidying the calendar found (`AppModel+CalendarCheck.swift`). In memory only.
        var calendarCheck: CalendarCheckTurn?
        /// A child's first, or a question to ask (`AppModel+Firsts.swift`). In memory only.
        var firsts: FirstsTurn?
        /// The one question about next week, or its answer (`AppModel+NextWeek.swift`). In memory only.
        var nextWeek: NextWeekTurn?
        /// Headlines read out, or a podcast to play next (`AppModel+News.swift`). In memory only.
        var news: NewsTurn?
        /// Something about this person's own books (`AppModel+Books.swift`). In memory only.
        var books: BooksTurn?
        /// Something added to a story, or found in one (`AppModel+Stories.swift`). In memory only.
        var stories: StoryTurn?
        /// How the family gets somewhere, or how the trains are (`AppModel+Ways.swift`). In memory only.
        var ways: WayTurn?
        /// When it was asked. Nil for a turn put back from before turns had a time of their own.
        var at: Date? = Date()
        /// It waits at a spending limit and nothing has gone, with the ways on under it. In memory only.
        var cost: CostTurn?
        /// Said once a day under an answer: how much of today's share is used.
        var costNote: String?
        /// The model chosen for it, with Choose the model for me (`AppModel+Sizes.swift`). In memory only.
        var sized: SizedBrain?
        /// It went to the everyday lane, with what goes under its answer (`AppModel+Everyday.swift`). A kept
        /// turn holds only that it did, and what was put back into its answer (`KeptExchange`).
        var everyday: EverydayTurn?
        /// A picture or file went with it: "A picture", which is all that is ever kept of it (`AppModel+AskFiles.swift`).
        var attached: String?
        /// Which ones they were, so asking again sends the same ones or nothing. In memory only.
        var attachedIDs: [UUID] = []
        /// A high-risk question that hasn't gone: the card is under it.
        var waitsForYes = false
        /// What the chip over the box named, where the question was about it (`AppModel+AskAbout.swift`). In memory only:
        /// asked again, it is about the same thing.
        var subject: AskSubject?
    }

    /// The consent sheet waiting for an answer, before the first send to a brain off the device.
    /// In memory only: the answer is what the vault keeps.
    private(set) var consentRequest: ConsentRequest?
    private(set) var standInRequest: StandInRequest?
    /// The last words the person read and sent that way, and to whom, so the same ones aren't asked about twice. Gone on a lock.
    /// The one detail an adult tapped to send with a question, while that question is asked. Never kept.
    @ObservationIgnored private var letGo: (turn: Exchange.ID, detail: HeldDetail)?
    @ObservationIgnored private var standInSent: (words: String, to: BrainKind)?
    /// The sheet for these has come up.
    @ObservationIgnored var standInSeen: UUID?

    /// Where a send that needs consent started, so only that screen shows the sheet.
    enum ConsentOrigin { case ask, capture, sitWithMe, inPlace }

    struct ConsentRequest: Identifiable {
        let id = UUID()
        let summary: ConsentSummary
        let origin: ConsentOrigin
        fileprivate let answer: CheckedContinuation<Bool, Never>
    }

    /// Words Inglenook checked by itself, waiting to be read before they go (`ShieldStandIn`).
    struct StandInRequest: Identifiable {
        let id = UUID()
        let words: String
        let recipient: String
        let origin: ConsentOrigin
        fileprivate let answer: CheckedContinuation<Bool, Never>
    }

    enum ConsentError: LocalizedError, Equatable {
        case declined(String)
        /// A skill can't show the sheet, so it waits until you've agreed from Ask.
        case needed(String)

        var errorDescription: String? {
            switch self {
            case .declined(let recipient): "Not sent. Nothing went to \(recipient)."
            case .needed(let brain): "Not sent. Use \(brain) once in the conversation, Capture or Sit with me first, to see what it gets and agree."
            }
        }
    }

    /// Inglenook locked while work waited, so it stopped rather than read or write an emptied vault.
    struct LockedMeanwhile: LocalizedError {
        var errorDescription: String? { "Inglenook locked before this finished. Try again now it's unlocked." }
    }

    private var key: Data?
    private let store = VaultStore()
    private let keyVault = KeyVault()
    /// Where keys were kept before they moved into the vault. Read once on unlock, then emptied.
    private let oldKeychainKeys = APIKeyStore()
    let sources = DeviceSources()
    let photos: PhotoLibrarySource
    /// What goes on when the person leaves (`AppModel+Away.swift`).
    let awayWork: AwayWork
    /// Set to show the conversation, from a row on Home with an answer in it. In memory only.
    var showsAwayAnswer = false
    /// Clean up's scans and choices, kept here so a lock doesn't lose them.
    let cleanup: CleanupSession
    /// After Face ID, the screen whose place was put back: the tab it was on opens it again.
    var reopenScreen: ReopenedScreen?
    /// The tab whose own pages `reopenScreen` opens on.
    var reopenTab = AppTab.today
    /// When the shopping list was last in use, while it is back after a lock and nothing in it has changed since.
    @ObservationIgnored var shoppingSince: Date?
    /// The tab to go to for what was put back, until a window has gone there.
    var tabToShow: AppTab?
    /// Something was handed over since Inglenook was unlocked, and it chose the tab (`HandedOver`).
    @ObservationIgnored var tookHandedOver = false
    /// After Face ID, the form whose place was put back, opened again as a sheet.
    var reopenSheet: ReopenedSheet?
    /// After Face ID, the Capture sheet with its drafts put back, and the form that was open over it.
    var reopenCapture: ReopenedCapture?
    /// Whose sheet is in front, so one put back after a lock and one asked for from outside never open at once.
    var sheetTurns = SheetTurns()
    /// A question being typed in Ask, not yet sent. Here rather than in the screen so a lock can
    /// keep it in the vault; in memory only while unlocked, never anywhere else (rule 10).
    var askDraft = ""
    /// The one thing the chip over the box names (`AppModel+AskAbout.swift`). In memory only, and gone with the cross, the
    /// sheet, a new conversation, a private chat's start and end, and a lock.
    var askSubject: AskSubject? { didSet { askSubjectIsNew = askSubject != nil } }
    /// Nothing has been asked about it yet, so the next question is.
    @ObservationIgnored var askSubjectIsNew = false
    /// The draft holds words pasted in, so it goes like a capture (`PasteGuess`, answer 109). In memory only.
    var askDraftPasted = false
    /// The screens on show with a place to keep when Inglenook locks.
    let placeKeeper = PlaceKeeper()
    let isUITest: Bool

    init() {
        let photos = PhotoLibrarySource()
        self.photos = photos
        let awayWork = AwayWork()
        self.awayWork = awayWork
        cleanup = CleanupSession(photos: photos, away: awayWork)
        #if DEBUG
        // "-InglenookHomeLink YES" shows the link with the home, which a normal build hides.
        if UserDefaults.standard.bool(forKey: "InglenookHomeLink") { HomeLink.debugOverride = true }
        isUITest = ProcessInfo.processInfo.arguments.contains("-InglenookUITestMode")
        if isUITest {
            // UI tests run in the simulator with no passcode: use a throwaway key and never touch disk.
            key = VaultCrypto.newKey()
            // "-InglenookStartLocked" shows the lock screen, for a screenshot of it.
            state = Self.startsLockedForTest ? .locked : .unlocked
            // The add-on's features are on, so the tests reach them, unless a test asks to see the
            // setup question.
            let unasked = ProcessInfo.processInfo.arguments.contains("-InglenookExtraSupportUnasked")
            vault.extraSupport = unasked ? .off : ExtraSupport(asked: true, features: ExtraSupport.recommended)
            if ProcessInfo.processInfo.arguments.contains("-InglenookSeedLearning") { vault = Self.seededForLearning(vault) }
            // "-InglenookAsksFirst" is Settings, AI, When I ask, at Ask me first.
            if ProcessInfo.processInfo.arguments.contains("-InglenookAsksFirst") { vault.app.choose(.askFirst) }
            if TodaySeed.isOn { vault = TodaySeed.vault(vault) }
            if Self.seedsToDo { vault = Self.seededForToDo(vault) }
            if BoardSeed.isOn { vault = BoardSeed.vault(vault) }
            if WatchSeed.isOn { vault = WatchSeed.vault(vault) }
            if BoardSeed.isOn, HomeLink.isShown { vault = HomeLinkSeed.vault(vault) }
            // "-InglenookLook warm" (or future) opens in that look, for the design review's shots.
            if let flag = ProcessInfo.processInfo.arguments.firstIndex(of: "-InglenookLook"),
               flag + 1 < ProcessInfo.processInfo.arguments.count,
               let look = Look(rawValue: ProcessInfo.processInfo.arguments[flag + 1]) {
                vault.app.look = look
            }
            #if os(iOS)
            // "-InglenookDockedLevel details" is the briefing on, to put the Board up from (`DockedSeed`).
            if let level = DockedSeed.level {
                vault.briefing.level = level
                vault.policy.set(Grant(access: .read), for: .weather)
            }
            #endif
            vault = Self.seededOwner(vault)
            if FoodPhotoSeed.isOn { vault = FoodPhotoSeed.vault(vault) }
            if MailSeed.isOn { vault = MailSeed.vault(vault) }
            if EmailsSeed.isOn {
                vault = EmailsSeed.vault(vault)
                savedEmails.seeded = EmailsSeed.waiting
                savedEmails.waiting = savedEmails.seeded.count
            }
            if DetailsSeed.isOn {
                vault = DetailsSeed.vault(vault)
                savedDetails.seeded = DetailsSeed.waiting
                savedDetails.waiting = savedDetails.seeded.count
            }
            if HomeDaySeed.isOn { savedEmails.things += HomeDaySeed.fromEmails(now: HomeClock.now) }
            if NewsSeed.isOn { vault = NewsSeed.vault(vault) }
            if CalendarCheckSeed.isOn { vault = CalendarCheckSeed.vault(vault) }
            if ProcessInfo.processInfo.arguments.contains("-InglenookSeedAskThread") { seedAskThread() }
            if ProcessInfo.processInfo.arguments.contains("-InglenookSeedLongThread") { seedLongThread() }
            // The first-run list is put away, so the flows start on the Today they were written for,
            // unless a test asks to see it.
            vault.app.setupHidden = !ProcessInfo.processInfo.arguments.contains("-InglenookShowSetup")
            // The welcome that opens over Today is taken as seen, unless a test asks for it.
            vault.app.welcomeSeen = !ProcessInfo.processInfo.arguments.contains("-InglenookShowWelcome")
            // So is what each feature says of itself, which would be over the page a test opened.
            if !ProcessInfo.processInfo.arguments.contains("-InglenookExplain") { vault.app.explained = Set(FeaturePlace.allCases.map(\.rawValue)) }
            vault.whatIUse = WhatIUseSeed.start()
            vault = WhatIUseSeed.beforeSupports(vault)
            // Show tips switched off, to look at the quieter screens.
            if ProcessInfo.processInfo.arguments.contains("-InglenookHideTips") { vault.app.showTips = false }
            // "-InglenookOpenTab Family" opens on that tab, so a screenshot of it needs no taps. A place inside one
            // works too, such as "To do", "Week" or "You", and so do the tabs there were before (`StartingPlace`).
            let arguments = ProcessInfo.processInfo.arguments
            if let flag = arguments.firstIndex(of: "-InglenookOpenTab"), flag + 1 < arguments.count,
               let start = StartingPlace(named: arguments[flag + 1]) {
                startingPlace = start
                selectedTab = AppTab(start.place)
            }
            // "-InglenookOpenSettings sent" opens that screen, on the tab it is in (see `SettingsScreen`).
            if let asked = SettingsScreen.asked {
                selectedTab = AppTab(asked.place)
                startingPlace = asked.place == .you ? .you : nil
            }
            // "-InglenookSeedConnected" is several sources just switched on together (`ConnectingSeed`).
            if ConnectingSeed.isOn {
                connecting = ConnectingSeed.desk
                vault = ConnectingSeed.vault(vault)
            }
            if SamePersonSeed.isOn { vault = SamePersonSeed.vault(vault) }
            // "-InglenookSeedSetUp" is the set-up gone through: three invented people, calendars and
            // reminders at Read only, the briefing at Counts only.
            if arguments.contains("-InglenookSeedSetUp") { vault = Self.seededAfterSetUp(vault) }
            // "-InglenookSeedCloudBrain" is Claude as the brain with calendars and Memory shown to
            // it, to see the lines that say what a cloud brain is sent.
            if arguments.contains("-InglenookSeedCloudBrain") { vault = Self.seededWithCloudBrain(vault) }
            // "-InglenookSeedWebSearch" is Claude on an invented key with web search and Weather on (`AppModel+SeedAsk.swift`).
            if arguments.contains("-InglenookSeedWebSearch") { vault = Self.seededWithWebSearch(vault) }
            // "-InglenookSeedHealthPlan" is a health plan under way, for whoever "-InglenookOwner" names.
            if arguments.contains("-InglenookSeedHealthPlan") { vault = Self.seededWithHealthPlan(vault) }
            // "-InglenookSeedLogos" is Company logos on, with invented places' pictures (`CompanyLogosSeed`).
            if CompanyLogosSeed.isOn { vault = CompanyLogosSeed.vault(vault) }
            // "-InglenookSeedSpent" is money locked, open, with payments saved as they were spent (`SpentSeed`).
            if SpentSeed.isOn { seedSpent() }
            if PantrySeed.isOn { vault = PantrySeed.vault(vault) }
            if WorkoutSeed.isOn { vault = WorkoutSeed.vault(vault) }
            // "-InglenookSeedFavourites" is a list of favourites with a few months of dinners behind them (`EatSeed`).
            if EatSeed.isOn { vault = EatSeed.vault(vault) }
            // "-InglenookSeedSpending over" is Claude on an invented key with today's share used (`CostSeed`).
            if CostSeed.isOn { vault = CostSeed.vault(vault) }
            if SizeSeed.isOn { vault = SizeSeed.vault(vault) }
            // "-InglenookSeedAway done" (part or stopped) is what finished while the person was away (`AwaySeed`).
            if AwaySeed.isOn { vault = AwaySeed.vault(vault) }
            // "-InglenookAnswered calendars,reminders" takes those questions as answered with what is
            // set, to see a tab as it is after them.
            if let flag = arguments.firstIndex(of: "-InglenookAnswered"), flag + 1 < arguments.count {
                for name in arguments[flag + 1].split(separator: ",") {
                    if let step = OnboardingStep(rawValue: String(name)) { vault.app.markAnswered(step) }
                }
            }
        }
        #else
        isUITest = false
        #endif
        #if os(iOS)
        docked = Self.dockedAtLaunch()
        #endif
        #if os(iOS)
        // The watch may ask for something while Inglenook is locked, or not open at all.
        if !isUITest { WatchLink.shared.attach(self) }
        #endif
        // Before unlock: anything left in Capture's inbox over 3 days is deleted unread.
        sweepCaptureInbox()
        #if os(macOS)
        // A Mac's app doesn't go to the background when the lid shuts or the screen locks, so
        // watch for those: the vault and the connector close with the Mac.
        Task { [weak self] in await MacLock.watch { self?.lock() } }
        #endif
    }

    /// True when the user chose a briefing but iOS notifications are off for Inglenook.
    private(set) var notificationsDenied = false

    /// True when the vault file is on this device but this device's key can't open it. The lock
    /// screen then offers Start again. A cancelled or failed Face ID never sets it.
    /// Why the vault didn't open, when it is not that Face ID was cancelled. The lock screen's words and
    /// buttons go by it. In memory only.
    private(set) var vaultFailure: VaultError?
    /// True when nothing on this device can open the vault, so the lock screen may offer to start again.
    /// Never for `.unreadable`: a newer version can read that.
    var vaultCannotOpen: Bool { vaultFailure == .keyMissing || vaultFailure == .cannotOpen }
    /// The vault as it was sealed at a lock the disk refused to save, tried first at the next unlock.
    /// Sealed bytes only, in memory only.
    @ObservationIgnored private var unwrittenVault: Data?
    @ObservationIgnored private var leftWhileUnlocking = false
    @ObservationIgnored private var unlockedWhileAway = false
    @ObservationIgnored private var runningSkills = false
    /// What Apple's model found in words it has read since Inglenook was unlocked, so the same week isn't read
    /// again for each question. In memory only, and gone at a lock.
    @ObservationIgnored let shieldReads = ShieldReads()
    /// The vault was damaged and the one before it was opened, said on Today until it has been read.
    var openedPreviousVault = false
    /// Why the last save to the vault failed, or nil. Today shows it until a save works.
    private(set) var saveProblem: String?
    /// The tab last in front. In memory only, and Home again after a lock. The tab of something that opens again after
    /// one is kept with it (`KeptPlace.tab`).
    var selectedTab = AppTab.today
    /// Test mode only: the place inside a tab a launch asked to begin on, until the window has it.
    @ObservationIgnored var startingPlace: StartingPlace?
    /// Set by the summary line in Calendar to open To do at what is overdue; To do puts it back. In memory only.
    var toDoShowsOverdue = false
    /// When Inglenook left the foreground with a grace before locking, on a clock that can't be set back.
    @ObservationIgnored private var leftForegroundAt: ContinuousClock.Instant?
    /// Locks once the grace is up, since what goes on when Inglenook is left keeps it running (`AwayWork`).
    @ObservationIgnored private var locksLater: Task<Void, Never>?
    /// Inglenook has been left and its lock isn't due yet. Nothing is changed by itself meanwhile.
    var isAway: Bool { leftForegroundAt != nil }
    /// Money while its own lock is open (`AppModel+Money.swift`). In memory only.
    var moneyOpen: OpenMoney?
    @ObservationIgnored var moneyCloses: Task<Void, Never>?
    @ObservationIgnored var testMoney = TestMoney()
    /// A UI test's collection pictures, sealed, in place of files.
    @ObservationIgnored var testPictures: [ItemPicture.ID: Data] = [:]
    /// Reminders and chores just ticked off, shown ticked in their place with Undo, and written to
    /// Reminders once Undo has had its time (`TickQueue`). In memory only (rule 6).
    private(set) var ticks = TickQueue()
    /// Waits for the last Undo to be over, then writes the ticks.
    @ObservationIgnored private var writingTicks: Task<Void, Never>?
    /// The line that offers Undo for the newest tick, which goes as the tick is undone or written.
    @ObservationIgnored private var tickLine: (reminder: String, line: UUID)?
    /// What a move would get in the way of: a list being scrolled, or a question open on a row. The ticks wait for it.
    @ObservationIgnored private var tickHolds: Set<String> = []
    /// Goes up each time the calendars are read again because something else changed them, so a
    /// week paged to on Today is read again with them.
    private(set) var calendarReads = 0
    /// The week's reads, which can run beside each other. The newest is held.
    @ObservationIgnored private var weekReads = ReadOrder()
    /// True once the week has been read since Inglenook opened, or Calendars came on.
    @ObservationIgnored private var hasReadWeek = false
    /// The wait before reading the calendars again, so a sync that changes many events reads them once.
    @ObservationIgnored private var rereading: Task<Void, Never>?
    /// True when a source is on in Inglenook and iOS won't let it be read, such as after the
    /// permission is taken away in the Settings app. The tabs say so: an unread calendar is never
    /// shown as a free day. True too while that is being checked, when they say so and not that it is off.
    var systemRefusesCalendars: Bool { calendarAccess.answer != .readable }
    var systemRefusesReminders: Bool { reminderAccess.answer != .readable }
    /// What iOS says about each, once it has settled (`SystemAccess`).
    private(set) var calendarAccess = SystemAccess()
    private(set) var reminderAccess = SystemAccess()
    /// Looks again every half second, while either is being checked.
    @ObservationIgnored private var looking: Task<Void, Never>?
    /// Several sources being switched on together, and how it went (`AppModel+Connections.swift`). In memory only.
    var connecting = ConnectingDesk()
    /// True after Lock now, and after Face ID was put away or didn't match, until Inglenook is left or Unlock is tapped, so
    /// the lock screen doesn't ask for Face ID at once and open again.
    var staysLocked = false
    /// Set while the Board is up as a screen on an iPad, which is only ever while Inglenook is locked
    /// (`AppModel+DockedBoard.swift`).
    var docked: LockScreenDocked?
    /// Goes up with each erase, so every window goes back to Today, where the welcome opens.
    private(set) var erasures = 0
    /// The stars the last ticked chore earned, for To do's "+1 star" with Undo. Cleared after a moment.
    var lastStar: StarAward?
    /// What each scheduled skill said when it last ran, or why it couldn't, for Today. In memory
    /// only, since an answer can quote a source, and dropped on lock (rule 6).
    private(set) var skillResults: [SkillRunResult] = []
    /// The dinner whose leftovers were just put in the fridge from Home, while its card asks what to do with them
    /// (`AppModel+Pantry.swift`). In memory only, and dropped on lock.
    var justKept: Dish.ID?
    /// Counts each lock, so work that waits can tell whether Inglenook locked meanwhile (`LockWatch`).
    @ObservationIgnored private var lockWatch = LockWatch()

    /// Taken before work's first wait, and checked with `stillOpen(_:)` after every wait before
    /// reading or writing the vault, the small file outside it, or what was read from a source.
    var openMark: LockWatch.Mark { lockWatch.mark }

    /// False once Inglenook has locked since `mark`, even if it has been unlocked again: the vault
    /// in memory is then empty or loaded afresh, and what was worked out before must not be written.
    func stillOpen(_ mark: LockWatch.Mark) -> Bool {
        lockWatch.stillOpen(since: mark, unlocked: state == .unlocked)
    }

    /// What was just deleted, for Undo. Only the line that offers Undo holds it (`ResultDesk`): in memory, until the
    /// line goes or Inglenook locks (rule 6).
    struct HeldEvent {
        let date: Date
        /// Each copy deleted: one, or every copy of an event that was in several calendars, with its place in Recently
        /// deleted.
        fileprivate let copies: [(copy: DeviceSources.EventCopy, kept: DeletedEvent.ID?)]
    }

    /// Events put back since Inglenook opened, so that Undo and Put back can't add one twice. Identifiers alone.
    @ObservationIgnored var putBackEvents: Set<DeletedEvent.ID> = []

    struct DeletedReminder {
        let date: Date
        fileprivate let copy: DeviceSources.ReminderCopy
        /// Inglenook's own note, when it was a bill or a renewal, so Undo brings its price back too.
        fileprivate var billNote: DueExtras?
        /// Its place in Recently deleted.
        fileprivate var kept: DeletedThing.ID?
    }

    // MARK: Lock

    /// - Parameter byTap: Unlock was tapped. Otherwise the lock screen asked by itself, and says nothing of a miss.
    func unlock(byTap: Bool = false) async {
        // A UI test has no key to ask for: its lock screen is there to be looked at.
        guard !isUITest else { return }
        guard state != .unlocking else { return }
        state = .unlocking
        staysLocked = false
        do {
            let key: Data
            do {
                key = try await keyVault.unlock(reason: "Unlock Inglenook", vaultExists: store.exists)
                let opened = try store.load(key: key, unwritten: unwrittenVault)
                vault = opened.vault
                openedPreviousVault = opened.usedPrevious
                self.key = key
                if opened.needsSaving {
                    saveNow()
                    if saveProblem == nil {
                        unwrittenVault = nil
                        if opened.dropSetAside { store.dropSetAside() }
                    }
                }
            } catch let error as VaultError {
                vaultFailure = error
                state = .failed(error.localizedDescription)
                return
            }
            vaultFailure = nil
            // Before Home shows, so it never opens on what iOS said the last time.
            lookAtPermissions()
            state = .unlocked
            // Before anything writes the small file outside the vault, which holds what the watch was sent.
            watchUnlocked()
            dockedBoardEnded()
            if leftWhileUnlocking {
                leftWhileUnlocking = false
                // Counted as left from now, so coming back locks it as it would have. Not locked here: iOS's own
                // passcode screen can look like leaving, and Inglenook would ask again and again.
                unlockedWhileAway = true
                leftForegroundAt = ContinuousClock.now
                lockWhenTimeIsUp()
            }
            moveKeysIntoVault()
            // One profile is always you on this device: "Me" until the person renames it or picks
            // themselves in Settings, People and invites.
            // Then a name on a calendar from before there was one list of people is made a person too (`PeopleList.swift`).
            let isNew = vault.profiles.ensureOwner(), isJoined = vault.joinPeople()
            if isNew || isJoined { persist() }
            tidyDeletedEvents()
            tidyDeletedThings()
            dropUnusedPictures()
            tidyDayOutDraft()
            // Opens what the share extension sealed, deletes it, and hands it to Capture.
            syncCaptureInbox()
            // Where you were when it locked: put back, then deleted from the vault.
            let mark = openMark
            // What went on meanwhile first, so its lines are in the Sent log before anything reads it.
            await openAway()
            guard stillOpen(mark) else { return }
            await restoreKeptPlace()
            guard stillOpen(mark) else { return }
            reopenEmailGuide()
            carryOnWithWorkout()
            // The conversation in Ask and the changes waiting for a tap, if their time isn't up.
            restoreKeptThread()
            tidyConversations()
            lookForLongThread()
            logUnloggedSends()
            syncConnector()
            syncDevicesIfOn()
            await refresh()
            readAgain()
            // Once the calendar has been read, since an answer may be about it.
            await placeAwayAnswers()
            #if DEBUG
            await fillTestHouseholdIfAsked()
            #endif
        } catch {
            let ending = (error as? KeyVaultError)?.ending ?? .failed(error.localizedDescription)
            // A vault that couldn't be opened a moment ago is still what there is to say.
            if let line = ending.line(byTap: byTap) ?? vaultFailure?.localizedDescription {
                state = .failed(line)
            } else {
                // Nothing went wrong: locked, and waiting for a tap.
                staysLocked = true
                state = .locked
            }
        }
    }

    /// The lock screen has asked already, or was asked not to, so the next time is a tap.
    var waitsForUnlockTap: Bool {
        if case .failed = state { return true }
        return state == .locked && staysLocked
    }

    /// Called when the app goes to the background: the key and all decrypted data leave memory.
    func lock() {
        guard !isUITest, state == .unlocked else { return }
        // Anything ticked and waiting for its Undo time is written now, so a lock loses no tick.
        writeTicksNow()
        // What was deleted goes from memory with the line that offers to undo it.
        ResultDesk.shared.forget()
        // And what was typed on a page that saves as it goes.
        placeKeeper.saveAll()
        stickerDesk.clear()
        storyMaking.clear()
        workoutDesk.clear()
        stopSteps()
        // A day out being looked at is there to pick up.
        keepDayOutDraft()
        // What goes on without you, and the key for what it finds. Before your place, which leaves out what goes on.
        vault.away = packAway()
        // Where you were goes into the vault, sealed with the rest of it (see `KeptPlace`).
        vault.keptPlace = packKeptPlace()
        // The conversation in Ask and the changes waiting for a tap, for as long as Settings says.
        vault.keptThread = packKeptThread()
        saveNow()
        // The disk refused it: the sealed bytes stay in memory, and the next unlock opens and saves them.
        if saveProblem != nil, let key { unwrittenVault = try? VaultCrypto.seal(vault, key: key) } else { unwrittenVault = nil }
        // An answer isn't read out once Inglenook is locked.
        AnswerSpeaker.shared.stop()
        #if os(iOS)
        PlainPaper.putAway()
        #endif
        closeMoney()
        companyLogoShelf.clear()
        locksLater?.cancel()
        leftForegroundAt = nil
        unlockedWhileAway = false
        saveProblem = nil
        key = nil
        vault = .fresh
        events = []
        hasReadWeek = false
        reminders = []
        pending = []
        answerConsent(false)
        forgetStandIn()
        answerCost(.notNow)
        outbound = nil
        finishOutbound()
        undone = []
        skillResults = []
        justKept = nil
        splitDone = nil
        // Nothing of a private chat went into the vault above, and it goes from memory with the rest.
        privateEnded = privateChat == nil ? nil : .byLock
        forgetPrivateChat()
        clearThread()
        shieldReads.clear()
        movement.clear()
        foodPhoto.clear()
        mail.clear()
        savedEmails.clear()
        savedDetails.clear()
        news.clear()
        homeLinkActivity.clear()
        homeControl.clear()
        fridgePhoto.clear()
        recipePages.clear()
        dayDesk.clear()
        familyChatDesk.clear()
        // These can name a meal, someone's allergy or a list.
        familyActivity.mealsKeptBack = []
        familyActivity.problem = nil
        outsideListNotes = [:]
        if !awayWork.carries(collectionJob.away?.id) { collectionJob.clear() }
        dayOuts = DayOutSession()
        crafts = CraftSession()
        // Sit with me's countdown carries on by the clock, but what was said to the brain goes.
        SitWithMeSession.shared.forgetConversation()
        forgetTravel()
        forgetWeather()
        weatherAreaFound = nil
        searchAreaFound = nil
        connecting = ConnectingDesk()
        looking?.cancel()
        looking = nil
        calendarAccess.startAgain()
        reminderAccess.startAgain()
        lockWatch.locked()
        state = .locked
        syncConnector()
    }

    #if DEBUG
    /// A UI test has no key, so `lock()` leaves it open. Putting the Board up has to show it locked.
    func lockForTest() {
        if isUITest { state = .locked }
    }
    #endif

    // MARK: Vault

    func update(_ change: (inout Vault) -> Void) {
        let family = vault.profiles.people, people = Set(family.map(\.id))
        let hiddenBefore = vault.hiddenCalendars.hidden
        let outsideBefore = vault.lockScreenSettings.level
        change(&vault)
        // Someone whose profile was deleted comes off the meal plan too.
        for gone in people.subtracting(vault.profiles.people.map(\.id)) {
            vault.meals.forget(person: gone)
            vault.healthPlan.forget(person: gone)
            vault.aims.forget(person: gone)
            vault.storyFriends.forget(gone)
            vault.house.changeClothes { $0.forget(gone) }
            vault.daysThatMatter.sitter.forget(person: gone)
            if let name = family.first(where: { $0.id == gone })?.name { vault.takeNameOff(name) }
        }
        // Your own profile deleted: no one is you until the next unlock marks a new "Me".
        // What was marked Just me goes out of sight with it.
        vault.settleDeletedOwner()
        // Something found while you were away goes with its source.
        vault.settleAway()
        // A changed setting is noted with when it was changed, for this person's other devices.
        vault.noteSetupChange()
        // This device has become a child's: a private chat that was open ends.
        if privateChat != nil, !vault.offersPrivateChats { endPrivateChat() }
        persist()
        // The calendars hidden in Inglenook are copied outside the lock as identifiers, so the
        // widget, Siri and nudges leave them out too: written as soon as the choice changes (rule 10).
        if vault.hiddenCalendars.hidden != hiddenBefore { syncLockScreenFile() }
        // The level outside the lock changed, in Notifications or by Calendars going off: what
        // is already scheduled or showing is brought to the new level (rule 10).
        let outsideAfter = vault.lockScreenSettings.level
        if outsideAfter != outsideBefore {
            let change = OutsideLevelChange(from: outsideBefore, to: outsideAfter)
            Task { await outsideLevelChanged(change) }
        }
        syncConnector()
        ownDevicesChanged()
        homeLinkChanged()
        watchChanged()
    }

    // MARK: Brain keys

    /// The key for a brain on your own account. In the vault, so only readable while unlocked.
    func brainKey(for kind: BrainKind) -> String? { vault.brainKey(for: kind) }

    func setBrainKey(_ key: String?, for kind: BrainKind) {
        update { $0.setBrainKey(key, for: kind) }
    }

    /// Keys used to sit in the Keychain, readable whenever the device was unlocked. Each is
    /// moved into the vault on the first unlock after the update, and deleted from the Keychain
    /// only once the vault holding it is saved.
    private func moveKeysIntoVault() {
        guard let key, !isUITest else { return }
        var moved = false
        for kind in BrainKind.allCases where kind.needsAPIKey {
            guard let old = oldKeychainKeys.key(for: kind.rawValue) else { continue }
            if vault.ownBrainKey(for: kind) == nil { vault.setBrainKey(old, for: kind) }
            moved = true
        }
        guard moved else { return }
        do {
            try store.save(vault, key: key)
            oldKeychainKeys.deleteAll()
        } catch {
            // Left in the Keychain; the next unlock tries again.
        }
    }

    /// Saves come together: the vault is sealed and written whole, and a text field bound to it
    /// would otherwise write it for every letter typed. See `CoalescedSave`.
    private let saves = CoalescedSave(delay: .seconds(1))

    /// Saves the vault within a second, once for all the changes made in that time. Locking,
    /// leaving for the background and erasing call `saveNow()` instead, so nothing is lost.
    private func persist() {
        guard key != nil, !isUITest else { return }
        saves.schedule { [weak self] in self?.saveNow() }
    }

    /// Writes the vault now, taking in any save that was waiting.
    func saveNow() {
        saves.cancel()
        guard let key, !isUITest else { return }
        do {
            try store.save(vault, key: key)
            saveProblem = nil
        } catch {
            // A failed save keeps the in-memory copy; the next change tries again. The person is
            // told, because what is only in memory goes when Inglenook locks.
            saveProblem = "Inglenook couldn't save your last change on this device, so it would be lost when Inglenook locks. \(error.localizedDescription)"
            print("Inglenook: vault save failed: \(error)")
        }
    }

    /// Writes a save still waiting for its second, if one is. For quitting on the Mac.
    func saveWaitingChanges() {
        if saves.isPending { saveNow() }
    }

    /// Today's Try again, after a save failed.
    func retrySave() { saveNow() }

    // MARK: Leaving and coming back

    /// The app went to the background. With "At once", the key and all decrypted data leave
    /// memory now. With a grace they stay until its time is up; reading aloud stops either way.
    func leftForeground() {
        restOwnDevices()
        staysLocked = false
        // Face ID may succeed just as the app goes: `unlock` then counts it as left.
        if state == .unlocking { leftWhileUnlocking = true }
        // Face ID was cancelled, and then Inglenook was left: coming back asks again, as it does the first time.
        if case .failed = state, vaultFailure == nil { state = .locked }
        guard state == .unlocked else { return }
        // Whatever the grace says: money has a lock of its own.
        closeMoney()
        // Nothing is said to a phone nearby once Inglenook isn't in front.
        stopSteps()
        if vault.app.lockAfter == .atOnce {
            lock()
            return
        }
        // Still unlocked for the grace, but iOS may end the app before it comes back: what was ticked is written now.
        writeTicksNow()
        // And the thread goes into the vault, so it is there at the next unlock either way.
        vault.keptThread = packKeptThread()
        saveNow()
        AnswerSpeaker.shared.stop()
        // A yes on coming back isn't for what was asked before.
        liveOffer?.isCutShort = true
        if leftForegroundAt == nil {
            leftForegroundAt = ContinuousClock.now
            lockWhenTimeIsUp()
        }
    }

    /// Locks at the end of the grace if nobody has come back. Asleep by then, coming back locks it (`cameToForeground`).
    private func lockWhenTimeIsUp() {
        let grace = vault.app.lockAfter.locksItself(justUnlocked: unlockedWhileAway)
        locksLater?.cancel()
        locksLater = Task { [weak self] in
            try? await Task.sleep(for: .seconds(grace))
            guard !Task.isCancelled, let self, self.isAway else { return }
            self.lock()
        }
    }

    /// The app is coming back. Locks if it was away for longer than the grace allows.
    func cameToForeground() {
        leftWhileUnlocking = false
        // Whatever comes of the lock: iOS may have been told something else in the Settings app meanwhile.
        defer { readPermissionsAgain() }
        guard let left = leftForegroundAt else { return }
        leftForegroundAt = nil
        locksLater?.cancel()
        guard state == .unlocked else { return }
        let away = (ContinuousClock.now - left) / .seconds(1)
        // Back at once: it was the passcode screen going, not the person.
        if unlockedWhileAway {
            unlockedWhileAway = false
            if away < LockDelay.passcodeScreen { return }
        }
        if vault.app.lockAfter.mustLock(awayFor: away) {
            lock()
        } else {
            dropThreadIfExpired()
        }
    }

    /// Lock now, in Settings: locks, and stays locked until the person taps Unlock or comes back.
    func lockNow() {
        lock()
        if state == .locked { staysLocked = true }
    }

    /// The phone is locking while Inglenook is still running: Inglenook locks with it, whatever
    /// the grace.
    func deviceLocked() {
        lock()
    }

    /// From the lock screen, and only when the vault can't be opened: deletes the file nobody can
    /// read and what sits outside it, makes a new key, and opens an empty Inglenook. It reveals
    /// nothing, so it needs no Face ID; the unlock that follows does.
    func startAgain() async {
        guard vaultCannotOpen, state != .unlocked, state != .unlocking else { return }
        _ = try? keyVault.replaceKey()
        eraseStoredFiles()
        clearOutsideNow()
        await clearOutside()
        vaultFailure = nil
        lockWatch.locked()
        state = .locked
        await unlock()
    }

    /// What Inglenook may do with one source, chosen by the person. iOS asks at that moment, the first time.
    func setGrant(_ grant: Grant, for id: ConnectorID) async {
        guard await saveGrant(grant, for: id) else { return }
        await refresh()
    }

    /// The same without reading everything again after, for several one after another (`switchOn(_:)`). False when Inglenook
    /// locked while iOS asked, so nothing was saved.
    /// - Parameter asked: Apple Health has shown its one sheet for this kind already.
    func saveGrant(_ grant: Grant, for id: ConnectorID, asked hasAsked: Bool = false) async -> Bool {
        let mark = openMark
        let asked = grant.access
        var grant = grant
        if grant.access > .off, [.calendar, .reminders].contains(id) {
            let allowed = await sources.requestAccess(for: id)
            if !allowed { grant = .off }
        }
        if grant.access > .off, id == .photos, !(await photos.requestAccess()) { grant = .off }
        // Apple Health: iOS shows its own sheet for each kind of figure. With nobody to link, it stays off.
        if grant.access > .off, id == .health, !hasAsked {
            healthNote = await openHealth(writing: grant.access == .readWrite)
            if healthNote != nil { grant = .off }
        }
        // Steps, standing, activity and weight: the same, each for its own kind of figure and nothing else.
        if MovementBrief.read.contains(id) {
            movement.figures = nil
            movement.plan = nil
            movement.note = grant.access > .off && !hasAsked ? await openMovement([id]) : nil
            if movement.note != nil { grant = .off }
        }
        // Gmail: Google's own sign-in page, for what was asked. Off signs out (`AppModel+MailSignIn.swift`).
        if id == .gmail { grant = await mailGrant(grant) }
        if id == .family, grant.access == .off { await familyChatGoesWithFamily() }
        // Locked while iOS asked: the choice is made again after unlocking.
        guard stillOpen(mark) else { return false }
        update {
            $0.policy.set(grant, for: id)
            // The person's own choice answers the set-up's question, so no tab asks it again.
            // Not when iOS refused: then the choice wasn't taken, and the tab still offers it.
            if grant.access == asked, let question = OnboardingStep.question(for: id) { $0.app.markAnswered(question) }
        }
        // Capture on makes the inbox's key; Capture off deletes the key, the inbox and the private key.
        if id == .capture { syncCaptureInbox() }
        // Company logos off deletes them, and the key to them.
        if id == .companyLogos, grant.access == .off { forgetCompanyLogos() }
        return true
    }

    /// Everything Inglenook keeps on the disk and in the Keychain apart from the vault's key, for Erase and
    /// for Start again alike, so neither leaves behind what the other deletes.
    private func eraseStoredFiles() {
        unwrittenVault = nil
        try? store.erase()
        oldKeychainKeys.deleteAll()
        CheckInLedgerStore.erase()
        eraseCaptureInbox()
        eraseMoney()
        testPictures = [:]
        CollectionPictureStore().eraseAll()
        eraseCompanyLogos()
        eraseHomeLogos()
    }

    /// The button in Settings. The phone's owner agrees first: whoever is holding an open Inglenook, such as
    /// a child with the family iPad, may not be them.
    func eraseEverythingIfOwnerAgrees() async {
        guard state == .unlocked else { return }
        let agreed = isUITest ? true : await KeyVault.ownerAgrees(to: "Erase everything Inglenook has stored")
        guard agreed, state == .unlocked else { return }
        eraseEverything()
    }

    func eraseEverything() {
        // Anything ticked and waiting for its Undo time is written to Reminders now, as at a lock.
        writeTicksNow()
        eraseStoredFiles()
        // A new vault key, so nothing sealed with the old one opens again. If the Keychain refuses,
        // the key is dropped and Inglenook locks: the next unlock makes a key for the empty vault,
        // rather than saving under a key the Keychain no longer holds.
        var keyReplaced = isUITest
        if !isUITest {
            do {
                key = try keyVault.replaceKey()
                keyReplaced = true
            } catch {
                key = nil
            }
        }
        SitWithMeSession.shared.cancel()
        AnswerSpeaker.shared.stop()
        #if os(iOS)
        PlainPaper.putAway()
        #endif
        stopSteps()
        clearOutsideNow()
        // Work that was waiting stops here, as at a lock, so nothing of what was erased is written into the new vault.
        lockWatch.locked()
        vault = .fresh
        events = []
        hasReadWeek = false
        reminders = []
        // Nothing from before the erase is left in memory either.
        ResultDesk.shared.forget()
        pending = []
        answerConsent(false)
        forgetStandIn()
        answerCost(.notNow)
        outbound = nil
        finishOutbound()
        undone = []
        skillResults = []
        justKept = nil
        splitDone = nil
        helpTurn = nil
        lastStar = nil
        tidiedConversations = []
        unloggedSends = UnloggedSends()
        costs.forget()
        privateEnded = nil
        forgetPrivateChat()
        clearThread()
        shieldReads.clear()
        stickerDesk.clear()
        storyMaking.clear()
        workoutDesk.clear()
        homeLinkActivity.clear()
        familyChatDesk.clear()
        // These can name a meal, someone's allergy or a list.
        familyActivity.mealsKeptBack = []
        familyActivity.problem = nil
        outsideListNotes = [:]
        movement.clear()
        awayWork.forget()
        collectionJob.clear()
        dayOuts = DayOutSession()
        crafts = CraftSession()
        foodPhoto.clear()
        mail.clear()
        savedEmails.clear()
        savedDetails.clear()
        news.clear()
        savedEmails.guideIsOpen = false
        fridgePhoto.clear()
        recipePages.clear()
        homeControl.clear()
        dayDesk.clear()
        askDraft = ""
        askDraftPasted = false
        forgetReopened()
        connecting = ConnectingDesk()
        forgetTravel()
        forgetWeather()
        weatherAreaFound = nil
        searchAreaFound = nil
        keepWatchToClear()
        saveNow()
        // Back to Today, where a fresh Inglenook opens on the welcome.
        selectedTab = .today
        erasures += 1
        Task {
            await clearOutside()
            await syncBriefing()
        }
        if !keyReplaced { lock() }
    }

    /// What sits outside the vault for the widget, Siri and check-ins' sounds, cleared at once rather
    /// than in a task: if Erase has to lock because the Keychain refused a new key, the sync that
    /// would rewrite the small file never runs, and its names and questions would stay (rule 10).
    private func clearOutsideNow() {
        LockScreenStore.save(.off)
        docked = nil
        #if os(iOS)
        CheckInClipStore.eraseAll()
        CheckInAlarmScheduler.cancelAll()
        WidgetCenter.shared.reloadAllTimelines()
        WatchLink.shared.clear()
        #endif
    }

    /// Everything Inglenook has asked iOS to show or still to show: the briefing, nudges, check-ins,
    /// a timer's time's-up, and the Live Activities. Each may hold a title or a name, so none stays
    /// after an erase.
    private func clearOutside() async {
        guard !isUITest else { return }
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        center.removeAllDeliveredNotifications()
        await TaskTimerScheduler.stop()
        await SitWithMeActivity.stop()
    }

    // MARK: Adding by hand, with no brain

    /// False on a phone that can't run Apple's model while that is still Ask's brain.
    var brainAvailable: Bool { brainAvailable(for: .ask) }

    /// False on a phone that can't run Apple's model while that is the feature's brain.
    func brainAvailable(for feature: BrainFeature) -> Bool {
        vault.brain(for: feature).kind != .onDevice || OnDeviceBrain.isAvailable
    }

    // MARK: A brain for each feature

    /// The brain a feature uses: its own choice in Settings, AI, or else Standard.
    func brain(for feature: BrainFeature) -> BrainSettings { vault.brain(for: feature) }

    /// True when this brain could be asked from this device: Apple's models need the device to
    /// run them, and the others need to be set up (`BrainRouting.configured`).
    func canRun(_ kind: BrainKind) -> Bool {
        switch kind {
        case .onDevice: OnDeviceBrain.isAvailable
        case .privateCloud: PrivateCloudBrain.isAvailable
        default: true
        }
    }

    /// Gives a feature its own brain, or puts it back on Standard. A change starts a new session,
    /// so no earlier turn goes to the new brain: Ask's conversation for the features that answer
    /// there, and Sit with me's for "I'm stuck".
    func setBrain(_ choice: BrainChoice?, for feature: BrainFeature) {
        let before = vault.brain(for: feature)
        update { $0.setBrain(choice, for: feature) }
        guard vault.brain(for: feature) != before else { return }
        startNewSessions(for: [feature])
    }

    /// Changes the Standard brain. Every feature still on Standard changes with it, so each of
    /// those starts a new session too.
    func setStandardBrain(_ change: (inout BrainSettings) -> Void) {
        let before = Dictionary(uniqueKeysWithValues: BrainFeature.allCases.map { ($0, vault.brain(for: $0)) })
        update { change(&$0.brain) }
        startNewSessions(for: BrainFeature.allCases.filter { vault.brain(for: $0) != before[$0] })
    }

    func startNewSessions(for features: [BrainFeature]) {
        if features.contains(where: \.answersInAsk), !exchanges.isEmpty { newConversation() }
        if features.contains(.sitWithMe) { SitWithMeSession.shared.forgetConversation() }
    }

    /// Throws why this brain can't be asked from here, before the consent sheet or anything else:
    /// a missing key, no Ollama address, or Apple's model not ready. Nothing is sent.
    func checkReady(_ settings: BrainSettings) throws {
        switch settings.kind {
        case .onDevice:
            guard OnDeviceBrain.isAvailable else { throw BrainError.unreadableResponse(OnDeviceBrain.unavailableReason) }
        case .privateCloud:
            guard PrivateCloudBrain.isAvailable else { throw BrainError.unreadableResponse(PrivateCloudBrain.unavailableReason) }
        case .claude, .openAI, .gemini:
            // The family's key, not yet agreed to, is asked about on the consent sheet that comes next.
            guard vault.brainKey(for: settings.kind) != nil || vault.asksBeforeFamilyKey(settings.kind) else { throw vault.missingKey(for: settings.kind) }
        case .ollama:
            guard HostName.host(of: settings.ollamaHost) != nil else { throw BrainError.badHost }
        }
    }

    /// The other brains set up that could answer after `tried` couldn't, one tap each. Empty when
    /// the send was declined or stopped, which no other brain should be offered for.
    func alternatives(after error: Error, tried: BrainSettings) -> [BrainSettings] {
        if error is ConsentError || error is CancellationError || error is CostNotAgreed { return [] }
        return BrainRouting.alternatives(to: tried, in: vault, available: canRun)
    }

    var canWriteCalendar: Bool { vault.policy.allows(.write, on: .calendar) }

    /// The user's own entry from the form: a new event, or a change to the one with `id`.
    /// It still needs Calendars set to read and write.
    /// - Parameter original: the event as the form opened on it, so only what was changed is written.
    /// - Parameter span: for a repeating event, this one or this and later ones, as the person chose.
    func addEvent(_ draft: EventDraft, from original: EventDraft? = nil, calendarID: String?, id: String? = nil,
                  span: EventSpan = .thisEvent) throws -> String {
        guard canWriteCalendar else { throw DeviceSourceError.readOnly }
        let message = try sources.saveEvent(draft, from: original, calendarID: calendarID, id: id, span: span)
        Task { await refresh() }
        return message
    }

    /// A change from the form to an event and each of its copies in the other calendars Inglenook
    /// may change, after the person tapped Change all on the card. Each copy keeps its own calendar.
    /// Only what the form changed is written: a place that differs on another copy stays.
    func changeEventCopies(_ draft: EventDraft, from original: EventDraft, calendarID: String?, event: FamilyEvent) throws -> String {
        guard canWriteCalendar else { throw DeviceSourceError.readOnly }
        // This day of each copy, each found by its own id and occurrence date. One that can't be
        // found is named and left, never taken as the first day of its series.
        var copies = event.changeableCopies
        if !copies.contains(where: { $0.id == event.id }) { copies.insert(CalendarCopy(of: event), at: 0) }
        let outcome = try sources.saveEventCopies(draft, from: original, copies: copies, leadID: event.id,
                                                  leadCalendarID: calendarID, title: event.title)
        Task { await refresh() }
        let sentence = outcome.sentence("Saved", title: draft.cleanTitle)
        // Any copy left alone keeps the form open, saying which and why.
        guard outcome.refused.isEmpty else { throw DeviceSourceError.invalid(sentence) }
        return sentence
    }

    /// Whether an event's row may offer Edit and Delete: Calendars set to read and write, and a
    /// calendar that can be changed (not a subscribed, birthday or read-only one).
    func canChange(_ event: FamilyEvent) -> Bool {
        canWriteCalendar && sources.writableEventCalendarIDs().contains(event.calendarID)
    }

    /// Delete, from an event's row, the event itself or its form, after the second tap a delete always takes. What
    /// happened is said at the foot of the screen, with Undo while it is there.
    /// - Parameter after: after the delete and after its Undo, for a screen that holds a week of its own.
    func delete(_ asked: EventDelete, after: @escaping () -> Void = {}) {
        Task {
            let mark = openMark
            let gone = await deleting(asked)
            after()
            guard stillOpen(mark) else { return }
            ResultDesk.shared.say(gone.message, isProblem: gone.refused, undo: gone.held.map { held -> () -> Void in
                {
                    Task {
                        let said = await self.undoDeleteEvent(held)
                        after()
                        if self.stillOpen(mark) { ResultDesk.shared.say(said) }
                    }
                }
            })
        }
    }

    /// The same for a screen that says what happened in its own row, with no Undo.
    func deleteEvent(_ event: FamilyEvent) async -> String { await deleting(EventDelete(event: event)).message }

    /// The person's own tap in the confirmation is the confirm that
    /// `calendar.delete` always needs (rule 4); the grant is still checked, as Tidy does.
    ///
    /// All copies deletes the event's copies in the other calendars Inglenook may
    /// change too, each its own `calendar.delete` (`SameEvent`). Copies in read-only, subscribed or
    /// birthday calendars are left. This and later ones of a repeating event
    /// is not offered Undo: iOS lets no app put the later days back into the series.
    private func deleting(_ asked: EventDelete) async -> (message: String, refused: Bool, held: HeldEvent?) {
        let event = asked.event
        let targets = asked.allCopies && !event.changeableCopies.isEmpty ? event.changeableCopies : [CalendarCopy(of: event)]
        let actions = targets.map { asked.span.applied(to: ProposedAction(tool: "calendar.delete", arguments: ["eventID": $0.id])) }
        for action in actions {
            if case .denied(let reason) = ActionValidator.decide(action, policy: vault.policy, from: .onDeviceBrain) { return (reason, true, nil) }
        }
        return await deleteCopies(Array(zip(targets, actions)), title: event.title, undoable: asked.span == .thisEvent)
    }

    /// Deletes each copy, each its own `calendar.delete` already checked by `ActionValidator`.
    /// Apple's Calendar has no bin, so what each copy held goes to Recently deleted first (`deleteOneEvent`), and is
    /// handed back for Undo. Each copy is found by its own id and occurrence date; one that can't be found is named and left.
    private func deleteCopies(_ targets: [(CalendarCopy, ProposedAction)], title: String,
                              undoable: Bool = true) async -> (message: String, refused: Bool, held: HeldEvent?) {
        let mark = openMark
        // As the question said, before the first of them can change it.
        let goesUnkept = saysNoCopyKept
        var copies: [(copy: DeviceSources.EventCopy, kept: DeletedEvent.ID?)] = []
        var kept = 0, asked = 0
        var outcome = CopiesOutcome()
        var message = ""
        for (target, action) in targets {
            do {
                let copy = undoable ? sources.copyOfEvent(id: target.id) : nil
                let gone = try deleteOneEvent(action, goesUnkept: goesUnkept)
                message = gone.message
                if gone.isKept { kept += 1 }
                if gone.mayBeKept { asked += 1 }
                if let copy { copies.append((copy, gone.kept)) }
                outcome.done.append(target)
            } catch {
                outcome.refused.append(CopyRefusal(copy: target, message: error.localizedDescription))
            }
        }
        if targets.count > 1 {
            message = outcome.sentence("Deleted", title: title)
            if !outcome.done.isEmpty { message = DeletedEvents.said(message, kept: kept, of: asked) }
        } else if let refusal = outcome.refused.first {
            message = refusal.message
        }
        let date = Date()
        await refresh()
        // Locked meanwhile: the copies kept for Undo don't stay in memory.
        return (message, !outcome.refused.isEmpty, copies.isEmpty || !stillOpen(mark) ? nil : HeldEvent(date: date, copies: copies))
    }

    /// The copies a waiting change or delete may offer, the one it names first: an event in several
    /// calendars Inglenook may change (`ProposedCopies`). Empty for anything else. Read live.
    func copies(of item: PendingAction) -> [CalendarCopy] {
        ProposedCopies.copies(for: item.action, in: events)
    }

    /// "Change all N copies" or "Delete all N copies" on a card under "Waiting for you": the
    /// person's own tap, which a change or delete always waits for (rule 4). Each copy is its own
    /// action, checked again for the same proposer, and found by its own id and occurrence date.
    /// A copy that can't be found is named and left. Only what the brain changed is written.
    func confirmAllCopies(_ item: PendingAction) async -> (message: String, refused: Bool) {
        let copies = self.copies(of: item)
        guard copies.count > 1 else { return await confirm(item) }
        let title = ProposedCopies.event(for: item.action, in: events)?.title ?? "the event"
        let goesUnkept = saysNoCopyKept
        pending.removeAll { $0.id == item.id }
        let actions = ProposedCopies.actions(item.action, copies: copies)
        // Check again: the grant may have changed since the brain asked.
        for action in actions {
            if case .denied(let reason) = ActionValidator.decide(action, policy: vault.policy, from: item.proposer) {
                return (reason, true)
            }
        }
        if item.action.tool == "calendar.delete" {
            let gone = await deleteCopies(Array(zip(copies, actions)), title: title, undoable: false)
            // Nothing could be kept, and the card hadn't said so: it is there again, and says it now.
            if !goesUnkept, saysNoCopyKept { pending.append(item) }
            return (gone.message, gone.refused)
        }
        do {
            let outcome = try sources.updateEventCopies(item.action.arguments, copies: copies, title: title)
            await refresh()
            return (outcome.sentence("Changed", title: title), !outcome.refused.isEmpty || outcome.done.isEmpty)
        } catch {
            return (error.localizedDescription, true)
        }
    }

    /// Adds back the event just deleted, within `undoWindow`. The person's own tap, on
    /// their own delete. Guests can't be added back: iOS lets no app set them.
    private func undoDeleteEvent(_ deleted: HeldEvent) async -> String {
        guard Date().timeIntervalSince(deleted.date) <= Self.undoWindow else {
            return "This can no longer be undone here."
        }
        guard canWriteCalendar else { return DeviceSourceError.readOnly.localizedDescription }
        var messages: [String] = []
        for copy in deleted.copies {
            do {
                messages.append(try undoDelete(copy.copy, kept: copy.kept))
            } catch {
                messages.append(error.localizedDescription)
            }
        }
        await refresh()
        return messages.joined(separator: " ")
    }

    // MARK: Checking a brain's key

    /// Asks the chosen provider which models it offers, with the key typed or else the one saved.
    /// The request carries the key and nothing else, goes through the network guard, and is listed
    /// in the Sent log when it reached the provider.
    /// - Parameter brain: the brain whose key to check, from Settings, AI's list of keys, or
    ///   else Standard. The guard lets this one request reach that brain's host, and no other:
    ///   the tap on Check key is the user switching that channel on for it.
    func checkBrain(_ brain: BrainSettings? = nil, typedKey: String) async -> (message: String, models: [String]) {
        let settings = brain ?? vault.brain
        let typed = typedKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let purpose = settings.kind == .ollama ? "Checked the connection" : "Checked the key"
        do {
            let request = try BrainKeyCheck.request(settings: settings, apiKey: typed.isEmpty ? vault.ownBrainKey(for: settings.kind) : typed)
            let networkGuard = vault.networkGuard(sendingTo: settings)
            let sent = try await logged(EgressRecord(host: request.url?.host ?? "", purpose: purpose, sources: [],
                                                     bytesSent: request.httpBody?.count ?? 0)) { () async throws -> GuardedHTTP.Result in
                #if DEBUG
                if let listing = try SizeSeed.listing(networkGuard, for: request) { return listing }
                #endif
                return try await GuardedHTTP.send(request, networkGuard: networkGuard)
            }
            let models = BrainKeyCheck.models(in: sent.data, kind: settings.kind)
            // Kept for each feature's model choice, only when the key checked is the one saved.
            if state == .unlocked, typed.isEmpty || typed == vault.ownBrainKey(for: settings.kind) {
                update { $0.setOfferedModels(models, for: settings.kind) }
            }
            return (BrainKeyCheck.worked(settings.kind, models: models.count), models)
        } catch {
            // A refusal still reached the provider: its line in the Sent log says Refused.
            return (BrainKeyCheck.problem(error, kind: settings.kind, address: settings.ollamaHost), [])
        }
    }

    /// A blank draft starting at the next full hour, on the day Today is showing: today unless
    /// another day is picked there.
    func blankDraft(on day: Date? = nil) -> EventDraft {
        let now = Date()
        let start = WeekStrip.newEventStart(on: day ?? now, now: now, calendar: .current)
        return EventDraft(title: "", start: start, end: start.addingTimeInterval(3600))
    }

    /// The events of a week Today pages to, read live from the calendar for the days asked for
    /// and held by the screen only while it shows them. Nothing is copied or kept (rule 6).
    func events(from start: Date, to end: Date) -> [FamilyEvent] {
        vault.daysThatMatter.covers.split(eventsAsRead(from: start, to: end)).own
    }

    /// The same days as everyone else may see them (`Vault.eventsForOthers`).
    func eventsForOthers(from start: Date, to end: Date) -> [FamilyEvent] {
        vault.eventsForOthers(eventsAsRead(from: start, to: end))
    }

    /// Some days as they are read, off the main thread, before what is shown in place of an event is taken out.
    func eventsReadAway(from start: Date, to end: Date) async -> [FamilyEvent] {
        guard state == .unlocked, vault.policy.grant(for: .calendar).access >= .read else { return [] }
        #if DEBUG
        if isUITest, TodaySeed.isOn { return TodaySeed.events(now: Date()) }
        if BoardSeed.isOn { return BoardSeed.events() }
        #endif
        let mark = openMark
        let found = await sources.eventsAway(from: start, to: end, personTags: vault.personTags, hidden: vault.hiddenCalendars.hidden)
        return stillOpen(mark) ? withOwners(found) : []
    }

    private func eventsAsRead(from start: Date, to end: Date) -> [FamilyEvent] {
        guard state == .unlocked, vault.policy.grant(for: .calendar).access >= .read else { return [] }
        #if DEBUG
        if isUITest, TodaySeed.isOn { return TodaySeed.events(now: Date()) }
        if BoardSeed.isOn { return BoardSeed.events() }
        #endif
        return withOwners(sources.events(from: start, to: end, personTags: vault.personTags, hidden: vault.hiddenCalendars.hidden))
    }

    /// Whether an event is one of a series, asked of the calendar as the form or the delete opens.
    func eventRepeats(id: String) -> Bool {
        #if DEBUG
        if isUITest, TodaySeed.isOn { return TodaySeed.repeats(id) }
        #endif
        return sources.eventRepeats(id: id)
    }

    /// How an event repeats, its alerts and its notes, read live as the form opens. Nil when it
    /// can't be read.
    func eventExtras(id: String) -> (repeats: EventRepeat, alerts: [EventAlert], notes: String)? {
        #if DEBUG
        if isUITest, TodaySeed.isOn {
            return (TodaySeed.repeats(id) ? EventRepeat(.weekly) : .never, [], events.first { $0.id == id }?.notes ?? "")
        }
        #endif
        return sources.eventExtras(id: id)
    }

    /// The calendars the event form may save to.
    var eventFormCalendars: [DeviceSources.CalendarInfo] {
        #if DEBUG
        if isUITest, TodaySeed.isOn { return TodaySeed.calendars }
        #endif
        return sources.writableEventCalendars()
    }

    /// The Reminders lists the reminder form may save to.
    var reminderFormLists: [DeviceSources.CalendarInfo] {
        #if DEBUG
        if isUITest, Self.seedsToDo { return Self.seededLists }
        #endif
        return sources.writableReminderLists()
    }

    // MARK: Capture: dates from a letter, screenshot or text you hand over

    var captureOn: Bool { vault.policy.allows(.read, on: .capture) }

    /// Reads dates out of captured text. The drafts live in the sheet, and in the vault only across a
    /// lock (`KeptCapture`, rule 6).
    /// - Parameter readCodes: the lines were already screened, or Read it anyway was tapped, so no
    ///   line is left out as a security code.
    func captureDrafts(from text: String, readCodes: Bool = false) -> [CaptureDraft] {
        CaptureReader.readAll(text, people: vault.people, now: Date(), calendar: .current, detect: CaptureDetector.dates,
                              readCodes: readCodes)
    }

    /// True when Apple's model is Capture's brain and ready, so it reads each capture too.
    var captureReadsOnDevice: Bool { brain(for: .capture).kind == .onDevice && OnDeviceBrain.isAvailable }

    /// Apple's model reads the capture on this device. Its drafts are checked by plain code and,
    /// like every capture draft, each waits for your Add tap (rule 4). Nothing leaves the device.
    /// - Parameter given: the family's names, where they were read before a lock.
    func captureDraftsOnDevice(from text: String, readCodes: Bool = false, people given: [String]? = nil) async throws -> [CaptureDraft] {
        let now = Date(), people = given ?? vault.people
        let fitted = CaptureBrain.onDeviceText(text, characterLimit: CaptureOnDevice.characterLimit, now: now,
                                               calendar: .current, detect: CaptureDetector.dates, readCodes: readCodes)
        let found = try await CaptureOnDevice.found(in: fitted, people: people, now: now)
        return CaptureBrain.drafts(from: found, people: people, now: now, calendar: .current,
                                   readBy: BrainKind.onDevice.noun)
    }

    /// Exactly what a cloud brain would get for this capture, or why it gets nothing.
    /// - Parameter brain: the brain to ask, if not Capture's own: one the user tapped after
    ///   Capture's brain couldn't answer. What it may see is worked out for that brain.
    func captureShare(for text: String, brain: BrainSettings? = nil) -> Result<CaptureBrain.Share, CaptureBrain.Refusal> {
        let settings = brain ?? self.brain(for: .capture)
        do {
            let share = try CaptureBrain.share(text, policy: vault.policy, brain: settings.kind, people: vault.people,
                                               now: Date(), calendar: .current, detect: CaptureDetector.dates)
            guard let shield = vault.cloudShield(for: settings.kind) else { return .success(share) }
            return .success(try share.shielded(by: shield))
        } catch let refusal as CaptureBrain.Refusal {
            return .failure(refusal)
        } catch {
            return .failure(.changed)
        }
    }

    /// Sends what the Ask sheet showed, after your Send tap. It is worked out again first, so a
    /// setting changed while the sheet was open can't send more than you saw. The Sent log gets
    /// the host and the sources, never the text.
    /// - Parameter away: it goes on if the person leaves (`readLetterInCloud`).
    func askCloud(aboutCapture text: String, shown: CaptureBrain.Share, brain: BrainSettings? = nil, goesOn away: AwayResult.ID? = nil) async throws -> [CaptureDraft] {
        let settings = brain ?? self.brain(for: .capture), people = vault.people
        let share = try captureShare(for: text, brain: settings).get()
        guard share == shown else { throw CaptureBrain.Refusal.changed }
        try checkReady(settings)
        try await requireConsent(from: .capture, settings: settings)
        let guess = CostEstimate.short(characters: share.text.count)
        try await agreeCost(settings, guess)
        // Read again: a setting may have changed while the sheet was up.
        guard try captureShare(for: text, brain: settings).get() == shown else { throw CaptureBrain.Refusal.changed }
        awayWork.maySpend(away, AwaySpending(settings, for: .capture, guess: guess))
        let now = Date()
        // A reply that can't be read isn't a letter with nothing in it: it is asked for once more, with what was wrong.
        for again in [nil, CaptureBrain.slip] {
            let reply = share.restored(try await captureReply(share, settings: settings, now: now, again: again))
            guard let found = CaptureBrain.found(in: reply) else { continue }
            return CaptureBrain.drafts(from: found, people: people, now: now, calendar: .current, readBy: settings.kind.name)
        }
        throw BrainError.unreadableResponse("what came back couldn't be read, twice. Try again, or ask another AI.")
    }

    private func captureReply(_ share: CaptureBrain.Share, settings: BrainSettings, now: Date, again: String?) async throws -> String {
        if settings.kind == .privateCloud {
            guard PrivateCloudBrain.isAvailable else { throw BrainError.unreadableResponse(PrivateCloudBrain.unavailableReason) }
            let system = CaptureBrain.system(people: share.people, now: now, timeZone: .current)
            let user = AskAgain.words(CaptureBrain.user(share.text), again)
            try checkConsentStillCovers(settings)
            return try await logged(EgressRecord(host: BrainKind.privateCloudDestination, purpose: BrainFeature.capture.purpose,
                                                  sources: share.sources, bytesSent: (system + user).utf8.count, removed: share.removed)) {
                try await PrivateCloudBrain.respond(system: system, user: user)
            }
        } else {
            let request = try CaptureBrain.request(share, settings: settings, apiKey: vault.brainKey(for: settings.kind),
                                                   now: now, timeZone: .current, again: again)
            try checkConsentStillCovers(settings)
            let networkGuard = vault.networkGuard(sendingTo: settings)
            let sent = try await logged(EgressRecord(host: request.url?.host ?? "", purpose: BrainFeature.capture.purpose,
                                                     sources: share.sources, bytesSent: request.httpBody?.count ?? 0,
                                                     removed: share.removed)) {
                try await counted(request, networkGuard: networkGuard, for: .capture)
            }
            return try BrainRequest.text(from: sent.data, kind: settings.kind)
        }
    }

    // MARK: Reminders and chores by hand, with no brain

    var remindersOn: Bool { vault.policy.allows(.read, on: .reminders) }
    var canWriteReminders: Bool { vault.policy.allows(.write, on: .reminders) }

    func toDoBoard(for person: String? = nil) -> ToDoBoard {
        ToDoBoardBuilder.build(now: HomeClock.now, reminders: reminders, person: person, calendar: .current)
    }

    /// The user's own entry from the form: a new reminder, or a change to the one with `id`.
    /// It still needs Reminders set to read and write.
    /// - Parameter original: the reminder as the form opened on it, so only what was changed is written.
    func saveReminder(_ draft: ReminderDraft, from original: ReminderDraft? = nil, listID: String?, id: String? = nil) throws -> String {
        guard canWriteReminders else { throw DeviceSourceError.remindersReadOnly }
        let message = try sources.saveReminder(draft, from: original, listID: listID, id: id)
        Task { await refreshReminders() }
        return message
    }

    func setReminder(_ reminder: FamilyReminder, done: Bool) throws {
        guard canWriteReminders else { throw DeviceSourceError.remindersReadOnly }
        try sources.setReminder(id: reminder.id, done: done)
        if done, reminder.isChore { awardStars(for: reminder) }
        Task { await refreshReminders() }
    }

    /// Ticks a reminder or chore off from its circle: shown ticked at once, where it is, with Undo, and
    /// written to Reminders once Undo has had its time.
    func tick(_ reminder: FamilyReminder) {
        guard canWriteReminders else {
            ResultDesk.shared.say(DeviceSourceError.remindersReadOnly.localizedDescription, isProblem: true)
            return
        }
        ticks.tick(reminder, at: Date(), undoLasts: ResultDesk.undoLasts)
        askForSticker(reminder)
        // A tap on a row is done with typing, and Undo isn't shown over a keyboard.
        putKeyboardAway()
        tickLine = (reminder.id, ResultDesk.shared.say(TickQueue.line(for: reminder), undo: { self.undoTick(reminder.id) }, canSayLater: false))
        writingTicks?.cancel()
        writingTicks = Task {
            while let wait = ticks.wait(now: Date()), wait > 0 || !tickHolds.isEmpty {
                try? await Task.sleep(for: .seconds(max(wait, 0.5)))
                // Another was ticked, and waits for them all.
                if Task.isCancelled { return }
            }
            writingTicks = nil
            await writeTicks()
        }
    }

    /// While `isHeld`, nothing ticked moves: a list is being scrolled, or a question is open on a row.
    func holdTicks(_ isHeld: Bool, for id: String) {
        if isHeld { tickHolds.insert(id) } else { tickHolds.remove(id) }
    }

    /// Undo, or a second tap while it waits: nothing was written, so nothing changes.
    func undoTick(_ id: String) {
        ticks.undo(id)
        takeBackSticker(id)
        if tickLine?.reminder == id { putTickLineAway() }
    }

    private func putTickLineAway() {
        if let tickLine { ResultDesk.shared.putAway(line: tickLine.line) }
        tickLine = nil
    }

    /// Writes the ticks whose Undo time is over, then reads Reminders again before they leave the
    /// queue, so a row never comes back for a moment.
    private func writeTicks() async {
        let due = ticks.due(now: Date())
        guard state == .unlocked, !due.isEmpty else { return }
        // Once written there is nothing left for its Undo to take back.
        putTickLineAway()
        for tick in due {
            do {
                try setReminder(tick.reminder, done: true)
            } catch {
                takeBackSticker(tick.id)
                ResultDesk.shared.say("\(tick.reminder.title) wasn't ticked off. \(error.localizedDescription)", isProblem: true)
            }
        }
        await refreshReminders()
        for tick in due { ticks.written(tick.id) }
    }

    /// Writes every tick without waiting for its Undo, as Inglenook is left or locks. The line that offers it goes.
    private func writeTicksNow() {
        guard !ticks.ticks.isEmpty else { return }
        writingTicks?.cancel()
        writingTicks = nil
        putTickLineAway()
        for tick in ticks.all() { try? setReminder(tick.reminder, done: true) }
    }

    /// Deletes a reminder, after the person's own second tap. What it held stays in memory for Undo, while that is offered, and
    /// in Recently deleted for 30 days.
    func deleteReminder(_ reminder: FamilyReminder) throws {
        guard canWriteReminders else { throw DeviceSourceError.remindersReadOnly }
        let copy = sources.copyOfReminder(id: reminder.id)
        let kept = try keepBeforeDeleting(reminder, goesUnkept: saysNoCopyKept)
        do {
            try sources.deleteReminder(id: reminder.id)
        } catch {
            if let kept { update { $0.deletedThings.remove(kept) } }
            throw error
        }
        // One just ticked has nothing left to write to.
        ticks.undo(reminder.id)
        let note = billNotes[reminder.noteKey] ?? billNotes[reminder.id]
        let held = copy.map { DeletedReminder(date: Date(), copy: $0, billNote: note, kept: kept) }
        putKeyboardAway()
        ResultDesk.shared.say("Deleted \(reminder.title)", undo: held.map { held -> () -> Void in
            {
                Task {
                    let mark = self.openMark
                    let said = await self.undoDeleteReminder(held)
                    if self.stillOpen(mark) { ResultDesk.shared.say(said) }
                }
            }
        })
        if note != nil { update { $0.due[reminder.noteKey] = nil; $0.due[reminder.id] = nil } }
        Task { await refreshReminders() }
    }

    /// Adds back the reminder just deleted, within `undoWindow`. The person's own tap, on their own delete.
    private func undoDeleteReminder(_ deleted: DeletedReminder) async -> String {
        guard Date().timeIntervalSince(deleted.date) <= Self.undoWindow else { return "This can no longer be undone here." }
        guard canWriteReminders else { return DeviceSourceError.remindersReadOnly.localizedDescription }
        // Put back from Recently deleted already, it isn't added twice.
        if let kept = deleted.kept, vault.deletedThings[kept] == nil { return PutBackProblem.alreadyThere.localizedDescription }
        let message: String
        do {
            message = try sources.restoreReminder(deleted.copy)
            if let kept = deleted.kept { update { $0.deletedThings.remove(kept) } }
            await refreshReminders()
            // It comes back as a new reminder, so Inglenook's own note on a bill moves to it.
            if let note = deleted.billNote { attachBillNote(note, title: deleted.copy.title, listID: deleted.copy.listID) }
        } catch {
            message = error.localizedDescription
        }
        await refreshReminders()
        return message
    }

    struct DeletedProfile {
        let date: Date
        let removed: ProfileBook.Removed
        /// The days out as they were, with that person's ratings in them.
        let outings: OutingBook
        let wishes: WishBook
        let clothes: ClothesBook
        let sitter: SitterSheet
        /// Whose each calendar was.
        let calendars: [String: String]
    }

    /// Deletes a profile, after the person's own second tap and `mayDeleteProfile`. What it held stays in memory
    /// for Undo, while that is offered.
    func deleteProfile(_ id: FamilyProfile.ID) {
        var removed: ProfileBook.Removed?
        let outings = vault.outings, wishes = vault.wishes, clothes = vault.house.clothes, sitter = vault.daysThatMatter.sitter
        let calendars = vault.personTags
        let friendsBefore = vault.storyFriends
        var kept: DeletedThing.ID?
        update {
            guard let gone = $0.deletePerson(id) else { return }
            (removed, kept) = (gone.removed, gone.kept)
        }
        guard let removed else { return }
        let held = DeletedProfile(date: Date(), removed: removed, outings: outings, wishes: wishes,
                                  clothes: clothes, sitter: sitter, calendars: calendars)
        ResultDesk.shared.say("Deleted \(Possessive.of(removed.profile.name)) profile", undo: {
            self.undoDeleteProfile(held)
            if let kept { self.update { $0.deletedThings.remove(kept) } }
            // Their story friends and stories say who made them again, and what to leave out is back.
            self.changeStoryFriends { $0.giveBack(id, from: friendsBefore) }
        })
    }

    /// Puts back the profile just deleted, within `undoWindow`.
    private func undoDeleteProfile(_ deleted: DeletedProfile) {
        guard Date().timeIntervalSince(deleted.date) <= Self.undoWindow else { return }
        update {
            $0.restoreProfile(deleted.removed)
            $0.outings = deleted.outings
            $0.wishes = deleted.wishes
            $0.house.changeClothes { $0 = deleted.clothes }
            $0.daysThatMatter.sitter = deleted.sitter
            // Any given to someone else meanwhile stays theirs.
            for (calendar, name) in deleted.calendars where name == deleted.removed.profile.name && $0.personTags[calendar] == nil {
                $0.personTags[calendar] = name
            }
        }
    }

    func refreshReminders() async {
        let mark = openMark
        await loadReminders()
        guard stillOpen(mark) else { return }
        await syncBriefing()
        guard stillOpen(mark) else { return }
        await syncTaskTimer()
    }

    private func loadReminders() async {
        #if DEBUG
        if isUITest, Self.seedsToDo, state == .unlocked { return reminders = Self.seededReminders() }
        #endif
        lookAtPermissions()
        guard state == .unlocked, remindersOn else {
            reminders = []
            return
        }
        // A Reminders list kept in step with the shopping list is shopping, not chores: it stays off To do.
        let shopping = vault.meals.outsideList(.reminders).flatMap { $0.access == .off ? nil : $0.listID }
        let mark = openMark
        let read = await sources.reminders(personTags: vault.personTags).filter { $0.listID != shopping }
        // Locked while reading: nothing read stays in memory.
        guard stillOpen(mark) else { return }
        reminders = sharedOut(read)
        forgetGoneBills()
        #if DEBUG
        if BoardSeed.isOn { reminders = sharedOut(BoardSeed.reminders()) }
        #endif
    }

    // MARK: Briefing: the morning notification, the widget and Siri

    var briefingPreview: Briefing? {
        let now = Date(), outside = lockScreenNow
        return DailyMessage.build(
            shownAt: now, events: eventsForOthers, level: outside.level, calendar: .current, leaveBy: leaveByTimes, weekCycle: outside.weekCycle,
            calendarsReadable: !systemRefusesCalendars, chores: remindersOn ? remindersForOthers : nil, remindersReadable: !systemRefusesReminders,
            meals: outside.meals, readAt: now, occasions: dayDesk.occasionsForOthers, birthdayCalendarIDs: sources.birthdayCalendarIDs(),
            notes: outside.morning?.notes(on: now, calendar: .current) ?? [], waiting: outside.morning?.changes ?? 0)
    }

    // MARK: Week names

    /// The week's name for `date`, such as "Week B", or nil while week names are off.
    func weekName(on date: Date) -> String? {
        vault.weekCycle.nameIfOn(on: date, calendar: .current)
    }

    /// Changes the week names, then brings the widget and the morning notifications up to date.
    func setWeekCycle(_ change: (inout WeekCycle) -> Void) {
        var cycle = vault.weekCycle
        change(&cycle)
        guard cycle != vault.weekCycle else { return }
        update { $0.weekCycle = cycle }
        Task { await syncBriefing() }
    }

    func setBriefing(level: BriefingLevel, hour: Int, minute: Int) async {
        let mark = openMark
        if level != .off, !isUITest {
            // Without notification permission the widget and Siri still work.
            notificationsDenied = !(await BriefingScheduler.requestPermission())
        } else {
            notificationsDenied = false
        }
        guard stillOpen(mark) else { return }
        update {
            $0.briefing = BriefingSettings(level: level, hour: hour, minute: minute)
            $0.app.markAnswered(.briefing)
        }
        await syncBriefing()
    }

    /// Brings everything outside the lock in line with the vault: the small settings file,
    /// the widget, and the next 7 mornings' notifications. With the briefing off, all three are cleared.
    func syncBriefing() async {
        guard state == .unlocked, !isUITest else { return }
        let mark = openMark
        absorbBackgroundNudges()
        let outside = lockScreenNow
        LockScreenStore.save(outside)
        #if os(iOS)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
        watchMayRead()
        let isSaid = await BriefingScheduler.reschedule(
            level: outside.level, hour: outside.hour, minute: outside.minute, events: eventsForOthers, leaveBy: leaveByTimes,
            weekCycle: outside.weekCycle, calendarsReadable: !systemRefusesCalendars,
            chores: remindersOn ? remindersForOthers : nil, remindersReadable: !systemRefusesReminders, meals: outside.meals,
            evening: vault.daysThatMatter.evening, occasions: dayDesk.occasionsForOthers, birthdayCalendarIDs: sources.birthdayCalendarIDs(),
            morning: outside.morning)
        guard stillOpen(mark) else { return }
        await syncNudges(isMessageSaid: isSaid)
    }

    /// After the level outside the lock changes, nothing already scheduled or showing may say more
    /// than the new level allows (rule 10). `OutsideLevelChange` decides what comes down and what is
    /// worded again; this does it.
    func outsideLevelChanged(_ change: OutsideLevelChange) async {
        guard state == .unlocked, !isUITest, !change.reword.isEmpty else { return }
        let mark = openMark
        // A notification already delivered can't be reworded, so one that says too much comes down.
        let center = UNUserNotificationCenter.current()
        let delivered = await center.deliveredNotifications().map(\.request.identifier)
        center.removeDeliveredNotifications(withIdentifiers: change.delivered(toRemove: delivered))
        guard stillOpen(mark) else { return }
        #if os(iOS)
        // An alarm that is ringing can't be reworded either. Those to come are set again below.
        if change.takeDown.contains(.checkInAlarm) { CheckInAlarmScheduler.cancelAll() }
        #endif
        // The briefing, nudges, the widget and the file Siri reads, at the new level.
        await syncBriefing()
        guard stillOpen(mark) else { return }
        // Check-in asks, and their voice clips: a clip's file name follows its words, so one worded
        // at the old level is deleted and made again.
        await syncCheckIns()
        guard stillOpen(mark) else { return }
        // A Live Activity can't be reworded in place: it ends and starts again at the new level.
        let level = vault.lockScreenSettings.level
        if change.reword.contains(.taskTimer), let timer = vault.taskTimer {
            await TaskTimerScheduler.start(timer, title: taskTimerReminder.flatMap(titleForOthers), level: level)
        }
        let session = SitWithMeSession.shared
        if change.reword.contains(.sitWithMe), session.phase == .running, let plan = session.plan,
           let started = session.started, let ends = session.ends {
            await SitWithMeActivity.start(task: plan.task, started: started, ends: ends, level: level)
        }
    }

    // MARK: Nudges: a new clash, chores overdue, a birthday with nothing planned

    func setNudge(_ kind: NudgeKind, on: Bool) async {
        let mark = openMark
        if on, vault.briefing.level != .off, !isUITest {
            notificationsDenied = !(await BriefingScheduler.requestPermission())
        }
        guard stillOpen(mark) else { return }
        update { $0.nudges.set(kind, on) }
        await syncBriefing()
    }

    /// The nudges due, from what was just read. At the level outside the lock: with the briefing off, or Calendars off,
    /// there is none. Those the morning message says are its `notes`, and the rest come by themselves (`DailyMessage`).
    private func nudgesDue(now: Date) -> (alone: [Nudge], notes: [MorningNote], history: NudgeHistory) {
        let level = vault.lockScreenSettings.level
        let briefing = BriefingSettings(level: level, hour: vault.briefing.hour, minute: vault.briefing.minute)
        let plan = NudgeBuilder.plan(
            now: now, settings: vault.nudges, briefing: briefing, events: eventsForOthers,
            birthdayCalendarIDs: sources.birthdayCalendarIDs(),
            history: vault.nudgeHistory, evening: vault.daysThatMatter.evening, calendar: .current)
        // Bills are worked out afresh from Reminders as they are now, and leave-by nudges from the travel times, so
        // neither is kept in the history.
        let folded = DailyMessage.fold(plan.nudges + billNudges(level: level, now: now), briefing: briefing, now: now, calendar: .current)
        return (folded.alone + leaveByNudges(level: level, now: now), folded.notes, plan.history)
    }

    /// What the morning message says besides the day, and how many changes wait for a yes. Nil when there is nothing.
    var morningOutside: LockScreenMorning? {
        let morning = LockScreenMorning(notes: nudgesDue(now: Date()).notes, changes: pending.count)
        return morning.isEmpty ? nil : morning
    }

    /// Hands the nudges that come by themselves to iOS, and keeps what was said. Runs only while
    /// unlocked, since the vault holds the switches and what was already sent.
    /// - Parameter isMessageSaid: whether iOS took the mornings, which say the rest.
    private func syncNudges(isMessageSaid: Bool) async {
        guard state == .unlocked, !isUITest else { return }
        let mark = openMark
        let now = Date()
        let due = nudgesDue(now: now)
        var taken = await NudgeScheduler.reschedule(due.alone, now: now)
        if isMessageSaid { taken.formUnion(due.notes.map(\.key)) }
        var history = due.history
        // A nudge iOS didn't take, such as with notifications off, isn't remembered as sent.
        history.scheduled = history.scheduled.filter { $0.value <= now || taken.contains($0.key) }
        // Locked meanwhile: an empty vault would write the briefing off, and empty the widget.
        guard stillOpen(mark) else { return }
        if history != vault.nudgeHistory { update { $0.nudgeHistory = history } }
        // The clashes now known go outside the vault too, so the background check doesn't repeat them.
        let outside = lockScreenNow
        if outside != LockScreenStore.load() { LockScreenStore.save(outside) }
        await syncMovement()
        guard stillOpen(mark) else { return }
        // The briefing and nudges were just replaced, so the first notification's line goes on again.
        await placeOutsideHint()
    }

    /// Takes in the nudges the background check scheduled while Inglenook was locked, before the
    /// small file outside the vault is written again, so none is sent twice.
    private func absorbBackgroundNudges() {
        let merged = vault.nudgeHistory.absorbing(LockScreenStore.load().clashNudges)
        if merged != vault.nudgeHistory { update { $0.nudgeHistory = merged } }
    }

    // MARK: Data

    func refresh() async {
        guard state == .unlocked else { return }
        let mark = openMark
        takeOffCookedDinners()
        await readEvents()
        guard stillOpen(mark) else { return }
        await loadReminders()
        guard stillOpen(mark) else { return }
        if syncCovers() {
            await readEvents()
            guard stillOpen(mark) else { return }
        }
        await readOccasions()
        guard stillOpen(mark) else { return }
        await syncBriefing()
        guard stillOpen(mark) else { return }
        await syncCheckIns()
        guard stillOpen(mark) else { return }
        await syncTaskTimer()
        guard stillOpen(mark) else { return }
        await syncTravelTimes()
        guard stillOpen(mark) else { return }
        await syncOutsideLists()
        guard stillOpen(mark) else { return }
        // On its own, so a home that is out of reach never holds up the rest.
        Task { await syncHomeLink() }
        // So is what an AI is asked with nobody tapping for it. After the lists, since prices are looked up for what is on them.
        Task { await askByItself() }
        await syncWeather()
        guard stillOpen(mark) else { return }
        lookForMailDatesIfDue()
    }

    /// The skills that are due, and then the price check: one after the other, since each looks at the spending limits
    /// before it goes. While skills from another refresh are still running, that one looks at the prices after them.
    private func askByItself() async {
        let mark = openMark
        await runDueSkills()
        guard stillOpen(mark), !runningSkills else { return }
        await checkPricesIfDue()
    }

    /// Something outside Inglenook changed the calendars or reminders: Apple's Calendar, or someone
    /// the calendar is shared with. Waits a moment, as one sync says so many times, then reads them
    /// again. Reads only: nothing here writes to a calendar, so it can't set itself off.
    func calendarStoreChanged() {
        guard state == .unlocked else { return }
        rereading?.cancel()
        rereading = Task {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            // From here on a later change starts its own wait, and doesn't stop this one part-way.
            rereading = nil
            guard state == .unlocked else { return }
            let mark = openMark
            await readEvents()
            guard stillOpen(mark) else { return }
            await loadReminders()
            guard stillOpen(mark) else { return }
            await syncBriefing()
            guard stillOpen(mark) else { return }
            await syncTaskTimer()
            guard stillOpen(mark) else { return }
            homeLinkChanged()
        }
    }

    /// Asks iOS whether it lets each source that is on be read. While the answer hasn't settled it goes on looking, and
    /// once something may be read that couldn't be, everything is read again.
    private func lookAtPermissions() {
        let now = PermissionPrompt.now
        var calendars = calendarAccess, lists = reminderAccess
        let hasCalendars = calendars.look(isOn: vault.policy.allows(.read, on: .calendar), isAllowed: isUITest || sources.calendarAllowed, at: now)
        let hasLists = lists.look(isOn: remindersOn, isAllowed: isUITest || sources.remindersAllowed, at: now)
        if calendars != calendarAccess { calendarAccess = calendars }
        if lists != reminderAccess { reminderAccess = lists }
        if isCheckingPermissions {
            keepLooking()
        } else {
            looking?.cancel()
            looking = nil
        }
        // Only on that one change, so a read that looks doesn't start another. An unlock reads everything itself.
        if hasCalendars || hasLists, state == .unlocked { Task { await refresh() } }
    }

    private var isCheckingPermissions: Bool { calendarAccess.answer == .checking || reminderAccess.answer == .checking }

    private func keepLooking() {
        guard looking == nil else { return }
        looking = Task { [weak self] in
            // Until it is settled, or Inglenook locks: either cancels this.
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(SystemAccess.looksEvery))
                guard !Task.isCancelled else { return }
                self?.lookAtPermissions()
            }
        }
    }

    /// Back in front: looked at before anything on the screen can say that a source is off.
    private func readPermissionsAgain() {
        guard state == .unlocked else { return }
        calendarAccess.startAgain()
        reminderAccess.startAgain()
        lookAtPermissions()
    }

    /// Reads the next seven days' events, live from the calendar. The first time it is read before anything else goes on,
    /// so Home never calls a day free that hasn't been looked at. After that, as when something was saved or changed
    /// elsewhere, it is read off the main thread, and the screen goes on answering meanwhile.
    private func readEvents() async {
        lookAtPermissions()
        guard vault.policy.grant(for: .calendar).access >= .read else {
            hasReadWeek = false
            return holdWeek([], from: weekReads.begin())
        }
        chooseHolidayCalendars()
        pruneEventOwners()
        let start = Calendar.current.startOfDay(for: Date())
        let end = Calendar.current.date(byAdding: .day, value: 7, to: start) ?? start
        let mark = openMark, read = weekReads.begin()
        guard hasReadWeek else {
            // One iOS doesn't allow yet hasn't been looked at.
            hasReadWeek = sources.calendarAllowed
            return holdWeek(sources.events(from: start, to: end, personTags: vault.personTags, hidden: vault.hiddenCalendars.hidden), from: read)
        }
        let found = await sources.eventsAway(from: start, to: end, personTags: vault.personTags, hidden: vault.hiddenCalendars.hidden)
        // Locked or switched off while reading: nothing read stays in memory.
        guard stillOpen(mark), vault.policy.grant(for: .calendar).access >= .read else { return }
        holdWeek(found, from: read)
    }

    /// Holds what a read of the week found, unless a newer one is held already.
    private func holdWeek(_ found: [FamilyEvent], from read: Int) {
        guard weekReads.holds(read) else { return }
        var week = withOwners(found)
        #if DEBUG
        if isUITest, TodaySeed.isOn, vault.policy.grant(for: .calendar).access >= .read { week = TodaySeed.events(now: Date()) }
        if BoardSeed.isOn { week = BoardSeed.events() }
        #endif
        // What the family sees in place of an event of yours isn't a second thing on your own day.
        (events, dayDesk.covers) = vault.daysThatMatter.covers.split(week)
        calendarReads += 1
    }

    /// What a brain may be shown for a question, and the days whose events it holds.
    /// - Parameter question: the days it names ("last Tuesday", "on the 14th") are read live from the
    ///   calendar, as Today reads a week it pages to, and held for this question only (rule 6).
    func context(for question: String = "") async -> (items: [ContextItem], seen: [DateInterval]) {
        var items: [ContextItem] = []
        var seen: [DateInterval] = []
        // Not read is not free: a source iOS won't let Inglenook read is said first, so even a
        // small model's window keeps it, and no brain calls the week empty.
        if systemRefusesCalendars { items.append(UnreadableSource.contextItem(.calendar)) }
        if systemRefusesReminders { items.append(UnreadableSource.contextItem(.reminders)) }
        if vault.policy.grant(for: .calendar).access >= .read {
            let calendar = Calendar.current
            let today = calendar.startOfDay(for: Date())
            let week = DateInterval(start: today, end: calendar.date(byAdding: .day, value: 7, to: today) ?? today)
            let named = AskDates.ranges(in: question, now: Date(), calendar: calendar)
            // The days the question names go first, so a small model's window keeps them.
            var read: [FamilyEvent] = []
            for range in named {
                read += week.start <= range.start && range.end <= week.end
                    ? events.filter { $0.end > range.start && $0.start < range.end }
                    : events(from: range.start, to: range.end)
            }
            var ids = Set<String>()
            let shown = (read + events).filter { ids.insert($0.id).inserted }
            if !systemRefusesCalendars { seen = [week] + named }
            // A calendar the user marked as shared outside the family holds other people's words.
            items += shown.map { event in
                var event = event
                if vault.sharedWithOthers.contains(event.calendarID) { event.fromOthers = true }
                var item = event.contextItem()
                item.onlyMe = vault.onlyMe.isPrivate(event)
                return item
            }
        }
        if vault.policy.grant(for: .reminders).access >= .read {
            items += await sources.openReminders(personTags: vault.personTags, sharedWithOthers: vault.sharedWithOthers, onlyMe: vault.onlyMe.calendars)
        }
        if vault.policy.grant(for: .memory).access >= .read {
            items += vault.memoryItems
        }
        // Facts tapped to keep from the home, never an answer. `ContextGate` holds back those from photos.
        items += vault.homeFactItems
        items += checkInContext()
        // Built in full, with names and notes in each item's detail. `ContextGate` then cuts them
        // for each brain: a brain at "Ages and interests" sees labels such as "Child B, 9" (rule 8).
        if vault.policy.grant(for: .profiles).access >= .read {
            items += ProfileBrief.items(vault.profiles, level: .full, now: Date(), calendar: .current)
        }
        // The coming meals and the recipe book, with people as labels. Off until Meals is switched
        // on in Connections; never tracking, the shopping list, shops or prices.
        if vault.policy.grant(for: .meals).access >= .read {
            items += MealBrief.items(vault.meals, profiles: vault.profiles, level: .full, now: Date(), calendar: .current)
        }
        return (items, seen)
    }

    // MARK: Brain

    /// The turn a hands-free conversation is waiting for, so that stopping it can drop it.
    @ObservationIgnored private var spokenTurn: Task<Void, Never>?

    /// What you said in a hands-free conversation, once you paused. Read out, and dropped at once if you
    /// say "stop" or tap. Anything else you say meanwhile waits for the end of it (`Interruption`).
    func sayAloud(_ words: String) {
        #if os(iOS)
        let way = HandsFreeCall.shared.way
        #else
        let way = ThreadWay.talk
        #endif
        #if os(iOS)
        // Said over the question, or before the end of it: a yes in it can't have been for that.
        if HandsFreeCall.shared.wasSaidOver {
            liveOffer?.isCutShort = true
            askFiles.waiting?.isCutShort = true
        }
        #endif
        spokenTurn = Task { await saySpoken(words, from: way) }
        #if os(iOS)
        HandsFreeCall.shared.cutOff = { [weak self] in self?.dropSpokenTurn() }
        #endif
    }

    func dropSpokenTurn() {
        spokenTurn?.cancel()
        spokenTurn = nil
        liveOffer?.isCutShort = true
        if let last = exchanges.last { AnswerSpeaker.shared.silence(last.id) }
    }

    /// One turn of the conversation in Ask: the earlier turns go with the question, if the brain
    /// and access haven't changed since they were said.
    /// - Parameters:
    ///   - way: how the question came, which with the time since the last message says whether it carries on
    ///     in the open conversation or starts a new one (`ThreadStart`).
    ///   - feature: which feature asked, for its brain: Ask, or Break this down, a check-in
    ///     suggestion or meal ideas handed to Ask.
    ///   - brain: a brain the user tapped after the feature's own couldn't answer. Used for this
    ///     turn only; nothing is switched for the feature.
    ///   - spoken: you said it rather than typed it, so the answer is read out whatever the switch says.
    ///   - handedOver: the words came from Siri or a Shortcut, not from typing or speaking in Ask.
    ///     A Shortcut can pass any text, so every change that turn proposes waits for a tap,
    ///     whatever the approval choices say (rules 4 and 10).
    ///   - keeping: said in a private chat, and the person has said yes to keeping what it asks to be kept.
    ///   - again: for a question asked again, what it was about the first time, whatever the chip says now.
    func say(_ question: String, from way: ThreadWay = .sameConversation, feature: BrainFeature = .ask, using brain: BrainSettings? = nil,
             spoken: Bool = false, handedOver: Bool = false, picksUp: Bool = true, keeping: Bool = false, pastedHere: Bool = false,
             files: [AskAttachment] = [], about again: AskSubject? = nil, sending detail: HeldDetail? = nil) async {
        let text = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        // A question that waited for a yes is passed over by the next thing said.
        passOverWaiting()
        // What waited at a spending limit goes with its picture or file again.
        let attached = files.isEmpty ? takeHeldFiles(for: text) : files
        var settings = brain ?? self.brain(for: feature)
        // "Hey Mary, what's on?" is a question for the assistant, not about someone called Mary.
        let asked = AssistantName.removingAddress(from: text, name: vault.app.assistantName)
        // "Private chat", "Don't save this" and "End the private chat".
        if feature == .ask, brain == nil, await answerPrivateChat(asked, shown: text, spoken: spoken, handedOver: handedOver) { return }
        // "Yes, carry on", to a question waiting at a spending limit.
        if feature == .ask, brain == nil, !handedOver, await answersCost(asked, spoken: spoken) { return }
        // "Think harder about that": the same question, to the next model up.
        if feature == .ask, brain == nil, !handedOver, await thinksHarder(asked, shown: text, from: way, spoken: spoken) { return }
        // "Ask Robin too": the family's chat, once this person has looked over what goes. Nothing is asked of a brain.
        if feature == .ask, brain == nil, !handedOver, asksTheOthers(asked, spoken: spoken) { return }
        // "Yes", "no" or "the first one", to what Inglenook has just offered.
        if feature == .ask, brain == nil, await answerOffer(asked, shown: text, from: way, spoken: spoken, handedOver: handedOver) { return }
        // Something attached: it goes to Claude's everyday lane, and no reader below takes the words (`AppModel+AskFiles.swift`).
        // Those above do, as what they take was said to Inglenook: "yes, carry on", or "end the private chat".
        if !attached.isEmpty, feature == .ask {
            return await askWithFiles(text, files: attached, using: brain, from: way, spoken: spoken, handedOver: handedOver, sending: detail)
        }
        let chip = askSubject
        startThread(from: way, question: text, feature: feature, handedOver: handedOver)
        // A new conversation that the question itself started keeps its chip.
        if !handedOver, askSubject == nil, let chip { askSubject = chip }
        // A question about something talked about before offers to carry on from there. Not one from Siri or a
        // Shortcut, which could be anyone's words.
        if picksUp, feature == .ask, brain == nil, !handedOver, exchanges.isEmpty, leftBehind == nil, privateChat == nil, askSubject == nil, again == nil { pickUpThread(for: asked) }
        // An instruction Inglenook wrote around a few words shows as those words. The brain gets all of it.
        let shown = ShownAsk.short(text)
        let exchange = Exchange(question: shown, feature: feature, handedOver: handedOver, brain: settings, instruction: shown == text ? nil : text)
        exchanges.append(exchange)
        startLetting(detail, with: exchange.id)
        defer { stopLetting(exchange.id) }
        if exchanges.count == 1 { offerToGoBack(after: exchange.id, spoken: spoken) }
        doing(.thinking)
        let slow = spoken ? sayIfSlow(exchange.id) : nil
        defer {
            slow?.cancel()
            // A question asked after this one says its own.
            if exchanges.last.map({ $0.result != nil || $0.error != nil }) ?? true { doing(nil) }
            if feature == .ask, brain == nil, !handedOver, privateChat == nil, askFiles.waiting == nil { offerToAdd(after: exchange.id, asked: asked, spoken: spoken) }
        }
        let policy = vault.policy
        // The rest of this conversation waits too: the brain's reply to it goes back as history.
        if handedOver { threadSawOthers = true }
        // In a private chat, what would be kept for good is asked about first.
        if feature == .ask, brain == nil, !handedOver, !keeping, asksBeforeKeeping(asked, exchange: exchange.id, spoken: spoken) { return }
        // "Add milk to the shopping list": straight on Inglenook's own list, with Undo.
        if feature == .ask, brain == nil, !handedOver, answerShopping(asked, exchange: exchange.id, spoken: spoken) { return }
        // "Make a PDF of this": from what is on the screen.
        if feature == .ask, brain == nil, !handedOver, await answerDocument(asked, exchange: exchange.id, spoken: spoken) { return }
        // About the one thing the chip names: straight to the family's lane, with no reader below guessing at "it". Never words
        // from Siri, a Shortcut or the clipboard.
        let about = feature == .ask && !handedOver ? subject(for: asked, again: again, exchange: exchange.id) : nil
        var tapped = brain
        if let about {
            guard let able = settleSubject(about, for: settings, exchange: exchange.id, spoken: spoken) else { return }
            if able != settings {
                settings = able
                tapped = able
            }
        }
        let readsPlainly = feature == .ask && brain == nil && about == nil
        // "Add to Ella's story", "What did Gran say about the beach?": plain code, before any brain could be shown it.
        if readsPlainly, answerStories(asked, exchange: exchange.id, spoken: spoken, handedOver: handedOver) { return }
        // A child's first, or a question to ask: kept by plain code, before any brain could be shown it.
        if readsPlainly, answerFirsts(asked, exchange: exchange.id, spoken: spoken, handedOver: handedOver) { return }
        // This person's own books: logged and answered by plain code, before any brain could be told what they read.
        if readsPlainly, answerBooks(asked, exchange: exchange.id, spoken: spoken, handedOver: handedOver) { return }
        // "Add dentist Friday at 9" and "Make it ten": the person's own words, read by plain code, so nothing anyone else
        // wrote has a part in what they add.
        // Pasted words and Siri's are read the same way, and then only a tap adds what they ask for.
        if readsPlainly, await answerOwnAdd(asked, exchange: exchange.id, spoken: spoken, handedOver: handedOver) { return }
        // The one question about next week, and what this person says to it.
        if readsPlainly, answerNextWeek(asked, exchange: exchange.id, spoken: spoken, handedOver: handedOver) { return }
        // How the family gets somewhere, and "How are the trains?": no brain is ever told a way.
        if readsPlainly, await answerWay(asked, exchange: exchange.id, spoken: spoken, handedOver: handedOver) { return }
        // What this person has a hand with, said in words: it only changes what shows here.
        if readsPlainly, !handedOver, answerWhatIUse(asked, exchange: exchange.id, spoken: spoken) { return }
        // "What can you do?": from what is switched on here. A brain would only guess.
        if readsPlainly, answerWhatICanDo(asked, exchange: exchange.id, spoken: spoken) { return }
        // Something to make at home, "next" while making it, and "We've run out of glue": plain code, nothing sent.
        if readsPlainly, !handedOver, answerCraft(asked, exchange: exchange.id, spoken: spoken) { return }
        // A whole day out, or something small, and "the next one" said to it: plain code and Apple Maps, no brain.
        if readsPlainly, !handedOver, await answerDayOut(asked, exchange: exchange.id, spoken: spoken) { return }
        // Gift ideas and collections, answered by plain code: no brain is ever shown them, and the
        // answer isn't history for one. Words from Siri or a Shortcut could be anyone's, so not those.
        if readsPlainly, !handedOver,
           let words = OwnAnswers.answer(asked, gifts: vault.gifts, collections: vault.collections, profiles: vault.profiles,
                                         aloud: spoken || vault.readAnswersAloud) {
            answer(exchange.id, reply: words, web: nil, plainly: true)
            if spoken || vault.readAnswersAloud { AnswerSpeaker.shared.speak(words, voice: vault.voice) }
            return
        }
        // "Good morning" and "Tell me about tomorrow": said aloud by plain code, from what the whole room may hear.
        if readsPlainly, !handedOver, await answerHeard(asked, exchange: exchange.id) { return }
        // "What's the news?", "Tell me more" about a headline, and a podcast by its name: no brain is shown one.
        if readsPlainly, !handedOver, await answerNews(asked, exchange: exchange.id, spoken: spoken) { return }
        // Pictures for a collection, or putting one right: a job here, never a web search or a brain's guess.
        if readsPlainly, !handedOver, answerCollection(asked, exchange: exchange.id, spoken: spoken) { return }
        // "Can you fix my calendar?", "Any clashes?": looked for here, over three months, where a brain sees a week.
        if readsPlainly, !handedOver, await answerCalendarCheck(asked, exchange: exchange.id, spoken: spoken) { return }
        // "Pin this to the kitchen": the way to the picture, by plain code. No brain is asked.
        if readsPlainly, !handedOver, answerPin(asked, exchange: exchange.id, spoken: spoken) { return }
        // Something to change at home, read by plain code against the home's own names: no brain is told them. A
        // light goes straight away, and a lock only ever waits on a card.
        if readsPlainly, await answerHome(asked, exchange: exchange.id, spoken: spoken, handedOver: handedOver) { return }
        // Steps and standing, read from Apple Health by plain code: no brain, and nothing sent.
        if readsPlainly, !handedOver, await answerMovement(asked, exchange: exchange.id, spoken: spoken) { return }
        // One plain code can't answer goes to Apple's on-device brain with the figures, and to no other.
        let aboutHealth = feature == .ask && about == nil && !handedOver 
            && (asksAboutMovement(asked, exchange: exchange.id, brain: settings.kind) || settings.kind == .onDevice && asksAboutWorkouts(asked))
        // One about their books that plain code can't answer goes to the brain asked, if they allowed it to see them.
        let aboutBooks = feature == .ask && about == nil && !handedOver && BookBrief.isAbout(asked) && vault.booksMayGo(to: settings.kind)
        // Whether someone has emailed, looked up in Gmail by plain code: no brain, on this device or off it.
        if readsPlainly, !handedOver, await answerMail(asked, exchange: exchange.id, spoken: spoken) { return }
        // "We're low on nappies", "When should I do the washing?": the house, by plain code, and shown to no brain.
        if readsPlainly, !handedOver, answerHouse(asked, exchange: exchange.id, spoken: spoken) { return }
        // "What shall we eat?", from the family's own recipes and favourites: no brain.
        if readsPlainly, !handedOver, answerWhatToEat(asked, exchange: exchange.id, spoken: spoken) { return }
        // What's on and what's left to do, read here by plain code: no brain, and no wait.
        if readsPlainly, answerDiary(asked, exchange: exchange.id, spoken: spoken, handedOver: handedOver) { return }
        // The weather, from Apple Weather: no brain, and no web search.
        if readsPlainly, !handedOver, await answerWeather(asked, exchange: exchange.id, spoken: spoken) { return }
        // Something the family's own home can tell or do, such as what to watch or a photo: matched here, and no brain off
        // this phone is asked or told. One about steps or their books isn't for the home.
        if readsPlainly, !aboutHealth, !aboutBooks, await answerFromHome(asked, exchange: exchange.id, spoken: spoken, handedOver: handedOver) { return }
        // Anything that isn't about the family goes to the everyday lane, which is told nothing of theirs and can propose
        // nothing, whichever AI answers (`AppModel+Everyday.swift`). Claude's own has the web as well.
        // One asked again, such as of another AI after a failure or of a stronger model, is in the lane it was in.
        // One about what was said before needs the family's lane and its fuller checks, whether or not the source is on.
        let asksAboutPast = feature == .ask && !handedOver && PastSearch.isAbout(asked)
        let mayBeEveryday = feature == .ask && !aboutHealth && !aboutBooks && !asksAboutPast && about == nil
        if mayBeEveryday, answerWhatEverydaySent(asked, exchange: exchange.id, spoken: spoken) { return }
        let inEverydayLane = mayBeEveryday && isEverydayQuestion(asked, exchange: exchange.id, from: way, handedOver: handedOver, pastedHere: pastedHere)
        let isEveryday = inEverydayLane && hasClaudesEveryday(settings)
        // A game, an app or a whole book: the Claude app's kind of job. Nothing is sent.
        if isEveryday, brain == nil, let big = EverydayTooBig.read(asked) {
            answer(exchange.id, reply: big.words, web: nil, plainly: true)
            if spoken || vault.readAnswersAloud { AnswerSpeaker.shared.speak(big.words, voice: vault.voice) }
            return
        }
        // A question for the web, or an answer to "Shall I search the web?", goes to web search
        // instead of the brain. Only from Ask's own brain: a brain tapped after a failure answers as asked.
        if mayBeEveryday, brain == nil, !isEveryday,
           await answerFromWeb(asked, exchange: exchange.id, spoken: spoken, handedOver: handedOver) { return }
        // Locked or started afresh while an answerer above was waiting: the turn has gone, so nothing is sent for it.
        guard state == .unlocked, isHere(exchange.id) else { return }
        // A spending limit, looked at before anything goes. The question waits in the thread with the ways on.
        let saidBefore = inEverydayLane ? everydayTold(before: exchange.id, brain: settings.kind) : nil
        let history = aboutBooks ? [] : saidBefore.map {
            EverydayHistory.latest($0.turns, limit: settings.kind == .onDevice ? Conversation.maxOnDeviceTurns : EverydayRequest.maxHistoryTurns)
        } ?? conversation.history(brain: settings.kind, policy: policy, aboutHealth: aboutHealth)
        if inEverydayLane { setEveryday(EverydayTurn(), for: exchange.id) }
        let guess = CostEstimate.question(characters: asked.count + history.reduce(0) { $0 + $1.text.count })
        // Choose the model for me: another model of the same company at most, so who is asked and what it sees are as they were.
        let sized = await sizedBrain(for: asked, feature: feature, tapped: tapped, history: history, guess: guess, handedOver: handedOver)
        guard state == .unlocked, isHere(exchange.id) else { return }
        if let sized {
            settings = sized.settings
            nameBrain(sized, for: exchange.id)
        }
        if holdsForCost(settings, guess: guess, turn: exchange.id, waiting: .question(text, feature: feature, brain: brain, handedOver: handedOver, pastedHere: handedOver && inEverydayLane),
                        spoken: spoken) { return }
        let mark = SendMark()
        // What a change was asked for in is answered by saying it back, so the brain's words aren't read out first.
        let waitsForQuestion = feature == .ask && !handedOver && SpokenYes.asksForChange(asked)
        // It goes on if the person leaves, and its answer is on Home when they are back.
        let away = feature == .ask ? await beginAway(question: asked, handedOver: handedOver, staysHere: aboutHealth || aboutBooks || about?.hereOnly == true) : nil
        defer { endAway(away, wasSent: mark.host != nil) }
        guard state == .unlocked, isHere(exchange.id) else { return }
        do {
            // Earlier turns go only to the brain they were said to: another brain starts afresh.
            // Only words typed or said in Ask are the user's own question: not Siri's, a Shortcut's
            // or a screen's such as Break this down, whose price goes as a label (rule 4).
            let answered = try await askSized(sized, settings, turn: exchange.id, guess: guess) { settings, handsUp in
                awayWork.maySpend(away?.row.id, AwaySpending(settings, for: CostFeature(feature), guess: guess))
                var told = history
                var spentAlready = CostSum()
                if isEveryday {
                    let everyday = try await askEveryday(asked, using: settings, exchange: exchange.id, told: saidBefore ?? EverydayHistory.Told(), spoken: spoken,
                                                         handedOver: handedOver, sendMark: mark, away: away, handsUp: handsUp,
                                                         progress: { [weak self] words in self?.write(words, for: exchange.id, spoken: spoken, aloud: spoken) })
                    guard everyday.handedBack else { return everyday.result }
                    // It needs the family's own things, so the family's lane answers, once.
                    told = conversation.history(brain: settings.kind, policy: policy)
                    spentAlready = everyday.result.spent
                } else if inEverydayLane {
                    // Another AI's everyday lane: the same question with nothing of the family's, and only words back.
                    let everyday = try await ask(handedOver ? ScreenWords.tidied(asked) : asked, feature: feature, using: settings,
                                                 history: history, consentFrom: .ask, mustConfirm: handedOver, typed: !handedOver,
                                                 everyday: saidBefore, sendMark: mark, away: away, turn: exchange.id, handsUp: handsUp,
                                                 progress: { [weak self] words in self?.write(words, for: exchange.id, spoken: spoken, aloud: spoken) })
                    guard everyday.needsFamily else { return everyday }
                    // It needs the family's own things, so the family's lane answers, once.
                    setEveryday(nil, for: exchange.id)
                    told = conversation.history(brain: settings.kind, policy: policy)
                    spentAlready = everyday.spent
                }
                var answered = try await ask(asked, feature: feature, using: settings,
                              history: told,
                              consentFrom: .ask, mustConfirm: handedOver, typed: feature == .ask && !handedOver,
                              aboutHealth: aboutHealth, aboutBooks: aboutBooks, about: about, sendMark: mark, away: away, turn: exchange.id, handsUp: handsUp,
                              progress: { [weak self] words in self?.write(words, for: exchange.id, spoken: spoken, aloud: !waitsForQuestion) })
                answered.spent.add(spentAlready)
                return answered
            } holds: { settings in
                holdsForCost(settings, guess: guess, turn: exchange.id, waiting: .question(text, feature: feature, brain: settings, handedOver: handedOver, pastedHere: handedOver && inEverydayLane),
                             spoken: spoken)
            }
            // It waits at a spending limit, with the ways on under it.
            guard var result = answered else { return }
            if let check = result.check {
                waitForYes(check, question: text, files: [], exchange: exchange.id, handedOver: handedOver, spoken: spoken)
                return
            }
            // A refused change never sits under the brain saying it was made ("Adding it now.").
            result.reply = RefusedChangeWords.reply(
                result.reply, refused: result.refused.count,
                madeOrWaiting: result.done.count + result.doneForYou.count + result.proposed.count + result.proposedSkills)
            // Locked or started afresh while waiting: the thread is gone, so the answer is dropped too.
            guard state == .unlocked, exchanges.contains(where: { $0.id == exchange.id }) else { return }
            let ownReply = result.reply
            // What the person asked for is said back, and a yes is then enough (`SpokenYes`).
            if feature == .ask, !handedOver, shown == text { await askForYes(in: &result, asked: asked, exchange: exchange.id, spoken: spoken) }
            guard state == .unlocked, let index = exchanges.firstIndex(where: { $0.id == exchange.id }) else { return }
            exchanges[index].result = result
            exchanges[index].partial = nil
            exchanges[index].costNote = result.spent.uses > 0 ? quietCostLine(settings.kind) : nil
            noteSize(of: exchanges[index])
            // One about their books is told to no brain again, not even as history.
            if !result.staysHere { conversation.record(question: asked, reply: ownReply, brain: settings.kind, policy: policy, sawHealth: result.sawHealth,
                                                           typed: !handedOver && shown == text) }
            threadTouchedAt = Date()
            // An empty reply is spoken as "No answer.", so a hands-free conversation still hears it end and
            // listens again. A change waiting for a tap is said too (`SpokenAnswer`).
            if spoken || vault.readAnswersAloud {
                // An everyday answer may be laid out in lists and headings, which are read as plain words.
                let said = exchanges[index].everyday == nil ? result.reply : AnswerText.plain(result.reply)
                AnswerSpeaker.shared.finish(SpokenAnswer.words(said, waiting: result.readBack == nil ? result.proposed.count : 0), of: exchange.id, voice: vault.voice)
            }
        } catch {
            guard let index = exchanges.firstIndex(where: { $0.id == exchange.id }) else { return }
            // You stopped it before the answer was here: that is not a failure, and isn't said.
            guard !Task.isCancelled else {
                keepStopped(exchanges[index].id, question: asked, brain: settings.kind, sawHealth: aboutHealth, staysHere: aboutBooks || about?.hereOnly == true)
                return
            }
            // On a child's phone a check that can't finish sends nothing, and the phone's own AI answers.
            if isAChildsPhone, feature == .ask, brain == nil, about == nil, let stop = error as? CloudShieldStop, stop != .securityCode,
               let here = alternatives(after: error, tried: settings).first(where: { $0.kind == .onDevice }) {
                exchanges.remove(at: index)
                return await say(text, feature: feature, using: here, spoken: spoken, handedOver: handedOver)
            }
            // The model that was asked last, where one was chosen.
            let tried = exchanges[index].brain ?? settings
            let reason = error is ConsentError ? error.localizedDescription : BrainRouting.reason(error, brain: tried)
            exchanges[index].error = reason
            exchanges[index].partial = nil
            exchanges[index].stoppedByShield = error is CloudShieldStop
            exchanges[index].offersOwnKey = (error as? FamilyKeyStopped)?.hasOwn == true
            exchanges[index].triedHost = mark.host
            // Never switched without asking: the other brains set up are offered, one tap each. The phone's own
            // may be had with a word.
            // What may only be asked about here is offered to no other.
            let others = about?.hereOnly == true ? [] : alternatives(after: error, tried: tried)
            exchanges[index].alternatives = others
            let instead = offerPhonesAI(for: exchanges[index], others: others).map { " " + $0 } ?? ""
            if spoken { AnswerSpeaker.shared.speak("That didn't work. \(reason)\(instead)", voice: vault.voice, plainly: true) }
        }
    }

    /// Web search's answer to a turn (`AppModel+WebSearch.swift`). The words go in the bubble and,
    /// said aloud, are what hands-free hears; they are not history for the brain, since a web page
    /// is someone else's words.
    func answer(_ id: Exchange.ID, reply: String, web: WebTurn?, weather: WeatherTurn? = nil, sentTo: String? = nil,
                diary: DiaryQuestion? = nil, showing items: [ContextItem] = [], plainly: Bool = false,
                movement: MovementQuestion? = nil, fromMail: Bool = false,
                proposed: [PendingAction.ID] = [], collection: CollectionTurn? = nil, calendarCheck: CalendarCheckTurn? = nil,
                spent: CostSum = CostSum()) {
        guard state == .unlocked, let index = exchanges.firstIndex(where: { $0.id == id }) else { return }
        var result = AskResult(reply: reply)
        result.spent = spent
        if spent.uses > 0, let kind = web?.searcher { exchanges[index].costNote = quietCostLine(kind) }
        result.sentTo = sentTo
        result.mentions = items
        result.sawHealth = movement != nil
        result.sawMail = fromMail
        result.proposed = proposed
        exchanges[index].diary = diary
        exchanges[index].movement = movement
        exchanges[index].plainly = plainly
        if sentTo != nil { result.sentSources = [fromMail ? .gmail : weather == nil ? .webSearch : .weather] }
        // Apple Maps with no question about the weather: a day out (`AppModel+DayOutAsk.swift`).
        if weather == nil, sentTo == ConnectorManifest.appleMapsDestination { result.sentSources = weatherOn ? [.daysOut, .weather] : [.daysOut] }
        exchanges[index].result = result
        exchanges[index].web = web
        exchanges[index].weather = weather
        exchanges[index].collection = collection
        exchanges[index].calendarCheck = calendarCheck
        doing(nil)
        threadTouchedAt = Date()
    }

    /// The model chosen for a turn, so its badge names the one that answered.
    func nameBrain(_ sized: SizedBrain, for id: Exchange.ID) {
        guard let index = exchanges.firstIndex(where: { $0.id == id }) else { return }
        exchanges[index].brain = sized.settings
        exchanges[index].sized = sized
    }

    /// Whether a turn went to the everyday lane, and what goes under its answer (`AppModel+Everyday.swift`).
    func setEveryday(_ turn: EverydayTurn?, for id: Exchange.ID) {
        guard let index = exchanges.firstIndex(where: { $0.id == id }) else { return }
        exchanges[index].everyday = turn
    }

    /// The dinners under a turn, as they are offered, chosen and taken back.
    func setEat(_ turn: EatTurn, for id: Exchange.ID) {
        guard let index = exchanges.firstIndex(where: { $0.id == id }) else { return }
        exchanges[index].eat = turn
    }

    /// What was made in a turn at the person's own word, each with its Undo.
    func setDone(_ made: [DoneForYou], for id: Exchange.ID) {
        guard let index = exchanges.firstIndex(where: { $0.id == id }) else { return }
        exchanges[index].result?.doneForYou = made
    }

    /// What was said back in a turn that plain code answered.
    func setReadBack(_ question: String, for id: Exchange.ID) {
        guard let index = exchanges.firstIndex(where: { $0.id == id }) else { return }
        exchanges[index].result?.readBack = question
    }

    /// The headlines and podcasts under a turn.
    func setNews(_ turn: NewsTurn, for id: Exchange.ID) {
        guard let index = exchanges.firstIndex(where: { $0.id == id }) else { return }
        exchanges[index].news = turn
        if exchanges[index].result?.sentTo == BBCNews.host { exchanges[index].result?.sentSources = [.news] }
    }

    /// Marks an answered turn as staying on this device, with what goes under it.
    func keepHere(_ id: Exchange.ID, firsts: FirstsTurn? = nil, nextWeek: NextWeekTurn? = nil, books: BooksTurn? = nil, stories: StoryTurn? = nil, ways: WayTurn? = nil) {
        guard let index = exchanges.firstIndex(where: { $0.id == id }) else { return }
        exchanges[index].result?.staysHere = true
        exchanges[index].firsts = firsts
        exchanges[index].nextWeek = nextWeek
        exchanges[index].books = books
        exchanges[index].stories = stories
        exchanges[index].ways = ways
        if let ways, !ways.asked.isEmpty {
            exchanges[index].result?.sentTo = ways.sentTo
            exchanges[index].result?.sentSources = ways.asked
        }
    }

    /// A question that waits at a spending limit: what it means, with the ways on under it.
    func hold(_ id: Exchange.ID, _ turn: CostTurn) {
        guard let index = exchanges.firstIndex(where: { $0.id == id }) else { return }
        let asker = vault.costAsker
        exchanges[index].result = AskResult(reply: CostWords.title(turn.stop, asker: asker) + "\n\n" + CostWords.detail(turn.stop, asker: asker))
        exchanges[index].plainly = true
        exchanges[index].cost = turn
        doing(nil)
    }

    /// Not now. Typed, the words go back in the box to change or send later. Said, or handed over, they stay in the thread.
    func leaveAtCost(_ id: Exchange.ID, _ turn: CostTurn) {
        guard let index = exchanges.firstIndex(where: { $0.id == id }) else { return }
        if case .question(let words, _, _, let handedOver, _) = turn.waiting, !handedOver, !turn.spoken, askDraft.isEmpty {
            askDraft = words
            exchanges.remove(at: index)
            return
        }
        exchanges[index].cost = nil
        exchanges[index].result = AskResult(reply: "OK, I've left it. " + CostWords.notSent)
        if turn.spoken { AnswerSpeaker.shared.speak("OK, I've left it.", voice: vault.voice, plainly: true) }
    }

    /// Takes a waiting question out of the thread, as it is about to be asked again.
    func drop(_ id: Exchange.ID) { exchanges.removeAll { $0.id == id && $0.cost != nil } }

    /// A turn plain code answered, put with those the brain is told of when the next question goes to it. Only while the
    /// turn is still in the conversation: one that has ended since is told of nothing.
    func remember(_ id: Exchange.ID, question: String, reply: String, for brain: BrainKind, sawHealth: Bool = false) {
        guard isHere(id) else { return }
        let turn = exchanges.first { $0.id == id }
        conversation.record(question: question, reply: reply, brain: brain, policy: vault.policy, sawHealth: sawHealth,
                            typed: turn.map { !$0.handedOver && $0.instruction == nil } ?? false)
    }

    /// A detail let go belongs to the one question.
    func startLetting(_ detail: HeldDetail?, with turn: Exchange.ID) { if let detail { letGo = (turn, detail) } }
    func stopLetting(_ turn: Exchange.ID) { if letGo?.turn == turn { letGo = nil } }

    /// Changes one turn of the conversation, for a file that isn't this one.
    func editExchange(_ id: Exchange.ID, _ change: (inout Exchange) -> Void) {
        guard state == .unlocked, let index = exchanges.firstIndex(where: { $0.id == id }) else { return }
        change(&exchanges[index])
    }

    /// Takes a question that waited for a yes out of the thread, as it is asked again or changed.
    func removeTurn(_ id: Exchange.ID) { exchanges.removeAll { $0.id == id && $0.waitsForYes } }

    /// The conversation was used just now.
    func touchThread() { threadTouchedAt = Date() }

    /// Whether this turn is still in the conversation that is open.
    func isHere(_ id: Exchange.ID) -> Bool { exchanges.contains { $0.id == id } }

    /// The words so far of an answer still being written.
    /// - Parameter aloud: false where only the end of it will be said.
    func write(_ words: String, for id: Exchange.ID, spoken: Bool, aloud: Bool = true) {
        guard state == .unlocked, let index = exchanges.firstIndex(where: { $0.id == id }),
              exchanges[index].result == nil, exchanges[index].partial != words else { return }
        exchanges[index].partial = words
        // An everyday answer that wasn't asked aloud may be laid out in lists, so it is read once it is whole.
        // Read out as it comes too, so a spoken question is answered from the first sentence.
        if aloud, spoken || (vault.readAnswersAloud && exchanges[index].everyday == nil) { AnswerSpeaker.shared.follow(words, of: id, voice: vault.voice) }
    }

    /// Says on screen, and on the dimmed call screen, what is being done.
    func doing(_ step: AskStep?) {
        askStep = step
        VoicePresence.shared.doing = step?.words
    }

    /// Says what is being done, once, when an answer to something you said is slow to come.
    private func sayIfSlow(_ id: Exchange.ID) -> Task<Void, Never> {
        Task { [weak self] in
            try? await Task.sleep(for: AskStep.quietFor)
            guard !Task.isCancelled, let self, self.state == .unlocked, let step = self.askStep,
                  self.exchanges.contains(where: { $0.id == id && $0.result == nil && $0.error == nil }) else { return }
            AnswerSpeaker.shared.wait(step.spoken, voice: self.vault.voice)
        }
    }

    /// An answer that came while Inglenook was locked, in the conversation it was asked in. What follows it waits for a
    /// tap, as after anything somebody else may have written.
    func place(_ exchange: Exchange) {
        exchanges.append(exchange)
        threadTouchedAt = Date()
        threadSawOthers = true
    }

    /// A turn of web search's own, such as a tap on Search anyway, which shows as yours.
    func appendExchange(_ exchange: Exchange) {
        exchanges.append(exchange)
    }

    /// The turn before this one, when it is still waiting for "yes" or "skip".
    func waitingWebTurn(before id: Exchange.ID) -> (id: Exchange.ID, turn: WebTurn)? {
        guard let index = exchanges.firstIndex(where: { $0.id == id }), index > 0,
              let turn = exchanges[index - 1].web, turn.waits else { return nil }
        return (exchanges[index - 1].id, turn)
    }

    /// Settles a turn that waited, so its buttons go.
    func settle(_ id: Exchange.ID) {
        guard let index = exchanges.firstIndex(where: { $0.id == id }) else { return }
        exchanges[index].web?.stage = .settled
    }

    /// Asks a turn that failed again, with a brain the user tapped. The failed turn stays in the
    /// thread with its reason; the new one is asked as a fresh question to that brain.
    func retry(_ exchange: Exchange, with brain: BrainSettings, spoken: Bool = false) async {
        guard let files = filesToAskAgain(exchange, of: brain) else { return }
        if let index = exchanges.firstIndex(where: { $0.id == exchange.id }) {
            exchanges[index].alternatives = []
            exchanges[index].offersOwnKey = false
        }
        await say(exchange.instruction ?? exchange.question, feature: exchange.feature, using: brain, spoken: spoken, handedOver: exchange.handedOver,
                  files: files, about: exchange.subject)
    }

    /// Takes cards off a turn, so that the one after it can show them.
    func takeCards(_ ids: [PendingAction.ID], from turn: Exchange.ID) {
        guard let index = exchanges.firstIndex(where: { $0.id == turn }) else { return }
        exchanges[index].result?.proposed.removeAll { ids.contains($0) }
    }

    /// True when Ask's brain is Claude, ChatGPT or Gemini and its key is saved.
    var hasBrainOnYourKey: Bool {
        let ask = brain(for: .ask).kind
        return ask.usesYourKey && vault.brainKey(for: ask) != nil
    }

    /// Starts Ask afresh: the thread goes on the list of past conversations, for as long as Settings
    /// says, or with "Until Inglenook locks" is dropped (Michael's decision, 26 Dec 2026). Changes still
    /// waiting for a tap stay, and stay kept. Returns the past conversation it became, if it is kept.
    /// In a private chat it is another private one: only its person or a lock ends that.
    @discardableResult
    func newConversation(now: Date = Date()) -> PastConversation.ID? {
        if let chat = privateChat {
            dropPrivateThread()
            privateChat = PrivateChat(before: chat.before, cameFrom: chat.cameFrom, waitingSince: chat.waitingSince)
            return nil
        }
        let thread = exchanges.isEmpty ? nil : packKeptThread(now: now)
        clearThread()
        guard state == .unlocked, thread != nil || vault.keptThread != nil || vault.conversations.openID != nil else { return nil }
        let left = packKeptThread(now: now)
        var kept: PastConversation.ID?
        update {
            if let thread { kept = $0.conversations.add(thread, keep: $0.app.keepConversations, now: now) } else { $0.conversations.closeOpen(deleting: false) }
            $0.keptThread = left
        }
        lookForLongThread()
        return kept
    }

    // MARK: Past conversations (`ConversationShelf`)

    /// Opens one again in Ask, where it carries on. What was in Ask goes on the list.
    func openConversation(_ id: PastConversation.ID, now: Date = Date()) {
        let wasPrivate = privateChat != nil
        endPrivateChat()
        // Another conversation than the one from before is about to be on screen.
        if wasPrivate, case .byPerson(let changes, _)? = privateEnded { privateEnded = .byPerson(changes: changes, before: .nothing) }
        newConversation(now: now)
        var opened: KeptThread?
        update { opened = $0.conversations.open(id, now: now) }
        guard let opened else { return }
        putThread(opened.named())
        threadTouchedAt = now
    }

    /// The earlier conversation this one could be picked up from, for Ask to offer.
    struct PickedUp: Equatable {
        let id: PastConversation.ID
        let title: String
        let lastUsed: Date
        /// The question that led to it, to ask again in the other conversation.
        let question: String
        /// The word of the question it shares, such as "boiler".
        let about: String?
    }

    private func pickUpThread(for question: String) {
        // The answer itself goes back to it, and opens it.
        if vault.policy.allows(.read, on: .conversations), PastSearch.isAbout(question) { return }
        guard vault.conversations.picksUp, !staysHere(question),
              OwnAnswers.answer(question, gifts: vault.gifts, collections: vault.collections, profiles: vault.profiles, aloud: false) == nil else { return }
        pickedUp = vault.conversations.pickUps(question, names: vault.people + vault.profiles.people.map(\.name)).compactMap { match in
            vault.conversations.conversation(match.id).map {
                PickedUp(id: match.id, title: $0.title, lastUsed: $0.lastUsed, question: question, about: match.about)
            }
        }
    }

    /// "Carry on from it", tapped or said: the question is asked again in the earlier conversation.
    func carryOn(from picked: PickedUp, spoken: Bool = false) async {
        makeWay()
        openConversation(picked.id)
        await say(picked.question, spoken: spoken, picksUp: false)
    }

    /// Before going back to another conversation. This one goes if it is only the question about to be asked
    /// again there. With more in it, it goes on the list.
    func makeWay() {
        if exchanges.count > 1 { newConversation() } else { leaveThread() }
    }

    /// Takes the thread out of Ask without putting it on the list, or changing the one it came from. What its
    /// answers proposed goes with it, as the question is about to be asked again.
    func leaveThread() {
        let proposed = Set(exchanges.flatMap { $0.result?.proposed ?? [] })
        pending.removeAll { proposed.contains($0.id) }
        clearThread()
        let left = packKeptThread()
        update {
            $0.conversations.closeOpen(deleting: false)
            $0.keptThread = left
        }
    }

    /// At each unlock: deletes those whose time is up, and clears away the kinds tidying has learned,
    /// if the person chose that. What it cleared is said in Ask, with a way to put it back.
    func tidyConversations(now: Date = Date()) {
        purgeSpokenAtHome(now: now)
        tidyHomeAbilities(now: now)
        tidyNextWeek(now: now)
        var shelf = vault.conversations
        shelf.purge(keep: vault.app.keepConversations, now: now)
        tidiedConversations = shelf.tidyByItself(now: now)
        guard shelf != vault.conversations else { return }
        update { $0.conversations = shelf }
    }

    /// Puts back everything the last tidy cleared away by itself.
    func putBackTidied(now: Date = Date()) {
        let ids = tidiedConversations
        tidiedConversations = []
        update { vault in ids.forEach { vault.conversations.putBack($0, now: now) } }
    }

    /// Takes the thread out of memory and leaves the vault alone. A lock uses this: what it kept is
    /// for the next unlock.
    private func clearThread() {
        conversation.clear()
        exchanges = []
        threadSawOthers = false
        lastCleanSearch = nil
        pickedUp = []
        leftBehind = nil
        liveOffer = nil
        splitOffer = nil
        threadTouchedAt = nil
        askSubject = nil
        handedOverLabels = [:]
        costs.conversationAgreed = 0
        askFiles.clear()
    }

    // MARK: A private chat (`AppModel+PrivateChat.swift`)

    /// The conversation a private chat took the place of, where conversations last only until a lock and there is no
    /// list for it to go on. In memory only.
    private struct SetAside {
        let exchanges: [Exchange]
        let conversation: Conversation
        let sawOthers: Bool
        let touchedAt: Date?
        let lastSearch: CleanSearch?
        let handedOverLabels: [String: String]
    }
    @ObservationIgnored private var setAside: SetAside?

    /// Makes way for a private chat, leaving the conversation that is open as it was. Says where it is now, and which it is.
    func makeWayForPrivateChat(now: Date) -> (before: PrivateChat.Before, cameFrom: PastConversation.ID?) {
        guard vault.app.keepConversations == .untilLock, !exchanges.isEmpty else {
            let left = newConversation(now: now)
            return (left == nil ? .nothing : .listed, left)
        }
        setAside = SetAside(exchanges: exchanges.filter { $0.result != nil || $0.error != nil }, conversation: conversation, sawOthers: threadSawOthers,
                            touchedAt: threadTouchedAt, lastSearch: lastCleanSearch, handedOverLabels: handedOverLabels)
        clearThread()
        return (.setAside, nil)
    }

    /// The changes a private chat proposed, wherever they show.
    var privateChanges: Set<PendingAction.ID> {
        guard let privateChat else { return [] }
        return privateChat.changes.union(exchanges.flatMap { $0.result?.proposed ?? [] })
    }

    /// Takes a private chat's words out of memory, with the changes nobody confirmed. Returns how many those were.
    @discardableResult
    func dropPrivateThread() -> Int {
        let its = privateChanges, waiting = pending.count
        pending.removeAll { its.contains($0.id) }
        forgetPrivateDesks(turns: Set(exchanges.map(\.id)))
        clearThread()
        shieldReads.clear()
        askDraft = ""
        askDraftPasted = false
        return waiting - pending.count
    }

    /// After a private chat: the conversation that was open before it, as it was, and the ordinary changes still
    /// waiting timed from when they were first kept.
    /// - Parameter id: which past conversation it is, where it went on the list. One deleted since stays gone.
    func bringBack(to id: PastConversation.ID?, waitingSince: Date?, now: Date = Date()) {
        guard let setAside else {
            if !pending.isEmpty { threadTouchedAt = waitingSince }
            guard let id else { return }
            var back: KeptThread?
            update { back = $0.conversations.open(id, now: now) }
            if let back { putThread(back.named()) }
            return
        }
        self.setAside = nil
        exchanges = setAside.exchanges.map { turn in
            var back = turn
            // One still being answered is followed when its answer comes.
            back.wasPutBack = turn.result != nil
            return back
        }
        conversation = setAside.conversation
        threadSawOthers = setAside.sawOthers
        threadTouchedAt = setAside.touchedAt
        lastCleanSearch = setAside.lastSearch
        handedOverLabels = setAside.handedOverLabels
    }

    /// As Inglenook locks or is erased: nothing of one is left, nor of what was set aside for it.
    private func forgetPrivateChat() {
        privateChat = nil
        setAside = nil
    }

    /// Takes a turn out, as its question is about to be asked again.
    func takeOut(_ id: Exchange.ID) { exchanges.removeAll { $0.id == id } }

    // MARK: Keeping the thread across a lock (Michael's decision, 24 Dec 2026). See `KeptThread`.

    /// The thread in Ask and the changes waiting for a tap, to go into the vault. Nil with "Until
    /// Inglenook locks", or when there is nothing to keep. Only answered turns are kept: one still
    /// waiting for its answer, or that failed, is not. While a private chat is open, only the ordinary changes that
    /// were waiting already: nothing said in it, and nothing it proposed (`PrivateChat.kept`).
    func packKeptThread(now: Date = Date()) -> KeptThread? {
        guard vault.app.keepConversations != .untilLock else { return nil }
        let waiting = pending.map {
            KeptPending(id: $0.id, action: $0.action, summary: $0.summary, from: $0.from, proposer: $0.proposer, by: $0.by)
        }
        if let privateChat {
            let kept = privateChat.kept(of: waiting, shown: privateChanges, now: now).labelled(with: vault.nameMask)
            guard !kept.isEmpty else { return nil }
            self.privateChat?.waitingSince = kept.touchedAt
            return kept
        }
        let answered = exchanges.compactMap { exchange -> KeptExchange? in
            // One waiting at a spending limit isn't answered: its question goes where an unanswered one does.
            guard let result = exchange.result, exchange.cost == nil, !exchange.waitsForYes else { return nil }
            var kept = KeptExchange(question: exchange.question, feature: exchange.feature, handedOver: exchange.handedOver,
                                brain: exchange.brain, pasted: exchange.pasted, reply: result.reply,
                                // What the person said yes to is in the reply already.
                                done: result.done + result.doneForYou.filter { !$0.byWord }.map(\.summary), refused: result.refused,
                                sentTo: result.sentTo, proposed: result.proposed, sawOthers: result.sawOthers,
                                refusedSources: result.refusedSources.isEmpty ? nil : result.refusedSources,
                                // Something from an email is left out of what is kept, as Health's figures are.
                                sawHealth: result.sawHealth || result.sawMail || result.staysHere, at: exchange.at)
            kept.spent = result.spent
            kept.plainly = exchange.plainly ? true : nil
            kept.everyday = exchange.everyday != nil ? true : nil
            kept.attached = exchange.attached
            kept.sources = exchange.everyday?.sources.isEmpty == false ? exchange.everyday?.sources : nil
            return kept
        }
        // Kept with labels such as "Child B" in place of names, and the names put back on restore.
        var thread = KeptThread(touchedAt: threadTouchedAt ?? now, conversation: conversation, exchanges: answered,
                                sawOthers: threadSawOthers, pending: waiting)
            .labelled(with: vault.nameMask)
        guard !thread.isEmpty else { return nil }
        thread.handedOver = handedOverLabels.isEmpty ? nil : handedOverLabels
        // Changes waiting with no conversation are timed from when they were first kept.
        if threadTouchedAt == nil { threadTouchedAt = thread.touchedAt }
        return thread
    }

    /// After Face ID: puts the kept thread back, if its time isn't up. It stays in the vault until
    /// it is, so the next lock finds it there. A change whose source has been switched off since is
    /// dropped; the rest are checked again on Confirm, as always (rule 4).
    func restoreKeptThread(now: Date = Date()) {
        guard let kept = vault.keptThread?.named() else { return }
        guard !kept.isExpired(keep: vault.app.keepConversations, now: now) else {
            update {
                $0.keptThread = nil
                $0.conversations.closeOpen(deleting: false)
            }
            return
        }
        // Only into an Ask that is empty: a thread started since is never mixed with an older one.
        guard exchanges.isEmpty, conversation.isEmpty else { return }
        putThread(kept)
    }

    /// Puts a kept thread, with its names back in it, into Ask.
    private func putThread(_ kept: KeptThread) {
        conversation = kept.conversation
        handedOverLabels = kept.handedOver ?? [:]
        exchanges = kept.exchanges.map { turn in
            var back = Exchange(question: turn.question, feature: turn.feature, handedOver: turn.handedOver, brain: turn.brain,
                                result: AskResult(reply: turn.reply, done: turn.done, refused: turn.refused,
                                                  refusedSources: turn.refusedSources ?? [:], sentTo: turn.sentTo,
                                                  proposed: turn.proposed, sawOthers: turn.sawOthers, spent: turn.spent),
                                pasted: turn.pasted, at: turn.at)
            back.wasPutBack = true
            back.plainly = turn.plainly == true
            if turn.everyday == true { back.everyday = EverydayTurn(sources: turn.sources ?? []) }
            back.attached = turn.attached
            return back
        }
        readAgain()
        threadSawOthers = kept.sawOthers
        threadTouchedAt = kept.touchedAt
        let already = Set(pending.map(\.id))
        let waiting = kept.pendingStillAllowed(by: vault.policy).filter { !already.contains($0.id) }.map {
            PendingAction(id: $0.id, action: $0.restoredAction, summary: $0.summary, from: $0.from, proposer: $0.proposer, by: $0.by)
        }
        pending = waiting + pending
    }

    /// The events under an answer aren't kept (rule 6). Where plain code gave the answer, the same question is put to the
    /// calendar again as the conversation comes back, so they show as they are now, and "And Sunday?" still follows it.
    private func readAgain() {
        guard state == .unlocked, vault.policy.allows(.read, on: .calendar), !systemRefusesCalendars else { return }
        let names = Dictionary(vault.profiles.people.map { ($0.name, $0.alsoCalled) }, uniquingKeysWith: { first, _ in first })
        var before: DiaryQuestion?
        for index in exchanges.indices {
            let turn = exchanges[index]
            guard turn.wasPutBack, turn.plainly, turn.diary == nil, let asked = turn.at,
                  let question = DiaryQuestion.read(turn.question, after: before, people: names, now: asked, calendar: .current), question.about == .events else {
                before = turn.diary
                continue
            }
            before = question
            exchanges[index].diary = question
            let found = DiaryAnswer.events(question, in: events(from: question.days.start, to: question.days.end), now: asked, calendar: .current)
            exchanges[index].result?.mentions = found.prefix(6).map { $0.contextItem() }
        }
    }

    /// Back in front without a lock, on the Mac or within the grace: a conversation whose time ran
    /// out meanwhile goes. Changes waiting for a tap stay: only a lock longer than the time drops them.
    private func dropThreadIfExpired(now: Date = Date()) {
        guard privateChat == nil, !exchanges.isEmpty, let touched = threadTouchedAt,
              vault.app.keepConversations.expired(touchedAt: touched, now: now) else { return }
        newConversation()
    }

    /// Settings, Privacy, What Inglenook knows: Clear. The conversation and the changes waiting for a tap go
    /// from memory and from the vault.
    func forgetKeptThread() {
        clearThread()
        pending = []
        guard vault.keptThread != nil || vault.conversations.openID != nil else { return }
        update {
            $0.keptThread = nil
            $0.conversations.closeOpen(deleting: true)
        }
    }

    /// Every past conversation goes, and what tidying learned from them. The one in Ask stays.
    func forgetPastConversations() {
        tidiedConversations = []
        update { $0.conversations.clear() }
    }

    /// Settings: how long a conversation is kept. Choosing "Until Inglenook locks" deletes what the
    /// vault holds at once; the conversation on screen stays until the lock, as it always did.
    func setKeepConversations(_ keep: ConversationKeep) {
        update {
            $0.app.keepConversations = keep
            if keep == .untilLock { $0.keptThread = nil }
            $0.conversations.purge(keep: keep, now: Date())
        }
        settleFamilyChat()
    }

    var pickedUp: [PickedUp] = []
    /// Past conversations was offered as a source, which is once while Inglenook runs. In memory only.
    @ObservationIgnored var saidPastIsOff = false

    /// The offer a "yes" would answer now (`AppModel+Offers.swift`). In memory only.
    var liveOffer: LiveOffer?
    /// The screens up that can be talked to, so a yes counts only where its question was asked.
    @ObservationIgnored var talkPlaces = TalkPlaces()
    /// What goes under a turn about what this person uses (`AppModel+WhatIUse.swift`). In memory only.
    var helpTurn: HelpTurn?

    /// The conversation a reply left behind, the one long conversation there is to split, and the split just
    /// made (`AppModel+Threads.swift`). In memory only.
    var leftBehind: LeftBehind?
    var splitOffer: SplitOffer?
    var splitDone: SplitDone?

    /// Past conversations tidying cleared away by itself at this unlock, until it has been seen.
    var tidiedConversations: [PastConversation.ID] = []

    /// True once a turn of this conversation was answered from something another person wrote,
    /// such as an invitation. The brain's own replies go back to it as history, so later turns
    /// are treated the same way until the conversation starts afresh.
    @ObservationIgnored var threadSawOthers = false

    /// The last search this conversation sent, after the shield: the only thing a follow-up such
    /// as "what about under £20?" builds on, and all Apple's model sees of the thread when it decides.
    var lastCleanSearch: CleanSearch?

    /// - Parameter feature: which feature asked. Its brain answers, unless `brain` names another,
    ///   and everything after follows that brain: what it sees, the consent sheet, the Sent log
    ///   and the proposer `ActionValidator` is asked with. A skill always asks as Skills.
    /// - Parameter brain: a brain the user tapped for this one send, after the feature's own couldn't answer.
    /// - Parameter consentFrom: the screen that may show the consent sheet. Nil for a skill,
    ///   which then fails until you've agreed from Ask.
    /// - Parameter mustConfirm: every action this turn proposes waits for a tap.
    /// - Parameter sendMark: told where a request is going just before it is started, so the caller
    ///   can say whether anything left the device when the turn fails.
    /// - Parameter ownThreadSawOthers: for a conversation held outside Ask, such as Sit with me's:
    ///   whether its earlier turns were answered from another person's words. That caller keeps
    ///   track from `AskResult.sawOthers`, and Ask's own thread is left alone.
    /// - Parameter typed: the user typed or said the question in Ask, so a price in it goes to a
    ///   brain off the device as written (Michael's answer 95, 27 Dec 2026). Every other amount,
    ///   in the context, the earlier turns or words someone else wrote, is still taken out.
    /// - Parameter aboutHealth: the question is about steps or standing, from Ask, for Apple's on-device
    ///   brain. It is shown the figures, and its answer is words only: it can propose nothing.
    /// - Parameter aboutBooks: the question is about this person's own books. A brain they allowed for it is shown those
    ///   and nothing else, and its answer is words only (`BookBrief`).
    /// - Parameter about: the one thing the question is about, from the chip over the box. This brain is told of it at its
    ///   source's level or not at all: if it may not be, nothing is asked.
    /// - Parameter withMealGoal: from Ask for meal ideas, the one question a health plan's goal may go with.
    /// - Parameter everyday: an everyday question, with what was said before it. Nothing of the family's is read or
    ///   shown for it, whichever AI is asked, and its answer is words only: it can propose nothing.
    /// - Parameter what: what its cost is counted under, when that isn't the feature's own name. The caller looks
    ///   at the limits first (`agreeCost`, `holdsForCost`): this only counts.
    /// - Parameter away: the question goes on if the person leaves, and its answer is sealed as it comes.
    /// - Parameter turn: the turn of Ask's conversation it answers. Once that has left the conversation, nothing more is
    ///   sent, and the answer changes, queues and marks nothing.
    /// - Parameter handsUp: this is the small one of a company's models, and may say it needs a bigger one (`HandUp`).
    ///   The result then says so and holds nothing else.
    /// - Parameter progress: given the words that may show so far, with names put back, as the answer
    ///   is written. Changes are never in it: they are read from the whole answer below.
    func ask(_ question: String, feature: BrainFeature = .ask, using brain: BrainSettings? = nil,
             fromSkill skill: Skill? = nil, history: [ConversationTurn] = [],
             consentFrom origin: ConsentOrigin? = nil, mustConfirm: Bool = false,
             ownThreadSawOthers: Bool? = nil, typed: Bool = false, aboutHealth: Bool = false, aboutBooks: Bool = false, about: AskSubject? = nil, withMealGoal: Bool = false, everyday: EverydayHistory.Told? = nil, sendMark: SendMark? = nil,
             away: AwayQuestion? = nil, turn: Exchange.ID? = nil, handsUp: Bool = false, costing what: CostFeature? = nil, progress: ((String) -> Void)? = nil) async throws -> AskResult {
        let feature = skill != nil ? .skills : feature
        let settings = brain ?? self.brain(for: feature)
        let kind = settings.kind
        try checkReady(settings)
        let mark = openMark
        // A turn of the conversation belongs to the one it was asked in: with that left meanwhile, or a private chat ended
        // or begun, it neither sends more nor leaves an answer or a change behind. One answered after a lock is sealed below.
        let isTurn = skill == nil && ownThreadSawOthers == nil
        let chat = isTurn ? privateChat?.id : nil
        func isSameChat() -> Bool {
            if let turn, !isHere(turn) { return false }
            return !isTurn || privateChat?.id == chat
        }
        try await requireConsent(from: origin, settings: settings)
        guard stillOpen(mark), isSameChat() else { throw LockedMeanwhile() }
        // A goal goes only with Ask for meal ideas, which is never part of Ask's conversation, and only to a
        // brain that was agreed to (`MealGoalNote`).
        let goalNote = withMealGoal && feature == .mealIdeas && skill == nil ? await mealGoalNote(for: settings) : nil
        guard stillOpen(mark) else { throw LockedMeanwhile() }
        // An everyday question is given nothing of the family's, so nothing is read for it.
        let isEveryday = everyday != nil && skill == nil
        var read: [ContextItem] = [], seen: [DateInterval] = []
        if !isEveryday { (read, seen) = await context(for: question) }
        guard stillOpen(mark) else { throw LockedMeanwhile() }
        // Asked again here of the brain that answers, whatever the caller said.
        let showsHealth = aboutHealth && kind == .onDevice
        let showsBooks = aboutBooks && vault.booksMayGo(to: kind)
        // What was said before, for the person's own question in Ask and nobody else's: not Siri's, a Shortcut's or a skill's.
        let past = isTurn && feature == .ask && typed && !isEveryday && !aboutHealth && !aboutBooks && about == nil ? lookBack(for: question, brain: kind) : nil
        let all: [ContextItem]
        if showsBooks {
            all = BookBrief.items(vault.books, for: question, onDevice: kind == .onDevice, now: Date(), calendar: .current)
        } else {
            all = showsHealth ? await movementContext() + read : read + (past?.found.items ?? [])
        }
        guard stillOpen(mark) else { throw LockedMeanwhile() }
        // What this brain may see, asked of `AccessPolicy.cloudVisibility(for:yourKey:)` for the
        // brain actually used, never Standard (rule 8).
        var visible = ContextGate.filter(all, policy: vault.policy, brain: kind)
        // What the chip names goes first, past the same gate. One this brain may not be told of stops here.
        let about = about?.marked(vault.onlyMe, vault.sharedWithOthers)
        if let about {
            guard let shown = about.shown(among: all, policy: vault.policy, brain: kind) else { throw AskSubjectHeldBack() }
            visible = shown
        }
        // Home workouts are the person's own record, with no source to switch on: for Apple's AI on this device alone.
        if showsHealth { visible = workoutContext(question, brain: kind) + visible }
        // An item the question names by id goes first, so a small model's window keeps it: Ask for
        // a suggestion names its check-in that way.
        let named = visible.filter { question.contains($0.id) }
        if !named.isEmpty { visible = named + visible.filter { !question.contains($0.id) } }
        // Apple's models take a set number of items: how many depends on the phone (OnDeviceBudget).
        // They are shared fairly between sources, the nearest of each first, every allergy always
        // goes, and long notes are cut (`ContextShare`).
        let namedIDs = Set(named.map(\.id)).union(visible.filter { MovementBrief.sources.contains($0.source) || [.myBooks, .conversations].contains($0.source) }.map(\.id)).union(about.map { [$0.item.id] } ?? [])
        if kind == .onDevice {
            visible = ContextShare.fit(visible, limit: OnDeviceBrain.contextItemLimit, keeping: namedIDs)
        }
        if kind == .privateCloud {
            visible = ContextShare.fit(visible, limit: await PrivateCloudBrain.contextItemLimit(), keeping: namedIDs)
        }
        guard stillOpen(mark), isSameChat() else { throw LockedMeanwhile() }
        // For a brain off the device, the shield takes out what slipped past the levels: contact
        // details, names, named places and the like, for labels that are put back below. If a step
        // fails it throws, and nothing is sent (`CloudShield`).
        var shielded: CloudShielded?
        if let shield = vault.cloudShield(for: kind) {
            if ownThreadSawOthers == nil, skill == nil { doing(.checkingWords) }
            // Only where there is a screen to read the cleaned words on.
            let shield = origin == nil ? shield : askShield(shield, for: turn)
            let toClean = CloudWords(question: question, items: visible, history: history, questionTyped: typed && skill == nil)
            if isEveryday {
                // An ordinary one passes plain code and goes, for every AI as for Claude (`EverydayRisk`).
                let risk = EverydayRisk.found(question: question, history: history, names: vault.everydayNames, pasted: !typed)
                shielded = try await shield.cleanEveryday(toClean, risk: risk, model: shieldStep)
            } else {
                shielded = try await shield.clean(toClean, model: shieldStep)
            }
            guard stillOpen(mark), isSameChat() else { throw LockedMeanwhile() }
            if let shielded, let origin { try await showStandIn(shielded, from: origin, to: settings) }
            guard stillOpen(mark), isSameChat() else { throw LockedMeanwhile() }
        }
        if ownThreadSawOthers == nil, skill == nil { doing(.asking(kind.name)) }
        let words = shielded?.words ?? CloudWords(question: question, items: visible, history: history)
        // The shield leaves a thing out whole when it holds a security code. Then there is nothing to ask about.
        if let about, !words.items.contains(where: { $0.id == about.item.id }) { throw AskSubjectHeldBack() }

        // Whether the person's own words ask for a change. Not looked at for an instruction Inglenook wrote, or a skill's.
        let isOwnWords = isTurn && feature == .ask && ShownAsk.short(question) == question
        let answerBefore = isOwnWords ? lastAnswer : AskedForChange.Before()
        let isOnlyAsked = isOwnWords && !AskedForChange.mayPropose(question, after: answerBefore)
        // Apple's on-device model, with its small window, isn't told of changes a question didn't ask for.
        let asksInWords = isOnlyAsked && kind == .onDevice
        let looksForPhotos = AskedForChange.looksForPhotos(question) && vault.policy.allows(.read, on: .photos)
        // Apple's on-device model is then asked for words and nothing else, so its answer can propose nothing.
        let onlyWords = isEveryday || asksInWords && !looksForPhotos

        let guided = kind.runsOnAppleModels
        // An everyday question's instructions name nobody in the family, offer no action and carry nothing learned.
        let instructions = isEveryday
            ? PromptBuilder.system(policy: vault.policy, people: [], now: Date(), timeZone: .current, guided: guided,
                                   assistant: vault.app.assistantName, only: [], proposes: false)
            : PromptBuilder.system(policy: vault.policy, people: vault.people, now: Date(), timeZone: .current,
                                   guided: guided, seen: seen, assistant: vault.app.assistantName,
                                   lessons: vault.madeByAI.lessons(vault.policy.learning.mode(for: .reviews)),
                                   only: asksInWords && !looksForPhotos ? [] : nil, proposes: !asksInWords)
        // Apple's models take one prompt, so they get the earlier turns written into it.
        let asked = PromptBuilder.user(question: words.question, context: words.items,
                                       history: kind.runsOnAppleModels ? words.history : [])
        // A brain off the device is sent labels such as "Child B" in place of family names, unless
        // Profiles is at Everything on the user's own key (rule 8). The names are put back below.
        let mask = NameMask.forBrain(kind, policy: vault.policy, profiles: vault.profiles, people: vault.people,
                                     visitors: vault.visitors.people.map(\.name))
        let showsPast = words.items.contains { $0.source == .conversations }
        let system = [mask?.masking(instructions) ?? instructions, shielded?.note, showsHealth ? MovementBrief.manner : nil,
                      showsBooks ? BookBrief.manner : nil, showsPast ? PastSearch.manner : nil, isEveryday ? EverydayHandBack.elsewhere : nil, isEveryday ? everyday?.note : nil,
                      chat == nil ? nil : PrivateChatWords.manner, handsUp ? HandUp.note : nil]
            .compactMap { $0 }.joined(separator: "\n\n")
        // Two of the person's own messages in a row, such as one that got no answer and this one, go as one.
        var sentHistory = words.history
        let saidJustBefore = isEveryday && !kind.runsOnAppleModels && sentHistory.last?.role == .user ? sentHistory.removeLast().text : nil
        // The goal's words are fixed, with no name or detail in them, so they go exactly as the sheet showed them.
        // The shield has put the labels in already. A second look would take out again the one name an adult let go.
        let user = [saidJustBefore, lets(turn) ? asked : mask?.masking(asked) ?? asked, about?.note, goalNote?.text].compactMap { $0 }.joined(separator: "\n\n")

        var result = AskResult(reply: "")
        result.removed = shielded?.removed ?? []
        if typed, isTurn, turn != nil { result.held = heldBack(shielded) }
        var reply: BrainReply
        // The provider stopped the answer for want of room: it says so (`CutOffReply`).
        var cutOff = false
        let purpose = skill.map { "Skill: " + $0.draft.name } ?? (goalNote == nil ? feature.purpose : feature.purpose + ", with your goal")
        let shownToBrain = visible
        let labels = shielded?.restoring ?? mask
        let show: ((PartialReply) -> Void)? = progress.map { progress in
            { [weak self] partial in
                // Locked while it was being written: nothing more of it is kept in memory.
                guard let self, self.stillOpen(mark) else { return }
                let safe = StreamedWords.safe(partial, canChange: !isEveryday)
                guard !safe.isEmpty else { return }
                let said = BrainReply(reply: safe).unmasking(labels).readable(shown: shownToBrain)
                guard !said.isEmpty, said != BrainReply.unreadable else { return }
                // The one word that hands an everyday question back to the family's lane is never shown.
                if isEveryday, EverydayHandBack.mayBeWord(said) { return }
                progress(shownToBrain.contains(where: { $0.source == .profiles })
                    ? self.vault.profiles.labels.restoringNames(in: said, people: self.vault.profiles.people) : said)
            }
        }
        if kind == .onDevice {
            guard OnDeviceBrain.isAvailable else { throw BrainError.unreadableResponse(OnDeviceBrain.unavailableReason) }
            // For an answer in words it is shown short names for the longest ids, which it reads and writes sooner. The
            // real ones are back in all it writes before anything here reads or shows it. Where it may propose a change
            // it is shown the real ids, so a slip in one names nothing.
            let ids = PromptIDs(words.items, in: system + "\n\n" + user, wordsOnly: onlyWords)
            reply = try await OnDeviceBrain.reply(system: system, user: ids.shortening(user), wordsOnly: onlyWords, progress: show.map { show in
                { show(PartialReply(words: ids.restoring($0), finished: false)) }
            })
            reply = ids.restoring(reply)
            // Its last answer again, to a different question: asked once more without the earlier turns it copied from.
            if isOwnWords, stillOpen(mark), isSameChat(), SameAnswer.isRepeat(reply.reply, to: question, after: words.history) {
                let again = [PromptBuilder.user(question: words.question, context: words.items), about?.note].compactMap { $0 }.joined(separator: "\n\n")
                reply = try await OnDeviceBrain.reply(system: system, user: ids.shortening(again), wordsOnly: onlyWords)
                reply = ids.restoring(reply)
            }
        } else if kind == .privateCloud {
            guard PrivateCloudBrain.isAvailable else { throw BrainError.unreadableResponse(PrivateCloudBrain.unavailableReason) }
            try checkConsentStillCovers(settings)
            sendMark?.host = BrainKind.privateCloudDestination
            // In the Sent log as it goes, then marked with how it ended. No contents, only the sources.
            let record = EgressRecord(host: BrainKind.privateCloudDestination, purpose: purpose,
                                      sources: ContextGate.sources(of: words.items), bytesSent: (system + user).utf8.count,
                                      removed: shielded?.removed)
            reply = try await logged(record, plainPurpose: feature.purpose) {
                try await PrivateCloudBrain.reply(system: system, user: user)
            }
            result.sentTo = BrainKind.privateCloudDestination
            result.sentSources = ContextGate.sources(of: words.items)
        } else {
            let request = try BrainRequest.make(
                settings: settings, apiKey: vault.brainKey(for: kind), system: system, user: user,
                history: sentHistory, streaming: show != nil)
            try checkConsentStillCovers(settings)
            let networkGuard = vault.networkGuard(sendingTo: settings)
            let sources = ContextGate.sources(of: words.items)
            let counting = costMark(request, for: what ?? (skill == nil && feature == .ask && origin == .inPlace ? .building : CostFeature(feature)))
            if let scripted = try scriptedCloudReply(to: request, prompt: user, networkGuard: networkGuard) {
                recordSend(EgressRecord(host: scripted.host, purpose: purpose, sources: sources, bytesSent: scripted.bytesSent,
                                        removed: shielded?.removed),
                           plainPurpose: feature.purpose)
                result.sentTo = scripted.host
                reply = scripted.reply
                // What an answer of this size would have used, so a flow can see it counted.
                if let counting {
                    let usage = AnswerUsage(input: 20_000, output: 1_000, model: settings.model)
                    result.spent = count(usage, from: counting)
                    result.usage = usage
                }
            } else {
                // The guard refuses before anything goes, so the mark is set only once it has passed.
                if let url = request.url, (try? networkGuard.check(url)) != nil { sendMark?.host = url.host }
                // The guard allows this brain's host only, so the send can't reach another feature's brain.
                // In the Sent log before it goes, then marked answered, refused, failed or timed out (rule 1).
                let record = EgressRecord(host: request.url?.host ?? "", purpose: purpose, sources: sources,
                                          bytesSent: request.httpBody?.count ?? 0, removed: shielded?.removed)
                if let show {
                    var stream = BrainStream(kind: kind)
                    let streamed: (host: String, whole: String)
                    do {
                        streamed = try await logged(record, plainPurpose: feature.purpose) {
                            let host = try await GuardedHTTP.stream(request, networkGuard: networkGuard) { line in
                                // Locked: stop reading, which closes the connection, unless it goes on without you.
                                guard stillOpen(mark) || awayWork.carries(away?.row.id) else { throw LockedMeanwhile() }
                                if try stream.read(line), let partial = PartialReply(in: stream.text) { show(partial) }
                            }
                            return (host: host, whole: try stream.whole())
                        }
                    } catch {
                        // What it had used by then still counts.
                        count(stream, from: counting, after: error)
                        throw familyKeyError(error, from: counting)
                    }
                    result.spent = count(stream, from: counting)
                    if counting != nil { result.usage = stream.usage.used(written: stream.text, request: request.httpBody) }
                    result.needsBigger = handsUp && HandUp.isSignal(streamed.whole)
                    result.sentTo = streamed.host
                    reply = BrainReply.parse(streamed.whole)
                    cutOff = stream.cutOff
                } else {
                    let sent = try await logged(record, plainPurpose: feature.purpose) {
                        try await counted(request, networkGuard: networkGuard, for: counting?.what ?? .other)
                    }
                    result.spent = sent.cost
                    result.sentTo = sent.host
                    reply = BrainReply.parse(try BrainRequest.text(from: sent.data, kind: kind))
                    cutOff = BrainRequest.wasCutOff(sent.data, kind: kind)
                }
            }
            result.sentSources = sources
        }
        // Locked while the brain answered a question that goes on: sealed as it came, and read once Inglenook is open.
        if let away, !stillOpen(mark), !result.needsBigger, !(isEveryday && EverydayHandBack.saysWord(reply.reply)) {
            fileAway(AwayAnswer(question: question, reply: isEveryday ? reply.wordsOnly : reply, labels: labels?.labels ?? [:], brain: settings, sentTo: result.sentTo,
                                sources: ContextGate.sources(of: visible), isCutOff: cutOff), for: away)
        }
        // Locked while the brain answered: nothing it proposed is queued or run, and nothing of its
        // answer stays in memory. The send is in the Sent log above, or from the next unlock.
        guard stillOpen(mark), isSameChat() else { throw LockedMeanwhile() }
        // Nothing was written, so there is nothing to show, propose or remember.
        if result.needsBigger { return result }
        // What is about to be put back into an everyday answer, so it is taken out again when the answer goes back.
        if isEveryday, let turn, let shielded { setEveryday(EverydayTurn(putBack: shielded.putBack(in: reply.reply)), for: turn) }
        reply = reply.unmasking(labels)
        if isEveryday {
            // It says the question needs the family's own things: the caller asks the family's lane instead.
            if EverydayHandBack.saysWord(reply.reply) {
                result.needsFamily = true
                return result
            }
            // Whatever it wrote, an everyday answer is words: nothing is added, changed, remembered or kept as a skill.
            reply = reply.wordsOnly
        }
        if showsHealth {
            // Nothing with a Health figure in it goes into an event, a reminder, a message or a fact kept (rule 6).
            result.sawHealth = true
            if reply.proposesSomething { result.refused.append(MovementBrief.noChanges) }
            reply = reply.wordsOnly
        }
        if showsBooks {
            // Not kept with the conversation, told to a brain again or handed on, and it changes nothing.
            result.staysHere = true
            if reply.proposesSomething { result.refused.append(BookBrief.noChanges) }
            reply = reply.wordsOnly
        }
        // Not kept with the conversation or told to another brain later.
        if about?.hereOnly == true { result.staysHere = true }
        if goalNote != nil { reply.reply = MealGoalCheck.reply(reply.reply) }
        // A change, a fact or a skill nobody asked for goes no further, and isn't said: they asked a question.
        let isRepeat = isOwnWords && !reply.proposesSomething && SameAnswer.isRepeat(reply.reply, to: question, after: history)
        if isOwnWords { reply = AskedForChange.kept(reply, for: question, after: answerBefore) }
        // In a private chat nothing is remembered, and no skill is kept to look at, that nobody asked for.
        var wasNotRemembered = false
        if chat != nil { (reply, wasNotRemembered) = PrivateChatKeeps.trimmed(reply, for: question) }

        // Words only: no ids or JSON copied from the context. The items it names show beneath it.
        let said = reply.readable(shown: visible)
        // The brain may only have seen labels such as "Child B"; the family reads names.
        result.reply = visible.contains(where: { $0.source == .profiles })
            ? vault.profiles.labels.restoringNames(in: said, people: vault.profiles.people)
            : said
        if cutOff { result.reply = CutOffReply.words(result.reply) }
        if wasNotRemembered { result.reply += "\n\n" + PrivateChatWords.notRemembered }
        if isRepeat { result.reply += "\n\n" + SameAnswer.note }
        // A profile isn't an event or reminder to show under the answer, and its row would show the label.
        // Nor is the note that a source couldn't be read: Ask says that under the answer itself.
        let ownKind = about?.kind.staysHere == true ? about?.item.id : nil
        result.mentions = reply.mentioned(in: visible.filter { $0.id != ownKind && ![.profiles, .myBooks, .conversations].contains($0.source) && !MovementBrief.sources.contains($0.source) && !UnreadableSource.isNote($0) })

        result.pastShown = past?.keeping(visible, saidBefore: !history.isEmpty)
        if result.pastShown?.isOff == true { saidPastIsOff = true }

        // Anything from a brain that was shown an email or another person's words waits for a tap.
        result.sawOthers = visible.contains(where: \.fromOthers)
        if skill == nil, ownThreadSawOthers == nil {
            // Only the first turn of a conversation clears it. A later one can be given no history, as a question about
            // someone's books is, or the first to another brain, and what came before it can still go with the next.
            if exchanges.first?.id == turn && !mustConfirm && !isEveryday { threadSawOthers = false }
            if result.sawOthers { threadSawOthers = true }
        }
        let earlierSawOthers = skill == nil && (ownThreadSawOthers ?? threadSawOthers)
        // Only the arguments each action declares: a brain is told those and no others.
        var tagged = MailRule.actions(in: reply, shown: visible,
                                      earlierTurnsSawOthers: mustConfirm || earlierSawOthers)
            .map(\.keepingDeclaredArguments)
            .map(vault.profiles.resolvingLabels(in:))
        // Its name and its day, from the person's own words where they say them.
        if isOwnWords {
            let checked = SaidDetails.check(tagged, against: question, now: Date(), calendar: .current)
            tagged = checked.actions
            result.refused += checked.refused
            if let note = checked.note { result.reply = SpokenYes.isOnlyAsking(question) ? note : result.reply + "\n\n" + note }
        }
        // Nothing they asked for is dropped without a word: a change that couldn't be read, or that the
        // family already has, says so under the answer.
        if let note = ProposalNotes.unread(reply.unreadActions) { result.refused.append(note) }
        let reminderTitles = visible.filter { $0.source == .reminders }.map(\.title)
        let sorted = RepeatedProposals.sorting(tagged, events: events, reminderTitles: reminderTitles, calendar: .current)
        result.refused += sorted.already
        // One for the home is filed by what it really asks for, so a lock can't pass as a light.
        var actions = await filedForHome(sorted.kept)
        // Told of a goal, what it proposes is checked for allergies, a child's portion and what isn't safe, before it can wait for a tap.
        if goalNote != nil {
            actions = actions.filter { action in
                guard let refusal = MealGoalCheck.refusal(of: action, book: vault.meals, profiles: vault.profiles, now: Date(), calendar: .current) else { return true }
                result.refused.append(refusal)
                return false
            }
        }
        if let skill {
            // A skill may only use the actions it was approved with, and its writes always wait for you.
            for action in actions where !skill.draft.tools.contains(action.tool) {
                result.refused.append(ProposalNotes.notInSkill(action, skill: skill.draft.name))
            }
            actions = actions.filter { skill.draft.tools.contains($0.tool) }
        }
        let proposer: Proposer = skill != nil ? .skill : settings.proposer
        // "No, make it 6pm": a change the previous answer proposed and still waiting is replaced by
        // the corrected one rather than left beside it (`WaitingReplacement`). Ask's own thread only.
        var replacing: [UUID: PendingAction.ID] = [:]
        if skill == nil, ownThreadSawOthers == nil, !history.isEmpty,
           let earlier = exchanges.last(where: { $0.result != nil })?.result?.proposed {
            let waiting = earlier.compactMap { id in pending.first { $0.id == id }.map { (id: $0.id, action: $0.action) } }
            replacing = WaitingReplacement.pairs(actions, waiting: waiting)
        }
        // The cards under the answer in date order, oldest first.
        for action in ProposedDate.sorted(actions) {
            // Each action may wait on the one before it.
            guard stillOpen(mark), isSameChat() else { throw LockedMeanwhile() }
            switch ActionValidator.decide(action, policy: vault.policy, from: proposer).waiting(ifAway: isAway) {
            case .run where skill == nil:
                do { result.done.append(try await perform(action, from: proposer, by: kind.name).message) } catch { result.refused.append(error.localizedDescription) }
            case .runAndTell where chat == nil:
                do {
                    let outcome = try await performMarked(action, from: proposer, by: kind.name)
                    if let old = replacing[action.id] { pending.removeAll { $0.id == old } }
                    let record = ActionRecord(tool: action.tool, by: kind.name)
                    update { $0.record(record) }
                    result.doneForYou.append(DoneForYou(summary: outcome.message, undo: outcome.undo, record: record.id, made: outcome.made))
                } catch {
                    result.refused.append(error.localizedDescription)
                }
            // Every change a private chat proposes waits for a tap, since it stays when the chat has gone.
            case .run, .runAndTell, .needsConfirmation:
                switch summary(for: action, askedBy: skill == nil ? "The AI" : "The skill") {
                case .success(let summary):
                    let waiting = PendingAction(action: action, summary: summary,
                                                from: skill.map { "Skill: " + $0.draft.name }, proposer: proposer,
                                                by: kind.name)
                    if let old = replacing[action.id] { pending.removeAll { $0.id == old } }
                    pending.append(waiting)
                    if chat != nil { privateChat?.proposed(waiting.id) }
                    result.proposed.append(waiting.id)
                case .failure(let refusal):
                    result.refused.append(refusal.reason)
                }
            case .denied(let reason):
                result.refuse(reason, changeIn: RefusedChangeWords.source(refusing: action, policy: vault.policy))
            }
        }

        guard stillOpen(mark), isSameChat() else { throw LockedMeanwhile() }
        var skills = SkillsProposed()
        update { skills = SkillBook.propose(reply.skills, into: &$0.skills) }
        result.proposedSkills = skills.kept
        result.skillLine = skills.line
        result.refused += skills.notes
        return result
    }

    /// In a UI test with a scripted brain, a cloud brain's answer comes from the script, so a flow
    /// can check what a cloud brain's proposals may do. No request is made. Everything around it is
    /// the real path: the key, the consent sheet and the host's check by `NetworkGuard` come first,
    /// and the reply goes on to `ActionValidator` as a cloud brain's (rules 2 and 4). The Sent log
    /// gets the line a real send would, in the throwaway vault a UI test runs with. Debug builds only.
    private func scriptedCloudReply(to request: URLRequest, prompt: String,
                                    networkGuard: NetworkGuard) throws -> (host: String, bytesSent: Int, reply: BrainReply)? {
        #if DEBUG
        guard isUITest, UITestBrain.mode == .scripted, let url = request.url, let host = url.host else { return nil }
        try networkGuard.check(url)
        return (host, request.httpBody?.count ?? 0, UITestBrain.reply(to: prompt))
        #else
        return nil
        #endif
    }

    // MARK: Consent before the first send off the device

    /// Waits for the consent sheet when this brain hasn't been agreed to, or would now see more
    /// than was agreed. Throws if you decline, or if nothing can show the sheet.
    /// - Parameter settings: the brain the send goes to: the feature's own, or one the user tapped.
    func requireConsent(from origin: ConsentOrigin?, settings: BrainSettings) async throws {
        guard vault.needsCloudConsent(for: settings),
              let summary = ConsentBook.summary(policy: vault.policy, settings: settings) else { return }
        guard let origin else { throw ConsentError.needed(summary.brain.name) }
        answerConsent(false)
        let agreed = await withCheckedContinuation { answer in
            consentRequest = ConsentRequest(summary: summary, origin: origin, answer: answer)
        }
        // Locked, or a setting changed while the sheet was open: what you agreed to isn't what would go.
        guard agreed, state == .unlocked,
              ConsentBook.summary(policy: vault.policy, settings: settings) == summary else {
            throw ConsentError.declined(summary.recipient)
        }
        update { $0.agree(to: summary) }
    }

    /// Checked again just before anything goes: a setting changed while the context was gathered
    /// mustn't send more than you agreed to.
    func checkConsentStillCovers(_ settings: BrainSettings) throws {
        guard vault.needsCloudConsent(for: settings) else { return }
        throw ConsentError.declined(ConsentBook.summary(policy: vault.policy, settings: settings)?.recipient ?? settings.kind.name)
    }

    /// Your answer on the consent sheet. Closing the sheet any other way counts as No.
    func answerConsent(_ agreed: Bool) {
        guard let request = consentRequest else { return }
        consentRequest = nil
        request.answer.resume(returning: agreed)
    }

    // MARK: Words Inglenook checked by itself

    /// Where Apple's model couldn't finish its check, the person reads the cleaned words and taps Send, each time. Throws
    /// if they don't, and nothing goes. Nothing happens for words Apple's model did check.
    func showStandIn(_ clean: CloudShielded, from origin: ConsentOrigin, to settings: BrainSettings) async throws {
        // Their own words go, and what was taken out is said under the answer. Anyone else's are read first (rule 8).
        guard clean.needsReading || (clean.usedStandIn && !vault.isAnAdultsPhone) else { return }
        let words = clean.words.toRead, mark = openMark
        if let standInSent, standInSent.words == words, standInSent.to == settings.kind { return }
        answerStandIn(false)
        // One sheet has to be gone before another can open.
        try await Task.sleep(for: .milliseconds(450))
        guard stillOpen(mark) else { throw LockedMeanwhile() }
        standInSeen = nil
        let send = await withCheckedContinuation { answer in
            let request = StandInRequest(words: words, recipient: settings.kind.noun, origin: origin, answer: answer)
            standInRequest = request
            // On a screen that can't show it, nothing goes and it says so, rather than wait for ever.
            Task {
                try? await Task.sleep(for: .seconds(4))
                guard standInRequest?.id == request.id, standInSeen != request.id else { return }
                answerStandIn(false)
            }
        }
        guard stillOpen(mark) else { throw LockedMeanwhile() }
        guard send || standInSeen != nil else { throw CloudShieldStop.modelFailed }
        guard send else { throw ConsentError.declined(settings.kind.noun) }
        standInSent = (words, settings.kind)
        try await Task.sleep(for: .milliseconds(450))
        guard stillOpen(mark) else { throw LockedMeanwhile() }
    }

    /// A known child's phone. Inglenook's own check never takes the place of Apple's there: nothing goes, and Apple's
    /// on-device AI answers (rule 8).
    var isAChildsPhone: Bool { vault.profiles.ownerProfile?.mayBeChild == true }

    /// The shield for a question in Ask: Inglenook's own check where Apple's can't finish, and the one detail an adult
    /// let go with this question.
    func askShield(_ shield: CloudShield, for turn: Exchange.ID?) -> CloudShield {
        guard !isAChildsPhone else { return shield }
        var shield = shield.withStandIn
        if lets(turn) { shield.letting = letGo?.detail }
        return shield
    }

    /// Whether an adult let a detail go with this question.
    func lets(_ turn: Exchange.ID?) -> Bool { turn != nil && letGo?.turn == turn && vault.isAnAdultsPhone }

    /// What an adult may send after all. A child is offered nothing.
    func heldBack(_ clean: CloudShielded?) -> [HeldDetail] { vault.isAnAdultsPhone ? clean?.held ?? [] : [] }

    /// The same question to the same AI, with the one detail the person tapped. For that question only.
    func askAgain(_ exchange: Exchange, sending detail: HeldDetail) async {
        guard vault.isAnAdultsPhone, let brain = exchange.brain, let files = filesToAskAgain(exchange, of: brain) else { return }
        await say(exchange.instruction ?? exchange.question, feature: exchange.feature, using: brain, files: files, about: exchange.subject, sending: detail)
    }

    /// The answer on that sheet. Closing it any other way is No.
    func answerStandIn(_ send: Bool) {
        guard let request = standInRequest else { return }
        standInRequest = nil
        request.answer.resume(returning: send)
    }

    /// As Inglenook locks.
    private func forgetStandIn() {
        answerStandIn(false)
        standInSent = nil
    }

    func withdrawConsent(for brain: BrainKind) {
        update { $0.withdrawConsent(for: brain) }
    }

    // MARK: Continue in Claude (roadmap 2.8)

    /// The latest question and the conversation, cut to what a cloud brain may see, for the user to
    /// share into the Claude app. Nil before the first question.
    /// Throws a `CloudShieldStop`, with nothing to share, when the shield can't pass the words.
    func handover() async throws -> Handover? {
        guard state == .unlocked, let last = exchanges.last(where: { !$0.pasted && $0.result?.staysHere != true }) else { return nil }
        let question = last.instruction ?? last.question
        let mark = openMark
        let items = await context(for: question).items
        guard stillOpen(mark) else { return nil }
        let made = try await Handover.make(question: question, conversation: conversation, context: items, policy: vault.policy,
                                           shield: vault.appShield(showsSources: true), questionTyped: last.feature == .ask && !last.handedOver,
                                           model: shieldStep)
        guard stillOpen(mark) else { return nil }
        return made
    }

    /// "Clean for Claude": words pasted or shared to Inglenook, with names, contact details and the
    /// like swapped for labels, for the person to read and then copy or share. Lines with a security
    /// code are left out first. Nothing goes anywhere until they do.
    func cleanedForClaude(_ text: String) async throws -> (clean: CloudShielded, leftOut: Int) {
        let screened = SecurityCodes.screen(text)
        let mark = openMark
        let clean = try await vault.appShield().withStandIn.clean(CloudWords(question: screened.text), model: shieldStep)
        guard stillOpen(mark) else { throw LockedMeanwhile() }
        return (clean, screened.leftOut)
    }

    /// The Sent log's line for cleaned words copied or shared. No contents.
    func recordCleaned(_ clean: CloudShielded, to destination: String) {
        recordSend(EgressRecord(host: destination, purpose: "Clean for Claude", sources: [], bytesSent: clean.words.question.utf8.count,
                                outcome: .handedOver, removed: clean.removed))
    }

    /// Claude's answer with the real words back. Family names always; the other labels are this clean's own.
    func restoredFromClaude(_ answer: String, _ clean: CloudShielded) -> String { clean.restoring.unmasking(answer) }

    /// Apple's on-device model for the shield's second step. In a UI test it finds nothing, so a flow
    /// runs the same on a simulator without the model.
    var shieldStep: (@Sendable (String) async throws -> ShieldModelResult)? {
        if isUITest { return { @Sendable _ in ShieldModelResult(found: []) } }
        guard let step = ShieldOnDevice.cloudStep else { return nil }
        let reads = shieldReads
        return { @Sendable text in
            let (known, turn) = reads.look(up: text)
            if let known { return known }
            let found = try await step(text)
            reads.keep(found, for: text, turn: turn)
            return found
        }
    }

    /// The labels the last hand-over carried, each with the words it stands for, to put back in the
    /// answer that is pasted. Kept across a lock with the conversation (`KeptThread.handedOver`):
    /// going to the Claude app usually locks Inglenook.
    @ObservationIgnored private var handedOverLabels: [String: String] = [:]

    /// Called once the share sheet says it shared. The Sent log gets where it went and the sources, no contents.
    /// If Inglenook locked while the share sheet was open, the line waits in memory until the next unlock.
    func recordHandover(_ handover: Handover, to destination: String) {
        let record = EgressRecord(host: destination, purpose: "Continue in Claude", sources: handover.sources,
                                  bytesSent: handover.text.utf8.count, outcome: .handedOver, removed: handover.removed)
        handedOverLabels = handover.labels
        recordSend(record)
    }

    /// Sent log lines, and how sends ended, that came while Inglenook was locked. No contents.
    @ObservationIgnored private var unloggedSends = UnloggedSends()

    /// The Sent log line for a send that has finished. One that finished after Inglenook locked waits
    /// in memory with the hand-overs', with no contents, and is written at the next unlock (rule 1).
    /// - Parameter plainPurpose: said in its place while locked, when the purpose names something of
    ///   the family's, such as a skill.
    func recordSend(_ record: EgressRecord, plainPurpose: String? = nil) {
        guard state == .unlocked else {
            // With something going on, the whole line is sealed beside what it finds.
            if awayWork.seal(.sent(record)) { return }
            unloggedSends.add(record, plainPurpose: plainPurpose)
            return
        }
        update { $0.record(record) }
    }

    /// Writes a send's line before it goes, marked as sending. Returns its id, for `finishSend`.
    @discardableResult
    func beginSend(_ record: EgressRecord, plainPurpose: String? = nil) -> UUID {
        var record = record
        record.outcome = .sending
        recordSend(record, plainPurpose: plainPurpose)
        return record.id
    }

    /// How a send ended: answered, refused, failed or timed out. Nil when the network guard stopped
    /// it, so nothing went and its line is taken out. Locked by then: held in memory, with no
    /// contents and no search words, until the next unlock.
    func finishSend(_ id: UUID, _ outcome: SendOutcome?, bytesSent: Int? = nil, searches: [String]? = nil) {
        guard state == .unlocked else {
            if awayWork.seal(.ended(id, outcome: outcome, bytes: bytesSent, searches: searches)) { return }
            unloggedSends.finish(id, outcome: outcome, bytesSent: bytesSent)
            return
        }
        update { $0.finishSend(id, outcome: outcome, bytesSent: bytesSent, searches: searches) }
    }

    /// Runs one send with its line in the Sent log written first and how it ended written after.
    func logged<T>(_ record: EgressRecord, plainPurpose: String? = nil,
                   _ send: () async throws -> T) async throws -> T {
        let id = beginSend(record, plainPurpose: plainPurpose)
        do {
            let result = try await send()
            finishSend(id, .answered)
            return result
        } catch {
            finishSend(id, SendOutcome.of(error))
            throw error
        }
    }

    private func logUnloggedSends() {
        guard state == .unlocked else { return }
        update {
            $0.dropOldSearchText()
            $0.madeByAI.dropOld()
            $0.visitors.dropOld(now: HomeClock.now, calendar: .current)
            $0.dropOldFoodPhotos(now: Date(), calendar: .current)
            $0.storyFriends.dropUnread(now: Date())
        }
        countHeldCosts()
        guard !unloggedSends.isEmpty else { return }
        var held = unloggedSends
        unloggedSends = UnloggedSends()
        update { held.write(into: &$0) }
    }

    /// Who a pasted change is about, checked against what Inglenook has read. A pasted answer can say
    /// anything, so a change to an event or reminder Inglenook can't find is refused, and a Confirm
    /// always shows the title. Photos are only cleared up from Clean up.
    private func pastedSummary(_ action: ProposedAction) -> Result<String, PastedRefusal> {
        switch action.tool {
        case "photos.delete", "photos.find":
            return .failure(PastedRefusal("Photos can't be changed from a pasted answer. Use Tidy up in Everyday"))
        default:
            return summary(for: action, askedBy: "Claude's answer")
        }
    }

    /// The words on a card under "Waiting for you". A change to something that already exists
    /// names it, read live: the Confirm tap is what rule 4 rests on, and "Delete an event" says
    /// nothing about which. A proposal naming something Inglenook can't find is refused, whoever
    /// made it: a brain, a skill, a pasted answer or an AI app on the Mac.
    func summary(for action: ProposedAction, askedBy who: String) -> Result<String, PastedRefusal> {
        // One that is bound to fail gets no Confirm.
        if let why = ActionValidator.unusable(action) { return .failure(PastedRefusal(why)) }
        let a = action.arguments
        func named(_ verb: String, _ ids: [String], _ one: String, _ many: String,
                   _ title: (String) -> String?) -> Result<String, PastedRefusal> {
            let titles = ids.compactMap(title)
            guard !ids.isEmpty, titles.count == ids.count else {
                return .failure(PastedRefusal("\(who) named \(ids.count == 1 ? "\(Self.article(one)) \(one)" : many) Inglenook can't find"))
            }
            return .success(ProposalSentence.naming(verb, titles, singular: one, plural: many))
        }
        switch action.tool {
        case "calendar.delete":
            return named("Delete", [a["eventID"] ?? ""], "event", "events") { id in
                self.events.first { $0.id == id }?.title ?? self.sources.eventTitle(id: id)
            }
        case "reminders.complete":
            return named("Tick off", [a["reminderID"] ?? ""], "reminder", "reminders") { id in
                self.reminders.first { $0.id == id }?.title ?? self.sources.reminderTitle(id: id)
            }
        case "calendar.deleteMany":
            return named("Delete", TidyRules.ids(a["eventIDs"]), "event", "events") { self.sources.eventTitle(id: $0) }
        case "reminders.deleteMany":
            return named("Delete", TidyRules.ids(a["reminderIDs"]), "reminder", "reminders") { self.sources.reminderTitle(id: $0) }
        case "calendar.deleteCalendars":
            return named("Delete", TidyRules.ids(a["calendarIDs"]), "calendar", "calendars") {
                self.sources.collectionTitle(id: $0, list: false)
            }
        case "reminders.deleteLists":
            return named("Delete", TidyRules.ids(a["listIDs"]), "list", "lists") {
                self.sources.collectionTitle(id: $0, list: true)
            }
        case CheckInChange.tool:
            return checkInProposal(action, askedBy: who)
        case ProfileBook.addTool:
            guard vault.profiles.resolve(a["person"] ?? "") != nil else {
                return .failure(PastedRefusal("\(who) named someone without a profile"))
            }
            guard FamilyProfile.Field(rawValue: (a["field"] ?? "").lowercased()) != nil else {
                return .failure(PastedRefusal("\(who) named a part of a profile Inglenook doesn't have"))
            }
            return .success(sentence(for: action))
        case MealProposal.planTool, MealProposal.recipeTool, MealProposal.shopTool:
            return mealProposal(action, askedBy: who)
        case CollectionBuild.tool:
            do {
                return .success(try CollectionBuild(from: a, profiles: vault.profiles).sentence)
            } catch {
                return .failure(PastedRefusal("\(who) \((error as? CollectionBuild.Problem)?.reason ?? "sent a collection Inglenook can't read")"))
            }
        case BuildTools.person:
            return personBuildSummary(action, askedBy: who)
        case VisitBuild.tool:
            return visitSummary(action, askedBy: who)
        case AimBuild.tool:
            return aimSummary(action, askedBy: who)
        case HomeTools.control, HomeTools.secure, HomeTools.automate:
            return homeCard(action)
        case BuildTools.chore:
            return choreBuildSummary(action, askedBy: who)
        case BuildTools.bill:
            return billBuildSummary(action, askedBy: who)
        case "calendar.create", "calendar.update":
            // A repeat Inglenook doesn't offer is refused here, with its reason, never guessed.
            let start = DeviceSources.date(a["start"])
            if case .failure(let refusal) = EventRepeat.proposed(a, start: start, updating: action.tool == "calendar.update") {
                return .failure(PastedRefusal(refusal.message))
            }
            if action.tool == "calendar.update", changeTitle(action) == nil {
                return .failure(PastedRefusal("\(who) named an event Inglenook can't find"))
            }
            return .success(sentence(for: action))
        case "reminders.update":
            guard changeTitle(action) != nil else { return .failure(PastedRefusal("\(who) named a reminder Inglenook can't find")) }
            return .success(sentence(for: action))
        default:
            return .success(sentence(for: action))
        }
    }

    private static func article(_ noun: String) -> String { noun.hasPrefix("e") ? "an" : "a" }

    struct PastedRefusal: Error {
        let reason: String
        init(_ reason: String) { self.reason = reason }
    }

    /// Claude's answer, pasted by the user. It becomes a turn in the thread, read by plain code, and
    /// every change it proposes waits under "Waiting for you" (`Proposer.pastedAnswer`).
    /// It is not added to the conversation the brain sees.
    func addPastedAnswer(_ text: String) {
        // The Claude app was given labels for names, numbers and the like: the real words go back here.
        let labels = handedOverLabels.merging(vault.nameMask.labels) { own, _ in own }
        let answer = PastedAnswer.parse(CloudShield.restoringInJSON(labels).unmasking(text))
        guard !answer.reply.isEmpty || !answer.actions.isEmpty else { return }
        // The Claude app saw profiles by label only, so names are put back here, on the device.
        var result = AskResult(reply: vault.policy.allows(.read, on: .profiles)
            ? vault.profiles.labels.restoringNames(in: answer.reply, people: vault.profiles.people)
            : answer.reply)
        for action in ProposedDate.sorted(answer.actions.map(\.keepingDeclaredArguments).map(vault.profiles.resolvingLabels(in:))) {
            if case .denied(let reason) = ActionValidator.decide(action, policy: vault.policy, from: .pastedAnswer) {
                result.refuse(reason, changeIn: RefusedChangeWords.source(refusing: action, policy: vault.policy))
                continue
            }
            switch pastedSummary(action) {
            case .success(let summary):
                pending.append(PendingAction(action: action, summary: summary,
                                             from: "Claude's answer you pasted", proposer: .pastedAnswer, by: "Claude"))
            case .failure(let refusal):
                result.refused.append(refusal.reason)
            }
        }
        exchanges.append(Exchange(question: "Pasted from the Claude app", result: result, pasted: true))
        threadTouchedAt = Date()
    }

    /// Runs a confirmed action. Says what happened, and whether it was refused or failed, so Today
    /// can give the warning haptic instead of the success one.
    /// - Parameter span: the button tapped on a change or delete of a repeating event. Nil takes
    ///   the first the card offers (`EventSpan.choices`): only this one, or this and later ones for
    ///   a change to how it repeats. Whatever a brain sent is replaced by the tap.
    func confirm(_ item: PendingAction, span: EventSpan? = nil) async -> (message: String, refused: Bool) {
        pending.removeAll { $0.id == item.id }
        if let names = item.ownShopping { return (shopAsAsked(names).words, false) }
        var action = item.action
        let choices = spans(for: item)
        if let chosen = span ?? choices.first {
            guard choices.contains(chosen) else { return ("That can't be done for this event, so nothing was changed.", true) }
            action = chosen.applied(to: action)
        }
        // Check again: the grant may have changed since the brain asked.
        if case .denied(let reason) = ActionValidator.decide(action, policy: vault.policy, from: item.proposer) {
            return (reason, true)
        }
        if action.isForHome { return await confirmAtHome(item) }
        do {
            return (try await performMarked(action, from: item.proposer, by: item.by).message, false)
        } catch {
            // Its card is there again, and says that there will be no copy.
            if error is NoCopyKept { pending.append(item) }
            return (error.localizedDescription, true)
        }
    }

    /// What a waiting change or delete may offer for a repeating event, read live: this one, this
    /// and later ones, or both. Empty for anything else.
    func spans(for item: PendingAction) -> [EventSpan] {
        let id = item.action.arguments["eventID"] ?? ""
        guard EventSpan.choices(for: item.action, repeats: false) != [] else { return [] }
        return EventSpan.choices(for: item.action, repeats: !id.isEmpty && eventRepeats(id: id))
    }

    /// The Clean up screen's button. It is the person's own tap, so it counts as the confirm that
    /// `photos.delete` always needs; the grant is still checked, and Photos then asks as well.
    func movePhotosToRecentlyDeleted(_ ids: [String]) async -> String {
        let action = ProposedAction(tool: "photos.delete", arguments: ["photoIDs": ids.joined(separator: ",")])
        if case .denied(let reason) = ActionValidator.decide(action, policy: vault.policy, from: .onDeviceBrain) { return reason }
        do { return try await perform(action).message } catch { return error.localizedDescription }
    }

    /// The Tidy screen's buttons. The person's own tap is the confirm these deletes always need; the
    /// grant is still checked, and EventKit then saves each batch with one commit.
    func tidy(_ tool: String, ids: [String]) async -> String {
        let key = ToolDescriptor.descriptor(tool)?.arguments.keys.first ?? "ids"
        let action = ProposedAction(tool: tool, arguments: [key: ids.joined(separator: ",")])
        if case .denied(let reason) = ActionValidator.decide(action, policy: vault.policy, from: .onDeviceBrain) { return reason }
        do { return try await perform(action).message } catch { return error.localizedDescription }
    }

    func skip(_ item: PendingAction) {
        pending.removeAll { $0.id == item.id }
    }

    /// Undoes a change made without asking, within `undoWindow`. Returns what happened.
    func undo(_ item: DoneForYou) async -> String {
        guard !undone.contains(item.id) else { return "Already undone." }
        guard Date().timeIntervalSince(item.date) <= Self.undoWindow, let step = item.undo else {
            return "This can no longer be undone here. Change it in the app it's in."
        }
        do {
            switch step {
            case .removeEvent(let id): try sources.removeEvent(id: id)
            case .removeSeries(let id): try sources.removeSeries(id: id)
            case .removeReminder(let id): try sources.deleteReminder(id: id)
            case .putBackEvent(let before): try sources.putBack(before)
            case .putBackReminder(let before): try sources.putBack(before)
            case .reopenReminder(let id): try sources.setReminder(id: id, done: false)
            case .restoreEvent(let copy, let kept): _ = try undoDelete(copy, kept: kept)
            case .forgetMemory(let id): update { $0.memory.removeAll { $0.id == id } }
            case .removeProfileTag(let profile, let field, let tag): update { $0.profiles.removeTag(tag, from: field, for: profile) }
            case .removeDish(let id): setMeals { $0.plan.remove(dish: id) }
            case .deleteRecipe(let id): deleteRecipe(id)
            case .removeGroceryItems(let ids): setMeals { $0.list.removeUnticked(ids) }
            case .restoreCollection(let id, let before):
                update { vault in
                    if let before { vault.collections.update(before) } else { vault.collections.delete(id) }
                }
            case .putHomeBack(let commands): try await putHomeBack(commands)
            case .restoreProfile(let id, let before):
                // Taking back your own profile, or whether it is an adult's, changes who you are.
                let mayGo = if let before { await mayMake(id, before.stage) } else { await mayDeleteProfile(id) }
                guard mayGo else { return before == nil ? deleteRefusal(id) : OwnerChange.refused }
                update { vault in
                    if let before {
                        if let index = vault.profiles.people.firstIndex(where: { $0.id == id }) { vault.profiles.people[index] = before }
                    } else {
                        _ = vault.profiles.remove(id)
                    }
                }
            }
        } catch {
            return error.localizedDescription
        }
        undone.insert(item.id)
        if let record = item.record { update { $0.markUndone(record) } }
        if let made = item.made { decideMade(made, .removed(.notWanted)) }
        Task { await refresh() }
        return "Undone."
    }

    func canUndo(_ item: DoneForYou, at now: Date = Date()) -> Bool {
        item.undo != nil && !undone.contains(item.id) && now.timeIntervalSince(item.date) <= Self.undoWindow
    }

    func clearActionLog() { update { $0.clearActionLog() } }

    /// - Parameters:
    ///   - proposer: who proposed it, so a fact to remember keeps where it came from (rule 6).
    ///   - by: the brain or app behind it, for the same.
    func perform(_ action: ProposedAction, from proposer: Proposer = .onDeviceBrain,
                         by: String? = nil) async throws -> (message: String, undo: UndoStep?) {
        let message: String
        var undo: UndoStep?
        switch action.tool {
        case "calendar.create":
            let made = try sources.createEvent(action.arguments, personTags: vault.personTags)
            message = made.message
            undo = made.id.map { made.repeats ? .removeSeries(id: $0) : .removeEvent(id: $0) }
        // Both always wait for a tap or the person's own yes. Only the yes offers Undo: the tap was the check.
        case "calendar.update":
            let changed = try sources.updateEvent(action.arguments)
            message = changed.message
            undo = changed.before.map { .putBackEvent($0) }
        case "reminders.update":
            let changed = try sources.updateReminder(action.arguments)
            message = changed.message
            undo = .putBackReminder(changed.before)
        case "calendar.delete":
            let id = action.arguments["eventID"] ?? ""
            let repeats = eventRepeats(id: id)
            // One with guests can't be put back as it was: iOS lets no app invite them again.
            let copy = repeats ? nil : sources.copyOfEvent(id: id).flatMap { $0.hadGuests ? nil : $0 }
            let gone = try deleteOneEvent(action, goesUnkept: saysNoCopyKept)
            message = gone.message
            undo = copy.map { .restoreEvent($0, kept: gone.kept) }
        case "reminders.create":
            let made = try sources.createReminder(action.arguments)
            message = made.message
            undo = .removeReminder(id: made.id)
        case "reminders.complete":
            message = try sources.completeReminder(action.arguments)
            undo = action.arguments["reminderID"].map { .reopenReminder(id: $0) }
        case "memory.save":
            let text = action.arguments["text"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !text.isEmpty else { throw DeviceSourceError.badArgument("fact") }
            // A fact is a sentence. A brain can't fill the vault, or tuck a page of text into every later question.
            guard text.count <= MemoryItem.maxBrainTextLength else {
                throw DeviceSourceError.invalid("That's too long to remember as one fact. Keep it to a sentence or two.")
            }
            guard vault.memory.filter({ $0.origin == .brain }).count < MemoryItem.maxBrainItems else {
                throw DeviceSourceError.invalid("Memory is full. Delete some facts in Settings, Privacy, What Inglenook knows, first.")
            }
            let item = MemoryItem(text: text, origin: .brain,
                                  source: LearningSource(proposer: proposer, fromMail: action.fromMail), learnedBy: by)
            update { $0.memory.append(item) }
            message = "Remembered: \(text)"
            undo = .forgetMemory(id: item.id)
        case ProfileBook.addTool:
            let added = try addToProfile(action, from: proposer, by: by)
            message = added.message
            undo = added.undo
        case MealProposal.planTool, MealProposal.recipeTool, MealProposal.shopTool:
            let made = try performMeal(action, by: by)
            message = made.message
            undo = made.undo
        case CollectionBuild.tool:
            let made = try performCollection(action)
            message = made.message
            undo = made.undo
        case BuildTools.person:
            let made = try performPersonBuild(action)
            message = made.message
            undo = made.undo
        case VisitBuild.tool: message = try performVisit(action)
        case AimBuild.tool: message = try performAim(action)
        case HomeTools.control, HomeTools.secure, HomeTools.automate:
            let made = try await performAtHome(action)
            message = made.message
            undo = made.undo
        case BuildTools.chore:
            let made = try await performChoreBuild(action)
            message = made.message
            undo = made.undo
        case BuildTools.bill:
            let made = try await performBillBuild(action)
            message = made.message
            undo = made.undo
        case "photos.find": message = try await photos.find(action.arguments)
        case "photos.delete": message = try await photos.delete(ids: Self.photoIDs(action.arguments))
        case "calendar.deleteMany": message = try await deleteSeveralEvents(TidyRules.ids(action.arguments["eventIDs"]))
        case "reminders.deleteMany": message = try await sources.deleteReminders(TidyRules.ids(action.arguments["reminderIDs"]))
        case "calendar.deleteCalendars":
            message = try await sources.removeCalendars(TidyRules.ids(action.arguments["calendarIDs"]), lists: false)
        case "reminders.deleteLists":
            message = try await sources.removeCalendars(TidyRules.ids(action.arguments["listIDs"]), lists: true)
        case OutgoingMessage.tool, OutgoingEmail.tool, InviteFile.tool, ShortcutLink.tool:
            message = try await handOff(action)
        case CheckInChange.tool:
            // Only reached after Confirm: the tool always waits (rule 4). The change runs as a trial.
            guard let id = action.arguments["checkInID"], let change = CheckInChange.parse(action.arguments) else {
                throw DeviceSourceError.badArgument("change")
            }
            // Who suggested it, for What Inglenook knows: the brain by name, or the app or answer it came from.
            let who = by.map(BrainKind.inSentence)
                ?? LearningSource(proposer: proposer, fromMail: action.fromMail).phrase
            if let problem = await startTrial(change, checkInID: id, suggestedBy: who) {
                throw DeviceSourceError.invalid(problem)
            }
            let ends = checkInTrial(id)?.ends(.current).formatted(date: .abbreviated, time: .omitted) ?? ""
            message = "Trying for \(CheckInTrial.days) days: \(change.label). On \(ends) Inglenook shows the counts before and after, to keep it or go back."
        default:
            throw DeviceSourceError.badArgument("action")
        }
        Task { await refresh() }
        return (message, undo)
    }

    // MARK: Profiles (roadmap 2.12)

    /// Adds a tag a brain proposed to a profile, keeping where it came from (rule 6). Reached only
    /// after `ActionValidator`, which follows the learning switches.
    private func addToProfile(_ action: ProposedAction, from proposer: Proposer,
                              by: String?) throws -> (message: String, undo: UndoStep?) {
        let a = action.arguments
        guard let profile = vault.profiles.resolve(a["person"] ?? "") else {
            throw ProfileError.noSuchPerson(a["person"] ?? "")
        }
        guard let field = FamilyProfile.Field(rawValue: (a["field"] ?? "").lowercased()) else {
            throw DeviceSourceError.badArgument("field")
        }
        var profiles = vault.profiles
        let tag = try profiles.addTag(a["text"] ?? "", to: field, for: profile.id,
                                      source: LearningSource(proposer: proposer, fromMail: action.fromMail), learnedBy: by)
        guard let tag else { return ("\(Possessive.of(profile.name)) \(field.phrase) already include that.", nil) }
        update { $0.profiles = profiles }
        return ("Added \u{201C}\(tag.text)\u{201D} to \(Possessive.of(profile.name)) \(field.phrase).",
                .removeProfileTag(profile: profile.id, field: field, tag: tag.id))
    }

    /// Lets cloud brains learn without asking, for facts and profiles together: What Inglenook
    /// knows has one switch for both.
    func setCloudMayLearn(_ on: Bool) {
        for id in [ConnectorID.memory, .profiles] {
            var grant = vault.policy.grant(for: id)
            grant.cloudMayAct = on
            update { $0.policy.set(grant, for: id) }
        }
    }

    // MARK: Find a time (roadmap 2.12)

    /// Free times for the people chosen, read live from the calendars and not kept. Empty when
    /// Calendars is off.
    func freeTimes(people: Set<String>, days: Int, minutes: Int, weekendsOnly: Bool,
                   dayStartHour: Int, dayEndHour: Int) -> [FreeTime] {
        guard state == .unlocked, vault.policy.grant(for: .calendar).access >= .read else { return [] }
        let now = Date()
        let end = Calendar.current.date(byAdding: .day, value: days, to: Calendar.current.startOfDay(for: now)) ?? now
        let events = withOwners(sources.events(from: now, to: end, personTags: vault.personTags, hidden: vault.hiddenCalendars.hidden))
        return FindATime.slots(in: events, people: people, from: now, to: end, minutes: minutes,
                               dayStartHour: dayStartHour, dayEndHour: dayEndHour, weekendsOnly: weekendsOnly,
                               calendar: .current, limit: 12)
    }

    /// Times an event that clashes could move to, for its person, from its own day to a week
    /// after. The days are read live, as a week Today pages to is, and nothing is kept (rule 6).
    /// Plain code: no brain, nothing leaves the device (rule 12).
    func clashMoves(for event: FamilyEvent) -> [FreeTime] {
        let now = Date(), calendar = Calendar.current
        let day = calendar.startOfDay(for: max(now, event.start))
        guard let end = calendar.date(byAdding: .day, value: 8, to: calendar.startOfDay(for: event.start)), end > day else { return [] }
        return FindATime.moves(for: event, in: events(from: day, to: end), now: now, calendar: calendar)
    }

    // MARK: Acting for you: Messages, Mail, invites and Shortcuts (roadmap 2.7)

    /// Fills in iOS's own sheet, or opens Mail or Shortcuts. Only reached after Confirm, since every
    /// one of these always waits for a tap (rule 4). Inglenook sends nothing itself.
    private func handOff(_ action: ProposedAction) async throws -> String {
        switch action.tool {
        case OutgoingMessage.tool:
            guard let draft = OutgoingMessage(arguments: action.arguments) else { throw DeviceSourceError.badArgument("message") }
            guard SystemHandOff.canSendText else {
                throw DeviceSourceError.invalid("Messages isn't available here. Send it from an iPhone or iPad that can send messages.")
            }
            outbound = Outbound(kind: .message(draft))
            return draft.namesToPick.isEmpty
                ? "Check the message, then tap Send."
                : "Choose \(Recipients.list(draft.namesToPick)) in the message, then tap Send."
        case OutgoingEmail.tool:
            guard let draft = OutgoingEmail(arguments: action.arguments) else { throw DeviceSourceError.badArgument("email") }
            if SystemHandOff.canSendMail {
                outbound = Outbound(kind: .email(draft))
                return "Check the email, then tap Send."
            }
            guard let url = draft.mailtoURL, await SystemHandOff.open(url) else {
                throw DeviceSourceError.invalid("There's no mail app set up here to write the email.")
            }
            return "The email is in your mail app. It goes when you send it there."
        case InviteFile.tool:
            guard vault.policy.allows(.read, on: .calendar) else {
                throw DeviceSourceError.invalid("Calendars are off in Inglenook, so there's no event to share. Turn them on in Settings, Connections.")
            }
            guard let id = action.arguments["eventID"], !id.isEmpty else { throw DeviceSourceError.badArgument("event") }
            // The day the invite is for, never the first day of a repeating event.
            let event = try sources.event(id: id, personTags: vault.personTags)
            finishOutbound()
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            outboundFolder = folder
            let file = folder.appendingPathComponent(InviteFile.fileName(for: event))
            let text = InviteFile.ics(for: event, uid: UUID().uuidString + "@inglenook", now: Date())
            #if os(iOS)
            try Data(text.utf8).write(to: file, options: [.atomic, .completeFileProtection])
            #else
            try Data(text.utf8).write(to: file, options: .atomic)
            #endif
            outbound = Outbound(kind: .invite(file))
            return "Pick who gets the invite for \(event.title)."
        case ShortcutLink.tool:
            // The validator has checked the list already; the name is taken from the list, as the user typed it.
            guard let name = vault.policy.allowedShortcut(named: action.arguments["name"] ?? ""),
                  let url = ShortcutLink.url(name: name) else {
                throw DeviceSourceError.invalid("Shortcuts may only run the Shortcuts on your list in Settings")
            }
            guard await SystemHandOff.open(url) else {
                throw DeviceSourceError.invalid("Shortcuts couldn't be opened here.")
            }
            return "Opened \u{201C}\(name)\u{201D} in Shortcuts."
        default:
            throw DeviceSourceError.badArgument("action")
        }
    }

    /// Called when the sheet closes, and on lock: the invite file goes with it.
    func finishOutbound() {
        if let folder = outboundFolder { try? FileManager.default.removeItem(at: folder) }
        outboundFolder = nil
    }

    /// The sentence on a proposal. An invite names its event, read live from Calendars (rule 6).
    /// A new event or reminder shows its day, start, end and the calendar or list it would go in.
    func sentence(for action: ProposedAction) -> String {
        if let change = changeSentence(action) { return change }
        if let card = WaitingCard.sentence(for: action, in: sources.newItemCollection(action, personTags: vault.personTags)) {
            return card
        }
        var event: FamilyEvent?
        if action.tool == InviteFile.tool, vault.policy.allows(.read, on: .calendar), let id = action.arguments["eventID"] {
            event = events.first { $0.id == id } ?? (try? sources.event(id: id, personTags: vault.personTags))
        }
        return OutboundSentence.describe(action, event: event) ?? Self.describe(action)
    }

    /// "Change Swimming: start to 2027-01-09T10:00". The event or reminder is named from what is
    /// already on screen, read live (rule 6), and only when its source may be read.
    private func changeSentence(_ action: ProposedAction) -> String? {
        changeTitle(action).map { "Change \(Self.clean($0)): \(Self.changes(action.arguments))" }
    }

    /// What the event or reminder to change is called now, on whatever day it is. Nil when it isn't there, or may not be read.
    private func changeTitle(_ action: ProposedAction) -> String? {
        switch action.tool {
        case "calendar.update":
            guard vault.policy.allows(.read, on: .calendar), let id = action.arguments["eventID"] else { return nil }
            return events.first { $0.id == id }?.title ?? sources.eventTitle(id: id)
        case "reminders.update":
            guard vault.policy.allows(.read, on: .reminders), let id = action.arguments["reminderID"] else { return nil }
            return reminders.first { $0.id == id }?.title ?? sources.reminderTitle(id: id)
        default:
            return nil
        }
    }

    /// What a change tool would change, in words.
    private static func changes(_ a: [String: String]) -> String {
        var parts: [String] = []
        if let title = a["title"], !title.isEmpty { parts.append("title to \u{201C}\(clean(title))\u{201D}") }
        if let start = a["start"], !start.isEmpty { parts.append("start to \(when(start))") }
        if let end = a["end"], !end.isEmpty { parts.append("end to \(when(end))") }
        if let due = a["due"], !due.isEmpty { parts.append("due to \(when(due))") }
        if let repeats = repeatWords(a) { parts.append(repeats) }
        return parts.isEmpty ? "nothing" : parts.joined(separator: ", ")
    }

    static func describe(_ action: ProposedAction) -> String {
        if let sentence = OutboundSentence.describe(action) { return sentence }
        let a = action.arguments
        switch action.tool {
        case "calendar.update": return "Change an event: \(changes(a))"
        case "reminders.update": return "Change a reminder: \(changes(a))"
        case "calendar.create":
            return WaitingCard.sentence(for: action, in: nil) ?? "Add event"
        case "calendar.delete": return "Delete an event"
        case "reminders.create": return WaitingCard.sentence(for: action, in: nil) ?? "Add reminder"
        case "reminders.complete": return "Tick off a reminder"
        case "memory.save": return "Remember: \(a["text"] ?? "?")"
        case ProfileBook.addTool:
            let field = FamilyProfile.Field(rawValue: (a["field"] ?? "").lowercased())?.phrase ?? clean(a["field"])
            return "Add \u{201C}\(clean(a["text"]))\u{201D} to \(clean(a["person"]))'s \(field)"
        case MealProposal.planTool:
            return "Plan \(clean(a["slot"])) on \(clean(a["day"])): \(clean(a["title"]))" + (a["person"].map { ", for \(clean($0))" } ?? "")
        case MealProposal.recipeTool: return "Save recipe: \(clean(a["title"]))"
        case CollectionBuild.tool: return "Build \(clean(a["person"]))'s collection: \(clean(a["name"]))"
        case BuildTools.person: return describePersonBuild(a)
        case VisitBuild.tool: return "Put down that \(clean(a["name"])) is coming on \(clean(a["day"]))"
        case AimBuild.tool: return "Start a family aim: \(clean(a["title"]))"
        case BuildTools.chore: return describeChoreBuild(a)
        case BuildTools.bill: return describeBillBuild(a)
        case MealProposal.shopTool:
            return (try? MealProposal.shopping(from: a)).map(MealProposal.shoppingSentence) ?? "Add to the shopping list"
        case "photos.find": return "Find photos: \(a["query"] ?? "?")"
        case "photos.delete": return PhotoCleanupRules.moveLabel(photoIDs(a).count)
        case "calendar.deleteMany": return "Delete " + TidyRules.count(TidyRules.ids(a["eventIDs"]).count, "event", "events")
        case "reminders.deleteMany": return "Delete " + TidyRules.count(TidyRules.ids(a["reminderIDs"]).count, "reminder", "reminders")
        case "calendar.deleteCalendars": return "Delete " + TidyRules.count(TidyRules.ids(a["calendarIDs"]).count, "calendar", "calendars")
        case "reminders.deleteLists": return "Delete " + TidyRules.count(TidyRules.ids(a["listIDs"]).count, "list", "lists")
        case CheckInChange.tool: return CheckInChange.parse(a).map { "Try for 7 days: \($0.label)" } ?? "Change a check-in"
        default: return action.tool
        }
    }

    /// "repeating every week until 30 June 2027", or "no longer repeating", for a brain's repeat.
    /// Nil for none, or for one that is refused.
    private static func repeatWords(_ a: [String: String]) -> String? {
        guard case .success(let repeats?) = EventRepeat.proposed(a, start: nil, updating: true) else { return nil }
        return repeats.repeats ? "repeating " + repeats.sentence() : "no longer repeating"
    }

    /// A proposal's start as people read it, "Thu 24 Dec, 22:00", in place of the form a brain
    /// writes it in. A date with no time shows the day only, and one that can't be read is shown as written.
    static func when(_ start: String?) -> String {
        ProposedDate.when(start)
    }

    /// A value a brain or an AI app wrote, on one line and cut short, so it can't pass itself
    /// off as more of the card.
    private static func clean(_ value: String?) -> String {
        value.map(ProposalSentence.clean) ?? "?"
    }

    static func photoIDs(_ arguments: [String: String]) -> [String] {
        (arguments["photoIDs"] ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    // MARK: Skills

    func setSkillStatus(_ id: Skill.ID, _ status: Skill.Status) {
        update { vault in
            guard let index = vault.skills.firstIndex(where: { $0.id == id }) else { return }
            if status == .approved && !SkillBook.problems(with: vault.skills[index].draft, policy: vault.policy).isEmpty { return }
            if status == .approved, vault.skills[index].status == .proposed {
                SkillBook.approve(id, now: Date(), in: &vault.skills)
            } else {
                vault.skills[index].status = status
            }
        }
    }

    /// Sets when a skill waiting for approval runs. It still waits for Approve.
    func setSkillSchedule(_ id: Skill.ID, _ schedule: SkillSchedule) {
        update { SkillBook.reschedule(id, to: schedule, in: &$0.skills) }
    }

    func deleteSkill(_ id: Skill.ID) {
        update {
            $0.skills.removeAll { $0.id == id }
            $0.tidyHomeRoutines()
        }
    }

    func runNow(_ skill: Skill) async -> String {
        if let result = await runHomeRoutine(skill) { return result.answer ?? result.problem ?? "" }
        do { try await agreeCost(brain(for: .skills), Self.costGuess(skill)) } catch { return error.localizedDescription }
        let result = await run(skill)
        return result.answer ?? result.problem ?? ""
    }

    private static func costGuess(_ skill: Skill) -> CostEstimate.Guess { CostEstimate.question(characters: skill.draft.instruction.count) }

    /// Runs a skill once and says what came of it: the answer, or why it couldn't run.
    private func run(_ skill: Skill) async -> SkillRunResult {
        // Marked as run before asking, so a failing skill doesn't retry on every refresh.
        update { vault in
            if let index = vault.skills.firstIndex(where: { $0.id == skill.id }) { vault.skills[index].lastRun = Date() }
        }
        // One that asks the home asks no brain.
        if let result = await runHomeRoutine(skill) { return result }
        do {
            let result = try await ask(skill.draft.instruction, fromSkill: skill)
            return .answered(skill, reply: result.reply, proposed: result.proposed.count, sentTo: result.sentTo, at: Date())
        } catch {
            return .failed(skill, problem: error.localizedDescription, at: Date())
        }
    }

    /// Skills run when the app is open and their time has passed. Their actions wait in Today for
    /// you, and Today shows what each said, or why it couldn't run, until Inglenook locks.
    private func runDueSkills() async {
        // `refresh` is called from many places and waits as it goes: one at a time, and each looked at again
        // just before it runs, so a skill is never sent twice.
        guard !runningSkills else { return }
        runningSkills = true
        defer { runningSkills = false }
        let mark = openMark
        for skill in SkillBook.due(vault.skills, now: Date(), calendar: .current) {
            guard stillOpen(mark) else { return }
            guard SkillBook.due(vault.skills, now: Date(), calendar: .current).contains(where: { $0.id == skill.id }) else { continue }
            // Nobody tapped for it, so it never goes past a spending limit. It stays due, and Today says it waits.
            // One that asks the home costs nothing.
            if vault.homeAbilities.routines[skill.id] == nil,
               let stop = costStop(CostJob(brain(for: .skills), guess: Self.costGuess(skill), byItself: true)) {
                if costs.saysOnce("skill \(skill.id)") {
                    SkillRuns.record(.failed(skill, problem: CostWords.waiting(stop, asker: vault.costAsker), at: Date()), in: &skillResults)
                }
                continue
            }
            let result = await run(skill)
            // Locked while it ran: what it said goes with the rest of what was in memory.
            guard stillOpen(mark) else { return }
            SkillRuns.record(result, in: &skillResults)
        }
    }

    /// What Today shows of the scheduled skills that ran since Inglenook was unlocked.
    var skillResultsShown: [SkillRunResult] {
        SkillRuns.shown(skillResults, skills: vault.skills)
    }

    func dismissSkillResult(_ id: Skill.ID) {
        skillResults.removeAll { $0.skillID == id }
    }

    // MARK: Connector for AI apps on this Mac

    /// Today's data for an AI app, built fresh for each request and never written to disk.
    /// Nil while Inglenook is locked.
    func connectorSnapshot(days: Int) async -> ConnectorSnapshot? {
        guard state == .unlocked else { return nil }
        let policy = vault.policy
        var snapshot = ConnectorSnapshot(enabled: vault.localConnectorEnabled, policy: policy, shield: vault.appShield(showsSources: true))
        guard snapshot.enabled else { return snapshot }
        // Not read is not free: the connector says so rather than "No events".
        if !sources.calendarAllowed { snapshot.unreadable.insert(.calendar) }
        if !sources.remindersAllowed { snapshot.unreadable.insert(.reminders) }
        if policy.grant(for: .calendar).access >= .read {
            let start = Calendar.current.startOfDay(for: Date())
            let end = Calendar.current.date(byAdding: .day, value: days, to: start) ?? start
            snapshot.events = vault.eventsForOthers(withOwners(sources.events(from: start, to: end, personTags: vault.personTags, hidden: vault.hiddenCalendars.hidden)))
        }
        if policy.grant(for: .reminders).access >= .read {
            snapshot.reminders = await sources.openReminders(personTags: vault.personTags, onlyMe: vault.onlyMe.calendars).filter { !$0.onlyMe }
        }
        if policy.grant(for: .memory).access >= .read {
            snapshot.memory = vault.memoryForOthers
        }
        if policy.grant(for: .profiles).access >= .read {
            snapshot.profiles = vault.profiles
        }
        return snapshot
    }

    /// An AI app's proposal always waits for you, whatever the approval choices say (rule 8).
    func queueFromConnector(_ action: ProposedAction) -> String {
        // Labels for people are put back here. One for a phone number or the like can't be: which one it
        // stood for isn't kept between an app's questions.
        guard !action.arguments.values.contains(where: CloudShield.holdsALabel) else {
            return "Not queued: a label such as [phone number 1] stands for a detail Inglenook kept back. Leave it out and try again."
        }
        let named = vault.nameMask.unmasking(action)
        let action = vault.profiles.resolvingLabels(in: named.keepingDeclaredArguments)
        // An AI app can't bury "Waiting for you" under proposals.
        guard pending.filter({ $0.proposer == .macApp }).count < Self.maxWaitingFromConnector else {
            return "Not queued: too many changes from AI apps are already waiting in Inglenook. Ask the family to confirm or skip them first."
        }
        switch summary(for: action, askedBy: "The AI app") {
        case .success(let summary):
            pending.append(PendingAction(action: action, summary: summary, from: "An AI app on this Mac", proposer: .macApp))
            return "Queued in Inglenook. The family will see it under Waiting for you and can confirm or skip it."
        case .failure(let refusal):
            return "Not queued: \(refusal.reason)."
        }
    }

    /// The most proposals from AI apps on the Mac that may wait at once.
    static let maxWaitingFromConnector = 20

    func recordConnector(tool: String, sources: [ConnectorID]) {
        guard !sources.isEmpty else { return }
        let record = EgressRecord(host: "AI app on this Mac", purpose: "Connector: \(tool)", sources: sources, bytesSent: 0,
                                  outcome: .handedOver)
        change { $0.record(record) }
    }

    /// Like update, without restarting the connector, for changes the connector itself makes.
    private func change(_ edit: (inout Vault) -> Void) {
        edit(&vault)
        persist()
    }

    #if os(macOS)
    @ObservationIgnored private var connectorServer: LineSocketServer?

    /// Inside the app's sandbox folder. inglenook-mcp looks here by default.
    static var connectorSocketPath: String { NSHomeDirectory() + "/hb.sock" }

    private(set) var connectorError: String?

    /// Listens only while Inglenook is unlocked and the user has switched the connector on.
    func syncConnector() {
        let wanted = state == .unlocked && vault.localConnectorEnabled && !isUITest
        if wanted, connectorServer == nil {
            let source = AppConnectorSource(model: self)
            let server = LineSocketServer(path: Self.connectorSocketPath) { line in
                await MCPHandler(source: source).handle(line)
            }
            do {
                try server.start()
                connectorServer = server
                connectorError = nil
            } catch {
                connectorError = "Couldn't start the connector: \(error)"
            }
        } else if !wanted, let server = connectorServer {
            server.stop()
            connectorServer = nil
        }
    }

    var connectorRunning: Bool { connectorServer?.isRunning ?? false }
    #else
    func syncConnector() {}
    #endif
}

#if os(macOS)
/// Locks Inglenook when the Mac sleeps, its screen sleeps or locks, or another user switches in.
enum MacLock {
    @MainActor
    static func watch(_ lock: @escaping @MainActor () -> Void) async {
        let workspace = NSWorkspace.shared.notificationCenter
        let names = [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification,
                     NSWorkspace.sessionDidResignActiveNotification]
        await withTaskGroup(of: Void.self) { group in
            for name in names {
                group.addTask {
                    for await _ in workspace.notifications(named: name).map({ _ in () }) { await lock() }
                }
            }
            // The lock screen itself, which the workspace doesn't report.
            group.addTask {
                let locked = Notification.Name("com.apple.screenIsLocked")
                for await _ in DistributedNotificationCenter.default().notifications(named: locked).map({ _ in () }) {
                    await lock()
                }
            }
        }
    }
}

/// Connects the MCP handler to the app. AppModel is main-actor isolated, so each call hops there.
struct AppConnectorSource: ConnectorSource {
    let model: AppModel

    func snapshot(days: Int) async -> ConnectorSnapshot? { await model.connectorSnapshot(days: days) }
    func queue(_ action: ProposedAction) async -> String { await model.queueFromConnector(action) }
    func record(tool: String, sources: [ConnectorID]) async { await model.recordConnector(tool: tool, sources: sources) }
}
#endif
