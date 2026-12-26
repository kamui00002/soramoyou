# 技術設計: 通報された投稿にすぐ対応する道具（post-moderation）

## Overview

**Purpose**: 通報された投稿を、運営者が 1 行ずつの命令で、見る・隠す・止める・戻す・消す・結果を書く、まで終えられるようにする。
**Users**: 運営者（開発者 1 人）。
**Impact**: 運営の道具 1 本・手順書 1 枚・通報の知らせの項目 1 つを足す。アプリの画面・Firestore と Storage の Rules・複合インデックスは変えない。

**変更レベルは L4**（個人情報に触れる・戻せない操作を含む）。本番に触れる段は、読むだけのものも含めて、どれも **利用者の GO** を取ってから行う。

### Goals

- 投稿 ID 1 つで、隠すと止めるを 1 行で済ませる。途中で止まっても、同じ 1 行で続きから動く。
- 隠した投稿を、写真・公開範囲・並び順とも元どおりに戻せる。
- 消す前に必ず一覧を見せ、確認の無い削除をしない。
- 隠したままの投稿と、結果の無い通報を、一覧で見落とさない。

### Non-Goals

要件書の「対象外」のとおり。自動で隠す・画像の自動判定・コメントやプロフィールへの対応・通報の記録を 3 年で消す仕組みは作らない。

## 守る境界（実装する人へ・迷ったらここ）

| 決まり | 関わる要件 |
|---|---|
| `scripts/soratomo-admin.js` と `functions/soratomoStorage.js` は変えない | 11.5 |
| 「隠しているか」の正本は控え（`moderationRecords/{postId}`）。投稿の文書に印を足さない | 3.1, 3.3 |
| 投稿の文書で書き換えるのは `visibility` だけ。`updatedAt`・`createdAt` に触らない | 3.5 |
| 写真は、移した先を読み戻して確かめるまで、元を消さない | 4.5 |
| `delete` は、合言葉が合うまで何も書かない（控えも作らない） | 6.1, 6.2, 6.3 |
| 読み込みの失敗を、0 件・「無い」と読み替えない。「無い」と読むのは、無いことを表す答えだけ | 5.6 |
| 読み取り用の鍵の値・写真の URL・キャプション・表示名・位置情報は、画面・ログ・控えに出さない | 8.5 |
| `reports` の文書を消さない。アプリが書いた 5 項目を書き換えない | 7.6 |

## Architecture

- `scripts/soratomo-admin.js` の形（引数の解釈は純関数・処理は `cmd*(deps, args)`・`firebase-admin` は `main` の中でだけ読む）を踏襲し、`EXPECTED_PROJECT_ID`・`EXPECTED_BUCKET`・`isUid`・`isPrintableId`・`findEmulatorEnv`・`functionsRequire` を借りる。`functions/reportDiscord.js` からは `REPORT_REASON_LABELS`・`firestoreConsoleUrl`・`POST_ID_PATTERN` を借りる。
- 新しい依存は足さない。Node.js 22・`firebase-admin` 14.5.0・`@google-cloud/firestore` 9.4.0・`@google-cloud/storage` 8.4.0（`functions/package-lock.json` の版）。
- 投稿の更新・削除で動く Functions は無いので、`visibility` を変えても通知は飛ばない。
- 道具は `scripts/` に置く（`functions/` の中は反映の対象になるため）。

| ファイル | 種類 | 受け持つこと・変えること |
|---|---|---|
| `scripts/post-admin.js` | 新規 | 引数・出力・`cmd*`・`main`。下の 2 つと、Firestore・Auth を使う |
| `scripts/postModerationCore.js` | 新規 | 写真の集め方・指紋・状態の判定・今の結果・期限・合言葉（純関数。`firebase-admin` に触れない） |
| `scripts/postModerationStorage.js` | 新規 | 写真 1 枚の読む・写す・消す・一覧。渡された bucket だけを使う |
| `scripts/` の試験 4 本 | 新規 | 上の 3 つの単体と、`post-admin.emulator.test.js` |
| `docs/post-moderation-manual.md` | 新規 | 手順書 |
| `functions/reportDiscord.js` と試験 | 変更 | 「まず流す 1 行」を足す。`POST_ID_PATTERN` を export に足す |
| `functions/package.json` | 変更 | `lint`・`test`・`test:emulator` に登録（CI の security-tests が流す） |
| `docs/account-deletion-manual.md` | 変更 | Storage の一覧と削除の並びに `moderation`、Firestore の表に `moderationRecords`（`ownerId == uid`）、「保全中なら、窓口の案内が出るまで残す」を足す |
| `docs/firestore-schema.md` | 変更 | `reports` の 2 項目と `moderationRecords` を足す |
| `SettingsView.swift` の `privacyPolicyText`・`hosting/` の 2 ページ | 変更 | 公開の文（後の「公開の文の直し」） |

## コマンド

どれもリポジトリの直下で `node scripts/post-admin.js <コマンド> …`。終了コードは **0＝済んだ・1＝断った／失敗／途中・2＝引数の形が違う**。

| コマンド | 動き | 前提（合わなければ断る） | 済んだときの状態 |
|---|---|---|---|
| `show <postId>` | 見る（読むだけ） | なし | 何も変わらない |
| `takedown <postId>` | 隠す＋止める | 投稿がある | 非公開・控えあり・写真は運営だけの場所・アカウントは無効 |
| `hide <postId>` | 隠すだけ | 投稿がある | 上のうち、アカウントは変えない |
| `stop <postId>` | 止めるだけ | 投稿がある | アカウントは無効。投稿は変えない |
| `restore <postId>` | 投稿を戻す | 保全中でない・控えのときと中身が同じ | 元の公開範囲・写真は元の場所・控えなし |
| `restore <postId> --accept <合言葉>` | 中身が変わった投稿を、今の中身のまま戻す（判断 A） | 保全中でない・合言葉が合う | 同上 |
| `unstop <postId>` ／ `unstop --uid <uid>` | アカウントを戻す | アカウントがある | 有効。投稿は変えない |
| `posts <postId>` ／ `posts --uid <uid>` | 同じ人の投稿の一覧（読むだけ） | 相手が分かる | 何も変わらない |
| `delete <postId>` | 消すものの一覧と合言葉を出す（読むだけ） | 保全中でない・消すものがある | 何も変わらない |
| `delete <postId> --confirm <合言葉>` | 消す | 上に加えて、合言葉が合う・形が合わない写真が無い | 写真・運営だけの場所・文書・控えが 0 |
| `delete <postId> --confirm <合言葉> --leave-skipped` | 形が合わない写真を残すと決めたうえで消す | 保全中でない・消すものがある・合言葉が合う・形が合わない写真が 1 件以上ある（0 件なら「要らない」で断る・作業 8.3） | 上と同じ。形が合わない写真だけが残り、件数を出して 1 |
| `review <postId> --result no_violation\|violation\|hold` | 結果を書く | 通報か控えがある | `reports` の全件と控えに、同じ結果と日時 |
| `pending` | 残りの一覧（読むだけ） | なし | 何も変わらない |

### 途中で止まったときの続き方

| コマンド | 続き方 | 頼りにするもの |
|---|---|---|
| `takedown`・`hide` | 同じ 1 行をもう一度。控えは書き直さず、残りの写真だけを移す | 控えと、Storage に実在するか |
| `stop`・`unstop` | 同じ 1 行をもう一度。もうその状態なら書かない | Auth の `disabled` |
| `restore` | 同じ 1 行をもう一度。`restoredAt` があれば後始末だけ（`--accept` の回で公開範囲を戻した後は、`--accept` なしの 1 行。同じ `--accept` の 1 行は「要らない」で断る・作業 6.3） | 控えの `restoredAt` と、Storage に実在するか |
| `delete` | `delete <postId>` からやり直す。残りの一覧と、新しい合言葉が出る | 控えと、Storage に実在するか |
| `review` | 同じ 1 行をもう一度。1 つの batch なので、半分だけ書けた状態は無い | — |

### 相手の決め方

- `takedown`・`stop` の相手は、投稿の文書の `userId` だけ。文書が無ければ何も止めない。
- `unstop`・`posts` は、投稿の文書の `userId` → 控えの `ownerId` → `--uid` の順。どれも無ければ断る。
- 止めたときに、`unstop --uid <uid>` と `posts --uid <uid>` の 1 行を出す。投稿と控えが無くなった後の入口になる。
- 通報の `reportedUserId` と文書の `userId` が違えば、違うことだけを知らせる（値は並べない）。`takedown` では、隠した後に確かめる。

## System Flows

### takedown（`hide` は「止める」を飛ばす）

1. 投稿と控えを読む。投稿が無ければ、何も止めずに理由を出して 1。
2. 控えと `visibility: "private"` を、1 つのトランザクションで書く。失敗したら、先へ進まずに 1。
3. アカウントを止める。
4. 写真を 1 枚ずつ移し、元の場所と移した先を読み直す。
5. 投稿数を数え直し、済んだことと、まだのことを分けて出す。
6. （`takedown` だけ）通報に書かれた投稿者との食い違いを確かめ、件数だけを出す（作業 5.4 の前に利用者が決めた。「`takedown` の細部」）。

- 3 から後は、1 つ失敗しても残りを試す。1 つでも「まだ」があれば 1 で終わる。形が合わない写真が残るときも 1（手で行うことがあるため）。
- もう一度 `hide`: 控えがあれば `originalVisibility`・`hiddenAt`・`fieldHashes` は書き換えない。文書が `private` でなければ `private` に直し、控えに無い写真は `photos` に足して移す。
- 止めた後は、今から 1 時間後の時刻（日本時間）を出す。もう止めてあったときも、今から 1 時間後を出す。

### restore

```mermaid
flowchart TB
    S0[控え 投稿 今の結果を読む] --> S1{控えがあるか}
    S1 -->|無い| SA[戻すものが無いと出して 0 で終わる]
    S1 -->|ある| S2{保全中か}
    S2 -->|はい| SB[断って 1 で終わる]
    S2 -->|いいえ| S3{restoredAt があるか}
    S3 -->|ある| S8
    S3 -->|無い| S4{投稿が控えのときと同じか}
    S4 -->|無い または 違う| SC[違う項目の名前を出して 1 で終わる]
    S4 -->|同じ| S5[写真を元の場所へ写して 読み戻す]
    S5 --> S6{全部そろったか}
    S6 -->|いいえ| SD[公開範囲は変えずに 1 で終わる]
    S6 -->|はい| S7[もう一度比べて 公開範囲と restoredAt を 1 つのトランザクションで書く]
    S7 --> S8[移した先を消す 投稿数を数え直す 控えを消す]
    S8 --> S9[読み直して 残りが 0 であることを出す]
```

- 「同じ」とは、文書があり・`visibility` が `private` で・`fieldHashes` が全部同じこと。いいねとコメントの数は比べない。今の文書の指紋も、控えと同じ `recordFingerprints` で作る（作業 5.2a）。
- 違うときは、違う項目の名前と、今の中身で作った合言葉、`restore <postId> --accept <合言葉>` の 1 行を出す（判断 A）。
- `--accept` は、今の文書が使っている写真だけを元の場所へ戻す。使われなくなった写真は、後始末で運営だけの場所から消す。その枚数は、合言葉と一緒に先に見せる。今の文書が使う写真の置き場所の公開範囲が、戻す公開範囲と違えば断る（戻しても、ほかの人に写真が出ないため。コンソールで直す）。公開範囲の段が無い古い形は、この比べから外す（比べる写真は、作業 6.3 の前に「控えに無い写真」から「今の文書が使う写真の全部」へ広げた。下の「`--accept` の細部」）。
- 数え直しに失敗したら控えを消さない。控えが残っていれば、同じ 1 行で後始末をやり直せる。
- 断る側の細部（作業 6.1。1 行目は 2026-12-25 に利用者が決めた。ほかは設計で補った）:
  - 6.1 では restore を COMMANDS につながない（つなぐのは 6.2。断るだけで戻せない restore を出さないため。5.2 → 5.3 と同じ形）。6.1 で作るのは、判定の `checkRestorable`・断る行の `restoreRefusalLines`・比べる芯の `compareWithRecord`（6.2 の S7 が、トランザクションの中でもう一度これで比べる）だけ。
  - 控えが無ければ、通報は読まずに 0（「戻すものは無い」と `show` の 1 行）。保全中なら、`restoredAt` があっても後始末へ進まない（図の順のまま）。
  - 保全中の決め方は `show` と同じ（`latestResult` の答えが `hold`。壊れた値・同じ時刻の食い違いも断る側）。通報は作成時刻・更新時刻つきで渡す。
  - 形の問題（持ち主の形・持ち主が控えと違う・公開範囲の形・控えの写真の一覧の形・控えの指紋の形・控えの元の公開範囲の形（作業 6.2 で足した））は、書かずに 6 章を案内して 1。指紋の形は「配列でないオブジェクトで、値がどれも文字列」。形を確かめるのは、保全中の後・`restoredAt` の前（図に無い位置）。だから戻した後の控えでも、形が合わなければ後始末へ進まずに 6 章になる。`restoredAt` があるのに時刻として読めない（Core の `readTime` が `null`）ときも、同じ形の問題にする（2026-12-26 に利用者が決めた・作業 11.1 のレビューの F1。コンソールで書き間違えた値を「戻した後」と読んで後始末へ進み、運営だけの場所の写真と控えを消さないため）。
  - 違う項目の名前は `diffFields` の知っている名前だけ。公開範囲は指紋に入らないので別に見て、`private` でなければ `visibility` を足し、`hide` の 1 行を添える（`show` の表と同じ）。知らない項目はまとめた 1 つの指紋なので、数を出さずに「知らない項目（名前は出さない）」とだけ出す。
  - 投稿が無い（隠した後に消された）ときは、`delete` の 1 行を添えて 1（`show` の表と同じ）。
  - 「違う」の行には、6.3 で合言葉と `--accept` の 1 行を足す。だから 6.1 の試験は、答えの語と狙った行の有無だけを見る（全文一致にしない）。
  - 読み込みの失敗は投げる（`main` が種類だけを出して 1。0 件・「無い」と読み替えない）。
