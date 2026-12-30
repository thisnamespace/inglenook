import InglenookCore
import SwiftUI

/// Settings, Connections, Capture: what the Save for Inglenook action may keep, and for how long. A
/// setting can only make it less.
struct QuietInboxSection: View {
    @Environment(AppModel.self) private var model
    @State private var limits = QuietInbox.Limits.standard

    var body: some View {
        Section {
            Picker("Keep at most", selection: $limits.maxItems) {
                ForEach(QuietInbox.Limits.itemChoices, id: \.self) { Text("\($0) things").tag($0) }
            }
            .tint(Brand.inkMuted)
            Picker("Delete unread after", selection: $limits.days) {
                ForEach(QuietInbox.Limits.dayChoices, id: \.self) { Text($0 == 1 ? "1 day" : "\($0) days").tag($0) }
            }
            .tint(Brand.inkMuted)
            EmailsThatMatterLink()
            HowThisWorksLink("Save without opening the app", paragraphs: Self.steps)
        } header: {
            SectionHeader("Save for Inglenook")
        } footer: {
            FooterText("For a shortcut that runs by itself. What it saves is sealed so only Inglenook can open it, and read once you unlock. Once a day at most, a notification says how many are waiting and nothing else.")
        }
        .onAppear { limits = model.quietInbox?.limits() ?? .standard }
        .onChange(of: limits) { old, new in
            // As it appears, the saved choice isn't a change.
            if new != model.quietInbox?.limits() { model.setQuietLimits(new) }
        }
        .lookRows()
    }

    private static let steps = [
        "1. In Shortcuts, open Automation and make a new one, such as when a message comes from the school.",
        "2. Add the action Save for Inglenook, and give it the message or the text to keep.",
        "3. Choose Run Immediately, so it doesn't ask each time.",
        "Inglenook reads what's waiting when you next open it, and offers any dates it finds. A security code or a sign-in message is never kept. When it is full, the next ones are missed, and Capture says how many."
    ]
}
