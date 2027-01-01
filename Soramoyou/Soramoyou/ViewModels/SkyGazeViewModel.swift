//
//  SkyGazeViewModel.swift
//  Soramoyou
//
//  「空を仰ぐ」の並び・今の位置・読み込みの状態 ⭐️
//
//  読む順番そのもの（前半 → 後半 → 終わり）は SkyGazeFeed が受け持ち、ここは
//  「どのページを並べているか」「今どこを見ているか」「読み込みがどうなったか」だけを持つ
//  （sky-gaze の design.md「状態（SkyGazeViewModel）」）。
//  PaginatedPostsViewModel は継承しない（読み方が 2 段で、カーソルの持ち方が違うため。design.md「守る境界」）。
//

import Combine
import Foundation

// MARK: - ページ

/// 「空を仰ぐ」の 1 ページの正体 ⭐️
///
/// ページ送りは、ページを番号でなくこの値で持つ（読み足しやブロックで番号がずれるため。design.md「縦のページ送り」の 1）。
enum SkyGazePage: Hashable {
    /// 投稿（中身は投稿の ID。投稿そのものは `SkyGazeViewModel.post(for:)` で引く）
    case post(String)
    /// 広告カード（中身は持たず、広告を引くための ID だけ。要件 15）
    case ad(SkyGazeAdID)
    /// 1 巡した（すべて見終わった。新しい順番で見るボタンを出す）
    case finished
    /// 続きを読めなかった（やり直すボタンを出す）
    case loadFailed
}

// MARK: - 画面全体の状態

/// 「空を仰ぐ」の画面全体の状態（最初の読み込みの結果）
enum SkyGazePhase {
    /// 最初の読み込みの前・最中（まだ 1 枚も出せない）
    case loading
    /// 投稿を 1 枚以上出せる（続きの失敗は、ここでなく並びの末尾の `.loadFailed` で表す）
    case ready
    /// 1 巡して、出せる公開の投稿が 0 件だった
    case empty
    /// 最初の読み込みに失敗した（投稿は出さない。理由とやり直すボタンを出す）
    case failed(Error)
}

// MARK: - ViewModel

/// 「空を仰ぐ」の並び・今の位置・読み込みの状態を持つ ⭐️
///
/// 持ち主は `MainTabView` と `GuestTabView`（`@StateObject`）。タブを切り替えても作り直されないので、
/// 別のタブから戻っても同じ並び・同じ位置から見られる（要件 5.5）。
///
/// 読み込み（最初・読み足し・やり直し・新しい順番）は、すべて `readBatches(_:)` の 1 本の輪を通る。
/// `SkyGazeFeed.loadNextBatch` を同時に 2 回呼ばない約束（同じカーソルで同じページを 2 回読んでしまう）を、
/// 入口の「読み込み中なら始めない」（`isFetching`）1 か所で守るため。
/// 読み込みを始めるのは `startLoadTask()` の 1 か所だけで、VM の中の Task で走らせる
/// （呼び手の取り消しは読み込みに伝わらない。理由は `startLoadTask()` の説明）。
/// 順番を作るたびに、投稿より先にブロックの一覧を読む（この輪の最初で読む）。
///
/// 並びから投稿を抜くのは、ブロック（`handleUserBlocked`）と読み直し（`refreshPost`）の 2 つで、
/// 抜き方は `removePostPages(withIDs:)` の 1 か所に集める。
///
/// 撮った人と、いいね・お気に入りの状態は、並びに足した投稿について `startReadingExtras(for:)` から読み始める。
/// どちらも投稿の読み込みを待たせない（輪の中では await しない）。
@MainActor
final class SkyGazeViewModel: ObservableObject {
    // MARK: - Published Properties（画面からは読むだけ）

    /// 並び（投稿・1 巡した・続きを読めない）
    ///
    /// `.finished` と `.loadFailed` は、あるとしても末尾に 1 つだけ（両方が同時に並ぶことはない）。
    @Published private(set) var pages: [SkyGazePage] = []
    /// 今見ているページ（並びが空なら nil）
    @Published private(set) var currentPage: SkyGazePage?
    /// 画面全体の状態
    @Published private(set) var phase: SkyGazePhase = .loading
    /// 続きを読んでいるか（読み足し・続きのやり直し）
    ///
    /// 最初の読み込みの間は `phase` が `.loading` なので false のまま。
    /// 最初の投稿を出した後も続けて読むとき（後ろに進めるページがまだ無いとき）は true にする。
    @Published private(set) var isLoadingMore = false

    // MARK: - Constants

    /// 今のページより後ろの投稿がこの枚数を切ったら読み足す（design.md「状態」）
    ///
    /// 1 ページ 20 件に対して 5 枚の余裕。払っている間に読み終わり、最後の空で待たされないため。
    private static let loadMoreThreshold = 5

    // MARK: - Dependencies

    /// Firestore サービス（順番を作るとき・ブロックの一覧・1 件の読み直しに使う。試験では偽物を渡す）
    private let firestoreService: FirestoreServiceProtocol
    /// 新しい順番（SkyGazeFeed）を作る（試験では始まりの位置・並べ替え・件数を固定したものを作る）
    private let makeFeed: @MainActor (FirestoreServiceProtocol) -> SkyGazeFeed
    /// `.userBlocked` を購読する通知センター（試験ではケースごとのものを渡す）
    private let notificationCenter: NotificationCenter
    /// 並びの広告カードの係（nil なら広告カードを入れない）
    private let adList: SkyGazeAdList?
    /// 広告カードの中身を ID で引く（この VM は中身を見ず、画面へ渡すだけ）
    private let adCardProvider: @MainActor (SkyGazeAdID) -> SkyGazeAdCard?
    /// 広告のフラグを、要るなら読み直す（いつ要るかは渡した側が決める）
    private let reloadAdFlagsIfNeeded: @MainActor () -> Void
    /// 広告を止める・解く知らせの購読
    private var adStopCancellable: AnyCancellable?

    /// 広告が押された（計測の配線が、見ている 1 回の記録に付ける）
    let adTaps = PassthroughSubject<Void, Never>()

    // MARK: - State（private）

    /// 始めた読み込み 1 本の材料（どの順番を・どの世代で読むか）
    private struct LoadRun {
        /// 読む順番（新しい順番に替わった後も、古い読み込みは古い順番を読み終えてから捨てられる）
        let feed: SkyGazeFeed
        /// この読み込みの世代
        let generation: Int
    }

