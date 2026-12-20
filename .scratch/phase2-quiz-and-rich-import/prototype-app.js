const state = {
  theme: "paper",
  fontSizeStep: 1,
  speechRateStep: 2,
  desiredRetention: 0.85,
  showEnglishDefinitions: false,
  showAuxHighlight: true,
  sidebarCollapsed: false,
  view: "quiz",
  currentArticleId: "art-rich-1",
  articles: structuredClone(INITIAL_ARTICLES),
  vocab: structuredClone(INITIAL_VOCAB),
  openTranslations: new Set(["art-rich-1:2"]),
  lookup: {
    open: true, articleId: "art-rich-1", sentenceIdx: 2,
    stack: [{ key: "adapt", lemma: "adapt", surface: "adapt", inflectionNote: null, isProper: false }]
  },
  vocabFilter: "all",
  vocabSearch: "",
  vocabSelectedKey: "adapt",
  quiz: {
    stage: "home", // "home" | "card" | "checkpoint" | "wrapup" | "done"
    includePos: false,
    includeRel: false,
    roundNumber: 1,
    roundCap: 20,
    roundAnswered: 0,
    roundCounts: { again: 0, good: 0 },
    roundUnknownKeys: [],
    allUnknownKeys: [],
    failedTodayKeys: new Set(),
    recentAnchorKeys: [],
    totalReviewedToday: 0,
    flipped: false,
    showHint: false,
    queue: [],
    currentKey: null
  },
  modalTab: "text",
  pendingUrlArticle: null
};

