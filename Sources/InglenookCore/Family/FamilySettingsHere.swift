import Foundation

// What one phone does with the family's settings (stage 3, switched off in this build). A setting is
// this phone's own if the person set it, else the family's, else Inglenook's default. The value in use
// is always in its usual place in the vault, so every screen reads it as before; this keeps where it
// came from. Nothing here can touch a grant, a token, a brain, a lock or what shows outside it: it
// writes the seven places in `Vault.put` and `Vault.apply`, and no others.

/// A setting as this phone holds it, in the phone's own terms: names, not members.
enum FamilySettingLocal: Codable, Sendable, Equatable {
    case homeAddress(String)
    case shops(SharedShops)
    case cupboard([String])
    case starChildren(on: Bool, people: [String])
    case rewards([StarReward])
    case choreStars([String: Int])
    case weekNames(WeekCycle)
}

/// Kept for each setting that came from the family.
struct FamilySettingTaken: Codable, Sendable, Equatable {
    /// The family's change it came from (`FamilySettingShown.stamp`).
    var stamp: String
    /// What it became here. If the vault's differs, the person has changed it since, and it is theirs.
    var local: FamilySettingLocal
    /// This phone's own, from before the family's took its place, to go back to.
    var before: FamilySettingLocal?
    /// This phone's adult set it, so it stays if they leave.
    var byMe: Bool
    /// False while part of it waits, such as a reward for a child not matched on this phone yet.
    var whole: Bool
}

/// Which settings here are the family's and which are this phone's own. In the vault, with the family.
public struct FamilySettingsHere: Codable, Sendable, Equatable {
    var taken: [FamilySettingKey: FamilySettingTaken] = [:]
    /// Set by the person on this phone while the family has one too.
    var mine: Set<FamilySettingKey> = []

    public init() {}

    enum CodingKeys: String, CodingKey { case taken, mine }

    /// One a newer version kept, and this one can't read, is dropped alone.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let stored = (try? c.decodeIfPresent([String: Lenient<FamilySettingTaken>].self, forKey: .taken)) ?? [:]
        for (name, entry) in stored {
            if let key = FamilySettingKey(rawValue: name), let value = entry.value { taken[key] = value }
        }
        mine = Set(((try? c.decodeIfPresent([String].self, forKey: .mine)) ?? []).compactMap(FamilySettingKey.init(rawValue:)))
    }
}

/// Where the setting in use on this phone came from.
public enum FamilySettingStanding: Sendable, Equatable {
    /// The family has none.
    case notShared
    case fromFamily
    /// This phone's own, and the family has another.
    case yours
    /// The family's is here to look at, and does nothing until the person says so.
    case offered(String)
}

extension Vault {
    // MARK: Reading

    public func familySettingStanding(_ key: FamilySettingKey) -> FamilySettingStanding {
        guard let family, let shown = family.replica?.familySetting(key) else { return .notShared }
        if case .homeAddress(let shared) = shown.setting.value {
            return (try? SharedHomeAddress(typed: homeAssistantHost)) == shared ? .fromFamily : .offered(shared.address)
        }
        return !family.settings.mine.contains(key) && family.settings.taken[key]?.local == localSetting(key) ? .fromFamily : .yours
    }

    /// Whether this phone's own, from before the family's, is still kept.
    public func keepsOwnSetting(_ key: FamilySettingKey) -> Bool { family?.settings.taken[key]?.before != nil }

    /// Whether this phone has anything set, so that there is something to share.
    public func hasSetting(_ key: FamilySettingKey) -> Bool { localSetting(key) != Vault.fresh.localSetting(key) }

    /// This phone's setting as the family would get it. Throws, with words to show, when part of it is
    /// about someone who isn't matched to the family here.
    /// - Parameter chores: this phone's id for each chore, by its external identifier.
    func sharedSetting(_ key: FamilySettingKey, chores: [String: String]) throws -> FamilySettingValue {
        func child(_ name: String) throws -> UUID {
            guard let id = memberID(named: name) else { throw FamilyReplicaError.refused(FamilySettingWords.notMatched(name)) }
            return id
        }
        switch key {
        case .homeAddress:
            do { return .homeAddress(try SharedHomeAddress(typed: homeAssistantHost)) } catch {
                throw FamilyReplicaError.refused("Only a plain address can be shared, such as homeassistant.local:8123, with no sign-in in it.")
            }
        case .shops: return .shops(SharedShops(meals.shops))
        case .cupboard: return .cupboard(meals.cupboard)
        case .starChildren: return .starChildren(SharedStarChildren(on: stars.on, children: try stars.people.map(child)))
        case .rewards:
            return .rewards(try stars.rewards.map {
                SharedReward(id: $0.id, name: $0.name, stars: $0.stars, childID: try $0.person.map(child))
            })
        case .choreStars:
            return .choreStars(chores.compactMapValues { stars.values[$0] })
        case .weekNames: return .weekNames(weekCycle)
        }
    }

