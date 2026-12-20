/* Final Interactive Prototype — English Reading App (macOS SwiftUI Fidelity + Phase 3-2) */

const PRONOUN_WHITELIST = new Set([
  "it", "its", "itself",
  "this", "that", "these", "those",
  "they", "them", "their", "theirs", "themselves",
  "he", "him", "his", "himself",
  "she", "her", "hers", "herself",
  "which", "who", "whom", "whose",
  "such", "former", "latter", "one", "ones"
]);

const ARTICLES = [
  {
    id: "art-1",
    title: "Engineering Culture and Resilient Migrations",
    preview: "Early last spring, our infrastructure group designed the zero-downtime migration protocol to move live traffic without interrupting active readers.",
    date: "2026/12/10 21:15",
    units: [
      { index: 0, isTitle: true, hasGap: false, text: "Engineering Culture and Resilient Migrations", zh: "工程文化與具韌性的系統遷移" },
      { index: 1, hasGap: false, text: "Early last spring, our infrastructure group designed the zero-downtime migration protocol to move live traffic without interrupting active readers.", zh: "去年初春，我們的基礎設施團隊設計了一套零停機遷移協議，能在不中斷線上讀者的情況下轉移即時流量。" },
      { index: 2, hasGap: false, text: "In light of tight release deadlines, the team documented every rollback step before touching production.", zh: "鑑於緊迫的發布期限，團隊在動到正式環境之前就先記錄了每一個回滾步驟。" },
      { index: 3, hasGap: true, text: "During onboarding, junior engineers often take his generous mentorship for granted until they face their first midnight outage.", zh: "在新人入職期間，資淺工程師常常把他的慷慨指導視為理所當然，直到遇上第一次深夜當機。" },
      { index: 4, hasGap: false, text: "After two intense reviews, Elena came up with a cleaner deployment checklist for Machine Learning pipelines.", zh: "經過兩場密集審查後，Elena 為機器學習管線想出了一份更俐落的部署檢查清單。" },
      { index: 5, hasGap: true, text: "The compiler flagged a subtle race condition, and it halted the release before any customer noticed.", zh: "編譯器標記出一個隱微的競態條件，並在任何客戶察覺之前中止了這次發布。" },
      { index: 6, hasGap: true, text: "For years, the legacy caching layer silently absorbed malformed queries whenever upstream partners pushed unannounced schema edits.", zh: "多年來，每當上游合作夥伴推送未事先通知的結構變更時，舊版快取層總會默默吸收異常查詢。" },
      { index: 7, hasGap: false, text: "Monitoring dashboards stayed green most afternoons, giving product managers a false sense of calm during seasonal traffic spikes.", zh: "監控儀表板在多數午後都維持綠燈，讓產品經理在季節性流量高峰期間產生了虛假的安心感。" },
      { index: 8, hasGap: false, text: "Several services quietly bypassed validation checks to shave a few milliseconds off average latency.", zh: "有幾個服務悄悄跳過了驗證檢查，只為了把平均延遲壓低幾毫秒。" },
      { index: 9, hasGap: false, text: "Because newer microservices still depended on that fragile component, a single timeout rippled across four regions.", zh: "由於較新的微服務仍仰賴那個脆弱的元件，單一次逾時便迅速波及四個區域。" },
      { index: 10, hasGap: true, text: "The postmortem revealed that automated alerts had been muted for three weeks, which delayed recovery by nearly two hours.", zh: "事後檢討報告揭露自動告警已被靜音長達三週，這導致復原時間延誤了將近兩小時。" },
      { index: 11, hasGap: true, text: "Teams began pairing on every high-risk database migration and rehearsing failure drills on staging clusters every Friday.", zh: "團隊開始在每一次高風險資料庫遷移時結對作業，並於每週五在預備叢集演練故障復原。" },
      { index: 12, hasGap: false, text: "Even small configuration changes now require peer review, clear rollback notes, and automated latency verification.", zh: "現在即使是微小的設定調整，也都需要同儕審查、清楚的回滾筆記與自動化延遲驗證。" },
      { index: 13, hasGap: false, text: "Over six months, incident counts dropped steadily while deployment frequency doubled across the entire organization.", zh: "六個月內，事故次數穩步下降，同時整個組織的部署頻率也翻了一倍。" },
      { index: 14, hasGap: true, text: "Engineers also started writing concise weekly field notes so newcomers could understand why certain guardrails exist.", zh: "工程師們也開始撰寫精簡的每週現場筆記，讓新成員理解特定防護機制存在的原因。" },
      { index: 15, hasGap: false, text: "Rather than blaming individuals, retrospectives focused on shortening feedback loops and removing ambiguous handoffs.", zh: "回顧會議不再究責個人，而是聚焦於縮短回饋循環並消除模糊的交接流程。" },
      { index: 16, hasGap: true, text: "Ultimately, this proved that careful preparation outlasts heroic midnight fixes every single time.", zh: "最終，這證明了周延的準備每次都比深夜英雄式搶修更經得起考驗。" }
    ]
  }
];

const ARTICLE_UNITS = ARTICLES[0].units;

const DETECTED_PHRASES = [
  {
    id: "ph-in-light-of",
    unitIndex: 2,
    lemma: "in light of",
    displayForm: "in light of",
    ipa: "/ɪn laɪt əv/",
    isDiscontinuous: false,
    wordPositions: [0, 1, 2],
    pos: "片",
    senseZh: "鑑於；考慮到",
    dictDefs: [{ pos: "片", zh: "鑑於；考量到某情況", en: "taking something into consideration" }]
  },
  {
    id: "ph-take-for-granted",
    unitIndex: 3,
    lemma: "take ... for granted",
    displayForm: "take ... for granted",
    ipa: "/teɪk ... fɔːr ˈɡræntɪd/",
    isDiscontinuous: true,
    wordPositions: [5, 9, 10],
    bridgePositions: [6, 7, 8],
    pos: "片",
    senseZh: "把……視為理所當然；輕視",
    dictDefs: [{ pos: "片", zh: "將某人的付出或某事物視為理所當然、不知珍惜", en: "fail to appreciate someone or something that is very familiar" }]
  },
  {
    id: "ph-come-up",
    unitIndex: 4,
    lemma: "come up",
    displayForm: "come up",
    ipa: "/kʌm ʌp/",
    isDiscontinuous: false,
    wordPositions: [5, 6],
    pos: "片",
    senseZh: "出現；被提及",
    dictDefs: [{ pos: "片", zh: "出現；發生；被提出討論", en: "occur or present itself" }]
  },
  {
    id: "ph-come-up-with",
    unitIndex: 4,
    lemma: "come up with",
    displayForm: "come up with",
    ipa: "/kʌm ʌp wɪð/",
    isDiscontinuous: false,
    wordPositions: [5, 6, 7],
    pos: "片",
    senseZh: "想出；提出（計畫、辦法）",
    dictDefs: [{ pos: "片", zh: "想出、提出某個點子、解決方案或清單", en: "produce or think of something, especially a plan or idea" }]
  },
  {
    id: "ph-for-ml",
    unitIndex: 4,
    lemma: "for machine learning",
    displayForm: "for machine learning",
    ipa: "",
    isDiscontinuous: false,
    wordPositions: [12, 13, 14],
    pos: "片",
    senseZh: "用於機器學習",
    dictDefs: [{ pos: "片", zh: "供機器學習流程使用", en: "intended for machine learning workflows" }]
  }
];

const PROPER_NOUNS = [
  {
    unitIndex: 4,
    wordPositions: [13, 14],
    lemma: "machine learning",
    displayForm: "Machine Learning",
    note: "機器學習：透過資料訓練統計或類神經模型，讓系統從經驗中自動改進預測與決策能力的領域。"
  }
];

const COREF_MAP = {
  "5:8": {
    pronounWord: "it",
    kind: "span",
    targetUnitIndex: 5,
    targetWordPositions: [3, 4, 5, 6],
    targetText: "a subtle race condition",
    summaryZh: "指前一個子句中編譯器標記出來的「隱微競態條件（a subtle race condition）」，正是這個問題讓發布流程中止。"
  },
  "9:6": {
    pronounWord: "that",
    kind: "span",
    targetUnitIndex: 6,
    targetWordPositions: [2, 3, 4, 5],
    targetText: "the legacy caching layer",
    summaryZh: "此處的 that（與 fragile component 合稱）指前文提到的「舊版快取層（the legacy caching layer）」。"
  },
  "10:12": {
    pronounWord: "which",
    kind: "clause",
    targetUnitIndex: 10,
    targetWordPositions: [4, 5, 6, 7, 8, 9, 10, 11],
    targetText: "automated alerts had been muted for three weeks",
    summaryZh: "指代前面整個事件：「自動告警已被靜音長達三週」這件事，導致復原時間延誤將近兩小時。"
  },
  "16:1": {
    pronounWord: "this",
    kind: "span",
    targetUnitIndex: 1,
    targetWordPositions: [7, 8, 9, 10],
    targetText: "the zero-downtime migration protocol",
    summaryZh: "回指文章開頭建立的「零停機遷移協議（the zero-downtime migration protocol）」及其後續落實的演練流程。"
  }
};

const WORD_DICT = {
  take: {
    lemma: "take", ipa: "/teɪk/", pos: "動", zh: "拿取；接受；採取", en: "lay hold of or accept something",
    inflections: [{ label: "過去式", form: "took" }, { label: "過去分詞", form: "taken" }, { label: "現在分詞", form: "taking" }],
    related: {
      synonyms: [{ en: "accept", zh: "接受", pos: "動" }, { en: "adopt", zh: "採用", pos: "動" }]
    },
    examples: [{ en: "Take a moment to review the checklist.", zh: "花點時間檢視一下檢查清單。" }]
  },
  granted: {
    lemma: "granted", ipa: "/ˈɡræntɪd/", pos: "形", zh: "被當作理所當然的；已獲准的", en: "assumed to be true or accepted without question",
    inflections: [{ label: "原型", form: "grant" }],
    related: { posFamily: [{ en: "grant", zh: "授予；同意", pos: "動" }] },
    examples: []
  },
  came: {
    lemma: "come", ipa: "/kʌm/", pos: "動", zh: "來到；出現", en: "move or travel toward",
    inflectionFrom: "過去式",
    inflections: [{ label: "過去式", form: "came" }, { label: "過去分詞", form: "come" }, { label: "現在分詞", form: "coming" }],
    related: { synonyms: [{ en: "arrive", zh: "抵達", pos: "動" }] },
    examples: []
  },
  resilient: {
    lemma: "resilient", ipa: "/rɪˈzɪljənt/", pos: "形", zh: "有韌性的；能迅速恢復的", en: "able to withstand or recover quickly from difficult conditions",
    inflections: [],
    related: {
      posFamily: [{ en: "resilience", zh: "韌性；復原力", pos: "名" }],
      synonyms: [{ en: "robust", zh: "穩健的", pos: "形" }]
    },
    examples: [{ en: "Resilient migrations protect active readers during live cutovers.", zh: "具韌性的遷移能在線上切換期間保護活躍讀者。" }]
  },
  postmortem: {
    lemma: "postmortem", ipa: "/ˌpoʊstˈmɔːrtəm/", pos: "名", zh: "事後檢討報告", en: "an analysis of an event after it has occurred",
    inflections: [{ label: "複數", form: "postmortems" }],
    related: { synonyms: [{ en: "retrospective", zh: "回顧會議", pos: "名" }] },
    examples: [{ en: "The postmortem revealed that automated alerts had been muted.", zh: "事後檢討報告揭露自動告警已被靜音。" }]
  },
  outage: {
    lemma: "outage", ipa: "/ˈaʊtɪdʒ/", pos: "名", zh: "中斷；當機停擺", en: "a period when a service or power supply is unavailable",
    inflections: [{ label: "複數", form: "outages" }],
    related: { synonyms: [{ en: "downtime", zh: "停機時間", pos: "名" }] },
    examples: [{ en: "They rarely experienced a midnight outage after adding drills.", zh: "加入演練後他們很少再遇到深夜當機。" }]
  },
  mentorship: {
    lemma: "mentorship", ipa: "/ˈmentərʃɪp/", pos: "名", zh: "指導關係；導師制", en: "guidance provided by an experienced mentor",
    inflections: [],
    related: { posFamily: [{ en: "mentor", zh: "導師；指導", pos: "名" }] },
    examples: []
  },
  fragile: {
    lemma: "fragile", ipa: "/ˈfrædʒəl/", pos: "形", zh: "脆弱的；易受損的", en: "easily broken or damaged",
    inflections: [],
    related: { synonyms: [{ en: "brittle", zh: "易碎的", pos: "形" }] },
    examples: []
  }
};

