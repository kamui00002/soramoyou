//
//  SkyGazeAdListTests.swift ⭐️
//  SoramoyouTests
//
//  「空を仰ぐ」の並びに広告カードが入る・外れる動きを確かめる（sky-gaze 10.4・要件 15 の 1〜16・33・34）。
//  広告は偽物（SkyGazeFakeAdSource）で、通信もしない。どこに入れるかの決まりそのものは SkyGazeAdPlanTests。
//  広告を渡さない（既定の）並びが今までと同じことは、SkyGazeViewModelTests がそのまま通ることで確かめる。
//

@testable import Soramoyou
import XCTest

@MainActor
final class SkyGazeAdListTests: XCTestCase {
    // MARK: - 頼む・入れる

    /// 投稿 5 枚目で頼み、読めたら投稿 10 枚の後に入る。1 枚頼んだら、置くまで次を頼まない
    func testFirstAdIsRequestedAtTheFifthPostAndPlacedAfterTen() async throws {
        let env = await makeEnv()
        await env.walk(1 ... 4)
        XCTAssertEqual(env.source.requestCount, 0)
        await env.walk(5 ... 6)
        XCTAssertEqual(env.source.requestCount, 1, "読んでいる途中は重ねて頼まない")
        XCTAssertNil(env.adIndex, "読めるまで、場所だけを取らない")

        let ad = try env.source.deliver()

        XCTAssertEqual(env.viewModel.pages.firstIndex(of: .ad(ad)), 10)
        XCTAssertEqual(env.viewModel.adPlacements.map(\.position), [10])
        XCTAssertEqual(env.viewModel.currentPage, env.page(6), "広告が入っても今のページは動かない")
        XCTAssertEqual(env.source.requestCount, 1)
    }

    /// 2 枚目は投稿 14 枚の後。1 枚目は 3 枚以上後ろになったら並びから外れ、手放す
    func testSecondAdComesFourteenPostsLaterAndTheFirstIsReleased() async throws {
        let env = await makeEnv()
        await env.walk(1 ... 5)
        let first = try env.source.deliver()
        await env.walk(6 ... 10)
        await env.settle(.ad(first))
        await env.walk(11 ... 12)
        XCTAssertTrue(env.viewModel.pages.contains(.ad(first)), "2 枚後ろなら、戻ると同じ広告がある")
        await env.walk(13 ... 13)
        XCTAssertFalse(env.viewModel.pages.contains(.ad(first)))
        XCTAssertEqual(env.source.released, [first])

        await env.walk(14 ... 18)
        XCTAssertEqual(env.source.requestCount, 1)
        await env.walk(19 ... 19)
        XCTAssertEqual(env.source.requestCount, 2)
        let second = try env.source.deliver()

        XCTAssertEqual(env.postBefore(second), env.page(24))
        XCTAssertEqual(env.viewModel.adPlacements.map(\.position), [10, 24])
    }

    /// 並びがもう伸びず、置ける場所も無いなら頼まない
    func testNoRequestWhenTheRoundIsTooShort() async {
        let env = await makeEnv(posts: 8, startID: "post-999")
        XCTAssertEqual(env.viewModel.pages.last, .finished, "前提: 1 巡し終わっている")
        await env.walk(1 ... 8)
        XCTAssertEqual(env.source.requestCount, 0)
    }

    /// 戻って見直している間に読めても、見た空の間には入れない
    func testAdIsNotPlacedBetweenSkiesAlreadySeen() async throws {
        let env = await makeEnv()
        await env.walk(1 ... 15)
        await env.settle(env.page(8))
        let ad = try env.source.deliver()
        XCTAssertEqual(env.postBefore(ad), env.page(15))
    }

    /// 一番先まで見た投稿が抜けても、どこまで見たかを忘れない
    func testFurthestSeenPlaceSurvivesRemovalOfThatPost() async throws {
        let env = await makeEnv(authorByPost: [15: "user-x"])
        await env.walk(1 ... 15)
        await env.settle(env.page(5))
        await env.block("user-x")
        let ad = try env.source.deliver()
        XCTAssertEqual(env.postBefore(ad), env.page(14))
    }

