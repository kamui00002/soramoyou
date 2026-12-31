# 曲を足す・公開する・取り下げるの手順書 ⭐️☁️

投稿に付ける曲を、アプリの更新なしで足す・止めるための手順。道具は `scripts/music-admin.js` の 1 本だけ。
理由と決めごとは `docs/plan-music.md` §2・§4、作りは `docs/design-music.md` §2。

> ⚠️ **このスクリプトは本番（soramoyou-ios）に書く。** `--dry-run` と `list` だけは何も書かない。
> ⚠️ **曲のファイルと控えを、このリポジトリに入れない**（公開リポジトリ）。`~/soramoyou-music/` のような外のフォルダに置く。

## 1. 最初の 1 回だけの準備

```bash
# 音声を切り出す道具
brew install ffmpeg

# 本番に書くための認証（ブラウザが開く。鍵のファイルをリポジトリに置かない）
gcloud auth application-default login
gcloud auth application-default set-quota-project soramoyou-ios

# スクリプトが借りる依存（リポジトリ直下で）
npm --prefix functions ci --ignore-scripts

# 曲と控えの置き場所
mkdir -p ~/soramoyou-music
```

コマンドは、どれも**リポジトリ直下**で打つ。

## 2. 曲を足す（下書き）

使ってよいのは、**有料プランの加入中に作り、その枠でダウンロードした自分の曲**だけ（`docs/plan-music.md` §4 ★1）。

```bash
# ① 試し: 切り出しと検査だけ。何も書かない
node scripts/music-admin.js add ~/soramoyou-music/asayake.wav --title "あさやけ" --mood calm --start 20 --dry-run

# ② 本番: 下書きで登録する（まだ誰のシートにも出ない）
node scripts/music-admin.js add ~/soramoyou-music/asayake.wav --title "あさやけ" --mood calm --start 20 \
     --suno-id "曲の ID" --downloaded-at 2026-12-06
```

②の最後に、振られた ID（例 `sora-011`）と、次に打つ `publish` のコマンドが出る。

| 引数 | 必須 | 中身 |
|---|---|---|
| 元の音源 | ○ | WAV・MP3 など |
| `--title` | ○ | 画面に出る曲名（1〜40 字） |
| `--mood` | ○ | `calm` 穏やか／`uplifted` 高揚／`wistful` 切ない／`dignified` 凛／`dreamy` 夢幻 |
| `--start` | ○ | 切り出しの始まり（秒）。ここから 30 秒を使う。**残りが 30 秒に足りない位置は断る**（終わりのフェードの前で音が切れるため） |
| `--id` | | 省くと、いちばん大きい番号の次が付く。下書きのやり直しのときだけ指定する |
| `--suno-id` | | 曲を作ったサービスでの曲の ID。控えにだけ残る |
| `--downloaded-at` | | ダウンロードした日（`YYYY-MM-DD`）。控えにだけ残る。**権利の証拠になるので、なるべく付ける** |
| `--order` | | 並びを手で固定したいときの整数。**大きいほど上**。既定 0（気分が同じ曲 → 新しい順に任せる）。負の数は `--order=-1` の形で書く |

スクリプトが自動でやること: 30 秒の切り出し → 頭と終わりのフェード → 音量そろえ → m4a への変換 → 大きさ（0.6MB 以下）と長さの検査 → 本番に登録 → 読み戻して照合 → 控えに 1 行。

- 元の音源の**文字のタグ（曲名・コメントなど）は引き継ぐ**。消すオプションは使わない。**ジャケットの絵は入れない**（音だけを取り出す）。

## 3. 試聴する

- **アプリで**: 開発ビルドの曲を選ぶシートには、下書きも出る（計画書の PR 5 が入ってから）。切り出しの位置と音量を耳で確かめる。
- **Mac で**（PR 5 より前でも聴ける）:

```bash
curl -fsS -o ~/soramoyou-music/check-sora-011.m4a \
  "https://firebasestorage.googleapis.com/v0/b/soramoyou-ios.firebasestorage.app/o/music%2Fsora-011.m4a?alt=media"
afplay ~/soramoyou-music/check-sora-011.m4a
```

