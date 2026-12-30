import InglenookCore
import SwiftUI

/// Logos for places that aren't on the fixed list (`PlaceLogos`): the switch, then the exact names that would go to
/// Claude, then each website it found, to allow or leave. Also the source's own screen in Connections, with no places.
struct PlaceLogosView: View {
    @Environment(AppModel.self) private var model
    let places: [PlaceTotal]
    let payments: [Payment]
    @State private var leftOut: Set<String> = []
    /// Looked for before, and ticked to look again.
    @State private var again: Set<String> = []
    /// Apple's model says it is a person or private, so it isn't offered at all.
    @State private var withheld: Set<String> = []
    @State private var checked: Set<String> = []
    /// What Claude found, by name.
    @State private var sites: [String: String] = [:]
    @State private var notAllowed: Set<String> = []
    /// The home asks the sites in place of this phone, when it is chosen for this time.
    @State private var byWayOfHome = false
    @State private var working: Work?
    @State private var said: String?
    @State private var problem: String?

    private enum Work: Equatable {
        case asking
        /// How many sites are done.
        case getting(Int, of: Int)
    }

    /// The names that may go: those never looked for, ticked, and the rest, not.
    private struct Names: Hashable {
        var new: [String] = []
        var before: [String] = []
        var all: [String] { new + before }
    }

    private struct Checking: Hashable {
        let on: Bool
        let names: [String]
    }

    private var on: Bool { model.vault.placeLogosOn }
    private var hasKey: Bool { model.vault.brainKey(for: .claude) != nil || model.isUITest }
    /// UI tests have the same names on every simulator.
    private var checksHere: Bool { PlaceSortingOnDevice.isAvailable && !model.isUITest }

    var body: some View {
        let names = on && hasKey && sites.isEmpty ? offered() : Names()
        List {
            if model.offersPlaceLogos {
                theSwitch
                if on, hasKey, !places.isEmpty {
                    if sites.isEmpty { asking(names) } else { websites }
                }
            } else {
                Section { Text("This is for the grown-ups.") }.lookRows()
            }
        }
        .pushedTitle("Logos for other places")
        .lookPage()
        .task(id: Checking(on: on, names: names.all)) { await check(names.all) }
    }

    private func offered() -> Names {
        let looks = model.placeLooks
        let waiting = PlaceLogos.without(places, looks: looks).filter { !withheld.contains($0.key) }
        let sendable = PlaceSorter.sendable(waiting, payments: payments, shield: model.vault.appShield(now: Date()))
        let before = looks?.lookedFor ?? []
        return Names(new: Array(sendable.filter { !before.contains($0) }.prefix(PlaceLogos.most)),
                     before: Array(sendable.filter(before.contains).prefix(PlaceLogos.most)))
    }

    private var theSwitch: some View {
        Section {
            Toggle("Find logos for other places", isOn: Binding(
                get: { on },
                set: { on in Task { await model.setGrant(Grant(access: on ? .read : .off), for: .placeLogos) } }))
                .accessibilityIdentifier("place-logos")
            if on, !hasKey {
                NoticeRow("This needs a Claude key of your own.", kind: .warning)
                NavigationLink("Add your Claude key") { BrainKeyView(kind: .claude) }
            }
            ForEach(ConnectorManifest.manifest(for: .placeLogos).hosts, id: \.self) { AddressRow("Names go to", address: $0) }
            HowThisWorksLink("What Claude and each site learn", paragraphs: Self.facts)
        } footer: {
            FooterText(places.isEmpty
                ? "Off until you switch it on. Then look at the foot of a month in Months and budgets, with the money lock open."
                : "Off until you switch it on. Nothing goes until you tap, and it never looks by itself.")
        }
        .lookRows()
    }

    private static let facts = [
        "For a shop that isn't among the well-known companies, Inglenook can ask Claude for its website, on your own key. Claude searches the web for the name.",
        "Claude is told the names you leave ticked, and nothing else: never an amount, a day, an account or how often. Bank transfers, and names that say something about health, a school, faith, politics or the law, are never sent, as far as Inglenook can tell.",
        "You then see each website before anything is asked of it. Each site you allow sees your internet address, as if you had opened it. It isn't told your name, or that you bought anything.",
        "A logo is kept as the picture for that place, drawn again small, behind the money lock on this device. Take it away on the place's own page.",
        "The Sent log has a line for each site. It names the site only while money is open. Clear it in Settings, Privacy, Sent log.",
        "Switching this off stops the looking. Logos already found stay until you take them away."
    ]

    // MARK: The names

