//
//  PS4EmuApp.swift
//  PS4Emu
//

import SwiftUI

@main
struct PS4EmuApp: App {
    @State private var library = GameLibrary()
    @State private var controllers = ControllerManager()

    var body: some Scene {
        WindowGroup {
            LibraryView()
                .environment(library)
                .environment(controllers)
                .tint(AppTheme.accent)
        }
    }
}