    /// 今の順番（nil ならまだ一度も読んでいない＝ loadIfNeeded の「初めて」の印も兼ねる）
    private var feed: SkyGazeFeed?
    /// 見ている人の uid（ゲストは nil）。最初に開いたときの人を覚える
    ///
    /// ログインの切り替えでは ContentView が MainTabView ごと作り直すので、この VM も作り直される（design.md「状態」）。
    private var viewerId: String?
    /// 並べた投稿（ID → 投稿）。ページは ID だけを持ち、中身はここから引く
    ///
    /// @Published にしているのは、読み直しで投稿だけを差し替えたとき（並びは変わらない）にも画面へ届けるため。
    @Published private var postsByID: [String: Post] = [:]
    /// 今の順番で読んだブロックの一覧（nil ならまだ読めていない＝次の読み込みで、投稿より先に読む）
    ///
    /// 順番を作るたびに nil に戻す（新しい順番では、ほかの端末でのブロックも反映するため読み直す）。
    private var listedBlockedUserIds: Set<String>?
    /// この VM が生きている間に `.userBlocked` で受けた人
    ///
    /// 一覧と別に持つのは、一覧の読み込み中に受けた人を、読み終わった一覧で上書きして落とさないため。
    /// 順番を作り直しても残す。
    private var blockedByNotification: Set<String> = []
    /// 末尾の `.loadFailed` の元のエラー（`.loadFailed` が並んでいるときだけ持つ）
    ///
    /// ブロックで投稿が 1 枚も残らなかったとき、投稿 0 枚の `.ready` にせず、このエラーで `.failed` にするため。
    private var loadMoreError: Error?
    /// `.userBlocked` の購読トークン
    private var userBlockedObserver: NSObjectProtocol?
    /// 撮った人の公開プロフィール（撮った人の uid → プロフィール）
    ///
    /// 読めた人は、この VM が生きている間は覚える（新しい順番でも読み直さない）。
    /// @Published にしているのは、名前とアイコンが投稿より後から届いたとき（並びは変わらない）にも画面へ届けるため。
    @Published private var authorsByUserId: [String: PublicProfile] = [:]
    /// プロフィールを読んでいる途中の人（同じ人を重ねて読まないため。Task を起こす前＝await の前に入れる）
    ///
    /// 新しい順番でも戻さない（戻すと、古い順番で読んでいる途中の人を、新しい順番でもう一度読んで重なるため）。
    private var authorsBeingLoaded: Set<String> = []
    /// 今の順番でプロフィールを読めなかった人（同じ順番の間は読み直さない）
    ///
    /// 新しい順番を作るときに空に戻す（新しい順番では、もう一度だけ読む）。
    private var authorsFailedInRound: Set<String> = []
    /// 画面から受け取った「いいね・お気に入りの状態を読む」処理（最初に開いたときに受け取り、差し替えない）
    ///
    /// LikeManager・FavoriteManager は画面の @EnvironmentObject なので、VM は直接持たず、処理だけを受け取る。
    private var checkReactions: (@MainActor ([Post]) async -> Void)?
    /// 今の順番で読み込みが走っているか（`loadNextBatch` を重ねないための印）
    ///
    /// `isLoadingMore` と別に持つのは、最初の読み込みの間（`isLoadingMore` は false）も重ねないため。
    private var isFetching = false
    /// 読み込みの世代。読み込みを始めるたびに +1 し、await から戻ったときに一致しなければ結果を捨てる
    /// （新しい順番・やり直しの後に、古い読み込みの結果が今の並びや印を書き換えないため。
    ///   `PaginatedPostsViewModel.fetchGeneration`・`DailyPickViewModel.generation` と同じ考え方）
    private var generation = 0

    // MARK: - Initialization

    /// 初期化（作っただけでは通信しない。最初に画面を開いたときの `loadIfNeeded` で読む）
    /// - Parameters:
    ///   - firestoreService: Firestore サービス（試験では偽物を渡す）
    ///   - notificationCenter: `.userBlocked` を購読する通知センター（試験ではケースごとのものを渡す）
    ///   - ads: 広告カードの出どころ・判定・間隔の一式。nil なら広告カードを入れない
    ///   - makeFeed: 新しい順番を作る。新しい順番のたびに呼ぶ。nil なら本番用（ランダムな位置・ランダムな並べ替え・20 件）
    init(
        firestoreService: FirestoreServiceProtocol = FirestoreService(),
        notificationCenter: NotificationCenter = .default,
        ads: SkyGazeAdSupply? = nil,
        // nil の既定値にしているのは、`SkyGazeFeed`（MainActor の型）を作る式を既定値に書くと
        // 既定値が MainActor の外で評価される扱いになり、警告になりうるため（DailyPickViewModel と同じ形）。本体の中で解決する
        makeFeed: (@MainActor (FirestoreServiceProtocol) -> SkyGazeFeed)? = nil
    ) {
        self.firestoreService = firestoreService
        self.notificationCenter = notificationCenter
        adList = ads.map { SkyGazeAdList(supply: $0) }
        adCardProvider = ads?.card ?? { _ in nil }
        reloadAdFlagsIfNeeded = ads?.reloadFlagsIfNeeded ?? {}
        self.makeFeed = makeFeed ?? { SkyGazeFeed(firestoreService: $0) }
        setupUserBlockedObserver()
        adList?.onAdLoaded = { [weak self] in
            self?.updateAds()
        }
        adList?.onAdTapped = { [weak self] in
            self?.adTaps.send()
        }
        adStopCancellable = ads?.stopChanges.sink { [weak self] in
            // フラグの部品はメインで知らせる。もし違ったら、黙って進まずその場で止まる
            MainActor.assumeIsolated {
                // めくっている途中かもしれないので、隣の広告は触らない
                self?.refreshAds(isReturning: false)
            }
        }
    }

    deinit {
        // 購読を外す先は、購読した（注入された）通知センター（DailyPickViewModel と同じ形）
        if let observer = userBlockedObserver {
            notificationCenter.removeObserver(observer)
        }
    }

    // MARK: - 投稿を引く

    /// ページの投稿を引く
    /// - Parameter page: ページ
    /// - Returns: 投稿。投稿のページでない・並べていない ID なら nil
    func post(for page: SkyGazePage) -> Post? {
        guard case let .post(id) = page else { return nil }
        return postsByID[id]
    }

