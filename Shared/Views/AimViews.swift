import InglenookCore
import SwiftUI

// Family aims (health plan, H5, agreed by Michael 28 Dec 2026): something to do together, one total for the
// whole family, and a kind word when you get there. Reached from Settings, People and invites, from What Inglenook knows and
// from its card on home. The Board has one small line, if you say so. Nothing here says who did it, who didn't,
// or that a workout offered the tick.

/// Every aim, ideas to start one from, and what this device shows and offers.
struct AimsView: View {
    @Environment(AppModel.self) private var model
    @State private var making: AimForm.Subject?

    var body: some View {
        let today = MealDay.stamp(Date(), calendar: .current)
        let running = model.vault.aims.running(today: today), past = model.vault.aims.past(today: today)
        List {
            if running.isEmpty, past.isEmpty {
                Section {
                    EmptyState(title: "No family aims yet", systemImage: "figure.2.and.child.holdinghands",
                               message: "Pick something to do together, such as a few family walks this month, and tick it off as you go.")
                }
                .lookRows()
            }
            StepsTodaySection()
            if !running.isEmpty {
                Section {
                    ForEach(running) { aim in link(aim) }
                } header: {
                    SectionHeader("Doing now")
                }
                .lookRows()
            }
            start
            AskToBuildSection(build: .aim)
            if !past.isEmpty {
                Section {
                    ForEach(past) { aim in link(aim) }
                } header: {
                    SectionHeader("Done")
                }
                .lookRows()
            }
            choices
        }
        .pushedTitle("Family aims")
        .task(id: [model.stepsOn, model.numbersHidden]) { await model.refreshSteps() }
        .sheet(item: $making) { AimForm(subject: $0).talksInFront() }
        .lookPage()
    }

    private func link(_ aim: FamilyAim) -> some View {
        NavigationLink { AimView(aimID: aim.id) } label: { AimRow(aim: aim) }
    }

