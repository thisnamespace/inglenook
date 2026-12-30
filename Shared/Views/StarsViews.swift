import InglenookCore
import SwiftUI

/// "+1" and a star after a ticked chore, with Undo, as in Mail's undo bar. It goes after a few seconds.
struct StarBanner: View {
    @Environment(AppModel.self) private var model
    let award: StarAward

    var body: some View {
        HStack {
            // The star is a symbol, and VoiceOver hears the words.
            Text("+\(award.stars) \(Image(systemName: "star.fill")) for \(award.person)")
                .font(.headline)
                .accessibilityLabel(StarWords.earned(award.stars, by: award.person))
            Spacer()
            Button("Undo") { model.undoStar(award) }
                .buttonStyle(.bordered)
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
        .background(.bar)
        .accessibilityElement(children: .combine)
        .task(id: award.id) {
            try? await Task.sleep(for: .seconds(5))
            if model.lastStar?.id == award.id { model.lastStar = nil }
        }
    }
}

/// A count of stars in words, for VoiceOver, where the screen shows the star symbol.
enum StarWords {
    static func count(_ stars: Int) -> String { stars == 1 ? "1 star" : "\(stars) stars" }
    static func earned(_ stars: Int, by person: String) -> String { "Plus \(count(stars)) for \(person)" }

    /// "Friday 18 December" from a day's stamp.
    static func day(_ stamp: String) -> String {
        let parts = stamp.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3,
              let date = Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))
        else { return stamp }
        return date.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }
}

/// To do, Chore stars and rewards: the switch, who collects stars, the rewards and what each chore is
/// worth. Kept in the vault; no brain sees it.
struct StarsSettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var editing: RewardForm.Subject?

    private var book: StarBook { model.vault.stars }

    var body: some View {
        Form {
            Section {
                Toggle("Chore stars", isOn: Binding(
                    get: { book.on },
                    set: { on in model.setStars { $0.on = on } }))
                FamilySettingNote(.starChildren)
            } footer: {
                FooterText("Ticking a chore in To do earns its stars, once a day. Stars stay on this phone and the family's other devices. No AI sees them.")
            }
            .lookRows()

            if book.on {
                Section {
                    // Everyone in People, whether or not a calendar is theirs, and anyone who collects them already.
                    let people = model.vault.everyone + book.people.filter { !model.vault.everyone.contains($0) }.sorted()
                    if people.isEmpty {
                        NavigationLink("Add who's in the family") { PeopleView() }
                    }
                    ForEach(people, id: \.self) { person in
                        Toggle(person, isOn: Binding(
                            get: { book.people.contains(person) },
                            set: { on in
                                model.setStars { book in
                                    book.people.removeAll { $0 == person }
                                    if on { book.people.append(person) }
                                }
                            }))
                    }
                } header: {
                    SectionHeader("Who collects stars")
                }
                .lookRows()

                StickersSettingsSection()

                if !book.people.isEmpty {
                    Section {
                        ForEach(book.people.sorted(), id: \.self) { person in
                            NavigationLink {
                                ChildChoresView(person: person)
                            } label: {
                                ValueRow(person, value: StarWords.count(book.total(for: person)))
                            }
                        }
                    } header: {
                        SectionHeader("Their lists")
                    } footer: {
                        FooterText("Each child's chores, stars and rewards on one screen. Their page in Family opens it too.")
                    }
                    .lookRows()
                }

                rewards

                if !model.starChores.isEmpty {
                    Section {
                        ForEach(model.starChores) { chore in
                            Stepper(value: Binding(
                                get: { book.value(of: chore.id) },
                                set: { value in model.setStars { $0.setValue(value, for: chore.id) } }),
                                    in: 1...StarBook.maxStarsPerChore) {
                                VStack(alignment: .leading) {
                                    Text(chore.title)
                                    Text("\(chore.person ?? ""), \(book.value(of: chore.id)) \(Image(systemName: "star.fill"))")
                                        .font(.footnote)
                                        .foregroundStyle(Brand.inkMuted)
                                        .accessibilityLabel("\(chore.person ?? ""), \(StarWords.count(book.value(of: chore.id)))")
                                }
                            }
                        }
                        FamilySettingNote(.choreStars)
                    } header: {
                        SectionHeader("Stars for each chore")
                    }
                    .lookRows()
                }

                Section {
                    NavigationLink("Stars earned") { StarsHistoryView() }
                }
                .lookRows()
            }
        }
        .navigationTitle("Chore stars")
        .sheet(item: $editing) { RewardForm(subject: $0).talksInFront() }
        .lookPage()
    }

    /// What stars can be traded for. You name each one and set its stars; Inglenook suggests none.
    private var rewards: some View {
        Section {
            ForEach(book.rewards.sorted { ($0.stars, $0.name) < ($1.stars, $1.name) }) { reward in
                Button {
                    editing = RewardForm.Subject(reward)
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(reward.name).foregroundStyle(Color.primary)
                        Text("\(StarWords.count(reward.stars)), \(reward.person ?? "for anyone")")
                            .font(.footnote)
                            .foregroundStyle(Brand.inkMuted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                }
                .accessibilityHint("Opens it to change")
            }
            .onDelete { offsets in
                let list = book.rewards.sorted { ($0.stars, $0.name) < ($1.stars, $1.name) }
                let ids = offsets.map { list[$0].id }
                model.setStars { book in ids.forEach { book.deleteReward($0) } }
            }
            if book.rewards.count < StarBook.maxRewards {
                Button("Add a reward", systemImage: "plus") { editing = RewardForm.Subject(nil) }
            }
            FamilySettingNote(.rewards)
        } header: {
            SectionHeader("Rewards")
        } footer: {
            FooterText("What stars can be traded for, such as choosing the film. A child picks one, and you agree with Face ID or your passcode.")
        }
        .lookRows()
    }
}

