# ☀️ 要約（GitHub の実行の画面に出る表）を書くための共通の部品
import argparse
import re

LIMIT = 300


def pair(text):
    """`名前=値` の引数を分ける。"""
    name, separator, value = text.partition("=")
    if not (name and separator and value):
        raise argparse.ArgumentTypeError(f"名前=値 の形ではない: {text}")
    return name, value


def stopped_stage(stages):
    """最初に成功しなかった段階の名前。流れてもいなければ、その前の準備で止まっている。無ければ None。"""
    for name, result in stages:
        if result != "success":
            return f"準備（{name}の前）" if result == "skipped" else name
    return None


def cell(text):
    """表の 1 マスに入れられる形にする。改行・`|`・HTML の印を逃がし、長い文は切る。"""
    text = re.sub(r"\s+", " ", str(text)).strip()
    if len(text) > LIMIT:
        text = text[:LIMIT] + "…"
    for before, after in (("&", "&amp;"), ("<", "&lt;"), (">", "&gt;"), ("|", "\\|"), ("`", "&#96;")):
        text = text.replace(before, after)
    return text


def table(header, rows):
    """見出しと行から、Markdown の表の行を作る。"""
    lines = [header, ["---"] * len(header), *rows]
    return ["| " + " | ".join(map(cell, line)) + " |" for line in lines]


def publish(lines, summary):
    """要約のファイルに書き足し、同じ中身をログにも出す。"""
    text = "\n".join(lines) + "\n\n"
    print(text)
    if summary:
        with open(summary, "a", encoding="utf-8") as file:
            file.write(text)
