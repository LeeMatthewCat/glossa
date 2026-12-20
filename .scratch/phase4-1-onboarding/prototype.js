(() => {
  const SPEED_SENTENCE = "Deep reading rewards patience, one clear sentence at a time.";

  const THEMES = [
    {
      id: "paper",
      label: "暖紙",
      sub: "預設溫潤書房",
      bg: "#FAF7F0",
      ink: "#231E1A",
      muted: "rgba(35,30,26,0.22)",
      accent: "#8C4A27",
      hlRed: "rgba(220,68,68,0.34)",
      hlYellow: "rgba(217,155,16,0.42)",
      hlBlue: "rgba(37,99,235,0.58)"
    },
    {
      id: "light",
      label: "淺色",
      sub: "純白清透紙面",
      bg: "#FFFFFF",
      ink: "#1D1D1F",
      muted: "rgba(29,29,31,0.20)",
      accent: "#2563EB",
      hlRed: "rgba(239,68,68,0.30)",
      hlYellow: "rgba(234,179,8,0.38)",
      hlBlue: "rgba(59,130,246,0.58)"
    },
    {
      id: "dark",
      label: "深色",
      sub: "夜間低眩光",
      bg: "#15171B",
      ink: "#ECEEF2",
      muted: "rgba(236,238,242,0.24)",
      accent: "#60A5FA",
      hlRed: "rgba(248,113,113,0.42)",
      hlYellow: "rgba(250,204,21,0.38)",
      hlBlue: "rgba(96,165,250,0.68)"
    }
  ];

  const FONT_SIZES = [
    { id: "small",    label: "小",   feel: "緊湊專注", pt: 17, aaPx: 17 },
    { id: "standard", label: "標準", feel: "預設平衡", pt: 20, aaPx: 20 },
    { id: "large",    label: "大",   feel: "寬裕舒展", pt: 23, aaPx: 23 },
    { id: "xlarge",   label: "特大", feel: "大字護眼", pt: 26, aaPx: 26 }
  ];

  const SPEECH_RATES = [
    { id: "slow",         label: "慢速", webRate: 0.74, tag: "0.72×", bars: 1, waveMs: 1280 },
    { id: "slightlySlow", label: "稍慢", webRate: 0.86, tag: "0.84×", bars: 2, waveMs: 1080 },
    { id: "standard",     label: "標準", webRate: 0.98, tag: "0.96×", bars: 3, waveMs: 900 },
    { id: "slightlyFast", label: "稍快", webRate: 1.12, tag: "1.08×", bars: 4, waveMs: 740 },
    { id: "fast",         label: "快速", webRate: 1.26, tag: "1.22×", bars: 5, waveMs: 580 }
  ];

  const params = new URLSearchParams(window.location.search);
  const parsedStep = Number(params.get("step"));
  const initialStep = parsedStep >= 1 && parsedStep <= 6 ? parsedStep : 4;

  const state = {
    step: initialStep,
    theme: "paper",
    fontSize: "standard",
    speechRate: "standard",
    isSpeaking: false
  };

  let toastTimer = null;

  function showToast(msg) {
    const el = document.getElementById("protoToast");
    el.textContent = msg;
    el.classList.add("is-visible");
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => el.classList.remove("is-visible"), 2200);
  }

  function syncUrl() {
    const url = new URL(window.location.href);
    url.searchParams.set("step", String(state.step));
    url.searchParams.delete("variant");
    window.history.replaceState({}, "", url);
  }

  function replayLogoIntro() {
    const lockup = document.getElementById("logoLockup");
    if (!lockup) return;
    lockup.classList.remove("is-playing");
    void lockup.offsetWidth;
    lockup.classList.add("is-playing");
  }

  function stopSpeech() {
    if ("speechSynthesis" in window) {
      window.speechSynthesis.cancel();
    }
    state.isSpeaking = false;
    renderSpeechState();
  }

  function speakSentence() {
    if (!("speechSynthesis" in window)) {
      showToast("目前瀏覽器不支援語音試聽，實際 App 將使用 macOS 離線語音");
      return;
    }
    window.speechSynthesis.cancel();
    const rateObj = SPEECH_RATES.find(r => r.id === state.speechRate) || SPEECH_RATES[2];
    const utterance = new SpeechSynthesisUtterance(SPEED_SENTENCE);
    utterance.lang = "en-US";
    utterance.rate = rateObj.webRate;
    utterance.onstart = () => {
      state.isSpeaking = true;
      renderSpeechState();
    };
    utterance.onend = () => {
      state.isSpeaking = false;
      renderSpeechState();
    };
    utterance.onerror = () => {
      state.isSpeaking = false;
      renderSpeechState();
    };
    state.isSpeaking = true;
    renderSpeechState();
    window.speechSynthesis.speak(utterance);
  }

  function toggleSpeech() {
    if (state.isSpeaking) {
      stopSpeech();
    } else {
      speakSentence();
    }
  }

  function renderSpeechState() {
    document.body.classList.toggle("is-speaking", state.isSpeaking);
    const acousticCard = document.getElementById("acousticCard");
    const readerSpeakBtn = document.getElementById("readerSpeakBtn");
    const playLabel = document.getElementById("acousticPlayLabel");
    if (acousticCard) acousticCard.classList.toggle("is-speaking", state.isSpeaking);
    if (readerSpeakBtn) readerSpeakBtn.classList.toggle("is-speaking", state.isSpeaking);
    if (playLabel) playLabel.textContent = state.isSpeaking ? "停止" : "試聽";
  }

  function renderThemeSpecimens() {
    const container = document.getElementById("themeSpecimens");
    container.innerHTML = "";
    THEMES.forEach(t => {
      const btn = document.createElement("button");
      btn.type = "button";
      btn.className = "specimen-card" + (state.theme === t.id ? " is-selected" : "");
      btn.innerHTML = `
        <div class="specimen-preview" style="background:${t.bg};color:${t.ink}">
          <div class="specimen-top-row">
            <span class="specimen-aa">Aa</span>
            <span class="specimen-accent-pill" style="background:${t.accent}"></span>
          </div>
          <div class="specimen-lines">
            <div class="specimen-line">
              <span class="specimen-seg" style="width:42%;background:${t.muted}"></span>
              <span class="specimen-seg" style="width:22%;background:${t.hlYellow}"></span>
              <span class="specimen-seg" style="width:26%;background:${t.muted}"></span>
            </div>
            <div class="specimen-line">
              <span class="specimen-seg" style="width:24%;background:${t.hlRed}"></span>
              <span class="specimen-seg" style="width:36%;background:${t.muted}"></span>
              <span class="specimen-seg" style="width:24%;border-bottom:1.5px dashed ${t.hlBlue};height:5px;border-radius:0"></span>
            </div>
          </div>
        </div>
        <div class="specimen-meta">
          <span class="specimen-name">${t.label}</span>
          <span class="specimen-sub">${t.sub}</span>
        </div>
      `;
      btn.addEventListener("click", () => {
        state.theme = t.id;
        renderAll();
      });
      container.appendChild(btn);
    });
  }

  function renderFontScales() {
    const container = document.getElementById("fontScaleList");
    container.innerHTML = "";
    FONT_SIZES.forEach(f => {
      const btn = document.createElement("button");
      btn.type = "button";
      btn.className = "scale-card" + (state.fontSize === f.id ? " is-selected" : "");
      btn.innerHTML = `
        <span class="scale-left">
          <span class="scale-aa" style="font-size:${f.aaPx}px">Aa</span>
          <span class="scale-meta">
            <span class="scale-label">${f.label}</span>
            <span class="scale-feel">${f.feel}</span>
          </span>
        </span>
        <span class="scale-pt">${f.pt} pt</span>
      `;
      btn.addEventListener("click", () => {
        state.fontSize = f.id;
        renderAll();
      });
      container.appendChild(btn);
    });
  }

  function renderTempoList() {
    const activeRate = SPEECH_RATES.find(r => r.id === state.speechRate) || SPEECH_RATES[2];
    document.documentElement.style.setProperty("--wave-duration", `${activeRate.waveMs}ms`);
    const labelEl = document.getElementById("acousticCurrentLabel");
    if (labelEl) labelEl.textContent = `${activeRate.label} · ${activeRate.tag}`;

    const container = document.getElementById("tempoList");
    container.innerHTML = "";
    SPEECH_RATES.forEach(r => {
      const btn = document.createElement("button");
      btn.type = "button";
      btn.className = "tempo-row" + (state.speechRate === r.id ? " is-selected" : "");
      const barsHtml = [1, 2, 3, 4, 5]
        .map(idx => `<i class="${idx <= r.bars ? "is-lit" : ""}"></i>`)
        .join("");
      btn.innerHTML = `
        <span class="tempo-left">
          <span class="tempo-name">${r.label}</span>
          <span class="tempo-rate">${r.tag}</span>
        </span>
        <span class="tempo-bars" aria-hidden="true">${barsHtml}</span>
      `;
      btn.addEventListener("click", () => {
        state.speechRate = r.id;
        renderAll();
        speakSentence();
      });
      container.appendChild(btn);
    });
  }

  function renderAll() {
    document.body.dataset.theme = state.theme;
    document.body.dataset.fontsize = state.fontSize;
    document.body.dataset.step = String(state.step);

    // 底部 1~6 狀態
    document.querySelectorAll("[data-step-btn]").forEach(btn => {
      btn.classList.toggle("is-active", Number(btn.dataset.stepBtn) === state.step);
    });

    // 左側欄 3 步進度點
    document.querySelectorAll(".step-dot-btn").forEach(btn => {
      const target = Number(btn.dataset.stepJump);
      btn.classList.toggle("is-current", target === state.step);
      btn.classList.toggle("is-done", target < state.step);
    });

    renderThemeSpecimens();
    renderFontScales();
    renderTempoList();
    renderSpeechState();
    syncUrl();
  }

  function setStep(nextStep) {
    const clamped = Math.max(1, Math.min(6, nextStep));
    if (clamped !== 6 && state.isSpeaking) {
      stopSpeech();
    }
    state.step = clamped;
    renderAll();

    if (clamped === 1) {
      replayLogoIntro();
    }
  }

  // 事件綁定
  document.querySelectorAll("[data-step-btn]").forEach(btn => {
    btn.addEventListener("click", () => setStep(Number(btn.dataset.stepBtn)));
  });

  document.querySelectorAll("[data-step-jump]").forEach(btn => {
    btn.addEventListener("click", () => setStep(Number(btn.dataset.stepJump)));
  });

  document.getElementById("prevStep").addEventListener("click", () => setStep(state.step - 1));
  document.getElementById("nextStep").addEventListener("click", () => setStep(state.step + 1));
  document.getElementById("replayLogoBtn").addEventListener("click", replayLogoIntro);
  document.getElementById("acousticPlayBtn").addEventListener("click", toggleSpeech);
  document.getElementById("readerSpeakBtn").addEventListener("click", toggleSpeech);

  document.getElementById("finishBtn").addEventListener("click", () => {
    stopSpeech();
    const themeObj = THEMES.find(t => t.id === state.theme);
    const fontObj = FONT_SIZES.find(f => f.id === state.fontSize);
    const rateObj = SPEECH_RATES.find(r => r.id === state.speechRate);
    showToast(`4-1 完成：${themeObj.label}・${fontObj.label}（${fontObj.pt}pt）・${rateObj.label}`);
  });

  document.getElementById("skipBtn").addEventListener("click", () => {
    stopSpeech();
    showToast("略過導覽（保留目前設定）");
  });

  window.addEventListener("keydown", e => {
    const tag = (e.target && e.target.tagName) || "";
    if (tag === "INPUT" || tag === "TEXTAREA" || (e.target && e.target.isContentEditable)) return;

    if (e.key === "ArrowLeft") {
      e.preventDefault();
      setStep(state.step - 1);
    } else if (e.key === "ArrowRight") {
      e.preventDefault();
      setStep(state.step + 1);
    } else if (e.key >= "1" && e.key <= "6") {
      setStep(Number(e.key));
    } else if ((e.key === "r" || e.key === "R") && state.step === 1) {
      replayLogoIntro();
    }
  });

  renderAll();
  if (state.step === 1) {
    replayLogoIntro();
  }
})();
