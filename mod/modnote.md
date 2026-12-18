# modnote — 维护笔记

仓库的维护细节都记在这里：改了什么、怎么改的、踩过哪些坑、下次升级上游要动哪里。
门面说明见 [../README.md](../README.md)。

---

## 一、产物规则

| 项 | 值 |
|---|---|
| 命名 | `Firefox-Android-Classic-<主版本>.<构建号>.apk` |
| 版本号 | `161.100` 起，每次构建取已有 tag 最大构建号 +1（`161.101`…）；主版本跟随 `SOURCE_REF` |
| 包名 | `org.mozilla.firefox`（官方包名） |
| ABI | 仅 `arm64-v8a` |
| 签名 | 仓库 secrets 里的固定 keystore，SHA-256 `a6e30ab2dfa89b2f0d7e378e330e46e65db22d90fd05effd416e59976d72cc2b` |
| 体积 | 约 129 MB（含多语言 `omni.ja`） |

签名与官方版不同：**首次安装要先卸载官方版**，之后本仓库各版本可覆盖升级。

---

## 二、改了什么

全部改动通过 `mod/148/` 在构建前注入到拉下来的 Mozilla 源码里，Mozilla 源码不进仓库。

### 1. 界面回移（`apply-classic-ui.sh`）

从固定 tag `FIREFOX_148_0_2_RELEASE` 取回这些文件，并按 161 的 API 做窄范围适配：

- 地址栏显示态：`BrowserDisplayToolbar`、`FullDisplayToolbar`、`MinimalDisplayToolbar`、`Origin`
- 工具栏按钮与弹层：`ActionContainer`、`ActionButton`、`SearchSelector`、`TabCounter`、`PopupToMenuItemsMapper`
- 导航栏：`NavigationBar`
- 主页：`HomepageHeader`、`SearchBar`
- 标签列表条目：`BasicTabListItem`

适配点集中在三处 API 变化：`SharedTransitionScope.ResizeMode.ScaleToBounds` 已移除、`AcornColors.ripple` 已移除、`currentWindowAdaptiveInfo()` 在 161 被标记为 error（改用 `LocalConfiguration` 取宽度）。`@Preview` 函数与 `org.mozilla.fenix.theme.Theme/ThemeProvider` 一并剥离（`strip_previews.py`，不参与产物）。

### 2. 功能开关默认值（`Settings.kt`）

九个开关改成经典形态，用户侧不用手动设置：

`shouldUseBottomToolbar=false`、`shouldUseExpandedToolbar=false`、`isTabStripEnabled=false`、`shouldUseBottomTabStrip=false`、`tabGroupsStripEnabled=false`、`tabGroupsEnabled=false`、`showTabGroupsInMenu=false`、`tabManagerOpeningAnimationEnabled=false`、`shouldShowMenuBanner=false`

### 3. 菜单

- 入口切回 148 的 `MenuDialogFragment`，内容从 2x2 宫格恢复为纵向列表
- 浮层：窄卡片、贴右、贴顶展开（`fitToContents=false` + 全屏 maxHeight），顶部拖拽横条去掉，顶部圆角改直角，条目背景统一为一块大底 + 细分割线
- 宽度：主页 265dp、网页 300dp。`calculateMenuSheetWidth()` 里对 `MenuAccessPoint.Home` 提前 `return (265 * density).toInt()`，其余走 dimen `browser_menu_max_width = 300dp`
- 贴右显示：主页右边距 0、网页 12dp；网页菜单内容右侧再内缩 28dp，避免行尾状态文字/下拉箭头贴边被裁
- 行尾「未启用」徽标与扩展下拉按钮去掉胶囊背景，只留文字与箭头
- 「更多」默认展开；扩展行隐藏安装数量、保留展开箭头
- 恢复「退出 Firefox」，不受 `showQuitMenu` 与用户自定义布局影响
- 删除：翻译页面、反馈网站问题、在应用中打开、添加到主屏幕、打印、另存为 PDF、保存到收藏集
- 标签页菜单只留「关闭所有标签页」，位置移到顶部三点菜单

**菜单浮层顶边（重点调参项）**

位置由 `MenuFragment.kt` / `MenuDialogFragment.kt` 里 `BottomSheetBehavior.expandedOffset` 控制，公式：

```kotlin
expandedOffset = (when (args.accessPoint) { MenuAccessPoint.Home -> 56; else -> 64 } * density).toInt()
    + (ViewCompat.getRootWindowInsets(it)?.getInsets(systemBars())?.top ?: 0)
```

实测结论：

- **不能用 `status_bar_height` 资源**：它包含刘海/挖孔区，比真实 inset 大 10~15dp，会让菜单整体下移
- 主页 56dp、网页 64dp。网页多出的 8dp 是因为地址栏下方有一条全宽遮罩带，菜单是窄卡片遮不住整条，只能把顶边落在遮罩带下沿
- R8 会把这段 when 编译进合成类 `MenuFragment$$ExternalSyntheticLambda0.onShow()`，并且**有两块同构代码**（`:cond_229` 来自 `MenuDialogFragment`、`:cond_369` 来自 `MenuFragment`），手动改 dex 时两块都要改

**菜单宽度与水平位置（重点调参项）**

