# mod/148 — Firefox 148 Classic UI

此目录保存 Firefox 148.0.2 经典界面的可重复注入逻辑。它不整体回退 Fenix app，也不回退 GeckoView 或浏览器状态层。

## 目录内脚本

| 文件 | 作用 |
|---|---|
| `apply.sh` | 入口。取基准 tag 的 SHA → 调用 `apply-classic-ui.sh` → 调用 `apply-miui-strictmode.sh` → 完整性校验 |
| `apply-classic-ui.sh` | 从 148 取回界面文件并做 148→161 适配，再施加菜单/主页/工具栏/标签页/图标等补丁，同时改写 `Settings.kt` 的九项默认值 |
| `apply-miui-strictmode.sh` | 只忽略小米 `TurboSchedMonitorImpl` 触发的 `DiskReadViolation` |
| `strip_previews.py` | 删除 `@Preview` 函数与 `org.mozilla.fenix.theme.Theme/ThemeProvider` 导入（161 已移除这些预览辅助类型） |
| `README.md` | 本文件 |

## 当前回移的界面代码

从固定 tag `FIREFOX_148_0_2_RELEASE` 取回并注入：

- 浏览器地址栏显示态：`BrowserDisplayToolbar`、`FullDisplayToolbar`、`MinimalDisplayToolbar`、`Origin`
- 工具栏按钮和菜单弹出：`ActionContainer`、`ActionButton`、`SearchSelector`、`TabCounter`、`PopupToMenuItemsMapper`
- 顶部/底部导航栏：`NavigationBar`
- 主页外观：`HomepageHeader`、`SearchBar`
- 标签列表基础条目：`BasicTabListItem`

为兼容 Firefox 161 的调用接口，注入脚本会对新版 `BrowserToolbar` 包装层、`NavigationBar` 参数和主页头部参数做窄范围适配；161 新增的短暂动画按钮会保留为普通图标按钮。

## 保留的 Firefox 161 能力

- GeckoView、引擎和 ARM64 原生库
- BrowserToolbarStore、middleware、浏览器状态和功能控制器
- 161 的标签管理状态、私密标签锁和安全逻辑
- Fenix Gradle 配置与其余应用层功能

兼容默认值会关闭 tab groups 相关入口，避免新版分组界面覆盖经典标签体验。标签管理主体仍使用 161 的状态/页面实现，并非把 148 整套 tab tray 回退。

## 更新方式

在完整的 Mozilla Firefox Git 源码检出目录中执行：

```bash
mod/148/apply.sh mozilla-central FIREFOX_148_0_2_RELEASE
```

`apply.sh` 会取回固定 148 tag 的 commit SHA，再由 `apply-classic-ui.sh` 使用 `git show` 注入指定文件。每次上游更新都重新执行该注入，不需要把 148 的整份源码复制进本仓库。

注入结束后 `apply.sh` 会强制校验，不满足即失败：

1. `mobile/android/fenix/settings.gradle` 与 `build.gradle` 的 sha256 未变
2. `mobile/android/geckoview` 工作树干净
3. `mobile/android/android-components` 仅允许修改 `components/compose/browser-toolbar/` 下的显示组件

`apply-classic-ui.sh` 的每处补丁在锚点缺失或不唯一时只输出 `::warning::` 并跳过，不会破坏源码，但对应效果会静默消失——构建日志需要逐条确认没有 warning。

## 验证要求

注入完成后必须编译验证，并检查最终 APK/Release：

- 经典地址栏、菜单按钮排列和导航按钮行实际生效
- 主页头部和基础标签列表显示正常
- 私密标签锁、161 浏览器状态和新引擎功能未回退
- APK 包含 `arm64-v8a/libxul.so`

脚本注入成功不等于编译通过；只有构建和 Release 附件检查完成后，才能确认本次移植完成。
