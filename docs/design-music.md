# 写真に曲を付ける機能 — 設計書（コードの水準） ⭐️☁️

> 作成: 2026-12-06（main `feda977`・iOS 1.18.6・Android 1.0.1 の時点のコードを読んで書いた）。
> 何を・なぜ作るかは `docs/plan-music.md`。**この文書は「どう作るか」を、型・ファイル・文言まで決めたもの。**
> 実装の指示文は `docs/music-prompts.md`（PR ごと）。指示文とこの文書が食い違ったら、この文書が正しい。
> 行番号は作成時点のもの。ずれていたら、名前で探す。

## 0. 全体の形

```
[Suno] --ダウンロード--> [利用者の Mac] --node scripts/music-admin.js--> Storage  music/{trackId}.m4a
                                                                  └────> Firestore musicTracks/{trackId}

[iOS 投稿画面]  musicTracks を読む → 曲を選ぶ → posts/{postId}.musicTrackId に ID だけ書く
[iOS / Android 詳細画面]  posts.musicTrackId → musicTracks/{id} → music/{id}.m4a を端末に保存 → 再生
```

決まりごと（全 PR 共通）:

- 曲の ID は `sora-001` の形。**正規表現 `[a-z0-9-]{1,64}`**。rules・iOS・Android・スクリプトの 4 か所で同じ式を使う。
- 音声は **Storage の SDK でバイト列として読む**（iOS `downloadData(path:)`・Android `getBytes`）。**ダウンロード URL は使わない**（管理者が上げたファイルにはトークンが無く、URL の経路は rules を通らないため）。
- 取り下げた曲・一覧に無い ID・形の違う ID は、**曲なしの投稿として普通に表示する**。エラーを出さない。
- イベント名と項目名は iOS と Android で同じ（§6）。
- Suno の名前・ロゴは画面にも文言にも出さない。人の作曲者名を付けない。曲だけを並べて続けて聴かせる画面を作らない（`plan-music.md` §4）。

---

## 1. データ

### 1.1 `musicTracks/{trackId}`（新しいコレクション）

| 項目 | 型 | 必須 | 中身 |
|---|---|---|---|
| `trackId` | string | ○ | ドキュメント ID と同じ |
| `title` | string | ○ | 曲名（1〜40 字） |
| `mood` | string | ○ | `calm` / `uplifted` / `wistful` / `dignified` / `dreamy`（`Models/Mood.swift` の rawValue） |
| `durationSec` | number | ○ | 切り出しの長さ（秒・小数可・30 以下） |
| `storagePath` | string | ○ | `music/{trackId}.m4a` |
| `bytes` | number | ○ | ファイルの大きさ（整数） |
| `order` | number | ○ | 手で並びを固定したいときの数。既定 0 |
| `isActive` | boolean | ○ | true＝公開中。登録した直後は false |
| `addedAt` | timestamp | ○ | 登録した時刻 |

読み手は、必須の項目が 1 つでも欠けるか型が違う曲を**飛ばしてログに残す**（落とさない）。知らない気分の値は飛ばさず、気分なしの曲として扱う。

### 1.2 `posts.musicTrackId`（項目の追加）

- 型は string。**曲なしのときはキーごと無い**（`""` も null も書かない。既存の `mood`・`frameId` と同じ流儀）。
- 読むときは、文字列でない・空・正規表現に合わない値を nil にする。

### 1.3 `firestore.rules`

助けの関数（`isValidReplyEmail`（L74-80）と同じ書き方。`isValidHashtags` の下に置く）:

```
    // 投稿に付ける曲の ID（musicTracks のドキュメント ID）。無いときはキーごと無い ⭐️
    function isValidMusicTrackId(value) {
      return value == null
             || (value is string && value.matches('[a-z0-9-]{1,64}'));
    }
```

`isValidPost()`（L162-170）に 1 行足す:

```
             && isValidHashtags(data.get('hashtags', null))
             && isValidMusicTrackId(data.get('musicTrackId', null))
```

新しいブロック（`dailyPickConfig` の下・`follows` の上）:

```
    // ============================================
    // Music tracks（投稿に付ける曲の一覧） ⭐️
    // 読むのは誰でも（公開の投稿は未ログインでも見られるため）。書くのは管理用スクリプト（Admin SDK）だけ。
    // ============================================
    match /musicTracks/{trackId} {
      allow read: if true;
      allow write: if false;
    }
```

