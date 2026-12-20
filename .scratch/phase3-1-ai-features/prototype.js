const ARTICLE_TITLE = "How Transformer Models Run at Scale";

const FONT_SIZE_MAP = {
  small: { body: 17, title: 25, label: "小（17 pt）" },
  standard: { body: 20, title: 29, label: "標準（20 pt）" },
  large: { body: 23, title: 33, label: "大（23 pt）" },
  xlarge: { body: 26, title: 38, label: "特大（26 pt）" }
};

const FOCUS_UNITS = [
  {
    index: 0,
    isTitle: true,
    hasGap: false,
    tokens: [
      "How ", { w: "Transformer", key: "Transformer", proper: true },
      " Models ", { w: "Run", key: "run" }, " at ", { w: "Scale", key: "scale" }
    ],
    systemTrans: "變壓器模型如何在規模上奔跑",
    aiTransByModel: {
      "gemma-4-31b-it": "Transformer 模型如何大規模運行",
      "gemini-3.5-flash-lite": "Transformer 架構模型的大規模運行方式",
      "gpt-4o-mini": "Transformer 模型如何於大規模環境下執行"
    }
  },
  {
    index: 1,
    isTitle: false,
    hasGap: false,
    tokens: [
      "Modern ", { w: "Transformer", key: "Transformer", proper: true },
      " models ", { w: "run", key: "run" },
      " on distributed clusters to serve millions of requests every minute."
    ],
    systemTrans: "現代變壓器模型在分散式叢集上奔跑，每分鐘服務數百萬次請求。",
    aiTransByModel: {
      "gemma-4-31b-it": "現代 Transformer 模型運行於分散式叢集之上，每分鐘可處理數百萬次請求。",
      "gemini-3.5-flash-lite": "現代 Transformer 架構模型部署在分散式運算叢集上，每分鐘能穩定支撐數百萬筆請求。",
      "gpt-4o-mini": "當代的 Transformer 模型會在分散式叢集上執行，每分鐘回應數百萬個查詢。"
    }
  },
  {
    index: 2,
    isTitle: false,
    hasGap: false,
    tokens: [
      "Unlike an electrical ", { w: "transformer", key: "transformer" },
      " that shifts voltage, the neural architecture relies on attention layers to ",
      { w: "scale", key: "scale" }, " context."
    ],
    systemTrans: "不像改變電壓的電氣變壓器，神經架構依賴注意力層來縮放上下文。",
    aiTransByModel: {
      "gemma-4-31b-it": "與用來轉換電壓的電力變壓器不同，這種神經網路架構依靠注意力層來擴展上下文長度。",
      "gemini-3.5-flash-lite": "不同於調節電壓的傳統變壓器，這套神經架構透過注意力層來放大上下文處理規模。",
      "gpt-4o-mini": "和改變電壓的變壓器不一樣，這個神經架構仰賴注意力機制來擴充脈絡範圍。"
    }
  },
  {
    index: 3,
    isTitle: false,
    hasGap: true,
    tokens: [
      "Engineers apply ", { w: "quantization", key: "quantization" },
      " to cut memory usage while keeping ", { w: "throughput", key: "throughput" },
      " steady under heavy traffic."
    ],
    systemTrans: "工程師套用量化來削減記憶體使用，同時在沉重流量下保持吞吐量穩定。",
    aiTransByModel: {
      "gemma-4-31b-it": "工程師會採用量化技術降低記憶體佔用，同時在高流量負載下維持穩定的吞吐量。",
      "gemini-3.5-flash-lite": "工程團隊透過模型量化壓低記憶體消耗，並確保尖峰流量時的處理吞吐量不掉速。",
      "gpt-4o-mini": "工程師利用量化壓縮記憶體需求，讓系統在繁重流量下依然保有穩定的吞吐表現。"
    }
  },
  {
    index: 4,
    isTitle: false,
    hasGap: false,
    tokens: [
      "When teams deploy on ", { w: "Kubernetes", key: "Kubernetes", proper: true },
      ", autoscalers ", { w: "running", key: "running", posOf: "run" },
      " in the background spin up extra GPUs automatically."
    ],
    systemTrans: "當團隊部署在 Kubernetes 上，在背景奔跑的自動縮放器會自動旋轉額外 GPU。",
    aiTransByModel: {
      "gemma-4-31b-it": "當團隊部署到 Kubernetes 上時，背景運作的自動擴縮元件會自動啟動額外的 GPU 節點。",
      "gemini-3.5-flash-lite": "部署於 Kubernetes 環境後，背景執行的自動擴充機制會依負載自動加開 GPU 資源。",
      "gpt-4o-mini": "團隊在 Kubernetes 上線後，背景中的自動擴展器會視需求即時啟用更多 GPU。"
    }
  },
  {
    index: 5,
    isTitle: false,
    hasGap: true,
    tokens: [
      "Even analysts at the ", { w: "Federal Reserve", key: "Federal Reserve", proper: true },
      " now monitor AI hardware demand as a ", { w: "runner", key: "runner", relatedTo: "run" },
      "-up indicator of capital spending."
    ],
    systemTrans: "甚至聯邦儲備的分析師現在也監控 AI 硬體需求作為資本支出的亞軍指標。",
    aiTransByModel: {
      "gemma-4-31b-it": "就連聯準會的分析師，如今也會將 AI 硬體需求視為觀察資本支出的次要先行指標。",
      "gemini-3.5-flash-lite": "甚至連美國聯準會的分析師也開始追蹤 AI 硬體需求，把它當成企業資本支出的重要參考指標。",
      "gpt-4o-mini": "連聯準會的分析師現在都密切留意 AI 硬體需求，作為評估資本支出的次要指標。"
    }
  }
];

const OFFLINE_DICT = {
  run: {
    ipa: "/rʌn/",
    primaryPos: "動",
    systemQuick: "動 跑；奔跑",
    senses: [
      { pos: "動", def: "奔跑；跑步" },
      { pos: "動", def: "（程式、機器）運行；執行" },
      { pos: "動", def: "經營；管理（公司、活動）" },
      { pos: "名", def: "一段路程；連續的次數" }
    ],
    example: "The inference server runs continuously across twelve GPU nodes.",
    inflections: [{ k: "過去式", v: "ran" }, { k: "現在分詞", v: "running" }, { k: "第三人稱", v: "runs" }],
    related: [
      { word: "running", zh: "運作中的", pos: "形", kind: "pos" },
      { word: "runner", zh: "跑者；居次者", pos: "名", kind: "rel" }
    ],
    contextualByUnit: {
      0: {
        "gemma-4-31b-it": { pos: "動", sense: "運行；執行" },
        "gemini-3.5-flash-lite": { pos: "動", sense: "運作；部署執行" },
        "gpt-4o-mini": { pos: "動", sense: "執行；運轉" }
      },
      1: {
        "gemma-4-31b-it": { pos: "動", sense: "運行；執行（模型於叢集上運作）" },
        "gemini-3.5-flash-lite": { pos: "動", sense: "運作；部署執行" },
        "gpt-4o-mini": { pos: "動", sense: "執行；運轉" }
      }
    }
  },
  running: {
    ipa: "/ˈrʌn.ɪŋ/",
    primaryPos: "形",
    inflectionOf: "run · 現在分詞",
    systemQuick: "動 正在跑",
    senses: [
      { pos: "動", def: "run 的現在分詞（運行中、執行中）" },
      { pos: "形", def: "運作中的；連續的" }
    ],
    example: "Background workers keep running even after the client disconnects.",
    inflections: [{ k: "原型", v: "run" }],
    related: [{ word: "run", zh: "運行；奔跑", pos: "動", kind: "pos" }],
    contextualByUnit: {
      4: {
        "gemma-4-31b-it": { pos: "動", sense: "正在背景執行" },
        "gemini-3.5-flash-lite": { pos: "動", sense: "持續運作中的" },
        "gpt-4o-mini": { pos: "動", sense: "執行中的" }
      }
    }
  },
  runner: {
    ipa: "/ˈrʌn.ɚ/",
    primaryPos: "名",
    systemQuick: "名 跑者",
    senses: [
      { pos: "名", def: "賽跑者；跑步的人" },
      { pos: "名", def: "runner-up：亞軍；居次者" }
    ],
    example: "Our team finished as the runner-up in the regional benchmark.",
    inflections: [{ k: "複數", v: "runners" }],
    related: [{ word: "run", zh: "運行；奔跑", pos: "動", kind: "rel" }],
    contextualByUnit: {
      5: {
        "gemma-4-31b-it": { pos: "名", sense: "居次者（runner-up：次要的）" },
        "gemini-3.5-flash-lite": { pos: "名", sense: "第二順位的（runner-up）" },
        "gpt-4o-mini": { pos: "名", sense: "次要的（runner-up）" }
      }
    }
  },
  transformer: {
    ipa: "/trænsˈfɔːr.mɚ/",
    primaryPos: "名",
    systemQuick: "名 變壓器",
    senses: [
      { pos: "名", def: "變壓器（改變交流電電壓的電力裝置）" },
      { pos: "名", def: "轉換器；變形裝置" }
    ],
    example: "A step-down transformer lowers high-voltage power before it enters a home.",
    inflections: [{ k: "複數", v: "transformers" }],
    related: [{ word: "scale", zh: "擴展規模", pos: "動", kind: "rel" }],
    contextualByUnit: {
      2: {
        "gemma-4-31b-it": { pos: "名", sense: "電力變壓器" },
        "gemini-3.5-flash-lite": { pos: "名", sense: "變壓器（電學裝置）" },
        "gpt-4o-mini": { pos: "名", sense: "變壓器" }
      }
    }
  },
  scale: {
    ipa: "/skeɪl/",
    primaryPos: "動",
    systemQuick: "名 規模；鱗片",
    senses: [
      { pos: "動", def: "擴展規模；按比例調整" },
      { pos: "名", def: "規模；比例尺；磅秤" }
    ],
    example: "The storage layer was designed to scale smoothly to petabytes of logs.",
    inflections: [{ k: "過去式", v: "scaled" }, { k: "現在分詞", v: "scaling" }],
    related: [{ word: "throughput", zh: "吞吐量", pos: "名", kind: "rel" }],
    contextualByUnit: {
      0: {
        "gemma-4-31b-it": { pos: "名", sense: "大規模（at scale）" },
        "gemini-3.5-flash-lite": { pos: "名", sense: "規模化（at scale）" },
        "gpt-4o-mini": { pos: "名", sense: "大規模" }
      },
      2: {
        "gemma-4-31b-it": { pos: "動", sense: "擴展；放大處理規模" },
        "gemini-3.5-flash-lite": { pos: "動", sense: "規模化擴充" },
        "gpt-4o-mini": { pos: "動", sense: "擴展" }
      }
    }
  }
};