- 宽度在 `calculateMenuSheetWidth()`：161 里**两个菜单都走 `MenuDialogFragment`**（`HomeActivity` 创建的是 `ActionGlobalMenuDialogFragment`），只在 `MenuFragment.kt` 加分支不会生效，两个文件都要打
- `browser_menu_max_width` 只是**上限**，内容比它窄时菜单按内容宽（wrap）显示，不会撑到该值；要变窄必须靠提前 `return` 固定 dp
- 水平位置在同文件 onShow（`bottomSheet?.setBackgroundResource(...)` 之后）：`translationX = parentWidth - sheet.width - edgeMargin`，主页 `edgeMargin = 0`、网页 12dp
- 网页右侧 28dp 内缩在同一处：`sheet.setPadding(left, top, paddingRight + 28dp, bottom)`
- 实测：主页 265dp 时「管理备份和同步的内容」正好贴右边缘；网页 300dp 时行尾按钮需要 28dp 内缩才不被裁
- 行尾背景：徽标走 `MenuItem.kt` 的 `Badge()`（`.clip(CircleShape)` + `.background(getBadgeColor(state))`），扩展下拉走 `ExtensionsMenuItem.kt` 的 `NumberedChevronBadge()`（`.background(surfaceContainerHigh, shapes.large)`），两处都删掉背景即可
- 下拉箭头水平位置：`NumberedChevronBadge()` 的 `.padding(end = 16.dp)`（原 2dp）。实测 104 上箭头右缘 1139、「未启用」右缘 1101，差 38px≈14dp，2→16dp 后正好落在「用」字位置，视觉最舒服
- 下载完成的蓝点：`AppStoreReducer.reduce()` 里 `DownloadCompleted` 分支原来会 `supportedMenuNotifications + SupportedMenuNotifications.Downloads`，工具栏菜单按钮的 `highlighted` 就是 `supportedMenuNotifications.isNotEmpty()`，所以下载完成立刻点亮、进下载列表/重启才熄灭。改成 `supportedMenuNotifications = state.supportedMenuNotifications`（不追加）即可，snackbar 不受影响；扩展更新的 `ExtensionUpdate` 通知是另一条链路，保留

### 3.1 162 起：菜单渲染搬到了 Android Components

162 把菜单体系整体重构，`components/menu/compose/MainMenu.kt`、`MenuDialogFragment.kt`、`store/MenuState.kt`、`ExtensionsMenuItem.kt`、`LibraryMenuItem.kt`、`MenuNavigation.kt`、`MoreSettingsSubmenu.kt`、`header/MozillaAccountMenuItem.kt` **全部删除**。现在：

- **内容**（有哪些项、怎么分组）：`components/menu/configuration/{Browser,Home,CustomTab}MenuConfiguration.kt`，枚举是 `FenixMenuItem`
- **渲染**（布局、分隔线、形状）：AC 的 `mozilla.components.compose.menu.ui.Menu`，具体文件 `MenuListItemGroup.kt`（列表分组）、`MenuListItem.kt`（列表项）、`MenuGridContainer.kt`（宫格分组）、`MenuListItemCommon.kt`（徽标等）
- fenix 自己的 `compose/MenuItem.kt` 不再参与主菜单渲染——161 里写在它里面的「去亮块 + drawLine 底线」在 162 上是死代码

所以 148 的菜单观感要在 AC 侧复刻（白名单里的 AC 文件：`MenuListItem.kt`、`MenuListItemGroup.kt`、`MenuGridContainer.kt`、`MenuListItemCommon.kt`、`ExpandableHeaderItem.kt`）：

| 148 的效果 | 162 的位置 |
|---|---|
| 分组直角、条目零间距 | `MenuListItemGroup.kt`：去掉 `clip(extraLarge)`、`spacedBy(0.dp)` |
| 条目无亮块 + 底部 1px 细线 | `MenuListItem.kt`：`background(surfaceBright)` → `drawBehind { drawLine(outlineVariant) }` |
| 宫格分组直角 + 底部细线 | `MenuGridContainer.kt`：`applyGridGroupStyle` 去掉 `clip`、加底线 |
| 行尾徽标去胶囊背景 | `MenuListItemCommon.kt` 的 `MenuListItemBadge`：删 `clip` + `background` |
| 库分组单列、页面控制保持 4 格 | `*MenuConfiguration.kt` 里只把 `LIBRARY_GROUP_ID` 那段 `presentationMode` 改 `Row`；页面控制（Back/Forward/Share/Refresh）**必须留在 Grid** |
| 扩展行不显示扩展名/数量、扩展项截断 | `addons/ExtensionsMenuItemProvider.kt`：`title`、`summary` 里的 label 过 `fitClassicMenuLabel()`；`actionButtonText = null`；`badge = null` |
| 菜单顶边：状态栏下方再留主页 56dp / 网页 64dp | `MenuFragment.kt` 的 `setupBottomSheet`：`setFitToContents(false)` + `expandedOffset`（原实现只靠 `view.setPadding(top = 状态栏)`，菜单会紧贴状态栏） |
| 展开箭头去胶囊背景 + 行尾 16dp | AC `ExpandableHeaderItem.kt` 的 `ChevronBadge`：删 `Modifier.background(surfaceContainerHigh, shapes.large)`，`padding(end = 16.dp)` |
| 没有「更多」这一层，子项平铺 | `BrowseMenuConfiguration.kt` 的 `TOOLS_GROUP_ID`：删掉 `More(listOf(...))` 包装，保留项直接写进 `items` |
| 扩展展开能看到全部已装扩展 | `addons/ExtensionsMenuItemProvider.kt` 的 `extensionItems()`：`actions` 之后追加 `installed` 里没有 action 的扩展（点击进扩展管理页） |
| 展开箭头方向**不要动** | AC `ExpandableHeaderItem.kt` 的 `ChevronBadge` 默认就是 148 的观感：展开 `chevron_up`、收起 `chevron_down`。162.105 一度对调过，162.106 已还原——「折叠时朝下」是正常的，不要再改 |
| 可展开行（扩展）与宫格分组不要高亮底色 | `ExpandableHeaderItem.kt` 的 header Row 删 `.background(surfaceBright)`；`MenuGridContainer.kt` 的 `applyGridGroupStyle` 删 `.background(backgroundColor)`（`isSticky` 时它是 `surface`，会把顶部 4 个按钮和「扩展」行托成亮块） |
| 扩展行不显示扩展名列表（`Global Speed, 翻…`） | `ExtensionsMenuItemProvider.kt` 的 `ExtensionsStatus.summary` 的 `actions` 分支返回 `null` |
| 扩展列表末尾不要「管理扩展」 | `ExtensionsMenuItemProvider.kt`：`subMenuItems = extensionItems(menuTarget, context)`（删掉 `+ listOfNotNull(moreExtensionsItem())`），`moreExtensionsItem()` 整个函数删除 |
| 主页菜单左边留 12dp | `MenuFragment.kt` 贴右那块：`classicEdgeDp` 主页从 0 改 12（0dp 时「管理备份和同步的内容」会被屏幕右缘裁掉最后一个字） |
| 账户项副标题文案 | fenix `values-zh-rCN/strings.xml` 的 `browser_menu_signed_in_caption`：官方译文「管理备份和同步的内容」→「管理账户和同步项目」，用 key 正则替换值（上游换译文也能命中） |

