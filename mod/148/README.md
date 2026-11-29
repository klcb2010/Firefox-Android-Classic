# mod/148 — Firefox 148 Classic UI

此目录保存 Firefox 148.0.2 经典界面的注入逻辑，与当前 Firefox 引擎源码分离。

## 文件

- `apply.sh`：将 148.0.2 的 Fenix 应用层经典界面注入当前 Firefox 源码。
- `apply-classic-ui.sh`：关闭新版 Composable Toolbar、Menu Redesign 和 Tab Management 增强功能。

## 更新方式

更新 Firefox 源码时，只需检出新的 Mozilla Firefox 稳定版本，再执行：

```bash
mod/148/apply.sh mozilla-central FIREFOX_148_0_2_RELEASE
```

注入只替换 Fenix app 层源码及其对应 Nimbus / Glean 定义，保留当前 GeckoView、Android Components 和 Gradle 构建配置。当前 Fenix app 层与新版本 API 的兼容性仍须通过编译验证。

148.0.2 的 Fenix app 源码在注入时从 Mozilla 官方仓库按固定 tag 获取，不复制进本项目仓库；本目录保留的是可重复执行的 mod 注入逻辑。