/// Adding a reward, or changing one: its name, its stars and who it is for.
struct RewardForm: View {
    /// The reward being changed, or a new one.
    struct Subject: Identifiable {
        let id: String
        let reward: StarReward?

        init(_ reward: StarReward?) {
            self.reward = reward
            id = reward?.id ?? "new"
        }
    }

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let subject: Subject
    @State private var name: String
    @State private var stars: Int
    @State private var person: String?

    init(subject: Subject) {
        self.subject = subject
        _name = State(initialValue: subject.reward?.name ?? "")
        _stars = State(initialValue: subject.reward?.stars ?? 10)
        _person = State(initialValue: subject.reward?.person)
    }

    /// Every box on the form, kept across a lock and put back (`KeptTyped`).
    private struct Typed: Codable, Equatable {
        var name: String
        var stars: Int
        var person: String?
    }

    private var typed: Typed {
        get { Typed(name: name, stars: stars, person: person) }
        nonmutating set {
            name = newValue.name
            stars = newValue.stars
            person = newValue.person
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Such as choose the film", text: $name, axis: .vertical)
                        .accessibilityLabel("Name")
                    Stepper(value: $stars, in: 1...StarGoal.maxTarget) {
                        Text("\(stars) \(Image(systemName: "star.fill"))")
                            .accessibilityLabel(StarWords.count(stars))
                    }
                    Picker("Who it's for", selection: $person) {
                        Text("Anyone").tag(String?.none)
                        ForEach(model.vault.stars.people.sorted(), id: \.self) { Text($0).tag(String?.some($0)) }
                    }
                }
                .lookRows()
                if let reward = subject.reward {
                    Section {
                        Button("Delete reward", role: .destructive) {
                            model.setStars { $0.deleteReward(reward.id) }
                            dismiss()
                        }
                    } footer: {
                        FooterText("What was already traded for it stays in the list.")
                    }
                    .lookRows()
                }
            }
            .lookPage()
            .navigationTitle(subject.reward == nil ? "New reward" : "Reward")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .wayOut(keeping: Binding(get: { typed }, set: { typed = $0 }), as: .reward, of: subject.reward?.id) { $0.name }
            .saveButton(missing: WhatIsMissing.name(name)) {
                let reward = StarReward(id: subject.reward?.id ?? UUID().uuidString, name: name, stars: stars, person: person)
                model.setStars { $0.setReward(reward) }
                dismiss()
            }
        }
        #if os(macOS)
        .frame(minWidth: 380, minHeight: 320)
        #endif
    }
}

