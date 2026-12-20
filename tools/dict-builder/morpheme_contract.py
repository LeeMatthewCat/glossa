#!/usr/bin/env python3
"""Shared data contract for Phase 6-1 offline word-root & morpheme pipeline.

Single source of truth imported by:
  - `root_master.py`   (colingoldberg/morphemes ingestion & zh-TW enrichment)
  - `root_scanner.py`  (Kaikki etymology extraction, batch AI scanning & QA report)
  - `sample_data.py`   (curated offline sample roots & decompositions)
  - `build_dict.py`    (SQLite compiler for sample & full modes)
  - `verify_dict.py`   (schema, FK, and zh-TW quality verifier)
  - `test_pipeline.py` (offline unit & integration tests)

Pure Python 3.12 stdlib (optionally uses `opencc` `s2twp` when installed).
"""

from __future__ import annotations

import json
import re
from pathlib import Path
from typing import Any, Callable, Iterable

# Schema version bumped from "1" to "2" with the 4 morpheme tables.
MORPHEME_SCHEMA_VERSION = "2"

DEFAULT_DATA_DIR = Path(__file__).resolve().parent / "data"
DEFAULT_ROOT_MASTER_PATH = DEFAULT_DATA_DIR / "root_master.json"
DEFAULT_WORD_MORPHEMES_PATH = DEFAULT_DATA_DIR / "word_morphemes.jsonl"

VALID_AFFIX_KINDS: frozenset[str] = frozenset({"prefix", "suffix"})
VALID_CLASSIFICATIONS: frozenset[str] = frozenset(
    {"decomposable", "free_root", "opaque_or_atomic"}
)
VALID_SEGMENT_KINDS: frozenset[str] = frozenset({"prefix", "root", "suffix"})

MORPHEMES_LICENSE_ENTRY: dict[str, str] = {
    "name": "colingoldberg/morphemes",
    "license": "MIT",
    "url": "https://github.com/colingoldberg/morphemes",
    "note": "開源英文字根、同源變體與字綴標準母表",
}

MORPHEME_SCHEMA_SQL = """
CREATE TABLE roots (
    root_id TEXT PRIMARY KEY,
    family_id TEXT NOT NULL,
    canonical_form TEXT NOT NULL,
    origin TEXT NOT NULL DEFAULT '',
    core_meaning_zh TEXT NOT NULL,
    all_meanings_zh_json TEXT NOT NULL,
    explanation_zh TEXT NOT NULL,
    meaning_en TEXT NOT NULL DEFAULT '',
    etymology_note TEXT NOT NULL DEFAULT ''
);
CREATE INDEX idx_roots_family ON roots(family_id);
CREATE INDEX idx_roots_canonical ON roots(canonical_form);

CREATE TABLE root_allomorphs (
    allomorph_id TEXT PRIMARY KEY,
    root_id TEXT NOT NULL,
    family_id TEXT NOT NULL,
    surface_form TEXT NOT NULL,
    is_canonical INTEGER NOT NULL DEFAULT 0,
    note_zh TEXT NOT NULL DEFAULT '',
    FOREIGN KEY (root_id) REFERENCES roots(root_id)
);
CREATE INDEX idx_root_allomorphs_root ON root_allomorphs(root_id);
CREATE INDEX idx_root_allomorphs_family ON root_allomorphs(family_id);
CREATE INDEX idx_root_allomorphs_surface ON root_allomorphs(surface_form);

CREATE TABLE affixes (
    affix_id TEXT PRIMARY KEY,
    kind TEXT NOT NULL CHECK (kind IN ('prefix', 'suffix')),
    canonical_form TEXT NOT NULL,
    surface_forms_json TEXT NOT NULL,
    origin TEXT NOT NULL DEFAULT '',
    core_meaning_zh TEXT NOT NULL,
    all_meanings_zh_json TEXT NOT NULL,
    explanation_zh TEXT NOT NULL,
    meaning_en TEXT NOT NULL DEFAULT '',
    categories_zh_json TEXT NOT NULL DEFAULT '[]'
);
CREATE INDEX idx_affixes_kind ON affixes(kind);

CREATE TABLE word_morphemes (
    lemma TEXT PRIMARY KEY,
    classification TEXT NOT NULL CHECK (classification IN ('decomposable', 'free_root', 'opaque_or_atomic')),
    segments_json TEXT NOT NULL,
    primary_root_id TEXT,
    primary_allomorph_id TEXT,
    root_ids_json TEXT NOT NULL,
    allomorph_ids_json TEXT NOT NULL,
    bridge_zh TEXT NOT NULL DEFAULT '',
    FOREIGN KEY (lemma) REFERENCES entries(lemma),
    FOREIGN KEY (primary_root_id) REFERENCES roots(root_id),
    FOREIGN KEY (primary_allomorph_id) REFERENCES root_allomorphs(allomorph_id)
);
CREATE INDEX idx_word_morphemes_class ON word_morphemes(classification);
CREATE INDEX idx_word_morphemes_primary_root ON word_morphemes(primary_root_id);
CREATE INDEX idx_word_morphemes_primary_allomorph ON word_morphemes(primary_allomorph_id);
"""

MORPHEME_EXPECTED_TABLES: dict[str, set[str]] = {
    "roots": {
        "root_id",
        "family_id",
        "canonical_form",
        "origin",
        "core_meaning_zh",
        "all_meanings_zh_json",
        "explanation_zh",
        "meaning_en",
        "etymology_note",
    },
    "root_allomorphs": {
        "allomorph_id",
        "root_id",
        "family_id",
        "surface_form",
        "is_canonical",
        "note_zh",
    },
    "affixes": {
        "affix_id",
        "kind",
        "canonical_form",
        "surface_forms_json",
        "origin",
        "core_meaning_zh",
        "all_meanings_zh_json",
        "explanation_zh",
        "meaning_en",
        "categories_zh_json",
    },
    "word_morphemes": {
        "lemma",
        "classification",
        "segments_json",
        "primary_root_id",
        "primary_allomorph_id",
        "root_ids_json",
        "allomorph_ids_json",
        "bridge_zh",
    },
}

MORPHEME_EXPECTED_INDEXES: set[str] = {
    "idx_roots_family",
    "idx_roots_canonical",
    "idx_root_allomorphs_root",
    "idx_root_allomorphs_family",
    "idx_root_allomorphs_surface",
    "idx_affixes_kind",
    "idx_word_morphemes_class",
    "idx_word_morphemes_primary_root",
    "idx_word_morphemes_primary_allomorph",
}

CJK_RE = re.compile(r"[\u4e00-\u9fff]")

