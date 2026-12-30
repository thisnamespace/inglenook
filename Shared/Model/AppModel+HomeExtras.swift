import CoreGraphics
import Foundation
import ImageIO
import InglenookCore
import Observation
import SwiftUI
import UniformTypeIdentifiers

// Three more things by way of the linked home (30 Dec 2026), each ticked for this phone by whoever looks after it, and
// each only for an adult's own phone. What may be asked and what is done with the answers is in `InglenookCore`
// (`HomeCharts`, `HomeStays`, `SpokenAtHome`). This is the app's side:
// - the charts and the stays are read when someone looks, held in memory, and gone at a lock. They go by the same switch
//   as controlling the home;
// - each change is a tap of the person's own, with a word of its own, asked for again with that word if the answer is lost;
// - what was asked aloud has a switch of its own, is kept in the vault, and the home is told it was got only once the
//   vault has been saved.

/// The charts, the stays and what they last said, for as long as Inglenook is unlocked.
@MainActor
@Observable
final class HomeExtrasSession {
    static let shared = HomeExtrasSession()

    var charts: HomeCharts?
    var stays: HomeStays?
    /// The pictures up at home (`AppModel+HomePins.swift`).
    var pins: HomePins?
    var reading = false
    /// A change is on its way.
    var busy = false
    var note: HomeNote?
    /// Why it couldn't be read.
    var problem: String?
    /// The family's own stickers as they look on the frame, by the home's name for each.
    var pictures: [String: CGImage] = [:]
    @ObservationIgnored var asking: Set<String> = []
    @ObservationIgnored var words = HomeOnceWords()

    var collecting = false
    var spokenProblem: String?
    /// The home said this phone may not have what was asked aloud, or doesn't know of it. Not asked again until the next
    /// unlock or a tap.
    @ObservationIgnored var spokenStopped = false

    func clear() {
        charts = nil
        stays = nil
        pins = nil
        HomePinSession.shared.clear()
        note = nil
        problem = nil
        pictures = [:]
        asking = []
        words.answered()
        spokenProblem = nil
        spokenStopped = false
    }
}

extension AppModel {
    var homeExtras: HomeExtrasSession { HomeExtrasSession.shared }

    // MARK: Reading

    func readCharts() async {
        await readExtra(.charts, HomeChartsAsk.read(), purpose: "Asked your home for the children's sticker charts") { (charts: HomeCharts) in
            self.homeExtras.charts = charts
        }
    }

    func readStays() async {
        await readExtra(.visitors, HomeStayChange.read(), purpose: "Asked your home which rooms can be kept warm") { (stays: HomeStays) in
            self.homeExtras.stays = stays
        }
    }

    func readExtra<Answer: Decodable & Sendable>(_ kind: HomeLinkKind, _ plain: Data, purpose: String, _ take: (Answer) -> Void) async {
        let session = homeExtras, mark = openMark
        guard state == .unlocked, vault.homeControlOn, !session.reading, !session.busy else { return }
        session.reading = true
        defer { session.reading = false }
        do {
            let answer = try HomeLinkAnswer.read(Answer.self, from: try await askExtra(kind, plain, purpose: purpose))
            guard stillOpen(mark) else { return }
            take(answer)
            session.problem = nil
            session.words.answered()
        } catch {
            guard stillOpen(mark), !Task.isCancelled else { return }
            session.problem = Self.extraWords(error, during: .asking)
        }
    }

    func askExtra(_ kind: HomeLinkKind, _ plain: Data, purpose: String) async throws -> Data {
        guard vault.homeControlOn else { throw HomeTrouble("Control of your home is off on this phone.") }
        return try await askHome(kind, plain, networkGuard: vault.homeControlGuard, purpose: purpose, sources: [.homeControl])
    }