    private var start: some View {
        Section {
            Button("Make your own", systemImage: "plus") { making = AimForm.Subject() }
                .accessibilityIdentifier("aim-new")
            ForEach(AimIdea.allCases) { idea in
                Button { making = AimForm.Subject(idea: idea) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(idea.title).foregroundStyle(Color.primary)
                        Text(idea.words(now: Date(), calendar: .current)).font(.footnote).foregroundStyle(Brand.inkMuted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .accessibilityHint("Opens the form, to change before you save")
            }
        } header: {
            SectionHeader("Start one")
        } footer: {
            FooterText("There is one total for the whole family, and each day counts once, whoever ticks it.")
        }
        .lookRows()
    }

    @ViewBuilder private var choices: some View {
        let aims = model.vault.aims
        Section {
            Toggle("Show in Calendar, Everyone", isOn: Binding(get: { aims.onBoard }, set: { on in model.changeAims { $0.onBoard = on } }))
        } footer: {
            FooterText("One line on this device's Board: what you're doing and the family's total.")
        }
        .lookRows()
        #if os(iOS)
        if model.planPerson != nil {
            Section {
                Toggle("Offer to count my workouts", isOn: Binding(get: { aims.offersWorkouts }, set: { on in model.changeAims { $0.offersWorkouts = on } }))
                if aims.offersWorkouts {
                    if !model.activityOn {
                        SourceSettingsLink(id: .healthActivity) { Text("Activity is off. Switch it on for this to work") }
                    } else if model.numbersHidden {
                        NoticeRow("Your health numbers are out of sight, so nothing is offered.")
                    }
                }
            } footer: {
                FooterText("When you're taking part and Apple Health has a walk, run, ride or swim of yours that fits, it asks whether to count it. It is read on this device when you look. Nothing counts until you tap, and only the day is kept. A child's is never read.")
            }
            .lookRows()
        }
        #endif
    }
}

/// An aim in a list or on home: what it is, how it is going in words, and the same as a bar.
struct AimRow: View {
    let aim: FamilyAim

    var body: some View {
        let today = MealDay.stamp(Date(), calendar: .current)
        VStack(alignment: .leading, spacing: 4) {
            Text(aim.title).font(.headline).foregroundStyle(Color.primary)
            Text(AimWords.line(aim, today: today, calendar: .current)).font(.subheadline).foregroundStyle(Brand.inkMuted)
            if aim.state(today: today) != .finished { StarBar(fraction: Double(aim.total) / Double(max(aim.times, 1))).padding(.top, 2) }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Ticking today off, by hand, with Undo, and a star for a child who took part if the aim gives one.
struct AimTickRows: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    let aim: FamilyAim

    var body: some View {
        let today = MealDay.stamp(Date(), calendar: .current)
        if aim.isReached {
            Label { Text(AimWords.celebration) } icon: { Image(systemName: "leaf").foregroundStyle(Brand.tileInk) }
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.primary)
        }
        if aim.days.contains(today) {
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                : AnyLayout(HStackLayout(spacing: 12))
            layout {
                Label("Counted today", systemImage: "checkmark.circle")
                    .foregroundStyle(Color.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button("Undo") { model.untickAim(aim.id, on: today) }
                    .buttonStyle(.bordered)
                    .accessibilityLabel("Undo today, \(aim.title)")
            }
        } else if aim.mayCount(today, today: today) {
            Button("We did it today") { model.tickAim(aim.id, on: today) }
                .buttonStyle(.bordered)
                .accessibilityLabel("We did it today, \(aim.title)")
                .accessibilityIdentifier("aim-tick")
        }
        AimStarRows(aim: aim, day: today)
    }
}

/// "Give Percy a star", for a child taking part who collects stars. By a person's tap each time, and gone once given.
private struct AimStarRows: View {
    @Environment(AppModel.self) private var model
    let aim: FamilyAim
    let day: String

    var body: some View {
        ForEach(model.aimStars(aim.id, on: day)) { child in
            Button("Give \(child.name) a star", systemImage: "star") { model.giveAimStar(aim.id, to: child, on: day) }
                .buttonStyle(.bordered)
                .accessibilityHint("For taking part")
        }
    }
}

/// "You logged a walk today. Count it?" Read from Apple Health as the screen shows, and kept nowhere.
private struct AimOfferRows: View {
    @Environment(AppModel.self) private var model
    let offer: AimOffer
    let answered: () -> Void

    var body: some View {
        Text(offer.question(now: Date(), calendar: .current))
            .foregroundStyle(Color.primary)
            .fixedSize(horizontal: false, vertical: true)
        Button("Yes, count it") {
            model.tickAim(offer.aim, on: offer.day)
            answered()
        }
        .buttonStyle(.bordered)
        .accessibilityLabel("Yes, count it for \(offer.title)")
        .accessibilityIdentifier("aim-offer-yes")
        Button("No") {
            model.passAimOffer(offer)
            answered()
        }
        .buttonStyle(.bordered)
        .accessibilityLabel("No, don't count it")
        .accessibilityHint("It isn't asked again for that day")
    }
}

/// One aim: how it is going, ticking it off, the days it was done, and changing or ending it.
struct AimView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let aimID: FamilyAim.ID
    /// Yesterday to start with: today has a button of its own.
    @State private var otherDay = Date().addingTimeInterval(-86_400)
    @State private var changing: AimForm.Subject?
    @State private var planning: EditorSeed?
    @State private var offer: AimOffer?
    @State private var confirmingDelete = false

    var body: some View {
        if let aim = model.vault.aims.aim(aimID) {
            form(aim)
        } else {
            Text("This aim has been deleted.").navigationTitle("Family aims")
        }
    }

    private func form(_ aim: FamilyAim) -> some View {
        let today = MealDay.stamp(Date(), calendar: .current)
        let state = aim.state(today: today)
        return Form {
            Section {
                AimRow(aim: aim)
                if let people = AimWords.people(aim, in: model.vault.profiles) { Text("With \(people)").foregroundStyle(Color.primary) }
                if state != .finished { AimTickRows(aim: aim) }
            }
            .lookRows()

            if let offer, offer.aim == aimID {
                Section {
                    AimOfferRows(offer: offer) { self.offer = nil }
                } header: {
                    SectionHeader("From your day")
                } footer: {
                    FooterText("From Apple Health, on this device. A yes keeps the day and nothing else.")
                }
                .lookRows()
            }

            if state != .reached, aim.starts < today { earlier(aim, today: today) }
            days(aim)
            if state == .running, model.canWriteCalendar { calendar(aim) }

            Section {
                Button(state == .running ? "Change" : "Change or carry on") { changing = AimForm.Subject(aim: aim) }
                if state == .running {
                    Button("End it today") { model.changeAims { $0.end(aimID, now: Date(), calendar: .current) } }
                        .accessibilityHint("Keeps the days you did it")
                }
                Button("Delete this aim", role: .destructive) { confirmingDelete = true }
            }
            .lookRows()
        }
        .pushedTitle(aim.title)
        .task(id: model.vault.aims) { offer = await model.readAimOffer() }
        .sheet(item: $changing) { AimForm(subject: $0).talksInFront() }
        .sheet(item: $planning) { EventEditorView(seed: $0).talksInFront() }
        .confirmationDialog("Delete \(aim.title)?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                model.changeAims { $0.delete(aimID) }
                dismiss()
            }
        } message: {
            Text(model.vault.family?.sharing.aims == true
                 ? "The aim and the days you did it go, from the phones you share aims with too. Stars already given stay."
                 : "The aim and the days you did it go. Stars already given stay.")
        }
        .lookPage()
    }

    private func earlier(_ aim: FamilyAim, today: String) -> some View {
        let calendar = Calendar.current
        let first = MealDay.date(aim.starts, calendar: calendar) ?? Date()
        // Up to today, or to its last day once it is over, for a day nobody ticked at the time.
        let last = max(first, MealDay.date(min(today, aim.lastDay), calendar: calendar) ?? Date())
        let chosen = min(max(otherDay, first), last)
        let day = MealDay.stamp(chosen, calendar: calendar)
        return Section {
            DatePicker("Day", selection: Binding(get: { chosen }, set: { otherDay = $0 }), in: first...last, displayedComponents: .date)
            if aim.days.contains(day) {
                Text("Counted already").foregroundStyle(Brand.inkMuted)
            } else {
                Button("Count this day") { model.tickAim(aimID, on: day) }
                    .disabled(!aim.mayCount(day, today: today))
            }
        } header: {
            SectionHeader("An earlier day")
        }
        .lookRows()
    }

    @ViewBuilder private func days(_ aim: FamilyAim) -> some View {
        let done = aim.days.sorted(by: >)
        if !done.isEmpty {
            Section {
                ForEach(done, id: \.self) { day in
                    HStack {
                        Text(AimWords.day(day, calendar: .current))
                        #if os(macOS)
                        Spacer()
                        Button(role: .destructive) { model.untickAim(aimID, on: day) } label: {
                            Label("Take back \(AimWords.day(day, calendar: .current))", systemImage: "minus.circle")
                        }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        #endif
                    }
                }
                .onDelete { offsets in offsets.map { done[$0] }.forEach { model.untickAim(aimID, on: $0) } }
            } header: {
                SectionHeader("Days you did it")
            } footer: {
                FooterText("Only the day is kept, not who ticked it.")
            }
            .lookRows()
        }
    }

    private func calendar(_ aim: FamilyAim) -> some View {
        Section {
            Button("Put a time in the calendar", systemImage: "calendar.badge.plus") {
                let calendar = Calendar.current
                let tomorrow = calendar.date(byAdding: .day, value: 1, to: Date()) ?? Date()
                let start = calendar.date(bySettingHour: 10, minute: 0, second: 0, of: tomorrow) ?? tomorrow
                planning = EditorSeed(draft: EventDraft(title: aim.title, start: start, end: start.addingTimeInterval(60 * 60)))
            }
        } footer: {
            FooterText("Opens a new event with this name. Nothing is added until you save it.")
        }
        .lookRows()
    }
}

/// Making an aim, or changing one: what it is, who is taking part, how many times and the last day.
struct AimForm: View {
    /// The aim being changed, an idea to start from, or neither.
    struct Subject: Identifiable {
        let id = UUID()
        var aim: FamilyAim?
        var idea: AimIdea?
    }

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let subject: Subject
    @State private var title: String
    @State private var people: Set<FamilyProfile.ID>
    @State private var times: Int
    @State private var ends: Date
    @State private var givesStars: Bool
    @State private var problem: String?
    @State private var card: DistressCardRequest?
    @State private var aboutEating = false
    @State private var started = false

    init(subject: Subject) {
        self.subject = subject
        let calendar = Calendar.current, now = Date()
        let last = subject.aim?.ends ?? subject.idea?.ends(now: now, calendar: calendar) ?? AimIdea.endOfMonth(now: now, calendar: calendar)
        _title = State(initialValue: subject.aim?.title ?? subject.idea?.title ?? "")
        _people = State(initialValue: Set(subject.aim?.people ?? []))
        _times = State(initialValue: subject.aim?.times ?? subject.idea?.times ?? 4)
        // One that is over opens on today, to choose a new last day from.
        _ends = State(initialValue: max(MealDay.date(last, calendar: calendar) ?? now, calendar.startOfDay(for: now)))
        _givesStars = State(initialValue: subject.aim?.givesStars ?? false)
    }

    /// The children taking part who collect stars.
    private var children: [FamilyProfile] {
        model.vault.profiles.people.filter { $0.stage == .child && people.contains($0.id) && model.vault.stars.collects($0.name) }
    }

    /// Every box on the form, kept across a lock and put back (`KeptTyped`).
    private struct Typed: Codable, Equatable {
        var title: String
        var people: Set<UUID>
        var times: Int
        var ends: Date
        var givesStars: Bool
    }

    private var typed: Typed {
        get { Typed(title: title, people: people, times: times, ends: ends, givesStars: givesStars) }
        nonmutating set {
            title = newValue.title
            people = newValue.people
            times = newValue.times
            ends = newValue.ends
            givesStars = newValue.givesStars
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Such as family walks", text: $title, axis: .vertical)
                        .accessibilityLabel("What you'll do together")
                        .accessibilityIdentifier("aim-title")
                    if let problem { NoticeRow(problem, kind: .problem) }
                } header: {
                    SectionHeader("What you'll do together")
                }
                .lookRows()

                Section {
                    if model.vault.profiles.people.isEmpty { NoticeRow("Add names in Settings, People and invites first.") }
                    ForEach(model.vault.profiles.people) { person in
                        Toggle(person.name, isOn: Binding(
                            get: { people.contains(person.id) },
                            set: { on in if on { people.insert(person.id) } else { people.remove(person.id) } }))
                    }
                } header: {
                    SectionHeader("Who's taking part")
                }
                .lookRows()

                Section {
                    Stepper(value: $times, in: FamilyAim.timesRange) { Text(times == 1 ? "Once" : "\(times) times") }
                        .accessibilityValue(times == 1 ? "Once" : "\(times) times")
                    DatePicker("Last day", selection: $ends, in: Calendar.current.startOfDay(for: Date())..., displayedComponents: .date)
                } header: {
                    SectionHeader("How many times, and by when")
                } footer: {
                    FooterText("For all of you together. Each day counts once.")
                }
                .lookRows()

                if !children.isEmpty {
                    Section {
                        Toggle("Offer a chore star", isOn: $givesStars)
                    } footer: {
                        FooterText("After a tick, you can give \(Recipients.list(children.map(\.name))) a star for taking part. It is always your tap.")
                    }
                    .lookRows()
                }
            }
            .lookPage()
            .navigationTitle(subject.aim == nil ? "New aim" : "Change the aim")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .wayOut(keeping: Binding(get: { typed }, set: { typed = $0 }), as: .aim, of: subject.aim?.id.uuidString) { $0.title }
            .saveButton(missing: nil, action: save)
            .onAppear {
                guard !started else { return }
                started = true
                // Everyone, to take off whoever isn't.
                if subject.aim == nil { people = Set(model.vault.profiles.people.map(\.id)) }
            }
            .sheet(item: $card) { DistressCardView(carryOn: $0.carryOn, about: aboutEating ? .eating : .distress) }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 480)
        #endif
    }

