#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_BUNDLE="$ROOT_DIR/.build/EnglishReadingApp.app"
BIN_PATH="$ROOT_DIR/.build/debug/ReadingApp"

cd "$ROOT_DIR"
swift build --product ReadingApp

rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"
cp "$BIN_PATH" "$APP_BUNDLE/Contents/MacOS/ReadingApp"
chmod +x "$APP_BUNDLE/Contents/MacOS/ReadingApp"

if [[ -f "$ROOT_DIR/data/reference.sqlite" ]]; then
  cp "$ROOT_DIR/data/reference.sqlite" "$APP_BUNDLE/Contents/Resources/reference.sqlite"
elif [[ -f "$ROOT_DIR/data/sample_reference.sqlite" ]]; then
  cp "$ROOT_DIR/data/sample_reference.sqlite" "$APP_BUNDLE/Contents/Resources/sample_reference.sqlite"
fi

if [[ -f "$ROOT_DIR/Resources/AppIcon.icns" ]]; then
  cp "$ROOT_DIR/Resources/AppIcon.icns" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
fi

if [[ -d "$ROOT_DIR/.build/debug/ReadingApp_ReadingApp.bundle" ]]; then
  cp -R "$ROOT_DIR/.build/debug/ReadingApp_ReadingApp.bundle" "$APP_BUNDLE/Contents/Resources/ReadingApp_ReadingApp.bundle"
fi

if [[ -d "$ROOT_DIR/Sources/ReadingApp/Resources/WebRenderer" ]]; then
  cp -R "$ROOT_DIR/Sources/ReadingApp/Resources/WebRenderer" "$APP_BUNDLE/Contents/Resources/WebRenderer"
fi

cat > "$APP_BUNDLE/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key><string>ReadingApp</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleIdentifier</key><string>local.englishreading.app</string>
  <key>CFBundleName</key><string>英文閱讀</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0.0</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>NSHighResolutionCapable</key><string>true</string>
</dict>
</plist>
PLIST

echo "Built macOS app bundle at: $APP_BUNDLE"
