import Foundation
import Testing
@testable import InglenookCore

/// Nothing is asked twice: what Inglenook knows it shows, to correct. The app can't be built here, so its half is read from
/// the source, as `OutsideClearingSourceTests` does.
@Suite("Asked once")
struct AsksOnceTests {
    private static func policy(on: [ConnectorID] = []) -> AccessPolicy {
        var policy = AccessPolicy()
        for id in on { policy.set(Grant(access: .read), for: id) }
        return policy
    }

    private static func source(_ path: String) throws -> String { try OutsideClearingSourceTests.source(path) }

    // MARK: One run of prompts

    /// Whatever is ticked, Apple Health and where this device is are each asked about once at most.
    @Test func anySetOfTicksMakesOneHealthRequestAndOneLocationPrompt() {
        let kinds: [Set<ConnectorID>] = [[], [.calendar], Set(ConnectionRun.healthKinds), [.healthSteps, .weather, .travel], Set(ConnectionRun.placeKinds),
                                         Set(ConnectionRun.offered), [.healthWeight, .capture, .daysOut, .health]]
        for ticked in kinds {
            for knowsHome in [true, false] {
                let run = ConnectionRun(ticked: ticked, knowsHome: knowsHome)
                let health = run.steps.filter { if case .health = $0 { true } else { false } }
                let places = run.steps.filter { if case .location = $0 { true } else { false } }
                #expect(health.count <= 1 && places.count <= 1)
                // Every tick is in one step and no other, and nothing is there that wasn't ticked (rules 1 and 3).
                #expect(run.sources.count == ticked.count && Set(run.sources) == ticked)
                if let asked = health.first { #expect(Set(asked.sources) == ticked.intersection(ConnectionRun.healthKinds)) }
            }
        }
    }

    @Test func theOrderIsTheListsAndEachStepSaysWhatItIs() {
        let run = ConnectionRun(ticked: [.weather, .healthSteps, .calendar, .health, .reminders, .travel])
        #expect(run.steps == [.source(.calendar), .source(.reminders), .health([.healthSteps, .health]), .location([.weather, .travel])])
        #expect(run.steps.map(\.title) == ["Calendars", "Reminders", "Apple Health", "Weather and Travel times"])
        #expect(ConnectionRun.button(5) == "Switch on 5")
        // Apple Health is one row to tick, however many of its kinds are.
        #expect(ConnectionRun.rows(ticked: []) == 0 && ConnectionRun.rows(ticked: Set(ConnectionRun.healthKinds)) == 1)
        #expect(ConnectionRun.rows(ticked: [.calendar, .photos, .healthSteps, .health]) == 3)
    }

    /// A home already said is not asked for again, unless journeys start from where this device is.
    @Test func whereYouAreIsAskedOnlyWhenItIsNeeded() {
        #expect(ConnectionRun(ticked: [.weather, .daysOut], knowsHome: true).steps == [.source(.weather), .source(.daysOut)])
        #expect(ConnectionRun(ticked: [.travel], knowsHome: true, startsFromHere: false).steps == [.source(.travel)])
        #expect(ConnectionRun(ticked: [.travel], knowsHome: true, startsFromHere: true).steps == [.location([.travel])])
    }

    /// The one switch adds to calendars and reminders alone, and nothing goes above what a source allows or what was chosen.
    @Test func aLevelNeverGoesHigherThanWasChosen() {
        let all = Set(ConnectionRun.offered)
        let looking = ConnectionRun(ticked: all), adding = ConnectionRun(ticked: all, addsToo: true)
        for id in ConnectionRun.offered {
            #expect(looking.access(for: id) == .read)
            #expect(adding.access(for: id) == (id == .calendar || id == .reminders ? .readWrite : .read))
            #expect(adding.access(for: id) <= ConnectorManifest.manifest(for: id).maxAccess)
            // Switching a source on shows it to no brain off the device.
            #expect(adding.grant(for: id, from: AccessPolicy()).cloudVisibility == .none)
        }
        // One on already is left exactly as it is.
        #expect(ConnectionRun(ticked: [.calendar, .photos], addsToo: true, policy: Self.policy(on: [.calendar])).sources == [.photos])
    }

    @Test func whatNeedsOneMoreThingIsHeldBack() {
        let run = ConnectionRun(ticked: [.calendar, .gmail, .nationalRail, .webSearch])
        #expect(run.sources == [.calendar])
        #expect(Set(run.heldBack) == [.gmail, .nationalRail, .webSearch])
        let needs = Set(ConnectionNeed.allCases.flatMap(\.sources))
        #expect(needs.isDisjoint(with: ConnectionRun.offered))
        #expect(ConnectionNeed.left(Self.policy(on: [.gmail])).map(\.rawValue) == ["nationalRail", "homeAssistant", "claude"])
    }

    @Test func onePageSaysHowItWent() {
        var outcome = ConnectionOutcome()
        outcome.add(.calendar, isOn: true)
        outcome.add(.healthSteps, isOn: true)
        outcome.add(.photos, isOn: false)
        outcome.add(.health, isOn: false, problem: "Say which one is you.")
        outcome.add(.healthWeight, isOn: false, problem: "Say which one is you.")
        #expect(outcome.onLine == "On: Calendars and Apple Health (steps).")
        #expect(outcome.refusedLine(device: "iPhone") == "Not on: Photos, because this iPhone said no.")
        #expect(outcome.problems.count == 1)
        #expect(ConnectionOutcome().onLine == nil && ConnectionOutcome().refusedLine(device: "iPad") == nil)
        #expect(ConnectionOutcome().unansweredLine == nil)
    }

    /// The name on the tick, wherever how it went is said.
    @Test func appleHealthIsNamedWithItsKinds() {
        let rows = ConnectionRun.named([.calendar, .healthWeight, .healthSteps, .photos])
        #expect(rows.map(\.title) == ["Calendars", "Apple Health", "Photos"])
        #expect(rows.map(\.kinds) == [nil, "Steps and weight", nil])
        #expect(rows.flatMap(\.sources) == [.calendar, .healthSteps, .healthWeight, .photos])
        for id in ConnectionRun.healthKinds {
            let row = ConnectionRun.named([id])
            #expect(row.count == 1 && row.first?.title == ConnectionRun.healthName && row.first?.kinds == ConnectionRun.name(of: id), "\(id)")
        }
        #expect(ConnectionRun.named([]).isEmpty)
    }

    /// What the page says is what is so: a late yes is on, and one switched off since isn't.
    @Test func howItWentIsAsThingsStand() {
        var outcome = ConnectionOutcome()
        outcome.add(.calendar, isOn: true)
        outcome.add(.photos, isOn: false)
        outcome.addUnanswered([.reminders])
        outcome.add(.health, isOn: false, problem: "Say which one is you.")
        #expect(outcome.unansweredLine == "Not on: Reminders, because iOS's question wasn't answered.")
        #expect(outcome.notByChoice == [.photos, .reminders, .health])
        #expect(outcome.said == [.calendar, .photos, .reminders, .health])

        let same = outcome.now(Self.policy(on: [.calendar]))
        #expect(same == outcome)
        let late = outcome.now(Self.policy(on: [.calendar, .reminders, .health]))
        #expect(late.onLine == "On: Calendars, Reminders and Apple Health (nutrition).")
        #expect(late.unansweredLine == nil && late.problems.isEmpty && late.refused == [.photos])
        // Said to be off by its own row, and by nothing here.
        let off = outcome.now(Self.policy())
        #expect(off.onLine == nil && !off.said.contains(.calendar))
    }

    @Test func aStepIsAddedToThoseBeforeIt() {
        var outcome = ConnectionOutcome(), step = ConnectionOutcome()
        outcome.add(.calendar, isOn: true)
        step.add(.healthSteps, isOn: false, problem: "Say which one is you.")
        step.add(.healthWeight, isOn: false, problem: "Say which one is you.")
        outcome.add(step)
        outcome.add(step)
        #expect(outcome.on == [.calendar] && outcome.problems.count == 1 && outcome.failed.contains(.healthWeight))
    }

    // MARK: One nobody answers

    /// How many seconds a step waits, in front all along.
    private static func waits(for step: ConnectionRun.Step) -> Int {
        var wait = ConnectionWait(for: step)
        for second in 1...600 {
            let isOver = wait.isOver(after: 1, isInFront: true)
            if isOver { return second }
        }
        return 600
    }

    @Test func theRunGoesOnWithoutAnAnswer() {
        #expect(Self.waits(for: .source(.reminders)) == 30)
        #expect(Self.waits(for: .location([.weather])) == 30)
        // Its sheet is long, and Inglenook stays in front under it.
        #expect(Self.waits(for: .health([.healthSteps])) == 90)
    }

    /// A prompt may be read for as long as anyone likes. Once it has gone, an answer comes at once or not at all.
    @Test func aPromptOnTheScreenIsNeverHurried() {
        var wait = ConnectionWait(for: .source(.reminders))
        for _ in 1...600 {
            let isOver = wait.isOver(after: 1, isInFront: false)
            #expect(!isOver)
        }
        let first = wait.isOver(after: 2, isInFront: true)
        // Another prompt, or a look at something else: the wait after it starts again.
        let away = wait.isOver(after: 5, isInFront: false)
        let back = wait.isOver(after: 2, isInFront: true), last = wait.isOver(after: 1, isInFront: true)
        #expect(!first && !away && !back && last)

        var health = ConnectionWait(for: .health([.healthSteps]))
        _ = health.isOver(after: 1, isInFront: false)
        let reading = health.isOver(after: 60, isInFront: true)
        #expect(!reading)
    }

    /// Each is saved as it is answered, and everything is read again once, at the end.
    @Test func theAppSavesEachAndReadsEverythingOnce() throws {
        let run = try #require(OutsideClearingSourceTests.body(of: "func switchOn(", in: Self.source("Shared/Model/AppModel+Connections.swift")))
        #expect(run.components(separatedBy: "await refresh()").count == 2)
        // One step at a time, each on its own so that one nobody answers doesn't hold up the next.
        let step = try #require(OutsideClearingSourceTests.body(of: "func ask(", in: Self.source("Shared/Model/AppModel+Connections.swift")))
        #expect(run.contains("await ask(step, in: run)") && run.contains("ConnectionWait(for: step)") && !step.contains("refresh()"))
        #expect(step.contains("await saveGrant(") && !step.contains("setGrant(") && !run.contains("setGrant("))
        let save = try #require(OutsideClearingSourceTests.body(of: "func saveGrant(", in: Self.source(OutsideClearingSourceTests.model)))
        #expect(!save.contains("refresh()"))
        #expect(step.components(separatedBy: "openMovement(").count == 2 && step.components(separatedBy: "locationFinder.allow()").count == 2)
    }

    // MARK: An answer stays given

    @Test func notNowIsntAskedAboutAgain() throws {
        var use = WhatIUse()
        use.begin()
        use.tick(.remembering, true)
        use.tick(.days, true)
        use.confirm()
        use.answered(list: use.toList(Self.policy()))
        // Going back, going on, finishing, a lock and opening it again: none of them forgets.
        use.goBack()
        use.confirm()
        #expect(use.page(Self.policy()) == .done)
        use.finish()
        use = try JSONDecoder().decode(WhatIUse.self, from: JSONEncoder().encode(use))
        use.begin()
        use.tick(.money, true)
        use.confirm()
        #expect(use.page(Self.policy()) == .done && use.toAsk(Self.policy()).isEmpty)
        // It is said in a line instead.
        #expect(use.leftOff(Self.policy()) == [.calendar, .reminders])
        #expect(use.listings.contains { $0.hasPrefix("Asked about, and not asked again: Calendars") })
    }

    @Test func addingSomethingInWordsAsksOnlyWhatNobodyHasAnswered() {
        var use = WhatIUse([.days])
        use.add(.daysOut)
        use.askWhatIsNeeded(Self.policy(on: [.calendar]))
        #expect(use.toList(Self.policy(on: [.calendar])) == [.daysOut])
        use.answered(list: [.daysOut])
        use.finish()
        use.askWhatIsNeeded(Self.policy(on: [.calendar]))
        #expect(use.stage == nil)
    }

    // MARK: People

    @Test func aNameOnACalendarIsNeverAskedForAgain() throws {
        var vault = Vault.fresh
        vault.personTags = ["a": "Ella", "b": "Sam"]
        // The set-up's last page and the pickers read `everyone`, which has them already.
        #expect(vault.everyone == ["Ella", "Sam"])
        let view = try Self.source("Shared/Views/WhatIUseView.swift")
        #expect(view.contains("model.vault.everyone") && !view.contains("ownerChoices.isEmpty"))
        for path in ["StarsViews.swift", "CheckInViews.swift"] {
            #expect(try Self.source("Shared/Views/\(path)").contains("model.vault.everyone"), "\(path)")
        }
        // Whose a calendar is is chosen, never typed beside it.
        let people = try Self.source("Shared/Views/PeopleView.swift")
        #expect(people.contains("Picker(\"Whose it is\"") && !people.contains("Who is \\(calendar.title) for?"))
        // Nobody is sent to another screen to say which one they are.
        for file in try RepositoryRulesTests.swiftFiles(in: ["Shared", "Sources"]) {
            #expect(!file.source.contains("Say which profile is you in Settings") && !file.source.contains("Say whose phone this is in Settings"), "\(file.path)")
        }
    }

    @Test func familyOffersTheChildrenInPeople() throws {
        let view = try Self.source("Shared/Views/FamilyView.swift"), app = try Self.source("Shared/Model/AppModel+Family.swift")
        #expect(app.contains("FamilyMatch.childrenToOffer(") && view.contains("model.familyChildrenToOffer"))
        // "Me" is never taken for a name.
        #expect(!view.contains("ownerProfile?.name"))
    }

    /// The guide has gone, and the set-up is the only one.
    @Test func thereIsOneSetUp() throws {
        let files = try RepositoryRulesTests.swiftFiles(in: ["Shared"])
        #expect(files.allSatisfy { !$0.source.contains("OnboardingView") })
        #expect(files.filter { $0.source.contains("struct WhatIUseView") }.count == 1)
    }

    /// A row that can only say "planned for a later version" is a dead end, so a build without families has none.
    @Test func whatThisBuildHasntGotHasNoRowInConnections() throws {
        let settings = try Self.source("Shared/Views/SettingsView.swift")
        #expect(settings.contains("case .family: MultiDevice.allows(.family, switchedOn: true)"))
        #expect(!MultiDevice.inThisBuild && !HomeLink.inThisBuild)
    }
}
