import Foundation

public enum ConnectorID: String, Codable, CodingKeyRepresentable, Sendable, CaseIterable, Hashable {
    case calendar
    case reminders
    case memory
    case photos
    case messages
    case mail
    case invites
    case shortcuts
    case gmail
    case homeAssistant
    case family
    case capture
    /// Inglenook's own check-ins and their history, for a brain to suggest when they ask (roadmap 8.9).
    case checkIns
    case profiles
    case travel
    /// The meal plan and the recipe book, for a brain to suggest meals from (roadmap 2.14).
    case meals
    /// Apple Health's nutrition figures, on iPhone and iPad: the link with diet apps (roadmap 2.14).
    case health
    /// Apple Health's steps, switched on apart from nutrition (28 Dec 2026).
    case healthSteps
    /// Apple Health's stand hours, from an Apple Watch, and Inglenook's own reminders to stand (28 Dec 2026).
    case healthStanding
    /// Apple Health's workouts and exercise minutes, for a health plan (28 Dec 2026).
    case healthActivity
    /// Apple Health's weight, shown only as a trend, for a health plan (28 Dec 2026).
    case healthWeight
    /// Open Food Facts, for what is on a packet, by its barcode (roadmap 2.14).
    case foodLabels
    /// Pictures of what is in a collection: Open Products Facts by barcode, and the shops' and makers' sites
    /// the person agrees to, one by one (30 Dec 2026).
    case productPictures
    /// One checked food photo at a time to Claude, on the user's own key (28 Dec 2026).
    case foodPhotos
    /// One checked photo of the fridge, cupboard or freezer at a time to Claude, on the user's own key (30 Dec 2026).
    case fridgePhotos
    /// One person's own list of books and what they thought of them, for a question about it (30 Dec 2026).
    case myBooks
    /// What was said in past conversations, for a question that goes back to one (1 Jan 2027).
    case conversations
    /// Open Library, for a book's author, year, pages and series, by its ISBN or its title and author (30 Dec 2026).
    case bookDetails
    /// A picture or file the person attaches to an everyday question, sent to Claude on their own or the family's key
    /// when they tap Send or say yes (31 Dec 2026).
    case askPictures
    /// Web search through the brain chosen for Ask, when it is Claude, ChatGPT or Gemini on the
    /// user's own key, with the privacy shield (25 Dec 2026).
    case webSearch
    /// Apple Weather for the family's area, for the week, the Board and Today (26 Dec 2026).
    case weather
    /// Apple Maps, for ideas for a day out (26 Dec 2026).
    case daysOut
    /// The parts of the vault kept in step between one person's own devices, sealed, through their own
    /// iCloud (stage 3, Michael's answer 84, 27 Dec 2026). Planned: it can't be switched on yet.
    case ownDevices
    /// Drawing a sticker the pack hasn't got, with Claude on the user's own key (29 Dec 2026).
    case newStickers
    /// Writing a story about the family's own story friends, in words only (1 Jan 2027).
    case storyBooks
    case storyPictures
    /// Home workouts planned with the AI chosen for questions (`WorkoutAsk`).
    case workoutPlans
    /// What kind of place a name on a statement is, from Claude on the user's own key (29 Dec 2026).
    case placeSorting
    /// The logos of a fixed list of well-known companies, each from its own site, with no key (30 Dec 2026).
    case companyLogos
    /// The logos of other places money goes to: their websites from Claude, then each site the person allows (30 Dec 2026).
    case placeLogos
    /// The BBC's own list of top stories, for the news read out (30 Dec 2026).
    case news
    /// How a line or a London bus is running, from Transport for London (30 Dec 2026).
    case tflStatus
    /// The next trains between two stations, from National Rail, on the person's own free key (30 Dec 2026).
    case nationalRail
    /// The family's own Home Assistant, sent what its screen shows (29 Dec 2026). Planned, and hidden in
    /// this build (`HomeLink.inThisBuild`).
    case homeLink
    /// Controlling that home from an adult's own phone (30 Dec 2026). Planned, and hidden as the link is.
    case homeControl
    /// What that home can do through the services it holds, such as films, downloads and photos (30 Dec 2026).
    /// Planned, and hidden as the link is.
    case homeAbilities
    /// The person's own Apple Watch, shown what the briefing's level allows outside the lock (30 Dec 2026).
    case watch = "appleWatch"
}

/// What a connector is allowed to touch, declared once. The Connections screen, the network guard
/// and the public "what it sends" page all read from these declarations.
public struct ConnectorManifest: Sendable, Hashable, Identifiable {
    public enum Status: String, Sendable { case ready, planned }

    public let id: ConnectorID
    public let name: String
    public let reads: String
    public let writes: String
    /// Hosts this connector may reach when it is on. Empty means it never uses the network.
    public let hosts: [String]
    /// True when the user supplies the host (Home Assistant on their own network).
    public let userSuppliedHost: Bool
    public let status: Status
    /// The most a cloud brain, or an AI app through the Mac connector, may see of this source when
    /// Inglenook chose the brain's limits: Private Cloud Compute, Ollama, the Claude app and Mac apps.
    /// Gmail is Nothing: no mail leaves the device for a brain.
    public let maxCloudVisibility: CloudVisibility
    /// The most a brain on the user's own account (Claude, ChatGPT or Gemini with their key) may see.
    /// The user set that account up and pays for it, so the choice is theirs: Capture can go up to
    /// Everything. Photos and Gmail keep their caps.
    /// `AccessPolicy` holds every grant to this, whatever the user picks.
    public let ownKeyMaxCloudVisibility: CloudVisibility
    /// Where its actions go when they leave the device, for a source that hands them to iOS
    /// rather than using the network itself: "Messages", "Mail", "Shortcuts". Nil when nothing leaves.
    public let leavesDeviceThrough: String?
    /// The most Inglenook itself may do with this source. Capture only reads what you hand it:
    /// what it adds goes through Calendars and Reminders, under their own grants.
    public let maxAccess: AccessLevel

