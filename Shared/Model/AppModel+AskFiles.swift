import Foundation
import InglenookCore
import PDFKit

// Pictures and files in an everyday question (Michael, 31 Dec 2026). Each is read and checked on this device as it is
// added, and nothing goes until Send or the spoken question itself. A face, a page of writing or a file waits for a yes
// first, as other high-risk questions do (`EverydayRisk`). They go to Claude's everyday lane, which is told nothing of
// the family's, with no web search. What may go by what was found in it is `PictureRule`'s. See `AskAttachment`.
extension AppModel {
    /// Pictures and files go to Claude only, on their own key or the family's.
    var picturesGoToClaude: Bool { picturesMayGo(to: brain(for: .ask)) }

    private func picturesMayGo(to settings: BrainSettings) -> Bool {
        settings.kind == .claude && (vault.brainKey(for: .claude) != nil || vault.asksBeforeFamilyKey(.claude))
    }

    /// Nobody has said this is an adult's device, so no picture with anything found in it goes, and no file.
    var picturesAreAChilds: Bool { !vault.isAnAdultsPhone }

    /// Why pictures have nowhere to go. A child is never sent to buy a key.
    var noClaudeWords: String { picturesAreAChilds ? PictureRule.needsGrownUp : AskAttachments.notClaude }

    /// Why these can't go, as things stand now, or nil when they can go or only want a yes.
    func pictureStop(_ files: [AskAttachment]) -> String? {
        let isChild = picturesAreAChilds
        guard case .stops = PictureRule.standing(files, isChild: isChild) else { return nil }
        return files.lazy.compactMap { PictureRule.stopWords($0, isChild: isChild) }.first ?? AskAttachmentStop.notChecked.words
    }

    /// Whether one may be added now. Says why not where the switch is on and the family's key hasn't been agreed to yet.
    func mayAddAskFile() -> Bool {
        if vault.isOn(.askPictures) { return true }
        if vault.policy.allows(.read, on: .askPictures), vault.asksBeforeFamilyKey(.claude) { askFiles.note = AskAttachments.agreeFirst }
        return false
    }

    func setAskPictures(_ on: Bool) async {
        await setGrant(Grant(access: on ? .read : .off), for: .askPictures)
        if !on { askFiles.clear() }
    }

    // MARK: Adding

    /// A photo just taken, chosen, pasted or dropped. Only the drawing made from it is held on to.
    func addAskPicture(_ photo: Data) async {
        guard state == .unlocked, mayAddAskFile() else { return }
        if let refusal = AskAttachments.refusesPicture(with: askFiles.attachments) {
            askFiles.note = refusal
            return
        }
        let desk = askFiles, turn = desk.turn
        desk.isAChilds = { [weak self] in self?.picturesAreAChilds ?? true }
        desk.busy += 1
        defer { if turn == desk.turn { desk.busy -= 1 } }
        guard let whole = await FoodPhotoOnDevice.redraw(photo), let made = await lookedAt(whole, crop: .whole) else {
            if turn == desk.turn { desk.note = AskAttachments.unreadable }
            return
        }
        guard state == .unlocked, turn == desk.turn, AskAttachments.refusesPicture(with: desk.attachments) == nil else { return }
        desk.note = nil
        desk.files.append(AskFilesDesk.File(attachment: made.attachment, whole: whole, shown: made.shown, name: "Picture"))
    }

    /// Cuts a picture down to the part kept, and checks what is left.
    /// - Parameter showingFaces: an adult's tap on Leave the face showing. They are still asked before it goes.
    func cropAskPicture(_ id: UUID, to crop: CropBox, showingFaces: Bool = false) async {
        let desk = askFiles, turn = desk.turn
        guard let whole = desk.files.first(where: { $0.id == id })?.whole else { return }
        desk.busy += 1
        defer { if turn == desk.turn { desk.busy -= 1 } }
        let showsFaces = showingFaces && !picturesAreAChilds
        let made = await lookedAt(whole, crop: crop, id: id, showingFaces: showsFaces)
        guard state == .unlocked, turn == desk.turn, let index = desk.files.firstIndex(where: { $0.id == id }) else { return }
        guard let made else {
            desk.note = AskAttachments.unreadable
            return
        }
        desk.files[index].attachment = made.attachment
        desk.files[index].shown = made.shown
        desk.files[index].crop = crop
        desk.files[index].showsFaces = showsFaces
        desk.files[index].isSent = false
        desk.approval.forget(id)
        desk.waiting = nil
    }

