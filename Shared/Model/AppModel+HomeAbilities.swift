import CoreGraphics
import Foundation
import InglenookCore
import Observation

// What the family's own home can do through the services it holds (30 Dec 2026), behind the same switch as the link. What an
// ability is, whether it may run and what of an answer may be shown is in `InglenookCore` (`HomeAbility`, `HomeAbilityGate`,
// `HomeAnswer`). This is the app's side:
// - one way to find, show, run and say any of them, with nothing here for any one service;
// - the list and every answer are in memory only, and go at a lock;
// - a question is matched by plain code. Where it isn't plain, Apple's model on this device may choose one by number;
// - a change waits for a tap, unless the person lets that one go by itself. None is said to be done until the home says so;
// - what is learned is one fact at a time, offered, and kept on a tap.

/// One thing asked of the home, and what came of it: under a turn in the conversation, or on a screen of its own.
struct HomeTurn {
    var ability: HomeAbility
    var values: HomeValues
    var answer: HomeAnswer?
    /// How many things weren't shown, being somebody else's.
    var leftOut = 0
    var isAsking = false
    /// A change waiting for a tap.
    var waiting: HomeDo?
    /// It can't be asked without being told something.
    var needsMore = false
    var note: HomeNote?
    /// The word of a change that was made, to take it back by.
    var made: String?
    var fact: HomeFact?
    /// "Shall I tell you every Friday at 7?"
    var habit: String?
}

@MainActor
@Observable
final class HomeAbilitySession {
    static let shared = HomeAbilitySession()

    var list: HomeAbilities?
    @ObservationIgnored var readAt: Date?
    var reading = false
    /// Why the list couldn't be read.
    var problem: String?
    /// What went off because it isn't what was said yes to any more, to say so.
    var turnedOff: [String] = []
    /// By the turn in the conversation, or by the screen.
    var turns: [UUID: HomeTurn] = [:]
    @ObservationIgnored var words = HomeOnceWords()
    @ObservationIgnored private var drawn: [HomePicture: CGImage] = [:]

    /// Drawn again on this device, whatever size it said it was.
    func image(_ picture: HomePicture?) -> CGImage? {
        guard let picture else { return nil }
        if let image = drawn[picture] { return image }
        guard let image = PictureSizing.image(from: picture.data, longestSide: 1_600) else { return nil }
        if drawn.count > 120 { drawn = [:] }
        drawn[picture] = image
        return image
    }

    /// A screen closed: what it showed goes.
    func close(_ id: UUID) { turns[id] = nil }

    func clear() {
        list = nil
        readAt = nil
        problem = nil
        turnedOff = []
        turns = [:]
        words.answered()
        drawn = [:]
        HomePhotoSession.shared.clear()
        HomeLogoShelf.shared.clear()
    }
}

extension AppModel {
    var homeAbilitySession: HomeAbilitySession { HomeAbilitySession.shared }

    // MARK: Switching

    /// Settings' switch: off, asking only, or changes too. Off forgets every answer, and the logos with them.
    func setHomeAbilities(_ access: AccessLevel) async {
        update { $0.setHomeAbilities(access) }
        if access == .off {
            homeAbilitySession.clear()
            setHomeLogos(false)
        } else if homeAbilitySession.list == nil {
            await readAbilities()
        }
    }

    /// The yes on the card that said what it does, or its switch going off.
    func setAbility(_ on: Bool, _ ability: HomeAbility) {
        guard !on || vault.homeAbilityPhone == .adult || HomeAbilityRules.isForAChild(ability) else { return }
        update { $0.homeAbilities.set(on, ability, at: Date()) }
    }

    // MARK: The list

