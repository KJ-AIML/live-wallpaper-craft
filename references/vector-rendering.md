# Native 4K Vector Rendering & Color Accuracy

## 1. Canvas Geometry for MacBook & External Displays

| Target | Resolution | Aspect | Best Used For |
| :--- | :---: | :---: | :--- |
| MacBook Retina (16:10) | `3840 × 2400` | `1.60 : 1` | Continuous Desktop app on MacBook Air/Pro (`2560×1664`, `3024×1964`, `3456×2234`) — prevents left/right edge cropping |
| 4K UHD (16:9) | `3840 × 2160` | `1.78 : 1` | macOS Aerial (Apple's exact landscape Aerial dimension) and external 4K monitors |

When scaling a wider reference (e.g. `1200×630` = `1.90:1`) to `3840×2400`:
- Anchor the hero subject at canvas center `(W/2, H/2)` using horizontal scale `S = W / ref_w` so horizontal framing and margins stay authentic.
- Extend top/bottom background pattern naturally (never stretch vertically and never leave unintended black bars).

## 2. Tight-Patch Compositing (~150× Speedup)

For wallpapers with a static high-density background (typography, dot grids, blueprints) and a localized animated subject:
1. Render the full `3840×2400` static background **once** into a pre-multiplied sRGB `CGBitmapContext` (`kCGColorSpaceSRGB`).
2. For each unique frame in one exact loop period (`N = round(loop_seconds * fps)`):
   - Allocate a small transparent RGBA `CGBitmapContext` sized tightly around the animated subject + motion margin (e.g. `320×320` instead of `3840×2400`).
   - Draw vector paths (using `kCGBlendModeClear` inside the transparent patch for mask cutouts like eyes/holes).
   - Premultiplied-alpha composite the patch onto a numpy copy of the static background:
     ```python
     alpha = patch[:, :, 3:4].astype(np.float32) / 255.0
     comp = patch[:, :, :3].astype(np.float32) + dst * (1.0 - alpha)
     ```
   - Typical speed on Apple Silicon: **63–252 native 4K frames in 1.5–4 seconds**.

## 3. Exact BT.709 Color Accuracy (Zero QuickTime Gamma Washout)

Dark obsidian wallpapers (`#111111` = RGB `17, 17, 17`) easily turn washed-out gray (`24, 24, 24`) on macOS QuickTime and AVFoundation if color tags are missing or mismatched.

Always enforce all four rules:
1. Create your `CGContext` with explicit `CGColorSpaceCreateWithName(Quartz.kCGColorSpaceSRGB)`.
2. Convert RGB → YUV with explicit BT.709 matrix and TV range:
   ```bash
   -vf scale=out_color_matrix=bt709:out_range=tv -pix_fmt yuv420p
   ```
3. Write **both** container and bitstream VUI color tags:
   - **H.264 (`libx264`)**:
     ```bash
     -x264-params colorprim=bt709:transfer=bt709:colormatrix=bt709 \
     -color_primaries bt709 -color_trc bt709 -colorspace bt709 -color_range tv
     ```
   - **HEVC (`libx265`)**:
     ```bash
     -tag:v hvc1 \
     -x265-params colorprim=bt709:transfer=bt709:colormatrix=bt709:range=limited \
     -color_primaries bt709 -color_trc bt709 -colorspace bt709 -color_range tv
     ```
4. **Post-encode verification**: Decode frames `0`, `N`, and `total - 1` back to PNG with `ffmpeg` and assert:
   - Corner background median RGB equals target within `±1` (e.g. `[17, 17, 17]`).
   - Loop exactness `MAE(frame[0], frame[N]) < 0.05`.
   - Boundary continuity `MAE(frame[total-1], frame[0])` matches single-frame step `MAE(frame[0], frame[1])`.
