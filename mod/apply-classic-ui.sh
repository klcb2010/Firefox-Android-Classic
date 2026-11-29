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

# Keep the legacy View toolbar, classic menu, and classic tab manager.
# Only feature defaults are changed; GeckoView, security code, sync,
# extensions, and the underlying UI implementations remain untouched.
overrides = {
    "shouldUseComposableToolbar": "FxNimbus.features.composableToolbar.value().enabled",
    "toolbarRedesignEnabled": "FxNimbus.features.toolbarRedesignOption.value().showOptions",
    "shouldShowToolbarCustomization": "FxNimbus.features.toolbarRedesignOption.value().showCustomization",
    "enableMenuRedesign": "FxNimbus.features.menuRedesign.value().enabled",
    "shouldShowMenuBanner": "FxNimbus.features.menuRedesign.value().menuBanner",
    "tabManagerEnhancementsEnabled": "DefaultTabManagementFeatureHelper.enhancementsEnabled",
    "tabManagerOpeningAnimationEnabled": "DefaultTabManagementFeatureHelper.openingAnimationEnabled",
    "tabSearchEnabled": "DefaultTabManagementFeatureHelper.tabSearchEnabled",
}

for name, expression in overrides.items():
    pattern = re.compile(
        rf"(?P<prefix>var {re.escape(name)} by booleanPreference\()"
        rf"(?P<body>.*?)"
        rf"(?P<suffix>\n    \))",
        re.DOTALL,
    )
    matches = list(pattern.finditer(source))
    if len(matches) != 1:
        raise SystemExit(
            f"无法安全修改 {name}：预期找到 1 个属性块，实际找到 {len(matches)} 个。"
        )

    match = matches[0]
    body = match.group("body")
    if re.search(r"\bdefault\s*=\s*false\b", body):
        print(f"  - {name}: already false")
        continue

    expected = f"default = {{ {expression} }}"
    if body.count(expected) != 1:
        raise SystemExit(
            f"无法安全修改 {name}：未找到预期默认值表达式。"
            "源码结构可能已变化，停止应用补丁。"
        )

    body = body.replace(expected, "default = false", 1)
    replacement = match.group("prefix") + body + match.group("suffix")
    source = source[:match.start()] + replacement + source[match.end():]
    print(f"  - {name}: false")

path.write_text(source, encoding="utf-8")
print("Classic UI overrides applied.")
PY

echo "经典 UI 补丁已应用：$SETTINGS"
