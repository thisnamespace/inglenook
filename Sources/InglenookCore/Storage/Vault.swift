import Foundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

/// Everything Inglenook keeps between launches. Calendar and reminder data are not copied in:
/// they are read live from the device each time.
public struct Vault: Codable, Sendable, Equatable {
    public static let currentVersion = 1
    public static let maxLedgerRecords = 500
    /// Inglenook reads the last 30 days of mail, so this many ids covers a busy inbox.
    public static let maxHandledMailIDs = 2000

    public var version: Int
    public var policy: AccessPolicy
    /// The Standard brain: the one every feature uses unless it has a brain of its own.
    public var brain: BrainSettings
    /// The brain chosen for a feature in place of Standard, by `BrainFeature` raw value. Empty on
    /// an older vault, so every feature uses Standard as before. Read it with `brain(for:)`.
    public private(set) var brainChoices: [String: BrainChoice] = [:]
    /// The models each provider listed at the last key check, by brain, offered for each feature.
    /// Model names only, never the key.
    public private(set) var brainModels: [String: [String]] = [:]
    public var homeAssistantHost: String
    /// The long-lived access token for the user's Home Assistant. In the vault, so only readable
    /// while unlocked, and it belongs to this device: an encrypted copy never carries it.
    public var homeAssistantToken: String = ""
    /// Calendar or reminder list identifier mapped to a family member's name: someone in People, whose page it is on
    /// (`PeopleList.swift`). Change whose one is with `setPerson(_:ofCalendar:)`.
    public var personTags: [String: String]
    public var skills: [Skill]
    public var memory: [MemoryItem]
    public internal(set) var ledger: [EgressRecord]
    /// When the Sent log was last cleared, so it can say "Cleared on 20 December 2026". It belongs to
    /// this device, like the log.
    public internal(set) var ledgerClearedAt: Date?
    /// When an encrypted copy was last saved from this device, for Settings to show and to suggest
    /// another now and then. It belongs to this device: a copy doesn't carry it.
    public var lastEncryptedCopyAt: Date?
    /// Web search: whether it is on, its caps and today's count (Michael's decisions of 25 Dec 2026).
    public var webSearch: WebSearchSettings = .off
    /// Changes made without asking, newest first. No titles or names (rule 6).
    public private(set) var actionLog: [ActionRecord]
    /// Mac only: lets AI apps on this Mac, such as Claude Desktop, use Inglenook as a connector.
    /// They see each source at its cloud visibility, as a cloud brain would. Off by default.
    public var localConnectorEnabled: Bool
    /// What may show outside Inglenook's lock: the morning notification, the widget and Siri. Off by default.
    public var briefing: BriefingSettings
    /// Reads answers in Ask aloud with the voice on this device. Off by default.
    public var readAnswersAloud: Bool
    /// The voice answers are read in, and where the speaking mark rests.
    public var voice: VoiceSettings
    /// Ids of emails the user has added from or skipped, newest first, so they aren't offered again.
    /// The only thing from mail the vault keeps: never a sender, subject, snippet or draft (rule 6).
    public private(set) var handledMailIDs: [String]
    /// The Gmail sign-in and the senders to look out for (`MailAccount`). Empty until the user signs in, and
    /// listed in Settings, Connections, Gmail (rule 6). The sign-in belongs to this device.
    public var mail: MailAccount = .none
    /// Who to put in the Shortcuts app's Email automation, and when the last email came (`EmailWatch`). No brain
    /// sees it. Listed in What Inglenook knows (rule 6).
    public var emailWatch: EmailWatch = .none
    /// What follows the day in a spoken morning: how many headlines, and the podcasts to play next (`MorningExtras`).
    /// Never a headline. Listed in What Inglenook knows (rule 6).
    public var mornings: MorningExtras = .none
    /// Which nudges to send, worded at the briefing level. All off by default.
    public var nudges: NudgeSettings
    /// Opaque keys of nudges already sent, so none repeats. No titles or names.
    public var nudgeHistory: NudgeHistory
    /// Takes where each photo was taken out of the copies Inglenook shares. On by default; the only thing
    /// about photos the vault keeps.
    public var removeLocationWhenSharing: Bool
    /// Questions Inglenook asks on the days they apply, and what was answered. None by default.
    public var checkIns: [CheckIn]
    public var checkInLog: CheckInLog
    /// How long check-in history is kept. A year unless the user chooses otherwise.
    public var checkInHistory: CheckInHistoryLength
    /// The Extra support add-on: which of its features are on. Off on a fresh install.
    public var extraSupport: ExtraSupport
    /// Finished Sit with me sessions, newest first: the task, the time planned and taken, and a
    /// note if one was given. Listed in the Sit with me screen, where each can be deleted.
    public var sitSessions: [SitSession]
    /// A check-in's id to the date until which its suggestion stays away, after Not now.
    public var suggestionSkips: [String: Date]
    /// Changes being tried for 7 days, one per check-in, with what to go back to. Listed in What
    /// Inglenook knows.
    public var checkInTrials: [CheckInTrial]
    /// The timer running on a to-do, if any. Holds the to-do's id, never its title.
    public var taskTimer: TaskTimer?
    /// Brains off the device the user has agreed to send to, with what each was shown. Withdrawn
    /// in Settings, AI. No text, no names.
    public private(set) var cloudConsents: [CloudConsent]
    /// API keys for Claude, ChatGPT and Gemini, by brain. Sealed with the rest of the vault, so
    /// they can only be read after Face ID, Touch ID or the passcode, like everything else here.
    public private(set) var brainKeys: [String: String]
    /// Whose key pays, this person's own or the family's, and what this phone spent on the family's this month
    /// (`FamilyKeyHere`). The family's key itself is in `family`. On this device only. Listed in What Inglenook knows (rule 6).
    public var familyKey: FamilyKeyHere = .none
    /// Identifiers of the calendars and reminder lists the user says people outside the family
    /// add to. iOS can't tell Inglenook which lists are shared, so the user marks them. What is
    /// in them counts as other people's words: a brain shown one has its actions wait (rule 4).
    public var sharedWithOthers: Set<String>
    /// Family profiles, and the home area, travel and budget for days out. Empty by default.
    /// Listed in Settings, People and invites and What Inglenook knows, where each can be edited or deleted (rule 6).
    public var profiles: ProfileBook
    /// The private half of Capture's inbox key (`CaptureInbox`), while Capture is on. Its public half
    /// sits in the app group for the share extension; only this one opens what it sealed.
    public var captureInboxKey: Data?
    /// Home and travel: which app opens each journey, how the family usually travels, the margin,
    /// and home if the user saves it as a starting point. Home is listed there, to change or delete.
    public var travel: TravelSettings
    /// How we get there: the ways the family has told Inglenook, by place, and the person's own National Rail key
    /// (`WayBook`). No brain sees it. A copy carries the ways and never the key. Listed in What Inglenook knows (rule 6).
    public var ways: WayBook = .empty
    /// Choices about the app itself: when it locks, and whether the first-run list is put away.
    public var app: AppSettings
    /// Calendar, Week names: names that take turns week by week, such as "Week A" and "Week B". Off by default.
    public var weekCycle: WeekCycle
    /// To do, Chore stars and rewards: awards, goals and who collects them. Off by default, and no
    /// brain sees it. Travels to a new phone.
    public var stars: StarBook = .off
    /// The stickers children pick for their chores, their themes and their paths to a reward. Off by
    /// default, and no brain sees it. Listed in What Inglenook knows (rule 6). Change `stars` through
    /// `setStars`, so the two stay in step.
    public var stickers: StickerBook = .off
    /// Something to do together, and the days it was done (`AimBook`): one total for the family, never a figure
    /// for a person or from Apple Health. None on a fresh install, and no brain sees it. Listed in What Inglenook
    /// knows (rule 6). It travels to a new phone, but not what shows on this one's Board or is offered here.
    public var aims: AimBook = .empty
    /// The house: what runs out and what needs replacing, where the washing dries and whose turn a chore is
    /// (`HouseBook`). Empty on a fresh install, and no brain sees it. Listed in What Inglenook knows (rule 6).
    public var house: HouseBook = .empty
    /// Steps together (Michael's decision, 30 Dec 2026): which adults this phone shares its steps with, and what
    /// others shared with it today (`StepsTogether`), deleted at midnight. On this device only: never in a copy, an
    /// own-device section, iCloud or outside the lock, and shown to no brain. Listed in What Inglenook knows (rule 6).
    public var stepsTogether: StepsTogether = .off
    /// Each child's firsts, and questions to ask the health visitor, the nursery or the doctor (`FirstsBook`), for the
    /// parents. No brain, AI app, home, Board, widget or notification sees any of it, and nothing is learned from it.
    /// An encrypted copy carries it; an own-device section never does. Listed in What Inglenook knows (rule 6).
    public var firsts: FirstsBook = .empty
    /// One person's books and what they thought of them (`MyBooks`): theirs, and not the family's. No brain is shown them
    /// but for a question about books, at the level chosen, which starts off. It goes to the same person's own devices and
    /// into an encrypted copy, and shows only to the person it belongs to. Listed in What Inglenook knows (rule 6).
    public var books: MyBooks = .empty
    /// Stories (`StoryBook`): a gentle timeline for a child, for you or for the family, with a picture only ever named
    /// and never copied. Where it may go is as for `firsts`. Listed in What Inglenook knows (rule 6).
    public var stories: StoryBook = .empty
    /// One question a week, for the adult whose device this is: when it is asked, and last week's answer until it has
    /// been asked whether it helped (`NextWeekBook`). On this device only: a copy never carries it. Listed in What
    /// Inglenook knows (rule 6).
    public var nextWeek: NextWeekBook = .off
    /// Events deleted in Inglenook, for 30 days, so they can be put back (`DeletedEvents`). On this device only, and no
    /// brain sees them. Listed in What Inglenook knows (rule 6).
    public var deletedEvents: DeletedEvents = .empty
    /// Everything else deleted in Inglenook, for the same 30 days (`DeletedThings`, 2 Jan 2027). On this device only, and no
    /// brain sees it. Listed in What Inglenook knows (rule 6).
    public var deletedThings: DeletedThings = .empty
    /// Story friends: characters a child made up, in their own words, each with a sealed drawing beside the vault
    /// (`StoryFriends`). On this device only, and no brain is shown one. Listed in What Inglenook knows (rule 6).
    public var storyFriends: StoryFriends = .empty
    /// Days out: where the family went, who went and how each liked it, and ideas passed over. No
    /// brain sees it. Listed in What Inglenook knows and on each person's page (rule 6).
    public var outings: OutingBook = .empty
    /// Wish lists: what each person would like, the most they'd pay and the prices seen. No brain sees it.
    /// Listed in What Inglenook knows and on each person's page (rule 6).
    public var wishes: WishBook = .empty
    /// Settings, AI, What is taken out: what the shield does with each kind of detail and with the
    /// family's own words before anything goes to a brain off the device (`CloudShield`).
    public var shield: ShieldRules = .standard
    /// Words the user marked as places, so web search's shield doesn't take them for names (`PlaceWords`).
    /// Mark one with `markPlace`. Listed in What Inglenook knows, to delete (rule 6).
    public var placeWords: PlaceWords = .none
    /// What brains on the user's own keys have cost by day and by what it was for, and the limits on it (`CostBook`).
    /// Times, tokens and amounts, and never a word of a question. Listed in What Inglenook knows, with Clear (rule 6).
    public var costs: CostBook = .empty
    /// Choose the model for me (`ModelSizing`): the companies it is on for, the model for each size, and counts by kind of
    /// job, never a question. Off by default. On this device only. Listed in What Inglenook knows, with Clear (rule 6).
    public var sizing: ModelSizing = .off
    /// Bills and renewals: what Inglenook adds to a reminder in its due lists, such as the kind, the
    /// price and the notice, by the reminder's identifier. Never its title or date, which stay in
    /// Reminders. No brain sees it. Listed in What Inglenook knows, and deleted once the reminder
    /// is gone (rule 6).
    public var due: [String: DueExtras] = [:]
    /// When each bill's reminder was first not found, so its note goes a week later (`MissingFor`).
    public var dueMissing: [String: Date] = [:]
    /// The same for each event someone was chosen for, by `EventOwner.event`.
    public var eventOwnersMissing: [String: Date] = [:]
    /// The bills' reminders, chosen events and people this device has seen for itself, as identifiers, so
    /// it never forgets an entry only because its reminder or event hasn't come here (`SeenHere`).
    /// Belongs to this device, and each goes with the entry it is for.
    public var seenHere: SeenHere = .nothing
    /// Money, Money lock: with it, what each bill costs is in a locked file of its own and not in
    /// `due`. Nil when it is off. Belongs to this device, whose Keychain has half of the key.
    public var moneyLock: MoneyLock?
    /// Each month's totals by category and the budgets, when the person keeps them (`MoneyMonths`): never a
    /// payment. With the money lock on they are in its file, and any here wait, out of sight, until it opens.
    /// No brain sees them, and they aren't in `OwnDeviceSection`. Listed in What Inglenook knows (rule 6).
    public var moneyMonths: MoneyMonths = .empty
    /// The day of the month for "Time to share a statement", or off. Never money.
    public var statementReminder: StatementReminder = .off
    /// Opens the collection pictures kept beside the vault (`SealedPicture`). Made with the first one.
    public var pictureKey: Data?
    /// When each picture file no item has was first seen, so it goes a week later (`PictureTidying`).
    public var unusedPictures: [UUID: Date] = [:]
    /// Company logos, while the person has them on: the key to the file and how the last run went (`CompanyLogosState`).
    /// This device's own: a copy never carries it. Listed in What Inglenook knows (rule 6).
    public var companyLogos: CompanyLogosState?
    /// The sites a collection's pictures may come from, each agreed to by name (`PictureSites`). On this device
    /// only: a copy never carries it. Listed in Settings, Connections, Product pictures (rule 6).
    public var pictureSites: PictureSites = .none
    /// The parts of this vault a version of Inglenook couldn't read all of (`VaultLoss.sections`). The file
    /// they were in is kept beside this one, and brought back by a version that can (`VaultOpening`).
    public var unreadSections: [String] = []
    /// Their names, for the notice on Today.
    public var unreadNames: [String] { unreadSections.compactMap { VaultLoss.sections[$0] } }
    /// Meals and groceries: recipes, the week's meals, the grocery list, the cupboard and the shop
    /// rules. Empty by default. Listed in Meals, Recipes and choices and What Inglenook knows (rule 6).
    public var meals: MealBook
    /// Where you were when Inglenook locked, put back and deleted after Face ID, or thrown away after a
    /// day. Photo ids and ticks only. Listed in What Inglenook knows while it waits (rule 6).
    public var keptPlace: KeptPlace?
    /// The conversation in Ask and the changes waiting for a tap, kept as Inglenook locks for as long
    /// as Settings says (`AppSettings.keepConversations`), then deleted. Never set with "Until
    /// Inglenook locks". Listed in What Inglenook knows, with Clear (rule 6).
    public var keptThread: KeptThread?
    /// What finished or stopped while the person was away and hasn't been looked at, for three days at most
    /// (`KeptAway`). On this device only: a copy never carries it. Listed in What Inglenook knows, with Clear (rule 6).
    public var away: KeptAway = .nothing
    /// Past conversations in Ask, for as long as Settings says, and what tidying has learned about
    /// them. Listed in Ask, Past conversations and What Inglenook knows, to open or delete (rule 6).
    public var conversations = ConversationShelf()
    /// Settings, Calendars, Hidden in Inglenook: subscribed calendars that hold the same events as
    /// another, such as a second holiday calendar, shown only through the one kept. Calendar
    /// identifiers only, each with Show again there (rule 6). Nothing in Calendar changes.
    public var hiddenCalendars: HiddenCalendars = .none
    /// Who an event is for, chosen on its screen when its calendar is no one's: the event's
    /// identifier (with the day, for one day of a repeating event) and a profile, nothing else of
    /// the event. Listed in What Inglenook knows, and deleted with the event in Inglenook, or a week
    /// after it has gone from the calendar (rule 6).
    public var eventOwners: EventOwners = .none
    /// Calendars, lists and single things that are Only me (`OnlyMe`): identifiers and marks, never
    /// words. Listed in Settings, Privacy, Only me, to change or delete (rule 6).
    public var onlyMe: OnlyMe = .none
    /// Gift ideas, yours alone: never shared with family joining or shown to a brain, and nothing of
    /// them outside the lock (`GiftBook`).
    public var gifts: GiftBook = .empty
    /// People who visit, and when they are coming (`VisitorBook`). Kept apart from `profiles`, on this device
    /// only, and shown to no brain. Listed in What Inglenook knows, to change or delete (rule 6).
    public var visitors: VisitorBook = .empty
    /// The calendar the family shares, what the family sees in place of an event of yours, and the rest of what is
    /// chosen for the days that matter (`DaysThatMatter`). Never an event's title. Listed in What Inglenook knows (rule 6).
    public var daysThatMatter: DaysThatMatter = .none
    /// What each person has and wants (`CollectionBook`). "Bought" marks are yours alone.
    public var collections: CollectionBook = .empty
    /// Steps and standing: the goal, the afternoon nudge and the reminders to stand (`MovementSettings`).
    /// Never a figure. On this device only: a copy never carries it. Listed in What Inglenook knows (rule 6).
    public var movement: MovementSettings = .off
    /// What was chosen for each card on Home: more, less, always or never (`HomeLayout`). On this device
    /// only: a copy never carries it. Listed in What Inglenook knows once something is (rule 6).
    public var homeLayout: HomeLayout = .standard
    /// Which kinds of card on Home are opened, by weekday and part of the day, and what was learned from that
    /// (`HomeHabits`). Counts only. On this device only: a copy never carries it. Listed in What Inglenook knows (rule 6).
    public var homeHabits: HomeHabits = .empty
    /// What this person has a hand with; the rest is out of sight (`WhatIUse`). On this device only, as `homeLayout`
    /// is, and listed the same way (rule 6). Everything shows until something is chosen.
    public var whatIUse: WhatIUse = .everything
    /// What Home has offered, one new thing at a time, and what was said (`NextThingBook`). On this device only: a copy
    /// never carries it. Listed in What Inglenook knows once there is one (rule 6).
    public var nextThings: NextThingBook = .none
    /// Food photos: the meals logged, by name and mark, and the Claude model to ask (`FoodPhotoBook`). Never a
    /// picture or a figure. On this device only: a copy never carries it. Listed in What Inglenook knows (rule 6).
    public var foodLog: FoodPhotoBook = .empty
    /// A health plan: the goal, the weekly targets and what was chosen with them (`HealthPlanSettings`).
    /// Never a figure from Apple Health. On this device only, as `movement` is, and listed the same way.
    public var healthPlan: HealthPlanSettings = .off
    /// One adult's home workouts: the kit, the plan and what was recorded (`WorkoutBook`). On this device only, and
    /// listed the same way.
    public var workouts: WorkoutBook = .empty
    /// What AI added, to look over, and what the family's decisions teach it (`MadeByAIBook`).
    public var madeByAI = MadeByAIBook()
    /// The family this device joined, and what it shares (stage 3, switched off in this build).
    /// Nil until a family is started or joined. This device's own: a copy never carries it.
    public var family: FamilyState?
    /// The link with the family's own Home Assistant (`HomeLinkState`), hidden in this build. Nil until a
    /// home is linked. This device's own: a copy never carries its keys. Listed in What Inglenook knows (rule 6).
    public var homeLink: HomeLinkState?
    /// This person's own devices kept in step through their own iCloud (stage 3, switched off in
    /// this build). Nil until switched on. This device's own: a copy never carries it.
    public var ownDevices: OwnDeviceState?
    /// Sharing the setup between this person's devices: whether AI keys are shared, and the setup set aside for
    /// 7 days (`SetupAside`). Listed in What Inglenook knows, with a way to delete it (rule 6).
    public var setupHere: SetupHere = .none