    /// Crop it, from the question that waits: the words go back in the box, and the new picture is looked at afresh.
    func cropBeforeSending(_ id: UUID, to crop: CropBox) {
        changeBeforeSending()
        Task { await cropAskPicture(id, to: crop) }
    }

    private func lookedAt(_ whole: FoodPhotoOnDevice.Drawn, crop: CropBox,
                          id: UUID = UUID(), showingFaces: Bool = false) async -> (attachment: AskAttachment, shown: FoodPhotoOnDevice.Drawn)? {
        guard let made = await FoodPhotoOnDevice.picture(from: whole, crop: crop) else { return nil }
        let ready = await covered(made.clean, shown: made.shown, findings: await findings(of: made.clean, cropped: crop != .whole), showingFaces: showingFaces)
        let attachment = AskAttachment(id: id, content: .picture(ready.clean), found: AskAttachments.looked(at: ready.clean, findings: ready.findings).found,
                                       covered: ready.findings.covered)
        return (attachment, ready.shown)
    }

    /// A face, a QR code, a bank card or a security code painted over on an adult's device (rule 8). A child's picture with
    /// one of those in it doesn't go at all, so there it is left as it is.
    private func covered(_ clean: CleanPicture, shown: FoodPhotoOnDevice.Drawn, findings: FoodPhotoFindings, showingFaces: Bool) async -> FoodPhotoOnDevice.Ready {
        guard !isUITest, !picturesAreAChilds else { return FoodPhotoOnDevice.Ready(clean: clean, shown: shown, findings: findings) }
        return await FoodPhotoOnDevice.covering(clean, shown: shown, findings: findings, for: .question, leavingFaces: showingFaces)
    }

    private func findings(of picture: CleanPicture, cropped: Bool = false) async -> FoodPhotoFindings {
        #if DEBUG
        // An invented picture, so there is nothing to find but what the test asks for.
        if isUITest { return AskPictureSeed.findings(picture, cropped: cropped) }
        #endif
        return await FoodPhotoOnDevice.check(picture)
    }

    /// A PDF or a text file, read on this device.
    func addAskFile(_ data: Data, name: String) async {
        guard state == .unlocked else { return }
        let desk = askFiles, turn = desk.turn
        // However it came: chosen, dropped or pasted.
        guard !picturesAreAChilds else {
            desk.note = PictureRule.noFiles
            return
        }
        guard mayAddAskFile() else { return }
        desk.isAChilds = { [weak self] in self?.picturesAreAChilds ?? true }
        if let refusal = AskAttachments.refusesFile(with: desk.attachments) {
            desk.note = refusal
            return
        }
        guard data.count <= AskAttachments.maxBytes else {
            desk.note = AskAttachments.tooBig
            return
        }
        desk.busy += 1
        defer { if turn == desk.turn { desk.busy -= 1 } }
        let read = await readAskFile(data)
        guard state == .unlocked, turn == desk.turn, AskAttachments.refusesFile(with: desk.attachments) == nil else { return }
        switch read {
        case .success(let attachment):
            desk.note = switch attachment.content {
            case .scan: AskAttachments.scanNote
            case .words(_, true): AskAttachments.wordsNote
            default: nil
            }
            desk.files.append(AskFilesDesk.File(attachment: attachment, name: name))
        case .failure(let problem):
            desk.note = problem.words
        }
    }

    private struct FileProblem: Error {
        let words: String
    }

