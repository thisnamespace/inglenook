import Foundation
import Testing
@testable import InglenookCore

@Suite("Showing someone round")
struct ShowAroundTests {
    @Test func theTourGoesThroughEveryTabAndEnds() {
        var stop: TourStop? = .home, seen: [TourStop] = []
        while let now = stop { seen.append(now); stop = now.next }
        #expect(seen == TourStop.allCases && TourStop.home.before == nil && TourStop.ask.count == "6 of 6")
        #expect(Set(seen.map(\.tab)) == Set(MainPlace.allCases).subtracting([.you]))
    }

    @Test func everyFeatureSaysWhatItIs() {
        for place in FeaturePlace.allCases {
            #expect(!place.line.isEmpty && (2...3).contains(place.steps.count) && !place.uses.isEmpty, "\(place)")
            for words in place.steps + [place.uses] { #expect(words.hasSuffix(".") && !words.contains("\u{2014}"), "\(words)") }
        }
        #expect(FeaturePlace.workouts.whereItIs == "Everyday, Health")
    }

    @Test func eachIsExplainedOnceAndNeverWithTipsOff() throws {
        var app = AppSettings.standard
        #expect(app.explains(.meals))
        app.explained.insert(FeaturePlace.meals.rawValue)
        let back = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(app))
        #expect(!back.explains(.meals) && back.explains(.money))
        app.showTips = false
        #expect(!app.explains(.money))
        // Kept by an older version.
        #expect(try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8)).explains(.meals))
    }

    @Test func aGuideNeedsTheAdultWhoseDeviceItIs() {
        let me = UUID()
        #expect(FeaturePlace.food.guide(for: me) == .eatingWell(me) && FeaturePlace.workouts.guide(for: me) == .workouts)
        #expect([FeaturePlace.food, .workouts, .healthPlan].allSatisfy { $0.guide(for: nil) == nil })
        #expect(FeaturePlace.meals.guide(for: nil) == .everyday(.meals) && FeaturePlace.gifts.guide(for: me) == nil)
    }

    /// A first run asks what matters most between the choices and the list, once.
    @Test func whatMattersMostIsAskedOnce() {
        let policy = AccessPolicy()
        var use = WhatIUse()
        use.begin()
        use.tick(.meals, true)
        use.confirm(asksWhatMatters: true)
        #expect(use.page(policy) == .matters && use.isPartWay(policy))
        use.passWhatMatters()
        #expect(use.page(policy) == .connect)
        use.goBack()
        use.confirm(asksWhatMatters: false)
        #expect(use.page(policy) == .connect)
    }

    @Test func leftAtWhatMattersItCarriesOnThere() throws {
        var use = WhatIUse()
        use.begin()
        use.tick(.meals, true)
        use.confirm(asksWhatMatters: true)
        let back = try JSONDecoder().decode(WhatIUse.self, from: JSONEncoder().encode(use))
        #expect(back == use && back.page(AccessPolicy()) == .matters)
        use.finish()
        #expect(!use.isPartWay(AccessPolicy()))
    }
}