    private func save() {
        // Words about a hard time show the calm card, here as in the conversation, and nothing is made of them.
        let isDistress = DistressCheck.spots(title)
        if isDistress || EatingSupport.spots(title) {
            aboutEating = !isDistress
            if aboutEating { HealthNumbers.shared.hide() }
            card = DistressCardRequest()
            return
        }
        let calendar = Calendar.current, now = Date(), last = MealDay.stamp(ends, calendar: calendar)
        // In the order of People, whichever was switched on first.
        let taking = model.vault.profiles.people.map(\.id).filter(people.contains)
        let stars = givesStars && !children.isEmpty
        let refusal = model.changeAims { book in
            if let aim = subject.aim {
                try book.change(aim.id, title: title, people: taking, times: times, ends: last, givesStars: stars, now: now, calendar: calendar)
            } else {
                try book.add(title: title, people: taking, times: times, ends: last, givesStars: stars, now: now, calendar: calendar)
            }
        }
        problem = refusal
        if refusal == nil { dismiss() }
    }
}

// MARK: Home, the Board, What Inglenook knows and Family

/// Home's card: the first aim still to do today with its tick, or the walk Apple Health has to count for one, and how the
/// rest are going. Every aim is a tap away.
struct HomeAimsCard: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeDoor.self) private var door
    let card: HomeCard?
    let now: Date
    @State private var offer: AimOffer?
    /// The one just counted, which stays in front, so the card doesn't change under anyone's finger.
    @State private var counted: FamilyAim.ID?
    /// The rest are on the page.
    private static let most = 3

    private var today: String { MealDay.stamp(now, calendar: .current) }

    var body: some View {
        let aims = model.aimsShowing(now: now), hasSteps = model.hasStepsFromOthers(now: now)
        let steps = (hasSteps ? model.stepsRows(now: now) : []).map { StepsWords.listing($0, calendar: .current) }
        VStack(spacing: 0) {
            if let aim = front(aims) {
                let asked = offer?.aim == aim.id ? offer : nil
                let question = asked.map { [$0.question(now: now, calendar: .current)] } ?? []
                HomeNote(card, title: aim.title, lines: lines([AimWords.line(aim, today: today, calendar: .current)] + question + others(aims, but: aim) + steps),
                         identifier: "home-aims", open: { door.page = .aims }, also: choices(aim, asked)) {
                    if let asked {
                        Button("Yes, count it") { count(aim, on: asked.day) }
                            .accessibilityLabel("Yes, count it for \(asked.title)")
                            .accessibilityIdentifier("aim-offer-yes")
                    } else if mayTick(aim) {
                        Button("We did it today") { count(aim, on: today) }
                            .accessibilityLabel("We did it today, \(aim.title)")
                            .accessibilityIdentifier("aim-tick")
                    }
                }
            } else {
                // Only what another adult shared.
                HomeNote(card, title: "Steps today", lines: lines(steps), identifier: "home-aims", open: { door.page = .aims })
            }
        }
        .task(id: hasSteps) { if hasSteps { await model.refreshSteps() } }
        .task(id: model.vault.aims) { offer = await model.readAimOffer(now: now) }
    }

    private func mayTick(_ aim: FamilyAim) -> Bool { aim.mayCount(today, today: today) }

    private func front(_ aims: [FamilyAim]) -> FamilyAim? {
        aims.first { $0.id == counted } ?? aims.first { $0.id == offer?.aim } ?? aims.first(where: mayTick) ?? aims.first
    }

    private func others(_ aims: [FamilyAim], but front: FamilyAim) -> [String] {
        aims.filter { $0.id != front.id }.map { "\($0.title): \($0.isReached ? AimWords.celebration : AimWords.total($0))" }
    }

    private func lines(_ words: [String]) -> [HomeNoteLine] { words.prefix(Self.most).map { HomeNoteLine(words: $0) } }

    private func count(_ aim: FamilyAim, on day: String) {
        model.tickAim(aim.id, on: day)
        counted = aim.id
        offer = nil
        door.done = HomeDone(words: "Counted: \(aim.title)") { [model] in model.untickAim(aim.id, on: day) }
    }

    /// A no to the walk, or "Give Percy a star" for a child who took part today and collects them.
    private func choices(_ aim: FamilyAim, _ asked: AimOffer?) -> [HomeNoteChoice] {
        if let asked {
            return [HomeNoteChoice("No, don't count it", "xmark") {
                model.passAimOffer(asked)
                offer = nil
            }]
        }
        return model.aimStars(aim.id, on: today).map { child in
            HomeNoteChoice("Give \(child.name) a star", "star") { model.giveAimStar(aim.id, to: child, on: today) }
        }
    }
}

