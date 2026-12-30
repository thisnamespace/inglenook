import Foundation
import InglenookCore
import Observation
#if canImport(CloudKit)
import CloudKit
#endif
#if os(iOS)
import UIKit
#endif

// The family's devices, through the family's shared zone (stage 3, switched off in this build).
// Joining, sealing, merging and keys are plain code in `FamilyState` and `FamilyReplica`; this moves
// them over `FamilyCloudKitTransport`, which exists only while `MultiDevice` allows it and Family is
// switched on. Every sync runs while Inglenook is unlocked, writes its Sent log line (rule 1) and
// keeps the replica in the vault (rule 10). A request from the other adult is only ever run by the
// user's tap, after `ActionValidator` (rule 4).

/// What the Family screen shows while Inglenook is open. Held in memory only, never in the vault.
@MainActor @Observable
final class FamilyActivity {
    static let shared = FamilyActivity()

    var syncing = false
    /// What went wrong last, in words for the screen.
    var problem: String?
    /// Why meals or recipes changed here weren't shared at the last sync, such as one about
    /// someone's allergy. They stay on this phone.
    var mealsKeptBack: [String] = []
    #if canImport(CloudKit)
    /// An invite the user tapped, waiting for them to choose to join. Tapping the link again brings it back.
    var invite: CKShare.Metadata?

    /// From `FamilyInviteSceneDelegate`: the invite waits on the Family screen until the user chooses to
    /// join. Nothing is accepted and no container is made here.
    func receive(_ metadata: CKShare.Metadata) {
        guard metadata.containerIdentifier == FamilyCloudKitTransport.containerIdentifier else { return }
        invite = metadata
        inviteOpened = true
    }
    #endif
    /// An invite was tapped outside Inglenook, so Family opens over whatever is showing.
    var inviteOpened = false
}

extension AppModel {
    var familyActivity: FamilyActivity { .shared }

    /// Only me, as the family's gate reads it: the marks, and the reminders in Only me lists.
    var familyMarks: FamilyOnlyMe { FamilyOnlyMe(vault.onlyMe, reminders: reminders) }

    /// "iPhone", "iPad" or "Mac", for the device's name in the family.
    static var familyDeviceKind: String {
        #if os(macOS)
        "Mac"
        #else
        UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
        #endif
    }

    /// Called on unlock and on coming to the foreground.
    func syncFamilyIfOn() {
        // Whether or not Family is still switched on: what was shared doesn't outstay its 30 days.
        var family = vault.family
        if family?.clearIfSpaceLongGone() == true { update { $0.family = family } }
        settleFamilyAIKey()
        settleFamilyChat()
        guard MultiDevice.allows(.family, switchedOn: vault.family != nil && vault.policy.allows(.read, on: .family)) else { return }
        Task { await syncFamily() }
    }

    // MARK: Syncing

