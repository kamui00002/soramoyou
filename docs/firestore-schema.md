# Firestore スキーマ ⭐️

## users コレクション
```json
{
  "userId": "string (ドキュメントID)",
  "email": "string",
  "displayName": "string",            // 消すとキー無し（"" は書かない。読む側は新規ユーザーと同じく「ユーザー」と表示）
  "photoURL": "string",               // 消すとキー無し（"" は書かない。読む側は新規ユーザーと同じく人型の印を表示）
  "bio": "string",
  "createdAt": "timestamp",
  "updatedAt": "timestamp",
  "followersCount": "number",
  "followingCount": "number",
  "postsCount": "number",
  "customEditTools": ["string"],      // 選択した編集ツール名
  "customEditToolsOrder": ["string"], // 表示順
  "fcmToken": "string",               // プッシュ通知の登録トークン（端末ごと・PushNotificationManagerが保存／無効時に自動削除）
  "fcmTokenUpdatedAt": "timestamp",   // fcmToken の更新時刻
  "notifyReactions": "boolean",       // 通知: 自分の投稿への いいね/コメント ＋ フォローされた時（既定 true・欠落=true）
  "notifyNewPostsFromFollowing": "boolean", // 通知: フォロー中の人の新規投稿（既定 true・欠落=true）
  "notifyNewPostsFromEveryone": "boolean"   // 通知: 誰かの新規投稿＝全員（既定 false・欠落=false）
}
```
- 通知プレフ3つの既定値は **iOS `User.swift` と Cloud Functions `functions/index.js` の `PREF_DEFAULTS` で一致必須**（reactions=true / following=true / everyone=false）。旧ユーザーはフィールド欠落＝既定で動く。
- `fcmToken` は Cloud Functions（送信側）のみが読む。クライアントは書き込み専用（merge）。送信時に無効トークンは自動削除。
- 送信トリガー: `likes`/`comments`/`posts`/`follows` のドキュメント作成（`follows` は削除もフォローカウンタ整合のトリガー。`functions/index.js`）。デプロイには Blaze プラン＋APNs認証キーが必要。

## posts コレクション
```json
{
  "postId": "string (ドキュメントID)",
  "userId": "string",
  "images": [
    {
      "url": "string",
      "thumbnail": "string",
      "width": "number",
      "height": "number",
      "order": "number",
      "externalEditInfo": {            // 任意。写真ライブラリ(PHAsset)/元ファイル由来のメタ。未設定なら無し
        "hasAdjustments": "boolean",
        "formatIdentifier": "string",
        "isHDR": "boolean",
        "isLivePhoto": "boolean",
        "isPanorama": "boolean",
        "creationDate": "timestamp",   // PHAsset.creationDate（写真ライブラリの作成日時）
        "modificationDate": "timestamp", // 旧版が書いた投稿にだけある。新しくは書かない（2026-12 廃止）
        "exifCapturedAt": "timestamp"  // 元ファイルの EXIF DateTimeOriginal（2026-09 追加）。posts.capturedAt の第一候補で、無ければ creationDate に補完
      }
    }
  ],
  "caption": "string",
  "mood": "string",                  // 機能1: 気分(calm/uplifted/wistful/dignified/dreamy)。未設定なら無し
  "frameId": "string",               // 機能1: 枠ID "{mood}_{frameStyle}" 形式（例 calm_matte / wistful_bottomBand）。未設定なら無し
  "frameCaption": "string",          // 機能1: 額縁に焼く一言（通常 caption とは別）。未設定なら無し
  "frameTextColorHex": "string",     // 機能1: フレーム文字色 "#RRGGBB"。未設定なら無し＝style自動色（おまかせ）
  "frameFontStyle": "string",        // 機能1: フレーム文字フォント(standard/rounded/serif/mono)。未設定なら無し＝mood既定
  "postKind": "string",              // 投稿種別(single/collage/panorama)。未設定=single相当。collage/panoramaは合成済み1枚をimagesに保存
  "collageLayout": "string",         // 配置写真レイアウト(grid2x2/vertical4)。postKind=collage時のみ
  "panelLabels": ["string"],         // 配置写真の各パネルの一言(朝/昼/夕/夜=「空の一日」等・自由/任意)。collage時のみ
  "hashtags": ["string"],
  "location": {
    "latitude": "number",
    "longitude": "number",
    "city": "string",
    "prefecture": "string",
    "landmark": "string"
  },
  "skyColors": ["string"],           // 16進数カラーコード（最大5色）
  "capturedAt": "timestamp",         // 先頭画像の EXIF DateTimeOriginal → 無ければ写真ライブラリの作成日時。collage/panorama は無し
  "timeOfDay": "string",             // morning, afternoon, evening, night（capturedAt から導出）
  "skyType": "string",               // clear, cloudy, sunset, sunrise, storm
  "colorTemperature": "number",      // K表示
  "musicTrackId": "string",          // 投稿に付けた曲の ID（musicTracks のドキュメントID）。曲なしならキーごと無し（2026-12 追加）
  "visibility": "string",            // public, followers, private
  "likesCount": "number",
  "commentsCount": "number",
  "createdAt": "timestamp",
  "updatedAt": "timestamp"
}
```

### posts — 書き込み契約 ⭐️（2026-09-29）

- **他人の update は `likesCount` / `commentsCount` の ±1 だけ**（`FieldValue.increment` 単独）。`isCountOnlyUpdate` が `affectedKeys().hasOnly` で強制するので、`updatedAt` など別のフィールドを同時に書くと permission-denied になる。いいね・コメントの処理にフィールドを足すときは rules も一緒に直すこと。
- 持ち主の update は `isValidPostUpdate`（カウント 2 つは据え置き）。
- 退会処理の段 B（`FirestoreService.deleteUserData`）は、いいね/コメントの削除とカウントの -1 を 1 つの batch で書く。カウントの update の rules を変えるときは、段 B も一緒に確かめること。
- ただし**いいね**（`FirestoreService.setLike`・#145 から）は、書き込み後の likesCount を返すためにトランザクションの中で投稿も読む。そのため posts の**読み取り権限（公開範囲）も要る**。読めない投稿（フォローを外した後のフォロワー限定投稿など）へのいいね・取り消しは permission-denied になる。

- **`musicTrackId`（2026-12）は「無い」か、小文字の英数字とハイフンの 1〜64 字**（`isValidMusicTrackId`）。作成・持ち主の update の両方で確かめる。
  曲が `musicTracks` に在るかは rules では確かめない（読み取りを 1 回増やさないため。無い ID・取り下げた曲は、アプリが「曲なし」として表示する）。
  足す・変える・消すのは持ち主だけ（他人の update は上の `isCountOnlyUpdate` で止まる）。
  ⚠️ iOS の再編集は投稿を丸ごと書き直す（`FirestoreService.updatePost` の `setData`）ので、**`musicTrackId` を知らない旧版の iOS で曲つきの投稿を再編集すると、曲が外れる**。壊れはしない（曲なしの投稿になるだけ）。Android には投稿を編集する経路が無い。

## drafts コレクション
```json
{
  "draftId": "string (ドキュメントID)",
  "userId": "string",
  "images": [/* posts と同じ構造 */],
  "editedImages": ["string"],
  "editSettings": {
    "brightness": "number",
    "contrast": "number",
    "saturation": "number"
    // その他の編集パラメータ
  },
  "caption": "string",
  "hashtags": ["string"],
  "location": {/* posts と同じ構造 */},
  "visibility": "string",
  "createdAt": "timestamp",
  "updatedAt": "timestamp"
}
```

## follows コレクション（Phase 2）
```json
{
  "followId": "string (ドキュメントID)",
  "followerId": "string",
  "followeeId": "string",
  "createdAt": "timestamp"
}
```

## users/{userId}/favorites サブコレクション（私のお気に入りの空）⭐️
```json
{
  "postId": "string (= ドキュメントID)",
  "createdAt": "timestamp"
}
```

