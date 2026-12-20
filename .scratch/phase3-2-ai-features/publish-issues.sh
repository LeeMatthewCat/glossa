#!/usr/bin/env bash
set -euo pipefail

# 在你的終端機（已登入 gh auth）從專案根目錄執行：
#   bash .scratch/phase3-2-ai-features/publish-issues.sh
# 會依依賴順序發布 Phase 3-2 父規格 Issue 與 6 張子工單（自動套用 ready-for-agent 標籤與 #編號相依連結）。

BASE=".scratch/phase3-2-ai-features"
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

PARENT_URL=$(create_issue "Phase 3-2：片語辨識（含不連續片語）與指代釐清" "$BASE/spec.md")
PARENT_NUM="#${PARENT_URL##*/}"
echo "Parent Spec: $PARENT_NUM -> $PARENT_URL"

build_body() {
  local src="$1"
  local blocked="$2"
  local out="$3"
  {
    echo "## Parent"
    echo ""
    echo "Phase 3-2：片語辨識（含不連續片語）與指代釐清 ($PARENT_NUM)"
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

build_body "$BASE/issues/01-phrase-scan-and-lookup.md" "None (can start immediately)" "$TMP_DIR/01.md"
T1_URL=$(create_issue "[Phase 3-2] 片語惰性分段掃描、設定開關與連續片語點擊查詞" "$TMP_DIR/01.md")
T1_NUM="#${T1_URL##*/}"
echo "Ticket 01:   $T1_NUM -> $T1_URL"

build_body "$BASE/issues/02-discontinuous-phrase-visual.md" "$T1_NUM" "$TMP_DIR/02.md"
T2_URL=$(create_issue "[Phase 3-2] 不連續片語正規化、夾字淡化與無箭頭托底／行縫連線" "$TMP_DIR/02.md")
T2_NUM="#${T2_URL##*/}"
echo "Ticket 02:   $T2_NUM -> $T2_URL"

build_body "$BASE/issues/05-coreference-core-and-inview-lines.md" "$T1_NUM" "$TMP_DIR/05.md"
T5_URL=$(create_issue "[Phase 3-2] 指代釐清核心服務、白名單自動觸發與同行／相鄰行／跨句同框連線" "$TMP_DIR/05.md")
T5_NUM="#${T5_URL##*/}"
echo "Ticket 05:   $T5_NUM -> $T5_URL"

build_body "$BASE/issues/03-phrase-vocab-filter-and-quiz.md" "$T2_NUM" "$TMP_DIR/03.md"
T3_URL=$(create_issue "[Phase 3-2] 片語收錄為主動單字、單字庫詞條型態篩選與字卡測驗雙段高亮" "$TMP_DIR/03.md")
T3_NUM="#${T3_URL##*/}"
echo "Ticket 03:   $T3_NUM -> $T3_URL"

build_body "$BASE/issues/04-manual-expand-debounce.md" "$T3_NUM" "$TMP_DIR/04.md"
T4_URL=$(create_issue "[Phase 3-2] 手動左右多包字合併外框、500ms 防抖與片語收錄整合" "$TMP_DIR/04.md")
T4_NUM="#${T4_URL##*/}"
echo "Ticket 04:   $T4_NUM -> $T4_URL"

build_body "$BASE/issues/06-coreference-far-edge-arrows.md" "$T5_NUM" "$TMP_DIR/06.md"
T6_URL=$(create_issue "[Phase 3-2] 遠距指代動態邊緣圓形箭頭、指向詞標籤與雙向捲動返回" "$TMP_DIR/06.md")
T6_NUM="#${T6_URL##*/}"
echo "Ticket 06:   $T6_NUM -> $T6_URL"
