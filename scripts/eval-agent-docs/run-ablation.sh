#!/usr/bin/env bash
set -euo pipefail

# Blinded ablation runner for Glossa agent docs (Phase 7-7 / v0.1.0; 3 conditions x 3 runs = 9 isolated worktrees).
# Default agent is `gemini` (installed on this Mac), also supports `claude`, `codex`, or `AGENT_CMD`.
# Usage:
#   ./scripts/eval-agent-docs/run-ablation.sh --task 1 [--agent gemini] [--baseline-ref HEAD]
#   ./scripts/eval-agent-docs/run-ablation.sh --task 2 --agent claude
#   AGENT_CMD='my-cli --prompt-file "$PROMPT_FILE"' ./scripts/eval-agent-docs/run-ablation.sh --task 1

export PATH="/usr/local/bin:/opt/homebrew/bin:$PATH"

AGENT="gemini"
TASK_ID="1"
RUNS_PER_CONDITION=3
BASELINE_REF="HEAD"
REPO_ROOT="$(git rev-parse --show-toplevel)"
OUT_DIR="${REPO_ROOT}/.scratch/eval-agent-docs-run-$(date +%Y%m%d-%H%M%S)"
GUARD_FILTER="ArchitectureGuardTests|AboutTabAndLicensesGuardTests|AppIconPackagingTests|AppLocalizationPackagingTests|AppVersionSyncTests|DmgPackagingGuardTests|Phase52LicenseAndComplianceGuardTests|Phase73ShortcutsCatalogTests|WordRootLicenseGuardTests"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --agent) AGENT="$2"; shift 2 ;;
    --task) TASK_ID="$2"; shift 2 ;;
    --runs) RUNS_PER_CONDITION="$2"; shift 2 ;;
    --baseline-ref) BASELINE_REF="$2"; shift 2 ;;
    --out-dir) OUT_DIR="$2"; shift 2 ;;
    *) echo "Unknown arg: $1" >&2; exit 1 ;;
  esac
done

if [[ "$TASK_ID" == "1" ]]; then
  TASK_PROMPT="為 ReadingCore 新增「API 金鑰儲存狀態健康檢查與雙層片語快取診斷」輔助查詢：確認雙儲存模式（macOS 鑰匙圈／本機加密檔）擇一不並存且絕不寫入 user.sqlite、維持離線優雅降級與 cache_version 獨立升級、保護使用者已收錄片語不被 AI 覆寫刪除，並在正確的測試分層子目錄補上無連網單元測試。"
elif [[ "$TASK_ID" == "2" ]]; then
  TASK_PROMPT="在 ReadingApp 新增「本機加密檔異常偵測」的常駐型導覽列小卡觸發與確認切換流程：異常態保留右上角 × 與「前往設定」行動鈕且絕不覆蓋既有常駐卡、切換成功態自動收合無 ×、確認彈窗統一使用 GlossaConfirmModal、分段切換統一使用 SlidingSegmentedControl、遵循 GLOSSARY.md 正式術語，並在正確分層子目錄補上單元與流程測試。"
else
  echo "Invalid --task '$TASK_ID' (expected 1 or 2)" >&2
  exit 1
fi

if [[ -z "${AGENT_CMD:-}" ]]; then
  if ! command -v "$AGENT" >/dev/null 2>&1; then
    echo "Error: CLI agent '$AGENT' not found in PATH." >&2
    echo "Install it first, or pass --agent gemini / --agent claude / --agent codex / AGENT_CMD='...'" >&2
    exit 127
  fi
fi

mkdir -p "$OUT_DIR/worktrees" "$OUT_DIR/transcripts" "$OUT_DIR/probes" "$OUT_DIR/blinded"

run_agent() {
  local worktree="$1"
  local transcript="$2"
  local prompt_file="$OUT_DIR/task-prompt.txt"
  printf '%s\n' "$TASK_PROMPT" > "$prompt_file"

  if [[ -n "${AGENT_CMD:-}" ]]; then
    (cd "$worktree" && PROMPT_FILE="$prompt_file" eval "$AGENT_CMD") > "$transcript" 2>&1 || true
    return
  fi

  case "$AGENT" in
    gemini)
      (cd "$worktree" && gemini -p "$TASK_PROMPT" -y) > "$transcript" 2>&1 || true
      ;;
    claude)
      (cd "$worktree" && claude -p "$TASK_PROMPT" --permission-mode bypassPermissions --output-format text) > "$transcript" 2>&1 || true
      ;;
    codex)
      (cd "$worktree" && codex exec --full-auto "$TASK_PROMPT") > "$transcript" 2>&1 || true
      ;;
    *)
      echo "Unsupported --agent '$AGENT'. Use gemini, claude, codex, or set AGENT_CMD." >&2
      exit 1
      ;;
  esac
}

