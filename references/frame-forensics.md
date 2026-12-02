# Reference Video Forensics

When recreating an existing motion-graphics, typographic, or UI clip at 4K, never eyeball dimensions, colors, or timing. Measure them directly from extracted frames before writing any rendering code.

## 1. Extract All Frames Losslessly

Use `ffmpeg` without the deprecated `-vsync 0` flag (which produces zero frames on FFmpeg 7/8+):

```bash
ffprobe -v quiet -print_format json -show_format -show_streams ref.mp4
mkdir -p frames
ffmpeg -y -i ref.mp4 frames/frame_%04d.png
```

Record:
- `width`, `height`, `r_frame_rate`, `nb_frames`, `duration`
- `color_space`, `color_primaries`, `color_transfer`, `color_range`

## 2. Separate Static vs. Animated Regions

Stack all frames `(N, H, W, 3)` and compute `max_diff = (stack.max(0) - stack.min(0)).max(2)`:
- **Amplified 10× diff map**: Visually reveals whether the background is truly static or has subtle shimmer/parallax, and isolates the exact animated bounding box.
- **Ignore H.264 IDR refresh spikes**: A subtle `±15–25` single-frame jump across static text at frame `180` or `240` is usually an H.264 keyframe refresh (`3s` GOP), not actual motion. Verify by measuring sub-pixel centroid drift (`< 0.1px` means static).

## 3. Measure Exact Palette & Subtle Accents

- **Background**: Compute the 10th-percentile RGB across a `5×5` grid of tiles to detect flat solids (e.g. `#111111`) vs. radial vignettes or gradients.
- **Foreground tokens**: Measure top-2% and top-40-pixel RGB per word/region, checking channel deltas (`R-G`, `B-G`). Subtle rose/tint accents (only `+4` in R over G on dark text!) disappear to the naked eye at `1×` zoom but pop out immediately in a `3×` contrast-boosted crop.

## 4. Discover Exact Loop Periods via FFT

Track the centroid `(cx, cy)` and contour extremes `(ymin, ymax)` of the moving subject across all `N` frames, subtract the mean, and compute `np.abs(np.fft.rfft(series))`:
- Dominant frequency bin `k` reveals exact cycles per clip (`period_frames = N / k`).
- Check if `period_frames` is an exact integer (e.g. `63 frames` at `60 fps` = `1.05s`) by computing `MAE(frame[i], frame[i + P])`. If `MAE < 2.0` (compression noise floor), the animation is strictly periodic with period `P`.

## 5. Sub-Pixel Typography & Geometry Verification

Before scaling anything to 4K:
1. Locate native macOS fonts if matching macOS UI/code typography (e.g. `SF-Mono-{Light,Regular,Medium}.otf` inside `/System/Applications/Utilities/Terminal.app/Contents/Resources/Fonts/`).
2. Render a full reconstruction at the **original reference resolution** (`W × H`).
3. Generate a **red/cyan difference overlay**:
   ```python
   overlay = np.stack([ref_boost, our_boost, our_boost], axis=2)
   ```
   - Pure white/neutral gray = exact pixel overlap.
   - Red fringe = reference extends further; cyan fringe = our render extends further.
4. Sweep `(font_size, x0, y0, line_height)` and `(subject_cx, subject_cy, subject_scale, t_offset)` until both the background and multiple key frames (`t=0`, `t=T/4`, `t=T/2`) lock with `< 3.0` MAE across the entire frame.
5. Only after locking sub-pixel accuracy at `1×`, multiply coordinates uniformly by `scale = target_width / ref_width`.