**坑（都在 162 上踩过，编译期报错）**：

1. 补丁作用域变了：161 里 `ViewCompat.getRootWindowInsets(it)` 所在位置有 `it`，162 的 `expandedOffset` 换到没有 `it` 的作用域 → 改 `requireView()`
2. `private const val` 只能放顶层。插在 class 内部会报 `Const 'val' is only allowed on top level`；文件级扩展属性（如 `ExtensionsStatus.summary`）访问不到 class 内私有函数，辅助函数必须放顶层
3. 162 的 `bottomSheet` 是非空 `View`，`bottomSheet?.let` 在 fenix 的 warningsAsErrors 下直接算 error → 按匹配行是否含 `?` 决定写 `?.let` 还是 `.let`
4. `drawBehind { }` 的 lambda 不是 `@Composable` 上下文，`MaterialTheme.colorScheme` 要提前在 Composable 里取成局部变量
5. 用 `replace(锚点, 新内容)` 插代码时**必须把锚点本身拼回去**（例如 `class XXX(` 那行），否则声明行被吃掉，后面全是语法错误
6. 宫格改单列别用无差别 `sed`：162 里 `presentationMode = Grid` 有两处，页面控制那组必须保持 Grid
7. `fitToContents = false` 编译不过：`Cannot access 'field fitToContents: Boolean': it is private`（BottomSheetBehavior 只有 `setFitToContents()`，没有 public getter）→ 必须写 `setFitToContents(false)`；`expandedOffset` 有 public getter/setter，可以直接当属性用
8. 顶边改成 `expandedOffset` 后，`view.setPadding(0, systemBarInsets.top, ...)` 的 top 要改成 0，否则状态栏高度会被算两次
9. 「更多」不是配置项而是 `More(...)` 包装出来的可展开项，任何靠改入口/默认展开状态的做法都不如直接删掉这层包装（148 里本来就是平铺）
10. 扩展展开的默认行为只列「当前页有动作」的扩展（`actions` 来自 `webExtensionMenuActionsWithoutIcons`），装了但当前页无动作的扩展不会出现，需要自己补

### 3.2 构建偶发挂死 / 僵尸 run（2026-12-11）

162.104 这一轮连续挂了两类，都记一下：

- **编译错误类**：`MenuFragment.kt: fitToContents` 私有字段（见 §3.1 第 7 条），改 `setFitToContents(false)` 后通过
- **runner 挂死类**：`Build Fenix debug APK` 卡 30+ 分钟无输出，或者 step 被标 `cancelled` 但 run 一直 `in_progress`；`POST /actions/runs/{id}/cancel` 返回 202 也无效。处理办法还是老一套：改 `concurrency.group` 组名（v8→v9→v10），新 run 就不会被僵尸阻塞
- 现在 CI 侧加了两道保险（`build-classic-debug.yml`）：
  - `Build Fenix debug APK` 用 `timeout --signal=KILL 1500` 包住 `./mach gradle`，单次 25 分钟没结果就杀进程、进入下一次 attempt（3 次重试照旧）
  - `GRADLE_OPTS` 带 `org.gradle.internal.http.connectionTimeout=60000` / `socketTimeout=180000` / `repository.max.tentatives=3`，依赖下载挂住时自己超时重试

### 3.3 163+ 适配：菜单补丁的锚点策略（2026-12-11 重构）

162 的菜单补丁一开始是「整块精确文本匹配」，上游一改缩进/文案就整块跳过。现在改成按结构匹配，163 迭代时先看这份表：

