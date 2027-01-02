import Foundation
import InglenookCore
#if os(iOS)
import UIKit
#else
import AppKit
#endif

// Several sources switched on together (Michael, 30 Dec 2026). What is asked and in what order is `ConnectionRun`, in
// InglenookCore. Each tick was the person's own yes, iOS still asks for each, and nothing is switched on that wasn't
// ticked (rules 1 and 3).

/// A run part-way, and how the last one went. Sources only, in memory, and gone at a lock.
struct ConnectingDesk: Equatable {
    /// "2 of 5: Reminders", while iOS asks.
    struct Progress: Equatable {
        var number: Int
        var count: Int
        var title: String
        var line: String { "\(number) of \(count): \(title)" }
    }

    var progress: Progress?
    var outcome: ConnectionOutcome?
}

/// The answer to one step, once it has come.
@MainActor private final class StepAsked {
    var came: ConnectionOutcome?
}

extension AppModel {
    /// What the list offers on this device: every source it holds that is still off. Apple Health is for an adult's own
    /// iPhone or iPad.
    var offeredConnections: [ConnectorID] {
        let hasHealth = (HealthNutritionStore.isAvailable || isUITest) && vault.profiles.ownerProfile?.stage != .child
        return ConnectionRun.offered.filter { id in
            vault.policy.grant(for: id).access == .off && (hasHealth || !ConnectionRun.healthKinds.contains(id))
        }
    }

    /// The AI parts a group may switch on with the rest, once their page has been read: those with a key, on a grown-up's
    /// device. Not in the first run, which has no key yet.
    var offeredAIParts: [ConnectorID] {
        guard isGrownUpsDevice else { return [] }
        return AIPart.all.filter { ConnectionsView.isListed($0, model: self) && vault.mayOffer(aiPart: $0) }
    }

