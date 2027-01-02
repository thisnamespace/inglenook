import Foundation
import InglenookCore

// Food photos (docs/plans/health.md, H6; agreed by Michael, 28 Dec 2026), for the adult whose device it is.
// The photo is drawn again, checked and read on this device. Claude is asked only when the person has seen
// the exact picture and tapped Send: one request, through the network guard, on their own key, with its
// line in the Sent log first. Apple Health is written to only once the foods, the amounts and one figure
// have been confirmed.
extension AppModel {
    var foodPhotosOn: Bool { vault.foodPhotosOn }

    /// The adult the photos are for.
    var foodPhotoPerson: FamilyProfile? { FoodPhotos.person(in: vault.profiles) }

    /// Whether the confirmed figure can go to Apple Health.
    var foodPhotosReachHealth: Bool { healthAccess == .readWrite }

    func setFoodPhotos(on: Bool) async {
        if !on {
            foodPhoto.clear()
            update { $0.foodLog.forgetSent(.food) }
        }
        guard !on || foodPhotoPerson != nil else { return }
        await setGrant(Grant(access: on ? .read : .off), for: .foodPhotos)
    }

    func setFoodPhotoModel(_ model: String) { update { $0.foodLog.setModel(model) } }

    // MARK: The picture

    /// A photo just taken or chosen. Only the drawing made from it is held on to.
    func takeFoodPhoto(_ photo: Data) async {
        guard state == .unlocked, foodPhotosOn else { return }
        foodPhoto.clear()
        let turn = foodPhoto.turn
        let drawn = await FoodPhotoOnDevice.redraw(photo)
        guard state == .unlocked, foodPhoto.isCurrent(turn) else { return }
        guard let drawn else {
            foodPhoto.say("Inglenook couldn't read that picture. Try another one, or type the foods in.")
            return
        }
        foodPhoto.hold(drawn)
        lookAtFoodPhoto(crop: .whole)
    }

    /// Makes the small picture from the part kept, checks it, and names its foods if there are none yet.
    func lookAtFoodPhoto(crop: CropBox) {
        guard state == .unlocked, foodPhotosOn, !numbersHidden, let whole = foodPhoto.whole else { return }
        let session = foodPhoto
        // Until the new picture has been checked there is nothing that could be sent.
        session.forgetPicture()
        session.run(.looking) { [isUITest] turn in
            let made = await FoodPhotoOnDevice.picture(from: whole, crop: crop)
            guard session.isCurrent(turn) else { return }
            guard let made else {
                session.say("Inglenook couldn't make a copy of that picture without its details, so it can't be sent. You can type the foods in.")
                return
            }
            session.look(at: made.clean, shown: made.shown)
            if isUITest {
                session.found(FoodPhotoSeed.findings(made.clean, cropped: crop != .whole))
            } else {
                let findings = await FoodPhotoOnDevice.check(made.clean)
                let ready = await FoodPhotoOnDevice.covering(made.clean, shown: made.shown, findings: findings, for: .food)
                guard session.isCurrent(turn) else { return }
                // What is on the screen is what would go, covered places and all.
                session.look(at: ready.clean, shown: ready.shown)
                session.found(ready.findings)
            }
            guard session.draft.named.isEmpty else { return }
            let foods = isUITest ? FoodPhotoSeed.foods : await FoodPhotoOnDevice.foods(in: made.shown)
            guard session.isCurrent(turn) else { return }
            if let foods {
                session.draft.setFoods(foods)
            } else {
                session.say(FoodPhotoOnDevice.canName ? "Apple's on-device model couldn't name the foods in this one. You can ask Claude, or type them in."
                                                      : "This device can't name foods from a photo. You can ask Claude, or type them in.")
            }
        }
    }

    // MARK: Asking Claude

