# Versioned mods

本仓库的 Firefox 定制功能按目标上游版本分目录保存，避免把魔改代码直接混进 Mozilla 源码：

- `148/`：Firefox 148.0.2 经典 Android UI 注入模块（界面回移 + 功能开关默认值 + 图标 + MIUI StrictMode 兼容）。

更新 Firefox 上游时，改 `SOURCE_REF` 后由构建流水线自动检出源码并运行对应版本的 mod 注入脚本，不需要手动准备源码目录。

构建输出命名：`Firefox-Android-Classic-<主版本>.<构建号>.apk`，例如 `Firefox-Android-Classic-161.108.apk`（见 [UPSTREAM.md](../UPSTREAM.md) 的版本号规则）。

新增其他版本的定制时，单独建立对应目录，不覆盖已有 mod。