    /// Whether anyone has said where home is, as an address or a town.
    var knowsHome: Bool {
        vault.travel.home != nil || !vault.profiles.homeArea.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// - Parameter explained: the AI parts on the page the person just agreed to.
    func connectionRun(ticked: Set<ConnectorID>, addsToo: Bool, explained: Set<ConnectorID> = []) -> ConnectionRun {
        ConnectionRun(ticked: ticked, addsToo: addsToo, policy: vault.policy, knowsHome: knowsHome, startsFromHere: vault.travel.start == .currentLocation,
                      explained: explained.intersection(offeredAIParts))
    }

    /// Asks for each in turn, saving it as it is answered, and reads everything again once at the end. One nobody answers
    /// is left and said so at the end (`ConnectionWait`). A lock part-way keeps what was answered, and the list opens again
    /// on what is left.
    /// - Parameter answered: called once the last prompt is answered, before anything is read.
    func switchOn(_ run: ConnectionRun, answered: () -> Void = {}) async {
        guard state == .unlocked, connecting.progress == nil, !run.steps.isEmpty else { return }
        let mark = openMark
        var outcome = ConnectionOutcome()
        for (index, step) in run.steps.enumerated() {
            let progress = ConnectingDesk.Progress(number: index + 1, count: run.steps.count, title: step.title)
            connecting = ConnectingDesk(progress: progress)
            let asking = StepAsked()
            // On its own, so an answer that comes late is still saved.
            Task { asking.came = await ask(step, in: run) }
            var wait = ConnectionWait(for: step)
            while asking.came == nil {
                try? await Task.sleep(for: .milliseconds(100))
                // Locked, or closed part-way (`stopSwitchingOn`).
                guard stillOpen(mark), connecting.progress == progress else { return }
                if asking.came == nil, wait.isOver(after: 0.1, isInFront: Self.isInFront) { break }
            }
            if let came = asking.came { outcome.add(came) } else { outcome.addUnanswered(step.sources) }
        }
        outcome.needsHome = !knowsHome && outcome.on.contains { ConnectionRun.placeKinds.contains($0) }
        connecting = ConnectingDesk(outcome: outcome)
        answered()
        await refresh()
    }

    /// Closed part-way: nothing more is asked, and what was answered stays.
    func stopSwitchingOn() {
        guard connecting.progress != nil else { return }
        connecting = ConnectingDesk()
        Task { await refresh() }
    }

    /// One step: what it covers, asked for and saved.
    private func ask(_ step: ConnectionRun.Step, in run: ConnectionRun) async -> ConnectionOutcome {
        let mark = openMark
        var outcome = ConnectionOutcome()
        var problem: String?
        var isHealth = false
        switch step {
        case .source: break
        case .health(let kinds):
            isHealth = true
            problem = await openMovement(kinds)
        case .location:
            // A no only means someone types where home is, so what was ticked still goes on.
            if !isUITest { _ = await locationFinder.allow() }
        }
        guard stillOpen(mark) else { return outcome }
        for id in step.sources {
            if let problem {
                outcome.add(id, isOn: false, problem: problem)
                continue
            }
            // Agreed to by the company's name, as its own page does.
            if id == .webSearch {
                agreeToWebSearch()
                outcome.add(id, isOn: vault.webSearchOn)
                continue
            }
            guard await saveGrant(run.grant(for: id, from: vault.policy), for: id, asked: isHealth) else { return outcome }
            outcome.add(id, isOn: vault.policy.grant(for: id).access > .off)
        }
        return outcome
    }

    /// Whether Inglenook is the app in front, with none of iOS's prompts over it.
    private static var isInFront: Bool {
        #if os(iOS)
        UIApplication.shared.applicationState == .active
        #else
        NSApplication.shared.isActive
        #endif
    }

    /// The titles of the calendars and lists that may be read, by id, to find people in. Read live and kept nowhere.
    var calendarTitles: [String: String] {
        #if DEBUG
        if let seeded = ConnectingSeed.titles { return seeded }
        if SamePersonSeed.isOn { return SamePersonSeed.titles }
        #endif
        var titles: [String: String] = [:]
        for id in [ConnectorID.calendar, .reminders] where vault.policy.allows(.read, on: id) {
            for calendar in sources.calendars(for: id) { titles[calendar.id] = calendar.title }
        }
        return titles
    }
}

#if DEBUG
/// "-InglenookSeedConnected" is a run just over: some on, one iOS said no to, a home to say, and calendars named after
/// people. Those that are on are switched on. "-InglenookSeedConnected part" is one part-way, and "unanswered" one where
/// nobody answered about Reminders. Invented, in a UI test's throwaway vault only (rule 7).
enum ConnectingSeed {
    private static var arguments: [String] { ProcessInfo.processInfo.arguments }
    static var isOn: Bool { arguments.contains("-InglenookUITestMode") && arguments.contains("-InglenookSeedConnected") }
    private static func says(_ word: String) -> Bool {
        guard let flag = arguments.firstIndex(of: "-InglenookSeedConnected"), arguments.indices.contains(flag + 1) else { return false }
        return arguments[flag + 1] == word
    }
    private static var isPart: Bool { says("part") }

    static var titles: [String: String]? {
        guard isOn else { return nil }
        return ["seed-1": "Ella", "seed-2": "Percy's school", "seed-3": "Family", "seed-4": "Work"]
    }

    static var desk: ConnectingDesk {
        guard !isPart else { return ConnectingDesk(progress: .init(number: 2, count: 5, title: "Reminders")) }
        var outcome = ConnectionOutcome()
        for id in [ConnectorID.calendar, .healthSteps, .healthWeight, .weather] { outcome.add(id, isOn: true) }
        if says("unanswered") { outcome.addUnanswered([.reminders]) } else { outcome.add(.reminders, isOn: true) }
        outcome.add(.photos, isOn: false)
        outcome.needsHome = true
        return ConnectingDesk(outcome: outcome)
    }

    /// What the last page says is on is on.
    static func vault(_ vault: Vault) -> Vault {
        var vault = vault
        for id in desk.outcome?.on ?? [] {
            var grant = vault.policy.grant(for: id)
            grant.access = max(grant.access, .read)
            vault.policy.set(grant, for: id)
        }
        return vault
    }
}
#endif