| 补丁 | 锚点方式 | 失配时的行为 |
|---|---|---|
| 菜单宽度 265dp | 正则找 `fun calculateMenuSheetWidth(): Int {`，在函数体首行插入 Home 分支 | 只 warning，宽度保持上游 300dp |
| 贴右 12dp + 网页右缩 28dp | 正则找 `bottomSheet?.setBackgroundResource(...)` 行（`?` 有无都能匹配），按该行缩进拼代码 | 只 warning |
| 菜单顶边 | ① 正则匹配 `view.setPadding(0, X.top, 0, X.bottom)` → top 归零；② 正则找 `maxWidth = calculateMenuSheetWidth()` 且上方 400 字符内含 `BottomSheetBehavior` → 前面插入 `setFitToContents(false)` + `expandedOffset` | 两处各自独立，命中一处就生效 |
| 「更多」平铺 | 括号深度扫描 `More(` 块（不依赖条目内容），删包装后按 28 空格缩进平铺 | warning，菜单里会重新出现「更多」 |
| 库分组 Row | 字符串 `id = LIBRARY_GROUP_ID` + `presentationMode = Grid` | warning |
| 扩展项截断/去角标/去数量/去副标题 | 4 个精确锚点**逐项独立**替换（不再整块放弃），副标题用正则 `actions.isNotEmpty() -> MenuItemSummary(...)` | 未命中的项单独列出 warning，其余照常生效 |
| 扩展展开补齐 | 整个 `extensionItems()` 函数体精确匹配（重写函数，不好用正则），调用点用正则 `extensionItems\(menuTarget\)` | 只 warning |
| 去掉扩展列表末尾的「管理扩展」 | 正则删 `+ listOfNotNull(moreExtensionsItem())`，并把 `moreExtensionsItem()` 函数体一起删——**只删调用不够**，未使用的私有函数会被 fenix 的 warningsAsErrors 判成 error | 只 warning（会留着「管理扩展」） |
| 展开箭头 | 精确块匹配；失配则走次锚点（只删胶囊背景、间距保持上游）；`16.dp` 依赖能加 `import androidx.compose.ui.unit.dp`，加不上就退回原间距 | 次锚点或 warning |
| 展开行/宫格底色 | 正则删 `.background(MaterialTheme.colorScheme.surfaceBright)` / `.background(backgroundColor)` | warning |
| AC 分组直角+底线 | 精确块；失配走次锚点（只去 `backgroundColor`） | 次锚点或 warning |

原则：**能正则就别写死文本，能分开就别整块绑定**；任何一处失配都不许让构建失败（`apply_block` 对不存在的文件只 warning，python 内部只 `SystemExit(0)`）。

163 发布后第一次构建，看 Inject 日志里有没有 `::warning::` 提到上面这些关键词，就能立刻知道哪一块要补锚点。

### 4. 标签页管理顶栏

161 的顶栏是 Material3 `PrimaryTabRow`，子项自动均分整宽，默认四个 Tab：私密标签页 / 普通标签 / 标签组 / 同步标签。

改动（`TabsTrayBanner.kt`）：私密标签页那个 `BannerTab` 包进 `if (false)` 不渲染，剩三个自动三等分；`selectedTabIndex` 用 `pageToPosition(...) - 1` 并 `coerceAtLeast(0)` 保持指示器对齐。

私密标签页本身没删，仍可从其它入口进入；`HorizontalPager` 的私密页也保留（左右滑仍可到）。

### 5. 主页

- 整个 `HomepageHeader` 不渲染（Logo、wordmark、隐私按钮、故事按钮全部去掉）
- 快捷方式：「快捷方式 / 显示全部」标题行去掉、钉子图标去掉、上限 12 个、默认展开、不显示添加占位、整体下移 16dp 避开壁纸顶部亮区
- 壁纸源硬编码：官方由 Taskcluster 注入 `.wallpaper_url`，开源构建缺该文件，直接改写 `app/build.gradle` 的 `WALLPAPER_URL` 为 `https://assets.mozilla.net/mobile-wallpapers/android`

**快捷方式长按拖动排序**

- 数据层完全不动（不改 `ShortcutsStore` / middleware / provider）：新增 `ShortcutsOrderStorage`，SharedPreferences `classic_shortcuts_order` 里存 `url\nurl\n...`，渲染时已知项按表排、新项追加末尾，表为空等同于原生
- 拖动状态在 `ShortcutDragState(columns)`（`home/topsites/ui/`）：记录被拖项、累计位移 `offset`、每格 `boundsInRoot()`
- **落点用纯位移换算，不用坐标**：`colShift = round(offset.x / fromRect.width)`、`rowShift = round(offset.y / fromRect.height)`，`target = from + rowShift*columns + colShift`，再 `coerceIn(0, bounds.size-1)`。坐标法（手指 root 位置 / 被拖项中心+位移）试过两版都失败：主页纵向滚动和 `graphicsLayer` 平移会让根坐标偏移，表现为「向下、向左拖会被弹回、只有向上向右有效」；位移法完全对称，四个方向都对
- **交换是点对点**：`moved = list[from]; list[from] = list[to]; list[to] = moved`（不是 `add(to, removeAt(from))` 的插入式移动，那样会把中间的格子整体推一格）
- `Shortcuts.kt` 的 `itemsIndexed` 外面包一层 `ReorderableShortcutCell`（`zIndex` + `graphicsLayer` 位移/1.04 缩放 + `onGloballyPositioned` 登记位置）
- `TopSites.kt` 的 `TopSiteItem` 只加一个默认参数 `dismissMenu: Boolean = false` + `LaunchedEffect(dismissMenu)`，拖动开始时收起长按菜单
- 手势不能用 `detectDragGesturesAfterLongPress`：它和 `combinedClickable`、主页纵向滚动抢事件，长按后收不到 move（表现为「菜单闪一下、拖不动」）。改成自己接管：`while(true){ awaitPointerEventScope { ... } }` + `awaitFirstDown` + `withTimeout(longPressTimeoutMillis)` 捕 `PointerEventTimeoutCancellationException` 判长按，全程用 `PointerEventPass.Initial`，位移累计超过 24px 才真正 `start()`
- `consume()` 放在读完 `positionChange()` 之后、每帧都调：长按后立刻吞掉移动，主页就不会跟着滚（否则向下拖时页面滚动会让落点偏）
- 需要的 import 容易漏：`boundsInRoot`（Compose 的扩展函数，漏了直接 `Unresolved reference`）、`PointerEventPass`、`positionChange`、`awaitFirstDown`（在 `androidx.compose.foundation.gestures`）、`kotlin.math.roundToInt`（**要加在 `ShortcutDragState.kt` 里**，加错文件会编译失败）