触らないもの:

- `isCountOnlyUpdate()`。`affectedKeys().hasOnly(['likesCount','commentsCount'])` があるので、他人は `musicTrackId` を足せない・変えられない・消せない。試験で固定するだけ。
- **`isValidImageUrl` の先頭 2 行**（`    function isValidImageUrl(value) {` と `      return value == null`）。`android/tools/make-emulator-rules.sh` がこの 2 行を目印にしている。

### 1.4 `storage.rules`

`livingSky` の上に足す:

```
    // 投稿に付ける曲（30 秒の切り出し）。読むのは誰でも。書くのは管理用スクリプト（Admin SDK）だけ ⭐️
    match /music/{fileName} {
      allow read: if true;
      allow write: if false;
    }
```

### 1.5 rules の試験

- 新しいファイル `functions/musicRules.emulator.test.js`。`functions/dailyPickRules.emulator.test.js` と `functions/postsFollowersStorage.emulator.test.js` の流儀に合わせる
  （`node:test`・エミュレータの REST を `fetch`・`alg:"none"` の JWT・管理者は `Bearer owner`・拒否の試験には必ず通る対照を付ける・1 試験 1 assert・実行ごとに新しい ID）。
- **`functions/package.json` の `test:emulator` の一覧にファイル名を足す**（一覧は明示なので、足さないと CI で走らない）。`lint` の一覧にも足す。
- 固定する場合:

| # | 場合 | 期待 |
|---|---|---|
| 1 | 未ログインで `musicTracks/{id}` を get | 200 |
| 2 | 未ログインで `musicTracks` を list | 200 |
| 3 | ログインして `musicTracks/{id}` を作成・更新・削除 | 403（3 つ） |
| 4 | `musicTrackId: "sora-001"` つきで投稿を作成 | 200 |
| 5 | `musicTrackId` 無しで投稿を作成（対照） | 200 |
| 6 | `musicTrackId` が数値／65 字／`"Sora_001"`／`""` で投稿を作成 | 403（4 つ） |
| 7 | 持ち主が `musicTrackId` を足す・変える・消す | 200（3 つ） |
| 8 | 持ち主が形の違う `musicTrackId` に更新 | 403 |
| 9 | 他人が `musicTrackId` だけを足す・変える・消す | 403（3 つ） |
| 10 | 他人が曲つきの投稿の `likesCount` を +1（対照） | 200 |
| 11 | 未ログインで Storage `music/x.m4a` を読む（管理者が先に置く） | 200 |
| 12 | ログインして Storage `music/x.m4a` に書く・消す | 403（2 つ） |

- 流儀どおり、**わざと壊した rules の写しで試験が落ちること**を 1 回確かめ、日付つきでファイルの頭に書く。

### 1.6 `docs/firestore-schema.md`

- `posts` の JSON に `"musicTrackId": "string",  // 投稿に付けた曲の ID（musicTracks のドキュメント ID）。未設定なら無し` を `frameFontStyle` の下に足す。
- 「posts — 書き込み契約」に 1 行: 古い iOS 版で再編集すると `musicTrackId` が落ちる（`updatePost` が全体の上書きのため・既知の制限）。
- `dailyPicks` の節の上に `## musicTracks ⭐️（2026-12）` を足す（§1.1 の表と「ルール:」の 1 行）。

---

## 2. 管理用スクリプト `scripts/music-admin.js`

既存の `scripts/soratomo-ngwords.js`・`soratomo-admin.js` と同じ流儀の **Node の CLI**（bash ではない）。

- `functionsRequire = createRequire(path.join(REPOSITORY_ROOT, "functions", "package.json"))` で `firebase-admin` を借りる。
- `EXPECTED_PROJECT_ID = "soramoyou-ios"`・`EXPECTED_BUCKET = "soramoyou-ios.firebasestorage.app"` を定数で持つ。認証は ADC（`gcloud auth application-default login`）。
- `*_EMULATOR_HOST` が 1 つでも立っていたら本番への書き込みを断る（`findEmulatorEnv`）。`--dry-run` は何も書かない。書いた後は読み戻して比べる。失敗はエラーコードだけ出す。`main` は `require.main === module` のときだけ走る。
- 音声の加工は `ffmpeg` を `child_process.execFile` で呼ぶ（Mac に `brew install ffmpeg`。無ければ入れ方を出して終わる）。

