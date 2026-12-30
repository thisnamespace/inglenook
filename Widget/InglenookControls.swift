import AppIntents
import SwiftUI
import WidgetKit

// Four buttons for Control Centre, the Lock Screen and the Action button (22 Dec 2026). Each opens Inglenook, which asks for
// Face ID before it shows anything. They look the same whatever is in Inglenook, so there is nothing about the family to hide.
//
// A kind never changes, or a control already in someone's Control Centre would go blank.

struct TalkControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "InglenookTalkControl") {
            ControlWidgetButton(action: OpenAtPlaceIntent(.talk)) {
                Label("Talk to Inglenook", systemImage: "waveform")
                    .controlWidgetActionHint("Talk to Inglenook")
            }
        }
        .displayName("Talk to Inglenook")
        .description("Opens Inglenook and starts listening, once it knows it's you.")
    }
}

struct CaptureControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "InglenookCaptureControl") {
            ControlWidgetButton(action: OpenAtPlaceIntent(.capture)) {
                Label("Capture", systemImage: "text.viewfinder")
                    .controlWidgetActionHint("Capture in Inglenook")
            }
        }
        .displayName("Inglenook Capture")
        .description("Opens Inglenook to read the dates in a letter or a picture.")
    }
}

struct WhatsNextControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "InglenookNextControl") {
            ControlWidgetButton(action: OpenAtPlaceIntent(.next)) {
                Label("What's next", systemImage: "clock")
                    .controlWidgetActionHint("See what's next in Inglenook")
            }
        }
        .displayName("Inglenook: What's next")
        .description("Opens Inglenook on what is on now and what comes after.")
    }
}

struct WhatToEatControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "InglenookEatControl") {
            ControlWidgetButton(action: OpenAtPlaceIntent(.eat)) {
                Label("What shall we eat?", systemImage: "fork.knife")
                    .controlWidgetActionHint("Choose dinner in Inglenook")
            }
        }
        .displayName("Inglenook: What to eat")
        .description("Opens Inglenook with a few dinners to choose from.")
    }
}
