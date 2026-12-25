#!/usr/bin/env bash
# 打包並開啟「Glossa 開發沙盒.app」：獨立於正式 App 的通用開發測試沙盒。
#   - 獨立 Bundle ID（local.glossa.sandbox），不與正式 App 共用設定或視窗狀態
#   - 隔離資料夾 ~/Library/Caches/Glossa-Sandbox/dev/，不影響正式資料庫
#   - 內建 3-2 與 3-3 測試文章套件與「假 AI」，不連網、不需要 API 金鑰
#
# 用法：
#   scripts/run-dev-sandbox.sh              # 打包並開啟（預設保留沙盒資料，重複啟動不重複塞文章）
#   scripts/run-dev-sandbox.sh --reset      # 清空沙盒資料後重新初始化並開啟
#   scripts/run-dev-sandbox.sh --latency 0  # 假 AI 不延遲（預設 350 毫秒）
#   scripts/run-dev-sandbox.sh --verbose      # 把每次假 AI 請求記到 /tmp/dev-sandbox.log
#   scripts/run-dev-sandbox.sh --mock-update  # 啟用離線模擬更新模式（完整演練更新小卡與關於頁）
#   scripts/run-dev-sandbox.sh --no-open      # 只打包，不開啟（雙擊 .app 同樣以開發沙盒模式啟動）
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_VERSION="$(bash "$ROOT_DIR/scripts/read-version.sh")"
APP_NAME="Glossa 開發沙盒"
APP_BUNDLE="$ROOT_DIR/.build/DevSandbox/$APP_NAME.app"
BIN_PATH="$ROOT_DIR/.build/debug/ReadingApp"
LOG_PATH="/tmp/dev-sandbox.log"

OPEN_ARGS=()
DO_OPEN=1
SHOULD_INSTALL=false
while [[ $# -gt 0 ]]; do
  case "$1" in
    --reset) OPEN_ARGS+=(--env READING_SANDBOX_RESET=1) ;;
    --keep) ;; # 預設即保留，保留參數相容性
    --latency) OPEN_ARGS+=(--env "READING_SANDBOX_LATENCY_MS=${2:?--latency 需要毫秒數}"); shift ;;
    --verbose) OPEN_ARGS+=(--env READING_SANDBOX_VERBOSE=1 --stderr "$LOG_PATH"); : > "$LOG_PATH" ;;
    --mock-update) OPEN_ARGS+=(--env READING_SANDBOX_MOCK_UPDATE=1) ;;
    --no-open) DO_OPEN=0 ;;
    --install) SHOULD_INSTALL=true ;;
    -h|--help) sed -n '2,14p' "$0"; exit 0 ;;
    *) echo "未知參數：$1" >&2; exit 2 ;;
  esac
  shift
done

cd "$ROOT_DIR"
swift build --product ReadingApp

# 記錄並關掉舊的開發沙盒實例（只動沙盒，不影響正式 App）
WAS_RUNNING=false
if pgrep -f "$APP_NAME.app/Contents/MacOS" >/dev/null 2>&1; then
  WAS_RUNNING=true
  pkill -f "$APP_NAME.app/Contents/MacOS" 2>/dev/null || true
  sleep 0.3
fi

rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources/OnboardingIcons" "$APP_BUNDLE/Contents/Resources/zh-Hant.lproj"
cat > "$APP_BUNDLE/Contents/Resources/zh-Hant.lproj/InfoPlist.strings" <<STRINGS
/* Localized bundle metadata for Traditional Chinese macOS system menus */
"CFBundleDisplayName" = "$APP_NAME";
"CFBundleName" = "$APP_NAME";
STRINGS
cp "$BIN_PATH" "$APP_BUNDLE/Contents/MacOS/ReadingApp"
chmod +x "$APP_BUNDLE/Contents/MacOS/ReadingApp"

bash "$ROOT_DIR/scripts/embed-sparkle.sh" "$APP_BUNDLE"