### 6. 工具栏

- 地址栏左侧「搜索或输入网址」占位文字去掉
- 地址栏右侧第一个按钮固定为主页
- 导航按钮行固定 64dp、间距 6dp、靠左紧凑，不再均分铺满；不显示底部导航栏
- 阅读模式图标、安全图标蓝点不显示
- ETP 面板未拦截跟踪器时，整个状态胶囊不渲染
- 标签页概览底部「您已受保护」卡片去掉（不挂载 `TrackersBlockedFeature`）

### 6.1 文案省略号全部去掉

「正在下载…」「正在准备下载…」这类结尾省略号一并清掉，做法是构建时扫全树改文本，不逐个点名：

- 扫 `mobile/android/**/src/main/res/values*/strings.xml`（含 fenix 与 android-components 的全部语言），把 `<string>` / `<plurals><item>` 正文**末尾**的 `…`、`...`、`&#8230;`、`&#x2026;`（允许尾随空白）删掉；句中省略号不动
- 再扫 `fenix/app/src/main/java/**/*.kt`，把单行字符串字面量末尾的 `…` 删掉（跳过 `"""` 多行块）。实测命中 4 个文件 4 处
- 首次运行时实测清理 **739 个文件 / 2052 条**文案，日志会打印计数，可据此判断是否生效

两个坑：

1. **`mod/148/apply.sh` 有 AC 白名单**：注入后它会 `git diff` 检查 `mobile/android/android-components` 下改动的文件，不在 `case` 白名单里的直接 `::error::` 退出。清理 strings 会命中几百个 AC 文件，必须先在白名单加模式 `mobile/android/android-components/*src/main/res/values*/strings.xml`（`case` 里 `*` 可跨 `/`）
2. 只在**末尾**删，别用全局替换：像「正在处理…请稍候」这类句中省略号删了会连成一句

不涉及 `TextOverflow.Ellipsis`（那是 Compose 的截断枚举，不是文案）。

### 6.2 下载后不再残留空白标签页

现象：点下载链接（GitHub release 的 apk 就是一个典型），下载开始后多出一个 `about:blank` 空白标签页，而且还是**选中**状态，得手动关。

原因不在我们的回移补丁里，是上游行为：窗口式下载会开一个占位标签，下载开始后它停在 `about:blank`，而 fenix 的 `BaseBrowserFragment` 里 `onDownloadStartedListener` 只有一行 `dispatch(AppAction.DownloadAction.DownloadInProgress(downloadId))`，没有任何清理标签的逻辑。

做法（`apply-classic-ui.sh` 末尾）：

- 新增 `fenix/app/src/main/java/org/mozilla/fenix/downloads/DownloadBlankTabGuard.kt`，`sweep(context)` 用 `Handler(mainLooper).postDelayed(900ms)` 做一次延时清扫
- `BaseBrowserFragment.kt` 的 `onDownloadStartedListener` 里加一行 `DownloadBlankTabGuard.sweep(context)`（另加一个 import）
- **判据是「下载开始那一刻的快照」**：`sweep()` 先在主线程同步记下当时已存在的「空白标签 id 集合」和当前选中的 id，900ms 后只从这个名单里挑，且要求它此刻仍是空白页、历史里没有真实页面，并且满足其一：有 `parentId`（窗口式打开的占位标签）、就是下载时选中的那个、10 秒内新建。最多关一个，不满足就什么都不做
- **别只按「最近新建的空白标签」判断**：第一版就是那么写的，结果用户点 `+` 新建标签后立刻被关掉（下载开始后 900ms 窗口内新建的空白页命中了判据）。改成快照名单后，之后新建的标签根本不在名单里，碰不到

161 的 API 与 main 分支不同，这里踩了三个坑（都是 Kotlin 编译期报错）：

1. `content.history` 是 `HistoryState` 而不是 `List<HistoryItem>`，要取 `.items`；`HistoryItem` 的包是 `mozilla.components.concept.engine.history`
2. `TabSessionState` **没有** `lastActiveTime`（main 分支才有），要用 `maxOf(tab.lastAccess, tab.createdAt)`；`createdAt` 默认就是创建时间，不依赖 `LastAccessMiddleware`
3. `selectedTab` 是 `mozilla.components.browser.state.selector.selectedTab` 扩展属性，得单独 import

实测 161.0.1.112 生效（下载后不再多出空白页）。

### 6.3 进行中的下载通知点击进入下载列表

