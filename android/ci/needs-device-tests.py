#!/usr/bin/env python3
# ☀️ 変わったファイルの一覧から、仮想端末のテストが要るかを決めて true / false を出す。
#
# 使い方: git diff --name-only --no-renames -z <前> <後> | needs-device-tests.py
# 一覧が空（読めなかった見込み）のときは、流す側（true）に倒す。
import sys

PREFIXES = ("android/",)
FILES = {"firestore.rules", "storage.rules", "firebase.json", ".github/workflows/android-ci.yml"}


def main():
    # -z で受けるのは、日本語の名前を git が引用符と番号に変えるのを避けるため
    paths = [path for path in sys.stdin.buffer.read().decode("utf-8", "surrogateescape").split("\0") if path]
    needed = not paths or any(path in FILES or path.startswith(PREFIXES) for path in paths)
    print("true" if needed else "false")


if __name__ == "__main__":
    main()
