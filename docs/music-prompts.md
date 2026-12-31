# 写真に曲を付ける機能 — 実装の指示文（PR ごと） ⭐️☀️

> 使い方: 新しいセッションを **main から**始めて、次の 1 行を送る。
>
> ```
> docs/music-prompts.md の「PR 1」を実行して
> ```
>
> それぞれの指示文は、それだけで実装を始められるように書いてある。設計の中身は `docs/design-music.md`（以下「設計書」）、理由と受け入れ条件は `docs/plan-music.md`（以下「計画書」）。
> **指示文と設計書が食い違ったら設計書が正しい。設計書と今のコードが食い違ったら、実装を止めて利用者に聞く。**

## 順番と、どこで実行できるか

| PR | 中身 | 前提 | 実行できる場所 | 並行 |
|---|---|---|---|---|
| 1 | rules・スキーマ文書 | なし | クラウド（CI が rules の試験を回す） | — |
| 2 | 管理用スクリプト・手順書 | PR 1 | クラウド（音声の実変換の確認だけ Mac） | PR 3・4 と並行可 |
| 3 | iOS: 曲の一覧とキャッシュ | PR 1 | **Mac**（Xcode のビルドと試験が要る） | PR 2・4 と並行可 |
| 4 | iOS: 投稿のモデルと再編集 | PR 3 | **Mac** | PR 2 と並行可 |
| 5 | iOS: 投稿画面で曲を選ぶ | PR 4 | **Mac**＋実機 | PR 8 と並行可 |
| 6 | iOS: 詳細画面で聴く | PR 5 | **Mac**＋実機 | PR 8 と並行可 |
| 7 | iOS: 公開の支度 | PR 6・8、本番に 10 曲 | **Mac** | — |
| 8 | Android: 曲を聴く | PR 1・4 | **Mac**（Android SDK と仮想端末） | PR 5・6 と並行可 |

iOS と Android のビルドは CI に無い。PR 3〜8 は、ビルドと試験を手元で通した結果を PR に書く。

## どの PR にも当てはまる決まり

実装するセッションは、始める前にこの節を読むこと。

1. `CLAUDE.md` に従う。回答は日本語。**main に直接コミットしない。** main から下の名前でブランチを作る。コミットは日本語（`機能:` / `修正:` / `改善:` / `ドキュメント:`）。`git add .` は使わず、ファイルを名指しする。
2. 始める前に `docs/design-music.md` の該当する節と、`docs/plan-music.md` §5 の該当する PR を読む。
3. **その PR の範囲の外を直さない。** 気づいた問題は PR の説明に書く。
4. Swift・Kotlin には日本語のコメントを付ける。`compactMap { try? … }` は使わない（`docs/tech-spec.md`）。
5. **本物の曲のファイル・Suno の曲 ID・認証情報をリポジトリに入れない**（公開リポジトリ）。試験の音声は、試験のコードの中で作るサイン波か無音を使う。
6. Suno の名前・ロゴを、画面・文言・コメント・コミットに出さない。
7. `firebase deploy` はしない（利用者が確認してから行う）。新しい依存（Swift Package・Gradle）を足さない。
8. 終わったら PR を作る。説明には、計画書 §5 の受け入れ条件を 1 つずつチェックリストにして、**確かめた方法と結果**を書く。確かめられなかったものは、チェックを付けずに理由を書く。
9. 設計書と今のコードが食い違う・受け入れ条件を満たせない、と分かったら、実装を進めずに利用者に聞く。

---

## PR 1: rules・スキーマ文書

- ブランチ: `機能-曲-1-契約`
- 読むもの: 設計書 §1、計画書 §5「PR 1」
- 触るファイル:
  - `firestore.rules` — `isValidMusicTrackId` を足す・`isValidPost()` に 1 行足す・`musicTracks` のブロックを足す（設計書 §1.3 の写しのとおり）
  - `storage.rules` — `music/{fileName}` のブロックを足す（設計書 §1.4）
  - `functions/musicRules.emulator.test.js`（新規）— 設計書 §1.5 の表の 12 項目
  - `functions/package.json` — `lint` と `test:emulator` の一覧にファイル名を足す
  - `docs/firestore-schema.md` — 設計書 §1.6
