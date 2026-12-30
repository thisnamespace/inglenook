import InglenookCore
import SwiftUI

/// Settings, Connections, Company logos: the switch, every site it asks, and how the list is getting on.
struct CompanyLogosView: View {
    @Environment(AppModel.self) private var model

    private static var facts: [String] {
        [
            "Asking for the logo of one shop would say you use it. So Inglenook never does that: it asks for the whole of one list of \(KnownPlaces.all.count) well-known UK companies, in the same order for everybody, whether you've been to any of them or not.",
            "Each logo comes from that company's own site: the icon it puts there for a phone's Home Screen or a browser. If that isn't there, Inglenook reads the site's home page to see where its icon is.",
            "Each company sees that somebody's Inglenook asked for its icon, and this device's internet address, as any website does. It isn't told your name, what you bought, or that you have a statement. No cookies are sent or kept, and a site that says no is left alone.",
            "Matching a payment to a company is done on this device, with this switched off too.",
            "The logos are drawn again small and sealed in a file on this device, in no backup. It's the same list for everyone, so bills can show a logo while money is locked.",
            "Some companies' sites won't answer an app, or have no icon that's clear enough. Those keep their symbol or first letters.",
            "Switching this off deletes the logos."
        ]
    }

    var body: some View {
        let on = model.vault.companyLogosOn
        Form {
            if model.offersLogoDownload {
                offered(on)
            } else {
                // The logos came with the app: all that is left is to delete the ones got before.
                Section {
                    Text("This copy of Inglenook came with the logos, so it asks nobody for them.")
                    if on {
                        Button("Delete the ones it got before", role: .destructive) { Task { await model.setGrant(.off, for: .companyLogos) } }
                            .accessibilityIdentifier("company-logos-delete")
                    }
                }
                .lookRows()
            }
        }
        .pushedTitle("Company logos")
        .lookPage()
    }

    @ViewBuilder private func offered(_ on: Bool) -> some View {
        Section {
            Toggle("Company logos", isOn: Binding(
                get: { on },
                set: { on in
                    Task {
                        await model.setGrant(Grant(access: on ? .read : .off), for: .companyLogos)
                        if on { model.askForCompanyLogos() }
                    }
                }))
                .accessibilityIdentifier("company-logos")
            NavigationLink { CompanyLogosListView() } label: { ValueRow("Every site it asks", value: "\(KnownPlaces.all.count)") }
                .accessibilityIdentifier("company-logos-sites")
            HowThisWorksLink("What the companies learn", paragraphs: Self.facts)
        } footer: {
            FooterText("Off until you switch it on. It then gets the logos of \(KnownPlaces.all.count) well-known UK companies, each from its own site. It's the same list for everyone, so nothing says where you spend. Without it, every place still has a symbol or its first letters.")
        }
        .lookRows()
        if on { list(model.vault.companyLogos) }
    }

    private func list(_ state: CompanyLogosState?) -> some View {
        let shelf = model.companyLogoShelf
        return Section {
            if let done = shelf.done {
                ProgressView(value: Double(min(done, shelf.asking)), total: Double(max(shelf.asking, 1))) { Text("Getting the logos") }
                    .accessibilityValue("\(done) of \(shelf.asking)")
            } else {
                if let state, let last = state.lastAsked {
                    Text(CompanyLogos.got(state.count))
                    ValueRow("Last asked", value: last.formatted(date: .abbreviated, time: .omitted))
                }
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
            if state != nil {
                Toggle("Use mobile data", isOn: Binding(get: { state?.usesMobileData == true }, set: { model.setLogosUseMobileData($0) }))
                    .disabled(shelf.isRunning)
                    .accessibilityIdentifier("company-logos-mobile")
            }
        } header: {
            SectionHeader("The list")
        } footer: {
            FooterText("Keep Inglenook open while it gets them, for a few minutes. It uses Wi-Fi unless you allow mobile data. It never asks again by itself. The logos belong to their companies.")
        }
        .lookRows()
    }
}

/// Every site Company logos may ask, by name, in the order they are asked. The same in every copy of Inglenook.
struct CompanyLogosListView: View {
    var body: some View {
        List {
            Section {
                ForEach(KnownPlaces.all) { ValueRow($0.name, value: $0.domain) }
            } footer: {
                FooterText("Each is asked only for its icon and, if need be, its home page, and only while Company logos is on.")
            }
            .lookRows()
        }
        .pushedTitle("Every site it asks")
        .lookPage()
    }
}

/// On Money, and Months and budgets, the way to the switch. Not there in a build that came with the logos.
struct CompanyLogosLink: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.offersLogoDownload {
            Section {
                NavigationLink { CompanyLogosView() } label: { ValueRow("Company logos", value: model.vault.companyLogosOn ? "On" : "Off") }
                    .accessibilityIdentifier("money-company-logos")
            }
            .lookRows()
        }
    }
}

/// Settings, Privacy, What Inglenook knows: the logos in one line, and the pictures and photos chosen for places, to delete (rule 6).
struct CompanyLogosKnownSection: View {
    @Environment(AppModel.self) private var model
    @State private var problem: String?

    var body: some View {
        let state = model.vault.companyLogos, looks = model.placeLooks, chosen = looks?.byPlace.count ?? 0, lookedFor = looks?.lookedFor.count ?? 0
        if state != nil || looks != nil {
            Section {
                if let state {
                    NavigationLink { CompanyLogosView() } label: { ValueRow("Company logos", value: "\(state.count)") }
                    Button("Delete the logos", role: .destructive) { Task { await model.setGrant(.off, for: .companyLogos) } }
                }
                if chosen > 0 { ValueRow("Places with a picture you chose", value: "\(chosen)") }
                if lookedFor > 0 { ValueRow("Places whose logo was looked for", value: "\(lookedFor)") }
                if chosen > 0 || lookedFor > 0 {
                    Button("Put those back as they were", role: .destructive) {
                        do { try model.clearPlaceLooks() } catch { problem = error.localizedDescription }
                    }
                }
                if looks?.usesPhotos == true { PlacePhotosToggle() }
                if let problem { NoticeRow(problem, kind: .problem) }
            } header: {
                SectionHeader("Logos and pictures for places")
            } footer: {
                FooterText("The logos are of a fixed list, the same for everyone, and say nothing about you. A picture or photo you chose, or a logo from a site you allowed, names the place, so it's behind the money lock, and switching photos off deletes the photos. No AI sees these, and none goes to your family or another device.")
            }
            .lookRows()
        }
    }
}
