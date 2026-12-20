# 03: 以 Xcode 26.2 編譯 `Assets.car` 並完成四種外觀實機驗收

**What to build:** 在本機透過已安裝的 Xcode 26.2（內建 Icon Composer 與 `actool`）檢視並依需要微調玻璃透明感與光澤，執行一鍵編譯腳本產出正式 macOS 26 資源目錄並納入專案，重新打包安裝應用程式後，於 macOS 26.2 實機確認四種系統外觀與 macOS 15 平面回退檔皆正常呈現。

**Blocked by:** 02: 產出 macOS 26 Liquid Glass 分層 `.icon` 並接入雙軌編譯與打包流程

**Status:** ready-for-agent

- [ ] 使用 Xcode 26.2 內建 Icon Composer 開啟 `.icon` 無格式錯誤，必要時微調半透明度與邊緣高光
- [ ] 執行一鍵編譯腳本成功產出正式資源目錄並存放於專案資源資料夾
- [ ] 重新執行 App 打包腳本後，應用程式套件內同時包含 macOS 26 資源目錄與 macOS 15 傳統圖標檔，且資訊清單雙鍵皆正確寫入
- [ ] 於 macOS 26.2 實際切換 Default、Dark、Clear、Tinted（全紅）四種外觀，確認液態玻璃質感、`Aa` 與紅黃綠三條螢光標記皆清晰無灰框
