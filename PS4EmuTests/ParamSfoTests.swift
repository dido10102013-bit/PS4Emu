//
//  ParamSfoTests.swift
//  PS4EmuTests
//

import Foundation
import Testing
@testable import PS4Emu

/// Builds PARAM.SFO fixtures byte by byte so the parser is tested against the
/// documented layout rather than against its own output.
enum SfoFixture {
    struct Entry {
        let key: String
        let format: UInt16
        let payload: [UInt8]
        /// Reserved width; defaults to the payload length rounded up to 4 bytes.
        let maxLength: UInt32?

        init(key: String, format: UInt16, payload: [UInt8], maxLength: UInt32? = nil) {
            self.key = key
            self.format = format
            self.payload = payload
            self.maxLength = maxLength
        }

        static func string(_ key: String, _ value: String) -> Entry {
            Entry(
                key: key,
                format: 0x0204,
                payload: Array(value.utf8) + [0],
                maxLength: UInt32((value.utf8.count + 1 + 3) & ~3)
            )
        }

        static func integer(_ key: String, _ value: UInt32) -> Entry {
            Entry(
                key: key,
                format: 0x0404,
                payload: [
                    UInt8(value & 0xFF),
                    UInt8((value >> 8) & 0xFF),
                    UInt8((value >> 16) & 0xFF),
                    UInt8((value >> 24) & 0xFF),
                ],
                maxLength: 4
            )
        }
    }

    static func data(entries: [Entry], version: UInt32 = 0x0000_0101) -> Data {
        let headerSize = 20
        let indexSize = entries.count * 16

        // Key table: every key plus its NUL, in entry order.
        var keyTable: [UInt8] = []
        var keyOffsets: [UInt16] = []
        for entry in entries {
            keyOffsets.append(UInt16(keyTable.count))
            keyTable.append(contentsOf: Array(entry.key.utf8))
            keyTable.append(0)
        }

        // Data table: each payload, padded out to its reserved width.
        var dataTable: [UInt8] = []
        var dataOffsets: [UInt32] = []
        for entry in entries {
            dataOffsets.append(UInt32(dataTable.count))
            dataTable.append(contentsOf: entry.payload)
            let reserved = Int(entry.maxLength ?? UInt32((entry.payload.count + 3) & ~3))
            if reserved > entry.payload.count {
                dataTable.append(contentsOf: [UInt8](repeating: 0, count: reserved - entry.payload.count))
            }
        }

        let keyTableStart = headerSize + indexSize
        let dataTableStart = keyTableStart + keyTable.count

        var bytes: [UInt8] = []
        bytes.append(contentsOf: ParamSfo.magic)
        bytes.append(contentsOf: le32(version))
        bytes.append(contentsOf: le32(UInt32(keyTableStart)))
        bytes.append(contentsOf: le32(UInt32(dataTableStart)))
        bytes.append(contentsOf: le32(UInt32(entries.count)))

        for (index, entry) in entries.enumerated() {
            bytes.append(contentsOf: le16(keyOffsets[index]))
            bytes.append(contentsOf: le16(entry.format))
            bytes.append(contentsOf: le32(UInt32(entry.payload.count)))
            bytes.append(contentsOf: le32(entry.maxLength ?? UInt32((entry.payload.count + 3) & ~3)))
            bytes.append(contentsOf: le32(dataOffsets[index]))
        }

        bytes.append(contentsOf: keyTable)
        bytes.append(contentsOf: dataTable)
        return Data(bytes)
    }

    private static func le16(_ value: UInt16) -> [UInt8] {
        [UInt8(value & 0xFF), UInt8((value >> 8) & 0xFF)]
    }

    private static func le32(_ value: UInt32) -> [UInt8] {
        [
            UInt8(value & 0xFF),
            UInt8((value >> 8) & 0xFF),
            UInt8((value >> 16) & 0xFF),
            UInt8((value >> 24) & 0xFF),
        ]
    }
}

