import Foundation
import Testing
@testable import InglenookCore

/// The controls for Control Centre, the Lock Screen and the Action button, and the guide to what can be put where. The
/// controls themselves need WidgetKit, so these read their source.
@Suite("Controls and where they go")
struct OutsidePlacesTests {
    static func source(_ path: String) throws -> String { try OutsideClearingSourceTests.source(path) }

    @Test func eachControlInTheGuideIsOneThatExists() throws {
        let controls = try Self.source("Widget/InglenookControls.swift"), bundle = try Self.source("Widget/BriefingWidget.swift")
        #expect(OutsidePlaces.controls.count == 4 && OutsidePlaces.all.first?.things == OutsidePlaces.controls)
        for control in OutsidePlaces.controls {
            #expect(control.name.contains("Inglenook") && control.name.count <= 24, "\(control.name)")
            #expect(controls.contains(".displayName(\"\(control.name)\")"), "\(control.name)")
        }
        let kinds = ["TalkControl", "CaptureControl", "WhatsNextControl", "WhatToEatControl"]
        for kind in kinds { #expect(controls.contains("struct \(kind): ControlWidget") && bundle.contains("\(kind)()"), "\(kind)") }
        // A kind never changes, or a control already in someone's Control Centre goes blank.
        for kind in ["InglenookTalkControl", "InglenookCaptureControl", "InglenookNextControl", "InglenookEatControl"] {
            #expect(controls.contains("kind: \"\(kind)\""), "\(kind)")
        }
        #expect(controls.components(separatedBy: "ControlWidgetButton(action: OpenAtPlaceIntent(").count == 5)
    }

    /// Rule 10: a control opens Inglenook and does no more. It reads nothing, so there is nothing for it to show.
    @Test func aControlOnlyOpensInglenook() throws {
        let controls = try Self.source("Widget/InglenookControls.swift"), intent = try Self.source("Shared/Briefing/ControlIntents.swift")
        for word in ["LockScreenStore", "BriefingReader", "CheckInTick", "ControlWidgetToggle", "ControlValueProvider", "EventKit", "UserDefaults", "FileManager"] {
            #expect(!controls.contains(word) && !intent.contains(word), "\(word)")
        }
        #expect(intent.contains("struct OpenAtPlaceIntent: OpenIntent") && intent.contains("= .requiresAuthentication"))
        #expect(intent.contains("IntentExecutionTargets { .main }") && !intent.contains(".alwaysAllowed"))
        // What it asked for is taken up by the home screen, which is there only once Inglenook is unlocked.
        let app = try RepositoryRulesTests.swiftFiles(in: ["Shared", "Widget"]).filter { $0.source.contains("ControlDoor.shared.wanted = nil") }
        #expect(app.map { ($0.path as NSString).lastPathComponent } == ["ControlDoorViews.swift"])
        let board = try Self.source("Shared/Views/DockedBoardView.swift")
        #expect(board.contains("ControlDoor.shared.wanted != nil"))
    }

    /// Only an iPhone has an Action button.
    @Test func anIPadIsToldNothingOfAnActionButton() {
        let places = OutsidePlaces.places(hasActionButton: false)
        #expect(places.count == OutsidePlaces.all.count && places.first?.things == OutsidePlaces.controls)
        for place in places { #expect(!(place.name + place.how).contains("Action"), "\(place.name)") }
    }

    @Test func theGuideIsPlain() {
        #expect(Set(OutsidePlaces.all.map(\.name)).count == OutsidePlaces.all.count)
        for place in OutsidePlaces.all {
            #expect(!place.things.isEmpty && place.how.hasSuffix("."))
            for thing in place.things { #expect(thing.does.hasSuffix(".") && thing.does.count < 90, "\(thing.name)") }
        }
    }
}
