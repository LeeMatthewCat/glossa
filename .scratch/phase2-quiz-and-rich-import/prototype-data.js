const DICT = {
  attention: {
    lemma: "attention", ipa: "/əˈtenʃən/",
    defs: [{ pos: "名", zh: "注意力、專注；深度學習中的注意力機制", en: "Notice taken of someone or something; neural weighting mechanism." }],
    inflections: [],
    examples: [{ en: "Scaled dot-product attention lets each token weigh distant context.", zh: "縮放點積注意力讓每個詞元能權衡遠距離上下文。" }],
    relations: { pos: ["attentive", "attend"], synonym: ["focus"], lookalike: ["intention", "retention"] }
  },
  adapt: {
    lemma: "adapt", ipa: "/əˈdæpt/",
    defs: [{ pos: "動", zh: "適應（新環境或變化）；調整改編", en: "Make suitable for a new use or purpose; become adjusted to new conditions." }],
    inflections: ["三單 adapts", "過去式 adapted", "進行式 adapting"],
    examples: [{ en: "Engineers adapt the caching layer to stay reliable offline.", zh: "工程師調整快取層，讓離線狀態依然穩定可靠。" }],
    relations: { pos: ["adaptation", "adaptive"], synonym: ["adjust", "modify"], lookalike: ["adopt", "adept"] }
  },
  adaptation: {
    lemma: "adaptation", ipa: "/ˌædæpˈteɪʃən/",
    defs: [{ pos: "名", zh: "適應、改編版本", en: "The action or process of adapting or being adapted." }],
    inflections: ["複數 adaptations"],
    examples: [{ en: "Low-rank adaptation fine-tunes large models with minimal memory.", zh: "低秩適應能以極少記憶體微調大型模型。" }],
    relations: { pos: ["adapt", "adaptive"], synonym: ["adjustment"], lookalike: ["adoption"] }
  },
  adopt: {
    lemma: "adopt", ipa: "/əˈdɒpt/",
    defs: [{ pos: "動", zh: "採用、採納（方法、技術或制度）", en: "Choose to take up, follow, or use." }],
    inflections: ["三單 adopts", "過去式 adopted"],
    examples: [{ en: "Teams quickly adopt unified block formats for clean rendering.", zh: "團隊很快採用統一區塊格式來維持乾淨渲染。" }],
    relations: { pos: ["adoption"], synonym: ["embrace"], lookalike: ["adapt", "adept"] }
  },
  subtle: {
    lemma: "subtle", ipa: "/ˈsʌtl/",
    defs: [{ pos: "形", zh: "微妙的、細緻而不張揚的", en: "So delicate or precise as to be difficult to analyze or describe." }],
    inflections: ["副詞 subtly"],
    examples: [{ en: "A subtle scaling factor prevents gradients from vanishing.", zh: "一個微妙的縮放因子能避免梯度消失。" }],
    relations: { pos: ["subtlety"], synonym: ["nuanced", "delicate"], lookalike: ["settle"] }
  },
  coherent: {
    lemma: "coherent", ipa: "/koʊˈhɪərənt/",
    defs: [{ pos: "形", zh: "連貫的、有條理且邏輯一致的", en: "Logical and consistent; forming a unified whole." }],
    inflections: ["名詞 coherence"],
    examples: [{ en: "Structured blocks keep technical essays coherent across themes.", zh: "結構化區塊讓技術長文在各種主題下都保持連貫。" }],
    relations: { pos: ["coherence"], synonym: ["consistent"], lookalike: ["inherent"] }
  },
  friction: {
    lemma: "friction", ipa: "/ˈfrɪkʃən/",
    defs: [{ pos: "名", zh: "阻力、操作上的卡頓感", en: "Resistance or conflict that slows down progress." }],
    inflections: [],
    examples: [{ en: "Keyboard shortcuts remove friction during daily review.", zh: "鍵盤快捷鍵能消除日常複習時的操作阻力。" }],
    relations: { pos: ["frictionless"], synonym: ["resistance"], lookalike: ["fiction", "fraction"] }
  },
  retention: {
    lemma: "retention", ipa: "/rɪˈtenʃən/",
    defs: [{ pos: "名", zh: "記憶保留、留存率", en: "The continued possession, use, or recall of something." }],
    inflections: [],
    examples: [{ en: "Spaced repetition strengthens long-term retention without daily overload.", zh: "間隔重複能在不造成每日負擔的情況下強化長期記憶保留。" }],
    relations: { pos: ["retain"], synonym: ["recall"], lookalike: ["attention", "intention"] }
  },
  normalize: {
    lemma: "normalize", ipa: "/ˈnɔːrməlaɪz/",
    defs: [{ pos: "動", zh: "正規化、統一格式標準", en: "Bring or return to a standard or consistent form." }],
    inflections: ["過去式 normalized", "進行式 normalizing"],
    examples: [{ en: "We normalize HTML and Markdown into one block schema at import time.", zh: "我們在匯入時把 HTML 與 Markdown 正規化為單一區塊結構。" }],
    relations: { pos: ["normalization"], synonym: ["standardize"], lookalike: ["formalize"] }
  },
  deliberate: {
    lemma: "deliberate", ipa: "/dɪˈlɪbərət/",
    defs: [{ pos: "形", zh: "刻意的、有意識且從容審慎的", en: "Done consciously and intentionally." }],
    inflections: ["副詞 deliberately"],
    examples: [{ en: "Deliberate review turns passive recognition into active recall.", zh: "刻意複習能把被動看懂轉化為主動回想。" }],
    relations: { pos: ["deliberately"], synonym: ["intentional"], lookalike: ["deliver"] }
  }
};

