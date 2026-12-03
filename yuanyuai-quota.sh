#!/usr/bin/env bash
# ====================================================
# yuanyuai-quota.sh — YuanyuAI API Key 用量查詢工具
# ====================================================
# 用法:
#   ./yuanyuai-quota.sh                    # 互動模式 (輸入 API Key)
#   ./yuanyuai-quota.sh sk-xxxx           # 直接傳入 API Key
#   ./yuanyuai-quota.sh --save sk-xxxx    # 儲存 Key 並查詢
#   ./yuanyuai-quota.sh --check           # 用已儲存 Key 查詢
#   ./yuanyuai-quota.sh --oneline         # 單行輸出
#   ./yuanyuai-quota.sh --hook            # Hook 模式 (超過 30% 提醒)
#   ./yuanyuai-quota.sh --interval 30     # 每 30 秒自動刷新
#   ./yuanyuai-quota.sh --serve [port]    # 本機網頁面板 (繞過 CORS)
#
# Key 來源（先到先用）:
#   1. --save / 位置參數        2. ~/.config/peanutking/yuanyuai_key
#   3. $YUANYUAI_API_KEY 環境變數
# ====================================================

set -euo pipefail

API_BASE="https://yuanyuaicloud.cn"
CONFIG_FILE="$HOME/.config/peanutking/yuanyuai_key"
CACHE_FILE="$HOME/.config/peanutking/yuanyuai_cache"
CACHE_TTL=900  # 15 分鐘
DRY_RUN=false
VERSION="1.0.0"

# ---- 顏色 ----
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
DIM='\033[2m'
BOLD='\033[1m'
NC='\033[0m'

# ---- 工具函數 ----
fm() {
    local n="$1"
    if [[ -z "$n" || "$n" == "null" ]]; then
        echo "--"
    else
        echo "$n" | LC_NUMERIC=en_US.UTF-8 awk '{printf "%\047d\n", $1}'
    fi
}

# ---- 百分比（rateLimit 0 = 不限量，避免除零）----
pct_of() {
    local used="$1" lim="$2"
    if (( ${lim:-0} > 0 )); then
        echo "scale=1; $used * 100 / $lim" | bc 2>/dev/null || echo 0
    else
        echo 0
    fi
}

# ---- 遮蔽展示（永遠唔印出可還原嘅片段）----
mask_key() {
    local k="$1"
    [[ -z "$k" ]] && { echo "--"; return; }
    echo "${k:0:3}••••••${k: -4}"
}

# ---- 讀取已儲存 Key ----
load_key() {
    if [[ -f "$CONFIG_FILE" ]]; then
        cat "$CONFIG_FILE"
    elif [[ -n "${YUANYUAI_API_KEY:-}" ]]; then
        echo "$YUANYUAI_API_KEY"
    fi
}

# ---- 快取管理 ----
get_cache() {
    if [[ -f "$CACHE_FILE" ]]; then
        local cache_time cache_pct cache_data
        cache_time=$(stat -f %m "$CACHE_FILE" 2>/dev/null || stat -c %Y "$CACHE_FILE" 2>/dev/null || echo 0)
        local now=$(date +%s)
        local age=$((now - cache_time))
        
        if [[ $age -lt $CACHE_TTL ]]; then
            cat "$CACHE_FILE"
            return 0
        fi
    fi
    return 1
}

set_cache() {
    local pct="$1"
    local windowCalls="$2"
    local rateLimit="$3"
    local multiplierLabel="$4"
    local nextResetTime="$5"
    mkdir -p "$(dirname "$CACHE_FILE")"
    echo "${pct}|${windowCalls}|${rateLimit}|${multiplierLabel}|${nextResetTime}" > "$CACHE_FILE"
}

# ---- 查詢 API ----
query_quota() {
    local api_key="$1"
    local key_for_header="${api_key#sk-}"

    local response
    response=$(curl -s -w "\n%{http_code}" "$API_BASE/api/query-quota" \
        -H "Authorization: Bearer $key_for_header" \
        -H "Content-Type: application/json" 2>/dev/null)

    local http_code
    http_code=$(echo "$response" | tail -1)
    local body
    body=$(echo "$response" | sed '$d')

    if [[ "$http_code" != "200" ]]; then
        echo "{\"error\":\"HTTP $http_code\",\"body\":$(echo "$body" | jq -R -s .)}"
        return
    fi

    echo "$body"
}