- 控えの `originalVisibility` が `absent`（欄が無い古い投稿）なら、S7 では `visibility` を書かずに欄を消す（文書を隠す前と同じに戻すため。作業 5.2 の前に利用者が決めた）。欄を消す口（`FieldValue.delete()`）は、作業 6.2 で deps に足した（`deleteField`）。
- 戻す側の細部（作業 6.2。1〜4 行目は 2026-12-25 に利用者が決めた。ほかは設計で補った）:
  - 控えでは `moved` なのに、写真が元の場所にも運営だけの場所にも無いときは、その写真で止まり、手順書の 4 章を案内する。コンソールで両方に無いことを確かめ、控えのその写真の `state` を `missing` に手で直してから、同じ 1 行を流す（restore はその写真を飛ばして戻す。その写真が欠けた投稿として戻る）。手の中身は手順書（10.2）に書く。
  - `--accept` は作業 6.3 で作る。6.2 の間は、deps に触れずに「まだ作っていない（何も読み書きしていない）」で 1。試験は「合わない合言葉なら、書く口・写す口・消す口が 0 回で 1」の形にする（6.3 でも期待が変わらない）。→ 作業 6.3 で置き換えた（下の「`--accept` の細部」）。
  - 控えの `originalVisibility` が 4 つの語（`public`・`followers`・`private`・`absent`）でなければ、判定（`checkRestorable`）で形の問題にする（写真を元の場所へ出す前に断る）。公開範囲を書くトランザクションの中でも、もう一度見る。
  - 後始末で、控えの写真を運営だけの場所から消した後も、その投稿の運営だけの場所（`moderation/{uid}/{postId}/`）に物が残っていれば、消さずに控えを残し、件数だけを出して「コンソールで見る」で 1（控えに無い物は、道具では消さない）。
  - 順番: 判定 → 写真を 1 枚ずつ `restorePhoto` で戻す → 全部そろったら、公開範囲と `restoredAt` のトランザクション → 後始末（先を消す → 運営だけの場所の一覧 → 数え直す → 控えを消す → 読み直す）。判定が `cleanup`（`restoredAt` あり）なら、後始末だけ。アカウントには触れない（Auth の口を 1 回も呼ばない）。
  - 判定の答えの `proceed`・`cleanup` に、控えの写真の一覧（置き場所と `state`）を足す。戻すのも消すのも、この一覧の全部。運営だけの場所の名前を作れない要素は、写真の口を呼ばずにコンソールへ回す（置き場所は出さず、何枚目かだけ）。
  - 写真 1 枚の答え: `restored`・`absent` は済み。`missing` は控えの `state` で分ける（`planned` なら `hide` → `restore` の 2 行、`moved` なら 1 行目の案内）。`conflict` はコンソール。`pending` と失敗は、同じ 1 行を流し直せば進みうる。1 枚でも済みでなければ、公開範囲を変えずに 1。
  - 公開範囲のトランザクション: 中で投稿 → 控えの順に読み直し、控えがある・`restoredAt` が無い・持ち主の形と組が判定のときと同じ・元の公開範囲と指紋の形が合う・投稿がある・`compareWithRecord` が同じ、を全部確かめてから書く（外で比べた答えで書かない）。合わなければ書かずに「まだ」（同じ 1 行で判定からやり直す）。投稿に書くのは `visibility` だけ（`absent` なら欄を消す・元が `private` なら投稿には書かない）。控えには `restoredAt`（サーバーの時刻）だけを `update` する。保全中は判定で見て、トランザクションの中では読み直さない（同じ投稿に 2 つのコマンドを同時に流さない前提。手順書に書く）。
  - 判定の読み込みの失敗だけは投げる（まだ何もしていない）。写真を戻し始めた後は投げない（公開範囲のトランザクションの失敗も「まだ」に入れる）。出すのは種類だけ。
  - 後始末の先を消す手: 控えの写真ごとに先を `stat` し、あれば読んだ世代を条件にして消す（`deleted`・`absent` は済み。`changed`・失敗は「まだ」）。元の場所は確かめない（時刻として読める `restoredAt` は、全部の写真が元の場所にそろったと確かめた後にしか書かれない。読めない値は判定の形の確かめで止まる。その後は投稿者のものなので、投稿者が消していても先は消す）。
  - 控えを消す門: 先が全部消えた・運営だけの場所の一覧が読めて 0 件・数え直しが済んだ、の 3 つがそろったときだけ。消すのは、控えを読み直すトランザクションの中で、控えがあり・`restoredAt` があって時刻として読め・持ち主が同じときだけ（後始末の間に `hide` が書き直していたら消さずに「まだ」。読めない `restoredAt` も消さずに「まだ」＝F1）。控えがもう無ければ消さずに済み。
  - 数え直しは、先を消した結果によらず流す（公開範囲を戻したので、公開だけの数が変わる）。
  - 読み直し: 運営だけの場所の一覧の件数と、控えの有無を出す（一覧の読み込みの失敗を 0 件と読まない）。どちらかが残っていれば 1。
  - 次に流す 1 行: 流し直せば進みうる「まだ」があれば、同じ `restore` の 1 行（続きから）。`missing`（`planned`）があれば、`hide` → `restore` の 2 行。コンソールで見るものだけなら、そう出す。いつも `show <postId>`。持ち主の uid が引数の形なら、`unstop --uid <uid>` の 1 行を「restore はアカウントを変えない」と添えて出す（要件 3.8）。
- `--accept` の細部（作業 6.3。1〜4 行目は 2026-12-25 に利用者が決めた。ほかは設計で補った）:
  - 合言葉の対象は、控えの写真と今の文書が使う写真（重なりは 1 つ）の、運営だけの場所にあればその置き場所と世代・無ければ元の場所の置き場所と世代（どちらにも無ければ入れない）と、今の中身の指紋（`recordFingerprints`）。用途の語は `accept`（`delete` 用と別の値）。写真を元の場所へ戻しても、運営だけの場所の物は後始末まで残るので、合言葉は変わらない（途中で止まっても、同じ 1 行で続きから動ける）。だから「中身が違う」で止まるときも、Storage を読む（読むだけ。期待を変えた試験は「期待を変える試験」の表）。
  - 公開範囲を比べるのは、今の文書が使う写真の全部（`hide` をもう一度流して控えに入った写真も見る）。公開範囲の段が無い古い形は外す。
  - 戻す公開範囲が `absent`（欄が無かった古い投稿）なら、`public` と比べる（アプリは欄が無い投稿を public と読むため）。
  - 今の公開範囲が `private` でない・今の文書に形が合わない写真の参照（`collectPhotos` の skipped）がある・置き場所の公開範囲が違う、のどれかなら、合言葉と `--accept` の 1 行を出さない。`--accept` を付けて流しても同じに断る。前者は `hide` → `restore`（`show` の表と同じ）、後の 2 つは手順書の 4 章のコンソール。この 3 つは Storage を読む前に見る。
  - 順番: 判定（`checkRestorable` と同じ読む口。中で読んだ投稿と控えを、そのまま計画に渡す）→ 判定が `changed` なら計画（`planAccept`）→ 合言葉が合えば、今の文書が使う控えの写真だけを `restorePhoto` で戻す → 公開範囲のトランザクション → 後始末（控えの写真の全部の先を消す＝使われなくなった写真もここで消える。6.2 の `cleanUpRestored` のまま）。保全中は判定が先に断るので、合言葉が合っても戻さない（Storage も読まない）。
  - 合言葉が違えば、断る行に「渡された合言葉が合わない」と、今の合言葉と枚数と `--accept` の 1 行を足して 1（`delete` の「新しい一覧と新しい合言葉」と同じ形）。書く口・写す口・消す口は呼ばない。
  - 計画で写真を読めなかったら、断る行に「合言葉を作れなかった（種類）」を足して 1（違う項目の名前は出したいので、投げずに受ける。まだ何も書いていない）。
  - 公開範囲のトランザクション: 6.2 の確かめに加えて、控えの写真の一覧（置き場所の並び）と元の公開範囲が、合言葉を確かめたときと同じことを見る（間に `hide` が控えを書き直していたら書かない）。中身は、控えの指紋の代わりに、合言葉を確かめたときの今の中身の指紋と `compareWithRecord` で比べる（公開範囲が `private` であることも、ここに入る）。
  - `--accept` が付いているのに、判定が `proceed`（中身が控えのときと同じ）か `cleanup`（戻した後）なら、合言葉は使わずに断り、`--accept` なしの 1 行を出す（判定の読む口だけ。何も書かない）。
  - 次に流す 1 行: 公開範囲を戻す前に止まったら、同じ合言葉の `restore <postId> --accept <合言葉>`。戻した後（後始末の続き）は `--accept` なしの `restore <postId>`。
  - 出す値は、決まった語・数・合言葉（16 進の 8 桁）だけ。写真の置き場所は出さない（要件 8.5）。

### delete

1 回目（合言葉なし）は読むだけ。保全中なら断る。文書も控えも無ければ「消すものが見つからない」で 1。2 回目（`--confirm`）の順番:

1. 保全中でないことを確かめ、一覧と合言葉を作り直す。渡された合言葉と違えば、消さずに新しい一覧と新しい合言葉を出して 1。形が合わない写真があるのに `--leave-skipped` が無ければ、何も消さずに件数と位置を出して 1。
2. 投稿の文書があれば、`hide` と同じトランザクションを流し、`private` にする（控えが無ければ作る・戻した後なら新しく隠すものとして書き直す・隠している間なら控えはそのまま）。写真は移さない（2026-12-25 に利用者が決めた。前は「控えが無ければ」）。
3. 元の場所の写真を、一覧のときの世代を条件にして消す。
4. 運営だけの場所の写真を、同じように消す。
5. 元の場所と運営だけの場所を読み直す。1 枚でも残っていれば、文書を消さずに 1。
6. トランザクションで文書の中身を一覧のときと比べ、同じなら消す。違えば消さずに 1。
7. 投稿数を数え直す。失敗したら控えを残して 1。
8. 控えを消す。写真・運営だけの場所・文書・控えを読み直し、0 を出す。残っていれば件数を出して 1。最後に `posts --uid <uid>` と `unstop --uid <uid>` の 1 行を出す（3.8, 5.3）。

- 文書が先に無くなっているときは、控えの `ownerId`・`photos` と `moderation/{ownerId}/{postId}/` の一覧から、同じ順番で消す（6.8）。
- 形が合わない写真は、道具では消さない。文書を消すとその写真の位置をたどれなくなるので、ふつうの `--confirm` では文書も消さない（6.4）。コンソールで見て、残すと決めたときだけ `--leave-skipped` を足す。そのときも、残った件数と位置を出して 1 で終わる（6.6）。

合言葉は、対象の写真の置き場所と世代・文書の指紋を並べた文字の sha256 の頭 8 桁。`delete` 用と `--accept` 用は、先頭に付ける語を変えて別の値にする。いいねの数だけの変化では変わらない。

- 1 回目の細部（作業 8.1。1〜4 行目は 2026-12-25 に利用者が決めた。ほかは設計で補った）:
  - `delete` をコマンドの表につなぐのは 8.1。`--confirm`（`--leave-skipped` つきも）は 8.2 まで、deps に触れずに「まだ作っていない（何も読み書きしていない）」で 1（6.2 の間の `--accept` と同じ形）。8.2 で `--confirm` を作った後は、`--leave-skipped` つきだけが 8.3 まで同じ形（2026-12-25 に利用者が決めた）。8.3 で `--leave-skipped` を作ったので、今はこの形は無い。
  - その投稿の運営だけの場所（`moderation/{uid}/{postId}/` の下）は、一覧の全部を対象にする。控えの写真に無い物も、件数を分けて出し、合言葉に入れる（8.2 で消す。消し終えたら運営だけの場所が 0 になるように）。`restore` の「控えに無い物は道具では消さない」とは別の決まり。
  - 文書が無く控えだけある投稿・戻した後（`restoredAt` のある控え）の投稿も、1 回目の一覧に出す。文書が無ければ、合言葉の指紋は `null`。文書が無く、控えの `restoredAt` が時刻として読めないときは、控えの行を「戻した後」と出さず、戻した日時の形が合わないこと（戻した後かは分からない）を出す（表示だけ。消す手は変えない。2026-12-26 に利用者が決めた・作業 11.1 の F1 の続き）。
  - 一覧と合言葉を出せたら 0。形が合わない写真があっても 0 にし、⚠️ と、コンソールで見る案内と `--leave-skipped` の 1 行で知らせる（`show`・`pending` と同じく、読めたら 0）。
  - 順番: 投稿と控えを読む → どちらも無ければ「消すものが見つからない」で 1（通報も Storage も読まない）→ 通報を読む → 今の結果が保全中（控えだけに付いた場合・壊れた値・食い違いを含む）なら、Storage を読まずに断って 1 → 形の問題があれば、Storage を読まずに 6 章を案内して 1 → Storage を読んで一覧と合言葉を作る。読み込みの失敗は投げる（`main` が種類だけを出して 1。0 件と読まない）。
  - 形の問題は `show` と同じ（持ち主の形・投稿と控えの持ち主が違う・投稿の公開範囲の形）に、控えの写真の一覧の形を足したもの。公開範囲の形も見るのは、8.2 の手順 2 の隠すトランザクション（文書があれば、控えの有無によらず流す）が同じ形で断るため（`show` も、このとき `delete` の 1 行を出さない）。同じ理由で、文書があるときは、控えの `restoredAt` があるのに時刻として読めない（Core の `readTime` が `null`）ものも形の問題に足す（2026-12-26 に利用者が決めた・作業 11.1 の F1。手順 2 の隠すトランザクションがこの形で断るので、合言葉を出してから 2 回目で断る出方にしない）。文書が無いときは見ない（手順 2 を通らず、控えと運営だけの場所を今どおり消せる）。
  - 元の場所の対象: 投稿の文書の写真（`collectPhotos`）と、控えの写真の置き場所の和（重なりは 1 つ・文書の順 → 控えの順）。1 枚ずつ元の場所を `stat` し、あれば置き場所と世代を対象に入れ、種類（写真・サムネイル・元の写真）ごとに数える。控えの要素のうち、運営だけの場所の名前を作れない物（その持ち主の写真の形でない）は `stat` せず、形が合わない写真に「控えの写真の N 枚目」として数える。
  - 運営だけの場所の対象: 接頭辞の一覧の全部を、1 件ずつ `stat` して世代を取る（一覧と `stat` の間に無くなった物は入れない）。控えの写真から作った運営だけの場所の名前に無い物を「控えの写真に無い物」として別に数える。
  - 文書か控えにあるのに、元の場所にも運営だけの場所にも無い写真は、消すものが無いので対象に入れず、枚数だけを出す。
  - 合言葉: `confirmWord("delete", { objects: 元の場所と運営だけの場所の対象の全部, fieldHashes: 文書があれば recordFingerprints(文書)・無ければ null })`。公開範囲と控えの有無は入れない（8.2 の手順 2 が、合言葉を確かめた後に公開範囲を `private` にして控えを作るため。`recordFingerprints` も公開範囲を除く）。指紋を `recordFingerprints` にするのは、控えと `--accept` と同じ関数にそろえるため（8.2 の手順 6 で比べ直すときも同じ関数を使う。知らない項目もまとめた 1 つで変化を拾う）。
  - 一覧と合言葉を作る部品（`planDelete`）は読むだけにして、8.2 の手順 1 がそのまま作り直しに使う。
  - 出すもの: 投稿 ID・持ち主・控えの有無（無ければ「消す前に、`hide` と同じ手で控えを作って非公開にする（写真は移さない）」、戻した後なら「戻した後（後始末が残っている）」）・件数（写真・サムネイル・元の写真・運営だけの場所（うち控えの写真に無い物）・投稿の文書・形が合わない写真と位置）・どちらにも無い枚数・合言葉・`delete <postId> --confirm <合言葉>` の 1 行・「文書は戻せない」・`show` の 1 行。形が合わない写真があれば、`--confirm` だけでは消さないことと、手順書の 5 章と `--leave-skipped` の 1 行。置き場所は出さない（件数と、形が合わない写真の位置の名前だけ・要件 8.5）。
  - 断る行: 保全中は `restore` と同じ形（「保全中は、戻す・消すを流さない（手順書の 3 章）」）。形の問題は「⚠️ 問題」と「消さない。手順書の 6 章…」。
  - 読むのは `posts/{postId}`・`moderationRecords/{postId}` の `get()`・`reports where postId ==`・写真の口の `stat` と `list` だけ。書く口・写す口・消す口・Auth・`nowMs` は使わない。
  - 控えがあり、投稿の公開範囲が `private` でないとき（戻した後を含む）は、「消すときは先に非公開にする」の 1 行を足す（作業 8.2 で足した。今ある行は変えない）。