「下载完成」的通知本来就带 contentIntent（打开文件），但「进行中」那条从 148 到 161 上游都没有 contentIntent —— 点它没反应，不像老版本那样能进下载列表。这里补上（属于新增能力，不是恢复历史行为）：

- AC `DownloadNotification.createOngoingDownloadNotification` 增加可选参数 `contentIntent: PendingIntent? = null`，`build()` 之后接 `.apply { contentIntent?.let { this.contentIntent = it } }`
- AC `AbstractFetchDownloadService` 增加 `protected open val openDownloadsPageIntent: Intent? = null`，`DOWNLOADING` 分支里用 `PendingIntent.getActivity(context, 0, it, FLAG_IMMUTABLE or FLAG_UPDATE_CURRENT)` 传下去
- fenix `DownloadService` 把它 override 成 `Intent(applicationContext, HomeActivity::class.java)` + `putExtra("classic_open_downloads", true)` + `FLAG_ACTIVITY_NEW_TASK or FLAG_ACTIVITY_SINGLE_TOP`
- fenix `HomeActivity` 两处：onCreate 里 `supportActionBar?.hide()` 之后、以及 `handleNewIntent` 开头（`ExternalAppBrowserActivity` 判断之后），读 extra 后 `navHost.navController.navigate(NavGraphDirections.actionGlobalDownloadsFragment())`

`mod/148/apply.sh` 的 AC 安全检查只放行白名单里的文件，这次要给 `DownloadNotification.kt` 和 `AbstractFetchDownloadService.kt` 加白名单。实测 161.0.1.114 可用。

### 6.4 三点菜单里的扩展项（长名字 / 状态数字）

- 名字过长时换行：`IconListItem(maxLabelLines = 2)`，同时按显示宽度截断 —— `fitClassicMenuLabel()` 里中文算 2、英文算 1，预算 `CLASSIC_MENU_LABEL_WIDTH = 24`；砍在英文单词中间时回退到最近的空格，**不加省略号**
- 扩展会把状态拼在 label 里，先削掉再截断：第一个冒号（`:` / `：`）之后的全部内容（如 `Global Speed: `），以及末尾的 `(数字)` 计数（如 `uBlock Origin (0)`）
- 右侧角标（Fenix 的 `Badge(badgeText = ...)`）整段不渲染

改动集中在 `components/menu/compose/MenuItem.kt` 的 `WebExtensionMenuItem`：加一个私有扩展函数 `fitClassicMenuLabel()`、`label` 走它、`maxLabelLines = 2`、删掉 `Badge` 那段调用。

末尾 `(数字)` 用的是 `replace(Regex("""\s*\(\d+\)\s*$"""), "")`，只吃「空格 + 纯数字括号 + 结尾」，扩展名里正常的括号标注不会被误伤。实测 161.0.1.115 生效（uBlock 的 `(0)` 消失）。

**162 起换了位置**（`addons/ExtensionsMenuItemProvider.kt`，`MenuItem.kt` 不再参与主菜单渲染）：

- 扩展行只显示「扩展」两个字：`ExtensionsStatus.summary` 的 `actions.isNotEmpty()` 分支返回 `null`。原来会显示 `Global Speed, 翻…` 这种扩展名列表，看起来像"一直显示排第一的那个扩展"
- 展开列表 = 当前页有动作的扩展 + 没有动作的已安装扩展（后者点击进扩展管理页），保证展开能看到全部扩展；162 原本只列 `actions`，装了但当前页没动作的扩展会整个消失
- 列表末尾的「管理扩展」项删掉：`subMenuItems = extensionItems(menuTarget, context),`，并把 `moreExtensionsItem()` **函数体一起删** —— 只删调用的话，未使用的私有函数会被 fenix 的 warningsAsErrors 判成编译错误
- 箭头与底色在 AC 的 `ExpandableHeaderItem.kt`：胶囊背景删掉、行尾 16dp；**方向保持上游不要动** —— 162 是收起 `∨`（`chevron_down`）、展开 `∧`（`chevron_up`），与 148 源码一致。161 的菜单是二级页式，折叠态视觉上是 `>`、展开 `∧`，162 折叠态变成 `∨` 属图标差异，不是 bug（162.105 一度对调成「收起 ∧ / 展开 ∨」，162.106 已还原）

### 6.5 标签预览的标题不再出现省略号 / 半截符号

标签卡片（网格 `tabstray/ui/tabitems/TabGridTabItem.kt` 的 `Header`，列表 `TabListTabItem.kt`）原来用 `TextOverflow.Ellipsis`。直接把 overflow 改成 `Clip` 能去掉省略号，但 `Clip` 是**像素级**裁切，会把最后一个字或成对符号切一半 —— `』` 被切掉左半边，看起来就像一条 `-`。所以还得往前一步做**字符级截断**：

- `TabGridTabItem.kt` 增加私有函数 `fitGridTabTitle()`：按显示宽度累加（中文算 2、英文算 1），预算 `MAX_TITLE_WIDTH_UNITS = 16`（约 8 个中文 / 16 个英文），超出就停
- 结果再 `trimEnd()` 两次、中间夹一次 `trimEnd('-', '|', '·', '•', '—', '–', '_', ':', '：', ',', '，')`，把「标题 + 空格 + 分隔符」这种尾巴削掉（`『编程语言区』 -` → `『编程语言区』`）
- **预算不能按「10 个中文」给 20**：卡片实际可用的标题宽度只够 16 宽左右，给大了还是会落到 `Clip` 的像素裁切里，等于白做

