"""Curated sample dictionary dataset for `--mode sample` (~180 core words).

Covers every word from the Phase 1 reading UI prototype (`ui-prototype.html`),
every word required for verification/demo workflows, and all relation targets
so that 100% of entries and relations carry Taiwan Traditional Chinese glosses
and short Chinese POS tags.
"""

from __future__ import annotations

from typing import Any

# Each entry dict:
#   ipa: str
#   pos: str  (one of 動, 名, 形, 副, 介, 連, 代, 感)
#   zh_brief: str
#   defs: list[tuple[pos, zh, en]]
#   examples: list[tuple[en, zh]]
#   inflections: list[tuple[label, form]]
#   freq: float (Zipf frequency, 0.0 - 8.0)
#   relations: dict[str, list[str]]  (optional keys: pos_family, synonym, confusable)

CORE_ENTRIES: dict[str, dict[str, Any]] = {
    # --- Core UI prototype DICT entries (35) ---
    "transformer": {
        "ipa": "/trænsˈfɔːrmər/",
        "pos": "名",
        "zh_brief": "變壓器；使轉變者",
        "defs": [
            ("名", "變壓器（改變交流電壓的電機裝置）", "an electrical device that transfers energy between circuits"),
            ("名", "使轉變的人或事物", "a person or thing that transforms something"),
        ],
        "examples": [
            ("An electrical transformer lowers the voltage before power enters a home.", "電力變壓器會在電流進入家庭前降低電壓。"),
            ("Engineers inspected the old transformer after the storm.", "暴風雨過後，工程師檢查了那座老舊的變壓器。"),
        ],
        "inflections": [("複數", "transformers")],
        "freq": 4.2,
        "relations": {
            "pos_family": ["transform", "transformation"],
            "synonym": ["converter"],
            "confusable": ["transporter", "transmitter"],
        },
    },
    "transform": {
        "ipa": "/trænsˈfɔːrm/",
        "pos": "動",
        "zh_brief": "徹底改變；轉化",
        "defs": [
            ("動", "徹底改變、改造、轉化", "make a thorough or dramatic change in form or character"),
        ],
        "examples": [
            ("Clear feedback can transform how students adapt to difficult texts.", "清楚的回饋能徹底改變學生適應艱深文本的方式。"),
        ],
        "inflections": [
            ("第三人稱單數", "transforms"),
            ("過去式", "transformed"),
            ("過去分詞", "transformed"),
            ("現在分詞", "transforming"),
        ],
        "freq": 4.9,
        "relations": {
            "pos_family": ["transformation", "transformer"],
            "synonym": ["reshape", "alter", "shift"],
            "confusable": ["transfer", "transmit"],
        },
    },
    "transformation": {
        "ipa": "/ˌtrænsfərˈmeɪʃən/",
        "pos": "名",
        "zh_brief": "重大轉變；變革",
        "defs": [
            ("名", "重大轉變、改造、變革", "a marked change in form, nature, or appearance"),
        ],
        "examples": [
            ("The shift to local tools marked a subtle transformation in daily reading.", "轉向本機工具標誌著日常閱讀的一場微妙變革。"),
        ],
        "inflections": [("複數", "transformations")],
        "freq": 4.6,
        "relations": {
            "pos_family": ["transform", "transformer"],
            "synonym": ["shift", "transition"],
            "confusable": ["transportation"],
        },
    },
    "adapt": {
        "ipa": "/əˈdæpt/",
        "pos": "動",
        "zh_brief": "適應；調整改編",
        "defs": [
            ("動", "適應（新環境或變化）", "become adjusted to new conditions"),
            ("動", "調整、改編以符合特定需求", "make suitable for a new use or purpose"),
        ],
        "examples": [
            ("Readers quickly adjust their pace as they adapt to denser academic prose.", "當讀者適應較密集的學術散文時，會迅速調整自己的閱讀節奏。"),
            ("Modern software can adapt its layout without adding visual friction.", "現代軟體能在不增加視覺阻力的前提下調整版面。"),
        ],
        "inflections": [
            ("第三人稱單數", "adapts"),
            ("過去式", "adapted"),
            ("過去分詞", "adapted"),
            ("現在分詞", "adapting"),
        ],
        "freq": 4.8,
        "relations": {
            "pos_family": ["adaptation", "adaptive", "adaptable", "adaptability"],
            "synonym": ["adjust", "modify", "tailor"],
            "confusable": ["adopt", "adept"],
        },
    },
    "adopt": {
        "ipa": "/əˈdɒpt/",
        "pos": "動",
        "zh_brief": "採用；收養",
        "defs": [
            ("動", "採用、採納（方法、技術或制度）", "choose to take up, follow, or use"),
            ("動", "收養、領養", "legally take another's child and bring it up as one's own"),
        ],
        "examples": [
            ("Small teams often adopt simpler habits before scaling their workflow.", "小型團隊在擴展流程之前，通常會先採用較單純的習慣。"),
        ],
        "inflections": [
            ("第三人稱單數", "adopts"),
            ("過去式", "adopted"),
            ("過去分詞", "adopted"),
            ("現在分詞", "adopting"),
        ],
        "freq": 4.9,
        "relations": {
            "pos_family": ["adoption", "adoptive"],
            "synonym": ["embrace", "accept"],
            "confusable": ["adapt", "adept"],
        },
    },
    "adept": {
        "ipa": "/əˈdept/",
        "pos": "形",
        "zh_brief": "熟練的；擅長的",
        "defs": [
            ("形", "熟練的、擅長的、內行的", "very skilled or proficient at something"),
        ],
        "examples": [
            ("She became adept at spotting subtle nuance in technical essays.", "她變得非常擅長察覺技術文章中的細微語氣差異。"),
        ],
        "inflections": [],
        "freq": 3.9,
        "relations": {
            "pos_family": [],
            "synonym": ["skilled"],
            "confusable": ["adapt", "adopt"],
        },
    },
    "adaptation": {
        "ipa": "/ˌædæpˈteɪʃən/",
        "pos": "名",
        "zh_brief": "適應；改編版本",
        "defs": [
            ("名", "適應、改編版本", "the action or process of adapting or being adapted"),
        ],
        "examples": [
            ("Gradual adaptation is far more reliable than forcing sudden habits.", "漸進式的適應遠比強迫養成突兀習慣更可靠。"),
        ],
        "inflections": [("複數", "adaptations")],
        "freq": 4.4,
        "relations": {
            "pos_family": ["adapt", "adaptive", "adaptable", "adaptability"],
            "synonym": ["adjustment"],
            "confusable": ["adoption"],
        },
    },
    "adaptive": {
        "ipa": "/əˈdæptɪv/",
        "pos": "形",
        "zh_brief": "具適應力的",
        "defs": [
            ("形", "具適應力的、能隨情況調整的", "characterized by or given to adaptation"),
        ],
        "examples": [
            ("An adaptive interface stays calm while responding to your focus.", "具適應力的介面在回應你焦點的同時仍能保持沉靜。"),
        ],
        "inflections": [],
        "freq": 4.2,
        "relations": {
            "pos_family": ["adapt", "adaptation", "adaptable", "adaptability"],
            "synonym": ["flexible"],
            "confusable": ["adoptive"],
        },
    },
    "adaptable": {
        "ipa": "/əˈdæptəbl/",
        "pos": "形",
        "zh_brief": "能適應的；可調整的",
        "defs": [
            ("形", "能適應新環境的、具彈性的", "able to adjust to new conditions"),
        ],
        "examples": [
            ("An adaptable reader handles both technical papers and casual essays with ease.", "具適應力的讀者能從容應對技術論文與日常散文。"),
        ],
        "inflections": [],
        "freq": 3.8,
        "relations": {
            "pos_family": ["adapt", "adaptation", "adaptive", "adaptability"],
            "synonym": ["flexible"],
            "confusable": ["relatable"],
        },
    },
    "adaptability": {
        "ipa": "/əˌdæptəˈbɪləti/",
        "pos": "名",
        "zh_brief": "適應力；應變能力",
        "defs": [
            ("名", "適應能力、能配合環境調整的特質", "the quality of being able to adjust to new conditions"),
        ],
        "examples": [
            ("Cognitive adaptability helps learners switch smoothly between different writing styles.", "認知適應力能幫助學習者在不同寫作風格間流暢切換。"),
        ],
        "inflections": [],
        "freq": 3.7,
        "relations": {
            "pos_family": ["adapt", "adaptation", "adaptive", "adaptable"],
            "synonym": ["adjustment"],
            "confusable": [],
        },
    },
    "adjust": {
        "ipa": "/əˈdʒʌst/",
        "pos": "動",
        "zh_brief": "微調；適應",
        "defs": [
            ("動", "微調、校準、調整", "alter or move slightly in order to achieve the desired fit"),
            ("動", "逐步適應", "adapt or become used to a new situation"),
        ],
        "examples": [
            ("You can modify font size to adjust reading comfort for long sessions.", "你可以修改字體大小，微調長時間閱讀的舒適度。"),
        ],
        "inflections": [
            ("第三人稱單數", "adjusts"),
            ("過去式", "adjusted"),
            ("過去分詞", "adjusted"),
            ("現在分詞", "adjusting"),
        ],
        "freq": 4.9,
        "relations": {
            "pos_family": ["adjustment"],
            "synonym": ["modify", "adapt", "tune"],
            "confusable": ["adjoin"],
        },
    },
    "modify": {
        "ipa": "/ˈmɒdɪfaɪ/",
        "pos": "動",
        "zh_brief": "修改；局部更動",
        "defs": [
            ("動", "修改、局部更動、修飾", "make partial or minor changes to something"),
        ],
        "examples": [
            ("Rather than rebuild everything, they chose to alter only the core layout.", "他們沒有全部重做，而是選擇只微調核心版面。"),
        ],
        "inflections": [
            ("第三人稱單數", "modifies"),
            ("過去式", "modified"),
            ("過去分詞", "modified"),
            ("現在分詞", "modifying"),
        ],
        "freq": 4.6,
        "relations": {
            "pos_family": ["modification"],
            "synonym": ["alter", "adjust", "revise"],
            "confusable": ["mollify"],
        },
    },
    "alter": {
        "ipa": "/ˈɔːltər/",
        "pos": "動",
        "zh_brief": "改變；改動",
        "defs": [
            ("動", "改變、改動（外觀、方向或性質）", "change in character or composition"),
        ],
        "examples": [
            ("Even a quiet shift in spacing can alter how coherent a page feels.", "即便是行距上一點安靜的轉變，也能改變頁面的連貫感。"),
        ],
        "inflections": [
            ("第三人稱單數", "alters"),
            ("過去式", "altered"),
            ("過去分詞", "altered"),
            ("現在分詞", "altering"),
        ],
        "freq": 4.7,
        "relations": {
            "pos_family": ["alteration"],
            "synonym": ["shift", "modify", "transform"],
            "confusable": ["altar"],
        },
    },
    "shift": {
        "ipa": "/ʃɪft/",
        "pos": "名",
        "zh_brief": "轉變；移動",
        "defs": [
            ("名", "轉變、移動、重心轉移", "a slight change in position, direction, or tendency"),
            ("動", "轉移、移動位置", "move or cause to move from one place to another"),
        ],
        "examples": [
            ("This gradual shift lets readers stay coherent without losing context.", "這種漸進的轉變讓讀者在不流失脈絡下維持連貫理解。"),
        ],
        "inflections": [
            ("複數", "shifts"),
            ("過去式", "shifted"),
            ("過去分詞", "shifted"),
            ("現在分詞", "shifting"),
        ],
        "freq": 5.1,
        "relations": {
            "pos_family": [],
            "synonym": ["alter", "transition"],
            "confusable": ["shaft", "swift"],
        },
    },
    "gradual": {
        "ipa": "/ˈɡrædʒuəl/",
        "pos": "形",
        "zh_brief": "漸進的；逐步的",
        "defs": [
            ("形", "漸進的、逐步發生的", "taking place or progressing slowly or by degrees"),
        ],
        "examples": [
            ("Vocabulary grows through gradual exposure across real sentences.", "字彙量是在真實句子中透過漸進接觸累積起來的。"),
        ],
        "inflections": [],
        "freq": 4.4,
        "relations": {
            "pos_family": ["gradually"],
            "synonym": ["steady"],
            "confusable": ["graduate"],
        },
    },
    "subtle": {
        "ipa": "/ˈsʌtl/",
        "pos": "形",
        "zh_brief": "微妙的；細緻的",
        "defs": [
            ("形", "微妙的、細緻而不張揚的", "so delicate or precise as to be difficult to analyze or describe"),
            ("形", "不易察覺卻關鍵的", "making use of clever and indirect methods"),
        ],
        "examples": [
            ("Good typography uses subtle contrast to reveal nuance without shouting.", "優秀的排版透過細緻對比呈現語意層次，而不喧賓奪主。"),
        ],
        "inflections": [
            ("比較級", "subtler"),
            ("最高級", "subtlest"),
        ],
        "freq": 4.7,
        "relations": {
            "pos_family": ["subtlety"],
            "synonym": ["nuanced", "delicate", "understated"],
            "confusable": ["shuttle", "settle"],
        },
    },
    "nuance": {
        "ipa": "/ˈnjuːɑːns/",
        "pos": "名",
        "zh_brief": "細微差別；語氣層次",
        "defs": [
            ("名", "細微差別、語氣或含義上的微妙層次", "a subtle difference in or shade of meaning or expression"),
        ],
        "examples": [
            ("Slow reading helps you perceive the subtle nuance behind each word.", "慢讀能幫助你察覺每個詞背後的細微語氣。"),
        ],
        "inflections": [("複數", "nuances")],
        "freq": 4.1,
        "relations": {
            "pos_family": ["nuanced"],
            "synonym": ["subtlety", "shade"],
            "confusable": ["nuisance"],
        },
    },
    "perceive": {
        "ipa": "/pərˈsiːv/",
        "pos": "動",
        "zh_brief": "察覺；感知",
        "defs": [
            ("動", "察覺、感知、理解為", "become aware or conscious of something"),
        ],
        "examples": [
            ("Once you discern the structure of a sentence, the meaning clicks into place.", "一旦你辨識出句子的結構，語意就會立刻清晰起來。"),
        ],
        "inflections": [
            ("第三人稱單數", "perceives"),
            ("過去式", "perceived"),
            ("過去分詞", "perceived"),
            ("現在分詞", "perceiving"),
        ],
        "freq": 4.5,
        "relations": {
            "pos_family": ["perception"],
            "synonym": ["discern", "notice"],
            "confusable": ["receive"],
        },
    },
    "discern": {
        "ipa": "/dɪˈsɜːrn/",
        "pos": "動",
        "zh_brief": "辨別；洞察",
        "defs": [
            ("動", "辨別、洞察、看清差異", "perceive or recognize clearly"),
        ],
        "examples": [
            ("Deliberate comparison trains the eye to discern look-alike words.", "刻意對比能訓練雙眼辨識長得相似的單字。"),
        ],
        "inflections": [
            ("第三人稱單數", "discerns"),
            ("過去式", "discerned"),
            ("過去分詞", "discerned"),
            ("現在分詞", "discerning"),
        ],
        "freq": 3.9,
        "relations": {
            "pos_family": ["discernment"],
            "synonym": ["perceive", "distinguish"],
            "confusable": ["concern"],
        },
    },
    "go": {
        "ipa": "/ɡoʊ/",
        "pos": "動",
        "zh_brief": "去；前進；變得",
        "defs": [
            ("動", "去、前進、運行", "move from one place to another; travel"),
            ("動", "變得、進入某種狀態", "pass into or be in a specified state"),
        ],
        "examples": [
            ("Early models went from research labs into everyday tools in just five years.", "早期模型僅花五年就從研究實驗室走進了日常工具。"),
        ],
        "inflections": [
            ("第三人稱單數", "goes"),
            ("過去式", "went"),
            ("過去分詞", "gone"),
            ("現在分詞", "going"),
        ],
        "freq": 6.4,
        "relations": {
            "pos_family": [],
            "synonym": ["move", "proceed"],
            "confusable": ["do"],
        },
    },
    "reshape": {
        "ipa": "/ˌriːˈʃeɪp/",
        "pos": "動",
        "zh_brief": "重塑；重新塑造",
        "defs": [
            ("動", "重塑、重新塑造（形態或格局）", "shape or form differently or again"),
        ],
        "examples": [
            ("Offline dictionaries can reshape how smoothly we read foreign articles.", "離線詞典能重塑我們閱讀外語文章的流暢程度。"),
        ],
        "inflections": [
            ("第三人稱單數", "reshapes"),
            ("過去式", "reshaped"),
            ("過去分詞", "reshaped"),
            ("現在分詞", "reshaping"),
        ],
        "freq": 4.0,
        "relations": {
            "pos_family": ["shape"],
            "synonym": ["transform", "redefine"],
            "confusable": ["escape"],
        },
    },
    "matter": {
        "ipa": "/ˈmætər/",
        "pos": "動",
        "zh_brief": "要緊；事情",
        "defs": [
            ("動", "要緊、具有重要性", "be of importance; have significance"),
            ("名", "事情、問題、物質", "an affair or situation under consideration"),
        ],
        "examples": [
            ("Quiet reading habits still matter when information moves fast.", "當資訊飛快流動時，安靜閱讀的習慣依然舉足輕重。"),
        ],
        "inflections": [
            ("第三人稱單數", "matters"),
            ("過去式", "mattered"),
            ("過去分詞", "mattered"),
            ("現在分詞", "mattering"),
        ],
        "freq": 5.5,
        "relations": {
            "pos_family": [],
            "synonym": ["count"],
            "confusable": ["manner", "master"],
        },
    },
    "architecture": {
        "ipa": "/ˈɑːrkɪtektʃər/",
        "pos": "名",
        "zh_brief": "架構；建築學",
        "defs": [
            ("名", "架構、系統結構設計", "the complex or carefully designed structure of something"),
            ("名", "建築學、建築風格", "the art or practice of designing and constructing buildings"),
        ],
        "examples": [
            ("A clean architecture lets the same core logic run reliably on desktop and mobile.", "乾淨的架構能讓同一份核心邏輯在桌面與手機上穩定運作。"),
        ],
        "inflections": [("複數", "architectures")],
        "freq": 4.8,
        "relations": {
            "pos_family": ["architectural"],
            "synonym": ["structure", "framework"],
            "confusable": ["agriculture"],
        },
    },
    "context": {
        "ipa": "/ˈkɒntekst/",
        "pos": "名",
        "zh_brief": "上下文；語境脈絡",
        "defs": [
            ("名", "上下文、語境", "the parts of something written or spoken that clarify its meaning"),
            ("名", "背景脈絡", "the circumstances that form the setting for an event or idea"),
        ],
        "examples": [
            ("Keeping surrounding sentences visible preserves context without breaking focus.", "讓上下句保持淡淡可見，能在不打斷專注下保留語境。"),
        ],
        "inflections": [("複數", "contexts")],
        "freq": 5.2,
        "relations": {
            "pos_family": ["contextual"],
            "synonym": ["background", "setting"],
            "confusable": ["contest", "content"],
        },
    },
    "attention": {
        "ipa": "/əˈtenʃən/",
        "pos": "名",
        "zh_brief": "注意力；專注",
        "defs": [
            ("名", "注意力、專注", "notice taken of someone or something"),
            ("名", "（AI）注意力機制", "a mechanism in neural models that weights the relevance of inputs"),
        ],
        "examples": [
            ("Every visual detail should protect the reader's attention rather than compete for it.", "每個視覺細節都該保護讀者的注意力，而不是搶奪它。"),
        ],
        "inflections": [],
        "freq": 5.4,
        "relations": {
            "pos_family": ["attentive"],
            "synonym": ["focus"],
            "confusable": ["intention", "retention"],
        },
    },
    "coherent": {
        "ipa": "/koʊˈhɪərənt/",
        "pos": "形",
        "zh_brief": "連貫的；有條理的",
        "defs": [
            ("形", "連貫的、有條理且邏輯一致的", "logical and consistent"),
        ],
        "examples": [
            ("Sentence-level focus turns dense prose into a coherent rhythm.", "逐句聚焦能把密集的長文轉化為連貫的閱讀節奏。"),
        ],
        "inflections": [],
        "freq": 4.2,
        "relations": {
            "pos_family": ["coherence"],
            "synonym": ["consistent", "logical"],
            "confusable": ["inherent"],
        },
    },
    "friction": {
        "ipa": "/ˈfrɪkʃən/",
        "pos": "名",
        "zh_brief": "阻力；摩擦",
        "defs": [
            ("名", "阻力、操作上的卡頓感", "resistance or effort that slows down a workflow"),
            ("名", "摩擦力、意見衝突", "the resistance that one surface encounters when moving over another"),
        ],
        "examples": [
            ("Removing lookup friction keeps learners immersed in real articles.", "消除查字的操作阻力，能讓學習者持續沉浸在真實文章裡。"),
        ],
        "inflections": [],
        "freq": 4.3,
        "relations": {
            "pos_family": ["frictionless"],
            "synonym": ["resistance", "drag"],
            "confusable": ["fiction", "fraction"],
        },
    },
    "deliberate": {
        "ipa": "/dɪˈlɪbərət/",
        "pos": "形",
        "zh_brief": "刻意的；從容審慎的",
        "defs": [
            ("形", "有意識的、刻意的、從容審慎的", "done consciously and intentionally; careful and unhurried"),
            ("動", "仔細斟酌、深思熟慮", "engage in long and careful consideration"),
        ],
        "examples": [
            ("Deliberate reading builds far stronger retention than rapid skimming.", "從容審慎的閱讀比快速略讀更能建立牢固的記憶保留。"),
        ],
        "inflections": [],
        "freq": 4.4,
        "relations": {
            "pos_family": ["deliberately"],
            "synonym": ["intentional", "measured"],
            "confusable": ["deliver"],
        },
    },
    "retention": {
        "ipa": "/rɪˈtenʃən/",
        "pos": "名",
        "zh_brief": "記憶保留；留存率",
        "defs": [
            ("名", "記憶保留、留存率", "the continued possession, use, or memory of something"),
        ],
        "examples": [
            ("Seeing a familiar word in two different articles doubles long-term retention.", "在兩篇不同文章裡重逢同一個字，能讓長期記憶保留加倍。"),
        ],
        "inflections": [],
        "freq": 4.3,
        "relations": {
            "pos_family": ["retain"],
            "synonym": ["recall", "memory"],
            "confusable": ["attention", "intention"],
        },
    },
    "skim": {
        "ipa": "/skɪm/",
        "pos": "動",
        "zh_brief": "略讀；快速瀏覽",
        "defs": [
            ("動", "略讀、快速瀏覽", "read something quickly so as to note only the important points"),
            ("動", "撇去表面漂浮物", "remove a substance from the surface of a liquid"),
        ],
        "examples": [
            ("When we skim too fast, we often mistake unfamiliar words for ones we know.", "當我們略讀得太快時，常會把生字誤認成已學過的字。"),
        ],
        "inflections": [
            ("第三人稱單數", "skims"),
            ("過去式", "skimmed"),
            ("過去分詞", "skimmed"),
            ("現在分詞", "skimming"),
        ],
        "freq": 3.9,
        "relations": {
            "pos_family": [],
            "synonym": ["scan", "browse"],
            "confusable": ["slim", "skip"],
        },
    },
    "comprehension": {
        "ipa": "/ˌkɒmprɪˈhenʃən/",
        "pos": "名",
        "zh_brief": "理解力；閱讀理解",
        "defs": [
            ("名", "理解力、閱讀理解", "the action or capability of understanding something"),
        ],
        "examples": [
            ("Full-sentence translation acts as a safety net for comprehension.", "整句翻譯就像是閱讀理解的安全網。"),
        ],
        "inflections": [],
        "freq": 4.2,
        "relations": {
            "pos_family": ["comprehend", "comprehensive"],
            "synonym": ["understanding", "grasp"],
            "confusable": ["compression"],
        },
    },
    "fragmented": {
        "ipa": "/fræɡˈmentɪd/",
        "pos": "形",
        "zh_brief": "碎片化的；支離破碎的",
        "defs": [
            ("形", "碎片化的、支離破碎的", "broken or separated into distinct parts"),
        ],
        "examples": [
            ("Constant pop-ups leave our reading attention fragmented.", "接連不斷的彈跳視窗會讓我們的閱讀注意力變得碎片化。"),
        ],
        "inflections": [],
        "freq": 4.0,
        "relations": {
            "pos_family": ["fragment"],
            "synonym": ["scattered", "broken"],
            "confusable": ["fragrant"],
        },
    },
    "immerse": {
        "ipa": "/ɪˈmɜːrs/",
        "pos": "動",
        "zh_brief": "沉浸；全神貫注",
        "defs": [
            ("動", "沉浸、全神貫注於", "involve oneself deeply in a particular activity or interest"),
        ],
        "examples": [
            ("A quiet page helps you immerse yourself in one sentence at a time.", "安靜的頁面能幫助你一次沉浸在一句話之中。"),
        ],
        "inflections": [
            ("第三人稱單數", "immerses"),
            ("過去式", "immersed"),
            ("過去分詞", "immersed"),
            ("現在分詞", "immersing"),
        ],
        "freq": 4.0,
        "relations": {
            "pos_family": ["immersion", "immersive"],
            "synonym": ["absorb", "engage"],
            "confusable": ["emerge"],
        },
    },
    "reliable": {
        "ipa": "/rɪˈlaɪəbl/",
        "pos": "形",
        "zh_brief": "可靠的；穩定的",
        "defs": [
            ("形", "可靠的、穩定可信賴的", "consistently good in quality or performance; able to be trusted"),
        ],
        "examples": [
            ("Offline dictionaries work reliably even on a long flight.", "離線詞典即使在長途飛行上也能穩定可靠地運作。"),
        ],
        "inflections": [],
        "freq": 4.8,
        "relations": {
            "pos_family": ["reliably", "rely"],
            "synonym": ["dependable", "steady"],
            "confusable": ["relatable"],
        },
    },
    "breakthrough": {
        "ipa": "/ˈbreɪkθruː/",
        "pos": "名",
        "zh_brief": "重大突破；關鍵進展",
        "defs": [
            ("名", "重大突破、關鍵進展", "a sudden, dramatic, and important discovery or development"),
        ],
        "examples": [
            ("The original paper was seen as a quiet breakthrough before it became famous.", "這篇原始論文在爆紅前曾被視為一場安靜的突破。"),
        ],
        "inflections": [("複數", "breakthroughs")],
        "freq": 4.4,
        "relations": {
            "pos_family": [],
            "synonym": ["advance", "milestone"],
            "confusable": ["breakdown"],
        },
    },
    "clarity": {
        "ipa": "/ˈklærəti/",
        "pos": "名",
        "zh_brief": "清晰度；明晰",
        "defs": [
            ("名", "清晰度、明晰、條理分明", "the quality of being coherent and intelligible"),
        ],
        "examples": [
            ("Visual clarity makes difficult ideas feel approachable.", "視覺上的清晰能讓艱深的概念顯得平易近人。"),
        ],
        "inflections": [],
        "freq": 4.5,
        "relations": {
            "pos_family": ["clear", "clarify"],
            "synonym": ["lucidity", "precision"],
            "confusable": ["charity"],
        },
    },
    "quietly": {
        "ipa": "/ˈkwaɪətli/",
        "pos": "副",
        "zh_brief": "安靜地；悄然地",
        "defs": [
            ("副", "安靜地、悄然無聲地", "in a quiet manner; without attracting attention"),
        ],
        "examples": [
            ("Good tools quietly stay out of the way while you read.", "好的工具會在你閱讀時悄然退居幕後、不打擾你。"),
        ],
        "inflections": [],
        "freq": 4.8,
        "relations": {
            "pos_family": ["quiet"],
            "synonym": ["silently", "calmly"],
            "confusable": ["quickly", "quite"],
        },
    },

    # --- Required core learning / academic / verification words ---
    "run": {
        "ipa": "/rʌn/",
        "pos": "動",
        "zh_brief": "跑；運作；執行",
        "defs": [
            ("動", "跑、奔跑", "move at a speed faster than a walk"),
            ("動", "運作、執行（程式或系統）", "operate or execute a program or system"),
        ],
        "examples": [
            ("The offline dictionary can run smoothly without any network connection.", "這套離線詞典不需要任何網路連線也能流暢運作。"),
        ],
        "inflections": [
            ("第三人稱單數", "runs"),
            ("過去式", "ran"),
            ("過去分詞", "run"),
            ("現在分詞", "running"),
        ],
        "freq": 5.9,
        "relations": {
            "pos_family": [],
            "synonym": ["move", "proceed"],
            "confusable": [],
        },
    },
    "child": {
        "ipa": "/tʃaɪld/",
        "pos": "名",
        "zh_brief": "孩童；孩子",
        "defs": [
            ("名", "孩童、兒童", "a young human being below the age of puberty"),
        ],
        "examples": [
            ("Children acquire new vocabulary naturally when they read stories they enjoy.", "孩子們閱讀自己喜歡的故事時，會自然而然地習得新詞彙。"),
        ],
        "inflections": [("複數", "children")],
        "freq": 5.7,
        "relations": {
            "pos_family": [],
            "synonym": [],
            "confusable": [],
        },
    },
    "good": {
        "ipa": "/ɡʊd/",
        "pos": "形",
        "zh_brief": "好的；優良的",
        "defs": [
            ("形", "好的、優良的、令人滿意的", "to be desired or approved of; of high quality"),
        ],
        "examples": [
            ("Consistent daily reading leads to better comprehension over time.", "持續的每日閱讀會隨著時間帶來更好的理解力。"),
        ],
        "inflections": [
            ("比較級", "better"),
            ("最高級", "best"),
        ],
        "freq": 6.3,
        "relations": {
            "pos_family": [],
            "synonym": ["reliable", "steady"],
            "confusable": [],
        },
    },
    "learn": {
        "ipa": "/lɜːrn/",
        "pos": "動",
        "zh_brief": "學習；得知",
        "defs": [
            ("動", "學習、學會", "gain or acquire knowledge or skill by study or experience"),
            ("動", "得知、獲悉", "become aware of by information or observation"),
        ],
        "examples": [
            ("You learn vocabulary faster when each word appears in a real sentence.", "當每個單字出現在真實句子裡時，你的字彙學習速度會更快。"),
        ],
        "inflections": [
            ("第三人稱單數", "learns"),
            ("過去式", "learned"),
            ("過去分詞", "learned"),
            ("現在分詞", "learning"),
        ],
        "freq": 5.6,
        "relations": {
            "pos_family": [],
            "synonym": ["acquire", "absorb", "master"],
            "confusable": [],
        },
    },
    "language": {
        "ipa": "/ˈlæŋɡwɪdʒ/",
        "pos": "名",
        "zh_brief": "語言；措辭",
        "defs": [
            ("名", "語言、人類溝通系統", "the method of human communication, spoken or written"),
        ],
        "examples": [
            ("Language models analyze patterns across billions of sentences.", "語言模型會分析數十億句文字中的規律。"),
        ],
        "inflections": [("複數", "languages")],
        "freq": 5.5,
        "relations": {
            "pos_family": [],
            "synonym": ["vocabulary"],
            "confusable": [],
        },
    },
    "model": {
        "ipa": "/ˈmɒdl/",
        "pos": "名",
        "zh_brief": "模型；典範",
        "defs": [
            ("名", "模型、系統架構", "a simplified representation or system used to explain or predict"),
            ("動", "建模、模仿", "devise a representation of a phenomenon or system"),
        ],
        "examples": [
            ("A neural language model predicts the next word from its surrounding context.", "神經語言模型會依據周圍語境預測下一個字。"),
        ],
        "inflections": [
            ("複數", "models"),
            ("過去式", "modeled"),
            ("過去分詞", "modeled"),
            ("現在分詞", "modeling"),
        ],
        "freq": 5.5,
        "relations": {
            "pos_family": [],
            "synonym": ["framework", "structure", "paradigm"],
            "confusable": [],
        },
    },
    "sentence": {
        "ipa": "/ˈsentəns/",
        "pos": "名",
        "zh_brief": "句子；宣判",
        "defs": [
            ("名", "句子、完整語句", "a set of words that is complete in itself"),
        ],
        "examples": [
            ("Focusing on one sentence at a time reduces visual fatigue.", "一次專注於一個句子能降低視覺疲勞。"),
        ],
        "inflections": [("複數", "sentences")],
        "freq": 5.1,
        "relations": {
            "pos_family": [],
            "synonym": ["context"],
            "confusable": [],
        },
    },
    "read": {
        "ipa": "/riːd/",
        "pos": "動",
        "zh_brief": "閱讀；解讀",
        "defs": [
            ("動", "閱讀、看懂文字", "look at and comprehend the meaning of written matter"),
        ],
        "examples": [
            ("She reads one short English article every morning before work.", "她每天早上上班前都會讀一篇簡短的英文文章。"),
        ],
        "inflections": [
            ("第三人稱單數", "reads"),
            ("現在分詞", "reading"),
        ],
        "freq": 5.8,
        "relations": {
            "pos_family": [],
            "synonym": ["scan", "browse", "skim"],
            "confusable": [],
        },
    },
    "write": {
        "ipa": "/raɪt/",
        "pos": "動",
        "zh_brief": "寫作；撰寫",
        "defs": [
            ("動", "寫作、書寫、撰寫", "mark letters or words on a surface; compose text"),
        ],
        "examples": [
            ("Clear thinking helps you write concise and coherent paragraphs.", "清晰的思考能幫助你寫出簡潔且連貫的段落。"),
        ],
        "inflections": [
            ("第三人稱單數", "writes"),
            ("過去式", "wrote"),
            ("過去分詞", "written"),
            ("現在分詞", "writing"),
        ],
        "freq": 5.6,
        "relations": {
            "pos_family": [],
            "synonym": ["articulate", "revise"],
            "confusable": ["quite"],
        },
    },
    "understand": {
        "ipa": "/ˌʌndərˈstænd/",
        "pos": "動",
        "zh_brief": "理解；明白",
        "defs": [
            ("動", "理解、明白、體會", "perceive the intended meaning of words or ideas"),
        ],
        "examples": [
            ("Context clues help readers understand unfamiliar terms without guessing blindly.", "上下文線索能幫助讀者理解陌生術語，而不必盲目猜測。"),
        ],
        "inflections": [
            ("第三人稱單數", "understands"),
            ("過去式", "understood"),
            ("過去分詞", "understood"),
            ("現在分詞", "understanding"),
        ],
        "freq": 5.7,
        "relations": {
            "pos_family": ["understanding"],
            "synonym": ["comprehend", "grasp", "perceive"],
            "confusable": [],
        },
    },
    "translate": {
        "ipa": "/trænsˈleɪt/",
        "pos": "動",
        "zh_brief": "翻譯；轉化",
        "defs": [
            ("動", "翻譯（將某種語言轉成另一種語言）", "express the sense of words or text in another language"),
            ("動", "轉化為、體現為", "convert or be converted into another form or medium"),
        ],
        "examples": [
            ("Press a single key to translate the focused sentence offline.", "按下單一按鍵即可離線翻譯目前的聚焦句。"),
        ],
        "inflections": [
            ("第三人稱單數", "translates"),
            ("過去式", "translated"),
            ("過去分詞", "translated"),
            ("現在分詞", "translating"),
        ],
        "freq": 4.8,
        "relations": {
            "pos_family": [],
            "synonym": ["interpret", "transform"],
            "confusable": ["transfer", "transmit"],
        },
    },
    "article": {
        "ipa": "/ˈɑːrtɪkl/",
        "pos": "名",
        "zh_brief": "文章；條款",
        "defs": [
            ("名", "文章、報導、論文", "a piece of writing included with others in a publication"),
        ],
        "examples": [
            ("Paste any English article to break it cleanly into focused sentences.", "貼上任何英文文章，即可俐落地切分為逐句聚焦的句子。"),
        ],
        "inflections": [("複數", "articles")],
        "freq": 5.3,
        "relations": {
            "pos_family": [],
            "synonym": ["content"],
            "confusable": ["articulate"],
        },
    },
    "vocabulary": {
        "ipa": "/voʊˈkæbjəleri/",
        "pos": "名",
        "zh_brief": "詞彙；單字量",
        "defs": [
            ("名", "詞彙、字彙表、單字量", "the body of words used in a particular language or known by a person"),
        ],
        "examples": [
            ("Building an active vocabulary takes repeated contact with real articles.", "建立主動詞彙庫需要反覆在真實文章中接觸單字。"),
        ],
        "inflections": [("複數", "vocabularies")],
        "freq": 4.6,
        "relations": {
            "pos_family": [],
            "synonym": ["language"],
            "confusable": [],
        },
    },
    "fluent": {
        "ipa": "/ˈfluːənt/",
        "pos": "形",
        "zh_brief": "流利的；流暢的",
        "defs": [
            ("形", "流利的、流暢自然的", "able to express oneself easily and articulately"),
        ],
        "examples": [
            ("Fluent readers recognize common patterns effortlessly without pausing at every word.", "流暢的讀者能毫不費力地辨識常見句型，不必每個字都停下來。"),
        ],
        "inflections": [],
        "freq": 4.2,
        "relations": {
            "pos_family": [],
            "synonym": ["articulate", "coherent"],
            "confusable": [],
        },
    },
    "articulate": {
        "ipa": "/ɑːrˈtɪkjəleɪt/",
        "pos": "動",
        "zh_brief": "清楚表達；口齒清晰的",
        "defs": [
            ("動", "清楚地表達、闡明", "express an idea or feeling fluently and coherently"),
            ("形", "表達清晰流利的", "having or showing the ability to speak fluently and coherently"),
        ],
        "examples": [
            ("Writing short notes helps you articulate subtle distinctions in meaning.", "撰寫簡短筆記能幫助你清楚表達語意上的細微區別。"),
        ],
        "inflections": [
            ("第三人稱單數", "articulates"),
            ("過去式", "articulated"),
            ("過去分詞", "articulated"),
            ("現在分詞", "articulating"),
        ],
        "freq": 4.2,
        "relations": {
            "pos_family": [],
            "synonym": ["clarify", "elaborate", "fluent"],
            "confusable": ["article"],
        },
    },
    "infer": {
        "ipa": "/ɪnˈfɜːr/",
        "pos": "動",
        "zh_brief": "推斷；推論",
        "defs": [
            ("動", "推斷、推理得出", "deduce or conclude information from evidence and reasoning"),
        ],
        "examples": [
            ("Readers can often infer the meaning of a new word from its surrounding sentence.", "讀者往往能從周圍的句子推斷出新單字的意思。"),
        ],
        "inflections": [
            ("第三人稱單數", "infers"),
            ("過去式", "inferred"),
            ("過去分詞", "inferred"),
            ("現在分詞", "inferring"),
        ],
        "freq": 4.1,
        "relations": {
            "pos_family": ["inference"],
            "synonym": ["interpret", "discern"],
            "confusable": ["inherent"],
        },
    },
    "inference": {
        "ipa": "/ˈɪnfərəns/",
        "pos": "名",
        "zh_brief": "推論；推理運算",
        "defs": [
            ("名", "推論、結論", "a conclusion reached on the basis of evidence and reasoning"),
            ("名", "（AI）模型推論運算", "the process of running a trained model to generate predictions"),
        ],
        "examples": [
            ("Users rarely notice the complex inference happening beneath a calm interface.", "使用者幾乎不會察覺沉靜介面底下正在進行複雜的推論運算。"),
        ],
        "inflections": [("複數", "inferences")],
        "freq": 4.2,
        "relations": {
            "pos_family": ["infer"],
            "synonym": ["perception", "comprehension"],
            "confusable": ["coherence"],
        },
    },
    "cognitive": {
        "ipa": "/ˈkɒɡnətɪv/",
        "pos": "形",
        "zh_brief": "認知的；思考理解的",
        "defs": [
            ("形", "認知的、與心智思考相關的", "relating to the mental processes of perception, memory, and reasoning"),
        ],
        "examples": [
            ("Hiding related words by default lowers cognitive load during first reading.", "預設折疊關聯字能降低初次閱讀時的認知負荷。"),
        ],
        "inflections": [],
        "freq": 4.6,
        "relations": {
            "pos_family": [],
            "synonym": ["logical"],
            "confusable": [],
        },
    },
    "neural": {
        "ipa": "/ˈnjʊərəl/",
        "pos": "形",
        "zh_brief": "神經的；類神經網路的",
        "defs": [
            ("形", "神經系統的、類神經網路的", "relating to a nerve, the nervous system, or artificial neural networks"),
        ],
        "examples": [
            ("Modern neural architectures process whole paragraphs in parallel.", "現代類神經架構能並行處理整個段落。"),
        ],
        "inflections": [],
        "freq": 4.4,
        "relations": {
            "pos_family": [],
            "synonym": [],
            "confusable": [],
        },
    },
    "mechanism": {
        "ipa": "/ˈmekənɪzəm/",
        "pos": "名",
        "zh_brief": "機制；機械裝置",
        "defs": [
            ("名", "機制、運作原理", "a natural or established process by which something takes place"),
            ("名", "機械裝置", "a system of parts working together in a machine"),
        ],
        "examples": [
            ("The attention mechanism lets the model weigh every word in context.", "注意力機制讓模型能在語境中權衡每一個字。"),
        ],
        "inflections": [("複數", "mechanisms")],
        "freq": 4.7,
        "relations": {
            "pos_family": [],
            "synonym": ["structure", "framework"],
            "confusable": [],
        },
    },
    "elaborate": {
        "ipa": "/ɪˈlæbəreɪt/",
        "pos": "動",
        "zh_brief": "詳細說明；精巧的",
        "defs": [
            ("動", "詳細說明、進一步闡述", "develop or present a theory, policy, or detail in greater depth"),
            ("形", "精巧細緻的、詳盡的", "involving many carefully arranged parts or details"),
        ],
        "examples": [
            ("The author used a clear example to elaborate on the core hypothesis.", "作者用一個清楚的例子來詳細說明核心假設。"),
        ],
        "inflections": [
            ("第三人稱單數", "elaborates"),
            ("過去式", "elaborated"),
            ("過去分詞", "elaborated"),
            ("現在分詞", "elaborating"),
        ],
        "freq": 4.3,
        "relations": {
            "pos_family": [],
            "synonym": ["clarify", "articulate", "comprehensive"],
            "confusable": ["deliberate"],
        },
    },
    "acquire": {
        "ipa": "/əˈkwaɪər/",
        "pos": "動",
        "zh_brief": "習得；獲得",
        "defs": [
            ("動", "習得、學會（技能或語言）", "learn or develop a skill, habit, or quality"),
            ("動", "獲得、取得", "buy or obtain an asset or object for oneself"),
        ],
        "examples": [
            ("Learners acquire natural phrasing by reading essays on topics they love.", "學習者透過閱讀自己喜愛主題的文章來習得自然措辭。"),
        ],
        "inflections": [
            ("第三人稱單數", "acquires"),
            ("過去式", "acquired"),
            ("過去分詞", "acquired"),
            ("現在分詞", "acquiring"),
        ],
        "freq": 4.6,
        "relations": {
            "pos_family": [],
            "synonym": ["learn", "absorb", "accept"],
            "confusable": [],
        },
    },
    "reinforce": {
        "ipa": "/ˌriːɪnˈfɔːrs/",
        "pos": "動",
        "zh_brief": "強化；鞏固",
        "defs": [
            ("動", "強化、鞏固、加強", "strengthen or support an idea, habit, or structure"),
        ],
        "examples": [
            ("Encountering a word in a new paragraph reinforces long-term clarity.", "在新的段落裡再次遇見一個字，能強化長期的理解清晰度。"),
        ],
        "inflections": [
            ("第三人稱單數", "reinforces"),
            ("過去式", "reinforced"),
            ("過去分詞", "reinforced"),
            ("現在分詞", "reinforcing"),
        ],
        "freq": 4.3,
        "relations": {
            "pos_family": [],
            "synonym": ["advance", "retain"],
            "confusable": [],
        },
    },
    "interpret": {
        "ipa": "/ɪnˈtɜːrprɪt/",
        "pos": "動",
        "zh_brief": "解讀；詮釋；口譯",
        "defs": [
            ("動", "解讀、詮釋、理解含義", "explain or understand the meaning of information or actions"),
            ("動", "口譯、翻譯", "translate orally between speakers of different languages"),
        ],
        "examples": [
            ("Two readers may interpret the same subtle remark in slightly different ways.", "兩位讀者對同一句微妙評論可能會有略微不同的解讀。"),
        ],
        "inflections": [
            ("第三人稱單數", "interprets"),
            ("過去式", "interpreted"),
            ("過去分詞", "interpreted"),
            ("現在分詞", "interpreting"),
        ],
        "freq": 4.6,
        "relations": {
            "pos_family": [],
            "synonym": ["translate", "understand", "perceive"],
            "confusable": [],
        },
    },
    "synthesize": {
        "ipa": "/ˈsɪnθəsaɪz/",
        "pos": "動",
        "zh_brief": "綜合；整合；合成",
        "defs": [
            ("動", "綜合、整合（資訊或觀點）", "combine a number of ideas or sources into a coherent whole"),
            ("動", "合成（物質或聲音）", "make something by synthesis, especially chemically or electronically"),
        ],
        "examples": [
            ("Good notes help you synthesize insights from several research articles.", "良好的筆記能幫助你整合多篇研究文章的見解。"),
        ],
        "inflections": [
            ("第三人稱單數", "synthesizes"),
            ("過去式", "synthesized"),
            ("過去分詞", "synthesized"),
            ("現在分詞", "synthesizing"),
        ],
        "freq": 3.9,
        "relations": {
            "pos_family": [],
            "synonym": ["transform", "structure"],
            "confusable": [],
        },
    },
    "paradigm": {
        "ipa": "/ˈpærədaɪm/",
        "pos": "名",
        "zh_brief": "典範；思維模式",
        "defs": [
            ("名", "典範、典型模式、思維框架", "a typical example, pattern, or underlying framework of something"),
        ],
        "examples": [
            ("Sentence-focused reading offers a calmer paradigm than pop-up translation tools.", "逐句聚焦閱讀提供了一種比彈跳翻譯工具更沉靜的閱讀典範。"),
        ],
        "inflections": [("複數", "paradigms")],
        "freq": 4.1,
        "relations": {
            "pos_family": [],
            "synonym": ["framework", "model"],
            "confusable": [],
        },
    },
    "phenomenon": {
        "ipa": "/fəˈnɒmɪnən/",
        "pos": "名",
        "zh_brief": "現象；非凡事物",
        "defs": [
            ("名", "現象、可觀察的事實或事件", "a fact or situation that is observed to exist or happen"),
        ],
        "examples": [
            ("Spacing effect is a well-documented phenomenon in memory research.", "間隔效應是記憶研究中獲得充分證實的現象。"),
        ],
        "inflections": [("複數", "phenomena")],
        "freq": 4.5,
        "relations": {
            "pos_family": [],
            "synonym": ["setting"],
            "confusable": [],
        },
    },
    "empirical": {
        "ipa": "/ɪmˈpɪrɪkl/",
        "pos": "形",
        "zh_brief": "實證的；經驗依據的",
        "defs": [
            ("形", "實證的、以觀察或實驗為根據的", "based on observation or experience rather than pure theory"),
        ],
        "examples": [
            ("The paper provides empirical support for deliberate sentence-by-sentence study.", "這篇論文為刻意逐句學習提供了實證支持。"),
        ],
        "inflections": [],
        "freq": 4.1,
        "relations": {
            "pos_family": [],
            "synonym": ["reliable", "logical"],
            "confusable": [],
        },
    },
    "hypothesis": {
        "ipa": "/haɪˈpɒθəsɪs/",
        "pos": "名",
        "zh_brief": "假設；假說",
        "defs": [
            ("名", "假設、假說（待驗證的推論）", "a proposed explanation made as a starting point for further investigation"),
        ],
        "examples": [
            ("Researchers tested the hypothesis against empirical reading data.", "研究人員以實證閱讀數據檢驗了這項假說。"),
        ],
        "inflections": [("複數", "hypotheses")],
        "freq": 4.4,
        "relations": {
            "pos_family": [],
            "synonym": ["inference"],
            "confusable": [],
        },
    },
    "criterion": {
        "ipa": "/kraɪˈtɪəriən/",
        "pos": "名",
        "zh_brief": "準則；評量標準",
        "defs": [
            ("名", "準則、標準、判準", "a principle or standard by which something may be judged or decided"),
        ],
        "examples": [
            ("Clarity of explanation is the main criterion for choosing an example sentence.", "解釋是否清晰是挑選例句的主要準則。"),
        ],
        "inflections": [("複數", "criteria")],
        "freq": 4.1,
        "relations": {
            "pos_family": [],
            "synonym": ["framework"],
            "confusable": [],
        },
    },
}

