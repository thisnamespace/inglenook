import Foundation
import InglenookCore

// Use what we have (Michael, 29 Dec 2026): what is in, leftovers and the dinners planned from them. Off until
// switched on in Meals, Recipes and choices, in the vault, and all plain code (`Pantry`, `DinnerPlanner`). The one thing a brain
// may be asked is a dish for a few foods, by their names alone, on a tap (`OddBits`).
extension AppModel {
    func setUsesWhatWeHave(_ on: Bool) {
        if !on { fridgePhoto.clear() }
        setMeals { book in
            if on { book.useWhatWeHave(now: Date(), calendar: .current) } else { book.pantry.switchOff() }
        }
    }

    /// Takes what planned dinners used off what is in, once each has been eaten.
    func takeOffCookedDinners() {
        guard state == .unlocked, meals.pantry.isOn else { return }
        // As this device plates them, so what goes is what was cooked and bought (`HealthPlates`).
        let fitted = fittedMeals(on: meals.plan.meals.map(\.day)), people = mealPeople, visitors = vault.visitors
        setMeals { $0.takeOffCooked(fitted: fitted, people: people, visitors: visitors, now: Date(), calendar: .current) }
    }

    /// The dinner to ask "Any left?" about now, or nil.
    func dinnerToAsk() -> EatenDish? {
        var now = HomeClock.now
        #if DEBUG
        if PantrySeed.isDinnerTime { now = Calendar.current.date(bySettingHour: 20, minute: 0, second: 0, of: now) ?? now }
        #endif
        return meals.dinnerToAsk(now: now, calendar: .current)
    }

    /// What was just put in the fridge from Home, for the card that asks what to do with it. It is here and not in the
    /// card, which is drawn afresh when an iPad is turned or the text size changes, and forgot what it was asking.
    var leftoverOnHome: KeptLeftover? { meals.pantry.leftover(of: justKept) }

    /// Home was come back to: a leftover that is on the plan or in the freezer has nothing more to say. One still in
    /// the fridge is still asked about.
    func dropSettledLeftover() {
        guard let justKept else { return }
        if meals.plannedUse(of: justKept) != nil || leftoverOnHome?.frozenOn != nil || leftoverOnHome == nil { self.justKept = nil }
    }

    /// Notes the answer. Returns the later dishes that will now be cooked afresh, by title.
    func answerAnyLeft(_ left: AnyLeft, for eaten: EatenDish) -> [String] {
        var changed: [String] = []
        let people = mealPeople
        setMeals { changed = $0.answer(left, for: eaten, today: MealDay.stamp(Date(), calendar: .current), people: people) }
        return changed
    }

    /// The children who eat here, whose dinners need to know how old a food is.
    private var childrenEating: [String] { mealPeople.filter { $0.mayBeChild }.map(\.name) }

    /// Notes foods typed in the box on the screen. Returns what to say, and whether it was understood.
    func noteFoods(_ text: String, needUsing: Bool = false) -> (words: String, isRead: Bool) {
        switch PantryTyped.foods(text, now: Date(), calendar: .current) {
        case .problem(let why):
            return (why, false)
        case .items(var items):
            if needUsing { for index in items.indices { items[index].needsUsing = true } }
            setMeals { book in for item in items { book.pantry.say(item) } }
            return (PantryTyped.words(added: items, children: childrenEating), true)
        }
    }

    /// "We've got half a cabbage and some mince", in the conversation: noted by plain code, with no brain. Nil when
    /// it isn't wholly understood or Use what we have is off, and then the question goes on as it always did.
    func notePantry(_ text: String, now: Date, calendar: Calendar) -> String? {
        guard meals.pantry.isOn else { return nil }
        switch PantryTyped.read(text, now: now, calendar: calendar) {
        case .have(let items)?:
            setMeals { book in for item in items { book.pantry.say(item) } }
            return PantryTyped.words(added: items, children: childrenEating)
        case .gone(let names)?:
            // Only of something noted. "We've run out of milk" is otherwise for the brain, and perhaps the list.
            guard names.allSatisfy(meals.pantry.holds) else { return nil }
            setMeals { book in for name in names { book.pantry.remove(food: name) } }
            return PantryTyped.words(gone: names)
        case nil:
            return nil
        }
    }