    /// Send, on the screen that showed the picture. `shown` is what was on it: if that isn't the checked
    /// picture any more, nothing goes.
    func sendFoodPhoto(_ shown: CheckedPicture) {
        guard state == .unlocked, foodPhoto.checked == shown, foodPhoto.busy == nil, !foodPhoto.draft.needsCare, !numbersHidden else { return }
        let session = foodPhoto
        // The exact picture has been on the screen, so the next one goes on the tap on Ask Claude (rule 8).
        update { $0.foodLog.sent(.food) }
        session.run(.asking) { [weak self] turn in
            guard let self, let owner = self.foodPhotoPerson?.id else { return }
            let model = self.vault.foodPhotoModel, settings = BrainSettings(kind: .claude, model: model)
            // If they leave, only the foods and amounts that come back are kept, sealed, and never the picture.
            let eaten = Date(), job = AwayResult(kind: .food, name: "A food photo", startedAt: eaten, sources: [.foodPhotos])
            do {
                try await self.agreeCost(settings, CostEstimate.photo)
                // Locked, cancelled or another picture while that was asked: nothing goes.
                guard self.state == .unlocked, session.isCurrent(turn) else { return }
                let found = try await self.keepGoing(job, asking: .claude, { [weak self] _ -> [PlateFood] in
                    guard let self, self.state == .unlocked, session.isCurrent(turn) else { throw LockedMeanwhile() }
                    self.awayWork.maySpend(job.id, AwaySpending(settings, for: .photos, guess: CostEstimate.photo))
                    return try await self.askAboutPlate(shown)
                }, found: { foods in
                    job.ended(foods.isEmpty ? nil : .plate(foods.map(KeptPlateFood.init), eaten: eaten, owner: owner), found: foods.count)
                })
                // Locked or left by now, and it is on Home, or cancelled, and it is dropped.
                guard let foods = found, self.state == .unlocked, session.isCurrent(turn) else { return }
                guard !foods.isEmpty else { return session.say(FoodPhotoAsk.Problem.noFood.words) }
                session.draft.setFoods(foods)
                session.say("Claude named these. Put right anything that's wrong.")
            } catch {
                guard self.state == .unlocked, session.isCurrent(turn) else { return }
                session.say(error is CostNotAgreed ? CostWords.notSent : FoodPhotoAsk.reason(error, model: model))
            }
        }
    }

    /// The one request. The picture is only in it, and goes with it. None when Claude saw no food.
    private func askAboutPlate(_ shown: CheckedPicture) async throws -> [PlateFood] {
        // Built from the settings as they are now, so switching food photos off stops it.
        let request = try vault.foodPhotoRequest(shown)
        let networkGuard = vault.foodPhotoGuard
        let isUITest = isUITest
        // In the Sent log before it goes, then marked with how it ended, even if Inglenook locked meanwhile.
        let answer = try await logged(EgressRecord(host: FoodPhotoAsk.host, purpose: FoodPhotoAsk.purpose, sources: [.foodPhotos],
                                                   bytesSent: request.httpBody?.count ?? 0)) { () async throws -> Data in
            // No network in UI tests: an invented answer, once the same guard has passed it.
            if isUITest { return try FoodPhotoSeed.answer(to: request, networkGuard: networkGuard) }
            return try await self.counted(request, networkGuard: networkGuard, for: .photos).data
        }
        do {
            return try FoodPhotoAsk.foods(from: answer)
        } catch FoodPhotoAsk.Problem.noFood {
            return []
        }
    }

    // MARK: Saving it

    /// When the meal was eaten: now, or when its photo was sent for one opened from Home (`FoodPhotoSession.reopen`).
    private var foodPhotoEaten: Date { foodPhoto.eaten ?? Date() }

    /// What this adult has on that day's plan, for "Which meal is it?".
    var foodPhotoPlanned: [FoodPhotos.PlannedDish] {
        guard let person = foodPhotoPerson else { return [] }
        return FoodPhotos.planned(on: MealDay.stamp(foodPhotoEaten, calendar: .current), for: person.id, in: vault.meals)
    }

    /// Everything Save needs: the foods confirmed, which meal it is, and the figure if one is to go to Health.
    var canSaveFoodPhoto: Bool {
        let session = foodPhoto
        guard session.busy == nil, session.draft.foodsConfirmed, !session.draft.needsCare, !numbersHidden else { return false }
        if session.which == .notSaid, !foodPhotoPlanned.isEmpty { return false }
        return !(foodPhotosReachHealth && session.toHealth) || session.draft.figure != nil
    }