const AI_BACKFILL_DATA = {
  quantization: {
    ipa: "/ˌkwɑːn.təˈzeɪ.ʃən/",
    primaryPos: "名",
    senses: [
      { pos: "名", def: "量化（深度學習中將高精度浮點權重壓縮為較低位元整數，以減少記憶體與加速推論）" },
      { pos: "名", def: "量子化（物理學概念）" }
    ],
    example: "4-bit quantization lets a 31B model fit inside a single workstation GPU.",
    inflections: [{ k: "動詞", v: "quantize" }],
    related: [{ word: "throughput", zh: "吞吐量", pos: "名", kind: "rel" }],
    contextualByUnit: {
      3: {
        "gemma-4-31b-it": { pos: "名", sense: "模型量化（壓縮權重精度）" },
        "gemini-3.5-flash-lite": { pos: "名", sense: "量化技術" },
        "gpt-4o-mini": { pos: "名", sense: "權重量化" }
      }
    }
  },
  throughput: {
    ipa: "/ˈθruː.pʊt/",
    primaryPos: "名",
    senses: [
      { pos: "名", def: "吞吐量；處理量（系統在單位時間內能處理的資料或請求總量）" }
    ],
    example: "Batching short prompts together doubled our server throughput.",
    inflections: [],
    related: [
      { word: "quantization", zh: "模型量化", pos: "名", kind: "rel" },
      { word: "scale", zh: "擴展規模", pos: "動", kind: "rel" }
    ],
    contextualByUnit: {
      3: {
        "gemma-4-31b-it": { pos: "名", sense: "系統吞吐量" },
        "gemini-3.5-flash-lite": { pos: "名", sense: "處理吞吐量" },
        "gpt-4o-mini": { pos: "名", sense: "吞吐量" }
      }
    }
  }
};

const PROPER_AI_NOTES = {
  Transformer: "由 Google 研究團隊於 2017 年提出、以自注意力機制為核心的深度學習模型架構，是現代大型語言模型的基礎。",
  Kubernetes: "開源的容器編排平台（簡稱 K8s），負責自動化部署、擴展與管理分散式伺服器上的應用程式與 GPU 叢集。",
  "Federal Reserve": "美國聯邦準備系統（簡稱聯準會，Fed），為美國的中央銀行，負責制定貨幣政策與監測總體經濟指標。"
};

const FETCHABLE_MODELS = {
  google: [
    { id: "gemma-4-31b-it", provider: "Google AI Studio", context: "128K" },
    { id: "gemini-3.5-flash-lite", provider: "Google AI Studio", context: "1M" },
    { id: "gemma-4-e4b-it", provider: "Google AI Studio", context: "128K" },
    { id: "gemini-2.5-flash", provider: "Google AI Studio", context: "1M" }
  ],
  openai: [
    { id: "gpt-4o-mini", provider: "OpenAI", context: "128K" },
    { id: "gpt-4.1-mini", provider: "OpenAI", context: "1M" }
  ],
  anthropic: [{ id: "claude-3-5-haiku-latest", provider: "Anthropic", context: "200K" }],
  openrouter: [{ id: "google/gemma-4-31b-it:free", provider: "OpenRouter", context: "128K" }]
};

let state = {};
let toastTimer = null;

function createInitialState() {
  return {
    view: "vocab",
    sidebarCollapsed: false,
    theme: "paper",
    fontSize: "standard",
    showExtended: true,
    simMode: "normal",
    focusIndex: 1,
    farthestIndex: 1,
    expandedTrans: new Set(),
    lookupHistory: [],
    vocabFilter: "all",
    vocabSearch: "",
    selectedVocabId: "transformer",
    vocab: {
      run: {
        id: "run", key: "run", type: "general", status: "learning", primaryPos: "動",
        ipa: "/rʌn/", summary: "運行；執行；奔跑",
        senses: OFFLINE_DICT.run.senses, example: OFFLINE_DICT.run.example, sourceUnit: 1
      },
      transformer: {
        id: "transformer", key: "transformer", type: "general", status: "unknown", primaryPos: "名",
        ipa: "/trænsˈfɔːr.mɚ/", summary: "變壓器（改變交流電電壓的電力裝置）",
        senses: OFFLINE_DICT.transformer.senses, example: OFFLINE_DICT.transformer.example, sourceUnit: 2
      },
      scale: {
        id: "scale", key: "scale", type: "general", status: "mastered", primaryPos: "動",
        ipa: "/skeɪl/", summary: "擴展規模；規模",
        senses: OFFLINE_DICT.scale.senses, example: OFFLINE_DICT.scale.example, sourceUnit: 2
      },
      running: {
        id: "running", key: "running", type: "posFamily", status: "posFamily", primaryPos: "形",
        ipa: "/ˈrʌn.ɪŋ/", summary: "運作中的；連續的",
        senses: OFFLINE_DICT.running.senses, example: OFFLINE_DICT.running.example, sourceUnit: 4, sourceLemma: "run"
      },
      runner: {
        id: "runner", key: "runner", type: "related", status: "related", primaryPos: "名",
        ipa: "/ˈrʌn.ɚ/", summary: "賽跑者；居次者",
        senses: OFFLINE_DICT.runner.senses, example: OFFLINE_DICT.runner.example, sourceUnit: 5, sourceLemma: "run"
      }
    },
    detectedProper: {
      Transformer: { unitIndices: [0, 1], collected: false, note: null },
      Kubernetes: { unitIndices: [4], collected: false, note: null },
      "Federal Reserve": { unitIndices: [5], collected: false, note: null }
    },
    transCache: {},
    senseCache: {},
    backfillCache: {},
    queue: [
      { id: "gemma-4-31b-it", provider: "Google AI Studio", context: "128K", rpm: "30", tpm: "", rpd: "1500", usedToday: 14, enabled: true, cooldown: false },
      { id: "gemini-3.5-flash-lite", provider: "Google AI Studio", context: "1M", rpm: "15", tpm: "", rpd: "1000", usedToday: 3, enabled: true, cooldown: false },
      { id: "gpt-4o-mini", provider: "OpenAI", context: "128K", rpm: "", tpm: "", rpd: "", usedToday: 0, enabled: true, cooldown: false }
    ]
  };
}

