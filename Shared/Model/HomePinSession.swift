import Foundation
import InglenookCore
import Observation

/// One picture on its way to the screens at home. In memory only, while its sheet is open and Inglenook is unlocked:
/// `clear` drops every copy once it is up, on Cancel and at a lock. The original is never held here. It is drawn again
/// first (`HomePinOnDevice`).
@MainActor
@Observable
final class HomePinSession {
    static let shared = HomePinSession()

    /// The picture drawn again, larger than what may go, to crop from.
    private(set) var whole: HomePinOnDevice.Drawn?
    /// What would go: small, and only pixels.
    private(set) var picture: HomePinPicture?
    /// `picture`, opened from those very bytes, so what is on the screen is what would go.
    private(set) var shown: HomePinOnDevice.Drawn?
    private(set) var findings: HomePinFindings?
    /// Events and things to bring read off it, each waiting for a tap.
    var drafts: [CaptureDraft] = []
    /// The home has said it is up.
    private(set) var isUp = false
    private(set) var isLooking = false
    private(set) var note: String?
    /// The name it goes by at home, made once for each picture.
    private(set) var draft = UUID()

    var title = ""
    /// Whether it comes down by itself, and after which day. The day read off it is offered until the person says otherwise.
    private(set) var comesDown = false
    private(set) var lastDay = Date()
    /// The screens chosen. Nil until one is tapped.
    var screens: Set<String>?
    /// The words it was asked for in, such as "pin this to the kitchen", to start with the screen they name.
    var askedFor: String?

    @ObservationIgnored private var dayIsChosen = false
    /// Goes up with each new picture and each `clear`, so work that was waiting can tell its picture has gone.
    @ObservationIgnored private(set) var turn = 0
    @ObservationIgnored private var work: Task<Void, Never>?

    var hasStarted: Bool { whole != nil || isUp }

    var warnings: [HomePinWarning] {
        guard let picture, !isLooking else { return [] }
        return HomePinCheck.warnings(findings, for: picture)
    }

    var until: String? { comesDown ? MealDay.stamp(lastDay, calendar: .current) : nil }

    func clear() {
        work?.cancel()
        work = nil
        turn += 1
        whole = nil
        picture = nil
        shown = nil
        findings = nil
        drafts = []
        isUp = false
        isLooking = false
        note = nil
        draft = UUID()
        title = ""
        comesDown = false
        lastDay = Date()
        dayIsChosen = false
        screens = nil
        askedFor = nil
    }

    /// The sheet over Capture closed. One that isn't up can still be pinned from there while Capture is open.
    func putAway() {
        let kept = isUp ? nil : whole
        clear()
        whole = kept
    }

    /// The person's own choice of when it comes down, which nothing read off the picture changes after.
    func choose(comesDown: Bool) {
        self.comesDown = comesDown
        dayIsChosen = true
    }

    func choose(lastDay: Date) {
        self.lastDay = lastDay
        dayIsChosen = true
    }

    func isCurrent(_ turn: Int) -> Bool { turn == self.turn }

    /// A new picture, or the same one turned or straightened.
    func hold(_ drawn: HomePinOnDevice.Drawn) {
        whole = drawn
        note = nil
    }

    /// Runs one piece of work on the picture, which `clear` or the next one stops part-way.
    func run(_ job: @escaping @MainActor (Int) async -> Void) {
        work?.cancel()
        turn += 1
        let mine = turn
        isLooking = true
        note = nil
        work = Task { [weak self] in
            await job(mine)
            guard let self, self.isCurrent(mine) else { return }
            self.isLooking = false
        }
    }

    /// Whatever was found in the one before doesn't count for this one.
    func look(at picture: HomePinPicture, shown: HomePinOnDevice.Drawn) {
        self.picture = picture
        self.shown = shown
        findings = nil
    }

    /// - Parameter day: the last day anything on it is about.
    func found(_ findings: HomePinFindings, drafts: [CaptureDraft], day: Date?) {
        guard let picture, findings.picture == picture.id else { return }
        self.findings = findings
        self.drafts = drafts
        guard !dayIsChosen else { return }
        comesDown = day != nil
        lastDay = day ?? Date()
    }

    /// It is up at home, so this phone lets every copy go. What was read off it stays until the sheet closes.
    func wentUp() {
        whole = nil
        picture = nil
        shown = nil
        findings = nil
        isUp = true
    }

    func say(_ words: String?) { note = words }
}
