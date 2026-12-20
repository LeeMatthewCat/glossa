# Third-Party Notices & Attributions

Glossa is licensed under the [GNU General Public License v3.0 (GPL v3)](LICENSE).  
This file documents the open-source datasets, libraries, models, and third-party notices used in Glossa and its offline dictionary pipeline.

---

## 1. Offline Reference Dictionary Data & Build Tools

The bundled offline reference dictionary (`reference.sqlite`) is built exclusively from open-source lexical datasets and tools via `tools/dict-builder/`:

| Project / Dataset | License | Source | Usage |
| --- | --- | --- | --- |
| **Kaikki.org (English Wiktionary)** | CC BY-SA 4.0 | https://kaikki.org/dictionary/English/ | Core English lemmas, IPA pronunciations, English/Traditional Chinese definitions, examples, and phrases |
| **Kaikki.org (Chinese Wiktionary / 中文維基詞典)** | CC BY-SA 4.0 | https://kaikki.org/dictionary/rawdata.html | Supplementary Taiwan Traditional Chinese definitions for English entries |
| **Open English Wordnet (OEWN)** | CC BY 4.0 | https://en-word.net/ | Derivational part-of-speech word families and semantic synonyms |
| **Chinese Open Wordnet (Open Multilingual Wordnet / omw-cmn)** | Princeton WordNet License | https://bond-lab.github.io/cow/ | Cross-lingual synset mapping for Taiwan Traditional Chinese definitions |
| **colingoldberg/morphemes** | MIT | https://github.com/colingoldberg/morphemes | Open-source English word root, cognate allomorph, and affix master dataset |
| **lemminflect** | MIT | https://github.com/bjascob/lemminflect | English verb/noun/adjective inflections and reverse lemmatization |
| **wordfreq** | Apache-2.0 / CC BY-SA 4.0 | https://github.com/rspeer/wordfreq | English word frequency ranking and rare-word filtering |
| **OpenCC** | Apache-2.0 | https://github.com/BYVoid/OpenCC | Simplified-to-Taiwan Traditional Chinese lexical conversion (`s2twp`) |

> Note: The CC BY-SA 4.0 license applies to the lexical data content derived from Wiktionary/Kaikki and `wordfreq` data tables, and does not restrict Glossa's application source code.

---

## 2. Local Neural Text-to-Speech (Apple Silicon)

### FluidAudio (`v0.18.7`)
- **Source:** https://github.com/FluidInference/FluidAudio
- **License:** Apache License, Version 2.0
- **Usage:** Native Swift 6 / CoreML / Apple Neural Engine (ANE) inference runtime linked in `ReadingApp`.

### Kokoro-82M (On-Demand Model Weights)
- **Source:** https://huggingface.co/hexgrad/Kokoro-82M
- **License:** Apache License, Version 2.0
- **Usage:** Local neural English TTS model (28 US/UK voices), downloaded on demand by the user rather than bundled inside the app binary.

### `mattmireles/kokoro-coreml` (KokoroANE-v3 Adapted CoreML Graph)
- **Source:** https://github.com/mattmireles/kokoro-coreml
- **Model:** https://huggingface.co/mattmireles/kokoro-coreml
- **License:** Apache License, Version 2.0
- **Required Notice (retained from FluidAudio `ThirdPartyLicenses/KokoroANE-v3/NOTICE`):**
  > This toolkit's optional adapted generator uses the optimized Core ML graph from `mattmireles/kokoro-coreml` (Apache License 2.0, source revision `a3f1ff27b1d8683efa9976704b46cb1d96da1a4b`, model revision `9183566f294ca3f31a63fd2767cf5848bfebfd50`). Underlying Kokoro weights: `hexgrad/Kokoro-82M` and `hexgrad/Kokoro-82M-v1.1-zh`, Apache License 2.0.

### NemoTextProcessing (`text-processing-rs` v0.3.4)
- **Corresponding Source (v0.3.4):** https://github.com/FluidInference/text-processing-rs/releases/tag/v0.3.4
- **Repository:** https://github.com/FluidInference/text-processing-rs
- **License:** Apache License, Version 2.0 (with permissive Apache-2.0 / MIT transitive crates)
- **Usage:** Prebuilt `NemoTextProcessing.xcframework` bundled via `FluidAudio` for text normalization. Complete Rust source code is publicly available at the URL above. Full verbatim `NOTICE`, `mattmireles-LICENSE` (Apache-2.0), and `FastClusterWrapper` (BSD-2-Clause) texts are retained in root [`THIRD-PARTY-NOTICES`](THIRD-PARTY-NOTICES).
- **Included / Derived Components:**
  - **NVIDIA NeMo Text Processing** — Apache-2.0 (Copyright (c) NVIDIA CORPORATION & AFFILIATES; https://github.com/NVIDIA/NeMo-text-processing)
  - **rustfst** — MIT OR Apache-2.0 (Copyright (c) Alexandre Caulier and the rustfst contributors; https://github.com/Garvys/rustfst)
  - **flate2** — MIT OR Apache-2.0 (Copyright (c) Alex Crichton and the flate2 contributors; https://github.com/rust-lang/flate2-rs)

### Additional Subcomponents Bundled in FluidAudio
- **fastcluster (`FastClusterWrapper`)** — BSD-2-Clause  
  Copyright © 2011 Daniel Müllner (until v1.1.23); © Google Inc. (from v1.1.24 onward).
- **LuxTTS English G2P Resources** (bundled in `FluidAudio`, not actively invoked by Glossa's Kokoro pipeline):
  - **eSpeak NG** — GPL-3.0-or-later (Copyright (C) 2005–2014 Jonathan Duddington; Copyright (C) 2015–2026 Reece H. Dunn and contributors; https://github.com/espeak-ng/espeak-ng)
  - **FrequencyWords** — CC BY-SA 4.0 (Hermit Dave; https://github.com/hermitdave/FrequencyWords)
  - **dwyl/english-words** — Unlicense (https://github.com/dwyl/english-words)

---

## 3. Bundled Offline Web Rendering Libraries

Bundled under `Sources/ReadingApp/Resources/WebRenderer/` for offline rich-article rendering:

| Project | License | Source | Usage |
| --- | --- | --- | --- |
| **KaTeX** | MIT | https://github.com/KaTeX/KaTeX | Offline LaTeX mathematical formula rendering |
| **Mermaid** | MIT | https://github.com/mermaid-js/mermaid | Offline diagram and flowchart rendering |

---

## 4. Algorithms & External Services (Acknowledgments)

The following open-source projects are not bundled as third-party code dependencies, and are acknowledged for their algorithms and public services:

| Project | License | Source | Usage |
| --- | --- | --- | --- |
| **FSRS (FSRS-6)** | MIT | https://github.com/open-spaced-repetition/fsrs4anki | Spaced repetition scheduling formula and default weights (reimplemented in pure Swift in `FSRSEngine.swift`) |
| **FxTwitter** | MIT | https://github.com/FixTweet/FxTwitter | Public API used for importing X (Twitter) threads and long-form Articles |
