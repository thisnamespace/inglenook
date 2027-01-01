import InglenookCore
import SwiftUI

// Meals and groceries, step 8 (docs/plans/meals.md, section 6): Tracking. Off for everyone until
// switched on, and each person picks what they track. A child can have Variety and Good sources
// only: counts of meals, never a figure about the child. Everything is worked out on this device
// from the built-in UK food tables; no brain and no network.

extension AppModel {
    func setTracking(_ tracking: PersonTracking, for person: FamilyProfile) {
        setMeals { $0.tracking.set(tracking, for: person) }
    }

    /// Whose tracking this device shows: with a person set in Meals, Recipes and choices, their own and the
    /// children's; with none, everyone's who has it on. An adult's figures aren't shown on
    /// another adult's device.
    var trackedPeople: [FamilyProfile] {
        let on = mealPeople.filter { !meals.tracking.tracking(for: $0).isOff }
        guard let mine = meals.thisPerson, mealPeople.contains(where: { $0.id == mine }) else { return on }
        return on.filter { $0.id == mine || $0.stage == .child }
    }
}

/// Health, What each person tracks: each person, and what they track.
struct TrackingSettingsView: View {
    static let title = "Who tracks what"

    @Environment(AppModel.self) private var model
    @State private var guide: SetupGuide?

    var body: some View {
        let people = model.mealPeople
        Form {
            if let me = model.planPerson, people.contains(where: { $0.id == me.id }), model.meals.tracking.tracking(for: me).isOff {
                Section {
                    HelpMeChooseButton(.eatingWell(me.id), opens: $guide)
                } footer: {
                    FooterText("A few questions about what you'd like, and Inglenook fills in the rest for you.")
                }
                .lookRows()
            }
            Section {
                if people.isEmpty {
                    NoticeRow("Add the family in Settings, People and invites first")
                    NavigationLink("Open \(SettingsPlace.people.title)") { PeopleView() }
                }
                ForEach(people) { person in
                    NavigationLink {
                        PersonTrackingView(personID: person.id)
                    } label: {
                        ValueRow(person.name, value: Self.summary(model.meals.tracking.tracking(for: person)))
                    }
                }
            } footer: {
                FooterText("Nothing is tracked until someone switches it on for themselves, and each sees only their own. A child's calories are never counted or shown.")
            }
            .lookRows()

            Section {
                FooterText(FoodTables.credit + " Everything is worked out on this device. A guide, not advice.")
            }
            .lookRows()
        }
        .navigationTitle(Self.title)
        .lookPage()
        .setupGuide($guide)
    }

    static func summary(_ tracking: PersonTracking) -> String {
        let picks = TrackPick.allCases.filter(tracking.picks.contains)
        return picks.isEmpty ? "Off" : picks.map(\.label).joined(separator: ", ")
    }
}

/// What one person tracks.
struct PersonTrackingView: View {
    @Environment(AppModel.self) private var model
    @State private var guide: SetupGuide?
    let personID: UUID

    var body: some View {
        if let person = model.mealPeople.first(where: { $0.id == personID }) {
            let tracking = model.meals.tracking.tracking(for: person)
            let isChild = person.mayBeChild
            Form {
                // For them to answer themselves, so only on their own.
                if !isChild, person.id == model.planPerson?.id { Section { HelpMeChooseButton(.eatingWell(person.id), opens: $guide) }.lookRows() }
                Section {
                    pick(.variety, person, tracking)
                    pick(.goodSources, person, tracking)
                } header: {
                    SectionHeader("Counts of meals")
                } footer: {
                    FooterText("Counted across the week. Neither shows a figure about \(isChild ? person.name : "you").")
                }
                .lookRows()

                if tracking.picks.contains(.goodSources) {
                    Section("Good sources of") {
                        ForEach(GoodSource.allCases, id: \.self) { source in
                            Toggle(source.label.prefix(1).uppercased() + source.label.dropFirst(), isOn: Binding(
                                get: { tracking.sources.contains(source) },
                                set: { on in
                                    var next = tracking
                                    if on { next.sources.insert(source) } else { next.sources.remove(source) }
                                    model.setTracking(next, for: person)
                                }))
                        }
                    }
                    .lookRows()
                }

                if isChild {
                    Section {
                        FooterText("Calories, weight and other figures are never counted or shown for a child, and no target can be set.")
                        if person.stage != .child {
                            NavigationLink("Say whether \(person.name) is an adult or a child") { PeopleView() }
                        }
                    }
                    .lookRows()
                } else {
                    Section {
                        ForEach(TrackPick.allCases.filter { !$0.isCountsOnly }, id: \.self) { item in
                            pick(item, person, tracking)
                        }
                    } header: {
                        SectionHeader("Figures for a day")
                    } footer: {
                        FooterText("From the meals planned for you. Shown only to you.")
                    }
                    .lookRows()

                    ForEach(tracking.figures, id: \.self) { item in
                        TargetSection(person: person, pick: item)
                    }
                }
            }
            .pushedTitle(person.name)
            .scrollDismissesKeyboard(.immediately)
            .lookPage()
            .setupGuide($guide)
        }
    }

    private func pick(_ item: TrackPick, _ person: FamilyProfile, _ tracking: PersonTracking) -> some View {
        Toggle(item.label, isOn: Binding(
            get: { tracking.picks.contains(item) },
            set: { on in
                var next = tracking
                if on { next.picks.insert(item) } else { next.picks.remove(item) }
                model.setTracking(next, for: person)
            }))
    }
}

