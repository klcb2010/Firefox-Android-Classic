#!/usr/bin/env bash
set -euo pipefail

ROOT="${1:?用法：$0 <mozilla-central源码目录> <148经典源码SHA>}"
CLASSIC_SHA="${2:?缺少Firefox 148经典源码SHA}"
SETTINGS="$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/utils/Settings.kt"

if [[ ! -f "$SETTINGS" ]]; then
  echo "::error::找不到 Fenix Settings.kt：$SETTINGS"
  exit 1
fi

python3 - "$SETTINGS" <<'PY'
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
        raise SystemExit(f"无法安全修改 {name}：找到 {len(matches)} 个属性声明")

    match = matches[0]
    body = match.group("body")
    # The default expression may span multiple lines (e.g. isTabStripEnabled).
    # Stop only at the comma terminating that named argument.
    # Find the default argument start, then the comma that terminates its value.
    start = re.search(r"\bdefault\s*=", body)
    if not start:
        raise SystemExit(f"无法安全修改 {name}：找不到 default 参数")
    value_start = start.end()
    while value_start < len(body) and body[value_start].isspace():
        value_start += 1
    # Locate the last comma before the booleanPreference invocation closes.
    # These nine feature defaults are simple expressions without comma-bearing
    # nested argument lists; reject unexpected shapes instead of guessing.
    comma = body.rfind(",")
    if comma < value_start:
        raise SystemExit(f"无法安全修改 {name}：default 参数缺少结束逗号")
    trailing = body[comma + 1:]
    if trailing.strip():
        raise SystemExit(f"无法安全修改 {name}：default 后存在无法识别的参数")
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
  if ! git -C "$ROOT" show "$CLASSIC_SHA:$relative_path" > "$destination"; then
    rm -f "$destination"
    curl --fail --location --silent --show-error --retry 4 --retry-all-errors --retry-delay 2 --connect-timeout 20 --max-time 120 \
      "https://raw.githubusercontent.com/mozilla-firefox/firefox/$CLASSIC_SHA/$relative_path" \
      -o "$destination"
  fi
  test -s "$destination"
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
python3 - "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/home/ui/HomepageHeader.kt" <<'PY'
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
    raise SystemExit("无法适配经典 HomepageHeader：函数签名不唯一")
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
    raise SystemExit("无法适配经典 HomepageHeader：私密模式按钮位置不唯一")
source = source.replace(old_button, new_button, 1)
path.write_text(source, encoding="utf-8")
print("Firefox 148 classic homepage header restored.")
PY

# Keep the classic compact action-row arrangement. The one 161-only transient
# action is rendered as its icon so newer middleware remains compatible.
python3 - "$ROOT/mobile/android/android-components/components/compose/browser-toolbar/src/main/java/mozilla/components/compose/browser/toolbar/ActionContainer.kt" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
source = path.read_text(encoding="utf-8")
import_anchor = "import mozilla.components.compose.browser.toolbar.concept.Action.ActionButton\n"
new_import = import_anchor + "import mozilla.components.compose.browser.toolbar.concept.Action.AnimatedPillActionRes\n"
if source.count(import_anchor) != 1:
    raise SystemExit("无法适配经典 ActionContainer：导入锚点不唯一")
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
    raise SystemExit("无法适配经典 ActionContainer：TabCounter 分支不唯一")
source = source.replace(old_branch, new_branch, 1)
path.write_text(source, encoding="utf-8")
print("Firefox 148 classic toolbar action arrangement restored.")
PY

# Keep the Firefox 161 wrapper's divider control while restoring the 148
# navigation-bar layout.
python3 - "$ROOT/mobile/android/android-components/components/compose/browser-toolbar/src/main/java/mozilla/components/compose/browser/toolbar/NavigationBar.kt" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
source = path.read_text(encoding="utf-8")
old = "    toolbarGravity: ToolbarGravity = Top,\n    onInteraction:"
new = "    toolbarGravity: ToolbarGravity = Top,\n    showDivider: Boolean = true,\n    onInteraction:"
if source.count(old) != 1:
    raise SystemExit("无法适配经典 NavigationBar：参数位置不唯一")
