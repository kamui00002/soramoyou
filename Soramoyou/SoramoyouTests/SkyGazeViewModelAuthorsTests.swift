//
//  SkyGazeViewModelAuthorsTests.swift
//  SoramoyouTests
//
//  「空を仰ぐ」の撮った人と、いいね・お気に入りの状態の試験（sky-gaze 2.3）⭐️
//
//  SkyGazeViewModelTests.swift が長くなったので、ファイルを分けている。
//  型は分けず、同じ試験の型（SkyGazeViewModelTests）の extension にしている。
//  助け手（postIDs・makeViewModel など）を写さずに使うため（写すと、片方だけ直す事故が起きる）。
//  継承で分けないのは、継承すると元の型の試験がもう 1 回流れてしまうため。
//
//  待ち方:
//  - 撮った人の偽物（`fetchPublicProfile`）と、いいねの記録係は、どちらも MainActor に縛っている。
//    投稿の読み込みを await し終えた後は、決まった回数 main に順番を回せば、残りの読み取りは走り終わる見込み
//    （プロトコル越しの呼び出しが main の外を経由しないことは、流して確かめるまで見込み。外れたら偽物の説明を参照）。
//  - 「呼ばれない」「読み直さない」は、同じ試験の中で後から起きるはずのことを先に待ってから確かめる
//    （待たずに見ると、Task がまだ走っていないだけで緑になるため）。
//  - 止めたままにする試験は、上限つきの待ち（`fulfillment(of:timeout:)`）を使う。
//    正しければすぐ戻るので、通るかどうかは時間に頼らない。上限は、実装を壊したときに止まったままにしないためだけのもの。
//

import Foundation
@testable import Soramoyou
import XCTest

@MainActor
extension SkyGazeViewModelTests {
    // MARK: - 撮った人（2.3）

    /// 最初のまとまりで、撮った人ごとに 1 回だけ読み、author(for:) で引ける
    func testAuthors_最初のまとまりで人ごとに1回だけ読みauthorで引ける() async {
        let fake = SkyGazeFakeFirestoreService(
            ids: postIDs(1 ... 25),
            authorByID: ["post-010": "user-a", "post-020": "user-a", "post-030": "user-b"]
        )
        let (viewModel, _) = makeViewModel(fake, pageSize: 10)

        await viewModel.loadIfNeeded(viewerId: "user-viewer")
        // 読む順は、まとまりの中で最初に出た順（user-a → user-b → user-sky）。最後の人が引ければ、全員の読み取りが済んでいる
        await waitForMainActorTasks { viewModel.author(for: .post("post-040")) != nil }

        XCTAssertEqual(fake.profileRequests.sorted(), ["user-a", "user-b", "user-sky"], "同じ人が何枚あっても 1 回")
        XCTAssertEqual(viewModel.author(for: .post("post-010"))?.id, "user-a")
        XCTAssertEqual(viewModel.author(for: .post("post-020"))?.id, "user-a")
        XCTAssertEqual(viewModel.author(for: .post("post-030"))?.displayName, "名前 user-b")
        XCTAssertEqual(viewModel.author(for: .post("post-100"))?.id, "user-sky")
    }

    /// 読み足しでは、新しい人だけを読む（読めた人は読み直さない）
    func testAuthors_読み足しでは新しい人だけを読む() async {
        // 読み足す 2 つ目のまとまり（post-110 〜）では、post-110 が前と同じ user-a、post-120 が新しい user-new
        let fake = SkyGazeFakeFirestoreService(
            ids: postIDs(1 ... 25),
            authorByID: ["post-010": "user-a", "post-110": "user-a", "post-120": "user-new"]
        )
        let (viewModel, _) = makeViewModel(fake, pageSize: 10)
        await viewModel.loadIfNeeded(viewerId: "user-viewer")
        await waitForMainActorTasks { viewModel.author(for: .post("post-020")) != nil }

        await settleAndWait(viewModel, .post("post-060"))
        // 2 つ目のまとまりでは user-a（読み直すなら先に起こる）→ user-new の順。user-new が引ければ、読み直しの有無も確かめられる
        await waitForMainActorTasks { viewModel.author(for: .post("post-120")) != nil }

        XCTAssertEqual(requestCount(of: "user-a", in: fake), 1, "読めた人は読み直さない")
        XCTAssertEqual(requestCount(of: "user-new", in: fake), 1)
        XCTAssertEqual(requestCount(of: "user-sky", in: fake), 1)
        XCTAssertEqual(viewModel.author(for: .post("post-110"))?.id, "user-a")
    }

