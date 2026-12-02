<div align="center">
  <img src="assets/icon.svg" alt="live-wallpaper-craft emblem" width="84" height="84">
  <h1>live-wallpaper-craft</h1>
  <p><strong>Stop upscaling blurry clips or settling for frozen macOS Aerial desktops.</strong></p>
  <p>An agent skill and toolkit for recreating or designing native 4K vector live wallpapers for macOS — shipping both Apple Core Media Aerials (Lock Screen) and a 96 KB native Swift menu-bar app (continuous 60 fps Desktop).</p>
  <p>
    <img src="https://img.shields.io/badge/macOS-14%2B_Apple_Silicon-111318?style=flat-square" alt="macOS 14+ Apple Silicon">
    <img src="https://img.shields.io/badge/Output-4K_60%2F240fps_HEVC-10B981?style=flat-square" alt="4K 60/240fps HEVC">
    <img src="https://img.shields.io/badge/Agent_Skill-SKILL.md-1F6FEB?style=flat-square" alt="Agent Skill">
    <img src="https://img.shields.io/badge/License-MIT-0D9488?style=flat-square" alt="License: MIT">
  </p>
  <p>
    <a href="#install">Install</a> ·
    <a href="#how-it-works">How It Works</a> ·
    <a href="#what-you-can-ask">Prompts</a> ·
    <a href="#cli-scripts">Scripts</a> ·
    <a href="./SKILL.md">SKILL.md</a>
  </p>
</div>

<br>

<div align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/workflow-dark.svg">
    <source media="(prefers-color-scheme: light)" srcset="assets/workflow-light.svg">
    <img src="assets/workflow-dark.svg" alt="4-stage pipeline: Forensics, 4K Vector, Lock Screen Aerial, Live Desktop" width="840">
  </picture>
</div>

<br>

## Install

Add the skill to Antigravity, Claude Code, Codex, or Cursor in one command:

```bash
npx skills add KJ-AIML/live-wallpaper-craft
```

Or clone directly into your global skills directory:

```bash
git clone https://github.com/KJ-AIML/live-wallpaper-craft.git ~/.agents/skills/live-wallpaper-craft
```

> [!IMPORTANT]
> **Why both macOS Aerial and a native Swift runner?** Apple's built-in Aerial engine animates on the **Lock Screen & Screen Saver**, then deliberately decelerates and freezes upon Desktop unlock. This skill pairs an Apple Core Media Aerial `.mov` for the Lock Screen with a 96 KB native Swift `AVPlayerLayer` menu-bar app for continuous 60 fps Desktop playback.

---

## How It Works

| 1 · Reverse-Engineer | 2 · Render Native 4K | 3 · Lock Screen Aerial | 4 · Continuous Desktop |
| :--- | :--- | :--- | :--- |
| Extracts frames, measures exact `#RGB` palette, detects integer loop periods via FFT, and verifies `1×` red/cyan overlap. | Renders vector paths & `CoreText` directly at `3840×2400` (16:10) and `3840×2160` (16:9) with tight-patch compositing and exact BT.709 color. | Packages 10-bit `Main 10` HEVC (`bframes=0`, `240 fps`, `AVAssetExportSession`) and preserves `LastETag`/`SourceURL` xattrs so macOS never re-downloads stock files. | Compiles a zero-dependency Swift arm64 app pinned to `CGWindowLevelForKey(.desktopWindow)` (`-2147483623`), auto-pausing on sleep or lock. |

### Why Not Just Upscale or Drop an MP4 into Aerial?

| Capability | AI Video Upscaler | Stock macOS Aerial Hack | `live-wallpaper-craft` |
| :--- | :---: | :---: | :---: |
| Razor-sharp 4K vector typography & curves | ❌ Blurry halos | ⚠️ Depends on source | ✅ Native CoreGraphics + CoreText |
| Exact dark obsidian `#111111` (zero QuickTime gamma drift) | ❌ Washes out | ⚠️ Often shifted | ✅ Verified sRGB → BT.709 round-trip |
| Exact integer loop cadence with zero jump | ❌ Frame drift | ⚠️ Short clips break Desktop | ✅ FFT-locked exact frame period |
| Survives macOS 26/27 Aerial cache check (no 350 MB re-download) | — | ❌ Overwritten in ~5s | ✅ Preserves `LastETag` + `SourceURL` xattrs |
| Keeps moving continuously on Main Desktop | — | ❌ Freezes on unlock | ✅ 96 KB native Swift `AVPlayerLayer` app |
| Zero horizontal cropping on 16:10 MacBook Retina | ❌ 16:9 crop | ❌ 16:9 crop | ✅ Native `3840×2400` 16:10 desktop playback |

