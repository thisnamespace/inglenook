import Foundation
import Testing
@testable import InglenookCore

/// Controlling the home from an adult's own linked phone (Michael's decision, 30 Dec 2026): what goes straight away,
/// what never does without a tap and Face ID, and what can't be asked for at all. The home is played here.
@Suite("Home control")
struct HomeControlTests {
    static let now = HomeLinkTests.now
    static let home = PretendHome.seaview(now: now)

    static func thing(_ id: String) throws -> HomeThing { try #require(home.thing(id)) }

    static func linked() throws -> (phone: HomeLinkState, home: PretendHome) {
        var (phone, home) = try HomeLinkTests.linked()
        phone.choose { $0 = HomeLinkChoices() }
        home.things = Self.home
        return (phone, home)
    }

    static func commands(_ text: String) -> [String] {
        guard case .commands(let commands) = HomeSpeech.read(text, in: home) else { return [] }
        return commands.map { [$0.thing, $0.act, $0.to].compactMap { $0 }.joined(separator: " ") }
    }

    static func said(_ text: String) -> String? {
        if case .say(let words) = HomeSpeech.read(text, in: home) { words } else { nil }
    }

    static func secure(_ text: String) -> String? {
        if case .secure(let command) = HomeSpeech.read(text, in: home) { command.words } else { nil }
    }

    static func automation(_ text: String) -> String? {
        if case .automation(let automation) = HomeSpeech.read(text, in: home) { automation.sentence(in: home) } else { nil }
    }

    // MARK: Words

    @Test(arguments: [
        ("Turn off the kitchen lights", ["l1 off", "l2 off"]), ("Can you turn the corner lamp on please?", ["l3 on"]),
        ("turn off the lights in the kitchen", ["l1 off", "l2 off"]), ("turn off all the lights", ["l1 off", "l2 off", "l3 off", "l4 off"]),
        ("Turn off the kitchen", ["l1 off", "l2 off"]),
        ("Dim the kitchen lights to 30%", ["l1 brightness 30", "l2 brightness 30"]), ("set the corner lamp to 60 per cent", ["l3 brightness 60"]),
        ("Turn the lounge lamp blue", ["l3 colour #0050ff"]), ("Make it 20 in the lounge", ["h1 temperature 20"]),
        ("Set the heating to 20.5 degrees", ["h1 temperature 20.5"]), ("set the lounge to 19", ["h1 temperature 19"]),
        ("Pause the music", ["m1 pause"]), ("play music in the lounge", ["m1 play"]), ("skip this song", ["m1 next"]),
        ("turn the volume up", ["m1 volume 40"]), ("set the volume to 15", ["m1 volume 15"]),
        ("Close the blinds", ["b1 close"]), ("open the lounge blind", ["b1 open"]), ("Start film night", ["s1 start"]), ("turn on film night", ["s1 start"]),
    ])
    func plainWordsAreRead(text: String, expected: [String]) {
        // A scene is known by its name alone, so the home is asked for its list only once it has been read before.
        if !text.lowercased().hasPrefix("start") { #expect(HomeSpeech.couldBe(text), "\(text)") }
        #expect(Self.commands(text) == expected, "\(text)")
    }

    @Test(arguments: ["What's on on Saturday?", "make it 6 in the morning", "Set an alarm for 7am", "set my alarm for 7", "remind me to lock the garage", "add milk",
                      "stop", "open the calendar", "play dead", "turn over a new leaf", "Dentist at 9 on Monday", "", "lights"])
    func anythingElseIsLeftAlone(text: String) {
        if !["make it", "Set an", "set my"].contains(where: text.hasPrefix) { #expect(!HomeSpeech.couldBe(text), "\(text)") }
        #expect(HomeSpeech.read(text, in: Self.home) == HomeSpeech.Reading.none, "\(text)")
    }

    @Test func whatIsMissingIsSaid() {
        #expect(Self.said("turn off the lights")?.contains("Say the room") == true)
        #expect(Self.said("make it 28 in the lounge") == "Lounge radiator can be set from 12 to 24 degrees.")
        #expect(Self.said("turn the kitchen lights blue")?.contains("can't do that") == true)
        #expect(Self.said("close the blinds in the kitchen")?.contains("nothing like that in the kitchen") == true)
        #expect(Self.said("open the front door")?.contains("Face ID") == true)
        #expect(Self.said("turn on the alarm") != nil)
    }

    /// Never by voice alone: words only ever make a card.
    @Test(arguments: [("Unlock the front door", "Unlock Front door"), ("lock the front door", "Lock Front door"), ("open the garage", "Open Garage door"),
                      ("Close the garage door", "Close Garage door"), ("turn off the alarm", "Turn off House alarm"),
                      ("set the alarm to away", "Set House alarm, with everyone out"), ("disarm the house alarm", "Turn off House alarm")])
    func locksAndTheAlarmOnlyMakeACard(text: String, expected: String) {
        #expect(Self.secure(text) == expected, "\(text)")
        let reading = HomeSpeech.read(text, in: Self.home)
        #expect(!reading.goesStraightAway)
        // The card has the exact thing's name on it.
        #expect(reading.card(in: Self.home)?.hasPrefix(expected) == true)
    }

    // MARK: Two groups, kept apart by their types

    @Test(arguments: ["k1", "g1", "a1"])
    func aLockIsNeverAnEverydayChange(id: String) throws {
        let thing = try Self.thing(id)
        for act in [HomeAct.on, .off, .open, .close, .stop, .start, .play, .position(50)] {
            #expect(throws: HomeRefusal.self) { try HomeCommand.make(act, for: thing) }
        }
        // Nor by writing one by hand, as from a file or a brain.
        for act in ["unlock", "open", "close", "disarm", "off"] {
            let forged = try JSONDecoder().decode(HomeCommand.self, from: Data(#"{"thing":"\#(id)","act":"\#(act)"}"#.utf8))
            #expect(forged.asked(in: Self.home) == nil)
            #expect(throws: HomeRefusal.self) { try HomeControlAsk.control([forged], in: Self.home) }
            #expect(throws: HomeRefusal.self) { try HomeAutomation.make(when: .sun("sunset"), do: [forged], in: Self.home) }
        }
    }

    @Test func onlyWhatTheHomeListedCanBeAskedFor() throws {
        let lamp = try Self.thing("l4")
        #expect(throws: HomeRefusal.self) { try HomeCommand.make(.brightness(50), for: lamp) }
        let elsewhere = HomeThing(id: "x9", name: "Shed light", kind: .light, at: Self.now, can: ["on"])
        let command = try HomeCommand.make(.on, for: elsewhere)
        #expect(throws: HomeRefusal.self) { try HomeControlAsk.control([command], in: Self.home) }
        let heater = try Self.thing("h1")
        #expect(try HomeCommand.make(.temperature(20.3), for: heater).to == "20.5")
        for degrees in [11.0, 24.5, 90, .nan, .infinity] { #expect(throws: HomeRefusal.self) { try HomeCommand.make(.temperature(degrees), for: heater) } }
        var noLimits = heater
        noLimits.limits = nil
        #expect(throws: HomeRefusal.self) { try HomeCommand.make(.temperature(20), for: noLimits) }
    }

    @Test func aCameraAndAThingInTheWrongPlaceAreNeverShown() throws {
        let text = #"""
        {"on":true,"rooms":[{"id":"hall","name":"Hall"},{"id":1}],"triggers":["time"],"things":[
        {"id":"c1","name":"Porch camera","kind":"camera","can":["on"]},
        {"id":"g1","name":"Garage door","kind":"blind","can":["open"]},
        {"id":"s1","name":"Unlock and lights on","kind":"scene","can":["start"]},
        {"id":"b1","name":"Patio door blind","kind":"blind","can":["open"]},
        {"id":"l1","name":"Garage light","kind":"light","can":["on"],"state":{"on":"odd"},"new":[1]},
        {"id":"l1","name":"Twice","kind":"light","can":["on"]}]}
        """#
        let home = try HomeLinkAnswer.read(HomeThings.self, from: Data(text.utf8))
        #expect(home.things.map(\.name) == ["Patio door blind", "Garage light"] && home.rooms.map(\.name) == ["Hall"])
        let off = try HomeLinkAnswer.read(HomeThings.self, from: Data(text.replacingOccurrences(of: #""on":true"#, with: #""on":false"#).utf8))
        #expect(off.things.isEmpty && HomeSpeech.read("turn on the garage light", in: off) == HomeSpeech.Reading.none)
    }

    @Test func aStateSaysHowOldItIs() throws {
        let radiator = try Self.thing("h1")
        #expect(radiator.stateWords == "18.5 degrees, set to 18" && radiator.age(now: Self.now) == "2 minutes ago")
        #expect(radiator.age(now: Self.now.addingTimeInterval(7_200)) == "2 hours ago")
        var gone = radiator
        gone.state.reachable = false
        #expect(gone.stateWords == "Not answering")
    }

    // MARK: Asking and being answered

    @Test func aLightGoesStraightAwayAndShowsWhatTheHomeSays() throws {
        var (phone, home) = try Self.linked()
        var seen = try HomeLinkAnswer.read(HomeThings.self, from: try HomeLinkTests.ask(.things, HomeControlAsk.things(), &phone, &home))
        #expect(seen == Self.home)
        guard case .commands(let commands) = HomeSpeech.read("turn off the kitchen lights", in: seen) else { Issue.record("Not read"); return }
        let answer = try HomeLinkAnswer.read(HomeControlAnswer.self, from: try HomeLinkTests.ask(.control, try HomeControlAsk.control(commands, in: seen), &phone, &home))
        #expect(seen.thing("l1")?.state.on == true)
        let outcome = seen.take(answer, to: commands)
        #expect(outcome == HomeOutcome(message: "Turned off Kitchen ceiling light and turned off Worktop lamp.", failed: false))
        #expect(seen.thing("l1")?.state.on == false && home.things.thing("l2")?.state.on == false)
    }

    @Test func aFailureIsNeverShownAsDone() throws {
        var (phone, home) = try Self.linked()
        home.broken = ["l2"]
        var seen = Self.home
        guard case .commands(let commands) = HomeSpeech.read("turn off the kitchen lights", in: seen) else { Issue.record("Not read"); return }
        let answer = try HomeLinkAnswer.read(HomeControlAnswer.self, from: try HomeLinkTests.ask(.control, try HomeControlAsk.control(commands, in: seen), &phone, &home))
        let outcome = seen.take(answer, to: commands)
        #expect(outcome.failed && outcome.message == "Turned off Kitchen ceiling light. Worktop lamp isn't answering, so nothing changed there.")
        #expect(seen.thing("l2")?.state.on == true)
        // An answer that leaves one out isn't a yes to it.
        let silent = try HomeLinkAnswer.read(HomeControlAnswer.self, from: Data(#"{"results":[]}"#.utf8))
        let nothing = seen.take(silent, to: commands)
        #expect(nothing.failed && !nothing.message.contains("Turned"))
    }

    /// No answer isn't a no: a message could be held back for up to 10 minutes and then let go.
    @Test func noAnswerIsNeverSaidToHaveFailed() {
        let lost: [any Error] = [HomeLinkTests.timedOut, HomeLinkError.cannotOpen, HomeLinkError.unreadable, HomeLinkError.mayHaveArrived,
                                 NSError(domain: NSURLErrorDomain, code: NSURLErrorNetworkConnectionLost),
                                 BrainError.provider(status: 502, message: "<html>Bad gateway</html>"),
                                 BrainError.provider(status: 429, message: #"{"error":"slow_down"}"#)]
        for error in lost {
            let light = HomeLink.words(for: error, during: .change), door = HomeLink.words(for: error, during: .secure("Front door"))
            #expect(light.contains("couldn't be confirmed") && light.contains("may still happen") && !light.contains("nothing was changed"), "\(error)")
            // The pass has run out by then, so a lock can't move later, but it may have already.
            #expect(door.contains("couldn't be confirmed") && door.contains("Check Front door") && !door.contains("may still happen"), "\(error)")
            #expect(!light.contains("tries again by itself") && !door.contains("nothing was changed"))
            // A pass changes nothing by itself.
            #expect(HomeLink.words(for: error, during: .pass).contains("nothing was changed"))
        }
        // Certain only when nothing went, or the home said no.
        for error in [HomeLinkTests.noConnection, NetworkGuardError.noHost] as [any Error] {
            #expect(HomeLink.words(for: error, during: .change) == "Your home couldn't be reached, so nothing was changed.")
        }
        let no = BrainError.provider(status: 403, message: #"{"error":"not_allowed"}"#)
        #expect(HomeLink.words(for: no, during: .change) == "Your home doesn't let this phone do that.")
    }

    /// A lock still turning after 8 seconds comes back as failed, with its last state. It is looked at again.
    @Test func aLockStillTurningIsLookedAtAgain() throws {
        var (phone, home) = try Self.linked()
        home.slow = ["k1"]
        let unlock = try HomeSecureCommand.make(.unlock, for: Self.thing("k1")), check = HomeOwnerCheck(passedFor: unlock, at: Self.now)
        let given = try HomeLinkTests.ask(.ready, try HomeControlAsk.ready(unlock, check: check, now: Self.now), &phone, &home)
        let pass = try HomeLinkAnswer.read(HomeControlAnswer.Pass.self, from: given).pass
        let then = Self.now.addingTimeInterval(8)
        let plain = try HomeLinkTests.ask(.secure, try HomeControlAsk.secure(unlock, check: check, pass: pass, now: then), &phone, &home, now: then)
        var seen = Self.home
        let outcome = seen.take(try HomeLinkAnswer.read(HomeControlAnswer.self, from: plain), to: unlock)
        #expect(outcome.failed && outcome.message == "Front door is still moving, checking again.")
        var watch = try #require(outcome.watch)
        #expect(watch.command == unlock)
        // Its last state is shown, as old as the home says it is.
        #expect(seen.thing("k1")?.state.secure == true && seen.thing("k1")?.at == HomeLink.stamp(then))

        // Not yet, then not in reach, then there.
        let still = try HomeLinkAnswer.read(HomeThings.self, from: try HomeLinkTests.ask(.things, HomeControlAsk.things(), &phone, &home, now: then))
        #expect(watch.look(still) == nil && watch.look(nil) == nil)
        home.things.heard("k1", HomeThingState(secure: false), at: HomeLink.stamp(then))
        let turned = try HomeLinkAnswer.read(HomeThings.self, from: try HomeLinkTests.ask(.things, HomeControlAsk.things(), &phone, &home, now: then))
        #expect(watch.look(turned) == HomeOutcome(message: "Front door is unlocked.", failed: false))
    }

    @Test(arguments: ["failed", "moving"])
    func aDoorOrAnAlarmNotThereYetIsLookedAtAgain(why: String) throws {
        for (id, act) in [("g1", HomeSecureAct.close), ("a1", .armAway), ("k1", .lock)] {
            let command = try HomeSecureCommand.make(act, for: Self.thing(id))
            let answer = try HomeLinkAnswer.read(HomeControlAnswer.self, from: Data(#"{"results":[{"thing":"\#(id)","ok":false,"why":"\#(why)"}]}"#.utf8))
            var seen = Self.home
            let outcome = seen.take(answer, to: command)
            #expect(outcome.watch?.command == command && outcome.message.contains("checking again"), "\(id)")
        }
        // Any other reason is an answer, and so is a yes.
        for other in [#""ok":false,"why":"jammed""#, #""ok":false,"why":"open""#, #""ok":false,"why":"expired""#, #""ok":false"#, #""ok":true"#] {
            let command = try HomeSecureCommand.make(.close, for: Self.thing("g1"))
            var seen = Self.home
            let outcome = seen.take(try HomeLinkAnswer.read(HomeControlAnswer.self, from: Data(#"{"results":[{"thing":"g1",\#(other)}]}"#.utf8)), to: command)
            #expect(outcome.watch == nil, "\(other)")
        }
    }

    /// It stops after a minute with what the home last said, and never says it is done.
    @Test func whatNeverGetsThereIsSaidAsItIs() throws {
        func end(_ act: HomeSecureAct, _ id: String, _ state: HomeThingState?) throws -> HomeOutcome? {
            var home = Self.home
            if let state { home.heard(id, state, at: HomeLink.stamp(Self.now)) }
            var watch = HomeWatch(try HomeSecureCommand.make(act, for: Self.thing(id)))
            for _ in 1..<HomeWatch.mostLooks {
                let early = watch.look(state == nil ? nil : home)
                #expect(early == nil)
            }
            return watch.look(state == nil ? nil : home)
        }
        #expect(HomeWatch.wait == 20 && HomeWatch.mostLooks == 3)
        #expect(try end(.close, "g1", HomeThingState(secure: false)) == HomeOutcome(message: "Your home still says Garage door is open. Check it before you try again.", failed: true))
        #expect(try end(.close, "g1", HomeThingState(secure: true, reachable: false))?.message == "Garage door isn't answering. Check it before you try again.")
        #expect(try end(.armAway, "a1", HomeThingState())?.message.hasPrefix("House alarm is still changing") == true)
        #expect(try end(.disarm, "a1", HomeThingState())?.failed == true)
        #expect(try end(.armAway, "a1", HomeThingState(mode: "home"))?.failed == true)
        #expect(try end(.lock, "k1", nil)?.message == "Your home couldn't say how Front door is now. Check it before you try again.")
    }

    // MARK: An alarm that is counting down or sounding

    @Test func anAlarmWithNoStateIsNeverOffAndCanBeTurnedOff() throws {
        let text = #"{"on":true,"things":[{"id":"a1","name":"House alarm","kind":"alarm","state":{},"can":["arm_home","arm_away","disarm"]}]}"#
        let home = try HomeLinkAnswer.read(HomeThings.self, from: Data(text.utf8))
        let alarm = try #require(home.thing("a1"))
        #expect(alarm.stateWords == "Changing, or not known" && !alarm.isKnown)
        #expect(alarm.secureActs == [.disarm])
        #expect(HomeSpeech.read("turn off the alarm", in: home).card(in: home)?.hasPrefix("Turn off House alarm") == true)
        // A mode this version doesn't know is no more off than one left out.
        var odd = alarm
        odd.state.mode = "triggered"
        #expect(odd.secureActs == [.disarm] && odd.stateWords == alarm.stateWords)
        let off = try Self.thing("a1"), door = try Self.thing("k1"), garage = try Self.thing("g1")
        #expect(off.secureActs == [.armHome, .armAway] && door.secureActs == [.unlock] && garage.secureActs == [.open])
    }

    // MARK: Not too often

    @Test func aFigureGoesTwiceASecondAtMostAndTheLastAlways() throws {
        var figures = HomeFigures()
        var sent: [(at: Double, figure: Double)] = []
        // Twenty in two seconds, each answered at once.
        for step in 0..<20 {
            let at = Double(step) / 10
            figures.ask(.brightness(step + 1), of: "l1")
            if case .send(let act) = figures.next(for: "l1", room: 0, now: Self.now.addingTimeInterval(at)) { sent.append((at, act.figure ?? 0)) }
            #expect(figures.wanted("l1") != nil)
        }
        #expect(sent.count == 4 && zip(sent, sent.dropFirst()).allSatisfy { $1.at - $0.at > 0.49 })
        // The finger has stopped. The last one still goes, once its turn comes.
        let stopped = Self.now.addingTimeInterval(1.9)
        guard case .wait(let seconds) = figures.next(for: "l1", room: 0, now: stopped) else { Issue.record("It didn't wait."); return }
        #expect(seconds > 0 && seconds <= HomeFigures.apart)
        #expect(figures.next(for: "l1", room: 0, now: stopped.addingTimeInterval(1)) == .send(.brightness(20)))
        #expect(figures.wanted("l1") == .brightness(20))
        #expect(figures.next(for: "l1", room: 0, now: stopped.addingTimeInterval(1)) == .nothing && figures.wanted("l1") == nil)

        // Another thing has a turn of its own, a full minute holds it, and a lock drops it.
        figures.ask(.temperature(20.5), of: "h1")
        #expect(figures.next(for: "h1", room: 7, now: stopped) == .wait(7))
        figures.clear()
        #expect(figures.wanted("h1") == nil && figures.next(for: "h1", room: 0, now: stopped) == .nothing)
        // Only a figure waits like this. "Off" goes by itself.
        figures.ask(.off, of: "l1")
        #expect(figures.wanted("l1") == nil)
    }

    @Test func theTotalStaysWellUnderWhatTheHomeTakes() {
        func most(_ kinds: [HomeLinkKind]) -> Int {
            var pace = HomePace(), count = 0
            // Asked for ten times a second for a minute.
            for tick in 0..<600 {
                let now = Self.now.addingTimeInterval(Double(tick) / 10)
                for kind in kinds where pace.wait(for: kind, now: now) == 0 {
                    pace.sent(at: now)
                    count += 1
                }
            }
            return count
        }
        #expect(most([.fridge, .changes, .steps]) == 40 && most([.control, .things]) == 60)
        // Even with each sent to both addresses at the end, there is room to spare.
        #expect(most(HomeLinkKind.allCases) == 90 && HomePace.homeTakes == 120)

        var pace = HomePace()
        for second in 0..<60 { pace.sent(at: Self.now.addingTimeInterval(Double(second) / 10)) }
        let full = Self.now.addingTimeInterval(6)
        // A light waits for the first to be a minute old. A lock needn't.
        #expect(abs(pace.wait(for: .control, now: full) - 54) < 0.001 && pace.wait(for: .ready, now: full) == 0 && pace.wait(for: .secure, now: full) == 0)
        #expect(pace.wait(for: .control, now: full.addingTimeInterval(54.05)) == 0)
        for kind in HomeLinkKind.allCases { #expect(HomePace.mayWait(kind) == [.fridge, .changes, .steps, .spoken, .logos].contains(kind)) }
        #expect(HomeLink.words(for: HomeLinkError.tooMany, during: .change).contains("nothing was changed"))
    }

    /// For these the home knows only that Home Assistant did it without an error.
    @Test func whatTheHomeCannotSeeIsSaidAsAsked() throws {
        var (phone, home) = try Self.linked()
        for (id, act, words) in [("m1", HomeAct.next, "Asked Lounge speaker for the next track."), ("b1", .stop, "Told Lounge blind to stop."),
                                 ("s1", .start, "Started Film night.")] {
            let command = try HomeCommand.make(act, for: Self.thing(id))
            let plain = try HomeLinkTests.ask(.control, try HomeControlAsk.control([command], in: Self.home), &phone, &home)
            var seen = Self.home
            let outcome = seen.take(try HomeLinkAnswer.read(HomeControlAnswer.self, from: plain), to: [command])
            #expect(outcome == HomeOutcome(message: words, failed: false))
        }
    }

    @Test func aBrainsChangeCanBePutBack() throws {
        func back(_ text: String) -> [String] {
            guard case .commands(let commands) = HomeSpeech.read(text, in: Self.home) else { return ["not read"] }
            return commands.compactMap { $0.undo(from: Self.home) }.map { [$0.act, $0.to].compactMap { $0 }.joined(separator: " ") }
        }
        #expect(back("turn off the kitchen lights") == ["brightness 80", "brightness 40"])
        #expect(back("turn on the corner lamp") == ["off"])
        #expect(back("make it 20 in the lounge") == ["temperature 18"])
        #expect(back("close the blinds") == ["position 100"])
        #expect(back("start film night").isEmpty)
    }

    // MARK: Locks, the garage and the alarm

    @Test(arguments: [("k1", HomeSecureAct.unlock), ("k1", .lock), ("g1", .open), ("g1", .close), ("a1", .disarm), ("a1", .armAway)])
    func eachNeedsACheckMadeForItMomentsAgo(id: String, act: HomeSecureAct) throws {
        let command = try HomeSecureCommand.make(act, for: Self.thing(id))
        let check = HomeOwnerCheck(passedFor: command, at: Self.now)
        #expect(throws: Never.self) { try HomeControlAsk.ready(command, check: check, now: Self.now.addingTimeInterval(14)) }
        #expect(throws: Never.self) { try HomeControlAsk.secure(command, check: check, pass: String(repeating: "p", count: 43), now: Self.now.addingTimeInterval(14)) }
        for late in [16.0, 3_600, -1] {
            #expect(throws: HomeRefusal.self) { try HomeControlAsk.ready(command, check: check, now: Self.now.addingTimeInterval(late)) }
            #expect(throws: HomeRefusal.self) { try HomeControlAsk.secure(command, check: check, pass: String(repeating: "p", count: 43), now: Self.now.addingTimeInterval(late)) }
        }
        // One Face ID isn't good for another door, or for the other way.
        let other = try HomeSecureCommand.make(id == "a1" ? .unlock : .disarm, for: Self.thing(id == "a1" ? "k1" : "a1"))
        #expect(throws: HomeRefusal.self) { try HomeControlAsk.secure(other, check: check, pass: String(repeating: "p", count: 43), now: Self.now) }
    }

    @Test func aPassWorksOnceForOneThingAndNotForLong() throws {
        var (phone, home) = try Self.linked()
        let unlock = try HomeSecureCommand.make(.unlock, for: Self.thing("k1")), open = try HomeSecureCommand.make(.open, for: Self.thing("g1"))
        var seen = Self.home
        func pass(at now: Date) throws -> String {
            let check = HomeOwnerCheck(passedFor: unlock, at: now)
            let plain = try HomeLinkTests.ask(.ready, try HomeControlAsk.ready(unlock, check: check, now: now), &phone, &home, now: now)
            return try HomeLinkAnswer.read(HomeControlAnswer.Pass.self, from: plain).pass
        }
        func go(_ command: HomeSecureCommand, _ pass: String, at now: Date) throws -> HomeOutcome {
            let asked = try HomeControlAsk.secure(command, check: HomeOwnerCheck(passedFor: command, at: now), pass: pass, now: now)
            let plain = try HomeLinkTests.ask(.secure, asked, &phone, &home, now: now)
            return seen.take(try HomeLinkAnswer.read(HomeControlAnswer.self, from: plain), to: command)
        }
        let first = try pass(at: Self.now)
        let done = try go(unlock, first, at: Self.now.addingTimeInterval(3))
        #expect(done == HomeOutcome(message: "Front door is unlocked.", failed: false) && home.things.thing("k1")?.state.secure == false)
        let again = try go(unlock, first, at: Self.now.addingTimeInterval(4))
        #expect(again.failed)
        // For another thing, which also uses it up.
        let second = try pass(at: Self.now.addingTimeInterval(10))
        let elsewhere = try go(open, second, at: Self.now.addingTimeInterval(11))
        #expect(elsewhere.failed && home.things.thing("g1")?.state.secure == true)
        // Held back on the way and let go later.
        let third = try pass(at: Self.now.addingTimeInterval(20))
        let late = try go(unlock, third, at: Self.now.addingTimeInterval(40))
        #expect(late.failed)
    }

    /// The home refuses a lock sent as an everyday change, whatever the phone did.
    @Test func theHomeHoldsTheLineToo() throws {
        var (phone, home) = try Self.linked()
        let plain = try HomeLinkTests.ask(.control, Data(#"{"do":[{"thing":"k1","act":"unlock"},{"thing":"a1","act":"off"}]}"#.utf8), &phone, &home)
        let answer = try HomeLinkAnswer.read(HomeControlAnswer.self, from: plain)
        #expect(answer.results.map(\.ok) == [false, false] && home.things.thing("k1")?.state.secure == true)
    }

    // MARK: Who may ask (rule 4)

    static func policy(_ approvals: [String: Approval] = [:]) -> AccessPolicy {
        var policy = AccessPolicy()
        policy.set(Grant(access: .readWrite, cloudVisibility: .full, approvals: approvals, cloudMayAct: true), for: .homeControl)
        return policy
    }

    static let everythingAllowed = policy([HomeTools.control: .allowAndTell, HomeTools.secure: .allowAndTell, HomeTools.automate: .allowAndTell])

    @Test func onlyTheOnDeviceBrainMayBeAllowedAndOnlyForEverydayThings() {
        let light = ProposedAction(tool: HomeTools.control, arguments: ["text": "turn off the kitchen lights"])
        #expect(ActionValidator.decide(light, policy: Self.policy(), from: .onDeviceBrain) == .needsConfirmation)
        #expect(ActionValidator.decide(light, policy: Self.everythingAllowed, from: .onDeviceBrain) == .runAndTell)
        #expect(ActionValidator.decide(light, policy: AccessPolicy(), from: .onDeviceBrain) == .denied("Control your home is not set to allow this"))
        // Even with "Cloud brains may too", which no screen offers here.
        for proposer in [Proposer.cloudBrain, .skill, .macApp, .family, .pastedAnswer] {
            #expect(ActionValidator.decide(light, policy: Self.everythingAllowed, from: proposer) == .needsConfirmation, "\(proposer)")
        }
        var fromMail = light, fromOthers = light
        fromMail.fromMail = true
        fromOthers.fromOthers = true
        #expect(ActionValidator.decide(fromMail, policy: Self.everythingAllowed, from: .onDeviceBrain) == .needsConfirmation)
        #expect(ActionValidator.decide(fromOthers, policy: Self.everythingAllowed, from: .onDeviceBrain) == .needsConfirmation)
    }

    @Test(arguments: [HomeTools.secure, HomeTools.automate])
    func aLockAndAnAutomationAlwaysWait(tool: String) throws {
        let descriptor = try #require(ToolDescriptor.descriptor(tool))
        #expect(descriptor.alwaysConfirm && !descriptor.mayRunWithoutAsking)
        for proposer in [Proposer.onDeviceBrain, .cloudBrain, .skill, .macApp, .family, .pastedAnswer] {
            #expect(ActionValidator.decide(ProposedAction(tool: tool, arguments: [:]), policy: Self.everythingAllowed, from: proposer) == .needsConfirmation)
        }
    }

    /// A brain that calls a lock a light is held to a lock's rules.
    @Test func aLockCannotPassAsALight() {
        func filed(_ text: String, as tool: String) -> ActionDecision {
            let action = ProposedAction(tool: tool, arguments: ["text": text]).filedForHome(HomeSpeech.read(text, in: Self.home))
            return ActionValidator.decide(action, policy: Self.everythingAllowed, from: .onDeviceBrain)
        }
        #expect(filed("unlock the front door", as: HomeTools.control) == .needsConfirmation)
        #expect(filed("turn off the alarm", as: HomeTools.control) == .needsConfirmation)
        #expect(filed("turn on the hall light at sunset", as: HomeTools.control) == .needsConfirmation)
        #expect(filed("turn off the kitchen lights", as: HomeTools.control) == .runAndTell)
    }

    @Test func noBrainIsToldWhatIsAtHome() {
        let manifest = ConnectorManifest.manifest(for: .homeControl)
        #expect(manifest.maxCloudVisibility == .none && manifest.ownKeyMaxCloudVisibility == .none && manifest.hosts.isEmpty && !manifest.isSwitchable)
        let told = PromptBuilder.system(policy: Self.everythingAllowed, people: [], now: Self.now, timeZone: HomeLinkTests.calendar.timeZone)
        #expect(told.contains(HomeTools.control))
        for thing in Self.home.things { #expect(!told.contains(thing.name), "\(thing.name)") }
        // And in a normal build no AI app is told the actions exist.
        #expect(!ToolDescriptor.offered.contains { HomeTools.all.contains($0.id) })
        #expect(ToolDescriptor.offered.count == ToolDescriptor.all.count - HomeTools.all.count)
    }

    // MARK: Automations

    @Test(arguments: [
        ("Turn on the hall light at sunset", "Every day at sunset: turn on Hall light."),
        ("every weekday at 7, turn on the hall light", "Every weekday at 07:00: turn on Hall light."),
        ("turn off all the lights at 11pm", "Every day at 23:00: turn off Kitchen ceiling light, turn off Worktop lamp, turn off Corner lamp and turn off Hall light."),
        ("close the blinds 30 minutes before sunset", "Every day, 30 minutes before sunset: close Lounge blind."),
        ("set the heating to 16 at 10 every evening", "Every day at 22:00: set Lounge radiator to 16 degrees."),
        ("turn on the hall light when I get home", "When the first person gets home: turn on Hall light."),
        ("turn off the kitchen lights when everyone leaves", "When the last person leaves: turn off Kitchen ceiling light and turn off Worktop lamp."),
        ("turn on the corner lamp at 6:30pm on monday and friday", "Every Monday and Friday at 18:30: turn on Corner lamp."),
    ])
    func aSentenceSaysExactlyWhatItWillDo(text: String, expected: String) {
        #expect(Self.automation(text) == expected, "\(text)")
        #expect(!HomeSpeech.read(text, in: Self.home).goesStraightAway)
    }

    @Test func noneMayHaveALockTheGarageOrTheAlarm() {
        for text in ["unlock the front door at 7am", "close the garage door at sunset", "turn off the alarm when I get home", "lock the front door every night at 10"] {
            #expect(Self.automation(text) == nil)
            #expect(Self.said(text)?.contains("can't go in an automation") == true, "\(text)")
        }
    }

    @Test func onlyWhatTheHomeOffersCanBeWaitedFor() throws {
        let light = try HomeCommand.make(.on, for: Self.thing("l4"))
        let fewer = HomeThings(rooms: Self.home.rooms, things: Self.home.things, triggers: ["time"])
        #expect(throws: HomeRefusal.self) { try HomeAutomation.make(when: .home("first_in"), do: [light], in: fewer) }
        #expect(throws: HomeRefusal.self) { try HomeAutomation.make(when: .sun("sunset"), do: [light], in: fewer) }
        for bad in [HomeTrigger(type: .time, at: "25:00"), HomeTrigger(type: .time, at: "{{ now() }}"), HomeTrigger(type: .sun, event: "noon"),
                    HomeTrigger(type: .sun, event: "sunset", offset: 500), HomeTrigger(type: .home, event: "anyone")] {
            #expect(throws: HomeRefusal.self) { try HomeAutomation.make(when: bad, do: [light], in: Self.home) }
        }
        #expect(throws: HomeRefusal.self) { try HomeAutomation.make(when: .sun("sunset"), do: [], in: Self.home) }
        #expect(throws: HomeRefusal.self) { try HomeAutomation.make(when: .sun("sunset"), do: Array(repeating: light, count: 11), in: Self.home) }
    }

    @Test func oneIsAddedPausedAndDeleted() throws {
        var (phone, home) = try Self.linked()
        guard case .automation(let automation) = HomeSpeech.read("turn on the hall light at sunset", in: Self.home) else { Issue.record("Not read"); return }
        func ask(_ plain: Data) throws -> [HomeAutomation] {
            try HomeLinkAnswer.read(HomeAutomations.self, from: try HomeLinkTests.ask(.automations, plain, &phone, &home)).automations
        }
        let added = try ask(try HomeControlAsk.add(automation, in: Self.home))
        #expect(added == [automation] && UUID(uuidString: automation.id) != nil)
        // Asked twice, as when an answer is lost, it is still one.
        let twice = try ask(try HomeControlAsk.add(automation, in: Self.home))
        #expect(twice.count == 1)
        let paused = try ask(try HomeControlAsk.pause(automation.id, true))
        #expect(paused.first?.paused == true)
        let gone = try ask(try HomeControlAsk.delete(automation.id))
        #expect(gone.isEmpty)
        let ideas = HomeAutomation.ideas(in: Self.home, besides: [])
        #expect(ideas.count == 3 && HomeAutomation.ideas(in: Self.home, besides: ideas).isEmpty)
    }

    // MARK: Whose phone

    @Test func itStartsOffAndIsNeverOnAChildsPhone() throws {
        var vault = Vault.fresh
        let robin = try vault.profiles.addProfile(named: "Robin")
        let percy = try vault.profiles.addProfile(named: "Percy", stage: .child)
        vault.profiles.owner = robin.id
        vault.setHomeLink(try Self.linked().phone)
        // Linking alone lets this phone control nothing.
        #expect(!vault.homeControlOn(shown: true) && vault.homeControlGuard(shown: true).allowedHosts.isEmpty)
        vault.policy.set(Grant(access: .readWrite), for: .homeControl)
        #expect(vault.homeControlOn(shown: true) && vault.homeControlGuard(shown: true).allowedHosts == ["homeassistant.local"])
        #expect(!vault.homeControlOn(shown: false) && vault.networkGuard.allowedHosts.isEmpty)
        let link = try #require(vault.homeLink)
        vault.homeLink = HomeLinkState(phone: link.phone, keys: link.keys, home: link.home, address: link.address, away: "http://100.64.0.10:8123",
                                       name: link.name, linkedAt: Self.now, counter: 1)
        #expect(vault.homeControlGuard(shown: true).allowedHosts == ["homeassistant.local", "100.64.0.10"])
        vault.profiles.owner = percy.id
        #expect(!vault.homeControlOn(shown: true) && vault.homeControlGuard(shown: true).allowedHosts.isEmpty)
        // Nobody marked as you isn't an adult either.
        vault.profiles.owner = nil
        #expect(!vault.homeControlOn(shown: true))
        vault.profiles.owner = robin.id
        vault.homeLink?.isRefused = true
        #expect(!vault.homeControlOn(shown: true))
        vault.forgetHomeLink()
        #expect(vault.policy.grant(for: .homeControl).access == .off)
    }
}
