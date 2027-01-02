import InglenookCore
import SwiftUI

// The house (30 Dec 2026): what runs out, what needs replacing, where the washing dries, and little jobs to pick
// from. A place in Family, and shown on home as one small card only when there is something to say. Everything on
// it can be said in the conversation as well.

/// A sheet over the house's screen.
enum HouseSheet: Identifiable {
    case replace(ReplaceItem?, ReplaceIdea?), bins, chore(ReminderSeed), checkIn(CheckIn)

    var id: String {
        switch self {
        case .replace(let item, let idea): "replace \(item?.id.uuidString ?? idea?.rawValue ?? "new")"
        case .bins: "bins"
        case .chore(let seed): "chore \(seed.id)"
        case .checkIn(let checkIn): "check-in \(checkIn.id)"
        }
    }
}

struct HouseView: View {
    @Environment(AppModel.self) private var model
    @State private var newName = ""
    @State private var problem: String?
    @State private var sheet: HouseSheet?
    @State private var guide: SetupGuide?

    var body: some View {
        let house = model.vault.house
        List {
            // The rooms at home, once the home is linked and may be asked to do things. Hidden in a normal build.
            if HomeLink.isShown, model.vault.homeControlOn {
                Section { NavigationLink { HomeControlView() } label: { ValueRow("Rooms", value: "Lights, heating and locks") } }
                    .lookRows()
            }
            if house.replacing.isEmpty { guideSection }
            runningSection(house)
            replacingSection(house)
            Section {
                NavigationLink { LaundryView() } label: {
                    ValueRow("The washing", value: house.laundry.isSetUp ? house.laundry.daysLine : "Not set up")
                }
            } footer: {
                TipText("Where it dries, and a line on Home when a guest needs that room.")
            }
            .lookRows()
            ClothesSection()
            jobsSection
            if !house.replacing.isEmpty { guideSection }
        }
        .setupGuide($guide)
        .pushedTitle("The house")
        .saysWhatHappened()
        .sheet(item: $sheet) { sheet in
            Group {
                switch sheet {
                case .replace(let item, let idea): ReplaceForm(item: item, idea: idea)
                case .bins: BinsForm()
                case .chore(let seed): ReminderEditorView(seed: seed)
                case .checkIn(let checkIn): CheckInEditor(checkIn: checkIn)
                }
            }
            .talksInFront()
        }
        .lookPage()
    }

    private var guideSection: some View {
        Section { HelpMeChooseButton(.everyday(.house), opens: $guide) } footer: { FooterText("What to test, clean and change, how often, and the bins.") }.lookRows()
    }

    // MARK: Running low

    private func runningSection(_ house: HouseBook) -> some View {
        Section {
            ForEach(house.running) { item in
                NavigationLink { RunningLowView(itemID: item.id) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.name)
                        Text(HouseSays.about(item, calendar: .current)).font(.footnote).foregroundStyle(Brand.inkMuted)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            ForEach(house.gapOffers(learning: model.vault.policy.learning, calendar: .current)) { GapOfferRows(offer: $0) }
            AddRow("Something you buy often, such as nappies", text: $newName, addLabel: "Add to what runs out", wraps: true,
                   fieldLabel: "Something you buy often", add: add)
            if let problem { NoticeRow(problem, kind: .problem) }
        } header: {
            SectionHeader("Runs out")
        } footer: {
            FooterText("Home says when one may be low. Or just say \u{201C}We're low on nappies\u{201D}.")
        }
        .lookRows()
    }

    private func add() {
        let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        if let known = model.vault.house.runningItem(named: name) {
            problem = "\(known.name) is already here."
            return
        }
        problem = model.changeHouse { try $0.tell(about: name, everyDays: 14, now: Date(), calendar: .current) }
        if problem == nil { newName = "" }
    }

    // MARK: Needs replacing

    private func replacingSection(_ house: HouseBook) -> some View {
        let names = Set(house.replacing.map(\.name))
        return Section {
            ForEach(house.replacingInOrder(calendar: .current)) { item in
                Button { sheet = .replace(item, nil) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.name).foregroundStyle(Color.primary)
                        Text(line(item)).font(.footnote).foregroundStyle(Brand.inkMuted)
                    }
                    .accessibilityElement(children: .combine)
                    .opensRow()
                }
                .accessibilityHint("Change it, or say it's done")
            }
            Menu {
                ForEach(ReplaceIdea.allCases.filter { !names.contains($0.name) }) { idea in
                    Button(idea.name) { sheet = .replace(nil, idea) }
                }
                Button("Something else") { sheet = .replace(nil, nil) }
            } label: {
                // The whole row opens the menu, not only the words.
                Label("Add something", systemImage: "plus")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .accessibilityIdentifier("house-add-replacing")
        } header: {
            SectionHeader("Needs replacing")
        }
        .lookRows()
    }

