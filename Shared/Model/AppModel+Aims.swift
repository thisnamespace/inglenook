import Foundation
import InglenookCore

/// Family aims (health plan, H5, agreed by Michael 28 Dec 2026). Plain code on the vault: what an aim may be, and
/// what counts, are in `InglenookCore` (`AimBook`). No brain, the widget, a notification or Siri sees one.
extension AppModel {
    /// Changes the aims and nothing else. Returns why not, in words for the screen, or nil.
    @discardableResult
    func changeAims(_ change: (inout AimBook) throws -> Void) -> String? {
        guard state == .unlocked else { return nil }
        var book = vault.aims
        do { try change(&book) } catch { return error.localizedDescription }
        guard book != vault.aims else { return nil }
        update { $0.aims = book }
        // The other adult's phone sees it soon, if aims are shared.
        if vault.family?.sharing.aims == true { syncFamilyIfOn() }
        return nil
    }

    /// The aims home and the Board show now.
    func aimsShowing(now: Date = Date()) -> [FamilyAim] { vault.aims.showing(now: now, calendar: .current) }

    /// Counts a day, by a person's tap: "We did it", an earlier day, or yes to an offer. It is the same tick
    /// whichever it was, so nothing says which.
    func tickAim(_ id: FamilyAim.ID, on day: String) {
        changeAims { $0.tick(id, on: day, now: Date(), calendar: .current) }
    }

    /// Takes a day back, with any stars given for it.
    func untickAim(_ id: FamilyAim.ID, on day: String) {
        let children = vault.aims.aim(id)?.people ?? []
        changeAims { $0.untick(id, on: day) }
        setStars { book in
            for child in children { book.undoAward(choreID: AimBook.starKey(id, child: child), day: day) }
        }
    }

    // MARK: A child's star

    /// The children who may be given a star for this day. Only a person's tap gives one.
    func aimStars(_ id: FamilyAim.ID, on day: String) -> [FamilyProfile] {
        vault.aims.childrenForStars(id, on: day, profiles: vault.profiles, stars: vault.stars)
    }

    func giveAimStar(_ id: FamilyAim.ID, to child: FamilyProfile, on day: String) {
        guard aimStars(id, on: day).contains(where: { $0.id == child.id }), let date = MealDay.date(day, calendar: .current) else { return }
        setStars { $0.award(for: AimBook.starKey(id, child: child.id), person: child.name, on: date, calendar: .current) }
    }

    // MARK: From Apple Health

    /// Whether a workout may be offered at all: the switch in Family aims, activity read from Apple Health, health
    /// numbers not put out of sight, and an adult taking part whose device this is.
    var aimOffersOn: Bool {
        activityOn && !numbersHidden && vault.aims.mayOffer(to: planPerson?.id, now: Date(), calendar: .current)
    }

    /// "You logged a walk today. Count it?", read as the card shows and held only by it. Nil with nothing to
    /// offer, or if Inglenook locked meanwhile.
    func readAimOffer(now: Date = Date()) async -> AimOffer? {
        guard state == .unlocked, aimOffersOn, let me = planPerson?.id else { return nil }
        let calendar = Calendar.current
        let workouts: [PlanWorkout]
        if isUITest {
            // HealthKit's sheet can't be answered in a UI test: an invented walk.
            workouts = [PlanWorkout(start: now.addingTimeInterval(-50 * 60), end: now.addingTimeInterval(-10 * 60), kind: .walking)]
        } else {
            let mark = openMark
            workouts = await HealthMovementStore.workouts(from: AimBook.offersFrom(now: now, calendar: calendar), to: now)
            // Locked while Health answered: nothing it said stays in memory.
            guard stillOpen(mark) else { return nil }
        }
        return vault.aims.offer(to: me, workouts: workouts, now: now, calendar: calendar)
    }

    func passAimOffer(_ offer: AimOffer) {
        changeAims { $0.pass(offer.aim, on: offer.day, now: Date(), calendar: .current) }
    }