function showToast(msg) {
  const el = document.getElementById("app-toast");
  el.textContent = msg;
  el.classList.add("is-visible");
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => el.classList.remove("is-visible"), 2600);
}

function getEligibleModel(skipModelId = null) {
  if (state.simMode === "offline") return null;
  const active = state.queue.filter((m) => m.enabled);
  if (active.length === 0) return null;

  if (state.simMode === "rate-limit") {
    active[0].cooldown = true;
    for (let i = 1; i < active.length; i++) active[i].cooldown = false;
  } else {
    state.queue.forEach((m) => { m.cooldown = false; });
  }

  const avail = active.filter((m) => !m.cooldown);
  if (avail.length === 0) return null;
  if (skipModelId) {
    const idx = avail.findIndex((m) => m.id === skipModelId);
    return avail[(idx + 1) % avail.length];
  }
  return avail[0];
}

function updateGlobalIndicators() {
  const entries = Object.values(state.vocab);
  document.getElementById("nav-vocab-count").textContent = entries.length;
  const dueCount = entries.filter((e) => e.type === "general" && (e.status === "unknown" || e.status === "learning")).length;
  document.getElementById("nav-quiz-due").textContent = dueCount;

  const pct = Math.round((state.farthestIndex / (FOCUS_UNITS.length - 1)) * 100);
  document.getElementById("reader-progress-fill").style.width = `${pct}%`;
  document.getElementById("reader-progress-pct").textContent = `${pct}%`;
}

function checkProperCollection(unitIndex) {
  Object.entries(state.detectedProper).forEach(([name, info]) => {
    if (info.unitIndices.includes(unitIndex) && !info.collected) {
      info.collected = true;
      const vid = `proper:${name}`;
      state.vocab[vid] = {
        id: vid, key: name, type: "proper", status: "proper", primaryPos: "專",
        summary: "載入解說中…", note: null, sourceUnit: unitIndex
      };
      updateGlobalIndicators();

      const model = getEligibleModel();
      if (!model) {
        state.vocab[vid].note = "";
        state.vocab[vid].summary = "專有名詞（尚未填寫筆記）";
        if (state.view === "vocab") renderVocabView();
        return;
      }

      setTimeout(() => {
        model.usedToday += 1;
        const note = PROPER_AI_NOTES[name] || "";
        info.note = note;
        if (state.vocab[vid]) {
          state.vocab[vid].note = note;
          state.vocab[vid].summary = note;
        }
        if (state.view === "vocab") renderVocabView();
        if (state.view === "settings") renderSettingsQueue();
        if (currentLookupItem()) renderReader();
      }, 620);
    }
  });
}

function currentLookupItem() {
  return state.lookupHistory.length > 0 ? state.lookupHistory[state.lookupHistory.length - 1] : null;
}

function getTokenClass(tok, unitIndex) {
  const cls = ["tok"];
  const active = currentLookupItem();
  if (tok.proper) {
    cls.push("hl-proper");
  } else if (tok.posOf) {
    cls.push("hl-pos");
  } else if (tok.relatedTo) {
    cls.push("hl-related");
  } else {
    const g = state.vocab[tok.key.toLowerCase()];
    if (g && g.type === "general" && (g.status === "unknown" || g.status === "learning")) {
      cls.push(`hl-${g.status}`);
    }
  }
  if (active && state.focusIndex === unitIndex && state.lookupHistory.length === 1 && active.key === tok.key) {
    cls.push("is-selected");
  }
  return cls.join(" ");
}

function renderReader() {
  const col = document.getElementById("reader-column");
  col.classList.toggle("show-extended", state.showExtended);

  col.innerHTML = FOCUS_UNITS.map((u) => {
    const isFocused = u.index === state.focusIndex;
    const isTransOpen = state.expandedTrans.has(u.index);
    const activeLookup = isFocused ? currentLookupItem() : null;

    const tokensHtml = u.tokens.map((t) => {
      if (typeof t === "string") return t;
      return `<span class="${getTokenClass(t, u.index)}" data-word="${t.key}" data-unit="${u.index}" data-proper="${t.proper ? "1" : "0"}">${t.w}</span>`;
    }).join("");

    const actionsHtml = isFocused ? `
      <div class="unit-actions">
        <button class="unit-action-btn ${isTransOpen ? "is-active" : ""}" data-act-trans="${u.index}" title="翻譯此句 (T)">翻譯</button>
        <button class="unit-action-btn" data-act-speak="${u.index}" title="朗讀此句 (R)">朗讀</button>
      </div>
    ` : "";

    let transHtml = "";
    if (isTransOpen) {
      const cached = state.transCache[u.index];
      const text = cached ? cached.text : u.systemTrans;
      const isLoading = cached && cached.loading;
      const statusHtml = isLoading
        ? `<span class="spinner"></span><span>AI 語境翻譯中…</span>`
        : cached && cached.model
          ? `<span>${cached.model}</span>`
          : `<span>離線翻譯</span>`;
      const retryHtml = (!isLoading && cached && cached.model && state.simMode !== "offline")
        ? `<button class="text-action-link" data-retrans="${u.index}">換個模型重翻</button>`
        : "";
      transHtml = `
        <div class="inline-trans-block">
          <p class="inline-trans-text ${cached && cached.justSwapped ? "swap-in" : ""}">${text}</p>
          ${isFocused ? `<div class="inline-trans-meta"><div class="inline-trans-status">${statusHtml}</div>${retryHtml}</div>` : ""}
        </div>
      `;
    }

    const trayHtml = activeLookup ? buildLookupTrayHtml(activeLookup) : "";

    return `
      <div class="focus-unit ${u.isTitle ? "is-title" : ""} ${u.hasGap ? "has-gap" : ""} ${isFocused ? "is-focused" : ""}" data-focus-unit="${u.index}">
        <div class="unit-main-row">
          <div class="unit-sentence">${tokensHtml}</div>
          ${actionsHtml}
        </div>
        ${transHtml}
        ${trayHtml}
      </div>
    `;
  }).join("");

  Object.values(state.transCache).forEach((c) => { if (c) c.justSwapped = false; });
  wireReaderEvents(col);
}