function getArticle(id) { return state.articles.find(a => a.id === id) || state.articles[0]; }
function flattenFocusUnits(article) {
  const units = [{ idx: 0, en: article.title, zh: article.titleZh || ("【標題翻譯】" + article.title), level: 1, isTitle: true }];
  article.blocks.forEach((blk, bIdx) => {
    if (blk.type === "heading" || blk.type === "paragraph") {
      blk.sentences.forEach((s, sIdx) => {
        units.push({ idx: units.length, en: s.en, zh: s.zh, level: blk.type === "heading" ? blk.level : 0, isTitle: false, bIdx, sIdx });
      });
    }
  });
  return units;
}
function getArticleProgressPct(article) {
  const total = flattenFocusUnits(article).length;
  return total ? Math.min(100, Math.round(((article.maxReachedIdx + 1) / total) * 100)) : 0;
}
function getDictEntry(lemma) {
  const low = lemma.toLowerCase();
  if (DICT[low]) return DICT[low];
  if (REL_META[low]) {
    const m = REL_META[low];
    return { lemma: low, ipa: "/" + low + "/", defs: [{ pos: m.pos, zh: m.zh, en: "Related term." }], inflections: [], examples: [{ en: `We encounter ${low} naturally while reading technical articles.`, zh: `我們在閱讀技術文章時會自然遇見「${low}」（${m.zh}）。` }], relations: { pos: [], synonym: [], lookalike: [] } };
  }
  return { lemma: low, ipa: "/" + low + "/", defs: [{ pos: "詞", zh: `「${low}」的離線詞典模擬釋義`, en: "Offline gloss." }], inflections: [], examples: [{ en: `Click ${low} to practice instant lookup and 0/1/2/3 shortcuts.`, zh: `點擊 ${low} 即可體驗即時查詞與 0/1/2/3 快捷鍵。` }], relations: { pos: [], synonym: [], lookalike: [] } };
}
function resolveWord(raw) {
  const clean = raw.replace(/^[^A-Za-z-]+|[^A-Za-z-]+$/g, "");
  if (!clean) return null;
  const lower = clean.toLowerCase();
  const properKey = Object.keys(state.vocab).find(k => k.startsWith("proper:") && state.vocab[k].display.toLowerCase() === lower && /^[A-Z]/.test(clean));
  if (properKey) return { key: properKey, lemma: state.vocab[properKey].linkedLemma, surface: clean, inflectionNote: null, isProper: true };
  if (INFLECTIONS[lower]) return { key: INFLECTIONS[lower].lemma, lemma: INFLECTIONS[lower].lemma, surface: clean, inflectionNote: INFLECTIONS[lower].note, isProper: false };
  return { key: lower, lemma: lower, surface: clean, inflectionNote: null, isProper: false };
}
function getHighlightClass(rawWord) {
  const r = resolveWord(rawWord);
  if (!r) return "";
  const e = state.vocab[r.key];
  if (!e) return "";
  if (e.kind === "active") return e.fam === "unknown" ? "hl-unknown" : e.fam === "learning" ? "hl-learning" : "";
  if (e.kind === "pos") return "hl-pos";
  if (e.kind === "rel") return "hl-rel";
  if (e.kind === "proper") return "hl-proper";
  return "";
}
function computeFsrsPreview(key, entry, rating) {
  const drFactor = state.desiredRetention === 0.80 ? 1.35 : state.desiredRetention === 0.90 ? 0.80 : 1.0;
  const baseS = Math.max(1, entry?.stability || 1.2);
  if (rating === "again") return { nextDays: 0, label: "留待重考", newStability: 0.8 };
  if (state.quiz.failedTodayKeys.has(key)) return { nextDays: 1, label: "1 天後驗證", newStability: Math.max(1.2, baseS) };
  const rawDays = entry?.reps === 0 ? 3 : baseS * 2.2 + 1;
  const d = Math.max(1, Math.round(rawDays * drFactor));
  return { nextDays: d, label: `${d} 天後`, newStability: Math.max(2, d * 1.05) };
}
function getParentCluster(key, entry) {
  if (!entry) return key;
  return entry.sourceLemma || key;
}
function countDueActive() {
  return Object.values(state.vocab).filter(v => v.kind === "active" && (v.dueDays ?? 0) <= 0).length;
}
function countDueByKind(kind) {
  return Object.values(state.vocab).filter(v => v.kind === kind && (v.dueDays ?? 0) <= 0).length;
}
function pickRoundBatch(maxCount, excludeSet = new Set(), usedClusters = new Set()) {
  // Descending Retrievability approximation: higher stability / learning due cards first, then unknown
  const activePool = Object.entries(state.vocab)
    .filter(([k, v]) => !excludeSet.has(k) && v.kind === "active" && (v.dueDays ?? 0) <= 0)
    .sort((a, b) => (b[1].stability || 0) - (a[1].stability || 0))
    .map(([k]) => k);
  const auxPool = Object.entries(state.vocab)
    .filter(([k, v]) => {
      if (excludeSet.has(k) || (v.dueDays ?? 0) > 0) return false;
      if (v.kind === "pos" && state.quiz.includePos) return true;
      if (v.kind === "rel" && state.quiz.includeRel) return true;
      return false;
    })
    .map(([k]) => k);

  const chosen = [];
  const chosenSet = new Set(excludeSet);
  const clusters = new Set(usedClusters);

  // Reserve up to 5 slots for aux when checked, or fill all with active first
  const wantAux = auxPool.length > 0 ? Math.min(5, auxPool.length) : 0;
  const targetActive = Math.max(0, maxCount - wantAux);

  for (const k of activePool) {
    if (chosen.length >= targetActive) break;
    const c = getParentCluster(k, state.vocab[k]);
    if (clusters.has(c)) continue;
    chosen.push(k); chosenSet.add(k); clusters.add(c);
  }
  let auxAdded = 0;
  for (const k of auxPool) {
    if (chosen.length >= maxCount) break;
    if (auxAdded >= 5 && activePool.some(ak => !chosenSet.has(ak))) break;
    const c = getParentCluster(k, state.vocab[k]);
    if (clusters.has(c)) continue;
    chosen.push(k); chosenSet.add(k); clusters.add(c); auxAdded += 1;
  }
  for (const k of activePool) {
    if (chosen.length >= maxCount || chosenSet.has(k)) continue;
    chosen.push(k); chosenSet.add(k);
  }
  return chosen;
}
function startFreshQuiz() {
  const batch = pickRoundBatch(state.quiz.roundCap);
  state.quiz.roundNumber = 1;
  state.quiz.roundAnswered = 0;
  state.quiz.roundCounts = { again: 0, good: 0 };
  state.quiz.roundUnknownKeys = [];
  state.quiz.allUnknownKeys = [];
  state.quiz.recentAnchorKeys = [];
  state.quiz.queue = batch;
  state.quiz.currentKey = batch[0] || null;
  state.quiz.flipped = false;
  state.quiz.showHint = false;
  state.quiz.stage = batch.length > 0 ? "card" : "done";
  renderAll();
}
function startNextRound() {
  const carryUnknowns = [...state.quiz.roundUnknownKeys]
    .sort((a, b) => (state.vocab[b]?.difficulty || 5) - (state.vocab[a]?.difficulty || 5))
    .slice(0, 5);
  const carrySet = new Set(carryUnknowns);
  const usedClusters = new Set(carryUnknowns.map(k => getParentCluster(k, state.vocab[k])));
  const needFresh = state.quiz.roundCap - carryUnknowns.length;
  const freshDue = pickRoundBatch(needFresh, carrySet, usedClusters);
  let nextQueue = [...freshDue];
  carryUnknowns.forEach((k, idx) => {
    const pos = Math.min(nextQueue.length, Math.floor((idx + 1) * (nextQueue.length / (carryUnknowns.length + 1))) + idx);
    nextQueue.splice(pos, 0, k);
  });
  if (nextQueue.length === 0) { state.quiz.stage = "done"; renderAll(); return; }
  state.quiz.roundNumber += 1;
  state.quiz.roundAnswered = 0;
  state.quiz.roundCounts = { again: 0, good: 0 };
  state.quiz.roundUnknownKeys = [];
  state.quiz.queue = nextQueue;
  state.quiz.currentKey = nextQueue[0];
  state.quiz.flipped = false;
  state.quiz.showHint = false;
  state.quiz.stage = "card";
  showToast(`進入第 ${state.quiz.roundNumber} 輪：${freshDue.length} 題新到期＋${carryUnknowns.length} 題上輪不會`);
  renderAll();
}
function startWrapupMode() {
  const unknowns = [...new Set(state.quiz.allUnknownKeys)];
  if (unknowns.length === 0) { state.quiz.stage = "done"; renderAll(); return; }
  const anchors = state.quiz.recentAnchorKeys.filter(k => !unknowns.includes(k));
  const wrapQueue = [];
  let anchorIdx = 0;
  unknowns.forEach((k, idx) => {
    wrapQueue.push({ key: k, isAnchor: false });
    if ((idx + 1) % 2 === 0 && anchors[anchorIdx]) {
      wrapQueue.push({ key: anchors[anchorIdx++], isAnchor: true });
    }
  });
  state.quiz.queue = wrapQueue;
  state.quiz.currentKey = wrapQueue[0];
  state.quiz.flipped = false;
  state.quiz.showHint = false;
  state.quiz.stage = "wrapup";
  showToast(`進入錯題收尾模式：重考 ${unknowns.length} 個不會單字（穿插 ${anchorIdx} 個熟詞緩衝）`);
  renderAll();
}
function fastForwardToCard20() {
  if (state.quiz.stage !== "card") return;
  while (state.quiz.queue.length > 1) {
    const k = state.quiz.queue.shift();
    const sim = state.quiz.roundAnswered % 4 === 0 ? "again" : "good";
    recordCardOutcome(k, sim, false, true);
  }
  state.quiz.currentKey = state.quiz.queue[0] || null;
  state.quiz.flipped = false;
  state.quiz.showHint = false;
  showToast("已快轉至本輪最後 1 題，評分後即可查看 20 題結算畫面");
  renderAll();
}
function stepFamiliarity(currentKind, currentFam, rating, failedToday) {
  if (currentKind === "pos" || currentKind === "rel") {
    return rating === "again" ? "unknown" : "learning";
  }
  if (rating === "again") {
    if (currentFam === "mastered") return "learning";
    return "unknown";
  }
  // rating === "good"
  if (failedToday) return currentFam === "mastered" ? "mastered" : "learning";
  if (currentFam === "unknown") return "learning";
  return "mastered";
}
function recordCardOutcome(key, rating, isAnchor = false, silent = false) {
  const entry = state.vocab[key];
  if (!entry) return;
  const wasAux = entry.kind === "pos" || entry.kind === "rel";
  if (isAnchor && rating === "good") {
    state.quiz.totalReviewedToday += 1;
    if (!silent) showToast(`熟詞陪考通過（不重複更動 FSRS 排程）`);
    return;
  }
  const failedBeforeToday = state.quiz.failedTodayKeys.has(key);
  if (rating === "again") state.quiz.failedTodayKeys.add(key);
  const prev = computeFsrsPreview(key, entry, rating);
  const nextFam = stepFamiliarity(entry.kind, entry.fam || "unknown", rating, failedBeforeToday);
  state.vocab[key] = {
    kind: "active",
    fam: nextFam,
    dueDays: rating === "again" ? 0 : prev.nextDays,
    stability: prev.newStability,
    difficulty: rating === "again" ? Math.min(10, (entry.difficulty || 5.5) + 0.6) : Math.max(1, (entry.difficulty || 5.5) - 0.15),
    reps: (entry.reps || 0) + 1
  };
  state.quiz.totalReviewedToday += 1;
  if (state.quiz.stage === "card") {
    state.quiz.roundAnswered += 1;
    state.quiz.roundCounts[rating] += 1;
    if (rating === "again") {
      if (!state.quiz.roundUnknownKeys.includes(key)) state.quiz.roundUnknownKeys.push(key);
      if (!state.quiz.allUnknownKeys.includes(key)) state.quiz.allUnknownKeys.push(key);
    } else {
      state.quiz.allUnknownKeys = state.quiz.allUnknownKeys.filter(x => x !== key);
      if (!state.quiz.recentAnchorKeys.includes(key)) state.quiz.recentAnchorKeys.unshift(key);
    }
  } else if (state.quiz.stage === "wrapup") {
    if (rating === "again") {
      state.quiz.queue.push({ key, isAnchor: false });
    } else {
      state.quiz.allUnknownKeys = state.quiz.allUnknownKeys.filter(x => x !== key);
    }
  }
  if (!silent) {
    const famLabel = { unknown: "不會", learning: "不熟", mastered: "已掌握" }[nextFam];
    showToast(wasAux ? `「${key}」轉為主動單字（${famLabel} · ${prev.label}）` : `已評「${rating === "again" ? "不會" : "會"}」→ 單字庫：${famLabel}（${prev.label}）`);
  }
}
function rateQuizCard(rating) {
  const cur = state.quiz.currentKey;
  if (!cur) return;
  const key = typeof cur === "string" ? cur : cur.key;
  const isAnchor = typeof cur === "object" && !!cur.isAnchor;
  state.quiz.queue.shift();
  recordCardOutcome(key, rating, isAnchor, false);
  state.quiz.flipped = false;
  state.quiz.showHint = false;
  if (state.quiz.queue.length > 0) {
    state.quiz.currentKey = state.quiz.queue[0];
  } else if (state.quiz.stage === "card") {
    state.quiz.currentKey = null;
    state.quiz.stage = "checkpoint";
  } else if (state.quiz.stage === "wrapup") {
    state.quiz.currentKey = null;
    state.quiz.stage = "done";
  }
  renderAll();
}
function applyManualFamiliarity(lemma, fam) {
  const low = lemma.toLowerCase();
  const existing = state.vocab[low];
  const wasNew = !existing || existing.kind !== "active";
  const dueMap = { unknown: 0, learning: 1, mastered: 30 };
  const stabMap = { unknown: 0.8, learning: 3.0, mastered: 32.0 };
  state.vocab[low] = { kind: "active", fam, dueDays: dueMap[fam], stability: stabMap[fam], difficulty: existing?.difficulty || 5.6, reps: (existing?.reps || 0) + 1 };
  if (wasNew) {
    const d = getDictEntry(low);
    (d.relations.pos || []).forEach(w => { if (!state.vocab[w]) state.vocab[w] = { kind: "pos", sourceLemma: low, relType: "其他詞性", dueDays: 0, stability: 0, difficulty: 5.5, reps: 0 }; });
    [...(d.relations.synonym || []).slice(0, 3), ...(d.relations.lookalike || []).slice(0, 3)].forEach(w => {
      if (!state.vocab[w]) state.vocab[w] = { kind: "rel", sourceLemma: low, relType: "關聯字", dueDays: 0, stability: 0, difficulty: 5.5, reps: 0 };
    });
  }
}
function findSourceSentence(lemma) {
  const low = lemma.toLowerCase();
  for (const art of state.articles) {
    for (const u of flattenFocusUnits(art)) {
      const plain = u.en.replace(/\[([^\]]+)\]\([^)]+\)/g, "$1").replace(/`[^`]+`|\$[^$]+\$/g, "");
      const words = plain.match(/[A-Za-z]+(?:-[A-Za-z]+)*/g) || [];
      const hit = words.find(w => { const r = resolveWord(w); return r && r.lemma === low; });
      if (hit) return { articleTitle: art.title, en: plain, hit };
    }
  }
  return null;
}
function renderRichSentenceHTML(text, selectedKey) {
  const tokenRegex = /(\[[^\]]+\]\([^)]+\)|`[^`]+`|\$[^$]+\$)/g;
  return text.split(tokenRegex).map(segment => {
    if (!segment) return "";
    const mdLink = segment.match(/^\[([^\]]+)\]\(([^)]+)\)$/);
    if (mdLink) return `<button type="button" class="inline-link" data-external-link="${escapeAttr(mdLink[2])}">${escapeHtml(mdLink[1])}</button>`;
    if (/^`[^`]+`$/.test(segment)) return `<code class="inline-code">${escapeHtml(segment.slice(1, -1))}</code>`;
    if (/^\$[^$]+\$$/.test(segment)) return `<span class="inline-math">${escapeHtml(segment.slice(1, -1).replace("\\sqrt{d_k}", "√dₖ").replace("d_k", "dₖ"))}</span>`;
    return segment.split(/([A-Za-z]+(?:-[A-Za-z]+)*)/g).map(w => {
      if (!/^[A-Za-z]+(?:-[A-Za-z]+)*$/.test(w)) return escapeHtml(w);
      const r = resolveWord(w);
      const hl = getHighlightClass(w);
      const sel = selectedKey && r && r.key === selectedKey ? " is-selected" : "";
      return `<span class="word-token ${hl}${sel}" data-word="${escapeAttr(w)}">${escapeHtml(w)}</span>`;
    }).join("");
  }).join("");
}
function escapeHtml(s) { return String(s).replace(/[&<>"']/g, c => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c])); }
function escapeAttr(s) { return escapeHtml(s); }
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
      const rates = [0.72, 0.84, 0.96, 1.08, 1.22];
      u.lang = "en-US";
      u.rate = rates[state.speechRateStep] || 0.96;
      window.speechSynthesis.speak(u);
    }
  } catch (_) {}
}

function renderQuiz(container) {
  if (state.quiz.stage === "home") {
    const activeDue = countDueActive();
    const posDue = countDueByKind("pos");
    const relDue = countDueByKind("rel");
    const readyCount = pickRoundBatch(20).length;
    container.innerHTML = `
      <div class="quiz-page">
        <div class="quiz-home-card">
          <div>
            <h1 class="quiz-home-title">開始測驗吧！</h1>
            <p class="quiz-home-prompt" style="margin-top:10px;">包含以下非主動加入的嗎？</p>
          </div>

          <div class="quiz-home-options">
            <label class="quiz-option-row ${state.quiz.includePos ? "is-checked" : ""}">
              <span class="quiz-option-left">
                <input type="checkbox" id="quiz-inc-pos" ${state.quiz.includePos ? "checked" : ""} />
                <span class="status-dot dot-pos"></span>
                <span>包含其他詞性</span>
              </span>
              <span class="quiz-option-count tabular">${posDue} 詞待學</span>
            </label>

            <label class="quiz-option-row ${state.quiz.includeRel ? "is-checked" : ""}">
              <span class="quiz-option-left">
                <input type="checkbox" id="quiz-inc-rel" ${state.quiz.includeRel ? "checked" : ""} />
                <span class="status-dot dot-rel"></span>
                <span>關聯字</span>
              </span>
              <span class="quiz-option-count tabular">${relDue} 詞待學</span>
            </label>
          </div>

          <div class="quiz-home-meta">
            <span>${readyCount > 0 ? `到期主動單字 ${activeDue} 題（延伸詞每輪最多混入 5 題）` : "今日待複習已完成"}</span>
            <span class="tabular" style="font-weight:600;color:var(--ink-primary);">${readyCount > 0 ? `本輪 ${readyCount} 題` : "0 題到期"}</span>
          </div>

          ${readyCount > 0 ? `
            <button class="btn-primary" id="btn-start-quiz" style="width:100%;padding:12px;font-size:15px;">開始測驗</button>
          ` : `
            <button class="btn-secondary" id="btn-start-early-quiz" style="width:100%;padding:12px;font-size:15px;">提前複習（從最近快到期的單字抽 20 題）</button>
          `}
        </div>
      </div>
    `;
    return;
  }

  if (state.quiz.stage === "checkpoint") {
    const carryCount = Math.min(5, state.quiz.roundUnknownKeys.length);
    const carrySet = new Set(state.quiz.roundUnknownKeys.slice(0, 5));
    const nextFreshPlan = pickRoundBatch(state.quiz.roundCap - carryCount, carrySet).length;
    const totalWrongAccum = state.quiz.allUnknownKeys.length;
    container.innerHTML = `
      <div class="quiz-page">
        <div class="quiz-stage-wrap">
          <div class="quiz-stage-top">
            <button class="quiz-back-btn" data-quiz-home>← 返回測驗首頁</button>
            <span class="tabular">已完成第 ${state.quiz.roundNumber} 輪 · 今日累計 ${state.quiz.totalReviewedToday} 題</span>
          </div>
          <div class="quiz-a-card" style="align-items:center;justify-content:center;text-align:center;gap:18px;">
            <h2 style="margin:0;font-family:var(--font-serif);font-size:30px;line-height:1.3;">恭喜，完成 ${state.quiz.roundAnswered} 題了！<br/>還有力氣繼續嗎？</h2>
            <div class="quiz-checkpoint-stats tabular">
              <span><span class="status-dot dot-unknown" style="margin-right:6px;"></span>不會 ${state.quiz.roundCounts.again}</span>
              <span><span class="status-dot dot-mastered" style="margin-right:6px;"></span>會 ${state.quiz.roundCounts.good}</span>
            </div>
            <p style="margin:0;font-size:14px;color:var(--ink-secondary);max-width:44ch;">
              繼續下一輪會抽取下 ${nextFreshPlan} 個進入複習週期的單字${carryCount > 0 ? `，並把上一輪「不會」的 ${carryCount} 個單字重新加入測驗` : ""}。
            </p>
            <div class="quiz-checkpoint-actions">
              <button class="btn-primary" data-quiz-continue style="width:100%;padding:12px;">繼續下一輪（${nextFreshPlan + carryCount} 題）</button>
              <button class="btn-secondary" data-quiz-stop-to-wrapup style="width:100%;padding:11px;">
                ${totalWrongAccum > 0 ? `先到這邊，進入錯題收尾（重考 ${totalWrongAccum} 個不會單字）` : "先到這邊，結束今天測驗"}
              </button>
            </div>
          </div>
        </div>
      </div>
    `;
    return;
  }

  if (state.quiz.stage === "done") {
    const moreDue = pickRoundBatch(20).length > 0;
    container.innerHTML = `
      <div class="quiz-page">
        <div class="quiz-stage-wrap">
          <div class="quiz-a-card" style="align-items:center;justify-content:center;text-align:center;gap:16px;">
            <h2 style="margin:0;font-family:var(--font-serif);font-size:32px;">今天辛苦了！</h2>
            <p style="margin:0;color:var(--ink-secondary);max-width:42ch;">
              本次共完成 ${state.quiz.totalReviewedToday} 次複習，所有待鞏固的錯題也已收尾完成。
            </p>
            <div style="display:flex;gap:10px;margin-top:8px;flex-wrap:wrap;justify-content:center;">
              <button class="btn-primary" id="btn-restart-quiz">${moreDue ? "再次測驗（開新一輪）" : "再次測驗（提前複習）"}</button>
              <button class="btn-secondary" data-quiz-home>回到測驗首頁</button>
              <button class="btn-secondary" data-nav="reader">回到閱讀</button>
            </div>
          </div>
        </div>
      </div>
    `;
    return;
  }

  const cur = state.quiz.currentKey;
  const key = typeof cur === "string" ? cur : cur?.key;
  const isAnchor = typeof cur === "object" && !!cur?.isAnchor;
  const entry = key ? state.vocab[key] : null;
  if (!key || !entry) { state.quiz.stage = "done"; renderQuiz(container); return; }
  const dict = getDictEntry(key);
  const source = findSourceSentence(key);
  const hintSentence = source ? source.en : (dict?.examples?.[0]?.en || "");
  const hintMeta = source ? `出處文章：${source.articleTitle}` : "離線詞典例句提示";
  const prevA = computeFsrsPreview(key, entry, "again");
  const prevG = isAnchor ? { label: "熟詞陪考（不變動排程）" } : computeFsrsPreview(key, entry, "good");
  const kindNote = entry.kind === "pos" ? `其他詞性 · 來自 ${entry.sourceLemma}（評分後轉為主動單字）`
    : entry.kind === "rel" ? `關聯字 · 來自 ${entry.sourceLemma}（評分後轉為主動單字）`
    : isAnchor ? `錯題收尾 · 熟詞穿插緩衝`
    : state.quiz.stage === "wrapup" ? `錯題收尾 · 重考前面答不會的單字`
    : `主動單字 · 目前階級：${{ unknown: "不會", learning: "不熟", mastered: "已掌握" }[entry.fam]}`;
  const highlightedHint = hintSentence.replace(new RegExp(`\\b(${key}[a-z]*)\\b`, "i"), "<mark>$1</mark>");
  const progressText = state.quiz.stage === "wrapup"
    ? `錯題收尾 · 剩餘 ${state.quiz.queue.length} 題`
    : `第 ${state.quiz.roundNumber} 輪 · 第 ${state.quiz.roundAnswered + 1} / ${state.quiz.roundAnswered + state.quiz.queue.length} 題`;

  container.innerHTML = `
    <div class="quiz-page">
      <div class="quiz-stage-wrap">
        <div class="quiz-stage-top">
          <button class="quiz-back-btn" data-quiz-home>← 返回測驗首頁</button>
          <div class="quiz-stage-right">
            <span class="tabular">${progressText}</span>
            ${state.quiz.stage === "card" && state.quiz.queue.length > 1 ? `<button class="quiz-fastfwd-btn" data-quiz-fastfwd title="原型輔助：跳到本輪最後一題">快轉至第 ${state.quiz.roundAnswered + state.quiz.queue.length} 題</button>` : ""}
          </div>
        </div>
        <div class="quiz-a-card">
          <div>
            <div style="display:flex;align-items:center;justify-content:space-between;gap:12px;">
              <span style="font-size:13px;color:var(--ink-muted);">${escapeHtml(kindNote)}</span>
              <button class="icon-btn" data-speak-word="${escapeAttr(key)}" title="發音"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><polygon points="11 5 6 9 2 9 2 15 6 15 11 19 11 5"/><path d="M15.54 8.46a5 5 0 0 1 0 7.07"/></svg></button>
            </div>
            <div style="margin-top:16px;">
              <h2 class="quiz-a-word">${escapeHtml(key)}</h2>
              <div class="lookup-ipa" style="margin-top:6px;">${escapeHtml(dict.ipa)}</div>
            </div>
            ${!state.quiz.flipped ? `
              <div style="margin-top:22px;">
                <button class="btn-secondary" data-quiz-toggle-hint>${state.quiz.showHint ? "隱藏例句提示（E）" : "顯示文章原句提示（E）"}</button>
                ${state.quiz.showHint
                  ? `<div class="quiz-hint-box" style="margin-top:12px;">${highlightedHint}<div style="font-family:var(--font-sans);font-size:12.5px;color:var(--ink-muted);margin-top:6px;">${escapeHtml(hintMeta)}</div></div>`
                  : ""}
              </div>
            ` : `
              <div class="quiz-answer-divider"></div>
              <div>
                ${dict.defs.map(d => `<div class="def-item"><span class="def-pos">${escapeHtml(d.pos)}</span><span>${escapeHtml(d.zh)}</span></div>`).join("")}
                ${state.showEnglishDefinitions ? `<div style="font-size:13.5px;color:var(--ink-muted);margin-top:4px;">${escapeHtml(dict.defs[0].en || "")}</div>` : ""}
                <div class="example-list">${dict.examples.map(ex => `<div class="example-item"><div class="example-en">${escapeHtml(ex.en)}</div><div class="example-zh">${escapeHtml(ex.zh)}</div></div>`).join("")}</div>
              </div>
            `}
          </div>
          <div style="margin-top:28px;display:flex;flex-direction:column;gap:10px;">
            ${!state.quiz.flipped ? `
              <button class="btn-secondary" data-quiz-flip style="width:100%;padding:10px;">顯示答案（Space）</button>
            ` : ""}
            <div class="quiz-rating-row">
              <button class="rate-btn" data-quiz-rate="again"><span class="rate-title" style="color:var(--hl-unknown-dot);"><span class="kbd">1</span> 不會</span><span class="rate-sub">${prevA.label}</span></button>
              <button class="rate-btn" data-quiz-rate="good"><span class="rate-title" style="color:var(--hl-mastered-dot);"><span class="kbd">2</span> 會</span><span class="rate-sub">${prevG.label}</span></button>
            </div>
          </div>
        </div>
      </div>
    </div>
  `;
}

function renderLookupInnerHTML() {
  const top = state.lookup.stack[state.lookup.stack.length - 1];
  if (!top) return "";
  const entry = state.vocab[top.key];
  const dict = getDictEntry(top.lemma);
  const isActive = entry && entry.kind === "active";
  const subnote = entry?.kind === "pos" ? `其他詞性（紫）· 來自 ${entry.sourceLemma}` : entry?.kind === "rel" ? `關聯字（粉）· 來自 ${entry.sourceLemma}` : top.inflectionNote ? `原文 ${top.surface} · ${dict.lemma} 的${top.inflectionNote}` : "";
  const controlHTML = isActive ? `<div class="seg-control"><button class="seg-opt ${entry.fam === "unknown" ? "is-selected" : ""}" data-set-fam="unknown">1 不會</button><button class="seg-opt ${entry.fam === "learning" ? "is-selected" : ""}" data-set-fam="learning">2 不熟</button><button class="seg-opt ${entry.fam === "mastered" ? "is-selected" : ""}" data-set-fam="mastered">3 已掌握</button></div>` : `<button class="btn-primary" data-add-vocab>＋ 加入單字庫</button>`;
  const renderRelChips = (arr) => (arr || []).map(w => {
    const m = REL_META[w] || (DICT[w] ? { zh: DICT[w].defs[0].zh.slice(0, 6), pos: DICT[w].defs[0].pos } : { zh: "相關詞", pos: "詞" });
    return `<button class="rel-link-btn" data-ex-word="${escapeAttr(w)}"><span class="rel-en">${escapeHtml(w)}</span><span class="rel-zh">${escapeHtml(m.zh)}</span><span class="rel-pos">${escapeHtml(m.pos)}</span></button>`;
  }).join("");
  return `
    <div class="lookup-head">
      <div class="lookup-head-left">
        <div>
          <div class="lookup-word-line"><span class="lookup-word">${escapeHtml(dict.lemma)}</span><button class="icon-btn" data-speak-word="${escapeAttr(dict.lemma)}" title="發音"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><polygon points="11 5 6 9 2 9 2 15 6 15 11 19 11 5"/><path d="M15.54 8.46a5 5 0 0 1 0 7.07"/></svg></button></div>
          <div class="lookup-ipa">${escapeHtml(dict.ipa)}</div>
          ${subnote ? `<div class="lookup-subnote">${escapeHtml(subnote)}</div>` : ""}
          <div class="lookup-key-hint">快捷鍵：<span class="kbd">0</span> 移除 <span class="kbd">1</span> 不會 <span class="kbd">2</span> 不熟 <span class="kbd">3</span> 已掌握</div>
        </div>
        ${controlHTML}
      </div>
      <div class="lookup-head-tools"><button class="icon-btn" data-close-lookup title="關閉（Esc）"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><line x1="18" y1="6" x2="6" y2="18"/><line x1="6" y1="6" x2="18" y2="18"/></svg></button></div>
    </div>
    <div class="lookup-body-grid">
      <div>
        ${dict.defs.map(d => `<div class="def-item"><span class="def-pos">${escapeHtml(d.pos)}</span><span>${escapeHtml(d.zh)}</span></div>`).join("")}
        ${state.showEnglishDefinitions ? `<div style="font-size:13px;color:var(--ink-muted);margin-bottom:6px;">${escapeHtml(dict.defs[0].en || "")}</div>` : ""}
        <div class="example-list">${dict.examples.map(ex => `<div class="example-item"><div class="example-en">${escapeHtml(ex.en)}</div><div class="example-zh">${escapeHtml(ex.zh)}</div></div>`).join("")}</div>
      </div>
      <div class="lookup-side-col">
        <details class="lookup-details" open>
          <summary>其他詞性（紫）與關聯字（粉）</summary>
          ${dict.relations.pos?.length ? `<div class="rel-group"><div class="rel-group-label"><span class="status-dot dot-pos"></span>其他詞性</div><div class="rel-links">${renderRelChips(dict.relations.pos)}</div></div>` : ""}
          ${(dict.relations.synonym?.length || dict.relations.lookalike?.length) ? `<div class="rel-group"><div class="rel-group-label"><span class="status-dot dot-rel"></span>關聯字（語意相近／形似字）</div><div class="rel-links">${renderRelChips([...(dict.relations.synonym || []), ...(dict.relations.lookalike || [])])}</div></div>` : ""}
        </details>
      </div>
    </div>
  `;
}

function renderSentenceUnitHTML(article, unit, selectedKey) {
  const idx = unit.idx;
  const isFocused = idx === article.focusedIdx;
  const transOpen = state.openTranslations.has(`${article.id}:${idx}`);
  const inlineOpen = state.lookup.open && state.lookup.articleId === article.id && state.lookup.sentenceIdx === idx;
  const levelClass = unit.level === 1 ? "is-h1" : unit.level === 2 ? "is-h2" : unit.level === 3 ? "is-h3" : "";
  return `
    <div class="sentence-block ${levelClass} ${isFocused ? "is-focused" : ""}" data-sent-idx="${idx}">
      <div class="sentence-row">
        <div class="sentence-text">${renderRichSentenceHTML(unit.en, isFocused ? selectedKey : null)}</div>
        <div class="sentence-actions">
          <button class="sent-btn ${transOpen ? "is-active" : ""}" data-toggle-trans="${idx}" title="整句翻譯（T）"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><path d="m5 8 6 6"/><path d="m4 14 6-6 2-3"/><path d="M2 5h12"/><path d="m22 22-5-10-5 10"/><path d="M14 18h6"/></svg></button>
          <button class="sent-btn" data-speak-sent="${idx}" title="朗讀整句（R）"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><polygon points="11 5 6 9 2 9 2 15 6 15 11 19 11 5"/><path d="M15.54 8.46a5 5 0 0 1 0 7.07"/></svg></button>
        </div>
      </div>
      <div class="translation-wrap ${transOpen ? "is-open" : ""}"><div class="translation-inner"><div class="translation-text">${escapeHtml(unit.zh)}</div></div></div>
      <div class="inline-lookup-wrap ${inlineOpen ? "is-open" : ""}"><div class="inline-lookup-inner"><div class="inline-lookup-surface">${inlineOpen ? renderLookupInnerHTML() : ""}</div></div></div>
    </div>
  `;
}

function renderMermaidSVG() {
  return `<svg viewBox="0 0 680 118" style="width:100%;max-width:620px;height:auto;" aria-label="Mermaid 匯入流程圖"><defs><marker id="arr" viewBox="0 0 10 10" refX="8" refY="5" markerWidth="6" markerHeight="6" orient="auto-start-reverse"><path d="M 0 1 L 10 5 L 0 9 z" fill="currentColor" opacity="0.55" /></marker></defs><g fill="none" stroke="currentColor" stroke-opacity="0.35" stroke-width="1.5"><rect x="16" y="34" width="146" height="48" rx="8" fill="var(--bg-surface-soft)" /><rect x="218" y="34" width="184" height="48" rx="8" fill="var(--accent-soft)" stroke="var(--accent)" stroke-opacity="0.7" /><rect x="458" y="34" width="204" height="48" rx="8" fill="var(--bg-surface-soft)" /><line x1="162" y1="58" x2="212" y2="58" marker-end="url(#arr)" /><line x1="402" y1="58" x2="452" y2="58" marker-end="url(#arr)" /></g><g font-size="13" font-weight="500" fill="var(--ink-primary)" text-anchor="middle"><text x="89" y="63">HTML / X / MD</text><text x="310" y="63" fill="var(--accent)">統一結構化區塊</text><text x="560" y="63">逐句聚焦＋離線渲染</text></g></svg>`;
}

function renderCachedFigureSVG() {
  return `<svg viewBox="0 0 520 132" style="width:520px;max-width:100%;height:auto;" aria-label="注意力權重分布示意圖"><g font-family="monospace" font-size="12" fill="var(--ink-muted)"><text x="4" y="24">Query</text><text x="92" y="18">The</text><text x="166" y="18">model</text><text x="248" y="18">adapts</text><text x="342" y="18">smoothly</text></g><g><rect x="84" y="32" width="66" height="34" rx="5" fill="var(--accent)" opacity="0.18" /><rect x="160" y="32" width="66" height="34" rx="5" fill="var(--accent)" opacity="0.72" /><rect x="236" y="32" width="84" height="34" rx="5" fill="var(--accent)" opacity="0.92" /><rect x="330" y="32" width="86" height="34" rx="5" fill="var(--accent)" opacity="0.34" /><rect x="84" y="76" width="66" height="34" rx="5" fill="var(--hl-pos-dot)" opacity="0.20" /><rect x="160" y="76" width="66" height="34" rx="5" fill="var(--hl-pos-dot)" opacity="0.38" /><rect x="236" y="76" width="84" height="34" rx="5" fill="var(--hl-pos-dot)" opacity="0.78" /><rect x="330" y="76" width="86" height="34" rx="5" fill="var(--hl-pos-dot)" opacity="0.52" /></g><g font-size="12" fill="var(--ink-secondary)"><text x="4" y="54">Head 1</text><text x="4" y="98">Head 2</text></g></svg>`;
}

function renderReader(container, options = {}) {
  const article = getArticle(state.currentArticleId);
  const units = flattenFocusUnits(article);
  const pct = getArticleProgressPct(article);
  const selectedKey = state.lookup.open && state.lookup.stack.length > 0 ? state.lookup.stack[0].key : null;
  let cursor = 1;
  const bodyHTML = article.blocks.map(blk => {
    if (blk.type === "heading") return blk.sentences.map(() => renderSentenceUnitHTML(article, units[cursor++], selectedKey)).join("");
    if (blk.type === "paragraph") return `<div class="paragraph-group">${blk.sentences.map(() => renderSentenceUnitHTML(article, units[cursor++], selectedKey)).join("")}</div>`;
    if (blk.type === "codeBlock") return `<div class="visual-block"><div class="visual-block-header"><span>程式碼區塊 · ${escapeHtml(blk.lang)}</span><span>方向鍵自動跳過</span></div><pre class="code-block-pre"><code>${escapeHtml(blk.code)}</code></pre></div>`;
    if (blk.type === "mathBlock") return `<div class="visual-block"><div class="visual-block-header"><span>${escapeHtml(blk.label)}</span><span>方向鍵自動跳過</span></div><div class="math-block-body">${blk.html}</div></div>`;
    if (blk.type === "mermaidBlock") return `<div class="visual-block"><div class="visual-block-header"><span>${escapeHtml(blk.label)}</span><span>隨主題自動變色</span></div><div class="figure-block-body">${renderMermaidSVG()}<div class="figure-caption">${escapeHtml(blk.caption)}</div></div></div>`;
    if (blk.type === "imageBlock") return `<figure class="article-figure">${renderCachedFigureSVG()}<figcaption class="article-figure-caption">${escapeHtml(blk.caption)}</figcaption></figure>`;
    if (blk.type === "linkBlock") return `<div class="standalone-url-block"><button type="button" class="standalone-url-link" data-external-link="${escapeAttr(blk.url)}">${escapeHtml(blk.url)}</button><span class="standalone-url-hint">純網址行 · 點擊開啟／方向鍵跳過</span></div>`;
    return "";
  }).join("");

  container.innerHTML = `
    <div class="reader-shell">
      <header class="reader-topbar">
        <div class="topbar-left">
          <button class="icon-btn" id="btn-back-library" title="返回文章庫"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><line x1="19" y1="12" x2="5" y2="12"/><polyline points="12 19 5 12 12 5"/></svg></button>
          <button class="icon-btn ${state.sidebarCollapsed ? "is-active" : ""}" id="btn-toggle-sidebar" title="收合／展開左側欄"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><rect x="3" y="3" width="18" height="18" rx="2"/><line x1="9" y1="3" x2="9" y2="21"/></svg></button>
          <div class="topbar-title">${escapeHtml(article.title)}</div>
        </div>
        <div class="topbar-right">
          ${article.sourceUrl ? `<button type="button" class="origin-link-btn" data-external-link="${escapeAttr(article.sourceUrl)}"><span>開啟原網頁</span><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M18 13v6a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2h6"/><polyline points="15 3 21 3 21 9"/><line x1="10" y1="14" x2="21" y2="3"/></svg></button>` : ""}
          <div class="topbar-progress"><div class="progress-track"><div class="progress-fill" style="width:${pct}%"></div></div><span class="progress-pct tabular">${pct}%</span></div>
        </div>
      </header>
      <div class="reader-scroll"><article class="reader-column">${renderSentenceUnitHTML(article, units[0], selectedKey)}${bodyHTML}</article></div>
    </div>
  `;
  if (options.scrollToFocus) {
    requestAnimationFrame(() => { const el = container.querySelector(".sentence-block.is-focused"); if (el) el.scrollIntoView({ behavior: "smooth", block: "center" }); });
  }
}

function renderArticles(container) {
  const rows = state.articles.map(art => {
    const units = flattenFocusUnits(art).slice(1);
    const preview = units.slice(0, 2).map(u => u.en).join(" ");
    const pct = getArticleProgressPct(art);
    return `<div class="article-row" data-open-article="${escapeAttr(art.id)}"><div style="flex:1;min-width:0;"><h2 class="article-row-title">${escapeHtml(art.title)}</h2><p class="article-row-preview">${escapeHtml(preview)}</p><div class="article-row-meta"><span>${escapeHtml(art.sourceLabel || "貼文字")}</span><span>${escapeHtml(art.addedAt)}</span><div style="display:inline-flex;align-items:center;gap:8px;"><div class="progress-track" style="width:68px;"><div class="progress-fill" style="width:${pct}%"></div></div><span class="tabular">${pct}%</span></div></div></div></div>`;
  }).join("");
  container.innerHTML = `<div class="page-scroll"><div class="page-inner"><div class="page-header"><h1 class="page-title">文章庫</h1><button class="btn-primary" id="btn-open-add-modal">＋ 新增文章</button></div><div class="article-list">${rows}</div></div></div>`;
}

function renderVocab(container) {
  const entries = Object.entries(state.vocab).filter(([, v]) => v.kind !== "ignored");
  const counts = {
    all: entries.length,
    unknown: entries.filter(([, v]) => v.kind === "active" && v.fam === "unknown").length,
    learning: entries.filter(([, v]) => v.kind === "active" && v.fam === "learning").length,
    mastered: entries.filter(([, v]) => v.kind === "active" && v.fam === "mastered").length,
    pos: entries.filter(([, v]) => v.kind === "pos").length,
    rel: entries.filter(([, v]) => v.kind === "rel").length,
    proper: entries.filter(([, v]) => v.kind === "proper").length
  };
  const q = state.vocabSearch.trim().toLowerCase();
  const filtered = entries.filter(([k, v]) => {
    if (state.vocabFilter === "unknown" && !(v.kind === "active" && v.fam === "unknown")) return false;
    if (state.vocabFilter === "learning" && !(v.kind === "active" && v.fam === "learning")) return false;
    if (state.vocabFilter === "mastered" && !(v.kind === "active" && v.fam === "mastered")) return false;
    if (state.vocabFilter === "pos" && v.kind !== "pos") return false;
    if (state.vocabFilter === "rel" && v.kind !== "rel") return false;
    if (state.vocabFilter === "proper" && v.kind !== "proper") return false;
    if (!q) return true;
    return (v.kind === "proper" ? v.display : k).toLowerCase().includes(q);
  });
  if (filtered.length && !filtered.some(([k]) => k === state.vocabSelectedKey)) state.vocabSelectedKey = filtered[0][0];
  const filterMeta = [["all", "全部", null], ["unknown", "不會", "dot-unknown"], ["learning", "不熟", "dot-learning"], ["mastered", "已掌握", "dot-mastered"], ["pos", "其他詞性", "dot-pos"], ["rel", "關聯字", "dot-rel"], ["proper", "專有名詞", "dot-proper"]];
  const sel = state.vocab[state.vocabSelectedKey];
  let detailHTML = `<p style="color:var(--ink-muted);">點選左側任一詞條檢視詳情。</p>`;
  if (sel) {
    const isProper = sel.kind === "proper";
    const lemma = isProper ? sel.linkedLemma : state.vocabSelectedKey;
    const display = isProper ? sel.display : state.vocabSelectedKey;
    const dict = getDictEntry(lemma);
    const dotClass = sel.kind === "active" ? `dot-${sel.fam}` : `dot-${sel.kind}`;
    detailHTML = `
      <div>
        <div style="display:flex;align-items:center;gap:10px;"><span class="status-dot ${dotClass}" style="width:10px;height:10px;"></span><h2 style="margin:0;font-size:28px;">${escapeHtml(display)}</h2><button class="icon-btn" data-speak-word="${escapeAttr(display)}"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><polygon points="11 5 6 9 2 9 2 15 6 15 11 19 11 5"/><path d="M15.54 8.46a5 5 0 0 1 0 7.07"/></svg></button></div>
        <div class="lookup-ipa" style="margin-top:4px;">${escapeHtml(dict.ipa)} ${sel.kind === "active" ? `· FSRS 下次複習：${sel.dueDays <= 0 ? "今日到期" : sel.dueDays + " 天後"}` : sel.sourceLemma ? `· 來自 ${sel.sourceLemma}` : ""}</div>
        ${sel.kind === "active" ? `<div class="seg-control" style="margin-top:14px;"><button class="seg-opt ${sel.fam === "unknown" ? "is-selected" : ""}" data-vocab-fam="unknown">不會</button><button class="seg-opt ${sel.fam === "learning" ? "is-selected" : ""}" data-vocab-fam="learning">不熟</button><button class="seg-opt ${sel.fam === "mastered" ? "is-selected" : ""}" data-vocab-fam="mastered">已掌握</button></div>` : (sel.kind === "pos" || sel.kind === "rel") ? `<div style="margin-top:14px;"><button class="btn-primary" data-vocab-promote="${escapeAttr(state.vocabSelectedKey)}">＋ 轉為主動單字</button></div>` : ""}
        <div class="vocab-detail-grid">
          <div><h3 style="font-size:14px;color:var(--ink-secondary);margin:0 0 10px;">釋義與例句</h3>${dict.defs.map(d => `<div class="def-item"><span class="def-pos">${escapeHtml(d.pos)}</span><span>${escapeHtml(d.zh)}</span></div>`).join("")}<div class="example-list">${dict.examples.map(ex => `<div class="example-item"><div class="example-en">${escapeHtml(ex.en)}</div><div class="example-zh">${escapeHtml(ex.zh)}</div></div>`).join("")}</div></div>
          <div><h3 style="font-size:14px;color:var(--ink-secondary);margin:0 0 10px;">其他詞性（紫）與關聯字（粉）</h3>${dict.relations.pos?.length ? `<div class="rel-group"><div class="rel-group-label"><span class="status-dot dot-pos"></span>其他詞性</div><div class="rel-links">${dict.relations.pos.map(w => `<span class="rel-link-btn"><span class="rel-en">${escapeHtml(w)}</span><span class="rel-zh">${escapeHtml((REL_META[w]||{}).zh||"")}</span></span>`).join("")}</div></div>` : ""}${(dict.relations.synonym?.length || dict.relations.lookalike?.length) ? `<div class="rel-group"><div class="rel-group-label"><span class="status-dot dot-rel"></span>關聯字</div><div class="rel-links">${[...(dict.relations.synonym||[]), ...(dict.relations.lookalike||[])].map(w => `<span class="rel-link-btn"><span class="rel-en">${escapeHtml(w)}</span><span class="rel-zh">${escapeHtml((REL_META[w]||{}).zh||"")}</span></span>`).join("")}</div></div>` : ""}</div>
        </div>
      </div>
    `;
  }
  container.innerHTML = `
    <div class="vocab-split">
      <section class="vocab-left">
        <div class="vocab-left-head">
          <h1>單字庫</h1>
          <input class="text-input" id="vocab-search-input" type="search" value="${escapeAttr(state.vocabSearch)}" placeholder="搜尋英文詞條..." />
          <div class="vocab-filters">${filterMeta.map(([id, label, dot]) => `<button class="filter-tab ${state.vocabFilter === id ? "is-active" : ""}" data-vocab-filter="${id}">${dot ? `<span class="status-dot ${dot}"></span>` : ""}<span>${label}</span><span class="tabular" style="opacity:0.75;">${counts[id]}</span></button>`).join("")}</div>
        </div>
        <div class="vocab-list">${filtered.map(([k, v]) => { const dot = v.kind === "active" ? `dot-${v.fam}` : `dot-${v.kind}`; const disp = v.kind === "proper" ? v.display : k; const d = getDictEntry(v.kind === "proper" ? v.linkedLemma : k); return `<button class="vocab-row ${k === state.vocabSelectedKey ? "is-selected" : ""}" data-select-vocab="${escapeAttr(k)}"><span class="status-dot ${dot}"></span><div style="min-width:0;flex:1;"><div class="vocab-row-word">${escapeHtml(disp)}</div><div class="vocab-row-meaning">${escapeHtml(v.kind === "proper" ? v.note : d.defs[0].zh)}</div></div></button>`; }).join("")}</div>
      </section>
      <section class="vocab-right">${detailHTML}</section>
    </div>
  `;
}

function renderSettings(container) {
  const sizeLabels = ["小", "標準", "大", "特大"];
  const sizePts = [15, 17, 19, 21];
  const rateLabels = ["慢速", "稍慢", "標準", "稍快", "快速"];
  const drOptions = [[0.80, "輕鬆 (80%)"], [0.85, "標準 (85%)"], [0.90, "嚴格 (90%)"]];
  const licenses = [
    ["Kaikki.org (English Wiktionary)", "CC BY-SA 4.0", "核心英文詞條、IPA 音標、英文／繁體中文釋義、例句與片語。"],
    ["Kaikki.org (Chinese Wiktionary / 中文維基詞典)", "CC BY-SA 4.0", "英文詞條之台灣繁體中文釋義補齊來源。"],
    ["Open English Wordnet (OEWN)", "CC BY 4.0", "衍生詞性詞族與精選同義字關聯。"],
    ["Chinese Open Wordnet (omw-cmn)", "Princeton WordNet License", "開源中文詞網（透過 OEWN 跨語言同義詞集補齊台灣繁體中文釋義）。"],
    ["lemminflect", "MIT", "英文詞形變化表與原型反查索引。"],
    ["wordfreq", "Apache-2.0 / CC BY-SA 4.0", "英文詞頻分級與核心常用詞篩選。"],
    ["OpenCC", "Apache-2.0", "繁體中文與台灣常用詞彙轉換。"]
  ];
  container.innerHTML = `
    <div class="page-scroll"><div class="settings-inner">
      <h1 class="page-title">設定</h1>

      <div class="settings-group"><h2 class="settings-group-title">外觀與閱讀</h2><div class="settings-surface">
        <div class="settings-row">
          <div><div class="settings-row-label">外觀主題</div><div class="settings-row-desc">切換淺色、暖紙與深色底色，自動適配各類螢光筆、公式與圖表對比效果</div></div>
          <div class="seg-control"><button class="seg-opt ${state.theme === "light" ? "is-selected" : ""}" data-set-theme="light">淺色</button><button class="seg-opt ${state.theme === "paper" ? "is-selected" : ""}" data-set-theme="paper">暖紙</button><button class="seg-opt ${state.theme === "dark" ? "is-selected" : ""}" data-set-theme="dark">深色</button></div>
        </div>

        <div class="settings-row" style="flex-direction:column;align-items:stretch;gap:12px;">
          <div style="display:flex;align-items:center;justify-content:space-between;gap:16px;">
            <div><div class="settings-row-label">閱讀文字大小</div><div class="settings-row-desc">目前為「${sizeLabels[state.fontSizeStep]}」（${sizePts[state.fontSizeStep]} pt）</div></div>
            <div class="seg-control">${sizeLabels.map((l, i) => `<button class="seg-opt ${state.fontSizeStep === i ? "is-selected" : ""}" data-set-fontsize="${i}">${l}</button>`).join("")}</div>
          </div>
          <div style="padding:12px 14px;border-radius:8px;background:var(--bg-surface-soft);border:1px solid var(--border-hairline);">
            <div style="font-size:12px;color:var(--ink-muted);margin-bottom:4px;">即時字級預覽</div>
            <div style="font-family:var(--font-serif);font-size:${sizePts[state.fontSizeStep]}px;line-height:1.58;">Deep reading rewards patience: every clear sentence becomes a quiet anchor for lasting vocabulary.</div>
          </div>
        </div>

        <div class="settings-row">
          <div><div class="settings-row-label">朗讀速度</div><div class="settings-row-desc">套用於文章整句、查詞單字與單字庫例句朗讀（目前為「${rateLabels[state.speechRateStep]}」）</div></div>
          <div style="display:flex;align-items:center;gap:8px;flex-shrink:0;">
            <div class="seg-control">${rateLabels.map((l, i) => `<button class="seg-opt ${state.speechRateStep === i ? "is-selected" : ""}" data-set-speechrate="${i}">${l}</button>`).join("")}</div>
            <button class="btn-secondary" data-preview-speech style="padding:5px 10px;font-size:13px;">試聽</button>
          </div>
        </div>

        <div class="settings-row">
          <div><div class="settings-row-label">FSRS 測驗目標保留率</div><div class="settings-row-desc">預設 85% 最適合閱讀導向學習，可比 90% 減少約四分之一複習量</div></div>
          <div class="seg-control">${drOptions.map(([val, label]) => `<button class="seg-opt ${state.desiredRetention === val ? "is-selected" : ""}" data-set-dr="${val}">${label}</button>`).join("")}</div>
        </div>

        <div class="settings-row">
          <div><div class="settings-row-label">文章中顯示其他詞性與關聯字標記</div><div class="settings-row-desc">以柔和淡紫（其他詞性）與淡粉（關聯字）虛線底線提示系統自動連結的待學詞條</div></div>
          <label class="switch"><input type="checkbox" id="toggle-aux-hl" ${state.showAuxHighlight ? "checked" : ""} /><span class="switch-track"></span></label>
        </div>

        <div class="settings-row">
          <div><div class="settings-row-label">顯示單字英文釋義</div><div class="settings-row-desc">在查詞區、單字庫與字卡背面的中文釋義下方顯示英文釋義；若該詞性無中文仍會自動保留英文</div></div>
          <label class="switch"><input type="checkbox" id="toggle-en-def" ${state.showEnglishDefinitions ? "checked" : ""} /><span class="switch-track"></span></label>
        </div>
      </div></div>

      <div class="settings-group"><h2 class="settings-group-title">鍵盤快捷鍵參考</h2><div class="settings-surface"><div class="shortcut-grid">
        <div class="shortcut-item"><span>上一句聚焦句（未選字時亦可用 ←）</span><span><span class="kbd">↑</span> / <span class="kbd">←</span></span></div>
        <div class="shortcut-item"><span>下一句聚焦句（自動跳過視覺區塊）</span><span><span class="kbd">↓</span> / <span class="kbd">→</span></span></div>
        <div class="shortcut-item"><span>選字查詞時，向左／向右多包一字</span><span><span class="kbd">←</span> / <span class="kbd">→</span></span></div>
        <div class="shortcut-item"><span>展開／收合聚焦句整句中文翻譯</span><span><span class="kbd">T</span></span></div>
        <div class="shortcut-item"><span>展開／收合查詞區與單字庫例句翻譯</span><span><span class="kbd">⌘ + T</span></span></div>
        <div class="shortcut-item"><span>朗讀／停止目前聚焦句（或標題）</span><span><span class="kbd">R</span></span></div>
        <div class="shortcut-item"><span>朗讀／停止查詞區所選單字或片語</span><span><span class="kbd">⌘ + R</span></span></div>
        <div class="shortcut-item"><span>閱讀查詞：移除／不會／不熟／已掌握</span><span><span class="kbd">0</span> <span class="kbd">1</span> <span class="kbd">2</span> <span class="kbd">3</span></span></div>
        <div class="shortcut-item"><span>測驗：顯示答案／開關例句／不會／會</span><span><span class="kbd">Space</span> / <span class="kbd">E</span> / <span class="kbd">1</span> <span class="kbd">2</span></span></div>
        <div class="shortcut-item"><span>一次關閉查詞區、收合翻譯與彈窗</span><span><span class="kbd">Esc</span></span></div>
      </div></div></div>

      <div class="settings-group"><h2 class="settings-group-title">個人資料庫備份</h2><div class="settings-surface">
        <div class="settings-row">
          <div><div class="settings-row-label">本機 SQLite 資料庫</div><div class="settings-row-desc">文章、整句翻譯快取、單字庫、專有名詞筆記與偏好設定皆完整存於本機</div></div>
          <div style="display:flex;gap:8px;flex-shrink:0;">
            <button class="btn-secondary" data-backup-export style="padding:6px 12px;font-size:13px;">匯出備份</button>
            <button class="btn-secondary" data-backup-import style="padding:6px 12px;font-size:13px;">匯入還原</button>
          </div>
        </div>
      </div></div>

      <div class="settings-group"><h2 class="settings-group-title">開源詞典資料與授權鳴謝</h2><div class="settings-surface" style="padding:14px 18px;">
        <details class="lookup-details">
          <summary style="font-size:14px;color:var(--ink-primary);">開源詞典資料與授權鳴謝（7 項來源）</summary>
          <div style="margin-top:12px;display:flex;flex-direction:column;gap:10px;">
            ${licenses.map(([name, lic, note]) => `<div><div style="display:flex;align-items:center;gap:8px;"><strong style="font-size:13.5px;">${escapeHtml(name)}</strong><span style="font-size:11.5px;color:var(--accent);background:var(--accent-soft);padding:1px 6px;border-radius:4px;">${escapeHtml(lic)}</span></div><div style="font-size:12.5px;color:var(--ink-muted);margin-top:2px;">${escapeHtml(note)}</div></div>`).join("")}
          </div>
        </details>
      </div></div>
    </div></div>
  `;
}

function renderAll(options = {}) {
  const app = document.getElementById("app");
  document.documentElement.setAttribute("data-theme", state.theme);
  app.setAttribute("data-theme", state.theme);
  app.setAttribute("data-aux-hl", String(state.showAuxHighlight));
  const scales = [0.92, 1.0, 1.12, 1.24];
  document.documentElement.style.setProperty("--reader-scale", String(scales[state.fontSizeStep] || 1));
  document.getElementById("sidebar").classList.toggle("is-collapsed", state.sidebarCollapsed);
  document.querySelectorAll(".nav-item").forEach(btn => {
    const nav = btn.getAttribute("data-nav");
    const active = (nav === "articles" && (state.view === "articles" || state.view === "reader")) || nav === state.view;
    btn.classList.toggle("is-active", active);
  });
  document.getElementById("nav-articles-count").textContent = String(state.articles.length);
  document.getElementById("nav-vocab-count").textContent = String(Object.values(state.vocab).filter(v => v.kind !== "ignored").length);
  document.getElementById("nav-quiz-count").textContent = String(countDueActive());
  const main = document.getElementById("main-area");
  if (state.view === "quiz") renderQuiz(main);
  else if (state.view === "reader") renderReader(main, options);
  else if (state.view === "articles") renderArticles(main);
  else if (state.view === "vocab") renderVocab(main);
  else if (state.view === "settings") renderSettings(main);
}

document.addEventListener("click", (e) => {
  const t = e.target;
  const navBtn = t.closest("[data-nav]");
  if (navBtn) {
    state.view = navBtn.getAttribute("data-nav");
    if (state.view === "quiz" && state.quiz.stage === "done") state.quiz.stage = "home";
    renderAll({ scrollToFocus: state.view === "reader" });
    return;
  }
  if (t.closest("#btn-back-library")) { state.view = "articles"; renderAll(); return; }
  if (t.closest("#btn-toggle-sidebar")) { state.sidebarCollapsed = !state.sidebarCollapsed; renderAll(); return; }
  if (t.closest("#btn-start-quiz")) { startFreshQuiz(); return; }
  if (t.closest("#btn-restart-quiz")) {
    if (pickRoundBatch(20).length > 0) { startFreshQuiz(); return; }
    const earlyPool = Object.entries(state.vocab).filter(([, v]) => v.kind === "active").sort((a, b) => (a[1].dueDays ?? 0) - (b[1].dueDays ?? 0)).slice(0, state.quiz.roundCap).map(([k]) => k);
    if (!earlyPool.length) { showToast("目前單字庫還沒有主動單字"); return; }
    state.quiz.roundNumber = 1; state.quiz.roundAnswered = 0; state.quiz.roundCounts = { again: 0, good: 0 }; state.quiz.roundUnknownKeys = []; state.quiz.allUnknownKeys = []; state.quiz.recentAnchorKeys = []; state.quiz.queue = earlyPool; state.quiz.currentKey = earlyPool[0]; state.quiz.flipped = false; state.quiz.showHint = false; state.quiz.stage = "card";
    showToast(`已再次開始測驗（提前複習 ${earlyPool.length} 題）`); renderAll(); return;
  }
  if (t.closest("#btn-start-early-quiz")) {
    const earlyPool = Object.entries(state.vocab).filter(([, v]) => v.kind === "active").sort((a, b) => (a[1].dueDays ?? 0) - (b[1].dueDays ?? 0)).slice(0, state.quiz.roundCap).map(([k]) => k);
    if (!earlyPool.length) { showToast("目前單字庫還沒有主動單字"); return; }
    state.quiz.roundNumber = 1; state.quiz.roundAnswered = 0; state.quiz.roundCounts = { again: 0, good: 0 }; state.quiz.roundUnknownKeys = []; state.quiz.allUnknownKeys = []; state.quiz.recentAnchorKeys = []; state.quiz.queue = earlyPool; state.quiz.currentKey = earlyPool[0]; state.quiz.flipped = false; state.quiz.showHint = false; state.quiz.stage = "card";
    showToast(`已開啟提前複習（抽出最近快到期的 ${earlyPool.length} 題）`); renderAll(); return;
  }
  if (t.closest("[data-quiz-home]")) { state.quiz.stage = "home"; renderAll(); return; }
  if (t.closest("[data-quiz-fastfwd]")) { fastForwardToCard20(); return; }
  if (t.closest("[data-quiz-continue]")) { startNextRound(); return; }
  if (t.closest("[data-quiz-stop-to-wrapup]")) { startWrapupMode(); return; }
  if (t.closest("[data-quiz-toggle-hint]")) { state.quiz.showHint = !state.quiz.showHint; renderAll(); return; }
  if (t.closest("[data-quiz-flip]")) { state.quiz.flipped = true; renderAll(); return; }
  const rateBtn = t.closest("[data-quiz-rate]");
  if (rateBtn) { rateQuizCard(rateBtn.getAttribute("data-quiz-rate")); return; }
  const extLink = t.closest("[data-external-link]");
  if (extLink) { e.stopPropagation(); showToast("正式版將用瀏覽器開啟：" + extLink.getAttribute("data-external-link")); return; }
  if (t.closest("[data-close-lookup]")) { state.lookup.open = false; renderAll(); return; }
  if (t.closest("[data-add-vocab]")) { const top = state.lookup.stack[state.lookup.stack.length - 1]; applyManualFamiliarity(top.lemma, "unknown"); showToast(`已收錄「${top.lemma}」為不會，並建立紫／粉待學詞`); renderAll(); return; }
  const setFam = t.closest("[data-set-fam]");
  if (setFam) { const fam = setFam.getAttribute("data-set-fam"); const top = state.lookup.stack[state.lookup.stack.length - 1]; applyManualFamiliarity(top.lemma, fam); showToast(`已設為「${{ unknown: "不會", learning: "不熟", mastered: "已掌握" }[fam]}」並同步測驗排程`); renderAll(); return; }
  const exWord = t.closest("[data-ex-word]");
  if (exWord) { const r = resolveWord(exWord.getAttribute("data-ex-word")); if (r) { state.lookup.stack = [r]; renderAll(); } return; }
  const speakW = t.closest("[data-speak-word]");
  if (speakW) { speakText(speakW.getAttribute("data-speak-word")); return; }
  const toggleT = t.closest("[data-toggle-trans]");
  if (toggleT) { e.stopPropagation(); const k = `${state.currentArticleId}:${toggleT.getAttribute("data-toggle-trans")}`; if (state.openTranslations.has(k)) state.openTranslations.delete(k); else state.openTranslations.add(k); renderAll(); return; }
  const speakS = t.closest("[data-speak-sent]");
  if (speakS) { e.stopPropagation(); const art = getArticle(state.currentArticleId); const u = flattenFocusUnits(art)[Number(speakS.getAttribute("data-speak-sent"))]; if (u) speakText(u.en); return; }
  const wordTok = t.closest(".word-token");
  if (wordTok) { e.stopPropagation(); const idx = Number(wordTok.closest(".sentence-block").getAttribute("data-sent-idx")); const art = getArticle(state.currentArticleId); art.focusedIdx = idx; if (idx > art.maxReachedIdx) art.maxReachedIdx = idx; const r = resolveWord(wordTok.getAttribute("data-word")); if (r) { state.lookup = { open: true, articleId: art.id, sentenceIdx: idx, stack: [r] }; renderAll(); } return; }
  const sentBlk = t.closest(".sentence-block");
  if (sentBlk && !t.closest(".inline-lookup-surface")) { const idx = Number(sentBlk.getAttribute("data-sent-idx")); const art = getArticle(state.currentArticleId); art.focusedIdx = idx; if (idx > art.maxReachedIdx) art.maxReachedIdx = idx; state.lookup.open = false; renderAll({ scrollToFocus: true }); return; }
  const openArt = t.closest("[data-open-article]");
  if (openArt) { state.currentArticleId = openArt.getAttribute("data-open-article"); state.view = "reader"; state.lookup.open = false; renderAll({ scrollToFocus: true }); return; }
  if (t.closest("#btn-open-add-modal")) { document.getElementById("add-modal").classList.add("is-open"); return; }
  if (t.closest("#btn-cancel-modal") || t.closest("#btn-cancel-modal-url") || t.id === "add-modal") { document.getElementById("add-modal").classList.remove("is-open"); return; }
  const tabBtn = t.closest("[data-modal-tab]");
  if (tabBtn) { const tab = tabBtn.getAttribute("data-modal-tab"); state.modalTab = tab; document.querySelectorAll("[data-modal-tab]").forEach(b => b.classList.toggle("is-selected", b.getAttribute("data-modal-tab") === tab)); document.getElementById("modal-tab-text").style.display = tab === "text" ? "block" : "none"; document.getElementById("modal-tab-url").style.display = tab === "url" ? "block" : "none"; return; }
  const sampleUrlBtn = t.closest("[data-fill-sample-url]");
  if (sampleUrlBtn) { const kind = sampleUrlBtn.getAttribute("data-fill-sample-url"); document.getElementById("input-article-url").value = kind === "x" ? "x-post/sample/status/1901234567890" : "blog-sample/posts/2026-attention-blocks"; return; }
  if (t.closest("#btn-fetch-url")) {
    const rawUrl = document.getElementById("input-article-url").value.trim();
    if (!rawUrl) { showToast("請先貼上網址"); return; }
    const isX = /x-post|status/i.test(rawUrl);
    state.pendingUrlArticle = { title: isX ? "How Modern Reasoning Loops Adapt Under Constraints" : "Structured Rendering for Technical English Reading", sourceUrl: rawUrl, sourceLabel: isX ? "X 長文章" : "公開網頁", sentenceCount: isX ? 14 : 18, imageCount: isX ? 2 : 3 };
    document.getElementById("url-preview-area").innerHTML = `<div class="url-preview-box"><div style="font-size:12.5px;color:var(--accent);font-weight:600;margin-bottom:8px;">已透過 ${isX ? "FxTwitter API" : "正文抽取"} 抓回內容</div><label class="field-label" for="input-preview-title">文章標題（可微調）</label><input class="text-input" id="input-preview-title" type="text" value="${escapeAttr(state.pendingUrlArticle.title)}" /><div style="margin-top:10px;font-size:13px;color:var(--ink-secondary);display:flex;gap:16px;"><span>偵測到 ${state.pendingUrlArticle.sentenceCount} 句</span><span>本機快取 ${state.pendingUrlArticle.imageCount} 張圖片</span></div></div>`;
    const submitBtn = document.getElementById("btn-submit-url-article"); submitBtn.disabled = false; submitBtn.style.opacity = "1";
    return;
  }
  if (t.closest("#btn-submit-url-article") && state.pendingUrlArticle) {
    const editedTitle = document.getElementById("input-preview-title")?.value.trim() || state.pendingUrlArticle.title;
    const newArt = structuredClone(INITIAL_ARTICLES[0]); newArt.id = "art-" + Date.now(); newArt.title = editedTitle; newArt.sourceUrl = state.pendingUrlArticle.sourceUrl; newArt.sourceLabel = state.pendingUrlArticle.sourceLabel; newArt.addedAt = "剛剛"; newArt.focusedIdx = 0; newArt.maxReachedIdx = 0;
    state.articles.unshift(newArt); state.currentArticleId = newArt.id; state.view = "reader"; state.lookup.open = false; document.getElementById("add-modal").classList.remove("is-open"); showToast("已匯入網址文章並快取圖片"); renderAll({ scrollToFocus: true }); return;
  }
  if (t.closest("#btn-submit-article")) {
    const body = document.getElementById("input-article-body").value.trim();
    if (!body) { showToast("請先貼上英文內容"); return; }
    const title = document.getElementById("input-article-title").value.trim() || body.slice(0, 48);
    const sents = body.split(/(?<=[.!?])\s+/).filter(Boolean).map(en => ({ en, zh: `【離線翻譯模擬】${en}` }));
    const newArt = { id: "art-" + Date.now(), title, titleZh: `【標題翻譯】${title}`, sourceUrl: null, sourceLabel: "貼文字", addedAt: "剛剛", focusedIdx: 0, maxReachedIdx: 0, blocks: [{ type: "paragraph", sentences: sents }] };
    state.articles.unshift(newArt); state.currentArticleId = newArt.id; state.view = "reader"; document.getElementById("add-modal").classList.remove("is-open"); renderAll({ scrollToFocus: true }); return;
  }
  const vf = t.closest("[data-vocab-filter]"); if (vf) { state.vocabFilter = vf.getAttribute("data-vocab-filter"); renderAll(); return; }
  const sv = t.closest("[data-select-vocab]"); if (sv) { state.vocabSelectedKey = sv.getAttribute("data-select-vocab"); renderAll(); return; }
  const vfam = t.closest("[data-vocab-fam]"); if (vfam) { applyManualFamiliarity(state.vocabSelectedKey, vfam.getAttribute("data-vocab-fam")); renderAll(); return; }
  const vpro = t.closest("[data-vocab-promote]"); if (vpro) { applyManualFamiliarity(vpro.getAttribute("data-vocab-promote"), "unknown"); renderAll(); return; }
  const themeBtn = t.closest("[data-set-theme]"); if (themeBtn) { state.theme = themeBtn.getAttribute("data-set-theme"); renderAll(); return; }
  const fsBtn = t.closest("[data-set-fontsize]"); if (fsBtn) { state.fontSizeStep = Number(fsBtn.getAttribute("data-set-fontsize")); renderAll(); return; }
  const speechRateBtn = t.closest("[data-set-speechrate]"); if (speechRateBtn) { state.speechRateStep = Number(speechRateBtn.getAttribute("data-set-speechrate")); speakText("Deep reading rewards patience, one clear sentence at a time."); renderAll(); return; }
  if (t.closest("[data-preview-speech]")) { speakText("Deep reading rewards patience, one clear sentence at a time."); return; }
  if (t.closest("[data-backup-export]")) { showToast("正式版將開啟儲存視窗匯出 .sqlite 備份檔"); return; }
  if (t.closest("[data-backup-import]")) { showToast("正式版將開啟檔案選擇器匯入並還原備份"); return; }
  const drBtn = t.closest("[data-set-dr]"); if (drBtn) { state.desiredRetention = Number(drBtn.getAttribute("data-set-dr")); showToast(`已切換 FSRS 目標保留率為 ${Math.round(state.desiredRetention * 100)}%`); renderAll(); return; }
});

document.addEventListener("change", (e) => {
  if (e.target.id === "quiz-inc-pos") { state.quiz.includePos = e.target.checked; renderAll(); }
  if (e.target.id === "quiz-inc-rel") { state.quiz.includeRel = e.target.checked; renderAll(); }
  if (e.target.id === "toggle-aux-hl") { state.showAuxHighlight = e.target.checked; renderAll(); }
  if (e.target.id === "toggle-en-def") { state.showEnglishDefinitions = e.target.checked; renderAll(); }
});

document.addEventListener("input", (e) => {
  if (e.target.id === "vocab-search-input") { state.vocabSearch = e.target.value; renderAll(); }
  if (e.target.id === "input-article-body") { const c = e.target.value.trim() ? e.target.value.trim().split(/(?<=[.!?])\s+/).filter(Boolean).length : 0; document.getElementById("sentence-detect-count").textContent = `已偵測 ${c} 句`; }
});

document.addEventListener("keydown", (e) => {
  const tag = (document.activeElement?.tagName || "").toLowerCase();
  if (tag === "input" || tag === "textarea") return;
  if (e.key === "Escape") { document.getElementById("add-modal").classList.remove("is-open"); if (state.lookup.open) { state.lookup.open = false; renderAll(); } return; }
  if (state.view === "quiz" && (state.quiz.stage === "card" || state.quiz.stage === "wrapup")) {
    if (e.code === "Space" || e.key === " ") { e.preventDefault(); if (!state.quiz.flipped && state.quiz.currentKey) { state.quiz.flipped = true; renderAll(); } return; }
    if (e.key === "e" || e.key === "E") { e.preventDefault(); if (!state.quiz.flipped && state.quiz.currentKey) { state.quiz.showHint = !state.quiz.showHint; renderAll(); } return; }
    if (e.key === "1") { e.preventDefault(); rateQuizCard("again"); }
    else if (e.key === "2") { e.preventDefault(); rateQuizCard("good"); }
    return;
  }
  if (state.view === "reader") {
    const art = getArticle(state.currentArticleId);
    const total = flattenFocusUnits(art).length;
    if (state.lookup.open && ["0", "1", "2", "3"].includes(e.key)) {
      e.preventDefault();
      const top = state.lookup.stack[state.lookup.stack.length - 1];
      if (!top) return;
      if (e.key === "0") { delete state.vocab[top.key]; showToast(`已將「${top.lemma}」移除單字庫`); }
      else { const map = { "1": "unknown", "2": "learning", "3": "mastered" }; applyManualFamiliarity(top.lemma, map[e.key]); showToast(`已設為「${{ "1": "不會", "2": "不熟", "3": "已掌握" }[e.key]}」`); }
      renderAll();
      return;
    }
    if (e.key === "ArrowUp" || e.key === "ArrowLeft") { e.preventDefault(); art.focusedIdx = Math.max(0, art.focusedIdx - 1); state.lookup.open = false; renderAll({ scrollToFocus: true }); }
    else if (e.key === "ArrowDown" || e.key === "ArrowRight") { e.preventDefault(); art.focusedIdx = Math.min(total - 1, art.focusedIdx + 1); if (art.focusedIdx > art.maxReachedIdx) art.maxReachedIdx = art.focusedIdx; state.lookup.open = false; renderAll({ scrollToFocus: true }); }
    else if (e.key === "t" || e.key === "T") { e.preventDefault(); const k = `${art.id}:${art.focusedIdx}`; if (state.openTranslations.has(k)) state.openTranslations.delete(k); else state.openTranslations.add(k); renderAll(); }
    else if (e.key === "r" || e.key === "R") { e.preventDefault(); const u = flattenFocusUnits(art)[art.focusedIdx]; if (u) speakText(u.en); }
  }
});

renderAll();
