import AppKit
import AVFoundation
import CoreGraphics
import Foundation
import UniformTypeIdentifiers

final class WallpaperWindow: NSWindow {
    private let player: AVQueuePlayer
    private let looper: AVPlayerLooper
    private let playerLayer: AVPlayerLayer

    init(screen: NSScreen, videoURL: URL) {
        let asset = AVURLAsset(url: videoURL)
        let item = AVPlayerItem(asset: asset)
        let queuePlayer = AVQueuePlayer(playerItem: item)
        queuePlayer.isMuted = true
        queuePlayer.actionAtItemEnd = .none
        queuePlayer.preventsDisplaySleepDuringVideoPlayback = false
        queuePlayer.automaticallyWaitsToMinimizeStalling = false

        self.player = queuePlayer
        self.looper = AVPlayerLooper(player: queuePlayer, templateItem: item)
        self.playerLayer = AVPlayerLayer(player: queuePlayer)

        super.init(
            contentRect: screen.frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )

        // Sit directly above macOS's static wallpaper (-2147483624) and below Finder desktop icons (-2147483603)
        let desktopLevel = Int(CGWindowLevelForKey(.desktopWindow))
        self.level = NSWindow.Level(rawValue: desktopLevel)
        self.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        self.isOpaque = true
        self.backgroundColor = NSColor(srgbRed: 17.0 / 255.0, green: 17.0 / 255.0, blue: 17.0 / 255.0, alpha: 1.0)
        self.hasShadow = false
        self.ignoresMouseEvents = true
        self.isReleasedWhenClosed = false
        self.setFrame(screen.frame, display: true)

        let hostView = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        hostView.wantsLayer = true
        hostView.layer?.backgroundColor = self.backgroundColor.cgColor

        playerLayer.frame = hostView.bounds
        playerLayer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        playerLayer.videoGravity = .resizeAspectFill
        playerLayer.backgroundColor = hostView.layer?.backgroundColor
        hostView.layer?.addSublayer(playerLayer)

        self.contentView = hostView
    }

    func play() { player.play() }
    func pause() { player.pause() }

