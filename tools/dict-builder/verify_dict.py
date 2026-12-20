#!/usr/bin/env python3
"""Contract and data-quality checker for the offline SQLite reference dictionary."""

from __future__ import annotations

import argparse
import json
import re
import sqlite3
import sys
from pathlib import Path
from typing import Any

# Ensure sibling imports work whether run as script or module
_SCRIPT_DIR = Path(__file__).resolve().parent
if str(_SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(_SCRIPT_DIR))

from morpheme_contract import (
    MORPHEME_EXPECTED_INDEXES,
    MORPHEME_EXPECTED_TABLES,
    MORPHEME_SCHEMA_VERSION,
    VALID_AFFIX_KINDS,
    validate_traditional_chinese,
    validate_word_morpheme_record,
)

VALID_POS_TAGS = {"動", "名", "形", "副", "介", "連", "代", "感", "片", "縮"}
VALID_RELATION_TYPES = {"pos_family", "synonym", "confusable"}

EXPECTED_TABLES: dict[str, set[str]] = {
    "entries": {
        "lemma",
        "ipa",
        "primary_pos",
        "zh_brief",
        "definitions_json",
        "examples_json",
        "inflections_json",
        "word_freq",
    },
    "inflections": {"form", "lemma", "form_label"},
    "relations": {"source_lemma", "target_lemma", "relation_type", "rank"},
    "metadata": {"key", "value"},
    **MORPHEME_EXPECTED_TABLES,
}

EXPECTED_INDEXES = {"idx_inflections_form", "idx_relations_source"} | MORPHEME_EXPECTED_INDEXES

REQUIRED_INFLECTION_LOOKUPS: list[tuple[str, str]] = [
    ("went", "go"),
    ("gone", "go"),
    ("running", "run"),
    ("reshaped", "reshape"),
    ("children", "child"),
    ("better", "good"),
]