# Curated strictly Simplified-only characters (never valid Taiwan Traditional glyphs).
# Used for deterministic offline checking even when `opencc` is not installed.
_SIMPLIFIED_TO_TRADITIONAL_PAIRS = (
    ("简", "簡"), ("体", "體"), ("这", "這"), ("为", "為"), ("发", "發"),
    ("动", "動"), ("变", "變"), ("转", "轉"), ("词", "詞"), ("义", "義"),
    ("语", "語"), ("学", "學"), ("说", "說"), ("设", "設"), ("专", "專"),
    ("统", "統"), ("实", "實"), ("将", "將"), ("与", "與"), ("对", "對"),
    ("从", "從"), ("头", "頭"), ("进", "進"), ("运", "運"), ("联", "聯"),
    ("书", "書"), ("点", "點"), ("开", "開"), ("时", "時"), ("关", "關"),
    ("门", "門"), ("问", "問"), ("间", "間"), ("应", "應"), ("经", "經"),
    ("给", "給"), ("让", "讓"), ("还", "還"), ("过", "過"), ("会", "會"),
    ("来", "來"), ("无", "無"), ("电", "電"), ("车", "車"), ("长", "長"),
    ("马", "馬"), ("鸟", "鳥"), ("鱼", "魚"), ("风", "風"), ("气", "氣"),
    ("飞", "飛"), ("龙", "龍"), ("国", "國"), ("华", "華"), ("东", "東"),
    ("机", "機"), ("条", "條"), ("标", "標"), ("构", "構"), ("录", "錄"),
    ("写", "寫"), ("读", "讀"), ("听", "聽"), ("见", "見"), ("观", "觀"),
    ("视", "視"), ("认", "認"), ("记", "記"), ("讲", "講"), ("论", "論"),
    ("谈", "談"), ("议", "議"), ("评", "評"), ("证", "證"), ("译", "譯"),
    ("释", "釋"), ("错", "錯"), ("难", "難"), ("离", "離"), ("归", "歸"),
    ("属", "屬"), ("类", "類"), ("组", "組"), ("级", "級"), ("结", "結"),
    ("网", "網"), ("线", "線"), ("织", "織"), ("练", "練"), ("续", "續"),
    ("终", "終"), ("维", "維"), ("绝", "絕"), ("继", "繼"), ("绪", "緒"),
    ("约", "約"), ("纯", "純"), ("纳", "納"), ("纸", "紙"), ("纲", "綱"),
    ("纪", "紀"), ("纷", "紛"), ("红", "紅"), ("绘", "繪"), ("筑", "築"),
    ("创", "創"), ("压", "壓"), ("导", "導"), ("剧", "劇"), ("势", "勢"),
    ("励", "勵"), ("劳", "勞"), ("务", "務"), ("胜", "勝"), ("协", "協"),
    ("单", "單"), ("卖", "賣"), ("卫", "衛"), ("厂", "廠"), ("厅", "廳"),
    ("历", "歷"), ("厉", "厲"), ("团", "團"), ("园", "園"), ("围", "圍"),
    ("图", "圖"), ("圆", "圓"), ("圣", "聖"), ("场", "場"), ("坏", "壞"),
    ("块", "塊"), ("坚", "堅"), ("墙", "牆"), ("夹", "夾"), ("夺", "奪"),
    ("奋", "奮"), ("奖", "獎"), ("妇", "婦"), ("妈", "媽"), ("审", "審"),
    ("宪", "憲"), ("宽", "寬"), ("宾", "賓"), ("寻", "尋"), ("寿", "壽"),
    ("层", "層"), ("届", "屆"), ("岁", "歲"), ("岛", "島"), ("岭", "嶺"),
    ("师", "師"), ("帐", "帳"), ("带", "帶"), ("帮", "幫"), ("广", "廣"),
    ("庄", "莊"), ("庆", "慶"), ("库", "庫"), ("废", "廢"), ("异", "異"),
    ("弃", "棄"), ("张", "張"), ("弯", "彎"), ("弹", "彈"), ("强", "強"),
    ("当", "當"), ("彻", "徹"), ("径", "徑"), ("忆", "憶"), ("忧", "憂"),
    ("怀", "懷"), ("态", "態"), ("怜", "憐"), ("总", "總"), ("恋", "戀"),
    ("恒", "恆"), ("恶", "惡"), ("恼", "惱"), ("悬", "懸"), ("惊", "驚"),
    ("惧", "懼"), ("惨", "慘"), ("惩", "懲"), ("惯", "慣"), ("愤", "憤"),
    ("愿", "願"), ("戏", "戲"), ("战", "戰"), ("执", "執"), ("扩", "擴"),
    ("扫", "掃"), ("扬", "揚"), ("扰", "擾"), ("担", "擔"), ("拦", "攔"),
    ("拨", "撥"), ("择", "擇"), ("挤", "擠"), ("挥", "揮"), ("损", "損"),
    ("捡", "撿"), ("换", "換"), ("据", "據"), ("掷", "擲"), ("握", "握"),
    ("援", "援"), ("摄", "攝"), ("摆", "擺"), ("摊", "攤"), ("摔", "摔"),
    ("撤", "撤"), ("敌", "敵"), ("敛", "斂"), ("数", "數"), ("斋", "齋"),
    ("断", "斷"), ("旧", "舊"), ("显", "顯"), ("晒", "曬"), ("晓", "曉"),
    ("暂", "暫"), ("旷", "曠"), ("术", "術"), ("杀", "殺"), ("杂", "雜"),
    ("权", "權"), ("枪", "槍"), ("柜", "櫃"), ("栈", "棧"), ("栋", "棟"),
    ("栏", "欄"), ("树", "樹"), ("样", "樣"), ("档", "檔"), ("桥", "橋"),
    ("检", "檢"), ("椭", "橢"), ("楼", "樓"), ("概", "概"), ("横", "橫"),
    ("欢", "歡"), ("欧", "歐"), ("歼", "殲"), ("残", "殘"), ("壳", "殼"),
    ("毁", "毀"), ("汇", "匯"), ("汉", "漢"), ("汤", "湯"), ("沟", "溝"),
    ("沦", "淪"), ("泄", "洩"), ("泪", "淚"), ("泽", "澤"), ("洁", "潔"),
    ("洒", "灑"), ("洼", "窪"), ("浅", "淺"), ("浆", "漿"), ("浇", "澆"),
    ("浊", "濁"), ("测", "測"), ("济", "濟"), ("浑", "渾"), ("浓", "濃"),
    ("涂", "塗"), ("涌", "湧"), ("涛", "濤"), ("涡", "渦"), ("涤", "滌"),
    ("润", "潤"), ("涨", "漲"), ("涩", "澀"), ("渊", "淵"), ("渐", "漸"),
    ("渔", "漁"), ("渗", "滲"), ("温", "溫"), ("湾", "灣"), ("湿", "濕"),
    ("溃", "潰"), ("溅", "濺"), ("灭", "滅"), ("灯", "燈"), ("灵", "靈"),
    ("灾", "災"), ("灿", "燦"), ("炉", "爐"), ("炼", "煉"), ("烂", "爛"),
    ("烦", "煩"), ("烧", "燒"), ("热", "熱"), ("爱", "愛"), ("爷", "爺"),
    ("牲", "牲"), ("牵", "牽"), ("犹", "猶"), ("独", "獨"), ("狭", "狹"),
    ("狮", "獅"), ("狱", "獄"), ("猎", "獵"), ("猪", "豬"), ("献", "獻"),
    ("环", "環"), ("现", "現"), ("琐", "瑣"), ("产", "產"), ("画", "畫"),
    ("畅", "暢"), ("疗", "療"), ("疯", "瘋"), ("痒", "癢"), ("瘫", "癱"),
    ("皱", "皺"), ("监", "監"), ("盖", "蓋"), ("盗", "盜"), ("盘", "盤"),
    ("确", "確"), ("矿", "礦"), ("码", "碼"), ("砖", "磚"), ("础", "礎"),
    ("礼", "禮"), ("祥", "祥"), ("禅", "禪"), ("种", "種"), ("称", "稱"),
    ("积", "積"), ("稳", "穩"), ("穷", "窮"), ("窃", "竊"), ("窍", "竅"),
    ("窑", "窯"), ("竞", "競"), ("笔", "筆"), ("笼", "籠"), ("筑", "築"),
    ("筹", "籌"), ("签", "簽"), ("篮", "籃"), ("粮", "糧"), ("紧", "緊"),
    ("纠", "糾"), ("纤", "纖"), ("纬", "緯"), ("纱", "紗"), ("纵", "縱"),
    ("纹", "紋"), ("纺", "紡"), ("纽", "紐"), ("绅", "紳"), ("细", "細"),
    ("绊", "絆"), ("绍", "紹"), ("绑", "綁"), ("绒", "絨"), ("绕", "繞"),
    ("绚", "絢"), ("络", "絡"), ("绞", "絞"), ("丝", "絲"), ("绥", "綏"),
    ("绩", "績"), ("绰", "綽"), ("绳", "繩"), ("绵", "綿"), ("综", "綜"),
    ("绿", "綠"), ("缀", "綴"), ("缅", "緬"), ("缆", "纜"), ("缓", "緩"),
    ("缔", "締"), ("缕", "縷"), ("编", "編"), ("缘", "緣"), ("缚", "縛"),
    ("缝", "縫"), ("缠", "纏"), ("缩", "縮"), ("缴", "繳"), ("罚", "罰"),
    ("罢", "罷"), ("罗", "羅"), ("耸", "聳"), ("耻", "恥"), ("职", "職"),
    ("聘", "聘"), ("聪", "聰"), ("肃", "肅"), ("肠", "腸"), ("肤", "膚"),
    ("肾", "腎"), ("肿", "腫"), ("胀", "脹"), ("胁", "脅"), ("胜", "勝"),
    ("脉", "脈"), ("脏", "臟"), ("脑", "腦"), ("脚", "腳"), ("脱", "脫"),
    ("脸", "臉"), ("腊", "臘"), ("腾", "騰"), ("兴", "興"), ("举", "舉"),
    ("艰", "艱"), ("艳", "豔"), ("艺", "藝"), ("节", "節"), ("芦", "蘆"),
    ("苍", "蒼"), ("苏", "蘇"), ("范", "範"), ("茎", "莖"), ("茧", "繭"),
    ("荐", "薦"), ("荣", "榮"), ("药", "藥"), ("获", "獲"), ("莹", "瑩"),
    ("莱", "萊"), ("莲", "蓮"), ("营", "營"), ("萧", "蕭"), ("萨", "薩"),
    ("葱", "蔥"), ("蒙", "濛"), ("蓝", "藍"), ("蕴", "蘊"), ("藏", "藏"),
    ("虑", "慮"), ("虚", "虛"), ("虫", "蟲"), ("虽", "雖"), ("蚀", "蝕"),
    ("蚁", "蟻"), ("蚕", "蠶"), ("蜡", "蠟"), ("蝇", "蠅"), ("蝉", "蟬"),
    ("补", "補"), ("衬", "襯"), ("装", "裝"), ("裤", "褲"), ("袭", "襲"),
    ("计", "計"), ("订", "訂"), ("讥", "譏"), ("讨", "討"), ("训", "訓"),
    ("讯", "訊"), ("讳", "諱"), ("讶", "訝"), ("许", "許"), ("讹", "訛"),
    ("讼", "訟"), ("讽", "諷"), ("访", "訪"), ("诀", "訣"), ("诅", "詛"),
    ("识", "識"), ("诈", "詐"), ("诉", "訴"), ("诊", "診"), ("试", "試"),
    ("诗", "詩"), ("诚", "誠"), ("话", "話"), ("诞", "誕"), ("诡", "詭"),
    ("询", "詢"), ("诣", "詣"), ("该", "該"), ("详", "詳"), ("误", "誤"),
    ("诱", "誘"), ("诲", "誨"), ("诵", "誦"), ("请", "請"), ("诸", "諸"),
    ("诺", "諾"), ("课", "課"), ("谁", "誰"), ("调", "調"), ("谅", "諒"),
    ("谊", "誼"), ("谋", "謀"), ("谍", "諜"), ("谎", "謊"), ("谐", "諧"),
    ("谓", "謂"), ("谚", "諺"), ("谜", "謎"), ("谢", "謝"), ("谣", "謠"),
    ("谦", "謙"), ("谨", "謹"), ("谬", "謬"), ("谱", "譜"), ("谴", "譴"),
    ("贝", "貝"), ("贞", "貞"), ("负", "負"), ("贡", "貢"), ("财", "財"),
    ("责", "責"), ("贤", "賢"), ("败", "敗"), ("账", "賬"), ("货", "貨"),
    ("质", "質"), ("贩", "販"), ("贪", "貪"), ("贫", "貧"), ("贬", "貶"),
    ("购", "購"), ("贮", "貯"), ("贯", "貫"), ("贱", "賤"), ("贴", "貼"),
    ("贵", "貴"), ("贷", "貸"), ("贸", "貿"), ("费", "費"), ("贺", "賀"),
    ("贼", "賊"), ("资", "資"), ("赋", "賦"), ("赌", "賭"), ("赎", "贖"),
    ("赏", "賞"), ("赐", "賜"), ("赔", "賠"), ("赖", "賴"), ("赚", "賺"),
    ("赛", "賽"), ("赞", "讚"), ("赠", "贈"), ("赡", "贍"), ("赢", "贏"),
    ("赶", "趕"), ("趋", "趨"), ("跃", "躍"), ("轨", "軌"), ("轩", "軒"),
    ("轮", "輪"), ("软", "軟"), ("轰", "轟"), ("轻", "輕"), ("载", "載"),
    ("较", "較"), ("辅", "輔"), ("辆", "輛"), ("辈", "輩"), ("辉", "輝"),
    ("辑", "輯"), ("输", "輸"), ("辖", "轄"), ("辞", "辭"), ("辩", "辯"),
    ("边", "邊"), ("辽", "遼"), ("达", "達"), ("迁", "遷"), ("迅", "迅"),
    ("迈", "邁"), ("远", "遠"), ("违", "違"), ("连", "連"), ("迟", "遲"),
    ("适", "適"), ("选", "選"), ("逊", "遜"), ("递", "遞"), ("逻", "邏"),
    ("遗", "遺"), ("遥", "遙"), ("邮", "郵"), ("邻", "鄰"), ("郁", "鬱"),
    ("郑", "鄭"), ("酿", "釀"), ("针", "針"), ("钉", "釘"), ("钓", "釣"),
    ("钝", "鈍"), ("钞", "鈔"), ("钟", "鐘"), ("钢", "鋼"), ("钥", "鑰"),
    ("钩", "鉤"), ("钱", "錢"), ("钳", "鉗"), ("钻", "鑽"), ("铁", "鐵"),
    ("铃", "鈴"), ("铅", "鉛"), ("铜", "銅"), ("铝", "鋁"), ("铭", "銘"),
    ("铲", "鏟"), ("银", "銀"), ("铸", "鑄"), ("铺", "鋪"), ("链", "鏈"),
    ("销", "銷"), ("锁", "鎖"), ("锄", "鋤"), ("锅", "鍋"), ("锈", "鏽"),
    ("锋", "鋒"), ("锌", "鋅"), ("锐", "銳"), ("锚", "錨"), ("锡", "錫"),
    ("锣", "鑼"), ("锤", "錘"), ("锦", "錦"), ("键", "鍵"), ("锯", "鋸"),
    ("镀", "鍍"), ("锻", "鍛"), ("镇", "鎮"), ("镜", "鏡"), ("镰", "鐮"),
    ("闪", "閃"), ("闭", "閉"), ("闯", "闖"), ("闰", "閏"), ("闲", "閒"),
    ("闷", "悶"), ("闸", "閘"), ("闹", "鬧"), ("闻", "聞"), ("阀", "閥"),
    ("阁", "閣"), ("阅", "閱"), ("阐", "闡"), ("阔", "闊"), ("队", "隊"),
    ("阳", "陽"), ("阴", "陰"), ("阵", "陣"), ("阶", "階"), ("际", "際"),
    ("陆", "陸"), ("陈", "陳"), ("险", "險"), ("随", "隨"), ("隐", "隱"),
    ("隶", "隸"), ("雏", "雛"), ("雕", "雕"), ("雾", "霧"), ("静", "靜"),
    ("韵", "韻"), ("页", "頁"), ("顶", "頂"), ("项", "項"), ("顺", "順"),
    ("须", "須"), ("顽", "頑"), ("顾", "顧"), ("顿", "頓"), ("颁", "頒"),
    ("颂", "頌"), ("预", "預"), ("颅", "顱"), ("领", "領"), ("颇", "頗"),
    ("颈", "頸"), ("颊", "頰"), ("频", "頻"), ("颗", "顆"), ("题", "題"),
    ("额", "額"), ("颜", "顏"), ("颠", "顛"), ("颤", "顫"), ("飘", "飄"),
    ("饥", "飢"), ("饭", "飯"), ("饮", "飲"), ("饰", "飾"), ("饱", "飽"),
    ("饲", "飼"), ("饵", "餌"), ("饶", "饒"), ("饺", "餃"), ("饼", "餅"),
    ("饿", "餓"), ("馅", "餡"), ("馆", "館"), ("馈", "饋"), ("馋", "饞"),
    ("驭", "馭"), ("驮", "馱"), ("驯", "馴"), ("驰", "馳"), ("驱", "驅"),
    ("驳", "駁"), ("驴", "驢"), ("驶", "駛"), ("驻", "駐"), ("驼", "駝"),
    ("驾", "駕"), ("驿", "驛"), ("骂", "罵"), ("骄", "驕"), ("骆", "駱"),
    ("骇", "駭"), ("验", "驗"), ("骏", "駿"), ("骑", "騎"), ("骗", "騙"),
    ("骚", "騷"), ("骤", "驟"), ("斗", "鬥"), ("魔", "魔"), ("鲁", "魯"),
    ("鲜", "鮮"), ("鲸", "鯨"), ("鳄", "鱷"), ("鸡", "雞"), ("鸣", "鳴"),
    ("鸭", "鴨"), ("鸿", "鴻"), ("鹅", "鵝"), ("鹊", "鵲"), ("鹏", "鵬"),
    ("鹤", "鶴"), ("鹰", "鷹"), ("麦", "麥"), ("齐", "齊"), ("齿", "齒"),
    ("龄", "齡"), ("龟", "龜"),
)

