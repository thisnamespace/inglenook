import Foundation
import InglenookCore
import Observation

// The family's photos by way of the home (30 Dec 2026): looking for some, this day in other years, an album worth making,
// and "Remember this?". What may be shown, asked and learned is in `InglenookCore` (`HomePhotos`, `HomePhotoWords`).
//
// Everything here is in memory only, and goes at a lock: no picture, however small, is ever written down. Nothing here is
// given to a brain, on this device or off it, and nothing starts by itself: a photo is only ever asked for by somebody
// opening a screen or asking.

@MainActor
@Observable
final class HomePhotoSession {
    static let shared = HomePhotoSession()

    /// What was made or sent last, and the way back.
    struct Made {
        let kind: HomePhotoAbility
        let word: String
        /// People who go back to being asked about, for a rest taken back.
        var resting: [String] = []
    }

    var found: HomeAnswer?
    @ObservationIgnored var looked: HomeValues = [:]
    var thisDay: [HomeItem]?
    var groups: [HomeItem]?
    var questions: [HomeQuestion]?
    /// Which question is on screen.
    var place = 0
    var isAsking = false
    var note: HomeNote?
    var made: Made?
    var fact: HomeFact?
    /// Small pictures for `SharedPhotoSource`, from the last look, while unlocked.
    @ObservationIgnored var small: [String: HomePicture] = [:]

    var question: HomeQuestion? {
        guard let questions, questions.indices.contains(place) else { return nil }
        return questions[place]
    }

    func clear() {
        found = nil
        looked = [:]
        thisDay = nil
        groups = nil
        questions = nil
        place = 0
        note = nil
        made = nil
        fact = nil
        small = [:]
    }
}

extension AppModel {
    var homePhotos: HomePhotoSession { HomePhotoSession.shared }

    /// One of the photo abilities, once it has been said yes to. Only on an adult's phone.
    func photoAbility(_ kind: HomePhotoAbility) -> HomeAbility? {
        guard vault.homeAbilitiesOn, vault.homeAbilityPhone == .adult else { return nil }
        return vault.homeAbilities.on.first { $0.id == kind.rawValue && $0.sort == .photos }
    }

    var photosAtHomeOn: Bool { photoAbility(.search) != nil }

    /// "Remember this?" needs the ways to stop asking as well as the way to ask.
    var asksAboutPhotos: Bool { [HomePhotoAbility.ask, .describe, .dontAsk, .rest].allSatisfy { photoAbility($0) != nil } }

    /// One yes for all of the photo abilities on the card, or all of them off.
    func setPhotosAtHome(_ on: Bool, _ offered: [HomeAbility]) {
        guard !on || vault.homeAbilityPhone == .adult else { return }
        update { vault in
            for ability in offered { vault.homeAbilities.set(on, ability, at: Date()) }
            if !on { for kind in HomePhotoAbility.allCases { vault.homeAbilities.takeBack(kind.rawValue) } }
        }
        if !on { homePhotos.clear() }
    }

    // MARK: Asking

    /// A read of photos, with only what may be shown.
    /// - Parameter named: somebody was looked for by name or words, so a person at rest isn't left out.
    private func readPhotos(_ kind: HomePhotoAbility, _ values: HomeValues = [:], from: Int? = nil, named: Bool? = nil) async throws -> HomeAnswer {
        guard let ability = photoAbility(kind) else { throw HomeTrouble(SharedPhotoProblem.off.message) }
        let book = vault.homeAbilities
        guard HomeAbilityGate.decide(ability, book: book, policy: vault.policy, phone: vault.homeAbilityPhone) == .run else { throw HomeTrouble(SharedPhotoProblem.off.message) }
        let answer = try await readAbility(try HomeDo.make(ability, values, from: from)).answer
        let rules: HomePhotoAbility = named == false ? .thisDay : kind
        return HomePhotos.fit(answer, for: rules, resting: vault.homeAbilities.resting)
    }

    /// Runs one of the reads with the screen's note and spinner.
    private func looking(_ read: @MainActor () async throws -> Void) async {
        let session = homePhotos, mark = openMark
        guard state == .unlocked, !session.isAsking else { return }
        session.isAsking = true
        session.note = nil
        do {
            try await read()
        } catch {
            if stillOpen(mark), !Task.isCancelled { session.note = HomeNote(words: Self.abilityWords(error, during: .asking), failed: true) }
        }
        session.isAsking = false
    }

    func lookForPhotos(_ values: HomeValues) async {
        let session = homePhotos, mark = openMark
        await looking {
            let answer = try await self.readPhotos(.search, values)
            guard self.stillOpen(mark) else { return }
            session.looked = values
            session.found = answer
        }
    }