function buildLookupTrayHtml(item) {
  const { key, unitIndex, preferProper } = item;
  const lower = key.toLowerCase();
  const properEntryKey = Object.keys(state.detectedProper).find((k) => k.toLowerCase() === lower);
  const showingProper = preferProper === true || (preferProper == null && Boolean(state.detectedProper[key]));
  const properVocab = properEntryKey ? state.vocab[`proper:${properEntryKey}`] : null;
  const generalVocab = state.vocab[lower];

  const offline = OFFLINE_DICT[lower];
  const backfilled = state.backfillCache[lower];
  const dict = offline || backfilled;
  const needsBackfill = !showingProper && !dict;

  const senseKey = `${unitIndex}:${lower}`;
  const senseObj = state.senseCache[senseKey];
  const headword = showingProper ? (properEntryKey || key) : (dict ? lower : key);
  const ipa = showingProper ? "" : (dict?.ipa || "");

  let breadcrumbHtml = "";
  if (state.lookupHistory.length > 1) {
    breadcrumbHtml = `
      <div class="lookup-breadcrumb">
        <button class="crumb-back" id="btn-crumb-back">‹ 返回</button>
        ${state.lookupHistory.map((h, i) => {
          const isLast = i === state.lookupHistory.length - 1;
          const sep = i > 0 ? `<span>›</span>` : "";
          return `${sep}${isLast ? `<span class="crumb-current">${h.key}</span>` : `<button class="crumb-link" data-crumb-idx="${i}">${h.key}</button>`}`;
        }).join("")}
        <span class="crumb-count tabular">${state.lookupHistory.length}/5</span>
      </div>
    `;
  }

  let rightControlHtml = "";
  if (showingProper) {
    rightControlHtml = `<span class="proper-pill"><span class="status-dot dot-proper"></span>專有名詞</span>`;
  } else if (generalVocab && generalVocab.type === "general") {
    rightControlHtml = `
      <div class="fam-seg">
        ${["unknown", "learning", "mastered"].map((st) => `
          <button class="fam-seg-btn tone-${st} ${generalVocab.status === st ? "is-active" : ""}" data-set-fam="${st}">${statusZh(st)}</button>
        `).join("")}
      </div>
    `;
  } else {
    rightControlHtml = `<button class="btn-accent" id="btn-tray-add">+ 加入單字庫</button>`;
  }

  let leftHtml = "";
  if (!showingProper) {
    const model = getEligibleModel();
    const loadingSense = senseObj && senseObj.loading;
    const senseTitle = loadingSense
      ? `<span class="spinner"></span> 當句語境`
      : senseObj && senseObj.model
        ? `當句語境 · ${senseObj.model}`
        : `當句快譯`;
    const senseMain = senseObj && !loadingSense
      ? `<span class="def-pos">${senseObj.pos}</span> ${senseObj.sense}`
      : (offline?.systemQuick || "載入中…");
    const retrySenseBtn = (!loadingSense && senseObj && senseObj.model && state.simMode !== "offline")
      ? `<button class="text-action-link" id="btn-retry-sense">換個模型重翻</button>`
      : "";

    leftHtml += `
      <div class="ai-context-card">
        <div class="ai-context-head">
          <span class="inline-trans-status">${senseTitle}</span>
          ${retrySenseBtn}
        </div>
        <div class="ai-context-sense ${senseObj && senseObj.justSwapped ? "swap-in" : ""}">${senseMain}</div>
      </div>
    `;
    if (senseObj) senseObj.justSwapped = false;

    const linkedProperHtml = (properEntryKey && (properVocab || state.detectedProper[properEntryKey]?.collected))
      ? buildLinkedProperHtml({
          name: properEntryKey,
          note: properVocab?.note || state.detectedProper[properEntryKey]?.note,
          jumpAttr: `data-switch-proper="${properEntryKey}"`
        })
      : "";

    if (dict) {
      leftHtml += `
        <div class="def-list">
          ${dict.senses.map((s) => `<div class="def-row"><span class="def-pos">${s.pos}</span><span>${s.def}</span></div>`).join("")}
          ${linkedProperHtml}
        </div>
      `;
      if (dict.example) {
        leftHtml += `<div class="example-quote">${dict.example}</div>`;
      }
    } else if (needsBackfill) {
      leftHtml += `
        <div class="inline-trans-status" style="font-size:13px;color:var(--ink-muted);">
          ${model ? `<span class="spinner"></span><span>正在補齊詞條釋義…</span>` : `<span>離線詞典尚未收錄此詞條</span>`}
        </div>
      `;
      if (linkedProperHtml) leftHtml += `<div class="def-list">${linkedProperHtml}</div>`;
    }
  } else {
    const pNote = properVocab?.note || state.detectedProper[properEntryKey]?.note || "";
    leftHtml += `
      <div class="def-list">
        <div class="def-row">
          ${pNote || state.simMode === "offline"
            ? `<textarea class="proper-inline-edit" id="proper-note-draft" rows="2" placeholder="輸入專有名詞解釋…">${pNote}</textarea>`
            : `<span class="spinner"></span>`}
        </div>
      </div>
    `;
  }

  let rightHtml = "";
  if (showingProper && (OFFLINE_DICT[lower] || generalVocab)) {
    rightHtml += `
      <button class="counterpart-card" data-switch-general="${lower}">
        <div>
          <div class="counterpart-title">查看一般詞條：${lower}</div>
          <div class="counterpart-sub">${generalVocab ? generalVocab.summary : OFFLINE_DICT[lower].senses[0].def}</div>
        </div>
        <span class="counterpart-go">前往 →</span>
      </button>
    `;
  } else if (!showingProper && properEntryKey) {
    rightHtml += `
      <button class="counterpart-card" data-switch-proper="${properEntryKey}">
        <div>
          <div class="counterpart-title">查看專有名詞：${properEntryKey}</div>
          <div class="counterpart-sub">${properVocab?.note ? properVocab.note.slice(0, 26) + "…" : "專有名詞"}</div>
        </div>
        <span class="counterpart-go">前往 →</span>
      </button>
    `;
  }

  if (!showingProper && dict?.inflections?.length) {
    rightHtml += `
      <div>
        <div class="tray-section-title">詞形變化 (${dict.inflections.length})</div>
        <div class="chip-wrap">
          ${dict.inflections.map((inf) => `<span class="tray-chip"><span class="tray-chip-muted">${inf.k}</span><strong>${inf.v}</strong></span>`).join("")}
        </div>
      </div>
    `;
  }

  const relList = dict?.related || AI_BACKFILL_DATA[lower]?.related || [];
  if (!showingProper && relList.length) {
    rightHtml += `
      <div>
        <div class="tray-section-title">關聯字 (${relList.length})</div>
        <div class="chip-wrap">
          ${relList.map((r) => `
            <button class="tray-chip" data-chain-word="${r.word}">
              <strong>${r.word}</strong>
              <span class="tray-chip-muted">${r.zh}</span>
              <span class="tray-chip-pos">${r.pos}</span>
            </button>
          `).join("")}
        </div>
      </div>
    `;
  }

  const hasRight = rightHtml.trim().length > 0;
  const inflectionBadge = (!showingProper && offline?.inflectionOf)
    ? `<span class="soft-capsule">來自 ${key} · ${offline.inflectionOf}</span>`
    : "";

  return `
    <div class="lookup-tray" data-lookup-tray="1">
      ${breadcrumbHtml}
      <div class="lookup-header">
        <div class="lookup-head-left">
          <div class="lookup-word-row">
            <span class="lookup-headword">${headword}</span>
            ${ipa ? `<span class="lookup-ipa">${ipa}</span>` : ""}
            <button class="speak-icon-btn" data-speak-word="${headword}" title="朗讀單字發音">
              <svg width="13" height="13" viewBox="0 0 16 16" fill="none"><path d="M2.5 6.2h2.8L9 3v10L5.3 9.8H2.5V6.2Z" stroke="currentColor" stroke-width="1.3" stroke-linejoin="round"/><path d="M11.3 5.5a3.5 3.5 0 0 1 0 5" stroke="currentColor" stroke-width="1.3" stroke-linecap="round"/></svg>
            </button>
          </div>
          ${inflectionBadge}
        </div>
        <div class="lookup-head-right">
          ${rightControlHtml}
          <button class="close-icon-btn" id="btn-close-tray" title="關閉查詞區 (Esc)">✕</button>
        </div>
      </div>
      <div class="lookup-divider"></div>
      <div class="lookup-body ${hasRight ? "" : "is-single"}">
        <div class="lookup-left-col">${leftHtml}</div>
        ${hasRight ? `<div class="lookup-v-divider"></div><div class="lookup-right-col">${rightHtml}</div>` : ""}
      </div>
    </div>
  `;
}

