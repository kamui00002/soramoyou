# 技術設計: 空を仰ぐ（sky-gaze）

## Overview

**Purpose**: 公開の空を 1 枚ずつ全画面でめくり、付いた曲を見ながら聴けるタブ「空を仰ぐ」を足す。
**Users**: ログインした人とゲスト。iOS 16 以上。
**Impact**: 検索タブを「空を仰ぐ」に替え、検索はギャラリーの虫めがねから開く。曲の再生の部品に「繰り返し」を足す。サーバー（ルール・索引・Functions・データの形）は変えない。

### Goals

- 縦のスライドが iOS 16〜27 で必ず 1 枚に止まり、100 枚進んでも落ちない。
- 音は、利用者が 1 回押すまで絶対に鳴らない。
- PR 1〜4 を main に入れても、利用者の画面は何も変わらない。見えるのは PR 5 から。

### Non-Goals

要件書の「対象外」のとおり。広告・Android・おすすめ順・動画は作らない。

## 守る境界（実装する人へ・迷ったらここ）

| 決まり | 理由 |
|---|---|
| `AVAudioSession` を触るのは `MusicPlayer.swift` だけ | 今の決まり（同ファイルの冒頭）。他の音楽の止め・再開が 1 か所にまとまっている |
| 投稿の詳細・曲を選ぶシートの `toggle` の動きは 1 つも変えない | 要件 9 の 11。`MusicPlayerTests`・`PostMusicButtonTests` の期待を書き換えない |
| 曲つきだけの絞り込み・次の曲ボタン・曲の一覧・裏での再生を足さない | 要件 9 の 13（Suno の規約の「競合」の読み） |
| 写真は `PostImageSource.resolve` → `KFImage.post` で読む | URL の決まりの確かめを通すため。`KFImage(url)` を直に書かない |
| ブロックの一覧の失敗を空の配列にしない | 要件 11 の 4。`GalleryViewModel.loadBlockedUsers` は空にしているので**まねしない** |
| `compactMap { try? … }` を使わない | `docs/tech-spec.md` |
| `PaginatedPostsViewModel` を継承しない | 下の「読み方」は 2 段で、カーソルの持ち方が違う。無理に乗せると既存の一覧を壊す |

## Architecture

```mermaid
graph TB
    Main[MainTabView] --> Screen[SkyGazeView]
    Guest[GuestTabView] --> Screen
    Screen --> VM[SkyGazeViewModel]
    Screen --> Pager[SkyGazePager]
    Screen --> Sound[SkyGazeSoundController]
    Pager --> Slide[SkyGazeSlideView]
    VM --> Feed[SkyGazeFeed]
    Feed --> FS[FirestoreService]
    Sound --> Player[MusicPlayer.shared]
    Sound --> Catalog[MusicCatalogService]
    Slide --> Like[LikeManager / FavoriteManager]
    Slide --> Comments[SkyGazeCommentSheet]
    Gallery[GalleryView] --> Search[SearchView]
```

### 新しいファイル

| ファイル | 役目 | 要件 | PR |
|---|---|---|---|
| `Services/SkyGazeFeed.swift` | ランダムな位置から 1 巡する読み方 | 5 | 1 |
| `ViewModels/SkyGazeViewModel.swift` | 並び・今の位置・状態・ブロック・撮った人 | 3, 5, 6, 11, 12 | 1 |
| `Views/SkyGaze/SkyGazePager.swift` | 縦のページ送り（UIKit の包み） | 3, 13 | 2 |
| `Views/SkyGaze/SkyGazeHorizontalPager.swift` | 中の横めくり（UIKit の包み。縦寄りの払いを中で断る） | 3 | 2 |
| `Views/SkyGaze/SkyGazeSlideView.swift` | 1 枚の中身（写真・余白・横めくり） | 3, 4 | 2 |
| `Views/SkyGaze/SkyGazeBackdrop.swift` | 余白の色を決める純関数 | 4 | 2 |
| `Views/SkyGaze/SkyGazeView.swift` | 画面の全体。シート・全面の画面・案内 | 1, 7, 10 | 2〜4 |
| `Views/SkyGaze/SkyGazeOverlay.swift` | 重ね表示 | 6, 7, 13 | 3 |
| `Views/SkyGaze/SkyGazeCommentSheet.swift` | コメントのシート | 8 | 3 |
| `Services/SkyGazeSoundController.swift` | 音オン・オフと、いつ鳴らすか | 9 | 4 |