    private func readAskFile(_ data: Data) async -> Result<AskAttachment, FileProblem> {
        func words(_ text: String, isPDF: Bool) -> Result<AskAttachment, FileProblem> {
            guard text.count <= AskAttachments.maxWords else { return .failure(FileProblem(words: AskAttachments.tooManyWords)) }
            let stop: AskAttachmentStop? = AskAttachments.holdsSecret(text.components(separatedBy: .newlines)) ? .secret : nil
            return .success(AskAttachment(content: .words(text, isPDF: isPDF), stop: stop))
        }
        guard data.starts(with: Data("%PDF".utf8)) else {
            guard let text = String(data: data, encoding: .utf8), !text.contains("\0"),
                  text.contains(where: { $0.isLetter || $0.isNumber }) else { return .failure(FileProblem(words: AskAttachments.unreadable)) }
            return words(text, isPDF: false)
        }
        // Opened, read and drawn away from the screen's own thread, so a long one doesn't hold the app up.
        let document = AskPDF(data)
        let count = await document.pageCount
        guard count > 0 else { return .failure(FileProblem(words: AskAttachments.unreadable)) }
        guard count <= AskAttachments.maxPages else { return .failure(FileProblem(words: AskAttachments.tooManyPages)) }
        guard let layer = await document.words() else { return .failure(FileProblem(words: AskAttachments.unreadable)) }
        if layer.contains(where: { $0.isLetter || $0.isNumber }) { return words(layer, isPDF: true) }
        // A scan: each page is drawn again and checked as a photo is. One that can't be stops the whole file.
        let turn = askFiles.turn
        var clean: [CleanPicture] = []
        var found: Set<PictureFound> = [], hidden: Set<PictureCovered> = []
        for page in 0..<count {
            guard turn == askFiles.turn, let drawn = await document.drawn(page), let whole = await FoodPhotoOnDevice.redraw(drawn),
                  let made = await FoodPhotoOnDevice.picture(from: whole, crop: .whole) else {
                return .failure(FileProblem(words: AskAttachments.unreadable))
            }
            let ready = await covered(made.clean, shown: made.shown, findings: await findings(of: made.clean), showingFaces: false)
            found.formUnion(AskAttachments.looked(at: ready.clean, findings: ready.findings).found)
            hidden.formUnion(ready.findings.covered)
            clean.append(ready.clean)
        }
        return .success(AskAttachment(content: .scan(clean), found: found, covered: hidden))
    }

    // MARK: Sending

    /// What goes with these words: everything waiting by the box when something there hasn't gone yet, or when the words
    /// follow up the answer about it. A question about the family goes without.
    func askFilesGoing(with words: String) -> [AskAttachment] {
        let desk = askFiles
        guard !desk.files.isEmpty else { return [] }
        if desk.hasUnsent { return desk.attachments }
        guard askSubject == nil, let last = exchanges.last, last.everyday != nil,
              EverydayQuestion.lane(words, names: vault.everydayNames, previous: .everyday) == .everyday else { return [] }
        return desk.attachments
    }

    /// Send in the box. The answer can be stopped.
    func sendFromBox(_ text: String, handedOver: Bool = false) {
        askFiles.task = Task {
            let files = askFilesGoing(with: text)
            let words = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !files.isEmpty ? AskAttachments.justWhat : text
            await say(words, from: .reply, handedOver: handedOver, files: files)
        }
    }

    /// What this person has just said aloud. A plain yes or no answers a question that waits. Words from Siri, a Shortcut
    /// or a paste don't come this way.
    func saySpoken(_ words: String, from way: ThreadWay) async {
        if await answerSendYes(words) { return }
        await say(words, from: way, spoken: true, files: askFilesGoing(with: words))
    }

    /// Stops the answer on its way. What had been written stays.
    func stopAnswering() {
        AnswerSpeaker.shared.stop()
        askFiles.task?.cancel()
        dropSpokenTurn()
    }

    // MARK: A question that waits for a yes

    /// Puts the card under a question that is high risk. Nothing has gone.
    func waitForYes(_ check: EverydaySendCheck, question: String, files: [AskAttachment], exchange id: Exchange.ID, handedOver: Bool, spoken: Bool) {
        askFiles.waiting = AskFilesDesk.Waiting(check: check, question: question, turn: id, files: files.map(\.id), handedOver: handedOver, asked: Date())
        var result = AskResult(reply: check.asks)
        result.staysHere = true
        editExchange(id) {
            $0.result = result
            $0.partial = nil
            $0.plainly = true
            $0.waitsForYes = true
        }
        doing(nil)
        if spoken || vault.readAnswersAloud { AnswerSpeaker.shared.finish(check.asks, of: id, voice: vault.voice) }
    }

    /// A question that waited and was passed over by something else said: it isn't sent, and the thread says so.
    func passOverWaiting() {
        if askFiles.waiting != nil { dontSend() }
    }

