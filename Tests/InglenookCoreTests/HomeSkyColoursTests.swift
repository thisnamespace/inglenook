import Foundation
import Testing
@testable import InglenookCore

@Suite("The picture at the top of Home")
struct HomeSkyColoursTests {
    @Test("Its words are at 4.5 to 1 at every part of the day, in light and dark", arguments: HomeScene.allCases, [false, true])
    func words(_ scene: HomeScene, _ darkMode: Bool) {
        let picture = HomeSkyColours(scene, darkMode: darkMode)
        let ratio = picture.ink.contrast(with: picture.sky)
        #expect(ratio >= 4.5, "\(scene.rawValue), \(darkMode ? "dark" : "light"): \(ratio)")
    }

    @Test("In dark mode the day is calmer than in light mode, and plainly not the night", arguments: [HomeScene.morning, .day])
    func dayInTheDark(_ scene: HomeScene) {
        let dark = HomeSkyColours(scene, darkMode: true).sky, light = HomeSkyColours(scene, darkMode: false).sky
        #expect(dark.luminance < light.luminance)
        for late in [HomeScene.evening, .night] {
            let ratio = dark.contrast(with: HomeSkyColours(late, darkMode: true).sky)
            #expect(ratio >= 2.5, "Too close to the \(late.rawValue): \(ratio)")
        }
    }
}