### 変えるファイル

| ファイル | 変更 | PR |
|---|---|---|
| `Services/FirestoreService.swift` | プロトコルと実装に `fetchPublicPostsByID` と `fetchBlockedUserIdsFromServer` を足す。テスト用の既定実装にも足す | 1 |
| `Services/PostDocumentDecoder.swift` | `decodePosts` に、ドキュメントの ID と中身の投稿の ID を照らし合わせる引数を足す（食い違う投稿は壊れた投稿として 1 件だけ飛ばす）。既定は照らし合わせないので、今の呼び手の動きは変わらない | 1 |
| `ViewModels/CommentViewModel.swift` | 送る・消すに成功したら呼ぶ `onCountChanged: ((Int) -> Void)?`（+1 / −1）を足す。既定は nil | 3 |
| `Services/MusicPlayer.swift` | `AudioPlaying.play(loops:)` と `MusicPlayer.play(_:catalog:loops:)` を足す | 4 |
| `Views/MainTabView.swift` | `search` を `skyGaze` に替え、並びを変える。タブバーの出し入れ | 5 |
| `Views/GuestTabView.swift` | タブを 4 つにする | 5 |
| `Views/GalleryView.swift`・`Views/SearchView.swift` | 虫めがね・閉じるボタン | 5 |
| `Services/WhatsNewContent.swift`・`Views/OnboardingView.swift` | 案内 | 5 |

## 読み方（SkyGazeFeed）— 要件 5

投稿の ID は `UUID().uuidString` で作っている（`PostViewModel.swift`）。ID の順番は時刻と無関係なので、**ID の並びの途中から読む**と、ランダムに取り出したのと同じになる。

```
位置 S = UUID().uuidString
前半: visibility == public, ID の順, S 以上        を 20 件ずつ、終わりまで
後半: visibility == public, ID の順, 先頭から S 未満 を 20 件ずつ、終わりまで
取れた 20 件は、その中で並べ替えてから後ろに足す
```

- 前半と後半は重ならないので、1 巡する前に同じ投稿は出ない。念のため、出した ID の集合でも弾く。
- 20 件の中で並べ替えるのは、S が近いと毎回同じ隣どうしになるため。
- 「続きがあるか」は `PostPage.isExhausted`（読んだ文書の数）で決める。投稿の数で決めない。
- 壊れた投稿・ブロックした人の投稿だけのページは、出せる投稿が出るまで最大 3 ページ読み進める（`PaginatedPostsViewModel.maxPagesPerLoad` と同じ数）。上限で止まったら「続きあり」のまま返す。

```swift
/// 公開の投稿を ID の順に読む
/// - Parameters:
///   - from: この ID 以上から読む（nil なら先頭から）
///   - before: この ID 未満で止める（nil なら終わりまで）
func fetchPublicPostsByID(from: String?, before: String?, limit: Int, lastDocument: DocumentSnapshot?) async throws -> PostPage
```

**索引**: 一致の条件 1 つと ID の昇順だけなので、自動の索引で動く見込み。ただし公式ドキュメントに明言は無く、Emulator は索引の不足を教えない。**PR 1 の受け入れ条件に「本番で 1 回読めたこと」を入れる**（読むだけ・利用者の GO を取ってから）。

**動かなかったときの代わり**: 今ある索引（`visibility` ＋ `createdAt` 降順）で、ランダムな日時から読む。変わるのは `SkyGazeFeed` の中だけにする。

## 状態（SkyGazeViewModel）

```swift
enum SkyGazePage: Hashable {
    case post(String)   // 投稿の ID
    case finished       // 1 巡した
    case loadFailed     // 続きを読めない
}

enum SkyGazePhase { case loading, ready, empty, failed(Error) }
```

