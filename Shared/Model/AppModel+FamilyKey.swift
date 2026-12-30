import Foundation
import InglenookCore

// The family's AI key in the app (Michael, 26 and 30 Dec 2026; switched off in this build with the rest of Family).
// What it is, who gets it and which key pays are in `InglenookCore` (`SharedAIKey`, `FamilyKeyHere`): this makes each
// change on a tap, then syncs. Nothing here can read the key: it goes from the vault into a request and nowhere else.
extension AppModel {
    /// The family's key as the screens show it. Nil with none to use on this phone.
    var familyAIKey: FamilyAIKey? { vault.familyAIKey() }

    /// Only while the build allows Family, it is on, this phone is in one, and it is an adult's.
    var familyAIKeyAvailable: Bool { familySettingsAvailable && vault.costAsker != .child }

    /// The other adults, for who can see what this phone spent.
    var familyKeyOthers: [String] {
        guard let replica = vault.family?.replica else { return [] }
        return replica.adults.filter { $0.id != replica.memberID }.map(\.name)
    }

    /// Typed on Family's own screen, for the family. Nil when it is added, or why not.
    func addFamilyAIKey(_ typed: String, for kind: BrainKind, month: Int) async -> String? {
        await changeFamilyAIKey { try $0.addFamilyAIKey(typed, for: kind, month: month) }
    }

    func setFamilyAIKeyMonth(_ month: Int) async -> String? {
        await changeFamilyAIKey { try $0.setFamilyAIKeyMonth(month) }
    }

    /// From everyone, for whoever added it. From this phone alone, for anyone else.
    func deleteFamilyAIKey() async -> String? {
        await changeFamilyAIKey { try $0.deleteFamilyAIKey() }
    }

    func getFamilyAIKeyAgain() async -> String? {
        await changeFamilyAIKey { $0.askForFamilyAIKeyAgain() }
    }

    private func changeFamilyAIKey(_ change: (inout Vault) throws -> Void) async -> String? {
        guard familyAIKeyAvailable else { return FamilyWords.off }
        var copy = vault
        do { try change(&copy) } catch { return FamilyWords.words(for: error) }
        let changed = copy
        update { $0 = changed }
        // A UI test's family is invented, and has no iCloud.
        if !isUITest { await syncFamily() }
        return nil
    }

    /// At each unlock: a key that came or went since, and one that isn't this phone's to have.
    func settleFamilyAIKey() {
        guard vault.family != nil || vault.familyKey != .none else { return }
        var copy = vault
        copy.settleFamilyAIKey()
        guard copy.familyKey != vault.familyKey else { return }
        let settled = copy
        update { $0 = settled }
    }

    // MARK: Which key pays

    func choosePayer(_ payer: KeyPayer, for kind: BrainKind) {
        update { $0.choosePayer(payer, for: kind) }
    }

    /// The person said yes to using the family's key here.
    func agreeToFamilyKey(for kind: BrainKind) {
        update { $0.agreeToFamilyKey(for: kind) }
    }

    /// The person said to use their own key where the family's couldn't answer.
    func useOwnKeyForNow(for kind: BrainKind) {
        update { $0.useOwnKeyForNow(for: kind) }
    }

    /// "Use my own key" under a question the family's couldn't answer: the same question again, to the same brain.
    func useOwnKey(for exchange: Exchange) async {
        let settings = exchange.brain ?? brain(for: exchange.feature)
        useOwnKeyForNow(for: settings.kind)
        await retry(exchange, with: settings)
    }

    /// Settings, Brain's list of keys.
    func keyStanding(for kind: BrainKind) -> String {
        if vault.ownBrainKey(for: kind) != nil { return "Added" }
        return vault.keyPayer(for: kind) == .family ? "The family's" : "Not added"
    }

    /// On the consent sheet: whose account it goes through, when it isn't this person's.
    func familyKeyConsentLine(_ kind: BrainKind) -> String? {
        guard vault.keyPayer(for: kind) == .family, let key = familyAIKey, !key.isMine else { return nil }
        return "\(key.addedBy) added the family's key, so it goes through their account at \(FamilyKeyWords.company(kind))"
    }

    /// Added to the question before an adult leaves or is removed.
    var familyKeyLeavingNote: String { vault.family?.replica?.aiKeyCompany.map { FamilyKeyWords.leaving($0) } ?? "" }

    // MARK: When it can't pay

    /// A send that failed, in the words for the family's key when it had run out. Noted once, with no words of what was asked.
    func familyKeyError(_ error: Error, from mark: CostMark?) -> Error {
        guard let mark, let id = mark.familyKey, KeyRunOut.isWhy(error, kind: mark.kind) else { return error }
        // Locked meanwhile: nothing is written, and the answer would be dropped in any case.
        guard state == .unlocked else { return error }
        var said = error
        update { said = $0.familyKeyError(error, familyKeyID: id, kind: mark.kind) }
        return said
    }
}

#if DEBUG
/// An invented family with a key: "-InglenookSeedFamilyKey" beside "-InglenookSeedBoard", in a UI test's throwaway vault
/// only (rule 7). Sam is the owner and Robin the other adult. Alone or with `mine`, Sam added a Claude key; `theirs` is
/// one Robin added, with a key of Sam's own beside it; `used` is that with the month's limit used; `gone` is one that went
/// while Sam has a key; `none` is a family with no key. "-InglenookOpenSettings familykey" opens its screen.
enum FamilyKeySeed {
    private static let arguments = ProcessInfo.processInfo.arguments
    private static let mode: String? = arguments.firstIndex(of: "-InglenookSeedFamilyKey").map { flag in
        flag + 1 < arguments.count && !arguments[flag + 1].hasPrefix("-") ? arguments[flag + 1] : "mine"
    }
    static let isOn = BoardSeed.isOn && mode != nil

    static func vault(_ fresh: Vault, now: Date) -> Vault {
        var vault = fresh
        guard let mode, let sam = vault.profiles.people.first(where: { $0.name == "Sam" }) else { return vault }
        MultiDevice.debugOverride = true
        vault.profiles.owner = sam.id
        vault.policy.set(Grant(access: .read), for: .family)
        let which: FamilyKeyInvented.Which? = switch mode {
        case "none": nil
        case "theirs", "used": .robins(used: mode == "used")
        case "gone": .gone
        default: .sams
        }
        if mode != "mine", mode != "none" { vault.setBrainKey("an-invented-key-of-sams-own", for: .claude) }
        FamilyKeyInvented.add(which, to: &vault, now: now)
        if mode == "used" { vault.brain = BrainSettings(kind: .claude) }
        return vault
    }
}
#endif
