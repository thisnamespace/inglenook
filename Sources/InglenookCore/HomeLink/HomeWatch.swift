import Foundation

/// A lock still turning, a garage door still closing or an alarm counting down when the home had to answer
/// (30 Dec 2026). The home is asked how it is again, a few times, so what is said is how it ended. It only ever asks:
/// the change itself never goes again without another tap and Face ID.
public struct HomeWatch: Sendable, Hashable {
    /// Seconds before each look.
    public static let wait: TimeInterval = 20
    /// Enough for a slow door or an alarm's minute.
    static let mostLooks = 3

    public let command: HomeSecureCommand
    private var looks = 0

    init(_ command: HomeSecureCommand) { self.command = command }

    private var verb: String { command.act.kind == .alarm ? "changing" : "moving" }

    /// Said while it is being looked at again.
    public var words: String { "\(command.name) is still \(verb), checking again." }

    /// Said when the screen closed first, so nothing goes on looking.
    public var stoppedWords: String { "\(command.name) was still \(verb) when Inglenook stopped checking. Look at it yourself." }

    /// Takes in how things are now, or nil when the home couldn't be asked. Gives how it ended, or nil to look again.
    public mutating func look(_ home: HomeThings?) -> HomeOutcome? {
        looks += 1
        let thing = home?.thing(command.thing)
        if let thing, command.isDone(thing) { return HomeOutcome(message: command.doneWords, failed: false) }
        guard looks >= Self.mostLooks else { return nil }
        return HomeOutcome(message: lastWords(thing), failed: true)
    }

    private func lastWords(_ thing: HomeThing?) -> String {
        let name = command.name
        guard let thing else { return "Your home couldn't say how \(name) is now. Check it before you try again." }
        guard thing.isReachable else { return "\(name) isn't answering. Check it before you try again." }
        guard thing.isKnown else { return "\(name) is still \(verb), or your home can't tell how it is. Check it before you try again." }
        return "Your home still says \(name) is \(thing.stateWords.lowercased()). Check it before you try again."
    }
}

extension HomeSecureCommand {
    /// Whether the home says it is now as was asked. A state it leaves out is never taken for a yes.
    func isDone(_ thing: HomeThing) -> Bool {
        guard thing.id == self.thing, thing.isReachable else { return false }
        switch act {
        case .lock, .close: return thing.state.secure == true
        case .unlock, .open: return thing.state.secure == false
        case .armHome: return thing.state.mode == "home"
        case .armAway: return thing.state.mode == "away"
        case .disarm: return thing.state.mode == "off"
        }
    }
}

extension HomeThing {
    /// False for a lock, a garage door or an alarm whose state the home left out, as it does for an alarm that is
    /// counting down or sounding.
    var isKnown: Bool {
        switch kind {
        case .lock, .garage: state.secure != nil
        case .alarm: ["off", "home", "away"].contains(state.mode)
        case .light, .music, .heating, .blind, .scene: true
        }
    }

    /// The changes to offer for a lock, a garage door or the alarm, of those it can do. An alarm that isn't plainly off
    /// can always be turned off, so one that is counting down or sounding can be.
    public var secureActs: [HomeSecureAct] {
        let acts: [HomeSecureAct] = switch kind {
        case .lock: state.secure == true ? [.unlock] : [.lock]
        case .garage: state.secure == true ? [.open] : [.close]
        case .alarm: state.mode == "off" ? [.armHome, .armAway] : [.disarm]
        case .light, .music, .heating, .blind, .scene: []
        }
        return acts.filter { can.contains($0.rawValue) }
    }
}