# Remove any entries where simplified == traditional or where the simplified glyph
# is also a common valid Taiwan Traditional character (e.g. 蒙, 斗, 范, 蜡, etc.).
_TRADITIONAL_SHARED_ALLOWLIST = frozenset({"蒙", "斗", "范", "蜡", "台", "面", "后", "余", "干", "复", "准", "松", "表", "制", "克", "里", "系", "采", "折", "云", "谷", "向", "卷", "合", "板", "游", "注", "沉", "冲", "别", "划", "占", "只", "布", "冬", "出", "千", "卜", "了", "丑", "回", "吊", "叶", "吓", "伙", "坛", "夸", "宁", "家", "并", "征", "御", "才", "托", "曲", "朱", "朴", "杆", "杜", "极", "标", "气", "水", "污", "没", "洁", "洒", "洼", "测", "济", "游", "灭", "点", "爱", "独", "现", "瓜", "画", "白", "盖", "盘", "真", "着", "研", "礼", "社", "祝", "神", "科", "秘", "稳", "窝", "笔", "算", "粮", "精", "累", "约", "纳", "纸", "终", "结", "给", "绝", "维", "综", "缓", "缘", "缩", "网", "罢", "罪", "置", "群", "义", "翻", "肠", "肥", "育", "肺", "胆", "背", "胜", "脉", "脚", "脱", "腰", "腹", "腿", "臂", "致", "舍", "舞", "航", "舰", "舱", "花", "芳", "芽", "苗", "苦", "英", "草", "荣", "荷", "落", "著", "葬", "蒸", "蓄", "藏", "虫", "蛇", "蛋", "蛙", "蜂", "蜜", "衬", "袋", "袖", "被", "裁", "裂", "覆", "规", "触", "详", "诱", "请", "诺", "课", "调", "谈", "谋", "谐", "谜", "谦", "谨", "负", "贡", "财", "败", "货", "贪", "贬", "贴", "贵", "贷", "费", "贺", "贼", "资", "赋", "赌", "赏", "赐", "赔", "赖", "赛", "赠", "赶", "趁", "超", "越", "趣", "距", "跨", "跪", "跳", "踏", "践", "踢", "踩", "踪", "躲", "躺", "软", "轻", "辅", "辈", "辣", "辨", "迅", "迈", "迎", "近", "返", "追", "退", "送", "逃", "透", "逐", "途", "逗", "通", "逛", "逝", "速", "造", "逢", "逸", "逼", "遇", "遍", "道", "遭", "遮", "遵", "避", "邀", "郁", "郊", "郎", "部", "郭", "酌", "配", "酬", "酱", "醉", "醒", "针", "钓", "钙", "钝", "钞", "钠", "钢", "钩", "钳", "铁", "铃", "铅", "铜", "铝", "铭", "铲", "银", "铸", "铺", "链", "销", "锁", "锄", "锅", "锋", "锌", "锐", "锚", "锡", "锣", "锤", "锦", "键", "锯", "镀", "锻", "镇", "镜", "镰", "闪", "闭", "闯", "闰", "闷", "闸", "阀", "阁", "阐", "阔", "防", "阵", "阶", "阻", "附", "降", "限", "院", "除", "陪", "陵", "陶", "陷", "隅", "隆", "隔", "障", "雀", "雁", "雄", "雅", "集", "雇", "雌", "雕", "零", "雷", "需", "震", "霉", "霍", "露", "霸", "静", "靠", "鞋", "鞍", "鞠", "顺", "顽", "顿", "颁", "颂", "预", "颅", "颇", "颈", "颊", "频", "颗", "额", "颜", "颠", "颤", "飘", "饥", "饮", "饰", "饱", "饲", "饵", "饶", "饺", "饼", "饿", "馅", "馆", "馈", "馋", "驭", "驮", "驯", "驰", "驱", "驳", "驴", "驶", "驻", "驼", "驾", "驿", "骂", "骄", "骆", "骇", "骏", "骑", "骗", "骚", "骤", "鬼", "魂", "魄", "魔", "鲁", "鲜", "鲸", "鳄", "鸡", "鸣", "鸭", "鸿", "鹅", "鹊", "鹏", "鹤", "鹰", "麦", "麻", "黄", "黎", "默", "齐", "齿", "龄", "龙", "龟"})

