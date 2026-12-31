import InglenookCore
import SwiftUI

// The family's AI key (Michael, 26 and 30 Dec 2026): Settings, People and invites, Family AI key. One adult adds a key made for the
// family, once. After that no phone shows it: only the company, who added it and when. The rows about which key pays are
// in Settings, AI, beside the person's own key.

/// The way in, from Family. Nothing shows where Family isn't available, or on a child's phone.
struct FamilyAIKeyLinkSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.familyAIKeyAvailable {
            Section {
                NavigationLink { FamilyAIKeyView() } label: {
                    ValueRow("Family AI key", value: model.familyAIKey.map { FamilyKeyWords.name($0.kind) } ?? "None")
                }
                .accessibilityIdentifier("family-ai-key")
            } footer: {
                FooterText(FamilyKeyWords.what)
            }
            .lookRows()
        }
    }
}

struct FamilyAIKeyView: View {
    @Environment(AppModel.self) private var model
    @State private var problem: String?
    @State private var working = false

    var body: some View {
        Form {
            if model.vault.costAsker == .child {
                Section { Text("A grown-up looks after this part.") }.lookRows()
            } else if !model.familyAIKeyAvailable {
                Section { NoticeRow("The family's AI key is for the adults in a family. Start or join one in Settings, People and invites first.") }.lookRows()
            } else {
                if let gone = model.vault.familyKey.gone { FamilyKeyGoneSection(kind: gone) }
                if let key = model.familyAIKey {
                    FamilyKeySections(key: key, working: working) { step in run(step) }
                } else if model.vault.familyKey.wasDeletedHere {
                    Section {
                        Text("The family's key was deleted from this phone. If the family still has one, this phone can get it again.")
                            .fixedSize(horizontal: false, vertical: true)
                        if model.vault.familyKey.asksAgain {
                            NoticeRow("Asked for. It isn't here yet.")
                        } else {
                            Button("Get it again") { run { await model.getFamilyAIKeyAgain() } }
                                .disabled(working)
                                .accessibilityIdentifier("family-key-again")
                        }
                    } footer: {
                        FooterText("It comes the next time this phone is in step with the family.")
                    }
                    .lookRows()
                } else {
                    FamilyKeyEntry(problem: $problem, working: $working)
                }
            }
            if let problem { Section { NoticeRow(problem, kind: .problem) }.lookRows() }
        }
        // Another page once there is a key, so it opens at its top, with who added it, and not where Add was.
        .id(model.familyAIKey == nil)
        .numberPadDone()
        .pushedTitle("Family AI key")
        .lookPage()
    }

    private func run(_ step: @escaping @MainActor () async -> String?) {
        working = true
        Task {
            problem = await step()
            working = false
        }
    }
}

// MARK: Adding one

private struct FamilyKeyEntry: View {
    @Environment(AppModel.self) private var model
    @Binding var problem: String?
    @Binding var working: Bool
    @State private var kind = BrainKind.claude
    @State private var typed = ""
    @State private var month = 20
    @State private var other = ""
    @State private var checked: String?
    @State private var checkWorked = false

    private static let kinds = BrainKind.allCases.filter(\.usesYourKey)

    var body: some View {
        Section {
            Text(FamilyKeyWords.what).fixedSize(horizontal: false, vertical: true)
            Picker("Company", selection: $kind) {
                ForEach(Self.kinds, id: \.self) { Text(FamilyKeyWords.name($0)).tag($0) }
            }
            .tint(Brand.inkMuted)
            HowThisWorksLink("Make a key for the family", paragraphs: FamilyKeyWords.making(kind) + [FamilyKeyWords.limiting(kind)])
        } footer: {
            FooterText("Make a new one for this. Your own key is never shared, and is refused here.")
        }
        .lookRows()
        .onChange(of: kind) { _, _ in
            typed = ""
            checked = nil
        }

        Section {
            if kind == .gemini { NoticeRow(ConsentBook.geminiFreeTierWarning, kind: .warning) }
            SecureField("The family's key", text: $typed)
                .plainInput()
                .accessibilityIdentifier("family-key-field")
            if !typed.isEmpty {
                Button("Check key") { check() }.disabled(working)
            }
            if let checked { NoticeRow(checked, kind: checkWorked ? .done : .problem) }
        } header: {
            SectionHeader("The key")
        } footer: {
            FooterText("Check key asks \(FamilyKeyWords.company(kind)) which models it can use. It sends the key and nothing else, and is in the Sent log.")
        }
        .lookRows()

        Section {
            Picker("Each month", selection: $month) {
                ForEach(CostLimits.offered, id: \.self) { Text("$\($0)").tag($0) }
                Text("Another amount").tag(0)
            }
            .tint(Brand.inkMuted)
            if month == 0 { FamilyKeyAmountField(typed: $other) }
        } header: {
            SectionHeader("The family's limit")
        } footer: {
            FooterText("In US dollars, for everyone together. " + FamilyKeyWords.setOneThere(kind))
        }
        .lookRows()

        Section {
            Button("Add for the family") { add() }
                .disabled(working || typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || amount == nil)
                .accessibilityIdentifier("family-key-add")
            HowThisWorksLink("Where it goes", paragraphs: [
                FamilyKeyWords.whereItGoes, FamilyKeyWords.switchesNothingOn(kind), FamilyKeyWords.seen(by: model.familyKeyOthers)
            ])
        } footer: {
            FooterText("The other adults' phones get it the next time they are in step. It isn't shown again.")
        }
        .lookRows()
    }

