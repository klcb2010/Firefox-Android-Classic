#!/usr/bin/env bash
set -euo pipefail

ROOT="${1:?用法：$0 <Firefox源码目录> [经典UI基准ref]}"
CLASSIC_REF="${2:-FIREFOX_148_0_2_RELEASE}"
UPSTREAM_URL="${MOZILLA_GIT_REMOTE:-https://github.com/mozilla-firefox/firefox.git}"
MOD_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if [[ ! -d "$ROOT/.git" || ! -d "$ROOT/mobile/android/geckoview" || ! -d "$ROOT/mobile/android/android-components" ]]; then
  echo "::error::目标目录必须是完整的 Mozilla Firefox Git 源码检出"
  exit 1
fi

echo "== 保存当前 Fenix 构建配置指纹 =="
FENIX_SETTINGS_BEFORE="$(sha256sum "$ROOT/mobile/android/fenix/settings.gradle" | cut -d' ' -f1)"
FENIX_ROOT_BUILD_BEFORE="$(sha256sum "$ROOT/mobile/android/fenix/build.gradle" | cut -d' ' -f1)"

echo "== 获取 Firefox 148.0.2 经典 UI 基准版本信息 =="
git -C "$ROOT" fetch --filter=blob:none --depth=1 "$UPSTREAM_URL" "$CLASSIC_REF"
CLASSIC_SHA="$(git -C "$ROOT" rev-parse FETCH_HEAD)"

echo "== 保留 Firefox 当前版本的完整 Fenix 应用源码 =="
# 不再整体覆盖 app/src：148 的 Application、WebCompat、资源和状态模型
# 与 161 的 Android Components API 不兼容。经典界面通过当前版本仍保留的
# 功能开关关闭新版入口，避免回退安全修复和破坏新版构建接口。
git -C "$ROOT" checkout --detach --force HEAD
if [[ ! -f "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/utils/Settings.kt" ]]; then
  echo "::error::当前 Firefox 源码缺少 Fenix Settings.kt"
  exit 1
fi
# DebugFenixApplication.kt is not present in every Firefox release; do not
# require this optional debug-only source file during the compatibility check.

echo "== 应用当前版本可用的经典界面默认设置 =="
"$MOD_DIR/apply-classic-ui.sh" "$ROOT"
"$MOD_DIR/apply-miui-strictmode.sh" "$ROOT"

FENIX_SETTINGS_AFTER="$(sha256sum "$ROOT/mobile/android/fenix/settings.gradle" | cut -d' ' -f1)"
FENIX_ROOT_BUILD_AFTER="$(sha256sum "$ROOT/mobile/android/fenix/build.gradle" | cut -d' ' -f1)"
if [[ "$FENIX_SETTINGS_BEFORE" != "$FENIX_SETTINGS_AFTER" || "$FENIX_ROOT_BUILD_BEFORE" != "$FENIX_ROOT_BUILD_AFTER" ]]; then
  echo "::error::当前 Fenix Gradle settings / root build 文件发生变化，拒绝继续"
  exit 1
fi
if [[ -n "$(git -C "$ROOT" status --porcelain -- mobile/android/geckoview mobile/android/android-components)" ]]; then
  echo "::error::GeckoView 或 Android Components 工作树发生变化，拒绝继续"
  exit 1
fi

{
  echo "Firefox 148.0.2 classic UI baseline reference"
  echo "Classic baseline: $CLASSIC_SHA"
  echo "Current source: $(git -C "$ROOT" rev-parse HEAD)"
  echo
  echo "Fenix app changes applied by this mod:"
  git -C "$ROOT" diff --name-status -- mobile/android/fenix/app/src
  echo
  echo "This compatibility-first mode preserves current Fenix application source and Android Components APIs."
} | tee "$ROOT/classic-ui-security-delta.txt"

echo
echo "Firefox-Android-Classic mod/148 兼容性注入完成"
echo "Classic UI baseline: $CLASSIC_SHA"
echo "Current Fenix app source, GeckoView and Android Components are preserved."