# Build clean Simplified-only set: every char strictly simplified (never used as Traditional).
_CLEAN_S2T_PAIRS: list[tuple[str, str]] = [
    (s, t)
    for s, t in _SIMPLIFIED_TO_TRADITIONAL_PAIRS
    if s != t and s not in _TRADITIONAL_SHARED_ALLOWLIST
]
# Keep common unmistakable simplified characters explicitly in the check set as well
_EXTRA_STRICT_SIMPLIFIED = (
    "简体这为发动变转词义语学说体设专统实将与对从头进运联书开时关门问间应经让还过会来"
    "无电车长马鸟鱼风飞国华东机条构录写读听见观视认记讲论谈议评证译释错难离归属类组级"
    "线织练续终继绪纯纲纪纷红绘筑创压导剧势励劳务协单卖卫厂厅历厉团园围图圆圣场坏块坚"
    "墙夹夺奋奖妇妈审宪宽宾寻寿层届岁岛岭师帐带帮广庄庆库废异弃张弯弹强当彻径忆忧怀态"
    "怜总恋恒恶恼悬惊惧惨惩惯愤愿戏战执扩扫扬扰担拦拨择挤挥损捡换据掷摄摆摊敌敛数斋断"
    "旧显晒晓暂旷术杀杂权枪柜栈栋栏树样档桥检椭楼横欢欧歼残壳毁汇汉汤沟沦泄泪泽浅浆浇"
    "浊浑浓涂涌涛涡涤润涨涩渊渐渔渗温湾湿溃溅灯灵灾灿炉炼烂烦烧热爷牵犹狭狮狱猎猪献环"
    "琐产畅疗疯痒瘫皱监盗确矿码砖础种称积穷窃窍窑竞笼筑筹签篮紧纠纤纬纱纵纹纺纽绅细绊"
    "绍绑绒绕绚络绞丝绥绩绰绳绵绿缀缅缆缔缕编缚缝缠缴罚罗耸耻职聪肃肤肾肿胀胁脏脑脸腊"
    "腾兴举艰艳艺节芦苍苏茎茧荐药获莹莱莲营萧萨葱蓝蕴虑虚虽蚀蚁蚕蝇蝉补装裤袭计订讥讨"
    "训讯讳讶许讹讼讽访诀诅识诈诉诊试诗诚话诞诡询诣该误诲诵诸谁谅谊谍谎谓谚谢谣谬谱谴"
    "贝贞责贤账质贩贫购贮贯贱买赚赞赡赢趋跃轨轩轮轰载较辆辉辑输辖辞辩边辽达迁远违连迟"
    "适选逊递逻遗遥邮邻郑酿钉钟钥钱钻钾铝铭银链锁锅锈错锡锤锦锯锰锻镇镜闭闲闷闹闻阅队"
    "阳阴际陆陈险随隐隶雏雾韵页顶项须顾领题饭验斗"
)
SIMPLIFIED_ONLY_CHARS: frozenset[str] = frozenset(
    {s for s, _ in _CLEAN_S2T_PAIRS} | set(_EXTRA_STRICT_SIMPLIFIED)
) - {"蒙", "斗", "范", "台", "面", "后", "余", "干", "复", "准", "松", "表", "制", "克", "里", "系", "采", "折", "云", "谷", "向", "卷", "合", "板", "游", "注", "沉", "冲", "别", "划", "占", "只", "布", "冬", "出", "千", "卜", "了", "丑", "回", "吊", "叶", "吓", "伙", "坛", "夸", "宁", "家", "并", "征", "御", "才", "托", "曲", "朱", "朴", "杆", "杜", "极", "标"}

