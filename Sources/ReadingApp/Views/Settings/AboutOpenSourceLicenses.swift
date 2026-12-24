import Foundation
import ReadingCore

public struct AboutLicenseItem: Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let license: String
    public let url: String?
    public let linkLabel: String
    public let isHighlightedLink: Bool
    public let note: String?

    public init(
        id: String? = nil,
        name: String,
        license: String,
        url: String?,
        linkLabel: String = "來源 ↗",
        isHighlightedLink: Bool = false,
        note: String?
    ) {
        self.id = id ?? name
        self.name = name
        self.license = license
        self.url = url
        self.linkLabel = linkLabel
        self.isHighlightedLink = isHighlightedLink
        self.note = note
    }

    public var asLicenseAttribution: LicenseAttribution {
        LicenseAttribution(name: name, license: license, url: url, note: note)
    }
}

public struct AboutLicenseSection: Identifiable, Equatable, Sendable {
    public let id: String
    public let headingPrefix: String
    public let items: [AboutLicenseItem]

    public var title: String {
        "\(headingPrefix)（\(items.count) 項）"
    }
}

/// Phase 7-1 (#154 / ADR-0014): 與 `THIRD-PARTY-NOTICES.md` 逐項對齊的完整 19 項開源授權清冊。
public enum AboutLicenseCatalog {
    public static let projectLicenses: [AboutLicenseItem] = [
        AboutLicenseItem(
            name: "Glossa",
            license: "GNU GPL v3",
            url: "https://github.com/LeeMatthewCat/glossa",
            linkLabel: "GitHub 倉庫 ↗",
            isHighlightedLink: true,
            note: "作者：LeeMatthewCat · 原生 macOS 英文精讀與詞彙記憶工作台（LeeMatthewCat/glossa）。"
        )
    ]

    public static let updateFrameworkLicenses: [AboutLicenseItem] = [
        AboutLicenseItem(
            name: "Sparkle (2.x)",
            license: "MIT",
            url: "https://github.com/sparkle-project/Sparkle",
            note: "macOS 原生自動偵測、EdDSA 簽章驗證與下載重啟更新框架。"
        )
    ]

    public static let localTTSLicenses: [AboutLicenseItem] = [
        AboutLicenseItem(
            name: "FluidAudio (v0.18.7+)",
            license: "Apache-2.0",
            url: "https://github.com/FluidInference/FluidAudio",
            note: "Apple Silicon 本機離線 CoreML / ANE 神經語音推理框架（KokoroAneManager ANE-v3）。"
        ),
        AboutLicenseItem(
            name: "NemoTextProcessing (text-processing-rs v0.3.4)",
            license: "Apache-2.0 / MIT",
            url: "https://github.com/FluidInference/text-processing-rs/releases/tag/v0.3.4",
            note: "對應原始碼公開於 FluidInference/text-processing-rs（含 NVIDIA NeMo Text Processing、rustfst、flate2 英文文字正規化引擎）。"
        ),
        AboutLicenseItem(
            name: "Kokoro-82M 模型、CoreML ANE-v3 與 Misaki / BART G2P",
            license: "Apache-2.0",
            url: "https://huggingface.co/FluidInference/kokoro-82m-coreml",
            note: "底層權重源自 hexgrad/Kokoro-82M，CoreML 最佳化圖源自 mattmireles/kokoro-coreml（保留上游 NOTICE 與 mattmireles-LICENSE），搭配 Misaki 美式／英式詞庫與 BART G2P。"
        ),
        AboutLicenseItem(
            name: "FastClusterWrapper",
            license: "BSD-2-Clause",
            url: "https://github.com/FluidInference/FluidAudio/tree/main/Sources/FastClusterWrapper",
            note: "FluidAudio 內附之階層分群函式庫（Copyright © 2011 Daniel Müllner / Google Inc.）。"
        ),
        AboutLicenseItem(
            name: "LuxTtsG2pResources",
            license: "GPL-3.0-or-later / CC-BY-SA-4.0 / Unlicense",
            url: "https://github.com/FluidInference/FluidAudio/blob/main/ThirdPartyLicenses/LuxTtsEnglishG2P-LICENSE.md",
            note: "FluidAudio 隨附詞庫資源：eSpeak NG（GPL-3.0-or-later）、FrequencyWords（CC-BY-SA-4.0）、dwyl/english-words（Unlicense），完整聲明詳見根目錄 THIRD-PARTY-NOTICES.md。"
        )
    ]

