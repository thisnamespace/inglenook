import InglenookCore
import SwiftUI

// People who visit (Michael, 29 Dec 2026): who they are, when they are coming, and getting ready for them.
// Kept apart from the family. Reached from Settings, People and invites and What Inglenook knows, and shown on the home
// day by one card in the days before a visit.

/// Everyone who visits, with a line to add someone.
struct VisitorsView: View {
    @Environment(AppModel.self) private var model
    @State private var newName = ""
    @State private var error: String?

    var body: some View {
        let book = model.vault.visitors
        let today = MealDay.stamp(Date(), calendar: .current)
        List {
            // Said once, and put away by a tap.
            if !book.noteSeen {
                Section {
                    NoticeRow(VisitorBook.whatToNote)
                    Button("OK") { model.update { $0.visitors.noteSeen = true } }
                        .accessibilityHint("It isn't said again")
                }
                .lookRows()
            }
            Section {
                if book.people.isEmpty {
                    EmptyState(title: "No one yet", systemImage: "figure.wave",
                               message: "Add someone who visits, such as a grandparent or a babysitter, and Inglenook can help you get ready for them.")
                }
                ForEach(book.byName) { visitor in
                    NavigationLink { VisitorView(visitorID: visitor.id) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(visitor.name)
                            Text(line(visitor, book.upcoming(visitor.id, today: today).first))
                                .font(.footnote)
                                .foregroundStyle(Brand.inkMuted)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                AddRow("Name", text: $newName, addLabel: "Add someone who visits", add: add)
                if let error { NoticeRow(error, kind: .problem) }
            } footer: {
                FooterText("Kept apart from your family, on this device. No AI is shown what you note about them. A visitor's name you type in the conversation goes to a cloud brain as your family's names do.")
            }
            .lookRows()
            SitterSheetLink()
        }
        .pushedTitle("People who visit")
        .lookPage()
    }

    private func line(_ visitor: Visitor, _ next: Visit?) -> String {
        guard let next else { return visitor.kind.label }
        return "\(visitor.kind.label), \(VisitText.coming(next))"
    }

    private func add() {
        var book = model.vault.visitors
        do {
            try book.add(named: newName, family: model.vault.familyNames)
            model.update { $0.visitors = book }
            newName = ""
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// The words for a visit's days.
enum VisitText {
    /// "today", "tomorrow", "Saturday", or "Saturday 9 January" from a week away.
    static func day(_ stamp: String, now: Date = HomeClock.now) -> String {
        let calendar = Calendar.current
        guard let date = MealDay.date(stamp, calendar: calendar) else { return stamp }
        if calendar.isDate(date, inSameDayAs: now) { return "today" }
        let away = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: date).day ?? 0
        if away == 1 { return "tomorrow" }
        return (2...6).contains(away) ? date.formatted(.dateTime.weekday(.wide)) : date.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }

    /// The same after "coming": "on Saturday", but "today" and "tomorrow" as they are.
    static func on(_ stamp: String) -> String {
        let words = day(stamp)
        return words == "today" || words == "tomorrow" ? words : "on \(words)"
    }

    /// "coming on Saturday at 14:00, until Monday", or "here until Monday" once they have come.
    static func coming(_ visit: Visit) -> String {
        if visit.day < MealDay.stamp(HomeClock.now, calendar: .current) { return "here until \(day(visit.until))" }
        var words = "coming \(on(visit.day))"
        if let arrives = visit.arrives { words += " at \(CheckInText.clock(arrives))" }
        if let last = visit.lastDay { words += ", until \(day(last))" }
        return words
    }

    /// The same under their name: "Tomorrow at 14:00", "Here until Monday".
    static func when(_ visit: Visit) -> String {
        let words = coming(visit).replacingOccurrences(of: "coming on ", with: "").replacingOccurrences(of: "coming ", with: "")
        return words.prefix(1).uppercased() + words.dropFirst()
    }

    /// "Dinner on Saturday", "Dinner today".
    static func meal(_ slot: MealSlot, _ stamp: String) -> String { "\(slot.label) \(on(stamp))" }

    static func degrees(_ celsius: Double) -> String {
        Measurement(value: celsius, unit: UnitTemperature.celsius)
            .formatted(.measurement(width: .abbreviated, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0...1))))
    }
}

/// One visitor: everything noted about them, to change or delete, and when they are coming.
struct VisitorView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let visitorID: Visitor.ID
    @State private var name = ""
    @State private var room = ""
    @State private var note = ""
    @State private var newTags: [Visitor.Field: String] = [:]
    @State private var error: String?
    @State private var saying = false
    @State private var confirmingDelete = false
    /// Read live as the page opens and gone with it: only the days are counted.
    @State private var pastEvents: [FamilyEvent] = []

    var body: some View {
        if let visitor = model.vault.visitors.visitor(visitorID) {
            form(visitor)
        } else {
            Text("They've been deleted.").navigationTitle("People who visit")
        }
    }

    private func form(_ visitor: Visitor) -> some View {
        Form {
            Section {
                TextField("Name", text: $name).onSubmit(saveName)
                Picker("Who they are", selection: Binding(get: { visitor.kind }, set: { kind in model.update { $0.visitors.set(visitorID, kind: kind) } })) {
                    ForEach(VisitorKind.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                if let error { NoticeRow(error, kind: .problem) }
            }
            .lookRows()

            comingSection(visitor)
            if visitor.kind == .babysitter { SitterSheetLink() }
            suggestionSection

            ForEach(Visitor.Field.allCases, id: \.self) { tagSection($0, in: visitor) }
            roomSection(visitor)

            Section {
                TextField("Note", text: $note, axis: .vertical)
                    .onChange(of: note) { _, value in
                        if value.count > Visitor.maxNoteLength { note = String(value.prefix(Visitor.maxNoteLength)) }
                    }
            } header: {
                SectionHeader("Note")
            } footer: {
                FooterText("Up to \(Visitor.maxNoteLength) characters. No AI sees it.")
            }
            .lookRows()

            pastSection(visitor)

            Section {
                Button("Delete \(visitor.name)", role: .destructive) { confirmingDelete = true }
            }
            .lookRows()
        }
        .pushedTitle(visitor.name)
        .sheet(isPresented: $saying) { ComingSheet(visitor: visitor).talksInFront() }
        .confirmationDialog("Delete \(visitor.name)?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                model.update { $0.visitors.remove(visitorID) }
                dismiss()
            }
        } message: {
            Text("Everything noted about them goes, with their visits and what Inglenook learned. Your calendar and shopping list are not touched.")
        }
        .onAppear {
            name = visitor.name
            room = visitor.room
            note = visitor.note
            pastEvents = model.pastEventsForVisits()
        }
        .savesAsItGoes {
            saveName()
            saveWords()
        }
        .lookPage()
    }

    // MARK: Coming

    @ViewBuilder private func comingSection(_ visitor: Visitor) -> some View {
        let upcoming = model.vault.visitors.upcoming(visitorID, today: MealDay.stamp(Date(), calendar: .current))
        Section {
            ForEach(upcoming) { visit in
                NavigationLink { VisitReadyView(visitID: visit.id) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        let words = VisitText.coming(visit)
                        Text(words.prefix(1).uppercased() + words.dropFirst())
                        Text(visit.isReady ? "Ready for them" : "See what to get ready")
                            .font(.footnote)
                            .foregroundStyle(Brand.inkMuted)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            ForEach(model.visitOffers(for: visitorID)) { offer in VisitOfferRows(offer: offer) }
            Button("Say when they're coming") { saying = true }
        } header: {
            SectionHeader("Coming")
        }
        .lookRows()
    }

    @ViewBuilder private var suggestionSection: some View {
        let suggestions = model.vault.visitorSuggestions(for: visitorID, pastEvents: pastEvents, now: Date(), calendar: .current)
        if !suggestions.isEmpty {
            Section {
                ForEach(suggestions) { suggestion in
                    Text(suggestion.sentence(weekdays: Calendar.current.weekdaySymbols))
                    Button("Yes, remember it") {
                        var book = model.vault.visitors
                        do {
                            try book.keep(suggestion)
                            model.update { $0.visitors = book }
                        } catch {
                            self.error = error.localizedDescription
                        }
                    }
                    Button("No") { model.update { $0.visitors.dismiss(suggestion) } }
                        .accessibilityHint("It isn't asked again")
                }
            } header: {
                SectionHeader("Noticed")
            } footer: {
                FooterText("Counted on this device, with no AI. Only the answer is kept, never the events. Switch it off in What Inglenook knows, Learning from, People who visit.")
            }
            .lookRows()
        }
    }

    // MARK: What is noted

    private func tagSection(_ field: Visitor.Field, in visitor: Visitor) -> some View {
        let tags = visitor.tags(field)
        return Section {
            ForEach(tags) { tag in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tag.text)
                        if tag.learned { Text(tag.provenance).font(.footnote).foregroundStyle(Brand.inkMuted) }
                    }
                    .accessibilityElement(children: .combine)
                    #if os(macOS)
                    Spacer()
                    Button(role: .destructive) {
                        model.update { $0.visitors.removeTag(tag.id, from: field, for: visitorID) }
                    } label: {
                        Label("Remove \(tag.text)", systemImage: "minus.circle")
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    #endif
                }
            }
            .onDelete { offsets in
                let gone = offsets.map { tags[$0].id }
                model.update { vault in gone.forEach { vault.visitors.removeTag($0, from: field, for: visitorID) } }
            }
            AddRow(field.newPrompt, text: Binding(get: { newTags[field] ?? "" }, set: { newTags[field] = $0 }),
                   addLabel: field.newPrompt) { addTag(field) }
        } header: {
            SectionHeader(field.name)
        } footer: {
            FooterText(field.example + ".")
        }
        .lookRows()
    }

    private func roomSection(_ visitor: Visitor) -> some View {
        Section {
            TextField("Room, such as Spare room", text: $room).onSubmit(saveWords)
            if let warmth = visitor.warmth {
                Stepper(value: Binding(get: { warmth }, set: { degrees in model.update { $0.visitors.setWarmth(degrees, for: visitorID) } }),
                        in: RoomWarmth.range, step: RoomWarmth.step) {
                    Text("Likes it at \(VisitText.degrees(warmth))")
                }
                Button("Take the temperature away") { model.update { $0.visitors.setWarmth(nil, for: visitorID) } }
            } else {
                Button("Add how warm they like it") { model.update { $0.visitors.setWarmth(RoomWarmth.start, for: visitorID) } }
            }
        } header: {
            SectionHeader("Their room")
        } footer: {
            FooterText("A note for you. Inglenook doesn't change your heating.")
        }
        .lookRows()
    }

    @ViewBuilder private func pastSection(_ visitor: Visitor) -> some View {
        let past = model.vault.visitors.past(visitorID, today: MealDay.stamp(Date(), calendar: .current))
        if !visitor.usualDays.isEmpty || !past.isEmpty {
            Section {
                ForEach(visitor.usualDays) { day in
                    row("Often comes on a \(Calendar.current.weekdaySymbols[(day.weekday - 1 + 7) % 7])", day.provenance) {
                        model.update { $0.visitors.removeUsualDay(day.weekday, for: visitorID) }
                    }
                }
                ForEach(past) { visit in
                    row("Came \(VisitText.on(visit.day))",
                        visit.bought.isEmpty ? "You said they were coming" : "On the shopping list for them: \(visit.bought.formatted(.list(type: .and)))") {
                        model.update { $0.visitors.removeVisit(visit.id) }
                    }
                }
            } header: {
                SectionHeader("Before now")
            } footer: {
                FooterText("Visits are kept for six months after they end, to count what is usual.")
            }
            .lookRows()
        }
    }

    private func row(_ title: String, _ detail: String, delete: @escaping () -> Void) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail).font(.footnote).foregroundStyle(Brand.inkMuted)
            }
            .accessibilityElement(children: .combine)
            #if os(macOS)
            Spacer()
            Button(role: .destructive, action: delete) { Label("Delete \(title)", systemImage: "minus.circle") }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
            #endif
        }
        .swipeActions { Button("Delete", role: .destructive, action: delete) }
    }

    // MARK: Saving

    private func addTag(_ field: Visitor.Field) {
        var book = model.vault.visitors
        do {
            try book.addTag(newTags[field] ?? "", to: field, for: visitorID)
            model.update { $0.visitors = book }
            newTags[field] = ""
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// A name that can't be used is put back as it was, with why.
    private func saveName() {
        guard let visitor = model.vault.visitors.visitor(visitorID), name != visitor.name else { return }
        var book = model.vault.visitors
        do {
            try book.rename(visitorID, to: name, family: model.vault.familyNames)
            model.update { $0.visitors = book }
            error = nil
        } catch {
            self.error = error.localizedDescription
            name = visitor.name
        }
    }

    private func saveWords() {
        guard let visitor = model.vault.visitors.visitor(visitorID), room != visitor.room || note != visitor.note else { return }
        model.update { $0.visitors.set(visitorID, room: room, note: note) }
    }
}

/// "Is Gran coming on Saturday?", from an event with their name in it. Asked once for each day.
struct VisitOfferRows: View {
    @Environment(AppModel.self) private var model
    let offer: VisitOffer

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Is \(offer.name) coming \(VisitText.on(offer.day))?")
            Text("Your calendar has \u{201C}\(offer.title)\u{201D}.").font(.footnote).foregroundStyle(Brand.inkMuted)
        }
        .accessibilityElement(children: .combine)
        Button("Yes, they're coming") {
            model.update { _ = try? $0.accept(offer, now: Date(), calendar: .current) }
        }
        Button("No") { model.update { $0.visitors.dismiss(offer) } }
            .accessibilityHint("It isn't asked again for that day")
    }
}