let VOCAB_ENTRIES = [
  {
    id: "v1", lemma: "take ... for granted", ipa: "/teɪk ... fɔːr ˈɡræntɪd/", form: "phrase",
    category: "learning", pos: "片", origin: "article", articleId: "art-1", tags: ["工程遷移"],
    zhBrief: "把……視為理所當然；輕視", enBrief: "fail to appreciate someone or something familiar",
    dateBucket: "today",
    exampleEn: "Junior engineers often take his generous mentorship for granted until they face their first outage.",
    exampleEnHighlights: ["take", "for granted"],
    exampleZh: "資淺工程師常常把他的慷慨指導視為理所當然，直到遇到第一次深夜當機。",
    exampleZhTarget: "視為理所當然"
  },
  {
    id: "v2", lemma: "in light of", ipa: "/ɪn laɪt əv/", form: "phrase",
    category: "unknown", pos: "片", origin: "article", articleId: "art-1", tags: ["工程遷移"],
    zhBrief: "鑑於；考慮到", enBrief: "taking something into consideration",
    dateBucket: "today",
    exampleEn: "In light of tight release deadlines, the team documented every rollback step.",
    exampleEnHighlights: ["In light of"],
    exampleZh: "鑑於緊迫的發布期限，團隊記錄了每一個回滾步驟。",
    exampleZhTarget: "鑑於"
  },
  {
    id: "v3", lemma: "come up with", ipa: "/kʌm ʌp wɪð/", form: "phrase",
    category: "mastered", pos: "片", origin: "article", articleId: "art-1", tags: [],
    zhBrief: "想出；提出（計畫、辦法）", enBrief: "think of or produce an idea or plan",
    dateBucket: "7d",
    exampleEn: "Elena came up with a cleaner deployment checklist for pipelines.",
    exampleEnHighlights: ["came up with"],
    exampleZh: "Elena 想出了一份更乾淨的部署檢查清單。",
    exampleZhTarget: "想出"
  },
  {
    id: "v4", lemma: "resilient", ipa: "/rɪˈzɪljənt/", form: "word",
    category: "learning", pos: "形", origin: "article", articleId: "art-1", tags: ["工程遷移"],
    zhBrief: "有韌性的；能迅速恢復的", enBrief: "able to recover quickly from difficulties",
    dateBucket: "today",
    exampleEn: "Resilient migrations protect active readers during live cutovers.",
    exampleEnHighlights: ["Resilient"],
    exampleZh: "具韌性的遷移能在線上切換期間保護活躍讀者。",
    exampleZhTarget: "具韌性的"
  },
  {
    id: "v5", lemma: "postmortem", ipa: "/ˌpoʊstˈmɔːrtəm/", form: "word",
    category: "unknown", pos: "名", origin: "article", articleId: "art-1", tags: [],
    zhBrief: "事後檢討報告", enBrief: "an analysis of an incident after it occurred",
    dateBucket: "7d",
    exampleEn: "The postmortem revealed that automated alerts had been muted.",
    exampleEnHighlights: ["postmortem"],
    exampleZh: "事後檢討報告揭露自動告警已被靜音。",
    exampleZhTarget: "事後檢討報告"
  },
  {
    id: "v6", lemma: "outage", ipa: "/ˈaʊtɪdʒ/", form: "word",
    category: "mastered", pos: "名", origin: "article", articleId: "art-1", tags: [],
    zhBrief: "中斷；當機停擺", enBrief: "a period when a service is unavailable",
    dateBucket: "7d",
    exampleEn: "They rarely experienced a midnight outage after adding drills.",
    exampleEnHighlights: ["outage"],
    exampleZh: "加入演練後他們很少再遇到深夜當機。",
    exampleZhTarget: "當機"
  },
  {
    id: "v7", lemma: "mentorship", ipa: "/ˈmentərʃɪp/", form: "word",
    category: "pos", pos: "名", origin: "extended", articleId: "art-1", tags: [],
    zhBrief: "指導關係；導師制", enBrief: "guidance provided by a mentor",
    dateBucket: "7d",
    exampleEn: "Generous mentorship accelerates onboarding.",
    exampleEnHighlights: ["mentorship"],
    exampleZh: "慷慨的指導能加速新人上手。",
    exampleZhTarget: "指導"
  },
  {
    id: "v8", lemma: "fragile", ipa: "/ˈfrædʒəl/", form: "word",
    category: "related", pos: "形", origin: "extended", articleId: "art-1", tags: [],
    zhBrief: "脆弱的", enBrief: "easily broken or damaged",
    dateBucket: "7d",
    exampleEn: "Newer services depended on that fragile component.",
    exampleEnHighlights: ["fragile"],
    exampleZh: "較新的服務依賴那個脆弱的元件。",
    exampleZhTarget: "脆弱的"
  },
  {
    id: "v9", lemma: "Machine Learning", ipa: "", form: "word",
    category: "proper", pos: "專", origin: "article", articleId: "art-1", tags: [],
    zhBrief: "機器學習：透過資料訓練統計或類神經模型的領域", enBrief: "",
    dateBucket: "today",
    exampleEn: "Elena created a cleaner deployment checklist for Machine Learning pipelines.",
    exampleEnHighlights: ["Machine Learning"],
    exampleZh: "Elena 為機器學習管線建立了更乾淨的部署清單。",
    exampleZhTarget: "機器學習"
  }
];

/* ================= STATE ================= */
const state = {
  theme: "paper",
  activeView: "reader",
  sidebarCollapsed: false,
  phraseDetectionEnabled: true,
  showExtendedHighlights: true,
  showEnglishDefinitions: true,
  focusedUnitIndex: 3,
  expandedTranslations: new Set(),
  selection: null,
  moreMenuOpen: false,
  debounceTimer: null,
  edgeActions: {
    top: null,
    bottom: null
  },
  vocab: {
    search: "",
    formFilter: "all",
    dateFilter: "all",
    originFilter: "all",
    articleFilter: "all",
    tagFilter: "all",
    category: "all",
    drawerOpen: false,
    selectedId: "v1"
  },
  quiz: {
    stage: "home",
    includePos: false,
    includeRelated: false,
    cards: ["v1", "v2", "v4"],
    index: 0,
    showHint: false,
    showHintTranslation: false,
    flipped: false
  }
};

