# App Store Connect「App のプライバシー」入力表 ⭐️

> ASC → アプリ → **App のプライバシー** のフォームに入れる内容。
> 出典は `Soramoyou/PrivacyInfo.xcprivacy`（コードを実査して作成）。**こことマニフェストは必ず一致させること。**
> 最終確認: 2026-12-31（「空を仰ぐ」の広告カードで「広告データ」を足して 11 種類に。マニフェストにも同じ日に足した。公開中の App Store のページの申告とも見比べた＝2 章）
> その前: 2026-12-11（空写真の自動アルバムで「パフォーマンスデータ」を足して 10 種類に。マニフェストにも同じ日に足した）

## 0. 最初の質問

| 質問 | 回答 |
|---|---|
| このAppはデータを収集しますか？ | **はい** |

---

## 1. 収集するデータ（11種類）

各項目は ASC 上で **「App機能」「分析」などの用途** と
**「ユーザーにリンク」「トラッキングに使用」** の2つのフラグを聞かれる。

| # | ASC のカテゴリ | 項目 | 用途 | ユーザーにリンク | トラッキングに使用 |
|---|---|---|---|---|---|
| 1 | 連絡先情報 | **メールアドレス** | App機能 | **はい** | いいえ |
| 2 | 識別子 | **ユーザーID** | App機能, 分析 | **はい** | いいえ |
| 3 | 連絡先情報 | **名前** | App機能 | **はい** | いいえ |
| 4 | ユーザーコンテンツ | **写真またはビデオ** | App機能 | **はい** | いいえ |
| 5 | ユーザーコンテンツ | **その他のユーザーコンテンツ** | App機能 | **はい** | いいえ |
| 6 | 位置情報 | **正確な位置情報** | App機能 | **はい** | いいえ |
| 7 | 購入 | **購入履歴** | App機能 | **はい** | いいえ |
| 8 | 使用状況データ | **製品の操作** | 分析 | **はい** | いいえ |
| 9 | 診断 | **クラッシュデータ** | App機能 | **はい** | いいえ |
| 10 | 診断 | **パフォーマンスデータ**（Performance Data） | 分析 | **はい** | いいえ |
| 11 | 使用状況データ | **広告データ**（Advertising Data） | 分析 | **はい** | いいえ |

### 各項目の根拠（審査で聞かれたら答えられるように）

| # | 何を・どこへ |
|---|---|
| 1 | Firebase Auth のアカウント作成／ログイン。ご意見の返信用のメールアドレス（`feedback.replyEmail`・任意・iOS 125 以降の予定）も同じ項目で、用途は「App機能」のまま（ご意見への返信＝カスタマーサポート）。返信先（欄、空なら登録メール）は関数 `mailFeedbackToSupport` が開発者の Gmail へ送る |
| 2 | Firestore の `userId`、Analytics/Crashlytics の `setUserID`（**内部UIDのみ**。email や表示名は渡さない）。そらともでは、グループの参加・通報の記録の uid と、ガイドラインに同意した版と日時（`soratomoUsers` の `guidelineVersion`・`guidelineAgreedAt`）。リアクションを付けた人の uid（投稿の `reactions` のキーと `reactorIds`）と、リアクションの通知を送った相手の uid（`reactionNotices` の `notifiedReactorIds`） |
| 3 | プロフィールの表示名（`users.displayName`）。そらともの投稿者名・メンバー一覧・リアクションの押した人の一覧と、リアクションの通知の本文にも出す（そらとも専用の名前は無い） |
| 4 | 投稿画像を Firebase Storage へアップロード。そらともの投稿画像は Storage の `soratomo/` 配下（位置情報などのメタデータは送る前に落とす） |
| 5 | キャプション・ハッシュタグ・コメント・アプリ内フィードバック本文・そらとものグループ名と投稿のキャプション・そらとものリアクション（決まった 7 種類から選んだ 1 つの名前と時刻。投稿の `reactions`） |
| 6 | 投稿に位置情報を付けた場合の緯度・経度（`posts.location`）。**付けるかは投稿ごとに選択制** |
| 7 | 「空を動かす」回数パックの `transactionId` / `productId` / 購入日時。**決済情報は Apple が処理し受け取らない** |
| 8 | `LoggingService` → Firebase Analytics の画面表示・主要操作イベント（PII は sanitize 済み）。そらとものリアクションのイベント（`soratomo_reaction_added`・`soratomo_reaction_removed`・`soratomo_reaction_failed`・`soratomo_reactions_viewed` と、`soratomo_notification_opened` の `type`=`reaction`）も同じ窓口から送る（uid・グループID・投稿ID・名前は入れない）。1.22.0 から、`sky_album_scan_finished` に `ran_in_background`（アプリを離れている間に判定が進んだか）と `stopped_by_os`（OS に止められたか）の 2 つの真偽値が付く。種類は増えない |
| 9 | Crashlytics。`setUserID` で内部UIDを紐づけているため「リンクあり」 |
| 10 | `LoggingService` → Firebase Analytics と PostHog の、処理にかかった時間。空写真の自動アルバムの 1 枚あたりの判定の時間（`sky_album_scan_finished` の `ms_per_photo`）。同じ種類の既存の項目に、編集の `duration_ms` がある。製品の操作（#8）と同じ窓口で内部UIDと一緒に送るため「リンクあり」 |
| 11 | 「空を仰ぐ」で見た広告カードの枚数（`sky_gaze_session_ended` の `ads_viewed`・1.21.0 から）。製品の操作（#8）と同じ窓口で送る。広告の中身は送らない。広告を押した（`sky_gaze_ad_tapped`・`ad_tapped`）と、広告で終わった（`ended_on_ad`）は、製品の操作（#8）の範囲と読んだ |