- **read は持ち主**（`isOwner(userId)`）、**または「フォロワー（`follows/{閲覧者}_{持ち主}` がある）かつ
  `publicProfiles/{持ち主}.showsFavorites == true`」**（1.18.0〜・既定 OFF）。
  フォロワーの list は `limit <= 30` のときだけ（⚠️ `FavoritesViewModel` の pageSize と一致させる）。
  **write（create / update / delete）は今どおり持ち主だけ**。
  - 文書 ID は投稿 ID で、項目は `postId` と `createdAt` だけ（`Favorite.toFirestoreData()`）。投稿の中身は `posts` から 1 件ずつ読み、
    他人のお気に入りの画面に出すのは公開の投稿だけ（`FavoritesViewModel.isShownToViewer`）。
  - テスト: `functions/profileVisibilityRules.emulator.test.js`（エミュレーターで本物の要求として評価する）
- **複合インデックス不要**: 一覧は `order(by: createdAt, descending: true)` の 1 本だけ。
  サブコレクションにしたのはこのためで、2026-06-15 のコメント不具合（index 欠落で
  「件数だけ増えて中身が出ない」）と同型の事故を構造的に防ぐ。
- **通知トリガーなし**: ❤️いいね（`onLikeCreated`）と違い、Functions を一切足さない。
  お気に入りにしても投稿者に知らせない（ON にしてフォロワーに一覧が見えるときも、通知は飛ばない）。
- **投稿は 1 件ずつ `fetchPost` で解決する**（TaskGroup で並列）。
  `posts` の read rule は visibility 依存のため、`documentID in [...]` の一括クエリだと
  1 件でも読めないものが混ざった時点で**クエリ全体が permission denied** になる。
  1 件ずつの get なら rules がドキュメント単位で評価され、非公開化・削除された投稿を
  1 件だけ落として残りを表示できる（落とした件数は画面の脚注で正直に伝える）。


## feedback コレクション（アプリ内フィードバック）
```json
{
  "feedbackId": "string (ドキュメントID)",
  "userId": "string",                // 送信者（auth.uid と一致が必須）
  "message": "string",               // 本文（1〜1000文字）
  "category": "string",              // 種別 bug/request/other（任意）
  "appVersion": "string",            // 例 "1.7.4 (57)"（任意・トラブル切り分け用）
  "deviceInfo": "string",            // 例 "iOS 18.5 / iPhone"（任意）
  "replyEmail": "string",            // 返信用のメールアドレス（任意・入力したときだけ書く。iOS 125 以降の予定・Android は無し）
  "createdAt": "timestamp"           // serverTimestamp
}
```
- セキュリティ: 作成は認証済みユーザーが自分のIDでのみ（rules `hasAll(['userId','message','createdAt'])` + message 1〜1000文字）。**読み取り・更新・削除は不可**（管理者が Firebase コンソールで閲覧）。
- `replyEmail` は項目が無い・null なら通す（古い iOS と Android はそのまま）。あるときは「文字列・3〜254 文字・@ 以外の半角の見える文字（! から ~）だけの `…@….…`」（rules の `isValidReplyEmail`・`functions/feedbackMail.js` の `REPLY_EMAIL_PATTERN`・アプリの確かめは同じ形にする。2026-11-20 決定）。
- 個人情報: 返信用のメールアドレス（`replyEmail`・任意）だけは保存する。表示名などは保存しない。登録メールは保存せず、返信先が要るときに関数が Auth から引く（下の `mailFeedbackToSupport`）。
- 副作用: ドキュメント作成で Cloud Functions が 2 本発火する（`functions/index.js`。別の関数なので、片方が落ちても片方は届く）。
  - `notifyFeedbackToDiscord`: 開発者の Discord へ Webhook 通知する（本文は `functions/feedbackDiscord.js`）。返信用のメールアドレスは載せず「返信用アドレス：あり／なし」だけ。Firestore コンソールの文書へのリンクを付ける。Webhook URL は Secret Manager `DISCORD_WEBHOOK_URL`（コードに実値なし）。デプロイには Blaze ＋ `firebase functions:secrets:set DISCORD_WEBHOOK_URL` が必要。
  - `mailFeedbackToSupport`: 開発者の Gmail（soramoyou.app・自分宛て）へ、ご意見と返信先を送る（本文は `functions/feedbackMail.js`）。返信先は `replyEmail` が正しい形ならそれ、無ければ Auth の登録メール（欄が使えないときだけ `getAuth().getUser(uid)` で引く）。宛先も差出人も soramoyou.app だけで、返信先は Reply-To にだけ入れる。Gmail の SMTP（アプリ パスワード＝Secret Manager `SUPPORT_GMAIL_APP_PASSWORD`・依存 nodemailer）。返信の手順は開発者の手元の手順書（公開しないノート）。関数より前の分は `scripts/feedback-recipient.js <feedbackId>`（利用者が流す・読むだけ）。

## reports コレクション（投稿の通報）☁️
```json
{
  "reportId": "string (ドキュメントID・自動採番)",
  "postId": "string",                // 通報された投稿（アプリは post.id が nil のとき "" を送る）
  "reporterId": "string",            // 通報した人（auth.uid と一致が必須）
  "reportedUserId": "string",        // 投稿者（アプリが通報する投稿の post.userId を入れる）
  "reason": "string",                // inappropriate/spam/harassment/copyright/other（iOS ReportReason）
  "createdAt": "timestamp",          // serverTimestamp
  "reviewResult": "string",          // 任意・確認の結果 no_violation/violation/hold（運営の道具の review だけが書く）
  "reviewedAt": "timestamp"          // 任意・確認の結果を書いた日時（サーバーの時刻。review だけが書く）
}
```
- 書き込み: `FirestoreService.reportPost`（ホーム・ギャラリー詳細の通報メニュー）。
- セキュリティ: 作成は認証済みユーザーが自分のIDでのみ（rules `hasAll(['postId','reporterId','reportedUserId','reason','createdAt'])`）。**読み取り・更新・削除は不可**（管理者が Firebase コンソールで閲覧）。
- 確認の結果（`reviewResult`・`reviewedAt`）: 書くのは運営の道具 `scripts/post-admin.js` の `review` だけ（Admin SDK なので Rules を通らない。アプリは書かない）。その投稿への通報の全件と控え（下の `moderationRecords`）に、1 つの batch・同じサーバーの時刻で書く。アプリが書いた 5 項目（`postId`・`reporterId`・`reportedUserId`・`reason`・`createdAt`）は書き換えず、通報の文書は消さない。道具が使えないときは、運営が Firebase のコンソールで同じ 2 項目を手で書く（`docs/post-moderation-manual.md` の 6 章「結果を書く」）。
  - 値は `no_violation`（違反なし）・`violation`（違反）・`hold`（保全中）の 3 種類。項目の名前はそらともの `soratomoReports` と同じ。
  - **今の結果**＝通報と控えのうち、`reviewedAt` がいちばん新しいもの（細部は `.kiro/specs/post-moderation/design.md` の「Data Models」と「postModerationCore」の「結果の数え方」）。
  - ⚠️ プライバシーポリシーに 2 項目を書き足すのは別の作業（post-moderation の PR 2）。本番で `review` を使い始めるのは、その反映の後。
- 副作用: ドキュメント作成で Cloud Functions `notifyReportToDiscord`（`functions/index.js`・本文は `functions/reportDiscord.js`）が発火し、**そらともの通報（`soratomoReports`）と同じ通報専用の Discord チャンネル**へ赤い「🚨 投稿が通報されました」を送る。載せるのは理由・投稿ID・Firebase コンソールの投稿の文書へのリンクだけで、キャプション・写真・公開範囲・表示名・通報した人と投稿した人の ID・時刻は送らない（`posts` と `publicProfiles` も読まない）。5 種類以外の理由は「不明」と出し、形の合わない投稿 ID は載せずにリンクを `reports` の一覧へ向ける。Webhook は Secret Manager `DISCORD_REPORT_WEBHOOK_URL`（`functions/soratomo.js` と同じ秘密・コードに実値なし）。
- 目的: App Store ガイドライン 1.2（UGC）の「通報に 24 時間以内に対応」に気付ける経路。⚠️ 通報理由の文言を変えるときは iOS `ReportReason.displayName` と `functions/reportDiscord.js` の `REPORT_REASON_LABELS` を両方直す（テストが食い違いを検出する）。

