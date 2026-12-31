#!/usr/bin/env python3
# ☀️ CI で prodDebug を組むための、形だけの google-services.json を作る（本番の Firebase には繋がらない）。
#
# 使い方: make-placeholder-google-services.py <作る場所> [--source <もとにする検証用の設定>]
#
# 検証用の変種の設定（demo-soramoyou。Git で管理している）を写し、パッケージ名だけを本番向けの変種の名前に替える。
# 作る場所に既にファイルがあれば、上書きせずに止まる（手元の本物の設定を消さないため）。
import argparse
import json
import sys
from pathlib import Path

ANDROID = Path(__file__).resolve().parents[1]
PACKAGE = "com.yoshidometoru.soramoyou"


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("output", type=Path)
    parser.add_argument("--source", type=Path, default=ANDROID / "app/src/emulator/google-services.json")
    args = parser.parse_args()

    config = json.loads(args.source.read_text(encoding="utf-8"))
    project = config["project_info"]["project_id"]
    if not project.startswith("demo-"):
        sys.exit(f"もとの設定のプロジェクトが demo- で始まらない: {args.source}")
    clients = config["client"]
    if len(clients) != 1:
        sys.exit(f"もとの設定の client が 1 つでない: {len(clients)}")
    clients[0]["client_info"]["android_client_info"]["package_name"] = PACKAGE

    try:
        # "x" は、ファイルが既にあると失敗する開き方（確かめてから書く間のすき間も無い）
        with args.output.open("x", encoding="utf-8") as file:
            json.dump(config, file, indent=2)
    except FileExistsError:
        sys.exit(f"既にファイルがあるので作らない: {args.output}")
    print(f"形だけの設定を作った: {args.output}（{project}・{PACKAGE}）")


if __name__ == "__main__":
    main()
