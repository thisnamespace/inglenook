import InglenookCore
import SwiftUI

/// Settings, Connections, Company logos: the switch, the person's own Logo.dev key, and how the list is getting on.
struct CompanyLogosView: View {
    @Environment(AppModel.self) private var model
    @State private var typed = ""
    @State private var problem: String?
    @FocusState private var typing: Bool

    private static var facts: [String] {
        [
            "Asking for the logo of one shop would say you use it. So Inglenook never does that by itself: it asks for the whole of one list of \(KnownPlaces.all.count) well-known UK companies, in the same order for everybody, whether you've been to any of them or not.",
            "Logo.dev learns that someone with your key wanted the list. It isn't told your name, what you bought, or that you have a statement.",
            "Matching a payment to a company is done on this device, with this switched off too.",
            "The logos are sealed in a file on this device, in no backup. It's the same for everyone who has the list, so bills can show a logo while money is locked.",
            "Your key is sealed in Inglenook's vault and goes only to Logo.dev. Make one just for this, and delete it on Logo.dev's website if you stop. Logo.dev's advice to people who publish apps is to keep a secret key out of them: yours is never in the app, only on your own device.",
            "Each logo uses 2 of your Logo.dev credits. When this was written, a free account's monthly credits covered the whole list once.",
            "Switching this off deletes the logos, the key and any logo you looked up."
        ]
    }

    var body: some View {
        let on = model.vault.companyLogosOn, state = model.vault.companyLogos
        Form {
            Section {
                Toggle("Company logos", isOn: Binding(
                    get: { on },
                    set: { on in Task { await model.setGrant(Grant(access: on ? .read : .off), for: .companyLogos) } }))
                    .accessibilityIdentifier("company-logos")
                HowThisWorksLink("What Logo.dev learns", paragraphs: Self.facts)
                ForEach(ConnectorManifest.manifest(for: .companyLogos).hosts, id: \.self) { AddressRow("Goes to", address: $0) }
            } footer: {
                FooterText("Off until you switch it on. It gets the logos of \(KnownPlaces.all.count) well-known UK companies, the same list for everyone, so nothing says where you spend. Without it, every place still has a symbol or its first letters.")
            }
            .lookRows()
            if on {
                if model.companyLogosHaveKey { list(state) } else { key }
            }
        }
        .pushedTitle("Company logos")
        .lookPage()
    }

    private var key: some View {
        Section {
            SecureField("Logo.dev secret key", text: $typed)
                .plainInput()
                .focused($typing)
                .accessibilityIdentifier("company-logos-key")
            Button("Save the key and get the logos") {
                do {
                    try model.setLogoKey(typed)
                    typed = ""
                    typing = false
                    problem = nil
                } catch {
                    problem = (error as? CompanyLogos.KeyProblem)?.message ?? error.localizedDescription
                }
            }
            .disabled(typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            if let problem { NoticeRow(problem, kind: .problem) }
            if let page = URL(string: CompanyLogos.keysPage) { Link("Get a key from Logo.dev", destination: page) }
        } header: {
            SectionHeader("Your key")
        } footer: {
            FooterText("Logo.dev needs an account of your own, which is free for this. Copy the secret key, which starts with sk_.")
        }
        .lookRows()
    }

    private func list(_ state: CompanyLogosState?) -> some View {
        let shelf = model.companyLogoShelf
        return Section {
            if let done = shelf.done {
                ProgressView(value: Double(min(done, shelf.asking)), total: Double(max(shelf.asking, 1))) { Text("Getting the logos") }
                    .accessibilityValue("\(done) of \(shelf.asking)")
            } else {
                ValueRow("Logos kept", value: "\(state?.count ?? 0)")
                if let last = state?.lastAsked { ValueRow("Last asked", value: last.formatted(date: .abbreviated, time: .omitted)) }
                if state?.lastAsked == nil {
                    Button("Get the logos", systemImage: "arrow.down.circle") { model.askForCompanyLogos() }
                } else if let left = state?.left, left > 0 {
                    Button("Carry on with the last \(left)", systemImage: "arrow.down.circle") { model.askForCompanyLogos() }
                        .accessibilityIdentifier("company-logos-carry-on")
                }
                if state?.lastAsked != nil, state?.mayAskAgain(now: Date()) == true {
                    Button("Get the whole list again", systemImage: "arrow.clockwise") { model.askForCompanyLogos(again: true) }
                }
            }
            if let problem = shelf.problem { NoticeRow(problem, kind: .problem) }
            if !shelf.isRunning { Button("Use another key", systemImage: "key") { model.removeLogoKey() } }
            if let site = URL(string: CompanyLogos.site) { Link("Logos provided by Logo.dev", destination: site) }
        } header: {
            SectionHeader("The list")
        } footer: {
            FooterText("Keep Inglenook open while it gets them, for a few minutes. It never asks again by itself, and never for one place by itself. The logos belong to their companies.")
        }
        .lookRows()
    }
}

/// On Months and budgets, the way to the switch.
struct CompanyLogosLink: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Section {
            NavigationLink { CompanyLogosView() } label: { ValueRow("Company logos", value: model.vault.companyLogosOn ? "On" : "Off") }
                .accessibilityIdentifier("money-company-logos")
        }
        .lookRows()
    }
}

/// Settings, What Inglenook knows: the logos in one line, and the pictures chosen for places, to delete (rule 6).
struct CompanyLogosKnownSection: View {
    @Environment(AppModel.self) private var model
    @State private var problem: String?

    var body: some View {
        let state = model.vault.companyLogos, chosen = model.placeLooks?.byPlace.count ?? 0
        if state != nil || chosen > 0 {
            Section {
                if let state {
                    NavigationLink { CompanyLogosView() } label: { ValueRow("Company logos", value: "\(state.count)") }
                    Button("Delete the logos and the Logo.dev key", role: .destructive) { Task { await model.setGrant(.off, for: .companyLogos) } }
                }
                if chosen > 0 {
                    ValueRow("Places with a picture you chose", value: "\(chosen)")
                    Button("Put those back as they were", role: .destructive) {
                        do { try model.clearPlaceLooks() } catch { problem = error.localizedDescription }
                    }
                }
                if let problem { NoticeRow(problem, kind: .problem) }
            } header: {
                SectionHeader("Logos and pictures for places")
            } footer: {
                FooterText("The logos are of a fixed list, the same for everyone, and say nothing about you. A picture you chose or looked up names the place, so it's behind the money lock. No AI sees these, and none goes to your family or another device.")
            }
            .lookRows()
        }
    }
}
