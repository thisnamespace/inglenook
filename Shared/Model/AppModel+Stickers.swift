import Foundation
import InglenookCore
import Observation
#if os(iOS)
import UIKit
#endif

// Stickers on chore stars (Michael, 29 Dec 2026). The rules are in `InglenookCore` (`StickerBook`): this
// asks for a sticker after a tick, keeps the ones chosen and asks Claude for a new one when a grown-up
// taps. Plain code apart from that one request, which carries only the words on the screen.

/// The sheet a child picks from, and the chores waiting for it. In memory only, and cleared on lock.
@MainActor @Observable
final class StickerDesk {
    static let shared = StickerDesk()

    /// A chore just ticked, or one done lately with no sticker yet.
    struct Ask: Identifiable, Equatable {
        /// The reminder's id.
        let id: String
        let person: String
        let title: String
        let externalID: String?
        let day: String
    }

    /// The chores one sheet asks about, one after another.
    struct Round: Identifiable, Equatable {
        let id = UUID()
        let asks: [Ask]
    }

    /// How long after the last tick the sheet opens, so five chores ticked in a row are one sheet.
    static let pause: TimeInterval = 2
    /// How long Not now keeps it from opening by itself.
    static let quietFor: TimeInterval = 5 * 60

    /// The sheet that is open.
    var round: Round?
    @ObservationIgnored private var waiting: [Ask] = []
    /// Asked about since the last lock, so a star written after its tick doesn't ask twice.
    @ObservationIgnored private(set) var asked: Set<String> = []
    @ObservationIgnored private var pausing: Task<Void, Never>?
    @ObservationIgnored private var quietUntil = Date.distantPast

    func add(_ ask: Ask) {
        asked.insert(ask.id)
        waiting.removeAll { $0.id == ask.id }
        waiting.append(ask)
        pausing?.cancel()
        pausing = Task {
            try? await Task.sleep(for: .seconds(Self.pause))
            guard !Task.isCancelled else { return }
            openIfItMay()
        }
    }

    func drop(_ id: String) {
        asked.remove(id)
        waiting.removeAll { $0.id == id }
    }

    /// Not while it was put off a moment ago, behind another sheet, or while Inglenook isn't in front. The
    /// stars are safe either way, and their stickers can be chosen from the child's screen.
    private func openIfItMay() {
        let asks = waiting
        waiting = []
        guard !asks.isEmpty, round == nil, Date() >= quietUntil, Self.isClear else { return }
        round = Round(asks: asks)
    }

    func open(_ asks: [Ask]) {
        guard !asks.isEmpty, round == nil else { return }
        round = Round(asks: asks)
    }

    func notNow() {
        quietUntil = Date().addingTimeInterval(Self.quietFor)
        round = nil
    }

    /// Everything here names a chore, so all of it goes as Inglenook locks.
    func clear() {
        pausing?.cancel()
        pausing = nil
        waiting = []
        asked = []
        round = nil
    }

    private static var isClear: Bool {
        #if os(iOS)
        let front = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first { $0.activationState == .foregroundActive }
        guard let root = front?.keyWindow?.rootViewController else { return false }
        return root.presentedViewController == nil
        #else
        return true
        #endif
    }
}

extension AppModel {
    var stickerDesk: StickerDesk { .shared }

    /// Changes the stickers and nothing else.
    func setStickers(_ change: (inout StickerBook) -> Void) {
        var book = vault.stickers
        change(&book)
        guard book != vault.stickers else { return }
        update { $0.stickers = book }
    }

    /// After a tick: asks the child to choose, once the ticking has stopped. Only for a chore of someone
    /// whose stickers are switched on, that hasn't earned its star or a sticker today.
    func askForSticker(_ reminder: FamilyReminder, at date: Date = Date()) {
        guard state == .unlocked, reminder.isChore, let person = reminder.person, vault.stickers.asks(person, stars: vault.stars) else { return }
        let day = StarBook.stamp(date, calendar: .current)
        guard vault.stickers.placement(for: reminder.id, externalID: reminder.externalID, day: day) == nil,
              !vault.stars.awards.contains(where: { $0.choreID == reminder.id && $0.day == day }) else { return }
        stickerDesk.add(StickerDesk.Ask(id: reminder.id, person: person, title: reminder.title, externalID: reminder.externalID, day: day))
    }

    /// The tick was undone, or couldn't be written: nothing was earned, so its sticker comes off again.
    func takeBackSticker(_ reminderID: String) {
        guard stickerDesk.asked.contains(reminderID) else { return }
        stickerDesk.drop(reminderID)
        let day = StarBook.stamp(Date(), calendar: .current)
        guard !vault.stars.awards.contains(where: { $0.choreID == reminderID && $0.day == day }) else { return }
        setStickers { $0.remove(choreID: reminderID, day: day) }
    }

    func chooseSticker(_ sticker: String, for ask: StickerDesk.Ask) {
        setStickers { $0.place(sticker, person: ask.person, choreID: ask.id, externalID: ask.externalID, day: ask.day, at: Date()) }
    }

    /// Chores of the last few days with a star and no sticker, for the child's own screen. A chore whose
    /// reminder has gone isn't offered: there is no title to say which it was.
    func stickersToChoose(for person: String) -> [StickerDesk.Ask] {
        vault.stickers.waiting(for: person, stars: vault.stars, now: Date(), calendar: .current).compactMap { award in
            guard let reminder = reminders.first(where: { $0.id == award.choreID }) else { return nil }
            return StickerDesk.Ask(id: reminder.id, person: person, title: reminder.title, externalID: reminder.externalID, day: award.day)
        }
    }