## moderationRecords コレクション（通報された投稿を隠したときの控え）⭐️（2026-12・spec: `.kiro/specs/post-moderation/`）
```json
{
  "postId": "string (ドキュメントIDも投稿ID)", // 隠すトランザクションで書く・書き換えない
  "ownerId": "string",               // 投稿者（投稿の文書の userId）。隠すトランザクションで書く・書き換えない
  "originalVisibility": "string",    // 隠す前の公開範囲 public/followers/private/absent（absent＝visibility の欄が無かった）。同上
  "hiddenAt": "timestamp",           // 隠した日時（サーバーの時刻）。同上
  "fieldHashes": "map",              // 項目の名前 → 指紋（中身そのものは入れない）。同上
  "photos": [{ "path": "string", "state": "string" }], // 写真の置き場所と状態 planned/moved/missing。隠すとき planned、移し終えたら moved/missing（足す・state を進めるだけ）
  "skippedCount": "number",          // 隠すたびに書く
  "restoredAt": "timestamp",         // 任意・公開範囲を戻すトランザクションで書く
  "reviewResult": "string",          // 任意・確認の結果 no_violation/violation/hold（review が書く・最後の結果）
  "reviewedAt": "timestamp"          // 任意・確認の結果を書いた日時（review が書く）
}
```
- だれが書くか: 運営の道具 `scripts/post-admin.js` だけ。控えを作るのは `hide`・`takedown` と、`delete` の 2 回目（`--confirm`）の手順 2。`review` が結果の 2 項目を書く。アプリは読み書きしない。
- 「書き換えない」の例外: 戻した後（`restoredAt` のある控え）に `hide`（`takedown`・`delete` の手順 2 を含む）を流すと、新しく隠すものとして控えを書き直す。`postId`・`ownerId`・`originalVisibility`・`hiddenAt`・`fieldHashes`・`skippedCount` は今の文書から作り直し、`restoredAt` は無くなる。`photos` は前の置き場所を残して `state` を `planned` に戻し、結果の 2 項目は引き継ぐ（細部は design.md の「Data Models」）。
- いつ消えるか: `restore` の後始末と、`delete` の最後だけ。だから控えがある間は「対応が終わっていない」と読める。保全中（今の結果が `hold`）の間は、専門の窓口の案内が出るまで残す。
- セキュリティ: Rules に書いていないので、既定で拒否される（エミュレーターで測った）。写真を移す運営だけの場所 `moderation/{uid}/{postId}/`（Storage）も同じ。
- 投稿の文書には印を足さない（「隠しているか」の正本はこの控え）。運営の道具が投稿の文書で書き換えるのは `visibility` だけ。
- 個人情報: 控えには写真・キャプション・鍵の値を入れない（`fieldHashes` は項目の指紋だけ）。
- 細部は `.kiro/specs/post-moderation/design.md` の「Data Models」。退会の申し込みでの扱いは `docs/account-deletion-manual.md`。

## livingSkyJobs コレクション（「空を動かす」β・Kling版）
```json
{
  "id": "string (ドキュメントID)",      // doc ID と一致（rules で強制）
  "userId": "string",                    // 所有者（request.auth.uid）
  "status": "string",                    // pending → submitting → submitted → completed/failed
  "sourcePath": "string",                // livingSky/{uid}/{jobId}/source.jpg（rules で厳密一致必須）
  "skyMaskPath": "string",               // livingSky/{uid}/{jobId}/sky_mask.png（rules で厳密一致必須）
  "groundMaskPath": "string",            // livingSky/{uid}/{jobId}/ground_mask.png（rules で厳密一致必須）
  "aspectRatio": "string",               // "16:9" | "9:16" | "1:1"（近似選択済み）
  "trajectory": [{ "x": "number", "y": "number" }], // sky_mask重心 → 幅10%水平ドリフトの2点
  "loopDuration": "string",              // client設定。"short"/"medium"/"long" → サーバーのsetpts係数(1.3/1.5/1.7)
  "chargedBucket": "string",             // function専用。予約時にどちらから引いたか("free"/"paid")。返金の生命線
  "quotaReason": "string",               // function専用。quota_exceeded の内訳(free_exhausted_no_balance/paid_daily_cap)
  "falRequestId": "string",              // function専用。submit成功後に設定
  "videoURL": "string",                  // function専用。完成後のStorageダウンロードURL
  "submittedAt": "timestamp",            // function専用。fal.aiへのsubmit成功時刻。pollタイムアウト判定の基準
  "pollAttempts": "number",              // function専用。ポーラーの試行回数
  "errorCode": "string",                 // forbidden/quota_exceeded/submit_failed/downstream_unavailable/timeout 等
  "error": "string",                     // エラーの人間可読メッセージ
  "createdAt": "timestamp",              // client設定（serverTimestamp()。rulesでrequest.timeと一致必須）
  "updatedAt": "timestamp"               // functionが状態遷移のたびに更新
}
```
- クライアントが書けるのは **画像3枚のアップロード**（Storage）と **status="pending" の初期ドキュメント作成のみ**。以降の状態遷移は Cloud Functions（Admin SDK）専用（`update`/`delete` は client から一律禁止）。
- **アクセス制御**: custom claim `skyMotionBeta == true`（allowlist）が create に必須。Cloud Functions側でも Admin SDK 経由で再検証する（多層防御）。到達範囲は DEBUG ビルド＋Release/TestFlight の claim 保有者。
- 失敗時の返金は `chargedBucket` の側だけを戻す。返金＋failed遷移は1トランザクション（`isRefundableJob`=submitting/submittedのみ許可）で行い、それ以外の状態では何もしない。
- 詳細な契約・rules条件・状態遷移図は `docs/sky-motion-design.md` 参照。

## livingSkyUsage コレクション（「空を動かす」・1日あたりの利用回数カウンタ）
```json
{
  "uid": "string (ドキュメントID)",
  "day": "string",              // JST "YYYY-MM-DD"（lazy reset。日次cronは使わない）
  "freeUsedToday": "number",    // 当日の無料枠使用数（上限: 一般1回/β3回。reserve-on-create + refund-on-failure）
  "paidUsedToday": "number",    // 当日の購入枠使用数（上限20回・skyMotionCore.PAID_DAILY_LIMIT）
  "freeLimit": "number",        // 当日の無料枠上限（サーバーが書く。clientの「あとN回」表示の真実源＝二重管理しない）
  "reservedCount": "number",    // 【旧・後方互換】β時代の単一カウンタ。新規書き込みなし。読み取り時はfreeUsedTodayとして解釈
  "updatedAt": "timestamp"
}
```
- 読み取りは所有者のみ、書き込みは一律不可（予約・返金は Cloud Functions 専用）。
- **カウンタは3本**（free/paid/balance）。1本だと「無料を使い切ったか」と「今日あと何回買った枠を使えるか」を同時に表現できない。残高は `skyMotionBalance` 側（日付非依存）。
- 詳細は `docs/sky-motion-design.md` §2 参照。