# ---- 渲染結果 ----
render_quota() {
    local json="$1"

    # 錯誤處理
    if echo "$json" | jq -e '.error' >/dev/null 2>&1; then
        local err_msg
        err_msg=$(echo "$json" | jq -r '.error // "unknown"')
        local err_body
        err_body=$(echo "$json" | jq -r '.body // ""')
        echo -e "\n${RED}❌ 查詢失敗: $err_msg${NC}"
        [[ -n "$err_body" && "$err_body" != "null" ]] && echo -e "${DIM}$err_body${NC}"
        return 1
    fi

    if ! echo "$json" | jq -e '.success' >/dev/null 2>&1; then
        local msg
        msg=$(echo "$json" | jq -r '.message // "查詢失敗"')
        echo -e "\n${RED}❌ $msg${NC}"
        return 1
    fi

    local data
    data=$(echo "$json" | jq '.data')
    local rateLimit billedCalls realCalls windowRemain
    local currentMultiplier multiplierLabel nextResetTime expiredTime name
    rateLimit=$(echo "$data" | jq -r '.rateLimit // 3000')
    billedCalls=$(echo "$data" | jq -r '.billedCalls // 0')
    realCalls=$(echo "$data" | jq -r '.realCalls // 0')
    windowRemain=$(echo "$data" | jq -r '.windowRemain // 0')
    currentMultiplier=$(echo "$data" | jq -r '.currentMultiplier // 1')
    multiplierLabel=$(echo "$data" | jq -r '.multiplierLabel // "×1"')
    nextResetTime=$(echo "$data" | jq -r '.nextResetTime // 0')
    expiredTime=$(echo "$data" | jq -r '.expiredTime // -1')
    name=$(echo "$data" | jq -r '.name // "--"')

    # 計算
    local pct burnRate burnRateNote
    pct=$(pct_of "$billedCalls" "$rateLimit")
    pct=$(echo "$pct" | awk '{printf "%.1f", $1}')
    local pct_int
    pct_int=$(echo "$pct" | awk '{printf "%d", $1}')

    local mulImpact
    mulImpact=$((billedCalls - realCalls))
    [[ $mulImpact -lt 0 ]] && mulImpact=0

    echo ""
    echo -e "${CYAN}╔════════════════════════════════════════════════╗${NC}"
    echo -e "${CYAN}║        YuanyuAI Token 用量監控              ║${NC}"
    echo -e "${CYAN}╚════════════════════════════════════════════════╝${NC}"
    echo ""

    # API Key 名稱
    echo -e "  ${BOLD}🔑${NC} Key: ${DIM}${name}${NC}"

    # 狀態指示
    local dot_color dot_text
    if [[ "$expiredTime" != "-1" && "$expiredTime" != "null" ]] && (( $(date +%s) > expiredTime )); then
        dot_color="${RED}●${NC}"
        dot_text="${RED}❌ 已過期${NC}"
    elif (( $(echo "$pct_int >= 90" | bc -l) )); then
        dot_color="${RED}●${NC}"
        dot_text="${RED}⚠ 即將耗盡${NC}"
    elif (( $(echo "$pct_int >= 65" | bc -l) )); then
        dot_color="${YELLOW}●${NC}"
        dot_text="${YELLOW}⚡ 用量偏高${NC}"
    else
        dot_color="${GREEN}●${NC}"
        dot_text="${GREEN}✓ 正常${NC}"
    fi
    echo -e "  ${dot_color} ${dot_text}"

    # 剩餘額度 (大數字)
    local remain_display
    if (( $(echo "$pct_int >= 90" | bc -l) )); then
        remain_display="${RED}"
    elif (( $(echo "$pct_int >= 65" | bc -l) )); then
        remain_display="${YELLOW}"
    else
        remain_display="${GREEN}"
    fi
    echo ""
    echo -e "  ${BOLD}剩餘額度${NC}"
    if (( ${rateLimit:-0} > 0 )); then
        echo -e "  ${remain_display}${BOLD}$(echo "$pct" | awk '{printf "%3.0f", $1}')%${NC}  剩餘 $(fm "$windowRemain") 次"
        echo -e "  ${DIM}／ $(fm "$rateLimit") 次總額度 · 已用 $(fm "$billedCalls") 次${NC}"
    else
        echo -e "  ${GREEN}${BOLD}不限量${NC}  已用 $(fm "$billedCalls") 次"
    fi

    echo ""
    echo -e "  ${BOLD}📊 詳細數據${NC}"
    echo -e "  ┌──────────────────────┬──────────────────┐"
    echo -e "  │ 計費請求             │ $(printf "%-16s" "$(fm "$billedCalls")") │"
    echo -e "  │ 實際請求             │ $(printf "%-16s" "$(fm "$realCalls")") │"
    echo -e "  │ 當前倍率             │ $(printf "%-16s" "×${currentMultiplier}") │"
    echo -e "  │ 額外消耗 (加成)      │ $(printf "%-16s" "+$(fm "$mulImpact")") │"
    echo -e "  └──────────────────────┴──────────────────┘"

    # 週限額（只喺有週限計劃先顯示）
    local weeklyLimit weeklyBilled nextWeeklyReset
    weeklyLimit=$(echo "$data" | jq -r '.weeklyLimit // 0')
    if [[ "$weeklyLimit" != "0" && "$weeklyLimit" != "null" ]]; then
        weeklyBilled=$(echo "$data" | jq -r '.weeklyBilled // 0')
        local weeklyRemain
        weeklyRemain=$(echo "$data" | jq -r --argjson lim "$weeklyLimit" --argjson b "$weeklyBilled" '.weeklyRemain // ($lim - $b)')
        nextWeeklyReset=$(echo "$data" | jq -r '.nextWeeklyReset // 0')
        echo ""
        echo -e "  ${BOLD}📅 本週額度${NC}"
        echo -e "  已用 $(fm "$weeklyBilled") / $(fm "$weeklyLimit") 次 · 剩餘 $(fm "$weeklyRemain") 次"
        if [[ "$nextWeeklyReset" != "0" && "$nextWeeklyReset" != "null" ]]; then
            echo -e "  ${DIM}週重置: $(date -r "$nextWeeklyReset" "+%m/%d %H:%M" 2>/dev/null || echo "--")${NC}"
        fi
    fi

    # 消耗速率
    if [[ "$nextResetTime" != "0" && "$nextResetTime" != "null" ]]; then
        local now_s window_start elapsed_sec burn_per_min
        now_s=$(date +%s)
        window_start=$((nextResetTime - 5*3600))
        elapsed_sec=$((now_s - window_start))

        if (( elapsed_sec > 60 )); then
            burn_per_min=$(echo "scale=2; $billedCalls / ($elapsed_sec / 60)" | bc 2>/dev/null || echo "0")
            if (( $(echo "$burn_per_min < 1" | bc -l) )); then
                burnRateNote="<1 次/分"
            else
                burnRateNote="$(printf "%.0f" "$burn_per_min") 次/分"
            fi

            # 預估總消耗（不限量計劃唔比較）
            local estimated_total
            estimated_total=$(echo "scale=0; $billedCalls * 100 / (($elapsed_sec * 100) / (5*3600))" | bc 2>/dev/null || echo "0")
            if (( ${rateLimit:-0} <= 0 )); then
                burnRateNote="${burnRateNote}  ${DIM}預估 $(fm "$estimated_total") 次${NC}"
            elif (( estimated_total > rateLimit )); then
                local over
                over=$((estimated_total - rateLimit))
                burnRateNote="${burnRateNote}  ${RED}⚠ 預估超限 +$(fm "$over")${NC}"
            else
                burnRateNote="${burnRateNote}  ${DIM}預估 $(fm "$estimated_total") 次${NC}"
            fi

            echo -e "\n  ${BOLD}⏱ 消耗速率${NC}"
            echo -e "  ${burnRateNote}"
        fi
    fi

    # 時間資訊
    echo ""
    echo -e "  ${BOLD}⏰ 時間資訊${NC}"
    if [[ "$nextResetTime" != "0" && "$nextResetTime" != "null" ]]; then
        local reset_date
        reset_date=$(date -r "$nextResetTime" "+%H:%M" 2>/dev/null || echo "--")
        echo -e "  ⏱ 重置時間: ${BOLD}${reset_date}${NC}"

        # 倒數
        local diff_secs
        diff_secs=$((nextResetTime - now_s))
        if (( diff_secs > 0 )); then
            local h m s
            h=$((diff_secs / 3600))
            m=$(((diff_secs % 3600) / 60))
            s=$((diff_secs % 60))
            printf "  ⏳ 距離重置:  ${BOLD}%02d:%02d:%02d${NC}\n" "$h" "$m" "$s"
        fi
    fi

    if [[ "$expiredTime" == "-1" || "$expiredTime" == "null" ]]; then
        echo -e "  📅 到期時間: ${GREEN}永久有效${NC}"
    else
        local expire_date
        expire_date=$(date -r "$expiredTime" "+%m/%d %H:%M" 2>/dev/null || echo "--")
        if (( $(date +%s) > expiredTime )); then
            echo -e "  📅 到期時間: ${RED}${expire_date} 已過期${NC}"
        else
            echo -e "  📅 到期時間: ${expire_date}"
        fi
    fi

    # AI 摘要
    echo ""
    echo -e "  ${BOLD}💡 摘要${NC}"
    if [[ "$expiredTime" != "-1" && "$expiredTime" != "null" ]] && (( $(date +%s) > expiredTime )); then
        echo -e "  ${RED}此 Key 已過期，需要續費或更換新 Key。${NC}"
    elif (( $(echo "$pct_int >= 90" | bc -l) )); then
        echo -e "  ${RED}已消耗 ${pct}%，即將達到上限。目前倍率 ×${currentMultiplier} 加速消耗中。${NC}"
    elif (( $(echo "$pct_int >= 65" | bc -l) )); then
        echo -e "  ${YELLOW}已消耗 ${pct}%。倍率 ×${currentMultiplier}，請留意請求頻率。${NC}"
    elif (( ${rateLimit:-0} <= 0 )); then
        echo -e "  ${GREEN}不限量計劃，已用 $(fm "$billedCalls") 次（實際請求 $(fm "$realCalls") 次）。${NC}"
    elif (( $(echo "$currentMultiplier > 1" | bc -l) )); then
        echo -e "  ${GREEN}用量正常（${pct}%）。倍率 ×${currentMultiplier}，實際請求 $(fm "$realCalls") 次。${NC}"
    else
        echo -e "  ${GREEN}用量正常（${pct}%）。尚有 $(fm "$windowRemain") 次可用額度。${NC}"
    fi

    echo ""
    return 0
}

