import Foundation
import Testing
@testable import InglenookCore

/// The lines that say what Inglenook does with a family's data are chosen from the state, and
/// each must be true in that state: these set the state up and check the words against it.
@Suite("Privacy lines say what is so")
struct PrivacyLinesTests {
    private func policy(_ connector: ConnectorID = .calendar, access: AccessLevel = .read,
                        cloud: CloudVisibility = .none, approvals: [String: Approval] = [:],
                        cloudMayAct: Bool = false) -> AccessPolicy {
        var policy = AccessPolicy()
        policy.set(Grant(access: access, cloudVisibility: cloud, approvals: approvals, cloudMayAct: cloudMayAct), for: connector)
        return policy
    }

    // MARK: Read and write (b)

    @Test func withEveryChangeAskedReadAndWriteSaysEachWaits() {
        let grant = policy(access: .readWrite).grant(for: .calendar)
        let line = OnboardingStep.accessLine(.readWrite, reminders: false, grant: grant, brains: [.onDevice])
        #expect(line == "Also adds and changes events. What you ask for is done and said back, with Undo, unless you chose to be asked first. What AI suggests by itself waits for your tap.")
        #expect(ActionValidator.decide(ApprovalTests.create, policy: policy(access: .readWrite), from: .onDeviceBrain) == .needsConfirmation)
    }

    @Test func withAllowAndTellMeReadAndWriteDoesNotSayEachChangeWaits() {
        let policy = policy(access: .readWrite, approvals: ["calendar.create": .allowAndTell])
        // What happens: the change is made without a tap.
        #expect(ActionValidator.decide(ApprovalTests.create, policy: policy, from: .onDeviceBrain) == .runAndTell)
        let line = OnboardingStep.accessLine(.readWrite, reminders: false, grant: policy.grant(for: .calendar), brains: [.onDevice])
        #expect(!line.contains("after you confirm"))
        #expect(!line.contains("Each change waits"))
        #expect(line.contains("without asking"))
        #expect(line.contains("Undo"))
    }

    @Test func allowAndTellMeWithOnlyACloudBrainStillWaitsAndTheLineSaysSo() {
        let asks = policy(access: .readWrite, approvals: ["calendar.create": .allowAndTell])
        #expect(ActionValidator.decide(ApprovalTests.create, policy: asks, from: .cloudBrain) == .needsConfirmation)
        #expect(OnboardingStep.accessLine(.readWrite, reminders: false, grant: asks.grant(for: .calendar), brains: [.claude])
            .contains("What AI suggests by itself waits for your tap."))

