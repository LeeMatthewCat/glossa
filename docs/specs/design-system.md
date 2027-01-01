# Design System（Glossa 視覺與共用元件活規格）

> 本文件為 Glossa 的現行視覺系統與自訂元件規格，供 UI 原型（Elyx）、實作與設計檢視（含 `@apple-design`）共同對齊，避免原型或實作退回通用 macOS 原生外觀，或覆蓋已定案的自訂元件。

## 1. 三套內建主題（`ThemePalette.swift`）

Glossa 內建三套主題，所有畫面與原型一律引用語意色票，不寫死裸色碼或改回系統藍：

| 主題 | 定位 | 畫布底色 `bgCanvas` | 側邊欄底色 `bgSidebar` | 卡片底色 `bgSurface` | 主強調色 `accent` |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **暖紙（Paper，預設）** | 長時間閱讀主視覺 | `#FAF7F0` | `#F2ECE0` | `#FFFFFF` | `#8C4A27` |
| **淺色（Light）** | 明亮俐落模式 | `#F9FAFB` | `#F1F3F5` | `#FFFFFF` | `#1E293B` |
| **深色（Dark）** | 低光護眼模式 | `#121213` | `#18181A` | `#1E1E21` | `#7BA7E1` |

- 對應 Elyx 色票檔：`.scratch/tokens/colors.elyx`（暖紙預設）、`.scratch/tokens/colors-light.elyx`、`colors-dark.elyx`。
- 介面縮放：全 App 透過 `InterfaceScaler`（`interfaceZoom` / `interfaceScale`）等比例縮放字級、間距與圖示尺寸。

## 2. 主視窗與側邊欄骨架（`RootShellView.swift`）

- **側邊欄寬度**：基準 `216pt`（隨 `InterfaceScaler` 縮放），底色 `bgSidebar`，右側 1px `borderHairline` 分隔線，水平內距 `12pt`、底部內距 `14pt`。
- **品牌列**：`OnboardingFlatIconView`（`26pt`）＋ `Glossa`（`15pt` semibold）＋ 右側收合按鈕（`sidebar.left`，`26×26pt`，圓角 `6pt`）。
- **主導覽項目**（垂直間距 `3pt`，單項內距 `[8, 10]`，圓角 `8pt`，選中態底色 `bgActive`、文字與圖示 `accent`）：
  1. `文章庫`（`doc.text`）＋ 文章數量
  2. `單字庫`（`book.closed`）＋ 單字總數
  3. `詞素庫`（`character.book.closed`）＋ 詞素總數
  4. `測驗`（`rectangle.on.rectangle.angled`）＋ 待複習膠囊徽章（`hlUnknownDot` 底色、`accentInk` `11.5pt` semibold）
- **底部區塊**：
  - `SidebarNoticeStackContainerView`（`導覽列小卡` 堆疊區，貼齊分隔線上方 `10pt`，由下往上堆疊）
  - 1px `borderHairline` 水平分隔線
  - `設定`（`gearshape`，無計數）
- **特殊模式**：進入詞素測驗專注模式時自動隱藏側邊欄；一般收合側邊欄時，於左上顯示 `30×30pt` 展開按鈕，若有更新狀態於左下顯示 `32×32pt` 圓形更新指示器。

## 3. 已定案自訂元件（取代 macOS 預設控制項，見 ADR-0018）

以下元件皆為 Glossa 刻意定案的自訂視覺與互動設計，**檢視或改版時不可退回系統原生樣式**：

- **自訂 Popover 選單**：取代系統原生選單（涵蓋單字詳情 `⋯`、查詞底盤 `⋯`、單字標籤 `⋯`、詞素庫排序 `⌄`），使用無外框 `15px` SF Symbols 與語意色（`proper-dot`、`ink-secondary`、`unknown-ink`）。
- **自訂確認彈窗（`GlossaConfirmModal`）**：取代系統原生 `.alert`（圓角 `16px`、`backdropScrim` 遮罩支援點擊外部關閉、危險操作採實心 `unknown-dot` 按鈕）。
- **滑動分段控制器（`SlidingSegmentedControl`）**：**全 App 通用元件，凡膠囊／分段切換一律使用**（涵蓋設定頁外觀主題、介面縮放、字級、語速、設定分頁、單字庫與詞素庫篩選等，**不限於熟悉度切換**）。切換時一律透過 `matchedGeometryEffect` 執行連續滑動動畫（例如從第 1 項切到第 3 項時，白色或語意膠囊須順暢滑過第 2 項，不可瞬間跳換）。通用場景採白色凸起膠囊（`.neutralPrimary`：`bgSurface`＋細框＋微陰影＋`inkPrimary` 粗體）；單字熟悉度場景則保留柔和語意底色。
- **導覽列小卡（`SidebarNoticeCardView`）**：主程式側邊欄固定寬 `192px`、圓角 `14px`，支援三種核心版型（無底圖、帶插畫橫幅、進度條）與導覽專用靜態完成態（`completedQuiet`：綠勾 `100%` 進度條＋提示文字，無按鈕與 `×`），固定顯示於側邊欄設定分隔線上方 `10px`；於首次導覽 4-1 較寬設定側欄內外框寬度會自適應為 `240px`，跨畫面切回閱讀區或主側欄時平滑縮回 `192px`。
- **原地展開抽屜（`CollapsibleDrawer`）**：以裁切高度原地展開／收合，避免文字重疊與版面跳動。
- **聚焦句雙模式選取**：閱讀畫面聚焦句支援單擊查詞、拖曳反白（`selectionBackground`）搭配 `⌘C` 與自訂右鍵複製選單。

## 4. Elyx 共用原型底座與維護邊界

- **共用檔案路徑**（對應 `elyx.json`）：
  - 色票：`.scratch/tokens/colors.elyx`、`colors-light.elyx`、`colors-dark.elyx`
  - 外框與側邊欄：`.scratch/components/app-shell.elyx`
  - 共用控制項：`.scratch/components/shared-controls.elyx`
  - 導覽列小卡：`.scratch/components/sidebar-notice-card.elyx`
- **不可破壞規則（Invariants）**：
  1. 新原型一律 `import` 上述共用檔案，不重畫外框、側邊欄或共用控制項。
  2. 修改既有畫面時採 **Delta-only** 原則：於原型 `doc:` 明確標註 `[本次改動範圍]` 與 `[背景上下文／勿動]`；實作時僅套用本次改動範圍，禁止依原型背景差異覆蓋已上線的 `Sources/ReadingApp/Views/`。
  3. 階段完成並通過 `code-review` 後，若本次改動牽涉色票、側邊欄結構或共用元件，須於合併前透過 `sync-spec` 同步更新本文件與 `.scratch/tokens/`、`.scratch/components/`。