### コマンド

```bash
# 足す（下書きで登録）
node scripts/music-admin.js add <元の音源> --title "あさやけ" --mood calm --start 20 \
     [--id sora-011] [--suno-id <Suno の曲 ID>] [--downloaded-at 2026-12-06] [--order 0] [--dry-run]

node scripts/music-admin.js publish sora-011      # 公開（isActive=true）
node scripts/music-admin.js unpublish sora-011    # 取り下げ（isActive=false）
node scripts/music-admin.js list                  # ID・曲名・気分・状態・登録日の一覧
```

### `add` がやること（順番どおり）

1. 引数を確かめる（気分は 5 つのどれか・`--start` は 0 以上・曲名は 1〜40 字・ID は正規表現に合う）。
2. `--id` が無ければ、今の一覧を読んで次の空き番号を振る（`sora-` ＋ 3 桁）。`--id` があって既にあれば**上書き**（やり直し用）。ただし公開中（`isActive=true`）の ID は上書きを断る。
3. `ffmpeg` で加工して一時ファイルに書く:
   `-ss <start> -t 30 -af "afade=t=in:d=0.5,afade=t=out:st=28.5:d=1.5,loudnorm=I=-16:TP=-1.5:LRA=11" -c:a aac -b:a 128k -ac 2 -movflags +faststart`
   **`-map_metadata -1` の類は付けない**（`plan-music.md` §4 ★3）。
4. 出来たファイルを確かめる: 600,000 バイト以下・`ffprobe` で 30.1 秒以下。外れたら登録しない。
5. Storage `music/{trackId}.m4a` に上げる（`contentType: "audio/mp4"`・`cacheControl: "public, max-age=31536000"`）。
6. `musicTracks/{trackId}` に書く（`isActive: false`・`addedAt` は新規のときだけ入れる）。
7. 読み戻して比べる。
8. 手元の控え（`$SORAMOYOU_MUSIC_LEDGER`。無ければ `~/soramoyou-music/ledger.csv`。**リポジトリの外**）に 1 行足す:
   `trackId,title,mood,元ファイル名,sunoId,downloadedAt,登録した日時`。

### 試験

- `scripts/music-admin.test.js`（`firebase-admin` を読まない純粋な部分だけ）: 引数の検証・次の ID の決め方（空き・飛び番・999 超え）・ffmpeg の引数の組み立て・控えの 1 行の形・公開中の上書きを断ること。
- `scripts/music-admin.emulator.test.js`: エミュレータに対して add（加工は差し替え）→ list → publish → unpublish。
- `functions/package.json` の `lint`・`test`・`test:emulator` の一覧に足す。
- `.gitignore` に `*.m4a` `*.wav` `*.mp3` `*.aac` `*.flac` を足す。

### 手順書 `docs/music-ops.md`

足す・試聴する・公開する・取り下げる・差し替える（新しい ID で足して古い方を取り下げる）を、コマンドの写しつきで書く。最初の 1 回だけ要る準備（ffmpeg・gcloud の ADC）も書く。

---

## 3. iOS

新しいファイルは置くだけで Xcode に入る（`PBXFileSystemSynchronizedRootGroup`）。文言は Swift に日本語で直接書く（このアプリの流儀）。

### 3.1 `Models/MusicTrack.swift`（新規）

```swift
/// 投稿に付けられる曲 1 つ（Firestore `musicTracks/{trackId}`）
struct MusicTrack: Identifiable, Equatable {
    let id: String            // trackId
    let title: String
    let mood: Mood?           // 知らない値は nil（曲は捨てない）
    let durationSec: Double
    let storagePath: String
    let bytes: Int
    let order: Int
    let isActive: Bool
    let addedAt: Date

    /// 曲の ID として正しい形か（rules・Android・スクリプトと同じ式）
    static func isValidID(_ value: String) -> Bool   // [a-z0-9-]{1,64}

    /// 登録から 14 日以内か
    func isNew(now: Date = Date()) -> Bool

    /// Firestore のデータから作る。必須の項目が欠ける・型が違うときは throw
    init(id: String, data: [String: Any]) throws
}

enum MusicTrackError: Error { case missingField(String), invalidID }
```

