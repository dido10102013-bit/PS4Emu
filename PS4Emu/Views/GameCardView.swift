//
//  GameCardView.swift
//  PS4Emu
//

import SwiftUI

/// One title in the grid: a 2:3 cover with the title beneath it.
struct GameCardView: View {
    @Environment(GameLibrary.self) private var library
    let game: Game

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            cover
            VStack(alignment: .leading, spacing: 2) {
                Text(game.displayTitle)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                Text(game.titleID.isEmpty ? game.formattedSize : game.titleID)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
            }
        }
        .contentShape(Rectangle())
    }

    private var cover: some View {
        ZStack {
            if let image = library.coverImage(for: game) {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                placeholderCover
            }
        }
        .aspectRatio(3.0 / 4.0, contentMode: .fit)
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: AppTheme.coverCornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: AppTheme.coverCornerRadius, style: .continuous)
                .strokeBorder(.white.opacity(0.08), lineWidth: 0.5)
        }
        .shadow(color: .black.opacity(0.18), radius: 10, x: 0, y: 5)
    }

    private var placeholderCover: some View {
        ZStack {
            Rectangle().fill(.quaternary)
            VStack(spacing: 8) {
                Image(systemName: "opticaldisc")
                    .font(.system(size: 30, weight: .light))
                    .foregroundStyle(.secondary)
                if !game.titleID.isEmpty {
                    Text(game.titleID)
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}

#Preview {
    GameCardView(
        game: Game.placeholder(folderName: "CUSA00001", payloadBytes: 42_000_000_000, source: .package)
    )
    .environment(GameLibrary())
    .frame(width: 170)
    .padding()
}
