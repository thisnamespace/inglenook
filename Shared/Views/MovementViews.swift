import InglenookCore
import SwiftUI

// Steps and standing (Michael's yes in principle, 28 Dec 2026): a small card on the home day while either
// is switched on, and a page with today, the last 7 days, the goal and the nudges. Drawn from what Apple
// Health answers as it opens, for the adult whose device this is. Never on the Board or a widget.

/// The home day's card: today's steps and stand hours, in a line each, and a health plan's card after it
/// (`HomePlanCard`). Nothing at all while they are off.
struct HomeMovementCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.stepsOn || model.standingOn {
            NavigationLink {
                MovementView()
            } label: {
                HStack(spacing: 14) {
                    Image(systemName: model.stepsOn ? "shoeprints.fill" : "figure.stand")
                        .font(.title3)
                        .foregroundStyle(Brand.tileInk)
                        .frame(width: 40, height: 40)
                        .background(Brand.tileWash, in: .rect(cornerRadius: 12))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) { lines }
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .homeCard(padding: 14)
                .contentShape(.rect(cornerRadius: 20))
                .accessibilityElement(children: .combine)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens steps and standing")
            .accessibilityIdentifier("home-movement")
            .task(id: [model.stepsOn, model.standingOn, model.numbersHidden]) { await model.readMovement() }
        }
        HomePlanCard()
    }

    @ViewBuilder private var lines: some View {
        if let figures = model.movement.figures {
            let today = figures.on(Date(), calendar: .current)
            if model.stepsOn {
                Text(MovementWords.steps(today?.steps)).font(.headline).foregroundStyle(Color.primary)
                if let goal = MovementWords.goalLine(today?.steps, goal: model.vault.movement.stepGoal) {
                    Text(goal).font(.subheadline).foregroundStyle(Brand.inkMuted)
                }
            }
            if model.standingOn, !model.stepsOn || today?.standHours != nil {
                Text(MovementWords.standHours(today?.standHours))
                    .font(model.stepsOn ? .subheadline : .headline)
                    .foregroundStyle(Color.primary)
            }
        } else {
            Text("Steps and standing").font(.headline).foregroundStyle(Color.primary)
        }
    }
}

