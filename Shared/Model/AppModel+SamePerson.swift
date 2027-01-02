import Foundation
import InglenookCore

/// Two entries in People that are one person (`SamePerson.swift`, in InglenookCore). Inglenook suggests, and only the
/// person's yes joins them. With you as one of them the phone's owner agrees first, as for "You are".
extension AppModel {
    /// What this device says about whose it is. Read as it is asked, and kept nowhere.
    var samePersonClues: SamePersonClues {
        let titles = calendarTitles
        #if DEBUG
        if let usual = SamePersonSeed.usualCalendar { return SamePersonClues(titles: titles, usualCalendars: [usual]) }
        #endif
        // Only a calendar or list Inglenook may read says anything.
        return SamePersonClues(titles: titles, usualCalendars: sources.usualCalendarIDs().intersection(titles.keys))
    }

    /// Makes two entries one person, after the person's yes. Returns why not, or nil.
    func makeOnePerson(_ one: FamilyProfile.ID, _ other: FamilyProfile.ID) async -> String? {
        if let problem = vault.whyNotSame(one, other) { return problem.localizedDescription }
        guard await ownerAgreesToJoin(one, other) else { return OwnerChange.refused }
        var joined: JoinedPeople?, problem: String?
        update { vault in
            do { joined = try vault.join(one, other) } catch { problem = error.localizedDescription }
        }
        guard let joined else { return problem }
        ResultDesk.shared.say("\(joined.name) is one person now", undo: { self.makeTwoAgain(joined) })
        Task { await refresh() }
        return nil
    }

    private func makeTwoAgain(_ joined: JoinedPeople) {
        var next = vault
        do {
            try next.undo(joined)
        } catch {
            ResultDesk.shared.say(error.localizedDescription, isProblem: true)
            return
        }
        update { $0 = next }
        Task { await refresh() }
    }

    /// The person's no: these are two people, and it isn't asked again.
    func keepApart(_ one: FamilyProfile.ID, _ others: [FamilyProfile.ID]) {
        update { vault in for other in others { vault.keepApart(one, other) } }
    }
}

#if DEBUG
/// "-InglenookSeedTwice": a new phone whose "Me" is also Robin, from a calendar's name, with Ella. New events go in
/// Robin's calendar. "-InglenookSeedTwice nobody" has nothing to show which one is you. Invented, in a UI test's throwaway
/// vault only (rule 7).
enum SamePersonSeed {
    private static var arguments: [String] { ProcessInfo.processInfo.arguments }
    static var isOn: Bool { arguments.contains("-InglenookUITestMode") && arguments.contains("-InglenookSeedTwice") }
    static var usualCalendar: String? {
        guard isOn else { return nil }
        guard let flag = arguments.firstIndex(of: "-InglenookSeedTwice"), arguments.indices.contains(flag + 1), arguments[flag + 1] == "nobody" else { return "twice-1" }
        return ""
    }

    static let titles = ["twice-1": "Robin", "twice-2": "Robin's running", "twice-3": "Ella", "twice-4": "robin@example.com"]

    static func vault(_ vault: Vault) -> Vault {
        var vault = vault
        vault.profiles.ensureOwner()
        vault.personTags = ["twice-1": "Robin", "twice-2": "Robin", "twice-3": "Ella"]
        vault.joinPeople()
        return vault
    }
}
#endif