function tokenizeSentence(text) {
  const parts = text.match(/[A-Za-z]+(?:[-'][A-Za-z]+)*|[^A-Za-z]+/g) || [];
  let wordIdx = 0;
  return parts.map((chunk, rawIdx) => {
    const isWord = /^[A-Za-z]/.test(chunk);
    const token = { rawIdx, text: chunk, isWord, wordIndex: isWord ? wordIdx : -1, norm: isWord ? chunk.toLowerCase() : "" };
    if (isWord) wordIdx += 1;
    return token;
  });
}

const UNIT_TOKENS = ARTICLE_UNITS.map((u) => tokenizeSentence(u.text));

/* ================= PRIORITY & LOOKUP RESOLUTION ================= */
function findProperNounAt(unitIndex, wordIndex) {
  return PROPER_NOUNS.find((p) => p.unitIndex === unitIndex && p.wordPositions.includes(wordIndex)) || null;
}

function findBestPhraseAt(unitIndex, wordIndex) {
  if (!state.phraseDetectionEnabled) return null;
  const matches = DETECTED_PHRASES.filter((p) => p.unitIndex === unitIndex && p.wordPositions.includes(wordIndex));
  if (!matches.length) return null;
  matches.sort((a, b) => b.wordPositions.length - a.wordPositions.length);
  return matches[0];
}

function findCorefAt(unitIndex, wordIndex, normWord) {
  if (!PRONOUN_WHITELIST.has(normWord)) return null;
  return COREF_MAP[`${unitIndex}:${wordIndex}`] || null;
}

function findWordVocabCategory(normWord) {
  const entry = VOCAB_ENTRIES.find((v) => v.form === "word" && v.lemma.toLowerCase() === normWord);
  return entry ? entry.category : null;
}

function selectWord(unitIndex, wordIndex) {
  state.focusedUnitIndex = unitIndex;
  state.moreMenuOpen = false;
  clearTimeout(state.debounceTimer);

  const tok = UNIT_TOKENS[unitIndex].find((t) => t.wordIndex === wordIndex);
  if (!tok) return;

  const proper = findProperNounAt(unitIndex, wordIndex);
  const phrase = findBestPhraseAt(unitIndex, wordIndex);
  const coref = findCorefAt(unitIndex, wordIndex, tok.norm);

  let mode = "word";
  if (proper) mode = "proper";
  else if (phrase) mode = "phrase";
  else if (coref) mode = "coref";

  state.selection = {
    unitIndex,
    clickedWordIndex: wordIndex,
    mode,
    phrase,
    proper,
    coref,
    chainedStack: [],
    manualStartWord: wordIndex,
    manualEndWord: wordIndex,
    manualPending: false,
    manualTranslation: ""
  };

  renderReader();
  requestAnimationFrame(() => {
    if (mode === "coref" && coref) {
      handleCorefInitialViewport(unitIndex, wordIndex, coref);
    } else {
      updateCorefOverlayAndArrows();
    }
  });
}

function switchSelectionMode(newMode) {
  if (!state.selection) return;
  state.selection.mode = newMode;
  state.selection.chainedStack = [];
  state.moreMenuOpen = false;
  renderReader();
  requestAnimationFrame(updateCorefOverlayAndArrows);
}

function expandManualSelection(deltaStart, deltaEnd) {
  const sel = state.selection;
  if (!sel) return;
  const wordCount = UNIT_TOKENS[sel.unitIndex].filter((t) => t.isWord).length;
  const nextStart = Math.max(0, sel.manualStartWord + deltaStart);
  const nextEnd = Math.min(wordCount - 1, sel.manualEndWord + deltaEnd);
  if (nextStart === sel.manualStartWord && nextEnd === sel.manualEndWord) return;

  sel.mode = "word";
  sel.chainedStack = [];
  sel.manualStartWord = nextStart;
  sel.manualEndWord = nextEnd;
  sel.manualPending = true;

  clearTimeout(state.debounceTimer);
  renderReader();
  requestAnimationFrame(updateCorefOverlayAndArrows);

  state.debounceTimer = setTimeout(() => {
    if (!state.selection) return;
    state.selection.manualPending = false;
    const spanText = getWordSpanText(state.selection.unitIndex, state.selection.manualStartWord, state.selection.manualEndWord);
    state.selection.manualTranslation = `「${spanText}」在當句中的繁中語境釋義`;
    renderReader();
    requestAnimationFrame(updateCorefOverlayAndArrows);
  }, 500);
}

function getWordSpanText(unitIndex, startWord, endWord) {
  const toks = UNIT_TOKENS[unitIndex];
  let collecting = false;
  let out = "";
  for (const t of toks) {
    if (t.isWord && t.wordIndex === startWord) collecting = true;
    if (collecting) out += t.text;
    if (t.isWord && t.wordIndex === endWord) break;
  }
  return out.trim();
}

/* ================= COREFERENCE VIEWPORT + LIVE DUAL-DIRECTION EDGE ARROWS ================= */
function handleCorefInitialViewport(unitIndex, wordIndex, coref) {
  const scrollEl = document.getElementById("readerScroll");
  const focusCardEl = document.querySelector(`.focus-unit[data-unit-card="${unitIndex}"]`);
  const targetCardEl = document.querySelector(`.focus-unit[data-unit-card="${coref.targetUnitIndex}"]`);
  const targetEl = document.querySelector(`.tok[data-unit="${coref.targetUnitIndex}"][data-word="${coref.targetWordPositions[0]}"]`);
  if (!scrollEl || !focusCardEl || !targetCardEl || !targetEl) {
    updateCorefOverlayAndArrows();
    return;
  }

  const scrollRect = scrollEl.getBoundingClientRect();
  const focusCardRect = focusCardEl.getBoundingClientRect();
  const targetCardRect = targetCardEl.getBoundingClientRect();
  const targetRect = targetEl.getBoundingClientRect();

  const focusTopY = focusCardRect.top - scrollRect.top + scrollEl.scrollTop;
  const focusBottomY = focusCardRect.bottom - scrollRect.top + scrollEl.scrollTop;
  const targetTopY = targetCardRect.top - scrollRect.top + scrollEl.scrollTop;
  const targetBottomY = targetCardRect.bottom - scrollRect.top + scrollEl.scrollTop;

  const blockTopY = Math.min(focusTopY, targetTopY);
  const blockBottomY = Math.max(focusBottomY, targetBottomY);
  const totalBlockHeight = blockBottomY - blockTopY;
  const margin = 28;

  const blockAlreadyInView =
    Math.min(focusCardRect.top, targetRect.top) >= scrollRect.top + margin &&
    Math.max(focusCardRect.bottom, targetRect.bottom) <= scrollRect.bottom - margin;

  if (!blockAlreadyInView && totalBlockHeight <= scrollRect.height - margin * 2) {
    const blockMidY = (blockTopY + blockBottomY) / 2;
    scrollEl.scrollTo({ top: Math.max(0, blockMidY - scrollRect.height / 2), behavior: "smooth" });
  }
  updateCorefOverlayAndArrows();
}

function scrollToCorefEndpoint(kind) {
  const scrollEl = document.getElementById("readerScroll");
  const sel = state.selection;
  if (!scrollEl || !sel || !sel.coref) return;

  if (kind === "target") {
    const targetUnitEl = document.querySelector(`.focus-unit[data-unit-card="${sel.coref.targetUnitIndex}"]`);
    const targetSpanEl = targetUnitEl?.querySelector(".hl-span.is-coref-antecedent, .coref-clause-wrap")
      || document.querySelector(`.tok[data-unit="${sel.coref.targetUnitIndex}"][data-word="${sel.coref.targetWordPositions[0]}"]`);
    if (targetSpanEl) {
      const scrollRect = scrollEl.getBoundingClientRect();
      const rect = targetSpanEl.getBoundingClientRect();
      const y = rect.top - scrollRect.top + scrollEl.scrollTop;
      scrollEl.scrollTo({ top: Math.max(0, y - scrollRect.height * 0.30), behavior: "smooth" });
      targetSpanEl.classList.add("is-flash-pulse");
      setTimeout(() => targetSpanEl.classList.remove("is-flash-pulse"), 900);
    }
  } else {
    const focusCardEl = document.querySelector(`.focus-unit[data-unit-card="${sel.unitIndex}"]`);
    if (focusCardEl) {
      const scrollRect = scrollEl.getBoundingClientRect();
      const rect = focusCardEl.getBoundingClientRect();
      const y = rect.top - scrollRect.top + scrollEl.scrollTop;
      scrollEl.scrollTo({ top: Math.max(0, y - scrollRect.height * 0.28), behavior: "smooth" });
    }
  }
}

function buildRoundedPolylinePath(points, radius = 8) {
  if (points.length < 2) return "";
  let d = `M ${points[0][0].toFixed(1)} ${points[0][1].toFixed(1)}`;
  for (let i = 1; i < points.length - 1; i++) {
    const [x0, y0] = points[i - 1];
    const [x1, y1] = points[i];
    const [x2, y2] = points[i + 1];
    const dx1 = x1 - x0, dy1 = y1 - y0;
    const dx2 = x2 - x1, dy2 = y2 - y1;
    const len1 = Math.hypot(dx1, dy1), len2 = Math.hypot(dx2, dy2);
    if (len1 < 0.5 || len2 < 0.5) continue;
    const r = Math.min(radius, len1 / 2, len2 / 2);
    const bx = x1 - (dx1 / len1) * r, by = y1 - (dy1 / len1) * r;
    const ax = x1 + (dx2 / len2) * r, ay = y1 + (dy2 / len2) * r;
    d += ` L ${bx.toFixed(1)} ${by.toFixed(1)} Q ${x1.toFixed(1)} ${y1.toFixed(1)} ${ax.toFixed(1)} ${ay.toFixed(1)}`;
  }
  const last = points[points.length - 1];
  d += ` L ${last[0].toFixed(1)} ${last[1].toFixed(1)}`;
  return d;
}

function appendSvgPath(svg, d, stroke, width, dash, markerEnd = "") {
  const path = document.createElementNS("http://www.w3.org/2000/svg", "path");
  path.setAttribute("d", d);
  path.setAttribute("fill", "none");
  path.setAttribute("stroke", stroke);
  path.setAttribute("stroke-width", String(width));
  path.setAttribute("stroke-linecap", "round");
  path.setAttribute("stroke-linejoin", "round");
  if (dash) path.setAttribute("stroke-dasharray", dash);
  if (markerEnd) path.setAttribute("marker-end", markerEnd);
  svg.appendChild(path);
}

function setEdgeArrowButton(pos, actionObj, leftX) {
  const btn = document.getElementById(pos === "top" ? "edgeArrowTop" : "edgeArrowBottom");
  state.edgeActions[pos] = actionObj;
  if (!btn) return;
  if (!actionObj) {
    btn.classList.add("hidden");
    return;
  }
  // Right edge of button = leftX + 14px so the 28px circle center aligns exactly with leftX
  btn.style.left = `${(leftX + 14).toFixed(1)}px`;
  btn.title = actionObj.label;
  btn.setAttribute("aria-label", actionObj.label);

  const labelEl = btn.querySelector(".edge-arrow-label");
  if (labelEl) {
    const availW = leftX - 34;
    if (actionObj.wordText && availW >= 52) {
      labelEl.textContent = actionObj.wordText;
      labelEl.style.maxWidth = `${Math.min(220, Math.floor(availW))}px`;
      labelEl.classList.remove("hidden");
    } else {
      labelEl.textContent = "";
      labelEl.classList.add("hidden");
    }
  }
  btn.classList.remove("hidden");
}

function updateCorefOverlayAndArrows() {
  const svg = document.getElementById("readerSvgOverlay");
  const stage = document.getElementById("readerStage");
  const colEl = document.getElementById("readerColumn");
  if (!svg || !stage || !colEl) return;
  svg.innerHTML = "";

  const stageRect = stage.getBoundingClientRect();
  const colRect = colEl.getBoundingClientRect();
  const leftGutterX = Math.max(22, colRect.left - stageRect.left + 32);

  setEdgeArrowButton("top", null, leftGutterX);
  setEdgeArrowButton("bottom", null, leftGutterX);

  const sel = state.selection;
  if (!sel || state.activeView !== "reader") return;

  svg.setAttribute("viewBox", `0 0 ${stageRect.width} ${stageRect.height}`);
  const corefColor = getComputedStyle(document.documentElement).getPropertyValue("--coref-line").trim();
  const phraseColor = getComputedStyle(document.documentElement).getPropertyValue("--phrase-line").trim();

  const defs = document.createElementNS("http://www.w3.org/2000/svg", "defs");
  defs.innerHTML = `
    <marker id="corefArrow" viewBox="0 0 8 8" refX="6.5" refY="4" markerWidth="6" markerHeight="6" orient="auto-start-reverse">
      <path d="M 1 1.5 L 7 4 L 1 6.5 z" fill="${corefColor}" />
    </marker>
  `;
  svg.appendChild(defs);

  // 1. Discontinuous Phrase Connector (Same-line U-bracket / Wrapped inter-line gap, no arrow)
  if (sel.mode === "phrase" && sel.phrase && sel.phrase.isDiscontinuous) {
    const spans = Array.from(document.querySelectorAll(`.focus-unit[data-unit-card="${sel.unitIndex}"] .hl-span.is-phrase-part`));
    if (spans.length >= 2) {
      const lRect = spans[0].getBoundingClientRect();
      const rRect = spans[1].getBoundingClientRect();
      const lx = (lRect.left + lRect.right) / 2 - stageRect.left;
      const lyBottom = lRect.bottom - stageRect.top;
      const rx = (rRect.left + rRect.right) / 2 - stageRect.left;
      const ryTop = rRect.top - stageRect.top;
      const ryBottom = rRect.bottom - stageRect.top;

      if (lyBottom >= 0 && ryTop <= stageRect.height) {
        let d = "";
        if (Math.abs(lyBottom - ryBottom) < 14) {
          const underY = Math.max(lyBottom, ryBottom) + 6;
          d = buildRoundedPolylinePath([[lx, lyBottom + 1], [lx, underY], [rx, underY], [rx, ryBottom + 1]], 5);
        } else {
          const midGapY = (lyBottom + ryTop) / 2;
          d = buildRoundedPolylinePath([[lx, lyBottom + 1], [lx, midGapY], [rx, midGapY], [rx, ryTop - 1]], 6);
        }
        appendSvgPath(svg, d, phraseColor, 1.7, "");
      }
    }
    return;
  }

  // 2. Coreference Live Geometry (Same-line / Adjacent-line shortest path / Cross-sentence / Live Dual-Direction Edge Circular Arrows)
  if (sel.mode === "coref" && sel.coref) {
    const coref = sel.coref;
    const pronEl = document.querySelector(`.tok[data-unit="${sel.unitIndex}"][data-word="${sel.clickedWordIndex}"]`);
    const targetUnitEl = document.querySelector(`.focus-unit[data-unit-card="${coref.targetUnitIndex}"]`);
    const targetSpanEl = targetUnitEl?.querySelector(".hl-span.is-coref-antecedent, .coref-clause-wrap");
    const targetStartEl = document.querySelector(`.tok[data-unit="${coref.targetUnitIndex}"][data-word="${coref.targetWordPositions[0]}"]`);
    const targetEndEl = document.querySelector(`.tok[data-unit="${coref.targetUnitIndex}"][data-word="${coref.targetWordPositions[coref.targetWordPositions.length - 1]}"]`) || targetStartEl;
    if (!pronEl || !targetStartEl) return;

    const pRect = pronEl.getBoundingClientRect();
    const spanLineRects = targetSpanEl ? Array.from(targetSpanEl.getClientRects()).filter((r) => r.width > 1 && r.height > 1) : [];
    const firstLineRect = spanLineRects[0] || targetStartEl.getBoundingClientRect();
    const spanRect = targetSpanEl ? targetSpanEl.getBoundingClientRect() : firstLineRect;
    const isSingleLineSpan = spanLineRects.length <= 1 && Math.abs(firstLineRect.top - targetEndEl.getBoundingClientRect().top) < 14;

    const px = (pRect.left + pRect.right) / 2 - stageRect.left;
    const pyTop = pRect.top - stageRect.top;
    const pyBottom = pRect.bottom - stageRect.top;

    const firstLineLeft = firstLineRect.left - stageRect.left;
    const firstLineRight = firstLineRect.right - stageRect.left;
    const tx = isSingleLineSpan
      ? (spanRect.left + spanRect.right) / 2 - stageRect.left
      : (firstLineLeft + Math.min(firstLineRight, firstLineLeft + 120)) / 2;
    const tyTop = firstLineRect.top - stageRect.top;
    const tyBottom = firstLineRect.bottom - stageRect.top;

    const pad = 10;
    const pronAbove = pyBottom < pad;
    const pronBelow = pyTop > stageRect.height - pad;
    const pronVisible = !pronAbove && !pronBelow;

    const targetAbove = tyBottom < pad;
    const targetBelow = tyTop > stageRect.height - pad;
    const targetVisible = !targetAbove && !targetBelow;

    const topEdgeY = 38;
    const bottomEdgeY = stageRect.height - 40;

    // Both visible -> solid rounded orthogonal connector, no edge arrows
    if (pronVisible && targetVisible) {
      const sameUnit = coref.targetUnitIndex === sel.unitIndex;
      const isSameLine = sameUnit && Math.abs(pyTop - tyTop) < 14;
      const gapAbove = pyTop - tyBottom;
      const gapBelow = tyTop - pyBottom;
      const isAdjacentAbove = sameUnit && gapAbove >= 0 && gapAbove < 28;
      const isAdjacentBelow = sameUnit && gapBelow >= 0 && gapBelow < 28;

      if (isSameLine) {
        const topY = Math.min(pyTop, tyTop) - 10;
        const d = buildRoundedPolylinePath([[px, pyTop - 1], [px, topY], [tx, topY], [tx, tyTop - 3]], 6);
        appendSvgPath(svg, d, corefColor, 1.75, "", "url(#corefArrow)");
      } else if (isAdjacentAbove) {
        // Shortest direct path through the shared inter-line gap; omit arrowhead when vertical gap is tight
        const midGapY = (tyBottom + pyTop) / 2;
        const inset = Math.min(18, Math.max(6, (firstLineRight - firstLineLeft) / 4));
        const nearTx = Math.min(Math.max(px, firstLineLeft + inset), firstLineRight - inset);
        const showArrow = gapAbove >= 16;
        const endY = showArrow ? tyBottom + 3 : tyBottom + 0.5;
        const pts = Math.abs(px - nearTx) < 4
          ? [[px, pyTop - 0.5], [px, endY]]
          : [[px, pyTop - 0.5], [px, midGapY], [nearTx, midGapY], [nearTx, endY]];
        const d = buildRoundedPolylinePath(pts, 4.5);
        appendSvgPath(svg, d, corefColor, 1.75, "", showArrow ? "url(#corefArrow)" : "");
      } else if (isAdjacentBelow) {
        const midGapY = (pyBottom + tyTop) / 2;
        const inset = Math.min(18, Math.max(6, (firstLineRight - firstLineLeft) / 4));
        const nearTx = Math.min(Math.max(px, firstLineLeft + inset), firstLineRight - inset);
        const showArrow = gapBelow >= 16;
        const endY = showArrow ? tyTop - 3 : tyTop - 0.5;
        const pts = Math.abs(px - nearTx) < 4
          ? [[px, pyBottom + 0.5], [px, endY]]
          : [[px, pyBottom + 0.5], [px, midGapY], [nearTx, midGapY], [nearTx, endY]];
        const d = buildRoundedPolylinePath(pts, 4.5);
        appendSvgPath(svg, d, corefColor, 1.75, "", showArrow ? "url(#corefArrow)" : "");
      } else {
        const pGapY = pyTop - 9;
        const tGapY = tyTop - 9;
        const d = buildRoundedPolylinePath([
          [px, pyTop - 1], [px, pGapY], [leftGutterX, pGapY], [leftGutterX, tGapY], [tx, tGapY], [tx, tyTop - 3]
        ], 8);
        appendSvgPath(svg, d, corefColor, 1.75, "", "url(#corefArrow)");
      }
      return;
    }

    const addFadeGradient = (id, y1, y2) => {
      const grad = document.createElementNS("http://www.w3.org/2000/svg", "linearGradient");
      grad.setAttribute("id", id);
      grad.setAttribute("gradientUnits", "userSpaceOnUse");
      grad.setAttribute("x1", "0");
      grad.setAttribute("y1", String(y1));
      grad.setAttribute("x2", "0");
      grad.setAttribute("y2", String(y2));
      grad.innerHTML = `
        <stop offset="0%" stop-color="${corefColor}" stop-opacity="0.92" />
        <stop offset="72%" stop-color="${corefColor}" stop-opacity="0.72" />
        <stop offset="100%" stop-color="${corefColor}" stop-opacity="0.22" />
      `;
      defs.appendChild(grad);
    };

    const targetAction = {
      kind: "target",
      wordText: coref.targetText,
      label: `跳至指代對象：「${coref.targetText}」`
    };
    const originAction = {
      kind: "origin",
      wordText: coref.pronounWord,
      label: `返回原句（${coref.pronounWord}）`
    };

    // Pronoun visible, Target off-screen -> dashed line to edge + circular arrow toward target
    if (pronVisible && !targetVisible) {
      const pGapY = pyTop - 9;
      const goUp = targetAbove;
      const endY = goUp ? topEdgeY : bottomEdgeY;
      addFadeGradient("fadeTarget", pGapY, endY);
      const d = buildRoundedPolylinePath([[px, pyTop - 1], [px, pGapY], [leftGutterX, pGapY], [leftGutterX, endY]], 8);
      appendSvgPath(svg, d, "url(#fadeTarget)", 1.75, "5 4");
      setEdgeArrowButton(goUp ? "top" : "bottom", targetAction, leftGutterX);
      return;
    }

    // Target visible, Pronoun off-screen -> dashed line from target to opposite edge + circular return arrow
    if (!pronVisible && targetVisible) {
      const tGapY = tyTop - 9;
      const returnUp = pronAbove;
      const endY = returnUp ? topEdgeY : bottomEdgeY;
      addFadeGradient("fadeOrigin", tGapY, endY);
      const d = buildRoundedPolylinePath([[tx, tyTop - 1], [tx, tGapY], [leftGutterX, tGapY], [leftGutterX, endY]], 8);
      appendSvgPath(svg, d, "url(#fadeOrigin)", 1.75, "5 4");
      setEdgeArrowButton(returnUp ? "top" : "bottom", originAction, leftGutterX);
      return;
    }

    // Both off-screen (user scrolling between them) -> continuous dashed rail + circular arrows on both ends
    if (targetAbove && pronBelow) {
      appendSvgPath(svg, `M ${leftGutterX.toFixed(1)} ${topEdgeY} L ${leftGutterX.toFixed(1)} ${bottomEdgeY}`, corefColor, 1.6, "5 4");
      setEdgeArrowButton("top", targetAction, leftGutterX);
      setEdgeArrowButton("bottom", originAction, leftGutterX);
    } else if (pronAbove && targetBelow) {
      appendSvgPath(svg, `M ${leftGutterX.toFixed(1)} ${topEdgeY} L ${leftGutterX.toFixed(1)} ${bottomEdgeY}`, corefColor, 1.6, "5 4");
      setEdgeArrowButton("top", originAction, leftGutterX);
      setEdgeArrowButton("bottom", targetAction, leftGutterX);
    } else if (targetAbove && pronAbove) {
      setEdgeArrowButton("top", originAction, leftGutterX);
    } else if (targetBelow && pronBelow) {
      setEdgeArrowButton("bottom", originAction, leftGutterX);
    }
  }
}

/* ================= RENDER ARTICLE LIBRARY ================= */
function renderArticleLibrary() {
  const listEl = document.getElementById("articleList");
  const pct = Math.max(6, Math.round(((state.focusedUnitIndex + 1) / ARTICLE_UNITS.length) * 100));
  listEl.innerHTML = ARTICLES.map((art) => `
    <div class="article-row" data-open-article="${art.id}">
      <div>
        <h2 class="article-row-title">${escapeHtml(art.title)}</h2>
        <p class="article-row-preview">${escapeHtml(art.preview)}</p>
        <div class="article-row-meta tabular">
          <span>${art.date}</span>
          <span>共 ${art.units.length - 1} 句</span>
          <span class="reader-progress-wrap">
            <span class="reader-progress-track"><span class="reader-progress-fill" style="width: ${pct}%;"></span></span>
            <span>${pct}%</span>
          </span>
        </div>
      </div>
    </div>
  `).join("");

  listEl.querySelectorAll("[data-open-article]").forEach((row) => {
    row.addEventListener("click", () => switchView("reader"));
  });
}

/* ================= RENDER READER ================= */
function renderReader() {
  const col = document.getElementById("readerColumn");
  const sel = state.selection;
  const pct = Math.max(6, Math.round(((state.focusedUnitIndex + 1) / ARTICLE_UNITS.length) * 100));
  document.getElementById("readerProgressFill").style.width = `${pct}%`;
  document.getElementById("readerProgressPct").textContent = `${pct}%`;

  const isCorefActive = Boolean(sel && sel.mode === "coref" && sel.coref);

  col.innerHTML = ARTICLE_UNITS.map((unit) => {
    const isFocused = unit.index === state.focusedUnitIndex;
    const tokens = UNIT_TOKENS[unit.index];
    const hasCorefTarget = isCorefActive && sel.coref.targetUnitIndex === unit.index;
    const isPhraseActiveUnit = Boolean(sel && sel.mode === "phrase" && sel.unitIndex === unit.index && sel.phrase);

    const activePhraseParts = new Set(isPhraseActiveUnit ? sel.phrase.wordPositions : []);
    const activePhraseBridge = new Set(isPhraseActiveUnit && sel.phrase.bridgePositions ? sel.phrase.bridgePositions : []);
    const corefTargets = new Set(hasCorefTarget ? sel.coref.targetWordPositions : []);
    const isClauseTarget = hasCorefTarget && sel.coref.kind === "clause";

    const getWordSpanClass = (wIdx) => {
      if (hasCorefTarget && !isClauseTarget && corefTargets.has(wIdx)) return "is-coref-antecedent";
      if (sel && sel.unitIndex === unit.index) {
        if (sel.mode === "phrase" && activePhraseParts.has(wIdx)) return "is-phrase-part";
        if (sel.mode === "word" && sel.manualStartWord !== sel.manualEndWord && wIdx >= sel.manualStartWord && wIdx <= sel.manualEndWord) return "is-manual-span";
        if (sel.mode === "proper" && sel.proper && sel.proper.wordPositions.includes(wIdx)) return "is-proper-selected";
      }
      return null;
    };

    let sentenceHtml = "";
    let inClauseWrap = false;
    let openSpanClass = null;

    for (let i = 0; i < tokens.length; i++) {
      const t = tokens[i];
      if (isClauseTarget && t.isWord && t.wordIndex === sel.coref.targetWordPositions[0] && !inClauseWrap) {
        sentenceHtml += `<span class="coref-clause-wrap">`;
        inClauseWrap = true;
      }

      if (t.isWord) {
        const spanClass = getWordSpanClass(t.wordIndex);
        if (spanClass !== openSpanClass) {
          if (openSpanClass) sentenceHtml += `</span>`;
          if (spanClass) sentenceHtml += `<span class="hl-span ${spanClass}">`;
          openSpanClass = spanClass;
        }

        const classes = ["tok"];
        if (findProperNounAt(unit.index, t.wordIndex)) {
          classes.push("hl-proper");
        } else {
          const vocabCat = findWordVocabCategory(t.norm);
          if (vocabCat === "unknown") classes.push("hl-unknown");
          else if (vocabCat === "learning") classes.push("hl-learning");
          else if (vocabCat === "mastered") classes.push("hl-mastered");
          else if (vocabCat === "pos") classes.push("hl-pos");
          else if (vocabCat === "related") classes.push("hl-related");
        }

        if (sel && sel.unitIndex === unit.index) {
          if (sel.mode === "phrase" && activePhraseBridge.has(t.wordIndex)) classes.push("is-phrase-bridge");
          else if (sel.mode === "coref" && sel.clickedWordIndex === t.wordIndex) classes.push("is-coref-pronoun");
          else if (sel.mode === "word" && sel.manualStartWord === sel.manualEndWord && t.wordIndex === sel.manualStartWord) classes.push("is-selected");
        }
        sentenceHtml += `<span class="${classes.join(" ")}" data-unit="${unit.index}" data-word="${t.wordIndex}">${escapeHtml(t.text)}</span>`;
      } else {
        const nextWordTok = tokens.slice(i + 1).find((tk) => tk.isWord);
        const nextSpanClass = nextWordTok ? getWordSpanClass(nextWordTok.wordIndex) : null;
        if (openSpanClass && nextSpanClass !== openSpanClass) {
          sentenceHtml += `</span>`;
          openSpanClass = null;
        }
        const prevWord = tokens[i - 1]?.wordIndex;
        const nextWord = tokens[i + 1]?.wordIndex;
        const isBridgePunct =
          isPhraseActiveUnit &&
          (activePhraseBridge.has(prevWord) || activePhraseBridge.has(nextWord)) &&
          !(activePhraseParts.has(prevWord) && activePhraseParts.has(nextWord));
        sentenceHtml += isBridgePunct
          ? `<span class="punct is-phrase-bridge">${escapeHtml(t.text)}</span>`
          : escapeHtml(t.text);
      }

      if (inClauseWrap && t.isWord && t.wordIndex === sel.coref.targetWordPositions[sel.coref.targetWordPositions.length - 1]) {
        if (openSpanClass) { sentenceHtml += `</span>`; openSpanClass = null; }
        sentenceHtml += `</span>`;
        inClauseWrap = false;
      }
    }
    if (openSpanClass) sentenceHtml += `</span>`;

    const isTransOpen = state.expandedTranslations.has(unit.index);
    const actionsHtml = isFocused ? `
      <div class="unit-actions">
        <button class="unit-action-btn ${isTransOpen ? "is-active" : ""}" data-unit-translate="${unit.index}" title="翻譯此句 (T)">
          <svg width="13" height="13" viewBox="0 0 16 16" fill="none"><path d="M3 2.5h9a1 1 0 0 1 1 1v9a1 1 0 0 1-1 1H3.5a1.5 1.5 0 0 1-1.5-1.5v-8A1.5 1.5 0 0 1 3 2.5Z" stroke="currentColor" stroke-width="1.25"/><path d="M5.5 6h5M8 4.8v1.2M6 9.5c1.1-.8 2.9-.8 4 0" stroke="currentColor" stroke-width="1.2" stroke-linecap="round"/></svg>
          <span>翻譯</span>
        </button>
        <button class="unit-action-btn" data-unit-speak="${unit.index}" title="朗讀此句 (R)">
          <svg width="13" height="13" viewBox="0 0 16 16" fill="none"><path d="M2.5 6.2h2.6l3.4-2.7v9L5.1 9.8H2.5V6.2Z" stroke="currentColor" stroke-width="1.25" stroke-linejoin="round"/><path d="M10.8 5.4a3.6 3.6 0 0 1 0 5.2M12.7 3.8a6 6 0 0 1 0 8.4" stroke="currentColor" stroke-width="1.2" stroke-linecap="round"/></svg>
          <span>朗讀</span>
        </button>
      </div>
    ` : "";

    const translationHtml = isTransOpen ? `
      <div class="unit-translation-block">
        <div class="unit-translation-text">${escapeHtml(unit.zh)}</div>
        ${isFocused ? `
          <div class="unit-translation-meta">
            <span>gemini-2.5-flash</span>
            <button class="text-action-link" data-retranslate-unit="${unit.index}">換個模型重翻</button>
          </div>
        ` : ""}
      </div>
    ` : "";

    const trayHtml = isFocused && sel && sel.unitIndex === unit.index ? renderLookupTray(sel) : "";

    return `
      <div class="focus-unit ${unit.isTitle ? "is-title" : ""} ${unit.hasGap ? "has-gap" : ""} ${isFocused ? "is-focused" : ""} ${hasCorefTarget ? "has-coref-target" : ""}" data-unit-card="${unit.index}">
        <div class="unit-main-row">
          <div class="unit-sentence">${sentenceHtml}</div>
          ${actionsHtml}
        </div>
        ${translationHtml}
        ${trayHtml}
      </div>
    `;
  }).join("");

  bindReaderEvents();
}

function renderSpeakButton(text) {
  return `<button class="lookup-speak-btn" data-speak-headword="${escapeHtml(text)}" title="朗讀發音" aria-label="朗讀發音">
    <svg width="14" height="14" viewBox="0 0 16 16" fill="none"><path d="M2.5 6.2h2.6l3.4-2.7v9L5.1 9.8H2.5V6.2Z" stroke="currentColor" stroke-width="1.25" stroke-linejoin="round"/><path d="M10.8 5.4a3.6 3.6 0 0 1 0 5.2M12.7 3.8a6 6 0 0 1 0 8.4" stroke="currentColor" stroke-width="1.2" stroke-linecap="round"/></svg>
  </button>`;
}

function renderTrayFamControl(entry) {
  return `
    <div class="fam-seg" role="radiogroup" aria-label="熟悉度">
      <button class="fam-seg-btn tone-unknown ${entry.category === "unknown" ? "is-active" : ""}" data-tray-fam="unknown" data-entry-id="${entry.id}">不會</button>
      <button class="fam-seg-btn tone-learning ${entry.category === "learning" ? "is-active" : ""}" data-tray-fam="learning" data-entry-id="${entry.id}">不熟</button>
      <button class="fam-seg-btn tone-mastered ${entry.category === "mastered" ? "is-active" : ""}" data-tray-fam="mastered" data-entry-id="${entry.id}">已掌握</button>
    </div>
  `;
}

function renderMoreMenu(savedEntry, isProper) {
  return `
    <div class="more-menu-wrap">
      <button class="more-menu-btn" id="trayMoreBtn" title="更多操作" aria-label="更多操作">⋯</button>
      ${state.moreMenuOpen ? `
        <div class="more-menu-popover">
          <button class="more-menu-item" data-more-action="proper">${isProper ? "取消專有名詞" : "標為專有名詞"}</button>
          <button class="more-menu-item" data-more-action="ignore">標為已忽略</button>
          ${savedEntry ? `<button class="more-menu-item is-danger" data-more-action="remove">移出單字庫</button>` : ""}
        </div>
      ` : ""}
    </div>
  `;
}

function renderLookupTray(sel) {
  const clickedTok = UNIT_TOKENS[sel.unitIndex].find((t) => t.wordIndex === sel.clickedWordIndex);
  const clickedWordText = clickedTok ? clickedTok.text : "";
  const wordCount = UNIT_TOKENS[sel.unitIndex].filter((t) => t.isWord).length;

  if (sel.chainedStack.length > 0) {
    const current = sel.chainedStack[sel.chainedStack.length - 1];
    const dict = WORD_DICT[current.toLowerCase()] || { lemma: current, ipa: "", pos: "詞", zh: "詞典釋義", en: "", inflections: [], related: {}, examples: [] };
    return `
      <div class="lookup-tray">
        <div class="lookup-top-bar">
          <div class="breadcrumb-bar">
            <button class="breadcrumb-back" id="trayBreadcrumbBack">‹ 返回</button>
            <span class="breadcrumb-item">${escapeHtml(clickedWordText)}</span>
            ${sel.chainedStack.map((item, idx) => `<span>›</span><span class="breadcrumb-item ${idx === sel.chainedStack.length - 1 ? "is-current" : ""}">${escapeHtml(item)}</span>`).join("")}
          </div>
          <span class="lookup-ipa tabular">${sel.chainedStack.length + 1}/5</span>
        </div>
        <div class="lookup-header">
          <div class="lookup-headword-row">
            <span class="lookup-headword">${escapeHtml(dict.lemma)}</span>
            ${dict.ipa ? `<span class="lookup-ipa">${escapeHtml(dict.ipa)}</span>` : ""}
            ${renderSpeakButton(dict.lemma)}
          </div>
          <div class="lookup-actions-right">
            <button class="close-icon-btn" id="closeTrayBtn" aria-label="關閉">✕</button>
          </div>
        </div>
        <div class="lookup-body-grid">
          <div class="def-list">
            <div class="def-row"><span class="def-pos">${dict.pos}</span><span>${escapeHtml(dict.zh)}</span></div>
            ${state.showEnglishDefinitions && dict.en ? `<div class="def-en">${escapeHtml(dict.en)}</div>` : ""}
          </div>
        </div>
      </div>
    `;
  }

  if (sel.mode === "proper" && sel.proper) {
    return `
      <div class="lookup-tray">
        <div class="lookup-header">
          <div class="lookup-headword-row">
            <span class="lookup-headword">${escapeHtml(sel.proper.displayForm)}</span>
            ${renderSpeakButton(sel.proper.displayForm)}
          </div>
          <div class="lookup-actions-right">
            <span class="proper-badge-pill"><span class="proper-badge-dot"></span>專有名詞</span>
            ${renderMoreMenu(null, true)}
            <button class="close-icon-btn" id="closeTrayBtn" aria-label="關閉">✕</button>
          </div>
        </div>
        <div class="lookup-body-grid">
          <div>
            <div class="filter-block-label" style="margin-bottom: 6px;">釋義</div>
            <textarea class="proper-note-textarea" rows="2" aria-label="專有名詞釋義">${escapeHtml(sel.proper.note)}</textarea>
          </div>
        </div>
      </div>
    `;
  }

  if (sel.mode === "coref" && sel.coref) {
    return `
      <div class="lookup-tray">
        <div class="lookup-header">
          <div class="lookup-headword-row">
            <span class="lookup-headword">${escapeHtml(clickedWordText)}</span>
            ${renderSpeakButton(clickedWordText)}
          </div>
          <div class="lookup-actions-right">
            <button class="close-icon-btn" id="closeTrayBtn" aria-label="關閉">✕</button>
          </div>
        </div>
        <div class="lookup-body-grid">
          <div class="ai-context-card is-coref">
            <div class="ai-context-head">
              <span>指代釐清 · gemini-2.5-flash</span>
            </div>
            <div class="ai-context-sense">${escapeHtml(sel.coref.summaryZh)}</div>
            <button class="coref-quote-chip" id="trayJumpCorefBtn">
              <span>對應原文：「${escapeHtml(sel.coref.targetText)}」</span>
            </button>
          </div>
        </div>
      </div>
    `;
  }

  const showPhraseSwitch = Boolean(sel.phrase);
  const showExpandControls = sel.mode === "word";

  const topBarHtml = (showPhraseSwitch || showExpandControls) ? `
    <div class="lookup-top-bar">
      ${showPhraseSwitch ? `
        <div class="mode-capsule-switch" role="tablist">
          <button class="mode-capsule-btn ${sel.mode === "phrase" ? "is-active" : ""}" data-switch-mode="phrase">片語：${escapeHtml(sel.phrase.displayForm)}</button>
          <button class="mode-capsule-btn is-word ${sel.mode === "word" ? "is-active" : ""}" data-switch-mode="word">單字：${escapeHtml(clickedWordText)}</button>
        </div>
      ` : `<span></span>`}
      ${showExpandControls ? `
        <div class="expand-inline-group">
          <button class="expand-btn" id="expandLeftBtn" ${sel.manualStartWord <= 0 ? "disabled" : ""}>← 多包一字</button>
          <button class="expand-btn" id="expandRightBtn" ${sel.manualEndWord >= wordCount - 1 ? "disabled" : ""}>多包一字 →</button>
        </div>
      ` : ""}
    </div>
  ` : "";

  if (sel.mode === "phrase" && sel.phrase) {
    const savedEntry = VOCAB_ENTRIES.find((v) => v.lemma === sel.phrase.lemma);
    const isActiveSaved = savedEntry && ["unknown", "learning", "mastered"].includes(savedEntry.category);
    return `
      <div class="lookup-tray">
        ${topBarHtml}
        <div class="lookup-header">
          <div>
            <div class="lookup-headword-row">
              <span class="lookup-headword">${escapeHtml(sel.phrase.displayForm)}</span>
              ${sel.phrase.ipa ? `<span class="lookup-ipa">${escapeHtml(sel.phrase.ipa)}</span>` : ""}
              ${renderSpeakButton(sel.phrase.displayForm)}
            </div>
            ${isActiveSaved ? `
              <div class="lookup-meta-badges">
                ${(savedEntry.tags || []).map((t) => `<span class="tag-chip">#${escapeHtml(t)}</span>`).join("")}
                <button class="tag-add-btn" id="trayAddTagBtn">＋ 標籤</button>
              </div>
            ` : ""}
          </div>
          <div class="lookup-actions-right">
            ${isActiveSaved ? renderTrayFamControl(savedEntry) : `<button class="btn-accent" id="collectPhraseBtn">＋ 加入單字庫</button>`}
            ${renderMoreMenu(savedEntry, false)}
            <button class="close-icon-btn" id="closeTrayBtn" aria-label="關閉">✕</button>
          </div>
        </div>

        <div class="lookup-body-grid">
          <div>
            <div class="ai-context-card">
              <div class="ai-context-head">
                <span>當句語境 · gemini-2.5-flash</span>
                <button class="text-action-link" id="retranslateBtn">換個模型重翻</button>
              </div>
              <div class="ai-context-sense">${escapeHtml(sel.phrase.senseZh)}</div>
            </div>
            <div class="def-list">
              ${sel.phrase.dictDefs.map((d) => `
                <div class="def-row"><span class="def-pos is-phrase">${d.pos}</span><span>${escapeHtml(d.zh)}</span></div>
                ${state.showEnglishDefinitions && d.en ? `<div class="def-en">${escapeHtml(d.en)}</div>` : ""}
              `).join("")}
            </div>
            <div class="lookup-example-item">
              <div class="lookup-example-en">${escapeHtml(ARTICLE_UNITS[sel.unitIndex].text)}</div>
              <div class="lookup-example-zh">${escapeHtml(ARTICLE_UNITS[sel.unitIndex].zh)}</div>
            </div>
          </div>
        </div>
      </div>
    `;
  }

  const spanText = getWordSpanText(sel.unitIndex, sel.manualStartWord, sel.manualEndWord);
  const isExpanded = sel.manualStartWord !== sel.manualEndWord;
  const dict = WORD_DICT[clickedTok.norm] || { lemma: clickedTok.norm, ipa: "", pos: "詞", zh: "（離線詞典釋義）", en: "", inflections: [], related: {}, examples: [] };
  const headword = isExpanded ? spanText : dict.lemma;
  const savedEntry = VOCAB_ENTRIES.find((v) => v.lemma.toLowerCase() === headword.toLowerCase());
  const isActiveSaved = savedEntry && ["unknown", "learning", "mastered"].includes(savedEntry.category);

  const hasRightCol = !isExpanded && ((dict.inflections && dict.inflections.length > 0) || (dict.related && Object.keys(dict.related).length > 0));

  return `
    <div class="lookup-tray">
      ${topBarHtml}
      <div class="lookup-header">
        <div>
          <div class="lookup-headword-row">
            <span class="lookup-headword">${escapeHtml(headword)}</span>
            ${!isExpanded && dict.ipa ? `<span class="lookup-ipa">${escapeHtml(dict.ipa)}</span>` : ""}
            ${renderSpeakButton(headword)}
          </div>
          <div class="lookup-meta-badges">
            ${!isExpanded && dict.inflectionFrom ? `<span class="meta-pill">來自 ${escapeHtml(clickedWordText)} · ${escapeHtml(dict.inflectionFrom)}</span>` : ""}
            ${isActiveSaved ? (savedEntry.tags || []).map((t) => `<span class="tag-chip">#${escapeHtml(t)}</span>`).join("") + `<button class="tag-add-btn" id="trayAddTagBtn">＋ 標籤</button>` : ""}
          </div>
        </div>
        <div class="lookup-actions-right">
          ${isActiveSaved ? renderTrayFamControl(savedEntry) : `<button class="btn-accent" id="collectManualBtn">＋ 加入單字庫</button>`}
          ${renderMoreMenu(savedEntry, false)}
          <button class="close-icon-btn" id="closeTrayBtn" aria-label="關閉">✕</button>
        </div>
      </div>

      <div class="lookup-body-grid ${hasRightCol ? "has-dual" : ""}">
        <div>
          <div class="ai-context-card">
            <div class="ai-context-head">
              <span>當句語境 · gemini-2.5-flash</span>
              <button class="text-action-link" id="retranslateBtn">換個模型重翻</button>
            </div>
            <div class="ai-context-sense">
              ${isExpanded ? (sel.manualPending ? "翻譯中…" : escapeHtml(sel.manualTranslation)) : escapeHtml(dict.zh)}
            </div>
          </div>
          ${!isExpanded ? `
            <div class="def-list">
              <div class="def-row"><span class="def-pos">${dict.pos}</span><span>${escapeHtml(dict.zh)}</span></div>
              ${state.showEnglishDefinitions && dict.en ? `<div class="def-en">${escapeHtml(dict.en)}</div>` : ""}
            </div>
            ${(dict.examples || []).map((ex) => `
              <div class="lookup-example-item">
                <div class="lookup-example-en">${escapeHtml(ex.en)}</div>
                <div class="lookup-example-zh">${escapeHtml(ex.zh)}</div>
              </div>
            `).join("")}
          ` : ""}
        </div>

        ${hasRightCol ? `
          <div class="lookup-right-col">
            ${dict.inflections && dict.inflections.length ? `
              <details class="disclosure-group" open>
                <summary>詞形變化 <span class="disclosure-count tabular">(${dict.inflections.length})</span></summary>
                <div class="chip-wrap">
                  ${dict.inflections.map((inf) => `<span class="infl-chip"><span class="infl-label">${escapeHtml(inf.label)}</span><span class="infl-form">${escapeHtml(inf.form)}</span></span>`).join("")}
                </div>
              </details>
            ` : ""}
            ${dict.related && Object.keys(dict.related).length ? `
              <details class="disclosure-group" open>
                <summary>關聯字 <span class="disclosure-count tabular">(${Object.values(dict.related).flat().length})</span></summary>
                ${dict.related.posFamily ? `
                  <div class="related-group-title">其他詞性</div>
                  <div class="chip-wrap">
                    ${dict.related.posFamily.map((r) => `<button class="related-chip" data-chain-word="${escapeHtml(r.en)}"><span class="related-en">${escapeHtml(r.en)}</span><span class="related-zh">${escapeHtml(r.zh)}</span><span class="related-pos">${r.pos}</span></button>`).join("")}
                  </div>
                ` : ""}
                ${dict.related.synonyms ? `
                  <div class="related-group-title">語意相近</div>
                  <div class="chip-wrap">
                    ${dict.related.synonyms.map((r) => `<button class="related-chip" data-chain-word="${escapeHtml(r.en)}"><span class="related-en">${escapeHtml(r.en)}</span><span class="related-zh">${escapeHtml(r.zh)}</span><span class="related-pos">${r.pos}</span></button>`).join("")}
                  </div>
                ` : ""}
              </details>
            ` : ""}
          </div>
        ` : ""}
      </div>
    </div>
  `;
}

function bindReaderEvents() {
  document.querySelectorAll(".focus-unit").forEach((el) => {
    el.addEventListener("click", (e) => {
      if (e.target.closest(".tok") || e.target.closest(".lookup-tray") || e.target.closest(".unit-actions")) return;
      const idx = Number(el.dataset.unitCard);
      if (idx !== state.focusedUnitIndex) {
        state.focusedUnitIndex = idx;
        state.selection = null;
        state.moreMenuOpen = false;
        renderReader();
        requestAnimationFrame(updateCorefOverlayAndArrows);
      }
    });
  });

  document.querySelectorAll(".tok").forEach((el) => {
    el.addEventListener("click", (e) => {
      e.stopPropagation();
      selectWord(Number(el.dataset.unit), Number(el.dataset.word));
    });
  });

  document.querySelectorAll("[data-unit-translate]").forEach((btn) => {
    btn.addEventListener("click", (e) => {
      e.stopPropagation();
      const idx = Number(btn.dataset.unitTranslate);
      if (state.expandedTranslations.has(idx)) state.expandedTranslations.delete(idx);
      else state.expandedTranslations.add(idx);
      renderReader();
      requestAnimationFrame(updateCorefOverlayAndArrows);
    });
  });

  document.querySelectorAll("[data-unit-speak]").forEach((btn) => {
    btn.addEventListener("click", (e) => {
      e.stopPropagation();
      showToast("正在朗讀目前聚焦句");
    });
  });

  document.querySelectorAll("[data-retranslate-unit]").forEach((btn) => {
    btn.addEventListener("click", (e) => {
      e.stopPropagation();
      showToast("已切換備援模型重新翻譯");
    });
  });

  document.querySelectorAll("[data-speak-headword]").forEach((btn) => {
    btn.addEventListener("click", (e) => {
      e.stopPropagation();
      showToast(`正在朗讀：「${btn.dataset.speakHeadword}」`);
    });
  });

  document.querySelectorAll("[data-switch-mode]").forEach((btn) => {
    btn.addEventListener("click", () => switchSelectionMode(btn.dataset.switchMode));
  });

  document.getElementById("closeTrayBtn")?.addEventListener("click", () => {
    state.selection = null;
    state.moreMenuOpen = false;
    renderReader();
    requestAnimationFrame(updateCorefOverlayAndArrows);
  });

  document.getElementById("trayMoreBtn")?.addEventListener("click", (e) => {
    e.stopPropagation();
    state.moreMenuOpen = !state.moreMenuOpen;
    renderReader();
    requestAnimationFrame(updateCorefOverlayAndArrows);
  });

  document.querySelectorAll("[data-more-action]").forEach((btn) => {
    btn.addEventListener("click", () => {
      state.moreMenuOpen = false;
      showToast(`已執行：${btn.textContent}`);
      renderReader();
      requestAnimationFrame(updateCorefOverlayAndArrows);
    });
  });

  document.getElementById("expandLeftBtn")?.addEventListener("click", () => expandManualSelection(-1, 0));
  document.getElementById("expandRightBtn")?.addEventListener("click", () => expandManualSelection(0, 1));
  document.getElementById("retranslateBtn")?.addEventListener("click", () => showToast("已切換備援模型重新翻譯"));

  document.querySelectorAll("[data-chain-word]").forEach((btn) => {
    btn.addEventListener("click", () => {
      if (!state.selection) return;
      state.selection.chainedStack.push(btn.dataset.chainWord);
      renderReader();
      requestAnimationFrame(updateCorefOverlayAndArrows);
    });
  });

  document.getElementById("trayBreadcrumbBack")?.addEventListener("click", () => {
    if (!state.selection) return;
    state.selection.chainedStack.pop();
    renderReader();
    requestAnimationFrame(updateCorefOverlayAndArrows);
  });

  document.querySelectorAll("[data-tray-fam]").forEach((btn) => {
    btn.addEventListener("click", () => {
      const entry = VOCAB_ENTRIES.find((v) => v.id === btn.dataset.entryId);
      if (!entry) return;
      entry.category = btn.dataset.trayFam;
      renderVocab();
      renderReader();
      requestAnimationFrame(updateCorefOverlayAndArrows);
    });
  });

  document.getElementById("collectPhraseBtn")?.addEventListener("click", () => {
    const ph = state.selection?.phrase;
    if (!ph) return;
    VOCAB_ENTRIES.unshift({
      id: "v-" + Date.now(), lemma: ph.lemma, ipa: ph.ipa, form: "phrase",
      category: "unknown", pos: "片", origin: "article", articleId: "art-1", tags: [],
      zhBrief: ph.senseZh, enBrief: ph.dictDefs[0]?.en || "", dateBucket: "today",
      exampleEn: ARTICLE_UNITS[ph.unitIndex].text, exampleEnHighlights: [ph.displayForm],
      exampleZh: ARTICLE_UNITS[ph.unitIndex].zh, exampleZhTarget: ph.senseZh
    });
    renderVocab();
    renderReader();
    requestAnimationFrame(updateCorefOverlayAndArrows);
    showToast(`已將 ${ph.displayForm} 加入單字庫`);
  });

  document.getElementById("collectManualBtn")?.addEventListener("click", () => {
    const sel = state.selection;
    if (!sel) return;
    const spanText = getWordSpanText(sel.unitIndex, sel.manualStartWord, sel.manualEndWord);
    const isPhrase = sel.manualStartWord !== sel.manualEndWord;
    VOCAB_ENTRIES.unshift({
      id: "v-" + Date.now(), lemma: spanText, ipa: "", form: isPhrase ? "phrase" : "word",
      category: "unknown", pos: isPhrase ? "片" : "詞", origin: "article", articleId: "art-1", tags: [],
      zhBrief: sel.manualTranslation || "已收錄詞條", enBrief: "", dateBucket: "today",
      exampleEn: ARTICLE_UNITS[sel.unitIndex].text, exampleEnHighlights: [spanText],
      exampleZh: ARTICLE_UNITS[sel.unitIndex].zh, exampleZhTarget: spanText
    });
    renderVocab();
    renderReader();
    requestAnimationFrame(updateCorefOverlayAndArrows);
    showToast(`已將 ${spanText} 加入單字庫`);
  });

  document.getElementById("trayJumpCorefBtn")?.addEventListener("click", () => scrollToCorefEndpoint("target"));
}

/* ================= VOCAB LIBRARY ================= */
function getVocabSecondaryFiltered() {
  const v = state.vocab;
  return VOCAB_ENTRIES.filter((entry) => {
    if (v.formFilter !== "all" && entry.form !== v.formFilter) return false;
    if (v.dateFilter !== "all" && entry.dateBucket !== v.dateFilter) return false;
    if (v.originFilter !== "all" && entry.origin !== v.originFilter) return false;
    if (v.articleFilter === "none" && entry.articleId) return false;
    if (v.articleFilter !== "all" && v.articleFilter !== "none" && entry.articleId !== v.articleFilter) return false;
    if (v.tagFilter === "untagged" && entry.tags.length > 0) return false;
    if (v.tagFilter !== "all" && v.tagFilter !== "untagged" && !entry.tags.includes(v.tagFilter)) return false;
    if (v.search.trim()) {
      const q = v.search.trim().toLowerCase();
      if (!entry.lemma.toLowerCase().includes(q) && !entry.zhBrief.toLowerCase().includes(q)) return false;
    }
    return true;
  });
}

function renderVocab() {
  const v = state.vocab;
  const base = getVocabSecondaryFiltered();
  const counts = {
    all: base.filter((e) => ["unknown", "learning", "mastered"].includes(e.category)).length,
    unknown: base.filter((e) => e.category === "unknown").length,
    learning: base.filter((e) => e.category === "learning").length,
    mastered: base.filter((e) => e.category === "mastered").length,
    pos: base.filter((e) => e.category === "pos").length,
    related: base.filter((e) => e.category === "related").length,
    proper: base.filter((e) => e.category === "proper").length
  };

  document.getElementById("sidebarVocabCount").textContent = String(
    VOCAB_ENTRIES.filter((e) => ["unknown", "learning", "mastered"].includes(e.category)).length
  );

  const primEl = document.getElementById("vocabFamSeg");
  primEl.innerHTML = [
    ["all", "全部", ""],
    ["unknown", "不會", "tone-unknown"],
    ["learning", "不熟", "tone-learning"],
    ["mastered", "已掌握", "tone-mastered"]
  ].map(([key, label, tone]) => `
    <button class="primary-seg-btn ${tone} ${v.category === key ? "is-active" : ""}" data-cat="${key}">${label} <span class="tabular">${counts[key]}</span></button>
  `).join("");

  const secEl = document.getElementById("vocabSecTabs");
  secEl.innerHTML = [
    ["pos", "其他詞性"],
    ["related", "關聯字"],
    ["proper", "專有名詞"]
  ].map(([key, label]) => `
    <button class="secondary-tab-btn ${v.category === key ? "is-active" : ""}" data-cat="${key}">${label} <span class="tabular">${counts[key]}</span></button>
  `).join("");

  document.querySelectorAll("#vocabFamSeg button, #vocabSecTabs button").forEach((btn) => {
    btn.addEventListener("click", () => { state.vocab.category = btn.dataset.cat; renderVocab(); });
  });

  const filtered = base.filter((e) =>
    v.category === "all" ? ["unknown", "learning", "mastered"].includes(e.category) : e.category === v.category
  );

  const activeChips = [];
  if (v.formFilter !== "all") activeChips.push({ key: "form", label: v.formFilter === "phrase" ? "片語" : "單字" });
  if (v.dateFilter !== "all") activeChips.push({ key: "date", label: v.dateFilter === "today" ? "今天" : "近 7 天" });
  if (v.originFilter !== "all") activeChips.push({ key: "origin", label: { article: "文章", extended: "延伸", manual: "手動" }[v.originFilter] });
  if (v.articleFilter !== "all") activeChips.push({ key: "article", label: v.articleFilter === "none" ? "未出現於文章" : "指定文章" });
  if (v.tagFilter !== "all") activeChips.push({ key: "tag", label: v.tagFilter === "untagged" ? "未貼標籤" : `#${v.tagFilter}` });

  const badge = document.getElementById("vocabFilterBadge");
  badge.textContent = String(activeChips.length);
  badge.classList.toggle("hidden", activeChips.length === 0);
  document.getElementById("vocabFilterBtn").classList.toggle("is-active", v.drawerOpen || activeChips.length > 0);
  document.getElementById("vocabFilterDrawer").classList.toggle("hidden", !v.drawerOpen);
  document.getElementById("filterMatchCount").textContent = String(filtered.length);

  const strip = document.getElementById("activeFilterStrip");
  if (!v.drawerOpen && activeChips.length > 0) {
    strip.classList.remove("hidden");
    strip.innerHTML = `
      <div class="active-filter-chips">
        ${activeChips.map((c) => `<span class="active-chip">${escapeHtml(c.label)} <button data-remove-chip="${c.key}">✕</button></span>`).join("")}
      </div>
      <span class="filter-match-count tabular"><strong>${filtered.length}</strong> 詞</span>
    `;
    strip.querySelectorAll("[data-remove-chip]").forEach((btn) => {
      btn.addEventListener("click", () => {
        const k = btn.dataset.removeChip;
        if (k === "form") state.vocab.formFilter = "all";
        if (k === "date") state.vocab.dateFilter = "all";
        if (k === "origin") state.vocab.originFilter = "all";
        if (k === "article") state.vocab.articleFilter = "all";
        if (k === "tag") state.vocab.tagFilter = "all";
        syncFilterDrawerButtons();
        renderVocab();
      });
    });
  } else {
    strip.classList.add("hidden");
  }

  if (!filtered.some((e) => e.id === v.selectedId)) v.selectedId = filtered[0]?.id || null;

  const listEl = document.getElementById("vocabList");
  listEl.innerHTML = filtered.length
    ? filtered.map((item) => {
        const dotClass = { unknown: "dot-unknown", learning: "dot-learning", mastered: "dot-mastered", proper: "dot-proper", pos: "dot-pos", related: "dot-rel" }[item.category] || "dot-learning";
        const pillClass = item.category === "proper" ? "is-proper" : (item.form === "phrase" ? "is-phrase" : "");
        return `
          <button class="vocab-row ${item.id === v.selectedId ? "is-selected" : ""}" data-vocab-id="${item.id}">
            <span class="status-dot ${dotClass}"></span>
            <div class="vocab-row-main">
              <div class="vocab-row-top">
                <span class="vocab-row-word">${escapeHtml(item.lemma)}</span>
                <span class="vocab-pos-pill ${pillClass}">${item.pos}</span>
              </div>
              <div class="vocab-row-sub">${escapeHtml(item.zhBrief)}</div>
            </div>
          </button>
        `;
      }).join("")
    : `<div style="padding: 36px 16px; text-align: center; color: var(--ink-muted); font-size: 13px;">目前篩選條件下沒有符合的單字</div>`;

  listEl.querySelectorAll("[data-vocab-id]").forEach((btn) => {
    btn.addEventListener("click", () => { state.vocab.selectedId = btn.dataset.vocabId; renderVocab(); });
  });

  const detailEl = document.getElementById("vocabDetailPane");
  const selected = filtered.find((e) => e.id === v.selectedId);
  if (!selected) {
    detailEl.innerHTML = `<p style="color: var(--ink-muted);">請從左側選擇一個詞條檢視詳情。</p>`;
    return;
  }

  let highlightedEn = escapeHtml(selected.exampleEn);
  for (const part of selected.exampleEnHighlights) {
    const safePart = escapeHtml(part);
    highlightedEn = highlightedEn.replace(safePart, `<mark>${safePart}</mark>`);
  }

  const isActiveWord = ["unknown", "learning", "mastered"].includes(selected.category);
  detailEl.innerHTML = `
    <div class="detail-head-row">
      <div>
        <div class="lookup-headword-row">
          <h2 class="detail-word">${escapeHtml(selected.lemma)}</h2>
          ${selected.ipa ? `<span class="lookup-ipa">${escapeHtml(selected.ipa)}</span>` : ""}
          ${renderSpeakButton(selected.lemma)}
        </div>
        <div class="lookup-meta-badges">
          ${(selected.tags || []).map((t) => `<span class="tag-chip">#${escapeHtml(t)}</span>`).join("")}
          <button class="tag-add-btn">＋ 標籤</button>
        </div>
      </div>
      ${isActiveWord ? `
        <div class="fam-seg" role="radiogroup" aria-label="熟悉度">
          <button class="fam-seg-btn tone-unknown ${selected.category === "unknown" ? "is-active" : ""}" data-set-fam="unknown">不會</button>
          <button class="fam-seg-btn tone-learning ${selected.category === "learning" ? "is-active" : ""}" data-set-fam="learning">不熟</button>
          <button class="fam-seg-btn tone-mastered ${selected.category === "mastered" ? "is-active" : ""}" data-set-fam="mastered">已掌握</button>
        </div>
      ` : ""}
    </div>
    <div class="def-list">
      <div class="def-row">
        <span class="def-pos ${selected.form === "phrase" ? "is-phrase" : ""}">${selected.pos}</span>
        <span>${escapeHtml(selected.zhBrief)}</span>
      </div>
      ${state.showEnglishDefinitions && selected.enBrief ? `<div class="def-en">${escapeHtml(selected.enBrief)}</div>` : ""}
    </div>
    <div class="detail-section">
      <h3>例句</h3>
      <div class="detail-example-card">
        <div class="detail-example-en">${highlightedEn}</div>
        <div class="detail-example-zh">${escapeHtml(selected.exampleZh)}</div>
      </div>
    </div>
  `;

  detailEl.querySelectorAll("[data-set-fam]").forEach((btn) => {
    btn.addEventListener("click", () => {
      selected.category = btn.dataset.setFam;
      renderVocab();
      renderReader();
    });
  });
}

function syncFilterDrawerButtons() {
  const v = state.vocab;
  document.querySelectorAll("#vocabFormSeg .seg-btn").forEach((b) => b.classList.toggle("is-selected", b.dataset.form === v.formFilter));
  document.querySelectorAll("#vocabDateGrid .date-preset-btn").forEach((b) => b.classList.toggle("is-selected", b.dataset.date === v.dateFilter));
  document.querySelectorAll("#vocabOriginSeg .seg-btn").forEach((b) => b.classList.toggle("is-selected", b.dataset.origin === v.originFilter));
  document.querySelectorAll("#vocabArticleFilterList .filter-list-opt").forEach((b) => b.classList.toggle("is-selected", b.dataset.article === v.articleFilter));
  document.querySelectorAll("#vocabTagFilterList .filter-list-opt").forEach((b) => b.classList.toggle("is-selected", b.dataset.tag === v.tagFilter));
}

/* ================= QUIZ (QuizView.swift Home + Card) ================= */
function renderQuiz() {
  const container = document.getElementById("quizContainer");
  const q = state.quiz;

  if (q.stage === "home") {
    container.innerHTML = `
      <div class="quiz-home-wrap">
        <h1 class="quiz-home-title">測驗</h1>
        <div class="quiz-hero-card">
          <div class="quiz-hero-top">
            <div>
              <h2>每日複習</h2>
              <div class="quiz-hero-sub tabular">今日到期 ${q.cards.length} 題</div>
            </div>
            <button class="btn-accent" id="btnStartDailyQuiz">開始每日複習</button>
          </div>
          <div class="quiz-hero-bottom">
            <label class="scope-check">
              <input type="checkbox" id="chkQuizPos" ${q.includePos ? "checked" : ""} />
              <span class="scope-dot" style="background: var(--hl-pos-dot);"></span>
              <span>包含其他詞性</span>
              <span class="tabular" style="color: var(--ink-muted);">1</span>
            </label>
            <label class="scope-check">
              <input type="checkbox" id="chkQuizRel" ${q.includeRelated ? "checked" : ""} />
              <span class="scope-dot" style="background: var(--hl-related-dot);"></span>
              <span>包含關聯字</span>
              <span class="tabular" style="color: var(--ink-muted);">1</span>
            </label>
          </div>
        </div>

        <div class="tag-deck-section">
          <h3>標籤刷題</h3>
          <div class="tag-deck-card">
            <div>
              <div class="tag-deck-name"># 工程遷移</div>
              <div class="tag-deck-meta tabular">3 詞</div>
            </div>
            <button class="btn-accent-sm" id="btnStartTagQuiz">開始刷題</button>
          </div>
        </div>
      </div>
    `;

    document.getElementById("btnStartDailyQuiz").addEventListener("click", () => {
      q.stage = "card"; q.index = 0; q.showHint = false; q.showHintTranslation = false; q.flipped = false;
      renderQuiz();
    });
    document.getElementById("btnStartTagQuiz").addEventListener("click", () => {
      q.stage = "card"; q.index = 0; q.showHint = false; q.showHintTranslation = false; q.flipped = false;
      renderQuiz();
    });
    document.getElementById("chkQuizPos").addEventListener("change", (e) => { q.includePos = e.target.checked; });
    document.getElementById("chkQuizRel").addEventListener("change", (e) => { q.includeRelated = e.target.checked; });
    return;
  }

  const cardId = q.cards[q.index] || "v1";
  const card = VOCAB_ENTRIES.find((v) => v.id === cardId) || VOCAB_ENTRIES[0];
  let enHtml = escapeHtml(card.exampleEn);
  for (const part of card.exampleEnHighlights) {
    const safePart = escapeHtml(part);
    enHtml = enHtml.replace(safePart, `<mark>${safePart}</mark>`);
  }
  const zhTarget = escapeHtml(card.exampleZhTarget || "");
  const zhSafe = escapeHtml(card.exampleZh);
  const zhClozeHtml = zhTarget
    ? zhSafe.replace(zhTarget, q.flipped ? `<span class="quiz-zh-hl">${zhTarget}</span>` : `<span class="quiz-blank">___</span>`)
    : zhSafe;

  const dotColor = card.category === "unknown" ? "var(--hl-unknown-dot)" : (card.category === "mastered" ? "var(--hl-mastered-dot)" : "var(--hl-learning-dot)");
  const famLabel = card.category === "unknown" ? "不會" : (card.category === "mastered" ? "已掌握" : "不熟");

  container.innerHTML = `
    <div class="quiz-card-stage">
      <div class="quiz-stage-topbar">
        <button class="quiz-back-btn" id="btnQuizBackHome">‹ 返回測驗首頁</button>
        <span class="tabular">第 1 輪 · ${q.index + 1} / ${q.cards.length}</span>
      </div>

      <div class="quiz-card-row">
        <button class="side-arrow-btn" id="btnQuizPrev" ${q.index === 0 ? "disabled" : ""} title="上一題（←）">←</button>
        <div class="quiz-flashcard">
          <div class="quiz-card-top">
            <span class="quiz-source-badge"><span class="scope-dot" style="background: ${dotColor};"></span>主動單字 · ${famLabel}</span>
            ${renderSpeakButton(card.lemma)}
          </div>

          <div class="quiz-headword">${escapeHtml(card.lemma)}</div>
          ${card.ipa ? `<div style="text-align: center; margin-top: 6px; color: var(--ink-muted); font-size: 15px;">${escapeHtml(card.ipa)}</div>` : ""}

          <div class="quiz-hint-actions">
            <button class="quiz-hint-btn" id="btnQuizHint">${q.showHint ? "隱藏例句" : "顯示例句"}</button>
            ${q.showHint ? `
              <button class="quiz-hint-btn ${q.showHintTranslation ? "is-active" : ""}" id="btnQuizHintTrans">${q.showHintTranslation ? "隱藏翻譯" : "翻譯例句"}</button>
              <button class="quiz-hint-btn" id="btnQuizHintSpeak">朗讀例句</button>
            ` : ""}
          </div>

          ${q.showHint ? `
            <div class="quiz-example-box">
              <div class="quiz-example-en">${enHtml}</div>
              ${q.showHintTranslation ? `<div class="quiz-example-zh">${zhClozeHtml}</div>` : ""}
              <div class="quiz-example-source">出處：Engineering Culture and Resilient Migrations</div>
            </div>
          ` : ""}

          ${q.flipped ? `
            <div class="quiz-answer-block">
              <div class="def-row"><span class="def-pos ${card.form === "phrase" ? "is-phrase" : ""}">${card.pos}</span><span style="font-size: 16px; font-weight: 500;">${escapeHtml(card.zhBrief)}</span></div>
              ${state.showEnglishDefinitions && card.enBrief ? `<div class="def-en">${escapeHtml(card.enBrief)}</div>` : ""}
            </div>
          ` : ""}

          <div class="quiz-bottom-controls">
            ${!q.flipped ? `<button class="quiz-reveal-btn" id="btnQuizReveal">顯示答案</button>` : ""}
            <div class="quiz-rate-row">
              <button class="quiz-rate-btn is-again" id="btnQuizAgain"><span class="quiz-rate-title">不會</span><span class="quiz-rate-sub">今天再複習</span></button>
              <button class="quiz-rate-btn is-good" id="btnQuizGood"><span class="quiz-rate-title">會</span><span class="quiz-rate-sub">3 天後</span></button>
            </div>
          </div>
        </div>
        <button class="side-arrow-btn" id="btnQuizNext" ${q.index >= q.cards.length - 1 ? "disabled" : ""} title="下一題（→）">→</button>
      </div>
    </div>
  `;

  document.getElementById("btnQuizBackHome").addEventListener("click", () => { q.stage = "home"; renderQuiz(); });
  document.getElementById("btnQuizPrev")?.addEventListener("click", () => { if (q.index > 0) { q.index -= 1; q.flipped = false; q.showHint = false; q.showHintTranslation = false; renderQuiz(); } });
  document.getElementById("btnQuizNext")?.addEventListener("click", () => { if (q.index < q.cards.length - 1) { q.index += 1; q.flipped = false; q.showHint = false; q.showHintTranslation = false; renderQuiz(); } });
  document.getElementById("btnQuizHint").addEventListener("click", () => { q.showHint = !q.showHint; renderQuiz(); });
  document.getElementById("btnQuizHintTrans")?.addEventListener("click", () => { q.showHintTranslation = !q.showHintTranslation; renderQuiz(); });
  document.getElementById("btnQuizHintSpeak")?.addEventListener("click", () => showToast("正在朗讀例句"));
  document.getElementById("btnQuizReveal")?.addEventListener("click", () => { q.flipped = true; renderQuiz(); });

  const advanceCard = (label) => {
    showToast(`已評為「${label}」`);
    if (q.index < q.cards.length - 1) {
      q.index += 1; q.flipped = false; q.showHint = false; q.showHintTranslation = false;
      renderQuiz();
    } else {
      q.stage = "home";
      renderQuiz();
    }
  };
  document.getElementById("btnQuizAgain").addEventListener("click", () => advanceCard("不會"));
  document.getElementById("btnQuizGood").addEventListener("click", () => advanceCard("會"));
}

/* ================= NAVIGATION, THEME & INIT ================= */
function switchView(viewName) {
  state.activeView = viewName;
  document.querySelectorAll(".view").forEach((el) => el.classList.toggle("is-active", el.id === `view-${viewName}`));
  const activeNav = viewName === "reader" ? "articles" : viewName;
  document.querySelectorAll(".sidebar-nav .nav-item").forEach((btn) => btn.classList.toggle("is-active", btn.dataset.nav === activeNav));
  updateSidebarRestoreVisibility();
  if (viewName === "reader") requestAnimationFrame(updateCorefOverlayAndArrows);
}

function updateSidebarRestoreVisibility() {
  const showFloating = state.sidebarCollapsed && ["vocab", "quiz", "settings"].includes(state.activeView);
  document.getElementById("btnFloatingRestore").classList.toggle("hidden", !showFloating);
  document.getElementById("btnLibraryRestore").classList.toggle("hidden", !(state.sidebarCollapsed && state.activeView === "articles"));
  document.getElementById("vocabHeading").style.paddingLeft = state.sidebarCollapsed ? "36px" : "0";
  document.getElementById("settingsHeading").style.paddingLeft = state.sidebarCollapsed ? "28px" : "0";
}

function applyTheme(theme) {
  state.theme = theme;
  document.documentElement.setAttribute("data-theme", theme);
  document.querySelectorAll("[data-theme-set]").forEach((btn) => btn.classList.toggle("is-selected", btn.dataset.themeSet === theme));
  requestAnimationFrame(updateCorefOverlayAndArrows);
}

let toastTimer = null;
function showToast(msg) {
  const t = document.getElementById("appToast");
  t.textContent = msg;
  t.classList.add("is-visible");
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => t.classList.remove("is-visible"), 2000);
}

function escapeHtml(str) {
  return String(str).replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");
}

function init() {
  const sidebarEl = document.getElementById("appSidebar");
  const toggleSidebar = () => {
    state.sidebarCollapsed = !state.sidebarCollapsed;
    sidebarEl.classList.toggle("is-collapsed", state.sidebarCollapsed);
    updateSidebarRestoreVisibility();
    setTimeout(() => requestAnimationFrame(updateCorefOverlayAndArrows), 220);
  };
  document.getElementById("btnCollapseSidebar").addEventListener("click", toggleSidebar);
  document.getElementById("btnTopbarSidebar").addEventListener("click", toggleSidebar);
  document.getElementById("btnFloatingRestore").addEventListener("click", toggleSidebar);
  document.getElementById("btnLibraryRestore").addEventListener("click", toggleSidebar);
  document.getElementById("btnBackLibrary").addEventListener("click", () => switchView("articles"));
  document.getElementById("btnOpenSourceUrl").addEventListener("click", () => showToast("已在瀏覽器開啟原網頁"));
  document.getElementById("btnAddArticle").addEventListener("click", () => showToast("新增文章"));
  document.getElementById("btnBatchImport").addEventListener("click", () => showToast("批次加入單字清單"));

  document.querySelectorAll(".sidebar-nav .nav-item[data-nav]").forEach((btn) => {
    btn.addEventListener("click", () => switchView(btn.dataset.nav));
  });

  document.getElementById("edgeArrowTop").addEventListener("click", () => {
    if (state.edgeActions.top) scrollToCorefEndpoint(state.edgeActions.top.kind);
  });
  document.getElementById("edgeArrowBottom").addEventListener("click", () => {
    if (state.edgeActions.bottom) scrollToCorefEndpoint(state.edgeActions.bottom.kind);
  });

  document.getElementById("readerScroll").addEventListener("scroll", () => {
    requestAnimationFrame(updateCorefOverlayAndArrows);
  }, { passive: true });
  window.addEventListener("resize", () => requestAnimationFrame(updateCorefOverlayAndArrows));

  document.getElementById("vocabSearchInput").addEventListener("input", (e) => { state.vocab.search = e.target.value; renderVocab(); });
  document.getElementById("vocabFilterBtn").addEventListener("click", () => { state.vocab.drawerOpen = !state.vocab.drawerOpen; renderVocab(); });
  document.getElementById("vocabFilterDone").addEventListener("click", () => { state.vocab.drawerOpen = false; renderVocab(); });
  document.getElementById("vocabFilterCancel").addEventListener("click", () => {
    state.vocab.formFilter = "all"; state.vocab.dateFilter = "all"; state.vocab.originFilter = "all";
    state.vocab.articleFilter = "all"; state.vocab.tagFilter = "all"; state.vocab.drawerOpen = false;
    syncFilterDrawerButtons();
    renderVocab();
  });
  document.querySelectorAll("#vocabFormSeg .seg-btn").forEach((btn) => {
    btn.addEventListener("click", () => { state.vocab.formFilter = btn.dataset.form; syncFilterDrawerButtons(); renderVocab(); });
  });
  document.querySelectorAll("#vocabDateGrid .date-preset-btn").forEach((btn) => {
    btn.addEventListener("click", () => { state.vocab.dateFilter = btn.dataset.date; syncFilterDrawerButtons(); renderVocab(); });
  });
  document.querySelectorAll("#vocabOriginSeg .seg-btn").forEach((btn) => {
    btn.addEventListener("click", () => { state.vocab.originFilter = btn.dataset.origin; syncFilterDrawerButtons(); renderVocab(); });
  });
  document.querySelectorAll("#vocabArticleFilterList .filter-list-opt").forEach((btn) => {
    btn.addEventListener("click", () => { state.vocab.articleFilter = btn.dataset.article; syncFilterDrawerButtons(); renderVocab(); });
  });
  document.querySelectorAll("#vocabTagFilterList .filter-list-opt").forEach((btn) => {
    btn.addEventListener("click", () => { state.vocab.tagFilter = btn.dataset.tag; syncFilterDrawerButtons(); renderVocab(); });
  });

  document.querySelectorAll("[data-theme-set]").forEach((btn) => btn.addEventListener("click", () => applyTheme(btn.dataset.themeSet)));
  document.querySelectorAll("#fontSizeSeg .seg-btn").forEach((btn) => {
    btn.addEventListener("click", () => {
      document.querySelectorAll("#fontSizeSeg .seg-btn").forEach((b) => b.classList.toggle("is-selected", b === btn));
      const size = Number(btn.dataset.fontsize);
      document.documentElement.style.setProperty("--reader-body-size", `${size}px`);
      document.getElementById("fontSizeSubtitle").textContent = `目前為「${btn.dataset.label}」（${size} pt）`;
    });
  });
  document.querySelectorAll("#speechRateSeg .seg-btn").forEach((btn) => {
    btn.addEventListener("click", () => {
      document.querySelectorAll("#speechRateSeg .seg-btn").forEach((b) => b.classList.toggle("is-selected", b === btn));
      document.getElementById("speechRateSubtitle").textContent = `套用於文章整句、查詞單字與單字庫例句朗讀（目前為「${btn.dataset.rate}」）`;
    });
  });
  document.querySelectorAll("#retentionSeg .seg-btn").forEach((btn) => {
    btn.addEventListener("click", () => {
      document.querySelectorAll("#retentionSeg .seg-btn").forEach((b) => b.classList.toggle("is-selected", b === btn));
    });
  });
  document.getElementById("btnSpeechPreview").addEventListener("click", () => showToast("正在試聽目前朗讀速度"));
  document.getElementById("settingsExtendedSwitch").addEventListener("change", (e) => {
    state.showExtendedHighlights = e.target.checked;
    document.getElementById("readerScroll").classList.toggle("show-extended", state.showExtendedHighlights);
  });
  document.getElementById("settingsEnglishDefSwitch").addEventListener("change", (e) => {
    state.showEnglishDefinitions = e.target.checked;
    renderReader(); renderVocab(); renderQuiz();
  });
  document.getElementById("settingsPhraseSwitch").addEventListener("change", (e) => {
    state.phraseDetectionEnabled = e.target.checked;
    state.selection = null;
    renderReader();
    requestAnimationFrame(updateCorefOverlayAndArrows);
  });
  document.getElementById("btnSaveApiKey").addEventListener("click", () => showToast("已更新金鑰"));
  document.getElementById("btnFetchModels").addEventListener("click", () => showToast("已讀取可用模型"));
  document.getElementById("btnExportDb").addEventListener("click", () => showToast("已匯出本機資料庫備份"));
  document.getElementById("btnImportDb").addEventListener("click", () => showToast("請選擇備份檔案還原"));

  window.addEventListener("keydown", (e) => {
    const tag = (e.target.tagName || "").toLowerCase();
    if (tag === "input" || tag === "textarea" || e.target.isContentEditable) return;
    if (state.activeView === "reader") {
      if (e.key === "Escape") {
        state.selection = null; state.moreMenuOpen = false;
        renderReader(); requestAnimationFrame(updateCorefOverlayAndArrows);
      } else if (e.key === "ArrowUp") {
        e.preventDefault();
        if (state.focusedUnitIndex > 0) { state.focusedUnitIndex -= 1; state.selection = null; renderReader(); requestAnimationFrame(updateCorefOverlayAndArrows); }
      } else if (e.key === "ArrowDown") {
        e.preventDefault();
        if (state.focusedUnitIndex < ARTICLE_UNITS.length - 1) { state.focusedUnitIndex += 1; state.selection = null; renderReader(); requestAnimationFrame(updateCorefOverlayAndArrows); }
      } else if (e.key.toLowerCase() === "t") {
        const idx = state.focusedUnitIndex;
        if (state.expandedTranslations.has(idx)) state.expandedTranslations.delete(idx);
        else state.expandedTranslations.add(idx);
        renderReader(); requestAnimationFrame(updateCorefOverlayAndArrows);
      } else if (e.key === "ArrowLeft" && state.selection && state.selection.mode === "word") {
        e.preventDefault(); expandManualSelection(-1, 0);
      } else if (e.key === "ArrowRight" && state.selection && state.selection.mode === "word") {
        e.preventDefault(); expandManualSelection(0, 1);
      }
    } else if (state.activeView === "quiz" && state.quiz.stage === "card") {
      if (e.key === " ") { e.preventDefault(); state.quiz.flipped = true; renderQuiz(); }
      else if (e.key.toLowerCase() === "e") { state.quiz.showHint = !state.quiz.showHint; renderQuiz(); }
      else if (e.key.toLowerCase() === "t" && state.quiz.showHint) { state.quiz.showHintTranslation = !state.quiz.showHintTranslation; renderQuiz(); }
    }
  });

  renderArticleLibrary();
  renderVocab();
  renderQuiz();
  renderReader();
  requestAnimationFrame(updateCorefOverlayAndArrows);
}

document.addEventListener("DOMContentLoaded", init);
