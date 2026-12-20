const TODAY = "2026-12-05";

const ARTICLES = [
  { id: "art-agents", title: "Critical thinking when agents do the work" },
  { id: "art-attention", title: "Why Scaled Attention Keeps Notes Coherent" },
  { id: "art-review", title: "Deliberate Review and Long-Term Retention" }
];

const VOCAB_ITEMS = [
  {
    word: "refresh", ipa: "/ɹɪˈfɹɛʃ/", kind: "active", fam: "learning", pos: "動", zh: "提神",
    defs: [
      { pos: "動", text: "提神" },
      { pos: "名", text: "維持計算機記憶體內容、計算機螢幕的顯示亮度等所需的定期通電。" }
    ],
    inflections: [
      ["第三人稱單數", "refreshes"],
      ["現在分詞", "refreshing"],
      ["過去分詞", "refreshed"],
      ["過去式", "refreshed"],
      ["複數", "refreshes"]
    ],
    examples: [
      "Sleep refreshes the body and the mind.",
      "She refreshed the page. She was still the high bidder. Good.",
      "We leave on time and immediately I'm aware of the Cummins underfloor engine. There are rattles aplenty - this train is old, tired, and needs a refresh."
    ],
    relatedPos: [
      { word: "refreshment", zh: "娛樂；消遣", pos: "名" },
      { word: "refresher", zh: "增加報酬；持續使用費", pos: "名" }
    ],
    relatedSem: [
      { word: "review", zh: "分析；回顧", pos: "名" },
      { word: "freshen", zh: "", pos: "動" }
    ],
    addedDate: "2026-12-05", originKind: "article", originArticleId: "art-agents", originSentenceIdx: 1,
    occurrences: [
      { articleId: "art-agents", sentences: [
        { idx: 0, en: "Taking a short break can refresh your critical judgment before reviewing agent output." },
        { idx: 1, en: "Getting fast, pleasant, often-correct answers is refreshing in a busy day, but that's also why it's easy to relax your vigilance." },
        { idx: 2, en: "Re-reading the original source helps refresh the mental model you started with." }
      ]},
      { articleId: "art-review", sentences: [
        { idx: 0, en: "Spaced cards refresh memory right before it fades." },
        { idx: 1, en: "A quick pause can refresh your focus between rounds." }
      ]}
    ],
    en: "Spaced cards refresh memory right before it fades.", zhFull: "間隔字卡在記憶淡去前重新喚醒印象。", zhTarget: "重新喚醒", nextDays: 7
  },
  {
    word: "deferral", ipa: "/dɪˈfɜːr.əl/", kind: "active", fam: "unknown", pos: "名", zh: "推遲、延後；交由工具代勞",
    defs: [
      { pos: "名", text: "推遲、延後；將判斷交由他人或工具代勞" }
    ],
    inflections: [["複數", "deferrals"]],
    examples: [
      "The committee approved a six-month deferral of the rollout.",
      "Repeated deferral of judgment weakens domain intuition."
    ],
    relatedPos: [
      { word: "defer", zh: "延緩；順從", pos: "動" },
      { word: "deferred", zh: "延期的", pos: "形" }
    ],
    relatedSem: [
      { word: "postponement", zh: "延期", pos: "名" }
    ],
    addedDate: "2026-12-05", originKind: "article", originArticleId: "art-agents", originSentenceIdx: 1,
    occurrences: [
      { articleId: "art-agents", sentences: [
        { idx: 0, en: "Offloading, deferral and surrender." },
        { idx: 1, en: "In the middle: deferral, where the output of the tool becomes your new input; the result has ceased to be a hypothesis." },
        { idx: 2, en: "Repeated deferral erodes the habit of checking assumptions yourself." }
      ]},
      { articleId: "art-review", sentences: [
        { idx: 0, en: "Short daily rounds prevent endless deferral of hard vocabulary." }
      ]}
    ],
    en: "In the middle: deferral, where the output of the tool becomes your new input.", zhFull: "處於中間的是延後判斷，工具的輸出成了你的新輸入。", zhTarget: "延後判斷", nextDays: 4
  },
  {
    word: "cognitive", ipa: "/ˈkɑːɡ.nɪ.tɪv/", kind: "active", fam: "unknown", pos: "形", zh: "認知的",
    defs: [{ pos: "形", text: "認知的、思考過程的" }],
    inflections: [],
    examples: ["Short 20-card rounds keep cognitive load manageable."],
    relatedPos: [{ word: "cognition", zh: "認知", pos: "名" }],
    relatedSem: [{ word: "mental", zh: "心智的", pos: "形" }],
    addedDate: "2026-12-05", originKind: "article", originArticleId: "art-attention", originSentenceIdx: 0,
    occurrences: [
      { articleId: "art-attention", sentences: [
        { idx: 0, en: "Short 20-card rounds keep cognitive load manageable." },
        { idx: 1, en: "Unified blocks reduce cognitive switching between code and prose." }
      ]}
    ],
    en: "Short 20-card rounds keep cognitive load manageable.", zhFull: "每輪 20 題的短循環能讓認知負擔維持在可控範圍。", zhTarget: "認知", nextDays: 4
  },
  {
    word: "empirical", ipa: "/ɪmˈpɪr.ɪ.kəl/", kind: "active", fam: "learning", pos: "形", zh: "實證的、經驗觀察的",
    defs: [{ pos: "形", text: "實證的、以觀察或實驗為依據的" }],
    inflections: [],
    examples: ["Empirical benchmarks show binary grading lowers error."],
    relatedPos: [{ word: "empirically", zh: "以經驗地", pos: "副" }],
    relatedSem: [{ word: "observational", zh: "觀察性的", pos: "形" }],
    addedDate: "2026-12-04", originKind: "article", originArticleId: "art-review", originSentenceIdx: 0,
    occurrences: [
      { articleId: "art-review", sentences: [
        { idx: 0, en: "Empirical benchmarks show binary grading lowers error." }
      ]},
      { articleId: "art-attention", sentences: [
        { idx: 0, en: "Empirical scaling laws guide model depth choices." }
      ]}
    ],
    en: "Empirical benchmarks show binary grading lowers error.", zhFull: "實證基準測試顯示二元評分能降低誤差。", zhTarget: "實證", nextDays: 6
  },
  {
    word: "coherent", ipa: "/koʊˈhɪərənt/", kind: "active", fam: "unknown", pos: "形", zh: "連貫的、有條理的",
    defs: [{ pos: "形", text: "連貫的、前後一致的" }],
    inflections: [],
    examples: ["Unified blocks keep long technical articles coherent."],
    relatedPos: [{ word: "coherence", zh: "連貫性", pos: "名" }],
    relatedSem: [{ word: "consistent", zh: "一致的", pos: "形" }],
    addedDate: "2026-12-04", originKind: "article", originArticleId: "art-attention", originSentenceIdx: 0,
    occurrences: [
      { articleId: "art-attention", sentences: [
        { idx: 0, en: "Unified blocks keep long technical articles coherent." }
      ]}
    ],
    en: "Unified blocks keep long technical articles coherent.", zhFull: "統一區塊讓長篇技術文章保持連貫。", zhTarget: "連貫", nextDays: 3
  },
  {
    word: "coherence", ipa: "/koʊˈhɪərəns/", kind: "pos", fam: null, pos: "名", zh: "連貫性、條理性",
    defs: [{ pos: "名", text: "連貫性、條理性" }],
    inflections: [],
    examples: ["Coherence across sections helps readers track arguments."],
    relatedPos: [{ word: "coherent", zh: "連貫的", pos: "形" }],
    relatedSem: [],
    addedDate: "2026-12-04", originKind: "extended", originSourceLemma: "coherent",
    occurrences: [
      { articleId: "art-attention", sentences: [
        { idx: 0, en: "Coherence across sections helps readers track arguments." }
      ]}
    ],
    en: "Coherence across sections helps readers track arguments.", zhFull: "段落間的連貫性有助於讀者掌握論點。", zhTarget: "連貫性", nextDays: 4
  },
  {
    word: "adaptation", ipa: "/ˌædæpˈteɪʃən/", kind: "pos", fam: null, pos: "名", zh: "適應、改編版本",
    defs: [{ pos: "名", text: "適應、改編版本" }],
    inflections: [["複數", "adaptations"]],
    examples: ["Low-rank adaptation fine-tunes models efficiently."],
    relatedPos: [{ word: "adapt", zh: "適應；改編", pos: "動" }],
    relatedSem: [{ word: "adopt", zh: "採用", pos: "動" }],
    addedDate: "2026-12-02", originKind: "extended", originSourceLemma: "adapt",
    occurrences: [
      { articleId: "art-attention", sentences: [
        { idx: 0, en: "Low-rank adaptation fine-tunes models efficiently." }
      ]}
    ],
    en: "Low-rank adaptation fine-tunes models efficiently.", zhFull: "低秩適應能高效率微調模型。", zhTarget: "適應", nextDays: 4
  },
  {
    word: "adopt", ipa: "/əˈdɒpt/", kind: "rel", fam: null, pos: "動", zh: "採用、採納",
    defs: [{ pos: "動", text: "採用、採納（形似字）" }],
    inflections: [["過去式", "adopted"], ["現在分詞", "adopting"]],
    examples: ["Teams adopt unified block formats for clean rendering."],
    relatedPos: [{ word: "adoption", zh: "採用", pos: "名" }],
    relatedSem: [{ word: "adapt", zh: "適應", pos: "動" }],
    addedDate: "2026-12-02", originKind: "extended", originSourceLemma: "adapt",
    occurrences: [],
    en: "Teams adopt unified block formats for clean rendering.", zhFull: "團隊採用統一區塊格式來維持乾淨渲染。", zhTarget: "採用", nextDays: 4
  },
  {
    word: "pragmatic", ipa: "/præɡˈmæt.ɪk/", kind: "active", fam: "mastered", pos: "形", zh: "務實的、實用的",
    defs: [{ pos: "形", text: "務實的、實用的" }],
    inflections: [],
    examples: ["A pragmatic default avoids unnecessary settings clutter."],
    relatedPos: [{ word: "pragmatism", zh: "實用主義", pos: "名" }],
    relatedSem: [{ word: "practical", zh: "實際的", pos: "形" }],
    addedDate: "2026-11-26", originKind: "manual",
    occurrences: [],
    en: "A pragmatic default avoids unnecessary settings clutter.", zhFull: "務實的預設值能避免多餘的設定雜訊。", zhTarget: "務實", nextDays: 30
  },
  {
    word: "Attention", ipa: "/əˈtenʃən/", kind: "proper", fam: null, pos: "專名", zh: "Transformer 核心注意力機制",
    defs: [{ pos: "專名", text: "Transformer 架構中的核心注意力機制" }],
    inflections: [],
    examples: ["Scaled dot-product Attention lets tokens weigh distant context."],
    relatedPos: [],
    relatedSem: [],
    addedDate: "2026-12-03", originKind: "article", originArticleId: "art-attention", originSentenceIdx: 0,
    occurrences: [
      { articleId: "art-attention", sentences: [
        { idx: 0, en: "Scaled dot-product Attention lets tokens weigh distant context." }
      ]}
    ],
    en: "Scaled dot-product Attention lets tokens weigh distant context.", zhFull: "縮放點積注意力讓詞元能權衡遠距離上下文。", zhTarget: "注意力", nextDays: 0
  }
];