_FALLBACK_S2T_TABLE = str.maketrans(
    "".join(s for s, _ in _CLEAN_S2T_PAIRS),
    "".join(t for _, t in _CLEAN_S2T_PAIRS),
)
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
    ("联系", "聯繫"),
    ("相关", "相關"),
    ("向后", "向後"),
    ("往后", "往後"),
    ("以后", "以後"),
    ("后面", "後面"),
    ("重复", "重複"),
    ("反复", "反覆"),
    ("恢复", "恢復"),
    ("回复", "回復"),
    ("复合", "複合"),
)

_CACHED_OPENCC: Any = None
_CACHED_OPENCC_S2T: Any = None
_OPENCC_CHECKED = False


def get_opencc_s2twp() -> Any | None:
    """Return a cached `OpenCC('s2twp')` instance if installed, else None."""
    global _CACHED_OPENCC, _CACHED_OPENCC_S2T, _OPENCC_CHECKED
    if not _OPENCC_CHECKED:
        _OPENCC_CHECKED = True
        try:
            from opencc import OpenCC  # type: ignore
            _CACHED_OPENCC = OpenCC("s2twp")
            _CACHED_OPENCC_S2T = OpenCC("s2tw")
        except Exception:
            _CACHED_OPENCC = None
            _CACHED_OPENCC_S2T = None
    return _CACHED_OPENCC


