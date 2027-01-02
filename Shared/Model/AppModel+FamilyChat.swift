import Foundation
import InglenookCore
import Observation
#if os(iOS)
import UIKit
#endif

// The family's chat on this device (Michael, 26 and 30 Dec 2026), switched off with the rest of Family in this build.
// What a chat is, and every rule about it, is plain code in `FamilyChat`, `FamilyChatBook` and `FamilyChatRules`; this
// writes in it, asks a brain when the person does, and adds what they tap.
//
// Asking goes the way every question does, from the phone of the person who asks: their brain, their consent sheet, their
// levels, the shield, their limits and the Sent log (rules 1 and 8). Only what goes is different: the chat, and what the
// family's own records say both adults have. Whatever comes back waits for a tap here, whatever the grants say (rule 4).

/// What the chat's screens show that isn't kept: who is being answered, why something didn't go, and which sheet to
/// open. In memory only, and gone with a lock.
@MainActor @Observable
final class FamilyChatDesk {
    static let shared = FamilyChatDesk()

    /// A conversation about to become a chat, while its owner looks over what the others will see.
    struct Starting: Identifiable {
        let id = UUID()
        let thread: KeptThread
        let check: FamilyConversationCheck
    }

    var starting: Starting?
    /// The chat to show over whatever is in front, or all of them for nil. Set by a tap on the notice, which may come
    /// before Inglenook is unlocked.
    var opened: Opened?
    /// Chats where an answer is on its way.
    fileprivate(set) var answering: Set<FamilyChat.ID> = []
    /// One plain line under a chat, for this phone's eyes only.
    var notes: [FamilyChat.ID: String] = [:]
    /// Changes an answer proposed that wait for a tap here.
    fileprivate(set) var proposed: [FamilyChat.ID: [AppModel.PendingAction.ID]] = [:]
    /// The person asked their own brain, and hasn't said yet that the chat may go to that company.
    fileprivate(set) var wantsYes: [FamilyChat.ID: ChatRecipient] = [:]
    /// Companies put off with Not now, until the next unlock.
    fileprivate var putOff: [FamilyChat.ID: Set<ChatRecipient>] = [:]
    /// Goes up each time iCloud says something was written, so an open chat looks at once.
    var bells = 0
    /// iOS wouldn't let this build be woken by iCloud.
    var noticeProblem: String?

    struct Opened: Identifiable, Equatable {
        var chat: FamilyChat.ID?
        var id: String { chat?.uuidString ?? "all" }
    }

    /// Everything goes at a lock, but for a tap on the notice that is still to be answered.
    func clear() {
        starting = nil
        answering = []
        notes = [:]
        proposed = [:]
        wantsYes = [:]
        putOff = [:]
    }
}

extension AppModel {
    var familyChatDesk: FamilyChatDesk { .shared }

    // MARK: Switching it on

    /// Whether this phone may have the chat at all: a grown-up's own device, in a family, in a build that lets families sync.
    var mayUseFamilyChat: Bool {
        guard state == .unlocked, isGrownUpsDevice, FamilyState.mayUseICloud(policy: vault.policy), let family = vault.family else { return false }
        return family.phase == .member && family.endedNotice == nil && family.replica?.me?.isChild == false
    }

    /// Whether the chat is on here, and there is somewhere to keep it.
    var familyChatOn: Bool { mayUseFamilyChat && vault.family?.sharing.chat == true && vault.app.keepConversations != .untilLock }

    /// The chats, the last one written in first.
    var familyChats: [FamilyChat] { familyChatOn ? vault.family?.chats ?? [] : [] }

    func familyChat(_ id: FamilyChat.ID) -> FamilyChat? { familyChatOn ? vault.family?.replica?.chat(id) : nil }

    func setFamilyChat(_ on: Bool) async {
        guard vault.family?.replica != nil, !on || mayUseFamilyChat else { return }
        let mark = openMark
        if !on { await stopFamilyChatNotice() }
        guard stillOpen(mark) else { return }
        update { $0.family?.setSharingChat(on) }
        syncLockScreenFile()
        await syncFamily()
    }

    /// Family is about to be switched off on this phone. The chats go from it, since nothing would show them, and stay on
    /// the others. One last sync sends what was taken back.
    func familyChatGoesWithFamily() async {
        guard vault.family?.sharing.chat == true else { return }
        let mark = openMark
        await stopFamilyChatNotice()
        guard stillOpen(mark) else { return }
        update { $0.family?.setSharingChat(false) }
        await syncFamily()
    }

