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

# Only replace the default expression of the named booleanPreference.
# The expression is bounded by the comma immediately before the invocation's
# closing parenthesis. No brace/parenthesis scanning or broad source slicing
# is used, so unrelated Settings declarations cannot be consumed.
overrides = {
    "shouldUseBottomToolbar": "{ false }",
    "shouldUseExpandedToolbar": "{ false }",
    # This preference uses a direct Boolean expression, not a lambda.
    "isTabStripEnabled": "false",
    "shouldUseBottomTabStrip": "false",
    "tabGroupsStripEnabled": "{ false }",
    "tabGroupsEnabled": "{ false }",
    "showTabGroupsInMenu": "{ false }",
    "tabManagerOpeningAnimationEnabled": "{ false }",
    "shouldShowMenuBanner": "false",
}

for name, replacement in overrides.items():
    declaration = re.compile(
        rf"(?P<head>\bvar\s+{re.escape(name)}\s+by\s+booleanPreference\s*\()"
        rf"(?P<body>.*?)(?P<tail>\n\s*\))",
        re.DOTALL,
    )
    matches = list(declaration.finditer(source))
    if not matches:
        print(f"  - {name}: 当前版本不存在，跳过")
        continue
    if len(matches) != 1:
        raise SystemExit(f"无法安全修改 {name}：找到 {len(matches)} 个属性声明")

    match = matches[0]
    body = match.group("body")
    # The default expression may span multiple lines (e.g. isTabStripEnabled).
    # Stop only at the comma terminating that named argument.
    # Find the default argument start, then the comma that terminates its value.
    start = re.search(r"\bdefault\s*=", body)
    if not start:
        raise SystemExit(f"无法安全修改 {name}：找不到 default 参数")
    value_start = start.end()
    while value_start < len(body) and body[value_start].isspace():
        value_start += 1
    # Locate the last comma before the booleanPreference invocation closes.
    # These nine feature defaults are simple expressions without comma-bearing
    # nested argument lists; reject unexpected shapes instead of guessing.
    comma = body.rfind(",")
    if comma < value_start:
        raise SystemExit(f"无法安全修改 {name}：default 参数缺少结束逗号")
    trailing = body[comma + 1:]
    if trailing.strip():
        raise SystemExit(f"无法安全修改 {name}：default 后存在无法识别的参数")
    updated_body = body[:value_start] + replacement + body[comma:]
    source = source[:match.start()] + match.group("head") + updated_body + match.group("tail") + source[match.end():]
    print(f"  - {name}: default = {replacement}")

path.write_text(source, encoding="utf-8")
print("Firefox classic UI compatibility defaults applied.")
PY