    // MARK: A dish for odd bits

    /// The foods a question would name: nothing past its use by, and no name that may hold something private.
    var oddBits: [String] {
        let shield = brain(for: .mealIdeas).kind.leavesDevice ? vault.appShield(now: Date()) : nil
        return OddBits.foods(in: meals.pantry, today: MealDay.stamp(Date(), calendar: .current), people: mealPeople) { shield?.leavesAlone($0) ?? true }
    }

    /// Asks the brain for meal ideas for one dish, telling it the names on the screen and nothing else.
    func askForADish(using shown: [String]) async -> OddBits.Answer {
        guard state == .unlocked else { return .problem("Unlock Inglenook first.") }
        let settings = brain(for: .mealIdeas), kind = settings.kind
        if let problem = OddBits.problem(kind: kind, policy: vault.policy) { return .problem(problem) }
        // Checked again here, whatever the screen passed.
        let now = Set(oddBits), foods = shown.filter(now.contains)
        guard !foods.isEmpty else { return .problem("There is nothing left to ask about.") }
        // No network in UI tests: an invented answer.
        if isUITest {
            return OddBits.read("TITLE: Mince and cabbage\nSERVES: 4\nMINUTES: 30\nINGREDIENTS\n500 g mince\n1 cabbage\nMETHOD\nFry the mince.\nAdd the cabbage.",
                                from: kind.name, book: meals, people: mealPeople)
        }
        let mark = openMark, system = OddBits.system, user = OddBits.prompt(foods), purpose = BrainFeature.mealIdeas.purpose
        do {
            try checkReady(settings)
            func ask(_ user: String) async throws -> String {
                switch kind {
                case .onDevice:
                    return try await OnDeviceBrain.respond(system: system, user: user)
                case .privateCloud, .claude, .openAI, .gemini, .ollama:
                    try await requireConsent(from: .inPlace, settings: settings)
                    try await agreeCost(settings, CostEstimate.short(characters: user.count))
                    // The grant may have been lowered while the sheet was open.
                    if let problem = OddBits.problem(kind: kind, policy: vault.policy) { throw DishStopped(words: problem) }
                    try checkConsentStillCovers(settings)
                    if kind == .privateCloud {
                        return try await logged(EgressRecord(host: BrainKind.privateCloudDestination, purpose: purpose, sources: [.meals],
                                                              bytesSent: (system + user).utf8.count)) {
                            try await PrivateCloudBrain.respond(system: system, user: user)
                        }
                    } else {
                        let request = try BrainRequest.make(settings: settings, apiKey: vault.brainKey(for: kind), system: system, user: user)
                        let networkGuard = vault.networkGuard(sendingTo: settings)
                        let sent = try await logged(EgressRecord(host: request.url?.host ?? "", purpose: purpose, sources: [.meals],
                                                                 bytesSent: request.httpBody?.count ?? 0)) {
                            try await counted(request, networkGuard: networkGuard, for: .meals)
                        }
                        return try BrainRequest.text(from: sent.data, kind: kind)
                    }
                }
            }
            let first = OddBits.reading(try await ask(user), from: kind.name, book: meals, people: mealPeople)
            guard stillOpen(mark) else { return .problem("Inglenook locked before the answer came.") }
            // One that can't be used is asked for once more, with what to put right (rule 13). If that can't go, the first stands.
            guard let why = first.again, let second = try? await ask(AskAgain.words(user, why)) else { return first.answer }
            guard stillOpen(mark) else { return .problem("Inglenook locked before the answer came.") }
            return OddBits.read(second, from: kind.name, book: meals, people: mealPeople)
        } catch let stopped as DishStopped {
            return .problem(stopped.words)
        } catch {
            return .problem(error is ConsentError ? error.localizedDescription : BrainRouting.reason(error, brain: settings))
        }
    }
}

/// Meals was lowered while a question waited for a yes, so it isn't asked.
private struct DishStopped: Error {
    let words: String
}