    /// At each unlock, on coming to the foreground and when Keep conversations for changes: chats whose time is up go, and
    /// all of them go from a phone that may not have them.
    func settleFamilyChat() {
        guard state == .unlocked, var family = vault.family, family.sharing.chat else { return }
        if !isGrownUpsDevice || vault.app.keepConversations == .untilLock {
            Task { await stopFamilyChatNotice() }
            family.setSharingChat(false)
        } else {
            family.replica?.tidyChats()
        }
        guard family != vault.family else { return }
        let settled = family
        update { $0.family = settled }
        syncLockScreenFile()
    }

    // MARK: The notice while locked

    /// "New message in your family chat", and nothing else. iOS asks about notifications the first time.
    func setFamilyChatNotice(_ on: Bool) async {
        guard familyChatOn || !on else { return }
        let mark = openMark
        if on, !isUITest { _ = await BriefingScheduler.requestPermission() }
        guard stillOpen(mark) else { return }
        if !on { await stopFamilyChatNotice() }
        guard stillOpen(mark) else { return }
        update { $0.family?.chatNotice = on }
        syncLockScreenFile()
        await settleFamilyChatNotice()
    }

    /// Asks iCloud to wake this account's phones when something is written in the chat, once it is wanted, or to stop.
    /// CloudKit makes the request itself, so a line is how it is listed (rule 1).
    func settleFamilyChatNotice() async {
        #if os(iOS)
        guard state == .unlocked, !isUITest, let family = vault.family else { return }
        let wants = family.wantsChatNotice && familyChatOn
        // Each launch, as Apple asks: the way to this phone can change.
        if wants { UIApplication.shared.registerForRemoteNotifications() }
        guard wants != family.chatNoticeAsked, let transport = FamilyCloudKitTransport.make(policy: vault.policy, for: family) else { return }
        await askForChatNotice(wants, over: transport)
        #endif
    }

    /// Before the chat, or Family itself, is switched off or left: afterwards this phone has no way to ask.
    func stopFamilyChatNotice() async {
        #if os(iOS)
        FamilyChatNotifier.clear()
        guard state == .unlocked, !isUITest, let family = vault.family, family.chatNoticeAsked,
              let transport = FamilyCloudKitTransport.make(policy: vault.policy, for: family) else { return }
        await askForChatNotice(false, over: transport)
        #endif
    }

    #if os(iOS)
    private func askForChatNotice(_ on: Bool, over transport: FamilyCloudKitTransport) async {
        let mark = openMark
        var worked = true
        do { try await transport.setChatNotice(on) } catch { worked = false }
        recordSend(EgressRecord(host: FamilySync.host, purpose: on ? "Family: asked to be told of a new message" : "Family: asked not to be told of new messages",
                                sources: [.family], bytesSent: 0, outcome: worked ? .answered : .failed))
        guard worked, stillOpen(mark) else { return }
        update { $0.family?.chatNoticeAsked = on }
    }
    #endif

    // MARK: Writing in one

    /// Changes the chats on this phone at once, then sends them. Returns why not, in words for the screen, or nil.
    @discardableResult
    private func changeChats(sends: Bool = true, _ change: (inout FamilyReplica) throws -> Void) -> String? {
        guard familyChatOn, var family = vault.family, var replica = family.replica else { return FamilyChatWords.off }
        do { try change(&replica) } catch { return FamilyWords.words(for: error) }
        family.replica = replica
        let changed = family
        update { $0.family = changed }
        if sends, !isUITest { Task { await syncFamily() } }
        return nil
    }

    /// What must not be written, from what this phone holds now (`FamilyChatRules.kept`).
    private func chatRefusal(_ words: [String]) -> String? {
        let things = FamilyChatRules.kept(events: events, reminders: reminders, onlyMe: vault.onlyMe, gifts: vault.gifts,
                                          collections: vault.collections.collections, adults: vault.family?.replica?.adults ?? [], profiles: vault.profiles)
        return words.lazy.compactMap { FamilyChatRules.refusal(of: $0, kept: things) }.first
    }

