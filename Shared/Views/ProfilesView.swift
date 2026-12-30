import InglenookCore
import SwiftUI

// Family profiles (roadmap 2.12): kept in the vault, edited here and in What Inglenook knows (rule 6).
// What a brain sees of them is set in Connections, Profiles. Each is one person: their profile, their calendars and
// their place in a linked family (`PeopleList.swift` in InglenookCore).

/// Everyone in Settings, People and invites: one row each, and a field to add someone.
struct ProfilesSection: View {
    @Environment(AppModel.self) private var model
    @State private var newName = ""
    @State private var error: String?

    var body: some View {
        let book = model.vault.profiles
        Section {
            ForEach(book.people) { profile in
                DeletableProfileRow(profile: profile, isOwner: profile.id == book.owner)
                StageQuestionRow(personID: profile.id)
            }
            DeletedProfileRow()
            AddRow("Name", text: $newName, addLabel: "Add person") { add(newName) }
            if let error {
                NoticeRow(error, kind: .problem)
            }
        } header: {
            SectionHeader("Family")
        } footer: {
            FooterText("One page each, for their calendars, food, allergies and likes. Kept on this device. What a brain may see is set in Settings, Connections, Profiles.")
        }
        .lookRows()
        // Below the list, as on To do, so the people come first and adding one by name stays in view.
        AskToBuildSection(build: .person(named: nil))
        StoriesLeftBehindSection()
    }

    private func add(_ name: String) {
        var book = model.vault.profiles
        do {
            try book.addByName(name)
            model.update { $0.profiles = book }
            newName = ""
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// "Is Percy an adult or a child?", beside someone added by name alone, answered in one tap. Until then nothing only for
/// adults is offered for them (`mayBeChild`). Nothing once it is said.
struct StageQuestionRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    let personID: FamilyProfile.ID
    @State private var refused = false

    var body: some View {
        if let person = model.vault.profiles.profile(personID), person.stageSaid == nil {
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
            layout {
                Text("Is \(person.name) an adult or a child?")
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                ForEach(FamilyProfile.Stage.allCases, id: \.self) { stage in
                    // Bordered, so each is a button of its own in the row, and never squeezed by the words.
                    Button(stage.label) { Task { refused = await !model.setStage(stage, for: person.id) } }
                        .buttonStyle(.bordered)
                        .fixedSize()
                        .accessibilityLabel("Say \(person.name) is \(stage == .adult ? "an adult" : "a child")")
                        .accessibilityIdentifier("stage-\(stage.rawValue)-\(person.name)")
                }
            }
            if refused { NoticeRow(OwnerChange.refused, kind: .problem) }
        }
    }
}

/// A profile's row, which opens it. Swiping it away asks first, as the profile's own Delete does,
/// and Undo then puts it back (`DeletedProfileRow`).
struct DeletableProfileRow: View {
    @Environment(AppModel.self) private var model
    let profile: FamilyProfile
    let isOwner: Bool
    @State private var confirmingDelete = false
    @State private var refused = false

    var body: some View {
        NavigationLink {
            ProfileEditor(profileID: profile.id)
        } label: {
            ProfileRow(profile: profile, isOwner: isOwner, calendars: model.vault.calendars(of: profile.id).count)
        }
        // No full swipe, and not a destructive role: either would take the row away before the second tap.
        .swipeActions(allowsFullSwipe: false) {
            Button("Delete") { confirmingDelete = true }
                .tint(.red)
        }
        // An alert, not a confirmation dialog, as Erase is: on an iPhone the dialog opens as a popover
        // with no Cancel (Michael, 29 Dec 2026: the big deletes only).
        .alert("Delete \(profile.name)'s profile?", isPresented: $confirmingDelete) {
            Button("Cancel", role: .cancel) {}
            Button("Delete profile", role: .destructive) {
                Task { if await model.mayDeleteProfile(profile.id) { model.deleteProfile(profile.id) } else { refused = true } }
            }
        } message: {
            Text("Everything in it goes, including what Inglenook learned. You can undo this for a short while. Their name comes off their calendars, which stay as they are."
                 + model.storyStays(profile.id) + model.asksFirst(deleting: profile.id))
        }
        .alert(OwnerChange.refused, isPresented: $refused) { Button("OK", role: .cancel) {} }
    }
}

/// "Deleted Percy's profile", with Undo, under the profiles just after one was swiped away.
struct DeletedProfileRow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let deleted = model.deletedProfile {
            HStack {
                Label(deleted.message, systemImage: "trash")
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button("Undo") { model.undoDeleteProfile(deleted) }
                    .buttonStyle(.borderless)
                    .frame(minWidth: 44, minHeight: 44)
                Button {
                    model.dismissDeletedProfile()
                } label: {
                    Image(systemName: "xmark")
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .tint(.primary)
                .accessibilityLabel("Dismiss")
            }
        }
    }
}

/// One row that adds to the list above it: type, then Return, or the plus button that shows once
/// there is something to add, for when the keyboard covers the list. The button's name is what
/// VoiceOver says, so it reads as the action: "Add person".
struct AddRow: View {
    let prompt: String
    @Binding var text: String
    let addLabel: String
    /// Upright, so a long prompt wraps at large text instead of being cut off.
    var wraps = false
    /// What VoiceOver calls the field, when the prompt is an example and not a name.
    var fieldLabel: String?
    let add: () -> Void

