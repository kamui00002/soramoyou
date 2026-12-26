# 調べたことと設計の決定: post-moderation

## Summary

- **Feature**: `post-moderation`
- **Discovery Scope**: Extension（今ある運営の道具の形に足す。light）
- **Key Findings**:
  - 引数・出力・安全の柵は `scripts/soratomo-admin.js` に手本がある。写真を移す・戻すための口（世代つきの操作と写し）は、今のリポジトリに無い。
  - 公開範囲を変えても動く Functions は無い。投稿数の書き込みで動く 2 つの Functions は、アプリの数え直しでも同じように動いている。
  - 外の API のうち、`disabled`・`count()`・`update()`・トランザクションは公式文書で確かめた。Storage の写しの細かい動きは文書だけでは決まらないので、読み戻しで判定する。

## Research Log

### 今あるコードの調べ（2026-12-18・この作業ツリー）

| 調べたこと | 分かったこと | 設計への効き方 |
|---|---|---|
| `scripts/soratomo-admin.js` | `parseArgs`・`cmd*(deps, args)`・`main`。`require.main === module` の柵があり、読み込んでも動かない。`EXPECTED_PROJECT_ID`・`EXPECTED_BUCKET`・`isUid`・`isPrintableId`・`findEmulatorEnv`・`functionsRequire` は export 済み | 同じ形にして、この 6 つを借りる |
| 同じファイルの `lookupAccount` | 返すのは「ある・無い」の 2 つ。`disabled` は返さない | 要件 1.3 の 3 つの状態のため、自前の `readAccountState` を置く |
| 同じファイルの `describeError` | 「soratomo: 」で始まる文だけ本文を出す | 使わず、`PostAdminError` と `errorKind` を置く |
| `functions/reportDiscord.js` | `POST_ID_PATTERN` は export されていない。`firestoreConsoleUrl`・`REPORT_REASON_LABELS` は export 済み | export に足す |
| `functions/reportDiscord.test.js` | 項目名の並びを 3 つに固定して確かめている | 期待が 4 つに変わる。設計に「旧 → 新」を書いた |
| `functions/soratomoStorage.js` | 口は一覧と削除の 2 つ。404 は `err.code === 404`（数値）で見分ける | 写しと世代つきの削除が要るので、別のゲートウェイを作る。404 の見分け方は同じにする |
| `functions/index.js` の投稿のきっかけ | 投稿の文書で動くのは `onPostCreated`（作成）だけ | 隠す・戻すで通知は飛ばない |
| 投稿数の書き込みで動くもの | `users` の書き込みで `onUserBlockListChanged`、`publicProfiles` の更新で `onPublicProfileUpdated`。後者は、おすすめの空が増えていなければ何も読まずに抜ける | アプリの数え直しと同じ書き方なら、新しい影響は無い |
| `FirestoreService.recountPostsCount` | `users` は全部・`publicProfiles` は公開だけ。`count()` → `updateData` | 同じ条件・同じ書き先にする |
| `AccountStoragePaths`（iOS） | 写真の置き場所の集め方と、本人の投稿の写真かの確かめ方 | 道具は、これを手本にし、下の行の古い形も動かす |
| `PostViewModel.swift` の古い版（git の履歴・2026-01-16 より前）と `PostImageSource.swift` の注記 | 古い投稿は `posts/{uid}/{ファイル名}`・`thumbnails/{uid}/{ファイル名}` の 3 段に置いていた。元の写真（`originals`）は後から出来たので、古い形は無い | 古い形も集めて移す（4.1・4.2）。本番に何件あるかは数えていない |
| `PostImageSource`・`PostViewModel`（iOS） | 公開以外の写真は、URL が空文字で置き場所だけのことがある。置き場所の公開範囲と文書の公開範囲が違う投稿がある | 置き場所と URL の両方から集める。元の場所は控えの `path` で覚え、公開範囲から組み立てない |
| `firestore.rules`・`storage.rules` | `moderationRecords` と `moderation/` に当たる行は無い | 既定で拒否される見込み。段 0 で、対照つきで確かめる |
| `.github/workflows/security-tests.yml` | PR ごとに `npm test` と `npm run test:emulator` を流す。プロジェクトは `demo-soramoyou-security` | `package.json` に登録すれば CI が流す。バケット名が本番と違うので、引数で渡す |
| `functions/package.json` の `test:emulator` | 起こすのは Firestore と Storage だけ | Auth は偽物を差し込む。本物の確かめは要確認 9 |
| 利用規約（`SettingsView.swift`） | 第 3 条が禁止事項、第 4 条が違反した投稿の削除、第 5 条が利用の制限 | 消すこと・止めることの根拠は、今の規約にある。規約の文は変えない |

