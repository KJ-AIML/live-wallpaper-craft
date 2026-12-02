#!/usr/bin/env bash
set -euo pipefail

# Restore an Apple stock macOS Aerial slot from backup created by install-aerial.sh.

AERIAL_DIR="$HOME/Library/Application Support/com.apple.wallpaper/aerials"
STORE_DIR="$HOME/Library/Application Support/com.apple.wallpaper/Store"
BACKUP_DIR="${BACKUP_DIR:-$HOME/.local/share/live-wallpaper-craft/backup}"

if [[ $# -lt 1 ]]; then
  echo "Usage: restore-aerial.sh <UUID> [--with-index]" >&2
  if [[ -d "$BACKUP_DIR" ]]; then
    echo "Available backups in $BACKUP_DIR:" >&2
    ls -1 "$BACKUP_DIR"/*.mov 2>/dev/null | xargs -I{} basename {} .mov >&2 || true
  fi
  exit 1
fi

SLOT="$1"
WITH_INDEX="${2:-}"

if [[ ! -f "$BACKUP_DIR/$SLOT.mov" ]]; then
  echo "Error: backup not found at $BACKUP_DIR/$SLOT.mov" >&2
  exit 1
fi

cp -fp "$BACKUP_DIR/$SLOT.mov" "$AERIAL_DIR/videos/$SLOT.mov"
if [[ -f "$BACKUP_DIR/$SLOT.png" ]]; then
  cp -fp "$BACKUP_DIR/$SLOT.png" "$AERIAL_DIR/thumbnails/$SLOT.png"
fi
if [[ "$WITH_INDEX" == "--with-index" && -f "$BACKUP_DIR/Index.plist" ]]; then
  cp -fp "$BACKUP_DIR/Index.plist" "$STORE_DIR/Index.plist"
fi

killall WallpaperAgent WallpaperAerialsExtension 2>/dev/null || true
echo "Restored original Apple Aerial ($SLOT) and reloaded WallpaperAgent."
