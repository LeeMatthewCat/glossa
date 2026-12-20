#!/usr/bin/env python3
"""Offline word-root & affix master table builder (Phase 6-1).

Responsibilities:
  1. Download and cache MIT-licensed `colingoldberg/morphemes` (`morphemes.json`).
  2. Parse, clean, merge same-etymon variants, isolate homographs (e.g. `ped_foot`
     vs `ped_child`), and overlay curated high-frequency roots/prefixes/suffixes
     with Taiwan Traditional Chinese glosses (`build_master_from_morphemes`).
  3. Batch-enrich remaining items with Taiwan Traditional Chinese meanings and
     explanations via OpenAI-compatible or Gemini REST Structured Outputs, with
     atomic checkpoint resume, OpenCC `s2twp` normalization, zh-TW validation,
     retry logic, dry-run cost estimation, and dependency-injected `ai_batch_fn`
     for 100% offline unit tests (`enrich_master_zh`).

Pure Python 3.12 stdlib (uses `morpheme_contract.py` + optional `opencc`).
"""

from __future__ import annotations

import argparse
import datetime as _dt
import json
import os
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path
from typing import Any, Callable

TOOL_DIR = Path(__file__).resolve().parent
if str(TOOL_DIR) not in sys.path:
    sys.path.insert(0, str(TOOL_DIR))

from morpheme_contract import (
    DEFAULT_ROOT_MASTER_PATH,
    MORPHEMES_LICENSE_ENTRY,
    load_root_master,
    make_s2twp_converter,
    save_root_master,
    validate_master_data,
    validate_traditional_chinese,
)

MASTER_SCHEMA_VERSION = "1"
DEFAULT_MORPHEMES_URL = (
    "https://raw.githubusercontent.com/colingoldberg/morphemes/master/data/morphemes.json"
)
DEFAULT_CACHE_PATH = TOOL_DIR / ".cache" / "morphemes.json"

DEFAULT_OPENAI_API_BASE = "https://api.openai.com/v1"
DEFAULT_OPENAI_MODEL = "gpt-4o-mini"
DEFAULT_GEMINI_API_BASE = "https://generativelanguage.googleapis.com/v1beta"
DEFAULT_GEMINI_MODEL = "gemini-2.5-flash"

# Pricing per 1M tokens (input_usd, output_usd) for dry-run estimation.
_MODEL_PRICING_PER_1M: dict[str, tuple[float, float]] = {
    "gpt-4o-mini": (0.15, 0.60),
    "gpt-4.1-mini": (0.40, 1.60),
    "gpt-4.1-nano": (0.10, 0.40),
    "gpt-4o": (2.50, 10.00),
    "gemini-2.5-flash": (0.15, 0.60),
    "gemini-2.5-flash-lite": (0.10, 0.40),
    "gemini-2.0-flash": (0.10, 0.40),
    "gemini-2.5-pro": (1.25, 10.00),
}

_ALPHA_FORM_RE = re.compile(r"^[a-z]{1,24}$")
_WIKI_BRACKET_RE = re.compile(r"\[[^\]]*\]")
_SEMANTIC_WORD_RE = re.compile(r"[a-z]{2,18}")

# Entries in colingoldberg/morphemes to exclude as noise, nationality modifiers,
# pure grammatical inflections, or deprecated stubs.
_EXCLUDED_KEYS: frozenset[str] = frozenset(
    {
        # Nationality / region modifiers
        "Afro",
        "Anglo",
        "Euro",
        "Franco",
        "Indo",
        "Hell-",
        # Pure grammatical inflections & contractions (separate from word-root analysis)
        "-n't",
        "-ied",
        "-ued",
        "-ed",
        "-en-plural",
        "-er-comparative",
        "-est",
        "-es",
        "-ies-plural",
        "-ies",
        "-s-plural",
        "-s",
        "-ing",
        # Deprecated / broken stubs
        "the- --deprecated--",
    }
)

# Known corrupted form injections inside specific colingoldberg/morphemes entries.
_CORRUPT_FORM_STRIP: dict[str, frozenset[str]] = {
    "acti-": frozenset({"acou"}),
    "-ably": frozenset({"apt", "ept"}),
    "-cule": frozenset({"molecule", "molecular"}),
    "tang-, -ting-, tact-, tag-": frozenset({"tect", "teg"}),
}

_MEANING_STOPWORDS: frozenset[str] = frozenset(
    {
        "a",
        "an",
        "and",
        "as",
        "at",
        "be",
        "being",
        "by",
        "denoting",
        "for",
        "form",
        "forming",
        "from",
        "having",
        "in",
        "into",
        "is",
        "it",
        "like",
        "make",
        "making",
        "noun",
        "of",
        "off",
        "on",
        "one",
        "or",
        "pertaining",
        "quality",
        "relating",
        "something",
        "state",
        "suffix",
        "that",
        "the",
        "to",
        "verb",
        "who",
        "with",
    }
)


# ---------------------------------------------------------------------------
# Curated High-Frequency Roots, Prefixes & Suffixes (Taiwan Traditional Chinese)
# ---------------------------------------------------------------------------
# Compact spec formats:
# Root spec:
#   (root_id, canonical_form, allomorph_specs, origin, core_meaning_zh,
#    all_meanings_zh, explanation_zh, meaning_en, etymology_note, source_keys)
# where each allomorph_spec is:
#   (allomorph_id, surface_form, is_canonical, note_zh)
#
# Affix spec:
#   (affix_id, canonical_form, surface_forms, origin, core_meaning_zh,
#    all_meanings_zh, explanation_zh, meaning_en, source_keys)


def _r(
    root_id: str,
    canonical: str,
    variants: list[str | tuple[str, str, str]],
    origin: str,
    core_zh: str,
    all_zh: list[str],
    expl_zh: str,
    meaning_en: str,
    etymology: str = "",
    source_keys: tuple[str, ...] = (),
) -> dict[str, Any]:
    """Build a curated root specification dict with clean allomorph definitions."""
    allomorphs: list[dict[str, Any]] = []
    seen_ids: set[str] = set()
    # Canonical allomorph
    canon_aid = root_id if "_" in root_id else canonical
    allomorphs.append(
        {
            "allomorph_id": canon_aid,
            "surface_form": canonical,
            "is_canonical": True,
            "note_zh": "",
        }
    )
    seen_ids.add(canon_aid)
    for var in variants:
        if isinstance(var, tuple):
            aid, sform, note = var
        else:
            aid, sform, note = var, var, ""
        if aid in seen_ids:
            continue
        seen_ids.add(aid)
        allomorphs.append(
            {
                "allomorph_id": aid,
                "surface_form": sform,
                "is_canonical": False,
                "note_zh": note,
            }
        )
    return {
        "root_id": root_id,
        "family_id": f"fam_{root_id}",
        "canonical_form": canonical,
        "origin": origin,
        "core_meaning_zh": core_zh,
        "all_meanings_zh": all_zh,
        "explanation_zh": expl_zh,
        "meaning_en": meaning_en,
        "etymology_note": etymology,
        "allomorphs": allomorphs,
        "source_keys": source_keys,
    }


def _af(
    affix_id: str,
    kind: str,
    canonical: str,
    surface_forms: list[str],
    origin: str,
    core_zh: str,
    all_zh: list[str],
    expl_zh: str,
    meaning_en: str,
    source_keys: tuple[str, ...] = (),
) -> dict[str, Any]:
    """Build a curated affix specification dict."""
    sforms = list(dict.fromkeys([canonical, *surface_forms]))
    return {
        "affix_id": affix_id,
        "kind": kind,
        "canonical_form": canonical,
        "surface_forms": sforms,
        "origin": origin,
        "core_meaning_zh": core_zh,
        "all_meanings_zh": all_zh,
        "explanation_zh": expl_zh,
        "meaning_en": meaning_en,
        "source_keys": source_keys,
    }


