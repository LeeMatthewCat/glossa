"""End-to-end unit tests for the offline dictionary builder & contract verifier."""

from __future__ import annotations

import gzip
import json
import sqlite3
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

TOOL_DIR = Path(__file__).resolve().parent
if str(TOOL_DIR) not in sys.path:
    sys.path.insert(0, str(TOOL_DIR))

from build_dict import (
    SCHEMA_SQL,
    build_full_dictionary,
    build_sample_dictionary,
    damerau_levenshtein,
)
from morpheme_contract import (
    MORPHEMES_LICENSE_ENTRY,
    MORPHEME_SCHEMA_SQL,
    MORPHEME_SCHEMA_VERSION,
    find_simplified_chars,
    make_s2twp_converter,
    master_lookup_indexes,
    validate_master_data,
    validate_traditional_chinese,
    validate_word_morpheme_record,
)
from root_master import (
    build_master_from_morphemes,
    enrich_master_zh,
)
from root_scanner import (
    clean_etymology_text,
    extract_etymology_clues,
    generate_qa_report,
    run_scan,
    select_pilot_words,
)
from sample_data import (
    CORE_ENTRIES,
    GLOSSARY_ENTRIES,
    SAMPLE_ROOT_MASTER,
    SAMPLE_WORD_MORPHEMES,
)
from verify_dict import REQUIRED_INFLECTION_LOOKUPS, VALID_POS_TAGS, verify_database


def _build_minimal_valid_v2_db(db_path: Path) -> None:
    """Create a minimal, contract-valid schema v2 SQLite DB for isolated verifier tests."""
    conn = sqlite3.connect(str(db_path))
    try:
        conn.execute("PRAGMA foreign_keys = ON;")
        conn.executescript(SCHEMA_SQL)

        needed_lemmas = sorted(
            set(SAMPLE_WORD_MORPHEMES.keys())
            | {lemma for _, lemma in REQUIRED_INFLECTION_LOOKUPS}
        )
        for lemma in needed_lemmas:
            conn.execute(
                """
                INSERT INTO entries (
                    lemma, ipa, primary_pos, zh_brief,
                    definitions_json, examples_json, inflections_json, word_freq
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    lemma,
                    f"/{lemma}/",
                    "名",
                    "測試詞條",
                    json.dumps([{"pos": "名", "zh": "測試詞條", "en": "test entry"}], ensure_ascii=False),
                    json.dumps([{"en": f"Example for {lemma}.", "zh": "測試例句。"}], ensure_ascii=False),
                    "[]",
                    4.5,
                ),
            )

        for form, lemma in REQUIRED_INFLECTION_LOOKUPS:
            conn.execute(
                "INSERT INTO inflections (form, lemma, form_label) VALUES (?, ?, ?)",
                (form, lemma, "詞形變化"),
            )

        for root in SAMPLE_ROOT_MASTER["roots"]:
            conn.execute(
                """
                INSERT INTO roots (
                    root_id, family_id, canonical_form, origin,
                    core_meaning_zh, all_meanings_zh_json, explanation_zh,
                    meaning_en, etymology_note
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    root["root_id"],
                    root["family_id"],
                    root["canonical_form"],
                    root.get("origin", ""),
                    root["core_meaning_zh"],
                    json.dumps(root["all_meanings_zh"], ensure_ascii=False),
                    root["explanation_zh"],
                    root.get("meaning_en", ""),
                    root.get("etymology_note", ""),
                ),
            )

        for allo in SAMPLE_ROOT_MASTER["root_allomorphs"]:
            conn.execute(
                """
                INSERT INTO root_allomorphs (
                    allomorph_id, root_id, family_id, surface_form, is_canonical, note_zh
                ) VALUES (?, ?, ?, ?, ?, ?)
                """,
                (
                    allo["allomorph_id"],
                    allo["root_id"],
                    allo["family_id"],
                    allo["surface_form"],
                    1 if allo.get("is_canonical") else 0,
                    allo.get("note_zh", ""),
                ),
            )

        for affix in SAMPLE_ROOT_MASTER["affixes"]:
            conn.execute(
                """
                INSERT INTO affixes (
                    affix_id, kind, canonical_form, surface_forms_json, origin,
                    core_meaning_zh, all_meanings_zh_json, explanation_zh, meaning_en
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    affix["affix_id"],
                    affix["kind"],
                    affix["canonical_form"],
                    json.dumps(affix["surface_forms"], ensure_ascii=False),
                    affix.get("origin", ""),
                    affix["core_meaning_zh"],
                    json.dumps(affix["all_meanings_zh"], ensure_ascii=False),
                    affix["explanation_zh"],
                    affix.get("meaning_en", ""),
                ),
            )

        for lemma, rec in sorted(SAMPLE_WORD_MORPHEMES.items()):
            conn.execute(
                """
                INSERT INTO word_morphemes (
                    lemma, classification, segments_json, primary_root_id,
                    primary_allomorph_id, root_ids_json, allomorph_ids_json, bridge_zh
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    lemma,
                    rec["classification"],
                    json.dumps(rec["segments"], ensure_ascii=False),
                    rec["primary_root_id"],
                    rec["primary_allomorph_id"],
                    json.dumps(rec["root_ids"], ensure_ascii=False),
                    json.dumps(rec["allomorph_ids"], ensure_ascii=False),
                    rec["bridge_zh"],
                ),
            )

        licenses = [
            {"name": "Curated Sample", "license": "CC BY-SA 4.0"},
            MORPHEMES_LICENSE_ENTRY,
        ]
        conn.executemany(
            "INSERT INTO metadata (key, value) VALUES (?, ?)",
            [
                ("schema_version", MORPHEME_SCHEMA_VERSION),
                ("build_mode", "sample"),
                ("built_at", "2026-01-01T00:00:00+00:00"),
                ("entry_count", str(len(needed_lemmas))),
                ("licenses", json.dumps(licenses, ensure_ascii=False)),
            ],
        )
        conn.commit()
    finally:
        conn.close()