- 2 回目の細部（作業 8.2。1〜4 行目は 2026-12-25 に利用者が決めた。ほかは設計で補った）:
  - 手順 2 は、一覧のときに投稿の文書があれば、控えの有無によらず `hideInTransaction`（`hide` の最初の手）をそのまま流す。控えがあって公開の投稿も、消す間と途中で止まった後に公開のまま写真が欠けて見えないようにするため。書き込みの形は `hide` と同じ（新しい形を足さない）。
  - 文書が無く控えだけある投稿（手順 7 で止まった後のやり直しを含む）の `--confirm` も 8.2 で作る。手順 2 と 6 を飛ばし、ほかを同じ順に流す。対象が 0 件でも合言葉はあり、そのまま 7・8 へ進む。8.3 に残るのは `--leave-skipped` と E6。
  - 形が合わない写真があれば、合言葉が合っても何も消さずに、件数と位置と一覧を出して 1（手順 1）。`--leave-skipped` つきは 8.3 まで、deps に触れずに「まだ作っていない」で 1（8.3 で作った。下の「`--leave-skipped` と文書が無いときの細部」）。
  - 8.1 の試験「`--confirm` は 8.2 まで」の期待を変える（「期待を変える試験」の表）。
  - 手順 1: 1 回目と同じ判定（`inspectDeletable`）と一覧（`planDelete`）を作り直す。断る行は 1 回目と同じ。合言葉が違えば「渡された合言葉が、今の一覧に合わない」と、1 回目と同じ一覧と新しい合言葉を出して 1。読み込みの失敗は投げる（まだ何もしていない）。
  - 手順 2 の答え: `no_post`（一覧の後に文書が無くなった）・`malformed`・持ち主が一覧のときと違う、は何も消さずに 1。トランザクションの失敗は投げる（まだ何も書けていない）。ここより後は投げない（`main` は投げられると行を捨てるので、済んだことと「まだ」を出せなくなるため）。
  - 手順 3・4: 一覧のときの世代を条件に 1 枚ずつ消す。`deleted`・`absent` は済み、`changed`・知らない語・失敗は「まだ」。1 枚が失敗しても残りを続ける。
  - 手順 5 と 8 の読み直しは、手順 1 と同じ投稿・控えで `planDelete` をもう一度流し、元の場所と運営だけの場所の対象が 0 件かを見る（消した物だけを読み直すと、一覧の後に置かれた写真を見落とすため）。読めなければ「まだ」（0 件と読まない）。手順 8 は、加えて投稿の文書と控えを `get` で読む。
  - 手順 6: トランザクションで今の文書を読み、`diffFields(一覧のときの指紋, recordFingerprints(今の文書))` に違いが無く、持ち主が同じときだけ消す。公開範囲は比べない（手順 2 で変えるため。公開範囲も比べる `compareWithRecord` は使わない）。違えば違う項目の名前（知らない項目は名前を出さない）を、無くなっていれば「一覧の後に無くなった」を出し、どちらも消さずに 1（7・8 へ進まない。`delete` からやり直す）。
  - 手順 8: 控えは、`delete` 用のトランザクションで消す（控えがあり、持ち主が同じなら消す。`restoredAt` は見ない。`restore` の `deleteRecordInTransaction` は変えない）。
  - 出すもの: 投稿 ID・持ち主・済んだこと（隠すトランザクションの 2 行・場所ごとの「消した・もう無かった」の件数・文書・投稿数・控え）・まだのこと（場所ごとの件数と失敗の種類）・読み直した結果・次に流す 1 行（「まだ」があれば `delete <postId>` と `show`。いつも `posts --uid` と `unstop --uid`）。置き場所は出さない（一覧から取った名前は形を確かめていないため。1 回目とそろえる）。0 は、「まだ」が無く、最後の読み直しが全部 0 のときだけ。

- `--leave-skipped` と文書が無いときの細部（作業 8.3。1〜3 行目は 2026-12-25 に利用者が決めた。ほかは設計で補った）:
  - `--leave-skipped` が付いていて、形が合わない写真が 0 件なら、何も書かず・消さずに「`--leave-skipped` は要らない」と、1 回目と同じ一覧（`--confirm` だけの 1 行が出る）を出して 1。`restore --accept` の「要らない」と同じ形。1 回目の一覧の後に、形が合わない写真が無くなった変化にも気づける。断る試験の表の「1 枚も無い → 全部消えて 0」は、`--leave-skipped` なしの回のこと。
  - 文書が無く控えだけある投稿で、控えの `skippedCount`（隠したときに形が合わなかった写真の数）が 1 以上なら、一覧にその数を 1 行足すだけ。位置は文書と一緒に無くなったので出せない（隠したときの出力には出ている）。消す判断には使わない（`--confirm` だけで消せる）。
  - 8.1 で作り 8.2 で変えた試験「`--leave-skipped` つきは、まだ作っていない」を外す（「期待を変える試験」の表）。
  - 分ける場所は、手順 1 の「形が合わない写真」の断り。順は今のまま（判定 → 一覧 → 合言葉 → 形が合わない写真）。だから `--leave-skipped` つきでも、保全中・形の問題・合言葉が違う、は先に断る。`cmdDelete` の先頭の止めは外し、`--leave-skipped` を `confirmDelete` へ渡す。
  - 残す写真（手順 1 の一覧の、形が合わない写真）は「まだ」に入れない。入れると手順 6〜8 へ進まず、文書と控えが残るため。読みも消しもしない（その持ち主の写真の形でない＝ほかの人の写真かもしれないため。1 回目と同じ）。
  - 出すもの: 「まだのこと」の後に、残した件数と位置（1 回目と同じ位置の名前・置き場所は出さない）と、「道具では消していない。手順書の 5 章」の 2 行を足す。文書と控えを消した後は、この行が位置の最後の手がかり。
  - 終了コード: 残した写真が 1 件以上なら、「まだ」が無く最後の読み直しが全部 0 でも 1（6.6）。「続きから」の 1 行は、今のまま「まだ」があるときだけ出す（残しただけのときに `delete` を案内すると、文書も控えも無いので「見つからない」になるため）。
  - 合言葉は変えない（形が合わない写真の位置は入れない）。文書から来る物は、文書の指紋で変化を拾える。控えから来る物は、道具しか書かない。1 回目の後に 0 件になった変化は、1 行目で止まる。
  - `skippedCount` は、文書があるときは読まない（文書から形が合わない写真をそのまま数えるため）。欄が無ければ「（無い）」、0 以上の整数でなければ「（形が合わない）」を、数の代わりに出す（`shown` の決まり。読むだけ・断らない）。

## 写真 1 枚の移し方・戻し方

- 元の場所: `{posts|thumbnails|originals}/{uid}/{public|followers|private}/{ファイル名}`（**今の形**）。2026-01-16 より前の投稿は、公開範囲の段が無い `{posts|thumbnails}/{uid}/{ファイル名}`（**古い形**。`PostImageSource.swift` の注記と、当時の `PostViewModel.swift` の書き込みで確かめた）
- 先（運営だけの場所）: `moderation/{uid}/{postId}/` の下に、元の場所から uid の段を抜いたもの。今の形は `moderation/{uid}/{postId}/posts/public/{ファイル名}`、古い形は `moderation/{uid}/{postId}/posts/{ファイル名}` のようになり、段の数で元の場所に戻せる。Rules に書いていないので、既定で拒否される見込み（要確認 1）。先頭を uid にするのは、退会の手順書の一覧に `moderation` を足すだけで済むため。

### 状態の表

| 元 | 先 | 移す（`hide`・`takedown`） | 戻す（`restore`） |
|---|---|---|---|
| あり | なし | 写す → 読み戻す → 元を消す → 元が無いことを読み直す | 何もしない（移す前に止まった分。元のまま使える） |
| あり | あり（中身が同じ） | 下の 4 の確かめをしてから、元を消す → 読み直す。先に鍵が付いていたら、先を消して写し直す | 元の属性と鍵が、先から戻したときと同じかを、下の 4 と同じ比べ方で確かめる。同じなら何もしない（先は後始末で消す）。違えば「まだ」にして、公開範囲を変えない |
| あり | あり（中身が違う） | その写真は触らずに知らせる。ほかの写真は続ける。1 で終わる | 公開範囲を変えずに 1 で終わる |
| なし | あり | 済み（`moved`） | 写す → 読み戻す |
| なし | なし | `missing` と書く（控えが `planned` のときだけ。`moved` なら書き換えずに「まだ」・作業 5.3 の前に利用者が決めた） | 控えが `missing` なら飛ばす。それ以外なら、公開範囲を変えずに 1 で終わる（隠す途中で止まっていた場合は、`hide` をもう一度流して `missing` を書いてから `restore` を流す。その 2 行を出す。控えが `moved` なら `hide` でも書き換わらないので、コンソールで確かめる） |

- 「中身が同じ」は、大きさと crc32c が同じこと。md5Hash は両方にあるときだけ比べる。
- 続きからの判定は、控えの `state` でなく、Storage に実在するかで決める。`state` を判定に使うのは、戻すときの「両方なし」だけ。

### 写すときの決まり

1. 元の属性を読む（世代・大きさ・crc32c・md5Hash・contentType・cacheControl・contentDisposition・contentEncoding・contentLanguage・カスタム属性）。
2. 元の世代を固定し（`sourceGeneration`）、行き先は「まだ無いとき」だけ（`ifGenerationMatch: 0`）にして写す。属性は全部を明示して渡す。
3. 移すときは、読み取り用の鍵（`firebaseStorageDownloadTokens`）を付けず、値を先の別名のカスタム属性（`heldDownloadTokens`）に持つ。戻すときは逆にする。元に鍵が無かった写真には付けない（4.2・3.5）。
4. 行き先を読み戻し、中身と属性が期待どおりであることを確かめる。移すときは鍵が無いこと、戻すときは鍵が前の値と同じことも見る。違えば、元を消さずに止める。
5. 元を、1 で読んだ世代を条件にして消す。条件に合わなければ「変わっていた」として、その写真は「まだ」に入れる。

- 元を消す門は、4 の確かめだけ。写しの答えが「行き先あり」（412 で行き先がある）でも 4 へ進み、確かめが通れば、写せたときと同じに扱う（SDK の送り直しで 1 回目が通っていた場合を含む）。写しの答えが「変わっていた」か知らない語なら、元を消さずに「まだ」。
- 写す元と消す世代は、1 で読んだ物（`stat` の答え）をそのまま渡す。`stat` が世代の形を確かめているので、ゲートウェイの `copy`・`remove` には確かめを足さない（作業 3.3 の前に利用者が決めた）。
- 4 の比べ方: 中身（大きさと crc32c が同じ。md5Hash は両方にあるときだけ）・ヘッダー 5 つ（有無と値）・カスタム属性（キーの組と値が、移すなら `heldCustom`、戻すなら `restoredCustom` の答えとちょうど同じ）。移すときに先へ生の鍵が無いこと、戻すときに鍵が前の値であることも、この比べに入る。

## Requirements Traceability

U・E は後の「Testing Strategy」の試験。D は文書の読み合わせ、P は「要確認」の番号。

| 要件 | 受け持つ部品・コマンド | 確かめ方 |
|---|---|---|
| 1.1, 1.2, 1.4, 1.6 | `show`・`deadlineOf`・`latestResult` | U5, U6, U14, E8 |
| 1.3, 1.5 | `show`（`readAccountState`・コンソールの場所） | U14, P4 |
| 1.7, 1.8 | `show`（読む口だけを使う） | U14, E6 |
| 2.1, 2.2, 2.3, 2.7 | `takedown`・`hide`・`stop`（順番・段ごとの結果） | U15, U16, E4 |
| 2.4, 2.5, 2.6 | `stop`・`takedown`（相手の決め方） | U16 |
| 2.8 | 状態の表・途中で止まったときの続き方 | U4, U15, U16, U17, E4 |
| 3.1, 3.2, 3.3 | 隠すトランザクション・控え | U15, E1, E4 |
| 3.4, 3.5 | `restore`・写すときの決まり | U17, E2, E4, P5 |
| 3.6, 3.7 | `restore`（`fingerprintFields`・`recordFingerprints`・`diffFields`・`latestResult`） | U3, U3a, U5, U17 |
| 3.8 | `unstop`（投稿と別・`--uid`） | U16 |
| 4.1, 4.4 | `collectPhotos` | U1, U15, E2 |
| 4.2 | 写すときの決まり（鍵・元を消す） | U9, E2, P5 |
| 4.3 | 運営だけの場所 | E1 |
| 4.5 | 状態の表・`PostPhotoGateway` | U4, U9, U10, E3 |
| 4.6, 4.7 | 移した後の読み直し・`restore` と `delete` の後始末 | U15, E4, E5 |
| 5.1, 5.2, 5.3, 5.6 | `posts`（控え・`--uid` からも引く） | U20, E8 |
| 5.4 | `stop`・`takedown` の出力 | U16 |
| 5.5 | 全コマンド（通報の有無を前提にしない） | U14, U15, U18, U19 |
| 6.1, 6.2, 6.3 | `delete` の 1 回目・`confirmWord` | U7, U18, E5 |
| 6.4, 6.5, 6.6 | `delete` の 2 回目の順番 | U18, E5 |
| 6.7, 6.8 | `delete`（`latestResult`・控えから消す） | U5, U18, E6 |
| 7.1, 7.3, 7.6 | `review` | U19, E9 |
| 7.2, 7.4, 7.5 | `parseArgs`（3 種類だけ）・`latestResult`・`review`（控えにも書く） | U5, U12, U17, U18, U19 |
| 7.7, 7.8 | `pending` | U19, E8 |
| 8.1, 8.2, 8.3, 8.4 | `main`・`parseArgs`・`findEmulatorEnv` | U12, U13 |
| 8.5, 8.6, 8.7 | 出力の組み立て・`errorKind` | U21 |
| 9.1, 9.2, 9.3, 9.4, 9.5, 9.6, 9.7, 9.8 | 手順書の章立て | D, P7 |
| 10.1, 10.2, 10.3, 10.4, 10.5 | `buildReportPayload`・反映の順番（道具は知らせに頼らない） | U22, D |
| 11.1, 11.2 | ファイルの表（アプリの処理と Rules は無い） | E1, D |
| 11.3, 11.5, 11.6 | 守る境界。おすすめ・そらとも・退会のコードは変えず、`functions/` で変えるのは知らせの本文だけ | 今ある試験が、期待を変えずに通る（`reportDiscord.test.js` だけは後の表のとおり）, D |
| 11.4 | `recountPosts` | U15, E7 |
| 11.7 | 試験の柵（ループバックと `demo-`） | U13, E1 |
| 11.8 | 「断る試験と、断らない対照」の表 | U12, U13, U16, U17, U18 |

## Components and Interfaces

### postModerationCore（純関数）

```js
/**
 * @typedef {"posts"|"thumbnails"|"originals"} PhotoKind
 * @typedef {"public"|"followers"|"private"} Visibility
 * @typedef {"no_violation"|"violation"|"hold"} ReviewResult
 * @typedef {"planned"|"moved"|"missing"} PhotoState
 * @typedef {{ kind: PhotoKind, path: string, heldPath: string }} PhotoRef
 * @typedef {{ data: Record<string, unknown>, createTime: unknown, updateTime: unknown }} ReportSnap
 *   通報 1 件（文書の中身と、スナップショットの作成時刻・更新時刻）
 * @typedef {{ path: string, generation: string, size: number, crc32c: string, md5Hash: string|null,
 *   headers: { contentType?: string, cacheControl?: string, contentDisposition?: string,
 *              contentEncoding?: string, contentLanguage?: string },
 *   custom: Record<string, string> }} PhotoObject
 */
/** 文書から写真を集める。skipped は、形が合わない物の位置の名前だけ（値は入れない）
 *  @returns {{ photos: PhotoRef[], skipped: string[] }} */
function collectPhotos(postData, { ownerId, postId, bucketName }) {}
/** 運営だけの場所の名前から、元の場所の名前を作る（heldPath の逆）。形が違えば null @returns {string|null} */
function originalPathOf(heldPath) {}
/** 最上位の項目ごとの指紋（likesCount・commentsCount・visibility は除く） @returns {Record<string, string>} */
function fingerprintFields(postData) {}
/** 控えに書く指紋（作業 5.2a）。知っている項目（KNOWN_POST_FIELDS）は fingerprintFields と同じく 1 つずつ、
 *  ほかの項目はまとめて OTHER_FIELDS_KEY（"(others)"）の 1 つ。ほかの項目が無ければ fingerprintFields と同じ地図
 *  @returns {Record<string, string>} */
function recordFingerprints(postData) {}
/** 違う項目。知っている名前だけを返し、ほかは数だけ @returns {{ names: string[], otherCount: number }} */
function diffFields(before, after) {}
/** 状態の表。original・held は、無ければ null
 *  @param {{ direction: "hold"|"restore", original: PhotoObject|null, held: PhotoObject|null, recordedState: PhotoState }} input
 *  @returns {"copy"|"finish"|"done"|"missing"|"conflict"} */
function decidePhotoStep(input) {}
/** 移す・戻すときのカスタム属性（鍵の付け替え） @returns {Record<string, string>} */
function heldCustom(custom) {}
function restoredCustom(custom) {}
/** 今の結果。同じ時刻で食い違う・値が壊れているときは hold とし、broken を true にする。
 *  通報の結果は「結果の数え方」の決まりで数える。控え（record）は時刻を見ずに数える。控えが無ければ null
 *  @param {{ reports: ReportSnap[], record: Record<string, unknown>|null }} input
 *  @returns {{ result: ReviewResult|null, reviewedAtMs: number|null, broken: boolean }} */
function latestResult({ reports, record }) {}
/** 結果の無い通報のうち、いちばん早いものの 24 時間の期限（無ければ null）。結果の数え方は latestResult と同じ
 *  @param {ReportSnap[]} reports @returns {number|null} */
function deadlineOf(reports) {}
/** 通報 1 件の受け付けた時刻＝文書の作成時刻（createTime）。読めなければ null。期限も show の表示もこれを使う
 *  @param {ReportSnap} report @returns {{ seconds: number, nanoseconds: number }|null} */
function receivedTimeOf(report) {}
/** 通報 1 件が、作った後に書き換えられたか（更新時刻が作成時刻より後。どちらかが読めなければ false）。
 *  「結果の数え方」の 1 行目の判定そのもの。latestResult・deadlineOf と、pending の要確認 10 の件数が使う（作業 7.2）
 *  @param {ReportSnap} report @returns {boolean} */
function writtenAfterCreation(report) {}
/** 合言葉（16 進の 8 桁） @param {"delete"|"accept"} purpose @returns {string} */
function confirmWord(purpose, { objects, fieldHashes }) {}
/** 読める時刻なら秒とナノ秒の組、読めなければ null（コンソールで書いた map は読めない）。post-admin が日時を出す前にも使う
 *  @returns {{ seconds: number, nanoseconds: number }|null} */
function readTime(value) {}
/** 読める時刻をミリ秒にする @returns {number} */
function millisOf(time) {}
```

