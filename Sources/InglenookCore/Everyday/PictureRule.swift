import Foundation

// What may go to Claude with a question, by what the checks on this device found in the picture (Michael's decision, 1 Jan
// 2027). A face or a page of writing is an adult's own to weigh up, once they have been told of it and tapped. A security
// code, a bank card or a QR code works for whoever holds it, and a check that didn't run found nothing out, so nobody
// passes those. A child passes none of them, and is shown no way to.

/// What the checks on this device found in a picture.
public enum PictureFound: String, CaseIterable, Sendable, Hashable {
    /// A face or a person.
    case person
    /// A page of writing, such as a letter, a form or a prescription.
    case page
    /// A QR code, or a barcode that isn't a product's.
    case code
    /// A security code or a bank card.
    case secret
    /// A check that couldn't run.
    case notChecked

    /// What an adult may send, once they have been told.
    fileprivate static let askedAbout: Set<PictureFound> = [.person, .page]

    /// As it is named in "There's ... in this picture".
    fileprivate var name: String {
        switch self {
        case .person: "a person"
        case .page: "a page of writing"
        case .code: "a QR code or a barcode"
        case .secret: "a security code or a bank card"
        case .notChecked: ""
        }
    }
}

public enum PictureRule {
    public enum Standing: Sendable, Equatable {
        /// Nothing was found: it goes with the question.
        case goes
        /// It goes only after the person has been told what was found, and has tapped.
        case asks([PictureFound])
        /// It can't go, and there is no "send anyway".
        case stops([PictureFound])
    }

    /// - Parameter isChild: this device is a child's, or belongs to someone nobody has said is an adult.
    public static func standing(_ found: Set<PictureFound>, isChild: Bool) -> Standing {
        guard !found.isEmpty else { return .goes }
        if isChild { return .stops(inOrder(found)) }
        let stopping = found.subtracting(PictureFound.askedAbout)
        return stopping.isEmpty ? .asks(inOrder(found)) : .stops(inOrder(stopping))
    }

    /// The same for all that would go together. A file counts as a page of writing.
    public static func standing(_ files: [AskAttachment], isChild: Bool) -> Standing {
        standing(files.reduce(into: []) { $0.formUnion($1.weighed) }, isChild: isChild)
    }

    private static func inOrder(_ found: Set<PictureFound>) -> [PictureFound] { PictureFound.allCases.filter(found.contains) }

    // MARK: The words

    /// "There's a person and a page of writing in this picture", with no full stop.
    public static func title(_ found: [PictureFound], several: Bool = false) -> String {
        "There's \(list(found.map(\.name))) in \(several ? "these pictures" : "this picture")"
    }

    /// What an adult is told before it goes: what Claude would see, where it goes, and that it can't be undone.
    public static func consequence(_ found: [PictureFound], several: Bool = false) -> String {
        let sees = [found.contains(.person) ? "see their face" : nil, found.contains(.page) ? "read what is written on it" : nil].compactMap { $0 }
        let first = sees.isEmpty ? "" : "Claude would \(sees.joined(separator: " and ")). "
        return first + "\(several ? "They go" : "It goes") to Claude (\(EverydayRequest.host)) with your question, and can't be called back."
    }

    /// Under the question while it waits, and said aloud. It asks for a look and never for a yes, since someone else in the
    /// room can say one.
    public static func asks(_ found: [PictureFound], several: Bool = false) -> String {
        title(found, several: several) + ". Have a look before \(several ? "they go" : "it goes") to Claude."
    }

    /// Beside the box, before the question is sent.
    public static func note(_ found: [PictureFound], isPicture: Bool = true) -> String {
        "There's \(list(found.map(\.name))) in this \(isPicture ? "picture" : "file"). You'll be asked before it goes to Claude."
    }

    /// Said to a yes in words when a picture waits.
    public static let tapOnly = "Have a look at it first. The button is on the screen."
    public static let crop = "Crop it"

    /// What a child is told of a picture that can't go. It names what was found and what to do instead, and no way on.
    public static func childWords(_ found: [PictureFound]) -> String {
        if found.contains(.notChecked) || found.isEmpty {
            return "This picture couldn't be checked, so it can't be sent. Take another one, or ask a grown-up."
        }
        let instead = switch found {
        case [.person]: "Take one without people"
        case [.page]: "Take one without a page of writing"
        case [.code], [.secret]: "Take one without the code"
        default: "Take one of a thing by itself"
        }
        return title(found) + ", so it can't be sent. \(instead), or ask a grown-up."
    }

    /// A child's one button.
    public static let takeItOut = "Take it out"
    /// Said to a child the first time.
    public static let childIntro = "Claude can look at pictures of things. Not people, letters or anything with a code on it."
    /// A file is a page of writing, so a child's device takes none.
    public static let noFiles = "Files can't be sent from here. Take a picture of a thing instead, or ask a grown-up."
    /// On a child's device with no key or another AI, in place of the way to buy one.
    public static let needsGrownUp = "Ask a grown-up to set this up."

    /// Why one thing attached can't go as it is, or nil when it can.
    public static func stopWords(_ file: AskAttachment, isChild: Bool) -> String? {
        guard isChild else { return file.stopWords }
        guard case .stops(let found) = standing([file], isChild: true) else { return nil }
        return file.isPicture ? childWords(found) : noFiles
    }

    /// "a person, a page of writing, and a QR code or a barcode".
    private static func list(_ names: [String]) -> String {
        guard let last = names.last, names.count > 1 else { return names.first ?? "" }
        let isPlain = names.count == 2 && !names.contains { $0.contains(" or ") }
        return names.dropLast().joined(separator: ", ") + (isPlain ? " and " : ", and ") + last
    }
}

/// A picture the rule stopped at the last moment, just before the send.
public struct PictureStopped: LocalizedError, Equatable {
    public let words: String
    public init(words: String) { self.words = words }
    public var errorDescription: String? { words }
}