const REL_META = {
  attentive: { zh: "專注的", pos: "形" }, attend: { zh: "注意", pos: "動" }, focus: { zh: "聚焦", pos: "名" },
  intention: { zh: "意圖", pos: "名" }, adaptive: { zh: "具適應力的", pos: "形" }, adjust: { zh: "調整", pos: "動" },
  modify: { zh: "修改", pos: "動" }, adept: { zh: "熟練的", pos: "形" }, adjustment: { zh: "調整", pos: "名" },
  adoption: { zh: "採用", pos: "名" }, embrace: { zh: "接納", pos: "動" }, subtlety: { zh: "微妙之處", pos: "名" },
  nuanced: { zh: "細膩的", pos: "形" }, delicate: { zh: "細緻的", pos: "形" }, settle: { zh: "安定", pos: "動" },
  coherence: { zh: "連貫性", pos: "名" }, consistent: { zh: "一致的", pos: "形" }, inherent: { zh: "固有的", pos: "形" },
  frictionless: { zh: "無阻力的", pos: "形" }, resistance: { zh: "阻力", pos: "名" }, fiction: { zh: "小說", pos: "名" },
  fraction: { zh: "微小部分", pos: "名" }, retain: { zh: "保留", pos: "動" }, recall: { zh: "回想", pos: "名" },
  normalization: { zh: "正規化", pos: "名" }, standardize: { zh: "標準化", pos: "動" }, formalize: { zh: "形式化", pos: "動" },
  deliberately: { zh: "刻意地", pos: "副" }, intentional: { zh: "有意的", pos: "形" }, deliver: { zh: "傳遞", pos: "動" }
};

const INFLECTIONS = {
  adapted: { lemma: "adapt", note: "過去式" }, adapts: { lemma: "adapt", note: "三單" },
  adopted: { lemma: "adopt", note: "過去式" }, normalized: { lemma: "normalize", note: "過去式" }
};

