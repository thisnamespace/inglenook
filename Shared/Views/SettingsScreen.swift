import InglenookCore
import SwiftUI

/// Opens a page inside Calendar, Everyday, Family, Settings or You as the app starts, since a screenshot can't tap. Only
/// with "-InglenookUITestMode -InglenookOpenSettings <name>", in the throwaway vault a UI test
/// runs with (rule 7). They were all in Settings once, so the names say so, and each opens where the page is now
/// (`place`). The names:
///
/// - `brain`, `connections` (or `grants`), `skills`
/// - `sent`, `knows`, `done` (Done without asking), `madebyai`
/// - `keep` (Privacy, with Keep conversations for), `help`, `device` (Lock), `screens`, `privacy`
/// - `people`, `addperson`, `briefing` (or `lock`), `checkins`, `meals`, `weeknames`, `travel`, `support`, `voice`
/// - a source by its id, which opens its screen in Connections: `calendars`, `reminders`,
///   `memory`, `photos`, `mail` and the rest of `ConnectorID`
/// - `foodtracking` (or `healthhome` as it was), `matters` (What matters most), `tidyup`, `person` (Percy's page, or the first person's), `yourhealth`
/// - screens opened from elsewhere, for the design review's shots: `bills`, `months` (with "-InglenookSeedMonths"), `stars`, `starshistory`,
///   `chores` (Percy's), `daysout` (with "-InglenookSeedDayOut" for whole days, `DayOutSeed`), `outings`, `noticed`, `visitors`, `visitor` (the first), `gifts`, `giftperson` (the first person),
///   `collections` (everyone's), `collection` (the first), `collectionitem` (its first thing with a picture), `collectionlookup` ("Has … got it?" for the first collection's owner, with "-InglenookLookUpWords" typed in if given), `findpictures`, `fixcollection`, `checkprices` and `collectionnames` (their sheets over the first collection, with "-InglenookSeedPictures", see `CollectionJobSeed`), `onlyme`, `shield`, `websearch`, `mealweek`, `look`, `edithome`, `healthplan`, `shopping`, `usualbuys`, and with "-InglenookSeedShopping" `recipe` (the first) and `dish` (today's first from a recipe), `wishes`, `wishlist` and `wish` (the first person's and their first), and `braindump` and `breakdown`, each a sheet with something typed, `maildates` and `mailcleanup` (with "-InglenookSeedMail"), `dockedboard` (iPad), `whatwehave`, `plandinners` (both with "-InglenookSeedPantry"), `aims`, `aim` (the first, with "-InglenookSeedAims"), `newaim` (the form), `stepstogether` (with "-InglenookSeedSteps"), `house`, `laundry`, `replace`, `bins` and `taketurns` (with "-InglenookSeedHouse", see `HouseSeed`), `clothes`, `stillfits`, `storedclothes`, `ways`, `way` (the first) and `newway` (with "-InglenookSeedWays", see `WaysSeed`). Use with "-InglenookSeedBoard" and
///   "-InglenookSeedExtras" (see `BoardSeed`).
/// - `money`, and `statement` (Read a bank statement, with three read)
/// - `spending`, `spendinglimits` and `spendingday` (today's uses), with "-InglenookSeedSpending over" or with nothing (`CostSeed`)
/// - `emails`, or `schoolemails` as it was (Emails that matter), with "-InglenookSeedEmails", which takes `off` or `none` (`EmailsSeed`), and `emailsfound`, those emails opened on the Capture sheet
/// - `newsheadlines` (News headlines) and `thenplay` (Then play), with "-InglenookSeedNews" (`NewsSeed`)
/// - `modelsizes` (Choose the model for me), with "-InglenookSeedSizes" or with nothing (`SizeSeed`), `sizecheck`, and `everymodel` (See
///   every model), with "-InglenookSeedSizes" and, to be turned down, "-InglenookSeedModelList refused"
/// - `savepayments` (Save payments as you spend) and `spent` (Not on a statement yet), with "-InglenookSeedSpent" (`SpentSeed`)
enum SettingsScreen: Hashable {
    case brain, connections, skills
    case sent, knows, done, madeByAI
    case keep, help, device, screens, privacy
    case health, matters, tidyUp, person, yourHealth
    case people, addPerson, briefing, checkIns, meals, weekNames, travel, support, voice
    case source(ConnectorID)
    case bills, stars, starsHistory, chores, daysOut, outings, noticed, visitors, visitor, gifts, giftPerson, collections, collection, collectionItem, collectionLookUp, findPictures, fixCollection, checkPrices, collectionNames, onlyMe, shield, webSearch, mealWeek, look, shopping, devices, family, months, editHome, healthPlan, usualBuys, recipe, dish, brainDump, breakDown, wishes, wishList, wish, dockedBoard, whatWeHave, planDinners, homeLinkNext, homeControl, homeAutomations
    /// With "-InglenookSeedHomeLink" and "-InglenookSeedHomeControl", or "-InglenookSeedSpoken" (`HomeLinkSeed`).
    case homeCharts, homeChart, homeChores, homePresents, homeStickers, homeStays, homePins, spokenAtHome
    /// With "-InglenookSeedHomeLink" and "-InglenookSeedFromHome" too.
    case fromHome, fromHomeRead, fromHomeChange, homePeople, homePhotos, homeThisDay, homeAlbums, homeRemember
    case outsidePlaces
    /// Percy's, with "-InglenookSeedStickers" (`StickerSeed`).
    case stickers, stickerSheet, stickersChosen
    /// With "-InglenookSeedMail" (`MailSeed`).
    case mailDates, mailCleanUp
    /// With "-InglenookSeedAims" (`AimSeed`).
    case aims, aim, newAim
    /// With "-InglenookSeedHouse" (`HouseSeed`).
    case house, laundry, replace, bins, takeTurns, clothes, stillFits, storedClothes
    /// With "-InglenookSeedSteps" (`StepsSeed`).
    case stepsTogether
    /// With "-InglenookSeedFamilyKey" (`FamilyKeySeed`).
    case familyKey
    /// With "-InglenookSeedFirsts" (`FirstsSeed`).
    case firsts, childFirsts, newFirst, lookBack, questions, newQuestion
    /// With "-InglenookSeedBooks" (`BooksSeed`).
    case books, book, newBook, bookShelf, bookImport, bookImported, bookSettings
    /// With "-InglenookSeedStories" (`StorySeed`).
    case stories, story, storyMoment, newStory, playStory, saveStory, storyChapters, remembered
    /// Story friends. "-InglenookStoryFriendsPart" asks for a card, the maker or the sketchpad (`StoryFriendsShot`).
    case storyFriends
    /// Story books. "-InglenookStoryBooksPart" asks for the maker, the words that go, a story to read first, its page or
    /// the source (`HomeStoriesShot`).
    case storyBooks
    /// Home workouts, with "-InglenookSeedWorkouts". "-InglenookWorkoutsPart" asks for a part (`WorkoutsShot`).
    case workouts
    /// With "-InglenookSeedNextWeek" (`NextWeekSeed`).
    case nextWeek, nextWeekAsk, nextWeekOffers, nextWeekHard
    /// Recently deleted events, and the last one, with "-InglenookSeedDeleted" (`DeletedEventsSeed`).
    case deletedEvents, deletedEvent
    /// The family's chat, with "-InglenookSeedFamilyChat" (`FamilyChatSeed`).
    case familyChats, familyChat, familyChatOption, familyChatStart, familyChatAbout
    /// How we get there, with "-InglenookSeedWays" (`WaysSeed`).
    case ways, way, newWay
    /// Where you could save, with "-InglenookSeedBills" and "-InglenookSeedMonths".
    case savings
    /// Money's own screen, with the same or with nothing. `statement` is Read a bank statement over it, with an invented
    /// card's three months read; add "-InglenookSeedSpent" for the money lock, on and open.
    case money, statement
    case savePayments, spent
    /// Emails that matter, with "-InglenookSeedEmails" (`EmailsSeed`).
    case emails
    /// The Capture sheet with every seeded email opened.
    case emailsFound
    /// News headlines, and what to play after the morning, with "-InglenookSeedNews" (`NewsSeed`).
    case newsHeadlines, thenPlay
    /// Things to make, with "-InglenookSeedDayOut", and what is in for them.
    case crafts, craftMaterials, craftsMade
    /// Choosing a picture for a place, with "-InglenookSeedSpent".
    case placeLook
    /// What the person's own keys spend, with "-InglenookSeedSpending" (`CostSeed`). `spendinglimits` is its limits.
    case spending, spendingLimits, spendingDay
    case appleSharing
    /// Choose the model for me, with "-InglenookSeedSizes" (`SizeSeed`), and in a Debug build Check sizes and See every model.
    case modelSizes, sizeCheck, everyModel
    /// Every site Company logos asks. Needs no seed: the list is in the app.
    case companyLogosSites
    /// When the phone goes quiet and the line about tomorrow, with "-InglenookSeedDays" (`DaysSeed`).
    case evenings
    /// The sitter's sheet, with the same seed.
    case sitter
    /// The logos this build came with, in a Debug build (`BundledLogosView`).
    case bundledLogos
    /// Logos for other places, with this month's places to ask about ("-InglenookSeedSpent" and "-InglenookSeedPlaceLogos").
    /// `placelogos` is the source's own screen, with none.
    case otherLogos
    /// "What shall we eat?", with "-InglenookSeedFavourites", and the week's shopping. `cookerybook` is Recipes, whose
    /// sheet opens by itself with "-InglenookSeedRecipePages", and `pastelist` is a list pasted, ready to look over.
    case whatToEat, favourites, pasteList, cookeryBook, weekShop
    /// Family, where the search finds every screen. `whatiuse`, or `setupguide` as it was, is the set-up over Help, as the sheet it
    /// is, with "-InglenookSeedUse days,meals" for what was chosen, or "-InglenookSetUpAt connect" or "done" for its later pages.
    case findSetting, whatIUse
    /// "Switch on several". Add "-InglenookSeedConnected" for how it went, or "-InglenookSeedConnected part" for part-way,
    /// or "-InglenookSeedConnected unanswered" for one nobody answered about.
    case switchOnSeveral
    /// Whose each calendar and list is, with "-InglenookSeedConnected" for some, and where home is.
    case calendarsAndLists, homePlace