`TabListTabItem.kt` 的两处（标题 `maxLines = 2`、地址 `maxLines = 1`）只把 `Ellipsis` 改成 `Clip`，列表模式宽度足够，只是不再画省略号。

实测 161.0.1.118 生效：`『编程语言区』 -` 变成 `『编程语言区』`（书名号完整），标题中间本来就有的 `-`（如 `逆向交流 - MT论`）不受影响。

### 7. 启动图标

- 前景图标 12 个变体 + 默认图标统一改紫色渐变（`#FF3FE1B0 → #FF00B3F4 → #FF5561E9 → #FF7542E5`），渐变坐标取自 `mod/icon/`
- release 变体用 Nightly 的紫色狐狸 vector + 透明背景，写入 `app/src/release/res` overlay 并删掉其中的紫底 raster

注意资源优先级：res overlay 里 release > main，raster webp > anydpi adaptive icon。改图标时别把 raster 忘在 overlay 里，否则 vector 不生效。

### 8. MIUI 兼容（`apply-miui-strictmode.sh`）

小米/红米上 `DiskReadViolation` 由 MIUI 自己的 `TurboSchedMonitorImpl` 触发导致 StrictMode 崩，只对该类名的违规做忽略。

### 9. 中文语言包

artifact build 产出的 `omni.ja` 只有 en-US，扩展的 i18n 会显示英文。构建在 APK 打包后，从官方 multi-locale APK 提取含 99 种语言的 `assets/omni.ja`（约 15.5 MB）整条替换，再 zipalign 重签。

`omni.ja` 经 optimizejars 处理，标准 zip 工具改不了单条目（`zip` 报结构无效、python zipfile 报 zlib 错误），只能整文件替换。

---

## 三、构建流水线

workflow：`.github/workflows/build-classic-debug.yml`

触发：`main` 上 `mod/148/**`（`*.md` 除外）或 workflow 文件本身有提交；也可手动 dispatch（可指定 `source_ref`、`classic_ref`、`version_name`）。

步骤：

1. 校验 keystore（base64 解码、magic、`keytool` 能否打开、是否有私钥条目），缺失降级 debug 签名
2. 算版本号
3. 缓存 Mozilla 源码树（key 含 `SOURCE_REF`）与 Android 构建依赖
4. `mod/148/apply.sh` 注入；注入后强制校验：Fenix 的 `settings.gradle` / `build.gradle` 指纹不变、`geckoview` 工作树干净、Android Components 只允许改 `compose/browser-toolbar` 下的显示组件
5. `./mach build` 出 GeckoView（3 次重试）；`gradlew assembleRelease` 出 arm64-v8a split，R8 + 跳 lint，失败按「不跳 lint → 关闭优化」兜底
6. 校验 `lib/arm64-v8a/libxul.so` 与 `libmozglue.so` 存在，dex > 4 视为 R8 未生效并警告
7. 注入多语言 `omni.ja` → zipalign `-f 4` → `apksigner` 签名
8. 清同名旧 tag/release → 发布 → dispatch 微信通知
9. 清中间产物，保留源码缓存

定时任务：`check-upstream.yml` 检测上游新版本；`source-audit.yml` 检查 mod 脚本锚点是否还能命中。

### Maven 镜像（重要）

GitHub runner 访问 Maven Central 常被 **429 限流**，表现为依赖解析直接失败（`compose-group-mapping`、`com.google.devtools.ksp` 等）。workflow 在 Bootstrap 前把 `mod/scripts/maven-mirrors.gradle` 拷到 `~/.gradle/init.d/`，做法是在仓库列表**最前面插入** Google 托管的 Central 镜像，原仓库保留兜底。

- 只能 prepend，不能替换：替换后镜像缺失的 artifact 会彻底解析不到
- **不要加 maven.aliyun.com**：runner 侧会间歇性 502，Gradle 会因此禁用整个仓库，连带把只能从原仓库解析的依赖一起搞挂

### 性能坑

标准 16 GB runner 上 Gradle 用默认堆即可。把 `org.gradle.jvmargs` 调到 `-Xmx10g` 会触发 swap，R8 从约 7.5 分钟恶化到 16~27 分钟，甚至 runner 被回收。

### 僵尸 run（cancel 无效）

runner 被回收后，run 会一直显示 `in_progress` 且 `updated_at` 长时间不动；`POST /runs/{id}/cancel` 返回 202 但状态不变，此时同一 `concurrency.group` 的新 run 会一直 `pending`。

处理顺序：

1. 先 `cancel`，等 1 分钟看是否变 `cancelled`
2. 不变就派发新 run（`cancel-in-progress: true` 有时能顶掉，但经常顶不掉）
3. 仍 `pending` 就改 workflow 的 `concurrency.group` 名字绕过（历史上 v2→v3→v4→…→v7 都是这么过来的），分支上临时改、合并前改回

2026-12-08 连续复现两次：runner 被系统取消后 run 卡在 `in_progress`、`updated_at` 停住 25 分钟以上，`cancel` 返回 202 仍不变；把 group 从 `v6` 改成 `v7` 跑通一版，之后 `v7` 又僵了一次，再改成 `v8` 才出包。
规律：**同一组一出现僵尸，后面提交的 run 会不断卡同一个位置**，直接升级 group 最快，不用反复 cancel。

另外 `workflow_dispatch` 的 `version_name` 只能是数字和点，传 `drag` 之类会让 `Collect APKs` 直接报错退出。

---

## 四、目录