    /// ページの投稿を撮った人の公開プロフィールを引く
    ///
    /// 「ユーザー」と既定のアイコンに置き換えるのは画面の側（ここでは nil を返すだけ）。
    /// - Parameter page: ページ
    /// - Returns: プロフィール。投稿のページでない・まだ読めていない・読めなかった・ゲスト（読まない）なら nil
    func author(for page: SkyGazePage) -> PublicProfile? {
        guard let post = post(for: page) else { return nil }
        return authorsByUserId[post.userId]
    }

    /// 見ている人の uid（ゲスト・まだ `loadIfNeeded` を呼んでいないときは nil）。読むだけの口（sky-gaze 6.1）
    ///
    /// 画面が、撮った人の欄を出すか（ゲストには出さない。要件 10.5）と、プロフィールを開くときに渡す自分の uid に使う。
    /// 値そのものは `loadIfNeeded` で覚えた `viewerId` のまま（ここでは変えない）。
    var viewerUserId: String? {
        viewerId
    }

    // MARK: - 画面から呼ぶ口

    /// 画面を開いたときに呼ぶ。初めてのときだけ読む
    ///
    /// 2 回目からは、並びも位置も変えず、通信もしない（別のタブから戻っても続きから見るため。要件 5.5）。
    /// 受け取った処理も差し替えない。
    /// 最初の読み込みに失敗した後でも読み直さない（やり直しは `retry()` のボタンだけ）。
    /// 「初めて」の印（`feed`）は最初の await の前に立つので、読み込み中に重ねて呼ばれても 2 本目は始まらない。
    /// - Parameters:
    ///   - viewerId: 見ている人の uid（ゲストは nil）
    ///   - checkReactions: いいね・お気に入りの状態を読む処理。並びに足した投稿だけを渡して呼ぶ（ゲストでは呼ばない）。
    ///     画面はこの中で `LikeManager.checkLikeStatus(for:)` と `FavoriteManager.checkFavoriteStatus(for:)` を呼ぶ。
    ///     最初に開くときに渡すので、最初のまとまりから取りこぼさない
    func loadIfNeeded(
        viewerId: String?,
        checkReactions: (@MainActor ([Post]) async -> Void)? = nil
    ) async {
        guard feed == nil else { return }
        self.viewerId = viewerId
        self.checkReactions = checkReactions
        await startRound()
    }

    /// ページが止まったときに 1 回呼ぶ（ページ送りの「止まった」の 1 か所から。design.md「縦のページ送り」の 2）
    ///
    /// 今のページを変え、今のページより後ろの投稿が 5 枚を切っていれば読み足す。
    /// 今のページは呼ばれたその場で（同期で）変える。ページ送りが次に並びと見比べるときに、古い位置のままにしないため。
    /// 並びに無いページを渡されたら何もしない。
    /// - Parameter page: 止まったページ
    /// - Returns: 読み足しを始めたら、その読み込み（終わるまで待ちたいときに使う）。始めなければ nil
    @discardableResult
    func pageDidSettle(_ page: SkyGazePage) -> Task<Void, Never>? {
        guard pages.contains(page) else { return nil }
        currentPage = page
        adList?.recordSettle(on: page, in: pages)
        updateAds()

        guard shouldLoadMoreOnSettle else { return nil }
        return startLoadTask()
    }

    /// 最初の読み込みの失敗（`phase == .failed`）からやり直す
    ///
    /// 同じ順番の続きから読み直す（`SkyGazeFeed` は失敗したページの手前で止まっているので、抜けも重なりも出ない）。
    /// まだ 1 枚も見せていないので、順番を作り直す理由が無い。
    func retry() async {
        guard case .failed = phase, let load = startLoadTask() else { return }
        // 読み込みの Task が走り出す前（ここはまだ同期の続き）に .loading へ戻す。
        // 始められたときだけ戻す（始められないのに .loading にすると、何も読まないまま読み込み中の画面が残るため）
        phase = .loading
        await load.value
    }

    /// 続きの失敗（並びの末尾の `.loadFailed`）からやり直す
    ///
    /// やり直しの間は `.loadFailed` を残したまま `isLoadingMore` を true にする。
    /// 成功したら `.loadFailed` を新しい投稿（か `.finished`）に置き換え、失敗したら `.loadFailed` のまま。
    func retryLoadMore() async {
        guard pages.last == .loadFailed, let load = startLoadTask() else { return }
        await load.value
    }

    /// 1 巡した後の「新しい順番で見る」。新しい順番を作って最初から読む
    ///
    /// 古い順番の読み込みが走っていても待たない（世代を進めるので、古い結果は成功も失敗も捨てられる）。
    /// まだ一度も読んでいなければ何もしない（見ている人を覚える `loadIfNeeded` を飛ばさないため）。
    func startNewRound() async {
        guard feed != nil else { return }
        await startRound()
    }

    // MARK: - 広告カード（画面から呼ぶ口）

    /// この巡で広告カードを置いた記録（試験が読む口。計測の「何枚目の投稿の後か」は、SkyGazeAdList が自分の記録から引く）
    var adPlacements: [SkyGazeAdPlacement] {
        adList?.placements ?? []
    }

    /// ページの広告カードの中身を引く
    /// - Returns: 中身。広告カードのページでない・もう手放されて消えたなら nil
    func adCard(for page: SkyGazePage) -> SkyGazeAdCard? {
        guard case let .ad(id) = page else { return nil }
        return adCardProvider(id)
    }

    /// 広告カードを見直す（別のタブ・ほかのアプリから戻ったとき・止めるフラグが変わったとき）
    /// - Parameter isReturning: 戻ったときか（まだめくっていないので、隣の広告も外してよい。要件 15 の 6）
    func refreshAds(isReturning: Bool) {
        if isReturning {
            // 投稿がまだ無いとき（最初に開いたとき）も読み直せるよう、並びを見る前に呼ぶ
            reloadAdFlagsIfNeeded()
        }
        updateAds(isReturning: isReturning)
    }

    // MARK: - ブロックと消えた投稿

