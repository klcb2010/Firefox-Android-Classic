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
FENIX_ROOT_BUILD_BEFORE="$(sha256sum "$ROOT/mobile/android/fenix/build.gradle" | cut -d' ' -f1)"

echo "== 获取 Firefox 148.0.2 源码基准 =="
git -C "$ROOT" fetch --filter=blob:none --depth=1 "$UPSTREAM_URL" "$CLASSIC_REF"
CLASSIC_SHA="$(git -C "$ROOT" rev-parse FETCH_HEAD)"
echo "Classic baseline: $CLASSIC_SHA"

echo "== 还原当前源码树 =="
git -C "$ROOT" checkout --detach --force HEAD

# ---------------------------------------------------------------------------
# 源码级回滚：整个 Fenix 应用层（Kotlin 源码 + 布局 + 资源 + manifest +
# metrics/nimbus 定义）替换为 Firefox 148.0.2。GeckoView 与 Android
# Components 保持当前版本；只有 compose/browser-toolbar 的展示层需要回退
# （见 apply-classic-ui.sh），因为 148 的 Fenix 代码调用 148 的工具栏 API。
# ---------------------------------------------------------------------------
echo "== 回滚 Fenix 应用层到 148.0.2 =="
CLASSIC_PATHS=(
  mobile/android/fenix/app/src/main
  mobile/android/fenix/app/src/debug
  mobile/android/fenix/app/src/release
)
for p in "${CLASSIC_PATHS[@]}"; do
  if git -C "$ROOT" cat-file -e "$CLASSIC_SHA:$p" 2>/dev/null; then
    git -C "$ROOT" checkout "$CLASSIC_SHA" -- "$p"
    echo "  - restored $p"
  fi
done
for f in metrics.yaml pings.yaml nimbus.fml.yaml; do
  if git -C "$ROOT" cat-file -e "$CLASSIC_SHA:mobile/android/fenix/app/$f" 2>/dev/null; then
    git -C "$ROOT" checkout "$CLASSIC_SHA" -- "mobile/android/fenix/app/$f"
    echo "  - restored app/$f"
  fi
done

# 161 的 glean_parser v22 新增 NO_INFO_FOR_OHTTP 检查：声明了 ohttp 的 ping
# 必须显式给出 metadata.include_info_sections: false。148 的 pings.yaml 缺这个
# 字段，这里补上（只影响这两个 ping 的元数据，不改任何指标/ping 语义）。
python3 - "$ROOT/mobile/android/fenix/app/pings.yaml" <<'PYPINGS'
from pathlib import Path
import sys

path = Path(sys.argv[1])
source = path.read_text(encoding="utf-8")
old = "  include_client_id: false\n  uploader_capabilities:\n    - ohttp\n"
new = "  include_client_id: false\n  uploader_capabilities:\n    - ohttp\n  metadata:\n    include_info_sections: false\n"
count = source.count(old)
if count != 2:
    raise SystemExit(f"OHTTP ping 定义数量与预期不符：{count}")
source = source.replace(old, new)
path.write_text(source, encoding="utf-8")
print("  - pings.yaml: added metadata.include_info_sections to both OHTTP pings")
PYPINGS

echo "== 删除当前版本独有的 Fenix 应用层文件 =="
DELETED=0
for p in "${CLASSIC_PATHS[@]}"; do
  CLASSIC_LIST="$(mktemp)"
  CURRENT_LIST="$(mktemp)"
  git -C "$ROOT" ls-tree -r --name-only "$CLASSIC_SHA" -- "$p" | sort > "$CLASSIC_LIST"
  git -C "$ROOT" ls-tree -r --name-only HEAD -- "$p" | sort > "$CURRENT_LIST"
  while IFS= read -r stale; do
    [[ -z "$stale" ]] && continue
    rm -f "$ROOT/$stale"
    DELETED=$((DELETED + 1))
  done < <(comm -13 "$CLASSIC_LIST" "$CURRENT_LIST")
  rm -f "$CLASSIC_LIST" "$CURRENT_LIST"
done
echo "  - removed $DELETED files that do not exist in 148.0.2"

echo "== 断开 161 独有 longfox 模块的依赖 =="
# 保留 longfox 目录与 settings.gradle 的 include：Gradle 配置阶段（以及
# mach 的 taskgraph 加载）会枚举该 module，删掉会让配置阶段直接报
# "longfox/build.gradle: No such file or directory"。
# 只移除 app 对它的依赖，148 的 Fenix 代码不需要它，也因此不会被编译。
python3 - "$ROOT/mobile/android/fenix/app/build.gradle" <<'PYLONG'
from pathlib import Path
import sys

