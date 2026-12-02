---
name: live-wallpaper-craft
description: >-
  Create native 4K procedural vector live wallpapers for macOS (from scratch or
  by reverse-engineering a reference video/GIF), encode exact Apple Core Media
  Aerial .mov files for the Lock Screen & Screen Saver, and compile a zero-bloat
  native Swift menu-bar app that plays 60 fps hardware-decoded live wallpapers
  continuously on the macOS Desktop. Use whenever the user asks to recreate a
  video in 4K for wallpaper, design a custom animated desktop/lock-screen
  wallpaper, install a custom macOS Aerial, or keep a live wallpaper moving on
  the macOS Desktop.
---

# Live Wallpaper Craft

End-to-end engineering workflow for creating razor-sharp **native 4K live wallpapers for macOS** — never blurry AI upscales, never washed-out QuickTime gamma, and never stuck frozen on the Desktop.

## Core Principles

1. **Vector-Native 4K, Never Blind Upscaling**: When recreating a clean motion-graphics, typographic, or UI reference clip, extract frames, measure exact colors/typography/motion periods, and re-render procedurally at native 4K (`3840×2400` for 16:10 MacBook Retina, `3840×2160` for 16:9 UHD).
2. **Exact Mathematical Looping**: Compute a loop period `T` where `T * fps` is an exact integer frame count (`N`). Render only those `N` unique frames once, verify `MAE(frame[0], frame[N]) ≈ 0` and smooth velocity across `frame[N-1] → frame[0]`, then repeat cleanly.
3. **Color-Accurate BT.709 Pipeline**: Render in explicit sRGB (`kCGColorSpaceSRGB`) and tag every output stream with `color_primaries=bt709`, `color_trc=bt709`, `colorspace=bt709`, and `color_range=tv`. Always decode Frame 0 back with `ffmpeg` and verify dark background RGB (e.g. `#111111` = `(17, 17, 17)`) round-trips within `±1` — eliminating macOS QuickTime gamma washout.
4. **Honest macOS Architecture Split**:
   - **Lock Screen & Screen Saver** → Native **macOS Aerial** (`~/Library/Application Support/com.apple.wallpaper/aerials/` on macOS 26/27 Tahoe+, or `/Library/Application Support/com.apple.idleassetsd/` on Sonoma/Sequoia). Apple's native Aerial **always decelerates and freezes** on Desktop unlock — do not promise continuous Desktop motion from Aerial alone.
   - **Continuous Desktop Motion (60 fps)** → Native compiled Swift menu-bar app (`AVQueuePlayer` + `AVPlayerLooper` + `AVPlayerLayer`) pinned to `CGWindowLevelForKey(.desktopWindow)` (`-2147483623`, right above macOS static wallpaper and below Finder desktop icons), auto-pausing on sleep/lock.
5. **Reversible by Default**: Before replacing any system Aerial slot, always APFS-clone (`cp -cp`) the original `.mov`, thumbnail `.png`, and `Index.plist` into a backup directory and ship a 1-click restore script.

---

## Workflow

### Phase 1 — Inspect the Target Display & Reference (If Recreating)

Check the user's Mac display geometry first so you pick the right aspect ratio:

```bash
system_profiler SPDisplaysDataType | grep -E "Display Type|Resolution|Main Display"
```

- **MacBook Air / Pro Built-in Liquid Retina** (`2560×1664`, `3024×1964`, `3456×2234`): pair **`3840×2400` (16:10)** for the Desktop runner (prevents left/right edge cropping) with **`3840×2160` (16:9)** for macOS Aerial.
- **External 4K Display** (`16:9`): use **`3840×2160`**.

If recreating an existing reference clip or URL, run the bundled forensic analyzer first — never eyeball dimensions, colors, or loop periods:

```bash
uv run scripts/analyze-reference.py /path/to/reference.mp4 --out-dir ./analysis
```

Read [references/frame-forensics.md](./references/frame-forensics.md) for the exact procedure:
- Extract all frames with `ffmpeg` (without deprecated `-vsync 0`).
- Measure corner/flat background RGB, syntax-highlight/accent RGBs, and line spacing.
- Run FFT on motion centroids/contours to uncover exact integer loop periods (`T * 60 = integer`).
- Match typography via macOS `CoreText` + local fonts (e.g. `SF-Mono-Light.otf` in `/System/Applications/Utilities/Terminal.app/Contents/Resources/Fonts/`) and verify sub-pixel overlap with a red/cyan difference overlay at reference resolution before scaling to 4K.

### Phase 2 — Render Native 4K Vector Frames

Use macOS native **CoreGraphics (`Quartz`) + CoreText** (or Metal/Canvas when shaders are required). Start from [templates/starter-render.py](./templates/starter-render.py) and read [references/vector-rendering.md](./references/vector-rendering.md).

Key engineering optimizations:
- **Static Background + Tight-Patch Compositing**: Render any static 4K background once into an sRGB bitmap buffer; per animated frame, rasterize only the tight bounding box around the moving subject onto a transparent RGBA patch and alpha-composite onto a copy of the background (`~150×` faster — 63–252 4K frames render in `1–4 seconds`).
- **Dual Deliverables**:
  - **Desktop / Universal 4K**: `3840×2400` (16:10) and/or `3840×2160` (16:9), `60 fps`, `10–15s` exact multiple of the loop period, H.264 High (`crf 14`) and HEVC (`hvc1`, `crf 16`) with `-movflags +faststart`.
  - **Verify Every Encoded File**: Run `ffprobe` for exact resolution/fps/BT.709 tags, decode frames `0`, `N`, and `total-1`, confirm background RGB accuracy and loop boundary continuity, and visually inspect a 1:1 native 4K crop.

