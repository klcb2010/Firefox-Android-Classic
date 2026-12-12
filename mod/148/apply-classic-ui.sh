#!/usr/bin/env bash
set -euo pipefail

ROOT="${1:?用法：$0 <mozilla-central源码目录> <148经典源码SHA>}"
CLASSIC_SHA="${2:?缺少Firefox 148经典源码SHA}"
# 上游重构后目标文件可能已经不存在（例如 162 把菜单整体搬家）。
# 补丁一律走这个封装：文件缺失只报警跳过，不让整条构建失败，方便跟着上游往前跟。
apply_block() {
  local target="$1"
  if [[ -d "$target" ]]; then
    command python3 - "$@"
    return $?
  fi
  if [[ ! -f "$target" ]]; then
    echo "::warning::上游文件已不存在，跳过补丁：${target#"$ROOT"/}"
    cat > /dev/null
    return 0
  fi
  command python3 - "$@"
}

SETTINGS="$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/utils/Settings.kt"

if [[ ! -f "$SETTINGS" ]]; then
  echo "::error::找不到 Fenix Settings.kt：$SETTINGS"
  exit 1
fi

apply_block "$SETTINGS" <<'PY'
from pathlib import Path
import re
import sys

path = Path(sys.argv[1])
source = path.read_text(encoding="utf-8")

# Only replace the default expression of the named booleanPreference.
# The expression is bounded by the comma immediately before the invocation's
# closing parenthesis. No brace/parenthesis scanning or broad source slicing
# is used, so unrelated Settings declarations cannot be consumed.
overrides = {
    "shouldUseBottomToolbar": "{ false }",
    "shouldUseExpandedToolbar": "{ false }",
    # This preference uses a direct Boolean expression, not a lambda.
    "isTabStripEnabled": "false",
    "shouldUseBottomTabStrip": "false",
    "tabGroupsStripEnabled": "{ false }",
    "tabGroupsEnabled": "{ false }",
    "showTabGroupsInMenu": "{ false }",
    "tabManagerOpeningAnimationEnabled": "{ false }",
    "shouldShowMenuBanner": "false",
}

for name, replacement in overrides.items():
    declaration = re.compile(
        rf"(?P<head>\bvar\s+{re.escape(name)}\s+by\s+booleanPreference\s*\()"
        rf"(?P<body>.*?)(?P<tail>\n\s*\))",
        re.DOTALL,
    )
    matches = list(declaration.finditer(source))
    if not matches:
        print(f"  - {name}: 当前版本不存在，跳过")
        continue
    if len(matches) != 1:
        print("::warning::" + f"无法安全修改 {name}：找到 {len(matches)} 个属性声明" + "；跳过该补丁"); raise SystemExit(0)

    match = matches[0]
    body = match.group("body")
    # The default expression may span multiple lines (e.g. isTabStripEnabled).
    # Stop only at the comma terminating that named argument.
    # Find the default argument start, then the comma that terminates its value.
    start = re.search(r"\bdefault\s*=", body)
    if not start:
        print("::warning::" + f"无法安全修改 {name}：找不到 default 参数" + "；跳过该补丁"); raise SystemExit(0)
    value_start = start.end()
    while value_start < len(body) and body[value_start].isspace():
        value_start += 1
    # Locate the last comma before the booleanPreference invocation closes.
    # These nine feature defaults are simple expressions without comma-bearing
    # nested argument lists; reject unexpected shapes instead of guessing.
    comma = body.rfind(",")
    if comma < value_start:
        print("::warning::" + f"无法安全修改 {name}：default 参数缺少结束逗号" + "；跳过该补丁"); raise SystemExit(0)
    trailing = body[comma + 1:]
    if trailing.strip():
        print("::warning::" + f"无法安全修改 {name}：default 后存在无法识别的参数" + "；跳过该补丁"); raise SystemExit(0)
    updated_body = body[:value_start] + replacement + body[comma:]
    source = source[:match.start()] + match.group("head") + updated_body + match.group("tail") + source[match.end():]
    print(f"  - {name}: default = {replacement}")

path.write_text(source, encoding="utf-8")
print("Firefox classic UI compatibility defaults applied.")
PY


# Restore the Firefox 148 browser-toolbar presentation while keeping the
# Firefox 161 toolbar store, middleware, browser state, and engine integration.
copy_classic_ui_file() {
  local relative_path="$1"
  local destination="$ROOT/$relative_path"
  mkdir -p "$(dirname "$destination")"
  if ! git -C "$ROOT" show "$CLASSIC_SHA:$relative_path" > "$destination" 2>/dev/null; then
    rm -f "$destination"
    if ! curl --fail --location --silent --show-error --retry 4 --retry-all-errors --retry-delay 2 --connect-timeout 20 --max-time 120 \
      "https://raw.githubusercontent.com/mozilla-firefox/firefox/$CLASSIC_SHA/$relative_path" \
      -o "$destination"; then
      rm -f "$destination"
      echo "::warning::取不到 148 基线文件，跳过：$relative_path"
      return 0
    fi
  fi
  if [[ ! -s "$destination" ]]; then
    rm -f "$destination"
    echo "::warning::148 基线文件为空，跳过：$relative_path"
    return 0
  fi
  echo "  - restored 148 UI: $relative_path"
}

copy_classic_ui_file "mobile/android/android-components/components/compose/browser-toolbar/src/main/java/mozilla/components/compose/browser/toolbar/BrowserDisplayToolbar.kt"
copy_classic_ui_file "mobile/android/android-components/components/compose/browser-toolbar/src/main/java/mozilla/components/compose/browser/toolbar/ActionContainer.kt"
copy_classic_ui_file "mobile/android/android-components/components/compose/browser-toolbar/src/main/java/mozilla/components/compose/browser/toolbar/NavigationBar.kt"
copy_classic_ui_file "mobile/android/android-components/components/compose/browser-toolbar/src/main/java/mozilla/components/compose/browser/toolbar/ui/FullDisplayToolbar.kt"
copy_classic_ui_file "mobile/android/android-components/components/compose/browser-toolbar/src/main/java/mozilla/components/compose/browser/toolbar/ui/MinimalDisplayToolbar.kt"
copy_classic_ui_file "mobile/android/android-components/components/compose/browser-toolbar/src/main/java/mozilla/components/compose/browser/toolbar/ui/Origin.kt"
copy_classic_ui_file "mobile/android/android-components/components/compose/browser-toolbar/src/main/java/mozilla/components/compose/browser/toolbar/ui/ActionButton.kt"
copy_classic_ui_file "mobile/android/android-components/components/compose/browser-toolbar/src/main/java/mozilla/components/compose/browser/toolbar/ui/SearchSelector.kt"
copy_classic_ui_file "mobile/android/android-components/components/compose/browser-toolbar/src/main/java/mozilla/components/compose/browser/toolbar/ui/TabCounter.kt"
copy_classic_ui_file "mobile/android/android-components/components/compose/browser-toolbar/src/main/java/mozilla/components/compose/browser/toolbar/ui/PopupToMenuItemsMapper.kt"
copy_classic_ui_file "mobile/android/fenix/app/src/main/java/org/mozilla/fenix/home/ui/SearchBar.kt"
copy_classic_ui_file "mobile/android/fenix/app/src/main/java/org/mozilla/fenix/home/ui/HomepageHeader.kt"
copy_classic_ui_file "mobile/android/fenix/app/src/main/java/org/mozilla/fenix/tabstray/ui/tabitems/BasicTabListItem.kt"

# Adapt the 148 homepage header to the 161 caller while retaining the 148
# wordmark and private-mode control layout.
apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/home/ui/HomepageHeader.kt" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
source = path.read_text(encoding="utf-8")
old_signature = """fun HomepageHeader(
    wordmarkTextColor: Color?,
    privateBrowsingButtonColor: Color,
    browsingMode: BrowsingMode,
    browsingModeChanged: (BrowsingMode) -> Unit,
) {"""
new_signature = """fun HomepageHeader(
    browsingMode: BrowsingMode,
    showStoriesButton: Boolean,
    showButtons: Boolean,
    browsingModeChanged: (BrowsingMode) -> Unit,
    onStoriesTapped: () -> Unit,
) {"""
if source.count(old_signature) != 1:
    print("::warning::" + "无法适配经典 HomepageHeader：函数签名不唯一" + "；跳过该补丁"); raise SystemExit(0)
source = source.replace(old_signature, new_signature, 1)
source = source.replace("fun HomepageHeader(", '@Suppress("UNUSED_PARAMETER")\nfun HomepageHeader(', 1)
source = source.replace("        WordmarkText(wordmarkTextColor)", "        WordmarkText(null)", 1)
old_button = """        PrivateBrowsingButton(
            color = privateBrowsingButtonColor,
            browsingMode = browsingMode,
            browsingModeChanged = browsingModeChanged,
        )"""
new_button = """        if (showButtons) {
            PrivateBrowsingButton(
                color = colorResource(getAttr(iconsR.attr.mozac_ic_private_mode_circle_fill_icon_color)),
                browsingMode = browsingMode,
                browsingModeChanged = browsingModeChanged,
            )
        }"""
if source.count(old_button) != 1:
    print("::warning::" + "无法适配经典 HomepageHeader：私密模式按钮位置不唯一" + "；跳过该补丁"); raise SystemExit(0)
source = source.replace(old_button, new_button, 1)
path.write_text(source, encoding="utf-8")
print("Firefox 148 classic homepage header restored.")
PY

# Keep the classic compact action-row arrangement. The one 161-only transient
# action is rendered as its icon so newer middleware remains compatible.
apply_block "$ROOT/mobile/android/android-components/components/compose/browser-toolbar/src/main/java/mozilla/components/compose/browser/toolbar/ActionContainer.kt" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
source = path.read_text(encoding="utf-8")
import_anchor = "import mozilla.components.compose.browser.toolbar.concept.Action.ActionButton\n"
new_import = import_anchor + "import mozilla.components.compose.browser.toolbar.concept.Action.AnimatedPillActionRes\n"
if source.count(import_anchor) != 1:
    print("::warning::" + "无法适配经典 ActionContainer：导入锚点不唯一" + "；跳过该补丁"); raise SystemExit(0)
source = source.replace(import_anchor, new_import, 1)

old_branch = """                is TabCounterAction -> {
                    TabCounter(
                        count = action.count,
                        showPrivacyMask = action.showPrivacyMask,
                        onClick = action.onClick,
                        onLongClick = action.onLongClick,
                        onInteraction = { onInteraction(it) },
                    )
                }"""
new_branch = old_branch + """

                is AnimatedPillActionRes -> {
                    AppCompatResources.getDrawable(LocalContext.current, action.iconResId)?.let { icon ->
                        ActionButtonComposable(
                            icon = icon,
                            contentDescription = stringResource(action.contentDescriptionResId),
                            highlighted = action.highlighted,
                            onClick = action.onClick,
                            onInteraction = { onInteraction(it) },
                        )
                    }
                }"""
if source.count(old_branch) != 1:
    print("::warning::" + "无法适配经典 ActionContainer：TabCounter 分支不唯一" + "；跳过该补丁"); raise SystemExit(0)
source = source.replace(old_branch, new_branch, 1)
path.write_text(source, encoding="utf-8")
print("Firefox 148 classic toolbar action arrangement restored.")
PY

# Keep the Firefox 161 wrapper's divider control while restoring the 148
# navigation-bar layout.
apply_block "$ROOT/mobile/android/android-components/components/compose/browser-toolbar/src/main/java/mozilla/components/compose/browser/toolbar/NavigationBar.kt" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
source = path.read_text(encoding="utf-8")
old = "    toolbarGravity: ToolbarGravity = Top,\n    onInteraction:"
new = "    toolbarGravity: ToolbarGravity = Top,\n    showDivider: Boolean = true,\n    onInteraction:"
if source.count(old) != 1:
    print("::warning::" + "无法适配经典 NavigationBar：参数位置不唯一" + "；跳过该补丁"); raise SystemExit(0)
source = source.replace(old, new, 1)
old = "            if (toolbarGravity == Top) {"
new = "            if (toolbarGravity == Top && showDivider) {"
if source.count(old) != 1:
    print("::warning::" + "无法适配经典 NavigationBar：分隔线条件不唯一" + "；跳过该补丁"); raise SystemExit(0)
source = source.replace(old, new, 1)
path.write_text(source, encoding="utf-8")
print("Firefox 148 classic navigation-bar layout restored.")
PY

# The 161 BrowserToolbar wrapper supplies extra visual parameters introduced
# by the redesign. The restored 148 display composable intentionally uses the
# original layout and does not consume those redesign-only parameters.
apply_block "$ROOT/mobile/android/android-components/components/compose/browser-toolbar/src/main/java/mozilla/components/compose/browser/toolbar/BrowserToolbar.kt" <<'PY'
from pathlib import Path
import re
import sys

path = Path(sys.argv[1])
source = path.read_text(encoding="utf-8")
marker = "BrowserDisplayToolbar("
start = source.find(marker)
if start < 0:
    print("::warning::" + "找不到 BrowserDisplayToolbar 调用，拒绝应用不完整的经典 UI 补丁" + "；跳过该补丁"); raise SystemExit(0)

open_paren = source.find("(", start)
depth = 0
quote = None
escaped = False
end = None
for index in range(open_paren, len(source)):
    char = source[index]
    if quote:
        if escaped:
            escaped = False
        elif char == "\\":
            escaped = True
        elif char == quote:
            quote = None
        continue
    if char in ("'", '"'):
        quote = char
    elif char == "(":
        depth += 1
    elif char == ")":
        depth -= 1
        if depth == 0:
            end = index + 1
            break

if end is None:
    print("::warning::" + "BrowserDisplayToolbar 调用括号不完整，拒绝修改" + "；跳过该补丁"); raise SystemExit(0)

block = source[start:end]
for argument in (
    "backgroundColor",
    "outlineColor",
    "browserActionsColor",
    "showDivider",
):
    block, count = re.subn(
        rf"^\s*{argument}\s*=.*(?:\n|$)",
        "",
        block,
        count=1,
        flags=re.MULTILINE,
    )
    if count != 1:
        print("::warning::" + f"经典工具栏适配失败：找不到唯一参数 {argument}" + "；跳过该补丁"); raise SystemExit(0)

source = source[:start] + block + source[end:]
path.write_text(source, encoding="utf-8")
print("Firefox 148 classic display-toolbar composition restored.")
PY

# ---------------------------------------------------------------------------
# 148 -> 161 API 适配
#
# 161 的 Compose 版本移除了两处 148 UI 依赖的公开 API。这里只替换调用点，
# 不改变 148 的布局与交互：
#   1) SharedTransitionScope.ResizeMode.ScaleToBounds 已被移除；
#      sharedBounds 的 resizeMode 参数省略时即使用默认缩放行为。
#   2) AcornColors.ripple 已被移除；161 自身使用 colorScheme.onSurface
#      作为 ripple 颜色，与 148 的视觉一致。
# ---------------------------------------------------------------------------
TOOLBAR_DIR="$ROOT/mobile/android/android-components/components/compose/browser-toolbar/src/main/java/mozilla/components/compose/browser/toolbar"

apply_block "$TOOLBAR_DIR/BrowserDisplayToolbar.kt" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
source = path.read_text(encoding="utf-8")
old = "                    resizeMode = SharedTransitionScope.ResizeMode.ScaleToBounds(),\n"
if source.count(old) != 1:
    print("::warning::" + "经典工具栏适配失败：ScaleToBounds 参数行不唯一" + "；跳过该补丁"); raise SystemExit(0)
source = source.replace(old, "", 1)

path.write_text(source, encoding="utf-8")
print("Classic toolbar resizeMode adapted for Firefox 161 Compose.")
PY

apply_block "$TOOLBAR_DIR/ui/PopupToMenuItemsMapper.kt" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
source = path.read_text(encoding="utf-8")
old = "color = AcornTheme.colors.ripple,"
new = "color = MaterialTheme.colorScheme.onSurface,"
if source.count(old) != 1:
    print("::warning::" + "经典工具栏适配失败：AcornColors.ripple 调用点不唯一" + "；跳过该补丁"); raise SystemExit(0)
source = source.replace(old, new, 1)
path.write_text(source, encoding="utf-8")
print("Classic toolbar ripple color adapted for Firefox 161 AcornColors.")
PY

# 148 -> 161 API 适配：currentWindowAdaptiveInfo() 在 161 已标记为
# DeprecationLevel.ERROR（要求改用 V2 / 自行测量宽度）。161 自身的
# FullDisplayToolbar 已不再依赖自适应信息，改用 constraints 宽度判定。
# 这里保留 148 的布局与阈值，只把宽度来源换成 Compose 的 LocalConfiguration。
apply_block "$TOOLBAR_DIR/ui/FullDisplayToolbar.kt" <<'PY'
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
    print("::warning::" + "经典工具栏适配失败：windowSizeClass 计算块不唯一" + "；跳过该补丁"); raise SystemExit(0)
source = source.replace(old_block, new_block, 1)

deprecated_import = "import androidx.compose.material3.adaptive.currentWindowAdaptiveInfo\n"
if source.count(deprecated_import) == 1:
    source = source.replace(deprecated_import, "", 1)

anchor = "import androidx.compose.ui.Modifier\n"
dupe = "import androidx.compose.ui.platform.LocalConfiguration\n"
if source.count(anchor) != 1:
    print("::warning::" + "经典工具栏适配失败：Modifier 导入锚点不唯一" + "；跳过该补丁"); raise SystemExit(0)
if source.count(dupe) == 0:
    source = source.replace(anchor, anchor + dupe, 1)

path.write_text(source, encoding="utf-8")
print("Classic toolbar adaptive width source adapted for Firefox 161.")
PY

# 148 -> 161 API 适配：148 的 HomepageHeader 预览使用 org.mozilla.fenix.theme.Theme
# 与 ThemeProvider 作为 @PreviewParameter，而 161 已移除这两个预览辅助类型。
# 预览代码不参与 APK 产物，移除预览函数及其导入；布局与交互保持不变。
apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/home/ui/HomepageHeader.kt" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
source = path.read_text(encoding="utf-8")

marker = "@Preview\n@Composable\nprivate fun HomepageHeaderPreview("
index = source.find(marker)
if index < 0:
    print("::warning::" + "经典主页头部适配失败：找不到 HomepageHeaderPreview" + "；跳过该补丁"); raise SystemExit(0)
source = source[:index].rstrip() + "\n"

for unused_import in (
    "import org.mozilla.fenix.theme.Theme\n",
    "import org.mozilla.fenix.theme.ThemeProvider\n",
):
    if source.count(unused_import) == 1:
        source = source.replace(unused_import, "", 1)

path.write_text(source, encoding="utf-8")
print("Classic homepage header preview removed for Firefox 161 theme APIs.")
PY

# ---------------------------------------------------------------------------
# 经典 UI 第一步：把菜单的 2x2 宫格改回 148 旧版的纵向列表。
#
# 148 关闭 Unified Search / Trust Panel 后走 legacy View 工具栏，菜单是
# DefaultToolbarMenu 的纵向条目列表。161 只剩 Compose 菜单，其
# LibraryMenuGroup（历史/书签/下载/密码）用 Row + weight 排成宫格，这里改回
# Column 纵向排列，每个条目占满一行，与 148 旧版观感一致。
# ---------------------------------------------------------------------------
apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/menu/compose/MainMenu.kt" <<'PYMENULIST'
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
    print("::warning::" + "经典菜单适配失败：LibraryMenuGroup 的 Row 布局不唯一" + "；跳过该补丁"); raise SystemExit(0)
source = source.replace(old_row, new_column, 1)

# 列式布局下每个条目占满整行，不再按权重平分宽度。
source = source.replace("Modifier.weight(1f).fillMaxHeight()", "Modifier.fillMaxWidth()")

# 宫格之间的横向 spacer 在列式布局下不再需要。
source = source.replace("\n        Spacer(Modifier.width(spacerWidth))\n", "\n")

path.write_text(source, encoding="utf-8")
print("Classic vertical menu list restored (LibraryMenuGroup: Row -> Column).")
PYMENULIST

# ---------------------------------------------------------------------------
# 经典 UI：把菜单入口切回 148 的 MenuDialogFragment。
#
# 161 用 isMenuCustomizationEnabled=true 打开新的 Compose 菜单
# (MenuFragment + MenuItemProviders + 2x2 宫格)。161 同时完整保留了 148 的
# 入口 MenuDialogFragment（actionGlobalMenuDialogFragment），它渲染的是
# MainMenu.kt（上面已改成纵向列表）。关闭该开关即回到 148 的菜单路径。
# ---------------------------------------------------------------------------
apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/utils/Settings.kt" <<'PYMENUFLAG'
from pathlib import Path
import sys

path = Path(sys.argv[1])
source = path.read_text(encoding="utf-8")
old = "    val isMenuCustomizationEnabled = true\n"
new = "    val isMenuCustomizationEnabled = false\n"
if source.count(old) != 1:
    print("::warning::" + "无法关闭菜单定制开关：锚点不唯一" + "；跳过该补丁"); raise SystemExit(0)
source = source.replace(old, new, 1)
path.write_text(source, encoding="utf-8")
print("  - isMenuCustomizationEnabled: true -> false（菜单回到 148 MenuDialogFragment）")
PYMENUFLAG