    /// The home's list, a page at a time. Anything that isn't what was said yes to goes off.
    func readAbilities() async {
        let session = homeAbilitySession, mark = openMark
        guard state == .unlocked, vault.homeAbilitiesOn, !session.reading else { return }
        session.reading = true
        defer { session.reading = false }
        do {
            var list = HomeAbilities(), from: Int? = 0
            while let start = from {
                let plain = try await askAbility(.abilities, try HomeAbilities.ask(from: start), purpose: "Asked your home what it can do")
                guard stillOpen(mark) else { return }
                from = try list.take(plain, from: start)
            }
            session.list = list
            session.readAt = Date()
            session.problem = nil
            let all = list.list
            var book = vault.homeAbilities
            let gone = book.check(against: all)
            if book != vault.homeAbilities { update { $0.homeAbilities = book } }
            if !gone.isEmpty { session.turnedOff = gone }
        } catch {
            guard stillOpen(mark), !Task.isCancelled else { return }
            session.problem = Self.extraWords(error, during: .asking)
        }
    }

    /// One message, to the home's own addresses, while this is switched on. The Sent log says that the home was asked and
    /// never what for.
    func askAbility(_ kind: HomeLinkKind, _ plain: Data, purpose: String) async throws -> Data {
        guard vault.homeAbilitiesOn else { throw HomeTrouble(HomeAbilityWords.off) }
        return try await askHome(kind, plain, networkGuard: vault.homeAbilitiesGuard, purpose: purpose, sources: [.homeAbilities])
    }

    static let askedPurpose = "Asked your home for something", changedPurpose = "Asked your home to do something"

    // MARK: Running one

    /// The age an answer has to suit: a child's own on their phone, and on an adult's the youngest child's, since "we" is
    /// all of them. 18 with no child whose age is known.
    var homeAge: Int {
        let now = Date(), calendar = Calendar.current
        if vault.homeAbilityPhone == .child { return vault.profiles.ownerProfile?.age(on: now, calendar: calendar) ?? 0 }
        return vault.profiles.people.filter { $0.stage == .child }.compactMap { $0.age(on: now, calendar: calendar) }.min() ?? 18
    }

    /// With the age it needs filled in. On a child's phone that is always their own.
    private func filled(_ values: HomeValues, for ability: HomeAbility) -> HomeValues {
        guard let need = ability.need(.age) else { return values }
        var values = values
        if vault.homeAbilityPhone == .child || values[need.id] == nil { values[need.id] = String(min(max(homeAge, need.least), need.most)) }
        return values
    }

    /// Runs one, from a question or a tap. What came of it is in the session, under `id`.
    /// - Parameters:
    ///   - tapped: the person has just seen exactly what it will change, and tapped to do it.
    ///   - handedOver: Siri or a Shortcut passed the words.
    ///   - guessed: Apple's model on this device chose it, where the words weren't plain.
    func runAbility(_ asked: HomeAbility, _ values: HomeValues = [:], turn id: UUID, tapped: Bool = false, handedOver: Bool = false, guessed: Bool = false) async {
        let session = homeAbilitySession, mark = openMark
        guard state == .unlocked, session.turns[id]?.isAsking != true else { return }
        var turn = HomeTurn(ability: asked, values: values, isAsking: true)
        session.turns[id] = turn
        // Read once each time Inglenook is opened, so one that changed at home is off before it is asked for.
        if session.list == nil { await readAbilities() }
        guard stillOpen(mark), session.turns[id] != nil else { return }
        let ability = session.list?.ability(asked.id) ?? asked
        turn.ability = ability
        turn.values = filled(values, for: ability)
        turn.isAsking = false
        func end(_ words: String, failed: Bool = true) {
            turn.isAsking = false
            turn.note = HomeNote(words: words, failed: failed)
            session.turns[id] = turn
        }
        if session.list != nil, session.list?.ability(asked.id) == nil { return end("Your home can't do that any more.") }
        let decision = HomeAbilityGate.decide(ability, book: vault.homeAbilities, policy: vault.policy, phone: vault.homeAbilityPhone, handedOver: handedOver,
                                               guessed: guessed)
        if case .denied(let reason) = decision { return end(session.list == nil ? session.problem ?? reason : reason) }
        let wanted: HomeDo
        do {
            wanted = try HomeDo.make(ability, turn.values)
        } catch {
            turn.needsMore = true
            return end((error as? HomeRefusal)?.message ?? "Your home needs to be told more.")
        }
        if decision == .needsConfirmation, !tapped {
            turn.waiting = wanted
            session.turns[id] = turn
            return
        }
        turn.isAsking = true
        session.turns[id] = turn
        do {
            if ability.changes {
                let done = try await changeOnce(wanted)
                guard stillOpen(mark), session.turns[id] != nil else { return }
                turn.made = ability.undoes ? done.word : nil
                turn.answer = done.answer.shapes.isEmpty ? nil : done.answer
                end("Done. \(ability.name).", failed: false)
            } else {
                let answer = try await readAbility(wanted)
                guard stillOpen(mark), session.turns[id] != nil else { return }
                turn.answer = answer.answer
                turn.leftOut = answer.leftOut
                turn.isAsking = false
                notice(ability, answer.answer, in: &turn)
                session.turns[id] = turn
            }
        } catch {
            guard stillOpen(mark), session.turns[id] != nil else { return }
            end(Self.abilityWords(error, during: ability.changes ? .change : .asking))
        }
    }