def _make_synthetic_kaikki_records() -> list[dict]:
    """Synthetic Kaikki.org English Wiktionary JSONL records covering all pipeline paths."""
    return [
        {
            "lang_code": "en",
            "word": "adapt",
            "pos": "verb",
            "sounds": [{"ipa": "/əˈdæpt/", "tags": ["US"]}],
            "senses": [
                {
                    "glosses": ["to adjust to new conditions"],
                    "examples": [{"text": "Species adapt quickly to climate shifts."}],
                }
            ],
            "translations": [
                {"lang_code": "zh", "word": "适应"},
                {"lang_code": "zh", "word": "调整"},
            ],
            "forms": [
                {"form": "adapts", "tags": ["third-person", "singular"]},
                {"form": "adapted", "tags": ["past"]},
                {"form": "adapted", "tags": ["past", "participle"]},
                {"form": "adapting", "tags": ["present", "participle"]},
            ],
            "derived": [
                {"word": "adaptation"},
                {"word": "adaptive"},
                {"word": "adaptable"},
            ],
            "synonyms": [
                {"word": "adjust"},
                {"word": "modify"},
                {"word": "alter"},
                {"word": "reshape"},
                {"word": "shift"},
            ],
        },
        {
            "lang_code": "en",
            "word": "adaptation",
            "pos": "noun",
            "sounds": [{"ipa": "/ˌædæpˈteɪʃən/"}],
            "senses": [{"glosses": ["the process of adapting"]}],
            "translations": [{"lang_code": "zh-tw", "word": "適應"}],
            "forms": [{"form": "adaptations", "tags": ["plural"]}],
        },
        {
            "lang_code": "en",
            "word": "adaptive",
            "pos": "adj",
            "sounds": [{"ipa": "/əˈdæptɪv/"}],
            "senses": [{"glosses": ["capable of adapting"]}],
            "translations": [{"lang_code": "zh", "word": "适应的"}],
        },
        {
            "lang_code": "en",
            "word": "adaptable",
            "pos": "adj",
            "sounds": [{"ipa": "/əˈdæptəbl/"}],
            "senses": [{"glosses": ["able to adapt easily"]}],
            "translations": [{"lang_code": "zh", "word": "可适应的"}],
        },
        {
            "lang_code": "en",
            "word": "adopt",
            "pos": "verb",
            "sounds": [{"ipa": "/əˈdɒpt/"}],
            "senses": [{"glosses": ["to take up or start to use"]}],
            "translations": [{"lang_code": "zh", "word": "采用"}],
            "forms": [
                {"form": "adopted", "tags": ["past"]},
                {"form": "adopting", "tags": ["present", "participle"]},
            ],
        },
        {
            "lang_code": "en",
            "word": "adept",
            "pos": "adj",
            "sounds": [{"ipa": "/əˈdept/"}],
            "senses": [{"glosses": ["very skilled or proficient"]}],
            "translations": [{"lang_code": "zh", "word": "熟练的"}],
        },
        {
            "lang_code": "en",
            "word": "adjust",
            "pos": "verb",
            "sounds": [{"ipa": "/əˈdʒʌst/"}],
            "senses": [{"glosses": ["alter slightly to achieve a fit"]}],
            "translations": [{"lang_code": "zh", "word": "调整"}],
        },
        {
            "lang_code": "en",
            "word": "modify",
            "pos": "verb",
            "sounds": [{"ipa": "/ˈmɒdɪfaɪ/"}],
            "senses": [{"glosses": ["make partial changes"]}],
            "translations": [{"lang_code": "zh", "word": "修改"}],
        },
        {
            "lang_code": "en",
            "word": "alter",
            "pos": "verb",
            "sounds": [{"ipa": "/ˈɔːltər/"}],
            "senses": [{"glosses": ["change in character or composition"]}],
            "translations": [{"lang_code": "zh", "word": "改变"}],
        },
        {
            "lang_code": "en",
            "word": "shift",
            "pos": "noun",
            "sounds": [{"ipa": "/ʃɪft/"}],
            "senses": [{"glosses": ["a change in direction or position"]}],
            "translations": [{"lang_code": "zh", "word": "转变"}],
        },
        {
            "lang_code": "en",
            "word": "go",
            "pos": "verb",
            "sounds": [{"ipa": "/ɡoʊ/"}],
            "senses": [{"glosses": ["move from one place to another"]}],
            "translations": [{"lang_code": "zh-hant", "word": "去"}],
            "forms": [
                {"form": "goes", "tags": ["third-person", "singular"]},
                {"form": "going", "tags": ["present", "participle"]},
                {"form": "gone", "tags": ["past", "participle"]},
            ],
        },
        # Separate form-of record to test Kaikki form_of reverse inflection extraction
        {
            "lang_code": "en",
            "word": "went",
            "pos": "verb",
            "senses": [
                {
                    "tags": ["form-of", "past"],
                    "form_of": [{"word": "go"}],
                    "glosses": ["simple past of go"],
                }
            ],
        },
        {
            "lang_code": "en",
            "word": "run",
            "pos": "verb",
            "sounds": [{"ipa": "/rʌn/"}],
            "senses": [{"glosses": ["move swiftly on foot; operate"]}],
            "translations": [{"lang_code": "zh", "word": "跑"}],
            "forms": [
                {"form": "ran", "tags": ["past"]},
                {"form": "running", "tags": ["present", "participle"]},
            ],
        },
        {
            "lang_code": "en",
            "word": "reshape",
            "pos": "verb",
            "sounds": [{"ipa": "/ˌriːˈʃeɪp/"}],
            "senses": [{"glosses": ["shape again or differently"]}],
            "translations": [{"lang_code": "zh", "word": "重塑"}],
            "forms": [
                {"form": "reshaped", "tags": ["past"]},
                {"form": "reshaping", "tags": ["present", "participle"]},
            ],
        },
        {
            "lang_code": "en",
            "word": "child",
            "pos": "noun",
            "sounds": [{"ipa": "/tʃaɪld/"}],
            "senses": [{"glosses": ["a young human being"]}],
            "translations": [{"lang_code": "zh", "word": "孩童"}],
            "forms": [{"form": "children", "tags": ["plural"]}],
        },
        {
            "lang_code": "en",
            "word": "good",
            "pos": "adj",
            "sounds": [{"ipa": "/ɡʊd/"}],
            "senses": [{"glosses": ["of high quality"]}],
            "translations": [{"lang_code": "zh", "word": "好的"}],
            "forms": [
                {"form": "better", "tags": ["comparative"]},
                {"form": "best", "tags": ["superlative"]},
            ],
        },
        {
            "lang_code": "en",
            "word": "transformer",
            "pos": "noun",
            "sounds": [{"ipa": "/trænsˈfɔːrmər/"}],
            "senses": [{"glosses": ["electrical device that transfers energy"]}],
            "translations": [{"lang_code": "zh-cn", "word": "变压器"}],
            "forms": [{"form": "transformers", "tags": ["plural"]}],
        },
        {
            "lang_code": "en",
            "word": "software",
            "pos": "noun",
            "sounds": [{"ipa": "/ˈsɒftwer/"}],
            "senses": [{"glosses": ["computer programs"]}],
            "translations": [{"lang_code": "zh-cn", "word": "软件"}],
        },
        # Entry without Chinese in en-Kaikki, supplemented by zh-Wiktionary
        {
            "lang_code": "en",
            "word": "hospital",
            "pos": "noun",
            "sounds": [{"ipa": "/ˈhɑːspɪtəl/"}],
            "senses": [{"glosses": ["a health care institution"]}],
        },
        # Entry without any Chinese translation in either source -> kept with English gloss fallback
        {
            "lang_code": "en",
            "word": "untranslatedword",
            "pos": "noun",
            "sounds": [{"ipa": "/ˌʌntrænsˈleɪtɪdwɜːrd/"}],
            "senses": [{"glosses": ["something with no zh translation"]}],
        },
        # Single-letter words ("a", "I"), hyphenated compound, contraction, phrasal verb, idiom
        {
            "lang_code": "en",
            "word": "a",
            "pos": "article",
            "sounds": [{"ipa": "/ə/"}],
            "senses": [{"glosses": ["indefinite article"]}],
            "translations": [{"lang_code": "zh-tw", "word": "一個"}],
        },
        {
            "lang_code": "en",
            "word": "I",
            "pos": "pron",
            "sounds": [{"ipa": "/aɪ/"}],
            "senses": [{"glosses": ["first-person singular pronoun"]}],
            "translations": [{"lang_code": "zh-tw", "word": "我"}],
        },
        {
            "lang_code": "en",
            "word": "well-known",
            "pos": "adj",
            "sounds": [{"ipa": "/ˌwelˈnoʊn/"}],
            "senses": [{"glosses": ["known widely"]}],
            "translations": [{"lang_code": "zh-tw", "word": "眾所周知的"}],
        },
        {
            "lang_code": "en",
            "word": "don't",
            "pos": "contraction",
            "sounds": [{"ipa": "/doʊnt/"}],
            "senses": [{"glosses": ["contraction of do not"]}],
            "translations": [{"lang_code": "zh-tw", "word": "不要；不"}],
        },
        {
            "lang_code": "en",
            "word": "give up",
            "pos": "verb",
            "senses": [{"glosses": ["to surrender or stop trying"]}],
            "translations": [{"lang_code": "zh-tw", "word": "放棄"}],
        },
        {
            "lang_code": "en",
            "word": "piece of cake",
            "pos": "phrase",
            "senses": [{"tags": ["idiomatic"], "glosses": ["something very easy"]}],
            "translations": [{"lang_code": "zh-tw", "word": "小菜一碟"}],
        },
        # Plain multi-word noun (not verb/idiom) should NOT pollute phrase entries
        {
            "lang_code": "en",
            "word": "blue wooden table",
            "pos": "noun",
            "senses": [{"glosses": ["a table painted blue"]}],
            "translations": [{"lang_code": "zh-tw", "word": "藍色木桌"}],
        },
        # Multi-POS word: noun first, then verb -> must generate both noun and verb inflections
        {
            "lang_code": "en",
            "word": "record",
            "pos": "noun",
            "sounds": [{"ipa": "/ˈrekərd/"}],
            "senses": [{"glosses": ["a written account"]}],
            "translations": [{"lang_code": "zh-tw", "word": "紀錄"}],
        },
        {
            "lang_code": "en",
            "word": "record",
            "pos": "verb",
            "sounds": [{"ipa": "/rɪˈkɔːrd/"}],
            "senses": [{"glosses": ["to set down in writing or sound"]}],
            "translations": [{"lang_code": "zh-tw", "word": "記錄"}],
        },
        # Verb 'be' must get am/is/are/was/were/been/being reverse lookups
        {
            "lang_code": "en",
            "word": "be",
            "pos": "verb",
            "sounds": [{"ipa": "/biː/"}],
            "senses": [{"glosses": ["to exist or occupy a state"]}],
            "translations": [{"lang_code": "zh-tw", "word": "是；存在"}],
        },
    ]


def _make_synthetic_zh_wiktionary_records() -> list[dict]:
    """Synthetic Chinese Wiktionary JSONL records supplementing English lemmas."""
    return [
        {
            "lang_code": "en",
            "word": "hospital",
            "pos": "noun",
            "senses": [{"glosses": ["医院；医疗机构"]}],
        },
        {
            "lang_code": "zh",
            "word": "醫院",
            "pos": "noun",
            "senses": [{"glosses": ["non-English entry to ignore"]}],
        },
    ]


