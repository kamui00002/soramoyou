#!/usr/bin/env python3
# ☀️ Android lint の XML を数え、要約の表を作る。エラーが 1 件でもあるか、報告が読めなければ失敗にする。
# 警告は件数だけを出す（失敗にしない）。
#
# 使い方: summarize-lint.py <lint-results-….xml> [--summary <要約のファイル>]
import argparse
import sys
import xml.etree.ElementTree as ET
from collections import Counter
from pathlib import Path

from report import publish, table

MAX_ERRORS = 50


def place(issue):
    location = issue.find("location")
    if location is None:
        return "場所の記録なし"
    path = location.get("file", "")
    path = path.split("/android/", 1)[-1]  # ランナーの置き場の部分を落とす
    return f"{path}:{location.get('line', '-')}"


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("report", type=Path)
    parser.add_argument("--summary")
    args = parser.parse_args()

    try:
        root = ET.parse(args.report).getroot()
        if root.tag != "issues":
            raise ValueError(f"lint の報告ではない（{root.tag}）")
    except (ET.ParseError, OSError, ValueError) as error:
        publish(["## ❌ Android lint", "", f"報告を読めない: {error}"], args.summary)
        return 1

    issues = root.findall("issue")
    errors = [issue for issue in issues if issue.get("severity") in ("Error", "Fatal")]
    warnings = Counter(issue.get("id") for issue in issues if issue.get("severity") == "Warning")
    lines = [f"## {'❌' if errors else '✅'} Android lint", "", f"エラー {len(errors)} 件・警告 {sum(warnings.values())} 件"]
    if errors:
        lines += ["", *table(["種類", "場所", "内容"],
                             [[issue.get("id"), place(issue), issue.get("message")] for issue in errors[:MAX_ERRORS]])]
    if warnings:
        lines += ["", *table(["警告の種類", "件数"], warnings.most_common())]
    publish(lines, args.summary)
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
