# YuanyuAI Quota Skill

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](https://opensource.org/licenses/MIT)

> Claude Code skill for monitoring YuanyuAI API key usage (rate limit / quota) — uses the official [`/api/query-quota`](https://yuanyuaicloud.cn/api/query-quota) endpoint.

**✅ 2026-11-11 — 本 skill 已恢復運作。** 官方重新開放 `GET /api/query-quota`，repo 解封並同步更新。

即時查詢 YuanyuAI API Key 嘅用量限制，支援自動用量提醒。

## What's New

- **2026-12-03 · cc-switch 範本產生器** — 新頁面 [`docs/cc-switch/`](https://ricehung29.github.io/yuanyuai-quota-skill/cc-switch/)：
  揀「剩餘／已用 × 次數／百分比」同「邊幾行」，即刻生成可貼入 cc-switch 嘅 JS；離線測試加至 5 個 case
- **2026-12-03 · 密鑰衛生** — `.env` 入 `.gitignore`，輸出用 `mask_key()` 遮蔽；新增 `$YUANYUAI_API_KEY` 環境變數支援同 `--version`
- **2026-11-11 · 解除封存** — 官方 API 查詢恢復，repo 重新上線（詳見 [Changelog](#changelog)）
- **API 查詢回歸** — 官方已開放 `GET /api/query-quota`（免登入，只需 `Authorization: Bearer`），skill 解除封存
- **週限額顯示** — 新增 `weeklyLimit` / `weeklyBilled` / `nextWeeklyReset` 支援（週限月卡、svip 計劃）
- **30 秒刷新** — 跟隨官方建議嘅查詢頻率（`--interval 30`）
- **Web 面板轉向** — GitHub Pages 舊面板因 CORS 同源限制，改為跳轉官方 [`yuanyuaicloud.cn/query-quota`](https://yuanyuaicloud.cn/query-quota)

## Features

- 📊 **完整報告** — 用量統計、消耗速率、時間資訊
- 📝 **單行輸出** — 百分比 + 倍率 + 重置倒數
- ⚠️ **自動提醒** — 用量超過 30% 時自動提示
- 🔒 **安全儲存** — Key 唔會存喺 repo 內
- ⏱️ **快取機制** — 15 分鐘內唔重複查詢，唔 spam API
- 🌐 **官方網頁面板** — [`yuanyuaicloud.cn/query-quota`](https://yuanyuaicloud.cn/query-quota)（本 repo 嘅 GitHub Pages 舊面板已改為跳轉）

## Quick Start

### 1. 安裝前置工具

```bash
# macOS
brew install jq bc

# Linux
sudo apt install jq bc
```

### 2. 安裝 Skill

```bash
# Clone 到你的專案
cd your-project
git clone https://github.com/ricehung29/yuanyuai-quota-skill.git .claude/skills/yuanyuai-quota --depth 1
```

Claude Code 會自動由 `.claude/skills/<name>/SKILL.md` 載入，用 `/yuanyuai-quota` 呼叫。

### 3. 自動用量提醒（可選）

在 `.claude/settings.local.json` 加入 hook：

```json
{
  "hooks": {
    "PostToolUse": [
      {
        "matcher": "Bash|Edit|Write",
        "hooks": [
          {
            "type": "command",
            "command": ".claude/skills/yuanyuai-quota/yuanyuai-quota.sh --hook"
          }
        ]
      }
    ]
  }
}
```

### 4. 儲存 API Key

```
/yuanyuai-quota --save sk-xxxxx
```

## 用法

| 命令 | 說明 |
|---|---|
| `/yuanyuai-quota` | 互動模式 |
| `/yuanyuai-quota --save sk-xxxxx` | 儲存 Key 並查詢 |
| `/yuanyuai-quota --check` | 完整報告 |
| `/yuanyuai-quota --oneline` | 單行輸出 |
| `/yuanyuai-quota --interval 30` | 監控模式（預設每 30 秒刷新，官方建議值） |
| `/yuanyuai-quota --serve [port]` | 本機網頁面板（繞過 CORS，見下方） |

## 自動用量提醒

設定 hook 後，每次對話自動檢查：

| 用量 | 行為 |
|---|---|
| > 30% | 顯示黃色提醒 ⚠️ |
| ≤ 30% | 靜默，唔干擾 |

快取 15 分鐘，唔會每次都打 API。

## 範例輸出

**完整報告：**
```
  🔑 Key: kimi-k3-1000次-k8pw87
  ● ✓ 正常

  剩餘額度
   25%  剩餘 750 次
  ／ 1,000 次總額度 · 已用 250 次

  📊 詳細數據
  │ 計費請求    │ 250 │ 實際請求 │ 125 │ 當前倍率 │ ×2 │

  📅 本週額度
  已用 1,851 / 12,000 次 · 剩餘 10,149 次
  週重置: 11/16 00:00
```

**單行模式：**
```
25.0% used (250/1000) ×2 (13:00-18:59) - reset in 03:44
```

**自動提醒（> 30%）：**
```
⚠️  YuanyuAI 用量提醒
   35.2% used (1056/3000) ×2 (13:00-18:59)
   Reset in: 1h 20m
```

## 測試

```bash
./test.sh   # 用 stub curl 跑 4 個 case，唔會打真 API
```

## cc-switch 用量查詢範本

cc-switch（[farion1231/cc-switch](https://github.com/farion1231/cc-switch)）嘅「用量查詢 → 自訂範本」
可以直接用本 repo 嘅 `/api/query-quota`，喺供應商卡片上面顯示 5 小時同每週額度。

### 設定步驟

1. 開[範本產生器](https://ricehung29.github.io/yuanyuai-quota-skill/cc-switch/)，揀好兩樣：
   - **卡片數字**：`剩餘 · 次數` / `剩餘 · 百分比` / `已用 · 次數` / `已用 · 百分比`
   - **顯示邊幾行**：`5小時 + 每週` / `只顯示 5 小時` / `只顯示每週`
2. 按 **複製**，攞到成段 JS
3. cc-switch → 供應商 → 編輯 → 「用量查詢」
   - 範本：揀 **自訂**
   - 貼上整段 JS
   - `{{baseUrl}}` = `https://yuanyuaicloud.cn`
   - `{{apiKey}}` = 你張卡嘅 Key（cc-switch 自己會代入，唔需要喺範本寫死）
   - 查詢間隔：`1 分鐘`（官方建議 30 秒亦可）
4. 存檔，卡片右上角就會見到兩行額度

### 點解要生成範本，唔可以直接寫？

cc-switch 嘅卡片渲染邏輯（`src/components/UsageFooter.tsx` `planLine`）有幾個硬限制：

| 限制 | 影響 | 範本點應對 |
|---|---|---|
| 卡片只印 `unit` + 一個數字 | `planName`、`extra` 唔會出現喺卡片 | 回傳**兩筆** UsageData（5小時／每週各一），窗口名塞入 `unit` |
| 有 `remaining` 就寫「餘額」，冇先寫「已使用」 | 「已用」模式會被寫成「餘額」 | 已用模式**完全唔回** `remaining` |
| 進度條一律用 `remaining / total` 畫 | 冇 `remaining` 就畫滿 | 要條有意思就揀「剩餘」；顏色由 cc-switch 固定（綠／<20% 橙／0% 紅），範本改唔到 |
| 多筆資料嘅 `detail` 會 join 埋一齊 | 兩行數字容易睇亂 | 每行自己嘅 detail 排最前 |

### 範本入面嘅兩個開關

生成之後仲可以直接改，唔需要再開網頁：

```js
var VALUE = "left-count";  // left-count | left-percent | used-count | used-percent
var ROWS  = "both";        // both | window | weekly
```

唔用 `/api/usage`（POST）—— YuanyuAI 冇嗰個端點，只認 `GET /api/query-quota`。
cc-switch 用 Rust 發請求，唔受瀏覽器 CORS 限制，所以唔需要 `--serve` relay。

## Web UI

官方面板：[`https://yuanyuaicloud.cn/query-quota`](https://yuanyuaicloud.cn/query-quota)

### 本機面板（`--serve`）

API 嘅 `Access-Control-Allow-Origin` 鎖定為 `https://yuanyuaicloud.cn`，所以 GitHub Pages 上面嘅
`docs/index.html` 直接 fetch 一定會被瀏覽器攔截（`curl` 唔受影響）。想用網頁面板就開本機 relay：

```bash
./yuanyuai-quota.sh --serve          # 預設 port 8787
./yuanyuai-quota.sh --serve 9000     # 自訂 port
```

佢會印出一條 `http://127.0.0.1:8787/?relay=<token>` 連結，貼落瀏覽器就見到完整面板。

- Key 只留喺本機 server，瀏覽器手上只有一次性 token —— 網頁攞唔到 Key
- 只 bind `127.0.0.1`，其他機連唔到
- Token 每次重開都唔同；`Ctrl+C` 停止

> GitHub Pages 版本仍然保留。無法直連時，頁面會提供**貼上 curl 結果**嘅輸入框 —— 喺終端機跑一次
> `curl 'https://yuanyuaicloud.cn/api/query-quota' -H 'Authorization: Bearer YOUR_API_KEY'`，
> 將印出嘅 JSON 貼落去就即刻渲染（key 唔會離開瀏覽器）；另外亦有 `--serve` 同官方面板兩條路。

## Key 來源

按以下次序取 Key，先到先用：

1. `--save sk-xxxx` 或直接傳入位置參數
2. `~/.config/peanutking/yuanyuai_key`
3. `$YUANYUAI_API_KEY` 環境變數（適合 CI／一次性 shell）

```bash
export YUANYUAI_API_KEY=sk-xxxx
./yuanyuai-quota.sh --oneline        # 唔會再問你 Key
```

只有喺終端機（TTY）執行時先會彈互動輸入；喺 hook／script 入面冇 Key 就直接報錯，唔會卡住。

## 安全

- API 只查詢該 Key 對應嘅套餐，唔會回傳帳號餘額、訂單或其他 Key
- 官方建議每 30 秒查詢一次
- API Key 儲存喺 `~/.config/peanutking/yuanyuai_key`
- 權限 `chmod 600`，僅 owner 可讀寫
- 唔會被 git 追蹤

## Changelog

### 2026-12-03 — cc-switch 範本產生器

- 新增 [`docs/cc-switch/`](https://ricehung29.github.io/yuanyuai-quota-skill/cc-switch/)：揀好顯示方式即刻生成 ready-to-paste JS
- 兩行顯示：回傳兩筆 UsageData，窗口名放 `unit`，卡片見到「次 · 5小時」／「次 · 每週」
- 剩餘／已用 × 次數／百分比四個組合；`已用` 模式唔回 `remaining`，cc-switch 先會寫「已使用」
- 加 `--version`、`$YUANYUAI_API_KEY` 環境變數；互動輸入只在 TTY 觸發
- `test.sh` 加至 5 個 case（新增 env var 路徑，並斷言明文唔會漏出）

### 2026-12-03 — 密鑰衛生

- 加 `.gitignore`：`.env`、`*.key`、`yuanyuai_key`、`secrets/` 一律唔入 repo
- 加 `.env.example` 做樣板（唔含真 key）
- 腳本輸出改用 `mask_key()`：只印 `sk-••••••nms8`，唔再露 8–12 字元明文

### 2026-12-02 — 網頁面板回歸（本機 relay）

- 新增 `--serve`：本機 relay + 一次性 token，繞過 CORS 用返 `docs/index.html`
- 面板修正：真實套餐名（`group`）、`rateLimit: 0` 顯示「不限量」、已過期 Key 顯示 ❌
- CLI 狀態點同摘要會顯示「已過期」

### 2026-11-11 — 解除封存，skill 回歸 ✅

官方重新支援 API 查詢額度，免登入：

```bash
curl 'https://yuanyuaicloud.cn/api/query-quota' \
  -H 'Authorization: Bearer YOUR_API_KEY'
```

- 🟢 **Skill 恢復運作** — repo 由封存狀態復原，`/yuanyuai-quota` 可正常查詢
- 🟢 **修好 `billedCalls`** — 舊版只讀 `windowCalls`，API 改欄位後 hook 模式靜默失效；現以 `billedCalls` 優先，`windowCalls` 作 fallback
- 🟢 **新增週限額** — 顯示 `weeklyLimit` / `weeklyBilled` / `nextWeeklyReset`（週限月卡、svip 計劃）
- 🟢 **修好不限量計劃** — `rateLimit: 0` 唔再除零，顯示「不限量」（svip）
- 🟢 **`test.sh`** — 4 個離線 stub case（有上限 / 不限量 / 舊欄位 / API 錯誤），唔會打真 API
- 🟡 **Web 面板改為轉向** — CORS 仍鎖定 `https://yuanyuaicloud.cn`，GitHub Pages 無法直接查詢，`docs/index.html` 改為跳轉官方面板；CLI 用 `curl` 唔受 CORS 影響，所以 skill 照用
- 🟡 **文件修正** — hook event `post_tool_use` → `PostToolUse`，指令 `/quota` → `/yuanyuai-quota`

### 2026-08-04 — 封存

YuanyuAI 將 API CORS 鎖為同源，第三方頁面無法跨域查詢，repo 一度封存。
事後確認：受影響嘅只有瀏覽器面板，`curl` 一直無問題 —— 所以 11-11 官方重開 API 後即刻復原。

## License

MIT License - 自由使用、修改、分享

## Author

Made by [Rice Hung](https://github.com/ricehung)