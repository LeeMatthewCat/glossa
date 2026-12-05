#!/usr/bin/env python3
"""One-time backfill script for Phase 2.5 (#42) vocab entry origin columns.

Populates `origin_kind`, `origin_article_id`, `origin_focus_index`, and `origin_source_lemma`
on an existing local `user.sqlite` database by scanning articles in chronological order
(`created_at ASC`) and matching each active/proper word's first occurrence.
"""

from __future__ import annotations

import argparse
import datetime
import json
import os
import re
import shutil
import sqlite3
from pathlib import Path

WORD_RE = re.compile(r"[A-Za-z]+(?:['’-][A-Za-z0-9]+)*")


def ensure_origin_columns(conn: sqlite3.Connection) -> None:
    cols = {row[1] for row in conn.execute("PRAGMA table_info(vocab_entries);").fetchall()}
    if "origin_kind" not in cols:
        conn.execute("ALTER TABLE vocab_entries ADD COLUMN origin_kind TEXT NOT NULL DEFAULT 'manual';")
    if "origin_article_id" not in cols:
        conn.execute("ALTER TABLE vocab_entries ADD COLUMN origin_article_id TEXT;")
    if "origin_focus_index" not in cols:
        conn.execute("ALTER TABLE vocab_entries ADD COLUMN origin_focus_index INTEGER;")
    if "origin_source_lemma" not in cols:
        conn.execute("ALTER TABLE vocab_entries ADD COLUMN origin_source_lemma TEXT;")


def load_inflection_map(ref_db_path: Path | None) -> dict[str, set[str]]:
    """Returns surface_form -> set(lemmas) from reference.sqlite if available."""
    mapping: dict[str, set[str]] = {}
    if not ref_db_path or not ref_db_path.is_file():
        return mapping
    ref_conn = sqlite3.connect(f"file:{ref_db_path}?mode=ro", uri=True)
    try:
        for form, lemma in ref_conn.execute("SELECT form, lemma FROM inflections;"):
            if form and lemma:
                mapping.setdefault(form.lower(), set()).add(lemma.lower())
    except sqlite3.Error:
        pass
    finally:
        ref_conn.close()
    return mapping


def extract_focus_units(title: str, paragraphs_json: str, blocks_json: str | None) -> list[tuple[int, str]]:
    """Reconstructs (focus_index, text) list where index 0 is the title."""
    units: list[tuple[int, str]] = [(0, title or "")]
    idx = 1

    if blocks_json:
        try:
            blocks = json.loads(blocks_json)
            if isinstance(blocks, list) and blocks:
                for block in blocks:
                    if not isinstance(block, dict):
                        continue
                    for key in ("heading", "paragraph", "quote", "listItem"):
                        payload = block.get(key)
                        if isinstance(payload, dict):
                            sents = payload.get("sentences")
                            if isinstance(sents, list):
                                for s in sents:
                                    if isinstance(s, str) and s.strip():
                                        units.append((idx, s))
                                        idx += 1
                                    elif isinstance(s, dict) and isinstance(s.get("text"), str):
                                        units.append((idx, s["text"]))
                                        idx += 1
                            elif isinstance(payload.get("text"), str):
                                units.append((idx, payload["text"]))
                                idx += 1
                if len(units) > 1:
                    return units
        except json.JSONDecodeError:
            pass

    try:
        paragraphs = json.loads(paragraphs_json or "[]")
        for para in paragraphs:
            if isinstance(para, list):
                for sent in para:
                    if isinstance(sent, str) and sent.strip():
                        units.append((idx, sent))
                        idx += 1
    except json.JSONDecodeError:
        pass
    return units


def find_first_occurrence(
    lemma: str,
    articles_units: list[tuple[str, list[tuple[int, str]]]],
    inflection_map: dict[str, set[str]],
) -> tuple[str, int] | None:
    target = lemma.strip().lower()
    if not target:
        return None
    is_phrase = " " in target
    phrase_pattern = re.compile(r"\b" + re.escape(target) + r"\b", re.IGNORECASE) if is_phrase else None

    for article_id, units in articles_units:
        for focus_idx, text in units:
            if is_phrase:
                if phrase_pattern and phrase_pattern.search(text):
                    return (article_id, focus_idx)
            else:
                for match in WORD_RE.finditer(text):
                    word = match.group(0).lower().replace("’", "'")
                    if word == target:
                        return (article_id, focus_idx)
                    if target in inflection_map.get(word, ()):
                        return (article_id, focus_idx)
    return None


def main() -> None:
    default_db = Path.home() / "Library" / "Application Support" / "EnglishReadingApp" / "user.sqlite"
    parser = argparse.ArgumentParser(description="One-time backfill for vocab_entries origin columns (#42).")
    parser.add_argument("--db", type=Path, default=default_db, help="Path to user.sqlite")
    parser.add_argument("--ref-db", type=Path, default=Path("data/reference.sqlite"), help="Optional reference.sqlite")
    parser.add_argument("--dry-run", action="store_true", help="Inspect without writing changes")
    parser.add_argument("--no-backup", action="store_true", help="Skip creating a backup file before writing")
    args = parser.parse_args()

    if not args.db.is_file():
        raise SystemExit(f"Database not found: {args.db}")

    if not args.dry_run and not args.no_backup:
        stamp = datetime.datetime.now().strftime("%Y%m%d-%H%M%S")
        backup_path = args.db.with_name(f"{args.db.name}.bak-{stamp}")
        shutil.copy2(args.db, backup_path)
        print(f"Created backup: {backup_path}")

    inflection_map = load_inflection_map(args.ref_db if args.ref_db.is_file() else None)

    conn = sqlite3.connect(str(args.db))
    try:
        if not args.dry_run:
            ensure_origin_columns(conn)

        article_rows = conn.execute(
            "SELECT id, title, paragraphs_json, blocks_json FROM articles WHERE deleted_at IS NULL ORDER BY created_at ASC;"
        ).fetchall()
        articles_units = [
            (art_id, extract_focus_units(title, p_json, b_json))
            for art_id, title, p_json, b_json in article_rows
        ]

        vocab_rows = conn.execute(
            "SELECT id, lemma, entry_kind, extended_source_lemma FROM vocab_entries WHERE deleted_at IS NULL;"
        ).fetchall()

        counts = {"article": 0, "extended": 0, "manual": 0}
        updates: list[tuple[str, str | None, int | None, str | None, str]] = []

        for entry_id, lemma, entry_kind, ext_src in vocab_rows:
            if entry_kind in ("pos_family", "related"):
                counts["extended"] += 1
                updates.append(("extended", None, None, ext_src, entry_id))
            else:
                hit = find_first_occurrence(lemma, articles_units, inflection_map)
                if hit:
                    counts["article"] += 1
                    updates.append(("article", hit[0], hit[1], None, entry_id))
                else:
                    counts["manual"] += 1
                    updates.append(("manual", None, None, None, entry_id))

        if not args.dry_run:
            with conn:
                conn.executemany(
                    """
                    UPDATE vocab_entries
                    SET origin_kind = ?, origin_article_id = ?, origin_focus_index = ?, origin_source_lemma = ?
                    WHERE id = ?;
                    """,
                    updates,
                )

        mode = "DRY-RUN" if args.dry_run else "APPLIED"
        print(
            f"[{mode}] Backfilled {len(updates)} vocab entries: "
            f"article={counts['article']}, extended={counts['extended']}, manual={counts['manual']}"
        )
    finally:
        conn.close()


if __name__ == "__main__":
    main()
