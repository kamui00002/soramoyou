# PostHog の画面名（`$screen_name`）一覧 ⭐️☁️

PostHog の `$screen` イベントと、ほかの全イベントの `$screen_name` に入る画面名の一覧です。
名前は英語の短い固定名（スネークケース）。**コードの一覧は `Soramoyou/Soramoyou/Services/ScreenTracking.swift` の `AppScreen`**。
画面名を足す・変えるときは、コードとこの表の両方を同時に変えてください（勝手に増やさない）。

## 決まり

- **単独の画面**は自分の名前（例: `zukan`）。シートや全画面で出していても、どこから開いても同じ名前。
- **モーダルの小さなシート**（共有・地図・曲選び・規約など）は `親画面.シート名`（例: `post_detail.share`）。
- 画面が見えたときに `$screen` を 1 回送る。シートを閉じて親画面に戻ったときも、親画面の `$screen` を送る。
- 怒りタップ（`$rageclick`）・自動計測のタップ（`$autocapture`）を含む**全イベントの `$screen_name`** を、
  送る直前に「今見えている画面」の名前に付け替える（`$screen` と `$snapshot` は除く）。
  SDK が入れていた SwiftUI の内部の型名（`PresentationHostingController<AnyView>` など）は、
  `$rageclick` / `$autocapture` に限り `raw_screen_name` に残す。
- 「以前の名前」は、この変更より前に `$screen` で送っていた日本語の名前。古いインサイトを直すときに使う
  （「—」は以前は送っていなかった画面）。

## 一覧

### タブ（ログイン済み）

| 画面名 | 日本語 | 以前の名前 |
|---|---|---|
| `home` | ホーム | ホーム |
| `gallery` | ギャラリー | ギャラリー |
| `post` | 投稿（写真を選ぶ） | 投稿 |
| `sky_gaze` | 空を仰ぐ | 空を仰ぐ |
| `profile` | プロフィール（自分） | プロフィール |
| `search` | 検索（ギャラリーの虫めがねから全面の画面で開く。以前はタブ） | 検索 |

### タブ（ゲスト）

| 画面名 | 日本語 | 以前の名前 |
|---|---|---|
| `guest_home` | ゲストのホーム | ゲスト: ホーム |
| `guest_sky_gaze` | ゲストの空を仰ぐ | ゲスト: 空を仰ぐ |
| `guest_search` | ゲストの検索 | ゲスト: 検索 |
| `guest_signup_prompt` | ゲストのログイン促進 | ゲスト: ログイン促進 |

### 入口・案内

| 画面名 | 日本語 | 以前の名前 |
|---|---|---|
| `welcome` | ようこそ | — |
| `login` | ログイン | — |
| `sign_up` | 新規登録 | — |
| `onboarding` | はじめての案内（オンボーディング） | — |
| `whats_new` | お知らせ（What's New） | — |

### 撮る・投稿する

| 画面名 | 日本語 | 以前の名前 |
|---|---|---|
| `camera` | 空カメラ | — |
| `edit` | 編集 | 編集 |
| `post_info` | 投稿情報（キャプション・場所・曲） | — |
| `sky_stitch` | 広角合成 | — |
| `drafts` | 下書き | — |

### 投稿を見る

| 画面名 | 日本語 | 以前の名前 |
|---|---|---|
| `post_detail` | 投稿詳細（ホーム・検索・タグ・プロフィールなどから） | — |
| `my_post_detail` | 自分のアルバムの投稿詳細（ギャラリーから） | — |
| `tag_detail` | タグ詳細 | タグ詳細 |
| `reacted_users` | 反応してくれた人 | 反応してくれた人 |

### 集める・振り返る

| 画面名 | 日本語 | 以前の名前 |
|---|---|---|
| `zukan` | 空図鑑 | 空図鑑 |
| `favorites` | 私のお気に入りの空 | 私のお気に入りの空 |
| `user_favorites` | 他人のお気に入りの空 | 他人のお気に入りの空 |
| `sky_calendar` | 空カレンダー（自分） | 空カレンダー |
| `user_sky_calendar` | 他人の空カレンダー | 他人の空カレンダー |

### 人

| 画面名 | 日本語 | 以前の名前 |
|---|---|---|
| `user_profile` | 他人のプロフィール | — |
| `followers` | フォロワー一覧 | フォロワー一覧 |
| `following` | フォロー中一覧 | フォロー中一覧 |
| `profile_edit` | プロフィール編集 | — |

### 設定まわり

| 画面名 | 日本語 | 以前の名前 |
|---|---|---|
| `settings` | 設定 | — |
| `edit_tools_settings` | 編集ツールの並べ替え | — |
| `feedback` | ご意見・不具合の報告 | — |
| `widget_guide` | ウィジェットの案内 | — |

### そらとも

| 画面名 | 日本語 | 以前の名前 |
|---|---|---|
| `soratomo` | そらとも（全体） | — |

そらともの中の画面（グループ一覧・タイムラインなど）は、別の要件（`.kiro/specs/soratomo*`）で決めた日本語の名前の `$screen` を、
今までどおり `SoratomoScreen` が送る（今回は変えていない）。そらともの中で起きたイベントの `$screen_name` は `soratomo` になる。

### モーダル（親画面.シート名）

| 画面名 | 日本語 | 以前の名前 |
|---|---|---|
| `post_detail.share` | 投稿詳細 › 画像の共有 | — |
| `post_detail.share_card` | 投稿詳細 › 空カードの書き出し | — |
| `post_detail.photo_viewer` | 投稿詳細 › 写真の全画面表示 | — |
| `my_post_detail.share` | 自分の投稿詳細 › 画像の共有 | — |
| `edit.sky_motion` | 編集 › 空を動かす | — |
| `edit.living_sky` | 編集 › Living Sky（開発版のみ） | — |
| `edit.personal_default` | 編集 › AIで自動編集の候補 | — |
| `post_info.music_picker` | 投稿情報 › 曲を選ぶ | — |
| `post_info.map` | 投稿情報 › 地図で場所を選ぶ | — |
| `settings.privacy_policy` | 設定 › プライバシーポリシー | — |
| `settings.terms` | 設定 › 利用規約 | — |

## 関連するイベント（投稿詳細の読み込み）

| イベント | プロパティ | いつ |
|---|---|---|
| `post_detail_load_failed` | `target`（`author` / `comments`）、`error_type`（`network` / `timeout` / `not_found` / `unknown`） | 投稿詳細で投稿者・コメントの読み込みに失敗した時。エラー文そのものは送らない |
| `post_detail_reload_tapped` | `target`（`author` / `comments`） | 投稿詳細の「再読み込み」を押した時 |

> 「空を仰ぐ」のコメントのシートも同じコメントの部品（`CommentViewModel`）を使い、再読み込みのボタンも出るが、
> そこでの失敗・再読み込みは上の 2 つのイベントでは**送らない**（投稿詳細の数字に混ぜないため）。