## skyMotionPurchases コレクション（「空を動かす」回数パックの購入記録）
```json
{
  "transactionId": "string (ドキュメントID)", // StoreKitのtransactionId。doc ID=冪等キー（同じ購入は同じdoc）
  "userId": "string",                // client申告の購入者（auth.uid と一致必須）
  "status": "string",                // pending → credited/failed。**failed=クライアントにfinish()を許すシグナル**
  "jws": "string",                   // VerificationResult.jwsRepresentation（署名付き）。サーバーがAppleルートCAで検証
  "productId": "string",             // サーバーが検証済みJWSの値で上書き（client申告は信用しない）
  "creditedCount": "number",         // function専用。付与したクレジット数
  "creditedUid": "string",           // function専用。実際の付与先（appAccountToken不一致時はuserIdと異なりうる・監査用）
  "creditedUidBasis": "string",      // function専用。creditedUid の決め方: no_token/token_match/token_owner/token_owner_not_found（skyMotionCore.decideCreditRecipient）
  "environment": "string",           // function専用。"Production"/"Sandbox"（検証が通った環境）
  "verifyAttempts": "number",        // function専用。リコンサイラの再試行回数（上限10で verification_timeout）
  "errorCode": "string",             // verification_failed/transaction_id_mismatch/unknown_product/verification_timeout 等
  "error": "string",
  "createdAt": "timestamp",          // serverTimestamp（rulesでrequest.timeと一致必須）
  "updatedAt": "timestamp"
}
```
- create は **skyMotionBeta claim 保有者**が自分のIDで status="pending"+jws のみ（jws は100KB未満）。update/delete は client から一律禁止。
- 検証は `onSkyMotionPurchaseCreated`、pending 詰まりは `reconcilePendingSkyMotionPurchases`（5分毎）が拾い直す。JWS検証の**一時的失敗**（OCSP不調）では failed にしない（pendingのまま残す）。
- 付与先は JWS 内の `appAccountToken`（`users.iapAccountToken` と照合・不一致なら逆引きで本来の購入者へ付け替え）で確定する。

## skyMotionBalance コレクション（「空を動かす」の購入クレジット残高）
```json
{
  "uid": "string (ドキュメントID)",
  "balance": "number",          // 残高（購入で+パック数/生成予約で-1/生成失敗で+1）。日付と無関係な資産
  "updatedAt": "timestamp"
}
```
- 読み取りは所有者のみ（client は**表示用**に読むだけ）、書き込みは一律不可。**残高の真実源はサーバー**＝生成可否の判定は必ず `reserveAndClaimJob`（Cloud Functions）が行う。
- 加算=購入検証Function / 減算=予約 / 返金=failJob。いずれも該当ドキュメント群と同一トランザクション。

## users への追加フィールド（回数パック関連）
```json
{
  "iapAccountToken": "string"   // 購入用の安定UUID（小文字）。初回購入時にclientが生成・永続化。
                                // StoreKitのappAccountTokenに渡し、サーバーが「本当の購入者」の照合に使う
}
```

## users への追加フィールド（タグフォロー関連）
```json
{
  "followedTags": ["string"]    // フォロー中のハッシュタグ。最大30件（array-contains-any の30上限に由来）
}
```
- `#` を含まない**生の文字列**で持ち、**正規化（小文字化・トリム）はしない**。`arrayContains` は完全一致でしか当たらないため、正規化すると既存投稿（`posts.hashtags` は `extractHashtags` が保存した生の単語）にマッチしなくなる。
- 書き込みは `followTag` / `unfollowTag`（`arrayUnion` / `arrayRemove`）**専用**。クライアントの `updateUser`（User 全体の setData merge）では書かない — キャッシュ済みの旧配列でサーバーの最新値を巻き戻すため。
- 上限 30 件のチェックは書き込み前にクライアント側（`TagDetailViewModel`）で行う。判定は必ずサーバーから取り直した最新値に対して行うこと。
- 旧ユーザーはフィールド自体が存在しない（＝欠落）。読み込み側は Optional で扱う。

## users への追加フィールド（そらとも通知）⭐️（2026-10-04）
```json
{
  "notifySoratomo": "boolean"   // 通知: 参加しているそらともグループの新着投稿（既定 true・欠落=true）
}
```
- 既定値（ON）は **iOS `User.notifySoratomoDefault` と Cloud Functions `functions/soratomoCore.js` の `SORATOMO_PREF_DEFAULT` で一致必須**。真偽値でない値も欠落と同じ扱い（ON）。
- 既存の通知プレフ 3 つ（`functions/index.js` の `PREF_DEFAULTS`）には**混ぜない**。別の項目・別の既定値として持つ（要件 13.7）。
- 書き込みは `notifySoratomo` だけを `updateData` で行う（そらとものプロフィールの窓口）。`User.toFirestoreData()` では書かない。`followedTags` と同じ理由で、User 全体の setData(merge) が手元の古い値でサーバーの最新値を巻き戻すため。

## publicProfiles コレクション — 書き込み契約 ⭐️

- **`followersCount` / `followingCount` はクライアント書き込み対象外**。正典はCloud Functions（`onFollowCreated` / `onFollowDeleted`）が `follows` を `count()` した結果を代入する値。
- クライアントからプロフィールを更新するときは `updatePublicProfileFields`（`displayName` / `photoURL` / `bio` のみを `updateData`）を使う。`PublicProfile` 全体を書くとクライアントが持つ古いカウンタでサーバーの真値を潰す。
- `updatePublicProfileFields` と `updateUser` に渡す nil は「書かない（前の値のまま）」の意味。表示名・アイコンを消すときは `clearing:` に `displayName` / `photoURL` を渡し、`FieldValue.delete()` でキーごと消す（users・publicProfiles とも）。merge なしの `setData`（`createPublicProfile`）には `FieldValue.delete()` を入れない（SDK が例外を投げてアプリが落ちる）。
- プロフィールに見せる欄の 3 項目（`showsRecommendedSkies` / `showsSkyCalendar` / `showsFavorites`）は `updatePublicProfileFields` ではなく `updateProfileSectionVisibility` で書く（下の「publicProfiles の見せる/見せない」節）。
- 更新失敗時は `publicProfiles/{userId}` の存在を `get` で確認して分岐する（不在＝新規作成、存在＝更新失敗）。`update` ルールが `resource.data.id` を参照するため、ドキュメント不在でも `NOT_FOUND` ではなく `PERMISSION_DENIED` が返りうるので、**エラーコードで不在判定してはいけない**。

### publicProfiles.recommendedPostIds（私のおすすめの空）⭐️（2026-09-24）

```json
{
  "recommendedPostIds": ["string"]   // 表示順の postId。最大 3 件。自分・他の人どちらの公開投稿も可。未選択・旧データはフィールド無し
}
```

- **publicProfiles に置く理由**: 他の人がプロフィールを見たときにも読める必要がある（`users` は所有者のみ read）。
  🔖 お気に入り（`users/{uid}/favorites`・既定は自分だけ。本人が `showsFavorites` を ON にしたときだけフォロワーにも）とは
  公開範囲が違うので混同しないこと。
- 書き込みは `addRecommendedPost` / `removeRecommendedPosts` / `moveRecommendedPost` だけ。
  **どれもトランザクションでサーバーの最新一覧を読んでから書く**（上限 3 件・重複なしを守り、
  手元の古い一覧で丸ごと上書きして別端末で足した空を消す lost update を防ぐ）。`PublicProfile` 全体は書かない。
  - `arrayUnion` にしないのは上限を知らないため（rules の `size() <= 3` で拒否されても理由がクライアントに伝わらない）。
  - 公開プロフィール未作成の旧アカウントは `notFound` → `createPublicProfile` してから 1 回だけ再試行する（`RecommendationManager`）。
- rules: `recommendedPostIds` は「フィールド無し」または「配列かつ 3 件以下」のみ許可（create / update とも）。
  ⚠️ 上限は iOS `RecommendedSkies.maxCount` / Functions `recommendationCore.MAX_RECOMMENDATIONS` と一致させること。
- rules: `showsRecommendedSkies`・`showsSkyCalendar`・`showsFavorites` は「フィールド無し」または bool のみ許可（create / update とも・`isValidProfileVisibility`）。
- 表示時は **1 件ずつ `fetchPost`** で解決する（お気に入りと同じ理由: posts の read rule は visibility 依存で、
  `documentID in [...]` だと 1 件でも読めない投稿が混ざるとクエリ全体が denied になる）。
  公開（`public`）以外・削除済みは出さず、持ち主には「表示できない空が N 枚」と整理を促す。
- アプリが追加するのは公開投稿だけ（`RecommendationManager.add` が `visibility == .public` のときだけ書く）。
  読む側（アプリの表示・Functions の通知）で必ず visibility を確認すること。

