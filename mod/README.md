# Versioned mods

本仓库的 Firefox 定制功能按目标上游版本分目录保存，避免把魔改代码直接混进 Mozilla 源码：

- `148/`：Firefox 148.0.2 经典 Android UI 注入模块。

更新 Firefox 上游时，先检出新的 Firefox 源码，再运行对应版本的 mod 注入脚本。构建输出统一使用 `Firefox-Android-Classic-<主版本号>.apk` 命名。

新增其他版本的定制时，单独建立对应目录，不覆盖已有 mod。