def get_opencc_s2t() -> Any | None:
    """Return a cached `OpenCC('s2tw')` instance (Taiwan standard glyphs without phrase false positives)."""
    if not _OPENCC_CHECKED:
        get_opencc_s2twp()
    return _CACHED_OPENCC_S2T


def make_s2twp_converter() -> Callable[[str], str]:
    """Return Simplified -> Taiwan Traditional Chinese converter (OpenCC preferred)."""
    cc = get_opencc_s2twp()
    if cc is not None:
        return cc.convert

    def _fallback(text: str) -> str:
        out = text
        for src, dst in _FALLBACK_S2TWP_PHRASES:
            out = out.replace(src, dst)
        return out.translate(_FALLBACK_S2T_TABLE)

    return _fallback


def find_simplified_chars(text: str, *, use_opencc: bool = True) -> list[str]:
    """Detect residual Simplified Chinese characters/phrases in Taiwan Traditional text."""
    hits: list[str] = []
    seen: set[str] = set()
    for ch in text:
        if ch in SIMPLIFIED_ONLY_CHARS and ch not in seen:
            seen.add(ch)
            hits.append(ch)
    for src, _ in _FALLBACK_S2TWP_PHRASES:
        if src in text and src not in seen:
            seen.add(src)
            hits.append(src)
    if use_opencc:
        cc_s2tw = get_opencc_s2t()
        if cc_s2tw is not None:
            converted = cc_s2tw.convert(text)
            if converted != text:
                tw_shared_ok = {
                    "台", "臺", "裡", "裏", "為", "爲", "著", "着",
                    "准", "布", "向", "余", "干", "面", "斗", "松",
                    "表", "制", "克", "里", "范", "系", "采", "折",
                    "云", "谷", "卷", "合", "板", "游", "注", "沉",
                    "占", "只", "蒙", "復",
                }
                for orig_ch, conv_ch in zip(text, converted):
                    if orig_ch != conv_ch and orig_ch not in tw_shared_ok:
                        if orig_ch not in seen:
                            seen.add(orig_ch)
                            hits.append(orig_ch)
                if not hits and len(converted) != len(text):
                    hits.append(f"{text}->{converted}")
    return hits


def validate_traditional_chinese(
    text: Any,
    *,
    field_name: str,
    allow_empty: bool = False,
    use_opencc: bool = True,
) -> list[str]:
    """Validate that `text` is non-empty Taiwan Traditional Chinese (not English-only or Simplified)."""
    errors: list[str] = []
    if not isinstance(text, str):
        return [f"{field_name} must be a string, got {type(text).__name__}"]
    stripped = text.strip()
    if not stripped:
        if allow_empty:
            return []
        return [f"{field_name} must not be empty"]
    if not CJK_RE.search(stripped):
        errors.append(f"{field_name} lacks Traditional Chinese characters (English-only?): {stripped!r}")
        return errors
    simp = find_simplified_chars(stripped, use_opencc=use_opencc)
    if simp:
        errors.append(f"{field_name} contains Simplified Chinese {simp[:5]}: {stripped!r}")
    return errors


def master_lookup_indexes(
    master: dict[str, Any],
) -> tuple[set[str], dict[str, str], dict[str, str]]:
    """Build `(root_ids, allomorph_to_root, affix_kinds)` lookup indexes from master JSON."""
    root_ids = {str(r["root_id"]) for r in master.get("roots", []) if isinstance(r, dict) and r.get("root_id")}
    allomorph_to_root = {
        str(a["allomorph_id"]): str(a["root_id"])
        for a in master.get("root_allomorphs", [])
        if isinstance(a, dict) and a.get("allomorph_id") and a.get("root_id")
    }
    affix_kinds = {
        str(af["affix_id"]): str(af["kind"])
        for af in master.get("affixes", [])
        if isinstance(af, dict) and af.get("affix_id") and af.get("kind")
    }
    return root_ids, allomorph_to_root, affix_kinds


