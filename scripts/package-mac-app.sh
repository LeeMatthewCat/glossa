#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_VERSION="$(bash "$ROOT_DIR/scripts/read-version.sh")"
APP_BUNDLE="$ROOT_DIR/.build/Glossa.app"
BIN_PATH="$ROOT_DIR/.build/debug/ReadingApp"

cd "$ROOT_DIR"
swift build --product ReadingApp

rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources/OnboardingIcons" "$APP_BUNDLE/Contents/Resources/zh-Hant.lproj"
cat > "$APP_BUNDLE/Contents/Resources/zh-Hant.lproj/InfoPlist.strings" <<'STRINGS'
/* Localized bundle metadata for Traditional Chinese macOS system menus */
"CFBundleDisplayName" = "Glossa";
"CFBundleName" = "Glossa";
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

# 雙軌圖標並存說明（刻意同時保留，請勿誤刪任一方）：
# 1. Resources/AppIcon.icns + CFBundleIconFile：供 macOS 15 及舊版 Finder 視圖顯示乾淨平面風格圖標。
# 2. Resources/Assets.car + CFBundleIconName：由 Resources/AppIcon.icon 經 Xcode 26 actool 編譯，
#    供 macOS 26+ 顯示原生 Liquid Glass 分層外觀（支援 Default / Dark / Clear / Tinted 著色模式）。
# 若尚未在本機編譯 Assets.car，仍可優雅降級僅打包 AppIcon.icns，不中斷開發建置。
if [[ -f "$ROOT_DIR/Resources/AppIcon.icns" ]]; then
  cp "$ROOT_DIR/Resources/AppIcon.icns" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
fi

ICON_NAME_PLIST_ENTRY=""
if [[ -f "$ROOT_DIR/Resources/Assets.car" ]]; then
  cp "$ROOT_DIR/Resources/Assets.car" "$APP_BUNDLE/Contents/Resources/Assets.car"
  ICON_NAME_PLIST_ENTRY="  <key>CFBundleIconName</key><string>AppIcon</string>"
else
  echo "提示：尚未偵測到 Resources/Assets.car（macOS 26+ 液態玻璃圖標），本次打包僅包含 macOS 15 平面 AppIcon.icns。"
  echo "      若要啟用 macOS 26+ 分層著色外觀，請在終端機執行：bash scripts/compile-app-icon-car.sh"
fi

if [[ -d "$ROOT_DIR/.build/debug/ReadingApp_ReadingApp.bundle" ]]; then
  cp -R "$ROOT_DIR/.build/debug/ReadingApp_ReadingApp.bundle" "$APP_BUNDLE/Contents/Resources/ReadingApp_ReadingApp.bundle"
elif [[ -d "$ROOT_DIR/Sources/ReadingApp/Resources/WebRenderer" ]]; then
  cp -R "$ROOT_DIR/Sources/ReadingApp/Resources/WebRenderer" "$APP_BUNDLE/Contents/Resources/WebRenderer"
fi

SU_FEED_URL="${GLOSSA_SU_FEED_URL:-https://raw.githubusercontent.com/LeeMatthewCat/glossa/main/appcast.xml}"
SPARKLE_PUBLIC_ED_KEY="${GLOSSA_SPARKLE_PUBLIC_ED_KEY:-}"
if [[ -z "$SPARKLE_PUBLIC_ED_KEY" && -f "$ROOT_DIR/Resources/SparklePublicEDKey.txt" ]]; then
  SPARKLE_PUBLIC_ED_KEY="$(tr -d '[:space:]' < "$ROOT_DIR/Resources/SparklePublicEDKey.txt")"
fi

cat > "$APP_BUNDLE/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key><string>ReadingApp</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
${ICON_NAME_PLIST_ENTRY}
  <key>CFBundleIdentifier</key><string>local.glossa.app</string>
  <key>CFBundleName</key><string>Glossa</string>
  <key>CFBundleDisplayName</key><string>Glossa</string>
  <key>CFBundleDevelopmentRegion</key><string>zh_TW</string>
  <key>CFBundleLocalizations</key>
  <array>
    <string>zh-Hant</string>
  </array>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>${APP_VERSION}</string>
  <key>CFBundleVersion</key><string>${APP_VERSION}</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>NSHighResolutionCapable</key><string>true</string>
  <key>SUFeedURL</key><string>${SU_FEED_URL}</string>
  <key>SUPublicEDKey</key><string>${SPARKLE_PUBLIC_ED_KEY}</string>
  <key>SUEnableAutomaticChecks</key><false/>
  <key>SUAutomaticallyUpdate</key><false/>
</dict>
</plist>
PLIST

# install_name_tool 修改 rpath 後須重簽主執行檔與 App Bundle，避免 Apple Silicon 啟動 SIGKILL
codesign --force --sign - "$APP_BUNDLE/Contents/MacOS/ReadingApp"
codesign --force --sign - "$APP_BUNDLE"

echo "Built macOS app bundle at: $APP_BUNDLE"

INSTALL_APP="/Applications/Glossa.app"
SHOULD_INSTALL=false
for arg in "$@"; do
  if [[ "$arg" == "--install" ]]; then
    SHOULD_INSTALL=true
  fi
done

if [[ "$SHOULD_INSTALL" == true || -d "$INSTALL_APP" ]]; then
  if [[ -w "/Applications" ]]; then
    WAS_RUNNING=false
    if pgrep -f "/Glossa.app/Contents/MacOS" >/dev/null 2>&1; then
      WAS_RUNNING=true
      pkill -f "/Glossa.app/Contents/MacOS" 2>/dev/null || true
      sleep 0.3
    fi
    rm -rf "$INSTALL_APP"
    cp -R "$APP_BUNDLE" "$INSTALL_APP"
    echo "Updated installed app bundle at: $INSTALL_APP"
    if [[ "$WAS_RUNNING" == true ]]; then
      open "$INSTALL_APP"
      echo "Reopened Glossa.app"
    fi
  else
    echo "提示：無法寫入 $INSTALL_APP，請手動執行：rm -rf \"$INSTALL_APP\" && cp -R \"$APP_BUNDLE\" \"$INSTALL_APP\""
  fi
fi
