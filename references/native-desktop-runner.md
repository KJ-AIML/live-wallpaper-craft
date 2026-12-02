# Native macOS Desktop Live Wallpaper Runner

Because Apple's native Aerial freezes upon Desktop unlock, continuous 60 fps motion on the main Desktop requires a lightweight borderless window placed directly in macOS's desktop window layer.

## 1. Exact macOS Window Layer Stack

Verified on macOS 27 (Apple Silicon) via `CGWindowListCopyWindowInfo`:

| Window Layer | Owner | Role |
| :---: | :--- | :--- |
| `20` | `Dock` | Dock |
| `-2147483603` | `Finder` | Desktop icons & right-click desktop canvas |
| **`-2147483623`** | **`CGWindowLevelForKey(.desktopWindow)`** | **Live Wallpaper App Window (exact sweet spot)** |
| `-2147483624` | `WindowManager` | macOS static/paused Wallpaper |
| `-2147483626` | `Window Server` | Display backstop |

Pinning the borderless `NSWindow` to `NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)))` places the live video:
- **Above** macOS's paused Desktop wallpaper (`-2147483624`).
- **Below** Finder desktop icons (`-2147483603`), all application windows, Mission Control, Stage Manager, Dock, and Menu Bar.

## 2. Required Window & Player Flags

```swift
window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)))
window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
window.ignoresMouseEvents = true
window.isOpaque = true
window.hasShadow = false

player.isMuted = true
player.preventsDisplaySleepDuringVideoPlayback = false  // Critical: never block Mac sleep!
player.automaticallyWaitsToMinimizeStalling = false
playerLayer.videoGravity = .resizeAspectFill
```

Use `AVQueuePlayer` + `AVPlayerLooper` on a short (`10.50s`, ~1 MB) 16:10 (`3840×2400`) HEVC (`hvc1`) `.mov` file:
- Hardware-decoded on Apple Silicon's dedicated Media Engine (`~0.3–1.5%` CPU, `~75 MB` RSS).
- Zero micro-hitch across loop boundaries when the video length is an exact integer multiple of the animation cycle.

## 3. Battery & Lifecycle Hygiene

Always observe these notifications in `AppDelegate`:
- `NSWorkspace.screensDidSleepNotification` / `screensDidWakeNotification` → pause on sleep, resume on wake.
- `DistributedNotificationCenter` `com.apple.screenIsLocked` / `com.apple.screenIsUnlocked` → pause while locked (so Lock Screen Aerial runs alone), resume on unlock.
- `NSApplication.didChangeScreenParametersNotification` → rebuild windows cleanly whenever an external display is connected, disconnected, or resized.
- Set `LSUIElement = true` in `Info.plist` so the app runs strictly as a Menu Bar accessory without cluttering the Dock.

## 4. Clean Code Signing Without Detritus Errors

Copied `.mov` files often carry `com.apple.provenance` or `com.apple.quarantine` extended attributes, which cause `codesign` to fail with `resource fork, Finder information, or similar detritus not allowed`. Always run:

```bash
xattr -cr MyWallpaper.app
codesign --force --deep --sign - MyWallpaper.app
codesign --verify --verbose MyWallpaper.app
```