### 3.2 `Services/MusicCatalogService.swift`（新規）

```swift
protocol MusicCatalogServiceProtocol {
    /// 選べる曲。並びは 気分が合う曲 → order の大きい順 → 新しい順。
    /// 本番ビルドは isActive=true だけ。DEBUG ビルドは下書きも含める。
    func selectableTracks(matching mood: Mood?) async throws -> [MusicTrack]
    /// ID から 1 曲。取り下げ済み・無い・形の違う ID は nil（throw しない）。通信の失敗は throw。
    func track(id: String) async throws -> MusicTrack?
    /// 音声を端末に用意して、そのファイルの URL を返す（2 回目からは通信しない）
    func localAudioURL(for track: MusicTrack) async throws -> URL
}
```

- 一覧は `musicTracks` を 1 回の `getDocuments()` で全件読み、絞り込みと並べ替えは端末でする（複合インデックスを作らない）。**`selectableTracks` は呼ぶたびに取り直す**（公開した曲がすぐ出るように）。`track(id:)` は直前の一覧があればそれを使い、無ければ 1 件だけ読む。
- 壊れた 1 件は `LoggingService.shared.logEvent("music_track_decode_failed", parameters: ["path": …, "error": …])` を送って飛ばす（`PostDocumentDecoder` と同じ考え方。`compactMap { try? }` は使わない）。
- 音声は `StorageServiceProtocol.downloadData(path:)`（上限 5MiB・rules を通る）で読み、`Caches/music/{trackId}.m4a` に書く。**大きさが `bytes` と違えば捨てて `MusicCatalogError.sizeMismatch`**。既にあって大きさが合えばそのまま返す。
- 依存は init で受ける（Firestore の読み口と `StorageServiceProtocol`）。試験は差し替えで行い、エミュレータは使わない。
- 「下書きも含めるか」は init の引数 `includesDrafts: Bool` にし、既定値を `#if DEBUG true #else false #endif` にする（試験で両方を確かめられる）。

### 3.3 `Models/Post.swift`（変更）

`frameFontStyle` と同じ流儀で 4 か所:

```swift
let musicTrackId: String?                                   // プロパティ（frameFontStyle の下）
musicTrackId: String? = nil,                                // init の引数（frameFontStyle の下）
if let musicTrackId = musicTrackId { data["musicTrackId"] = musicTrackId }   // toFirestoreData()
// 読む側: 文字列で、空でなく、形が正しいときだけ。それ以外は nil
if let raw = documentData["musicTrackId"] as? String, MusicTrack.isValidID(raw) {
    self.musicTrackId = raw
} else {
    self.musicTrackId = nil
}
```

### 3.4 再編集で曲を残す（落としやすいので独立して書く）

`FirestoreService.updatePost` は `setData` の全体上書き。**`PostEditingContext` と `seedForEditing` に入っていない項目は、再編集で黙って消える。** 触るのは 4 か所:

| ファイル | 変更 |
|---|---|
| `Models/PostEditingContext.swift` | `let musicTrackId: String?` を足し、`init(post:)` で `post.musicTrackId` を写す |
| `ViewModels/PostViewModel.swift` | `@Published var selectedMusicTrack: MusicTrack?` と `private(set) var preservedMusicTrackId: String?` を足す |
| 同 `seedForEditing(_:)`（L173-184） | `preservedMusicTrackId = context.musicTrackId` |
| 同 `createPost(...)`（`Post(...)` は L1026-1061） | `musicTrackId: resolvedMusicTrackId` を渡す |

```swift
/// 投稿に書く曲の ID。
/// - 利用者が曲を選んだ → その曲
/// - 利用者が「曲なし」を選んだ → nil
/// - 再編集で、曲に触っていない → 元の投稿の ID をそのまま（取り下げ済みの曲でも消さない）
private var resolvedMusicTrackId: String? {
    didTouchMusic ? selectedMusicTrack?.id : preservedMusicTrackId
}
```

- `didTouchMusic`（`private var`・既定 false）は、曲を選ぶシートで選ぶ・外すをしたときに true にする。
- `reset()`（L1191-1219）で 3 つとも消す。
- 下書き（`Draft`）には持たせない（`Draft` は気分も持っていない。再開すると未選択に戻る＝既知の制限）。