class TestDictBuilderPipeline(unittest.TestCase):
    def test_damerau_levenshtein(self) -> None:
        self.assertEqual(damerau_levenshtein("adapt", "adopt"), 1)
        self.assertEqual(damerau_levenshtein("adapt", "adept"), 1)
        self.assertEqual(damerau_levenshtein("form", "from"), 1)  # transposition
        self.assertEqual(damerau_levenshtein("adapt", "adapt"), 0)

    def test_sample_mode_build_and_verify(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            db_path = Path(tmp) / "sample_reference.sqlite"
            stats = build_sample_dictionary(db_path)

            self.assertGreaterEqual(stats["entries"], 150)
            ok, errors, summary = verify_database(db_path)
            self.assertTrue(ok, f"Verification failed: {errors}")
            self.assertEqual(summary["build_mode"], "sample")
            self.assertEqual(summary["schema_version"], MORPHEME_SCHEMA_VERSION)
            self.assertGreater(summary["morphemes"]["word_morphemes"], 0)

            conn = sqlite3.connect(str(db_path))
            try:
                # Verify adapt pos_family and confusables
                pos_fam = {
                    r[0]
                    for r in conn.execute(
                        "SELECT target_lemma FROM relations WHERE source_lemma='adapt' AND relation_type='pos_family'"
                    )
                }
                self.assertTrue({"adaptation", "adaptive", "adaptable", "adaptability"}.issubset(pos_fam))

                confs = {
                    r[0]
                    for r in conn.execute(
                        "SELECT target_lemma FROM relations WHERE source_lemma='adapt' AND relation_type='confusable'"
                    )
                }
                self.assertIn("adopt", confs)
                self.assertIn("adept", confs)
                self.assertTrue(confs.isdisjoint(pos_fam))

                # Verify key required lemmas exist with Traditional Chinese gloss
                for word in (
                    "transformer",
                    "reshape",
                    "vocabulary",
                    "cognitive",
                    "empirical",
                    "hypothesis",
                    "criterion",
                    "phenomenon",
                ):
                    row = conn.execute(
                        "SELECT primary_pos, zh_brief FROM entries WHERE lemma = ?", (word,)
                    ).fetchone()
                    self.assertIsNotNone(row, f"Missing required sample lemma: {word}")
                    self.assertTrue(row[0] and row[1])
            finally:
                conn.close()

    def test_full_mode_kaikki_pipeline_end_to_end(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)
            jsonl_gz = tmp_dir / "synthetic_kaikki.jsonl.gz"
            with gzip.open(jsonl_gz, "wt", encoding="utf-8") as f:
                for rec in _make_synthetic_kaikki_records():
                    f.write(json.dumps(rec, ensure_ascii=False) + "\n")

            zh_jsonl_gz = tmp_dir / "synthetic_zh_wikt.jsonl.gz"
            with gzip.open(zh_jsonl_gz, "wt", encoding="utf-8") as f:
                for rec in _make_synthetic_zh_wiktionary_records():
                    f.write(json.dumps(rec, ensure_ascii=False) + "\n")

            db_path = tmp_dir / "full_reference.sqlite"
            stats = build_full_dictionary(
                output_path=db_path,
                kaikki_jsonl=jsonl_gz,
                zh_kaikki_jsonl=zh_jsonl_gz,
                max_entries=100,
                min_freq=0.0,
                omw_cmn_by_pos={},
            )
            self.assertEqual(stats["entries"], 27)

            # Verify via Python API AND subprocess CLI
            ok, errors, summary = verify_database(db_path)
            self.assertTrue(ok, f"Full pipeline DB failed verify: {errors}")
            self.assertEqual(summary["build_mode"], "full")

            proc = subprocess.run(
                [sys.executable, str(TOOL_DIR / "verify_dict.py"), "--db", str(db_path)],
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertEqual(proc.returncode, 0, f"verify_dict.py CLI failed: {proc.stderr}")
            self.assertIn("[PASS]", proc.stdout)

            conn = sqlite3.connect(str(db_path))
            try:
                # OpenCC s2twp conversion checks
                sw_zh = conn.execute("SELECT zh_brief FROM entries WHERE lemma='software'").fetchone()[0]
                self.assertEqual(sw_zh, "軟體")

                tr_zh = conn.execute("SELECT zh_brief FROM entries WHERE lemma='transformer'").fetchone()[0]
                self.assertEqual(tr_zh, "變壓器")

                ad_zh = conn.execute("SELECT zh_brief FROM entries WHERE lemma='adapt'").fetchone()[0]
                self.assertIn("適應", ad_zh)

                # Supplemented from Chinese Wiktionary (zh-extract)
                hosp_zh = conn.execute("SELECT zh_brief FROM entries WHERE lemma='hospital'").fetchone()[0]
                self.assertTrue(hosp_zh and ("醫院" in hosp_zh or "医院" in hosp_zh))

                # Untranslated entry is KEPT with English gloss fallback (not dropped!)
                untrans = conn.execute(
                    "SELECT zh_brief, definitions_json FROM entries WHERE lemma='untranslatedword'"
                ).fetchone()
                self.assertIsNotNone(untrans)
                self.assertEqual(untrans[0], "")
                untrans_defs = json.loads(untrans[1])
                self.assertIn("no zh translation", untrans_defs[0]["en"])

                # Relaxed lemma checks: single-letter, hyphenated, contraction, phrasal verb, idiom
                for expected_lemma in ("a", "i", "well-known", "don't", "give up", "piece of cake"):
                    row = conn.execute("SELECT lemma, zh_brief FROM entries WHERE lemma=?", (expected_lemma,)).fetchone()
                    self.assertIsNotNone(row, f"Missing relaxed lemma: {expected_lemma}")
                # Plain multi-word noun is NOT added
                self.assertIsNone(
                    conn.execute("SELECT lemma FROM entries WHERE lemma='blue wooden table'").fetchone()
                )

                # Multi-POS inflections for 'record' (noun + verb)
                for form in ("records", "recorded", "recording"):
                    r = conn.execute("SELECT lemma FROM inflections WHERE form=? AND lemma='record'", (form,)).fetchone()
                    self.assertIsNotNone(r, f"Missing multi-POS inflection {form} -> record")

                # 'be' verb irregular forms
                for form in ("am", "is", "are", "was", "were", "been", "being"):
                    r = conn.execute("SELECT lemma FROM inflections WHERE form=? AND lemma='be'", (form,)).fetchone()
                    self.assertIsNotNone(r, f"Missing 'be' inflection {form} -> be")

                # Licenses metadata includes Chinese Wiktionary
                licenses = json.loads(
                    conn.execute("SELECT value FROM metadata WHERE key='licenses'").fetchone()[0]
                )
                self.assertTrue(
                    any("Chinese Wiktionary" in lic["name"] or "中文維基詞典" in lic["name"] for lic in licenses),
                    f"Missing Chinese Wiktionary license in: {licenses}",
                )

                # Synonyms capped at 3 even though Kaikki provided 5
                syn_count = conn.execute(
                    "SELECT COUNT(*) FROM relations WHERE source_lemma='adapt' AND relation_type='synonym'"
                ).fetchone()[0]
                self.assertEqual(syn_count, 3)

                # Confusables include adopt & adept and exclude pos_family
                confs = {
                    r[0]
                    for r in conn.execute(
                        "SELECT target_lemma FROM relations WHERE source_lemma='adapt' AND relation_type='confusable'"
                    )
                }
                self.assertIn("adopt", confs)
                self.assertIn("adept", confs)
                self.assertNotIn("adaptation", confs)
                self.assertNotIn("adaptive", confs)

                # form_of reverse lookup ('went' -> 'go') extracted cleanly
                went_row = conn.execute(
                    "SELECT lemma, form_label FROM inflections WHERE form='went'"
                ).fetchone()
                self.assertEqual(went_row, ("go", "過去式"))
            finally:
                conn.close()

    def test_verify_dict_rejects_contract_violations(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            db_path = Path(tmp) / "broken.sqlite"
            build_sample_dictionary(db_path)

            conn = sqlite3.connect(str(db_path))
            try:
                # Inject a confusable overlapping pos_family AND an empty zh_brief
                conn.execute(
                    """
                    INSERT OR REPLACE INTO relations (source_lemma, target_lemma, relation_type, rank)
                    VALUES ('adapt', 'adaptation', 'confusable', 99)
                    """
                )
                conn.execute("UPDATE entries SET zh_brief = '', definitions_json = '[{\"pos\":\"名\",\"zh\":\"\",\"en\":\"\"}]' WHERE lemma = 'altar'")
                conn.commit()
            finally:
                conn.close()

            ok, errors, _ = verify_database(db_path)
            self.assertFalse(ok)
            joined = "\n".join(errors)
            self.assertIn("confusable/pos_family overlap", joined)
            self.assertIn("missing both zh and en", joined)

    def test_issue15_chinese_quality_alignment_dedup_and_archaic_filters(self) -> None:
        """#15: no X /X dupes, no Cantonese/dialects, per-sense EN-ZH alignment, merged POS, no archaic forms/examples."""
        kaikki_records = [
            # 1. Duplicate slash + Cantonese + archaic forms & examples
            {
                "lang_code": "en",
                "word": "take",
                "pos": "verb",
                "sounds": [{"ipa": "/teɪk/", "tags": ["US"]}],
                "senses": [
                    {
                        "glosses": ["To get into one's hands, possession, or control."],
                        "examples": [
                            {"text": "All theſe Ceremonies thus being performed; the Prince taketh a torch."},
                            {"text": "Please take a seat by the window."},
                        ],
                    }
                ],
                "translations": [
                    {"lang_code": "yue", "lang": "Chinese Cantonese", "word": "攞 /𫽋", "sense": "to get into one's hands"},
                    {"lang_code": "dng", "lang": "Chinese", "tags": ["Dungan"], "word": "на", "sense": "to get into one's hands"},
                    {"lang_code": "cmn", "lang": "Chinese Mandarin", "word": "拿 /拿", "sense": "to get into one's hands"},
                    {"lang_code": "cmn", "lang": "Chinese Mandarin", "word": "取", "sense": "to get into one's hands"},
                ],
                "forms": [
                    {"form": "takes", "tags": ["third-person", "singular"]},
                    {"form": "took", "tags": ["past"]},
                    {"form": "taken", "tags": ["past", "participle"]},
                    {"form": "taking", "tags": ["present", "participle"]},
                    {"form": "taketh", "tags": ["archaic", "third-person", "singular"]},
                    {"form": "tookest", "tags": ["obsolete", "past"]},
                ],
            },
            # 2. Duplicate slash after OpenCC s2twp conversion
            {
                "lang_code": "en",
                "word": "absolute",
                "pos": "adj",
                "sounds": [{"ipa": "/ˈæbsəluːt/"}],
                "senses": [{"glosses": ["Complete; not limited."]}],
                "translations": [
                    {"lang_code": "cmn", "lang": "Chinese Mandarin", "word": "絕對的 /绝对的"},
                    {"lang_code": "cmn", "lang": "Chinese Mandarin", "word": "完全的 /完全的"},
                ],
            },
            # 3. Per-sense EN/ZH alignment (`critical` adj sense[2] has zh, sense[0] does not)
            {
                "lang_code": "en",
                "word": "critical",
                "pos": "adj",
                "sounds": [{"ipa": "/ˈkrɪtɪkəl/"}],
                "senses": [
                    {"glosses": ["Inclined to find fault or criticize."]},
                    {"glosses": ["Pertaining to a crisis."]},
                    {
                        "glosses": ["Extremely important."],
                        "translations": [{"lang_code": "cmn", "word": "关键的"}],
                    },
                ],
            },
            {
                "lang_code": "en",
                "word": "critical",
                "pos": "noun",
                "senses": [{"glosses": ["A critical value, factor, etc."]}],
            },
            # 4. Obscure late sense must NOT hijack primary sense (`run` noun & `set up` verb), and adj must NOT borrow verb zh
            {
                "lang_code": "en",
                "word": "run",
                "pos": "verb",
                "sounds": [{"ipa": "/rʌn/"}],
                "senses": [{"glosses": ["To move swiftly."]}],
                "translations": [
                    {"lang_code": "yue", "lang": "Chinese Cantonese", "word": "走", "sense": "to move quickly"},
                    {"lang_code": "cmn", "lang": "Chinese Mandarin", "word": "跑", "sense": "to move quickly"},
                ],
                "forms": [
                    {"form": "ran", "tags": ["past"]},
                    {"form": "running", "tags": ["present", "participle"]},
                    {"form": "runneth", "tags": ["archaic", "third-person", "singular"]},
                    {"form": "yronne", "tags": ["obsolete", "past", "participle"]},
                ],
            },
            {
                "lang_code": "en",
                "word": "run",
                "pos": "noun",
                "senses": [
                    {"glosses": ["Act or instance of running."]},
                    {"glosses": ["Act of hurrying."]},
                    {"glosses": ["A pleasure trip."]},
                    {"glosses": ["Flight or fleeing."]},
                    {
                        "glosses": ["A ladder in stockings."],
                        "translations": [{"lang_code": "cmn", "word": "拉絲 /拉丝"}],
                    },
                ],
            },
            {
                "lang_code": "en",
                "word": "run",
                "pos": "adj",
                "senses": [{"glosses": ["In a liquid state; melted."]}],
            },
            {
                "lang_code": "en",
                "word": "set up",
                "pos": "verb",
                "senses": [
                    {"glosses": ["To make ready for use."]},
                    {"glosses": ["To arrange logically."]},
                    {"glosses": ["To cause to happen."]},
                    {
                        "glosses": ["To trap or ensnare."],
                        "translations": [{"lang_code": "cmn", "word": "下套"}, {"lang_code": "cmn", "word": "誣陷 /诬陷"}],
                    },
                ],
            },
            # 5. Duplicate POS across two etymologies must merge into a single POS row
            {
                "lang_code": "en",
                "word": "bank",
                "pos": "noun",
                "sounds": [{"ipa": "/bæŋk/"}],
                "senses": [{"glosses": ["An institution where money is kept."]}],
                "translations": [{"lang_code": "cmn", "word": "銀行 /银行"}],
            },
            {
                "lang_code": "en",
                "word": "bank",
                "pos": "noun",
                "senses": [{"glosses": ["The edge of a river."]}],
                "translations": [{"lang_code": "cmn", "word": "河岸"}],
            },
            # 6. Required baseline words for verify_database
            *_make_synthetic_kaikki_records(),
        ]
        zh_records = [
            {
                "lang_code": "en",
                "word": "run",
                "pos": "noun",
                "senses": [{"glosses": ["奔跑；測試"]}],
            },
        ]

        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)
            jsonl_gz = tmp_dir / "kaikki.jsonl.gz"
            zh_gz = tmp_dir / "zh.jsonl.gz"
            with gzip.open(jsonl_gz, "wt", encoding="utf-8") as f:
                for rec in kaikki_records:
                    f.write(json.dumps(rec, ensure_ascii=False) + "\n")
            with gzip.open(zh_gz, "wt", encoding="utf-8") as f:
                for rec in zh_records:
                    f.write(json.dumps(rec, ensure_ascii=False) + "\n")

            db_path = tmp_dir / "clean.sqlite"
            build_full_dictionary(
                output_path=db_path,
                kaikki_jsonl=jsonl_gz,
                zh_kaikki_jsonl=zh_gz,
                max_entries=100,
                min_freq=0.0,
                omw_cmn_by_pos={},
            )

            ok, errors, _ = verify_database(db_path)
            self.assertTrue(ok, f"verify_database failed: {errors}")

            conn = sqlite3.connect(str(db_path))
            try:
                # 1. take: no Cantonese '攞', no dup slash, no archaic example or forms
                take_row = conn.execute(
                    "SELECT zh_brief, definitions_json, examples_json, inflections_json FROM entries WHERE lemma='take'"
                ).fetchone()
                self.assertNotIn("攞", take_row[0])
                self.assertNotIn("/", take_row[0])
                self.assertIn("拿", take_row[0])
                take_examples = json.loads(take_row[2])
                self.assertTrue(all("ſ" not in ex["en"] and "taketh" not in ex["en"] for ex in take_examples))
                self.assertTrue(any("take a seat" in ex["en"] for ex in take_examples))
                take_infls = {i["form"] for i in json.loads(take_row[3])}
                self.assertNotIn("taketh", take_infls)
                self.assertNotIn("tookest", take_infls)
                self.assertIn("took", take_infls)

                # 2. absolute: no "絕對的 /絕對的"
                abs_zh = conn.execute("SELECT zh_brief FROM entries WHERE lemma='absolute'").fetchone()[0]
                self.assertEqual(abs_zh, "絕對的；完全的")

                # 3. critical: adj zh='關鍵的' aligned with en='Extremely important.', noun zh='' (not borrowed!)
                crit_defs = json.loads(
                    conn.execute("SELECT definitions_json FROM entries WHERE lemma='critical'").fetchone()[0]
                )
                crit_by_pos = {d["pos"]: d for d in crit_defs}
                self.assertEqual(crit_by_pos["形"]["zh"], "關鍵的")
                self.assertEqual(crit_by_pos["形"]["en"], "Extremely important.")
                self.assertEqual(crit_by_pos["名"]["zh"], "")

                # 4. run: verb has '跑' not Cantonese '走'; noun does NOT have '拉絲'; adj does NOT borrow verb/noun zh; no archaic forms
                run_row = conn.execute(
                    "SELECT definitions_json, inflections_json FROM entries WHERE lemma='run'"
                ).fetchone()
                run_by_pos = {d["pos"]: d for d in json.loads(run_row[0])}
                self.assertNotIn("走", run_by_pos["動"]["zh"])
                self.assertIn("跑", run_by_pos["動"]["zh"])
                self.assertNotIn("拉絲", run_by_pos["名"]["zh"])
                self.assertEqual(run_by_pos["形"]["zh"], "")
                run_infls = {i["form"] for i in json.loads(run_row[1])}
                self.assertNotIn("runneth", run_infls)
                self.assertNotIn("yronne", run_infls)

                # 5. set up: sense[3] '下套；誣陷' must NOT hijack sense[0] 'To make ready for use.'
                setup_defs = json.loads(
                    conn.execute("SELECT definitions_json FROM entries WHERE lemma='set up'").fetchone()[0]
                )
                self.assertNotIn("下套", setup_defs[0]["zh"])
                self.assertNotIn("誣陷", setup_defs[0]["zh"])

                # 6. bank: merged into a single 名 row (no duplicate POS)
                bank_defs = json.loads(
                    conn.execute("SELECT definitions_json FROM entries WHERE lemma='bank'").fetchone()[0]
                )
                self.assertEqual([d["pos"] for d in bank_defs], ["名"])
                self.assertIn("銀行", bank_defs[0]["zh"])
            finally:
                conn.close()

    def test_issue17_pure_inflections_dropped_and_independent_inflections_linked(self) -> None:
        """#17: Chinese-less grammatical inflections do not occupy standalone slots; meaningful inflections stay and keep reverse links."""
        kaikki_records = [
            {
                "lang_code": "en",
                "word": "walk",
                "pos": "verb",
                "sounds": [{"ipa": "/wɔːk/"}],
                "senses": [{"glosses": ["To move on the feet."]}],
                "translations": [{"lang_code": "cmn", "word": "走路；散步"}],
                "forms": [
                    {"form": "walks", "tags": ["third-person", "singular"]},
                    {"form": "walked", "tags": ["past"]},
                    {"form": "walking", "tags": ["present", "participle"]},
                ],
            },
            # 'walked' has an obscure Chinese-less adj sense AND a form-of verb sense -> must NOT take a standalone slot!
            {
                "lang_code": "en",
                "word": "walked",
                "pos": "verb",
                "senses": [{"tags": ["form-of", "past"], "form_of": [{"word": "walk"}], "glosses": ["past of walk"]}],
            },
            {
                "lang_code": "en",
                "word": "walked",
                "pos": "adj",
                "senses": [{"glosses": ["Having been walked."]}],
            },
            {
                "lang_code": "en",
                "word": "day",
                "pos": "noun",
                "sounds": [{"ipa": "/deɪ/"}],
                "senses": [{"glosses": ["A period of 24 hours."]}],
                "translations": [{"lang_code": "cmn", "word": "天；日子"}],
                "forms": [{"form": "days", "tags": ["plural"]}],
            },
            # 'days' has a Chinese-less sense + plural of day -> must NOT take a standalone slot!
            {
                "lang_code": "en",
                "word": "days",
                "pos": "noun",
                "senses": [
                    {"tags": ["form-of", "plural"], "form_of": [{"word": "day"}], "glosses": ["plural of day"]},
                    {"glosses": ["A particular time or period of vague extent."]},
                ],
            },
            {
                "lang_code": "en",
                "word": "build",
                "pos": "verb",
                "sounds": [{"ipa": "/bɪld/"}],
                "senses": [{"glosses": ["To construct."]}],
                "translations": [{"lang_code": "cmn", "word": "建造；建立"}],
                "forms": [{"form": "building", "tags": ["present", "participle"]}],
            },
            # 'building' has an independent Chinese noun meaning -> MUST stay in entries AND stay in inflections -> build!
            {
                "lang_code": "en",
                "word": "building",
                "pos": "noun",
                "sounds": [{"ipa": "/ˈbɪldɪŋ/"}],
                "senses": [{"glosses": ["A closed structure with walls and a roof."]}],
                "translations": [{"lang_code": "cmn", "word": "建築物 /建筑物"}],
            },
            {
                "lang_code": "en",
                "word": "building",
                "pos": "verb",
                "senses": [
                    {"tags": ["form-of", "present", "participle"], "form_of": [{"word": "build"}], "glosses": ["present participle of build"]}
                ],
            },
            *_make_synthetic_kaikki_records(),
        ]
        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)
            jsonl_gz = tmp_dir / "kaikki.jsonl.gz"
            with gzip.open(jsonl_gz, "wt", encoding="utf-8") as f:
                for rec in kaikki_records:
                    f.write(json.dumps(rec, ensure_ascii=False) + "\n")

            db_path = tmp_dir / "issue17.sqlite"
            build_full_dictionary(
                output_path=db_path,
                kaikki_jsonl=jsonl_gz,
                max_entries=100,
                min_freq=0.0,
                omw_cmn_by_pos={},
            )
            ok, errors, _ = verify_database(db_path)
            self.assertTrue(ok, f"verify_database failed: {errors}")

            conn = sqlite3.connect(str(db_path))
            try:
                # Chinese-less pure grammatical inflections are NOT in entries, but ARE in inflections
                self.assertIsNone(conn.execute("SELECT lemma FROM entries WHERE lemma='walked'").fetchone())
                self.assertIsNone(conn.execute("SELECT lemma FROM entries WHERE lemma='days'").fetchone())
                self.assertEqual(
                    conn.execute("SELECT lemma FROM inflections WHERE form='walked'").fetchone(),
                    ("walk",),
                )
                self.assertEqual(
                    conn.execute("SELECT lemma FROM inflections WHERE form='days'").fetchone(),
                    ("day",),
                )
                # Independent-meaning inflection 'building' stays in entries AND links back to 'build'
                bldg = conn.execute("SELECT zh_brief FROM entries WHERE lemma='building'").fetchone()
                self.assertIsNotNone(bldg)
                self.assertIn("建築物", bldg[0])
                self.assertEqual(
                    conn.execute("SELECT lemma FROM inflections WHERE form='building'").fetchone(),
                    ("build",),
                )
            finally:
                conn.close()

    def test_issue19_omw_chinese_wordnet_fills_missing_pos_and_updates_licenses(self) -> None:
        """#19: OMW Chinese Wordnet fills only missing-Chinese POS in clean TW Traditional and appears in licenses."""
        kaikki_records = [
            # 'thinking' noun has NO Chinese in Kaikki -> OMW fills '思想；思考'
            {
                "lang_code": "en",
                "word": "thinking",
                "pos": "noun",
                "sounds": [{"ipa": "/ˈθɪŋkɪŋ/"}],
                "senses": [{"glosses": ["The action or process of using one's mind."]}],
            },
            # 'critical' adj already has clean Chinese '關鍵的', noun lacks Chinese -> OMW fills ONLY noun, never overwrites adj
            {
                "lang_code": "en",
                "word": "critical",
                "pos": "adj",
                "sounds": [{"ipa": "/ˈkrɪtɪkəl/"}],
                "senses": [
                    {
                        "glosses": ["Extremely important."],
                        "translations": [{"lang_code": "cmn", "word": "關鍵的"}],
                    }
                ],
            },
            {
                "lang_code": "en",
                "word": "critical",
                "pos": "noun",
                "senses": [{"glosses": ["A critical value."]}],
            },
            # 'give up' has sense[0]='surrender' (投案) and sense[4]='abandon' (放棄) -> OMW top sense promotes '放棄'
            {
                "lang_code": "en",
                "word": "give up",
                "pos": "verb",
                "senses": [
                    {"glosses": ["To surrender someone."], "translations": [{"lang_code": "cmn", "word": "投案"}]},
                    {"glosses": ["To abandon someone or something."], "translations": [{"lang_code": "cmn", "word": "放棄 /放弃"}]},
                ],
            },
            *_make_synthetic_kaikki_records(),
        ]
        # Synthetic OMW-cmn map (including raw '+的' style or pre-cleaned terms)
        from build_dict import clean_omw_cmn_lemmas, make_opencc_converter

        convert_zh = make_opencc_converter()
        cleaned_adj = clean_omw_cmn_lemmas(["批判+的", "批评+的", "批判+的", "bad/noise", "侵占者;"], convert_zh)
        self.assertEqual(cleaned_adj, ["批判的", "批評的", "侵佔者"])

        omw_map = {
            ("thinking", "名"): clean_omw_cmn_lemmas(["思想", "思考", "考虑"], convert_zh),
            ("critical", "形"): clean_omw_cmn_lemmas(["批判+的", "批评+的"], convert_zh),
            ("critical", "名"): clean_omw_cmn_lemmas(["临界值", "关键值"], convert_zh),
            ("give up", "動"): clean_omw_cmn_lemmas(["抛弃", "放弃"], convert_zh),
        }

        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)
            jsonl_gz = tmp_dir / "kaikki.jsonl.gz"
            with gzip.open(jsonl_gz, "wt", encoding="utf-8") as f:
                for rec in kaikki_records:
                    f.write(json.dumps(rec, ensure_ascii=False) + "\n")

            db_path = tmp_dir / "issue19.sqlite"
            build_full_dictionary(
                output_path=db_path,
                kaikki_jsonl=jsonl_gz,
                max_entries=100,
                min_freq=0.0,
                omw_cmn_by_pos=omw_map,
            )
            ok, errors, _ = verify_database(db_path)
            self.assertTrue(ok, f"verify_database failed: {errors}")

            conn = sqlite3.connect(str(db_path))
            try:
                thinking_zh = conn.execute("SELECT zh_brief FROM entries WHERE lemma='thinking'").fetchone()[0]
                self.assertIn("思想", thinking_zh)
                self.assertIn("思考", thinking_zh)

                crit_defs = {
                    d["pos"]: d
                    for d in json.loads(
                        conn.execute("SELECT definitions_json FROM entries WHERE lemma='critical'").fetchone()[0]
                    )
                }
                # Existing clean adj Chinese is NOT overwritten by OMW
                self.assertEqual(crit_defs["形"]["zh"], "關鍵的")
                # Missing noun Chinese IS filled by OMW in TW Traditional
                self.assertIn("臨界值", crit_defs["名"]["zh"])

                # 'give up' promotes common sense '放棄' aligned with 'To abandon...'
                gu_defs = json.loads(
                    conn.execute("SELECT definitions_json FROM entries WHERE lemma='give up'").fetchone()[0]
                )
                self.assertIn("放棄", gu_defs[0]["zh"])
                self.assertIn("abandon", gu_defs[0]["en"].lower())

                # Licenses include Chinese Open Wordnet / Open Multilingual Wordnet
                licenses = json.loads(
                    conn.execute("SELECT value FROM metadata WHERE key='licenses'").fetchone()[0]
                )
                self.assertTrue(
                    any("Wordnet" in lic["name"] and ("Chinese" in lic["name"] or "Multilingual" in lic["name"]) for lic in licenses),
                    f"Missing OMW Chinese Wordnet license in: {licenses}",
                )
            finally:
                conn.close()

    # -----------------------------------------------------------------------
    # Phase 6-1 offline word-root & morpheme unit tests
    # -----------------------------------------------------------------------

    def test_morpheme_contract_traditional_chinese_validation(self) -> None:
        """Taiwan zh-TW checker accepts clean Traditional and rejects empty, English-only, and Simplified text."""
        for valid_text in (
            "投、擲",
            "向後、回到",
            "把對方遞來的東西「向後丟回去」，引申為「拒絕、駁回」。",
            "軟體與網路",
        ):
            self.assertEqual(
                validate_traditional_chinese(valid_text, field_name="ok"),
                [],
                f"Expected valid zh-TW: {valid_text!r}",
            )

        # Empty / whitespace / non-string
        self.assertTrue(validate_traditional_chinese("", field_name="empty"))
        self.assertTrue(validate_traditional_chinese("   ", field_name="blank"))
        self.assertEqual(validate_traditional_chinese("", field_name="opt", allow_empty=True), [])
        self.assertTrue(validate_traditional_chinese(123, field_name="non_str"))

        # English-only
        eng_errs = validate_traditional_chinese("throw, cast", field_name="eng")
        self.assertTrue(eng_errs)
        self.assertIn("lacks Traditional Chinese", eng_errs[0])

        # Residual Simplified Chinese (both fallback table and OpenCC mode)
        for simp_text in ("投掷", "向后退回", "重复书写", "软件开发", "简体中文"):
            self.assertTrue(
                find_simplified_chars(simp_text, use_opencc=False),
                f"Fallback detector missed Simplified text: {simp_text!r}",
            )
            errs = validate_traditional_chinese(simp_text, field_name="simp", use_opencc=False)
            self.assertTrue(errs, f"Expected Simplified rejection for {simp_text!r}")
            self.assertIn("Simplified Chinese", errs[0])

        # Converter turns Simplified into Taiwan Traditional
        convert = make_s2twp_converter()
        self.assertEqual(convert("软件"), "軟體")
        self.assertEqual(convert("向后"), "向後")
        self.assertEqual(convert("重复"), "重複")

    def test_sample_morpheme_data_passes_contract_and_zh_tw(self) -> None:
        """SAMPLE_ROOT_MASTER and SAMPLE_WORD_MORPHEMES pass all schema, FK, and zh-TW checks."""
        # Validate POS tags in sample_data entries
        for lemma, spec in CORE_ENTRIES.items():
            self.assertIn(spec["pos"], VALID_POS_TAGS, f"Invalid POS in CORE_ENTRIES[{lemma}]")
        for lemma, row in GLOSSARY_ENTRIES.items():
            self.assertIn(row[1], VALID_POS_TAGS, f"Invalid POS in GLOSSARY_ENTRIES[{lemma}]")

        # Validate master table (both deterministic fallback and OpenCC if installed)
        master_errs = validate_master_data(SAMPLE_ROOT_MASTER, check_zh=True, use_opencc=True)
        self.assertEqual(master_errs, [], f"SAMPLE_ROOT_MASTER invalid: {master_errs}")

        root_ids, allomorph_to_root, affix_kinds = master_lookup_indexes(SAMPLE_ROOT_MASTER)
        all_sample_lemmas = set(CORE_ENTRIES.keys()) | set(GLOSSARY_ENTRIES.keys())

        for lemma, rec in SAMPLE_WORD_MORPHEMES.items():
            self.assertEqual(rec["lemma"], lemma)
            self.assertIn(lemma, all_sample_lemmas, f"Morpheme lemma {lemma!r} missing from sample entries")
            rec_errs = validate_word_morpheme_record(
                rec,
                root_ids=root_ids,
                allomorph_to_root=allomorph_to_root,
                affix_kinds=affix_kinds,
                check_zh=True,
                use_opencc=True,
            )
            self.assertEqual(rec_errs, [], f"SAMPLE_WORD_MORPHEMES[{lemma!r}] invalid: {rec_errs}")

    def test_sample_mode_morpheme_queries_and_semantics(self) -> None:
        """Compiled sample SQLite supports same-spelling grouping, cognate jumps, polysemy, free roots, multi-root, homograph isolation, and opaque filtering."""
        with tempfile.TemporaryDirectory() as tmp:
            db_path = Path(tmp) / "sample_morphemes.sqlite"
            build_sample_dictionary(db_path)

            ok, errors, summary = verify_database(db_path)
            self.assertTrue(ok, f"verify_database failed: {errors}")
            self.assertEqual(summary["schema_version"], MORPHEME_SCHEMA_VERSION)
            self.assertGreater(summary["morphemes"]["roots"], 0)
            self.assertGreater(summary["morphemes"]["root_allomorphs"], 0)
            self.assertGreater(summary["morphemes"]["affixes"], 0)
            self.assertGreater(summary["morphemes"]["decomposable"], 0)
            self.assertGreater(summary["morphemes"]["free_root"], 0)
            self.assertGreater(summary["morphemes"]["opaque_or_atomic"], 0)

            conn = sqlite3.connect(str(db_path))
            try:
                # 1. Same-spelling grouping (`primary_allomorph_id = 'ject'`) excludes `adjacent` & `jet`
                ject_same_spelling = {
                    r[0]
                    for r in conn.execute(
                        "SELECT lemma FROM word_morphemes WHERE primary_allomorph_id = 'ject'"
                    ).fetchall()
                }
                self.assertEqual(ject_same_spelling, {"reject", "project", "inject", "eject"})

                # Cognate allomorph cross-link via `family_id = 'fam_ject'`
                fam_ject_allomorphs = {
                    r[0]
                    for r in conn.execute(
                        "SELECT allomorph_id FROM root_allomorphs WHERE family_id = 'fam_ject'"
                    ).fetchall()
                }
                self.assertTrue({"ject", "jac", "jet"}.issubset(fam_ject_allomorphs))
                jac_words = {
                    r[0]
                    for r in conn.execute(
                        "SELECT lemma FROM word_morphemes WHERE primary_allomorph_id = 'jac'"
                    ).fetchall()
                }
                self.assertIn("adjacent", jac_words)
                jet_words = {
                    r[0]
                    for r in conn.execute(
                        "SELECT lemma FROM word_morphemes WHERE primary_allomorph_id = 'jet'"
                    ).fetchall()
                }
                self.assertIn("jet", jet_words)

                # 2. Polysemous prefix `re-` ("回到" / "向後" / "再次") and `in-` ("向內" / "否定")
                def _first_prefix_meaning(word: str, affix_id: str) -> str:
                    raw = conn.execute(
                        "SELECT segments_json FROM word_morphemes WHERE lemma = ?", (word,)
                    ).fetchone()[0]
                    segs = json.loads(raw)
                    for seg in segs:
                        if seg["kind"] == "prefix" and seg["morpheme_id"] == affix_id:
                            return seg["meaning_zh"]
                    self.fail(f"{word} missing prefix {affix_id}")

                self.assertIn("回到", _first_prefix_meaning("return", "pre_re"))
                self.assertIn("向後", _first_prefix_meaning("reject", "pre_re"))
                self.assertIn("再次", _first_prefix_meaning("rewrite", "pre_re"))
                self.assertIn("向內", _first_prefix_meaning("inject", "pre_in"))
                self.assertIn("否定", _first_prefix_meaning("invisible", "pre_in"))
                self.assertIn("否定", _first_prefix_meaning("incomplete", "pre_in"))

                # 3. Free roots (`port`, `act`, `press`, `form`) are unsplit and link to same-root words
                expected_free_families = {
                    "port": {"transport", "export", "import"},
                    "act": {"action", "active"},
                    "press": {"express", "compress"},
                    "form": {"transform", "transformation", "transformer"},
                }
                for free_word, expected_members in expected_free_families.items():
                    row = conn.execute(
                        """
                        SELECT classification, segments_json, primary_root_id, bridge_zh
                        FROM word_morphemes WHERE lemma = ?
                        """,
                        (free_word,),
                    ).fetchone()
                    self.assertIsNotNone(row, f"Missing free_root record for {free_word}")
                    self.assertEqual(row[0], "free_root")
                    segs = json.loads(row[1])
                    self.assertEqual(len(segs), 1)
                    self.assertEqual(segs[0]["kind"], "root")
                    self.assertTrue(row[3].strip())

                    same_root = {
                        r[0]
                        for r in conn.execute(
                            "SELECT lemma FROM word_morphemes WHERE primary_root_id = ?",
                            (row[2],),
                        ).fetchall()
                    }
                    self.assertTrue(
                        expected_members.issubset(same_root),
                        f"Root {row[2]} missing expected family words: {expected_members - same_root}",
                    )

                # 4. Multi-root compound (`autobiography`)
                auto_row = conn.execute(
                    "SELECT classification, root_ids_json FROM word_morphemes WHERE lemma = 'autobiography'"
                ).fetchone()
                self.assertEqual(auto_row[0], "decomposable")
                self.assertEqual(json.loads(auto_row[1]), ["auto", "bio", "graph"])

                # 5. Homograph etymology isolation (`pedal` -> `ped_foot` vs `pediatric` -> `ped_child`)
                pedal_root = conn.execute(
                    "SELECT primary_root_id FROM word_morphemes WHERE lemma = 'pedal'"
                ).fetchone()[0]
                pediatric_root = conn.execute(
                    "SELECT primary_root_id FROM word_morphemes WHERE lemma = 'pediatric'"
                ).fetchone()[0]
                self.assertEqual(pedal_root, "ped_foot")
                self.assertEqual(pediatric_root, "ped_child")
                foot_fam = conn.execute(
                    "SELECT family_id FROM roots WHERE root_id = 'ped_foot'"
                ).fetchone()[0]
                child_fam = conn.execute(
                    "SELECT family_id FROM roots WHERE root_id = 'ped_child'"
                ).fetchone()[0]
                self.assertNotEqual(foot_fam, child_fam)

                # 6. Opaque / atomic words (`understand`, `carpet`, `cat`) have empty segments & bridge
                for opaque_word in ("understand", "carpet", "cat"):
                    row = conn.execute(
                        """
                        SELECT classification, segments_json, primary_root_id,
                               primary_allomorph_id, root_ids_json, allomorph_ids_json, bridge_zh
                        FROM word_morphemes WHERE lemma = ?
                        """,
                        (opaque_word,),
                    ).fetchone()
                    self.assertEqual(
                        row,
                        ("opaque_or_atomic", "[]", None, None, "[]", "[]", ""),
                    )

                # 7. License attribution includes colingoldberg/morphemes (MIT)
                licenses = json.loads(
                    conn.execute("SELECT value FROM metadata WHERE key = 'licenses'").fetchone()[0]
                )
                self.assertTrue(
                    any(
                        "colingoldberg/morphemes" in str(lic.get("name", ""))
                        and str(lic.get("license", "")).strip().upper() == "MIT"
                        for lic in licenses
                    ),
                    f"Missing colingoldberg/morphemes MIT license in: {licenses}",
                )
            finally:
                conn.close()

    def test_verify_dict_rejects_morpheme_contract_violations(self) -> None:
        """verify_dict.py rejects orphan morpheme IDs, bad zh-TW fields, missing MIT license, and classification violations."""
        with tempfile.TemporaryDirectory() as tmp:
            base_db = Path(tmp) / "valid_v2.sqlite"
            _build_minimal_valid_v2_db(base_db)
            ok, errors, _ = verify_database(base_db)
            self.assertTrue(ok, f"Baseline v2 DB failed verify_database: {errors}")

            cases: list[tuple[str, str, str]] = [
                (
                    "orphan_morpheme_id",
                    """
                    UPDATE word_morphemes
                    SET segments_json = '[{"kind":"prefix","morpheme_id":"pre_ghost","allomorph_id":null,"surface":"re-","meaning_zh":"向後"},{"kind":"root","morpheme_id":"ject","allomorph_id":"ject","surface":"ject","meaning_zh":"投、擲"}]'
                    WHERE lemma = 'reject'
                    """,
                    "unknown affix morpheme_id",
                ),
                (
                    "orphan_allomorph_id",
                    """
                    UPDATE word_morphemes
                    SET segments_json = '[{"kind":"prefix","morpheme_id":"pre_re","allomorph_id":null,"surface":"re-","meaning_zh":"向後"},{"kind":"root","morpheme_id":"ject","allomorph_id":"ghost_allo","surface":"ject","meaning_zh":"投、擲"}]',
                        allomorph_ids_json = '["ghost_allo"]'
                    WHERE lemma = 'reject'
                    """,
                    "unknown allomorph_id",
                ),
                (
                    "empty_meaning_zh",
                    """
                    UPDATE word_morphemes
                    SET segments_json = '[{"kind":"prefix","morpheme_id":"pre_re","allomorph_id":null,"surface":"re-","meaning_zh":""},{"kind":"root","morpheme_id":"ject","allomorph_id":"ject","surface":"ject","meaning_zh":"投、擲"}]'
                    WHERE lemma = 'reject'
                    """,
                    "must not be empty",
                ),
                (
                    "english_only_bridge_zh",
                    "UPDATE word_morphemes SET bridge_zh = 'throw back to refuse' WHERE lemma = 'reject'",
                    "lacks Traditional Chinese",
                ),
                (
                    "simplified_core_meaning_zh",
                    "UPDATE roots SET core_meaning_zh = '投掷' WHERE root_id = 'ject'",
                    "Simplified Chinese",
                ),
                (
                    "missing_morphemes_mit_license",
                    """
                    UPDATE metadata
                    SET value = '[{"name":"Kaikki.org","license":"CC BY-SA 4.0"}]'
                    WHERE key = 'licenses'
                    """,
                    "colingoldberg/morphemes",
                ),
                (
                    "free_root_split_into_multiple_segments",
                    """
                    UPDATE word_morphemes
                    SET segments_json = '[{"kind":"prefix","morpheme_id":"pre_re","allomorph_id":null,"surface":"p","meaning_zh":"向後"},{"kind":"root","morpheme_id":"port","allomorph_id":"port","surface":"port","meaning_zh":"運送"}]'
                    WHERE lemma = 'port'
                    """,
                    "free_root must have exactly 1 root segment",
                ),
                (
                    "opaque_with_residual_bridge_zh",
                    "UPDATE word_morphemes SET bridge_zh = '不可殘留橋接說明' WHERE lemma = 'carpet'",
                    "opaque_or_atomic must have empty bridge_zh",
                ),
                (
                    "allomorph_family_mismatch",
                    "UPDATE root_allomorphs SET family_id = 'fam_wrong' WHERE allomorph_id = 'jac'",
                    "family_id",
                ),
            ]

            for case_name, sql, expected_substr in cases:
                with self.subTest(case=case_name):
                    mutated = Path(tmp) / f"{case_name}.sqlite"
                    mutated.write_bytes(base_db.read_bytes())
                    conn = sqlite3.connect(str(mutated))
                    try:
                        conn.execute("PRAGMA foreign_keys = OFF;")
                        conn.execute(sql)
                        conn.commit()
                    finally:
                        conn.close()

                    case_ok, case_errors, _ = verify_database(mutated)
                    self.assertFalse(case_ok, f"Expected verify_database to fail for {case_name}")
                    joined = "\n".join(case_errors)
                    self.assertIn(
                        expected_substr,
                        joined,
                        f"Case {case_name} expected {expected_substr!r} in errors:\n{joined}",
                    )

    def test_root_master_pipeline_offline(self) -> None:
        """root_master.py parses morphemes.json, isolates homographs, merges cognates, and resumes zh-TW enrichment offline."""
        synthetic_raw = {
            "jac-, -ject-": {
                "forms": [
                    {"root": "-jac-", "form": "jac", "loc": "embedded"},
                    {"root": "-ject-", "form": "ject", "loc": "embedded"},
                ],
                "meaning": ["cast", "throw"],
                "origin": "Latin",
                "etymology": "iacere",
            },
            "ped-": {
                "forms": [{"root": "ped-", "form": "ped", "loc": "prefix"}],
                "meaning": ["foot"],
                "origin": "Latin",
                "etymology": "pes, pedis",
            },
            "paed-, ped-": {
                "forms": [
                    {"root": "paed-", "form": "paed", "loc": "prefix"},
                    {"root": "ped-", "form": "ped", "loc": "prefix"},
                ],
                "meaning": ["child", "teach"],
                "origin": "Greek",
                "etymology": "pais",
            },
            "xeno-": {
                "forms": [{"root": "xeno-", "form": "xeno", "loc": "prefix"}],
                "meaning": ["foreign", "stranger"],
                "origin": "Greek",
                "etymology": "xenos",
            },
            "-phobia": {
                "forms": [{"root": "-phobia", "form": "phobia", "loc": "suffix", "pos": "noun"}],
                "meaning": ["fear of"],
                "origin": "Greek",
                "etymology": "phobos",
            },
            "Afro": {
                "forms": [{"root": "Afro-", "form": "Afro", "loc": "prefix"}],
                "meaning": ["African"],
                "origin": "",
            },
        }
        master = build_master_from_morphemes(synthetic_raw, include_curated=True)
        roots_by_id = {r["root_id"]: r for r in master["roots"]}
        self.assertIn("ject", roots_by_id)
        self.assertIn("ped_foot", roots_by_id)
        self.assertIn("ped_child", roots_by_id)
        self.assertNotEqual(roots_by_id["ped_foot"]["family_id"], roots_by_id["ped_child"]["family_id"])
        self.assertIn("xeno", roots_by_id)

        ject_allos = {a["allomorph_id"] for a in master["root_allomorphs"] if a["family_id"] == roots_by_id["ject"]["family_id"]}
        self.assertTrue({"ject", "jac", "jet"}.issubset(ject_allos))

        calls: list[int] = []

        def fake_ai_batch(batch_items: list[dict], item_kind: str) -> list[dict]:
            calls.append(len(batch_items))
            out = []
            for item in batch_items:
                item_id = item["id"]
                # Deliberately return Simplified Chinese to verify s2twp conversion
                out.append(
                    {
                        "id": item_id,
                        "core_meaning_zh": "外来的、陌生" if item_kind == "root" else "恐惧、畏惧",
                        "all_meanings_zh": ["外来的", "陌生"] if item_kind == "root" else ["恐惧、畏惧"],
                        "explanation_zh": "表示「外来或陌生」的希腊字根。" if item_kind == "root" else "表示「对某事物的强烈恐惧」。",
                    }
                )
            return out

        with tempfile.TemporaryDirectory() as tmp:
            out_path = Path(tmp) / "root_master.json"
            stats1 = enrich_master_zh(
                master,
                output_path=out_path,
                batch_size=10,
                ai_batch_fn=fake_ai_batch,
            )
            self.assertGreater(len(calls), 0)
            self.assertEqual(stats1["failed_ids"], [])
            self.assertEqual(validate_master_data(master, check_zh=True), [])

            # Re-run on same output_path -> 100% resumed, 0 new AI calls
            prev_calls = len(calls)
            stats2 = enrich_master_zh(
                master,
                output_path=out_path,
                batch_size=10,
                ai_batch_fn=fake_ai_batch,
            )
            self.assertEqual(len(calls), prev_calls)
            self.assertEqual(stats2["pending_roots"] + stats2["pending_affixes"], 0)

    def test_root_scanner_pipeline_and_qa_report_offline(self) -> None:
        """root_scanner.py extracts Kaikki etymology clues, scans in batches with strict master checks, resumes, and renders QA report."""
        cleaned = clean_etymology_text(
            "Etymology tree\nProto-Indo-European *yeh-\nLatin iacio\nEnglish reject\n"
            "From Latin reiectus, from re- ('back') + iacere ('to throw')."
        )
        self.assertNotIn("Etymology tree", cleaned)
        self.assertIn("re-", cleaned)

        with tempfile.TemporaryDirectory() as tmp:
            tmp_dir = Path(tmp)
            kaikki_path = tmp_dir / "kaikki.jsonl.gz"
            kaikki_rows = [
                {
                    "lang_code": "en",
                    "word": "reject",
                    "pos": "verb",
                    "etymology_text": "From Latin reiectus, from re- ('back') + iacere ('to throw').",
                    "etymology_templates": [
                        {"name": "der", "args": {"1": "en", "2": "la", "3": "reiectus"}, "expansion": "Latin reiectus"}
                    ],
                },
                {
                    "lang_code": "en",
                    "word": "port",
                    "pos": "noun",
                    "etymology_text": "From Latin portare ('to carry').",
                    "etymology_templates": [],
                },
                {
                    "lang_code": "en",
                    "word": "carpet",
                    "pos": "noun",
                    "etymology_text": "From Old French carpite.",
                    "etymology_templates": [],
                },
            ]
            with gzip.open(kaikki_path, "wt", encoding="utf-8") as fh:
                for row in kaikki_rows:
                    fh.write(json.dumps(row, ensure_ascii=False) + "\n")

            clues = extract_etymology_clues(kaikki_path, target_lemmas={"reject", "port", "carpet"})
            self.assertIn("reject", clues)
            self.assertIn("iacere", clues["reject"]["etymology_text"])

            entries = [
                {"lemma": "reject", "primary_pos": "動", "zh_brief": "拒絕", "word_freq": 5.1},
                {"lemma": "port", "primary_pos": "名", "zh_brief": "港口；運送", "word_freq": 5.0},
                {"lemma": "carpet", "primary_pos": "名", "zh_brief": "地毯", "word_freq": 4.2},
            ]
            pilot = select_pilot_words(entries, count=3)
            self.assertEqual({e["lemma"] for e in pilot}, {"reject", "port", "carpet"})

            attempts = {"reject": 0}
            scan_calls = 0

            def fake_scan_ai(batch_items: list[dict], context: dict) -> list[dict]:
                nonlocal scan_calls
                scan_calls += 1
                results = []
                for item in batch_items:
                    lemma = item["lemma"]
                    if lemma == "reject":
                        attempts["reject"] += 1
                        if attempts["reject"] == 1:
                            # First attempt intentionally returns an orphan ID -> scanner must retry!
                            results.append(
                                {
                                    "lemma": "reject",
                                    "classification": "decomposable",
                                    "segments": [
                                        {"kind": "prefix", "morpheme_id": "pre_ghost", "allomorph_id": None, "surface": "re-", "meaning_zh": "向後"},
                                        {"kind": "root", "morpheme_id": "ject", "allomorph_id": "ject", "surface": "ject", "meaning_zh": "投擲"},
                                    ],
                                    "primary_root_id": "ject",
                                    "primary_allomorph_id": "ject",
                                    "root_ids": ["ject"],
                                    "allomorph_ids": ["ject"],
                                    "bridge_zh": "往後丟出去 → 拒絕",
                                }
                            )
                        else:
                            # Second attempt returns Simplified Chinese -> scanner converts via s2twp
                            results.append(
                                {
                                    "lemma": "reject",
                                    "classification": "decomposable",
                                    "segments": [
                                        {"kind": "prefix", "morpheme_id": "pre_re", "allomorph_id": None, "surface": "re-", "meaning_zh": "向后"},
                                        {"kind": "root", "morpheme_id": "ject", "allomorph_id": "ject", "surface": "ject", "meaning_zh": "投掷"},
                                    ],
                                    "primary_root_id": "ject",
                                    "primary_allomorph_id": "ject",
                                    "root_ids": ["ject"],
                                    "allomorph_ids": ["ject"],
                                    "bridge_zh": "往后丢出去 → 拒绝",
                                }
                            )
                    elif lemma == "port":
                        results.append(
                            {
                                "lemma": "port",
                                "classification": "free_root",
                                "segments": [
                                    {"kind": "root", "morpheme_id": "port", "allomorph_id": "port", "surface": "port", "meaning_zh": "攜帶、運送"}
                                ],
                                "primary_root_id": "port",
                                "primary_allomorph_id": "port",
                                "root_ids": ["port"],
                                "allomorph_ids": ["port"],
                                "bridge_zh": "本身即為「攜帶、運送」字根，可連結眾多同字根詞。",
                            }
                        )
                    else:
                        results.append(
                            {
                                "lemma": lemma,
                                "classification": "opaque_or_atomic",
                                "segments": [],
                                "primary_root_id": None,
                                "primary_allomorph_id": None,
                                "root_ids": [],
                                "allomorph_ids": [],
                                "bridge_zh": "",
                            }
                        )
                return results

            out_jsonl = tmp_dir / "word_morphemes.jsonl"
            scan_stats = run_scan(
                entries,
                SAMPLE_ROOT_MASTER,
                output_path=out_jsonl,
                etymology_clues=clues,
                batch_size=20,
                ai_batch_fn=fake_scan_ai,
                max_retries=2,
            )
            self.assertEqual(scan_stats["failed_count"], 0)
            self.assertEqual(scan_stats["total_valid"], 3)
            self.assertEqual(attempts["reject"], 2)

            # Second run should resume cleanly with 0 AI calls
            prev_calls = scan_calls
            resumed_stats = run_scan(
                entries,
                SAMPLE_ROOT_MASTER,
                output_path=out_jsonl,
                etymology_clues=clues,
                batch_size=20,
                ai_batch_fn=fake_scan_ai,
            )
            self.assertEqual(scan_calls, prev_calls)
            self.assertEqual(resumed_stats["scanned_now"], 0)

            # Generate Markdown QA report
            from morpheme_contract import load_word_morphemes_jsonl

            loaded = load_word_morphemes_jsonl(out_jsonl)
            self.assertIn("向後", loaded["reject"]["segments"][0]["meaning_zh"])
            report_path = tmp_dir / "qa_report.md"
            report_md = generate_qa_report(
                loaded,
                SAMPLE_ROOT_MASTER,
                target_entries=entries,
                report_path=report_path,
            )
            self.assertTrue(report_path.exists())
            self.assertIn("總覽統計", report_md)
            self.assertIn("reject", report_md)
            self.assertIn("孤立", report_md)


if __name__ == "__main__":
    unittest.main()
