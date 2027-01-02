import Foundation
import InglenookCore

// Something to make at home (Michael, 30 Dec 2026). Picked by plain code on this device from Inglenook's own set and
// what the family has in, with nothing looked up. "Think of something new" is the one thing that asks a brain, on a tap,
// and it is told materials, an age band, minutes and mess (`CraftAsk`).

/// The ideas shown, by the screen and the conversation. In memory only, and gone when Inglenook locks.
struct CraftSession {
    var ideas: [CraftIdea] = []
    /// Shown already, so "Something else" is something else.
    var seen: Set<Craft.ID> = []
    var children: [FamilyProfile] = []
    var minutes = 60
    var mess: CraftMess?
    /// The turn in the conversation that last offered one or read a step.
    var turn: AppModel.Exchange.ID?
    var place = 0
    /// The one being made, and the step last read.
    var making: CraftIdea?
    var step = 0
    /// Things just run out of, offered to the shopping list.
    var toBuy: [CraftMaterial] = []
    var isAsking = false
    /// What a brain thought of, not kept yet, or why there is nothing.
    var thought: CraftIdea?
    var problem: String?
}

extension AppModel {
    var craftBook: CraftBook { vault.outings.crafts }

    /// The children at home now: those the calendar doesn't show as out, or all of them with Calendars off.
    func childrenHome(now: Date = Date()) -> [FamilyProfile] {
        let children = vault.profiles.people.filter { $0.stage == .child }, soon = now.addingTimeInterval(3600)
        guard vault.policy.allows(.read, on: .calendar), !systemRefusesCalendars else { return children }
        let free = Set(OutingScorer.free(children, events: events(from: now, to: soon), from: now, to: soon))
        let home = children.filter { free.contains($0.id) }
        return home.isEmpty ? children : home
    }

    /// Up to three for these children. `more` leaves out the ones shown already.
    func findCrafts(for children: [FamilyProfile], minutes: Int, mess: CraftMess? = nil, more: Bool = false) {
        var session = CraftSession()
        session.children = children
        session.minutes = minutes
        session.mess = mess
        func ideas(_ skipping: Set<Craft.ID>) -> [CraftIdea] {
            CraftPicker.ideas(for: children, minutes: minutes, mess: mess ?? craftBook.mostMess, weather: weather(on: Date()), book: craftBook, skipping: skipping,
                              now: Date(), calendar: .current)
        }
        let seen = more ? crafts.seen : []
        session.ideas = ideas(seen)
        // Round again once everything has been shown.
        if session.ideas.isEmpty, more { session.ideas = ideas([]) }
        session.seen = seen.union(session.ideas.map(\.id))
        crafts = session
    }

    func sayCraftMaterial(_ material: CraftMaterial, isIn: Bool) { update { $0.outings.crafts.say(material, isIn: isIn) } }

    /// What is missing, on the shopping list. Only what is bought, and never more than the idea said.
    func shopForCraft(_ things: [CraftMaterial]) -> String {
        let names = things.filter(\.isBought).map { $0.name.prefix(1).uppercased() + $0.name.dropFirst() }
        guard !names.isEmpty else { return "There is nothing to buy." }
        var added = 0
        setMeals { added = $0.list.add(names, reason: .added(by: nil), at: Date()).added.count }
        let list = Recipients.list(names.map { $0.lowercased() })
        return added == 0 ? "\(list.prefix(1).uppercased() + list.dropFirst()) \(names.count == 1 ? "is" : "are") on the shopping list already." : "Added \(list) to the shopping list."
    }

    /// "We made it": so it isn't offered again too soon, and "How was it?" is asked once.
    func madeCraft(_ craft: Craft) {
        update { $0.outings.crafts.note(CraftMade(craft: craft.id, name: craft.name, day: MealDay.stamp(Date(), calendar: .current))) }
        crafts.making = nil
        crafts.turn = nil
    }

    // MARK: In the conversation

    /// "Something to make", "yes", "next" and "We've run out of glue". False for anything else, which goes on as before.
    func answerCraft(_ text: String, exchange id: Exchange.ID, spoken: Bool) -> Bool {
        #if DEBUG
        // A UI test's scripted brain is there to be asked.
        if isUITest, UITestBrain.mode == .scripted { return false }
        #endif
        let index = exchanges.firstIndex { $0.id == id } ?? 0
        if index > 0, crafts.turn == exchanges[index - 1].id, let reply = CraftReply.read(text), take(reply, in: id, spoken: spoken) { return true }
        if let stock = CraftStock.read(text) {
            for thing in stock.things {
                if case .have = stock { sayCraftMaterial(thing, isIn: true) } else { sayCraftMaterial(thing, isIn: false) }
            }
            // Food is for the kitchen's list and the brain as well.
            guard !stock.isAboutFood else { return false }
            var words = CraftWords.noted(stock)
            if case .gone(let gone) = stock, gone.contains(where: \.isBought) {
                crafts = CraftSession()
                crafts.toBuy = gone.filter(\.isBought)
                crafts.turn = id
                words += " Shall I put \(crafts.toBuy.count == 1 ? "it" : "them") on the shopping list?"
            }
            tellCraft(words, in: id, spoken: spoken)
            return true
        }
        guard let question = CraftQuestion.read(text, people: vault.profiles.people) else { return false }
        let named = vault.profiles.people.filter { question.who.contains($0.id) && $0.stage == .child }
        findCrafts(for: named.isEmpty ? childrenHome() : named, minutes: question.minutes ?? 60, mess: question.mess)
        offerCraft(at: 0, in: id, spoken: spoken)
        return true
    }