const SPEAKER_SVG = `<svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><polygon points="11 5 6 9 2 9 2 15 6 15 11 19 11 5"/><path d="M15.54 8.46a5 5 0 0 1 0 7.07"/><path d="M19.07 4.93a10 10 0 0 1 0 14.14"/></svg>`;
const SEARCH_SVG = `<svg width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><circle cx="11" cy="11" r="8"/><line x1="21" y1="21" x2="16.65" y2="16.65"/></svg>`;
const CAL_SVG = `<svg width="12" height="12" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><rect x="3" y="4" width="18" height="18" rx="2"/><line x1="16" y1="2" x2="16" y2="6"/><line x1="8" y1="2" x2="8" y2="6"/><line x1="3" y1="10" x2="21" y2="10"/></svg>`;
const TAG_SVG = `<svg width="12" height="12" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M20.59 13.41l-7.17 7.17a2 2 0 0 1-2.83 0L2 12V2h10l8.59 8.59a2 2 0 0 1 0 2.82z"/><line x1="7" y1="7" x2="7.01" y2="7"/></svg>`;
const DOC_SVG = `<svg width="12" height="12" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8z"/><polyline points="14 2 14 8 20 8"/></svg>`;
const CHEVRON_SVG = `<svg width="11" height="11" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><polyline points="6 9 12 15 18 9"/></svg>`;

