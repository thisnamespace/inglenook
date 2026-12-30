import InglenookCore
import SwiftUI

/// Settings, Screens, Apple Watch: only on an iPhone, which is all a watch pairs with.
struct WatchSettingsRow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if AppModel.offersWatch {
            NavigationLink {
                WatchSettingsView()
            } label: {
                SettingsRow("Apple Watch", value: model.vault.watchOn ? "On" : "Off", systemImage: "applewatch", tint: Brand.brass)
            }
        }
    }
}

/// The switch for the person's own watch, and what shows there. Off to start with.
struct WatchSettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let isOn = model.vault.watchOn
        let level = model.vault.lockScreenSettings.level
        Form {
            Section {
                Toggle("Show Inglenook on my watch", isOn: Binding(
                    get: { isOn },
                    set: { on in Task { await model.setWatch(on: on) } }))
                if isOn, let problem = Self.problem(isUITest: model.isUITest) { NoticeRow(problem) }
            } footer: {
                FooterText("Off until you switch it on. It goes from this iPhone straight to your own watch, by Apple's link between the two, and nowhere else. Each day is a line in the Sent log.")
            }
            .lookRows()

            Section {
                if model.vault.policy.grant(for: .calendar).access < .read {
                    Text("Calendars are off in Settings, Connections, so there's nothing to show yet.")
                    SourceSettingsLink(id: .calendar) { Text("Open Calendars") }
                } else {
                    Text(WatchRules.shows(level))
                    NavigationLink {
                        BriefingSettingsView()
                    } label: {
                        SettingsRow("Notifications", value: level.label, systemImage: "sun.horizon", tint: .accentColor)
                    }
                }
            } header: {
                SectionHeader("What shows there")
            } footer: {
                FooterText("The same as the widget, at the level you chose in Notifications. The watch keeps today and tomorrow at most, and can't open anything else in Inglenook.")
            }
            .lookRows()

            if isOn {
                Section {
                    Toggle("Shopping list", isOn: Binding(
                        get: { model.vault.app.watch.shopping },
                        set: { on in model.setWatchChoices { $0.shopping = on } }))
                    .disabled(level != .details)
                    Toggle("Say answers aloud", isOn: Binding(
                        get: { model.vault.app.watch.speaks },
                        set: { on in model.setWatchChoices { $0.speaks = on } }))
                    .disabled(level != .details)
                } header: {
                    SectionHeader("If you want it")
                } footer: {
                    FooterText(level == .details
                               ? "What you tick off on the watch comes off the list when you next open Inglenook here."
                               : "Both need Notifications at Titles, times and names.")
                }
                .lookRows()
            }

            Section {
                Text("Ask what's on or what's left to do and the watch answers, at Titles, times and names, while this iPhone is unlocked. Anything else you ask waits here for you.")
                Text("Save a note there and it is sealed for Capture, which has to be on.")
            } header: {
                SectionHeader("Talking to it")
            } footer: {
                FooterText("The watch's own dictation turns what you say into words, as in any app on it. Inglenook gets only the words, and only while this iPhone is near.")
            }
            .lookRows()

            Section {
                ForEach(WatchRules.never, id: \.self) { Text($0) }
            } header: {
                SectionHeader("What never goes there")
            }
            .lookRows()
        }
        .navigationTitle("Apple Watch")
        .lookPage()
    }

    /// What stands in the way, if anything.
    private static func problem(isUITest: Bool) -> String? {
        #if os(iOS)
        let link = WatchLink.shared
        guard !isUITest, link.isOpen else { return nil }
        if !link.isPaired { return "There's no Apple Watch paired with this iPhone." }
        return link.isInstalled ? nil : "Inglenook isn't on your watch yet. Add it in the Watch app on this iPhone."
        #else
        return nil
        #endif
    }
}