/// Today and the last 7 days, with the goal and the nudges beneath.
struct MovementView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let settings = model.vault.movement
        Form {
            if model.numbersHidden {
                Section {
                    NoticeRow("Your health numbers are out of sight.")
                    Button("Show my numbers") { Task { await model.setNumbersHidden(false) } }
                }
                .lookRows()
            }
            if let figures = model.movement.figures {
                if model.stepsOn { steps(figures, settings) }
                if model.standingOn { standing(figures) }
            }
            if model.stepsOn, !model.numbersHidden { goal(settings) }
            if model.stepsOn { walk(settings) }
            if model.standingOn { reminders(settings) }
            Section {
                if !model.stepsOn { SourceSettingsLink(id: .healthSteps) { Text("Steps are off") } }
                if !model.standingOn { SourceSettingsLink(id: .healthStanding) { Text("Standing is off") } }
                HowThisWorksLink(paragraphs: [
                    "The figures come from Apple Health, on this device. They are read when you look and never kept, and they are never on the Board, a widget, the Lock Screen or anyone else's device.",
                    "You can ask in the conversation, such as \u{201C}How am I doing this week?\u{201D} Inglenook answers that itself. For anything it can't, only Apple's on-device brain is shown the figures, and an answer with them in it can't change anything.",
                    "Those answers are cleared when Inglenook locks, whatever you chose under Keep conversations for.",
                    "Nudges are planned each time you open Inglenook. Health can't be read while your phone is locked, so a nudge may come after you've reached your goal.",
                    "Your goal and nudges are listed in Settings, Privacy, What Inglenook knows, where you can delete them."
                ])
            }
            .lookRows()
        }
        .pushedTitle("Steps and standing")
        .lookPage()
        .task(id: [model.stepsOn, model.standingOn]) { await model.syncMovement(); await model.readMovement() }
        .refreshable { await model.readMovement() }
    }

    // MARK: Figures

    private func steps(_ figures: MovementFigures, _ settings: MovementSettings) -> some View {
        Section {
            if figures.hasSteps {
                let today = figures.on(Date(), calendar: .current)?.steps
                MovementToday(words: MovementWords.steps(today), under: MovementWords.goalLine(today, goal: settings.stepGoal))
                let most = max(figures.days.compactMap(\.steps).max() ?? 1, settings.stepGoal ?? 1)
                ForEach(figures.days.reversed().dropFirst()) { day in
                    MovementDayRow(day: day.day, words: MovementWords.steps(day.steps), share: Double(day.steps ?? 0) / Double(most),
                                   reached: MovementWords.reached(day.steps, goal: settings.stepGoal))
                }
            } else {
                MovementToday(words: MovementWords.noSteps, under: nil)
            }
        } header: {
            SectionHeader("Steps")
        } footer: {
            if !figures.hasSteps { FooterText(MovementWords.howToCheck) }
        }
        .lookRows()
    }

    private func standing(_ figures: MovementFigures) -> some View {
        Section {
            if figures.hasStandHours {
                MovementToday(words: MovementWords.standHours(figures.on(Date(), calendar: .current)?.standHours), under: nil)
                ForEach(figures.days.reversed().dropFirst()) { day in
                    MovementDayRow(day: day.day, words: MovementWords.standHours(day.standHours), share: Double(day.standHours ?? 0) / 24, reached: false)
                }
            } else {
                MovementToday(words: MovementWords.noStandHours, under: nil)
            }
        } header: {
            SectionHeader("Standing")
        } footer: {
            FooterText(figures.hasStandHours ? "Hours of the day with some standing in them, as your Apple Watch counts them."
                       : "Stand hours come from an Apple Watch. " + MovementWords.howToCheck)
        }
        .lookRows()
    }

    // MARK: What you choose

    private func goal(_ settings: MovementSettings) -> some View {
        Section {
            if let goal = settings.stepGoal {
                Stepper(value: Binding(get: { goal }, set: { new in Task { await model.setMovement { $0.setStepGoal(new) } } }),
                        in: MovementSettings.goalRange, step: MovementSettings.goalStep) {
                    Text("\(MovementWords.number(goal)) steps a day")
                }
                .accessibilityValue("\(MovementWords.number(goal)) steps")
                Button("Remove the goal", role: .destructive) { Task { await model.setMovement { $0.setStepGoal(nil) } } }
            } else {
                Button("Set a goal") { Task { await model.setMovement { $0.setStepGoal(MovementSettings.firstGoal) } } }
            }
        } header: {
            SectionHeader("Your goal")
        } footer: {
            FooterText("Yours to choose and change. It is kept on this device only.")
        }
        .lookRows()
    }

    private func walk(_ settings: MovementSettings) -> some View {
        Section {
            Toggle("An afternoon nudge", isOn: nudge(.walk, settings.walkNudge))
            if settings.walkNudge {
                DatePicker("At", selection: time(settings.walkAt) { $0.setWalkAt($1) }, in: range(MovementSettings.walkRange),
                           displayedComponents: .hourAndMinute)
            }
            if settings.walkNudge { NudgeProblemRows() }
        } footer: {
            FooterText("\u{201C}Fancy a walk?\u{201D}, once a day at most, and never with a figure. It leaves out a time when your calendar has something on, and a day when Inglenook has seen you reach your goal.")
        }
        .lookRows()
    }

    private func reminders(_ settings: MovementSettings) -> some View {
        Section {
            Toggle("Remind me to stand", isOn: nudge(.stand, settings.standReminders))
            if settings.standReminders {
                DatePicker("From", selection: time(settings.standFrom) { $0.setStandHours(from: $1) }, in: range(MovementSettings.standRange),
                           displayedComponents: .hourAndMinute)
                DatePicker("Until", selection: time(settings.standUntil) { $0.setStandHours(until: $1) },
                           in: range(settings.standFrom...MovementSettings.standRange.upperBound), displayedComponents: .hourAndMinute)
                Picker("Every", selection: Binding(get: { settings.standEvery }, set: { new in Task { await model.setMovement { $0.setStandEvery(new) } } })) {
                    ForEach(MovementSettings.standGaps, id: \.self) { minutes in
                        Text(minutes < 60 ? "\(minutes) minutes" : minutes == 60 ? "Hour" : minutes == 90 ? "Hour and a half" : "\(minutes / 60) hours").tag(minutes)
                    }
                }
                .tint(Brand.inkMuted)
                ForEach(CheckInEditor.weekdayOrder, id: \.self) { weekday in
                    Toggle(Calendar.current.weekdaySymbols[weekday - 1], isOn: Binding(
                        get: { settings.standDays.contains(weekday) },
                        set: { on in Task { await model.setMovement { $0.setStandDay(weekday, on) } } }))
                }
                NudgeProblemRows()
            }
        } footer: {
            FooterText(model.movement.figures?.hasStandHours == true
                       ? "Your Apple Watch can already remind you to stand, so Inglenook leaves this off unless you turn it on."
                       : "By the clock, at the times you choose. Inglenook can't tell whether you're sitting. It leaves out a time when your calendar has something on.")
        }
        .lookRows()
    }

    private func nudge(_ kind: MovementNudge.Kind, _ isOn: Bool) -> Binding<Bool> {
        Binding(get: { isOn }, set: { on in Task { await model.setMovementNudge(kind, on: on) } })
    }

    /// Minutes after midnight, as a time picker holds them.
    private func time(_ minutes: Int, set: @escaping (inout MovementSettings, Int) -> Void) -> Binding<Date> {
        Binding(get: { Self.date(minutes) }, set: { date in
            let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
            let chosen = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
            Task { await model.setMovement { set(&$0, chosen) } }
        })
    }

    private func range(_ minutes: ClosedRange<Int>) -> ClosedRange<Date> {
        let from = Self.date(minutes.lowerBound)
        return from...max(from, Self.date(minutes.upperBound))
    }

    private static func date(_ minutes: Int) -> Date {
        Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date()) ?? Date()
    }
}