### Phase 3 — Install for Lock Screen & Screen Saver (macOS Aerial)

Read [references/macos-aerial-spec.md](./references/macos-aerial-spec.md) before touching any macOS Aerial files. Native Aerial has strict undocumented requirements on macOS Sequoia / Tahoe (26/27+) — violating any one of them causes either silent re-download of Apple's 350 MB stock video or a blank `#2D2D31` gray Desktop:

1. **Encode to Exact Apple Core Media Spec** via [scripts/encode-aerial.py](./scripts/encode-aerial.py):
   - **`3840×2160`**, **10-bit HEVC (`Main 10`, `yuv420p10le`, `hvc1`, `bt709`)**
   - **`bframes=0`** (eliminates B-frame `elst` edit-list offset so `segments=[(0.0, dur, 0.0, dur)]`)
   - **`240 fps`** (or exact match to the target slot) and **duration `>=` the replaced Apple Aerial** (e.g. `252.0s` for a `243.3s` slot)
   - **Remux via `AVAssetExportSession(AVAssetExportPresetPassthrough)`** so Apple Core Media writes native `tapt`, `mvhd (600)`, and `Core Media Video` atoms.
2. **Install Safely with Cache xattr Preservation** via [scripts/install-aerial.sh](./scripts/install-aerial.sh):
   - APFS-clone (`cp -cp`) the original `.mov`, `.png` thumbnail, and `Index.plist` into `./backup/`.
   - Preserve `LastETag` and `SourceURL` extended attributes (`xattr`) from the original Apple files so `WallpaperAerialsExtension` does not detect a cache mismatch and re-download the stock asset.
   - Reload `WallpaperAgent` and `WallpaperAerialsExtension`, wait 5s, and confirm with `lsof` that `WallpaperAerialsExtension` has our custom `.mov` open and intact.
3. **Always Ship Restoration**: Verify [scripts/restore-aerial.sh](./scripts/restore-aerial.sh) is present and executable.

### Phase 4 — Enable Continuous 60 fps Motion on the macOS Desktop

Because Apple's native Aerial freezes upon unlock, compile and launch the native Swift Desktop runner whenever the user wants the wallpaper to **keep animating on the main Desktop**.

Read [references/native-desktop-runner.md](./references/native-desktop-runner.md) and run [scripts/build-desktop-app.sh](./scripts/build-desktop-app.sh):

```bash
./scripts/build-desktop-app.sh \
  --video ./out/wallpaper-4k-16x10-hevc.mov \
  --name "LiveWallpaper" \
  --install
```

This compiles [templates/LiveWallpaperApp.swift](./templates/LiveWallpaperApp.swift) with `swiftc -O` into an arm64 macOS `.app` (`~96 KB` binary, `LSUIElement=true`), strips detritus xattrs, ad-hoc signs it, and launches a borderless hardware-decoded `AVPlayerLayer` window at `CGWindowLevelForKey(.desktopWindow)` across all Spaces and Displays — with a Menu Bar icon offering **Pause/Resume**, **Choose Video…**, **Start at Login**, and **Quit**, plus automatic pause on display sleep or screen lock.

Verify live operation with `ps`, `lsof`, and `CGWindowListCopyWindowInfo` confirming the window sits between macOS `Wallpaper` (`-2147483624`) and `Finder` (`-2147483603`).

---

## Reference Library & Tools

- [scripts/analyze-reference.py](./scripts/analyze-reference.py) — Forensic video analyzer (palette, motion bounding box, diff heatmap, FFT loop period detector)
- [templates/starter-render.py](./templates/starter-render.py) — Fast native 4K CoreGraphics + CoreText procedural renderer with tight-patch compositing & BT.709 verification
- [scripts/encode-aerial.py](./scripts/encode-aerial.py) — Apple Core Media 4K 10-bit 240fps Aerial `.mov` packager (`libx265 bframes=0` + `AVAssetExportSession` passthrough)
- [scripts/install-aerial.sh](./scripts/install-aerial.sh) & [scripts/restore-aerial.sh](./scripts/restore-aerial.sh) — Safe macOS Aerial slot swapper & 1-click restorer with xattr preservation
- [templates/LiveWallpaperApp.swift](./templates/LiveWallpaperApp.swift) & [scripts/build-desktop-app.sh](./scripts/build-desktop-app.sh) — Zero-dependency native Swift macOS Desktop live wallpaper app & builder
- [references/frame-forensics.md](./references/frame-forensics.md) — Sub-pixel recreation methodology
- [references/vector-rendering.md](./references/vector-rendering.md) — 4K vector math, color accuracy, and encoding checklist
- [references/macos-aerial-spec.md](./references/macos-aerial-spec.md) — macOS Sonoma/Sequoia/Tahoe Aerial internals & troubleshooting
- [references/native-desktop-runner.md](./references/native-desktop-runner.md) — Window levels, multi-display handling, and battery efficiency
