import CoreGraphics
import Foundation
import InglenookCore

/// Stories (asked for by Michael, 30 Dec 2026). Plain code on the vault, for the grown-ups, and never on a child's own
/// device. What is said in the conversation is read here before any brain is asked, and the turn stays on this device
/// (`AskResult.staysHere`), as one about a child's firsts does.
extension AppModel {
    var mayKeepStories: Bool { mayKeepFirsts }

    /// Whether Home's menu has a place for them: a child to begin one for, or one there already.
    var showsStories: Bool { mayKeepStories && (!firstsChildren.isEmpty || !vault.stories.isEmpty) }

    /// Changes them and nothing else. Returns why not, in words for the screen, or nil.
    @discardableResult
    func changeStories(_ change: (inout StoryBook) throws -> Void) -> String? {
        guard mayKeepStories else { return nil }
        var book = vault.stories
        do { try change(&book) } catch { return error.localizedDescription }
        guard book != vault.stories else { return nil }
        update { $0.stories = book }
        // The other parent's phone sees it soon, if they are shared.
        if vault.family?.sharing.stories == true { syncFamilyIfOn() }
        return nil
    }

    func mayChange(_ story: FamilyStory) -> Bool { StoryRules.mayChange(story, profiles: vault.profiles) }

    /// What to add before someone is deleted from People: their story isn't lost with them.
    func storyStays(_ person: FamilyProfile.ID) -> String {
        guard mayKeepStories, let story = vault.stories.stories.first(where: { $0.people.contains(person) }) else { return "" }
        return " \(story.title) stays, and Inglenook then asks what to do with it."
    }

    // MARK: Apple's on-device model, for a chapter's name

    func mayNameChapter(_ moments: [StoryMoment]) -> Bool {
        mayKeepStories && StoryNamingOnDevice.isAvailable && StoryNaming.prompt(for: moments, in: vault.stories) != nil
    }

    /// A name made only of the family's own words, or nil.
    func chapterName(for moments: [StoryMoment]) async -> String? {
        guard mayKeepStories, let notes = StoryNaming.prompt(for: moments, in: vault.stories) else { return nil }
        let mark = openMark
        guard let name = try? await StoryNamingOnDevice.name(for: notes), stillOpen(mark) else { return nil }
        return StoryNaming.checked(name, for: moments)
    }

    // MARK: Leaving, on a tap

    /// The chosen pictures, each drawn again as a JPEG with nothing of where or when it was taken. In memory only, and
    /// nil when Inglenook locked meanwhile.
    func picturesToLeave(_ moments: [StoryMoment]) async -> [StoryMoment.ID: Data]? {
        let mark = openMark
        var made: [StoryMoment.ID: Data] = [:]
        for moment in moments {
            guard let picture = moment.picture, picture.mayLeave, let image = await livePicture(picture, side: 1_600) else { continue }
            made[moment.id] = PictureSizing.jpeg(of: image, longestSide: 1_600)
        }
        return stillOpen(mark) ? made : nil
    }

    // MARK: In the conversation