- 触らないもの: `isValidImageUrl` の先頭 2 行（Android のスクリプトの目印）、`isCountOnlyUpdate()`、`posts` の `match` ブロックの中身、`functions/index.js`。
- 確かめ方:
  - `cd functions && npm ci --ignore-scripts && npm test && npm run test:emulator`（firebase-tools 15.35.0 と Java 21 が要る。手元で動かせなければ CI の `security-tests` の結果で確かめる）
  - わざと壊した rules の写し（例: `isValidMusicTrackId` を常に true にする・`musicTracks` の write を true にする）で、対応する試験が落ちることを 1 回確かめ、日付つきで試験ファイルの頭に書く
  - `bash android/tools/make-emulator-rules.sh` が今までどおり通る（目印の行を壊していない）
  - Android に投稿を全体上書きする経路が無いことを、`android/` を読んで PR に書く（設計書を書いた時点では、作成・いいねの増減・削除だけだった）
- PR の説明に必ず書くこと: 「rules の deploy はしていない。マージ後に利用者が `firebase deploy --only firestore:rules,storage --project soramoyou-ios` を行う」

## PR 2: 管理用スクリプト・手順書

- ブランチ: `機能-曲-2-登録スクリプト`
- 読むもの: 設計書 §2、計画書 §2「曲を足す流れ」と §5「PR 2」、手本として `scripts/soratomo-ngwords.js` と `scripts/soratomo-admin.js`（流儀を合わせる）
- 触るファイル:
  - `scripts/music-admin.js`（新規）— `add` / `publish` / `unpublish` / `list`
  - `scripts/music-admin.test.js`（新規）、`scripts/music-admin.emulator.test.js`（新規）
  - `functions/package.json` — `lint`・`test`・`test:emulator` の一覧に足す
  - `.gitignore` — 音声の拡張子を足す
  - `docs/music-ops.md`（新規）— 手順書
  - `docs/plan-music.md` — §2・§5 に残っている `scripts/music-*.sh` の書き方を、`node scripts/music-admin.js …` に直す
- 確かめ方:
  - `cd functions && npm test && npm run test:emulator`
  - `--dry-run` が Storage にも Firestore にも控えにも何も書かないこと（試験で固定）
  - 公開中の ID への `add` を断ること・エミュレータの環境変数が立っているときに本番への書き込みを断ること（試験で固定）
  - `ffmpeg` の引数に、メタデータを落とすオプションが無いこと（試験で固定）
- この PR では確かめられないこと（PR に書く）: 本物の音源を使った変換と、本番への登録。利用者が Mac で `docs/music-ops.md` のとおりに 1 曲を足して確かめる。

## PR 3: iOS — 曲の一覧とキャッシュ（画面なし）

- ブランチ: `機能-曲-3-一覧とキャッシュ`
- 読むもの: 設計書 §3.1・§3.2・§3.9、計画書 §5「PR 3」、手本として `Services/PostDocumentDecoder.swift`（壊れた 1 件の扱い）と `Services/StorageService.swift`（`downloadData(path:)`）
- 触るファイル（新規だけ）:
  - `Soramoyou/Soramoyou/Models/MusicTrack.swift`
  - `Soramoyou/Soramoyou/Services/MusicCatalogService.swift`
  - `Soramoyou/SoramoyouTests/MusicTrackTests.swift`
  - `Soramoyou/SoramoyouTests/MusicCatalogServiceTests.swift`
- 既存のファイルは変えない。画面には何も出ない。
- 確かめ方: Xcode でビルドが通る・新しい警告が無い・`SoramoyouTests` が全部通る。試験はエミュレータを使わず、Firestore の読み口と `StorageServiceProtocol` を差し替える。

## PR 4: iOS — 投稿のモデルと再編集（画面なし）