CURATED_ROOTS: list[dict[str, Any]] = [
    # --- Core Phase 6-1 showcase & ultra-high-frequency roots ---
    _r(
        "ject", "ject",
        [("jac", "jac", "拉丁原形變體，如 adjacent"), ("jet", "jet", "經法語演變的拼法變體，如 jet、jettison")],
        "Latin", "投、擲", ["投、擲", "拋出", "放置"],
        "源自拉丁文 iacere（投擲），常接方向前綴構成動作詞，如 reject（向後擲→拒絕）、project（向前投→計畫、投射）。",
        "throw, cast", "Latin iacere / iectus", ("jac-, -ject-", "jac-"),
    ),
    _r(
        "port", "port", [],
        "Latin", "搬運、攜帶", ["搬運、攜帶", "港口、通道"],
        "源自拉丁文 portare（搬運），本身也可獨立成字，衍生 import（運入→進口）、export（運出→出口）、transport（跨距搬運→運輸）。",
        "carry, bear, bring", "Latin portare", ("port-",),
    ),
    _r(
        "act", "act",
        [("ag", "ag", "拉丁不定詞詞幹變體，如 agent、agile"), ("ig", "ig", "加前綴後母音弱化變體，如 navigate、ambiguous")],
        "Latin", "做、行動、驅動", ["做、行動", "驅動、推動"],
        "源自拉丁文 agere / actus（做、推動），衍生 action（行動）、react（反作用）、agent（代理人）等高頻詞族。",
        "do, act, drive", "Latin agere / actus", ("ag-, -ig-, act-", "acti-"),
    ),
    _r(
        "press", "press",
        [("prem", "prem", "拉丁原形詞幹變體"), ("prim_press", "prim", "加前綴母音弱化變體，如 reprimand")],
        "Latin", "壓、擠壓", ["壓、擠壓", "印壓"],
        "源自拉丁文 premere / pressus（按壓），可獨立成字，衍生 express（壓出→表達）、impress（壓入→留下印象）、compress（壓在一起→壓縮）。",
        "press, squeeze", "Latin premere / pressus", ("prem-, -prim-, press-",),
    ),
    _r(
        "form", "form", [],
        "Latin", "形狀、構成", ["形狀、外型", "形成、構成"],
        "源自拉丁文 forma（形狀、模型），本身為自由字根，衍生 transform（轉變形態）、inform（注入形態→通知）、uniform（單一形狀→一致、制服）。",
        "shape, form", "Latin forma", ("form-",),
    ),
    _r(
        "auto", "auto", ["aut"],
        "Greek", "自己、自動", ["自己、自身", "自動"],
        "源自希臘文 autos（自己），常見於自主或自動相關詞彙，如 automatic（自動的）、autonomy（自治）、autograph（親筆簽名）。",
        "self, same", "Greek autós", ("aut-, auto-",),
    ),
    _r(
        "bio", "bio", [],
        "Greek", "生命、生物", ["生命", "生物"],
        "源自希臘文 bios（生命、生活方式），構成大量生命科學詞彙，如 biology（生物學）、biography（傳記）、antibiotic（抗生素）。",
        "life, living organism", "Greek bíos", ("bio-, bi-",),
    ),
    _r(
        "graph", "graph", ["gram"],
        "Greek", "寫、畫、記錄", ["寫、書寫", "繪畫、圖表", "記錄"],
        "源自希臘文 graphein（書寫、刻畫），常見於書寫與圖像詞彙，如 paragraph（段落）、autograph（簽名）、diagram（圖解）。",
        "write, draw, record", "Greek gráphein / grámma", ("graph-", "gramm-"),
    ),
    _r(
        "ped_foot", "ped",
        [("pod_foot", "pod", "希臘語源「腳」同源變體，如 tripod、podium")],
        "Latin", "腳、足", ["腳、足", "步行"],
        "源自拉丁文 pes / pedis（腳），與希臘語 pod- 同源，衍生 pedal（踏板）、pedestrian（行人）、expedite（使腳脫困→加速）。",
        "foot", "Latin pes, pedis / Greek poús, podós", ("ped-", "pod-"),
    ),
    _r(
        "ped_child", "ped",
        [("paed_child", "paed", "英式古典拼法變體，如 paediatric")],
        "Greek", "兒童、教育", ["兒童、孩童", "教導、啟蒙"],
        "源自希臘文 pais / paidos（兒童），與拉丁文「腳」同形異源，衍生 pediatric（小兒科的）、pedagogy（教學法）、encyclopedia（百科全書）。",
        "child, teach", "Greek paîs, paidós", ("paed-, ped-",),
    ),
    _r(
        "turn", "turn", [],
        "Latin", "轉、轉動", ["轉、轉動", "改變方向", "輪流"],
        "源自拉丁文 tornare（車床旋轉）經古法語進入英語，本身為自由字根，衍生 return（轉回→返回）、overturn（翻覆）、turnout（出席人數）。",
        "turn, revolve", "Latin tornare / Old French torner", (),
    ),
    _r(
        "write", "write", ["writ"],
        "English", "寫、書寫", ["寫、書寫", "撰寫"],
        "源自古英語 writan（刻劃、書寫），本身為自由字根，衍生 rewrite（重寫）、underwrite（承保）、writer（作家）。",
        "write, inscribe", "Old English wrītan", (),
    ),
    _r(
        "struct", "struct", ["stru"],
        "Latin", "建造、結構", ["建造、築起", "結構、組織"],
        "源自拉丁文 struere / structus（堆疊、建造），衍生 structure（結構）、construct（建造）、instruct（在內建構→指導）、destroy（拆毀）。",
        "build, arrange", "Latin struere / structus", ("struct-",),
    ),
    _r(
        "duct", "duct", ["duc", "duce"],
        "Latin", "引導、帶領", ["引導、帶領", "導入、傳導"],
        "源自拉丁文 ducere / ductus（帶領），衍生 conduct（共同帶領→引導、行為）、introduce（引進→介紹）、produce（向前帶出→生產）、educate（引出潛能→教育）。",
        "lead, bring, draw", "Latin ducere / ductus", ("duc-, duct-",),
    ),
    _r(
        "spect", "spect", ["spec", "spic"],
        "Latin", "看、觀察", ["看、注視", "觀察、檢查"],
        "源自拉丁文 specere / spectus（看），衍生 inspect（向內看→檢查）、respect（回頭再看→尊敬）、perspective（看穿→觀點）、suspicious（暗中窺視→懷疑的）。",
        "look, see, watch", "Latin specere / spectus", ("spec-, -spic-, spect-",),
    ),
    _r(
        "dict", "dict", ["dic"],
        "Latin", "說、宣告", ["說、講述", "宣告、命令"],
        "源自拉丁文 dicere / dictus（說），衍生 predict（預先說→預測）、contradict（反著說→反駁）、dictionary（詞典）、indicate（指出）。",
        "say, speak, declare", "Latin dicere / dictus", ("dic-, dict-",),
    ),
    _r(
        "script", "script", ["scrib"],
        "Latin", "寫、抄寫", ["寫、書寫", "登記、刻寫"],
        "源自拉丁文 scribere / scriptus（書寫），衍生 describe（寫下來→描述）、prescribe（預先寫下→開處方）、subscribe（在下方簽名→訂閱）、manuscript（手稿）。",
        "write", "Latin scribere / scriptus", ("scrib-, script-",),
    ),
    _r(
        "fer", "fer", [],
        "Latin", "攜帶、承受、帶來", ["攜帶、搬運", "承受", "帶來、產生"],
        "源自拉丁文 ferre（攜帶、承載），衍生 transfer（跨距移送→轉移）、refer（帶回→提及、參考）、prefer（放在前面→偏好）、offer（帶到面前→提供）。",
        "bear, carry, bring", "Latin ferre", ("fer-",),
    ),
    _r(
        "mit", "mit", ["miss", "mitt"],
        "Latin", "送出、派遣、放行", ["送出、發送", "派遣", "放行、容許"],
        "源自拉丁文 mittere / missus（送出、放開），衍生 transmit（跨距傳送→傳輸）、admit（放行進入→承認、准許）、submit（放到下方→提交）、mission（任務）。",
        "send, let go", "Latin mittere / missus", ("mit-, miss-",),
    ),
    _r(
        "pos", "pos", ["pon", "pose", "posit", "pound"],
        "Latin", "放置、擺放", ["放置、擺放", "定位、提出"],
        "源自拉丁文 ponere / positus（放置），衍生 compose（放在一起→組成、創作）、oppose（放在對面→反對）、propose（放到前面→提議）、position（位置）。",
        "put, place, set", "Latin ponere / positus", ("pon-, posit-", "posit"),
    ),
    _r(
        "cap", "cap", ["cept", "ceiv", "cip", "capt"],
        "Latin", "拿、抓取、容納", ["拿、取", "抓住、捕獲", "容納、接受"],
        "源自拉丁文 capere / captus（抓取），母音隨前綴演變為 cept / ceiv / cip，衍生 accept（接受）、receive（收到）、concept（概念）、capture（捕獲）、capable（有能力的）。",
        "take, seize, hold", "Latin capere / captus", ("cap-, -cip-, capt-, -cept-", "ceiv"),
    ),
    _r(
        "fac", "fac", ["fact", "fect", "fic", "fy"],
        "Latin", "做、製造", ["做、實行", "製造、造成"],
        "源自拉丁文 facere / factus（做、製造），是最具生產力的拉丁字根之一，衍生 factory（工廠）、effect（效果）、efficient（有效率的）、modify（修改）。",
        "make, do", "Latin facere / factus", ("fac-, fact-, -fect-, -fic- (FAC)",),
    ),
    _r(
        "tract", "tract", ["trah", "tra"],
        "Latin", "拉、拖、吸引", ["拉、拖動", "吸引、抽取"],
        "源自拉丁文 trahere / tractus（拉曳），衍生 attract（拉向自己→吸引）、extract（拉出→萃取）、contract（拉在一起→收縮、合約）、distract（拉開注意力→分心）。",
        "pull, draw, drag", "Latin trahere / tractus", ("trah-, tract-",),
    ),
    _r(
        "vert", "vert", ["vers"],
        "Latin", "轉、翻轉", ["轉、轉向", "翻轉、改變"],
        "源自拉丁文 vertere / versus（轉動），衍生 convert（完全轉向→轉換）、reverse（向後轉→反轉）、diverse（轉向各方→多樣的）、version（版本）。",
        "turn", "Latin vertere / versus", ("vers-, vert-",),
    ),
    _r(
        "vis", "vis", ["vid", "view"],
        "Latin", "看、視覺", ["看、看見", "視覺、外觀"],
        "源自拉丁文 videre / visus（看見），衍生 visible（可見的）、vision（視力、願景）、provide（預先看到→提供）、evidence（看得很清楚→證據）、review（回看→複習）。",
        "see, look", "Latin videre / visus", ("vid-, vis-", "vis"),
    ),
    _r(
        "aud", "aud", ["audit"],
        "Latin", "聽、聲音", ["聽、聆聽", "聽覺、聲音"],
        "源自拉丁文 audire（聽），衍生 audio（音訊）、audience（聽眾）、audible（聽得見的）、audit（聽取帳目→稽核）。",
        "hear, listen", "Latin audire", ("aud-",),
    ),
    _r(
        "cred", "cred", ["credit"],
        "Latin", "相信、信任", ["相信、信任", "信用、憑證"],
        "源自拉丁文 credere（相信、託付），衍生 credit（信用、學分）、credible（可信的）、incredible（難以置信的）、credential（憑證）。",
        "believe, trust", "Latin credere", ("cred-",),
    ),
    _r(
        "flect", "flect", ["flex"],
        "Latin", "彎曲、折返", ["彎曲、轉折", "反射、屈伸"],
        "源自拉丁文 flectere / flexus（彎曲），衍生 reflect（折回→反射、反思）、flexible（易彎曲的→有彈性的）、deflect（轉折偏離→偏轉）。",
        "bend", "Latin flectere / flexus", ("flect-, flex-",),
    ),
    _r(
        "grad", "grad", ["gress", "gred"],
        "Latin", "走、跨步、等級", ["走、跨步", "等級、階段"],
        "源自拉丁文 gradi / gressus（邁步、行走），衍生 progress（向前走→進步）、gradual（一步步的→漸進的）、aggressive（朝向邁進→具侵略性的）、grade（等級）。",
        "step, walk, go, degree", "Latin gradi / gressus", ("grad-, gred-, gress- (GRAD)",),
    ),
    _r(
        "log", "log", ["logy", "logu"],
        "Greek", "言語、理性、學科", ["言語、話語", "理性、邏輯", "學科、研究"],
        "源自希臘文 logos（話語、道理、學問），衍生 logic（邏輯）、dialogue（對話）、biology（生物學）、apology（辯解→道歉）。",
        "word, speech, reason, study", "Greek lógos", ("log-", "-logy"),
    ),
    _r(
        "man", "man", ["manu"],
        "Latin", "手、手工", ["手", "手工、操作"],
        "源自拉丁文 manus（手），衍生 manual（手工的、手冊）、manage（以手駕馭→管理）、manufacture（手工製造→製造）、manipulate（以手操控→操縱）。",
        "hand", "Latin manus", ("man-, manu-",),
    ),
    _r(
        "mob", "mob", ["mot", "mov"],
        "Latin", "移動、推動", ["移動、運動", "推動、激發"],
        "源自拉丁文 movere / motus（移動），衍生 mobile（可移動的）、motion（運動）、promote（向前推→促進、升遷）、emotion（內心湧動→情緒）、remove（移開）。",
        "move", "Latin movere / motus", ("mov-, mot-", "mob-"),
    ),
    _r(
        "nov", "nov", [],
        "Latin", "新的", ["新的", "創新、翻新"],
        "源自拉丁文 novus（新的），衍生 novel（新奇的、小說）、innovate（引入新事物→創新）、renovate（使重新變新→翻修）。",
        "new", "Latin novus", ("nov-",),
    ),
    _r(
        "path", "path", ["pathy"],
        "Greek", "感受、情感、病痛", ["感受、情緒", "痛苦、疾病"],
        "源自希臘文 pathos（感受、經歷、痛苦），衍生 empathy（同理心）、sympathy（同情）、apathy（無感→冷漠）、pathology（病理學）。",
        "feeling, suffering, disease", "Greek páthos", ("path-",),
    ),
    _r(
        "phon", "phon", ["phone", "phony"],
        "Greek", "聲音、語音", ["聲音", "語音、通話"],
        "源自希臘文 phone（聲音），衍生 telephone（遠距傳聲→電話）、microphone（微音器→麥克風）、symphony（共同發聲→交響樂）、phonetics（語音學）。",
        "sound, voice", "Greek phōnḗ", ("phon-",),
    ),
    _r(
        "rupt", "rupt", [],
        "Latin", "破裂、中斷", ["破裂、爆裂", "打斷、中斷"],
        "源自拉丁文 rumpere / ruptus（打破、撕裂），衍生 interrupt（從中打斷）、disrupt（打亂、中斷）、erupt（向外爆裂→噴發）、bankrupt（破產）。",
        "break, burst", "Latin rumpere / ruptus", ("rupt-",),
    ),
    _r(
        "sci", "sci", [],
        "Latin", "知道、認知", ["知道、知曉", "知識、意識"],
        "源自拉丁文 scire（知道），衍生 science（科學、知識）、conscious（共同知道→有意識的）、conscience（良心）。",
        "know", "Latin scire", ("sci-",),
    ),
    _r(
        "sens", "sens", ["sent"],
        "Latin", "感覺、知覺、想法", ["感覺、感官", "知覺、情緒", "意見、方向"],
        "源自拉丁文 sentire / sensus（感受、思考），衍生 sense（感覺、意義）、sensitive（敏感的）、consent（同感→同意）、sentiment（情感）。",
        "feel, sense, perceive", "Latin sentire / sensus", ("sent-, sens-",),
    ),
    _r(
        "serv", "serv", [],
        "Latin", "服務、保存、留意", ["服務、效力", "保存、維護", "觀察、遵守"],
        "源自拉丁文 servare（保護、留意）與 servire（服務），衍生 preserve（預先保存→維護）、reserve（保留）、observe（留意→觀察）、service（服務）。",
        "save, keep, serve, watch", "Latin servare / servire", ("serv-",),
    ),
    _r(
        "sign", "sign", [],
        "Latin", "記號、標記、簽署", ["記號、符號", "標誌、意義", "簽名、指定"],
        "源自拉丁文 signum（標記、印記），本身為自由字根，衍生 signal（訊號）、design（標出藍圖→設計）、assign（指派）、significant（具意義的→重要的）。",
        "mark, sign, seal", "Latin signum", ("sign-",),
    ),
    _r(
        "sist", "sist", ["sta", "stat", "st", "stit"],
        "Latin", "站立、建立、持續", ["站立、停留", "建立、設立", "狀態、穩定"],
        "源自拉丁文 stare / sistere / statuere（站立、使站穩），衍生 insist（堅定站立→堅持）、resist（反抗）、exist（站出來→存在）、stable（穩定的）、status（狀態）、institute（建立、機構）。",
        "stand, set up, stay", "Latin stare / sistere / statuere", ("-sist", "statu-, -stitu-", "st-, sta-"),
    ),
    _r(
        "solv", "solv", ["solut", "solu"],
        "Latin", "解開、溶解、解決", ["解開、鬆開", "溶解", "解決、決定"],
        "源自拉丁文 solvere / solutus（解開、釋放），衍生 solve（解決）、solution（解答、溶液）、resolve（再次解開→決心、解決）、dissolve（溶解）。",
        "loosen, untie, dissolve", "Latin solvere / solutus", ("solv-, solut-",),
    ),
    _r(
        "spir", "spir", ["spire"],
        "Latin", "呼吸、氣息、精神", ["呼吸", "氣息、靈感", "精神、志向"],
        "源自拉丁文 spirare（呼吸），衍生 inspire（吹入氣息→啟發）、expire（呼出最後一口氣→到期）、respire（呼吸）、aspire（渴望）、spirit（精神）。",
        "breathe", "Latin spirare", ("spir-",),
    ),
    _r(
        "tact", "tact", ["tang", "tag", "tig"],
        "Latin", "觸碰、接觸", ["觸碰、接觸", "感觸"],
        "源自拉丁文 tangere / tactus（碰觸），衍生 contact（共同接觸→聯繫）、tangible（可觸摸的→具體的）、intact（未受碰觸→完整無缺的）、contagious（接觸傳染的）。",
        "touch", "Latin tangere / tactus", ("tact", "tang-, -ting-, tact-, tag-"),
    ),
    _r(
        "tain", "tain", ["ten", "tin", ("tent_hold", "tent", "拉丁過去分詞變體，如 content、retention")],
        "Latin", "握住、保持、容納", ["握住、持有", "保持、維持", "容納、包含"],
        "源自拉丁文 tenere（握持），進入英語常寫作 tain / ten / tin，衍生 contain（容納）、maintain（以手維持→維護）、obtain（取得）、retain（保留）、continue（持續）。",
        "hold, keep", "Latin tenere", ("tain", "ten-, -tin-, tent-"),
    ),
    _r(
        "tend", "tend", ["tens", "tent"],
        "Latin", "伸展、拉緊、趨向", ["伸展、延伸", "拉緊、張力", "趨向、專注"],
        "源自拉丁文 tendere / tensus（伸展、拉緊），衍生 extend（向外伸展→延伸）、attend（伸向→出席、專注）、intend（內心趨向→打算）、tension（張力）、attention（注意力）。",
        "stretch, extend, strain", "Latin tendere / tensus", ("tend-, tens-, tent-",),
    ),
    _r(
        "terr", "terr", ["ter"],
        "Latin", "土地、陸地、地球", ["土地、領土", "陸地、地面"],
        "源自拉丁文 terra（土地、大地），衍生 territory（領土）、terrain（地形）、terrestrial（陸地的）、Mediterranean（地中海）。",
        "earth, land, ground", "Latin terra", ("terr-",),
    ),
    _r(
        "test", "test", [],
        "Latin", "見證、證明、測驗", ["見證、證人", "證明、檢驗"],
        "源自拉丁文 testis（證人）與 testum（試金坩堝），本身為自由字根，衍生 testify（作證）、contest（共同作證較量→競賽、爭辯）、protest（公開表態→抗議）。",
        "witness, test, prove", "Latin testis", ("test-",),
    ),
    _r(
        "therm", "therm", ["thermo"],
        "Greek", "熱、溫度", ["熱、熱能", "溫度"],
        "源自希臘文 thermos（熱的），衍生 thermal（熱的）、thermometer（溫度計）、thermostat（恆溫器）。",
        "heat, warm", "Greek thermós", ("therm-",),
    ),
    _r(
        "vac", "vac", ["vacu"],
        "Latin", "空的、空閒", ["空的、空缺", "騰空、空閒"],
        "源自拉丁文 vacare / vacuus（空的），衍生 vacant（空缺的）、vacation（空閒時期→假期）、vacuum（真空）、evacuate（清空撤離）。",
        "empty, free", "Latin vacare / vacuus", ("vac-",),
    ),
    _r(
        "val", "val", ["vail"],
        "Latin", "強壯、價值、有效", ["強壯、強大", "價值、效力"],
        "源自拉丁文 valere（強壯、有價值），衍生 value（價值）、valid（有效的）、evaluate（評估）、prevail（佔上風→盛行）、available（可得的）。",
        "be strong, be worth", "Latin valere", ("val-",),
    ),
    _r(
        "ven", "ven", ["vent"],
        "Latin", "來、到達", ["來、來到", "出現、發生"],
        "源自拉丁文 venire / ventus（來），衍生 event（走出來→事件）、invent（走進去發現→發明）、prevent（先一步來到→阻止）、convenient（聚到一起→方便的）、convention（大會、慣例）。",
        "come", "Latin venire / ventus", ("ven-, vent-",),
    ),
    _r(
        "viv", "viv", ["vit", "vi"],
        "Latin", "活、生命", ["活著、生存", "生命、活力"],
        "源自拉丁文 vivere（活著）與 vita（生命），衍生 survive（活下來→倖存）、vivid（生動的）、revive（復活）、vital（攸關生命的→至關重要的）、vitamin（維生素）。",
        "live, life", "Latin vivere / vita", ("viv-", "vit-"),
    ),
    _r(
        "voc", "voc", ["vok", "voke"],
        "Latin", "呼喊、聲音、召喚", ["呼喊、召喚", "聲音、發言"],
        "源自拉丁文 vocare（呼喊）與 vox（聲音），衍生 vocal（聲音的）、vocabulary（字彙）、advocate（呼喊支持→提倡）、provoke（向前激出→挑釁）、invoke（呼求→呼叫、援引）。",
        "call, voice", "Latin vocare / vox", ("voc-",),
    ),
    _r(
        "volv", "volv", ["volut", "volu"],
        "Latin", "滾動、旋轉、捲動", ["滾動、轉動", "展開、演變"],
        "源自拉丁文 volvere / volutus（滾動、捲繞），衍生 involve（捲入→涉及）、evolve（向外展開→演化）、revolve（反覆轉動→旋轉）、revolution（革命）、volume（書卷、體積）。",
        "roll, turn, wind", "Latin volvere / volutus", ("volv-, volut-",),
    ),
    _r(
        "pel", "pel", ["puls"],
        "Latin", "推、驅動、擊打", ["推、驅動", "擊打、脈動"],
        "源自拉丁文 pellere / pulsus（推動、驅趕），衍生 compel（一起推動→強迫）、expel（推出→驅逐）、propel（向前推進）、impulse（衝動）、pulse（脈搏）。",
        "drive, push, strike", "Latin pellere / pulsus", ("pell-, puls-", "pel-", "pul"),
    ),
    _r(
        "pend", "pend", ["pens"],
        "Latin", "懸掛、衡量、支付", ["懸掛", "稱重、衡量", "花費、支付"],
        "源自拉丁文 pendere（懸掛、稱重付錢），衍生 depend（掛在下面→依賴）、suspend（掛起→暫停）、independent（獨立的）、spend（花費）、compensate（補償）、expensive（昂貴的）。",
        "hang, weigh, pay", "Latin pendere / pensus", ("pend-, pens-",),
    ),
    _r(
        "plic", "plic", ["plex", "ply", "ple"],
        "Latin", "折疊、編織、重疊", ["折疊、重疊", "纏繞、複雜"],
        "源自拉丁文 plicare（折疊）與 plectere（編織），衍生 complicate（折疊在一起→使複雜）、imply（折入其中→暗示）、apply（貼合→應用、申請）、complex（複雜的）、multiple（多倍的）。",
        "fold, weave, layer", "Latin plicare / plectere", ("plic-", "plect-, plex-"),
    ),
    _r(
        "cur", "cur", ["curs", "cour", "curr"],
        "Latin", "跑、流動、進行", ["跑、奔馳", "流動、進行"],
        "源自拉丁文 currere / cursus（跑、流動），衍生 current（流動的、當前的）、occur（跑過來遇見→發生）、recur（再次出現）、course（路線、課程）、excursion（遠足）。",
        "run, flow, course", "Latin currere / cursus", ("curr-, curs-",),
    ),
    _r(
        "ced", "ced", ["ceed", "cess"],
        "Latin", "走、移動、讓步", ["走、前進", "讓步、退出"],
        "源自拉丁文 cedere / cessus（行走、退讓），衍生 proceed（向前走→繼續進行）、succeed（緊跟在後→成功、接替）、exceed（超出）、access（走近→存取）、process（過程）、concede（讓步）。",
        "go, move, yield", "Latin cedere / cessus", ("ced-, cess-", "cess"),
    ),
    _r(
        "claud", "claud", ["clus", "clos", "clud"],
        "Latin", "關閉、封閉", ["關閉、關上", "排除、包含"],
        "源自拉丁文 claudere / clausus（關閉），衍生 include（關在裡面→包含）、exclude（關在外面→排除）、conclude（完全關上→總結）、close（關閉）、exclusive（獨家的）。",
        "close, shut", "Latin claudere / clausus", ("claud-, -clud-, claus-, -clus-",),
    ),
    _r(
        "flu", "flu", ["flux", "fluct"],
        "Latin", "流動、湧流", ["流動", "流暢、變化"],
        "源自拉丁文 fluere / fluxus（流動），衍生 fluent（流利的）、influence（流入→影響）、fluid（流體）、flux（流動變動）、fluctuate（波動）。",
        "flow", "Latin fluere / fluxus", ("flu-, flux-",),
    ),
    _r(
        "gen", "gen", ["gener", "gn"],
        "Latin / Greek", "出生、產生、種類", ["出生、起源", "產生、繁衍", "種類、族類"],
        "源自希臘文 genos 與拉丁文 genus（出生、種族），衍生 generate（產生）、gene（基因）、general（普遍的）、origin（起源）、engine（巧思產物→引擎）。",
        "birth, produce, race, kind", "Greek génos / Latin genus", ("gen-", "gener-"),
    ),
    _r(
        "geo", "geo", [],
        "Greek", "地球、土地", ["地球", "土地、地理"],
        "源自希臘文 ge（大地、地球），衍生 geography（地理學）、geology（地質學）、geometry（土地測量→幾何學）。",
        "earth, ground", "Greek gē", ("geo-",),
    ),
    _r(
        "hydr", "hydr", ["hydro"],
        "Greek", "水、液體", ["水", "液壓、氫"],
        "源自希臘文 hydor（水），衍生 hydrate（補水）、dehydrate（脫水）、hydraulic（水力的）、hydrogen（氫）。",
        "water", "Greek hýdōr", ("hydr-",),
    ),
    _r(
        "meter", "meter", ["metr"],
        "Greek", "測量、尺度", ["測量、計量", "儀表、公尺"],
        "源自希臘文 metron（尺度、測量），衍生 thermometer（溫度計）、geometry（幾何學）、symmetry（對稱）、metric（公制的、指標）。",
        "measure", "Greek métron", ("metr-",),
    ),
    _r(
        "micro", "micro", [],
        "Greek", "微小的、百萬分之一", ["微小、細微", "百萬分之一"],
        "源自希臘文 mikros（小的），衍生 microscope（顯微鏡）、microphone（麥克風）、microchip（微晶片）。",
        "small, tiny", "Greek mikrós", ("micro-",),
    ),
    _r(
        "macro", "macro", [],
        "Greek", "巨大的、宏觀的", ["巨大、長大", "宏觀、總體"],
        "源自希臘文 makros（長、大），與 micro 相對，衍生 macroeconomics（總體經濟學）、macroscopic（肉眼可見的、宏觀的）。",
        "large, long, great", "Greek makrós", ("macro-",),
    ),
    _r(
        "tele", "tele", [],
        "Greek", "遠方的、遠距", ["遠方、遙遠", "遠距傳輸"],
        "源自希臘文 tele（遠處），衍生 telephone（電話）、television（電視）、telescope（望遠鏡）、telecommute（遠距工作）。",
        "far, distant", "Greek tēle", ("tele-distance",),
    ),
    _r(
        "chron", "chron", ["chrono"],
        "Greek", "時間、時期", ["時間", "長期、順序"],
        "源自希臘文 chronos（時間），衍生 chronic（長期的、慢性的）、chronology（年代學）、synchronize（同步）。",
        "time", "Greek chrónos", ("chron-",),
    ),
    _r(
        "dem", "dem", ["demo"],
        "Greek", "人民、大眾", ["人民、民眾", "人口、社群"],
        "源自希臘文 demos（民眾），衍生 democracy（民主）、demographic（人口統計的）、epidemic（流行病）、pandemic（大流行）。",
        "people, population", "Greek dēmos", ("dem-",),
    ),
    _r(
        "arch", "arch", ["archi"],
        "Greek", "統治、首領、主要", ["統治、支配", "首領、最高", "起源"],
        "源自希臘文 arkhein（統治、開始），衍生 monarch（君主）、anarchy（無政府狀態）、hierarchy（階級制度）、architect（總建築師→建築師）。",
        "rule, chief, leader, first", "Greek árkhein / arkhḗ", ("arch-, arche-, archi-",),
    ),
    _r(
        "cracy", "cracy", ["crat"],
        "Greek", "統治、政體、權力", ["統治、制度", "掌權者"],
        "源自希臘文 kratos（力量、統治），-cracy 表政體制度、-crat 表支持者或掌權者，如 democracy（民主）、bureaucracy（官僚體制）、autocrat（獨裁者）。",
        "rule, power, government", "Greek krátos", ("-cracy, -crat",),
    ),
    _r(
        "phil", "phil", ["phile", "philo"],
        "Greek", "喜愛、親近、愛好者", ["喜愛、熱愛", "愛好者"],
        "源自希臘文 philos（喜愛的、朋友），涵蓋前綴 phil(o)- 與後綴 -phile，如 philosophy（愛智→哲學）、philanthropy（博愛、慈善）、bibliophile（愛書人）。",
        "love, fondness, lover of", "Greek phílos", ("phil-", "-phile"),
    ),
    _r(
        "phob", "phob", ["phobia", "phobe"],
        "Greek", "恐懼、排斥", ["恐懼、害怕", "厭惡、排斥"],
        "源自希臘文 phobos（恐懼），衍生 phobia（恐懼症）、claustrophobia（幽閉恐懼症）、xenophobia（排外心理）。",
        "fear, dread, aversion", "Greek phóbos", ("-phobia", "-phobe"),
    ),
    _r(
        "poly", "poly", [],
        "Greek", "多、眾多", ["多、眾多", "多元"],
        "源自希臘文 polys（多的），衍生 polygon（多邊形）、polymer（聚合物）、polyglot（通曉多語者）、monopoly（獨佔）。",
        "many, much", "Greek polýs", ("poly-",),
    ),
    _r(
        "mono", "mono", ["mon"],
        "Greek", "單一、獨自", ["單一、唯一", "獨自"],
        "源自希臘文 monos（單獨、唯一），衍生 monologue（獨白）、monopoly（壟斷）、monotonous（單調的）。",
        "one, single, alone", "Greek mónos", ("mono-",),
    ),
    _r(
        "uni", "uni", ["un_one"],
        "Latin", "單一、統一", ["單一、一", "統一、一致"],
        "源自拉丁文 unus（一），衍生 unit（單位）、unite（聯合）、unique（獨一無二的）、uniform（一致的）、universe（宇宙）。",
        "one, single", "Latin unus", ("uni-",),
    ),
    _r(
        "bi", "bi", ["bin", "bis"],
        "Latin", "二、雙倍", ["二、雙", "兩次、兩者"],
        "源自拉丁文 bi- / bis（兩次、雙重），衍生 bicycle（雙輪車→腳踏車）、bilingual（雙語的）、binary（二進位的）、combine（兩者結合→合併）。",
        "two, twice, double", "Latin bis / bi-", ("bi-, bin-, bis-",),
    ),
    _r(
        "tri", "tri", [],
        "Latin / Greek", "三、三重", ["三", "三重、三分"],
        "源自拉丁文與希臘文 tri-（三），衍生 triangle（三角形）、triple（三倍的）、trilogy（三部曲）、tripod（三腳架）。",
        "three", "Latin / Greek tri-", ("tri-",),
    ),
    _r(
        "multi", "multi", ["mult"],
        "Latin", "多、多倍", ["多、眾多", "多元、倍增"],
        "源自拉丁文 multus（多的），衍生 multiple（多重的）、multiply（相乘、倍增）、multicultural（多元文化的）、multimedia（多媒體）。",
        "many, much", "Latin multus", ("multi-",),
    ),
    _r(
        "omni", "omni", [],
        "Latin", "全部、無所不", ["全部、一切", "全面、無所不在"],
        "源自拉丁文 omnis（全部、所有），衍生 omnipotent（全能的）、omnipresent（無所不在的）、omnivore（雜食動物）。",
        "all, every", "Latin omnis", ("omni-",),
    ),
    _r(
        "bene", "bene", ["bon"],
        "Latin", "好、善、有益", ["好、良好", "善意、利益"],
        "源自拉丁文 bene（好地）與 bonus（好的），衍生 benefit（利益、好處）、benevolent（仁慈的）、bonus（獎金）。",
        "well, good", "Latin bene / bonus", ("bene-", "bon-"),
    ),
    _r(
        "mal", "mal", ["male"],
        "Latin", "壞、惡、不良", ["壞、不良", "惡意、失常"],
        "源自拉丁文 malus（壞的），與 bene 相對，衍生 malfunction（故障）、malicious（惡意的）、malnutrition（營養不良）、dismal（陰鬱的）。",
        "bad, ill, evil", "Latin malus", ("mal-",),
    ),
    _r(
        "equ", "equ", ["equi"],
        "Latin", "相等、平等、平衡", ["相等、平等", "平靜、均衡"],
        "源自拉丁文 aequus（平坦的、相等的），衍生 equal（相等的）、equation（方程式）、equivalent（等價的）、adequate（足夠的）、equilibrium（平衡）。",
        "equal, even, fair", "Latin aequus", ("equ-, -iqu-",),
    ),
    _r(
        "magn", "magn", ["maj", "max"],
        "Latin", "大、偉大、重要", ["大、巨大", "偉大、重要"],
        "源自拉丁文 magnus（大）、maior（較大）、maximus（最大），衍生 magnify（放大）、magnificent（壯麗的）、major（主要的）、maximum（最大值）。",
        "great, large", "Latin magnus / maior / maximus", ("magn-", "maj-", "maxim-"),
    ),
    _r(
        "min", "min", ["mini"],
        "Latin", "小、少、降低", ["小、微小", "減少、次要"],
        "源自拉丁文 minor / minimus（較小、最小），衍生 minor（次要的）、minimum（最小值）、diminish（減少）、miniature（微型的）。",
        "small, less", "Latin minor / minimus", ("min-",),
    ),
    _r(
        "mort", "mort", ["mor"],
        "Latin", "死、死亡", ["死亡", "必死的、致命的"],
        "源自拉丁文 mors / mortis（死亡），衍生 mortal（凡人、致命的）、immortal（不朽的）、mortality（死亡率）、mortgage（抵押貸款）。",
        "death", "Latin mors, mortis", ("mort-",),
    ),
    _r(
        "nat", "nat", ["nasc", "nai"],
        "Latin", "出生、天生的", ["出生、誕生", "天性、民族"],
        "源自拉丁文 nasci / natus（出生），衍生 native（本土的、天生的）、nature（本性、自然）、nation（民族、國家）、innate（與生俱來的）、renaissance（文藝復興）。",
        "be born, birth", "Latin nasci / natus", ("nasc-, nat-",),
    ),
    _r(
        "nom", "nom", ["nomin", "nym", "onym"],
        "Latin / Greek", "名字、名稱", ["名字、名稱", "提名、稱呼"],
        "源自拉丁文 nomen 與希臘文 onoma（名字），衍生 nominate（提名）、nominal（名義上的）、synonym（同義詞）、anonymous（匿名的）。",
        "name", "Latin nomen / Greek ónoma", ("nomin-", "onym-"),
    ),
    _r(
        "opt", "opt", [],
        "Latin", "選擇、願望", ["選擇", "挑選、期望"],
        "源自拉丁文 optare（選擇、希望），衍生 option（選項）、adopt（選取採用→採用、收養）、optimal（最佳的）、optimism（樂觀主義）。",
        "choose, wish", "Latin optare", ("opt-",),
    ),
    _r(
        "ord", "ord", ["ordin"],
        "Latin", "順序、排列、規範", ["順序、次序", "排列、命令"],
        "源自拉丁文 ordo / ordinis（行列、秩序），衍生 order（順序、命令）、ordinary（平常的）、coordinate（協調）、subordinate（下屬的）。",
        "order, row, rank", "Latin ordo, ordinis", ("ordin-",),
    ),
    _r(
        "part", "part", ["port_part"],
        "Latin", "部分、分開、分享", ["部分、零件", "分開、分配"],
        "源自拉丁文 pars / partis（部分），本身為自由字根，衍生 partial（部分的）、partner（夥伴）、depart（分開離開→出發）、participate（參與）、portion（一份）。",
        "part, share, divide", "Latin pars, partis", ("part-", "portion-"),
    ),
    _r(
        "pass", "pass", ["pati"],
        "Latin", "承受、感受、忍耐", ["承受、經歷", "感受、情感", "忍耐、容許"],
        "源自拉丁文 pati / passus（承受、忍受），衍生 patient（有耐心的、病人）、passion（強烈情感→熱情）、passive（被動的）、compassion（同情）。",
        "suffer, feel, endure", "Latin pati / passus", ("pati-, pass-", "pass"),
    ),
    _r(
        "patr", "patr", ["pater"],
        "Latin / Greek", "父親、祖國", ["父親", "父系、祖國"],
        "源自拉丁文與希臘文 pater（父親），衍生 paternal（父親的）、patriot（愛國者）、patron（贊助人）、pattern（模範→模式）。",
        "father", "Latin / Greek pater", ("patr-",),
    ),
    _r(
        "matr", "matr", ["mater"],
        "Latin / Greek", "母親、根源", ["母親", "母體、起源"],
        "源自拉丁文與希臘文 mater（母親），衍生 maternal（母親的）、maternity（母性、產科）、matrix（母體、矩陣）、material（物質、材料）。",
        "mother", "Latin / Greek mater", ("matr-", "mater-"),
    ),
    _r(
        "photo", "photo", ["phot"],
        "Greek", "光、光線", ["光、光線", "攝影"],
        "源自希臘文 phos / photos（光），衍生 photograph（以光繪圖→照片）、photosynthesis（光合作用）、photon（光子）。",
        "light", "Greek phōs, phōtós", ("phos-, phot-",),
    ),
    _r(
        "poli", "poli", ["pol", "polis"],
        "Greek", "城市、公民、政治", ["城市、城邦", "公民、政治"],
        "源自希臘文 polis（城邦、城市），衍生 politics（政治）、policy（政策）、police（警察）、metropolis（大都會）、cosmopolitan（世界性的）。",
        "city, state, citizen", "Greek pólis", ("polis",),
    ),
    _r(
        "pop", "pop", ["popul"],
        "Latin", "人民、大眾", ["人民、群眾", "流行、普及"],
        "源自拉丁文 populus（人民），衍生 popular（受歡迎的、大眾的）、population（人口）、public（公眾的）。",
        "people", "Latin populus", ("popul-",),
    ),
    _r(
        "pot", "pot", ["poss", "potent"],
        "Latin", "力量、能力、可能", ["力量、權力", "能夠、可能"],
        "源自拉丁文 potens / posse（有能力的），衍生 power（力量）、potential（潛在的）、potent（強效的）、possible（可能的）、omnipotent（全能的）。",
        "power, able, capable", "Latin potens / posse", ("pot-", "poss-"),
    ),
    _r(
        "prim", "prim", ["prime", "prin"],
        "Latin", "第一、首要、原始", ["第一、首要", "最初、原始"],
        "源自拉丁文 primus（第一），衍生 primary（主要的、初級的）、primitive（原始的）、prime（首要的、質數）、principle（原則）、principal（主要的、校長）。",
        "first, foremost", "Latin primus", ("prim-", "-prin-"),
    ),
    _r(
        "priv", "priv", [],
        "Latin", "私人的、單獨、剝奪", ["私人的、個別的", "剝奪、免除"],
        "源自拉丁文 privus（個別的、私有的），衍生 private（私人的）、privacy（隱私）、privilege（特權）、deprive（剝奪）。",
        "separate, private, deprive", "Latin privus", ("priv-",),
    ),
    _r(
        "prob", "prob", ["prov"],
        "Latin", "測試、證明、正直", ["測試、檢驗", "證明", "正直、認可"],
        "源自拉丁文 probare（檢驗、認可），衍生 probable（很可能的）、probe（探查）、prove（證明）、approve（贊成、核准）、improve（改善）。",
        "try, test, prove, good", "Latin probare", ("prob-",),
    ),
    _r(
        "psych", "psych", ["psycho"],
        "Greek", "心靈、精神、心理", ["心靈、靈魂", "精神、心理"],
        "源自希臘文 psykhe（氣息、靈魂、心智），衍生 psychology（心理學）、psychiatry（精神醫學）、psychic（心靈的）。",
        "mind, soul, spirit", "Greek psykhḗ", ("psych-",),
    ),
    _r(
        "put", "put", ["putat"],
        "Latin", "計算、思考、估計", ["計算、估算", "思考、認為"],
        "源自拉丁文 putare（修剪、計算、思考），衍生 compute（共同計算→電腦運算）、dispute（各持想法→爭論）、reputation（名聲）、deputy（副手、代表）。",
        "think, reckon, prune", "Latin putare", ("put-",),
    ),
    _r(
        "quer", "quer", ["quir", "ques", "quis"],
        "Latin", "尋求、詢問、要求", ["尋求、探索", "詢問、請求"],
        "源自拉丁文 quaerere / quaesitus（尋找、詢問），衍生 query（查詢）、question（問題）、require（要求）、acquire（取得）、inquire（詢問）、exquisite（精挑細選→精緻的）。",
        "seek, ask, inquire", "Latin quaerere / quaesitus", ("quaer-, -quir-, quaesit-, -quisit-",),
    ),
    _r(
        "rad", "rad", ["radic", "radi"],
        "Latin", "根、根源；光線、半徑", ["根、根本", "光線、放射"],
        "源自拉丁文 radix（根）與 radius（輪輻、光線），衍生 radical（根本的、激進的）、eradicate（連根拔除）、radiate（輻射）、radius（半徑）、radio（無線電）。",
        "root; ray, spoke", "Latin radix / radius", ("radic-", "radi-"),
    ),
    _r(
        "reg", "reg", ["rect", "rig", "rex"],
        "Latin", "引導、統治、筆直、正確", ["引導、統治", "筆直、端正", "規範、正確"],
        "源自拉丁文 regere / rectus（引導、拉直），衍生 regular（規律的）、regulate（規範）、region（地區）、direct（引導、直接的）、correct（改正）、erect（豎立）。",
        "rule, guide, straight, right", "Latin regere / rectus", ("rect-, reg-, -rig-", "reg-, rex-"),
    ),
    _r(
        "rog", "rog", [],
        "Latin", "詢問、請求、要求", ["詢問", "請求、主張"],
        "源自拉丁文 rogare（詢問、提請），衍生 interrogate（盤問）、arrogant（自以為有權要求→傲慢的）、prerogative（特權）、surrogate（代理的）。",
        "ask, demand", "Latin rogare", ("rog-",),
    ),
    _r(
        "sacr", "sacr", ["sanct", "secr"],
        "Latin", "神聖的、奉獻", ["神聖的", "奉獻、祝聖"],
        "源自拉丁文 sacer / sanctus（神聖的），衍生 sacred（神聖的）、sacrifice（獻祭、犧牲）、sanctuary（聖殿、庇護所）、sanction（核准、制裁）、consecrate（奉獻）。",
        "sacred, holy", "Latin sacer / sanctus", ("sacr-, -secr-", "sanct-"),
    ),
    _r(
        "sal", "sal", ["salv", "salut"],
        "Latin", "安全、健康、拯救；鹽", ["安全、健康", "拯救", "鹽、薪資"],
        "源自拉丁文 salus / salvus（健康安全）與 sal（鹽），衍生 safe / save（安全、拯救）、salvation（救贖）、salute（致敬）、salary（買鹽錢→薪水）、salad（沙拉）。",
        "health, save, safe; salt", "Latin salvus / salus / sal", ("salv-", "sal-"),
    ),
    _r(
        "sat", "sat", ["satis"],
        "Latin", "足夠、滿足", ["足夠、充分", "滿足、飽和"],
        "源自拉丁文 satis（足夠的），衍生 satisfy（使滿足）、satisfactory（令人滿意的）、saturate（使飽和）、asset（足夠清償→資產）。",
        "enough, sufficient", "Latin satis", ("sat-",),
    ),
    _r(
        "sec", "sec", ["sect", "seg"],
        "Latin", "切、割、分割", ["切、割", "區段、部門"],
        "源自拉丁文 secare / sectus（切割），衍生 section（部分、章節）、sector（部門）、segment（片段）、intersect（相交）、insect（昆蟲）。",
        "cut, divide", "Latin secare / sectus", ("sec-, sect-, seg-",),
    ),
    _r(
        "sed", "sed", ["sid", "sess"],
        "Latin", "坐、安頓、停留", ["坐、坐落", "安頓、駐留"],
        "源自拉丁文 sedere / sessus（坐），衍生 session（會議、時段）、preside（坐在前面→主持）、president（總統、總裁）、reside（居住）、sediment（沉積物）、assess（坐在旁邊估價→評估）。",
        "sit, settle", "Latin sedere / sessus", ("sed-, -sid-, sess-",),
    ),
    _r(
        "sem", "sem", ["sema", "semin"],
        "Greek / Latin", "記號、意義；種子", ["記號、語意", "種子、散播"],
        "源自希臘文 sema（記號）與拉丁文 semen（種子），衍生 semantic（語意的）、seminar（研討會）、disseminate（散播）。",
        "sign, meaning; seed", "Greek sēma / Latin semen", ("sema-", "semin-"),
    ),
    _r(
        "seq", "seq", ["secut", "sue"],
        "Latin", "跟隨、接續", ["跟隨", "接續、結果"],
        "源自拉丁文 sequi / secutus（跟隨），衍生 sequence（順序）、consequence（隨之而來的結果）、subsequent（隨後的）、execute（徹底跟進→執行）、pursue（追尋）。",
        "follow", "Latin sequi / secutus", ("sequ-, secut-", "secut"),
    ),
    _r(
        "simil", "simil", ["simul", "sembl"],
        "Latin", "相似、相同、同時", ["相似、類似", "模擬", "同時、集合"],
        "源自拉丁文 similis（相似的）與 simul（同時），衍生 similar（相似的）、simulate（模擬）、simultaneous（同時的）、assimilate（同化）、resemble（像）、assemble（聚集）。",
        "like, similar, together", "Latin similis / simul", ("simil-", "simul-"),
    ),
    _r(
        "soci", "soci", [],
        "Latin", "夥伴、結盟、社會", ["夥伴、同伴", "結合、社會"],
        "源自拉丁文 socius（夥伴、同盟），衍生 social（社會的、社交的）、society（社會）、associate（聯繫、同事）、sociology（社會學）。",
        "companion, ally, society", "Latin socius", ("soci-",),
    ),
    _r(
        "sol", "sol", [],
        "Latin", "單獨的、唯一的", ["單獨、孤單", "唯一、獨立"],
        "源自拉丁文 solus（獨自的），衍生 solo（獨奏、單獨）、sole（唯一的）、solitary（獨居的）、isolate（孤立、隔離）、desolate（荒涼的）。",
        "alone, only, single", "Latin solus", ("sol-",),
    ),
    _r(
        "somn", "somn", [],
        "Latin", "睡眠", ["睡眠、入睡"],
        "源自拉丁文 somnus（睡眠），衍生 insomnia（失眠）、somnolent（昏昏欲睡的）、somnambulist（夢遊者）。",
        "sleep", "Latin somnus", ("somn-",),
    ),
    _r(
        "son", "son", [],
        "Latin", "聲音、回響", ["聲音、音響", "共鳴、回響"],
        "源自拉丁文 sonus（聲音），衍生 sonic（聲音的）、resonate（共鳴）、consonant（和諧的、子音）、unison（齊聲、一致）。",
        "sound", "Latin sonus", ("son-",),
    ),
    _r(
        "soph", "soph", [],
        "Greek", "智慧、哲理", ["智慧、聰明", "學問"],
        "源自希臘文 sophos（有智慧的），衍生 philosophy（哲學）、sophisticated（老練精密的）、sophomore（大學二年級生）。",
        "wise, wisdom", "Greek sophós", ("soph-",),
    ),
    _r(
        "sort", "sort", [],
        "Latin", "種類、抽籤、分選", ["種類、類別", "分選、命運"],
        "源自拉丁文 sors / sortis（籤、命運、類別），本身為自由字根，衍生 assort（分類搭配）、consort（伴侶）、resort（訴諸、度假勝地）。",
        "lot, kind, class", "Latin sors, sortis", ("sort-",),
    ),
    _r(
        "sum", "sum", ["sumpt"],
        "Latin", "拿取、花費、總和", ["拿取、承擔", "消耗、花費", "總計、最高"],
        "源自拉丁文 sumere / sumptus（取用）與 summa（總數），衍生 assume（承擔、假設）、consume（消耗）、resume（重新拾起→恢復）、summary（摘要）、summit（頂峰）。",
        "take, spend; highest, total", "Latin sumere / summa", ("sumpt-", "summ-"),
    ),
    _r(
        "surg", "surg", ["surrect"],
        "Latin", "升起、湧起", ["升起、站起", "湧起、復甦"],
        "源自拉丁文 surgere / surrectus（升起），衍生 surge（激增、湧起）、insurgent（起義者）、resurrection（復活）、source（湧出處→來源）。",
        "rise, spring up", "Latin surgere", ("surg-",),
    ),
    _r(
        "tect", "tect", ["teg"],
        "Latin", "覆蓋、保護", ["覆蓋、遮蔽", "保護、揭開"],
        "源自拉丁文 tegere / tectus（覆蓋），衍生 protect（在前方遮護→保護）、detect（揭開覆蓋→偵測）、architect（營造遮蔽→建築師）。",
        "cover, protect", "Latin tegere / tectus", ("tect",),
    ),
    _r(
        "temp", "temp", ["tempor"],
        "Latin", "時間、節奏、調和", ["時間、時期", "適度、調和"],
        "源自拉丁文 tempus（時間）與 temperare（調節），衍生 temporary（暫時的）、contemporary（當代的）、tempo（節奏）、temper（性情、緩和）、temperature（溫度）。",
        "time, season; moderate", "Latin tempus / temperare", ("tempor-", "temp-"),
    ),
    _r(
        "termin", "termin", ["term"],
        "Latin", "邊界、終點、限定", ["邊界、終點", "術語、期限"],
        "源自拉丁文 terminus（界石、終點），衍生 term（術語、學期）、terminal（終端、末期的）、terminate（終止）、determine（劃定界線→決定）。",
        "boundary, limit, end", "Latin terminus", ("termin-",),
    ),
    _r(
        "text", "text", [],
        "Latin", "編織、文本、脈絡", ["編織、結構", "文本、內文"],
        "源自拉丁文 texere / textus（編織），本身為自由字根，衍生 context（共同編織→上下文、脈絡）、texture（質地）、textile（紡織品）、pretext（藉口）。",
        "weave, fabric, text", "Latin texere / textus", ("text-",),
    ),
    _r(
        "theo", "theo", ["the_god"],
        "Greek", "神、神明", ["神、神靈", "宗教"],
        "源自希臘文 theos（神），衍生 theology（神學）、atheist（無神論者）、monotheism（一神論）、enthusiasm（神靈附體→熱情）。",
        "god, deity", "Greek theós", ("the-", "theo-"),
    ),
    _r(
        "tim", "tim", [],
        "Latin", "害怕、畏懼", ["害怕、膽怯", "威嚇"],
        "源自拉丁文 timere（害怕），衍生 timid（膽小的）、intimidate（恐嚇、威嚇）。",
        "fear, be afraid", "Latin timere", ("tim-",),
    ),
    _r(
        "ton", "ton", ["tone"],
        "Greek", "音調、張力、拉緊", ["音調、語氣", "張力、調性"],
        "源自希臘文 tonos（拉緊、音調），衍生 tone（語氣、音色）、monotonous（單調的）、intonation（語調）、tonic（補藥、主音）。",
        "stretch, tone, pitch", "Greek tónos", ("ton", "tone"),
    ),
    _r(
        "tort", "tort", ["torqu"],
        "Latin", "扭轉、彎曲", ["扭轉、絞擰", "歪曲、折磨"],
        "源自拉丁文 torquere / tortus（扭轉），衍生 distort（扭曲）、extort（勒索）、torture（折磨）、retort（反駁）、torque（扭矩）。",
        "twist, wring", "Latin torquere / tortus", ("torqu-, tort-", "tort"),
    ),
    _r(
        "tox", "tox", ["toxi"],
        "Greek", "毒、毒素", ["毒、毒素", "中毒"],
        "源自希臘文 toxikon（箭毒），衍生 toxic（有毒的）、toxin（毒素）、detox（排毒）、intoxicate（使陶醉、使中毒）。",
        "poison", "Greek toxikón", ("tox-",),
    ),
    _r(
        "trib", "trib", ["tribu"],
        "Latin", "給予、分派、部落", ["給予、貢獻", "分派、歸因", "部落"],
        "源自拉丁文 tribuere（分配、給予）與 tribus（部落），衍生 contribute（共同給予→貢獻）、distribute（分派→分配）、attribute（歸因於、屬性）、tribute（致敬、貢品）。",
        "give, assign, pay, tribe", "Latin tribuere / tribus", ("tribu-",),
    ),
    _r(
        "trud", "trud", ["trus"],
        "Latin", "推、擠入、突出", ["推、強行推入", "突出、侵入"],
        "源自拉丁文 trudere / trusus（推擠），衍生 intrude（強行推入→侵入）、extrude（擠出）、protrude（伸出、突出）、obtrusive（突兀打擾的）。",
        "thrust, push", "Latin trudere / trusus", ("trud-, trus-",),
    ),
    _r(
        "turb", "turb", [],
        "Latin", "攪動、混亂、旋轉", ["攪動、打擾", "混亂、渦流"],
        "源自拉丁文 turbare（擾亂）與 turbo（漩渦），衍生 disturb（打擾）、turbulent（動盪的、亂流的）、perturb（使不安）、turbine（渦輪機）。",
        "disturb, agitate, whirl", "Latin turbare / turbo", ("turb-",),
    ),
    _r(
        "ultim", "ultim", ["ulter"],
        "Latin", "最後、極致、遠方", ["最後、最終", "極致、超越"],
        "源自拉丁文 ultimus（最遠的、最後的），衍生 ultimate（最終的、極致的）、ultimatum（最後通牒）、ulterior（更遠的、隱藏的）。",
        "farthest, last, final", "Latin ultimus", ("ultim-",),
    ),
    _r(
        "umbr", "umbr", [],
        "Latin", "陰影、遮蔽", ["陰影、影子", "遮蔽"],
        "源自拉丁文 umbra（影子），衍生 umbrella（遮陽傘→雨傘）、umbrage（陰影→不悅）、penumbra（半影）。",
        "shade, shadow", "Latin umbra", ("umbr-",),
    ),
    _r(
        "und", "und", [],
        "Latin", "波浪、湧流、充盈", ["波浪、波動", "湧流、豐富"],
        "源自拉丁文 unda（波浪），衍生 abundant（湧流滿溢→豐富的）、redundant（多餘的）、inundate（淹沒）、undulate（起伏波動）。",
        "wave, flow", "Latin unda", ("und-",),
    ),
    _r(
        "urb", "urb", [],
        "Latin", "城市、都市", ["城市、都市"],
        "源自拉丁文 urbs（城市），衍生 urban（都市的）、suburb（郊區）、urbane（溫文儒雅的）。",
        "city", "Latin urbs", ("urb-",),
    ),
    _r(
        "us", "us", ["ut", "util"],
        "Latin", "使用、利用", ["使用、運用", "效用、習慣"],
        "源自拉丁文 uti / usus（使用），衍生 use（使用）、useful（有用的）、abuse（濫用）、utility（效用、公用事業）、utilize（利用）。",
        "use, employ", "Latin uti / usus", ("ut-, us-",),
    ),
    _r(
        "vad", "vad", ["vas"],
        "Latin", "走、行進、進入", ["走、前進", "侵入、避開"],
        "源自拉丁文 vadere / vasus（行走），衍生 invade（走入→入侵）、evade（走開→逃避）、pervade（遍布、瀰漫）、invasive（侵入性的）。",
        "go, walk", "Latin vadere / vasus", ("vad-, vas-",),
    ),
    _r(
        "vag", "vag", [],
        "Latin", "漫遊、飄忽、模糊", ["漫遊、流浪", "不確定、模糊"],
        "源自拉丁文 vagari（漫遊）與 vagus（飄忽的），衍生 vague（模糊的）、extravagant（越界漫遊→奢侈的）、vagabond（流浪者）。",
        "wander, roam", "Latin vagari / vagus", ("vag-",),
    ),
    _r(
        "van", "van", ["vain"],
        "Latin", "空的、虛無、消失", ["空的、徒勞", "消失、虛榮"],
        "源自拉丁文 vanus（空的、徒然的），衍生 vanish（消失）、vanity（虛榮）、vain（徒勞的、自負的）、evanescent（轉瞬即逝的）。",
        "empty, vain, fade", "Latin vanus", ("van-",),
    ),
    _r(
        "var", "var", ["vari"],
        "Latin", "變化、不同、多樣", ["變化、改變", "多樣、差異"],
        "源自拉丁文 varius（多變的、不同的），衍生 vary（變化）、various（各種各樣的）、variable（變數、易變的）、variety（多樣性）、variant（變體）。",
        "change, diverse, different", "Latin varius", ("vari-",),
    ),
    _r(
        "veh", "veh", ["vect"],
        "Latin", "載運、傳送", ["載運、運輸", "傳遞、方向"],
        "源自拉丁文 vehere / vectus（搬運、載送），衍生 vehicle（載具、車輛）、vector（向量、媒介）、convection（對流）、vehement（猛烈的）。",
        "carry, convey", "Latin vehere / vectus", ("veh-, vect-",),
    ),
    _r(
        "ver", "ver", ["veri"],
        "Latin", "真實、確實", ["真實、真理", "驗證、確實"],
        "源自拉丁文 verus（真實的），衍生 verify（驗證）、verdict（真實宣告→裁決）、very（非常）、veracity（真實性）。",
        "true, real", "Latin verus", ("ver-",),
    ),
    _r(
        "vest", "vest", [],
        "Latin", "衣服、穿戴、賦予", ["衣服、外衣", "投資、賦予"],
        "源自拉丁文 vestis（衣服），衍生 vest（背心、賦予）、invest（投入資金→投資）、investigate（循足跡追查→調查）、divest（剝離）。",
        "garment, clothe, endow", "Latin vestis", ("vest-",),
    ),
    _r(
        "via", "via", ["voy"],
        "Latin", "道路、途徑", ["道路、路徑", "經由、航行"],
        "源自拉丁文 via（道路），衍生 via（經由）、previous（走在前面→先前的）、obvious（擋在路上→明顯的）、deviate（偏離）、trivial（三岔路口的→瑣碎的）、voyage（航行）。",
        "way, road, path", "Latin via", ("vi-", "via-"),
    ),
    _r(
        "vict", "vict", ["vinc"],
        "Latin", "征服、戰勝", ["征服、打敗", "說服、定罪"],
        "源自拉丁文 vincere / victus（戰勝），衍生 victory（勝利）、convince（徹底說服）、convict（定罪、罪犯）、evict（驅逐）、invincible（無敵的）。",
        "conquer, overcome", "Latin vincere / victus", ("vinc-, vict-", "vict"),
    ),
    _r(
        "vir", "vir", ["virt"],
        "Latin", "人、力量、美德", ["男子、人類", "力量、美德"],
        "源自拉丁文 vir（人、男子）與 virtus（勇氣、力量），衍生 virtue（美德）、virtual（實質上的、虛擬的）、virile（剛強的）。",
        "man, strength, worth", "Latin vir / virtus", ("vir-",),
    ),
    _r(
        "vol", "vol", ["volunt"],
        "Latin", "意願、選擇、希望", ["意願、意志", "自願、選擇"],
        "源自拉丁文 velle / volo（願意、希望），衍生 voluntary（自願的）、volunteer（志工）、benevolent（仁慈的）、volition（意志力）。",
        "wish, will", "Latin velle / voluntas", ("vol-",),
    ),
    _r(
        "vor", "vor", ["vour"],
        "Latin", "吞食、吃", ["吞食、進食", "貪婪攝取"],
        "源自拉丁文 vorare（狼吞虎嚥），衍生 devour（吞噬）、carnivore（肉食動物）、herbivore（草食動物）、omnivore（雜食動物）、voracious（貪食的、求知若渴的）。",
        "devour, eat", "Latin vorare", ("vor-",),
    ),
    # Additional high-value roots frequently paired in everyday reading
    _r(
        "apt", "apt", ["ept"],
        "Latin", "適合、貼合、熟練", ["適合、適應", "熟練、敏銳"],
        "源自拉丁文 aptus（適合的、連接好的），衍生 adapt（使適合→適應）、aptitude（天資、性向）、adept（熟練的）、inept（笨拙的）。",
        "fit, join, suitable", "Latin aptus", ("apt",),
    ),
    _r(
        "fin", "fin", [],
        "Latin", "界線、終點、完成", ["界線、範圍", "結束、完成"],
        "源自拉丁文 finis（邊界、終點），衍生 finish（完成）、final（最終的）、define（劃出界線→定義）、infinite（無限的）、confine（限制）、refine（精煉）。",
        "end, limit, boundary", "Latin finis", ("fin-",),
    ),
    _r(
        "leg", "leg", ["lect", "lig"],
        "Latin", "挑選、閱讀、收集；法律", ["挑選、收集", "閱讀、講述", "法律、委派"],
        "源自拉丁文 legere / lectus（收集、挑選、閱讀）與 lex / legis（法律），衍生 select（挑選）、collect（收集）、lecture（演講）、intellect（智力）、legal（合法的）、delegate（委派）。",
        "choose, gather, read; law", "Latin legere / lex", ("leg-, lect-", "leg- ", "leg-"),
    ),
    _r(
        "mod", "mod", [],
        "Latin", "尺度、方式、適度", ["尺度、方式", "調節、適度"],
        "源自拉丁文 modus（量度、方式），衍生 mode（模式）、model（模型）、modify（修改）、moderate（適度的）、modern（現代的）、accommodate（容納、適應）。",
        "measure, manner, way", "Latin modus", ("mod-",),
    ),
    _r(
        "mut", "mut", [],
        "Latin", "改變、交換", ["改變、變異", "交換、相互"],
        "源自拉丁文 mutare（改變），衍生 mutate（突變）、mutual（相互的）、commute（通勤、折換）、immutable（不可變的）。",
        "change, exchange", "Latin mutare", ("mut-",),
    ),
    _r(
        "not_know", "not", ["no_know", "cogn", "gnos"],
        "Latin / Greek", "知道、標記、認識", ["知道、認識", "標記、注意"],
        "源自拉丁文 noscere / notus 與希臘文 gnosis（知道），衍生 note（筆記、注意）、notice（注意）、notify（通知）、recognize（認出）、cognition（認知）、diagnose（診斷）。",
        "know, mark, recognize", "Latin noscere / Greek gnōsis", ("not-", "cogn/i", "gnos-"),
    ),
    _r(
        "par", "par", ["pair"],
        "Latin", "準備、排列、相等", ["準備、安排", "配對、相等"],
        "源自拉丁文 parare（準備）與 par（相等的），衍生 prepare（預先準備）、compare（共同比較）、repair（修復）、separate（分開）、pair（一對）、parity（平等）。",
        "prepare, arrange; equal", "Latin parare / par", ("par-", "par-, para-"),
    ),
    _r(
        "scop", "scop", ["scope"],
        "Greek", "看、觀察、範圍", ["看、觀察", "儀器、範圍"],
        "源自希臘文 skopein（觀看、檢視），衍生 scope（範圍）、microscope（顯微鏡）、telescope（望遠鏡）、horoscope（占星圖）。",
        "look at, examine, watch", "Greek skopeîn", ("scop-",),
    ),
]