    /// "Add to Ella's story: she sang to the ducks today", "What did Gran say about the beach?" and "A year ago today",
    /// with no brain. False for anything else, which goes on as usual.
    func answerStories(_ asked: String, exchange id: Exchange.ID, spoken: Bool, handedOver: Bool) -> Bool {
        let now = Date(), calendar = Calendar.current
        let index = exchanges.firstIndex { $0.id == id } ?? 0
        let last = index == 0 ? nil : exchanges[index - 1].stories?.moment
        guard let ask = StoriesAsk.read(asked, in: vault, follows: last != nil, now: now, calendar: calendar) else { return false }
        func finish(_ words: String, said: String? = nil, _ turn: StoryTurn = .plain) -> Bool {
            answer(id, reply: words, web: nil, plainly: true)
            keepHere(id, stories: turn)
            if spoken || vault.readAnswersAloud { AnswerSpeaker.shared.speak(said ?? words, voice: vault.voice, plainly: true) }
            return true
        }
        guard mayKeepStories else { return finish(StoryWords.grownUps) }
        switch ask {
        case .add(let draft):
            switch draft.target {
            case .anotherAdult: return finish(StoryWords.anotherAdult)
            case .stranger(let name): return finish(StoryWords.stranger(name))
            case .of, .family, .titled: break
            }
            // A Shortcut can pass anyone's words, so those wait for a tap (rule 4).
            if handedOver { return finish(FirstsWords.handedOver, .waiting(draft)) }
            guard let when = draft.when else { return finish(StoryWords.whenWasIt, .waiting(draft)) }
            return add(draft, when: when, now: now, finish: { finish($0, said: $1, $2) })
        case .said(let name, let about):
            let found = vault.stories.find(saidBy: name, about: about)
            return finish(StoryWords.said(found, by: name, calendar: calendar), .look(found.prefix(3).map(\.id)))
        case .lookBack(let child):
            let found = vault.lookBack(at: child, now: now, calendar: calendar)
            return finish(StoryWords.lookBack(found, calendar: calendar), .look(found.stories.prefix(3).map(\.id)))
        case .open(let target):
            guard let story = vault.stories.story(for: target) else { return finish(StoryWords.none) }
            let isEmpty = vault.stories.partsToPlay(of: story.id).isEmpty
            return finish(isEmpty ? StoryWords.empty(story) : StoryWords.ready(story), .story(story.id))
        case .quiet:
            guard let last else { return false }
            changeStories { $0.setQuiet(last, true, now: now) }
            return finish(StoryWords.quiet, .look([last]))
        case .takeOut:
            guard let last else { return false }
            return finish(StoryWords.takeOut, .takeOut(last))
        case .reword(let words):
            guard let last, let before = vault.stories.moment(last), let story = vault.stories.story(before.storyID) else { return false }
            guard mayChange(story) else { return finish(StoryProblem.theirs.localizedDescription) }
            if handedOver { return finish(FirstsWords.handedOver, .look([last])) }
            if let problem = changeStories({ try $0.reword(last, words, now: now, calendar: calendar) }) { return finish(problem, .look([last])) }
            return finish(vault.stories.moment(last).map(StoryWords.reworded) ?? "Changed.", .reworded(last, before: before.words))
        }
    }

    private func add(_ draft: StoryDraft, when: String, now: Date, finish: (String, String?, StoryTurn) -> Bool) -> Bool {
        if let story = vault.stories.story(for: draft.target), !mayChange(story) { return finish(StoryProblem.theirs.localizedDescription, nil, .plain) }
        let stories = Set(vault.stories.stories.map(\.id)), moments = Set(vault.stories.moments.map(\.id))
        let profiles = vault.profiles
        var kept: StoryMoment?
        let problem = changeStories { book in
            let story = try book.storyToAddTo(draft.target, profiles: profiles, now: now)
            kept = try book.add(StoryMoment.Draft(when: when, words: draft.words, saidBy: draft.saidBy), to: story.id, now: now, calendar: .current)
        }
        if let problem { return finish(problem + " Nothing was sent.", nil, .plain) }
        guard let kept, let story = vault.stories.story(kept.storyID) else { return finish(StoryWords.grownUps, nil, .plain) }
        let turn: StoryTurn = moments.contains(kept.id) ? .look([kept.id]) : .kept(kept.id, began: stories.contains(story.id) ? nil : story.id)
        return finish(StoryWords.kept(kept, in: story, calendar: .current), StoryWords.keptAloud(kept, in: story, calendar: .current), turn)
    }

    // MARK: With the family

    /// Switches sharing them with the other parent on or off on this phone, then syncs.
    func setFamilyStories(_ on: Bool) async {
        guard vault.family?.replica != nil else { return }
        update { $0.family?.setSharingStories(on) }
        await syncFamily()
    }
}

/// What a turn about a story has under it. It holds identifiers, and words only until they are kept. In memory only.
enum StoryTurn: Equatable {
    /// Just kept, with Undo, which also takes back a story begun for it.
    case kept(StoryMoment.ID, began: FamilyStory.ID?)
    /// Not kept yet: when it was isn't clear, or the words came from Siri or a Shortcut.
    case waiting(StoryDraft)
    case look([StoryMoment.ID])
    case story(FamilyStory.ID)
    case takeOut(StoryMoment.ID)
    /// Changed, with the words it had, to put back.
    case reworded(StoryMoment.ID, before: String)
    case plain

    /// The one "that" means in what is said next.
    var moment: StoryMoment.ID? {
        switch self {
        case .kept(let id, _), .takeOut(let id), .reworded(let id, _): id
        case .look(let ids): ids.count == 1 ? ids[0] : nil
        case .waiting, .story, .plain: nil
        }
    }
}

