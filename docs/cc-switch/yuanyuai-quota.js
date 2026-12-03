({
  request: {
    url: "{{baseUrl}}/api/query-quota",
    method: "GET",
    headers: {
      "Authorization": "Bearer {{apiKey}}",
      "Content-Type": "application/json",
      "User-Agent": "cc-switch/1.0"
    }
  },
  extractor: function(response) {
    var d = response && response.data;
    if (!response || response.success !== true || !d) {
      return {
        isValid: false,
        invalidMessage: (response && response.message) || "查詢失敗（Key 無效或 API 無回應）"
      };
    }

    var RATE = d.rateLimit > 0 ? d.rateLimit : 0;
    var WIN_CALLS = d.billedCalls != null ? d.billedCalls : (d.windowCalls || 0);
    var WIN_REAL = d.realCalls != null ? d.realCalls : WIN_CALLS;
    var WEEK_CALLS = d.weeklyBilled != null ? d.weeklyBilled : (d.weeklyReal || 0);
    var WEEK_LIMIT = d.weeklyLimit || 0;
    var WEEK_REAL = d.weeklyReal != null ? d.weeklyReal : WEEK_CALLS;

    // expiredTime === -1 means permanent. `status` is unreliable here: it stays 1
    // even for keys that /v1/models rejects with 401.
    var expired = d.expiredTime != null && d.expiredTime !== -1 &&
                  d.expiredTime * 1000 < Date.now();

    var pct = function(used, limit) {
      if (!limit) return "";
      return ((used / limit) * 100).toFixed(1) + "%";
    };

    // Prefer the tighter of the two caps so the bar reflects whatever runs out first.
    var winP = RATE > 0 ? WIN_CALLS / RATE : -1;
    var weekP = WEEK_LIMIT > 0 ? WEEK_CALLS / WEEK_LIMIT : -1;
    var useWeekly = weekP >= 0 && (winP < 0 || weekP > winP);

    var remaining, total, used;
    if (useWeekly) {
      remaining = d.weeklyRemain != null ? d.weeklyRemain : Math.max(0, WEEK_LIMIT - WEEK_CALLS);
      total = WEEK_LIMIT; used = WEEK_CALLS;
    } else if (RATE > 0) {
      remaining = d.windowRemain != null ? d.windowRemain : Math.max(0, RATE - WIN_CALLS);
      total = RATE; used = WIN_CALLS;
    } else {
      // rateLimit 0 with no weekly cap = genuinely unlimited: nothing to meter.
      return {
        isValid: !expired,
        invalidMessage: expired ? "已過期" : undefined,
        remaining: -1,
        planName: d.name || d.group || "YuanyuAI",
        extra: "不限量 · 已用 " + WIN_CALLS + " 次"
      };
    }

    var fmt = function(ts) {
      if (!ts) return "";
      var t = new Date(ts * 1000);
      return (t.getMonth() + 1) + "/" + t.getDate() + " " +
             ("0" + t.getHours()).slice(-2) + ":" + ("0" + t.getMinutes()).slice(-2);
    };
    var inLabel = d.multiplierLabel ? " · " + d.multiplierLabel : "";
    var line = function(name, u, tot, reset, realU, mul) {
      var t = name + " " + u + "/" + tot + " (" + pct(u, tot) + ")" + (mul ? inLabel : "");
      if (realU && realU !== u) t += " · 實際 " + realU;
      if (reset) t += " · 重置 " + fmt(reset);
      return t;
    };

    var extra = "";
    if (useWeekly) {
      extra = line("本週", WEEK_CALLS, WEEK_LIMIT, d.nextWeeklyReset, WEEK_REAL);
      if (RATE > 0) extra += "\n" + line("本窗口", WIN_CALLS, RATE, d.nextWindowReset);
    } else {
      extra = line("本窗口", WIN_CALLS, RATE, d.nextWindowReset, WIN_REAL);
      if (WEEK_LIMIT > 0) extra += "\n" + line("本週", WEEK_CALLS, WEEK_LIMIT, d.nextWeeklyReset, WEEK_REAL);
    }
    if (d.expiredTime != null && d.expiredTime !== -1) {
      extra += "\n到期 " + fmt(d.expiredTime) + (expired ? "（已過期）" : "");
    }
    if (d.group) extra += "\n" + d.group;

    return {
      isValid: !expired,
      invalidMessage: expired ? "已過期" : undefined,
      remaining: remaining,
      total: total,
      used: used,
      unit: "次",
      planName: d.name || d.group || "YuanyuAI",
      extra: extra
    };
  }
})