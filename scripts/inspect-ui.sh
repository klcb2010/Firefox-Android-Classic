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
echo "== Classic UI rollout configuration =="
rg -n -C 2 --glob '*.kt' \
  'shouldUseComposableToolbar|toolbarRedesignEnabled|shouldShowToolbarCustomization|enableMenuRedesign|tabManagerEnhancementsEnabled|tabManagerOpeningAnimationEnabled|tabSearchEnabled' \
  "$FENIX/app/src/main/java/org/mozilla/fenix/utils/Settings.kt" \
  "$FENIX/app/src/main/java/org/mozilla/fenix/settings/SecretSettingsFragment.kt" || true
rg -n -C 2 \
  'composable-toolbar|menu-redesign|tab-management-enhancements|toolbar-redesign-option' \
  "$FENIX/app/nimbus.fml.yaml" "$FENIX/app/src/main/res/raw/initial_experiments.json" || true

echo
echo "== Legacy / redesigned toolbar implementation =="
rg -n -i --glob '*.kt' \
  'BrowserToolbarComposable|BrowserToolbarView|FenixBrowserToolbarView|ComposableToolbar' \
  "$FENIX/app/src/main/java" "$ANDROID_COMPONENTS/components" || true

echo
echo "== Tabs tray implementation =="
rg -n -i --glob '*.kt' \
  'TabManagementFeatureHelper|enhancementsEnabled|tabManagementEnhancements|TabsTray' \
  "$FENIX/app/src/main/java/org/mozilla/fenix/tabstray" \
  "$FENIX/app/src/main/java/org/mozilla/fenix/utils" || true

echo
echo "== Candidate UI source files =="
rg -l --glob '*.kt' \
  'BrowserToolbarComposable|BrowserToolbarView|DefaultToolbarMenu|MenuDialogFragment|TabManagementFeatureHelper|TabsTray' \
  "$FENIX/app/src/main/java" "$ANDROID_COMPONENTS/components" \
  | sort | sed -n '1,300p'
