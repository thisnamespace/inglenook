import CoreGraphics
import Foundation
import InglenookCore

// Pictures pinned to the screens at home (Michael's decision, 28 Dec 2026), ticked for this phone by whoever looks after the
// home, and only for an adult's own phone. What may go and what is pointed out is in `InglenookCore` (`HomePins`,
// `HomePinCheck`). This is the app's side:
// - a picture is drawn again before it is held, and is held in memory only while its sheet is open;
// - it goes by the same switch, guard and Sent log as the rest of what is asked of the home, at the person's tap;
// - what is up is read when someone looks, and gone at a lock. No list and no copy is kept;
// - no brain is shown any of it. The words on it are read by Vision and plain code, on this device.
extension AppModel {
    var homePins: HomePinSession { HomePinSession.shared }

    /// Whether to offer it. The home has the last word, and until it has been asked it is offered.
    var canPinAtHome: Bool { vault.homeControlOn && (homeControl.home?.hasPins ?? true) }

    // MARK: What is up

    func readPins() async {
        await readExtra(.pin, HomePinChange.read(), purpose: "Asked your home which pictures are pinned") { (pins: HomePins) in
            self.homeExtras.pins = pins
        }
    }

    /// One that is up, to show in the list.
    func readPinPicture(_ id: String) async {
        let session = homeExtras, mark = openMark
        guard session.pins?.pin(id) != nil, session.pictures[id] == nil, session.asking.insert(id).inserted else { return }
        defer { session.asking.remove(id) }
        guard let plain = try? HomePinChange.picture(id), let answer = try? await askExtra(.pin, plain, purpose: "Asked your home for a pinned picture"),
              stillOpen(mark), let data = try? HomePinChange.picture(from: answer) else { return }
        // Whatever size it says it is, it is drawn no larger than one that goes.
        guard let image = PictureSizing.image(from: data, longestSide: HomePinPicture.longestSide) else { return }
        session.pictures[id] = image
    }

    // MARK: The picture

    /// A picture just taken or chosen. Only the drawing made from it is held.
    func takePin(_ photo: Data) async {
        guard state == .unlocked, vault.homeControlOn else { return }
        let session = homePins, asked = session.askedFor
        session.clear()
        session.askedFor = asked
        let turn = session.turn
        let drawn = await HomePinOnDevice.redraw(photo)
        guard state == .unlocked, session.isCurrent(turn) else { return }
        guard let drawn else {
            session.say("Inglenook couldn't read that picture. Try another one.")
            return
        }
        session.hold(drawn)
        lookAtPin()
    }

    /// A picture given to Capture, which can go up at home as well. It waits there until that is asked for.
    func offerPin(_ photo: Data) async {
        guard state == .unlocked, canPinAtHome else { return }
        let session = homePins
        session.clear()
        let turn = session.turn
        guard let drawn = await HomePinOnDevice.redraw(photo), state == .unlocked, session.isCurrent(turn) else { return }
        session.hold(drawn)
    }

    /// A picture shared to Inglenook, whose words came and not the picture itself. It is looked for in Photos, where only the
    /// very same file counts. When it can't be had, the sheet asks for it instead.
    func findSharedPin(_ pictures: [CapturePicture]) async {
        let session = homePins, mark = openMark
        session.clear()
        let turn = session.turn
        if vault.policy.allows(.read, on: .photos), let id = await photos.certainMatches(pictures).first, let image = await photos.image(id, side: 2_400),
           let drawn = await HomePinOnDevice.redraw(HomePinOnDevice.Drawn(image: image)) {
            guard stillOpen(mark), session.isCurrent(turn) else { return }
            session.hold(drawn)
            return
        }
        guard stillOpen(mark), session.isCurrent(turn) else { return }
        session.say("Inglenook keeps the words of a shared picture and not the picture. Choose it here to pin it.")
    }