const QUIZ_CARDS = [
  VOCAB_ITEMS[1], // deferral (active)
  VOCAB_ITEMS[2], // cognitive (active)
  VOCAB_ITEMS[6], // adaptation (pos -> 3-button 1/2/3)
  VOCAB_ITEMS[3], // empirical (active)
  VOCAB_ITEMS[0]  // refresh (active)
];

const state = {
  view: "vocab",
  theme: "paper",
  vocab: {
    search: "",
    category: "all",
    dateFilter: "all",
    customFrom: "2026-12-01",
    customTo: "2026-12-05",
    originFilter: "all",
    articleFilter: "all",
    selectedWord: "refresh",
    expandedGroups: new Set()
  },
  quiz: {
    activeIdx: 2,
    viewIdx: 2,
    showExample: false,
    showTrans: false,
    revealed: false,
    history: {
      0: { rating: "again", revisions: 0 },
      1: { rating: "good", revisions: 0 }
    }
  }
};

let toastTimer = null;
function showToast(msg) {
  const el = document.getElementById("toast");
  el.textContent = msg;
  el.classList.add("is-visible");
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => el.classList.remove("is-visible"), 2400);
}

function speakText(text) {
  try {
    if ("speechSynthesis" in window) {
      window.speechSynthesis.cancel();
      const u = new SpeechSynthesisUtterance(text);
      u.lang = "en-US";
      u.rate = 0.96;
      window.speechSynthesis.speak(u);
    }
  } catch (_) {}
}

function daysDiff(isoDate) {
  const a = new Date(TODAY + "T00:00:00");
  const b = new Date(isoDate + "T00:00:00");
  return Math.round((a - b) / 86400000);
}

function getArticleTitle(id) {
  return ARTICLES.find(a => a.id === id)?.title || id;
}

function formatOriginInline(item) {
  if (item.originKind === "article") {
    return `<span class="origin-label">出處</span><strong>文章加入</strong><span class="origin-sep">·</span><span class="origin-detail">${getArticleTitle(item.originArticleId)}</span>`;
  }
  if (item.originKind === "extended") {
    const sub = item.kind === "pos" ? "其他詞性" : "關聯字";
    return `<span class="origin-label">出處</span><strong>延伸帶入</strong><span class="origin-sep">·</span><span class="origin-detail">來自 ${item.originSourceLemma}（${sub}）</span>`;
  }
  return `<span class="origin-label">出處</span><strong>手動加入</strong>`;
}

function matchesDateFilter(item) {
  const f = state.vocab.dateFilter;
  if (f === "all") return true;
  const diff = daysDiff(item.addedDate);
  if (f === "today") return diff === 0;
  if (f === "7d") return diff >= 0 && diff <= 6;
  if (f === "30d") return diff >= 0 && diff <= 29;
  if (f === "older") return diff >= 30;
  if (f === "custom") {
    const from = state.vocab.customFrom || "0000-01-01";
    const to = state.vocab.customTo || "9999-12-31";
    return item.addedDate >= from && item.addedDate <= to;
  }
  return true;
}

function matchesOriginFilter(item) {
  const of = state.vocab.originFilter;
  return of === "all" || item.originKind === of;
}

function matchesArticleFilter(item) {
  const af = state.vocab.articleFilter;
  if (af === "all") return true;
  const artIds = item.occurrences.map(o => o.articleId);
  if (af === "none") return artIds.length === 0;
  return artIds.includes(af);
}

function matchesSearch(item) {
  const q = state.vocab.search.trim().toLowerCase();
  if (!q) return true;
  return item.word.toLowerCase().includes(q) || item.zh.toLowerCase().includes(q);
}