    func morePhotos() async {
        let session = homePhotos, mark = openMark
        guard let before = session.found, let next = before.next else { return }
        await looking {
            let answer = try await self.readPhotos(.search, session.looked, from: next)
            guard self.stillOpen(mark) else { return }
            session.found = before.adding(answer)
        }
    }

    func lookAtThisDay() async {
        let session = homePhotos, mark = openMark
        await looking {
            let today = MealDay.stamp(Date(), calendar: .current)
            let answer = try await self.readPhotos(.thisDay, [HomePhotoAbility.Need.day.rawValue: today])
            guard self.stillOpen(mark) else { return }
            session.thisDay = answer.shapes.flatMap(\.items)
        }
    }

    func lookForAlbums() async {
        let session = homePhotos, mark = openMark
        await looking {
            let answer = try await self.readPhotos(.albums)
            guard self.stillOpen(mark) else { return }
            session.groups = answer.shapes.flatMap(\.items)
        }
    }

    /// What to call an album, from the days out, birthdays and visits this phone knows of. Nothing of them goes but the
    /// name that is tapped.
    func albumName(for group: HomeItem) -> String {
        var birthdays: [HomeAlbumClues.Clue] = []
        let calendar = Calendar.current
        if let from = group.day.flatMap({ MealDay.date($0, calendar: calendar) }), vault.policy.allows(.read, on: .calendar) {
            let last = group.until.flatMap { MealDay.date($0, calendar: calendar) } ?? from
            if let end = calendar.date(byAdding: .day, value: 1, to: max(last, from)) {
                let ids = sources.birthdayCalendarIDs()
                // Never one in a calendar marked Only me: an album is for both.
                birthdays = eventsForOthers(from: from, to: end).filter { NudgeBuilder.isBirthday($0, birthdayCalendarIDs: ids) }
                    .map { HomeAlbumClues.Clue(from: MealDay.stamp($0.start, calendar: calendar), words: $0.title) }
            }
        }
        return HomeAlbumClues.make(vault, birthdays: birthdays).name(for: group, calendar: calendar)
    }

    func askAboutPhotos() async {
        let session = homePhotos, mark = openMark
        guard asksAboutPhotos else { return }
        await looking {
            let answer = try await self.readPhotos(.ask)
            guard self.stillOpen(mark) else { return }
            session.questions = HomePhotos.questions(in: answer)
            session.place = 0
            session.made = nil
            session.fact = nil
        }
    }

    // MARK: Changing, each from a tap

    /// One change to the photos at home. True once the home says it is done.
    @discardableResult
    private func changePhotos(_ kind: HomePhotoAbility, _ values: HomeValues, said: String, resting: [String] = []) async -> Bool {
        let session = homePhotos, mark = openMark
        guard state == .unlocked, !session.isAsking else { return false }
        session.isAsking = true
        session.note = nil
        defer { session.isAsking = false }
        do {
            guard let ability = photoAbility(kind) else { throw HomeTrouble(SharedPhotoProblem.off.message) }
            if case .denied(let reason) = HomeAbilityGate.decide(ability, book: vault.homeAbilities, policy: vault.policy, phone: vault.homeAbilityPhone) { throw HomeTrouble(reason) }
            let done = try await changeOnce(try HomeDo.make(ability, values))
            guard stillOpen(mark) else { return false }
            session.made = ability.undoes ? HomePhotoSession.Made(kind: kind, word: done.word, resting: resting) : nil
            session.note = HomeNote(words: said, failed: false)
            return true
        } catch {
            guard stillOpen(mark) else { return false }
            session.note = HomeNote(words: Self.abilityWords(error, during: .change), failed: true)
            return false
        }
    }

    func makeAlbum(_ group: HomeItem, named name: String) async {
        let made = await changePhotos(.makeAlbum, [HomePhotoAbility.Need.group.rawValue: group.id, HomePhotoAbility.Need.name.rawValue: name], said: "Made the album \(name).")
        if made { homePhotos.groups?.removeAll { $0.id == group.id } }
    }

    func undoPhotoChange() async {
        let session = homePhotos, mark = openMark
        guard let made = session.made, let ability = photoAbility(made.kind), !session.isAsking else { return }
        session.isAsking = true
        defer { session.isAsking = false }
        do {
            try await undoOnce(ability, change: made.word)
            guard stillOpen(mark) else { return }
            if !made.resting.isEmpty { update { $0.homeAbilities.endRest(made.resting) } }
            session.made = nil
            session.fact = nil
            session.note = HomeNote(words: "Taken back.", failed: false)
        } catch {
            guard stillOpen(mark) else { return }
            session.note = HomeNote(words: Self.abilityWords(error, during: .change), failed: true)
        }
    }

    // MARK: "Remember this?"