    /// `.userBlocked`（投稿の詳細などでブロックした）を受けたときの処理
    ///
    /// 受けた人を覚え（順番を作り直しても残す）、今の判定（`canShow`）で出せなくなった投稿のページを全部抜く。
    /// 読み込みの途中の投稿にも効く（`loadNextBatch` は読み終えた後に `canShow` で判定するので、新しい集合で弾かれる）。
    /// ふだんは知らせの購読（`setupUserBlockedObserver`）から呼ばれる。
    /// 試験からも直接呼び、抜いた後に始めた読み込みを待てるようにしている（そのため private にしていない）。
    /// - Parameter userId: ブロックした人の uid
    /// - Returns: 抜いた後に読み込みを始めたら、その読み込み。始めなければ nil
    @discardableResult
    func handleUserBlocked(_ userId: String) -> Task<Void, Never>? {
        blockedByNotification.insert(userId)
        let hiddenIDs = Set(pages.compactMap { page -> String? in
            guard case let .post(id) = page, let post = postsByID[id], !canShow(post) else { return nil }
            return id
        })
        return removePostPages(withIDs: hiddenIDs)
    }

    /// 詳細画面を閉じた後に、その投稿を 1 件だけ読み直す（自分の投稿の削除・再編集に追いつくため）
    ///
    /// - 読めて、公開のままで、出してよい（`canShow`）なら差し替える（並びと位置は変えない）
    /// - 頼んだ ID と違う投稿が返ったら、壊れた投稿として抜き、ログに残す（ほかの判定より先に見る）
    /// - 消えた・読めない・壊れている（`PostAvailability.isUnavailable`）か、公開でなくなった・ブロックした人の投稿なら抜く。
    ///   消えた投稿は「見つからない」以外で返ることもあるので、notFound だけでは決めず、判断は `PostAvailability` に任せる
    /// - それ以外の失敗（電波など）は抜かずに残し、ログに残す
    ///
    /// 並びに無い ID なら通信しない。待っている間に抜けた投稿は、戻ってきても足し直さない。
    /// 待っている間に新しい順番に替わっていたら、結果を捨てる。
    /// 抜いた後に読み込みを始めたら、それが終わるまで待つ。
    /// - Parameter id: 読み直す投稿の ID
    func refreshPost(id: String) async {
        guard pages.contains(.post(id)) else { return }
        // 待つ間に新しい順番に替わったかを、順番（feed）そのもので見分ける。
        // 世代（generation）は読み足しが始まるだけでも進むので、ここでは使わない（関係のない読み直しまで捨ててしまう）
        let roundFeed = feed
        do {
            let post = try await firestoreService.fetchPost(postId: id)
            // 頼んだ ID と違う投稿が返ったら、壊れた投稿として抜く（ほかの判定より先に見る）。
            // 失敗そのものは、結果を捨てるとき（順番が替わった・待つ間に抜けた）も握りつぶさずにログに残す
            guard post.id == id else {
                ErrorHandler.logError(
                    PostDocumentDecoder.DecodeError.documentIDMismatch,
                    context: "SkyGazeViewModel.refreshPost",
                    userId: viewerId
                )
                if isStillShowing(id, in: roundFeed) {
                    await removeAndWait(id)
                }
                return
            }
            guard isStillShowing(id, in: roundFeed) else { return }
            // 公開のままで、出してよい（ブロックした人の投稿でない）なら差し替える。
            // どちらかでなければ抜く（正常な動きなので、エラーのログは残さない）
            if post.visibility == .public, canShow(post) {
                postsByID[id] = post
            } else {
                await removeAndWait(id)
            }
        } catch {
            let isUnavailable = PostAvailability.isUnavailable(error)
            if !isUnavailable {
                // 一時的な失敗（電波など）は抜かずに残す。失敗は握りつぶさずにログに残す
                ErrorHandler.logError(error, context: "SkyGazeViewModel.refreshPost", userId: viewerId)
            }
            guard isUnavailable, isStillShowing(id, in: roundFeed) else { return }
            await removeAndWait(id)
        }
    }

    /// 読み直しで出せなくなった投稿を抜き、抜いた後に読み込みを始めたら終わるまで待つ
    private func removeAndWait(_ id: String) async {
        if let load = removePostPages(withIDs: [id]) {
            await load.value
        }
    }

    // MARK: - コメントの件数（sky-gaze 6.3）

    /// コメントを送れた・消せたときに、並べた投稿の写しのコメント数を増減する（要件 8.3）
    ///
    /// 知らせの元は、コメントのシートの `CommentViewModel.onCountChanged`（送れたら +1・消せたら −1。失敗では来ない）。
    /// 重ね表示のボタンは `post.commentsCount` を出すので、写しを変えれば件数が変わる（写しは @Published なので画面へ届く）。
    /// - 0 未満にはしない（決まりは `SkyGazeCommentCount` の 1 か所）
    /// - 並べていない ID（並びから抜けた・新しい順番に替わった）なら何もしない
    /// - 並びを読み直したら（新しい順番・詳細画面の後の読み直し）、サーバーの値に戻る
    ///
    /// 今のページではなく、投稿の ID で引く（シートを閉じた後に届いた知らせも、元の投稿へ入れるため）。
    /// - Parameters:
    ///   - postID: コメントを送った・消した投稿の ID
    ///   - delta: 増減（+1 か −1）
    func applyCommentCountChange(postID: String, delta: Int) {
        guard var post = postsByID[postID] else { return }
        let newCount = SkyGazeCommentCount.applying(delta, to: post.commentsCount)
        // 変わらないとき（0 のまま −1 など）は書かない（画面を無駄に描き直さないため）
        guard newCount != post.commentsCount else { return }
        post.commentsCount = newCount
        postsByID[postID] = post
    }

    // MARK: - 読み込みの中身（private）

    /// 新しい順番を作り、並びと状態を空に戻して、最初から読む
    private func startRound() async {
        feed = makeFeed(firestoreService)
        // 前の順番の並び・位置・印を捨てる。古い順番の読み込みが走っていても、
        // その結果は世代で捨てられ、印にも触らない（下の startLoadTask の中の beginLoad で、新しい読み込みの印を立て直す）
        postsByID = [:]
        pages = []
        currentPage = nil
        phase = .loading
        isLoadingMore = false
        isFetching = false
        loadMoreError = nil
        adList?.startRound()
        // ブロックの一覧は順番ごとに読み直す（知らせで受けた人は残す）
        listedBlockedUserIds = nil
        // プロフィールを読めなかった人は、新しい順番でもう一度だけ読む（読めた人・読んでいる途中の人はそのまま）
        authorsFailedInRound = []
        guard let load = startLoadTask() else { return }
        await load.value
    }