> **そらとも（友達グループ・1.15.0 で一般公開）で新しい種類は増えない。**
> 通報の理由は 5 つの固定の選択肢（`functions/soratomoCore.js` の `REPORT_REASONS`）で、自由記述は無い。
> 運営の Discord へ転送するのは内部ID・理由・時刻だけ（`buildReportForwardPayload`）。
> 本体の通報（`reports`）で運営の Discord へ送るのは、理由と投稿の内部IDと Firebase コンソールへのリンクだけ（`functions/reportDiscord.js` の `buildReportPayload`）。
> 表と `PrivacyInfo.xcprivacy` は 9 種類のまま（2026-10-12 に開発者が承認・soratomo-public-launch tasks 10.4）。
>
> **そらとものリアクション（リアクションを含む版）でも新しい種類は増えない。**
> 付けられるのは決まった 7 種類の絵文字（`functions/soratomoCore.js` の `REACTION_KINDS`）から 1 つだけで、自由な文字は保存しない。
> 保存するのは付けた人の内部ID・種類の名前・時刻だけ（投稿の `reactions`・`reactorIds`）。通知の記録（`reactionNotices`・`reactionNotifyState`）も内部IDと時刻だけ。
> 表と `PrivacyInfo.xcprivacy` は 9 種類のまま（2026-10-22 に開発者が承認・soratomo-reactions tasks 14.5）。
>
> **ご意見の返信用のメールアドレス（2026-11-20 の PR 1・アプリの欄は PR 2）でも新しい種類は増えない。**
> メールアドレス（#1）は既に「App機能・ユーザーにリンク」で申告している。返信はカスタマーサポートなので、用途は「App機能」のまま。
> ⚠️ 確かめる項目（Android のデータ セーフティ）: Android には欄が無いが、空欄のときは登録メールへ返信することがある（関数が登録メールを開発者の Gmail へ送る）。
> Play Console の「メールアドレス」の目的に、この返信が今の申告で含まれているかを、**PR 1 の関数（`mailFeedbackToSupport`）を deploy する前に**確かめる（まだ確かめていない）。
> 関数を出した時点で、欄の無い古い iOS と Android のご意見でも登録メールが Gmail へ送られ始めるため（PR 2 を待たない）。
> deploy の順は Hosting（プライバシーポリシー）→ Rules → secret → 関数。
>
> **空写真の自動アルバムで「パフォーマンスデータ」（#10）を足した。**
> 判定は端末の中だけで行い、写真・写真の識別子・位置は送らない。送るのは件数・決まった値と、1 枚あたりの判定の時間だけ。
> 時間を「製品の操作」でなく「パフォーマンスデータ」として申告すると決めた（2026-12-11 に開発者が承認・sky-photo-auto-album tasks 17.3）。

