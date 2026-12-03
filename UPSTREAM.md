# Firefox-Android-Classic — 上游说明

本文只讲「与 Mozilla 上游的关系、如何跟进新版本、兼容性边界」。仓库整体与改动清单见 [README.md](README.md)。

## 上游

| 项 | 值 |
|---|---|
| Mozilla 源码 | https://github.com/mozilla-firefox/firefox |
| 当前源码 ref | `FIREFOX_161_0_RELEASE`（`build-classic-debug.yml` 的 `SOURCE_REF`） |
| 经典界面基准 | Firefox for Android 148.0.2（`FIREFOX_148_0_2_RELEASE`） |
| 构建系统 | 与源码 ref 同一版本的 Fenix Gradle 工程 |

Mozilla 源码在构建时拉取到 runner 的 `mozilla-central/`，并按 `SOURCE_REF` 缓存，不进入本仓库。

## 版本化 mod 布局

所有定制放在 `mod/<上游主版本>/`，当前只有 `148/`：

| 文件 | 作用 |
|---|---|
| `apply.sh` | 入口。取基准 tag 的 commit SHA，依次调用下面两个脚本，最后做完整性校验 |
| `apply-classic-ui.sh` | 界面回移（工具栏/菜单/主页/标签页/图标）与功能开关默认值 |
| `apply-miui-strictmode.sh` | 只对小米 `TurboSchedMonitorImpl` 触发的 `DiskReadViolation` 做忽略 |
| `strip_previews.py` | 剥离 `@Preview` 与 `org.mozilla.fenix.theme` 预览辅助类型（161 已移除） |
| `README.md` | 该模块的注入清单与真机验证要求 |

注入方式：`apply-classic-ui.sh` 用 `git show <148 SHA>:<path>` 把 148 的文件写进当前源码树，再用 Python 做锚点替换，不复制 148 的整份源码。因此新增界面改动时，改的是补丁脚本，不是文件副本。

`apply.sh` 在注入后强制校验三件事，任一不满足即失败：

1. `mobile/android/fenix/settings.gradle` 与 `build.gradle` 的 sha256 不变
2. `mobile/android/geckoview` 工作树干净
3. `mobile/android/android-components` 只允许改 `components/compose/browser-toolbar/...` 下的显示组件（`FullDisplayToolbar`、`MinimalDisplayToolbar`、`ActionButton`、`SearchSelector`、`TabCounter`、`PopupToMenuItemsMapper`、`Origin`）

这也是「只回移界面、不动引擎」这条约束的实际执行点。

## 构建与命名

workflow：`.github/workflows/build-classic-debug.yml`，`main` 分支上 `mod/148/**`（`*.md` 除外）或该 workflow 文件有提交时自动触发，也可手动 dispatch。改动说明文档不会产出新版本。

输出命名：`Firefox-Android-Classic-<主版本>.<构建号>.apk`

版本号由 `Resolve version name` 计算：

- 主版本取自 `SOURCE_REF`（`FIREFOX_161_0_RELEASE` → `161`）
- 构建号取仓库已有 `Firefox-Android-Classic-<主版本>.*` tag 里的最大值 +1
- 该主版本第一次构建为 `.<主版本>.100`；已有构建号小于 100 时重置为 100，否则 `+1`
- 手动 dispatch 时可用 `version_name` 直接指定

例：161 的第 9 次成功构建为 `161.108`。

流水线其余约定：

- keystore 由 secrets 注入并校验（base64 解码、magic、`keytool` 能否读、是否含私钥条目），缺失则降级为 debug 签名
- `./mach build` 出 GeckoView（3 次重试），`gradlew assembleRelease` 出 arm64-v8a split；R8 失败按「不跳 lint → 关闭优化」逐级兜底
- 发布前校验 `lib/arm64-v8a/libxul.so` 与 `libmozglue.so` 存在；dex 数 > 4 视为 R8 未生效并警告，仍会发布
- APK 打包后注入官方 multi-locale `omni.ja`（中文等 99 种语言），再 zipalign `-f 4`、`apksigner` 签名
- 发布前清理同名旧 tag/release，发布成功后显式 dispatch `notify-release.yml` 推送微信通知

## 跟进新上游

1. 改 `SOURCE_REF` 默认值（或手动 dispatch 时传 `source_ref`），例如 `FIREFOX_162_0_RELEASE`
2. 提交触发构建。`mod/148` 通常无需改动，因为注入依赖的是 148 的文件内容与当前源码里的锚点
3. 构建失败或效果缺失时：
   - `source-audit.yml` / `scripts/inspect-ui.sh` 定位失效锚点
   - `apply-classic-ui.sh` 的每处补丁都是「锚点不唯一或缺失 → 打 `::warning::` 并跳过」，不会破坏源码，但对应效果会静默消失，日志需逐条确认
4. 编译通过后在真机按 `mod/148/README.md` 的清单确认：经典地址栏与菜单排列、导航按钮行、主页头部、基础标签列表、私密标签锁、`arm64-v8a/libxul.so`
5. 新的上游主版本若需要不同界面策略，新建 `mod/<新版本>/`，不覆盖 `148/`

缓存注意：源码缓存 key 含 `SOURCE_REF`，换版本会自动冷启动一次；Android 依赖缓存 key 含 `SOURCE_REF` 与 `CLASSIC_REF`，通常可复用。

## 兼容性与安全边界

- 这是刻意的界面回退，不是完整的应用层合并：Fenix 应用层、Android Components、middleware、浏览器状态与安全逻辑保持当前上游版本
- 构建产物附带 `classic-ui-security-delta.txt`（`workflow` 的 Collect APKs 步骤生成并随 release 上传），列出 Fenix 与 Android Components 的路径级差异。**它是启发式差异清单，不是安全审计**
- 编译成功是判断「新版上游可用」的必要条件，但不是充分条件；真机效果与 Release 附件必须一并核对
- 仅提供 `arm64-v8a`，不构建 32 位与 x86
- 已知环境依赖：标准 16 GB GitHub runner 上 Gradle 用默认堆即可。把 `org.gradle.jvmargs` 调到 `-Xmx10g` 会引发 swap，R8 耗时从约 7.5 分钟恶化到 16–27 分钟，甚至 runner 被回收