    public init(
        policy: AccessPolicy = AccessPolicy(),
        brain: BrainSettings = .onDevice,
        homeAssistantHost: String = "",
        personTags: [String: String] = [:],
        skills: [Skill] = [],
        memory: [MemoryItem] = [],
        ledger: [EgressRecord] = [],
        localConnectorEnabled: Bool = false,
        briefing: BriefingSettings = .off,
        readAnswersAloud: Bool = false,
        voice: VoiceSettings = .automatic,
        nudges: NudgeSettings = .off,
        nudgeHistory: NudgeHistory = .empty,
        removeLocationWhenSharing: Bool = true,
        checkIns: [CheckIn] = [],
        checkInLog: CheckInLog = .empty,
        taskTimer: TaskTimer? = nil,
        checkInHistory: CheckInHistoryLength = .oneYear,
        extraSupport: ExtraSupport = .off,
        sitSessions: [SitSession] = [],
        suggestionSkips: [String: Date] = [:],
        profiles: ProfileBook = .empty,
        travel: TravelSettings = .standard,
        app: AppSettings = .standard,
        weekCycle: WeekCycle = .off,
        meals: MealBook = .empty
    ) {
        self.version = Vault.currentVersion
        self.policy = policy
        self.brain = brain
        self.homeAssistantHost = homeAssistantHost
        self.personTags = personTags
        self.skills = skills
        self.memory = memory
        self.ledger = ledger
        self.actionLog = []
        self.localConnectorEnabled = localConnectorEnabled
        self.briefing = briefing
        self.readAnswersAloud = readAnswersAloud
        self.voice = voice
        self.handledMailIDs = []
        self.nudges = nudges
        self.nudgeHistory = nudgeHistory
        self.removeLocationWhenSharing = removeLocationWhenSharing
        self.checkIns = checkIns
        self.checkInLog = checkInLog
        self.checkInHistory = checkInHistory
        self.extraSupport = extraSupport
        self.sitSessions = sitSessions
        self.suggestionSkips = suggestionSkips
        self.checkInTrials = []
        self.taskTimer = taskTimer
        self.cloudConsents = []
        self.brainKeys = [:]
        self.sharedWithOthers = []
        self.profiles = profiles
        self.captureInboxKey = nil
        self.travel = travel
        self.app = app
        self.weekCycle = weekCycle
        self.meals = meals
    }

