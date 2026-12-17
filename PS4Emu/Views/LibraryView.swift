//
//  LibraryView.swift
//  PS4Emu
//

import SwiftUI
import UniformTypeIdentifiers

/// The home screen: installed titles as a grid of covers, with import, sort and
/// settings at the edges.
struct LibraryView: View {
    @Environment(GameLibrary.self) private var library
    @Environment(ControllerManager.self) private var controllers

    @State private var isImporting = false
    @State private var isShowingSettings = false
    @State private var selectedGame: Game?
    @State private var importError: ImportErrorBox?
    @State private var isWorking = false

    private let columns = [
        GridItem(.adaptive(minimum: 150, maximum: 220), spacing: 16)
    ]

    var body: some View {
        NavigationStack {
            Group {
                if library.games.isEmpty {
                    emptyState
                } else {
                    grid
                }
            }
            .navigationTitle("Library")
            .toolbar { toolbarContent }
            .safeAreaInset(edge: .bottom) { statusBar }
        }
        .sheet(isPresented: $isShowingSettings) {
            SettingsView()
        }
        .sheet(item: $selectedGame) { game in
            GameDetailView(game: game)
        }
        .fileImporter(
            isPresented: $isImporting,
            allowedContentTypes: [.item],
            allowsMultipleSelection: false
        ) { result in
            handleImport(result)
        }
        .alert(item: $importError) { box in
            Alert(
                title: Text("Import failed"),
                message: Text(box.message),
                dismissButton: .default(Text("OK"))
            )
        }
        .task {
            library.loadIfNeeded()
        }
        .overlay {
            if isWorking {
                workingOverlay
            }
        }
    }

    // MARK: - Grid

    private var grid: some View {
        ScrollView {
            LazyVGrid(columns: columns, spacing: 20) {
                ForEach(library.sortedGames) { game in
                    GameCardView(game: game)
                        .onTapGesture { selectedGame = game }
                        .contextMenu {
                            Button {
                                selectedGame = game
                            } label: {
                                Label("Details", systemImage: "info.circle")
                            }
                            Button(role: .destructive) {
                                delete(game)
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                        .accessibilityAddTraits(.isButton)
                }
            }
            .padding(.horizontal)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 18) {
            Spacer()

            Image(systemName: "square.stack.3d.up.slash")
                .font(.system(size: 56, weight: .light))
                .foregroundStyle(AppTheme.accent.opacity(0.8))

            Text("No games yet")
                .font(.title2.weight(.semibold))

            Text("Import a PS4 package (`.pkg`) or an extracted game folder. The app reads its PARAM.SFO to build the library entry and cover art.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)

            Button {
                isImporting = true
            } label: {
                Label("Import game", systemImage: "plus")
                    .padding(.horizontal, 8)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)

            Spacer()
            Spacer()
        }
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Menu {
                Picker("Sort by", selection: sortBinding) {
                    ForEach(LibrarySortOrder.allCases) { order in
                        Text(order.label).tag(order)
                    }
                }
            } label: {
                Image(systemName: "arrow.up.arrow.down")
            }
        }

        ToolbarItem(placement: .topBarTrailing) {
            Button {
                isImporting = true
            } label: {
                Image(systemName: "plus")
            }
            .accessibilityLabel("Import game")
        }

        ToolbarItem(placement: .topBarTrailing) {
            Button {
                isShowingSettings = true
            } label: {
                Image(systemName: "gearshape")
            }
            .accessibilityLabel("Settings")
        }
    }

    private var sortBinding: Binding<LibrarySortOrder> {
        Binding(
            get: { library.sortOrder },
            set: { library.sortOrder = $0 }
        )
    }

    // MARK: - Status bar

    private var statusBar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 6) {
                Image(systemName: controllers.isConnected ? "gamecontroller.fill" : "gamecontroller")
                    .foregroundStyle(controllers.isConnected ? AppTheme.accent : .secondary)
                Text(controllers.statusText)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            if !library.games.isEmpty {
                Text("\(library.games.count) · \(library.formattedTotalSize)")
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private var workingOverlay: some View {
        ZStack {
            Color.black.opacity(0.25).ignoresSafeArea()
            VStack(spacing: 14) {
                ProgressView()
                Text("Importing…")
                    .font(.footnote)
            }
            .padding(28)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: AppTheme.cardCornerRadius, style: .continuous))
        }
        .transition(.opacity)
    }

    // MARK: - Actions

    private func handleImport(_ result: Result<[URL], Error>) {
        switch result {
        case .failure(let error):
            importError = ImportErrorBox(message: error.localizedDescription)
        case .success(let urls):
            guard let url = urls.first else { return }
            isWorking = true
            Task {
                defer { isWorking = false }
                do {
                    let game = try await library.importItem(at: url)
                    selectedGame = game
                } catch {
                    importError = ImportErrorBox(message: error.localizedDescription)
                }
            }
        }
    }

    private func delete(_ game: Game) {
        if let error = library.delete(game) {
            importError = ImportErrorBox(message: error.localizedDescription)
        }
    }
}

/// Wraps a message so it can drive an `alert(item:)`.
struct ImportErrorBox: Identifiable {
    let id = UUID()
    let message: String
}

#Preview {
    LibraryView()
        .environment(GameLibrary())
        .environment(ControllerManager())
}
