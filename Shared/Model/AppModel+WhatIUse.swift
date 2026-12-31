import Foundation
import InglenookCore

/// What this person has a hand with (`WhatIUse`): the short set-up's answers, saying it in words, and one offer when
/// something out of sight is asked about. It only ever changes what shows here. Plain code, with no brain (rule 12).
extension AppModel {
    /// Past the list of what Inglenook may use, whatever was ticked. Nothing on it is asked about again.
    func passConnections(_ list: [ConnectorID]) {
        update { $0.passConnections(list, refused: connecting.outcome?.notByChoice ?? []) }
    }

    /// The end of the short set-up, on a first run or later.
    func finishWhatIUse() {
        connecting.outcome = nil
        update {
            $0.whatIUse.finish()
            $0.app.setupHidden = true
        }
    }

    /// Puts things on Home. What they need to read is asked about under the answer, and never switched on by this. The
    /// buttons that go with them are, and the answer says so.
    func addToWhatIUse(_ areas: [HelpArea], in turn: Exchange.ID?) -> String {
        let before = vault.whatIUse
        var supports: [ExtraSupportFeature] = []
        update { supports = $0.addToWhatIUse(areas) }
        let added = HelpWords.added(areas, switchingOn: supports)
        // Only what nobody has answered about: a source left off before isn't asked about again.
        var use = vault.whatIUse
        use.askWhatIsNeeded(vault.policy)
        guard use != vault.whatIUse, before != vault.whatIUse else { return added }
        update { $0.whatIUse = use }
        helpTurn = turn.map { HelpTurn(turn: $0, opens: true) }
        return added + " There's something to switch on first. The button is on the screen."
    }

    // MARK: In the conversation

    /// "I'd like a hand with meals", "I don't use money" and "Change what I use", in the person's own words. False for
    /// anything else, which goes on as usual.
    func answerWhatIUse(_ asked: String, exchange id: Exchange.ID, spoken: Bool) -> Bool {
        guard let said = HelpWords.command(asked, using: vault.whatIUse) else { return false }
        let words: String
        switch said {
        case .choose:
            helpTurn = HelpTurn(turn: id, opens: true)
            words = HelpWords.choosing
        case .add(let areas):
            words = addToWhatIUse(areas, in: id)
        case .remove(let areas):
            update { vault in areas.forEach { vault.whatIUse.remove($0) } }
            words = HelpWords.removed(areas)
        }
        answer(id, reply: words, web: nil, plainly: true)
        if spoken || vault.readAnswersAloud { AnswerSpeaker.shared.speak(words, voice: vault.voice, plainly: true) }
        return true
    }

    /// After an answer about something that is out of sight: offers to put it on Home, once for each and never again.
    func offerToAdd(after id: Exchange.ID, asked: String, spoken: Bool) {
        // Something else may be offered already, such as a dinner, and a yes is for that. Said, this waits for another
        // time. On the screen it has buttons of its own.
        let isAsking = liveOffer?.after == id
        guard state == .unlocked, helpTurn?.turn != id, !(spoken && isAsking), let last = exchanges.last, last.id == id,
              let result = last.result, result.proposed.isEmpty, last.error == nil,
              let area = HelpWords.asked(about: asked, using: vault.whatIUse) else { return }
        var isFirst = false
        update { isFirst = $0.whatIUse.offers(area) }
        guard isFirst else { return }
        helpTurn = HelpTurn(turn: id, area: area)
        guard !isAsking else { return }
        offer(SpokenOffer(.addToHome), after: id) { model in
            model.helpTurn = nil
            return HelpWords.declined
        } accept: { model, _, _ in
            model.helpTurn = nil
            // What it needs, if anything, is offered under this answer.
            return .sayThen(model.addToWhatIUse([area], in: nil), { model, turn in
                if model.vault.whatIUse.isPartWay(model.vault.policy) { model.helpTurn = HelpTurn(turn: turn, opens: true) }
            })
        }
        guard spoken, AnswerSpeaker.shared.afterwards == nil else { return }
        AnswerSpeaker.shared.afterwards = { [weak self] in
            guard let self, self.state == .unlocked, self.liveOffer?.offer.kind == .addToHome, self.exchanges.last?.id == id,
                  !self.lastTurnAsks else { return nil }
            self.liveOffer?.wasAsked = true
            return (self.offerToAddWords(area), self.vault.voice)
        }
    }

    func offerToAddWords(_ area: HelpArea) -> String { HelpWords.offer(area, switchingOn: vault.supports(switchedOnByChoosing: area)) }

    /// The two buttons under the offer.
    func answerOfferToAdd(_ area: HelpArea, yes: Bool) {
        guard let turn = helpTurn?.turn else { return }
        helpTurn = nil
        if liveOffer?.offer.kind == .addToHome { liveOffer = nil }
        guard yes else { return }
        let words = addToWhatIUse([area], in: turn)
        helpTurn = HelpTurn(turn: turn, note: words, opens: helpTurn?.opens ?? false)
    }
}

/// What goes under a turn about what this person uses. In memory only.
struct HelpTurn: Equatable {
    let turn: AppModel.Exchange.ID
    /// Something out of sight, offered.
    var area: HelpArea?
    /// What came of a tap on it.
    var note: String?
    /// The way to the choices, or to what one of them needs.
    var opens = false
}

#if DEBUG
/// How a test starts. What is used is settled, so no flow meets the one offer it wasn't written for.
/// "-InglenookOfferUse" leaves it to be offered, and "-InglenookSeedUse days,meals" has those chosen.
enum WhatIUseSeed {
    static func start() -> WhatIUse {
        let arguments = ProcessInfo.processInfo.arguments
        if let flag = arguments.firstIndex(of: "-InglenookSeedUse"), flag + 1 < arguments.count {
            return WhatIUse(Set(arguments[flag + 1].split(separator: ",").compactMap { HelpArea(rawValue: String($0)) }))
        }
        var use = WhatIUse()
        // "-InglenookSetUpAt connect" is a first run on its second page, and "done" its last with nothing switched on.
        if let flag = arguments.firstIndex(of: "-InglenookSetUpAt"), flag + 1 < arguments.count {
            use.begin()
            use.tick(.days, true)
            use.tick(.remembering, true)
            use.confirm()
            if arguments[flag + 1] == "done" { use.answered(list: ConnectionRun.offered) }
            return use
        }
        if !arguments.contains("-InglenookOfferUse") { use.skip() }
        return use
    }

    /// "-InglenookOfferSupports" is someone who chose "Looking after myself" and "Remembering things" before choosing them
    /// switched anything on, so home offers the buttons once.
    static func beforeSupports(_ vault: Vault) -> Vault {
        guard ProcessInfo.processInfo.arguments.contains("-InglenookOfferSupports"),
              let use = try? JSONDecoder().decode(WhatIUse.self, from: Data(#"{"chosen":["myself","remembering"],"settled":true}"#.utf8)) else { return vault }
        var older = vault
        older.whatIUse = use
        older.extraSupport = ExtraSupport(asked: true)
        return older
    }
}
#endif