    private var amount: Int? { month == 0 ? CostLimits.amount(typed: other) : month * 1_000_000 }

    private func add() {
        guard let amount else { return }
        let key = typed
        working = true
        Task {
            problem = await model.addFamilyAIKey(key, for: kind, month: amount)
            if problem == nil { typed = "" }
            working = false
        }
    }

    private func check() {
        let settings = BrainSettings(kind: kind), key = typed
        working = true
        checked = nil
        Task {
            let result = await model.checkBrain(settings, typedKey: key)
            checked = result.message
            checkWorked = result.message == BrainKeyCheck.worked(settings.kind, models: result.models.count)
            working = false
        }
    }
}

private struct FamilyKeyAmountField: View {
    @Binding var typed: String

    var body: some View {
        TextField("Such as 75", text: $typed)
            .accessibilityLabel("Another amount, in US dollars")
            .accessibilityIdentifier("family-key-amount")
            #if os(iOS)
            .keyboardType(.decimalPad)
            #endif
    }
}

// MARK: The one there is

private struct FamilyKeySections: View {
    @Environment(AppModel.self) private var model
    let key: FamilyAIKey
    let working: Bool
    let run: (@escaping @MainActor () async -> String?) -> Void
    @State private var other = ""

    var body: some View {
        Section {
            FamilyKeyRow(key: key)
            KeyPaysRows(kind: key.kind)
            NavigationLink("Choose an AI") { BrainSettingsView() }
        } footer: {
            FooterText(FamilyKeyWords.switchesNothingOn(key.kind))
        }
        .lookRows()

        Section {
            FamilyKeySpentRows(key: key)
            if let day = model.vault.familyKey.ranOut.flatMap(CostDay.init(key:)) {
                NoticeRow("\(FamilyKeyWords.company(key.kind)) refused it on \(day.words): it had run out there.", kind: .warning)
            }
        } header: {
            SectionHeader("This month")
        } footer: {
            FooterText("Inglenook's own sum, in US dollars. It starts again on \(key.next.words). " + FamilyKeyWords.seen(by: model.familyKeyOthers))
        }
        .lookRows()

        Section {
            if key.isMine {
                ForEach(CostLimits.offered.filter { $0 * 1_000_000 != key.month }, id: \.self) { dollars in
                    Button("$\(dollars) a month") { set(dollars * 1_000_000) }
                }
                FamilyKeyAmountField(typed: $other)
                Button("Set this amount") {
                    if let amount = CostLimits.amount(typed: other) { set(amount) }
                }
                .disabled(CostLimits.amount(typed: other) == nil)
            } else {
                Text("\(key.addedBy) sets the family's limit.")
            }
            HowThisWorksLink("Set one at \(FamilyKeyWords.company(key.kind)) too", paragraphs: [FamilyKeyWords.limiting(key.kind)])
        } header: {
            SectionHeader("The family's limit")
        } footer: {
            FooterText(FamilyKeyWords.setOneThere(key.kind))
        }
        .lookRows()
        .disabled(working)

        Section {
            FamilyKeyDeleteButton(key: key) { run { await model.deleteFamilyAIKey() } }
                .disabled(working)
            HowThisWorksLink("Where it goes", paragraphs: [FamilyKeyWords.whereItGoes])
        }
        .lookRows()
    }

    private func set(_ amount: Int) {
        other = ""
        run { await model.setFamilyAIKeyMonth(amount) }
    }
}

/// The company, who added it and when. Never the key.
private struct FamilyKeyRow: View {
    let key: FamilyAIKey

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(key.kind.name)
            Text("Added by \(key.isMine ? "you" : key.addedBy), \(key.addedAt.formatted(.dateTime.day().month(.wide)))")
                .font(.footnote)
                .foregroundStyle(Brand.inkMuted)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("family-key-row")
    }
}

private struct FamilyKeySpentRows: View {
    let key: FamilyAIKey

