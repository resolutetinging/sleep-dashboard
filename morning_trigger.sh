#!/bin/bash
# 12-17 新增：上班日早上「掀開 Mac 就整理睡眠資料」。
# 使用者約 7:30 出門、出門後 Mac 休眠，09:30 排程跑不到；iPhone 捷徑改在起床後上傳。
# launchd 每 2 分鐘叫一次本檔（Mac 醒著時才會執行）；只在 06:00–09:19 之間、
# 且今天這晚還沒進 history 或還有未推送 commit 時，才呼叫 run_update.sh。
# 測試用環境變數：MT_HOUR（覆寫目前小時）、MT_SD（覆寫 repo 路徑）、MT_RUN（覆寫要呼叫的腳本）。
SD="${MT_SD:-/Users/tinayu/sleep-dashboard}"
RUN="${MT_RUN:-$SD/run_update.sh}"
HOUR=$((10#${MT_HOUR:-$(date +%H)}))
[ "$HOUR" -ge 6 ] && [ "$HOUR" -lt 10 ] || exit 0
[ "$HOUR" -eq 9 ] && [ -z "${MT_HOUR:-}" ] && [ "$((10#$(date +%M)))" -ge 20 ] && exit 0   # 09:20 起停，避免與 09:30 排程重疊

TODAY=$(date +%Y-%m-%d)
HAS=$(/usr/bin/python3 - "$SD/sleep_v3_history.json" "$TODAY" <<'PY'
import json, sys
try:
    d = json.load(open(sys.argv[1], encoding='utf-8'))
    n = d.get('nights')
    if not isinstance(n, dict):
        print('ERR'); sys.exit(0)
    print('YES' if sys.argv[2] in n else 'NO')
except Exception:
    print('ERR')
PY
)
if [ "$HAS" = "ERR" ]; then
    echo "✗ $(date '+%Y-%m-%d %H:%M') morning_trigger：讀不到 sleep_v3_history.json，本次不執行" >&2
    exit 1
fi
AHEAD=0
git -C "$SD" status -sb 2>/dev/null | head -1 | grep -q 'ahead' && AHEAD=1
[ "$HAS" = "YES" ] && [ "$AHEAD" = 0 ] && exit 0

# 避免與 09:30／22:00 的 run_update 同時跑：用目錄鎖（mkdir 為原子操作），超過 20 分鐘視為殘留
LOCK="$SD/.run_update.lock"
if ! mkdir "$LOCK" 2>/dev/null; then
    if [ -n "$(find "$LOCK" -maxdepth 0 -mmin +20 2>/dev/null)" ]; then
        rmdir "$LOCK" 2>/dev/null; mkdir "$LOCK" 2>/dev/null || exit 0
    else
        exit 0
    fi
fi
trap 'rmdir "$LOCK" 2>/dev/null' EXIT
echo "▶ morning_trigger $(date '+%Y-%m-%d %H:%M')：今日資料未就緒（history=$HAS ahead=${AHEAD}），呼叫 run_update"
WAIT_TODAY_MAX="${WAIT_TODAY_MAX:-90}" /bin/bash "$RUN"

# 12-17：整理完成（今天那晚已進 history 且沒有未推 commit）跳 macOS 通知，使用者看到即可闔蓋出門；
# 未完成不通知，2 分鐘後下一輪再試。MT_NOTIFY 可覆寫通知指令（測試用）。
HAS2=$(/usr/bin/python3 -c 'import json,sys
try:
    n=json.load(open(sys.argv[1],encoding="utf-8")).get("nights")
    print("YES" if isinstance(n,dict) and sys.argv[2] in n else "NO")
except Exception:
    print("NO")' "$SD/sleep_v3_history.json" "$TODAY")
if [ "$HAS2" = "YES" ] && ! git -C "$SD" status -sb 2>/dev/null | head -1 | grep -q 'ahead'; then
    echo "✅ morning_trigger $(date '+%H:%M')：今日資料已更新，已發通知"
    if [ -n "${MT_NOTIFY:-}" ]; then "$MT_NOTIFY"; else
        /usr/bin/osascript -e 'display notification "約 1 分鐘後手機開 Sleep 頁可看戰力，可以闔上蓋子了" with title "睡眠資料已更新" sound name "Glass"'
    fi
fi
