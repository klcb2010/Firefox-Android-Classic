#!/usr/bin/env bash
set -euo pipefail

ROOT="${1:?用法：$0 <mozilla-central源码目录> <148经典源码SHA>}"
CLASSIC_SHA="${2:?缺少Firefox 148经典源码SHA}"
MOD_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOOLBAR_DIR="$ROOT/mobile/android/android-components/components/compose/browser-toolbar/src/main/java/mozilla/components/compose/browser/toolbar"

if [[ ! -d "$TOOLBAR_DIR" ]]; then
  echo "::error::找不到 Android Components compose/browser-toolbar 目录：$TOOLBAR_DIR"
  exit 1
fi

# ---------------------------------------------------------------------------
# 148 的 Fenix 应用层（已由 apply.sh 全量回滚）调用 148 的工具栏展示层 API。
# 161 的 compose/browser-toolbar 重写了这些文件，因此这里把展示层也回滚到
# 148，随后补三处 161 的 API 变更。工具栏的 store / middleware / 状态与
# 引擎集成保持 161。
# ---------------------------------------------------------------------------
copy_classic_ui_file() {
  local relative_path="$1"
  local destination="$ROOT/$relative_path"
  mkdir -p "$(dirname "$destination")"
  if ! git -C "$ROOT" show "$CLASSIC_SHA:$relative_path" > "$destination"; then
    rm -f "$destination"
    echo "::error::无法从 148 基准取出 $relative_path"
    exit 1
  fi
  test -s "$destination"
  echo "  - restored 148 UI: $relative_path"
}

copy_classic_ui_file "mobile/android/android-components/components/compose/browser-toolbar/src/main/java/mozilla/components/compose/browser/toolbar/BrowserDisplayToolbar.kt"
copy_classic_ui_file "mobile/android/android-components/components/compose/browser-toolbar/src/main/java/mozilla/components/compose/browser/toolbar/ActionContainer.kt"
copy_classic_ui_file "mobile/android/android-components/components/compose/browser-toolbar/src/main/java/mozilla/components/compose/browser/toolbar/NavigationBar.kt"
copy_classic_ui_file "mobile/android/android-components/components/compose/browser-toolbar/src/main/java/mozilla/components/compose/browser/toolbar/BrowserToolbar.kt"
copy_classic_ui_file "mobile/android/android-components/components/compose/browser-toolbar/src/main/java/mozilla/components/compose/browser/toolbar/ui/FullDisplayToolbar.kt"
copy_classic_ui_file "mobile/android/android-components/components/compose/browser-toolbar/src/main/java/mozilla/components/compose/browser/toolbar/ui/MinimalDisplayToolbar.kt"
copy_classic_ui_file "mobile/android/android-components/components/compose/browser-toolbar/src/main/java/mozilla/components/compose/browser/toolbar/ui/Origin.kt"
copy_classic_ui_file "mobile/android/android-components/components/compose/browser-toolbar/src/main/java/mozilla/components/compose/browser/toolbar/ui/ActionButton.kt"
copy_classic_ui_file "mobile/android/android-components/components/compose/browser-toolbar/src/main/java/mozilla/components/compose/browser/toolbar/ui/SearchSelector.kt"
copy_classic_ui_file "mobile/android/android-components/components/compose/browser-toolbar/src/main/java/mozilla/components/compose/browser/toolbar/ui/TabCounter.kt"
copy_classic_ui_file "mobile/android/android-components/components/compose/browser-toolbar/src/main/java/mozilla/components/compose/browser/toolbar/ui/PopupToMenuItemsMapper.kt"

# ---------------------------------------------------------------------------
# 148 -> 161 API 适配（Android Components）
#   1) SharedTransitionScope.ResizeMode.ScaleToBounds 在 161 已移除
#   2) AcornColors.ripple 在 161 已移除，161 自己用 colorScheme.onSurface
#   3) currentWindowAdaptiveInfo() 在 161 标记为 DeprecationLevel.ERROR
# ---------------------------------------------------------------------------
python3 - "$TOOLBAR_DIR/BrowserDisplayToolbar.kt" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
source = path.read_text(encoding="utf-8")
old = "                    resizeMode = SharedTransitionScope.ResizeMode.ScaleToBounds(),\n"
if source.count(old) != 1:
    raise SystemExit("经典工具栏适配失败：ScaleToBounds 参数行不唯一")
source = source.replace(old, "", 1)
path.write_text(source, encoding="utf-8")
print("Classic toolbar resizeMode adapted for Firefox 161 Compose.")
PY