- ブランチ: `機能-曲-4-投稿モデル`
- 読むもの: 設計書 §3.3・§3.4・§3.9、計画書 §3 と §5「PR 4」、手本として `SoramoyouTests/Feature1FoundationTests.swift`（`mood` の往復の試験）
- 触るファイル:
  - `Models/Post.swift` — プロパティ・init・`toFirestoreData()`・`init(from:)` の 4 か所
  - `Models/PostEditingContext.swift` — `musicTrackId` を写す
  - `ViewModels/PostViewModel.swift` — `preservedMusicTrackId`・`seedForEditing`・`createPost` の `Post(...)`・`reset()`。**この PR では、選ぶ側（`selectedMusicTrack`・`didTouchMusic`）は足さず、`musicTrackId: preservedMusicTrackId` を渡すだけ**にする
  - `SoramoyouTests/PostMusicFieldTests.swift`（新規）と、`PostViewModel` の再編集の試験（既存の試験ファイルの流儀に合わせる）
- 一番大事な受け入れ条件: **曲つきの投稿を再編集して保存しても `musicTrackId` が残る**（`updatePost` が全体の上書きなので、写し忘れると黙って消える）。試験で固定する。
- 確かめ方: Xcode でビルドと `SoramoyouTests` が通る。`Post(...)` を呼ぶ既存の箇所（`PostViewModel.swift`・プレビュー 2 か所）が壊れていない。この PR だけ出荷しても見た目が変わらない。

## PR 5: iOS — 投稿画面で曲を選ぶ

- ブランチ: `機能-曲-5-曲を選ぶ`
- 読むもの: 設計書 §3.4〜§3.7・§3.9・§6、計画書 §5「PR 5」、手本として `Views/Components/MoodSelectorView.swift` と `Views/PostInfoView.swift` の `moodSection`
- 触るファイル:
  - `Services/MusicPlayer.swift`（新規）— 再生の部品（試聴と、PR 6 の詳細画面の両方で使う）
  - `Views/Components/MusicPickerSheet.swift`（新規）
  - `Views/PostInfoView.swift` — `musicSection`
  - `ViewModels/PostViewModel.swift` — `selectedMusicTrack`・`didTouchMusic`・`resolvedMusicTrackId`・`post_completed` の項目
  - `SoramoyouTests/MusicPlayerTests.swift`（新規）、`SoramoyouTests/PostViewModelMusicTests.swift`（新規）
- 文言は設計書の図のとおり: 「曲」「曲をつける」「変更」「曲をえらぶ」「曲なし」「キャンセル」「完了」「新着」「曲は AI で作ったオリジナルです」「曲を読み込めませんでした」。
- 確かめ方:
  - Xcode でビルドと `SoramoyouTests` が通る
  - **実機・実データで 1 回通す**（Firebase のエミュレータか、開発ビルドで下書きの曲を使う）: 曲を選んで投稿 → Firestore のドキュメントに `musicTrackId` が入っている／再編集で触らずに保存 → 残っている／「曲なし」にして保存 → キーが消えている
  - シートを閉じて `node scripts/music-admin.js publish <id>` → シートを開き直すと、その曲が出る（アプリを入れ直さない）
  - 試聴: 別の曲を押す・シートを閉じる、で止まる。止まった後、他のアプリの音楽が再開できる
  - PostHog に `music_picker_opened`・`music_track_previewed`・`post_completed`（`has_music` ほか）が届いている
  - 曲を付けない投稿（単写真・配置写真・パノラマ）が今までどおりできる。曲が 0 件のとき「曲」の節が出ない
- 実機での確認ができないときは、PR を作って、確かめられなかった項目を利用者に渡す。

## PR 6: iOS — 詳細画面で聴く

- ブランチ: `機能-曲-6-詳細で聴く`
- 読むもの: 設計書 §3.7・§3.8・§6、計画書 §5「PR 6」
- 触るファイル:
  - `Views/Components/PostMusicButton.swift`（新規）
  - `Views/HomeView.swift` — `PostDetailView` の `postInfoSection`（いいねの行の上）と、`PostCard` の印
  - `Views/GalleryDetailView.swift` — `statsSection` の上
  - 試験（ボタンの状態を決める部分を ViewModel か純粋な関数に出して試験する）