### publicProfiles の見せる/見せない（プロフィールに表示するもの）⭐️（2026-10-25・1.18.0）

```json
{
  "showsRecommendedSkies": true,   // おすすめの空を見せる（見せる相手＝プロフィールを開ける全員）
  "showsSkyCalendar": false,       // 空カレンダーを見せる（見せる相手＝フォロワーだけ）
  "showsFavorites": false          // お気に入りの空を見せる（見せる相手＝フォロワーだけ・公開の投稿だけ）
}
```

- **項目が無いときの既定値**: おすすめ＝見せる・空カレンダー＝見せない・お気に入り＝見せない（今いる人の見え方を変えない）。
  型違い（文字列の `"true"` など）も既定値として読む（iOS `PublicProfile.init(from documentData:)`・`ProfileSectionVisibility.default`）。
- 書き込みは `updateProfileSectionVisibility` だけ（変わった欄の項目＋`updatedAt` を `updateData`）。
  文書が無いときは `notFound` → `createPublicProfileIfMissing` の後にもう一度書く（`ProfileViewModel.saveSectionVisibilityIfChanged`）。
- **`PublicProfile.toFirestoreData()` には入れない**。丸ごと上書きの道（`createPublicProfile`）で値が消えても、
  既定値＝閉じる側に戻るだけにするため（入れると、手元の古い値でサーバーの最新値を巻き戻しうる）。
- rules: 3 項目は「フィールド無し」または「bool」のみ許可。
  `users/{uid}/favorites` の get は「持ち主」か「フォロワー かつ `showsFavorites == true`」、list は加えて `limit <= 30`
  （⚠️ iOS `FavoritesViewModel` の `pageSize` 30 と一致させること）。
- 空カレンダーの入口は、持ち主が `showsSkyCalendar` を ON にしていて、見る人がフォロー中のときだけ開く（`UserProfileViewModel.entryState`。持ち主が ON のとき、フォローしていない人とゲストには入口の代わりにフォローを促す 1 行を出す）。
  設定画面の文言は「フォロワーがあなたのプロフィールから空カレンダーを見られます」（`ProfileSectionVisibilityEditor`）。

## recommendationNotices コレクション（「おすすめの空に選ばれました」通知の既読マーカー）⭐️（2026-09-24）

```json
{
  "noticeId": "string (ドキュメントID = {recommenderId}_{postId})",
  "recommenderId": "string",   // おすすめした人
  "postId": "string",          // おすすめされた投稿
  "ownerId": "string",         // 投稿者（通知の宛先）
  "createdAt": "timestamp",    // serverTimestamp
  "expireAt": "timestamp"      // TTL ポリシー用の期限（作成から 365 日）
}
```

- **Cloud Functions（`onPublicProfileUpdated`）だけが Admin SDK で書く**。rules はクライアントの read / write をすべて拒否。
- `create()` は既に存在すると失敗する＝「同じ人が同じ投稿を外して入れ直しても通知は最初の 1 回だけ」を原子的に守る
  （`notifyRecommended` は印を作れたときだけ通知を送り、印が既にあれば何もせずに抜ける）。
- 通知の条件: 他の人の**公開**投稿が新しく入ったとき／自分の投稿は通知しない／投稿者の `notifyReactions` が ON／
  投稿者がおすすめした人をブロックしていない。配信プレフはいいね・コメントと同じ `notifyReactions` に相乗り。
- 並べ替え・外しただけ・他フィールド（表示名・フォロー数など）の更新では、何も読まずに抜ける。
- アカウント削除時にクライアントからは消せない（rules で全拒否）。誰が誰の空を選んだかの記録を残し続けないよう、
  `expireAt` に **TTL ポリシー**を設定して自動削除する（未設定だと消えない）:
  `gcloud firestore fields ttls update expireAt --collection-group=recommendationNotices --enable-ttl --project=soramoyou-ios`
  印が消えた後に同じ組がまた入ると、印を作り直して通知の対象になる（期限は作成から 365 日・`recommendationCore.NOTICE_RETENTION_DAYS`）。

## musicTracks コレクション（投稿に付ける曲の一覧）⭐️（2026-12）

投稿に付けられる曲の一覧。曲は運営が用意したものだけで、利用者が曲を足すことは無い。設計は `docs/design-music.md`。

```json
{
  "trackId": "string (ドキュメントID。小文字の英数字とハイフンの 1〜64 字。例 sora-001)",
  "title": "string",                 // 画面に出す曲名
  "mood": "string",                  // 気分(calm/uplifted/wistful/dignified/dreamy)。posts.mood と同じ語彙
  "durationSec": "number",           // 秒。初版は 30
  "storagePath": "string",           // Storage のパス "music/{trackId}.m4a"
  "bytes": "number",                 // 音声ファイルの大きさ（600,000 以下）
  "order": "number",                 // 並びを手で固定したいときの整数。大きいほど上（既定 0）。一覧は 気分が合う曲 → order の大きい順 → 新しい順
  "isActive": "boolean",             // false = 取り下げ。一覧に出さず、付いている投稿では「曲なし」として表示する
  "addedAt": "timestamp"
}
```

- **読むのは誰でも（未ログインでも）・クライアントからは書けない**（`allow read: if true` / `allow write: if false`）。
  足す・取り下げるのは Admin SDK のスクリプト（`scripts/music-admin.js`）だけ。
- 音声は Storage の `music/{trackId}.m4a`。こちらも読むのは誰でも・クライアントからは書けない（`storage.rules`）。
  アプリは SDK でバイト列を取る（ダウンロード URL を文書に持たせない）。
- 一覧のクエリは全件取得（曲は数十件の想定）で、`isActive` と `order` はアプリ側で絞る・並べる。**複合インデックスは要らない**。
- 文書を消さずに `isActive=false` にする（消すと、その曲を付けた投稿がどの曲だったか分からなくなる）。
- rules のテスト: `functions/musicRules.emulator.test.js`。

## dailyPicks / dailyPickLog / dailyPickConfig コレクション（今日のおすすめのそらもよう）⭐️（2026-10-24）

毎朝 7:00（日本時間）に Cloud Functions の `publishDailyPick`（`functions/dailyPick.js`・純関数と定数は `functions/dailyPickCore.js`）が、
公開投稿から「今日の候補」を最大 5 件選んで書く。全員に同じ 1 日分が出る（1 件目が主役）。
候補は公開投稿を 1 件ずつ同じ重みで混ぜて選ぶので、公開投稿が多い人ほど主役になりやすい（過去 30 日に主役になった人は避けるので、続けて選ばれにくい）。

> ⚠️ **「私のおすすめの空」（`publicProfiles.recommendedPostIds`・`recommendationNotices`・`onPublicProfileUpdated`）とは別物。**
> あちらは利用者が自分のプロフィールに飾る最大 3 件。こちらはサーバーが毎朝ランダムに選ぶ「今日の 1 枚」。名前は `dailyPick` 系で分けている。

### 日付の鍵（dateKey）と時刻

- 鍵は `yyyy-MM-dd`。**日本時間で「今 − 7 時間」の日付**（6:59:59 までは前日の鍵、7:00 から当日の鍵）。
- 定期実行は毎朝 7:00 JST（`0 7 * * *`・`Asia/Tokyo`・`maxInstances: 1`・`retryCount: 2`）。
- 通知を送ってよいのは **07:00 以上 21:00 未満（JST）** の間だけ。選び終えた時刻でなく、通知の直前に時刻を取り直して判定する。
- 通知の配信プレフは いいね・コメント と同じ `notifyReactions` に相乗り（新しい設定項目は無い）。

### dailyPicks/{dateKey}（アプリが読む「今日の候補」）

```json
{
  "dateKey": "string (ドキュメントID と同じ・yyyy-MM-dd)",
  "postIds": ["string"],      // 候補の投稿 ID（最大 5 件・先頭が主役）。投稿者の uid・名前は入れない
  "createdAt": "timestamp"    // 選んだ時刻
}
```