**集め方の決まり**（4.1, 4.4）

- `images[]` の `storagePath` と `url`、`thumbnailStoragePath` と `thumbnail`、`originalImages[]` の `storagePath` と `url`。書かれた置き場所と URL の両方から集め、重なりを除く。空文字と、サムネイルの欄が無いことは「無い」と扱う。
- URL は、`firebasestorage.googleapis.com` と、渡された `bucketName` のものだけを解く。
- 上の「今の形」（4 段）か「古い形」（3 段）にちょうど合い、2 段目が `ownerId` のものだけを `photos` に入れる。ほかは `skipped`。iOS の `AccountStoragePaths` を手本にしつつ、古い形（3 段）も受け付ける（4.1）。本体の置き場所も URL も無い写真は `skipped` に数える。

**指紋の決まり**（3.6）: キーを文字の順に並べ、型の印を付けて文字にしてから sha256 を取る。配列の順は保つ。Timestamp は秒とナノ秒、位置は緯度と経度、参照は置き場所で表す。Firestore の値の型は、クラスでなく形で見分ける（`firebase-admin` を読まないため）。

**結果の数え方**（1.2, 1.4, 3.7, 6.7, 7.4・2026-12-19 に利用者が決めた）:

- 通報の `reviewResult`・`reviewedAt` は、文書の更新時刻（`updateTime`）が作成時刻（`createTime`）より後のときだけ読む。前後は秒 → ナノ秒の順に比べ、どちらかが読めなければ読まない。
- 読まない通報は、2 項目の欄が無い通報と同じに扱う（今の結果に数えない・期限の残りに数える）。
- 控え（`moderationRecords`）は運営しか書かないので、時刻を見ずに読む。
- `reviewedAt` と更新時刻の等しさでは決めない（エミュレーターで、サーバーの時刻で書いた `reviewedAt` は更新時刻と同じ値にならなかった・2026-12-19）。
- `post-admin` は、通報の中身（`data()`）だけを Core に渡さない。`show`・`restore`・`delete`・`review`・`pending` のどれも、スナップショットの `createTime`・`updateTime` を添えた `ReportSnap` で渡す。
- 前提: 通報を作った後に書くときは、`reviewResult`・`reviewedAt` の 2 項目を、いつも一緒に書き直す（`review` も、手順書 6・7 章のコンソールの手も）。通報に、ほかの項目を書き換える道や 1 項目だけを書く道を足すときは、この決まりを見直してからにする。

### postModerationStorage（写真のゲートウェイ）

```js
/**
 * @typedef {{
 *   stat(path: string): Promise<PhotoObject|null>,
 *   list(prefix: string): AsyncIterable<string>,
 *   copy(src: PhotoObject, destPath: string, custom: Record<string, string>): Promise<"copied"|"exists"|"changed">,
 *   remove(path: string, generation: string): Promise<"deleted"|"absent"|"changed">
 * }} PostPhotoGateway
 */
/** @param {{ bucket: object, pageSize?: number }} options @returns {PostPhotoGateway} */
function createPostPhotoGateway({ bucket, pageSize }) {}
```

- `stat` が `null` を返すのは 404 だけ。`remove` の `absent` も 404 だけ。条件が合わない（412）は、`copy` なら行き先の有無で `exists`、`remove` なら `changed`。元の世代がもう無いときの `copy` は `changed`。ほかの失敗は投げ直す。
- `stat` は、読めた属性の世代が正の整数でない・大きさが 0 以上の整数でないとき、`null` にせず投げる。SDK は数として読めない世代を黙って捨てるので、そのまま写すと元の世代の固定が外れるため（2026-12-18 に利用者が決めた）。
- `list` の接頭辞は末尾が `/` のものだけ（`functions/soratomoStorage.js` と同じ）。固定のバケット名はここに書かず、`bucket` は `main` か試験が渡す。

### post-admin

```js
/**
 * @typedef {{
 *   db: FirebaseFirestore.Firestore,
 *   auth: { getUser(uid: string): Promise<{ disabled: boolean }>,
 *           updateUser(uid: string, p: { disabled: boolean }): Promise<unknown> },
 *   photos: PostPhotoGateway,
 *   projectId: string, bucketName: string,
 *   nowMs: () => number, serverTimestamp: () => unknown,
 *   deleteField: () => unknown   // 作業 6.2 で足した（restore が欄の無かった古い投稿を戻すときだけ使う）
 * }} PostAdminDeps
 * @typedef {{ lines: string[], exitCode: 0|1 }} CommandResult
 */
/** 足りない・余る・形の違う引数は、何も読み書きする前に ok: false */
function parseArgs(argv) {}
/** cmdShow・cmdTakedown・cmdHide・cmdStop・cmdRestore・cmdUnstop・cmdPosts・cmdDelete・cmdReview・cmdPending は同じ形
 *  @param {PostAdminDeps} deps @returns {Promise<CommandResult>} */
async function cmdShow(deps, { postId }) {}
/** アカウントの状態。「無い」は auth/user-not-found だけ。ほかの失敗は投げ直す。disabled が true・false のどちらでもなければ、分けずに TypeError。
 *  uid が isUid の形でなければ、何も読まずに TypeError @returns {Promise<"usable"|"stopped"|"missing">} */
async function readAccountState(auth, uid) {}
/** アカウントの有効・無効をそろえる（stop・unstop・takedown）。readAccountState で読み、もうその状態なら書かない・無ければ書かない。
 *  書くのは updateUser(uid, { disabled }) だけ。disabled が真偽値でなければ、何も読まずに TypeError。読み書きの失敗は投げる
 *  @returns {Promise<"changed"|"unchanged"|"missing">} */
async function setAccountDisabled(auth, uid, disabled) {}
/** users は全部・publicProfiles は公開だけを数えて update する。記録が無ければ作らない。2 つとも数え終えてから、users → publicProfiles の順に書く。
 *  no_record は update の失敗の code が数の 5 のときだけ（数える側の失敗は、code が何でも投げる）。users が no_record でも publicProfiles は書く。
 *  users の書き込みが 5 以外で失敗したら、publicProfiles は試さずに投げる。件数が 0 以上の整数でなければ、何も書かずに TypeError。
 *  uid が isUid の形でなければ、何も読まずに TypeError
 *  @returns {Promise<{ users: "updated"|"no_record", publicProfiles: "updated"|"no_record" }>} */
async function recountPosts(db, uid) {}
/** 写真 1 枚を運営だけの場所へ移す（「写真 1 枚の移し方・戻し方」）。path と heldPath が同じ写真の組でなければ、何も読まずに TypeError。
 *  ゲートウェイの失敗はそのまま投げる（呼ぶ側が 1 枚ずつ受けて、残りを続ける）
 *  @returns {Promise<{ outcome: "moved"|"missing"|"conflict" } | { outcome: "pending", reason: "changed"|"mismatch"|"remains" }>} */
async function holdPhoto(photos, { path, heldPath }) {}
/** 写真 1 枚を元の場所へ戻す。先は消さない（後始末は restore の仕事）。recordedState は控えの state
 *  @returns {Promise<{ outcome: "restored"|"absent"|"missing"|"conflict" } | { outcome: "pending", reason: "changed"|"mismatch" }>} */
async function restorePhoto(photos, { path, heldPath, recordedState }) {}
/** env・loadDeps・commands（コマンドの名前 → cmd* の表）は試験で差し替える。柵を通るまで loadDeps を呼ばない */
async function main(argv, { env, loadDeps, commands } = {}) {}
```

| 決まり | 中身 |
|---|---|
| 引数の形 | 投稿 ID は `POST_ID_PATTERN`（アプリの投稿 ID は 36 文字の UUID）、uid は `isUid`。どちらも先頭が `-` のものは断る。合言葉は 16 進の小文字 8 桁 |
| `main` の順番 | 引数 → エミュレーターの環境変数 → `loadDeps`（ここで初めて `firebase-admin` を読む）→ `cmd*` |
| 接続 | `applicationDefault()` と固定のプロジェクト・バケットだけ。鍵ファイルやプロジェクト名を受け取る引数は作らない |
| 止める・戻す | `updateUser(uid, { disabled: true })`・`{ disabled: false }`。書き換えるのは `disabled` だけ |
| 数え直し | `count()` で数えて `update()`。記録が無い人は「記録が無いので数えない」、ほかの失敗は「まだ」（`recountPosts` は投げるだけで、「まだ」と出すのは呼ぶ側）。`users`・`publicProfiles` の書き換えで動く Functions は 2 つある（ブロックの一覧・おすすめの欄だけを見る）が、`postsCount` だけの書き換えでは何もしない（アプリの数え直しも同じ書き換えをしている） |
| 写真 1 枚の答え | 閉じた語だけ（置き場所・鍵・ファイル名を入れない）。`moved`＝元が無く先がある／`missing`（移す）＝両方無い（控えに `missing` と書く）／`restored`＝元の場所にそろった／`absent`＝控えが `missing` で両方無い（飛ばす）／`missing`（戻す）＝有るはずの写真が両方に無い／`conflict`＝両方にあって中身が違う（触らない）／`pending` の理由は `changed`（世代が変わった・知らない答え）・`mismatch`（4 の確かめが合わない）・`remains`（消した後も元がある） |

出すもの（日時はどれも日本時間）:

- `show`: 通報の件数・理由・受け付けた時刻、期限までの残り、今の結果と日時、投稿の作成日時・公開範囲・写真の枚数・隠しているか（控えがあるのに公開範囲が `private` でなければ、それも出して `hide` の 1 行を添える）、アカウントの状態、文書と写真のコンソールの場所（移した後は移した先）、次に流す 1 行。
- `takedown`・`hide`: 移した枚数・元の場所に残っている枚数・形が合わない枚数と位置。
- `posts`: 投稿ごとに、投稿 ID・作成日時・公開範囲・写真の枚数だけ。最後に合計の件数。
- `review`: 書く前の今の結果・書いた結果・書いた通報の件数・控えに書いたか・確かめる `show` の 1 行（作業 7.1。「`review` の細部」）。
- `pending`: 隠している投稿（投稿 ID・隠した日時・今の結果・文書の有無・公開範囲が `private` のままか・後始末が残っているか）と、結果の無い通報（投稿 ID・理由・期限までの残り。期限の早い順）。投稿 ID が無い・形が合わない通報は件数だけを出し、コンソールの手へ回す。

`show` の細部（作業 4.1。表と、下の 1〜4 行目は利用者が決めた。ほかは設計で補った）:

| 状態 | 次に流す 1 行 |
|---|---|
| 持ち主か公開範囲の形が合わない・投稿と控えの持ち主が違う | 手順書の 6 章（コンソールで確かめる）だけ |
| 投稿・通報・控えのどれも無い | 出さない（「どれも無い」とだけ出す） |
| 控えあり・戻していない・投稿あり・公開範囲が `private` でない | 下の行の前に `hide` |
| 投稿あり・控えなし | 違反なら `takedown`／違反でなければ `review … --result no_violation`（通報が無ければ、結果を書く所が無いので「流すものは無い」） |
| 投稿あり・隠している | `posts`／違反なら `delete`／違反でなければ `restore` |
| 投稿あり・戻した後（`restoredAt` あり） | `restore`（後始末の続き） |
| 投稿あり・控えの `restoredAt` があるのに時刻として読めない | 手順書の 6 章だけ（`restore`・`delete` を出さない。「隠しているか」の行も「戻した」と読まず、戻した日時の形が合わないと出す。2026-12-26・F1。投稿が無ければ下の「投稿なし・控えあり」の行のまま＝`delete` の 1 回目も文書が無ければこの形を見ないため。「隠しているか」の行はどちらでも形が合わないと出す） |
| 投稿なし・控えあり | `delete` |
| 投稿なし・控えなし・通報あり | `review … --result no_violation`・`violation`・`hold` を 1 行ずつ（「\|」で並べると、貼ったときにシェルのパイプになるため） |
| 今の結果が保全中（壊れた値・食い違いを含む） | 上の行から `restore`・`delete` を外し、「保全中なので戻す・消すは流さない（手順書の 3 章）」を足す |

- 終了コード: 0＝読めた（投稿だけ無いときも 0）。1＝アカウントだけ読めなかった・持ち主か公開範囲の形が合わない（知らない値・`null`）・投稿と控えの持ち主が違う・投稿も通報も控えも無い（投稿 ID の打ち間違いに気付けるように）。投稿・控え・通報の読み込みの失敗は、`main` が受けて種類だけを出して 1。
- `visibility` の欄が無い古い投稿は、アプリと同じく公開と読む（利用者が決めた）。`show` は 0 で「（無い）（アプリは public と読む）」と出し、`takedown` の行も出す。隠すときは、控えの `originalVisibility` に `absent` と書く（作業 5.2 の前に利用者が決めた。「Data Models」の控え）。`show` は、控えの元の公開範囲が `absent` なら「（無かった）（アプリは public と読む）」と出す。
- 写真の枚数は、`images` の要素の数（アプリで見える枚数。サムネイル・元の写真は数えない）。`posts` も同じ数え方にする。
- 通報に書かれた投稿者（`reportedUserId`）が持ち主と違う通報は、件数だけを出す（値は出さない）。`reportedUserId` は、読むアカウントの相手にも使わない（通報した人が書いた値のため）。
- 持ち主は、投稿の `userId` → 控えの `ownerId` の順に決める。`isPrintableId` の形でなければ「形が合わない」とし、アカウントを読まず、置き場所も出さない（`isUid` は名前やメールアドレスの形も通すため）。
- 写真の置き場所は、Storage を読まずに出す（`deps.photos` に 1 回も触れない）。隠していない（控えなし・戻した後で投稿あり）なら `collectPhotos` の元の場所。隠している・投稿が無くて控えがあるなら、控えの `photos` から、`state` が `moved` のものは運営だけの場所、ほかは元の場所に記録の状態を添える。ファイル名が出してよい形でなければ、その段だけを伏せる。形が合わない写真は、投稿の文書から件数と位置だけを出す。置き場所を出した写真は、そのフォルダ（ファイル名を除いた段）のコンソールの URL も出す。同じフォルダは 1 回だけで、形が合わない写真からは作らない（作業 10.5 で URL の形を確かめた後、2026-12-25 に利用者が決めた）。投稿があり、控えの `restoredAt` が時刻として読めないときは、`collectPhotos` の元の場所に加えて、運営だけの場所のフォルダ（`moderation/{uid}/{postId}/` の下）を 1 行とその URL で出す（戻した後かが控えから分からないので、手順書の 6 章で両方の場所を見るため）。写真ごとには出さず、控えの `state` も添えない（`restore` は `state` を書き直さないので、今どこにあるかを言わない）。2026-12-26 に利用者が決めた・作業 11.1 の F1 の続き。
- 通報は受け付けた順に並べる（時刻の読めない通報は先頭）。受け付けた時刻は `receivedTimeOf`（文書の作成時刻）で出し、添え書きは付けない。通報が 0 件なら、期限の行は出さない。受け付けた時刻の読めない通報が結果なしで残っていれば、期限は日時でなく「過ぎたものとして扱う」と出す（`deadlineOf` の 0）。
- 投稿・控え・通報は、`posts/{postId}`・`moderationRecords/{postId}` の `get()` と、`reports where postId ==`（並び順・件数の上限なし。手元で並べる）だけで読む。

