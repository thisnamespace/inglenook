import Foundation
import InglenookCore
import PDFKit

// Pictures and files in an everyday question (Michael, 31 Dec 2026). Each is read and checked on this device as it is
// added, and nothing goes until Send or the spoken question itself. A face, a page of writing or a file waits for a yes
// first, as other high-risk questions do (`EverydayRisk`). They go to Claude's everyday lane, which is told nothing of
// the family's, with no web search. See `AskAttachment`.
extension AppModel {
    /// Pictures and files go to Claude only, on their own key or the family's.
    var picturesGoToClaude: Bool {
        brain(for: .ask).kind == .claude && (vault.brainKey(for: .claude) != nil || vault.asksBeforeFamilyKey(.claude))
    }

    func setAskPictures(_ on: Bool) async {
        await setGrant(Grant(access: on ? .read : .off), for: .askPictures)
        if !on { askFiles.clear() }
    }

    // MARK: Adding

    /// A photo just taken, chosen, pasted or dropped. Only the drawing made from it is held on to.
    func addAskPicture(_ photo: Data) async {
        guard state == .unlocked, vault.isOn(.askPictures) else { return }
        if let refusal = AskAttachments.refusesPicture(with: askFiles.attachments) {
            askFiles.note = refusal
            return
        }
        let desk = askFiles, turn = desk.turn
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
    func cropAskPicture(_ id: UUID, to crop: CropBox) async {
        let desk = askFiles, turn = desk.turn
        guard let whole = desk.files.first(where: { $0.id == id })?.whole else { return }
        desk.busy += 1
        defer { if turn == desk.turn { desk.busy -= 1 } }
        let made = await lookedAt(whole, crop: crop, id: id)
        guard state == .unlocked, turn == desk.turn, let index = desk.files.firstIndex(where: { $0.id == id }) else { return }
        guard let made else {
            desk.note = AskAttachments.unreadable
            return
        }
        desk.files[index].attachment = made.attachment
        desk.files[index].shown = made.shown
        desk.files[index].isSent = false
        desk.waiting = nil
    }

    private func lookedAt(_ whole: FoodPhotoOnDevice.Drawn, crop: CropBox,
                          id: UUID = UUID()) async -> (attachment: AskAttachment, shown: FoodPhotoOnDevice.Drawn)? {
        guard let made = await FoodPhotoOnDevice.picture(from: whole, crop: crop) else { return nil }
        let findings = await findings(of: made.clean)
        let looked = AskAttachments.looked(at: made.clean, findings: findings)
        let attachment = AskAttachment(id: id, content: .picture(made.clean), hasPerson: looked.hasPerson, hasPage: looked.hasPage, stop: looked.stop)
        return (attachment, made.shown)
    }

    private func findings(of picture: CleanPicture) async -> FoodPhotoFindings {
        #if DEBUG
        // An invented picture, so there is nothing to find.
        if isUITest { return FoodPhotoFindings(picture: picture.id, faces: 0, people: 0, document: 0, text: []) }
        #endif
        return await FoodPhotoOnDevice.check(picture)
    }

    /// A PDF or a text file, read on this device.
    func addAskFile(_ data: Data, name: String) async {
        guard state == .unlocked, vault.isOn(.askPictures) else { return }
        let desk = askFiles, turn = desk.turn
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
        guard let document = PDFDocument(data: data), !document.isLocked, document.pageCount > 0 else {
            return .failure(FileProblem(words: AskAttachments.unreadable))
        }
        guard document.pageCount <= AskAttachments.maxPages else { return .failure(FileProblem(words: AskAttachments.tooManyPages)) }
        let pages = (0..<document.pageCount).compactMap { document.page(at: $0) }
        guard pages.count == document.pageCount else { return .failure(FileProblem(words: AskAttachments.unreadable)) }
        let layer = pages.compactMap(\.string).joined(separator: "\n")
        if layer.contains(where: { $0.isLetter || $0.isNumber }) { return words(layer, isPDF: true) }
        // A scan: each page is drawn again and checked as a photo is. One that can't be stops the whole file.
        let turn = askFiles.turn
        var clean: [CleanPicture] = []
        var hasPerson = false
        var stop: AskAttachmentStop?
        for page in pages {
            guard turn == askFiles.turn, let drawn = CapturePDFText.render(page), let whole = await FoodPhotoOnDevice.redraw(drawn),
                  let made = await FoodPhotoOnDevice.picture(from: whole, crop: .whole) else {
                return .failure(FileProblem(words: AskAttachments.unreadable))
            }
            let looked = AskAttachments.looked(at: made.clean, findings: await findings(of: made.clean))
            clean.append(made.clean)
            hasPerson = hasPerson || looked.hasPerson
            stop = stop ?? looked.stop
        }
        return .success(AskAttachment(content: .scan(clean), hasPerson: hasPerson, stop: stop))
    }

    // MARK: Sending

    /// What goes with these words: everything waiting by the box when something there hasn't gone yet, or when the words
    /// follow up the answer about it. A question about the family goes without.
    func askFilesGoing(with words: String) -> [AskAttachment] {
        let desk = askFiles
        guard !desk.files.isEmpty else { return [] }
        if desk.hasUnsent { return desk.attachments }
        guard let last = exchanges.last, last.everyday != nil,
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

    /// The card that is waiting under this turn, if it still is.
    func sendCheck(under exchange: Exchange) -> EverydaySendCheck? {
        guard let waiting = askFiles.waiting, waiting.turn == exchange.id, exchange.id == exchanges.last?.id else { return nil }
        return waiting.check
    }

    /// Send to Claude: the card's tap, or a plain yes. It covers that question.
    func sendAfterYes(spoken: Bool = false) async {
        guard let waiting = askFiles.waiting, waiting.turn == exchanges.last?.id else { return }
        askFiles.waiting = nil
        let files = askFiles.attachments.filter { waiting.files.contains($0.id) }
        guard files.count == waiting.files.count else { return }
        askFiles.approval.yes(waiting.check.kinds, files: files)
        removeTurn(waiting.turn)
        await say(waiting.question, from: .reply, spoken: spoken, handedOver: waiting.handedOver, picksUp: false, files: files)
    }

    func dontSend() {
        guard let waiting = askFiles.waiting else { return }
        askFiles.waiting = nil
        var result = AskResult(reply: AskAttachments.notSent)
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

    /// A plain yes or no to a question that waits, in this person's own voice. One yes sends that question.
    private func answerSendYes(_ said: String) async -> Bool {
        let desk = askFiles
        guard let waiting = desk.waiting else { return false }
        guard waiting.turn == exchanges.last?.id, SpokenYes.isFresh(asked: waiting.asked, now: Date()),
              let yes = AskAttachments.answersSend(said, isOwnVoice: true) else {
            // Said something else, or too late: only the card's tap will do now.
            return false
        }
        if yes {
            await sendAfterYes(spoken: true)
        } else {
            dontSend()
            AnswerSpeaker.shared.speak(AskAttachments.notSent, voice: vault.voice, plainly: true)
        }
        return true
    }

    /// A question with something attached: Claude's everyday lane, with the consent sheet, the shield, a spending limit
    /// and the Sent log as any question to it has.
    func askWithFiles(_ question: String, files: [AskAttachment], from way: ThreadWay, spoken: Bool, handedOver: Bool) async {
        let desk = askFiles
        let going = desk.files.filter { file in files.contains { $0.id == file.id } }
        startThread(from: way, question: question, feature: .ask, handedOver: handedOver)
        // A new conversation empties the box's side, and these belong to the one that starts.
        if desk.files.isEmpty { desk.files = going }
        var settings = brain(for: .ask)
        var exchange = Exchange(question: ShownAsk.short(question), feature: .ask, handedOver: handedOver, brain: settings)
        exchange.attached = AskAttachments.kept(files)
        exchange.everyday = EverydayTurn()
        appendExchange(exchange)
        guard picturesGoToClaude, vault.isOn(.askPictures), !desk.isStopped else {
            answer(exchange.id, reply: picturesGoToClaude ? AskAttachmentStop.notChecked.words : AskAttachments.notClaude, web: nil, plainly: true)
            return
        }
        doing(.thinking)
        defer { if exchanges.last.map({ $0.result != nil || $0.error != nil }) ?? true { doing(nil) } }
        let history = everydayHistory(before: exchange.id, brain: settings.kind)
        let characters = question.count + history.reduce(0) { $0 + $1.text.count }
        let guess = CostEstimate.question(characters: characters, files: files)
        desk.held = (question, files.map(\.id))
        if holdsForCost(settings, guess: guess, turn: exchange.id, waiting: .question(question, feature: .ask, brain: nil, handedOver: handedOver),
                        spoken: spoken) { return }
        desk.held = nil
        let sized = await sizedBrain(for: question, feature: .ask, tapped: nil, history: history, guess: guess, handedOver: handedOver)
        guard state == .unlocked else { return }
        if let sized {
            settings = sized.settings
            nameBrain(sized, for: exchange.id)
        }
        let mark = SendMark()
        do {
            let answered = try await askSized(sized, settings, turn: exchange.id, guess: guess) { settings, handsUp in
                try await askEveryday(question, using: settings, exchange: exchange.id, history: history, spoken: spoken,
                                      handedOver: handedOver, sendMark: mark, away: nil, handsUp: handsUp, files: files,
                                      progress: { [weak self] words in self?.write(words, for: exchange.id, spoken: spoken, aloud: spoken) }).result
            } holds: { settings in
                holdsForCost(settings, guess: guess, turn: exchange.id, waiting: .question(question, feature: .ask, brain: nil, handedOver: handedOver),
                             spoken: spoken)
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
        guard let held = askFiles.held, held.question == question, held.files == askFiles.files.map(\.id) else { return [] }
        askFiles.held = nil
        return askFiles.attachments
    }

    /// An answer the person stopped: what was written stays, and the conversation is told of it.
    func keepStopped(_ id: Exchange.ID, question: String, brain: BrainKind) {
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
        editExchange(id) {
            $0.result = result
            $0.partial = nil
        }
        remember(id, question: question, reply: reply, for: brain)
        touchThread()
    }

    // MARK: Asking again

    /// Whether Try again is offered under an answer.
    func mayTryAgain(_ exchange: Exchange) -> Bool {
        guard exchange.id == exchanges.last?.id, exchange.brain != nil, !exchange.plainly, !exchange.pasted, exchange.web == nil,
              exchange.weather == nil else { return false }
        return exchange.attached == nil || !askFiles.files.isEmpty
    }

    func tryAgain(_ exchange: Exchange) {
        let question = exchange.instruction ?? exchange.question
        askFiles.task = Task {
            await say(question, from: .reply, handedOver: exchange.handedOver,
                      files: exchange.attached == nil ? [] : askFiles.attachments)
        }
    }
}
