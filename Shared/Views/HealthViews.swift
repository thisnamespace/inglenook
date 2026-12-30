import InglenookCore
import SwiftUI
#if os(iOS)
import UIKit
#else
import AppKit
#endif

// Meals and groceries, step 11b (docs/plans/meals.md, section 6): what this device's adult planned
// beside what Apple Health says they ate, a mark for a meal eaten, and the figures as text for a
// diet app that doesn't read Health. Shown on the tracking week, for the figures they track.

/// The tracking week's section for this device's person: today's meals, then planned and eaten.
struct HealthWeekSection: View {
    @Environment(AppModel.self) private var model
    let days: [String]
    @State private var eaten: [String: [TrackPick: HealthEaten]] = [:]
    @State private var note: String?
    /// With a health plan, the planned plate is filled in to change before it is written.
    @State private var eating: HealthEntry?

    var body: some View {
        // Your own plate as a health plan has it; the same as the meals without one.
        let book = model.fittedMeals(on: days)
        let today = MealDay.stamp(Date(), calendar: .current)
        if let person = HealthNutrition.person(in: model.vault.profiles) {
            // Out of sight while the person has their health numbers hidden (`HealthPlanSettings.numbersHidden`).
            let figures = model.numbersHidden ? [] : book.tracking.tracking(for: person).figures
            let entries = days.contains(today) && !model.numbersHidden ? HealthNutrition.entries(on: today, person: person.id, in: book) : []
            let access = model.healthAccess
            if !entries.isEmpty {
                Section {
                    ForEach(entries) { entry in
                        if access == .readWrite {
                            Toggle("I ate \(entry.title)", isOn: Binding(
                                get: { book.eaten.contains(entry.id) },
                                set: { on in
                                    if on, !model.plateFits.isEmpty { eating = entry } else { Task { note = await model.setEaten(entry, on) } }
                                }))
                        }
                        Button("Copy \(entry.title) for my diet app") {
                            Self.copy(HealthNutrition.copyText(entry))
                            note = "Copied: \(HealthNutrition.copyText(entry))"
                        }
                    }
                    if let note {
                        NoticeRow(note)
                    }
                    if let entry = eating {
                        AteThisRows(entry: entry) { share in
                            eating = nil
                            if let share { Task { note = await model.setEaten(entry.times(share), true) } }
                        }
                    }
                } header: {
                    SectionHeader("\(person.name)'s meals today")
                } footer: {
                    FooterText(access == .readWrite
                               ? "I ate this writes the meal's figures to Apple Health, marked as Inglenook's. If your diet app logs the same meal, Health will hold it twice."
                               : "Copy puts the meal's figures on the clipboard as text, to paste into a diet app.")
                }
                .lookRows()
            }

            if access > .off, !figures.isEmpty {
                let past = days.filter { $0 <= today }
                let week = MealTracking.week(past, for: person.id, in: book)
                Section {
                    if past.isEmpty {
                        Text("Nothing to compare until the week starts").foregroundStyle(Brand.inkMuted)
                    }
                    ForEach(figures, id: \.self) { pick in
                        if days.contains(today) {
                            Text("\(pick.label) today: \(HealthNutrition.line(pick, planned: week.days[today].flatMap(pick.amount(in:)), eaten: eaten[today]?[pick]))")
                        }
                        if past.count > 1 {
                            Text("\(pick.label) this week so far: \(HealthNutrition.line(pick, planned: Self.planned(pick, in: week), eaten: Self.total(pick, over: past, in: eaten)))")
                        }
                    }
                } header: {
                    SectionHeader("Planned and eaten")
                } footer: {
                    FooterText("Eaten comes from Apple Health, from any app that logs food there. It is read when you look and never kept. If you didn't let Inglenook read a figure, it shows as nothing logged.")
                }
                .task(id: days + book.eaten.map(\.uuidString)) {
                    var found: [String: [TrackPick: HealthEaten]] = [:]
                    for day in past { found[day] = await model.healthEaten(on: day) }
                    eaten = found
                }
                .lookRows()
            }
        }
    }

    private static func planned(_ pick: TrackPick, in week: WeekTracking) -> Double? {
        let amounts = week.days.values.compactMap(pick.amount(in:))
        return amounts.isEmpty ? nil : amounts.reduce(0, +)
    }

    private static func total(_ pick: TrackPick, over days: [String], in eaten: [String: [TrackPick: HealthEaten]]) -> HealthEaten? {
        let found = days.compactMap { eaten[$0]?[pick] }
        guard !found.isEmpty else { return nil }
        return HealthEaten(amount: found.reduce(0) { $0 + $1.amount }, sources: Array(Set(found.flatMap(\.sources))))
    }

    private static func copy(_ text: String) { Clipboard.copy(text, for: 10 * 60) }
}

/// Settings, Connections, Apple Health: who it is for, what went wrong, and the way to take
/// Inglenook's entries back out.
struct HealthSourceSection: View {
    @Environment(AppModel.self) private var model
    @State private var confirming = false

    var body: some View {
        Section {
            if let person = HealthNutrition.person(in: model.vault.profiles) {
                Text("For \(person.name), on this device")
            } else if let problem = HealthNutrition.problem(in: model.vault.profiles) {
                NoticeRow(problem, kind: .warning)
                WhoYouAreRows(adultsOnly: true)
            }
            if let note = model.healthNote {
                NoticeRow(note)
            }
            HowThisWorksLink(paragraphs: [
                "Apple Health is on iPhone and iPad.",
                "Read only shows what you ate, from any app that logs food to Health, beside what you planned, on the week's Tracking screen.",
                "Read and write also lets you mark a planned meal as eaten, which writes its figures to Health.",
                "If you log meals in another app that writes to Health, choose Read only, or Health will hold those meals twice.",
                "Turning this off leaves what Inglenook wrote in Health until you remove it here or in the Health app.",
                "No brain sees any of it."
            ])
            Button("Remove what Inglenook wrote", role: .destructive) { confirming = true }
                .confirmationDialog("Remove every meal Inglenook wrote to Apple Health?", isPresented: $confirming, titleVisibility: .visible) {
                    Button("Remove them", role: .destructive) {
                        Task { model.healthNote = await model.removeHealthEntries() }
                    }
                }
        } footer: {
            FooterText("Read only shows what you ate beside what you planned. No brain sees any of it.")
        }
        .lookRows()
    }
}
