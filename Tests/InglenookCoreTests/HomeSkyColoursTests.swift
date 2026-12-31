import Foundation
import Testing
@testable import InglenookCore

@Suite("The picture at the top of Home")
struct HomeSkyColoursTests {
    @Test("Its words are at 4.5 to 1 at every part of the day, in light and dark", arguments: HomeScene.allCases, [false, true])
    func words(_ scene: HomeScene, _ darkMode: Bool) {
        for look in Look.allCases {
            let picture = HomeSkyColours(scene, darkMode: darkMode, look: look)
            let ratio = picture.ink.contrast(with: picture.sky)
            #expect(ratio >= 4.5, "\(look.name), \(scene.rawValue), \(darkMode ? "dark" : "light"): \(ratio)")
        }
    }

    @Test("In dark mode the day is calmer than in light mode, and plainly not the night", arguments: [HomeScene.morning, .day])
    func dayInTheDark(_ scene: HomeScene) {
        for look in Look.allCases {
            let dark = HomeSkyColours(scene, darkMode: true, look: look).sky
            let light = HomeSkyColours(scene, darkMode: false, look: look).sky
            #expect(dark.luminance < light.luminance)
            for late in [HomeScene.evening, .night] {
                let ratio = dark.contrast(with: HomeSkyColours(late, darkMode: true, look: look).sky)
                #expect(ratio >= 2.5, "\(look.name), too close to the \(late.rawValue): \(ratio)")
            }
        }
    }

    @Test("It is in the look's own tint, and Warm's is the tile as Standard's is", arguments: HomeScene.allCases, [false, true])
    func theLooksTint(_ scene: HomeScene, _ darkMode: Bool) throws {
        #expect(HomeSkyColours(scene, darkMode: darkMode, look: .warm) == HomeSkyColours(scene, darkMode: darkMode))
        for look in Look.allCases {
            let picture = HomeSkyColours(scene, darkMode: darkMode, look: look)
            let tint = try #require(look.colours.accent.colour(dark: darkMode).hue)
            for (name, colour) in [("sky", picture.sky), ("far hill", picture.far), ("near hill", picture.near), ("roof", picture.roof)] {
                let hue = try #require(colour.hue)
                #expect(abs(hue - tint) <= 20, "\(look.name), \(scene.rawValue): the \(name) is \(hue), and the tint \(tint)")
            }
        }
    }
}