    init(_ prompt: String, text: Binding<String>, addLabel: String, wraps: Bool = false, fieldLabel: String? = nil,
         add: @escaping () -> Void) {
        self.prompt = prompt
        _text = text
        self.addLabel = addLabel
        self.wraps = wraps
        self.fieldLabel = fieldLabel
        self.add = add
    }

    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Group {
                if let fieldLabel {
                    field.accessibilityLabel(fieldLabel)
                } else {
                    field
                }
            }
            .focused($focused)
            .onSubmit(add)
            // A field that wraps takes Return as a new line, so one typed at the end adds instead.
            .onChange(of: text) { _, new in
                guard wraps, new.last?.isNewline == true, !new.dropLast().contains(where: \.isNewline) else { return }
                text = String(new.dropLast())
                if !text.trimmingCharacters(in: .whitespaces).isEmpty { add() }
            }
            if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                // The button is for when the keyboard covers the list, so it puts the keyboard
                // away and what was added shows. Return keeps it, for adding several.
                Button {
                    add()
                    focused = false
                } label: {
                    Image(systemName: "plus.circle.fill")
                        .font(.title2)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                // 44 points to tap, without making the row taller than the ones beside it.
                .padding(.vertical, -10)
                .accessibilityLabel(addLabel)
            }
        }
    }
}

private extension AddRow {
    @ViewBuilder var field: some View {
        if wraps {
            TextField(prompt, text: $text, axis: .vertical)
        } else {
            TextField(prompt, text: $text)
        }
    }
}

/// A profile's name, with whether it's you, whether it's a child, their age and how many calendars are theirs.
struct ProfileRow: View {
    let profile: FamilyProfile
    var isOwner = false
    var calendars = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(profile.name)
            if !summary.isEmpty {
                Text(summary)
                    .font(.footnote)
                    .foregroundStyle(Brand.inkMuted)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var summary: String {
        var parts = [isOwner ? "You" : nil, profile.stageSaid?.label].compactMap { $0 }
        if let age = profile.age(on: Date(), calendar: .current) { parts.append("\(age)") }
        if calendars > 0 { parts.append(calendars == 1 ? "1 calendar" : "\(calendars) calendars") }
        let learned = profile.learnedTags.count
        if learned > 0 { parts.append(learned == 1 ? "1 thing learned" : "\(learned) things learned") }
        return parts.joined(separator: ", ")
    }
}

/// Which profile is you on this device. Your own likes, food and Apple Health link are kept in it.
struct OwnerSection: View {
    @Environment(AppModel.self) private var model
    @State private var asking = false
    @State private var refused = false

