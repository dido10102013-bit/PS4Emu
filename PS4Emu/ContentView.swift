//
//  ContentView.swift
//  PS4Emu
//

import SwiftUI

struct ContentView: View {
    var body: some View {
        LibraryView()
    }
}

#Preview {
    ContentView()
        .environment(GameLibrary())
        .environment(ControllerManager())
}