    private func line(_ item: ReplaceItem) -> String {
        let when = HouseSays.when(item, now: Date(), calendar: .current)
        let words = when.prefix(1).uppercased() + when.dropFirst()
        return HouseSays.last(item, calendar: .current).map { "\(words). \($0)" } ?? words
    }

    // MARK: Little jobs

    private var jobsSection: some View {
        Section {
            ForEach(LittleJob.allCases) { job in
                Button { open(job) } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(job.title).foregroundStyle(Color.primary)
                            Text(job.moment).font(.footnote).foregroundStyle(Brand.inkMuted)
                        }
                    } icon: {
                        Image(systemName: "plus.circle")
                    }
                    .accessibilityElement(children: .combine)
                }
                .accessibilityHint("Opens it filled in, to change and add")
            }
        } header: {
            SectionHeader("Little jobs")
        } footer: {
            FooterText(model.canWriteReminders
                       ? "Nothing is added until you save it. People can take turns, a week each."
                       : "With Reminders at Read and write they are chores, which people can take turns at.")
        }
        .lookRows()
    }

    private func open(_ job: LittleJob) {
        guard model.canWriteReminders else {
            sheet = .checkIn(job.checkIn(now: Date()))
            return
        }
        guard job != .bins else {
            sheet = .bins
            return
        }
        sheet = .chore(ReminderSeed(title: job.title, repeats: job.repeats, due: job.first(now: Date(), calendar: .current), dueHasTime: true))
    }
}

/// The offer of a better gap: what was counted, then yes or no. Nothing changes without the tap.
struct GapOfferRows: View {
    @Environment(AppModel.self) private var model
    let offer: GapOffer

    var body: some View {
        Text(offer.sentence)
        Button("Yes, every \(offer.to) days") { model.changeHouse { $0.accept(offer, now: Date(), calendar: .current) } }
        Button("No, keep \(offer.from)") { model.changeHouse { $0.decline(offer) } }
            .accessibilityHint("It isn't asked again")
    }
}

/// One thing that runs out: how often, just bought, and stop.
struct RunningLowView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let itemID: RunningLow.ID
    @State private var done: String?

    var body: some View {
        if let item = model.vault.house.runningItem(itemID) {
            Form {
                Section {
                    Stepper(value: Binding(get: { item.everyDays }, set: { days in
                        model.changeHouse { try $0.tell(about: item.name, everyDays: days, now: Date(), calendar: .current) }
                    }), in: RunningLow.range) {
                        Text("Tell me about every \(item.everyDays) days")
                    }
                    if let offer = model.vault.house.gapOffer(for: item, learning: model.vault.policy.learning, calendar: .current) {
                        GapOfferRows(offer: offer)
                    }
                } footer: {
                    FooterText(HouseSays.about(item, calendar: .current) + ". Inglenook may offer a better gap from your last few buys.")
                }
                .lookRows()
                Section {
                    Button("Just bought some") {
                        model.boughtForHouse([item.name])
                        done = "Noted as bought today."
                    }
                    Button("Add to the shopping list") {
                        done = model.addToShoppingList([item.name]).isEmpty ? "It's on the shopping list." : "It was on the list already."
                    }
                    if let done { NoticeRow(done, kind: .done) }
                }
                .lookRows()
                Section {
                    DangerButton("Delete \(item.name)") {
                        dismiss()
                        model.deleteWithUndo(item.name, from: \.house) { model.changeHouse { $0.stopTelling(itemID) } }
                    }
                }
                .lookRows()
            }
            .pushedTitle(item.name)
            .lookPage()
        } else {
            Text("It's been deleted.").navigationTitle("The house")
        }
    }
}

