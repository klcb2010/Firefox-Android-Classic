# mod/148 — Firefox 148 Classic UI

此目录保存 Firefox 148.0.2 经典界面的可重复注入逻辑。它不整体回退 Fenix app，也不回退 GeckoView 或浏览器状态层。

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

## 验证要求

注入完成后必须编译验证，并检查最终 APK/Release：

- 经典地址栏、菜单按钮排列和顶部/底部导航栏实际生效
- 主页头部和基础标签列表显示正常
- 私密标签锁、161 浏览器状态和新引擎功能未回退
- APK 包含 `arm64-v8a/libxul.so`

脚本注入成功不等于编译通过；只有构建和 Release 附件检查完成后，才能确认本次移植完成。