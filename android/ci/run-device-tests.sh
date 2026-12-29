#!/bin/bash
# ☀️ 起動済みの仮想端末で、検証用ビルド（emulatorDebug・demo- のプロジェクト）のテストを流す（CI 用）。
#
# 使い方: OUT=<結果を集めるフォルダ> STAGES_FILE=<段階の記録> run-device-tests.sh <ui|integration>
#   ui          … 画面と画像など（Firebase Emulator は要らない）
#   integration … Firebase Emulator との結合。最初に接続先を確かめ、違えば残りを流さない
#                 （with-firebase-emulators.sh の中で呼ぶ）
set -euo pipefail

KIND=${1:?使い方: run-device-tests.sh <ui|integration>}
: "${OUT:?結果を集めるフォルダを OUT で渡す}" "${STAGES_FILE:?段階の記録の場所を STAGES_FILE で渡す}"
HERE=$(cd "$(dirname "$0")" && pwd)
PACKAGE=com.yoshidometoru.soramoyou
# 下の 2 つは、試験で差し替える（既定のままでよい）
RESULTS=${RESULTS:-app/build/outputs/androidTest-results/connected}
GRADLEW=${GRADLEW:-./gradlew}
cd "$HERE/.."
mkdir -p "$OUT"

stage() { printf '%s\t%s\n' "$1" "$2" >> "$STAGES_FILE"; }

# 端末の記録（Logcat）は、成否によらず残す
trap 'adb logcat -d > "$OUT/logcat.txt" 2>&1 || true' EXIT

# connected <組の名前> <テストの絞り込み> … 1 回流し、結果を次の回に消される前に写す
connected() {
  local name=$1 code=0
  rm -rf "$RESULTS"   # 前の回の XML を今回の結果と読まないように
  "$GRADLEW" :app:connectedEmulatorDebugAndroidTest --console=plain \
    "-Pandroid.testInstrumentationRunnerArguments.$2" || code=$?
  mkdir -p "$OUT/$name"
  if [ -d "$RESULTS" ]; then cp -R "$RESULTS/." "$OUT/$name/"; fi
  # Gradle が成功でも、0 件なら失敗（アプリの入れ込みに失敗しても成功で終わることがあるため）
  python3 "$HERE/summarize-tests.py" --title "$name" --group "$name=$OUT/$name" || code=1
  return "$code"
}

# step <段階の名前> <組の名前> <絞り込み>
step() {
  if connected "$2" "$3"; then stage "$1" success; else stage "$1" failure; return 1; fi
}

case $KIND in
  ui)
    step "テスト" ui "notPackage=$PACKAGE.integration"
    ;;
  integration)
    step "接続先の確認" target \
      "class=$PACKAGE.integration.FirestoreEmulatorReadTest#検証用ビルドはdemoのプロジェクトのエミュレータに繋がっている"
    step "テスト" integration "package=$PACKAGE.integration"
    ;;
  *)
    echo "知らない種類: $KIND" >&2
    exit 64
    ;;
esac
