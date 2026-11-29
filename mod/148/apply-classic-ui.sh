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

# Force legacy-incompatible UI features off while preserving the Firefox 161
# preference declarations and APIs. Some declarations split "by" and
# "booleanPreference" across lines, and some defaults are multiline Kotlin
# expressions rather than lambdas, so replace the complete default expression
# with a zero-argument Boolean lambda using balanced-delimiter scanning.
overrides = (
    "shouldUseBottomToolbar",
    "shouldUseExpandedToolbar",
    "isTabStripEnabled",
    "shouldUseBottomTabStrip",
    "tabGroupsStripEnabled",
    "tabGroupsEnabled",
    "showTabGroupsInMenu",
    "tabManagerOpeningAnimationEnabled",
    "shouldShowMenuBanner",
)

def expression_end(text: str, start: int) -> int:
    parens = braces = brackets = 0
    quote = None
    escaped = False
    i = start
    while i < len(text):
        ch = text[i]
        if quote:
            if escaped:
                escaped = False
            elif ch == "\\\\":
                escaped = True
            elif ch == quote:
                quote = None
            i += 1
            continue
        if ch in ("\\'", '"'):
            quote = ch
        elif ch == "(":
            parens += 1
        elif ch == ")":
            if parens == 0 and braces == 0 and brackets == 0:
                return i
            parens -= 1
        elif ch == "{":
            braces += 1
        elif ch == "}":
            braces -= 1
        elif ch == "[":
            brackets += 1
        elif ch == "]":
            brackets -= 1
        elif ch == "," and parens == 0 and braces == 0 and brackets == 0:
            return i
        i += 1
    raise SystemExit("无法安全解析 Kotlin default 表达式：未找到参数结束位置")

edits = []
for name in overrides:
    declaration = re.compile(
        rf"\\bvar\\s+{re.escape(name)}\\s+by\\s+booleanPreference\\s*\\(",
        re.MULTILINE,
    )
    matches = list(declaration.finditer(source))
    if not matches:
        print(f"  - {name}: 当前版本不存在，跳过")
        continue
    if len(matches) != 1:
        raise SystemExit(f"无法安全修改 {name}：找到 {len(matches)} 个属性声明")

    match = matches[0]
    default_match = re.search(r"\\bdefault\\s*=", source[match.end():])
    if not default_match:
        raise SystemExit(f"无法安全修改 {name}：找不到 default 参数")

    value_start = match.end() + default_match.end()
    while value_start < len(source) and source[value_start].isspace():
        value_start += 1
    value_end = expression_end(source, value_start)
    if value_start == value_end:
        raise SystemExit(f"无法安全修改 {name}：default 表达式为空")

    edits.append((value_start, value_end, "{ false }", name))

for start, end, replacement, name in reversed(edits):
    source = source[:start] + replacement + source[end:]
    print(f"  - {name}: default = {{ false }}")

path.write_text(source, encoding="utf-8")
print(f"Firefox classic UI compatibility defaults applied ({len(edits)} preferences).")
PY