    /// 読み込みを 1 本始め、VM の中の Task で走らせる ⭐️（読み込みを始める口はここ 1 つ）
    ///
    /// 呼び手の取り消しは読み込みに伝わらない。読み込みは、呼び手の Task の中でなく、ここで作る Task の中で走るため
    /// （`Task { }` は呼び手の取り消しを引き継がない）。呼び手は返した Task を `await load.value` で待つだけで、
    /// 呼び手が取り消されても、読み込みは最後まで走って結果を並びに反映する。
    /// こうしているのは、画面が `.task` から `loadIfNeeded` などを呼ぶため。呼び手の中で読むと、
    /// 再試行の待ち（`Task.sleep`）の間に別のタブへ移っただけで取り消し（`CancellationError`）が読み込みに届き、
    /// 失敗の画面になる。しかも `loadIfNeeded` は 2 回目から読まないので、戻っても失敗の画面が残ってしまう。
    ///
    /// 印と世代は `beginLoad()` で同期で立ててから Task を作る（async にしないのはこのため）。
    /// 呼び手は、始めてよいかのほかの条件を全部見た後にここを呼ぶ（`beginLoad()` が印を立ててしまうため）。
    /// - Returns: 始めた読み込み。読み込み中・まだ順番が無いなら nil
    private func startLoadTask() -> Task<Void, Never>? {
        guard let run = beginLoad() else { return nil }
        return Task { await self.readBatches(run) }
    }

    /// 読み込みを 1 本始める（同期の部分）。読み込み中なら始めない（呼ぶのは `startLoadTask()` だけ）
    ///
    /// 印（`isFetching`・`isLoadingMore`）はここで同期で立てる。
    /// Task を作ってから（Task の中で）立てると、Task が走るまでの間に次の `pageDidSettle` が来て 2 本目を始めてしまうため。
    /// - Returns: 始めた読み込みの材料。読み込み中・まだ順番が無いなら nil
    private func beginLoad() -> LoadRun? {
        guard let feed, !isFetching else { return nil }
        generation += 1
        isFetching = true
        // 投稿を出している間の読み込みは「続きの読み込み」（最初の読み込みは phase の .loading で表す）
        if isShowingPosts {
            isLoadingMore = true
        }
        return LoadRun(feed: feed, generation: generation)
    }

    /// 読み込みの輪 ⭐️（`loadNextBatch` を呼ぶのはここだけ）
    ///
    /// 1 回読むごとに、世代を確かめてから並びに反映する。その後、次の 2 つのどちらかなら、そのまま続けて読む。
    /// - 今のページの後ろに進めるページが 1 枚も無く、まだ続きがある
    ///   （最初の読み込みでまだ何も無い・投稿が 1 件だけ返った・最後の投稿で読み込みを待っていた・「空＋続きあり」が返った）。
    ///   利用者が先へ動けず、次に読むきっかけ（ページが止まる）が生まれないため
    /// - 続きのやり直しで、`.loadFailed` を置き換える中身がまだ手に入っていない（「空＋続きあり」が返った）
    ///
    /// 後ろに 1 枚でもあれば止める（残りが 5 枚を切っていても）。次にページが止まったときの判断に任せる。
    /// 判断には await から戻った後の `currentPage` を使う（読み込み中に利用者が進んだ位置で決める）。
    ///
    /// 印（`isFetching`・`isLoadingMore`）は、世代を確かめた後にだけ下ろす（defer は使わない）。
    /// 古い読み込みの後始末で、後から始めた新しい読み込みの印を消さないため。
    ///
    /// 今の順番のブロックの一覧がまだ無ければ（順番を作った直後・一覧の失敗からのやり直し）、投稿より先に読む。
    /// 一覧の読み込みもこの輪の中なので、読み込み中の印と世代の約束がそのまま効く。
    /// - Parameter run: 始めた読み込みの材料
    private func readBatches(_ run: LoadRun) async {
        if listedBlockedUserIds == nil {
            guard await loadBlockedUserIds(for: run) else { return }
        }
        while true {
            let batch: SkyGazeFeed.Batch
            do {
                batch = try await run.feed.loadNextBatch { canShow($0) }
            } catch {
                // 後から別の読み込み（新しい順番・やり直し）が始まっていたら、この失敗は画面に出さない（印も触らない）。
                // ただし失敗そのものは握りつぶさず、捨てたものと分かる場所の名前でログに残す
                guard run.generation == generation else {
                    ErrorHandler.logError(error, context: "SkyGazeViewModel.supersededLoad", userId: viewerId)
                    return
                }
                endLoad()
                handleLoadFailure(error)
                return
            }
            // 後から別の読み込みが始まっていたら、この結果は捨てる（印も触らない）
            guard run.generation == generation else { return }

            apply(batch)

            guard needsToKeepReading(hasMore: batch.hasMore) else { break }
            // 最初の投稿を出した後も続けて読むなら、ここからは「続きの読み込み」
            if isShowingPosts {
                isLoadingMore = true
            }
        }
        endLoad()
    }

    /// 今の順番のブロックの一覧を読む（`readBatches` の最初に、まだ読めていないときだけ）
    ///
    /// ゲストは読まずに空（一覧を持たない）。読み取りは投稿と同じく `RetryableOperation.executeIfRetryable` で包む。
    /// 一覧はサーバーからだけ読む（`fetchBlockedUserIdsFromServer`）。取得元を指定しない `fetchBlockedUserIds` だと、
    /// 圏外では端末の古い写しが成功として返り、それを今の順番の一覧に確定してしまう。
    /// 一覧が確定すると retry でも読み直さないので、電波が戻っても、ほかの端末でブロックした人の投稿が出てしまうため。
    /// 失敗を空の一覧に落とさない（ブロックした人の投稿を出してしまうため。GalleryViewModel の形はまねしない）。
    /// `.failed` にして投稿は読まない。retry では、一覧がまだ無いので一覧から読み直す。
    /// - Parameter run: 始めた読み込みの材料（世代を確かめる）
    /// - Returns: 一覧がそろって投稿へ進んでよければ true。失敗した・後から別の読み込みが始まっていたら false
    private func loadBlockedUserIds(for run: LoadRun) async -> Bool {
        guard let viewerId else {
            listedBlockedUserIds = []
            return true
        }
        let service = firestoreService
        do {
            let ids = try await RetryableOperation.executeIfRetryable(
                operation: { try await service.fetchBlockedUserIdsFromServer(userId: viewerId) },
                operationName: "SkyGazeViewModel.fetchBlockedUserIdsFromServer"
            )
            // 後から別の読み込み（新しい順番）が始まっていたら、この一覧は捨てる（新しい順番は自分で読む）
            guard run.generation == generation else { return false }
            listedBlockedUserIds = Set(ids)
            return true
        } catch {
            // 後から別の読み込みが始まっていたら画面には出さない（印も触らない）。失敗そのものはログに残す
            guard run.generation == generation else {
                ErrorHandler.logError(error, context: "SkyGazeViewModel.supersededLoad", userId: viewerId)
                return false
            }
            ErrorHandler.logError(error, context: "SkyGazeViewModel.fetchBlockedUserIdsFromServer", userId: viewerId)
            endLoad()
            phase = .failed(error)
            return false
        }
    }

