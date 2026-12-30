import InglenookCore
import SwiftUI

/// Eats elsewhere, from a person's page: which meals they have somewhere else, on the same days each week.
struct EatsElsewhereView: View {
    @Environment(AppModel.self) private var model
    /// Only theirs. Nil is everyone's.
    var person: UUID?
    @State private var editing: EatsElsewhere?

    var body: some View {
        let all = model.meals.eatsElsewhere
        let entries = all.filter { person == nil || $0.person == person }
        Form {
            if entries.isEmpty {
                Section {
                    EmptyState(title: "Everyone eats at home", systemImage: "house",
                               message: "Add the meals someone has at nursery, school or work, and the family meal is planned without them.")
                }
                .lookRows()
            } else {
                Section {
                    ForEach(entries) { entry in
                        Button { editing = entry } label: { EatsElsewhereRow(entry: entry, name: name(of: entry)) }
                            .tint(.primary)
                            .swipeActions {
                                Button("Delete", role: .destructive) { delete(entry) }
                            }
                    }
                } footer: {
                    FooterText("They start off the family's dishes on those days. To have them at home after all, open the dish and switch them on.")
                }
                .lookRows()
            }
            Section {
                Button("Add") {
                    guard let person = model.mealPeople.first(where: { $0.id == person }) ?? model.mealPeople.last else { return }
                    editing = EatsElsewhere(person: person.id, place: "", weekdays: [], slots: [.lunch])
                }
                .disabled(all.count >= EatsElsewhere.most || model.mealPeople.isEmpty)
            }
            .lookRows()
        }
        .navigationTitle("Eats elsewhere")
        .lookPage()
        .sheet(item: $editing) { entry in
            NavigationStack { EatsElsewhereEditor(entry: entry, isNew: !entries.contains { $0.id == entry.id }) }
                .talksInFront()
        }
    }

    private func name(of entry: EatsElsewhere) -> String {
        model.mealPeople.first { $0.id == entry.person }?.name ?? "Someone"
    }

    private func delete(_ entry: EatsElsewhere) {
        model.setMeals { $0.removeElsewhere(entry.id) }
    }
}

/// "Percy, at nursery" over "Lunch, on Mon, Tue and Wed".
private struct EatsElsewhereRow: View {
    let entry: EatsElsewhere
    let name: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(name), \(entry.whereTo)")
            Text("\(meals), on \(days)")
                .font(.subheadline)
                .foregroundStyle(Brand.inkMuted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    private var meals: String {
        MealSlot.allCases.filter(entry.slots.contains).map(\.label).formatted(.list(type: .and))
    }

    private var days: String {
        if entry.weekdays.count == 7 { return "every day" }
        let symbols = Calendar.current.shortWeekdaySymbols
        return Weekdays.inOrder.filter(entry.weekdays.contains).map { symbols[$0 - 1] }.formatted(.list(type: .and))
    }
}

/// The weekdays in the order this device's calendar starts them.
enum Weekdays {
    static var inOrder: [Int] {
        let first = Calendar.current.firstWeekday
        return (0..<7).map { (first - 1 + $0) % 7 + 1 }
    }
}

/// Adds one, or changes it.
private struct EatsElsewhereEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    private let id: UUID
    private let isNew: Bool
    @State private var person: UUID
    @State private var place: String
    @State private var weekdays: Set<Int>
    @State private var slots: Set<MealSlot>

    init(entry: EatsElsewhere, isNew: Bool) {
        id = entry.id
        self.isNew = isNew
        _person = State(initialValue: entry.person)
        _place = State(initialValue: entry.place)
        _weekdays = State(initialValue: entry.weekdays)
        _slots = State(initialValue: entry.slots)
    }

    private var draft: EatsElsewhere {
        EatsElsewhere(id: id, person: person, place: place, weekdays: weekdays, slots: slots)
    }

    /// Every box on the form, kept across a lock and put back (`KeptTyped`).
    private struct Typed: Codable, Equatable {
        var person: UUID
        var place: String
        var weekdays: Set<Int>
        var slots: Set<MealSlot>
    }

    private var typed: Typed {
        get { Typed(person: person, place: place, weekdays: weekdays, slots: slots) }
        nonmutating set {
            person = newValue.person
            place = newValue.place
            weekdays = newValue.weekdays
            slots = newValue.slots
        }
    }

    var body: some View {
        Form {
            Section {
                Picker("Who", selection: $person) {
                    ForEach(model.mealPeople) { Text($0.name).tag($0.id) }
                }
                TextField("Where", text: $place)
            } footer: {
                FooterText("Such as nursery, school or Gran's.")
            }
            .lookRows()

            Section {
                if typeSize.isAccessibilitySize {
                    // No room for seven side by side: one switch a row, with the day in full.
                    ForEach(Weekdays.inOrder, id: \.self) { day in
                        Toggle(Calendar.current.weekdaySymbols[day - 1], isOn: binding(day))
                    }
                } else {
                    HStack(spacing: 4) {
                        ForEach(Weekdays.inOrder, id: \.self) { day in
                            Toggle(isOn: binding(day)) {
                                Text(Calendar.current.veryShortWeekdaySymbols[day - 1])
                                    .frame(maxWidth: .infinity, minHeight: 30)
                            }
                            .toggleStyle(.button)
                            .buttonStyle(.bordered)
                            .accessibilityLabel(Calendar.current.weekdaySymbols[day - 1])
                        }
                    }
                }
            } header: {
                SectionHeader("Days")
            }
            .lookRows()

            Section {
                ForEach(MealSlot.allCases, id: \.self) { slot in
                    Toggle(slot.label, isOn: Binding(
                        get: { slots.contains(slot) },
                        set: { on in if on { slots.insert(slot) } else { slots.remove(slot) } }))
                }
            } header: {
                SectionHeader("Meals they have there")
            } footer: {
                FooterText("Meals already planned from today on are changed to match. A dish only they are having stays.")
            }
            .lookRows()
        }
        .navigationTitle(isNew ? "Eats elsewhere" : "Change")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .lookPage()
        .wayOut(keeping: Binding(get: { typed }, set: { typed = $0 }), as: .eatsElsewhere, of: id.uuidString) { $0.place }
        .saveButton(missing: WhatIsMissing.eatsElsewhere(draft)) {
            let entry = draft
            model.setMeals { $0.setElsewhere(entry, today: MealDay.stamp(Date(), calendar: .current), calendar: .current) }
            dismiss()
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 480)
        #endif
    }

    private func binding(_ day: Int) -> Binding<Bool> {
        Binding(get: { weekdays.contains(day) },
                set: { on in if on { weekdays.insert(day) } else { weekdays.remove(day) } })
    }
}
