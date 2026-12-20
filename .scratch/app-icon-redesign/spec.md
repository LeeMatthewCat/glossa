# App 圖標改版與 macOS 26／15 雙軌支援規格

## Problem Statement

目前應用程式的圖標僅提供單一舊版平面圖標檔，存在三個明顯問題：

1. **辨識度與對比度不足**：淺米褐書本疊在米白底板上，遠看容易融成一片，與 App 內部實際使用的溫潤紙張＋深皮革棕主色調脫節。
2. **缺少英文學習特徵**：書頁上只有抽象灰線，無法一眼辨識這是一款「英文閱讀與單字記憶」工具。
3. **不支援 macOS 26 外觀自訂**：在 macOS 26 上切換深色（Dark）、透明（Clear）或全紅等著色模式（Tinted）時，沒有原生分層液態玻璃（Liquid Glass）設定，容易出現灰框或層次糊掉的問題；同時應用程式仍須完整相容 macOS 15。

## Solution

以同一組分層向量圖稿作為唯一來源，為 macOS 26+ 與 macOS 15 同步產出各自最原生的圖標：

- **強化主視覺與英文學習辨識度**：保留親切的攤開書本構圖，將書封加深為 App 主色深皮革棕並加重層次陰影，搭配焦糖棕書籤帶；左頁放上經典襯線體 `Aa` 與 2 條極簡行線，右頁保留 5 條閱讀行線並對其中三段加上紅（不會）、黃（不熟）、綠（已掌握）三色螢光筆標記，直接呼應 App 內的三階熟悉度系統。
- **macOS 26 以上（原生 Liquid Glass 分層）**：輸出符合 Xcode 26.2 Icon Composer 規範的三群組分層圖標，開啟半透明與鏡面邊緣高光，並分別標註 Default、Dark 與 Mono 外觀，讓系統在全紅等著色模式與透明模式下仍保有清楚的 `Aa` 與三階重點層次。
- **macOS 15 及以前（平面柔和陰影回退）**：由同一組分層向量圖稿額外渲染一份不帶液態玻璃特效、乾淨平面帶柔和陰影的標準圓角圖標，與 macOS 15 桌面風格一致。
- **雙軌打包並存**：應用程式打包時同時攜帶新版資源目錄（供 macOS 26+ 讀取）與傳統圖標檔（供 macOS 15 讀取），且在尚未編譯新版資源目錄的環境下仍能優雅降級打包，不中斷開發流程。

## User Stories

1. As a macOS 26 user, I want the app icon to feature a high-contrast dark leather open book with a clear "Aa" and red/yellow/green highlighter marks, so that I immediately recognize it as an English reading and vocabulary app on my Dock.
2. As a macOS 26 user using Default light appearance, I want the app icon to have subtle native Liquid Glass translucency and specular highlights over a warm parchment base, so that it looks indistinguishable from Apple's first-party apps.
3. As a macOS 26 user using Dark appearance, I want the app icon background to shift to warm deep charcoal with softened pages and crisp light "Aa", so that it does not glare on a dark Dock.
4. As a macOS 26 user using Clear appearance, I want the layered book, "Aa", and highlighter marks to render cleanly as frosted glass silhouettes, so that the icon remains legible over any wallpaper.
5. As a macOS 26 user using Tinted appearance (such as applying red to all icons), I want the app icon to tint cleanly into the chosen color with bright white "Aa" and three brightness-stepped highlighter bars, so that my Dock stays cohesive without losing the icon's identity.
6. As a macOS 15 user, I want the app icon to display a crisp, flat-styled rounded squircle icon with soft shadows rather than Liquid Glass effects, so that it fits naturally alongside other macOS 15 apps.
7. As a developer maintaining this project, I want a single set of layered vector source files that generates both the macOS 26 layered icon bundle and the macOS 15 flat icon automatically, so that future visual tweaks never drift out of sync between OS versions.
8. As a developer without Xcode active in the default shell environment, I want the packaging script to gracefully bundle the macOS 15 icon when the compiled macOS 26 asset catalog is absent, while automatically including both when present, so that local builds never break.
9. As a developer with Xcode 26.2 installed locally, I want a one-command script to compile the layered icon bundle into the macOS 26 asset catalog and verify the result, so that updating the icon takes minimal manual effort.

