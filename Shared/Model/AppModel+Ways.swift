import Foundation
import InglenookCore

/// How we get there (Michael, 30 Dec 2026): the family's own ways, what is wrong on the steps of them, and the answers
/// to "How are the trains?". Plain code on the vault (`WayBook`), and shown to no brain. A look-up sends a line's or a
/// bus's name to TfL, or two station codes to National Rail, each only while its source is on, and nothing else ever.
extension AppModel {
    func way(for event: FamilyEvent) -> Way? { vault.ways.way(for: event) }

    /// On, and with the key it needs.
    func wayOn(_ source: ConnectorID) -> Bool {
        source == .nationalRail ? vault.nationalRailOn && vault.ways.railKey != nil : vault.policy.allows(.read, on: source)
    }

    /// Apple Maps' time for an event, if it is for the way the family goes.
    func travelSeconds(for event: FamilyEvent) -> TimeInterval? {
        guard travelOn, let known = travelEstimates[event.id], known.eventStart == event.start,
              known.mode == way(for: event)?.mode ?? vault.travel.usualMode else { return nil }
        return known.seconds
    }

    /// What is wrong on the way to an event today, or nil.
    func wayTrouble(for event: FamilyEvent, now: Date = Date()) -> WayTrouble? {
        guard !vault.ways.ways.isEmpty, WayNews.isAhead(event, now: now, calendar: .current), let way = way(for: event) else { return nil }
        // What a source said goes from the screen when it is switched off.
        let known = wayDesk.known.filter { wayOn($0.key.source) }
        return WayNews.trouble(on: way, to: event.start, travelSeconds: travelSeconds(for: event), known: known, now: now)
    }

    /// "Leave by 08:20, 20 minutes sooner than usual. The Northern line has severe delays.", or either part alone.
    func leaveByLine(for event: FamilyEvent) -> String? {
        WayNews.line(leaveBy: leaveBy(for: event), trouble: wayTrouble(for: event), time: CheckInText.time)
    }

    /// How the family gets to each event that wants a travel time, where they have said.
    func wayModes(now: Date) -> [String: TravelMode] {
        guard !vault.ways.ways.isEmpty else { return [:] }
        var modes: [String: TravelMode] = [:]
        for event in events where LeaveByPlanner.wantsTravelTime(event, now: now) {
            if let way = way(for: event) { modes[event.id] = way.mode }
        }
        return modes
    }

    /// Minutes to leave sooner, by event.
    func waySooner(now: Date) -> [String: Int] {
        guard !wayDesk.known.isEmpty else { return [:] }
        var sooner: [String: Int] = [:]
        for event in events {
            if let extra = wayTrouble(for: event, now: now)?.extraMinutes, extra > 0 { sooner[event.id] = extra }
        }
        return sooner
    }

    /// Trouble on the way to what others may know of today: never an event that is Only me.
    private func troublesForOthers(now: Date) -> [(event: FamilyEvent, trouble: WayTrouble)] {
        eventsForOthers.filter { !vault.onlyMe.isPrivate($0) }.compactMap { event in
            wayTrouble(for: event, now: now).map { (event: event, trouble: $0) }
        }
    }

    /// For the morning said aloud.
    func wayMorning(now: Date) -> [String] { WayNews.morning(troublesForOthers(now: now)) }

    /// For the ways the person asked to be told about.
    func wayNudges(level: BriefingLevel, now: Date) -> [Nudge] {
        let told = troublesForOthers(now: now).filter { way(for: $0.event)?.tells == true }
        guard !told.isEmpty else { return [] }
        let seconds = Dictionary(told.compactMap { item in travelSeconds(for: item.event).map { (item.event.id, $0) } }, uniquingKeysWith: { first, _ in first })
        return WayNews.nudges(told, travelSeconds: seconds, level: level, now: now, calendar: .current)
    }

    // MARK: Keeping

    /// Keeps a way, then looks at it if someone goes that way today. iOS asks about notifications the first time one is wanted.
    func keepWay(_ way: Way) async {
        guard state == .unlocked else { return }
        let mark = openMark
        let wasTold = vault.ways.way(way.id)?.tells == true
        update { $0.ways.set(way) }
        if way.tells, !wasTold, !isUITest { wayDesk.notificationsRefused = !(await BriefingScheduler.requestPermission()) }
        guard stillOpen(mark) else { return }
        // On its own, so that "Kept" isn't held up by a slow answer.
        Task {
            await syncTravelTimes()
            await syncBriefing()
        }
    }

    func deleteWay(_ id: Way.ID) {
        update { $0.ways.remove(id) }
        Task { await syncBriefing() }
    }