function matchesCategory(item, cat) {
  if (cat === "all") return true;
  if (cat === "unknown") return item.kind === "active" && item.fam === "unknown";
  if (cat === "learning") return item.kind === "active" && item.fam === "learning";
  if (cat === "mastered") return item.kind === "active" && item.fam === "mastered";
  if (cat === "pos") return item.kind === "pos";
  if (cat === "rel") return item.kind === "rel";
  if (cat === "proper") return item.kind === "proper";
  return true;
}

function renderVocabView(container) {
  const basePool = VOCAB_ITEMS.filter(it => matchesDateFilter(it) && matchesOriginFilter(it) && matchesArticleFilter(it) && matchesSearch(it));
  const counts = {
    all: basePool.length,
    unknown: basePool.filter(it => matchesCategory(it, "unknown")).length,
    learning: basePool.filter(it => matchesCategory(it, "learning")).length,
    mastered: basePool.filter(it => matchesCategory(it, "mastered")).length,
    pos: basePool.filter(it => matchesCategory(it, "pos")).length,
    rel: basePool.filter(it => matchesCategory(it, "rel")).length,
    proper: basePool.filter(it => matchesCategory(it, "proper")).length
  };
  const filtered = basePool.filter(it => matchesCategory(it, state.vocab.category));
  if (filtered.length && !filtered.some(it => it.word === state.vocab.selectedWord)) {
    state.vocab.selectedWord = filtered[0].word;
  }
  const hasSecondaryFilter = state.vocab.dateFilter !== "all" || state.vocab.originFilter !== "all" || state.vocab.articleFilter !== "all";
  const dateLabelMap = {
    all: "全部日期", today: "今天加入", "7d": "最近 7 天", "30d": "最近 30 天", older: "30 天以前",
    custom: `${state.vocab.customFrom.slice(5)} ～ ${state.vocab.customTo.slice(5)}`
  };
  const originLabelMap = { all: "全部出處", article: "文章加入", extended: "延伸帶入", manual: "手動加入" };
  const summaryParts = [];
  if (state.vocab.dateFilter !== "all") summaryParts.push(dateLabelMap[state.vocab.dateFilter]);
  if (state.vocab.originFilter !== "all") summaryParts.push(originLabelMap[state.vocab.originFilter]);
  if (state.vocab.articleFilter !== "all") {
    summaryParts.push(state.vocab.articleFilter === "none" ? "未出現於文章" : getArticleTitle(state.vocab.articleFilter));
  }

  const tabsMeta = [
    ["all", "全部"],
    ["unknown", "不會"],
    ["learning", "不熟"],
    ["mastered", "已掌握"],
    ["pos", "其他詞性"],
    ["rel", "關聯字"],
    ["proper", "專有名詞"]
  ];

  const selected = filtered.find(it => it.word === state.vocab.selectedWord);
  let detailHTML = `<p style="color:var(--ink-muted);">左側沒有符合篩選條件的詞條。</p>`;
  if (selected) {
    const sortedOcc = [...selected.occurrences].sort((a, b) => {
      const aIsOrigin = selected.originKind === "article" && selected.originArticleId === a.articleId ? 0 : 1;
      const bIsOrigin = selected.originKind === "article" && selected.originArticleId === b.articleId ? 0 : 1;
      return aIsOrigin - bIsOrigin;
    });

    const occurrencesHTML = sortedOcc.length > 0 ? sortedOcc.map(group => {
      const isOriginArticle = selected.originKind === "article" && selected.originArticleId === group.articleId;
      let primarySent = group.sentences[0];
      if (isOriginArticle) {
        const hit = group.sentences.find(s => s.idx === selected.originSentenceIdx);
        if (hit) primarySent = hit;
      }
      const restSents = group.sentences.filter(s => s.idx !== primarySent.idx);
      const expandKey = `${selected.word}:${group.articleId}`;
      const isExpanded = state.vocab.expandedGroups.has(expandKey);
      const visibleSents = isExpanded ? [primarySent, ...restSents] : [primarySent];

      const renderSent = (s, isPrimary) => {
        const stem = selected.word.length > 4 ? selected.word.slice(0, -1) : selected.word;
        const hlEn = s.en.replace(new RegExp(`\\b(${stem}[a-z]*)\\b`, "i"), "<mark>$1</mark>");
        return `
          <div class="source-item">
            <div class="source-item-head">
              <span class="source-card-title">
                <span>${getArticleTitle(group.articleId)}</span>
                ${isPrimary && isOriginArticle ? `<span class="source-origin-tag">加入原句</span>` : ""}
              </span>
              <button type="button" class="source-jump-btn" data-toast-nav="跳轉至《${getArticleTitle(group.articleId)}》該句">回到該句 ↗</button>
            </div>
            <div class="source-card-en">${hlEn}</div>
          </div>
        `;
      };

      return `
        <div class="source-group">
          ${visibleSents.map((s, i) => renderSent(s, i === 0)).join("")}
          ${restSents.length > 0 ? `
            <button type="button" class="source-expand-btn" data-toggle-expand="${expandKey}">
              ${isExpanded ? `收合其餘 ${restSents.length} 句 ▲` : `展開同文其餘 ${restSents.length} 句 ▼`}
            </button>
          ` : ""}
        </div>
      `;
    }).join("") : `<p style="font-size:13.5px;color:var(--ink-muted);margin:0;">目前文章庫中尚未出現此單字。</p>`;

    const hasRelatedCard = (selected.relatedPos?.length || 0) + (selected.relatedSem?.length || 0) > 0;

    detailHTML = `
      <div class="detail-container">
        <div class="detail-head">
          <div class="detail-word-line">
            <h2 class="detail-word">${selected.word}</h2>
            <button type="button" class="speak-btn" data-speak-text="${selected.word}" title="朗讀單字">${SPEAKER_SVG}</button>
          </div>
          <button type="button" class="more-btn" data-toast-nav="更多詞條操作（忽略／移除）" title="更多">•••</button>
        </div>
        <div class="detail-ipa">${selected.ipa}</div>

        <div class="detail-fam-origin-row">
          ${selected.kind === "active" ? `
            <div class="fam-seg">
              <button type="button" class="fam-seg-btn ${selected.fam === "unknown" ? "is-active" : ""}" data-set-fam="unknown"><span class="status-dot dot-unknown"></span>不會</button>
              <button type="button" class="fam-seg-btn ${selected.fam === "learning" ? "is-active" : ""}" data-set-fam="learning"><span class="status-dot dot-learning"></span>不熟</button>
              <button type="button" class="fam-seg-btn ${selected.fam === "mastered" ? "is-active" : ""}" data-set-fam="mastered"><span class="status-dot dot-mastered"></span>已掌握</button>
            </div>
          ` : ""}
          <div class="origin-inline" title="加入日期：${selected.addedDate}">${formatOriginInline(selected)}</div>
        </div>

        <div class="detail-divider"></div>

        <div class="detail-body-grid ${hasRelatedCard ? "" : "is-single"}">
          <div class="detail-main-col">
            <h3 class="detail-section-title">釋義與詞形變化</h3>
            <div class="def-list">
              ${(selected.defs || [{ pos: selected.pos, text: selected.zh }]).map(d => `
                <div class="def-row"><span class="def-pos">${d.pos}</span><span>${d.text}</span></div>
              `).join("")}
            </div>

            ${selected.inflections?.length ? `
              <div class="sub-label">詞形變化</div>
              <div class="inflection-chips">
                ${selected.inflections.map(([k, v]) => `
                  <span class="inflection-chip"><span class="inf-k">${k}</span><strong>${v}</strong></span>
                `).join("")}
              </div>
            ` : ""}

            ${selected.examples?.length ? `
              <div class="detail-divider"></div>
              <h3 class="detail-section-title">例句</h3>
              <div class="example-list">
                ${selected.examples.map(ex => `
                  <div class="example-row">
                    <span class="example-text">${ex}</span>
                    <button type="button" class="speak-btn is-sm" data-speak-text="${ex}" title="朗讀例句">${SPEAKER_SVG}</button>
                  </div>
                `).join("")}
              </div>
            ` : ""}

            <div class="detail-divider"></div>
            <h3 class="detail-section-title">出現於</h3>
            ${occurrencesHTML}
          </div>

          ${hasRelatedCard ? `
            <aside class="detail-side-card">
              <h3 class="side-card-title">其他詞性與關聯字</h3>
              ${selected.relatedPos?.length ? `
                <div class="related-group">
                  <div class="related-group-label"><span class="status-dot dot-pos"></span>其他詞性</div>
                  <div class="related-chips">
                    ${selected.relatedPos.map(r => `
                      <button type="button" class="related-chip" data-toast-nav="檢視詞條「${r.word}」">
                        <span class="status-dot dot-pos"></span><strong>${r.word}</strong>
                        ${r.zh ? `<span class="rel-zh">${r.zh}</span>` : ""}
                        <span class="rel-pos">${r.pos}</span>
                      </button>
                    `).join("")}
                  </div>
                </div>
              ` : ""}
              ${selected.relatedSem?.length ? `
                <div class="related-group">
                  <div class="related-group-label"><span class="status-dot dot-rel"></span>關聯字・語意相近</div>
                  <div class="related-chips">
                    ${selected.relatedSem.map(r => `
                      <button type="button" class="related-chip" data-toast-nav="檢視詞條「${r.word}」">
                        <span class="status-dot dot-rel"></span><strong>${r.word}</strong>
                        ${r.zh ? `<span class="rel-zh">${r.zh}</span>` : ""}
                        <span class="rel-pos">${r.pos}</span>
                      </button>
                    `).join("")}
                  </div>
                </div>
              ` : ""}
            </aside>
          ` : ""}
        </div>
      </div>
    `;
  }

  container.innerHTML = `
    <div class="vocab-split">
      <section class="vocab-left">
        <div class="vocab-left-head">
          <div class="vocab-title-row">
            <h1>單字庫</h1>
            ${hasSecondaryFilter ? `<button type="button" class="vocab-reset-btn" data-reset-filters>重設篩選</button>` : ""}
          </div>

          <div class="search-wrap">
            <span class="search-icon">${SEARCH_SVG}</span>
            <input class="text-input" id="vocab-search" type="search" value="${state.vocab.search}" placeholder="搜尋單字庫或查新單字 / 片語..." />
          </div>

          <div class="vocab-tabs">
            ${tabsMeta.map(([id, label]) => `
              <button type="button" class="filter-tab ${state.vocab.category === id ? "is-active" : ""}" data-vocab-cat="${id}">
                <span>${label}</span>
                <span class="tabular tab-num">${counts[id]}</span>
              </button>
            `).join("")}
          </div>

          <div class="filter-controls-row">
            <label class="filter-select-wrap ${state.vocab.dateFilter !== "all" ? "is-filtered" : ""}" title="依加入日期篩選">
              <span class="filter-select-icon">${CAL_SVG}</span>
              <select class="filter-select" id="select-date-filter" aria-label="加入日期篩選">
                <option value="all" ${state.vocab.dateFilter === "all" ? "selected" : ""}>全部日期</option>
                <option value="today" ${state.vocab.dateFilter === "today" ? "selected" : ""}>今天加入</option>
                <option value="7d" ${state.vocab.dateFilter === "7d" ? "selected" : ""}>最近 7 天</option>
                <option value="30d" ${state.vocab.dateFilter === "30d" ? "selected" : ""}>最近 30 天</option>
                <option value="older" ${state.vocab.dateFilter === "older" ? "selected" : ""}>30 天以前</option>
                <option value="custom" ${state.vocab.dateFilter === "custom" ? "selected" : ""}>自訂區間…</option>
              </select>
              <span class="filter-select-chevron">${CHEVRON_SVG}</span>
            </label>

            <label class="filter-select-wrap ${state.vocab.originFilter !== "all" ? "is-filtered" : ""}" title="依單字出處篩選">
              <span class="filter-select-icon">${TAG_SVG}</span>
              <select class="filter-select" id="select-origin-filter" aria-label="單字出處篩選">
                <option value="all" ${state.vocab.originFilter === "all" ? "selected" : ""}>全部出處</option>
                <option value="article" ${state.vocab.originFilter === "article" ? "selected" : ""}>文章加入</option>
                <option value="extended" ${state.vocab.originFilter === "extended" ? "selected" : ""}>延伸帶入</option>
                <option value="manual" ${state.vocab.originFilter === "manual" ? "selected" : ""}>手動加入</option>
              </select>
              <span class="filter-select-chevron">${CHEVRON_SVG}</span>
            </label>
          </div>

          <div class="filter-controls-full">
            <label class="filter-select-wrap ${state.vocab.articleFilter !== "all" ? "is-filtered" : ""}" title="依出現文章篩選">
              <span class="filter-select-icon">${DOC_SVG}</span>
              <select class="filter-select" id="select-article-filter" aria-label="出現文章篩選">
                <option value="all" ${state.vocab.articleFilter === "all" ? "selected" : ""}>全部文章</option>
                ${ARTICLES.map(a => `<option value="${a.id}" ${state.vocab.articleFilter === a.id ? "selected" : ""}>${a.title}</option>`).join("")}
                <option value="none" ${state.vocab.articleFilter === "none" ? "selected" : ""}>未出現於任何文章</option>
              </select>
              <span class="filter-select-chevron">${CHEVRON_SVG}</span>
            </label>
          </div>

          ${state.vocab.dateFilter === "custom" ? `
            <div class="custom-date-bar">
              <input type="date" class="date-input" id="date-from" value="${state.vocab.customFrom}" aria-label="起始日期" />
              <span>至</span>
              <input type="date" class="date-input" id="date-to" value="${state.vocab.customTo}" aria-label="結束日期" />
            </div>
          ` : ""}
        </div>

        ${hasSecondaryFilter ? `
          <div class="filter-summary-strip">
            <span style="overflow:hidden;text-overflow:ellipsis;white-space:nowrap;">${summaryParts.join(" · ")}</span>
            <span class="tabular" style="flex-shrink:0;font-weight:600;">${filtered.length} 詞</span>
          </div>
        ` : ""}

        <div class="vocab-list">
          ${filtered.length > 0 ? filtered.map(it => {
            const dot = it.kind === "active" ? `dot-${it.fam}` : `dot-${it.kind}`;
            return `
              <button type="button" class="vocab-row ${it.word === state.vocab.selectedWord ? "is-selected" : ""}" data-select-word="${it.word}">
                <span class="status-dot ${dot}"></span>
                <div class="vocab-row-main">
                  <div class="vocab-row-top">
                    <span class="vocab-row-word">${it.word}</span>
                    <span class="pos-mini-badge">${it.pos}</span>
                  </div>
                  <div class="vocab-row-sub">${it.zh}</div>
                </div>
              </button>
            `;
          }).join("") : `
            <div class="vocab-empty">
              <span>目前篩選條件下沒有符合的單字</span>
              <button type="button" class="vocab-reset-btn" data-reset-filters>清除篩選條件</button>
            </div>
          `}
        </div>
      </section>

      <section class="vocab-right">${detailHTML}</section>
    </div>
  `;
}