source = source.replace(old, new, 1)
old = "            if (toolbarGravity == Top) {"
new = "            if (toolbarGravity == Top && showDivider) {"
if source.count(old) != 1:
    raise SystemExit("无法适配经典 NavigationBar：分隔线条件不唯一")
source = source.replace(old, new, 1)
path.write_text(source, encoding="utf-8")
print("Firefox 148 classic navigation-bar layout restored.")
PY

# The 161 BrowserToolbar wrapper supplies extra visual parameters introduced
# by the redesign. The restored 148 display composable intentionally uses the
# original layout and does not consume those redesign-only parameters.
python3 - "$ROOT/mobile/android/android-components/components/compose/browser-toolbar/src/main/java/mozilla/components/compose/browser/toolbar/BrowserToolbar.kt" <<'PY'
from pathlib import Path
import re
import sys

path = Path(sys.argv[1])
source = path.read_text(encoding="utf-8")
marker = "BrowserDisplayToolbar("
start = source.find(marker)
if start < 0:
    raise SystemExit("找不到 BrowserDisplayToolbar 调用，拒绝应用不完整的经典 UI 补丁")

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
    raise SystemExit("BrowserDisplayToolbar 调用括号不完整，拒绝修改")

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
        raise SystemExit(f"经典工具栏适配失败：找不到唯一参数 {argument}")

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

# 148 -> 161 API 适配：currentWindowAdaptiveInfo() 在 161 已标记为
# DeprecationLevel.ERROR（要求改用 V2 / 自行测量宽度）。161 自身的
# FullDisplayToolbar 已不再依赖自适应信息，改用 constraints 宽度判定。
# 这里保留 148 的布局与阈值，只把宽度来源换成 Compose 的 LocalConfiguration。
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

# 148 -> 161 API 适配：148 的 HomepageHeader 预览使用 org.mozilla.fenix.theme.Theme
# 与 ThemeProvider 作为 @PreviewParameter，而 161 已移除这两个预览辅助类型。
# 预览代码不参与 APK 产物，移除预览函数及其导入；布局与交互保持不变。
python3 - "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/home/ui/HomepageHeader.kt" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
source = path.read_text(encoding="utf-8")

marker = "@Preview\n@Composable\nprivate fun HomepageHeaderPreview("
index = source.find(marker)
if index < 0:
    raise SystemExit("经典主页头部适配失败：找不到 HomepageHeaderPreview")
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
# 菜单（Firefox 148 菜单内容层）
#
# Firefox 161 用 isMenuCustomizationEnabled 把菜单入口切到新的 Compose 菜单
# (MenuFragment + MenuItemProviders + 2x2 宫格)。161 同时完整保留了 148 的入口
# MenuDialogFragment（BrowserFragmentDirections.actionGlobalMenuDialogFragment），
# 所以关掉这个开关就回到 148 的菜单入口。
#
# 外壳 MenuDialogBottomSheet 保留 161 版本（161 新增 MenuHandleState /
# SnackbarHostState 参数），只回滚菜单内容层，避免与 161 的弹层状态耦合。
# ---------------------------------------------------------------------------
CLI_MOD_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MENU_COMPOSE="$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/menu/compose"

python3 - "$ROOT/mobile/android/fenix/app/src/main/java/org/mozilla/fenix/utils/Settings.kt" <<'PYMENUFLAG'
from pathlib import Path
import sys

path = Path(sys.argv[1])
source = path.read_text(encoding="utf-8")
old = "    val isMenuCustomizationEnabled = true\n"
new = "    val isMenuCustomizationEnabled = false\n"
if source.count(old) != 1:
    raise SystemExit("无法关闭菜单定制开关：锚点不唯一")
source = source.replace(old, new, 1)
path.write_text(source, encoding="utf-8")
print("  - isMenuCustomizationEnabled: true -> false（菜单回到 148 入口）")
PYMENUFLAG

