<div align="center">
  <img src="assets/readme/hero.en.gif" alt="Glossa — A Native macOS English Reading & Vocabulary Workbench" width="920" />
</div>

<p align="center">
  <strong>Glossa</strong> is a native macOS English reading and vocabulary workbench built with Swift 6 and SwiftUI.<br/>
  It brings focus-unit deep reading, zero-latency offline lookup and word-root breakdown, a standalone Morpheme Library, FSRS spaced repetition, on-device neural speech, and flexible multi-model AI together in one calm local window.
</p>

<p align="center">
  <a href="README.md">繁體中文</a> · <strong>English</strong>
</p>

<p align="center">
  <a href="#screenshots">Screenshots</a> ·
  <a href="#core-features">Core Features</a> ·
  <a href="#getting-started">Getting Started</a> ·
  <a href="#architecture--design">Architecture &amp; Design</a> ·
  <a href="#acknowledgments">Acknowledgments</a> ·
  <a href="#license">License</a>
</p>

## Screenshots

All screenshots below are rendered live from Glossa (shown in the Warm Paper theme; Light and Dark themes are also built in. The app UI is currently in Traditional Chinese for English learners):

<table>
  <tr>
    <td width="50%" align="center" valign="top">
      <img src="assets/readme/screenshot-reader.png" alt="Focused Reader and familiarity highlights" width="420" /><br/>
      <strong>Focused Reading &amp; Familiarity Highlights</strong><br/>
      <sub>Step through articles sentence by sentence with arrow keys, toggle contextual translations, and see live color-coded vocabulary highlights.</sub>
    </td>
    <td width="50%" align="center" valign="top">
      <img src="assets/readme/screenshot-coref.png" alt="Pronoun linking and coreference resolution" width="420" /><br/>
      <strong>Coreference Resolution &amp; Pronoun Linking</strong><br/>
      <sub>Click any pronoun (such as <code>it</code>, <code>which</code>, or <code>that</code>) to draw a teal polyline directly to its antecedent alongside a contextual explanation.</sub>
    </td>
  </tr>
  <tr>
    <td width="50%" align="center" valign="top">
      <img src="assets/readme/screenshot-vocab.png" alt="Vocabulary library, tags, and word families" width="420" /><br/>
      <strong>Vocabulary Library, Tags &amp; Word Families</strong><br/>
      <sub>Manage active words, <code>#Midterm</code> / <code>#GSAT</code> tags, and exam cram staging together—with POS siblings, synonyms, and source sentences linked on the right.</sub>
    </td>
    <td width="50%" align="center" valign="top">
      <img src="assets/readme/screenshot-quiz.png" alt="FSRS flashcard quiz with source sentence hint" width="420" /><br/>
      <strong>FSRS Flashcard Quiz</strong><br/>
      <sub>Review with original article sentences and highlighted target words while FSRS schedules each card's optimal next review interval.</sub>
    </td>
  </tr>
</table>

## Core Features

<p align="center">
  <img src="assets/readme/feature-01-read.en.svg" alt="01 Read Deeply: Focus-unit reading, web and X Articles import, phrases, and coreference resolution" width="920" />
</p>

- **Focus-Unit Reading**: Move through articles one sentence at a time with full keyboard control (arrow keys to navigate, `Space` to toggle lookup, `T` for translation, `R` for speech, `1/2/3` to rate familiarity) without breaking reading flow.
- **Rich Multi-Source Import**: Paste plain text or Markdown, extract clean articles and images directly from web URLs, or import **X (Twitter) threads and long-form Articles**—preserving headings, quotes, lists, a local image cache, and offline **KaTeX math** and **Mermaid diagram** rendering.
- **Two-Layer Phrase Detection & Coreference Resolution**: Handles both contiguous and discontinuous phrases (such as `take ... for granted`) with 0 ms offline dictionary and saved-phrase pre-screening followed by background Text-model verification (saved phrases are always protected). Taps follow deterministic arbitration (`Proper Noun > Longest Phrase > Coreference > Word`); clicking a pronoun draws a non-overlapping polyline to its in-sentence or cross-sentence antecedent, with edge jump buttons when the target is off-screen.
- **Proper Noun Detection & Separation**: Automatically detects technical terms, acronyms, and versioned names (`SQLite`, `GPT-4o`, `Claude 3.5`), stored independently from identically spelled common words.

