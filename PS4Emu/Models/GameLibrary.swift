//
//  GameLibrary.swift
//  PS4Emu
//

import Foundation
import Observation
import UIKit

enum LibrarySortOrder: String, CaseIterable, Identifiable, Codable {
    case recentlyAdded
    case title
    case titleID
    case size

    var id: String { rawValue }

    var label: String {
        switch self {
        case .recentlyAdded: return "Recently added"
        case .title: return "Title"
        case .titleID: return "Title id"
        case .size: return "Size"
        }
    }
}

/// The installed games, persisted as a JSON index alongside the game folders.
///
/// The folder is the source of truth: a game whose folder disappeared is dropped
/// on the next reload, and a folder with no index entry is adopted.
@MainActor
@Observable
final class GameLibrary {
    private(set) var games: [Game] = []
    private(set) var lastImportWarnings: [String] = []
    var sortOrder: LibrarySortOrder = .recentlyAdded {
        didSet { persistSortOrder() }
    }

    private let fileManager = FileManager.default
    private let importer = PackageImporter()
    private var didLoad = false

    private static let sortOrderKey = "library.sortOrder"

    var sortedGames: [Game] {
        switch sortOrder {
        case .recentlyAdded:
            return games.sorted { $0.installedAt > $1.installedAt }
        case .title:
            return games.sorted {
                $0.displayTitle.localizedCaseInsensitiveCompare($1.displayTitle) == .orderedAscending
            }
        case .titleID:
            return games.sorted {
                $0.titleID.localizedCaseInsensitiveCompare($1.titleID) == .orderedAscending
            }
        case .size:
            return games.sorted { $0.payloadBytes > $1.payloadBytes }
        }
    }

    var totalBytes: Int64 {
        games.reduce(0) { $0 + $1.payloadBytes }
    }

    var formattedTotalSize: String {
        ByteCountFormatter.string(fromByteCount: totalBytes, countStyle: .file)
    }

    init() {
        sortOrder = LibrarySortOrder(
            rawValue: UserDefaults.standard.string(forKey: GameLibrary.sortOrderKey) ?? ""
        ) ?? .recentlyAdded
    }

    // MARK: - Loading

    func loadIfNeeded() {
        guard !didLoad else { return }
        didLoad = true
        reload()
    }

    func reload() {
        try? fileManager.createDirectory(at: Game.gamesDirectory, withIntermediateDirectories: true)

        let folders = (try? fileManager.contentsOfDirectory(
            at: Game.gamesDirectory,
            includingPropertiesForKeys: [.isDirectoryKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        )) ?? []

        let presentFolders = Set(folders.filter { $0.hasDirectoryPath }.map(\.lastPathComponent))
        let index = readIndex()

        var rebuilt: [Game] = []
        for folder in presentFolders.sorted() {
            if var entry = index[folder] {
                // Refresh the facts that live on disk.
                let directory = Game.gamesDirectory.appendingPathComponent(folder, isDirectory: true)
                entry.payloadBytes = directoryBytes(directory)
                entry.hasCoverArt = fileManager.fileExists(atPath: entry.coverArtURL.path)
                rebuilt.append(entry)
            } else {
                let directory = Game.gamesDirectory.appendingPathComponent(folder, isDirectory: true)
                rebuilt.append(adopt(directory: directory, folderName: folder))
            }
        }

        games = rebuilt
        writeIndex()
    }

    /// Builds an index entry for a folder the index does not know about, e.g. one
    /// the user dropped in through the Files app.
    private func adopt(directory: URL, folderName: String) -> Game {
        let sfoURL = directory.appendingPathComponent("param.sfo")
        if let data = try? Data(contentsOf: sfoURL), let sfo = try? ParamSfo.parse(data) {
            return Game.make(
                from: sfo,
                folderName: folderName,
                payloadBytes: directoryBytes(directory),
                source: .folder,
                hasCoverArt: fileManager.fileExists(atPath: directory.appendingPathComponent("cover.png").path),
                fallbackTitle: folderName
            )
        }
        return Game.placeholder(
            folderName: folderName,
            payloadBytes: directoryBytes(directory),
            source: .folder
        )
    }

    // MARK: - Import

    func importItem(at url: URL) async throws -> Game {
        let result = try await Task.detached(priority: .userInitiated) { [importer] in
            try importer.importItem(at: url)
        }.value

        lastImportWarnings = result.warnings
        var updated = games.filter { $0.folderName != result.game.folderName }
        updated.append(result.game)
        games = updated
        writeIndex()
        return result.game
    }

    // MARK: - Mutating

    func rename(_ game: Game, to newTitle: String) {
        let trimmed = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let index = games.firstIndex(where: { $0.id == game.id }) else { return }
        games[index].title = trimmed
        writeIndex()
    }

    @discardableResult
    func delete(_ game: Game) -> Error? {
        do {
            if fileManager.fileExists(atPath: game.directory.path) {
                try fileManager.removeItem(at: game.directory)
            }
        } catch {
            return error
        }
        games.removeAll { $0.id == game.id }
        writeIndex()
        return nil
    }

    func coverImage(for game: Game) -> UIImage? {
        guard game.hasCoverArt,
              let data = try? Data(contentsOf: game.coverArtURL),
              let image = UIImage(data: data)
        else { return nil }
        return image
    }

    // MARK: - Persistence

    private var indexURL: URL {
        Game.gamesDirectory.appendingPathComponent("library.json")
    }

    private func readIndex() -> [String: Game] {
        guard let data = try? Data(contentsOf: indexURL),
              let list = try? JSONDecoder().decode([Game].self, from: data)
        else { return [:] }
        return Dictionary(list.map { ($0.folderName, $0) }, uniquingKeysWith: { first, _ in first })
    }

    private func writeIndex() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(games) else { return }
        try? data.write(to: indexURL, options: .atomic)
    }

    private func persistSortOrder() {
        UserDefaults.standard.set(sortOrder.rawValue, forKey: GameLibrary.sortOrderKey)
    }

    private func directoryBytes(_ folder: URL) -> Int64 {
        guard let enumerator = fileManager.enumerator(
            at: folder,
            includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return 0 }

        var total: Int64 = 0
        for case let url as URL in enumerator {
            let values = try? url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
            guard values?.isRegularFile == true else { continue }
            total += Int64(values?.fileSize ?? 0)
        }
        return total
    }
}