    enum CodingKeys: String, CodingKey, CaseIterable {
        case version, policy, brain, brainChoices, brainModels, homeAssistantHost, personTags, skills, memory, ledger, ledgerClearedAt, lastEncryptedCopyAt, localConnectorEnabled, briefing
        case readAnswersAloud, handledMailIDs, nudges, nudgeHistory, actionLog
        case removeLocationWhenSharing, voice, checkIns, checkInLog, checkInHistory, extraSupport, sitSessions, suggestionSkips, cloudConsents, brainKeys, sharedWithOthers, homeAssistantToken
        case captureInboxKey
        case taskTimer, checkInTrials, profiles, travel, weekCycle, stars, meals, keptPlace, keptThread, hiddenCalendars, eventOwners, due, moneyLock, pictureKey, unusedPictures, pictureSites, unreadSections, dueMissing, shield, outings
        case app, webSearch, collections, gifts, onlyMe, conversations, madeByAI, visitors, wishes
        case family, ownDevices, eventOwnersMissing, seenHere, movement
        case moneyMonths, statementReminder, homeLayout, foodLog, healthPlan, stickers, homeLink, aims, stepsTogether
        case mail, companyLogos, placeWords, costs, sizing, firsts, nextWeek, daysThatMatter, books, stories
        case house, emailWatch, mornings, ways, whatIUse, familyKey, homeHabits, away, setupHere
        case deletedEvents
        case deletedThings
        case storyFriends, workouts, nextThings
    }