<p align="center">
  <img src="assets/readme/feature-02-lookup.en.svg" alt="02 Look Up Fast: Zero-latency offline dictionary, lemmatization, and word families" width="920" />
</p>

- **Zero-Latency Offline Lookup & Contextual Sense Integration**: Bundles a local SQLite reference dictionary with silent fallback to macOS System Dictionary and Apple offline translation for instant offline lookups. When AI is enabled, it matches against offline dictionary senses to pin the best-fitting contextual meaning at the top (or inserts a newly synthesized sense when absent), with one-click failover to retry the next backup model. On rate-limit cooldowns or exhausted daily quotas, inline feedback counts down or degrades cleanly to offline definitions without interrupting modals.
- **Automatic Lemmatization**: Clicking inflected verbs, plurals, or comparatives resolves cleanly to the base lemma so your vocabulary library stays duplicate-free.
- **Offline Word-Root Breakdown & Clickable Affixes**: Both the reader lookup tray and vocabulary detail view include a unified, in-place expanding word-root drawer showing prefix/root/suffix splits, contextual literal meanings, and a plain-language semantic bridge—all 100% offline. Standalone free roots (e.g., `port`, `act`) are tagged so you can expand their cognate families directly. Click any root or affix pill to inspect affix meanings, POS/category badges, familiarity-sorted **same-root words**, and clickable **cognate allomorphs** (e.g., `ject` ↔ `jac`, `jet`).
- **POS Siblings & Related Word Families**: Saving an active word automatically surfaces other parts of speech (e.g., `subtle` → `subtlety`, `subtly`) plus curated synonyms and confusables, subtly highlighted in future articles to build a connected lexical network.
- **Source Sentence Backlinks**: Every saved entry tracks every article sentence where it appeared—click once to jump straight back to that exact sentence in the reader.

<p align="center">
  <img src="assets/readme/feature-03-memory.en.svg" alt="03 Remember Longer: FSRS spaced repetition and dual-track exam tag cramming" width="920" />
</p>

- **FSRS Spaced Repetition**: Flashcard quizzes use FSRS (Free Spaced Repetition Scheduler) to track stability, difficulty, and due intervals with configurable desired retention, wrong-answer wrap-ups, anchor cards, same-root interference spacing (at least 8–10 cards apart per round), back-of-card root anchors, and instant rewind-and-revise.
- **Standalone Morpheme Library & Cross-Page Navigation**: A second structured vocabulary acquisition path alongside article reading, covering **roots**, **prefixes**, and **suffixes**—browse roots by status or A–Z into a root overview and full-bleed swipeable study cards (with inline clickable morpheme splits, multi-POS definitions, example speech, and 3-tier familiarity rating), or browse prefixes by meaning and suffixes by part of speech in one-page study guides with assimilated variants and one-tap example collection. A unified contextual return bar links **Reader ↔ Morpheme Library ↔ Vocabulary Library / Quizzes** while preserving each word's discovery source (e.g., `Morpheme Library · ject`).
- **Root Quiz & Independent Morpheme Quiz**: Unlock an on-demand **Root Quiz** after browsing a root's common words ("Saved Words Only" or "All Words" with one-tap collection on flip), running on your vocabulary FSRS schedule with **same-day two-way deduplication** against the daily quiz, progress persistence, and same-day resumption. An independent **Morpheme Quiz** tests roots, prefixes, and suffixes directly via 4-choice questions on its own isolated FSRS schedule so it never interferes with daily vocabulary reviews.
- **Vocabulary Tags & Exam Cram Staging**: Organize entries with many-to-many tags (e.g., `#Midterm`, `#GSAT`) and bulk import. Bulk-imported words enter a neutral-gray **Cram Staged** state so you can drill them intensively via Tag Cram without flooding tomorrow's daily FSRS queue—while existing active words remain synced with FSRS to avoid duplicate reviews on the same day.
- **Smooth Post-Exam Handoff**: Staged cram tags automatically graduate into long-term FSRS review after 7 days (or earlier on demand), trickling in at a controlled daily cap (at most 2 cards per day) so exam prep turns into lasting retention effortlessly.