function wireReaderEvents(col) {
  col.querySelectorAll("[data-focus-unit]").forEach((row) => {
    row.addEventListener("click", (e) => {
      if (e.target.closest(".tok") || e.target.closest(".unit-actions") || e.target.closest(".lookup-tray") || e.target.closest(".inline-trans-block")) return;
      const idx = Number(row.dataset.focusUnit);
      if (idx !== state.focusIndex) moveFocus(idx);
    });
  });

  col.querySelectorAll(".tok").forEach((tok) => {
    tok.addEventListener("click", (e) => {
      e.stopPropagation();
      const idx = Number(tok.dataset.unit);
      if (idx !== state.focusIndex) moveFocus(idx);
      openFreshLookup(tok.dataset.word, idx, tok.dataset.proper === "1" ? true : false);
    });
  });

  col.querySelectorAll("[data-act-trans]").forEach((btn) => {
    btn.addEventListener("click", (e) => { e.stopPropagation(); toggleTranslation(Number(btn.dataset.actTrans)); });
  });
  col.querySelectorAll("[data-act-speak]").forEach((btn) => {
    btn.addEventListener("click", (e) => { e.stopPropagation(); showToast("正在朗讀此句"); });
  });
  col.querySelectorAll("[data-retrans]").forEach((btn) => {
    btn.addEventListener("click", (e) => { e.stopPropagation(); runTranslation(Number(btn.dataset.retrans), true); });
  });

  const closeBtn = document.getElementById("btn-close-tray");
  if (closeBtn) closeBtn.addEventListener("click", () => { state.lookupHistory = []; renderReader(); });

  const backBtn = document.getElementById("btn-crumb-back");
  if (backBtn) backBtn.addEventListener("click", () => { state.lookupHistory.pop(); renderReader(); });

  col.querySelectorAll("[data-crumb-idx]").forEach((b) => {
    b.addEventListener("click", () => { state.lookupHistory = state.lookupHistory.slice(0, Number(b.dataset.crumbIdx) + 1); renderReader(); });
  });

  const retrySense = document.getElementById("btn-retry-sense");
  if (retrySense) retrySense.addEventListener("click", () => { const cur = currentLookupItem(); if (cur) triggerLookupAI(cur, true); });

  const addBtn = document.getElementById("btn-tray-add");
  if (addBtn) {
    addBtn.addEventListener("click", () => {
      const cur = currentLookupItem();
      if (!cur) return;
      const lower = cur.key.toLowerCase();
      const src = OFFLINE_DICT[lower] || state.backfillCache[lower] || AI_BACKFILL_DATA[lower];
      state.vocab[lower] = {
        id: lower, key: lower, type: "general", status: "unknown", primaryPos: src?.primaryPos || "名",
        ipa: src?.ipa || "", summary: src?.senses?.[0]?.def || "",
        senses: src?.senses || [], example: src?.example || "", sourceUnit: cur.unitIndex
      };
      updateGlobalIndicators();
      showToast(`已將 ${lower} 加入單字庫`);
      renderReader();
    });
  }

  col.querySelectorAll("[data-set-fam]").forEach((btn) => {
    btn.addEventListener("click", () => {
      const cur = currentLookupItem();
      if (!cur) return;
      const g = state.vocab[cur.key.toLowerCase()];
      if (g) { g.status = btn.dataset.setFam; updateGlobalIndicators(); renderReader(); }
    });
  });

  col.querySelectorAll("[data-switch-proper]").forEach((btn) => {
    btn.addEventListener("click", () => pushChainedLookup(btn.dataset.switchProper, state.focusIndex, true));
  });
  col.querySelectorAll("[data-switch-general]").forEach((btn) => {
    btn.addEventListener("click", () => pushChainedLookup(btn.dataset.switchGeneral, state.focusIndex, false));
  });
  col.querySelectorAll("[data-chain-word]").forEach((btn) => {
    btn.addEventListener("click", () => pushChainedLookup(btn.dataset.chainWord, state.focusIndex, false));
  });
  col.querySelectorAll("[data-speak-word]").forEach((btn) => {
    btn.addEventListener("click", () => showToast(`朗讀「${btn.dataset.speakWord}」`));
  });

  const properDraft = document.getElementById("proper-note-draft");
  if (properDraft) {
    properDraft.addEventListener("input", () => {
      const cur = currentLookupItem();
      if (!cur) return;
      const pKey = Object.keys(state.detectedProper).find((k) => k.toLowerCase() === cur.key.toLowerCase());
      if (pKey) {
        state.detectedProper[pKey].note = properDraft.value;
        if (state.vocab[`proper:${pKey}`]) {
          state.vocab[`proper:${pKey}`].note = properDraft.value;
          state.vocab[`proper:${pKey}`].summary = properDraft.value || "專有名詞（尚未填寫筆記）";
        }
      }
    });
  }
}

function moveFocus(newIndex) {
  const clamped = Math.max(0, Math.min(FOCUS_UNITS.length - 1, newIndex));
  state.focusIndex = clamped;
  if (clamped > state.farthestIndex) state.farthestIndex = clamped;
  state.lookupHistory = [];
  checkProperCollection(clamped);
  updateGlobalIndicators();
  renderReader();
}

function toggleTranslation(unitIndex) {
  if (state.expandedTrans.has(unitIndex)) {
    state.expandedTrans.delete(unitIndex);
    renderReader();
    return;
  }
  state.expandedTrans.add(unitIndex);
  runTranslation(unitIndex, false);
}

function runTranslation(unitIndex, forceNextModel) {
  const unit = FOCUS_UNITS[unitIndex];
  const existing = state.transCache[unitIndex];
  if (existing && !existing.loading && existing.model && !forceNextModel) {
    renderReader();
    return;
  }

  const skipId = forceNextModel && existing ? existing.model : null;
  const model = getEligibleModel(skipId);
  if (!model) {
    state.transCache[unitIndex] = { text: unit.systemTrans, model: null, loading: false };
    renderReader();
    return;
  }

  state.transCache[unitIndex] = { text: unit.systemTrans, model: model.id, loading: true };
  renderReader();

  setTimeout(() => {
    model.usedToday += 1;
    const aiText = unit.aiTransByModel[model.id] || unit.aiTransByModel["gemma-4-31b-it"];
    state.transCache[unitIndex] = { text: aiText, model: model.id, loading: false, justSwapped: true };
    renderReader();
    if (state.view === "settings") renderSettingsQueue();
  }, 650);
}

function openFreshLookup(key, unitIndex, preferProper) {
  const item = { key, unitIndex, preferProper };
  state.lookupHistory = [item];
  renderReader();
  triggerLookupAI(item, false);
}

function pushChainedLookup(key, unitIndex, preferProper) {
  const item = { key, unitIndex, preferProper };
  state.lookupHistory.push(item);
  if (state.lookupHistory.length > 5) state.lookupHistory.shift();
  renderReader();
  triggerLookupAI(item, false);
}

function triggerLookupAI(item, forceNextModel) {
  const { key, unitIndex, preferProper } = item;
  const lower = key.toLowerCase();
  const showingProper = preferProper === true || (preferProper == null && Boolean(state.detectedProper[key]));
  if (showingProper) return;

  const senseKey = `${unitIndex}:${lower}`;
  const existing = state.senseCache[senseKey];
  const needsBackfill = !OFFLINE_DICT[lower] && !state.backfillCache[lower];
  if (existing && !existing.loading && existing.model && !forceNextModel && !needsBackfill) {
    renderReader();
    return;
  }

  const skipId = forceNextModel && existing ? existing.model : null;
  const model = getEligibleModel(skipId);
  if (!model) {
    state.senseCache[senseKey] = null;
    renderReader();
    return;
  }

  state.senseCache[senseKey] = { loading: true, model: model.id };
  renderReader();

  setTimeout(() => {
    model.usedToday += 1;
    if (needsBackfill && AI_BACKFILL_DATA[lower]) {
      state.backfillCache[lower] = { ...AI_BACKFILL_DATA[lower], model: model.id };
    }
    const src = OFFLINE_DICT[lower] || AI_BACKFILL_DATA[lower];
    const byUnit = src?.contextualByUnit?.[unitIndex] || Object.values(src?.contextualByUnit || {})[0];
    const picked = byUnit?.[model.id] || byUnit?.["gemma-4-31b-it"] || { pos: "名", sense: "當句精準釋義" };
    state.senseCache[senseKey] = { ...picked, model: model.id, loading: false, justSwapped: true };
    renderReader();
    if (state.view === "settings") renderSettingsQueue();
  }, 620);
}

function statusZh(s) {
  return { unknown: "不會", learning: "不熟", mastered: "已掌握", proper: "專有名詞" }[s] || s;
}