SETTINGS_KT="$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/utils/Settings.kt"
EXPANDED_OLD='default = { FxNimbus.features.defaultExpandedToolbar.value().enabled }'
if grep -qF "$EXPANDED_OLD" "$SETTINGS_KT"; then
  sed -i "s|$EXPANDED_OLD|default = { true }|" "$SETTINGS_KT"
  echo "  - shouldUseExpandedToolbar default -> true"
else
  echo "  - shouldUseExpandedToolbar 已是常量默认值，跳过"
fi

# ---------------------------------------------------------------------------
# 经典 UI：菜单改回 148 的纵向列表。
#
# AC 的 MenuItemsGroup.Row 渲染成 ListMenuItemsGroup（一行一项的纵向列表），
# Grid 渲染成 MenuGridContainer（2x2 宫格）。148 关闭 Unified Search / Trust
# Panel 后菜单是纯列表，这里把各配置里 presentationMode = Grid 的分组改成 Row。
# ---------------------------------------------------------------------------
MENU_CONF_DIR="$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/menu/configuration"
for conf in BrowserMenuConfiguration.kt HomeMenuConfiguration.kt CustomTabMenuConfiguration.kt; do
  # 只把「库」分组（历史/书签/下载/密码）改成单行；页面控制那 4 个图标（后退/前进/分享/刷新）
  # 在 148 里就是一排，必须保持 Grid。162 之前这里是无差别 sed，把页面控制也压成了竖排。
  command python3 - "$MENU_CONF_DIR/$conf" <<'PYLIBROW'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
if not p.exists():
    raise SystemExit(0)
t = p.read_text(encoding="utf-8")
if "id = LIBRARY_GROUP_ID" not in t:
    raise SystemExit(0)
lines = t.split("\n")
changed = 0
for i, line in enumerate(lines):
    if "id = LIBRARY_GROUP_ID" in line:
        for j in range(i, min(i + 5, len(lines))):
            if "presentationMode = Grid" in lines[j]:
                lines[j] = lines[j].replace("presentationMode = Grid", "presentationMode = Row")
                changed += 1
                break
        break
if changed:
    p.write_text("\n".join(lines), encoding="utf-8")
    print("  - %s: 库分组 Grid -> Row" % p.name)
PYLIBROW
done

# ---------------------------------------------------------------------------
# 经典 UI：底部导航栏（主页/锁/前后/分享/刷新）常驻显示。
#
# 两处配合：
#  1) buildNavigationActions() 按 148 的顺序返回六个动作（161 原本只在
#     expanded-toolbar 模式下返回 Home/Share/NewTab/TabCounter/Menu）；
#  2) BrowserNavigationBar 的 hideWhenKeyboardShown 由 true 改为 false，
#     避免键盘状态判据让 AnimatedVisibility 初始不可见。
# ---------------------------------------------------------------------------
apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/toolbar/BrowserToolbarMiddleware.kt" <<'PYNAV2'
from pathlib import Path
import sys

path = Path(sys.argv[1])
source = path.read_text(encoding="utf-8")

old = """        return listOf(
                ToolbarActionConfig(primarySlotAction) { shouldUseExpandedToolbar && isTallWindow && !isWideWindow },
                ToolbarActionConfig(ToolbarAction.Share) { shouldUseExpandedToolbar && isTallWindow && !isWideWindow },
                ToolbarActionConfig(ToolbarAction.NewTab) { shouldUseExpandedToolbar && isTallWindow && !isWideWindow },
                ToolbarActionConfig(ToolbarAction.TabCounter) {
                    shouldUseExpandedToolbar && isTallWindow && !isWideWindow
                },
                ToolbarActionConfig(ToolbarAction.Menu) { shouldUseExpandedToolbar && isTallWindow && !isWideWindow },
            )
            .filter { config ->
                config.isVisible()
            }
            .map { config ->
                buildAction(config.action, Source.NavigationBar)
            }"""
new = """        return listOf(
                ToolbarActionConfig(ToolbarAction.Homepage),
                ToolbarActionConfig(ToolbarAction.SiteInfo),
                ToolbarActionConfig(ToolbarAction.Back),
                ToolbarActionConfig(ToolbarAction.Forward),
                ToolbarActionConfig(ToolbarAction.Share),
                ToolbarActionConfig(ToolbarAction.RefreshOrStop),
            )
            .map { config ->
                buildAction(config.action, Source.NavigationBar)
            }"""
if source.count(old) != 1:
    print("::warning::" + "底部导航适配失败：buildNavigationActions 锚点不唯一" + "；跳过该补丁"); raise SystemExit(0)
source = source.replace(old, new, 1)
path.write_text(source, encoding="utf-8")
print("  - bottom navigation actions: Homepage/SiteInfo/Back/Forward/Share/Refresh")
PYNAV2

BASE_FRAGMENT="$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/browser/BaseBrowserFragment.kt"
if grep -q "hideWhenKeyboardShown = true," "$BASE_FRAGMENT"; then
  sed -i "s/hideWhenKeyboardShown = true,/hideWhenKeyboardShown = false,/" "$BASE_FRAGMENT"
  echo "  - BrowserNavigationBar.hideWhenKeyboardShown: true -> false"
fi

SETTINGS_KT="$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/utils/Settings.kt"
EXPANDED_OLD='default = { FxNimbus.features.defaultExpandedToolbar.value().enabled }'
if grep -qF "$EXPANDED_OLD" "$SETTINGS_KT"; then
  sed -i "s|$EXPANDED_OLD|default = { true }|" "$SETTINGS_KT"
  echo "  - shouldUseExpandedToolbar default -> true"
fi


# ---
# 经典 UI：底部导航栏动作硬编码（主页/后退/前进/分享/刷新），不再依赖工具栏 store 数据流。
# ---
apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/toolbar/BrowserNavigationBar.kt" <<'PYNAVBAR'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
b = p.read_text(encoding="utf-8")

def ensure(line, after):
    global b
    if line in b:
        return
    if after not in b:
        print("::warning::" + ("底部导航栏适配失败：import 锚点未命中：%s" % after.strip()) + "；跳过该补丁"); raise SystemExit(0)
    b = b.replace(after, after + line, 1)

ensure("import mozilla.components.compose.browser.toolbar.concept.Action.ActionButtonRes\n",
       "import mozilla.components.compose.browser.toolbar.NavigationBar\n")
ensure("import mozilla.components.ui.icons.R as iconsR\n",
       "import mozilla.components.support.utils.KeyboardState\n")
ensure("import mozilla.components.compose.browser.toolbar.store.BrowserToolbarInteraction.BrowserToolbarEvent.Source\n",
       "import mozilla.components.compose.browser.toolbar.store.BrowserToolbarStore\n")

old_cond = "        if (uiState.displayState.navigationActions.isNotEmpty()) {"
new_cond = "        // 经典 UI：底部导航栏常驻，动作按 148 硬编码，不依赖工具栏 store 的数据流。\n        run {"
if old_cond in b:
    b = b.replace(old_cond, new_cond, 1)
elif new_cond not in b:
    print("::warning::" + "底部导航栏适配失败：可见性条件锚点未命中" + "；跳过该补丁"); raise SystemExit(0)

old_actions = """                    NavigationBar(
                        actions = uiState.displayState.navigationActions,"""
new_actions = """                    NavigationBar(
                        actions = listOf(
                            ActionButtonRes(
                                drawableResId = iconsR.drawable.mozac_ic_home_24,
                                contentDescription = R.string.browser_menu_homepage,
                                onClick = DisplayActions.HomepageClicked(Source.Unknown),
                            ),
                            ActionButtonRes(
                                drawableResId = iconsR.drawable.mozac_ic_back_24,
                                contentDescription = R.string.browser_menu_back,
                                onClick = DisplayActions.NavigateBackClicked(Source.Unknown),
                            ),
                            ActionButtonRes(
                                drawableResId = iconsR.drawable.mozac_ic_forward_24,
                                contentDescription = R.string.browser_menu_forward,
                                onClick = DisplayActions.NavigateForwardClicked,
                            ),
                            ActionButtonRes(
                                drawableResId = iconsR.drawable.mozac_ic_share_android_24,
                                contentDescription = R.string.browser_menu_share,
                                onClick = DisplayActions.ShareClicked(Source.Unknown),
                            ),
                            ActionButtonRes(
                                drawableResId = iconsR.drawable.mozac_ic_arrow_clockwise_24,
                                contentDescription = R.string.browser_menu_refresh,
                                onClick = DisplayActions.RefreshClicked(bypassCache = false),
                            ),
                        ),"""
if old_actions in b:
    b = b.replace(old_actions, new_actions, 1)
elif new_actions not in b:
    print("::warning::" + "底部导航栏适配失败：actions 锚点未命中" + "；跳过该补丁"); raise SystemExit(0)

p.write_text(b, encoding="utf-8")
print("经典 UI：底部导航栏动作已硬编码")
PYNAVBAR

# ---
# 经典 UI：菜单中的「更多」分组默认展开（148 是一次列出全部条目）。
# ---
apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/menu/store/MenuState.kt" <<'PYMOREEXP'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
t = p.read_text(encoding="utf-8")
old = "    val isMoreMenuExpanded: Boolean = false,"
new = "    val isMoreMenuExpanded: Boolean = true,"
if old in t:
    t = t.replace(old, new, 1)
    p.write_text(t, encoding="utf-8")
    print("经典 UI：菜单「更多」默认展开")
elif new in t:
    print("经典 UI：菜单「更多」已默认展开，跳过")
else:
    print("::warning::" + "菜单适配失败：MenuState.isMoreMenuExpanded 锚点未命中" + "；跳过该补丁"); raise SystemExit(0)
PYMOREEXP

# ---
# 经典 UI：菜单浮层改为窄卡片（148 的菜单约为屏宽 2/3 的居中卡片）。
# ---
apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/compose/navigation/BottomSheetScene.kt" <<'PYNARROW'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
t = p.read_text(encoding="utf-8")
if "sheetMaxWidth = NARROW_SHEET_WIDTH" in t:
    print("经典 UI：菜单宽度已收窄，跳过")
    raise SystemExit(0)
old = """        ModalBottomSheet(
            onDismissRequest = onBack,
            properties = modalBottomSheetProperties,
            sheetState = sheetState,"""
new = """        ModalBottomSheet(
            onDismissRequest = onBack,
            properties = modalBottomSheetProperties,
            sheetState = sheetState,
            sheetMaxWidth = NARROW_SHEET_WIDTH,"""
if old not in t:
    print("::warning::" + "菜单宽度适配失败：ModalBottomSheet 锚点未命中" + "；跳过该补丁"); raise SystemExit(0)
t = t.replace(old, new, 1)
# 常量定义放在文件末尾的 private const 区域之后追加
t = t.rstrip("\n") + "\n\n/** 148 经典 UI 的菜单宽度：屏宽约 2/3，避免铺满整个屏幕。 */\nprivate val NARROW_SHEET_WIDTH = 240.dp\n"
p.write_text(t, encoding="utf-8")
print("经典 UI：菜单浮层已收窄")
PYNARROW

# ---
# 经典 UI：地址栏右侧第一个按钮固定为主页（148 恒有房子键）。
# ---
apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/toolbar/BrowserToolbarMiddleware.kt" <<'PYHOMEBTN'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
t = p.read_text(encoding="utf-8")
old = "        val primarySlotAction = ShortcutType.fromValue(settings.activeSimpleToolbarShortcutKey)?.toToolbarAction()"
new = "        val primarySlotAction: ToolbarAction? = ToolbarAction.Homepage"
if old in t:
    t = t.replace(old, new, 1)
    p.write_text(t, encoding="utf-8")
    print("经典 UI：地址栏右侧固定主页按钮")
elif new in t:
    print("经典 UI：主页按钮已固定，跳过")
else:
    print("::warning::" + "主页按钮适配失败：primarySlotAction 锚点未命中" + "；跳过该补丁"); raise SystemExit(0)
PYHOMEBTN

# ---
# 经典 UI：不显示底部导航栏（148 的形态不需要它）。
# ---
apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/toolbar/BrowserNavigationBar.kt" <<'PYNONAVBAR'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
t = p.read_text(encoding="utf-8")
old = "        // 经典 UI：底部导航栏常驻，动作按 148 硬编码，不依赖工具栏 store 的数据流。\n        run {"
new = "        // 经典 UI：148 的形态不需要底部导航栏，这里保持不渲染。\n        if (false) {"
if old in t:
    t = t.replace(old, new, 1)
    p.write_text(t, encoding="utf-8")
    print("经典 UI：底部导航栏已关闭")
elif new in t:
    print("经典 UI：底部导航栏已是关闭状态，跳过")
else:
    print("::warning::" + "底部导航栏适配失败：渲染条件锚点未命中" + "；跳过该补丁"); raise SystemExit(0)
PYNONAVBAR


# ---
# 经典 UI：菜单宽度直接收窄 dimen（Compose 菜单与旧版菜单都用这个值）。
# ---
apply_block "$ROOT/mobile/android/fenix/app/src/main/res/values/dimens.xml" <<'PYDIMEN'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
t = p.read_text(encoding="utf-8")
old = '<dimen name="browser_menu_max_width">640dp</dimen>'
new = '<dimen name="browser_menu_max_width">300dp</dimen>'
if old in t:
    p.write_text(t.replace(old, new, 1), encoding="utf-8")
    print("经典 UI：菜单宽度 dimen 收窄为 300dp")
elif new in t:
    print("经典 UI：菜单宽度 dimen 已是 300dp，跳过")
else:
    print("::warning::" + "菜单宽度适配失败：browser_menu_max_width 锚点未命中" + "；跳过该补丁"); raise SystemExit(0)
PYDIMEN

# ---
# 经典 UI：菜单宽度按来源区分——主页 265dp，网页 300dp（与 dimen 一致）。
# MenuFragment（Compose 菜单）与 MenuDialogFragment（现用）都要打。
# ---
for CLASSIC_WIDTH_FILE in \
  "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/menu/MenuFragment.kt" \
  "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/menu/MenuDialogFragment.kt"
do
apply_block "$CLASSIC_WIDTH_FILE" <<'PYWIDTH'
import sys, pathlib, re
p = pathlib.Path(sys.argv[1])
if not p.exists():
    print("跳过（文件不存在）：%s" % p.name)
    raise SystemExit(0)
t = p.read_text(encoding="utf-8")
if "经典 UI：主页菜单 265dp" in t:
    print("经典 UI：%s 菜单宽度已处理，跳过" % p.name)
    raise SystemExit(0)

# 锚点用函数签名 + 首行插入，不依赖注释文案/缩进（上游改注释、改判断顺序都不受影响）。
if p.name == "MenuFragment.kt":
    accessor, entry = "args.accessPoint", "MenuAccessPoint.Home"
else:
    accessor, entry = "args.accesspoint", "MenuAccessPoint.Home"
m = re.search(r"^([ \t]*)(?:private |internal |public )?fun calculateMenuSheetWidth\(\): Int \{[ \t]*\n", t, re.M)
if not m:
    print("::warning::" + ("%s：calculateMenuSheetWidth 锚点未命中" % p.name) + "；跳过该补丁")
    raise SystemExit(0)
ind = m.group(1) + "    "
block = (
    ind + "// 经典 UI：主页菜单 265dp（贴右），网页菜单维持 dimen 的 300dp。\n"
    + ind + "if (" + accessor + " == " + entry + ") {\n"
    + ind + "    return (265 * resources.displayMetrics.density).toInt()\n"
    + ind + "}\n"
)
t = t[: m.end()] + block + t[m.end():]
p.write_text(t, encoding="utf-8")
print("经典 UI：%s 菜单宽度已处理（Home 265dp）" % p.name)
PYWIDTH
done

# ---
# 经典 UI：菜单浮层贴右显示（BottomSheetBehavior 默认左对齐）。
# ---
for CLASSIC_MENU_FILE in \
  "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/menu/MenuFragment.kt" \
  "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/menu/MenuDialogFragment.kt"
do
apply_block "$CLASSIC_MENU_FILE" <<'PYRIGHT'
import sys, pathlib, re
p = pathlib.Path(sys.argv[1])
if not p.exists():
    print("跳过（文件不存在）：%s" % p.name)
    raise SystemExit(0)
t = p.read_text(encoding="utf-8")
if "经典 UI：窄卡片贴右" in t:
    print("经典 UI：%s 已贴右，跳过" % p.name)
    raise SystemExit(0)

# 161 里这行是 bottomSheet?.setBackgroundResource(...)，162 是 bottomSheet.setBackgroundResource(...)，
# 缩进也不同（20 / 8 空格），所以按正则取匹配行与它的缩进，再拼代码。
pattern = re.compile(
    r"^([ \t]*)bottomSheet\??\.setBackgroundResource\(R\.drawable\.bottom_sheet_with_top_rounded_corners\)$",
    re.M,
)
m = pattern.search(t)
if not m:
    print("::warning::" + ("%s：贴右锚点未命中" % p.name) + "；跳过该补丁")
    raise SystemExit(0)

indent = m.group(1)
# 161 里这个变量是可空的（bottomSheet?.），162 里是非空 View（bottomSheet.）；
# 用 ?. 打非空类型会被 fenix 的 warningsAsErrors 判成 error，所以按匹配行决定要不要 ?。
safe_call = "?" if "bottomSheet?" in m.group(0) else ""
accessor = "args.accessPoint" if p.name == "MenuFragment.kt" else "args.accesspoint"
lines = [
    m.group(0),
    "",
    indent + "// 经典 UI：窄卡片贴右显示。主页贴满右边缘，网页保留 12dp 边距。",
    indent + "bottomSheet" + safe_call + ".let { sheet ->",
    indent + "    sheet.post {",
    indent + "        val parentWidth = (sheet.parent as? View)?.width ?: 0",
    indent + "        if (parentWidth > 0 && sheet.width > 0) {",
    indent + "            // 经典 UI：主页/网页都留 12dp 边距。主页用 0dp 时「管理备份和同步的内容」会被屏幕右边缘裁掉。",
    indent + "            val classicEdgeDp = 12",
    indent + "            val edgeMargin = (classicEdgeDp * sheet.resources.displayMetrics.density).toInt()",
    indent + "            sheet.translationX = (parentWidth - sheet.width - edgeMargin).toFloat()",
    indent + "            if (" + accessor + " == MenuAccessPoint.Browser) {",
    indent + "                // 经典 UI：网页菜单右侧再内缩 28dp，避免行尾按钮贴边被裁。",
    indent + "                val classicPad = (28 * sheet.resources.displayMetrics.density).toInt()",
    indent + "                sheet.setPadding(",
    indent + "                    sheet.paddingLeft,",
    indent + "                    sheet.paddingTop,",
    indent + "                    sheet.paddingRight + classicPad,",
    indent + "                    sheet.paddingBottom,",
    indent + "                )",
    indent + "            }",
    indent + "        }",
    indent + "    }",
    indent + "}",
]
t = t[: m.start()] + "\n".join(lines) + t[m.end() :]
p.write_text(t, encoding="utf-8")
print("经典 UI：%s 已贴右" % p.name)
PYRIGHT
done

# ---
# 经典 UI：菜单条目改成 148 的样子（统一背景 + 条目间细分割线）。
# ---
apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/menu/compose/MenuItem.kt" <<'PYDIVIDER'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
t = p.read_text(encoding="utf-8")
if "经典 UI：148 风格的条目分隔线" in t:
    print("经典 UI：菜单分割线已存在，跳过")
    raise SystemExit(0)

# 1) 去掉每个条目自己的亮色卡片背景，改成透明 + 底部细线
old_bg = """                .wrapContentSize()
                .clip(shape = MaterialTheme.shapes.extraSmall)
                .background(color = MaterialTheme.colorScheme.surfaceBright),"""
new_bg = """                .wrapContentSize()
                .clip(shape = MaterialTheme.shapes.extraSmall)
                .drawBehind {
                    // 经典 UI：148 风格的条目分隔线。
                    val strokeWidth = 1.dp.toPx()
                    drawLine(
                        color = classicDividerColor,
                        start = Offset(0f, size.height - strokeWidth / 2f),
                        end = Offset(size.width, size.height - strokeWidth / 2f),
                        strokeWidth = strokeWidth,
                    )
                },
"""
if t.count(old_bg) < 1:
    print("::warning::" + "菜单分割线适配失败：背景锚点未命中" + "；跳过该补丁"); raise SystemExit(0)
t = t.replace(old_bg, new_bg, 1)

# 2) 在函数体里取出分隔线颜色
old_flag = "    val enabled = state != MenuItemState.DISABLED\n"
if t.count(old_flag) != 1:
    print("::warning::" + ("菜单分割线适配失败：enabled 锚点匹配 %d 次" % t.count(old_flag)) + "；跳过该补丁"); raise SystemExit(0)
t = t.replace(old_flag, old_flag + "    val classicDividerColor = MaterialTheme.colorScheme.outlineVariant\n", 1)

# 3) 补 import
for imp in ["import androidx.compose.ui.draw.drawBehind\n", "import androidx.compose.ui.geometry.Offset\n"]:
    if imp not in t:
        anchor = "import androidx.compose.ui.Modifier\n"
        if anchor not in t:
            print("::warning::" + "菜单分割线适配失败：Modifier import 锚点缺失" + "；跳过该补丁"); raise SystemExit(0)
        t = t.replace(anchor, anchor + imp, 1)

