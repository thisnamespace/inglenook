import InglenookCore
import SwiftUI

/// Today's line when the last change couldn't be saved. What is only in memory goes when Inglenook
/// locks, so the person is told while they can still do something about it.
struct SaveProblemSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let problem = model.saveProblem {
            Section {
                Label {
                    Text(problem)
                } icon: {
                    Image(systemName: "exclamationmark.triangle").foregroundStyle(Brand.ember)
                }
                Button("Try saving again") { model.retrySave() }
            }
        }
    }
}

/// The first-run list on Today: what to switch on first, each with a tick once it is. Each step
/// opens that source's own screen, which says what it reads, writes and sends before anything is
/// switched on. It stays until the person puts it away. The promise itself is in `WelcomeSheet`.
struct SetupSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if !model.vault.app.setupHidden {
            Section {
                ForEach(SetupStep.allCases) { step in
                    let done = step.isDone(in: model.vault)
                    NavigationLink {
                        destination(step)
                    } label: {
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(done ? AnyShapeStyle(.tint) : AnyShapeStyle(Brand.inkMuted))
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(step.title): \(step.status(in: model.vault))")
                                Text(step.line).font(.footnote).foregroundStyle(Brand.inkMuted)
                            }
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityValue(done ? "Done" : "To do")
                    }
                }
                Button("Put this list away") {
                    model.update { $0.app.setupHidden = true }
                }
            } header: {
                Text("Start here")
            } footer: {
                FooterText("Everything is off until you switch it on. You can change each of these later in Settings.")
            }
        }
    }

    @ViewBuilder
    private func destination(_ step: SetupStep) -> some View {
        switch step {
        case .calendars: ConnectorView(manifest: ConnectorManifest.manifest(for: .calendar))
        case .reminders: ConnectorView(manifest: ConnectorManifest.manifest(for: .reminders))
        case .briefing: BriefingSettingsView()
        case .brain: BrainSettingsView()
        }
    }
}

/// The welcome that opens over Today once, on the first run: the mark, the name and the promise
/// in three lines, then one button. Onboarding is one of the places the arch appears
/// (docs/design/brand.md). What to switch on first is the list on Today behind it.
struct WelcomeSheet: View {
    @Environment(\.dismiss) private var dismiss

    private static let symbols = ["lock.shield", "switch.2", "hand.tap"]
    @ScaledMetric(relativeTo: .title2) private var iconWidth: CGFloat = 32

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                StillMark()
                    .padding(.top, 32)
                VStack(spacing: 8) {
                    Text("Welcome to Inglenook")
                        .font(.system(.largeTitle, design: .serif, weight: .semibold))
                        .multilineTextAlignment(.center)
                    Text("Your family's week, kept on your own devices.")
                        .foregroundStyle(Brand.inkMuted)
                        .multilineTextAlignment(.center)
                }
                VStack(alignment: .leading, spacing: 20) {
                    ForEach(Array(SetupStep.promise.enumerated()), id: \.offset) { index, line in
                        Label {
                            Text(line)
                        } icon: {
                            Image(systemName: Self.symbols[index % Self.symbols.count])
                                .font(.title2)
                                .foregroundStyle(.tint)
                                // One width for all three, so the lines start at the same place.
                                .frame(width: iconWidth)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .frame(maxWidth: 480, alignment: .leading)
            }
            .padding(.horizontal, 32)
            .frame(maxWidth: .infinity)
        }
        .safeAreaInset(edge: .bottom) {
            Button {
                dismiss()
            } label: {
                Text("Get started").frame(maxWidth: 440)
            }
            // Solid, not glass: the promise scrolls behind this bar at the largest text sizes, and
            // a label on glass over text fails the contrast audit.
            .buttonStyle(.borderedProminent)
            .buttonBorderShape(.capsule)
            .foregroundStyle(Brand.onTile)
            .controlSize(.large)
            .padding(.horizontal, 32)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .background(.bar)
        }
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 560)
        #endif
    }
}

/// A link under a question in Ask to the screen of Inglenook's own that does what it asks for.
/// Plain code picks it from the question's words, so it shows whichever brain answers.
struct AskShortcutRow: View {
    @Environment(AppModel.self) private var model
    let question: String

    var body: some View {
        if let shortcut = AskShortcut.match(question), shortcut.isAvailable(policy: model.vault.policy) {
            NavigationLink(shortcut.title) {
                switch shortcut {
                case .cleanUpPhotos: PhotoCleanupView()
                case .findPhotos: PhotoFindView()
                case .tidy: TidyView()
                }
            }
        }
    }
}
