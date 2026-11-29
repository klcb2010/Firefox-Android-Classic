#!/usr/bin/env bash
set -euo pipefail

ROOT="${1:-${MOZILLA_SOURCE_DIR:-mozilla-central}}"
if [[ ! -d "$ROOT/mobile/android/fenix" ]]; then
  echo "::error::找不到 Fenix 源码目录：$ROOT/mobile/android/fenix"
  exit 1
fi

echo "== Mozilla source =="
git -C "$ROOT" log -1 --format='%H%n%cs%n%s' 2>/dev/null || true
hg -R "$ROOT" log -r . --template='{node}\n{date|isodate}\n{desc|firstline}\n' 2>/dev/null || true

echo
echo "== Android frontend layout =="
find "$ROOT/mobile/android/fenix" -maxdepth 3 -type d \
  \( -iname '*toolbar*' -o -iname '*tab*' -o -iname '*menu*' -o -iname '*browser*' \) \
  -print | sort

echo
echo "== Classic UI / redesign references =="
rg -n -i --glob '*.{kt,kts,java,xml,json,ftl,properties}' \
  'Composable Toolbar|Menu Redesign|Tab Management|toolbar.*redesign|tab.*tray|browser.*toolbar' \
  "$ROOT/mobile/android/fenix" "$ROOT/mobile/android/android-components" || true

echo
echo "== Candidate UI source files =="
rg -l --glob '*.{kt,kts,java}' \
  'BrowserToolbar|BrowserFragment|TabManager|TabTray|Toolbar' \
  "$ROOT/mobile/android/fenix" "$ROOT/mobile/android/android-components" \
  | sort | head -n 300