    var body: some View {
        let book = model.vault.profiles
        if !book.people.isEmpty {
            Section {
                Picker("You are", selection: Binding(
                    get: { book.ownerProfile?.id },
                    set: { id in if let id { choose(id) } })) {
                    if book.ownerProfile == nil {
                        Text("Not chosen").tag(UUID?.none)
                    }
                    ForEach(book.people) { person in
                        Text(person.name).tag(UUID?.some(person.id))
                    }
                }
                // Drawn again once it has asked, so it shows who you are and not who was tapped.
                .disabled(asking)
                if refused { NoticeRow(OwnerChange.refused, kind: .problem) }
            } header: {
                SectionHeader("You")
            } footer: {
                FooterText("Your own likes, food and Apple Health link are kept in this profile. Inglenook started it as Me: rename it, or pick your own profile. It stays on this device, so a copy opened on someone else's phone doesn't make them you. Once it's you, changing it asks for Face ID, Touch ID or your passcode.")
            }
            .lookRows()
        }
    }

    private func choose(_ id: FamilyProfile.ID) {
        guard !asking else { return }
        asking = true
        refused = false
        Task {
            refused = await !model.chooseOwner(id)
            asking = false
        }
    }
}

/// The family-wide settings for days out: how far you'll go, and the budget. Where home is has a page of its own
/// (`HomePlaceView`).
struct DaysOutSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let book = model.vault.profiles
        Section {
            Picker("How far you'll travel", selection: Binding(
                get: { book.travel },
                set: { travel in model.update { $0.profiles.travel = travel } })) {
                ForEach(TravelLimit.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            Picker("Budget", selection: Binding(
                get: { book.budget },
                set: { budget in model.update { $0.profiles.budget = budget } })) {
                ForEach(Budget.allCases, id: \.self) { Text($0.label).tag($0) }
            }
        } header: {
            SectionHeader("Days out")
        }
        .lookRows()
    }
}

/// One profile, to change or delete. Each tag a brain added says where it came from (rule 6).
struct ProfileEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let profileID: FamilyProfile.ID
    @State private var name = ""
    @State private var notes = ""
    @State private var newTags: [FamilyProfile.Field: String] = [:]
    @State private var newNickname = ""
    @State private var error: String?
    @State private var confirmDelete = false
    /// The phone's owner is being asked, or didn't agree, before something that changes who you are.
    @State private var asking = false
    @State private var refused = false
    /// Whether "Ask AI to build it" sits below the details, for someone who has any, or first, for
    /// someone new (Michael, 29 Dec 2026). Settled as the page opens, so it never moves while in use.
    @State private var buildsBelow: Bool?

    private static let months = Calendar(identifier: .gregorian).monthSymbols

    var body: some View {
        if let profile = model.vault.profiles.profile(profileID) {
            form(profile)
        } else {
            Text("This profile has been deleted.")
                .navigationTitle("Profile")
        }
    }

