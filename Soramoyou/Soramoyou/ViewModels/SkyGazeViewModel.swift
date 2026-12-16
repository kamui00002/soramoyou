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

import Foundation

// MARK: - ページ

/// 「空を仰ぐ」の 1 ページの正体 ⭐️
///
/// ページ送りは、ページを番号でなくこの値で持つ（読み足しやブロックで番号がずれるため。design.md「縦のページ送り」の 1）。
enum SkyGazePage: Hashable {
    /// 投稿（中身は投稿の ID。投稿そのものは `SkyGazeViewModel.post(for:)` で引く）
    case post(String)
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

    /// Firestore サービス（順番を作るときに渡す。試験では偽物を渡す）
    private let firestoreService: FirestoreServiceProtocol
    /// 新しい順番（SkyGazeFeed）を作る（試験では始まりの位置・並べ替え・件数を固定したものを作る）
    private let makeFeed: @MainActor (FirestoreServiceProtocol) -> SkyGazeFeed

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
    private var postsByID: [String: Post] = [:]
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
    ///   - makeFeed: 新しい順番を作る。新しい順番のたびに呼ぶ。nil なら本番用（ランダムな位置・ランダムな並べ替え・20 件）
    init(
        firestoreService: FirestoreServiceProtocol = FirestoreService(),
        // nil の既定値にしているのは、`SkyGazeFeed`（MainActor の型）を作る式を既定値に書くと
        // 既定値が MainActor の外で評価される扱いになり、警告になりうるため（DailyPickViewModel と同じ形）。本体の中で解決する
        makeFeed: (@MainActor (FirestoreServiceProtocol) -> SkyGazeFeed)? = nil
    ) {
        self.firestoreService = firestoreService
        self.makeFeed = makeFeed ?? { SkyGazeFeed(firestoreService: $0) }
    }

    // MARK: - 投稿を引く

    /// ページの投稿を引く
    /// - Parameter page: ページ
    /// - Returns: 投稿。投稿のページでない・並べていない ID なら nil
    func post(for page: SkyGazePage) -> Post? {
        guard case let .post(id) = page else { return nil }
        return postsByID[id]
    }

    // MARK: - 画面から呼ぶ口

    /// 画面を開いたときに呼ぶ。初めてのときだけ読む
    ///
    /// 2 回目からは、並びも位置も変えず、通信もしない（別のタブから戻っても続きから見るため。要件 5.5）。
    /// 最初の読み込みに失敗した後でも読み直さない（やり直しは `retry()` のボタンだけ）。
    /// 「初めて」の印（`feed`）は最初の await の前に立つので、読み込み中に重ねて呼ばれても 2 本目は始まらない。
    /// - Parameter viewerId: 見ている人の uid（ゲストは nil）
    func loadIfNeeded(viewerId: String?) async {
        guard feed == nil else { return }
        self.viewerId = viewerId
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

        guard shouldLoadMoreOnSettle, let run = beginLoad() else { return nil }
        return Task { await self.readBatches(run) }
    }

    /// 最初の読み込みの失敗（`phase == .failed`）からやり直す
    ///
    /// 同じ順番の続きから読み直す（`SkyGazeFeed` は失敗したページの手前で止まっているので、抜けも重なりも出ない）。
    /// まだ 1 枚も見せていないので、順番を作り直す理由が無い。
    func retry() async {
        guard case .failed = phase, let run = beginLoad() else { return }
        phase = .loading
        await readBatches(run)
    }

    /// 続きの失敗（並びの末尾の `.loadFailed`）からやり直す
    ///
    /// やり直しの間は `.loadFailed` を残したまま `isLoadingMore` を true にする。
    /// 成功したら `.loadFailed` を新しい投稿（か `.finished`）に置き換え、失敗したら `.loadFailed` のまま。
    func retryLoadMore() async {
        guard pages.last == .loadFailed, let run = beginLoad() else { return }
        await readBatches(run)
    }