    func deleteAllWays() {
        update { $0.ways.removeAll() }
        wayDesk.clear()
        Task { await syncBriefing() }
    }

    /// False when it isn't a key.
    func saveRailKey(_ text: String?) -> Bool {
        var book = vault.ways
        guard book.setRailKey(text) else { return false }
        update { $0.ways = book }
        wayDesk.clear()
        Task { await syncTravelTimes() }
        return true
    }

    /// What a drive's usual starts at: Apple Maps' time for the event if it has one, to the nearest five, or half an hour.
    func typicalDrive(to event: FamilyEvent?) -> Int {
        guard let event, let known = travelEstimates[event.id], known.mode == .driving else { return 30 }
        let minutes = Int((known.seconds / 300).rounded()) * 5
        return min(max(minutes, Way.usualRange.lowerBound), Way.usualRange.upperBound)
    }

    /// Whether a bus there is likely London's: by the place, or by home when the place doesn't say.
    func isInLondon(_ event: FamilyEvent?) -> Bool {
        if let destination = event.flatMap({ JourneyDestination(event: $0) }), destination.isInLondon { return true }
        if event?.place != nil { return false }
        if let home = vault.travel.home { return GreaterLondon.contains(home.point) }
        return GreaterLondon.mentioned(in: vault.profiles.homeArea)
    }

    // MARK: Looking

    /// Asks about the steps of today's ways that haven't been asked about lately, or about these. Only while unlocked:
    /// the ways and the key are in the vault. True when something is running differently from what was known.
    @discardableResult
    func lookAtWays(_ asked: [WayCheck]? = nil) async -> Bool {
        guard state == .unlocked else { return false }
        let checks = asked ?? WayNews.due(events: events, book: vault.ways, known: wayDesk.known, tried: wayDesk.tried, now: Date(), calendar: .current) { wayOn($0) }
        guard !checks.isEmpty else { return false }
        let mark = openMark, before = wayDesk.known.mapValues(\.words)
        await withTaskGroup(of: Void.self) { group in
            for check in checks.prefix(WayNews.mostChecks) {
                group.addTask { @MainActor [weak self] in
                    guard let self else { return }
                    await self.look(check)
                }
            }
        }
        return stillOpen(mark) && wayDesk.known.mapValues(\.words) != before
    }

    private func look(_ check: WayCheck) async {
        #if DEBUG
        // UI tests never reach TfL or National Rail.
        if isUITest {
            wayDesk.known[check] = WaysSeed.finding(check)
            return
        }
        #endif
        guard let request = WayStatus.request(for: check, railKey: vault.ways.railKey) else {
            wayDesk.problems[check] = WayWords.problem(WayStatus.Problem.noKey, for: check)
            return
        }
        let mark = openMark, networkGuard = vault.wayGuard(for: check), names = WayNews.names(for: check, in: vault.ways.ways)
        wayDesk.tried[check] = Date()
        do {
            let got = try await logged(EgressRecord(host: check.host, purpose: check.purpose, sources: [check.source], bytesSent: check.bytesSent)) {
                try await GuardedHTTP.fetch(request, networkGuard: networkGuard, atMost: WayStatus.mostBytes, within: WayStatus.longest)
            }
            // Locked while it answered: nothing of it stays in memory.
            guard stillOpen(mark) else { return }
            guard got.movedTo == nil, !got.wasCut else { throw WayStatus.Problem.unreadable }
            wayDesk.known[check] = try WayStatus.read(got.data, for: check, names: names, at: Date(), calendar: .current)
            wayDesk.problems[check] = nil
        } catch {
            guard stillOpen(mark) else { return }
            // Nothing went, as with no connection, so it may be asked as soon as it can be.
            if error is NetworkGuardError || HomeLink.neverLeft(error) { wayDesk.tried[check] = nil }
            wayDesk.problems[check] = WayWords.problem(error, for: check)
        }
    }

    // MARK: In the conversation

    /// Whether plain code answers this and keeps it here.
    func isAboutAWay(_ question: String) -> Bool {
        WayQuestion.read(question) != nil || WayReader.read(question, known: { vault.ways.knows($0, events: events) }) != nil
    }