struct ParamSfoTests {
    @Test func readsTitleIDTitleAndVersion() throws {
        let data = SfoFixture.data(entries: [
            .string("APP_VER", "01.00"),
            .string("CATEGORY", "gd"),
            .string("CONTENT_ID", "UP0001-CUSA00001_00-0000000000000000"),
            .string("TITLE", "Bloodborne"),
            .string("TITLE_ID", "CUSA00001"),
            .integer("PARENTAL_LEVEL", 5),
        ])

        let sfo = try ParamSfo.parse(data)

        #expect(sfo.string("TITLE") == "Bloodborne")
        #expect(sfo.string("TITLE_ID") == "CUSA00001")
        #expect(sfo.string("APP_VER") == "01.00")
        #expect(sfo.string("CATEGORY") == "gd")
        #expect(sfo.string("CONTENT_ID") == "UP0001-CUSA00001_00-0000000000000000")
        #expect(sfo.uint32("PARENTAL_LEVEL") == 5)
        #expect(sfo.sortedKeys.count == 6)
    }

    @Test func stripsStringTerminatorAndPadding() throws {
        let data = SfoFixture.data(entries: [.string("TITLE", "Journey")])
        let sfo = try ParamSfo.parse(data)
        #expect(sfo.string("TITLE") == "Journey")
        #expect(sfo.string("TITLE")?.utf8.count == 7)
    }

    @Test func handlesNonASCIIUTF8Titles() throws {
        let data = SfoFixture.data(entries: [.string("TITLE", "龍が如く 極")])
        let sfo = try ParamSfo.parse(data)
        #expect(sfo.string("TITLE") == "龍が如く 極")
    }

    @Test func readsUntruncatedFormat0004String() throws {
        // 0x0004 strings declare their own length and carry no terminator.
        let data = SfoFixture.data(entries: [
            SfoFixture.Entry(key: "TITLE", format: 0x0004, payload: Array("Sonic Mania".utf8))
        ])
        let sfo = try ParamSfo.parse(data)
        #expect(sfo.string("TITLE") == "Sonic Mania")
    }

    @Test func rejectsBadMagic() {
        var bytes = [UInt8](SfoFixture.data(entries: [.string("TITLE", "X")]))
        bytes[1] = 0xFF
        #expect(throws: SfoError.self) {
            try ParamSfo.parse(bytes)
        }
    }

    @Test func rejectsTruncatedFile() {
        let bytes = [UInt8](repeating: 0, count: 8)
        #expect(throws: SfoError.self) {
            try ParamSfo.parse(bytes)
        }
    }

    @Test func rejectsEntryTablePastEndOfFile() {
        var bytes = [UInt8](SfoFixture.data(entries: [.string("TITLE", "X")]))
        // Claim 4096 entries in a file far too small to hold them.
        bytes[16] = 0x00
        bytes[17] = 0x10
        bytes[18] = 0x00
        bytes[19] = 0x00
        #expect(throws: SfoError.self) {
            try ParamSfo.parse(bytes)
        }
    }

    @Test func emptyEntryTableIsValid() throws {
        let data = SfoFixture.data(entries: [])
        let sfo = try ParamSfo.parse(data)
        #expect(sfo.entries.isEmpty)
        #expect(sfo.string("TITLE") == nil)
    }
}

struct GameMetadataTests {
    @Test func buildsGameFromSfo() throws {
        let data = SfoFixture.data(entries: [
            .string("TITLE", "Bloodborne"),
            .string("TITLE_ID", "CUSA00001"),
            .string("APP_VER", "01.00"),
            .string("CATEGORY", "gd"),
        ])
        let sfo = try ParamSfo.parse(data)

        let game = Game.make(
            from: sfo,
            folderName: "CUSA00001",
            payloadBytes: 42_000_000_000,
            source: .package,
            hasCoverArt: true,
            fallbackTitle: "bloodborne"
        )

        #expect(game.id == "CUSA00001")
        #expect(game.title == "Bloodborne")
        #expect(game.titleID == "CUSA00001")
        #expect(game.subtitle == "CUSA00001 · 01.00 · gd")
        #expect(game.hasCoverArt)
    }

    @Test func fallsBackToFileNameWhenTitleIsMissing() throws {
        let sfo = try ParamSfo.parse(SfoFixture.data(entries: [.string("APP_VER", "01.00")]))
        let game = Game.make(
            from: sfo,
            folderName: "imported",
            payloadBytes: 0,
            source: .package,
            hasCoverArt: false,
            fallbackTitle: "imported"
        )
        #expect(game.id == "imported")
        #expect(game.title == "imported")
        #expect(game.titleID.isEmpty)
    }
}