    /// 1 巡した後の「新しい順番で見る」。新しい順番を作って最初から読む
    ///
    /// 古い順番の読み込みが走っていても待たない（世代を進めるので、古い結果は成功も失敗も捨てられる）。
    /// まだ一度も読んでいなければ何もしない（見ている人を覚える `loadIfNeeded` を飛ばさないため）。
    func startNewRound() async {
        guard feed != nil else { return }
        await startRound()
    }

    // MARK: - 読み込みの中身（private）

    /// 新しい順番を作り、並びと状態を空に戻して、最初から読む
    private func startRound() async {
        feed = makeFeed(firestoreService)
        // 前の順番の並び・位置・印を捨てる。古い順番の読み込みが走っていても、
        // その結果は世代で捨てられ、印にも触らない（下の beginLoad で新しい読み込みの印を立て直す）
        postsByID = [:]
        pages = []
        currentPage = nil
        phase = .loading
        isLoadingMore = false
        isFetching = false
        guard let run = beginLoad() else { return }
        await readBatches(run)
    }

    /// 読み込みを 1 本始める（同期の部分）。読み込み中なら始めない
    ///
    /// 印（`isFetching`・`isLoadingMore`）はここで同期で立てる。
    /// `pageDidSettle` が Task を作ってから立てると、Task が走るまでの間に次の `pageDidSettle` が来て 2 本目を始めてしまうため。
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
    /// - Parameter run: 始めた読み込みの材料
    private func readBatches(_ run: LoadRun) async {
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

    /// 読み込みの印を下ろす（世代を確かめた後にだけ呼ぶ）
    private func endLoad() {
        isFetching = false
        isLoadingMore = false
    }

    /// この投稿を流してよいか（流す・流さないの判定は、ここ 1 か所に集める）
    ///
    /// 今は全部流す。弾く条件（ブロックした人の投稿など）を足すときは、ここに足す。
    /// - Parameter post: 読んだ投稿
    /// - Returns: 流してよいなら true
    private func canShow(_ post: Post) -> Bool {
        true
    }

    /// 読めたまとまりを並びに反映する
    ///
    /// - 「空＋続きあり」（流せる投稿が無いページが続いて、読む上限で止まった）なら、並びも状態も変えない。
    ///   これを 0 件や 1 巡と取り違えない（続けて読むかは `readBatches` が決める）
    /// - 続きが無ければ、末尾に `.finished` を 1 つ足す（最初の読み込みで 1 巡し終わったときも）
    /// - まだ 1 枚も出していないとき: 投稿があれば並べて `.ready`・先頭の投稿を今のページにする。
    ///   投稿が無いまま 1 巡したら `.empty`（並びは空のまま）
    /// - 投稿を出しているとき: 末尾に足す（末尾の `.loadFailed` は置き換える）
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
        }
        updated.append(contentsOf: newPages)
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
            if pages.last != .loadFailed {
                pages.append(.loadFailed)
            }
        } else {
            phase = .failed(error)
        }
    }

    // MARK: - 判定（private）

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

    /// ページが止まったときに読み足すか
    ///
    /// 1 巡した後（`.finished`）と、続きを読めなかった後（`.loadFailed`）は読まない。
    /// 続きの失敗は、やり直すボタン（`retryLoadMore`）だけで読み直す（止まるたびに自動で読み直すと、
    /// 電波の無い所で払うたびに通信が走るため）。
    /// それ以外のとき、末尾は投稿なので、今のページより後ろのページは全部投稿＝そのまま枚数を数えればよい。
    /// 読み込み中かどうかは `beginLoad` が見る。
    private var shouldLoadMoreOnSettle: Bool {
        guard isShowingPosts else { return false }
        guard pages.last != .finished, pages.last != .loadFailed else { return false }
        return pagesAfterCurrent.count < Self.loadMoreThreshold
    }

    /// 1 回読んだ後に、そのまま続けて読むか（`readBatches` の説明を参照）
    /// - Parameter hasMore: 読んだまとまりの「続きあり」
    private func needsToKeepReading(hasMore: Bool) -> Bool {
        guard hasMore else { return false }
        // 続きのやり直しが「空＋続きあり」で戻った（.loadFailed を置き換える中身がまだ無い）
        if pages.last == .loadFailed {
            return true
        }
        return pagesAfterCurrent.isEmpty
    }
}
