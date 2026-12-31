import Foundation
import Testing
@testable import InglenookCore

/// The sentence under the thread in Ask says what happened, not which brain is chosen.
@Suite("Ask footer")
struct AskFooterWordsTests {
    func words(_ brain: BrainKind, _ outcome: AskFooterWords.Outcome, sentTo: String? = nil,
               ready: Bool = true, sources: [String]? = nil) -> AskFooterWords.Words {
        AskFooterWords.words(.init(brain: brain, outcome: outcome, sentTo: sentTo,
                                   hosts: BrainSettings(kind: brain).hosts, ready: ready, sources: sources))
    }

    @Test func claudeWithNoKeySaysNothingWasSent() {
        // The turn failed before any request: the key is missing.
        let failed = words(.claude, .failed, ready: false)
        #expect(failed.text.hasPrefix("Nothing was sent."))
        #expect(!failed.text.contains("Answered"))
        #expect(!failed.text.contains("api.anthropic.com"))
        #expect(!failed.listedInSentLog)

        // Before anything is asked, with no key, nothing can go.
        let notAsked = words(.claude, .notAsked, ready: false)
        #expect(notAsked.text.hasPrefix("Nothing has been sent."))
        #expect(!notAsked.text.contains("api.anthropic.com"))
        #expect(!notAsked.listedInSentLog)
    }

    @Test func applesOnDeviceBrainSaysNothingLeftTheDevice() {
        let answered = words(.onDevice, .answered)
        #expect(answered.text == "Answered on this device by Apple's on-device AI. Nothing left this device.")
        #expect(!answered.listedInSentLog)
        for outcome in [AskFooterWords.Outcome.notAsked, .asking, .failed] {
            let text = words(.onDevice, outcome).text
            #expect(text.contains("Nothing is sent anywhere") || text.contains("Nothing left this device"))
            #expect(!words(.onDevice, outcome).listedInSentLog)
        }
    }

    /// The place in words, never the host: the footer may hyphenate a host into a different address,
    /// and the answer's own line says it (Michael's answer 97, 27 Dec 2026).
    @Test func aCloudAnswerNamesWhereItWentAndTheSentLog() {
        let answered = words(.claude, .answered, sentTo: "api.anthropic.com", sources: ["Calendars", "Reminders"])
        #expect(answered.text.contains("Answered by Claude (Anthropic)"))
        #expect(answered.text.contains("from Calendars and Reminders went to Anthropic's servers"))
        #expect(!answered.text.contains("api.anthropic.com"))
        #expect(answered.text.contains("Sent log"))
        #expect(answered.listedInSentLog)
    }

    @Test func aCloudAnswerPutBackAfterALockStillNamesWhereItWent() {
        // The sources that went are not kept with the thread, so the words don't name them.
        let answered = words(.openAI, .answered, sentTo: "api.openai.com")
        #expect(answered.text.contains("only the sources you've shared with cloud AI went to OpenAI's servers"))
    }

    @Test func aCloudAnswerWithNoSourcesSaysOnlyTheQuestionWent() {
        let answered = words(.claude, .answered, sentTo: "api.anthropic.com", sources: [])
        #expect(answered.text.contains("Your question, and nothing from your sources, went to Anthropic's servers"))
    }

    @Test func aSendThatFailedPartWayNeverSaysNothingWent() {
        let failed = words(.claude, .failed, sentTo: "api.anthropic.com")
        #expect(!failed.text.contains("Nothing was sent"))
        #expect(failed.text.contains("on its way to Anthropic's servers"))
        #expect(failed.text.contains("may have arrived"))
        // A failed send has no line in the Sent log today, so the words don't point there.
        #expect(!failed.listedInSentLog)
    }

    @Test func beforeAQuestionACloudBrainSaysNothingHasGoneYet() {
        let text = words(.claude, .notAsked).text
        #expect(text.hasPrefix("Nothing has been sent."))
        #expect(text.contains("at Anthropic's servers"))
    }