- `@MainActor final class`。`pages`・`currentPage`・`phase` を公開する。
- **持ち主は `MainTabView` と `GuestTabView`（`@StateObject`）。** `MainTabView` はタブを切り替えるたびに画面を作り直すため、画面の中に置くと続きから見られない（要件 5 の 5）。
- 作っただけでは通信しない。最初に開いたときに読む。
- ログインの切り替えでは `ContentView` が `MainTabView` ごと作り直すので、前の人の並びは残らない。
- 残りが 5 枚を切ったら次を読む。
- 最初にブロックの一覧を `fetchBlockedUserIdsFromServer`（サーバーからだけ読む）で読む。取得元を指定しない `fetchBlockedUserIds` は、圏外では端末の古い写しを成功として返すため、それを今の一覧と取り違えて、ほかの端末でブロックした人の投稿を出さないようにする。**失敗したら `phase = .failed` にして、投稿を出さない。** ゲストは読まずに空とする。
- `.userBlocked` を購読し、その人のページを抜く。今のページが消えたら、次のページ（無ければ前）へ移す。
- 撮った人は `fetchPublicProfile` で読み、人ごとに覚える。ログイン中だけ。失敗はログに残し、「ユーザー」と既定のアイコンを出す。
- いいね・お気に入りの状態は、読み足した分だけ `checkLikeStatus`・`checkFavoriteStatus` に渡す。
- 詳細画面を閉じたら、その投稿を 1 件だけ読み直す。無ければページを抜き、あれば差し替える（自分の投稿の削除・再編集に追いつくため）。

## 縦のページ送り（SkyGazePager）— 要件 3

**`UIPageViewController`（縦・スクロール）を `UIViewControllerRepresentable` で包む。**

| 案 | 判断 |
|---|---|
| SwiftUI の `.scrollTargetBehavior(.paging)` | iOS 17 から。要件 3 の 6 を満たせない |
| 横の `TabView(.page)` を 90 度回す | 読み上げの順・安全領域・中の横めくりが壊れやすい |
| **`UIPageViewController`** | iOS 16 で動く。画面に持つのは前後を合わせて 3 枚ほどなので、軽さの要件も満たしやすい |
| `UICollectionView` のページ送り | 動くが、使い回しで中の状態（何枚目か・拡大）が混ざる。**上が駄目だったときの代わり** |

守ること:

1. ページの正体は `SkyGazePage`（ID）で持つ。番号で持たない（読み足し・ブロックで番号がずれるため）。
2. 「止まった」は、`didFinishAnimating` の `completed == true` か、静まったときに見えているページを測った結果で決める。知らせる口は `onSettle` 1 つで、1 回の停止につき 1 回だけ呼び、そこで `currentPage` を変える。曲・計測・読み足しは、すべてこの 1 つの口から始める。速い連続の払いでは `didFinishAnimating` が来ないことがあり、静まった後も今のページの記録が見えているページより 1 枚手前のまま残ることを、12/17 にシミュレーターで測ったため。iOS 27 のシミュレーターで、合わせ直しが起きた 8 回とも `viewControllers` の先頭が見えているページより 1 枚古かった（なぜ古く残るか、UIKit の中の理由は未確認）。
3. `updateUIViewController` で、見えているページも `UIPageViewController` の記録も同じなら `setViewControllers` を呼ばない。払っている途中は、並びの変更を終わるまで待たせる。
4. 前後のページは `UIPageViewController` が覚えている。読み足しの前に「次は無い」と覚えられると進めなくなるので、並びが変わったら `dataSource` を入れ直す。
5. 中身の `UIHostingController` に `LikeManager`・`FavoriteManager` を渡す。安全領域は中身の側で扱う。
6. 中の横めくりは自前の `SkyGazeHorizontalPager`（`UIScrollView` のページ送りの包み）。2 枚以上の投稿だけに使う。`TabView(.page)` では縦から 30〜40 度の速い払いが縦にも横にも動かないことがあったため、中のスクロールが縦寄り（縦から 45 度未満）の払いを自分の pan の始まりで断り、外の縦のページ送りに渡す。12/17 にシミュレーターで測ると、30・40 度は `TabView(.page)` では縦に 1 回も進まず、自前の形では 18 回とも縦に進んだ（iPhone の指では未測定）。
7. 払っている途中に、行き先のページが並びから抜けたら、「止まった」を知らせずに、払う前のページへ戻す。もう一度払えば、新しい次へ進む（2026-12-19 利用者の決定。めったに起きない場面なので、行き先を付け替える作りにはしない）。
8. 縦のページ送りの下地（`UIPageViewController` の view）は黒にする。途中で次を払うと、次のページが入る前の 1 コマだけ端に白い帯が見えたため（2026-12-19 利用者の決定）。余白の色が決まったら見直す。
9. `scrollsToTop` は、縦のページ送りの中のスクロールと、中の横めくりの両方で false にする（ステータスバーのタップでページを動かさないため）。12/19 に iOS 27 のシミュレーターで測ると、縦はもとから false で（`UIPageViewController` が切っているとみられる）、true だったのは横めくりだけだった。縦の明示は、UIKit の既定が変わったときの備え。