    /// 読み込みの印を下ろす（世代を確かめた後にだけ呼ぶ）
    private func endLoad() {
        isFetching = false
        isLoadingMore = false
    }

    /// この投稿を流してよいか（流す・流さないの判定は、ここ 1 か所に集める）
    ///
    /// ブロックした人（今の順番で読んだ一覧の人と、知らせで受けた人）の投稿は流さない。
    /// 呼ばれた時点の集合で決める（読み込みの途中で受けた知らせも、後から届いた投稿の判定に効かせるため）。
    /// - Parameter post: 読んだ投稿
    /// - Returns: 流してよいなら true
    private func canShow(_ post: Post) -> Bool {
        if blockedByNotification.contains(post.userId) {
            return false
        }
        if let listedBlockedUserIds, listedBlockedUserIds.contains(post.userId) {
            return false
        }
        return true
    }

    /// 読めたまとまりを並びに反映する
    ///
    /// - 「空＋続きあり」（流せる投稿が無いページが続いて、読む上限で止まった）なら、並びも状態も変えない。
    ///   これを 0 件や 1 巡と取り違えない（続けて読むかは `readBatches` が決める）
    /// - 続きが無ければ、末尾に `.finished` を 1 つ足す（最初の読み込みで 1 巡し終わったときも）
    /// - まだ 1 枚も出していないとき: 投稿があれば並べて `.ready`・先頭の投稿を今のページにする。
    ///   投稿が無いまま 1 巡したら `.empty`（並びは空のまま）
    /// - 投稿を出しているとき: 末尾に足す（末尾の `.loadFailed` は置き換える）
    /// - 並びに足した投稿について、撮った人と、いいね・お気に入りの状態を読み始める（待たない）
    /// - Parameter batch: 読めたまとまり
    private func apply(_ batch: SkyGazeFeed.Batch) {
        var newPages: [SkyGazePage] = []
        for post in batch.posts {
            postsByID[post.id] = post
            newPages.append(.post(post.id))
        }
        if !batch.hasMore {
            newPages.append(.finished)
        }
        guard !newPages.isEmpty else { return }

        if isShowingPosts {
            appendAfterLoadedPages(newPages)
        } else if batch.posts.isEmpty {
            // 1 枚も出さないまま 1 巡した＝出せる公開の投稿が 0 件（並びは空のまま。要件どおり .finished も置かない）
            phase = .empty
        } else {
            pages = newPages
            currentPage = newPages.first
            phase = .ready
        }
        updateAds()
        // 撮った人・いいね・お気に入りを読み始めるきっかけは、並びに反映するここ 1 か所だけ
        startReadingExtras(for: batch.posts)
    }

    /// 投稿を出しているときに、並びの末尾へ新しいページを足す
    ///
    /// 末尾が `.loadFailed`（続きのやり直しが成功した）なら、それを外して新しいページに置き換える。
    /// そのとき今のページが `.loadFailed` だったら、置き換わった最初のページへ移す（消えたページに居続けないため）。
    /// 並びを先に変えてから今のページを変える（今のページが並びに無い瞬間を作らないため）。
    /// - Parameter newPages: 足すページ（空でない）
    private func appendAfterLoadedPages(_ newPages: [SkyGazePage]) {
        let wasOnLoadFailed = currentPage == .loadFailed
        var updated = pages
        if updated.last == .loadFailed {
            updated.removeLast()
            loadMoreError = nil
        }
        updated.append(contentsOf: newPages)
        adList?.pagesWillChange(from: pages, to: updated)
        pages = updated
        if wasOnLoadFailed {
            currentPage = newPages.first
        }
    }

    /// 読み込みが失敗したとき（世代を確かめた後にだけ呼ぶ）
    ///
    /// - まだ 1 枚も出していない: `.failed`（投稿は出さない。要件 12.3）
    /// - 投稿を出している: 読めている投稿と位置はそのまま、末尾に `.loadFailed` を 1 つだけ（要件 12.4）。
    ///   続きのやり直しの失敗では、もう末尾にあるので足さない
    /// - Parameter error: 読み取りのエラー
    private func handleLoadFailure(_ error: Error) {
        // 失敗は握りつぶさずに残す（最初と続きで場所を分け、どちらで落ちたかを見分けられるようにする）
        let context = isShowingPosts ? "SkyGazeViewModel.loadMore" : "SkyGazeViewModel.loadFirst"
        ErrorHandler.logError(error, context: context, userId: viewerId)

        if isShowingPosts {
            // 元のエラーは、やり直しの失敗でも新しいものに替えて持つ（投稿が全部抜けたときの .failed に使う）
            loadMoreError = error
            if pages.last != .loadFailed {
                pages.append(.loadFailed)
            }
        } else {
            phase = .failed(error)
        }
    }

    // MARK: - 撮った人と、いいね・お気に入り（private）

