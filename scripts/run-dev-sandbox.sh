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
#   scripts/run-dev-sandbox.sh --mock-keychain # 啟用離線模擬鑰匙圈授權模式（體驗更新後引導畫面與退路視窗）
#   scripts/run-dev-sandbox.sh --mock-keychain-corrupt # 模擬本機加密檔換機解不開（體驗「請重設 API」小卡）
#   scripts/run-dev-sandbox.sh --no-open      # 只打包，不開啟（雙擊 .app 同樣以開發沙盒模式啟動）
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT_DIR/scripts/app-bundle-common.sh"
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
    --mock-keychain) OPEN_ARGS+=(--env READING_SANDBOX_MOCK_KEYCHAIN=1) ;;
    --mock-keychain-corrupt) OPEN_ARGS+=(--env READING_SANDBOX_MOCK_KEYCHAIN_CORRUPT=1) ;;
    --no-open) DO_OPEN=0 ;;
    --install) SHOULD_INSTALL=true ;;
    -h|--help) sed -n '2,16p' "$0"; exit 0 ;;
    *) echo "未知參數：$1" >&2; exit 2 ;;
  esac
  shift
done

cd "$ROOT_DIR"
if [[ "${SKIP_SWIFT_BUILD:-0}" != "1" ]]; then
  swift build --product ReadingApp
fi

# 記錄並關掉舊的開發沙盒實例（只動沙盒，不影響正式 App）
stop_running_app_bundle "$APP_NAME.app/Contents/MacOS"

rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources/OnboardingIcons"
write_zh_hant_lproj "$APP_BUNDLE" "$APP_NAME"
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

ZH_HANT_PLIST_FRAGMENT="$(zh_hant_info_plist_fragment)"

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
${ZH_HANT_PLIST_FRAGMENT}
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
install_and_relaunch_app_bundle \
  "$APP_BUNDLE" "$INSTALL_APP" "$APP_NAME" "$SHOULD_INSTALL" "$APP_WAS_RUNNING" "$DO_OPEN" "1" \
  ${OPEN_ARGS[@]+"${OPEN_ARGS[@]}"}