**PR 2 の最初に、見本の色の画面で 1〜4 と横めくりを確かめる。** iOS 16 のシミュレーターと実機で、速い連続の払い・斜めの払い・読み足しの直後の払いが 1 枚に止まらなければ、`UICollectionView` に替えてから先へ進む。

VoiceOver: 1 枚ごとに `accessibilityAction(named:)` で「次の空」「前の空」を用意し、止まったら画面の変化を知らせる。

## 写真と余白 — 要件 4・12

- 写真は `.scaledToFit`。画面の大きさに合わせて縮めて読み込む（`downsampling`）。`KFImage.post` が付けるキャッシュの行き先は変えない。
- 先読みは `ImagePrefetcher`。次の 2 枚の 1 枚目だけ。**表示と同じ縮め方を指定する**（違うと別物として扱われ、二度読む）。3 枚より先へは読まない。ページが進んだら、要らなくなった先読みを止める。
- 失敗したら「写真を読み込めませんでした」と「やり直す」を出す。

余白の色（`SkyGazeBackdrop.colors(for: [String]?) -> [Color]`・純関数）:

| 保存されている色 | 使い方 |
|---|---|
| 2 色以上 | そのまま、上から下へのグラデーション |
| 1 色 | その色と、少し暗くした色 |
| 無い・読めない文字 | ギャラリーと同じ標準の 3 色 |
| 読めた色が全部 `#000000` | 「無い」と同じ扱い＝標準の 3 色（2026-12-20 利用者の決定） |

細かい決め（2026-12-20・指揮）:

- 読めない文字は 1 つずつ捨て、残った色の数で上の表を当てる（例: 読める色が 1 つだけ残れば「1 色」の行）。並びは保存された順のまま。
- 「少し暗くした色」は、赤・緑・青をそれぞれ 0.7 倍にした色。
- 色の透明度は使わない（いつも不透明）。
- 全部 `#000000` を標準にするのは、色の取り出しの不具合を直す前（2026-08-14 より前）の投稿が、全部 `#000000` で保存されているため（`ImageService.swift` の `areaAverage` の注意書き）。1 色でも `#000000` でない色があれば、保存された色をそのまま使う。本当に真っ黒な夜空の写真も標準の色になる（承知のうえ）。
- 標準の 3 色は `DesignTokens.Colors.daySkyGradient` を使う（ギャラリーの下地と同じ数字。写しを作らない）。

どの場合も、上下の端に黒の薄い幕（上 25%・下 45% まで）を重ねる。白い雲の上でも文字を読めるようにするため（要件 6 の 7）。

写真の読み方の細かい決め（2026-12-20・5.2）:

- 読み込み中は、0.5 秒たっても写真が出ないときだけ、小さい白のくるくるを出す（利用者の決定）。それまでは余白の色だけ。
- 縮める大きさは、端末の画面の大きさ 1 つに固定する。表示のたびに枠の大きさを測らない（先読みと少しでもずれると別物として扱われ、二度読むため）。大きさ・倍率・縮め方は 1 か所で作り、表示と先読みの両方がそこから取る。Kingfisher 8.6.2 のキャッシュの鍵は「読み先の鍵＋縮め方の名前（大きさ入り）」で、倍率は鍵に入らない（現物で確認）。
- 写真は安全領域の中に収める（ノッチ・ホームバー・タブバーの下に潜らせない。潜ると、そこが切れて見えるため）。余白の色と幕は画面いっぱいに敷く。
- 先読みは、次の 2 ページのうち投稿のページの 1 枚目（`images.first`）だけ。URL で読む公開の写真（`PostImageSource.remote`）だけを先読みし、それ以外は表示のときに読む（キャッシュの行き先の決まりを 3 か所目に写さないため）。
- ページが進んだら、要らなくなった先読みだけを止める。まだ要る先読みは止めない（止めて始め直すと、途中まで読んだ分を捨てて読み直すため）。
- 元の大きさの写真は端末に貯めない（`cacheOriginalImage` を使わない）。100 枚見ると最大 500MB ほどになりうるため。「詳しく見る」を開いたときは読み直す。
- やり直しは「やり直す」のボタンだけ。自動のやり直しは入れない。読み方が決まらない写真（`PostImageSource.unavailable`）も、同じ「読み込めませんでした」と「やり直す」を出す。
- 幕の濃さは仮の数字（上の端 0.35・下の端 0.5 から、それぞれ 0 へ）。文字が載る 6.1 で、画像を見て決め直す。「空だけ表示」（6.2）で消せるよう、出す・出さないを外から切り替えられる形にしておく。
- 画面で確かめる写真は、通信しない「描いた絵」（横長・縦長・正方形・パノラマ・縦のパノラマ）。DEBUG の見本（起動の引数 `-SkyGazePhotoSample`）に置き、色の見本（`-SkyGazePreview`）とその UI テストは変えない。本物の写真で見るのは 5.4。
  - 縦のパノラマ（1200×6000）は、要件 4 の 4 つの形には無いが、見張りのために足した。iPhone の縦向きでは、ほかの 4 つは幅で大きさが決まり、上下の安全領域の端まで届かない。高さで決まる形が 1 つ無いと、写真が上下の安全領域を無視しても試験が通る（写真に `ignoresSafeArea` を付けた対照で、縦のパノラマだけが赤になった）。
- 読めなかったページを離れて戻ると、もう一度だけ読みに行く（縦のページ送りがページの入れ物を作り直し、読み込みの状態が最初に戻るため）。これは利用者がページを動かしたときだけ起き、時間で繰り返すものではない。利用者の決定（2026-12-20）: この動きは今のままにする（「自動のやり直し」には数えない）。

複数枚の横めくりの細かい決め（2026-12-22・5.3）:

- 横めくり（`SkyGazeHorizontalPager`）にするのは、写真が 2 枚以上の投稿だけ。1 枚の投稿は 5.2 の作りのまま（ドットも出さない）。
- 何枚目かはドットで示す（利用者の決定 2026-12-20）。2 枚以上のときだけ、画面の上（安全領域の上から 10pt）に、最大 10 個（1 投稿の写真は最大 10 枚）。数字は利用者の決定（2026-12-22）: 直径 7・間 6・今の枚目は白 1.0・ほかは白 0.45・影（黒 0.35・ぼかし 1.5）。10 個で幅 124pt。文字が載る 6.1 で、画面全体を見てもう一度調整はできる。
- 2 枚目より先を見たあと、縦に別の空へ行って戻ったら 1 枚目に戻る（利用者の決定 2026-12-20。枚目は覚えない）。
  - 手段（案 A・2026-12-22・指揮）: 縦のページ送りはすぐ隣の入れ物を持ち続けるので、何もしないと、1 つ隣へ行って戻ったとき 2 枚目のまま残る（案 A の前の UI テストで実測）。`SkyGazeSlideView` に「縦のページ送りの今のページか」（`isCurrentPage`。既定の値は付けない＝渡さないと組めない）を外から渡し、今のページでなくなったとき（true → false）だけ、横めくりを作り直して 1 枚目に戻す。
  - 縦に少し引いて同じページに戻っただけでは戻さない。1 枚目に止まっていても作り直す（横の払いが止まりきる前に縦へ移った場合のため）。
  - 縦に離れた瞬間、直前まで見ていた写真（今の枚目と左右の隣）を、画面の外でもう 1 回だけ読みに行く（実測。ふつうはキャッシュから出る見込み・通信の有無は未確認）。