    /// 並びに足した投稿について、撮った人と、いいね・お気に入りの状態を読み始める ⭐️
    ///
    /// きっかけはここ 1 か所（並びに反映する `apply` の最後から呼ぶ）。
    /// どちらも Task を起こすだけで待たない。投稿の読み込み（`.ready` になる・`isLoadingMore` を下ろす・次の読み足し）を、
    /// プロフィールやいいねの読み取りで待たせないため。撮った人といいねは別々の Task なので、互いも待たない。
    /// ゲストは読まない（撮った人もいいねも、ログインしている人にだけ出すため）。
    /// - Parameter addedPosts: 今回並びに足した投稿（ブロックした人の投稿は、ここへ来る前に `canShow` で弾かれている）
    private func startReadingExtras(for addedPosts: [Post]) {
        guard viewerId != nil, !addedPosts.isEmpty else { return }
        loadAuthors(of: addedPosts)
        if let checkReactions {
            // 足した分の投稿だけを渡す（全部の投稿を渡し直さない）
            Task { await checkReactions(addedPosts) }
        }
    }

    /// まだ読んでいない撮った人のプロフィールを、人ごとに 1 回だけ読み始める
    ///
    /// 読めた人・読んでいる途中の人・今の順番で読めなかった人は読まない。同じまとまりに同じ人が何枚あっても 1 回。
    /// 読んでいる途中の印は、Task を起こす前（await の前）に付ける。Task の中で付けると、
    /// 印が付く前に次のまとまりが来たとき、同じ人を重ねて読んでしまうため。
    /// 人ごとに別の Task で読む（並列。1 人の失敗や遅れで、ほかの人を待たせない）。
    /// - Parameter posts: 今回並びに足した投稿
    private func loadAuthors(of posts: [Post]) {
        var seen: Set<String> = []
        // 最初に出た順のまま、同じまとまりの中の重なりと、読まなくてよい人を除く
        let userIds = posts.map(\.userId).filter { userId in
            seen.insert(userId).inserted
                && authorsByUserId[userId] == nil
                && !authorsBeingLoaded.contains(userId)
                && !authorsFailedInRound.contains(userId)
        }
        for userId in userIds {
            authorsBeingLoaded.insert(userId)
            Task { await self.loadAuthor(userId: userId) }
        }
    }

    /// 撮った人 1 人のプロフィールを読む
    ///
    /// 結果は人の uid で持つので、読んでいる間に新しい順番に替わっても捨てない（同じ人なら新しい順番でも使える）。
    /// 読めなかったらログに残し、今の順番の間は読み直さない（try? で握りつぶさない）。
    /// - Parameter userId: 撮った人の uid
    private func loadAuthor(userId: String) async {
        do {
            authorsByUserId[userId] = try await firestoreService.fetchPublicProfile(userId: userId)
        } catch {
            // ログの形は GalleryViewModel.fetchAuthorsForCurrentPosts と同じ。
            // ⚠️ logError の `userId:` は Crashlytics の利用者 ID になるので、撮った人の ID は渡さず context に入れる
            ErrorHandler.logError(error, context: "SkyGazeViewModel.loadAuthor authorId=\(userId)")
            authorsFailedInRound.insert(userId)
        }
        authorsBeingLoaded.remove(userId)
    }

    // MARK: - 抜く（private）

    /// 投稿のページを抜く（ブロック・読み直しで出せなくなった投稿。抜き方はここ 1 か所）
    ///
    /// - 今のページが抜けたら、元の位置の次に残るページ（`.finished`・`.loadFailed` も含む）へ、無ければ前へ移す。
    ///   今のページが残るなら位置はそのまま。広告カードへは移さない（要件 15 の 34）
    /// - 投稿が 1 枚も残らなければ、状態を決め直す（`resetAfterAllPostsRemoved`）
    /// - 抜いた後、今のページの後ろに進めるページが無く、まだ続きがあるなら読み足す。
    ///   読み込み中なら重ねない（走っている読み込みが終わったときに、`readBatches` が同じ規則で続けるかを決める）。
    ///   末尾が自動では読み足さない形（`.finished`・`.loadFailed`。`isTailOpenForAutoLoad` の説明）なら読まない
    /// - Parameter ids: 抜く投稿の ID（並びに無い ID は無視する）
    /// - Returns: 抜いた後に読み込みを始めたら、その読み込み。始めなければ nil
    @discardableResult
    private func removePostPages(withIDs ids: Set<String>) -> Task<Void, Never>? {
        let isRemoved: (SkyGazePage) -> Bool = { page in
            guard case let .post(id) = page else { return false }
            return ids.contains(id)
        }
        let oldPages = pages
        guard oldPages.contains(where: isRemoved) else { return nil }
        let remaining = oldPages.filter { !isRemoved($0) }
        for id in ids {
            postsByID[id] = nil
        }
        // 記録の「すぐ前の投稿」は、抜く前の並びを見て移す（抜いた後では、元の場所が分からないため）
        adList?.postsWillBeRemoved(ids, from: oldPages)

        guard remaining.contains(where: Self.isPostPage) else {
            return resetAfterAllPostsRemoved(lastPage: oldPages.last)
        }

        // 今のページが抜けたら、元の位置の次に残るページへ。無ければ前に残るページへ（投稿が残るので、どちらかはある）
        if let current = currentPage, isRemoved(current), let index = oldPages.firstIndex(of: current) {
            let next = oldPages[(index + 1)...].first { !isRemoved($0) && !Self.isAdPage($0) }
            let previous = oldPages[..<index].last { !isRemoved($0) && !Self.isAdPage($0) }
            // 移る先は抜く前と後のどちらの並びにもあるので、今のページを先に変える（今のページが並びに無い瞬間を作らない）
            currentPage = next ?? previous
        }
        adList?.pagesWillChange(from: oldPages, to: remaining)
        pages = remaining
        updateAds()

        guard !hasPageToAdvance, isTailOpenForAutoLoad else { return nil }
        return startLoadTask()
    }

