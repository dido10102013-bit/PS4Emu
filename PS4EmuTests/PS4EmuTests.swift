//
//  PS4EmuTests.swift
//  PS4EmuTests
//

import Testing
@testable import PS4Emu

/// Smoke tests that the app's public models are wired together.
struct PS4EmuTests {

    @Test func gameDirectoryLivesInDocuments() {
        #expect(Game.gamesDirectory.lastPathComponent == "Games")
        #expect(Game.gamesDirectory.path.contains("Documents"))
    }

    @Test func placeholderGameIsDisplayable() {
        let game = Game.placeholder(folderName: "CUSA00001", payloadBytes: 42_000_000_000, source: .package)
        #expect(game.displayTitle == "CUSA00001")
        #expect(!game.formattedSize.isEmpty)
        #expect(game.subtitle.isEmpty)
    }
}