<p align="center">
  <img src="assets/readme/feature-04-ai.en.svg" alt="04 AI &amp; Local Voice: Dual Text and Decision AI queues, five feature toggles, and Apple Silicon Kokoro-82M neural TTS" width="920" />
</p>

- **Dual Text & Decision AI Queues**: Connect Google Gemini, OpenAI, Anthropic, OpenRouter, or local Ollama / LM Studio endpoints across two isolated priority queues—**Text models** handle sentence translation, contextual definitions, background phrase verification, and coreference resolution with automatic HTTP `429` cooldown failover, while **Decision models** handle high-volume batch classification scans (such as proper-noun detection, including native Google `Decisions API` zero-output-token scoring) and **never fall back into the Text queue** so batch scans won't burn your text quota.
- **Five Independent AI Toggles**: Toggle AI sentence translation, AI dictionary lookup enrichment, proper-noun detection, phrase scanning, and coreference resolution individually; turning off a feature (or leaving its queue empty) degrades smoothly to offline or manual workflows (e.g., Apple offline translation).
- **On-Device Neural TTS & Dual-Engine Fallback**: On Apple Silicon Macs (M1+), Glossa runs offline **Kokoro-82M (ANE-v3)** locally via `FluidAudio` with on-demand model download, **28 US/UK voices**, 5 speech rates, instant voice preview, 3-minute idle memory unload, and an in-memory replay cache. Intel Macs—and Apple Silicon Macs before downloading the model—fall back cleanly to **macOS System Speech** with full installed English voice selection.
- **Dual-Mode Key Storage & Zero-AI Mode**: Choose between **macOS Keychain** (default) and an isolated **Local Encrypted File** for API keys. Keychain mode consolidates all provider keys into a single entry for maximum system protection; because this open-source app is not signed with a paid Apple Developer certificate, macOS will ask for Keychain access permission once after each update—simply click **"Always Allow"** (the app also shows an on-screen guide). If you prefer zero permission prompts after updates, switch anytime to the Local Encrypted File mode in **Settings → Data & Security** (encrypted locally, excluded from system backups; keys must be re-entered on a new Mac). In either mode, API keys are never written to `user.sqlite` or database backups, and with zero AI keys configured, the offline dictionary, Apple offline translation, local/system speech synthesis, and FSRS quizzes all work in full.

## Getting Started

<p align="center">
  <img src="assets/readme/section-quickstart.en.svg" alt="Getting Started: Download app vs Build from source" width="920" />
</p>

### Option 1: Download Installer (End Users)

- **Requirements**: **macOS 15.0 (Sequoia) or later** (no Xcode or developer tools required).
  - **Apple Silicon (M1 or later)**: Full support for on-demand local offline `Kokoro-82M` neural TTS (~425 MB download in Settings or onboarding).
  - **Intel Macs**: Full support for reading, offline dictionary, AI features, and FSRS quizzes; speech automatically uses macOS System Speech to avoid CPU-only neural inference lag and heat.