    private func offerCraft(at place: Int, in id: Exchange.ID, spoken: Bool) {
        guard crafts.ideas.indices.contains(place) else { return tellCraft(CraftWords.nothing, in: id, spoken: spoken) }
        crafts.place = place
        crafts.making = nil
        crafts.turn = id
        // The question comes last, so a yes can only be for this.
        let ask = (craftBook.hasSaid ? "" : "Tick what you have in once, under Things to make, and I'll go by it. ") + CraftWords.ask
        tellCraft(CraftWords.offer(crafts.ideas[place], hasSaid: craftBook.hasSaid) + " " + ask, in: id, spoken: spoken)
    }

    /// False where the words don't answer what was last said, so they go on as a question of their own.
    private func take(_ reply: CraftReply, in id: Exchange.ID, spoken: Bool) -> Bool {
        if !crafts.toBuy.isEmpty {
            let things = crafts.toBuy
            guard reply == .yes || reply == .stop || reply == .another else { return false }
            crafts = CraftSession()
            tellCraft(reply == .yes ? shopForCraft(things) : "OK, left off it.", in: id, spoken: spoken)
            return true
        }
        if let idea = crafts.making {
            let last = idea.craft.steps.count - 1
            switch reply {
            case .next, .yes:
                guard crafts.step < last else {
                    // Said in a private chat, that it was made isn't noted.
                    if privateChat == nil { madeCraft(idea.craft) }
                    crafts.making = nil
                    crafts.turn = nil
                    tellCraft("That was the last one. I hope it's a good one.", in: id, spoken: spoken)
                    return true
                }
                crafts.step += 1
            case .back: crafts.step = max(crafts.step - 1, 0)
            case .again: break
            case .stop, .another:
                crafts.making = nil
                crafts.turn = nil
                tellCraft("OK.", in: id, spoken: spoken)
                return true
            }
            crafts.turn = id
            tellCraft(CraftWords.step(crafts.step, of: idea.craft, safety: idea.safety), in: id, spoken: spoken)
            return true
        }
        switch reply {
        case .yes:
            guard crafts.ideas.indices.contains(crafts.place) else { return false }
            let idea = crafts.ideas[crafts.place]
            crafts.making = idea
            crafts.step = 0
            crafts.turn = id
            tellCraft(CraftWords.step(0, of: idea.craft, safety: idea.safety), in: id, spoken: spoken)
        case .another, .next:
            if !crafts.ideas.indices.contains(crafts.place + 1) {
                findCrafts(for: crafts.children, minutes: crafts.minutes, mess: crafts.mess, more: true)
                offerCraft(at: 0, in: id, spoken: spoken)
            } else {
                offerCraft(at: crafts.place + 1, in: id, spoken: spoken)
            }
        case .stop:
            crafts.turn = nil
            tellCraft("OK.", in: id, spoken: spoken)
        case .again: offerCraft(at: crafts.place, in: id, spoken: spoken)
        case .back: return false
        }
        return true
    }

    /// Inglenook's own words, never history for a brain.
    private func tellCraft(_ words: String, in id: Exchange.ID, spoken: Bool) {
        answer(id, reply: words, web: nil, plainly: true)
        if spoken || vault.readAnswersAloud { AnswerSpeaker.shared.speak(words, voice: vault.voice) }
    }

    // MARK: Think of something new

    /// The brain for Questions, as with What have you noticed?
    var craftBrain: BrainSettings { brain(for: .ask) }

    var craftBrainProblem: String? { CraftAsk.problem(kind: craftBrain.kind, policy: vault.policy, materials: craftBook.have.count) }

    /// Exactly what would go, beside the fixed instructions.
    var craftPrompt: String {
        CraftAsk.prompt(craftBook.have, children: crafts.children, minutes: crafts.minutes, mess: crafts.mess ?? craftBook.mostMess, on: Date(), calendar: .current)
    }

    /// A brain's idea as it is shown: what is missing and what to watch for are worked out from now.
    func craftIdea(_ craft: Craft, for children: [FamilyProfile.ID]) -> CraftIdea {
        craftIdea(craft, children: vault.profiles.people.filter { children.contains($0.id) })
    }

    private func craftIdea(_ craft: Craft, children: [FamilyProfile]) -> CraftIdea {
        CraftIdea(craft: craft, missing: craft.needs.filter { !craftBook.have.contains($0) },
                  safety: CraftSafety.lines(for: craft, children: children, on: Date(), calendar: .current))
    }