/// The Board's one small line: "Family walks: 3 of 5." Nothing unless it was switched on, and never a name.
struct AimsLine: View {
    @Environment(AppModel.self) private var model
    let now: Date

    var body: some View {
        if model.vault.aims.onBoard, let line = AimWords.board(model.aimsShowing(now: now)) {
            Label { Text(line) } icon: { Image(systemName: "figure.2.and.child.holdinghands").foregroundStyle(Brand.tileInk) }
                .font(.title3)
                .foregroundStyle(Color.primary)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("board.aims")
        }
    }
}

/// What Inglenook knows: each aim, and what this device was told to show and offer, to change or delete (rule 6).
struct AimsKnownSection: View {
    @Environment(AppModel.self) private var model
    @State private var confirmingDelete = false

    var body: some View {
        let book = model.vault.aims
        if book != .empty {
            Section {
                ForEach(book.aims) { aim in
                    NavigationLink { AimView(aimID: aim.id) } label: { ValueRow(aim.title, value: AimWords.total(aim)) }
                }
                if book.onBoard { Text("Shows on this device's Board") }
                if book.offersWorkouts { Text("Offers to count your workouts") }
                if book.passedCount > 0 { ValueRow("Workouts you said not to count, this week", value: "\(book.passedCount)") }
                NavigationLink("Change") { AimsView() }
                Button("Delete all of it", role: .destructive) { confirmingDelete = true }
                    .confirmationDialog("Delete your family aims?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                        Button("Delete", role: .destructive) { model.changeAims { $0 = .empty } }
                    } message: {
                        Text("Every aim, the days you did it and what you chose here go. Stars already given stay.")
                    }
            } header: {
                SectionHeader("Family aims")
            } footer: {
                FooterText("What you made, and the days it was done. Not who did it, and nothing from Apple Health. No AI sees these.")
            }
            .lookRows()
        }
    }
}

/// Family, Family aims: off until each adult switches it on.
struct FamilyAimsChoiceSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Section {
            Toggle("Share family aims", isOn: Binding(get: { model.vault.family?.sharing.aims == true },
                                                      set: { on in Task { await model.setFamilyAims(on) } }))
        } header: {
            SectionHeader("Family aims")
        } footer: {
            FooterText("Each aim, who is taking part and the days you did it, the same on both phones once you both switch it on. A day ticked on both counts once. Nothing from Apple Health goes.")
        }
        .lookRows()
    }
}
