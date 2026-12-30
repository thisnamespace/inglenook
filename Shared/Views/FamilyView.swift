import InglenookCore
import SwiftUI

/// Settings, Devices and family, Family (stage 3, switched off in this build): start a family or join
/// one from an invite, compare the 40-digit safety code, let a device in by typing the last ten of
/// its digits, ask who is who on this phone, answer requests from the other adult, and leave or stop.
/// Nothing of the family's is shown until this phone is approved.
struct FamilyView: View {
    @Environment(AppModel.self) private var model
    @State private var problem: String?
    @State private var clearingGone = false

    private var family: FamilyState? { model.vault.family }

    var body: some View {
        Form {
            if !FamilyState.mayUseICloud(policy: model.vault.policy) {
                Section {
                    Text("Family is switched off. When it's on, the adults in your family share members, chores, requests and, if you both choose, meals, sealed with your family's own keys and sent through iCloud.")
                        .fixedSize(horizontal: false, vertical: true)
                    // Only in a build that lets families sync, so someone who tapped an invite can carry on here.
                    if ConnectorManifest.manifest(for: .family).isSwitchable {
                        Button("Switch on Family") {
                            var grant = model.vault.policy.grant(for: .family)
                            grant.access = .read
                            Task { await model.setGrant(grant, for: .family) }
                        }
                    }
                }
                .lookRows()
            } else if let notice = family?.endedNotice {
                Section {
                    Text(notice).fixedSize(horizontal: false, vertical: true)
                    Button("OK") { model.forgetEndedFamily() }
                }
                .lookRows()
            } else if family?.replica == nil {
                FamilyStartSection(problem: $problem)
            } else if family?.phase == .joining {
                FamilyJoiningSection(problem: $problem)
            } else {
                if model.familyActivity.invite != nil {
                    Section {
                        NoticeRow("You opened an invite, but this phone is already in a family. To join the other one, leave this one first.", kind: .note)
                        Button("Forget the invite") { model.familyActivity.invite = nil }
                    }
                    .lookRows()
                }
                FamilyMemberSections(problem: $problem)
            }
            if let gone = family?.spaceGoneNotice {
                Section {
                    NoticeRow(gone, kind: .warning)
                    Button("Clear it now", role: .destructive) { clearingGone = true }
                }
                .lookRows()
                .confirmationDialog("Clear what the family shared?", isPresented: $clearingGone, titleVisibility: .visible) {
                    Button("Clear it now", role: .destructive) { model.clearGoneFamily() }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("It goes from this device. What you entered yourself stays.")
                }
            }
            if let waiting = family?.keysNotice {
                Section { NoticeRow(waiting, kind: .note) }.lookRows()
            }
            if let problem {
                Section { NoticeRow(problem, kind: .problem) }.lookRows()
            }
        }
        .navigationTitle("Family")
        .lookPage()
    }
}

// MARK: Starting and joining

/// No family on this phone: join from an invite, or start one.
private struct FamilyStartSection: View {
    @Environment(AppModel.self) private var model
    @Binding var problem: String?
    @State private var name = ""
    /// Which one in People this is, when nobody has said yet.
    @State private var me: FamilyProfile.ID?
    @State private var colour: FamilyColour = .teal
    @State private var working = false

    var body: some View {
        Group {
            if model.familyActivity.invite != nil {
                Section {
                    nameRows
                    Button("Join the family") {
                        Task { await run { await model.joinFamily(name: trimmed, deviceName: deviceName) } }
                    }
                    .disabled(trimmed.isEmpty || working)
                } header: {
                    SectionHeader("You've been invited")
                } footer: {
                    FooterText("Joining asks the family's phones to let this one in. You'll both see a code to compare before anything is shared.")
                }
                .lookRows()
            } else {
                FamilyPasteInviteSection(problem: $problem)
                Section {
                    nameRows
                    FamilyColourPicker(colour: $colour)
                    Button("Start a family") {
                        Task { await run { await model.startFamily(name: trimmed, colour: colour, deviceName: deviceName) } }
                    }
                    .disabled(trimmed.isEmpty || working)
                } header: {
                    SectionHeader("Start a family")
                } footer: {
                    FooterText("You'll invite the other adults by Messages or Mail. Children are added by name, with no phone. Profiles, allergies, ages, health details, gift ideas, your memory and anything marked Only me are never shared.")
                }
                .lookRows()
            }
        }
        // "Me" is only what Inglenook called an empty page, so it is never the family's name for anyone.
        .onAppear { if name.isEmpty { name = model.vault.chosenOwner?.name ?? "" } }
    }