    /// プロフィールを読んでいる途中に、同じ人の投稿が足されても重ねて読まない
    func testAuthors_読んでいる途中に同じ人の投稿が足されても重ねない() async {
        let fake = SkyGazeFakeFirestoreService(
            ids: postIDs(1 ... 25),
            authorByID: ["post-010": "user-a", "post-110": "user-a", "post-120": "user-new"]
        )
        let gate = SkyGazeCallGate()
        fake.profileGatesByUserId["user-a"] = gate
        let (viewModel, _) = makeViewModel(fake, pageSize: 10)
        await viewModel.loadIfNeeded(viewerId: "user-viewer")
        await waitForMainActorTasks { fake.profileRequests.contains("user-a") }

        await settleAndWait(viewModel, .post("post-060"))
        await waitForMainActorTasks { viewModel.author(for: .post("post-120")) != nil }

        XCTAssertEqual(requestCount(of: "user-a", in: fake), 1, "読んでいる途中なので重ねない")
        XCTAssertNil(viewModel.author(for: .post("post-010")), "前提: user-a はまだ読んでいる途中")

        gate.open()
        await waitForMainActorTasks { viewModel.author(for: .post("post-010")) != nil }

        XCTAssertEqual(viewModel.author(for: .post("post-010"))?.id, "user-a")
        XCTAssertEqual(viewModel.author(for: .post("post-110"))?.id, "user-a")
        XCTAssertEqual(requestCount(of: "user-a", in: fake), 1)
    }

    /// 1 人のプロフィールが読めなくても、ほかの人は引ける。読めなかった人は nil で、同じ順番の読み足しでは読み直さない
    func testAuthors_1人失敗してもほかの人は引け同じ順番では読み直さない() async {
        let fake = SkyGazeFakeFirestoreService(
            ids: postIDs(1 ... 25),
            authorByID: ["post-010": "user-bad", "post-110": "user-bad", "post-120": "user-new"]
        )
        fake.failingProfileUserIds = ["user-bad"]
        let (viewModel, _) = makeViewModel(fake, pageSize: 10)
        await viewModel.loadIfNeeded(viewerId: "user-viewer")
        // 読む順は user-bad → user-sky。user-sky が引ければ、user-bad の失敗も済んでいる
        await waitForMainActorTasks { viewModel.author(for: .post("post-020")) != nil }

        XCTAssertNil(viewModel.author(for: .post("post-010")), "読めなかった人は nil")
        XCTAssertEqual(viewModel.author(for: .post("post-020"))?.id, "user-sky", "ほかの人は引ける")

        await settleAndWait(viewModel, .post("post-060"))
        // 2 つ目のまとまりでは user-bad（読み直すなら先に起こる）→ user-new の順
        await waitForMainActorTasks { viewModel.author(for: .post("post-120")) != nil }

        XCTAssertEqual(requestCount(of: "user-bad", in: fake), 1, "同じ順番の間は読み直さない")
        XCTAssertNil(viewModel.author(for: .post("post-110")))
    }