- 読むのは、今の枚目と左右の隣だけ（利用者の決定 2026-12-20。窓は ±1）。横めくりの入れ物は全部のページぶん最初に作られるが、窓の外のページには写真を置かない（透明。`KFImage` を木に置かない）。窓の外へ出た写真は木から外れ、戻ったら読み直す。速くめくると、読み込み中の余白の色が一瞬見えてよい。
- 先読み（`SkyGazePhotoPrefetcher`）は変えない（次の 2 ページの 1 枚目だけ。投稿の中の 2 枚目より先は先読みしない）。
- VoiceOver は「3 枚中 1 枚目」と読むだけ（利用者の決定 2026-12-20）。ドットにはラベルだけを付け、値（accessibilityValue）は付けない（両方あると続けて読む見込みのため）。写真を送る操作は 6.6 で作る。
- 重ねる順（複数枚）: 余白の色（横めくりの後ろに 1 枚だけ）→ 横めくり（各ページに写真・くるくる・「やり直す」）→ 幕 → ドット。幕とドットは指を受けない（下の「やり直す」と払いを邪魔しないため）。1 枚の投稿は 5.2 の順のまま。
- 写真の数が途中で変わって、今の枚目が数を越えたら、端に寄せて書き戻す。古い横めくりから遅れて届く「止まった」の知らせは、世代の番号で捨てる。
- 画面で確かめる見本は、`-SkyGazePhotoSample` の並びの最後に足した 3 つ（3 枚・10 枚・2 枚で 2 枚目が最初の 1 回だけ読めない）。今ある 7 ページの順と絵は変えない。

## 画面の形 — 要件 6・7

```
┌──────────────────────────┐
│  ● ○ ○  （2 枚以上のとき）   …  │  上: 何枚目か・メニュー
│                              │
│                              │
│      写真（全体を見せる）        │  1 回押すと、文字とタブバーが消える
│                              │
│                           ♥  │
│                          128 │  右: いいね・コメント・お気に入り
│                           💬 │
│  (顔) なまえ                 3 │
│  夕方  夕焼け  東京都 渋谷区   🔖 │  左下: 撮った人・札
│  ♪ あさやけ        🔇 音を出す   │  曲がある空だけ
│ ┌──────────────────────┐ │
│ │ ホーム 探 ＋ 空を仰ぐ プロフ │ │  今のタブバー
└──────────────────────────┘
```

- いいね・お気に入りは、色と触覚の決まりがある `PostLikeButton`・`PostFavoriteButton` を使う。縦に並べる見た目 `.overlay` を `PostReactionButtonStyle` に足す。今の 2 つの見た目は変えない。
- 場所は `prefecture` と `city` だけ。`landmark` は使わない（要件 6 の 6）。
- 「…」の中身: 詳しく見る／（他の人の投稿なら）この投稿を通報・このユーザーをブロック。送るのは `PostDetailViewModel` の `submitReport`・`blockPostAuthor`。文言は詳細画面と同じ。
- 「空だけ表示」は `SkyGazeView` の `isChromeHidden`。`MainTabView` に渡してタブバーを出し入れする。**別のタブへ移る・アプリを閉じる・VoiceOver が入る、で必ず戻す**（タブバーが消えたまま動けなくなるのを防ぐ）。ゲストは `.toolbar(.hidden, for: .tabBar)`。
- 文字を最大にしたら、札を 1 行に減らし、左下の欄をスクロールできる形にする。

**ログインの案内**: `LikeManager.showLoginPrompt` は、立てても出す画面が無い（コードで確認）。そこで `SkyGazeView` が押される前に `isSignedIn` を見て、自分で「ログインが必要です」を出す。`LikeManager` の側は変えない。

## コメント — 要件 8

- `.sheet` で `[.medium, .large]`。中身は今の `CommentSection`。開いたときに初めて `fetchComments` を呼ぶ。
- 件数は `post.commentsCount` ＋ この画面で増減した分。`CommentViewModel.onCountChanged` で受け取る。
- シートは曲を止めない。プロフィールと詳細画面は `fullScreenCover` で開き、曲を止める。

## 曲（SkyGazeSoundController）— 要件 9

```mermaid
stateDiagram-v2
    [*] --> 音オフ
    音オフ --> 鳴っている: 音のボタン
    鳴っている --> 音オフ: 音のボタン
    鳴っている --> 鳴っている: 次の空で止まった・0.3 秒後に次の曲
    鳴っている --> 待ち: 別タブ・全面の画面・閉じた・電話
    待ち --> 鳴っている: 次の空で止まった、または音のボタン
```

