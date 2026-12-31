//
//  SkyGazeFeed.swift
//  Soramoyou
//
//  「空を仰ぐ」で、公開の投稿をランダムな位置から 1 巡読む部品 ⭐️
//

import FirebaseFirestore
import Foundation

/// 「空を仰ぐ」で、公開の投稿をランダムな位置から 1 巡読む部品 ⭐️
///
/// 投稿の ID は `UUID().uuidString` で作っていて、ID の順番は投稿の時刻と関係がない。
/// そこで始まりの位置 `startID` を決めて、次の順に読む（sky-gaze の design.md「読み方」）。
///
/// ```
/// 前半: ID の順に startID 以上を、終わりまで
/// 後半: ID の順に先頭から startID 未満を、終わりまで
/// ```
///
/// 前半と後半は重ならないので、1 巡する前に同じ投稿は出ない。念のため、返した ID も覚えて弾く。
///
/// この部品は画面の状態を持たず、**読む順番だけ**を受け持つ（並び・今の位置・状態は呼び手の ViewModel が持つ）。
///
/// - Important: `loadNextBatch(isIncluded:)` を**同時に 2 回呼ばないこと**（呼び手が防ぐ約束）。
///   読んでいる途中（`await` の間）にもう 1 回呼ばれると、同じカーソルで同じページを 2 回読み、
///   後から終わった方がカーソルを上書きしてしまう。呼び手は「読み込み中なら呼ばない」で防ぐ。
@MainActor
final class SkyGazeFeed {
    // MARK: - Types

    /// 1 回の読み込みで返すまとまり
    struct Batch {
        /// 流してよい投稿（1 ページの中だけで並べ替え済み）
        let posts: [Post]
        /// 続きがあるか（false なら 1 巡した）
        ///
        /// `posts` が空でも true のことがある（流せる投稿が無いページが続いて、読む上限で止まったとき）。
        /// そのときは、もう一度呼べば続きから読む。
        let hasMore: Bool
    }

    /// 今どちらの半分を読んでいるか
    private enum Half {
        /// 前半: `startID` 以上を読む
        case first
        /// 後半: 先頭から `startID` 未満を読む
        case second
    }

    // MARK: - Properties

    /// Firestore サービス（試験では偽物を渡す）
    private let firestoreService: FirestoreServiceProtocol
    /// 始まりの位置（前半はこの ID 以上、後半はこの ID 未満）
    private let startID: String
    /// 1 ページの中の並べ替え（試験では固定の並べ替えを渡す）
    private let shuffle: ([Post]) -> [Post]
    /// 1 ページの件数
    private let pageSize: Int

    /// 今読んでいる半分（nil なら 1 巡し終わった）
    private var half: Half? = .first
    /// 今の半分の中で、次に読むページの起点（nil ならその半分の最初のページ）
    private var cursor: DocumentSnapshot?
    /// 1 度返した投稿の ID（二度と返さないため）
    private var returnedIDs: Set<String> = []

    // MARK: - Initialization

    /// 初期化（作っただけでは通信しない）
    /// - Parameters:
    ///   - firestoreService: Firestore サービス（試験では偽物を渡す）
    ///   - startID: 始まりの位置。既定はランダムな UUID（投稿の ID と同じ作り方なので、並びの途中の位置になる）
    ///   - shuffle: 1 ページの中の並べ替え。既定はランダム（位置が近いと毎回同じ隣どうしになるのを避けるため）
    ///   - pageSize: 1 ページの件数（既定 20）
    init(
        firestoreService: FirestoreServiceProtocol,
        startID: String = UUID().uuidString,
        shuffle: @escaping ([Post]) -> [Post] = { $0.shuffled() },
        pageSize: Int = 20
    ) {
        self.firestoreService = firestoreService
        self.startID = startID
        self.shuffle = shuffle
        self.pageSize = pageSize
    }

    // MARK: - Loading