    init(id: ConnectorID, name: String, reads: String, writes: String, hosts: [String],
         userSuppliedHost: Bool, status: Status, maxCloudVisibility: CloudVisibility = .full,
         ownKeyMaxCloudVisibility: CloudVisibility? = nil,
         leavesDeviceThrough: String? = nil, maxAccess: AccessLevel = .readWrite) {
        self.id = id
        self.name = name
        self.reads = reads
        self.writes = writes
        self.hosts = hosts
        self.userSuppliedHost = userSuppliedHost
        self.status = status
        self.maxCloudVisibility = maxCloudVisibility
        self.ownKeyMaxCloudVisibility = max(ownKeyMaxCloudVisibility ?? maxCloudVisibility, maxCloudVisibility)
        self.leavesDeviceThrough = leavesDeviceThrough
        self.maxAccess = maxAccess
    }

    public static let all: [ConnectorManifest] = [
        ConnectorManifest(
            id: .calendar, name: "Calendars",
            reads: "Events from every calendar account on this device, iCloud and Google included",
            writes: "New events, and deletes you confirm: events, duplicates and unused calendars",
            hosts: [], userSuppliedHost: false, status: .ready),
        ConnectorManifest(
            id: .reminders, name: "Reminders",
            reads: "Reminders and lists, shared lists included",
            writes: "New reminders, completing them, chores and bills you ask AI to build, and deletes you confirm: old completed reminders and empty lists",
            hosts: [], userSuppliedHost: false, status: .ready),
        ConnectorManifest(
            id: .memory, name: "Memory",
            reads: "Facts and preferences Inglenook has saved",
            writes: "New facts the AI proposes",
            hosts: [], userSuppliedHost: false, status: .ready),
        ConnectorManifest(
            id: .photos, name: "Photos",
            reads: "Dates, places, types and small previews of photos on this device, to find duplicates and blurry shots, to look photos up, and to show you what it found. Photos only in iCloud are not downloaded.",
            writes: "Moves photos you confirm to Recently Deleted (iOS asks too), favourites, and albums you name.",
            // Read on the device with PhotoKit and Vision, so no host. A cloud brain gets dates, counts
            // and labels at most: never pixels, places or text found in a photo. That's all `photos.find`
            // returns to any brain, so there's nothing more to offer a brain on the user's own key yet.
            hosts: [], userSuppliedHost: false, status: .ready, maxCloudVisibility: .summary),
        // The four below only hand a draft to iOS. They read nothing, so a cloud brain sees nothing of them,
        // and they have no hosts: iOS sends the message, the email or the invite, or runs the Shortcut, itself,
        // and only after the user taps Confirm in Inglenook and then Send (rule 4).
        ConnectorManifest(
            id: .messages, name: "Messages",
            reads: "Nothing",
            writes: "Fills in a message for you to check in Messages. It goes only when you tap Send. iPhone and iPad only",
            hosts: [], userSuppliedHost: false, status: .ready, maxCloudVisibility: .none,
            leavesDeviceThrough: "Messages"),
        ConnectorManifest(
            id: .mail, name: "Mail",
            reads: "Nothing",
            writes: "Fills in an email for you to check in your mail app. It goes only when you tap Send",
            hosts: [], userSuppliedHost: false, status: .ready, maxCloudVisibility: .none,
            leavesDeviceThrough: "Mail"),
        ConnectorManifest(
            id: .invites, name: "Event invites",
            reads: "Nothing of its own. It shares an event from Calendars, so Calendars must be on",
            writes: "Shares an event as an invite file through the share sheet, to the people and app you pick",
            hosts: [], userSuppliedHost: false, status: .ready, maxCloudVisibility: .none,
            leavesDeviceThrough: "the app you pick"),
        ConnectorManifest(
            id: .shortcuts, name: "Shortcuts",
            reads: "Nothing",
            writes: "Opens a Shortcut by name, only one you list here once this is on",
            hosts: [], userSuppliedHost: false, status: .ready, maxCloudVisibility: .none,
            leavesDeviceThrough: "Shortcuts"),
        ConnectorManifest(
            id: .gmail, name: "Gmail",
            reads: "In the last 30 days of your inbox: emails from senders you list, or with words such as \"school trip\", to find dates. For Clean up, only who sent each one and its mailing list. Read when you open Inglenook, never kept",
            writes: "At Read and write: archives newsletters you choose, under a label, in batches you approve, with Undo. Never deletes, and never sends an email",
            // `MailCleanUp` and `GoogleOAuth` make every request. A one-click unsubscribe goes to the
            // sender's own address, after a sheet naming it, with an allowance for that one request
            // (`OneOffAllowance`). No mail leaves the device for a brain.
            hosts: ["gmail.googleapis.com", "oauth2.googleapis.com", "accounts.google.com"],
            userSuppliedHost: false, status: .ready, maxCloudVisibility: .none),
        ConnectorManifest(
            id: .homeAssistant, name: "Home Assistant",
            reads: "The names of your to-do lists, and the open items on the one you pick in Everyday, Shopping list, Add by voice",
            writes: "Items on that list: adds them and ticks them off. Nothing else in your home is read or changed",
            // The address is the user's own (rule 1). No brain sees anything from it.
            hosts: [], userSuppliedHost: true, status: .ready, maxCloudVisibility: .none),
        ConnectorManifest(
            id: .family, name: "Family",
            reads: "What your family shares with you: members, adults and children, whose calendar or list is whose, who does each chore, children's stars, their stickers, themes and paths to a reward if you switch that on, family aims and the days they were done if you switch that on, a child's collection if it is switched on, who an event is for, meals, recipes and who eats elsewhere if you both switch that on, facts marked shared, the family's chat if you switch it on, the family's settings (Home Assistant's address, shops, staples, stars, rewards and week names), an AI key made for the family, and \"please add this\" requests",
            writes: "The items you choose to share, sealed on this device with your family's own keys. Your personal memory is never shared, and neither are profiles, allergies, ages, health details, gift ideas, anything from email or anything marked Only me. Steps you share with another adult never go through iCloud: they go straight to their phone nearby, or through your home, sealed for that phone. With the family chat on, what you write in it, and a sign that says only that you did.",
            // Sent through iCloud (CloudKit), which iOS runs itself, so there is no host for NetworkGuard.
            // Only sealed items go: Apple sees sizes and times, never the contents. No Inglenook server.
            hosts: [], userSuppliedHost: false, status: .planned),
        ConnectorManifest(
            id: .capture, name: "Capture",
            reads: "Only the text, photo or link you paste, pick or drop on the Capture sheet, or share to Inglenook. Text in a photo is read on this device. Nothing is kept: it is dropped when you close the sheet.",
            writes: "Nothing itself. Events and reminders you add from it go through Calendars and Reminders, and shopping onto Inglenook's own list. On iPhone and iPad, what you share to Inglenook waits sealed until you next unlock it, for at most 3 days.",
            // Links are never fetched, so no host. A cloud brain sees a capture only after you tap Ask
            // on it, and then at most the lines with a date in them, or all of it for a brain on the
            // user's own key if they choose Everything. It starts at Nothing, like every source.
            hosts: [], userSuppliedHost: false, status: .ready, maxCloudVisibility: .summary,
            ownKeyMaxCloudVisibility: .full, maxAccess: .read),
        ConnectorManifest(
            id: .checkIns, name: "Check-ins",
            reads: "Your check-ins: each one's words and times, what Inglenook has counted from its history, and notes you added to a day",
            writes: "Changes to when a check-in asks, which you confirm. Each runs as a 7 day trial you can keep or undo",
            // Kept in the vault, so no host. A cloud brain sees at most the words, times and counts;
            // notes go only to a brain on the user's own key, and only if they choose Everything.
            hosts: [], userSuppliedHost: false, status: .ready, maxCloudVisibility: .summary,
            ownKeyMaxCloudVisibility: .full),
        ConnectorManifest(
            id: .foodLabels, name: "Food labels",
            reads: "Nothing of yours. With it on, a barcode you scan or type is looked up at Open Food Facts, which answers with the product's name, brand, figures and allergens",
            writes: "In the vault: each answer, so a product is asked for once, and the item you say it is. Delete one in Everyday, Shopping list, Food labels",
            // One host, and only the barcode goes. A label is public information about a product,
            // but which products a family buys is theirs, so no brain is shown them.
            hosts: [FoodLabels.host], userSuppliedHost: false, status: .ready, maxCloudVisibility: .none, maxAccess: .read),
        ConnectorManifest(
            id: .productPictures, name: "Product pictures",
            reads: "Nothing of yours. With it on, Find pictures, Fix and Check prices look for a picture and the price of each thing in a collection: by its barcode at Open Products Facts, then on the pages of a maker or shop that list the range or are about that one thing. The pages are found by Web search. Each site is off until you agree to it by name",
            writes: "In the vault, on this device only: the pictures you keep, with the site and the day, encrypted and deleted with the thing, and which sites you agreed to. With the collection: the last few prices seen, each with the site, its page and the day",
            // These two answer by barcode. A shop's site isn't a host here: it is agreed to by name, and a
            // fetch has a guard of its own for that one host (`Vault.pictureGuard`). A site is sent the address
            // of its own page and nothing else (`ShopAddress.request`). No brain is shown it as a source.
            hosts: [PictureLookUp.host, PictureLookUp.imageHost], userSuppliedHost: false, status: .ready, maxCloudVisibility: .none, maxAccess: .read),
        ConnectorManifest(
            id: .foodPhotos, name: "Food photos",
            reads: "A photo of a meal you take or choose, for the adult whose device this is. Apple's on-device model names the foods, and the picture is checked on this device for faces, people, documents, screens and codes. Nothing is added to or taken from your photo library",
            writes: "In the vault, on this device only and for 35 days: each meal you save, by its name, its day and whether you marked it as a takeaway or a snack. Then only each month's counts, until you delete them: meals, takeaways and snacks. Never the picture or a figure. With Apple Health: nutrition at Read and write, the one figure you confirm goes there",
            // One host, on the user's own key, and only the picture on screen after Send. A photo's
            // guard allows only that host (`Vault.foodPhotoGuard`). No brain is shown it as a source.
            hosts: [FoodPhotoAsk.host], userSuppliedHost: false, status: .ready, maxCloudVisibility: .none, maxAccess: .read),
        ConnectorManifest(
            id: .fridgePhotos, name: "Fridge photos",
            reads: "A photo of your fridge, cupboard or freezer you take or choose under Use what we have, so Claude can name the foods in it. The picture is checked on this device first for faces, people, documents, screens and codes, and goes only when you look at it and tap Send",
            writes: "In the vault: the foods you confirm, in What we have in. Never the picture, or a food you haven't confirmed",
            // As for a food photo: one host, a guard of its own (`Vault.fridgePhotoGuard`), and no brain is shown it.
            hosts: [FoodPhotoAsk.host], userSuppliedHost: false, status: .ready, maxCloudVisibility: .none, maxAccess: .read),
        ConnectorManifest(
            id: .askPictures, name: "Pictures you ask about",
            reads: "A photo you take or choose, or a PDF or text file, that you attach to a question. It goes to Claude only when you tap Send or say yes. A photo is drawn again first, with no place, date or camera in it, and checked on this device for security codes and bank cards",
            writes: "Nothing. It is never kept: it goes from memory at a lock, on a new conversation or when you remove it",
            // Sent with its own look at the switch (`Vault.askPicturesGuard`). No brain is shown it any other way.
            hosts: [EverydayRequest.host], userSuppliedHost: false, status: .ready, maxCloudVisibility: .none, maxAccess: .read),
        ConnectorManifest(
            id: .myBooks, name: "My books",
            reads: "The books you've logged and what you thought of them, only for a question about your books that Inglenook can't answer by itself. A book marked Only me, as each is to start with, is never shown to an AI off this device",
            writes: "Nothing. No AI can add to your books or change one",
            // Kept in the vault, so no host. Only a brain on the user's own key may be given any, and only what isn't
            // Only me (`BookBrief`, `ContextGate`). Mac apps, Private Cloud Compute, Ollama and the Claude app never are.
            hosts: [], userSuppliedHost: false, status: .ready, maxCloudVisibility: .none,
            ownKeyMaxCloudVisibility: .full, maxAccess: .read),
        ConnectorManifest(
            id: .conversations, name: "Past conversations",
            reads: "What you asked before and the answers, only for a question that looks back, such as \"What did we decide about the holiday?\". Each AI sees only conversations you had with that AI. Apple's AI on this device may see them all. Never a private chat, one shared with the family, or anything from Apple Health",
            writes: "Nothing. How long conversations are kept is in Settings, Privacy",
            // Kept in the vault already, so no host. Only a brain on the user's own key may be given any, and only what it
            // said itself (`PastSearch`, `ContextGate`). Mac apps, Private Cloud Compute, Ollama and the Claude app never are.
            hosts: [], userSuppliedHost: false, status: .ready, maxCloudVisibility: .none,
            ownKeyMaxCloudVisibility: .full, maxAccess: .read),
        ConnectorManifest(
            id: .bookDetails, name: "Book details",
            reads: "Nothing of yours but the one book you tap Look up on: its ISBN, or its title and author if it has none. Never whether you've read it, your stars or what you thought",
            writes: "In the vault, with that book: the author, year, pages and series you choose to use",
            // One host, asked about one book at a time. What comes back is four details, never a picture (`BookLookUp`).
            hosts: [BookLookUp.host], userSuppliedHost: false, status: .ready, maxCloudVisibility: .none, maxAccess: .read),
        ConnectorManifest(
            id: .webSearch, name: "Web search",
            reads: "Nothing of yours. What you ask to look up, in the conversation, hands-free or in a skill, cleaned on this device first: names become \"a 9-year-old who likes swimming\", and addresses, postcodes, phone numbers, emails, dates of birth and account numbers are taken out",
            writes: "In the Sent log, the exact text of each search and the kinds of detail taken out, kept for 30 days",
            // Only the cleaned search goes, to the one company agreed to: the brain chosen for Ask
            // on the user's key. A search's guard allows only that brain's host (`Vault.webSearchGuard`).
            // No brain is shown it as a source; what comes back is read as results and can't
            // propose a change (rule 4).
            hosts: ["api.anthropic.com", "api.openai.com", "generativelanguage.googleapis.com"], userSuppliedHost: false, status: .ready, maxCloudVisibility: .none, maxAccess: .read),
        ConnectorManifest(
            id: .health, name: "Apple Health: nutrition",
            reads: "On iPhone and iPad: the calories, protein, carbohydrate, fat, sugars, fibre and salt logged in Health as eaten, by any app, for the things you track. Read when you look, never kept",
            writes: "At Read and write, a planned meal's figures when you mark it eaten, marked as Inglenook's in Health. You can remove them all here",
            // HealthKit is on the device and iOS asks for each kind of data, so no host. No brain
            // sees these figures at all, and they never reach the widget or another device.
            hosts: [], userSuppliedHost: false, status: .ready, maxCloudVisibility: .none),
        ConnectorManifest(
            id: .healthSteps, name: "Apple Health: steps",
            reads: "On iPhone and iPad: your steps for today and the last 7 days. Read when you look, never kept. Apple's on-device AI sees them when you ask it about them, and no other AI ever does. Another adult sees today's, with your goal, only if you share them in Steps together, which needs Family",
            writes: "Nothing in Health. In the vault, on this device only: the goal you set and when the afternoon nudge comes",
            // On the device, so no host. Capped at Nothing for every brain that leaves it, on the user's
            // own key and in Private Cloud Compute too (Michael, 28 Dec 2026).
            hosts: [], userSuppliedHost: false, status: .ready, maxCloudVisibility: .none, maxAccess: .read),
        ConnectorManifest(
            id: .healthStanding, name: "Apple Health: standing",
            reads: "On iPhone and iPad: the stand hours your Apple Watch counted, for today and the last 7 days, and the times of your calendar's events, to keep reminders out of their way. Read when you look, never kept. Apple's on-device AI sees your stand hours when you ask it about them, and no other AI ever does",
            writes: "Nothing in Health. In the vault, on this device only: the hours and days you choose for reminders to stand",
            hosts: [], userSuppliedHost: false, status: .ready, maxCloudVisibility: .none, maxAccess: .read),
        ConnectorManifest(
            id: .healthActivity, name: "Apple Health: activity",
            reads: "On iPhone and iPad, for a health plan: your workouts and exercise minutes for this week and the four before; and, only if you switch it on in Family aims, the last 7 days' workouts, to offer to count one. Read when you look, never kept. Apple's on-device AI sees each week's totals when you ask it about them, and no other AI ever does",
            writes: "Nothing in Health. In the vault, on this device only: your health plan's goal and targets",
            hosts: [], userSuppliedHost: false, status: .ready, maxCloudVisibility: .none, maxAccess: .read),
        ConnectorManifest(
            id: .healthWeight, name: "Apple Health: weight",
            reads: "On iPhone and iPad, for a health plan: your weight for the last 4 weeks, shown only as a trend. Read when you look, never kept. Apple's on-device AI sees the trend in words when you ask it about it, and no other AI ever does",
            writes: "Nothing",
            hosts: [], userSuppliedHost: false, status: .ready, maxCloudVisibility: .none, maxAccess: .read),
        ConnectorManifest(
            id: .meals, name: "Meals",
            reads: "The meals planned for the next two weeks and who each is for, and your recipes. The names of foods you have in, only when you ask for a dish for them. Never what anyone tracks, the shopping list, your shops or prices",
            writes: "Puts a dish on the plan, saves a recipe, or adds to the shopping list, when you say yes. Each recipe an AI suggests is marked as its own in Everyday, Recipes",
            // Kept in the vault, so no host. A cloud brain gets at most titles, with people as labels
            // such as "Child B"; ingredients go only to a brain on the user's own key, if they choose
            // Everything. Off until switched on: meals work with no brain (rule 12).
            hosts: [], userSuppliedHost: false, status: .ready, maxCloudVisibility: .summary,
            ownKeyMaxCloudVisibility: .full),
        ConnectorManifest(
            id: .profiles, name: "Profiles",
            reads: "The family profiles you keep in Settings, People and invites: ages, likes, dislikes, food, allergies, access needs, memberships and notes, and your home area, travel and budget for days out",
            writes: "Adds a like, food, allergy or other tag to a profile, or a collection you asked for, when you say yes, or, if you choose, under Learn and show me. A person you ask AI to build always waits for your yes. Each one is listed in What Inglenook knows",
            // Kept in the vault, so no host. A cloud brain gets at most ages and interests under labels
            // such as "Child B, 9", with every allergy; names and notes go only to a brain on the
            // user's own key, and only if they choose Everything (Michael's decision, 13 Dec 2026).
            hosts: [], userSuppliedHost: false, status: .ready, maxCloudVisibility: .summary,
            ownKeyMaxCloudVisibility: .full),
        ConnectorManifest(
            id: .travel, name: "Travel times",
            reads: "The place of each event in the next day, and your home if you save it in Settings, People and invites, Where home is, or where this device is while Inglenook is open",
            writes: "Nothing. Leave-by times are worked out while Inglenook is open and kept in memory only",
            // MapKit makes the request itself, as Apple Maps does, so there is no host for NetworkGuard
            // (rule 1 names Apple Maps, 13 Dec 2026). Apple gets the start and end of each journey.
            // Each lookup goes in the Sent log as "Apple Maps", with the time and no places. No brain
            // sees anything of it.
            hosts: [], userSuppliedHost: false, status: .ready, maxCloudVisibility: .none, maxAccess: .read),
        ConnectorManifest(
            id: .weather, name: "Weather",
            reads: "The week's forecast for your area: the address or the town in Settings, People and invites, Where home is. In the conversation, any other place you ask about. For a whole day out, each place shown",
            writes: "Nothing. The forecast is kept in memory only, while Inglenook is open, or outside the lock while the Board is up as a screen on an iPad",
            // WeatherKit makes the request itself, as MapKit does, so there is no host for NetworkGuard
            // (rule 1 names Apple Weather). Apple gets the area, to about a kilometre, or as rough as
            // the user chose for the docked Board (`WeatherAccuracy`). Each look-up goes in the Sent log
            // as "Apple Weather". No brain sees anything of it.
            hosts: [], userSuppliedHost: false, status: .ready, maxCloudVisibility: .none, maxAccess: .read),
        ConnectorManifest(
            id: .daysOut, name: "Days out",
            reads: "Places to visit near you, from Apple Maps, how long the journey takes, and car parks and places to eat near the best three. With Weather on, the forecast there",
            writes: "In the vault: the days out you add or choose, what to take, who went and how each person liked them, how you like to go, and ideas you passed over. All of it is in What Inglenook knows. A day you tap Go with this one for also goes in your calendar, when Calendars is set to read and write",
            // MapKit makes the request itself, as for travel times. Apple gets your area to about a kilometre,
            // a kind of place such as "castle", each place whose journey is asked for, with the day and time to be
            // there, or that is looked round for car parks and cafés. Never who is going. Prices are Web search's, on a tap of their own.
            hosts: [], userSuppliedHost: false, status: .ready, maxCloudVisibility: .none, maxAccess: .read),
        ConnectorManifest(
            id: .ownDevices, name: "Your devices",
            reads: "The parts of the vault your own devices keep in step, as each of them sends them: memory, skills (each arrives as a proposal for your yes), profiles, whose calendar or list is whose, calendars hidden and who owns an event, Only me, check-ins, Sit with me sessions, stars and stickers, family aims, days out, bills, meals, gift ideas, wish lists, your books, collections, your settings for voice, travel and the week, and your setup: what each source may do, which AI answers, what Home shows and your own AI keys",
            writes: "Those parts, sealed on this device with a key only your approved devices hold, in your own iCloud's private database. Never another sign-in or password, the Home Assistant token, the Sent log, conversations, where you were or which profile is you",
            // Sent through iCloud (CloudKit), which iOS runs itself, so there is no host for NetworkGuard.
            // Only sealed records go: Apple sees sizes and times, never the contents. Each sync is a
            // Sent log line (`OwnDeviceSyncReport.sentLog`). No brain is shown it as a source.
            hosts: [], userSuppliedHost: false, status: .planned, maxCloudVisibility: .none),
        ConnectorManifest(
            id: .newStickers, name: "New stickers",
            reads: "Nothing of yours. With it on, the few words you type for a new sticker, such as \"a purple dragon\", go to Claude on your own key. The screen shows those words first, and nothing else goes: no name, age, place or reason",
            writes: "In the vault: a drawing you tap Use it on, with the words that asked for it, to delete in What Inglenook knows",
            // One host, with a guard of its own (`Vault.newStickersGuard`). No brain is shown a chore, a
            // sticker or a child, and what comes back can only be plain shapes (`StickerDrawing`).
            hosts: [StickerArtist.host], userSuppliedHost: false, status: .ready, maxCloudVisibility: .none, maxAccess: .read),
        ConnectorManifest(
            id: .storyBooks, name: "Story books",
            reads: "With it on, when you make a story: what the friends you put in it are like, under labels such as Friend A, and where it is, what goes wrong and what to leave out, as you typed them. The exact words are on the screen before they go. Never a child's name, age or photo, a drawing, or whose fear something is",
            writes: "In the vault, on this device only: each story that passed its checks, for you to read before anyone else. One you haven't read goes after 7 days. What to leave out for each child, and what a friend remembers if you tick it",
            // Only the brain chosen for questions, when it is on the person's own key, and only from Make a story
            // (`StoryAsk`). No other request is given any of it: it is no item of anyone's context.
            hosts: [], userSuppliedHost: false, status: .ready, maxCloudVisibility: .none, ownKeyMaxCloudVisibility: .full, maxAccess: .read),
        ConnectorManifest(
            id: .workoutPlans, name: "Workout plans",
            reads: "With it on, when you choose Plan it with AI: the kit you have at home, your goal, the days and minutes, the movements to leave out and never why, and your answers to up to five questions. What you did lately only if you tick it each time. The exact words are on the screen before they go. Never your weight, height or age, anything from Apple Health or your health plan, a condition, an injury or a safety answer",
            writes: "Nothing by itself. The plan that comes back is made only of Inglenook's own exercises, checked here, and starts when you tap. What you record is kept in the vault, on this device only",
            // Only the brain chosen for questions, when it is on the person's own key (`WorkoutAsk`). No other request
            // is given any of it, but that Apple's on-device brain may be shown sessions for a question about them.
            hosts: [], userSuppliedHost: false, status: .ready, maxCloudVisibility: .none, ownKeyMaxCloudVisibility: .full, maxAccess: .read),
        ConnectorManifest(
            id: .storyPictures, name: "Painted pictures",
            reads: "With it on, when you ask for a picture: what a story friend looks like, under a label such as Friend A, the words of the story's page, the pictures you've already agreed, and a photo of their drawing if you say so. The exact words and pictures are on the screen before they go. The age group the story is for goes too, such as 5 to 7, and the name of a favourite from a book or a programme if you switch that on. Never a child's name, age or photo",
            writes: "On this device only: each picture that passed its checks, sealed, for you to look at before anyone else, and deleted with its friend or its story",
            // One host, with a guard of its own (`Vault.storyPicturesGuard`), on the person's own key only, and
            // only in a build that offers it (`StoryPainting.isOffered`).
            hosts: [StoryPainting.company.host], userSuppliedHost: false, status: StoryPainting.isOffered ? .ready : .planned, maxCloudVisibility: .none, maxAccess: .read),
        ConnectorManifest(
            id: .placeSorting, name: "Sort places",
            reads: "Names of places from a statement you have open, that Inglenook couldn't tell the kind of. The list is on the screen before it goes. Never an amount, a day, an account or how often, and never a bank transfer or a place whose name says something about health, faith, politics, the law or a school",
            writes: "Nothing by itself. Claude says what kind each place is, and you choose which to use. A choice is kept as any other you make, by a scrambled mark and not the name",
            // One host, with a guard of its own (`Vault.placeSortingGuard`). What comes back can only be a number
            // that was asked about and a kind from a fixed list (`PlaceSorter.read`).
            hosts: [PlaceSorter.host], userSuppliedHost: false, status: .ready, maxCloudVisibility: .none, maxAccess: .read),
        ConnectorManifest(
            id: .companyLogos, name: "Company logos",
            reads: "Nothing of yours. With it on, Inglenook gets the logos of a fixed list of well-known UK companies, each from that company's own site: all of them, in the same order for every family, so it says nothing about where you spend",
            writes: "Nothing in the vault but when the list was got, how many came and the key to their file. The logos are sealed in a file of their own on this device, deleted when you switch this off",
            // Every company's own site, from the list in `KnownPlacesList`. None is open to anything else: each request
            // has a guard for its one host, on that company's site (`Vault.companyLogosGuard`). What is asked for never
            // depends on a payment (`CompanyLogos.toAsk`), and no brain is shown any of it.
            hosts: KnownPlaces.all.map(\.domain), userSuppliedHost: false, status: .ready, maxCloudVisibility: .none, maxAccess: .read),
        ConnectorManifest(
            id: .placeLogos, name: "Logos for other places",
            reads: "Names of places from your payments that no logo is known for. The list is on the screen before it goes. Never an amount, a day, an account or how often, and never a bank transfer or a place whose name says something about health, faith, politics, the law or a school",
            writes: "The logo from each site you allow, as the picture for that place, and which places were looked for: in the money lock's own file, and nowhere else",
            // One host here, with a guard of its own (`Vault.placeLogosGuard`). Each site the person then allows has one
            // too, for that site and no other (`Vault.placeLogoGuard`).
            hosts: [PlaceLogos.host], userSuppliedHost: false, status: .ready, maxCloudVisibility: .none, maxAccess: .read),
        ConnectorManifest(
            id: .news, name: "News headlines",
            reads: "Nothing of yours. With it on, the BBC's own list of top stories, when you ask for the news or hear your spoken morning. 3, 5 or 8 are read out, each as the BBC wrote it",
            writes: "Nothing. The headlines are in memory only and go when Inglenook locks. In the vault: how many you hear, and whether upsetting ones are left out",
            // One host, with a guard of its own (`Vault.newsGuard`), and the same request for everyone. A headline is
            // someone else's words: no brain is shown one, and the conversation keeps only how many there were.
            hosts: [BBCNews.host], userSuppliedHost: false, status: .ready, maxCloudVisibility: .none, maxAccess: .read),
        ConnectorManifest(
            id: .tflStatus, name: "TfL line status",
            reads: "Nothing of yours. With it on, how the Tube, Overground, Elizabeth line, DLR, tram and London bus steps of your ways are running, on the day you travel or when you ask",
            writes: "Nothing. What it says is kept in memory only, while Inglenook is open",
            // A public look-up (rule 1): one line's or bus's name in each request, and nothing else. A request has a
            // guard for this one host (`Vault.wayGuard`). No brain is shown a way or what is wrong on it.
            hosts: [WayStatus.tflHost], userSuppliedHost: false, status: .ready, maxCloudVisibility: .none, maxAccess: .read),
        ConnectorManifest(
            id: .nationalRail, name: "National Rail",
            reads: "Nothing of yours. With it on, the next two hours' trains between the two stations of a train journey you've told Inglenook about, near the time you travel or when you ask",
            writes: "In the vault, on this device only: your own National Rail key. What it says is kept in memory only, while Inglenook is open",
            // A provider's own API with the person's key (rule 1): two station codes, and the key to this one host.
            hosts: [WayStatus.railHost], userSuppliedHost: false, status: .ready, maxCloudVisibility: .none, maxAccess: .read),
        ConnectorManifest(
            id: .homeLink, name: "Your home",
            reads: "The home you link shows what was ticked off there, on the shopping list and the chores, and anything added there, which waits for your tap. With Spoken at home on, everyday questions asked aloud there and their answers, as words, kept here for as long as you choose",
            writes: "To that home, only what you switch on: the next 7 days of the calendars you pick, meals, chores and shopping. Never a trip away, anything Only me, notes, places, guests, gifts, money, health or allergies. If you share your steps with another adult, a sealed envelope it passes to their phone and can't open",
            // The address is the one the person linked, and a second for their Tailscale if the home gave one, with a
            // guard of its own (`Vault.homeLinkGuard`). Only the home network or their Tailscale will do
            // (`HomeLink.address`, `HomeLink.awayAddress`). No brain is shown any of it.
            hosts: [], userSuppliedHost: true, status: .planned, maxCloudVisibility: .none),
        ConnectorManifest(
            id: .homeControl, name: "Control your home",
            reads: "The children's sticker charts and the rooms that can be kept warm for a stay, if your home allows this phone, and which pictures are pinned to its screens. And what it lets this phone control: the rooms, the lights, music, heating, blinds, scenes, locks, garage doors and alarm in them, and how each one is. Never a camera. Read when you look, and again for up to a minute while a lock, a garage door or the alarm is still moving, never kept",
            writes: "Changes you ask for: lights, music, heating, blinds and scenes straight away, and locks, garage doors and the alarm only with your tap and Face ID each time. Automations you confirm one at a time. Stickers, chores and presents on a child's frame, a sticker drawn for you once you've looked at it, a room kept warm for a stay, and a picture you choose to pin to the screens at home, each at your tap",
            // The linked home's address, with a guard of its own (`Vault.homeControlGuard`). No brain is shown the
            // list or how anything is: a brain can only suggest words, which plain code reads (`HomeSpeech`).
            hosts: [], userSuppliedHost: true, status: .planned, maxCloudVisibility: .none),
        ConnectorManifest(
            id: .homeAbilities, name: "From your home",
            reads: "What your home can tell you through the services it holds, such as what to watch, what is coming up, how a download is going, and photos from albums both adults share. Only what you switched on, one by one, and only when you ask. Never another adult's viewing. An answer is shown and then gone. On a child's phone, only something to watch that suits their age",
            writes: "At home: only a change you tap, or one you let go by itself. A request or a download always waits for your tap, and a lock, a garage door, a gate or an alarm is never worked this way. Words you say about a photo, when you tap to send them. In the vault: what you switched on, whose profile there is whose, facts you tapped to keep, and how many weeks running you asked for something at the same time. Company logos, sealed in a file of their own",
            // The linked home's address, with a guard of its own (`Vault.homeAbilitiesGuard`). No brain is shown what the
            // home can do or an answer. A brain on the person's own key may be told the kept facts, with labels for names,
            // if they choose: never one from a photo (`HomeAbilityBook.contextItems`).
            hosts: [], userSuppliedHost: true, status: .planned, maxCloudVisibility: .none, ownKeyMaxCloudVisibility: .summary),
        ConnectorManifest(
            id: .watch, name: "Apple Watch",
            reads: "Nothing new. What the widget may show, at the level chosen in Notifications, under your face on Home: today's and tomorrow's events, leave-by times and the check-ins waiting. The shopping list too, if you switch that on. A question or a note you say to the watch goes to this phone",
            writes: "Done on a check-in, and things ticked off the shopping list. A note is sealed for Capture. Anything else you ask for waits on this phone for your tap",
            // Device to device, by Apple's WatchConnectivity, which iOS runs itself, so no host for NetworkGuard (rule 1).
            // Each day's sends are a line in the Sent log. What may go is decided in `WatchRules`. No brain is shown it.
            hosts: [], userSuppliedHost: false, status: .ready, maxCloudVisibility: .none, maxAccess: .read)
    ]