    init?(named name: String) {
        switch name.lowercased() {
        case "brain": self = .brain
        case "connections", "grants": self = .connections
        case "skills": self = .skills
        case "sent": self = .sent
        case "knows": self = .knows
        case "done": self = .done
        case "madebyai": self = .madeByAI
        case "keep": self = .keep
        case "help": self = .help
        case "device": self = .device
        case "screens": self = .screens
        case "privacy": self = .privacy
        case "healthhome", "foodtracking": self = .health
        case "matters": self = .matters
        case "tidyup": self = .tidyUp
        case "person": self = .person
        case "yourhealth": self = .yourHealth
        case "people": self = .people
        case "addperson": self = .addPerson
        case "briefing", "lock": self = .briefing
        case "checkins": self = .checkIns
        case "meals": self = .meals
        case "weeknames": self = .weekNames
        case "travel": self = .travel
        case "support": self = .support
        case "voice": self = .voice
        case "calendars": self = .source(.calendar)
        case "bills": self = .bills
        case "months": self = .months
        case "savings": self = .savings
        case "money": self = .money
        case "whattoeat": self = .whatToEat
        case "favourites": self = .favourites
        case "pastelist": self = .pasteList
        case "cookerybook": self = .cookeryBook
        case "weekshop": self = .weekShop
        case "statement": self = .statement
        case "savepayments": self = .savePayments
        case "spent": self = .spent
        case "emails", "schoolemails": self = .emails
        case "emailsfound": self = .emailsFound
        case "newsheadlines": self = .newsHeadlines
        case "thenplay": self = .thenPlay
        case "placelook": self = .placeLook
        case "companylogossites": self = .companyLogosSites
        case "bundledlogos": self = .bundledLogos
        case "evenings": self = .evenings
        case "sitter": self = .sitter
        case "otherlogos": self = .otherLogos
        case "spending": self = .spending
        case "applesharing": self = .appleSharing
        case "spendinglimits": self = .spendingLimits
        case "spendingday": self = .spendingDay
        case "modelsizes": self = .modelSizes
        case "sizecheck": self = .sizeCheck
        case "everymodel": self = .everyModel
        case "maildates": self = .mailDates
        case "mailcleanup": self = .mailCleanUp
        case "stars": self = .stars
        case "starshistory": self = .starsHistory
        case "stickers": self = .stickers
        case "stickersheet": self = .stickerSheet
        case "stickerschosen": self = .stickersChosen
        case "aims": self = .aims
        case "aim": self = .aim
        case "newaim": self = .newAim
        case "stepstogether": self = .stepsTogether
        case "familykey": self = .familyKey
        case "house": self = .house
        case "laundry": self = .laundry
        case "replace": self = .replace
        case "bins": self = .bins
        case "taketurns": self = .takeTurns
        case "clothes": self = .clothes
        case "stillfits": self = .stillFits
        case "storedclothes": self = .storedClothes
        case "firsts": self = .firsts
        case "childfirsts": self = .childFirsts
        case "newfirst": self = .newFirst
        case "lookback": self = .lookBack
        case "questions": self = .questions
        case "newquestion": self = .newQuestion
        case "books": self = .books
        case "book": self = .book
        case "newbook": self = .newBook
        case "bookshelf": self = .bookShelf
        case "bookimport": self = .bookImport
        case "bookimported": self = .bookImported
        case "booksettings": self = .bookSettings
        case "stories": self = .stories
        case "storyfriends": self = .storyFriends
        case "storybooks": self = .storyBooks
        case "workouts": self = .workouts
        case "story": self = .story
        case "storymoment": self = .storyMoment
        case "newstory": self = .newStory
        case "playstory": self = .playStory
        case "savestory": self = .saveStory
        case "storychapters": self = .storyChapters
        case "remembered": self = .remembered
        case "nextweek": self = .nextWeek
        case "nextweekask": self = .nextWeekAsk
        case "nextweekoffers": self = .nextWeekOffers
        case "nextweekhard": self = .nextWeekHard
        case "deletedevents": self = .deletedEvents
        case "deletedevent": self = .deletedEvent
        case "familychats": self = .familyChats
        case "familychat": self = .familyChat
        case "familychatoption": self = .familyChatOption
        case "familychatstart": self = .familyChatStart
        case "familychatabout": self = .familyChatAbout
        case "ways": self = .ways
        case "way": self = .way
        case "newway": self = .newWay
        case "chores": self = .chores
        case "daysout": self = .daysOut
        case "outings": self = .outings
        case "crafts": self = .crafts
        case "craftmaterials": self = .craftMaterials
        case "craftsmade": self = .craftsMade
        case "noticed": self = .noticed
        case "visitors": self = .visitors
        case "visitor": self = .visitor
        case "gifts": self = .gifts
        case "giftperson": self = .giftPerson
        case "collections": self = .collections
        case "collection": self = .collection
        case "collectionitem": self = .collectionItem
        case "collectionlookup": self = .collectionLookUp
        case "findpictures": self = .findPictures
        case "fixcollection": self = .fixCollection
        case "checkprices": self = .checkPrices
        case "collectionnames": self = .collectionNames
        case "onlyme": self = .onlyMe
        case "shield": self = .shield
        case "websearch": self = .webSearch
        case "mealweek": self = .mealWeek
        case "look": self = .look
        case "shopping": self = .shopping
        case "usualbuys": self = .usualBuys
        case "recipe": self = .recipe
        case "dish": self = .dish
        case "wishes": self = .wishes
        case "wishlist": self = .wishList
        case "wish": self = .wish
        case "braindump": self = .brainDump
        case "breakdown": self = .breakDown
        case "edithome": self = .editHome
        case "findsetting": self = .findSetting
        case "whatiuse", "setupguide": self = .whatIUse
        case "switchonseveral": self = .switchOnSeveral
        case "calendarsandlists": self = .calendarsAndLists
        case "homeplace": self = .homePlace
        // Stage 3's screens, for looking at them in a Debug build with -InglenookMultiDevice YES.
        case "devices": self = .devices
        case "family": self = .family
        case "healthplan": self = .healthPlan
        case "dockedboard": self = .dockedBoard
        case "whatwehave": self = .whatWeHave
        case "plandinners": self = .planDinners
        // With "-InglenookHomeLink YES" (`HomeLinkSeed`). `homelink` is the source of that name.
        case "homelinknext": self = .homeLinkNext
        case "homecontrol": self = .homeControl
        case "homeautomations": self = .homeAutomations
        case "homecharts": self = .homeCharts
        case "homechart": self = .homeChart
        case "homechores": self = .homeChores
        case "homepresents": self = .homePresents
        case "homestickers": self = .homeStickers
        case "homestays": self = .homeStays
        case "homepins": self = .homePins
        case "outsideplaces": self = .outsidePlaces
        case "spokenathome": self = .spokenAtHome
        case "fromhome": self = .fromHome
        case "fromhomeread": self = .fromHomeRead
        case "fromhomechange": self = .fromHomeChange
        case "homepeople": self = .homePeople
        case "homephotos": self = .homePhotos
        case "homethisday": self = .homeThisDay
        case "homealbums": self = .homeAlbums
        case "homeremember": self = .homeRemember
        default:
            guard let id = ConnectorID.allCases.first(where: { $0.rawValue.lowercased() == name.lowercased() }) else { return nil }
            self = .source(id)
        }
    }