    /// Fields added after the first release are optional, so older vault files still open.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? Vault.currentVersion
        policy = try c.decodeIfPresent(AccessPolicy.self, forKey: .policy) ?? AccessPolicy()
        brain = try c.decodeIfPresent(BrainSettings.self, forKey: .brain) ?? .onDevice
        // A choice this build can't read, such as a feature or brain from a newer one, is dropped:
        // that feature uses Standard, rather than the vault not opening.
        brainChoices = ((try? c.decodeIfPresent([String: Lenient<BrainChoice>].self, forKey: .brainChoices)) ?? [:])
            .reduce(into: [:]) { kept, entry in
                if BrainFeature(rawValue: entry.key) != nil, let choice = entry.value.value { kept[entry.key] = choice }
            }
        brainModels = (try? c.decodeIfPresent([String: [String]].self, forKey: .brainModels)) ?? [:]
        homeAssistantHost = try c.decodeIfPresent(String.self, forKey: .homeAssistantHost) ?? ""
        homeAssistantToken = (try? c.decodeIfPresent(String.self, forKey: .homeAssistantToken)) ?? ""
        personTags = try c.decodeIfPresent([String: String].self, forKey: .personTags) ?? [:]
        // One kept before its words were tidied reads as it would now.
        skills = (try c.decodeIfPresent([Skill].self, forKey: .skills) ?? []).map(\.withoutRawTags)
        memory = try c.decodeIfPresent([MemoryItem].self, forKey: .memory) ?? []
        ledger = try c.decodeIfPresent([EgressRecord].self, forKey: .ledger) ?? []
        actionLog = try c.decodeIfPresent([ActionRecord].self, forKey: .actionLog) ?? []
        localConnectorEnabled = try c.decodeIfPresent(Bool.self, forKey: .localConnectorEnabled) ?? false
        briefing = try c.decodeIfPresent(BriefingSettings.self, forKey: .briefing) ?? .off
        readAnswersAloud = try c.decodeIfPresent(Bool.self, forKey: .readAnswersAloud) ?? false
        voice = try c.decodeIfPresent(VoiceSettings.self, forKey: .voice) ?? .automatic
        handledMailIDs = try c.decodeIfPresent([String].self, forKey: .handledMailIDs) ?? []
        mail = (try? c.decodeIfPresent(MailAccount.self, forKey: .mail)) ?? .none
        emailWatch = (try? c.decodeIfPresent(EmailWatch.self, forKey: .emailWatch)) ?? .none
        mornings = (try? c.decodeIfPresent(MorningExtras.self, forKey: .mornings)) ?? .none
        nudges = try c.decodeIfPresent(NudgeSettings.self, forKey: .nudges) ?? .off
        nudgeHistory = try c.decodeIfPresent(NudgeHistory.self, forKey: .nudgeHistory) ?? .empty
        removeLocationWhenSharing = try c.decodeIfPresent(Bool.self, forKey: .removeLocationWhenSharing) ?? true
        checkIns = try c.decodeIfPresent([CheckIn].self, forKey: .checkIns) ?? []
        checkInLog = try c.decodeIfPresent(CheckInLog.self, forKey: .checkInLog) ?? .empty
        checkInHistory = (try? c.decodeIfPresent(CheckInHistoryLength.self, forKey: .checkInHistory)) ?? .oneYear
        extraSupport = (try? c.decodeIfPresent(ExtraSupport.self, forKey: .extraSupport)) ?? ExtraSupport.inferred(from: checkIns)
        sitSessions = (try? c.decodeIfPresent([SitSession].self, forKey: .sitSessions)) ?? []
        suggestionSkips = (try? c.decodeIfPresent([String: Date].self, forKey: .suggestionSkips)) ?? [:]
        // One trial this build can't read is dropped, not the vault.
        checkInTrials = (try? c.decodeIfPresent([Lenient<CheckInTrial>].self, forKey: .checkInTrials))?
            .compactMap(\.value) ?? []
        taskTimer = try? c.decodeIfPresent(TaskTimer.self, forKey: .taskTimer)
        // One record this build can't read (a brain or source from a newer one) is dropped, so it
        // asks again, rather than stopping the vault opening.
        cloudConsents = (try? c.decodeIfPresent([Lenient<CloudConsent>].self, forKey: .cloudConsents))?
            .compactMap(\.value) ?? []
        brainKeys = try c.decodeIfPresent([String: String].self, forKey: .brainKeys) ?? [:]
        familyKey = (try? c.decodeIfPresent(FamilyKeyHere.self, forKey: .familyKey)) ?? .none
        sharedWithOthers = try c.decodeIfPresent(Set<String>.self, forKey: .sharedWithOthers) ?? []
        profiles = (try? c.decodeIfPresent(ProfileBook.self, forKey: .profiles)) ?? .empty
        captureInboxKey = try? c.decodeIfPresent(Data.self, forKey: .captureInboxKey)
        travel = (try? c.decodeIfPresent(TravelSettings.self, forKey: .travel)) ?? .standard
        ways = (try? c.decodeIfPresent(WayBook.self, forKey: .ways)) ?? .empty
        app = (try? c.decodeIfPresent(AppSettings.self, forKey: .app)) ?? .standard
        weekCycle = (try? c.decodeIfPresent(WeekCycle.self, forKey: .weekCycle)) ?? .off
        stars = (try? c.decodeIfPresent(StarBook.self, forKey: .stars)) ?? .off
        stickers = (try? c.decodeIfPresent(StickerBook.self, forKey: .stickers)) ?? .off
        aims = (try? c.decodeIfPresent(AimBook.self, forKey: .aims)) ?? .empty
        house = (try? c.decodeIfPresent(HouseBook.self, forKey: .house)) ?? .empty
        stepsTogether = (try? c.decodeIfPresent(StepsTogether.self, forKey: .stepsTogether)) ?? .off
        firsts = (try? c.decodeIfPresent(FirstsBook.self, forKey: .firsts)) ?? .empty
        books = (try? c.decodeIfPresent(MyBooks.self, forKey: .books)) ?? .empty
        stories = (try? c.decodeIfPresent(StoryBook.self, forKey: .stories)) ?? .empty
        nextWeek = (try? c.decodeIfPresent(NextWeekBook.self, forKey: .nextWeek)) ?? .off
        deletedEvents = (try? c.decodeIfPresent(DeletedEvents.self, forKey: .deletedEvents)) ?? .empty
        deletedThings = (try? c.decodeIfPresent(DeletedThings.self, forKey: .deletedThings)) ?? .empty
        storyFriends = (try? c.decodeIfPresent(StoryFriends.self, forKey: .storyFriends)) ?? .empty
        meals = (try? c.decodeIfPresent(MealBook.self, forKey: .meals)) ?? .empty
        outings = (try? c.decodeIfPresent(OutingBook.self, forKey: .outings)) ?? .empty
        wishes = (try? c.decodeIfPresent(WishBook.self, forKey: .wishes)) ?? .empty
        shield = (try? c.decodeIfPresent(ShieldRules.self, forKey: .shield)) ?? .standard
        placeWords = (try? c.decodeIfPresent(PlaceWords.self, forKey: .placeWords)) ?? .none
        costs = (try? c.decodeIfPresent(CostBook.self, forKey: .costs)) ?? .empty
        sizing = (try? c.decodeIfPresent(ModelSizing.self, forKey: .sizing)) ?? .off
        // A note this build can't read is dropped, not the rest.
        due = ((try? c.decodeIfPresent([String: Lenient<DueExtras>].self, forKey: .due)) ?? [:]).compactMapValues(\.value)
        // Not lenient: with a lock that can't be read, the prices would be lost without a word.
        moneyLock = try c.decodeIfPresent(MoneyLock.self, forKey: .moneyLock)
        moneyMonths = (try? c.decodeIfPresent(MoneyMonths.self, forKey: .moneyMonths)) ?? .empty
        statementReminder = (try? c.decodeIfPresent(StatementReminder.self, forKey: .statementReminder)) ?? .off
        pictureKey = try? c.decodeIfPresent(Data.self, forKey: .pictureKey)
        companyLogos = try? c.decodeIfPresent(CompanyLogosState.self, forKey: .companyLogos)
        // Switched on when Logo.dev was the source: off, and its key dropped, until the person says yes to this one.
        if companyLogos == nil, policy.allows(.read, on: .companyLogos) { policy.set(.off, for: .companyLogos) }
        dueMissing = (try? c.decodeIfPresent([String: Date].self, forKey: .dueMissing)) ?? [:]
        eventOwnersMissing = (try? c.decodeIfPresent([String: Date].self, forKey: .eventOwnersMissing)) ?? [:]
        seenHere = (try? c.decodeIfPresent(SeenHere.self, forKey: .seenHere)) ?? .nothing
        unreadSections = (try? c.decodeIfPresent([String].self, forKey: .unreadSections)) ?? []
        unusedPictures = (try? c.decodeIfPresent([UUID: Date].self, forKey: .unusedPictures)) ?? [:]
        pictureSites = (try? c.decodeIfPresent(PictureSites.self, forKey: .pictureSites)) ?? .none
        keptPlace = try? c.decodeIfPresent(KeptPlace.self, forKey: .keptPlace)
        keptThread = try? c.decodeIfPresent(KeptThread.self, forKey: .keptThread)
        away = (try? c.decodeIfPresent(KeptAway.self, forKey: .away)) ?? .nothing
        conversations = (try? c.decodeIfPresent(ConversationShelf.self, forKey: .conversations)) ?? ConversationShelf()
        ledgerClearedAt = try? c.decodeIfPresent(Date.self, forKey: .ledgerClearedAt)
        lastEncryptedCopyAt = try? c.decodeIfPresent(Date.self, forKey: .lastEncryptedCopyAt)
        hiddenCalendars = (try? c.decodeIfPresent(HiddenCalendars.self, forKey: .hiddenCalendars)) ?? .none
        eventOwners = (try? c.decodeIfPresent(EventOwners.self, forKey: .eventOwners)) ?? .none
        onlyMe = (try? c.decodeIfPresent(OnlyMe.self, forKey: .onlyMe)) ?? .none
        webSearch = (try? c.decodeIfPresent(WebSearchSettings.self, forKey: .webSearch)) ?? .off
        gifts = (try? c.decodeIfPresent(GiftBook.self, forKey: .gifts)) ?? .empty
        visitors = (try? c.decodeIfPresent(VisitorBook.self, forKey: .visitors)) ?? .empty
        daysThatMatter = (try? c.decodeIfPresent(DaysThatMatter.self, forKey: .daysThatMatter)) ?? .none
        collections = (try? c.decodeIfPresent(CollectionBook.self, forKey: .collections)) ?? .empty
        madeByAI = (try? c.decodeIfPresent(MadeByAIBook.self, forKey: .madeByAI)) ?? MadeByAIBook()
        movement = (try? c.decodeIfPresent(MovementSettings.self, forKey: .movement)) ?? .off
        homeLayout = (try? c.decodeIfPresent(HomeLayout.self, forKey: .homeLayout)) ?? .standard
        homeHabits = (try? c.decodeIfPresent(HomeHabits.self, forKey: .homeHabits)) ?? .empty
        whatIUse = (try? c.decodeIfPresent(WhatIUse.self, forKey: .whatIUse)) ?? .everything
        nextThings = (try? c.decodeIfPresent(NextThingBook.self, forKey: .nextThings)) ?? .none
        foodLog = (try? c.decodeIfPresent(FoodPhotoBook.self, forKey: .foodLog)) ?? .empty
        healthPlan = (try? c.decodeIfPresent(HealthPlanSettings.self, forKey: .healthPlan)) ?? .off
        workouts = (try? c.decodeIfPresent(WorkoutBook.self, forKey: .workouts)) ?? .empty
        family = try? c.decodeIfPresent(FamilyState.self, forKey: .family)
        ownDevices = try? c.decodeIfPresent(OwnDeviceState.self, forKey: .ownDevices)
        homeLink = try? c.decodeIfPresent(HomeLinkState.self, forKey: .homeLink)
        setupHere = (try? c.decodeIfPresent(SetupHere.self, forKey: .setupHere)) ?? .none
        // A vault saved before there was an owner: whoever Meals, Recipes and choices said this device was
        // becomes the owner, so Apple Health stays with the same person.
        let ownerSaved = (try? c.nestedContainer(keyedBy: ProfileBook.CodingKeys.self, forKey: .profiles))?.contains(.owner) ?? false
        if !ownerSaved, let mine = meals.thisPerson, profiles.profile(mine) != nil { profiles.owner = mine }
    }

    /// The person's own saved key for a brain, or nil. `brainKey(for:)` is the one to send with.
    public func ownBrainKey(for kind: BrainKind) -> String? {
        guard kind.needsAPIKey, let key = brainKeys[kind.rawValue], !key.isEmpty else { return nil }
        return key
    }

    /// Saves a key, or removes it when `key` is nil or blank. Only for brains that take one.
    public mutating func setBrainKey(_ key: String?, for kind: BrainKind) {
        guard kind.needsAPIKey else { return }
        let trimmed = key?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        // The family's key is nobody's own.
        guard !isFamilyAIKey(trimmed) else { return }
        if trimmed.isEmpty { settlePayer(beforeDeletingOwnKeyFor: kind) } else { settlePayer(beforeOwnKeyFor: kind) }
        brainKeys[kind.rawValue] = trimmed.isEmpty ? nil : trimmed
        if trimmed.isEmpty { brainModels[kind.rawValue] = nil }
    }

    // MARK: A brain for each feature

    /// The brain a feature uses: its own choice, or else Standard.
    public func brain(for feature: BrainFeature) -> BrainSettings {
        brainChoice(for: feature)?.settings(ollamaHost: brain.ollamaHost) ?? brain
    }

    /// The brain chosen for a feature, or nil when it uses Standard.
    public func brainChoice(for feature: BrainFeature) -> BrainChoice? {
        brainChoices[feature.rawValue]
    }

    /// Gives a feature a brain of its own, or puts it back on Standard with nil.
    public mutating func setBrain(_ choice: BrainChoice?, for feature: BrainFeature) {
        brainChoices[feature.rawValue] = choice
    }

    /// Every brain some feature uses, Standard first, each once.
    public var brainsInUse: [BrainSettings] {
        var all = [brain]
        for feature in BrainFeature.allCases {
            let settings = brain(for: feature)
            if !all.contains(settings) { all.append(settings) }
        }
        return all
    }

    /// The models a provider listed at the last key check.
    public func offeredModels(for kind: BrainKind) -> [String] {
        brainModels[kind.rawValue] ?? []
    }

    static let mostOffered = 50

    /// Keeps the models a provider listed, so each feature can offer them. Only names.
    public mutating func setOfferedModels(_ models: [String], for kind: BrainKind) {
        guard !kind.runsOnAppleModels else { return }
        if !models.isEmpty { sizing.forgetMissing(kind) }
        brainModels[kind.rawValue] = models.isEmpty ? nil : Array(models.prefix(Self.mostOffered))
    }

    /// A new install: every connector off, the on-device brain, nothing stored.
    public static let fresh = Vault()

    /// The names on calendars and lists. Everyone in the family is `everyone`, whether or not a calendar is theirs.
    public var people: [String] {
        Array(Set(personTags.values)).sorted()
    }

    /// The cut-down copy that may sit outside the vault for the widget and Siri.
    public var lockScreenSettings: LockScreenSettings {
        var outside = LockScreenSettings.make(
            briefing: briefing,
            calendarReadable: policy.grant(for: .calendar).access >= .read,
            personTags: personTags,
            remindersReadable: policy.grant(for: .reminders).access >= .read,
            clashNudges: nudges.newClash ? nudgeHistory.lockScreenCopy : nil,
            weekCycle: weekCycle,
            hiddenCalendars: hiddenCalendars.hidden,
            eventOwners: eventOwners.lockScreenNames(profiles: profiles),
            privateCalendars: onlyMe.calendars)
        if outside.level != .off, daysThatMatter.evening != .standard { outside.evening = daysThatMatter.evening }
        if outside.level != .off, family?.wantsChatNotice == true, policy.allows(.read, on: .family) { outside.familyChat = true }
        return outside
    }

    /// The hosts of every source that is on (`isOn`) and of every brain a feature uses.
    public var networkGuard: NetworkGuard {
        NetworkGuard(policy: workingPolicy, brains: brainsInUse, homeAssistantHost: homeAssistantHost)
    }

    /// For a send to one brain: the switched-on sources' hosts and that brain's, and no other
    /// brain's. A feature's send can only reach the brain the feature used.
    public func networkGuard(sendingTo brain: BrainSettings) -> NetworkGuard {
        NetworkGuard(policy: workingPolicy, brains: [brain], homeAssistantHost: homeAssistantHost)
    }

    public mutating func record(_ record: EgressRecord) {
        ledger.insert(record, at: 0)
        if ledger.count > Vault.maxLedgerRecords { ledger.removeLast(ledger.count - Vault.maxLedgerRecords) }
        forgetOldSentText(at: record.date)
    }

    /// A web search's text goes after `EgressRecord.sentTextDays`; its line stays, without it.
    /// Called on each send and when Inglenook unlocks.
    public mutating func forgetOldSentText(at now: Date = Date()) {
        for index in ledger.indices where ledger[index].sentTextExpired(at: now) {
            ledger[index].sentText = nil
            ledger[index].removed = nil
        }
    }

    /// True when web search is switched on in Settings, Connections, and was agreed to on its screen.
    public var webSearchOn: Bool {
        policy.grant(for: .webSearch).access >= .read && webSearch.agreedAt != nil
    }

    /// False while this version couldn't read all of a part (`VaultLoss.sections`): what is missing from it wasn't deleted.
    public func readsAll(of parts: String...) -> Bool { unreadSections.allSatisfy { !parts.contains($0) } }

    /// The guard for a search: only the host of the brain web search was agreed to for, while Ask
    /// uses that brain, and nothing a source or another brain declares.
    public var webSearchGuard: NetworkGuard { webSearchGuard(searchingWith: brain(for: .ask).kind) }

    /// The guard for a search with `kind`: Ask's brain, or the one "Search with ChatGPT instead?"
    /// offered. Only the host of the brain web search was agreed to for, and nothing else.
    public func webSearchGuard(searchingWith kind: BrainKind) -> NetworkGuard {
        guard webSearchOn, kind == webSearch.kind, let host = WebSearch.host(kind) else { return NetworkGuard(allowing: []) }
        return NetworkGuard(allowing: [host])
    }

    /// The last web search still holding its text, for "What did you send?".
    public func lastWebSearch(at now: Date = Date()) -> EgressRecord? {
        ledger.first { $0.purpose.hasPrefix(WebSearch.purpose) && $0.sentText != nil && !$0.sentTextExpired(at: now) }
    }

    public mutating func clearLedger(at date: Date = Date()) {
        ledger.removeAll()
        ledgerClearedAt = date
    }

    /// How a send that was logged as it went ended. Nil outcome: the network guard stopped it, so
    /// nothing left the device and its line goes. A line already gone, cleared or pushed out, is left so.
    public mutating func finishSend(_ id: UUID, outcome: SendOutcome?, bytesSent: Int? = nil, searches: [String]? = nil) {
        if finishTallied(id, outcome: outcome) { return }
        guard let index = ledger.firstIndex(where: { $0.id == id }) else { return }
        guard let outcome else {
            ledger.remove(at: index)
            return
        }
        ledger[index].outcome = outcome
        if let bytesSent { ledger[index].bytesSent = bytesSent }
        if let searches, !searches.isEmpty {
            let kept = ledger[index].searches ?? []
            ledger[index].searches = kept + searches.filter { !kept.contains($0) }
        }
    }

    /// Drops the words of each web search once they have been kept `SendLog.searchTextDays`. The line stays.
    public mutating func dropOldSearchText(now: Date = Date()) {
        let cutoff = now.addingTimeInterval(-Double(SendLog.searchTextDays) * 86_400)
        for index in ledger.indices where ledger[index].searches != nil && ledger[index].date < cutoff {
            ledger[index].searches = nil
        }
    }

    public mutating func record(_ action: ActionRecord) {
        actionLog.insert(action, at: 0)
        if actionLog.count > Vault.maxLedgerRecords { actionLog.removeLast(actionLog.count - Vault.maxLedgerRecords) }
    }

    public mutating func markUndone(_ id: ActionRecord.ID) {
        guard let index = actionLog.firstIndex(where: { $0.id == id }) else { return }
        actionLog[index].undone = true
    }

    public mutating func clearActionLog() { actionLog.removeAll() }

    /// What an encrypted copy carries to another device: everything except what belongs to this
    /// one. Brain keys stay behind, so a copy that is opened never gives up a key. So do the Sent
    /// log and the list of changes made without asking, which record what this device did, the
    /// consents given here, Capture's inbox key, the Mac connector switch, a running timer and
    /// where you were when this device locked, with the conversation kept from Ask. Which profile is you stays behind too: a copy opened
    /// on another family member's phone must not make them you, or Apple Health there would take
    /// your figures.
    public func forAnotherDevice() -> Vault {
        var copy = self
        // Only the person who marked something Just me sees it again, wherever the copy is opened.
        copy.putJustMeAside(for: profiles.owner)
        copy.profiles.owner = nil
        copy.brainKeys = [:]
        copy.familyKey = .none
        copy.homeAssistantToken = ""
        copy.mail = mail.forAnotherDevice
        copy.emailWatch = emailWatch.forAnotherDevice
        copy.ledger = []
        copy.ledgerClearedAt = nil
        copy.lastEncryptedCopyAt = nil
        copy.actionLog = []
        copy.madeByAI = madeByAI.forAnotherDevice
        copy.cloudConsents = []
        copy.captureInboxKey = nil
        copy.localConnectorEnabled = false
        copy.taskTimer = nil
        copy.movement = .off
        copy.homeLayout = .standard
        copy.homeHabits = .empty
        copy.whatIUse = .everything
        copy.nextThings = .none
        copy.foodLog = .empty
        copy.healthPlan = .off
        copy.workouts = .empty
        copy.aims = aims.forAnotherDevice
        copy.firsts = copy.firsts.forAnotherDevice
        copy.nextWeek = .off
        copy.deletedEvents = .empty
        copy.deletedThings = .empty
        copy.outings.draft = nil
        copy.storyFriends = .empty
        copy.ways = ways.forAnotherDevice
        copy.stepsTogether = .off
        copy.daysThatMatter = daysThatMatter.forAnotherDevice
        copy.keptPlace = nil
        copy.keptThread = nil
        copy.away = .nothing
        copy.conversations = ConversationShelf()
        // The family and the own-device zone hold this device's private key (Q52, built as
        // suggested until Michael answers): a copy joins again rather than becoming this device.
        copy.family = nil
        copy.ownDevices = nil
        copy.setupHere = .none
        copy.skills = skillsThatTravel
        copy.homeLink = nil
        // What may be asked of a home is chosen again with the next link.
        for id in [ConnectorID.homeLink, .homeControl, .homeAbilities] where copy.policy.grant(for: id) != .off { copy.policy.set(.off, for: id) }
        copy.moneyLock = nil
        copy.pictureKey = nil
        copy.companyLogos = nil
        // The watch belongs to this phone. Another one asks for its own.
        if copy.watchOn { copy.policy.set(.off, for: .watch) }
        copy.app.watch = .standard
        copy.unusedPictures = [:]
        copy.pictureSites = .none
        copy.unreadSections = []
        copy.dueMissing = [:]
        copy.eventOwnersMissing = [:]
        copy.seenHere = .nothing
        // Which reminder is which item names this device's own reminders. On another, every one would look
        // ticked off. The list is matched by name there instead.
        for index in copy.meals.outsideLists.indices where copy.meals.outsideLists[index].kind == .reminders {
            copy.meals.outsideLists[index].links = [:]
        }
        // Someone else's device agrees for itself, and counts its own searches.
        copy.webSearch.agreedAt = nil
        copy.webSearch.searchesToday = 0
        copy.costs = costs.forAnotherDevice
        copy.sizing = sizing.forAnotherDevice
        return copy
    }

    /// This vault after a copy is restored into it: the copy's contents, with what belongs to
    /// this device kept as it was. A restore can't bring in a key, and can't wipe the Sent log.
    public func restoring(_ copy: Vault) -> Vault {
        var next = copy.forAnotherDevice()
        next.brainKeys = brainKeys
        next.familyKey = familyKey
        // This device's token goes only to the address it was given for, never to one a copy names.
        next.homeAssistantToken = homeAssistantToken
        if !homeAssistantToken.isEmpty { next.homeAssistantHost = homeAssistantHost }
        next.mail = mail.restoring(copy.mail)
        next.emailWatch = copy.emailWatch.keepingOwn(of: emailWatch)
        next.ledger = ledger
        next.ledgerClearedAt = ledgerClearedAt
        next.lastEncryptedCopyAt = lastEncryptedCopyAt
        next.actionLog = actionLog
        next.madeByAI = madeByAI.items.isEmpty ? copy.madeByAI : madeByAI
        next.cloudConsents = cloudConsents
        next.captureInboxKey = captureInboxKey
        next.localConnectorEnabled = localConnectorEnabled
        next.taskTimer = taskTimer
        next.movement = movement
        next.homeLayout = homeLayout
        next.homeHabits = homeHabits
        next.whatIUse = whatIUse
        next.nextThings = nextThings
        next.costs = costs.restoring(copy.costs)
        next.sizing = sizing.restoring(copy.sizing)
        next.foodLog = foodLog
        next.healthPlan = healthPlan
        next.workouts = workouts
        next.aims = next.aims.keepingChoices(of: aims)
        next.stepsTogether = stepsTogether
        next.nextWeek = nextWeek
        next.deletedEvents = deletedEvents
        next.deletedThings = deletedThings
        next.outings.draft = outings.draft
        next.storyFriends = storyFriends
        next.ways = ways.restoring(copy.ways)
        next.daysThatMatter = next.daysThatMatter.keepingOwn(of: daysThatMatter)
        // A copy never holds conversations, so restoring one leaves this device's alone.
        next.conversations = conversations
        next.away = away
        next.family = family?.afterRestoring()
        // The lock stays on. Prices the copy holds are out of sight until money is next opened.
        next.moneyLock = moneyLock
        next.pictureKey = pictureKey
        // The switch stays with the logos and the key that are here.
        next.companyLogos = companyLogos
        next.policy.set(policy.grant(for: .companyLogos), for: .companyLogos)
        if watchOn { next.policy.set(policy.grant(for: .watch), for: .watch) }
        next.app.watch = app.watch
        next.unusedPictures = unusedPictures
        next.pictureSites = pictureSites
        next.unreadSections = unreadSections
        next.seenHere = seenHere
        next.ownDevices = ownDevices
        next.setupHere = setupHere
        next.homeLink = homeLink
        if homeLink != nil {
            next.policy.set(policy.grant(for: .homeLink), for: .homeLink)
            next.policy.set(policy.grant(for: .homeControl), for: .homeControl)
            next.policy.set(policy.grant(for: .homeAbilities), for: .homeAbilities)
            next.putBackHomeRoutines(from: skills)
        }
        // You stay you if your profile came in with the copy. If not, a new "Me" is marked, for the
        // person to pick themselves in Settings, People and invites.
        if let owner = profiles.owner, next.profiles.profile(owner) != nil { next.profiles.owner = owner }
        next.profiles.ensureOwner()
        if let owner = next.profiles.owner { next.bringBackJustMe(of: owner) }
        return next
    }

    /// Marks a profile as you on this device. If the profile marked before was the untouched "Me"
    /// that Inglenook made, and no meal names it, it goes, so picking yourself doesn't leave an
    /// empty profile behind. Anything entered in it, or for anyone else, is kept. Today's meals
    /// follow you if they were showing the old owner's.
    public mutating func chooseOwner(_ id: FamilyProfile.ID) {
        guard profiles.profile(id) != nil, profiles.owner != id else { return }
        let old = profiles.ownerProfile
        profiles.owner = id
        // The untouched "Me" was this person all along. Anyone else keeps what they marked Just me.
        if let old, !ProfileBook.isUntouchedPlaceholder(old) { putJustMeAside(for: old.id) }
        bringBackJustMe(of: id)
        guard let old else { return }
        if meals.thisPerson == old.id { meals.thisPerson = id }
        if ProfileBook.isUntouchedPlaceholder(old), !meals.mentions(person: old.id) {
            profiles.people.removeAll { $0.id == old.id }
            // A calendar named "Me" is theirs.
            if let mine = profiles.profile(id) { carryName(from: old.name, to: mine.name) }
        }
    }

    /// True when a send to the chosen brain must wait for the consent sheet.
    public var needsCloudConsent: Bool {
        needsCloudConsent(for: brain)
    }

    /// True when a send to this brain, whichever feature uses it, must wait for the consent sheet.
    /// Consent is kept per brain, so agreeing once covers every feature that uses it. It is asked for again before the
    /// family's AI key is first used here.
    public func needsCloudConsent(for settings: BrainSettings) -> Bool {
        asksBeforeFamilyKey(settings.kind) || ConsentBook.needsConsent(policy: policy, settings: settings, consents: cloudConsents)
    }

    /// Keeps the user's Agree on this summary, replacing anything agreed for that brain before.
    public mutating func agree(to summary: ConsentSummary, at date: Date = Date()) {
        cloudConsents.removeAll { $0.brain == summary.brain }
        cloudConsents.append(ConsentBook.consent(to: summary, at: date))
        if asksBeforeFamilyKey(summary.brain) { agreeToFamilyKey(for: summary.brain) }
    }

    /// The next send to this brain shows the consent sheet again.
    public mutating func withdrawConsent(for brain: BrainKind) {
        cloudConsents.removeAll { $0.brain == brain }
    }

    /// Remembers that the user dealt with this email. Takes the id alone, so nothing else from the
    /// message can be stored with it.
    public mutating func markMailHandled(_ messageID: String) {
        handledMailIDs.removeAll { $0 == messageID }
        handledMailIDs.insert(messageID, at: 0)
        if handledMailIDs.count > Vault.maxHandledMailIDs {
            handledMailIDs.removeLast(handledMailIDs.count - Vault.maxHandledMailIDs)
        }
    }

    public func isMailHandled(_ messageID: String) -> Bool { handledMailIDs.contains(messageID) }

    /// Clear in What Inglenook knows, and signing out: those emails may be offered again.
    public mutating func forgetHandledMail() { handledMailIDs = [] }
}