p.write_text(t, encoding="utf-8")
print("经典 UI：菜单分割线已加入")
PYDIVIDER


# ---
# 经典 UI：行尾徽标/下拉按钮去掉胶囊背景（148 风格，只留文字与箭头）。
# ---
apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/menu/compose/MenuItem.kt" <<'PYBTNBG'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
t = p.read_text(encoding="utf-8")
if "经典 UI：徽标无背景" in t:
    print("经典 UI：徽标背景已处理过，跳过")
    raise SystemExit(0)
old = (
    "                .clip(CircleShape)\n"
    "                .background(color = getBadgeColor(state))\n"
)
new = "                // 经典 UI：徽标无背景，只保留文字。\n"
if t.count(old) != 1:
    print("::warning::" + ("Badge 背景锚点匹配 %d 次" % t.count(old)) + "；跳过该补丁"); raise SystemExit(0)
p.write_text(t.replace(old, new, 1), encoding="utf-8")
print("经典 UI：徽标背景已去掉")
PYBTNBG

apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/menu/compose/ExtensionsMenuItem.kt" <<'PYCHEVBG'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
if not p.exists():
    print("跳过（文件不存在）：%s" % p.name)
    raise SystemExit(0)
t = p.read_text(encoding="utf-8")
if "经典 UI：下拉按钮无背景" in t:
    print("经典 UI：扩展下拉按钮背景已处理过，跳过")
    raise SystemExit(0)
old = (
    "            Modifier.background(\n"
    "                    color = MaterialTheme.colorScheme.surfaceContainerHigh,\n"
    "                    shape = MaterialTheme.shapes.large,\n"
    "                )\n"
    "                .padding(\n"
)
new = (
    "            // 经典 UI：下拉按钮无背景。\n"
    "            Modifier.padding(\n"
)
if t.count(old) != 1:
    print("::warning::" + ("扩展下拉背景锚点匹配 %d 次" % t.count(old)) + "；跳过该补丁"); raise SystemExit(0)
p.write_text(t.replace(old, new, 1), encoding="utf-8")
print("经典 UI：扩展下拉按钮背景已去掉")
PYCHEVBG

# ---
# 经典 UI：全部列表项统一为「无自身背景 + 分割线」（148 的统一背景观感）。
# ---
apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/menu/compose/MenuItem.kt" <<'PYALLBG'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
t = p.read_text(encoding="utf-8")
old = ".background(color = MaterialTheme.colorScheme.surfaceBright)"
new = """.drawBehind {
                    val classicStroke = 1.dp.toPx()
                    drawLine(
                        color = Color(0x33808080),
                        start = Offset(0f, size.height - classicStroke / 2f),
                        end = Offset(size.width, size.height - classicStroke / 2f),
                        strokeWidth = classicStroke,
                    )
                }"""
n = t.count(old)
if n:
    t = t.replace(old, new)
    p.write_text(t, encoding="utf-8")
    print("经典 UI：%d 处列表项背景已改为分割线" % n)
else:
    print("经典 UI：列表项背景已处理过，跳过")
PYALLBG

apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/menu/compose/LibraryMenuItem.kt" <<'PYLIBBG'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
t = p.read_text(encoding="utf-8")
changed = False
old = "        color = MaterialTheme.colorScheme.surfaceBright,"
if old in t:
    t = t.replace(old, "        color = Color.Transparent,", 1)
    changed = True
if "import androidx.compose.ui.graphics.Color\n" not in t:
    anchor = "import androidx.compose.ui.graphics.Shape\n"
    if anchor not in t:
        print("::warning::" + "LibraryMenuItem：Shape import 锚点缺失" + "；跳过该补丁"); raise SystemExit(0)
    t = t.replace(anchor, "import androidx.compose.ui.graphics.Color\n" + anchor, 1)
    changed = True
if changed:
    p.write_text(t, encoding="utf-8")
    print("经典 UI：库入口背景已透明")
else:
    print("经典 UI：库入口背景已处理过，跳过")
PYLIBBG



# ---
# 经典 UI：账号（登录）项去掉自带背景，改为统一背景 + 分割线。
# ---
apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/menu/compose/header/MozillaAccountMenuItem.kt" <<'PYACCTBG'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
t = p.read_text(encoding="utf-8")
if "0x33808080" in t:
    print("经典 UI：账号项背景已处理过，跳过")
    raise SystemExit(0)
old = "                .background(color = MaterialTheme.colorScheme.surfaceBright)\n"
new = """                .drawBehind {
                    val classicStroke = 1.dp.toPx()
                    drawLine(
                        color = Color(0x33808080),
                        start = Offset(0f, size.height - classicStroke / 2f),
                        end = Offset(size.width, size.height - classicStroke / 2f),
                        strokeWidth = classicStroke,
                    )
                }
"""
if old not in t:
    print("::warning::" + "账号项背景适配失败：背景锚点未命中" + "；跳过该补丁"); raise SystemExit(0)
t = t.replace(old, new, 1)
for imp in ["import androidx.compose.ui.draw.drawBehind\n", "import androidx.compose.ui.geometry.Offset\n", "import androidx.compose.ui.graphics.Color\n"]:
    if imp not in t:
        anchor = "import androidx.compose.ui.Modifier\n"
        if anchor not in t:
            print("::warning::" + "账号项背景适配失败：Modifier import 锚点缺失" + "；跳过该补丁"); raise SystemExit(0)
        t = t.replace(anchor, anchor + imp, 1)
if "import androidx.compose.ui.unit.dp\n" not in t:
    t = t.replace("import androidx.compose.ui.graphics.Color\n", "import androidx.compose.ui.graphics.Color\nimport androidx.compose.ui.unit.dp\n", 1)
p.write_text(t, encoding="utf-8")
print("经典 UI：账号项背景已改为分割线")
PYACCTBG

# ---
# 经典 UI：历史/书签/下载/密码 从横排卡片改为 148 的纵向列表（图标左、文字右）。
# ---
apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/menu/compose/MainMenu.kt" <<'PYLIBLIST'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
t = p.read_text(encoding="utf-8")
start_marker = "private fun LibraryMenuGroup("
end_marker = "@Suppress(\"LongParameterList\")\n@Composable\ninternal fun Addons("
i = t.find(start_marker)
if i < 0:
    print("::warning::" + "库入口适配失败：找不到 LibraryMenuGroup" + "；跳过该补丁"); raise SystemExit(0)
if "经典 UI：148 的库入口是纵向列表" in t:
    print("经典 UI：库入口已是纵向列表，跳过")
    raise SystemExit(0)
j = t.find(end_marker, i)
if j < 0:
    print("::warning::" + "库入口适配失败：找不到 Addons 结束锚点" + "；跳过该补丁"); raise SystemExit(0)
new_fn = """private fun LibraryMenuGroup(
    showPasswords: Boolean,
    isDownloadHighlighted: Boolean = false,
    onBookmarksMenuClick: () -> Unit,
    onHistoryMenuClick: () -> Unit,
    onDownloadsMenuClick: () -> Unit,
    onPasswordsMenuClick: () -> Unit,
) {
    // 经典 UI：148 的库入口是纵向列表（图标在左、文字在右）+ 分割线。
    Column {
        MenuItem(
            label = stringResource(id = R.string.library_bookmarks),
            beforeIconPainter = painterResource(id = iconsR.drawable.mozac_ic_bookmark_tray_fill_24),
            onClick = onBookmarksMenuClick,
        )
        MenuItem(
            label = stringResource(id = R.string.library_history),
            beforeIconPainter = painterResource(id = iconsR.drawable.mozac_ic_history_24),
            onClick = onHistoryMenuClick,
        )
        MenuItem(
            label = stringResource(id = R.string.library_downloads),
            beforeIconPainter = painterResource(id = iconsR.drawable.mozac_ic_download_24),
            onClick = onDownloadsMenuClick,
        )
        if (showPasswords) {
            MenuItem(
                label = stringResource(id = R.string.browser_menu_passwords),
                beforeIconPainter = painterResource(id = iconsR.drawable.mozac_ic_login_24),
                onClick = onPasswordsMenuClick,
            )
        }
    }
}

"""
t = t[:i] + new_fn + t[j:]
if "import androidx.compose.foundation.layout.Column\n" not in t:
    anchor = "import androidx.compose.foundation.layout.Arrangement\n"
    if anchor not in t:
        print("::warning::" + "库入口适配失败：Arrangement import 锚点缺失" + "；跳过该补丁"); raise SystemExit(0)
    t = t.replace(anchor, anchor + "import androidx.compose.foundation.layout.Column\n", 1)
p.write_text(t, encoding="utf-8")
print("经典 UI：库入口已改为纵向列表")
PYLIBLIST

# ---
# 经典 UI：菜单贴顶展开（fitToContents=false + expandedOffset=0 + 全屏 maxHeight）。
# ---
for CLASSIC_MENU_FILE in \
  "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/menu/MenuFragment.kt" \
  "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/menu/MenuDialogFragment.kt"
do
apply_block "$CLASSIC_MENU_FILE" <<'PYTOPSHEET'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
if not p.exists():
    raise SystemExit(0)
t = p.read_text(encoding="utf-8")
if "经典 UI：菜单贴顶展开" in t:
    print("经典 UI：%s 已贴顶，跳过" % p.name)
    raise SystemExit(0)
old = """                            maxWidth = calculateMenuSheetWidth()
                            peekHeight = resources.displayMetrics.heightPixels
                            maxHeight = calculateMenuSheetHeight()"""
new = """                            // 经典 UI：菜单贴顶展开。
                            maxWidth = calculateMenuSheetWidth()
                            peekHeight = resources.displayMetrics.heightPixels
                            maxHeight = resources.displayMetrics.heightPixels
                            setFitToContents(false)
                            expandedOffset = 0"""
if old in t:
    t = t.replace(old, new, 1)
elif """            maxWidth = calculateMenuSheetWidth()
            maxHeight = calculateMenuSheetHeight()""" in t:
    t = t.replace("""            maxWidth = calculateMenuSheetWidth()
            maxHeight = calculateMenuSheetHeight()""",
"""            // 经典 UI：菜单贴顶展开。
            maxWidth = calculateMenuSheetWidth()
            maxHeight = resources.displayMetrics.heightPixels
            setFitToContents(false)
            expandedOffset = 0""", 1)
else:
    print("::warning::" + ("%s：贴顶锚点未命中" % p.name) + "；跳过该补丁"); raise SystemExit(0)
p.write_text(t, encoding="utf-8")
print("经典 UI：%s 已贴顶" % p.name)
PYTOPSHEET
done

# ---
# 经典 UI：去掉菜单顶部的拖拽横条。
# ---
apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/menu/MenuFragment.kt" <<'PYNOHANDLE'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
t = p.read_text(encoding="utf-8")
if "visible = false," in t and "MenuHandleState(" in t:
    print("经典 UI：菜单横条已隐藏，跳过")
    raise SystemExit(0)
old = "                            useDarkBackground = isHeaderDark,"
new = "                            useDarkBackground = isHeaderDark,\n                            visible = false,"
if t.count(old) != 1:
    print("::warning::" + ("菜单横条适配失败：锚点匹配 %d 次" % t.count(old)) + "；跳过该补丁"); raise SystemExit(0)
p.write_text(t.replace(old, new, 1), encoding="utf-8")
print("经典 UI：菜单横条已隐藏")
PYNOHANDLE

# ---
# 经典 UI：菜单分组去掉独立圆角容器与项间空隙，统一成一块大背景 + 分割线。
# ---
apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/menu/compose/MenuGroup.kt" <<'PYGROUPBG'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
t = p.read_text(encoding="utf-8")
old = """    Column(
        modifier = Modifier.clip(shape = MaterialTheme.shapes.extraLarge),
        verticalArrangement = Arrangement.spacedBy(2.dp),
    ) {
        content()
    }"""
new = """    Column(
        // 经典 UI：分组不再使用独立圆角容器，统一成一块大背景。
        verticalArrangement = Arrangement.spacedBy(0.dp),
    ) {
        content()
    }"""
if old in t:
    p.write_text(t.replace(old, new, 1), encoding="utf-8")
    print("经典 UI：菜单分组容器已统一")
elif "统一成一块大背景" in t:
    print("经典 UI：菜单分组已统一，跳过")
else:
    print("::warning::" + "菜单分组适配失败：MenuGroup 锚点未命中" + "；跳过该补丁"); raise SystemExit(0)
PYGROUPBG

# ---
# 经典 UI：去掉扩展项右侧的已安装数量计数（保留展开箭头）。
# ---
apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/menu/compose/ExtensionsMenuItem.kt" <<'PYEXTCOUNT'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
t = p.read_text(encoding="utf-8")
old = "        count = webExtensionMenuCount,"
new = "        // 经典 UI：不显示已安装扩展数量计数。\n        count = 0,"
if old in t:
    p.write_text(t.replace(old, new, 1), encoding="utf-8")
    print("经典 UI：扩展计数已隐藏")
elif "不显示已安装扩展数量计数" in t:
    print("经典 UI：扩展计数已隐藏，跳过")
else:
    print("::warning::" + "扩展计数适配失败：count 锚点未命中" + "；跳过该补丁"); raise SystemExit(0)
PYEXTCOUNT

# ---
# 经典 UI：菜单顶部不高于搜索栏（展开时留出工具栏高度）。
# ---
apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/menu/MenuFragment.kt" \
         "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/menu/MenuDialogFragment.kt" <<'PYOFFSET'
import sys, pathlib
for path in sys.argv[1:]:
    p = pathlib.Path(path)
    if not p.exists():
        continue
    t = p.read_text(encoding="utf-8")
    if "经典 UI：菜单不高于搜索栏" in t:
        print("经典 UI：%s 已是工具栏下沿，跳过" % p.name)
        continue
    changed = False
    for old, indent in [
        ("                            expandedOffset = 0", "                            "),
        ("            expandedOffset = 0", "            "),
    ]:
        if old in t:
            t = t.replace(
                old,
                indent + "// 经典 UI：菜单不高于搜索栏。\n" +
                indent + "expandedOffset = (72 * resources.displayMetrics.density).toInt()",
                1,
            )
            changed = True
            break
    if not changed:
        print("::warning::" + ("%s：expandedOffset 锚点未命中" % p.name) + "；跳过该补丁"); raise SystemExit(0)
    p.write_text(t, encoding="utf-8")
    print("经典 UI：%s 菜单已不高于搜索栏" % p.name)
PYOFFSET

# ---
# 经典 UI：旧版菜单也隐藏顶部横条。
# ---
apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/menu/MenuDialogFragment.kt" <<'PYNOHANDLE2'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
t = p.read_text(encoding="utf-8")
old = """                                args.accesspoint == MenuAccessPoint.Browser,
                    ),"""
new = """                                args.accesspoint == MenuAccessPoint.Browser,
                        visible = false,
                    ),"""
if "visible = false,\n                    )," in t:
    print("经典 UI：旧版菜单横条已隐藏，跳过")
elif old in t:
    p.write_text(t.replace(old, new, 1), encoding="utf-8")
    print("经典 UI：旧版菜单横条已隐藏")
else:
    print("::warning::" + "旧版菜单横条适配失败：锚点未命中" + "；跳过该补丁"); raise SystemExit(0)
PYNOHANDLE2

# ---
# 经典 UI：去掉「翻译页面 / 反馈网站问题 / 在应用中打开 / 添加到主屏幕 / 打印」。
# ---
apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/menu/configuration/BrowserMenuConfiguration.kt" <<'PYDELITEMS'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
t = p.read_text(encoding="utf-8")
old = """                            More(
                                listOf(
                                    Translate,
                                    SummarizePage,
                                    MoveToNormalTabs,
                                    ReportBrokenSite,
                                    Shortcut,
                                    AddToHomeScreen,
                                    SaveToCollection,
                                    OpenInApp,
                                    SaveAsPdf,
                                    Print,
                                )
                            ),"""
new = """                            More(
                                listOf(
                                    SummarizePage,
                                    MoveToNormalTabs,
                                    Shortcut,
                                    SaveToCollection,
                                    SaveAsPdf,
                                )
                            ),"""
if old in t:
    p.write_text(t.replace(old, new, 1), encoding="utf-8")
    print("经典 UI：已移除 5 个菜单项")
elif "SaveAsPdf,\n                                )\n                            )," in t and "Translate," not in t.split("More(")[1][:300]:
    print("经典 UI：菜单项已移除，跳过")
else:
    print("::warning::" + "菜单项删除失败：More 列表锚点未命中" + "；跳过该补丁"); raise SystemExit(0)
PYDELITEMS

# ---
# 经典 UI：前进/后退/分享/刷新 那一行去掉自身背景，统一用菜单大背景。
# ---
apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/menu/compose/MenuNavigation.kt" <<'PYNAVNOBG'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
t = p.read_text(encoding="utf-8")
if "经典 UI：导航行去背景" in t:
    print("经典 UI：导航行背景已处理，跳过")
    raise SystemExit(0)
old = """                .background(
                    color =
                        if (isExtensionsExpanded || isMoreMenuExpanded) {
                            MaterialTheme.colorScheme.surfaceContainerHigh
                        } else {
                            MaterialTheme.colorScheme.surface
                        }
                )"""
new = """                // 经典 UI：导航行去背景
                .background(color = Color.Transparent)"""
if old not in t:
    print("::warning::" + "导航行背景适配失败：锚点未命中" + "；跳过该补丁"); raise SystemExit(0)
p.write_text(t.replace(old, new, 1), encoding="utf-8")
print("经典 UI：导航行背景已去掉")
PYNAVNOBG

# ---
# 经典 UI：从「更多」子菜单里删除 翻译页面 / 反馈网站问题 / 添加到主屏幕 / 在应用中打开 / 打印。
# （这一版菜单由 MenuDialogFragment + MoreSettingsSubmenu 渲染，改配置不生效。）
# ---
apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/menu/compose/MoreSettingsSubmenu.kt" <<'PYDELMORE'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
t = p.read_text(encoding="utf-8")
if "经典 UI：更多子菜单已精简" in t:
    print("经典 UI：更多子菜单已精简，跳过")
    raise SystemExit(0)
blocks = [
"""        TranslationMenuItem(
            translationInfo = translationInfo,
            isReaderViewActive = isReaderViewActive,
        )
""",
"""        WebCompatReporterMenuItem(
            isWebCompatEnabled = isWebCompatEnabled,
            onWebCompatReporterClick = onWebCompatReporterClick,
        )
""",
"""        AddToHomeScreenMenuItem(
            isAddToHomeScreenSupported = isAddToHomeScreenSupported,
            isInstallable = isInstallable,
            onAddToHomeScreenMenuClick = onAddToHomeScreenMenuClick,
        )
""",
"""        OpenInAppMenuItem(
            hasExternalApp = hasExternalApp,
            externalAppName = externalAppName,
            isOpenInAppMenuHighlighted = isOpenInAppMenuHighlighted,
            onOpenInAppMenuClick = onOpenInAppMenuClick,
        )
""",
"""        PrintMenuItem(
            isAndroidAutomotiveAvailable = isAndroidAutomotiveAvailable,
            onPrintMenuClick = onPrintMenuClick,
        )
""",
]
missing = [b.split("\n")[0].strip() for b in blocks if b not in t]
if missing:
    print("::warning::" + ("更多子菜单适配失败，未匹配：%s" % ", ".join(missing)) + "；跳过该补丁"); raise SystemExit(0)
for b in blocks:
    t = t.replace(b, "", 1)
p.write_text(t, encoding="utf-8")
print("经典 UI：更多子菜单已精简（%d 项）" % len(blocks))
PYDELMORE

# ---
# 经典 UI：菜单顶边再下移，平齐搜索栏底部。
# ---
apply_block "$ROOT" <<'PYOFFSET2'
import sys, pathlib
root = sys.argv[1]
for name in ["MenuFragment.kt", "MenuDialogFragment.kt"]:
    p = pathlib.Path(root + "/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/menu/" + name)
    if not p.exists():
        continue
    t = p.read_text(encoding="utf-8")
    old = "expandedOffset = (72 * resources.displayMetrics.density).toInt()"
    # 经典 UI：菜单顶边 = 系统栏 inset + 工具栏高度。
    # 不能用 status_bar_height 资源：它包含刘海/挖孔区，比真实 inset 大 10~15dp。
    # 主页搜索栏与网页地址栏的底边位置不同，实测取值：主页 56dp、网页 64dp
    # （网页下方有一条遮罩带，菜单顶到 64dp 才与它的下沿齐平），按 accessPoint 分开取。
    accessor = "args.accessPoint" if name == "MenuFragment.kt" else "args.accesspoint"
    new = (
        "expandedOffset = (when (" + accessor + ") {\n"
        "                    MenuAccessPoint.Home -> 56\n"
        "                    else -> 64\n"
        "                } * resources.displayMetrics.density).toInt() +\n"
        "                (androidx.core.view.ViewCompat.getRootWindowInsets(requireView())\n"
        "                    ?.getInsets(androidx.core.view.WindowInsetsCompat.Type.systemBars())?.top ?: 0)"
    )
    if old in t:
        p.write_text(t.replace(old, new, 1), encoding="utf-8")
        print("经典 UI：%s 菜单顶边已贴合工具栏底边" % name)
    else:
        print("经典 UI：%s 偏移未命中，跳过" % name)