    /// The card that is waiting under this turn, if it still is.
    func sendCheck(under exchange: Exchange) -> EverydaySendCheck? {
        guard let waiting = askFiles.waiting, waiting.turn == exchange.id, exchange.id == exchanges.last?.id else { return nil }
        return waiting.check
    }

    /// What a picture's own sheet is about, or nil when none is wanted: on a child's device the picture that can't go, and
    /// for an adult what was found in the pictures of a question that waits.
    var pictureSheet: AskPictureSheet? {
        let desk = askFiles
        if picturesAreAChilds {
            guard desk.busy == 0, let file = desk.files.first(where: { PictureRule.stopWords($0.attachment, isChild: true) != nil }) else { return nil }
            return .stopped(file.id)
        }
        guard let waiting = desk.waiting, waiting.turn == exchanges.last?.id, !waiting.check.pictureFound.isEmpty else { return nil }
        return .asks(waiting.turn)
    }

    /// Send to Claude: the card's tap, or a plain yes where nothing but words goes. It covers that question.
    func sendAfterYes(spoken: Bool = false) async {
        guard let waiting = askFiles.waiting, waiting.turn == exchanges.last?.id else { return }
        askFiles.waiting = nil
        let files = askFiles.attachments.filter { waiting.files.contains($0.id) }
        guard files.count == waiting.files.count else {
            askFiles.note = AskAttachments.goneSince
            return
        }
        // Asked again now: the profile, or what was found, may have changed since the card was put up.
        if case .stops = PictureRule.standing(files, isChild: picturesAreAChilds) {
            endWaiting(waiting, saying: pictureStop(files) ?? AskAttachmentStop.notChecked.words)
            return
        }
        askFiles.approval.yes(waiting.check.kinds, question: waiting.question, files: files)
        removeTurn(waiting.turn)
        await say(waiting.question, from: .reply, spoken: spoken, handedOver: waiting.handedOver, picksUp: false, files: files)
    }

    func dontSend() {
        guard let waiting = askFiles.waiting else { return }
        askFiles.waiting = nil
        endWaiting(waiting, saying: AskAttachments.notSent)
    }

    private func endWaiting(_ waiting: AskFilesDesk.Waiting, saying words: String) {
        var result = AskResult(reply: words)
        result.staysHere = true
        editExchange(waiting.turn) {
            $0.result = result
            $0.everyday = nil
        }
    }

    /// Change it: the words go back in the box.
    func changeBeforeSending() {
        guard let waiting = askFiles.waiting else { return }
        askFiles.waiting = nil
        removeTurn(waiting.turn)
        askDraft = waiting.question
        askDraftPasted = waiting.handedOver
    }

    /// A plain yes or no to a question that waits, in this person's own voice. One yes sends that question, but never a
    /// picture, which takes a tap: someone else in the room can say yes.
    private func answerSendYes(_ said: String) async -> Bool {
        let desk = askFiles
        guard let waiting = desk.waiting else { return false }
        guard !waiting.isCutShort, waiting.turn == exchanges.last?.id, SpokenYes.isFresh(asked: waiting.asked, now: Date()),
              let yes = AskAttachments.answersSend(said, isOwnVoice: true) else {
            // Said something else, or too late: only the card's tap will do now.
            return false
        }
        if yes, desk.attachments.contains(where: { waiting.files.contains($0.id) && $0.holdsPictures }) {
            AnswerSpeaker.shared.speak(PictureRule.tapOnly, voice: vault.voice, plainly: true)
        } else if yes {
            await sendAfterYes(spoken: true)
        } else {
            dontSend()
            AnswerSpeaker.shared.speak(AskAttachments.notSent, voice: vault.voice, plainly: true)
        }
        return true
    }