    /// 投稿が抜けて先のページへ移されたら、そこも見た所に数える
    func testPageReachedByRemovalCountsAsSeen() async throws {
        let env = await makeEnv(authorByPost: [15: "user-x"])
        await env.walk(1 ... 15)
        await env.block("user-x")
        XCTAssertEqual(env.viewModel.currentPage, env.page(16), "前提: 次の投稿へ移った")
        await env.settle(env.page(8))
        let ad = try env.source.deliver()
        XCTAssertEqual(env.postBefore(ad), env.page(16))
    }

    /// 続きを読めないページまで見た後に戻り、続きが読めても、見た空の間には入れない
    func testFurthestSeenPlaceSurvivesTheRetryOfLoading() async throws {
        let env = await makeEnv()
        env.fake.failingCallIndexes = [1]
        let gate = SkyGazeCallGate()
        env.fake.gatesByCallIndex[2] = gate
        await env.walk(1 ... 20)
        await env.settle(.loadFailed)
        let retry = Task { await env.viewModel.retryLoadMore() }
        let arrived = await gate.waitForArrival()
        XCTAssertTrue(arrived, "前提: やり直しの途中")
        await env.settle(env.page(8))
        gate.open()
        await retry.value

        let ad = try env.source.deliver()

        XCTAssertEqual(env.postBefore(ad), env.page(20))
    }

    // MARK: - 読み足しと、投稿が抜けたとき

    /// 後ろに広告があっても、読み足しの始まる場所は同じ（投稿だけを数える）
    func testAdIsNotCountedWhenDecidingToLoadMore() async throws {
        let env = await makeEnv(pageSize: 14)
        await env.walk(1 ... 5)
        _ = try env.source.deliver()
        let calls = env.fake.calls.count
        await env.walk(6 ... 9)
        XCTAssertEqual(env.fake.calls.count, calls, "後ろの投稿は 5 枚（ほかに広告が 1 枚）")
        await env.walk(10 ... 10)
        XCTAssertEqual(env.fake.calls.count, calls + 1, "後ろの投稿は 4 枚")
    }

    /// 今の投稿が抜けたら、隣の広告は飛ばして次の投稿へ移る
    func testRemovalSkipsTheAdWhenMovingForward() async throws {
        let env = await makeEnv(authorByPost: [10: "user-x"])
        await env.walk(1 ... 5)
        _ = try env.source.deliver()
        await env.walk(6 ... 10)
        await env.block("user-x")
        XCTAssertEqual(env.viewModel.currentPage, env.page(11))
    }

    /// 次が無く前へ移るときも、広告は飛ばす。広告だけが後ろに残っても、読み込みの終わりを待てる
    func testRemovalSkipsTheAdWhenMovingBackward() async throws {
        let env = await makeEnv(pageSize: 11, authorByPost: [11: "user-x"])
        await env.walk(1 ... 5)
        let ad = try env.source.deliver()
        let gate = SkyGazeCallGate()
        env.fake.gatesByCallIndex[1] = gate
        let load = try XCTUnwrap(env.viewModel.pageDidSettle(env.page(11)))

        env.viewModel.handleUserBlocked("user-x")

        XCTAssertEqual(env.viewModel.currentPage, env.page(10))
        XCTAssertEqual(env.viewModel.pages.last, .ad(ad), "前提: 後ろは広告だけ")
        gate.open()
        await load.value
        XCTAssertTrue(env.viewModel.pages.contains(env.page(12)))
    }

    /// 投稿が抜けて後ろに広告だけが残ったら、続きを読み足す（広告を「次の空」とみなして止まらない）
    func testLoadStartsWhenOnlyAnAdIsLeftBehind() async throws {
        let authors = Dictionary(uniqueKeysWithValues: (6 ... 11).map { ($0, "user-x") })
        let env = await makeEnv(pageSize: 11, authorByPost: authors)
        await env.walk(1 ... 5)
        let ad = try env.source.deliver()
        XCTAssertEqual(env.fake.calls.count, 1, "前提: まだ読み足していない")

        let load = env.viewModel.handleUserBlocked("user-x")

        XCTAssertEqual(env.viewModel.pages.last, .ad(ad), "前提: 後ろは広告だけ（隣なので外せない）")
        XCTAssertNotNil(load)
        await load?.value
        XCTAssertTrue(env.viewModel.pages.contains(env.page(12)))
    }

