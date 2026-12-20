# 離線參考詞典打包工具（`dict-builder`）

將開源英文詞彙資料編譯為單一唯讀 SQLite，供 `ReadingCore` 離線查詞。詳細參數請執行 `python3.12 tools/dict-builder/build_dict.py --help`。

## 常用指令

```bash
# 範例詞典（免網路、免額外套件）＋驗證＋測試
python3.12 tools/dict-builder/build_dict.py --mode sample --output data/sample_reference.sqlite
python3.12 tools/dict-builder/verify_dict.py --db data/sample_reference.sqlite
python3.12 -m unittest discover tools/dict-builder

# 完整詞典（需先於 tools/dict-builder/.venv 安裝 requirements.txt 並下載 wn 的 oewn:2024）
python tools/dict-builder/build_dict.py --mode full --max-entries 28000 --output data/reference.sqlite

# 字根母表建置與繁中補齊（Phase 6-1）
python3.12 tools/dict-builder/root_master.py --output tools/dict-builder/data/root_master.json --parse-only --validate
python3.12 tools/dict-builder/root_master.py --output tools/dict-builder/data/root_master.json --enrich-zh --dry-run

# 全詞典批次字根掃描與抽檢報告（先試跑 100 字再跑全量）
python3.12 tools/dict-builder/root_scanner.py --db data/reference.sqlite --master tools/dict-builder/data/root_master.json --pilot 100 --dry-run
```

## 開源資料來源與授權鳴謝

| 資料來源 / 套件 | 授權條款 | 用途 |
| --- | --- | --- |
| [Kaikki.org (English Wiktionary)](https://kaikki.org/dictionary/English/) | CC BY-SA 4.0 | 核心英文詞條、IPA 音標、繁體中文翻譯與例句 |
| [Open English Wordnet (OEWN)](https://en-word.net/) | CC BY 4.0 | 同詞族衍生詞與語意相近字 |
| [colingoldberg/morphemes](https://github.com/colingoldberg/morphemes) | MIT | 開源英文字根、同源變體與字綴標準母表 |
| [lemminflect](https://github.com/bjascob/lemminflect) | MIT | 動詞三態、進行式、名詞複數與比較級詞形變化 |
| [wordfreq](https://github.com/rspeer/wordfreq) | Apache-2.0 / CC BY-SA 4.0 | 英文詞頻排序與冷門詞過濾 |
| [OpenCC](https://github.com/BYVoid/OpenCC) | Apache-2.0 | 簡繁詞彙轉換（台灣繁體中文 `s2twp`） |

> CC BY-SA 4.0 僅適用於詞典資料內容本身，不約束 App 程式碼；App 設定頁讀取 `metadata.licenses` 顯示完整授權鳴謝。
