# Third-Party Notices & Attributions

Glossa is licensed under the [GNU General Public License v3.0 (GPL v3)](LICENSE).  
This file documents the open-source datasets, libraries, neural speech models, lexicons, corresponding source links, and verbatim upstream license notices used in Glossa and its offline dictionary pipeline.

---

## 0. Software Update Framework

| Project | License | Source | Usage |
| --- | --- | --- | --- |
| **Sparkle (2.x)** | MIT | https://github.com/sparkle-project/Sparkle | Native macOS update detection, EdDSA (`ed25519`) signature verification, download, and relaunch framework |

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

### FluidAudio (`v0.18.7+`)
- **Component:** `FluidAudio` Swift Package (`KokoroAneManager` / CoreML ANE-v3 inference runtime)
- **Source:** https://github.com/FluidInference/FluidAudio
- **License:** Apache License, Version 2.0 (https://www.apache.org/licenses/LICENSE-2.0)
- **Copyright:** Copyright FluidInference and contributors.
- **Usage:** Native Swift 6 / CoreML / Apple Neural Engine (ANE) inference runtime linked in `ReadingApp`.

### Kokoro-82M Model, CoreML ANE-v3 Graph, and Misaki / BART G2P Resources
- **Underlying Model Weights:** `hexgrad/Kokoro-82M`
  - **Source:** https://huggingface.co/hexgrad/Kokoro-82M
  - **License:** Apache License, Version 2.0
  - **Usage:** Local neural English TTS model (28 US/UK voices), downloaded on demand by the user rather than bundled inside the app binary.
- **CoreML ANE-v3 Distribution & Misaki / BART G2P Lexicons (`us_lexicon_cache.json`, `gb_lexicon_cache.json`):**
  - **Source:** https://huggingface.co/FluidInference/kokoro-82m-coreml
  - **Misaki G2P Upstream:** https://github.com/hexgrad/misaki
  - **License:** Apache License, Version 2.0
- **Adapted CoreML Graph (`mattmireles/kokoro-coreml`):**
  - **Source:** https://github.com/mattmireles/kokoro-coreml
  - **Model:** https://huggingface.co/mattmireles/kokoro-coreml
  - **License:** Apache License, Version 2.0
  - **Verbatim Notice & License:** Retained in full in [Appendix A](#appendix-a-upstream-notice-kokoroane-v3) and [Appendix B](#appendix-b-upstream-mattmireles-license-apache-license-version-20).

### NemoTextProcessing (`text-processing-rs` v0.3.4)
- **Component:** `NemoTextProcessing.xcframework` (prebuilt Rust static library linked by `FluidAudio` for byte-exact NeMo text normalization)
- **Corresponding Source (v0.3.4):** https://github.com/FluidInference/text-processing-rs/releases/tag/v0.3.4
- **Repository:** https://github.com/FluidInference/text-processing-rs
- **License:** Apache License, Version 2.0 (with permissive Apache-2.0 / MIT transitive crates)
- **Included / Derived Works:**
  1. **NVIDIA NeMo Text Processing** — Apache License, Version 2.0  
     Compiled weighted-FST grammars and text-normalization fixtures (pinned commit `1f1263579fe57ba7ed783cad3dddee710fcc5064`).  
     Copyright (c) NVIDIA CORPORATION & AFFILIATES. Source: https://github.com/NVIDIA/NeMo-text-processing
  2. **rustfst** — MIT OR Apache-2.0  
     Copyright (c) Alexandre Caulier and the rustfst contributors. Source: https://github.com/Garvys/rustfst
  3. **flate2** — MIT OR Apache-2.0  
     Copyright (c) Alex Crichton and the flate2 contributors. Source: https://github.com/rust-lang/flate2-rs
  4. **Additional Rust Crates:** `nom`, `miniz_oxide`, `bitflags`, `anyhow` (MIT and/or Apache-2.0). Full details in `text-processing-rs`'s `THIRD-PARTY-LICENSES.md`.

### Additional Subcomponents Bundled in FluidAudio
- **FastClusterWrapper (`fastcluster`)** — BSD-2-Clause  
  - **Source:** https://danifold.net / https://github.com/FluidInference/FluidAudio/tree/main/Sources/FastClusterWrapper
  - **Copyright:** © 2011 Daniel Müllner (until v1.1.23); © Google Inc. (from v1.1.24 onward).
  - **Verbatim License:** Retained in full in [Appendix C](#appendix-c-fastclusterwrapper-bsd-2-clause-license).
- **LuxTtsG2pResources** (`luxtts_en_us_lexicon.tsv.zz` and `luxtts_en_us_g2p_aux.json`, transitive resource target packaged with `FluidAudio`'s `TTS` trait; not actively invoked by Glossa's Kokoro pipeline)
  - **Source:** https://github.com/FluidInference/FluidAudio/blob/main/ThirdPartyLicenses/LuxTtsEnglishG2P-LICENSE.md
  - Contains data derived from the following open-source works (compatible with Glossa's GPL-3.0 license):
    1. **eSpeak NG** — **GPL-3.0-or-later**  
       Copyright (C) 2005–2014 Jonathan Duddington; Copyright (C) 2015–2026 Reece H. Dunn and contributors.  
       Source: https://github.com/espeak-ng/espeak-ng | Dictionary source (`en_list`): https://github.com/rhasspy/espeak-ng  
       License text: GNU General Public License v3.0 (see Glossa's root `LICENSE` file and https://www.gnu.org/licenses/gpl-3.0.html).
    2. **FrequencyWords (2018)** — **CC-BY-SA-4.0**  
       Word frequency lists (`en_full.txt`) by Hermit Dave, derived from OpenSubtitles2018.  
       Source: https://github.com/hermitdave/FrequencyWords | License: https://creativecommons.org/licenses/by-sa/4.0/legalcode
    3. **dwyl/english-words** — **Unlicense**  
       Word keys (`words_alpha.txt`) released into the public domain.  
       Source: https://github.com/dwyl/english-words | License: https://unlicense.org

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

---

## Appendix: Verbatim Upstream Notices & License Texts

### Appendix A: Upstream `NOTICE` (KokoroANE-v3)

Retained verbatim from `FluidAudio/ThirdPartyLicenses/KokoroANE-v3/NOTICE`:

```text
This toolkit's optional adapted generator uses the optimized Core ML graph from
mattmireles/kokoro-coreml (Apache License 2.0).

Source: https://github.com/mattmireles/kokoro-coreml
Source revision: a3f1ff27b1d8683efa9976704b46cb1d96da1a4b
Model: https://huggingface.co/mattmireles/kokoro-coreml
Model revision: 9183566f294ca3f31a63fd2767cf5848bfebfd50

Modifications by FluidInference: verify convolution and linear parameters
against our checkpoint export, replace differing folded style-projection biases
and inverse-STFT kernels, add provenance metadata, and integrate with our
existing front end, masked decoder, and deterministic native source DSP.
For the Mandarin variant, transfer all convolution/linear parameters, Snake
activation scales and folded reciprocals from the separate v1.1-zh checkpoint.
See generator-provenance.json beside generated models for every changed constant.

fast_pipeline.py and the native source/STFT stage also draw architectural
inspiration from the same project. The source excitation retains this toolkit's
deterministic CoreMLSineGenV2 semantics.

Retain this notice and mattmireles-LICENSE when distributing adapted artifacts.
Underlying Kokoro weights: hexgrad/Kokoro-82M and hexgrad/Kokoro-82M-v1.1-zh,
Apache License 2.0.
```

### Appendix B: Upstream `mattmireles-LICENSE` (Apache License, Version 2.0)

Retained verbatim from `FluidAudio/ThirdPartyLicenses/KokoroANE-v3/mattmireles-LICENSE` as required by the upstream `NOTICE` above:

```text
                                 Apache License
                           Version 2.0, January 2004
                        http://www.apache.org/licenses/

   TERMS AND CONDITIONS FOR USE, REPRODUCTION, AND DISTRIBUTION

   1. Definitions.

      "License" shall mean the terms and conditions for use, reproduction,
      and distribution as defined by Sections 1 through 9 of this document.

      "Licensor" shall mean the copyright owner or entity authorized by
      the copyright owner that is granting the License.

      "Legal Entity" shall mean the union of the acting entity and all
      other entities that control, are controlled by, or are under common
      control with that entity. For the purposes of this definition,
      "control" means (i) the power, direct or indirect, to cause the
      direction or management of such entity, whether by contract or
      otherwise, or (ii) ownership of fifty percent (50%) or more of the
      outstanding shares, or (iii) beneficial ownership of such entity.

      "You" (or "Your") shall mean an individual or Legal Entity
      exercising permissions granted by this License.

      "Source" form shall mean the preferred form for making modifications,
      including but not limited to software source code, documentation
      source, and configuration files.

      "Object" form shall mean any form resulting from mechanical
      transformation or translation of a Source form, including but
      not limited to compiled object code, generated documentation,
      and conversions to other media types.

      "Work" shall mean the work of authorship, whether in Source or
      Object form, made available under the License, as indicated by a
      copyright notice that is included in or attached to the work
      (an example is provided in the Appendix below).

      "Derivative Works" shall mean any work, whether in Source or Object
      form, that is based on (or derived from) the Work and for which the
      editorial revisions, annotations, elaborations, or other modifications
      represent, as a whole, an original work of authorship. For the purposes
      of this License, Derivative Works shall not include works that remain
      separable from, or merely link (or bind by name) to the interfaces of,
      the Work and Derivative Works thereof.

      "Contribution" shall mean any work of authorship, including
      the original version of the Work and any modifications or additions
      to that Work or Derivative Works thereof, that is intentionally
      submitted to Licensor for inclusion in the Work by the copyright owner
      or by an individual or Legal Entity authorized to submit on behalf of
      the copyright owner. For the purposes of this definition, "submitted"
      means any form of electronic, verbal, or written communication sent
      to the Licensor or its representatives, including but not limited to
      communication on electronic mailing lists, source code control systems,
      and issue tracking systems that are managed by, or on behalf of,
      the Licensor for the purpose of discussing and improving the Work, but
      excluding communication that is conspicuously marked or otherwise
      designated in writing by the copyright owner as "Not a Contribution."

      "Contributor" shall mean Licensor and any individual or Legal Entity
      on behalf of whom a Contribution has been received by Licensor and
      subsequently incorporated within the Work.

   2. Grant of Copyright License. Subject to the terms and conditions of
      this License, each Contributor hereby grants to You a perpetual,
      worldwide, non-exclusive, no-charge, royalty-free, irrevocable
      copyright license to reproduce, prepare Derivative Works of,
      publicly display, publicly perform, sublicense, and distribute the
      Work and such Derivative Works in Source or Object form.

   3. Grant of Patent License. Subject to the terms and conditions of
      this License, each Contributor hereby grants to You a perpetual,
      worldwide, non-exclusive, no-charge, royalty-free, irrevocable
      (except as stated in this section) patent license to make, have made,
      use, offer to sell, sell, import, and otherwise transfer the Work,
      where such license applies only to those patent claims licensable
      by such Contributor that are necessarily infringed by their
      Contribution(s) alone or by combination of their Contribution(s)
      with the Work to which such Contribution(s) was submitted. If You
      institute patent litigation against any entity (including a
      cross-claim or counterclaim in a lawsuit) alleging that the Work
      or a Contribution incorporated within the Work constitutes direct
      or contributory patent infringement, then any patent licenses
      granted to You under this License for that Work shall terminate
      as of the date such litigation is filed.

   4. Redistribution. You may reproduce and distribute copies of the
      Work or Derivative Works thereof in any medium, with or without
      modifications, and in Source or Object form, provided that You
      meet the following conditions:

      (a) You must give any other recipients of the Work or
          Derivative Works a copy of this License; and

      (b) You must cause any modified files to carry prominent notices
          stating that You changed the files; and

      (c) You must retain, in the Source form of any Derivative Works
          that You distribute, all copyright, patent, trademark, and
          attribution notices from the Source form of the Work,
          excluding those notices that do not pertain to any part of
          the Derivative Works; and

      (d) If the Work includes a "NOTICE" text file as part of its
          distribution, then any Derivative Works that You distribute must
          include a readable copy of the attribution notices contained
          within such NOTICE file, excluding those notices that do not
          pertain to any part of the Derivative Works, in at least one
          of the following places: within a NOTICE text file distributed
          as part of the Derivative Works; within the Source form or
          documentation, if provided along with the Derivative Works; or,
          within a display generated by the Derivative Works, if and
          wherever such third-party notices normally appear. The contents
          of the NOTICE file are for informational purposes only and
          do not modify the License. You may add Your own attribution
          notices within Derivative Works that You distribute, alongside
          or as an addendum to the NOTICE text from the Work, provided
          that such additional attribution notices cannot be construed
          as modifying the License.

      You may add Your own copyright statement to Your modifications and
      may provide additional or different license terms and conditions
      for use, reproduction, or distribution of Your modifications, or
      for any such Derivative Works as a whole, provided Your use,
      reproduction, and distribution of the Work otherwise complies with
      the conditions stated in this License.

   5. Submission of Contributions. Unless You explicitly state otherwise,
      any Contribution intentionally submitted for inclusion in the Work
      by You to the Licensor shall be under the terms and conditions of
      this License, without any additional terms or conditions.
      Notwithstanding the above, nothing herein shall supersede or modify
      the terms of any separate license agreement you may have executed
      with Licensor regarding such Contributions.

   6. Trademarks. This License does not grant permission to use the trade
      names, trademarks, service marks, or product names of the Licensor,
      except as required for reasonable and customary use in describing the
      origin of the Work and reproducing the content of the NOTICE file.

   7. Disclaimer of Warranty. Unless required by applicable law or
      agreed to in writing, Licensor provides the Work (and each
      Contributor provides its Contributions) on an "AS IS" BASIS,
      WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or
      implied, including, without limitation, any warranties or conditions
      of TITLE, NON-INFRINGEMENT, MERCHANTABILITY, or FITNESS FOR A
      PARTICULAR PURPOSE. You are solely responsible for determining the
      appropriateness of using or redistributing the Work and assume any
      risks associated with Your exercise of permissions under this License.

   8. Limitation of Liability. In no event and under no legal theory,
      whether in tort (including negligence), contract, or otherwise,
      unless required by applicable law (such as deliberate and grossly
      negligent acts) or agreed to in writing, shall any Contributor be
      liable to You for damages, including any direct, indirect, special,
      incidental, or consequential damages of any character arising as a
      result of this License or out of the use or inability to use the
      Work (including but not limited to damages for loss of goodwill,
      work stoppage, computer failure or malfunction, or any and all
      other commercial damages or losses), even if such Contributor
      has been advised of the possibility of such damages.

   9. Accepting Warranty or Additional Liability. While redistributing
      the Work or Derivative Works thereof, You may choose to offer,
      and charge a fee for, acceptance of support, warranty, indemnity,
      or other liability obligations and/or rights consistent with this
      License. However, in accepting such obligations, You may act only
      on Your own behalf and on Your sole responsibility, not on behalf
      of any other Contributor, and only if You agree to indemnify,
      defend, and hold each Contributor harmless for any liability
      incurred by, or claims asserted against, such Contributor by reason
      of your accepting any such warranty or additional liability.

   END OF TERMS AND CONDITIONS
```

### Appendix C: `FastClusterWrapper` (BSD-2-Clause License)

```text
Copyright:
  * Until package version 1.1.23: © 2011 Daniel Müllner <https://danifold.net>
  * All changes from version 1.1.24 on: © Google Inc. <https://www.google.com>
All rights reserved.

Redistribution and use in source and binary forms, with or without modification,
are permitted provided that the following conditions are met:

  * Redistributions of source code must retain the above copyright notice, this
    list of conditions and the following disclaimer.
  * Redistributions in binary form must reproduce the above copyright notice,
    this list of conditions and the following disclaimer in the documentation
    and/or other materials provided with the distribution.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS" AND
ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED
WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE LIABLE FOR
ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES
(INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES;
LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON
ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
(INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS
SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
```
