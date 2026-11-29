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
# Only defaults are changed; GeckoView, browser engine, sync, extensions,
# security code, and the underlying UI implementations remain untouched.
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
        rf"(var {re.escape(name)} by booleanPreference\(\n"
        rf"(?:(?!\n    \)).)*?default = )\{{\s*"
        rf"{re.escape(expression)}\s*\}}",
        re.DOTALL,
    )
    source, count = pattern.subn(r"\1false", source, count=1)
    if count != 1:
        raise SystemExit(
            f"无法安全修改 {name}：预期匹配 1 处，实际匹配 {count} 处。"
            "源码结构可能已变化，停止应用补丁。"
        )

path.write_text(source, encoding="utf-8")
print("Classic UI overrides applied:")
for name in overrides:
    print(f"  - {name}: false")
PY

echo "经典 UI 补丁已应用：$SETTINGS"
