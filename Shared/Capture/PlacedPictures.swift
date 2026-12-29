import CoreGraphics
import Foundation

/// Where a PDF page puts each of its pictures, from the page's own drawing instructions. A picture drawn as
/// lines and fills isn't here: the page is looked at for those (`PageInk`).
enum PlacedPictures {
    /// The boxes, in the page's own space.
    static func boxes(on page: CGPDFPage) -> [CGRect] {
        let walk = Walk()
        let made: CGPDFContentStreamRef? = CGPDFContentStreamCreateWithPage(page)
        guard let stream = made else { return [] }
        walk.scan(stream)
        CGPDFContentStreamRelease(stream)
        return walk.boxes
    }

    /// Follows where the drawing has moved to, which is all that says where a picture lands.
    private final class Walk {
        var matrix = CGAffineTransform.identity
        var kept: [CGAffineTransform] = []
        var boxes: [CGRect] = []
        private var depth = 0
        /// A page of thousands of tiny pictures is a pattern, not a catalogue.
        private static let most = 2_000

        func scan(_ stream: CGPDFContentStreamRef) {
            let made: CGPDFOperatorTableRef? = CGPDFOperatorTableCreate()
            guard let table = made else { return }
            defer { CGPDFOperatorTableRelease(table) }
            CGPDFOperatorTableSetCallback(table, "q") { _, info in
                guard let walk = Walk.from(info) else { return }
                walk.kept.append(walk.matrix)
            }
            CGPDFOperatorTableSetCallback(table, "Q") { _, info in
                guard let walk = Walk.from(info), let last = walk.kept.popLast() else { return }
                walk.matrix = last
            }
            CGPDFOperatorTableSetCallback(table, "cm") { scanner, info in
                guard let walk = Walk.from(info) else { return }
                // The last number comes off first.
                var numbers = [CGFloat](repeating: 0, count: 6)
                for index in (0..<6).reversed() {
                    var number: CGPDFReal = 0
                    guard CGPDFScannerPopNumber(scanner, &number) else { return }
                    numbers[index] = CGFloat(number)
                }
                walk.matrix = CGAffineTransform(a: numbers[0], b: numbers[1], c: numbers[2], d: numbers[3], tx: numbers[4], ty: numbers[5])
                    .concatenating(walk.matrix)
            }
            CGPDFOperatorTableSetCallback(table, "Do") { scanner, info in
                guard let walk = Walk.from(info) else { return }
                var popped: UnsafePointer<CChar>?
                guard CGPDFScannerPopName(scanner, &popped), let name = popped else { return }
                let stream: CGPDFContentStreamRef? = CGPDFScannerGetContentStream(scanner)
                if let stream { walk.draw(name, in: stream) }
            }
            let reader: CGPDFScannerRef? = CGPDFScannerCreate(stream, table, Unmanaged.passUnretained(self).toOpaque())
            guard let scanner = reader else { return }
            _ = CGPDFScannerScan(scanner)
            CGPDFScannerRelease(scanner)
        }

        private static func from(_ info: UnsafeMutableRawPointer?) -> Walk? {
            info.map { Unmanaged<Walk>.fromOpaque($0).takeUnretainedValue() }
        }

        private func draw(_ name: UnsafePointer<CChar>, in stream: CGPDFContentStreamRef) {
            let named: CGPDFObjectRef? = CGPDFContentStreamGetResource(stream, "XObject", name)
            guard boxes.count < Self.most, let object = named else { return }
            var value: CGPDFStreamRef?
            guard CGPDFObjectGetValue(object, .stream, &value), let drawn = value else { return }
            let about: CGPDFDictionaryRef? = CGPDFStreamGetDictionary(drawn)
            guard let details = about else { return }
            var subtype: UnsafePointer<CChar>?
            guard CGPDFDictionaryGetName(details, "Subtype", &subtype), let kind = subtype else { return }
            switch String(cString: kind) {
            case "Image":
                // A stencil is a shadow or a mark in one colour, not a picture.
                var stencil: CGPDFBoolean = 0
                if CGPDFDictionaryGetBoolean(details, "ImageMask", &stencil), stencil != 0 { return }
                boxes.append(CGRect(x: 0, y: 0, width: 1, height: 1).applying(matrix))
            case "Form":
                form(drawn, details, in: stream)
            default:
                break
            }
        }

        /// A drawing inside the drawing, which may hold pictures of its own.
        private func form(_ drawn: CGPDFStreamRef, _ details: CGPDFDictionaryRef, in stream: CGPDFContentStreamRef) {
            guard depth < 6 else { return }
            let before = matrix, keptBefore = kept
            var list: CGPDFArrayRef?
            if CGPDFDictionaryGetArray(details, "Matrix", &list), let list, CGPDFArrayGetCount(list) == 6 {
                let numbers = (0..<6).map { index -> CGFloat in
                    var number: CGPDFReal = 0
                    return CGPDFArrayGetNumber(list, index, &number) ? CGFloat(number) : 0
                }
                matrix = CGAffineTransform(a: numbers[0], b: numbers[1], c: numbers[2], d: numbers[3], tx: numbers[4], ty: numbers[5]).concatenating(matrix)
            }
            var resources: CGPDFDictionaryRef?
            _ = CGPDFDictionaryGetDictionary(details, "Resources", &resources)
            // Without resources of its own it uses the page's, which the parent finds.
            let inner: CGPDFContentStreamRef? = CGPDFContentStreamCreateWithStream(drawn, resources ?? details, stream)
            if let inner {
                depth += 1
                kept = []
                scan(inner)
                depth -= 1
                CGPDFContentStreamRelease(inner)
            }
            matrix = before
            kept = keptBefore
        }
    }
}
