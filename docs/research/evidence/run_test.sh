#!/bin/bash
# 三屏息屏实测：pmset displaysleepnow（背光真熄）+ 客观取证
# 只触发息屏这一可逆动作；其余均为只读采集。Mac 保持唤醒(sleep=0)。
D="./display_sleep_test"
mkdir -p "$D"
ts(){ date +%H:%M:%S; }

cap_windows(){
python3 - "$1" <<'PY' 2>/dev/null
import sys
try:
    import Quartz
    opts=Quartz.kCGWindowListOptionOnScreenOnly|Quartz.kCGWindowListExcludeDesktopElements
    wins=Quartz.CGWindowListCopyWindowInfo(opts, Quartz.kCGNullWindowID) or []
    rows=[]
    for w in wins:
        b=w.get('kCGWindowBounds',{}) or {}
        if (b.get('Width',0) or 0)<50: continue
        rows.append(f"{w.get('kCGWindowOwnerName','?')} | {w.get('kCGWindowName','')} | x={b.get('X')} y={b.get('Y')} w={b.get('Width')} h={b.get('Height')}")
    open(sys.argv[1],'w').write("\n".join(sorted(rows))+"\n")
except Exception as e:
    open(sys.argv[1],'w').write(f"unavailable: {e}\n")
PY
}
cap_link(){ ioreg -r -c IOPortTransportStateDisplayPort -d 1 2>/dev/null | grep -E '"ProductName"|HPD_StateDescription|"LaneCount"|"Active"|"LinkRateDescription"' > "$1"; }

# ---- 基线 ----
system_profiler SPDisplaysDataType -json > "$D/baseline_displays.json" 2>/dev/null
defaults read /Library/Preferences/com.apple.windowserver.displays.plist > "$D/baseline_arrangement.txt" 2>/dev/null
cap_link "$D/baseline_link.txt"
cap_windows "$D/baseline_windows.txt"

echo "BASELINE done at $(ts)" > "$D/timeline.txt"
sleep 1
echo "TRIGGER displaysleepnow at $(ts)" >> "$D/timeline.txt"
pmset displaysleepnow

# ---- 轮询睡眠/唤醒 ----
saw_sleep=0; sleep_t=""; wake_t=""
for i in $(seq 1 150); do
  P=$(ioreg -r -c IOMobileFramebufferShim -d 1 2>/dev/null | grep -oE 'CurrentPowerState"=[0-9]' | grep -oE '[0-9]$' | tr '\n' ',')
  H=$(ioreg -r -c IOPortTransportStateDisplayPort -d 1 2>/dev/null | grep -E 'HPD_StateDescription|"Active"' | grep -oE 'High|Low|Yes|No' | tr '\n' ',')
  echo "$(ts) power=[$P] hpd/active=[$H]" >> "$D/timeline.txt"
  case "$P" in *0*) if [ "$saw_sleep" -eq 0 ]; then saw_sleep=1; sleep_t=$(ts); echo "SLEEP detected at $(ts)" >> "$D/timeline.txt"; fi ;; esac
  if [ "$saw_sleep" -eq 1 ]; then case "$P" in *1*) wake_t=$(ts); echo "WAKE detected at $(ts)" >> "$D/timeline.txt"; break ;; esac; fi
  sleep 1
done
sleep 3

# ---- 唤醒后采集 ----
system_profiler SPDisplaysDataType -json > "$D/after_displays.json" 2>/dev/null
defaults read /Library/Preferences/com.apple.windowserver.displays.plist > "$D/after_arrangement.txt" 2>/dev/null
cap_link "$D/after_link.txt"
cap_windows "$D/after_windows.txt"

# ---- 系统日志取证（事后抽取近 3 分钟显示相关事件）----
log show --last 3m --predicate 'eventMessage CONTAINS[c] "hpd" OR eventMessage CONTAINS[c] "link training" OR eventMessage CONTAINS[c] "SleepDisplay" OR eventMessage CONTAINS[c] "WakeDisplay" OR eventMessage CONTAINS[c] "display sleep" OR eventMessage CONTAINS[c] "display wake" OR eventMessage CONTAINS[c] "connect" AND process == "WindowServer"' --style compact 2>/dev/null | grep -iE 'hpd|link|sleep|wake|connect|display|DCP' > "$D/log.txt"

# ---- 汇总 ----
{
  echo "sleep_detected=$saw_sleep  sleep_at=$sleep_t  wake_at=$wake_t"
  echo "==== 链路 diff（基线 vs 唤醒后）===="
  if diff "$D/baseline_link.txt" "$D/after_link.txt" >/dev/null 2>&1; then echo "链路完全一致（HPD/Lane/速率/Active 无变化）"; else diff "$D/baseline_link.txt" "$D/after_link.txt"; fi
  echo "==== 显示拓扑 diff ===="
  if diff "$D/baseline_arrangement.txt" "$D/after_arrangement.txt" >/dev/null 2>&1; then echo "拓扑完全一致（UUID/坐标/分辨率/刷新率无变化）"; else diff "$D/baseline_arrangement.txt" "$D/after_arrangement.txt"; fi
  echo "==== 显示器识别 diff ===="
  if diff <(python3 -m json.tool "$D/baseline_displays.json" 2>/dev/null) <(python3 -m json.tool "$D/after_displays.json" 2>/dev/null) >/dev/null 2>&1; then echo "显示器识别完全一致（无重新枚举）"; else diff <(python3 -m json.tool "$D/baseline_displays.json" 2>/dev/null) <(python3 -m json.tool "$D/after_displays.json" 2>/dev/null); fi
  echo "==== 窗口坐标 diff ===="
  if diff "$D/baseline_windows.txt" "$D/after_windows.txt" >/dev/null 2>&1; then echo "窗口坐标完全一致（无跳动）"; else diff "$D/baseline_windows.txt" "$D/after_windows.txt"; fi
} > "$D/summary.txt"
echo "DONE at $(ts)" >> "$D/timeline.txt"