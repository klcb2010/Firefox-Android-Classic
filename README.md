# Firefox-Android-Classic

拿 Firefox 161 的源码，把界面回移成 Firefox 148.0.2 的经典 Android 外观。

引擎不降级：GeckoView、浏览器状态层与中间件、ARM64 原生库、161 的私密标签锁与安全逻辑全部原样保留，只重建界面层（工具栏、菜单、主页、标签页）。另外补了中文语言包、一套启动图标，以及针对小米 MIUI 的 StrictMode 兼容补丁。

本仓库只有 mod 与构建流水线，不含 Mozilla 源码；源码在构建时拉取。

---

## 产物

| 项 | 值 |
|---|---|
| 命名 | `Firefox-Android-Classic-<主版本>.<构建号>.apk` |
| 包名 | `org.mozilla.firefox`（官方包名） |
| ABI | `arm64-v8a`（单 split） |
| 版本号 | `161.100` 起，之后每次构建 +1（`161.101`…），主版本跟随上游 |
| 签名 | 固定 keystore，经 workflow secrets 注入；SHA-256 `a6e30ab2dfa89b2f0d7e378e330e46e65db22d90fd05effd416e59976d72cc2b` |
| 体积 | 约 129 MB（含多语言 `omni.ja`） |

签名与官方版不同，**首次安装需先卸载官方版**；之后本仓库的版本之间可覆盖升级。

---

## 改动清单

全部改动通过 `mod/148/` 在构建前注入到检出的 Mozilla 源码里，不提交 Mozilla 源码本身。

### 1. 界面回移（`mod/148/apply-classic-ui.sh`）

从固定 tag `FIREFOX_148_0_2_RELEASE` 取回以下文件，并按 161 的 API 做窄范围适配：

- 地址栏显示态：`BrowserDisplayToolbar`、`FullDisplayToolbar`、`MinimalDisplayToolbar`、`Origin`
- 工具栏按钮与弹层：`ActionContainer`、`ActionButton`、`SearchSelector`、`TabCounter`、`PopupToMenuItemsMapper`
- 导航栏：`NavigationBar`
- 主页：`HomepageHeader`、`SearchBar`
- 标签列表条目：`BasicTabListItem`

适配点集中在三处 API 变化：`SharedTransitionScope.ResizeMode.ScaleToBounds` 已移除、`AcornColors.ripple` 已移除、`currentWindowAdaptiveInfo()` 在 161 被标记为 error（改用 `LocalConfiguration` 取宽度）。`@Preview` 函数与 `org.mozilla.fenix.theme.Theme/ThemeProvider` 预览辅助类型一并剥离（`strip_previews.py`，不参与产物）。

### 2. 功能开关默认值（`Settings.kt`）

九个开关改为经典形态，用户侧无需手动设置：

`shouldUseBottomToolbar=false`、`shouldUseExpandedToolbar=false`、`isTabStripEnabled=false`、`shouldUseBottomTabStrip=false`、`tabGroupsStripEnabled=false`、`tabGroupsEnabled=false`、`showTabGroupsInMenu=false`、`tabManagerOpeningAnimationEnabled=false`、`shouldShowMenuBanner=false`

### 3. 菜单

- 入口切回 148 的 `MenuDialogFragment`，内容从 2x2 宫格恢复为纵向列表（历史/书签/下载/密码 图标左、文字右）
- 浮层：窄卡片、贴右、贴顶展开（`fitToContents=false`、全屏 maxHeight），顶部拖拽横条移除，顶部圆角改直角，条目背景统一为一块大底 + 细分割线
- 宽度与内边距：dimen 收窄，右侧留白 24dp，条目内边距 16→24dp
- 「更多」分组默认展开；扩展行隐藏安装数量计数、保留展开箭头
- 恢复「退出 Firefox」，并不受 `showQuitMenu` 开关与用户自定义布局影响
- 删除：翻译页面、反馈网站问题、在应用中打开、添加到主屏幕、打印、另存为 PDF、保存到收藏集
- 标签页菜单只保留「关闭所有标签页」，并从标签页工具栏移到顶部三点菜单

### 4. 主页

- 整个 `HomepageHeader` 不渲染（Logo、wordmark、隐私按钮、故事按钮全部去掉）
- 快捷方式：「快捷方式 / 显示全部」标题行去掉、钉子图标去掉、上限 12 个、默认展开、不显示添加占位、整体下移 16dp 避开壁纸顶部亮区
- 壁纸源硬编码：官方由 Taskcluster 注入 `.wallpaper_url`，开源构建缺该文件，直接改写 `app/build.gradle` 的 `WALLPAPER_URL` 为 `https://assets.mozilla.net/mobile-wallpapers/android`

### 5. 工具栏

- 地址栏左侧「搜索或输入网址」占位文字去掉
- 地址栏右侧第一个按钮固定为主页
- 导航按钮行固定 64dp、间距 6dp、靠左紧凑，不再均分铺满；不显示底部导航栏
- 阅读模式图标、安全图标的蓝点高亮不显示
- ETP 面板未拦截跟踪器时，整个状态胶囊（盾牌图标 + 文字）不渲染
- 标签页概览底部「您已受保护」卡片去掉（不挂载 `TrackersBlockedFeature`）