### 3.5 投稿画面 `Views/PostInfoView.swift`

- 並び（L117-146）で、**気分／配置写真の節の下・ハッシュタグの上**に `musicSection` を足す。単写真・配置写真・パノラマのどれでも出す。
- 一覧の取得は画面を開いたときに 1 回。**選べる曲が 0 件・取得に失敗 → 節ごと出さない**（投稿は今までどおりできる）。
- 節の見た目（他の節と同じカード。枠の線だけ少し濃く・太くして目立たせる）。見出しは「空を奏でる」:

```
┌──────────────────────────────────────┐
│ 空を奏でる                            │
│ ♪ 曲をつける                        › │   ← 未選択
└──────────────────────────────────────┘
┌──────────────────────────────────────┐
│ 空を奏でる                            │
│ ♪ あさやけ                    変更 › │   ← 選択中
└──────────────────────────────────────┘
```

- 再編集で、元の曲が取り下げ済みのときは「♪ 曲をつける」と出す（触らなければ元の ID は残る・§3.4）。

### 3.6 曲を選ぶシート `Views/Components/MusicPickerSheet.swift`（新規）

```
┌──────────────────────────────────────┐
│ キャンセル      曲をえらぶ       完了 │
├──────────────────────────────────────┤
│ ○  曲なし                             │
│ ──────────────────────────────────── │
│ ▶  あさやけ            [穏やか][新着] ✓│
│ ▶  ひこうき雲          [高揚]          │
│ ❚❚ ゆうなぎ            [切ない]        │  ← 試聴中
│ …                                     │
├──────────────────────────────────────┤
│ 曲は AI で作ったオリジナルです        │
└──────────────────────────────────────┘
```

- `.sheet` で出す。`presentationDetents([.medium, .large])`。
- 行を押す＝選ぶ（✓ が移る）。左の ▶ を押す＝試聴（その曲だけ。別の曲の ▶ を押すと前の曲は止まる）。**自動で次の曲に進まない。**
- 「完了」で確定して閉じる。「キャンセル」と下へのスワイプは選択を元に戻して閉じる。どちらでも試聴は止まる。
- 気分の札は `Mood.displayName`。「新着」は `isNew()`。
- 試聴の取得に失敗したら、その行の下に「曲を読み込めませんでした」と 3 秒出す。
- 行には VoiceOver のラベルを付ける（「あさやけ、穏やか、新着、選択中」「あさやけを試聴」）。

### 3.7 再生の部品 `Services/MusicPlayer.swift`（新規）

アプリに `AVAudioSession` を触るコードは今は無い。**触るのはこのファイルだけ**にする。

```swift
@MainActor
final class MusicPlayer: ObservableObject {
    static let shared = MusicPlayer()

    enum State: Equatable {
        case idle
        case loading(trackId: String)
        case playing(trackId: String)
        case failed(trackId: String)
    }
    @Published private(set) var state: State = .idle

    /// 同じ曲が鳴っていれば止める。別の曲・止まっていれば、その曲を頭から鳴らす。
    func toggle(_ track: MusicTrack, catalog: MusicCatalogServiceProtocol) async
    func stop()
}
```

- 中身は `AVAudioPlayer`（端末のファイルを鳴らすだけ）。1 回流して止まる（繰り返さない）。
- 鳴らす直前に `AVAudioSession.sharedInstance().setCategory(.playback)` と `setActive(true)`。**消音スイッチが入っていても、押せば鳴る。**
- 止まったとき（自分で止めた・最後まで流れた・割り込み）は `setActive(false, options: .notifyOthersOnDeactivation)`。**他のアプリの音楽が再開できる。**
- `AVAudioSession.interruptionNotification`（電話など）と `UIApplication.didEnterBackgroundNotification` で止める。バックグラウンド再生はしない（Info.plist は触らない）。
- 画面の側は `.onDisappear` で `stop()` を呼ぶ。
- 試験のために、音を鳴らす部分と音声セッションを小さな protocol に切り出す（`AudioPlaying`・`AudioSessionControlling`）。

### 3.8 詳細画面の再生ボタン `Views/Components/PostMusicButton.swift`（新規）