    /// Where a weather look-up goes, as the Sent log names it.
    public static let appleWeatherDestination = "Apple Weather"

    /// Where a travel time lookup goes, as the Sent log names it.
    public static let appleMapsDestination = "Apple Maps"

    /// True for a source that only acts and reads nothing, such as Messages.
    public var actsOnly: Bool { leavesDeviceThrough != nil }

    /// What the access picker offers: nothing above this source's cap, and for a source that
    /// reads nothing, only off or on.
    public var accessChoices: [AccessLevel] {
        actsOnly ? [.off, .readWrite] : AccessLevel.allCases.filter { $0 <= maxAccess }
    }

    /// The access picker's wording for this source.
    public func label(for access: AccessLevel) -> String {
        // "Read only" would say less than it does: a picture may go to Claude, one tap at a time.
        guard actsOnly || [.foodPhotos, .fridgePhotos, .askPictures, .tflStatus, .nationalRail, .news, .storyBooks, .storyPictures, .workoutPlans].contains(id) else { return access.label }
        return access == .off ? "Off" : "On"
    }

    /// What the cloud brain picker offers: nothing above what a brain on the user's own key may see.
    public var cloudVisibilityChoices: [CloudVisibility] {
        // A story is told of its friends or it isn't: there is no half-way.
        if id == .storyBooks || id == .workoutPlans { return [.none, .full] }
        return CloudVisibility.allCases.filter { $0 <= ownKeyMaxCloudVisibility }
    }