/// One child's screen: their stars, today's chores to tick, what comes later this week, and what
/// their stars can be traded for. Large enough to read and tap on an iPad across a kitchen.
struct ChildChoresView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let person: String
    @State private var choosing: StarReward?
    @State private var notice: String?
    @State private var problem = false
    @State private var traded: StarTrade?

    private var book: StarBook { model.vault.stars }

    var body: some View {
        // Read, so a ticked chore leaves the list when its moment is over.
        let _ = model.tickMoments
        let chores = ChildChores.build(model.ticks.listed(model.remindersForOthers, now: Date()), person: person, now: Date(),
                                       calendar: .current)
        List {
            starsSection
            ChildStickersSection(person: person)
            Section {
                if !model.remindersOn {
                    NoticeRow("Turn on Reminders in Settings, Connections to see chores here.")
                    SourceSettingsLink(id: .reminders) { Text("Open Reminders") }
                } else if model.systemRefusesReminders {
                    SystemRefusedRows(id: .reminders, chooseAgain: false)
                } else if chores.today.isEmpty {
                    Text("All done for today").font(.title3)
                } else {
                    ForEach(chores.today) { row($0) }
                    if !model.canWriteReminders {
                        NoticeRow("To tick these, set Reminders to Read and write in Settings, Connections.")
                    }
                }
            } header: {
                SectionHeader("Today")
            }
            .lookRows()
            if !chores.later.isEmpty {
                Section {
                    ForEach(chores.later) { row($0) }
                } header: {
                    SectionHeader("Later this week")
                }
                .lookRows()
            }
            if book.collects(person) {
                rewardsSection
                tradedSection
            }
        }
        // "Percy's stars": the gift page is titled with the name too, so this one says what it is.
        .pushedTitle(StarBook.title(for: person))
        // Room at the foot, as the lists with the Ask bar have, so the last reward scrolls clear
        // of the tab bar (design pass, 26 Dec 2026). A content margin, the system's own room at
        // the end of a list.
        .contentMargins(.bottom, 24, for: .scrollContent)
        .safeAreaInset(edge: .bottom) {
            if let award = model.lastStar { StarBanner(award: award) }
        }
        .animation(.default, value: model.lastStar?.id)
        // The prize is felt as well as seen, as on To do. With Reduce Motion the count just changes.
        .sensoryFeedback(trigger: model.lastStar?.id) { _, awarded in
            awarded == nil || reduceMotion ? nil : .success
        }
        .resultBanner($notice, problem: problem, undo: undo)
        .undoesDeletedReminder()
        .undoesTick()
        .confirmationDialog(choosing.map { "Trade \(StarWords.count($0.stars)) for \($0.name)?" } ?? "",
                            isPresented: Binding(get: { choosing != nil }, set: { if !$0 { choosing = nil } }),
                            titleVisibility: .visible, presenting: choosing) { reward in
            Button("Trade \(StarWords.count(reward.stars))") { trade(reward) }
        } message: { reward in
            Text("A grown-up agrees with Face ID or the passcode. \(person) keeps \(StarWords.count(book.total(for: person) - reward.stars)).")
        }
        .lookPage()
    }

    /// The prize at the top: the child's own colour behind the star, the count beside it, and what
    /// is left before the reward they are saving for. Not brass: brass means "leaves this device".
    private var starsSection: some View {
        let total = book.total(for: person)
        let goal = book.goal(for: person)
        return Section {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 16) {
                    StarDisc(slot: EventRowStyle.colourSlot(for: person, among: model.vault.people))
                    Text(total, format: .number)
                        .font(.largeTitle.bold().monospacedDigit())
                        // The count rolls up when a chore is ticked. With Reduce Motion it just changes.
                        .contentTransition(reduceMotion ? .identity : .numericText(value: Double(total)))
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let goal, let left = book.left(for: person) {
                    // What is left first, then the count against the goal.
                    Text(left)
                        .font(.title3)
                        .fixedSize(horizontal: false, vertical: true)
                    // The words say the same, so the bar is only a picture of them.
                    StarBar(fraction: Double(min(total, goal.target)) / Double(goal.target))
                    Text(book.progress(for: person) ?? "")
                        .font(.body.monospacedDigit())
                        .foregroundStyle(Brand.inkMuted)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 4)
            .animation(reduceMotion ? nil : .default, value: total)
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(.isStaticText)
            .accessibilityLabel(starsLabel(total: total))
        } footer: {
            if !book.collects(person) {
                FooterText("\(person) doesn't collect stars. Family, To do, Chore stars changes that.")
            }
        }
        .lookRows()
    }

    /// "17 stars, 3 more for Cinema trip, 17 of 20", or "17 stars".
    private func starsLabel(total: Int) -> String {
        var parts = [StarWords.count(total)]
        if let left = book.left(for: person) { parts.append(left) }
        if let progress = book.progress(for: person) { parts.append(progress) }
        return parts.joined(separator: ", ")
    }

    /// The chore as To do shows it, larger, with what it is worth.
    /// At the accessibility sizes the stars go under the chore's name, so the name keeps the width
    /// and "Feed" isn't broken into "Fee" and "d".
    private func row(_ reminder: FamilyReminder) -> some View {
        let stacked = typeSize.isAccessibilitySize
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
                             : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
        return layout {
            ReminderRow(reminder: reminder, showsPerson: false) { message in
                notice = message
                problem = true
                traded = nil
            }
            .font(.title3)
            if reminder.isChore, book.collects(person) {
                if !stacked { Spacer(minLength: 0) }
                Text("\(book.value(of: reminder.id)) \(Image(systemName: "star.fill"))")
                    .foregroundStyle(Brand.inkMuted)
                    .accessibilityLabel("Worth \(StarWords.count(book.value(of: reminder.id)))")
            }
        }
        .padding(.vertical, 4)
    }

    private var rewardsSection: some View {
        Section {
            // What they have enough for first.
            let rewards = book.rewardsAffordableFirst(for: person)
            if rewards.isEmpty {
                NoticeRow("No rewards yet. Add them in Family, To do, Chore stars.")
                NavigationLink("Open Chore stars") { StarsSettingsView() }
            }
            ForEach(rewards) { reward in
                let needed = book.needed(for: reward, by: person)
                VStack(alignment: .leading, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(reward.name).font(.title3)
                        Text(needed == 0 ? StarWords.count(reward.stars)
                                         : "\(StarWords.count(reward.stars)), \(needed) more to go")
                            .foregroundStyle(Brand.inkMuted)
                    }
                    .accessibilityElement(children: .combine)
                    // Under the words, not beside them: the two wrap badly together at large text.
                    // Bordered, not filled: there may be several, and a screen has one filled button at most.
                    if needed == 0 {
                        Button("Trade") { choosing = reward }
                            .buttonStyle(.bordered)
                            .accessibilityLabel("Trade for \(reward.name)")
                    } else if book.isSaving(person, for: reward) {
                        Label("Saving for this", systemImage: "checkmark")
                    } else {
                        Button("Save for this") { model.setStars { $0.save(person, for: reward) } }
                            .buttonStyle(.bordered)
                            .accessibilityLabel("Save for \(reward.name)")
                    }
                }
                .padding(.vertical, 4)
            }
        } header: {
            SectionHeader("Trade stars for")
        }
        .lookRows()
    }

    @ViewBuilder private var tradedSection: some View {
        let trades = book.trades(for: person).prefix(10)
        if !trades.isEmpty {
            Section {
                ForEach(trades) { trade in
                    ValueRow(trade.name, value: "\(StarWords.count(trade.stars)), \(StarWords.day(trade.day))")
                }
            } header: {
                SectionHeader("Traded")
            }
            .lookRows()
        }
    }

    private func trade(_ reward: StarReward) {
        Task {
            if let made = await model.tradeStars(for: reward, by: person) {
                traded = made
                problem = false
                notice = "Traded \(StarWords.count(made.stars)) for \(made.name)."
            } else if model.state == .unlocked {
                traded = nil
                problem = true
                notice = "Nothing was traded."
            }
        }
    }

    private var undo: (() -> Void)? {
        guard let traded else { return nil }
        return {
            model.setStars { $0.undoTrade(traded.id) }
            self.traded = nil
        }
    }
}

