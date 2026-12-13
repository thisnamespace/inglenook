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
}

/// Directions for an event with a place: one choice per way of travelling, each saying which app
/// opens. Nothing leaves Inglenook until it is tapped, and then only the place's name and position,
/// to the app named.
struct DirectionsMenu: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    let event: FamilyEvent

    var body: some View {
        let choices = model.directions(for: event)
        if !choices.isEmpty {
            Menu {
                ForEach(choices) { choice in
                    Button("\(choice.mode.byLabel), in \(choice.handOff.label)") { open(choice) }
                }
            } label: {
                Label("Directions", systemImage: "arrow.triangle.turn.up.right.diamond")
                    .font(.subheadline.weight(.semibold))
            }
            .menuStyle(.button)
            .buttonStyle(.borderless)
            .accessibilityLabel("Directions to \(event.title)")
            .accessibilityHint("Opens the journey in a maps app")
        }
    }

    /// The chosen app if it is installed, otherwise its website, or Apple Maps for walking and cycling.
    private func open(_ choice: JourneyChoice) {
        #if os(iOS)
        if choice.handOff != choice.fallback {
            let fallback = choice.fallback.url
            UIApplication.shared.open(choice.handOff.url, options: [.universalLinksOnly: true]) { opened in
                if !opened { UIApplication.shared.open(fallback) }
            }
            return
        }
        #endif
        openURL(choice.fallback.url)
    }
}

/// Settings, Travel: which app opens each journey, and how leave-by times are worked out.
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
            } header: {
                Text("Directions open in")
            } footer: {
                FooterText("Directions on an event opens the app you choose, with only the place's name and position, and only when you tap. If the app isn't on this device, its website opens, or Apple Maps for walking and cycling. Citymapper is offered for public transport only. Once it opens, that app's own privacy applies.")
            }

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
            } header: {
                Text("Travel times")
            } footer: {
                FooterText("For events with a place in the next day, Apple Maps works out how long the journey takes, and Inglenook shows when to leave on Today, the Board and the briefing. Apple gets the start and end of each journey, as it does when you use Apple Maps. Each lookup is listed in the Sent log, without the places. The times are kept only while Inglenook is open.")
            }

            if model.vault.policy.grant(for: .travel).access >= .read {
                if model.vault.policy.grant(for: .calendar).access < .read {
                    Section {
                        Text("Calendars are off in Connections, so there's nothing to time yet.")
                    }
                } else if let problem = model.travelProblem {
                    Section {
                        Label(problem, systemImage: "exclamationmark.circle")
                    }
                }
            }

            Section {
                if let home = travel.home {
                    ValueRow("Home", value: home.name)
                    Button(role: .destructive) {
                        Task { await model.deleteHome() }
                    } label: {
                        Text("Delete home").foregroundStyle(Brand.danger)
                    }
                } else {
                    TextField("Home address", text: $address)
                        #if os(iOS)
                        .textContentType(.fullStreetAddress)
                        #endif
                    Button("Save home") {
                        busy = true
                        Task {
                            await model.saveHome(address: address)
                            if model.vault.travel.home != nil { address = "" }
                            busy = false
                        }
                    }
                    .disabled(busy || address.trimmingCharacters(in: .whitespaces).isEmpty)
                    Button("Use where I am now") {
                        busy = true
                        Task {
                            await model.saveHomeHere()
                            busy = false
                        }
                    }
                    .disabled(busy)
                }
            } header: {
                Text("Home")
            } footer: {
                FooterText("Saved only if you choose, in Inglenook's encrypted vault, as the start of each journey. Saving an address asks Apple Maps where it is. Without home, journeys start from where you are while Inglenook is open, which iOS asks you about first.")
            }
        }
        .navigationTitle("Travel")
    }
}

/// A menu picker, which at the accessibility text sizes becomes its label on one row and a row
/// for each choice, where the label and a menu side by side would clip.
private struct StackedPicker<Choice: Hashable>: View {
    @Environment(\.dynamicTypeSize) private var typeSize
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
        if typeSize.isAccessibilitySize {
            // The label on its own row, then a row for each choice, so neither has to share the width.
            Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            picker.pickerStyle(.inline).labelsHidden()
        } else {
            picker
        }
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