copy_classic_ui_file "mobile/android/fenix/app/src/main/java/org/mozilla/fenix/compose/BottomSheetHandle.kt"
copy_classic_ui_file "mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/menu/compose/MainMenu.kt"
copy_classic_ui_file "mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/menu/compose/MenuScaffold.kt"
copy_classic_ui_file "mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/menu/compose/MenuGroup.kt"
copy_classic_ui_file "mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/menu/compose/MenuItem.kt"
copy_classic_ui_file "mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/menu/compose/MenuBanner.kt"
copy_classic_ui_file "mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/menu/compose/MenuNavigation.kt"
copy_classic_ui_file "mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/menu/compose/MoreSettingsSubmenu.kt"
copy_classic_ui_file "mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/menu/compose/LibraryMenuItem.kt"
copy_classic_ui_file "mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/menu/compose/ExtensionsMenuItem.kt"
copy_classic_ui_file "mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/menu/compose/AddonMenuItem.kt"
copy_classic_ui_file "mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/menu/compose/header/MozillaAccountMenuItem.kt"
copy_classic_ui_file "mobile/android/fenix/app/src/main/java/org/mozilla/fenix/components/menu/compose/header/SubmenuHeader.kt"

# 148 -> 161 API 适配：MainMenu 增加 161 调用方传入的参数，保留 148 的 isPrivate。
python3 - "$MENU_COMPOSE/MainMenu.kt" <<'PYMENUSIG'
from pathlib import Path
import sys

path = Path(sys.argv[1])
source = path.read_text(encoding="utf-8")

start = source.find("fun MainMenu(")
if start < 0:
    raise SystemExit("经典菜单适配失败：找不到 MainMenu 声明")
end = source.find("\n) {", start)
if end < 0:
    raise SystemExit("经典菜单适配失败：找不到 MainMenu 参数表结尾")
signature = source[start:end]

old_params = "    isPdf: Boolean,\n    isPrivate: Boolean,\n    isReaderViewActive: Boolean,\n"
if signature.count(old_params) != 1:
    raise SystemExit("经典菜单适配失败：isPrivate 参数位置不唯一")
signature = signature.replace(
    old_params,
    "    isPdf: Boolean,\n"
    "    showIPProtection: Boolean,\n"
    "    showPasswords: Boolean,\n"
    "    ipProtectionMenuState: IPProtectionMenuState,\n"
    "    onCustomizeHomepageButtonClick: () -> Unit,\n"
    "    onIPProtectionClick: () -> Unit,\n"
    "    onIPProtectionNavigate: () -> Unit,\n"
    "    isReaderViewActive: Boolean,\n",
    1,
)

tail = "    extensionSubmenu: @Composable () -> Unit,"
if signature.count(tail) != 1:
    raise SystemExit("经典菜单适配失败：extensionSubmenu 参数不唯一")
signature = signature.replace(
    tail,
    tail + "\n    isPrivate: Boolean = false,\n    pendingExtensionUpdatesDescription: String? = null,",
    1,
)

source = source[:start] + signature + source[end:]

anchor = "import org.mozilla.fenix.components.menu.store.WebExtensionMenuItem\n"
extra = "import org.mozilla.fenix.components.menu.store.IPProtectionMenuState\n"
if source.count(anchor) != 1:
    raise SystemExit("经典菜单适配失败：store 导入锚点不唯一")
if source.count(extra) == 0:
    source = source.replace(anchor, anchor + extra, 1)

path.write_text(source, encoding="utf-8")
print("Classic main menu signature adapted for the Firefox 161 caller.")
PYMENUSIG

python3 "$CLI_MOD_DIR/strip_previews.py" \
  "$MENU_COMPOSE/MainMenu.kt" \
  "$MENU_COMPOSE/MenuScaffold.kt" \
  "$MENU_COMPOSE/MenuGroup.kt" \
  "$MENU_COMPOSE/MenuItem.kt" \
  "$MENU_COMPOSE/MenuBanner.kt" \
  "$MENU_COMPOSE/MenuNavigation.kt" \
  "$MENU_COMPOSE/MoreSettingsSubmenu.kt" \
  "$MENU_COMPOSE/LibraryMenuItem.kt" \
  "$MENU_COMPOSE/AddonMenuItem.kt" \
  "$MENU_COMPOSE/header/MozillaAccountMenuItem.kt" \
  "$MENU_COMPOSE/header/SubmenuHeader.kt"