/// Something that needs replacing: adding it, or changing, doing and deleting it.
struct ReplaceForm: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    /// Nil for a new one.
    let item: ReplaceItem?
    @State private var name: String
    @State private var hasOneDate: Bool
    @State private var count: Int
    @State private var unit: HouseEvery.Unit
    @State private var by: Date
    @State private var knowsLast: Bool
    @State private var last: Date
    @State private var note: String
    @State private var problem: String?

    init(item: ReplaceItem?, idea: ReplaceIdea?) {
        self.item = item
        let every = item?.every ?? idea?.every ?? HouseEvery(3, .months), calendar = Calendar.current, now = Date()
        func date(_ stamp: String?) -> Date? { stamp.flatMap { MealDay.date($0, calendar: calendar) } }
        _name = State(initialValue: item?.name ?? idea?.name ?? "")
        _hasOneDate = State(initialValue: item.map { $0.by != nil || $0.every == nil } ?? false)
        _count = State(initialValue: every.count)
        _unit = State(initialValue: every.unit)
        _by = State(initialValue: date(item?.by) ?? calendar.date(byAdding: .month, value: 1, to: now) ?? now)
        _knowsLast = State(initialValue: item?.lastDone != nil)
        _last = State(initialValue: date(item?.lastDone) ?? now)
        _note = State(initialValue: item?.note ?? "")
    }

    /// Every box on the form, kept across a lock and put back (`KeptTyped`).
    private struct Typed: Codable, Equatable {
        var name: String
        var hasOneDate: Bool
        var count: Int
        var unit: HouseEvery.Unit
        var by: Date
        var knowsLast: Bool
        var last: Date
        var note: String
    }

    private var typed: Typed {
        get { Typed(name: name, hasOneDate: hasOneDate, count: count, unit: unit, by: by, knowsLast: knowsLast, last: last, note: note) }
        nonmutating set {
            name = newValue.name
            hasOneDate = newValue.hasOneDate
            count = newValue.count
            unit = newValue.unit
            by = newValue.by
            knowsLast = newValue.knowsLast
            last = newValue.last
            note = newValue.note
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Such as water filter", text: $name, axis: .vertical)
                        .accessibilityLabel("What it is")
                        .accessibilityIdentifier("replace-name")
                    if let problem { NoticeRow(problem, kind: .problem) }
                }
                .lookRows()
                if let item {
                    Section {
                        Button("Done today") {
                            model.changeHouse { $0.done(item.id, now: Date(), calendar: .current) }
                            dismiss()
                        }
                        .accessibilityIdentifier("replace-done")
                    }
                    .lookRows()
                }
                Section {
                    Toggle("By one date", isOn: $hasOneDate)
                    if hasOneDate {
                        DatePicker("By", selection: $by, displayedComponents: .date)
                    } else {
                        Stepper(value: $count, in: HouseEvery.range) { Text(HouseEvery(count, unit).words.capitalisedFirst) }
                        Picker("Counted in", selection: $unit) {
                            ForEach(HouseEvery.Unit.allCases, id: \.self) { Text($0.label(2).capitalisedFirst).tag($0) }
                        }
                    }
                } footer: {
                    FooterText("Go by what the maker says.")
                }
                .lookRows()
                Section {
                    Toggle("I know when it was last done", isOn: $knowsLast)
                    if knowsLast { DatePicker("Last done", selection: $last, in: ...Date(), displayedComponents: .date) }
                }
                .lookRows()
                Section {
                    TextField("Where to buy it, or the size", text: $note, axis: .vertical)
                }
                .lookRows()
                if let item {
                    Section {
                        DangerButton("Delete") {
                            dismiss()
                            model.deleteWithUndo(item.name, from: \.house) { model.changeHouse { $0.deleteReplacing(item.id) } }
                        }
                    }
                    .lookRows()
                }
            }
            .lookPage()
            .navigationTitle(item == nil ? "Needs replacing" : "Change it")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .wayOut(keeping: Binding(get: { typed }, set: { typed = $0 }), as: .replace, of: item?.id.uuidString) { $0.name }
            .saveButton(missing: nil, action: save)
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 480)
        #endif
    }

    private func save() {
        let calendar = Calendar.current
        let every = hasOneDate ? nil : HouseEvery(count, unit), byDay = hasOneDate ? MealDay.stamp(by, calendar: calendar) : nil
        let lastDay = knowsLast ? MealDay.stamp(last, calendar: calendar) : nil
        problem = model.changeHouse {
            try $0.keep(item?.id, name: name, every: every, by: byDay, lastDone: lastDay, note: note, now: Date(), calendar: calendar)
        }
        if problem == nil { dismiss() }
    }
}