    /// The screen named after "-InglenookOpenSettings", if there is one.
    static var asked: SettingsScreen? {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        guard let flag = arguments.firstIndex(of: "-InglenookOpenSettings"), flag + 1 < arguments.count else { return nil }
        return SettingsScreen(named: arguments[flag + 1])
        #else
        return nil
        #endif
    }

    /// The tab it is in, or You.
    var place: MainPlace {
        switch self {
        case .weekNames: .calendar
        case .device, .briefing, .travel, .ways, .way, .newWay, .support, .voice, .look, .editHome, .evenings, .newsHeadlines, .thenPlay,
             .nextWeek, .nextWeekAsk, .nextWeekOffers, .nextWeekHard, .yourHealth, .matters: .you
        case .brain, .connections, .skills, .sent, .knows, .done, .madeByAI, .keep, .help, .screens, .privacy, .people, .addPerson, .source, .visitors, .visitor,
             .onlyMe, .shield, .webSearch, .devices, .family, .familyKey, .dockedBoard, .outsidePlaces, .spending, .spendingLimits, .spendingDay,
             .modelSizes, .sizeCheck, .everyModel, .emails, .emailsFound, .companyLogosSites, .bundledLogos, .whatIUse, .switchOnSeveral, .calendarsAndLists, .homePlace,
             .homeLinkNext, .spokenAtHome, .fromHome, .fromHomeRead, .fromHomeChange, .homePeople,
             .familyChats, .familyChat, .familyChatOption, .familyChatStart, .familyChatAbout: .settings
        case .deletedEvents, .deletedEvent: .settings
        case .health, .tidyUp, .checkIns, .meals, .bills, .chores, .addByVoice, .house, .laundry, .replace, .bins, .takeTurns, .clothes, .stillFits, .storedClothes,
             .stepsTogether, .workouts, .savings, .money, .statement, .savePayments, .spent, .placeLook, .otherLogos, .mailDates, .mailCleanUp,
             .whatToEat, .favourites, .pasteList, .cookeryBook, .weekShop: .everyday
        default: .family
        }
    }

