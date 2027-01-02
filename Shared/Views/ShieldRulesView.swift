import InglenookCore
import SwiftUI

/// "Taken out before it was sent: a phone number and a school." Under an answer, and above what a
/// hand-over or a capture would send. Nothing when nothing was.
struct TakenOutLine: View {
    let details: [ShieldDetail]

    var body: some View {
        if let words = ShieldDetail.sentence(details) {
            Label("Taken out before it's sent: \(words).", systemImage: "checkmark.shield")
                .font(.footnote)
                .foregroundStyle(Brand.inkMuted)
        }
    }
}

/// Settings, AI, What is taken out: what the shield does with each kind of detail and with
/// the family's own words, for every brain off this device (Michael, 26 Dec 2026).
struct ShieldRulesView: View {
    @Environment(AppModel.self) private var model
    @State private var newWord = ""

    var body: some View {
        let rules = model.vault.shield
        Form {
            // How everyday questions are checked (Michael's decision, 31 Dec 2026).
            Section {
                Text("An ordinary everyday question goes to Claude at once, with contact details, addresses, card numbers, family names, schools and the words on your own list taken out first. Amounts, dates, ages and what it is about go as you wrote them.")
                Text("One that looks personal, such as about health, money or someone you know, is also checked by Apple's on-device model. Under any answer, What was sent lets an adult send one detail that was taken out, for that question only.")
            } header: {
                SectionHeader("Everyday questions")
            }
            .lookRows()

            Section {
                ForEach(ShieldRules.neverKept, id: \.self) { kind in
                    Picker(kind.settingLabel, selection: Binding(
                        get: { rules.treatment(for: kind, namesGo: false) },
                        set: { choice in model.update { $0.shield.set(choice == .label ? nil : choice, for: kind) } })) {
                        Text(ShieldTreatment.label.label).tag(ShieldTreatment.label)
                        Text(ShieldTreatment.remove.label).tag(ShieldTreatment.remove)
                    }
                }
            } header: {
                SectionHeader("Always taken out")
            } footer: {
                FooterText("With a label, an AI sees \u{201C}[phone number 1]\u{201D} and the answer has the number put back. Passwords, card numbers and security codes are never sent. Amounts here are those in your calendar and lists: one you type goes as you wrote it.")
            }
            .lookRows()

            Section {
                ForEach(ShieldRules.changeable, id: \.self) { kind in
                    Picker(kind.settingLabel, selection: Binding(
                        get: { rules.chosen(kind) },
                        set: { choice in model.update { $0.shield.set(choice, for: kind) } })) {
                        Text("Standard").tag(ShieldTreatment?.none)
                        ForEach(ShieldTreatment.allCases) { Text($0.label).tag(ShieldTreatment?.some($0)) }
                    }
                }
            } header: {
                SectionHeader("Other details")
            } footer: {
                FooterText("Standard uses labels, unless Profiles is set to Everything for an AI on your own key: then they are sent as they are. Allergies always go at Standard, so an answer about food is safe. Family names follow Profiles in Settings, Connections.")
            }
            .lookRows()

            Section {
                ForEach(rules.words) { word in
                    Picker(word.text, selection: Binding(
                        get: { word.treatment },
                        set: { choice in
                            var changed = word
                            changed.treatment = choice
                            model.update { $0.shield.setWord(changed) }
                        })) {
                        ForEach(ShieldTreatment.allCases) { Text($0.label).tag($0) }
                    }
                }
                .onDelete { offsets in
                    let ids = offsets.map { rules.words[$0].id }
                    model.update { vault in ids.forEach { vault.shield.deleteWord($0) } }
                }
                if rules.words.count < ShieldRules.maxWords {
                    AddRow("Such as a street, a school or an employer", text: $newWord, addLabel: "Add the word", wraps: true,
                           fieldLabel: "Your own word") {
                        let word = ShieldWord(text: newWord)
                        guard word.text.count >= 2 else { return }
                        model.update { $0.shield.setWord(word) }
                        newWord = ""
                    }
                }
            } header: {
                SectionHeader("Your own words")
            }
            .lookRows()

            Section {
                Toggle("Check with Apple's on-device model", isOn: Binding(
                    get: { rules.checksWithModel },
                    set: { on in model.update { $0.shield.checksWithModel = on } }))
            } footer: {
                FooterText("It looks for names and places your list can't know, on this device, before each question goes. If it can't finish, Inglenook checks the words itself. Your own question then goes. Where your calendar or someone else's words go with it, you see it first and tap Send. With this off, only the lists above are used, so someone else's name in a question may go.")
            }
            .lookRows()
        }
        .pushedTitle("What is taken out")
        .lookPage()
    }
}