// MARK: The washing

/// Usual wash days and where it dries: all there is to set.
struct LaundryView: View {
    @Environment(AppModel.self) private var model
    @State private var newPlace = ""

    var body: some View {
        let plan = model.vault.house.laundry
        Form {
            Section {
                WeekdayToggles(days: Binding(get: { plan.weekdays }, set: { days in change { $0.weekdays = days } }))
            } header: {
                SectionHeader("Usual wash days")
            }
            .lookRows()
            Section {
                ForEach(plan.places) { place in
                    NavigationLink { DryingPlaceView(placeID: place.id) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(place.line)
                            if place.guestsUse { Text("Needed when a guest stays").font(.footnote).foregroundStyle(Brand.inkMuted) }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                if plan.places.count < LaundryPlan.mostPlaces {
                    AddRow("Somewhere it dries, such as Spare room", text: $newPlace, addLabel: "Add a place to dry", wraps: true,
                           fieldLabel: "Somewhere it dries") {
                        let name = newPlace.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !name.isEmpty else { return }
                        change { $0.places.append(DryingPlace.named(name)) }
                        newPlace = ""
                    }
                }
            } header: {
                SectionHeader("Where it dries")
            } footer: {
                FooterText("Tap one to say how many loads it takes, and whether a guest needs it.")
            }
            .lookRows()
            if plan.isSetUp {
                Section {
                    Text(model.washingAnswer).accessibilityIdentifier("washing-answer")
                } header: {
                    SectionHeader("When should I do the washing?")
                } footer: {
                    FooterText("It goes by who is staying, and by the weather for a place outside.")
                }
                .lookRows()
            }
            if plan != LaundryPlan.none {
                Section {
                    DangerButton("Clear the washing") { model.changeHouse { $0.setLaundry(LaundryPlan.none) } }
                }
                .lookRows()
            }
        }
        .pushedTitle("The washing")
        .saysWhatHappened()
        .lookPage()
    }

    private func change(_ change: (inout LaundryPlan) -> Void) {
        var plan = model.vault.house.laundry
        change(&plan)
        model.changeHouse { $0.setLaundry(plan) }
    }
}

/// One place washing dries.
struct DryingPlaceView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let placeID: DryingPlace.ID

    var body: some View {
        if let place = model.vault.house.laundry.places.first(where: { $0.id == placeID }) {
            Form {
                Section {
                    Stepper(value: Binding(get: { place.loads }, set: { loads in change { $0.loads = loads } }), in: DryingPlace.loadsRange) {
                        Text(place.loads == 1 ? "1 load at once" : "\(place.loads) loads at once")
                    }
                    Toggle("A guest who stays needs it", isOn: Binding(get: { place.guestsUse }, set: { on in change { $0.guestsUse = on } }))
                    Toggle("It's outside", isOn: Binding(get: { place.isOutside }, set: { on in change { $0.isOutside = on } }))
                }
                .lookRows()
                Section {
                    DangerButton("Delete \(place.name)") {
                        var plan = model.vault.house.laundry
                        plan.places.removeAll { $0.id == placeID }
                        dismiss()
                        model.deleteWithUndo(place.name, from: \.house) { model.changeHouse { $0.setLaundry(plan) } }
                    }
                }
                .lookRows()
            }
            .pushedTitle(place.name)
            .lookPage()
        } else {
            Text("It's been deleted.").navigationTitle("The washing")
        }
    }

    private func change(_ change: (inout DryingPlace) -> Void) {
        var plan = model.vault.house.laundry
        guard let index = plan.places.firstIndex(where: { $0.id == placeID }) else { return }
        change(&plan.places[index])
        model.changeHouse { $0.setLaundry(plan) }
    }
}

/// The days of the week to choose from, Monday first, as a check-in's form has them.
private struct WeekdayToggles: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Binding var days: Set<Int>

