#!/usr/bin/env python3
"""Phase 6-1 offline word-root scanner, Kaikki etymology extractor & QA report generator.

Core responsibilities:
  1. `extract_etymology_clues`: stream Kaikki English Wiktionary JSONL / JSONL.GZ,
     clean verbose `Etymology tree` prefixes, summarize high-value templates, and
     optionally cache extracted clues to JSONL.
  2. `load_target_entries_from_db` & `select_pilot_words`: read target entries from
     SQLite (`entries` table) and select a representative 100-word pilot set covering
     all key morphological boundary cases.
  3. `scan_words_batch` & `run_scan`: 20-word batched AI alignment against the
     standard `root_master.json` via Structured Outputs (OpenAI-compatible or Gemini
     REST API using stdlib `urllib.request`, plus injectable `ai_batch_fn` for offline
     testing), with resumable JSONL checkpointing, s2twp conversion, strict contract
     validation, automatic retries, and `--dry-run` token/cost estimation.
  4. `generate_qa_report`: produce a plain-language Taiwan Traditional Chinese
     Markdown QA report following `GLOSSARY.md` terminology.

Pure Python 3.12 stdlib (optionally uses `opencc` via `morpheme_contract`).
"""

from __future__ import annotations

import argparse
import gzip
import json
import math
import os
import random
import re
import sqlite3
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from collections import Counter, defaultdict
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Callable, Iterable

# Ensure sibling imports work whether run as script or module
_SCRIPT_DIR = Path(__file__).resolve().parent
if str(_SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(_SCRIPT_DIR))

from morpheme_contract import (
    CJK_RE,
    DEFAULT_ROOT_MASTER_PATH,
    DEFAULT_WORD_MORPHEMES_PATH,
    append_word_morpheme_jsonl,
    find_simplified_chars,
    load_root_master,
    load_word_morphemes_jsonl,
    make_s2twp_converter,
    master_lookup_indexes,
    save_word_morphemes_jsonl,
    validate_traditional_chinese,
    validate_word_morpheme_record,
)

DEFAULT_ETYMOLOGY_CACHE_PATH = _SCRIPT_DIR / ".cache" / "etymology_clues.jsonl"
DEFAULT_QA_REPORT_PATH = _SCRIPT_DIR / "data" / "qa_report.md"
DEFAULT_OPENAI_API_BASE = "https://api.openai.com/v1"
DEFAULT_GEMINI_API_BASE = "https://generativelanguage.googleapis.com/v1beta"
DEFAULT_MODELS: dict[str, str] = {
    "openai": "gpt-4o-mini",
    "gemini": "gemini-2.5-flash",
}

# Approximate per-1M token USD pricing (input, output) for --dry-run cost estimates.
MODEL_PRICING_PER_1M_USD: dict[str, tuple[float, float]] = {
    "gpt-4o-mini": (0.15, 0.60),
    "gpt-4.1-mini": (0.40, 1.60),
    "gpt-4.1-nano": (0.10, 0.40),
    "gpt-4o": (2.50, 10.00),
    "gemini-2.5-flash": (0.15, 0.60),
    "gemini-2.5-flash-lite": (0.10, 0.40),
    "gemini-2.0-flash": (0.10, 0.40),
    "gemini-2.5-pro": (1.25, 10.00),
}

HIGH_VALUE_ETYM_TEMPLATES: frozenset[str] = frozenset(
    {
        "af",
        "affix",
        "prefix",
        "suffix",
        "confix",
        "compound",
        "der",
        "bor",
        "inh",
        "root",
        "m",
    }
)

_AFFIX_STYLE_TEMPLATES: frozenset[str] = frozenset(
    {"af", "affix", "prefix", "suffix", "confix", "compound"}
)

_ETYM_PROSE_START_RE = re.compile(
    r"^(?:From|Borrowed|Inherited|Derived|Ultimately|Coined|Compound|Blend|"
    r"Equivalent|Via|Alteration|Back-formation|Shortening|Clipping|Calque|"
    r"Variant|Doublet|Compare|Probably|Perhaps|Possibly|Uncertain|Origin|"
    r"A |An |The |First attested|Attested|Learned borrowing|Semi-learned|"
    r"Orthographic|Phono-semantic|Reduction|Contraction|Formed|Analyzable|"
    r"Surface analysis)\b",
    re.IGNORECASE,
)

# Priority boundary words for the 100-word pilot scan (ordered by importance).
PILOT_PRIORITY_LEMMAS: tuple[str, ...] = (
    "reject",
    "project",
    "inject",
    "eject",
    "adjacent",
    "jet",
    "return",
    "rewrite",
    "port",
    "act",
    "press",
    "form",
    "autobiography",
    "manufacturer",
    "understand",
    "carpet",
    "cat",
    "pedal",
    "pediatric",
    "incomplete",
    "invisible",
    "transport",
    "export",
    "import",
    "transform",
    "predict",
    "inspect",
    "construct",
    "transfer",
    "submit",
    "transmit",
    "democracy",
    "telephone",
    "microscope",
    "bicycle",
    "unhappy",
    "kindness",
    "butterfly",
    "pineapple",
    "island",
    "dog",
    "book",
    "water",
    "action",
    "active",
    "express",
    "compress",
    "biography",
    "geography",
    "photograph",
    "contradict",
    "interrupt",
    "attractive",
    "convert",
    "credible",
    "flexible",
    "progress",
    "spectator",
    "audience",
    "portable",
    "revise",
    "adapt",
    "adopt",
    "adept",
    "coherent",
    "retention",
    "comprehension",
    "inference",
    "synthesize",
    "empirical",
    "hypothesis",
)

_ACADEMIC_SUFFIX_TUPLE = (
    "tion",
    "sion",
    "ment",
    "ity",
    "ology",
    "graphy",
    "scope",
    "cracy",
    "ible",
    "able",
    "ious",
    "eous",
    "ous",
    "ive",
    "ize",
    "ise",
    "ate",
    "ence",
    "ance",
    "ism",
    "ist",
    "ical",
)

CORE_HIGH_FREQ_AFFIX_FORMS: frozenset[str] = frozenset(
    {
        # Common prefixes
        "a", "ab", "ad", "anti", "auto", "bi", "co", "com", "con", "contra",
        "counter", "de", "dis", "e", "em", "en", "ex", "extra", "fore", "hyper",
        "il", "im", "in", "inter", "intra", "ir", "macro", "mal", "micro", "mid",
        "mis", "mono", "multi", "neo", "non", "ob", "out", "over", "para", "per",
        "poly", "post", "pre", "pro", "re", "retro", "semi", "sub", "super",
        "sur", "sym", "syn", "tele", "trans", "tri", "ultra", "un", "under", "uni",
        # Common suffixes
        "able", "acy", "age", "al", "ance", "ancy", "ant", "ar", "ary", "ate",
        "ation", "cy", "dom", "ed", "ee", "en", "ence", "ency", "ent", "er",
        "ery", "ese", "esque", "ess", "est", "ful", "fy", "hood", "ial", "ian",
        "ible", "ic", "ical", "ics", "ide", "ify", "ing", "ion", "ious", "ise",
        "ish", "ism", "ist", "ite", "ity", "ive", "ize", "less", "like", "logy",
        "ly", "ment", "ness", "or", "ory", "ous", "ry", "ship", "sion", "some",
        "th", "tion", "ty", "ual", "ule", "ure", "ward", "wise", "y",
    }
)

CORE_HIGH_FREQ_ROOT_FORMS: frozenset[str] = frozenset(
    {
        "act", "ag", "apt", "aud", "auto", "bio", "cap", "capt", "ced", "cess",
        "cept", "cid", "cis", "claim", "clam", "clud", "clus", "cogn", "corp",
        "crat", "cred", "cur", "curr", "cycl", "dem", "dic", "dict", "doc",
        "duc", "duct", "equ", "fac", "fact", "fect", "fer", "fid", "fin",
        "flect", "flex", "flu", "form", "fort", "frag", "fract", "fuge", "fus",
        "gen", "geo", "grad", "gram", "graph", "grat", "gress", "hab", "her",
        "hes", "hydr", "iatr", "jac", "ject", "jet", "join", "junct", "jur",
        "jus", "lab", "lect", "leg", "lev", "liber", "loc", "log", "loqu",
        "luc", "lum", "man", "manu", "mar", "mater", "med", "mem", "ment",
        "meter", "metr", "migr", "min", "mir", "mis", "miss", "mit", "mob",
        "mod", "mon", "morph", "mort", "mot", "mov", "mut", "nat", "nav",
        "neg", "nom", "nomen", "not", "nov", "nounc", "num", "opt", "ord",
        "ori", "pac", "par", "part", "pass", "pat", "path", "ped", "pel",
        "pend", "pens", "pet", "phil", "phon", "phot", "phys", "plac", "plan",
        "ple", "plen", "plic", "ply", "pon", "pop", "port", "pos", "pot",
        "prehend", "press", "prim", "priv", "prob", "psych", "puls", "punct",
        "put", "quer", "ques", "quir", "rad", "rect", "reg", "rid", "rog",
        "rupt", "sacr", "sal", "san", "sat", "sci", "scop", "scrib", "script",
        "sec", "sect", "sed", "sem", "sen", "sens", "sent", "seq", "sequ",
        "serv", "sess", "sign", "simil", "simul", "sist", "soci", "sol", "solv",
        "somn", "son", "soph", "spec", "spect", "sper", "spher", "spir", "spond",
        "sta", "stat", "stin", "strict", "string", "struct", "sum", "sumpt",
        "tact", "tain", "tang", "tech", "tele", "temp", "ten", "tend", "tens",
        "tent", "term", "terr", "test", "text", "the", "theo", "therm", "thes",
        "tin", "tom", "ton", "tort", "tract", "trib", "trud", "trus", "turb",
        "ultim", "umbr", "und", "uni", "urb", "us", "ut", "vac", "vad", "val",
        "van", "var", "vas", "ven", "vent", "ver", "verb", "vers", "vert",
        "vest", "via", "vict", "vid", "vinc", "vis", "vit", "viv", "voc",
        "vok", "vol", "volv", "vor", "vot",
    }
)


# ---------------------------------------------------------------------------
# 1. Kaikki Etymology Clue Extraction & Caching
# ---------------------------------------------------------------------------


def _collapse_spaces(text: str) -> str:
    return re.sub(r"\s+", " ", text).strip()


def _truncate_text(text: str, max_chars: int) -> str:
    if max_chars <= 0:
        return ""
    if len(text) <= max_chars:
        return text
    cutoff = max(1, max_chars - 1)
    sliced = text[:cutoff]
    last_space = sliced.rfind(" ")
    if last_space >= int(cutoff * 0.65):
        sliced = sliced[:last_space]
    return sliced.rstrip(" ,;:-") + "…"