    /// Sends what the screen showed, on a tap. What comes back is held to the same safety rules, and kept only on another
    /// tap. It goes on if the person leaves, and the idea is then on Home.
    func thinkOfACraft(_ shown: String) async {
        guard state == .unlocked, !crafts.isAsking else { return }
        let settings = craftBrain, children = crafts.children, materials = craftBook.have, guess = CostEstimate.short(characters: shown.count)
        crafts.problem = craftBrainProblem
        crafts.thought = nil
        // Anything ticked or changed since it was shown: it is shown again first.
        guard crafts.problem == nil, shown == craftPrompt else { return }
        crafts.isAsking = true
        let mark = openMark
        var problem: String?
        do {
            try await agreeToCraft(settings, guess: guess)
            // No network in UI tests: an invented answer.
            guard !isUITest else { return show(CraftAsk.read(Self.inventedCraft, from: settings.kind.name, materials: materials, children: children,
                                                             now: Date(), calendar: .current), for: children) }
            let job = AwayResult(kind: .craft, name: CraftAsk.purpose, sources: settings.kind.leavesDevice ? [.profiles] : [])
            let answer = try await keepGoing(job, asking: settings.kind, { [weak self] _ -> CraftAsk.Answer in
                guard let self, self.state == .unlocked else { throw LockedMeanwhile() }
                if settings.kind.usesYourKey { self.awayWork.maySpend(job.id, AwaySpending(settings, for: .questions, guess: guess)) }
                func read(_ reply: String) -> (answer: CraftAsk.Answer, again: String?) {
                    CraftAsk.reading(reply, from: settings.kind.name, materials: materials, children: children, now: Date(), calendar: .current)
                }
                let first = read(try await self.askForACraft(shown, settings: settings))
                // One that can't be used is asked for once more, with what to put right (rule 13). If that can't go, the first stands.
                guard let why = first.again else { return first.answer }
                guard let second = try? await self.askForACraft(AskAgain.words(shown, why), settings: settings) else { return first.answer }
                return read(second).answer
            }, found: { answer in
                guard case .craft(let craft) = answer else { return job.ended(nil, stop: .failed) }
                return job.ended(.craft(craft, children: children.map(\.id)), found: 1)
            })
            // Nil when it finished away: it is on Home.
            guard stillOpen(mark) else { return }
            crafts.isAsking = false
            if let answer { show(answer, for: children) }
            return
        } catch let stopped as CraftStopped {
            problem = stopped.why
        } catch {
            problem = error is ConsentError || error is CostNotAgreed ? error.localizedDescription : BrainRouting.reason(error, brain: settings)
        }
        guard stillOpen(mark) else { return }
        crafts.isAsking = false
        crafts.problem = problem
    }

    private func show(_ answer: CraftAsk.Answer, for children: [FamilyProfile]) {
        crafts.isAsking = false
        switch answer {
        case .problem(let why): crafts.problem = why
        case .craft(let craft): crafts.thought = craftIdea(craft, children: children)
        }
    }

    private struct CraftStopped: Error { let why: String }

    private static let inventedCraft = "NAME: Paper hedgehog\nAGES: 4-9\nMINUTES: 20\nMESS: none\nNEEDS\npaper\nglue\nSTEPS\nFold a sheet into a fan.\nGlue the ends together.\nDraw a face on one side.\nGROWNUP: none"

    /// What has to be asked of the person, before anything that can go on without them.
    private func agreeToCraft(_ settings: BrainSettings, guess: CostEstimate.Guess) async throws {
        guard !isUITest else { return }
        try checkReady(settings)
        guard settings.kind.leavesDevice else { return }
        try await requireConsent(from: .inPlace, settings: settings)
        try await agreeCost(settings, guess)
    }

    private func askForACraft(_ user: String, settings: BrainSettings) async throws -> String {
        let kind = settings.kind, system = CraftAsk.system
        switch kind {
        case .onDevice: return try await OnDeviceBrain.respond(system: system, user: user)
        case .privateCloud, .claude, .openAI, .gemini, .ollama:
            // Profiles may have been lowered while a sheet was open, or while this waited its turn.
            if let problem = craftBrainProblem { throw CraftStopped(why: problem) }
            try checkConsentStillCovers(settings)
            if kind == .privateCloud {
                return try await logged(EgressRecord(host: BrainKind.privateCloudDestination, purpose: CraftAsk.purpose, sources: [.profiles],
                                                     bytesSent: (system + user).utf8.count)) {
                    try await PrivateCloudBrain.respond(system: system, user: user)
                }
            }
            let request = try BrainRequest.make(settings: settings, apiKey: vault.brainKey(for: kind), system: system, user: user)
            let networkGuard = vault.networkGuard(sendingTo: settings)
            let sent = try await logged(EgressRecord(host: request.url?.host ?? "", purpose: CraftAsk.purpose, sources: [.profiles],
                                                     bytesSent: request.httpBody?.count ?? 0)) {
                try await counted(request, networkGuard: networkGuard, for: .questions)
            }
            return try BrainRequest.text(from: sent.data, kind: kind)
        }
    }

    /// Keeps the brain's idea among the rest, on a tap.
    func keepCraft(_ craft: Craft) {
        update { $0.outings.crafts.keep(craft) }
        crafts.thought = nil
    }
}
