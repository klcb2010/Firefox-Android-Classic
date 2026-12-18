#!/usr/bin/env bash
set -euo pipefail

ROOT="${1:?用法：$0 <mozilla-central源码目录>}"
SOURCE="$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/perf/ThreadPenaltyDeathWithIgnoresListener.kt"

if [[ ! -f "$SOURCE" ]]; then
  echo "::error::找不到 StrictMode listener：$SOURCE"
  exit 1
fi

python3 - "$SOURCE" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
source = path.read_text(encoding="utf-8")

constant_anchor = 'private const val PLATFORM_PREFERENCE_CLASS = "androidx.preference.Preference"\n'
constant = 'private const val MIUI_TURBO_SCHED_MONITOR_CLASS = "miui.turbosched.TurboSchedMonitorImpl"\n'
if constant not in source:
    if constant_anchor not in source:
        print("::warning::" + "无法安全注入 MIUI TurboSched 类名常量：源码锚点不存在" + "；跳过该补丁"); raise SystemExit(0)
    source = source.replace(constant_anchor, constant_anchor + constant, 1)

predicate_anchor = '            isInflatingPlatformPreference(violation)\n'
predicate = '            isMiuiTurboSchedDiskReadViolation(violation) ||\n'
if predicate not in source:
    if predicate_anchor not in source:
        print("::warning::" + "无法安全注入 MIUI StrictMode 判断：忽略列表锚点不存在" + "；跳过该补丁"); raise SystemExit(0)
    source = source.replace(predicate_anchor, predicate + predicate_anchor, 1)

method_anchor = '    private fun isInflatingPlatformPreference(violation: Violation): Boolean {\n'
method = '''    /**
     * MIUI/HyperOS TurboSched performs a file existence check from Choreographer.doFrame.
     * This OEM-owned DiskReadViolation occurs on the frame thread and is unrelated to
     * Firefox's own disk access. Keep all other StrictMode violations fatal.
     */
    private fun isMiuiTurboSchedDiskReadViolation(violation: Violation): Boolean {
        return manufacturerChecker.isXiaomi() &&
            violation.javaClass.name == "android.os.strictmode.DiskReadViolation" &&
            violation.stackTrace.any { it.className == MIUI_TURBO_SCHED_MONITOR_CLASS }
    }

'''
if method not in source:
    if method_anchor not in source:
        print("::warning::" + "无法安全注入 MIUI StrictMode 方法：方法锚点不存在" + "；跳过该补丁"); raise SystemExit(0)
    source = source.replace(method_anchor, method + method_anchor, 1)

path.write_text(source, encoding="utf-8")
print("已添加仅针对 Xiaomi/MIUI TurboSchedMonitorImpl 的 DiskReadViolation 忽略规则。")
PY