    func teardown() {
        player.pause()
        looper.disableLooping()
        player.removeAllItems()
        orderOut(nil)
        close()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var windows: [WallpaperWindow] = []
    private var statusItem: NSStatusItem!
    private var toggleMenuItem: NSMenuItem!
    private var loginMenuItem: NSMenuItem!
    private var isPausedByUser = false
    private var isScreenAsleepOrLocked = false
    private var videoURL: URL?

    private let savedVideoKey = "LiveWallpaperVideoPath"
    private var appName: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "Live Wallpaper"
    }
    private var launchAgentLabel: String {
        Bundle.main.bundleIdentifier ?? "com.livewallpapercraft.desktop"
    }
    private var launchAgentURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(launchAgentLabel).plist")
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        videoURL = resolveInitialVideo()
        setupMenuBar()
        rebuildWindows()
        registerObservers()
    }

    func applicationWillTerminate(_ notification: Notification) {
        windows.forEach { $0.teardown() }
        windows.removeAll()
    }

    private func resolveInitialVideo() -> URL? {
        let fm = FileManager.default
        if CommandLine.arguments.count > 1 {
            let argPath = CommandLine.arguments[1]
            if fm.fileExists(atPath: argPath) {
                return URL(fileURLWithPath: argPath)
            }
        }
        if let saved = UserDefaults.standard.string(forKey: savedVideoKey), fm.fileExists(atPath: saved) {
            return URL(fileURLWithPath: saved)
        }
        if let bundledMov = Bundle.main.url(forResource: "wallpaper", withExtension: "mov") {
            return bundledMov
        }
        if let bundledMp4 = Bundle.main.url(forResource: "wallpaper", withExtension: "mp4") {
            return bundledMp4
        }
        return nil
    }

    private func makeMenuBarIcon() -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let img = NSImage(size: size, flipped: false) { rect in
            let ctx = NSGraphicsContext.current!.cgContext
            ctx.saveGState()
            let stroke = NSColor.black.cgColor
            ctx.setStrokeColor(stroke)
            ctx.setFillColor(stroke)

            // Crisp rounded monitor frame + subtle kinetic wave inside
            let frameRect = rect.insetBy(dx: 2.0, dy: 3.0)
            let framePath = CGPath(roundedRect: frameRect, cornerWidth: 3.0, cornerHeight: 3.0, transform: nil)
            ctx.setLineWidth(1.5)
            ctx.addPath(framePath)
            ctx.strokePath()

            let wave = CGMutablePath()
            wave.move(to: CGPoint(x: 4.5, y: 9.0))
            wave.addCurve(to: CGPoint(x: 9.0, y: 9.0), control1: CGPoint(x: 6.0, y: 12.2), control2: CGPoint(x: 7.5, y: 12.2))
            wave.addCurve(to: CGPoint(x: 13.5, y: 9.0), control1: CGPoint(x: 10.5, y: 5.8), control2: CGPoint(x: 12.0, y: 5.8))
            ctx.setLineWidth(1.4)
            ctx.setLineCap(.round)
            ctx.addPath(wave)
            ctx.strokePath()
            ctx.restoreGState()
            return true
        }
        img.isTemplate = true
        return img
    }

    private func setupMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = makeMenuBarIcon()
        statusItem.button?.toolTip = appName

        let menu = NSMenu()
        let titleItem = NSMenuItem(title: appName, action: nil, keyEquivalent: "")
        titleItem.isEnabled = false
        menu.addItem(titleItem)
        menu.addItem(.separator())

        toggleMenuItem = NSMenuItem(title: "Pause Animation", action: #selector(togglePlayPause), keyEquivalent: "p")
        toggleMenuItem.target = self
        menu.addItem(toggleMenuItem)

        let chooseItem = NSMenuItem(title: "Choose Video…", action: #selector(chooseVideo), keyEquivalent: "o")
        chooseItem.target = self
        menu.addItem(chooseItem)

        loginMenuItem = NSMenuItem(title: "Start at Login", action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
        loginMenuItem.target = self
        loginMenuItem.state = FileManager.default.fileExists(atPath: launchAgentURL.path) ? .on : .off
        menu.addItem(loginMenuItem)

        menu.addItem(.separator())
        let quitItem = NSMenuItem(title: "Quit", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
    }

    private func rebuildWindows() {
        windows.forEach { $0.teardown() }
        windows.removeAll()
        guard let url = videoURL else { return }

        for screen in NSScreen.screens {
            let win = WallpaperWindow(screen: screen, videoURL: url)
            win.orderFrontRegardless()
            if !isPausedByUser && !isScreenAsleepOrLocked {
                win.play()
            }
            windows.append(win)
        }
    }

    private func updatePlaybackState() {
        let shouldPlay = !isPausedByUser && !isScreenAsleepOrLocked
        for win in windows {
            if shouldPlay { win.play() } else { win.pause() }
        }
        toggleMenuItem.title = isPausedByUser ? "Resume Animation" : "Pause Animation"
    }

    private func registerObservers() {
        let nc = NotificationCenter.default
        nc.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            self?.rebuildWindows()
        }

        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
            self?.isScreenAsleepOrLocked = true
            self?.updatePlaybackState()
        }
        ws.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.isScreenAsleepOrLocked = false
            self?.updatePlaybackState()
        }

        let dnc = DistributedNotificationCenter.default()
        dnc.addObserver(forName: Notification.Name("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
            self?.isScreenAsleepOrLocked = true
            self?.updatePlaybackState()
        }
        dnc.addObserver(forName: Notification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
            self?.isScreenAsleepOrLocked = false
            self?.updatePlaybackState()
        }
    }

    @objc private func togglePlayPause() {
        isPausedByUser.toggle()
        updatePlaybackState()
    }

    @objc private func chooseVideo() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.mpeg4Movie, .quickTimeMovie]
        if panel.runModal() == .OK, let url = panel.url {
            videoURL = url
            UserDefaults.standard.set(url.path, forKey: savedVideoKey)
            rebuildWindows()
        }
    }

    @objc private func toggleLaunchAtLogin() {
        let fm = FileManager.default
        if fm.fileExists(atPath: launchAgentURL.path) {
            try? fm.removeItem(at: launchAgentURL)
            loginMenuItem.state = .off
        } else {
            let exePath = Bundle.main.executablePath ?? CommandLine.arguments[0]
            let plist: [String: Any] = [
                "Label": launchAgentLabel,
                "ProgramArguments": [exePath],
                "RunAtLoad": true,
                "KeepAlive": false,
            ]
            try? fm.createDirectory(at: launchAgentURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            if let data = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0) {
                try? data.write(to: launchAgentURL)
                loginMenuItem.state = .on
            }
        }
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