# ---- 儲存 Key ----
save_key() {
    local key="$1"
    mkdir -p "$(dirname "$CONFIG_FILE")"
    echo "$key" > "$CONFIG_FILE"
    chmod 600 "$CONFIG_FILE"
    echo -e "${GREEN}✓ API Key 已儲存到 $CONFIG_FILE${NC}"
}

# ---- 互動模式 ----
interactive_mode() {
    local saved_key
    saved_key=$(load_key || true)
    if [[ -n "$saved_key" ]]; then
        echo -e "${DIM}已儲存 Key: $(mask_key "$saved_key")${NC}"
        echo -e "按 Enter 使用已儲存 Key，或輸入新 Key: "
        read -r input_key
        if [[ -z "$input_key" ]]; then
            echo "$saved_key"
            return
        fi
        echo "$input_key"
    else
        echo -e "請輸入 API Key (sk-...): "
        read -r input_key
        echo "$input_key"
    fi
}

# ---- 監控模式 ----
monitor_mode() {
    local api_key="$1"
    local interval="${2:-30}"

    echo -e "${CYAN}🔍 監控模式啟動 (每 ${interval} 秒刷新)${NC}"
    echo -e "${DIM}按 Ctrl+C 停止${NC}\n"

    while true; do
        local result
        result=$(query_quota "$api_key")
        clear
        render_quota "$result"
        echo -e "\n${DIM}下次刷新: ${interval} 秒後...${NC}"
        sleep "$interval"
    done
}