    /// A read, with only what this phone may show of it.
    func readAbility(_ wanted: HomeDo) async throws -> (answer: HomeAnswer, leftOut: Int) {
        let mark = openMark
        let answer = try HomeLinkAnswer.read(HomeAnswer.self, from: try await askAbility(.run, try wanted.plain(), purpose: Self.askedPurpose))
        guard stillOpen(mark) else { throw LockedMeanwhile() }
        if let result = answer.result, !result.ok { throw HomeTrouble(HomeAbilityWords.why(result)) }
        return answer.seen(by: vault.homeAbilities.looker(vault.profiles, now: Date(), calendar: .current))
    }

    /// The rest of a long list.
    func moreOf(_ id: UUID) async {
        let session = homeAbilitySession, mark = openMark
        guard var turn = session.turns[id], let before = turn.answer, let next = before.next, !turn.isAsking else { return }
        turn.isAsking = true
        session.turns[id] = turn
        do {
            let more = try await readAbility(try HomeDo.make(turn.ability, turn.values, from: next))
            guard stillOpen(mark), session.turns[id] != nil else { return }
            turn.answer = before.adding(more.answer)
            turn.leftOut += more.leftOut
        } catch {
            guard stillOpen(mark), session.turns[id] != nil else { return }
            turn.note = HomeNote(words: Self.abilityWords(error, during: .asking), failed: true)
        }
        turn.isAsking = false
        session.turns[id] = turn
    }

    /// Sends one change until the home has said how it went, with the same word each time so that it is done once
    /// (`HomeOnce`). Gives the word, to take it back by.
    func changeOnce(_ wanted: HomeDo) async throws -> (word: String, answer: HomeAnswer) {
        try await once(wanted.key) { try wanted.plain(once: $0) }
    }

    /// Takes back a change with the word it was made with.
    func undoOnce(_ ability: HomeAbility, change: String) async throws {
        _ = try await once("undo " + change) { try HomeDo.undo(ability, change: change, once: $0) }
    }

    private func once(_ key: String, _ message: (String) throws -> Data) async throws -> (word: String, answer: HomeAnswer) {
        let session = homeAbilitySession, mark = openMark
        var once = HomeOnce(word: session.words.word(for: key))
        let plain = try message(once.word)
        while true {
            var heard: HomeAnswer?, trouble: (any Error)?
            let next: HomeOnce.Next
            do {
                let answer = try HomeLinkAnswer.read(HomeAnswer.self, from: try await askAbility(.run, plain, purpose: Self.changedPurpose))
                heard = answer
                next = once.heard(answer.result)
            } catch {
                trouble = error
                next = once.lost(error)
            }
            guard stillOpen(mark) else { throw LockedMeanwhile() }
            switch next {
            case .done:
                session.words.answered()
                update { $0.record(ActionRecord(tool: HomeAbilityGate.tool, by: "You")) }
                return (once.word, heard ?? HomeAnswer())
            case .refused(let words):
                session.words.answered()
                throw HomeTrouble(heard?.result.map(HomeAbilityWords.why) ?? words)
            case .again(let seconds):
                try? await Task.sleep(for: .seconds(seconds))
                guard stillOpen(mark) else { throw LockedMeanwhile() }
            case .unsure:
                // Tapped again, it must be the same change and not another.
                guard let trouble else {
                    session.words.keep(once.word, for: key)
                    throw HomeTrouble(HomeLink.stillDoingWords)
                }
                if HomeLink.mayHaveBeenDone(trouble) { session.words.keep(once.word, for: key) }
                throw trouble
            }
        }
    }