### Auth: アカウントを止める・戻す

- **Sources Consulted**: [Manage Users](https://firebase.google.com/docs/auth/admin/manage-users)
- **Findings**:
  - `getAuth().updateUser(uid, { disabled: true })`。`disabled` は「`true` で無効・`false` で有効」。
  - 渡さなかった項目は、今の値のまま変わらない。
  - 無い uid を渡すと失敗する。
- **Implications**: 止める・戻すは `disabled` だけを渡す。ほかの項目には影響しない。もう一度流しても同じ結果になる。

### Firestore: 数える・更新・トランザクション

- **Sources Consulted**: [Aggregation queries](https://firebase.google.com/docs/firestore/query-data/aggregation-queries)・[DocumentReference（Node.js）](https://docs.cloud.google.com/nodejs/docs/reference/firestore/latest/firestore/documentreference)・[Transaction（Node.js）](https://docs.cloud.google.com/nodejs/docs/reference/firestore/latest/firestore/transaction)・[Transactions and batched writes](https://firebase.google.com/docs/firestore/manage-data/transactions)
- **Findings**:
  - 数えるのは `query.count().get()` → `snapshot.data().count`。問い合わせの条件を反映する。60 秒で終わらなければ `DEADLINE_EXCEEDED`。
  - `DocumentReference.update()` と `Transaction.update()` は、文書が無ければ失敗する。`delete()` は、文書が無くても成功として扱われる。
  - トランザクションは、読むのが先・書くのが後。中の関数は 2 回以上呼ばれることがある。一部だけが書かれることはない。
  - `Transaction.get()` は、文書のほかに問い合わせも受け取る。
- **Implications**:
  - 投稿者の記録が無いときに作らない（11.4）は、`set` でなく `update` で満たせる。
  - トランザクションの中では、出力・Storage・Auth を触らない（2 回呼ばれても困らないように）。
  - `delete()` は「消えた」と「もう無かった」を分けないので、消した後に読み直す。
- **まだ確かめていないこと**: 無い文書への `update()` の失敗が、`code` 5 で返ること。文書には失敗することだけが書いてある（要確認 8）。参照したページの版は 9.4.1、手元の `package-lock.json` は 9.4.0。

### Storage: 写しと世代の条件

2026-12-18 に、公式のページと、ライブラリの公開ソース（`main` の版。手元で使うのは 8.4.0 で、その版のソースは読んでいない）を読んだ。動かしての確かめはまだ（要確認 2・3）。

- **Sources Consulted**: [Objects: rewrite](https://docs.cloud.google.com/storage/docs/json_api/v1/objects/rewrite)・[Status codes](https://docs.cloud.google.com/storage/docs/json_api/v1/status-codes)・[googleapis/nodejs-storage の `src/file.ts`](https://github.com/googleapis/nodejs-storage)
- **Findings**:
  - rewrite は、本文が空なら元の編集できる属性が写る。本文を渡すと、それが行き先の属性になる。省いた項目がどうなるかは書かれていない。
  - `ifGenerationMatch=0` は、行き先に無いときだけ成功する。条件が合わないときは 412 `conditionNotMet`。
  - `File.copy` は、渡したオプションを本文として送り、`preconditionOpts.ifGenerationMatch` と `File` の `generation`（`sourceGeneration`）を条件にする。
  - 2026-12-18 の実測（段 0）: 手元の 8.4.0 も、写しに `sourceGeneration` と `ifGenerationMatch`、削除に `ifGenerationMatch` を載せて送った（エミュレーターに届いた要求で見た）。要確認 3 は外れたので、本番で条件が合わないときの 412 は、上の公式のページを根拠にする。
- **Implications**: 「ライブラリがこうするはず」を前提にしない。属性は全部を明示して渡し、写した先を読み戻して決める（要確認 2・3）。

### Storage: ソフト削除

- **Sources Consulted**: [Soft delete](https://docs.cloud.google.com/storage/docs/soft-delete)・[Use soft delete](https://docs.cloud.google.com/storage/docs/use-soft-delete)・[Use soft-deleted objects](https://docs.cloud.google.com/storage/docs/use-soft-deleted-objects)・[Pause hard deletions](https://docs.cloud.google.com/storage/docs/pause-hard-deletions)
- **Findings**: 公式の既定は 7 日。消した物は読む・書き換えるができず、一覧と復元だけができる。復元には `storage.objects.restore` などの権限が要る（Use soft-deleted objects が挙げる既定の役割は Storage Admin）。保持期間が過ぎると完全に消える（hard deletion）。期間が切れるまでは完全には消せない（「up to」や、切れてから消えるまでの遅れの記述は無い）。上書きで置き換わった物も同じく残る。保持期間を変えると、変えた後に消した物から新しい期間になる。完全な削除を一時停止すると、期間を過ぎても無期限に残る。
- **「運営だけが戻せる」の根拠**: 公式は、アプリの利用者が戻せるかを書いていない。復元の権限の事実と、利用者がその権限を持たず、アプリにも戻す機能が無いことからの推論（2026-12-26・作業 12.2 の確かめ）。公開の文では「開発者だけが元に戻せます」と書き、期間は「最大」でなく「削除から7日間」と書いた（`design.md`「公開の文の直し」）。
- **確かめたこと（2026-12-26・作業 12.1・要確認 6）**: 本番のバケットは、ソフト削除がオン・保持期間 7 日。完全な削除は一時停止していない（コンソールの日本語の表示「削除（復元不可）が有効」。上の Pause hard deletions の手順の文から、英語の画面の Hard delete enabled に当たる。日本語の公式訳は見ていない）。版の保存はオフ。判断 B は（ア）で書くと決まった（`design.md`「利用者が決めたこと」）。

## Architecture Pattern Evaluation

| 案 | 中身 | 利点 | 欠点 | 判断 |
|---|---|---|---|---|
| A. 手元で動かす道具（`scripts/`） | そらともの道具と同じ形。ADC でつなぐ | 反映が要らない。確かめ方が既にある | Mac（か、Mac につながる端末）が要る | **採用** |
| B. Functions の Callable にする | アプリや画面から呼ぶ | 外から使いやすい | 反映・認可・画面が増える。本番に入口が 1 つ増える | 見送り |
| C. 手順書だけ（コンソールで手で行う） | 道具を作らない | いちばん小さい | 写真を戻せる形で移せない。消し残しに気づきにくい | 道具が使えないときの代わりとして手順書に残す |

## Design Decisions

### Decision: 「隠しているか」の正本を、投稿の文書でなく控えに置く
- **Alternatives Considered**: 1. 投稿の文書に印を足す。2. 別のコレクションの控え。
- **Selected Approach**: 2。`moderationRecords/{postId}`。
- **Rationale**: 投稿の文書の形を変えずに済み、アプリの新しい版が要らない（11.1）。控えと公開範囲を 1 つのトランザクションで書ける（3.2）。
- **Trade-offs**: 2 か所を見ることになる。`pending` が両方を並べて補う。

### Decision: 続きからの判定は、控えの `state` でなく Storage に実在するかで決める
- **Alternatives Considered**: 1. 1 枚ごとに控えへ進み具合を書く。2. 元と先の有無を読む。
- **Selected Approach**: 2。`state` は、戻すときに「もともと無かった」と「なくなった」を分けるためだけに使う。
- **Rationale**: 写した直後・控えを書く前に止まっても、正しく続けられる。
- **Trade-offs**: 1 枚につき 2 回の読み取りが増える。1 つの投稿の写真は多くて数十枚なので問題にならない。

### Decision: 消す確認は、対話の入力でなく合言葉の 2 回流し
- **Alternatives Considered**: 1. `y/N` の入力。2. 対象から作った合言葉を付けて、もう一度流す。
- **Selected Approach**: 2。
- **Rationale**: 対話の入力を受け付けない流し方でも同じに動く。合言葉が対象から作られるので、一覧の後に対象が変われば自然に合わなくなる（6.3）。
- **Trade-offs**: 1 行を 2 回流す手間がある。

### Decision: 写真のゲートウェイを、そらとものものと分ける
- **Selected Approach**: `scripts/postModerationStorage.js` を新しく作る。`functions/soratomoStorage.js` は変えない。
- **Rationale**: そらともの口は、退会と定期の掃除も使っている。口を足すと、この作業と関係の無い所の確かめ直しが要る（11.5）。
- **Trade-offs**: 一覧のページ送りが 2 か所になる。

### Decision: 結果が読めない・食い違うときは「保全中」とみなす
- **Rationale**: 戻す・消すを断る側に倒れる（3.7・6.7）。もう一度 `review` を流せば直る。
- **Trade-offs**: 書き込みが壊れたときに、1 回余分に手が要る。

### 設計で補ったこと

要件と、先に決めた方針に書いていなかったので、安全な側で決めたもの。動きは `design.md` の本文にも書いた。

| 補ったこと | 理由 |
|---|---|
| 写真の形は、公開範囲の段が無い古い形（3 段）も受け付ける | 先に決めた方針は 4 段だけで、古い投稿の写真が動かず、要件 4.1・4.2 を満たせなかったため |
| アカウントの状態は自前の `readAccountState` で読む。そらともの `lookupAccount` は使わない | 「止めている」を返さないため（1.3） |
| `restoredAt` のある控えに `hide` を流したら、新しく隠す | 後始末の途中でも、すぐに隠せるようにするため |
| `--accept` で、控えに無い写真の置き場所の公開範囲が、戻す公開範囲と違えば断る | 戻しても、ほかの人に写真が出ない投稿になるため |
| `delete` を終えたときにも、`posts --uid <uid>` と `unstop --uid <uid>` の 1 行を出す | 文書も控えも無くなった後の入口になるため（3.8・5.3） |
| `takedown`・`hide` は、形が合わない写真があれば 1 で終える。`delete` は、何も消さずに 1 で終え、`--leave-skipped` を足したときだけ文書まで消す（残りの件数を出して 1） | 手で行うことが残っているのを見落とさないため。文書を先に消すと、残った写真の位置をたどれないため（6.4・6.6） |
| `pending` は、投稿 ID が無い・形が合わない通報を件数で出す | 道具では結果を書けず、コンソールの手へ回すため |

## Risks & Mitigations

- 写しの動きが、エミュレーターと本番で違う — 段 4 で、試しの投稿の 1 往復を本番で行ってから使い始める。
- `stop` の本物の確かめが遅れる — 試験用のアカウントで 1 往復する（要確認 9）。
- `functions/` の変更が、別の用件の反映に乗る — 段 6 の PR は、反映する日が決まってからマージする。
- 公開の文が後回しになる — 段 2 が済むまで、本番で `review` を流さない。

## References

- [Manage Users（Firebase Admin SDK）](https://firebase.google.com/docs/auth/admin/manage-users) — `updateUser` と `disabled`
- [Aggregation queries（Firestore）](https://firebase.google.com/docs/firestore/query-data/aggregation-queries) — `count()`
- [Transactions and batched writes（Firestore）](https://firebase.google.com/docs/firestore/manage-data/transactions) — 読みが先・書きが後
- [DocumentReference](https://docs.cloud.google.com/nodejs/docs/reference/firestore/latest/firestore/documentreference)・[Transaction](https://docs.cloud.google.com/nodejs/docs/reference/firestore/latest/firestore/transaction) — 無い文書への `update()`
- 手本にした設計: `.kiro/specs/soratomo-release-gate/`（運用の道具）・`.kiro/specs/sky-gaze/design.md`（文体）
