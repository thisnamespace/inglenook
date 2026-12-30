import InglenookCore
import SwiftUI

// Leftovers as lunches (Michael, 30 Dec 2026): the setting and where each person has lunch, the one question about it,
// the lunches offered beside the dinners, and what is said of one on the plan. What is safe is decided in
// `LunchPlaces.swift` and `LunchPlanner.swift`.

/// Under Use what we have: whether lunches are planned, and where each person has theirs, to change or take back.
struct LunchSettingsSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let lunches = model.meals.pantry.lunches
        Section {
            Toggle("Plan lunches from leftovers", isOn: Binding(get: { lunches.isOn }, set: { on in model.setMeals { $0.pantry.setPlansLunches(on) } }))
                .accessibilityIdentifier("lunches-on")
            if lunches.isOn || lunches.knowsSomething {
                ForEach(model.mealPeople) { person in
                    Picker("\(person.name)'s lunch", selection: Binding(get: { lunches.place(of: person.id) },
                                                                       set: { place in model.setMeals { $0.pantry.setLunchPlace(place, for: person.id) } })) {
                        Text("Not said").tag(LunchPlace?.none)
                        ForEach(LunchPlace.allCases, id: \.self) { Text($0.label).tag(LunchPlace?.some($0)) }
                    }
                    .tint(Brand.inkMuted)
                }
            }
        } header: {
            SectionHeader("Lunches of leftovers")
        } footer: {
            FooterText("These don't count towards the dinners above. A lunch taken out is only offered if it can be heated there, or kept cold in a fridge or a cool bag. Rice is only for heating.")
        }
        .lookRows()
    }
}

/// "Can Sam's lunch be heated there?", asked once, the first time there is something left for them.
struct LunchPlaceQuestion: View {
    @Environment(AppModel.self) private var model
    let person: FamilyProfile

    var body: some View {
        // Someone out for lunch on some days is asked about those.
        let answers = LunchPlace.allCases.filter { $0 != .home || !model.meals.eatsLunchOut(person.id) }
        VStack(alignment: .leading, spacing: 2) {
            Text("Can \(person.name)'s lunch be heated there?")
            Text("So it's only offered what is safe. Change it in Settings, Meals, Use what we have.")
                .font(.footnote)
                .foregroundStyle(Brand.inkMuted)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
        Menu("Answer for \(person.name)") {
            ForEach(answers, id: \.self) { place in
                Button(place.answer) { model.setMeals { $0.pantry.setLunchPlace(place, for: person.id) } }
            }
        }
        .accessibilityIdentifier("lunch-place")
        Button("Don't ask about \(person.name)") { model.setMeals { $0.pantry.skipLunchQuestion(for: person.id) } }
            .accessibilityHint("Leftovers aren't planned for their lunch")
    }
}

/// How to eat it safely, a line for each thing to know.
struct LunchNoteRows: View {
    let notes: [LunchNote]

    var body: some View {
        ForEach(notes) { note in
            if note.isWarning {
                NoticeRow(note.text, kind: .warning)
            } else {
                Text(note.text)
                    .font(.footnote)
                    .foregroundStyle(Brand.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// On Plan dinners: the lunches leftovers would make. One that has its dinner cooked bigger starts switched off.
struct LunchIdeasSections: View {
    @Environment(AppModel.self) private var model
    let ideas: [LunchIdea]
    let ask: FamilyProfile?
    /// What was switched on or off here, by the lunch.
    @Binding var chosen: [LunchIdea.ID: Bool]

    var body: some View {
        if let ask {
            Section {
                LunchPlaceQuestion(person: ask)
            } header: {
                SectionHeader("Leftovers for lunch")
            }
            .lookRows()
        }
        ForEach(ideas) { idea in
            Section {
                Toggle(isOn: Binding(get: { chosen[idea.id] ?? !idea.cooksMore }, set: { chosen[idea.id] = $0 })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(idea.dish.title)
                        ForEach([idea.uses, who(idea), idea.cooksMore ? "Cooks that dinner bigger" : nil].compactMap { $0 }, id: \.self) { line in
                            Text(line).font(.footnote).foregroundStyle(Brand.inkMuted)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityIdentifier("lunch-idea-\(idea.day)")
                if chosen[idea.id] ?? !idea.cooksMore { LunchNoteRows(notes: idea.notes) }
            } header: {
                SectionHeader("Lunch, \(MealWeekView.dayTitle(idea.day))")
            }
            .lookRows()
        }
    }

    private func who(_ idea: LunchIdea) -> String? {
        let names = model.mealPeople.filter { idea.dish.eaters.contains($0.id) }.map(\.name)
        return names.isEmpty ? nil : "For \(names.formatted(.list(type: .and)))"
    }
}

/// In a meal: what to know of a lunch that is leftovers, planned here or by hand.
struct LunchNotesSection: View {
    @Environment(AppModel.self) private var model
    let day: String
    let slot: MealSlot
    let dishes: [Dish]

    var body: some View {
        let notes = day < MealDay.stamp(Date(), calendar: .current) ? [] : dishes.flatMap {
            model.meals.lunchNotes(for: $0, on: day, at: slot, people: model.mealPeople, calendar: .current)
        }
        if !notes.isEmpty {
            Section {
                LunchNoteRows(notes: notes)
            } header: {
                SectionHeader("Eating leftovers safely")
            }
            .lookRows()
        }
    }
}

/// Home, after "Any left?": what it could be, or what it is down for.
struct LeftoverUseRows: View {
    @Environment(AppModel.self) private var model
    let leftover: KeptLeftover

    var body: some View {
        let now = Date(), people = model.mealPeople
        if let planned = model.meals.plannedUse(of: leftover.id) {
            NoticeRow("On the plan for \(planned.when)", kind: .done)
            LunchNoteRows(notes: model.meals.lunchNotes(for: planned.dish, on: planned.day, at: planned.slot, people: people, calendar: .current))
        } else {
            let next = model.meals.nextUses(of: leftover.id, people: people, now: now, calendar: .current)
            ForEach(next.uses) { use in
                Button(title(use)) { model.setMeals { $0.use(use) } }
                    .accessibilityIdentifier("use-leftover-\(use.slot.rawValue)")
            }
            if let person = next.ask { LunchPlaceQuestion(person: person) }
        }
    }

    /// "Have it for Tuesday's lunch, for Sam", since a lunch may not be for everyone.
    private func title(_ use: LeftoverUse) -> String {
        let names = model.mealPeople.filter { use.dish.eaters.contains($0.id) }.map(\.name)
        let who = names.isEmpty || use.slot != .lunch ? "" : ", for \(names.formatted(.list(type: .and)))"
        return "Have it for \(use.when)\(who)"
    }
}