    // MARK: The person's choices

    /// Sets this phone's setting for the whole family, after the user's tap (rule 4).
    public mutating func shareFamilySetting(_ key: FamilySettingKey, chores: [String: String] = [:], now: Date = Date()) throws {
        guard var family, var replica = family.replica else { throw FamilyReplicaError.notReady("This phone isn't in the family yet.") }
        try replica.setFamilySetting(sharedSetting(key, chores: chores), now: now)
        if key.taking == .follows, let shown = replica.familySetting(key) {
            family.settings.mine.remove(key)
            family.settings.taken[key] = FamilySettingTaken(stamp: shown.stamp, local: localSetting(key), before: nil, byMe: shown.byMe, whole: true)
        }
        family.replica = replica
        self.family = family
    }

    /// Any adult puts back what the family had before.
    public mutating func undoFamilySetting(_ key: FamilySettingKey, chores: [String: String] = [:], now: Date = Date()) throws {
        try family?.replica?.undoFamilySetting(key, now: now)
        settleFamilySettings(chores: chores)
    }

    /// The family's in place of this phone's own, which is kept to go back to.
    public mutating func useFamilySetting(_ key: FamilySettingKey, chores: [String: String] = [:]) {
        guard key.taking == .follows, let shown = family?.replica?.familySetting(key) else { return }
        family?.settings.mine.remove(key)
        take(shown, before: hasSetting(key) ? localSetting(key) : nil, chores: chores)
    }

    /// Back to this phone's own, from before the family's.
    public mutating func useOwnSetting(_ key: FamilySettingKey) {
        guard let before = family?.settings.taken[key]?.before else { return }
        put(before)
        family?.settings.taken[key] = nil
        family?.settings.mine.insert(key)
    }

    public mutating func forgetOwnSetting(_ key: FamilySettingKey) {
        family?.settings.taken[key]?.before = nil
    }

    /// The person says yes to the family's Home Assistant address. It fills in the address and nothing
    /// else: the source stays off and there is no token, so nothing can be reached until they connect it
    /// themselves. Refused, with the words to show, on a phone that already has a sign-in, which goes
    /// only to the address it was given for.
    public mutating func takeFamilyHomeAddress() -> String? {
        guard case .homeAddress(let shared)? = family?.replica?.familySetting(.homeAddress)?.setting.value else { return "The family hasn't got an address any more." }
        guard homeAssistantToken.isEmpty, policy.grant(for: .homeAssistant).access == .off else { return FamilySettingWords.connected }
        homeAssistantHost = shared.address
        return nil
    }

    // MARK: Settling

    /// After a sync, and before the family is forgotten: takes in what follows the family, notes what the
    /// person has set for themselves, and puts back what was there before a setting the family no longer
    /// has. Returns whether anything changed.
    @discardableResult
    public mutating func settleFamilySettings(chores: [String: String] = [:]) -> Bool {
        guard let replica = family?.replica else { return false }
        var changed = false
        for key in FamilySettingKey.allCases where key.taking == .follows {
            let now = localSetting(key)
            let taken = family?.settings.taken[key]
            let following = taken?.local == now
            guard let shown = replica.familySetting(key) else {
                // One this version can't read is still there: leave what it gave.
                if replica.familySettingIsNewer(key) { continue }
                guard taken != nil || family?.settings.mine.contains(key) == true else { continue }
                if let taken, following, !taken.byMe { put(taken.before ?? Vault.fresh.localSetting(key)) }
                family?.settings.taken[key] = nil
                family?.settings.mine.remove(key)
                changed = true
                continue
            }
            if family?.settings.mine.contains(key) == true { continue }
            if let taken, following, taken.stamp == shown.stamp, taken.whole { continue }
            if !following, taken != nil || hasSetting(key) {
                // The same as the family's anyway, as on two devices of one person, is following it.
                var copy = self
                copy.apply(shown.setting.value, chores: chores)
                if copy.localSetting(key) != now {
                    family?.settings.taken[key] = nil
                    family?.settings.mine.insert(key)
                    changed = true
                    continue
                }
            }
            let own = following ? (taken?.byMe == true ? now : taken?.before) : (hasSetting(key) ? now : nil)
            let old = family?.settings.taken[key]
            take(shown, before: own, chores: chores)
            if family?.settings.taken[key] != old { changed = true }
        }
        return changed
    }