    /// Starts an empty one with a first message. Returns the chat, or why not.
    func startFamilyChat(with words: String) -> Result<FamilyChat.ID, FamilyChatProblem> {
        if let refusal = chatRefusal([words]) { return .failure(FamilyChatProblem(words: refusal)) }
        var started: FamilyChat.ID?
        let keep = vault.app.keepConversations
        let problem = changeChats { replica in
            let id = try replica.startChat(title: words, keep: keep)
            try replica.say(words, in: id)
            started = id
        }
        guard let started, problem == nil else { return .failure(FamilyChatProblem(words: problem ?? FamilyChatWords.gone)) }
        askIfCalled(words, in: started)
        return .success(started)
    }

    /// Posts what was typed: an option when it starts with "option:", or a message. Inglenook answers only one that calls
    /// it by name. Returns why it wasn't sent, or nil.
    func say(_ words: String, inFamilyChat id: FamilyChat.ID) -> String? {
        if let draft = ChatOptionDraft.typed(words) { return addOption(draft, to: id) }
        if let refusal = chatRefusal([words]) { return refusal }
        if let problem = changeChats({ try $0.say(words, in: id) }) { return problem }
        familyChatDesk.notes[id] = nil
        askIfCalled(words, in: id)
        return nil
    }

    private func askIfCalled(_ words: String, in id: FamilyChat.ID) {
        guard let question = FamilyChatRules.question(in: words, name: vault.app.assistantName) else { return }
        Task { await askInFamilyChat(id, question: question) }
    }

    /// The Ask button: posts what was typed, if anything, and asks about it, or about the last message.
    func ask(_ words: String, inFamilyChat id: FamilyChat.ID) -> String? {
        let typed = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty else {
            Task { await askInFamilyChat(id, question: nil) }
            return nil
        }
        if let refusal = chatRefusal([typed]) { return refusal }
        if let problem = changeChats({ try $0.say(typed, in: id) }) { return problem }
        let question = FamilyChatRules.question(in: typed, name: vault.app.assistantName) ?? typed
        Task { await askInFamilyChat(id, question: question) }
        return nil
    }

    func addOption(_ draft: ChatOptionDraft, to id: FamilyChat.ID) -> String? {
        if let refusal = chatRefusal(draft.texts) { return refusal }
        return changeChats { try $0.addOption(draft, in: id) }
    }

    func setView(of option: FamilyChat.Option.ID, in id: FamilyChat.ID, likes: Bool?) -> String? {
        changeChats { try $0.setView(of: option, in: id, likes: likes) }
    }

    func choose(_ option: FamilyChat.Option.ID?, in id: FamilyChat.ID) -> String? {
        changeChats { replica in
            if let option { try replica.choose(option, in: id) } else { replica.unchoose(in: id) }
        }
    }

    func takeBack(_ entry: UUID, from id: FamilyChat.ID) -> String? {
        changeChats { try $0.takeBackFromChat(entry, in: id) }
    }

    func deleteFamilyChat(_ id: FamilyChat.ID) {
        changeChats { $0.deleteChat(id) }
        familyChatDesk.notes[id] = nil
        familyChatDesk.proposed[id] = nil
    }

    func keepFamilyChat(_ id: FamilyChat.ID, for keep: ConversationKeep) -> String? {
        changeChats { try $0.keepChat(id, for: keep) }
    }

    /// The person is looking at it. Nothing is told to anyone: there is no "seen".
    func readFamilyChat(_ id: FamilyChat.ID) {
        #if os(iOS)
        FamilyChatNotifier.clear()
        #endif
        guard familyChat(id)?.hasNew == true else { return }
        changeChats(sends: false) { $0.readChat(id) }
    }

    // MARK: From a conversation

    var mayAskTheOthers: Bool { familyChatOn && (vault.family?.replica?.adults.count ?? 0) > 1 }

    /// The conversation on screen, or one from Past conversations, with what the others can't see in it, to look over before
    /// it becomes a chat. Nil when there is nothing in it yet.
    func startingFamilyChat(past id: PastConversation.ID? = nil) -> FamilyChatDesk.Starting? {
        guard mayAskTheOthers else { return nil }
        let found = if let id { vault.conversations.conversation(id)?.thread } else { packKeptThread() }
        guard let thread = found, !thread.exchanges.isEmpty else { return nil }
        let things = FamilyConversationCheck.privateThings(events: events, reminders: reminders, sharedTags: vault.family?.replica?.personTags ?? [],
                                                           onlyMe: vault.onlyMe, gifts: vault.gifts, collections: vault.collections.collections)
        let check = FamilyConversationCheck(thread, privateThings: things, home: [vault.travel.home?.name].compactMap { $0 })
        return FamilyChatDesk.Starting(thread: thread, check: check)
    }

