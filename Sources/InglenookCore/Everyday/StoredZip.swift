import Foundation

/// A ZIP file made in memory, with each part stored as it is and not compressed. A Word file is a ZIP, and its parts
/// are small. Every part has the same fixed date, so the file says nothing about when it was made.
enum StoredZip {
    struct Part: Sendable, Equatable {
        let name: String
        let data: Data
    }

    static func data(_ parts: [Part]) -> Data {
        var file = Data()
        var directory = Data()
        for part in parts {
            let name = Data(part.name.utf8)
            let start = UInt32(file.count)
            // What the local header and the directory both say of a part.
            var facts = Data()
            facts.add(UInt16(20))      // the version needed to read it: 2.0
            facts.add(UInt16(0x0800))  // its name is UTF-8
            facts.add(UInt16(0))       // stored, not compressed
            facts.add(UInt16(0))       // midnight
            facts.add(UInt16(0x0021))  // 1 January 1980, the first day a ZIP can say
            facts.add(crc32(part.data))
            facts.add(UInt32(part.data.count))
            facts.add(UInt32(part.data.count))
            facts.add(UInt16(name.count))
            facts.add(UInt16(0))       // no extra field

            file.add(UInt32(0x0403_4B50))
            file.append(facts)
            file.append(name)
            file.append(part.data)

            directory.add(UInt32(0x0201_4B50))
            directory.add(UInt16(20))  // the version that made it
            directory.append(facts)
            directory.add(UInt16(0))   // no comment
            directory.add(UInt16(0))   // the first disk
            directory.add(UInt16(0))   // no internal attributes
            directory.add(UInt32(0))   // no external attributes
            directory.add(start)
            directory.append(name)
        }
        let start = UInt32(file.count)
        file.append(directory)
        file.add(UInt32(0x0605_4B50))
        file.add(UInt16(0))            // this disk
        file.add(UInt16(0))            // the disk the directory starts on
        file.add(UInt16(parts.count))
        file.add(UInt16(parts.count))
        file.add(UInt32(directory.count))
        file.add(start)
        file.add(UInt16(0))            // no comment
        return file
    }

    private static let table: [UInt32] = (UInt32(0)..<256).map { byte -> UInt32 in
        var value = byte
        for _ in 0..<8 { value = value & 1 == 1 ? 0xEDB8_8320 ^ (value >> 1) : value >> 1 }
        return value
    }

    /// The checksum a ZIP keeps for each part.
    static func crc32(_ data: Data) -> UInt32 {
        var value: UInt32 = 0xFFFF_FFFF
        for byte in data { value = table[Int((value ^ UInt32(byte)) & 0xFF)] ^ (value >> 8) }
        return value ^ 0xFFFF_FFFF
    }
}

private extension Data {
    /// A number with its smallest byte first, as a ZIP has them.
    mutating func add(_ number: UInt16) {
        append(UInt8(number & 0xFF))
        append(UInt8(number >> 8))
    }

    mutating func add(_ number: UInt32) {
        add(UInt16(number & 0xFFFF))
        add(UInt16(number >> 16))
    }
}