// ================= VIEW 2: VOCAB LIBRARY =================
function renderVocabView() {
  const entries = Object.values(state.vocab);
  const counts = {
    all: entries.length,
    unknown: entries.filter((e) => e.status === "unknown").length,
    learning: entries.filter((e) => e.status === "learning").length,
    mastered: entries.filter((e) => e.status === "mastered").length,
    posFamily: entries.filter((e) => e.type === "posFamily").length,
    related: entries.filter((e) => e.type === "related").length,
    proper: entries.filter((e) => e.type === "proper").length
  };

  const primary = [
    { id: "all", label: "全部", tone: "neutral" },
    { id: "unknown", label: "不會", tone: "unknown" },
    { id: "learning", label: "不熟", tone: "learning" },
    { id: "mastered", label: "已掌握", tone: "mastered" }
  ];
  const secondary = [
    { id: "posFamily", label: "其他詞性" },
    { id: "related", label: "關聯字" },
    { id: "proper", label: "專有名詞" }
  ];

  const pEl = document.getElementById("vocab-primary-tabs");
  pEl.innerHTML = primary.map((t) => `
    <button class="primary-seg-btn tone-${t.tone} ${state.vocabFilter === t.id ? "is-active" : ""}" data-vtab="${t.id}">
      <span>${t.label}</span><span class="tab-num tabular">${counts[t.id]}</span>
    </button>
  `).join("");

  const sEl = document.getElementById("vocab-secondary-tabs");
  sEl.innerHTML = secondary.map((t) => `
    <button class="secondary-tab-btn ${state.vocabFilter === t.id ? "is-active" : ""}" data-vtab="${t.id}">
      <span>${t.label}</span><span class="tab-num tabular">${counts[t.id]}</span>
    </button>
  `).join("");

  document.querySelectorAll("[data-vtab]").forEach((b) => {
    b.addEventListener("click", () => { state.vocabFilter = b.dataset.vtab; renderVocabView(); });
  });

  const q = state.vocabSearch.trim().toLowerCase();
  const filtered = entries.filter((e) => {
    if (state.vocabFilter === "proper" && e.type !== "proper") return false;
    if (state.vocabFilter === "posFamily" && e.type !== "posFamily") return false;
    if (state.vocabFilter === "related" && e.type !== "related") return false;
    if (["unknown", "learning", "mastered"].includes(state.vocabFilter) && e.status !== state.vocabFilter) return false;
    if (q && !e.key.toLowerCase().includes(q) && !(e.summary || "").toLowerCase().includes(q)) return false;
    return true;
  });

  const listEl = document.getElementById("vocab-list");
  listEl.innerHTML = filtered.length === 0
    ? `<div style="padding:36px 14px;text-align:center;color:var(--ink-muted);font-size:13px;">目前分類沒有詞條</div>`
    : filtered.map((e) => {
        const dotCls = e.type === "proper" ? "dot-proper" : e.type === "posFamily" ? "dot-pos" : e.type === "related" ? "dot-rel" : `dot-${e.status}`;
        return `
          <button class="vocab-row ${state.selectedVocabId === e.id ? "is-selected" : ""}" data-vid="${e.id}">
            <span class="status-dot ${dotCls}"></span>
            <div class="vocab-row-main">
              <div class="vocab-row-top">
                <span class="vocab-row-word">${e.key}</span>
                ${e.primaryPos ? `<span class="vocab-pos-pill ${e.type === "proper" ? "is-proper" : ""}">${e.primaryPos}</span>` : ""}
              </div>
              <div class="vocab-row-sub">${e.summary || ""}</div>
            </div>
          </button>
        `;
      }).join("");

  listEl.querySelectorAll("[data-vid]").forEach((row) => {
    row.addEventListener("click", () => { state.selectedVocabId = row.dataset.vid; renderVocabView(); });
  });

  renderVocabDetail();
}

function renderVocabDetail() {
  const pane = document.getElementById("vocab-detail");
  const entry = state.vocab[state.selectedVocabId];
  if (!entry) {
    pane.innerHTML = `<div style="padding:40px 0;color:var(--ink-muted);">點選左側任一詞條以檢視完整釋義、關聯字與出處句子。</div>`;
    return;
  }

  const lower = entry.key.toLowerCase();
  const linkedProper = entry.type !== "proper"
    ? Object.values(state.vocab).find((v) => v.type === "proper" && v.key.toLowerCase() === lower)
    : null;
  const linkedGeneral = entry.type === "proper" ? state.vocab[lower] : null;
  const srcUnit = FOCUS_UNITS[entry.sourceUnit ?? 1];
  const srcPlain = srcUnit.tokens.map((t) => (typeof t === "string" ? t : t.w)).join("");
  const srcMarked = srcPlain.replace(new RegExp(`(${entry.key})`, "i"), "<mark>$1</mark>");

  let statusArea = "";
  if (entry.type === "proper") {
    statusArea = `
      <div class="detail-status-row">
        <div class="origin-pill"><span style="color:var(--ink-muted);font-size:12px;">出處</span><strong>文章</strong><span>·</span><span>${ARTICLE_TITLE}</span></div>
      </div>
    `;
  } else if (entry.type === "general") {
    statusArea = `
      <div class="detail-status-row">
        <div class="fam-seg" style="width:216px;">
          ${["unknown", "learning", "mastered"].map((st) => `
            <button class="fam-seg-btn tone-${st} ${entry.status === st ? "is-active" : ""}" data-v-fam="${st}">${statusZh(st)}</button>
          `).join("")}
        </div>
        <div class="origin-pill"><span style="color:var(--ink-muted);font-size:12px;">出處</span><strong>文章</strong><span>·</span><span>${ARTICLE_TITLE}</span></div>
      </div>
    `;
  } else {
    statusArea = `
      <div class="detail-status-row">
        <button class="btn-accent" id="btn-v-promote">+ 加入單字庫</button>
        <div class="origin-pill"><span style="color:var(--ink-muted);font-size:12px;">出處</span><strong>延伸</strong><span>·</span><span>來自 ${entry.sourceLemma || "run"}</span></div>
      </div>
    `;
  }

  let defsBlock = "";
  if (entry.type === "proper") {
    defsBlock = `
      <div>
        <div class="detail-section-title">釋義</div>
        <div class="def-list">
          <div class="def-row">
            <textarea class="proper-inline-edit" id="v-proper-note-input" rows="2" placeholder="輸入專有名詞解釋…">${entry.note || ""}</textarea>
          </div>
        </div>
      </div>
      <div class="detail-sec-divider"></div>
    `;
  } else {
    const inflections = OFFLINE_DICT[lower]?.inflections || [];
    defsBlock = `
      <div>
        <div class="detail-section-title">釋義與詞形變化</div>
        <div class="def-list">
          ${(entry.senses || []).map((s) => `<div class="def-row"><span class="def-pos">${s.pos}</span><span>${s.def}</span></div>`).join("")}
          ${linkedProper ? buildLinkedProperHtml({
            name: linkedProper.key,
            note: linkedProper.note,
            jumpAttr: `data-jump-vid="${linkedProper.id}"`
          }) : ""}
        </div>
        ${inflections.length ? `
          <div style="margin-top:12px;">
            <div style="font-size:12.5px;font-weight:600;color:var(--ink-muted);margin-bottom:7px;">詞形變化</div>
            <div class="chip-wrap">
              ${inflections.map((inf) => `<span class="tray-chip"><span class="tray-chip-muted">${inf.k}</span><strong>${inf.v}</strong></span>`).join("")}
            </div>
          </div>
        ` : ""}
      </div>
      <div class="detail-sec-divider"></div>
      <div>
        <div class="detail-section-title">例句</div>
        ${entry.example ? `
          <div class="detail-example-row">
            <div class="detail-example-bar"></div>
            <div class="detail-example-text">${entry.example}</div>
            <button class="speak-icon-btn" id="btn-v-ex-speak" title="朗讀例句">
              <svg width="12" height="12" viewBox="0 0 16 16" fill="none"><path d="M2.5 6.2h2.8L9 3v10L5.3 9.8H2.5V6.2Z" stroke="currentColor" stroke-width="1.3" stroke-linejoin="round"/><path d="M11.3 5.5a3.5 3.5 0 0 1 0 5" stroke="currentColor" stroke-width="1.3" stroke-linecap="round"/></svg>
            </button>
          </div>
        ` : `<div style="font-size:13.5px;color:var(--ink-muted);">此詞條目前無收錄例句。</div>`}
      </div>
      <div class="detail-sec-divider"></div>
    `;
  }

  const sourceBlock = `
    <div>
      <div class="detail-section-title">出現於</div>
      <button class="source-card" data-jump-reader="${entry.sourceUnit ?? 1}">
        <div class="source-card-top">
          <span>${ARTICLE_TITLE}</span>
          <span class="source-tag">加入原句</span>
          <span class="source-jump">回到該句 ↗</span>
        </div>
        <div class="source-card-en">${srcMarked}</div>
      </button>
    </div>
  `;

  let sideGroups = "";
  if (linkedProper) {
    sideGroups += `
      <div>
        <div class="rel-group-title"><span class="status-dot dot-proper"></span>專有名詞／一般詞條對照</div>
        <div class="chip-wrap">
          <button class="rel-chip is-proper" data-jump-vid="${linkedProper.id}">
            <span class="status-dot dot-proper"></span>
            <strong>${linkedProper.key}</strong>
            <span class="tray-chip-muted">專有名詞</span>
          </button>
        </div>
      </div>
    `;
  }
  if (linkedGeneral) {
    sideGroups += `
      <div>
        <div class="rel-group-title"><span class="status-dot dot-${linkedGeneral.status}"></span>專有名詞／一般詞條對照</div>
        <div class="chip-wrap">
          <button class="rel-chip" data-jump-vid="${linkedGeneral.id}">
            <strong>${linkedGeneral.key}</strong>
            <span class="tray-chip-muted">${linkedGeneral.summary.slice(0, 12)}</span>
            <span class="tray-chip-pos">${linkedGeneral.primaryPos}</span>
          </button>
        </div>
      </div>
    `;
  }
  const rel = OFFLINE_DICT[lower]?.related || [];
  if (rel.length && entry.type !== "proper") {
    sideGroups += `
      <div>
        <div class="rel-group-title"><span class="status-dot dot-rel"></span>關聯字</div>
        <div class="chip-wrap">
          ${rel.map((r) => `
            <button class="rel-chip" data-jump-vid="${r.word}">
              <strong>${r.word}</strong>
              <span class="tray-chip-muted">${r.zh}</span>
              <span class="tray-chip-pos">${r.pos}</span>
            </button>
          `).join("")}
        </div>
      </div>
    `;
  }
  if (!sideGroups) {
    sideGroups = `<div style="font-size:13.5px;color:var(--ink-muted);">此詞條目前無額外關聯字。</div>`;
  }

  pane.innerHTML = `
    <div class="detail-container">
      <div class="detail-head-block">
        <div class="detail-word-line">
          <h2 class="detail-word">${entry.key}</h2>
          <button class="detail-speak-btn" id="btn-v-speak" title="發音朗讀">
            <svg width="14" height="14" viewBox="0 0 16 16" fill="none"><path d="M2.5 6.2h2.8L9 3v10L5.3 9.8H2.5V6.2Z" stroke="currentColor" stroke-width="1.3" stroke-linejoin="round"/><path d="M11.3 5.5a3.5 3.5 0 0 1 0 5" stroke="currentColor" stroke-width="1.3" stroke-linecap="round"/></svg>
          </button>
          ${entry.type === "proper" ? `<span class="proper-pill" style="border-radius:99px;padding:4px 9px;"><span class="status-dot dot-proper"></span>專有名詞</span>` : ""}
          <button class="detail-more-btn" id="btn-v-more" title="更多詞條操作">⋯</button>
        </div>
        ${entry.ipa ? `<div class="detail-ipa">${entry.ipa}</div>` : ""}
        ${statusArea}
      </div>

      <div class="detail-body-grid">
        <div class="detail-left-sections">
          ${defsBlock}
          ${sourceBlock}
        </div>
        <div class="detail-side-card">
          <div class="detail-section-title" style="margin:0;">其他詞性與關聯字</div>
          ${sideGroups}
        </div>
      </div>
    </div>
  `;

  pane.querySelectorAll("[data-v-fam]").forEach((b) => {
    b.addEventListener("click", () => {
      entry.status = b.dataset.vFam;
      updateGlobalIndicators();
      renderVocabView();
      renderReader();
      showToast(`熟悉度已更新為「${statusZh(entry.status)}」`);
    });
  });

  const promoteBtn = document.getElementById("btn-v-promote");
  if (promoteBtn) {
    promoteBtn.addEventListener("click", () => {
      entry.type = "general";
      entry.status = "unknown";
      updateGlobalIndicators();
      renderVocabView();
      renderReader();
      showToast(`已將「${entry.key}」加入單字庫`);
    });
  }

  const pInput = document.getElementById("v-proper-note-input");
  if (pInput) {
    pInput.addEventListener("input", () => {
      entry.note = pInput.value;
      entry.summary = pInput.value || "專有名詞（尚未填寫筆記）";
      if (state.detectedProper[entry.key]) state.detectedProper[entry.key].note = pInput.value;
      const st = document.getElementById("v-note-state");
      if (st) { st.textContent = "已儲存"; st.style.color = "var(--hl-mastered-dot)"; }
    });
  }

  pane.querySelectorAll("[data-jump-vid]").forEach((b) => {
    b.addEventListener("click", () => {
      if (state.vocab[b.dataset.jumpVid]) {
        state.selectedVocabId = b.dataset.jumpVid;
        state.vocabFilter = "all";
        renderVocabView();
      }
    });
  });

  pane.querySelectorAll("[data-jump-reader]").forEach((b) => {
    b.addEventListener("click", () => { switchView("reader"); moveFocus(Number(b.dataset.jumpReader)); });
  });

  const spk = document.getElementById("btn-v-speak");
  if (spk) spk.addEventListener("click", () => showToast(`朗讀「${entry.key}」`));
  const exSpk = document.getElementById("btn-v-ex-speak");
  if (exSpk) exSpk.addEventListener("click", () => showToast("朗讀例句"));
}

