import Foundation

/// Several drafts from one request, such as a week of dinners, may be added with one tap when each
/// is on screen and each only adds to the family's own lists. The tap is the user's, and each is
/// still checked by `ActionValidator` as it is added (rule 4). A delete, a change to something
/// already there, or anything that leaves the device is always tapped by itself.
public enum AddTogether {
    static let tools: Set<String> = [
        BuildTools.chore, BuildTools.bill, MealProposal.planTool, MealProposal.recipeTool, "reminders.create"
    ]

    public static func allows(_ actions: [ProposedAction]) -> Bool {
        actions.count > 1 && actions.allSatisfy { action in
            tools.contains(action.tool) && ToolDescriptor.descriptor(action.tool)?.leavesDeviceTo == nil
        }
    }

    /// "Add all 7"
    public static func title(_ count: Int) -> String { "Add all \(count)" }
}