    /// One sync: pull, settle, push. Only while unlocked, one at a time. If the family changed on
    /// this phone while the sync was out, the change stands and another sync follows.
    func syncFamily() async {
        guard state == .unlocked, !familyActivity.syncing, let before = vault.family, before.replica != nil,
              before.endedNotice == nil, let transport = FamilyCloudKitTransport.make(policy: vault.policy, for: before) else { return }
        familyActivity.syncing = true
        let mark = openMark
        var family = before
        // While joining, the request is sent again sealed to the keys the family lists now.
        if family.phase == .joining, family.safetyCode != nil { try? family.replica?.requestToJoin() }
        // A part this version couldn't read all of waits for one that can: what is missing from it wasn't deleted.
        let readsMeals = vault.readsAll(of: "meals", "profiles")
        let readsStickers = vault.readsAll(of: "stickers", "stars", "profiles"), readsAims = vault.readsAll(of: "aims", "profiles")
        let readsFirsts = vault.readsAll(of: "firsts", "profiles"), readsStories = vault.readsAll(of: "stories", "profiles")
        // Meals changed here since the last sync, if meals are shared, except what waits for a tap.
        let meals = vault.meals
        let keptBack = !readsMeals ? [] : family.shareMealChanges(meals, people: FamilyMealPeople(vault.profiles))
        let stickers = vault.stickers, stickerPeople = FamilyStickerPeople(vault.profiles)
        if readsStickers { family.shareStickers(stickers, stars: vault.stars, people: stickerPeople, marks: familyMarks) }
        let aims = vault.aims, aimPeople = FamilyAimPeople(vault.profiles)
        if readsAims { family.shareAims(aims, people: aimPeople, marks: familyMarks) }
        let firsts = vault.firsts
        if readsFirsts { family.shareFirsts(firsts, people: aimPeople) }
        let stories = vault.stories
        if readsStories { family.shareStories(stories, people: aimPeople) }
        family.shareAISpend(vault.familyKey)
        let report = await family.sync(over: transport, marks: familyMarks)
        familyActivity.syncing = false
        // CloudKit made the requests itself, so this line is how they are listed (rule 1). Held in
        // memory if Inglenook locked meanwhile, and written at the next unlock.
        if let line = report.sentLog(at: Date()) { recordSend(line) }
        guard stillOpen(mark) else { return }
        guard vault.family == before else {
            Task { await syncFamily() }
            return
        }
        familyActivity.problem = report.offline ? FamilyWords.offline : family.verificationNotice
        familyActivity.mealsKeptBack = keptBack
        // What the other phones changed, into the meals as they are now: anything changed here
        // while the sync was out stays, and goes next time.
        var latest = vault.meals
        if readsMeals { family.receiveMeals(into: &latest, sharedFrom: meals, people: FamilyMealPeople(vault.profiles)) }
        let mealsChanged = latest != vault.meals
        var book = vault.stickers, stars = vault.stars
        if readsStickers { family.receiveStickers(into: &book, stars: &stars, sharedFrom: stickers, people: stickerPeople, chores: familyChores) }
        var aimBook = vault.aims
        if readsAims { family.receiveAims(into: &aimBook, sharedFrom: aims, people: aimPeople) }
        var firstsBook = vault.firsts
        if readsFirsts { family.receiveFirsts(into: &firstsBook, sharedFrom: firsts, people: aimPeople) }
        var storyBook = vault.stories
        if readsStories { family.receiveStories(into: &storyBook, sharedFrom: stories, people: aimPeople) }
        update { vault in
            vault.family = family
            vault.stickers = book
            vault.aims = aimBook
            vault.firsts = firstsBook
            vault.stories = storyBook
            vault.stars = stars
            if mealsChanged { vault.meals = latest }
            vault.settleFamilyAIKey()
            // Conversations the other adults shared, under Family in Past conversations.
            if let replica = family.replica { vault.conversations.receive(from: replica, keep: vault.app.keepConversations, now: Date()) }
        }
        if mealsChanged { syncMealsOutside() }
        settleFamilySettings()
        await settleFamilyChatNotice()
    }

    /// A change to the family on this phone, then a sync so the others see it.
    private func changeFamily(_ change: (inout FamilyState) throws -> Void) async -> String? {
        guard var family = vault.family else { return FamilyWords.notInFamily }
        do {
            try change(&family)
        } catch {
            return FamilyWords.words(for: error)
        }
        update { $0.family = family }
        await syncFamily()
        return nil
    }

    // MARK: Starting and inviting

    /// The organiser starts the family on this phone. Their zone is made first, so the first sync finds it.
    func startFamily(name: String, colour: FamilyColour, deviceName: String) async -> String? {
        guard vault.family?.replica == nil || vault.family?.endedNotice != nil else { return "This phone is already in a family." }
        guard let transport = FamilyCloudKitTransport.make(policy: vault.policy, side: .organiser) else { return FamilyWords.off }
        do {
            try await transport.makeZone()
            let account = try? await transport.accountReference()
            var family = try FamilyState.organiser(memberName: name, colour: colour, deviceName: deviceName, accountReference: account)
            family.sharing = vault.family?.sharing ?? FamilySharingChoices()
            update { $0.family = family }
        } catch {
            return FamilyWords.words(for: error)
        }
        await syncFamily()
        return nil
    }