    /// A question with something attached: Claude's everyday lane, with the consent sheet, the shield, a spending limit
    /// and the Sent log as any question to it has.
    /// - Parameter brain: Claude with a model the person tapped, such as a stronger one. Nil asks Ask's own.
    func askWithFiles(_ question: String, files: [AskAttachment], using brain: BrainSettings? = nil, from way: ThreadWay, spoken: Bool, handedOver: Bool, sending detail: HeldDetail? = nil) async {
        let desk = askFiles
        let going = desk.files.filter { file in files.contains { $0.id == file.id } }
        startThread(from: way, question: question, feature: .ask, handedOver: handedOver)
        // A new conversation empties the box's side, and these belong to the one that starts.
        if desk.files.isEmpty { desk.files = going }
        var settings = brain ?? self.brain(for: .ask)
        var exchange = Exchange(question: ShownAsk.short(question), feature: .ask, handedOver: handedOver, brain: settings)
        exchange.attached = AskAttachments.kept(files)
        exchange.attachedIDs = files.map(\.id)
        exchange.everyday = EverydayTurn()
        appendExchange(exchange)
        startLetting(detail, with: exchange.id)
        defer { stopLetting(exchange.id) }
        guard picturesMayGo(to: settings), vault.isOn(.askPictures), !desk.isStopped else {
            let why = picturesMayGo(to: settings) ? desk.stopWords ?? (vault.asksBeforeFamilyKey(.claude) ? AskAttachments.agreeFirst : AskAttachmentStop.notChecked.words)
                : noClaudeWords
            answer(exchange.id, reply: why, web: nil, plainly: true)
            return
        }
        doing(.thinking)
        defer { if exchanges.last.map({ $0.result != nil || $0.error != nil }) ?? true { doing(nil) } }
        let told = everydayTold(before: exchange.id, brain: settings.kind)
        let history = EverydayHistory.latest(told.turns, limit: EverydayRequest.maxHistoryTurns)
        let characters = question.count + history.reduce(0) { $0 + $1.text.count }
        let guess = CostEstimate.question(characters: characters, files: files)
        // At a spending limit the files wait with the question, so carrying on sends both or neither.
        func holds(_ settings: BrainSettings) -> Bool {
            desk.held = (question, files.map(\.id))
            let waits = holdsForCost(settings, guess: guess, turn: exchange.id,
                                     waiting: .question(question, feature: .ask, brain: brain, handedOver: handedOver, pastedHere: handedOver), spoken: spoken)
            if !waits { desk.held = nil }
            return waits
        }
        if holds(settings) { return }
        let sized = await sizedBrain(for: question, feature: .ask, tapped: brain, history: history, guess: guess, handedOver: handedOver)
        guard state == .unlocked else { return }
        if let sized {
            settings = sized.settings
            nameBrain(sized, for: exchange.id)
        }
        let mark = SendMark()
        do {
            let answered = try await askSized(sized, settings, turn: exchange.id, guess: guess) { settings, handsUp in
                try await askEveryday(question, using: settings, exchange: exchange.id, told: told, spoken: spoken,
                                      handedOver: handedOver, sendMark: mark, away: nil, handsUp: handsUp, files: files,
                                      progress: { [weak self] words in self?.write(words, for: exchange.id, spoken: spoken, aloud: spoken) }).result
            } holds: { settings in
                holds(settings)
            }
            guard let result = answered, state == .unlocked, isHere(exchange.id) else { return }
            if let check = result.check {
                waitForYes(check, question: question, files: files, exchange: exchange.id, handedOver: handedOver, spoken: spoken)
                return
            }
            let cost = result.spent.uses > 0 ? quietCostLine(settings.kind) : nil
            editExchange(exchange.id) {
                $0.result = result
                $0.partial = nil
                $0.costNote = cost
            }
            if let done = exchanges.first(where: { $0.id == exchange.id }) { noteSize(of: done) }
            remember(exchange.id, question: question, reply: result.reply, for: settings.kind)
            touchThread()
            for file in desk.files.indices where files.contains(where: { $0.id == desk.files[file].id }) { desk.files[file].isSent = true }
            if spoken || vault.readAnswersAloud {
                AnswerSpeaker.shared.finish(AnswerText.plain(result.reply), of: exchange.id, voice: vault.voice)
            }
        } catch {
            if Task.isCancelled {
                keepStopped(exchange.id, question: question, brain: settings.kind)
                return
            }
            let reason = error is ConsentError ? error.localizedDescription : BrainRouting.reason(error, brain: settings)
            editExchange(exchange.id) {
                $0.error = reason
                $0.partial = nil
                $0.stoppedByShield = error is CloudShieldStop
                $0.offersOwnKey = (error as? FamilyKeyStopped)?.hasOwn == true
                $0.triedHost = mark.host
            }
            if spoken { AnswerSpeaker.shared.speak("That didn't work. \(reason)", voice: vault.voice, plainly: true) }
        }
    }

