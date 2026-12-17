//
//  ParamSfo.swift
//  PS4Emu
//

import Foundation

/// A single value held by a PARAM.SFO table.
enum SfoValue: Equatable, Sendable {
    /// A UTF-8 string, with any trailing terminator already stripped.
    case string(String)
    /// A 32-bit integer (`dataFormat` 0x0404).
    case integer(UInt32)
    /// Anything whose format we do not interpret.
    case binary([UInt8])
}

enum SfoError: LocalizedError, Equatable {
    case tooShort(Int)
    case badMagic([UInt8])
    case malformed(String)

    var errorDescription: String? {
        switch self {
        case .tooShort(let count):
            return "PARAM.SFO is only \(count) bytes; the 20-byte header alone does not fit."
        case .badMagic(let found):
            let hex = found.map { String(format: "%02X", $0) }.joined(separator: " ")
            return "Not a PARAM.SFO: expected the magic 00 50 53 46, found \(hex)."
        case .malformed(let reason):
            return "PARAM.SFO is malformed: \(reason)."
        }
    }
}

/// A parsed PlayStation parameter table (`PARAM.SFO`).
///
/// Layout, every integer little-endian:
///
///     0x00  magic          4 bytes   "\0PSF"
///     0x04  version        UInt32
///     0x08  keyTableStart  UInt32    absolute offset of the key strings
///     0x0C  dataTableStart UInt32    absolute offset of the value blobs
///     0x10  entryCount     UInt32
///     0x14  entries        entryCount × 16 bytes
///
/// Each 16-byte index entry:
///
///     0x00  keyOffset   UInt16   offset into the key table
///     0x02  dataFormat  UInt16   0x0004 UTF-8 (unterminated), 0x0204 UTF-8 (NUL-terminated),
///                                0x0404 UInt32
///     0x04  dataLength  UInt32   bytes actually used
///     0x08  dataMaxLen  UInt32   bytes reserved (always ≥ dataLength)
///     0x0C  dataOffset  UInt32   offset into the data table
///
/// The same format is used by PS3, PS Vita and PS4; nothing here is PS4-specific
/// beyond the keys the library reads.
struct ParamSfo: Equatable, Sendable {
    static let magic: [UInt8] = [0x00, 0x50, 0x53, 0x46]
    static let headerSize = 20
    static let indexEntrySize = 16

    let version: UInt32
    /// Every entry in the table, keyed by its name.
    let entries: [String: SfoValue]

    subscript(key: String) -> SfoValue? { entries[key] }

    func string(_ key: String) -> String? {
        guard case .string(let value)? = entries[key] else { return nil }
        return value
    }

    func uint32(_ key: String) -> UInt32? {
        guard case .integer(let value)? = entries[key] else { return nil }
        return value
    }

    /// Entry names in a stable order, for display.
    var sortedKeys: [String] { entries.keys.sorted() }

    // MARK: - Parsing

    static func parse(_ data: Data) throws -> ParamSfo {
        try parse([UInt8](data))
    }

    static func parse(_ bytes: [UInt8]) throws -> ParamSfo {
        guard bytes.count >= headerSize else {
            throw SfoError.tooShort(bytes.count)
        }
        let magicBytes = Array(bytes[0..<4])
        guard magicBytes == magic else {
            throw SfoError.badMagic(magicBytes)
        }

        let version = le32(bytes, 4)
        let keyTableStart = Int(le32(bytes, 8))
        let dataTableStart = Int(le32(bytes, 12))
        let entryCount = Int(le32(bytes, 16))

        guard keyTableStart >= headerSize, keyTableStart <= bytes.count else {
            throw SfoError.malformed("key table starts at \(keyTableStart), outside the file")
        }
        guard dataTableStart >= headerSize, dataTableStart <= bytes.count else {
            throw SfoError.malformed("data table starts at \(dataTableStart), outside the file")
        }
        let indexEnd = headerSize + entryCount * indexEntrySize
        guard indexEnd >= headerSize, indexEnd <= bytes.count else {
            throw SfoError.malformed("\(entryCount) index entries need \(indexEnd) bytes but the file is \(bytes.count)")
        }

        var entries: [String: SfoValue] = [:]
        entries.reserveCapacity(entryCount)

        for index in 0..<entryCount {
            let base = headerSize + index * indexEntrySize
            let keyOffset = Int(le16(bytes, base))
            let format = le16(bytes, base + 2)
            let length = Int(le32(bytes, base + 4))
            // dataMaxLen (base + 8) is the reserved width, not the used width; only
            // `length` matters when reading.
            let dataOffset = Int(le32(bytes, base + 12))

            let keyStart = keyTableStart + keyOffset
            guard keyStart < bytes.count else {
                throw SfoError.malformed("entry \(index) has its key outside the file")
            }
            let keyBytes = bytes[keyStart..<min(bytes.count, keyStart + 512)].prefix { $0 != 0 }
            guard let key = String(bytes: keyBytes, encoding: .utf8), !key.isEmpty else {
                throw SfoError.malformed("entry \(index) has no readable key name")
            }

            let valueStart = dataTableStart + dataOffset
            guard valueStart >= 0, valueStart <= bytes.count, length >= 0 else {
                throw SfoError.malformed("entry “\(key)” points outside the file")
            }
            // A truncated final entry is tolerated rather than fatal: clamp to what is there.
            let valueEnd = min(bytes.count, valueStart + length)
            let raw = Array(bytes[valueStart..<valueEnd])

            entries[key] = decode(raw: raw, format: format, declaredLength: length)
        }

        return ParamSfo(version: version, entries: entries)
    }

    private static func decode(raw: [UInt8], format: UInt16, declaredLength: Int) -> SfoValue {
        switch format {
        case 0x0404:
            // UInt32. Tolerate a short read by backing the missing bytes with zero.
            var value: UInt32 = 0
            for (index, byte) in raw.prefix(4).enumerated() {
                value |= UInt32(byte) << (8 * index)
            }
            return .integer(value)
        case 0x0004, 0x0204:
            var text = raw
            // 0x0204 includes the terminator in its length; either way, drop trailing NULs.
            while text.last == 0 { text.removeLast() }
            let string = String(bytes: text, encoding: .utf8)
                ?? String(decoding: text, as: UTF8.self)
            return .string(string)
        default:
            _ = declaredLength
            return .binary(raw)
        }
    }

    private static func le16(_ bytes: [UInt8], _ offset: Int) -> UInt16 {
        guard offset + 2 <= bytes.count else { return 0 }
        return UInt16(bytes[offset]) | (UInt16(bytes[offset + 1]) << 8)
    }

    private static func le32(_ bytes: [UInt8], _ offset: Int) -> UInt32 {
        guard offset + 4 <= bytes.count else { return 0 }
        return UInt32(bytes[offset])
            | (UInt32(bytes[offset + 1]) << 8)
            | (UInt32(bytes[offset + 2]) << 16)
            | (UInt32(bytes[offset + 3]) << 24)
    }
}