if [[ -d "$ROOT_DIR/Resources/AppIconSource" ]]; then
  cp "$ROOT_DIR/Resources/AppIconSource/"*.svg "$APP_BUNDLE/Contents/Resources/OnboardingIcons/"
fi

if [[ -f "$ROOT_DIR/data/reference.sqlite" ]]; then
  cp "$ROOT_DIR/data/reference.sqlite" "$APP_BUNDLE/Contents/Resources/reference.sqlite"
elif [[ -f "$ROOT_DIR/data/sample_reference.sqlite" ]]; then
  cp "$ROOT_DIR/data/sample_reference.sqlite" "$APP_BUNDLE/Contents/Resources/sample_reference.sqlite"
fi
[[ -f "$ROOT_DIR/Resources/AppIcon.icns" ]] && cp "$ROOT_DIR/Resources/AppIcon.icns" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"

ICON_NAME_PLIST_ENTRY=""
if [[ -f "$ROOT_DIR/Resources/Assets.car" ]]; then
  cp "$ROOT_DIR/Resources/Assets.car" "$APP_BUNDLE/Contents/Resources/Assets.car"
  ICON_NAME_PLIST_ENTRY="  <key>CFBundleIconName</key><string>AppIcon</string>"
fi

if [[ -d "$ROOT_DIR/.build/debug/ReadingApp_ReadingApp.bundle" ]]; then
  cp -R "$ROOT_DIR/.build/debug/ReadingApp_ReadingApp.bundle" "$APP_BUNDLE/Contents/Resources/ReadingApp_ReadingApp.bundle"
elif [[ -d "$ROOT_DIR/Sources/ReadingApp/Resources/WebRenderer" ]]; then
  cp -R "$ROOT_DIR/Sources/ReadingApp/Resources/WebRenderer" "$APP_BUNDLE/Contents/Resources/WebRenderer"
fi

cat > "$APP_BUNDLE/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key><string>ReadingApp</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
${ICON_NAME_PLIST_ENTRY}
  <key>CFBundleIdentifier</key><string>local.glossa.sandbox</string>
  <key>CFBundleName</key><string>$APP_NAME</string>
  <key>CFBundleDisplayName</key><string>$APP_NAME</string>
  <key>CFBundleDevelopmentRegion</key><string>zh_TW</string>
  <key>CFBundleLocalizations</key>
  <array>
    <string>zh-Hant</string>
  </array>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>${APP_VERSION}</string>
  <key>CFBundleVersion</key><string>${APP_VERSION}</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>LSEnvironment</key>
  <dict>
    <key>READING_APP_SANDBOX</key><string>1</string>
  </dict>
</dict>
</plist>
PLIST

codesign --force --sign - "$APP_BUNDLE/Contents/MacOS/ReadingApp"
codesign --force --sign - "$APP_BUNDLE"

echo "已打包：$APP_BUNDLE"

INSTALL_APP="/Applications/$APP_NAME.app"
if [[ "$SHOULD_INSTALL" == true || -d "$INSTALL_APP" ]]; then
  if [[ -w "/Applications" ]]; then
    rm -rf "$INSTALL_APP"
    cp -R "$APP_BUNDLE" "$INSTALL_APP"
    echo "已同步更新：$INSTALL_APP"
  else
    echo "提示：無法寫入 $INSTALL_APP，請手動執行：rm -rf \"$INSTALL_APP\" && cp -R \"$APP_BUNDLE\" \"$INSTALL_APP\""
  fi
fi

if [[ $DO_OPEN -eq 1 ]]; then
  open -n ${OPEN_ARGS[@]+"${OPEN_ARGS[@]}"} "$APP_BUNDLE"
  echo "已開啟「${APP_NAME}」。"
elif [[ "$WAS_RUNNING" == true ]]; then
  REOPEN_TARGET="$APP_BUNDLE"
  [[ -d "$INSTALL_APP" ]] && REOPEN_TARGET="$INSTALL_APP"
  open -n ${OPEN_ARGS[@]+"${OPEN_ARGS[@]}"} "$REOPEN_TARGET"
  echo "已重新開啟「${APP_NAME}」。"
fi
