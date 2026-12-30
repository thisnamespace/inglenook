import Foundation

/// The names of the changes a brain may suggest at home. Each takes words and nothing else.
public enum HomeTools {
    public static let control = "home.control"
    public static let secure = "home.secure"
    public static let automate = "home.automate"
    public static let all: Set<String> = [control, secure, automate]
}

extension ProposedAction {
    public var isForHome: Bool { HomeTools.all.contains(tool) }

    /// The kind of change its words really are, so that "unlock the front door" sent as an everyday change is
    /// held to a lock's rules. Whoever proposed it, and whatever they called it.
    public func filedForHome(_ reading: HomeSpeech.Reading) -> ProposedAction {
        guard isForHome else { return self }
        var action = self
        switch reading {
        case .commands: action.tool = HomeTools.control
        case .secure: action.tool = HomeTools.secure
        case .automation: action.tool = HomeTools.automate
        case .none, .say: break
        }
        return action
    }
}

extension HomeSpeech.Reading {
    /// What a card says, with the exact thing's name. Nil when there is nothing to put on one.
    public func card(in home: HomeThings) -> String? {
        switch self {
        case .commands(let commands): HomeCommands.sentence(commands, in: home)
        case .secure(let command): command.words + ". It asks for Face ID."
        case .automation(let automation): "New automation. " + automation.sentence(in: home)
        case .none, .say: nil
        }
    }

    /// Whether it may go without a card when the person said or typed it themselves. Only the everyday things.
    public var goesStraightAway: Bool { if case .commands = self { true } else { false } }
}

extension ToolDescriptor {
    /// The actions this build has. Those for the home are left out while it hides them.
    public static var offered: [ToolDescriptor] { HomeLink.isShown ? all : all.filter { !HomeTools.all.contains($0.id) } }
}
