import Foundation
import InglenookCore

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

extension AppModel {
    /// What the list offers on this device: every source it holds that is still off. Apple Health is for an adult's own
    /// iPhone or iPad.
    var offeredConnections: [ConnectorID] {
        let hasHealth = (HealthNutritionStore.isAvailable || isUITest) && vault.profiles.ownerProfile?.stage != .child
        return ConnectionRun.offered.filter { id in
            vault.policy.grant(for: id).access == .off && (hasHealth || !ConnectionRun.healthKinds.contains(id))
        }
    }

    /// Whether anyone has said where home is, as an address or a town.
    var knowsHome: Bool {
        vault.travel.home != nil || !vault.profiles.homeArea.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    func connectionRun(ticked: Set<ConnectorID>, addsToo: Bool) -> ConnectionRun {
        ConnectionRun(ticked: ticked, addsToo: addsToo, policy: vault.policy, knowsHome: knowsHome, startsFromHere: vault.travel.start == .currentLocation)
    }

    /// Asks for each in turn, saving it as it is answered, and reads everything again once at the end. A lock part-way
    /// keeps what was answered, and the list opens again on what is left.
    /// - Parameter answered: called once the last prompt is answered, before anything is read.
    func switchOn(_ run: ConnectionRun, answered: () -> Void = {}) async {
        guard state == .unlocked, connecting.progress == nil, !run.steps.isEmpty else { return }
        let mark = openMark
        var outcome = ConnectionOutcome()
        for (index, step) in run.steps.enumerated() {
            connecting = ConnectingDesk(progress: .init(number: index + 1, count: run.steps.count, title: step.title))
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
            guard stillOpen(mark) else { return }
            for id in step.sources {
                if let problem {
                    outcome.add(id, isOn: false, problem: problem)
                    continue
                }
                guard await saveGrant(run.grant(for: id, from: vault.policy), for: id, asked: isHealth) else { return }
                outcome.add(id, isOn: vault.policy.grant(for: id).access > .off)
            }
        }
        outcome.needsHome = !knowsHome && outcome.on.contains { ConnectionRun.placeKinds.contains($0) }
        connecting = ConnectingDesk(outcome: outcome)
        answered()
        await refresh()
    }

    /// The titles of the calendars and lists that may be read, by id, to find people in. Read live and kept nowhere.
    var calendarTitles: [String: String] {
        #if DEBUG
        if let seeded = ConnectingSeed.titles { return seeded }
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
/// people. "-InglenookSeedConnected part" is one part-way. Invented, in a UI test's throwaway vault only (rule 7).
enum ConnectingSeed {
    private static var arguments: [String] { ProcessInfo.processInfo.arguments }
    static var isOn: Bool { arguments.contains("-InglenookUITestMode") && arguments.contains("-InglenookSeedConnected") }
    private static var isPart: Bool {
        guard let flag = arguments.firstIndex(of: "-InglenookSeedConnected"), arguments.indices.contains(flag + 1) else { return false }
        return arguments[flag + 1] == "part"
    }

    static var titles: [String: String]? {
        guard isOn else { return nil }
        return ["seed-1": "Ella", "seed-2": "Percy's school", "seed-3": "Family", "seed-4": "Work"]
    }

    static var desk: ConnectingDesk {
        guard !isPart else { return ConnectingDesk(progress: .init(number: 2, count: 5, title: "Reminders")) }
        var outcome = ConnectionOutcome()
        for id in [ConnectorID.calendar, .reminders, .healthSteps, .weather] { outcome.add(id, isOn: true) }
        outcome.add(.photos, isOn: false)
        outcome.needsHome = true
        return ConnectingDesk(outcome: outcome)
    }
}
#endif