    /// No footer names a host, whatever happened and whichever brain.
    @Test(arguments: BrainKind.allCases)
    func noFooterNamesAHost(kind: BrainKind) {
        let brain = BrainSettings(kind: kind, ollamaHost: "homeassistant.local:11434")
        for outcome in [AskFooterWords.Outcome.notAsked, .asking, .answered, .failed] {
            let text = AskFooterWords.words(.init(brain: kind, outcome: outcome, sentTo: brain.hosts.first, hosts: brain.hosts)).text
            for host in brain.hosts { #expect(!text.contains(host), "\(host) in \(text)") }
            #expect(!text.contains(".local") && !text.contains(":11434"))
        }
    }

    @Test func privateCloudComputeNamesApplesServers() {
        let answered = words(.privateCloud, .answered, sentTo: BrainKind.privateCloudDestination)
        #expect(answered.text.contains("Apple's servers"))
        #expect(answered.listedInSentLog)
    }
}

/// A refused change never sits under the brain saying it was made (rule 4: the validator decides).
@Suite("Refused changes in Ask")
struct RefusedChangeWordsTests {
    let create = ProposedAction(tool: "calendar.create", arguments: ["title": "Cinema"])

    func policy(_ access: AccessLevel, approvals: [String: Approval] = [:]) -> AccessPolicy {
        AccessPolicy(grants: [.calendar: Grant(access: access, approvals: approvals)])
    }

    @Test func theBrainsClaimGoesWhenEveryChangeWasRefused() {
        let reply = RefusedChangeWords.reply("Adding it now.", refused: 1, madeOrWaiting: 0)
        #expect(!reply.contains("Adding it now"))
        #expect(reply.contains("wasn't made"))
        #expect(RefusedChangeWords.reply("Adding both now.", refused: 2, madeOrWaiting: 0).contains("weren't made"))
    }

    @Test func theBrainsWordsStayWhenNothingWasRefusedOrSomethingWaits() {
        #expect(RefusedChangeWords.reply("A quiet week.", refused: 0, madeOrWaiting: 0) == "A quiet week.")
        #expect(RefusedChangeWords.reply("I can add one of those.", refused: 1, madeOrWaiting: 1) == "I can add one of those.")
    }

    @Test func aRefusalAtReadOnlySaysHowToAllowIt() {
        let policy = policy(.read)
        guard case .denied(let reason) = ActionValidator.decide(create, policy: policy, from: .onDeviceBrain) else {
            Issue.record("Read only allowed a change.")
            return
        }
        let source = RefusedChangeWords.source(refusing: create, policy: policy)
        #expect(source == .calendar)
        let row = RefusedChangeWords.row(reason: reason, source: source, policy: policy)
        #expect(row == "Not done. Calendars is set to Read only. To allow this, set it to Read and write in Settings, Connections.")
    }

    @Test func aRefusalAtNeverPointsAtTheSourcesScreen() {
        let policy = policy(.readWrite, approvals: ["calendar.create": .never])
        guard case .denied(let reason) = ActionValidator.decide(create, policy: policy, from: .onDeviceBrain) else {
            Issue.record("Never allowed a change.")
            return
        }
        let source = RefusedChangeWords.source(refusing: create, policy: policy)
        #expect(source == .calendar)
        #expect(RefusedChangeWords.row(reason: reason, source: source, policy: policy)
                == "Not done: Calendars is set to never allow this. To allow this, change it in Settings, Connections, Calendars.")
    }

    @Test func aRefusalThatIsNotAGrantHasNoScreenToChange() {
        let unknown = ProposedAction(tool: "calendar.explode", arguments: [:])
        #expect(RefusedChangeWords.source(refusing: unknown, policy: policy(.readWrite)) == nil)
        #expect(RefusedChangeWords.row(reason: "That isn't something Inglenook can do", source: nil, policy: policy(.readWrite))
                == "Not done: That isn't something Inglenook can do")
    }
}
