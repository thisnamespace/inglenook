import InglenookCore
import SwiftUI

// Days out that learn (Michael, 26 Dec 2026), a place in Family: who is going, when, and up to three whole
// days that suit exactly those people (30 Dec 2026; `DayOutViews.swift`), or something small.

struct DaysOutView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Shown as a sheet, with its own bar and Done. Pushed, as Family does, it has only Back.
    let inSheet: Bool
    @State private var start: Date
    @State private var end: Date
    @State private var going: Set<UUID>
    /// The people going were changed by hand, so the calendar no longer picks them.
    @State private var chosen: Bool
    @State private var size = DayOutSize.big
    /// Opened by a tap that asked for ideas, so they are looked for straight away, once.
    @State private var findsNow = false
    /// Ask, over this screen, with a search typed into it to read and send.
    @State private var searching = false
    @State private var notice: String?
    @State private var guide: SetupGuide?

    /// For a time already chosen, such as the one asked about in the conversation.
    init(from: Date, to: Date, who: [UUID] = [], inSheet: Bool = false) {
        self.inSheet = inSheet
        _start = State(initialValue: from)
        _end = State(initialValue: to)
        // Named in the question, so the calendar doesn't pick them.
        _going = State(initialValue: Set(who))
        _chosen = State(initialValue: !who.isEmpty)
    }

    /// A day out just picked up from Home, in a sheet of its own.
    init(showing plan: OutingPlan?) {
        if let plan {
            self.init(from: plan.start, to: plan.end, who: plan.going.map(\.id), inSheet: true)
        } else {
            self.init(inSheet: true)
        }
    }

    /// The next Saturday, or today when it is a Saturday morning.
    static func nextDay(now: Date = Date()) -> Date {
        let calendar = Calendar.current
        #if DEBUG
        // Today is full of the seed's own events.
        let now = DayOutSeed.isOn ? calendar.date(byAdding: .day, value: 1, to: now) ?? now : now
        #endif
        let today = calendar.startOfDay(for: now)
        for offset in 0...7 {
            guard let next = calendar.date(byAdding: .day, value: offset, to: today) else { continue }
            if calendar.component(.weekday, from: next) == 7, offset > 0 || calendar.component(.hour, from: now) < 10 { return next }
        }
        return today
    }

    init(inSheet: Bool = false, findsNow: Bool = false, now: Date = Date()) {
        self.inSheet = inSheet
        _findsNow = State(initialValue: findsNow)
        // Ten till four.
        let calendar = Calendar.current, day = Self.nextDay(now: now)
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
                               message: "Add profiles with what each person likes in Settings, People and invites, and ideas are chosen to suit them.")
                    NavigationLink("Open \(SettingsPlace.people.title)") { PeopleView() }
                }
                .lookRows()
            } else {
                pickUp
                // Off, the way to turn it on and what it sends come first, then the form.
                if !model.daysOutOn { turnOn }
                when
                who
                find
                results
                DayOutWishesSection()
                Section { HelpMeChooseButton(.everyday(.daysOut), opens: $guide) }.lookRows()
                whatsOn
            }
            Section {
                NavigationLink { OutingHistoryView() } label: {
                    ValueRow("Days out so far", value: "\(model.vault.outings.outings.count)")
                }
                NavigationLink("What have you noticed?") { NoticedView() }
                // At home, it is offered among the answers as well.
                NavigationLink("Things to make") { CraftsView() }
                    .accessibilityIdentifier("days-out-crafts")
                NavigationLink(DaysOutChoicesView.title) { DaysOutChoicesView() }
                    .accessibilityIdentifier("days-out-choices")
            } footer: {
                FooterText(model.vault.outings.mayAskWhatWasNoticed
                           ? "Ideas learn from how each day went, on this device unless you tap Send in What have you noticed?, which never sends a name."
                           : "Ideas learn from how each day went, on this device. No AI sees it.")
            }
            .lookRows()
        }
        .lookPage()
        .navigationTitle("Days out")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .wayOut(inSheet ? .close : nil)
        .resultBanner($notice, undo: model.canUndoDayOut ? { Task { notice = await model.undoDayOut() } } : nil)
        .sheet(isPresented: $searching) { AskSheet().environment(model) }
        .setupGuide($guide)
        .onAppear(perform: pickWhoIsFree)
        .task {
            guard findsNow else { return }
            findsNow = false
            if model.daysOutOn, !going.isEmpty { await look() }
        }
        .onChange(of: start) { old, new in
            // The end moves with the day, and stays after the start. A day just picked up has its own.
            if let plan = model.dayOuts.plan, plan.start == new, plan.end == end { return }
            let length = max(end.timeIntervalSince(old), 60 * 60)
            end = new.addingTimeInterval(length)
            pickWhoIsFree()
        }
        .onChange(of: end) { _, _ in pickWhoIsFree() }
    }

    /// One left half-way, on this device. Leaving it asks nothing, and it waits here.
    @ViewBuilder private var pickUp: some View {
        if let draft = model.dayOutToPickUp {
            Section {
                Text(draft.line(calendar: .current))
                    .accessibilityIdentifier("day-out-draft")
                Button("Carry on", action: carryOn)
                    .accessibilityIdentifier("day-out-carry-on")
                DangerButton("Delete") { model.deleteDayOutDraft() }
                    .accessibilityIdentifier("day-out-draft-delete")
            } header: {
                SectionHeader("Pick up your day out")
            }
            .lookRows()
        }
    }

    private var when: some View {
        Section {
            DatePicker("From", selection: $start, in: Calendar.current.startOfDay(for: Date())..., displayedComponents: [.date, .hourAndMinute])
            DatePicker("Back by", selection: $end, in: start..., displayedComponents: .hourAndMinute)
            WeatherLine(day: start)
            Picker("How much of a day", selection: $size) {
                ForEach(DayOutSize.allCases) { Text($0.label).tag($0) }
            }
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
            FooterText("Starts with who looks free in the calendar.")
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

    private static let whatItSends = "Asks Apple Maps for places near your area, how long each journey takes, and car parks and cafés near the best three. Apple gets your area to about a kilometre, the places, the day and time you'd arrive, and words such as \u{201C}castle\u{201D}, never who is going. Each look-up is in the Sent log."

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
        let finding = model.dayOuts.isLooking
        if model.daysOutOn || size != .big {
            Section {
                Button(finding ? "Looking" : hasSmall ? "Something else" : "Find ideas") { Task { await look() } }
                    .disabled(finding || going.isEmpty)
                if finding { ProgressView().accessibilityLabel("Looking for ideas") }
                if let problem = model.dayOuts.problem { NoticeRow(problem, kind: .problem) }
            } footer: {
                FooterText(size == .big ? Self.whatItSends : "Worked out here. Nothing is looked up.")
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
                           ? "Nothing goes until you send it. To search near you, choose what it may say in Settings, Connections, Web search."
                           : "Nothing goes until you send it, and it never says who is going.")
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

    private var hasSmall: Bool { size != .big && model.dayOuts.size == size && !model.dayOuts.small.isEmpty }

    /// What was found last, here or in the conversation.
    @ViewBuilder private var results: some View {
        let found = model.dayOuts
        if size == .big {
            if let words = found.pickedUp {
                Section { NoticeRow(words) }
                .lookRows()
            }
            if found.size == .big, found.pickedUp == nil, found.plan != nil, !found.isLooking, found.problem == nil, found.days.isEmpty {
                Section { NoticeRow("Nothing fits that time and distance. Try a longer day, change how far you'll travel under Where home is, or pick something smaller.") }
                .lookRows()
            }
            ForEach(found.days) { day in
                Section {
                    DayOutRows(day: day) { notice = model.goWith(day, inCalendar: true) } onPass: { model.passOver(day, because: $0) } onNote: { notice = $0 }
                } header: {
                    SectionHeader(day.times.leave.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                }
                .lookRows()
            }
        } else if found.size == size {
            if found.plan != nil, found.small.isEmpty {
                Section { NoticeRow("Nothing here suits that time and the weather. Try At home, or a longer time.") }
                .lookRows()
            }
            ForEach(found.small) { small in
                Section { SmallDayRows(small: small) { notice = model.goWith(small) } }
                .lookRows()
            }
            if size == .home {
                Section { NavigationLink("Something to make") { CraftsView() } }
                .lookRows()
            }
        }
    }

    // MARK: Doing

    private func pickWhoIsFree() {
        guard !chosen else { return }
        guard model.vault.policy.allows(.read, on: .calendar) else { return going = Set(people.map(\.id)) }
        going = Set(OutingScorer.free(people, events: model.events(from: start, to: end), from: start, to: end))
    }

    /// The form says what the day was looked for with, and the places are under it.
    private func carryOn() {
        guard model.carryOnDayOut(), let plan = model.dayOuts.plan else { return }
        chosen = true
        size = .big
        going = Set(plan.going.map(\.id))
        end = plan.end
        start = plan.start
    }

    private func look() async {
        let who = people.filter { going.contains($0.id) }
        guard size == .big else { return model.findSomethingSmall(size, going: who, start: start, end: end) }
        await model.planDaysOut(OutingPlan(going: who, start: start, end: end, travel: model.vault.profiles.travel, budget: model.dayOutBudget,
                                           weather: model.weather(on: start)))
    }
}

/// In What Inglenook knows, under Days out: one left half-way, to delete (rule 6).
struct DayOutDraftKnownRow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let draft = model.vault.outings.draft {
            VStack(alignment: .leading, spacing: 2) {
                Text("A day out you haven't finished")
                Text(draft.line(calendar: .current)).font(.footnote).foregroundStyle(Brand.inkMuted)
            }
            .accessibilityElement(children: .combine)
            DangerButton("Delete") { model.deleteDayOutDraft() }
                .accessibilityIdentifier("day-out-draft-known-delete")
        }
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
                PersonAvatar(person: name, slot: slot, isFaint: !going)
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

/// On Home, the evening of a day out or after it: how each person liked it, once, and skippable.
/// Then, where a kind of place was loved twice, a like offered for that person's profile.
struct HomeOutingCard: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeDoor.self) private var door
    let card: HomeCard?
    let now: Date

    var body: some View {
        if let outing = model.outingToAsk(now: now) {
            HomeNoteCard(card, title: "How was \(outing.place.name)?", also: [HomeNoteChoice("Skip", "xmark") { model.update { $0.outings.set(Self.asked(outing)) } }]) {
                Button("Say how it was") { door.sheet = .outing(Self.asked(outing)) }
                    .accessibilityHint("For each person who went. It makes the next ideas better")
            }
        } else if let offer = model.likeToOffer {
            HomeNoteCard(card, title: "Add \u{201C}\(offer.kind.plural)\u{201D} to \(offer.person.name)'s likes?", lines: [HomeNoteLine(words: "From your days out")],
                     also: [HomeNoteChoice("No thanks", "xmark") { model.update { $0.outings.declineLike(offer.kind, for: offer.person.id) } }]) {
                Button("Add") { model.acceptLike(offer.kind, for: offer.person.id) }
            }
        } else if let offer = model.dislikeToOffer {
            HomeNoteCard(card, title: "Add \u{201C}\(offer.kind.plural)\u{201D} to what \(offer.person.name) doesn't like?", lines: [HomeNoteLine(words: "From your days out")],
                     also: [HomeNoteChoice("No thanks", "xmark") { model.update { $0.outings.declineDislike(offer.kind, for: offer.person.id) } }]) {
                Button("Add") { model.acceptDislike(offer.kind, for: offer.person.id) }
            }
        }
    }

    /// Asked once, whatever is answered.
    private static func asked(_ outing: Outing) -> Outing {
        var outing = outing
        outing.asked = true
        return outing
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
                        .accessibilityElement(children: .combine)
                        .opensRow()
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
            OutingPacksSection()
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
struct OutingForm: View {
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

    /// Every box on the form, kept across a lock and put back (`KeptTyped`).
    private struct Typed: Codable, Equatable {
        var outing: Outing
        var name: String
        var day: Date
        var onlyMe: Bool
    }

    private var typed: Typed {
        get { Typed(outing: outing, name: name, day: day, onlyMe: onlyMe) }
        nonmutating set {
            outing = newValue.outing
            name = newValue.name
            day = newValue.day
            onlyMe = newValue.onlyMe
        }
    }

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
                    FooterText("Never shared with your family, and left out of anything a cloud AI is told.")
                }
                .lookRows()
            }
            .lookPage()
            .onAppear { onlyMe = model.vault.onlyMe.isMarked(.outing, outing.id.uuidString) }
            .navigationTitle("Day out")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .wayOut(keeping: Binding(get: { typed }, set: { typed = $0 }), as: .dayOut, of: outing.id.uuidString) { $0.name }
            .saveButton(missing: WhatIsMissing.outing(place: name, who: outing.who.count)) {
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
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 480)
        #endif
    }
}

/// Days out, its choices: the town ideas start from, how far you'll go and what to spend.
struct DaysOutChoicesView: View {
    static let title = "Where from and how far"

    @Environment(AppModel.self) private var model

    var body: some View {
        Form {
            Section {
                NavigationLink { HomePlaceView() } label: { ValueRow(HomePlaceView.title, value: HomePlaceView.value(in: model.vault)) }
                    .accessibilityIdentifier("days-out-home")
            } footer: {
                FooterText("Ideas start from here.")
            }
            .lookRows()
            DaysOutSection()
        }
            .pushedTitle(Self.title)
            .lookPage()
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
                           ? "What ideas for days out learn from. A cloud AI sees only kinds of place and ratings, with no names, and only when you tap Send."
                           : "What ideas for days out learn from. No AI sees these.")
            }
            .lookRows()
        }
    }
}
