#!/usr/bin/env python3
# ☀️ versionCode が main より小さくなっていないかを見る（Play は、一度上げた番号より小さい版を受け付けない）。
#
# 使い方: check-version.py <main の build.gradle.kts> <この変更の build.gradle.kts>
# 同じ番号は通す（版を上げない PR が大半のため）。直書きが 1 か所でない・整数でないときは失敗にする。
import re
import sys
from pathlib import Path


def version_code(path):
    # 行の先頭からの代入だけを拾う（コメントと versionNameSuffix などは拾わない）
    values = re.findall(r"^[ \t]*versionCode[ \t]*=[ \t]*(.+?)[ \t]*$", Path(path).read_text(encoding="utf-8"), re.MULTILINE)
    if len(values) != 1 or not re.fullmatch(r"[1-9][0-9]*", values[0]):
        sys.exit(f"versionCode が整数の直書き 1 か所ではない: {path}（{values}）")
    return int(values[0])


def main():
    if len(sys.argv) != 3:
        sys.exit("使い方: check-version.py <main の build.gradle.kts> <この変更の build.gradle.kts>")
    base, head = version_code(sys.argv[1]), version_code(sys.argv[2])
    if head < base:
        sys.exit(f"versionCode が main より小さい: main {base} → この変更 {head}")
    print(f"versionCode: main {base} → この変更 {head}")


if __name__ == "__main__":
    main()
