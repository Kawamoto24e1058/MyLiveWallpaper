//
//  MyLiveWallpaperApp.swift
//  MyLiveWallpaper
//
//  Created by 川本晴春 on 2026/03/17.
//

import SwiftUI
import Combine

@main
struct MyLiveWallpaperApp: App {
    @StateObject private var appState = AppState()

    var body: some Scene {
        // Main window for the wallpaper
        WindowGroup {
            ContentView()
                .environmentObject(appState)
        }

        // Menu Bar Extra (Status Bar Item)
        MenuBarExtra("Live Wallpaper", systemImage: "film") {
            Button("Select Video...") {
                appState.triggerVideoSelection()
            }
            Divider()
            Button("Quit") {
                NSApplication.shared.terminate(nil)
            }
        }
    }
}

class AppState: ObservableObject {
    @Published var shouldOpenPanel = false

    func triggerVideoSelection() {
        shouldOpenPanel = true
    }
}
