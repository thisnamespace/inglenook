import InglenookCore
import SwiftUI

/// Settings, Board as a screen: puts it up, and says how it behaves. An iPad only (`AppModel.offersDockedBoard`).
struct DockedBoardSettingsRow: View {
    static var isOffered: Bool {
        #if os(iOS)
        AppModel.offersDockedBoard
        #else
        false
        #endif
    }

    var body: some View {
        #if os(iOS)
        if AppModel.offersDockedBoard {
            NavigationLink {
                DockedBoardSettingsView()
            } label: {
                SettingsRow("Board as a screen", systemImage: "ipad.landscape", tint: .gray)
            }
        }
        #endif
    }
}

extension View {
    /// The Board's own button for it, on an iPad.
    func offersDockedBoard() -> some View {
        modifier(OffersDockedBoard())
    }
}

private struct OffersDockedBoard: ViewModifier {
    #if os(iOS)
    @State private var showing = false
    #endif

    func body(content: Content) -> some View {
        #if os(iOS)
        content
            .toolbar {
                if AppModel.offersDockedBoard {
                    ToolbarItem {
                        Button {
                            showing = true
                        } label: {
                            Label("Show the Board as a screen", systemImage: "ipad.landscape")
                        }
                    }
                }
            }
            .sheet(isPresented: $showing) { DockedBoardSheet() }
        #else
        content
        #endif
    }
}

#if os(iOS)
private struct DockedBoardSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            DockedBoardSettingsView()
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close") { dismiss() }
                    }
                }
        }
    }
}

struct DockedBoardSettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let screen = model.vault.app.dockedScreen
        let level = model.dockedLevel
        Form {
            Section {
                if model.vault.policy.grant(for: .calendar).access < .read {
                    Text("Calendars are off in Settings, Connections, so there's nothing to show yet.")
                    SourceSettingsLink(id: .calendar) { Text("Open Calendars") }
                } else {
                    if level == .off {
                        Text("Nothing may show outside Inglenook's lock yet. Choose what may in Briefing first.")
                    } else {
                        Button("Show the Board as a screen") { model.showDockedBoard() }
                    }
                    NavigationLink {
                        BriefingSettingsView()
                    } label: {
                        SettingsRow("Briefing", value: level.label, systemImage: "sun.horizon", tint: .accentColor)
                    }
                }
            } footer: {
                FooterText(Self.shows(level) + "Inglenook locks first, so anything else asks for Face ID, Touch ID or your passcode.")
            }
            .lookRows()

            Section {
                Toggle("Stay on without the charger", isOn: Binding(
                    get: { screen.awakeOnBattery },
                    set: { on in model.setDockedScreen { $0.awakeOnBattery = on } }))
                Toggle("Dim in the evening", isOn: Binding(
                    get: { screen.dims },
                    set: { on in model.setDockedScreen { $0.dims = on } }))
                if screen.dims {
                    DatePicker("From", selection: Binding(
                        get: { Self.time(screen.dimFrom) },
                        set: { date in model.setDockedScreen { $0.setDimFrom(Self.minutes(date)) } }),
                               displayedComponents: .hourAndMinute)
                    DatePicker("Until", selection: Binding(
                        get: { Self.time(screen.dimUntil) },
                        set: { date in model.setDockedScreen { $0.setDimUntil(Self.minutes(date)) } }),
                               displayedComponents: .hourAndMinute)
                }
            } header: {
                SectionHeader("While it's up")
            } footer: {
                FooterText("On its charger the screen stays on. Off it, the iPad locks itself as usual unless you choose otherwise. A touch brightens a dimmed screen for a minute.")
            }
            .lookRows()

            if model.weatherOn {
                Section {
                    Picker("Your area", selection: Binding(
                        get: { screen.weatherAccuracy },
                        set: { accuracy in model.setDockedScreen { $0.weatherAccuracy = accuracy } })) {
                        ForEach(WeatherAccuracy.allCases) { Text($0.label).tag($0) }
                    }
                } header: {
                    SectionHeader("Weather while it's up")
                } footer: {
                    FooterText("The Board asks Apple Weather about once an hour, for a rounded point near home and never your address. All that is kept outside Inglenook's lock of where you live is that point, until you unlock. A larger distance rounds it more and gives away less about where you live, and the forecast may fit a little less well. A change counts from the next time the Board goes up.")
                }
                .lookRows()
            }

            Section {
                Text("The iPad itself stays unlocked while the Board is up, so its other apps are in reach. To keep people on the Board, use Guided Access: the Settings app, Accessibility.")
            } header: {
                SectionHeader("The rest of the iPad")
            }
            .lookRows()
        }
        .lookPage()
        .navigationTitle("Board as a screen")
    }

    private static func shows(_ level: BriefingLevel) -> String {
        switch level {
        case .off: "It shows only what Briefing allows outside the lock. "
        case .summary: "It shows the time and counts, such as 3 events today, with no titles or names. "
        case .details: "It shows the time, today and tomorrow for everyone, meals, chores and check-ins, and never an amount of money. "
        }
    }

    private static func time(_ minutes: Int) -> Date {
        Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date()) ?? Date()
    }

    private static func minutes(_ date: Date) -> Int {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }
}
#endif