CURATED_PREFIXES: list[dict[str, Any]] = [
    _af(
        "pre_re", "prefix", "re", ["red"],
        "Latin", "向後、回到；再次、重複", ["向後、回到", "再次、重複", "反對、回覆"],
        "高頻多義前綴，主要有兩大核心語意：一是「向後、退回」（如 reject 拒絕、return 返回），二是「再次、重複」（如 rewrite 重寫、rebuild 重建）。",
        "back, backward; again, anew", ("re-, red-",),
    ),
    _af(
        "pre_in", "prefix", "in", ["im", "il", "ir", "ig"],
        "Latin", "向內、進入；否定、不", ["向內、進入、在上", "否定、不、無"],
        "高頻多義前綴，隨後方子音同化為 im- / il- / ir-：一表「向內、進入」（如 inject 注入、import 進口），二表「否定、不」（如 invisible 看不見的、impossible 不可能的）。",
        "in, into, on; not, non-", ("in-, il-, im-", "ig-, in-, il-, im-, ir-"),
    ),
    _af(
        "pre_un", "prefix", "un", [],
        "English", "否定、不；相反動作", ["否定、不、非", "相反動作、解除"],
        "英語最常見的原生前綴，接形容詞表「不、非」（如 unhappy 不快樂），接動詞表「相反動作、解除」（如 undo 復原、unlock 解鎖）。",
        "not; reversal of action", ("un-neg", "un-reverse"),
    ),
    _af(
        "pre_pro", "prefix", "pro", ["pur"],
        "Latin / Greek", "向前、在前面；支持、代理", ["向前、推進", "在前面、預先", "支持、代替"],
        "源自拉丁文與希臘文 pro-，常表「向前」（如 project 投射、progress 進步），也表「支持、代理」（如 pro-democracy 支持民主、pronoun 代名詞）。",
        "forward, forth, before, in favor of", ("pro-", "pros-"),
    ),
    _af(
        "pre_pre", "prefix", "pre", [],
        "Latin", "在……之前、預先", ["在……之前", "預先、事先"],
        "表時間或空間上的「在先、預先」，如 predict（預測）、prepare（準備）、preview（預覽）、previous（先前的）。",
        "before, prior to", ("pre-",),
    ),
    _af(
        "pre_ad", "prefix", "ad", ["ac", "af", "ag", "al", "an", "ap", "ar", "as", "at"],
        "Latin", "朝向、接近、加強", ["朝向、往", "接近、附加", "加強語氣"],
        "表「朝向、靠近」，常依後方子音同化拼法（ac-/af-/ap-/at- 等），如 adapt（適應）、attract（吸引）、accept（接受）、apply（應用）。",
        "to, toward, near", ("ad-, a-, ac-, af-, ag-, al-, am-, an-, ap-, ar-, as-, at-",),
    ),
    _af(
        "pre_ex", "prefix", "ex", ["e", "ef", "ec"],
        "Latin / Greek", "向外、出；前任、超出", ["向外、出來", "徹底、去除", "前任的"],
        "表「向外、出去」，如 export（出口）、exit（出口）、extract（萃取）、eject（彈出）；加連字號也表「前任」（如 ex-president）。",
        "out of, from, former", ("ex-, e-, ef-", "ec-"),
    ),
    _af(
        "pre_con", "prefix", "con", ["com", "col", "cor"],
        "Latin", "共同、一起；完全、加強", ["共同、一起", "完全、徹底"],
        "源自拉丁文 cum（共同），隨後方子音變為 com-/col-/cor-，如 connect（連接）、compose（組成）、collect（收集）、confirm（確認）。",
        "with, together, completely", ("con-, co-, col-, com-, cor-",),
    ),
    _af(
        "pre_de", "prefix", "de", [],
        "Latin", "向下、離開；去除、相反", ["向下、降低", "離開、去除", "相反、徹底"],
        "表「向下、脫離或去除」，如 decline（下降、婉拒）、depart（離開）、decode（解碼）、decrease（減少）。",
        "down, away, off, reversal", ("de-",),
    ),
    _af(
        "pre_dis", "prefix", "dis", ["di", "dif"],
        "Latin", "分開、離散；否定、相反", ["分開、分散", "否定、相反", "去除"],
        "表「分開、離散」（如 distract 分心、distribute 分配）或「否定、相反」（如 disagree 不同意、disappear 消失）。",
        "apart, away, not, opposite", ("di/s",),
    ),
    _af(
        "pre_sub", "prefix", "sub", ["suc", "suf", "sug", "sup", "sus"],
        "Latin", "在……之下、次級、接近", ["在……之下", "次級、輔助", "暗中、接近"],
        "表「在下方、次要」，常同化為 suc-/suf-/sup-/sus-，如 subway（地鐵）、submit（提交）、support（支撐）、suffer（承受）。",
        "under, below, secondary", ("sub-, su-, suf-, sug-, sup-, sus-",),
    ),
    _af(
        "pre_trans", "prefix", "trans", ["tran", "tra"],
        "Latin", "跨越、穿過、轉變", ["跨越、橫越", "轉移、轉變"],
        "表「越過、穿過、轉化」，如 transport（運輸）、transform（徹底改變）、translate（翻譯）、transparent（透明的）。",
        "across, through, beyond, change", ("trans-, tra-, tran-",),
    ),
    _af(
        "pre_inter", "prefix", "inter", ["intel"],
        "Latin", "在……之間、相互", ["在……之間", "相互、彼此"],
        "表「在兩者或多者之間、互動」，如 international（國際的）、interact（互動）、internet（網際網路）、interrupt（打斷）。",
        "between, among, mutually", ("inter-",),
    ),
    _af(
        "pre_anti", "prefix", "anti", ["ant"],
        "Greek", "反對、對抗、防止", ["反對、對抗", "防止、相反"],
        "源自希臘文 anti（對抗、相反），如 antibiotic（抗生素）、antivirus（防毒）、antonym（反義詞）。",
        "against, opposed to", ("ant-, anti-",),
    ),
    _af(
        "pre_over", "prefix", "over", [],
        "English", "過度、在……之上、翻轉", ["過度、太過", "在……之上、覆蓋", "翻轉、克服"],
        "表「過度」（如 overwork 過勞）、「在上方」（如 overlook 俯瞰、忽略）或「克服、翻轉」（如 overcome 克服、overturn 翻覆）。",
        "over, above, excessive", ("over",),
    ),
    _af(
        "pre_under", "prefix", "under", [],
        "English", "在……之下、不足", ["在……之下", "不足、低於", "次級"],
        "表「在下方」（如 underground 地下的）或「不足、低估」（如 underestimate 低估、underpaid 薪資過低的）。",
        "under, beneath, insufficient", ("under",),
    ),
    _af(
        "pre_mis", "prefix", "mis", [],
        "English", "錯誤地、不當", ["錯誤地", "不當、失誤"],
        "表「做錯、誤解、不良」，如 misunderstand（誤解）、mistake（錯誤）、mislead（誤導）、misuse（誤用）。",
        "wrongly, badly, amiss", ("mis-badly",),
    ),
    _af(
        "pre_non", "prefix", "non", [],
        "Latin", "非、無、不", ["非、不是", "無、缺乏"],
        "中性客觀地否定後方概念，如 nonstop（直達的）、nonprofit（非營利的）、nonsense（胡說）。",
        "not, without", ("non-",),
    ),
    _af(
        "pre_out", "prefix", "out", [],
        "English", "向外、超出、勝過", ["向外、外部", "超出、勝過"],
        "表「向外、戶外」（如 outcome 結果、output 輸出）或「超越、勝過」（如 outperform 表現優於、outweigh 重於）。",
        "out, beyond, surpass", ("out",),
    ),
    _af(
        "pre_super", "prefix", "super", ["supra", "sur"],
        "Latin", "在……之上、超級、過度", ["在……之上", "超越、超級", "額外、過度"],
        "源自拉丁文 super（在上方），法語形式作 sur-，如 supervise（監督）、superior（較優越的）、surface（表面）、survive（存活）。",
        "above, over, beyond", ("super-", "supra-", "sur"),
    ),
    _af(
        "pre_fore", "prefix", "fore", [],
        "English", "在前面、預先", ["在前面", "預先、事先"],
        "表空間「在前」或時間「預先」，如 forecast（預報）、foresee（預見）、forehead（前額）、foreground（前景）。",
        "before, in front of", ("fore",),
    ),
    _af(
        "pre_post", "prefix", "post", [],
        "Latin", "在……之後", ["在……之後", "後續、戰後"],
        "表時間或順序上的「在後」，與 pre- 相對，如 postpone（延期）、postgraduate（研究生）、postscript（附言）。",
        "after, behind", ("post-",),
    ),
    _af(
        "pre_semi", "prefix", "semi", ["hemi", "demi"],
        "Latin / Greek", "半、部分", ["一半", "部分、半程"],
        "表「一半、不完全」，希臘同義作 hemi-，如 semicircle（半圓）、semiconductor（半導體）、semifinal（準決賽）、hemisphere（半球）。",
        "half, partly", ("semi-", "hemi-", "demi-"),
    ),
    _af(
        "pre_co", "prefix", "co", [],
        "Latin", "共同、合作、同等", ["共同、一起", "合作、同等"],
        "為 con- 在母音與現代構詞中的獨立變體，表「共同、協同」，如 cooperate（合作）、coexist（共存）、coworker（同事）、coordinate（協調）。",
        "together, jointly, mutually", (),
    ),
    _af(
        "pre_en", "prefix", "en", ["em", "el"],
        "French / Latin", "使進入、使成為、置於其中", ["使成為", "使進入、置於其中"],
        "常將名詞或形容詞轉為動詞，在 b/p/m 前寫作 em-，如 enable（使能夠）、encourage（鼓勵）、embrace（擁抱）、empower（賦權）。",
        "in, into, cause to be", ("en-, el-, em-",),
    ),
    _af(
        "pre_per", "prefix", "per", ["pel"],
        "Latin", "貫穿、徹底、完全", ["貫穿、穿過", "徹底、完全"],
        "表「穿過、從頭到尾、徹底」，如 perceive（徹底掌握→察覺）、perform（徹底完成→執行、表演）、persist（堅持）、permanent（永久的）。",
        "through, thoroughly, completely", ("per-, pel-", "per-"),
    ),
    _af(
        "pre_ob", "prefix", "ob", ["oc", "of", "op"],
        "Latin", "朝向、反對、阻擋", ["朝向、面對", "反對、阻擋", "覆蓋、完全"],
        "表「面對、對抗、阻礙」，常同化為 oc-/of-/op-，如 object（拋到面前→物體、反對）、oppose（反對）、obstacle（障礙）、occur（發生）。",
        "toward, against, in the way", ("ob-, o-, oc-, of-, og-, op-, os-",),
    ),
    _af(
        "pre_ab", "prefix", "ab", ["abs"],
        "Latin", "離開、脫離、遠離", ["離開、遠離", "偏離、脫離"],
        "表「遠離、偏離常軌」，如 absent（缺席的）、abnormal（異常的）、abstract（抽離→抽象的）、absorb（吸收）。",
        "away, from, off", ("ab-, abs-, au-",),
    ),
    _af(
        "pre_se", "prefix", "se", ["sed"],
        "Latin", "分開、隔離", ["分開、分離", "私下、脫離"],
        "表「分開、遠離群體」，如 separate（分開）、select（挑選出）、secret（分開藏起→秘密）、secure（免於憂慮→安全的）。",
        "apart, aside, without", ("se-, sed-",),
    ),
    _af(
        "pre_sym", "prefix", "sym", ["syn", "syl", "sys"],
        "Greek", "共同、一起、同時", ["共同、一起", "同時、綜合"],
        "源自希臘文 syn（一起），與拉丁文 con- 對應，如 sympathy（同情）、symphony（交響樂）、synchronize（同步）、synthesis（合成）、system（系統）。",
        "with, together, same", ("syn-, sy-, syg-, syl-, sym-, sys-",),
    ),
    _af(
        "pre_hyper", "prefix", "hyper", [],
        "Greek", "超過、過度、極端", ["超過、上方", "過度、亢進"],
        "表「超出正常範圍、過度」，與 hypo- 相對，如 hyperactive（過動的）、hypertension（高血壓）、hyperlink（超連結）。",
        "over, above, excessive", ("hyper-",),
    ),
    _af(
        "pre_hypo", "prefix", "hypo", ["hyp"],
        "Greek", "在……之下、不足、次於", ["在……之下", "不足、偏低"],
        "表「在下方、低於標準」，與 hyper- 相對，如 hypothesis（置於下方的前提→假設）、hypothermia（失溫）、hypocrite（偽君子）。",
        "under, beneath, below normal", ("hyp-, hypo-",),
    ),
    _af(
        "pre_counter", "prefix", "counter", ["contra", "contro"],
        "Latin", "反對、對抗、對應", ["反對、對抗", "相對、回應"],
        "表「反向、對抗或相對應」，如 counteract（抵銷）、counterpart（對應的人或物）、contradict（反駁）、contrast（對比）、controversy（爭議）。",
        "against, opposite, in return", ("counter", "contra-"),
    ),
    _af(
        "pre_extra", "prefix", "extra", ["extro"],
        "Latin", "超出、在……之外", ["在……之外", "額外、格外"],
        "表「超出界線或常規」，如 extraordinary（非凡的）、extracurricular（課外的）、extrovert（外向者）。",
        "outside, beyond", ("extra",),
    ),
    _af(
        "pre_intra", "prefix", "intra", ["intro"],
        "Latin", "在……之內、內部", ["在……之內", "向內、內部"],
        "表「內部、向內」，與 extra- 相對，如 intranet（內部網路）、introduce（引進→介紹）、introvert（內向者）、introspect（內省）。",
        "within, inside, inward", ("intra-", "intro-"),
    ),
    _af(
        "pre_ultra", "prefix", "ultra", [],
        "Latin", "極度、超越", ["極度、超級", "超越範圍"],
        "表「遠超過、極端」，如 ultraviolet（紫外線）、ultrasound（超音波）、ultramodern（超現代的）。",
        "beyond, extreme", ("ultra-",),
    ),
    _af(
        "pre_circum", "prefix", "circum", ["circu"],
        "Latin", "環繞、周圍", ["環繞、周圍", "繞行"],
        "源自拉丁文 circum（周圍），如 circumstance（周遭狀況→環境）、circumference（圓周）、circulate（循環）。",
        "around, about", ("circum-",),
    ),
    _af(
        "pre_retro", "prefix", "retro", [],
        "Latin", "向後、追溯、復古", ["向後、倒退", "追溯、回顧"],
        "表「向後、回溯過去」，如 retrospect（回顧）、retroactive（具追溯力的）、retrograde（倒退的）。",
        "backward, back", ("retro-",),
    ),
    _af(
        "pre_para", "prefix", "para", [],
        "Greek", "在旁、類似、超越、輔助", ["在旁邊、並列", "輔助、類似", "防護、超越"],
        "源自希臘文 para（在旁邊），如 parallel（平行的）、paragraph（旁註→段落）、paradox（似非而是→悖論）、paramedic（救護人員）。",
        "beside, alongside, beyond, quasi", (),
    ),
    _af(
        "pre_meta", "prefix", "meta", ["met"],
        "Greek", "變化、超越、後設", ["轉變、變化", "超越、高一層次", "後設"],
        "源自希臘文 meta（在後、轉變），如 metaphor（轉移意涵→隱喻）、metabolism（新陳代謝）、metadata（中繼資料）、metamorphosis（蛻變）。",
        "change, beyond, after, self-referential", ("met-, meta-",),
    ),
    _af(
        "pre_dia", "prefix", "dia", [],
        "Greek", "穿過、貫穿、分開", ["穿過、橫貫", "徹底、對談"],
        "源自希臘文 dia（穿過、之間），如 dialogue（對話）、diameter（直徑）、diagnose（看透→診斷）、diagram（圖解）。",
        "through, across, between", ("dia-",),
    ),
    _af(
        "pre_epi", "prefix", "epi", ["ep"],
        "Greek", "在……之上、附加、接近", ["在……之上、表面", "附加、隨後", "在……之中"],
        "源自希臘文 epi（在上面、於），如 epidemic（在民眾間流行→流行病）、episode（插曲、集數）、epilogue（結語）、epicenter（震央）。",
        "upon, over, near, in addition", ("ep-, epi-",),
    ),
    _af(
        "pre_ana", "prefix", "ana", ["an"],
        "Greek", "向上、回溯、再次、拆解", ["向上、回溯", "拆開、徹底", "類比、再次"],
        "源自希臘文 ana（向上、回溯、徹底），如 analyze（徹底拆解→分析）、analogy（類比）、anatomy（解剖學）。",
        "up, back, again, thoroughly", ("ana-, am-, an-",),
    ),
    _af(
        "pre_cata", "prefix", "cata", ["cat", "cath"],
        "Greek", "向下、完全、對抗", ["向下、傾覆", "完全、徹底"],
        "源自希臘文 kata（向下、完全），如 catastrophe（向下翻覆→災難）、catalog（逐條列出→目錄）、catalyst（催化劑）、category（類別）。",
        "down, completely, against", ("cata-, cat-", "cath-"),
    ),
    _af(
        "pre_a", "prefix", "a", ["an"],
        "Greek / English", "無、缺乏、不；處於……狀態", ["無、缺乏、非", "處於……狀態、朝向"],
        "源自希臘文否定前綴 a-/an-（如 anonymous 匿名的、apathy 冷漠、asymmetry 不對稱），亦含古英語狀態前綴（如 asleep 睡著的、alive 活著的）。",
        "not, without; on, in a state of", ("an-, a-, am-, ar-",),
    ),
    _af(
        "pre_ante", "prefix", "ante", [],
        "Latin", "在……之前、前面", ["在……之前", "前方"],
        "源自拉丁文 ante（在前面、在之前），如 antecedent（先行詞、前情）、anterior（前方的）、antebellum（戰前的）。",
        "before, in front of", ("ante-, anti-",),
    ),
    _af(
        "pre_apo", "prefix", "apo", ["ap"],
        "Greek", "離開、分離、遠離", ["離開、遠離", "脫離、推導"],
        "源自希臘文 apo（遠離、出自），如 apology（辯解脫罪→道歉）、apostle（使徒）、apogee（遠地點、頂點）。",
        "away from, separate, off", ("ap-, apo-",),
    ),
    _af(
        "pre_be", "prefix", "be", [],
        "English", "使成為、圍繞、遍及", ["使成為", "圍繞、施加於"],
        "古英語前綴，常構成動詞或介系詞，如 become（成為）、befriend（結交）、belittle（貶低）、beside（在旁）。",
        "make, around, thoroughly", ("be-",),
    ),
    _af(
        "pre_eu", "prefix", "eu", [],
        "Greek", "良好、優美、正確", ["良好、優美", "順暢、悅耳"],
        "源自希臘文 eu（好、善），如 euphoria（極度愉悅）、euphemism（委婉說法）、eulogy（頌詞）。",
        "well, good, pleasant", ("eu-",),
    ),
    _af(
        "pre_exo", "prefix", "exo", ["ecto"],
        "Greek", "在外、外部", ["在外面", "外部的"],
        "源自希臘文 exo / ektos（外部），與 endo- 相對，如 exotic（外來的、異國風情的）、exoskeleton（外骨骼）、ecosystem（生態系）。",
        "outside, outer, external", ("ecto-", "exo-"),
    ),
    _af(
        "pre_infra", "prefix", "infra", [],
        "Latin", "在……之下、低於", ["在……之下", "低於、基礎"],
        "源自拉丁文 infra（在下面），如 infrastructure（基礎設施）、infrared（紅外線）。",
        "below, beneath", ("infra-",),
    ),
    _af(
        "pre_peri", "prefix", "peri", [],
        "Greek", "周圍、環繞", ["周圍、外圍", "環繞、附近"],
        "源自希臘文 peri（周圍），如 perimeter（周長）、peripheral（周邊的）、period（週期）。",
        "around, about, near", ("peri-",),
    ),
    _af(
        "pre_ambi", "prefix", "ambi", ["amphi"],
        "Latin / Greek", "兩者、雙面、周圍", ["兩者皆可", "雙面、兩棲"],
        "源自拉丁文 ambi- 與希臘文 amphi-（兩側、兩者），如 ambiguous（模稜兩可的）、ambition（四處奔走→野心）、amphibian（兩棲動物）。",
        "both, on both sides, around", ("ambi-, am-, amb-, ambo-, an-", "amph-, amphi-"),
    ),
    _af(
        "pre_up", "prefix", "up", [],
        "English", "向上、提高、徹底", ["向上、升起", "提高、更新"],
        "表「向上、提升或翻轉」，如 upgrade（升級）、update（更新）、uphold（維護）、upset（打翻、心煩）。",
        "up, upward, higher", (),
    ),
    _af(
        "pre_down", "prefix", "down", [],
        "English", "向下、降低", ["向下、下降", "降低、減弱"],
        "表「向下、衰退或減低」，如 download（下載）、downgrade（降級）、downfall（垮台）、downplay（淡化）。",
        "down, downward, lower", ("down",),
    ),
    _af(
        "pre_self", "prefix", "self", [],
        "English", "自我、自身", ["自我、自己", "自動"],
        "與名詞或分詞結合表「針對自身或自動」，如 self-confident（自信的）、self-taught（自學的）、selfish（自私的）。",
        "self, of oneself", ("self",),
    ),
]


