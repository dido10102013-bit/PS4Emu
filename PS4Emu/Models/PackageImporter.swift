//
//  PackageImporter.swift
//  PS4Emu
//

import Foundation
import UIKit

/// What an import produced, including anything that could not be read.
struct ImportResult: Sendable {
    var game: Game
    /// Non-fatal problems worth telling the user about, in plain language.
    var warnings: [String]
}

enum ImportError: LocalizedError {
    case accessDenied(String)
    case unsupportedFile(String)
    case noMetadata(String)
    case copyFailed(String)

    var errorDescription: String? {
        switch self {
        case .accessDenied(let name):
            return "Could not open \(name). Grant access to the file and try again."
        case .unsupportedFile(let name):
            return "\(name) is not something this app can import. Pick a .pkg file or a game folder."
        case .noMetadata(let name):
            return "\(name) has no readable PARAM.SFO. In a retail package that table is encrypted, so the title cannot be identified."
        case .copyFailed(let reason):
            return "Copying the game into the library failed: \(reason)."
        }
    }
}

/// Copies an imported package or folder into `Documents/Games` and reads its metadata.
///
/// The package is never decrypted. Metadata is only accepted when the entry is
/// genuinely plaintext, and the import says so plainly when it is not.
struct PackageImporter {
    private let fileManager = FileManager.default

    // MARK: - Entry point

    func importItem(at url: URL) throws -> ImportResult {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
            throw ImportError.accessDenied(url.lastPathComponent)
        }

