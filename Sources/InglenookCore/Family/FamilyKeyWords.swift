import Foundation

/// The words of Family's own screen for the AI key, and what to do at the company's site. A place there is named and never
/// opened: making or deleting a key is the person's own to do, in their own browser.
public enum FamilyKeyWords {
    static let adultsOnly = "The family's AI key is for the adults."
    static let onlyWhoeverAdded = "Only whoever added the key can change it."
    static let itsOwnScreen = "The family's AI key is added and removed in Settings, People and invites, Family AI key."
    static let oneAtATime = "The family has a key already. It has to go before another takes its place."
    static let none = "The family has no AI key on this phone."
    static let notInFamily = "This phone isn't in a family."
    static let notAKey = "That doesn't look like a key. Copy the whole of it, with no spaces."
    public static let sameAsYours = "That's your own key on this phone, and your own key is never shared. Make another one for the family."
    public static let isTheFamilys = "That's the family's key, so it isn't saved as yours."

    /// What it is, before there is one.
    public static let what = "One key for Claude, ChatGPT or Gemini, made for the family. You add it once, and the other adults' phones get it."

    /// Where it goes, and who never gets it.
    public static let whereItGoes = "It goes sealed with the family's own keys, so iCloud can't read it, and only to a grown-up's phone once you have both compared the safety code. A child's phone, a visitor and a phone still waiting to join never get it. It isn't shown again on any phone, isn't in an encrypted copy, and no AI is told it."

    /// Having it is not using it.
    public static func switchesNothingOn(_ kind: BrainKind) -> String {
        "Having the key switches nothing on. To use \(name(kind)), each of you chooses it in Settings, AI, and agrees to it first. The model and what it may see are your own choices."
    }

    /// What the other adults can see.
    public static func seen(by names: [String]) -> String {
        let who = names.isEmpty ? "The other adults" : Recipients.list(names)
        return "\(who) can see one figure from this phone: what it has spent on the family key this month. Never what was asked, when, or with which model. Whoever has the account at the company can see there what the key was used for in total."
    }

    /// The limit here, and the one that holds.
    public static func setOneThere(_ kind: BrainKind) -> String {
        "Set a limit at \(company(kind)) too. That is the one that truly holds: each phone counts its own spending, and hears what the others spent only when they are in step."
    }

    /// Before it is deleted, and once it has gone.
    public static func mayHaveKept(_ kind: BrainKind) -> String {
        "A phone may have kept it, and Inglenook can't take it back from one it can't reach. So delete the key at \(company(kind)), and make a new one if the family still wants one."
    }

    /// Under the question before an adult leaves or is removed, while there is a key.
    public static func leaving(_ kind: BrainKind) -> String {
        " The family's \(name(kind)) key goes from every phone too. " + mayHaveKept(kind)
    }

    /// Making a key, a step to a line. The names are the company's own, as they were on 30 Dec 2026.
    public static func making(_ kind: BrainKind) -> [String] {
        switch kind {
        case .openAI:
            ["In a browser, sign in at platform.openai.com.", "Open API keys, then Create new secret key. Call it something like Family.",
             "Copy it there and paste it here. OpenAI shows it once."]
        case .gemini:
            ["In a browser, sign in at aistudio.google.com.", "Open Get API key, then Create API key.",
             "Set up billing for it, so Google doesn't use what the family asks.", "Copy it there and paste it here."]
        default:
            ["In a browser, sign in at platform.claude.com.", "Open API keys, then Create key. Call it something like Family.",
             "Copy it there and paste it here. Anthropic shows it once."]
        }
    }

    /// Setting the company's own limit.
    public static func limiting(_ kind: BrainKind) -> String {
        switch kind {
        case .openAI: "At platform.openai.com, open API keys, edit the family's key, and set a hard limit under Monthly spend limit."
        case .gemini: "At aistudio.google.com, open Spend, and set the monthly spend cap for the family's project."
        default: "At platform.claude.com, keep the family's key in a workspace of its own. Open Workspaces, choose it, and set its monthly limit under Spend limits."
        }
    }

    /// Deleting one, so that a kept copy is no use.
    public static func deleting(_ kind: BrainKind) -> [String] {
        switch kind {
        case .openAI: ["In a browser, sign in at platform.openai.com.", "Open API keys, find the family's, and revoke it."]
        case .gemini: ["In a browser, sign in at aistudio.google.com.", "Open Get API key, find the family's, and delete it."]
        default: ["In a browser, sign in at platform.claude.com.", "Open API keys, find the family's, and delete it."]
        }
    }

    /// "Claude".
    public static func name(_ kind: BrainKind) -> String { PriceCheck.searcher(kind) ?? kind.name }
    /// "Anthropic".
    public static func company(_ kind: BrainKind) -> String { PriceCheck.provider(kind) ?? kind.name }

    /// "$3.20 of $20 this month".
    public static func month(_ key: FamilyAIKey) -> String {
        "\(CostWords.dollars(key.spent)) of \(CostWords.dollars(key.month)) this month"
    }

    /// Who pays for this brain here, for the screen with this person's own key. Nil when there is nothing to say.
    public static func pays(for kind: BrainKind, in vault: Vault, now: Date = Date(), calendar: Calendar = .current) -> String? {
        if vault.waitsForOwnKey(kind) { return "The family's key paid for \(name(kind)), and it has gone. Your own key isn't used until you say so." }
        if let until = vault.ownKeyStandsInUntil(kind, now: now, calendar: calendar) {
            return "Your own key pays until \(until.words), then the family's does again."
        }
        guard vault.keyPayer(for: kind, now: now, calendar: calendar) == .family else { return nil }
        if vault.asksBeforeFamilyKey(kind, now: now, calendar: calendar), let key = vault.familyAIKey(now: now, calendar: calendar) {
            return "The family has a \(name(kind)) key. Nothing is sent with it from here until you say so. " + (key.isMine ? "You added it, so it goes through your account."
                : "\(key.addedBy) added it, so what you ask goes through their account.")
        }
        return vault.hasKeyChoice(for: kind) ? "The family's key pays, and your own is kept for when you choose it."
            : "The family's key pays for \(name(kind)). You can add one of your own as well, for when the family's has run out."
    }
}
