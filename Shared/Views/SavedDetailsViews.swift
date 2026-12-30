import InglenookCore
import SwiftUI

// What "Add details to Inglenook" handed over (`SavedDetails`): a line on Home, a way in from Capture, and what the
// emails guide says about asking Siri.

/// On Home, straight under the date, while something handed over is waiting: how many, and never what.
struct SavedDetailsSection: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeDoor.self) private var door

    var body: some View {
        let waiting = model.savedDetails.waiting
        if waiting > 0 {
            Section {
                Button {
                    model.openSavedDetails()
                    door.sheet = .capture
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(waiting == 1 ? "1 thing to look over" : "\(waiting) things to look over").foregroundStyle(Color.primary)
                        Text("From Siri or a shortcut").font(.footnote).foregroundStyle(Brand.inkMuted)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("home-saved-details")
                .accessibilityHint("Opens them, to add or skip each one")
            }
            .lookRows()
        }
    }
}

/// On the Capture sheet, while some are still sealed.
struct SavedDetailsWaitingSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let waiting = model.savedDetails.waiting
        if waiting > 0 {
            Section {
                Button(waiting == 1 ? "Look over 1 thing from Siri" : "Look over \(waiting) things from Siri") { model.openSavedDetails() }
            } footer: {
                FooterText("Handed over by Siri or a shortcut, and still sealed.")
            }
            .lookRows()
        }
    }
}

/// In the emails guide: what to say, and what works on which iOS.
struct AskSiriSection: View {
    var body: some View {
        Section {
            Text(AskSiriGuide.line(siriCanFill: SiriTool.isInThisBuild)).fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("emails-ask-siri")
            HowThisWorksLink("What works on which iOS", paragraphs: AskSiriGuide.facts(siriCanFill: SiriTool.isInThisBuild))
        } header: {
            SectionHeader("Ask Siri")
        } footer: {
            FooterText("Siri reads the details back first. They wait here for you to add.")
        }
        .lookRows()
    }
}
