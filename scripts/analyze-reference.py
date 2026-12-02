#!/usr/bin/env python3
# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy", "pillow"]
# ///
"""
Forensic analyzer for reference videos/GIFs before recreating them in native 4K.

Extracts all frames, measures background uniformity, finds the animated bounding
box, detects dominant loop periods via FFT, and saves contrast-boosted inspection
artifacts (frame0_boosted.png and diff_map_10x.png).
"""

from __future__ import annotations

import argparse
import glob
import json
import subprocess
import sys
import tempfile
from pathlib import Path

import numpy as np
from PIL import Image


def probe_video(path: Path) -> dict:
    raw = subprocess.check_output(
        ["ffprobe", "-v", "quiet", "-print_format", "json", "-show_format", "-show_streams", str(path)]
    ).decode()
    return json.loads(raw)


def main() -> None:
    parser = argparse.ArgumentParser(description="Analyze a reference video for 4K vector recreation")
    parser.add_argument("input", type=Path, help="Path to reference .mp4/.mov/.gif")
    parser.add_argument("--out-dir", type=Path, default=Path("./analysis"), help="Output directory for artifacts")
    parser.add_argument("--diff-threshold", type=int, default=15, help="Pixel range threshold for animated region")
    args = parser.parse_args()

    if not args.input.exists():
        print(f"Error: file not found: {args.input}", file=sys.stderr)
        sys.exit(1)

    args.out_dir.mkdir(parents=True, exist_ok=True)
    meta = probe_video(args.input)
    vstream = next((s for s in meta.get("streams", []) if s.get("codec_type") == "video"), None)
    if not vstream:
        print("Error: no video stream found", file=sys.stderr)
        sys.exit(1)

    fps_parts = vstream.get("r_frame_rate", "60/1").split("/")
    fps = float(fps_parts[0]) / float(fps_parts[1]) if len(fps_parts) == 2 else float(fps_parts[0])
    print("=== Stream Metadata ===")
    print(f"  Resolution : {vstream['width']}x{vstream['height']}")
    print(f"  Codec      : {vstream.get('codec_name')} ({vstream.get('pix_fmt')})")
    print(f"  Frame rate : {fps:.3f} fps ({vstream.get('r_frame_rate')})")
    print(f"  Duration   : {meta['format'].get('duration')}s ({vstream.get('nb_frames', '?')} frames)")
    print(
        f"  Color      : {vstream.get('color_primaries')}/{vstream.get('color_transfer')}/"
        f"{vstream.get('color_space')} ({vstream.get('color_range')})"
    )

    with tempfile.TemporaryDirectory() as tmp:
        subprocess.run(
            ["ffmpeg", "-y", "-i", str(args.input), f"{tmp}/frame_%05d.png"],
            check=True,
            stderr=subprocess.DEVNULL,
        )
        frame_files = sorted(glob.glob(f"{tmp}/frame_*.png"))
        imgs = np.stack([np.array(Image.open(f).convert("RGB")) for f in frame_files], axis=0)

    n, h, w, _ = imgs.shape
    f0 = imgs[0]
    print(f"\nExtracted {n} frames ({w}x{h})")

    # 1. Background color uniformity (5x5 grid of 10th-percentile RGB)
    print("\n=== Background 10th-Percentile RGB (3x3 sample) ===")
    for r in (0, 2, 4):
        row = []
        for c in (0, 2, 4):
            patch = f0[r * h // 5 : (r + 1) * h // 5, c * w // 5 : (c + 1) * w // 5]
            p10 = np.percentile(patch.reshape(-1, 3), 10, axis=0)
            row.append(f"({p10[0]:5.1f},{p10[1]:5.1f},{p10[2]:5.1f})")
        print("  " + "  ".join(row))

    bg_rgb = np.median(f0[: max(8, h // 40), : max(8, w // 40)].reshape(-1, 3), axis=0)
    print(f"  Top-left median RGB: ({bg_rgb[0]:.1f}, {bg_rgb[1]:.1f}, {bg_rgb[2]:.1f})")

    # 2. Temporal difference map & animated bounding box
    diff_range = imgs.max(axis=0).astype(int) - imgs.min(axis=0).astype(int)
    max_diff = diff_range.max(axis=2)
    amp = np.clip(diff_range * 10, 0, 255).astype(np.uint8)
    Image.fromarray(amp).save(args.out_dir / "diff_map_10x.png")

    # Contrast-boosted frame 0 for inspecting faint text/accents
    boost = np.clip((f0.astype(float) - float(bg_rgb.mean()) + 1.0) * 2.7, 0, 255).astype(np.uint8)
    Image.fromarray(boost).save(args.out_dir / "frame0_boosted.png")
    Image.fromarray(f0).save(args.out_dir / "frame0_raw.png")

    ys, xs = np.where(max_diff > args.diff_threshold)
    if len(xs) == 0:
        print("\nNo animated pixels found above threshold.")
        return

    x0, x1, y0, y1 = int(xs.min()), int(xs.max()), int(ys.min()), int(ys.max())
    print(f"\n=== Motion Region (diff > {args.diff_threshold}) ===")
    print(f"  Bounding box: x=[{x0}..{x1}] ({x1 - x0 + 1}px), y=[{y0}..{y1}] ({y1 - y0 + 1}px)")

    # 3. FFT on animated region luminance energy & vertical centroid
    roi = imgs[:, y0 : y1 + 1, x0 : x1 + 1].mean(axis=3)
    ref_mean = roi.mean(axis=0)
    delta = np.abs(roi - ref_mean)
    yy = np.arange(roi.shape[1])[:, None]
    cy_series = (delta * yy).sum(axis=(1, 2)) / (delta.sum(axis=(1, 2)) + 1e-9)
    energy_series = roi.mean(axis=(1, 2))

    print("\n=== Dominant Motion Periods (FFT on vertical motion centroid) ===")
    fft = np.abs(np.fft.rfft(cy_series - cy_series.mean()))
    top_bins = np.argsort(fft)[::-1]
    shown = 0
    for k in top_bins:
        if k == 0:
            continue
        period_frames = n / k
        period_sec = period_frames / fps
        amp_val = fft[k] * 2.0 / n
        print(f"  cycles={k:3d} -> period={period_frames:6.2f} frames ({period_sec:.4f}s), amp={amp_val:.4f}")
        shown += 1
        if shown >= 5:
            break

    # Check exact loop boundary continuity
    mae_ends = float(np.abs(imgs[0].astype(float) - imgs[-1].astype(float)).mean())
    mae_step = float(np.abs(imgs[0].astype(float) - imgs[1].astype(float)).mean()) if n > 1 else 0.0
    print(f"\n=== Loop Continuity ===")
    print(f"  Frame 0 vs Frame 1 MAE   : {mae_step:.4f}")
    print(f"  Frame 0 vs Frame N-1 MAE : {mae_ends:.4f}")
    print(f"\nSaved inspection artifacts to: {args.out_dir.resolve()}")
    print("  - frame0_raw.png")
    print("  - frame0_boosted.png")
    print("  - diff_map_10x.png")


if __name__ == "__main__":
    main()