    /// What the Invite button hands to the share sheet, on the organiser's phone only.
    private var inviting: FamilyCloudKitTransport? {
        // Inviting makes the zone if it isn't there, so not while the family's own has gone.
        guard let family = vault.family, family.isOrganiser, family.phase == .member, family.spaceGoneNotice == nil else { return nil }
        return FamilyCloudKitTransport.make(policy: vault.policy, for: family)
    }

    #if os(macOS)
    var familyInvite: FamilyInvite? { inviting.map { FamilyInvite(transport: $0) } }
    #else
    var mayInviteToFamily: Bool {
        #if DEBUG
        if isUITest, FamilyInviteSeed.trouble != nil { return true }
        #endif
        return inviting != nil
    }

    /// The share, made or found, for iOS's sheet to add people to. Nobody is invited by this alone. It answers within
    /// `FamilyCloudKitTransport.inviteLimit` and a few seconds, with the invite or with why there is none.
    func prepareFamilyInvite() async -> Result<FamilyInvite, FamilyInviteProblem> {
        #if DEBUG
        if isUITest, let trouble = FamilyInviteSeed.trouble { return .failure(FamilyInviteProblem(words: trouble.words)) }
        #endif
        guard state == .unlocked, let transport = inviting else { return .failure(FamilyInviteProblem(words: FamilyWords.off)) }
        let mark = openMark
        do {
            let share = try await transport.prepareShare()
            logInvite("an invite made ready", bytes: 0, worked: true)
            guard stillOpen(mark) else { return .failure(FamilyInviteProblem(words: FamilyInviteTrouble.locked.words)) }
            return .success(FamilyInvite(share: share, container: transport.container))
        } catch {
            logInvite("an invite made ready", bytes: 0, worked: false)
            return .failure(FamilyInviteProblem(words: FamilyWords.words(for: error)))
        }
    }

    struct FamilyInviteProblem: Error { let words: String }
    #endif

    // MARK: Accepting and joining

    #if canImport(CloudKit)
    /// A link that was copied rather than tapped: asks iCloud what it invites to. Nothing is accepted. Nil when
    /// the invite is on the screen, or why not.
    func lookUpFamilyInvite(_ pasted: String) async -> String? {
        guard state == .unlocked else { return nil }
        guard let url = FamilyInviteLink.url(in: pasted) else { return FamilyInviteLink.notALink }
        let mark = openMark
        do {
            guard let metadata = try await FamilyCloudKitTransport.lookUp(url, policy: vault.policy) else { return FamilyWords.off }
            logInvite("an invite link looked up", bytes: url.absoluteString.utf8.count, worked: true)
            guard stillOpen(mark) else { return nil }
            guard metadata.containerIdentifier == FamilyCloudKitTransport.containerIdentifier else { return FamilyInviteLink.notALink }
            familyActivity.invite = metadata
            return nil
        } catch {
            logInvite("an invite link looked up", bytes: url.absoluteString.utf8.count, worked: false)
            return FamilyWords.words(for: error)
        }
    }

    /// CloudKit makes these requests itself, so a line is how they are listed (rule 1).
    private func logInvite(_ what: String, bytes: Int, worked: Bool) {
        recordSend(EgressRecord(host: FamilySync.host, purpose: "Family: " + what, sources: [.family], bytesSent: bytes,
                                outcome: worked ? .answered : .failed))
    }

    /// The other adult taps Join: iOS accepts the share, this phone reads the family's keys and asks
    /// to join. The safety code shows once the keys are read.
    func joinFamily(name: String, deviceName: String) async -> String? {
        guard let metadata = familyActivity.invite else { return "Open the invite again, or paste its link." }
        guard vault.family?.replica == nil || vault.family?.endedNotice != nil else { return "This phone is already in a family." }
        do {
            guard let accepted = try await FamilyCloudKitTransport.accept(metadata, policy: vault.policy) else { return FamilyWords.off }
            logInvite("an invite accepted", bytes: 0, worked: true)
            var family = FamilyState.member(memberName: name, deviceName: deviceName, accountReference: accepted.account, zone: accepted.zone)
            family.sharing = vault.family?.sharing ?? FamilySharingChoices()
            familyActivity.invite = nil
            update { $0.family = family }
        } catch {
            logInvite("an invite accepted", bytes: 0, worked: false)
            return FamilyWords.words(for: error)
        }
        // The first sync reads the keys; the second sends the request sealed to them.
        await syncFamily()
        await syncFamily()
        return nil
    }
    #endif