def clean_etymology_text(raw: str, *, max_chars: int = 280) -> str:
    """Clean a Kaikki `etymology_text` field by removing verbose `Etymology tree` headers."""
    if not isinstance(raw, str):
        return ""
    text = raw.replace("\r\n", "\n").replace("\r", "\n").strip()
    if not text:
        return ""

    if text.lower().startswith("etymology tree"):
        # Standard Kaikki layout puts a blank line between the tree and prose.
        parts = re.split(r"\n\s*\n", text, maxsplit=1)
        if len(parts) == 2 and parts[1].strip():
            text = parts[1].strip()
        else:
            lines = [ln.strip() for ln in text.split("\n") if ln.strip()]
            body_lines = lines[1:]  # drop "Etymology tree" header
            prose_idx: int | None = None
            for idx, ln in enumerate(body_lines):
                if _ETYM_PROSE_START_RE.match(ln) or (". " in ln and len(ln) >= 24):
                    prose_idx = idx
                    break
            if prose_idx is not None:
                text = " ".join(body_lines[prose_idx:])
            else:
                # Fallback: keep the last few compact ancestor nodes if no prose exists
                compact_nodes = [
                    ln for ln in body_lines[-4:] if ln.lower() != "etymology tree"
                ]
                text = " → ".join(compact_nodes)

    cleaned = _collapse_spaces(text)
    return _truncate_text(cleaned, max_chars)


def _format_etymology_template(tpl: Any) -> str:
    """Summarize a single high-value Kaikki `etymology_templates` entry."""
    if not isinstance(tpl, dict):
        return ""
    name = str(tpl.get("name", "")).strip().lower()
    if name not in HIGH_VALUE_ETYM_TEMPLATES:
        return ""

    args = tpl.get("args")
    expansion = _collapse_spaces(str(tpl.get("expansion", "")))

    if isinstance(args, dict):
        if name in _AFFIX_STYLE_TEMPLATES:
            parts: list[str] = []
            # Skip arg "1" (language code such as "en"), collect positional morphemes "2".."8"
            for idx in range(2, 9):
                val = str(args.get(str(idx), "")).strip()
                if not val:
                    continue
                gloss = str(
                    args.get(f"t{idx - 1}", "") or args.get(f"gloss{idx - 1}", "")
                ).strip()
                parts.append(f"{val} ({gloss})" if gloss else val)
            if parts:
                return _truncate_text(f"{name}: {' + '.join(parts)}", 80)
        elif name == "m":
            lang = str(args.get("1", "")).strip()
            term = str(args.get("2", "")).strip() or str(args.get("3", "")).strip()
            gloss = str(
                args.get("4", "") or args.get("t", "") or args.get("gloss", "")
            ).strip()
            if term:
                label = f"m({lang}): {term}" if lang else f"m: {term}"
                if gloss:
                    label += f" ({gloss})"
                return _truncate_text(label, 80)
        else:
            # der / bor / inh / root
            src_lang = str(args.get("2", "")).strip()
            term = str(args.get("3", "")).strip()
            gloss = str(
                args.get("5", "") or args.get("t", "") or args.get("gloss", "")
            ).strip()
            if src_lang or term:
                header = f"{name}({src_lang})" if src_lang else name
                body = term if term else expansion
                if body:
                    out = f"{header}: {body}"
                    if gloss and gloss not in out:
                        out += f" ({gloss})"
                    return _truncate_text(out, 80)

    if expansion:
        return _truncate_text(f"{name}: {expansion}", 80)
    return ""


def load_etymology_clues_cache(cache_path: Path) -> dict[str, dict[str, Any]]:
    """Load cached etymology clues from a JSONL file keyed by lowercase lemma."""
    clues: dict[str, dict[str, Any]] = {}
    if not cache_path.exists():
        return clues
    with cache_path.open("r", encoding="utf-8") as fh:
        for line in fh:
            raw = line.strip()
            if not raw:
                continue
            item = json.loads(raw)
            lemma = str(item.get("lemma", "")).strip().lower()
            if not lemma:
                continue
            clues[lemma] = {
                "lemma": lemma,
                "etymology_text": str(item.get("etymology_text", "")),
                "templates": [str(t) for t in item.get("templates", []) if str(t).strip()],
            }
    return clues


def save_etymology_clues_cache(
    cache_path: Path, clues: dict[str, dict[str, Any]]
) -> None:
    """Persist extracted etymology clues as deterministic UTF-8 JSONL."""
    cache_path.parent.mkdir(parents=True, exist_ok=True)
    tmp = cache_path.with_suffix(cache_path.suffix + ".tmp")
    with tmp.open("w", encoding="utf-8") as fh:
        for lemma in sorted(clues.keys()):
            fh.write(json.dumps(clues[lemma], ensure_ascii=False) + "\n")
    tmp.replace(cache_path)


def extract_etymology_clues(
    kaikki_jsonl_path: Path,
    *,
    target_lemmas: set[str] | None = None,
    cache_path: Path | None = None,
    max_text_chars: int = 280,
    max_templates: int = 6,
    use_cache: bool = True,
) -> dict[str, dict[str, Any]]:
    """Stream Kaikki `.jsonl` or `.jsonl.gz` and extract compact etymology clues.

    When `target_lemmas` is provided, only matching lemmas are kept in memory.
    When `cache_path` is provided and `use_cache=True`, existing cached clues are
    reused if already present; otherwise the extracted clues are written to `cache_path`.
    """
    normalized_targets: set[str] | None = None
    if target_lemmas is not None:
        normalized_targets = {w.strip().lower() for w in target_lemmas if w and w.strip()}

    if use_cache and cache_path is not None and cache_path.exists():
        cached = load_etymology_clues_cache(cache_path)
        if normalized_targets is None:
            return cached
        return {k: v for k, v in cached.items() if k in normalized_targets}

    if not kaikki_jsonl_path.exists():
        raise FileNotFoundError(f"Kaikki JSONL file not found: {kaikki_jsonl_path}")

    texts_by_lemma: dict[str, list[str]] = defaultdict(list)
    seen_texts: dict[str, set[str]] = defaultdict(set)
    tpls_by_lemma: dict[str, list[str]] = defaultdict(list)
    seen_tpls: dict[str, set[str]] = defaultdict(set)

    opener: Callable[..., Any] = (
        gzip.open if kaikki_jsonl_path.suffix.lower() == ".gz" else open
    )
    with opener(kaikki_jsonl_path, "rt", encoding="utf-8", errors="replace") as fh:
        for line in fh:
            raw = line.strip()
            if not raw:
                continue
            try:
                obj = json.loads(raw)
            except json.JSONDecodeError:
                continue
            if not isinstance(obj, dict):
                continue

            lang_code = str(obj.get("lang_code", "")).strip().lower()
            if lang_code and lang_code != "en":
                continue
            lang = str(obj.get("lang", "")).strip()
            if lang and lang.lower() != "english":
                continue

            word = str(obj.get("word", "")).strip().lower()
            if not word:
                continue
            if normalized_targets is not None and word not in normalized_targets:
                continue

            etym_raw = obj.get("etymology_text")
            if isinstance(etym_raw, str) and etym_raw.strip():
                cleaned = clean_etymology_text(etym_raw, max_chars=max_text_chars)
                key = cleaned.lower()
                if cleaned and key not in seen_texts[word]:
                    seen_texts[word].add(key)
                    texts_by_lemma[word].append(cleaned)

            raw_tpls = obj.get("etymology_templates")
            if isinstance(raw_tpls, list) and len(tpls_by_lemma[word]) < max_templates:
                for tpl in raw_tpls:
                    if len(tpls_by_lemma[word]) >= max_templates:
                        break
                    summary = _format_etymology_template(tpl)
                    if not summary:
                        continue
                    tkey = summary.lower()
                    if tkey not in seen_tpls[word]:
                        seen_tpls[word].add(tkey)
                        tpls_by_lemma[word].append(summary)

    all_lemmas = set(texts_by_lemma.keys()) | set(tpls_by_lemma.keys())
    result: dict[str, dict[str, Any]] = {}
    for lemma in sorted(all_lemmas):
        joined_text = _truncate_text(" | ".join(texts_by_lemma.get(lemma, [])), max_text_chars)
        templates = tpls_by_lemma.get(lemma, [])[:max_templates]
        if joined_text or templates:
            result[lemma] = {
                "lemma": lemma,
                "etymology_text": joined_text,
                "templates": templates,
            }

    if cache_path is not None:
        save_etymology_clues_cache(cache_path, result)

    return result


# ---------------------------------------------------------------------------
# 2. Target Entry Loader & 100-Word Pilot Selector
# ---------------------------------------------------------------------------


def load_target_entries_from_db(
    db_path: Path,
    *,
    max_words: int | None = None,
    include_phrases: bool = False,
) -> list[dict[str, Any]]:
    """Read target lemmas from SQLite `entries`, ordered by `word_freq DESC, lemma ASC`."""
    if not db_path.exists():
        raise FileNotFoundError(f"SQLite dictionary database not found: {db_path}")
    if max_words is not None and max_words <= 0:
        return []

    sql = "SELECT lemma, primary_pos, zh_brief, word_freq FROM entries"
    params: list[Any] = []
    if not include_phrases:
        sql += " WHERE instr(lemma, ' ') = 0"
    sql += " ORDER BY word_freq DESC, lemma ASC"
    if max_words is not None:
        sql += " LIMIT ?"
        params.append(int(max_words))

    conn = sqlite3.connect(str(db_path))
    try:
        rows = conn.execute(sql, params).fetchall()
    finally:
        conn.close()

    entries: list[dict[str, Any]] = []
    for lemma, primary_pos, zh_brief, word_freq in rows:
        clean_lemma = str(lemma).strip()
        if not clean_lemma:
            continue
        if not include_phrases and " " in clean_lemma:
            continue
        entries.append(
            {
                "lemma": clean_lemma,
                "primary_pos": str(primary_pos or ""),
                "zh_brief": str(zh_brief or ""),
                "word_freq": float(word_freq or 0.0),
            }
        )
    return entries


def _is_academic_multisyllabic(lemma: str) -> bool:
    low = lemma.lower()
    if len(low) >= 9:
        return True
    if len(low) >= 7 and low.endswith(_ACADEMIC_SUFFIX_TUPLE):
        return True
    # Rough vowel-group syllable heuristic (>= 3 vowel clusters)
    vowel_groups = re.findall(r"[aeiouy]+", low)
    return len(low) >= 7 and len(vowel_groups) >= 3


