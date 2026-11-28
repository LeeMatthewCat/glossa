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
    build_full_dictionary,
    build_sample_dictionary,
    damerau_levenshtein,
)
from verify_dict import verify_database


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
        # Entry without any Chinese translation should be cleanly filtered out
        {
            "lang_code": "en",
            "word": "untranslatedword",
            "pos": "noun",
            "senses": [{"glosses": ["something with no zh translation"]}],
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

            db_path = tmp_dir / "full_reference.sqlite"
            stats = build_full_dictionary(
                output_path=db_path,
                kaikki_jsonl=jsonl_gz,
                max_entries=100,
                min_freq=0.0,
            )
            self.assertEqual(stats["entries"], 17)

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

                # Untranslated entry excluded
                self.assertIsNone(
                    conn.execute("SELECT lemma FROM entries WHERE lemma='untranslatedword'").fetchone()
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
                conn.execute("UPDATE entries SET zh_brief = '' WHERE lemma = 'altar'")
                conn.commit()
            finally:
                conn.close()

            ok, errors, _ = verify_database(db_path)
            self.assertFalse(ok)
            joined = "\n".join(errors)
            self.assertIn("confusable/pos_family overlap", joined)
            self.assertIn("empty zh_brief", joined)


if __name__ == "__main__":
    unittest.main()