    /// The joining person taps that the code on the other phone is the same. Only then does this
    /// phone open a key from the family.
    func confirmFamilyCode(_ code: String) async -> String? {
        await changeFamily { family in
            guard family.replica?.confirmSafetyCode(code) == true else { throw FamilyReplicaError.refused(FamilyWords.codeChanged) }
        }
    }

    /// An approved phone lets a joining device in, given the last ten digits of its code as typed
    /// here. Not through `changeFamily`, which drops a change that was refused: a wrong try is kept in
    /// the vault, so closing Inglenook doesn't give more of them, and the fifth is sent as a refusal.
    func approveFamilyJoin(_ join: FamilyPendingJoin, as approval: FamilyApproval, typed: String) async -> String? {
        guard var family = vault.family else { return FamilyWords.notInFamily }
        var refusal: String?
        do {
            try family.replica?.approve(join, as: approval, typed: typed)
        } catch {
            refusal = FamilyWords.words(for: error)
        }
        let settled = family
        update { $0.family = settled }
        if !settled.pendingJoins.contains(where: { $0.id == join.id }) { await syncFamily() }
        return refusal
    }

    func declineFamilyJoin(_ join: FamilyPendingJoin) async -> String? {
        await changeFamily { $0.replica?.decline(join) }
    }

    // MARK: People

    func addFamilyChild(name: String) async -> String? {
        await addToFamily { replica, book in try FamilyMatch.addChild(named: name, to: &replica, book: &book) }
    }

    /// Children in People who aren't in the family yet.
    var familyChildrenToOffer: [FamilyProfile] {
        guard let replica = vault.family?.replica, replica.phase == .member else { return [] }
        return FamilyMatch.childrenToOffer(profiles: vault.profiles, members: replica.members)
    }

    /// Adds those ticked, each linked to the person they are here, so nothing is asked about them after.
    func addFamilyChildren(_ ids: [FamilyProfile.ID]) async -> String? {
        await addToFamily { replica, book in try FamilyMatch.addChildren(ids, from: &book, to: &replica) }
    }

    /// A change to the family and to People together, all or nothing, then a sync so the others see it.
    private func addToFamily(_ change: (inout FamilyReplica, inout ProfileBook) throws -> Void) async -> String? {
        guard var family = vault.family, var replica = family.replica else { return FamilyWords.notInFamily }
        var book = vault.profiles
        do { try change(&replica, &book) } catch { return FamilyWords.words(for: error) }
        family.replica = replica
        update {
            $0.family = family
            $0.profiles = book
        }
        await syncFamily()
        return nil
    }

    /// Before starting or joining: this phone's person is the one picked in People, or the empty page Inglenook made takes
    /// the name typed. Returns why not, or nil.
    func sayWhoIAm(_ id: FamilyProfile.ID?, named name: String) async -> String? {
        if let id { return await chooseOwner(id) ? nil : OwnerChange.refused }
        guard let mine = vault.profiles.ownerProfile, ProfileBook.isUntouchedPlaceholder(mine) else { return nil }
        // Someone here with that name may be them or not, so nothing is renamed: the list after joining asks.
        update { _ = try? $0.renamePerson(mine.id, to: name) }
        return nil
    }

    /// One yes for the list on this phone.
    func acceptFamilyMatches(_ matches: [FamilyMatchSuggestion]) -> String? {
        var book = vault.profiles
        do { try FamilyMatch.accept(matches, in: &book) } catch { return FamilyWords.words(for: error) }
        update { $0.profiles = book }
        return nil
    }

