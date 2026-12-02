#!/usr/bin/env bash
set -euo pipefail

# Compile, package, ad-hoc codesign, and optionally install & launch a native
# Apple Silicon Swift menu-bar live wallpaper app for any 4K .mov or .mp4 video.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
SWIFT_SRC="$REPO_DIR/templates/LiveWallpaperApp.swift"

VIDEO=""
APP_NAME="LiveWallpaper"
BUNDLE_ID="com.livewallpapercraft.desktop"
OUT_DIR="./dist"
INSTALL_APPS=0
LAUNCH=0

usage() {
  cat << 'EOF'
Usage:
  build-desktop-app.sh --video <path.mov|mp4> [options]

Options:
  --video <path>       4K .mov or .mp4 file to bundle inside the app (required)
  --name <AppName>     App bundle name without spaces (default: LiveWallpaper)
  --bundle-id <id>     CFBundleIdentifier (default: com.livewallpapercraft.desktop)
  --out-dir <dir>      Output folder for <AppName>.app (default: ./dist)
  --install            Copy built .app into /Applications/
  --launch             Launch the built .app immediately after signing
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --video) VIDEO="$2"; shift 2 ;;
    --name) APP_NAME="$2"; shift 2 ;;
    --bundle-id) BUNDLE_ID="$2"; shift 2 ;;
    --out-dir) OUT_DIR="$2"; shift 2 ;;
    --install) INSTALL_APPS=1; shift ;;
    --launch) LAUNCH=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage; exit 1 ;;
  esac
done

if [[ -z "$VIDEO" ]]; then
  usage
  exit 1
fi
if [[ ! -f "$VIDEO" ]]; then
  echo "Error: video file not found: $VIDEO" >&2
  exit 1
fi

EXT="${VIDEO##*.}"
if [[ "$EXT" != "mov" && "$EXT" != "mp4" ]]; then
  echo "Error: video must be .mov or .mp4 (got .$EXT)" >&2
  exit 1
fi

mkdir -p "$OUT_DIR"
APP_BUNDLE="$OUT_DIR/${APP_NAME}.app"
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"

echo "Compiling $APP_NAME (Swift native arm64)..."
swiftc -O -swift-version 5 \
  -framework AppKit \
  -framework AVFoundation \
  -framework CoreGraphics \
  -framework Foundation \
  -framework UniformTypeIdentifiers \
  "$SWIFT_SRC" \
  -o "$APP_BUNDLE/Contents/MacOS/$APP_NAME"

cp -f "$VIDEO" "$APP_BUNDLE/Contents/Resources/wallpaper.$EXT"

cat > "$APP_BUNDLE/Contents/Info.plist" << PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleExecutable</key>
  <string>${APP_NAME}</string>
  <key>CFBundleIdentifier</key>
  <string>${BUNDLE_ID}</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>${APP_NAME}</string>
  <key>CFBundleDisplayName</key>
  <string>${APP_NAME}</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>1.0</string>
  <key>CFBundleVersion</key>
  <string>1</string>
  <key>LSMinimumSystemVersion</key>
  <string>14.0</string>
  <key>LSUIElement</key>
  <true/>
  <key>NSHighResolutionCapable</key>
  <true/>
</dict>
</plist>
PLIST

# Strip quarantine/provenance detritus before signing
xattr -cr "$APP_BUNDLE"
codesign --force --deep --sign - "$APP_BUNDLE"
codesign --verify --verbose "$APP_BUNDLE"

FINAL_APP="$APP_BUNDLE"
if [[ "$INSTALL_APPS" -eq 1 ]]; then
  pkill -x "$APP_NAME" 2>/dev/null || true
  rm -rf "/Applications/${APP_NAME}.app"
  cp -R "$APP_BUNDLE" "/Applications/${APP_NAME}.app"
  xattr -cr "/Applications/${APP_NAME}.app"
  codesign --force --deep --sign - "/Applications/${APP_NAME}.app"
  FINAL_APP="/Applications/${APP_NAME}.app"
  echo "Installed -> $FINAL_APP"
fi

echo "Built -> $FINAL_APP"

if [[ "$LAUNCH" -eq 1 ]]; then
  pkill -x "$APP_NAME" 2>/dev/null || true
  open "$FINAL_APP"
  echo "Launched $FINAL_APP (look for the wave-monitor icon in your Menu Bar)."
fi