#if DEBUG
/// Invented stories: "-InglenookSeedStories" beside "-InglenookSeedBoard", in a UI test's throwaway vault only (rule 7).
/// It adds Ottilie and her firsts (`FirstsSeed`), a story of hers with a chapter, a drawn picture and something Gran said,
/// one of the family's, and a chapter to keep. With "-InglenookSeedQuiet" her story is empty. With "-InglenookSeedLeftBehind"
/// Ottilie has been taken out of People, and with "-InglenookSeedRemembered" Gran has died. "-InglenookOpenSettings" opens
/// `stories`, `story`, `storymoment`, `newstory`, `playstory`, `savestory`, `storychapters` or `remembered`. Without this
/// seed `stories` is the empty screen.
enum StorySeed {
    private static func has(_ flag: String) -> Bool { ProcessInfo.processInfo.arguments.contains(flag) }
    static let isOn = BoardSeed.isOn && has("-InglenookSeedStories")
    static let drawn = "seed-picture-"

    static func vault(_ fresh: Vault, now: Date) -> Vault {
        var vault = FirstsSeed.isOn ? fresh : FirstsSeed.vault(fresh, now: now)
        let calendar = Calendar.current
        guard let ottilie = vault.profiles.people.first(where: { $0.name == "Ottilie" }) else { return vault }
        func ago(_ days: Int, years: Int = 0) -> String {
            let then = calendar.date(byAdding: .year, value: -years, to: now) ?? now
            return MealDay.stamp(calendar.date(byAdding: .day, value: -days, to: then) ?? then, calendar: calendar)
        }
        guard let hers = try? vault.stories.start(StoryWords.title(for: ottilie), of: [ottilie.id], profiles: vault.profiles, now: now),
              !BoardSeed.isQuiet else { return vault }
        let sea = try? vault.stories.addChapter("By the sea", to: hers.id, now: now)
        func add(_ words: String, on when: String, by name: String = "", title: String = "", picture: String? = nil, in chapter: StoryChapter.ID?, quiet: Bool = false,
                 to story: FamilyStory.ID) {
            let draft = StoryMoment.Draft(when: when, title: title, words: words, saidBy: name, picture: picture.map { StoryPicture(.photos, id: drawn + $0) },
                                          chapterID: chapter, isQuiet: quiet)
            _ = try? vault.stories.add(draft, to: story, now: now, calendar: calendar)
        }
        add("Sang to the ducks all the way round the pond", on: ago(5), picture: "pond", in: nil, to: hers.id)
        add("The sea was much colder in my day", on: ago(2, years: 1), by: "Gran", title: "Seaview Bay", picture: "sea", in: sea?.id, to: hers.id)
        add("Buried Robin's shoes in the sand", on: ago(1, years: 1), in: sea?.id, to: hers.id)
        add("", on: String(ago(0, years: 1).prefix(7)), picture: "sand", in: sea?.id, to: hers.id)
        add("Cried at the seagulls", on: ago(0, years: 1), in: sea?.id, quiet: true, to: hers.id)
        if let ours = try? vault.stories.start(StoryWords.ours, of: [], isFamily: true, profiles: vault.profiles, now: now) {
            add("Lost one shoe each and laughed about it", on: ago(30), in: nil, to: ours.id)
        }
        if has("-InglenookSeedRemembered") { try? vault.stories.remember("Gran") }
        if has("-InglenookSeedLeftBehind") { _ = vault.profiles.remove(ottilie.id) }
        return vault
    }

    /// A plain drawing, for a UI test: no real photo is in this repository (rule 7).
    static func picture(_ id: String) -> CGImage? {
        guard let context = CGContext(data: nil, width: 800, height: 600, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        let isPond = id.hasSuffix("pond")
        context.setFillColor(CGColor(red: 0.8, green: 0.89, blue: 0.94, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 800, height: 600))
        context.setFillColor(isPond ? CGColor(red: 0.3, green: 0.52, blue: 0.36, alpha: 1) : CGColor(red: 0.88, green: 0.78, blue: 0.56, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 800, height: 220))
        context.setFillColor(CGColor(red: 0.2, green: 0.45, blue: 0.6, alpha: 1))
        context.fillEllipse(in: CGRect(x: 120, y: isPond ? 60 : 190, width: 560, height: 120))
        return context.makeImage()
    }
}
#endif
