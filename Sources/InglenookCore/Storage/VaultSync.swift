import Foundation

// Which parts of the vault one person's devices share as their setup, and which never travel that way. Names only, with
// no value read here: what is sent is `Vault.setupValues()`, and the sections are `OwnDeviceSection`.

/// Every field of the vault that isn't a section of its own (`OwnDeviceSection`) is in one of these, each with
/// its reason. A test fails when a new field is in none.
enum VaultSync {
    /// In the setup the devices share.
    static let shared: [Vault.CodingKeys: String] = [
        .policy: "Access to each source, its levels and learning switch, and what may run",
        .brain: "Which AI answers",
        .brainChoices: "Each feature's own AI",
        .brainModels: "The models that can be chosen",
        .brainKeys: "The person's own AI keys, sealed, while they are shared",
        .webSearch: "Web search's choices. Agreeing to it is done on each device",
        .sizing: "Choosing the model",
        .whatIUse: "What this person uses",
        .homeLayout: "Home's layout",
        .mornings: "How the morning ends",
        .mail: "The senders to look out for. The sign-in is done on each device"
    ]

    /// Done on each device by the person.
    static let byHand: [Vault.CodingKeys: String] = [
        .homeAssistantHost: "The home's address",
        .homeAssistantToken: "The home's token",
        .homeLink: "The link with the home"
    ]

    /// Stays on the device it is on.
    static let staysHere: [Vault.CodingKeys: String] = [
        .version: "The file's own format",
        .setupHere: "The set-aside setup is this device's. The one switch in it travels in the setup",
        .ledger: "The Sent log records what this device did",
        .ledgerClearedAt: "The Sent log's",
        .lastEncryptedCopyAt: "When this device saved a copy",
        .localConnectorEnabled: "A Mac's own switch",
        .briefing: "Outside the lock",
        .nudges: "Outside the lock",
        .nudgeHistory: "Outside the lock",
        .statementReminder: "A notification",
        .handledMailIDs: "Emails dealt with on this device",
        .emailWatch: "This device's own Email automation",
        .actionLog: "What ran on this device",
        .madeByAI: "What was looked over on this device",
        .suggestionSkips: "Not now, said on this device",
        .checkInTrials: "A change being tried on this device",
        .cloudConsents: "Each device asks before its first send to a cloud AI",
        .captureInboxKey: "Capture's key is this device's",
        .familyKey: "What this device spent on the family's key",
        .family: "Family state holds this device's key",
        .ownDevices: "Holds this device's key",
        .taskTimer: "A timer running here",
        .keptPlace: "Where you were",
        .keptThread: "A conversation",
        .conversations: "Conversations",
        .away: "What finished while you were away from this device",
        .moneyLock: "The money password is this device's",
        .moneyMonths: "Money kept by the month",
        .pictureKey: "Opens this device's picture files",
        .unusedPictures: "This device's files",
        .pictureSites: "Sites agreed to on this device",
        .companyLogos: "The key to this device's file",
        .unreadSections: "What this version couldn't read here",
        .dueMissing: "What this device has seen",
        .eventOwnersMissing: "What this device has seen",
        .seenHere: "What this device has seen",
        .hiddenCalendars: "Calendars by this device's identifiers",
        .daysThatMatter: "Names calendars by this device's identifiers",
        .visitors: "Kept on this device",
        .placeWords: "Words this device's web search held back",
        .movement: "Steps and standing on this device",
        .healthPlan: "Kept on this device",
        .workouts: "Kept on this device",
        .foodLog: "Kept on this device",
        .homeHabits: "What is opened on this device",
        .nextThings: "What was offered on this device",
        .stepsTogether: "Kept on this device",
        .firsts: "A child's firsts aren't setup, and don't travel this way",
        .stories: "Stories aren't setup, and don't travel this way",
        .house: "The house isn't setup, and doesn't travel this way",
        .nextWeek: "One answer, on this device",
        .deletedEvents: "Events deleted on this device, by its own calendars' identifiers",
        .deletedThings: "What was deleted on this device, to put back here",
        .storyFriends: "Kept on this device, as their drawings don't travel",
        .ways: "Holds this device's National Rail key"
    ]
}
