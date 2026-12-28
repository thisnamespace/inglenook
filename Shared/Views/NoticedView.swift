import InglenookCore
import SwiftUI

/// "What have you noticed?": the switch, exactly what would go, and the patterns that came back, each
/// to keep or leave.
struct NoticedView: View {
    @Environment(AppModel.self) private var model
    @State private var shown: LearnedHistory?
    @State private var why: String?
    @State private var asking = false
    @State private var found: [String]?
    @State private var problem: String?

    private var brain: BrainKind { model.noticingBrain.kind }

    var body: some View {
        Form {
            seenHere
            Section {
                Toggle("Let \(brain.usesYourKey ? brain.noun : "a cloud AI") look for patterns", isOn: Binding(
                    get: { model.vault.outings.mayAskWhatWasNoticed },
                    set: { on in
                        model.update { $0.outings.mayAskWhatWasNoticed = on }
                        prepare()
                    }))
            } header: {
                SectionHeader("Ask a cloud AI")
            } footer: {
                FooterText("Only when you tap Send, and never by itself. Names, dates, places and notes are taken out. That lowers the risk and doesn't remove it: ages and tastes together can still point to a family.")
            }
            .lookRows()
            if let why, model.vault.outings.mayAskWhatWasNoticed { Section { NoticeRow(why, kind: .warning) }
            .lookRows() }
            if let shown {
                Section {
                    Text(shown.text).font(.callout.monospaced()).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                    // The host is a row: a footer may hyphenate it (Michael's answer 97, 27 Dec 2026).
                    AddressRow("Goes to", address: model.noticingBrain.hosts.first ?? brain.name)
                } header: {
                    SectionHeader("Exactly what goes")
                } footer: {
                    FooterText("With instructions to find patterns and treat this as data. It goes to the address above with your key, and the send is in the Sent log.")
                }
                .lookRows()
                Section {
                    ForEach(shown.names.sorted { $0.key < $1.key }, id: \.key) { ValueRow("Person \($0.key)", value: $0.value) }
                } header: {
                    SectionHeader("Who is who")
                } footer: {
                    FooterText("Stays on this device. The numbers are dealt again each time.")
                }
                .lookRows()
                Section {
                    Button(asking ? "Asking" : "Send to \(brain.noun)") { Task { await ask(shown) } }.disabled(asking)
                    if asking { ProgressView().accessibilityLabel("Waiting for \(brain.noun)") }
                    if let problem { NoticeRow(problem, kind: .problem) }
                }
                .lookRows()
            }
            if let found {
                Section {
                    if found.isEmpty { NoticeRow("Nothing showed more than once. Try again after a few more days out.") }
                    ForEach(found, id: \.self) { pattern in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(pattern).fixedSize(horizontal: false, vertical: true)
                            Button("Keep this") {
                                model.keepNoticed(pattern)
                                self.found?.removeAll { $0 == pattern }
                            }
                            .buttonStyle(.bordered)
                        }
                        .padding(.vertical, 4)
                    }
                } header: {
                    SectionHeader("What it noticed")
                } footer: {
                    FooterText("Only what you keep is remembered, in What Inglenook knows, to change or delete.")
                }
                .lookRows()
            }
        }
        .pushedTitle("What have you noticed?")
        .onAppear { if shown == nil { prepare() } }
        .lookPage()
    }

    /// What plain code can already see on this device, before any AI is asked: how many days out,
    /// and what each person loved. With none yet, the arch says patterns come later.
    @ViewBuilder private var seenHere: some View {
        let book = model.vault.outings
        if book.outings.isEmpty {
            Section {
                EmptyState(title: "Nothing yet", systemImage: "figure.walk",
                           message: "After a few days out, patterns show here.")
            }
            .lookRows()
        } else {
            Section {
                ValueRow("Days out so far", value: "\(book.outings.count)")
                ForEach(model.vault.profiles.people) { person in
                    let loved = book.lovedKinds(for: person.id)
                    if !loved.isEmpty {
                        ValueRow(person.name, value: Self.loved(loved))
                    }
                }
            } header: {
                SectionHeader("On this device")
            } footer: {
                FooterText("From how each person liked each day out. Worked out on this device, and no AI sees it.")
            }
            .lookRows()
        }
    }

    /// "Loved castles and farms".
    private static func loved(_ kinds: [OutingKind]) -> String {
        "Loved " + kinds.prefix(3).map(\.plural).formatted(.list(type: .and))
    }

    private func prepare() {
        why = nil
        shown = nil
        guard model.vault.outings.mayAskWhatWasNoticed else { return }
        switch model.learnedHistory() {
        case .success(let history): shown = history
        case .failure(let refusal): why = refusal.message
        }
    }

    private func ask(_ history: LearnedHistory) async {
        asking = true
        problem = nil
        found = nil
        defer { asking = false }
        do {
            found = try await model.askWhatWasNoticed(history)
            // New numbers for the next one.
            prepare()
        } catch {
            problem = error.localizedDescription
        }
    }
}