---

## What You Can Ask

Once installed, prompt your coding agent in plain language:

- *"Recreate this clip `<url-or-file>` in native 4K for my MacBook and install it as a live wallpaper."*
- *"Design a minimal obsidian 4K live wallpaper with subtle monospace telemetry and an orbiting reticle, then run it on both my Lock Screen and Desktop."*
- *"Package `./my-loop.mov` into an Apple Core Media 240 fps Aerial `.mov` and swap it safely into one of my downloaded macOS Aerial slots."*
- *"Compile a lightweight menu-bar live wallpaper app for `./loop-4k.mov` that pauses automatically when I lock my Mac."*

---

## CLI Scripts

Every script in `scripts/` and `templates/` runs standalone via `uv` (PEP 723 inline dependencies) or macOS `swiftc` — no virtualenv or npm install required.

```bash
# 1. Inspect a reference clip (palette, diff heatmap, FFT loop period)
uv run scripts/analyze-reference.py reference.mp4 --out-dir ./analysis

# 2. Render the included starter 4K 16:10 procedural vector wallpaper (~3s)
uv run templates/starter-render.py -o ./out/orbital-pulse-4k.mov

# 3. Package any seamless 4K clip into an Apple Core Media 240fps 10-bit Aerial .mov
uv run scripts/encode-aerial.py ./out/orbital-pulse-4k.mov \
  -o ./out/orbital-pulse-aerial-240fps.mov \
  --thumbnail ./out/thumb-214x130.png

# 4. List downloaded macOS Aerial slots and install safely (auto APFS clone backup)
./scripts/install-aerial.sh --list
./scripts/install-aerial.sh \
  --video ./out/orbital-pulse-aerial-240fps.mov \
  --slot <AERIAL-UUID> \
  --thumbnail ./out/thumb-214x130.png

# 5. Build, sign, install, and launch the continuous 60fps native Swift Desktop app
./scripts/build-desktop-app.sh \
  --video ./out/orbital-pulse-4k.mov \
  --name OrbitalWallpaper \
  --install --launch
```

<details>
<summary>Repository layout, restoration, and macOS technical notes</summary>

```text
live-wallpaper-craft/
├── SKILL.md                          # Agent skill instructions
├── assets/
│   ├── icon.svg                      # 128x128 emblem
│   ├── workflow-dark.svg             # Adaptive dark pipeline diagram
│   └── workflow-light.svg            # Adaptive light pipeline diagram
├── references/
│   ├── frame-forensics.md            # FFT period analysis & red/cyan sub-pixel verification
│   ├── vector-rendering.md           # Tight-patch CoreGraphics compositing & BT.709 color rules
│   ├── macos-aerial-spec.md          # macOS 14–27 Aerial paths, xattrs, and #2D2D31 fix
│   └── native-desktop-runner.md      # Window layer -2147483623, sleep hooks, and codesigning
├── scripts/
│   ├── analyze-reference.py          # Reference video forensic analyzer
│   ├── encode-aerial.py              # Apple Core Media 10-bit 240fps Aerial packager
│   ├── install-aerial.sh             # Reversible macOS Aerial slot installer (xattr-safe)
│   ├── restore-aerial.sh             # One-click restore original Apple Aerial + Index.plist
│   └── build-desktop-app.sh          # Native Swift arm64 .app compiler & signer
└── templates/
    ├── LiveWallpaperApp.swift        # Menu-bar AVPlayerLayer desktop runner source
    └── starter-render.py             # Complete 4K orbital-pulse procedural starter
```

**Requirements:** macOS 14+ (tested on macOS 27 Apple Silicon), `ffmpeg` / `ffprobe`, `uv`, and Xcode Command Line Tools (`swiftc`).

**Restoring a stock Apple Aerial anytime:**

```bash
./scripts/restore-aerial.sh <AERIAL-UUID> --with-index
```

</details>

---

## License

MIT © 2026 [KJ-AIML](https://github.com/KJ-AIML)
