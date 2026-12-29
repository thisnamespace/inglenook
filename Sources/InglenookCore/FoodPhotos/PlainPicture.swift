import Foundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

// Food photos (docs/plans/health.md, H6; agreed by Michael, 28 Dec 2026). A photo carries far more than
// its picture: where and when it was taken, on which phone, a caption, a thumbnail, a depth map. The app
// draws it again, which leaves nearly all of that behind. This file is the plain half, which doesn't take
// the drawing's word for it: it rebuilds the file from the parts that hold pixels, and nothing else is
// copied. It is plain bytes, so the tests check exactly what comes out.

/// A JPEG taken apart and put together again from only what is needed to show it.
public enum PlainJPEG {
    /// The header every JPEG here gets, written by us and never copied: no thumbnail, and a density of 1 by 1.
    static let header: [UInt8] = [0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10, 0x4A, 0x46, 0x49, 0x46, 0x00, 0x01, 0x01,
                                  0x00, 0x00, 0x01, 0x00, 0x01, 0x00, 0x00]

    /// The same picture with only its size, its tables and its pixels. Everything a camera, an app or a
    /// person adds sits in the parts left out: the APP segments (Exif, GPS, XMP, IPTC, colour profile,
    /// maker's notes, the index of extra images), comments, and whatever follows the end of the picture.
    /// Nil for anything that isn't a plain JPEG, or has a part whose length doesn't add up.
    public static func pixelsOnly(_ data: Data) -> (bytes: Data, width: Int, height: Int)? {
        let input = [UInt8](data)
        guard input.count > 4, input[0] == 0xFF, input[1] == 0xD8 else { return nil }
        var out = header
        out.reserveCapacity(input.count)
        var at = 2
        var frame: (width: Int, height: Int, parts: Int)?
        var scanned = false
        while at < input.count {
            guard input[at] == 0xFF else { return nil }
            // Any number of fill bytes may stand before a marker.
            while at < input.count, input[at] == 0xFF { at += 1 }
            guard at < input.count else { return nil }
            let marker = input[at]
            at += 1
            if marker == 0xD9 {
                guard scanned, let frame else { return nil }
                out += [0xFF, 0xD9]
                return (Data(out), frame.width, frame.height)
            }
            guard at + 1 < input.count else { return nil }
            let length = Int(input[at]) << 8 | Int(input[at + 1])
            let end = at + length
            guard length >= 2, end <= input.count else { return nil }
            let body = Array(input[(at + 2)..<end])
            switch marker {
            case 0xE0...0xEF, 0xFE:
                at = end
                continue
            case 0xC0, 0xC1, 0xC2:
                // One frame, in grey or in the usual three parts.
                guard frame == nil, body.count >= 6 else { return nil }
                let parts = Int(body[5])
                guard parts == 1 || parts == 3, body.count == 6 + 3 * parts else { return nil }
                let wide = Int(body[3]) << 8 | Int(body[4]), high = Int(body[1]) << 8 | Int(body[2])
                guard wide > 0, high > 0 else { return nil }
                frame = (wide, high, parts)
            case 0xDB:
                guard tablesAddUp(body) else { return nil }
            case 0xC4:
                guard codesAddUp(body) else { return nil }
            case 0xDD:
                guard body.count == 2 else { return nil }
            case 0xDA:
                guard let frame, let parts = body.first.map({ Int($0) }), (1...frame.parts).contains(parts),
                      body.count == 4 + 2 * parts else { return nil }
            default:
                return nil
            }
            out += [0xFF, marker] + input[at..<end]
            at = end
            guard marker == 0xDA else { continue }
            // The pixels themselves, up to the next marker. In them 0xFF is followed by 0, or is a restart.
            scanned = true
            while at < input.count {
                guard input[at] == 0xFF else {
                    out.append(input[at])
                    at += 1
                    continue
                }
                guard at + 1 < input.count else { return nil }
                let next = input[at + 1]
                if next == 0 || (0xD0...0xD7).contains(next) {
                    out += [0xFF, next]
                    at += 2
                } else if next == 0xFF {
                    at += 1
                } else {
                    break
                }
            }
        }
        // No end to the picture: cut short, so not trusted.
        return nil
    }

    /// The markers in a JPEG, in order, for the tests and for the last look before a send. Nil when it
    /// can't be followed from its start to its last byte.
    static func markers(in data: Data) -> [UInt8]? {
        let input = [UInt8](data)
        guard input.count > 4, input[0] == 0xFF, input[1] == 0xD8 else { return nil }
        var found: [UInt8] = [0xD8]
        var at = 2
        while at + 1 < input.count {
            guard input[at] == 0xFF else { return nil }
            let marker = input[at + 1]
            found.append(marker)
            at += 2
            if marker == 0xD9 { return at == input.count ? found : nil }
            guard at + 1 < input.count else { return nil }
            at += Int(input[at]) << 8 | Int(input[at + 1])
            guard marker == 0xDA else { continue }
            while at + 1 < input.count, input[at] != 0xFF || input[at + 1] == 0 || (0xD0...0xD7).contains(input[at + 1]) { at += 1 }
        }
        return nil
    }