- **`publishDailyPick`（Admin SDK）だけが書く**。`dailyPickLog` と同じ batch の `create` で書くので、両方が一緒に現れる（片方だけ見えることが無い）。
- ルール: **未ログイン（ゲスト）も含め、鍵を指定した `get` だけ許可**。`list` と書き込みはすべて拒否。

### dailyPickLog/{dateKey}（選んだ記録・誰も読めない）

```json
{
  "dateKey": "string",
  "candidates": [{ "postId": "string", "userId": "string" }],  // 候補と投稿者。先頭が主役（通知の宛先）
  "relaxedCount": "number",     // 「最近主役になった投稿者を避ける」を緩めて足した件数
  "scanned": "number",          // 走査した公開投稿の件数
  "total": "number",            // 公開投稿の総数（count クエリ）
  "truncated": "boolean",       // 走査が上限（50000 件）に届いたか
  "reportedCount": "number",    // 通報された投稿の数（postId の重複を除く）
  "createdAt": "timestamp",
  "expireAt": "timestamp",      // TTL ポリシー用の期限（作成から 90 日）
  "notifyClaimedAt": "timestamp", // 通知を送る権利の印。通知の段で、送る前に書く（選んだ時点では無い）
  "notifyResult": "string"        // 通知の結果。通知の段で、送った後に書く（下記）
}
```

- **`publishDailyPick`（Admin SDK）だけが読み書きする**。ルールは読み書きとも拒否。
- `notifyClaimedAt` はトランザクションで先に書く＝何回起き直しても・同時に 2 本走っても、通知は多くて 1 回。
- `notifyResult` が取りうる値（`functions/index.js` の `notifyDailyPickOwner` の戻り値と、`dailyPick.js` が通知関数の例外時に書く値）:
  - `attempted`: 送信を**試みた**（届いたかは分からない。送信関数が失敗を握りつぶすため "sent" とは書かない）
  - `no_user`: 宛先の `users` 文書が無い
  - `no_token`: FCM トークンが無い
  - `pref_off`: 宛先の `notifyReactions` がオフ
  - `error`: 通知関数が例外を投げた
  - 通知をオフ・時間帯外で送らなかった回、権利を取れなかった回は `notifyResult` を書かない（関数の戻り値には `skipped_disabled` / `skipped_window` / `already_claimed` などが出るがログ文書には残らない）。
  - `notifyClaimedAt` はあるのに `notifyResult` が無い＝送る権利を取った後に落ちた回。通知は届いたかもしれないし、送れていないかもしれない（再試行しても送らない＝多くて 1 回を優先した取りこぼし）。
  - 送る権利を取るトランザクションそのものが失敗した回は、関数が例外を投げ、定期実行の再試行（2 回）でやり直す（再試行の回も印を見るので、送るのは多くて 1 回）。
- 過去 30 日分の `candidates[0].userId` を読んで「最近主役になった投稿者」を避ける（足りなければ主役になった日が古い順に緩める）。
- TTL: `expireAt`（作成から 90 日・`dailyPickCore.LOG_TTL_DAYS`）は TTL ポリシー用の項目。有効にするコマンド:
  `gcloud firestore fields ttls update expireAt --collection-group=dailyPickLog --enable-ttl --project=soramoyou-ios`
  「過去 30 日」は日付の鍵 30 件（`previousDateKeys`・`RECENT_DAYS`）を `getAll` で直接引くので、それより古い記録は読まない。

### dailyPickConfig/settings（設定・誰も読めない）

```json
{
  "excludedUserIds": ["string"],  // 運営・テスト用アカウントの UID。リポジトリには書かない
  "notifyEnabled": "boolean"      // 通知のオン/オフ。1.17.0 の公開日までは false
}
```

- 文書 ID は `settings` 固定。**手で作る**（コンソール）。`publishDailyPick` は読むだけ。ルールは読み書きとも拒否。
- **文書が無い・`excludedUserIds` が文字列の配列でない（空文字が混じる場合も含む）ときは、何も選ばない**（安全側）。空配列はOK（除外なし）。
- `notifyEnabled` は `true` のときだけ通知する（それ以外・欠けは通知なし）。

### インデックス

- 公開投稿の読み出しは `posts` の `visibility == public` の等式だけ（`orderBy` なし）なので、**複合インデックスは要らない**。
  ⚠️ `orderBy` を足すと複合インデックスが要るようになる。
- 公開投稿が 50000 件を超えると、`orderBy` が無いので文書 ID 順の先頭 50000 件だけを読む＝毎日同じ一部から選ぶ（ID が後ろの投稿は候補にならない）。そうなったら `truncated` が true になり警告ログが出る。
- 通報（`reports`）は `limit` を付けずに `postId` だけを全部読み、通報された投稿を候補から外す。重複を除いた件数は、選んだ日の `dailyPickLog.reportedCount` に書く。

### いざというとき: ふさわしくない投稿が選ばれたら

Firebase コンソールで `dailyPicks/{その日の鍵}` の `postIds` から、その postId を消す。コードの事実として:

- **その日のうちに関数が選び直すことは無い**（`dailyPickLog/{その日の鍵}` があれば選ぶのを飛ばす）。
- **すでに送った通知は取り消せない**。
- 将来の日に再び選ばれないのは、`reports` に postId がある投稿と、`visibility` が `public` でない投稿と、`excludedUserIds` の人の投稿（その人の投稿がすべて外れる）だけ。
  `postIds` から消しただけでは、将来また選ばれうる（外したい投稿は通報の記録を作るか、非公開にする必要がある）。
- アプリ側の動き（前日の候補へのフォールバック・次の候補へ進む）は**まだ実装されていない**（PR-2 で予定）。

## そらとも（友達グループで空を共有）のコレクション ⭐️（2026-10-04・spec: `.kiro/specs/soratomo/`）

公開前ゲート（2026-10-08・spec: `.kiro/specs/soratomo-release-gate/`）で、投稿の書き手・利用者の記録の項目・通報の記録・語のリストを足した。

| コレクション | 文書ID | 項目 | 書き手 |
|---|---|---|---|
| `soratomoGroups` | 自動ID | `name`・`ownerId`・`inviteCode`・`memberCount`・`createdAt`・`lastActivityAt` | Functions |
| `soratomoGroups/{groupId}/members` | uid | `uid`・`role`（`owner` / `member`）・`joinedAt` | Functions |
| `soratomoGroups/{groupId}/skies` | 自動ID（アプリが決める） | `authorId`・`caption`（任意）・`width`・`height`・`createdAt`（サーバー時刻） | 作成は Functions（Callable の `soratomoCreateSky`）・削除はアプリ（投稿者本人だけ） |
| `soratomoGroups/{groupId}/skies` に足した項目（リアクション・soratomo-reactions spec） | 上と同じ文書 | `reactions`（map・キーは付けた人の uid・値は `{ kind, at }`。`kind` は 7 つの名前のどれか・`at` はサーバー時刻。無ければ 0 件）・`reactorIds`（string の配列・`reactions` のキーと同じ uid の集合・片づけの array-contains のためだけに持つ） | Functions だけ（Callable の `soratomoSetReaction` と、抜ける・退会・利用停止の片づけ）。`firestore.rules` の `update: false` は変えない。アプリは `reactorIds` を読まず、知らない項目（1.15.0 の端末では両方）は読み捨てる前提 |
| `soratomoGroups/{groupId}/reactionNotifyState` | 投稿者の uid | `lastSentAt`（その投稿者へ、このグループのリアクションの通知を最後に送った時刻） | Functions だけ。ルールで誰にも読み書きさせない。新着投稿の `notifyState` とは別の枠 |
| `soratomoGroups/{groupId}/reactionNotices` | skyId | `notifiedReactorIds`（その投稿について、投稿者へ通知を送った付けた人の uid の配列・最大 20） | Functions だけ。ルールで誰にも読み書きさせない。同じ人の同じ投稿で通知は 1 通まで |
| `soratomoGroups/{groupId}/notifyState` | 受信者の uid | `lastSentAt`・`lastSkyId` | Functions |
| `soratomoInviteCodes` | 招待コード | `groupId`・`createdAt` | Functions |
| `soratomoUsers` | uid | `groupCount`・`lastCreateRequestId`・`lastCreatedGroupId`・`updatedAt`・`guidelineVersion`（同意したガイドラインの版）・`guidelineAgreedAt`（同意の日時・サーバー時刻）・`suspendedAt`（利用停止の日時・停止中だけ持つ） | Functions（同意は Callable の `soratomoAgreeGuideline`・停止と解除は運用スクリプト） |
| `soratomoUsers/{uid}/groups` | groupId | `groupId`・`joinedAt` | Functions |
| `soratomoReports` | `{groupId}_{skyId}_{通報者の uid}` | `groupId`・`skyId`・`authorId`（受け付けたときの実際の投稿者）・`reporterId`・`reason`（5つ）・`createdAt`・`forwardStatus`（`pending` / `sent`）・`forwardAttempts`・`forwardedAt`・`reviewedAt`・`reviewResult`（`no_violation` / `violation`） | Functions（通報の Callable・転送）・運用スクリプト（確認の結果） |
| `soratomoConfig` | `ngWords` | `words`（NG ワードの文字列の配列・最大 5,000）・`updatedAt` | 運用スクリプト（`scripts/soratomo-ngwords.js`）だけ |
| `soratomoPendingLeaves` | `{uid}_{groupId}` | `uid`・`groupId`・`episodeId`（回の札）・`leftAt`（回を始めた時刻・Functions の時計） | Functions だけ（抜ける Callable `soratomoLeaveGroup` が書き、片づけが終わると消す。定期実行 `soratomoHousekeeping` が続きを進める）。ルールで誰にも読み書きさせない |