- **自分から鳴らし始めるきっかけは 2 つだけ**: 音のボタンと、音オンのときにページが止まったこと。画面に戻った・通知を受けた、では鳴らさない。これで 9 の 9 を満たす。
- ページが止まってから 0.3 秒待って鳴らす。速く払っている間に、通り過ぎる曲を読み込まないため。
- 曲の名前は、音オフでも `track(id:)` で引く。音声（`localAudioURL`）は音オンのときだけ読む（要件 12 の 2）。
- 一度引いた曲は、この画面の間だけ覚える。取り下げは、次にアプリを起動したときに反映される。
- 止めるときは、自分が鳴らした曲のときだけ `stop()` を呼ぶ。

`MusicPlayer` に足すもの:

```swift
/// 頭から鳴らす。鳴っている曲は止める。`toggle` と違い、同じ曲でも止めずに頭から鳴らす
/// - Parameter loops: true なら、止めるまで繰り返す
func play(_ track: MusicTrack, catalog: any MusicCatalogServiceProtocol, loops: Bool) async
```

`toggle` の中の「用意して鳴らす」部分を、この 2 つで共有する。繰り返しは `AVAudioPlayer.numberOfLoops = -1`。操作の番号・30 秒の見張り・失敗の知らせは、今のものをそのまま使う。だから、読み込みの途中で払われた曲は後から鳴らない（要件 9 の 12）。

消音スイッチ: 今と同じく、入っていても鳴る。最初の 1 回を利用者が押しているため。

## タブと検索 — 要件 1・2・10

- `Tab` を `home / gallery / post / skyGaze / profile` にする。名前は「空を仰ぐ」、アイコンは `sun.haze`（選択中は `sun.haze.fill`）。
- 名前の文字は、幅 375pt で切れないことを確かめる。入らなければ全タブに `minimumScaleFactor(0.8)` を付ける。
- そらとも・What's New の全面の画面が出たら `isCovered` を渡して曲を止める。全面で重ねても下の `onDisappear` は呼ばれない（2026-12-10 の実測）ため。
- 検索はギャラリーの右上の虫めがねから `fullScreenCover` で開く。`SearchView` に `onClose: (() -> Void)? = nil` を足し、渡されたときだけ「閉じる」を出す。ゲストのタブでは渡さない。カバーの中へ `LikeManager`・`FavoriteManager` を入れ直す。
- ギャラリーは `onAppear` で読み直すので、検索を閉じたときに `onAppear` が呼ばれて並びが戻らないかを確かめる。呼ばれるなら、最初の 1 回だけ読む形にする。

## 計測 — 要件 14

| 名前 | いつ | 項目 |
|---|---|---|
| 画面「空を仰ぐ」／「ゲスト: 空を仰ぐ」 | 開いた | — |
| `sky_gaze_session_ended` | 離れた・アプリを閉じた | `slides_viewed`・`used_sound`・`used_clean_view`・`finished_round` |
| `sky_gaze_sound_toggled` | 音のボタン | `is_on` |
| `sky_gaze_clean_view_toggled` | 空だけ表示 | `is_hidden` |
| `sky_gaze_comment_added` | コメントを送れた | `is_own_post` |
| `music_played`（既存） | 音のボタンで鳴った | 今の項目＋`source = sky_gaze` |
| `music_autoplayed`（新規） | 払って自動で鳴った | `track_id`・`track_title`・`is_own_post` |

- いいね・お気に入りの `source` は `sky_gaze`。
- **自動で鳴った分を `music_played` に混ぜない。** ダッシュボード「曲」の「再生された曲の順位」は、利用者が押した数として読む約束のため（`docs/plan-music.md` §3.5）。
- 繰り返しは数えない。UID・表示名は送らない。項目名に `auth` を含めない（値が伏せられるため）。

## Error Handling

| 起きること | 見せるもの |
|---|---|
| 最初の読み込み・ブロックの一覧が失敗 | 理由と「やり直す」。投稿は出さない |
| 続きの読み込みが失敗 | 最後の次に `loadFailed` のページ。見た投稿へは戻れる |
| 写真が読めない | そのページの中に「やり直す」。次へは進める |
| 曲が読めない | 今と同じ文を 3 秒。音オンは保つ |
| 公開の投稿が 0 件 | 「まだ空がありません」 |

