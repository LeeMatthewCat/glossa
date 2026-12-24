#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
VERSION_FILE="${1:-$ROOT_DIR/VERSION}"

if [[ ! -f "$VERSION_FILE" ]]; then
  echo "錯誤：找不到版本來源檔案：$VERSION_FILE" >&2
  exit 1
fi

RAW_CONTENT="$(cat "$VERSION_FILE")"
LINE_COUNT="$(printf '%s\n' "$RAW_CONTENT" | awk 'NF { count++ } END { print count + 0 }')"
if [[ "$LINE_COUNT" -eq 0 ]]; then
  echo "錯誤：版本來源檔案內容為空：$VERSION_FILE" >&2
  exit 1
fi
if [[ "$LINE_COUNT" -gt 1 ]]; then
  echo "錯誤：版本來源檔案不可包含多行內容：$VERSION_FILE" >&2
  exit 1
fi

TRIMMED="$(printf '%s' "$RAW_CONTENT" | tr -d '\r' | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"
if [[ ! "$TRIMMED" =~ ^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?(\+[0-9A-Za-z.-]+)?$ ]]; then
  echo "錯誤：VERSION 格式異常（需符合 MAJOR.MINOR.PATCH）：'$TRIMMED'" >&2
  exit 1
fi

printf '%s\n' "$TRIMMED"
