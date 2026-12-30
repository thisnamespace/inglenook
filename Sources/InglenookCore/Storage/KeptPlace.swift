import Foundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

// Keeping your place across a lock (Michael's decision, 23 Dec 2026).
//
// When the phone locks, Inglenook locks with it and everything it decrypted leaves memory, so a
// screen part-way through some work would start again. Instead, as the app locks, the screen's place
// is written into the vault, sealed with the vault's key like everything else in it. After Face ID it
// is put back and deleted from the vault, and it is thrown away unread after a day. One that couldn't
// be put back (Photos switched off meanwhile, say) is listed in Settings, What Inglenook knows, where
// it can be cleared.
//
// What is kept, screen by screen: Clean up's photo ids and ticks, never a picture; a question typed
// in Ask and not yet sent; a form being filled in (an event, a reminder or chore, a recipe, one of your own books); Capture's
// drafts not yet added or skipped (`KeptCapture`), never the picture or the text; and the meal week
// being planned, with the dish or swap open; and the set-up guide's question on screen, with a name typed
// and not yet added; and what Fix or Find pictures had found for a collection (`KeptCollectionJob`), whose
// pictures are sealed files of their own. What was typed is the family's own words, so
// it is only ever in the vault (rule 10). The conversation in Ask is kept apart from this, for as
// long as Settings says: see `KeptThread`.
//
// A look scan may carry on while the phone is locked. Its working measures are in memory as it runs,
// as they are today. When it finishes, its result is sealed to `scanKey`'s public half at once and
// the plain copy dropped, so only the vault's private half, read after Face ID, can open it.

/// Where you were, kept in the vault while Inglenook is locked.
public struct KeptPlace: Codable, Sendable, Equatable {
    /// How long a kept place lasts before it is thrown away unread.
    public static let lifetime: TimeInterval = 24 * 60 * 60

    public var savedAt: Date
    public var cleanUp: CleanUpPlace?
    /// The private half of the key a scan still running at the lock seals its result to.
    public var scanKey: Data?
    /// A question typed in Ask and not yet sent.
    public var askDraft: String?
    /// A form part-way through being filled in.
    public var form: KeptForm?
    /// The meal week being planned, and the slot, dish or swap open in it.
    public var mealWeek: MealWeekPlace?
    /// The question the set-up guide was on.
    public var setUp: SetUpPlace?
    /// The Capture sheet's drafts not yet added or skipped.
    public var capture: KeptCapture?
    /// What Fix or Find pictures had found and nobody had looked through.
    public var collectionJob: KeptCollectionJob?

    public init(savedAt: Date, cleanUp: CleanUpPlace? = nil, scanKey: Data? = nil, askDraft: String? = nil,
                form: KeptForm? = nil, mealWeek: MealWeekPlace? = nil, setUp: SetUpPlace? = nil,
                capture: KeptCapture? = nil, collectionJob: KeptCollectionJob? = nil) {
        self.savedAt = savedAt
        self.cleanUp = cleanUp
        self.scanKey = scanKey
        self.askDraft = askDraft
        self.form = form
        self.mealWeek = mealWeek
        self.setUp = setUp
        self.capture = capture
        self.collectionJob = collectionJob
    }

    enum CodingKeys: String, CodingKey { case savedAt, cleanUp, scanKey, askDraft, form, mealWeek, setUp, capture, collectionJob }