    /// 新しい順番では、読めた人は読み直さず、読めなかった人だけもう一度読む
    func testAuthors_新しい順番では読めた人は読み直さず失敗した人だけもう一度読む() async {
        let fake = SkyGazeFakeFirestoreService(
            ids: postIDs(1 ... 25),
            authorByID: ["post-010": "user-bad", "post-020": "user-a"]
        )
        fake.failingProfileUserIds = ["user-bad"]
        let (viewModel, _) = makeViewModel(fake, startIDs: ["post-000", "post-000"], pageSize: 10)
        await viewModel.loadIfNeeded(viewerId: "user-viewer")
        // 読む順は user-bad → user-a → user-sky
        await waitForMainActorTasks { viewModel.author(for: .post("post-030")) != nil }
        XCTAssertNil(viewModel.author(for: .post("post-010")), "前提: 最初の順番では読めなかった")

        // 次の読み取りは通る
        fake.failingProfileUserIds = []
        await viewModel.startNewRound()
        await waitForMainActorTasks { viewModel.author(for: .post("post-010")) != nil }

        XCTAssertEqual(viewModel.author(for: .post("post-010"))?.id, "user-bad")
        XCTAssertEqual(requestCount(of: "user-bad", in: fake), 2, "読めなかった人だけ、もう一度読む")
        XCTAssertEqual(requestCount(of: "user-a", in: fake), 1, "読めた人は読み直さない")
        XCTAssertEqual(requestCount(of: "user-sky", in: fake), 1)
    }

    /// 投稿のページでないもの（.finished・.loadFailed）と、並べていない ID は nil
    func testAuthor_投稿のページでないものはnil() async {
        // startID がどの ID より後ろ＝最初のまとまりで 1 巡し、末尾に .finished が付く
        let fake = SkyGazeFakeFirestoreService(ids: postIDs(1 ... 2))
        let (viewModel, _) = makeViewModel(fake, startIDs: ["post-999"], pageSize: 3)
        await viewModel.loadIfNeeded(viewerId: "user-viewer")
        await waitForMainActorTasks { viewModel.author(for: .post("post-010")) != nil }
        XCTAssertEqual(viewModel.pages.last, .finished, "前提")
        XCTAssertNotNil(viewModel.author(for: .post("post-010")), "前提: 投稿のページなら引ける")

        XCTAssertNil(viewModel.author(for: .finished))
        XCTAssertNil(viewModel.author(for: .loadFailed))
        XCTAssertNil(viewModel.author(for: .post("post-999")))
    }

    // MARK: - いいね・お気に入りの状態（2.3）

    /// いいねの処理には、最初のまとまりと、読み足した分だけが順に渡る。空のまとまり（1 巡の終わり）では呼ばない
    func testReactions_最初のまとまりと読み足した分だけが順に渡り空のまとまりでは呼ばない() async {
        // 1 ページ 3 件。まとまりは [010, 020, 030] → [040, 050, 060] → [070] → []（1 巡の終わり）
        let fake = SkyGazeFakeFirestoreService(ids: postIDs(1 ... 7))
        let recorder = SkyGazeReactionRecorder()
        let (viewModel, _) = makeViewModel(fake, pageSize: 3)

        await viewModel.loadIfNeeded(viewerId: "user-viewer", checkReactions: { await recorder.check($0) })
        await settleAndWait(viewModel, .post("post-030"))
        await settleAndWait(viewModel, .post("post-060"))
        await settleAndWait(viewModel, .post("post-070"))
        XCTAssertEqual(viewModel.pages.last, .finished, "前提: 1 巡した")
        await drainMainActorTasks()

        XCTAssertEqual(recorder.batches, [
            ["post-010", "post-020", "post-030"],
            ["post-040", "post-050", "post-060"],
            ["post-070"],
        ], "足した分だけを、足した順に。空のまとまりでは呼ばない")
    }

    /// 2 回目の loadIfNeeded では、受け取った処理を差し替えない
    func testReactions_2回目のloadIfNeededでは処理を差し替えない() async {
        let fake = SkyGazeFakeFirestoreService(ids: postIDs(1 ... 25))
        let first = SkyGazeReactionRecorder()
        let second = SkyGazeReactionRecorder()
        let (viewModel, _) = makeViewModel(fake, pageSize: 10)
        await viewModel.loadIfNeeded(viewerId: "user-viewer", checkReactions: { await first.check($0) })

        // 別のタブから戻ってきた
        await viewModel.loadIfNeeded(viewerId: "user-viewer", checkReactions: { await second.check($0) })
        await settleAndWait(viewModel, .post("post-060"))
        await drainMainActorTasks()

        XCTAssertEqual(first.batches, [postIDs(1 ... 10), postIDs(11 ... 20)])
        XCTAssertTrue(second.batches.isEmpty)
    }