// ================= VIEW 4: SETTINGS =================
function renderSettingsQueue() {
  const el = document.getElementById("queue-list");
  el.innerHTML = state.queue.map((m, idx) => `
    <div class="queue-item ${m.cooldown ? "is-cooldown" : ""}">
      <div class="queue-item-head">
        <div class="queue-item-left">
          <span class="queue-rank tabular">${idx + 1}</span>
          <div>
            <div class="queue-name">${m.id}</div>
            <div class="queue-prov">${m.provider} · ${m.context}</div>
          </div>
        </div>
        <div class="queue-controls">
          ${m.cooldown ? `<span class="cooldown-tag">429 冷卻中</span>` : ""}
          <button class="btn-neutral btn-sm" data-q-up="${idx}" ${idx === 0 ? "disabled" : ""}>↑</button>
          <button class="btn-neutral btn-sm" data-q-down="${idx}" ${idx === state.queue.length - 1 ? "disabled" : ""}>↓</button>
          <button class="btn-neutral btn-sm" data-q-del="${idx}">移除</button>
        </div>
      </div>
      <div class="quota-inputs">
        <div class="quota-field"><label>RPM</label><input type="number" min="1" placeholder="不限" value="${m.rpm}" data-qfield="rpm" data-qidx="${idx}" /></div>
        <div class="quota-field"><label>TPM</label><input type="number" min="1000" placeholder="不限" value="${m.tpm}" data-qfield="tpm" data-qidx="${idx}" /></div>
        <div class="quota-field"><label>RPD</label><input type="number" min="1" placeholder="不限" value="${m.rpd}" data-qfield="rpd" data-qidx="${idx}" /></div>
      </div>
      <div class="queue-foot tabular">今日已用 ${m.usedToday} / ${m.rpd || "不限"}</div>
    </div>
  `).join("");

  el.querySelectorAll("[data-q-up]").forEach((b) => {
    b.addEventListener("click", () => {
      const i = Number(b.dataset.qUp);
      [state.queue[i - 1], state.queue[i]] = [state.queue[i], state.queue[i - 1]];
      renderSettingsQueue();
    });
  });
  el.querySelectorAll("[data-q-down]").forEach((b) => {
    b.addEventListener("click", () => {
      const i = Number(b.dataset.qDown);
      [state.queue[i + 1], state.queue[i]] = [state.queue[i], state.queue[i + 1]];
      renderSettingsQueue();
    });
  });
  el.querySelectorAll("[data-q-del]").forEach((b) => {
    b.addEventListener("click", () => { state.queue.splice(Number(b.dataset.qDel), 1); renderSettingsQueue(); });
  });
  el.querySelectorAll("[data-qfield]").forEach((inp) => {
    inp.addEventListener("input", () => { state.queue[Number(inp.dataset.qidx)][inp.dataset.qfield] = inp.value.trim(); });
  });
}

// ================= NAVIGATION & EVENTS =================
function switchView(viewName) {
  state.view = viewName;
  document.querySelectorAll("[data-view]").forEach((b) => b.classList.toggle("is-active", b.dataset.view === viewName));
  document.querySelectorAll(".view").forEach((v) => v.classList.remove("is-active"));
  document.getElementById(`view-${viewName}`).classList.add("is-active");
  updateFloatingRestore();
  if (viewName === "vocab") renderVocabView();
  if (viewName === "settings") renderSettingsQueue();
}

