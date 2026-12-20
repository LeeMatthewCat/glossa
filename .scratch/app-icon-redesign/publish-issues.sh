#!/usr/bin/env bash
set -euo pipefail

# 在你的終端機（已登入 gh auth）從專案根目錄執行：
#   bash .scratch/app-icon-redesign/publish-issues.sh
# 會依依賴順序發布父規格 Issue 與 3 張實作票（自動套用 ready-for-agent 標籤與相依連結）。

BASE=".scratch/app-icon-redesign"
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

if ! gh auth status >/dev/null 2>&1; then
  echo "請先執行 gh auth login 登入 GitHub CLI。" >&2
  exit 1
fi

if ! gh label list --limit 100 --json name -q '.[].name' | grep -qx "ready-for-agent"; then
  gh label create "ready-for-agent" --color "0E8A16" --description "Ready for agent implementation"
fi

create_issue() {
  local title="$1"
  local body_file="$2"
  gh issue create --title "$title" --label "ready-for-agent" --body-file "$body_file"
}

PARENT_URL=$(create_issue "App 圖標改版與 macOS 26／15 雙軌支援" "$BASE/spec.md")
PARENT_NUM="#${PARENT_URL##*/}"
echo "Parent Spec: $PARENT_NUM -> $PARENT_URL"

build_body() {
  local src="$1"
  local blocked="$2"
  local out="$3"
  {
    echo "## Parent"
    echo ""
    echo "App 圖標改版與 macOS 26／15 雙軌支援 ($PARENT_NUM)"
    echo ""
    awk '
      /^# [0-9]+:/ { next }
      /^\*\*Blocked by:\*\*/ { next }
      /^\*\*Status:\*\*/ { next }
      /^\*\*What to build:\*\*/ {
        sub(/^\*\*What to build:\*\* */, "")
        print "## What to build\n"
        print $0
        print "\n## Acceptance criteria\n"
        next
      }
      { print }
    ' "$src"
    echo ""
    echo "## Blocked by"
    echo ""
    echo "- $blocked"
  } > "$out"
}

build_body "$BASE/issues/01-layered-vector-source-and-macos15-icns.md" "None (can start immediately)" "$TMP_DIR/01.md"
T1_URL=$(create_issue "[App Icon] 建立單一來源分層向量圖稿與 macOS 15 平面 .icns 產出流程" "$TMP_DIR/01.md")
T1_NUM="#${T1_URL##*/}"
echo "Ticket 01:   $T1_NUM -> $T1_URL"

build_body "$BASE/issues/02-liquid-glass-icon-bundle-and-dual-packaging.md" "$T1_NUM" "$TMP_DIR/02.md"
T2_URL=$(create_issue "[App Icon] 產出 macOS 26 Liquid Glass 分層 .icon 並接入雙軌編譯與打包流程" "$TMP_DIR/02.md")
T2_NUM="#${T2_URL##*/}"
echo "Ticket 02:   $T2_NUM -> $T2_URL"

build_body "$BASE/issues/03-xcode26-compile-assets-car-and-visual-qa.md" "$T2_NUM" "$TMP_DIR/03.md"
T3_URL=$(create_issue "[App Icon] 以 Xcode 26.2 編譯 Assets.car 並完成四種外觀實機驗收" "$TMP_DIR/03.md")
T3_NUM="#${T3_URL##*/}"
echo "Ticket 03:   $T3_NUM -> $T3_URL"