    var body: some View {
        if typeSize.isAccessibilitySize {
            // No room for seven side by side: one switch a row, with the day in full.
            ForEach(CheckInEditor.weekdayOrder, id: \.self) { day in
                Toggle(Calendar.current.weekdaySymbols[day - 1], isOn: isOn(day))
            }
        } else {
            HStack(spacing: 4) {
                ForEach(CheckInEditor.weekdayOrder, id: \.self) { day in
                    Toggle(isOn: isOn(day)) {
                        Text(Calendar.current.veryShortWeekdaySymbols[day - 1]).frame(maxWidth: .infinity, minHeight: 30)
                    }
                    .toggleStyle(.button)
                    .buttonStyle(.bordered)
                    .accessibilityLabel(Calendar.current.weekdaySymbols[day - 1])
                }
            }
        }
    }

    private func isOn(_ day: Int) -> Binding<Bool> {
        Binding(get: { days.contains(day) }, set: { on in if on { days.insert(day) } else { days.remove(day) } })
    }
}

// MARK: Little jobs

/// Which day the bins go, and which bin if they take weeks in turn. Adds one chore or two.
struct BinsForm: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var collected = Calendar.current.component(.weekday, from: Date())
    @State private var takesTurns = false
    @State private var first = ""
    @State private var second = ""
    @State private var evening = CheckInEditor.date(LittleJob.bins.minutes)
    @State private var turns: ChoreTurns?
    @State private var problem: String?

    private var days: BinDays {
        BinDays(collected: collected, bins: takesTurns ? [first, second] : [], minutes: CheckInEditor.minutes(evening))
    }

    private var canAdd: Bool {
        !takesTurns || ![first, second].contains { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    /// Every box on the form, kept across a lock and put back (`KeptTyped`).
    private struct Typed: Codable, Equatable {
        var collected: Int
        var takesTurns: Bool
        var first: String
        var second: String
        var evening: Date
        var turns: ChoreTurns?
    }

    private var typed: Typed {
        get { Typed(collected: collected, takesTurns: takesTurns, first: first, second: second, evening: evening, turns: turns) }
        nonmutating set {
            collected = newValue.collected
            takesTurns = newValue.takesTurns
            first = newValue.first
            second = newValue.second
            evening = newValue.evening
            turns = newValue.turns
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Collected on", selection: $collected) {
                        ForEach(CheckInEditor.weekdayOrder, id: \.self) { Text(Calendar.current.weekdaySymbols[$0 - 1]).tag($0) }
                    }
                    DatePicker("The evening before, at", selection: $evening, displayedComponents: .hourAndMinute)
                }
                .lookRows()
                Section {
                    Toggle("A different bin each week", isOn: $takesTurns)
                    if takesTurns {
                        TextField("The next to go out, such as recycling", text: $first, axis: .vertical).accessibilityLabel("The next bin to go out")
                        TextField("The week after, such as food and garden", text: $second, axis: .vertical).accessibilityLabel("The bin for the week after")
                    }
                } footer: {
                    if canAdd { FooterText(summary) }
                }
                .lookRows()
                TakeTurnsSection(turns: $turns)
                if let problem {
                    Section { NoticeRow(problem, kind: .problem) }
                        .lookRows()
                }
            }
            .lookPage()
            .navigationTitle("Bins")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .wayOut(keeping: Binding(get: { typed }, set: { typed = $0 }), as: .bins) { $0.first }
            .saveButton("Add", missing: WhatIsMissing.bins(takesTurns ? [first, second] : [], mayAdd: model.canWriteReminders), action: add)
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 480)
        #endif
    }

    /// "Put out the recycling on Sunday 3 January, then put out the garden waste a week later."
    private var summary: String {
        days.chores(now: Date(), calendar: .current).map { chore in
            "\(chore.title): \((chore.due ?? Date()).formatted(.dateTime.weekday(.wide).day().month(.wide))), \(chore.repeats.label.lowercased())."
        }.joined(separator: " ")
    }

    private func add() {
        do {
            try model.addBins(days, turns: turns)
            dismiss()
        } catch {
            problem = error.localizedDescription
        }
    }
}

/// On a chore's form: whose week it is, when people share it. Off to start with, and nothing about a chore changes
/// until it is on.
struct TakeTurnsSection: View {
    @Environment(AppModel.self) private var model
    @Binding var turns: ChoreTurns?

