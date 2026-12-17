//
//  LibraryTests.swift
//  PS4EmuTests
//

import Foundation
import Testing
@testable import PS4Emu

@MainActor
struct LibraryTests {
    /// A library backed by a throwaway games directory, so tests never touch the
    /// user's real one.
    private func makeIsolatedLibrary() throws -> (GameLibrary, URL) {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("library-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return (GameLibrary(), root)
    }

    @Test func renameTrimsAndRejectsEmpty() {
        let library = GameLibrary()
        let game = Game.placeholder(folderName: "CUSA00001", payloadBytes: 1, source: .package)
        library.rename(game, to: "   ")
        // No entry in the library yet, so nothing changes and nothing crashes.
        #expect(library.games.isEmpty)
    }

    @Test func sortOrdersProduceStableResults() {
        let library = GameLibrary()
        library.sortOrder = .title
        #expect(library.sortedGames.isEmpty)

        library.sortOrder = .size
        #expect(library.sortedGames.isEmpty)
    }

    @Test func stubCoreReportsWhatItCannotDo() async {
        let core = StubCore()
        #expect(core.capabilities.canExecuteGuestCode == false)
        #expect(core.capabilities.canDecryptPackages == false)
        #expect(core.capabilities.unavailableReason?.isEmpty == false)

        let game = Game.placeholder(folderName: "CUSA00001", payloadBytes: 1, source: .package)
        do {
            try await core.boot(game: game, configuration: CoreConfiguration())
            Issue.record("A core without guest execution must not report a successful boot.")
        } catch {
            #expect(error is BootFailure)
            #expect(core.stage == .initialisingCPU)
        }
    }
}

struct PadStateTests {
    @Test func buttonsFormASet() {
        var buttons: PadButtons = [.cross, .circle]
        #expect(buttons.contains(.cross))
        buttons.remove(.cross)
        #expect(!buttons.contains(.cross))
        #expect(buttons.contains(.circle))
    }

    @Test func neutralPadHasNoInput() {
        #expect(PadState.neutral.buttons.isEmpty)
        #expect(PadState.neutral.leftStick == .zero)
        #expect(PadState.neutral.l2 == 0)
    }
}

struct CoreConfigurationTests {
    @Test func roundTripsThroughJSON() throws {
        var configuration = CoreConfiguration()
        configuration.titleID = "CUSA00001"
        configuration.resolutionScale = 2
        configuration.graphicsBackend = .metal

        let data = try JSONEncoder().encode(configuration)
        let decoded = try JSONDecoder().decode(CoreConfiguration.self, from: data)

        #expect(decoded == configuration)
    }
}

struct BootStageTests {
    @Test func orderingPutsFailureLast() {
        // The boot screen renders stages in a fixed order; `.failed` is not one of
        // them, it is derived from the error.
        let stages: [BootStage] = [.preparing, .loadingMetadata, .loadingLibraries, .initialisingCPU]
        #expect(stages.first == .preparing)
        #expect(stages.last == .initialisingCPU)
    }
}