    // MARK: From a brain. Reached only after `ActionValidator` (rule 4), and always with a tap.

    /// The card's words for an aim a brain suggested, or why it can't be shown.
    func aimSummary(_ action: ProposedAction, askedBy who: String) -> Result<String, PastedRefusal> {
        do {
            return .success(try aimBuild(action).sentence(calendar: .current))
        } catch {
            return .failure(PastedRefusal("\(who) \((error as? AimBuild.Problem)?.reason ?? "sent an aim Inglenook can't read")"))
        }
    }

    func performAim(_ action: ProposedAction) throws -> String {
        do {
            let build = try aimBuild(action)
            var book = vault.aims
            try build.apply(to: &book, now: Date(), calendar: .current)
            changeAims { $0 = book }
            return build.done
        } catch let problem as AimBuild.Problem {
            throw DeviceSourceError.invalid("The brain \(problem.reason).")
        }
    }

    private func aimBuild(_ action: ProposedAction) throws -> AimBuild {
        try AimBuild(from: action.arguments, book: vault.aims, profiles: vault.profiles, now: Date(), calendar: .current)
    }

    // MARK: With the family

    /// Switches sharing aims on or off on this phone, then syncs.
    func setFamilyAims(_ on: Bool) async {
        guard vault.family?.replica != nil else { return }
        update { $0.family?.setSharingAims(on) }
        await syncFamily()
    }
}

#if DEBUG
/// Invented aims: "-InglenookSeedAims" beside "-InglenookSeedBoard", in a UI test's throwaway vault only (rule 7),
/// with Sam as the owner, their workouts offered, and a line on the Board. With "-InglenookSeedQuiet" too, there
/// is one aim with nothing done yet. "-InglenookOpenSettings" opens `aims`, `aim` (the first) or `newaim`, and
/// without the seed `aims` is the empty screen.
enum AimSeed {
    static let isOn = BoardSeed.isOn && ProcessInfo.processInfo.arguments.contains("-InglenookSeedAims")

    static func vault(_ fresh: Vault, now: Date) -> Vault {
        var vault = fresh
        let calendar = Calendar.current
        func ago(_ days: Int) -> Date { calendar.date(byAdding: .day, value: -days, to: now) ?? now }
        let family = vault.profiles.people
        guard let sam = family.first(where: { $0.name == "Sam" }) else { return vault }
        vault.profiles.owner = sam.id
        vault.aims.onBoard = true
        let ends = AimIdea.walks.ends(now: now, calendar: calendar)
        guard !BoardSeed.isQuiet else {
            _ = try? vault.aims.add(title: AimIdea.games.title, people: family.map(\.id), times: 4, ends: ends, now: now, calendar: calendar)
            return vault
        }
        vault.policy.set(Grant(access: .read), for: .healthActivity)
        vault.aims.offersWorkouts = true
        if let walks = try? vault.aims.add(title: AimIdea.walks.title, people: family.map(\.id), times: 5, ends: ends, givesStars: true,
                                           now: ago(10), calendar: calendar) {
            for back in [8, 5, 2] { vault.aims.tick(walks.id, on: MealDay.stamp(ago(back), calendar: calendar), now: now, calendar: calendar) }
        }
        if let read = try? vault.aims.add(title: AimIdea.reading.title, people: family.map(\.id), times: 2, ends: ends, now: ago(4), calendar: calendar) {
            for back in [3, 1] { vault.aims.tick(read.id, on: MealDay.stamp(ago(back), calendar: calendar), now: now, calendar: calendar) }
        }
        if let cook = try? vault.aims.add(title: AimIdea.cooking.title, people: [sam.id], times: 4, ends: MealDay.stamp(ago(12), calendar: calendar),
                                          now: ago(30), calendar: calendar) {
            for back in [28, 20] { vault.aims.tick(cook.id, on: MealDay.stamp(ago(back), calendar: calendar), now: now, calendar: calendar) }
        }
        return vault
    }
}
#endif