python3 - "$TOOLBAR_DIR/ui/PopupToMenuItemsMapper.kt" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
source = path.read_text(encoding="utf-8")
old = "color = AcornTheme.colors.ripple,"
new = "color = MaterialTheme.colorScheme.onSurface,"
if source.count(old) != 1:
    raise SystemExit("经典工具栏适配失败：AcornColors.ripple 调用点不唯一")
source = source.replace(old, new, 1)
path.write_text(source, encoding="utf-8")
print("Classic toolbar ripple color adapted for Firefox 161 AcornColors.")
PY

python3 - "$TOOLBAR_DIR/ui/FullDisplayToolbar.kt" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
source = path.read_text(encoding="utf-8")

old_block = """    val windowSizeClass = currentWindowAdaptiveInfo().windowSizeClass
    val isSmallWidthScreen = remember(windowSizeClass) {
        windowSizeClass.minWidthDp < WindowSizeClass.WIDTH_DP_MEDIUM_LOWER_BOUND
    }"""
new_block = """    val isSmallWidthScreen =
        LocalConfiguration.current.screenWidthDp < WindowSizeClass.WIDTH_DP_MEDIUM_LOWER_BOUND"""
if source.count(old_block) != 1:
    raise SystemExit("经典工具栏适配失败：windowSizeClass 计算块不唯一")
source = source.replace(old_block, new_block, 1)

deprecated_import = "import androidx.compose.material3.adaptive.currentWindowAdaptiveInfo\n"
if source.count(deprecated_import) == 1:
    source = source.replace(deprecated_import, "", 1)

anchor = "import androidx.compose.ui.Modifier\n"
dupe = "import androidx.compose.ui.platform.LocalConfiguration\n"
if source.count(anchor) != 1:
    raise SystemExit("经典工具栏适配失败：Modifier 导入锚点不唯一")
if source.count(dupe) == 0:
    source = source.replace(anchor, anchor + dupe, 1)

path.write_text(source, encoding="utf-8")
print("Classic toolbar adaptive width source adapted for Firefox 161.")
PY

# ---------------------------------------------------------------------------
# 148 的 UI 文件在 @Preview 里使用 org.mozilla.fenix.theme.Theme /
# ThemeProvider，这两个预览辅助类型在 161 已移除。预览不参与 APK 产物，
# 统一移除预览函数与对应导入。
# ---------------------------------------------------------------------------
find "$ROOT/mobile/android/fenix/app/src" -name '*.kt' -print0 |
  xargs -0 -r python3 "$MOD_DIR/strip_previews.py"

# ---------------------------------------------------------------------------
# 经典 UI 第一步：把菜单的 2x2 宫格改回 148 旧版的纵向列表。
#
# 148 关闭 Unified Search / Trust Panel 后走 legacy View 工具栏，菜单是
# DefaultToolbarMenu 的纵向条目列表。161 只剩 Compose 菜单，其
# LibraryMenuGroup（历史/书签/下载/密码）用 Row + weight 排成宫格，这里改回
# Column 纵向排列，每个条目占满一行，与 148 旧版观感一致。
# ---------------------------------------------------------------------------
MENU_MAIN="$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/menu/compose/MainMenu.kt"

python3 - "$MENU_MAIN" <<'PYMENULIST'
from pathlib import Path
import sys

path = Path(sys.argv[1])
source = path.read_text(encoding="utf-8")

old_row = """    Row(
        Modifier.fillMaxWidth().height(IntrinsicSize.Min).semantics {
            this.collectionInfo =
                CollectionInfo(
                    rowCount = 1,
                    columnCount = if (showPasswords) 4 else 3,
                )
        },
        horizontalArrangement = Arrangement.SpaceEvenly,
        verticalAlignment = Alignment.CenterVertically,
    ) {"""
new_column = """    Column(
        Modifier.fillMaxWidth().semantics {
            this.collectionInfo =
                CollectionInfo(
                    rowCount = if (showPasswords) 4 else 3,
                    columnCount = 1,
                )
        },
    ) {"""
if source.count(old_row) != 1:
    raise SystemExit("经典菜单适配失败：LibraryMenuGroup 的 Row 布局不唯一")
source = source.replace(old_row, new_column, 1)

# 列式布局下每个条目占满整行，不再按权重平分宽度。
source = source.replace("Modifier.weight(1f).fillMaxHeight()", "Modifier.fillMaxWidth()")

# 宫格之间的横向 spacer 在列式布局下不再需要。
source = source.replace("\n        Spacer(Modifier.width(spacerWidth))\n", "\n")

path.write_text(source, encoding="utf-8")
print("Classic vertical menu list restored (LibraryMenuGroup: Row -> Column).")
PYMENULIST