```
mod/
  148/                        经典界面注入（按上游版本分目录）
    apply.sh                  入口：取 148 基准 SHA，调用下面两个脚本，做完整性校验
    apply-classic-ui.sh       界面回移 + 菜单/主页/工具栏/图标等全部界面补丁
    apply-miui-strictmode.sh  MIUI StrictMode 忽略规则
    strip_previews.py         剥离 @Preview 与预览辅助类型
    README.md                 该模块的说明
  icon/                       紫色渐变图标参考资源
  scripts/
    drop-stale-release.sh     发布前清理同名 tag/release
    notify-release.sh         触发微信通知 workflow
    maven-mirrors.gradle      Gradle 镜像 init script
.github/workflows/            构建、上游检测、锚点审计、微信通知
scripts/inspect-ui.sh         本地排查：列出相关 Fenix / Android Components 源码位置
```

---

## 五、跟进上游

1. 改 `SOURCE_REF` 默认值（如 `FIREFOX_162_0_RELEASE`）
2. 提交触发构建。`mod/148` 通常不用动，因为注入依赖的是 148 的文件内容与当前源码里的锚点
3. 失败或效果缺失时：`source-audit.yml` / `scripts/inspect-ui.sh` 定位失效锚点
4. **`apply-classic-ui.sh` 的每处补丁在锚点缺失或不唯一时只打 `::warning::` 并跳过，不破坏源码，但对应效果会静默消失——构建日志必须逐条确认**
5. 编译通过不等于可用，还要在真机确认：经典地址栏与菜单排列、导航按钮行、主页头部、基础标签列表、私密标签锁、`arm64-v8a/libxul.so`

---

## 六、手动改 dex 调参的路子（应急）

手机上有装好的 APK 时，可以用 MT 管理器直接改 dex 验证数值，比重新打包快：

1. 搜 `setExpandedOffset`，命中的调用通常在 R8 合成类里
2. 类名形如 `Lorg/mozilla/fenix/components/menu/MenuFragment$$ExternalSyntheticLambda0;`
3. 常量结构：`:cond_XXX` 前是 `const/16 v7, 0x36`（Home），`:cond_XXX` 后是 `const/16 v7, 0x37`（else）；hex 就是 dp 值
4. 改完重签，验证满意后再写回 `apply-classic-ui.sh`

**菜单宽度 / 内缩（dex 直接改）**

1. 宽度：`Lorg/mozilla/fenix/components/menu/MenuDialogFragment;->calculateMenuSheetWidth()I` 和 `MenuFragment;->calculateMenuSheetWidth$1()I`，在 `.registers N` 之后插入 Home 分支，`return (dp * density).toInt()`；Home 用 `const v1, 0x43848000`（265.0f），网页继续走 dimen 300dp（`0x43960000`）
2. 网页内缩：新增类 `Lorg/mozilla/fenix/ext/ClassicMenuPad;`，方法 `apply(Ljava/lang/Object;Ljava/lang/Object;)V` 里判 `toString().equals("Browser")` 后 `setPadding(left, top, paddingRight + 28dp, bottom)`；在 `ToolbarKt$$ExternalSyntheticLambda0;->run()V` 的 `:pswitch_9d  #0xf` 分支开头插 6 行调用（`iget-object v5, f$1` → cast → `getArgs().accesspoint` → `iget-object v0, f$0` → `invoke-static {v0, v5}, ClassicMenuPad->apply`）
3. 坑：`run()` 是 `.registers 7`，**`p0` 落在 `v6`**；拿 `v6` 存临时值会覆盖 this，运行时报 `cannot access instance field f$0 from object of type Object`
4. 坑：常量一律用 `const vX, 0xXXXXXXXX`；`const/high16` 只写高 16 位，265.0f（`0x43848000`）这类低 16 位非 0 会报 `Low 16 bits must be zeroed out`
5. 常用 dp→float hex：28=`0x41E00000`、265=`0x43848000`、300=`0x43960000`、380=`0x43BE0000`
6. 扩展行下拉箭头内缩：`MainMenuKt;->NumberedChevronBadge(ILandroidx/compose/runtime/GapComposer;Z)V`（R8 把 ExtensionsMenuItem.kt 的顶层函数并到了 MainMenuKt），里面只有一处 `padding-qDBjuR0`，参数顺序是 **start, top, end, bottom**，改 **第 3 个** float（`{v0, v3, v3, v10, v3}`）；查 `0x40000000 # 2.0f` 就能定位
7. 下载蓝点：`AppStoreReducer;->reduce(AppState;AppAction;)AppState;` 里搜 `SupportedMenuNotifications$Downloads;->INSTANCE`，把 `SetsKt->plus` + `move-result-object v25` 换成构造 `LinkedHashSet` 副本（`new-instance` 后 `invoke-direct {lowReg, v4}, LinkedHashSet-><init>(Collection)` 再 `move-object/from16 v25, lowReg`）。**不能直接 `move-object/from16 v25, v4`**：`AppState.supportedMenuNotifications` 字段是 `LinkedHashSet`，塞 `Set` 会 VerifyError；`invoke-direct` 的参数必须是 v0–v15，所以要先落到低寄存器

---

## 七、边界

- 这是刻意的界面回退，不是完整应用层合并：Fenix 应用层、Android Components、middleware、浏览器状态与安全逻辑跟随上游
- 产物附带 `classic-ui-security-delta.txt`，只是路径级差异清单，**不构成安全审计**
- 仅 `arm64-v8a`
