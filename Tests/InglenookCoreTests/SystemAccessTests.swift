import Foundation
import Testing
@testable import InglenookCore

@Suite("What iOS allows")
struct SystemAccessTests {
    @Test("A no that lasts only a moment after a launch is never said")
    func aMoment() {
        var access = SystemAccess()
        access.look(isOn: true, isAllowed: false, at: 100)
        #expect(access.answer == .checking)
        access.look(isOn: true, isAllowed: false, at: 101)
        #expect(access.answer == .checking)
        let readsAgain = access.look(isOn: true, isAllowed: true, at: 101.5)
        #expect(readsAgain)
        #expect(access.answer == .readable)
        let andAgain = access.look(isOn: true, isAllowed: true, at: 102)
        #expect(!andAgain)
    }

    @Test("A no that goes on is said, and stays said until iOS allows it")
    func settles() {
        var access = SystemAccess()
        access.look(isOn: true, isAllowed: false, at: 100)
        access.look(isOn: true, isAllowed: false, at: 100 + SystemAccess.settlesAfter)
        #expect(access.answer == .refused)
        // Coming back to the front doesn't take the notice away for a moment.
        access.startAgain()
        access.look(isOn: true, isAllowed: false, at: 500)
        #expect(access.answer == .refused)
        let readsAgain = access.look(isOn: true, isAllowed: true, at: 501)
        #expect(readsAgain)
        #expect(access.answer == .readable)
    }

    @Test("Time spent away doesn't count as looking")
    func away() {
        var access = SystemAccess()
        access.look(isOn: true, isAllowed: false, at: 100)
        access.startAgain()
        access.look(isOn: true, isAllowed: false, at: 4_000)
        #expect(access.answer == .checking)
    }

    @Test("A source that is off in Inglenook has nothing to say about iOS")
    func off() {
        var access = SystemAccess()
        access.look(isOn: false, isAllowed: false, at: 100)
        #expect(access.answer == .readable)
        access.look(isOn: true, isAllowed: false, at: 101)
        let readsAgain = access.look(isOn: false, isAllowed: false, at: 102)
        #expect(!readsAgain)
        #expect(access.answer == .readable)
    }
}
