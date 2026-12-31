import InglenookCore
import SwiftUI

/// Suggestions for places Inglenook couldn't sort: Apple's model on this device first, then Claude for the rest if
/// it is switched on, with the exact names on the screen to leave out before any go. Also the source's own screen
/// in Connections, with no places to ask about.
struct PlaceSortingView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let places: [PlaceTotal]
    let payments: [Payment]
    let use: ([String: MoneyCategory]) -> Void
    @State private var suggested: [String: MoneyCategory] = [:]
    @State private var leftOut: Set<String> = []
    /// Apple's model says it is a person or private, so it isn't offered to Claude at all.
    @State private var withheld: Set<String> = []
    @State private var askedHere = false
    @State private var working = false
    @State private var problem: String?

    private var on: Bool { model.vault.placeSortingOn }
    private var hasKey: Bool { model.vault.brainKey(for: .claude) != nil || model.isUITest }

    var body: some View {
        let waiting = places.filter { suggested[$0.key] == nil }
        let mayAsk = waiting.filter { !withheld.contains($0.key) }
        let sendable = Array(PlaceSorter.sendable(mayAsk, payments: payments, shield: model.vault.appShield(now: Date())).prefix(PlaceSorter.most))
        List {
            if !suggested.isEmpty { suggestions }
            if !waiting.isEmpty, PlaceSortingOnDevice.isAvailable { onDevice(waiting) }
            claude(sendable)
        }
        .pushedTitle("Sort places")
        .lookPage()
    }

    private var suggestions: some View {
        Section {
            ForEach(places.filter { suggested[$0.key] != nil }) { place in
                Picker(selection: Binding(get: { suggested[place.key] }, set: { suggested[place.key] = $0 })) {
                    Text("Leave it").tag(MoneyCategory?.none)
                    ForEach(MoneyCategory.allCases) { Label($0.label, systemImage: $0.symbol).tag(MoneyCategory?.some($0)) }
                } label: {
                    Marked(PlaceFace(payee: place.payee, category: suggested[place.key])) { Text(place.name) }
                }
                .tint(Brand.inkMuted)
            }
            Button("Use these", systemImage: "checkmark") {
                use(suggested)
                dismiss()
            }
            .disabled(working)
            .accessibilityIdentifier("places-use")
        } header: {
            SectionHeader("Suggested")
        } footer: {
            FooterText("Only suggestions: change any that are wrong. Nothing is used until you tap Use these.")
        }
        .lookRows()
    }

    private func onDevice(_ waiting: [PlaceTotal]) -> some View {
        Section {
            Button(askedHere ? "Asked" : "Ask Apple's AI on this device", systemImage: "sparkles") { Task { await askHere(waiting) } }
                .disabled(working || askedHere)
            if working { ProgressView("Asking") }
        } footer: {
            FooterText("It is told each place's name and nothing else, and nothing leaves this device.")
        }
        .lookRows()
    }

    @ViewBuilder private func claude(_ sendable: [String]) -> some View {
        Section {
            Toggle("Ask Claude to sort places", isOn: Binding(
                get: { on },
                set: { on in Task { await model.setGrant(Grant(access: on ? .read : .off), for: .placeSorting) } }))
            if on, !hasKey {
                NoticeRow("This needs a Claude key of your own.", kind: .warning)
                NavigationLink("Add your Claude key") { BrainKeyView(kind: .claude) }
            }
            ForEach(ConnectorManifest.manifest(for: .placeSorting).hosts, id: \.self) { AddressRow("Goes to", address: $0) }
        } footer: {
            FooterText("Off until you switch it on. Only names go, never an amount, a day or an account. Bank transfers, and names that say something about health, a school, faith, politics or the law, are never sent.")
        }
        .lookRows()
        if on, hasKey, !places.isEmpty {
            Section {
                if sendable.isEmpty {
                    Text("There is nothing left that may be sent. Sort the rest yourself.")
                } else {
                    ForEach(sendable, id: \.self) { name in
                        Toggle(name, isOn: Binding(get: { !leftOut.contains(name) }, set: { on in if on { leftOut.remove(name) } else { leftOut.insert(name) } }))
                    }
                    Button("Send these names to Claude", systemImage: "paperplane") { Task { await ask(sendable.filter { !leftOut.contains($0) }) } }
                        .disabled(working || sendable.allSatisfy(leftOut.contains))
                        .accessibilityIdentifier("places-send")
                }
                if let problem { NoticeRow(problem, kind: .problem) }
            } header: {
                SectionHeader("Exactly what will go")
            } footer: {
                FooterText("Switch off any you'd rather keep to yourself. One might be a person Inglenook doesn't know.")
            }
            .lookRows()
        }
    }

    private func askHere(_ waiting: [PlaceTotal]) async {
        working = true
        defer { working = false }
        for place in waiting.prefix(200) {
            guard !Task.isCancelled, let answer = try? await PlaceSortingOnDevice.kind(of: place.key) else { continue }
            switch answer {
            case .kind(let kind): suggested[place.key] = kind
            case .keepPrivate: withheld.insert(place.key)
            case .unsure: break
            }
        }
        askedHere = true
    }

    private func ask(_ names: [String]) async {
        working = true
        problem = nil
        switch await model.askWhatKind(names) {
        case .kinds(let kinds):
            suggested.merge(kinds) { $1 }
            if kinds.isEmpty { problem = "Claude wasn't sure of any of them." }
        case .problem(let words): problem = words
        }
        working = false
    }
}