    // MARK: - 撮った人といいねの両方（2.3）

    /// ゲストでは、プロフィールもいいねの処理も 1 回も呼ばれない
    func testExtras_ゲストではプロフィールもいいねの処理も呼ばれない() async {
        let fake = SkyGazeFakeFirestoreService(ids: postIDs(1 ... 25))
        let recorder = SkyGazeReactionRecorder()
        let (viewModel, _) = makeViewModel(fake, pageSize: 10)

        await viewModel.loadIfNeeded(viewerId: nil, checkReactions: { await recorder.check($0) })
        await settleAndWait(viewModel, .post("post-060"))
        // 待てる出来事が無いので、main に順番を回し切ってから確かめる（偽物も記録係も main の上だけで動く）
        await drainMainActorTasks()

        XCTAssertEqual(viewModel.pages.count, 20, "前提: 読み足しまで済んだ")
        XCTAssertTrue(fake.profileRequests.isEmpty)
        XCTAssertTrue(recorder.batches.isEmpty)
        XCTAssertNil(viewModel.author(for: .post("post-010")))
    }

    /// ブロックした人の投稿は、いいねの処理に渡らず、プロフィールも読まない
    func testExtras_ブロックした人の投稿はいいねに渡らずプロフィールも読まない() async {
        let fake = SkyGazeFakeFirestoreService(ids: postIDs(1 ... 25), authorByID: ["post-020": "user-blocked"])
        fake.blockedUserIdsResult = ["user-blocked"]
        let recorder = SkyGazeReactionRecorder()
        let (viewModel, _) = makeViewModel(fake, pageSize: 10)

        await viewModel.loadIfNeeded(viewerId: "user-viewer", checkReactions: { await recorder.check($0) })
        await drainMainActorTasks()

        XCTAssertEqual(recorder.batches, [postIDs(1 ... 10).filter { $0 != "post-020" }], "効いた証拠: ほかの投稿は渡った")
        XCTAssertEqual(fake.profileRequests, ["user-sky"])
    }

    /// プロフィールといいねの処理を止めたままでも、.ready になり、読み足しも終わる
    func testExtras_プロフィールといいねを止めたままでもreadyになり読み足しも終わる() async throws {
        let fake = SkyGazeFakeFirestoreService(ids: postIDs(1 ... 25)) // 全部 user-sky の投稿
        let profileGate = SkyGazeCallGate()
        fake.profileGatesByUserId["user-sky"] = profileGate
        let firstReactionGate = SkyGazeCallGate()
        let secondReactionGate = SkyGazeCallGate()
        let recorder = SkyGazeReactionRecorder()
        recorder.gatesByCallIndex = [0: firstReactionGate, 1: secondReactionGate]
        let (viewModel, _) = makeViewModel(fake, pageSize: 10)

        let load = Task {
            await viewModel.loadIfNeeded(viewerId: "user-viewer", checkReactions: { await recorder.check($0) })
        }
        await waitForCompletionWithLimit(load)
        XCTAssertEqual(phaseName(viewModel.phase), "ready")
        await waitForArrivalWithLimit(at: profileGate)
        await waitForArrivalWithLimit(at: firstReactionGate)
        XCTAssertNil(viewModel.author(for: .post("post-010")), "前提: プロフィールは止まったまま")

        let loading = try XCTUnwrap(viewModel.pageDidSettle(.post("post-060")), "最初の読み込みは終わっているので、読み足しを始められる")
        await waitForCompletionWithLimit(loading)
        XCTAssertEqual(viewModel.pages, postPages(postIDs(1 ... 20)))
        XCTAssertFalse(viewModel.isLoadingMore)
        await waitForArrivalWithLimit(at: secondReactionGate)
        XCTAssertEqual(fake.profileRequests, ["user-sky"], "読んでいる途中なので重ねない")

        // 後片付け: 止め具を開けて、止めていた読み取りを最後まで流す
        profileGate.open()
        firstReactionGate.open()
        secondReactionGate.open()
        await waitForMainActorTasks { viewModel.author(for: .post("post-010")) != nil }
        XCTAssertEqual(viewModel.author(for: .post("post-010"))?.id, "user-sky")
    }