- **Download**: Grab the latest `.dmg` installer from [GitHub Releases](https://github.com/LeeMatthewCat/glossa/releases/latest) (currently `v0.1.0` Public Preview), open it, and drag **Glossa** into `Applications`.

> **First-Launch Note (Unnotarized Open-Source App)**: Glossa is a free open-source project without a paid Apple Developer notarization certificate. On first launch, if macOS blocks the app ("Apple could not verify Glossa is free of malware"), open **System Settings → Privacy & Security**, scroll to the bottom, click **"Open Anyway"**, and authenticate once—subsequent launches will open normally.

### Option 2: Build & Package from Source (Developers)

Only needed if you want to compile the latest source yourself or contribute:

- **Build Requirements**: macOS 15.0+ and the **Swift 6.0 toolchain** (Xcode or Apple Command Line Tools via `xcode-select --install`).

```bash
# 1. Clone the repository
git clone https://github.com/LeeMatthewCat/glossa.git
cd glossa

# 2. Build and package a standard macOS app bundle (outputs to dist/Glossa.app)
bash scripts/package-mac-app.sh

# 3. Launch Glossa
open dist/Glossa.app
```

> **Offline Dictionary Note**: `data/reference.sqlite` (~46 MB) is excluded from Git due to file size; a lightweight sample dictionary (`data/sample_reference.sqlite`) is included in the repository for quick local testing and development.

#### Developer Sandbox & Onboarding Preview

To try the full phrase/coreference flow or onboarding walkthrough offline without touching your real library:

```bash
# Launch the isolated dev sandbox (includes sample articles & scripted mock AI under ~/Library/Caches/Glossa-Sandbox/)
bash scripts/run-dev-sandbox.sh

# Preview the first-launch onboarding flow
bash scripts/run-onboarding-preview.sh
```

## Architecture & Design

Glossa is built as a pure Swift 6 two-target package: `ReadingCore` stays completely dependency-free and links directly against system `sqlite3`, while `ReadingApp` uses native Apple frameworks alongside `FluidAudio` for Apple Silicon local neural TTS, `Sparkle 2` for signed macOS updates, and bundled offline `KaTeX` / `Mermaid` assets for rich rendering.

### Module Structure

| Target | Path | Responsibilities |
| --- | --- | --- |
| **`ReadingCore`** | `Sources/ReadingCore/` | Data & domain layer: SQLite persistence, sentence splitting and unified rich-block parsing, offline dictionary, lemmatization, and morpheme queries, FSRS engine, Root & Morpheme Quiz scheduling, dual-track tag/cram scheduling, multi-provider AI queue orchestrator, and versioned caches. |
| **`ReadingApp`** | `Sources/ReadingApp/` | Native macOS SwiftUI shell: focus-unit reader and connector overlay (`ReaderConnectorOverlayCanvas`), contextual lookup & word-root drawer, standalone Morpheme Library (root study cards & affix guides), cross-page contextual return bar, 4-dimensional vocabulary filtering, flashcard / root / morpheme quiz UI, dual-engine local/system TTS (`CompositeSpeechService`), Sparkle 2 auto-updates, 6-tab settings UX, interactive onboarding tour, three themes (Light / Warm Paper / Dark), dual-mode key storage, and isolated dev sandbox. |

### Key Engineering Decisions

1. **Three-Layer Data Isolation & Safe Backups**
   - **Read-Only Reference Dictionary (`reference.sqlite`)**: Bundled with the app for instant offline lookup, lemmatization, word-family expansion, and offline word-root/affix breakdowns (built from open-source morpheme tables plus one-time offline alignment for zero-latency, zero-AI runtime queries).
   - **Personal Database (`user.sqlite`)**: Stores articles, reading progress, familiarity and FSRS states, Morpheme Library progress and resumable quiz sessions, Morpheme Quiz schedules, vocabulary tags, and AI analysis caches, with single-file export/import backup.
   - **Credentials & Image Cache**: Provider API keys are stored exclusively in macOS Keychain or an isolated local encrypted file (never serialized into SQLite or personal backups); article images are cached locally and cleaned up automatically when an article is deleted.

2. **Unified Rich-Text Pipeline & Tap Arbitration**
   - Plain text, Markdown, web extractions, and X threads / long-form Articles (`FxTwitterParser`) all normalize into a single `ArticleBlock` representation before splitting into styled `FocusUnit` items.
   - Word taps follow a strict arbitration hierarchy—**`Proper Noun > Longest Phrase > Coreference > Word`**—with mode switching and left/right span expansion inside the lookup tray.
   - Phrases stay visually clean (no noisy underlines) during normal reading; geometric connectors are computed on demand when inspecting discontinuous phrases or pronouns.

3. **FSRS Engine, Dual-Track Morpheme Quizzes & Cram Isolation**
   - Each active word stores full FSRS state (`stability`, `difficulty`, `dueAt`, `reps`, `lapses`, `lastReviewAt`) with same-day deduplication so daily quizzes, root quizzes, and tag-cram sessions never double-upgrade or re-test a word on the same day.
   - Daily quizzes enforce same-root interference spacing (at least 8–10 cards apart); root quizzes preserve interrupted sessions for the rest of the day with a 1-hour midnight grace buffer; Morpheme Quizzes maintain a completely independent morpheme FSRS schedule.
   - `cramStaged` entries stay isolated from daily FSRS until a tag crosses the 7-day inactivity threshold or is manually handed off, after which they merge gradually under a strict daily cap.

4. **Dual-Queue AI, Two-Layer Phrase Verification & Independent Cache Versioning**
   - Text and Decision models run on separate priority queues: Decision models handle high-volume batch classification scans (such as proper-noun detection, including native Google `Decisions API` zero-output-token scoring) and never fall back into the Text queue when empty or cooling down, preventing unintended quota drain.
   - Phrase detection pairs 0 ms offline dictionary and saved-phrase pre-screening with background 5-sentence Text-model verification; sentence translations, contextual word senses, and coreference lookups send a bounded sliding context window (`AIContextWindow`: article title + focus sentence + up to ±2 neighboring sentences) that auto-shrinks for smaller model context limits.
   - Proper-noun detection, phrase scanning, and coreference resolution each carry an independent `cache_version`, so upgrading one prompt or algorithm never invalidates unrelated cached results.

5. **On-Device Neural TTS & Memory Resource Control**
   - On Apple Silicon, Glossa prunes raw `.mlpackage` files after first-time CoreML / ANE compilation to cut disk footprint, unloads neural weights after 3 minutes of idle time, and maintains a 50-entry / 25 MB in-memory LRU replay cache for instant zero-wake replays; compile-time architecture routing (`arm64` vs. `x86_64`) keeps Intel Macs on lightweight macOS System Speech.
   - The UI layer combines downsampled image caching, lazy reader block rendering, zero-allocation vocabulary search, and a 45-second idle-hide cache release to keep GPU and RAM usage low.

6. **Native Polish & Isolated Developer Sandboxes**
   - Packaging scripts ship dual-track app icons: the flat macOS 15 icon (`AppIcon.icns`) and the macOS 26+ Liquid Glass icon (`Assets.car`).
   - Built-in sandbox launchers (`scripts/run-dev-sandbox.sh` and `scripts/run-onboarding-preview.sh`) run under a separate Bundle ID, isolated cache directory, and scripted mock AI transport—safe for local testing without touching real user data or spending API quota.

## Acknowledgments

Glossa's offline dictionary, local neural speech synthesis, native updates, and rich-article rendering are made possible by the following open-source projects and datasets:

- **Offline Dictionary Data & Pipeline**: Built from [Kaikki.org (English / Chinese Wiktionary)](https://kaikki.org/dictionary/English/) (CC BY-SA 4.0), [Open English Wordnet](https://en-word.net/) (CC BY 4.0), [Chinese Open Wordnet](https://bond-lab.github.io/cow/) (Princeton WordNet License), and [colingoldberg/morphemes](https://github.com/colingoldberg/morphemes) (MIT, word-root, cognate allomorph, and affix master dataset), processed with [lemminflect](https://github.com/bjascob/lemminflect), [wordfreq](https://github.com/rspeer/wordfreq), and [OpenCC](https://github.com/BYVoid/OpenCC).
- **Local Neural TTS**: On Apple Silicon Macs, powered by [FluidAudio](https://github.com/FluidInference/FluidAudio) (Apache-2.0) running on-demand [Kokoro-82M](https://huggingface.co/hexgrad/Kokoro-82M) weights over CoreML / ANE (CoreML graph adapted from [kokoro-coreml](https://github.com/mattmireles/kokoro-coreml); text normalization source at [text-processing-rs](https://github.com/FluidInference/text-processing-rs)).
- **Native Auto-Updates**: Powered by [Sparkle 2](https://github.com/sparkle-project/Sparkle) (MIT) for macOS update checks, EdDSA signature verification, and seamless relaunch.
- **Offline Math & Diagrams**: Bundled [KaTeX](https://github.com/KaTeX/KaTeX) (MIT) and [Mermaid](https://github.com/mermaid-js/mermaid) (MIT).
- **Scheduling & Import**: Spaced repetition uses the [FSRS (FSRS-6)](https://github.com/open-spaced-repetition/fsrs4anki) algorithm and default weights; X (Twitter) thread and Article imports use the public [FxTwitter](https://github.com/FixTweet/FxTwitter) API.

See [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md) for the full list of licenses, source links, and required `NOTICE` statements (also available in-app under **Settings → About**).

## License

This project is licensed under the [GNU General Public License v3.0 (GPL v3)](LICENSE).
