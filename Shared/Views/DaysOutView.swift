import InglenookCore
import SwiftUI

// Days out that learn (Michael, 26 Dec 2026), from Today's More menu: who is going, when, and up to
// five ideas that suit exactly those people, each with the drive there and back.

struct DaysOutView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Shown as a sheet, with its own bar and Done. Pushed, as Settings does, it has only Back.
    let inSheet: Bool
    @State private var start: Date
    @State private var end: Date
    @State private var going: Set<UUID>
    /// The people going were changed by hand, so the calendar no longer picks them.
    @State private var chosen: Bool
    @State private var ideas: [OutingIdea]?
    /// What the ideas were found for: the cards' times go by it, not by a time changed since.
    @State private var plan: OutingPlan?
    @State private var finding = false
    @State private var error: String?
    /// Ask, over this screen, with a search typed into it to read and send.
    @State private var searching = false
    @State private var adding: Adding?
    @State private var notice: String?

    /// An idea on its way into the calendar.
    struct Adding: Identifiable {
        let id = UUID()
        let idea: OutingIdea
        let seed: EditorSeed
        let who: [UUID]
    }

    /// For a time already chosen, such as the one asked about in the conversation.
    init(from: Date, to: Date, who: [UUID] = []) {
        inSheet = false
        _start = State(initialValue: from)
        _end = State(initialValue: to)
        // Named in the question, so the calendar doesn't pick them.
        _going = State(initialValue: Set(who))
        _chosen = State(initialValue: !who.isEmpty)
    }

    init(inSheet: Bool = false, now: Date = Date()) {
        self.inSheet = inSheet
        // The next Saturday, ten till four, or today when it is a Saturday morning.
        let calendar = Calendar.current
        var day = calendar.startOfDay(for: now)
        for offset in 0..<7 {
            guard let next = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: now)) else { continue }
            if calendar.component(.weekday, from: next) == 7, offset > 0 || calendar.component(.hour, from: now) < 10 {
                day = next
                break
            }
        }
        _start = State(initialValue: calendar.date(bySettingHour: 10, minute: 0, second: 0, of: day) ?? day)
        _end = State(initialValue: calendar.date(bySettingHour: 16, minute: 0, second: 0, of: day) ?? day)
        _going = State(initialValue: [])
        _chosen = State(initialValue: false)
    }

    private var people: [FamilyProfile] { model.vault.profiles.people }

    var body: some View {
        if inSheet {
            NavigationStack { page }
            #if os(macOS)
            .frame(minWidth: 480, minHeight: 560)
            #endif
        } else {
            page
        }
    }

    private var page: some View {
        Form {
            if people.isEmpty {
                Section {
                    EmptyState(title: "Who is in the family?", systemImage: "person.2",
                               message: "Add profiles with what each person likes in Settings, People, and ideas are chosen to suit them.")
                    NavigationLink("Open People") { PeopleView() }
                }
                .lookRows()
            } else {
                // Off, the way to turn it on and what it sends come first, then the form.
                if !model.daysOutOn { turnOn }
                when
                who
                find
                results
                whatsOn
            }
            Section {
                NavigationLink { OutingHistoryView() } label: {
                    ValueRow("Days out so far", value: "\(model.vault.outings.outings.count)")
                }
                NavigationLink("What have you noticed?") { NoticedView() }
            } footer: {
                FooterText(model.vault.outings.mayAskWhatWasNoticed
                           ? "Ideas get better as you say how each day went. It stays on this device, unless you tap Send in What have you noticed?, which never sends a name."
                           : "Ideas get better as you say how each day went. It stays on this device, and no AI sees it.")
            }
            .lookRows()
        }
        .lookPage()
        .navigationTitle("Days out")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            if inSheet {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
            }
        }
        .resultBanner($notice)
        .sheet(isPresented: $searching) { AskSheet().environment(model) }
        .sheet(item: $adding) { adding in
            EventEditorView(seed: adding.seed) { _ in added(adding) }.talksInFront()
        }
        .onAppear(perform: pickWhoIsFree)
        .onChange(of: start) { old, new in
            // The end moves with the day, and stays after the start.
            let length = max(end.timeIntervalSince(old), 60 * 60)
            end = new.addingTimeInterval(length)
            pickWhoIsFree()
        }
        .onChange(of: end) { _, _ in pickWhoIsFree() }
    }

    private var when: some View {
        Section {
            DatePicker("From", selection: $start, in: Calendar.current.startOfDay(for: Date())..., displayedComponents: [.date, .hourAndMinute])
            DatePicker("Back by", selection: $end, in: start..., displayedComponents: .hourAndMinute)
            WeatherLine(day: start)
        } header: {
            SectionHeader("When")
        }
        .lookRows()
    }

    private var who: some View {
        Section {
            // A row of discs to tap, with names under them. At accessibility sizes the discs would
            // crowd out the names, so each person keeps a switch of their own.
            if typeSize.isAccessibilitySize {
                ForEach(people) { person in
                    Toggle(person.name, isOn: goingBinding(person.id))
                }
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 16) {
                        ForEach(people) { person in
                            GoingDisc(name: person.name,
                                      slot: EventRowStyle.colourSlot(for: person.name, among: model.vault.people),
                                      going: goingBinding(person.id))
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        } header: {
            SectionHeader("Who is going")
        } footer: {
            FooterText("Starts with who looks free in the calendar. Only the people going count: what someone at home doesn't like won't rule a place out.")
        }
        .lookRows()
    }

    private func goingBinding(_ id: UUID) -> Binding<Bool> {
        Binding(
            get: { going.contains(id) },
            set: { on in
                chosen = true
                if on { going.insert(id) } else { going.remove(id) }
            })
    }

    private static let whatItSends = "Asks Apple Maps for places near your area and how long each drive takes. Apple gets the area and words such as \u{201C}castle\u{201D}, never who is going. Each look-up is in the Sent log."

    /// While Days out is off: the switch and what it sends, above the form.
    private var turnOn: some View {
        Section {
            Button("Turn on Days out") { Task { await model.setGrant(Grant(access: .read), for: .daysOut) } }
        } footer: {
            FooterText(Self.whatItSends)
        }
        .lookRows()
    }

    @ViewBuilder private var find: some View {
        if model.daysOutOn {
            Section {
                Button(finding ? "Looking" : "Find ideas") { Task { await look() } }
                    .disabled(finding || going.isEmpty)
                if finding { ProgressView().accessibilityLabel("Looking for ideas") }
                if let error { NoticeRow(error, kind: .problem) }
            } footer: {
                FooterText(Self.whatItSends)
            }
            .lookRows()
        }
    }

    /// Memberships and likes of whoever is going, each a search typed into Ask to read and send. It
    /// goes through web search's shield like any other, and names nobody.
    @ViewBuilder private var whatsOn: some View {
        let interests = interests
        if !interests.isEmpty {
            Section {
                if model.vault.webSearchOn {
                    ForEach(interests, id: \.self) { interest in
                        Button("\(interest) events") {
                            model.askDraft = SearchArea.whatsOn(interest, day: start)
                            searching = true
                        }
                    }
                    if model.vault.webSearch.nearby == .nothing {
                        SourceSettingsLink(id: .webSearch) { Text("Choose what Near me may say") }
                    }
                } else {
                    Text("Needs web search, in Settings, Connections.")
                    SourceSettingsLink(id: .webSearch) { Text("Open Web search") }
                }
            } header: {
                SectionHeader("What's on")
            } footer: {
                FooterText(model.vault.webSearch.nearby == .nothing
                           ? "Puts a search in the conversation for you to send. To search near you, choose what it may say in Settings, Connections, Web search, Near me."
                           : "Puts a search in the conversation for you to send. It never says who is going.")
            }
            .lookRows()
        }
    }

    /// Up to 8, memberships first, each once.
    private var interests: [String] {
        let who = people.filter { going.contains($0.id) }
        var seen: Set<String> = []
        return Array((who.flatMap(\.memberships) + who.flatMap(\.likes)).map(\.text).filter { seen.insert($0.lowercased()).inserted }.prefix(8))
    }

    @ViewBuilder private var results: some View {
        if let ideas, let plan {
            if ideas.isEmpty {
                Section { NoticeRow("Nothing fits that time and distance. Try a longer day, or change how far you'll travel in Settings, People.") }
                .lookRows()
            }
            ForEach(ideas) { idea in
                Section { card(idea, plan) }
                .lookRows()
            }
        }
    }

    @ViewBuilder private func card(_ idea: OutingIdea, _ plan: OutingPlan) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(idea.place.name).font(.title3.bold())
            Text("\(idea.place.kind.label). \(idea.driveMinutes) minutes' drive each way")
            Text("Arrive for \(arrive(idea, plan).formatted(date: .omitted, time: .shortened)), with \(FindATime.lengthLabel(minutes: rounded(idea.minutesThere(plan)))) there")
                .foregroundStyle(Brand.inkMuted)
            ForEach(idea.reasons, id: \.self) { reason in
                Label(reason, systemImage: "checkmark").foregroundStyle(Brand.tileInk)
            }
            ForEach(idea.checks, id: \.self) { check in
                Text(check).font(.footnote).foregroundStyle(Brand.inkMuted)
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        if model.canWriteCalendar {
            Button("Add to the calendar") { add(idea, plan) }
                .accessibilityLabel("Add \(idea.place.name) to the calendar")
        } else {
            Button("We're going") { record(idea, plan) }
                .accessibilityLabel("We're going to \(idea.place.name)")
        }
        Menu {
            ForEach(OutingPass.Reason.allCases) { reason in
                Button(reason.label) { pass(idea, reason) }
            }
        } label: {
            Text("Not this one").frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }
        .accessibilityLabel("Not \(idea.place.name)")
    }

    // MARK: Doing

    /// Setting off at the start leaves this moment there.
    private func arrive(_ idea: OutingIdea, _ plan: OutingPlan) -> Date { plan.start.addingTimeInterval(Double(idea.driveMinutes) * 60) }

    /// To the quarter hour below, since a drive time is an estimate.
    private func rounded(_ minutes: Int) -> Int { max(15, minutes / 15 * 15) }

    private func pickWhoIsFree() {
        guard !chosen else { return }
        guard model.vault.policy.allows(.read, on: .calendar) else { return going = Set(people.map(\.id)) }
        going = Set(OutingScorer.free(people, events: model.events(from: start, to: end), from: start, to: end))
    }

    private func look() async {
        finding = true
        error = nil
        ideas = nil
        defer { finding = false }
        let plan = OutingPlan(going: people.filter { going.contains($0.id) }, start: start, end: end, travel: model.vault.profiles.travel,
                              budget: model.vault.profiles.budget, weather: model.weather(on: start))
        do {
            let found = try await model.findDaysOut(plan)
            self.plan = plan
            ideas = found
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func add(_ idea: OutingIdea, _ plan: OutingPlan) {
        let from = arrive(idea, plan)
        let draft = EventDraft(title: idea.place.name, start: from, end: from.addingTimeInterval(Double(rounded(idea.minutesThere(plan))) * 60),
                               location: idea.place.name)
        adding = Adding(idea: idea, seed: EditorSeed(draft: draft), who: plan.going.map(\.id))
    }

    /// Only once it is saved in the calendar: a form that was cancelled is never asked about.
    private func added(_ adding: Adding) {
        guard let plan else { return }
        model.update { $0.outings.set(Outing(place: adding.idea.place, day: MealDay.stamp(plan.start, calendar: .current), who: adding.who)) }
        notice = "Added \(adding.idea.place.name). Inglenook asks how it was, once, that evening or after."
    }

    private func record(_ idea: OutingIdea, _ plan: OutingPlan) {
        model.update { $0.outings.set(Outing(place: idea.place, day: MealDay.stamp(plan.start, calendar: .current), who: plan.going.map(\.id))) }
        notice = "Noted. Inglenook asks how it was, once, that evening or after."
    }

    private func pass(_ idea: OutingIdea, _ reason: OutingPass.Reason) {
        model.update {
            $0.outings.pass(OutingPass(place: idea.place, reason: reason, day: MealDay.stamp(Date(), calendar: .current),
                                       driveMinutes: idea.driveMinutes))
        }
        ideas?.removeAll { $0.id == idea.id }
    }
}

/// One person in Who is going: their disc with their name under it, tapped to say whether they
/// are going. A tick on the disc says so too, so the choice never rests on colour alone.
private struct GoingDisc: View {
    let name: String
    let slot: Int
    @Binding var going: Bool

    var body: some View {
        Button { going.toggle() } label: {
            VStack(spacing: 6) {
                PersonAvatar(person: name, slot: slot)
                    .opacity(going ? 1 : 0.35)
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: going ? "checkmark.circle.fill" : "circle")
                            .font(.body)
                            .foregroundStyle(going ? Color.accentColor : Brand.inkMuted)
                            .background(Brand.page, in: Circle())
                            .accessibilityHidden(true)
                    }
                Text(name)
                    .font(.footnote)
                    .foregroundStyle(going ? Color.primary : Brand.inkMuted)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            }
            .frame(minWidth: 64)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(going ? "Going" : "Not going")
        .accessibilityAddTraits(going ? .isSelected : [])
    }
}

// MARK: How was it?

/// How each person liked a day out, and whether to go again. Used on Today and in the history.
struct OutingRatings: View {
    @Environment(AppModel.self) private var model
    @Binding var outing: Outing

    var body: some View {
        ForEach(model.vault.profiles.people.filter { outing.who.contains($0.id) }) { person in
            Picker(person.name, selection: Binding(
                get: { outing.rating(for: person.id) },
                set: { outing.rate($0, for: person.id) })) {
                Text("Not said").tag(OutingRating?.none)
                ForEach(OutingRating.allCases) { Text($0.label).tag(OutingRating?.some($0)) }
            }
        }
        Picker("Go again?", selection: $outing.goAgain) {
            Text("Not said").tag(Bool?.none)
            Text("Yes").tag(Bool?.some(true))
            Text("No").tag(Bool?.some(false))
        }
    }
}

/// On Today, the evening of a day out or after it: how each person liked it, once, and skippable.
/// Then, where a kind of place was loved twice, a like offered for that person's profile.
struct HowWasItSection: View {
    @Environment(AppModel.self) private var model
    @State private var draft: Outing?

    var body: some View {
        if let outing = model.outingToAsk() {
            Section {
                OutingRatings(outing: Binding(get: { draft?.id == outing.id ? draft ?? outing : outing }, set: { draft = $0 }))
                Button("Save") { finish(draft?.id == outing.id ? draft ?? outing : outing) }
                Button("Skip") { finish(outing) }
                    .accessibilityHint("It isn't asked again")
            } header: {
                SectionHeader("How was \(outing.place.name)?")
            } footer: {
                FooterText("Children can be answered for. It makes the next ideas better, stays on this device, and can be changed under Days out.")
            }
            .lookRows()
        } else if let offer = model.likeToOffer {
            Section {
                Text("Add \u{201C}\(offer.kind.plural)\u{201D} to \(offer.person.name)'s likes?")
                Button("Add") { model.acceptLike(offer.kind, for: offer.person.id) }
                Button("No thanks") { model.update { $0.outings.declineLike(offer.kind, for: offer.person.id) } }
            } header: {
                SectionHeader("From your days out")
            }
            .lookRows()
        } else if let offer = model.dislikeToOffer {
            Section {
                Text("Add \u{201C}\(offer.kind.plural)\u{201D} to what \(offer.person.name) doesn't like?")
                Button("Add") { model.acceptDislike(offer.kind, for: offer.person.id) }
                Button("No thanks") { model.update { $0.outings.declineDislike(offer.kind, for: offer.person.id) } }
            } header: {
                SectionHeader("From your days out")
            }
            .lookRows()
        }
    }

    private func finish(_ outing: Outing) {
        var outing = outing
        outing.asked = true
        model.update { $0.outings.set(outing) }
        draft = nil
    }
}

// MARK: The history

/// Every day out, newest first, and the ideas passed over: to change, add to or delete (rule 6).
struct OutingHistoryView: View {
    @Environment(AppModel.self) private var model
    @State private var editing: Outing?

    var body: some View {
        let book = model.vault.outings
        List {
            if book.outings.isEmpty {
                EmptyState(title: "No days out yet", systemImage: "figure.walk",
                           message: "Add one you've had, and say how each person liked it, so ideas start from what you know.")
            }
            Section {
                ForEach(book.outings.reversed()) { outing in
                    Button { editing = outing } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(outing.place.name).foregroundStyle(Color.primary)
                            Text(line(outing)).font(.footnote).foregroundStyle(Brand.inkMuted)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityElement(children: .combine)
                    }
                    .accessibilityHint("Opens it to change")
                }
                .onDelete { offsets in
                    let list = Array(book.outings.reversed())
                    let ids = offsets.map { list[$0].id }
                    model.update { vault in ids.forEach { vault.outings.remove($0) } }
                }
                Button("Add a day out you've had", systemImage: "plus") {
                    editing = Outing(place: OutingPlace(name: "", kind: .museum), day: MealDay.stamp(Date(), calendar: .current),
                                     who: model.vault.profiles.people.map(\.id), asked: true)
                }
            }
            .lookRows()
            if !book.passes.isEmpty {
                Section {
                    ForEach(book.passes.reversed()) { ValueRow($0.place.name, value: $0.reason.label) }
                        .onDelete { offsets in
                            let list = Array(book.passes.reversed())
                            let ids = offsets.map { list[$0].id }
                            model.update { vault in ids.forEach { vault.outings.removePass($0) } }
                        }
                } header: {
                    SectionHeader("Ideas passed over")
                } footer: {
                    FooterText("Delete one and it can be suggested again.")
                }
                .lookRows()
            }
        }
        .pushedTitle("Days out so far")
        .sheet(item: $editing) { OutingForm(outing: $0).talksInFront() }
        .lookPage()
    }

    /// "Saturday 1 May 2027. Alex: Loved it. Sam: Fine."
    private func line(_ outing: Outing) -> String {
        let day = outing.date(calendar: .current)?.formatted(.dateTime.weekday(.wide).day().month(.wide).year()) ?? outing.day
        let ratings = model.vault.profiles.people.compactMap { person in outing.rating(for: person.id).map { "\(person.name): \($0.label)" } }
        return ([day] + ratings).joined(separator: ". ")
    }
}

/// One day out, to add or change.
private struct OutingForm: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var outing: Outing
    @State private var name: String
    @State private var day: Date
    @State private var onlyMe = false

    init(outing: Outing) {
        _outing = State(initialValue: outing)
        _name = State(initialValue: outing.place.name)
        _day = State(initialValue: outing.date(calendar: .current) ?? Date())
    }

    private var isEmpty: Bool { name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || outing.who.isEmpty }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Such as the science museum", text: $name, axis: .vertical).accessibilityLabel("Place")
                    Picker("Kind", selection: $outing.place.kind) {
                        ForEach(OutingKind.allCases) { Text($0.label).tag($0) }
                    }
                    DatePicker("Day", selection: $day, displayedComponents: .date)
                }
                .lookRows()
                Section {
                    ForEach(model.vault.profiles.people) { person in
                        Toggle(person.name, isOn: Binding(
                            get: { outing.who.contains(person.id) },
                            set: { on in
                                outing.who.removeAll { $0 == person.id }
                                if on { outing.who.append(person.id) } else { outing.rate(nil, for: person.id) }
                            }))
                    }
                } header: {
                    SectionHeader("Who went")
                }
                .lookRows()
                Section { OutingRatings(outing: $outing) } header: { SectionHeader("How was it?") }
                .lookRows()
                Section { Toggle("Only me", isOn: $onlyMe) } footer: {
                    FooterText("Never shared with your family's phones, and left out of anything a cloud AI is told.")
                }
                .lookRows()
            }
            .lookPage()
            .onAppear { onlyMe = model.vault.onlyMe.isMarked(.outing, outing.id.uuidString) }
            .navigationTitle("Day out")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        var saved = outing
                        // The place's position stays only while it is the same place.
                        let same = OutingPlace(name: name, kind: outing.place.kind).id == outing.place.id
                        saved.place = OutingPlace(name: name, kind: outing.place.kind, point: same ? outing.place.point : nil)
                        saved.day = MealDay.stamp(day, calendar: .current)
                        if saved.isRated { saved.asked = true }
                        model.update { $0.outings.set(saved) }
                        model.setOnlyMe(.outing, saved.id.uuidString, on: onlyMe)
                        dismiss()
                    }
                    .disabled(isEmpty)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 480)
        #endif
    }
}

/// On a person's page: the days out they were on, with how they liked each.
struct PersonOutingsSection: View {
    @Environment(AppModel.self) private var model
    let person: FamilyProfile.ID

    var body: some View {
        let outings = model.vault.outings.outings(for: person)
        if !outings.isEmpty {
            Section {
                ForEach(outings.prefix(10)) { ValueRow($0.place.name, value: $0.rating(for: person)?.label ?? "Not said") }
                NavigationLink("All days out") { OutingHistoryView() }
            } header: {
                SectionHeader("Days out")
            } footer: {
                FooterText(model.vault.outings.mayAskWhatWasNoticed
                           ? "What ideas for days out learn from. A cloud AI sees only kinds of place and ratings, with no names, when you tap Send in What have you noticed?"
                           : "What ideas for days out learn from. No AI sees these.")
            }
            .lookRows()
        }
    }
}
