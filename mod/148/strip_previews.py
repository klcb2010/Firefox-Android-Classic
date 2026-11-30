#!/usr/bin/env python3
"""删除 Kotlin 源文件里所有 @Preview 函数及其 org.mozilla.fenix.theme 预览类型导入。

Firefox 161 移除了 org.mozilla.fenix.theme.Theme / ThemeProvider 这两个
@PreviewParameter 辅助类型并且把它们标记为不可用，而 148 的 UI 文件在预览函数里
引用它们。预览代码不参与 APK 产物，因此直接移除预览函数与对应导入。
"""
import sys
from pathlib import Path

THEME_IMPORTS = (
    "import org.mozilla.fenix.theme.Theme\n",
    "import org.mozilla.fenix.theme.ThemeProvider\n",
)


def strip_preview_functions(source: str) -> str:
    while True:
        start = source.find("@Preview")
        if start < 0:
            return source
        brace = source.find("{", start)
        if brace < 0:
            return source
        depth = 0
        index = brace
        while index < len(source):
            char = source[index]
            if char == "{":
                depth += 1
            elif char == "}":
                depth -= 1
                if depth == 0:
                    break
            index += 1
        if index >= len(source):
            return source
        end = index + 1
        if end < len(source) and source[end] == "\n":
            end += 1
        source = source[:start] + source[end:]


def main(paths):
    for path_str in paths:
        path = Path(path_str)
        if not path.is_file():
            continue
        source = path.read_text(encoding="utf-8")
        updated = strip_preview_functions(source)
        for unused in THEME_IMPORTS:
            if updated.count(unused) == 1:
                updated = updated.replace(unused, "", 1)
        if updated != source:
            # 删除预览后文件尾部可能留下多余空行，git diff --check 会拒绝。
            updated = updated.rstrip("\n") + "\n"
            path.write_text(updated, encoding="utf-8")
            print(f"  - previews stripped: {path.name}")


if __name__ == "__main__":
    main(sys.argv[1:])