/// Says when someone is coming: a day, a time and a last day if they matter, or an event that has them all.
struct ComingSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let visitor: Visitor
    @State private var day = Date()
    @State private var hasTime = false
    @State private var staysOver = false
    @State private var last = Date()
    @State private var events: [FamilyEvent] = []
    @State private var problem: String?

    /// Every box on the form, kept across a lock and put back (`KeptTyped`).
    private struct Typed: Codable, Equatable {
        var day: Date
        var hasTime: Bool
        var staysOver: Bool
        var last: Date
    }

    private var typed: Typed {
        get { Typed(day: day, hasTime: hasTime, staysOver: staysOver, last: last) }
        nonmutating set {
            day = newValue.day
            hasTime = newValue.hasTime
            staysOver = newValue.staysOver
            last = newValue.last
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("Day", selection: $day, in: Calendar.current.startOfDay(for: Date())...,
                               displayedComponents: hasTime ? [.date, .hourAndMinute] : [.date])
                    Toggle("Say what time", isOn: $hasTime)
                    Toggle("Staying over", isOn: $staysOver)
                    if staysOver {
                        DatePicker("Last day", selection: $last, in: day..., displayedComponents: .date)
                    }
                    if let problem { NoticeRow(problem, kind: .problem) }
                }
                .lookRows()
                if !events.isEmpty {
                    Section {
                        ForEach(events) { event in
                            Button { choose(event) } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(event.title).foregroundStyle(Color.primary)
                                    Text(when(event)).font(.footnote).foregroundStyle(Brand.inkMuted)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                            }
                            .accessibilityHint("Uses its day and time")
                        }
                    } header: {
                        SectionHeader("Or use an event")
                    } footer: {
                        FooterText("Only the day and time are kept, never the event. The next four weeks are shown.")
                    }
                    .lookRows()
                }
            }
            .lookPage()
            .navigationTitle("\(visitor.name) is coming")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .wayOut(keeping: Binding(get: { typed }, set: { typed = $0 }), as: .visit, within: visitor.id.uuidString) { _ in visitor.name }
            .saveButton(missing: nil, action: save)
            .onAppear(perform: start)
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 440)
        #endif
    }

    private func start() {
        let calendar = Calendar.current, now = Date()
        let likely = model.vault.visitors.likelyDay(for: visitor.id, now: now, calendar: calendar)
        if let date = MealDay.date(likely, calendar: calendar) {
            day = calendar.date(bySettingHour: 12, minute: 0, second: 0, of: date) ?? date
            last = calendar.date(byAdding: .day, value: 1, to: day) ?? day
        }
        guard let end = calendar.date(byAdding: .day, value: 28, to: now) else { return }
        events = model.events(from: calendar.startOfDay(for: now), to: end)
            .filter { $0.takesTime && $0.start >= calendar.startOfDay(for: now) }.sorted { $0.start < $1.start }
    }

    private func when(_ event: FamilyEvent) -> String {
        event.isAllDay ? event.start.formatted(.dateTime.weekday(.wide).day().month(.wide))
            : event.start.formatted(.dateTime.weekday(.wide).day().month(.wide).hour().minute())
    }

    private func choose(_ event: FamilyEvent) {
        day = event.start
        hasTime = !event.isAllDay
        // An all-day event ends at midnight: its last day is the one before.
        let end = max(event.start, event.end.addingTimeInterval(-1))
        staysOver = !Calendar.current.isDate(end, inSameDayAs: event.start)
        last = staysOver ? end : day
    }

    private func save() {
        let calendar = Calendar.current
        let parts = calendar.dateComponents([.hour, .minute], from: day)
        var book = model.vault.visitors
        do {
            try book.coming(visitor.id, on: MealDay.stamp(day, calendar: calendar),
                            until: staysOver ? MealDay.stamp(last, calendar: calendar) : nil,
                            arrives: hasTime ? (parts.hour ?? 0) * 60 + (parts.minute ?? 0) : nil, now: Date(), calendar: calendar)
            model.update { $0.visitors = book }
            dismiss()
        } catch {
            problem = error.localizedDescription
        }
    }
}