### 6. 启动图标

- 前景图标 12 个变体 + 默认图标统一改为紫色渐变（`#FF3FE1B0 → #FF00B3F4 → #FF5561E9 → #FF7542E5`），渐变坐标取自 `mod/icon/`
- release 变体用 Nightly 的紫色狐狸 vector + 透明背景，写入 `app/src/release/res` overlay 并删除其中的紫底 raster（res overlay 优先级高于 main，raster webp 又优先于 anydpi adaptive icon）

### 7. MIUI 兼容（`mod/148/apply-miui-strictmode.sh`）

小米/红米上 `DiskReadViolation` 由 MIUI 自己的 `TurboSchedMonitorImpl` 触发而导致 StrictMode 崩，只对该类名的违规做忽略，不影响其它 StrictMode 规则。

### 8. 中文语言包

Firefox 的 artifact build 产出的 `omni.ja` 只有 en-US，扩展的 i18n 会显示英文。构建在 APK 打包后，从 Mozilla 官方 multi-locale APK 提取含 99 种语言的 `assets/omni.ja`（约 15.5 MB）整条替换，再 zipalign 重签。`omni.ja` 经 optimizejars 处理，标准 zip 工具改不了单条目，只能整文件替换。

---

## 构建流水线（`.github/workflows/build-classic-debug.yml`）

触发：`main` 分支上 `mod/148/**`（`*.md` 除外）或 workflow 文件本身有提交时自动触发（改说明文档不会产出新版本）；也可手动 dispatch（可指定 `source_ref`、`classic_ref`、`version_name`）。

步骤：

1. 校验 keystore（base64 解码、magic、能否 `keytool` 打开、私钥条目），缺失则降级 debug 签名
2. 计算版本号：从 `SOURCE_REF` 解析主版本，取已有 tag 里最大构建号 +1（无则 `.<主版本>.100`）
3. 缓存 Mozilla 源码树（key 含 `SOURCE_REF`）与 Android 构建依赖（SDK/NDK/JDK/gradle caches）
4. `mod/148/apply.sh` 注入；注入后做完整性校验：Fenix 的 `settings.gradle` / `build.gradle` 指纹必须不变、`geckoview` 工作树必须干净、Android Components 只允许改 `compose/browser-toolbar` 下的显示组件，否则构建直接失败
5. `./mach build` 出 GeckoView（3 次重试）；`gradlew assembleRelease` 出 arm64-v8a split，R8 优化 + 跳 lint，失败按「不跳 lint → 关闭优化」逐级兜底
6. 校验 APK 含 `lib/arm64-v8a/libxul.so` 与 `libmozglue.so`，否则禁止发布；dex 数 > 4 视为 R8 未生效并警告
7. 注入多语言 `omni.ja` → zipalign `-f 4` → `apksigner` 签名（V1/V2/V3）
8. 清理同名旧 tag/release（避免 `action-gh-release` 403）→ 发布 → 显式 dispatch 微信通知
9. 清理 `objdir-frontend` 与中间产物，保留源码缓存

定时任务：`check-upstream.yml` 检测 Mozilla 新版本；`source-audit.yml` 检查 mod 脚本锚点是否仍能命中。

---

## 目录

```
mod/
  148/                        经典界面注入（按上游版本分目录）
    apply.sh                  入口：取 148 基准 SHA，调用下面两个脚本，做完整性校验
    apply-classic-ui.sh       界面回移 + 菜单/主页/工具栏/图标等全部界面补丁
    apply-miui-strictmode.sh  MIUI StrictMode 忽略规则
    strip_previews.py         剥离 @Preview 与预览辅助类型
    README.md                 该模块的详细说明
  icon/                       紫色渐变图标的参考资源
  scripts/
    drop-stale-release.sh     发布前清理同名 tag/release
    notify-release.sh         触发微信通知 workflow
.github/workflows/            构建、上游检测、锚点审计、微信通知
scripts/inspect-ui.sh         本地排查用：列出相关 Fenix / Android Components 源码位置
```

---

## 更新上游版本

1. 改 `build-classic-debug.yml` 里 `SOURCE_REF` 的默认值（如 `FIREFOX_162_0_RELEASE`）
2. 直接提交触发构建；`mod/148` 不需要改动，除非 148 的文件在新版里锚点对不上
3. 构建失败时先跑 `source-audit.yml` 与 `inspect-ui.sh` 定位失效锚点，`apply-classic-ui.sh` 的补丁都是「找不到锚点 → 打 warning 跳过」，不会把源码改坏，但会静默丢掉对应效果
4. 编译通过后按 `mod/148/README.md` 的验证清单在真机确认效果

---

## 边界

- 这是刻意的界面回退，不是完整的应用层合并。构建产物附带 `classic-ui-security-delta.txt`，列出与上游的路径差异，供人工复核，**不构成安全审计**
- 不回退 GeckoView、Android Components、middleware 与浏览器状态层；安全修复跟随上游
- 只出 `arm64-v8a`，不提供 32 位与 x86