```
♪ あさやけ   ▶        ← 止まっている
♪ あさやけ   ◌        ← 読み込み中（くるくる）
♪ あさやけ   ❚❚       ← 再生中
```

- `Capsule` のボタン 1 つ。`post.musicTrackId` が nil なら何も出さない。ID があっても `track(id:)` が nil（取り下げ済みなど）なら何も出さない。
- 置く場所（**いいねの行のすぐ上**）:
  - `PostDetailView`（`Views/HomeView.swift` L1100〜）: `postInfoSection` の中、`HStack(spacing: 24)`（L1491）の上。
  - `GalleryDetailView`（`Views/GalleryDetailView.swift`）: `statsSection`（L771）の上。
- 失敗（圏外など）は、ボタンの下に「曲を読み込めませんでした。通信環境を確認してください」と 3 秒出す。写真は今までどおり見られる。
- VoiceOver: 「曲 あさやけ を再生」「曲 あさやけ を停止」。
- 一覧の印: `PostCard`（`Views/HomeView.swift` L610-630）の複数枚の印の隣に、`musicTrackId` があるとき `music.note` の印を出す。**初版はここだけ**（ギャラリーとプロフィールのグリッドには出さない）。印は ID があるだけで出す（一覧で曲の有無を問い合わせない）。

### 3.9 iOS の試験

| ファイル | 固定すること |
|---|---|
| `MusicTrackTests.swift` | 正しいデータから作れる／必須が欠けると throw／知らない気分は nil で残る／`isValidID` の境界（空・65 字・大文字・`_`）／`isNew` の 14 日の境界 |
| `MusicCatalogServiceTests.swift` | 並び（気分が合う → order → 新しい順）／本番は下書きを出さない・DEBUG は出す／壊れた 1 件を飛ばして残りを返し、イベントを送る／`track(id:)` は取り下げ済みに nil／キャッシュがあれば通信しない／大きさが違えば捨てて throw |
| `PostMusicFieldTests.swift` | nil のときキーが無い／往復で残る／数値・空・形の違う値は nil／`PostEditingContext` が写す |
| `PostViewModelMusicTests.swift` | 新規で選ぶと ID が入る／再編集で触らないと元の ID が残る（**取り下げ済みでも**）／再編集で「曲なし」にすると消える／差し替えると新しい ID／`reset()` で消える／`post_completed` の項目（§6） |
| `MusicPlayerTests.swift` | toggle で loading → playing／同じ曲の toggle で idle／別の曲に切り替え／最後まで流れると idle／割り込みで idle／止まるたびに音声セッションを手放す／取得の失敗で failed |

---

## 4. Android（聴くだけ）

曲を付ける画面は作らない。投稿の作成も今までどおり（`musicTrackId` を書かない）。

### 4.1 依存を足さない

再生は **`android.media.MediaPlayer`**（OS に入っている）。端末に保存した 30 秒のファイルを鳴らすだけなので足りる。Media3 は入れない（このリポジトリは依存の追加に利用者の承認が要る）。

### 4.2 変更するファイル

| ファイル | 変更 |
|---|---|
| `data/model/PostView.kt` | `val musicTrackId: String?` を足す |
| `data/remote/read/PostDocumentReader.kt`（`PostView(...)` は L80-94） | `musicTrackId = (data["musicTrackId"] as? String)?.takeIf { MusicTrackId.isValid(it) }` |
| `data/model/MusicTrackView.kt`（新規） | `data class MusicTrackView(trackId, title, storagePath, bytes: Long, isActive: Boolean)` と `object MusicTrackId { fun isValid(raw: String): Boolean }`（`[a-z0-9-]{1,64}`） |
| `data/remote/read/StorageReadClient.kt`（新規） | `internal interface StorageReadClient { suspend fun getBytes(path: String, maxBytes: Long): ByteArray }` と Firebase の実装。**`FirebaseStorage` のインスタンスは `di/AppContainer.kt` からだけ取る**（`FirebaseInstanceCreationSiteTest` が見ている） |
| `data/repository/MusicTrackRepository.kt`（新規） | 下の interface |
| `platform/MusicPlayer.kt`（新規） | `MediaPlayer` を包む。`play(file, onStopped)`・`stop()`。`onStopped` は、最後まで流れた・音声フォーカスを失った・別の曲に替えた・`stop()` で止めた、のどれでも呼ぶ。音声フォーカスを取って、止まったら手放す |
| `platform/AnalyticsFacade.kt` | `EventName.MUSIC_PLAYED`（`"music_played"`）を足し、`entries` にも足す |
| `feature/detail/PostDetailViewModel.kt` | 曲の状態と `onToggleMusic()` を足す。`onCleared()` で止める |
| `feature/detail/PostDetailScreen.kt` | `PostDetail` の中、`LikeButton`（L269-274）の上に `MusicButton` を足す。引数に `music: MusicUiState` と `onToggleMusic` を足す |
| `feature/root/SoramoyouApp.kt`（L428-477） | ViewModel に `container.musicTrackRepository` と `container.musicPlayer` を渡す |
| `di/AppContainer.kt` | `storageReadClient`・`musicTrackRepository`・`musicPlayer` を足す（完全修飾名で書く流儀） |
| `android/contract/.../PostContractsTest.kt`（L199-212） | 「Android が書いてはいけないキー」の一覧に `musicTrackId` を足す |
| `app/build.gradle.kts`（L63-64） | `versionCode = 4`・`versionName = "1.0.3"`（公開の PR で。3 / 1.0.2 は 2026-12-01 に曲なしの版で使用済み） |