    // MARK: - Helpers（2.3）

    /// その人のプロフィールを読んだ回数
    private func requestCount(of userId: String, in fake: SkyGazeFakeFirestoreService) -> Int {
        fake.profileRequests.filter { $0 == userId }.count
    }

    /// MainActor に積まれた仕事に、順番を回し切る
    ///
    /// 撮った人の偽物も、いいねの記録係も MainActor に縛っているので、
    /// 起こされた読み取りは、決まった回数 main に順番を回せば走り終わる見込み（ほかのスレッドを待たない）。
    /// 「呼ばれない」を確かめる前に使う。
    private func drainMainActorTasks() async {
        for _ in 0 ..< 20 {
            await Task.yield()
        }
    }

    /// 読み込みが終わるまで待つ。終わればすぐ戻り、上限を過ぎたら失敗にして戻る（待ち続けない）
    ///
    /// 正しければすぐ終わるので、通るかどうかは時間に頼らない。上限は、実装を壊して読み込みが
    /// 撮った人やいいねを待つようになったときに、試験が止まったままにならないためだけのもの。
    private func waitForCompletionWithLimit(_ task: Task<Void, Never>, timeout: TimeInterval = 10) async {
        let done = expectation(description: "読み込みが終わる")
        let flag = SkyGazeWaitFlag()
        Task {
            await task.value
            // 上限を過ぎた後に終わっても、もう待っていないので知らせない
            if flag.isWaiting {
                done.fulfill()
            }
        }
        await fulfillment(of: [done], timeout: timeout)
        flag.isWaiting = false
    }

    /// 止め具に着くまで待つ。着けばすぐ戻り、上限を過ぎたら失敗にして戻る（待ち続けない）
    ///
    /// 撮った人といいねの読み取りは、見える Task を返さない。そのため、投稿の読み込みの終わりでは見切らず、上限で見切る。
    private func waitForArrivalWithLimit(at gate: SkyGazeCallGate, timeout: TimeInterval = 10) async {
        let arrived = expectation(description: "止め具に着く")
        Task {
            if await gate.waitForArrival() {
                arrived.fulfill()
            }
        }
        await fulfillment(of: [arrived], timeout: timeout)
        // 着かなかったときに、待っている Task を終わらせる（着いた後なら何も起きない）
        gate.stopWaitingForArrival()
    }
}

// MARK: - いいね・お気に入りの記録係

/// いいね・お気に入りの状態を読む処理の記録係（画面が渡す処理の代わり）
///
/// 渡された投稿の ID を記録し、番号ごとの止め具があれば止まる。MainActor の上だけで動く。
@MainActor
private final class SkyGazeReactionRecorder {
    /// 渡された投稿の ID（呼ばれた順・1 回分ずつ）
    private(set) var batches: [[String]] = []
    /// 途中で止める呼び出しの番号（0 始まり）→ 止め具（記録の後で止める）
    var gatesByCallIndex: [Int: SkyGazeCallGate] = [:]

    /// 画面が渡す処理の代わり
    func check(_ posts: [Post]) async {
        let index = batches.count
        batches.append(posts.map(\.id))
        if let gate = gatesByCallIndex[index] {
            await gate.arriveAndWait()
        }
    }
}

// MARK: - 上限つきの待ちの印

/// 上限つきの待ちが終わった後に届いた知らせを捨てるための印（MainActor の上だけで触る）
@MainActor
private final class SkyGazeWaitFlag {
    /// まだ待っているか
    var isWaiting = true
}
