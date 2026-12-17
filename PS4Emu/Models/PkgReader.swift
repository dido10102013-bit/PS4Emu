//
//  PkgReader.swift
//  PS4Emu
//

import Foundation

enum PkgError: LocalizedError {
    case tooShort(Int)
    case badMagic(UInt32)
    case unreadable(String)
    case entryOutOfRange(String)

    var errorDescription: String? {
        switch self {
        case .tooShort(let count):
            return "The package is only \(count) bytes; the 0x400-byte header does not fit."
        case .badMagic(let magic):
            return String(format: "Not a PS4 package: expected the magic 7F 43 4E 54, found %08X.", magic)
        case .unreadable(let what):
            return "Could not read the package: \(what)."
        case .entryOutOfRange(let name):
            return "The “\(name)” entry points past the end of the package."
        }
    }
}

/// The fixed part of a PS4 package header.
///
/// Integer widths and offsets below follow the container layout shared by the PS4
/// and PS5: a 16-byte block of counts, the table offset, then 64-bit body metrics.
/// Only `tableOffset`, `entryCount` and `contentID` are used by the rest of the app;
/// the body metrics are reported for diagnostics.
struct PkgHeader: Equatable, Sendable {
    static let magic: UInt32 = 0x7F43_4E54
    /// Bytes needed to reach the end of the content id at 0x400.
    static let minimumLength = 0x400 + 36

    let type: UInt32
    let tableOffset: UInt32
    let entryCount: UInt32
    let bodyOffset: UInt64
    let bodySize: UInt64
    let contentID: String

    /// Human-readable package kind, from the `pkg_type` field.
    var kindDescription: String {
        switch type {
        case 0x1A: return "Retail package"
        case 0x1B: return "Debug package"
        case 0x1C: return "Fake / homebrew package"
        default: return String(format: "Package (type 0x%X)", type)
        }
    }
}

/// One row of a package's entry table.
///
/// `id` is both the entry's identity and its kind: the catalogue below is the
/// documented set of entry identifiers, which is why a package can be inspected
/// without decrypting it.
struct PkgEntry: Equatable, Sendable {
    let id: UInt32
    let flags1: UInt32
    let flags2: UInt32
    let offset: UInt32
    let size: UInt32

    static let tableEntrySize = 32

    static let paramSfo: UInt32 = 0x1000
    static let icon0: UInt32 = 0x1200
    static let pic1: UInt32 = 0x1205
    static let pic0: UInt32 = 0x1006
    static let snd0: UInt32 = 0x1007
    static let entryKeys: UInt32 = 0x0010
    static let licenseDat: UInt32 = 0x0400

    /// Names for the entries this app knows about.
    static let catalogue: [UInt32: String] = [
        0x0001: "DIGESTS",
        0x0010: "ENTRY_KEYS",
        0x0020: "IMAGE_KEY",
        0x0040: "GENERAL_DIGESTS",
        0x0100: "METAS",
        0x0200: "NAMES",
        0x0400: "LICENSE_DAT",
        0x0410: "LICENSE_INFO",
        0x1000: "PARAM.SFO",
        0x1001: "PLAYGO_CHUNK_DAT",
        0x1002: "PLAYGO_CHUNK_SHA",
        0x1003: "PRONUNCIATION_XML",
        0x1004: "PRONUNCIATION_SIG",
        0x1005: "PIC1",
        0x1006: "PIC0",
        0x1007: "SND0",
        0x1200: "ICON0",
        0x1201: "ICON0_SIG0",
    ]

    var name: String {
        PkgEntry.catalogue[id] ?? String(format: "Entry 0x%04X", id)
    }

    /// Entries whose contents are AES-encrypted in a retail package.
    var isSensitiveToEncryption: Bool {
        id >= 0x1000
    }
}

/// Reads a PS4 package container by seeking, so a multi-gigabyte file never has to
/// be held in memory.
final class PkgReader {
    private let handle: FileHandle
    let fileSize: UInt64

    init(url: URL) throws {
        handle = try FileHandle(forReadingFrom: url)
        fileSize = try handle.seekToEnd()
    }

    deinit {
        try? handle.close()
    }

    // MARK: - Reading

    private func read(at offset: UInt64, count: Int) throws -> [UInt8] {
        guard count > 0 else { return [] }
        guard offset <= fileSize, UInt64(count) <= fileSize - offset else {
            throw PkgError.unreadable("asked for \(count) bytes at \(offset) in a \(fileSize)-byte file")
        }
        try handle.seek(toOffset: offset)
        guard let data = try handle.read(upToCount: count), data.count == count else {
            throw PkgError.unreadable("the file ended after \(offset) bytes")
        }
        return [UInt8](data)
    }

    // MARK: - Header

