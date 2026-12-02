#!/usr/bin/env bash
set -euo pipefail

# Safe, reversible macOS 26/27+ Aerial slot installer.
# Preserves LastETag & SourceURL cache xattrs so WallpaperAerialsExtension
# never overwrites your custom video by re-downloading Apple's stock asset.

AERIAL_DIR="$HOME/Library/Application Support/com.apple.wallpaper/aerials"
STORE_DIR="$HOME/Library/Application Support/com.apple.wallpaper/Store"
BACKUP_DIR="${BACKUP_DIR:-$HOME/.local/share/live-wallpaper-craft/backup}"

usage() {
  cat << 'EOF'
Usage:
  install-aerial.sh --list
  install-aerial.sh --video <path.mov> --slot <UUID> [--thumbnail <214x130.png>]

Options:
  --list               List currently downloaded macOS Aerial slots and their names
  --video <path>       Apple Core Media Aerial-spec .mov (use scripts/encode-aerial.py)
  --slot <UUID>        Target downloaded Aerial UUID to replace (backed up automatically)
  --thumbnail <path>   Optional 214x130 RGBA preview PNG for System Settings -> Wallpaper
EOF
}

list_slots() {
  if [[ ! -d "$AERIAL_DIR/videos" ]]; then
    echo "macOS Aerial directory not found at: $AERIAL_DIR/videos" >&2
    echo "Download any stock Aerial once in System Settings -> Wallpaper first." >&2
    exit 1
  fi
  python3 - "$AERIAL_DIR" << 'PY'
import json, os, sys
aerial = sys.argv[1]
entries_path = os.path.join(aerial, "manifest", "entries.json")
assets = {}
if os.path.exists(entries_path):
    assets = {a["id"]: a for a in json.load(open(entries_path)).get("assets", [])}
vids = sorted(f for f in os.listdir(os.path.join(aerial, "videos")) if f.endswith(".mov"))
print(f"Found {len(vids)} downloaded Aerial slot(s) in {aerial}/videos:")
for fn in vids:
    uid = fn[:-4]
    sz = os.path.getsize(os.path.join(aerial, "videos", fn)) / (1024 * 1024)
    label = assets.get(uid, {}).get("accessibilityLabel", "Unknown")
    print(f"  {uid}  ({sz:6.1f} MB)  {label}")
PY
}

VIDEO=""
SLOT=""
THUMB=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --list) list_slots; exit 0 ;;
    --video) VIDEO="$2"; shift 2 ;;
    --slot) SLOT="$2"; shift 2 ;;
    --thumbnail) THUMB="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage; exit 1 ;;
  esac
done

if [[ -z "$VIDEO" || -z "$SLOT" ]]; then
  usage
  exit 1
fi

TARGET_MOV="$AERIAL_DIR/videos/$SLOT.mov"
TARGET_PNG="$AERIAL_DIR/thumbnails/$SLOT.png"

if [[ ! -f "$VIDEO" ]]; then
  echo "Error: video not found: $VIDEO" >&2
  exit 1
fi
if [[ ! -f "$TARGET_MOV" ]]; then
  echo "Error: Aerial slot not downloaded yet: $TARGET_MOV" >&2
  echo "Run with --list to see downloaded slots." >&2
  exit 1
fi

# 1. APFS-clone backup (idempotent; preserves original Apple files permanently)
mkdir -p "$BACKUP_DIR"
[[ -f "$BACKUP_DIR/$SLOT.mov" ]] || cp -cp "$TARGET_MOV" "$BACKUP_DIR/$SLOT.mov"
[[ ! -f "$TARGET_PNG" || -f "$BACKUP_DIR/$SLOT.png" ]] || cp -cp "$TARGET_PNG" "$BACKUP_DIR/$SLOT.png"
[[ ! -f "$STORE_DIR/Index.plist" || -f "$BACKUP_DIR/Index.plist" ]] || cp -cp "$STORE_DIR/Index.plist" "$BACKUP_DIR/Index.plist"

preserve_xattrs() {
  local src_ref="$1"
  local dst="$2"
  for attr in LastETag SourceURL; do
    local val
    val=$(xattr -px "$attr" "$src_ref" 2>/dev/null || true)
    if [[ -n "$val" ]]; then
      xattr -wx "$attr" "$val" "$dst"
    fi
  done
}

# 2. Install custom .mov + preserve cache xattrs
cp -f "$VIDEO" "$TARGET_MOV"
chmod 600 "$TARGET_MOV"
preserve_xattrs "$BACKUP_DIR/$SLOT.mov" "$TARGET_MOV"

# 3. Install optional thumbnail + preserve cache xattrs
if [[ -n "$THUMB" && -f "$THUMB" && -f "$BACKUP_DIR/$SLOT.png" ]]; then
  cp -f "$THUMB" "$TARGET_PNG"
  chmod 600 "$TARGET_PNG"
  preserve_xattrs "$BACKUP_DIR/$SLOT.png" "$TARGET_PNG"
fi

# 4. Reload macOS WallpaperAgent & verify stability
killall WallpaperAgent WallpaperAerialsExtension 2>/dev/null || true
sleep 5

echo "Installed custom Aerial into slot $SLOT"
ls -lh "$TARGET_MOV"
echo "Backups saved in: $BACKUP_DIR"
echo "Next: select this Aerial in System Settings -> Wallpaper (and enable 'Show as screen saver')."
