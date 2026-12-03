## v1.0.0 — cc-switch 用量範本 + 密鑰衛生

first tagged release. 之前一路都係 main 上面直接更新，呢個 tag 定咗一個穩定基線。

### 新增：cc-switch 用量範本產生器

https://ricehung29.github.io/yuanyuai-quota-skill/cc-switch/

喺網頁上面揀好顯示方式，即刻生成一段 ready-to-paste 嘅 JS，貼落 cc-switch
「供應商 → 編輯 → 用量查詢 → 自訂範本」就用得，唔需要自己寫 extractor。

- 四個卡片數字組合：剩餘／已用 × 次數／百分比
- 三種行數：5小時 + 每週 / 只 5 小時 / 只每週
- 兩行分別標住「次 · 5小時」同「次 · 每週」，一眼分得出邊行係邊個窗口

本身 API 回傳嘅欄位（`rateLimit`/`billedCalls`/`windowRemain`/`weeklyLimit`/…）同
cc-switch 嘅 `UsageData` 對唔上，所以範本要做幾樣嘢：回傳**兩筆** UsageData、
窗口名塞入 `unit`（因為 cc-switch 卡面唔會印 `planName`／`extra`）、
`已用` 模式完全唔回 `remaining`（否則 cc-switch 一定寫「餘額」）。

> 已知限制：cc-switch 嘅進度條用 `remaining/total` 畫，所以揀「已用」時條會一直滿；
> 顏色（綠／20% 以下橙／0% 紅）由 cc-switch 寫死，範本改唔到。

### 新增：`--serve` 本機面板

API 嘅 CORS 鎖死喺 `https://yuanyuaicloud.cn`，GitHub Pages 上面嘅面板直接 fetch 一定被攔。
`--serve` 起一個只 bind `127.0.0.1` 嘅 relay，瀏覽器只攞到一次性 token，Key 留喺本機。

```bash
./yuanyuai-quota.sh --serve        # http://127.0.0.1:8787/?relay=<token>
```

### 新增：`$YUANYUAI_API_KEY` 同 `--version`

```bash
export YUANYUAI_API_KEY=sk-xxxx
./yuanyuai-quota.sh --oneline
```

取 Key 次序：`--save` / 位置參數 → `~/.config/peanutking/yuanyuai_key` → `$YUANYUAI_API_KEY`。
另外互動輸入而家只在 TTY 先會觸發 —— 之前喺 hook／script 入面冇 Key 會卡住等輸入。

### 安全

- `.gitignore` 擋住 `.env`、`*.key`、`yuanyuai_key`、`secrets/`
- 所有 Key 輸出經 `mask_key()`：`sk-••••••nms8`
- `test.sh` 斷言明文唔會漏出

### 其他修正

- 已過期 Key：`status` 一直係 `1`，改為只信 `expiredTime`，CLI 同網頁都會顯示 ❌ 已過期
- `rateLimit: 0` 顯示「不限量」，唔再除零
- `billedCalls` 優先、`windowCalls` 作 fallback（舊 payload 照跑）

### 測試

```bash
./test.sh   # 5 個離線 case，stub curl，唔會打真 API
```

**Full Changelog**: https://github.com/ricehung29/yuanyuai-quota-skill/commits/v1.0.0
