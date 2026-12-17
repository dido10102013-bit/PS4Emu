//
//  EmulatorCore.swift
//  PS4Emu
//

import Foundation

/// One emulated pad sample, in the shape a core feeds its input layer.
struct PadState: Equatable, Sendable {
    var buttons: PadButtons = []
    /// Sticks in −1…1, y up.
    var leftStick: CGPoint = .zero
    var rightStick: CGPoint = .zero
    var l2: Float = 0
    var r2: Float = 0

    static let neutral = PadState()
}

struct PadButtons: OptionSet, Hashable, Sendable {
    let rawValue: UInt32

    static let cross = PadButtons(rawValue: 1 << 0)
    static let circle = PadButtons(rawValue: 1 << 1)
    static let square = PadButtons(rawValue: 1 << 2)
    static let triangle = PadButtons(rawValue: 1 << 3)
    static let l1 = PadButtons(rawValue: 1 << 4)
    static let r1 = PadButtons(rawValue: 1 << 5)
    static let l2 = PadButtons(rawValue: 1 << 6)
    static let r2 = PadButtons(rawValue: 1 << 7)
    static let l3 = PadButtons(rawValue: 1 << 8)
    static let r3 = PadButtons(rawValue: 1 << 9)
    static let options = PadButtons(rawValue: 1 << 10)
    static let touchpad = PadButtons(rawValue: 1 << 11)
    static let up = PadButtons(rawValue: 1 << 12)
    static let down = PadButtons(rawValue: 1 << 13)
    static let left = PadButtons(rawValue: 1 << 14)
    static let right = PadButtons(rawValue: 1 << 15)
    static let ps = PadButtons(rawValue: 1 << 16)
}

/// Where a boot attempt got to. Reported verbatim by the boot screen, so a missing
/// piece of the emulator is named rather than glossed over.
enum BootStage: String, Equatable, Sendable {
    case preparing = "Preparing the game folder"
    case loadingMetadata = "Loading metadata"
    case initialisingCPU = "Initialising the guest CPU"
    case initialisingGPU = "Initialising the graphics backend"
    case loadingLibraries = "Loading system libraries"
    case mountingPackage = "Mounting the package"
    case running = "Running"
    case stopped = "Stopped"
    case failed = "Failed"
}

/// A core's honest statement of what it can do.
struct CoreCapabilities: Equatable, Sendable {
    /// Whether the core can actually execute PS4 code.
    var canExecuteGuestCode: Bool
    /// Whether encrypted retail package entries can be decrypted.
    var canDecryptPackages: Bool
    /// A sentence shown to the user when `canExecuteGuestCode` is false.
    var unavailableReason: String?
}

enum BootFailure: LocalizedError, Sendable {
    case notImplemented(stage: BootStage, detail: String)
    case core(message: String)

    var errorDescription: String? {
        switch self {
        case .notImplemented(let stage, let detail):
            return "\(stage.rawValue): \(detail)"
        case .core(let message):
            return message
        }
    }
}

/// The seam between the app and a PS4 emulator core.
///
/// Everything above this line is finished: the library, importing, metadata,
/// input and UI. Everything below it — executing guest x86-64, emulating the GPU
/// and the system libraries — is what a real core (`shadPS4` plus a Darwin JIT)
/// supplies. A conforming implementation report through `capabilities` before it
/// ever boots, and `boot(_:)` must not claim success it did not achieve.
@MainActor
protocol EmulationCore: AnyObject {
    var capabilities: CoreCapabilities { get }
    var stage: BootStage { get }
    /// Called with each presented frame, for the boot screen's frame counter.
    var onFrame: ((UInt64) -> Void)? { get set }

    func boot(game: Game, configuration: CoreConfiguration) async throws
    func pause()
    func resume()
    func shutdown()
    func send(_ pad: PadState)
}

/// User-tunable settings handed to a core at boot.
struct CoreConfiguration: Codable, Equatable, Sendable {
    var graphicsBackend: GraphicsBackend = .automatic
    var resolutionScale: Int = 1
    var vsync = true
    var audioEnabled = true
    var logLevel: CoreLogLevel = .info
    /// Fullscreen, no bilinear filtering — closer to the console, at some cost.
    var nearestNeighbourScaling = false
    /// Optional folder of dumped `sys_modules` from the user's own console.
    var systemModulesPath: String?
    /// Title id passed to the core so it can find per-game settings.
    var titleID: String = ""

    enum GraphicsBackend: String, Codable, CaseIterable, Identifiable, Sendable {
        case automatic
        case vulkan
        case metal

        var id: String { rawValue }
        var label: String {
            switch self {
            case .automatic: return "Automatic"
            case .vulkan: return "Vulkan"
            case .metal: return "Metal"
            }
        }
    }

    enum CoreLogLevel: String, Codable, CaseIterable, Identifiable, Sendable {
        case error
        case warning
        case info
        case debug

        var id: String { rawValue }
        var label: String { rawValue.capitalized }
    }
}