    var body: some View {
        let chosen = turns?.people ?? []
        // Someone chosen who has since been renamed can still be taken off.
        let known = model.vault.turnNames
        let names = known + chosen.filter { !known.contains($0) }
        if names.count >= ChoreTurns.fewest {
            Section {
                Toggle("Take turns, a week each", isOn: Binding(
                    get: { !chosen.isEmpty },
                    set: { on in turns = on ? ChoreTurns(people: Array(names.prefix(ChoreTurns.fewest)), now: Date(), calendar: .current) : nil }))
                    .accessibilityIdentifier("take-turns")
                if let turns, !chosen.isEmpty {
                    ForEach(names, id: \.self) { name in
                        Toggle(name, isOn: Binding(get: { chosen.contains(name) }, set: { on in
                            let next = names.filter { $0 == name ? on : chosen.contains($0) }
                            self.turns = next.isEmpty ? nil : turns.with(next, now: Date(), calendar: .current)
                        }))
                    }
                    if turns.isShared {
                        Picker("This week", selection: Binding(
                            get: { turns.who(on: Date(), calendar: .current) ?? "" },
                            set: { self.turns = turns.starting(with: $0, now: Date(), calendar: .current) })) {
                            ForEach(chosen, id: \.self) { Text($0).tag($0) }
                        }
                    } else {
                        NoticeRow("Choose at least two people.")
                    }
                }
            } footer: {
                if let turns, turns.isShared {
                    FooterText("\(turns.words(now: Date(), calendar: .current)). It shows under that name in Inglenook. The widget and Siri go by its list.")
                } else {
                    TipText("Optional, so it isn't always the same person.")
                }
            }
            .lookRows()
        }
    }
}

// MARK: Home

/// Home's one card about the house: the thing most worth saying and the tap that deals with it. The next follows once it is
/// dealt with, and a tap on the words has all of it. Home draws it only when there is something.
struct HomeHouseCard: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeDoor.self) private var door
    let card: HomeCard?
    let now: Date
    @State private var problem: String?

    var body: some View {
        let house = model.houseNow(now: now)
        let due = HouseSays.due(house.due, now: now, calendar: .current)
        if let words = HouseSays.low(house.low) {
            let names = house.low.map(\.name)
            note(words, [due ?? house.tip?.text],
                 also: house.low.map { item in HomeNoteChoice("Just bought \(item.name)", "checkmark") { model.boughtForHouse([item.name]) } }
                     + [HomeNoteChoice("Not now", "clock") { model.changeHouse { $0.notNow(house.low.map(\.id), now: now, calendar: .current) } }]) {
                Button("Add to the list") { model.addToShoppingList(names) }
                    .accessibilityLabel("Add to the list, \(names.formatted(.list(type: .and)))")
            }
        } else if let first = house.due.first, let due {
            note(due, [first.note, house.tip?.text],
                 also: [HomeNoteChoice("In a week", "calendar") { model.changeHouse { $0.inAWeek(first.id, now: now, calendar: .current) } }]) {
                Button("Done today") { model.changeHouse { $0.done(first.id, now: now, calendar: .current) } }
                    .accessibilityLabel("Done today, \(first.name)")
            }
        } else if let tip = house.tip {
            note(tip.text) {
                Button("OK") { model.changeHouse { $0.putAway(tip) } }
                    .accessibilityLabel("OK, the washing")
                    .accessibilityHint("Puts this away")
            }
        } else if let line = house.clothes {
            clothes(line)
        } else if let offer = house.offer {
            note(offer.sentence, also: [HomeNoteChoice("No, keep \(offer.from)", "xmark") { model.changeHouse { $0.decline(offer) } }]) {
                Button("Yes, every \(offer.to) days") { model.changeHouse { $0.accept(offer, now: now, calendar: .current) } }
            }
        }
    }

    private func note<Action: View>(_ title: String, _ lines: [String?] = [], also: [HomeNoteChoice] = [], @ViewBuilder action: () -> Action) -> some View {
        HomeNoteCard(card, title: title, lines: lines.compactMap { $0 }.filter { !$0.isEmpty }.prefix(2).map { HomeNoteLine(words: $0) },
                 identifier: "home-house", open: { door.page = .house }, also: also, action: action)
    }

    /// The one line about clothes, on a day with nothing else about the house to say.
    @ViewBuilder private func clothes(_ line: ClothesLine) -> some View {
        switch line {
        case .putAway(let thing, let child):
            note(ClothesSays.waiting(thing, for: child.name)) {
                Button("OK") { model.changeClothes { $0.saidWaiting(thing.id, for: child.id) } }.accessibilityLabel("OK, clothes put away")
            }
        case .grownOutOf(let old, let child, _):
            let younger = ClothesBook.younger(than: child, in: model.vault.profiles)
            note(ClothesSays.grownOutOf(old, name: child.name), [problem],
                 also: (model.canWriteReminders ? [HomeNoteChoice("Pass on or sell", "checklist") { problem = model.passOn(old) }] : [])
                     + [HomeNoteChoice("Nothing to do", "xmark") { model.changeClothes { $0.dealtWith(old) } }]) {
                Button(younger.map { "Keep for \($0.name)" } ?? "Keep for later") { model.changeClothes { $0.keep(old, for: younger?.id) } }
            }
        case .shoes(let children):
            note(ClothesSays.shoes(children.map(\.name)),
                 also: children.map { child in
                     HomeNoteChoice("\(Possessive.of(child.name)) are too small", "arrow.up.right") { model.changeClothes { $0.need(WornSize.shoes, sizeUp: true, for: child.id) } }
                 }) {
                Button("They fit") { model.changeClothes { $0.shoesFit(children.map(\.id), now: now, calendar: .current) } }
            }
        case .season(let season, let key):
            note(season.words) {
                Button("OK") { model.changeClothes { $0.putAwaySeason(key) } }.accessibilityLabel("OK, a look through")
            }
        }
    }
}