# ---- 本地轉發（瀏覽器被 CORS 封鎖時用）----
# 官方 API 只允許 Origin: https://yuanyuaicloud.cn，靜態頁面無法直接查詢。
# 呢個模式喺本機起一個細細嘅 server，只轉發 /api/query-quota，並用一次性 token 綁定 key，
# 令任何網頁就算搵到 port 都偷唔到 key。
serve_mode() {
    local api_key="$1" port="${2:-8787}"
    local token
    token=$(openssl rand -hex 16 2>/dev/null || date +%s%N | shasum | cut -c1-32)

    command -v python3 >/dev/null || { echo -e "${RED}❌ 需要 python3${NC}"; exit 1; }

    echo -e "${CYAN}🔗 本地面板已啟動${NC}"
    echo -e "   ${BOLD}http://127.0.0.1:${port}/?relay=${token}${NC}"
    echo -e "${DIM}   貼上呢條連結開瀏覽器；Ctrl+C 停止${NC}\n"

    YUANYUAI_API_KEY="$api_key" YUANYUAI_RELAY_TOKEN="$token" YUANYUAI_PORT="$port" python3 -c '
import http.server, json, os, urllib.request, socketserver, ssl

# python.org builds ship no CA bundle, so verify against certifi when present
try:
    import certifi
    CTX = ssl.create_default_context(cafile=certifi.where())
except Exception:
    CTX = ssl.create_default_context()

KEY = os.environ["YUANYUAI_API_KEY"]; TOKEN = os.environ["YUANYUAI_RELAY_TOKEN"]; PORT = int(os.environ["YUANYUAI_PORT"])
API = "https://yuanyuaicloud.cn/api/query-quota"
KEY = KEY[3:] if KEY.lower().startswith("sk-") else KEY
UI = os.path.join(os.path.dirname(os.path.abspath("yuanyuai-quota.sh")), "docs", "index.html")

class H(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def _send(self, code, body, ctype="application/json"):
        self.send_response(code)
        self.send_header("Content-Type", ctype)
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body if isinstance(body, bytes) else body.encode())

    def do_OPTIONS(self):
        self.send_response(204)
        self.send_header("Access-Control-Allow-Origin", "*")
        self.send_header("Access-Control-Allow-Headers", "Authorization, Content-Type")
        self.send_header("Access-Control-Allow-Methods", "GET, OPTIONS")
        self.end_headers()

    def do_GET(self):
        path = self.path.split("?")[0]
        if path in ("/", "/index.html"):
            try: self._send(200, open(UI, "rb").read(), "text/html; charset=utf-8")
            except OSError: self._send(404, json.dumps({"success": False, "message": "docs/index.html 唔見咗"}))
            return
        if path != "/api/query-quota":
            self._send(404, json.dumps({"success": False, "message": "not found"})); return
        auth = self.headers.get("Authorization", "")
        if auth != "Bearer " + TOKEN:
            self._send(403, json.dumps({"success": False, "message": "relay token 無效"})); return
        try:
            req = urllib.request.Request(API, headers={"Authorization": "Bearer " + KEY, "Content-Type": "application/json"})
            with urllib.request.urlopen(req, timeout=15, context=CTX) as r:
                self._send(r.status, r.read())
        except urllib.error.HTTPError as e:
            self._send(e.code, e.read())
        except Exception as e:
            self._send(502, json.dumps({"success": False, "message": str(e)}))

socketserver.TCPServer.allow_reuse_address = True
with socketserver.TCPServer(("127.0.0.1", PORT), H) as srv:
    srv.serve_forever()
'
}

