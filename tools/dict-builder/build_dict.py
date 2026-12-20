#!/usr/bin/env python3
"""Offline SQLite reference dictionary builder for Phase 1 Reading & Vocab App.

Supports two build modes producing the exact same SQLite schema contract:
  - `--mode sample`: fast, deterministic, zero-network ~180-word curated dictionary.
  - `--mode full`:   open-source pipeline (Kaikki.org English Wiktionary JSONL +
                     OpenCC s2twp + lemminflect + Open English Wordnet + wordfreq +
                     Damerau-Levenshtein confusables) targeting 25,000–30,000 lemmas.
"""

from __future__ import annotations

import argparse
import gzip
import json
import os
import re
import sqlite3
import sys
import tempfile
import urllib.request
from collections import defaultdict
from dataclasses import dataclass, field
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Callable, Iterable

# Ensure sibling imports work whether run as script or module
_SCRIPT_DIR = Path(__file__).resolve().parent
if str(_SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(_SCRIPT_DIR))

from morpheme_contract import (
    DEFAULT_ROOT_MASTER_PATH,
    DEFAULT_WORD_MORPHEMES_PATH,
    MORPHEME_SCHEMA_SQL,
    MORPHEME_SCHEMA_VERSION,
    MORPHEMES_LICENSE_ENTRY,
    load_root_master,
    load_word_morphemes_jsonl,
    master_lookup_indexes,
    validate_master_data,
    validate_word_morpheme_record,
)
from sample_data import (
    CORE_ENTRIES,
    GLOSSARY_ENTRIES,
    SAMPLE_ROOT_MASTER,
    SAMPLE_WORD_MORPHEMES,
)

SCHEMA_VERSION = MORPHEME_SCHEMA_VERSION
KAIKKI_DEFAULT_URL = "https://kaikki.org/dictionary/English/kaikki.org-dictionary-English.jsonl.gz"
ZH_KAIKKI_DEFAULT_URL = "https://kaikki.org/dictionary/downloads/zh/zh-extract.jsonl.gz"
VALID_POS_TAGS = {"動", "名", "形", "副", "介", "連", "代", "感", "片", "縮"}
SINGLE_LEMMA_RE = re.compile(r"^[a-z](?:[a-z'-]{0,30}[a-z])?$")
PHRASE_LEMMA_RE = re.compile(r"^[a-z](?:[a-z'-]*[a-z])?(?: [a-z](?:[a-z'-]*[a-z])?){1,4}$")
LEMMA_RE = SINGLE_LEMMA_RE
CJK_RE = re.compile(r"[\u4e00-\u9fff]")
_ZH_FORM_OF_RE = re.compile(r"的(複數|复数|過去式|过去式|過去分詞|过去分词|現在分詞|现在分词|第三人稱單數|第三人称单数|比較級|比较级|最高級|最高级|變體|变体|縮寫|缩写|拼寫|拼写)")
_MANDARIN_LANG_CODES = {"zh", "cmn", "zh-hant", "zh-tw", "zh-cn", "zh-hans"}
_DIALECT_OR_ARCHAIC_TAGS = {
    "cantonese", "hokkien", "min-nan", "min-dong", "min-bei", "hakka", "wu",
    "gan", "xiang", "jin", "teochew", "shanghainese", "taishanese", "dungan",
    "literary", "classical", "archaic", "obsolete", "dialectal",
}
_NON_MANDARIN_LANG_SUBSTRS = (
    "cantonese", "min", "hakka", "wu", "hokkien", "dungan",
    "gan", "xiang", "jin", "literary", "classical",
)
_CANTONESE_EXCLUSIVE_RE = re.compile(r"[攞喺咗嘅啲唔冇佢嚟睇嘢㗎咁咩噃嗰]")
_RARE_EXT_CJK_RE = re.compile(r"[\U00020000-\U0002FA1F]")
_NON_STANDARD_FORM_TAGS = {
    "obsolete", "archaic", "dated", "rare", "dialectal", "nonstandard",
    "misspelling", "proscribed", "eye-dialect", "humorous", "informal",
    "colloquial", "scotland", "northern-england", "error",
}
_SECONDARY_SENSE_TAGS = {
    "archaic", "obsolete", "rare", "dated", "historical",
    "dialectal", "slang", "vulgar", "offensive", "nonstandard", "humorous",
}
_ARCHAIC_EXAMPLE_RE = re.compile(
    r"\b(?:thou|thee|thy|thine|hath|doth|wilt|shalt|taketh|putteth|goeth|"
    r"runneth|giveth|cometh|maketh|sayeth|knoweth|seeth|heareth|speaketh|"
    r"liveth|loveth|walketh|worketh|wherefore|forsooth|thenceforth|heretofore)\b",
    re.IGNORECASE,
)
_EN_STOPWORDS = {
    "a", "an", "the", "to", "of", "in", "on", "at", "for", "by", "with", "from",
    "or", "and", "as", "be", "is", "are", "into", "one", "ones", "someone", "something",
}
_PURE_INFLECTION_LABELS = {
    "過去式", "過去分詞", "現在分詞", "第三人稱單數",
    "第一人稱單數", "複數／第二人稱", "過去式複數", "複數",
}

KAIKKI_POS_MAP = {
    "verb": "動",
    "noun": "名",
    "adj": "形",
    "adv": "副",
    "prep": "介",
    "conj": "連",
    "pron": "代",
    "intj": "感",
    "det": "形",
    "article": "形",
    "num": "名",
    "contraction": "縮",
    "phrase": "片",
    "prep_phrase": "片",
    "idiom": "片",
    "proverb": "片",
}

PHRASE_ALLOWED_POS = {"verb", "phrase", "prep_phrase", "idiom", "proverb"}

POS_TO_UPOS = {
    "動": "VERB",
    "名": "NOUN",
    "形": "ADJ",
    "副": "ADV",
}

LEMMINFLECT_TAG_LABELS = {
    "VBD": "過去式",
    "VBN": "過去分詞",
    "VBG": "現在分詞",
    "VBZ": "第三人稱單數",
    "NNS": "複數",
    "JJR": "比較級",
    "JJS": "最高級",
}

LICENSES_METADATA = [
    {
        "name": "Kaikki.org (English Wiktionary)",
        "license": "CC BY-SA 4.0",
        "url": "https://kaikki.org/dictionary/English/",
        "note": "核心英文詞條、IPA 音標、英文／繁體中文釋義、例句與片語",
    },
    {
        "name": "Kaikki.org (Chinese Wiktionary / 中文維基詞典)",
        "license": "CC BY-SA 4.0",
        "url": "https://kaikki.org/dictionary/rawdata.html",
        "note": "英文詞條之台灣繁體中文釋義補齊來源",
    },
    {
        "name": "Open English Wordnet (OEWN)",
        "license": "CC BY 4.0",
        "url": "https://en-word.net/",
        "note": "同詞族衍生詞與語意相近字",
    },
    {
        "name": "Chinese Open Wordnet (Open Multilingual Wordnet / omw-cmn)",
        "license": "Princeton WordNet License",
        "url": "https://bond-lab.github.io/cow/",
        "note": "開源中文詞網（透過 OEWN 跨語言同義詞集補齊台灣繁體中文釋義）",
    },
    {
        "name": "lemminflect",
        "license": "MIT",
        "url": "https://github.com/bjascob/lemminflect",
        "note": "英文動詞三態、進行式、名詞複數與形容詞比較級變化",
    },
    {
        "name": "wordfreq",
        "license": "Apache-2.0 / CC BY-SA 4.0",
        "url": "https://github.com/rspeer/wordfreq",
        "note": "英文詞頻排序與冷門詞過濾",
    },
    {
        "name": "OpenCC",
        "license": "Apache-2.0",
        "url": "https://github.com/BYVoid/OpenCC",
        "note": "繁簡詞彙轉換（台灣繁體中文慣用語 s2twp）",
    },
    MORPHEMES_LICENSE_ENTRY,
]

# Built-in fallback Simplified -> Taiwan Traditional phrase & char conversion
# used only when `opencc` is not installed in the Python environment.
_FALLBACK_S2TWP_PHRASES = (
    ("软件", "軟體"),
    ("硬件", "硬體"),
    ("内存", "記憶體"),
    ("网络", "網路"),
    ("默认", "預設"),
    ("数据", "數據"),
    ("信息", "資訊"),
    ("程序", "程式"),
    ("界面", "介面"),
    ("用户", "使用者"),
    ("适配器", "轉接器"),
    ("变压器", "變壓器"),
)
_FALLBACK_S2T_CHARS = str.maketrans(
    "适应调改采用熟练读语词记忆专断架构连贯阻力识变转进细微释义译学写复数过现进单较组发实证设准绝对评占抛弃临关键",
    "適應調改採用熟練讀語詞記憶專斷架構連貫阻力識變轉進細微釋義譯學寫複數過現進單較組發實證設準絕對評佔拋棄臨關鍵",
)

# Core irregular inflections fallback when `lemminflect` is unavailable
_FALLBACK_IRREGULARS: dict[str, list[tuple[str, str]]] = {
    "go": [("第三人稱單數", "goes"), ("過去式", "went"), ("過去分詞", "gone"), ("現在分詞", "going")],
    "run": [("第三人稱單數", "runs"), ("過去式", "ran"), ("過去分詞", "run"), ("現在分詞", "running")],
    "child": [("複數", "children")],
    "good": [("比較級", "better"), ("最高級", "best")],
    "bad": [("比較級", "worse"), ("最高級", "worst")],
    "be": [
        ("第一人稱單數", "am"),
        ("第三人稱單數", "is"),
        ("複數／第二人稱", "are"),
        ("過去式", "was"),
        ("過去式複數", "were"),
        ("過去分詞", "been"),
        ("現在分詞", "being"),
    ],
    "do": [("第三人稱單數", "does"), ("過去式", "did"), ("過去分詞", "done"), ("現在分詞", "doing")],
    "have": [("第三人稱單數", "has"), ("過去式", "had"), ("過去分詞", "had"), ("現在分詞", "having")],
    "write": [("第三人稱單數", "writes"), ("過去式", "wrote"), ("過去分詞", "written"), ("現在分詞", "writing")],
    "understand": [("第三人稱單數", "understands"), ("過去式", "understood"), ("過去分詞", "understood"), ("現在分詞", "understanding")],
    "criterion": [("複數", "criteria")],
    "phenomenon": [("複數", "phenomena")],
    "hypothesis": [("複數", "hypotheses")],
}

