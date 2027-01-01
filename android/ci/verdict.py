#!/usr/bin/env python3
# ☀️ 各ジョブの結果をまとめ、全体の合否を決める（まとめのジョブ android-ci が呼ぶ）。
#
# 使い方: NEEDS='<GitHub の needs の JSON>' verdict.py
# 飛ばしを成功と数えるのは、端末のジョブで、かつ changes が「要らない」と決めたときだけ。中断は失敗と数える。
import json
import os
import sys

from report import publish, table

ALWAYS = ("changes", "static", "unit")
DEVICE = ("device-ui", "device-integration")


def main():
    needs = json.loads(os.environ["NEEDS"])
    not_needed = needs.get("changes", {}).get("outputs", {}).get("device") == "false"
    rows, failed = [], False
    for name in ALWAYS + DEVICE:
        result = needs.get(name, {}).get("result", "記録なし")
        excused = name in DEVICE and result == "skipped" and not_needed
        good = result == "success" or excused
        failed |= not good
        rows.append([name, result, "この変更では要らない" if excused else "成功" if good else "失敗と数える"])
    publish([f"## {'❌' if failed else '✅'} android-ci のまとめ", "", *table(["ジョブ", "結果", "判定"], rows)],
            os.environ.get("GITHUB_STEP_SUMMARY"))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