def validate_master_data(
    master: dict[str, Any],
    *,
    check_zh: bool = True,
    use_opencc: bool = True,
) -> list[str]:
    """Validate the root master JSON structure, referential integrity, and zh-TW quality."""
    errors: list[str] = []
    if not isinstance(master, dict):
        return ["master data must be a JSON object"]

    roots = master.get("roots")
    allomorphs = master.get("root_allomorphs")
    affixes = master.get("affixes")
    if not isinstance(roots, list) or not roots:
        errors.append("master.roots must be a non-empty list")
        return errors
    if not isinstance(allomorphs, list) or not allomorphs:
        errors.append("master.root_allomorphs must be a non-empty list")
        return errors
    if not isinstance(affixes, list) or not affixes:
        errors.append("master.affixes must be a non-empty list")
        return errors

    root_family_map: dict[str, str] = {}
    for idx, r in enumerate(roots):
        if not isinstance(r, dict):
            errors.append(f"roots[{idx}] must be a dict")
            continue
        rid = str(r.get("root_id", "")).strip()
        fid = str(r.get("family_id", "")).strip()
        cform = str(r.get("canonical_form", "")).strip()
        if not rid:
            errors.append(f"roots[{idx}] missing root_id")
            continue
        if rid in root_family_map:
            errors.append(f"duplicate root_id: {rid!r}")
        root_family_map[rid] = fid
        if not fid:
            errors.append(f"root {rid!r} missing family_id")
        if not cform:
            errors.append(f"root {rid!r} missing canonical_form")
        all_meanings = r.get("all_meanings_zh")
        if not isinstance(all_meanings, list) or not all_meanings:
            errors.append(f"root {rid!r} must have non-empty all_meanings_zh list")
        elif check_zh:
            for m_idx, m in enumerate(all_meanings):
                errors.extend(
                    validate_traditional_chinese(
                        m, field_name=f"root[{rid}].all_meanings_zh[{m_idx}]", use_opencc=use_opencc
                    )
                )
        if check_zh:
            errors.extend(
                validate_traditional_chinese(
                    r.get("core_meaning_zh", ""), field_name=f"root[{rid}].core_meaning_zh", use_opencc=use_opencc
                )
            )
            errors.extend(
                validate_traditional_chinese(
                    r.get("explanation_zh", ""), field_name=f"root[{rid}].explanation_zh", use_opencc=use_opencc
                )
            )

    seen_allomorphs: set[str] = set()
    roots_with_allomorph: set[str] = set()
    for idx, a in enumerate(allomorphs):
        if not isinstance(a, dict):
            errors.append(f"root_allomorphs[{idx}] must be a dict")
            continue
        aid = str(a.get("allomorph_id", "")).strip()
        rid = str(a.get("root_id", "")).strip()
        fid = str(a.get("family_id", "")).strip()
        sform = str(a.get("surface_form", "")).strip()
        if not aid:
            errors.append(f"root_allomorphs[{idx}] missing allomorph_id")
            continue
        if aid in seen_allomorphs:
            errors.append(f"duplicate allomorph_id: {aid!r}")
        seen_allomorphs.add(aid)
        if rid not in root_family_map:
            errors.append(f"allomorph {aid!r} references missing root_id {rid!r}")
        else:
            roots_with_allomorph.add(rid)
            if fid != root_family_map[rid]:
                errors.append(
                    f"allomorph {aid!r} family_id {fid!r} != root[{rid}].family_id {root_family_map[rid]!r}"
                )
        if not sform:
            errors.append(f"allomorph {aid!r} missing surface_form")
        note_zh = a.get("note_zh", "")
        if check_zh and note_zh:
            errors.extend(
                validate_traditional_chinese(
                    note_zh, field_name=f"allomorph[{aid}].note_zh", allow_empty=True, use_opencc=use_opencc
                )
            )

    missing_allo_roots = sorted(set(root_family_map) - roots_with_allomorph)
    if missing_allo_roots:
        errors.append(f"roots missing allomorph entries ({len(missing_allo_roots)}): {missing_allo_roots[:5]}")

    seen_affixes: set[str] = set()
    for idx, af in enumerate(affixes):
        if not isinstance(af, dict):
            errors.append(f"affixes[{idx}] must be a dict")
            continue
        af_id = str(af.get("affix_id", "")).strip()
        kind = str(af.get("kind", "")).strip()
        cform = str(af.get("canonical_form", "")).strip()
        sforms = af.get("surface_forms")
        if not af_id:
            errors.append(f"affixes[{idx}] missing affix_id")
            continue
        if af_id in seen_affixes:
            errors.append(f"duplicate affix_id: {af_id!r}")
        seen_affixes.add(af_id)
        if kind not in VALID_AFFIX_KINDS:
            errors.append(f"affix {af_id!r} invalid kind {kind!r}")
        if not cform:
            errors.append(f"affix {af_id!r} missing canonical_form")
        if not isinstance(sforms, list) or not sforms:
            errors.append(f"affix {af_id!r} must have non-empty surface_forms list")
        all_meanings = af.get("all_meanings_zh")
        if not isinstance(all_meanings, list) or not all_meanings:
            errors.append(f"affix {af_id!r} must have non-empty all_meanings_zh list")
        elif check_zh:
            for m_idx, m in enumerate(all_meanings):
                errors.extend(
                    validate_traditional_chinese(
                        m, field_name=f"affix[{af_id}].all_meanings_zh[{m_idx}]", use_opencc=use_opencc
                    )
                )
        if check_zh:
            errors.extend(
                validate_traditional_chinese(
                    af.get("core_meaning_zh", ""), field_name=f"affix[{af_id}].core_meaning_zh", use_opencc=use_opencc
                )
            )
            errors.extend(
                validate_traditional_chinese(
                    af.get("explanation_zh", ""), field_name=f"affix[{af_id}].explanation_zh", use_opencc=use_opencc
                )
            )
        categories = af.get("categories_zh")
        if categories is not None:
            if not isinstance(categories, list) or not categories:
                errors.append(f"affix {af_id!r} categories_zh must be a non-empty list when present")
            elif check_zh:
                for c_idx, c in enumerate(categories):
                    errors.extend(
                        validate_traditional_chinese(
                            c, field_name=f"affix[{af_id}].categories_zh[{c_idx}]", use_opencc=use_opencc
                        )
                    )

    return errors