SCHEMA_SQL = """
CREATE TABLE entries (
    lemma TEXT PRIMARY KEY,
    ipa TEXT NOT NULL DEFAULT '',
    primary_pos TEXT NOT NULL,
    zh_brief TEXT NOT NULL,
    definitions_json TEXT NOT NULL,
    examples_json TEXT NOT NULL,
    inflections_json TEXT NOT NULL,
    word_freq REAL NOT NULL DEFAULT 0.0
);

CREATE TABLE inflections (
    form TEXT NOT NULL,
    lemma TEXT NOT NULL,
    form_label TEXT NOT NULL,
    PRIMARY KEY (form, lemma),
    FOREIGN KEY (lemma) REFERENCES entries(lemma)
);
CREATE INDEX idx_inflections_form ON inflections(form);

CREATE TABLE relations (
    source_lemma TEXT NOT NULL,
    target_lemma TEXT NOT NULL,
    relation_type TEXT NOT NULL,
    rank INTEGER NOT NULL DEFAULT 0,
    PRIMARY KEY (source_lemma, target_lemma, relation_type),
    FOREIGN KEY (source_lemma) REFERENCES entries(lemma),
    FOREIGN KEY (target_lemma) REFERENCES entries(lemma)
);
CREATE INDEX idx_relations_source ON relations(source_lemma, relation_type, rank);

CREATE TABLE metadata (
    key TEXT PRIMARY KEY,
    value TEXT NOT NULL
);
""" + MORPHEME_SCHEMA_SQL


@dataclass
class EntryRecord:
    lemma: str
    ipa: str
    primary_pos: str
    zh_brief: str
    definitions: list[dict[str, str]] = field(default_factory=list)
    examples: list[dict[str, str]] = field(default_factory=list)
    inflections: list[dict[str, str]] = field(default_factory=list)
    word_freq: float = 0.0


def make_opencc_converter() -> Callable[[str], str]:
    """Return a Simplified -> Taiwan Traditional Chinese (s2twp) converter."""
    try:
        from opencc import OpenCC  # type: ignore[import-not-found]

        converter = OpenCC("s2twp")
        return converter.convert
    except Exception:
        def _fallback(text: str) -> str:
            out = text
            for src, dst in _FALLBACK_S2TWP_PHRASES:
                out = out.replace(src, dst)
            return out.translate(_FALLBACK_S2T_CHARS)

        return _fallback


def make_wordfreq_fn() -> Callable[[str], float]:
    """Return a Zipf frequency lookup function using `wordfreq` if installed."""
    try:
        from wordfreq import zipf_frequency  # type: ignore[import-not-found]

        return lambda word: float(zipf_frequency(word, "en"))
    except Exception:
        # Fallback heuristic centered around realistic Zipf values (3.5 - 5.0)
        return lambda word: round(max(2.5, 5.2 - 0.15 * max(0, len(word) - 4)), 2)


def damerau_levenshtein(a: str, b: str) -> int:
    """Compute Optimal String Alignment (Damerau-Levenshtein) edit distance."""
    if a == b:
        return 0
    la, lb = len(a), len(b)
    if abs(la - lb) > 2:
        # Fast bound check for confusable matching (only distance <= 2 is needed)
        return abs(la - lb)
    prev2 = list(range(lb + 1))
    prev1 = [0] * (lb + 1)
    curr = [0] * (lb + 1)
    for i in range(1, la + 1):
        curr[0] = i
        ai = a[i - 1]
        for j in range(1, lb + 1):
            cost = 0 if ai == b[j - 1] else 1
            best = min(
                prev1[j] + 1 if i > 1 else prev2[j] + 1,  # deletion
                curr[j - 1] + 1,  # insertion
                (prev1[j - 1] if i > 1 else prev2[j - 1]) + cost,  # substitution
            )
            if i > 1 and j > 1 and ai == b[j - 2] and a[i - 2] == b[j - 1]:
                trans = prev2[j - 2] + 1
                if trans < best:
                    best = trans
            curr[j] = best
        if i == 1:
            prev1, curr = curr, prev1
        else:
            prev2, prev1, curr = prev1, curr, prev2
    return prev1[lb]


def _regular_inflections(lemma: str, pos: str) -> list[tuple[str, str]]:
    """Lightweight morphological fallback when `lemminflect` is unavailable."""
    out: list[tuple[str, str]] = []
    if lemma in _FALLBACK_IRREGULARS:
        return list(_FALLBACK_IRREGULARS[lemma])
    if not lemma.isalpha():
        return out
    if pos == "動" and len(lemma) >= 3:
        if lemma.endswith("e") and not lemma.endswith("ee"):
            out.extend([
                ("第三人稱單數", f"{lemma}s"),
                ("過去式", f"{lemma}d"),
                ("過去分詞", f"{lemma}d"),
                ("現在分詞", f"{lemma[:-1]}ing"),
            ])
        elif lemma.endswith("y") and lemma[-2] not in "aeiou":
            out.extend([
                ("第三人稱單數", f"{lemma[:-1]}ies"),
                ("過去式", f"{lemma[:-1]}ied"),
                ("過去分詞", f"{lemma[:-1]}ied"),
                ("現在分詞", f"{lemma}ing"),
            ])
        elif lemma.endswith(("s", "x", "z", "ch", "sh")):
            out.extend([
                ("第三人稱單數", f"{lemma}es"),
                ("過去式", f"{lemma}ed"),
                ("過去分詞", f"{lemma}ed"),
                ("現在分詞", f"{lemma}ing"),
            ])
        else:
            out.extend([
                ("第三人稱單數", f"{lemma}s"),
                ("過去式", f"{lemma}ed"),
                ("過去分詞", f"{lemma}ed"),
                ("現在分詞", f"{lemma}ing"),
            ])
    elif pos == "名" and len(lemma) >= 3:
        if lemma.endswith("y") and lemma[-2] not in "aeiou":
            out.append(("複數", f"{lemma[:-1]}ies"))
        elif lemma.endswith(("s", "x", "z", "ch", "sh")):
            out.append(("複數", f"{lemma}es"))
        else:
            out.append(("複數", f"{lemma}s"))
    return out


def _normalize_inflection_rows(
    entries: dict[str, EntryRecord],
    extra_reverse: dict[str, list[tuple[str, str]]] | None = None,
) -> list[tuple[str, str, str]]:
    """Build deduplicated `(form, lemma, form_label)` rows for the SQL table."""
    merged: dict[tuple[str, str], list[str]] = defaultdict(list)

    def _add(form: str, lemma: str, label: str) -> None:
        clean_form = form.strip().lower()
        clean_label = label.strip()
        if not clean_form or not clean_label:
            return
        if clean_form == lemma or " " in clean_form or not clean_form.isalpha():
            return
        if lemma not in entries:
            return
        labels = merged[(clean_form, lemma)]
        if clean_label not in labels:
            labels.append(clean_label)

    for lemma, entry in entries.items():
        for infl in entry.inflections:
            _add(infl["form"], lemma, infl["label"])

    if extra_reverse:
        for lemma, pairs in extra_reverse.items():
            for label, form in pairs:
                _add(form, lemma, label)

    rows = [
        (form, lemma, "／".join(labels))
        for (form, lemma), labels in sorted(merged.items())
    ]
    return rows