    func readHeader() throws -> PkgHeader {
        guard fileSize >= UInt64(PkgHeader.minimumLength) else {
            throw PkgError.tooShort(Int(fileSize))
        }
        let bytes = try read(at: 0, count: PkgHeader.minimumLength)
        let magic = be32(bytes, 0)
        guard magic == PkgHeader.magic else {
            throw PkgError.badMagic(magic)
        }

        let contentBytes = Array(bytes[0x400..<(0x400 + 36)])
        let contentID = String(bytes: contentBytes.prefix { $0 != 0 }, encoding: .utf8) ?? ""

        return PkgHeader(
            type: be32(bytes, 0x04),
            tableOffset: be32(bytes, 0x20),
            entryCount: be32(bytes, 0x14),
            bodyOffset: be64(bytes, 0x28),
            bodySize: be64(bytes, 0x30),
            contentID: contentID
        )
    }

    // MARK: - Entry table

    func readEntries(_ header: PkgHeader) throws -> [PkgEntry] {
        let count = Int(header.entryCount)
        guard count > 0, count < 65_536 else {
            throw PkgError.unreadable("the entry count (\(count)) is not plausible")
        }
        let byteCount = count * PkgEntry.tableEntrySize
        guard UInt64(header.tableOffset) + UInt64(byteCount) <= fileSize else {
            throw PkgError.entryOutOfRange("entry table")
        }

        let bytes = try read(at: UInt64(header.tableOffset), count: byteCount)
        var entries: [PkgEntry] = []
        entries.reserveCapacity(count)
        for index in 0..<count {
            let base = index * PkgEntry.tableEntrySize
            entries.append(
                PkgEntry(
                    id: be32(bytes, base),
                    flags1: be32(bytes, base + 4),
                    flags2: be32(bytes, base + 8),
                    offset: be32(bytes, base + 16),
                    size: be32(bytes, base + 20)
                )
            )
        }
        return entries
    }

    func entry(withID id: UInt32, in entries: [PkgEntry]) -> PkgEntry? {
        entries.first { $0.id == id }
    }

    // MARK: - Payload

    /// Reads an entry's bytes. In a retail package these are AES-CBC encrypted and
    /// this returns ciphertext; callers validate what they get rather than assuming.
    func readPayload(of entry: PkgEntry, limit: Int = 16 * 1024 * 1024) throws -> [UInt8] {
        let size = Int(entry.size)
        guard size > 0, size <= limit else {
            throw PkgError.entryOutOfRange(entry.name)
        }
        guard UInt64(entry.offset) + UInt64(size) <= fileSize else {
            throw PkgError.entryOutOfRange(entry.name)
        }
        return try read(at: UInt64(entry.offset), count: size)
    }

    /// Locates `PARAM.SFO` and returns it only if the bytes are genuinely a PSF table.
    ///
    /// This is the honest test: the entry's own magic decides, so an encrypted
    /// entry yields `nil` here rather than garbage metadata.
    func plaintextParamSfo(in entries: [PkgEntry]) throws -> ParamSfo? {
        guard let entry = entry(withID: PkgEntry.paramSfo, in: entries) else { return nil }
        let payload = try readPayload(of: entry, limit: 4 * 1024 * 1024)
        guard payload.count >= ParamSfo.headerSize, Array(payload[0..<4]) == ParamSfo.magic else {
            return nil
        }
        return try ParamSfo.parse(payload)
    }

    /// Returns `ICON0` bytes when they decode as an image.
    func plaintextIcon(in entries: [PkgEntry]) throws -> Data? {
        guard let entry = entry(withID: PkgEntry.icon0, in: entries) else { return nil }
        let payload = try readPayload(of: entry, limit: 8 * 1024 * 1024)
        let data = Data(payload)
        guard UIImageDecoder.looksLikeImage(data) else { return nil }
        return data
    }

    // MARK: - Big-endian helpers
    //
    // The package header is the one structure in this app stored big-endian; the
    // PARAM.SFO inside it is little-endian.

    private func be32(_ bytes: [UInt8], _ offset: Int) -> UInt32 {
        guard offset + 4 <= bytes.count else { return 0 }
        return (UInt32(bytes[offset]) << 24)
            | (UInt32(bytes[offset + 1]) << 16)
            | (UInt32(bytes[offset + 2]) << 8)
            | UInt32(bytes[offset + 3])
    }

    private func be64(_ bytes: [UInt8], _ offset: Int) -> UInt64 {
        guard offset + 8 <= bytes.count else { return 0 }
        var value: UInt64 = 0
        for index in 0..<8 {
            value = (value << 8) | UInt64(bytes[offset + index])
        }
        return value
    }
}

/// Cheap signature checks for the image formats a cover art entry may hold.
enum UIImageDecoder {
    static func looksLikeImage(_ data: Data) -> Bool {
        let bytes = [UInt8](data.prefix(8))
        guard bytes.count >= 4 else { return false }
        let png: [UInt8] = [0x89, 0x50, 0x4E, 0x47]
        let jpeg: [UInt8] = [0xFF, 0xD8, 0xFF]
        return Array(bytes.prefix(4)) == png || Array(bytes.prefix(3)) == jpeg
    }
}
