import Foundation
import Testing
@testable import InglenookCore

// What goes on with a choice in "What would you like a hand with?", who it goes on for, and what it never touches.

@Suite("What choosing something switches on")
struct AreaSupportsTests {
    /// Goes through the choices with these ticked, as the short set-up does.
    private func choosing(_ areas: [HelpArea], in vault: Vault = .fresh) -> Vault {
        var vault = vault
        vault.whatIUse.begin()
        for area in HelpArea.allCases { vault.whatIUse.tick(area, areas.contains(area)) }
        vault.confirmWhatIUse()
        return vault
    }

    /// Someone who had chosen these before choosing them switched anything on.
    private func older(_ areas: [HelpArea], support: ExtraSupport = ExtraSupport(asked: true)) throws -> Vault {
        let json = ["chosen": areas.map { $0.rawValue }]
        var vault = Vault.fresh
        vault.whatIUse = try JSONDecoder().decode(WhatIUse.self, from: JSONEncoder().encode(json))
        vault.extraSupport = support
        return vault
    }

    @Test("Looking after myself switches on Sit with me and Rough day, and Remembering things Break this down")
    func switchesOn() {
        #expect(choosing([.myself]).extraSupport.features == [.sitWithMe, .roughDay])
        #expect(choosing([.remembering]).extraSupport.features == [.breakDown])
        #expect(choosing([.myself, .remembering, .days]).extraSupport.features == [.sitWithMe, .roughDay, .breakDown])
        let others = HelpArea.allCases.filter { $0 != .myself && $0 != .remembering }
        #expect(choosing(others).extraSupport == .off)
    }

    @Test("It does so for someone who said Not now to extra help before, since they choose it now")
    func afterNotNow() {
        var vault = Vault.fresh
        vault.extraSupport = ExtraSupport(asked: true)
        #expect(choosing([.myself], in: vault).extraSupport.features == [.sitWithMe, .roughDay])
    }

    @Test("The line beside the choice says it first, and says nothing where nothing would change")
    func saidFirst() throws {
        let fresh = Vault.fresh
        for ticked in [false, true] {
            #expect(fresh.supportLine(for: .myself, isTicked: ticked) == "Choosing this switches on Sit with me and Rough day.")
            #expect(fresh.supportLine(for: .remembering, isTicked: ticked) == "Choosing this switches on Break this down.")
            #expect(fresh.supportLine(for: .meals, isTicked: ticked) == nil)
        }
        // Ticking alone does nothing until Continue.
        var ticking = fresh
        ticking.whatIUse.begin()
        ticking.whatIUse.tick(.myself, true)
        #expect(ticking.extraSupport == .off)
        // Whatever the line says is what Continue does.
        for area in HelpArea.allCases {
            let said = fresh.supports(switchedOnByChoosing: area)
            #expect(choosing([area]).extraSupport.features == Set(said))
            #expect((fresh.supportLine(for: area, isTicked: true) != nil) == !said.isEmpty)
        }
        #expect(try older([.myself]).supportLine(for: .myself, isTicked: true) == nil)
    }

    @Test("It switches on no source and no brain, and no server is allowed because of it")
    func nothingIsReadOrSent() {
        let chosen = choosing([.myself, .remembering])
        #expect(chosen.policy == Vault.fresh.policy)
        #expect(chosen.brain == Vault.fresh.brain && chosen.brainsInUse == Vault.fresh.brainsInUse)
        #expect(chosen.allowedServers == Vault.fresh.allowedServers && chosen.allowedServers.isEmpty)
        // What Inglenook may use is asked about on the next page.
        #expect(chosen.whatIUse.page(chosen.policy) == .connect && chosen.whatIUse.toAsk(chosen.policy) == [.reminders])
    }

    @Test("Leaving it out hides it, and switches nothing off")
    func leavingOut() {
        var vault = choosing([.myself, .days])
        vault.whatIUse.finish()
        #expect(vault.supportLine(for: .myself, isTicked: false)?.hasPrefix("Sit with me and Rough day stay on.") == true)
        let without = choosing([.days], in: vault)
        #expect(!without.whatIUse.uses(anyOf: HomePart.support.areas))
        #expect(without.extraSupport == vault.extraSupport)
        var said = vault
        said.whatIUse.remove(.myself)
        #expect(said.extraSupport == vault.extraSupport)
    }