/// Getting ready for one visit: a proposal to look over, change, and accept with one tap. Allergies first.
struct VisitReadyView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let visitID: Visit.ID
    /// What is left ticked, by name.
    @State private var chosen: Set<String> = []
    @State private var extras: [String] = []
    @State private var newThing = ""
    @State private var eating: Set<String> = []
    @State private var started = false

    var body: some View {
        if let plan = model.vault.visitPlan(visitID) {
            form(plan)
        } else {
            Text("This visit has been deleted.").navigationTitle("Get ready")
        }
    }

    private func form(_ plan: VisitPlan) -> some View {
        let name = plan.visitor.name
        return Form {
            VisitAllergySection(plan: plan)

            Section {
                ForEach(plan.toAdd + extras, id: \.self) { thing in Toggle(thing, isOn: ticked(thing)) }
                ForEach(plan.alsoLike, id: \.self) { thing in
                    Toggle(isOn: ticked(thing)) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(thing)
                            Text("Something they like").font(.footnote).foregroundStyle(Brand.inkMuted)
                        }
                    }
                }
                AddRow("Add something else", text: $newThing, addLabel: "Add it for this visit") {
                    let thing = String(newThing.trimmingCharacters(in: .whitespacesAndNewlines).prefix(GroceryItem.maxNameLength))
                    guard !thing.isEmpty else { return }
                    if !(plan.toAdd + plan.alsoLike + extras).contains(thing) { extras.append(thing) }
                    chosen.insert(thing)
                    newThing = ""
                }
            } header: {
                SectionHeader("For the shopping list")
            } footer: {
                FooterText(already(plan))
            }
            .lookRows()

            if !plan.meals.isEmpty {
                Section {
                    ForEach(plan.meals) { meal in
                        Toggle(isOn: Binding(get: { eating.contains(meal.id) },
                                             set: { on in if on { eating.insert(meal.id) } else { eating.remove(meal.id) } })) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(VisitText.meal(meal.slot, meal.day))
                                Text(meal.title).font(.footnote).foregroundStyle(Brand.inkMuted)
                            }
                        }
                    }
                } header: {
                    SectionHeader("Is \(name) eating?")
                } footer: {
                    FooterText("The shopping for these meals then counts one more, next time you add it From the meals.")
                }
                .lookRows()
            }

            if plan.visitor.warmth != nil || !plan.visitor.room.isEmpty {
                Section {
                    ValueRow(plan.visitor.room.isEmpty ? "Their room" : plan.visitor.room,
                             value: plan.visitor.warmth.map(VisitText.degrees) ?? "No temperature noted")
                } footer: {
                    FooterText("A reminder for you. Inglenook doesn't change your heating.")
                }
                .lookRows()
            }

            Section {
                Button(confirmTitle(plan)) {
                    _ = model.getReady(visitID, adding: (plan.toAdd + plan.alsoLike + extras).filter(chosen.contains), eating: eating)
                    dismiss()
                }
                if plan.wantsAttention {
                    Button("Not now") {
                        model.update { $0.putAwayVisit(visitID) }
                        dismiss()
                    }
                    .accessibilityHint("Takes it off Home. It's still on their page")
                }
            } footer: {
                FooterText("Nothing changes until you tap.")
            }
            .lookRows()

            Section {
                Button("Delete this visit", role: .destructive) {
                    model.update { $0.visitors.removeVisit(visitID) }
                    dismiss()
                }
            } footer: {
                FooterText("Nothing already on the shopping list is taken off.")
            }
            .lookRows()
        }
        .pushedTitle("\(name), \(VisitText.day(plan.visit.day))")
        .onAppear {
            guard !started else { return }
            started = true
            chosen = Set(plan.toAdd)
            eating = Set(plan.meals.filter(\.countedIn).map(\.id))
        }
        .lookPage()
    }

    private func ticked(_ thing: String) -> Binding<Bool> {
        Binding(get: { chosen.contains(thing) }, set: { on in if on { chosen.insert(thing) } else { chosen.remove(thing) } })
    }

    private func already(_ plan: VisitPlan) -> String {
        var parts: [String] = []
        if !plan.onTheList.isEmpty { parts.append("On the list or bought already: \(plan.onTheList.formatted(.list(type: .and))).") }
        if !plan.inTheCupboard.isEmpty { parts.append("Always in the cupboard: \(plan.inTheCupboard.formatted(.list(type: .and))).") }
        if parts.isEmpty { parts.append("Things to have in are kept on \(plan.visitor.name)'s page.") }
        return parts.joined(separator: " ")
    }

    private func confirmTitle(_ plan: VisitPlan) -> String {
        let count = (plan.toAdd + plan.alsoLike + extras).filter(chosen.contains).count
        switch count {
        case 0: return "Save"
        case 1: return "Add 1 thing to the shopping list"
        default: return "Add \(count) things to the shopping list"
        }
    }
}

