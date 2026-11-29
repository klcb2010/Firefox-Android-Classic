#!/usr/bin/env bash
set -euo pipefail

ROOT="${1:-${MOZILLA_SOURCE_DIR:-mozilla-central}}"
FENIX="$ROOT/mobile/android/fenix"
ANDROID_COMPONENTS="$ROOT/mobile/android/android-components"

if [[ ! -d "$FENIX" || ! -d "$ANDROID_COMPONENTS" ]]; then
  echo "::error::找不到 Fenix / Android Components 源码目录：$ROOT/mobile/android"
  exit 1
fi

echo "== Mozilla source =="
git -C "$ROOT" log -1 --format='%H%n%cs%n%s' 2>/dev/null || true
hg -R "$ROOT" log -r . --template='{node}\\n{date|isodate}\\n{desc|firstline}\\n' 2>/dev/null || true

echo
echo "== Legacy / redesigned toolbar implementation =="
rg -n -i --glob '*.kt' \
  'toolbarRedesign|BrowserToolbarComposable|BrowserToolbarView|FenixBrowserToolbarView|ComposableToolbar' \
  "$FENIX/app/src/main/java" "$ANDROID_COMPONENTS/components" || true

echo
echo "== Tabs tray rollout controls =="
rg -n -i --glob '*.kt' \
  'TabManagementFeatureHelper|enhancementsEnabled|tabManagementEnhancements|TabsTray' \
  "$FENIX/app/src/main/java/org/mozilla/fenix/tabstray" \
  "$FENIX/app/src/main/java/org/mozilla/fenix/utils" || true

echo
echo "== Toolbar and tab-related source files =="
rg -l --glob '*.kt' \
  'BrowserToolbarComposable|BrowserToolbarView|TabManagementFeatureHelper|TabsTray' \
  "$FENIX/app/src/main/java" "$ANDROID_COMPONENTS/components" \
  | sort | sed -n '1,300p'

echo
echo "== Source files that must be compared with the classic UI baseline =="
for file in \
  "$FENIX/app/src/main/java/org/mozilla/fenix/components/toolbar/BrowserToolbarComposable.kt" \
  "$FENIX/app/src/main/java/org/mozilla/fenix/tabstray/TabManagementFeatureHelper.kt" \
  "$FENIX/app/src/main/java/org/mozilla/fenix/utils/Settings.kt"; do
  if [[ -f "$file" ]]; then
    echo "$file"
  fi
done