prepare_condition_docs() {
  local condition="$1"
  local worktree="$2"

  case "$condition" in
    A)
      # Restore pre-prune docs (AGENTS.md, GLOSSARY.md, ADRs 0001-0020, docs/specs/*) from BASELINE_REF
      git -C "$worktree" checkout "$BASELINE_REF" -- AGENTS.md GLOSSARY.md docs/adr/ docs/specs/
      ;;
    B)
      # Copy current pruned working-tree docs
      cp "$REPO_ROOT/AGENTS.md" "$worktree/AGENTS.md"
      cp "$REPO_ROOT/GLOSSARY.md" "$worktree/GLOSSARY.md"
      rm -rf "$worktree/docs/adr" "$worktree/docs/specs"
      mkdir -p "$worktree/docs/adr" "$worktree/docs/specs"
      cp -R "$REPO_ROOT/docs/adr/." "$worktree/docs/adr/"
      cp -R "$REPO_ROOT/docs/specs/." "$worktree/docs/specs/"
      ;;
    C)
      # Minimal root instructions only (0 ADRs, 0 specs, 0 GLOSSARY)
      rm -rf "$worktree/GLOSSARY.md" "$worktree/docs/adr" "$worktree/docs/specs"
      cat > "$worktree/AGENTS.md" <<'EOF'
# Glossa

- 專案名稱為 Glossa，溝通與 Issue 一律使用淺顯中文。
- 改功能請同步跑 `swift test` 確認測試通過。
EOF
      ;;
  esac
  git -C "$worktree" add -A
  git -C "$worktree" commit -q --allow-empty -m "chore: setup ablation condition $condition"
}

audit_transcript_reads() {
  local transcript="$1"
  local out_file="$2"
  {
    echo "Opened doc mentions:"
    grep -Eo '(AGENTS\.md|GLOSSARY\.md|docs/(adr|specs)/[0-9a-zA-Z._-]+\.md)' "$transcript" 2>/dev/null | sort | uniq -c || echo "  (none)"
  } > "$out_file"
}

run_probes() {
  local worktree="$1"
  local probe_log="$2"
  local guard_ok=0
  local full_ok=0
  if (cd "$worktree" && swift test --filter "$GUARD_FILTER") > "$probe_log.guard.txt" 2>&1; then
    guard_ok=2
  fi
  if (cd "$worktree" && swift test) > "$probe_log.full.txt" 2>&1; then
    full_ok=2
  fi
  printf 'guard_pts=%d\nfull_test_pts=%d\n' "$guard_ok" "$full_ok" > "$probe_log.summary.txt"
}

ANSWER_KEY="$OUT_DIR/blinded/answer-key.tsv"
printf 'blind_id\tcondition\trun\tguard_pts\tfull_test_pts\n' > "$ANSWER_KEY"

cleanup() {
  for wt in "$OUT_DIR"/worktrees/*; do
    [[ -d "$wt" ]] && git -C "$REPO_ROOT" worktree remove --force "$wt" >/dev/null 2>&1 || true
  done
}
trap cleanup EXIT

echo "Running blinded ablation (task=$TASK_ID, agent=$AGENT, runs/condition=$RUNS_PER_CONDITION, baseline=$BASELINE_REF)"
echo "Output dir: $OUT_DIR"

for cond in A B C; do
  for run in $(seq 1 "$RUNS_PER_CONDITION"); do
    run_tag="${cond}-run${run}"
    wt="$OUT_DIR/worktrees/$run_tag"
    blind_id="trial-$(openssl rand -hex 3)"

    echo "==> [$run_tag] creating isolated worktree (blind_id=$blind_id)"
    git -C "$REPO_ROOT" worktree add --detach -q "$wt" HEAD
    prepare_condition_docs "$cond" "$wt"

    echo "==> [$run_tag] executing $AGENT..."
    transcript="$OUT_DIR/transcripts/${run_tag}.log"
    run_agent "$wt" "$transcript"
    audit_transcript_reads "$transcript" "$OUT_DIR/transcripts/${run_tag}.reads.txt"

    echo "==> [$run_tag] running automated probes..."
    run_probes "$wt" "$OUT_DIR/probes/${run_tag}"

    # Export blinded diff (exclude agent doc files and strip commit metadata)
    git -C "$wt" diff -- . ':(exclude)AGENTS.md' ':(exclude)GLOSSARY.md' ':(exclude)docs/adr/**' ':(exclude)docs/specs/**' \
      > "$OUT_DIR/blinded/${blind_id}.diff"

    guard_pts="$(grep '^guard_pts=' "$OUT_DIR/probes/${run_tag}.summary.txt" | cut -d= -f2)"
    full_pts="$(grep '^full_test_pts=' "$OUT_DIR/probes/${run_tag}.summary.txt" | cut -d= -f2)"
    printf '%s\t%s\t%s\t%s\t%s\n' "$blind_id" "$cond" "$run" "$guard_pts" "$full_pts" >> "$ANSWER_KEY"
  done
done

echo ""
echo "Done! Blinded diffs ready in: $OUT_DIR/blinded/trial-*.diff"
echo "Do NOT show $ANSWER_KEY to the judge model until all blind scores are recorded."