function renderMaskedZh(card, revealed) {
  if (!card.zhTarget || !card.zhFull.includes(card.zhTarget)) return card.zhFull;
  const replacement = revealed
    ? `<span class="cloze-revealed">${card.zhTarget}</span>`
    : `<span class="cloze-blank">___</span>`;
  return card.zhFull.replace(card.zhTarget, replacement);
}

function renderQuizView(container) {
  const q = state.quiz;
  const card = QUIZ_CARDS[q.viewIdx];
  const isRevising = q.viewIdx < q.activeIdx;
  const isExtended = card.kind === "pos" || card.kind === "rel";
  const hist = q.history[q.viewIdx];
  const dotClass = isExtended ? `dot-${card.kind}` : `dot-${card.fam}`;
  const kindMeta = isExtended
    ? `${card.kind === "pos" ? "其他詞性" : "關聯字"} · 首次評分將轉為主動單字`
    : `主動單字 · ${{ unknown: "不會", learning: "不熟", mastered: "已掌握" }[card.fam]}`;
  const highlightedEn = card.en.replace(new RegExp(`\\b(${card.word}[a-z]*)\\b`, "i"), "<mark>$1</mark>");

  const ratingButtonsHTML = isExtended ? `
    <div class="rate-row is-three">
      <button type="button" class="rate-btn ${isRevising && hist?.rating === "again" ? "is-prev-choice" : ""}" data-rate="again">
        <span class="rate-main">不會</span><span class="rate-sub">進收尾 · 明天到期</span>
      </button>
      <button type="button" class="rate-btn ${isRevising && hist?.rating === "learning" ? "is-prev-choice" : ""}" data-rate="learning">
        <span class="rate-main">不熟</span><span class="rate-sub">1～3 天後</span>
      </button>
      <button type="button" class="rate-btn ${isRevising && hist?.rating === "mastered" ? "is-prev-choice" : ""}" data-rate="mastered">
        <span class="rate-main">已掌握</span><span class="rate-sub">30 天後</span>
      </button>
    </div>
  ` : `
    <div class="rate-row">
      <button type="button" class="rate-btn ${isRevising && hist?.rating === "again" ? "is-prev-choice" : ""}" data-rate="again">
        <span class="rate-main">不會</span><span class="rate-sub">進收尾 · 明天到期</span>
      </button>
      <button type="button" class="rate-btn ${isRevising && hist?.rating === "good" ? "is-prev-choice" : ""}" data-rate="good">
        <span class="rate-main">會</span><span class="rate-sub">${card.nextDays} 天後</span>
      </button>
    </div>
  `;

  container.innerHTML = `
    <div class="quiz-area">
      <div class="quiz-shell">
        <div class="quiz-top-bar">
          <button type="button" class="ghost-btn" data-toast-nav="返回測驗首頁">‹ 返回測驗首頁</button>
          <span class="tabular">第 1 輪 · ${q.viewIdx + 1} / ${QUIZ_CARDS.length}</span>
        </div>
        <div class="variant-b-stage">
          <button type="button" class="side-arrow-btn" data-go-prev ${q.viewIdx === 0 ? "disabled" : ""} title="上一題">←</button>
          <div>
            ${isRevising ? `
              <div class="edit-banner">
                <span>正在檢視／修正第 ${q.viewIdx + 1} 題（原評為「${{ again: "不會", learning: "不熟", good: "會", mastered: "已掌握" }[hist.rating]}」）</span>
                <button type="button" class="ghost-btn is-accent" data-jump-current>回到第 ${q.activeIdx + 1} 題</button>
              </div>
            ` : ""}
            <div class="quiz-card">
              <div>
                <div class="card-head">
                  <span class="card-meta"><span class="status-dot ${dotClass}"></span>${kindMeta}</span>
                  <button type="button" class="speak-btn" data-speak-text="${card.word}" title="朗讀單字">${SPEAKER_SVG}</button>
                </div>
                <div class="word-stage">
                  <h1 class="quiz-word">${card.word}</h1>
                  <div class="quiz-ipa">${card.ipa}</div>
                  <div class="hint-actions">
                    <button type="button" class="pill-action" data-toggle-example>${q.showExample ? "隱藏例句" : "顯示例句"}</button>
                    ${q.showExample ? `
                      <button type="button" class="pill-action" data-toggle-trans>${q.showTrans ? "隱藏翻譯" : "翻譯例句"}</button>
                      <button type="button" class="pill-action" data-speak-text="${card.en}">朗讀例句</button>
                    ` : ""}
                  </div>
                  ${q.showExample ? `
                    <div class="hint-box">
                      <div class="hint-en">${highlightedEn}</div>
                      ${q.showTrans ? `<div class="hint-zh">${renderMaskedZh(card, q.revealed)}</div>` : ""}
                    </div>
                  ` : ""}
                  ${q.revealed ? `
                    <div class="answer-block"><div class="def-row"><span class="def-pos">${card.pos}</span><span>${card.zh}</span></div></div>
                  ` : ""}
                </div>
              </div>
              <div class="card-bottom">
                ${!q.revealed ? `<button type="button" class="reveal-btn" data-reveal>顯示答案</button>` : ""}
                ${ratingButtonsHTML}
              </div>
            </div>
          </div>
          <button type="button" class="side-arrow-btn ${isRevising ? "is-return" : ""}" data-jump-current ${!isRevising ? "disabled" : ""} title="回到第 ${q.activeIdx + 1} 題">→</button>
        </div>
      </div>
    </div>
  `;
}