/// The child's star on their own colour: a 64 point disc in their person colour, the star on it in
/// the label colour, as text on a person colour is (docs/design/brand.md). Decoration: the count
/// beside it is what VoiceOver reads.
private struct StarDisc: View {
    let slot: Int

    var body: some View {
        Image(systemName: "star.fill")
            .font(.system(size: 30, weight: .semibold))
            .foregroundStyle(Color.primary)
            .frame(width: 64, height: 64)
            .background(Brand.person(slot), in: Circle())
            .accessibilityHidden(true)
    }
}

/// How far to the reward: a 12 point rounded bar in the tint, on the tint's wash. A picture of the
/// words beside it, so VoiceOver skips it.
struct StarBar: View {
    /// 0 to 1.
    let fraction: Double

    var body: some View {
        Capsule()
            .fill(Brand.tileWash)
            .frame(height: 12)
            .overlay(alignment: .leading) {
                GeometryReader { proxy in
                    Capsule()
                        .fill(Color.accentColor)
                        .frame(width: max(12, proxy.size.width * min(max(fraction, 0), 1)))
                }
            }
            .accessibilityHidden(true)
    }
}

/// Every star earned and every one traded, newest first. This is where they are seen and deleted.
struct StarsHistoryView: View {
    @Environment(AppModel.self) private var model
    @State private var confirmingReset = false