```kotlin
interface MusicTrackRepository {
    /** 公開中の曲だけを返す。取り下げ済み・無い・壊れている → Ok(null)。通信の失敗 → Err。 */
    suspend fun track(trackId: String): AppResult<MusicTrackView?>
    /** 音声を端末（cacheDir/music/{trackId}.m4a）に用意して返す。大きさが bytes と違えば捨てて Err。 */
    suspend fun localAudioFile(track: MusicTrackView): AppResult<java.io.File>
}

sealed interface MusicUiState {
    data object None : MusicUiState                       // 曲なし・取り下げ済み → ボタンを出さない
    data class Ready(val title: String) : MusicUiState
    data class Loading(val title: String) : MusicUiState
    data class Playing(val title: String) : MusicUiState
    data class Failed(val title: String) : MusicUiState   // 文言を出して、押せば再試行
}
```

- `musicTracks/{id}` は既存の `FirestoreReader.get(ref, source)` で読む（`DocRef` に `musicTrack(trackId)` を足す）。
- 振る舞いは iOS と同じ: 押したときだけ鳴る・30 秒で止まる・画面を離れる／アプリが裏に回る／電話、で止まる・圏外でも写真は見られる。
- 文言は iOS と同じ（「曲を読み込めませんでした。通信環境を確認してください」）。Android の文言の置き場の流儀（`UiTextSources` の試験がある）に合わせる。
- `ShapeContracts.POST_CREATE` は**触らない**（Android は `musicTrackId` を書かない。許可リストに無いので、書けば契約違反で落ちる＝それでよい）。

### 4.3 Android の試験

- 単体（`app/src/test`・JUnit 4・手書きの fake）: `PostDocumentReader` が正しい ID を読み、数値・空・形の違う値を null にする／`MusicTrackRepository` が取り下げ済みに null・大きさ違いに Err・2 回目は通信しない／`PostDetailViewModel` の状態の移り（Ready → Loading → Playing → Ready、失敗、画面を離れると止まる）／`music_played` が押すたびに 1 回・項目が §6 どおり／`EventName.entries` に入っている。
- 端末（`androidTestEmulator`）: エミュレータに曲つきの投稿・曲・音声を置き、詳細を開いてボタンが出る・押して状態が Playing になる。

---

## 5. 公開の順番

1. **PR 1 をマージ → rules を deploy**（`firebase deploy --only firestore:rules,storage --project soramoyou-ios`。利用者の確認つき）。
2. **PR 2 をマージ → 利用者が 10 曲を登録**（下書き）→ 開発ビルドで試聴 → 公開。
3. **Android（聴ける版 1.0.3）を先に公開**。（製品版の 1.0.2 は曲を聴けない版。1.0.2 が公開中でも、この段は済んでいない）
4. **iOS（付けられる版）を公開**。What's New を更新する。