    /// True when the quantisation tables fill their part exactly, so nothing is hidden after them.
    private static func tablesAddUp(_ body: [UInt8]) -> Bool {
        var at = 0
        while at < body.count {
            let precision = body[at] >> 4
            guard precision <= 1, body[at] & 0x0F <= 3 else { return false }
            at += 1 + (precision == 0 ? 64 : 128)
        }
        return at == body.count && !body.isEmpty
    }

    /// The same for the Huffman tables.
    private static func codesAddUp(_ body: [UInt8]) -> Bool {
        var at = 0
        while at < body.count {
            guard body[at] >> 4 <= 1, body[at] & 0x0F <= 3, at + 17 <= body.count else { return false }
            at += 17 + body[(at + 1)...(at + 16)].reduce(0) { $0 + Int($1) }
        }
        return at == body.count && !body.isEmpty
    }
}

/// A picture fit to be looked at by the checks and, if they pass, by the person before it is sent: small,
/// and pixels only. It can be made in one way, from bytes that `PlainJPEG` has rebuilt. It is deliberately
/// not `Codable`: there is no way to put one in the vault, a section for another device or a family item.
public struct CleanPicture: Sendable, Hashable, Identifiable {
    /// The longer side, in pixels: enough to tell rice from couscous.
    public static let longestSide = 1_000
    public static let maxBytes = 2_000_000

    public let bytes: Data
    public let width: Int
    public let height: Int
    /// A fingerprint of the bytes, so that what was checked, what is shown and what goes are one picture.
    public let id: String

    /// - Parameter jpeg: the photo drawn again by the app, small and the right way up.
    public init?(drawn jpeg: Data) {
        guard let plain = PlainJPEG.pixelsOnly(jpeg), plain.bytes.count <= Self.maxBytes,
              max(plain.width, plain.height) <= Self.longestSide else { return nil }
        bytes = plain.bytes
        width = plain.width
        height = plain.height
        id = SHA256.hash(data: plain.bytes).map { ($0 < 16 ? "0" : "") + String($0, radix: 16) }.joined()
    }
}

/// The part of the picture the person keeps when they crop it, as shares of its width and height.
public struct CropBox: Sendable, Hashable {
    public enum Corner: Sendable, CaseIterable, Hashable {
        case topLeft, topRight, bottomLeft, bottomRight

        public var label: String {
            switch self {
            case .topLeft: "Top left corner"
            case .topRight: "Top right corner"
            case .bottomLeft: "Bottom left corner"
            case .bottomRight: "Bottom right corner"
            }
        }
    }

    /// The least of the picture that can be kept each way.
    public static let minSide = 0.15
    public static let whole = CropBox()

    public private(set) var left = 0.0
    public private(set) var top = 0.0
    public private(set) var right = 1.0
    public private(set) var bottom = 1.0

    public init() {}

    /// Moves one corner, staying inside the picture and never past the corner opposite.
    public mutating func move(_ corner: Corner, x: Double, y: Double) {
        guard x.isFinite, y.isFinite else { return }
        switch corner {
        case .topLeft, .bottomLeft: left = min(max(x, 0), right - Self.minSide)
        case .topRight, .bottomRight: right = max(min(x, 1), left + Self.minSide)
        }
        switch corner {
        case .topLeft, .topRight: top = min(max(y, 0), bottom - Self.minSide)
        case .bottomLeft, .bottomRight: bottom = max(min(y, 1), top + Self.minSide)
        }
    }

    /// One step in towards the middle, or out again, for someone who can't drag.
    public mutating func nudge(_ corner: Corner, inwards: Bool, by step: Double = 0.05) {
        let at = position(of: corner)
        let across = corner == .topLeft || corner == .bottomLeft ? step : -step
        let down = corner == .topLeft || corner == .topRight ? step : -step
        move(corner, x: at.x + (inwards ? across : -across), y: at.y + (inwards ? down : -down))
    }

    public func position(of corner: Corner) -> (x: Double, y: Double) {
        switch corner {
        case .topLeft: (left, top)
        case .topRight: (right, top)
        case .bottomLeft: (left, bottom)
        case .bottomRight: (right, bottom)
        }
    }

    /// The box in whole pixels of a picture this size, inside it and never empty.
    public func pixels(width: Int, height: Int) -> (x: Int, y: Int, width: Int, height: Int) {
        let x = min(max(Int((left * Double(width)).rounded(.up)), 0), max(width - 1, 0))
        let y = min(max(Int((top * Double(height)).rounded(.up)), 0), max(height - 1, 0))
        let endX = min(max(Int(right * Double(width)), x + 1), max(width, 1))
        let endY = min(max(Int(bottom * Double(height)), y + 1), max(height, 1))
        return (x, y, endX - x, endY - y)
    }
}