public enum VaultError: Error, Equatable, Sendable {
    case wrongKeySize
    /// There is a key, and the file doesn't open with it: it is damaged, or was sealed with another.
    case cannotOpen
    /// There is a file, and no key for it on this device.
    case keyMissing
    /// The key opened it, and this version can't read what is inside. Nothing is lost, so nothing may
    /// offer to erase it: a version that can read it opens it as it was.
    case unreadable
}

extension VaultError: LocalizedError {
    /// Words for the lock screen. Without them the person would read "VaultError error 1".
    public var errorDescription: String? {
        switch self {
        case .wrongKeySize: "Inglenook's key on this device isn't the right size, so it can't be used."
        case .cannotOpen: "Inglenook's data on this device can't be opened with this device's key."
        case .keyMissing: "The key to Inglenook's data is no longer on this device."
        case .unreadable: "This version of Inglenook can't read what's stored on this device. Nothing has been deleted. Don't delete the app: install a newer version, and your data will be there."
        }
    }
}

/// AES-256-GCM over the vault's JSON. The key lives in the Keychain behind Face ID or Touch ID;
/// this type only ever sees it in memory while the app is unlocked.
///
/// A file starts with an 8-byte header: the magic `IGNKVLT` and a format number. The header is
/// passed to AES-GCM as authenticated data, so a file whose header has been changed doesn't open,
/// and a later format can never be read as this one. Files saved before the header (format 1)
/// still open, and are rewritten with it on the next save.
public enum VaultCrypto {
    static let magic = Data("IGNKVLT".utf8)
    /// The format this build writes.
    public static let format: UInt8 = 2
    static var header: Data { magic + [format] }