    /// Each part on its own: one this build can't read, such as a form a later version added, is
    /// dropped and the rest kept. A place kept before a part existed opens without it.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        savedAt = try c.decode(Date.self, forKey: .savedAt)
        cleanUp = try? c.decodeIfPresent(CleanUpPlace.self, forKey: .cleanUp)
        scanKey = try? c.decodeIfPresent(Data.self, forKey: .scanKey)
        askDraft = try? c.decodeIfPresent(String.self, forKey: .askDraft)
        form = try? c.decodeIfPresent(KeptForm.self, forKey: .form)
        mealWeek = try? c.decodeIfPresent(MealWeekPlace.self, forKey: .mealWeek)
        setUp = try? c.decodeIfPresent(SetUpPlace.self, forKey: .setUp)
        capture = try? c.decodeIfPresent(KeptCapture.self, forKey: .capture)
        collectionJob = try? c.decodeIfPresent(KeptCollectionJob.self, forKey: .collectionJob)
    }

    /// True once a day has passed, or when the date is well in the future, which only a wrong clock gives.
    public func isExpired(now: Date) -> Bool {
        let age = now.timeIntervalSince(savedAt)
        return age >= Self.lifetime || age < -60 * 60
    }

    public var isEmpty: Bool {
        cleanUp == nil && askDraft == nil && form == nil && mealWeek == nil && setUp == nil && capture == nil && collectionJob == nil
    }

    /// The question to keep for Ask as Inglenook locks: what is typed in the field, or, with nothing
    /// typed, a question sent whose answer hadn't come, so leaving mid-answer doesn't lose it. The
    /// thread keeps only answered turns (`KeptThread`), so it is never kept twice.
    public static func askDraft(typed: String, unanswered: String?) -> String? {
        for text in [typed, unanswered ?? ""] where !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return text
        }
        return nil
    }

    /// The place to keep as Inglenook locks again, with `waiting` still in the vault from before.
    /// Nothing new keeps what was waiting. A Clean up place still waiting for Photos is carried over
    /// when there is no newer one, and so is the set-up guide's until the guide is opened. The older date is kept, so no
    /// part is kept for more than a day.
    public func keeping(_ waiting: KeptPlace?, now: Date) -> KeptPlace? {
        guard let waiting, !waiting.isExpired(now: now) else { return isEmpty ? nil : self }
        guard !isEmpty else { return waiting }
        var merged = self
        if merged.cleanUp == nil, let older = waiting.cleanUp {
            merged.cleanUp = older
            merged.scanKey = waiting.scanKey
            merged.savedAt = min(savedAt, waiting.savedAt)
        }
        if merged.setUp == nil, let older = waiting.setUp {
            merged.setUp = older
            merged.savedAt = min(savedAt, waiting.savedAt)
        }
        return merged
    }

    /// What Settings, What Inglenook knows says about it, a line for each part.
    public var listings: [String] {
        var lines: [String] = []
        if let cleanUp {
            var parts = ["Clean up"]
            let ticked = cleanUp.chosen.count
            if ticked > 0 { parts.append("\(ticked) \(ticked == 1 ? "photo" : "photos") ticked") }
            if let looks = cleanUp.looks {
                let found = looks.nearDuplicates.reduce(0) { $0 + $1.extras.count } + looks.blurry.count
                parts.append("\(found) near-\(found == 1 ? "duplicate or blurry shot" : "duplicates and blurry shots") found")
            }
            lines.append(parts.joined(separator: ", "))
        }
        if let askDraft {
            lines.append("A question not sent yet: \(KeptText.quoted(askDraft))")
        }
        if let form { lines.append(form.listing) }
        if let capture { lines.append(capture.listing) }
        if let mealWeek { lines.append(mealWeek.listing) }
        if let setUp { lines.append(setUp.listing) }
        if let collectionJob { lines.append(collectionJob.listing) }
        return lines
    }

    /// The lines as one, or "Nothing".
    public var listing: String {
        let lines = listings
        return lines.isEmpty ? "Nothing" : lines.joined(separator: "\n")
    }
}

/// The set-up guide: the question it was on, and a name typed and not yet added.
public struct SetUpPlace: Codable, Sendable, Equatable {
    public var step: OnboardingStep
    public var typedName: String
    /// It was opened by itself from the list of answers, so Done goes back there. Missing in one kept before 30 Dec 2026.
    public var isAlone: Bool?

    public init(step: OnboardingStep, typedName: String, isAlone: Bool = false) {
        self.step = step
        self.typedName = typedName
        self.isAlone = isAlone ? true : nil
    }

    /// The promise has nothing in it, and the list of answers is where it opens anyway.
    public var isWorthKeeping: Bool {
        (step != .welcome && step != .done) || !typedName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var listing: String {
        let name = typedName.trimmingCharacters(in: .whitespacesAndNewlines)
        return "Set-up guide, at \u{201C}\(step.question)\u{201D}" + (name.isEmpty ? "" : ", with \(KeptText.quoted(name)) typed")
    }
}

/// Clean up's place: what was ticked, what the look scan found, and the photo open in the gallery.
/// Photo ids only. The app reads each photo's facts from the library again when it is put back.
public struct CleanUpPlace: Codable, Sendable, Equatable {
    /// The photos ticked to move.
    public var chosen: [String]
    /// What the look scan found, when it had finished.
    public var looks: KeptLooks?
    /// The gallery that was open, if any.
    public var gallery: KeptGallery?

    public init(chosen: [String], looks: KeptLooks? = nil, gallery: KeptGallery? = nil) {
        self.chosen = chosen
        self.looks = looks
        self.gallery = gallery
    }

