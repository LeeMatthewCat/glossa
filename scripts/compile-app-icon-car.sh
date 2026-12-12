#!/usr/bin/env bash
set -euo pipefail

# 使用本機 Xcode 26+ 內建的 actool，將 Resources/AppIcon.icon 編譯為 macOS 26+ 專用的 Resources/Assets.car。
# 注意：本腳本只更新 Assets.car，不覆蓋由 scripts/sync-app-icons.swift 產出的 macOS 15 平面 Resources/AppIcon.icns，
# 確保 macOS 26+ 使用原生 Liquid Glass 分層外觀，macOS 15 維持乾淨平面風格。

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
ICON_BUNDLE="$ROOT_DIR/Resources/AppIcon.icon"
TMP_OUT="$(mktemp -d)"
trap 'rm -rf "$TMP_OUT"' EXIT

if [[ ! -d "$ICON_BUNDLE" ]]; then
  echo "找不到 $ICON_BUNDLE，請先執行：swift scripts/sync-app-icons.swift" >&2
  exit 1
fi

# 優先使用目前 xcode-select；若仍指在 CommandLineTools 則自動嘗試 /Applications/Xcode.app
if ! xcrun --find actool >/dev/null 2>&1; then
  if [[ -d "/Applications/Xcode.app/Contents/Developer" ]]; then
    export DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer"
  fi
fi

if ! xcrun --find actool >/dev/null 2>&1; then
  echo "找不到 Xcode 內建的 actool。" >&2
  echo "請確認已安裝 Xcode 26.2，並執行：" >&2
  echo "  sudo xcode-select -s /Applications/Xcode.app/Contents/Developer" >&2
  echo "或以 DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer bash scripts/compile-app-icon-car.sh 執行。" >&2
  exit 1
fi

xcrun actool "$ICON_BUNDLE" \
  --compile "$TMP_OUT" \
  --output-format human-readable-text \
  --notices --warnings --errors \
  --output-partial-info-plist "$TMP_OUT/partial-info.plist" \
  --app-icon AppIcon \
  --include-all-app-icons \
  --enable-on-demand-resources NO \
  --development-region en \
  --target-device mac \
  --minimum-deployment-target 15.0 \
  --platform macosx

if [[ ! -f "$TMP_OUT/Assets.car" ]]; then
  echo "actool 未產出 Assets.car，請檢查上方輸出訊息。" >&2
  exit 1
fi

cp "$TMP_OUT/Assets.car" "$ROOT_DIR/Resources/Assets.car"
echo "已成功編譯 macOS 26+ 液態玻璃資源目錄：$ROOT_DIR/Resources/Assets.car"
echo "接著執行 bash scripts/package-mac-app.sh 即可同時打包 macOS 26+ 與 macOS 15 雙軌圖標。"
