# macOS Aerial Internals & Gotchas (Sonoma / Sequoia / Tahoe)

## 1. Where Apple Stores Aerial Assets

Apple changed the Aerial storage location across macOS releases:

| macOS Version | Downloaded Videos Path | Thumbnails & Manifest |
| :--- | :--- | :--- |
| **macOS 26 / 27 (Tahoe+)** | `~/Library/Application Support/com.apple.wallpaper/aerials/videos/<UUID>.mov` | `~/Library/Application Support/com.apple.wallpaper/aerials/thumbnails/<UUID>.png` (`214×130` RGBA) & `manifest/entries.json` (user-owned, no `sudo` required) |
| **macOS 14 / 15 (Sonoma / Sequoia)** | `/Library/Application Support/com.apple.idleassetsd/Customer/4KSDR240FPS/<UUID>.mov` | Managed by `idleassetsd` (requires admin privileges to modify) |

Active wallpaper state is stored in binary plist `~/Library/Application Support/com.apple.wallpaper/Store/Index.plist`.

## 2. The Critical Behavioral Truth: Lock Screen vs. Desktop

Apple's built-in macOS Aerial engine (`WallpaperAerialsExtension`) is intentionally designed to:
- **Animate continuously** on the **Lock Screen** and **Screen Saver**.
- **Smoothly decelerate and freeze** onto a static frame upon unlocking to the **Desktop**.

There is no native macOS toggle to keep an Aerial animating continuously on the Desktop. For continuous 60 fps Desktop motion, pair macOS Aerial (for Lock Screen) with the native Swift Desktop runner in [native-desktop-runner.md](./native-desktop-runner.md).

## 3. Why Custom Aerial Videos Fail (and How to Prevent Every Failure)

### Pitfall A — Silent Re-Download of Apple's 350 MB Original Video
On macOS 26/27+, `WallpaperAerialsExtension` checks extended attributes (`xattr`) on every file in `aerials/videos/` and `aerials/thumbnails/`:
- `LastETag`
- `SourceURL`

If you overwrite `<UUID>.mov` with plain `cp`, those xattrs are lost. Within ~5 seconds of reloading `WallpaperAgent`, macOS silently downloads the original 350 MB Apple video from `sylvan.apple.com` and overwrites your file.

**Fix**: Always copy `LastETag` and `SourceURL` hex values from the original backup onto your replacement `.mov` and `.png` using `xattr -px` / `xattr -wx` (automated in `scripts/install-aerial.sh`).

### Pitfall B — Lock Screen Plays, But Desktop Turns Solid Dark Gray (`#2D2D31`)
The Desktop wallpaper renderer is far stricter than the Lock Screen `AVPlayer`. A custom `.mov` will work on Lock Screen yet fail to solid `#2D2D31` gray on Desktop if any of the following mismatches exist:
1. **Non-zero `elst` edit list (`source.start > 0`)**: Standard `libx265` with B-frames writes an edit list like `[(dur, 2000, 65536)]`. Pass `bframes=0` so `segments = [(0.0, dur, 0.0, dur)]`.
2. **Duration shorter than the replaced Aerial slot**: If macOS seeks to a saved or mid-clip timestamp (e.g. `> 63s` inside a `243.3s` slot), seeking past EOF yields `#2D2D31`. Repeat closed-GOP raw HEVC cycles so `duration >= original_duration` (e.g. `252.0s`).
3. **Non-standard resolution or container**: Landscape Apple Aerials are `3840×2160`, `240 fps`, `HEVC Main 10` (`yuv420p10le`, `hvc1`, `level 183`), `mvhd timescale=600`, `Core Media Video` handler, with `tapt` aperture atoms.
4. **FFmpeg muxer metadata**: Always pass the muxed `.mov` through Apple's native `AVAssetExportSession(AVAssetExportPresetPassthrough)` (implemented in `scripts/encode-aerial.py`) so macOS Core Media writes the exact container atoms Apple expects.

## 4. Verification After Installation

After reloading `WallpaperAgent` and `WallpaperAerialsExtension`, wait 5–6 seconds and verify:

```bash
ls -lh "$HOME/Library/Application Support/com.apple.wallpaper/aerials/videos/<UUID>.mov"
lsof -p $(pgrep -d, -f "WallpaperAerialsExtension") | grep "<UUID>.mov"
```

Success criteria:
- File size remains your exact custom byte count (not reverted to ~350 MB).
- `WallpaperAerialsExtension` holds an open read file descriptor (`3r`) directly on your custom `.mov`.
