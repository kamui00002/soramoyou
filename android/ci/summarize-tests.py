#!/usr/bin/env python3
# ☀️ テストの結果の XML を数え、要約の表を作る。1 つでも怪しければ失敗（終了コード 1）にする。
#
# 使い方: summarize-tests.py --title <題> [--summary <要約のファイル>]
#           [--stage <段階>=<success|failure|cancelled|skipped>]…
#           [--stages-file <段階の記録> --expect-stage <段階>…]
#           --group <名前>=<XML のあるフォルダ>…
#
# 失敗にするもの: 失敗したテスト・組ごとに実行が 0 件・読めない XML・件数の食い違い・成功していない段階。
# 端末のテストは、アプリの入れ込みに失敗しても Gradle が成功で終わることがあるので、0 件を必ず失敗にする。
# ビルドや端末の起動で止まったときは「テストの失敗」と書かず、止まった段階の名前を出す。
import argparse
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

from report import pair, publish, stopped_stage, table

LABELS = {"success": "成功", "failure": "失敗", "cancelled": "中断", "skipped": "流していない"}
MAX_FAILURES = 50
TEST_STAGES = ("接続先の確認", "テスト")  # テストそのものを流す段階。ここより前で止まれば、テストの失敗ではない
# 仮想端末のテストの結果では、テスト自身が「前提が無いので飛ばす」（JUnit の Assume）とした物も <failure> と書かれる
# （Gradle は成功と判定する）。例外の型で見分けて、失敗でなく飛ばしに数える。飛ばした名前は要約に出す
ASSUMPTIONS = ("org.junit.AssumptionViolatedException:", "org.junit.internal.AssumptionViolatedException:")


def reason(node):
    """失敗の理由の先頭。message が無ければ、本文の最初の空でない行。"""
    lines = [line.strip() for line in (node.text or "").splitlines() if line.strip()]
    return node.get("message") or (lines[0] if lines else "理由の記録が無い")


def read_group(folder):
    """フォルダの下の TEST-*.xml を読む。戻り値は (成功の数, 失敗の一覧, 飛ばしの一覧, 読み取りの問題)。"""
    passed, failures, skipped, problems = 0, [], [], []
    for path in sorted(Path(folder).rglob("TEST-*.xml")):
        try:
            root = ET.parse(path).getroot()
        except (ET.ParseError, OSError) as error:
            problems.append(f"読めない XML: {path.name}（{error}）")
            continue
        suites = list(root.iter("testsuite"))
        if not suites:
            problems.append(f"テストの結果ではない XML: {path.name}（{root.tag}）")
        for suite in suites:
            cases = suite.findall("testcase")
            if suite.get("tests") != str(len(cases)):
                problems.append(f"件数が合わない: {path.name}（記録 {suite.get('tests')}・実際 {len(cases)}）")
            for case in cases:
                name = f"{case.get('classname')}.{case.get('name')}"
                bad = case.find("failure") if case.find("failure") is not None else case.find("error")
                if bad is not None and (bad.text or "").lstrip().startswith(ASSUMPTIONS):
                    skipped.append(name)
                elif bad is not None:
                    failures.append((name, reason(bad)))
                elif case.find("skipped") is not None:
                    skipped.append(name)
                else:
                    passed += 1
    return passed, failures, skipped, problems


def read_stages(args):
    """段階を順に並べる。記録に無い段階は、最初の 1 つを失敗、その後ろを「流していない」とする。"""
    stages = list(args.stage)
    if args.stages_file:
        recorded = {}
        if args.stages_file.exists():
            for line in args.stages_file.read_text(encoding="utf-8").splitlines():
                name, _, result = line.partition("\t")
                recorded[name] = result
        for name in args.expect_stage:
            stopped = any(result != "success" for _, result in stages)
            stages.append((name, recorded.get(name, "skipped" if stopped else "failure")))
    return stages


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--title", required=True)
    parser.add_argument("--summary")
    parser.add_argument("--stage", type=pair, action="append", default=[])
    parser.add_argument("--stages-file", type=Path)
    parser.add_argument("--expect-stage", action="append", default=[])
    parser.add_argument("--group", type=pair, action="append", required=True)
    args = parser.parse_args()

    stages = read_stages(args)
    stopped = stopped_stage(stages)
    rows, failures, skipped, problems, empty = [], [], [], [], []
    for name, folder in args.group:
        passed, group_failures, group_skipped, group_problems = read_group(folder)
        rows.append([name, passed, len(group_failures), len(group_skipped)])
        failures += group_failures
        skipped += group_skipped
        problems += [f"{name}: {problem}" for problem in group_problems]
        if passed + len(group_failures) == 0 and not group_problems:
            empty.append(f"{name}: 実行したテストが 0 件")
    # 途中で止まったときの 0 件は、結果でしかないことが多い。原因でありうるのは、テストの段階で止まり、
    # 失敗の記録も無いときの最初の組だけ（後ろの組は、流していないので 0 件）
    if stopped is None:
        problems += empty
    elif stopped in TEST_STAGES and not failures:
        problems += empty[:1]

    failed = bool(stopped or failures or problems)
    lines = [f"## {'❌' if failed else '✅'} {args.title}", ""]
    # テストが失敗していれば、段階の失敗はその結果なので、名前と理由の表を先に見てもらう
    if stopped and not failures:
        note = "失敗したテストの記録が無い。0 件か、途中で異常終了した見込み" if stopped in TEST_STAGES else "テストの失敗ではない"
        lines += [f"**止まった段階: {stopped}**（{note}。この段階のログを見る）", ""]
    if stages:
        lines += table(["段階", "結果"], [[name, LABELS.get(result, result or "不明")] for name, result in stages]) + [""]
    lines += table(["組", "成功", "失敗", "飛ばし"], rows)
    if problems:
        lines += ["", "**結果の問題**", "", *[f"- {line}" for line in problems]]
    if failures:
        lines += ["", "**失敗したテスト**", "", *table(["テスト", "理由の先頭"], failures[:MAX_FAILURES])]
        if len(failures) > MAX_FAILURES:
            lines += ["", f"ほか {len(failures) - MAX_FAILURES} 件（保存した報告書を見る）"]
    if skipped:
        lines += ["", f"**飛ばしたテスト {len(skipped)} 件**", "", *[f"- {name}" for name in skipped[:MAX_FAILURES]]]
    publish(lines, args.summary)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
