#!/usr/bin/env python3
"""删除 Gradle 文件里残留的 longfox 模块引用。

Firefox 161 新增了一个 `app/longfox` 模块（一个游戏彩蛋），148 没有它。
回滚 Fenix 应用层后必须同时移除 Gradle 里的引用，否则配置阶段会报
`.../longfox/build.gradle: No such file or directory`。
"""
import sys
from pathlib import Path


def main(paths):
    for path_str in paths:
        path = Path(path_str)
        if not path.is_file():
            continue
        source = path.read_text(encoding="utf-8")
        lines = source.splitlines(keepends=True)
        kept = [line for line in lines if "longfox" not in line]
        if len(kept) != len(lines):
            path.write_text("".join(kept), encoding="utf-8")
            print(f"  - removed longfox references: {path.name} ({len(lines) - len(kept)} line(s))")


if __name__ == "__main__":
    main(sys.argv[1:])
