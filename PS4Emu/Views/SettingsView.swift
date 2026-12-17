//
//  SettingsView.swift
//  PS4Emu
//

import SwiftUI

/// Settings: the core's status, input, and what a core would be configured with.
struct SettingsView: View {
    @Environment(GameLibrary.self) private var library
    @Environment(ControllerManager.self) private var controllers
    @Environment(\.dismiss) private var dismiss

    @AppStorage("core.graphicsBackend") private var graphicsBackend = CoreConfiguration.GraphicsBackend.automatic.rawValue
    @AppStorage("core.resolutionScale") private var resolutionScale = 1
    @AppStorage("core.vsync") private var vsync = true
    @AppStorage("core.audioEnabled") private var audioEnabled = true
    @AppStorage("core.logLevel") private var logLevel = CoreConfiguration.CoreLogLevel.info.rawValue
    @AppStorage("core.nearestNeighbour") private var nearestNeighbour = false
    @AppStorage("core.systemModulesPath") private var systemModulesPath = ""
    @AppStorage("library.sortOrder") private var sortOrder = LibrarySortOrder.recentlyAdded.rawValue

    private let core = StubCore()

    var body: some View {
        NavigationStack {
            Form {
                coreSection
                graphicsSection
                inputSection
                librarySection
                storageSection
                aboutSection
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    // MARK: - Sections

    private var coreSection: some View {
        Section {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: core.capabilities.canExecuteGuestCode
                      ? "checkmark.seal.fill"
                      : "exclamationmark.triangle.fill")
                    .foregroundStyle(core.capabilities.canExecuteGuestCode ? .green : .orange)
                    .font(.title3)

                VStack(alignment: .leading, spacing: 4) {
                    Text(core.capabilities.canExecuteGuestCode ? "Emulator core ready" : "No emulator core")
                        .font(.subheadline.weight(.semibold))

                    Text(core.capabilities.unavailableReason
                         ?? "The linked core can execute PS4 code.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.vertical, 4)

            LabeledContent("Package decryption") {
                Text(core.capabilities.canDecryptPackages ? "Available" : "Not available")
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Emulator")
        } footer: {
            Text("Everything above the core is this app: the library, the PARAM.SFO and package readers, input and the interface. Executing PS4 games needs an x86-64 interpreter for ARM64, a GPU backend and the system libraries — that is the core, and it is not part of this build.")
        }
    }

    private var graphicsSection: some View {
        Section("Graphics") {
            Picker("Backend", selection: $graphicsBackend) {
                ForEach(CoreConfiguration.GraphicsBackend.allCases) { backend in
                    Text(backend.label).tag(backend.rawValue)
                }
            }

            Picker("Resolution scale", selection: $resolutionScale) {
                ForEach([1, 2, 3], id: \.self) { scale in
                    Text("\(scale)×").tag(scale)
                }
            }

            Toggle("Vertical sync", isOn: $vsync)
            Toggle("Nearest-neighbour scaling", isOn: $nearestNeighbour)
        }
    }

    private var inputSection: some View {
        Section {
            LabeledContent("Controller") {
                Text(controllers.statusText)
                    .foregroundStyle(.secondary)
            }
            LabeledContent("Connected") {
                Text("\(controllers.connectedControllers.count)")
                    .foregroundStyle(.secondary)
            }
            NavigationLink("Test the on-screen pad") {
                TouchPadTestView()
            }
        } header: {
            Text("Input")
        } footer: {
            Text("DualShock 4, DualSense and Xbox controllers are recognised. Pair one in the Settings app under Bluetooth; it appears here automatically.")
        }
    }

    private var librarySection: some View {
        Section("Library") {
            Picker("Sort by", selection: $sortOrder) {
                ForEach(LibrarySortOrder.allCases) { order in
                    Text(order.label).tag(order.rawValue)
                }
            }
            .onChange(of: sortOrder) { _, newValue in
                library.sortOrder = LibrarySortOrder(rawValue: newValue) ?? .recentlyAdded
            }
        }
    }

    private var storageSection: some View {
        Section {
            LabeledContent("Games") {
                Text("\(library.games.count)").foregroundStyle(.secondary)
            }
            LabeledContent("Used") {
                Text(library.formattedTotalSize).foregroundStyle(.secondary)
            }
            LabeledContent("Location") {
                Text("On My iPhone › PS4Emu › Games")
                    .foregroundStyle(.secondary)
                    .font(.caption)
            }
        } header: {
            Text("Storage")
        } footer: {
            Text("Game folders are visible in the Files app, so packages can be added by copying them in as well as by importing.")
        }
    }

    private var aboutSection: some View {
        Section {
            Picker("Log level", selection: $logLevel) {
                ForEach(CoreConfiguration.CoreLogLevel.allCases) { level in
                    Text(level.label).tag(level.rawValue)
                }
            }
            Toggle("Audio", isOn: $audioEnabled)

            LabeledContent("Version") {
                Text(Bundle.main.shortVersion).foregroundStyle(.secondary)
            }
        } header: {
            Text("Advanced")
        } footer: {
            Text("These settings are handed to a core at boot. With no core linked they are stored but have nothing to act on.")
        }
    }
}

/// A full-screen surface to try the pad layout on.
private struct TouchPadTestView: View {
    @Environment(ControllerManager.self) private var controllers

    var body: some View {
        ZStack {
            AppTheme.deepBackground.ignoresSafeArea()
            TouchPadOverlay(controllers: controllers)
            VStack {
                Spacer()
                padReadout
                    .padding(.bottom, 8)
            }
        }
        .navigationTitle("On-screen pad")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var padReadout: some View {
        VStack(spacing: 4) {
            Text("Buttons: \(buttonNames)")
                .font(.caption.monospaced())
                .foregroundStyle(.white.opacity(0.8))
            Text(String(
                format: "L (%.2f, %.2f)  R (%.2f, %.2f)",
                controllers.pad.leftStick.x, controllers.pad.leftStick.y,
                controllers.pad.rightStick.x, controllers.pad.rightStick.y
            ))
            .font(.caption2.monospaced())
            .foregroundStyle(.white.opacity(0.6))
        }
        .padding(10)
        .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private var buttonNames: String {
        let buttons = controllers.pad.buttons
        var names: [String] = []
        let table: [(PadButtons, String)] = [
            (.cross, "✕"), (.circle, "○"), (.square, "□"), (.triangle, "△"),
            (.up, "↑"), (.down, "↓"), (.left, "←"), (.right, "→"),
            (.l1, "L1"), (.r1, "R1"), (.l2, "L2"), (.r2, "R2"),
            (.options, "OPT"), (.touchpad, "PAD"), (.ps, "PS"),
        ]
        for (button, name) in table where buttons.contains(button) {
            names.append(name)
        }
        return names.isEmpty ? "—" : names.joined(separator: " ")
    }
}

private extension Bundle {
    var shortVersion: String {
        let version = infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(version) (\(build))"
    }
}

#Preview {
    SettingsView()
        .environment(GameLibrary())
        .environment(ControllerManager())
}
