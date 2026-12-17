//
//  BootView.swift
//  PS4Emu
//

import SwiftUI

/// The launch screen. It shows the boot stages as they happen and then states,
/// in the core's own words, what stopped the launch — or, with a working core
/// linked in, hands the screen over to it.
struct BootView: View {
    @Environment(ControllerManager.self) private var controllers
    @Environment(\.dismiss) private var dismiss

    let game: Game

    @State private var core = StubCore()
    @State private var stage: BootStage = .preparing
    @State private var failure: String?
    @State private var frames: UInt64 = 0
    @State private var showingTouchPad = false

    private var capabilities: CoreCapabilities { core.capabilities }

    var body: some View {
        ZStack {
            BootGlow()

            VStack(spacing: 0) {
                header
                Spacer(minLength: 0)
                stageList
                Spacer(minLength: 0)
                footer
            }
            .padding(24)

            if showingTouchPad {
                TouchPadOverlay(controllers: controllers)
                    .transition(.opacity)
            }
        }
        .preferredColorScheme(.dark)
        .task { await boot() }
        .onDisappear { core.shutdown() }
    }

    // MARK: - Pieces

    private var header: some View {
        VStack(spacing: 10) {
            HStack {
                Button {
                    core.shutdown()
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.body.weight(.semibold))
                        .padding(10)
                        .background(.white.opacity(0.12), in: Circle())
                }
                .foregroundStyle(.white)

                Spacer()

                if controllers.isConnected {
                    Image(systemName: "gamecontroller.fill")
                        .foregroundStyle(.white.opacity(0.7))
                }
            }

            Spacer(minLength: 12)

            Text(game.displayTitle)
                .font(.title2.weight(.semibold))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)

            if !game.titleID.isEmpty {
                Text(game.titleID)
                    .font(.caption.monospaced())
                    .foregroundStyle(.white.opacity(0.6))
            }
        }
    }

    private var stageList: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Self.orderedStages, id: \.self) { item in
                HStack(spacing: 10) {
                    indicator(for: item)
                    Text(item.rawValue)
                        .font(.footnote)
                        .foregroundStyle(color(for: item))
                }
            }

            if let failure {
                Divider().overlay(.white.opacity(0.2)).padding(.vertical, 6)
                Text(failure)
                    .font(.footnote)
                    .foregroundStyle(.white.opacity(0.85))
                    .fixedSize(horizontal: false, vertical: true)
            }

            if frames > 0 {
                Text("\(frames) frames presented")
                    .font(.caption.monospaced())
                    .foregroundStyle(.white.opacity(0.5))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: AppTheme.cardCornerRadius, style: .continuous))
    }

    private var footer: some View {
        VStack(spacing: 12) {
            if failure != nil {
                HStack(spacing: 10) {
                    Button {
                        withAnimation { showingTouchPad.toggle() }
                    } label: {
                        Label(showingTouchPad ? "Hide pad" : "Test on-screen pad",
                              systemImage: "hand.draw")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .tint(.white)

                    Button {
                        dismiss()
                    } label: {
                        Text("Close")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(AppTheme.accent)
                }
            } else {
                ProgressView()
                    .tint(.white)
            }
        }
        .padding(.top, 8)
    }

    // MARK: - Stage rendering

    private static let orderedStages: [BootStage] = [
        .preparing,
        .loadingMetadata,
        .loadingLibraries,
        .initialisingCPU,
        .initialisingGPU,
        .mountingPackage,
        .running,
    ]

    @ViewBuilder
    private func indicator(for item: BootStage) -> some View {
        let index = Self.orderedStages.firstIndex(of: item) ?? 0
        let currentIndex = Self.orderedStages.firstIndex(of: stage) ?? 0

        if failure != nil && item == stage {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(.orange)
                .frame(width: 16)
        } else if index < currentIndex {
            Image(systemName: "checkmark.circle.fill")
                .font(.caption)
                .foregroundStyle(.green.opacity(0.85))
                .frame(width: 16)
        } else if index == currentIndex {
            ProgressView()
                .controlSize(.mini)
                .tint(.white)
                .frame(width: 16)
        } else {
            Image(systemName: "circle")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.25))
                .frame(width: 16)
        }
    }

    private func color(for item: BootStage) -> Color {
        let index = Self.orderedStages.firstIndex(of: item) ?? 0
        let currentIndex = Self.orderedStages.firstIndex(of: stage) ?? 0
        if failure != nil && item == stage { return .orange }
        if index < currentIndex { return .white.opacity(0.85) }
        if index == currentIndex { return .white }
        return .white.opacity(0.35)
    }

    // MARK: - Booting

    private func boot() async {
        core.onFrame = { count in frames = count }

        var configuration = CoreConfiguration()
        configuration.titleID = game.titleID

        do {
            try await core.boot(game: game, configuration: configuration)
            stage = .running
        } catch is CancellationError {
            stage = .stopped
        } catch {
            stage = core.stage
            failure = error.localizedDescription
        }
    }
}

#Preview {
    BootView(
        game: Game.placeholder(folderName: "CUSA00001", payloadBytes: 42_000_000_000, source: .package)
    )
    .environment(ControllerManager())
}