PYOFFSET2


# ---
# 经典 UI：恢复「退出 Firefox」菜单项（161 把它绑在一个设置开关上）。
# ---
apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/menu/MenuDialogFragment.kt" <<'PYQUIT'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
t = p.read_text(encoding="utf-8")
old = "                                showQuitMenu = settings.shouldDeleteBrowsingDataOnQuit,"
new = "                                // 经典 UI：始终显示退出入口。\n                                showQuitMenu = true,"
if old in t:
    p.write_text(t.replace(old, new, 1), encoding="utf-8")
    print("经典 UI：退出入口已恢复")
elif "经典 UI：始终显示退出入口" in t:
    print("经典 UI：退出入口已恢复，跳过")
else:
    print("::warning::" + "退出入口适配失败：锚点未命中" + "；跳过该补丁"); raise SystemExit(0)
PYQUIT

# ---
# 经典 UI：忽略用户自定义的菜单布局（曾把「退出」分组隐藏），强制使用默认分组。
# ---
apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/menu/MenuFragment.kt" <<'PYNOCTM'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
t = p.read_text(encoding="utf-8")
old = "                    customizationInfo = requireComponents.menuCustomizationRepository.customizedMenuInfo.value,"
new = "                    // 经典 UI：忽略自定义菜单布局，保证退出等分组始终存在。\n                    customizationInfo = null,"
if old in t:
    p.write_text(t.replace(old, new, 1), encoding="utf-8")
    print("经典 UI：已改为使用默认菜单分组")
elif "经典 UI：忽略自定义菜单布局" in t:
    print("经典 UI：已使用默认菜单分组，跳过")
else:
    print("::warning::" + "菜单分组适配失败：customizationInfo 锚点未命中" + "；跳过该补丁"); raise SystemExit(0)
PYNOCTM

# ---
# 经典 UI：退出分组无条件渲染（不再受 showQuitMenu 开关影响）。
# ---
apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/menu/compose/MainMenu.kt" <<'PYQUITALWAYS'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
t = p.read_text(encoding="utf-8")
old = """        if (showQuitMenu) {
            QuitMenuGroup(onQuitMenuClick = onQuitMenuClick)
        }"""
new = """        // 经典 UI：退出入口始终显示。
        QuitMenuGroup(onQuitMenuClick = onQuitMenuClick)"""
if old in t:
    p.write_text(t.replace(old, new, 1), encoding="utf-8")
    print("经典 UI：退出分组改为无条件渲染")
elif "经典 UI：退出入口始终显示" in t:
    print("经典 UI：退出已无条件渲染，跳过")
else:
    print("::warning::" + "退出分组适配失败：锚点未命中" + "；跳过该补丁"); raise SystemExit(0)
PYQUITALWAYS

# ---
# 经典 UI：再删「另存为 PDF」，缩短「更多」列表让底部退出项可见。
# ---
apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/menu/compose/MoreSettingsSubmenu.kt" <<'PYDELPDF'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
t = p.read_text(encoding="utf-8")
old = "        SaveAsPdfMenuItem(onSaveAsPDFMenuClick = onSaveAsPDFMenuClick)\n"
if old in t:
    p.write_text(t.replace(old, "", 1), encoding="utf-8")
    print("经典 UI：已移除「另存为 PDF」")
elif "// 经典 UI：已移除另存为 PDF" in t:
    print("经典 UI：已移除，跳过")
else:
    print("经典 UI：未找到「另存为 PDF」调用，跳过")
PYDELPDF

# ---
# 经典 UI：标签页菜单只保留「关闭所有标签页」。
# ---
apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/tabstray/ui/fab/TabManagerFloatingToolbar.kt" <<'PYTABMENU'
import re, sys, pathlib
p = pathlib.Path(sys.argv[1])
t = p.read_text(encoding="utf-8")
if "经典 UI：标签页菜单只保留关闭全部" in t:
    print("经典 UI：标签页菜单已精简，跳过")
    raise SystemExit(0)
start = t.find("    return when {\n        selectedPage == Page.NormalTabs && normalTabCount == 0 ->")
if start < 0:
    print("::warning::" + "标签页菜单适配失败：return when 锚点未命中" + "；跳过该补丁"); raise SystemExit(0)
end_marker = "\n}\n\nprivate class TabManagerFloatingToolbarParameterProvider"
end = t.find(end_marker, start)
if end < 0:
    print("::warning::" + "标签页菜单适配失败：结束锚点未命中" + "；跳过该补丁"); raise SystemExit(0)
replacement = "\n    // 经典 UI：标签页菜单只保留关闭全部。\n    return listOf(deleteAllTabsItem)"
t = t[:start] + replacement + t[end:]
p.write_text(t, encoding="utf-8")
print("经典 UI：标签页菜单只保留关闭全部")
PYTABMENU

# ---
# 经典 UI：标签页工具栏去掉搜索图标与底部三点菜单（菜单改到顶部）。
# ---
apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/tabstray/ui/fab/TabManagerFloatingToolbar.kt" <<'PYFABTRIM'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
t = p.read_text(encoding="utf-8")
if "经典 UI：底部工具栏已精简" in t:
    print("经典 UI：底部工具栏已精简，跳过")
    raise SystemExit(0)
search_block = """            if (state.searchIconVisible) {
                IconButton(
                    onClick = onSearchClicked,
                    contentDescription = stringResource(id = R.string.tab_manager_open_tab_search),
                    modifier = Modifier.testTag(TabsTrayTestTag.TAB_SEARCH_ICON),
                    enabled = state.searchIconEnabled,
                ) {
                    Icon(
                        painter = painterResource(iconsR.drawable.mozac_ic_search_24),
                        contentDescription = null,
                    )
                }
            }

"""
menu_block = """            IconButton(
                onClick = {
                    onMenuShown()
                    showBottomAppBarMenu = true
                },
                contentDescription = stringResource(id = R.string.open_tabs_menu),
                modifier = Modifier.testTag(TabsTrayTestTag.THREE_DOT_BUTTON),
            ) {
                Icon(
                    painter = painterResource(iconsR.drawable.mozac_ic_more_vertical_round_24),
                    contentDescription = null,
                )

                DropdownMenu(
                    menuItems = menuItems,
                    expanded = showBottomAppBarMenu,
                    onDismissRequest = { showBottomAppBarMenu = false },
                )
            }
"""
if search_block not in t:
    print("::warning::" + "底部工具栏适配失败：搜索图标锚点未命中" + "；跳过该补丁"); raise SystemExit(0)
if menu_block not in t:
    print("::warning::" + "底部工具栏适配失败：菜单按钮锚点未命中" + "；跳过该补丁"); raise SystemExit(0)
t = t.replace(search_block, "            // 经典 UI：底部工具栏已精简（搜索与菜单移到顶部）。\n", 1)
t = t.replace(menu_block, "", 1)
p.write_text(t, encoding="utf-8")
print("经典 UI：底部工具栏已精简")
PYFABTRIM

# ---
# 经典 UI：顶部加三点菜单（仅「关闭所有标签页」）。
# ---
apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/tabstray/ui/banner/TabsTrayBanner.kt" <<'PYTOPMENU'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
t = p.read_text(encoding="utf-8")
if "经典 UI：顶部三点菜单" in t:
    print("经典 UI：顶部菜单已存在，跳过")
    raise SystemExit(0)

# 1) TabsTrayBanner 增加参数
old_sig = """    onTabAutoCloseBannerShown: () -> Unit,
) {
    val isInMultiSelectMode by"""
new_sig = """    onTabAutoCloseBannerShown: () -> Unit,
    onCloseAllTabsClick: () -> Unit = {},
) {
    val isInMultiSelectMode by"""
if t.count(old_sig) != 1:
    print("::warning::" + ("顶部菜单适配失败：TabsTrayBanner 签名锚点 %d" % t.count(old_sig)) + "；跳过该补丁"); raise SystemExit(0)
t = t.replace(old_sig, new_sig, 1)

# 2) 传给 TabPageBanner
old_call = """                onTabPageIndicatorClicked = onTabPageIndicatorClicked,
                hasTabDataLoaded = state.hasTabDataLoaded,
            )"""
new_call = """                onTabPageIndicatorClicked = onTabPageIndicatorClicked,
                hasTabDataLoaded = state.hasTabDataLoaded,
                onCloseAllTabsClick = onCloseAllTabsClick,
            )"""
if t.count(old_call) != 1:
    print("::warning::" + ("顶部菜单适配失败：TabPageBanner 调用锚点 %d" % t.count(old_call)) + "；跳过该补丁"); raise SystemExit(0)
t = t.replace(old_call, new_call, 1)

# 3) TabPageBanner 增加参数
old_pb = """    hasTabDataLoaded: Boolean,
    onTabPageIndicatorClicked: (Page) -> Unit,
) {
    val selectedTabIndex ="""
new_pb = """    hasTabDataLoaded: Boolean,
    onTabPageIndicatorClicked: (Page) -> Unit,
    onCloseAllTabsClick: () -> Unit = {},
) {
    val selectedTabIndex ="""
if t.count(old_pb) != 1:
    print("::warning::" + ("顶部菜单适配失败：TabPageBanner 签名锚点 %d" % t.count(old_pb)) + "；跳过该补丁"); raise SystemExit(0)
t = t.replace(old_pb, new_pb, 1)

# 4) 传给 TabPageBannerTabs
old_tabs = """                onTabPageIndicatorClicked = onTabPageIndicatorClicked,
                hasTabDataLoaded = hasTabDataLoaded,
            )"""
new_tabs = """                onTabPageIndicatorClicked = onTabPageIndicatorClicked,
                hasTabDataLoaded = hasTabDataLoaded,
                onCloseAllTabsClick = onCloseAllTabsClick,
            )"""
if t.count(old_tabs) != 1:
    print("::warning::" + ("顶部菜单适配失败：TabPageBannerTabs 调用锚点 %d" % t.count(old_tabs)) + "；跳过该补丁"); raise SystemExit(0)
t = t.replace(old_tabs, new_tabs, 1)

# 5) TabPageBannerTabs 增加参数
old_tbt = """    hasTabDataLoaded: Boolean,
    onTabPageIndicatorClicked: (Page) -> Unit,
) {
    val privateTabDescription ="""
new_tbt = """    hasTabDataLoaded: Boolean,
    onTabPageIndicatorClicked: (Page) -> Unit,
    onCloseAllTabsClick: () -> Unit = {},
) {
    val privateTabDescription ="""
if t.count(old_tbt) != 1:
    print("::warning::" + ("顶部菜单适配失败：TabPageBannerTabs 签名锚点 %d" % t.count(old_tbt)) + "；跳过该补丁"); raise SystemExit(0)
t = t.replace(old_tbt, new_tbt, 1)

# 6) 在普通标签计数之后插入三点菜单
old_counter = """        TabCounter(
            tabCount = normalTabCount,
            showTabCount = hasTabDataLoaded,
        )
    }
"""
new_counter = """        TabCounter(
            tabCount = normalTabCount,
            showTabCount = hasTabDataLoaded,
        )
    }

    // 经典 UI：顶部三点菜单（仅保留关闭所有标签页）。
    var showClassicTabsMenu by remember { mutableStateOf(false) }
    BannerTab(
        selected = false,
        testTag = "TABS_TRAY_TOP_MENU",
        contentDescription = stringResource(R.string.open_tabs_menu),
        onClick = { showClassicTabsMenu = true },
    ) {
        Box {
            Icon(
                painter = painterResource(iconsR.drawable.mozac_ic_more_vertical_round_24),
                contentDescription = null,
            )
            DropdownMenu(
                menuItems =
                    listOf(
                        MenuItem.IconItem(
                            text = Text.Resource(R.string.tab_tray_menu_item_close),
                            drawableRes = iconsR.drawable.mozac_ic_delete_24,
                            onClick = onCloseAllTabsClick,
                            level = MenuItem.FixedItem.Level.Critical,
                        )
                    ),
                expanded = showClassicTabsMenu,
                onDismissRequest = { showClassicTabsMenu = false },
            )
        }
    }
"""
if t.count(old_counter) != 1:
    print("::warning::" + ("顶部菜单适配失败：TabCounter 锚点 %d" % t.count(old_counter)) + "；跳过该补丁"); raise SystemExit(0)
t = t.replace(old_counter, new_counter, 1)
p.write_text(t, encoding="utf-8")
print("经典 UI：顶部三点菜单已加入")
PYTOPMENU

# ---
# 经典 UI：把「关闭所有标签页」回调接到顶部菜单。
# ---
apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/tabstray/ui/tabstray/TabsTray.kt" <<'PYWIRE'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
t = p.read_text(encoding="utf-8")
old = """                onTabAutoCloseBannerShown = onTabAutoCloseBannerShown,
            )
        },"""
new = """                onTabAutoCloseBannerShown = onTabAutoCloseBannerShown,
                onCloseAllTabsClick = onDeleteAllTabsClick,
            )
        },"""
if old in t:
    p.write_text(t.replace(old, new, 1), encoding="utf-8")
    print("经典 UI：顶部菜单已接到关闭全部")
elif "onCloseAllTabsClick = onDeleteAllTabsClick" in t:
    print("经典 UI：已接线，跳过")
else:
    print("::warning::" + "顶部菜单接线失败：锚点未命中" + "；跳过该补丁"); raise SystemExit(0)
PYWIRE

# ---
# 经典 UI：扩展行只隐藏描述文字，保留箭头与展开/收起行为。
# ---
apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/menu/compose/ExtensionsMenuItem.kt" <<'PYEXTDESC2'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
t = p.read_text(encoding="utf-8")
old = "            description = pendingExtensionUpdatesDescription ?: extensionsMenuItemDescription,"
new = "            // 经典 UI：不显示扩展名描述文字，但仍保留箭头与展开逻辑。\n            description = pendingExtensionUpdatesDescription,"
if old in t:
    p.write_text(t.replace(old, new, 1), encoding="utf-8")
    print("经典 UI：扩展描述文字已隐藏（箭头保留）")
elif "经典 UI：不显示扩展名描述文字" in t:
    print("经典 UI：已处理，跳过")
else:
    print("::warning::" + "扩展描述适配失败：锚点未命中" + "；跳过该补丁"); raise SystemExit(0)
PYEXTDESC2

# ---
# 经典 UI：删掉标签页界面左下角残留的空卡片。
# ---
apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/tabstray/ui/fab/TabManagerFloatingToolbar.kt" <<'PYNOCARD'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
t = p.read_text(encoding="utf-8")
old = """    Card(
        modifier = Modifier.height(56.dp),
        shape = CircleShape,
        colors =
            CardDefaults.cardColors(
                containerColor = MaterialTheme.colorScheme.surfaceContainerHighest,
                contentColor = MaterialTheme.colorScheme.onSurface,
            ),
        elevation = CardDefaults.elevatedCardElevation(defaultElevation = 6.dp),
    ) {
        Row(
            modifier = Modifier.padding(all = FirefoxTheme.layout.space.static100),
            horizontalArrangement = Arrangement.spacedBy(FirefoxTheme.layout.space.static50),
        ) {
            // 经典 UI：底部工具栏已精简（搜索与菜单移到顶部）。
        }
    }
"""
new = """    // 经典 UI：底部悬浮卡片已移除（搜索与菜单都移到顶部了）。
"""
if old in t:
    p.write_text(t.replace(old, new, 1), encoding="utf-8")
    print("经典 UI：空卡片已删除")
elif "经典 UI：底部悬浮卡片已移除" in t:
    print("经典 UI：已删除，跳过")
else:
    print("::warning::" + "空卡片适配失败：锚点未命中" + "；跳过该补丁"); raise SystemExit(0)
PYNOCARD

# ---
# 经典 UI 主页：去掉 Logo、隐私按钮、故事按钮。
# ---
apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/home/ui/HomepageHeader.kt" <<'PYNOHDR'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
t = p.read_text(encoding="utf-8")
if "经典 UI：不显示 WordmarkLogo" in t:
    print("经典 UI：主页头部已精简，跳过")
    raise SystemExit(0)
old1 = "        if (showButtons) {"
new1 = "        if (false) { // 经典 UI：不显示故事/隐私按钮"
if t.count(old1) == 1:
    t = t.replace(old1, new1, 1)
else:
    print("警告：showButtons 锚点 %d 次，跳过" % t.count(old1))
import re as _re
_flag = "if (!browsingMode.isPrivate) {"
if _flag in t:
    t = t.replace(_flag, "if (false) { // 经典 UI：不显示 WordmarkLogo", 1)
else:
    _pat = _re.compile(r"\n[ \t]*WordmarkAndLogo\([^)]*\)")
    if _pat.search(t):
        t = _pat.sub("\n            // 经典 UI：不显示 WordmarkLogo。", t, count=1)
    else:
        print("警告：Logo 锚点未命中，跳过")
p.write_text(t, encoding="utf-8")
print("经典 UI：主页头部已精简")
PYNOHDR

# ---
# 经典 UI 主页：去掉「快捷方式 / 显示全部」标题行。
# ---
apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/home/ui/Homepage.kt" <<'PYNOSEC'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
t = p.read_text(encoding="utf-8")
if "经典 UI：快捷方式标题行已隐藏" in t:
    print("经典 UI：快捷方式标题已隐藏，跳过")
    raise SystemExit(0)
old = """    if (showHeader) {
        HomeSectionHeader(
            headerText = stringResource(R.string.homepage_shortcuts_title),"""
new = """    if (false) { // 经典 UI：快捷方式标题行已隐藏
        HomeSectionHeader(
            headerText = stringResource(R.string.homepage_shortcuts_title),"""
if t.count(old) != 1:
    print("::warning::" + ("快捷方式标题适配失败：锚点 %d" % t.count(old)) + "；跳过该补丁"); raise SystemExit(0)
p.write_text(t.replace(old, new, 1), encoding="utf-8")
print("经典 UI：快捷方式标题行已隐藏")
PYNOSEC

# ---
# 经典 UI 主页：快捷方式上限改为 12 个。
# ---
apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/home/topsites/TopSitesConfigConstants.kt" <<'PYTSCNT'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
t = p.read_text(encoding="utf-8")
old = "    internal const val TOP_SITES_MAX_COUNT = 16"
new = "    internal const val TOP_SITES_MAX_COUNT = 12"
if old in t:
    p.write_text(t.replace(old, new, 1), encoding="utf-8")
    print("经典 UI：快捷方式上限改为 12")
elif new in t:
    print("经典 UI：快捷方式上限已是 12，跳过")
else:
    print("::warning::" + "快捷方式上限适配失败：锚点未命中" + "；跳过该补丁"); raise SystemExit(0)
PYTSCNT

# ---
# 经典 UI 主页：快捷方式默认展开显示全部，并且不显示「添加快捷方式」占位。
# ---
apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/home/topsites/TopSites.kt" <<'PYTSOPEN'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
t = p.read_text(encoding="utf-8")
if "经典 UI：快捷方式默认展开" in t:
    print("经典 UI：快捷方式展开状态已处理，跳过")
    raise SystemExit(0)
old1 = "    var isExpanded by remember { mutableStateOf(false) }"
new1 = "    // 经典 UI：快捷方式默认展开\n    var isExpanded by remember { mutableStateOf(true) }"
if t.count(old1) != 1:
    print("::warning::" + ("快捷方式适配失败：isExpanded 锚点 %d" % t.count(old1)) + "；跳过该补丁"); raise SystemExit(0)
t = t.replace(old1, new1, 1)
old2 = "                showAddShortcut = isExpanded || topSites.size < collapsedCount,"
new2 = "                showAddShortcut = false, // 经典 UI：不显示添加快捷方式"
if t.count(old2) == 1:
    t = t.replace(old2, new2, 1)
p.write_text(t, encoding="utf-8")
print("经典 UI：快捷方式默认展开")
PYTSOPEN

# ---
# 经典 UI 主页：清空 WordmarkAndLogo 本身（不依赖调用处锚点）。
# ---
apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/home/ui/WordmarkAndLogo.kt" <<'PYLOGO'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
t = p.read_text(encoding="utf-8")
if "经典 UI：不显示 Logo 与 Wordmark" in t:
    print("经典 UI：Logo 已清空，跳过")
    raise SystemExit(0)
old = """    Row(
        modifier = modifier,
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Logo()
        Wordmark(wordmarkTextColor)
    }"""
new = """    // 经典 UI：不显示 Logo 与 Wordmark。
"""
if old not in t:
    print("::warning::" + "Logo 清空失败：函数体锚点未命中" + "；跳过该补丁"); raise SystemExit(0)
p.write_text(t.replace(old, new, 1), encoding="utf-8")
print("经典 UI：Logo 与 Wordmark 已清空")
PYLOGO

# ---
# 经典 UI：地址栏去掉「搜索或输入网址」占位。
# ---
apply_block "$ROOT/mobile/android/fenix/app/src/main/res/values/strings.xml" \
         "$ROOT/mobile/android/fenix/app/src/main/res/values-zh-rCN/strings.xml" <<'PYHINT'