/// Why a nudge that is on can't come: the briefing is off, or iOS won't let Inglenook send any.
struct NudgeProblemRows: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.vault.briefing.level == .off {
            NoticeRow("Nudges come only while the briefing is on, in Notifications, under your face on Home.", kind: .warning)
        } else if model.movement.notificationsRefused {
            NoticeRow("Notifications are off for Inglenook in the Settings app, so this can't come.", kind: .warning)
        }
    }
}

/// Today's figure, large.
private struct MovementToday: View {
    let words: String
    let under: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Today").font(.subheadline).foregroundStyle(Brand.inkMuted)
            Text(words).font(.title2.bold()).foregroundStyle(Color.primary)
            if let under { Text(under).foregroundStyle(Color.primary) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// An earlier day: its name, its figure and a bar, which says nothing the words don't.
private struct MovementDayRow: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let day: Date
    let words: String
    let share: Double
    let reached: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
                : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 12))
            layout {
                Text(day.formatted(.dateTime.weekday(.wide))).foregroundStyle(Color.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(reached ? "\(words), goal reached" : words).foregroundStyle(Brand.inkMuted)
            }
            if share > 0 {
                Capsule()
                    .fill(Brand.tileInk)
                    .frame(height: 6)
                    .scaleEffect(x: min(share, 1), anchor: .leading)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Settings, Connections, Apple Health: steps or standing. Who it is for, what went wrong, and its page.
struct MovementSourceSection: View {
    @Environment(AppModel.self) private var model
    let isOn: Bool

    var body: some View {
        Section {
            if let person = HealthNutrition.person(in: model.vault.profiles) {
                Text("For \(person.name), on this device")
            } else if let problem = HealthNutrition.problem(in: model.vault.profiles) {
                NoticeRow(problem, kind: .warning)
                WhoYouAreRows(adultsOnly: true)
            }
            if let note = model.movement.note { NoticeRow(note, kind: .warning) }
            if isOn { NavigationLink("Steps and standing") { MovementView() } }
        } footer: {
            FooterText("Shows on Home and in the conversation while it is on. Only Apple's on-device brain can be shown it, when you ask. No other brain ever sees it.")
        }
        .lookRows()
    }
}

/// What Inglenook knows: the goal and the nudges, to change or delete (rule 6).
struct MovementKnownSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let kept = model.vault.movement
        if kept != .off {
            Section {
                ForEach(kept.listings, id: \.self) { Text($0) }
                if kept.listings.isEmpty { Text("Times for nudges that are switched off") }
                if model.stepsOn || model.standingOn { NavigationLink("Change") { MovementView() } }
                Button("Delete", role: .destructive) { Task { await model.setMovement { $0 = .off } } }
                    .accessibilityHint("Deletes the goal and switches the nudges off")
            } header: {
                SectionHeader("Steps and standing")
            } footer: {
                FooterText("What you chose, on this device only. Your steps and stand hours are read from Apple Health when you look, and never kept.")
            }
            .lookRows()
        }
    }
}