def select_pilot_words(
    entries: list[dict[str, Any]], count: int = 100
) -> list[dict[str, Any]]:
    """Select `count` representative pilot entries covering all key boundary cases."""
    if count <= 0 or not entries:
        return []

    by_lemma: dict[str, dict[str, Any]] = {}
    for entry in entries:
        lemma = str(entry.get("lemma", "")).strip()
        if lemma and lemma.lower() not in by_lemma:
            by_lemma[lemma.lower()] = entry

    selected: list[dict[str, Any]] = []
    selected_keys: set[str] = set()

    # Phase 1: Include all priority boundary words present in the dictionary.
    for word in PILOT_PRIORITY_LEMMAS:
        if len(selected) >= count:
            break
        key = word.lower()
        if key in by_lemma and key not in selected_keys:
            selected.append(by_lemma[key])
            selected_keys.add(key)

    if len(selected) >= count:
        return selected[:count]

    # Phase 2: Fill remaining slots with balanced high-freq, mid-freq & academic words.
    remaining = [
        e for e in entries if str(e.get("lemma", "")).strip().lower() not in selected_keys
    ]
    remaining.sort(key=lambda e: (-float(e.get("word_freq", 0.0)), str(e.get("lemma", ""))))

    academic_bucket: list[dict[str, Any]] = []
    high_freq_bucket: list[dict[str, Any]] = []
    mid_freq_bucket: list[dict[str, Any]] = []
    other_bucket: list[dict[str, Any]] = []

    for e in remaining:
        lemma = str(e.get("lemma", "")).strip()
        freq = float(e.get("word_freq", 0.0))
        if _is_academic_multisyllabic(lemma) and freq >= 2.5:
            academic_bucket.append(e)
        elif freq >= 4.5:
            high_freq_bucket.append(e)
        elif freq >= 3.0:
            mid_freq_bucket.append(e)
        else:
            other_bucket.append(e)

    # Round-robin across academic, high-freq, and mid-freq buckets
    buckets = [academic_bucket, high_freq_bucket, mid_freq_bucket]
    positions = [0, 0, 0]
    while len(selected) < count:
        progressed = False
        for b_idx, bucket in enumerate(buckets):
            if len(selected) >= count:
                break
            while positions[b_idx] < len(bucket):
                cand = bucket[positions[b_idx]]
                positions[b_idx] += 1
                ckey = str(cand.get("lemma", "")).strip().lower()
                if ckey not in selected_keys:
                    selected.append(cand)
                    selected_keys.add(ckey)
                    progressed = True
                    break
        if not progressed:
            break

    # Final fallback from remaining entries if buckets ran dry
    for cand in other_bucket + remaining:
        if len(selected) >= count:
            break
        ckey = str(cand.get("lemma", "")).strip().lower()
        if ckey not in selected_keys:
            selected.append(cand)
            selected_keys.add(ckey)

    return selected[:count]


# ---------------------------------------------------------------------------
# 3. Candidate Master Subsetting, Prompting & Structured Outputs API
# ---------------------------------------------------------------------------


def _clean_morpheme_form(form: str) -> str:
    return form.strip().lower().strip("-")


def select_candidate_master_subset(
    entries: list[dict[str, Any]],
    master: dict[str, Any],
    *,
    etymology_clues: dict[str, dict[str, Any]] | None = None,
    max_roots: int = 180,
    max_affixes: int = 140,
) -> dict[str, Any]:
    """Select a high-recall master subset tailored to the current batch of entries.

    Ensures every matching root/allomorph/affix plus core high-frequency morphemes
    are supplied to the model without exceeding token budgets.
    """
    roots = list(master.get("roots", []))
    allomorphs = list(master.get("root_allomorphs", []))
    affixes = list(master.get("affixes", []))

    if len(roots) <= max_roots and len(affixes) <= max_affixes:
        return {
            "roots": roots,
            "root_allomorphs": allomorphs,
            "affixes": affixes,
        }

    clues = etymology_clues or {}
    batch_lemmas = [str(e.get("lemma", "")).strip().lower() for e in entries if e.get("lemma")]
    batch_lemma_set = set(batch_lemmas)

    clue_blob_parts: list[str] = []
    for lemma in batch_lemmas:
        c = clues.get(lemma)
        if not c:
            continue
        if c.get("etymology_text"):
            clue_blob_parts.append(str(c["etymology_text"]).lower())
        for t in c.get("templates", []):
            clue_blob_parts.append(str(t).lower())
    clue_blob = " ".join(clue_blob_parts)

    # Group allomorphs by root_id
    allos_by_root: dict[str, list[dict[str, Any]]] = defaultdict(list)
    for allo in allomorphs:
        rid = str(allo.get("root_id", ""))
        if rid:
            allos_by_root[rid].append(allo)

    # Score roots
    if len(roots) <= max_roots:
        selected_roots = roots
    else:
        scored_roots: list[tuple[int, str, dict[str, Any]]] = []
        for root in roots:
            rid = str(root.get("root_id", ""))
            cform = _clean_morpheme_form(str(root.get("canonical_form", "")))
            forms = {cform} if cform else set()
            for allo in allos_by_root.get(rid, []):
                sf = _clean_morpheme_form(str(allo.get("surface_form", "")))
                if sf:
                    forms.add(sf)

            score = 0
            for f in forms:
                if not f:
                    continue
                if f in batch_lemma_set:
                    score += 120
                elif len(f) >= 3:
                    for lemma in batch_lemmas:
                        if f in lemma:
                            score += 35 + len(f) * 3
                            break
                elif len(f) == 2:
                    for lemma in batch_lemmas:
                        if lemma.startswith(f) or lemma.endswith(f):
                            score += 18
                            break
                if len(f) >= 3 and clue_blob and re.search(rf"(?<![a-z]){re.escape(f)}", clue_blob):
                    score += 25
                if f in CORE_HIGH_FREQ_ROOT_FORMS:
                    score += 12

            scored_roots.append((score, rid, root))

        scored_roots.sort(key=lambda item: (-item[0], item[1]))
        selected_roots = [r for score, _, r in scored_roots[:max_roots]]

    selected_root_ids = {str(r["root_id"]) for r in selected_roots}
    selected_allomorphs = [
        a for a in allomorphs if str(a.get("root_id", "")) in selected_root_ids
    ]

    # Score affixes
    if len(affixes) <= max_affixes:
        selected_affixes = affixes
    else:
        scored_affixes: list[tuple[int, str, dict[str, Any]]] = []
        for af in affixes:
            af_id = str(af.get("affix_id", ""))
            kind = str(af.get("kind", ""))
            raw_forms = [str(af.get("canonical_form", ""))] + [
                str(x) for x in af.get("surface_forms", [])
            ]
            clean_forms = {_clean_morpheme_form(x) for x in raw_forms if _clean_morpheme_form(x)}
            score = 0
            for f in clean_forms:
                if f in CORE_HIGH_FREQ_AFFIX_FORMS:
                    score += 20
                if kind == "prefix":
                    for lemma in batch_lemmas:
                        if len(lemma) > len(f) + 1 and lemma.startswith(f):
                            score += 40 + len(f) * 2
                            break
                elif kind == "suffix":
                    for lemma in batch_lemmas:
                        if len(lemma) > len(f) + 1 and lemma.endswith(f):
                            score += 40 + len(f) * 2
                            break
                if clue_blob and (
                    (kind == "prefix" and f"{f}-" in clue_blob)
                    or (kind == "suffix" and f"-{f}" in clue_blob)
                ):
                    score += 25
            scored_affixes.append((score, af_id, af))

        scored_affixes.sort(key=lambda item: (-item[0], item[1]))
        selected_affixes = [af for _, _, af in scored_affixes[:max_affixes]]

    return {
        "roots": selected_roots,
        "root_allomorphs": selected_allomorphs,
        "affixes": selected_affixes,
    }


def _build_compact_master_reference(candidate_master: dict[str, Any]) -> dict[str, Any]:
    """Build a compact JSON-serializable master reference for LLM prompts."""
    allos_by_root: dict[str, list[dict[str, str]]] = defaultdict(list)
    for a in candidate_master.get("root_allomorphs", []):
        allos_by_root[str(a["root_id"])].append(
            {
                "id": str(a["allomorph_id"]),
                "form": str(a["surface_form"]),
            }
        )

    compact_roots = []
    for r in candidate_master.get("roots", []):
        rid = str(r["root_id"])
        compact_roots.append(
            {
                "root_id": rid,
                "family_id": str(r.get("family_id", "")),
                "form": str(r.get("canonical_form", "")),
                "meaning_zh": str(r.get("core_meaning_zh", "")),
                "all_zh": r.get("all_meanings_zh", []),
                "origin": str(r.get("origin", "")),
                "allomorphs": allos_by_root.get(rid, []),
            }
        )

    compact_affixes = []
    for af in candidate_master.get("affixes", []):
        compact_affixes.append(
            {
                "affix_id": str(af["affix_id"]),
                "kind": str(af["kind"]),
                "form": str(af.get("canonical_form", "")),
                "forms": af.get("surface_forms", []),
                "meaning_zh": str(af.get("core_meaning_zh", "")),
                "all_zh": af.get("all_meanings_zh", []),
            }
        )

    return {"roots": compact_roots, "affixes": compact_affixes}


SYSTEM_PROMPT_ZH = """你是嚴謹的英語詞源學與構詞分析專家，負責為 Glossa 離線詞典產出高品質的「字根拆解」資料。

請嚴格遵守以下規範：
1. 【嚴格母表對齊】
   - 所有 `morpheme_id`、`allomorph_id`、`primary_root_id`、`primary_allomorph_id` 只能從本次提供的標準母表（`master.roots` 與 `master.affixes`）挑選，絕對不可自創或拼錯 ID。
   - 若 `kind == "root"`：`morpheme_id` 必須是 `root_id`，`allomorph_id` 必須是屬於該 `root_id` 的 `allomorph_id`。
   - 若 `kind == "prefix"` 或 `"suffix"`：`morpheme_id` 必須是對應 `kind` 的 `affix_id`，且 `allomorph_id` 必須為 `null`。
   - 若母表中找不到合適的正確字根，寧可將該詞條標記為 `opaque_or_atomic`，切勿硬套錯誤字根或自造 ID。

2. 【三類分類標準（寧缺勿濫）】
   - `decomposable`：具明確構詞邏輯的詞條（如前綴＋字根、字根＋後綴、或多字根複合字如 `autobiography`、`manufacturer`）。
     * `segments` 至少包含 1 個 `root` 片段，且每個片段皆須填入「在這個詞條當下語境的台灣繁體中文意思」（例如多義前綴 `re-`：`return` 填「回到」、`reject` 填「向後」、`rewrite` 填「再次」）。
     * `bridge_zh` 用一句淺顯白話台灣繁體中文串接各片段字面意思到現代詞義（例如 `reject`：「往後丟出去 → 拒絕」）。
   - `free_root`：單字本身即為可衍生同字根詞的自由字根（如 `port`、`act`、`press`、`form`）。
     * 不拆段：`segments` 必須只有 1 個 `root` 片段（`surface` 即該單字）。
     * `bridge_zh` 標明「本身即字根」並說明其核心繁中意思（例如：「本身即字根，意為『攜帶、港口』，可延伸出同字根詞」）。
   - `opaque_or_atomic`：單一基礎詞且不會衍生明確字根族（如 `cat`、`dog`、`book`、`water`），或語意不透明／容易誤導的詞條（如 `understand`、`carpet`、`butterfly`、`pineapple`）。
     * `segments` 必須為 `[]`，`primary_root_id` 與 `primary_allomorph_id` 必須為 `null`，`bridge_zh` 必須為 `""`。

3. 【同形異源嚴格隔離】
   - 善用提供的 Kaikki 詞源線索（`etymology_text` 與 `etymology_templates`），正確區分同形異源字根（例如 `pedal` 屬「腳」，`pediatric` 屬「兒童」），絕不可張冠李戴。

4. 【台灣繁體中文品質】
   - 所有 `meaning_zh` 與 `bridge_zh` 一律使用自然淺顯的台灣繁體中文（如「軟體」「資料」「向後」「重複」），禁止簡體字、禁止純英文、禁止留白（`opaque_or_atomic` 除外）。
   - 請針對輸入清單中的每一個詞條都回傳一筆結果，`lemma` 須與輸入完全一致。
"""