    /// "We get to ballet on the 43 bus", "How are the trains?" and "Any problems getting to work?", with no brain. False
    /// for anything else, which goes on as usual.
    func answerWay(_ asked: String, exchange id: Exchange.ID, spoken: Bool, handedOver: Bool) async -> Bool {
        // The morning is said from how things are now, and not from when Inglenook was opened.
        if HeardPart.read(asked, name: vault.app.assistantName) == .morning {
            await lookAtWays()
            return false
        }
        func finish(_ words: String, _ turn: WayTurn = WayTurn()) -> Bool {
            answer(id, reply: words, web: nil, plainly: true)
            keepHere(id, ways: turn)
            if spoken || vault.readAnswersAloud { AnswerSpeaker.shared.speak(words, voice: vault.voice, plainly: true) }
            return true
        }
        let index = exchanges.firstIndex { $0.id == id } ?? 0
        let waiting = index > 0 ? exchanges[index - 1].ways?.waiting : nil
        if let question = WayQuestion.read(asked) {
            let mark = openMark
            guard let said = await wayAnswer(question) else { return false }
            guard stillOpen(mark) else { return true }
            return finish(said.words, said.turn)
        }
        if let told = WayReader.read(asked, known: { vault.ways.knows($0, events: events) }) {
            // A Shortcut, or something pasted, can hold anyone's words (rule 4).
            if handedOver { return finish(WayWords.handedOver) }
            if let problem = told.problem { return finish(problem) }
            guard let name = told.name else { return finish(WayWords.whichPlace, WayTurn(waiting: told.steps)) }
            return await keepSaid(told.steps, for: name, finish)
        }
        guard let waiting, !handedOver else { return false }
        if WebSearchIntent.answer(asked) == .no { return finish(WayWords.left) }
        guard let place = WayReader.place(answering: asked) else { return false }
        return await keepSaid(waiting, for: place, finish)
    }

    private func keepSaid(_ steps: [WayStep], for name: String, _ finish: @MainActor (String, WayTurn) -> Bool) async -> Bool {
        let before = vault.ways.way(named: name)
        let event = events.first { Way(name: name, steps: steps)?.leads(to: $0) == true }
        guard let way = Way(id: before?.id ?? UUID(), name: name, steps: steps, londonBuses: before?.londonBuses ?? isInLondon(event),
                            usualMinutes: before?.usualMinutes, tells: before?.tells ?? false) else { return false }
        let mark = openMark
        await keepWay(way)
        guard stillOpen(mark) else { return true }
        // Switching a source on is the person's own tap, in its own screen.
        let off = WayNews.checks(for: way).map(\.source).first { !wayOn($0) }
        let more = off.map { " Switch on \(ConnectorManifest.manifest(for: $0).name) and I can say when there's a problem." } ?? ""
        return finish(WayWords.kept(way) + more, WayTurn(way: way.id, off: off))
    }

    /// What to say to a question about the way. Nil for one to pass on.
    private func wayAnswer(_ question: WayQuestion) async -> (words: String, turn: WayTurn)? {
        let now = Date(), book = vault.ways
        var ways: [Way] = [], checks: [WayCheck] = []
        switch question {
        case .howTo(let place):
            guard let way = book.way(named: place) else { return nil }
            return (WayWords.howTo(way), WayTurn(way: way.id))
        case .way(let place):
            guard let way = book.way(named: place) else { return (book.ways.isEmpty ? WayWords.nothingKnown : WayWords.notKept, WayTurn()) }
            ways = [way]
        case .all:
            guard !book.ways.isEmpty else { return (WayWords.nothingKnown, WayTurn()) }
            for event in events where WayNews.isAhead(event, now: now, calendar: .current) {
                if let way = book.way(for: event), !ways.contains(where: { $0.id == way.id }) { ways.append(way) }
            }
            if ways.isEmpty { ways = book.ways }
        case .line(let line): checks = [.line(line)]
        case .bus(let route): checks = [.bus(route)]
        }
        for check in ways.flatMap({ WayNews.checks(for: $0) }) where !checks.contains(check) { checks.append(check) }
        checks = Array(checks.prefix(WayNews.mostChecks))

        let on = checks.filter { wayOn($0.source) }
        let off = checks.map(\.source).first { !wayOn($0) }
        let mark = openMark
        await lookAtWays(on.filter { check in wayDesk.known[check].map { now.timeIntervalSince($0.at) >= WayNews.goodFor } ?? true })
        guard stillOpen(mark) else { return ("", WayTurn()) }

        var problems = on.filter { wayDesk.known[$0] == nil }.compactMap { wayDesk.problems[$0] }
        if let off { problems.append(WayWords.off(off, needsKey: off == .nationalRail && vault.nationalRailOn)) }
        let drives = ways.filter(\.isDrive).compactMap { way -> String? in
            let event = events.first { WayNews.isAhead($0, now: now, calendar: .current) && way.leads(to: $0) }
            return WayNews.drive(way, travelSeconds: event.flatMap { travelSeconds(for: $0) })
        }
        let found = on.compactMap { wayDesk.known[$0] }
        var words = WayWords.report(found, drives: drives, problems: problems)
        if words.isEmpty, let way = ways.first { words = "There's nothing I can check on the way to \(way.name). \(WayWords.howTo(way))" }
        // One way, and someone goes today: when to leave, as it is now.
        if ways.count == 1, let way = ways.first,
           let event = events.first(where: { WayNews.isAhead($0, now: now, calendar: .current) && way.leads(to: $0) }), let leave = leaveBy(for: event) {
            words += " " + LeaveByPlanner.label(leave, calendar: .current) + "."
        }
        var asked: [ConnectorID] = []
        for source in found.map(\.check.source) where !asked.contains(source) { asked.append(source) }
        return (words, WayTurn(way: ways.count == 1 ? ways.first?.id : nil, off: off, asked: asked))
    }
}

