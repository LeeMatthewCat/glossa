# 離線參考詞典資料打包工具（`dict-builder`）

本工具用來將免費開源英文詞彙資料編譯為單一唯讀 SQLite 離線參考詞典，供 macOS／iOS 核心模組（`ReadingCore`）零網路、毫秒級離線查詢使用。

## 快速開始

### 1. 產生範例詞典（`--mode sample`，免網路、免額外套件）

使用 Python 3.12 標準函式庫即可在 1 秒內產出含 ~180 個核心單字與完整詞形／關聯字的範例詞典：

```bash
python3.12 tools/dict-builder/build_dict.py \
  --mode sample \
  --output data/sample_reference.sqlite
```

### 2. 驗證詞典品質契約（`verify_dict.py`）

檢查資料表結構、外鍵完整性、常見不規則動詞／詞形反查、所有詞條與關聯字必備繁中釋義與詞性、以及同義／形似上限規則：

```bash
python3.12 tools/dict-builder/verify_dict.py \
  --db data/sample_reference.sqlite
```

### 3. 執行自動化測試

```bash
python3.12 -m unittest discover tools/dict-builder
```

## 完整詞典建置（`--mode full`，約 25,000～30,000 核心單字）

完整模式整合 Kaikki.org 英文維基詞典 JSONL、OpenCC（`s2twp` 台灣繁體慣用語）、`lemminflect`、Open English Wordnet（`wn`）、`wordfreq` 與 Damerau-Levenshtein 形似字計算。

建議將虛擬環境建立於 `tools/dict-builder/.venv`（已排除於 git）：

```bash
python3.12 -m venv tools/dict-builder/.venv
source tools/dict-builder/.venv/bin/activate
pip install -r tools/dict-builder/requirements.txt

# 下載 Open English Wordnet 詞網（僅需執行一次）
python -c "import wn; wn.download('oewn:2024')"

# 使用本機 Kaikki JSONL（或省略 --kaikki-jsonl 由腳本自動下載）建置完整詞典
python tools/dict-builder/build_dict.py \
  --mode full \
  --kaikki-jsonl /path/to/kaikki.org-dictionary-English.jsonl.gz \
  --max-entries 28000 \
  --output data/reference.sqlite

# 驗證建置成果
python tools/dict-builder/verify_dict.py --db data/reference.sqlite
```

## 開源資料來源與授權鳴謝

| 資料來源 / 套件 | 授權條款 | 用途 |
| --- | --- | --- |
| [Kaikki.org (English Wiktionary)](https://kaikki.org/dictionary/English/) | CC BY-SA 4.0 | 核心英文詞條、IPA 音標、繁體中文翻譯與例句 |
| [Open English Wordnet (OEWN)](https://en-word.net/) | CC BY 4.0 | 同詞族衍生詞與語意相近字 |
| [lemminflect](https://github.com/bjascob/lemminflect) | MIT | 動詞三態、進行式、名詞複數與比較級詞形變化 |
| [wordfreq](https://github.com/rspeer/wordfreq) | Apache-2.0 / CC BY-SA 4.0 | 英文詞頻排序與冷門詞過濾 |
| [OpenCC](https://github.com/BYVoid/OpenCC) | Apache-2.0 | 簡繁詞彙轉換（台灣繁體中文 `s2twp`） |

> 註：CC BY-SA 4.0 授權僅適用於詞典資料內容本身，不約束 App 程式碼；App 設定頁可讀取 `metadata.licenses` 欄位顯示完整授權鳴謝。