// MARK: What Inglenook knows

/// Everything kept about the house, to change or delete (rule 6).
struct HouseKnownSection: View {
    @Environment(AppModel.self) private var model
    @State private var confirmingDelete = false

    var body: some View {
        let house = model.vault.house
        if house != .empty {
            Section {
                ForEach(Array(house.listings(calendar: .current).enumerated()), id: \.offset) { Text($0.element) }
                ForEach(house.turns.keys.sorted(), id: \.self) { key in
                    if let turns = house.turns[key] {
                        VStack(alignment: .leading, spacing: 4) {
                            // The title is read live, and never kept.
                            Text("\(title(key)): \(turns.words(now: Date(), calendar: .current))")
                            DangerButton("Stop taking turns") { model.stopTurns(key) }
                                .buttonStyle(.borderless)
                                .accessibilityHint("The chore stays in Reminders")
                        }
                        .padding(.vertical, 2)
                    }
                }
                ForEach(Array(house.clothes.listings(profiles: model.vault.profiles).enumerated()), id: \.offset) { Text($0.element) }
                NavigationLink("Change") { HouseView() }
                DangerButton("Delete all of it") { confirmingDelete = true }
                    .confirmationDialog("Delete what is kept about the house?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                        Button("Delete", role: .destructive) {
                            model.changeHouse { $0 = .empty }
                            Task { await model.refreshReminders() }
                        }
                    } message: {
                        Text("What runs out, what needs replacing, the washing, clothes and who takes turns all go. Your shopping list and your chores stay.")
                    }
            } header: {
                SectionHeader("The house")
            } footer: {
                FooterText("What you typed or said, what you bought and when, and the children's sizes. No AI sees these.")
            }
            .lookRows()
        }
    }

    private func title(_ key: String) -> String {
        model.reminders.first { $0.noteKey == key || $0.id == key }?.title ?? "A chore"
    }
}

#if DEBUG
/// A form over the house's screen, as the sheet it is, for a test or a shot.
struct HouseFormScreen: View {
    enum Which { case replace, bins, turns }
    @Environment(AppModel.self) private var model
    let form: Which
    @State private var showing = false

    private var chore: FamilyReminder? { model.reminders.first { $0.id == "seed-bins" } }

    var body: some View {
        HouseView()
            .task {
                // A sheet opened as the tabs appear is sometimes dropped.
                try? await Task.sleep(for: .seconds(0.7))
                // On a slow Mac the chore isn't read yet, and the form would open as a new reminder.
                var tries = 0
                while form == .turns, chore == nil, tries < 100, !Task.isCancelled {
                    try? await Task.sleep(for: .milliseconds(100))
                    tries += 1
                }
                showing = true
            }
            .sheet(isPresented: $showing) {
                Group {
                    switch form {
                    case .replace: ReplaceForm(item: model.vault.house.replacing.first, idea: .waterFilter)
                    case .bins: BinsForm()
                    case .turns: ReminderEditorView(seed: ReminderSeed(existing: chore))
                    }
                }
                .talksInFront()
            }
    }
}
#endif