    /// A child goes from every phone; an adult only by the organiser, and the keys change.
    func removeFromFamily(_ memberID: UUID) async -> String? {
        await changeFamily { try $0.replica?.remove(memberID) }
    }

    func changeFamilyKeys() async -> String? {
        await changeFamily { try $0.replica?.changeKeys() }
    }

    /// Each member, matched to People on this phone: never a second Ella.
    var familyMatches: [FamilyMatchSuggestion] {
        guard let replica = vault.family?.replica, replica.phase == .member else { return [] }
        return FamilyMatch.suggestions(members: replica.members, profiles: vault.profiles, me: replica.memberID)
    }

    /// The user said yes: this member is that person on this phone.
    func linkFamilyMember(_ member: FamilyMember, to profileID: FamilyProfile.ID) -> String? {
        var book = vault.profiles
        do { try FamilyMatch.link(member, to: profileID, in: &book) } catch { return FamilyWords.words(for: error) }
        update { $0.profiles = book }
        return nil
    }

    /// The user said yes: add them to People on this phone, linked.
    func addFamilyMemberToPeople(_ member: FamilyMember) -> String? {
        var book = vault.profiles
        do { try FamilyMatch.add(member, to: &book) } catch { return FamilyWords.words(for: error) }
        update { $0.profiles = book }
        return nil
    }

    // MARK: Requests

    /// "Please add this" requests waiting for this phone's adult. Each waits for a tap (rule 4).
    var familyRequests: [FamilyIncomingRequest] { vault.family?.waitingRequests(policy: vault.policy) ?? [] }

    /// The user taps Add on a request: checked again by `ActionValidator` against today's grants, as
    /// any change is, then run, then answered so the other phone sees it was added.
    func addFamilyRequest(_ id: UUID) async -> (message: String, refused: Bool) {
        guard let family = vault.family, let waiting = family.waitingRequests(policy: vault.policy).first(where: { $0.id == id }),
              let action = family.actionToConfirm(id, policy: vault.policy) else {
            return ("This can't be added now. Check that Family and the calendar or list are switched on.", true)
        }
        let item = PendingAction(action: action, summary: sentence(for: action), from: "\(waiting.fromName), in your family", proposer: .family)
        let result = await confirm(item)
        guard !result.refused else { return result }
        if let problem = await changeFamily({ try $0.replica?.answer(id, .accepted) }) { return (problem, true) }
        return result
    }

    func declineFamilyRequest(_ id: UUID) async -> String? {
        await changeFamily { try $0.replica?.answer(id, .declined) }
    }

    /// For Today's Waiting for you, once Confirm and Skip call `familyRequestAnswered`: queues each
    /// waiting request once, as from the family, so it waits there too. Not called until then, or
    /// a request confirmed on Today would be queued again.
    func queueFamilyRequests() {
        for waiting in familyRequests where !pending.contains(where: { $0.action.id == waiting.id }) {
            pending.append(PendingAction(action: waiting.action, summary: sentence(for: waiting.action),
                                         from: "\(waiting.fromName), in your family", proposer: .family))
        }
    }

    /// Records the answer after Today's Confirm or Skip on a request from the family, so it isn't
    /// queued again and the other phone sees it.
    func familyRequestAnswered(_ item: PendingAction, accepted: Bool) {
        guard item.proposer == .family else { return }
        Task { _ = await changeFamily { try $0.replica?.answer(item.action.id, accepted ? .accepted : .declined) } }
    }

    // MARK: Meals

    /// Switches sharing the meal week on or off on this phone, then syncs. On takes in the family's
    /// meals and adds this phone's others.
    func setFamilyMeals(_ on: Bool) async {
        guard vault.family?.replica != nil else { return }
        update { $0.family?.setSharingMeals(on) }
        await syncFamily()
    }

    /// A brain changed the meals under "Allow and tell me" (or on a tap of Confirm): what changed
    /// waits for the user's Share before the family sees it (rule 4).
    func holdFamilyMeals(from old: MealBook) {
        guard vault.family?.sharing.meals == true else { return }
        let new = vault.meals
        let people = FamilyMealPeople(vault.profiles)
        update { $0.family?.holdMealChanges(from: old, to: new, people: people) }
    }