OPENAI_RESPONSE_SCHEMA: dict[str, Any] = {
    "type": "object",
    "additionalProperties": False,
    "required": ["items"],
    "properties": {
        "items": {
            "type": "array",
            "items": {
                "type": "object",
                "additionalProperties": False,
                "required": [
                    "lemma",
                    "classification",
                    "segments",
                    "primary_root_id",
                    "primary_allomorph_id",
                    "bridge_zh",
                ],
                "properties": {
                    "lemma": {"type": "string"},
                    "classification": {
                        "type": "string",
                        "enum": ["decomposable", "free_root", "opaque_or_atomic"],
                    },
                    "segments": {
                        "type": "array",
                        "items": {
                            "type": "object",
                            "additionalProperties": False,
                            "required": [
                                "kind",
                                "morpheme_id",
                                "allomorph_id",
                                "surface",
                                "meaning_zh",
                            ],
                            "properties": {
                                "kind": {
                                    "type": "string",
                                    "enum": ["prefix", "root", "suffix"],
                                },
                                "morpheme_id": {"type": "string"},
                                "allomorph_id": {"type": ["string", "null"]},
                                "surface": {"type": "string"},
                                "meaning_zh": {"type": "string"},
                            },
                        },
                    },
                    "primary_root_id": {"type": ["string", "null"]},
                    "primary_allomorph_id": {"type": ["string", "null"]},
                    "bridge_zh": {"type": "string"},
                },
            },
        }
    },
}

GEMINI_RESPONSE_SCHEMA: dict[str, Any] = {
    "type": "OBJECT",
    "required": ["items"],
    "properties": {
        "items": {
            "type": "ARRAY",
            "items": {
                "type": "OBJECT",
                "required": [
                    "lemma",
                    "classification",
                    "segments",
                    "primary_root_id",
                    "primary_allomorph_id",
                    "bridge_zh",
                ],
                "properties": {
                    "lemma": {"type": "STRING"},
                    "classification": {
                        "type": "STRING",
                        "enum": ["decomposable", "free_root", "opaque_or_atomic"],
                    },
                    "segments": {
                        "type": "ARRAY",
                        "items": {
                            "type": "OBJECT",
                            "required": [
                                "kind",
                                "morpheme_id",
                                "allomorph_id",
                                "surface",
                                "meaning_zh",
                            ],
                            "properties": {
                                "kind": {
                                    "type": "STRING",
                                    "enum": ["prefix", "root", "suffix"],
                                },
                                "morpheme_id": {"type": "STRING"},
                                "allomorph_id": {"type": "STRING", "nullable": True},
                                "surface": {"type": "STRING"},
                                "meaning_zh": {"type": "STRING"},
                            },
                        },
                    },
                    "primary_root_id": {"type": "STRING", "nullable": True},
                    "primary_allomorph_id": {"type": "STRING", "nullable": True},
                    "bridge_zh": {"type": "STRING"},
                },
            },
        }
    },
}


def build_user_prompt(
    batch_items: list[dict[str, Any]],
    candidate_master: dict[str, Any],
) -> str:
    """Build the JSON user prompt combining target words, etymology clues, and master subset."""
    compact_master = _build_compact_master_reference(candidate_master)
    payload = {
        "instruction": "請依據標準母表與詞源線索，完成下方每個詞條的字根拆解與分類。",
        "master": compact_master,
        "words": batch_items,
    }
    return json.dumps(payload, ensure_ascii=False, separators=(",", ":"))


def _parse_json_items(raw_text: str) -> list[dict[str, Any]]:
    text = raw_text.strip()
    if text.startswith("```"):
        text = re.sub(r"^```(?:json)?\s*", "", text)
        text = re.sub(r"\s*```$", "", text)
    parsed = json.loads(text)
    if isinstance(parsed, dict) and isinstance(parsed.get("items"), list):
        return [x for x in parsed["items"] if isinstance(x, dict)]
    if isinstance(parsed, list):
        return [x for x in parsed if isinstance(x, dict)]
    raise ValueError("AI JSON response must contain an 'items' list")


def _http_post_json(
    url: str,
    payload: dict[str, Any],
    *,
    headers: dict[str, str],
    timeout_sec: int = 120,
    max_http_retries: int = 2,
) -> dict[str, Any]:
    data = json.dumps(payload, ensure_ascii=False).encode("utf-8")
    req = urllib.request.Request(url, data=data, headers=headers, method="POST")

    last_err: Exception | None = None
    for attempt in range(max_http_retries + 1):
        try:
            with urllib.request.urlopen(req, timeout=timeout_sec) as resp:
                body = resp.read().decode("utf-8")
                return json.loads(body)
        except urllib.error.HTTPError as exc:
            err_body = ""
            try:
                err_body = exc.read().decode("utf-8", errors="replace")[:500]
            except Exception:
                pass
            last_err = RuntimeError(f"HTTP {exc.code} from {url}: {err_body}")
            if exc.code in {429, 500, 502, 503, 504} and attempt < max_http_retries:
                time.sleep(1.5 * (2**attempt))
                continue
            raise last_err from exc
        except (urllib.error.URLError, TimeoutError) as exc:
            last_err = RuntimeError(f"Network error calling {url}: {exc}")
            if attempt < max_http_retries:
                time.sleep(1.5 * (2**attempt))
                continue
            raise last_err from exc
    raise last_err or RuntimeError("Unexpected HTTP failure")


def call_openai_batch(
    batch_items: list[dict[str, Any]],
    candidate_master: dict[str, Any],
    *,
    model: str = "gpt-4o-mini",
    api_base: str = DEFAULT_OPENAI_API_BASE,
    api_key: str | None = None,
    timeout_sec: int = 120,
) -> list[dict[str, Any]]:
    """Call an OpenAI-compatible Chat Completions API using Structured Outputs."""
    key = api_key or os.environ.get("OPENAI_API_KEY", "").strip()
    if not key:
        raise RuntimeError("Missing OPENAI_API_KEY environment variable for OpenAI provider")

    url = f"{api_base.rstrip('/')}/chat/completions"
    user_prompt = build_user_prompt(batch_items, candidate_master)
    payload = {
        "model": model,
        "temperature": 0.1,
        "messages": [
            {"role": "system", "content": SYSTEM_PROMPT_ZH},
            {"role": "user", "content": user_prompt},
        ],
        "response_format": {
            "type": "json_schema",
            "json_schema": {
                "name": "word_morphemes_batch",
                "strict": True,
                "schema": OPENAI_RESPONSE_SCHEMA,
            },
        },
    }
    headers = {
        "Content-Type": "application/json",
        "Authorization": f"Bearer {key}",
    }
    resp = _http_post_json(url, payload, headers=headers, timeout_sec=timeout_sec)
    choices = resp.get("choices") or []
    if not choices:
        raise RuntimeError(f"OpenAI response contained no choices: {resp!r}")
    content = choices[0].get("message", {}).get("content", "")
    if not content:
        raise RuntimeError("OpenAI response message content was empty")
    return _parse_json_items(content)


def call_gemini_batch(
    batch_items: list[dict[str, Any]],
    candidate_master: dict[str, Any],
    *,
    model: str = "gemini-2.5-flash",
    api_base: str = DEFAULT_GEMINI_API_BASE,
    api_key: str | None = None,
    timeout_sec: int = 120,
) -> list[dict[str, Any]]:
    """Call Google Gemini REST `generateContent` API using Structured Outputs."""
    key = api_key or os.environ.get("GEMINI_API_KEY", "").strip()
    if not key:
        raise RuntimeError("Missing GEMINI_API_KEY environment variable for Gemini provider")

    quoted_model = urllib.parse.quote(model, safe="-_.")
    quoted_key = urllib.parse.quote(key, safe="")
    url = f"{api_base.rstrip('/')}/models/{quoted_model}:generateContent?key={quoted_key}"
    user_prompt = build_user_prompt(batch_items, candidate_master)
    payload = {
        "systemInstruction": {"parts": [{"text": SYSTEM_PROMPT_ZH}]},
        "contents": [{"role": "user", "parts": [{"text": user_prompt}]}],
        "generationConfig": {
            "temperature": 0.1,
            "responseMimeType": "application/json",
            "responseSchema": GEMINI_RESPONSE_SCHEMA,
        },
    }
    headers = {"Content-Type": "application/json"}
    resp = _http_post_json(url, payload, headers=headers, timeout_sec=timeout_sec)
    candidates = resp.get("candidates") or []
    if not candidates:
        raise RuntimeError(f"Gemini response contained no candidates: {resp!r}")
    parts = candidates[0].get("content", {}).get("parts") or []
    text = "".join(str(p.get("text", "")) for p in parts if isinstance(p, dict))
    if not text.strip():
        raise RuntimeError("Gemini response text was empty")
    return _parse_json_items(text)


# ---------------------------------------------------------------------------
# 4. Normalization, Batch Scanning, Retry & Dry-Run Estimation
# ---------------------------------------------------------------------------


def normalize_word_morpheme_record(
    raw: dict[str, Any],
    *,
    expected_lemma: str,
    s2twp: Callable[[str], str],
) -> dict[str, Any]:
    """Normalize a raw AI response record and convert Chinese fields via s2twp."""
    cls = str(raw.get("classification", "")).strip()
    if cls == "opaque_or_atomic":
        return {
            "lemma": expected_lemma,
            "classification": "opaque_or_atomic",
            "segments": [],
            "primary_root_id": None,
            "primary_allomorph_id": None,
            "root_ids": [],
            "allomorph_ids": [],
            "bridge_zh": "",
        }

    raw_segments = raw.get("segments")
    segments: list[dict[str, Any]] = []
    seg_root_ids: list[str] = []
    seg_allomorph_ids: list[str] = []

    if isinstance(raw_segments, list):
        for seg in raw_segments:
            if not isinstance(seg, dict):
                continue
            kind = str(seg.get("kind", "")).strip()
            mid = seg.get("morpheme_id")
            mid_str = str(mid).strip() if isinstance(mid, str) else mid
            aid = seg.get("allomorph_id")
            if kind in {"prefix", "suffix"}:
                aid_val: str | None = None
            elif isinstance(aid, str) and aid.strip():
                aid_val = aid.strip()
            else:
                aid_val = None
            surface = str(seg.get("surface", "")).strip()
            meaning_raw = str(seg.get("meaning_zh", "")).strip()
            meaning_zh = s2twp(meaning_raw) if meaning_raw else ""

            segments.append(
                {
                    "kind": kind,
                    "morpheme_id": mid_str,
                    "allomorph_id": aid_val,
                    "surface": surface,
                    "meaning_zh": meaning_zh,
                }
            )
            if kind == "root":
                if isinstance(mid_str, str) and mid_str and mid_str not in seg_root_ids:
                    seg_root_ids.append(mid_str)
                if isinstance(aid_val, str) and aid_val and aid_val not in seg_allomorph_ids:
                    seg_allomorph_ids.append(aid_val)

    primary_root_id = raw.get("primary_root_id")
    if isinstance(primary_root_id, str):
        primary_root_id = primary_root_id.strip() or None
    primary_allomorph_id = raw.get("primary_allomorph_id")
    if isinstance(primary_allomorph_id, str):
        primary_allomorph_id = primary_allomorph_id.strip() or None

    # Fill omitted primary IDs from the first root segment only when explicitly absent
    if primary_root_id is None and seg_root_ids:
        primary_root_id = seg_root_ids[0]
    if primary_allomorph_id is None and seg_allomorph_ids:
        primary_allomorph_id = seg_allomorph_ids[0]

    # Respect explicit root_ids / allomorph_ids if provided (so validation catches mismatch),
    # otherwise derive deterministically from segments (Structured Outputs omits these).
    if "root_ids" in raw and isinstance(raw["root_ids"], list):
        rec_root_ids = [str(x).strip() for x in raw["root_ids"]]
    else:
        rec_root_ids = seg_root_ids

    if "allomorph_ids" in raw and isinstance(raw["allomorph_ids"], list):
        rec_allomorph_ids = [str(x).strip() for x in raw["allomorph_ids"]]
    else:
        rec_allomorph_ids = seg_allomorph_ids

    bridge_raw = str(raw.get("bridge_zh", "")).strip()
    bridge_zh = s2twp(bridge_raw) if bridge_raw else ""

    return {
        "lemma": expected_lemma,
        "classification": cls,
        "segments": segments,
        "primary_root_id": primary_root_id,
        "primary_allomorph_id": primary_allomorph_id,
        "root_ids": rec_root_ids,
        "allomorph_ids": rec_allomorph_ids,
        "bridge_zh": bridge_zh,
    }