    /// What somebody typed or said to the question on screen, after their own tap. Their words go with the photo just as
    /// they are.
    func answerPhoto(_ text: String) async {
        let session = homePhotos
        guard let question = session.question else { return }
        session.fact = nil
        switch HomePhotoWords.read(text) {
        case .nothing: return
        case .skip: skipPhoto()
        case .dontAsk: await dontAskAboutPhoto()
        case .rest: await rest(HomePhotoWords.whoRests(question, reply: text), in: question)
        case .words(let words):
            let photo = [HomePhotoAbility.Need.photo.rawValue: question.photo.id, HomePhotoAbility.Need.words.rawValue: words]
            guard await changePhotos(.describe, photo, said: "Kept with the photo.") else { return }
            session.fact = HomePhotoWords.fact(from: question, reply: words, book: vault.homeAbilities, profiles: vault.profiles, now: Date())
            session.place += 1
        }
    }

    func skipPhoto() {
        homePhotos.note = nil
        homePhotos.made = nil
        homePhotos.fact = nil
        homePhotos.place += 1
    }

    func dontAskAboutPhoto() async {
        guard let question = homePhotos.question else { return }
        if await changePhotos(.dontAsk, [HomePhotoAbility.Need.photo.rawValue: question.photo.id], said: "I won't ask about that one again.") { homePhotos.place += 1 }
    }

    /// Somebody who has died, or shouldn't be shown. It holds on this phone at once, whether or not the home can be reached.
    func rest(_ people: [String], in question: HomeQuestion) async {
        let session = homePhotos
        update { $0.homeAbilities.rest(people) }
        // Any other question with them in it goes too, before the next is shown.
        let after = (session.questions ?? []).dropFirst(session.place + 1).filter { other in other.photo.people.allSatisfy { !people.contains($0.id) } }
        session.questions = Array((session.questions ?? []).prefix(session.place + 1)) + Array(after)
        // One message for each of them, or for the photo when the home knows nobody in it.
        let asks: [HomeValues] = people.isEmpty ? [[HomePhotoAbility.Need.photo.rawValue: question.photo.id]] : people.map { [HomePhotoAbility.Need.person.rawValue: $0] }
        var reached = true
        for ask in asks where reached { reached = await changePhotos(.rest, ask, said: HomePhotoWords.resting, resting: people) }
        guard state == .unlocked else { return }
        // Said the same either way: it is no time for a warning about a network.
        session.note = HomeNote(words: HomePhotoWords.resting, failed: false)
        session.place += 1
    }

    func answerPhotoFact(keep: Bool) {
        guard let fact = homePhotos.fact else { return }
        homePhotos.fact = nil
        update { if keep { $0.homeAbilities.keep(fact) } else { $0.homeAbilities.pass(fact.text) } }
    }

    // MARK: For the rest of the app

    fileprivate func findSharedPhotos(_ ask: SharedPhotoAsk) async throws -> [HomeItem] {
        var values: HomeValues = [:]
        values[HomePhotoAbility.Need.from.rawValue] = ask.from
        values[HomePhotoAbility.Need.until.rawValue] = ask.until
        values[HomePhotoAbility.Need.words.rawValue] = ask.words
        values[HomePhotoAbility.Need.place.rawValue] = ask.place
        var items: [HomeItem] = [], from: Int?
        for _ in 0..<10 {
            let answer = try await readPhotos(.search, values, from: from, named: ask.words != nil)
            items += answer.shapes.flatMap(\.items)
            guard let next = answer.next, next > (from ?? 0), items.count < SharedPhotoAsk.most else { break }
            from = next
        }
        return Array(items.prefix(SharedPhotoAsk.most))
    }

    /// One photo at a size to fill a screen.
    func largePhoto(_ id: String) async throws -> HomePicture {
        let answer = try await readPhotos(.picture, [HomePhotoAbility.Need.photo.rawValue: id])
        guard let picture = answer.shapes.flatMap(\.items).first(where: { $0.id == id })?.picture else { throw HomeTrouble("Your home couldn't show that photo.") }
        return picture
    }
}

/// The home's photos as any other feature asks for them (`SharedPhotoSource`).
struct HomeSharedPhotos: SharedPhotoSource {
    let model: AppModel

    func photos(_ ask: SharedPhotoAsk) async throws -> [SharedPhoto] {
        do {
            let items = try await model.findSharedPhotos(ask)
            for item in items { model.homePhotos.small[item.id] = item.picture }
            return items.map(HomePhotos.shared).sorted { ($0.day ?? "", $0.id) < ($1.day ?? "", $1.id) }
        } catch {
            throw SharedPhotoProblem.couldNot(AppModel.abilityWords(error, during: .asking))
        }
    }

    func picture(of id: SharedPhoto.ID, large: Bool) async throws -> Data {
        if !large, let small = model.homePhotos.small[id] { return small.data }
        do {
            return try await model.largePhoto(id).data
        } catch {
            throw SharedPhotoProblem.couldNot(AppModel.abilityWords(error, during: .asking))
        }
    }
}