---

## 2. ⚠️ 広告（AdMob）の扱い

**1 章の表は「このアプリのコードが送るもの」だけ。ASC の申告には、AdMob などの SDK が集める分も要る。**
（Apple の説明: 第三者の SDK が集めるデータも、アプリの申告に含める）

- `PrivacyInfo.xcprivacy` には、SDK の分を重複して書かない（SDK が自前のマニフェストで宣言している）
- ASC には、SDK の分も入れる。下の表のとおり、**もう入っている**

### 公開中の申告（2026-12-31 に App Store のページの詳細を読んだ・1.20.0）

ASC の画面ではなく公開中のページで読んだ。編集中でまだ公開していない変更は、ここには出ない。

| 用途 | 出ている項目（すべて「ユーザに関連付けられたデータ」） |
|---|---|
| サードパーティ広告 | おおよその場所・デバイスID・製品の操作・広告データ・パフォーマンスデータ・その他の診断データ |
| アナリティクス | おおよその場所・ユーザID・デバイスID・製品の操作・広告データ・その他の使用状況データ・クラッシュデータ・パフォーマンスデータ・その他の診断データ |
| アプリの機能 | 購入履歴・詳細な位置情報・メールアドレス・名前・写真またはビデオ・その他のユーザコンテンツ・ユーザID・クラッシュデータ・その他の診断データ |

「ユーザのトラッキングに使用されるデータ」には、ID と使用状況データが出ている。

> ⚠️ トラッキングの項目があるので、**ATT の実装が必須**。
> 本アプリは `AdService.requestTrackingAuthorization()` で ATT を実装済みなので整合する。

---

## 3. プライバシーポリシーURL

```
https://soramoyou-ios.web.app/privacy/
```

- Firebase Hosting で公開（`hosting/privacy/index.html`）
- 本文の原本は `SettingsView.privacyPolicyText`。
  **`scripts/build-privacy-policy-html.py` で生成**するので、アプリ内とホスト版はドリフトしない
- アプリ内の本文を変えたら: 生成スクリプト実行 → `firebase deploy --only hosting --project soramoyou-ios`

> ⚠️ **記録と現物のずれ（2026-10-13）**: 提出時（1.15.0 の審査提出 2026-10-13 20:34）の ASC の実際の指し先は、
> 上の URL ではなく **Google サイトの「利用規約」ページ**だった（`privacyChoicesUrl` も同じ）。
> 同日 21:19 に、審査中の appInfo（1.15.0 と一緒に出る側）の `privacyPolicyUrl` と `privacyChoicesUrl` の両方を上の URL へ直した。
> 公開中の appInfo（1.14.0 側）は `409 INVALID_STATE`（今の状態では変えられない）で直せず、1.15.0 の公開で入れ替わる。公開の後に読み直して確かめる。
> 追記（2026-10-15 00:36）: 1.15.0 の公開の後に ASC の API で読み直した。appInfo は 1.15.0 側の 1 つだけになり、2 つの URL とも上の URL になっていた。App Store のページの表示（00:45）はまだ 1.14.0 のままで、表示が新しくなった後の確認は未。
> 確かめ方: 文書ではなく現物で。ASC の API の `appInfoLocalizations` の `privacyPolicyUrl`／`privacyChoicesUrl` を読む。

---

## 4. 入力後のチェック

- [ ] 11項目すべてに「用途」「リンク」「トラッキング」を設定した
- [ ] AdMob 由来の項目（2 章）が残っていて、ID と使用状況データのトラッキングが「はい」になっている
- [ ] プライバシーポリシーURLが 200 で開ける
- [ ] `PrivacyInfo.xcprivacy` の宣言と食い違っていない
      （食い違うと Apple 側で警告・審査で指摘される）