    /// One of the family's own stickers, as it looks on the frame. A star stands in until it comes.
    func readOwnSticker(_ id: String) async {
        let session = homeExtras, mark = openMark
        guard session.charts?.own.contains(where: { $0.id == id }) == true, session.pictures[id] == nil, session.asking.insert(id).inserted else { return }
        defer { session.asking.remove(id) }
        guard let plain = try? HomeChartsAsk.picture(id), let answer = try? await askExtra(.charts, plain, purpose: "Asked your home for one of your own stickers"),
              stillOpen(mark), let data = try? HomeChartsAsk.picture(from: answer) else { return }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return }
        session.pictures[id] = image
    }

    // MARK: Changing

    /// A change to the charts, from a tap. True once the home has said it is done.
    @discardableResult
    func changeCharts(_ change: HomeChartChange, said: String) async -> Bool {
        let session = homeExtras
        guard let charts = session.charts else { return false }
        if case .sticker(let sent) = change { session.pictures[sent.id] = nil }
        return await changeExtra(said: said) {
            _ = try await self.doOnce(.charts, key: change.key, purpose: "Asked to change a sticker chart at home", plain: { try change.plain(once: $0, in: charts) },
                                      result: \HomeCharts.result) { session.charts = $0 }
        }
    }

    /// A stay begun or ended, from the tap that confirms it.
    @discardableResult
    func changeStay(_ change: HomeStayChange, said: String) async -> Bool {
        let session = homeExtras
        return await changeExtra(said: said) {
            let now = try await self.doOnce(.visitors, key: change.key, purpose: "Asked to keep a room warm, or to stop", plain: { try change.plain(once: $0) },
                                            result: \HomeStays.result) { session.stays = $0 }
            // It counts only if the home has kept exactly what was confirmed.
            guard change.isSeen(in: now) else { throw HomeTrouble("Your home didn't keep that as it was asked. Check the list.") }
        }
    }

    func changeExtra(said: String, _ change: @MainActor () async throws -> Void) async -> Bool {
        let session = homeExtras, mark = openMark
        guard state == .unlocked, !session.busy else { return false }
        session.busy = true
        session.note = nil
        defer { session.busy = false }
        do {
            // The person's own tap, held to the grant as every action is.
            let action = ProposedAction(tool: HomeTools.control, arguments: [:])
            if case .denied(let reason) = ActionValidator.decide(action, policy: vault.policy, from: .onDeviceBrain) { throw HomeTrouble(reason) }
            try await change()
            guard stillOpen(mark) else { return false }
            update { $0.record(ActionRecord(tool: HomeTools.control, by: "You")) }
            session.note = HomeNote(words: said, failed: false)
            return true
        } catch {
            guard stillOpen(mark) else { return false }
            session.note = HomeNote(words: Self.extraWords(error, during: .change), failed: true)
            return false
        }
    }

    /// Sends one change until the home has said how it went, with the same word each time so it is done once (`HomeOnce`).
    func doOnce<Answer: Decodable & Sendable>(_ kind: HomeLinkKind, key: String, purpose: String, plain: (String) throws -> Data,
                                                      result: (Answer) -> HomeResult?, take: (Answer) -> Void) async throws -> Answer {
        let session = homeExtras, mark = openMark
        var once = HomeOnce(word: session.words.word(for: key))
        let message = try plain(once.word)
        while true {
            var heard: Answer?
            var trouble: (any Error)?
            let next: HomeOnce.Next
            do {
                let answer = try HomeLinkAnswer.read(Answer.self, from: try await askExtra(kind, message, purpose: purpose))
                heard = answer
                next = once.heard(result(answer))
            } catch {
                trouble = error
                next = once.lost(error)
            }
            guard stillOpen(mark) else { throw LockedMeanwhile() }
            if let heard { take(heard) }
            switch next {
            case .done:
                session.words.answered()
                guard let heard else { throw HomeLinkError.unreadable }
                return heard
            case .refused(let words):
                session.words.answered()
                throw HomeTrouble(words)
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

    static func extraWords(_ error: Error, during errand: HomeErrand) -> String {
        if HomeStepsCarrier.isUnknown(to: error) { return HomeLink.unknownWords }
        if HomeLinkRefusal.read(error)?.code == .notAllowed { return "Your home doesn't let this phone do this. Someone who looks after it can tick it for this phone in Home Assistant." }
        return homeWords(error, during: errand)
    }

    // MARK: What was asked aloud

    func setSpokenAtHome(_ on: Bool) async {
        guard !on || vault.isAnAdultsPhone else { return }
        update { $0.homeLink?.spoken.setOn(on) }
        homeExtras.spokenProblem = nil
        homeExtras.spokenStopped = false
        if on { await collectSpoken(asked: true) }
    }

    /// Drops what has had its time, at each unlock.
    func purgeSpokenAtHome(now: Date = Date()) {
        guard var spoken = vault.homeLink?.spoken else { return }
        let before = spoken
        spoken.purge(now: now)
        guard spoken != before else { return }
        update { $0.homeLink?.spoken = spoken }
    }

    /// Collects what was asked aloud since last time. The home deletes its copies once it is told they were got, so the
    /// vault is saved before each message, and nothing is said if that failed.
    func collectSpoken(asked: Bool = false) async {
        let session = homeExtras, mark = openMark
        guard state == .unlocked, vault.spokenAtHomeOn, !session.collecting, asked || !session.spokenStopped else { return }
        if !asked, let until = homeLinkActivity.quietUntil, Date() < until { return }
        session.collecting = true
        defer { session.collecting = false }
        do {
            // Forty come at a time. The count stops it ever going round for good.
            for _ in 0..<30 {
                saveNow()
                guard saveProblem == nil else {
                    session.spokenProblem = "Inglenook couldn't save on this device, so nothing more was collected."
                    return
                }
                guard let link = vault.homeLink else { return }
                let errand = link.spoken.next()
                let plain = try await askHome(.spoken, try errand.plain(), purpose: "Asked your home what was asked aloud", sources: [.homeLink])
                guard stillOpen(mark), vault.spokenAtHomeOn, vault.homeLink?.phone == link.phone else { return }
                guard var spoken = vault.homeLink?.spoken else { return }
                let more = try spoken.take(plain, to: errand, phone: link.phone, keys: link.keys, now: Date())
                update { $0.homeLink?.spoken = spoken }
                guard more else { break }
            }
            session.spokenProblem = nil
        } catch {
            guard stillOpen(mark), !Task.isCancelled else { return }
            let refusal = HomeLinkRefusal.read(error)?.code
            if refusal == .notAllowed || HomeStepsCarrier.isUnknown(to: error) {
                session.spokenStopped = true
                session.spokenProblem = Self.extraWords(error, during: .asking)
            } else if asked {
                session.spokenProblem = Self.extraWords(error, during: .asking)
            }
        }
    }
}

/// A drawing as the small PNG the home takes.
@MainActor
enum StickerPNG {
    static func of(_ drawing: StickerDrawing) -> Data? {
        for side in [HomeOwnSticker.side, 384, 256] {
            let renderer = ImageRenderer(content: StickerDrawingView(drawing: drawing).frame(width: 128, height: 128))
            renderer.scale = CGFloat(side) / 128
            guard let image = renderer.cgImage else { return nil }
            let data = NSMutableData()
            guard let file = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
            CGImageDestinationAddImage(file, image, nil)
            guard CGImageDestinationFinalize(file) else { return nil }
            if data.length <= HomeOwnSticker.mostBytes { return data as Data }
        }
        return nil
    }
}