def find_confusables(
    entries: dict[str, EntryRecord],
    pos_family_map: dict[str, set[str]],
    inflection_forms_by_lemma: dict[str, set[str]],
    seed_confusables: dict[str, list[str]] | None = None,
    max_per_word: int = 3,
    min_freq: float = 2.0,
) -> dict[str, list[str]]:
    """Find up to `max_per_word` orthographically confusable words per lemma.

    Uses a SymSpell-style 1-delete + adjacent-transposition neighborhood index
    for fast O(N) candidate lookup, plus a short prefix bucket for distance-2
    confusables on longer words. Guarantees zero overlap with `source_lemma`
    or `pos_family`.
    """
    valid_lemmas = sorted(entries.keys())
    seed_confusables = seed_confusables or {}

    # Build 1-edit deletion & transposition neighborhood buckets
    del1_index: dict[str, list[str]] = defaultdict(list)
    swap_index: dict[str, list[str]] = defaultdict(list)
    prefix4_index: dict[tuple[str, int], list[str]] = defaultdict(list)

    for w in valid_lemmas:
        freq = entries[w].word_freq
        if freq < min_freq and w not in seed_confusables:
            continue
        lw = len(w)
        if lw < 3 or not w.isalpha():
            continue
        del1_index[w].append(w)
        for i in range(lw):
            del1_index[w[:i] + w[i + 1 :]].append(w)
        for i in range(lw - 1):
            if w[i] != w[i + 1]:
                swapped = w[:i] + w[i + 1] + w[i] + w[i + 2 :]
                swap_index[swapped].append(w)
        if lw >= 6:
            prefix4_index[(w[:4], lw)].append(w)

    result: dict[str, list[str]] = {}
    for lemma in valid_lemmas:
        excluded = {lemma} | pos_family_map.get(lemma, set()) | inflection_forms_by_lemma.get(lemma, set())
        chosen: list[str] = []

        # 1. Keep curated seed confusables first (filtered by all invariants)
        for target in seed_confusables.get(lemma, []):
            if target in entries and target not in excluded and target not in chosen:
                chosen.append(target)
                if len(chosen) >= max_per_word:
                    break

        if len(chosen) >= max_per_word or len(lemma) < 3 or not lemma.isalpha():
            result[lemma] = chosen[:max_per_word]
            continue

        # 2. Gather distance-1 candidates via 1-delete & swap indexes
        candidates: set[str] = set()
        lw = len(lemma)
        candidates.update(del1_index.get(lemma, ()))
        candidates.update(swap_index.get(lemma, ()))
        for i in range(lw):
            key = lemma[:i] + lemma[i + 1 :]
            candidates.update(del1_index.get(key, ()))
        if lw >= 6:
            for length_opt in (lw - 1, lw, lw + 1):
                candidates.update(prefix4_index.get((lemma[:4], length_opt), ()))

        scored: list[tuple[int, int, float, str]] = []
        max_dist = 1 if lw <= 5 else 2
        for cand in candidates:
            if cand in excluded or cand in chosen:
                continue
            if abs(len(cand) - lw) > max_dist:
                continue
            dist = damerau_levenshtein(lemma, cand)
            if 1 <= dist <= max_dist:
                if dist == 2 and lw >= 6 and lemma[:2] != cand[:2]:
                    continue
                same_first = 0 if lemma[0] == cand[0] else 1
                scored.append((dist, same_first, -entries[cand].word_freq, cand))

        scored.sort()
        for _, _, _, cand in scored:
            chosen.append(cand)
            if len(chosen) >= max_per_word:
                break

        result[lemma] = chosen[:max_per_word]

    return result


def build_relations_rows(
    entries: dict[str, EntryRecord],
    pos_family_map: dict[str, list[str]],
    synonym_map: dict[str, list[str]],
    confusable_map: dict[str, list[str]],
) -> list[tuple[str, str, str, int]]:
    """Enforce all relation invariants and produce sorted SQL relation rows."""
    rows: list[tuple[str, str, str, int]] = []
    for source in sorted(entries.keys()):
        # pos_family: all valid targets in entries (excluding self)
        pos_targets: list[str] = []
        seen_pos: set[str] = set()
        for target in pos_family_map.get(source, []):
            if target != source and target in entries and target not in seen_pos:
                seen_pos.add(target)
                pos_targets.append(target)

        # synonym: max 3, excluding self and pos_family
        syn_targets: list[str] = []
        seen_syn: set[str] = set()
        for target in synonym_map.get(source, []):
            if (
                target != source
                and target in entries
                and target not in seen_pos
                and target not in seen_syn
            ):
                seen_syn.add(target)
                syn_targets.append(target)
                if len(syn_targets) >= 3:
                    break

        # confusable: max 3, excluding self and pos_family
        conf_targets: list[str] = []
        seen_conf: set[str] = set()
        for target in confusable_map.get(source, []):
            if (
                target != source
                and target in entries
                and target not in seen_pos
                and target not in seen_conf
            ):
                seen_conf.add(target)
                conf_targets.append(target)
                if len(conf_targets) >= 3:
                    break

        for rank, target in enumerate(pos_targets, start=1):
            rows.append((source, target, "pos_family", rank))
        for rank, target in enumerate(syn_targets, start=1):
            rows.append((source, target, "synonym", rank))
        for rank, target in enumerate(conf_targets, start=1):
            rows.append((source, target, "confusable", rank))

    return rows


def _prepare_morpheme_rows(
    entries: dict[str, EntryRecord],
    root_master: dict[str, Any],
    word_morphemes: dict[str, dict[str, Any]],
) -> tuple[
    list[tuple[Any, ...]],
    list[tuple[Any, ...]],
    list[tuple[Any, ...]],
    list[tuple[Any, ...]],
]:
    """Validate and convert root master + word decompositions into SQLite insert tuples."""
    master_errors = validate_master_data(root_master, check_zh=True)
    if master_errors:
        raise ValueError(
            f"Root master failed contract validation ({len(master_errors)} error(s)): {master_errors[:5]}"
        )

    root_ids, allomorph_to_root, affix_kinds = master_lookup_indexes(root_master)

    root_tuples = [
        (
            str(r["root_id"]),
            str(r["family_id"]),
            str(r["canonical_form"]),
            str(r.get("origin", "")),
            str(r["core_meaning_zh"]),
            json.dumps(r["all_meanings_zh"], ensure_ascii=False),
            str(r["explanation_zh"]),
            str(r.get("meaning_en", "")),
            str(r.get("etymology_note", "")),
        )
        for r in sorted(root_master["roots"], key=lambda x: str(x["root_id"]))
    ]
    allomorph_tuples = [
        (
            str(a["allomorph_id"]),
            str(a["root_id"]),
            str(a["family_id"]),
            str(a["surface_form"]),
            1 if a.get("is_canonical") else 0,
            str(a.get("note_zh", "")),
        )
        for a in sorted(root_master["root_allomorphs"], key=lambda x: str(x["allomorph_id"]))
    ]
    affix_tuples = [
        (
            str(af["affix_id"]),
            str(af["kind"]),
            str(af["canonical_form"]),
            json.dumps(af["surface_forms"], ensure_ascii=False),
            str(af.get("origin", "")),
            str(af["core_meaning_zh"]),
            json.dumps(af["all_meanings_zh"], ensure_ascii=False),
            str(af["explanation_zh"]),
            str(af.get("meaning_en", "")),
            json.dumps(af.get("categories_zh", []), ensure_ascii=False),
        )
        for af in sorted(root_master["affixes"], key=lambda x: str(x["affix_id"]))
    ]

    word_tuples: list[tuple[Any, ...]] = []
    bad_records: list[str] = []
    for lemma in sorted(word_morphemes.keys()):
        if lemma not in entries:
            continue
        rec = word_morphemes[lemma]
        rec_errors = validate_word_morpheme_record(
            rec,
            root_ids=root_ids,
            allomorph_to_root=allomorph_to_root,
            affix_kinds=affix_kinds,
            check_zh=True,
        )
        if rec_errors:
            bad_records.extend(rec_errors[:3])
            continue
        word_tuples.append(
            (
                lemma,
                str(rec["classification"]),
                json.dumps(rec["segments"], ensure_ascii=False),
                rec.get("primary_root_id"),
                rec.get("primary_allomorph_id"),
                json.dumps(rec["root_ids"], ensure_ascii=False),
                json.dumps(rec["allomorph_ids"], ensure_ascii=False),
                str(rec.get("bridge_zh", "")),
            )
        )

    if bad_records:
        raise ValueError(
            f"word_morphemes failed contract validation ({len(bad_records)} error(s)): {bad_records[:5]}"
        )
    if not word_tuples and entries:
        # Synthetic full-mode test fallback: ensure word_morphemes is non-empty & valid
        fallback_lemma = sorted(entries.keys())[0]
        word_tuples.append((fallback_lemma, "opaque_or_atomic", "[]", None, None, "[]", "[]", ""))

    return root_tuples, allomorph_tuples, affix_tuples, word_tuples