# ---- Hook 模式 ----
hook_mode() {
    local api_key
    api_key=$(load_key || true)
    
    if [[ -z "$api_key" ]]; then
        # 沒有儲存的 key，靜默退出
        exit 0
    fi
    
    # 檢查快取
    local cached
    if cached=$(get_cache); then
        # 使用快取
        local pct windowCalls rateLimit multiplierLabel nextResetTime
        IFS='|' read -r pct windowCalls rateLimit multiplierLabel nextResetTime <<< "$cached"
        
        # 即使有快取，也要檢查是否超過 30%
        local pct_int=${pct%%.*}
        if [[ "$pct_int" -ge 30 ]]; then
            echo ""
            echo -e "${YELLOW}⚠️  YuanyuAI 用量提醒${NC}"
            echo -e "   ${pct}% used (${windowCalls}/${rateLimit}) ${multiplierLabel}"
            if [[ -n "$nextResetTime" && "$nextResetTime" != "0" ]]; then
                local now_s diff_secs h m
                now_s=$(date +%s)
                diff_secs=$((nextResetTime - now_s))
                if (( diff_secs > 0 )); then
                    h=$((diff_secs / 3600))
                    m=$(((diff_secs % 3600) / 60))
                    echo -e "   Reset in: ${h}h ${m}m"
                fi
            fi
            echo ""
        fi
        exit 0
    fi
    
    # 沒有快取，查詢 API
    local result
    result=$(query_quota "$api_key")
    
    if ! echo "$result" | jq -e '.success' >/dev/null 2>&1; then
        # 查詢失敗，靜默退出
        exit 0
    fi
    
    local windowCalls rateLimit multiplierLabel pct nextResetTime
    windowCalls=$(echo "$result" | jq -r '.data.billedCalls // .data.windowCalls // 0')
    rateLimit=$(echo "$result" | jq -r '.data.rateLimit // 0')
    multiplierLabel=$(echo "$result" | jq -r '.data.multiplierLabel // "×1"')
    nextResetTime=$(echo "$result" | jq -r '.data.nextResetTime // 0')
    pct=$(pct_of "$windowCalls" "$rateLimit")
    
    # 存快取
    set_cache "$pct" "$windowCalls" "$rateLimit" "$multiplierLabel" "$nextResetTime"
    
    # 檢查是否超過 30%
    local pct_int=${pct%%.*}
    if [[ "$pct_int" -ge 30 ]]; then
        echo ""
        echo -e "${YELLOW}⚠️  YuanyuAI 用量提醒${NC}"
        echo -e "   ${pct}% used (${windowCalls}/${rateLimit}) ${multiplierLabel}"
        if [[ -n "$nextResetTime" && "$nextResetTime" != "0" ]]; then
            local now_s diff_secs h m
            now_s=$(date +%s)
            diff_secs=$((nextResetTime - now_s))
            if (( diff_secs > 0 )); then
                h=$((diff_secs / 3600))
                m=$(((diff_secs % 3600) / 60))
                echo -e "   Reset in: ${h}h ${m}m"
            fi
        fi
        echo ""
    fi
    
    exit 0
}