    /// 後ろが広告だけのとき、続きが「空＋続きあり」で返っても、次の投稿が出るまで読み進める
    func testLoadContinuesPastAnEmptyBatchWhenOnlyAnAdIsBehind() async throws {
        let authors = Dictionary(uniqueKeysWithValues: (6 ... 11).map { ($0, "user-x") })
        // 12〜44 枚目（3 ページ分）が壊れている＝続きの 1 回目は「空＋続きあり」
        let env = await makeEnv(posts: 60, pageSize: 11, authorByPost: authors, brokenPosts: Set(12 ... 44))
        await env.walk(1 ... 5)
        let ad = try env.source.deliver()

        let load = env.viewModel.handleUserBlocked("user-x")
        XCTAssertEqual(env.viewModel.pages.last, .ad(ad), "前提: 後ろは広告だけ")
        await load?.value

        XCTAssertTrue(env.viewModel.pages.contains(env.page(45)))
    }

    /// 投稿が抜けて間が詰まった広告は、同じ広告のまま、正しい場所へ置き直す
    func testAdIsPlacedAgainWhenTheGapBecomesTooShort() async throws {
        let env = await makeEnv(authorByPost: [3: "user-x"])
        await env.walk(1 ... 5)
        let ad = try env.source.deliver()
        XCTAssertEqual(env.postBefore(ad), env.page(10), "前提")

        await env.block("user-x")

        XCTAssertEqual(env.postBefore(ad), env.page(11))
        XCTAssertEqual(env.viewModel.adPlacements.map(\.adID), [ad])
        XCTAssertEqual(env.source.released, [], "使える広告を捨てない")
        XCTAssertEqual(env.source.requestCount, 1)
    }

    /// 通り過ぎた広告のすぐ前の投稿が抜けても、次の広告は早まらない（1 つ前に残る投稿から 14 枚を数える）
    func testNextAdIsNotEarlierWhenThePostBeforeThePassedAdIsRemoved() async throws {
        let env = await makeEnv(authorByPost: [10: "user-x"])
        await env.walk(1 ... 5)
        let first = try env.source.deliver()
        await env.walk(6 ... 10)
        await env.settle(.ad(first))
        await env.walk(11 ... 15)
        XCTAssertEqual(env.source.released, [first], "前提: 1 枚目はもう並びに無い")

        await env.block("user-x")

        await env.walk(16 ... 18)
        XCTAssertEqual(env.source.requestCount, 1, "次の場所まで、まだ 6 枚ある")
        await env.walk(19 ... 19)
        let second = try env.source.deliver()
        XCTAssertEqual(env.postBefore(second), env.page(24), "9 枚目の後の 14 枚は、11〜24 枚目")
    }

    /// 投稿が全部抜けたら広告も外す。同じ巡で通った広告の記録は残り、次は 14 枚の後
    func testRecordRemainsWhenEveryPostIsRemoved() async throws {
        let authors = Dictionary(uniqueKeysWithValues: (1 ... 20).map { ($0, "user-x") })
        let env = await makeEnv(authorByPost: authors)
        await env.walk(1 ... 5)
        let first = try env.source.deliver()
        await env.walk(6 ... 10)
        await env.settle(.ad(first))

        await env.block("user-x")

        XCTAssertEqual(env.viewModel.pages.first, env.page(21), "前提: 続きを読み直した")
        XCTAssertNil(env.adIndex)
        XCTAssertEqual(env.source.released, [first])
        await env.walk(21 ... 29)
        let second = try env.source.deliver()
        XCTAssertEqual(env.postBefore(second), env.page(34))
    }

    /// まだ通っていない広告は、投稿が全部抜けても捨てずに、10 枚の後に使う
    func testUnseenAdIsReusedWhenEveryPostIsRemoved() async throws {
        let authors = Dictionary(uniqueKeysWithValues: (1 ... 20).map { ($0, "user-x") })
        let env = await makeEnv(authorByPost: authors)
        await env.walk(1 ... 5)
        let ad = try env.source.deliver()

        await env.block("user-x")

        XCTAssertEqual(env.source.released, [])
        XCTAssertEqual(env.postBefore(ad), env.page(30))
        XCTAssertEqual(env.source.requestCount, 1)
    }