    private func form(_ profile: FamilyProfile) -> some View {
        Form {
            let below = buildsBelow ?? profile.hasDetails
            if !below { AskToBuildSection(build: .person(named: profile.name)) }

            Section {
                TextField("Name", text: $name)
                    .onSubmit(saveName)
                Picker("Adult or child", selection: Binding(get: { profile.stageSaid }, set: { stage in if let stage { setStage(stage) } })) {
                    if profile.stageSaid == nil { Text("Choose").tag(FamilyProfile.Stage?.none) }
                    ForEach(FamilyProfile.Stage.allCases, id: \.self) { Text($0.label).tag(FamilyProfile.Stage?.some($0)) }
                }
                // Drawn again once it has asked, so it shows what is set and not what was tapped.
                .disabled(asking)
                Picker("Birth month", selection: binding(\.birthMonth, in: profile)) {
                    Text("Not set").tag(Int?.none)
                    ForEach(1...12, id: \.self) { Text(Self.months[$0 - 1]).tag(Int?.some($0)) }
                }
                Picker("Birth year", selection: binding(\.birthYear, in: profile)) {
                    Text("Not set").tag(Int?.none)
                    ForEach(years, id: \.self) { Text(String($0)).tag(Int?.some($0)) }
                }
            } footer: {
                FooterText(ageLine(profile))
            }
            .lookRows()

            PersonCalendarsSection(profile: profile)

            alsoCalledSection(profile)

            if let error {
                Section { NoticeRow(error, kind: .problem) }
                .lookRows()
            }

            ForEach(FamilyProfile.Field.allCases, id: \.self) { field in
                tagSection(field, in: profile)
            }

            if profile.stage == .child { RoutineSection(profile: profile) }

            Section {
                TextField("Such as gets tired after 2 hours", text: $notes, axis: .vertical)
                    .onChange(of: notes) { _, value in
                        if value.count > FamilyProfile.maxNotesLength { notes = FamilyProfile.trimmedNotes(value) }
                    }
                    .onSubmit(saveNotes)
            } header: {
                SectionHeader("Notes")
            } footer: {
                FooterText("Up to \(FamilyProfile.maxNotesLength) characters. Only Claude, ChatGPT or Gemini on your own key sees notes, and only with Profiles set to Everything.")
            }
            .lookRows()

            if below { AskToBuildSection(build: .person(named: profile.name)) }

            Section {
                Button("Delete profile", role: .destructive) { confirmDelete = true }
                    .disabled(asking || model.whyProfileStays(profileID) != nil)
            } footer: {
                if let why = model.whyProfileStays(profileID) { FooterText(why) }
            }
            .lookRows()
        }
        .pushedTitle(profile.name)
        .onAppear {
            name = profile.name
            notes = profile.notes
            if buildsBelow == nil { buildsBelow = profile.hasDetails }
        }
        .savesAsItGoes {
            saveName()
            saveNotes()
        }
        .alert(OwnerChange.refused, isPresented: $refused) { Button("OK", role: .cancel) {} }
        .alert("Delete \(profile.name)'s profile?", isPresented: $confirmDelete) {
            Button("Cancel", role: .cancel) {}
            Button("Delete profile", role: .destructive) { delete() }
        } message: {
            Text((profileID == model.vault.profiles.owner
                ? "This is you on this device. Everything in it goes, including what Inglenook learned, and Inglenook starts a new, empty Me next time it opens. Your name comes off your calendars, which stay as they are."
                : "Everything in it goes, including what Inglenook learned. Their name comes off their calendars, which stay as they are.") + model.storyStays(profileID)
                + model.asksFirst(deleting: profileID))
        }
        .lookPage()
    }

    private func setStage(_ stage: FamilyProfile.Stage) {
        ask { await model.setStage(stage, for: profileID) }
    }

    private func delete() {
        ask {
            guard await model.mayDeleteProfile(profileID) else { return false }
            // The list then offers Undo, as it does for a swipe.
            model.deleteProfile(profileID)
            dismiss()
            return true
        }
    }

    /// One at a time, and says so when the phone's owner didn't agree.
    private func ask(_ step: @escaping () async -> Bool) {
        guard !asking else { return }
        asking = true
        Task {
            refused = await !step()
            asking = false
        }
    }