/// Their allergies, always, and what each planned dish has that they can't. Nothing here is softened, and
/// finding nothing never reads as an all-clear.
struct VisitAllergySection: View {
    let plan: VisitPlan

    var body: some View {
        if plan.visitor.allergyLine != nil || !plan.dishes.isEmpty {
            Section {
                if let line = plan.visitor.allergyLine { NoticeRow(line, kind: .warning) }
                if plan.nothingFound { NoticeRow(MealCheck.nothingFound, kind: .note) }
                ForEach(plan.dishes) { VisitDishRows(dish: $0) }
            } header: {
                SectionHeader(plan.visitor.allergyLine == nil ? "Worth a look" : "Allergies first")
            } footer: {
                if plan.visitor.allergyLine != nil { FooterText(MealCheck.caution) }
            }
            .lookRows()
        }
    }
}

/// One dish and each thing to know about it.
struct VisitDishRows: View {
    let dish: VisitDish

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(VisitText.meal(dish.slot, dish.day)): \(dish.title)").font(.subheadline.weight(.semibold))
            ForEach(dish.allergies) { NoticeRow($0.text, kind: $0.isSerious ? .warning : .note) }
            ForEach(dish.avoids, id: \.self) { NoticeRow($0, kind: .note) }
        }
        .padding(.vertical, 4)
    }
}