const INITIAL_ARTICLES = [
  {
    id: "art-rich-1",
    title: "Why Scaled Attention Keeps Long Technical Notes Coherent",
    titleZh: "為何縮放注意力能讓長篇技術筆記保持連貫",
    sourceUrl: "x-post/sample/status/1901234567890",
    sourceLabel: "X 長文章",
    addedAt: "今天 21:40",
    focusedIdx: 2,
    maxReachedIdx: 2,
    blocks: [
      { type: "heading", level: 2, sentences: [{ en: "1. From Raw Feeds to Coherent Blocks", zh: "一、從雜亂網頁到連貫的結構化區塊" }] },
      {
        type: "paragraph",
        sentences: [
          { en: "When readers import essays from [X Articles](x-post/sample/status/1901234567890) or technical blogs, we normalize raw markup into clean blocks so each sentence stays coherent.", zh: "當讀者從 X 長文章或技術部落格匯入文章時，我們會把原始標記正規化為乾淨區塊，讓每個句子維持連貫。" },
          { en: "Inline expressions like `softmax(q @ k.T)` and $d_k = 64$ stay legible inside the sentence while teams adapt their reading workflow without friction.", zh: "像 `softmax(q @ k.T)` 和 $d_k = 64$ 這樣的行內片段會清楚留在句中，讓團隊能無阻力地適應閱讀流程。" }
        ]
      },
      {
        type: "mathBlock",
        label: "LaTeX 公式（離線 KaTeX）",
        html: "Attention(Q, K, V) = softmax<span style=\"font-style:normal;\">(</span><span class=\"math-frac\"><span class=\"math-frac-top\">Q K<sup>T</sup></span><span class=\"math-frac-bot\">√d<sub>k</sub></span></span><span style=\"font-style:normal;\">)</span> V"
      },
      { type: "heading", level: 3, sentences: [{ en: "A Subtle Scaling Detail in Code", zh: "程式碼中一個微妙的縮放細節" }] },
      {
        type: "paragraph",
        sentences: [
          { en: "Without dividing by $\\sqrt{d_k}$, dot products grow large and produce subtle saturation before engineers adopt better initialization.", zh: "如果不除以根號 d_k，點積會變得過大，並在工程師採用更好的初始化之前造成微妙的飽和現象。" }
        ]
      },
      {
        type: "codeBlock",
        lang: "python",
        code: "def scaled_attention(q, k, v):\n    scale = k.shape[-1] ** -0.5\n    scores = (q @ k.transpose(-2, -1)) * scale\n    weights = softmax(scores, dim=-1)\n    return weights @ v"
      },
      { type: "mermaidBlock", label: "Mermaid 流程圖（離線渲染・方向鍵跳過）", caption: "匯入管線：HTML／X 長文／Markdown 統一轉成結構化區塊" },
      { type: "imageBlock", label: "本機快取圖片（離線可用・方向鍵跳過）", caption: "圖 1：注意力權重分布熱圖（匯入時下載至本機快取，刪文同步清理）" },
      { type: "linkBlock", url: "paper-archive/attention-is-all-you-need" },
      {
        type: "paragraph",
        sentences: [
          { en: "Deliberate reading paired with low-rank adaptation and spaced repetition turns complex papers into lasting retention.", zh: "從容審慎的閱讀搭配低秩適應概念與間隔複習，能把艱深論文轉化為持久的記憶保留。" }
        ]
      }
    ]
  },
  {
    id: "art-plain-2",
    title: "Deliberate Review and Long-Term Retention",
    titleZh: "刻意複習與長期記憶保留",
    sourceUrl: null,
    sourceLabel: "貼文字",
    addedAt: "昨天 20:15",
    focusedIdx: 0,
    maxReachedIdx: 1,
    blocks: [
      {
        type: "paragraph",
        sentences: [
          { en: "Daily retention grows fastest when you review active words right before forgetting.", zh: "在快要忘記之前複習主動單字，能讓每日記憶保留成長得最快。" },
          { en: "Keeping each session under twenty cards removes friction and builds a deliberate habit.", zh: "把每次測驗控制在二十張卡片以內，能消除心理阻力並養成從容的複習習慣。" }
        ]
      }
    ]
  }
];