    /// True when choosing this goes further for a brain on the user's own key than for the others.
    public func onlyForYourKey(_ visibility: CloudVisibility) -> Bool { visibility > maxCloudVisibility }

    /// The picker's wording for this source. A photo has no title or time, so its summary is named for what it holds.
    public func label(for visibility: CloudVisibility) -> String {
        if id == .photos && visibility == .summary { return "Dates, counts and labels" }
        // A capture has no titles of its own: it's the lines of the text that hold a date.
        if id == .capture && visibility == .summary { return "Only lines with a date" }
        if id == .capture && visibility == .full { return "All of it" }
        if id == .meals && visibility == .summary { return "Meal and recipe names, no ingredients" }
        if id == .profiles && visibility == .summary { return "Ages and interests, no names" }
        if id == .myBooks && visibility == .summary { return "Titles and authors" }
        if id == .conversations && visibility == .summary { return "Titles and days" }
        if id == .storyBooks && visibility > .none { return "What your story friends are like, for a story" }
        if id == .workoutPlans && visibility > .none { return "Your kit, your goal and your answers, for a plan" }
        if id == .homeAbilities && visibility == .summary { return "Facts you kept, with labels for names" }
        return visibility.label
    }

    public static func manifest(for id: ConnectorID) -> ConnectorManifest {
        // `all` lists every case, so this cannot fail; the test suite checks it.
        all.first { $0.id == id }!
    }
}