    /// Files held at a spending limit go with the question when it is carried on with.
    func takeHeldFiles(for question: String) -> [AskAttachment] {
        guard let held = askFiles.held, held.question == question, let files = askFiles.attachments(held.files) else { return [] }
        askFiles.held = nil
        return files
    }

    /// What went with a turn, for asking it again. Empty when nothing did, and nil when any of it has gone.
    private func filesAgain(for exchange: Exchange) -> [AskAttachment]? {
        guard exchange.attached != nil else { return [] }
        return exchange.attachedIDs.isEmpty ? nil : askFiles.attachments(exchange.attachedIDs)
    }

    /// What goes with a turn that is asked again. Nil, with the reason by the box, when it can't be asked as it was: its
    /// words never go without the picture or file they were about, nor to another AI.
    func filesToAskAgain(_ exchange: Exchange, of brain: BrainSettings?) -> [AskAttachment]? {
        guard exchange.attached != nil else { return [] }
        guard picturesMayGo(to: brain ?? self.brain(for: .ask)) else {
            askFiles.note = noClaudeWords
            return nil
        }
        guard let files = filesAgain(for: exchange) else {
            askFiles.note = AskAttachments.goneSince
            return nil
        }
        return files
    }

    /// An answer the person stopped: what was written stays, and the conversation is told of it.
    /// - Parameters:
    ///   - sawHealth: it may hold a figure from Apple Health, which goes to no other brain and is never kept (rules 6 and 8).
    ///   - staysHere: it is about something told to no brain again, such as this person's books.
    func keepStopped(_ id: Exchange.ID, question: String, brain: BrainKind, sawHealth: Bool = false, staysHere: Bool = false) {
        guard let turn = exchanges.first(where: { $0.id == id }) else { return }
        guard let reply = StoppedAnswer.reply(turn.partial) else {
            editExchange(id) {
                $0.error = StoppedAnswer.nothing
                $0.partial = nil
            }
            return
        }
        // It may hold what a page or a file said, so a change asked for next waits for a tap.
        threadSawOthers = true
        var result = AskResult(reply: reply)
        result.sawOthers = true
        result.sawHealth = sawHealth
        result.staysHere = staysHere
        editExchange(id) {
            $0.result = result
            $0.partial = nil
        }
        // Half an answer about either isn't told to any brain again, this device's own included.
        if !sawHealth, !staysHere { remember(id, question: question, reply: reply, for: brain) }
        touchThread()
    }

    // MARK: Asking again

    /// Something tapped that asks a brain, so that Stop stops it as it stops the box's own.
    func answering(_ work: @escaping @MainActor () async -> Void) {
        askFiles.task = Task { await work() }
    }

    /// Whether Try again is offered under an answer.
    func mayTryAgain(_ exchange: Exchange) -> Bool {
        guard exchange.id == exchanges.last?.id, exchange.brain != nil, !exchange.plainly, !exchange.pasted, exchange.web == nil,
              exchange.weather == nil, exchange.document == nil else { return false }
        return filesAgain(for: exchange) != nil
    }

    func tryAgain(_ exchange: Exchange) {
        let question = exchange.instruction ?? exchange.question
        guard let files = filesToAskAgain(exchange, of: nil) else { return }
        answering { [self] in await say(question, from: .reply, handedOver: exchange.handedOver, files: files, about: exchange.subject) }
    }
}

/// A PDF being read for a question: its words, or each page drawn. Away from the main thread, and in memory only.
private actor AskPDF {
    private let data: Data
    private var opened: PDFDocument?

    init(_ data: Data) { self.data = data }

    private var document: PDFDocument? {
        if opened == nil { opened = PDFDocument(data: data) }
        return opened
    }

    /// None for one that can't be opened, or that wants a password.
    var pageCount: Int { document.map { $0.isLocked ? 0 : $0.pageCount } ?? 0 }

    /// The words in its text layer. Nil when a page can't be opened.
    func words() -> String? {
        guard let document else { return nil }
        let pages = (0..<document.pageCount).compactMap { document.page(at: $0) }
        guard pages.count == document.pageCount else { return nil }
        return pages.compactMap(\.string).joined(separator: "\n")
    }

    func drawn(_ page: Int) -> Data? { document?.page(at: page).flatMap { CapturePDFText.render($0) } }
}