    /// 次のまとまりを読む ⭐️
    ///
    /// 1 ページ読むごとに、流せる投稿（判定を通り、まだ返していないもの）があればそのページの分だけ返す。
    /// 流せる投稿が 0 件のページなら次のページへ読み進め、前半の終わりから後半への切り替えもこの中で続ける。
    /// 1 回の呼び出しで読むのは最大 `PaginatedPostsViewModel.maxPagesPerLoad`（3）ページ（前半・後半の合計）で、
    /// 上限で止まったら空の配列と「続きあり」を返す。1 巡し終わった後に呼ばれたら、読まずに空と「続きなし」を返す。
    /// 上限は、壊れた投稿・ブロックした人の投稿だけのページが続いても読み取りが膨らまないようにするためのもの。
    /// 既存の一覧と同じ理由・同じ数なので、数は `PaginatedPostsViewModel` の 1 か所に集めて、ここでも使う。
    ///
    /// 終わりの判定は `PostPage.isExhausted`（実際に読んだ文書の数）だけで決め、投稿の数では決めない。
    /// 壊れた投稿を飛ばして減ったページでも、満杯まで読めていれば続きがあるため。
    ///
    /// - Important: 同時に 2 回呼ばないこと（型の説明を参照。呼び手が防ぐ約束）。
    /// - Parameter isIncluded: この投稿を流してよいなら true（ブロックした人の投稿を弾く判定は呼び手が持つ）
    /// - Returns: 流してよい投稿と、続きがあるか
    /// - Throws: ページの読み取りに失敗したとき。カーソルは失敗したページの手前のままなので、
    ///   もう一度呼べば失敗したページから読み直せる（それより前に読み進めたページには、流せる投稿が無かった）
    func loadNextBatch(isIncluded: (Post) -> Bool) async throws -> Batch {
        var pagesRead = 0
        while let currentHalf = half {
            // 1 ページ読む。失敗したらここで throw し、half と cursor は読む前のまま残す
            let page = try await readPage(in: currentHalf, after: cursor)
            pagesRead += 1

            // 読めた後にだけ、位置（カーソルと半分）を進める
            advance(from: currentHalf, after: page)

            // 流せる投稿があれば、このページの分だけを並べ替えて返す
            let fresh = takeFreshPosts(from: page.posts, isIncluded: isIncluded)
            if !fresh.isEmpty {
                return Batch(posts: shuffle(fresh), hasMore: half != nil)
            }

            // 流せる投稿が無いページ。1 巡し終わったら下の「続きなし」へ、上限に達したら「続きあり」で止まる
            if half != nil, pagesRead >= PaginatedPostsViewModel.maxPagesPerLoad {
                return Batch(posts: [], hasMore: true)
            }
        }
        return Batch(posts: [], hasMore: false)
    }

    // MARK: - Private Methods

    /// 指定の半分の 1 ページを読む
    ///
    /// 前半は `from: startID`、後半は `before: startID` を渡す。`before` は続きのページでも必ず渡す
    /// （付け忘れると、後半の読みが前半の範囲まで読み進んでしまう）。
    /// `from` は続きのページでも渡すが、カーソルがあるときは読む側（`fetchPublicPostsByID`）が使わない。
    /// - Parameters:
    ///   - target: 読む半分
    ///   - pageCursor: その半分の中の起点（nil ならその半分の最初のページ）
    /// - Returns: 読んだページ
    private func readPage(in target: Half, after pageCursor: DocumentSnapshot?) async throws -> PostPage {
        let from: String?
        let before: String?
        switch target {
        case .first:
            from = startID
            before = nil
        case .second:
            from = nil
            before = startID
        }
        let service = firestoreService
        let limit = pageSize
        // リトライ可能な操作として実行（fetchVisiblePage と同じ）
        return try await RetryableOperation.executeIfRetryable(
            operation: {
                try await service.fetchPublicPostsByID(
                    from: from,
                    before: before,
                    limit: limit,
                    lastDocument: pageCursor
                )
            },
            operationName: "SkyGazeFeed.loadNextBatch"
        )
    }

    /// 読めたページに合わせて、位置（カーソルと半分）を進める
    ///
    /// - 半分の終わり（`isExhausted`）なら次の半分へ移り、カーソルを捨てる
    ///   （前半のカーソルを後半の最初のページに渡すと、後半を読み飛ばしてしまうため）
    /// - 続きがあれば、そのページで実際に読んだ最後の文書をカーソルにする（壊れた投稿を飛ばした分も含めた位置）
    /// - Parameters:
    ///   - currentHalf: 読んだページの半分
    ///   - page: 読めたページ
    private func advance(from currentHalf: Half, after page: PostPage) {
        guard !page.isExhausted else {
            switch currentHalf {
            case .first:
                half = .second
            case .second:
                half = nil
            }
            cursor = nil
            return
        }
        // 続きがあるのに起点が無いことは本来起きない。起きたら位置は変えない（PaginatedPostsViewModel と同じ扱い）
        if let lastDocument = page.lastDocument {
            cursor = lastDocument
        }
    }

    /// 流してよく、まだ返していない投稿だけを取り出し、返したものとして覚える
    /// - Parameters:
    ///   - posts: 読んだページの投稿
    ///   - isIncluded: 流してよいかの判定
    /// - Returns: 今回返す投稿（読んだ順のまま）
    private func takeFreshPosts(from posts: [Post], isIncluded: (Post) -> Bool) -> [Post] {
        var fresh: [Post] = []
        for post in posts {
            // 判定で弾いた投稿は覚えない（返していないので）
            guard isIncluded(post) else { continue }
            // 前に返した ID と、同じページの中で重なった ID は弾く
            guard returnedIDs.insert(post.id).inserted else { continue }
            fresh.append(post)
        }
        return fresh
    }
}
