import Testing
@testable import InglenookCore

/// Family's switch (29 Dec 2026): on two simulators with `-InglenookMultiDevice YES`, Family's screen said it
/// was switched off and its switch in Connections was greyed out, so no one could start a family. Only a build
/// that lets families sync may offer the switch. The override is never set here, as in every normal build.
@Suite("Family's switch")
struct FamilySwitchTests {
    @Test("Family can't be switched on in a normal build")
    func familyStaysOff() {
        #expect(MultiDevice.debugOverride == false)
        let family = ConnectorManifest.manifest(for: .family)
        #expect(family.status == .planned)
        #expect(!family.isSwitchable)
        #expect(PrivacyLines.accessFooter(for: family) == "This source is planned for a later version.")
    }

    @Test("Other planned sources stay planned, and ready ones can be switched")
    func othersUnchanged() {
        for manifest in ConnectorManifest.all where manifest.id != .family {
            #expect(manifest.isSwitchable == (manifest.status == .ready), "\(manifest.name)")
        }
    }
}
