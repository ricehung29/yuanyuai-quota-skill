---
name: yuanyuai-quota
description: 即時查詢同監控 YuanyuAI API Key 嘅用量限制 (rate limit / quota)
---

# YuanyuAI Quota — API Key 用量監控

即時查詢同監控 YuanyuAI API Key 嘅用量限制。

## 用法

- `/yuanyuai-quota` — 查詢已儲存嘅 API Key 用量
- `/yuanyuai-quota sk-xxxxx` — 用指定 Key 查詢
- `/yuanyuai-quota --save sk-xxxxx` — 儲存 Key 並查詢
- `/yuanyuai-quota --check` — 用已儲存 Key 查詢（完整報告）
- `/yuanyuai-quota --oneline` — 單行輸出（百分比 + 速率 + 重置倒數）
- `/yuanyuai-quota --hook` — Hook 模式（用於自動提醒）
- `/yuanyuai-quota --interval 30` — 每 30 秒自動刷新監控
- `/yuanyuai-quota --serve [port]` — 本機網頁面板（繞過 CORS，預設 port 8787）
- `/yuanyuai-quota --dry-run` — 只印會用邊個 Key（已遮蔽），唔查 API
- `/yuanyuai-quota --version` — 顯示版本
- `/yuanyuai-quota --help` — 顯示完整幫助

## 自動用量提醒（推薦）

設定 `PostToolUse` hook，每次工具呼叫後自動檢查用量：

在 `.claude/settings.local.json` 加入：

```json
{
  "hooks": {
    "PostToolUse": [
      {
        "matcher": "Bash|Edit|Write",
        "hooks": [
          {
            "type": "command",
            "command": "/path/to/yuanyuai-quota.sh --hook"
          }
        ]
      }
    ]
  }
}
```

效果：
- 每 15 分鐘查詢一次（有快取，唔會 spam API）
- 用量超過 30% 時，自動在對話中顯示提醒
- 用量低於 30% 時，靜默執行，唔干擾你

## 必要工具

```bash
brew install jq bc       # macOS
sudo apt install jq bc   # Linux
```

## API 端點

```
GET https://yuanyuaicloud.cn/api/query-quota
Authorization: Bearer <api_key_without_sk->
Content-Type: application/json
```

- 免登入，只查詢此 Key 對應嘅套餐
- 唔回傳帳號餘額、訂單或其他 Key
- 官方建議每 30 秒查詢一次（`--interval 30`）

回傳欄位（`data`）：`name`、`rateLimit`、`billedCalls`、`realCalls`、`windowRemain`、
`currentMultiplier`、`multiplierLabel`、`nextResetTime`、`expiredTime`，
以及週限計劃嘅 `weeklyLimit`、`weeklyBilled`、`nextWeeklyReset`、
`quotaType: "codingplan"`。舊欄位 `windowCalls` 仍可能出現，已用 `billedCalls` 優先。

## Web UI

官方面板：`https://yuanyuaicloud.cn/query-quota`

> API CORS 鎖定為 `https://yuanyuaicloud.cn`，第三方 domain 嘅瀏覽器請求會被封鎖。
> CLI / skill 用 `curl`，唔受 CORS 限制。

想用網頁面板就開本機 relay：

```bash
./yuanyuai-quota.sh --serve        # 印出 http://127.0.0.1:8787/?relay=<token>
```

Key 只留喺本機 server，瀏覽器只拿到一次性 token；只 bind `127.0.0.1`。

## cc-switch 用量範本

**範本產生器**：`https://ricehung29.github.io/yuanyuai-quota-skill/cc-switch/`
揀好「卡片數字」同「顯示邊幾行」，複製生成出嘅 JS，貼落 cc-switch「用量查詢 → 自訂範本」。

設定：

| 欄位 | 值 |
|---|---|
| 範本 | 自訂 |
| 貼上 | 產生器複製出嚟嘅整段 JS |
| `{{baseUrl}}` | `https://yuanyuaicloud.cn` |
| `{{apiKey}}` | 使用者張卡嘅 Key（cc-switch 自動代入） |
| 查詢間隔 | 1 分鐘（官方建議 30 秒亦可） |

範本內部開關（生成後可直接改）：

```js
var VALUE = "left-count";  // left-count | left-percent | used-count | used-percent
var ROWS  = "both";        // both | window | weekly
```

cc-switch 卡片嘅硬限制（`UsageFooter.tsx` `planLine`）：

- 只印 `unit` + 一個數字 → `planName`／`extra` 唔會出現，所以窗口名要塞入 `unit`
- 有 `remaining` 就一定寫「餘額」→ `已用` 模式必須完全唔回 `remaining`
- 進度條用 `remaining/total` 畫，冇 `remaining` 就滿；顏色（綠／橙／紅）由 cc-switch 固定
- 回傳 array 就會出多行，每行策略都行得通

端點：`GET {{baseUrl}}/api/query-quota`（YuanyuAI 冇 `/api/usage`）。
cc-switch 係 Rust 發請求，唔受 CORS 限制。

## Key 來源

取 Key 次序（先到先用）：

1. `--save sk-xxxx` / 位置參數
2. `~/.config/peanutking/yuanyuai_key`（`chmod 600`，唔入 repo）
3. `$YUANYUAI_API_KEY` 環境變數

```bash
export YUANYUAI_API_KEY=sk-xxxx
./yuanyuai-quota.sh --oneline
```

只在 TTY 下才會彈互動輸入；hook／script 冇 Key 會直接報錯，唔會卡住。
所有輸出經 `mask_key()` 遮蔽（`sk-••••••nms8`），唔會印完整 Key。