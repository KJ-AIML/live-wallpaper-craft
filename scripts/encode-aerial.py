#!/usr/bin/env python3
# /// script
# requires-python = ">=3.11"
# dependencies = ["pillow", "pyobjc-framework-AVFoundation", "pyobjc-framework-CoreMedia"]
# ///
"""
Package any seamless 4K loop video into an Apple Core Media Aerial-compliant .mov.

Enforces every requirement of macOS Sonoma/Sequoia/Tahoe WallpaperAerialsExtension:
  - 3840x2160 16:9 (center-cropped cleanly with zero stretching)
  - 10-bit HEVC Main 10 (yuv420p10le, hvc1, BT.709 limited range)
  - bframes=0 (eliminates edit-list source.start offset that blanks Desktop view)
  - Closed-GOP raw HEVC bitstream repetition to >= min-duration (default 252s)
  - Native Apple AVAssetExportSession passthrough remux (Core Media Video + tapt)
  - Matching 214x130 RGBA preview thumbnail for System Settings -> Wallpaper
"""

from __future__ import annotations

import argparse
import json
import math
import subprocess
import sys
import tempfile
import time
from pathlib import Path

import AVFoundation
import CoreMedia
import Foundation
from PIL import Image


def probe_stream(path: Path) -> tuple[int, int, float, float]:
    raw = subprocess.check_output(
        ["ffprobe", "-v", "quiet", "-print_format", "json", "-show_format", "-show_streams", str(path)]
    ).decode()
    data = json.loads(raw)
    v = next(s for s in data["streams"] if s["codec_type"] == "video")
    num, den = (v.get("r_frame_rate", "60/1").split("/") + ["1"])[:2]
    fps = float(num) / float(den)
    dur = float(v.get("duration") or data["format"]["duration"])
    return int(v["width"]), int(v["height"]), fps, dur