/// The home day's one card about a visit: who and when, what they can't have, and one tap for what to have in. Or an event
/// that may be a visit.
struct HomeVisitCard: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeDoor.self) private var door
    let card: HomeCard?
    /// For a home with visitors off it: only a visit with an allergy to say.
    let warningsOnly: Bool
    /// What the last tap did, in the card's place.
    @State private var done: String?

    var body: some View {
        switch warningsOnly ? model.visitWarning : model.visitCard {
        case .ready(let plan): ready(plan)
        case .offer(let offer):
            HomeNote(card, title: "Is \(offer.name) coming \(VisitText.on(offer.day))?", lines: [HomeNoteLine(words: "Your calendar has \u{201C}\(offer.title)\u{201D}.")],
                     also: [HomeNoteChoice("No, they're not", "xmark") { model.update { $0.visitors.dismiss(offer) } }]) {
                Button("Yes, they're coming") { model.update { _ = try? $0.accept(offer, now: HomeClock.now, calendar: .current) } }
            }
        case nil:
            if let done { HomeNote(card, title: done) }
        }
    }

    private func ready(_ plan: VisitPlan) -> some View {
        // What they can't have before anything to buy.
        HomeNote(card, title: plan.visitor.name,
                 lines: [HomeNoteLine(words: VisitText.when(plan.visit))] + (plan.warning.map { [HomeNoteLine(words: $0, warns: true)] } ?? []),
                 identifier: "home-visit", open: { door.page = .visit(plan.id) },
                 also: [HomeNoteChoice("Look and change first", "pencil") { door.page = .visit(plan.id) },
                        HomeNoteChoice("Not now", "clock") {
                            done = nil
                            model.update { $0.putAwayVisit(plan.id) }
                        }]) {
            if let words = plan.addWords {
                Button(words) { done = model.getReady(plan.id, adding: plan.toAdd, eating: plan.visit.eating) }
                    .accessibilityLabel("\(words) to the shopping list")
                    .accessibilityIdentifier("home-visit-add")
            }
        }
    }
}