    @MainActor @ViewBuilder var destination: some View {
        switch self {
        case .brain: BrainSettingsView()
        case .connections: ConnectionsView()
        case .skills: SkillsView()
        case .sent: LedgerView()
        case .knows: KnowsView()
        case .done: ActionLogView()
        case .madeByAI: MadeByAIView()
        case .keep, .privacy: PrivacySettingsView()
        case .help: HelpSettingsView()
        case .device: LockSettingsView()
        case .screens:
            #if os(iOS)
            ScreensSettingsView()
            #else
            EmptyView()
            #endif
        case .matters: WhatMattersView()
        case .health: FoodTrackingView()
        case .tidyUp: TidyUpView()
        case .person: FirstPersonScreen()
        case .yourHealth: YourHealthView()
        case .people: PeopleView()
        case .addPerson: AddPersonView()
        case .briefing: BriefingSettingsView()
        case .checkIns: CheckInsSettingsView()
        case .meals: MealsSettingsView()
        case .weekNames: WeekNamesView()
        case .travel: TravelSettingsView()
        case .support: ExtraSupportView()
        case .voice: VoiceSettingsView()
        case .source(let id): ConnectorView(manifest: ConnectorManifest.manifest(for: id))
        case .bills: BillsView()
        case .months: MoneyMonthsView()
        case .savings: MoneySavingsView()
        case .money: MoneyView()
        case .statement: StatementScreen()
        case .savePayments: SavePaymentsView()
        case .spent: SpentPaymentsView()
        case .emails: EmailsThatMatterView()
        case .emailsFound: SeededEmailsFound()
        case .newsHeadlines: NewsHeadlinesView()
        case .thenPlay: ThenPlayView()
        case .placeLook: PlaceLookPicker(name: "Coffee cart", place: "coffee cart", category: .eatingOut)
        case .companyLogosSites: CompanyLogosListView()
        case .bundledLogos: BundledLogosView()
        case .evenings: EveningsView()
        case .sitter: SitterSheetView()
        case .otherLogos: MonthPlaceLogosView(month: MoneyMonth(StatementDay(Date(), calendar: .current)))
        case .spending: SpendingView()
        case .appleSharing: AppleSharingView()
        case .spendingLimits: SpendingLimitsView(kind: .claude)
        case .spendingDay: SpendingDayView(kind: .claude, day: CostDay(Date(), calendar: .current))
        case .modelSizes: ModelChoosingView()
        case .sizeCheck:
            #if DEBUG
            SizeCheckView()
            #else
            EmptyView()
            #endif
        case .everyModel:
            #if DEBUG
            SeededModelsScreen()
            #else
            EmptyView()
            #endif
        case .mailDates: MailDatesView()
        case .mailCleanUp: MailCleanUpView()
        case .stars: StarsSettingsView()
        case .starsHistory: StarsHistoryView()
        case .stickers: ChildStickersView(person: "Percy")
        case .stickerSheet: StickerSheetScreen()
        case .stickersChosen: StickersKnownView(person: "Percy")
        case .aims: AimsView()
        case .aim: FirstAimScreen()
        case .newAim: NewAimScreen()
        case .stepsTogether: StepsTogetherView()
        case .familyKey: FamilyAIKeyView()
        case .house: HouseView()
        case .laundry: LaundryView()
        case .clothes: FirstClothesScreen()
        case .stillFits: FirstClothesScreen(look: true)
        case .storedClothes: StoredClothesView()
        case .replace, .bins, .takeTurns:
            #if DEBUG
            HouseFormScreen(form: self == .replace ? .replace : self == .bins ? .bins : .turns)
            #else
            EmptyView()
            #endif
        case .firsts: FirstsView()
        case .childFirsts: FirstsShot(part: .child)
        case .newFirst: FirstsShot(part: .newFirst)
        case .lookBack: FirstsShot(part: .lookBack)
        case .questions: QuestionsView(who: nil)
        case .newQuestion: FirstsShot(part: .newQuestion)
        case .books: BooksView()
        case .book: BooksShot(part: .book)
        case .newBook: BooksShot(part: .newBook)
        case .bookShelf: BookShelfView(shelf: .read)
        case .bookImport: BooksImportView()
        case .bookImported: BooksShot(part: .imported)
        case .bookSettings: BooksSettingsView()
        case .stories: StoriesView()
        case .storyFriends: StoryFriendsShot()
        case .storyBooks: HomeStoriesShot()
        case .workouts: WorkoutsShot()
        case .story: StoriesShot(part: .story)
        case .storyMoment: StoriesShot(part: .moment)
        case .newStory: StoriesShot(part: .newStory)
        case .playStory: StoriesShot(part: .play)
        case .saveStory: StoriesShot(part: .save)
        case .storyChapters: StoriesShot(part: .chapters)
        case .remembered: RememberedView()
        case .nextWeek: NextWeekSettingsView()
        case .nextWeekAsk: NextWeekShot(words: "")
        case .nextWeekOffers: NextWeekShot(words: "Not having choir on top of the big shop")
        case .nextWeekHard: NextWeekShot(words: "I can't cope with it all")
        case .deletedEvents: RecentlyDeletedView()
        case .deletedEvent: LastDeletedEventView()
        case .familyChats: FamilyChatsView()
        case .familyChat: FamilyChatShot(part: .chat)
        case .familyChatOption: FamilyChatShot(part: .option)
        case .familyChatStart: FamilyChatShot(part: .starting)
        case .familyChatAbout: FamilyChatShot(part: .details)
        case .ways: WaysView()
        case .way: FirstWayScreen()
        case .newWay: WayForm()
        case .chores: ChildChoresView(person: "Percy")
        case .daysOut: DaysOutView()
        case .outings: OutingHistoryView()
        case .crafts: CraftsView()
        case .craftMaterials: CraftMaterialsView()
        case .craftsMade: CraftsKnownView()
        case .noticed: NoticedView()
        case .visitors: VisitorsView()
        case .visitor: FirstVisitorScreen()
        case .gifts: GiftsView()
        case .giftPerson: GiftPersonScreen()
        case .collections: AllCollectionsView()
        case .collection: FirstCollectionScreen()
        case .collectionItem: FirstCollectionItemScreen()
        case .collectionLookUp: CollectionLookUpScreen()
        case .findPictures: CollectionJobScreen(kind: .pictures(only: nil))
        case .fixCollection: CollectionJobScreen(kind: .fix)
        case .checkPrices: CollectionJobScreen(kind: .prices(only: nil))
        case .collectionNames: CollectionNamesScreen()
        case .onlyMe: OnlyMeView()
        case .shield: ShieldRulesView()
        case .webSearch: WebSearchSettingsView()
        case .mealWeek: MealWeekView()
        case .look: LookSettingsView()
        case .shopping: GroceryListView()
        case .usualBuys: UsualBuysView()
        case .recipe: FirstRecipeScreen()
        case .dish: FirstDishScreen()
        case .wishes: WishListsView()
        case .wishList: FirstWishScreen(whole: true)
        case .wish: FirstWishScreen(whole: false)
        case .brainDump: BreakDownShot(dump: true)
        case .breakDown: BreakDownShot(dump: false)
        case .editHome: EditHomeView()
        case .findSetting: EmptyView()
        case .whatIUse: WhatIUseShot()
        case .switchOnSeveral: ConnectSeveralView()
        case .calendarsAndLists: CalendarsAndListsView()
        case .homePlace: HomePlaceView()
        case .devices: OwnDevicesView()
        case .family: FamilyView()
        case .healthPlan: HealthPlanView()
        case .dockedBoard:
            #if os(iOS)
            DockedBoardSettingsView()
            #else
            EmptyView()
            #endif
        case .whatWeHave: WhatWeHaveView()
        case .whatToEat: WhatToEatView()
        case .favourites: FavouritesView()
        case .pasteList: PastedListScreen()
        case .cookeryBook: RecipesView()
        case .weekShop: WeekShopView(days: PlanDinnersView.week(from: Date()))
        case .planDinners: PlanDinnersView(days: PlanDinnersView.week(from: Date()), rooms: [:])
        case .homeLinkNext: HomeLinkNextView()
        case .homeControl: HomeControlView()
        case .homeAutomations: HomeAutomationsView()
        case .homeCharts: HomeChartsView()
        case .homeChart: FirstHomeChartScreen(part: .chart)
        case .homeChores: FirstHomeChartScreen(part: .chores)
        case .homePresents: FirstHomeChartScreen(part: .presents)
        case .homeStickers: HomeOwnStickersView()
        case .homeStays: HomeStaysView()
        case .homePins: HomePinsView()
        case .outsidePlaces: OutsidePlacesView()
        case .spokenAtHome: SpokenAtHomeView()
        case .fromHome: HomeAbilitiesView()
        case .fromHomeRead: HomeAbilityView(abilityID: "watch.lately")
        case .fromHomeChange: HomeAbilityView(abilityID: "requests.film")
        case .homePeople: HomePeopleView()
        case .homePhotos: HomePhotosView()
        case .homeThisDay: HomeThisDayView()
        case .homeAlbums: HomeAlbumsView()
        case .homeRemember: HomeRememberView()
        }
    }
}

