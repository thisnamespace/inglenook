import Foundation
import InglenookCore

/// What this person has a hand with (`WhatIUse`): the short set-up's answers, saying it in words, and one offer when
/// something out of sight is asked about. It only ever changes what shows here. Plain code, with no brain (rule 12).
extension AppModel {
    /// The choices count from here. The few buttons that belong to one of them go on with it, if nobody has said yet
    /// whether they want them.
    func confirmWhatIUse() async {
        let mark = openMark
        update { $0.whatIUse.confirm() }
        guard !extraSupport.asked, let chosen = vault.whatIUse.chosen else { return }
        for feature in HelpArea.allCases.filter({ chosen.contains($0) }).flatMap(\.supports) {
            await setExtraSupport(feature, on: true)
            guard stillOpen(mark) else { return }
        }
    }

    /// The end of the short set-up, on a first run or later.
    func finishWhatIUse() {
        update {
            $0.whatIUse.finish()
            $0.app.setupHidden = true
        }
    }

    /// Puts things on Home. What they need to read is asked about under the answer, and never switched on by this.
    func addToWhatIUse(_ areas: [HelpArea], in turn: Exchange.ID?) -> String {
        let use = vault.whatIUse
        update { vault in areas.forEach { vault.whatIUse.add($0) } }
        let needed = Set(areas.flatMap(\.needs)).contains { vault.policy.grant(for: $0).access == .off }
        guard needed, use != vault.whatIUse else { return HelpWords.added(areas) }
        update { $0.whatIUse.askWhatIsNeeded() }
        helpTurn = turn.map { HelpTurn(turn: $0, opens: true) }
        return HelpWords.added(areas) + " There's something to say yes to first. The button is on the screen."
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
            return (HelpWords.offer(area), self.vault.voice)
        }
    }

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
        if !arguments.contains("-InglenookOfferUse") { use.skip() }
        return use
    }
}
#endif