CURATED_SUFFIXES: list[dict[str, Any]] = [
    _af(
        "suf_tion", "suffix", "tion", ["sion", "ation", "ition", "ion"],
        "Latin", "行為、過程、狀態或結果（名詞後綴）", ["行為、動作", "過程、狀態", "結果"],
        "英語最高頻的抽象名詞後綴，常將動詞轉為名詞，如 action（行動）、education（教育）、decision（決定）、information（資訊）。",
        "act, process, state, or result of", ("-tion", "-ation", "-ition", "-sion", "-ion"),
    ),
    _af(
        "suf_ment", "suffix", "ment", [],
        "Latin", "行為、結果、手段或狀態（名詞後綴）", ["行為、過程", "結果、狀態", "工具、組織"],
        "常接在動詞後構成名詞，表動作的結果、手段或狀態，如 development（發展）、agreement（協議）、equipment（設備）、government（政府）。",
        "action, result, means, or state", ("-ment",),
    ),
    _af(
        "suf_ness", "suffix", "ness", [],
        "English", "性質、狀態或程度（名詞後綴）", ["性質、特質", "狀態、程度"],
        "原生英語名詞後綴，直接加在形容詞後表示抽象性質或狀態，如 happiness（快樂）、awareness（意識）、darkness（黑暗）。",
        "state, quality, or condition of being", ("-ness",),
    ),
    _af(
        "suf_ity", "suffix", "ity", ["ty", "ety"],
        "Latin", "性質、狀態或能力（名詞後綴）", ["性質、特質", "狀態、能力"],
        "源自拉丁文 -itas，常接拉丁語源形容詞後構成抽象名詞，如 ability（能力）、reality（現實）、creativity（創造力）、variety（多樣性）。",
        "quality, state, or degree", ("-ity", "-ty"),
    ),
    _af(
        "suf_able", "suffix", "able", ["ible", "ble"],
        "Latin", "能夠……的、值得……的、易於……的（形容詞後綴）", ["能夠……的", "值得……的", "具有……特質的"],
        "極具生產力的形容詞後綴，表「可以被……的」或「具備能力」，如 portable（可攜帶的）、readable（易讀的）、visible（可見的）、adaptable（能適應的）。",
        "able to, capable of being, worthy of", ("-able", "-ible"),
    ),
    _af(
        "suf_al", "suffix", "al", ["ial", "eal", "ual"],
        "Latin", "屬於……的、具有……性質的；動作過程（形容詞／名詞後綴）", ["屬於……的、與……有關的", "動作、過程（名詞）"],
        "常接名詞構成形容詞（如 natural 自然的、personal 個人的），也接動詞構成動作名詞（如 arrival 到達、proposal 提案）。",
        "relating to, characterized by; act of", ("-al", "-ial", "-eal"),
    ),
    _af(
        "suf_ive", "suffix", "ive", ["ative", "itive"],
        "Latin", "具有……傾向或性質的（形容詞後綴）", ["具有……性質的", "傾向於……的"],
        "常接動詞詞幹構成形容詞，表主動傾向或特徵，如 active（活躍的）、creative（具創造力的）、adaptive（具適應力的）、effective（有效的）。",
        "having the nature or tendency of", ("-ive", "-ative", "-itive"),
    ),
    _af(
        "suf_ous", "suffix", "ous", ["ious", "eous", "uous"],
        "Latin", "充滿……的、具有……特質的（形容詞後綴）", ["充滿……的", "具有……特質的"],
        "形容詞後綴，表「富含某種特質」，如 famous（著名的）、curious（好奇的）、dangerous（危險的）、continuous（連續的）。",
        "full of, having the quality of", ("-ous", "-ious", "-eous", "-itious"),
    ),
    _af(
        "suf_ly", "suffix", "ly", ["ally", "ily"],
        "English", "以……方式；具有……特質的（副詞／形容詞後綴）", ["以……方式（副詞）", "具有……特質的、每……（形容詞）"],
        "最常見的副詞後綴（如 quickly 快速地、gradually 漸進地）；接名詞後則成形容詞（如 friendly 友善的、daily 每日的）。",
        "in a specified manner; like, recurring", ("-ly", "-ably"),
    ),
    _af(
        "suf_er", "suffix", "er", ["ier"],
        "English", "做……的人或物；出身於某地的人（名詞後綴）", ["做……的人", "執行……的器具", "某地居民"],
        "接動詞表執行動作的人或工具（如 teacher 教師、writer 作家、transformer 變壓器），接名詞也表出身或職業者。",
        "one who does, device that performs", ("-er", "-er-agent"),
    ),
    _af(
        "suf_or", "suffix", "or", ["ator", "itor"],
        "Latin", "做……的人或器具；狀態（名詞後綴）", ["做……的人或物", "性質、狀態"],
        "拉丁語源人／物後綴，與 -er 功能相近，如 actor（演員）、editor（編輯）、projector（投影機）、monitor（監視器）。",
        "person or thing that performs an action", ("-or",),
    ),
    _af(
        "suf_ize", "suffix", "ize", ["ise"],
        "Greek", "使成為、使……化、實行（動詞後綴）", ["使成為、使……化", "進行、實行"],
        "美式多拼 -ize、英式常見 -ise，將名詞或形容詞轉為動詞，如 realize（領悟、實現）、organize（組織）、modernize（現代化）。",
        "make, become, cause to be", ("-ize", "-ise"),
    ),
    _af(
        "suf_ify", "suffix", "ify", ["fy"],
        "Latin", "使成為、使……化（動詞後綴）", ["使成為", "使……化、賦予"],
        "源自拉丁文 facere（做），表「使變成某狀態」，如 simplify（簡化）、clarify（釐清）、modify（修改）、identify（辨識）。",
        "make, cause to become", ("-ify", "-fy"),
    ),
    _af(
        "suf_y", "suffix", "y", ["ey"],
        "English / Latin", "充滿……的、像……的；狀態或行為（形容詞／名詞後綴）", ["充滿……的、像……的（形容詞）", "狀態、性質、領域（名詞）"],
        "接名詞構成形容詞（如 rainy 多雨的、healthy 健康的），也構成抽象名詞（如 discovery 發現、honesty 誠實、energy 能量）。",
        "characterized by, inclined to; state or quality", ("-y",),
    ),
    _af(
        "suf_ic", "suffix", "ic", ["ical", "tic"],
        "Greek / Latin", "與……有關的、具有……性質的（形容詞後綴）", ["與……有關的", "具有……性質的"],
        "高頻學術與日常形容詞後綴，如 academic（學術的）、basic（基本的）、historic（歷史性的）、logical（合邏輯的）。",
        "of, relating to, characterized by", ("-ic", "-ical"),
    ),
    _af(
        "suf_ist", "suffix", "ist", [],
        "Greek", "從事……的人、信奉……主義者（名詞後綴）", ["從事某專業的人", "信奉……主義者"],
        "常與 -ism 成對出現，表專業者或立場支持者，如 scientist（科學家）、artist（藝術家）、optimist（樂觀主義者）。",
        "one who practices or adheres to", ("-ist",),
    ),
    _af(
        "suf_ism", "suffix", "ism", [],
        "Greek", "主義、學說、現象、狀態（名詞後綴）", ["主義、學說", "制度、風格", "現象、狀態"],
        "表思想體系、社會制度或特定現象，如 realism（寫實主義）、capitalism（資本主義）、criticism（批評）、mechanism（機制）。",
        "doctrine, system, practice, or condition", ("-ism",),
    ),
    _af(
        "suf_ful", "suffix", "ful", [],
        "English", "充滿……的、具有……特質的；滿……的量（形容詞／名詞後綴）", ["充滿……的", "富有……特質的", "滿……的量"],
        "由 full 演變而來，表「充滿、具備」（如 helpful 有幫助的、careful 小心的），接容器名詞表容量（如 handful 一把）。",
        "full of, characterized by; amount filling", ("-ful",),
    ),
    _af(
        "suf_less", "suffix", "less", [],
        "English", "沒有……的、缺乏……的（形容詞後綴）", ["沒有……的", "缺乏……的", "無法……的"],
        "與 -ful 相對，表「缺乏、沒有」，如 endless（無盡的）、careless（粗心的）、wireless（無線的）、effortless（毫不費力的）。",
        "without, lacking", ("-less",),
    ),
    _af(
        "suf_ent", "suffix", "ent", ["ient"],
        "Latin", "具有……性質的；做……的人或物（形容詞／名詞後綴）", ["具有……性質的（形容詞）", "執行者、媒介（名詞）"],
        "源自拉丁文現在分詞字尾，如 different（不同的）、confident（有信心的）、student（學生）、agent（代理人）。",
        "performing, being; one who performs", ("-ent", "-ient"),
    ),
    _af(
        "suf_ant", "suffix", "ant", ["iant"],
        "Latin", "具有……性質的；做……的人或物（形容詞／名詞後綴）", ["具有……性質的（形容詞）", "做……的人或物（名詞）"],
        "與 -ent 同源的拉丁分詞後綴，如 important（重要的）、relevant（相關的）、assistant（助理）、participant（參與者）。",
        "inclined to, performing; person or thing that", ("-ant",),
    ),
    _af(
        "suf_ance", "suffix", "ance", ["ancy"],
        "Latin", "狀態、性質、行為（名詞後綴）", ["狀態、性質", "行為、過程"],
        "常與 -ant 形容詞對應，構成抽象名詞，如 importance（重要性）、performance（表現）、resistance（抵抗）、tolerance（容忍）。",
        "state, quality, or action", ("-ance", "-ancy"),
    ),
    _af(
        "suf_ence", "suffix", "ence", ["ency"],
        "Latin", "狀態、性質、行為（名詞後綴）", ["狀態、性質", "行為、現象"],
        "常與 -ent 形容詞對應，構成抽象名詞，如 difference（差異）、confidence（信心）、experience（經驗）、efficiency（效率）。",
        "state, quality, or condition", ("-ence", "-ency"),
    ),
    _af(
        "suf_ate", "suffix", "ate", ["iate"],
        "Latin", "使成為、實行；具有……特徵的（動詞／形容詞／名詞後綴）", ["使成為、實行（動詞）", "具有……特徵的（形容詞）", "職位或鹽類（名詞）"],
        "拉丁語源多詞性後綴，常作動詞（如 create 創造、activate 啟動、educate 教育），也可作形容詞（accurate 準確的）或名詞（candidate 候選人）。",
        "cause to be, act upon; having the quality of", ("-ate, -iate",),
    ),
    _af(
        "suf_en", "suffix", "en", [],
        "English", "使成為、變得；由……製成的（動詞／形容詞後綴）", ["使成為、變得（動詞）", "由……製成的（形容詞）"],
        "接形容詞或名詞成動詞表「使變得」（如 strengthen 加強、broaden 拓寬、shorten 縮短），接材質成形容詞（如 wooden 木頭的、golden 金色的）。",
        "make or become; made of", ("-en", "-en-verb"),
    ),
    _af(
        "suf_ship", "suffix", "ship", [],
        "English", "身分、地位、關係、技藝（名詞後綴）", ["身分、地位", "關係", "技藝、能力"],
        "表人際關係、職位狀態或專精技能，如 friendship（友誼）、leadership（領導力）、relationship（關係）、scholarship（獎學金、學術）。",
        "condition, status, relationship, skill", ("-ship",),
    ),
    _af(
        "suf_hood", "suffix", "hood", [],
        "English", "狀態、時期、身分、群體（名詞後綴）", ["時期、階段", "身分、狀態", "群體"],
        "表人生階段、狀態或共同體，如 childhood（童年）、adulthood（成年）、neighborhood（鄰里社區）、likelihood（可能性）。",
        "state, condition, period, or group", ("-hood",),
    ),
    _af(
        "suf_ward", "suffix", "ward", ["wards"],
        "English", "朝向……方向的（副詞／形容詞後綴）", ["朝向……方向"],
        "表移動或面向的方向，如 forward（向前）、backward（向後）、upward（向上）、toward（朝向）。",
        "in the direction of", ("-ward",),
    ),
    _af(
        "suf_dom", "suffix", "dom", [],
        "English", "領域、地位、狀態、群體（名詞後綴）", ["狀態、性質", "領域、管轄範圍"],
        "表抽象狀態或統轄領域，如 freedom（自由）、wisdom（智慧）、kingdom（王國）、boredom（無聊）。",
        "realm, rank, state, or collective", ("-dom",),
    ),
    _af(
        "suf_ary", "suffix", "ary", [],
        "Latin", "與……有關的；場所或人（形容詞／名詞後綴）", ["與……有關的（形容詞）", "場所、集合或人（名詞）"],
        "作形容詞表「屬於……的」（如 necessary 必要的、primary 主要的、temporary 暫時的），作名詞表場所或集合（如 library 圖書館、dictionary 詞典）。",
        "connected with, pertaining to; place or person", ("-ary",),
    ),
    _af(
        "suf_ory", "suffix", "ory", ["atory", "itory"],
        "Latin", "具有……功能的；場所（形容詞／名詞後綴）", ["具有……功能的（形容詞）", "場所、設施（名詞）"],
        "作形容詞表功能特質（如 advisory 諮詢的、sensory 感官的），作名詞表場所（如 laboratory 實驗室、factory 工廠、territory 領土）。",
        "characterized by, serving for; place of", ("-ory",),
    ),
    _af(
        "suf_age", "suffix", "age", [],
        "French / Latin", "行為、集合、狀態、費用或場所（名詞後綴）", ["行為、過程", "集合、總量", "狀態、費用"],
        "經法語進入英語的名詞後綴，如 package（包裹）、storage（儲存）、language（語言）、percentage（百分比）、shortage（短缺）。",
        "action, collection, state, fee, or place", ("-age",),
    ),
    _af(
        "suf_ure", "suffix", "ure", ["ature", "iture"],
        "Latin", "動作、結果、狀態或機構（名詞後綴）", ["動作、過程", "結果、狀態", "產物、機構"],
        "接拉丁動詞詞幹構成名詞，如 structure（結構）、culture（文化）、pressure（壓力）、failure（失敗）、measure（措施）。",
        "act, process, result, or state", ("-ure",),
    ),
    _af(
        "suf_ish", "suffix", "ish", [],
        "English", "帶點……的、像……的；某國籍或語言（形容詞後綴）", ["稍微、帶點……的", "像……的", "國籍、語言"],
        "表「帶有某種色彩或特徵」（如 childish 幼稚的、greenish 帶綠的、stylish 時髦的），亦表國籍與語言（如 English、British）。",
        "somewhat, like, belonging to", ("-ish",),
    ),
    _af(
        "suf_like", "suffix", "like", [],
        "English", "像……一樣的、類似……的（形容詞後綴）", ["像……的", "類似……的"],
        "直接加在名詞後表相似特質，如 lifelike（栩栩如生的）、childlike（天真般的）、businesslike（公事公辦的）。",
        "resembling, characteristic of", ("-like",),
    ),
    _af(
        "suf_some", "suffix", "some", [],
        "English", "引起……的、傾向於……的（形容詞後綴）", ["引起……的", "具有……傾向的"],
        "表「容易引發某種感受或傾向」，如 awesome（令人驚嘆的）、troublesome（麻煩的）、wholesome（有益健康的）、handsome（英俊的）。",
        "characterized by, tending to cause", ("-some",),
    ),
    _af(
        "suf_wise", "suffix", "wise", [],
        "English", "在……方面、以……方式或方向（副詞後綴）", ["在……方面", "以……方式或方向"],
        "表方式、方向或面向，如 clockwise（順時針方向）、otherwise（否則）、likewise（同樣地）、stepwise（逐步地）。",
        "in the manner, direction, or respect of", ("-wise",),
    ),
    _af(
        "suf_fold", "suffix", "fold", [],
        "English", "……倍的、由……部分組成的（形容詞／副詞後綴）", ["……倍的", "重疊、由……部分組成"],
        "接數詞後表倍數或多重層面，如 twofold（雙倍的、雙重的）、tenfold（十倍的）、manifold（多種多樣的）。",
        "multiplied by, having parts", ("-fold",),
    ),
    _af(
        "suf_ling", "suffix", "ling", [],
        "English", "小……、與……有關的人或物（名詞後綴）", ["小型的、幼小的", "屬於……的人"],
        "表幼小或帶有輕微情感色彩的人／物，如 sibling（兄弟姊妹）、duckling（小鴨）、seedling（幼苗）、darling（親愛的）。",
        "small, young, or associated person/thing", ("-ling",),
    ),
    _af(
        "suf_ette", "suffix", "ette", ["et"],
        "French", "小型的、仿製的、女性（名詞後綴）", ["小型的", "仿製物", "女性"],
        "源自法語指小詞尾，如 cassette（卡帶）、cigarette（香菸）、kitchenette（小廚房）、etiquette（禮儀）。",
        "small, diminutive, imitation, female", ("-ette",),
    ),
    _af(
        "suf_ee", "suffix", "ee", [],
        "French", "接受動作的人、處於特定狀態的人（名詞後綴）", ["承受動作的人", "特定身分者"],
        "常與 -er 主動者對照表受動者，如 employee（受僱者、員工）、trainee（受訓者）、refugee（難民）、interviewee（受訪者）。",
        "recipient of an action, person in a state", ("-ee",),
    ),
    _af(
        "suf_eer", "suffix", "eer", [],
        "French", "從事……職業或活動的人（名詞後綴）", ["從事……的人", "專家、操作者"],
        "表專職從事某領域或操作某工具者，如 engineer（工程師）、volunteer（志工）、pioneer（先驅）、career（職涯）。",
        "person concerned with or working in", ("-eer",),
    ),
    _af(
        "suf_ian", "suffix", "ian", ["an", "ean"],
        "Latin", "某地人、專精某領域者；屬於……的（名詞／形容詞後綴）", ["專精……的人", "某地居民", "屬於……的"],
        "表專業者、派別或地區來源，如 musician（音樂家）、historian（歷史學家）、librarian（圖書館員）、urban（都市的）、European（歐洲的）。",
        "specialist in, native of, relating to", ("-ian", "-an", "-cian"),
    ),
    _af(
        "suf_ese", "suffix", "ese", [],
        "Latin / Italian", "某地區或國家的居民、語言或風格（名詞／形容詞後綴）", ["某地居民與語言", "特定風格或用語"],
        "表國籍、語言或特定行話風格，如 Taiwanese（台灣的）、Japanese（日語、日本的）、Chinese（中文的）、journalese（新聞體）。",
        "native or language of, style of", ("-ese",),
    ),
    _af(
        "suf_cy", "suffix", "cy", ["acy"],
        "Latin", "狀態、性質、職位（名詞後綴）", ["狀態、性質", "職位、制度"],
        "常將 -t / -te 結尾形容詞轉為抽象名詞，如 accuracy（準確性）、privacy（隱私）、efficiency（效率）、democracy（民主）。",
        "state, quality, office, or rank", ("-cy", "-acy"),
    ),
    _af(
        "suf_ry", "suffix", "ry", ["ery"],
        "French / Latin", "場所、技藝、集合或狀態（名詞後綴）", ["場所、工坊", "技藝、行業", "集合、狀態"],
        "表場所、技能或同類集合，如 bakery（麵包店）、gallery（畫廊）、poetry（詩歌）、bravery（勇氣）、chemistry（化學）。",
        "place, craft, collective, or state", ("-ry", "-ery"),
    ),
    _af(
        "suf_ar", "suffix", "ar", [],
        "Latin", "與……有關的；做……的人（形容詞／名詞後綴）", ["與……有關的（形容詞）", "做……的人（名詞）"],
        "常接含 l 的拉丁詞幹作 -al 的異化變體（如 similar 相似的、regular 規律的、familiar 熟悉的），也表人（如 scholar 學者）。",
        "pertaining to, of; one who", ("-ar",),
    ),
    _af(
        "suf_id", "suffix", "id", [],
        "Latin", "具有……狀態或特質的（形容詞後綴）", ["具有……狀態的", "呈現……特質的"],
        "源自拉丁文形容詞字尾 -idus，如 vivid（生動的）、valid（有效的）、solid（固體的）、rapid（快速的）、fluid（流動的）。",
        "having the state or quality of", ("-id",),
    ),
]