`posts` の細部（作業 4.2。1・2 行目は 2026-12-20 に利用者が決めた。ほかは設計で補った）:

- 持ち主の形が合わない・投稿と控えの持ち主が違うときは、一覧を出さず、手順書の 6 章を案内して 1（`show` と同じ）。だから `posts <postId>` は、投稿があっても控えを読む。見るのは持ち主の 2 項目だけで、公開範囲の形では断らない。
- 作成日時が無い・読めない投稿は先頭に置く（`show` の通報と同じ）。ほかは作成日時の新しい順（秒 → ナノ秒）。同じなら投稿 ID の順。
- 相手は、投稿の `userId`（投稿があるとき）→ 控えの `ownerId`（投稿が無いとき）。どちらも無ければ、何も問い合わせず、`posts --uid <uid>` の形を案内して 1。`--uid` のときは文書を読まず、その uid で問い合わせる。投稿・控えの読み込みの失敗は、次の手へ進まずに投げる。
- 頭に 1 行、相手の uid と決め方（投稿の文書の持ち主・控えの持ち主・渡した uid）を出す。uid は `isPrintableId` の形でなければ「（形が合わない）」と出す（`isUid` はほかの形も通すため）。
- 投稿ごとの行は、投稿 ID・作成日時・公開範囲・写真の枚数だけ。投稿 ID は、引数として渡せる形（`POST_ID_PATTERN` で、先頭が `-` でない）でなければ「（形が合わない）」と出し、合計には数える。公開範囲と写真の枚数は `show` と同じ書き方。最後に「合計: N 件」。
- 終了コード: 0＝一覧を読めた（0 件を含む）。1＝相手が分からない・持ち主の形の問題。一覧の読み込みの失敗は、`main` が受けて種類だけを出して 1（0 件と出さない）。
- 読むのは `posts/{postId}`・`moderationRecords/{postId}` の `get()` と、`posts where userId ==`（並び順・件数の上限なし）だけ。書く口・写真の口・Auth は使わない。

`stop`・`unstop` の細部（作業 5.1。1〜3 行目は 2026-12-20 に利用者が決めた。ほかは設計で補った）:

- `stop` は持ち主だけを見る（`posts` と同じ）。持ち主の形が合わない・投稿と控えの持ち主が違うときは、止めずに手順書の 6 章を案内して 1。公開範囲の形では断らない。だから `stop` も、投稿があっても控えを読む。
- `stop` は、止めた後に `reports where postId ==` を読み、`reportedUserId` が持ち主と違う通報の件数を出す（`show` と同じ行）。この読み込みに失敗したら、止めた行は残し、確かめられなかったことと種類を出して 1。
- `stop` でアカウントがもう無いときは、止める必要が無いと出して 0。今から 1 時間後の時刻と `posts --uid` の 1 行は出し、`unstop` の 1 行は出さない。
- `stop` の順番: 投稿と控えを読む → 投稿が無ければ、止めずに理由を出して 1（控えがあれば `delete` の 1 行を添える）→ 持ち主を確かめる → アカウントを読む → 使えるときだけ止める → 通報を読む。アカウントの読み込みと止める書き込みの失敗は投げる（`main` が種類だけを出して 1）。止めた後は投げない（出す行を残すため）。
- 止める・戻す芯は `setAccountDisabled(auth, uid, disabled)`。`readAccountState` で読み、もうその状態なら書かず、アカウントが無ければ書かない。書くのは `disabled` だけ。答えは `changed`・`unchanged`・`missing` の閉じた語。`takedown`（5.4）も同じ芯を使う。
- `unstop` の相手の決め方は `posts` と同じ（同じ関数で決める・12/20 の決定 ①）。投稿も控えも無ければ、何も読まずに `unstop --uid <uid>` の形を案内して 1。`unstop` は通報を読まない。
- `unstop` の答え: 止めていた → 戻して 0／もう使える → 書かずに 0／アカウントが無い → 書かずに 1（前提に合わない）。
- 頭に 1 行、相手の uid と決め方を出す（`posts` と同じ形）。`stop` は、止めた・もう止めてあった・無いのどれでも、今から 1 時間後の時刻（日本時間）を出す。`unstop` は、1 時間後の時刻も次の 1 行も出さない。
- 次の 1 行（`posts --uid`・`unstop --uid`）は、uid が引数として渡せる形（`isUidArg`）で、出してよい形（`isPrintableId`）のときだけ出す。そうでなければ、1 行の代わりに手順書の 6 章を案内する。
- 読むのは `posts/{postId}`・`moderationRecords/{postId}` の `get()`・Auth の `getUser`・（`stop` だけ）`reports where postId ==`。書くのは Auth の `updateUser` の `disabled` だけ。Firestore の書く口と写真の口は使わない。

`hide` の最初の手（隠すトランザクション）の細部（作業 5.2。`absent` の行は 2026-12-20 に利用者が決めた。ほかは設計で補った）:

- 芯は `hideInTransaction(deps, postId)`。`hide`・`takedown`（5.3・5.4）と、`delete` の手順 2 が使う。`hide` を COMMANDS につなぐのは 5.3（写真を移さない `hide` を出さないため）。
- `runTransaction` の中で、投稿 → 控えの順に `tx.get` で読み、判定もその中で行う（外で読んだ値で書かない）。読むのを全部終えてから書く。
- 書かずに答えるとき: 投稿が無い（`no_post`。控えの有無を添える）／持ち主か公開範囲の形が合わない・投稿と控えの持ち主が違う・控えの `photos` が一覧の形でない・控えの `restoredAt` があるのに時刻として読めない（2026-12-26・F1。「戻した後」と読んで控えを書き直すと、元の公開範囲が今の `private` で上書きされるため）（`malformed`。問題の語だけ）。公開範囲の欄が無いのは問題にしない。控えの `photos` を確かめるのは、その一覧に書き足すため（要素ごとに、`path` が文字列・`state` が 3 つの語のどれか）。
- 控えが無い → `tx.create` で作る。`postId`・`ownerId`（文書の `userId`）・`originalVisibility`（欄が無ければ `absent`）・`hiddenAt`（サーバーの時刻）・`fieldHashes`（`recordFingerprints`・作業 5.2a）・`photos`（`collectPhotos` の置き場所を `planned` で）・`skippedCount`（`collectPhotos` の `skipped` の数）。
- 控えがあり、`restoredAt` が無い → `originalVisibility`・`hiddenAt`・`fieldHashes` は書かない。控えに無い写真を `planned` で後ろに足し、`skippedCount` を今の数にする。前の要素は形も `state` も変えない。変わるものが無ければ控えに書かない。
- 控えがあり、`restoredAt` がある → 新しく隠すものとして `tx.set` で書き直す（`restoredAt` は無くなる）。`postId`・`ownerId`・最初の 3 項目・`skippedCount` は今の文書から作り直し、`photos` は前の一覧の置き場所を残して `state` を `planned` に戻し（写真はもう元の場所にあるため。2026-12-20 に利用者が決めた）、無い写真を `planned` で後ろに足す。結果の 2 項目は、あればそのまま引き継ぐ。
- 投稿は、公開範囲が `private` でなければ `tx.update(ref, { visibility: "private" })` だけを書く（欄が無い古い投稿も同じ）。`private` なら投稿に書かない。
- 答え（閉じた語と数・置き場所だけ）: `{ outcome: "hidden", record: "created"|"kept"|"rewritten", madePrivate, addedPhotos, ownerId, photos, skipped }`。`photos` は書いた後の控えの一覧（`{ path, state }`。5.3 が移すのに使う）、`skipped` は形が合わない写真の位置の名前。トランザクションの失敗は投げる（呼ぶ側は、止める・移すへ進まない）。

`hide` の仕上げの細部（作業 5.3。1・2 行目は 2026-12-20 に利用者が決めた。ほかは設計で補った）:

- 控えの `state` を進めてよいのは、`planned` → `moved`・`missing` と、`missing` → `moved` だけ。控えが `moved` の写真が、もう一度流したときに元にも先にも無ければ、控えは書き換えず「まだ」で 1（`restore` も、その写真で止まる。コンソールで確かめる）。
- 一部の写真が「まだ」でも、済んだ写真の `state` は先に控えに書く（済んだ分だけ）。
- 順番: `hideInTransaction` → 控えの写真を、並んだ順に 1 枚ずつ `holdPhoto` で移す → 済んだ写真の `state` を書く → 元の場所と移した先を読み直す → `recountPosts`。`takedown`（5.4）は、隠すトランザクションと写真の間に「止める」を挟んで、同じ部品を使う。`hide` は通報を読まない。
- 断る側: `no_post`・`malformed` は、写真・数え直しに 1 回も触れずに 1（文は `stop` と同じ形。控えだけが残っていれば `delete` の 1 行・形の問題は 6 章）。隠すトランザクションの失敗は投げる（`main` が種類だけを出して 1）。
- 隠した後は投げない（`main` は投げられると行を捨てるため）。写真・`state` の書き込み・読み直し・数え直しの失敗は、1 つずつ受けて「まだ」に入れ、残りを続ける。出すのは種類だけ。
- 移すのは、隠すトランザクションの答えの `photos` の全部（`state` が `moved` の写真も、Storage を読んで確かめる）。運営だけの場所の名前を作れない要素（控えの置き場所の形が合わない）は、`holdPhoto` を呼ばずに「まだ」に入れ、置き場所は出さずに何枚目かだけを出す。
- `state` の書き込みは、控えを読み直すトランザクションの中で、`photos` だけを `update` する（外で読んだ一覧で上書きしない）。控えが無い・`restoredAt` がある・持ち主が違う・一覧の形が合わないときは、書かずに「まだ」。進める要素が無ければ書かない。`skippedCount` は、隠すトランザクションが同じ回の中でもう書いているので、ここでは書かない。
- 読み直しは、全部の写真の元と先を `stat` し直す。出す枚数（運営だけの場所にある・元の場所に残っている・どちらにも無い・読み直せなかった）は、この読み直しから作る。写真の手の答えと読み直しが合わない写真は「まだ」。「済んだこと」の写真の枚数も読み直しの後に作り、読み直しが合わない・読めなかった写真は済みに数えない。
- `recountPosts` は、写真の結果によらず最後に流す（公開範囲を変えたので、公開だけの数が変わるため）。記録が無いのは失敗にしない。
- 終了コード 1 になるもの: 写真が「まだ」・中身が違う・`moved` なのに元にも先にも無い・形が合わない写真が 1 枚以上（投稿の文書から集めた `skipped` と、控えの置き場所の形）・`state` を書けなかった・読み直せなかった・数え直せなかった。
- 次に流す 1 行: 同じ 1 行を流し直せば進みうる「まだ」（写真の世代が変わった・期待と違った・消した後も残る・失敗、`state` を書けなかった・書かなかった、読み直し、数え直し）があれば、同じ `hide` の 1 行（続きから）。流し直しても進まない「まだ」（中身が違う・置き場所の形が合わない・形が合わない写真・`moved` なのに元にも先にも無い）だけなら、1 行の代わりに「コンソールで見る」と出す。いつも `posts <postId>` と `show <postId>`。

`takedown` の細部（作業 5.4。1・2 行目は 2026-12-20 に利用者が決めた。ほかは設計で補った）:

- 通報に書かれた投稿者との食い違いは、最後（写真を移して投稿数を数え直した後）に読む。読むだけの手で、写真を移すのを待たせないため。読めなければ、確かめられなかったことと種類を「まだ」に入れて 1（同じ 1 行を流し直せば進む側）。
- 隠した後に止めるのが失敗したら（アカウントが読めない・書けない）、「まだ」に入れて写真へ進む。止めていないので 1 時間後の行は出さず、続きからの `takedown` の 1 行・`posts <postId>`・`show <postId>` を出す。
- 順番: `hideInTransaction` → `setAccountDisabled(auth, ownerId, true)` → `finishHiding`（写真・`state`・読み直し・数え直し。`hide` と同じ部品）→ `reports where postId ==`。止める相手は、隠すトランザクションの中で読んだ投稿の持ち主（答えの `ownerId`）だけで、外で読み直さない。通報に書かれた投稿者は、相手に使わない。
- 断る側: `no_post`・`malformed` は、Auth・写真・数え直し・通報に 1 回も触れずに 1。文は `hide` と同じ形に「止めない」を足す（`hide` の文は変えない）。公開範囲の形だけが壊れた投稿も、隠せないので止めない（`stop` は止める）。隠すトランザクションの失敗は投げる（`main` が種類だけを出して 1）。
- 隠した後は投げない。止める・通報を読むの失敗も、写真の「まだ」と同じに 1 つずつ受けて、残りを続ける。出すのは種類だけ。
- アカウントの答え: 止めた・もう止めてあった・もう無い（止める必要が無い）は「済んだこと」。「無い」と読むのは `auth/user-not-found` だけ（`readAccountState`）。ほかに「まだ」が無ければ 0。
- 1 時間後の時刻は、止める手の直後に今の時刻を読んで作る（写真を移す時間を足さない・要件 5.4 の「止めた時刻から」）。止めた・もう止めてあった・無い、のどれでも `afterStopLines` で出す（無いときは `unstop` の 1 行を出さない）。
- 次に流す 1 行: 流し直せば進みうる「まだ」（`hide` と同じもの、と止める・通報を読むの失敗）があれば `takedown` の 1 行。コンソールで見るものだけなら、そう出す。その後に 1 時間後の行（止められなかったときは `posts <postId>`）と `show <postId>`。
- 食い違いの行は、読み直しの行の後・次に流す 1 行の前に出す。件数だけで値は出さず、終了コードには数えない（`stop` と同じ）。文は止める手の答えによらず「相手にしたのは投稿の文書の持ち主だけ」とする（止められなかった回・アカウントが無い回に、止めた体の文を出さないため）。

`review` の細部（作業 7.1。1〜4 行目は 2026-12-25 に利用者が決めた。ほかは設計で補った）:

- 書いた後に読み直さない。出すのは、書く前の今の結果（`show` と同じ決め方・書き方）・書いた結果・書いた通報の件数・控えに書いたか・確かめる `show` の 1 行。日時はサーバーの時刻なので、`show` で見る。
- 今の結果が保全中（食い違い・壊れた値を含む）の投稿に別の結果を書くときも、断らずに書く（要件 7.4）。そのときは「保全中を外した」の 1 行を足す。
- 持ち主と形は見ない（控えの持ち主の形が合わない・投稿と控えの持ち主が違う・`restoredAt` がある控えにも書く）。投稿の文書は読まない（文書が無くても書ける・要件 7.3）。
- もう同じ結果が書いてあっても、通報の全件と控えを、新しい日時で書き直す（6 章のコンソールの手と同じ。後から来た通報だけ日時が違う状態を作らない）。
- 順番: 控えの `get` → `reports where postId ==`（`ReportSnap` で `latestResult` に渡す）→ 通報も控えも無ければ、batch を作らずに「書く所が無い」で 1 → 1 つの batch で、通報の全件と控えに `update(ref, { reviewResult, reviewedAt: サーバーの時刻 })` → `commit` を 1 回。
- 書くのは `update` だけ（`set`・`merge` は使わない）。読んだ後に消えた通報や控えを、2 項目だけの文書として作り直さないため（`update` なら、その batch は丸ごと失敗して何も書けない）。控えが無いときに控えを作らない。件数が多くても batch を分けない（上限を超えれば丸ごと失敗して 1）。
- 結果が 3 種類のどれかでなければ、何も読まずに TypeError（`parseArgs` が通した後にしか呼ばれないが、書く口の前で 7.2 を守る）。
- 読み込みと `commit` の失敗は投げる（まだ何も書けていない。`main` が種類だけを出して 1。同じ 1 行をもう一度流せばよい）。
- 保全中を書いたときは「保全中なので、戻す・消すは流さない（手順書の 3 章）」を足す。
- 終了コード: 0＝書いた。1＝書く所が無い・読み込みや `commit` の失敗。
- 読むのは `moderationRecords/{postId}` の `get()` と `reports where postId ==` だけ。書くのは batch の `update` だけ。Auth・写真の口・投稿の文書は使わない。

