import InglenookCore
import SwiftUI

/// The way in to the family's settings, from Family and from What Inglenook knows. Nothing shows where
/// family isn't available.
struct FamilySettingsLinkSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.familySettingsAvailable {
            Section {
                NavigationLink("Family settings") { FamilySettingsView() }
            } footer: {
                FooterText("Shops, rewards, week names and a few more, set once for every adult's phone.")
            }
            .lookRows()
        }
    }
}

/// Settings, People and invites, Family settings: each one the family may share, who changed it last and when, with
/// Undo, and what this phone does with it.
struct FamilySettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Form {
            if model.familySettingsAvailable {
                Section {
                    Text(FamilySettingWords.footer).fixedSize(horizontal: false, vertical: true)
                }
                .lookRows()
                ForEach(FamilySettingKey.allCases) { FamilySettingSection(key: $0) }
            }
        }
        .navigationTitle("Family settings")
        .lookPage()
    }
}

private struct FamilySettingSection: View {
    @Environment(AppModel.self) private var model
    let key: FamilySettingKey
    @State private var problem: String?
    @State private var working = false

    var body: some View {
        let replica = model.vault.family?.replica
        let shown = replica?.familySetting(key)
        let standing = model.vault.familySettingStanding(key)
        Section {
            if replica?.familySettingIsNewer(key) == true {
                NoticeRow("This was changed on a newer version of Inglenook. Update Inglenook to see it.")
            } else {
                if let shown {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(FamilySettingLines.lines(of: shown.setting.value, members: replica?.members ?? []), id: \.self) { line in
                            Text(line).fixedSize(horizontal: false, vertical: true)
                        }
                        Text(FamilySettingLines.changed(shown))
                            .font(.footnote)
                            .foregroundStyle(Brand.inkMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                } else {
                    Text("Not set for the family").foregroundStyle(Brand.inkMuted)
                }
                here(standing)
                if shown != nil {
                    Button("Undo the last change") { send { await model.undoFamilySetting(key) } }
                        .accessibilityLabel("Undo the last change to \(key.title)")
                        .disabled(working)
                }
            }
            if let problem { NoticeRow(problem, kind: .problem) }
        } header: {
            SectionHeader(key.title)
        }
        .lookRows()
    }

    /// What this phone uses, and what can be done about it.
    @ViewBuilder private func here(_ standing: FamilySettingStanding) -> some View {
        switch standing {
        case .notShared:
            if model.vault.hasSetting(key) { shareButton("Share this phone's") }
        case .fromFamily:
            NoticeRow("This phone uses it.")
            if model.vault.keepsOwnSetting(key) {
                Button("Go back to this phone's own") { model.useOwnSetting(key) }
                Button("Forget this phone's own", role: .destructive) { model.forgetOwnSetting(key) }
            }
        case .yours:
            NoticeRow("This phone has its own.")
            Button("Use the family's") { model.useFamilySetting(key) }
            shareButton("Make this phone's the family's")
        case .offered:
            NoticeRow("Using it only fills in the address on this phone. It connects nothing: you still add a token of your own in Family, Shopping list, Add by voice.")
            Button("Use this address") { problem = model.takeFamilyHomeAddress() }
            if model.vault.hasSetting(key) { shareButton("Make this phone's the family's") }
        }
    }

    private func shareButton(_ title: String) -> some View {
        Button(title) { send { await model.shareFamilySetting(key) } }
            .accessibilityLabel("\(title): \(key.title)")
            .disabled(working)
    }

    private func send(_ step: @escaping @MainActor () async -> String?) {
        working = true
        Task {
            problem = await step()
            working = false
        }
    }
}

/// Beside a setting: that it came from the family, or that the family has another. Nothing shows for one
/// the family hasn't set, or where family isn't available.
struct FamilySettingNote: View {
    @Environment(AppModel.self) private var model
    let key: FamilySettingKey
    init(_ key: FamilySettingKey) { self.key = key }

    var body: some View {
        if model.familySettingsAvailable, let shown = model.vault.family?.replica?.familySetting(key) {
            switch model.vault.familySettingStanding(key) {
            case .fromFamily: NoticeRow("From the family. \(FamilySettingLines.changed(shown)) Change it here and it's this phone's own.")
            case .yours: NoticeRow("This phone's own. The family has another, in Settings, People and invites.")
            case .notShared, .offered: EmptyView()
            }
        }
    }
}

/// Where Home Assistant is connected: the family's address, to fill in with a tap. The token is still
/// this phone's to add.
struct FamilyHomeAddressOffer: View {
    @Environment(AppModel.self) private var model
    let fill: (String) -> Void
    @State private var problem: String?
    init(fill: @escaping (String) -> Void) { self.fill = fill }

    var body: some View {
        if model.familySettingsAvailable, let shown = model.vault.family?.replica?.familySetting(.homeAddress),
           case .homeAddress(let shared) = shown.setting.value {
            NoticeRow("From the family: \(shared.address). \(FamilySettingLines.changed(shown))")
            Button("Use this address") {
                problem = model.takeFamilyHomeAddress()
                if problem == nil { fill(shared.address) }
            }
            if let problem { NoticeRow(problem, kind: .problem) }
        }
    }
}

/// A family setting in words.
private enum FamilySettingLines {
    /// "Changed by Sam, 14 January at 18:02."
    static func changed(_ shown: FamilySettingShown) -> String {
        let who = shown.byMe ? "Changed by you" : "Changed by \(shown.changedBy)"
        guard let at = shown.at else { return who + "." }
        return "\(who), \(at.formatted(.dateTime.day().month(.wide).hour().minute()))."
    }

    static func lines(of value: FamilySettingValue, members: [FamilyMember]) -> [String] {
        func name(_ id: UUID) -> String { members.first { $0.id == id }?.name ?? "Someone who has left" }
        switch value {
        case .homeAddress(let shared):
            return [shared.address]
        case .shops(let shops):
            guard !shops.shops.isEmpty else { return ["No shops"] }
            return [shops.shops.map(\.name).formatted()] + shops.rules.map {
                ShopRule(subject: $0.subject, value: $0.value, shops: [$0.shop]).line
            }
        case .cupboard(let staples):
            return [staples.isEmpty ? "Nothing" : staples.formatted()]
        case .starChildren(let stars):
            guard stars.on else { return ["Chore stars off"] }
            return [stars.children.isEmpty ? "Chore stars on, for no one yet" : stars.children.map(name).formatted()]
        case .rewards(let rewards):
            guard !rewards.isEmpty else { return ["No rewards"] }
            return rewards.sorted { ($0.stars, $0.name) < ($1.stars, $1.name) }.map {
                "\($0.name): \(StarWords.count($0.stars)), \($0.childID.map(name) ?? "for anyone")"
            }
        case .choreStars(let values):
            let more = values.values.filter { $0 > 1 }.count
            return [more == 0 ? "Every chore is worth 1 star" : more == 1 ? "1 chore is worth more than 1 star" : "\(more) chores are worth more than 1 star"]
        case .weekNames(let cycle):
            return [cycle.on ? cycle.names.formatted() : "Off"]
        }
    }
}
