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

# Restore the Firefox 148-era defaults instead of relying on remote Nimbus
# experiments, which can silently turn on newer toolbar/tab-management UI.
overrides = {
    "shouldUseBottomToolbar": "false",
    "shouldUseExpandedToolbar": "false",
    "isTabStripEnabled": "false",
    "shouldUseBottomTabStrip": "false",
    "tabGroupsStripEnabled": "false",
    "tabGroupsEnabled": "false",
    "showTabGroupsInMenu": "false",
    "tabManagerOpeningAnimationEnabled": "false",
    "shouldShowMenuBanner": "false",
}

for name, value in overrides.items():
    pattern = re.compile(
        rf"(?P<prefix>\\bvar\\s+{re.escape(name)}\\s+by\\s+booleanPreference\\s*\\()"
        rf"(?P<body>.*?)"
        rf"(?P<suffix>\\n\\s*\\))",
        re.DOTALL,
    )
    matches = list(pattern.finditer(source))
    if not matches:
        print(f"  - {name}: no matching persisted preference in this version; skipped")
        continue
    if len(matches) != 1:
        raise SystemExit(f"无法安全修改 {name}：找到 {len(matches)} 个属性块")

    match = matches[0]
    body = match.group("body")
    default_pattern = re.compile(r"(?m)^(\\s*default\\s*=\\s*)(?:\\{[^}]*\\}|[^,\\n]+)")
    updated, count = default_pattern.subn(lambda m: m.group(1) + value, body, count=1)
    if count != 1:
        raise SystemExit(f"无法安全修改 {name}：未找到唯一 default 参数")

    source = source[:match.start()] + match.group("prefix") + updated + match.group("suffix") + source[match.end():]
    print(f"  - {name}: default={value}")

path.write_text(source, encoding="utf-8")
print("Firefox 148 classic toolbar/tab/menu defaults applied.")
PY
