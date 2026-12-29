# ☀️ Android の CI の手順書

main 向けの PR を作るか更新すると、`.github/workflows/android-ci.yml` が Android の検査を自動で流す。配布（Google Play への提出）は含まない。今までどおり手元で行う。

## 流れるもの

| ジョブ | 中身 | いつ |
|---|---|---|
| `changes` | 変わったファイルを見て、仮想端末のテストが要るかを決める | 毎回 |
| `static` | `android/ci` の台本の試験・versionCode の照合・prodDebug のビルド・Android lint | 毎回 |
| `unit` | `:app` と `:contract` の単体テスト | 毎回 |
| `device-ui` | 仮想端末（API 36・x86_64・Pixel 7 の形）で、画面と画像などのテスト | 端末に関わる変更だけ |
| `device-integration` | 仮想端末と Firebase Emulator の結合テスト | 同じ |
| `android-ci` | 全部の結果のまとめ。ここが緑なら合格 | 毎回 |

- 「端末に関わる変更」は、`android/`・`firestore.rules`・`storage.rules`・`firebase.json`・`android-ci.yml`。一覧は `android/ci/needs-device-tests.py`。
- main に入った後のコミットでも、全部のジョブを流す。
- `unit` は iOS だけの PR でも流す。Android の単体テストが iOS のソースと突き合わせているので、**iOS の変更で Android が赤になることがある**。そのときは、Android の側を合わせる必要があるという知らせ。

### かかる時間（2026-12-29 の実測）

全部で 12〜13 分（下の表は、キャッシュがある 1 回の値。回によって数分ゆれる）。ジョブは並んで流れるので、いちばん長い `device-integration` で決まる。

| ジョブ | 時間 | 件数 |
|---|---|---|
| `static` | 4 分 51 秒 | lint のエラー 0・警告 70 |
| `unit` | 2 分 41 秒 | app 2,251・contract 616 |
| `device-ui` | 7 分 5 秒 | 75（ほかに飛ばし 1） |
| `device-integration` | 11 分 49 秒 | 接続先の確認 1・結合 60 |

- 飛ばしの 1 件は `SkyAnalyzerDeviceTest.手元の写真がiOS版の値と合う`。手元に置いた写真が要るテストで、写真が無ければ自分で飛ばす。CI では毎回飛ばしになる。
- lint の警告では赤にしない。件数は要約に出る。

## 赤になったとき

1. PR の Checks から `android-ci` の実行を開き、Summary（要約）を見る。
2. 「止まった段階」が出ていれば、テストの失敗ではない。その段階のログを見る。

   | 段階 | 主な原因 |
   |---|---|
   | ビルド | コンパイルの失敗 |
   | 端末の起動 | ランナーの不調。もう一度流す |
   | Firebase Emulator の起動 | 起動の台本・rules の写し・ポート。ログの終わりが実行の画面に出る |
   | 接続先の確認 | 検証用の設定が `demo-soramoyou` でない。残りのテストは流れない |

3. 「失敗したテスト」の表に、名前と理由の先頭が出る。
4. 詳しくは、実行の画面の下の Artifacts から報告書を落とす（7 日で消える）。Logcat と Firebase Emulator のログは `device-*-reports` に入っている。

`device-integration` では、Firebase Emulator が一時的に UNKNOWN（Application error processing RPC）を返し、テストが 1 件だけ落ちることがある（2026-12-29 に `PostM4EmulatorTest` で 1 回。同じコミットの流し直しでは 60 件とも合格）。Logcat にこの文があり、流し直して通れば、これを疑う。流し直しても同じ所で落ちるなら、本物の失敗として調べる。

自動のやり直しは無い。流し直すかは人が決める（`gh run rerun <番号> --failed`）。通すために、テスト・期待値・しきい値を変えない。

## 守っていること

- secrets を参照しない。
- Firebase は `demo-soramoyou` と Emulator だけ。prodDebug のビルドには、その場で作る形だけの `google-services.json` を使う（`android/ci/make-placeholder-google-services.py`。既にファイルがあれば止まる）。
- リリース用の組み立てはしない（難読化の対応表が本番の Crashlytics へ上がるため）。
- テストが 0 件・結果の XML が読めない・`changes` が「要らない」と決めていないのにジョブが飛ばされた、は失敗にする。テスト 1 つずつの飛ばしは赤にせず、名前を要約に出す。
- Actions はコミットの番号（SHA）で固定する。上げるときは、`security-tests.yml` と同じ Action の番号をそろえる。

## 手元での使い方

台本の試験だけなら、Gradle も仮想端末も要らない。

```bash
python3 -m unittest discover -s android/ci/tests -t android/ci/tests
actionlint .github/workflows/android-ci.yml
```

Gradle のテストの流し方は、今までと変わらない。

## 元に戻す

`android-ci.yml` と `android/ci/` を消す PR を出す。必須チェックにした後なら、先に GitHub の設定で必須から外す（外さないと、どの PR も待ちのままになる）。