- 始める前に、投稿の詳細を開く入口を洗い出して PR に書く（設計書を書いた時点: ホーム・プロフィール・検索・タグ・お気に入り・空のカレンダー → `PostDetailView`／ギャラリー → `GalleryDetailView`）。
- 確かめ方:
  - Xcode でビルドと `SoramoyouTests` が通る
  - **実機・実データで 1 回通す**: 自分の曲つき投稿と、別のアカウントの曲つき投稿を、それぞれ開いて聴く。未ログイン（ゲスト）でも公開の投稿の曲が聴ける
  - 自動では鳴らない／押すと鳴る／もう一度押すと止まる／30 秒で止まる／消音スイッチが入っていても鳴る／画面を離れる・アプリを閉じる・電話、で止まる
  - 取り下げた曲（`unpublish`）の投稿でボタンが出ない・エラーが出ない
  - 機内モードで、文言が出て、写真は見られる
  - `music_played` が、再生を始めるたびに 1 回だけ届く
  - いいね・コメント・共有カード・画像の保存が今までどおり動く

## PR 7: iOS — 公開の支度

- ブランチ: `改善-曲-7-公開の支度`
- 前提: PR 6 と PR 8 がマージ済み・rules が deploy 済み・本番に曲が 10 曲公開されている・Android の聴ける版が公開済み（設計書 §5）。**どれかが欠けていたら、始めずに利用者に伝える。**（2026-12-17: 順番を「10 曲そろう → 曲を公開 → すぐ版を提出」に変えたので、この PR は曲の公開より前に作ってマージする。曲の公開の後にするのは審査への提出だけ。設計書 §5）
- 読むもの: 計画書 §5「PR 7」、`docs/pre-release-checklist.md`、`docs/appstore-release-automation.md`、`Services/WhatsNewContent.swift`
- 触るファイル:
  - `Services/WhatsNewContent.swift` — `currentID` を新しい ID に変え（過去の ID と重ならないこと。`WhatsNewGateTests` が見ている）、ページを差し替える
  - `Soramoyou.xcodeproj/project.pbxproj` — `MARKETING_VERSION` と `CURRENT_PROJECT_VERSION`（**番号は利用者に確かめる**。過去の提出より大きいこと）
  - `docs/roadmap.md` — 曲の機能を書く
  - `docs/plan-music.md` — 公開した日と、第 2 段の判定日（公開から 4 週間後）を書く
- 利用者に確かめること: 版数・What's New の文言・新しく始めた人への案内（オンボーディング）を足すか。
- PostHog のダッシュボード「曲」（計画書 §3.5 のグラフ 5 つ）は、本番にイベントが届いてから作る。
- 審査への提出はしない（`scripts/appstore-release.sh` を利用者が使う）。

## PR 8: Android — 曲を聴く

- ブランチ: `機能-曲-8-Androidで聴く`
- 前提: PR 1 と PR 4 がマージ済み（iOS が書く形が決まっている）。
- 読むもの: 設計書 §4・§6、計画書 §3「Android への影響」と §5「PR 8」
- 触るファイル: 設計書 §4.2 の表のとおり。版数（`versionCode = 4`・`versionName = "1.0.3"`）もこの PR で上げる。**番号は利用者に確かめる。**（初めは 3 / 1.0.2 と書いていたが、3 / 1.0.2 は 2026-12-01 に曲なしの版として製品版で使われた。2026-12-11 に利用者が 4 / 1.0.3 に決めた）
- 守ること:
  - Media3 などの依存を足さない（`android.media.MediaPlayer` を使う）
  - `FirebaseStorage` のインスタンスは `di/AppContainer.kt` からだけ取る
  - `ShapeContracts.POST_CREATE` を変えない（Android は `musicTrackId` を書かない）
  - `EventName` に足すのは `music_played` と `music_play_failed` だけ。名前と項目は iOS と同じ（設計書 §6）
- 確かめ方:
  - 単体の試験（`./gradlew :app:testProdDebugUnitTest`。タスク名が違えば `./gradlew tasks` で確かめる）と、`:contract` の試験が通る
  - 端末の試験（`android/tools/start-firebase-emulators.sh` でエミュレータを立てて `./gradlew :app:connectedEmulatorDebugAndroidTest`）
  - **実機・本番のデータで 1 回通す**: iOS が書いた曲つきの投稿を開いて聴く。曲なし・取り下げ済みの投稿は今までどおり
  - `python3 android/tools/firestore_shape_diff.py` で、Android が作った投稿に `musicTrackId` が無いことを見る
  - Android からの投稿の作成・いいね・削除が今までどおり動く
- Google Play への提出はしない（利用者が行う）。