    private func tagSection(_ field: FamilyProfile.Field, in profile: FamilyProfile) -> some View {
        let tags = profile.tags(field)
        return Section {
            ForEach(tags) { tag in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tag.text)
                        if let made = model.vault.madeByAI.made(tag.id) { AIMark(item: made) }
                        if tag.learned {
                            Text(tag.provenance)
                                .font(.footnote)
                                .foregroundStyle(Brand.inkMuted)
                        }
                    }
                    #if os(macOS)
                    Spacer()
                    Button(role: .destructive) {
                        model.update { $0.profiles.removeTag(tag.id, from: field, for: profileID) }
                    } label: {
                        Label("Remove \(tag.text)", systemImage: "minus.circle")
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    #endif
                }
                .accessibilityElement(children: .combine)
            }
            .onDelete { offsets in
                let gone = offsets.map { tags[$0].id }
                model.update { vault in gone.forEach { vault.profiles.removeTag($0, from: field, for: profileID) } }
            }
            AddRow(field.newPrompt, text: Binding(get: { newTags[field] ?? "" }, set: { newTags[field] = $0 }),
                   addLabel: "Add to \(field.phrase)") { addTag(field) }
        } header: {
            SectionHeader(field.name)
        } footer: {
            FooterText(field == .allergies
                ? "\(field.example). Allergies go to a brain whenever it may see ages and interests, so no suggestion ignores one."
                : "\(field.example).")
        }
        .lookRows()
    }

    /// Nicknames, so a web search takes "Izzy" out as surely as "Isla" (Michael's decision of 25 Dec 2026).
    private func alsoCalledSection(_ profile: FamilyProfile) -> some View {
        Section {
            ForEach(profile.alsoCalled, id: \.self) { nickname in
                HStack {
                    Text(nickname)
                    #if os(macOS)
                    Spacer()
                    Button(role: .destructive) {
                        removeNickname(nickname)
                    } label: {
                        Label("Remove \(nickname)", systemImage: "minus.circle")
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    #endif
                }
            }
            .onDelete { offsets in
                offsets.map { profile.alsoCalled[$0] }.forEach(removeNickname)
            }
            if profile.alsoCalled.count < FamilyProfile.maxAlsoCalled {
                AddRow("Such as Izzy", text: $newNickname, addLabel: "Add to also called", fieldLabel: "Also called") {
                    addNickname()
                }
            }
        } header: {
            SectionHeader("Also called")
        } footer: {
            FooterText("Nicknames and short names. A web search takes these out with the name.")
        }
        .lookRows()
    }

    private func addNickname() {
        var added = false
        model.update { vault in
            guard let index = vault.profiles.people.firstIndex(where: { $0.id == profileID }) else { return }
            added = vault.profiles.people[index].addAlsoCalled(newNickname)
        }
        if added {
            newNickname = ""
            error = nil
        } else if !newNickname.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            error = "That name is already here, or there are already \(FamilyProfile.maxAlsoCalled)."
        }
    }

    private func removeNickname(_ nickname: String) {
        model.update { vault in
            guard let index = vault.profiles.people.firstIndex(where: { $0.id == profileID }) else { return }
            vault.profiles.people[index].alsoCalled.removeAll { $0 == nickname }
        }
    }

    private var years: [Int] {
        let now = Calendar.current.component(.year, from: Date())
        return Array((now - 100)...now).reversed()
    }

    private func ageLine(_ profile: FamilyProfile) -> String {
        let age = profile.age(on: Date(), calendar: .current).map { " Age \($0)." } ?? ""
        return "Month and year only, never the full date.\(age)"
    }

    private func binding<Value>(_ path: WritableKeyPath<FamilyProfile, Value>, in profile: FamilyProfile) -> Binding<Value> {
        Binding(
            get: { profile[keyPath: path] },
            set: { value in
                model.update { vault in
                    guard let index = vault.profiles.people.firstIndex(where: { $0.id == profileID }) else { return }
                    vault.profiles.people[index][keyPath: path] = value
                }
            })
    }

    private func addTag(_ field: FamilyProfile.Field) {
        var book = model.vault.profiles
        do {
            try book.addTag(newTags[field] ?? "", to: field, for: profileID)
            model.update { $0.profiles = book }
            newTags[field] = ""
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func saveName() {
        guard let profile = model.vault.profiles.profile(profileID) else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed != profile.name else { return }
        // Their calendars, stars and whatever else is kept by name go with them.
        var next = model.vault
        do {
            try next.renamePerson(profileID, to: trimmed)
        } catch {
            self.error = error.localizedDescription
            name = profile.name
            return
        }
        error = nil
        model.update { _ = try? $0.renamePerson(profileID, to: trimmed) }
    }

    private func saveNotes() {
        guard let profile = model.vault.profiles.profile(profileID) else { return }
        let trimmed = FamilyProfile.trimmedNotes(notes.trimmingCharacters(in: .whitespacesAndNewlines))
        guard trimmed != profile.notes else { return }
        model.update { vault in
            guard let index = vault.profiles.people.firstIndex(where: { $0.id == profileID }) else { return }
            vault.profiles.people[index].notes = trimmed
        }
    }
}

/// On someone's page: the calendars and lists that are theirs, and whether they are in the linked family.
private struct PersonCalendarsSection: View {
    @Environment(AppModel.self) private var model
    let profile: FamilyProfile

    var body: some View {
        let theirs = model.vault.calendars(of: profile.id)
        let titles = model.calendarTitles.filter { theirs.contains($0.key) }.map(\.value).sorted()
        Section {
            ForEach(Array(titles.enumerated()), id: \.offset) { _, title in Text(title) }
            NavigationLink(theirs.isEmpty ? "Choose their calendars and lists" : "Change whose each is") { CalendarsAndListsView() }
            if let member = model.vault.family?.replica?.members.first(where: { $0.id == profile.memberID }), profile.memberID != nil {
                ValueRow("In your family", value: member.role == .child ? "Child" : member.devices.map(\.name).joined(separator: ", "))
            }
        } header: {
            SectionHeader("Calendars and lists")
        }
        .lookRows()
    }
}

/// What Inglenook knows about each person: their profiles, and every tag a brain added, with
/// where it came from, to change or delete (rule 6).
struct KnowsProfilesSections: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let book = model.vault.profiles
        let learned = book.people.flatMap { person in person.learnedTags.map { (person, $0.field, $0.tag) } }
        Section {
            if book.people.isEmpty {
                Text("No profiles yet")
                    .foregroundStyle(Brand.inkMuted)
            }
            ForEach(book.people) { profile in
                DeletableProfileRow(profile: profile, isOwner: profile.id == book.owner)
            }
            DeletedProfileRow()
            NavigationLink("People") { PeopleView() }
            if !book.answeredNames.isEmpty {
                Text("You've said who these calendar names mean: \(book.answeredNames.formatted(.list(type: .and)))").fixedSize(horizontal: false, vertical: true)
                Button("Ask me again") { model.update { $0.profiles.forgetAnsweredNames() } }
                    .accessibilityHint("Only about a name that could mean more than one person")
            }
            if model.vault.policy.grant(for: .profiles).access < .read {
                SourceSettingsLink(id: .profiles) { Text("Open Profiles") }
            }
        } header: {
            SectionHeader("People")
        } footer: {
            FooterText(model.vault.policy.grant(for: .profiles).access >= .read
                ? "Tap a profile to change or delete anything in it. Brains see profiles as far as Profiles allows in Settings, Connections."
                : "Profiles is off in Settings, Connections, so no brain sees these and none can add to them.")
        }
        .lookRows()

        if !learned.isEmpty {
            Section {
                ForEach(learned, id: \.2.id) { person, field, tag in
                    NavigationLink {
                        ProfileEditor(profileID: person.id)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(person.name), \(field.phrase): \(tag.text)")
                            Text("\(tag.provenance). \(tag.addedAt.formatted(date: .abbreviated, time: .omitted))")
                                .font(.footnote)
                                .foregroundStyle(Brand.inkMuted)
                        }
                    }
                }
                .onDelete { offsets in
                    let gone = offsets.map { learned[$0] }
                    model.update { vault in
                        for (person, field, tag) in gone { vault.profiles.removeTag(tag.id, from: field, for: person.id) }
                    }
                }
            } header: {
                SectionHeader("Learned for profiles")
            }
            .lookRows()
        }
    }
}

