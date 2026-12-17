//
//  GameDetailView.swift
//  PS4Emu
//

import SwiftUI

/// A title's page: cover, metadata, the launch button, and the boot log once a
/// launch has been attempted.
struct GameDetailView: View {
    @Environment(GameLibrary.self) private var library
    @Environment(ControllerManager.self) private var controllers
    @Environment(\.dismiss) private var dismiss

    let game: Game

    @State private var isShowingBoot = false
    @State private var isRenaming = false
    @State private var draftTitle = ""
    @State private var confirmDelete = false

    private var current: Game {
        library.games.first { $0.id == game.id } ?? game
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    header
                    launchButton
                    metadataSection
                    storageSection
                }
                .padding(.horizontal)
                .padding(.bottom, 32)
            }
            .navigationTitle(current.displayTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button {
                            draftTitle = current.title
                            isRenaming = true
                        } label: {
                            Label("Rename", systemImage: "pencil")
                        }
                        Button(role: .destructive) {
                            confirmDelete = true
                        } label: {
                            Label("Delete", systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
            .sheet(isPresented: $isShowingBoot) {
                BootView(game: current)
            }
            .alert("Rename game", isPresented: $isRenaming) {
                TextField("Title", text: $draftTitle)
                Button("Cancel", role: .cancel) {}
                Button("Save") { library.rename(current, to: draftTitle) }
            }
            .alert("Delete \(current.displayTitle)?", isPresented: $confirmDelete) {
                Button("Cancel", role: .cancel) {}
                Button("Delete", role: .destructive) {
                    _ = library.delete(current)
                    dismiss()
                }
            } message: {
                Text("The game folder and its package will be removed from this device. This cannot be undone.")
            }
        }
    }

    // MARK: - Sections

    private var header: some View {
        VStack(spacing: 14) {
            ZStack {
                if let image = library.coverImage(for: current) {
                    Image(uiImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                } else {
                    Rectangle().fill(.quaternary)
                    Image(systemName: "opticaldisc")
                        .font(.system(size: 44, weight: .light))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 168, height: 224)
            .clipShape(RoundedRectangle(cornerRadius: AppTheme.coverCornerRadius, style: .continuous))
            .shadow(color: .black.opacity(0.2), radius: 14, x: 0, y: 8)

            VStack(spacing: 4) {
                Text(current.displayTitle)
                    .font(.title3.weight(.semibold))
                    .multilineTextAlignment(.center)
                if !current.subtitle.isEmpty {
                    Text(current.subtitle)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.top, 8)
    }

    private var launchButton: some View {
        VStack(spacing: 8) {
            Button {
                isShowingBoot = true
            } label: {
                Label("Launch game", systemImage: "play.fill")
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)

            Text(controllers.isConnected
                 ? "Controller ready: \(controllers.statusText)"
                 : "No controller connected — the on-screen pad will be used.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
    }

    private var metadataSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionHeader("Metadata")
            detailRow("Title id", current.titleID.isEmpty ? "—" : current.titleID, monospaced: true)
            Divider()
            detailRow("Version", current.appVersion.isEmpty ? "—" : current.appVersion, monospaced: true)
            Divider()
            detailRow("Category", current.category.isEmpty ? "—" : current.category, monospaced: true)
            Divider()
            detailRow("Content id", current.contentID.isEmpty ? "—" : current.contentID, monospaced: true)
            Divider()
            detailRow("Source", current.source == .package ? "Package (.pkg)" : "Game folder")
        }
        .cardSurface()
    }

    private var storageSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            sectionHeader("Storage")
            detailRow("Size on disk", current.formattedSize, monospaced: true)
            Divider()
            detailRow("Folder", current.folderName, monospaced: true)
            Divider()
            detailRow("Added", current.installedAt.formatted(date: .abbreviated, time: .shortened))
        }
        .cardSurface()
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.caption2.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 6)
    }

    private func detailRow(_ label: String, _ value: String, monospaced: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label)
                .font(.subheadline)
            Spacer(minLength: 16)
            Text(value)
                .font(monospaced ? .subheadline.monospaced() : .subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
    }
}

#Preview {
    GameDetailView(
        game: Game.placeholder(folderName: "CUSA00001", payloadBytes: 42_000_000_000, source: .package)
    )
    .environment(GameLibrary())
    .environment(ControllerManager())
}