`pending` の細部（作業 7.2。1〜4 行目は 2026-12-25 に利用者が決めた。ほかは設計で補った）:

- 投稿の文書は `get` で読み、「あるか」と `visibility` の 2 つだけを見る（問い合わせの表の「有無だけを見る」は、中身を出さないという意味に読み直した）。
- 投稿 ID が無い・引数として渡せない形（`POST_ID_PATTERN` に合わない・先頭が `-`）の通報は、結果の無いものだけを件数で数える（7 章の手で結果を書けば数から外れ、0 件で終わりと読めるように）。行には出さない。
- 要確認 10 を数えるため、最後に「作った後に書き換えられた通報: N 件」の 1 行を出す。数えるのは、全部の通報（形の合わない通報も）のうち、Core の `writtenAfterCreation` が true のもの。最初の `review` の後は、結果を書いた通報も入るので 0 でなくなる（文に書き添える）。
- 写真を移し終えていない控え（`state` が `planned` の写真が残る）に、印は付けない（`hide` が止まった回は、その場で終了コード 1 と「まだ」が出ているため）。
- 読む順は、控えの全件（`moderationRecords` の `get`）→ 通報の全件（`select` で `postId`・`reason`・`reviewResult`・`reviewedAt` の 4 項目だけ）→ 控えごとに `posts/{postId}` の `get`（並べた順に 1 件ずつ）。どれかの失敗で投げる（`main` が種類だけを出して 1。行は 1 つも出さない）。通報した人・された人の ID は読まない。
- 隠している投稿は、控えの全部（`restoredAt` のある控えも）。1 件 1 行で、投稿 ID（引数として渡せない形なら「（形が合わない）」）・状態（隠している／戻した・後始末が残っている・戻した日時／控えの `restoredAt` が時刻として読めなければ、隠しているか分からない・戻した日時の形が合わない＝2026-12-26 に利用者が決めた・作業 11.1 の F1 の続き。このときの投稿の文書は「無い／あり」だけで、`hide` を案内しない＝`hide` がこの形で断るため）・隠した日時・今の結果（`latestResult` に、その投稿の通報の全部と控えを渡す。書き方は `show` と同じ）・投稿の文書（無い／あり。隠しているときだけ、`private` のままか、`private` でなければ ⚠️ と `hide` を流し直すこと）。並びは隠した日時の古い順（読めない日時は先頭）、同じなら投稿 ID の順。
- 結果の無い通報は、1 件 1 行（投稿ごとにまとめない）。結果の有無と期限は、1 件ずつ Core の `deadlineOf([その通報])` で決める（`null`＝結果あり・`0`＝受け付けた時刻が読めない）。行は投稿 ID・理由・期限（読めれば `show` と同じ「日時・残り／過ぎた」、`0` なら「受け付けた時刻が読めないので、もう過ぎたものとして扱う」）。並びは期限の早い順（`0` が先頭）、同じなら投稿 ID の順。壊れた結果の通報も、結果の無い側に並ぶ（Core と同じ）。
- 形の合わない通報が 1 件以上なら、「コンソールで確かめて、結果の 2 項目を手で書く（手順書の 7 章）」を添える。並べたものが 1 件以上なら、最後に `show <postId>` の形を添える。
- 終了コード: 0＝読めた（0 件を含む。形の合わない通報や ⚠️ があっても 0）。1＝読み込みの失敗（`main` が受ける）。
- 書く口・写真の口・Auth は使わない。並び順・件数の上限は問い合わせに付けない（複合インデックスを足さない。手元で並べる）。

### 通報の知らせ（functions/reportDiscord.js）

- `buildReportPayload` の `fields` の最後に `{ name: "まず流す 1 行（リポジトリの直下で）", value: "node scripts/post-admin.js show <postId>", inline: false }` を足す。
- 投稿 ID が無い・形が合わない・先頭が `-` のときは、この項目ごと足さない。今の 3 項目・題・脚注・送り先は変えない。
- 載せる値は、今も載せている投稿 ID だけ。ポリシーの Discord の文は変えなくてよい。

### 手順書（docs/post-moderation-manual.md）の章立て

| 章 | 中身 |
|---|---|
| 0. 始める前に | 本番に流すのは、読むだけでも GO を取ってから。ADC のログイン。実際の ID・中身・日時は書かない |
| 1. 判断の基準 | 利用規約の第 3 条（禁止事項）の 11 項目 |
| 2. 手の順番 | 見る → 隠す＋止める → ほかの投稿を見る → 違反なら消す／違反でなければ戻す → 結果を書く → 1 時間後にもう一度一覧。各手に 1 行を添える。見た時点で違反でなければ `review … no_violation` で終える。通報の無い投稿は、消すか戻すかした後は結果を書く所が無いので、書かずに終える |
| 3. 18 歳未満に見えるとき | 消さずに `takedown` → `review … hold` → 専門の窓口へ知らせる → 消す時期は窓口の案内に従う。窓口の欄は、公式の案内で確かめるまで「案」。確かめたら日付を添える |
| 4. 戻す | `restore` と `unstop` は別。`restore` が「違う」で止まったとき（判断 A） |
| 5. 消す前に | 形が合わない写真があれば、文書を消す前にコンソールで見る。その投稿者の写真なら手で消してから、`--leave-skipped` を足して文書を消す |
| 6. 道具が使えないとき | 下の箇条書き。利用者の端末に残った写真の写しまでは消せないこと |
| 7. 残りを見る | `pending` を見る日を決める。投稿 ID の無い通報は、コンソールで確かめて結果の 2 項目を手で書く |

6 章（コンソールで行うとき）の中身:

- 隠す＝`posts/{postId}` の `visibility` を `private` にし、元の値を手元のメモに書く（写真は移せない）。戻す＝メモの値に直す。止める・戻す＝Authentication で、その uid を無効・有効にする。
- 消す＝写真（投稿・サムネイル・元の写真）→ 文書の順。結果を書く＝`reports` の該当の全部の文書に、`reviewResult`（3 種類の値）と `reviewedAt`（日時）を足す。すでに欄があっても、2 項目ともその場の値で書き直す（片方だけを書き換えない。7 章の手も同じ）。
- あとで道具が使えるようになったら、`hide` を流すと写真を移せる。控えの「元の公開範囲」は `private` になるので、`restore` の後にコンソールで元の値にする。

## Data Models

### 控え `moderationRecords/{postId}`（Rules に書いていないので、既定で拒否される見込み。要確認 1）

| 項目 | 型 | いつ書くか | 書き換えてよいか |
|---|---|---|---|
| `postId` | string | 隠すトランザクション | いいえ |
| `ownerId` | string | 同上（文書の `userId`） | いいえ |
| `originalVisibility` | `public`・`followers`・`private`・`absent`（欄が無かった） | 同上 | いいえ |
| `hiddenAt` | Timestamp（サーバーの時刻） | 同上 | いいえ |
| `fieldHashes` | map（知っている項目の名前 → 指紋。ほかの項目はまとめて `(others)` の 1 つ。`recordFingerprints`・作業 5.2a） | 同上 | いいえ |
| `photos` | array of `{ path, state }` | 同上（`planned`）。写真を移し終えたときに `moved`・`missing` | 足す・`state` を進めるだけ |
| `skippedCount` | number | 隠すたび | はい |
| `restoredAt` | Timestamp（任意） | 公開範囲を戻すトランザクション | いいえ |
| `reviewResult` | 3 種類（任意） | `review` | はい（最後の結果） |
| `reviewedAt` | Timestamp（任意） | `review` | はい |

- 控えを作る書き込みと `visibility: "private"` は、1 つのトランザクション（3.2）。読むのを先、書くのを後にする。
- 控えを消すのは、`restore` と `delete` の最後だけ。だから控えがある間は「対応が終わっていない」と読める。
- `restoredAt` が時刻として読めない控えは形の問題として扱い、`restore`・`hide`（`takedown` と `delete` の手順 2 を含む）は書かずに断る。`delete` は、投稿の文書があれば 1 回目から断る。`show` は、投稿の文書があれば 6 章だけを案内する（2026-12-26・F1）。
- `restoredAt` がある控えは「隠していない・後始末が残っている」。この状態で `hide` を流したら、新しく隠すものとして控えを書き直す（`photos` は前の分の置き場所も残して `state` を `planned` に戻し、結果の 2 項目は引き継ぐ）。
- `originalVisibility` の `absent` は、`visibility` の欄が無い古い投稿を隠したときの印（作業 5.2 の前に利用者が決めた）。`restore` は、この印なら `visibility` を書かずに欄を消し、文書を隠す前と同じに戻す。控えの欄そのものを省く形にはしない（手で作った控え・壊れた控えと見分けるため）。

### 通報の記録 `reports/{reportId}`（項目を 2 つ足す）

- `reviewResult`（`no_violation`・`violation`・`hold`）と `reviewedAt`（サーバーの時刻）。書くのは `review` だけ。名前はそらともの `soratomoReports` と同じ。通報の全件と控えを、1 つの batch・同じ時刻で書く。
- **今の結果**＝通報と控えのうち、`reviewedAt` がいちばん新しいもの。同じ時刻で食い違う・値が壊れているときは「保全中」として扱う（戻す・消すを断る側）。通報の 2 項目は、文書を作った後に書かれたものだけを数える（「postModerationCore」の「結果の数え方」）。

### 問い合わせ（複合インデックスは増やさない）

| 使う所 | 形 |
|---|---|
| `show`・`stop`・`takedown`・`review`・`restore`・`delete` | `reports where postId ==` |
| `pending` の通報 | `reports` を、要る項目だけ `select` して全件（`functions/dailyPick.js` に前例） |
| `pending` の控え | `moderationRecords` を全件。投稿の文書は有無と `visibility` だけを見る（中身は出さない。作業 7.2 の前に利用者が決めた） |
| `posts` | `posts where userId ==` を並び順なしで読み、手元で新しい順に並べる。`createdAt` の無い文書も落とさない |
| 数え直し | `posts where userId ==`（全部）と、`visibility == public` を足したもの（公開だけ）の `count()`。アプリと同じ条件 |
| 受け付けた時刻 | 文書の作成時刻（`createTime`）だけ。`createdAt` は使わない（2026-12-19 に利用者が決めた） |

## Error Handling

| 起きること | 道具の動き | 終了コード |
|---|---|---|
| 引数の形が違う | 使い方を出す。何も読まない | 2 |
| エミュレーターの環境変数がある | 名前だけを出して止まる。`firebase-admin` を読まない | 1 |
| 投稿が無い（`takedown`・`hide`・`stop`） | 何も書かず、止めず、理由を出す。控えが残っていれば `delete` の 1 行を添える | 1 |
| 投稿の持ち主か公開範囲の形が壊れている・持ち主が控えの `ownerId` と違う（`stop`・`unstop`・`posts` は持ち主だけを見る）・控えの写真の一覧の形が壊れている（`hide`・`takedown`） | 書かずに止まり、手順書のコンソールの章を案内する | 1 |
| 隠すトランザクションの失敗 | 止める・移すへ進まない | 1 |
| アカウントがもう無い（`stop`・`takedown`） | 止める必要が無いと出し、残りを続ける | 0（ほかに「まだ」が無ければ） |
| 写真の一部が移せない・形が合わない写真がある | 残りを続け、「まだ」と位置を出す | 1 |
| コマンドの表の「前提」に合わない（保全中・中身が違う・合言葉が違う・書く所が無い） | 書かずに、理由と次の 1 行を出す | 1 |
| `show` の途中でアカウントだけ読めない | 読めた分は出し、読めなかったことと種類を出す | 1 |
| 一覧・検索の失敗 | 0 件と出さず、失敗と種類を出す | 1 |

- 自前の `PostAdminError` は固定の文言だけを持ち、本文を出す。ほかのエラーは `code`（無ければ名前）だけを出す。
- 記録の値は、形を確かめてから出す。合わなければ「（形が合わない）」。知らない項目の名前は数だけ。ファイル名は、英数字と `.`・`_`・`-` だけのときに出す。

## 公開の文の直し

原本は `SettingsView.swift` の `privacyPolicyText`。`hosting/privacy/index.html` は `scripts/build-privacy-policy-html.py` で作る。最終更新日も直す。反映は、`review` を本番で使い始める前。**別の GO**。

| 場所 | 今の文 | 新しい文（案） |
|---|---|---|
| ポリシー「9. 通報の記録」 | 投稿を通報したときの記録（通報した人と投稿した人の内部 ID、通報された投稿の内部 ID、通報の理由、受け付けた時刻） | 投稿を通報したときの記録（通報した人と投稿した人の内部 ID、通報された投稿の内部 ID、通報の理由、受け付けた時刻、**開発者が確かめた日時と結果**） |
| ポリシー「8. そらとも」（判断 C） | 通報の記録（通報した人と投稿した人の内部 ID、通報の理由、受け付けた時刻） | 通報の記録（通報した人と投稿した人の内部 ID、通報の理由、受け付けた時刻、**開発者が確かめた日時と結果**） |
| ポリシー「データの保存期間」（1 行足す） | （無い） | 通報などの対応のために非公開にした投稿の写真と、元に戻すための控え：対応が終わるまで、開発者だけが見られる場所で保存し、終わったら元に戻すか削除します。対応の間にアカウントが削除された場合も、対応が終わったときに削除します。専門の窓口に相談している場合は、窓口の案内に従う時期まで保存します |
| 削除の受付ページ「5. 削除の後も保持するデータ」 | 通報の記録（そらともの通報を含む。通報された投稿・通報した人と通報された人・理由・日時） | 通報の記録（そらともの通報を含む。通報された投稿・通報した人と通報された人・理由・日時・**開発者が確かめた日時と結果**） |
| 同じ節（1 行足す・英語の要約にも 1 文） | （無い） | 通報などの対応のために非公開にした投稿の写真と控え：対応が終わるまで保持し、その後に削除します |

作業 12.2 で（2026-12-26）、次の文に直すことにした（判断 B の文と、2 ページの食い違いを避けるための直し。利用者の OK は tasks.md の 12.2）。上の 5 行のうち 1・2・4 行目は案のまま、3 行目と 5 行目は下の表の文に改めた（退会の手順書〔10.3〕で、保全中なら投稿の文書も残すため。文書は `private` になるだけで、開発者だけが見られる場所に置くのは写真と控え）。期間は「削除から 7 日間」と書く（公式は、保持期間が切れるまで完全には消せないとしており、「最大」の根拠が無い）。上書きで置き換わった写真も同じく残る（公式の Soft delete の冒頭）。