# ---------------------------------------------------------------------------
# Download & Cache Helpers
# ---------------------------------------------------------------------------


def ensure_morphemes_json(
    cache_path: Path = DEFAULT_CACHE_PATH,
    *,
    url: str = DEFAULT_MORPHEMES_URL,
    force_download: bool = False,
    timeout_sec: int = 30,
) -> Path:
    """Ensure `morphemes.json` is cached locally; reuse existing file when present."""
    if cache_path.exists() and cache_path.stat().st_size > 0 and not force_download:
        return cache_path
    cache_path.parent.mkdir(parents=True, exist_ok=True)
    req = urllib.request.Request(
        url,
        headers={"User-Agent": "Glossa-DictBuilder/1.0 (+https://github.com/LeeMatthewCat/glossa)"},
    )
    with urllib.request.urlopen(req, timeout=timeout_sec) as resp:
        payload = resp.read()
    # Validate JSON before persisting
    parsed = json.loads(payload.decode("utf-8"))
    if not isinstance(parsed, dict) or not parsed:
        raise ValueError(f"Downloaded morphemes.json from {url} is not a non-empty JSON object")
    tmp = cache_path.with_suffix(cache_path.suffix + ".tmp")
    tmp.write_bytes(payload)
    tmp.replace(cache_path)
    return cache_path