def _build_batch_request_items(
    entries: list[dict[str, Any]],
    etymology_clues: dict[str, dict[str, Any]],
    feedback_by_lemma: dict[str, list[str]],
) -> list[dict[str, Any]]:
    items: list[dict[str, Any]] = []
    for entry in entries:
        lemma = str(entry["lemma"]).strip()
        clue = etymology_clues.get(lemma.lower(), {})
        item: dict[str, Any] = {
            "lemma": lemma,
            "pos": str(entry.get("primary_pos", "")),
            "zh_brief": str(entry.get("zh_brief", "")),
        }
        if clue.get("etymology_text"):
            item["etymology_text"] = str(clue["etymology_text"])
        if clue.get("templates"):
            item["etymology_templates"] = list(clue["templates"])
        if lemma in feedback_by_lemma:
            item["previous_validation_errors"] = feedback_by_lemma[lemma][:5]
        items.append(item)
    return items


def estimate_scan_cost(
    pending_entries: list[dict[str, Any]],
    master: dict[str, Any],
    *,
    etymology_clues: dict[str, dict[str, Any]] | None = None,
    batch_size: int = 20,
    provider: str = "openai",
    model: str | None = None,
) -> dict[str, Any]:
    """Estimate batches, input/output tokens, and approximate USD cost for `--dry-run`."""
    resolved_model = model or DEFAULT_MODELS.get(provider, "gpt-4o-mini")
    effective_batch = max(1, int(batch_size))
    num_pending = len(pending_entries)
    num_batches = math.ceil(num_pending / effective_batch) if num_pending > 0 else 0

    if num_pending == 0:
        est_in_tokens = 0
        est_out_tokens = 0
    else:
        # Measure actual prompt size on a representative sample batch (up to first 3 batches)
        clues = etymology_clues or {}
        sample_batches = min(3, num_batches)
        sample_in_tokens = 0
        sys_tokens = max(1, len(SYSTEM_PROMPT_ZH) // 2)
        for idx in range(sample_batches):
            chunk = pending_entries[idx * effective_batch : (idx + 1) * effective_batch]
            sub = select_candidate_master_subset(chunk, master, etymology_clues=clues)
            items = _build_batch_request_items(chunk, clues, {})
            user_prompt = build_user_prompt(items, sub)
            # Mixed English/JSON + Traditional Chinese heuristic (~3.2 chars/token)
            sample_in_tokens += sys_tokens + max(1, int(len(user_prompt) / 3.2))
        avg_in_per_batch = sample_in_tokens / sample_batches
        est_in_tokens = int(round(avg_in_per_batch * num_batches))
        # Output is ~115 tokens per word on average (segments + Taiwan Traditional bridge_zh)
        est_out_tokens = num_pending * 115

    in_rate, out_rate = MODEL_PRICING_PER_1M_USD.get(resolved_model, (0.15, 0.60))
    est_cost_usd = round(
        (est_in_tokens / 1_000_000.0) * in_rate + (est_out_tokens / 1_000_000.0) * out_rate,
        6,
    )
    return {
        "provider": provider,
        "model": resolved_model,
        "pending_words": num_pending,
        "batch_size": effective_batch,
        "num_batches": num_batches,
        "estimated_input_tokens": est_in_tokens,
        "estimated_output_tokens": est_out_tokens,
        "estimated_cost_usd": est_cost_usd,
        "pricing_per_1m_usd": {"input": in_rate, "output": out_rate},
    }


def scan_words_batch(
    entries: list[dict[str, Any]],
    master: dict[str, Any],
    *,
    etymology_clues: dict[str, dict[str, Any]] | None = None,
    ai_batch_fn: Callable[[list[dict[str, Any]], dict[str, Any]], list[dict[str, Any]]] | None = None,
    provider: str = "openai",
    model: str | None = None,
    api_base: str | None = None,
    api_key: str | None = None,
    max_retries: int = 2,
    use_opencc: bool = True,
) -> tuple[list[dict[str, Any]], list[dict[str, Any]]]:
    """Scan one batch of words, validate strictly against `master`, and retry failed words.

    Returns `(valid_records, failures)`. Records with invalid/orphan IDs or invalid
    Taiwan Traditional Chinese are never returned in `valid_records`.
    """
    if not entries:
        return [], []

    root_ids, allomorph_to_root, affix_kinds = master_lookup_indexes(master)
    s2twp = make_s2twp_converter()
    clues = etymology_clues or {}
    resolved_model = model or DEFAULT_MODELS.get(provider, "gpt-4o-mini")

    def _invoke_ai(
        batch_items: list[dict[str, Any]], cand_master: dict[str, Any]
    ) -> list[dict[str, Any]]:
        if ai_batch_fn is not None:
            return ai_batch_fn(batch_items, cand_master)
        if provider == "openai":
            return call_openai_batch(
                batch_items,
                cand_master,
                model=resolved_model,
                api_base=api_base or DEFAULT_OPENAI_API_BASE,
                api_key=api_key,
            )
        if provider == "gemini":
            return call_gemini_batch(
                batch_items,
                cand_master,
                model=resolved_model,
                api_base=api_base or DEFAULT_GEMINI_API_BASE,
                api_key=api_key,
            )
        raise ValueError(f"Unsupported provider: {provider!r} (expected 'openai' or 'gemini')")

    valid_by_lemma: dict[str, dict[str, Any]] = {}
    feedback_by_lemma: dict[str, list[str]] = {}
    attempts_by_lemma: dict[str, int] = {}
    pending = list(entries)

    for attempt in range(max_retries + 1):
        if not pending:
            break
        cand_master = select_candidate_master_subset(pending, master, etymology_clues=clues)
        batch_items = _build_batch_request_items(pending, clues, feedback_by_lemma)
        for e in pending:
            attempts_by_lemma[str(e["lemma"])] = attempt + 1

        try:
            raw_results = _invoke_ai(batch_items, cand_master)
        except Exception as exc:
            err_msg = f"AI batch invocation error (attempt {attempt + 1}): {exc}"
            for e in pending:
                feedback_by_lemma[str(e["lemma"])] = [err_msg]
            continue

        raw_by_lemma: dict[str, dict[str, Any]] = {}
        if isinstance(raw_results, list):
            for rec in raw_results:
                if isinstance(rec, dict):
                    rlemma = str(rec.get("lemma", "")).strip().lower()
                    if rlemma:
                        raw_by_lemma[rlemma] = rec

        next_pending: list[dict[str, Any]] = []
        for entry in pending:
            lemma = str(entry["lemma"]).strip()
            raw_rec = raw_by_lemma.get(lemma.lower())
            if raw_rec is None:
                feedback_by_lemma[lemma] = [f"{lemma}: missing from AI batch response"]
                next_pending.append(entry)
                continue

            normalized = normalize_word_morpheme_record(
                raw_rec, expected_lemma=lemma, s2twp=s2twp
            )
            errors = validate_word_morpheme_record(
                normalized,
                root_ids=root_ids,
                allomorph_to_root=allomorph_to_root,
                affix_kinds=affix_kinds,
                check_zh=True,
                use_opencc=use_opencc,
            )
            if not errors:
                valid_by_lemma[lemma] = normalized
                feedback_by_lemma.pop(lemma, None)
            else:
                feedback_by_lemma[lemma] = errors
                next_pending.append(entry)

        pending = next_pending

    valid_records = [
        valid_by_lemma[str(e["lemma"]).strip()]
        for e in entries
        if str(e["lemma"]).strip() in valid_by_lemma
    ]
    failures = [
        {
            "lemma": str(e["lemma"]).strip(),
            "errors": feedback_by_lemma.get(str(e["lemma"]).strip(), ["unknown error"]),
            "attempts": attempts_by_lemma.get(str(e["lemma"]).strip(), max_retries + 1),
        }
        for e in pending
    ]
    return valid_records, failures


def run_scan(
    entries: list[dict[str, Any]],
    master: dict[str, Any],
    *,
    output_path: Path,
    etymology_clues: dict[str, dict[str, Any]] | None = None,
    batch_size: int = 20,
    ai_batch_fn: Callable[[list[dict[str, Any]], dict[str, Any]], list[dict[str, Any]]] | None = None,
    provider: str = "openai",
    model: str | None = None,
    api_base: str | None = None,
    api_key: str | None = None,
    max_retries: int = 2,
    dry_run: bool = False,
    use_opencc: bool = True,
    progress_fn: Callable[[str], None] | None = None,
) -> dict[str, Any]:
    """Run resumable batched scanning over `entries` and persist valid records to JSONL."""
    root_ids, allomorph_to_root, affix_kinds = master_lookup_indexes(master)
    existing_raw = load_word_morphemes_jsonl(output_path)

    # Keep only existing records that still pass strict contract validation.
    valid_records_map: dict[str, dict[str, Any]] = {}
    invalid_existing_count = 0
    for lemma, rec in existing_raw.items():
        errs = validate_word_morpheme_record(
            rec,
            root_ids=root_ids,
            allomorph_to_root=allomorph_to_root,
            affix_kinds=affix_kinds,
            check_zh=True,
            use_opencc=use_opencc,
        )
        if not errs:
            valid_records_map[lemma] = rec
        else:
            invalid_existing_count += 1

    todo_entries = [
        e for e in entries if str(e.get("lemma", "")).strip() not in valid_records_map
    ]
    already_done = len(entries) - len(todo_entries)
    estimate = estimate_scan_cost(
        todo_entries,
        master,
        etymology_clues=etymology_clues,
        batch_size=batch_size,
        provider=provider,
        model=model,
    )

    if dry_run:
        return {
            "dry_run": True,
            "total_targets": len(entries),
            "already_done": already_done,
            "invalid_existing_dropped": invalid_existing_count,
            "pending_words": len(todo_entries),
            "scanned_now": 0,
            "total_valid": len(valid_records_map),
            "failed_count": 0,
            "failures": [],
            "estimate": estimate,
        }

    effective_batch = max(1, int(batch_size))
    total_batches = math.ceil(len(todo_entries) / effective_batch) if todo_entries else 0
    all_failures: list[dict[str, Any]] = []
    scanned_now = 0

    for b_idx in range(total_batches):
        chunk = todo_entries[b_idx * effective_batch : (b_idx + 1) * effective_batch]
        if progress_fn is not None:
            progress_fn(
                f"[批次 {b_idx + 1}/{total_batches}] 掃描 {len(chunk)} 筆詞條（{chunk[0]['lemma']} … {chunk[-1]['lemma']}）"
            )
        batch_valid, batch_failures = scan_words_batch(
            chunk,
            master,
            etymology_clues=etymology_clues,
            ai_batch_fn=ai_batch_fn,
            provider=provider,
            model=model,
            api_base=api_base,
            api_key=api_key,
            max_retries=max_retries,
            use_opencc=use_opencc,
        )
        if batch_valid:
            append_word_morpheme_jsonl(output_path, batch_valid)
            for rec in batch_valid:
                valid_records_map[str(rec["lemma"])] = rec
            scanned_now += len(batch_valid)
        if batch_failures:
            all_failures.extend(batch_failures)

    # Compact & sort the output JSONL deterministically at the end of a run.
    if valid_records_map or invalid_existing_count > 0:
        save_word_morphemes_jsonl(output_path, valid_records_map)

    return {
        "dry_run": False,
        "total_targets": len(entries),
        "already_done": already_done,
        "invalid_existing_dropped": invalid_existing_count,
        "pending_words": len(todo_entries),
        "scanned_now": scanned_now,
        "total_valid": len(valid_records_map),
        "failed_count": len(all_failures),
        "failures": all_failures,
        "estimate": estimate,
    }


# ---------------------------------------------------------------------------
# 5. Plain-Language Traditional Chinese Markdown QA Report
# ---------------------------------------------------------------------------


def _pct(num: int, den: int) -> str:
    if den <= 0:
        return "0.0%"
    return f"{(num / den) * 100.0:.1f}%"


def _md_escape(text: Any) -> str:
    return str(text or "").replace("|", "\\|").replace("\n", " ").strip()


def _format_segments_for_md(record: dict[str, Any]) -> str:
    segments = record.get("segments") or []
    if not segments:
        return "（不拆）"
    parts = []
    for seg in segments:
        if not isinstance(seg, dict):
            continue
        surf = str(seg.get("surface", "")).strip()
        zh = str(seg.get("meaning_zh", "")).strip()
        kind = str(seg.get("kind", "")).strip()
        if kind == "prefix" and not surf.endswith("-"):
            surf = f"{surf}-"
        elif kind == "suffix" and not surf.startswith("-"):
            surf = f"-{surf}"
        parts.append(f"`{surf}`({zh})" if zh else f"`{surf}`")
    return " + ".join(parts) if parts else "（不拆）"


def _evaluate_zh_field_stats(
    values: Iterable[str], *, use_opencc: bool
) -> dict[str, Any]:
    total = 0
    non_empty = 0
    has_cjk = 0
    no_simplified = 0
    sample_issues: list[str] = []

    for val in values:
        total += 1
        s = val.strip() if isinstance(val, str) else ""
        if not s:
            if len(sample_issues) < 8:
                sample_issues.append("（空白）")
            continue
        non_empty += 1
        if CJK_RE.search(s):
            has_cjk += 1
        else:
            if len(sample_issues) < 8:
                sample_issues.append(f"純英文：{s}")
            continue
        simp = find_simplified_chars(s, use_opencc=use_opencc)
        if not simp:
            no_simplified += 1
        else:
            if len(sample_issues) < 8:
                sample_issues.append(f"含簡體 {simp[:3]}：{s}")

    return {
        "total": total,
        "non_empty": non_empty,
        "has_cjk": has_cjk,
        "no_simplified": no_simplified,
        "sample_issues": sample_issues,
    }


def _build_boundary_checks(
    records: dict[str, dict[str, Any]],
    roots_by_id: dict[str, dict[str, Any]],
) -> list[dict[str, str]]:
    """Inspect all key boundary test cases defined for Phase 6-1."""
    rows: list[dict[str, str]] = []

    def _get(lemma: str) -> dict[str, Any] | None:
        return records.get(lemma)

    # 1. Same-spelling cognate roots: reject / project / inject / eject
    same_spell_group = ("reject", "project", "inject", "eject")
    ref_reject = _get("reject")
    ref_root_id = ref_reject.get("primary_root_id") if ref_reject else None
    ref_allo_id = ref_reject.get("primary_allomorph_id") if ref_reject else None
    ref_family_id = (
        str(roots_by_id.get(str(ref_root_id), {}).get("family_id", ""))
        if ref_root_id
        else ""
    )
    for w in same_spell_group:
        rec = _get(w)
        if rec is None:
            status = "未收錄"
        elif (
            rec.get("classification") == "decomposable"
            and rec.get("primary_root_id")
            and (ref_root_id is None or rec.get("primary_root_id") == ref_root_id)
            and (ref_allo_id is None or rec.get("primary_allomorph_id") == ref_allo_id)
        ):
            status = "通過（同拼法同字根詞）"
        else:
            status = "需複查（拼法或主字根未對齊）"
        rows.append(_boundary_row("同拼法同字根詞", w, rec, status))

    # 2. Cognate allomorphs (同源變體): adjacent / jet
    for w in ("adjacent", "jet"):
        rec = _get(w)
        if rec is None:
            status = "未收錄"
        else:
            rid = rec.get("primary_root_id")
            aid = rec.get("primary_allomorph_id")
            fam = str(roots_by_id.get(str(rid), {}).get("family_id", "")) if rid else ""
            if rid and aid:
                if ref_family_id and fam == ref_family_id and aid != ref_allo_id:
                    status = "通過（同源變體分流）"
                elif not ref_family_id:
                    status = "通過（已標註字根變體）"
                else:
                    status = "需複查（家族或變體未區隔）"
            else:
                status = "需複查（缺少主字根／變體）"
        rows.append(_boundary_row("同源變體（與 ject 同家族）", w, rec, status))

    # 3. Polysemous prefix `re-`: return / reject / rewrite
    re_words = ("return", "reject", "rewrite")
    re_meanings: dict[str, str] = {}
    for w in re_words:
        rec = _get(w)
        if rec and rec.get("segments"):
            first = rec["segments"][0]
            if isinstance(first, dict) and first.get("kind") == "prefix":
                re_meanings[w] = str(first.get("meaning_zh", "")).strip()
    distinct_re = len({m for m in re_meanings.values() if m})
    for w in re_words:
        rec = _get(w)
        if rec is None:
            status = "未收錄"
        elif rec.get("classification") == "decomposable" and w in re_meanings and re_meanings[w]:
            if len(re_meanings) >= 2 and distinct_re < 2:
                status = "需複查（re- 語境釋義未區分）"
            else:
                status = f"通過（re-：{re_meanings[w]}）"
        else:
            status = "需複查（缺少 re- 前綴釋義）"
        rows.append(_boundary_row("多義前綴 re- 語境分流", w, rec, status))

    # 4. Free roots (本身即字根): port / act / press / form
    for w in ("port", "act", "press", "form"):
        rec = _get(w)
        if rec is None:
            status = "未收錄"
        elif rec.get("classification") == "free_root" and len(rec.get("segments") or []) == 1:
            status = "通過（本身即字根）"
        else:
            status = f"需複查（實為 {rec.get('classification')}）"
        rows.append(_boundary_row("本身即字根（不拆段）", w, rec, status))

    # 5. Multi-root compounds: autobiography / manufacturer
    for w in ("autobiography", "manufacturer"):
        rec = _get(w)
        if rec is None:
            status = "未收錄"
        elif rec.get("classification") == "decomposable" and len(rec.get("root_ids") or []) >= 2:
            status = f"通過（含 {len(rec['root_ids'])} 個字根）"
        else:
            status = "需複查（未拆出多字根）"
        rows.append(_boundary_row("多字根複合詞", w, rec, status))

    # 6. Homograph isolation: pedal vs. pediatric
    pedal_rec = _get("pedal")
    pediatric_rec = _get("pediatric")
    pedal_root = pedal_rec.get("primary_root_id") if pedal_rec else None
    pediatric_root = pediatric_rec.get("primary_root_id") if pediatric_rec else None
    for w, other_root in (("pedal", pediatric_root), ("pediatric", pedal_root)):
        rec = _get(w)
        if rec is None:
            status = "未收錄"
        else:
            my_root = rec.get("primary_root_id")
            if my_root and other_root and my_root != other_root:
                status = "通過（同形異源已隔離）"
            elif my_root and not other_root:
                status = "已收錄（待對照另一詞）"
            else:
                status = "需複查（同形異源未隔離）"
        rows.append(_boundary_row("同形異源隔離（腳 vs. 兒童）", w, rec, status))

    # 7. Opaque or atomic (不拆): understand / carpet / cat
    for w in ("understand", "carpet", "cat"):
        rec = _get(w)
        if rec is None:
            status = "未收錄"
        elif rec.get("classification") == "opaque_or_atomic" and not rec.get("segments"):
            status = "通過（維持不拆）"
        else:
            status = f"需複查（誤拆為 {rec.get('classification')}）"
        rows.append(_boundary_row("不拆詞條（防偽拆解）", w, rec, status))

    return rows


def _boundary_row(
    category: str, lemma: str, rec: dict[str, Any] | None, status: str
) -> dict[str, str]:
    cls_labels = {
        "decomposable": "可拆解",
        "free_root": "本身即字根",
        "opaque_or_atomic": "不拆",
    }
    if rec is None:
        return {
            "category": category,
            "lemma": lemma,
            "cls": "—",
            "segments": "—",
            "ids": "—",
            "bridge_zh": "—",
            "status": status,
        }
    rid = rec.get("primary_root_id") or "—"
    aid = rec.get("primary_allomorph_id") or "—"
    id_display = f"`{rid}` / `{aid}`" if rid != "—" else "—"
    return {
        "category": category,
        "lemma": lemma,
        "cls": cls_labels.get(str(rec.get("classification", "")), str(rec.get("classification", ""))),
        "segments": _format_segments_for_md(rec),
        "ids": id_display,
        "bridge_zh": str(rec.get("bridge_zh", "") or "—"),
        "status": status,
    }


def generate_qa_report(
    records: dict[str, dict[str, Any]],
    master: dict[str, Any],
    *,
    target_entries: list[dict[str, Any]] | None = None,
    report_path: Path | None = None,
    sample_size_per_class: int = 10,
    random_seed: int = 42,
    use_opencc: bool = True,
) -> str:
    """Generate a plain-language Taiwan Traditional Chinese Markdown QA report."""
    root_ids, allomorph_to_root, affix_kinds = master_lookup_indexes(master)
    roots_by_id = {
        str(r["root_id"]): r for r in master.get("roots", []) if isinstance(r, dict) and r.get("root_id")
    }
    allos_by_id = {
        str(a["allomorph_id"]): a
        for a in master.get("root_allomorphs", [])
        if isinstance(a, dict) and a.get("allomorph_id")
    }
    allos_by_root: dict[str, list[dict[str, Any]]] = defaultdict(list)
    for a in master.get("root_allomorphs", []):
        if isinstance(a, dict) and a.get("root_id"):
            allos_by_root[str(a["root_id"])].append(a)

    entries_by_lemma: dict[str, dict[str, Any]] = {}
    if target_entries:
        for e in target_entries:
            lem = str(e.get("lemma", "")).strip()
            if lem:
                entries_by_lemma[lem] = e

    scanned_count = len(records)
    target_count = len(target_entries) if target_entries is not None else scanned_count
    unscanned_count = max(0, target_count - scanned_count)

    by_class: dict[str, list[dict[str, Any]]] = {
        "decomposable": [],
        "free_root": [],
        "opaque_or_atomic": [],
    }
    other_class_count = 0
    for lemma in sorted(records.keys()):
        rec = records[lemma]
        cls = str(rec.get("classification", ""))
        if cls in by_class:
            by_class[cls].append(rec)
        else:
            other_class_count += 1

    decomp_count = len(by_class["decomposable"])
    free_count = len(by_class["free_root"])
    opaque_count = len(by_class["opaque_or_atomic"])
    effective_count = decomp_count + free_count

    # Section 2: Taiwan Traditional Chinese quality metrics
    seg_meanings: list[str] = []
    bridges: list[str] = []
    for rec in by_class["decomposable"] + by_class["free_root"]:
        bridges.append(str(rec.get("bridge_zh", "")))
        for seg in rec.get("segments") or []:
            if isinstance(seg, dict):
                seg_meanings.append(str(seg.get("meaning_zh", "")))

    seg_zh_stats = _evaluate_zh_field_stats(seg_meanings, use_opencc=use_opencc)
    bridge_zh_stats = _evaluate_zh_field_stats(bridges, use_opencc=use_opencc)

    # Section 3: Master referential integrity & orphan ID checks
    passed_records = 0
    orphan_root_ids = 0
    orphan_allomorph_ids = 0
    orphan_affix_ids = 0
    mismatched_allomorph_root = 0
    other_validation_errors = 0
    validation_issue_samples: list[str] = []

    for lemma in sorted(records.keys()):
        rec = records[lemma]
        errs = validate_word_morpheme_record(
            rec,
            root_ids=root_ids,
            allomorph_to_root=allomorph_to_root,
            affix_kinds=affix_kinds,
            check_zh=True,
            use_opencc=use_opencc,
        )
        if not errs:
            passed_records += 1
        else:
            for err in errs:
                if "unknown root morpheme_id" in err or "not in roots master" in err:
                    orphan_root_ids += 1
                elif "unknown allomorph_id" in err or "not in root_allomorphs master" in err:
                    orphan_allomorph_ids += 1
                elif "unknown affix morpheme_id" in err:
                    orphan_affix_ids += 1
                elif "belongs to root" in err or "does not belong to primary_root_id" in err:
                    mismatched_allomorph_root += 1
                else:
                    other_validation_errors += 1
                if len(validation_issue_samples) < 20:
                    validation_issue_samples.append(err)

    total_orphans = orphan_root_ids + orphan_allomorph_ids + orphan_affix_ids

    # Section 4: Top 20 high-frequency roots (same-spelling counts & cognate allomorphs)
    root_lemmas: dict[str, set[str]] = defaultdict(set)
    root_allo_counts: dict[str, Counter[str]] = defaultdict(Counter)
    for lemma, rec in records.items():
        if rec.get("classification") not in {"decomposable", "free_root"}:
            continue
        seen_pairs: set[tuple[str, str]] = set()
        for seg in rec.get("segments") or []:
            if not isinstance(seg, dict) or seg.get("kind") != "root":
                continue
            rid = str(seg.get("morpheme_id") or "")
            aid = str(seg.get("allomorph_id") or "")
            if rid:
                root_lemmas[rid].add(lemma)
                if aid and (rid, aid) not in seen_pairs:
                    seen_pairs.add((rid, aid))
                    root_allo_counts[rid][aid] += 1

    top_roots = sorted(
        root_lemmas.items(), key=lambda kv: (-len(kv[1]), kv[0])
    )[:20]

    # Section 5: Key boundary cases
    boundary_rows = _build_boundary_checks(records, roots_by_id)

    # Section 6: Reproducible random samples per class
    rng = random.Random(random_seed)

    def _pick_samples(pool: list[dict[str, Any]]) -> list[dict[str, Any]]:
        if len(pool) <= sample_size_per_class:
            return list(pool)
        return rng.sample(pool, sample_size_per_class)

    decomp_samples = _pick_samples(by_class["decomposable"])
    free_samples = _pick_samples(by_class["free_root"])
    opaque_samples = _pick_samples(by_class["opaque_or_atomic"])

    # Assemble Markdown document
    generated_at = datetime.now(timezone.utc).strftime("%Y-%m-%d %H:%M UTC")
    lines: list[str] = [
        "# Glossa 離線字根拆解品質抽檢報告",
        "",
        f"- 產生時間：{generated_at}",
        f"- 母表規模：{len(roots_by_id)} 個字根、{len(allos_by_id)} 個同源變體拼法、{len(affix_kinds)} 個前綴／後綴",
        "",
        "## 1. 總覽統計",
        "",
        "| 項目 | 筆數 | 佔比 |",
        "| --- | ---: | ---: |",
        f"| 目標詞條數 | {target_count} | 100.0% |",
        f"| 已掃描詞條數 | {scanned_count} | {_pct(scanned_count, target_count)} |",
        f"| 尚未掃描／待補齊 | {unscanned_count} | {_pct(unscanned_count, target_count)} |",
        f"| 可拆解（`decomposable`） | {decomp_count} | {_pct(decomp_count, scanned_count)} |",
        f"| 本身即字根（`free_root`） | {free_count} | {_pct(free_count, scanned_count)} |",
        f"| 不拆（`opaque_or_atomic`） | {opaque_count} | {_pct(opaque_count, scanned_count)} |",
        f"| **有效收錄總計（可拆解＋本身即字根）** | **{effective_count}** | **{_pct(effective_count, scanned_count)}** |",
    ]
    if other_class_count:
        lines.append(f"| 異常分類筆數 | {other_class_count} | {_pct(other_class_count, scanned_count)} |")

    lines.extend(
        [
            "",
            "## 2. 台灣繁體中文品質完整率",
            "",
            "| 檢核欄位 | 總筆數 | 非空率 | 無純英文率 | 無殘留簡體率 |",
            "| --- | ---: | ---: | ---: | ---: |",
            (
                f"| 拆解片段當下語境釋義（`segments[].meaning_zh`） | {seg_zh_stats['total']} | "
                f"{_pct(seg_zh_stats['non_empty'], seg_zh_stats['total'])} | "
                f"{_pct(seg_zh_stats['has_cjk'], seg_zh_stats['total'])} | "
                f"{_pct(seg_zh_stats['no_simplified'], seg_zh_stats['total'])} |"
            ),
            (
                f"| 白話中文語意橋接（`bridge_zh`） | {bridge_zh_stats['total']} | "
                f"{_pct(bridge_zh_stats['non_empty'], bridge_zh_stats['total'])} | "
                f"{_pct(bridge_zh_stats['has_cjk'], bridge_zh_stats['total'])} | "
                f"{_pct(bridge_zh_stats['no_simplified'], bridge_zh_stats['total'])} |"
            ),
        ]
    )
    if seg_zh_stats["sample_issues"] or bridge_zh_stats["sample_issues"]:
        lines.append("")
        lines.append("中文品質待修訂抽樣：")
        for msg in (seg_zh_stats["sample_issues"] + bridge_zh_stats["sample_issues"])[:10]:
            lines.append(f"- {msg}")

    integrity_badge = (
        "通過（0 筆孤立 ID）"
        if total_orphans == 0 and mismatched_allomorph_root == 0 and passed_records == scanned_count
        else "發現異常（請先修正再編譯詞典）"
    )
    lines.extend(
        [
            "",
            "## 3. 母表參照完整性與孤立 ID 檢查",
            "",
            f"- 整體結論：**{integrity_badge}**",
            "",
            "| 檢查項目 | 結果 |",
            "| --- | ---: |",
            f"| 通過完整合約檢核詞條數 | {passed_records} / {scanned_count}（{_pct(passed_records, scanned_count)}） |",
            f"| 孤立 `root_id` 數 | {orphan_root_ids} |",
            f"| 孤立 `allomorph_id` 數 | {orphan_allomorph_ids} |",
            f"| 孤立 `affix_id` 數 | {orphan_affix_ids} |",
            f"| `allomorph_id` 與 `root_id` 不匹配數 | {mismatched_allomorph_root} |",
            f"| 其他結構或中文檢核錯誤數 | {other_validation_errors} |",
        ]
    )
    if validation_issue_samples:
        lines.append("")
        lines.append("異常明細（最多列前 20 筆）：")
        for err in validation_issue_samples:
            lines.append(f"- `{err}`")

    lines.extend(
        [
            "",
            "## 4. 高頻字根 Top 20 統計",
            "",
            "| 排名 | 字根 | 核心意思 | 同字根詞總數 | 同拼法分組明細 | 同源變體數（母表） | 代表詞條 |",
            "| ---: | --- | --- | ---: | --- | ---: | --- |",
        ]
    )
    if not top_roots:
        lines.append("| — | — | — | 0 | 尚無有效字根拆解資料 | 0 | — |")
    else:
        for rank, (rid, lemmas_set) in enumerate(top_roots, start=1):
            rmeta = roots_by_id.get(rid, {})
            cform = str(rmeta.get("canonical_form", rid))
            core_zh = str(rmeta.get("core_meaning_zh", "—"))
            allo_counter = root_allo_counts.get(rid, Counter())
            same_spell_parts = []
            for aid, cnt in allo_counter.most_common():
                sform = str(allos_by_id.get(aid, {}).get("surface_form", aid))
                same_spell_parts.append(f"`{sform}`({cnt})")
            same_spell_desc = "、".join(same_spell_parts) if same_spell_parts else "—"
            variant_count = len(allos_by_root.get(rid, []))
            sample_words = ", ".join(sorted(lemmas_set)[:5])
            lines.append(
                f"| {rank} | `{_md_escape(cform)}` (`{_md_escape(rid)}`) | "
                f"{_md_escape(core_zh)} | {len(lemmas_set)} | {same_spell_desc} | "
                f"{variant_count} | {_md_escape(sample_words)} |"
            )

    lines.extend(
        [
            "",
            "## 5. 關鍵邊界詞驗證抽樣表",
            "",
            "| 驗證項目 | 詞條 | 分類 | 字根拆解片段 | 主字根 / 同源變體 ID | 白話中文語意橋接 | 檢查結果 |",
            "| --- | --- | --- | --- | --- | --- | --- |",
        ]
    )
    for row in boundary_rows:
        lines.append(
            f"| {_md_escape(row['category'])} | `{_md_escape(row['lemma'])}` | "
            f"{_md_escape(row['cls'])} | {row['segments']} | {row['ids']} | "
            f"{_md_escape(row['bridge_zh'])} | {_md_escape(row['status'])} |"
        )

    lines.extend(
        [
            "",
            f"## 6. 隨機抽樣檢視表（每類最多 {sample_size_per_class} 筆，種子={random_seed}）",
            "",
            "### 6.1 可拆解詞條（`decomposable`）",
            "",
            "| 詞條 | 字根拆解片段 | 主字根 / 變體 ID | 白話中文語意橋接 |",
            "| --- | --- | --- | --- |",
        ]
    )
    if not decomp_samples:
        lines.append("| — | 尚無資料 | — | — |")
    else:
        for rec in decomp_samples:
            rid = rec.get("primary_root_id") or "—"
            aid = rec.get("primary_allomorph_id") or "—"
            lines.append(
                f"| `{_md_escape(rec['lemma'])}` | {_format_segments_for_md(rec)} | "
                f"`{_md_escape(rid)}` / `{_md_escape(aid)}` | {_md_escape(rec.get('bridge_zh', ''))} |"
            )

    lines.extend(
        [
            "",
            "### 6.2 本身即字根詞條（`free_root`）",
            "",
            "| 詞條 | 字根 / 變體 ID | 當下核心意思 | 白話中文語意說明 |",
            "| --- | --- | --- | --- |",
        ]
    )
    if not free_samples:
        lines.append("| — | 尚無資料 | — | — |")
    else:
        for rec in free_samples:
            rid = rec.get("primary_root_id") or "—"
            aid = rec.get("primary_allomorph_id") or "—"
            seg_zh = ""
            if rec.get("segments"):
                seg_zh = str(rec["segments"][0].get("meaning_zh", ""))
            lines.append(
                f"| `{_md_escape(rec['lemma'])}` | `{_md_escape(rid)}` / `{_md_escape(aid)}` | "
                f"{_md_escape(seg_zh)} | {_md_escape(rec.get('bridge_zh', ''))} |"
            )

    lines.extend(
        [
            "",
            "### 6.3 不拆詞條（`opaque_or_atomic`）",
            "",
            "| 詞條 | 詞性 | 簡要中文釋義 | 備註 |",
            "| --- | --- | --- | --- |",
        ]
    )
    if not opaque_samples:
        lines.append("| — | — | 尚無資料 | — |")
    else:
        for rec in opaque_samples:
            lemma = str(rec["lemma"])
            meta = entries_by_lemma.get(lemma, {})
            pos = str(meta.get("primary_pos", "—"))
            zh_brief = str(meta.get("zh_brief", "—"))
            lines.append(
                f"| `{_md_escape(lemma)}` | {_md_escape(pos)} | {_md_escape(zh_brief)} | "
                "單一基礎詞或語意不透明，維持不拆 |"
            )

    report_md = "\n".join(lines) + "\n"
    if report_path is not None:
        report_path.parent.mkdir(parents=True, exist_ok=True)
        tmp = report_path.with_suffix(report_path.suffix + ".tmp")
        tmp.write_text(report_md, encoding="utf-8")
        tmp.replace(report_path)

    return report_md


# ---------------------------------------------------------------------------
# 6. CLI Entrypoint
# ---------------------------------------------------------------------------


def _default_db_path() -> Path:
    repo_root = _SCRIPT_DIR.parent.parent
    full_db = repo_root / "data" / "reference.sqlite"
    if full_db.exists():
        return full_db
    return repo_root / "data" / "sample_reference.sqlite"


def build_arg_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        description="Glossa Phase 6-1 全詞典字根掃描與品質抽檢工具"
    )
    parser.add_argument(
        "--db",
        type=Path,
        default=_default_db_path(),
        help="來源 SQLite 詞典路徑（預設優先讀取 data/reference.sqlite）",
    )
    parser.add_argument(
        "--master",
        type=Path,
        default=DEFAULT_ROOT_MASTER_PATH,
        help="標準字根母表 JSON 路徑（預設 tools/dict-builder/data/root_master.json）",
    )
    parser.add_argument(
        "--kaikki-jsonl",
        type=Path,
        default=None,
        help="Kaikki 英文詞典 .jsonl 或 .jsonl.gz 路徑（用於擷取詞源線索）",
    )
    parser.add_argument(
        "--etymology-cache",
        type=Path,
        default=DEFAULT_ETYMOLOGY_CACHE_PATH,
        help="詞源線索快取 JSONL 路徑（預設 tools/dict-builder/.cache/etymology_clues.jsonl）",
    )
    parser.add_argument(
        "--output",
        type=Path,
        default=DEFAULT_WORD_MORPHEMES_PATH,
        help="輸出字根拆解 JSONL 路徑（支援斷點續傳）",
    )
    parser.add_argument(
        "--report",
        type=Path,
        default=None,
        help="輸出 Markdown 品質抽檢報告路徑",
    )
    parser.add_argument(
        "--pilot",
        type=int,
        default=None,
        help="試跑選詞筆數（例如 --pilot 100，優先涵蓋關鍵邊界詞）",
    )
    parser.add_argument(
        "--max-words",
        type=int,
        default=None,
        help="從 SQLite 詞典讀取的最大詞條數上限",
    )
    parser.add_argument(
        "--include-phrases",
        action="store_true",
        help="是否包含含空格的片語詞條（預設略過）",
    )
    parser.add_argument(
        "--batch-size",
        type=int,
        default=20,
        help="每批送往 AI 對齊的詞條數（預設 20）",
    )
    parser.add_argument(
        "--provider",
        choices=("openai", "gemini"),
        default="openai",
        help="AI API 供應商（openai 或 gemini，預設 openai）",
    )
    parser.add_argument(
        "--model",
        type=str,
        default=None,
        help="指定模型名稱（未指定時 openai 預設 gpt-4o-mini、gemini 預設 gemini-2.5-flash）",
    )
    parser.add_argument(
        "--api-base",
        type=str,
        default=None,
        help="自訂 API Base URL（選填，用於 OpenAI-compatible 端點）",
    )
    parser.add_argument(
        "--max-retries",
        type=int,
        default=2,
        help="單批驗證失敗詞條的最多重試次數（預設 2）",
    )
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="僅估算待掃描字數、批次數、預估 token 與費用，不呼叫 AI API",
    )
    parser.add_argument(
        "--report-only",
        action="store_true",
        help="不執行 AI 掃描，直接依現有 --output 與 --master 產生品質抽檢報告",
    )
    parser.add_argument(
        "--sample-size",
        type=int,
        default=10,
        help="抽檢報告中每類隨機抽樣筆數（預設 10）",
    )
    parser.add_argument(
        "--seed",
        type=int,
        default=42,
        help="隨機抽樣固定種子（預設 42，確保報告可重現）",
    )
    return parser


