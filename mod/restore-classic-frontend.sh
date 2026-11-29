#!/usr/bin/env bash
set -euo pipefail

ROOT="${1:?用法：$0 <最新mozilla-central源码目录> [经典UI基准ref]}"
CLASSIC_REF="${2:-FIREFOX_148_0_2_RELEASE}"
UPSTREAM_URL="${MOZILLA_GIT_REMOTE:-https://github.com/mozilla-firefox/firefox.git}"

if [[ ! -d "$ROOT/.git" || ! -d "$ROOT/mobile/android/geckoview" || ! -d "$ROOT/mobile/android/android-components" ]]; then
  echo "::error::目标目录必须是完整的 Mozilla Firefox Git 源码检出"
  exit 1
fi

echo "== 记录当前 GeckoView / Android Components 源码树 =="
GECKOVIEW_BEFORE="$(git -C "$ROOT" rev-parse HEAD:mobile/android/geckoview 2>/dev/null || true)"
ANDROID_COMPONENTS_BEFORE="$(git -C "$ROOT" rev-parse HEAD:mobile/android/android-components 2>/dev/null || true)"
if [[ -z "$GECKOVIEW_BEFORE" || -z "$ANDROID_COMPONENTS_BEFORE" ]]; then
  echo "::error::无法读取当前 GeckoView / Android Components Git tree"
  exit 1
fi

echo "== 获取经典 Fenix UI 基准：$CLASSIC_REF =="
git -C "$ROOT" fetch --filter=blob:none --depth=1 "$UPSTREAM_URL" "$CLASSIC_REF"
CLASSIC_SHA="$(git -C "$ROOT" rev-parse FETCH_HEAD)"

echo "== 仅覆盖 148.0.2 的 Fenix 前端 =="
git -C "$ROOT" archive "$CLASSIC_SHA" mobile/android/fenix | tar -x -C "$ROOT"

echo "== 关闭三项新版 UI =="
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
"$SCRIPT_DIR/apply-classic-ui.sh" "$ROOT"

GECKOVIEW_AFTER="$(git -C "$ROOT" rev-parse HEAD:mobile/android/geckoview 2>/dev/null || true)"
ANDROID_COMPONENTS_AFTER="$(git -C "$ROOT" rev-parse HEAD:mobile/android/android-components 2>/dev/null || true)"
if [[ "$GECKOVIEW_BEFORE" != "$GECKOVIEW_AFTER" || "$ANDROID_COMPONENTS_BEFORE" != "$ANDROID_COMPONENTS_AFTER" ]]; then
  echo "::error::GeckoView 或 Android Components 源码发生变化，拒绝继续"
  exit 1
fi

for required in \
  mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/toolbar/BrowserToolbarView.kt \
  mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/toolbar/DefaultToolbarMenu.kt \
  mobile/android/fenix/app/src/main/java/org/mozilla/fenix/tabstray/TabsTrayFragment.kt \
  mobile/android/android-components/components/browser/toolbar/src/main/java/mozilla/components/browser/toolbar/BrowserToolbar.kt \
  mobile/android/android-components/components/browser/menu/src/main/java/mozilla/components/browser/menu/BrowserMenu.kt; do
  if [[ ! -e "$ROOT/$required" ]]; then
    echo "::error::经典 UI / 当前组件依赖文件缺失：$required"
    exit 1
  fi
done

echo
echo "经典 Fenix 前端覆盖完成"
echo "Classic Fenix baseline: $CLASSIC_SHA"
echo "Current GeckoView tree: $GECKOVIEW_AFTER"
echo "Current Android Components tree: $ANDROID_COMPONENTS_AFTER"
echo "仅替换 Fenix 前端；GeckoView 与 Android Components 保持最新源码。"