import re, sys, pathlib
for path in sys.argv[1:]:
    p = pathlib.Path(path)
    if not p.exists():
        continue
    t = p.read_text(encoding="utf-8")
    t2 = re.sub(r'<string name="search_hint">[^<]*</string>', '<string name="search_hint"></string>', t, count=1)
    if t2 != t:
        p.write_text(t2, encoding="utf-8")
        print("经典 UI：%s 占位文案已清空" % p.name)
    else:
        print("经典 UI：%s 占位文案已空，跳过" % p.name)
PYHINT

# ---
# 经典 UI：去掉所有文案末尾的省略号（… / ... / XML 实体），强迫症友好。
# 覆盖 fenix 与 android-components 的全部语言 resources。
# ---
apply_block "$ROOT/mobile/android" <<'PYNOELLIPSIS'
import pathlib, re, sys
root = pathlib.Path(sys.argv[1])
TAIL = re.compile(r'(?:\s*(?:…|\.\.\.|&#8230;|&#x2026;))+\s*$')
NODE = re.compile(r'(<(?:string|item)\b[^>]*>)([^<]*)(</(?:string|item)>)')
files = 0
nodes = 0
for p in sorted(root.rglob("src/main/res/values*/strings.xml")):
    t = p.read_text(encoding="utf-8")
    if "…" not in t and "&#8230;" not in t and "&#x2026;" not in t and "..." not in t:
        continue
    hits = [0]
    def fix(m):
        body = m.group(2)
        nb = TAIL.sub("", body)
        if nb != body:
            hits[0] += 1
        return m.group(1) + nb + m.group(3)
    t2 = NODE.sub(fix, t)
    if t2 != t:
        p.write_text(t2, encoding="utf-8")
        files += 1
        nodes += hits[0]
print("经典 UI：文案省略号清理 %d 个文件 / %d 条" % (files, nodes))

# Kotlin 里硬编码的字符串字面量，只删以 … 结尾的，跳过三引号块
LIT = re.compile(r'"((?:[^"\\]|\\.)*)"')
kfiles = 0
knodes = 0
for p in sorted((root / "fenix/app/src/main/java").rglob("*.kt")):
    t = p.read_text(encoding="utf-8")
    if "…" not in t:
        continue
    n = [0]
    def rep(m):
        s = m.group(1)
        ns = re.sub(r"…+$", "", s)
        if ns != s:
            n[0] += 1
        return '"' + ns + '"'
    lines = t.split("\n")
    out = [(LIT.sub(rep, ln) if ("…" in ln and '"""' not in ln) else ln) for ln in lines]
    t2 = "\n".join(out)
    if t2 != t:
        p.write_text(t2, encoding="utf-8")
        kfiles += 1
        knodes += n[0]
print("经典 UI：Kotlin 硬编码省略号清理 %d 个文件 / %d 处" % (kfiles, knodes))
PYNOELLIPSIS

# ---
# 经典 UI：账户项副标题文案（zh-rCN）。官方译文「管理备份和同步的内容」不准确，
# 改成「管理账户和同步项目」。用 key 定位、值随便改都能命中（163 换译文也不失效）。
# ---
apply_block "$ROOT/mobile/android/fenix/app/src/main/res/values-zh-rCN/strings.xml" <<'PYACCTSTR'
import sys, pathlib, re
p = pathlib.Path(sys.argv[1])
if not p.exists():
    print("跳过（文件不存在）：%s" % p.name)
    raise SystemExit(0)
t = p.read_text(encoding="utf-8")
new_text = "管理账户和同步项目"
pat = re.compile(r'(<string name="browser_menu_signed_in_caption">)(.*?)(</string>)')
m = pat.search(t)
if not m:
    print("::warning::账户副标题文案：browser_menu_signed_in_caption 锚点未命中，跳过")
    raise SystemExit(0)
if m.group(2) == new_text:
    print("经典 UI：账户副标题已是「%s」，跳过" % new_text)
    raise SystemExit(0)
t = t[: m.start()] + m.group(1) + new_text + m.group(3) + t[m.end():]
p.write_text(t, encoding="utf-8")
print("经典 UI：账户副标题已改为「%s」（原：%s）" % (new_text, m.group(2)))
PYACCTSTR

# ---
# 经典 UI：快捷方式去掉钉子图标。
# ---
apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/home/topsites/TopSites.kt" <<'PYNOPIN'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
t = p.read_text(encoding="utf-8")
old = "                if (topSite is TopSite.Pinned || topSite is TopSite.DefaultPinned) {"
new = "                if (false) { // 经典 UI：不显示钉子"
if old in t:
    p.write_text(t.replace(old, new, 1), encoding="utf-8")
    print("经典 UI：快捷方式钉子已隐藏")
elif new in t:
    print("经典 UI：钉子已隐藏，跳过")
else:
    print("::warning::" + "钉子适配失败：锚点未命中" + "；跳过该补丁"); raise SystemExit(0)
PYNOPIN

# ---
# 经典 UI：工具栏不显示阅读模式图标。
# ---
apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/toolbar/BrowserToolbarMiddleware.kt" <<'PYNOREADER'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
t = p.read_text(encoding="utf-8")
old = """                ToolbarActionConfig(ToolbarAction.ReaderMode) {
                    browserScreenStore.state.readerModeStatus.isAvailable
                },"""
new = """                ToolbarActionConfig(ToolbarAction.ReaderMode) {
                    // 经典 UI：不显示阅读模式图标
                    false
                },"""
if old in t:
    p.write_text(t.replace(old, new, 1), encoding="utf-8")
    print("经典 UI：阅读图标已隐藏")
elif "经典 UI：不显示阅读模式图标" in t:
    print("经典 UI：阅读图标已隐藏，跳过")
else:
    print("::warning::" + "阅读图标适配失败：锚点未命中" + "；跳过该补丁"); raise SystemExit(0)
PYNOREADER

# ---
# 经典 UI：安全图标不显示蓝点高亮。
# ---
apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/toolbar/BrowserToolbarMiddleware.kt" <<'PYNODOT'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
t = p.read_text(encoding="utf-8")
old = """                val highlight =
                    (browserStore.state.selectedTab?.content?.permissionHighlights?.permissionsChanged == true) ||
                        (browserStore.state.selectedTab?.trackingProtection?.ignoredOnTrackingProtection == true)"""
new = """                // 经典 UI：安全图标不显示蓝点高亮
                val highlight = false"""
if old in t:
    p.write_text(t.replace(old, new, 1), encoding="utf-8")
    print("经典 UI：安全图标蓝点已关闭")
elif "经典 UI：安全图标不显示蓝点高亮" in t:
    print("经典 UI：蓝点已关闭，跳过")
else:
    print("::warning::" + "蓝点适配失败：锚点未命中" + "；跳过该补丁"); raise SystemExit(0)
PYNODOT

# ---
# 经典 UI 主页：整个 HomepageHeader 不渲染（彻底去掉 logo/wordmark/顶部按钮行）。
# ---
apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/home/ui/Homepage.kt" <<'PYNOHDRCALL'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
t = p.read_text(encoding="utf-8")
old = """            HomepageHeader(
                browsingMode = state.browsingMode,"""
new = """            if (false) HomepageHeader( // 经典 UI：不渲染主页头部
                browsingMode = state.browsingMode,"""
if old in t:
    p.write_text(t.replace(old, new, 1), encoding="utf-8")
    print("经典 UI：主页头部调用已关闭")
elif "经典 UI：不渲染主页头部" in t:
    print("经典 UI：主页头部已关闭，跳过")
else:
    print("::warning::" + "主页头部调用适配失败：锚点未命中" + "；跳过该补丁"); raise SystemExit(0)
PYNOHDRCALL

# ---
# 经典 UI：应用图标换成紫色渐变（12 个变体 + 默认图标统一）。
# 颜色取自 mod/icon 里官方紫色图标的 gradient 资源。
# ---
apply_block "$ROOT/mobile/android/fenix/app/src/main/res/drawable" <<'PYPURPLE'
import re, sys, pathlib
d = pathlib.Path(sys.argv[1])
gradient = """<gradient
                android:startX="77.379"
                android:startY="40.059"
                android:endX="32.331"
                android:endY="68.436"
                android:type="linear">
                <item android:offset="0" android:color="#FF3FE1B0"/>
                <item android:offset="0.406" android:color="#FF00B3F4"/>
                <item android:offset="0.42" android:color="#FF03B0F4"/>
                <item android:offset="0.818" android:color="#FF5561E9"/>
                <item android:offset="1" android:color="#FF7542E5"/>
            </gradient>"""
files = sorted(d.glob("ic_launcher_foreground*.xml"))
changed = 0
for p in files:
    t = p.read_text(encoding="utf-8")
    if 'android:color="#FF3FE1B0"' in t:
        continue
    orig = t
    if "<gradient" in t:
        t = re.sub(r"<gradient[\s\S]*?</gradient>", gradient, t)
    else:
        t = re.sub(r'android:fillColor="[^"]*"', 'android:fillColor="#FF7542E5"', t)
    if t != orig:
        p.write_text(t, encoding="utf-8")
        changed += 1
print("经典 UI：%d 个图标已改为紫色渐变（共 %d 个候选）" % (changed, len(files)))
PYPURPLE

# ---
# 经典 UI：Nightly 紫色狐狸 + 透明背景（release/res overlay 方案，已实机验证）
# 关键：release variant 的 res 优先级高于 main，raster webp 又优先于 anydpi adaptive icon，
# 所以必须写入 release overlay 并删除其中的紫底 raster。
# ---
NIGHTLY_RES="$ROOT/mobile/android/fenix/app/src/nightly/res"
RELEASE_RES="$ROOT/mobile/android/fenix/app/src/release/res"
MAIN_RES="$ROOT/mobile/android/fenix/app/src/main/res"

if [[ ! -f "$NIGHTLY_RES/drawable/ic_launcher_foreground.xml" || \
      ! -f "$MAIN_RES/mipmap-anydpi/ic_launcher.xml" || \
      ! -f "$MAIN_RES/mipmap-anydpi/ic_launcher_round.xml" ]]; then
  echo "::warning::上游图标资源结构变化，跳过 Nightly 紫色图标补丁（不影响构建）"
else

# 1) Nightly 紫色狐狸 vector 前景
install -D -m 0644 "$NIGHTLY_RES/drawable/ic_launcher_foreground.xml" \
  "$RELEASE_RES/drawable/ic_launcher_foreground.xml"
if [[ -f "$NIGHTLY_RES/drawable/ic_launcher_monochrome.xml" ]]; then
  install -D -m 0644 "$NIGHTLY_RES/drawable/ic_launcher_monochrome.xml" \
    "$RELEASE_RES/drawable/ic_launcher_monochrome.xml"
  echo "经典 UI：已覆盖 Nightly monochrome 图标"
fi

# 2) 删除 release overlay 里带紫圆底的 raster
while IFS= read -r -d '' ICON_FILE; do
  echo "经典 UI：移除紫底 raster $ICON_FILE"
  rm -f "$ICON_FILE"
done < <(find "$RELEASE_RES" -type f \( -path '*/mipmap-*/ic_launcher.webp' -o -path '*/mipmap-*/ic_launcher_round.webp' -o -path '*/mipmap-*/ic_launcher.png' -o -path '*/mipmap-*/ic_launcher_round.png' \) -print0)

# 3) 背景色：默认 #00000000 全透明
apply_block "$RELEASE_RES/values/colors.xml" <<'PYICONBG'
from pathlib import Path
import os, re, sys
p = Path(sys.argv[1])
p.parent.mkdir(parents=True, exist_ok=True)
t = p.read_text(encoding="utf-8") if p.exists() else '<?xml version="1.0" encoding="utf-8"?>\n<resources>\n</resources>\n'
bg = os.environ.get("ICON_BACKGROUND", "#00000000").strip()
if re.fullmatch(r"#[0-9A-Fa-f]{6}", bg):
    bg = "#FF" + bg[1:]
if not re.fullmatch(r"#[0-9A-Fa-f]{8}", bg):
    print("::warning::" + "ICON_BACKGROUND 必须是 #RRGGBB 或 #AARRGGBB" + "；跳过该补丁"); raise SystemExit(0)
entry = f'<color name="ic_launcher_background">{bg}</color>'
if re.search(r'<color\s+name="ic_launcher_background">.*?</color>', t, re.DOTALL):
    t = re.sub(r'<color\s+name="ic_launcher_background">.*?</color>', entry, t, count=1, flags=re.DOTALL)
else:
    t = t.replace("</resources>", f"    {entry}\n</resources>")
p.write_text(t, encoding="utf-8")
print(f"经典 UI：launcher 背景 = {bg}")
PYICONBG

# 4) 校验
  grep -q 'android:drawable="@drawable/ic_launcher_foreground"' "$MAIN_RES/mipmap-anydpi/ic_launcher.xml" || echo "::warning::adaptive icon 未引用 foreground"
  grep -q 'android:drawable="@color/ic_launcher_background"' "$MAIN_RES/mipmap-anydpi/ic_launcher.xml" || echo "::warning::adaptive icon 未引用 background"
  [[ -f "$RELEASE_RES/drawable/ic_launcher_foreground.xml" ]] || echo "::warning::foreground 未写入 release overlay"
  echo "经典 UI：Nightly 紫色狐狸 + 透明背景已应用（release overlay，桌面与最近任务同源）"
fi

# ---
# 经典 UI：菜单项内容整体右移（左侧内边距 16dp -> 24dp），配合收窄后的背景。
# ---
apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/menu/compose/MenuItem.kt" <<'PYMENUPAD'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
t = p.read_text(encoding="utf-8")
old = ".padding(horizontal = 16.dp, vertical = 8.dp),"
new = ".padding(start = 24.dp, end = 16.dp, top = 8.dp, bottom = 8.dp),"
if new in t:
    print("经典 UI：菜单项内边距已右移，跳过")
    raise SystemExit(0)
n = t.count(old)
if n < 2:
    print("::warning::" + ("菜单项内边距适配失败：锚点匹配 %d 次" % n) + "；跳过该补丁"); raise SystemExit(0)
t = t.replace(old, new)
p.write_text(t, encoding="utf-8")
print("经典 UI：菜单项内容右移（%d 处）" % n)
PYMENUPAD

# ---
# 经典 UI：移除"保存到收藏集"菜单项（showSaveToCollection 恒 false）
# ---
apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/menu/MenuDialogFragment.kt" <<'PYNOSAVE'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
t = p.read_text(encoding="utf-8")
old = "showSaveToCollection = settings.collections,"
new = "showSaveToCollection = false,"
if new in t:
    print("经典 UI：保存到收藏集已移除，跳过")
    raise SystemExit(0)
if old not in t:
    print("::warning::" + "保存到收藏集适配失败：锚点未命中" + "；跳过该补丁"); raise SystemExit(0)
p.write_text(t.replace(old, new, 1), encoding="utf-8")
print("经典 UI：已移除保存到收藏集菜单项")
PYNOSAVE

# ---
# 经典 UI：菜单项背景改为直角矩形（去掉 MaterialTheme.shapes.extraSmall 圆角）
# ---
apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/menu/compose/MenuItem.kt" <<'PYSHARP'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
t = p.read_text(encoding="utf-8")
old = ".clip(shape = MaterialTheme.shapes.extraSmall)"
new = ".clip(shape = RectangleShape)"
if new in t:
    print("经典 UI：菜单项已是直角，跳过")
    raise SystemExit(0)
n = t.count(old)
if n < 2:
    print("::warning::" + ("菜单项圆角适配失败：锚点匹配 %d 次" % n) + "；跳过该补丁"); raise SystemExit(0)
t = t.replace(old, new)
if "import androidx.compose.ui.graphics.RectangleShape" not in t:
    anchor = "import androidx.compose.ui.graphics.Color\n"
    if anchor not in t:
        print("::warning::" + "RectangleShape import 锚点缺失" + "；跳过该补丁"); raise SystemExit(0)
    t = t.replace(anchor, anchor + "import androidx.compose.ui.graphics.RectangleShape\n", 1)
p.write_text(t, encoding="utf-8")
print("经典 UI：菜单项背景已改直角（%d 处）" % n)
PYSHARP

# ---
# 经典 UI：菜单整体顶部圆角改为直角（extraLarge 圆角 -> 0dp），呈长方形
# ---
apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/menu/MenuDialogFragment.kt" <<'PYSHAPE'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
t = p.read_text(encoding="utf-8")
old = """                cornerShape =
                    MaterialTheme.shapes.extraLarge.copy(
                        bottomStart = CornerSize(0.dp),
                        bottomEnd = CornerSize(0.dp),
                    ),"""
new = """                cornerShape =
                    MaterialTheme.shapes.extraLarge.copy(
                        topStart = CornerSize(0.dp),
                        topEnd = CornerSize(0.dp),
                        bottomStart = CornerSize(0.dp),
                        bottomEnd = CornerSize(0.dp),
                    ),"""
if "topStart = CornerSize(0.dp)," in t:
    print("经典 UI：菜单已是直角，跳过")
    raise SystemExit(0)
if old not in t:
    print("::warning::" + "菜单圆角适配失败：锚点未命中" + "；跳过该补丁"); raise SystemExit(0)
p.write_text(t.replace(old, new, 1), encoding="utf-8")
print("经典 UI：菜单整体圆角已改直角")
PYSHAPE

# ---
# 经典 UI：顶部导航按钮行去掉附加间距，把四个按钮的空间还给内容
# ---
apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/menu/compose/MenuNavigation.kt" <<'PYNAVGAP'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
t = p.read_text(encoding="utf-8")
changed = False
old_pad = ".padding(horizontal = 4.dp, vertical = 12.dp)"
new_pad = ".padding(horizontal = 0.dp, vertical = 12.dp)"
if old_pad in t:
    t = t.replace(old_pad, new_pad, 1); changed = True
old_sp = """        horizontalArrangement = Arrangement.spacedBy(4.dp),
        verticalAlignment = Alignment.Top,"""
new_sp = """        horizontalArrangement = Arrangement.spacedBy(0.dp),
        verticalAlignment = Alignment.Top,"""
if old_sp in t:
    t = t.replace(old_sp, new_sp, 1); changed = True
if not changed:
    print("经典 UI：导航行间距已收紧，跳过")
    raise SystemExit(0)
p.write_text(t, encoding="utf-8")
print("经典 UI：导航行水平内边距/间距已归零")
PYNAVGAP

# ---
# 经典 UI：顶部导航按钮固定 64dp、间距 6dp，靠左紧凑，不再均分铺满贴右
# ---
apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/menu/compose/MenuNavigation.kt" <<'PYNAVFIT'
import re, sys, pathlib
p = pathlib.Path(sys.argv[1])
t = p.read_text(encoding="utf-8")
if "Modifier.width(64.dp)" in t:
    print("经典 UI：导航按钮已是紧凑固定宽，跳过")
    raise SystemExit(0)
t2, n = re.subn(r"modifier = Modifier\.weight\(1f\),", "modifier = Modifier.width(64.dp),", t)
if n < 4:
    print("::warning::" + ("导航按钮固定宽适配失败：权重锚点匹配 %d 次" % n) + "；跳过该补丁"); raise SystemExit(0)
if "import androidx.compose.foundation.layout.width" not in t2:
    anchor = "import androidx.compose.foundation.layout.Arrangement\n"
    if anchor not in t2:
        print("::warning::" + "width import 锚点缺失" + "；跳过该补丁"); raise SystemExit(0)
    t2 = t2.replace(anchor, anchor + "import androidx.compose.foundation.layout.width\n", 1)
p.write_text(t2, encoding="utf-8")
print("经典 UI：导航按钮改为固定 64dp（%d 处）" % n)
PYNAVFIT

# ---
# 经典 UI：ETP 面板未拦截跟踪器时，整个状态胶囊（盾牌图标+文字）都不渲染
# ---
apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/trackingprotection/TrackersBlockedCard.kt" <<'PYETPPILL'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
t = p.read_text(encoding="utf-8")
old = """            ProtectionStatusPill(
                trackersBlockedCount = trackersBlockedCount,
                onClick = if (longfoxEnabled) onLongfoxEntryPointClicked else onPrivacyReportTapped,
                longfoxEnabled = longfoxEnabled,
            )"""
new = """            if (trackersBlockedCount > 0 || longfoxEnabled) {
                ProtectionStatusPill(
                    trackersBlockedCount = trackersBlockedCount,
                    onClick = if (longfoxEnabled) onLongfoxEntryPointClicked else onPrivacyReportTapped,
                    longfoxEnabled = longfoxEnabled,
                )
            }"""
if "if (trackersBlockedCount > 0 || longfoxEnabled) {" in t:
    print("经典 UI：状态胶囊已是条件渲染，跳过")
    raise SystemExit(0)
if old not in t:
    print("::warning::" + "状态胶囊适配失败：锚点未命中" + "；跳过该补丁"); raise SystemExit(0)
p.write_text(t.replace(old, new, 1), encoding="utf-8")
print("经典 UI：ETP 状态胶囊改为按计数条件渲染（图标随文字一起隐藏）")
PYETPPILL