def main(argv: list[str] | None = None) -> int:
    parser = build_arg_parser()
    args = parser.parse_args(argv)

    if not args.master.exists():
        print(f"錯誤：找不到標準字根母表 {args.master}", file=sys.stderr)
        return 2
    master = load_root_master(args.master)

    target_entries: list[dict[str, Any]] | None = None
    if args.db and args.db.exists():
        target_entries = load_target_entries_from_db(
            args.db,
            max_words=args.max_words,
            include_phrases=args.include_phrases,
        )
        if args.pilot is not None:
            target_entries = select_pilot_words(target_entries, count=args.pilot)
    elif not args.report_only:
        print(f"錯誤：找不到 SQLite 詞典 {args.db}", file=sys.stderr)
        return 2

    if args.report_only:
        records = load_word_morphemes_jsonl(args.output)
        report_dest = args.report or DEFAULT_QA_REPORT_PATH
        generate_qa_report(
            records,
            master,
            target_entries=target_entries,
            report_path=report_dest,
            sample_size_per_class=args.sample_size,
            random_seed=args.seed,
        )
        print(f"已產生品質抽檢報告：{report_dest}（共檢核 {len(records)} 筆詞條）")
        return 0

    assert target_entries is not None
    etymology_clues: dict[str, dict[str, Any]] = {}
    if args.kaikki_jsonl is not None:
        target_set = {str(e["lemma"]).lower() for e in target_entries}
        etymology_clues = extract_etymology_clues(
            args.kaikki_jsonl,
            target_lemmas=target_set,
            cache_path=args.etymology_cache,
        )
        print(f"已擷取 Kaikki 詞源線索：{len(etymology_clues)} / {len(target_set)} 筆詞條")
    elif args.etymology_cache and args.etymology_cache.exists():
        cached = load_etymology_clues_cache(args.etymology_cache)
        target_set = {str(e["lemma"]).lower() for e in target_entries}
        etymology_clues = {k: v for k, v in cached.items() if k in target_set}
        if etymology_clues:
            print(f"已載入快取詞源線索：{len(etymology_clues)} 筆詞條")

    summary = run_scan(
        target_entries,
        master,
        output_path=args.output,
        etymology_clues=etymology_clues,
        batch_size=args.batch_size,
        provider=args.provider,
        model=args.model,
        api_base=args.api_base,
        max_retries=args.max_retries,
        dry_run=args.dry_run,
        progress_fn=print,
    )

    if args.dry_run:
        est = summary["estimate"]
        print("=== Dry-Run 掃描預估 ===")
        print(f"目標詞條總數：{summary['total_targets']}")
        print(f"已完成且合法：{summary['already_done']}")
        print(f"待掃描詞條數：{est['pending_words']}")
        print(f"打包批次數　：{est['num_batches']} 批（每批 {est['batch_size']} 字）")
        print(f"供應商／模型：{est['provider']} / {est['model']}")
        print(f"預估 Input Tokens ：{est['estimated_input_tokens']:,}")
        print(f"預估 Output Tokens：{est['estimated_output_tokens']:,}")
        print(f"預估費用（USD）   ：${est['estimated_cost_usd']:.4f}")
        return 0

    print(
        f"掃描完成：本次新增 {summary['scanned_now']} 筆、累計合法 {summary['total_valid']} 筆、"
        f"檢核失敗 {summary['failed_count']} 筆。"
    )
    if summary["failures"]:
        print("檢核失敗清單（未寫入孤立 ID）：", file=sys.stderr)
        for fail in summary["failures"][:20]:
            print(f"  - {fail['lemma']}: {fail['errors'][:2]}", file=sys.stderr)

    if args.report is not None:
        records = load_word_morphemes_jsonl(args.output)
        generate_qa_report(
            records,
            master,
            target_entries=target_entries,
            report_path=args.report,
            sample_size_per_class=args.sample_size,
            random_seed=args.seed,
        )
        print(f"已產生品質抽檢報告：{args.report}")

    return 0 if summary["failed_count"] == 0 else 1


if __name__ == "__main__":
    raise SystemExit(main())