| 場所 | 今の文 | 新しい文 |
|---|---|---|
| ポリシーと削除の受付ページの最終更新日 | 2026年11月21日・2026年11月15日 | 公開に反映する日（PR 2 のマージと反映を同じ日にする前提。12.3 では見込みの日を入れ、ずれたらマージの前に直す） |
| ポリシー「データの保存期間」（そらともの行の後に 1 行・判断 B） | （無い） | 削除した写真など（差し替えで置き換わった古い写真を含む）：誤った削除に備えて、削除から7日間はサーバーに残ります。この間、アプリやほかのユーザーからは見えず、開発者だけが元に戻せます。その後に完全に削除されます |
| ポリシー「データの保存期間」（上の表の 3 行目を改める・通報の記録の行の後に置く） | （無い） | 通報などの対応のために非公開にした投稿（写真を含む）と、元に戻すための控え：対応が終わるまで保存し、終わったら元に戻すか削除します。写真と控えは、その間、開発者だけが見られる場所に置きます。対応の間にアカウントが削除された場合も、対応が終わったときに削除します。専門の窓口に相談している場合は、窓口の案内に従う時期まで保存します |
| 削除の受付ページの上のカード | アプリから削除する（すぐに削除されます） | 変えない（手続きがその場で終わる意味で正しい。7 日は 1. と 5. に書く） |
| 削除の受付ページ「1. アプリから削除する」 | 削除はその場で行われ、取り消すことはできません。 | 削除はその場で行われ、取り消すことはできません（削除した写真は、削除から7日間はサーバーに残り、その後に完全に削除されます。5. を参照）。 |
| 削除の受付ページ「2. メールで申し込む」の 3 | 受け付けたことをメールでお知らせし、申し込みから30日以内に削除して、完了をお知らせします。 | 受け付けたことをメールでお知らせし、申し込みから30日以内に削除して（5. のデータを除きます）、完了をお知らせします。 |
| 削除の受付ページ「5. 削除の後も保持するデータ」の頭 | 次のデータは、不正利用を防ぐために削除の後も保持します。 | 次のデータは、削除の後も、それぞれの期間だけ保持します。 |
| 同じ節の通報の行（上の表の 4 行目に、理由を移す） | …理由・日時）：通報を受け付けた日から3年間保持し、その後に削除します | …理由・日時・開発者が確かめた日時と結果）：不正利用を防ぐため、通報を受け付けた日から3年間保持し、その後に削除します |
| 同じ節（上の表の 5 行目を改める） | （無い） | 通報などの対応のために非公開にした投稿（写真を含む）と控え：対応が終わるまで保持し、その後に削除します |
| 同じ節（1 行足す・判断 B） | （無い） | 削除した写真など（差し替えで置き換わった古い写真を含む）：誤った削除に備えて、削除から7日間はサーバーに残ります。この間、アプリやほかの人からは見えず、開発者だけが元に戻せます。その後に完全に削除されます |
| 英語の要約（30 日の文） | we will delete your data within 30 days and notify you. | we will delete your data within 30 days (except the data we retain as described below) and notify you. |
| 英語の要約（通報の文の後に 2 文を足す） | Abuse reports are retained to prevent misuse, even after account deletion, for 3 years from the date they were received, and are then deleted. | Abuse reports, including the date and result of our review, are retained to prevent misuse, even after account deletion, for 3 years from the date they were received, and are then deleted. Posts we have hidden while handling a report (including their photos), and the records needed to restore them, are kept until we finish handling the report and are then deleted. Deleted photos (including older photos replaced by new ones) remain on our servers for 7 days as a safeguard against accidental deletion; during that time they are not visible in the app or to other users, and only the developer can restore them. They are then permanently deleted. |
| 手順書 `docs/post-moderation-manual.md` の 5 章の頭（2 つ足す） | （無い） | 消した写真は、写真の置き場所のソフト削除で 7 日間残る（ふつうの読み取りでは読めず、一覧と復元だけができる。復元には Storage の管理者の権限が要る）。7 日の後に完全に消える。文書は戻せない。道具に写真を戻す手は無い ／ ソフト削除の保持期間を変える・切る・完全な削除を一時停止する前に、ポリシーと削除の受付ページの文を先に直す（新しい期間は、変えた後に消した写真から効く） |
| 退会の手順書 `docs/account-deletion-manual.md`（保全中の人から申し込みが来たときの未決） | 「申し込みから 30 日以内に完了」と完了メールの書き方は、まだ決まっていない | 保全中の分を残して、ほかは 30 日以内に消して知らせる。完了メールには、保全中があってもなくても同じ 1 文「削除の受付ページの「5. 削除の後も保持するデータ」に書いたデータは、それぞれの期間だけ保持し、その後に削除します。」を入れる（保全中だと相手に伝わらないようにするため） |

## Security Considerations

- 接続先は 1 つのプロジェクトと 1 つのバケットに固定。認証は ADC だけ。
- 道具は Admin SDK で動き、Rules を通らない。そのため、断る判定はすべて道具の中で行い、書く前に終える。
- 控えと運営だけの場所は、対応が終わったら空にする。控えには写真・キャプション・鍵の値を入れない（項目の指紋だけ）。
- L4 の操作なので、実装の後に `/review-full`、続けて `/security-review` を流す。

### リスクの表

| 起きること | 気づき方 | 防ぎ方 | 戻し方 |
|---|---|---|---|
| 別の投稿・別の人を隠す・止める | `show` と出力の投稿 ID・uid | 相手は投稿の文書からだけ決める。手順書は「見る」を先にする | `restore <postId>`・`unstop --uid <uid>` |
| 写真を移す途中で止まる | 出力の「まだ」と終了コード 1 | 読み戻すまで元を消さない | 同じ 1 行をもう一度 |
| 戻したのに、アプリで写真が出ない | 戻すときの読み戻し・本番の 1 往復（要確認 5） | そろうまで公開範囲を変えない・先を消さない | 先が残っていれば、同じ 1 行をもう一度 |
| 消してはいけないものを消す | 1 回目の一覧 | 2 回流し・保全中は断る・対象が変われば断る | **文書は戻せない**。写真はバケットの設定しだい（要確認 6・判断 B） |
| 消し残す | 最後の読み直しと終了コード 1 | 写真が残れば文書を消さない | `delete <postId>` からやり直す |
| 隠したまま忘れる | `pending` | 控えを、対応が終わるまで残す | `restore` か `delete` |
| 隠している間に、本人が投稿やアカウントを消す | `pending` の「投稿の文書なし」 | 控えだけで消せるようにする | `delete <postId>` |
| 投稿数がずれる | 出力の「まだ」 | アプリと同じ数え方 | 同じ 1 行。アプリもプロフィールを開いたときに数え直す |
| 知らせの直しで、通報の知らせが届かなくなる | 反映の後に、試しの通報で 1 回見る | 単体の試験。今の 3 項目は変えない | 直しを取り消して、もう一度反映（GO） |
| ポリシーより先に結果を書き始める | 反映の順番の表 | 段 2 の前に `review` を本番で流さない | 足した 2 項目を、コンソールで消す |

## Testing Strategy

どの試験も、わざと壊して赤くなることを 1 回確かめてから「通った」と書く。作り物の ID だけを使い、本番の文書の写しを置かない。

### 単体（`npm test`・Firebase に触らない）

| 記号 | 見ること |
|---|---|
| U1 | 写真の集め方。置き場所だけ・URL だけ・両方・空文字・サムネイル・元の写真・古い形（3 段）。段の数・種類・持ち主・公開範囲・バケットが違うものは位置だけ |
| U2 | 元の場所と運営だけの場所の名前が、往復で同じになる（今の形と古い形） |
| U3 | 指紋。キーの順が違っても同じ／Timestamp が 1 ナノ秒違えば違う／配列の順が違えば違う／いいね・コメントの数と公開範囲は入らない |
| U3a | 控えに書く指紋（作業 5.2a）。知らない項目が無ければ U3 と同じ地図／知らない項目はまとめて 1 つ（値・名前・有無が変われば変わる）／知らない項目の数によらず鍵の数が変わらない |
| U4 | 状態の表の全部の行（移す・戻すの両方） |
| U5 | 今の結果。後から書いた方が勝つ・同じ時刻で食い違う・壊れた値・まだ無い。通報は作った後に書かれた 2 項目だけを数える（作成と更新の時刻が同じ・どちらかが読めない → 数えない。対照: 更新が 1 ナノ秒後なら数える）。控えは時刻を見ずに数える |
| U6 | 期限。結果の無いものの中で最も早い・過ぎた・作成時刻が読めない・全部に結果がある。受け付けた時刻は作成時刻だけ（`createdAt` は見ない）。作った後に書かれていない結果は、結果の無い側に数える |
| U7 | 合言葉。同じ対象なら同じ／世代が 1 つ違えば違う／いいねの数だけなら同じ／`delete` 用と `--accept` 用は違う |
| U8 | 日本時間の表し方（日付をまたぐ場合） |
| U9 | 写しの要求に、世代の固定・行き先の条件・全部の属性が入り、鍵が別名になる |
| U10 | 404 と 412 の読み分け。403・500・code なしは投げ直す |
| U11 | 一覧のページ送り・末尾が `/` でない接頭辞を断る |
| U12 | `parseArgs`。全コマンドの、通る形と断る形 |
| U13 | `main`。環境変数があれば `loadDeps` を 1 回も呼ばない・無ければ呼ぶ。接続先は固定の値 |
| U14 | `show`。通報あり・なし・投稿なし・隠した後。書く口を 1 回も呼ばない。作った後に書かれていない 2 項目は、今の結果に出さず、期限に数える（対照: 作った後に書かれていれば出す） |
| U15 | `takedown`・`hide`。順番・隠すのに失敗したら進まない・途中の失敗で残りを試す・もう一度流す・控えの最初の値が変わらない |
| U16 | `stop`・`unstop`。相手の決め方・食い違い・もう止めてある・投稿が無くなった後の `--uid` |
| U17 | `restore`。断る・通す・途中から・`--accept` |
| U18 | `delete`。2 回流し・途中の失敗・文書が先に無い・保全中・形が合わない写真と `--leave-skipped` |
| U19 | `review`・`pending`。通報だけ・控えだけ・両方・どちらも無い。期限の早い順・投稿 ID の無い通報の数 |
| U20 | `posts`。0 件と失敗を分ける・控えと `--uid` から引く・`createdAt` の無い文書も並ぶ |
| U21 | 全コマンドの出力に、目印のキャプション・表示名・URL・鍵・位置・エラーの本文が 1 度も出ない |
| U22 | 知らせ。項目が足される・ID が使えないときは足されない・今の 3 項目の値は同じ |

### 断る試験と、断らない対照（要件 11.8）

断る側だけでは「いつも断る」でも緑になる。必ず 2 つを組にし、断る側では**書く口と消す口が 1 回も呼ばれない**ことを見る。

| 断る場面 | 断る側 | 断らない側（対照） |
|---|---|---|
| 投稿が無い | `takedown`・`stop` → `updateUser` 0 回・1 | 投稿がある → 1 回・0 |
| 保全中 | 最後の結果が `hold` → `restore`・`delete` とも 1 | 最後の結果が `no_violation`・`violation` → 進む |
| 保全中（通報なし） | 控えだけに `hold` → 1 | 控えに結果なし → 進む |
| 確認が無い | `delete <postId>` だけ → 消す口 0 回・合言葉が出る | 出た合言葉を付ける → 全部消えて 0 |
| 形が合わない写真 | 1 枚ある・`--leave-skipped` なし → 消す口 0 回・1 | `--leave-skipped` あり → ほかは消え、残りの件数を出して 1。1 枚も無い → 全部消えて 0 |
| 対象が変わった | 一覧の後に写真の世代・文書を変える → 1・新しい合言葉 | いいねの数だけ変える → 消える |
| 中身が変わった | キャプションを変える → `restore` は 1・`caption` の名前だけ出る | 変えない → 戻る |
| 引数の形 | 足りない・余る・先頭が `-`・知らない結果 → 2・`loadDeps` 0 回 | 正しい形 → `cmd*` に届く |
| エミュレーターの設定 | `_EMULATOR_HOST` で終わる変数が 1 つ → 1・`loadDeps` 0 回 | 変数なし → `loadDeps` 1 回 |

### エミュレーター（`npm run test:emulator`・`demo-` のプロジェクト）

先頭に柵を置く: Firestore と Storage の宛先がループバックで、プロジェクトが `demo-` で始まるときだけ動く。違えば、`firebase-admin` を読む前に失敗で止める。`FIREBASE_AUTH_EMULATOR_HOST` は立たないので、Auth は偽物（`getUser`・`updateUser`）を差し込む。`bucketName` は試験のものを渡す。

| 記号 | 見ること | 要確認 |
|---|---|---|
| E1 | `moderation/` と `moderationRecords` を、本人・他人・未ログインが読めない・書けない・一覧できない。対照: 公開の写真と投稿は読める | 1 |
| E2 | 移すと、前の URL で読めない（今の形の公開は 404・古い形は 403）・先に鍵が無い。戻すと、同じ URL で読め、contentType と中身が同じ。今の形と、URL しか書かれていない古い形の両方 | 2 |
| E3 | 要確認 3 が外れたので、エミュレーターでは見ない（2026-12-18 に利用者が決めた）。代わりに、偽のゲートウェイに 412 を返させ、行き先があれば写さず、世代が変わっていれば元を消さないことを見る（単体）。本番で 412 が返ることは、`research.md` の公式文書を根拠にする | 3 |
| E4 | `takedown` → もう一度 → `restore` で、文書が元と全部同じ（`createdAt`・`updatedAt` を含む）。控えと運営だけの場所が 0。作業 5.2 で、隠すトランザクションの分を先に見る（投稿は `visibility` だけが変わる・もう一度流しても控えと投稿に書かない・片方の書き込みが失敗したら、投稿も控えも変わらない） | — |
| E5 | `delete` の 2 回流し。途中で失敗させて続きから。最後に写真・文書・控えが 0 | — |
| E6 | 隠した後に文書が無くなっても、`show`・`pending`・`delete` が動く | — |
| E7 | 投稿数が正しい。記録の無い人では文書を作らず、失敗にしない | 8 |
| E8 | `reports`・`posts` の問い合わせ。`createdAt` の無い投稿も並ぶ。本物のスナップショットの作成時刻・更新時刻で、作った後に書かれていない 2 項目は今の結果に数えず期限に数える（対照: 作った後に書けば数える）。通報は Admin で置く | — |
| E9 | `review` が全件と控えに同じ時刻で書き、元の 5 項目と文書の数が変わらない | — |

### 期待を変える試験（旧 → 新）