# ====================================================
# Main
# ====================================================

main() {
    local api_key=""
    local mode="once"
    local interval=30

    # Parse arguments
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --save|-s)
                shift
                api_key="$1"
                save_key "$api_key"
                mode="once"
                ;;
            --check|-c)
                api_key=$(load_key || true)
                if [[ -z "$api_key" ]]; then
                    echo -e "${RED}❌ 未找到已儲存嘅 API Key${NC}"
                    echo -e "${DIM}請先用 --save 儲存，或直接傳入 Key${NC}"
                    exit 1
                fi
                mode="once"
                ;;
            --oneline|-1)
                api_key=$(load_key || true)
                if [[ -z "$api_key" ]]; then
                    echo -e "${RED}❌ 未找到已儲存嘅 API Key${NC}"
                    echo -e "${DIM}請先用 --save 儲存，或直接傳入 Key${NC}"
                    exit 1
                fi
                mode="oneline"
                ;;
            --hook)
                mode="hook"
                ;;
            --serve)
                shift
                port="${1:-8787}"
                api_key=$(load_key || true)
                if [[ -z "$api_key" ]]; then
                    echo -e "${RED}❌ 未找到已儲存嘅 API Key${NC}"
                    echo -e "${DIM}請先用 --save 儲存，或直接傳入 Key${NC}"
                    exit 1
                fi
                serve_mode "$api_key" "$port"
                exit 0
                ;;
            --interval|-i)
                shift
                interval="${1:-30}"
                mode="monitor"
                ;;
            --version|-V)
                echo "yuanyuai-quota.sh $VERSION"
                exit 0
                ;;
            --help|-h)
                echo "YuanyuAI API Key 用量查詢工具"
                echo ""
                echo "用法:"
                echo "  yuanyuai-quota.sh                    # 互動模式"
                echo "  yuanyuai-quota.sh sk-xxxx           # 直接查詢"
                echo "  yuanyuai-quota.sh --save sk-xxxx    # 儲存並查詢"
                echo "  yuanyuai-quota.sh --check           # 用已儲存 Key 查詢"
                echo "  yuanyuai-quota.sh --oneline         # 單行輸出 (百分比)"
                echo "  yuanyuai-quota.sh --hook            # Hook 模式 (超過 30% 提醒)"
                echo "  yuanyuai-quota.sh --interval 30     # 監控模式"
                echo "  yuanyuai-quota.sh --serve [port]    # 本地網頁面板 (繞過 CORS)"
                echo "  yuanyuai-quota.sh --dry-run         # 只印將用邊個 Key (已遮蔽)，唔查 API"
                echo "  yuanyuai-quota.sh --version         # 顯示版本"
                echo ""
                echo "環境變數:"
                echo "  YUANYUAI_API_KEY=sk-xxxx            # 冇存過 Key 時嘅 fallback"
                exit 0
                ;;
            --dry-run)
                DRY_RUN=true
                ;;
            *)
                api_key="$1"
                ;;
        esac
        shift
    done

    # Hook 模式特殊處理
    if [[ "$mode" == "hook" ]]; then
        hook_mode
    fi

    # 冇 key：TTY 先問人，唔係 TTY 就直接用已存 Key / $YUANYUAI_API_KEY
    if [[ -z "$api_key" && -t 0 ]]; then
        api_key=$(interactive_mode)
    fi
    if [[ -z "$api_key" ]]; then
        api_key=$(load_key || true)
    fi

    # 確保有 key
    if [[ -z "$api_key" ]]; then
        echo -e "${RED}❌ 需要 API Key${NC}"
        exit 1
    fi

    # 確保有 sk- 前綴
    if [[ "$api_key" != sk-* ]]; then
        api_key="sk-${api_key}"
    fi

    # 自動儲存 (如果冇 save 過)
    local saved
    saved=$(load_key || true)
    if [[ -z "$saved" ]]; then
        save_key "$api_key"
    fi

    if [[ "$DRY_RUN" == "true" ]]; then
        echo -e "${DIM}[DRY RUN] 會用 Key: $(mask_key "$api_key")${NC}"
        echo -e "${DIM}[DRY RUN] 查詢 ${API_BASE}/api/query-quota${NC}"
        exit 0
    fi

    # 執行
    if [[ "$mode" == "oneline" ]]; then
        local result
        result=$(query_quota "$api_key")
        if echo "$result" | jq -e '.success' >/dev/null 2>&1; then
            local windowCalls rateLimit multiplierLabel pct nextResetTime now_s diff_secs
            windowCalls=$(echo "$result" | jq -r '.data.billedCalls // .data.windowCalls // 0')
            rateLimit=$(echo "$result" | jq -r '.data.rateLimit // 0')
            multiplierLabel=$(echo "$result" | jq -r '.data.multiplierLabel // "×1"')
            nextResetTime=$(echo "$result" | jq -r '.data.nextResetTime // 0')
            pct=$(pct_of "$windowCalls" "$rateLimit")
            local usage="${pct}% used (${windowCalls}/${rateLimit})"
            (( ${rateLimit:-0} <= 0 )) && usage="unlimited (${windowCalls} used)"
            if [[ "$nextResetTime" != "0" && "$nextResetTime" != "null" ]]; then
                now_s=$(date +%s)
                diff_secs=$((nextResetTime - now_s))
                if (( diff_secs > 0 )); then
                    local h m
                    h=$((diff_secs / 3600))
                    m=$(((diff_secs % 3600) / 60))
                    printf "%s %s - reset in %02d:%02d\n" "$usage" "$multiplierLabel" "$h" "$m"
                else
                    echo "${usage} ${multiplierLabel} - resetting..."
                fi
            else
                echo "${usage} ${multiplierLabel}"
            fi
        else
            echo "Error: failed to query quota"
            exit 1
        fi
    elif [[ "$mode" == "monitor" ]]; then
        monitor_mode "$api_key" "$interval"
    else
        local result
        result=$(query_quota "$api_key")
        render_quota "$result"
    fi
}

main "$@"