def verify_database(db_path: Path) -> tuple[bool, list[str], dict[str, Any]]:
    """Verify schema, foreign keys, gloss coverage, inflections, and relation invariants."""
    errors: list[str] = []
    summary: dict[str, Any] = {}

    if not db_path.exists():
        return False, [f"Database file does not exist: {db_path}"], summary

    conn = sqlite3.connect(f"file:{db_path}?mode=ro", uri=True)
    try:
        # 1. SQLite integrity & foreign key checks
        integrity = conn.execute("PRAGMA integrity_check;").fetchone()
        if not integrity or integrity[0] != "ok":
            errors.append(f"PRAGMA integrity_check failed: {integrity}")

        fk_rows = conn.execute("PRAGMA foreign_key_check;").fetchall()
        if fk_rows:
            errors.append(f"PRAGMA foreign_key_check found {len(fk_rows)} violation(s): {fk_rows[:5]}")

        # 2. Schema tables, columns, and indexes
        tables = {
            row[0]
            for row in conn.execute(
                "SELECT name FROM sqlite_master WHERE type = 'table'"
            ).fetchall()
        }
        for tbl, req_cols in EXPECTED_TABLES.items():
            if tbl not in tables:
                errors.append(f"Missing required table: {tbl}")
                continue
            cols = {row[1] for row in conn.execute(f"PRAGMA table_info({tbl});").fetchall()}
            missing = req_cols - cols
            if missing:
                errors.append(f"Table '{tbl}' missing columns: {sorted(missing)}")

        indexes = {
            row[0]
            for row in conn.execute(
                "SELECT name FROM sqlite_master WHERE type = 'index'"
            ).fetchall()
        }
        missing_idx = EXPECTED_INDEXES - indexes
        if missing_idx:
            errors.append(f"Missing required indexes: {sorted(missing_idx)}")

        if errors:
            return False, errors, summary

        # 3. Metadata validation
        meta = dict(conn.execute("SELECT key, value FROM metadata").fetchall())
        if meta.get("schema_version") != MORPHEME_SCHEMA_VERSION:
            errors.append(
                f"Unexpected schema_version: {meta.get('schema_version')!r} (expected {MORPHEME_SCHEMA_VERSION!r})"
            )
        if meta.get("build_mode") not in {"sample", "full"}:
            errors.append(f"Unexpected build_mode: {meta.get('build_mode')!r}")
        if not meta.get("built_at"):
            errors.append("Missing metadata 'built_at'")

        entry_count = conn.execute("SELECT COUNT(*) FROM entries").fetchone()[0]
        if str(entry_count) != meta.get("entry_count"):
            errors.append(
                f"metadata.entry_count ({meta.get('entry_count')!r}) != actual entries ({entry_count})"
            )
        if entry_count == 0:
            errors.append("entries table is empty")

        try:
            licenses = json.loads(meta.get("licenses", "[]"))
            if not isinstance(licenses, list) or not licenses:
                errors.append("metadata.licenses must be a non-empty JSON array")
            else:
                has_morphemes_mit = any(
                    isinstance(lic, dict)
                    and "colingoldberg/morphemes" in str(lic.get("name", ""))
                    and str(lic.get("license", "")).strip().upper() == "MIT"
                    for lic in licenses
                )
                if not has_morphemes_mit:
                    errors.append(
                        "metadata.licenses missing required MIT attribution for 'colingoldberg/morphemes'"
                    )
        except json.JSONDecodeError as exc:
            errors.append(f"metadata.licenses invalid JSON: {exc}")

        # 4. 100% of entries have valid primary_pos, valid JSON payloads, and zh OR en gloss
        bad_entries: list[str] = []
        all_entry_lemmas: set[str] = set()
        valid_entry_lemmas: set[str] = set()
        zh_gloss_entries = 0
        for (
            lemma,
            primary_pos,
            zh_brief,
            defs_json,
            examples_json,
            infls_json,
        ) in conn.execute(
            """
            SELECT lemma, primary_pos, zh_brief, definitions_json, examples_json, inflections_json
            FROM entries
            """
        ):
            all_entry_lemmas.add(lemma)
            entry_ok = True
            if primary_pos not in VALID_POS_TAGS:
                bad_entries.append(f"{lemma}: invalid primary_pos {primary_pos!r}")
                entry_ok = False
            has_zh = bool(zh_brief and zh_brief.strip())
            has_en = False
            for field_name, raw in (
                ("definitions_json", defs_json),
                ("examples_json", examples_json),
                ("inflections_json", infls_json),
            ):
                try:
                    parsed = json.loads(raw)
                    if not isinstance(parsed, list):
                        bad_entries.append(f"{lemma}: {field_name} is not a JSON list")
                        entry_ok = False
                    elif field_name == "definitions_json":
                        if not parsed:
                            bad_entries.append(f"{lemma}: empty definitions_json")
                            entry_ok = False
                        else:
                            seen_pos: set[str] = set()
                            for d in parsed:
                                if not isinstance(d, dict) or not d.get("pos") or not (d.get("zh") or d.get("en")):
                                    bad_entries.append(f"{lemma}: definition missing pos or missing both zh and en")
                                    entry_ok = False
                                    break
                                d_pos = d["pos"]
                                if meta.get("build_mode") == "full" and d_pos in seen_pos:
                                    bad_entries.append(f"{lemma}: duplicate POS {d_pos!r} in definitions_json")
                                    entry_ok = False
                                    break
                                seen_pos.add(d_pos)
                                d_zh = str(d.get("zh") or "")
                                if d_zh:
                                    has_zh = True
                                    if re.search(r"([^\s/／；;]+)\s*[/／]\s*\1(?=$|[\s/／；;])", d_zh):
                                        bad_entries.append(f"{lemma}: duplicate slash gloss {d_zh!r}")
                                        entry_ok = False
                                        break
                                if d.get("en"):
                                    has_en = True
                except json.JSONDecodeError:
                    bad_entries.append(f"{lemma}: invalid JSON in {field_name}")
                    entry_ok = False

            if not (has_zh or has_en):
                bad_entries.append(f"{lemma}: missing both zh and en gloss")
                entry_ok = False
            if has_zh:
                zh_gloss_entries += 1
            if entry_ok:
                valid_entry_lemmas.add(lemma)

        if bad_entries:
            errors.append(f"Invalid entries ({len(bad_entries)}): {bad_entries[:5]}")

        # 5. Inflection reverse lookups & integrity
        inflection_count = conn.execute("SELECT COUNT(*) FROM inflections").fetchone()[0]
        empty_labels = conn.execute(
            "SELECT COUNT(*) FROM inflections WHERE TRIM(form_label) = ''"
        ).fetchone()[0]
        if empty_labels:
            errors.append(f"Found {empty_labels} inflections with empty form_label")

        for surface, expected_lemma in REQUIRED_INFLECTION_LOOKUPS:
            row = conn.execute(
                "SELECT lemma, form_label FROM inflections WHERE form = ? AND lemma = ?",
                (surface, expected_lemma),
            ).fetchone()
            if not row:
                errors.append(f"Missing required inflection lookup: {surface} -> {expected_lemma}")

        if "be" in valid_entry_lemmas:
            for form in ("am", "is", "are", "was", "were"):
                row = conn.execute(
                    "SELECT lemma FROM inflections WHERE form = ? AND lemma = 'be'",
                    (form,),
                ).fetchone()
                if not row:
                    errors.append(f"Missing required 'be' inflection lookup: {form} -> be")

        # 6. Relation invariants
        invalid_rel_types = conn.execute(
            """
            SELECT DISTINCT relation_type FROM relations
            WHERE relation_type NOT IN ('pos_family', 'synonym', 'confusable')
            """
        ).fetchall()
        if invalid_rel_types:
            errors.append(f"Invalid relation_type values: {invalid_rel_types}")

        self_loops = conn.execute(
            "SELECT source_lemma, relation_type FROM relations WHERE source_lemma = target_lemma"
        ).fetchall()
        if self_loops:
            errors.append(f"Found {len(self_loops)} self-loop relation(s): {self_loops[:5]}")

        # Every relation target MUST exist in entries with valid gloss and primary_pos
        bad_targets = [
            row
            for row in conn.execute(
                "SELECT source_lemma, target_lemma, relation_type FROM relations"
            ).fetchall()
            if row[1] not in valid_entry_lemmas
        ]
        if bad_targets:
            errors.append(
                f"Found {len(bad_targets)} relation target(s) missing valid entry/gloss: {bad_targets[:5]}"
            )

        # synonym <= 3 and confusable <= 3 per source_lemma
        for rel_type in ("synonym", "confusable"):
            over_limit = conn.execute(
                """
                SELECT source_lemma, COUNT(*) AS cnt
                FROM relations
                WHERE relation_type = ?
                GROUP BY source_lemma
                HAVING cnt > 3
                """,
                (rel_type,),
            ).fetchall()
            if over_limit:
                errors.append(
                    f"Relation '{rel_type}' exceeded max 3 for {len(over_limit)} word(s): {over_limit[:5]}"
                )

        # confusable must NEVER overlap with source_lemma or pos_family
        conf_overlap = conn.execute(
            """
            SELECT c.source_lemma, c.target_lemma
            FROM relations c
            JOIN relations p
              ON c.source_lemma = p.source_lemma
             AND c.target_lemma = p.target_lemma
            WHERE c.relation_type = 'confusable'
              AND p.relation_type = 'pos_family'
            """
        ).fetchall()
        if conf_overlap:
            errors.append(
                f"Found {len(conf_overlap)} confusable/pos_family overlap(s): {conf_overlap[:5]}"
            )

        rel_counts = dict(
            conn.execute(
                "SELECT relation_type, COUNT(*) FROM relations GROUP BY relation_type"
            ).fetchall()
        )

        # 7. Morpheme & word-root integrity, FK consistency, and Taiwan zh-TW quality
        roots_rows = conn.execute(
            """
            SELECT root_id, family_id, canonical_form, core_meaning_zh,
                   all_meanings_zh_json, explanation_zh
            FROM roots
            """
        ).fetchall()
        allomorph_rows = conn.execute(
            """
            SELECT allomorph_id, root_id, family_id, surface_form, is_canonical, note_zh
            FROM root_allomorphs
            """
        ).fetchall()
        affix_rows = conn.execute(
            """
            SELECT affix_id, kind, canonical_form, surface_forms_json,
                   core_meaning_zh, all_meanings_zh_json, explanation_zh,
                   categories_zh_json
            FROM affixes
            """
        ).fetchall()
        word_morpheme_rows = conn.execute(
            """
            SELECT lemma, classification, segments_json, primary_root_id,
                   primary_allomorph_id, root_ids_json, allomorph_ids_json, bridge_zh
            FROM word_morphemes
            """
        ).fetchall()

        if not roots_rows:
            errors.append("roots table is empty")
        if not allomorph_rows:
            errors.append("root_allomorphs table is empty")
        if not affix_rows:
            errors.append("affixes table is empty")
        if not word_morpheme_rows:
            errors.append("word_morphemes table is empty")

        root_family_map: dict[str, str] = {}
        bad_roots: list[str] = []
        for root_id, family_id, canonical_form, core_zh, all_zh_json, expl_zh in roots_rows:
            rid = str(root_id or "").strip()
            fid = str(family_id or "").strip()
            cform = str(canonical_form or "").strip()
            if not rid:
                bad_roots.append("root row missing root_id")
                continue
            root_family_map[rid] = fid
            if not fid:
                bad_roots.append(f"root[{rid}] missing family_id")
            if not cform:
                bad_roots.append(f"root[{rid}] missing canonical_form")
            bad_roots.extend(
                validate_traditional_chinese(core_zh, field_name=f"root[{rid}].core_meaning_zh")
            )
            bad_roots.extend(
                validate_traditional_chinese(expl_zh, field_name=f"root[{rid}].explanation_zh")
            )
            try:
                all_meanings = json.loads(all_zh_json)
                if not isinstance(all_meanings, list) or not all_meanings:
                    bad_roots.append(f"root[{rid}].all_meanings_zh_json must be a non-empty JSON list")
                else:
                    for m_idx, m in enumerate(all_meanings):
                        bad_roots.extend(
                            validate_traditional_chinese(
                                m, field_name=f"root[{rid}].all_meanings_zh[{m_idx}]"
                            )
                        )
            except json.JSONDecodeError:
                bad_roots.append(f"root[{rid}].all_meanings_zh_json is invalid JSON")

        if bad_roots:
            errors.append(f"Invalid roots ({len(bad_roots)}): {bad_roots[:10]}")

        allomorph_to_root: dict[str, str] = {}
        roots_with_allomorph: set[str] = set()
        bad_allomorphs: list[str] = []
        for aid, rid, fid, surface_form, _is_canonical, note_zh in allomorph_rows:
            aid_s = str(aid or "").strip()
            rid_s = str(rid or "").strip()
            fid_s = str(fid or "").strip()
            sform = str(surface_form or "").strip()
            if not aid_s:
                bad_allomorphs.append("root_allomorphs row missing allomorph_id")
                continue
            if rid_s not in root_family_map:
                bad_allomorphs.append(f"allomorph[{aid_s}] references missing root_id {rid_s!r}")
            else:
                allomorph_to_root[aid_s] = rid_s
                roots_with_allomorph.add(rid_s)
                if fid_s != root_family_map[rid_s]:
                    bad_allomorphs.append(
                        f"allomorph[{aid_s}] family_id {fid_s!r} != root[{rid_s}].family_id {root_family_map[rid_s]!r}"
                    )
            if not sform:
                bad_allomorphs.append(f"allomorph[{aid_s}] missing surface_form")
            if note_zh:
                bad_allomorphs.extend(
                    validate_traditional_chinese(
                        note_zh, field_name=f"allomorph[{aid_s}].note_zh", allow_empty=True
                    )
                )

        missing_allo_roots = sorted(set(root_family_map) - roots_with_allomorph)
        if missing_allo_roots:
            bad_allomorphs.append(
                f"roots missing allomorph entries ({len(missing_allo_roots)}): {missing_allo_roots[:5]}"
            )
        if bad_allomorphs:
            errors.append(f"Invalid root_allomorphs ({len(bad_allomorphs)}): {bad_allomorphs[:10]}")

        affix_kinds: dict[str, str] = {}
        bad_affixes: list[str] = []
        for af_id, kind, canonical_form, sforms_json, core_zh, all_zh_json, expl_zh, cats_zh_json in affix_rows:
            af_s = str(af_id or "").strip()
            kind_s = str(kind or "").strip()
            cform = str(canonical_form or "").strip()
            if not af_s:
                bad_affixes.append("affixes row missing affix_id")
                continue
            if kind_s not in VALID_AFFIX_KINDS:
                bad_affixes.append(f"affix[{af_s}] invalid kind {kind_s!r}")
            else:
                affix_kinds[af_s] = kind_s
            if not cform:
                bad_affixes.append(f"affix[{af_s}] missing canonical_form")
            try:
                sforms = json.loads(sforms_json)
                if not isinstance(sforms, list) or not sforms:
                    bad_affixes.append(f"affix[{af_s}].surface_forms_json must be a non-empty JSON list")
            except json.JSONDecodeError:
                bad_affixes.append(f"affix[{af_s}].surface_forms_json is invalid JSON")
            bad_affixes.extend(
                validate_traditional_chinese(core_zh, field_name=f"affix[{af_s}].core_meaning_zh")
            )
            bad_affixes.extend(
                validate_traditional_chinese(expl_zh, field_name=f"affix[{af_s}].explanation_zh")
            )
            try:
                all_meanings = json.loads(all_zh_json)
                if not isinstance(all_meanings, list) or not all_meanings:
                    bad_affixes.append(f"affix[{af_s}].all_meanings_zh_json must be a non-empty JSON list")
                else:
                    for m_idx, m in enumerate(all_meanings):
                        bad_affixes.extend(
                            validate_traditional_chinese(
                                m, field_name=f"affix[{af_s}].all_meanings_zh[{m_idx}]"
                            )
                        )
            except json.JSONDecodeError:
                bad_affixes.append(f"affix[{af_s}].all_meanings_zh_json is invalid JSON")
            try:
                cats = json.loads(cats_zh_json)
                if not isinstance(cats, list):
                    bad_affixes.append(f"affix[{af_s}].categories_zh_json must be a JSON list")
                else:
                    for c_idx, c in enumerate(cats):
                        bad_affixes.extend(
                            validate_traditional_chinese(
                                c, field_name=f"affix[{af_s}].categories_zh[{c_idx}]"
                            )
                        )
            except json.JSONDecodeError:
                bad_affixes.append(f"affix[{af_s}].categories_zh_json is invalid JSON")

        if bad_affixes:
            errors.append(f"Invalid affixes ({len(bad_affixes)}): {bad_affixes[:10]}")

        root_id_set = set(root_family_map)
        class_counts: dict[str, int] = {
            "decomposable": 0,
            "free_root": 0,
            "opaque_or_atomic": 0,
        }
        bad_word_morphemes: list[str] = []
        for (
            lemma,
            classification,
            segments_json,
            primary_root_id,
            primary_allomorph_id,
            root_ids_json,
            allomorph_ids_json,
            bridge_zh,
        ) in word_morpheme_rows:
            if lemma not in all_entry_lemmas:
                bad_word_morphemes.append(f"{lemma}: lemma missing from entries table")
            if classification in class_counts:
                class_counts[classification] += 1
            try:
                segments = json.loads(segments_json)
                rec_root_ids = json.loads(root_ids_json)
                rec_allomorph_ids = json.loads(allomorph_ids_json)
            except json.JSONDecodeError as exc:
                bad_word_morphemes.append(f"{lemma}: invalid morpheme JSON payload: {exc}")
                continue
            rec = {
                "lemma": lemma,
                "classification": classification,
                "segments": segments,
                "primary_root_id": primary_root_id,
                "primary_allomorph_id": primary_allomorph_id,
                "root_ids": rec_root_ids,
                "allomorph_ids": rec_allomorph_ids,
                "bridge_zh": bridge_zh,
            }
            bad_word_morphemes.extend(
                validate_word_morpheme_record(
                    rec,
                    root_ids=root_id_set,
                    allomorph_to_root=allomorph_to_root,
                    affix_kinds=affix_kinds,
                    check_zh=True,
                )
            )

        if bad_word_morphemes:
            errors.append(
                f"Invalid word_morphemes ({len(bad_word_morphemes)}): {bad_word_morphemes[:10]}"
            )

        summary = {
            "build_mode": meta.get("build_mode"),
            "schema_version": meta.get("schema_version"),
            "entries": entry_count,
            "zh_gloss_entries": zh_gloss_entries,
            "inflections": inflection_count,
            "relations": {
                "pos_family": rel_counts.get("pos_family", 0),
                "synonym": rel_counts.get("synonym", 0),
                "confusable": rel_counts.get("confusable", 0),
            },
            "morphemes": {
                "roots": len(roots_rows),
                "root_allomorphs": len(allomorph_rows),
                "affixes": len(affix_rows),
                "word_morphemes": len(word_morpheme_rows),
                "decomposable": class_counts["decomposable"],
                "free_root": class_counts["free_root"],
                "opaque_or_atomic": class_counts["opaque_or_atomic"],
            },
        }
    finally:
        conn.close()

    return len(errors) == 0, errors, summary


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Verify schema and quality contract of an offline reference SQLite dictionary."
    )
    parser.add_argument("--db", required=True, type=Path, help="Path to SQLite database to verify.")
    args = parser.parse_args(argv)

    ok, errors, summary = verify_database(args.db)
    if ok:
        rels = summary["relations"]
        morph = summary["morphemes"]
        print(
            f"[PASS] {args.db} verified successfully "
            f"(mode={summary['build_mode']}, schema=v{summary['schema_version']}, "
            f"entries={summary['entries']}, inflections={summary['inflections']}, "
            f"relations: pos_family={rels['pos_family']}, synonym={rels['synonym']}, confusable={rels['confusable']}, "
            f"morphemes: roots={morph['roots']}, allomorphs={morph['root_allomorphs']}, "
            f"affixes={morph['affixes']}, words={morph['word_morphemes']} "
            f"[decomposable={morph['decomposable']}, free_root={morph['free_root']}, opaque={morph['opaque_or_atomic']}])"
        )
        return 0

    print(f"[FAIL] {args.db} failed {len(errors)} check(s):", file=sys.stderr)
    for err in errors:
        print(f"  - {err}", file=sys.stderr)
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
