#!/usr/bin/env bash
set -euo pipefail

ROOT="${1:?用法：$0 <最新mozilla-central源码目录> [经典UI基准ref]}"
CLASSIC_REF="${2:-FIREFOX_148_0_2_RELEASE}"
UPSTREAM_URL="${MOZILLA_GIT_REMOTE:-https://github.com/mozilla-firefox/firefox.git}"

if [[ ! -d "$ROOT/.git" || ! -d "$ROOT/mobile/android/geckoview" || ! -d "$ROOT/mobile/android/android-components" ]]; then
  echo "::error::目标目录必须是完整的 Mozilla Firefox Git 源码检出"
  exit 1
fi

echo "== 记录当前构建系统 / GeckoView / Android Components =="
GECKOVIEW_BEFORE="$(git -C "$ROOT" rev-parse HEAD:mobile/android/geckoview 2>/dev/null || true)"
ANDROID_COMPONENTS_BEFORE="$(git -C "$ROOT" rev-parse HEAD:mobile/android/android-components 2>/dev/null || true)"
FENIX_SETTINGS_BEFORE="$(git -C "$ROOT" rev-parse HEAD:mobile/android/fenix/settings.gradle 2>/dev/null || true)"
FENIX_BUILD_BEFORE="$(git -C "$ROOT" rev-parse HEAD:mobile/android/fenix/app/build.gradle 2>/dev/null || true)"
if [[ -z "$GECKOVIEW_BEFORE" || -z "$ANDROID_COMPONENTS_BEFORE" || -z "$FENIX_SETTINGS_BEFORE" || -z "$FENIX_BUILD_BEFORE" ]]; then
  echo "::error::无法读取当前 Firefox 构建源码 tree"
  exit 1
fi

echo "== 获取经典 Fenix 前端基准：$CLASSIC_REF =="
git -C "$ROOT" fetch --filter=blob:none --depth=1 "$UPSTREAM_URL" "$CLASSIC_REF"
CLASSIC_SHA="$(git -C "$ROOT" rev-parse FETCH_HEAD)"

echo "== 替换为完整的 148.0.2 Fenix 应用源码，避免混入当前版本残留文件 =="
rm -rf "$ROOT/mobile/android/fenix/app/src"
git -C "$ROOT" archive "$CLASSIC_SHA" \
  mobile/android/fenix/app/src \
  mobile/android/fenix/app/nimbus.fml.yaml \
  mobile/android/fenix/app/onboarding.fml.yaml \
  mobile/android/fenix/app/messaging-fenix.fml.yaml \
  mobile/android/fenix/app/messaging-evergreen-messages.fml.yaml \
  mobile/android/fenix/app/metrics.yaml \
  mobile/android/fenix/app/pings.yaml \
  mobile/android/fenix/app/tags.yaml \
  | tar -x -C "$ROOT"

echo "== 补回经典工具栏 / 菜单所需的当前组件依赖 =="
python3 - "$ROOT/mobile/android/fenix/app/build.gradle" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
source = path.read_text(encoding="utf-8")
anchor = "    implementation project(':components:compose-browser-toolbar')\n"
if source.count(anchor) != 1:
    raise SystemExit("当前 Fenix app/build.gradle 中找不到唯一的 compose-browser-toolbar 依赖锚点")

legacy_dependencies = [
    "    implementation project(':components:compose-cfr')\n",
    "    implementation project(':components:concept-menu')\n",
    "    implementation project(':components:browser-menu')\n",
    "    implementation project(':components:browser-menu2')\n",
]
missing = [line for line in legacy_dependencies if line not in source]
if missing:
    source = source.replace(anchor, anchor + "".join(missing), 1)
    path.write_text(source, encoding="utf-8")
print("经典 UI 依赖已检查：" + (", ".join(line.strip() for line in legacy_dependencies) or "无"))
PY

echo "== 关闭三项新版 UI =="
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
"$SCRIPT_DIR/apply-classic-ui.sh" "$ROOT"

GECKOVIEW_AFTER="$(git -C "$ROOT" rev-parse HEAD:mobile/android/geckoview 2>/dev/null || true)"
ANDROID_COMPONENTS_AFTER="$(git -C "$ROOT" rev-parse HEAD:mobile/android/android-components 2>/dev/null || true)"
FENIX_SETTINGS_AFTER="$(git -C "$ROOT" rev-parse HEAD:mobile/android/fenix/settings.gradle 2>/dev/null || true)"
FENIX_BUILD_AFTER="$(git -C "$ROOT" rev-parse HEAD:mobile/android/fenix/app/build.gradle 2>/dev/null || true)"
if [[ "$GECKOVIEW_BEFORE" != "$GECKOVIEW_AFTER" || "$ANDROID_COMPONENTS_BEFORE" != "$ANDROID_COMPONENTS_AFTER" || "$FENIX_SETTINGS_BEFORE" != "$FENIX_SETTINGS_AFTER" || "$FENIX_BUILD_BEFORE" != "$FENIX_BUILD_AFTER" ]]; then
  echo "::error::GeckoView、Android Components 或当前 Gradle 构建配置发生变化，拒绝继续"
  exit 1
fi

for required in \
  mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/toolbar/BrowserToolbarView.kt \
  mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/toolbar/DefaultToolbarMenu.kt \
  mobile/android/fenix/app/src/main/java/org/mozilla/fenix/tabstray/TabsTrayFragment.kt \
  mobile/android/android-components/components/browser/toolbar/src/main/java/mozilla/components/browser/toolbar/BrowserToolbar.kt \
  mobile/android/android-components/components/browser/menu/src/main/java/mozilla/components/browser/menu/BrowserMenu.kt \
  mobile/android/android-components/components/compose/cfr/build.gradle \
  mobile/android/android-components/components/concept/menu/build.gradle \
  mobile/android/android-components/components/browser/menu/build.gradle \
  mobile/android/android-components/components/browser/menu2/build.gradle; do
  if [[ ! -e "$ROOT/$required" ]]; then
    echo "::error::经典 UI / 当前组件依赖文件缺失：$required"
    exit 1
  fi
done

echo
{
  echo "Current Mozilla source vs Firefox 148.0.2 Fenix app-source changes"
  echo "Classic baseline: $CLASSIC_SHA"
  echo "Current source: $(git -C "$ROOT" rev-parse HEAD)"
  echo
  echo "Security-related candidate paths (heuristic filter only):"
  git -C "$ROOT" diff --name-status "$CLASSIC_SHA" HEAD -- mobile/android/fenix/app/src/main \
    | grep -Ei 'gecko|permission|autofill|login|password|pbmlock|trackingprotection|customtab|download|content|cert|webcompat|addon|extension|sync|cookie|privacy|security|network|intent|app-link' \
    || true
  echo
  echo "This is a path-based review aid, not a complete security audit."
} | tee "$ROOT/classic-ui-security-delta.txt"

echo
echo "经典 Fenix 前端源码覆盖完成"
echo "Classic Fenix baseline: $CLASSIC_SHA"
echo "Current GeckoView tree: $GECKOVIEW_AFTER"
echo "Current Android Components tree: $ANDROID_COMPONENTS_AFTER"
echo "Current Fenix Gradle build files preserved; four legacy UI dependencies added to app/build.gradle."
