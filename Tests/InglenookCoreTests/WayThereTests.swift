import Foundation
import Testing
@testable import InglenookCore

struct WayThereTests {
    @Test(arguments: [
        ("Turn on Reminders in Settings, Connections to see chores here.", WayThere.source(.reminders)),
        ("Web search is off. Switch it on in Settings, Connections, Web search.", .source(.webSearch)),
        ("This needs a Claude key of your own. Add it in Settings, AI.", .place(.brain)),
        ("Today's web searches are used up. Set an amount for the month in Settings, AI, AI costs, and they are held by what they cost instead.", .place(.spending)),
        ("Add your family in Settings, People and invites, then start a collection for one of them.", .place(.people)),
        ("Turn on Calendars or Reminders in Settings, Connections, and allow full access when iOS asks.", .place(.connections)),
        ("Say it another way. You can also switch that check off in Settings, AI, What is taken out: your own lists there still apply.", .place(.brain)),
    ])
    func aLineThatSendsYouSomewhereHasTheWay(words: String, way: WayThere) {
        #expect(WayThere.named(in: words) == way)
    }

    @Test(arguments: ["Every send is listed in Settings, Privacy, Sent log.", "Kept with the rest.", "Add a name first.", "Allow it in the Settings app.", "Settings, "])
    func anOrdinaryLineHasNone(words: String) {
        #expect(WayThere.named(in: words) == nil)
    }

    @Test func whatAppleWontAnswerLeadsToTheOtherAIs() {
        #expect(WayThere.named(in: OnDeviceStatus.unknown.message) == .place(.brain))
        #expect(WayThere.named(in: OnDeviceStop.declined.localizedDescription) == .place(.brain))
    }
}