# ---------------------------------------------------------------------------
# Normalization & Parsing Helpers
# ---------------------------------------------------------------------------


def normalize_origin(raw: Any) -> str:
    """Normalize noisy `origin` strings from colingoldberg/morphemes."""
    if not isinstance(raw, str):
        return ""
    text = raw.strip()
    if not text:
        return ""
    low = text.lower()
    if low == "throw":
        return "Greek"
    if low.startswith("g.") or low == "greek" or low == "greek from hebrew":
        return "Greek"
    if low.startswith("l.") or low == "latin" or low.startswith("nectere"):
        return "Latin"
    if low in {"latin, greek", "latin and greek", "greek, latin", "latin greek"}:
        return "Latin / Greek"
    if low == "latin from greek":
        return "Latin (from Greek)"
    if low in {"french", "german", "irish", "italian", "english", "middle english"}:
        return text[0].upper() + text[1:]
    return text


def clean_form(raw: Any) -> str | None:
    """Clean a raw morpheme surface form to a lowercase ASCII alphabetic stem."""
    if not isinstance(raw, str):
        return None
    cleaned = raw.strip().strip("-").strip().lower()
    if not _ALPHA_FORM_RE.fullmatch(cleaned):
        return None
    return cleaned


def clean_meanings(raw_meanings: Any) -> list[str]:
    """Clean and deduplicate English meaning strings from a morphemes.json entry."""
    if isinstance(raw_meanings, str):
        items = [raw_meanings]
    elif isinstance(raw_meanings, list):
        items = [str(x) for x in raw_meanings if isinstance(x, str)]
    else:
        return []
    out: list[str] = []
    seen: set[str] = set()
    for item in items:
        s = _WIKI_BRACKET_RE.sub("", item).strip()
        # Strip pure Greek/parenthetical citation artifacts like "(ΒΑΛ)"
        if s.startswith("(") and s.endswith(")") and not re.search(r"[a-z]{2,}", s):
            continue
        s = re.sub(r"\s+", " ", s).strip(" ;,.")
        if not s:
            continue
        key = s.lower()
        if key not in seen:
            seen.add(key)
            out.append(s)
    return out


def _meaning_keywords(meanings: list[str]) -> set[str]:
    """Extract normalized content keywords from English meanings for matching/merging."""
    words: set[str] = set()
    for m in meanings:
        for w in _SEMANTIC_WORD_RE.findall(m.lower()):
            if w not in _MEANING_STOPWORDS:
                words.add(w)
    return words


def extract_semantic_tag(meanings: list[str], fallback: str = "") -> str:
    """Extract a short lowercase ASCII semantic tag for homograph disambiguation."""
    for m in meanings:
        for w in _SEMANTIC_WORD_RE.findall(m.lower()):
            if w not in _MEANING_STOPWORDS:
                return w
    for w in _SEMANTIC_WORD_RE.findall(fallback.lower()):
        if w not in _MEANING_STOPWORDS:
            return w
    return "alt"


def _collapse_connecting_vowel_forms(forms: list[str], preferred_stem: str) -> list[str]:
    """Drop redundant connecting-vowel forms (e.g. `grapho` when `graph` is present)."""
    fset = set(forms)
    result: list[str] = []
    for fm in forms:
        if (
            fm != preferred_stem
            and len(fm) >= 4
            and fm[-1] in {"o", "i", "a"}
            and fm[:-1] in fset
            and len(fm[:-1]) >= 3
        ):
            continue
        result.append(fm)
    return result or forms


def _pick_canonical_form(raw_key: str, forms: list[str]) -> str:
    """Choose the cleanest canonical stem from an entry's raw key and cleaned forms."""
    key_tokens: list[str] = []
    for part in re.split(r"[,/]", raw_key):
        part = re.sub(r"\([^)]*\)", "", part).strip().strip("-").lower()
        if _ALPHA_FORM_RE.fullmatch(part):
            key_tokens.append(part)
    # Prefer a stem explicitly named in the key (preferring non-connecting-vowel form)
    fset = set(forms)
    for tok in key_tokens:
        if tok in fset and not (len(tok) >= 4 and tok[-1] in {"o", "i", "a"} and tok[:-1] in fset):
            return tok
    for tok in key_tokens:
        if tok in fset:
            return tok
    # Otherwise pick the shortest form with length >= 2 (avoiding 1-char assimilated variants)
    multi = [fm for fm in forms if len(fm) >= 2]
    if multi:
        return min(multi, key=lambda x: (len(x), forms.index(x)))
    return forms[0]


def _classify_raw_entry(
    raw_key: str,
    raw_forms: list[dict[str, Any]],
    cleaned_forms: list[str],
    origin: str,
) -> str:
    """Classify an unmatched raw entry as 'prefix', 'suffix', or 'root'."""
    locs = {str(f.get("loc", "")).strip().lower() for f in raw_forms if isinstance(f, dict)}
    locs.discard("")
    has_pos_or_deriv = any(
        isinstance(f, dict) and (bool(f.get("pos")) or f.get("type") == "derivational")
        for f in raw_forms
    )
    has_prefix_meta = any(
        isinstance(f, dict) and (bool(f.get("attach_to")) or bool(f.get("category")))
        for f in raw_forms
    )
    is_dash_suffix_key = raw_key.startswith("-") and not raw_key.endswith("-")

    if locs == {"suffix"} and (has_pos_or_deriv or is_dash_suffix_key):
        return "suffix"
    if locs == {"prefix"} and has_prefix_meta:
        return "prefix"
    # Bare 1-letter suffix without origin or clear suffix key
    if is_dash_suffix_key and locs == {"suffix"} and not origin:
        return "suffix"
    return "root"


def _origins_compatible(o1: str, o2: str) -> bool:
    """Return True if two normalized origins do not contradict each other."""
    if not o1 or not o2 or o1 == o2:
        return True
    if "Latin" in o1 and "Latin" in o2:
        return True
    if "Greek" in o1 and "Greek" in o2:
        return True
    return False


def _merge_overlapping_raw_roots(raw_roots: list[dict[str, Any]]) -> list[dict[str, Any]]:
    """Merge duplicate raw root entries that share a surface form + gloss + compatible origin."""
    merged: list[dict[str, Any]] = []
    for entry in raw_roots:
        e_forms = set(entry["forms"])
        e_words = _meaning_keywords(entry["meanings"])
        target_idx: int | None = None
        for idx, existing in enumerate(merged):
            if not (e_forms & set(existing["forms"])):
                continue
            if not _origins_compatible(entry["origin"], existing["origin"]):
                continue
            ex_words = _meaning_keywords(existing["meanings"])
            if e_words and ex_words and (e_words & ex_words):
                target_idx = idx
                break
        if target_idx is None:
            merged.append(entry)
        else:
            ex = merged[target_idx]
            for fm in entry["forms"]:
                if fm not in ex["forms"]:
                    ex["forms"].append(fm)
            for mn in entry["meanings"]:
                if mn.lower() not in {m.lower() for m in ex["meanings"]}:
                    ex["meanings"].append(mn)
            if not ex["origin"] and entry["origin"]:
                ex["origin"] = entry["origin"]
            if not ex["etymology"] and entry["etymology"]:
                ex["etymology"] = entry["etymology"]
            ex["raw_keys"].extend(entry["raw_keys"])
            # Re-evaluate canonical form preferring longer/more recognizable stem when merging e.g. jac + ject
            if len(entry["canonical"]) > len(ex["canonical"]) and entry["canonical"] in ex["forms"]:
                ex["canonical"] = entry["canonical"]
    return merged


