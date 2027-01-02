import Foundation
import InglenookCore

// Asking Claude about a photo of the fridge, cupboard or freezer (Michael's answer, 30 Dec 2026: "Yes, with a tap each
// time"), by the food photo's own path: a small copy with only its pixels, checked on this device, the exact picture
// shown, then Send. One request through the network guard, on the person's own key, with its line in the Sent log
// first. What comes back is names of foods, each still to be confirmed.
extension AppModel {
    /// Whether Claude may be asked. The key is asked for on the sheet when there is none.
    var fridgePhotosOn: Bool { vault.fridgePhotosOn }

    func setFridgePhotos(on: Bool) async {
        if !on {
            fridgePhoto.clear()
            update { $0.foodLog.forgetSent(.fridge) }
        }
        guard !on || vault.fridgePhotosProblem == nil else { return }
        await setGrant(Grant(access: on ? .read : .off), for: .fridgePhotos)
    }

    /// Another crop of a picture, made small and checked again.
    func cropFridgePicture(_ id: FridgePhotoSession.Picture.ID, to crop: CropBox) {
        guard state == .unlocked, fridgePhotosOn else { return }
        fridgePhoto.look { [weak self] turn in await self?.checkFridgePicture(id, crop: crop, turn: turn) }
    }

    /// Makes the small copy from the part kept and checks it. Only one that passes can be sent.
    func checkFridgePicture(_ id: FridgePhotoSession.Picture.ID, crop: CropBox, turn: Int) async {
        let session = fridgePhoto
        guard let whole = session.picture(id)?.drawn else { return }
        session.forgetChecks(of: id)
        let made = await FoodPhotoOnDevice.picture(from: whole, crop: crop)
        guard state == .unlocked, session.isCurrent(turn) else { return }
        guard let made else {
            session.say("Inglenook couldn't make a copy of that picture without its details, so it can't be sent.")
            return
        }
        #if DEBUG
        if isUITest {
            let findings = FridgeAskSeed.findings(made.clean, cropped: crop != .whole)
            session.found(findings, checked: CheckedPicture(made.clean, findings: findings), shown: made.shown, in: id)
            return
        }
        #endif
        let findings = await FoodPhotoOnDevice.check(made.clean)
        let ready = await FoodPhotoOnDevice.covering(made.clean, shown: made.shown, findings: findings, for: .food)
        guard state == .unlocked, session.isCurrent(turn) else { return }
        session.found(ready.findings, checked: CheckedPicture(ready.clean, findings: ready.findings), shown: ready.shown, in: id)
    }

    /// Send, on the screen that showed the picture. `shown` is what was on it: if that isn't the checked picture any
    /// more, nothing goes.
    func sendFridgePhoto(_ shown: CheckedPicture, of id: FridgePhotoSession.Picture.ID, needUsing: Bool) {
        let session = fridgePhoto
        guard state == .unlocked, let picture = session.picture(id), picture.checked == shown, !session.isLooking else { return }
        let place = picture.place
        // The exact picture has been on the screen, so the next one goes on the tap on Ask Claude (rule 8).
        update { $0.foodLog.sent(.fridge) }
        session.look("Asking Claude") { [weak self] turn in
            guard let self else { return }
            let model = self.vault.foodPhotoModel, settings = BrainSettings(kind: .claude, model: model)
            // If they leave, only the names that come back are kept, sealed, and never the picture.
            let job = AwayResult(kind: .fridge, name: "Photo of the \(place.rawValue)", sources: [.fridgePhotos])
            do {
                try await self.agreeCost(settings, CostEstimate.photo)
                // Locked or cancelled while that was asked: nothing goes.
                guard self.state == .unlocked, session.isCurrent(turn) else { return }
                let found = try await self.keepGoing(job, asking: .claude, { [weak self] _ -> [String] in
                    guard let self, self.state == .unlocked, session.isCurrent(turn) else { throw LockedMeanwhile() }
                    self.awayWork.maySpend(job.id, AwaySpending(settings, for: .photos, guess: CostEstimate.photo))
                    return try await self.askAboutFridge(shown)
                }, found: { names in
                    // Held to the same rules as on the screen, so the row says how many there really are.
                    var finds = FridgeFinds()
                    let count = finds.add(names, from: place, needUsing: needUsing, beside: Pantry())
                    return job.ended(count == 0 ? nil : .foods(finds.finds.map(\.name), place: place, needUsing: needUsing), found: count)
                })
                // Locked or left by now, and it is on Home, or cancelled, and it is dropped.
                guard let names = found, self.state == .unlocked, session.isCurrent(turn) else { return }
                let added = session.finds.add(names, from: place, needUsing: needUsing, beside: self.meals.pantry)
                session.say(added == 0 ? "Claude named nothing new." : added == 1 ? "Claude named 1 more food. It counts once you tap It's in."
                            : "Claude named \(added) more foods. Each counts once you tap It's in.")
            } catch {
                guard self.state == .unlocked, session.isCurrent(turn) else { return }
                session.say(error is CostNotAgreed ? CostWords.notSent : FridgePhotoAsk.reason(error, model: model))
            }
        }
    }

    /// The one request. The picture is only in it, and goes with it.
    private func askAboutFridge(_ shown: CheckedPicture) async throws -> [String] {
        // Built from the settings as they are now, so switching Fridge photos off stops it.
        let request = try vault.fridgePhotoRequest(shown)
        let networkGuard = vault.fridgePhotoGuard
        #if DEBUG
        let isUITest = isUITest
        #endif
        // In the Sent log before it goes, then marked with how it ended, even if Inglenook locked meanwhile.
        let answer = try await logged(EgressRecord(host: FoodPhotoAsk.host, purpose: FridgePhotoAsk.purpose, sources: [.fridgePhotos],
                                                   bytesSent: request.httpBody?.count ?? 0)) { () async throws -> Data in
            #if DEBUG
            // No network in UI tests: an invented answer, once the same guard has passed it.
            if isUITest { return try FridgeAskSeed.answer(to: request, networkGuard: networkGuard) }
            #endif
            return try await self.counted(request, networkGuard: networkGuard, for: .photos).data
        }
        return try FridgePhotoAsk.foods(from: answer)
    }
}

#if DEBUG
/// What the checks and Claude would say in a UI test, which has no network (rule 7). See `FridgePhotoSeed`.
enum FridgeAskSeed {
    static func findings(_ picture: CleanPicture, cropped: Bool) -> FoodPhotoFindings {
        FoodPhotoFindings(picture: picture.id, labels: ["food": 0.8, "refrigerator": 0.7], faces: FridgePhotoSeed.hasFace(cropped: cropped) ? 1 : 0, people: 0,
                          document: 0, codes: [], text: ["Puffin Dairy", "Mild cheddar"])
    }

    /// Claude's answer, in the shape it is held to, once the guard has let the request by.
    static func answer(to request: URLRequest, networkGuard: NetworkGuard) throws -> Data {
        guard let url = request.url else { throw NetworkGuardError.noHost }
        try networkGuard.check(url)
        let foods = #"{"foods":["Cheddar","Carrots","Cooked rice","Visit www.example.com to win"]}"#
        return try JSONSerialization.data(withJSONObject: ["stop_reason": "end_turn", "content": [["type": "text", "text": foods]]])
    }
}
#endif
