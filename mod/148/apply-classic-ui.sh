#!/usr/bin/env bash
set -euo pipefail

ROOT="${1:?用法：$0 <mozilla-central源码目录>}"
SETTINGS="$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/utils/Settings.kt"

if [[ ! -f "$SETTINGS" ]]; then
  echo "::error::找不到 Fenix Settings.kt：$SETTINGS"
  exit 1
fi

python3 - "$SETTINGS" <<'PY'
from pathlib import Path
import re
import sys

path = Path(sys.argv[1])
source = path.read_text(encoding="utf-8")

# Different Firefox releases add/remove these preferences. Only change
# properties that still exist in the current source tree.
overrides = (
    "shouldUseComposableToolbar",
    "toolbarRedesignEnabled",
    "shouldShowToolbarCustomization",
    "enableMenuRedesign",
    "shouldShowMenuBanner",
    "tabManagerEnhancementsEnabled",
    "tabManagerOpeningAnimationEnabled",
    "tabSearchEnabled",
)

for name in overrides:
    pattern = re.compile(
        rf"(?P<prefix>var {re.escape(name)} by\s*booleanPreference\()"
        rf"(?P<body>.*?)"
        rf"(?P<suffix>\n\s*\))",
        re.DOTALL,
    )
    matches = list(pattern.finditer(source))
    if not matches:
        print(f"  - {name}: not present in this Firefox version; skipped")
        continue
    if len(matches) != 1:
        raise SystemExit(f"无法安全修改 {name}：找到 {len(matches)} 个属性块")

    match = matches[0]
    body = match.group("body")
    default_pattern = re.compile(r"(\bdefault\s*=\s*)(?:\{[^}]*\}|[^,\n]+)", re.DOTALL)
    updated, count = default_pattern.subn(r"\g<1>false", body, count=1)
    if count == 0:
        raise SystemExit(f"无法安全修改 {name}：属性块中未找到 default")
    if updated != body:
        source = source[:match.start()] + match.group("prefix") + updated + match.group("suffix") + source[match.end():]
        print(f"  - {name}: default=false")
    else:
        print(f"  - {name}: already false")

path.write_text(source, encoding="utf-8")
print("当前 Firefox 版本的经典界面开关处理完成。")
PY

echo "经典 UI 补丁已应用：$SETTINGS"