    /// Makes the small picture from the part kept, then looks it over: what to point out, its date and what is on it.
    func lookAtPin(crop: CropBox = .whole) {
        let session = homePins
        guard state == .unlocked, vault.homeControlOn, let whole = session.whole else { return }
        session.run { turn in
            let made = await HomePinOnDevice.picture(from: whole, crop: crop)
            guard session.isCurrent(turn) else { return }
            guard let made else {
                session.say("Inglenook couldn't make a copy of that picture small enough to send. Crop it, or try another one.")
                return
            }
            session.look(at: made.picture, shown: made.shown)
            let findings = await Self.pinFindings(made.picture)
            guard session.isCurrent(turn) else { return }
            let drafts = self.captureDrafts(from: findings.text ?? "")
            let day = HomePinDay.offered(for: drafts, now: Date(), calendar: .current)
            session.found(findings, drafts: drafts, day: day.flatMap { MealDay.date($0, calendar: .current) })
        }
    }

    private static func pinFindings(_ picture: HomePinPicture) async -> HomePinFindings {
        #if DEBUG
        if HomePinSeed.isOn { return HomePinSeed.findings(picture) }
        #endif
        return await HomePinOnDevice.check(picture)
    }

    func turnPin() { changeWhole(orSay: "Inglenook couldn't turn that picture.") { await HomePinOnDevice.turned($0) } }

    func straightenPin() {
        changeWhole(orSay: "Inglenook couldn't make out the edges of a page. Crop it instead.") { await HomePinOnDevice.straightened($0) }
    }

    private func changeWhole(orSay words: String, _ change: @escaping @MainActor (HomePinOnDevice.Drawn) async -> HomePinOnDevice.Drawn?) {
        let session = homePins
        guard state == .unlocked, let whole = session.whole else { return }
        session.run { turn in
            let changed = await change(whole)
            guard session.isCurrent(turn) else { return }
            guard let changed else {
                session.say(words)
                return
            }
            session.hold(changed)
            self.lookAtPin()
        }
    }

    // MARK: Up and down

    /// The tap under the exact picture. It is up only once the home says it has it as it was sent.
    func pinAtHome() async {
        let session = homePins, mark = openMark
        guard state == .unlocked, !session.isLooking, let picture = session.picture, let pins = homeExtras.pins else { return }
        let change: HomePinChange
        do {
            change = .put(try HomePinToSend(picture, draft: session.draft, title: session.title, until: session.until,
                                            screens: session.screens ?? pins.screens(namedIn: session.askedFor), looked: true, in: pins,
                                            now: Date(), calendar: .current))
        } catch {
            session.say((error as? HomeRefusal)?.message ?? "Inglenook couldn't get that picture ready, so nothing was sent.")
            return
        }
        session.say(nil)
        let turn = session.turn
        guard await changePins(change, purpose: "Pinned a picture at home", said: "It's up at home."), stillOpen(mark), session.isCurrent(turn) else { return }
        session.wentUp()
    }

    /// One tap, for any picture the home lets this phone take down.
    func takeDownPin(_ pin: HomePin) async {
        if await changePins(.takeDown(pin.id), purpose: "Took a pinned picture down at home", said: "Taken down.") { homeExtras.pictures[pin.id] = nil }
    }

    private func changePins(_ change: HomePinChange, purpose: String, said: String) async -> Bool {
        let session = homeExtras
        return await changeExtra(said: said) {
            let now = try await self.doOnce(.pin, key: change.key, purpose: purpose, plain: { try change.plain(once: $0) },
                                            result: \HomePins.result) { session.pins = $0 }
            guard change.isSeen(in: now) else { throw HomeTrouble("Your home didn't keep that as it was asked. Check the list.") }
        }
    }

    // MARK: Asked for in words

    /// "Pin this to the kitchen", typed or said. Plain code answers, with the way to the picture under it, and no brain is
    /// asked. False for anything else, and on a phone that doesn't control a home.
    func answerPin(_ text: String, exchange id: Exchange.ID, spoken: Bool) -> Bool {
        guard vault.homeControlOn, HomePinWords.asks(text) else { return false }
        homePins.askedFor = text
        let words = canPinAtHome ? HomePinWords.answer : HomePinWords.notAllowed
        answer(id, reply: words, web: nil, plainly: true)
        if spoken || vault.readAnswersAloud { AnswerSpeaker.shared.speak(words, voice: vault.voice) }
        return true
    }
}
