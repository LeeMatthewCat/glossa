#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_VERSION="$(bash "$ROOT_DIR/scripts/read-version.sh")"

APP_PATH="$ROOT_DIR/.build/Glossa.app"
OUTPUT_DMG="$ROOT_DIR/.build/Glossa-${APP_VERSION}.dmg"
VOLUME_NAME="Glossa"
BACKGROUND_ONLY=""
SKIP_APP_BUILD=false

# Finder window geometry matching ADR-0015 & .scratch/phase7-3-dmg-installer/dmg-installer-option-a.elyx
# Total window: 580 x 386 pt (macOS 26.2 titled titlebar = 32 pt -> exact 580 x 354 pt content canvas)
WIN_LEFT=160
WIN_TOP=140
WIN_WIDTH=580
WIN_HEIGHT=386
WIN_RIGHT=$((WIN_LEFT + WIN_WIDTH))
WIN_BOTTOM=$((WIN_TOP + WIN_HEIGHT))
ICON_SIZE=96
TEXT_SIZE=12
APP_ICON_X=129
APP_ICON_Y=254
APPS_ICON_X=451
APPS_ICON_Y=254

usage() {
  cat <<EOF
Usage: $(basename "$0") [options]

Non-interactively renders the Glossa HiDPI DMG background and packages a
compressed read-only macOS .dmg installer (UDZO) matching ADR-0015.

Options:
  --app <path>              Path to .app bundle (default: .build/Glossa.app)
  --output <path>           Output .dmg path (default: .build/Glossa-<VERSION>.dmg)
  --volume-name <name>      Mounted DMG volume name (default: Glossa)
  --background-only <path>  Render only the DMG background (.tiff or .png) and exit
  --skip-app-build          Fail if --app is missing instead of running package-mac-app.sh
  -h, --help                Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --app)
      [[ $# -ge 2 ]] || { echo "錯誤：--app 需要指定路徑" >&2; exit 1; }
      APP_PATH="$2"
      shift 2
      ;;
    --output)
      [[ $# -ge 2 ]] || { echo "錯誤：--output 需要指定路徑" >&2; exit 1; }
      OUTPUT_DMG="$2"
      shift 2
      ;;
    --volume-name)
      [[ $# -ge 2 ]] || { echo "錯誤：--volume-name 需要指定名稱" >&2; exit 1; }
      VOLUME_NAME="$2"
      shift 2
      ;;
    --background-only)
      [[ $# -ge 2 ]] || { echo "錯誤：--background-only 需要指定輸出路徑" >&2; exit 1; }
      BACKGROUND_ONLY="$2"
      shift 2
      ;;
    --skip-app-build)
      SKIP_APP_BUILD=true
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "錯誤：未知參數：$1" >&2
      usage >&2
      exit 1
      ;;
  esac
done

RENDERER_SCRIPT="$ROOT_DIR/scripts/render-dmg-background.swift"
if [[ ! -f "$RENDERER_SCRIPT" ]]; then
  echo "錯誤：找不到背景繪製腳本：$RENDERER_SCRIPT" >&2
  exit 1
fi

# Fast path: render only the background image and exit.
if [[ -n "$BACKGROUND_ONLY" ]]; then
  case "$BACKGROUND_ONLY" in
    *.png|*.PNG)
      swift "$RENDERER_SCRIPT" --png-2x "$BACKGROUND_ONLY"
      ;;
    *.tiff|*.tif|*.TIFF|*.TIF)
      swift "$RENDERER_SCRIPT" --tiff "$BACKGROUND_ONLY"
      ;;
    *)
      echo "錯誤：--background-only 輸出檔名須為 .png 或 .tiff：$BACKGROUND_ONLY" >&2
      exit 1
      ;;
  esac
  echo "Rendered DMG background: $BACKGROUND_ONLY"
  exit 0
fi

# Verify required macOS packaging tools.
for tool in hdiutil osascript swift tiffutil SetFile GetFileInfo ditto plutil python3; do
  if ! command -v "$tool" >/dev/null 2>&1; then
    echo "錯誤：缺少必要系統工具：$tool" >&2
    exit 1
  fi
done

# Build .app automatically if using default path and --skip-app-build is not set.
if [[ ! -d "$APP_PATH" ]]; then
  if [[ "$SKIP_APP_BUILD" == false && "$APP_PATH" == "$ROOT_DIR/.build/Glossa.app" ]]; then
    echo "未偵測到 ${APP_PATH}，先執行 scripts/package-mac-app.sh 建置 App..."
    bash "$ROOT_DIR/scripts/package-mac-app.sh"
  else
    echo "錯誤：找不到 App bundle：$APP_PATH" >&2
    exit 1
  fi
fi

if [[ ! -f "$APP_PATH/Contents/Info.plist" ]]; then
  echo "錯誤：無效的 App bundle（缺少 Contents/Info.plist）：$APP_PATH" >&2
  exit 1
fi

VOLUME_ICON_SRC="$ROOT_DIR/Resources/AppIcon.icns"
if [[ ! -f "$VOLUME_ICON_SRC" ]]; then
  VOLUME_ICON_SRC="$APP_PATH/Contents/Resources/AppIcon.icns"
fi
if [[ ! -f "$VOLUME_ICON_SRC" ]]; then
  echo "錯誤：找不到磁碟映像圖示 AppIcon.icns" >&2
  exit 1
fi

APP_NAME="$(basename "$APP_PATH")"
WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/glossa-dmg.XXXXXX")"
ATTACHED_DEV=""
VERIFY_DEV=""

detach_device() {
  local target="$1"
  [[ -n "$target" ]] || return 0
  local attempt
  for attempt in 1 2 3 4 5; do
    if hdiutil detach "$target" >/dev/null 2>&1; then
      return 0
    fi
    sleep 1
  done
  hdiutil detach "$target" -force >/dev/null 2>&1 || true
}

cleanup() {
  if [[ -n "$VERIFY_DEV" ]]; then
    detach_device "$VERIFY_DEV"
    VERIFY_DEV=""
  fi
  if [[ -n "$ATTACHED_DEV" ]]; then
    detach_device "$ATTACHED_DEV"
    ATTACHED_DEV=""
  fi
  if [[ -n "$WORK_DIR" && -d "$WORK_DIR" ]]; then
    rm -rf "$WORK_DIR"
  fi
}
trap cleanup EXIT

# 1. Render HiDPI multi-rep TIFF background (1x 580x354 @ 72dpi + 2x 1160x708 @ 144dpi).
BG_TIFF="$WORK_DIR/background.tiff"
echo "[1/6] 繪製 2x Retina 安裝視窗背景..."
swift "$RENDERER_SCRIPT" --tiff "$BG_TIFF"

# 2. Prepare staging directory with ONLY <App>.app, Applications symlink, and hidden background.
# Note: .VolumeIcon.icns is copied after mounting the read-write DMG because hdiutil create -srcfolder
# strips root-level .VolumeIcon.icns on macOS.
STAGING_DIR="$WORK_DIR/stage"
mkdir -p "$STAGING_DIR/.background"
echo "[2/6] 準備封裝暫存目錄（$APP_NAME + Applications）..."
ditto "$APP_PATH" "$STAGING_DIR/$APP_NAME"
ln -s /Applications "$STAGING_DIR/Applications"
cp "$BG_TIFF" "$STAGING_DIR/.background/background.tiff"

# 3. Ensure /Volumes/<VOLUME_NAME> is not occupied by a stale mount so .DS_Store alias stays exact.
TARGET_MOUNT="/Volumes/$VOLUME_NAME"
if [[ -e "$TARGET_MOUNT" ]]; then
  echo "偵測到既有掛載點 ${TARGET_MOUNT}，先卸載以避免路徑衝突..."
  detach_device "$TARGET_MOUNT"
  sleep 0.5
  if [[ -e "$TARGET_MOUNT" ]]; then
    echo "錯誤：無法釋放既有掛載點 ${TARGET_MOUNT}，請先手動退出該磁碟映像後重試。" >&2
    exit 1
  fi
fi

# 4. Create temporary read-write HFS+ DMG with extra headroom for .DS_Store & HFS+ metadata.
RW_DMG="$WORK_DIR/temp-rw.dmg"
STAGE_KB="$(du -sk "$STAGING_DIR" | awk '{print $1}')"
DMG_SIZE_KB=$((STAGE_KB + 24576))
echo "[3/6] 建立暫存讀寫磁碟映像（${DMG_SIZE_KB} KB）..."
hdiutil create \
  -srcfolder "$STAGING_DIR" \
  -volname "$VOLUME_NAME" \
  -fs HFS+ \
  -fsargs "-c c=64,a=16,e=16" \
  -format UDRW \
  -size "${DMG_SIZE_KB}k" \
  -ov \
  "$RW_DMG" >/dev/null

ATTACH_OUT="$(hdiutil attach -readwrite -noverify -noautoopen "$RW_DMG")"
ATTACHED_DEV="$(printf '%s\n' "$ATTACH_OUT" | awk '$1 ~ /^\/dev\// {print $1; exit}')"
MOUNT_POINT="$(printf '%s\n' "$ATTACH_OUT" | awk -F'\t' '$3 != "" {print $3; exit}')"

if [[ -z "$ATTACHED_DEV" || "$MOUNT_POINT" != "$TARGET_MOUNT" ]]; then
  echo "錯誤：暫存 DMG 掛載點非預期（預期 ${TARGET_MOUNT}，實際 '${MOUNT_POINT}'）" >&2
  exit 1
fi

# Hide .background before Finder opens the volume window.
SetFile -a V "$MOUNT_POINT/.background"

# 5. Configure Finder window layout non-interactively via two-pass AppleScript.
# Pass 1 strips toolbar/sidebar and closes so Pass 2 opens cleanly with scrollPosition=(0, 0).
echo "[4/6] 套用 Finder 視窗尺寸（580x386 pt）、背景圖與圖示座標..."
osascript - \
  "$VOLUME_NAME" "$APP_NAME" \
  "$WIN_LEFT" "$WIN_TOP" "$WIN_RIGHT" "$WIN_BOTTOM" \
  "$ICON_SIZE" "$TEXT_SIZE" \
  "$APP_ICON_X" "$APP_ICON_Y" "$APPS_ICON_X" "$APPS_ICON_Y" <<'OSA' >/dev/null
on run argv
  set volName to item 1 of argv
  set appName to item 2 of argv
  set wLeft to (item 3 of argv) as integer
  set wTop to (item 4 of argv) as integer
  set wRight to (item 5 of argv) as integer
  set wBottom to (item 6 of argv) as integer
  set icoSize to (item 7 of argv) as integer
  set txtSize to (item 8 of argv) as integer
  set appX to (item 9 of argv) as integer
  set appY to (item 10 of argv) as integer
  set appsX to (item 11 of argv) as integer
  set appsY to (item 12 of argv) as integer

  tell application "Finder"
    tell disk volName
      -- Pass 1: strip chrome and persist clean bounds so Pass 2 opens with zero sidebar scroll offset.
      open
      delay 0.5
      set current view of container window to icon view
      set toolbar visible of container window to false
      set statusbar visible of container window to false
      try
        set sidebar width of container window to 0
      end try
      delay 0.4
      set the bounds of container window to {wLeft, wTop, wRight, wBottom}
      update without registering applications
      delay 0.5
      close
      delay 0.6

      -- Pass 2: configure icon view options, HiDPI background, and exact icon coordinates.
      open
      delay 0.5
      set current view of container window to icon view
      set toolbar visible of container window to false
      set statusbar visible of container window to false
      try
        set sidebar width of container window to 0
      end try
      set the bounds of container window to {wLeft, wTop, wRight, wBottom}

      set viewOptions to the icon view options of container window
      set arrangement of viewOptions to not arranged
      set icon size of viewOptions to icoSize
      set text size of viewOptions to txtSize
      -- Set warm paper (#FAF7F0) fallback background color before assigning picture.
      try
        set background color of viewOptions to {64250, 63479, 61680}
      end try
      set background picture of viewOptions to file ".background:background.tiff"

      set position of item appName of container window to {appX, appY}
      set position of item "Applications" of container window to {appsX, appsY}
      update without registering applications
      delay 1.2

      -- Guard against macOS 26 Finder resetting bounds during layout settling.
      if (bounds of container window) is not {wLeft, wTop, wRight, wBottom} then
        set the bounds of container window to {wLeft, wTop, wRight, wBottom}
        set position of item appName of container window to {appX, appY}
        set position of item "Applications" of container window to {appsX, appsY}
        update without registering applications
        delay 0.8
      end if

      close
    end tell
  end tell
end run
OSA

verify_ds_store() {
  local ds_path="$1"
  local check_coords="${2:-0}"
  python3 - \
    "$ds_path" "$APP_NAME" \
    "$WIN_WIDTH" "$WIN_HEIGHT" "$ICON_SIZE" "$TEXT_SIZE" \
    "$APP_ICON_X" "$APP_ICON_Y" "$APPS_ICON_X" "$APPS_ICON_Y" "$check_coords" <<'PY'
import plistlib, struct, sys

ds_path, app_name = sys.argv[1], sys.argv[2]
win_w, win_h = int(sys.argv[3]), int(sys.argv[4])
exp_icon_size, exp_text_size = float(sys.argv[5]), float(sys.argv[6])
exp_app = (int(sys.argv[7]), int(sys.argv[8]))
exp_apps = (int(sys.argv[9]), int(sys.argv[10]))
check_coords = sys.argv[11] == "1"
expected_bounds_size = f"{{{win_w}, {win_h}}}"

data = open(ds_path, "rb").read()
plists = []
pos = 0
while True:
    idx = data.find(b"bplist00", pos)
    if idx == -1:
        break
    length = struct.unpack(">I", data[idx - 4 : idx])[0]
    try:
        plists.append(plistlib.loads(data[idx : idx + length]))
    except Exception:
        pass
    pos = idx + 8

bwsp = next((p for p in plists if isinstance(p, dict) and "WindowBounds" in p), None)
icvp = next((p for p in plists if isinstance(p, dict) and "iconSize" in p), None)
if not bwsp or not icvp:
    sys.exit("驗證失敗：.DS_Store 缺少 bwsp 或 icvp 設定")

if expected_bounds_size not in str(bwsp.get("WindowBounds", "")):
    sys.exit(f"驗證失敗：WindowBounds 非 {win_w}x{win_h}：{bwsp.get('WindowBounds')}")
if bwsp.get("ShowToolbar") is not False or bwsp.get("ShowStatusBar") is not False:
    sys.exit(f"驗證失敗：視窗工具列或狀態列未關閉：{bwsp}")
if check_coords and bwsp.get("ShowSidebar") is not False:
    sys.exit(f"驗證失敗：視窗側邊欄未關閉：{bwsp}")
if icvp.get("backgroundType") != 2 or not icvp.get("backgroundImageAlias"):
    sys.exit(f"驗證失敗：背景圖未綁定（backgroundType={icvp.get('backgroundType')}）")
if float(icvp.get("iconSize", 0)) != exp_icon_size or float(icvp.get("textSize", 0)) != exp_text_size:
    sys.exit(f"驗證失敗：圖示或字體大小不符（iconSize={icvp.get('iconSize')}, textSize={icvp.get('textSize')}）")
if icvp.get("arrangeBy") != "none":
    sys.exit(f"驗證失敗：arrangeBy 非 none：{icvp.get('arrangeBy')}")
if float(icvp.get("scrollPositionX", -1)) != 0.0 or float(icvp.get("scrollPositionY", -1)) != 0.0:
    sys.exit(f"驗證失敗：捲動偏移非 (0,0)：({icvp.get('scrollPositionX')}, {icvp.get('scrollPositionY')})")

if data.count(b"Ilocblob") < 2:
    sys.exit("驗證失敗：.DS_Store 缺少雙圖示 Iloc 座標記錄")

if check_coords:
    locs = {}
    p = 0
    while True:
        i = data.find(b"Ilocblob", p)
        if i == -1:
            break
        _, x, y = struct.unpack(">III", data[i + 8 : i + 20])
        for name in (app_name, "Applications"):
            encoded = name.encode("utf-16be")
            if data[i - len(encoded) : i] == encoded:
                locs[name] = (x, y)
        p = i + 8

    if locs.get(app_name) != exp_app:
        sys.exit(f"驗證失敗：{app_name} 座標不符（預期 {exp_app}，實際 {locs.get(app_name)}）")
    if locs.get("Applications") != exp_apps:
        sys.exit(f"驗證失敗：Applications 座標不符（預期 {exp_apps}，實際 {locs.get('Applications')}）")
PY
}

# Wait until Finder finishes flushing .DS_Store with bwsp + icvp + Iloc metadata.
DS_STORE_READY=false
for _ in 1 2 3 4 5 6 7 8 9 10; do
  if [[ -s "$MOUNT_POINT/.DS_Store" ]] && verify_ds_store "$MOUNT_POINT/.DS_Store" 0 >/dev/null 2>&1; then
    DS_STORE_READY=true
    break
  fi
  sleep 0.5
done

if [[ "$DS_STORE_READY" != true ]]; then
  echo "錯誤：.DS_Store 未在時限內完整寫入 Finder 視窗與背景設定" >&2
  exit 1
fi

# Apply custom volume icon AFTER Finder closes and flushes .DS_Store.
# macOS 26.2 Finder deletes .VolumeIcon.icns and clears the volume's custom-icon bit (-aC)
# if applied to a writable volume before Finder opens/updates it.
cp "$VOLUME_ICON_SRC" "$MOUNT_POINT/.VolumeIcon.icns"
SetFile -c icnC "$MOUNT_POINT/.VolumeIcon.icns"
SetFile -a V "$MOUNT_POINT/.VolumeIcon.icns"
SetFile -a V "$MOUNT_POINT/.background"
SetFile -a C "$MOUNT_POINT"

# Clean transient macOS mount artifacts before converting to read-only image.
rm -rf "$MOUNT_POINT/.fseventsd" "$MOUNT_POINT/.Trashes" 2>/dev/null || true
chmod -Rf go-w "$MOUNT_POINT" 2>/dev/null || true
sync
sleep 0.5

detach_device "$ATTACHED_DEV"
ATTACHED_DEV=""

# 6. Convert read-write DMG to final compressed read-only UDZO DMG.
mkdir -p "$(dirname "$OUTPUT_DMG")"
echo "[5/6] 轉換為唯讀壓縮磁碟映像（UDZO zlib-level=9）..."
hdiutil convert "$RW_DMG" \
  -format UDZO \
  -imagekey zlib-level=9 \
  -ov \
  -o "$OUTPUT_DMG" >/dev/null

# 7. Built-in post-build verification on the final read-only DMG.
echo "[6/6] 執行最終產物自動驗證..."
VERIFY_MNT="$WORK_DIR/verify-mnt"
mkdir -p "$VERIFY_MNT"
VERIFY_OUT="$(hdiutil attach "$OUTPUT_DMG" -readonly -nobrowse -noverify -mountpoint "$VERIFY_MNT")"
VERIFY_DEV="$(printf '%s\n' "$VERIFY_OUT" | awk '$1 ~ /^\/dev\// {print $1; exit}')"

# 7a. Verify ONLY <App>.app and Applications are visible in the volume root.
VISIBLE_ITEMS="$(ls -1 "$VERIFY_MNT" | LC_ALL=C sort)"
EXPECTED_ITEMS="$(printf '%s\n%s\n' "$APP_NAME" "Applications" | LC_ALL=C sort)"
if [[ "$VISIBLE_ITEMS" != "$EXPECTED_ITEMS" ]]; then
  echo "驗證失敗：DMG 根目錄可見項目不符預期。" >&2
  echo "預期：" >&2
  printf '%s\n' "$EXPECTED_ITEMS" >&2
  echo "實際：" >&2
  printf '%s\n' "$VISIBLE_ITEMS" >&2
  exit 1
fi

# 7b. Verify Applications symlink target.
if [[ ! -L "$VERIFY_MNT/Applications" || "$(readlink "$VERIFY_MNT/Applications")" != "/Applications" ]]; then
  echo "驗證失敗：Applications 並非指向 /Applications 的符號連結" >&2
  exit 1
fi

# 7c. Verify App bundle Info.plist readability (Sparkle 2 compatibility).
if [[ ! -d "$VERIFY_MNT/$APP_NAME" || ! -f "$VERIFY_MNT/$APP_NAME/Contents/Info.plist" ]]; then
  echo "驗證失敗：找不到 $APP_NAME/Contents/Info.plist" >&2
  exit 1
fi
plutil -lint "$VERIFY_MNT/$APP_NAME/Contents/Info.plist" >/dev/null

# 7d. Verify hidden assets exist & carry invisible flag, and volume has custom icon bit.
if [[ ! -s "$VERIFY_MNT/.DS_Store" ]]; then
  echo "驗證失敗：缺少 .DS_Store" >&2
  exit 1
fi
if [[ ! -s "$VERIFY_MNT/.background/background.tiff" ]]; then
  echo "驗證失敗：缺少 .background/background.tiff" >&2
  exit 1
fi
if [[ ! -s "$VERIFY_MNT/.VolumeIcon.icns" ]]; then
  echo "驗證失敗：缺少 .VolumeIcon.icns" >&2
  exit 1
fi
if [[ "$(GetFileInfo -aV "$VERIFY_MNT/.background")" != "1" ]]; then
  echo "驗證失敗：.background 未設為隱藏屬性" >&2
  exit 1
fi
if [[ "$(GetFileInfo -aV "$VERIFY_MNT/.VolumeIcon.icns")" != "1" ]]; then
  echo "驗證失敗：.VolumeIcon.icns 未設為隱藏屬性" >&2
  exit 1
fi
if [[ "$(GetFileInfo -aC "$VERIFY_MNT")" != "1" ]]; then
  echo "驗證失敗：磁碟映像根目錄未啟用自訂圖示旗標（-aC）" >&2
  exit 1
fi

# 7e. Verify final .DS_Store geometry, icon view options, HiDPI background alias, and Iloc coordinates.
verify_ds_store "$VERIFY_MNT/.DS_Store" 1

detach_device "$VERIFY_DEV"
VERIFY_DEV=""

DMG_SIZE_HUMAN="$(du -h "$OUTPUT_DMG" | awk '{print $1}')"
echo "完成並通過所有驗證：${OUTPUT_DMG}（版本 ${APP_VERSION}，大小 ${DMG_SIZE_HUMAN}）"