def main() -> None:
    parser = argparse.ArgumentParser(description="Encode Apple Core Media Aerial-spec 4K 10-bit HEVC .mov")
    parser.add_argument("input", type=Path, help="Input seamless loop video (.mov/.mp4)")
    parser.add_argument("-o", "--output", type=Path, required=True, help="Output Aerial .mov path")
    parser.add_argument("--fps", type=int, default=240, help="Target FPS (default: 240 to match Apple Aerial slots)")
    parser.add_argument("--min-duration", type=float, default=250.0, help="Minimum duration in seconds (default: 250)")
    parser.add_argument("--crf", type=int, default=16, help="libx265 CRF quality (default: 16)")
    parser.add_argument("--thumbnail", type=Path, default=None, help="Optional 214x130 RGBA thumbnail output PNG")
    args = parser.parse_args()

    if not args.input.exists():
        print(f"Error: input not found: {args.input}", file=sys.stderr)
        sys.exit(1)

    t0 = time.perf_counter()
    in_w, in_h, in_fps, in_dur = probe_stream(args.input)
    target_w, target_h = 3840, 2160
    repeats = max(1, int(math.ceil(args.min_duration / in_dur)))
    gop = max(1, int(round(in_dur * args.fps)))

    print(f"Input  : {in_w}x{in_h} @ {in_fps:.2f}fps, {in_dur:.3f}s")
    print(f"Target : {target_w}x{target_h} @ {args.fps}fps, 10-bit HEVC Main 10, {repeats}x repeats (~{repeats*in_dur:.2f}s)")

    args.output.parent.mkdir(parents=True, exist_ok=True)

    with tempfile.TemporaryDirectory() as tmpdir:
        tmp = Path(tmpdir)
        raw_one = tmp / "one_chunk.hevc"
        raw_full = tmp / "full.hevc"
        pre_mov = tmp / "pre_coremedia.mov"
        frame0_png = tmp / "frame0.png"

        # 1. Scale/center-crop to 3840x2160 and encode 1 clean closed-GOP bframes=0 10-bit HEVC bitstream
        vf = (
            f"fps={args.fps},"
            f"scale={target_w}:{target_h}:force_original_aspect_ratio=increase:flags=lanczos,"
            f"crop={target_w}:{target_h},"
            f"scale=out_color_matrix=bt709:out_range=tv"
        )
        print("1/4 Encoding 10-bit HEVC closed-GOP chunk (bframes=0)...")
        subprocess.run(
            [
                "ffmpeg", "-y", "-i", str(args.input),
                "-an", "-sn", "-dn",
                "-vf", vf,
                "-pix_fmt", "yuv420p10le",
                "-c:v", "libx265",
                "-preset", "fast",
                "-crf", str(args.crf),
                "-profile:v", "main10",
                "-x265-params",
                f"bframes=0:keyint={gop}:min-keyint={gop}:scenecut=0:open-gop=0:repeat-headers=1:"
                "colorprim=bt709:transfer=bt709:colormatrix=bt709:range=limited:log-level=error",
                "-f", "hevc",
                str(raw_one),
            ],
            check=True,
            stderr=subprocess.PIPE,
        )

        # Optional 214x130 preview thumbnail
        if args.thumbnail is not None:
            subprocess.run(
                [
                    "ffmpeg", "-y", "-i", str(args.input),
                    "-frames:v", "1",
                    "-vf", f"scale={target_w}:{target_h}:force_original_aspect_ratio=increase,crop={target_w}:{target_h}",
                    str(frame0_png),
                ],
                check=True,
                stderr=subprocess.DEVNULL,
            )
            im = Image.open(frame0_png)
            tw = int(round(target_h * (214.0 / 130.0)))
            cx = (target_w - tw) // 2
            thumb = im.crop((cx, 0, cx + tw, target_h)).resize((214, 130), Image.Resampling.LANCZOS).convert("RGBA")
            args.thumbnail.parent.mkdir(parents=True, exist_ok=True)
            thumb.save(args.thumbnail)
            print(f"    Saved thumbnail -> {args.thumbnail}")

        # 2. Repeat elementary HEVC bitstream losslessly
        print(f"2/4 Assembling {repeats} seamless repeats...")
        chunk_bytes = raw_one.read_bytes()
        with open(raw_full, "wb") as f:
            for _ in range(repeats):
                f.write(chunk_bytes)

        # 3. Mux raw HEVC into temporary .mov
        print("3/4 Muxing elementary HEVC stream...")
        subprocess.run(
            [
                "ffmpeg", "-y",
                "-r", str(args.fps),
                "-i", str(raw_full),
                "-c:v", "copy",
                "-tag:v", "hvc1",
                "-video_track_timescale", str(args.fps * 1000),
                "-color_primaries", "bt709", "-color_trc", "bt709", "-colorspace", "bt709", "-color_range", "tv",
                str(pre_mov),
            ],
            check=True,
            stderr=subprocess.PIPE,
        )

        # 4. Passthrough remux via Apple Core Media AVAssetExportSession
        print("4/4 Remuxing through Apple AVAssetExportSession (Core Media Video)...")
        args.output.unlink(missing_ok=True)
        in_url = Foundation.NSURL.fileURLWithPath_(str(pre_mov))
        out_url = Foundation.NSURL.fileURLWithPath_(str(args.output))
        asset = AVFoundation.AVURLAsset.URLAssetWithURL_options_(in_url, None)
        exporter = AVFoundation.AVAssetExportSession.exportSessionWithAsset_presetName_(
            asset, AVFoundation.AVAssetExportPresetPassthrough
        )
        exporter.setOutputURL_(out_url)
        exporter.setOutputFileType_(AVFoundation.AVFileTypeQuickTimeMovie)
        exporter.setShouldOptimizeForNetworkUse_(True)

        done = [False]
        exporter.exportAsynchronouslyWithCompletionHandler_(lambda: done.__setitem__(0, True))
        while not done[0]:
            Foundation.NSRunLoop.currentRunLoop().runUntilDate_(Foundation.NSDate.dateWithTimeIntervalSinceNow_(0.05))

        if exporter.status() != 3:
            print(f"Error: AVAssetExportSession failed (status={exporter.status()}): {exporter.error()}", file=sys.stderr)
            sys.exit(1)

    final_asset = AVFoundation.AVURLAsset.URLAssetWithURL_options_(
        Foundation.NSURL.fileURLWithPath_(str(args.output)), None
    )
    tr = final_asset.tracks()[0]
    dur = CoreMedia.CMTimeGetSeconds(final_asset.duration())
    segs = [
        (
            CoreMedia.CMTimeGetSeconds(s.timeMapping().source.start),
            CoreMedia.CMTimeGetSeconds(s.timeMapping().source.duration),
        )
        for s in tr.segments()
    ]
    size_mb = args.output.stat().st_size / (1024 * 1024)
    print(
        f"\nDone in {time.perf_counter()-t0:.2f}s -> {args.output} ({size_mb:.2f} MB)\n"
        f"  AVFoundation: playable={final_asset.isPlayable()}, {int(tr.naturalSize().width)}x{int(tr.naturalSize().height)} "
        f"@ {tr.nominalFrameRate():.1f}fps, duration={dur:.2f}s, segments={segs}"
    )


if __name__ == "__main__":
    main()
