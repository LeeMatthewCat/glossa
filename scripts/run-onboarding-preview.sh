#!/usr/bin/env bash
# 打包並開啟獨立的「Glossa 導覽預覽.app」（Phase 4-1 ＋ 4-2 ＋ 4-3 獨立展示 App）：
#   - 獨立 Bundle ID（local.glossa.onboarding-preview），不與正式 App 或開發沙盒共用設定
#   - 每次啟動建立獨立暫存沙盒資料庫與純記憶體金鑰儲存，不讀寫正式 SQLite 資料庫與系統鑰匙圈
#   - 內建單一來源平面分層向量圖標（Resources/AppIconSource/*.svg），支援離線語音試聽
#
# 用法：
#   scripts/run-onboarding-preview.sh            # 打包並直接開啟「Glossa 導覽預覽.app」
#   scripts/run-onboarding-preview.sh --no-open  # 只打包，不開啟（之後雙擊 .app 即可啟動）
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="Glossa 導覽預覽"
APP_BUNDLE="$ROOT_DIR/.build/OnboardingPreview/$APP_NAME.app"
BIN_PATH="$ROOT_DIR/.build/debug/ReadingApp"

DO_OPEN=1
while [[ $# -gt 0 ]]; do
  case "$1" in
    --no-open) DO_OPEN=0 ;;
    -h|--help) sed -n '2,10p' "$0"; exit 0 ;;
    *) echo "未知參數：$1" >&2; exit 2 ;;
  esac
  shift
done

cd "$ROOT_DIR"
swift build --product ReadingApp

# 關掉舊的導覽預覽實例（只動導覽預覽，不影響正式 App 或開發沙盒）
pkill -f "$APP_NAME.app/Contents/MacOS" 2>/dev/null || true

rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources/OnboardingIcons"
cp "$BIN_PATH" "$APP_BUNDLE/Contents/MacOS/ReadingApp"
chmod +x "$APP_BUNDLE/Contents/MacOS/ReadingApp"

# 打包平面分層向量圖標來源（開場動畫 1~4 拍原生渲染用）
if [[ -d "$ROOT_DIR/Resources/AppIconSource" ]]; then
  cp "$ROOT_DIR/Resources/AppIconSource/"*.svg "$APP_BUNDLE/Contents/Resources/OnboardingIcons/"
fi

# 打包 Finder / Dock 圖標（macOS 15 平面 icns + macOS 26+ Assets.car）
[[ -f "$ROOT_DIR/Resources/AppIcon.icns" ]] && cp "$ROOT_DIR/Resources/AppIcon.icns" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"

ICON_NAME_PLIST_ENTRY=""
if [[ -f "$ROOT_DIR/Resources/Assets.car" ]]; then
  cp "$ROOT_DIR/Resources/Assets.car" "$APP_BUNDLE/Contents/Resources/Assets.car"
  ICON_NAME_PLIST_ENTRY="  <key>CFBundleIconName</key><string>AppIcon</string>"
fi

cat > "$APP_BUNDLE/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key><string>ReadingApp</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
${ICON_NAME_PLIST_ENTRY}
  <key>CFBundleIdentifier</key><string>local.glossa.onboarding-preview</string>
  <key>CFBundleName</key><string>$APP_NAME</string>
  <key>CFBundleDisplayName</key><string>$APP_NAME</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0.0-onboarding-4-3</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>LSEnvironment</key>
  <dict>
    <key>GLOSSA_ONBOARDING_PREVIEW</key><string>1</string>
  </dict>
</dict>
</plist>
PLIST

codesign --force --sign - "$APP_BUNDLE" >/dev/null 2>&1 || true

echo "已打包：$APP_BUNDLE"
if [[ $DO_OPEN -eq 1 ]]; then
  open -n "$APP_BUNDLE"
  echo "已開啟「${APP_NAME}」。"
fi