## Testing Strategy

単体（Firebase に触らない・モックで）:

- `SkyGazeFeedTests`: 前半 → 後半 → 終わりの順／1 巡で重ならない／境目の ID が二度出ない・抜けない／壊れたページを読み進める／3 ページで止まる。並べ替えと位置 S は引数で渡して固定する。
- `SkyGazeViewModelTests`: ブロックの一覧が失敗したら 0 枚／今の人をブロックしたら次へ／続きの失敗で前の投稿が残る／やり直しで直る／ゲストは名前もコメントも読まない／別のタブから戻っても位置が同じ。
- `SkyGazeSoundControllerTests`: 開いただけでは鳴らない／オンで払うと鳴る／速く払うと通り過ぎた曲を読まない／電話の後は次まで鳴らない／オフにすると次でも鳴らない／音オフで `localAudioURL` を呼ばない。
- `MusicPlayerTests`（足す）: 繰り返しの指定が届く／`toggle` は繰り返さない。**今の試験の期待は 1 つも変えない。**
- `SkyGazeBackdropTests`: 上の表の 3 通りと、読めない文字。

どの試験も、わざと壊して赤くなることを 1 回確かめてから「通った」と書く。

画面（シミュレーター・実機）: 幅 375pt・iPhone 17 Pro・Pro Max・iOS 16。横長・縦長・パノラマ・複数枚・曲あり・曲なし。VoiceOver・文字最大・視差効果を減らす。実機で、音楽アプリを鳴らしながら開いて止まらないこと・電話・消音スイッチ・100 枚の連続。

## 作業の分け方（Fable が指揮・Opus が実装）

| PR | 中身 | 利用者に見えるか | 手間 |
|---|---|---|---|
| 1 | 読み方と状態（画面なし） | 見えない | 中 |
| 2 | 縦のページ送りと写真。DEBUG だけの入口 | 見えない | 大 |
| 3 | 重ね表示・コメント・通報とブロック | 見えない | 中 |
| 4 | 曲 | 見えない | 中 |
| 5 | タブの入れ替え・検索の引っ越し・ゲスト・計測・お知らせ | **ここで見える** | 中 |

- 1 → 2 →（3 と 4 は並べられる）→ 5。
- DEBUG だけの入口は、起動の引数にする。`#if DEBUG` で囲み、PR 5 で消す。引数は 3 つ: `-SkyGazePreview`（色の見本・4.1〜4.2）／`-SkyGazePhotoSample`（描いた絵の見本・5.2〜5.3）／`-SkyGazeScreen`（本物の画面 `SkyGazeView` を手元の Firebase Emulator で通す・5.4。読む順を固定する `-SkyGazeScreenFixedOrder` を足せる）。本物の画面 `SkyGazeView` そのものは `#if DEBUG` で囲まない（PR 5 でタブが使う）。今は呼ぶ所が DEBUG の入口だけなので、Release の実行ファイルには載らない（2026-12-23 に `nm` で 0 行）。
- PR ごとに、Opus が実装と試験 → Fable が差分を読んで要件と突き合わせ → `/review-full` → 利用者がマージを決める。PR 3 は通報・ブロックに触るので `/security-review` も流す。
- 戻し方: PR 5 だけを取り消せば、今の 5 つのタブに戻る。

## リスク

| リスク | 備え |
|---|---|
| 縦と横の払いがぶつかる | PR 2 の最初の見本で判定。駄目なら作り方を替える |
| 写真の通信量が増える（利用者の通信と Storage の料金） | 先読みは 2 枚まで。公開後 1 週間、`slides_viewed` と Storage の転送量を見る |
| Suno の規約の読み | 要件 9 の 13 で線を引く。**公開の直前に規約を読み直す**（`plan-music.md` §4 の約束） |
| 公開中の曲がまだ 0 曲 | 曲なしでも成り立つ作り。曲が出てから PR 5 を出荷するかは、提出のときに利用者が決める |
| draft PR #293（自動アルバム）も What's New を変える | 後から入る側が合わせる |
| 検索の使われ方が減る | 画面「検索」の数を、公開の前後 2 週間で比べる |