- 画像は Storage の `soratomo/{groupId}/{authorId}/{skyId}/display.jpg` と `thumb.jpg`。パスは iOS の `SoratomoImagePaths` だけが作る。`skies` には画像のパスや URL の項目を持たない（`soratomoCreateSky` の入力検査が書かせない）。公開前ゲートでも Storage のパスの形と `storage.rules` は変えていない。退会と利用停止では、その人の画像を共通の削除（`functions/soratomoDeletion.js`）が消す。
- 抜ける（Callable の `soratomoLeaveGroup`・leave-group spec）では、抜けた人のそのグループの投稿と画像・通知の間引き（`notifyState`）・所属の写し（`soratomoUsers/{uid}/groups/{groupId}`）を共通の削除（`functions/soratomoDeletion.js` の `leaveSoratomoGroup`）が消す。最後の 1 人が抜けるときはグループごと消える。ほかのグループと通報の記録（`soratomoReports`）には触れない。片づけが終わるまで `soratomoPendingLeaves` の印が残り、その間の同じグループへの参加は `leave_pending` で断る。
- 抜ける・退会・利用停止では、本人が付けたリアクション（ほかの人の投稿の `reactions.{uid}` と `reactorIds` から本人）と、通知の印 `reactionNotices` の中の本人も消す（共通の削除の手順 2b）。リアクションの通知の間引き `reactionNotifyState/{uid}` は手順 3 で消す。投稿の削除では、削除トリガー `onSoratomoSkyDeleted` が `reactionNotices/{skyId}` を消す。リアクションの付いた投稿は、`authorId` だけを見る既存のルールのまま投稿者が削除できる（soratomo-reactions spec）。
- 投稿の作成は `firestore.rules` で閉じた（`allow create: if false`）。項目・キャプション・幅と高さの検査は `functions/soratomoCore.js` の `validateSkyInput`、利用停止・メンバー・NG ワードの検査は `soratomoStore.js` の `createSkyTx` が行い、どちらも Callable の `soratomoCreateSky` の中で順に呼ばれる（release-gate 要件 11.5）。
- 利用者の記録（`soratomoUsers/{uid}`）は本人だけが読める（同意と利用停止の項目を含む）。書き込みはルールで拒否（release-gate 要件 8.9・10.14）。
- 通報の記録（`soratomoReports`）と語のリスト（`soratomoConfig`）は、ルールで誰にも読み書きさせない（通報者本人も読めない・release-gate 要件 6.10・11.10）。語のリストのファイルはリポジトリに置かない（投入スクリプトがリポジトリと Git の作業ツリーの中のファイルを拒否する）。Functions は 5 分キャッシュして読む。
- ⚠️ **G5（プライバシーポリシーとプライバシーラベル）への引き継ぎ**: 通報の記録は、通報者または投稿者が退会しても消さない（release-gate 要件 6.11）。通報が届くと、通報の記録・投稿・グループ・投稿者・通報者の**内部 ID** と理由と受け付けた時刻を、開発者の Discord（フィードバックとは別の通報専用のチャンネル）へ送る（キャプション・グループ名・表示名・招待コード・画像は送らない・要件 7.2）。ポリシーとラベルに、この保持と第三者（Discord）への送信を書く必要がある。
- そらともの投稿は iOS では `SoratomoSky`（既存の `Post` とは別の型）。既存の画面・お気に入り・おすすめ・ウィジェット・カレンダーへは型の上で渡せない（要件 13.2〜13.4）。
- サブコレクションに `posts` の名前を使わない。collectionGroup のクエリと `{path=**}` のルールも使わない（既存の投稿のクエリ・ルールに混ざらないため・要件 13.1）。
- 読み書きの条件は `firestore.rules` と `storage.rules` の `soratomo` の節（登録済みでログイン〔`firebase.sign_in_provider` が `anonymous` でない〕とメンバー判定）。ルールのテストは `scripts/rules_test_soratomo.py`（通常と `--mutants`）。
- 1.15.0 から、Android 版のアカウントを含むログインした全員に開いている。
- **一致させる値**（片方だけ変えると、アプリが通すものをサーバーが拒否する、またはその逆になる）。文字数はすべてコードポイントで数える。
  - 招待コードの字種・長さ・区切りの文字: iOS `SoratomoInviteCode` ⇔ Functions `soratomoCore.js`（`INVITE_ALPHABET`・`INVITE_CODE_LENGTH`・`INVITE_CODE_SEPARATORS`）
  - グループ名の上限 30: iOS `SoratomoTextRules.groupNameMax` ⇔ Functions `GROUP_NAME_MAX`
  - キャプションの上限 100 と改行の禁止: iOS `SoratomoTextRules`（`captionMax`・`sanitizeCaption`）⇔ Functions `soratomoCore.js` の `validateSkyInput`（`CAPTION_MAX`・`CAPTION_LINE_BREAKS`）。旧ルールの `isValidSoratomoCaption` は公開前ゲートで消した
  - 画像の幅・高さの上限 2048: iOS の表示用の画像の縮小（長辺 2048px）⇔ Functions `SKY_DIMENSION_MAX`
  - リアクションの名前と絵文字（7 つ。名前は Firestore の `reactions` の `kind` に保存する値）: iOS `SoratomoReactionKind`（`Models/SoratomoReactions.swift`）⇔ Functions `soratomoCore.js` の `REACTION_KINDS`。`sunset` = U+1F305（Unicode の名前は SUNRISE・アプリでは「夕焼け」）／`cloud` = U+2601 U+FE0F／`rainbow` = U+1F308／`sparkles` = U+2728／`eyes` = U+1F440／`red_heart` = U+2764 U+FE0F／`blue_heart` = U+1F499。保存する値は名前だけで、絵文字は通知の本文と画面にだけ出る。絵文字は正規化せず、異体字セレクタ U+FE0F の有無まで一致させる
  - ガイドラインの版 1: iOS の版の定数（release-gate tasks 9.5 で置く）⇔ Functions `GUIDELINE_VERSION`。版を上げると、同意し直すまで作成と参加が止まる

---

## Firebase使用時の重要事項

### セキュリティ
- ✅ APIキーは**必ず環境変数**で管理（`.env`ファイル）
- ✅ `.env`ファイルは`.gitignore`に追加
- ✅ Firestoreのセキュリティルールを適切に設定
- ✅ 認証状態を常に確認してからデータアクセス