    public static let fallbackDictionaryLicenses: [AboutLicenseItem] = [
        AboutLicenseItem(
            name: "Kaikki.org (English Wiktionary)",
            license: "CC BY-SA 4.0",
            url: "https://kaikki.org/dictionary/English/",
            note: "核心英文詞條、IPA 音標、英文／繁體中文釋義、例句與片語。"
        ),
        AboutLicenseItem(
            name: "Kaikki.org (Chinese Wiktionary / 中文維基詞典)",
            license: "CC BY-SA 4.0",
            url: "https://kaikki.org/dictionary/rawdata.html",
            note: "英文詞條之台灣繁體中文釋義補齊來源。"
        ),
        AboutLicenseItem(
            name: "Open English Wordnet (OEWN)",
            license: "CC BY 4.0",
            url: "https://en-word.net/",
            note: "衍生詞性詞族與精選同義字關聯。"
        ),
        AboutLicenseItem(
            name: "Chinese Open Wordnet (omw-cmn)",
            license: "Princeton WordNet License",
            url: "https://bond-lab.github.io/cow/",
            note: "開源中文詞網（透過 OEWN 跨語言同義詞集補齊台灣繁體中文釋義）。"
        ),
        AboutLicenseItem(
            name: "colingoldberg/morphemes",
            license: "MIT",
            url: "https://github.com/colingoldberg/morphemes",
            note: "開源英文字根、同源變體與字綴標準母表。"
        ),
        AboutLicenseItem(
            name: "lemminflect",
            license: "MIT",
            url: "https://github.com/bjascob/lemminflect",
            note: "英文詞形變化表與原型反查索引。"
        ),
        AboutLicenseItem(
            name: "wordfreq",
            license: "Apache-2.0 / CC BY-SA 4.0",
            url: "https://github.com/rspeer/wordfreq",
            note: "英文詞頻分級與核心常用詞篩選。"
        ),
        AboutLicenseItem(
            name: "OpenCC",
            license: "Apache-2.0",
            url: "https://github.com/BYVoid/OpenCC",
            note: "繁體中文與台灣常用詞彙轉換（s2twp）。"
        )
    ]

    public static let webRendererAndAlgorithmLicenses: [AboutLicenseItem] = [
        AboutLicenseItem(
            name: "KaTeX",
            license: "MIT",
            url: "https://github.com/KaTeX/KaTeX",
            note: "文章內離線 LaTeX 數學公式渲染引擎。"
        ),
        AboutLicenseItem(
            name: "Mermaid",
            license: "MIT",
            url: "https://github.com/mermaid-js/mermaid",
            note: "文章內離線流程圖與架構圖表渲染引擎。"
        ),
        AboutLicenseItem(
            name: "FSRS (FSRS-6)",
            license: "MIT",
            url: "https://github.com/open-spaced-repetition/fsrs4anki",
            note: "間隔重複記憶排程演算法與預設權重（純 Swift 實作於 FSRSEngine.swift）。"
        ),
        AboutLicenseItem(
            name: "FxTwitter",
            license: "MIT",
            url: "https://github.com/FixTweet/FxTwitter",
            note: "匯入 X（Twitter）串文與長文章所使用之公開 API 專案。"
        )
    ]

    public static func sections(dictionaryLicenses: [LicenseAttribution]) -> [AboutLicenseSection] {
        let resolvedDictItems: [AboutLicenseItem]
        if dictionaryLicenses.count >= fallbackDictionaryLicenses.count {
            resolvedDictItems = dictionaryLicenses.map { attr in
                AboutLicenseItem(
                    name: attr.name,
                    license: attr.license,
                    url: attr.url,
                    note: attr.note
                )
            }
        } else {
            resolvedDictItems = fallbackDictionaryLicenses
        }

        return [
            AboutLicenseSection(id: "project", headingPrefix: "本專案", items: projectLicenses),
            AboutLicenseSection(id: "sparkle", headingPrefix: "軟體更新框架", items: updateFrameworkLicenses),
            AboutLicenseSection(id: "tts", headingPrefix: "本機 TTS 朗讀引擎與語音模型", items: localTTSLicenses),
            AboutLicenseSection(id: "dict", headingPrefix: "離線開源詞典與語料資料", items: resolvedDictItems),
            AboutLicenseSection(id: "web-algo", headingPrefix: "內建離線網頁渲染套件與演算法鳴謝", items: webRendererAndAlgorithmLicenses)
        ]
    }

    public static func allAttributions(dictionaryLicenses: [LicenseAttribution]) -> [LicenseAttribution] {
        sections(dictionaryLicenses: dictionaryLicenses).flatMap { $0.items.map(\.asLicenseAttribution) }
    }
}
