import Foundation
import Testing
@testable import InglenookCore

/// Save stays on, and says the first thing that is missing. Nil is what lets it save.
@Suite struct WhatIsMissingTests {
    @Test func aNameOfSpacesIsNoName() {
        #expect(WhatIsMissing.name("  \n") == "Give it a name first.")
        #expect(WhatIsMissing.name("Fish pie") == nil)
    }

    @Test func eachFormSaysOneThingAtATime() {
        #expect(WhatIsMissing.recipe(title: "", ingredients: 0) == "Give it a name first.")
        #expect(WhatIsMissing.recipe(title: "Fish pie", ingredients: 0) == "Add at least one ingredient.")
        #expect(WhatIsMissing.recipe(title: "Fish pie", ingredients: 3) == nil)
        #expect(WhatIsMissing.swap(title: "Veggie sausages", eaters: 0) == "Choose who has the swap.")
        #expect(WhatIsMissing.swap(title: "Veggie sausages", eaters: 1) == nil)
        #expect(WhatIsMissing.checkIn(question: "", days: 0) == "Type what to ask.")
        #expect(WhatIsMissing.checkIn(question: "Bins out?", days: 0) == "Choose at least one day.")
        #expect(WhatIsMissing.checkIn(question: nil, days: 2) == nil)
        #expect(WhatIsMissing.outing(place: "The pool", who: 0) == "Choose who went.")
        #expect(WhatIsMissing.gift(who: "Gran", what: "A scarf", priceIsWrong: true) == "Type an amount such as 24.99.")
        #expect(WhatIsMissing.size(what: "Shoes", size: " ") == "Type the size on the label.")
    }

    @Test func anEventAndAReminderSayWhatTheyLack() {
        let start = Date(timeIntervalSince1970: 1_798_000_000)
        let blank = EventDraft(title: "", start: start, end: start), full = EventDraft(title: "Swimming", start: start, end: start)
        #expect(WhatIsMissing.event(blank, mayAdd: true) == "Give the event a title.")
        #expect(WhatIsMissing.event(full, mayAdd: true) == nil)
        #expect(WhatIsMissing.event(full, mayAdd: false) != nil)
        #expect(WhatIsMissing.reminder(ReminderDraft(title: ""), mayAdd: true) == "Give it a title.")
    }

    @Test func bothBinsNeedANameOnlyWhenTheyTakeTurns() {
        #expect(WhatIsMissing.bins([], mayAdd: true) == nil)
        #expect(WhatIsMissing.bins(["Recycling", ""], mayAdd: true) == "Name both bins.")
        #expect(WhatIsMissing.bins(["Recycling", "Garden"], mayAdd: true) == nil)
    }

    @Test func aPINIsLongEnoughAndTypedTwice() {
        #expect(WhatIsMissing.moneySecret(length: 4, again: 4, isPIN: true) == "Use 6 to 12 digits.")
        #expect(WhatIsMissing.moneySecret(length: 6, again: 0, isPIN: true) == "Type it again in the second box.")
        #expect(WhatIsMissing.moneySecret(length: 9, again: 9, isPIN: false) == "Use at least 10 characters.")
        #expect(WhatIsMissing.moneySecret(length: 6, again: 6, isPIN: true) == nil)
    }
}