# Compact glossary entries covering ALL prototype REL_GLOSSARY targets so every
# relation target is a full, rich dictionary entry with IPA, Traditional Chinese
# gloss, English definition, example, and inflections.
# Tuple format: (ipa, pos, zh_brief, en_def, ex_en, ex_zh, freq, inflections)
GLOSSARY_ENTRIES: dict[str, tuple[str, str, str, str, str, str, float, list[tuple[str, str]]]] = {
    "adoption": ("/əˈdɒpʃən/", "名", "採用；收養", "the action or fact of adopting something", "Rapid adoption of offline tools improved daily study habits.", "快速採用離線工具改善了日常學習習慣。", 4.5, [("複數", "adoptions")]),
    "embrace": ("/ɪmˈbreɪs/", "動", "接納；擁抱", "accept or support willingly and enthusiastically", "Thoughtful readers embrace a slower pace for complex texts.", "細心的讀者會欣然接受較慢的節奏來閱讀複雜文本。", 4.6, [("第三人稱單數", "embraces"), ("過去式", "embraced"), ("過去分詞", "embraced"), ("現在分詞", "embracing")]),
    "accept": ("/əkˈsept/", "動", "接受；認可", "consent to receive or undertake something", "It takes patience to accept that fluency builds gradually.", "需要耐心接受流暢度是逐步累積而成的。", 5.3, [("第三人稱單數", "accepts"), ("過去式", "accepted"), ("過去分詞", "accepted"), ("現在分詞", "accepting")]),
    "converter": ("/kənˈvɜːrtər/", "名", "轉換器", "a device or program that converts data or energy", "A simple converter turns plain notes into clean review cards.", "簡單的轉換器能把純文字筆記變成清爽的複習卡片。", 3.8, [("複數", "converters")]),
    "transporter": ("/trænsˈpɔːrtər/", "名", "運輸器；運送者", "a vehicle or system used to transport goods", "The heavy transporter carried equipment across the harbor.", "大型運輸車將設備運過海港。", 3.4, [("複數", "transporters")]),
    "transmitter": ("/trænzˈmɪtər/", "名", "發射器；傳送裝置", "a device that generates and transmits signals", "The radio transmitter sent a clear signal across the valley.", "無線電發射器將清晰訊號傳送過山谷。", 3.7, [("複數", "transmitters")]),
    "transfer": ("/trænsˈfɜːr/", "動", "轉移；傳送", "move from one place to another", "You can transfer your backup database directly to another Mac.", "你可以直接將備份資料庫轉移到另一台 Mac。", 5.0, [("第三人稱單數", "transfers"), ("過去式", "transferred"), ("過去分詞", "transferred"), ("現在分詞", "transferring")]),
    "transmit": ("/trænzˈmɪt/", "動", "傳輸；傳遞", "cause to pass on from one place or person to another", "Offline lookup works locally without needing to transmit private text.", "離線查字在本機運作，不需向外傳輸私人文章內容。", 4.2, [("第三人稱單數", "transmits"), ("過去式", "transmitted"), ("過去分詞", "transmitted"), ("現在分詞", "transmitting")]),
    "transportation": ("/ˌtrænspərˈteɪʃən/", "名", "運輸；交通工具", "the action of moving people or goods from place to place", "Public transportation gives commuters quiet minutes to read.", "大眾運輸讓通勤族有一段安靜閱讀的時光。", 4.7, []),
    "tailor": ("/ˈteɪlər/", "動", "量身調整；訂製", "make or adapt for a particular purpose or person", "You can tailor font size and theme to suit evening reading.", "你可以量身調整字級與主題，以符合夜間閱讀需求。", 4.2, [("第三人稱單數", "tailors"), ("過去式", "tailored"), ("過去分詞", "tailored"), ("現在分詞", "tailoring")]),
    "skilled": ("/skɪld/", "形", "熟練的；有技能的", "having or showing the knowledge and ability to do something well", "Skilled readers spot key arguments on the first pass.", "熟練的讀者第一次閱讀就能看出核心論點。", 4.5, []),
    "adjustment": ("/əˈdʒʌstmənt/", "名", "調整；校準", "a small alteration or movement made to achieve a desired result", "One tiny typography adjustment made the entire page easier to read.", "排版上的一個微小調整讓整頁文字好讀許多。", 4.5, [("複數", "adjustments")]),
    "flexible": ("/ˈfleksəbl/", "形", "靈活的；有彈性的", "capable of bending or adapting easily to change", "A flexible workflow adapts to both quick articles and long papers.", "有彈性的流程能同時應對短文與長篇論文。", 4.7, []),
    "adoptive": ("/əˈdɒptɪv/", "形", "收養的；採用的", "related by adoption", "Her adoptive parents filled the house with English storybooks.", "她的養父母在屋裡放滿了英文故事書。", 3.5, []),
    "tune": ("/tjuːn/", "動", "微調；調音", "adjust precisely for optimal performance", "Developers tune the spacing so every line breathes naturally.", "開發者微調行距，讓每一行文字都能自然呼吸。", 4.5, [("第三人稱單數", "tunes"), ("過去式", "tuned"), ("過去分詞", "tuned"), ("現在分詞", "tuning")]),
    "adjoin": ("/əˈdʒɔɪn/", "動", "鄰接；毗連", "be next to and joined with", "The quiet reading room adjoins the main library hall.", "安靜的閱覽室鄰接圖書館主廳。", 3.1, [("第三人稱單數", "adjoins"), ("過去式", "adjoined"), ("過去分詞", "adjoined"), ("現在分詞", "adjoining")]),
    "modification": ("/ˌmɒdɪfɪˈkeɪʃən/", "名", "修改；局部更動", "the action of modifying something", "Every modification to the schema is checked by automated tests.", "資料庫結構的每一次修改都會經過自動化測試驗證。", 4.2, [("複數", "modifications")]),
    "revise": ("/rɪˈvaɪz/", "動", "修訂；複習", "reconsider and alter something in the light of further evidence", "It helps to revise newly saved words after a day or two.", "隔一兩天後複習剛收錄的單字很有幫助。", 4.2, [("第三人稱單數", "revises"), ("過去式", "revised"), ("過去分詞", "revised"), ("現在分詞", "revising")]),
    "mollify": ("/ˈmɒlɪfaɪ/", "動", "安撫；緩和", "appease the anger or anxiety of someone", "A calm explanation helped mollify the frustrated reader.", "平靜的說明安撫了感到挫敗的讀者。", 2.9, [("第三人稱單數", "mollifies"), ("過去式", "mollified"), ("過去分詞", "mollified"), ("現在分詞", "mollifying")]),
    "alteration": ("/ˌɔːltəˈreɪʃən/", "名", "更動；修改", "the action or process of altering or being altered", "A subtle alteration in wording completely changed the tone.", "措辭上的細微更動徹底改變了語氣。", 3.9, [("複數", "alterations")]),
    "altar": ("/ˈɔːltər/", "名", "祭壇", "a table or flat-topped block used as the focus for a religious ritual", "Fresh flowers rested quietly on the stone altar.", "鮮花安靜地擺放在石造祭壇上。", 4.0, [("複數", "altars")]),
    "transition": ("/trænˈzɪʃən/", "名", "過渡；轉變", "the process or period of changing from one state to another", "A smooth transition between sentences keeps the reader engaged.", "句子之間的平滑過渡能讓讀者保持投入。", 4.8, [("複數", "transitions")]),
    "shaft": ("/ʃɑːft/", "名", "軸桿；光束", "a long narrow part or a ray of light", "A warm shaft of afternoon light crossed the wooden desk.", "一道溫暖的午後光束灑在木書桌上。", 4.1, [("複數", "shafts")]),
    "swift": ("/swɪft/", "形", "迅速的；敏捷的", "happening quickly or promptly", "Local lookup delivers a swift response with zero latency.", "本機查字帶來零延遲的迅速回應。", 4.4, [("比較級", "swifter"), ("最高級", "swiftest")]),
    "gradually": ("/ˈɡrædʒuəli/", "副", "逐漸地；逐步地", "in a gradual way; slowly and by degrees", "Unfamiliar expressions gradually become second nature through reading.", "陌生表達會在閱讀過程中逐漸變得自然熟悉。", 4.7, []),
    "steady": ("/ˈstedi/", "形", "穩定的；持續的", "firmly fixed, supported, or balanced; regular and continuous", "Steady daily practice beats occasional cramming every time.", "穩定持續的每日練習永遠勝過偶爾臨時抱佛腳。", 4.7, [("比較級", "steadier"), ("最高級", "steadiest")]),
    "graduate": ("/ˈɡrædʒueɪt/", "動", "畢業；逐步晉升", "successfully complete an academic degree or course", "She plans to graduate with a degree in cognitive science.", "她計畫以認知科學學位畢業。", 4.7, [("第三人稱單數", "graduates"), ("過去式", "graduated"), ("過去分詞", "graduated"), ("現在分詞", "graduating")]),
    "subtlety": ("/ˈsʌtlti/", "名", "微妙之處；細膩", "the quality or state of being subtle", "Translation often loses the subtlety of the original sentence.", "翻譯往往會流失原句的微妙之處。", 3.7, [("複數", "subtleties")]),
    "nuanced": ("/ˈnjuːɑːnst/", "形", "細膩的；有層次的", "characterized by subtle shades of meaning or expression", "The essay offers a nuanced view of modern reading habits.", "這篇文章對現代閱讀習慣提出了細膩而有層次的看法。", 3.9, []),
    "delicate": ("/ˈdelɪkət/", "形", "細緻的；微妙的", "very fine in texture or structure; requiring careful handling", "Good design maintains a delicate balance between focus and context.", "優秀的設計在專注與上下文之間維持細緻的平衡。", 4.5, []),
    "understated": ("/ˌʌndərˈsteɪtɪd/", "形", "低調克制的", "presented or expressed in a subtle and effective way", "Warm paper tones give the reading view an understated calm.", "暖紙色調為閱讀畫面帶來低調克制的沉靜感。", 3.6, []),
    "shuttle": ("/ˈʃʌtl/", "動", "穿梭往返；接駁車", "travel regularly between two or more places", "Readers no longer need to shuttle between browser tabs to look up words.", "讀者不再需要在瀏覽器分頁之間來回穿梭查字。", 4.2, [("第三人稱單數", "shuttles"), ("過去式", "shuttled"), ("過去分詞", "shuttled"), ("現在分詞", "shuttling")]),
    "settle": ("/ˈsetl/", "動", "安定；解決", "become calm or quiet; resolve or reach an agreement", "Let your eyes settle on one sentence before checking the translation.", "先讓雙眼安定在單一句子上，再查看翻譯。", 4.9, [("第三人稱單數", "settles"), ("過去式", "settled"), ("過去分詞", "settled"), ("現在分詞", "settling")]),
    "shade": ("/ʃeɪd/", "名", "細微差異；陰影", "a slight degree of difference in meaning; comparative darkness", "Learning synonyms helps you notice every shade of meaning.", "學習同義字能幫助你察覺語意上的每一分細微差異。", 4.5, [("複數", "shades")]),
    "nuisance": ("/ˈnjuːsəns/", "名", "討厭的事；干擾", "a person, thing, or circumstance causing inconvenience", "Frequent pop-up ads are a major nuisance while reading online.", "頻繁的彈跳廣告是線上閱讀時的一大干擾。", 4.0, [("複數", "nuisances")]),
    "perception": ("/pərˈsepʃən/", "名", "感知；認知看法", "the ability to see, hear, or become aware of something", "Clear layout changes our perception of how hard an article is.", "清晰的版面會改變我們對文章難度的感知。", 4.6, [("複數", "perceptions")]),
    "notice": ("/ˈnoʊtɪs/", "動", "注意到；察覺", "become aware of", "Once you collect a word, you start to notice it everywhere.", "一旦你收錄了一個單字，就會開始在各處注意到它。", 5.3, [("第三人稱單數", "notices"), ("過去式", "noticed"), ("過去分詞", "noticed"), ("現在分詞", "noticing")]),
    "receive": ("/rɪˈsiːv/", "動", "收到；接受", "be given, presented with, or paid something", "The app works offline even when you cannot receive a signal.", "即使收不到訊號，這款應用程式依然可以離線運作。", 5.3, [("第三人稱單數", "receives"), ("過去式", "received"), ("過去分詞", "received"), ("現在分詞", "receiving")]),
    "discernment": ("/dɪˈsɜːrnmənt/", "名", "洞察力；辨別力", "the ability to judge well and distinguish subtle differences", "Careful reading cultivates discernment between near-synonyms.", "細讀能培養辨別近義詞差異的洞察力。", 3.4, []),
    "distinguish": ("/dɪˈstɪŋɡwɪʃ/", "動", "區分；辨別", "recognize or treat as different", "Side-by-side notes make it easy to distinguish adapt from adopt.", "並列對照筆記讓人輕鬆區分 adapt 與 adopt。", 4.5, [("第三人稱單數", "distinguishes"), ("過去式", "distinguished"), ("過去分詞", "distinguished"), ("現在分詞", "distinguishing")]),
    "concern": ("/kənˈsɜːrn/", "名", "關心；顧慮", "anxiety, worry, or a matter of interest", "Privacy is no longer a concern when all dictionaries live locally.", "當所有詞典都儲存在本機時，隱私就不再是顧慮。", 5.1, [("複數", "concerns")]),
    "move": ("/muːv/", "動", "移動；前進", "go in a specified direction or manner", "Use arrow keys to move smoothly from one sentence to the next.", "使用方向鍵即可在句子之間流暢移動。", 5.8, [("第三人稱單數", "moves"), ("過去式", "moved"), ("過去分詞", "moved"), ("現在分詞", "moving")]),
    "proceed": ("/prəˈsiːd/", "動", "繼續前進；進行", "begin or continue a course of action", "Once you understand the sentence, proceed directly to the next line.", "理解這一句之後，直接繼續前進到下一行。", 4.6, [("第三人稱單數", "proceeds"), ("過去式", "proceeded"), ("過去分詞", "proceeded"), ("現在分詞", "proceeding")]),
    "do": ("/duː/", "動", "做；執行", "perform an action or task", "Short daily sessions do more for memory than rare marathons.", "簡短的每日閱讀對記憶的幫助大過偶爾一次苦讀。", 6.6, [("第三人稱單數", "does"), ("過去式", "did"), ("過去分詞", "done"), ("現在分詞", "doing")]),
    "shape": ("/ʃeɪp/", "動", "塑造；形狀", "give a particular form or character to", "The books we read quietly shape the way we think.", "我們閱讀的書籍會悄然塑造我們的思考方式。", 5.1, [("第三人稱單數", "shapes"), ("過去式", "shaped"), ("過去分詞", "shaped"), ("現在分詞", "shaping")]),
    "redefine": ("/ˌriːdɪˈfaɪn/", "動", "重新定義", "define again or differently", "Local AI tools redefine how smoothly learners study foreign texts.", "本機智慧工具重新定義了學習者閱讀外語文本的流暢度。", 4.0, [("第三人稱單數", "redefines"), ("過去式", "redefined"), ("過去分詞", "redefined"), ("現在分詞", "redefining")]),
    "escape": ("/ɪˈskeɪp/", "動", "逃離；退出", "break free from confinement or control", "Press Escape to close lookup panels and return to calm reading.", "按下 Escape 鍵即可關閉查詞區，回到純淨閱讀。", 5.0, [("第三人稱單數", "escapes"), ("過去式", "escaped"), ("過去分詞", "escaped"), ("現在分詞", "escaping")]),
    "count": ("/kaʊnt/", "動", "重要；計算", "be significant; determine the total number of", "Ignored words never count toward your active vocabulary statistics.", "已忽略的字永遠不會計入你的主動單字統計。", 5.2, [("第三人稱單數", "counts"), ("過去式", "counted"), ("過去分詞", "counted"), ("現在分詞", "counting")]),
    "manner": ("/ˈmænər/", "名", "方式；舉止", "a way in which a thing is done or happens", "The dictionary presents definitions in a concise and calm manner.", "這本詞典以簡潔沉靜的方式呈現釋義。", 4.8, [("複數", "manners")]),
    "master": ("/ˈmæstər/", "動", "精通；掌握", "acquire complete knowledge or skill in", "Reading widely is the surest way to master nuanced phrasing.", "廣泛閱讀是掌握細膩措辭最可靠的方法。", 5.0, [("第三人稱單數", "masters"), ("過去式", "mastered"), ("過去分詞", "mastered"), ("現在分詞", "mastering")]),
    "architectural": ("/ˌɑːrkɪˈtektʃərəl/", "形", "架構的；建築的", "relating to architecture or structural design", "A clear architectural boundary keeps core logic reusable across platforms.", "清晰的架構邊界讓核心邏輯能跨平台重複使用。", 4.1, []),
    "structure": ("/ˈstrʌktʃər/", "名", "結構；構造", "the arrangement of and relations between parts of something complex", "Seeing sentence structure clearly makes long clauses less intimidating.", "看清句子結構能讓長子句不再令人卻步。", 5.1, [("複數", "structures")]),
    "framework": ("/ˈfreɪmwɜːrk/", "名", "框架；架構體系", "a basic structure underlying a system or concept", "A minimal framework makes it easier to evolve the app over time.", "極簡的框架讓應用程式更容易隨時間演進。", 4.8, [("複數", "frameworks")]),
    "agriculture": ("/ˈæɡrɪkʌltʃər/", "名", "農業", "the science or practice of farming", "Modern agriculture relies heavily on weather sensors and data.", "現代農業高度仰賴氣象感測器與數據。", 4.4, []),
    "contextual": ("/kənˈtekstʃuəl/", "形", "語境的；上下文的", "depending on or relating to the circumstances or context", "Contextual examples stick in memory far longer than bare word lists.", "帶有語境的例句在記憶中停留的時間遠勝過枯燥單字表。", 3.9, []),
    "background": ("/ˈbækɡraʊnd/", "名", "背景；底色", "the circumstances or situation prevailing at a time", "Warm paper background tones reduce glare during evening study.", "暖紙底色能降低夜間學習時的螢幕眩光。", 5.2, [("複數", "backgrounds")]),
    "setting": ("/ˈsetɪŋ/", "名", "情境；設定", "the place or type of surroundings where something is positioned", "Open the settings pane to switch themes or back up your database.", "開啟設定頁即可切換主題或備份你的資料庫。", 5.1, [("複數", "settings")]),
    "contest": ("/ˈkɒntest/", "名", "競賽；競爭", "an event in which people compete for supremacy", "The essay contest attracted entries from fifty universities.", "這場徵文競賽吸引了五十所大學的投稿。", 4.7, [("複數", "contests")]),
    "content": ("/ˈkɒntent/", "名", "內容；滿足的", "the things that are held or included in something", "Read authentic English content that genuinely sparks your curiosity.", "閱讀真正能激發你好奇心的道地英文內容。", 5.3, [("複數", "contents")]),
    "attentive": ("/əˈtentɪv/", "形", "專注的；留心的", "paying close attention to something", "Attentive reading uncovers subtle connections between paragraphs.", "專注閱讀能發掘段落之間細微的關聯。", 3.9, []),
    "focus": ("/ˈfoʊkəs/", "名", "聚焦；專注點", "the center of interest or activity", "Sentence-level focus keeps your eyes anchored on one idea at a time.", "逐句聚焦讓你的視線一次錨定在一個概念上。", 5.4, [("複數", "focuses"), ("過去式", "focused"), ("過去分詞", "focused"), ("現在分詞", "focusing")]),
    "intention": ("/ɪnˈtenʃən/", "名", "意圖；目的", "a thing intended; an aim or plan", "Her intention was to read ten pages in English every week.", "她的計畫是每週讀完十頁英文文章。", 4.7, [("複數", "intentions")]),
    "coherence": ("/koʊˈhɪərəns/", "名", "連貫性；一致性", "the quality of being logical and consistent", "Good paragraph transitions preserve narrative coherence.", "良好的段落過渡能維持敘事的連貫性。", 4.0, []),
    "consistent": ("/kənˈsɪstənt/", "形", "一致的；持續穩定的", "acting or done in the same way over time", "Consistent daily exposure builds lasting reading fluency.", "持續穩定的每日接觸能建立持久的閱讀流暢度。", 4.9, []),
    "logical": ("/ˈlɒdʒɪkl/", "形", "合邏輯的；條理分明的", "of or according to the rules of logic or formal argument", "A logical order of sections makes technical docs effortless to follow.", "合乎邏輯的章節順序讓技術文件輕鬆易懂。", 4.7, []),
    "inherent": ("/ɪnˈhɪərənt/", "形", "固有的；內在的", "existing in something as a permanent, essential attribute", "Every language has inherent nuances that resist literal translation.", "每種語言都有難以逐字直譯的固有語意層次。", 4.3, []),
    "frictionless": ("/ˈfrɪkʃənləs/", "形", "無阻力的；順暢無礙的", "achieved with or involving little difficulty or effort", "Inline lookup creates a frictionless rhythm while reading.", "行內展開查詞在閱讀時營造出順暢無礙的節奏。", 3.4, []),
    "resistance": ("/rɪˈzɪstəns/", "名", "阻力；抗拒", "the refusal to accept or complying; an opposing force", "Lower visual resistance encourages longer reading sessions.", "較低的視覺阻力能鼓勵更長時間的閱讀。", 4.8, []),
    "drag": ("/dræɡ/", "名", "拖曳阻力；拖累", "the action of pulling or something that slows progress", "Slow network lookups create a constant drag on reading momentum.", "緩慢的網路查詞會不斷拖累閱讀節奏。", 4.6, [("過去式", "dragged"), ("過去分詞", "dragged"), ("現在分詞", "dragging")]),
    "fiction": ("/ˈfɪkʃən/", "名", "小說；虛構作品", "literature that describes imaginary events and people", "Reading short fiction exposes you to natural dialogue and idioms.", "閱讀短篇小說能讓你接觸自然的對話與慣用語。", 4.8, []),
    "fraction": ("/ˈfrækʃən/", "名", "微小部分；分數", "a small or tiny part, amount, or proportion", "Local SQLite queries finish in a fraction of a millisecond.", "本機 SQLite 查詢在不到一毫秒內即可完成。", 4.5, [("複數", "fractions")]),
    "deliberately": ("/dɪˈlɪbərətli/", "副", "刻意地；從容地", "consciously and intentionally; carefully", "We deliberately keep the toolbar minimal so the text stays primary.", "我們刻意讓工具列保持極簡，讓文章內容始終是主角。", 4.4, []),
    "intentional": ("/ɪnˈtenʃənl/", "形", "有意的；刻意的", "done on purpose; deliberate", "Every spacing decision in the reading view is intentional.", "閱讀畫面中的每一個間距設計都是有意為之。", 4.2, []),
    "measured": ("/ˈmeʒərd/", "形", "從容審慎的；有節制的", "having a slow, regular rhythm; carefully considered", "She spoke in a calm, measured tone throughout the discussion.", "她在整場討論中始終以平靜從容的語氣發言。", 4.4, []),
    "deliver": ("/dɪˈlɪvər/", "動", "傳遞；交付", "provide or hand over something promised or expected", "Offline tools deliver instant answers without waiting on a server.", "離線工具不必等待伺服器就能即時交付結果。", 5.0, [("第三人稱單數", "delivers"), ("過去式", "delivered"), ("過去分詞", "delivered"), ("現在分詞", "delivering")]),
    "retain": ("/rɪˈteɪn/", "動", "保留；記住", "continue to have; keep in memory", "Seeing words in context helps you retain them far better.", "在語境中看見單字能幫助你更牢固地記住它們。", 4.6, [("第三人稱單數", "retains"), ("過去式", "retained"), ("過去分詞", "retained"), ("現在分詞", "retaining")]),
    "recall": ("/rɪˈkɔːl/", "名", "回想；記憶提取", "the action or faculty of remembering something", "Active recall strengthens memory traces every time you revisit a word.", "每次重溫單字時，主動回想都會強化記憶痕跡。", 4.8, [("第三人稱單數", "recalls"), ("過去式", "recalled"), ("過去分詞", "recalled"), ("現在分詞", "recalling")]),
    "memory": ("/ˈmeməri/", "名", "記憶；記憶力", "the faculty by which the mind stores and remembers information", "Associating related words gives your memory more paths back to each term.", "連結相關單字能為你的記憶提供更多回想路徑。", 5.3, [("複數", "memories")]),
    "scan": ("/skæn/", "動", "掃視；瀏覽", "look at all parts of something carefully or quickly", "Scan the title first to set expectations for the whole article.", "先掃視標題，為整篇文章建立閱讀預期。", 4.6, [("第三人稱單數", "scans"), ("過去式", "scanned"), ("過去分詞", "scanned"), ("現在分詞", "scanning")]),
    "browse": ("/braʊz/", "動", "瀏覽；隨意翻閱", "survey goods or text in a leisurely and casual way", "You can browse your vocabulary library by familiarity or search term.", "你可以依熟悉度或關鍵字瀏覽自己的單字庫。", 4.3, [("第三人稱單數", "browses"), ("過去式", "browsed"), ("過去分詞", "browsed"), ("現在分詞", "browsing")]),
    "slim": ("/slɪm/", "形", "纖細的；精簡的", "gracefully thin; small in degree or size", "A slim sidebar leaves generous room for wide-column reading.", "精簡的側邊欄為寬幅閱讀留出充裕空間。", 4.4, [("比較級", "slimmer"), ("最高級", "slimmest")]),
    "skip": ("/skɪp/", "動", "跳過；略過", "omit or pass over something", "You can mark names as ignored so highlights skip them cleanly.", "你可以將人名標為已忽略，讓螢光筆俐落略過它們。", 4.7, [("第三人稱單數", "skips"), ("過去式", "skipped"), ("過去分詞", "skipped"), ("現在分詞", "skipping")]),
    "comprehend": ("/ˌkɒmprɪˈhend/", "動", "理解；領會", "grasp mentally; understand fully", "Breaking a dense paragraph into single lines makes it easier to comprehend.", "把密集的段落拆成單句，更容易完全理解。", 4.1, [("第三人稱單數", "comprehends"), ("過去式", "comprehended"), ("過去分詞", "comprehended"), ("現在分詞", "comprehending")]),
    "comprehensive": ("/ˌkɒmprɪˈhensɪv/", "形", "全面的；詳盡的", "complete and including everything that is necessary", "A comprehensive offline dictionary covers both everyday and academic words.", "全面的離線詞典同時涵蓋日常與學術詞彙。", 4.7, []),
    "understanding": ("/ˌʌndərˈstændɪŋ/", "名", "理解；體諒", "the ability to understand something; comprehension", "Deep understanding grows from encountering ideas across multiple contexts.", "深刻的理解來自於在多種語境中反覆接觸概念。", 5.2, [("複數", "understandings")]),
    "grasp": ("/ɡræsp/", "名", "掌握；理解", "a firm hold or thorough understanding of something", "Once you have a firm grasp of core roots, new words unlock quickly.", "一旦牢固掌握核心字根，新單字就能迅速解鎖。", 4.4, [("第三人稱單數", "grasps"), ("過去式", "grasped"), ("過去分詞", "grasped"), ("現在分詞", "grasping")]),
    "compression": ("/kəmˈpreʃən/", "名", "壓縮；精簡", "the action of compressing or reducing in size", "Compact compression keeps the bundled offline database small.", "高效率的壓縮讓隨 App 打包的離線資料庫保持小巧。", 4.1, []),
    "fragment": ("/ˈfræɡmənt/", "名", "碎片；片段", "a small part broken off or separated from something", "Even a short fragment of text can illustrate how a verb behaves.", "即便是短短一段文字片段，也能展現動詞的用法。", 4.3, [("複數", "fragments")]),
    "scattered": ("/ˈskætərd/", "形", "零散的；分散的", "occurring or found at intervals or various locations", "Collecting words in one place replaces scattered paper notes.", "把單字集中在單一地方取代了零散的紙本筆記。", 4.4, []),
    "broken": ("/ˈbroʊkən/", "形", "破碎的；中斷的", "having been fractured or damaged; interrupted", "Pop-up dialogs often leave a reader's concentration broken.", "彈跳視窗常會打斷讀者的專注力。", 5.1, []),
    "fragrant": ("/ˈfreɪɡrənt/", "形", "芳香的；清香的", "having a pleasant or sweet smell", "A cup of fragrant tea sat beside the open notebook.", "一杯清香的茶擺在攤開的筆記本旁。", 3.7, []),
    "immersion": ("/ɪˈmɜːrʃən/", "名", "沉浸；全神投入", "deep mental involvement in something", "Daily reading immersion builds intuition that grammar rules alone cannot.", "每日沉浸式閱讀能建立單靠文法規則無法養成的語感。", 4.0, []),
    "immersive": ("/ɪˈmɜːrsɪv/", "形", "沉浸式的", "providing complete engagement in an experience", "A distraction-free canvas turns short articles into an immersive study session.", "無干擾的版面讓短文也能成為沉浸式的學習時光。", 4.0, []),
    "absorb": ("/əbˈzɔːrb/", "動", "吸收；全神貫注", "take in or soak up information or attention", "Calm pacing gives your mind space to absorb new expressions.", "沉靜的節奏讓大腦有空間吸收新表達。", 4.5, [("第三人稱單數", "absorbs"), ("過去式", "absorbed"), ("過去分詞", "absorbed"), ("現在分詞", "absorbing")]),
    "engage": ("/ɪnˈɡeɪdʒ/", "動", "投入；參與", "participate or become deeply involved in", "Articles you truly care about engage your attention effortlessly.", "你真正感興趣的文章能毫不費力地吸引你的投入。", 4.9, [("第三人稱單數", "engages"), ("過去式", "engaged"), ("過去分詞", "engaged"), ("現在分詞", "engaging")]),
    "emerge": ("/ɪˈmɜːrdʒ/", "動", "浮現；出現", "move out of or away from something and become visible", "Patterns naturally emerge when you compare related words side by side.", "將關聯字並列比較時，規律自然會浮現出來。", 4.6, [("第三人稱單數", "emerges"), ("過去式", "emerged"), ("過去分詞", "emerged"), ("現在分詞", "emerging")]),
    "reliably": ("/rɪˈlaɪəbli/", "副", "可靠地；穩定地", "in a consistently good or accurate way", "The parser reliably extracts lemmas from inflected English verbs.", "解析器能可靠地從變形後的英文動詞還原原型。", 3.9, []),
    "rely": ("/rɪˈlaɪ/", "動", "依賴；信賴", "depend on with full trust or confidence", "You can rely on built-in macOS translation even without Wi-Fi.", "即使沒有 Wi-Fi，你依然可以信賴 macOS 內建翻譯。", 4.8, [("第三人稱單數", "relies"), ("過去式", "relied"), ("過去分詞", "relied"), ("現在分詞", "relying")]),
    "dependable": ("/dɪˈpendəbl/", "形", "值得信賴的；可靠的", "trustworthy and reliable", "A dependable local database protects years of personal notes.", "值得信賴的本機資料庫能妥善守護多年累積的個人筆記。", 3.8, []),
    "relatable": ("/rɪˈleɪtəbl/", "形", "易共鳴的；有親切感的", "enabling a person to feel that they can relate to someone or something", "Relatable examples make abstract terms much easier to remember.", "有共鳴的例句讓抽象詞彙變得好記許多。", 3.8, []),
    "advance": ("/ədˈvæns/", "名", "進展；前進", "a development or improvement", "Each small advance in reading fluency compounds over months.", "閱讀流暢度的每一小步進展都會在數月間累積放大。", 4.9, [("複數", "advances"), ("過去式", "advanced"), ("過去分詞", "advanced"), ("現在分詞", "advancing")]),
    "milestone": ("/ˈmaɪlstoʊn/", "名", "里程碑；重要階段", "a significant stage or event in the development of something", "Finishing your first full English essay without fatigue is a great milestone.", "不感疲憊地讀完第一篇完整英文長文是很棒的里程碑。", 4.2, [("複數", "milestones")]),
    "breakdown": ("/ˈbreɪkdaʊn/", "名", "分解；故障", "an analysis into parts; a mechanical failure", "A clear breakdown of definitions helps distinguish verb and noun uses.", "清晰的釋義拆解有助於區分動詞與名詞用法。", 4.4, [("複數", "breakdowns")]),
    "clear": ("/klɪər/", "形", "清楚的；明晰的", "easy to perceive, understand, or interpret", "Clear examples show how a word behaves in natural English.", "清楚的例句能展現一個字在自然英文裡的用法。", 5.5, [("比較級", "clearer"), ("最高級", "clearest")]),
    "clarify": ("/ˈklærəfaɪ/", "動", "釐清；闡明", "make a statement or situation less confused and more comprehensible", "One well-chosen example can clarify a subtle distinction immediately.", "一個精選的例句能立刻釐清細微的語意區別。", 4.5, [("第三人稱單數", "clarifies"), ("過去式", "clarified"), ("過去分詞", "clarified"), ("現在分詞", "clarifying")]),
    "lucidity": ("/luːˈsɪdəti/", "名", "清晰明朗；透徹", "clarity of expression; intelligibility", "Her essays are admired for their warmth and lucidity.", "她的散文以溫潤且清晰明朗的文風備受讚賞。", 3.1, []),
    "precision": ("/prɪˈsɪʒən/", "名", "精準；精確度", "the quality, condition, or fact of being exact and accurate", "Choosing the exact verb adds quiet precision to your writing.", "挑選恰如其分的動詞能為你的文字增添沉靜的精準度。", 4.5, []),
    "charity": ("/ˈtʃærəti/", "名", "慈善；寬厚", "the voluntary giving of help to those in need", "The local charity donated English books to rural schools.", "當地慈善團體向偏鄉學校捐贈了英文書籍。", 4.7, [("複數", "charities")]),
    "quiet": ("/ˈkwaɪət/", "形", "安靜的；沉靜的", "making little or no noise; peaceful and calm", "A quiet interface lets your attention stay wholly on the prose.", "沉靜的介面讓你的注意力完全停留在文章本身。", 5.1, [("比較級", "quieter"), ("最高級", "quietest")]),
    "silently": ("/ˈsaɪləntli/", "副", "無聲地；靜靜地", "without making any sound", "The cache saves each translation silently in the background.", "快取會在背景無聲地儲存每一句翻譯。", 4.4, []),
    "calmly": ("/ˈkɑːmli/", "副", "平靜地；從容地", "in a peaceful and unhurried manner", "Work through dense paragraphs calmly, one focused line at a time.", "一次專注一行，從容平靜地讀完密集的段落。", 4.2, []),
    "quickly": ("/ˈkwɪkli/", "副", "快速地；迅速地", "at a fast speed; rapidly", "Keyboard shortcuts let you jump quickly between sentences.", "鍵盤快捷鍵讓你能在句子之間快速跳轉。", 5.3, []),
    "quite": ("/kwaɪt/", "副", "相當；頗為", "to the utmost or most absolute extent; fairly", "Even unfamiliar topics become quite approachable with instant lookup.", "有了即時查字，就連陌生主題也會變得相當平易近人。", 5.4, []),
}