    /// Do it, on a waiting change's card.
    func confirmAbility(_ id: UUID) async {
        guard let turn = homeAbilitySession.turns[id], let waiting = turn.waiting else { return }
        await runAbility(waiting.ability, waiting.values, turn: id, tapped: true)
    }

    func undoAbility(_ id: UUID) async {
        let session = homeAbilitySession, mark = openMark
        guard var turn = session.turns[id], let made = turn.made, !turn.isAsking else { return }
        turn.isAsking = true
        session.turns[id] = turn
        do {
            try await undoOnce(turn.ability, change: made)
            turn.made = nil
            turn.answer = nil
            turn.note = HomeNote(words: "Taken back.", failed: false)
        } catch {
            turn.note = HomeNote(words: Self.abilityWords(error, during: .change), failed: true)
        }
        guard stillOpen(mark), session.turns[id] != nil else { return }
        turn.isAsking = false
        session.turns[id] = turn
    }

    static func abilityWords(_ error: Error, during errand: HomeErrand) -> String {
        if let refusal = error as? HomeRefusal { return refusal.message }
        return extraWords(error, during: errand)
    }

    // MARK: Learning

    /// Whether anything in the answer is worth offering to keep, and whether it is asked for at the same time each week.
    /// Never on a child's phone, or from a private chat.
    private func notice(_ ability: HomeAbility, _ answer: HomeAnswer, in turn: inout HomeTurn) {
        guard vault.homeAbilityPhone == .adult, privateChat == nil else { return }
        let now = Date(), calendar = Calendar.current
        turn.fact = HomeTastes.offer(from: answer, sort: ability.sort, book: vault.homeAbilities, profiles: vault.profiles, now: now)
        var book = vault.homeAbilities
        let isHabit = book.noteAsked(ability, at: now, calendar: calendar)
        if book != vault.homeAbilities { update { $0.homeAbilities = book } }
        if isHabit { turn.habit = book.habitOffer(ability, calendar: calendar) }
    }

    func answerFact(_ id: UUID, keep: Bool) {
        guard let fact = homeAbilitySession.turns[id]?.fact else { return }
        homeAbilitySession.turns[id]?.fact = nil
        update { if keep { $0.homeAbilities.keep(fact) } else { $0.homeAbilities.pass(fact.text) } }
        if keep { homeAbilitySession.turns[id]?.note = HomeNote(words: "Kept. It's in What Inglenook knows.", failed: false) }
    }

    func answerHabit(_ id: UUID, yes: Bool) {
        guard let turn = homeAbilitySession.turns[id], turn.habit != nil else { return }
        homeAbilitySession.turns[id]?.habit = nil
        guard yes else { return update { $0.homeAbilities.passHabit(turn.ability) } }
        var made = false
        update { vault in
            guard vault.skills.count < SkillBook.maxSkills, let skill = vault.homeAbilities.makeRoutine(turn.ability, values: turn.values, now: Date()) else { return }
            vault.skills.append(skill)
            made = true
        }
        homeAbilitySession.turns[id]?.note = HomeNote(words: made ? "Done. It's in Settings, AI, Skills, to change or stop. It runs when Inglenook is open." : "There are too many skills to add one.", failed: !made)
    }

    /// At each unlock: a habit whose week was missed is forgotten.
    func tidyHomeAbilities(now: Date) {
        guard vault.homeLink != nil else { return }
        var book = vault.homeAbilities
        book.dropOldHabits(now: now, calendar: .current)
        if book != vault.homeAbilities { update { $0.homeAbilities = book } }
    }

    // MARK: A routine