        if isDirectory.boolValue {
            return try importFolder(at: url)
        }
        guard url.pathExtension.lowercased() == "pkg" else {
            throw ImportError.unsupportedFile(url.lastPathComponent)
        }
        return try importPackage(at: url)
    }

    // MARK: - Package

    private func importPackage(at url: URL) throws -> ImportResult {
        let reader = try PkgReader(url: url)
        let header = try reader.readHeader()
        let entries = try reader.readEntries(header)

        var warnings: [String] = []
        let sfo = try reader.plaintextParamSfo(in: entries)
        let icon = try reader.plaintextIcon(in: entries)

        if sfo == nil {
            warnings.append(
                "The PARAM.SFO entry is encrypted, so the title, id and version could not be read. The game was added under its file name."
            )
        }
        if icon == nil {
            warnings.append("No readable cover art was found in the package.")
        }
        if !header.contentID.isEmpty {
            warnings.append("Content id: \(header.contentID) (\(header.kindDescription)).")
        }

        let fallbackTitle = url.deletingPathExtension().lastPathComponent
        let folderName = try uniqueFolderName(preferring: sfo?.string("TITLE_ID") ?? fallbackTitle)
        let destination = Game.gamesDirectory.appendingPathComponent(folderName, isDirectory: true)

        try createGamesDirectory()
        try fileManager.createDirectory(at: destination, withIntermediateDirectories: true)

        // Keep the package itself: it is the only copy of the game data.
        let packageCopy = destination.appendingPathComponent(url.lastPathComponent)
        do {
            try fileManager.copyItem(at: url, to: packageCopy)
        } catch {
            try? fileManager.removeItem(at: destination)
            throw ImportError.copyFailed(error.localizedDescription)
        }

        if let sfo {
            try writeMetadata(sfo, to: destination)
        }
        if let icon {
            try icon.write(to: destination.appendingPathComponent("cover.png"))
        }

        let copiedSize = (try? fileManager.attributesOfItem(atPath: packageCopy.path))?[.size] as? NSNumber
        let payloadBytes = copiedSize?.int64Value ?? Int64(header.bodySize)

        let game: Game
        if let sfo {
            game = Game.make(
                from: sfo,
                folderName: folderName,
                payloadBytes: payloadBytes,
                source: .package,
                hasCoverArt: icon != nil,
                fallbackTitle: fallbackTitle
            )
        } else {
            game = Game.placeholder(folderName: folderName, payloadBytes: payloadBytes, source: .package)
        }

        return ImportResult(game: game, warnings: warnings)
    }

    // MARK: - Folder

    private func importFolder(at url: URL) throws -> ImportResult {
        let sfoURL = try findParamSfo(in: url)
        guard let sfoURL else {
            throw ImportError.noMetadata(url.lastPathComponent)
        }
        let sfo = try ParamSfo.parse(Data(contentsOf: sfoURL))

        let fallbackTitle = url.lastPathComponent
        let folderName = try uniqueFolderName(preferring: sfo.string("TITLE_ID") ?? fallbackTitle)
        let destination = Game.gamesDirectory.appendingPathComponent(folderName, isDirectory: true)

        try createGamesDirectory()
        do {
            try fileManager.copyItem(at: url, to: destination)
        } catch {
            throw ImportError.copyFailed(error.localizedDescription)
        }

        // The cover art lives next to the metadata in a game folder.
        let iconSource = sfoURL.deletingLastPathComponent().appendingPathComponent("icon0.png")
        var hasCover = false
        if let data = try? Data(contentsOf: iconSource), UIImageDecoder.looksLikeImage(data) {
            try? data.write(to: destination.appendingPathComponent("cover.png"))
            hasCover = true
        }

        let bytes = folderSize(destination)
        let game = Game.make(
            from: sfo,
            folderName: folderName,
            payloadBytes: bytes,
            source: .folder,
            hasCoverArt: hasCover,
            fallbackTitle: fallbackTitle
        )
        return ImportResult(game: game, warnings: [])
    }

    /// Looks for `param.sfo` at the folder root and one level down, which covers both
    /// an extracted game and a `CUSA00001/app/param.sfo` dump.
    private func findParamSfo(in folder: URL) throws -> URL? {
        let direct = folder.appendingPathComponent("param.sfo")
        if fileManager.fileExists(atPath: direct.path) { return direct }

        let contents = (try? fileManager.contentsOfDirectory(
            at: folder,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        )) ?? []

        for child in contents {
            let candidate = child.appendingPathComponent("param.sfo")
            if fileManager.fileExists(atPath: candidate.path) { return candidate }
        }
        return nil
    }

    // MARK: - Helpers

    private func createGamesDirectory() throws {
        try fileManager.createDirectory(at: Game.gamesDirectory, withIntermediateDirectories: true)
    }

    /// Writes the parsed table out as plain text so the library can show it on the
    /// detail screen without re-reading the package.
    private func writeMetadata(_ sfo: ParamSfo, to directory: URL) throws {
        var lines: [String] = []
        for key in sfo.sortedKeys {
            let value: String
            switch sfo[key] {
            case .string(let text): value = text
            case .integer(let number): value = String(number)
            case .binary(let bytes): value = "\(bytes.count) bytes"
            case nil: value = ""
            }
            lines.append("\(key)=\(value)")
        }
        let text = lines.joined(separator: "\n")
        try text.write(to: directory.appendingPathComponent("metadata.txt"), atomically: true, encoding: .utf8)
    }

    /// A folder name that is safe on disk and does not collide with an existing game.
    private func uniqueFolderName(preferring base: String) throws -> String {
        let sanitized = base
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let stem = sanitized.isEmpty ? "Game" : sanitized

        var candidate = stem
        var suffix = 2
        while fileManager.fileExists(atPath: Game.gamesDirectory.appendingPathComponent(candidate).path) {
            candidate = "\(stem)-\(suffix)"
            suffix += 1
        }
        return candidate
    }

    private func folderSize(_ folder: URL) -> Int64 {
        guard let enumerator = fileManager.enumerator(
            at: folder,
            includingPropertiesForKeys: [.fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else { return 0 }

        var total: Int64 = 0
        for case let url as URL in enumerator {
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            total += Int64(size)
        }
        return total
    }
}