    private mutating func take(_ shown: FamilySettingShown, before: FamilySettingLocal?, chores: [String: String]) {
        let whole = apply(shown.setting.value, chores: chores)
        let taken = FamilySettingTaken(stamp: shown.stamp, local: localSetting(shown.key), before: shown.byMe ? nil : before,
                                       byMe: shown.byMe, whole: whole)
        family?.settings.taken[shown.key] = taken
    }

    // MARK: Where each one lives

    func localSetting(_ key: FamilySettingKey) -> FamilySettingLocal {
        switch key {
        case .homeAddress: .homeAddress(homeAssistantHost)
        case .shops: .shops(SharedShops(meals.shops))
        case .cupboard: .cupboard(meals.cupboard)
        case .starChildren: .starChildren(on: stars.on, people: stars.people)
        case .rewards: .rewards(stars.rewards)
        case .choreStars: .choreStars(stars.values)
        case .weekNames: .weekNames(weekCycle)
        }
    }

    private mutating func put(_ local: FamilySettingLocal) {
        switch local {
        // Only ever written by `takeFamilyHomeAddress`.
        case .homeAddress: break
        case .shops(let shops): meals.shops = shops.replacing(meals.shops)
        case .cupboard(let staples): meals.cupboard = staples
        case .starChildren(let on, let people):
            stars.on = on
            stars.people = people
        case .rewards(let rewards): put(rewards: rewards)
        case .choreStars(let values):
            for chore in Set(stars.values.keys).union(values.keys) { stars.setValue(values[chore] ?? 1, for: chore) }
        case .weekNames(let cycle): weekCycle = cycle
        }
    }

    /// Writes the family's value where this phone keeps its own. Returns false when part of it has to
    /// wait. Home Assistant's address is never written here.
    @discardableResult
    private mutating func apply(_ value: FamilySettingValue, chores: [String: String]) -> Bool {
        switch value {
        case .homeAddress: return false
        case .shops(let shops): put(.shops(shops))
        case .cupboard(let staples): put(.cupboard(staples))
        case .weekNames(let cycle): put(.weekNames(cycle))
        case .starChildren(let shared):
            let names = shared.children.compactMap(childName)
            put(.starChildren(on: shared.on, people: names))
            return names.count == shared.children.count
        case .rewards(let shared):
            let here = shared.compactMap { reward -> StarReward? in
                guard let child = reward.childID else { return StarReward(id: reward.id, name: reward.name, stars: reward.stars) }
                return childName(child).map { StarReward(id: reward.id, name: reward.name, stars: reward.stars, person: $0) }
            }
            put(rewards: here)
            return here.count == shared.count
        case .choreStars(let shared):
            // A chore whose reminder isn't here yet, or has no identifier the phones share, is left alone.
            for (external, chore) in chores { stars.setValue(shared[external] ?? 1, for: chore) }
            return shared.keys.allSatisfy { chores[$0] != nil }
        }
        return true
    }

    /// Through `StarBook`'s own changes, so a child saving for a reward goes on saving for it.
    private mutating func put(rewards: [StarReward]) {
        let ids = Set(rewards.map(\.id))
        for old in stars.rewards where !ids.contains(old.id) { stars.deleteReward(old.id) }
        for reward in rewards where !stars.rewards.contains(reward) { stars.setReward(reward) }
    }

    private func childName(_ member: UUID) -> String? { profiles.people.first { $0.memberID == member }?.name }

    private func memberID(named name: String) -> UUID? {
        profiles.people.first { $0.memberID != nil && $0.name.compare(name, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedSame }?.memberID
    }
}