### パフォーマンス
- ✅ 不要なリアルタイムリスナーは必ず削除
- ✅ クエリは必要最小限に（limitを活用）
- ✅ 画像は適切なサイズに圧縮してからアップロード

### 「そらもよう」特有のセキュリティ
- ✅ Firebase Security Rulesの設定（ユーザーは自分のデータのみ編集可能）
- ✅ 画像のアクセス制御（公開設定に応じた表示制限）
- ✅ 投稿の公開設定（public / followers / private）

### 「そらもよう」特有のパフォーマンス
- ✅ 画像の遅延読み込み（LazyLoad）
- ✅ サムネイル生成で通信量削減
- ✅ Firestoreクエリの最適化
- ✅ 画像圧縮（JPEG 80-90%、最大5MB）
- ✅ ページネーション実装（無限スクロール）

### 画像処理
- ✅ Core ImageフレームワークまたはCIFilterを使用
- ✅ リアルタイムプレビュー
- ✅ 編集パラメータの保存（下書き機能用）
- ✅ EXIF情報の読み取り
- ✅ 色分析アルゴリズムの実装

### ユーザビリティ
- ✅ ローディング表示
- ✅ エラーハンドリング
- ✅ オフライン対応（可能な範囲で）
- ✅ 未ログインユーザーの閲覧制限（写真3枚まで）

---

## あなた向けフィードのクエリ形状（Wave 4 / PR-7・2026-08-20）⭐️

ホーム「あなた向け」セグメントは `posts` への3系統のクエリを k-way マージして1本のフィードにする
（組み立ては `Services/ForYouFeedSourceBuilder.swift`、マージは `Services/MergedFeedPaginator.swift`）。

| ID | クエリ形状 | チャンク上限 | インデックス |
|---|---|---|---|
| A1 | `visibility == 'public'` + `userId in [...]` + `createdAt DESC` | 30（`in` の上限） | `visibility + userId + createdAt DESC`（deploy 済み） |
| A2 | `visibility == 'followers'` + `userId in [...]` + `createdAt DESC` | **8** ⚠️ | 同上 |
| B | `visibility == 'public'` + `hashtags array-contains-any [...]` + `createdAt DESC` | 30 | 既存の `visibility + hashtags CONTAINS + createdAt DESC` |

### ⚠️ A1 と A2 を `visibility in ['public','followers']` の1本に統合してはいけない

rules の followers 枝（`isFollowing(resource.data.userId)`）は `userId in [...]` の**要素1件ごとに
`exists()` を1回消費**する。統合すると論理和が 2N に膨らんで exists() 予算で縛られ、
安全なはずの公開投稿までクエリ全体が巻き添えで denied になる。
また **未フォロー相手に `'followers'` を含むクエリを投げてはいけない**（rules は結果のフィルタ
ではなく静的証明。1枝でも証明できなければクエリ全体が denied）。

### A2 チャンク=8 の根拠（R2 実測・2026-08-20）

- Firebase 公式の文書上、rules の `exists()`/`get()` は「1リクエスト10回まで」
- **実測では A2 の `userId in [N]` は N=8 も N=12 も本番 rules を通過**（PostHog の
  error_occurred ゼロ＋for_you_feed_loaded 正常着弾で確認）＝ `in` 分解後の枝ごとに
  予算が効いている可能性が高い
- ただし文書化された上限は 10 のままなので、**出荷値は余裕を持って 8**
  （上限ちょうどで設計しない）。現データはフォロー中12人が上限のため N>12 は未測定

---

## いいねランキング（週間 / 月間）のクエリ形状（2026-09-24）⭐️

ギャラリーの並び替えチップ「週間」「月間」（`ViewModels/GalleryViewModel.swift` / `Services/RankingService.swift`）。
**期間中に押されたいいね**（`likes.createdAt` が直近 7 日 / 30 日）をアプリ内で数えて上位 30 件を出す。
全期間の累計である `posts.likesCount`（「人気」チップ）は使わない（期間で区切れず、クライアントの ±1 でずれうるため）。

| 手順 | クエリ形状 | 上限 | インデックス |
|---|---|---|---|
| 1 | `likes`: `createdAt >= 期間の開始` + `createdAt <= 今` + `order(by: createdAt DESC)` | **3000 件**（`RankingService.likeReadLimit`） | **不要**（同じフィールドの範囲＋並び替え＝単一フィールドの自動インデックス） |
| 2 | `posts/{postId}` を 1 件ずつ `get`（暫定いいね数の多い順に 30 件ずつ） | 合計 **90 件**（`maxPostFetches`） | 不要 |

- 集計ルール（`Services/RankingAggregator.swift`・純関数でテスト済み）:
  - 投稿者本人のいいねは数えない／公開投稿だけ／閲覧者がブロックしている人の投稿は除いて順位を詰める
  - 同数は同順位（1, 2, 2, 4）。並びは同数なら「最新のいいねが新しい順」→ postId
- 期間の上限は `今`（`RankingService.fetchRanking` が `to: now` で `fetchLikes` を呼ぶ）。
- ⚠️ 手順 1 に `postId` などの等値フィルタを足すと複合インデックスが要る（deploy が必要になる）。
- ⚠️ 読み取り量はいいねの件数に比例する。`ranking_loaded` イベントの `like_count` / `is_truncated` を見て、
  `is_truncated=true` が出始めたら（＝期間の古い側を数え漏らしている）Cloud Functions の定期集計へ切り替える。
  切り替えは `RankingServiceProtocol` の実装を差し替えるだけで済むようにしてある。
- チップを行き来するたびに読み直さないよう、`GalleryViewModel` で期間ごとに 5 分キャッシュ（引っ張って更新で破棄）。
- 時間帯／空の種類で絞り込み中は「人気」と同じくランキングを選べない（新着に固定）。

---

## 反応してくれた人一覧のクエリ形状（2026-08-25）⭐️

プロフィール →「反応してくれた人を見る」（`Views/ReactedUsersView.swift` /
`ViewModels/ReactedUsersViewModel.swift`）は2段で辿る。

| 手順 | クエリ形状 | 上限 | インデックス |
|---|---|---|---|
| 1 | `posts`: `userId == 自分` + `createdAt DESC` | 60件取得 → 非公開を除外 → 先頭30件 | 既存（`fetchUserPosts`） |
| 2 | `likes`: `postId in [...]` | **30**（`in` の上限）／読み取り 500件 | **不要**（等値1本のみ・単一フィールドの自動インデックスで足りる） |

### ⚠️ `likes` に `order(by:)` を付けない

`postId in [...]` に `order(by: "createdAt")` を足すと複合インデックスが要る。
並べ替えはクライアント側の集約（`ReactedUsersViewModel.aggregate`）で行うので、
**インデックス deploy を増やさない**方を選んでいる。

その代わり `limit(to: 500)` は「**非常弁であって正確な上位 N 件ではない**」。
`order(by:)` が無いため、上限に達したときに切り捨てられるのはドキュメント ID 順の後ろ側で、
新しい順の上位が残る保証はない。1 回に読むのは 500 件まで（`FirestoreService.likesFetchLimit`）。

⚠️ **上限に張り付くと表示件数が過小になる**。切り捨てられるのは末尾ではなく
ドキュメント ID 順の任意の部分集合なので、全員の「N件のいいね」が同時に目減りし、
人によっては一覧から丸ごと消える。**例外にもエラーにもならない**ため、
`reacted_users_loaded` の `like_count` パラメータ（500 に張り付いていたら要対処）と
`fetchLikes` の警告ログでのみ検知できる。現在のデータ量（全体で 100 件未満）では
到達しないが、投稿が伸びたら**分割取得か件数の別出典**へ切り替えること。

### ⚠️ 「最近の投稿」であることを画面に明示する

`in` の上限30により、この一覧は **直近30件（非公開を除く）の投稿への反応**しか出ない。
それより古い投稿への反応は出ないので、画面の文言でそう名乗ること（全期間の反応が出ると誤解させない）。
