#!/bin/bash
# ☀️ Firebase Emulator を起動し、使えるようになってから命令を流し、最後に必ず止める。
#
# 使い方: with-firebase-emulators.sh <命令> [引数…]
# 起動は今ある android/tools/start-firebase-emulators.sh に任せる（demo- のプロジェクト・rules の写し）。
# 終了コード: 流した命令のもの。Firebase Emulator が起動しなかったときは 70（命令は流さない）。
#
# 環境変数（既定のままでよい。試験で差し替える）:
#   FIREBASE_START_SCRIPT・FIREBASE_PORTS・FIREBASE_WAIT_SECONDS・FIREBASE_LOG
#   STAGES_FILE … あれば、段階の結果を「名前<TAB>結果」で書き足す（summarize-tests.py が読む）
set -euo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
START=${FIREBASE_START_SCRIPT:-$HERE/../tools/start-firebase-emulators.sh}
PORTS=${FIREBASE_PORTS:-9099 8080 9199}   # Auth・Firestore・Storage
WAIT=${FIREBASE_WAIT_SECONDS:-90}
LOG=${FIREBASE_LOG:-${TMPDIR:-/tmp}/firebase-emulators.log}

[ $# -gt 0 ] || { echo "使い方: with-firebase-emulators.sh <命令> [引数…]" >&2; exit 64; }

stage() { [ -z "${STAGES_FILE:-}" ] || printf '%s\t%s\n' "Firebase Emulator の起動" "$1" >> "$STAGES_FILE"; }
is_open() { (exec 3<> "/dev/tcp/127.0.0.1/$1") 2> /dev/null; }
start_failed() {
  stage failure
  echo "Firebase Emulator の起動の失敗: $1" >&2
  if [ -s "$LOG" ]; then echo "--- 起動のログの終わり ---" >&2; tail -n 40 "$LOG" >&2; fi
  exit 70
}

: > "$LOG"
# 先に別の何かがポートを使っていると、それを Firebase Emulator と取り違えるので、始める前に見る
for port in $PORTS; do
  if is_open "$port"; then start_failed "ポート $port は既に使われている"; fi
done

# 台本の子（firebase と Java）まで止められるよう、1 つのプロセスの組にする
set -m
"$START" > "$LOG" 2>&1 &
EMULATORS=$!
set +m

stop() {
  local signal
  for signal in INT TERM KILL; do
    kill -0 -- "-$EMULATORS" 2> /dev/null || return 0
    kill -s "$signal" -- "-$EMULATORS" 2> /dev/null || return 0
    for _ in $(seq 1 40); do
      kill -0 -- "-$EMULATORS" 2> /dev/null || return 0
      sleep 0.5
    done
  done
}
trap stop EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

deadline=$((SECONDS + WAIT))
for port in $PORTS; do
  until is_open "$port"; do
    kill -0 "$EMULATORS" 2> /dev/null || start_failed "起動の台本が途中で終わった"
    [ "$SECONDS" -lt "$deadline" ] || start_failed "${WAIT} 秒待ってもポート $port が開かない"
    sleep 0.5
  done
done
stage success
echo "Firebase Emulator が起動した（ポート ${PORTS}）"

"$@"