    @ViewBuilder private func asking(_ names: Names) -> some View {
        let going = names.new.filter { !leftOut.contains($0) } + names.before.filter(again.contains)
        let isChecked = !checksHere || names.all.allSatisfy(checked.contains)
        Section {
            if names.new.isEmpty {
                Text(names.before.isEmpty ? "There is nothing to look for. Each place has a picture, or a name that isn't sent." : "There is nothing new to look for.")
            }
            ForEach(names.new, id: \.self) { name in
                Toggle(name, isOn: Binding(get: { !leftOut.contains(name) }, set: { on in if on { leftOut.remove(name) } else { leftOut.insert(name) } }))
            }
            if !names.all.isEmpty {
                Button("Ask Claude for their websites", systemImage: "paperplane") { Task { await ask(going) } }
                    .disabled(working != nil || going.isEmpty || going.count > PlaceLogos.most || !isChecked)
                    .accessibilityIdentifier("place-logos-send")
            }
            if !isChecked { ProgressView("Checking the names on this device") }
            if working == .asking { ProgressView("Asking") }
            told
        } header: {
            SectionHeader("Exactly what will go")
        } footer: {
            FooterText("Switch off any you'd rather keep to yourself. One might be a person Inglenook doesn't know.")
        }
        .lookRows()
        if !names.before.isEmpty {
            Section {
                ForEach(names.before, id: \.self) { name in
                    Toggle(name, isOn: Binding(get: { again.contains(name) }, set: { on in if on { again.insert(name) } else { again.remove(name) } }))
                }
            } header: {
                SectionHeader("Looked for before")
            } footer: {
                FooterText("Switch one on to look again, up to \(PlaceLogos.most) at a time.")
            }
            .lookRows()
        }
    }

    @ViewBuilder private var told: some View {
        if let said { NoticeRow(said, kind: .done) }
        if let problem { NoticeRow(problem, kind: .problem) }
    }

    // MARK: The websites

    private var websites: some View {
        let found = sites.keys.sorted(), allowed = sites.filter { !notAllowed.contains($0.key) }
        return Section {
            ForEach(found, id: \.self) { name in
                let words = name + ": " + (sites[name] ?? "")
                Toggle(words, isOn: Binding(get: { !notAllowed.contains(name) }, set: { on in if on { notAllowed.remove(name) } else { notAllowed.insert(name) } }))
                    .disabled(working != nil)
            }
            if model.findsLogosAtHome {
                Toggle("Ask by way of your home", isOn: $byWayOfHome).disabled(working != nil)
            }
            Text(byWayOfHome && model.findsLogosAtHome
                ? "Your home is told these sites and asks them, up to \(HomeLogos.mostToFind) at a time. Each company sees your home's internet address, and not this phone's."
                : "Each site you allow sees your internet address, as if you had opened it.")
            if case .getting(let done, let all) = working {
                ProgressView(value: Double(min(done, all)), total: Double(max(all, 1))) { Text("Getting the logos") }
                    .accessibilityValue("\(done) of \(all)")
            }
            Button("Get the logos from these sites", systemImage: "arrow.down.circle") { Task { await get(allowed) } }
                .disabled(working != nil || allowed.isEmpty)
                .accessibilityIdentifier("place-logos-get")
            Button("Leave them all", systemImage: "xmark") { leave(found) }
                .disabled(working != nil)
                .accessibilityIdentifier("place-logos-leave")
            told
        } header: {
            SectionHeader("What Claude found")
        } footer: {
            FooterText("Switch off any that look wrong. Each site asked is a line in the Sent log.")
        }
        .lookRows()
    }

    // MARK: Doing it

    private func check(_ names: [String]) async {
        guard on, checksHere else { return }
        for name in names where !checked.contains(name) {
            guard !Task.isCancelled else { return }
            let answer = try? await PlaceSortingOnDevice.kind(of: name)
            guard !Task.isCancelled else { return }
            checked.insert(name)
            if case .keepPrivate? = answer { withheld.insert(name) }
        }
    }

    private func ask(_ names: [String]) async {
        working = .asking
        said = nil
        problem = nil
        let websites = await model.askForWebsites(names)
        sites = websites.found
        notAllowed = []
        again = []
        problem = websites.problem
        if !websites.unsure.isEmpty { said = "No website for \(websites.unsure.formatted()). \(websites.unsure.count == 1 ? "It keeps" : "They keep") the symbol or letters." }
        working = nil
    }

    private func get(_ allowed: [String: String]) async {
        let all = Set(allowed.values).count, left = sites.keys.filter(notAllowed.contains)
        working = .getting(0, of: all)
        said = nil
        problem = nil
        let home: (any SiteLogoSource)? = byWayOfHome && model.findsLogosAtHome ? HomeSiteLogos(model: model, allowed: Set(allowed.values)) : nil
        let done = await model.getPlaceLogos(allowed, from: home) { working = .getting($0, of: all) }
        problem = done.problem
        if done.problem == nil {
            // The ones switched off aren't offered again.
            leave(Array(left))
            said = "Got \(done.got) of \(allowed.count)."
        } else if done.got > 0 {
            sites = sites.filter { model.placeLooks?.byPlace[$0.key] == nil }
        }
        working = nil
    }

    private func leave(_ names: [String]) {
        do {
            if !names.isEmpty { try model.leavePlaceLogos(names) }
            sites = [:]
            notAllowed = []
        } catch {
            problem = error.localizedDescription
        }
    }
}

/// At the foot of a month's places, the way to it. Only with the money lock open, where a logo can be kept, and never on
/// a child's own device.
struct PlaceLogosLink: View {
    @Environment(AppModel.self) private var model
    let places: [PlaceTotal]
    let open: () -> Void

    var body: some View {
        let waiting = model.offersPlaceLogos && model.moneyOpen != nil ? PlaceLogos.without(places, looks: model.placeLooks).count : 0
        if waiting > 0 {
            Section {
                MoneyDoorRow(open: open) { ValueRow("Places without a logo", value: "\(waiting)") }
                    .accessibilityIdentifier("money-place-logos")
            }
            .lookRows()
        }
    }
}