    /// The person chose what goes, after seeing what the others can't. Only ever this tap (rule 4).
    func startFamilyChat(from starting: FamilyChatDesk.Starting, choice: FamilyConversationCheck.Choice) -> Result<FamilyChat.ID, FamilyChatProblem> {
        guard let carried = FamilyChatRules.carried(starting.thread, check: starting.check, choice: choice) else {
            return .failure(FamilyChatProblem(words: FamilyChatWords.nothingLeft))
        }
        // The first of them is its title too.
        if let refusal = chatRefusal(carried.map(\.text)) { return .failure(FamilyChatProblem(words: refusal)) }
        var started: FamilyChat.ID?
        let keep = vault.app.keepConversations
        let problem = changeChats { started = try $0.startChat(from: carried, keep: keep) }
        guard let started, problem == nil else { return .failure(FamilyChatProblem(words: problem ?? FamilyChatWords.gone)) }
        return .success(started)
    }

    /// "Ask Robin too", said or typed in the conversation, before anything else reads it. True when it was that.
    func asksTheOthers(_ asked: String, spoken: Bool) -> Bool {
        guard mayAskTheOthers, let family = vault.family?.replica else { return false }
        let others = family.adults.filter { $0.id != family.memberID }.map(\.name)
        switch FamilyChatAsk.read(asked, others: others) {
        case .askToo?:
            // With nothing said yet there is nothing to look over, only a chat to start.
            if let starting = startingFamilyChat() { familyChatDesk.starting = starting } else { familyChatDesk.opened = FamilyChatDesk.Opened(chat: nil) }
        case .open?: familyChatDesk.opened = FamilyChatDesk.Opened(chat: nil)
        case nil: return false
        }
        if spoken { AnswerSpeaker.shared.speak("It's on the screen for you to look over.", voice: vault.voice, plainly: true) }
        return true
    }

    // MARK: Who has agreed

    /// Where this phone's adult is to be asked about, in this chat.
    func companiesToAgree(in chat: FamilyChat) -> [ChatRecipient] {
        let mine = familyChatDesk.wantsYes[chat.id].map { [$0] } ?? []
        let off = familyChatDesk.putOff[chat.id] ?? []
        return (mine + chat.askedOfMe.filter { !mine.contains($0) }).filter { !chat.hasAgreed(to: $0) && !off.contains($0) }
    }

    func agree(to company: ChatRecipient, in id: FamilyChat.ID, _ yes: Bool = true) -> String? {
        if familyChatDesk.wantsYes[id] == company { familyChatDesk.wantsYes[id] = nil }
        return changeChats { try $0.agree(to: company, in: id, yes) }
    }

    func putOffAgreeing(to company: ChatRecipient, in id: FamilyChat.ID) {
        familyChatDesk.putOff[id, default: []].insert(company)
        if familyChatDesk.wantsYes[id] == company { familyChatDesk.wantsYes[id] = nil }
    }

    // MARK: Asking

    /// Inglenook answers in the chat, because this phone's adult asked it to.
    /// - Parameter question: what they asked, as their own words. Nil for the last message, whoever wrote it.
    private func askInFamilyChat(_ id: FamilyChat.ID, question: String?) async {
        guard let chat = familyChat(id), !familyChatDesk.answering.contains(id) else { return }
        familyChatDesk.answering.insert(id)
        familyChatDesk.notes[id] = nil
        defer { familyChatDesk.answering.remove(id) }
        let mark = openMark
        var settings = brain(for: .ask)
        var why: String?
        switch FamilyChatRules.answerer(for: settings, in: chat, onDeviceReady: canRun(.onDevice)) {
        case .brain: break
        case .onDeviceInstead(let line):
            why = line
            askForYes(to: chat.recipient(for: settings), in: chat)
            settings = .onDevice
        case .waits(let line):
            askForYes(to: chat.recipient(for: settings), in: chat)
            familyChatDesk.notes[id] = line
            return
        }
        do {
            let answer = try await familyChatAnswer(in: id, question: question, with: settings)
            guard stillOpen(mark), familyChat(id) != nil else { return }
            var problem = chatRefusal([answer.reply]).map { _ in FamilyChatWords.answerKeptBack }
            if problem == nil {
                let kind = answer.brain
                problem = changeChats { try $0.say(answer.reply, in: id, isAnswer: true, brain: kind) }.map { _ in FamilyChatWords.answerKeptBack }
            }
            let refused = queue(answer.actions, from: chat, by: answer.brain)
            familyChatDesk.notes[id] = problem ?? refused ?? why ?? (answer.leftOut ? FamilyChatWords.leftOut : nil)
        } catch {
            guard stillOpen(mark) else { return }
            familyChatDesk.notes[id] = error is ConsentError ? error.localizedDescription
                : error is FamilyReplicaError ? FamilyWords.words(for: error) : BrainRouting.reason(error, brain: settings)
        }
    }