    var body: some View {
        Text(FamilyKeyWords.month(key))
            .font(.title3.weight(.semibold))
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("family-key-month")
        ForEach(key.spenders) { one in
            ValueRow(one.isYou ? "You" : one.name, value: CostWords.dollars(one.cost))
        }
        if key.unpriced > 0 {
            Text(key.unpriced == 1 ? "1 use here has no known price, so it isn't in these." : "\(key.unpriced) uses here have no known price, so they aren't in these.")
                .font(.footnote)
                .foregroundStyle(Brand.inkMuted)
        }
    }
}

/// From everyone for whoever added it, from this phone for anyone else, each after saying what that does.
private struct FamilyKeyDeleteButton: View {
    let key: FamilyAIKey
    let delete: () -> Void
    @State private var confirming = false

    var body: some View {
        Button(key.isMine ? "Delete the family's key" : "Delete it from this phone", role: .destructive) { confirming = true }
            .accessibilityIdentifier("family-key-delete")
            .confirmationDialog(key.isMine ? "Delete it for the family?" : "Delete it from this phone?", isPresented: $confirming, titleVisibility: .visible) {
                Button("Delete", role: .destructive, action: delete)
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(key.isMine ? "It goes from each phone the next time that phone is in step. " + FamilyKeyWords.mayHaveKept(key.kind)
                     : "The rest of the family keep it, and you can get it again. Nothing you use moves to your own key by itself.")
            }
    }
}

/// Once a key has gone from the family: what to do at the company, in words, with nothing opened.
private struct FamilyKeyGoneSection: View {
    @Environment(AppModel.self) private var model
    let kind: BrainKind

    var body: some View {
        Section {
            NoticeRow("The family's \(FamilyKeyWords.name(kind)) key has gone from this phone. " + FamilyKeyWords.mayHaveKept(kind), kind: .warning)
            ForEach(FamilyKeyWords.deleting(kind), id: \.self) { Text($0).fixedSize(horizontal: false, vertical: true) }
            KeyPaysRows(kind: kind)
            Button("OK") { model.update { $0.familyKey.hasReadItWent() } }
                .accessibilityIdentifier("family-key-gone-read")
        } header: {
            SectionHeader("Make the old one useless")
        } footer: {
            FooterText("Whoever has the account at \(FamilyKeyWords.company(kind)) does this.")
        }
        .lookRows()
    }
}

// MARK: Which key pays

/// Beside a person's own key and on the family's screen: whose key pays for this brain, and the choice when there is one.
/// Nothing shows for someone the family's key has nothing to do with.
struct KeyPaysRows: View {
    @Environment(AppModel.self) private var model
    let kind: BrainKind

    var body: some View {
        if let words = FamilyKeyWords.pays(for: kind, in: model.vault) {
            NoticeRow(words, kind: model.vault.waitsForOwnKey(kind) ? .warning : .note)
        }
        if model.vault.waitsForOwnKey(kind) {
            Button("Use my own key") { model.choosePayer(.own, for: kind) }
                .accessibilityIdentifier("key-pays-own")
        } else if model.vault.asksBeforeFamilyKey(kind) {
            Button("Use the family's key") { model.agreeToFamilyKey(for: kind) }
                .accessibilityIdentifier("key-pays-family")
            if model.vault.ownBrainKey(for: kind) != nil {
                Button("Use my own key") { model.choosePayer(.own, for: kind) }
                    .accessibilityIdentifier("key-pays-own")
            }
        } else if model.vault.hasKeyChoice(for: kind) {
            Picker("Which key pays", selection: Binding(get: { model.vault.keyPayer(for: kind) ?? .family }, set: { model.choosePayer($0, for: kind) })) {
                Text("The family's").tag(KeyPayer.family)
                Text("My own").tag(KeyPayer.own)
            }
            .tint(Brand.inkMuted)
            .accessibilityIdentifier("key-pays")
        }
    }
}

/// What Inglenook knows: the family's key, never its text, with what was spent on it and Delete (rule 6).
struct FamilyAIKeyKnownSection: View {
    @Environment(AppModel.self) private var model
    @State private var problem: String?

    var body: some View {
        let key = model.familyAIKey, waiting = BrainKind.allCases.filter { model.vault.waitsForOwnKey($0) }
        if key != nil || !waiting.isEmpty || model.vault.familyKey.gone != nil {
            Section {
                if let key {
                    FamilyKeyRow(key: key)
                    FamilyKeySpentRows(key: key)
                    FamilyKeyDeleteButton(key: key) { Task { problem = await model.deleteFamilyAIKey() } }
                }
                ForEach(waiting, id: \.self) { KeyPaysRows(kind: $0) }
                if model.familyAIKeyAvailable { NavigationLink("Family AI key") { FamilyAIKeyView() } }
                if let problem { NoticeRow(problem, kind: .problem) }
            } header: {
                SectionHeader("The family's AI key")
            } footer: {
                FooterText("The key, who added it and when, whose key pays, and what this phone has spent on it this month and last. The key itself is never shown. No AI is told any of it.")
            }
            .lookRows()
        }
    }
}
