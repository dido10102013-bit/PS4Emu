//
//  Game.swift
//  PS4Emu
//

import Foundation

/// A title in the library, backed by a folder in `Documents/Games`.
struct Game: Identifiable, Hashable, Codable, Sendable {
    /// The title id (`CUSA00001`) when the metadata provided one, otherwise a
    /// generated identifier so two imports never collide.
    let id: String
    var title: String
    var titleID: String
    var contentID: String
    var appVersion: String
    var category: String
    /// Folder name inside `Documents/Games`.
    var folderName: String
    var installedAt: Date
    /// Size in bytes of the imported payload, for the detail screen.
    var payloadBytes: Int64
    /// Whether the source was a `.pkg` or a folder.
    var source: Source
    var hasCoverArt: Bool

    enum Source: String, Codable, Sendable {
        case package
        case folder
    }

    var displayTitle: String {
        title.isEmpty ? titleID : title
    }

    /// `CUSA00001 · 01.00` style subtitle.
    var subtitle: String {
        var parts: [String] = []
        if !titleID.isEmpty { parts.append(titleID) }
        if !appVersion.isEmpty { parts.append(appVersion) }
        if !category.isEmpty { parts.append(category) }
        return parts.joined(separator: " · ")
    }

    var formattedSize: String {
        ByteCountFormatter.string(fromByteCount: payloadBytes, countStyle: .file)
    }

    // MARK: - Paths

    static var gamesDirectory: URL {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return documents.appendingPathComponent("Games", isDirectory: true)
    }

    var directory: URL {
        Game.gamesDirectory.appendingPathComponent(folderName, isDirectory: true)
    }

    var coverArtURL: URL {
        directory.appendingPathComponent("cover.png")
    }

    // MARK: - Metadata

    /// Builds a game from a parsed parameter table, falling back to the file name
    /// for anything the table omits.
    static func make(
        from sfo: ParamSfo,
        folderName: String,
        payloadBytes: Int64,
        source: Source,
        hasCoverArt: Bool,
        fallbackTitle: String
    ) -> Game {
        let titleID = sfo.string("TITLE_ID") ?? ""
        let title = sfo.string("TITLE") ?? ""
        let appVersion = sfo.string("APP_VER") ?? sfo.string("VERSION") ?? ""
        let category = sfo.string("CATEGORY") ?? ""

        let identifier: String
        if !titleID.isEmpty {
            identifier = titleID
        } else if let contentID = sfo.string("CONTENT_ID"), !contentID.isEmpty {
            identifier = contentID
        } else {
            identifier = folderName
        }

        return Game(
            id: identifier,
            title: title.isEmpty ? fallbackTitle : title,
            titleID: titleID,
            contentID: sfo.string("CONTENT_ID") ?? "",
            appVersion: appVersion,
            category: category,
            folderName: folderName,
            installedAt: Date(),
            payloadBytes: payloadBytes,
            source: source,
            hasCoverArt: hasCoverArt
        )
    }

    /// A game entry for a folder whose metadata could not be read.
    static func placeholder(folderName: String, payloadBytes: Int64, source: Source) -> Game {
        Game(
            id: folderName,
            title: folderName,
            titleID: "",
            contentID: "",
            appVersion: "",
            category: "",
            folderName: folderName,
            installedAt: Date(),
            payloadBytes: payloadBytes,
            source: source,
            hasCoverArt: false
        )
    }
}