function render() {
  document.documentElement.setAttribute("data-theme", state.theme);
  document.getElementById("app").setAttribute("data-theme", state.theme);
  document.getElementById("nav-vocab").textContent = String(VOCAB_ITEMS.length);
  document.querySelectorAll("[data-theme-set]").forEach(b => b.classList.toggle("is-selected", b.getAttribute("data-theme-set") === state.theme));
  document.querySelectorAll("[data-switch-view]").forEach(b => b.classList.toggle("is-active", b.getAttribute("data-switch-view") === state.view));
  const main = document.getElementById("main-area");
  if (state.view === "vocab") renderVocabView(main);
  else renderQuizView(main);
}

function applyQuizRate(rating) {
  const q = state.quiz;
  const card = QUIZ_CARDS[q.viewIdx];
  const isRevising = q.viewIdx < q.activeIdx;
  const label = { again: "不會", learning: "不熟", good: "會", mastered: "已掌握" }[rating];
  q.history[q.viewIdx] = { rating, revisions: (q.history[q.viewIdx]?.revisions || 0) + (isRevising ? 1 : 0) };
  if (isRevising) {
    showToast(`已回滾快照並修正第 ${q.viewIdx + 1} 題「${card.word}」為「${label}」`);
  } else {
    showToast(`「${card.word}」評為「${label}」${rating === "again" ? "（進錯題收尾 · 下次到期推至明天）" : ""}`);
    if (q.activeIdx < QUIZ_CARDS.length - 1) {
      q.activeIdx += 1; q.viewIdx = q.activeIdx; q.showExample = false; q.showTrans = false; q.revealed = false;
    }
  }
  render();
}