    /// Something is ticked, or a look through the photos is still going. With neither there is nothing to
    /// lose, and Clean up doesn't come back after a lock.
    public static func isWorthKeeping(chosen: Int, isLooking: Bool) -> Bool { chosen > 0 || isLooking }
}

/// A look scan's result, as photo ids.
public struct KeptLooks: Codable, Sendable, Equatable {
    public struct Group: Codable, Sendable, Equatable {
        public var kept: [String]
        public var extras: [String]

        public init(kept: [String], extras: [String]) {
            self.kept = kept
            self.extras = extras
        }
    }

    public var nearDuplicates: [Group]
    public var blurry: [String]
    public var photos: Int
    public var compared: Int
    public var seconds: Double
    public var skippedInICloud: Int

    public init(nearDuplicates: [Group], blurry: [String], photos: Int, compared: Int, seconds: Double, skippedInICloud: Int) {
        self.nearDuplicates = nearDuplicates
        self.blurry = blurry
        self.photos = photos
        self.compared = compared
        self.seconds = seconds
        self.skippedInICloud = skippedInICloud
    }

    public init(_ findings: PhotoLookFindings, summary: PhotoScanSummary, skippedInICloud: Int) {
        self.init(
            nearDuplicates: findings.nearDuplicates.map { Group(kept: $0.kept.map(\.id), extras: $0.extras.map(\.id)) },
            blurry: findings.blurry.map(\.id),
            photos: summary.photos, compared: summary.compared, seconds: summary.seconds,
            skippedInICloud: skippedInICloud)
    }

    /// Every photo id it names.
    public var ids: [String] { nearDuplicates.flatMap { $0.kept + $0.extras } + blurry }

    public var summary: PhotoScanSummary { PhotoScanSummary(photos: photos, compared: compared, seconds: seconds) }

    /// The findings again, from the facts the library gives now. A photo no longer in the library is
    /// dropped, and so is a set left with nothing to keep or nothing to offer.
    public func findings(facts: [String: PhotoFacts]) -> PhotoLookFindings {
        let sets = nearDuplicates.compactMap { set -> SimilarShots? in
            let kept = set.kept.compactMap { facts[$0] }
            let extras = set.extras.compactMap { facts[$0] }
            return kept.isEmpty || extras.isEmpty ? nil : SimilarShots(kept: kept, extras: extras)
        }
        return PhotoLookFindings(nearDuplicates: sets, blurry: blurry.compactMap { facts[$0] })
    }
}

/// The Clean up gallery that was open: its title, its photos in order, and the one on screen.
public struct KeptGallery: Codable, Sendable, Equatable {
    public var title: String
    public var ids: [String]
    public var isSet: Bool
    public var current: String?

    public init(title: String, ids: [String], isSet: Bool, current: String?) {
        self.title = title
        self.ids = ids
        self.isSet = isSet
        self.current = current
    }
}

/// Seals a look scan's result that finished while Inglenook was locked, to the public half of
/// `KeptPlace.scanKey`. HPKE base mode as in Capture's inbox, with its own info string.
public enum KeptScanSeal {
    static let suite = HPKE.Ciphersuite(kem: .Curve25519_HKDF_SHA256, kdf: .HKDF_SHA256, aead: .chaChaPoly)
    static let info = Data("inglenook.kept-scan.v1".utf8)
    static let magic = Data("IKS1".utf8)
    static let encapsulatedKeyBytes = 32

    public enum Problem: Error { case malformed }

    public static func newPrivateKey() -> Curve25519.KeyAgreement.PrivateKey {
        Curve25519.KeyAgreement.PrivateKey()
    }

    public static func seal(_ looks: KeptLooks, to publicKey: Curve25519.KeyAgreement.PublicKey) throws -> Data {
        let plain = try JSONEncoder().encode(looks)
        var sender = try HPKE.Sender(recipientKey: publicKey, ciphersuite: suite, info: info)
        let sealed = try sender.seal(plain, authenticating: magic)
        return magic + sender.encapsulatedKey + sealed
    }

    public static func open(_ data: Data, with privateKey: Curve25519.KeyAgreement.PrivateKey) throws -> KeptLooks {
        let bytes = Data(data)
        guard bytes.count > magic.count + encapsulatedKeyBytes, bytes.prefix(magic.count) == magic else {
            throw Problem.malformed
        }
        let encapsulated = bytes.dropFirst(magic.count).prefix(encapsulatedKeyBytes)
        let sealed = bytes.dropFirst(magic.count + encapsulatedKeyBytes)
        var recipient = try HPKE.Recipient(privateKey: privateKey, ciphersuite: suite, info: info,
                                           encapsulatedKey: Data(encapsulated))
        let plain = try recipient.open(Data(sealed), authenticating: magic)
        return try JSONDecoder().decode(KeptLooks.self, from: plain)
    }
}
