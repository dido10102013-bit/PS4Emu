//
//  AppTheme.swift
//  PS4Emu
//

import SwiftUI

/// Shared visual constants. A restrained palette: one accent, one deep background,
/// and system materials everywhere else so the app reads as native iOS.
enum AppTheme {
    /// PlayStation blue, used for the accent, selection and the boot glow.
    static let accent = Color(red: 0.0, green: 0.44, blue: 0.92)

    static let cardCornerRadius: CGFloat = 18
    static let coverCornerRadius: CGFloat = 14

    /// Deep indigo that the icon uses, for the empty state and boot screen.
    static let deepBackground = Color(red: 0.04, green: 0.06, blue: 0.16)

    static let monoDigits = Font.system(.body, design: .monospaced)
}

/// The gradient the boot screen fades through. The only place the app uses one:
/// it stands in for a game's frame buffer, which is the one thing that should not
/// look like a flat iOS surface.
struct BootGlow: View {
    var body: some View {
        LinearGradient(
            colors: [
                AppTheme.accent.opacity(0.35),
                AppTheme.deepBackground,
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .ignoresSafeArea()
    }
}

extension View {
    /// A card surface that defers to the system's material rather than inventing one.
    func cardSurface() -> some View {
        self
            .background(.background, in: RoundedRectangle(cornerRadius: AppTheme.cardCornerRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: AppTheme.cardCornerRadius, style: .continuous)
                    .strokeBorder(.separator.opacity(0.5), lineWidth: 0.5)
            }
    }
}