    /// The user taps Share on the meals a brain changed.
    func shareHeldFamilyMeals() async {
        let book = vault.meals
        let people = FamilyMealPeople(vault.profiles)
        var keptBack: [String] = []
        update { keptBack = $0.family?.shareHeldMeals(book, people: people) ?? [] }
        familyActivity.mealsKeptBack = keptBack
        await syncFamily()
    }

    // MARK: The family's voice

    /// The voice the organiser could share: the one Inglenook reads with on this phone. Nil off the
    /// organiser's phone, or when one of Apple's voices reads.
    var familyVoiceToShare: MadeVoice? {
        guard let family = vault.family, family.isOrganiser, family.phase == .member else { return nil }
        return vault.voice.readingVoice(language: VoiceLibrary.language)
    }

    /// The voice the organiser shares now, if any.
    var familyVoiceShared: SharedVoicePick? { vault.family?.replica?.myVoicePick }

    /// The organiser taps Share with the family. A voice made from a recording is refused at the gate.
    func shareFamilyVoice() async -> String? {
        guard let voice = familyVoiceToShare else { return FamilyWords.notInFamily }
        return await changeFamily { try $0.replica?.shareVoice(voice) }
    }

    func stopSharingFamilyVoice() async -> String? {
        await changeFamily { try $0.replica?.stopSharingVoice() }
    }

    /// The organiser's voice, offered here until the user answers it.
    var familyVoiceOffer: FamilyVoiceOffer? { vault.family?.voiceOffer(current: vault.voice) }

    /// The user taps Use this voice: only now does the voice on this phone change (rule 4). A pack this
    /// phone hasn't got says so and changes nothing, and the offer stays.
    func useFamilyVoice(_ offer: FamilyVoiceOffer) -> String? {
        var voice = vault.voice
        let result = voice.use(offer)
        guard case .applied = result else { return result.message }
        update { vault in
            vault.voice = voice
            vault.family?.answerVoiceOffer(offer)
        }
        return nil
    }

    /// Not now: it isn't offered again until the organiser changes their voice.
    func declineFamilyVoice(_ offer: FamilyVoiceOffer) {
        update { $0.family?.answerVoiceOffer(offer) }
    }

    // MARK: Conversations

    /// Whether Past conversations offers Share with the family: in a family, and keeping conversations.
    var maySharePastConversations: Bool {
        vault.family?.phase == .member && vault.family?.endedNotice == nil && vault.app.keepConversations != .untilLock
    }

    /// The other adults, for "something Alex can't see".
    var familyOtherAdults: String {
        let names = (vault.family?.replica?.adults ?? []).filter { $0.id != vault.family?.replica?.memberID }.map(\.name)
        guard let last = names.last else { return "the other adult" }
        return names.count == 1 ? last : names.dropLast().joined(separator: ", ") + " and " + last
    }

    /// The check before a past conversation is shared: which turns name something the other adult
    /// can't see. Read on this device from what it holds now, and never sent.
    func familyConversationCheck(_ id: PastConversation.ID) -> FamilyConversationCheck? {
        guard maySharePastConversations, let past = vault.conversations.conversation(id), past.family == nil else { return nil }
        let things = FamilyConversationCheck.privateThings(events: events, reminders: reminders,
                                                           sharedTags: vault.family?.replica?.personTags ?? [],
                                                           onlyMe: vault.onlyMe, gifts: vault.gifts, collections: vault.collections.collections)
        return FamilyConversationCheck(past.thread, privateThings: things, home: [vault.travel.home?.name].compactMap { $0 })
    }

