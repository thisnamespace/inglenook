import InglenookCore
import SwiftUI

/// Notifications, Mornings and evenings: the day to hear in the morning, when this phone goes quiet, what may still come, and the one line about tomorrow. It
/// starts as it always was: quiet from 22:00, and no line. Each phone has its own.
struct EveningsView: View {
    @Environment(AppModel.self) private var model
    @State private var guide: SetupGuide?

    var body: some View {
        let evening = model.vault.daysThatMatter.evening
        let briefingOff = model.vault.lockScreenSettings.level == .off
        Form {
            Section { HelpMeChooseButton(.everyday(.mornings), opens: $guide) }.lookRows()
            Section {
                Button("Hear the day") { Task { await model.sayMorning(model.heardWords(.morning), in: nil) } }
                Toggle("A button on Home until 11:00", isOn: Binding(get: { model.vault.daysThatMatter.morningButton },
                                                                    set: { on in model.update { $0.daysThatMatter.morningButton = on } }))
            } header: {
                SectionHeader("Good morning")
            } footer: {
                FooterText("Or say \u{201C}Good morning\u{201D} to Inglenook. Nothing marked Only me is said.")
            }
            .lookRows()

            AfterTheMorningSection()

            Section {
                Picker("Go quiet at", selection: Binding(get: { evening.quietFrom }, set: { at in change { $0.setQuiet(from: at) } })) {
                    ForEach(EveningSettings.choices(EveningSettings.quietRange), id: \.self) { Text(CheckInText.clock($0)).tag($0) }
                }
                Picker("What may still come", selection: Binding(get: { evening.mayCome }, set: { may in change { $0.mayCome = may } })) {
                    ForEach(EveningSettings.MayCome.allCases, id: \.self) { Text($0.label).tag($0) }
                }
            } header: {
                SectionHeader("Quiet")
            } footer: {
                FooterText("Until 07:00, on this \(AppModel.familyDeviceKind) only.")
            }
            .lookRows()

            stillComes(evening)

            Section {
                Toggle("One line about tomorrow", isOn: Binding(
                    get: { evening.tomorrowAt != nil }, set: { on in change { $0.setTomorrow(at: on ? EveningSettings.usualTomorrow : nil) } }))
                if let at = evening.tomorrowAt {
                    Picker("At", selection: Binding(get: { at }, set: { at in change { $0.setTomorrow(at: at) } })) {
                        ForEach(EveningSettings.choices(EveningSettings.tomorrowRange), id: \.self) { Text(CheckInText.clock($0)).tag($0) }
                    }
                    Toggle("Read it to me when I tap it", isOn: Binding(get: { evening.readsTomorrow }, set: { on in change { $0.readsTomorrow = on } }))
                    if briefingOff {
                        NoticeRow("Nothing may show outside Inglenook yet, so it can't come. Choose a level in Notifications, under your face on Home.", kind: .warning)
                    } else if let line = model.tomorrowPreview {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Tonight's").font(.footnote).foregroundStyle(Brand.inkMuted)
                            Text(line).fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            } header: {
                SectionHeader("Tomorrow")
            } footer: {
                FooterText("It says as much as Notifications allows, and doesn't come when nothing is on.")
            }
            .lookRows()

            Section { HowThisWorksLink(paragraphs: Self.facts) }.lookRows()
        }
        .pushedTitle("Mornings and evenings")
        .setupGuide($guide)
        .lookPage()
    }

    private static let facts = [
        "Good morning says the weather if that is on, who is where, what to bring, when to leave and what's for dinner. Say \u{201C}stop\u{201D} and it stops.",
        "To hear it when your alarm stops, run Good morning from Shortcuts.",
        "Something big tomorrow is a clash. It comes only before 22:00, so it is for when you go quiet earlier than that. A clash that starts before 08:00 still comes in the night."
    ]

    /// What was asked for comes whatever the time, and is named, so quiet is never a surprise either way.
    private func stillComes(_ evening: EveningSettings) -> some View {
        let checkIns = evening.stillAsk(model.checkIns)
        return Section {
            ForEach(checkIns) { checkIn in
                ValueRow(model.checkInTitle(checkIn), value: checkIn.afterLastEvent == true ? "After the last event" : CheckInText.clock(checkIn.start))
            }
            Text("Alarms and timers you set").fixedSize(horizontal: false, vertical: true)
            if model.vault.nudges.leaveBy { Text("Time to leave, for something this evening").fixedSize(horizontal: false, vertical: true) }
        } header: {
            SectionHeader("These still come")
        } footer: {
            FooterText(checkIns.isEmpty ? "None of your check-ins ask after that." : "You set these for the evening, so they still ask.")
        }
        .lookRows()
    }

    private func change(_ edit: (inout EveningSettings) -> Void) {
        model.setEvening(edit)
    }
}