/// Read a bank statement over Money, as the sheet it is, with statements in it already.
private struct StatementScreen: View {
    @Environment(AppModel.self) private var model
    @State private var showing = false
    var body: some View {
        MoneyView()
            #if DEBUG
            .task {
                // A sheet opened as the tabs appear is sometimes dropped.
                try? await Task.sleep(for: .seconds(0.7))
                showing = true
            }
            .sheet(isPresented: $showing) { StatementView(bills: model.spendingBills, reading: MoneyMonthsSeed.sparrow(now: Date())).talksInFront() }
            #endif
    }
}

#if DEBUG
/// See every model on its invented list, for a shot. Everywhere else only a tap asks for it.
private struct SeededModelsScreen: View {
    @Environment(AppModel.self) private var model
    @State private var list = ModelListing()

    var body: some View {
        EveryModelView(kind: .claude, list: list, chosen: BrainChoice(kind: .claude)) { _ in }
            .onAppear { if SizeSeed.isOn { list.ask(.claude, model: model) } }
    }
}
#endif

/// The first visitor's page, for a shot.
private struct FirstVisitorScreen: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        if let visitor = model.vault.visitors.byName.first { VisitorView(visitorID: visitor.id) }
    }
}

/// The first aim under way, for a shot.
private struct FirstAimScreen: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        if let aim = model.aimsShowing().first { AimView(aimID: aim.id) }
    }
}