    // MARK: - 読めない

    /// 読めなかった知らせの中では頼み直さず、投稿を 5 枚進んでから頼む。3 回続いたら、その巡では頼まない
    func testRetryAfterFivePostsAndStopAfterThreeFailures() async throws {
        let env = await makeEnv(posts: 60, startIDs: ["post-000", "post-000"])
        await env.walk(1 ... 5)
        try env.source.fail()
        XCTAssertEqual(env.source.requestCount, 1)
        await env.walk(6 ... 9)
        // 戻って見直した分は「進んだ」に数えない
        await env.walk(6 ... 9)
        XCTAssertEqual(env.source.requestCount, 1)
        await env.walk(10 ... 10)
        XCTAssertEqual(env.source.requestCount, 2)
        try env.source.fail()
        await env.walk(11 ... 15)
        XCTAssertEqual(env.source.requestCount, 3)
        try env.source.fail()
        await env.walk(16 ... 40)
        XCTAssertEqual(env.source.requestCount, 3)

        await env.viewModel.startNewRound()
        await env.walk(1 ... 5)
        XCTAssertEqual(env.source.requestCount, 4, "新しい巡では、また頼む")
    }

    /// 続きのやり直しで、払わずに今のページが先へ移った 1 枚も、「5 枚進んだ」に数える（要件 15 の 14）
    func testPostReachedWithoutSwipingCountsTowardTheRetry() async throws {
        let env = await makeEnv()
        env.fake.failingCallIndexes = [1]
        await env.walk(1 ... 5)
        try env.source.fail()
        await env.walk(6 ... 17)
        XCTAssertEqual(env.source.requestCount, 2, "前提: 2 回目を頼んでいる")
        try env.source.fail()
        await env.walk(18 ... 20)
        await env.settle(.loadFailed)

        await env.viewModel.retryLoadMore()
        XCTAssertEqual(env.viewModel.currentPage, env.page(21), "前提: 払わずに 21 枚目へ移った")
        XCTAssertEqual(env.source.requestCount, 2, "まだ 4 枚")
        await env.walk(22 ... 22)

        XCTAssertEqual(env.source.requestCount, 3)
    }

    /// 前の巡で頼んだ分の失敗を、新しい巡の失敗に数えない
    func testFailureFromThePreviousRoundIsNotCounted() async throws {
        let env = await makeEnv(startIDs: ["post-000", "post-000"])
        await env.walk(1 ... 5)
        await env.viewModel.startNewRound()
        try env.source.fail()
        await env.walk(1 ... 5)
        XCTAssertEqual(env.source.requestCount, 2)
    }

    // MARK: - 間隔

    /// 間隔は巡の途中で変わらず、新しい順番から変わる
    func testSpacingIsFixedDuringARound() async throws {
        let env = await makeEnv(posts: 60, startIDs: ["post-000", "post-000"])
        env.spacing = SkyGazeAdSpacing(payload: ["first_after": 12, "interval": 29])
        await env.walk(1 ... 5)
        let first = try env.source.deliver()
        XCTAssertEqual(env.postBefore(first), env.page(10))

        await env.viewModel.startNewRound()
        await env.walk(1 ... 7)
        let second = try env.source.deliver()
        XCTAssertEqual(env.postBefore(second), env.page(12))
    }

    // MARK: - 古い・止められた

    /// 古い広告は、2 つ以上先なら外して手放し、新しく頼む
    func testStaleAdAheadIsReplaced() async throws {
        let env = await makeEnv()
        await env.walk(1 ... 5)
        let old = try env.source.deliver()
        env.source.staleAdIDs = [old]
        await env.walk(6 ... 6)
        XCTAssertFalse(env.viewModel.pages.contains(.ad(old)))
        XCTAssertEqual(env.source.released, [old])
        XCTAssertEqual(env.source.requestCount, 2)
        let new = try env.source.deliver()
        XCTAssertEqual(env.postBefore(new), env.page(10))
    }

    /// 出してはいけない間は頼まない
    func testNothingIsRequestedWhileStopped() async {
        let env = await makeEnv()
        env.isAllowed = false
        await env.walk(1 ... 20)
        XCTAssertEqual(env.source.requestCount, 0)
        XCTAssertNil(env.adIndex)
    }