# ---------------------------------------------------------------------------
# Master Table Builder
# ---------------------------------------------------------------------------


def build_master_from_morphemes(
    raw_morphemes: dict[str, Any],
    *,
    include_curated: bool = True,
    generated_at: str | None = None,
) -> dict[str, Any]:
    """Parse `colingoldberg/morphemes` dict into the Phase 6-1 `root_master.json` contract.

    Args:
        raw_morphemes: Parsed dict loaded from `morphemes.json`.
        include_curated: Include curated high-frequency roots/prefixes/suffixes with
            built-in Taiwan Traditional Chinese glosses (default True).
        generated_at: Optional ISO-8601 UTC timestamp override for deterministic output.
    """
    if not isinstance(raw_morphemes, dict):
        raise ValueError("raw_morphemes must be a JSON object mapping key -> entry")

    ts = generated_at or _dt.datetime.now(_dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")

    # 1. Seed curated roots and affixes (cloned so caller/module globals are never mutated).
    curated_roots: dict[str, dict[str, Any]] = {}
    curated_root_by_source_key: dict[str, str] = {}
    curated_affixes: dict[str, dict[str, Any]] = {}
    curated_affix_by_source_key: dict[str, str] = {}

    if include_curated:
        for spec in CURATED_ROOTS:
            rid = spec["root_id"]
            curated_roots[rid] = {
                "root_id": rid,
                "family_id": spec["family_id"],
                "canonical_form": spec["canonical_form"],
                "origin": spec["origin"],
                "core_meaning_zh": spec["core_meaning_zh"],
                "all_meanings_zh": list(spec["all_meanings_zh"]),
                "explanation_zh": spec["explanation_zh"],
                "meaning_en": spec["meaning_en"],
                "etymology_note": spec["etymology_note"],
                "_allomorphs": [dict(a) for a in spec["allomorphs"]],
                "_meaning_words": _meaning_keywords([spec["meaning_en"]]),
                "_surface_forms": {a["surface_form"] for a in spec["allomorphs"]},
            }
            for sk in spec.get("source_keys", ()):
                curated_root_by_source_key[sk] = rid

        for spec in (*CURATED_PREFIXES, *CURATED_SUFFIXES):
            af_id = spec["affix_id"]
            curated_affixes[af_id] = {
                "affix_id": af_id,
                "kind": spec["kind"],
                "canonical_form": spec["canonical_form"],
                "surface_forms": list(spec["surface_forms"]),
                "origin": spec["origin"],
                "core_meaning_zh": spec["core_meaning_zh"],
                "all_meanings_zh": list(spec["all_meanings_zh"]),
                "explanation_zh": spec["explanation_zh"],
                "meaning_en": spec["meaning_en"],
            }
            for sk in spec.get("source_keys", ()):
                curated_affix_by_source_key[sk] = af_id

    # 2. Parse raw entries deterministically.
    raw_roots: list[dict[str, Any]] = []
    raw_affixes: list[dict[str, Any]] = []

    for raw_key in sorted(raw_morphemes.keys()):
        raw_entry = raw_morphemes[raw_key]
        if not isinstance(raw_entry, dict):
            continue
        if raw_key in _EXCLUDED_KEYS or "--deprecated--" in raw_key.lower():
            continue

        raw_forms = raw_entry.get("forms", [])
        if not isinstance(raw_forms, list) or not raw_forms:
            continue

        # Skip pure inflectional entries
        if all(isinstance(f, dict) and f.get("type") == "inflectional" for f in raw_forms):
            continue

        corrupt_strip = _CORRUPT_FORM_STRIP.get(raw_key, frozenset())
        cleaned_forms: list[str] = []
        valid_raw_forms: list[dict[str, Any]] = []
        for f in raw_forms:
            if not isinstance(f, dict):
                continue
            cf = clean_form(f.get("form"))
            if not cf or cf in corrupt_strip:
                continue
            valid_raw_forms.append(f)
            if cf not in cleaned_forms:
                cleaned_forms.append(cf)

        if not cleaned_forms:
            continue

        origin = normalize_origin(raw_entry.get("origin", ""))
        meanings = clean_meanings(raw_entry.get("meaning", []))
        etymology = str(raw_entry.get("etymology", "") or "").strip()

        # Check direct curated affix match
        if raw_key in curated_affix_by_source_key:
            af = curated_affixes[curated_affix_by_source_key[raw_key]]
            if not af["origin"] and origin:
                af["origin"] = origin
            if not af["meaning_en"] and meanings:
                af["meaning_en"] = ", ".join(meanings[:5])
            continue

        # Check direct curated root match
        if raw_key in curated_root_by_source_key:
            cr = curated_roots[curated_root_by_source_key[raw_key]]
            if not cr["origin"] and origin:
                cr["origin"] = origin
            if not cr["etymology_note"] and etymology:
                cr["etymology_note"] = etymology
            continue

        # Fallback semantic match to curated root (e.g. synthetic test entries with custom keys)
        if include_curated:
            e_words = _meaning_keywords(meanings)
            e_fset = set(cleaned_forms)
            matched_curated_rid: str | None = None
            for rid, cr in curated_roots.items():
                if not (e_fset & cr["_surface_forms"]):
                    continue
                if not _origins_compatible(origin, cr["origin"]):
                    continue
                if e_words and cr["_meaning_words"] and (e_words & cr["_meaning_words"]):
                    matched_curated_rid = rid
                    break
            if matched_curated_rid is not None:
                cr = curated_roots[matched_curated_rid]
                if not cr["etymology_note"] and etymology:
                    cr["etymology_note"] = etymology
                continue

        entry_kind = _classify_raw_entry(raw_key, valid_raw_forms, cleaned_forms, origin)
        canonical = _pick_canonical_form(raw_key, cleaned_forms)

        if entry_kind in {"prefix", "suffix"}:
            # Skip if already fully covered by a curated affix with same kind & canonical_form
            if include_curated and any(
                af["kind"] == entry_kind and canonical in af["surface_forms"]
                for af in curated_affixes.values()
            ):
                continue
            raw_affixes.append(
                {
                    "kind": entry_kind,
                    "canonical": canonical,
                    "forms": cleaned_forms,
                    "origin": origin,
                    "meanings": meanings,
                    "raw_key": raw_key,
                }
            )
        else:
            compact_forms = _collapse_connecting_vowel_forms(cleaned_forms, canonical)
            raw_roots.append(
                {
                    "canonical": canonical,
                    "forms": compact_forms,
                    "origin": origin,
                    "meanings": meanings,
                    "etymology": etymology,
                    "raw_keys": [raw_key],
                }
            )

    # 3. Merge duplicate / same-etymon raw roots (keeps distinct-etymon homographs separate!).
    merged_raw_roots = _merge_overlapping_raw_roots(raw_roots)

    # 4. Assemble final roots & root_allomorphs with guaranteed homograph isolation.
    roots_out: list[dict[str, Any]] = []
    allomorphs_out: list[dict[str, Any]] = []
    used_root_ids: set[str] = set()
    used_allomorph_ids: set[str] = set()

    # Track surface-form frequency across ALL roots (curated + raw) to detect homographs.
    surface_counts: dict[str, int] = {}
    for cr in curated_roots.values():
        for a in cr["_allomorphs"]:
            sf = a["surface_form"]
            surface_counts[sf] = surface_counts.get(sf, 0) + 1
    for rr in merged_raw_roots:
        for sf in set(rr["forms"]):
            surface_counts[sf] = surface_counts.get(sf, 0) + 1

    # Emit curated roots first (preserving clean, stable curated IDs).
    for rid in sorted(curated_roots.keys()):
        cr = curated_roots[rid]
        used_root_ids.add(rid)
        roots_out.append(
            {
                "root_id": rid,
                "family_id": cr["family_id"],
                "canonical_form": cr["canonical_form"],
                "origin": cr["origin"],
                "core_meaning_zh": cr["core_meaning_zh"],
                "all_meanings_zh": cr["all_meanings_zh"],
                "explanation_zh": cr["explanation_zh"],
                "meaning_en": cr["meaning_en"],
                "etymology_note": cr["etymology_note"],
            }
        )
        for a in cr["_allomorphs"]:
            aid = a["allomorph_id"]
            while aid in used_allomorph_ids:
                aid = f"{aid}_{rid}"
            used_allomorph_ids.add(aid)
            allomorphs_out.append(
                {
                    "allomorph_id": aid,
                    "root_id": rid,
                    "family_id": cr["family_id"],
                    "surface_form": a["surface_form"],
                    "is_canonical": bool(a["is_canonical"]),
                    "note_zh": a.get("note_zh", ""),
                }
            )

    # Emit raw roots with automatic homograph isolation.
    raw_canonical_counts: dict[str, int] = {}
    for rr in merged_raw_roots:
        c = rr["canonical"]
        raw_canonical_counts[c] = raw_canonical_counts.get(c, 0) + 1

    def _alloc_unique_id(base: str, tag: str, origin: str, used: set[str], force_tag: bool) -> str:
        candidate = f"{base}_{tag}" if force_tag else base
        if candidate not in used:
            used.add(candidate)
            return candidate
        if not force_tag:
            candidate = f"{base}_{tag}"
            if candidate not in used:
                used.add(candidate)
                return candidate
        orig_tag = re.sub(r"[^a-z]+", "", origin.lower())[:6]
        if orig_tag:
            candidate = f"{base}_{tag}_{orig_tag}"
            if candidate not in used:
                used.add(candidate)
                return candidate
        n = 2
        while f"{base}_{tag}_{n}" in used:
            n += 1
        candidate = f"{base}_{tag}_{n}"
        used.add(candidate)
        return candidate

    for rr in sorted(merged_raw_roots, key=lambda x: (x["canonical"], x["origin"], ",".join(x["meanings"]))):
        canonical = rr["canonical"]
        meanings = rr["meanings"]
        tag = extract_semantic_tag(meanings, fallback=canonical)
        # Disambiguate if canonical collides with any existing root_id, another raw root,
        # OR any other root shares this surface form (homograph isolation!).
        is_homograph = (
            canonical in used_root_ids
            or raw_canonical_counts.get(canonical, 0) > 1
            or surface_counts.get(canonical, 0) > 1
        )
        rid = _alloc_unique_id(canonical, tag, rr["origin"], used_root_ids, force_tag=is_homograph)
        fid = f"fam_{rid}"
        meaning_en = ", ".join(meanings[:6]) if meanings else canonical
        # Non-empty English fallback list keeps structural validation passing before zh-TW enrichment,
        # while `validate_traditional_chinese` reliably flags it as pending AI enrichment.
        pending_meanings_list = meanings[:4] if meanings else [canonical]

        roots_out.append(
            {
                "root_id": rid,
                "family_id": fid,
                "canonical_form": canonical,
                "origin": rr["origin"],
                "core_meaning_zh": "",
                "all_meanings_zh": pending_meanings_list,
                "explanation_zh": "",
                "meaning_en": meaning_en,
                "etymology_note": rr["etymology"],
            }
        )

        # Ensure canonical form is emitted first
        ordered_forms = [canonical] + [fm for fm in rr["forms"] if fm != canonical]
        for fm in ordered_forms:
            need_tag = is_homograph or surface_counts.get(fm, 0) > 1 or fm in used_allomorph_ids
            aid = _alloc_unique_id(fm, tag, rr["origin"], used_allomorph_ids, force_tag=need_tag)
            allomorphs_out.append(
                {
                    "allomorph_id": aid,
                    "root_id": rid,
                    "family_id": fid,
                    "surface_form": fm,
                    "is_canonical": fm == canonical,
                    "note_zh": "",
                }
            )

    # 5. Assemble affixes (curated + unmatched raw affixes).
    affixes_out: list[dict[str, Any]] = []
    used_affix_ids: set[str] = set()

    for af_id in sorted(curated_affixes.keys()):
        used_affix_ids.add(af_id)
        affixes_out.append(curated_affixes[af_id])

    for ra in sorted(raw_affixes, key=lambda x: (x["kind"], x["canonical"], x["raw_key"])):
        prefix_code = "pre" if ra["kind"] == "prefix" else "suf"
        base_id = f"{prefix_code}_{ra['canonical']}"
        meanings = ra["meanings"]
        tag = extract_semantic_tag(meanings, fallback=ra["canonical"])
        af_id = _alloc_unique_id(base_id, tag, ra["origin"], used_affix_ids, force_tag=base_id in used_affix_ids)
        meaning_en = ", ".join(meanings[:6]) if meanings else ra["canonical"]
        pending_meanings_list = meanings[:4] if meanings else [ra["canonical"]]
        affixes_out.append(
            {
                "affix_id": af_id,
                "kind": ra["kind"],
                "canonical_form": ra["canonical"],
                "surface_forms": list(dict.fromkeys([ra["canonical"], *ra["forms"]])),
                "origin": ra["origin"],
                "core_meaning_zh": "",
                "all_meanings_zh": pending_meanings_list,
                "explanation_zh": "",
                "meaning_en": meaning_en,
            }
        )

    # Deterministic final ordering
    roots_out.sort(key=lambda r: r["root_id"])
    allomorphs_out.sort(key=lambda a: (a["root_id"], not a["is_canonical"], a["allomorph_id"]))
    affixes_out.sort(key=lambda af: (af["kind"], af["affix_id"]))

    return {
        "schema_version": MASTER_SCHEMA_VERSION,
        "source": {
            "name": MORPHEMES_LICENSE_ENTRY["name"],
            "license": MORPHEMES_LICENSE_ENTRY["license"],
            "url": MORPHEMES_LICENSE_ENTRY["url"],
        },
        "generated_at": ts,
        "roots": roots_out,
        "root_allomorphs": allomorphs_out,
        "affixes": affixes_out,
    }


# ---------------------------------------------------------------------------
# Zh-TW Completeness, Resume Merge & Cost Estimation
# ---------------------------------------------------------------------------


def is_item_zh_complete(item: dict[str, Any], *, use_opencc: bool = True) -> bool:
    """Return True iff `core_meaning_zh`, `all_meanings_zh`, and `explanation_zh` are valid zh-TW."""
    if validate_traditional_chinese(
        item.get("core_meaning_zh", ""), field_name="core_meaning_zh", use_opencc=use_opencc
    ):
        return False
    if validate_traditional_chinese(
        item.get("explanation_zh", ""), field_name="explanation_zh", use_opencc=use_opencc
    ):
        return False
    all_m = item.get("all_meanings_zh")
    if not isinstance(all_m, list) or not all_m:
        return False
    for m in all_m:
        if validate_traditional_chinese(m, field_name="all_meanings_zh", use_opencc=use_opencc):
            return False
    return True


def merge_existing_zh_progress(master: dict[str, Any], existing: dict[str, Any]) -> int:
    """Copy already-valid zh-TW fields from an existing `root_master.json` into `master`."""
    merged_count = 0
    existing_roots = {
        str(r["root_id"]): r
        for r in existing.get("roots", [])
        if isinstance(r, dict) and r.get("root_id")
    }
    for r in master.get("roots", []):
        if is_item_zh_complete(r):
            continue
        prev = existing_roots.get(str(r.get("root_id", "")))
        if prev and is_item_zh_complete(prev):
            r["core_meaning_zh"] = prev["core_meaning_zh"]
            r["all_meanings_zh"] = list(prev["all_meanings_zh"])
            r["explanation_zh"] = prev["explanation_zh"]
            merged_count += 1

    existing_allos = {
        str(a["allomorph_id"]): a
        for a in existing.get("root_allomorphs", [])
        if isinstance(a, dict) and a.get("allomorph_id")
    }
    for a in master.get("root_allomorphs", []):
        if a.get("note_zh"):
            continue
        prev_a = existing_allos.get(str(a.get("allomorph_id", "")))
        if prev_a and prev_a.get("note_zh"):
            if not validate_traditional_chinese(prev_a["note_zh"], field_name="note_zh", allow_empty=True):
                a["note_zh"] = prev_a["note_zh"]

    existing_affixes = {
        str(af["affix_id"]): af
        for af in existing.get("affixes", [])
        if isinstance(af, dict) and af.get("affix_id")
    }
    for af in master.get("affixes", []):
        if is_item_zh_complete(af):
            continue
        prev_af = existing_affixes.get(str(af.get("affix_id", "")))
        if prev_af and is_item_zh_complete(prev_af):
            af["core_meaning_zh"] = prev_af["core_meaning_zh"]
            af["all_meanings_zh"] = list(prev_af["all_meanings_zh"])
            af["explanation_zh"] = prev_af["explanation_zh"]
            merged_count += 1

    return merged_count


def count_master_stats(master: dict[str, Any]) -> dict[str, int]:
    """Compute counts of roots, allomorphs, affixes, zh-ready items, and pending items."""
    roots = master.get("roots", [])
    affixes = master.get("affixes", [])
    allomorphs = master.get("root_allomorphs", [])
    roots_ready = sum(1 for r in roots if is_item_zh_complete(r))
    affixes_ready = sum(1 for af in affixes if is_item_zh_complete(af))
    return {
        "roots": len(roots),
        "root_allomorphs": len(allomorphs),
        "affixes": len(affixes),
        "prefixes": sum(1 for af in affixes if af.get("kind") == "prefix"),
        "suffixes": sum(1 for af in affixes if af.get("kind") == "suffix"),
        "roots_zh_ready": roots_ready,
        "roots_zh_pending": len(roots) - roots_ready,
        "affixes_zh_ready": affixes_ready,
        "affixes_zh_pending": len(affixes) - affixes_ready,
    }


def estimate_enrichment_cost(
    pending_roots: int,
    pending_affixes: int,
    *,
    batch_size: int = 25,
    provider: str = "openai",
    model: str | None = None,
) -> dict[str, Any]:
    """Estimate token usage and USD cost for enriching pending roots & affixes."""
    resolved_model = model or (
        DEFAULT_GEMINI_MODEL if provider == "gemini" else DEFAULT_OPENAI_MODEL
    )
    total_pending = pending_roots + pending_affixes
    batches = (
        ((pending_roots + batch_size - 1) // batch_size if pending_roots else 0)
        + ((pending_affixes + batch_size - 1) // batch_size if pending_affixes else 0)
    )
    est_in = batches * 320 + total_pending * 115
    est_out = total_pending * 95
    in_rate, out_rate = _MODEL_PRICING_PER_1M.get(resolved_model, (0.20, 0.80))
    est_cost = (est_in / 1_000_000.0) * in_rate + (est_out / 1_000_000.0) * out_rate
    return {
        "provider": provider,
        "model": resolved_model,
        "pending_roots": pending_roots,
        "pending_affixes": pending_affixes,
        "total_pending": total_pending,
        "estimated_batches": batches,
        "estimated_input_tokens": est_in,
        "estimated_output_tokens": est_out,
        "estimated_cost_usd": round(est_cost, 4),
    }


# ---------------------------------------------------------------------------
# Batch AI Enrichment (OpenAI-compatible & Gemini REST, pure stdlib)
# ---------------------------------------------------------------------------


_ENRICH_SYSTEM_PROMPT = (
    "你是專業的英語字源與台灣繁體中文詞典編輯。"
    "請為輸入的英文字根（root）或字綴（prefix/suffix）撰寫準確、淺顯易懂的「台灣繁體中文」解釋。\n"
    "嚴格要求：\n"
    "1. 所有中文欄位必須使用標準台灣繁體中文與台灣用語，嚴禁任何簡體字或中國大陸用語。\n"
    "2. core_meaning_zh：簡潔的核心意思（2～14字；多義時以頓號或分號區隔，如「投、擲」或「向後、回到；再次、重複」）。\n"
    "3. all_meanings_zh：1～4 個精簡繁體中文義項陣列，完整涵蓋主要意思。\n"
    "4. explanation_zh：1～2 句自然淺顯的台灣繁體中文說明，可帶出語源與 1～2 個常見英文例字幫助理解。\n"
    "5. 每一筆輸入項目都必須回傳對應的 id，不可遺漏或更改 id。"
)


def _build_batch_user_prompt(batch_items: list[dict[str, Any]], item_kind: str) -> str:
    label = "英文字根（roots）" if item_kind == "root" else "英文字綴（affixes）"
    payload = json.dumps(batch_items, ensure_ascii=False)
    return f"請為以下 {len(batch_items)} 筆{label}補齊台灣繁體中文釋義與說明：\n{payload}"


def _openai_response_schema() -> dict[str, Any]:
    return {
        "type": "json_schema",
        "json_schema": {
            "name": "morpheme_zh_batch",
            "strict": True,
            "schema": {
                "type": "object",
                "properties": {
                    "items": {
                        "type": "array",
                        "items": {
                            "type": "object",
                            "properties": {
                                "id": {"type": "string"},
                                "core_meaning_zh": {"type": "string"},
                                "all_meanings_zh": {
                                    "type": "array",
                                    "items": {"type": "string"},
                                },
                                "explanation_zh": {"type": "string"},
                            },
                            "required": [
                                "id",
                                "core_meaning_zh",
                                "all_meanings_zh",
                                "explanation_zh",
                            ],
                            "additionalProperties": False,
                        },
                    }
                },
                "required": ["items"],
                "additionalProperties": False,
            },
        },
    }


def _gemini_response_schema() -> dict[str, Any]:
    return {
        "type": "OBJECT",
        "properties": {
            "items": {
                "type": "ARRAY",
                "items": {
                    "type": "OBJECT",
                    "properties": {
                        "id": {"type": "STRING"},
                        "core_meaning_zh": {"type": "STRING"},
                        "all_meanings_zh": {
                            "type": "ARRAY",
                            "items": {"type": "STRING"},
                        },
                        "explanation_zh": {"type": "STRING"},
                    },
                    "required": [
                        "id",
                        "core_meaning_zh",
                        "all_meanings_zh",
                        "explanation_zh",
                    ],
                },
            }
        },
        "required": ["items"],
    }


def make_openai_batch_fn(
    *,
    api_key: str | None = None,
    api_base: str | None = None,
    model: str | None = None,
    timeout_sec: int = 90,
) -> Callable[[list[dict[str, Any]], str], list[dict[str, Any]]]:
    """Create a pure-stdlib OpenAI-compatible Structured Outputs batch enrichment callable."""
    resolved_key = api_key or os.environ.get("OPENAI_API_KEY", "").strip()
    if not resolved_key:
        raise ValueError("OPENAI_API_KEY is required when using provider='openai'")
    base_url = (api_base or os.environ.get("OPENAI_API_BASE") or DEFAULT_OPENAI_API_BASE).rstrip("/")
    resolved_model = model or DEFAULT_OPENAI_MODEL
    endpoint = f"{base_url}/chat/completions"

    def _call(batch_items: list[dict[str, Any]], item_kind: str) -> list[dict[str, Any]]:
        body = {
            "model": resolved_model,
            "temperature": 0.2,
            "messages": [
                {"role": "system", "content": _ENRICH_SYSTEM_PROMPT},
                {"role": "user", "content": _build_batch_user_prompt(batch_items, item_kind)},
            ],
            "response_format": _openai_response_schema(),
        }
        req = urllib.request.Request(
            endpoint,
            data=json.dumps(body, ensure_ascii=False).encode("utf-8"),
            headers={
                "Content-Type": "application/json",
                "Authorization": f"Bearer {resolved_key}",
            },
            method="POST",
        )
        with urllib.request.urlopen(req, timeout=timeout_sec) as resp:
            raw = json.loads(resp.read().decode("utf-8"))
        content = raw["choices"][0]["message"]["content"]
        parsed = json.loads(content)
        items = parsed.get("items")
        if not isinstance(items, list):
            raise ValueError(f"OpenAI response missing 'items' list: {parsed!r}")
        return items

    return _call


def make_gemini_batch_fn(
    *,
    api_key: str | None = None,
    api_base: str | None = None,
    model: str | None = None,
    timeout_sec: int = 90,
) -> Callable[[list[dict[str, Any]], str], list[dict[str, Any]]]:
    """Create a pure-stdlib Gemini REST Structured Outputs batch enrichment callable."""
    resolved_key = api_key or os.environ.get("GEMINI_API_KEY", "").strip()
    if not resolved_key:
        raise ValueError("GEMINI_API_KEY is required when using provider='gemini'")
    base_url = (api_base or os.environ.get("GEMINI_API_BASE") or DEFAULT_GEMINI_API_BASE).rstrip("/")
    resolved_model = model or DEFAULT_GEMINI_MODEL
    endpoint = (
        f"{base_url}/models/{urllib.parse.quote(resolved_model, safe='')}:generateContent"
        f"?key={urllib.parse.quote(resolved_key, safe='')}"
    )

    def _call(batch_items: list[dict[str, Any]], item_kind: str) -> list[dict[str, Any]]:
        body = {
            "systemInstruction": {"parts": [{"text": _ENRICH_SYSTEM_PROMPT}]},
            "contents": [
                {
                    "role": "user",
                    "parts": [{"text": _build_batch_user_prompt(batch_items, item_kind)}],
                }
            ],
            "generationConfig": {
                "temperature": 0.2,
                "responseMimeType": "application/json",
                "responseSchema": _gemini_response_schema(),
            },
        }
        req = urllib.request.Request(
            endpoint,
            data=json.dumps(body, ensure_ascii=False).encode("utf-8"),
            headers={"Content-Type": "application/json"},
            method="POST",
        )
        with urllib.request.urlopen(req, timeout=timeout_sec) as resp:
            raw = json.loads(resp.read().decode("utf-8"))
        text = raw["candidates"][0]["content"]["parts"][0]["text"]
        parsed = json.loads(text)
        items = parsed.get("items")
        if not isinstance(items, list):
            raise ValueError(f"Gemini response missing 'items' list: {parsed!r}")
        return items

    return _call


_EXTRA_S2T_FALLBACK = str.maketrans(
    "义测点个传网结终给绝维综缓缘缩纸约纳资贵费财负贡败货贪贬贴贷贺贼赋赌赏赐赔赖赛赠赶软轻辅辈迈郁针钓钝钞钢钩钳铁铃铅铜铝铭铲银铸铺链销锁锄锅锋锌锐锚锡锣锤锦键锯镀锻镇镜镰闪闭闯闰闷闸阀阁阐阔阵阶顺顽顿颁颂预颅颇颈颊频颗额颜颠颤飘饥饮饰饱饲饵饶饺饼饿馅馆馈馋驭驮驯驰驱驳驴驶驻驼驾驿骂骄骆骇骏骑骗骚骤鲁鲜鲸鳄鸡鸣鸭鸿鹅鹊鹏鹤鹰麦齐齿龄龙龟详诱请诺课调谈谋谐谜谦谨规触衬虫荣胜脉脚脱肠罢礼稳笔粮盖盘画现独爱灭济洁洒洼气标极",
    "義測點個傳網結終給絕維綜緩緣縮紙約納資貴費財負貢敗貨貪貶貼貸賀賊賦賭賞賜賠賴賽贈趕軟輕輔輩邁鬱針釣鈍鈔鋼鉤鉗鐵鈴鉛銅鋁銘鏟銀鑄鋪鏈銷鎖鋤鍋鋒鋅銳錨錫鑼錘錦鍵鋸鍍鍛鎮鏡鐮閃閉闖閏悶閘閥閣闡闊陣階順頑頓頒頌預顱頗頸頰頻顆額顏顛顫飄飢飲飾飽飼餌饒餃餅餓餡館饋饞馭馱馴馳驅駁驢駛駐駝駕驛罵驕駱駭駿騎騙騷驟魯鮮鯨鱷雞鳴鴨鴻鵝鵲鵬鶴鷹麥齊齒齡龍龜詳誘請諾課調談謀諧謎謙謹規觸襯蟲榮勝脈腳脫腸罷禮穩筆糧蓋盤畫現獨愛滅濟潔灑窪氣標極",
)


def _make_robust_s2twp_converter() -> Callable[[str], str]:
    """Wrap `make_s2twp_converter()` so fallback mode also cleans all strict-simplified glyphs."""
    base_conv = make_s2twp_converter()

    def _convert(text: str) -> str:
        return base_conv(text).translate(_EXTRA_S2T_FALLBACK)

    return _convert


def _normalize_and_validate_ai_item(
    raw_item: dict[str, Any],
    convert_zh: Callable[[str], str],
) -> tuple[str, dict[str, Any]] | None:
    """Convert AI output with s2twp and verify Taiwan Traditional Chinese quality."""
    if not isinstance(raw_item, dict):
        return None
    item_id = str(
        raw_item.get("id") or raw_item.get("root_id") or raw_item.get("affix_id") or ""
    ).strip()
    if not item_id:
        return None

    core_zh = convert_zh(str(raw_item.get("core_meaning_zh", "") or "").strip()).strip()
    expl_zh = convert_zh(str(raw_item.get("explanation_zh", "") or "").strip()).strip()
    raw_all = raw_item.get("all_meanings_zh")
    all_zh: list[str] = []
    if isinstance(raw_all, list):
        for entry in raw_all:
            if isinstance(entry, str) and entry.strip():
                conv = convert_zh(entry.strip()).strip()
                if conv and conv not in all_zh:
                    all_zh.append(conv)
    if not all_zh and core_zh:
        parts = [p.strip() for p in re.split(r"[；;、,，]", core_zh) if p.strip()]
        all_zh = parts[:4] if parts else [core_zh]

    candidate = {
        "core_meaning_zh": core_zh,
        "all_meanings_zh": all_zh,
        "explanation_zh": expl_zh,
    }
    if not is_item_zh_complete(candidate):
        return None
    return item_id, candidate


def enrich_master_zh(
    master: dict[str, Any],
    *,
    output_path: Path | None = None,
    provider: str = "openai",
    model: str | None = None,
    api_key: str | None = None,
    api_base: str | None = None,
    batch_size: int = 25,
    max_retries: int = 3,
    retry_delay_sec: float = 1.5,
    dry_run: bool = False,
    ai_batch_fn: Callable[[list[dict[str, Any]], str], list[dict[str, Any]]] | None = None,
    timeout_sec: int = 90,
) -> dict[str, Any]:
    """Batch-enrich pending roots & affixes in `master` with Taiwan Traditional Chinese.

    Supports:
      - Automatic resume from existing `output_path` (`root_master.json`)
      - Atomic save via `save_root_master` after every completed batch
      - `s2twp` Simplified -> Taiwan Traditional conversion + validation
      - Retrying transient errors and invalid/missing items up to `max_retries`
      - Dry-run token & cost estimation without API keys or network calls
      - Dependency-injected `ai_batch_fn(batch_items, item_kind)` for offline tests
    """
    if batch_size < 1:
        raise ValueError("batch_size must be >= 1")
    if max_retries < 1:
        raise ValueError("max_retries must be >= 1")

    resumed_count = 0
    if output_path is not None and output_path.exists():
        existing = load_root_master(output_path)
        resumed_count = merge_existing_zh_progress(master, existing)

    root_allomorph_map: dict[str, list[str]] = {}
    for a in master.get("root_allomorphs", []):
        rid = str(a.get("root_id", ""))
        sf = str(a.get("surface_form", ""))
        if rid and sf:
            root_allomorph_map.setdefault(rid, []).append(sf)

    pending_roots = [r for r in master.get("roots", []) if not is_item_zh_complete(r)]
    pending_affixes = [af for af in master.get("affixes", []) if not is_item_zh_complete(af)]

    estimate = estimate_enrichment_cost(
        len(pending_roots),
        len(pending_affixes),
        batch_size=batch_size,
        provider=provider,
        model=model,
    )

    stats: dict[str, Any] = {
        "total_roots": len(master.get("roots", [])),
        "total_affixes": len(master.get("affixes", [])),
        "resumed_from_checkpoint": resumed_count,
        "already_complete_roots": len(master.get("roots", [])) - len(pending_roots),
        "already_complete_affixes": len(master.get("affixes", [])) - len(pending_affixes),
        "pending_roots": len(pending_roots),
        "pending_affixes": len(pending_affixes),
        "enriched_roots": 0,
        "enriched_affixes": 0,
        "failed_ids": [],
        "batches_run": 0,
        "dry_run": dry_run,
        **estimate,
    }

    if dry_run or (not pending_roots and not pending_affixes):
        if not dry_run and output_path is not None and not output_path.exists():
            save_root_master(output_path, master)
        return stats

    if ai_batch_fn is None:
        if provider == "gemini":
            ai_batch_fn = make_gemini_batch_fn(
                api_key=api_key, api_base=api_base, model=model, timeout_sec=timeout_sec
            )
        elif provider == "openai":
            ai_batch_fn = make_openai_batch_fn(
                api_key=api_key, api_base=api_base, model=model, timeout_sec=timeout_sec
            )
        else:
            raise ValueError(f"Unsupported provider: {provider!r} (expected 'openai' or 'gemini')")

    convert_zh = _make_robust_s2twp_converter()

    def _run_group(items: list[dict[str, Any]], item_kind: str) -> int:
        id_key = "root_id" if item_kind == "root" else "affix_id"
        enriched = 0
        for start in range(0, len(items), batch_size):
            chunk = items[start : start + batch_size]
            remaining_by_id: dict[str, dict[str, Any]] = {str(it[id_key]): it for it in chunk}

            for attempt in range(1, max_retries + 1):
                if not remaining_by_id:
                    break
                payload: list[dict[str, Any]] = []
                for iid, it in remaining_by_id.items():
                    if item_kind == "root":
                        payload.append(
                            {
                                "id": iid,
                                "root_id": iid,
                                "canonical_form": it["canonical_form"],
                                "origin": it.get("origin", ""),
                                "meaning_en": it.get("meaning_en", ""),
                                "etymology_note": it.get("etymology_note", ""),
                                "allomorphs": root_allomorph_map.get(iid, [it["canonical_form"]]),
                            }
                        )
                    else:
                        payload.append(
                            {
                                "id": iid,
                                "affix_id": iid,
                                "kind": it.get("kind", ""),
                                "canonical_form": it["canonical_form"],
                                "surface_forms": it.get("surface_forms", []),
                                "origin": it.get("origin", ""),
                                "meaning_en": it.get("meaning_en", ""),
                            }
                        )

                stats["batches_run"] += 1
                try:
                    raw_results = ai_batch_fn(payload, item_kind)
                except Exception:
                    if attempt < max_retries and retry_delay_sec > 0:
                        time.sleep(retry_delay_sec * (2 ** (attempt - 1)))
                    continue

                if not isinstance(raw_results, list):
                    if attempt < max_retries and retry_delay_sec > 0:
                        time.sleep(retry_delay_sec * (2 ** (attempt - 1)))
                    continue

                batch_updated = False
                for res in raw_results:
                    parsed = _normalize_and_validate_ai_item(res, convert_zh)
                    if parsed is None:
                        continue
                    res_id, fields = parsed
                    target = remaining_by_id.pop(res_id, None)
                    if target is not None:
                        target["core_meaning_zh"] = fields["core_meaning_zh"]
                        target["all_meanings_zh"] = fields["all_meanings_zh"]
                        target["explanation_zh"] = fields["explanation_zh"]
                        enriched += 1
                        batch_updated = True

                if batch_updated and output_path is not None:
                    save_root_master(output_path, master)

                if remaining_by_id and attempt < max_retries and retry_delay_sec > 0:
                    time.sleep(retry_delay_sec * (2 ** (attempt - 1)))

            for leftover_id in sorted(remaining_by_id.keys()):
                stats["failed_ids"].append(leftover_id)

        return enriched

    stats["enriched_roots"] = _run_group(pending_roots, "root")
    stats["enriched_affixes"] = _run_group(pending_affixes, "affix")

    if output_path is not None:
        save_root_master(output_path, master)

    return stats


# ---------------------------------------------------------------------------
# CLI Entrypoint
# ---------------------------------------------------------------------------


def _build_arg_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        description="Build and enrich Glossa's offline word-root & affix master table (root_master.json)."
    )
    parser.add_argument(
        "--output",
        type=Path,
        default=DEFAULT_ROOT_MASTER_PATH,
        help=f"Output root_master.json path (default: {DEFAULT_ROOT_MASTER_PATH})",
    )
    parser.add_argument(
        "--morphemes-json",
        type=Path,
        default=None,
        help="Path to a local morphemes.json file (skips download/cache lookup).",
    )
    parser.add_argument(
        "--cache-path",
        type=Path,
        default=DEFAULT_CACHE_PATH,
        help=f"Local cache path for downloaded morphemes.json (default: {DEFAULT_CACHE_PATH})",
    )
    parser.add_argument(
        "--force-download",
        action="store_true",
        help="Re-download morphemes.json even if cached.",
    )
    parser.add_argument(
        "--parse-only",
        action="store_true",
        help="Parse morphemes.json + curated supplements into output without calling AI.",
    )
    parser.add_argument(
        "--enrich-zh",
        action="store_true",
        help="Batch-enrich pending roots & affixes with Taiwan Traditional Chinese via AI.",
    )
    parser.add_argument(
        "--provider",
        choices=("openai", "gemini"),
        default="openai",
        help="AI provider for --enrich-zh (default: openai).",
    )
    parser.add_argument(
        "--model",
        type=str,
        default=None,
        help="Model name override (default: gpt-4o-mini for openai, gemini-2.5-flash for gemini).",
    )
    parser.add_argument(
        "--api-base",
        type=str,
        default=None,
        help="Custom API base URL for OpenAI-compatible or Gemini endpoint.",
    )
    parser.add_argument(
        "--batch-size",
        type=int,
        default=25,
        help="Number of items per AI enrichment batch (default: 25).",
    )
    parser.add_argument(
        "--max-retries",
        type=int,
        default=3,
        help="Max retry attempts per batch (default: 3).",
    )
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="Show pending counts, estimated tokens, and USD cost without calling AI or writing.",
    )
    parser.add_argument(
        "--validate",
        action="store_true",
        help="Validate master table structure and zh-TW quality against morpheme_contract.py.",
    )
    return parser


def main(argv: list[str] | None = None) -> int:
    parser = _build_arg_parser()
    args = parser.parse_args(argv)

    # Pure validation on existing file
    if args.validate and not args.parse_only and not args.enrich_zh and not args.dry_run:
        if not args.output.exists():
            print(f"ERROR: Master file not found: {args.output}", file=sys.stderr)
            return 1
        master = load_root_master(args.output)
        errors = validate_master_data(master, check_zh=True)
        counts = count_master_stats(master)
        print(json.dumps(counts, ensure_ascii=False, indent=2))
        if errors:
            print(f"Validation FAILED ({len(errors)} errors):", file=sys.stderr)
            for err in errors[:20]:
                print(f"  - {err}", file=sys.stderr)
            return 1
        print("Validation PASSED (0 errors).")
        return 0

    # Load or build master table
    if args.morphemes_json is not None or args.parse_only or not args.output.exists():
        source_path = (
            args.morphemes_json
            if args.morphemes_json is not None
            else ensure_morphemes_json(args.cache_path, force_download=args.force_download)
        )
        raw_morphemes = json.loads(source_path.read_text(encoding="utf-8"))
        master = build_master_from_morphemes(raw_morphemes)
        if args.output.exists() and not args.parse_only:
            merge_existing_zh_progress(master, load_root_master(args.output))
    else:
        master = load_root_master(args.output)

    counts = count_master_stats(master)

    if args.dry_run:
        est = estimate_enrichment_cost(
            counts["roots_zh_pending"],
            counts["affixes_zh_pending"],
            batch_size=args.batch_size,
            provider=args.provider,
            model=args.model,
        )
        summary = {"counts": counts, "dry_run_estimate": est}
        print(json.dumps(summary, ensure_ascii=False, indent=2))
        return 0

    if args.enrich_zh:
        enrich_stats = enrich_master_zh(
            master,
            output_path=args.output,
            provider=args.provider,
            model=args.model,
            api_base=args.api_base,
            batch_size=args.batch_size,
            max_retries=args.max_retries,
            dry_run=False,
        )
        print(json.dumps(enrich_stats, ensure_ascii=False, indent=2))
        if enrich_stats["failed_ids"]:
            print(
                f"WARNING: {len(enrich_stats['failed_ids'])} items failed zh-TW enrichment.",
                file=sys.stderr,
            )
    else:
        save_root_master(args.output, master)
        print(json.dumps(counts, ensure_ascii=False, indent=2))

    if args.validate:
        check_zh = bool(args.enrich_zh)
        errors = validate_master_data(master, check_zh=check_zh)
        if errors:
            print(f"Validation FAILED ({len(errors)} errors):", file=sys.stderr)
            for err in errors[:20]:
                print(f"  - {err}", file=sys.stderr)
            return 1
        mode_note = "full zh-TW" if check_zh else "structural (pre-enrichment)"
        print(f"Validation PASSED ({mode_note}, 0 errors).")

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