    /// 抜いた結果、投稿が 1 枚も残らなかったときに状態を決め直す
    ///
    /// 広告カードも並びから外す（記録の扱いは `SkyGazeAdList.pagesWillBeEmptied`）。
    /// 並びは空・今のページは nil にしてから、次の順に決める。
    /// 1. 読み込みが走っている（続きのやり直しの途中を含む）: `.loading` に戻し、その読み込みの結果に任せる
    ///    （最初の読み込みと同じく、読めた投稿を並べ直す。失敗なら `.failed`）
    /// 2. 1 巡し終わっていた: `.empty`（`.finished` も外す）
    /// 3. 末尾が `.loadFailed` だった（その元のエラーを持っている）: 投稿 0 枚の `.ready` にせず、そのエラーで `.failed`。
    ///    自動では読み直さず、retry で続きから読む（`.loadFailed` の決まりと同じ）
    /// 4. まだ続きがある: `.loading` に戻して読む（失敗は `.failed`。retry で直る）
    /// - Parameter lastPage: 抜く前の並びの末尾
    /// - Returns: 読み込みを始めたら、その読み込み。始めなければ nil
    private func resetAfterAllPostsRemoved(lastPage: SkyGazePage?) -> Task<Void, Never>? {
        let failure = loadMoreError
        loadMoreError = nil
        adList?.pagesWillBeEmptied(pages, currentPage: currentPage)
        currentPage = nil
        pages = []

        if isFetching {
            phase = .loading
            isLoadingMore = false
            return nil
        }
        if lastPage == .finished {
            phase = .empty
            return nil
        }
        if let failure {
            phase = .failed(failure)
            return nil
        }
        // 先に .loading にしてから始める（beginLoad は phase を見て isLoadingMore を決める。
        // 投稿 0 枚からの読み込みは、isLoadingMore を立てず、最初の読み込みと同じ見せ方にするため）
        phase = .loading
        return startLoadTask()
    }

    // MARK: - 広告カード（private）

    /// 並びの広告カードを直し、要るなら次の広告を頼む ⭐️
    ///
    /// 呼ぶのは、ページが止まった・広告が届いた・まとまりを足した・投稿を抜いた・
    /// 画面に戻ったか止めるフラグが変わった（`refreshAds`）ときだけ。
    /// - Parameter isReturning: 別のタブ・ほかのアプリから戻ったときか
    private func updateAds(isReturning: Bool = false) {
        guard let adList, isShowingPosts, let currentPage else { return }
        let updated = adList.updatedPages(pages, currentPage: currentPage, isReturning: isReturning)
        // 変わらないときは書かない（画面を無駄に描き直さないため）
        if updated != pages {
            pages = updated
        }
        adList.requestIfNeeded(in: pages, currentPage: currentPage)
    }

    // MARK: - ブロックの知らせ（private）

    /// 投稿の詳細などでのブロック（`.userBlocked` の知らせ）を購読する ☁️
    ///
    /// 形は `DailyPickViewModel.setupUserBlockedObserver` と同じ。購読する先は注入された通知センター。
    private func setupUserBlockedObserver() {
        userBlockedObserver = notificationCenter.addObserver(
            forName: .userBlocked,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let userId = notification.userInfo?[Notification.blockedUserIdKey] as? String,
                  !userId.isEmpty else { return }
            Task { @MainActor in
                self?.handleUserBlocked(userId)
            }
        }
    }

    // MARK: - 判定（private）

    /// 投稿のページか（状態を読まない純粋な判定なので、MainActor に縛らない）
    private nonisolated static func isPostPage(_ page: SkyGazePage) -> Bool {
        if case .post = page {
            return true
        }
        return false
    }

    /// 広告カードのページか
    private nonisolated static func isAdPage(_ page: SkyGazePage) -> Bool {
        if case .ad = page {
            return true
        }
        return false
    }

    /// 読み直しの結果を反映してよいか（同じ順番のまま、その投稿がまだ並んでいる）
    /// - Parameters:
    ///   - id: 読み直した投稿の ID
    ///   - roundFeed: 読み直しを始めたときの順番
    private func isStillShowing(_ id: String, in roundFeed: SkyGazeFeed?) -> Bool {
        feed === roundFeed && pages.contains(.post(id))
    }

    /// 投稿を出しているか（`phase` が `.ready`）
    private var isShowingPosts: Bool {
        if case .ready = phase {
            return true
        }
        return false
    }

    /// 今のページより後ろのページ（今のページが無ければ並び全部）
    private var pagesAfterCurrent: ArraySlice<SkyGazePage> {
        guard let currentPage, let index = pages.firstIndex(of: currentPage) else {
            return pages[...]
        }
        return pages[(index + 1)...]
    }

    /// 今のページより後ろに、広告カードのほかに進めるページがあるか
    ///
    /// 広告カードだけが残っていても「進める」とみなさない（広告が、続きの読み込みを止めないため）。
    private var hasPageToAdvance: Bool {
        pagesAfterCurrent.contains { !Self.isAdPage($0) }
    }

    /// 並びの末尾が、自動で読み足してよい形か（末尾が `.finished` でも `.loadFailed` でもない）
    ///
    /// 自動の読み足し（ページが止まったとき・抜いた後）は、どちらもここで末尾を見る（決まりを 1 か所に集める）。
    /// - 1 巡した後（`.finished`）は読まない（もう読むものが無い）
    /// - 続きを読めなかった後（`.loadFailed`）は読まない。続きの失敗は、やり直すボタン（`retryLoadMore`）だけで読み直す
    ///   （止まるたび・抜くたびに自動で読み直すと、電波の無い所で払うたびに通信が走るため）
    ///
    /// 並びが空（末尾が無い）なら true。
    /// ⚠️ 読み込みを続けるかの判定（`needsToKeepReading`）の `.loadFailed` は意味が違う（やり直しの途中で続けて読む）ので、ここは使わない。
    private var isTailOpenForAutoLoad: Bool {
        pages.last != .finished && pages.last != .loadFailed
    }

    /// ページが止まったときに読み足すか
    ///
    /// 末尾が自動では読み足さない形（`isTailOpenForAutoLoad` の説明）なら読まない。
    /// 数えるのは、今のページより後ろの投稿だけ（広告カードは数えない＝広告があっても、読み足しの始まる場所は同じ。要件 15 の 33）。
    /// 読み込み中かどうかは `beginLoad` が見る。
    private var shouldLoadMoreOnSettle: Bool {
        guard isShowingPosts else { return false }
        guard isTailOpenForAutoLoad else { return false }
        return pagesAfterCurrent.filter(Self.isPostPage).count < Self.loadMoreThreshold
    }

    /// 1 回読んだ後に、そのまま続けて読むか（`readBatches` の説明を参照）
    /// - Parameter hasMore: 読んだまとまりの「続きあり」
    private func needsToKeepReading(hasMore: Bool) -> Bool {
        guard hasMore else { return false }
        // 続きのやり直しが「空＋続きあり」で戻った（.loadFailed を置き換える中身がまだ無い）
        if pages.last == .loadFailed {
            return true
        }
        return !hasPageToAdvance
    }
}