const INITIAL_VOCAB = {
  "adapt": { kind: "active", fam: "unknown", dueDays: 0, stability: 1.2, difficulty: 6.4, reps: 1 },
  "subtle": { kind: "active", fam: "learning", dueDays: 0, stability: 4.5, difficulty: 5.8, reps: 2 },
  "coherent": { kind: "active", fam: "unknown", dueDays: 0, stability: 0.8, difficulty: 6.9, reps: 0 },
  "friction": { kind: "active", fam: "learning", dueDays: 0, stability: 3.1, difficulty: 5.2, reps: 2 },
  "normalize": { kind: "active", fam: "unknown", dueDays: 0, stability: 1.0, difficulty: 6.1, reps: 1 },
  "deliberate": { kind: "active", fam: "learning", dueDays: 0, stability: 5.2, difficulty: 5.5, reps: 2 },
  "attention": { kind: "active", fam: "learning", dueDays: 0, stability: 3.8, difficulty: 5.0, reps: 2 },
  "nuanced": { kind: "active", fam: "unknown", dueDays: 0, stability: 1.1, difficulty: 6.5, reps: 1 },
  "inherent": { kind: "active", fam: "unknown", dueDays: 0, stability: 0.9, difficulty: 6.8, reps: 0 },
  "consistent": { kind: "active", fam: "learning", dueDays: 0, stability: 4.1, difficulty: 5.3, reps: 2 },
  "standardize": { kind: "active", fam: "unknown", dueDays: 0, stability: 1.3, difficulty: 6.0, reps: 1 },
  "formalize": { kind: "active", fam: "unknown", dueDays: 0, stability: 1.0, difficulty: 6.3, reps: 1 },
  "intentional": { kind: "active", fam: "learning", dueDays: 0, stability: 3.4, difficulty: 5.4, reps: 2 },
  "resistance": { kind: "active", fam: "learning", dueDays: 0, stability: 4.0, difficulty: 5.1, reps: 2 },
  "retain": { kind: "active", fam: "unknown", dueDays: 0, stability: 1.4, difficulty: 5.9, reps: 1 },
  "recall": { kind: "active", fam: "learning", dueDays: 0, stability: 3.6, difficulty: 5.2, reps: 2 },
  "embrace": { kind: "active", fam: "learning", dueDays: 0, stability: 4.2, difficulty: 5.0, reps: 2 },
  "modify": { kind: "active", fam: "learning", dueDays: 0, stability: 3.9, difficulty: 4.9, reps: 2 },
  "delicate": { kind: "active", fam: "unknown", dueDays: 0, stability: 1.2, difficulty: 6.2, reps: 1 },
  "settle": { kind: "active", fam: "learning", dueDays: 0, stability: 3.0, difficulty: 5.6, reps: 1 },
  "fraction": { kind: "active", fam: "unknown", dueDays: 0, stability: 1.5, difficulty: 5.8, reps: 1 },
  "deliver": { kind: "active", fam: "learning", dueDays: 0, stability: 4.4, difficulty: 4.8, reps: 2 },
  "focus": { kind: "active", fam: "learning", dueDays: 0, stability: 5.0, difficulty: 4.5, reps: 3 },
  "intention": { kind: "active", fam: "unknown", dueDays: 0, stability: 1.1, difficulty: 6.0, reps: 1 },
  "adept": { kind: "active", fam: "unknown", dueDays: 0, stability: 0.9, difficulty: 6.7, reps: 0 },
  "fiction": { kind: "active", fam: "learning", dueDays: 0, stability: 3.5, difficulty: 5.1, reps: 2 },
  "retention": { kind: "active", fam: "mastered", dueDays: 28, stability: 32.0, difficulty: 4.3, reps: 5 },
  "adaptation": { kind: "pos", sourceLemma: "adapt", relType: "其他詞性", dueDays: 0, stability: 0, difficulty: 5.5, reps: 0 },
  "adaptive": { kind: "pos", sourceLemma: "adapt", relType: "其他詞性", dueDays: 0, stability: 0, difficulty: 5.5, reps: 0 },
  "coherence": { kind: "pos", sourceLemma: "coherent", relType: "其他詞性", dueDays: 0, stability: 0, difficulty: 5.4, reps: 0 },
  "subtlety": { kind: "pos", sourceLemma: "subtle", relType: "其他詞性", dueDays: 0, stability: 0, difficulty: 5.6, reps: 0 },
  "normalization": { kind: "pos", sourceLemma: "normalize", relType: "其他詞性", dueDays: 0, stability: 0, difficulty: 5.5, reps: 0 },
  "adopt": { kind: "rel", sourceLemma: "adapt", relType: "形似字", dueDays: 0, stability: 0, difficulty: 6.2, reps: 0 },
  "adjust": { kind: "rel", sourceLemma: "adapt", relType: "語意相近", dueDays: 0, stability: 0, difficulty: 5.0, reps: 0 },
  "attentive": { kind: "rel", sourceLemma: "attention", relType: "語意相近", dueDays: 0, stability: 0, difficulty: 5.3, reps: 0 },
  "attend": { kind: "rel", sourceLemma: "attention", relType: "語意相近", dueDays: 0, stability: 0, difficulty: 5.2, reps: 0 },
  "adjustment": { kind: "rel", sourceLemma: "adapt", relType: "語意相近", dueDays: 0, stability: 0, difficulty: 5.1, reps: 0 },
  "proper:Attention": { kind: "proper", display: "Attention", linkedLemma: "attention", note: "Transformer 核心注意力機制" }
};