    /// 途中で止められたら、離れた広告は外す。隣の広告は、画面に戻ったときだけ外す
    func testStoppingRemovesTheAdWithinTheAllowedRange() async throws {
        let far = await makeEnv()
        await far.walk(1 ... 5)
        let farAd = try far.source.deliver()
        far.isAllowed = false
        far.viewModel.refreshAds(isReturning: false)
        XCTAssertNil(far.adIndex)
        XCTAssertEqual(far.source.released, [farAd])

        let near = await makeEnv()
        await near.walk(1 ... 5)
        let nearAd = try near.source.deliver()
        await near.walk(6 ... 10)
        near.isAllowed = false
        near.viewModel.refreshAds(isReturning: false)
        XCTAssertEqual(near.viewModel.pages.firstIndex(of: .ad(nearAd)), 10)
        near.viewModel.refreshAds(isReturning: true)
        XCTAssertNil(near.adIndex)
        XCTAssertEqual(near.source.released, [nearAd])
    }

    /// 止まって見た広告は、古くなっても近くにある間は残る（戻ると同じ広告がある）
    func testSettledAdStaysWhileNearEvenIfStale() async throws {
        let env = await makeEnv()
        await env.walk(1 ... 5)
        let ad = try env.source.deliver()
        await env.walk(6 ... 10)
        await env.settle(.ad(ad))
        env.source.staleAdIDs = [ad]
        await env.settle(env.page(8))
        env.viewModel.refreshAds(isReturning: true)
        XCTAssertEqual(env.viewModel.pages.firstIndex(of: .ad(ad)), 10)
    }

    // MARK: - 新しい順番

    /// 並びに入れた広告は、新しい順番で手放す
    func testNewRoundReleasesThePlacedAd() async throws {
        let env = await makeEnv(startIDs: ["post-000", "post-000"])
        await env.walk(1 ... 5)
        let placed = try env.source.deliver()
        await env.viewModel.startNewRound()
        XCTAssertEqual(env.source.released, [placed])
        XCTAssertTrue(env.viewModel.adPlacements.isEmpty)
        XCTAssertNil(env.adIndex)
    }

    /// 読めたが置ける場所が無かった広告は、次の巡で使う
    func testNewRoundReusesTheUnusedAd() async throws {
        let env = await makeEnv(posts: 12, startID: "post-999")
        await env.walk(1 ... 11)
        let unused = try env.source.deliver()
        XCTAssertNil(env.adIndex, "前提: もう置ける場所が無い")

        await env.viewModel.startNewRound()

        XCTAssertEqual(env.postBefore(unused), env.page(10))
        XCTAssertEqual(env.source.released, [])
        await env.walk(1 ... 9)
        XCTAssertEqual(env.source.requestCount, 1)
    }

    // MARK: - Helpers

    /// 試験の一式を作り、最初のまとまりを読む
    /// - Parameters:
    ///   - posts: 投稿の枚数
    ///   - authorByPost: 何枚目の投稿を誰が撮ったか（書かない分は偽物の既定の人）
    ///   - brokenPosts: 何枚目の投稿が壊れているか（読んでも並びに入らない）
    private func makeEnv(
        posts: Int = 50,
        startID: String = "post-000",
        startIDs: [String]? = nil,
        pageSize: Int = 20,
        authorByPost: [Int: String] = [:],
        brokenPosts: Set<Int> = []
    ) async -> SkyGazeAdListEnv {
        let authors = Dictionary(uniqueKeysWithValues: authorByPost.map { (SkyGazeAdListEnv.postID($0.key), $0.value) })
        let env = SkyGazeAdListEnv(
            fake: SkyGazeFakeFirestoreService(
                ids: (1 ... posts).map(SkyGazeAdListEnv.postID),
                brokenIDs: Set(brokenPosts.map(SkyGazeAdListEnv.postID)),
                authorByID: authors
            ),
            startIDs: startIDs ?? [startID],
            pageSize: pageSize
        )
        await env.viewModel.loadIfNeeded(viewerId: nil)
        return env
    }
}

// MARK: - 試験の一式