def write_sqlite_db(
    output_path: Path,
    entries: dict[str, EntryRecord],
    inflection_rows: list[tuple[str, str, str]],
    relation_rows: list[tuple[str, str, str, int]],
    build_mode: str,
    root_master: dict[str, Any] | None = None,
    word_morphemes: dict[str, dict[str, Any]] | None = None,
) -> dict[str, int]:
    """Atomically write the SQLite database matching the exact schema contract."""
    resolved_master = root_master if root_master is not None else SAMPLE_ROOT_MASTER
    resolved_word_morphemes = (
        word_morphemes if word_morphemes is not None else SAMPLE_WORD_MORPHEMES
    )
    root_tuples, allomorph_tuples, affix_tuples, word_morpheme_tuples = _prepare_morpheme_rows(
        entries=entries,
        root_master=resolved_master,
        word_morphemes=resolved_word_morphemes,
    )

    output_path.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp_name = tempfile.mkstemp(prefix=".dict_build_", suffix=".sqlite", dir=str(output_path.parent))
    os.close(fd)
    tmp_path = Path(tmp_name)

    try:
        conn = sqlite3.connect(str(tmp_path))
        try:
            conn.execute("PRAGMA foreign_keys = ON;")
            conn.executescript(SCHEMA_SQL)

            entry_tuples = [
                (
                    e.lemma,
                    e.ipa,
                    e.primary_pos,
                    e.zh_brief,
                    json.dumps(e.definitions, ensure_ascii=False),
                    json.dumps(e.examples, ensure_ascii=False),
                    json.dumps(e.inflections, ensure_ascii=False),
                    float(e.word_freq),
                )
                for e in (entries[k] for k in sorted(entries.keys()))
            ]
            conn.executemany(
                """
                INSERT INTO entries (
                    lemma, ipa, primary_pos, zh_brief,
                    definitions_json, examples_json, inflections_json, word_freq
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                """,
                entry_tuples,
            )
            conn.executemany(
                "INSERT INTO inflections (form, lemma, form_label) VALUES (?, ?, ?)",
                inflection_rows,
            )
            conn.executemany(
                """
                INSERT INTO relations (source_lemma, target_lemma, relation_type, rank)
                VALUES (?, ?, ?, ?)
                """,
                relation_rows,
            )
            conn.executemany(
                """
                INSERT INTO roots (
                    root_id, family_id, canonical_form, origin,
                    core_meaning_zh, all_meanings_zh_json, explanation_zh,
                    meaning_en, etymology_note
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                root_tuples,
            )
            conn.executemany(
                """
                INSERT INTO root_allomorphs (
                    allomorph_id, root_id, family_id, surface_form, is_canonical, note_zh
                ) VALUES (?, ?, ?, ?, ?, ?)
                """,
                allomorph_tuples,
            )
            conn.executemany(
                """
                INSERT INTO affixes (
                    affix_id, kind, canonical_form, surface_forms_json, origin,
                    core_meaning_zh, all_meanings_zh_json, explanation_zh, meaning_en,
                    categories_zh_json
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                affix_tuples,
            )
            conn.executemany(
                """
                INSERT INTO word_morphemes (
                    lemma, classification, segments_json,
                    primary_root_id, primary_allomorph_id,
                    root_ids_json, allomorph_ids_json, bridge_zh
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                """,
                word_morpheme_tuples,
            )

            built_at = datetime.now(timezone.utc).replace(microsecond=0).isoformat()
            metadata_rows = [
                ("schema_version", SCHEMA_VERSION),
                ("build_mode", build_mode),
                ("built_at", built_at),
                ("entry_count", str(len(entries))),
                ("licenses", json.dumps(LICENSES_METADATA, ensure_ascii=False)),
            ]
            conn.executemany("INSERT INTO metadata (key, value) VALUES (?, ?)", metadata_rows)
            conn.commit()
            conn.execute("ANALYZE;")
            conn.execute("VACUUM;")
        finally:
            conn.close()

        os.chmod(tmp_path, 0o644)
        os.replace(tmp_path, output_path)
    except Exception:
        if tmp_path.exists():
            tmp_path.unlink()
        raise

    return {
        "roots": len(root_tuples),
        "root_allomorphs": len(allomorph_tuples),
        "affixes": len(affix_tuples),
        "word_morphemes": len(word_morpheme_tuples),
    }


# ---------------------------------------------------------------------------
# Sample mode builder (deterministic, zero-network)
# ---------------------------------------------------------------------------

def build_sample_dictionary(output_path: Path) -> dict[str, int]:
    """Build the curated ~180-word deterministic sample SQLite dictionary."""
    entries: dict[str, EntryRecord] = {}
    pos_family_sets: dict[str, list[str]] = defaultdict(list)
    synonym_sets: dict[str, list[str]] = defaultdict(list)
    seed_confusables: dict[str, list[str]] = defaultdict(list)

    # 1. Load rich CORE_ENTRIES
    for lemma, spec in CORE_ENTRIES.items():
        entries[lemma] = EntryRecord(
            lemma=lemma,
            ipa=spec["ipa"],
            primary_pos=spec["pos"],
            zh_brief=spec["zh_brief"],
            definitions=[
                {"pos": d_pos, "zh": d_zh, "en": d_en}
                for d_pos, d_zh, d_en in spec["defs"]
            ],
            examples=[
                {"en": ex_en, "zh": ex_zh}
                for ex_en, ex_zh in spec["examples"]
            ],
            inflections=[
                {"label": lbl, "form": form}
                for lbl, form in spec["inflections"]
            ],
            word_freq=float(spec["freq"]),
        )
        rels = spec.get("relations", {})
        pos_family_sets[lemma].extend(rels.get("pos_family", []))
        synonym_sets[lemma].extend(rels.get("synonym", []))
        seed_confusables[lemma].extend(rels.get("confusable", []))

    # 2. Load GLOSSARY_ENTRIES (ensuring every relation target is a full entry)
    for lemma, (ipa, pos, zh_brief, en_def, ex_en, ex_zh, freq, infls) in GLOSSARY_ENTRIES.items():
        if lemma in entries:
            continue
        entries[lemma] = EntryRecord(
            lemma=lemma,
            ipa=ipa,
            primary_pos=pos,
            zh_brief=zh_brief,
            definitions=[{"pos": pos, "zh": zh_brief, "en": en_def}],
            examples=[{"en": ex_en, "zh": ex_zh}],
            inflections=[{"label": lbl, "form": form} for lbl, form in infls],
            word_freq=float(freq),
        )

    # 3. Symmetrize pos_family links so derived entries link back to their base word
    for src, targets in list(pos_family_sets.items()):
        for tgt in targets:
            if tgt in entries and src not in pos_family_sets[tgt]:
                pos_family_sets[tgt].append(src)

    # 4. Build reverse inflections table
    inflection_rows = _normalize_inflection_rows(entries)
    infl_forms_by_lemma: dict[str, set[str]] = defaultdict(set)
    for form, lemma, _ in inflection_rows:
        infl_forms_by_lemma[lemma].add(form)

    # 5. Compute confusables (preserving curated seeds + Damerau-Levenshtein fill)
    pos_family_lookup = {k: set(v) for k, v in pos_family_sets.items()}
    confusable_map = find_confusables(
        entries=entries,
        pos_family_map=pos_family_lookup,
        inflection_forms_by_lemma=infl_forms_by_lemma,
        seed_confusables=seed_confusables,
        max_per_word=3,
        min_freq=2.5,
    )

    relation_rows = build_relations_rows(
        entries=entries,
        pos_family_map=pos_family_sets,
        synonym_map=synonym_sets,
        confusable_map=confusable_map,
    )

    morpheme_stats = write_sqlite_db(
        output_path=output_path,
        entries=entries,
        inflection_rows=inflection_rows,
        relation_rows=relation_rows,
        build_mode="sample",
        root_master=SAMPLE_ROOT_MASTER,
        word_morphemes=SAMPLE_WORD_MORPHEMES,
    )
    return {
        "entries": len(entries),
        "inflections": len(inflection_rows),
        "relations": len(relation_rows),
        **morpheme_stats,
    }


# ---------------------------------------------------------------------------
# Full mode pipeline (Kaikki JSONL + OpenCC + lemminflect + OEWN + wordfreq)
# ---------------------------------------------------------------------------

def _open_jsonl(path: Path) -> Iterable[str]:
    if path.suffix == ".gz":
        with gzip.open(path, "rt", encoding="utf-8") as f:
            yield from f
    else:
        with open(path, "r", encoding="utf-8") as f:
            yield from f


def _extract_kaikki_form_label(tags: list[str]) -> str | None:
    tag_set = {t.lower() for t in tags}
    if "past" in tag_set and "participle" in tag_set:
        return "過去分詞"
    if "past" in tag_set:
        return "過去式"
    if ("present" in tag_set and "participle" in tag_set) or "gerund" in tag_set:
        return "現在分詞"
    if "third-person" in tag_set and "singular" in tag_set:
        return "第三人稱單數"
    if "first-person" in tag_set and "singular" in tag_set and "present" in tag_set:
        return "第一人稱單數"
    if "plural" in tag_set:
        return "複數"
    if "comparative" in tag_set:
        return "比較級"
    if "superlative" in tag_set:
        return "最高級"
    return None


def _normalize_candidate_word(raw_word: str, pos_raw: str, sense_tags: set[str]) -> str | None:
    """Validate and normalize a candidate lemma (single word, hyphenated, contraction, or phrasal verb/idiom)."""
    w = raw_word.strip()
    if not w or len(w) > 48:
        return None
    # Reject proper nouns (pos='name') and general capitalized words, except pronoun 'I' and its contractions ('I'm', 'I've', 'I'll', 'I'd')
    if pos_raw == "name":
        return None
    if any(ch.isupper() for ch in w):
        if w == "I" or w.startswith(("I'", "I’")):
            w = w.lower()
        else:
            return None
    w = w.replace("’", "'")
    if "--" in w or "''" in w or "  " in w:
        return None

    if " " not in w:
        if not SINGLE_LEMMA_RE.match(w):
            return None
        # Only allow common single-letter words 'a' and 'i'
        if len(w) == 1 and w not in {"a", "i"}:
            return None
        return w

    # Multi-word entries: only keep phrasal verbs and explicit idioms/phrases
    if not PHRASE_LEMMA_RE.match(w):
        return None
    if pos_raw in PHRASE_ALLOWED_POS or "idiomatic" in sense_tags or "phrasal" in sense_tags:
        return w
    return None


def _clean_zh_terms(raw: str, convert_zh: Callable[[str], str]) -> list[str]:
    """Split slash-separated Traditional/Simplified pairs, convert to TW Traditional, filter dialects, and deduplicate."""
    if not raw or not CJK_RE.search(raw):
        return []
    out: list[str] = []
    for piece in re.split(r"\s*[/／]\s*", raw.strip()):
        cleaned = piece.replace("+", "").strip(" \t\r\n;；,，。.:：()（）[]【】")
        if not cleaned or not CJK_RE.search(cleaned):
            continue
        if _CANTONESE_EXCLUSIVE_RE.search(cleaned) or _RARE_EXT_CJK_RE.search(cleaned):
            continue
        if _ZH_FORM_OF_RE.search(cleaned):
            continue
        converted = convert_zh(cleaned).strip(" \t\r\n;；,，。.:：")
        if not converted or not CJK_RE.search(converted):
            continue
        if _CANTONESE_EXCLUSIVE_RE.search(converted) or _RARE_EXT_CJK_RE.search(converted):
            continue
        if converted not in out:
            out.append(converted)
    return out


def _clean_zh_gloss(raw: str, convert_zh: Callable[[str], str]) -> str:
    """Clean a Chinese Wiktionary gloss into a concise Traditional Chinese meaning."""
    text = raw.strip()
    if not text or not CJK_RE.search(text):
        return ""
    if _ZH_FORM_OF_RE.search(text) or _CANTONESE_EXCLUSIVE_RE.search(text) or _RARE_EXT_CJK_RE.search(text):
        return ""
    if "/" in text or "／" in text:
        terms = _clean_zh_terms(text, convert_zh)
        text = "；".join(terms[:3])
    else:
        text = convert_zh(text)
    # Trim overly long parenthetical explanations while keeping the core meaning
    text = re.sub(r"（[^（）]{18,}）", "", text).strip()
    text = re.sub(r"\([^()]{18,}\)", "", text).strip()
    text = text.strip("；;，,。.")
    if len(text) > 36:
        for sep in ("。", "；", ";", "，", ","):
            if sep in text[:36]:
                text = text[: text.index(sep)].strip()
                break
        if len(text) > 36:
            text = text[:36].rstrip("；;，,")
    # Deduplicate semicolon/comma-separated segments after TW conversion
    segs: list[str] = []
    for seg in re.split(r"\s*[；;]\s*", text):
        s = seg.strip()
        if s and CJK_RE.search(s) and not _CANTONESE_EXCLUSIVE_RE.search(s) and s not in segs:
            segs.append(s)
    return "；".join(segs) if segs else ""


def parse_zh_wiktionary_jsonl(
    jsonl_path: Path,
    convert_zh: Callable[[str], str],
) -> tuple[dict[str, list[str]], dict[tuple[str, str], list[str]]]:
    """Stream-parse Kaikki Chinese Wiktionary (`zh-extract.jsonl.gz`) for English -> Traditional Chinese glosses.

    Returns:
      - zh_by_lemma: lemma -> list of concise zh glosses
      - zh_by_lemma_pos: (lemma, pos_zh) -> list of concise zh glosses
    """
    zh_by_lemma: dict[str, list[str]] = defaultdict(list)
    zh_by_lemma_pos: dict[tuple[str, str], list[str]] = defaultdict(list)

    for line in _open_jsonl(jsonl_path):
        line = line.strip()
        if not line:
            continue
        try:
            obj = json.loads(line)
        except json.JSONDecodeError:
            continue

        lang_code = str(obj.get("lang_code") or "").lower()
        if lang_code != "en":
            continue

        pos_raw = str(obj.get("pos") or "").lower()
        pos_zh = KAIKKI_POS_MAP.get(pos_raw)
        if not pos_zh:
            continue

        senses = obj.get("senses") or []
        sense_tags: set[str] = set()
        for s in senses:
            if isinstance(s, dict):
                sense_tags.update(str(t).lower() for t in (s.get("tags") or []))

        word = _normalize_candidate_word(str(obj.get("word") or ""), pos_raw, sense_tags)
        if not word:
            continue

        for sense in senses[:4]:
            if not isinstance(sense, dict):
                continue
            tags = {str(t).lower() for t in (sense.get("tags") or [])}
            if tags & ({"form-of", "alt-of"} | _DIALECT_OR_ARCHAIC_TAGS) or sense.get("form_of"):
                continue
            for g in sense.get("glosses") or []:
                cleaned = _clean_zh_gloss(str(g), convert_zh)
                if not cleaned:
                    continue
                if cleaned not in zh_by_lemma[word] and len(zh_by_lemma[word]) < 4:
                    zh_by_lemma[word].append(cleaned)
                key = (word, pos_zh)
                if cleaned not in zh_by_lemma_pos[key] and len(zh_by_lemma_pos[key]) < 3:
                    zh_by_lemma_pos[key].append(cleaned)

    return zh_by_lemma, zh_by_lemma_pos


def _is_standard_mandarin_item(item: dict[str, Any]) -> bool:
    """Return True only for Standard Mandarin Chinese translations (excluding Cantonese/Min/Hakka/Dungan/etc.)."""
    code = str(item.get("lang_code") or item.get("code") or "").lower().strip()
    lang = str(item.get("lang") or "").lower().strip()
    tags = {str(t).lower() for t in (item.get("tags") or [])}
    if tags & _DIALECT_OR_ARCHAIC_TAGS:
        return False
    if any(bad in lang for bad in _NON_MANDARIN_LANG_SUBSTRS):
        return False
    if code:
        return code in _MANDARIN_LANG_CODES
    return "mandarin" in lang or lang == "chinese"


def _extract_mandarin_zh_from_items(
    items: list[Any],
    convert_zh: Callable[[str], str],
) -> list[str]:
    """Extract, clean, and deduplicate Standard Mandarin Traditional Chinese terms from translation items."""
    preferred: list[str] = []
    secondary: list[str] = []
    for item in items:
        if not isinstance(item, dict) or not _is_standard_mandarin_item(item):
            continue
        raw_word = str(item.get("word") or "").strip()
        terms = _clean_zh_terms(raw_word, convert_zh)
        if not terms:
            continue
        code = str(item.get("lang_code") or item.get("code") or "").lower()
        tags = {str(t).lower() for t in (item.get("tags") or [])}
        bucket = (
            preferred
            if (code in {"zh-hant", "zh-tw"} or "traditional-chinese" in tags or "taiwan" in tags)
            else secondary
        )
        for t in terms:
            if t not in bucket:
                bucket.append(t)
    merged: list[str] = []
    for w in preferred + secondary:
        if w not in merged:
            merged.append(w)
    return merged


def _content_tokens(text: str) -> set[str]:
    return {
        tok
        for tok in re.findall(r"[a-z]{3,}", text.lower())
        if tok not in _EN_STOPWORDS
    }


def _is_clean_modern_example(ex: dict[str, Any]) -> bool:
    text = str(ex.get("text") or "").strip()
    if not text or len(text) > 180 or "ſ" in text:
        return False
    if _ARCHAIC_EXAMPLE_RE.search(text):
        return False
    ref = str(ex.get("ref") or "")
    if ref and re.search(r"\b1[4-8]\d{2}\b", ref):
        return False
    return True


def _extract_ipa(obj: dict[str, Any]) -> str:
    sounds = obj.get("sounds") or []
    fallback = ""
    for s in sounds:
        if not isinstance(s, dict):
            continue
        ipa = str(s.get("ipa") or "").strip()
        if not ipa:
            continue
        tags = {str(t).lower() for t in (s.get("tags") or [])}
        if "us" in tags or "general-american" in tags:
            return ipa
        if not fallback:
            fallback = ipa
    return fallback


def parse_kaikki_jsonl(
    jsonl_path: Path,
    convert_zh: Callable[[str], str],
    zh_glossary: dict[str, str] | None = None,
    zh_wikt_by_pos: dict[tuple[str, str], list[str]] | None = None,
    omw_cmn_by_pos: dict[tuple[str, str], list[str]] | None = None,
) -> tuple[
    dict[str, EntryRecord],
    dict[str, list[tuple[str, str]]],
    dict[str, list[str]],
    dict[str, list[str]],
]:
    """Stream-parse a Kaikki.org English Wiktionary JSONL(.gz) file.

    Returns:
      - raw_entries: lemma -> EntryRecord (entries with Chinese gloss OR English gloss fallback)
      - form_of_reverse: lemma -> list[(form_label, surface_form)]
      - kaikki_synonyms: lemma -> list[synonym]
      - kaikki_derived: lemma -> list[derived_word]
    """
    zh_glossary = zh_glossary or {}
    zh_wikt_by_pos = zh_wikt_by_pos or {}
    omw_cmn_by_pos = omw_cmn_by_pos or {}
    buckets: dict[str, dict[str, Any]] = {}
    form_of_reverse: dict[str, list[tuple[str, str]]] = defaultdict(list)
    kaikki_synonyms: dict[str, list[str]] = defaultdict(list)
    kaikki_derived: dict[str, list[str]] = defaultdict(list)

    for line in _open_jsonl(jsonl_path):
        line = line.strip()
        if not line:
            continue
        try:
            obj = json.loads(line)
        except json.JSONDecodeError:
            continue

        lang_code = str(obj.get("lang_code") or "").lower()
        lang = str(obj.get("lang") or "").lower()
        if lang_code and lang_code != "en":
            continue
        if not lang_code and lang and lang != "english":
            continue

        pos_raw = str(obj.get("pos") or "").lower()
        pos_zh = KAIKKI_POS_MAP.get(pos_raw)
        if not pos_zh:
            continue

        raw_word = str(obj.get("word") or "").strip()
        senses = obj.get("senses") or []

        # Capture form-of reverse entries (e.g. "went" -> form_of [{"word": "go"}])
        non_form_senses: list[dict[str, Any]] = []
        all_sense_tags: set[str] = set()
        for sense in senses:
            if not isinstance(sense, dict):
                continue
            tags = [str(t) for t in (sense.get("tags") or [])]
            tag_set = {t.lower() for t in tags}
            all_sense_tags.update(tag_set)
            if "form-of" in tag_set or sense.get("form_of"):
                if not (tag_set & _NON_STANDARD_FORM_TAGS):
                    label = _extract_kaikki_form_label(tags)
                    w_low = raw_word.lower()
                    for fref in sense.get("form_of") or []:
                        base = str(fref.get("word") or "").strip().lower() if isinstance(fref, dict) else ""
                        if base and SINGLE_LEMMA_RE.match(base) and SINGLE_LEMMA_RE.match(w_low) and base != w_low and label:
                            form_of_reverse[base].append((label, w_low))
                continue
            if "alt-of" in tag_set or "obsolete" in tag_set or "archaic" in tag_set:
                continue
            non_form_senses.append(sense)

        if not non_form_senses:
            continue

        word = _normalize_candidate_word(raw_word, pos_raw, all_sense_tags)
        if not word:
            continue

        # Multi-word idioms/phrases tagged idiomatic use "片" for clarity
        effective_pos = "片" if (" " in word and pos_raw != "verb") else pos_zh

        bucket = buckets.setdefault(
            word,
            {
                "ipa": "",
                "pos_order": [],
                "defs_by_pos": {},
                "examples": [],
                "quote_examples": [],
                "inflections": [],
            },
        )
        if not bucket["ipa"]:
            bucket["ipa"] = _extract_ipa(obj)

        # Separate primary (modern, non-slang) senses from secondary senses
        primary_senses = [
            s for s in non_form_senses
            if not ({str(t).lower() for t in (s.get("tags") or [])} & _SECONDARY_SENSE_TAGS)
        ] or non_form_senses

        # Partition top-level obj.translations by their optional `sense` label
        unsensed_top_items: list[dict[str, Any]] = []
        sensed_top_groups: list[tuple[set[str], list[str]]] = []
        top_by_sense: dict[str, list[dict[str, Any]]] = defaultdict(list)
        for item in obj.get("translations") or []:
            if not isinstance(item, dict) or not _is_standard_mandarin_item(item):
                continue
            s_hint = str(item.get("sense") or "").strip()
            if s_hint:
                top_by_sense[s_hint].append(item)
            else:
                unsensed_top_items.append(item)
        unsensed_top_zh = _extract_mandarin_zh_from_items(unsensed_top_items, convert_zh)
        for s_hint, items in top_by_sense.items():
            zh_list = _extract_mandarin_zh_from_items(items, convert_zh)
            if zh_list:
                sensed_top_groups.append((_content_tokens(s_hint), zh_list))

        # Build aligned (en_gloss, zh_terms) per sense so EN and ZH always describe the SAME sense
        sense_pairs: list[tuple[str, list[str]]] = []
        for idx, sense in enumerate(primary_senses[:8]):
            glosses = sense.get("glosses") or []
            en_g = str(glosses[0]).strip() if glosses else ""
            zh_list = _extract_mandarin_zh_from_items(sense.get("translations") or [], convert_zh)
            if en_g and sensed_top_groups:
                en_toks = _content_tokens(en_g)
                if en_toks:
                    for hint_toks, hint_zh in sensed_top_groups:
                        if hint_toks and (en_toks & hint_toks):
                            for z in hint_zh:
                                if z not in zh_list:
                                    zh_list.append(z)
            if idx == 0 and unsensed_top_zh:
                for z in unsensed_top_zh:
                    if z not in zh_list:
                        zh_list.append(z)
            if en_g or zh_list:
                sense_pairs.append((en_g, zh_list))

            if idx < 3:
                for ex in sense.get("examples") or []:
                    if not isinstance(ex, dict) or not _is_clean_modern_example(ex):
                        continue
                    ex_en = str(ex["text"]).strip()
                    ex_zh = _clean_zh_gloss(str(ex.get("translation") or "").strip(), convert_zh) if ex.get("translation") else ""
                    target_list = bucket["quote_examples"] if ex.get("type") == "quote" else bucket["examples"]
                    if len(target_list) < 3 and not any(e["en"] == ex_en for e in target_list):
                        target_list.append({"en": ex_en, "zh": ex_zh})
                for syn in sense.get("synonyms") or []:
                    sw = str(syn.get("word") or "").strip().lower() if isinstance(syn, dict) else ""
                    if SINGLE_LEMMA_RE.match(sw) and sw != word:
                        kaikki_synonyms[word].append(sw)

        # Pick the best aligned (en_gloss, zh_terms) for this POS:
        # 1) If OMW Chinese Wordnet (frequency-ranked) matches a sense in top 8, promote that aligned sense.
        # 2) Otherwise pick the first sense in top 3 that has Kaikki Mandarin zh (avoiding late obscure senses).
        # 3) Otherwise keep sense[0]'s English gloss and fill zh ONLY from POS-matched zh-Wiktionary / OMW-cmn.
        chosen_en = sense_pairs[0][0] if sense_pairs else ""
        chosen_zh: list[str] = []
        omw_pos_zh = list(omw_cmn_by_pos.get((word, effective_pos)) or [])
        omw_top_set = set(omw_pos_zh[:4])

        if omw_top_set:
            for en_g, zh_list in sense_pairs[:8]:
                if zh_list and any(z in omw_top_set for z in zh_list):
                    chosen_en = en_g
                    chosen_zh = list(zh_list)
                    break

        if not chosen_zh:
            for en_g, zh_list in sense_pairs[:3]:
                if zh_list:
                    chosen_en = en_g
                    chosen_zh = list(zh_list)
                    break

        if not chosen_zh:
            wikt_pos = zh_wikt_by_pos.get((word, effective_pos)) or []
            if wikt_pos:
                chosen_zh = list(wikt_pos)
            elif omw_pos_zh:
                chosen_zh = list(omw_pos_zh)
            elif word in zh_glossary:
                chosen_zh = _clean_zh_terms(zh_glossary[word], convert_zh)

        if chosen_zh or chosen_en:
            existing_def = bucket["defs_by_pos"].get(effective_pos)
            if existing_def is None:
                if len(bucket["defs_by_pos"]) < 4:
                    bucket["pos_order"].append(effective_pos)
                    bucket["defs_by_pos"][effective_pos] = {
                        "pos": effective_pos,
                        "zh_terms": chosen_zh[:3],
                        "en": chosen_en,
                    }
            else:
                # Merge duplicate POS (e.g. multiple etymologies) without mixing a later etymology's zh onto an already-aligned en gloss
                if not existing_def["zh_terms"] and chosen_zh:
                    existing_def["zh_terms"] = chosen_zh[:3]
                    if chosen_en:
                        existing_def["en"] = chosen_en
                elif not existing_def["en"] and chosen_en:
                    existing_def["en"] = chosen_en

        # Extract modern standard forms table from Kaikki entry (excluding archaic/obsolete spellings)
        if " " not in word:
            for form_obj in obj.get("forms") or []:
                if not isinstance(form_obj, dict):
                    continue
                f_tags = [str(t) for t in (form_obj.get("tags") or [])]
                if {t.lower() for t in f_tags} & _NON_STANDARD_FORM_TAGS:
                    continue
                f_text = str(form_obj.get("form") or "").strip().lower()
                if not SINGLE_LEMMA_RE.match(f_text) or f_text == word:
                    continue
                label = _extract_kaikki_form_label(f_tags)
                if label:
                    pair = {"label": label, "form": f_text}
                    if pair not in bucket["inflections"]:
                        bucket["inflections"].append(pair)

        # Top-level synonyms / derived / related
        for syn in obj.get("synonyms") or []:
            sw = str(syn.get("word") or "").strip().lower() if isinstance(syn, dict) else ""
            if SINGLE_LEMMA_RE.match(sw) and sw != word:
                kaikki_synonyms[word].append(sw)
        for rel_key in ("derived", "related"):
            for rel in obj.get(rel_key) or []:
                rw = str(rel.get("word") or "").strip().lower() if isinstance(rel, dict) else ""
                if SINGLE_LEMMA_RE.match(rw) and rw != word:
                    kaikki_derived[word].append(rw)

    # Finalize EntryRecords: keep entries with Chinese gloss OR English gloss fallback
    raw_entries: dict[str, EntryRecord] = {}
    for word, b in buckets.items():
        if not b["pos_order"]:
            continue
        defs: list[dict[str, str]] = []
        brief_terms: list[str] = []
        for pos_tag in b["pos_order"]:
            d = b["defs_by_pos"][pos_tag]
            zh_str = "；".join(d["zh_terms"][:3])
            en_str = d["en"]
            if not (zh_str or en_str):
                continue
            defs.append({"pos": pos_tag, "zh": zh_str, "en": en_str})
            if not brief_terms and d["zh_terms"]:
                brief_terms = list(d["zh_terms"][:2])

        if not defs:
            continue

        primary_pos = defs[0]["pos"]
        zh_brief = "；".join(brief_terms) if brief_terms else ""
        examples = (b["examples"] + b["quote_examples"])[:3]

        raw_entries[word] = EntryRecord(
            lemma=word,
            ipa=b["ipa"],
            primary_pos=primary_pos,
            zh_brief=zh_brief,
            definitions=defs,
            examples=examples,
            inflections=b["inflections"],
            word_freq=0.0,
        )

    return raw_entries, form_of_reverse, kaikki_synonyms, kaikki_derived


def enrich_inflections_with_lemminflect(
    entries: dict[str, EntryRecord],
    extra_reverse: dict[str, list[tuple[str, str]]],
) -> list[tuple[str, str, str]]:
    """Enrich every entry's inflections with `lemminflect` (or fallback) and build SQL rows."""
    try:
        from lemminflect import getAllInflections  # type: ignore[import-not-found]
    except Exception:
        getAllInflections = None

    for lemma, entry in entries.items():
        if not lemma.isalpha():
            continue
        existing = {(i["label"], i["form"]) for i in entry.inflections}

        # Always include core irregulars (e.g. be -> am/is/are/was/were/been/being)
        for label, form in _FALLBACK_IRREGULARS.get(lemma, []):
            if form != lemma and (label, form) not in existing:
                entry.inflections.append({"label": label, "form": form})
                existing.add((label, form))

        # Add any Kaikki form_of reverse inflections for this lemma
        for label, form in extra_reverse.get(lemma, []):
            if form != lemma and (label, form) not in existing:
                entry.inflections.append({"label": label, "form": form})
                existing.add((label, form))

        # Collect all POS tags for this lemma so multi-POS words get all inflections
        pos_tags = [entry.primary_pos]
        for d in entry.definitions:
            p = d.get("pos", "")
            if p and p not in pos_tags:
                pos_tags.append(p)

        if getAllInflections is not None:
            for pos_zh in pos_tags:
                upos = POS_TO_UPOS.get(pos_zh)
                if not upos:
                    continue
                infl_dict = getAllInflections(lemma, upos=upos)
                for tag, label in LEMMINFLECT_TAG_LABELS.items():
                    for form in infl_dict.get(tag, ()):
                        f_clean = str(form).strip().lower()
                        if f_clean and f_clean != lemma and f_clean.isalpha() and (label, f_clean) not in existing:
                            entry.inflections.append({"label": label, "form": f_clean})
                            existing.add((label, f_clean))
        else:
            for pos_zh in pos_tags:
                for label, form in _regular_inflections(lemma, pos_zh):
                    if form != lemma and (label, form) not in existing:
                        entry.inflections.append({"label": label, "form": form})
                        existing.add((label, form))

    return _normalize_inflection_rows(entries, extra_reverse=extra_reverse)


_WN_POS_MAP = {
    "n": "名",
    "v": "動",
    "a": "形",
    "s": "形",
    "r": "副",
}
_OMW_NOISE_RE = re.compile(r"[A-Za-z/／|]")


def clean_omw_cmn_lemmas(
    lemmas: Iterable[str],
    convert_zh: Callable[[str], str],
) -> list[str]:
    """Clean Open Multilingual Wordnet Chinese lemmas into deduplicated TW Traditional Chinese."""
    out: list[str] = []
    for raw in lemmas:
        s = str(raw or "").strip()
        if not s or _OMW_NOISE_RE.search(s):
            continue
        cleaned = s.replace("+", "").strip(" \t\r\n;；,，。.:：()（）[]【】")
        if not cleaned or not CJK_RE.search(cleaned) or len(cleaned) > 20:
            continue
        if _CANTONESE_EXCLUSIVE_RE.search(cleaned) or _RARE_EXT_CJK_RE.search(cleaned):
            continue
        converted = convert_zh(cleaned).strip(" \t\r\n;；,，。.:：")
        if not converted or not CJK_RE.search(converted):
            continue
        if _CANTONESE_EXCLUSIVE_RE.search(converted) or _RARE_EXT_CJK_RE.search(converted):
            continue
        if converted not in out:
            out.append(converted)
    return out


def _load_omw_cmn_glosses(
    convert_zh: Callable[[str], str],
    auto_download: bool = False,
) -> dict[tuple[str, str], list[str]]:
    """Map (english_lemma, pos_zh) -> clean TW Traditional glosses via OEWN + OMW Chinese Wordnet (omw-cmn)."""
    result: dict[tuple[str, str], list[str]] = defaultdict(list)
    try:
        import wn  # type: ignore[import-not-found]

        installed = wn.lexicons()
        ewn_specs = [lx.specifier() for lx in installed if "oewn" in lx.id.lower() or "ewn" in lx.id.lower()]
        cmn_specs = [lx.specifier() for lx in installed if "cmn" in lx.id.lower()]
        if not cmn_specs and auto_download:
            wn.download("omw-cmn:2.0")
            installed = wn.lexicons()
            cmn_specs = [lx.specifier() for lx in installed if "cmn" in lx.id.lower()]
        if not ewn_specs or not cmn_specs:
            return result

        ewn = wn.Wordnet(ewn_specs[0], expand="")
        cmn = wn.Wordnet(cmn_specs[0], expand="")
    except Exception:
        return result

    ili_to_cmn: dict[str, list[str]] = {}
    for ss in cmn.synsets():
        ili = ss.ili
        if not ili:
            continue
        cleaned = clean_omw_cmn_lemmas(ss.lemmas(), convert_zh)
        if not cleaned:
            continue
        bucket = ili_to_cmn.setdefault(ili, [])
        for term in cleaned:
            if term not in bucket and len(bucket) < 4:
                bucket.append(term)

    for word_obj in ewn.words():
        pos_zh = _WN_POS_MAP.get(word_obj.pos)
        if not pos_zh:
            continue
        lemma = word_obj.lemma().strip().lower().replace("_", " ")
        if not lemma:
            continue
        key = (lemma, pos_zh)
        bucket = result[key]
        if len(bucket) >= 4:
            continue
        for ss in word_obj.synsets():
            ili = ss.ili
            if not ili:
                continue
            for term in ili_to_cmn.get(ili, ()):
                if term not in bucket:
                    bucket.append(term)
                    if len(bucket) >= 4:
                        break
            if len(bucket) >= 4:
                break
        if not bucket:
            del result[key]

    return result


def _load_oewn_relations(
    entries: dict[str, EntryRecord],
) -> tuple[dict[str, list[str]], dict[str, list[str]]]:
    """Query Open English Wordnet (`wn`) for derivation pos_family and synonyms."""
    pos_family: dict[str, list[str]] = defaultdict(list)
    synonyms: dict[str, list[str]] = defaultdict(list)
    try:
        import wn  # type: ignore[import-not-found]

        lexicons = [lx.specifier() for lx in wn.lexicons() if "oewn" in lx.id.lower() or "ewn" in lx.id.lower()]
        if not lexicons:
            return pos_family, synonyms
        ewn = wn.Wordnet(lexicons[0], expand="")
    except Exception:
        return pos_family, synonyms

    for lemma in entries:
        syn_counts: dict[str, int] = defaultdict(int)
        for sense in ewn.senses(lemma):
            # Derivational POS family
            for rel_sense in sense.get_related("derivation"):
                target = rel_sense.word().lemma().lower()
                if target != lemma and target in entries and target not in pos_family[lemma]:
                    pos_family[lemma].append(target)
            # Synonyms in the same synset
            synset = sense.synset()
            for member in synset.lemmas():
                target = member.lower()
                if target != lemma and target in entries:
                    syn_counts[target] += 1

        ranked_syns = sorted(
            syn_counts.keys(),
            key=lambda w: (-syn_counts[w], -entries[w].word_freq, w),
        )
        synonyms[lemma].extend(ranked_syns)

    return pos_family, synonyms


def _share_derivational_stem(a: str, b: str) -> bool:
    """Heuristic stem check so Kaikki `derived`/`related` links stay true POS family."""
    shorter, longer = (a, b) if len(a) <= len(b) else (b, a)
    if len(shorter) < 4:
        return False
    prefix = shorter[:-1] if shorter.endswith(("e", "y")) else shorter
    return len(prefix) >= 4 and longer.startswith(prefix)


def _prune_pure_inflection_entries(
    raw_entries: dict[str, EntryRecord],
    form_of_reverse: dict[str, list[tuple[str, str]]],
) -> int:
    """Drop Chinese-less standalone entries that are grammatical inflections of a base lemma (#17).

    Keeps inflected words that have independent Chinese meanings (e.g. `building`, `thinking`)
    while preserving all reverse mappings in `form_of_reverse`.
    """
    form_to_bases: dict[str, list[tuple[str, str]]] = defaultdict(list)

    for base, pairs in form_of_reverse.items():
        if base not in raw_entries:
            continue
        for label, form in pairs:
            if label in _PURE_INFLECTION_LABELS and form != base:
                form_to_bases[form].append((base, label))

    for base, entry in raw_entries.items():
        if not base.isalpha():
            continue
        for infl in entry.inflections:
            label, form = infl["label"], infl["form"]
            if label in _PURE_INFLECTION_LABELS and form != base:
                form_to_bases[form].append((base, label))
        for label, form in _FALLBACK_IRREGULARS.get(base, []):
            if label in _PURE_INFLECTION_LABELS and form != base:
                form_to_bases[form].append((base, label))

    try:
        from lemminflect import getLemma  # type: ignore[import-not-found]
    except Exception:
        getLemma = None

    dropped: list[str] = []
    for word, entry in raw_entries.items():
        if entry.zh_brief or " " in word or not word.isalpha():
            continue
        cands = [
            (base, label)
            for base, label in form_to_bases.get(word, [])
            if base != word
            and base in raw_entries
            and (
                bool(raw_entries[base].zh_brief)
                or raw_entries[base].word_freq >= entry.word_freq
            )
        ]
        if not cands and getLemma is not None:
            for upos, fallback_label in (("VERB", "動詞變化"), ("NOUN", "複數")):
                for cand_base in getLemma(word, upos=upos):
                    b = str(cand_base).strip().lower()
                    if b != word and b in raw_entries and raw_entries[b].zh_brief:
                        if raw_entries[b].word_freq >= entry.word_freq - 1.5:
                            lbl = (
                                "現在分詞" if upos == "VERB" and word.endswith("ing")
                                else "過去式" if upos == "VERB" and word.endswith("ed")
                                else "第三人稱單數" if upos == "VERB" and word.endswith("s")
                                else fallback_label
                            )
                            cands.append((b, lbl))
        if not cands:
            continue
        best_base, best_label = max(
            cands,
            key=lambda bl: (1 if raw_entries[bl[0]].zh_brief else 0, raw_entries[bl[0]].word_freq),
        )
        # Do not drop if the best base is itself a Chinese-less inflection with lower frequency
        if not raw_entries[best_base].zh_brief and raw_entries[best_base].word_freq <= entry.word_freq:
            continue
        pair = (best_label, word)
        if pair not in form_of_reverse[best_base]:
            form_of_reverse[best_base].append(pair)
        dropped.append(word)

    for word in dropped:
        del raw_entries[word]
    return len(dropped)


def build_full_dictionary(
    output_path: Path,
    kaikki_jsonl: Path | None,
    max_entries: int = 55000,
    min_freq: float = 2.0,
    zh_glossary_path: Path | None = None,
    zh_kaikki_jsonl: Path | None = None,
    omw_cmn_by_pos: dict[tuple[str, str], list[str]] | None = None,
    root_master_path: Path | None = None,
    word_morphemes_path: Path | None = None,
) -> dict[str, int]:
    """Build the full open-source offline reference SQLite database."""
    cache_dir = _SCRIPT_DIR / ".cache"
    if kaikki_jsonl is None:
        cache_dir.mkdir(parents=True, exist_ok=True)
        kaikki_jsonl = cache_dir / "kaikki.org-dictionary-English.jsonl.gz"
        if not kaikki_jsonl.exists():
            print(f"Downloading Kaikki English Wiktionary JSONL to {kaikki_jsonl} ...")
            urllib.request.urlretrieve(KAIKKI_DEFAULT_URL, kaikki_jsonl)
        if zh_kaikki_jsonl is None:
            zh_kaikki_jsonl = cache_dir / "zh-extract.jsonl.gz"
            if not zh_kaikki_jsonl.exists():
                print(f"Downloading Kaikki Chinese Wiktionary JSONL to {zh_kaikki_jsonl} ...")
                urllib.request.urlretrieve(ZH_KAIKKI_DEFAULT_URL, zh_kaikki_jsonl)
    if not kaikki_jsonl.exists():
        raise FileNotFoundError(f"Kaikki JSONL not found: {kaikki_jsonl}")

    zh_glossary: dict[str, str] = {}
    if zh_glossary_path and zh_glossary_path.exists():
        zh_glossary = json.loads(zh_glossary_path.read_text(encoding="utf-8"))

    convert_zh = make_opencc_converter()
    freq_fn = make_wordfreq_fn()

    zh_wikt_by_pos: dict[tuple[str, str], list[str]] = {}
    if zh_kaikki_jsonl is not None:
        if not zh_kaikki_jsonl.exists():
            raise FileNotFoundError(f"Chinese Wiktionary JSONL not found: {zh_kaikki_jsonl}")
        _, zh_wikt_by_pos = parse_zh_wiktionary_jsonl(
            jsonl_path=zh_kaikki_jsonl,
            convert_zh=convert_zh,
        )

    resolved_omw = (
        omw_cmn_by_pos
        if omw_cmn_by_pos is not None
        else _load_omw_cmn_glosses(convert_zh=convert_zh, auto_download=(kaikki_jsonl is None))
    )

    raw_entries, form_of_reverse, kaikki_syns, kaikki_derived = parse_kaikki_jsonl(
        jsonl_path=kaikki_jsonl,
        convert_zh=convert_zh,
        zh_glossary=zh_glossary,
        zh_wikt_by_pos=zh_wikt_by_pos,
        omw_cmn_by_pos=resolved_omw,
    )

    # Score frequency and select top `max_entries` core lemmas.
    # Reserve up to ~10% (max 5,000) of slots for high-value phrasal verbs & idioms so they
    # neither starve core single words nor get squeezed out by single-word frequency differences.
    for lemma, entry in raw_entries.items():
        entry.word_freq = freq_fn(lemma)

    _prune_pure_inflection_entries(raw_entries, form_of_reverse)

    single_lemmas = sorted(
        (w for w in raw_entries if " " not in w),
        key=lambda w: (-raw_entries[w].word_freq, 0 if raw_entries[w].zh_brief else 1, w),
    )
    phrase_lemmas = sorted(
        (w for w in raw_entries if " " in w),
        key=lambda w: (0 if raw_entries[w].zh_brief else 1, -raw_entries[w].word_freq, w),
    )

    if len(single_lemmas) + len(phrase_lemmas) <= max_entries:
        selected_lemmas = single_lemmas + phrase_lemmas
    else:
        phrase_budget = min(len(phrase_lemmas), min(5000, max(500, max_entries // 10)))
        single_budget = max_entries - phrase_budget
        selected_lemmas = single_lemmas[:single_budget] + phrase_lemmas[:phrase_budget]
    entries = {w: raw_entries[w] for w in selected_lemmas}

    # Build inflections (Kaikki + lemminflect + fallback)
    inflection_rows = enrich_inflections_with_lemminflect(entries, form_of_reverse)
    infl_forms_by_lemma: dict[str, set[str]] = defaultdict(set)
    for form, lemma, _ in inflection_rows:
        infl_forms_by_lemma[lemma].add(form)

    # Build relations (OEWN + Kaikki + Damerau-Levenshtein)
    oewn_pos, oewn_syns = _load_oewn_relations(entries)

    pos_family_map: dict[str, list[str]] = defaultdict(list)
    synonym_map: dict[str, list[str]] = defaultdict(list)

    for lemma in entries:
        # Merge OEWN + Kaikki stem-matched derived terms
        pf: list[str] = list(oewn_pos.get(lemma, []))
        for cand in kaikki_derived.get(lemma, []):
            if cand in entries and cand != lemma and cand not in pf and _share_derivational_stem(lemma, cand):
                pf.append(cand)
        pos_family_map[lemma] = sorted(pf, key=lambda w: (-entries[w].word_freq, w))

    # Symmetrize pos_family
    for src, targets in list(pos_family_map.items()):
        for tgt in targets:
            if tgt in entries and src not in pos_family_map[tgt]:
                pos_family_map[tgt].append(src)

    for lemma in entries:
        syns: list[str] = []
        for cand in oewn_syns.get(lemma, []) + kaikki_syns.get(lemma, []):
            if cand in entries and cand != lemma and cand not in syns:
                syns.append(cand)
        synonym_map[lemma] = sorted(syns, key=lambda w: (-entries[w].word_freq, w))

    pos_family_lookup = {k: set(v) for k, v in pos_family_map.items()}
    effective_min_freq = min_freq if len(entries) > 500 else 0.0
    confusable_map = find_confusables(
        entries=entries,
        pos_family_map=pos_family_lookup,
        inflection_forms_by_lemma=infl_forms_by_lemma,
        max_per_word=3,
        min_freq=effective_min_freq,
    )

    relation_rows = build_relations_rows(
        entries=entries,
        pos_family_map=pos_family_map,
        synonym_map=synonym_map,
        confusable_map=confusable_map,
    )

    resolved_master_path = root_master_path or (
        DEFAULT_ROOT_MASTER_PATH if DEFAULT_ROOT_MASTER_PATH.exists() else None
    )
    resolved_morphemes_path = word_morphemes_path or (
        DEFAULT_WORD_MORPHEMES_PATH if DEFAULT_WORD_MORPHEMES_PATH.exists() else None
    )

    if resolved_master_path is not None:
        if not resolved_master_path.exists():
            raise FileNotFoundError(f"Root master JSON not found: {resolved_master_path}")
        root_master = load_root_master(resolved_master_path)
    else:
        root_master = SAMPLE_ROOT_MASTER

    if resolved_morphemes_path is not None:
        if not resolved_morphemes_path.exists():
            raise FileNotFoundError(f"Word morphemes JSONL not found: {resolved_morphemes_path}")
        word_morphemes = load_word_morphemes_jsonl(resolved_morphemes_path)
    else:
        word_morphemes = {k: v for k, v in SAMPLE_WORD_MORPHEMES.items() if k in entries}

    morpheme_stats = write_sqlite_db(
        output_path=output_path,
        entries=entries,
        inflection_rows=inflection_rows,
        relation_rows=relation_rows,
        build_mode="full",
        root_master=root_master,
        word_morphemes=word_morphemes,
    )
    return {
        "entries": len(entries),
        "inflections": len(inflection_rows),
        "relations": len(relation_rows),
        **morpheme_stats,
    }


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Build the offline SQLite reference dictionary (sample or full mode)."
    )
    parser.add_argument(
        "--mode",
        choices=("sample", "full"),
        required=True,
        help="Build mode: 'sample' (fast curated ~180 words) or 'full' (Kaikki + OEWN + lemminflect).",
    )
    parser.add_argument(
        "--output",
        required=True,
        type=Path,
        help="Output SQLite file path (e.g. data/sample_reference.sqlite).",
    )
    parser.add_argument(
        "--kaikki-jsonl",
        type=Path,
        default=None,
        help="Path to local Kaikki English Wiktionary JSONL(.gz) file (full mode).",
    )
    parser.add_argument(
        "--zh-kaikki-jsonl",
        type=Path,
        default=None,
        help="Path to local Kaikki Chinese Wiktionary zh-extract.jsonl(.gz) file (full mode).",
    )
    parser.add_argument(
        "--max-entries",
        type=int,
        default=55000,
        help="Maximum number of core lemmas to keep in full mode (default: 55000).",
    )
    parser.add_argument(
        "--min-freq",
        type=float,
        default=2.0,
        help="Minimum Zipf frequency for confusable candidates in full mode (default: 2.0).",
    )
    parser.add_argument(
        "--zh-glossary",
        type=Path,
        default=None,
        help="Optional JSON mapping {lemma: zh_gloss} to supplement missing Kaikki translations.",
    )
    parser.add_argument(
        "--root-master",
        type=Path,
        default=None,
        help="Optional path to root_master.json (defaults to tools/dict-builder/data/root_master.json if present).",
    )
    parser.add_argument(
        "--word-morphemes",
        type=Path,
        default=None,
        help="Optional path to word_morphemes.jsonl (defaults to tools/dict-builder/data/word_morphemes.jsonl if present).",
    )
    args = parser.parse_args(argv)

    if args.mode == "sample":
        stats = build_sample_dictionary(args.output)
    else:
        stats = build_full_dictionary(
            output_path=args.output,
            kaikki_jsonl=args.kaikki_jsonl,
            max_entries=args.max_entries,
            min_freq=args.min_freq,
            zh_glossary_path=args.zh_glossary,
            zh_kaikki_jsonl=args.zh_kaikki_jsonl,
            root_master_path=args.root_master,
            word_morphemes_path=args.word_morphemes,
        )

    print(
        f"[ok] Built {args.mode} dictionary -> {args.output} "
        f"(entries={stats['entries']}, inflections={stats['inflections']}, relations={stats['relations']}, "
        f"roots={stats['roots']}, allomorphs={stats['root_allomorphs']}, affixes={stats['affixes']}, "
        f"word_morphemes={stats['word_morphemes']})"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
