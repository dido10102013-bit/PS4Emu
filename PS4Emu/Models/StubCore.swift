//
//  StubCore.swift
//  PS4Emu
//

import Foundation

/// The core that ships with the app today.
///
/// It walks the boot sequence a real core would walk, then stops at the first
/// step it genuinely cannot do and says which one. That is deliberate: a boot
/// screen that showed a fake game frame would be a lie, and the point of this
/// boundary is that the missing half is visible rather than hidden.
@MainActor
final class StubCore: EmulationCore {
    private(set) var stage: BootStage = .stopped
    var onFrame: ((UInt64) -> Void)?

    let capabilities = CoreCapabilities(
        canExecuteGuestCode: false,
        canDecryptPackages: false,
        unavailableReason: """
            This build has no emulator core linked in. Executing PS4 code needs an \
            x86-64 interpreter/JIT for ARM64 (shadPS4's FEXCore port), a Vulkan or \
            Metal GPU backend, and HLE implementations of the PS4 system libraries.
            None of those are part of this app yet.
            """
    )

    /// The stage a real core would fail at first in this build.
    private let blockingStage = BootStage.initialisingCPU

    func boot(game: Game, configuration: CoreConfiguration) async throws {
        stage = .preparing
        try await step(delay: .milliseconds(220))

        stage = .loadingMetadata
        try await step(delay: .milliseconds(220))

        stage = .loadingLibraries
        try await step(delay: .milliseconds(180))

        stage = blockingStage
        try await step(delay: .milliseconds(260))

        throw BootFailure.notImplemented(
            stage: blockingStage,
            detail: capabilities.unavailableReason ?? "No emulator core is linked in."
        )
    }

    func pause() {
        if stage == .running { stage = .stopped }
    }

    func resume() {}

    func shutdown() {
        stage = .stopped
    }

    func send(_ pad: PadState) {}

    private func step(delay: Duration) async throws {
        try await Task.sleep(for: delay)
        try Task.checkCancellation()
    }
}
