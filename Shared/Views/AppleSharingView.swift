import InglenookCore
import SwiftUI

/// What is ticked and whether the page was on show, in memory only. Going to Settings locks Inglenook, so the page opens
/// again on the way back, as the guide to Emails that matter does.
@MainActor
@Observable
final class AppleSharingDesk {
    static let shared = AppleSharingDesk()
    var done: Set<AppleSharing.Step.ID> = []
    @ObservationIgnored var isOpen = false
    @ObservationIgnored var tab: AppTab?
}

/// Settings, AI, What Apple may be sent: a list to work through in Apple's own Settings.
struct AppleSharingView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.ownTab) private var ownTab
    private var desk: AppleSharingDesk { .shared }

    private var steps: [AppleSharing.Step] {
        #if os(macOS)
        AppleSharing.steps(isMac: true)
        #else
        AppleSharing.steps(isMac: false)
        #endif
    }

    var body: some View {
        Form {
            Section { Text(AppleSharing.intro) }
                .lookRows()
            Section {
                ForEach(steps) { step in
                    Toggle(isOn: Binding(
                        get: { desk.done.contains(step.id) },
                        set: { on in if on { desk.done.insert(step.id) } else { desk.done.remove(step.id) } })) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(step.title)
                            Text(step.why).font(.footnote).foregroundStyle(Brand.inkMuted)
                        }
                    }
                    .accessibilityIdentifier("apple-sharing-\(step.id)")
                }
            } header: {
                SectionHeader("Tick each as you do it")
            } footer: {
                FooterText(AppleSharing.cannotSee)
            }
            .lookRows()
        }
        .lookPage()
        .pushedTitle(AppleSharing.title)
        .onAppear {
            desk.isOpen = true
            desk.tab = ownTab ?? model.selectedTab
        }
        .onDisappear { if model.state == .unlocked { desk.isOpen = false } }
    }
}