document.addEventListener("click", (e) => {
  const t = e.target;
  const sw = t.closest("[data-switch-view]");
  if (sw) { state.view = sw.getAttribute("data-switch-view"); render(); return; }
  const th = t.closest("[data-theme-set]");
  if (th) { state.theme = th.getAttribute("data-theme-set"); render(); return; }
  const tn = t.closest("[data-toast-nav]");
  if (tn) { showToast(tn.getAttribute("data-toast-nav")); return; }
  const sp = t.closest("[data-speak-text]");
  if (sp) { speakText(sp.getAttribute("data-speak-text")); return; }
  const cat = t.closest("[data-vocab-cat]");
  if (cat) { state.vocab.category = cat.getAttribute("data-vocab-cat"); render(); return; }
  const wd = t.closest("[data-select-word]");
  if (wd) { state.vocab.selectedWord = wd.getAttribute("data-select-word"); render(); return; }
  const fm = t.closest("[data-set-fam]");
  if (fm) {
    const it = VOCAB_ITEMS.find(v => v.word === state.vocab.selectedWord);
    if (it && it.kind === "active") {
      it.fam = fm.getAttribute("data-set-fam");
      render();
    }
    return;
  }
  const exp = t.closest("[data-toggle-expand]");
  if (exp) {
    const k = exp.getAttribute("data-toggle-expand");
    if (state.vocab.expandedGroups.has(k)) state.vocab.expandedGroups.delete(k);
    else state.vocab.expandedGroups.add(k);
    render(); return;
  }
  if (t.closest("[data-reset-filters]")) {
    state.vocab.dateFilter = "all"; state.vocab.originFilter = "all"; state.vocab.articleFilter = "all"; state.vocab.category = "all"; state.vocab.search = "";
    render(); return;
  }
  if (t.closest("[data-go-prev]") && state.quiz.viewIdx > 0) {
    state.quiz.viewIdx -= 1; state.quiz.showExample = false; state.quiz.showTrans = false; state.quiz.revealed = false; render(); return;
  }
  if (t.closest("[data-jump-current]") && state.quiz.viewIdx !== state.quiz.activeIdx) {
    state.quiz.viewIdx = state.quiz.activeIdx; state.quiz.showExample = false; state.quiz.showTrans = false; state.quiz.revealed = false; render(); return;
  }
  if (t.closest("[data-toggle-example]")) {
    state.quiz.showExample = !state.quiz.showExample;
    if (!state.quiz.showExample) state.quiz.showTrans = false;
    render(); return;
  }
  if (t.closest("[data-toggle-trans]") && state.quiz.showExample) {
    state.quiz.showTrans = !state.quiz.showTrans; render(); return;
  }
  if (t.closest("[data-reveal]")) { state.quiz.revealed = true; render(); return; }
  const rb = t.closest("[data-rate]");
  if (rb) { applyQuizRate(rb.getAttribute("data-rate")); return; }
});