    public static func newKey() -> Data {
        SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
    }

    public static func seal(_ vault: Vault, key: Data) throws -> Data {
        guard key.count == 32 else { throw VaultError.wrongKeySize }
        let encoder = JSONEncoder()
        let plain = try encoder.encode(vault)
        let header = header
        let box = try AES.GCM.seal(plain, using: SymmetricKey(data: key), authenticating: header)
        guard let combined = box.combined else { throw VaultError.cannotOpen }
        return header + combined
    }

    /// A vault, what the file held, and the sections this version couldn't read all of.
    struct Read {
        let vault: Vault
        let file: JSONValue
        let lost: [String]
    }

    public static func open(_ sealed: Data, key: Data) throws -> Vault { try read(sealed, key: key).vault }

    static func read(plain: Data) throws -> Read {
        do {
            let vault = try JSONDecoder().decode(Vault.self, from: plain)
            guard vault.version <= Vault.currentVersion else { throw VaultError.unreadable }
            let file = try JSONDecoder().decode(JSONValue.self, from: plain)
            let again = try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(vault))
            return Read(vault: vault, file: file, lost: VaultLoss.lost(from: file, read: again))
        } catch {
            throw VaultError.unreadable
        }
    }

    static func read(_ sealed: Data, key: Data) throws -> Read {
        guard key.count == 32 else { throw VaultError.wrongKeySize }
        let symmetric = SymmetricKey(data: key)
        let plain: Data
        if let headed = try? openHeaded(sealed, key: symmetric) {
            plain = headed
        } else if let legacy = try? AES.GCM.open(AES.GCM.SealedBox(combined: sealed), using: symmetric) {
            // Format 1 had no header. Its first bytes are a random nonce, which could start with
            // the magic by chance (1 in 2^56), so it is tried whenever the headed open fails.
            plain = legacy
        } else if sealed.count > header.count, sealed.starts(with: magic), sealed[sealed.startIndex + magic.count] > format {
            // Saved by a newer Inglenook, in a format this one doesn't know: not damaged, and not lost.
            throw VaultError.unreadable
        } else {
            throw VaultError.cannotOpen
        }
        return try read(plain: plain)
    }

    /// Opens a file with a header. A format other than this build's is refused, never guessed at.
    private static func openHeaded(_ sealed: Data, key: SymmetricKey) throws -> Data {
        let header = header
        guard sealed.count > header.count, sealed.starts(with: header) else { throw VaultError.cannotOpen }
        let box = try AES.GCM.SealedBox(combined: sealed.dropFirst(header.count))
        return try AES.GCM.open(box, using: key, authenticating: header)
    }
}

/// Decodes a value, or nil if this build can't read it.
struct Lenient<Value: Decodable>: Decodable {
    let value: Value?
    init(from decoder: Decoder) throws { value = try? Value(from: decoder) }
}