    private var days: [(day: String, awards: [StarAward])] {
        Dictionary(grouping: model.vault.stars.awards, by: \.day)
            .map { (day: $0.key, awards: $0.value) }
            .sorted { $0.day > $1.day }
    }

    var body: some View {
        List {
            if days.isEmpty {
                EmptyState(title: "No stars yet", systemImage: "star",
                           message: "Tick a chore in To do and its stars show here.")
            }
            ForEach(days, id: \.day) { group in
                Section {
                    ForEach(group.awards) { award in
                        HStack {
                            Text(choreTitle(award.choreID))
                            Spacer()
                            Text("\(award.person), \(award.stars) \(Image(systemName: "star.fill"))")
                                .foregroundStyle(Brand.inkMuted)
                                .accessibilityLabel("\(award.person), \(StarWords.count(award.stars))")
                        }
                        .accessibilityElement(children: .combine)
                    }
                    .onDelete { offsets in
                        let ids = offsets.map { group.awards[$0].id }
                        model.setStars { book in ids.forEach { book.delete($0) } }
                    }
                } header: {
                    SectionHeader(StarWords.day(group.day))
                }
                .lookRows()
            }
            if !model.vault.stars.trades.isEmpty {
                Section {
                    ForEach(model.vault.stars.trades.reversed()) { trade in
                        ValueRow("\(trade.person): \(trade.name)", value: "\(StarWords.count(trade.stars)), \(StarWords.day(trade.day))")
                    }
                    .onDelete { offsets in
                        let list = Array(model.vault.stars.trades.reversed())
                        let ids = offsets.map { list[$0].id }
                        model.setStars { book in ids.forEach { book.undoTrade($0) } }
                    }
                } header: {
                    SectionHeader("Traded")
                } footer: {
                    FooterText("Deleting one gives the stars back.")
                }
                .lookRows()
            }
            if !days.isEmpty || !model.vault.stars.trades.isEmpty {
                Section {
                    Button("Reset all stars", role: .destructive) { confirmingReset = true }
                }
                .lookRows()
            }
        }
        .pushedTitle("Stars earned")
        .confirmationDialog("Reset all stars?", isPresented: $confirmingReset, titleVisibility: .visible) {
            Button("Reset", role: .destructive) { model.setStars { $0.reset() } }
        } message: {
            Text("Every star and everything traded is cleared. Rewards and who collects stay.")
        }
        .lookPage()
    }

    /// The chore's title, read live from Reminders. An award keeps only the id (rule 6).
    private func choreTitle(_ id: String) -> String {
        model.reminders.first { $0.id == id }?.title ?? model.vault.aims.starTitle(id) ?? "A chore"
    }
}
