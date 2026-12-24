#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_BUNDLE="${1:?需要提供 .app 路徑}"
BINARY_PATH="$APP_BUNDLE/Contents/MacOS/ReadingApp"

SPARKLE_FRAMEWORK=""
for candidate in \
  "$ROOT_DIR/.build/debug/Sparkle.framework" \
  "$ROOT_DIR/.build/artifacts/sparkle/Sparkle/Sparkle.xcframework/macos-arm64_x86_64/Sparkle.framework"; do
  if [[ -d "$candidate" ]]; then
    SPARKLE_FRAMEWORK="$candidate"
    break
  fi
done

if [[ -z "$SPARKLE_FRAMEWORK" ]]; then
  echo "錯誤：找不到 Sparkle.framework，請先執行 swift package resolve / swift build" >&2
  exit 1
fi

mkdir -p "$APP_BUNDLE/Contents/Frameworks"
rm -rf "$APP_BUNDLE/Contents/Frameworks/Sparkle.framework"
cp -R "$SPARKLE_FRAMEWORK" "$APP_BUNDLE/Contents/Frameworks/Sparkle.framework"
install_name_tool -add_rpath "@executable_path/../Frameworks" "$BINARY_PATH" 2>/dev/null || true
cp "$ROOT_DIR/VERSION" "$APP_BUNDLE/Contents/Resources/VERSION"