2 の公開と 4 の順番は入れ替えない（2026-12-17 利用者の決定）。**10 曲そろう → 曲を公開 → すぐ 1.19.0 を審査に出す**。版は承認されると自動で公開され、What's New は 1 人 1 回しか出ない。版が先だと、「曲をつける」と知らされたのに欄がどこにも無い人が出る。曲が先なら、審査の人も曲の欄を見られる。代わりに、審査の間は 1.18.8 の人にも曲の欄が出る（見出しは古い「曲」のまま）。

1 と、2 の下書きの登録までは、先に済ませても何も見えない。2 で曲を公開すると、1.18.7 以降の iOS にはその時点で曲の欄が出る（曲を選ぶ画面は 1.18.7 から入っている。1.18.6 以前には無い）。

## 6. PostHog のイベント（iOS・Android 共通の名前）

`LoggingService` は、キーに `password` `token` `secret` `api_key` `auth` を含む項目の値を伏せる。**`author` のように `auth` を含む名前を付けない。**

| イベント | 送る場所 | 項目 |
|---|---|---|
| `music_picker_opened` | iOS・シートを開いた | `available_count: Int`・`post_mood: String`（無ければ `"none"`）・`is_reedit: Bool` |
| `music_track_previewed` | iOS・シートで ▶ を押した（止めるときは送らない） | `track_id`・`track_title`・`track_mood`（無ければ `"none"`） |
| `post_completed`（既存・`PostViewModel.swift` L623-662） | iOS・投稿が完了した | 追加: `has_music: Bool`（常に）。曲つきのときだけ `music_track_id`・`music_track_title`・`music_track_mood` |
| `music_played` | iOS・Android・詳細で再生を始めた（止めるときは送らない）。iOS は「空を仰ぐ」で音のボタンを押して鳴らした分も送る | `track_id`・`track_title`・`is_own_post: Bool`・`source`（「空を仰ぐ」の分だけに付く。値は `sky_gaze`） |
| `music_autoplayed` | iOS・「空を仰ぐ」で、音オンのまま進んで自動で鳴った | `track_id`・`track_title`・`is_own_post: Bool`（`source` は付けない。押した数と混ぜないため、別のイベントにしている） |
| `onboarding_music_previewed` | iOS・初回の案内「空を奏でる」で ▶ を押した（止めるときは送らない） | `track_id`・`track_title` |
| `music_play_failed` | iOS・Android・再生の用意に失敗した | `track_id`・`reason`（`network` / `size_mismatch` / `playback`） |
| `music_track_decode_failed` | iOS・一覧の 1 件が壊れていた | `path`・`error` |

- 再編集で曲に触っていないときの `music_track_title` と `music_track_mood` は、一覧から引けたときだけ付ける（取り下げ済みなら `music_track_id` だけ）。
- Android の `EventName` は閉じた一覧なので、`music_played` と `music_play_failed` を足す（`entries` にも）。
- ダッシュボード「曲」のグラフ 5 つは `plan-music.md` §3.5。

## 7. 決めたこと・やらないこと（迷ったらここ）

| こと | 決定 |
|---|---|
| 曲の長さ | 30 秒の切り出しを 1 回流す。繰り返さない。例外は「空を仰ぐ」だけ＝同じ空を見ている間は、頭から繰り返す（sky-gaze 要件 9.6） |
| 自動再生 | しない。フィードでも詳細でも、押したときだけ。例外は「空を仰ぐ」だけ＝音のボタンで音オンにした後は、曲のついた空へ進んで止まると自動で鳴る。アプリを起動した後は、いつも音オフから始まる（sky-gaze 要件 9.1・9.4） |
| 消音スイッチ | 入っていても、押せば鳴る |
| バックグラウンド再生 | しない |
| 下書き | 曲を持たせない |
| 一覧の印 | iOS の `PostCard` だけ（ホーム・検索・タグ・プロフィールの一覧表示）。ギャラリーとプロフィールのグリッドには出さない（§3.8） |
| Android | 聴くだけ。付ける画面は初版の数字を見てから |
| 曲の一覧の画面・連続再生 | 作らない（`plan-music.md` §4 ★2） |
| Suno の名前・ロゴ | 出さない |
| 新しい依存 | iOS・Android とも足さない |
| ダウンロード URL | 使わない（SDK でバイト列を読む） |
| Firestore の複合インデックス | 作らない（一覧は全件読んで端末で並べる） |
| Cloud Functions | 触らない（`onPostCreated` は `userId` と `visibility` しか読まない） |
