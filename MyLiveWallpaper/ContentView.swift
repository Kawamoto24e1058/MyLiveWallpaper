import SwiftUI
import AVFoundation
import Combine
import CoreGraphics

// MARK: - VideoPlayerView (NSViewRepresentable)
struct VideoPlayerView: NSViewRepresentable {
    let player: AVQueuePlayer

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        let playerLayer = AVPlayerLayer(player: player)
        playerLayer.videoGravity = .resizeAspectFill
        
        view.wantsLayer = true
        view.layer?.addSublayer(playerLayer)
        
        context.coordinator.playerLayer = playerLayer
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        if context.coordinator.playerLayer?.player != player {
            print("[VideoPlayerView] Player instance changed, updating layer.")
            context.coordinator.playerLayer?.player = player
        }
        context.coordinator.playerLayer?.frame = nsView.bounds
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    class Coordinator {
        var playerLayer: AVPlayerLayer?
    }
}

// MARK: - PlayerManager (ObservableObject)
class PlayerManager: ObservableObject {
    @Published var player: AVQueuePlayer?
    @Published var isPlaying = false
    
    // Strong references to critical components
    private var looper: AVPlayerLooper?
    private var playerItem: AVPlayerItem?
    private var accessedURL: URL?

    func setupVideo(url: URL) {
        print("[PlayerManager] Setting up video at: \(url.path)")
        
        // 1. Clean up previous resources
        stopAndCleanup()
        
        // 2. Start accessing security-scoped resource
        if url.startAccessingSecurityScopedResource() {
            self.accessedURL = url
            print("[PlayerManager] Successfully accessed security-scoped resource.")
        } else {
            print("[PlayerManager] WARNING: Failed to access security-scoped resource. Playback might fail if in Sandbox.")
        }
        
        // 3. Create Asset and PlayerItem
        let asset = AVAsset(url: url)
        let newItem = AVPlayerItem(asset: asset)
        self.playerItem = newItem
        
        // 4. Setup QueuePlayer
        let queuePlayer = AVQueuePlayer(playerItem: newItem)
        queuePlayer.isMuted = true // Mute for wallpaper
        self.player = queuePlayer
        
        // 5. Setup Looper (held strongly by this class)
        self.looper = AVPlayerLooper(player: queuePlayer, templateItem: newItem)
        print("[PlayerManager] AVPlayerLooper initialized.")
        
        resume()
    }

    func pause() {
        print("[PlayerManager] Pausing playback.")
        player?.pause()
        isPlaying = false
    }

    func resume() {
        print("[PlayerManager] Resuming playback.")
        player?.play()
        isPlaying = true
    }
    
    func stopAndCleanup() {
        print("[PlayerManager] Cleaning up resources.")
        pause()
        player?.removeAllItems()
        player = nil
        looper = nil
        playerItem = nil
        
        if let url = accessedURL {
            url.stopAccessingSecurityScopedResource()
            accessedURL = nil
            print("[PlayerManager] Stopped accessing security-scoped resource.")
        }
    }
}

// MARK: - ContentView
struct ContentView: View {
    @EnvironmentObject var appState: AppState
    @StateObject private var playerManager = PlayerManager()
    @State private var isWallpaperSet = false
    
    private let bookmarkKey = "LastVideoBookmarkV3"

    var body: some View {
        VStack(spacing: 20) {
            if !isWallpaperSet {
                VStack(spacing: 20) {
                    Image(systemName: "film.stack")
                        .font(.system(size: 80))
                        .foregroundColor(.accentColor)
                    
                    Text("Live Wallpaper")
                        .font(.largeTitle)
                        .fontWeight(.bold)
                    
                    Text("Ready to bring your desktop to life?")
                        .font(.headline)
                    
                    Text("Select a video file from the Menu Bar (右上) to begin.")
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                    
                    Button("Select Video Now") {
                        selectVideo()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                }
                .frame(width: 500, height: 400)
            } else {
                if let player = playerManager.player {
                    VideoPlayerView(player: player)
                        .ignoresSafeArea()
                        .onAppear {
                            configureWallpaperWindow()
                            setupSmartPauseObservers()
                        }
                }
            }
        }
        .onAppear {
            loadSavedVideo()
        }
        .onChange(of: appState.shouldOpenPanel) { newValue in
            if newValue {
                selectVideo()
                appState.shouldOpenPanel = false
            }
        }
    }

    private func selectVideo() {
        let panel = NSOpenPanel()
        panel.message = "Choose a video for your wallpaper"
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.movie, .quickTimeMovie, .mpeg4Movie]
        
        if panel.runModal() == .OK {
            if let url = panel.url {
                saveBookmark(for: url)
                playerManager.setupVideo(url: url)
                self.isWallpaperSet = true
            }
        }
    }

    private func saveBookmark(for url: URL) {
        do {
            let bookmarkData = try url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
            UserDefaults.standard.set(bookmarkData, forKey: bookmarkKey)
            print("[ContentView] Saved security-scoped bookmark.")
        } catch {
            print("[ContentView] ERROR: Failed to save bookmark: \(error)")
        }
    }

    private func loadSavedVideo() {
        guard let bookmarkData = UserDefaults.standard.data(forKey: bookmarkKey) else {
            print("[ContentView] No saved bookmark found.")
            return 
        }
        
        var isStale = false
        do {
            let url = try URL(resolvingBookmarkData: bookmarkData, options: .withSecurityScope, relativeTo: nil, bookmarkDataIsStale: &isStale)
            print("[ContentView] Resolved bookmark: \(url.path)")
            if isStale {
                print("[ContentView] Bookmark is stale, regenerating.")
                saveBookmark(for: url)
            }
            playerManager.setupVideo(url: url)
            self.isWallpaperSet = true
        } catch {
            print("[ContentView] ERROR: Failed to resolve bookmark: \(error)")
        }
    }

    private func configureWallpaperWindow() {
        // Run on the main thread to modify window properties safely
        DispatchQueue.main.async {
            guard let window = NSApplication.shared.windows.first(where: { $0.isVisible && !$0.className.contains("NSColorPanel") }) else { return }
            
            print("[ContentView] Configuring window for desktop mode.")
            window.level = NSWindow.Level(Int(CGWindowLevelForKey(.desktopWindow)))
            window.styleMask = [.borderless]
            
            if let screen = window.screen {
                window.setFrame(screen.frame, display: true)
            }
            
            window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
            window.ignoresMouseEvents = true
            window.orderBack(nil)
        }
    }

    private func setupSmartPauseObservers() {
        let ws = NSWorkspace.shared.notificationCenter
        
        ws.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { _ in playerManager.pause() }
        ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in playerManager.resume() }
        
        ws.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { _ in playerManager.pause() }
        ws.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { _ in playerManager.resume() }

        ws.addObserver(forName: NSWorkspace.sessionDidResignActiveNotification, object: nil, queue: .main) { _ in playerManager.pause() }
        ws.addObserver(forName: NSWorkspace.sessionDidBecomeActiveNotification, object: nil, queue: .main) { _ in playerManager.resume() }
    }
}

#Preview {
    ContentView()
}