def validate_word_morpheme_record(
    record: dict[str, Any],
    *,
    root_ids: set[str],
    allomorph_to_root: dict[str, str],
    affix_kinds: dict[str, str],
    check_zh: bool = True,
    use_opencc: bool = True,
) -> list[str]:
    """Validate a single word decomposition record against the master table & zh-TW rules."""
    errors: list[str] = []
    if not isinstance(record, dict):
        return ["word_morpheme record must be a dict"]

    lemma = str(record.get("lemma", "")).strip()
    if not lemma:
        errors.append("word_morpheme record missing lemma")
        lemma = "<unknown>"

    cls = record.get("classification")
    if cls not in VALID_CLASSIFICATIONS:
        errors.append(f"{lemma}: invalid classification {cls!r}")
        return errors

    segments = record.get("segments")
    primary_root_id = record.get("primary_root_id")
    primary_allomorph_id = record.get("primary_allomorph_id")
    rec_root_ids = record.get("root_ids")
    rec_allomorph_ids = record.get("allomorph_ids")
    bridge_zh = record.get("bridge_zh", "")

    if not isinstance(segments, list):
        errors.append(f"{lemma}: segments must be a list")
        return errors
    if not isinstance(rec_root_ids, list):
        errors.append(f"{lemma}: root_ids must be a list")
        return errors
    if not isinstance(rec_allomorph_ids, list):
        errors.append(f"{lemma}: allomorph_ids must be a list")
        return errors

    if cls == "opaque_or_atomic":
        if segments:
            errors.append(f"{lemma}: opaque_or_atomic must have empty segments")
        if primary_root_id is not None or primary_allomorph_id is not None:
            errors.append(f"{lemma}: opaque_or_atomic must have null primary_root_id/primary_allomorph_id")
        if rec_root_ids or rec_allomorph_ids:
            errors.append(f"{lemma}: opaque_or_atomic must have empty root_ids/allomorph_ids")
        if bridge_zh:
            errors.append(f"{lemma}: opaque_or_atomic must have empty bridge_zh")
        return errors

    # decomposable or free_root
    if not segments:
        errors.append(f"{lemma}: {cls} must have non-empty segments")
        return errors

    seg_root_ids: list[str] = []
    seg_allomorph_ids: list[str] = []
    for idx, seg in enumerate(segments):
        if not isinstance(seg, dict):
            errors.append(f"{lemma}: segments[{idx}] must be a dict")
            continue
        kind = seg.get("kind")
        mid = seg.get("morpheme_id")
        aid = seg.get("allomorph_id")
        surface = seg.get("surface", "")
        meaning_zh = seg.get("meaning_zh", "")
        if kind not in VALID_SEGMENT_KINDS:
            errors.append(f"{lemma}: segments[{idx}] invalid kind {kind!r}")
            continue
        if not isinstance(surface, str) or not surface.strip():
            errors.append(f"{lemma}: segments[{idx}] missing surface")
        if kind == "root":
            if mid not in root_ids:
                errors.append(f"{lemma}: segments[{idx}] unknown root morpheme_id {mid!r}")
            if aid not in allomorph_to_root:
                errors.append(f"{lemma}: segments[{idx}] unknown allomorph_id {aid!r}")
            elif allomorph_to_root[aid] != mid:
                errors.append(
                    f"{lemma}: segments[{idx}] allomorph_id {aid!r} belongs to root {allomorph_to_root[aid]!r}, not {mid!r}"
                )
            if isinstance(mid, str) and mid not in seg_root_ids:
                seg_root_ids.append(mid)
            if isinstance(aid, str) and aid not in seg_allomorph_ids:
                seg_allomorph_ids.append(aid)
        else:
            if mid not in affix_kinds:
                errors.append(f"{lemma}: segments[{idx}] unknown affix morpheme_id {mid!r}")
            elif affix_kinds[mid] != kind:
                errors.append(
                    f"{lemma}: segments[{idx}] affix {mid!r} has kind {affix_kinds[mid]!r}, expected {kind!r}"
                )
            if aid is not None:
                errors.append(f"{lemma}: segments[{idx}] affix must have null allomorph_id, got {aid!r}")
        if check_zh:
            errors.extend(
                validate_traditional_chinese(
                    meaning_zh,
                    field_name=f"{lemma}.segments[{idx}].meaning_zh",
                    use_opencc=use_opencc,
                )
            )

    if cls == "free_root":
        if len(segments) != 1 or segments[0].get("kind") != "root":
            errors.append(f"{lemma}: free_root must have exactly 1 root segment (no split)")

    if not seg_root_ids:
        errors.append(f"{lemma}: {cls} must contain at least one root segment")

    if primary_root_id not in root_ids:
        errors.append(f"{lemma}: primary_root_id {primary_root_id!r} not in roots master")
    elif primary_root_id not in seg_root_ids:
        errors.append(f"{lemma}: primary_root_id {primary_root_id!r} missing from segments")

    if primary_allomorph_id not in allomorph_to_root:
        errors.append(f"{lemma}: primary_allomorph_id {primary_allomorph_id!r} not in root_allomorphs master")
    elif allomorph_to_root[primary_allomorph_id] != primary_root_id:
        errors.append(
            f"{lemma}: primary_allomorph_id {primary_allomorph_id!r} does not belong to primary_root_id {primary_root_id!r}"
        )
    elif primary_allomorph_id not in seg_allomorph_ids:
        errors.append(f"{lemma}: primary_allomorph_id {primary_allomorph_id!r} missing from segments")

    if rec_root_ids != seg_root_ids:
        errors.append(f"{lemma}: root_ids {rec_root_ids!r} != segment roots {seg_root_ids!r}")
    if rec_allomorph_ids != seg_allomorph_ids:
        errors.append(f"{lemma}: allomorph_ids {rec_allomorph_ids!r} != segment allomorphs {seg_allomorph_ids!r}")

    if check_zh:
        errors.extend(
            validate_traditional_chinese(
                bridge_zh,
                field_name=f"{lemma}.bridge_zh",
                use_opencc=use_opencc,
            )
        )

    return errors


def load_root_master(path: Path) -> dict[str, Any]:
    """Load root master JSON from disk."""
    return json.loads(path.read_text(encoding="utf-8"))


def save_root_master(path: Path, master: dict[str, Any]) -> None:
    """Write root master JSON deterministically (UTF-8, pretty-printed)."""
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(path.suffix + ".tmp")
    tmp.write_text(
        json.dumps(master, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )
    tmp.replace(path)


def load_word_morphemes_jsonl(path: Path) -> dict[str, dict[str, Any]]:
    """Load word morpheme decompositions from a JSONL file keyed by lemma."""
    records: dict[str, dict[str, Any]] = {}
    if not path.exists():
        return records
    with path.open("r", encoding="utf-8") as fh:
        for line in fh:
            raw = line.strip()
            if not raw:
                continue
            rec = json.loads(raw)
            lemma = str(rec.get("lemma", "")).strip()
            if lemma:
                records[lemma] = rec
    return records


def save_word_morphemes_jsonl(path: Path, records: dict[str, dict[str, Any]]) -> None:
    """Write all word morpheme records sorted by lemma (atomic replace)."""
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(path.suffix + ".tmp")
    with tmp.open("w", encoding="utf-8") as fh:
        for lemma in sorted(records.keys()):
            fh.write(json.dumps(records[lemma], ensure_ascii=False) + "\n")
    tmp.replace(path)


def append_word_morpheme_jsonl(path: Path, records: Iterable[dict[str, Any]]) -> None:
    """Append word morpheme records to JSONL (for resumable batch scanning)."""
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("a", encoding="utf-8") as fh:
        for rec in records:
            fh.write(json.dumps(rec, ensure_ascii=False) + "\n")