path = Path(sys.argv[1])
source = path.read_text(encoding="utf-8")
lines = source.splitlines(keepends=True)
kept = [line for line in lines if "project('longfox')" not in line]
if len(kept) != len(lines):
    path.write_text("".join(kept), encoding="utf-8")
    print(f"  - removed {len(lines) - len(kept)} longfox dependency line(s) from app/build.gradle")
else:
    print("  - app/build.gradle 中没有 longfox 依赖")
PYLONG

echo "== 回退 148 工具栏展示层并应用 API 适配 =="
"$MOD_DIR/apply-classic-ui.sh" "$ROOT" "$CLASSIC_SHA"
# MIUI StrictMode 补丁是针对当前版本的锚点写的；148 源码里锚点不同时只告警，不阻塞构建。
"$MOD_DIR/apply-miui-strictmode.sh" "$ROOT" || echo "::warning::apply-miui-strictmode.sh 未应用（148 源码管理锚点不同），已跳过"

echo "== 切换正式版包名 tx.mozilla.firefox =="
# Firefox 的 applicationId 基名为 org.mozilla，release 变体追加 ".firefox"。
# 改成 tx.mozilla 后：release => tx.mozilla.firefox，与官方包名可共存。
python3 - "$ROOT/mobile/android/fenix/app/build.gradle" <<'PYID'
from pathlib import Path
import sys

path = Path(sys.argv[1])
source = path.read_text(encoding="utf-8")
old = '        applicationId "org.mozilla"\n'
new = '        applicationId "tx.mozilla"\n'
if source.count(old) != 1:
    raise SystemExit("无法修改 applicationId：锚点不唯一")
source = source.replace(old, new, 1)
path.write_text(source, encoding="utf-8")
print("  - applicationId base: org.mozilla -> tx.mozilla (release => tx.mozilla.firefox)")
PYID

FENIX_ROOT_BUILD_AFTER="$(sha256sum "$ROOT/mobile/android/fenix/build.gradle" | cut -d' ' -f1)"
if [[ "$FENIX_ROOT_BUILD_BEFORE" != "$FENIX_ROOT_BUILD_AFTER" ]]; then
  echo "::error::Fenix 根 build.gradle 发生变化，拒绝继续"
  exit 1
fi

if [[ -n "$(git -C "$ROOT" status --porcelain -- mobile/android/geckoview)" ]]; then
  echo "::error::GeckoView 工作树发生变化，拒绝继续"
  exit 1
fi

# Android Components 只允许 compose/browser-toolbar 展示层发生变化。
AC_STATUS="$(git -C "$ROOT" status --porcelain -- mobile/android/android-components)"
AC_UNEXPECTED="$(
  printf '%s\n' "$AC_STATUS" | awk '{print $2}' | grep -v -E '^mobile/android/android-components/components/compose/browser-toolbar/src/main/java/mozilla/components/compose/browser/toolbar/(BrowserToolbar|BrowserDisplayToolbar|BrowserEditToolbar|ActionContainer|NavigationBar)\.kt$|^mobile/android/android-components/components/compose/browser-toolbar/src/main/java/mozilla/components/compose/browser/toolbar/ui/(FullDisplayToolbar|MinimalDisplayToolbar|Origin|ActionButton|SearchSelector|TabCounter|PopupToMenuItemsMapper)\.kt$' || true
)"
if [[ -n "$AC_UNEXPECTED" ]]; then
  echo "::error::Android Components 出现了 compose/browser-toolbar 之外的改动，拒绝继续"
  printf '%s\n' "$AC_STATUS"
  exit 1
fi

{
  echo "Firefox 148.0.2 classic UI baseline reference"
  echo "Classic baseline: $CLASSIC_SHA"
  echo "Current engine/components source: $(git -C "$ROOT" rev-parse HEAD)"
  echo
  echo "Fenix application layer restored from Firefox 148.0.2 (menus, tabs tray, homepage,"
  echo "settings, toolbar presentation, layouts, drawables, strings, metrics and Nimbus FML)."
  echo "Removed $DELETED files that only exist in the current release."
  echo
  echo "Fenix app changes (first 200):"
  FENIX_STATUS="$(git -C "$ROOT" status --porcelain -- mobile/android/fenix)"
  printf '%s\n' "$FENIX_STATUS" | awk 'NR<=200'
  echo "  ... total $(printf '%s\n' "$FENIX_STATUS" | wc -l) entries"
  echo
  echo "Android Components presentation changes (compose/browser-toolbar only):"
  git -C "$ROOT" status --porcelain -- mobile/android/android-components
  echo
  echo "GeckoView and the rest of Android Components are unchanged."
} | tee "$ROOT/classic-ui-security-delta.txt"

echo
echo "Firefox-Android-Classic mod/148 源码级 148 UI 回滚完成"
echo "Classic UI baseline: $CLASSIC_SHA"