    private func askForYes(to company: ChatRecipient, in chat: FamilyChat) {
        guard !chat.hasAgreed(to: company) else { return }
        familyChatDesk.putOff[chat.id]?.remove(company)
        familyChatDesk.wantsYes[chat.id] = company
    }

    /// One question to one brain: the limits, the consent sheet, the shield, then the send, as `ask` does them.
    private func familyChatAnswer(in id: FamilyChat.ID, question: String?, with chosen: BrainSettings) async throws -> (reply: String, actions: [ProposedAction], brain: BrainKind, leftOut: Bool) {
        let mark = openMark
        try checkReady(chosen)
        try await requireConsent(from: .ask, settings: chosen)
        guard stillOpen(mark) else { throw LockedMeanwhile() }
        let said = familyChat(id)?.messages.reduce(0) { $0 + $1.text.count } ?? 0
        let settings = try await agreeCost(chosen, CostEstimate.question(characters: said), onDevice: true)
        guard stillOpen(mark) else { throw LockedMeanwhile() }
        // Read again: something may have been written, or a yes taken back, while the sheets were up.
        guard let chat = familyChat(id), let family = vault.family else { throw FamilyReplicaError.refused(FamilyChatWords.gone) }
        let kind = settings.kind, recipient = chat.recipient(for: settings), heard = chat.heard(by: recipient)
        guard chat.mayGo(to: recipient) else { throw FamilyReplicaError.refused(FamilyChatWords.yesTakenBack) }
        guard let told = FamilyChatRules.told(question, in: chat, family: family, policy: vault.policy, brain: recipient, now: Date(), calendar: .current)
        else { throw FamilyReplicaError.refused(chat.leavesOut(for: recipient) ? FamilyChatWords.leftOut : FamilyChatWords.gone) }
        // Looked at again just before it goes: a yes may be taken back while the words are being checked.
        func checkStillAgreed() throws {
            guard familyChat(id)?.stillMayGo(to: recipient, heard: heard) == true else { throw FamilyReplicaError.refused(FamilyChatWords.yesTakenBack) }
        }

        // The other adults' names go as labels too, whether or not they are in People here.
        let names = NameMask.namesAreSwapped(for: kind, policy: vault.policy)
            ? NameMask(profiles: vault.profiles, people: vault.people + told.names, visitors: vault.visitors.people.map(\.name)) : nil
        var shielded: CloudShielded?
        if var shield = vault.cloudShield(for: kind) {
            shield.names = names
            let clean = try await askShield(shield, for: nil).clean(told.words, model: shieldStep)
            guard stillOpen(mark) else { throw LockedMeanwhile() }
            try await showStandIn(clean, from: .ask, to: settings)
            shielded = clean
        }
        let words = shielded?.words ?? told.words
        let system = [names?.masking(told.system) ?? told.system, shielded?.note].compactMap { $0 }.joined(separator: "\n\n")
        let user = PromptBuilder.user(question: words.question, context: words.items, history: kind.runsOnAppleModels ? words.history : [])
        let sources = Array(Set(ContextGate.sources(of: words.items) + [.family])).sorted { $0.rawValue < $1.rawValue }
        let purpose = "Family chat", plain = BrainFeature.ask.purpose

        var reply: BrainReply
        switch kind {
        case .onDevice:
            guard OnDeviceBrain.isAvailable else { throw BrainError.unreadableResponse(OnDeviceBrain.unavailableReason) }
            reply = try await OnDeviceBrain.reply(system: system, user: user)
        case .privateCloud:
            guard PrivateCloudBrain.isAvailable else { throw BrainError.unreadableResponse(PrivateCloudBrain.unavailableReason) }
            try checkConsentStillCovers(settings)
            try checkStillAgreed()
            let record = EgressRecord(host: BrainKind.privateCloudDestination, purpose: purpose, sources: sources, bytesSent: (system + user).utf8.count,
                                      removed: shielded?.removed)
            reply = try await logged(record, plainPurpose: plain) { try await PrivateCloudBrain.reply(system: system, user: user) }
        case .claude, .openAI, .gemini, .ollama:
            let request = try BrainRequest.make(settings: settings, apiKey: vault.brainKey(for: kind), system: system, user: user, history: words.history)
            try checkConsentStillCovers(settings)
            try checkStillAgreed()
            // This brain's host and no other's (rule 2).
            let networkGuard = vault.networkGuard(sendingTo: settings)
            let record = EgressRecord(host: request.url?.host ?? "", purpose: purpose, sources: sources, bytesSent: request.httpBody?.count ?? 0,
                                      removed: shielded?.removed)
            let sent = try await logged(record, plainPurpose: plain) { try await counted(request, networkGuard: networkGuard, for: CostFeature(.ask)) }
            reply = BrainReply.parse(try BrainRequest.text(from: sent.data, kind: kind))
            if BrainRequest.wasCutOff(sent.data, kind: kind) { reply.reply = CutOffReply.words(reply.reply) }
        }
        guard stillOpen(mark) else { throw LockedMeanwhile() }
        reply = reply.unmasking(FamilyChatRules.restoring(shielded, names: names, told: told))
        let readable = reply.readable(shown: words.items)
        let text = readable.isEmpty ? "No answer." : String(readable.prefix(SharedChatMessage.maxLength))
        return (text, FamilyChatRules.proposed(in: reply).map(vault.profiles.resolvingLabels(in:)), kind, chat.leavesOut(for: recipient))
    }

