import InglenookCore
import SwiftUI
#if os(iOS)
import UIKit
#endif

/// One way of travelling to an event: the app chosen in Settings, Travel, and what opens instead
/// when that app isn't installed.
struct JourneyChoice: Identifiable {
    let mode: TravelMode
    let handOff: JourneyHandOff
    let fallback: JourneyHandOff
    var id: TravelMode { mode }

    /// The chosen app if it is installed, otherwise its website, or Apple Maps for walking and cycling.
    @MainActor
    func open(_ openURL: OpenURLAction) {
        #if os(iOS)
        if handOff != fallback {
            let website = fallback.url
            UIApplication.shared.open(handOff.url, options: [.universalLinksOnly: true]) { opened in
                if !opened { UIApplication.shared.open(website) }
            }
            return
        }
        #endif
        openURL(fallback.url)
    }
}

/// Directions for an event with a place: one choice per way of travelling, each saying which app
/// opens. Nothing leaves Inglenook until it is tapped, and then only the place's name and position, and
/// for Citymapper the time to be there, to the app named.
struct DirectionsMenu: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    let event: FamilyEvent
    /// True where the menu is a list row of its own, as on the opened event: the whole row takes
    /// the tap, not only the word and its symbol.
    var fillsRow = false

    var body: some View {
        let choices = model.directions(for: event)
        if !choices.isEmpty {
            Menu {
                ForEach(choices) { choice in
                    Button("\(choice.mode.byLabel), in \(choice.handOff.label)") { choice.open(openURL) }
                }
            } label: {
                Label("Directions", systemImage: "arrow.triangle.turn.up.right.diamond")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: fillsRow ? .infinity : nil, alignment: .leading)
                    .contentShape(.rect)
            }
            .menuStyle(.button)
            .buttonStyle(.borderless)
            .accessibilityLabel("Directions to \(event.title)")
            .accessibilityHint("Opens the journey in a maps app")
        }
    }
}