    /// Saves the meal, and the one confirmed figure to Apple Health if it may. The picture goes either way.
    func saveFoodPhoto() async {
        guard state == .unlocked, foodPhotosOn, canSaveFoodPhoto, let person = foodPhotoPerson else { return }
        let session = foodPhoto
        let eaten = foodPhotoEaten, day = MealDay.stamp(eaten, calendar: .current)
        var planned: FoodPhotos.PlannedDish?
        if case .planned(let id) = session.which {
            planned = foodPhotoPlanned.first { $0.id == id }
            // The plan changed while this was open: it has to be said again which meal it is.
            guard planned != nil else {
                session.which = .notSaid
                return
            }
        }
        let id = planned?.id ?? UUID()
        let entry = foodPhotosReachHealth && session.toHealth
            ? FoodPhotos.entry(for: session.draft, planned: planned, id: id, now: eaten, calendar: .current) : nil
        let meal = PhotoMeal(id: id, person: person.id, day: day, title: planned?.title ?? session.draft.title, mark: session.mark, inHealth: entry != nil)
        let wasEaten = vault.meals.eaten.contains(id), figure = entry == nil ? nil : session.draft.figure
        let earlier = vault.foodLog.meals.first { $0.id == id }

        let open = openMark
        session.startSaving()
        // Noted first, so an entry in Health is never one Inglenook has forgotten about.
        update { $0.foodLog.keep(meal) }
        if let entry, !isUITest {
            do {
                try await HealthNutritionStore.write(entry)
            } catch {
                guard stillOpen(open) else { return }
                update { vault in
                    vault.foodLog.remove(id)
                    if let earlier { vault.foodLog.keep(earlier) }
                }
                session.stopSaving("Health didn't take it, so nothing was saved. Check that Inglenook may write nutrition under Health, Sharing, Apps.")
                return
            }
        }
        guard stillOpen(open) else { return }
        if planned != nil, entry != nil { setMeals { $0.setEaten(id, true) } }
        if let waiting = session.awayID { putAwayResult(waiting) }
        // Every copy of the picture goes now.
        foodPhoto.clear()
        foodPhoto.saved = FoodPhotoSession.Saved(meal: meal, wasEaten: wasEaten, figure: figure)
    }

    /// Undo straight after saving.
    func undoFoodPhoto() async {
        guard let saved = foodPhoto.saved else { return }
        if let problem = await removeFoodPhotoMeal(saved.meal, wasEaten: saved.wasEaten) {
            foodPhoto.say(problem)
        } else {
            foodPhoto.clear()
        }
    }

    /// Forgets a meal, and takes out of Health the entry Inglenook wrote for it and nothing else. A planned
    /// meal that was already marked eaten gets its recipe's own figures back. Returns what went wrong, or nil.
    @discardableResult
    func removeFoodPhotoMeal(_ meal: PhotoMeal, wasEaten: Bool = false) async -> String? {
        guard state == .unlocked else { return nil }
        let open = openMark
        if meal.inHealth {
            if !isUITest {
                do {
                    try await HealthNutritionStore.remove(meal.id)
                } catch {
                    return "Health didn't remove it. You can delete it in the Health app."
                }
                guard stillOpen(open) else { return nil }
            }
            setMeals { $0.setEaten(meal.id, false) }
            if wasEaten, let recipe = HealthNutrition.entries(on: meal.day, person: meal.person, in: vault.meals).first(where: { $0.id == meal.id }) {
                await setEaten(recipe, true)
                guard stillOpen(open) else { return nil }
            }
        }
        update { $0.foodLog.remove(meal.id) }
        return nil
    }

    /// What Inglenook knows, Delete them all: each meal, what was written to Health for it, and the model chosen.
    func forgetFoodPhotos() async -> String? {
        for meal in vault.foodLog.meals {
            if let problem = await removeFoodPhotoMeal(meal) { return problem }
        }
        guard state == .unlocked else { return nil }
        update { $0.foodLog = .empty }
        return nil
    }
}