/// How things are running, and why a look-up gave nothing. In memory only, and gone at a lock (rule 6).
@MainActor
@Observable
final class WayDesk {
    var known: [WayCheck: WayFinding] = [:]
    var problems: [WayCheck: String] = [:]
    /// When each was last asked about, whatever came of it.
    @ObservationIgnored var tried: [WayCheck: Date] = [:]
    /// iOS was asked and won't show Inglenook's notifications.
    var notificationsRefused = false

    func clear() {
        known = [:]
        problems = [:]
        tried = [:]
    }
}

/// What a turn about a way asked, and what goes under it. In memory only.
struct WayTurn: Equatable {
    /// Steps told with no place, until the next turn says which.
    var waiting: [WayStep]?
    var way: Way.ID?
    /// A source that is off, or has no key, with its screen a tap away.
    var off: ConnectorID?
    /// Who was asked, for their credit and for what was sent.
    var asked: [ConnectorID] = []

    var sentTo: String { asked.flatMap { ConnectorManifest.manifest(for: $0).hosts }.joined(separator: ", ") }
    var hasRows: Bool { way != nil || off != nil || !asked.isEmpty }
}

#if DEBUG
/// "-InglenookSeedWays" beside "-InglenookSeedBoard": both sources on, an invented home, and four ways. The Northern line
/// has severe delays on the way to Sam's dentist, and the drive to choir practice is slow. Nothing is asked of TfL,
/// National Rail or Apple Maps. "-InglenookOpenSettings" opens `ways`, the list, `way`, the first one, and `newway`.
enum WaysSeed {
    static let isOn = BoardSeed.isOn && ProcessInfo.processInfo.arguments.contains("-InglenookSeedWays")

    static func vault(_ fresh: Vault) -> Vault {
        var vault = fresh
        vault.policy.set(Grant(access: .read), for: .tflStatus)
        vault.policy.set(Grant(access: .read), for: .nationalRail)
        vault.policy.set(Grant(access: .read), for: .travel)
        vault.travel.start = .home
        if let point = GeoPoint(latitude: 51.5034, longitude: -0.1276) { vault.travel.home = SavedPlace(name: "1 Sample Street", point: point) }
        vault.ways.setRailKey("seed")
        var ways: [Way?] = [
            Way(name: "High Street", steps: [.line(.northern, to: "Old Street"), .walk()], londonBuses: true, tells: true),
            Way(name: "Choir", steps: [.drive()], usualMinutes: 8)
        ]
        if let bus = WayStep.bus("43") { ways.append(Way(name: "School", steps: [bus, .walk()], londonBuses: true)) }
        if let leeds = RailStations.find("Leeds"), let york = RailStations.find("York") {
            ways.append(Way(name: "Work", steps: [.train(from: leeds, to: york), .walk()]))
        }
        for way in ways.compactMap({ $0 }) { vault.ways.set(way) }
        return vault
    }

    static func finding(_ check: WayCheck) -> WayFinding {
        switch check {
        case .line(.northern):
            WayFinding(check: check, state: .severe, words: "The Northern line has severe delays.", extraMinutes: 20,
                       theirs: "Severe delays while we fix a signal at Sampleton Park. Tickets are accepted on local buses.", at: Date())
        case .line(let line): WayFinding(check: check, state: .good, words: "The \(line.label) has a good service.", at: Date())
        case .bus(let route): WayFinding(check: check, state: .good, words: "The \(route) bus has a good service.", at: Date())
        case .trains:
            WayFinding(check: check, state: .minor, words: "Trains from Leeds to York are running up to 12 minutes late.", extraMinutes: 12,
                       theirs: "This train has been delayed by a late running train in front of this one", at: Date())
        }
    }
}
#endif