/// The form for a new aim, over the list, as the sheet it is, for a shot.
private struct NewAimScreen: View {
    @State private var showing = true
    var body: some View {
        AimsView().sheet(isPresented: $showing) { AimForm(subject: AimForm.Subject(idea: .walks)).talksInFront() }
    }
}

/// The first gift person's page, for a shot.
private struct GiftPersonScreen: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        if let person = model.vault.gifts.people.first { GiftPersonView(personID: person.id) }
    }
}

/// The sheet a child picks a sticker from, over Percy's screen, for a shot.
private struct StickerSheetScreen: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        ChildChoresView(person: "Percy")
            #if DEBUG
            .task {
                // A sheet opened as the tabs appear is sometimes dropped.
                try? await Task.sleep(for: .seconds(0.7))
                model.stickerDesk.open(StickerSeed.asks)
            }
            #endif
    }
}

/// The first collection, for a shot.
private struct FirstCollectionScreen: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        if let collection = model.vault.collections.collections.first { CollectionView(collectionID: collection.id) }
    }
}

/// The first thing with a picture in the first collection, or its first thing, for a shot.
private struct FirstCollectionItemScreen: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        if let collection = model.vault.collections.collections.first,
           let item = collection.items.first(where: { $0.picture != nil }) ?? collection.items.first {
            CollectionItemView(itemID: item.id, collectionID: collection.id)
        }
    }
}