    /// A skill that asks the home in place of a brain. Nil for any other.
    func runHomeRoutine(_ skill: Skill) async -> SkillRunResult? {
        guard let routine = vault.homeAbilities.routines[skill.id] else { return nil }
        let mark = openMark
        func failed(_ why: String) -> SkillRunResult { .failed(skill, problem: why, at: Date()) }
        if homeAbilitySession.list == nil { await readAbilities() }
        guard stillOpen(mark) else { return failed(LockedMeanwhile().localizedDescription) }
        let book = vault.homeAbilities
        guard let ability = book.on.first(where: { $0.id == routine.ability }),
              HomeAbilityGate.decide(ability, book: book, policy: vault.policy, phone: vault.homeAbilityPhone) == .run else { return failed(HomeAbilityWords.off) }
        do {
            let answer = try await readAbility(try HomeDo.make(ability, filled(routine.values, for: ability)))
            return .answered(skill, reply: answer.answer.words(), proposed: 0, sentTo: nil, at: Date())
        } catch {
            return failed(Self.abilityWords(error, during: .asking))
        }
    }

    // MARK: In the conversation

    /// "What shall we watch?", "How are the downloads?", "Photos of Gran at the beach": asked of the home, with no brain.
    /// True when the turn is dealt with.
    func answerFromHome(_ text: String, exchange id: Exchange.ID, spoken: Bool, handedOver: Bool) async -> Bool {
        guard vault.homeAbilitiesOn else { return false }
        let phone = vault.homeAbilityPhone
        let on = vault.homeAbilities.on.filter { phone == .adult || HomeAbilityRules.isForAChild($0) }
        guard !on.isEmpty else { return false }
        let aboutPhotos = phone == .adult && HomeAbilityMatch.isAboutPhotos(text) && on.contains { $0.sort == .photos }
        let mark = openMark
        var chosen: (ability: HomeAbility, values: HomeValues)?, guessed = false
        switch HomeAbilityMatch.read(text, in: on, now: Date(), calendar: .current) {
        case .one(let ability, let values): chosen = (ability, values)
        case .perhaps(let some):
            // Words from Siri or a Shortcut could be anyone's, so nothing is guessed from them.
            if !handedOver, let number = await HomeAbilityOnDevice.choose(for: text, among: some), some.indices.contains(number) {
                chosen = (some[number], [:])
                guessed = true
            }
        case .none: break
        }
        guard stillOpen(mark) else { return true }
        // A question about the family's photos is never passed on to a brain.
        if chosen == nil, aboutPhotos, let search = on.first(where: { $0.id == HomePhotoAbility.search.rawValue }) {
            chosen = (search, HomePhotos.values(from: text, now: Date(), calendar: .current))
        }
        guard let chosen else {
            guard aboutPhotos else { return false }
            finishFromHome("I couldn't tell which photos you meant. Open Photos at home in Settings, Home Assistant, to look.", exchange: id, spoken: spoken)
            return true
        }
        homeAbilitySession.turns = homeAbilitySession.turns.filter { turn in exchanges.contains { $0.id == turn.key } }
        await runAbility(chosen.ability, chosen.values, turn: id, handedOver: handedOver, guessed: guessed)
        guard stillOpen(mark), let turn = homeAbilitySession.turns[id] else { return true }
        finishFromHome(HomeTurnWords.reply(turn, child: phone == .child), exchange: id, spoken: spoken)
        return true
    }

    /// Kept nowhere, told to no brain and offered to none.
    private func finishFromHome(_ words: String, exchange id: Exchange.ID, spoken: Bool) {
        answer(id, reply: words, web: nil, plainly: true)
        keepHere(id)
        if spoken || vault.readAnswersAloud { AnswerSpeaker.shared.speak(words, voice: vault.voice, plainly: true) }
    }
}

/// What a turn says in the conversation, in a sentence or two. The rows under it hold the rest.
enum HomeTurnWords {
    static func reply(_ turn: HomeTurn, child: Bool) -> String {
        if let waiting = turn.waiting { return "\(waiting.sentence) It's waiting for your tap." }
        var said: [String] = []
        if let note = turn.note { said.append(note.words) }
        if let answer = turn.answer { said.append(answer.words()) }
        if let left = HomeAnswer.leftOutWords(turn.leftOut, child: child) { said.append(left) }
        if turn.answer?.isPartial == true { said.append(HomeAbilityWords.newer) }
        return said.isEmpty ? "Your home had nothing to show." : said.joined(separator: " ")
    }
}