/// A target for one figure: none, at least or at most. Without one the figure is just shown.
private struct TargetSection: View {
    @Environment(AppModel.self) private var model
    let person: FamilyProfile
    let pick: TrackPick
    @State private var amount = ""

    var body: some View {
        let tracking = model.meals.tracking.tracking(for: person)
        let target = tracking.target(for: pick)
        Section {
            Picker("Target", selection: Binding(
                get: { target?.kind },
                set: { kind in
                    var next = tracking
                    next.targets[pick.rawValue] = kind.map { TrackTarget(kind: $0, amount: target?.amount ?? 0) }
                    model.setTracking(next, for: person)
                })) {
                Text("None").tag(TrackTarget.Kind?.none)
                ForEach(TrackTarget.Kind.allCases, id: \.self) { kind in
                    Text(kind.label).tag(TrackTarget.Kind?.some(kind))
                }
            }
            if let target {
                TextField("Amount", text: $amount)
                    .accessibilityLabel("\(pick.label) target for a day, in \(pick.unit)")
                    #if os(iOS)
                    .keyboardType(.decimalPad)
                    .numberPadDone()
                    #endif
                    .onChange(of: amount) {
                        guard let value = Double(amount.replacingOccurrences(of: ",", with: ".")), value.isFinite, value >= 0,
                              value != target.amount else { return }
                        var next = tracking
                        next.targets[pick.rawValue] = TrackTarget(kind: target.kind, amount: value)
                        model.setTracking(next, for: person)
                    }
                if target.amount > 0 {
                    Text("\(target.kind.label) \(pick.text(target.amount)) a day").foregroundStyle(Brand.inkMuted)
                }
            }
        } header: {
            SectionHeader(pick.label)
        }
        // As it opens, and when a guide fills it in. What is being typed is the target already.
        .onChange(of: target?.amount, initial: true) { _, saved in
            guard let saved, saved > 0, Double(amount.replacingOccurrences(of: ",", with: ".")) != saved else { return }
            amount = saved == saved.rounded() ? String(Int(saved)) : String(saved)
        }
        .lookRows()
    }
}

/// A week as Tracking sees it, for each person this device shows.
struct TrackingWeekView: View {
    static let title = "Tracking this week"

    @Environment(AppModel.self) private var model
    let days: [String]

    var body: some View {
        // Your own plate as a health plan has it; the same as the meals without one.
        let book = model.fittedMeals(on: days)
        Form {
            ForEach(model.trackedPeople) { person in
                let tracking = book.tracking.tracking(for: person)
                let week = MealTracking.week(days, for: person.id, in: book)
                Section {
                    if week.meals == 0 {
                        Text(week.unread == 0 ? "No meals planned this week" : "No meals from a recipe this week")
                    } else {
                        if tracking.picks.contains(.variety) { variety(week) }
                        if tracking.picks.contains(.goodSources) {
                            ForEach(GoodSource.allCases.filter(tracking.sources.contains), id: \.self) { source in
                                ValueRow("Good source of \(source.label)", value: Self.meals(week.sourceMeals[source, default: 0]))
                            }
                            if let line = MealTracking.prompt(for: person, week: week, tracking: tracking, in: book) {
                                Text(line)
                            }
                        }
                        // Figures are an adult's own; a child's tracking never has any. Out of sight while hidden.
                        ForEach(model.numbersHidden ? [] : tracking.figures, id: \.self) { item in
                            if let average = week.dailyAverage(item) {
                                ValueRow(item.label, value: "\(item.text(average)) a day")
                                if let target = tracking.target(for: item), target.amount > 0 {
                                    let met = week.days.values.filter { target.isMet(by: item.amount(in: $0) ?? 0) }.count
                                    Text("\(target.kind.label) \(item.text(target.amount)): met on \(met) of \(week.days.count) \(week.days.count == 1 ? "day" : "days")")
                                        .font(.footnote)
                                        .foregroundStyle(Brand.inkMuted)
                                }
                            }
                        }
                    }
                } header: {
                    SectionHeader(person.name)
                } footer: {
                    FooterText(Self.footer(week))
                }
                .lookRows()
            }

            HealthWeekSection(days: days)

            Section {
                FooterText(FoodTables.credit + " A guide, not advice: foods are matched by name, and cooking changes what is in them.")
            }
            .lookRows()
        }
        .navigationTitle(Self.title)
        .lookPage()
        .task { await model.readHealthPlan() }
    }

    @ViewBuilder
    private func variety(_ week: WeekTracking) -> some View {
        ForEach(FoodGroup.allCases, id: \.self) { group in
            ValueRow(group.label, value: "\(week.groupMeals[group, default: 0]) of \(Self.meals(week.meals))")
        }
        ValueRow("Different fruit, veg and pulses", value: String(week.plants.count))
        if !week.plants.isEmpty {
            Text(week.plants.sorted().joined(separator: ", "))
                .font(.footnote)
                .foregroundStyle(Brand.inkMuted)
        }
        ValueRow("Meals with oily fish", value: String(week.oilyFishMeals))
        ValueRow("Days with no meat or fish", value: String(week.meatFreeDays))
    }

    private static func meals(_ count: Int) -> String { count == 1 ? "1 meal" : "\(count) meals" }

    private static func footer(_ week: WeekTracking) -> String {
        var parts: [String] = []
        if let coverage = week.coverage { parts.append("Worked out \(coverage); the rest had no amount or no match in the food tables.") }
        if week.unread > 0 { parts.append("\(meals(week.unread)) with no recipe \(week.unread == 1 ? "isn't" : "aren't") counted.") }
        return parts.isEmpty ? "From every ingredient in the week's recipes." : parts.joined(separator: " ")
    }
}