/// "Has … got it?" over the first collection, as the sheet it is, for a shot.
private struct CollectionLookUpScreen: View {
    @Environment(AppModel.self) private var model
    @State private var showing = true
    var body: some View {
        let owner = model.vault.collections.collections.first?.owner
        let arguments = ProcessInfo.processInfo.arguments
        let words = arguments.firstIndex(of: "-InglenookLookUpWords").flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil } ?? ""
        FirstCollectionScreen()
            .sheet(isPresented: $showing) { CollectionLookUpView(owner: owner, collectionID: nil, startWords: words).talksInFront() }
    }
}

/// Names you've chosen over the first collection, as the sheet it is. "-InglenookSeedPictures rough" has one.
private struct CollectionNamesScreen: View {
    @Environment(AppModel.self) private var model
    @State private var showing = true
    var body: some View {
        FirstCollectionScreen()
            .sheet(isPresented: $showing) {
                if let collection = model.vault.collections.collections.first { HeardNamesView(collectionID: collection.id).talksInFront() }
            }
    }
}

/// Fix or Find pictures over the first collection, as the sheet it is.
private struct CollectionJobScreen: View {
    @Environment(AppModel.self) private var model
    let kind: CollectionJob.Kind
    @State private var showing = true
    var body: some View {
        FirstCollectionScreen()
            .sheet(isPresented: $showing) {
                if let collection = model.vault.collections.collections.first {
                    CollectionJobSheet(kind: kind, collectionID: collection.id).talksInFront()
                }
            }
    }
}