    /// The user chose how to share it, after seeing the check. Sharing leaves the device, so it is
    /// only ever this tap (rule 4).
    func shareConversation(_ id: PastConversation.ID, check: FamilyConversationCheck,
                           choice: FamilyConversationCheck.Choice) async -> String? {
        guard let me = vault.family?.replica?.memberID else { return FamilyWords.notInFamily }
        guard let shared = check.shared(choice, from: me) else {
            return choice == .cancel ? nil : "There's nothing left to share."
        }
        if let problem = await changeFamily({ try $0.replica?.shareConversation(shared) }) { return problem }
        let now = Date()
        update { vault in
            if choice == .shareAll {
                vault.conversations.markShared(id, as: shared, now: now)
            } else {
                vault.conversations.addShared(shared, keep: vault.app.keepConversations, now: now)
            }
        }
        return nil
    }

    /// Deletes a past conversation. One of the family's also goes from iCloud, so a phone that hasn't
    /// fetched it never will; phones that have it keep theirs.
    func deletePastConversation(_ id: PastConversation.ID) {
        let shared = vault.conversations.familyIDs(of: [id])
        update { $0.conversations.delete(id, now: Date()) }
        guard !shared.isEmpty, vault.family?.phase == .member else { return }
        Task { _ = await changeFamily { family in for id in shared { try family.replica?.takeBackConversation(id) } } }
    }

    // MARK: Leaving

    /// Leaves the family, or on the organiser's phone stops it for everyone. The screen shows
    /// `FamilyRules.removeWarning` or `FamilyRules.stopWarning` first.
    func leaveFamily() async -> String? {
        guard state == .unlocked, var family = vault.family,
              let transport = FamilyCloudKitTransport.make(policy: vault.policy, for: family) else { return FamilyWords.off }
        await stopFamilyChatNotice()
        do {
            let report = try await family.leave(over: transport)
            if let line = report.sentLog(at: Date()) { recordSend(line) }
        } catch {
            return FamilyWords.words(for: error)
        }
        update {
            $0.family = family
            $0.settleFamilyAIKey()
        }
        return nil
    }

    /// The family's space in iCloud has gone, and the user chose not to wait for it: what was shared goes
    /// from this phone now.
    func clearGoneFamily() {
        update {
            $0.family?.clearGoneSpace()
            $0.settleFamilyAIKey()
        }
    }

    /// The user has read why this phone is out of the family: everything of the family's goes,
    /// including the conversations the others shared.
    func forgetEndedFamily() {
        // First, so a setting of the family's gives way to this phone's own.
        settleFamilySettings()
        update { vault in
            vault.family = nil
            vault.stepsTogether = .off
            vault.settleFamilyAIKey()
            vault.conversations.leftFamily()
        }
    }
}

/// The Family screens' words.
enum FamilyWords {
    static let off = "Family is switched off. Switch it on first."
    static let offline = "Inglenook can't reach iCloud just now. What's waiting is sent next time."
    static let notInFamily = "This phone isn't in a family."
    static let codeChanged = "The code isn't the same, or the family's keys changed since it was shown. Don't join: ask the other person to check, and try again."

    static func words(for error: Error) -> String {
        switch error {
        case FamilyReplicaError.refused(let words), FamilyReplicaError.notReady(let words): return words
        case let trouble as FamilyInviteTrouble: return trouble.words
        case FamilyTransportError.offline: return offline
        case FamilyTransportError.familyEnded: return "The family isn't there any more."
        case FamilyTransportError.needsVerification: return FamilyRules.verificationNotice
        case let error as ProfileError: return error.localizedDescription
        default: return "That didn't work. Try again in a moment."
        }
    }
}

#if DEBUG
/// "-InglenookInviteTrouble signInAgain" beside "-InglenookSeedBoard" and "-InglenookSeedSteps", which has Sam's family:
/// Invite an adult is answered with that `FamilyInviteTrouble`, and iCloud isn't asked. In a UI test only.
enum FamilyInviteSeed {
    static let trouble: FamilyInviteTrouble? = {
        let arguments = ProcessInfo.processInfo.arguments
        guard let flag = arguments.firstIndex(of: "-InglenookInviteTrouble"), flag + 1 < arguments.count else { return nil }
        return FamilyInviteTrouble(rawValue: arguments[flag + 1])
    }()
}
#endif
