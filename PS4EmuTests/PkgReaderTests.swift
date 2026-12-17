//
//  PkgReaderTests.swift
//  PS4EmuTests
//

import Foundation
import Testing
@testable import PS4Emu

/// Builds a minimal but structurally faithful PS4 package: header, entry table,
/// then payloads.
enum PkgFixture {
    struct Spec {
        let id: UInt32
        let payload: [UInt8]
    }

    static func make(_ specs: [Spec], type: UInt32 = 0x1A, contentID: String = "UP0001-CUSA00001_00-0000000000000000") throws -> URL {
        let headerSize = 0x400
        let tableOffset = headerSize
        let tableSize = specs.count * PkgEntry.tableEntrySize
        let payloadStart = tableOffset + tableSize

        var bytes = [UInt8](repeating: 0, count: headerSize)
        write(be32: PkgHeader.magic, into: &bytes, at: 0x00)
        write(be32: type, into: &bytes, at: 0x04)
        write(be32: UInt32(specs.count), into: &bytes, at: 0x14)
        write(be32: UInt32(tableOffset), into: &bytes, at: 0x20)

        let contentBytes = Array(contentID.utf8).prefix(36)
        for (index, byte) in contentBytes.enumerated() {
            bytes[0x400 - 0x40 + index] = byte
        }

        var table = [UInt8](repeating: 0, count: tableSize)
        var payloads: [UInt8] = []
        var cursor = payloadStart

        for (index, spec) in specs.enumerated() {
            let base = index * PkgEntry.tableEntrySize
            write(be32: spec.id, into: &table, at: base)
            write(be32: UInt32(cursor), into: &table, at: base + 16)
            write(be32: UInt32(spec.payload.count), into: &table, at: base + 20)
            payloads.append(contentsOf: spec.payload)
            cursor += spec.payload.count
        }

        let bodySize = payloads.count
        write(be64: UInt64(bodySize), into: &bytes, at: 0x28)
        write(be64: UInt64(bodySize), into: &bytes, at: 0x30)

        let final = bytes + table + payloads
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("fixture-\(UUID().uuidString).pkg")
        try Data(final).write(to: url)
        return url
    }

    /// A minimal valid PARAM.SFO, produced the same way the SFO tests do.
    static func paramSfoBytes(title: String = "Sonic Mania", titleID: String = "CUSA07023") -> [UInt8] {
        let data = SfoFixture.data(entries: [
            .string("APP_VER", "01.00"),
            .string("CATEGORY", "gd"),
            .string("TITLE", title),
            .string("TITLE_ID", titleID),
        ])
        return [UInt8](data)
    }

    /// A 1×1 PNG.
    static let tinyPNG: [UInt8] = [
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
        0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
        0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
        0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
        0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
        0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
        0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
        0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
        0x42, 0x60, 0x82,
    ]

    /// What a retail package's encrypted PARAM.SFO looks like: opaque bytes.
    static let encryptedBlob: [UInt8] = (0..<512).map { UInt8(($0 &* 37 &+ 11) % 251) }

    // MARK: - Writing helpers

    private static func write(be32 value: UInt32, into bytes: inout [UInt8], at offset: Int) {
        bytes[offset] = UInt8((value >> 24) & 0xFF)
        bytes[offset + 1] = UInt8((value >> 16) & 0xFF)
        bytes[offset + 2] = UInt8((value >> 8) & 0xFF)
        bytes[offset + 3] = UInt8(value & 0xFF)
    }

    private static func write(be64 value: UInt64, into bytes: inout [UInt8], at offset: Int) {
        for index in 0..<8 {
            bytes[offset + index] = UInt8((value >> (8 * UInt64(7 - index))) & 0xFF)
        }
    }
}

struct PkgReaderTests {
    @Test func readsHeaderFields() throws {
        let url = try PkgFixture.make([.init(id: PkgEntry.paramSfo, payload: PkgFixture.paramSfoBytes())])
        defer { try? FileManager.default.removeItem(at: url) }

        let reader = try PkgReader(url: url)
        let header = try reader.readHeader()

        #expect(header.type == 0x1A)
        #expect(header.entryCount == 1)
        #expect(header.contentID == "UP0001-CUSA00001_00-0000000000000000")
        #expect(header.kindDescription == "Retail package")
        #expect(header.bodySize == UInt64(PkgFixture.paramSfoBytes().count))
    }

    @Test func rejectsFileWithWrongMagic() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("bad-\(UUID().uuidString).pkg")
        try Data([UInt8](repeating: 0x41, count: 0x500)).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        let reader = try PkgReader(url: url)
        #expect(throws: PkgError.self) {
            try reader.readHeader()
        }
    }

    @Test func rejectsFileShorterThanHeader() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("short-\(UUID().uuidString).pkg")
        try Data([0x7F, 0x43, 0x4E, 0x54]).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        let reader = try PkgReader(url: url)
        #expect(throws: PkgError.self) {
            try reader.readHeader()
        }
    }

    @Test func readsPlaintextParamSfoAndIcon() throws {
        let url = try PkgFixture.make([
            .init(id: PkgEntry.paramSfo, payload: PkgFixture.paramSfoBytes()),
            .init(id: PkgEntry.icon0, payload: PkgFixture.tinyPNG),
        ])
        defer { try? FileManager.default.removeItem(at: url) }

        let reader = try PkgReader(url: url)
        let header = try reader.readHeader()
        let entries = try reader.readEntries(header)

        #expect(entries.count == 2)
        #expect(entries.map(\.name) == ["PARAM.SFO", "ICON0"])

        let sfo = try reader.plaintextParamSfo(in: entries)
        #expect(sfo?.string("TITLE") == "Sonic Mania")
        #expect(sfo?.string("TITLE_ID") == "CUSA07023")

        let icon = try reader.plaintextIcon(in: entries)
        #expect(icon != nil)
        #expect(icon?.count == PkgFixture.tinyPNG.count)
    }

    /// The important honest case: an encrypted entry must not be mistaken for
    /// metadata.
    @Test func encryptedParamSfoYieldsNoMetadata() throws {
        let url = try PkgFixture.make([
            .init(id: PkgEntry.paramSfo, payload: PkgFixture.encryptedBlob),
        ])
        defer { try? FileManager.default.removeItem(at: url) }

        let reader = try PkgReader(url: url)
        let header = try reader.readHeader()
        let entries = try reader.readEntries(header)

        #expect(try reader.plaintextParamSfo(in: entries) == nil)
    }

    @Test func missingEntriesReturnNil() throws {
        let url = try PkgFixture.make([.init(id: PkgEntry.pic1, payload: [1, 2, 3, 4])])
        defer { try? FileManager.default.removeItem(at: url) }

        let reader = try PkgReader(url: url)
        let header = try reader.readHeader()
        let entries = try reader.readEntries(header)

        #expect(try reader.plaintextParamSfo(in: entries) == nil)
        #expect(try reader.plaintextIcon(in: entries) == nil)
    }
}

struct UIImageDecoderTests {
    @Test func recognisesPNG() {
        #expect(UIImageDecoder.looksLikeImage(Data(PkgFixture.tinyPNG)))
    }

    @Test func recognisesJPEG() {
        #expect(UIImageDecoder.looksLikeImage(Data([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10])))
    }

    @Test func rejectsOpaqueBytes() {
        #expect(!UIImageDecoder.looksLikeImage(Data(PkgFixture.encryptedBlob)))
        #expect(!UIImageDecoder.looksLikeImage(Data([0x00, 0x01])))
    }
}
