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
}

/// Settings, People, Chore stars: the switch, who collects stars, each child's goal and what each
/// chore is worth. Kept in the vault; no brain sees it.
struct StarsSettingsView: View {
    @Environment(AppModel.self) private var model

    private var book: StarBook { model.vault.stars }

    var body: some View {
        Form {
            Section {
                Toggle("Chore stars", isOn: Binding(
                    get: { book.on },
                    set: { on in model.setStars { $0.on = on } }))
            } footer: {
                FooterText("Ticking a chore in To do earns its stars, once a day. Stars stay on this phone and the family's other devices. No AI sees them.")
            }

            if book.on {
                Section {
                    if model.vault.people.isEmpty {
                        NoticeRow("Add names in People first.")
                    }
                    ForEach(model.vault.people, id: \.self) { person in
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

                ForEach(book.people.sorted(), id: \.self) { person in
                    GoalSection(person: person)
                }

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
                    } header: {
                        SectionHeader("Stars for each chore")
                    }
                }

                Section {
                    NavigationLink("Stars earned") { StarsHistoryView() }
                }
            }
        }
        .navigationTitle("Chore stars")
    }
}

/// One child's total and goal, with Claim once there are enough stars.
private struct GoalSection: View {
    @Environment(AppModel.self) private var model
    let person: String
    @State private var name = ""
    @State private var target = 20

    private var book: StarBook { model.vault.stars }

    var body: some View {
        Section {
            ValueRow("Stars", value: "\(book.total(for: person))")
            TextField("What they're saving for", text: $name)
                .onSubmit(save)
            Stepper(value: $target, in: 1...StarGoal.maxTarget) {
                Text("Goal: \(target) \(Image(systemName: "star.fill"))")
                    .accessibilityLabel("Goal: \(StarWords.count(target))")
            }
            .onChange(of: target) { _, _ in save() }
            if let goal = book.goal(for: person) {
                Button("Claim \(goal.name)") {
                    model.setStars { $0.claim(goalFor: person) }
                }
                .disabled(book.total(for: person) < goal.target)
            }
        } header: {
            SectionHeader(person)
        } footer: {
            FooterText("Claiming spends \(target) stars and keeps the rest.")
        }
        .onAppear {
            name = book.goal(for: person)?.name ?? ""
            target = book.goal(for: person)?.target ?? 20
        }
        .onDisappear(perform: save)
    }

    private func save() {
        let goal = StarGoal(person: person, name: name, target: target)
        model.setStars { $0.setGoal(goal, for: person) }
    }
}

/// Every star earned, by day, newest first. This is where stars are seen and deleted.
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
                    SectionHeader(dayLabel(group.day))
                }
            }
            if !days.isEmpty {
                Section {
                    Button("Reset all stars", role: .destructive) { confirmingReset = true }
                }
            }
        }
        .navigationTitle("Stars earned")
        .confirmationDialog("Reset all stars?", isPresented: $confirmingReset, titleVisibility: .visible) {
            Button("Reset", role: .destructive) { model.setStars { $0.reset() } }
        } message: {
            Text("Every star and what was claimed is cleared. Goals and who collects stay.")
        }
    }

    /// The chore's title, read live from Reminders. An award keeps only the id (rule 6).
    private func choreTitle(_ id: String) -> String {
        model.reminders.first { $0.id == id }?.title ?? "A chore"
    }

    private func dayLabel(_ stamp: String) -> String {
        let parts = stamp.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3,
              let date = Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))
        else { return stamp }
        return date.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }
}