/// "Find a time" across the family's calendars, in plain code on this device (roadmap 2.12).
struct FindTimeView: View {
    @Environment(AppModel.self) private var model
    @State private var left: Set<String> = []
    @State private var minutes = 120
    @State private var days = 14
    @State private var weekendsOnly = false
    @State private var fromHour = 8
    @State private var untilHour = 20
    @State private var found: [FreeTime] = []
    @State private var editor: EditorSeed?
    /// Moves on when an event is added, so the free times are read again.
    @State private var version = 0

    private struct Ask: Hashable {
        let people: Set<String>, minutes: Int, days: Int, weekendsOnly: Bool, from: Int, until: Int, version: Int
    }

    var body: some View {
        let people = model.vault.people
        let chosen = Set(people).subtracting(left)
        NavigationStack {
            Form {
                Section {
                    if found.isEmpty {
                        Text(chosen.isEmpty && !people.isEmpty ? "Choose someone first." : "No free time that long. Try fewer people, a shorter time or more weeks.")
                    }
                    ForEach(found) { slot in
                        Button {
                            let end = slot.start.addingTimeInterval(TimeInterval(minutes * 60))
                            editor = EditorSeed(draft: EventDraft(title: "", start: slot.start, end: min(end, slot.end),
                                                                  person: chosen.count == 1 ? chosen.first : nil))
                        } label: {
                            // Primary text: the tint on a sheet's row misses 4.5:1 at the largest sizes.
                            Text(FindATime.describe(slot, calendar: .current))
                                .foregroundStyle(Color.primary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("Adds an event at this time")
                    }
                } header: {
                    SectionHeader("Free")
                } footer: {
                    FooterText("Worked out on this device from your calendars. Nothing is sent or kept. All-day events, such as birthdays, don't count. Tap a time to add an event. Change who and when below.")
                }
                .lookRows()

                Section {
                    if people.isEmpty {
                        Text("Everyone")
                    }
                    ForEach(people, id: \.self) { person in
                        Toggle(person, isOn: Binding(
                            get: { !left.contains(person) },
                            set: { on in if on { left.remove(person) } else { left.insert(person) } }))
                    }
                } header: {
                    SectionHeader("Who")
                } footer: {
                    FooterText(people.isEmpty
                        ? "Name the person for each calendar in Settings, People and invites, to choose who."
                        : "Events on a calendar with no person count for everyone.")
                }
                .lookRows()

                Section {
                    Picker("How long", selection: $minutes) {
                        ForEach(FindATime.lengths, id: \.self) { Text(FindATime.lengthLabel(minutes: $0)).tag($0) }
                    }
                    Picker("Look ahead", selection: $days) {
                        Text("1 week").tag(7)
                        Text("2 weeks").tag(14)
                        Text("4 weeks").tag(28)
                    }
                    Toggle("Weekends only", isOn: $weekendsOnly)
                    Picker("From", selection: $fromHour) {
                        ForEach(5..<untilHour, id: \.self) { Text(hour($0)).tag($0) }
                    }
                    Picker("Until", selection: $untilHour) {
                        ForEach((fromHour + 1)...24, id: \.self) { Text(hour($0)).tag($0) }
                    }
                } header: {
                    SectionHeader("When")
                }
                .lookRows()
            }
            .navigationTitle("Find a time")
            .wayOut(.close)
            .task(id: Ask(people: chosen, minutes: minutes, days: days, weekendsOnly: weekendsOnly, from: fromHour,
                          until: untilHour, version: version)) {
                found = people.isEmpty || !chosen.isEmpty
                    ? model.freeTimes(people: people.isEmpty ? [] : chosen, days: days, minutes: minutes,
                                      weekendsOnly: weekendsOnly, dayStartHour: fromHour, dayEndHour: untilHour)
                    : []
            }
            .sheet(item: $editor, onDismiss: { version += 1 }) { seed in
                EventEditorView(seed: seed).talksInFront()
            }
            .lookPage()
        }
    }

    private func hour(_ value: Int) -> String {
        value == 24 ? "Midnight" : String(format: "%02d:00", value)
    }
}