## Implementation Decisions

- **視覺與色彩規格**：
  - 底板（Default）：溫潤紙白漸層（`#FAF7F0` 至 `#EFE8DA`）；底板（Dark）：深炭暖棕漸層（`#231F1C` 至 `#181513`）；底板（Mono / Tinted / Clear）：交由系統自動玻璃底板。
  - 書本主體：深皮革棕硬殼書封（`#8C4A27` 至 `#6B361B`）、立體分層溫白書頁與中縫陰影、焦糖皮革棕書籤帶（避免使用鮮紅搶走右頁螢光筆焦點）。
  - 英文學習前景：左頁深墨色（`#231E1A`）經典襯線體 `Aa` 與 2 條極簡灰線；右頁 5 條閱讀行線，其中三段分別疊上紅（`#D64545`）、黃（`#C98A0C`）、綠（`#2E8B57`）圓角螢光標記，呼應 App 的三階熟悉度顏色。
- **三群組分層結構（符合 Apple 最多 4 群組規範）**：
  - 群組 1：背景底板（由 Icon Composer 背景屬性控制，不在前景圖層硬畫圓角遮罩）。
  - 群組 2：書本主體（書封、書頁、書籤；Dark 模式壓低書頁亮度，Mono 模式呈中灰階立體輪廓）。
  - 群組 3：學習標記前景（`Aa` 與三色螢光塊；開啟 Liquid Glass 半透明與邊緣鏡面高光；Mono 模式下 `Aa` 為最亮純白、三色螢光塊分為三階不同亮度淺白灰）。
- **單一來源與零外部套件依賴**：
  - 所有圖層以標準向量圖（SVG）保存為唯一來源；本機渲染平面 `.icns` 使用 macOS 內建工具鏈（Swift／AppKit 或 CoreGraphics 搭配 `iconutil`），不依賴 Homebrew 或第三方 CLI 工具。
- **雙軌打包與相容性**：
  - App 資訊清單同時保留舊版圖標鍵與新版資源目錄圖標名稱鍵（當新版資源目錄存在時啟用），並在打包與產出腳本加入清楚註解說明雙軌並存的原因，不另建 ADR 或修改詞彙表。

## Testing Decisions

- **測試原則**：僅在最外層建置與打包產物接縫做黑箱驗證，不測試內部 SVG 路徑座標或繪圖實作細節。
- **自動化驗證接縫**：
  - 驗證分層 `.icon` 結構合法（設定檔為合法 JSON、群組數量符合 Apple 上限、所參照的向量圖層檔案全部存在）。
  - 驗證產出的 macOS 15 平面 `.icns` 可被系統 `iconutil` 完整解開為 10 種標準尺寸（16×16 至 512×512@2x），且尺寸正確無損。
  - 驗證打包腳本在「無新版資源目錄」與「有新版資源目錄」兩種狀態下皆能順利產出 `.app`，且資訊清單與資源檔配置正確。
- **實機視覺驗收**：使用本機 Xcode 26.2 編譯正式資源目錄並安裝 App 後，於 macOS 26.2 實機切換 Default、Dark、Clear、Tinted（全紅）四種外觀目視確認。

## Out of Scope

- 不修改 App 內部閱讀器、單字庫、字卡測驗等業務邏輯或 UI 畫面。
- 不支援使用者在 App 內自行切換多套替代圖標（Alternate App Icons）。
- 不建立 GitHub Actions 自動化 CI 編譯流程（由本機已安裝的 Xcode 26.2 執行編譯）。
- 不新增領域詞彙或獨立 ADR 文件。

## Further Notes

- 系統沙盒無法直接呼叫位於 `/Applications` 的 Xcode 26.2，因此最終 `actool` 編譯資源目錄的單行指令須由使用者在個人終端機執行一次，產出後提交進專案資源目錄即可，後續打包不再依賴 Xcode。