    /// Each change waits for this phone's adult, on this phone alone. None ever runs by itself: another adult's words are
    /// behind it (rule 4). Returns why one was refused, if one was.
    private func queue(_ actions: [ProposedAction], from chat: FamilyChat, by kind: BrainKind) -> String? {
        let proposer: Proposer = kind.leavesDevice ? .cloudBrain : .onDeviceBrain
        var refused: String?
        for action in ProposedDate.sorted(actions) {
            switch ActionValidator.decide(action, policy: vault.policy, from: proposer) {
            case .run, .runAndTell, .needsConfirmation:
                switch summary(for: action, askedBy: "The AI") {
                case .success(let words):
                    let item = PendingAction(action: action, summary: words, from: "your family chat", proposer: proposer, by: kind.name)
                    pending.append(item)
                    familyChatDesk.proposed[chat.id, default: []].append(item.id)
                case .failure(let refusal): refused = refusal.reason
                }
            case .denied(let reason): refused = reason
            }
        }
        return refused.map { "A change wasn't put down: \($0)." }
    }

    /// The changes from this chat that still wait.
    func waiting(in chat: FamilyChat.ID) -> [PendingAction] {
        (familyChatDesk.proposed[chat] ?? []).compactMap { id in pending.first { $0.id == id } }
    }

    // MARK: "We're getting this one"

    /// What was chosen, on this person's own shopping list. Said back in a line.
    func addToShopping(_ option: FamilyChat.Option) -> String {
        addToShoppingList([option.name]).isEmpty ? "On your shopping list." : "It was on your shopping list already."
    }

    /// The same, as something wanted in one of this person's collections.
    func add(_ option: FamilyChat.Option, toCollection id: ItemCollection.ID) -> String {
        guard let collection = vault.collections.collections.first(where: { $0.id == id }) else { return "That collection isn't here any more." }
        guard collection.item(matching: option.name) == nil else { return "It's in \(collection.name) already." }
        guard collection.items.count < ItemCollection.maxItems else { return "\(collection.name) is full." }
        var changed = collection
        changed.items.append(CollectionItem(name: option.name, pricePence: GiftPrice.pence(in: option.price), state: .want))
        update { $0.collections.update(changed) }
        return "In \(collection.name), as something you want."
    }

    /// The same, as a reminder with no date, on this person's usual list.
    func remind(about option: FamilyChat.Option) -> String {
        do {
            return try saveReminder(ReminderDraft(title: "Get \(option.name)"), listID: nil)
        } catch {
            return error.localizedDescription
        }
    }
}

/// Why a chat couldn't be started, in words for the screen.
struct FamilyChatProblem: Error { let words: String }
