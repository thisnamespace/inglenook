#if DEBUG
import InglenookCore
import SwiftUI

// Two launch arguments for looking at the screens whose words follow the state, without tapping
// to them. Test mode only, in its throwaway vault (rule 7); neither is in a release build.
extension AppModel {
    /// "-InglenookSeedCloudBrain": Claude as the brain, calendars at Read and write with a cloud
    /// brain allowed titles and times and Add an event at Allow and tell me, Memory shown in full,
    /// and one change on the Done without asking list. No key is set, so nothing can be sent.
    static func seededWithCloudBrain(_ fresh: Vault) -> Vault {
        var vault = fresh
        vault.brain = BrainSettings(kind: .claude)
        vault.policy.set(Grant(access: .readWrite, cloudVisibility: .summary,
                               approvals: ["calendar.create": .allowAndTell], cloudMayAct: true), for: .calendar)
        vault.policy.set(Grant(access: .readWrite, cloudVisibility: .summary), for: .reminders)
        vault.policy.set(Grant(access: .readWrite, cloudVisibility: .full), for: .memory)
        vault.record(ActionRecord(tool: "calendar.create", by: BrainKind.claude.name))
        return vault
    }

    /// "-InglenookOpenSetting calendar" opens Settings on that screen: a source by its id
    /// (calendar, reminders, memory), "briefing" or "doneWithoutAsking". Use with
    /// "-InglenookOpenTab Settings".
    static var settingForTest: String? {
        let arguments = ProcessInfo.processInfo.arguments
        guard arguments.contains("-InglenookUITestMode"), let flag = arguments.firstIndex(of: "-InglenookOpenSetting"),
              flag + 1 < arguments.count else { return nil }
        return arguments[flag + 1]
    }
}

private struct OpensSettingForTest: ViewModifier {
    @State private var open = AppModel.settingForTest != nil

    func body(content: Content) -> some View {
        content.navigationDestination(isPresented: $open) {
            switch AppModel.settingForTest {
            case "briefing": BriefingSettingsView()
            case "doneWithoutAsking": ActionLogView()
            case let name?:
                if let id = ConnectorID(rawValue: name) { ConnectorView(manifest: .manifest(for: id)) }
            case nil: EmptyView()
            }
        }
    }
}

extension View {
    /// On the Settings list: opens the screen "-InglenookOpenSetting" names, in test mode.
    func opensSettingForTest() -> some View { modifier(OpensSettingForTest()) }
}
#endif
