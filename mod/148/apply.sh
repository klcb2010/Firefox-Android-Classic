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

echo "== 获取 148.0.2 经典 UI 基准源码 =="
git -C "$ROOT" fetch --filter=blob:none --depth=1 "$UPSTREAM_URL" "$CLASSIC_REF"
CLASSIC_SHA="$(git -C "$ROOT" rev-parse FETCH_HEAD)"

echo "== 注入 mod/148：替换 Fenix 应用层经典 UI =="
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

echo "== 清理经典 UI 基准 XML 中的尾随空格 =="
python3 - "$ROOT/mobile/android/fenix/app/src/main/res/layout/preference_widget_radiobutton_with_info.xml" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
if not path.is_file():
    raise SystemExit(f"经典 UI 资源文件缺失：{path}")
text = path.read_text(encoding="utf-8")
cleaned = "\n".join(line.rstrip(" \t") for line in text.splitlines())
if text.endswith("\n"):
    cleaned += "\n"
if cleaned != text:
    path.write_text(cleaned, encoding="utf-8")
    print(f"已清理 {path.name} 的尾随空格")
else:
    print(f"{path.name} 无需清理")
PY

echo "== 兼容 Firefox 161 的 Glean OHTTP 校验规则 =="
python3 - "$ROOT/mobile/android/fenix/app/pings.yaml" <<'PY'
from pathlib import Path
import re
import sys

path = Path(sys.argv[1])
lines = path.read_text(encoding="utf-8").splitlines()
targets = {"fx-suggest", "fx-suggest-api"}

for name in targets:
    start = next((i for i, line in enumerate(lines) if re.fullmatch(re.escape(name) + r":", line)), None)
    if start is None:
        raise SystemExit(f"Glean ping 定义缺失：{name}")

    end = next(
        (i for i in range(start + 1, len(lines)) if lines[i] and not lines[i][0].isspace() and not lines[i].startswith("#")),
        len(lines),
    )
    section = lines[start:end]
    if any(re.fullmatch(r"  metadata:", line) for line in section):
        if not any(re.fullmatch(r"    include_info_sections:\s*false", line) for line in section):
            raise SystemExit(f"{name} 已有 metadata，但缺少或冲突 include_info_sections；拒绝覆盖")
        continue

    section.extend(["  metadata:", "    include_info_sections: false"])
    lines[start:end] = section

path.write_text("\n".join(lines) + "\n", encoding="utf-8")
print("已为 fx-suggest 和 fx-suggest-api 设置 metadata.include_info_sections: false")
PY

echo "== 补齐经典 UI 依赖模块 =="
python3 - "$ROOT/mobile/android/fenix/app/build.gradle" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
source = path.read_text(encoding="utf-8")
anchor = "    implementation project(':components:compose-browser-toolbar')\n"
if source.count(anchor) != 1:
    raise SystemExit("当前 Fenix app/build.gradle 中找不到唯一的 compose-browser-toolbar 依赖锚点")

dependencies = [
    "    implementation project(':components:compose-cfr')\n",
    "    implementation project(':components:concept-menu')\n",
    "    implementation project(':components:browser-menu')\n",
    "    implementation project(':components:browser-menu2')\n",
]
missing = [item for item in dependencies if item not in source]
if missing:
    source = source.replace(anchor, anchor + "".join(missing), 1)
    path.write_text(source, encoding="utf-8")
print(f"已确保经典 UI 依赖存在，新增 {len(missing)} 项")
PY

echo "== 应用 mod/148 的经典界面默认设置 =="
"$MOD_DIR/apply-classic-ui.sh" "$ROOT"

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

for required in \
  mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/toolbar/BrowserToolbarView.kt \
  mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/toolbar/DefaultToolbarMenu.kt \
  mobile/android/fenix/app/src/main/java/org/mozilla/fenix/tabstray/TabsTrayFragment.kt \
  mobile/android/android-components/components/compose/cfr/build.gradle \
  mobile/android/android-components/components/concept/menu/build.gradle \
  mobile/android/android-components/components/browser/menu/build.gradle \
  mobile/android/android-components/components/browser/menu2/build.gradle; do
  if [[ ! -e "$ROOT/$required" ]]; then
    echo "::error::经典 UI / 当前组件依赖文件缺失：$required"
    exit 1
  fi
done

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
echo "Firefox-Android-Classic mod/148 注入完成"
echo "Classic UI baseline: $CLASSIC_SHA"
echo "Current GeckoView and Android Components remain unchanged."