| 試験 | 旧 | 新 | 理由 |
|---|---|---|---|
| `functions/reportDiscord.test.js`「送るもの」の項目名の並び | `理由`・`投稿ID`・`Firebase コンソール` の 3 つ | 最後に「まず流す 1 行（リポジトリの直下で）」を足した 4 つ | 要件 10.1 で項目を足すため。変えるのはこの 1 か所だけ。2026-12-18 に、設計の承認と一緒に利用者が承認した |
| `scripts/postModerationCore.test.js` U5 の全部 | `latestResult([通報と控えの中身…])` | `latestResult({ reports: [ReportSnap…], record })`。結果のある通報は、更新時刻を作成時刻より後にする。期待の値は同じ | 結果の数え方を変えたため（下の 3 行も同じ。2026-12-19 に利用者が承認した） |
| U6 の結果のある通報（いちばん早い期限・全部に結果がある・壊れた結果の対照） | 通報は中身と作成時刻だけ | 更新時刻を足す（作成時刻より後）。期待の値は同じ | 足さないと、結果の無い通報に変わるため |
| U6 の受け付けた時刻の 2 本（「createdAt が読めなければ createTime」「createTime も読めなければ 0」） | `createdAt` を先に読み、読めなければ作成時刻。対照は「`createdAt` が読めれば、作成時刻より早くても遅くても `createdAt`」 | 作成時刻だけを読む。`createdAt` が読めても読めなくても、期限は作成時刻から。旧の対照は逆になる | 受け付けた時刻を作成時刻だけにしたため |
| U6「期限は受け付けた時刻 ＋ 24 時間」 | 時刻を `createdAt` で渡す（作成時刻は無し） | 作成時刻で渡す。期待の値は同じ | 同上 |
| `scripts/post-admin.test.js` U14 の結果のある通報（保全中・期限の「結果あり」） | 通報の偽物に更新時刻なし | 更新時刻を足す。期待の行は同じ | 足さないと「まだ無い」に変わるため |
| U14 の受け付けた時刻を動かす 2 本（通報ありの並び・期限の「過ぎた」） | `createdAt` で時刻を動かす | 作成時刻で動かす。期待の行は同じ | 受け付けた時刻を作成時刻だけにしたため |
| U14 の期限の並び（`createdAt` の無い通報）・E8 の 1 本目 | 受け付けた時刻に「（文書の作成時刻）」を添える。E8 の `createdAt` のある通報は `createdAt` の時刻で出る | 添えない（いつも作成時刻なので）。E8 の通報は 2 件とも、本物の文書の作成時刻で出る | 同上 |
| `scripts/post-admin.test.js` U15「控えなし・公開」と「restoredAt のある控え」の控えの指紋 | `fingerprintFields(post)` で作った期待 | `recordFingerprints(post)` で作った期待。この 2 本の投稿は知っている項目だけなので、期待の値は同じ | 作業 5.2a で控えの指紋の作り方を変えたため（期待も同じ関数で作る。2026-12-20 に利用者が承認した） |
| `scripts/post-admin.emulator.test.js` 5.2 E4「控えなし・公開」と「restoredAt のある控え」の控えの指紋 | `fingerprintFields(seeded[…].data)` で作った期待 | `recordFingerprints(seeded[…].data)` で作った期待。同じく期待の値は同じ | 同上 |
| `scripts/post-admin.test.js`「U15 hide: コマンドの表の hide は cmdHide（takedown はまだ作っていない）」 | `COMMANDS.takedown` が `notBuiltYet`。題に「takedown はまだ作っていない」 | `COMMANDS.takedown` が `cmdTakedown`。題は「hide は cmdHide・takedown は cmdTakedown」（次の作業で同じ形にならないよう、まだ作っていないコマンドは題に書かない） | 作業 5.4 で takedown をコマンドの表につないだため（2026-12-20 に利用者が承認した） |
| `scripts/post-admin.test.js`「U17 restore（断る側・コマンドの段）」の「中身が違う」 | 口の順は判定の読む口だけ（`restoreGateOps()`）。題は「判定だけ読んで写真にも書く口にも触れずに 1」 | 判定の読む口の後に、合言葉のために運営だけの場所の写真 3 枚を読む口（`stat`）が続く。ほかの 3 つの場面は旧のまま。題は「判定だけ読んで（中身が違うときは合言葉のために写真を読むだけで）書く口・写す口・消す口に触れずに 1」 | 作業 6.3 で、合言葉に写真の世代を入れると決めたため（中身が違うと分かった後に写真を読む。2026-12-25 に利用者が承認した） |
| `scripts/post-admin.test.js`「U18 delete --confirm（8.2 まで）」 | `--confirm` だけも `--leave-skipped` つきも、deps に触れずに「まだ作っていない」で 1。題に「8.2 まで」 | `--leave-skipped` つきだけが、deps に触れずに「まだ作っていない」で 1。`--confirm` だけの側は、8.2 の消す試験に任せてこの試験から外す。題にまだ作っていない作業の番号を書かない | 作業 8.2 で `--confirm` を作ったため（2026-12-25 に利用者が承認した） |
| `scripts/post-admin.test.js`「U18 delete --leave-skipped: deps に触れずに「まだ作っていない」で 1（何も読み書きしない）」 | `--leave-skipped` つきは、deps に触れずに「まだ作っていない」で 1 | この試験を外す。`--leave-skipped` つきは、作業 8.3 の試験（形が合わない写真を残すと決めて消す・0 件なら「要らない」で断る・文書が無く控えだけ）で見る | 作業 8.3 で `--leave-skipped` を作ったため（2026-12-25 に利用者が承認した） |
| `scripts/post-admin.test.js` の偽のサーバーの時刻（`HIDE_SERVER_TIME`。偽の `serverTimestamp()` が返す印）| ふつうのオブジェクト `{ fake: "serverTimestamp" }`（凍らせたもの）。Core の `readTime` では読めない | 目印の欄 `fake: "serverTimestamp"` を残したまま、秒・ナノ秒・`toMillis` を持つ専用の形の 1 個（凍らせたもの。`readTime` で読める）。期待の値は変えない | 作業 11.1 の F1 で、読めない `restoredAt` を形の問題にしたため。旧の印のままだと、`restore` が書いた `restoredAt` を後始末が「読めない」と読み、正しいコードでも控えを消さずに赤になる（本物の Firestore は、書いた後に時刻として読める）。目印の欄を残すのは、ほかの時刻と比べたときに取り違えないため（値を private に持つ時刻の形どうしは、strict の比較で同じと読まれる）。2026-12-26 に利用者が承認した |
| `scripts/post-admin.test.js` U15 hideInTransaction の形の問題の「restoredAt のある控えの写真の一覧」 | 控えの `restoredAt` が数の `1` | 読める時刻 | 作業 11.1 の F1 の後は、数の `1` も形の問題になり、写真の一覧の形を見る狙いがぼやけるため（期待は同じ。2026-12-26 に利用者が承認した） |

## Migration Strategy（反映の順番と戻し方）

| 段 | すること | 本番に触れるか | 戻し方 |
|---|---|---|---|
| 0 | エミュレーターの実測（要確認 1・2・3・8）。外れたら設計を直して、利用者へ戻す | 触れない | — |
| 1 | PR: 道具・試験・手順書・退会の手順書・スキーマ・`POST_ID_PATTERN` の export | 触れない | PR を取り消す |
| 2 | バケットの設定を見て（要確認 6）、利用者が判断 B を決める。その後に PR: 公開の文（判断 B で足す文も入れる）。その後、Hosting に反映 | **利用者の GO**（設定を見るのも） | 前の文に戻して、もう一度反映（GO） |
| 3 | 読むだけの確かめ: `show`・`posts`・`pending` | **利用者の GO** | 書かないので不要 |
| 4 | 試しの投稿で `hide` → `restore` の 1 往復（要確認 5）。試験用のアカウントで `stop` → `unstop`（要確認 9） | **利用者の GO** | `restore`・`unstop`。駄目ならコンソールで直す |
| 5 | 使い始める。`review` は段 2 の後だけ。`delete` は 1 件ごとに GO | **利用者の GO** | リスクの表 |
| 6 | PR: 通報の知らせ。その後、Functions に反映 | **利用者の GO** | PR を取り消して、もう一度反映（GO） |

- `functions/` の変更は、main に入ると、別の用件の Functions の反映にも乗る。段 6 の PR は、反映する日が決まってからマージする。段 1 の export だけなら、知らせの動きは変わらない。
- アプリの中のポリシーの文は、次の iOS 版で変わる。道具は、アプリの新しい版を待たない。
- 段 5 の最初の `pending` には、今までの通報が全部「結果なし」で並ぶ。1 件ずつ `review` で結果を書く。
- 道具を使うのをやめるときは、先に `pending` の「隠している投稿」を 0 件にする。

## 要確認（まだ確かめていないこと）

| # | 項目 | だれが・いつ・どう | 外れたときの代わり |
|---|---|---|---|
| 1 | 運営だけの場所と控えが、今の Rules で閉じている | 実装の担当・段 0・E1 | Rules の変更が要る（要件 11.2 と当たる）。止めて利用者に聞く |
| 2 | 写した先に鍵が無い・前の URL で読めない（今の形の公開は 404・古い形は 403）・戻すと同じ URL で読める・属性と中身が同じ | 実装の担当・段 0・E2。本番は #5 | 写した後に属性を書き直してから読み戻す。それでも違えば、元を消さずに止める |
| 3 | 世代の条件が、エミュレーターで効く | 実装の担当・段 0・E3 | 試験は偽のゲートウェイで行い、本番の 412 は公式文書を根拠にする |
| 4 | コンソールの Storage のフォルダの URL の形。鍵の無い写真をコンソールで見られるか。コンソールで開くと、写真に鍵が自動で付くことがあるか | 利用者・実装のとき・1 回開く。URL の形は 2026-12-25 に確かめた（作業 10.5）。残りの 2 つは作業 14.1 | URL でなく置き場所の文字を出す。Google Cloud のコンソールの場所を手順書に書く。鍵が付く場合は、戻すときに前の値へ直るので、動きは変えない |
| 5 | 本番の 1 往復（前の URL が読めない → 戻すと、URL・アプリの表示・並び順が前と同じ） | 利用者・段 4・自分の試しの投稿・**GO**。`stop` は自分のアカウントでは試さない | 使い始めずに直す。写真は運営だけの場所からコンソールで戻す |
| 6 | 本番のバケットの、ソフト削除と版の保存の設定 | 利用者・段 2 の文を直す前・**GO**。2026-12-26 に確かめた（作業 12.1・コンソールを読むだけ）: ソフト削除はオン・保持期間 7 日・7 日たつと完全に消える（一時停止していない）。版の保存はオフ | 判断 B を、設定を見てから決める（2026-12-26 に（ア）で書くと決まった） |
| 7 | 専門の窓口の名前と電話番号 | 利用者・手順書を書くとき・公式の案内 | 「案」のまま、確かめていないと書く |
| 8 | 無い文書への `update()` の失敗が `code` 5 で返る | 実装の担当・段 0・E7 | 実測の値に合わせる |
| 9 | 本物の Auth での `stop` → `unstop`（エミュレーターの試験は偽物の Auth） | 利用者・段 4・試験用のアカウント・**GO** | コンソールで無効・有効にする |
| 10 | 本番の通報でも、アプリが作った直後は作成時刻と更新時刻が同じで、作った後に書き換えられた通報が無い（エミュレーターでは同じ・2026-12-19） | 利用者・段 3・最初の `review` の前・**GO**。`reports` のうち、更新時刻が作成時刻より後の文書の数だけを数える（読むだけ・中身は出さない）。0 件のはず。数え方は `pending` の「作った後に書き換えられた通報」の行（作業 7.2 で決めた） | 使い始めずに止める。どの道で書き換わったかを確かめてから、数え方を直す |

## 利用者が決めたこと（2026-12-18）

設計の承認と一緒に決まった。判断 A・C は **（ア）**。判断 B は、本番の設定を見てから決める（要確認 6。2026-12-26 に（ア）で書くと決まった＝この節の最後）。設定は、段 2 で公開の文を直す前に見る（作業の一覧の承認と一緒に、2026-12-18 に利用者が決めた。公開の文の反映を 1 回で済ませるため）。ほかに、次の 2 つも決まった。

- 古い形（3 段）の写真も、隠す・戻す・消すの対象に入れる。
- 形が合わない写真が残る投稿は、何も消さずに止まる。残すと決めたときだけ `--leave-skipped` を足す。

設計の本文は、どれも（ア）で書いた。要件に無く、設計で補った 7 つの点は `research.md` の「設計で補ったこと」に並べた。

段 0 の実測の後（2026-12-18）に、次の 2 つも決まった。

- 要確認 3 は外れた。表の「外れたときの代わり」で進める（世代の条件の試験は偽のゲートウェイ・本番の 412 は公式文書が根拠）。世代の条件の試験は、エミュレーターの試験から外した。
- 古い形の写真は、移した後の前の URL が 403 になる（今の形の公開は 404）。どちらも「前の URL で読めない」として通す。

作業 2 の後（2026-12-18）に、次の 1 つも決まった。

- 写真の属性に世代や大きさが無い・形が違うときは、`stat` が投げて止まる（「postModerationStorage」の節）。

作業 3.1 の前（2026-12-18）に、次の 1 つも決まった。

- `main` に、試験で差し替えるコマンドの表（`commands`）の口を足す（「post-admin」の節）。3.1 の時点でコマンドの処理が無くても、「正しい形 → その処理に届く」を端から端まで試し、4〜8 でコマンドを作っても試験を書き換えずに済ませるため。

作業 3.2 の前（2026-12-18）に、次の 1 つも決まった。

- 「読める時刻」の判定（`readTime`・`millisOf`）は Core から貸し、`post-admin` に写しを書かない（「postModerationCore」の節）。日時を出す判定と、今の結果・期限の判定を 1 つにして、食い違わないようにするため。

作業 3.3 の前（2026-12-18）に、次の 2 つも決まった。

- 写真の手順は、`stat` の答えをそのまま `copy`・`remove` に渡す。ゲートウェイ（`postModerationStorage`）は直さない（「写すときの決まり」）。
- 戻すときの「元あり・先あり・中身が同じ」でも、元の属性と鍵を確かめる（「状態の表」）。確かめないと、後始末で鍵の唯一の控え（先）を消すおそれがあるため。

作業 4.1 の前（2026-12-19）に、次の 4 つも決まった（「post-admin」の「`show` の細部」）。

- `show` の「次に流す 1 行」は、状態の表で出す。道具は違反かを判定しないので、分かれ道では 2 行並べる。
- `show` の終了コードは、投稿・通報・控えが全部無い・持ち主か公開範囲の形が合わない・控えの持ち主と違うときに 1。投稿だけ無いときは 0。
- 「写真の枚数」は、`images` の要素の数（アプリで見える枚数）。`posts` も同じ。
- 通報に書かれた投稿者と持ち主が違う通報は、`show` でも件数だけを出す。
- （作業 4.1 の途中に）`visibility` の欄が無い古い投稿は、アプリと同じく公開と読む。知らない値・`null` は、今までどおり形が合わないとして扱う。

作業 4.1 の後・4.2 の前（2026-12-19）に、次の 3 つも決まった（「postModerationCore」の「結果の数え方」）。

- 通報の結果の 2 項目は、文書を作った後に書かれたものだけを数える。数えない通報は「結果なし」として期限に数える。`show` に件数は出さない。
- 受け付けた時刻は、文書の作成時刻だけにする（`createdAt` は使わない）。
- 運営が書いた `reviewedAt` の値に、新しい確かめは足さない（今のまま）。試験の期待の変更（「期待を変える試験」の表）は承認した。

作業 5.1 の前（2026-12-20）に、次の 3 つも決まった（「post-admin」の「`stop`・`unstop` の細部」）。

- `stop` は持ち主だけを見る。公開範囲の形では断らない（`posts` と同じ）。
- `stop` は、止めた後に通報を読んで食い違いを確かめる。読めなければ、止めた行は残して 1。
- `stop` でアカウントがもう無いときは 0。1 時間後の時刻と `posts --uid` の 1 行は出し、`unstop` の 1 行は出さない。

作業 5.2 の前と途中（2026-12-20）に、次の 2 つも決まった（「Data Models」の控え・「post-admin」の「`hide` の最初の手の細部」）。

- `visibility` の欄が無い古い投稿を隠すときは、控えの `originalVisibility` を `absent` にする。`restore` は欄を消して、文書を隠す前と同じに戻す（`public` とは書かない）。
- `restoredAt` のある控えを書き直すときは、前の写真の `state` を `planned` に戻す（置き場所は残す）。

作業 5.2 の後（2026-12-20）に、次の 1 つも決まった（作業 5.2a・「postModerationCore」の `recordFingerprints`）。

- 控えの `fieldHashes` は、知っている項目は 1 つずつ、ほかの項目はまとめて `(others)` の 1 つにする（控えを小さく保つため）。今の `fingerprintFields` とその試験は変えない。

作業 12.1 で（2026-12-26）、次の 1 つも決まった（要確認 6・下の表の判断 B）。

- 判断 B は **（ア）で書く**。本番のバケットは、ソフト削除がオン・保持期間 7 日・7 日たつと完全に消える（版の保存はオフ）。設定は変えず、ポリシー・削除の受付ページ・手順書に「消した写真は最大 7 日、運営だけが戻せる形で残り、その後に完全に消える」ことを足す。文面は作業 12.2 で利用者に見せる（12.2 で、期間は「最大 7 日」でなく「削除から 7 日間」と書くと決まった。文は「公開の文の直し」の節）。

| 判断 | （ア） | （イ） |
|---|---|---|
| **A**: 隠した後に投稿の中身が変わっていて、違反でもないときの進め方 | 消すときと同じ 2 回流し。今の中身を見たうえで `restore <postId> --accept <合言葉>` を流す。変えるのは公開範囲と写真の場所だけ。利点: 写真まで道具で戻せる。欠点: 道具が少し大きくなる | 道具には入れず、コンソールで手で直す。利点: 道具が小さい。欠点: 写真を 1 枚ずつ手で戻す |
| **B**: バケットの「消した物を数日とっておく設定」（ソフト削除。公式の既定は 7 日・本番は 7 日でオン〔2026-12-26 に確かめた〕） | 設定は変えない。手順書とポリシーに「消した後も数日はバックアップに残ることがある」と書くかを、設定を見てから決める（**2026-12-26 に、書くと決まった**）。利点: 誤って消した写真を運営だけが戻せる。欠点: 消した写真が数日残る | 設定を切る。利点: すぐに消える。欠点: ほかの写真も含めて、消した物を戻せなくなる |
| **C**: そらともの通報の記録にも、確かめた日時と結果の項目が既にあるのに、ポリシーの列挙には無い | 同じ文の直しで一緒に足す。利点: 1 回の反映で済む。欠点: 直す範囲が少し広がる | 別の作業にする。利点: この作業の範囲が狭い。欠点: 食い違いがその間残る |