/// You, Home, work and travel: which app opens each journey, how leave-by times are worked out, and where home is.
struct TravelSettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var address = ""
    @State private var busy = false

    var body: some View {
        let travel = model.vault.travel
        Form {
            Section {
                ForEach(HandOffRoute.allCases, id: \.self) { route in
                    StackedPicker(route.label, selection: Binding(
                        get: { travel.apps.app(for: route) },
                        set: { app in Task { await model.updateTravel { $0.apps.set(app, for: route) } } }),
                                  choices: route.choices, name: \.name)
                }
                HowThisWorksLink("What the app gets", paragraphs: [
                    "Directions on an event opens the app you choose, with only the place's name and position, and only when you tap. Citymapper gets the time to be there too, since its links take one.",
                    "If the app isn't on this device, its website opens, or Apple Maps for walking and cycling.",
                    "Citymapper is offered for public transport only.",
                    "Once it opens, that app's own privacy applies."
                ])
            } header: {
                SectionHeader("Directions open in")
            } footer: {
                FooterText("The app you choose gets only the place's name and position, and Citymapper the time to be there, and only when you tap.")
            }
            .lookRows()

            Section {
                NavigationLink { WaysView() } label: { ValueRow("How we get there", value: WaysView.count(model.vault.ways.ways.count)) }
            } footer: {
                FooterText("Say once how you get somewhere, such as work, and Inglenook can say when there's a problem on the way.")
            }
            .lookRows()

            Section {
                Toggle("Leave-by times", isOn: Binding(
                    get: { model.vault.policy.grant(for: .travel).access >= .read },
                    set: { on in Task { await model.setTravelTimes(on: on) } }))
                if model.vault.policy.grant(for: .travel).access >= .read {
                    StackedPicker("Usually travel by", selection: Binding(
                        get: { travel.usualMode },
                        set: { mode in Task { await model.updateTravel { $0.usualMode = mode } } }),
                                  choices: TravelMode.allCases, name: \.label)
                    StackedPicker("Start from", selection: Binding(
                        get: { travel.start },
                        set: { start in Task { await model.updateTravel { $0.start = start } } }),
                                  choices: TravelStart.allCases, name: \.label)
                    Stepper(value: Binding(
                        get: { travel.marginMinutes },
                        set: { minutes in Task { await model.updateTravel { $0.marginMinutes = minutes } } }),
                            in: TravelSettings.marginRange, step: 5) {
                        Text(travel.marginMinutes == 0 ? "No time to spare" : "\(travel.marginMinutes) minutes to spare")
                    }
                }
                HowThisWorksLink("What Apple Maps gets", paragraphs: [
                    "For events with a place in the next day, Apple Maps works out how long the journey takes, and Inglenook shows when to leave on the event, in Calendar and in the briefing.",
                    "Apple gets the start and end of each journey, as it does when you use Apple Maps.",
                    "Each lookup is listed in the Sent log, without the places.",
                    "The times are kept only while Inglenook is open."
                ])
            } header: {
                SectionHeader("Travel times")
            } footer: {
                FooterText("Apple Maps works out each journey, so Apple gets its start and end. Each lookup is listed in the Sent log.")
            }
            .lookRows()

            if model.vault.policy.grant(for: .travel).access >= .read {
                if model.vault.policy.grant(for: .calendar).access < .read {
                    Section {
                        NoticeRow("Calendars are off in Settings, Connections, so there's nothing to time yet.")
                        SourceSettingsLink(id: .calendar) { Text("Open Calendars") }
                    }
                    .lookRows()
                } else if let problem = model.travelProblem {
                    Section {
                        NoticeRow(problem, kind: .problem)
                    }
                    .lookRows()
                }
            }

            Section {
                if let home = travel.home {
                    ValueRow("Home", value: home.name)
                    Button("Delete home", role: .destructive) {
                        Task { await model.deleteHome() }
                    }
                } else {
                    AddRow("Home address", text: $address, addLabel: "Save home", add: saveHome)
                        #if os(iOS)
                        .textContentType(.fullStreetAddress)
                        #endif
                        .disabled(busy)
                    Button("Use where I am now") {
                        busy = true
                        Task {
                            await model.saveHomeHere()
                            busy = false
                        }
                    }
                    .disabled(busy)
                }
                HowThisWorksLink("How home is used", paragraphs: [
                    "Saved only if you choose, in Inglenook's encrypted vault, as the start of each journey.",
                    "Saving an address asks Apple Maps where it is.",
                    "Without home, journeys start from where you are while Inglenook is open, which iOS asks you about first."
                ])
            } header: {
                SectionHeader("Home")
            } footer: {
                FooterText("Saved only if you choose, in Inglenook's encrypted vault. Saving an address asks Apple Maps where it is.")
            }
            .lookRows()
        }
        .pushedTitle("Home, work and travel")
        .lookPage()
    }

    private func saveHome() {
        guard !busy, !address.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        busy = true
        Task {
            await model.saveHome(address: address)
            if model.vault.travel.home != nil { address = "" }
            busy = false
        }
    }
}

/// A picker whose choices open on their own screen on iPhone and iPad, where a menu beside its
/// label would clip at the accessibility text sizes.
private struct StackedPicker<Choice: Hashable>: View {
    let title: String
    @Binding var selection: Choice
    let choices: [Choice]
    let name: KeyPath<Choice, String>

    init(_ title: String, selection: Binding<Choice>, choices: [Choice], name: KeyPath<Choice, String>) {
        self.title = title
        _selection = selection
        self.choices = choices
        self.name = name
    }

    var body: some View {
        #if os(iOS)
        // One layout at every size: the choices open on their own screen, and the row stacks its
        // label over the choice at the larger sizes. Switching to a different layout at the
        // accessibility sizes cut the label off while the text size changed (the iPad audit's
        // clipped-text check, 13 Dec 2026).
        picker.pickerStyle(.navigationLink)
        #else
        picker
        #endif
    }

    private var picker: some View {
        Picker(title, selection: $selection) {
            ForEach(choices, id: \.self) { Text($0[keyPath: name]).tag($0) }
        }
    }
}