    /// Start again, once the path is finished: the reward was had. The phone's owner agrees with Face ID or
    /// the passcode, as for any trade, since the child may be the one holding it.
    func startStickersAgain(for person: String) async -> StarTrade? {
        guard let path = vault.stickers.path(for: person, stars: vault.stars), path.isEarned else { return nil }
        if !isUITest {
            guard await KeyVault.ownerAgrees(to: "Let \(person) have \(path.reward) and start again") else { return nil }
        }
        // It may have locked while Face ID was asked for.
        guard state == .unlocked else { return nil }
        var trade: StarTrade?
        update { trade = $0.startStickersAgain(for: person) }
        return trade
    }

    // MARK: A new sticker

    enum StickerReply: Equatable {
        case drawing(StickerDrawing)
        /// An original idea, in place of a character from a film, TV or a game.
        case instead(String)
        case problem(String)
    }

    /// Sends the words on the screen to Claude, after the grown-up's own tap, and nothing else. What comes
    /// back is only shown: it is kept when they tap Use it. It goes on if they leave `screen`, and the drawing is then on
    /// Home to look at.
    /// - Returns: nil when it finished away.
    func drawSticker(_ typed: String, for screen: AwayWatch) async -> StickerReply? {
        guard state == .unlocked else { return .problem("Unlock Inglenook first.") }
        guard vault.newStickersOn else { return .problem(StickerArtist.Refusal.off.message) }
        let words: String
        switch vault.stickerWords(typed) {
        case .success(let clean): words = clean
        case .failure(let refusal): return .problem(refusal.message)
        }
        #if DEBUG
        // No network in UI tests: an invented drawing.
        if isUITest { return StickerSeed.drawing.map(StickerReply.drawing) ?? .problem("No drawing.") }
        #endif
        let settings = BrainSettings(kind: .claude, model: vault.brain.kind == .claude ? vault.brain.model : nil)
        let guess = CostEstimate.short(characters: words.count)
        let job = AwayResult(kind: .sticker, name: "A new sticker", sources: [.newStickers])
        do {
            try await agreeCost(settings, guess)
            let answer = try await keepGoing(job, asking: .claude, for: screen, { [weak self] _ -> StickerArtist.Answer in
                guard let self, self.state == .unlocked else { throw LockedMeanwhile() }
                self.awayWork.maySpend(job.id, AwaySpending(settings, for: .stickers, guess: guess))
                // A drawing that can't be used is asked for once more, with what was wrong (rule 13).
                do { return try await self.askForSticker(words) } catch let refusal as StickerDrawing.Refusal {
                    return try await self.askForSticker(words, again: refusal.again)
                }
            }, found: { answer in
                guard case .drawing(let drawing) = answer else { return job.ended(nil) }
                return job.ended(.sticker(drawing, words: words), found: 1)
            })
            return switch answer {
            case .drawing(let drawing): .drawing(drawing)
            case .instead(let idea): .instead(idea)
            case nil: nil
            }
        } catch is LockedMeanwhile {
            return .problem("Locked before the drawing came back.")
        } catch let stopped as CostNotAgreed {
            return .problem(stopped.localizedDescription)
        } catch let refusal as StickerArtist.Refusal {
            return .problem(refusal.message)
        } catch is StickerDrawing.Refusal {
            return .problem("What came back wasn't a drawing Inglenook will show, even when it was asked again. Try other words.")
        } catch BrainError.declined {
            return .problem("Claude chose not to draw that one. Try other words.")
        } catch let stopped as FamilyKeyStopped {
            return .problem(stopped.localizedDescription)
        } catch BrainError.provider(let status, _) {
            return .problem(status == 401 || status == 403 ? "Claude refused the key. Check it in Settings, AI."
                                                           : "Claude answered with an error (\(status)).")
        } catch is NetworkGuardError {
            return .problem("New stickers is off, so nothing was sent.")
        } catch {
            return .problem("The drawing didn't finish. Check the connection and try again.")
        }
    }

    /// The one request, built from the settings as they are now, so switching New stickers off stops it.
    private func askForSticker(_ words: String, again: String? = nil) async throws -> StickerArtist.Answer {
        let request = try StickerArtist.request(words: words, on: vault.newStickersOn, apiKey: vault.brainKey(for: .claude),
                                                model: vault.brain.kind == .claude ? vault.brain.model : nil, again: again)
        let networkGuard = vault.newStickersGuard
        let sent = try await logged(EgressRecord(host: StickerArtist.host, purpose: StickerArtist.purpose, sources: [.newStickers],
                                                 bytesSent: request.httpBody?.count ?? 0)) {
            try await counted(request, networkGuard: networkGuard, for: .stickers)
        }
        return try StickerArtist.answer(from: sent.data)
    }

    // MARK: With the family

    /// Switches sharing the children's stickers on or off on this phone, then syncs.
    func setFamilyStickers(_ on: Bool) async {
        guard vault.family?.replica != nil else { return }
        update { $0.family?.setSharingStickers(on) }
        await syncFamily()
    }

    /// Choosing has finished: the other adult's phone sees it soon, if stickers are shared.
    func stickersChosen() {
        guard vault.family?.sharing.stickers == true else { return }
        syncFamilyIfOn()
    }
}