        let acts = policy(access: .readWrite, approvals: ["calendar.create": .allowAndTell], cloudMayAct: true)
        #expect(ActionValidator.decide(ApprovalTests.create, policy: acts, from: .cloudBrain) == .runAndTell)
        #expect(OnboardingStep.accessLine(.readWrite, reminders: false, grant: acts.grant(for: .calendar), brains: [.claude])
            .contains("without asking"))
    }

    @Test func theLineMatchesTheValidatorForEveryChoiceAndBrain() {
        for (connector, tool) in [(ConnectorID.calendar, "calendar.create"), (.reminders, "reminders.create"), (.reminders, "reminders.complete")] {
            for approval in Approval.allCases {
                for cloudMayAct in [false, true] {
                    for brain in BrainKind.allCases {
                        let policy = policy(connector, access: .readWrite, approvals: [tool: approval], cloudMayAct: cloudMayAct)
                        let action = ProposedAction(tool: tool, arguments: ["title": "Swimming", "reminderID": "r1"])
                        let runs = ActionValidator.decide(action, policy: policy, from: brain == .onDevice ? .onDeviceBrain : .cloudBrain) == .runAndTell
                        let line = OnboardingStep.accessLine(.readWrite, reminders: connector == .reminders,
                                                             grant: policy.grant(for: connector), brains: [brain])
                        #expect(line.contains("What AI suggests by itself waits for your tap.") == !runs)
                    }
                }
            }
        }
    }

    @Test func withNoGrantToHandTheLinePromisesNothingTheGrantCouldBreak() {
        let line = OnboardingStep.accessLine(.readWrite, reminders: true)
        #expect(!line.contains("after you confirm"))
        #expect(line.contains("unless you choose otherwise in Settings"))
    }

    // MARK: Reading a source (c)

    @Test func withNoCloudBrainAllowedTheLineSaysNoneOfItGoes() {
        for brains in [[BrainKind.onDevice], [.claude], [.onDevice, .ollama]] {
            let line = PrivacyLines.readLine(for: .calendar, policy: policy(), brains: brains)
            #expect(line.contains("Nothing is copied"))
            #expect(line.contains("none of it goes to a cloud AI unless you allow it"))
        }
    }

    @Test func withACloudBrainThatMaySeeCalendarsTheLineNamesItAndWhatItSees() {
        let policy = policy(cloud: .summary)
        #expect(policy.cloudVisibility(for: .calendar, yourKey: true) == .summary)
        let line = PrivacyLines.readLine(for: .calendar, policy: policy, brains: [.claude])
        #expect(!line.contains("on this device only"))
        #expect(!line.contains("or sent"))
        #expect(!line.contains("none of it goes"))
        #expect(line.contains("Claude (Anthropic) may see titles and times"))
        // Never copied, whichever brain (rule 6).
        #expect(line.contains("Nothing is copied"))
    }

    @Test func aBrainOnThisDeviceIsNotSaidToBeSentAnythingButTheChoiceIsNotHidden() {
        let line = PrivacyLines.readLine(for: .reminders, policy: policy(.reminders, cloud: .full), brains: [.onDevice])
        #expect(line.contains("No AI you use now is sent them"))
        #expect(line.contains("A cloud AI you choose later may see everything"))
        #expect(!line.contains("on this device only"))
    }

    @Test func aFeaturesOwnCloudBrainCounts() {
        let line = PrivacyLines.readLine(for: .calendar, policy: policy(cloud: .summary), brains: [.onDevice, .gemini])
        #expect(line.contains("Gemini (Google) may see titles and times"))
    }

    @Test func theLineFollowsWhatTheBrainMaySeeAndNotTheGrantsRawValue() {
        // Rule 8: where a source goes further for a brain on the user's own key, the others are
        // told the lower level, as `cloudVisibility(for:yourKey:)` gives it.
        for manifest in ConnectorManifest.all where manifest.ownKeyMaxCloudVisibility > manifest.maxCloudVisibility && !manifest.actsOnly {
            var policy = AccessPolicy()
            policy.set(Grant(access: .read, cloudVisibility: manifest.ownKeyMaxCloudVisibility), for: manifest.id)
            let capped = policy.cloudVisibility(for: manifest.id, yourKey: false)
            let seeing = PrivacyLines.cloudBrainsSeeing(manifest.id, policy: policy, brains: [.ollama, .claude])
            #expect(seeing.first { $0.brain == .claude }?.sees == manifest.ownKeyMaxCloudVisibility)
            #expect(seeing.first { $0.brain == .ollama }?.sees == (capped > .none ? capped : nil))
        }
    }

    @Test func aSourceThatIsOffIsSeenByNoBrainWhateverWasChosenBefore() {
        let line = PrivacyLines.readLine(for: .calendar, policy: policy(access: .off, cloud: .full), brains: [.claude])
        #expect(line == PrivacyLines.readLineWhateverTheState)
    }

    /// The list of ticks names a brain off the device only when it would be sent some of the source.
    @Test func theListOfTicksSaysWhoWouldSeeASource() {
        #expect(ConnectionRun.line(for: .calendar, policy: AccessPolicy(), brains: [.claude]) == ConnectionRun.line(for: .calendar))
        let seen = ConnectionRun.line(for: .calendar, policy: policy(cloud: .summary), brains: [.claude])
        #expect(seen.contains("Claude") && seen.hasPrefix(ConnectionRun.line(for: .calendar)))
        #expect(!ConnectionRun.line(for: .calendar, policy: policy(cloud: .summary), brains: [.onDevice]).contains("may see"))
    }

    // MARK: Everything starts off (d)

    @Test func everySourceStartsOffWhileTheBrainStartsOn() {
        let vault = Vault.fresh
        // What starts off: every source (rule 3).
        #expect(vault.policy.enabledConnectors.isEmpty)
        for manifest in ConnectorManifest.all { #expect(vault.policy.grant(for: manifest.id).access == .off) }
        // What starts on: Apple's model on this device.
        #expect(vault.brain.kind == .onDevice)
    }

    // MARK: Sends to (e)

    @Test func sendsToSaysItStaysOnlyWhileNoCloudBrainMaySeeIt() {
        let memory = ConnectorManifest.manifest(for: .memory)
        let closed = PrivacyLines.sendsTo(memory, policy: policy(.memory, cloud: .none), brains: [.claude])
        #expect(closed == "Nothing. It stays on this device, and no cloud AI sees it.")
    }

    @Test func sendsToNamesTheCloudBrainThatMaySeeIt() {
        let memory = ConnectorManifest.manifest(for: .memory)
        let policy = policy(.memory, cloud: .full)
        let visibility = policy.cloudVisibility(for: .memory, yourKey: true)
        #expect(visibility > .none)
        let line = PrivacyLines.sendsTo(memory, policy: policy, brains: [.onDevice, .claude])
        #expect(!line.contains("stays on this device"))
        #expect(line.contains("Nothing by itself"))
        #expect(line.contains("Claude (Anthropic) may see \(memory.label(for: visibility).lowercased())"))
    }

    @Test func sendsToWithTheChoiceMadeButNoCloudBrainInUseSaysBoth() {
        let calendars = ConnectorManifest.manifest(for: .calendar)
        let line = PrivacyLines.sendsTo(calendars, policy: policy(cloud: .summary), brains: [.onDevice])
        #expect(!line.contains("stays on this device"))
        #expect(line.contains("No AI you use now is sent it"))
        #expect(line.contains("A cloud AI you choose later may see what you allow"))
    }

    @Test func sendsToNeverSaysItStaysWhileABrainInUseMaySeeTheSource() {
        for manifest in ConnectorManifest.all {
            for visibility in CloudVisibility.allCases {
                for brain in BrainKind.allCases {
                    var policy = AccessPolicy()
                    policy.set(Grant(access: manifest.maxAccess, cloudVisibility: visibility), for: manifest.id)
                    let seen = brain.leavesDevice && policy.cloudVisibility(for: manifest.id, yourKey: brain.usesYourKey) > .none
                    let line = PrivacyLines.sendsTo(manifest, policy: policy, brains: [brain])
                    if seen && !manifest.actsOnly {
                        #expect(!line.contains("stays on this device"), "\(manifest.name), \(brain.name)")
                        #expect(!line.contains("No cloud AI sees it"), "\(manifest.name), \(brain.name)")
                        #expect(line.contains(brain.noun), "\(manifest.name), \(brain.name)")
                    }
                }
            }
        }
    }

    /// Apple Maps and Apple Weather are reached by iOS and have no host here, so each source says so itself.
    @Test(arguments: [(ConnectorID.travel, ["Apple Maps"]), (.weather, ["Apple Weather", "Apple Maps"]), (.daysOut, ["Apple Maps", "Apple Weather"])] as [(ConnectorID, [String])])
    func whatGoesToAppleIsNamed(_ id: ConnectorID, _ names: [String]) {
        for access in [AccessLevel.off, .read] {
            var policy = AccessPolicy()
            policy.set(Grant(access: access), for: id)
            let line = PrivacyLines.sendsTo(ConnectorManifest.manifest(for: id), policy: policy, brains: [.onDevice])
            for name in names { #expect(line.contains(name), "\(id)") }
            #expect(!line.contains("Nothing") && !line.contains("stays on this device"), "\(id)")
        }
    }

    @Test func aSourceWithItsOwnHostStillNamesIt() {
        for manifest in ConnectorManifest.all where !manifest.hosts.isEmpty && manifest.leavesDeviceThrough == nil {
            var policy = AccessPolicy()
            policy.set(Grant(access: manifest.maxAccess, cloudVisibility: .full), for: manifest.id)
            let line = PrivacyLines.sendsTo(manifest, policy: policy, brains: [.claude])
            // A couple of hundred would be no line at all: how many, and its own screen names each.
            let named = manifest.id == .companyLogos ? "\(KnownPlaces.all.count) companies' own sites" : manifest.hosts.joined(separator: ", ")
            #expect(line.hasPrefix(named))
        }
    }

    // MARK: Briefing off (h)

    @Test func briefingOffSaysWhatStillShowsAndNoMore() {
        let line = PrivacyLines.briefingOff
        #expect(!line.contains("Nothing shows outside Inglenook"))
        // What still shows: a check-in's notification, with no question, title or name (rule 10).
        let checkIn = CheckIn(subject: .own(question: "Has Percy taken the inhaler?"), person: "Percy", start: 8 * 60, lastAsk: 9 * 60,
                              created: Date(timeIntervalSince1970: 1_800_000_000))
        let shown = CheckInPlanner.wording(checkIn, step: .banner, level: .off)
        #expect(!"\(shown.title) \(shown.body)".contains("Percy"))
        #expect(!"\(shown.title) \(shown.body)".contains("inhaler"))
        #expect(shown.body.contains("A check-in is waiting"))
        #expect(line.contains("says only that one is waiting"))
        #expect(line.contains("Done works without unlocking"))
        // What doesn't: the list the widget and Siri read is empty, and no clip is made.
        #expect(LockScreenSettings.make(briefing: BriefingSettings(level: .off), calendarReadable: true, personTags: ["c1": "Percy"]) == .off)
        #expect(line.contains("No titles, names or counts"))
    }

    // MARK: What always waits (j)

    @Test func theAlwaysWaitsLineNamesEveryKindTheValidatorHolds() {
        let line = PrivacyLines.alwaysWaits
        // Every action that can never be Allow and tell me falls under words in the line.
        for tool in ToolDescriptor.all where tool.effect == .write && !tool.mayRunWithoutAsking {
            let words: String
            if tool.id.lowercased().contains("delete") { words = "deletes" }
            else if tool.id.hasSuffix(".update") { words = "writes over what is there" }
            else if tool.leavesDeviceTo != nil { words = "leaves this device" }
            else if tool.connector == .checkIns { words = "when a check-in asks" }
            else if tool.id == BuildTools.person { words = "A person AI drafts for People" }
            else if tool.id == VisitBuild.tool { words = "a visit AI puts down" }
            else if tool.id == AimBuild.tool { words = "a family aim it suggests" }
            else if tool.id == HomeTools.automate { words = "later by itself" }
            else if tool.id == HomeTools.secure {
                // Said on the home's own screens, since a normal build has no locks to change.
                #expect(PrivacyLines.homeAlwaysWaits.contains("Locks, garage doors and the alarm always need your tap and Face ID"))
                continue
            }
            else { Issue.record("\(tool.id) always waits, and the line has no words for it"); continue }
            #expect(line.contains(words), "\(tool.id)")
            // And it does wait, whatever is chosen (rule 4).
            var policy = AccessPolicy()
            policy.set(Grant(access: .readWrite, approvals: [tool.id: .allowAndTell], cloudMayAct: true), for: tool.connector)
            policy.setAllowedShortcuts(["Bedtime"])
            let action = ProposedAction(tool: tool.id, arguments: ["name": "Bedtime"])
            for proposer in [Proposer.onDeviceBrain, .cloudBrain] {
                #expect(ActionValidator.decide(action, policy: policy, from: proposer) == .needsConfirmation, "\(tool.id)")
            }
        }
    }

    @Test func theAlwaysWaitsLineNamesWhoseProposalsWait() {
        let line = PrivacyLines.alwaysWaits
        let policy = policy(access: .readWrite, approvals: ["calendar.create": .allowAndTell], cloudMayAct: true)
        let words: [(Proposer, String)] = [(.skill, "a skill"), (.macApp, "an AI app on the Mac"),
                                           (.capture, "a capture"), (.pastedAnswer, "a pasted answer")]
        var capture = policy
        capture.set(Grant(access: .read), for: .capture)
        for (proposer, word) in words {
            #expect(ActionValidator.decide(ApprovalTests.create, policy: capture, from: proposer) == .needsConfirmation)
            #expect(line.contains(word))
        }
        var fromMail = ApprovalTests.create
        fromMail.fromMail = true
        #expect(ActionValidator.decide(fromMail, policy: policy, from: .onDeviceBrain) == .needsConfirmation)
        #expect(line.contains("an email"))
        var fromOthers = ApprovalTests.create
        fromOthers.fromOthers = true
        #expect(ActionValidator.decide(fromOthers, policy: policy, from: .onDeviceBrain) == .needsConfirmation)
        #expect(line.contains("a shared list"))
        // The four kinds of rule 4, each in the line.
        for kind in ["deletes", "leaves this device", "words someone else wrote", "changes what Inglenook does later by itself"] {
            #expect(line.contains(kind))
        }
    }
}

/// Settings' lines about a source's access and cloud setting, and about names, each checked against
/// what Inglenook does in that state.
@Suite("Settings' privacy lines say what is so")
struct SettingsPrivacyLinesTests {
    private func policy(_ connector: ConnectorID, access: AccessLevel, sees: CloudVisibility = .full) -> AccessPolicy {
        var policy = AccessPolicy()
        policy.set(Grant(access: access, cloudVisibility: sees), for: connector)
        return policy
    }

    private static let proposers: [Proposer] = [.onDeviceBrain, .cloudBrain, .skill, .macApp]

    /// Memory, Meals, Profiles and Check-ins are Inglenook's own: Off hides them from every brain,
    /// Apple's on-device one too, and stops every brain adding to them. It deletes nothing, so the
    /// line must not say Inglenook stops reading them.
    @Test func offOnInglenooksOwnSourcesSaysItOnlyHidesThem() {
        for id in PrivacyLines.offOnlyHidesFromBrains {
            let manifest = ConnectorManifest.manifest(for: id)
            let line = PrivacyLines.accessFooter(for: manifest)
            #expect(line.hasPrefix("Off hides"), "\(id)")
            #expect(line.contains("every AI, Apple's on-device AI too"), "\(id)")
            #expect(line.contains("still kept") || line.contains("still keeps them"), "\(id)")
            #expect(!line.contains("doesn't read it"), "\(id)")

            let off = policy(id, access: .off)
            let item = ContextItem(id: "x1", source: id, title: "Invented")
            for kind in BrainKind.allCases {
                #expect(ContextGate.filter([item], policy: off, brain: kind).isEmpty, "\(id) reaches \(kind) while off")
            }
            for tool in ToolDescriptor.all where tool.connector == id {
                for proposer in Self.proposers {
                    let decision = ActionValidator.decide(ProposedAction(tool: tool.id, arguments: [:]), policy: off, from: proposer)
                    guard case .denied = decision else {
                        Issue.record("\(tool.id) isn't refused for \(proposer) with \(id) off")
                        continue
                    }
                }
            }
        }
    }

    /// Every other source that reads something: Off means it isn't read, and no brain gets it.
    @Test func offOnAnyOtherSourceSaysItIsNotRead() {
        for manifest in ConnectorManifest.all where manifest.status == .ready && !manifest.actsOnly
            && !PrivacyLines.offOnlyHidesFromBrains.contains(manifest.id) {
            #expect(PrivacyLines.accessFooter(for: manifest) == "Off means Inglenook doesn't read it at all.", "\(manifest.id)")
            let item = ContextItem(id: "x1", source: manifest.id, title: "Invented")
            for kind in BrainKind.allCases {
                #expect(ContextGate.filter([item], policy: policy(manifest.id, access: .off), brain: kind).isEmpty)
            }
        }
        for manifest in ConnectorManifest.all where manifest.status != .ready {
            #expect(PrivacyLines.accessFooter(for: manifest).contains("planned"))
        }
    }

    /// "Applies to every AI that leaves the device" only where every such brain gets the same,
    /// and the list names each one. Otherwise the line says only an own key gets that much.
    @Test func theCloudSettingSaysWhichBrainsItCovers() {
        let named = ["Claude", "ChatGPT", "Gemini", "Private Cloud Compute", "Ollama", "the Claude app", "AI apps on the Mac"]
        for manifest in ConnectorManifest.all where !manifest.actsOnly && manifest.ownKeyMaxCloudVisibility > .none {
            for visibility in manifest.cloudVisibilityChoices {
                let grant = policy(manifest.id, access: .read, sees: visibility)
                let same = grant.cloudVisibility(for: manifest.id, yourKey: true) == grant.cloudVisibility(for: manifest.id, yourKey: false)
                let lines = PrivacyLines.cloudPicker(for: manifest, visibility: visibility)
                #expect(lines.footer.contains("every AI that leaves the device") == same, "\(manifest.id) at \(visibility)")
                #expect(lines.footer.contains("only to Claude, ChatGPT or Gemini on your own key") == !same)
                let all = lines.paragraphs.joined(separator: " ")
                for name in named { #expect(all.contains(name), "\(manifest.id) leaves out \(name)") }
            }
        }
    }

    /// The consent sheet and Settings, AI say names go only when they do.
    @Test func theNamesLineMatchesWhatIsSent() {
        for kind in BrainKind.allCases where kind.leavesDevice {
            for access in [AccessLevel.off, .read] {
                for sees in CloudVisibility.allCases {
                    let grant = policy(.profiles, access: access, sees: sees)
                    guard let summary = ConsentBook.summary(policy: grant, settings: BrainSettings(kind: kind)) else {
                        Issue.record("no summary for \(kind)")
                        continue
                    }
                    let swapped = NameMask.namesAreSwapped(for: kind, policy: grant)
                    #expect(summary.sendsNames == !swapped)
                    #expect(summary.namesLine.contains("names of your family") == !swapped)
                    #expect(summary.withEveryQuestion.contains("family names and") == !swapped)
                    #expect(summary.withEveryQuestion.contains("as a label") == swapped)
                }
            }
        }
    }
}