/// Opens the page a test asked for, once, the first time the place it is in shows.
private struct OpensAskedScreen: ViewModifier {
    @Environment(AppModel.self) private var model
    let place: MainPlace
    @State private var opened: SettingsScreen?
    @State private var looked = false

    func body(content: Content) -> some View {
        content
            .navigationDestination(item: $opened) { $0.destination }
            .onAppear {
                guard !looked else { return }
                looked = true
                // Family's own front page is what `findsetting` asks for.
                guard model.isUITest, let asked = SettingsScreen.asked, asked.place == place, asked != .findSetting else { return }
                opened = asked
            }
    }
}

extension View {
    /// In test mode, opens the page named after "-InglenookOpenSettings" if it is in this place.
    func opensAskedScreen(in place: MainPlace) -> some View {
        modifier(OpensAskedScreen(place: place))
    }
}

/// The short set-up as the sheet it is, over Help, for a shot and for a test.
private struct WhatIUseShot: View {
    @State private var showing = false

    var body: some View {
        HelpSettingsView()
            .task {
                // A sheet opened as the tabs appear is sometimes dropped.
                try? await Task.sleep(for: .seconds(0.7))
                showing = true
            }
            .sheet(isPresented: $showing) { WhatIUseView().talksInFront() }
    }
}

/// Percy's page, or the first person's, for a shot.
private struct FirstPersonScreen: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let people = model.vault.profiles.people
        if let person = people.first(where: { $0.name == "Percy" }) ?? people.first { PersonPage(personID: person.id) }
    }
}

/// The seeded emails, opened on the Capture sheet as a tap on Home's line opens them.
private struct SeededEmailsFound: View {
    @Environment(AppModel.self) private var model
    @State private var showing = false

    var body: some View {
        Color.clear
            .task {
                // A sheet opened as the tabs appear is sometimes dropped.
                try? await Task.sleep(for: .seconds(0.7))
                model.openSavedEmails()
                showing = true
            }
            .sheet(isPresented: $showing) { CaptureView().talksInFront() }
    }
}