# ---
# 经典 UI：去除标签页概览底部的"您已受保护"卡片（不挂载 TrackersBlockedFeature）
# ---
apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/tabstray/ui/TabManagementFragment.kt" <<'PYETPTRAY'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
t = p.read_text(encoding="utf-8")
old = """        if (requireComponents.settings.showPrivacyReportInTabManager) {
            trackersBlockedFeature.set("""
new = """        if (false) { // classic UI: hide the tabs-tray protection card
            trackersBlockedFeature.set("""
if "classic UI: hide the tabs-tray protection card" in t:
    print("经典 UI：标签概览隐私卡片已移除，跳过")
    raise SystemExit(0)
if old not in t:
    print("::warning::" + "标签概览隐私卡片适配失败：锚点未命中" + "；跳过该补丁"); raise SystemExit(0)
p.write_text(t.replace(old, new, 1), encoding="utf-8")
print("经典 UI：标签页概览底部隐私卡片已移除")
PYETPTRAY

# ---
# 经典 UI：硬编码壁纸源。
# 官方由 Taskcluster secure 文件注入 .wallpaper_url；开源构建缺该文件，
# 且 mach gradle 的 rootDir 不确定，改用直接改写 app/build.gradle。
# ---
apply_block "$ROOT/mobile/android/fenix/app/build.gradle" <<'PYWALL'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
t = p.read_text(encoding="utf-8")
old = """    try {
        def token = new File("${rootDir}/.wallpaper_url").text.trim()
        buildConfigField 'String', 'WALLPAPER_URL', '"' + token + '"'
    } catch (FileNotFoundException ignored) {
        buildConfigField 'String', 'WALLPAPER_URL', '""'
    }"""
new = """    // classic UI: hardcoded wallpaper source (upstream injects via .wallpaper_url)
    buildConfigField 'String', 'WALLPAPER_URL', '"https://assets.mozilla.net/mobile-wallpapers/android"'"""
if "hardcoded wallpaper source" in t:
    print("经典 UI：壁纸源已硬编码，跳过")
    raise SystemExit(0)
if old not in t:
    print("::warning::" + "壁纸源适配失败：build.gradle 锚点未命中" + "；跳过该补丁"); raise SystemExit(0)
p.write_text(t.replace(old, new, 1), encoding="utf-8")
print("经典 UI：WALLPAPER_URL 已硬编码为 https://assets.mozilla.net/mobile-wallpapers/android")
PYWALL

# ---
# 经典 UI 主页：快捷方式整体下移，避开壁纸顶部亮区在毛玻璃圆底上的反光
# ---
apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/home/ui/Homepage.kt" <<'PYTSDOWN'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
t = p.read_text(encoding="utf-8")
if "快捷方式整体下移" in t:
    print("经典 UI：快捷方式已下移，跳过")
    raise SystemExit(0)
old = """        Spacer(Modifier.height(16.dp))
    }

    TopSites("""
new = """        Spacer(Modifier.height(16.dp))
    } else {
        // 经典 UI：快捷方式整体下移，避开壁纸顶部亮区反光
        Spacer(Modifier.height(16.dp))
    }

    TopSites("""
if t.count(old) != 1:
    print("::warning::" + ("快捷方式下移适配失败：锚点 %d 处" % t.count(old)) + "；跳过该补丁"); raise SystemExit(0)
p.write_text(t.replace(old, new, 1), encoding="utf-8")
print("经典 UI：快捷方式整体下移 16dp")
PYTSDOWN

# ---
# 经典 UI：标签页管理顶栏去掉「私密标签页」入口，其余页面按钮等分。
# 161 的顶栏是 Material3 PrimaryTabRow，子项自动均分宽度；去掉私密 Tab 后
# 只剩「普通标签 / 标签组 / 同步标签」三个，自然三等分。
# 同时把选中位置索引整体前移一位，保证下划线指示器仍对齐。
# ---
apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/tabstray/ui/banner/TabsTrayBanner.kt" <<'PYTABSTRAY'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
t = p.read_text(encoding="utf-8")

if "// 经典 UI：不显示私密标签页入口" in t:
    print("经典 UI：私密标签页入口已移除，跳过")
    raise SystemExit(0)

start = """    BannerTab(
        selected = selectedPage == Page.PrivateTabs,"""
if t.count(start) != 1:
    print("::warning::" + "标签页顶栏：私密入口锚点匹配 %d 次" % t.count(start) + "；跳过该补丁")
    raise SystemExit(0)
t = t.replace(
    start,
    """    // 经典 UI：不显示私密标签页入口
    if (false) {
    BannerTab(
        selected = selectedPage == Page.PrivateTabs,""",
    1,
)

end = """    BannerTab(
        selected = selectedPage == Page.NormalTabs,"""
if t.count(end) != 1:
    print("::warning::" + "标签页顶栏：普通标签页锚点匹配 %d 次" % t.count(end) + "；跳过该补丁")
    raise SystemExit(0)
t = t.replace(end, "    }\n\n" + end, 1)

old_index = """        Page.pageToPosition(
            page = selectedPage,
            shouldShowTabGroupsPage = shouldShowTabGroupsPage,
        )"""
new_index = """        (
            Page.pageToPosition(
                page = selectedPage,
                shouldShowTabGroupsPage = shouldShowTabGroupsPage,
            ) - 1
        ).coerceAtLeast(0)"""
index_count = t.count(old_index)
if index_count == 0:
    print("::warning::标签页顶栏：选中索引锚点未命中；跳过索引调整")
else:
    t = t.replace(old_index, new_index)

p.write_text(t, encoding="utf-8")
print("经典 UI：标签页顶栏已移除私密入口（索引调整 %d 处）" % index_count)
PYTABSTRAY

# ---
# 经典 UI：扩展行右侧下拉箭头右内缩（视觉上与「未启用」的「用」字对齐）。
# ---
apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/menu/compose/ExtensionsMenuItem.kt" <<'PYCHEVPAD'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
if not p.exists():
    print("跳过（文件不存在）：%s" % p.name)
    raise SystemExit(0)
t = p.read_text(encoding="utf-8")
if "经典 UI：下拉箭头右内缩" in t:
    print("经典 UI：下拉箭头右内缩已存在，跳过")
    raise SystemExit(0)
old = "                    end = 2.dp,"
new = "                    end = 16.dp,  // 经典 UI：下拉箭头右内缩"
if t.count(old) != 1:
    print("::warning::" + ("下拉箭头 padding 锚点匹配 %d 次" % t.count(old)) + "；跳过该补丁"); raise SystemExit(0)
p.write_text(t.replace(old, new, 1), encoding="utf-8")
print("经典 UI：下拉箭头右内缩 16dp")
PYCHEVPAD

# ---
# 经典 UI：下载完成不再点亮工具栏菜单按钮的蓝点。
# ---
apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/appstate/AppStoreReducer.kt" <<'PYDLDOT'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
if not p.exists():
    print("跳过（文件不存在）：%s" % p.name)
    raise SystemExit(0)
t = p.read_text(encoding="utf-8")
if "经典 UI：下载完成不点亮蓝点" in t:
    print("经典 UI：下载蓝点补丁已存在，跳过")
    raise SystemExit(0)
old = ("                    supportedMenuNotifications =\n"
       "                        state.supportedMenuNotifications + SupportedMenuNotifications.Downloads,")
new = ("                    // 经典 UI：下载完成不点亮蓝点。\n"
       "                    supportedMenuNotifications = state.supportedMenuNotifications,")
if t.count(old) != 1:
    print("::warning::" + ("下载通知锚点匹配 %d 次" % t.count(old)) + "；跳过该补丁"); raise SystemExit(0)
p.write_text(t.replace(old, new, 1), encoding="utf-8")
print("经典 UI：下载完成不再点亮蓝点")
PYDLDOT
# ---
# 经典 UI：主页快捷方式支持长按拖动排序（顺序表持久化，不改数据层/不介入 store）。
# ---
mkdir -p "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/home/topsites"
cat > "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/home/topsites/ShortcutsOrderStorage.kt" <<'KOTLIN_SHORTCUT_ORDER'
package org.mozilla.fenix.home.topsites

import android.content.Context
import mozilla.components.feature.top.sites.TopSite

/**
 * 经典 UI：快捷方式自定义顺序。
 *
 * 以 url 为键保存一份顺序表；渲染时已知项按表排，新增项（含算法推荐）追加到末尾；
 * 表为空或读取失败时原样返回，行为与原生一致。
 */
object ShortcutsOrderStorage {
    private const val PREFERENCES = "classic_shortcuts_order"
    private const val KEY_ORDER = "order"

    fun sorted(context: Context, sites: List<TopSite>): List<TopSite> {
        val order = read(context)
        if (order.isEmpty() || sites.isEmpty()) return sites
        val byUrl = sites.associateBy { it.url }
        val result = ArrayList<TopSite>(sites.size)
        order.forEach { url ->
            val site = byUrl[url]
            if (site != null && !result.contains(site)) result.add(site)
        }
        sites.forEach { site -> if (!result.contains(site)) result.add(site) }
        return result
    }

    fun save(context: Context, sites: List<TopSite>) {
        runCatching {
            context.getSharedPreferences(PREFERENCES, Context.MODE_PRIVATE)
                .edit()
                .putString(KEY_ORDER, sites.joinToString("\n") { it.url })
                .apply()
        }
    }

    private fun read(context: Context): List<String> =
        runCatching {
            context.getSharedPreferences(PREFERENCES, Context.MODE_PRIVATE)
                .getString(KEY_ORDER, null)
                ?.split("\n")
                ?.filter { it.isNotBlank() }
        }.getOrNull() ?: emptyList()
}
KOTLIN_SHORTCUT_ORDER

cat > "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/home/topsites/ui/ShortcutDragState.kt" <<'KOTLIN_DRAG_STATE'
package org.mozilla.fenix.home.topsites.ui

import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import kotlin.math.roundToInt

/** 经典 UI：快捷方式拖动排序状态（被拖项、累计位移、各格在根坐标里的位置）。 */
@Stable
class ShortcutDragState(private val columns: Int) {
    var draggingIndex by mutableStateOf<Int?>(null)
        private set

    var offset by mutableStateOf(Offset.Zero)
        private set

    /** 手指在根坐标里的位置；落点直接用“手指压在哪一格”判定。 */
    var finger by mutableStateOf<Offset?>(null)
        private set

    private val bounds = mutableMapOf<Int, Rect>()

    fun register(index: Int, rect: Rect) {
        bounds[index] = rect
    }

    fun start(index: Int) {
        draggingIndex = index
        offset = Offset.Zero
        finger = null
    }

    fun drag(delta: Offset) {
        offset += delta
    }

    fun moveFinger(point: Offset) {
        finger = point
    }

    fun reset() {
        draggingIndex = null
        offset = Offset.Zero
        finger = null
    }

    fun targetIndex(): Int? {
        val from = draggingIndex ?: return null
        val fromRect = bounds[from] ?: return null
        if (fromRect.width <= 0f || fromRect.height <= 0f) return from
        // 纯位移换算：位移除以格子尺寸得到行列偏移，不依赖任何坐标，杜绝滚动/平移干扰。
        val colShift = (offset.x / fromRect.width).roundToInt()
        val rowShift = (offset.y / fromRect.height).roundToInt()
        if (colShift == 0 && rowShift == 0) return from
        val maxIndex = (bounds.size - 1).coerceAtLeast(0)
        return (from + rowShift * columns + colShift).coerceIn(0, maxIndex)
    }
}
KOTLIN_DRAG_STATE

apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/home/topsites/ui/Shortcuts.kt" <<'PYSHORTCUTDRAG'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
t = p.read_text(encoding="utf-8")
if "经典 UI：快捷方式拖动排序" in t:
    print("经典 UI：快捷方式拖动排序已存在，跳过")
    raise SystemExit(0)

old_imp = "import androidx.compose.runtime.Composable\n"
new_imp = (
    "import androidx.compose.runtime.Composable\n"
    "import androidx.compose.runtime.getValue\n"
    "import androidx.compose.runtime.mutableStateOf\n"
    "import androidx.compose.runtime.setValue\n"
    "import androidx.compose.foundation.gestures.awaitFirstDown\n"
    "import kotlinx.coroutines.withTimeout\n"
    "import androidx.compose.ui.input.pointer.PointerEventTimeoutCancellationException\n"
    "import androidx.compose.ui.input.pointer.PointerEventPass\n"
    "import androidx.compose.ui.input.pointer.positionChange\n"
    "import androidx.compose.foundation.layout.Box\n"
    "import androidx.compose.ui.graphics.graphicsLayer\n"
    "import androidx.compose.ui.input.pointer.pointerInput\n"
    "import androidx.compose.ui.geometry.Offset\n"
    "import androidx.compose.ui.layout.LayoutCoordinates\n"
    "import androidx.compose.ui.layout.boundsInRoot\n"
    "import androidx.compose.ui.layout.onGloballyPositioned\n"
    "import androidx.compose.ui.platform.LocalContext\n"
    "import androidx.compose.ui.zIndex\n"
    "import org.mozilla.fenix.home.topsites.ShortcutsOrderStorage\n"
)
if t.count(old_imp) != 1:
    print("::warning::" + "拖动排序：Composable import 锚点异常；跳过补丁"); raise SystemExit(0)
t = t.replace(old_imp, new_imp, 1)

old_grid = ") {\n    LazyVerticalGrid(\n        columns = GridCells.Fixed(layout.columns),"
new_grid = (
    ") {\n"
    "    // 经典 UI：快捷方式拖动排序。\n"
    "    val context = LocalContext.current\n"
    "    var orderedSites by remember(topSites) {\n"
    "        mutableStateOf(ShortcutsOrderStorage.sorted(context, topSites))\n"
    "    }\n"
    "    val dragState = remember(layout.columns) { ShortcutDragState(layout.columns) }\n"
    "    val finishReorder = {\n"
    "        val from = dragState.draggingIndex\n"
    "        val to = dragState.targetIndex()\n"
    "        if (from != null && to != null && from != to) {\n"
    "            val updated = orderedSites.toMutableList()\n"
    "            // 经典 UI：点对点交换——只和被放下的那一格互换，其余格子不动。\n"
    "            val moved = updated[from]\n"
    "            updated[from] = updated[to]\n"
    "            updated[to] = moved\n"
    "            orderedSites = updated\n"
    "            ShortcutsOrderStorage.save(context, updated)\n"
    "        }\n"
    "        dragState.reset()\n"
    "    }\n"
    "\n"
    "    LazyVerticalGrid(\n"
    "        columns = GridCells.Fixed(layout.columns),"
)
if t.count(old_grid) != 1:
    print("::warning::" + "拖动排序：网格入口锚点异常；跳过补丁"); raise SystemExit(0)
t = t.replace(old_grid, new_grid, 1)

old_items = (
    "        itemsIndexed(topSites) { index, topSite ->\n"
    "            TopSiteItem(\n"
    "                topSite = topSite,\n"
    "                menuItems = menuItems(topSite),\n"
    "                position = index,\n"
    "                topSiteColors = topSiteColors,\n"
    "                onTopSiteClick = onTopSiteClick,\n"
    "                onTopSiteLongClick = onTopSiteLongClick,\n"
    "                onTopSiteImpression = onTopSiteImpression,\n"
    "                onTopSitesItemBound = onTopSitesItemBound,\n"
    "                itemLayout = layout.itemLayout,\n"
    "            )\n"
    "        }"
)
new_items = (
    "        itemsIndexed(orderedSites) { index, topSite ->\n"
    "            ReorderableShortcutCell(\n"
    "                index = index,\n"
    "                state = dragState,\n"
    "                onDragEnd = finishReorder,\n"
    "            ) {\n"
    "                TopSiteItem(\n"
    "                    topSite = topSite,\n"
    "                    menuItems = menuItems(topSite),\n"
    "                    position = index,\n"
    "                    topSiteColors = topSiteColors,\n"
    "                    onTopSiteClick = onTopSiteClick,\n"
    "                    onTopSiteLongClick = onTopSiteLongClick,\n"
    "                    onTopSiteImpression = onTopSiteImpression,\n"
    "                    onTopSitesItemBound = onTopSitesItemBound,\n"
    "                    itemLayout = layout.itemLayout,\n"
    "                    dismissMenu = dragState.draggingIndex == index,\n"
    "                )\n"
    "            }\n"
    "        }"
)
if t.count(old_items) != 1:
    print("::warning::" + ("拖动排序：itemsIndexed 锚点匹配 %d 次；跳过补丁" % t.count(old_items))); raise SystemExit(0)
t = t.replace(old_items, new_items, 1)

t = t + (
    "\n\n"
    "/** 经典 UI：把快捷方式格子包成「长按可拖动排序」的单元。 */\n"
    "@Composable\n"
    "private fun ReorderableShortcutCell(\n"
    "    index: Int,\n"
    "    state: ShortcutDragState,\n"
    "    onDragEnd: () -> Unit,\n"
    "    content: @Composable () -> Unit,\n"
    ") {\n"
    "    val isDragging = state.draggingIndex == index\n"
    "    var myCoords by remember { mutableStateOf<LayoutCoordinates?>(null) }\n"
    "    Box(\n"
    "        modifier =\n"
    "            Modifier.zIndex(if (isDragging) 1f else 0f)\n"
    "                .graphicsLayer {\n"
    "                    if (isDragging) {\n"
    "                        translationX = state.offset.x\n"
    "                        translationY = state.offset.y\n"
    "                        scaleX = 1.04f\n"
    "                        scaleY = 1.04f\n"
    "                    }\n"
    "                }\n"
    "                .onGloballyPositioned { coordinates ->\n"
    "                    myCoords = coordinates\n"
    "                    state.register(index, coordinates.boundsInRoot())\n"
    "                }\n"
    "                .pointerInput(index) {\n"
    "                    // 经典 UI：长按后若开始移动就转入拖动。\n"
    "                    // 用 Initial pass 抢事件，避免被页面纵向滚动或点击手势吃掉。\n"
    "                    while (true) {\n"
    "                        awaitPointerEventScope {\n"
    "                            val down = awaitFirstDown(requireUnconsumed = false)\n"
    "                            var isLongPress = false\n"
    "                            try {\n"
    "                                withTimeout(viewConfiguration.longPressTimeoutMillis) {\n"
    "                                    while (true) {\n"
    "                                        val event = awaitPointerEvent(PointerEventPass.Initial)\n"
    "                                        val change = event.changes.firstOrNull { it.id == down.id }\n"
    "                                        if (change == null || !change.pressed) break\n"
    "                                        if (change.positionChange().getDistance() >\n"
    "                                            viewConfiguration.touchSlop\n"
    "                                        ) {\n"
    "                                            break\n"
    "                                        }\n"
    "                                    }\n"
    "                                }\n"
    "                            } catch (_: PointerEventTimeoutCancellationException) {\n"
    "                                isLongPress = true\n"
    "                            }\n"
    "                            if (isLongPress) {\n"
    "                                var started = false\n"
    "                                var travelled = Offset.Zero\n"
    "                                while (true) {\n"
    "                                    val event = awaitPointerEvent(PointerEventPass.Initial)\n"
    "                                    val change = event.changes.firstOrNull { it.id == down.id } ?: break\n"
    "                                    if (!change.pressed) break\n"
    "                                    val delta = change.positionChange()\n"
    "                                    travelled += delta\n"
    "                                    if (!started && travelled.getDistance() > 24f) {\n"
    "                                        started = true\n"
    "                                        state.start(index)\n"
    "                                        state.drag(travelled)\n"
    "                                    } else if (started) {\n"
    "                                        state.drag(delta)\n"
    "                                    }\n"
    "                                    if (started) {\n"
    "                                        // 手指位置直接由布局坐标换算，不依赖累计位移，避免偏移。\n"
    "                                        val coords = myCoords\n"
    "                                        if (coords != null) {\n"
    "                                            state.moveFinger(coords.localToRoot(change.position))\n"
    "                                        }\n"
    "                                    }\n"
    "                                    // 吞掉移动事件，避免主页纵向滚动把落点坐标带偏。\n"
    "                                    change.consume()\n"
    "                                }\n"
    "                                if (started) onDragEnd()\n"
    "                            }\n"
    "                        }\n"
    "                    }\n"
    "                },\n"
    "    ) {\n"
    "        content()\n"
    "    }\n"
    "}\n"
)

p.write_text(t, encoding="utf-8")
print("经典 UI：快捷方式拖动排序已加入")
PYSHORTCUTDRAG

apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/home/topsites/TopSites.kt" <<'PYDISMISSMENU'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
t = p.read_text(encoding="utf-8")
if "dismissMenu" in t:
    print("经典 UI：拖动时收起菜单已存在，跳过")
    raise SystemExit(0)
old = (
    "    itemLayout: TopSiteItemLayout = TopSiteItemLayout.sizes(),\n"
    ") {\n"
    "    var menuExpanded by remember { mutableStateOf(false) }\n"
)
new = (
    "    itemLayout: TopSiteItemLayout = TopSiteItemLayout.sizes(),\n"
    "    dismissMenu: Boolean = false,\n"
    ") {\n"
    "    var menuExpanded by remember { mutableStateOf(false) }\n"
    "    // 经典 UI：开始拖动时收起长按菜单。\n"
    "    LaunchedEffect(dismissMenu) {\n"
    "        if (dismissMenu) menuExpanded = false\n"
    "    }\n"
)
if t.count(old) != 1:
    print("::warning::" + ("拖动收起菜单：锚点匹配 %d 次；跳过补丁" % t.count(old))); raise SystemExit(0)