    /// Someone in People already is picked, and only somebody new is typed.
    @ViewBuilder private var nameRows: some View {
        let people = model.vault.chosenOwner == nil ? model.vault.ownerChoices : []
        if !people.isEmpty {
            Picker("Which one are you?", selection: $me) {
                Text("Someone else").tag(FamilyProfile.ID?.none)
                ForEach(people) { Text($0.name).tag(FamilyProfile.ID?.some($0.id)) }
            }
            .tint(Brand.inkMuted)
        }
        if people.isEmpty || me == nil { TextField("Your name", text: $name) }
    }

    private var trimmed: String {
        if let me, let person = model.vault.profiles.profile(me) { return person.name }
        return name.trimmingCharacters(in: .whitespacesAndNewlines)
    }
    private var deviceName: String { "\(trimmed)'s \(AppModel.familyDeviceKind)" }

    private func run(_ step: () async -> String?) async {
        working = true
        problem = await model.sayWhoIAm(me, named: trimmed)
        if problem == nil { problem = await step() }
        working = false
    }
}

/// Waiting to be let in: the code to compare with the other phone.
private struct FamilyJoiningSection: View {
    @Environment(AppModel.self) private var model
    @Binding var problem: String?
    @State private var confirmingStop = false

    var body: some View {
        Section {
            if let code = model.vault.family?.safetyCode {
                SafetyCodeText(code: code)
                Button("The codes match") { Task { problem = await model.confirmFamilyCode(code) } }
                Button("Sync now") { Task { await model.syncFamily() } }
                    .disabled(model.familyActivity.syncing)
            } else {
                Text("Reaching the family. This takes a moment.").foregroundStyle(Brand.inkMuted)
                Button("Try again") { Task { await model.syncFamily() } }
                    .disabled(model.familyActivity.syncing)
            }
            Button("Stop joining", role: .destructive) { confirmingStop = true }
                .disabled(model.familyActivity.syncing)
        } header: {
            SectionHeader("Compare the code")
        } footer: {
            FooterText("The phone that lets you in shows the first six groups of this code. Compare them side by side or on FaceTime, and read out the last two for them to type. Tap The codes match only if all six are the same. If they aren't, don't join: someone else may be in the way.")
        }
        .lookRows()
        .confirmationDialog("Stop joining?", isPresented: $confirmingStop, titleVisibility: .visible) {
            Button("Stop joining", role: .destructive) { Task { problem = await model.leaveFamily() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("To ask again, open the invite again or paste its link. You may need a new one.")
        }
    }
}

/// The colours a member can have.
struct FamilyColourPicker: View {
    @Binding var colour: FamilyColour

    var body: some View {
        Picker("Colour", selection: $colour) {
            ForEach(FamilyColour.allCases, id: \.self) { colour in
                Label(colour.rawValue.capitalized, systemImage: "circle.fill")
                    .foregroundStyle(colour.swatch)
                    .tag(colour)
            }
        }
    }
}

extension FamilyColour {
    var swatch: Color {
        switch self {
        case .red: .red
        case .orange: .orange
        case .yellow: .yellow
        case .green: .green
        case .mint: .mint
        case .teal: .teal
        case .cyan: .cyan
        case .blue: .blue
        case .indigo: .indigo
        case .purple: .purple
        case .pink: .pink
        case .brown: .brown
        }
    }
}

// MARK: In the family

private struct FamilyMemberSections: View {
    @Environment(AppModel.self) private var model
    @Binding var problem: String?
    #if !os(macOS)
    @State private var gettingInvite = false
    /// Said under the button, where the person is looking.
    @State private var inviteProblem: String?
    @State private var ready: FamilyInvite?
    #endif
    @State private var childName = ""
    /// Children in People, and people on the list to match, whose tick was taken off.
    @State private var leftOut: Set<UUID> = []
    @State private var removing: FamilyMember?
    @State private var confirmingLeave = false
    @State private var confirmingKeys = false

    private var replica: FamilyReplica? { model.vault.family?.replica }

    var body: some View {
        ForEach(model.vault.family?.pendingJoins ?? []) { join in
            FamilyApproveSection(join: join, problem: $problem)
        }
        requests
        people
        matches
        FamilyMealsChoiceSection()
        FamilyStickersChoiceSection()
        FamilyAimsChoiceSection()
        FamilyFirstsChoiceSection()
        FamilyStoriesChoiceSection()
        FamilyChatChoiceSection()
        FamilySettingsLinkSection()
        FamilyAIKeyLinkSection()
        invite
        sync
        leave
    }

    // MARK: Requests

    @ViewBuilder private var requests: some View {
        let waiting = model.familyRequests
        if !waiting.isEmpty {
            Section {
                ForEach(waiting) { request in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(model.sentence(for: request.action)).fixedSize(horizontal: false, vertical: true)
                        Text(request.forName.map { "From \(request.fromName), for \($0)" } ?? "From \(request.fromName)")
                            .font(.footnote).foregroundStyle(Brand.inkMuted)
                        HStack {
                            Button("Add") {
                                Task {
                                    let result = await model.addFamilyRequest(request.id)
                                    problem = result.refused ? result.message : nil
                                }
                            }
                                .buttonStyle(.borderedProminent)
                            Button("Decline") { Task { problem = await model.declineFamilyRequest(request.id) } }
                                .buttonStyle(.bordered)
                        }
                    }
                }
            } header: {
                SectionHeader("Asked by your family")
            } footer: {
                FooterText("Nothing is added until you tap Add, whatever your choices for changes say.")
            }
            .lookRows()
        }
    }

    // MARK: People

    @ViewBuilder private var people: some View {
        Section {
            ForEach(replica?.members ?? []) { member in
                HStack {
                    Image(systemName: "circle.fill").foregroundStyle(member.colour.swatch).accessibilityHidden(true)
                    VStack(alignment: .leading) {
                        Text(member.id == replica?.memberID ? "\(member.name) (you)" : member.name)
                        Text(member.role == .child ? "Child" : member.devices.map(\.name).joined(separator: ", "))
                            .font(.footnote).foregroundStyle(Brand.inkMuted)
                    }
                    Spacer()
                    if mayRemove(member) {
                        Button("Remove") { removing = member }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Remove \(member.name)")
                    }
                }
            }
            // The children in People already, by name, and a field for one who isn't.
            let children = model.familyChildrenToOffer
            ForEach(children) { child in
                TickRow(title: child.name, line: "In People on this phone", isOn: !leftOut.contains(child.id)) { flip(child.id) }
                    .accessibilityIdentifier("family-child-\(child.name)")
            }
            let chosen = children.filter { !leftOut.contains($0.id) }
            if !chosen.isEmpty {
                Button(chosen.count == 1 ? "Add \(chosen[0].name)" : "Add \(chosen.count) children") {
                    Task { problem = await model.addFamilyChildren(chosen.map(\.id)) }
                }
                .accessibilityIdentifier("family-add-children")
            }
            AddRow(children.isEmpty ? "Child's name" : "Another child's name", text: $childName, addLabel: "Add child") {
                let name = childName
                Task {
                    problem = await model.addFamilyChild(name: name)
                    if problem == nil { childName = "" }
                }
            }
        } header: {
            SectionHeader("People")
        } footer: {
            FooterText("Children have no phone in the family. They show on every adult's phone.")
        }
        .lookRows()
        .confirmationDialog("Remove \(removing?.name ?? "")?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            titleVisibility: .visible) {
            Button("Remove", role: .destructive) {
                guard let member = removing else { return }
                removing = nil
                Task { problem = await model.removeFromFamily(member.id) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(removing?.role == .child ? "They go from every adult's phone." : FamilyRules.removeWarning + model.familyKeyLeavingNote)
        }
    }

    private func flip(_ id: UUID) {
        if leftOut.contains(id) { leftOut.remove(id) } else { leftOut.insert(id) }
    }

    private func mayRemove(_ member: FamilyMember) -> Bool {
        guard member.id != replica?.memberID else { return false }
        return member.role == .child || replica?.isOrganiser == true
    }

    // MARK: Who is who on this phone

    @ViewBuilder private var matches: some View {
        let open = FamilyMatch.toAnswer(model.familyMatches, profiles: model.vault.profiles)
        let chosen = open.together.filter { !leftOut.contains($0.member.id) }
        let children = replica?.children ?? []
        let notes = FamilyAllergies.notes(children: children, profiles: model.vault.profiles)
        if !open.together.isEmpty || !open.singly.isEmpty || !notes.isEmpty {
            Section {
                // One list, all ticked, and one yes. Nobody is linked until it is tapped.
                ForEach(open.together) { suggestion in
                    TickRow(title: suggestion.member.name, line: here(suggestion), isOn: !leftOut.contains(suggestion.member.id)) { flip(suggestion.member.id) }
                        .accessibilityIdentifier("family-match-\(suggestion.member.name)")
                }
                if !chosen.isEmpty {
                    Button(chosen.count == 1 ? "Yes, that's right" : "Yes to all \(chosen.count)") { problem = model.acceptFamilyMatches(chosen) }
                        .accessibilityIdentifier("family-match-all")
                }
                // Only where a name could be more than one person here.
                ForEach(open.singly) { suggestion in
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Who is \(suggestion.member.name) in the family?").fixedSize(horizontal: false, vertical: true)
                        ForEach(FamilyMatch.alike(suggestion.member, in: model.vault.profiles)) { person in
                            Button("\(person.name), \(person.stage.label.lowercased())") { problem = model.linkFamilyMember(suggestion.member, to: person.id) }
                                .buttonStyle(.bordered)
                        }
                        Button("Someone else, to add") { problem = model.addFamilyMemberToPeople(suggestion.member) }
                            .buttonStyle(.bordered)
                    }
                }
                ForEach(notes, id: \.self) { NoticeRow($0, kind: .warning) }
            } header: {
                SectionHeader("On this phone")
            } footer: {
                FooterText(FamilyAllergies.afterJoining)
            }
            .lookRows()
        }
    }

    private func here(_ suggestion: FamilyMatchSuggestion) -> String {
        guard case .same(let id) = suggestion.proposal, let person = model.vault.profiles.profile(id) else { return "Not on this phone yet, so added to People" }
        return id == model.vault.profiles.owner ? "You, on this phone" : "The same as \(person.name) on this phone"
    }

    // MARK: Invite

    private static let inviteFooter = "Add the other adult by the email or number their Apple Account uses, then send it by Messages or Mail, or copy the link. The link lets no one else in. You both compare a code before anything is shared."

    #if os(macOS)
    @ViewBuilder private var invite: some View {
        if let invite = model.familyInvite {
            Section {
                ShareLink(item: invite, preview: SharePreview("Join our family in Inglenook")) {
                    Label("Invite an adult", systemImage: "person.badge.plus")
                }
            } footer: {
                FooterText(Self.inviteFooter)
            }
            .lookRows()
        }
    }
    #else
    @ViewBuilder private var invite: some View {
        if model.mayInviteToFamily {
            Section {
                Button("Invite an adult", systemImage: "person.badge.plus") { Task { await getInvite() } }
                    .disabled(gettingInvite)
                    .accessibilityIdentifier("family-invite")
                if gettingInvite { ProgressView("Getting the invite ready") }
                if let inviteProblem { NoticeRow(inviteProblem, kind: .problem) }
            } footer: {
                FooterText(Self.inviteFooter)
            }
            .lookRows()
            .sheet(item: $ready) { invite in
                FamilyShareSheet(invite: invite) { problem = $0 }.ignoresSafeArea()
            }
        }
    }

    private func getInvite() async {
        gettingInvite = true
        problem = nil
        inviteProblem = nil
        switch await model.prepareFamilyInvite() {
        case .success(let invite): ready = invite
        case .failure(let why): inviteProblem = why.words
        }
        gettingInvite = false
    }
    #endif

    // MARK: Sync

    @ViewBuilder private var sync: some View {
        Section {
            if let synced = model.vault.family?.lastSynced {
                ValueRow("Last in step", value: synced.formatted(date: .abbreviated, time: .shortened))
            }
            if let waiting = replica?.waitingToSend, waiting > 0 {
                ValueRow("Waiting to send", value: "\(waiting)")
            }
            if let note = replica?.updateNote { NoticeRow(note, kind: .note) }
            if let offline = model.familyActivity.problem { NoticeRow(offline, kind: .warning) }
            Button("Sync now") { Task { await model.syncFamily() } }
                .disabled(model.familyActivity.syncing)
            Button("Change the family's keys") { confirmingKeys = true }
        } header: {
            SectionHeader("iCloud")
        } footer: {
            FooterText("Everything is sealed on this phone with your family's own keys. Apple sees how much and when, never what. Each sync is in the Sent log.")
        }
        .lookRows()
        .confirmationDialog("Change the family's keys?", isPresented: $confirmingKeys, titleVisibility: .visible) {
            Button("Change keys") { Task { problem = await model.changeFamilyKeys() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(FamilyRules.changeKeysNote)
        }
    }

    // MARK: Leaving

    @ViewBuilder private var leave: some View {
        let organiser = model.vault.family?.isOrganiser == true
        Section {
            Button(organiser ? "Stop the family" : "Leave the family", role: .destructive) { confirmingLeave = true }
        }
        .lookRows()
        .confirmationDialog(organiser ? "Stop the family?" : "Leave the family?", isPresented: $confirmingLeave, titleVisibility: .visible) {
            Button(organiser ? "Stop the family" : "Leave", role: .destructive) { Task { problem = await model.leaveFamily() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text((organiser ? FamilyRules.stopWarning : FamilyRules.removeWarning) + model.familyKeyLeavingNote)
        }
    }
}

/// "Alex's iPhone wants to join": six groups to compare, the last two to type, then who they are.
private struct FamilyApproveSection: View {
    @Environment(AppModel.self) private var model
    let join: FamilyPendingJoin
    @Binding var problem: String?
    @State private var typed = ""
    /// Said beside the field while the request is here, and in `problem` once it was turned down.
    @State private var refusal: String?
    @State private var adult: UUID?
    @State private var colour: FamilyColour = .blue

    var body: some View {
        Section {
            if let shown = model.vault.family?.replica?.codeToCompare(for: join) {
                SafetyCodeEntry(shown: shown, deviceName: join.details.deviceName, typed: $typed)
            }
            if let refusal { NoticeRow(refusal, kind: .problem) }
            Picker("Who is it", selection: $adult) {
                Text("Someone new: \(join.details.memberName)").tag(UUID?.none)
                ForEach(model.vault.family?.replica?.adults ?? []) { member in
                    Text("Another device of \(member.name)").tag(Optional(member.id))
                }
            }
            if adult == nil { FamilyColourPicker(colour: $colour) }
            Button("Let them in") {
                let approval: FamilyApproval = adult.map { .deviceOf($0) } ?? .newAdult(colour)
                let digits = typed
                // Cleared, so a second tap can't use up another try on the same digits.
                typed = ""
                Task { show(await model.approveFamilyJoin(join, as: approval, typed: digits)) }
            }
            .disabled(!TypedCode.isComplete(typed))
            Button("Turn down", role: .destructive) { Task { problem = await model.declineFamilyJoin(join) } }
        } header: {
            SectionHeader(join.title)
        } footer: {
            FooterText("Compare the six groups with the other phone, side by side or on FaceTime, and ask them to read out the last two. If any differ, turn it down: someone else may be in the way. Five wrong tries at the last ten digits turn it down too.")
        }
        .lookRows()
        .onAppear {
            // Their own other device, such as an iPad, is suggested when the name matches.
            adult = model.vault.family?.replica?.adults.first { $0.name == join.details.memberName }?.id
        }
    }

    private func show(_ words: String?) {
        let waiting = model.vault.family?.pendingJoins.contains { $0.id == join.id } == true
        refusal = waiting ? words : nil
        problem = waiting ? nil : words
        if let words { AccessibilityNotification.Announcement(words).post() }
    }
}