だめなら、**同じ ID を付けて** `add` をやり直す（上書きになり、曲は増えない。登録日はそのまま。控えには行が増えるので、下の行が新しい）:

```bash
node scripts/music-admin.js add ~/soramoyou-music/asayake.wav --title "あさやけ" --mood calm --start 35 --id sora-011
```

## 4. 公開する

```bash
node scripts/music-admin.js publish sora-011
```

次に曲を選ぶシートを開いた人から見える。アプリの更新・審査・rules の deploy は要らない。
音声が Storage に無いか、大きさが一覧と違うときは、公開せずに止まる。

## 5. 一覧を見る

```bash
node scripts/music-admin.js list
```

ID・曲名・気分・状態・登録日（日本時間）が出る。状態は「公開中」と「非公開」の 2 つ。
**「非公開」には、まだ出していない下書きと、取り下げた曲の両方が入る**（データの上では同じ `isActive=false` なので、見分けられない）。

## 6. 取り下げる

```bash
node scripts/music-admin.js unpublish sora-011
```

選ぶシートから消え、付いていた投稿は曲なしとして普通に表示される。`publish` で戻せる。

- ⚠️ 一覧の文書は消さない（その曲を付けた投稿が、どの曲だったか分からなくなる）。
- ⚠️ 取り下げても、音声のファイルは Storage に残り、ID を知っていれば読める（下書きも同じ）。権利の申し立てなどで音そのものを消すときは、
  **`unpublish` をしてから**、Firebase のコンソールで `music/sora-011.m4a` を消す。

## 7. 公開した曲の音を差し替える

**同じ ID の中身は変えない。** 新しい ID で足して、古い方を取り下げる（同じ ID の中身を変えると、端末に残った前の音と PostHog の集計が食い違う）。

```bash
# 新しい ID で足す（例: sora-012 になる）
node scripts/music-admin.js add ~/soramoyou-music/asayake-v2.wav --title "あさやけ" --mood calm --start 20
node scripts/music-admin.js publish sora-012
node scripts/music-admin.js unpublish sora-011
```

公開中の ID への `add` はスクリプトが断る。**一度公開して取り下げた ID は断れない**（下書きと見分けられないため）ので、`--id` に指定しないこと。

## 8. 控え（CSV）

- 置き場所は `~/soramoyou-music/ledger.csv`。変えるなら環境変数 `SORAMOYOU_MUSIC_LEDGER`。リポジトリの中を指すと止まる。
- 1 行の中身: `trackId,title,mood,元ファイル名,sunoId,downloadedAt,登録した日時`
- 審査や申し立てで権利を聞かれたときの証拠になる。**消さない・バックアップを取る。** 請求の画面の写し・歌詞・読んだ規約の写しも同じフォルダに置く（`docs/plan-music.md` §4「手元に残す控え」）。

## 9. 止まったとき

| 出た文 | すること |
|---|---|
| `ffmpeg が見つからない` | `brew install ffmpeg` |
| `ffmpeg が失敗した` | 元の音源が音声のファイルか、再生できるかを確かめる |
| `--start の位置から 30 秒ぶんの音が無い` | `--start` を小さくする |
| `… は公開中なので上書きしない` | §7 の差し替えの手順にする |
| `… は、ほかの登録で使われた` | 同じコマンドをもう一度打つ（次の番号が付く） |
| `読み戻した値が、書いたものと違う` | 出た文のとおり `--id` を付けて `add` をやり直す。公開はされていない |
| `登録は済んだが、控えに書けなかった` | 一緒に出た 1 行を、控えに手で足す |
| `エミュレーターを指す環境変数がある` | 新しいターミナルで打ち直す |
| `失敗しました: Error` や数字だけ（`7`・`16` など） | 認証が切れているか、権限が無いことが多い。§1 の認証をやり直す |
| `失敗しました: MODULE_NOT_FOUND` | §1 の「スクリプトが借りる依存」をやり直す |

途中で止まっても、登録は下書きまでなので、利用者のシートには出ない。`list` で状態を見てから、やり直す。