function updateFloatingRestore() {
  const show = state.sidebarCollapsed && state.view !== "reader";
  document.getElementById("btn-floating-restore").classList.toggle("hidden", !show);
  const vTitle = document.getElementById("vocab-page-title");
  if (vTitle) vTitle.style.paddingLeft = state.sidebarCollapsed ? "36px" : "0";
}

function setSidebarCollapsed(collapsed) {
  state.sidebarCollapsed = collapsed;
  document.getElementById("sidebar").classList.toggle("is-collapsed", collapsed);
  updateFloatingRestore();
}

function applyTheme(theme) {
  state.theme = theme;
  document.documentElement.setAttribute("data-theme", theme);
  document.querySelectorAll("[data-theme-set]").forEach((b) => b.classList.toggle("is-selected", b.dataset.themeSet === theme));
}

function applyFontSize(sizeKey) {
  state.fontSize = sizeKey;
  const spec = FONT_SIZE_MAP[sizeKey];
  document.documentElement.style.setProperty("--reader-body-size", `${spec.body}px`);
  document.documentElement.style.setProperty("--reader-title-size", `${spec.title}px`);
  document.getElementById("settings-fontsize-sub").textContent = `目前為「${spec.label}」`;
  document.querySelectorAll("[data-fontsize]").forEach((b) => b.classList.toggle("is-selected", b.dataset.fontsize === sizeKey));
}

function bindGlobalEvents() {
  document.querySelectorAll("[data-view]").forEach((b) => b.addEventListener("click", () => switchView(b.dataset.view)));
  document.getElementById("btn-collapse-sidebar").addEventListener("click", () => setSidebarCollapsed(true));
  document.getElementById("btn-floating-restore").addEventListener("click", () => setSidebarCollapsed(false));
  document.getElementById("btn-reader-sidebar").addEventListener("click", () => setSidebarCollapsed(!state.sidebarCollapsed));
  document.getElementById("btn-back-library").addEventListener("click", () => showToast("目前為文章閱讀頁"));
  document.getElementById("btn-batch-add").addEventListener("click", () => showToast("批次加入單字"));

  document.getElementById("vocab-search").addEventListener("input", (e) => { state.vocabSearch = e.target.value; renderVocabView(); });

  document.querySelectorAll("[data-theme-set]").forEach((b) => b.addEventListener("click", () => applyTheme(b.dataset.themeSet)));
  document.querySelectorAll("[data-fontsize]").forEach((b) => b.addEventListener("click", () => applyFontSize(b.dataset.fontsize)));
  document.querySelectorAll("[data-ret]").forEach((b) => {
    b.addEventListener("click", () => {
      document.querySelectorAll("[data-ret]").forEach((x) => x.classList.remove("is-selected"));
      b.classList.add("is-selected");
    });
  });

  document.getElementById("toggle-extended-hl").addEventListener("change", (e) => { state.showExtended = e.target.checked; renderReader(); });

  document.getElementById("btn-fetch-models").addEventListener("click", () => {
    const prov = document.getElementById("provider-select").value;
    const list = FETCHABLE_MODELS[prov] || [];
    const drawer = document.getElementById("fetched-drawer");
    const listEl = document.getElementById("fetched-list");
    listEl.innerHTML = list.map((m) => {
      const exists = state.queue.some((q) => q.id === m.id);
      return `
        <div class="fetched-row">
          <div><strong>${m.id}</strong><div class="fetched-meta">${m.context}</div></div>
          <button class="${exists ? "btn-neutral" : "btn-accent"} btn-sm" data-add-m="${m.id}" ${exists ? "disabled" : ""}>${exists ? "已加入" : "加入"}</button>
        </div>
      `;
    }).join("");
    drawer.classList.remove("hidden");

    listEl.querySelectorAll("[data-add-m]").forEach((btn) => {
      btn.addEventListener("click", () => {
        const found = list.find((x) => x.id === btn.dataset.addM);
        if (!found) return;
        state.queue.push({ id: found.id, provider: found.provider, context: found.context, rpm: "", tpm: "", rpd: "", usedToday: 0, enabled: true, cooldown: false });
        btn.textContent = "已加入";
        btn.disabled = true;
        btn.className = "btn-neutral btn-sm";
        renderSettingsQueue();
      });
    });
  });

  document.getElementById("btn-add-manual-model").addEventListener("click", () => {
    const inp = document.getElementById("manual-model-id");
    const id = inp.value.trim();
    if (!id) return;
    state.queue.push({ id, provider: "自訂", context: "自動", rpm: "", tpm: "", rpd: "", usedToday: 0, enabled: true, cooldown: false });
    inp.value = "";
    renderSettingsQueue();
  });

  document.getElementById("btn-fake-export").addEventListener("click", () => showToast("已匯出資料庫備份"));
  document.getElementById("btn-fake-import").addEventListener("click", () => showToast("請選擇備份檔案"));

  document.addEventListener("keydown", (e) => {
    if (state.view !== "reader") return;
    if (["INPUT", "TEXTAREA", "SELECT"].includes(document.activeElement.tagName)) return;
    if (e.key === "ArrowDown" || (e.key === "ArrowRight" && !currentLookupItem())) {
      e.preventDefault(); moveFocus(state.focusIndex + 1);
    } else if (e.key === "ArrowUp" || (e.key === "ArrowLeft" && !currentLookupItem())) {
      e.preventDefault(); moveFocus(state.focusIndex - 1);
    } else if (e.key === "t" || e.key === "T") {
      e.preventDefault(); toggleTranslation(state.focusIndex);
    } else if (e.key === "r" || e.key === "R") {
      e.preventDefault(); showToast("正在朗讀此句");
    } else if (e.key === " ") {
      e.preventDefault();
      if (currentLookupItem()) { state.lookupHistory = []; renderReader(); }
      else {
        const u = FOCUS_UNITS[state.focusIndex];
        const firstTok = u.tokens.find((t) => typeof t !== "string");
        if (firstTok) openFreshLookup(firstTok.key, u.index, firstTok.proper ? true : false);
      }
    } else if (e.key === "Escape") {
      state.lookupHistory = [];
      state.expandedTrans.delete(state.focusIndex);
      renderReader();
    } else if (["1", "2", "3"].includes(e.key) && currentLookupItem()) {
      const cur = currentLookupItem();
      const lower = cur.key.toLowerCase();
      const map = { "1": "unknown", "2": "learning", "3": "mastered" };
      if (!state.vocab[lower]) {
        const src = OFFLINE_DICT[lower] || state.backfillCache[lower] || AI_BACKFILL_DATA[lower];
        state.vocab[lower] = {
          id: lower, key: lower, type: "general", status: map[e.key], primaryPos: src?.primaryPos || "名",
          ipa: src?.ipa || "", summary: src?.senses?.[0]?.def || "", senses: src?.senses || [], sourceUnit: cur.unitIndex
        };
      } else {
        state.vocab[lower].status = map[e.key];
      }
      updateGlobalIndicators();
      renderReader();
    }
  });

  document.querySelectorAll("[data-sim]").forEach((b) => {
    b.addEventListener("click", () => {
      state.simMode = b.dataset.sim;
      document.querySelectorAll("[data-sim]").forEach((x) => x.classList.remove("is-active"));
      b.classList.add("is-active");
      getEligibleModel();
      if (state.view === "settings") renderSettingsQueue();
    });
  });

  document.getElementById("btn-sim-reset").addEventListener("click", init);
}

function buildLinkedProperHtml({ note }) {
  const body = note || `<span class="spinner"></span>`;
  return `<div class="def-row"><span class="def-pos is-proper">專</span><span>${body}</span></div>`;
}

function init() {
  state = createInitialState();
  state.detectedProper.Transformer.collected = true;
  state.detectedProper.Transformer.note = PROPER_AI_NOTES.Transformer;
  state.vocab["proper:Transformer"] = {
    id: "proper:Transformer", key: "Transformer", type: "proper", status: "proper", primaryPos: "專",
    summary: PROPER_AI_NOTES.Transformer, note: PROPER_AI_NOTES.Transformer, sourceUnit: 1
  };
  applyTheme("paper");
  applyFontSize("standard");
  document.getElementById("toggle-extended-hl").checked = true;
  document.querySelectorAll("[data-sim]").forEach((x) => x.classList.toggle("is-active", x.dataset.sim === "normal"));
  updateGlobalIndicators();
  switchView(state.view);
  renderReader();
  renderSettingsQueue();
}

bindGlobalEvents();
init();