    @Test("One switched off by hand stays off, and isn't offered, until the choice is made again")
    func switchedOffByHand() {
        var vault = choosing([.myself, .days])
        vault.whatIUse.finish()
        vault.extraSupport.features.remove(.sitWithMe)
        #expect(vault.supportsToOffer.isEmpty)
        // Going through the choices again with it still ticked changes nothing.
        #expect(choosing([.myself, .days, .meals], in: vault).extraSupport == vault.extraSupport)
        // Left out, then chosen again.
        var left = choosing([.days], in: vault)
        left.whatIUse.finish()
        #expect(choosing([.myself, .days], in: left).extraSupport.has(.sitWithMe))
    }

    @Test("Someone who had chosen it already keeps things as they were, and is offered its buttons once")
    func offeredOnce() throws {
        let before = try older([.myself, .remembering, .days])
        #expect(before.extraSupport.features.isEmpty)
        #expect(before.supportsToOffer == [.sitWithMe, .roughDay, .breakDown])
        // Opening the choices and going on with the same ticks isn't choosing it.
        var same = choosing([.myself, .remembering, .days], in: before)
        same.whatIUse.finish()
        #expect(same.extraSupport.features.isEmpty && same.supportsToOffer == before.supportsToOffer)

        var yes = before
        yes.answerSupportOffer(yes: true)
        #expect(yes.extraSupport.features == [.sitWithMe, .roughDay, .breakDown] && yes.supportsToOffer.isEmpty)

        var no = before
        no.answerSupportOffer(yes: false)
        #expect(no.extraSupport == before.extraSupport && no.supportsToOffer.isEmpty)
        // It is kept, so it isn't offered after a lock either.
        let back = try JSONDecoder().decode(WhatIUse.self, from: JSONEncoder().encode(no.whatIUse))
        #expect(back == no.whatIUse && back.hasSettledSupports(.myself))
        #expect(back.listings.contains("Switched on or offered with them: Sit with me, Rough day and Break this down"))
    }

    @Test("There is no offer where there is nothing to offer")
    func noOffer() throws {
        #expect(Vault.fresh.supportsToOffer.isEmpty)
        #expect(try older([.days, .meals]).supportsToOffer.isEmpty)
        let all = ExtraSupport(asked: true, features: ExtraSupport.recommended)
        #expect(try older([.myself, .remembering], support: all).supportsToOffer.isEmpty)
        #expect(try older([.myself], support: ExtraSupport(asked: true, features: [.roughDay])).supportsToOffer == [.sitWithMe])
        var chosen = choosing([.myself])
        #expect(chosen.supportsToOffer.isEmpty)
        chosen.whatIUse.finish()
        #expect(chosen.supportsToOffer.isEmpty)
    }

    @Test("Asked for in words, they go on too, and the answer says so")
    func inWords() {
        var vault = Vault.fresh
        // With nothing chosen everything is on show already, so there is nothing to add.
        let none = vault.addToWhatIUse([.myself])
        #expect(none.isEmpty && vault.extraSupport == .off && vault.whatIUse.chosen == nil)

        vault.whatIUse = WhatIUse([.days])
        let offer = HelpWords.offer(.myself, switchingOn: vault.supports(switchedOnByChoosing: .myself))
        #expect(offer == "Looking after yourself isn't on your Home. Adding it switches on Sit with me and Rough day too. Shall I add it?")
        let new = vault.addToWhatIUse([.myself, .meals])
        #expect(new == [.sitWithMe, .roughDay] && vault.whatIUse.chosen == [.days, .meals, .myself])
        #expect(vault.extraSupport.features == [.sitWithMe, .roughDay] && vault.supportsToOffer.isEmpty)
        #expect(HelpWords.added([.myself], switchingOn: new).contains("Sit with me and Rough day are on too."))
        #expect(HelpWords.added([.remembering], switchingOn: [.breakDown]).hasSuffix("Break this down is on too. What Home shows, under your face on Home, switches it off."))
        // Asked for again, it is there already.
        let again = vault.addToWhatIUse([.myself])
        #expect(again.isEmpty)
    }
}