p.write_text(t.replace(old, new, 1), encoding="utf-8")
print("经典 UI：拖动时收起菜单已加入")
PYDISMISSMENU

# ---
# 经典 UI：下载链接命中后，清掉 Gecko 留下的 about:blank 占位标签页。
# 官方的 onDownloadStartedListener 只记录下载状态，不处理窗口式下载开的占位标签，
# 结果下载完多出一个空白页。这里在下载开始时补一次延时清扫，只碰空白标签。
# ---
cat > "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/downloads/DownloadBlankTabGuard.kt" <<'KOTLIN_BLANKTAB'
package org.mozilla.fenix.downloads

import android.content.Context
import android.os.Handler
import android.os.Looper
import mozilla.components.browser.state.selector.selectedTab
import mozilla.components.browser.state.state.TabSessionState
import mozilla.components.browser.state.state.content.HistoryState
import org.mozilla.fenix.ext.components

/**
 * 点击下载链接时 Gecko 会为窗口式下载开一个占位标签，下载开始后它停在 about:blank 且没人关。
 * 官方的 onDownloadStartedListener 只记录下载状态，这里补一次延时清扫。
 *
 * 只处理「下载开始那一刻就已经存在」的空白标签：用户在这之后新建的标签一律放过，
 * 不会把刚点出来还没输入地址的新标签误关掉。
 */
object DownloadBlankTabGuard {
    private const val DELAY_MS = 900L
    private const val RECENT_MS = 10_000L

    fun sweep(context: Context) {
        val appContext = context.applicationContext
        // 下载开始瞬间的名单：此刻已存在的空白标签才可能是下载自己的占位标签。
        val snapshot =
            runCatching {
                val state = appContext.components.core.store.state
                val blankIds =
                    state.tabs
                        .filter { isBlank(it.content.url, it.content.history) }
                        .map { it.id }
                        .toSet()
                Pair(blankIds, state.selectedTab?.id)
            }.getOrNull() ?: return

        Handler(Looper.getMainLooper()).postDelayed(
            { closeBlankTab(appContext, snapshot.first, snapshot.second) },
            DELAY_MS,
        )
    }

    private fun closeBlankTab(
        context: Context,
        blankIdsAtDownloadStart: Set<String>,
        selectedIdAtDownloadStart: String?,
    ) {
        runCatching {
            val components = context.components
            val state = components.core.store.state
            val now = System.currentTimeMillis()
            val target =
                state.tabs.firstOrNull { tab ->
                    tab.id in blankIdsAtDownloadStart &&
                        isBlank(tab.content.url, tab.content.history) &&
                        (tab.parentId != null || tab.id == selectedIdAtDownloadStart || isRecent(tab, now))
                }
            target?.let { components.useCases.tabsUseCases.removeTab(it.id) }
        }
    }

    private fun isRecent(tab: TabSessionState, now: Long): Boolean =
        now - maxOf(tab.lastAccess, tab.createdAt) < RECENT_MS

    private fun isBlank(url: String?, history: HistoryState?): Boolean {
        val u = url.orEmpty()
        if (u.isNotEmpty() && u != "about:blank") return false
        return history?.items.orEmpty().all { it.uri.isEmpty() || it.uri == "about:blank" }
    }
}
KOTLIN_BLANKTAB

apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/browser/BaseBrowserFragment.kt" <<'PYBLANKTAB'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
t = p.read_text(encoding="utf-8")
if "DownloadBlankTabGuard" in t:
    print("经典 UI：下载后清理空白标签页已存在，跳过")
    raise SystemExit(0)
imp_old = "import org.mozilla.fenix.downloads.DownloadService\n"
imp_new = "import org.mozilla.fenix.downloads.DownloadBlankTabGuard\nimport org.mozilla.fenix.downloads.DownloadService\n"
old = (
    "                onDownloadStartedListener = { downloadId ->\n"
    "                    context.components.appStore.dispatch(AppAction.DownloadAction.DownloadInProgress(downloadId))\n"
    "                },\n"
)
new = (
    "                onDownloadStartedListener = { downloadId ->\n"
    "                    context.components.appStore.dispatch(AppAction.DownloadAction.DownloadInProgress(downloadId))\n"
    "                    DownloadBlankTabGuard.sweep(context)\n"
    "                },\n"
)
if t.count(imp_old) != 1 or t.count(old) != 1:
    print("::warning::" + ("下载后清理空白标签页：锚点匹配 import=%d listener=%d；跳过补丁" % (t.count(imp_old), t.count(old))))
    raise SystemExit(0)
t = t.replace(imp_old, imp_new, 1).replace(old, new, 1)
p.write_text(t, encoding="utf-8")
print("经典 UI：下载后清理空白标签页已加入")
PYBLANKTAB

# ---
# 经典 UI：三点菜单里的扩展项——名字过长时换行并按显示宽度截断（不出省略号），且不显示角标数字。
# ---
apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/menu/compose/MenuItem.kt" <<'PYMENUEXT'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
t = p.read_text(encoding="utf-8")
if "fitClassicMenuLabel" in t:
    print("经典 UI：扩展名截断已存在，跳过")
    raise SystemExit(0)
head_old = "@Suppress(\"LongParameterList\")\n@Composable\ninternal fun WebExtensionMenuItem("
head_new = '''// 经典 UI：扩展名过长时按显示宽度截断（中文算 2、英文算 1），配合两行显示，避免出现省略号。
private const val CLASSIC_MENU_LABEL_WIDTH = 24

private fun String.fitClassicMenuLabel(): String {
    // 经典 UI：部分扩展把状态拼在名字后面（"Global Speed: "、"uBlock Origin: 12"），只保留名字。
    val name =
        substringBefore(':')
            .substringBefore('：')
            .replace(Regex("""\s*\(\d+\)\s*$"""), "")
            .trimEnd()
            .ifEmpty { this }
    var width = 0
    val out = StringBuilder()
    for (ch in name) {
        val w = if (ch.code > 0x7F) 2 else 1
        if (width + w > CLASSIC_MENU_LABEL_WIDTH) break
        width += w
        out.append(ch)
    }
    val cut = out.toString().trimEnd()
    if (cut.length == name.length) return cut
    val space = cut.lastIndexOf(' ')
    return if (space > 0) cut.substring(0, space).trimEnd() else cut
}

@Composable
internal fun WebExtensionMenuItem('''
label_old = '''    IconListItem(
        label = label,
        colors = ListItemDefaults.colors(supportingColor = MaterialTheme.colorScheme.error),
'''
label_new = '''    IconListItem(
        label = label.fitClassicMenuLabel(),
        colors = ListItemDefaults.colors(supportingColor = MaterialTheme.colorScheme.error),
        maxLabelLines = 2,
'''
badge_old = '''                if (!badgeText.isNullOrEmpty()) {
                    Badge(badgeText = badgeText)
                }
'''
badge_new = '''                // 经典 UI：不显示扩展角标数字（uBlock / 暴力猴的命中计数等）。
'''
counts = (t.count(head_old), t.count(label_old), t.count(badge_old))
if counts != (1, 1, 1):
    print("::warning::" + ("扩展菜单补丁：锚点匹配 head=%d label=%d badge=%d；跳过补丁" % counts))
    raise SystemExit(0)
t = t.replace(head_old, head_new, 1).replace(label_old, label_new, 1).replace(badge_old, badge_new, 1)
p.write_text(t, encoding="utf-8")
print("经典 UI：扩展菜单名截断 + 隐藏角标已加入")
PYMENUEXT

# ---
# 经典 UI：进行中的下载通知点击后直接打开下载列表。
# 上游的通知（148/161 都一样）根本没给「进行中」这条通知设 contentIntent，点它没反应；
# 这里加一条：AC 侧开放 openDownloadsPageIntent，fenix 侧指向 HomeActivity + extra，
# HomeActivity 收到 extra 直接导航到 downloadsFragment。
# ---
apply_block "$ROOT" <<'PYDLNOTIFY'
import pathlib, sys
root = pathlib.Path(sys.argv[1])
ac = root / "mobile/android/android-components/components/feature/downloads/src/main/java/mozilla/components/feature/downloads"
fenix = root / "mobile/android/fenix/app/src/main/java/org/mozilla/fenix"


def patch(path, pairs, marker):
    p = pathlib.Path(path)
    t = p.read_text(encoding="utf-8")
    if marker in t:
        print("经典 UI：%s 已含下载通知点击，跳过" % p.name)
        return
    for old, new in pairs:
        if t.count(old) != 1:
            print("::warning::" + ("%s：锚点匹配 %d 次；跳过补丁" % (p.name, t.count(old))))
            return
    for old, new in pairs:
        t = t.replace(old, new, 1)
    p.write_text(t, encoding="utf-8")
    print("经典 UI：%s 下载通知点击已加入" % p.name)


# 1. AC DownloadNotification：进行中通知支持可选 contentIntent
patch(ac / "DownloadNotification.kt", [
    (
        """        notificationAccentColor: Int,
        downloadEstimator: DownloadEstimator,
    ): Notification {""",
        """        notificationAccentColor: Int,
        downloadEstimator: DownloadEstimator,
        contentIntent: PendingIntent? = null,
    ): Notification {""",
    ),
    (
        """            .setCategory(NotificationCompat.CATEGORY_PROGRESS)
            .setProgress(PERCENTAGE_MULTIPLIER, percentCopied, isIndeterminate)
            .setOngoing(true)
            .setWhen(downloadState.createdTime)
            .setOnlyAlertOnce(true)
            .addAction(getPauseAction(context, downloadState.id))
            .addAction(getCancelAction(context, downloadState.id))
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setCompatGroup(NOTIFICATION_GROUP_KEY)
            .build()""",
        """            .setCategory(NotificationCompat.CATEGORY_PROGRESS)
            .setProgress(PERCENTAGE_MULTIPLIER, percentCopied, isIndeterminate)
            .setOngoing(true)
            .setWhen(downloadState.createdTime)
            .setOnlyAlertOnce(true)
            .addAction(getPauseAction(context, downloadState.id))
            .addAction(getCancelAction(context, downloadState.id))
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setCompatGroup(NOTIFICATION_GROUP_KEY)
            .build()
            // 经典 UI：进行中的下载通知点击后进入下载列表。
            .apply { contentIntent?.let { this.contentIntent = it } }""",
    ),
], "contentIntent?.let { this.contentIntent = it }")

# 2. AC AbstractFetchDownloadService：把 contentIntent 传给进行中通知
patch(ac / "AbstractFetchDownloadService.kt", [
    (
        "import android.app.Notification\n",
        "import android.app.Notification\nimport android.app.PendingIntent\n",
    ),
    (
        "    protected abstract val downloadFileWriter: DownloadFileWriter\n",
        """    protected abstract val downloadFileWriter: DownloadFileWriter

    /** 经典 UI：点进行中的下载通知要打开的页面；null 时通知仍然没有点击动作。 */
    protected open val openDownloadsPageIntent: Intent? = null
""",
    ),
    (
        """                        notificationAccentColor = style.notificationAccentColor,
                        downloadEstimator = downloadEstimator,
                    )""",
        """                        notificationAccentColor = style.notificationAccentColor,
                        downloadEstimator = downloadEstimator,
                        contentIntent =
                            openDownloadsPageIntent?.let { pageIntent ->
                                PendingIntent.getActivity(
                                    context,
                                    0,
                                    pageIntent,
                                    PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
                                )
                            },
                    )""",
    ),
], "openDownloadsPageIntent")

# 3. fenix DownloadService：提供指向 HomeActivity 的 Intent
patch(fenix / "downloads/DownloadService.kt", [
    (
        "package org.mozilla.fenix.downloads\n\nimport mozilla.components.browser.state.store.BrowserStore\n",
        "package org.mozilla.fenix.downloads\n\nimport android.content.Intent\nimport mozilla.components.browser.state.store.BrowserStore\n",
    ),
    (
        "import org.mozilla.fenix.R\n",
        "import org.mozilla.fenix.HomeActivity\nimport org.mozilla.fenix.R\n",
    ),
    (
        """class DownloadService : AbstractFetchDownloadService() {
    override val httpClient by lazy { components.core.client }""",
        """class DownloadService : AbstractFetchDownloadService() {
    // 经典 UI：点进行中的下载通知 → 回到 Firefox 并打开下载列表。
    override val openDownloadsPageIntent: Intent?
        get() = Intent(applicationContext, HomeActivity::class.java).apply {
            putExtra("classic_open_downloads", true)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        }

    override val httpClient by lazy { components.core.client }""",
    ),
], "classic_open_downloads")

# 4. fenix HomeActivity：冷启动与热启动都导航到下载列表
patch(fenix / "HomeActivity.kt", [
    (
        """        supportActionBar?.hide()

        lifecycle.addObservers(""",
        """        supportActionBar?.hide()

        // 经典 UI：从进行中的下载通知点进来时直接打开下载列表。
        if (intent?.getBooleanExtra("classic_open_downloads", false) == true) {
            navHost.navController.navigate(NavGraphDirections.actionGlobalDownloadsFragment())
        }

        lifecycle.addObservers(""",
    ),
    (
        """    internal fun handleNewIntent(intent: Intent) {
        if (this is ExternalAppBrowserActivity) {
            return
        }
""",
        """    internal fun handleNewIntent(intent: Intent) {
        if (this is ExternalAppBrowserActivity) {
            return
        }

        // 经典 UI：从进行中的下载通知点进来时直接打开下载列表。
        if (intent.getBooleanExtra("classic_open_downloads", false)) {
            setIntent(intent)
            navHost.navController.navigate(NavGraphDirections.actionGlobalDownloadsFragment())
            return
        }
""",
    ),
], "classic_open_downloads")
PYDLNOTIFY

# ---
# 经典 UI：标签预览（网格卡片 / 列表）的标题超长时直接裁掉，不显示省略号。
# ---
apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/tabstray/ui/tabitems" <<'PYTABELLIPSIS'
import pathlib, sys
d = pathlib.Path(sys.argv[1])


def patch(name, pairs, label):
    p = d / name
    t = p.read_text(encoding="utf-8")
    if "TextOverflow.Clip" in t:
        print("经典 UI：%s 已无标题省略号，跳过" % name)
        return
    for old, new in pairs:
        if t.count(old) != 1:
            print("::warning::" + ("%s：锚点匹配 %d 次；跳过补丁" % (name, t.count(old))))
            return
    for old, new in pairs:
        t = t.replace(old, new, 1)
    p.write_text(t, encoding="utf-8")
    print("经典 UI：%s %s" % (name, label))


patch(
    "TabGridTabItem.kt",
    [
        (
            """            maxLines = 1,
            overflow = TextOverflow.Ellipsis,""",
            """            maxLines = 1,
            // 经典 UI：标题超长直接裁掉，不显示省略号。
            overflow = TextOverflow.Clip,""",
        ),
    ],
    "网格卡片标题改为不显示省略号",
)

patch(
    "TabListTabItem.kt",
    [
        (
            """                style = FirefoxTheme.typography.body1,
                overflow = TextOverflow.Ellipsis,
                maxLines = 2,""",
            """                style = FirefoxTheme.typography.body1,
                // 经典 UI：标题超长直接裁掉，不显示省略号。
                overflow = TextOverflow.Clip,
                maxLines = 2,""",
        ),
        (
            """                style = FirefoxTheme.typography.body2,
                overflow = TextOverflow.Ellipsis,
                maxLines = 1,""",
            """                style = FirefoxTheme.typography.body2,
                // 经典 UI：地址超长也直接裁掉，不显示省略号。
                overflow = TextOverflow.Clip,
                maxLines = 1,""",
        ),
    ],
    "列表标题与地址改为不显示省略号",
)
PYTABELLIPSIS

# ---
# 经典 UI：网格标签卡片的标题按显示宽度截断（中文算 2、英文算 1），
# 不用像素级裁切，避免把书名号之类成对符号切一半、末尾留半截字符。
# ---
apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/tabstray/ui/tabitems/TabGridTabItem.kt" <<'PYTABTITLE'
import pathlib, sys
p = pathlib.Path(sys.argv[1])
t = p.read_text(encoding="utf-8")
if "fitGridTabTitle" in t:
    print("经典 UI：标签标题字数截断已存在，跳过")
    raise SystemExit(0)
head_old = "@Composable\nprivate fun Header("
head_new = '''// 经典 UI：标题按显示宽度截断（中文算 2、英文算 1），不做像素裁切，避免切掉半个字或半个书名号。
private const val MAX_TITLE_WIDTH_UNITS = 16

private fun String.fitGridTabTitle(): String {
    var width = 0
    val out = StringBuilder()
    for (ch in this) {
        val w = if (ch.code > 0x7F) 2 else 1
        if (width + w > MAX_TITLE_WIDTH_UNITS) break
        width += w
        out.append(ch)
    }
    return out.toString()
        .trimEnd()
        .trimEnd('-', '|', '·', '•', '—', '–', '_', ':', '：', ',', '，')
        .trimEnd()
}

@Composable
private fun Header('''
text_old = "            text = tab.title.take(MAX_URI_LENGTH),\n"
text_new = "            text = tab.title.take(MAX_URI_LENGTH).fitGridTabTitle(),\n"
counts = (t.count(head_old), t.count(text_old))
if counts != (1, 1):
    print("::warning::" + ("标签标题截断：锚点匹配 head=%d text=%d；跳过补丁" % counts))
    raise SystemExit(0)
t = t.replace(head_old, head_new, 1).replace(text_old, text_new, 1)
p.write_text(t, encoding="utf-8")
print("经典 UI：标签标题按字数截断已加入")
PYTABTITLE

# ---
# 经典 UI（162+ 新菜单体系）：菜单分组不再用宫格，More 子菜单只留功能性条目。
# 162 把菜单内容集中到 components/menu/configuration/BrowserMenuConfiguration.kt。
# ---
apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/menu/configuration/BrowserMenuConfiguration.kt" <<'PYMENUCONF162'
import sys, pathlib, re
p = pathlib.Path(sys.argv[1])
t = p.read_text(encoding="utf-8")

# 1) 只把「库」分组从宫格改成单行；顶部页面控制（后退/前进/分享/刷新）在 148 里就是
#    一排 4 个图标，必须保持 Grid，不能一起改成单行。
lib_old = """                MenuSectionConfiguration(
                    id = LIBRARY_GROUP_ID,
                    presentationMode = Grid,"""
lib_new = """                MenuSectionConfiguration(
                    id = LIBRARY_GROUP_ID,
                    presentationMode = Row,"""
if lib_old in t:
    t = t.replace(lib_old, lib_new, 1)
    print("经典 UI：162 库分组改为单行")
else:
    print("经典 UI：162 库分组已是单行或结构变化，跳过")

# 2) More 子菜单精简：只在 More( ... ) 块内按条目名删行
drop = {"Translate", "SummarizePage", "ReportBrokenSite", "AddToHomeScreen",
        "SaveToCollection", "OpenInApp", "SaveAsPdf", "Print"}
lines = t.split("\n")
start = None
for i, line in enumerate(lines):
    if re.search(r"\bMore\s*\(", line):
        start = i
        break
if start is None:
    print("::warning::162 菜单：未找到 More 块，跳过精简")
else:
    depth = 0
    end = None
    for i in range(start, len(lines)):
        depth += lines[i].count("(") - lines[i].count(")")
        if i > start and depth <= 0:
            end = i
            break
    if end is None:
        print("::warning::162 菜单：More 块边界未识别，跳过精简")
    else:
        kept = []
        removed = 0
        for line in lines[start:end + 1]:
            if line.strip().rstrip(",") in drop:
                removed += 1
                continue
            kept.append(line)
        lines[start:end + 1] = kept
        t = "\n".join(lines)
        print("经典 UI：162 More 子菜单精简 %d 项" % removed)

# 3) 「更多」这一层整个去掉：148 的菜单里没有「更多」行，剩下的条目直接平铺。
lines = t.split("\n")
start = None
for i, line in enumerate(lines):
    if re.match(r"^\s*More\s*\(\s*$", line):
        start = i
        break
if start is None:
    print("经典 UI：162 已无 More 包装，跳过平铺")
else:
    depth = 0
    end = None
    for i in range(start, len(lines)):
        depth += lines[i].count("(") - lines[i].count(")")
        if depth <= 0:
            end = i
            break
    if end is None:
        print("::warning::162 菜单：More 块边界未识别，跳过平铺")
    else:
        flat = []
        for line in lines[start:end + 1]:
            s = line.strip()
            if not s or s.startswith("More(") or s == "listOf(" or s in (")", "),"):
                continue
            flat.append(" " * 28 + s)
        lines[start:end + 1] = flat
        t = "\n".join(lines)
        print("经典 UI：162 「更多」层级已平铺 %d 项" % len(flat))

p.write_text(t, encoding="utf-8")

PYMENUCONF162