/// 並び・偽物の投稿・偽物の広告と、途中で変えられる判定・間隔
@MainActor
private final class SkyGazeAdListEnv {
    let fake: SkyGazeFakeFirestoreService
    let source = SkyGazeFakeAdSource()
    /// 今、広告を出してよいか
    var isAllowed = true
    /// 今の間隔
    var spacing = SkyGazeAdSpacing.standard
    private(set) var viewModel: SkyGazeViewModel!

    init(fake: SkyGazeFakeFirestoreService, startIDs: [String], pageSize: Int) {
        self.fake = fake
        let maker = SkyGazeFeedMaker(startIDs: startIDs, pageSize: pageSize)
        viewModel = SkyGazeViewModel(
            firestoreService: fake,
            notificationCenter: NotificationCenter(),
            ads: SkyGazeAdSupply(
                source: source,
                allowsAds: { [unowned self] in self.isAllowed },
                spacing: { [unowned self] in self.spacing }
            ),
            makeFeed: { maker.make($0) }
        )
    }

    /// n 枚目の投稿の ID（SkyGazeFeedTests と同じ作り方）
    nonisolated static func postID(_ number: Int) -> String {
        String(format: "post-%03d", number * 10)
    }

    /// n 枚目の投稿のページ
    func page(_ number: Int) -> SkyGazePage {
        .post(Self.postID(number))
    }

    /// ページに止まり、読み足しが始まったら終わるまで待つ
    func settle(_ page: SkyGazePage, file: StaticString = #filePath, line: UInt = #line) async {
        XCTAssertTrue(viewModel.pages.contains(page), "前提: 並びにあるページに止まる", file: file, line: line)
        await viewModel.pageDidSettle(page)?.value
    }

    /// 投稿を 1 枚ずつめくる（途中の広告には止まらない）
    func walk(_ range: ClosedRange<Int>, file: StaticString = #filePath, line: UInt = #line) async {
        for number in range {
            await settle(page(number), file: file, line: line)
        }
    }

    func block(_ userId: String) async {
        await viewModel.handleUserBlocked(userId)?.value
    }

    /// 並びの中の最初の広告の番号
    var adIndex: Int? {
        viewModel.pages.firstIndex { page in
            if case .ad = page { return true }
            return false
        }
    }

    /// この広告のすぐ前のページ
    func postBefore(_ ad: SkyGazeAdID) -> SkyGazePage? {
        guard let index = viewModel.pages.firstIndex(of: .ad(ad)), index > 0 else { return nil }
        return viewModel.pages[index - 1]
    }
}

/// 偽物の広告を持つ部品（通信しない。届く・読めないは試験から起こす）
@MainActor
final class SkyGazeFakeAdSource: SkyGazeAdSource {
    private(set) var loadedAdIDs: [SkyGazeAdID] = []
    var staleAdIDs: Set<SkyGazeAdID> = []
    /// 頼まれた回数
    private(set) var requestCount = 0
    /// 手放された広告（手放された順）
    private(set) var released: [SkyGazeAdID] = []
    private var completion: (@MainActor (Bool) -> Void)?

    var isLoading: Bool {
        completion != nil
    }

    func requestAd(completion: @escaping @MainActor (Bool) -> Void) {
        XCTAssertNil(self.completion, "読んでいる途中に重ねて頼まれた")
        requestCount += 1
        self.completion = completion
    }

    func releaseAds(_ ids: Set<SkyGazeAdID>) {
        released += loadedAdIDs.filter { ids.contains($0) }
        loadedAdIDs.removeAll { ids.contains($0) }
        staleAdIDs.subtract(ids)
    }

    /// 頼まれた広告が届いたことにする
    func deliver() throws -> SkyGazeAdID {
        let completion = try XCTUnwrap(completion, "頼まれていない")
        let id = SkyGazeAdID()
        self.completion = nil
        loadedAdIDs.append(id)
        XCTAssertLessThanOrEqual(loadedAdIDs.count, SkyGazeAdPlanner.maxHeldAds, "同時に 2 枚より多く持たない")
        completion(true)
        return id
    }

    /// 頼まれた広告が読めなかったことにする
    func fail() throws {
        let completion = try XCTUnwrap(completion, "頼まれていない")
        self.completion = nil
        completion(false)
    }
}