document.addEventListener("change", (e) => {
  if (e.target.id === "select-date-filter") { state.vocab.dateFilter = e.target.value; render(); }
  if (e.target.id === "select-origin-filter") { state.vocab.originFilter = e.target.value; render(); }
  if (e.target.id === "select-article-filter") { state.vocab.articleFilter = e.target.value; render(); }
  if (e.target.id === "date-from") { state.vocab.customFrom = e.target.value; render(); }
  if (e.target.id === "date-to") { state.vocab.customTo = e.target.value; render(); }
});

document.addEventListener("input", (e) => {
  if (e.target.id === "vocab-search") { state.vocab.search = e.target.value; render(); }
});

document.addEventListener("keydown", (e) => {
  const tag = (document.activeElement?.tagName || "").toLowerCase();
  if (tag === "input" || tag === "select" || tag === "textarea") return;
  if (state.view !== "quiz") return;
  const q = state.quiz;
  const card = QUIZ_CARDS[q.viewIdx];
  const isExtended = card.kind === "pos" || card.kind === "rel";
  if (e.key === "ArrowLeft" && q.viewIdx > 0) { e.preventDefault(); q.viewIdx -= 1; q.showExample = false; q.showTrans = false; q.revealed = false; render(); }
  else if (e.key === "ArrowRight" && q.viewIdx !== q.activeIdx) { e.preventDefault(); q.viewIdx = q.activeIdx; q.showExample = false; q.showTrans = false; q.revealed = false; render(); }
  else if (e.code === "Space" || e.key === " ") { e.preventDefault(); if (!q.revealed) { q.revealed = true; render(); } }
  else if (e.key === "e" || e.key === "E") { e.preventDefault(); q.showExample = !q.showExample; if (!q.showExample) q.showTrans = false; render(); }
  else if (e.key === "t" || e.key === "T") { e.preventDefault(); if (q.showExample) { q.showTrans = !q.showTrans; render(); } }
  else if (e.key === "1") { e.preventDefault(); applyQuizRate("again"); }
  else if (e.key === "2") { e.preventDefault(); applyQuizRate(isExtended ? "learning" : "good"); }
  else if (e.key === "3" && isExtended) { e.preventDefault(); applyQuizRate("mastered"); }
  else if ((e.key === "r" || e.key === "R") && e.ctrlKey) { e.preventDefault(); if (q.showExample) speakText(card.en); }
  else if ((e.key === "r" || e.key === "R") && !e.metaKey && !e.ctrlKey && !e.altKey) { e.preventDefault(); speakText(card.word); }
});

render();