# ---
# 经典 UI（162+）：菜单顶边。162 靠 bottomSheet 的 setPadding(top = 状态栏高度) 定位，
# 148 的顶边是「状态栏下方 + 主页 56dp / 网页 64dp」（手动调过的值）。
# 用 BottomSheetBehavior.expandedOffset 顶下去，背景才不会被拉满到状态栏；setPadding 的 top 归零避免重复。
# ---
apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/menu/MenuFragment.kt" <<'PYMENUTOP162'
import sys, pathlib, re
p = pathlib.Path(sys.argv[1])
t = p.read_text(encoding="utf-8")
if "经典 UI：162 菜单顶边" in t:
    print("经典 UI：162 菜单顶边已处理，跳过")
    raise SystemExit(0)

# 这里刻意用正则而不是固定文本：上游改缩进、改变量名、把语句挪到别的函数里，都能命中，
# 163+ 只要还是「setPadding(top = 状态栏) + BottomSheetBehavior.maxWidth」这套结构就不用改补丁。
ok = 0

# 1) 状态栏高度不再塞进 padding（改由 expandedOffset 控制）
m = re.search(
    r"^([ \t]*)view\.setPadding\(\s*0,\s*([A-Za-z0-9_.]+)\.top,\s*0,\s*([A-Za-z0-9_.]+)\.bottom\s*\)$",
    t, re.M,
)
if m:
    ind, bottom = m.group(1), m.group(3)
    t = t[: m.start()] + (
        ind + "// 经典 UI：162 菜单顶边改由 expandedOffset 控制，这里不再重复加状态栏高度。\n"
        + ind + "view.setPadding(0, 0, 0, " + bottom + ".bottom)"
    ) + t[m.end():]
    ok += 1
else:
    print("::warning::162 菜单顶边：setPadding 锚点未命中（菜单可能仍贴着状态栏）")

# 2) 在 BottomSheetBehavior 的 maxWidth 之前插入 fitToContents / expandedOffset
m2 = re.search(r"^([ \t]*)maxWidth = calculateMenuSheetWidth\(\)$", t, re.M)
if m2 and "BottomSheetBehavior" in t[max(0, m2.start() - 400): m2.start()]:
    ind = m2.group(1)
    block = (
        ind + "// 经典 UI：162 菜单顶边——状态栏下方再留主页 56dp / 网页 64dp。\n"
        + ind + "// fitToContents 是私有字段，必须走 setFitToContents()。\n"
        + ind + "setFitToContents(false)\n"
        + ind + "expandedOffset =\n"
        + ind + "    ((if (args.accessPoint == MenuAccessPoint.Home) 56 else 64) * resources.displayMetrics.density)\n"
        + ind + "        .toInt() +\n"
        + ind + "        (ViewCompat.getRootWindowInsets(bottomSheet)?.getInsets(systemBars())?.top ?: 0)\n"
    )
    t = t[: m2.start()] + block + t[m2.start():]
    ok += 1
else:
    print("::warning::162 菜单顶边：maxWidth/behavior 锚点未命中，跳过 expandedOffset")

p.write_text(t, encoding="utf-8")
if ok:
    print("经典 UI：162 菜单顶边已处理（主页 56dp / 网页 64dp，命中 %d 处）" % ok)
PYMENUTOP162

# ---
# 经典 UI（162+）：扩展项名称截断、不显示角标数字。
# 162 的扩展项走 addons/ExtensionsMenuItemProvider.kt 的 StandardMenuItem。
# ---
apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/addons/ExtensionsMenuItemProvider.kt" <<'PYEXT162'
import sys, pathlib, re
p = pathlib.Path(sys.argv[1])
t = p.read_text(encoding="utf-8")
if "fitClassicMenuLabel" in t:
    print("经典 UI：162 扩展项已处理，跳过")
    raise SystemExit(0)

# 辅助函数放在文件顶层（class 外）：扩展项的 title 用得到，文件级扩展属性访问不到 class 内私有函数。
helper_anchor = "class ExtensionsMenuItemProvider(\n"
helper = '''// 经典 UI：扩展名按显示宽度截断（中文算 2、英文算 1），并去掉扩展自带的状态尾巴（"xxx: "、"(0)"）。
private const val CLASSIC_MENU_LABEL_WIDTH = 24

private fun String.fitClassicMenuLabel(): String {
    val name =
        substringBefore(':')
            .substringBefore('：')
            .replace(Regex("""\\s*\\(\\d+\\)\\s*$"""), "")
            .trimEnd()
            .ifEmpty { this }
    var width = 0
    val out = StringBuilder()
    for (ch in name) {
        val w = if (ch.code > 0x7F) 2 else 1
        if (width + w > CLASSIC_MENU_LABEL_WIDTH) break
        width += w
        out.append(ch)
    }
    val cut = out.toString().trimEnd()
    if (cut.length == name.length) return cut
    val space = cut.lastIndexOf(' ')
    return if (space > 0) cut.substring(0, space).trimEnd() else cut
}

'''

replaced = []
skipped = []

def sub_exact(old, new, name):
    global t
    if t.count(old) == 1:
        t = t.replace(old, new, 1)
        replaced.append(name)
    else:
        skipped.append(name)

# 逐项独立处理：某一项锚点变了，其余项照样生效（163 换写法时不会整块跳过）。
sub_exact(helper_anchor, helper + helper_anchor, "helper")
sub_exact("            title = MenuItemTitle(Text.String(label)),\n",
          "            title = MenuItemTitle(Text.String(label.fitClassicMenuLabel())),\n",
          "title")
sub_exact("            badge = badgeText?.takeUnless { it.isBlank() }?.let { MenuItemBadge(text = Text.String(it)) },\n",
          "            // 经典 UI：不显示扩展角标数字（uBlock / 暴力猴的命中计数等）。\n            badge = null,\n",
          "badge")
sub_exact("            actionButtonText = actions.size.takeIf { it > 0 }?.let { Text.String(it.toString()) },\n",
          "            // 经典 UI：不显示已安装扩展数量。\n            actionButtonText = null,\n",
          "count")

# 扩展行副标题：正则匹配，上游改 joinToString 写法或缩进也能命中。
sum_pat = re.compile(r"^([ \t]*)actions\.isNotEmpty\(\) -> MenuItemSummary\([^\n]*\)$", re.M)
m = sum_pat.search(t)
if m and "actions.isNotEmpty() -> null" not in t:
    ind = m.group(1)
    t = t[: m.start()] + (
        ind + "// 经典 UI：扩展行不显示副标题（不再显示「Global Speed, 翻…」这种扩展名列表）。\n"
        + ind + "actions.isNotEmpty() -> null"
    ) + t[m.end():]
    replaced.append("summary")
else:
    skipped.append("summary")

p.write_text(t, encoding="utf-8")
if skipped:
    print("::warning::162 扩展项：这些锚点未命中 -> %s" % ",".join(skipped))
print("经典 UI：162 扩展项已处理（命中 %s）" % ",".join(replaced))
PYEXT162

# ---
# 经典 UI（162+）：扩展行展开后要能看到全部已安装扩展。
# 162 只列「当前页有动作」的扩展，没有动作的扩展会被漏掉，这里补上（点击进扩展管理页）。
# ---
apply_block "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/addons/ExtensionsMenuItemProvider.kt" <<'PYEXTLIST'
import sys, pathlib, re
p = pathlib.Path(sys.argv[1])
t = p.read_text(encoding="utf-8")
if "经典 UI：扩展展开补齐" in t:
    print("经典 UI：162 扩展展开补齐已处理，跳过")
    raise SystemExit(0)
old = """    private fun ExtensionsStatus.extensionItems(menuTarget: MenuTarget): List<StandardMenuItem> =
        when {
            actions.isNotEmpty() ->
                actions.map { action ->
                    action.toMenuItem(
                        menuTarget = menuTarget,
                        ownedBy = installed.firstOrNull { it.id == action.extensionId },
                        hasPendingUpdate = action.extensionId in pendingUpdates,
                    )
                }
            else -> recommended.map { it.toRecommendedItem() }
        }"""
new = """    private fun ExtensionsStatus.extensionItems(menuTarget: MenuTarget, context: Context): List<StandardMenuItem> =
        when {
            actions.isNotEmpty() ->
                actions.map { action ->
                    action.toMenuItem(
                        menuTarget = menuTarget,
                        ownedBy = installed.firstOrNull { it.id == action.extensionId },
                        hasPendingUpdate = action.extensionId in pendingUpdates,
                    )
                } +
                    // 经典 UI：扩展展开补齐——没有当前页动作的已安装扩展也列出来，保证能看到全部扩展。
                    installed
                        .filter { addon -> actions.none { it.extensionId == addon.id } }
                        .map { addon ->
                            StandardMenuItem(
                                title = MenuItemTitle(Text.String(addon.displayName(context))),
                                onClickEvent = MenuAction.Navigate.ManageExtensions,
                            )
                        }
            else -> recommended.map { it.toRecommendedItem() }
        }"""
if t.count(old) != 1:
    # 整个函数体重写匹配不到（上游改了签名/写法）就只警告，不写文件。
    print("::warning::162 扩展展开补齐：extensionItems 锚点未命中，跳过")
    raise SystemExit(0)
t = t.replace(old, new, 1)
# 调用点用正则：签名加了 context，参数名/换行由上游决定也能命中。
t = re.sub(r"extensionItems\(menuTarget\)", "extensionItems(menuTarget, context)", t)

# 扩展列表末尾的「管理扩展」在 148 里没有，去掉这一项。
t, n_drop = re.subn(
    r"(subMenuItems = extensionItems\(menuTarget, context\)) \+ listOfNotNull\(moreExtensionsItem\(\)\)",
    r"\1", t, count=1)
# 去掉调用后 moreExtensionsItem() 没人用了，未使用的私有函数会被 warningsAsErrors 判成 error，函数本体一起删。
lines = t.split("\n")
idx = next((i for i, l in enumerate(lines) if "private fun ExtensionsStatus.moreExtensionsItem()" in l), None)
dropped_fn = False
if idx is not None:
    for j in range(idx + 1, len(lines)):
        if lines[j].rstrip() == "        }":
            del lines[idx: j + 1]
            t = "\n".join(lines)
            dropped_fn = True
            break
p.write_text(t, encoding="utf-8")
print("经典 UI：162 扩展展开已补齐（列出全部已安装扩展）")
if n_drop:
    print("经典 UI：162 扩展列表已去掉「管理扩展」项（函数体删除：%s）" % dropped_fn)
PYEXTLIST

# ---
# 经典 UI（162+）：AC 的 compose-menu 现在是菜单渲染引擎，148 的「统一背景 + 条目间细线 + 直角 + 零间距」
# 要在 AC 侧复刻（fenix 的 MenuItem.kt 已不再参与主菜单渲染）。
# ---
apply_block "$ROOT/mobile/android/android-components/components/compose/menu/src/main/java/mozilla/components/compose/menu/ui/MenuListItemGroup.kt" <<'PYACLISTGROUP'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
t = p.read_text(encoding="utf-8")
if "经典 UI：菜单分组直角" in t:
    print("经典 UI：AC 菜单分组已处理，跳过")
    raise SystemExit(0)
old = """        modifier = modifier.clip(shape = MaterialTheme.shapes.extraLarge).menuListGroupSemantics(items.size),
        verticalArrangement = Arrangement.spacedBy(AcornTheme.layout.space.static25),"""
new = """        // 经典 UI：菜单分组直角、条目之间零间距（分隔线由条目自己画）。
        modifier = modifier.menuListGroupSemantics(items.size),
        verticalArrangement = Arrangement.spacedBy(0.dp),"""
if t.count(old) != 1:
    print("::warning::AC 菜单分组：锚点匹配 %d 次，跳过" % t.count(old))
    raise SystemExit(0)
t = t.replace(old, new, 1)
if "import androidx.compose.ui.unit.dp\n" not in t:
    anchor = "import androidx.compose.ui.Modifier\n"
    if anchor in t:
        t = t.replace(anchor, anchor + "import androidx.compose.ui.unit.dp\n", 1)
p.write_text(t, encoding="utf-8")
print("经典 UI：AC 菜单分组直角 + 零间距已加入")
PYACLISTGROUP

apply_block "$ROOT/mobile/android/android-components/components/compose/menu/src/main/java/mozilla/components/compose/menu/ui/MenuListItem.kt" <<'PYACLISTITEM'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
t = p.read_text(encoding="utf-8")
if "经典 UI：148 风格条目分隔线" in t:
    print("经典 UI：AC 菜单条目分隔线已存在，跳过")
    raise SystemExit(0)
old = """    Row(
        modifier = modifier.background(MaterialTheme.colorScheme.surfaceBright).height(IntrinsicSize.Min),
        verticalAlignment = CenterVertically,
    ) {"""
new = """    // 经典 UI：去掉条目的亮色卡片背景，改成透明 + 底部细线（148 风格）。
    // 颜色必须在 @Composable 上下文里取，drawBehind 的 lambda 不是 Composable 作用域。
    val classicDividerColor = MaterialTheme.colorScheme.outlineVariant
    Row(
        modifier =
            modifier
                .drawBehind {
                    val strokeWidth = 1.dp.toPx()
                    drawLine(
                        color = classicDividerColor,
                        start = Offset(0f, size.height - strokeWidth / 2f),
                        end = Offset(size.width, size.height - strokeWidth / 2f),
                        strokeWidth = strokeWidth,
                    )
                }
                .height(IntrinsicSize.Min),
        verticalAlignment = CenterVertically,
    ) {"""
if t.count(old) != 1:
    print("::warning::AC 菜单条目：背景锚点匹配 %d 次，跳过" % t.count(old))
    raise SystemExit(0)
t = t.replace(old, new, 1)
for imp in (
    "import androidx.compose.ui.draw.drawBehind\n",
    "import androidx.compose.ui.geometry.Offset\n",
    "import androidx.compose.ui.unit.dp\n",
):
    if imp not in t:
        anchor = "import androidx.compose.ui.Modifier\n"
        if anchor in t:
            t = t.replace(anchor, anchor + imp, 1)
p.write_text(t, encoding="utf-8")
print("经典 UI：AC 菜单条目分隔线已加入")
PYACLISTITEM

apply_block "$ROOT/mobile/android/android-components/components/compose/menu/src/main/java/mozilla/components/compose/menu/ui/MenuGridContainer.kt" <<'PYACGRID'
import sys, pathlib, re
p = pathlib.Path(sys.argv[1])
t = p.read_text(encoding="utf-8")
if "经典 UI：网格分组直角 + 底线" in t:
    print("经典 UI：AC 网格分组已处理，跳过")
    raise SystemExit(0)
old = """    val horizontal = if (isSticky) AcornTheme.layout.space.static50 else 0.dp
    val vertical = if (isSticky) AcornTheme.layout.space.static150 else 0.dp

    return this.let { if (isSticky) it else it.clip(MaterialTheme.shapes.extraLarge) }
        .background(backgroundColor)
        .padding(horizontal = horizontal, vertical = vertical)"""
new = """    val horizontal = if (isSticky) AcornTheme.layout.space.static50 else 0.dp
    val vertical = if (isSticky) AcornTheme.layout.space.static150 else 0.dp
    // 经典 UI：直角 + 分组底部细线（148 菜单里每个分组最后一条下面有线）。
    // 颜色在 @Composable 里取，drawBehind 的 lambda 不是 Composable 作用域。
    val classicDividerColor = MaterialTheme.colorScheme.outlineVariant

    return this
        .drawBehind {
            val strokeWidth = 1.dp.toPx()
            drawLine(
                color = classicDividerColor,
                start = Offset(0f, size.height - strokeWidth / 2f),
                end = Offset(size.width, size.height - strokeWidth / 2f),
                strokeWidth = strokeWidth,
            )
        }
        // 经典 UI：宫格分组也统一用菜单大背景，不再叠一层 surface 亮块。
        .padding(horizontal = horizontal, vertical = vertical)"""
if t.count(old) == 1:
    t = t.replace(old, new, 1)
    for imp in (
        "import androidx.compose.ui.draw.drawBehind\n",
        "import androidx.compose.ui.geometry.Offset\n",
    ):
        if imp not in t:
            anchor = "import androidx.compose.ui.Modifier\n"
            if anchor in t:
                t = t.replace(anchor, anchor + imp, 1)
    print("经典 UI：AC 网格分组直角 + 底线已加入")
else:
    # 次锚点：至少先把分组底色去掉（顶部 4 个按钮不再有亮块），直角/底线保持上游。
    t2, n = re.subn(
        r"^[ \t]*\.background\(backgroundColor\)\n", "", t, count=1, flags=re.M)
    if n == 1:
        t = t2
        print("经典 UI：AC 网格分组已去底色（次锚点，直角/底线未加）")
    else:
        print("::warning::AC 网格分组：锚点未命中，跳过")
p.write_text(t, encoding="utf-8")
PYACGRID

apply_block "$ROOT/mobile/android/android-components/components/compose/menu/src/main/java/mozilla/components/compose/menu/ui/MenuListItemCommon.kt" <<'PYACBADGE'
import sys, pathlib
p = pathlib.Path(sys.argv[1])
t = p.read_text(encoding="utf-8")
if "经典 UI：行尾徽标去掉胶囊背景" in t:
    print("经典 UI：AC 行尾徽标已处理，跳过")
    raise SystemExit(0)
old = """                Modifier.clip(shape = MaterialTheme.shapes.extraLarge)
                    .background(badge.state.badgeContainerColor)
                    .padding("""
new = """                // 经典 UI：行尾徽标去掉胶囊背景，只留文字（148 风格）。
                Modifier.padding("""
if t.count(old) != 1:
    print("::warning::AC 行尾徽标：锚点匹配 %d 次，跳过" % t.count(old))
    raise SystemExit(0)
t = t.replace(old, new, 1)
p.write_text(t, encoding="utf-8")
print("经典 UI：AC 行尾徽标已去背景")
PYACBADGE

# ---
# 经典 UI（162+）：展开箭头（扩展 / 更多 行右侧的 chevron）去胶囊背景，并与行尾拉开 16dp，
# 对齐 148 里手动调好的位置。
# ---
apply_block "$ROOT/mobile/android/android-components/components/compose/menu/src/main/java/mozilla/components/compose/menu/ui/ExpandableHeaderItem.kt" <<'PYACARROW'
import sys, pathlib, re
p = pathlib.Path(sys.argv[1])
t = p.read_text(encoding="utf-8")
if "经典 UI：展开箭头" in t:
    print("经典 UI：AC 展开箭头已处理，跳过")
    raise SystemExit(0)

# 16.dp 需要 import；加不上就用原有间距保底（不能让补丁把文件改坏）。
dp_ok = "import androidx.compose.ui.unit.dp" in t
if not dp_ok:
    imp_anchor = "import androidx.compose.ui.res.stringResource\n"
    if imp_anchor in t:
        t = t.replace(imp_anchor, imp_anchor + "import androidx.compose.ui.unit.dp\n", 1)
        dp_ok = True
end_expr = "16.dp" if dp_ok else "extraSmallPadding"

old = """    Row(
        modifier =
            Modifier.background(
                    color = MaterialTheme.colorScheme.surfaceContainerHigh,
                    shape = MaterialTheme.shapes.large,
                )
                .padding(
                    start = if (text != null) AcornTheme.layout.size.static100 else extraSmallPadding,
                    top = extraSmallPadding,
                    bottom = extraSmallPadding,
                    end = extraSmallPadding,
                ),"""
new = """    Row(
        modifier =
            // 经典 UI：展开箭头去胶囊背景，行尾留 16dp（对齐 148 的位置）。
            Modifier.padding(
                    start = if (text != null) AcornTheme.layout.size.static100 else extraSmallPadding,
                    top = extraSmallPadding,
                    bottom = extraSmallPadding,
                    end = __END__,
                ),"""
new = new.replace("__END__", end_expr)

if t.count(old) == 1:
    t = t.replace(old, new, 1)
    print("经典 UI：AC 展开箭头已去背景并右缩 %s" % end_expr)
else:
    # 次锚点：只拆掉胶囊背景，间距保持上游原样（上游改了 padding 参数也能生效）。
    pat = re.compile(
        r"^(?P<ind>[ \t]*)Modifier\.background\(\n"
        r"[ \t]*color = MaterialTheme\.colorScheme\.surfaceContainerHigh,\n"
        r"[ \t]*shape = MaterialTheme\.shapes\.large,\n"
        r"[ \t]*\)\n"
        r"(?P<ind2>[ \t]*)\.padding\(",
        re.M,
    )
    t, n = pat.subn(lambda m: m.group("ind") + "Modifier.padding(", t, count=1)
    if n == 1:
        print("经典 UI：AC 展开箭头已去背景（次锚点，间距未改）")
    else:
        print("::warning::AC 展开箭头：锚点未命中，跳过")

# 展开行（扩展）原本有 surfaceBright 高亮底色，与其它行不一致，去掉后统一用菜单大背景。
bg_pat = re.compile(
    r"^[ \t]*\.background\(MaterialTheme\.colorScheme\.surfaceBright\)\n", re.M)
t, n = bg_pat.subn("", t, count=1)
if n == 1:
    print("经典 UI：AC 展开行高亮底色已去掉")
else:
    print("::warning::AC 展开行背景：锚点未命中，跳过")

p.write_text(t, encoding="utf-8")
PYACARROW