/// What Inglenook knows, People who visit (rule 6).
struct VisitorsKnownSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if !model.vault.visitors.people.isEmpty {
            Section {
                NavigationLink { VisitorsView() } label: {
                    ValueRow("People who visit", value: "\(model.vault.visitors.people.count)")
                }
            } footer: {
                FooterText("What you noted about each person who visits, when they came, what went on the shopping list for them, and any day they often come on. Tap to change or delete it. No AI sees these.")
            }
            .lookRows()
        }
    }
}

/// Who is visiting on a day in the week of meals. Written beside the plan and never into it.
struct VisitorDayRows: View {
    @Environment(AppModel.self) private var model
    let day: String

    var body: some View {
        ForEach(model.vault.visitorLines(on: day)) { line in
            VStack(alignment: .leading, spacing: 2) {
                Text(line.text).font(.subheadline).foregroundStyle(Brand.inkMuted)
                if line.checkAllergies {
                    Label("Check for allergies", systemImage: "exclamationmark.triangle")
                        .font(.subheadline)
                        .foregroundStyle(Brand.emberInk)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }
}

/// On one meal's screen: what a visitor who is here then can't have.
struct VisitorMealSection: View {
    @Environment(AppModel.self) private var model
    let day: String
    let slot: MealSlot

    var body: some View {
        let dishes = model.vault.visitorDishes(on: day, at: slot)
        if !dishes.isEmpty {
            Section {
                ForEach(Array(dishes.enumerated()), id: \.offset) { VisitDishRows(dish: $0.element) }
            } header: {
                SectionHeader("For who is visiting")
            }
            .lookRows()
        }
    }
}
