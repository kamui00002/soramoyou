//
//  SkyGazeViewModelTests.swift
//  SoramoyouTests
//
//  「空を仰ぐ」の並び・今の位置・読み込みの状態の試験 ⭐️
//
//  偽物の Firestore は SkyGazeFeedTests.swift の SkyGazeFakeFirestoreService を使う
//  （ID の範囲とカーソルを本物と同じ意味で解釈するので、呼び出しの数と指定がそのまま「通信」の記録になる）。
//  読み込みを途中で止めたいときは、偽物の止め具（SkyGazeCallGate）で止め、試験の側から開ける。
//  時間待ち（sleep）に頼ると、重い Mac では順番が入れ替わり、赤くなったり緑に化けたりするため。
//
//  呼び出しの番号は偽物ごとの通し番号（0 始まり）。新しい順番に替えても同じ偽物を使うので、番号は続く。
//

import FirebaseFirestore
import Foundation
@testable import Soramoyou
import XCTest

@MainActor
final class SkyGazeViewModelTests: XCTestCase {
    /// 偽物に渡された 1 回分の指定
    private typealias Call = SkyGazeFakeFirestoreService.Call

    // MARK: - 作っただけ

    /// 作っただけでは通信せず、順番も作らない
    func testInit_作っただけでは通信しない() {
        let fake = SkyGazeFakeFirestoreService(ids: postIDs(1 ... 3))
        let (viewModel, maker) = makeViewModel(fake, pageSize: 10)

        XCTAssertTrue(fake.calls.isEmpty, "作っただけでは読まない")
        XCTAssertTrue(maker.madeStartIDs.isEmpty, "順番もまだ作らない")
        XCTAssertTrue(viewModel.pages.isEmpty)
        XCTAssertNil(viewModel.currentPage)
        XCTAssertEqual(phaseName(viewModel.phase), "loading")
        XCTAssertFalse(viewModel.isLoadingMore)
    }

    // MARK: - 最初の読み込み

    /// 読めたら ready で、今のページは先頭の投稿。投稿は ID から引ける
    func testLoadIfNeeded_読めたらreadyで先頭の投稿が今のページ() async {
        let fake = SkyGazeFakeFirestoreService(ids: postIDs(1 ... 25)) // post-010 〜 post-250
        let (viewModel, maker) = makeViewModel(fake, pageSize: 10)

        await viewModel.loadIfNeeded(viewerId: "user-viewer")

        XCTAssertEqual(phaseName(viewModel.phase), "ready")
        XCTAssertEqual(viewModel.pages, postPages(postIDs(1 ... 10)))
        XCTAssertEqual(viewModel.currentPage, .post("post-010"))
        XCTAssertFalse(viewModel.isLoadingMore)
        XCTAssertEqual(fake.calls.count, 1, "後ろに 9 枚あるので、続けては読まない")
        XCTAssertEqual(maker.madeStartIDs, ["post-000"])

        XCTAssertEqual(viewModel.post(for: .post("post-050"))?.id, "post-050")
        XCTAssertNil(viewModel.post(for: .post("post-999")), "並べていない ID は引けない")
        XCTAssertNil(viewModel.post(for: .finished), "投稿のページでなければ nil")
    }

    /// 1 巡して投稿が 0 件なら empty で、並びは空（.finished も置かない）
    func testLoadIfNeeded_0件ならemptyで並びは空() async {
        let fake = SkyGazeFakeFirestoreService(ids: [])
        let (viewModel, _) = makeViewModel(fake, pageSize: 10)

        await viewModel.loadIfNeeded(viewerId: nil)

        XCTAssertEqual(phaseName(viewModel.phase), "empty")
        XCTAssertTrue(viewModel.pages.isEmpty)
        XCTAssertNil(viewModel.currentPage)
        XCTAssertFalse(viewModel.isLoadingMore)
        XCTAssertEqual(fake.calls.count, 2, "前半と後半を 1 回ずつ読んで終わる")
    }

    /// 最初の読み込みに失敗したら failed で、並びは空。もう一度 loadIfNeeded を呼んでも読み直さない
    func testLoadIfNeeded_最初の読み込みに失敗したらfailedで並びは空() async {
        let fake = SkyGazeFakeFirestoreService(ids: postIDs(1 ... 25))
        fake.failingCallIndexes = [0]
        let (viewModel, _) = makeViewModel(fake, pageSize: 10)

        await viewModel.loadIfNeeded(viewerId: nil)

        guard case let .failed(error) = viewModel.phase else {
            return XCTFail("failed になるはず: \(phaseName(viewModel.phase))")
        }
        XCTAssertEqual(error as? SkyGazeFeedTestError, .injected)
        XCTAssertTrue(viewModel.pages.isEmpty, "投稿は出さない")
        XCTAssertNil(viewModel.currentPage)
        XCTAssertFalse(viewModel.isLoadingMore)

        // 開き直し（別のタブから戻る）では読み直さない。やり直しはボタン（retry）だけ
        await viewModel.loadIfNeeded(viewerId: nil)
        XCTAssertEqual(fake.calls.count, 1)
        XCTAssertEqual(phaseName(viewModel.phase), "failed")
    }

    /// 最初の失敗から retry すると、同じ順番の同じページから読めて ready になる
    func testRetry_最初の失敗からやり直すと同じ順番で読める() async {
        let fake = SkyGazeFakeFirestoreService(ids: postIDs(1 ... 25))
        fake.failingCallIndexes = [0]
        let (viewModel, maker) = makeViewModel(fake, pageSize: 10)
        await viewModel.loadIfNeeded(viewerId: nil)

        await viewModel.retry()

        XCTAssertEqual(phaseName(viewModel.phase), "ready")
        XCTAssertEqual(viewModel.pages, postPages(postIDs(1 ... 10)))
        XCTAssertEqual(viewModel.currentPage, .post("post-010"))
        XCTAssertEqual(fake.calls.count, 2)
        XCTAssertEqual(fake.calls[1], fake.calls[0], "失敗したページを同じ指定で読み直す")
        XCTAssertEqual(maker.madeStartIDs.count, 1, "順番は作り直さない")
    }

    /// 「空＋続きあり」が返っても empty にせず、出せる投稿が出るまで読み進める
    func testLoadIfNeeded_空と続きありが返ってもemptyにせず読み進む() async {
        // 1 ページ 2 件。最初の 3 ページ（post-010 〜 post-060）は全部壊れている＝1 回目は「空＋続きあり」
        let fake = SkyGazeFakeFirestoreService(ids: postIDs(1 ... 10), brokenIDs: Set(postIDs(1 ... 6)))
        let gate = SkyGazeCallGate()
        fake.gatesByCallIndex[3] = gate // 4 ページ目（2 回目の loadNextBatch）で止める
        let (viewModel, _) = makeViewModel(fake, pageSize: 2)

        let load = Task { await viewModel.loadIfNeeded(viewerId: nil) }
        await waitForArrival(at: gate, before: load)

        XCTAssertEqual(phaseName(viewModel.phase), "loading", "空＋続きありを 0 件と取り違えない")
        XCTAssertTrue(viewModel.pages.isEmpty)
        XCTAssertFalse(viewModel.isLoadingMore, "まだ 1 枚も出していないので、続きの読み込みではない")

        gate.open()
        await load.value

        XCTAssertEqual(phaseName(viewModel.phase), "ready")
        XCTAssertEqual(viewModel.pages, postPages(["post-070", "post-080"]))
        XCTAssertEqual(viewModel.currentPage, .post("post-070"))
        XCTAssertEqual(fake.calls.count, 4)
    }

    /// 最初に 1 件だけ返っても、先に出してから、後ろに進めるページができるまで続けて読む
    func testLoadIfNeeded_最初が1件だけでも後ろができるまで続けて読む() async {
        // 1 ページ 3 件。最初のページは post-010 だけが出せる（post-020・post-030 は壊れている）
        let fake = SkyGazeFakeFirestoreService(ids: postIDs(1 ... 9), brokenIDs: ["post-020", "post-030"])
        let gate = SkyGazeCallGate()
        fake.gatesByCallIndex[1] = gate
        let (viewModel, _) = makeViewModel(fake, pageSize: 3)

        let load = Task { await viewModel.loadIfNeeded(viewerId: nil) }
        await waitForArrival(at: gate, before: load)

        XCTAssertEqual(phaseName(viewModel.phase), "ready", "読めた 1 件は先に出す")
        XCTAssertEqual(viewModel.pages, [.post("post-010")])
        XCTAssertEqual(viewModel.currentPage, .post("post-010"))
        XCTAssertTrue(viewModel.isLoadingMore, "後ろに進めるページが無いので、続けて読んでいる")

        gate.open()
        await load.value

        XCTAssertEqual(viewModel.pages, postPages(["post-010", "post-040", "post-050", "post-060"]))
        XCTAssertEqual(viewModel.currentPage, .post("post-010"))
        XCTAssertFalse(viewModel.isLoadingMore)
        XCTAssertEqual(fake.calls.count, 2, "後ろに 1 枚でもできたら止める")
    }

    // MARK: - 開き直し

    /// loadIfNeeded を 2 回呼んでも、並びと位置はそのままで、通信も順番も増えない
    func testLoadIfNeeded_2回呼んでも並びと位置がそのままで通信も増えない() async {
        let fake = SkyGazeFakeFirestoreService(ids: postIDs(1 ... 25))
        let (viewModel, maker) = makeViewModel(fake, pageSize: 10)
        await viewModel.loadIfNeeded(viewerId: "user-viewer")
        XCTAssertNil(viewModel.pageDidSettle(.post("post-030")), "前提: 後ろに 7 枚あるので読み足さない")

        // 別のタブから戻ってきた
        await viewModel.loadIfNeeded(viewerId: "user-viewer")

        XCTAssertEqual(viewModel.pages, postPages(postIDs(1 ... 10)))
        XCTAssertEqual(viewModel.currentPage, .post("post-030"), "最後に見ていた投稿のまま")
        XCTAssertEqual(fake.calls.count, 1)
        XCTAssertEqual(maker.madeStartIDs.count, 1)
    }

    /// 最初の読み込みの途中でもう一度呼ばれても、2 本目は始めない
    func testLoadIfNeeded_最初の読み込み中にもう一度呼んでも重ねない() async {
        let fake = SkyGazeFakeFirestoreService(ids: postIDs(1 ... 25))
        let gate = SkyGazeCallGate()
        fake.gatesByCallIndex[0] = gate
        let (viewModel, maker) = makeViewModel(fake, pageSize: 10)

        let first = Task { await viewModel.loadIfNeeded(viewerId: nil) }
        await waitForArrival(at: gate, before: first)

        await viewModel.loadIfNeeded(viewerId: nil)
        XCTAssertEqual(fake.calls.count, 1, "読み込み中に呼ばれても読まない")
        XCTAssertEqual(maker.madeStartIDs.count, 1, "順番も作り直さない")

        gate.open()
        await first.value

        XCTAssertEqual(viewModel.pages, postPages(postIDs(1 ... 10)))
        XCTAssertEqual(fake.calls.count, 1)
    }

    // MARK: - 読み足し

    /// 今のページより後ろの投稿が 5 枚なら読まず、4 枚になったら読み足す
    func testPageDidSettle_後ろの投稿が5枚なら読まず4枚になったら読む() async {
        let fake = SkyGazeFakeFirestoreService(ids: postIDs(1 ... 25))
        let (viewModel, _) = makeViewModel(fake, pageSize: 10)
        await viewModel.loadIfNeeded(viewerId: nil)

        // post-050 の後ろは post-060 〜 post-100 の 5 枚
        XCTAssertNil(viewModel.pageDidSettle(.post("post-050")), "5 枚では読まない")
        XCTAssertEqual(viewModel.currentPage, .post("post-050"))
        XCTAssertEqual(fake.calls.count, 1)

        // post-060 の後ろは 4 枚
        let started = await settleAndWait(viewModel, .post("post-060"))

        XCTAssertTrue(started, "4 枚になったら読む")
        XCTAssertEqual(fake.calls.count, 2)
        XCTAssertEqual(fake.calls[1].after, "post-100", "読めている最後の続きから読む")
        XCTAssertEqual(viewModel.pages, postPages(postIDs(1 ... 20)))
        XCTAssertEqual(viewModel.currentPage, .post("post-060"), "読み足しで位置は変えない")
        XCTAssertFalse(viewModel.isLoadingMore)
    }

    /// 並びに無いページを渡されたら、位置も変えず、読みもしない
    func testPageDidSettle_並びに無いページなら何もしない() async {
        let fake = SkyGazeFakeFirestoreService(ids: postIDs(1 ... 25))
        let (viewModel, _) = makeViewModel(fake, pageSize: 10)
        await viewModel.loadIfNeeded(viewerId: nil)

        XCTAssertNil(viewModel.pageDidSettle(.post("post-999")))
        XCTAssertNil(viewModel.pageDidSettle(.finished))
        XCTAssertNil(viewModel.pageDidSettle(.loadFailed))

        XCTAssertEqual(viewModel.currentPage, .post("post-010"))
        XCTAssertEqual(fake.calls.count, 1)
    }

    /// 読み込み中にページが止まっても（最後の投稿に着いても）、2 本目は始めない
    func testPageDidSettle_読み込み中は重ねない() async throws {
        let fake = SkyGazeFakeFirestoreService(ids: postIDs(1 ... 25))
        let gate = SkyGazeCallGate()
        fake.gatesByCallIndex[1] = gate
        let (viewModel, _) = makeViewModel(fake, pageSize: 10)
        await viewModel.loadIfNeeded(viewerId: nil)

        let loading = try XCTUnwrap(viewModel.pageDidSettle(.post("post-060")))
        await waitForArrival(at: gate, before: loading)
        XCTAssertTrue(viewModel.isLoadingMore)

        for id in ["post-070", "post-080", "post-090", "post-100"] {
            XCTAssertNil(viewModel.pageDidSettle(.post(id)), "\(id): 読み込み中は重ねない")
        }
        XCTAssertEqual(fake.calls.count, 2)
        XCTAssertEqual(viewModel.currentPage, .post("post-100"), "位置は変える")

        gate.open()
        await loading.value

        XCTAssertEqual(viewModel.pages, postPages(postIDs(1 ... 20)))
        XCTAssertEqual(fake.calls.count, 2, "戻った後、後ろに 10 枚あるので続けては読まない")
        XCTAssertFalse(viewModel.isLoadingMore)
    }

    /// 読み込み中に最後の投稿へ着いたら重ねず、戻ってきたのが「空＋続きあり」なら、そのまま続けて読む
    func testPageDidSettle_読み込み中に最後へ着いたら戻りが空でも続けて読む() async throws {
        // 1 ページ 3 件。post-040 〜 post-120（3 ページ）は全部壊れている＝読み足しの 1 回目は「空＋続きあり」
        let fake = SkyGazeFakeFirestoreService(ids: postIDs(1 ... 15), brokenIDs: Set(postIDs(4 ... 12)))
        let gate = SkyGazeCallGate()
        fake.gatesByCallIndex[1] = gate
        let (viewModel, _) = makeViewModel(fake, pageSize: 3)
        await viewModel.loadIfNeeded(viewerId: nil)
        XCTAssertEqual(viewModel.pages, postPages(["post-010", "post-020", "post-030"]), "前提")

        let loading = try XCTUnwrap(viewModel.pageDidSettle(.post("post-020")))
        await waitForArrival(at: gate, before: loading)
        XCTAssertNil(viewModel.pageDidSettle(.post("post-030")), "最後の投稿に着いても重ねない")
        XCTAssertEqual(fake.calls.count, 2)

        gate.open()
        await loading.value

        XCTAssertEqual(viewModel.pages, postPages(["post-010", "post-020", "post-030", "post-130", "post-140", "post-150"]))
        XCTAssertEqual(viewModel.currentPage, .post("post-030"))
        XCTAssertEqual(fake.calls.count, 5, "壊れた 3 ページの後、最後の投稿の後ろが空なので、もう 1 回読む")
        XCTAssertFalse(viewModel.isLoadingMore)
    }

    // MARK: - 1 巡

    /// 投稿が少なく、最初の読み込みで 1 巡し終わったら、末尾に .finished を 1 つ足す。その後は読まない
    func testLoadIfNeeded_最初の読み込みで1巡したら末尾にfinishedが1つ() async {
        // startID がどの ID より後ろ＝前半は空、後半で 2 件を読んで 1 巡が終わる
        let fake = SkyGazeFakeFirestoreService(ids: postIDs(1 ... 2))
        let (viewModel, _) = makeViewModel(fake, startIDs: ["post-999"], pageSize: 3)

        await viewModel.loadIfNeeded(viewerId: nil)

        XCTAssertEqual(phaseName(viewModel.phase), "ready")
        XCTAssertEqual(viewModel.pages, [.post("post-010"), .post("post-020"), .finished])
        XCTAssertEqual(viewModel.currentPage, .post("post-010"))

        XCTAssertNil(viewModel.pageDidSettle(.post("post-020")), "1 巡した後は読まない")
        XCTAssertNil(viewModel.pageDidSettle(.finished))
        XCTAssertEqual(viewModel.currentPage, .finished)
        XCTAssertEqual(fake.calls.count, 2)
        XCTAssertEqual(viewModel.pages.filter { $0 == .finished }.count, 1)
    }

    /// 読み足しを重ねて 1 巡したら（最後のまとまりが空で「続きなし」）、末尾に .finished を 1 つだけ足す
    func testPageDidSettle_読み足しの末に1巡したら末尾にfinishedが1つで以後は読まない() async {
        let fake = SkyGazeFakeFirestoreService(ids: postIDs(1 ... 7)) // post-010 〜 post-070
        let (viewModel, _) = makeViewModel(fake, pageSize: 3)
        await viewModel.loadIfNeeded(viewerId: nil)

        // 最後の投稿に着くたびに読み足す: [040, 050, 060] → [070]（前半の終わり）→ 空の後半で 1 巡
        let firstMore = await settleAndWait(viewModel, .post("post-030"))
        let secondMore = await settleAndWait(viewModel, .post("post-060"))
        let thirdMore = await settleAndWait(viewModel, .post("post-070"))
        XCTAssertEqual([firstMore, secondMore, thirdMore], [true, true, true])

        XCTAssertEqual(viewModel.pages, postPages(postIDs(1 ... 7)) + [.finished])
        XCTAssertEqual(fake.calls.count, 4)

        XCTAssertNil(viewModel.pageDidSettle(.finished), "1 巡した後は読まない")
        XCTAssertEqual(fake.calls.count, 4)
        XCTAssertEqual(viewModel.pages.filter { $0 == .finished }.count, 1)
    }

    // MARK: - 続きの失敗

    /// 続きの読み込みが失敗したら、読めた投稿と位置はそのまま、末尾に .loadFailed を 1 つ足す
    func testLoadMore_続きの失敗で読めた投稿と位置が残り末尾にloadFailedが1つ() async {
        let fake = SkyGazeFakeFirestoreService(ids: postIDs(1 ... 25))
        fake.failingCallIndexes = [1]
        let (viewModel, _) = makeViewModel(fake, pageSize: 10)
        await viewModel.loadIfNeeded(viewerId: nil)

        let started = await settleAndWait(viewModel, .post("post-060"))

        XCTAssertTrue(started)
        XCTAssertEqual(viewModel.pages, postPages(postIDs(1 ... 10)) + [.loadFailed])
        XCTAssertEqual(viewModel.currentPage, .post("post-060"), "見ていた位置のまま")
        XCTAssertEqual(phaseName(viewModel.phase), "ready", "最初の読み込みの失敗とは分ける")
        XCTAssertFalse(viewModel.isLoadingMore)
    }

    /// .loadFailed がある間は、ページが止まっても自動では読み直さない（やり直しのボタンだけ）
    func testLoadMore_loadFailedがある間は止まっても自動で読み直さない() async {
        let fake = SkyGazeFakeFirestoreService(ids: postIDs(1 ... 25))
        fake.failingCallIndexes = [1]
        let (viewModel, _) = makeViewModel(fake, pageSize: 10)
        await viewModel.loadIfNeeded(viewerId: nil)
        await settleAndWait(viewModel, .post("post-060"))

        XCTAssertNil(viewModel.pageDidSettle(.post("post-100")))
        XCTAssertNil(viewModel.pageDidSettle(.loadFailed))

        XCTAssertEqual(viewModel.currentPage, .loadFailed)
        XCTAssertEqual(fake.calls.count, 2)
        XCTAssertEqual(viewModel.pages, postPages(postIDs(1 ... 10)) + [.loadFailed])
    }

    /// やり直しの間は .loadFailed を残して読み込み中にし、直ったら新しい投稿に置き換えて、その先頭へ移る
    func testRetryLoadMore_やり直しで直りloadFailedが新しい投稿に置き換わり位置も移る() async {
        let fake = SkyGazeFakeFirestoreService(ids: postIDs(1 ... 25))
        fake.failingCallIndexes = [1]
        let gate = SkyGazeCallGate()
        fake.gatesByCallIndex[2] = gate
        let (viewModel, _) = makeViewModel(fake, pageSize: 10)
        await viewModel.loadIfNeeded(viewerId: nil)
        await settleAndWait(viewModel, .post("post-060"))
        XCTAssertNil(viewModel.pageDidSettle(.loadFailed), "前提: やり直すボタンのページへ進む（自動では読まない）")

        let retrying = Task { await viewModel.retryLoadMore() }
        await waitForArrival(at: gate, before: retrying)

        XCTAssertEqual(viewModel.pages.last, .loadFailed, "やり直しの間は残す")
        XCTAssertTrue(viewModel.isLoadingMore)

        gate.open()
        await retrying.value

        XCTAssertEqual(viewModel.pages, postPages(postIDs(1 ... 20)), ".loadFailed は外れて、新しい投稿に置き換わる")
        XCTAssertEqual(viewModel.currentPage, .post("post-110"), "置き換わった最初のページへ移る")
        XCTAssertFalse(viewModel.isLoadingMore)
        XCTAssertEqual(fake.calls.count, 3)
        XCTAssertEqual(fake.calls[2], fake.calls[1], "失敗したページを同じ指定で読み直す")
    }

    /// やり直しもまた失敗したら、.loadFailed のまま（2 つに増やさない）
    func testRetryLoadMore_やり直しもまた失敗したらloadFailedは1つのまま() async {
        let fake = SkyGazeFakeFirestoreService(ids: postIDs(1 ... 25))
        fake.failingCallIndexes = [1, 2]
        let (viewModel, _) = makeViewModel(fake, pageSize: 10)
        await viewModel.loadIfNeeded(viewerId: nil)
        await settleAndWait(viewModel, .post("post-060"))

        await viewModel.retryLoadMore()

        XCTAssertEqual(viewModel.pages, postPages(postIDs(1 ... 10)) + [.loadFailed])
        XCTAssertEqual(viewModel.currentPage, .post("post-060"))
        XCTAssertFalse(viewModel.isLoadingMore)
        XCTAssertEqual(fake.calls.count, 3)
    }

    /// やり直しが「空＋続きあり」で戻ったら、今のページが .loadFailed でなくても、.loadFailed を残したまま読み進める
    func testRetryLoadMore_空と続きありで戻ったらloadFailedを残して読み進める() async {
        // 1 ページ 2 件。post-030 〜 post-080（3 ページ）は全部壊れている＝やり直しの 1 回目は「空＋続きあり」
        let fake = SkyGazeFakeFirestoreService(ids: postIDs(1 ... 12), brokenIDs: Set(postIDs(3 ... 8)))
        fake.failingCallIndexes = [1]
        let (viewModel, _) = makeViewModel(fake, pageSize: 2)
        await viewModel.loadIfNeeded(viewerId: nil)
        await settleAndWait(viewModel, .post("post-020"))
        XCTAssertEqual(viewModel.pages, [.post("post-010"), .post("post-020"), .loadFailed], "前提")

        // 今のページは post-020（後ろに .loadFailed がある）のまま、やり直す
        await viewModel.retryLoadMore()

        XCTAssertEqual(viewModel.pages, postPages(["post-010", "post-020", "post-090", "post-100"]))
        XCTAssertEqual(viewModel.currentPage, .post("post-020"))
        XCTAssertEqual(fake.calls.count, 6, "壊れた 3 ページの後、.loadFailed を置き換える投稿が出るまで読む")
        XCTAssertFalse(viewModel.isLoadingMore)
    }

    // MARK: - 新しい順番

    /// startNewRound で新しい順番を作り、前の並びを捨てて最初から読む
    func testStartNewRound_新しい順番で最初から読む() async {
        let fake = SkyGazeFakeFirestoreService(ids: postIDs(1 ... 5)) // post-010 〜 post-050
        let (viewModel, maker) = makeViewModel(fake, startIDs: ["post-999", "post-025"], pageSize: 10)
        await viewModel.loadIfNeeded(viewerId: nil)
        XCTAssertEqual(viewModel.pages.last, .finished, "前提: 1 巡し終わっている")
        viewModel.pageDidSettle(.finished)

        await viewModel.startNewRound()

        XCTAssertEqual(maker.madeStartIDs, ["post-999", "post-025"], "新しい順番を作る")
        XCTAssertEqual(fake.calls.last, Call(from: "post-025", before: nil, after: nil, limit: 10))
        XCTAssertEqual(phaseName(viewModel.phase), "ready")
        XCTAssertEqual(viewModel.pages, postPages(["post-030", "post-040", "post-050"]))
        XCTAssertEqual(viewModel.currentPage, .post("post-030"), "最初から")
        XCTAssertFalse(viewModel.isLoadingMore)
        XCTAssertNil(viewModel.post(for: .post("post-010")), "前の順番の投稿は捨てる")
    }

    /// 古い順番の読み足しが後から成功で戻っても捨てる。新しい読み込みの印（読み込み中）も消さない
    func testStartNewRound_古い読み込みの成功は捨てて新しい読み込みの印も消さない() async throws {
        let fake = SkyGazeFakeFirestoreService(ids: postIDs(1 ... 25)) // post-010 〜 post-250
        let oldGate = SkyGazeCallGate()
        let newGate = SkyGazeCallGate()
        fake.gatesByCallIndex[1] = oldGate // 古い順番の読み足し
        fake.gatesByCallIndex[3] = newGate // 新しい順番の読み足し
        let (viewModel, _) = makeViewModel(fake, startIDs: ["post-000", "post-155"], pageSize: 10)
        await viewModel.loadIfNeeded(viewerId: nil)

        let oldLoad = try XCTUnwrap(viewModel.pageDidSettle(.post("post-060")))
        await waitForArrival(at: oldGate, before: oldLoad)

        await viewModel.startNewRound()
        XCTAssertEqual(viewModel.pages, postPages(postIDs(16 ... 25)), "前提: 新しい順番の最初のまとまり")
        let newLoad = try XCTUnwrap(viewModel.pageDidSettle(.post("post-210")))
        await waitForArrival(at: newGate, before: newLoad)

        // 古い読み足しを成功で戻す
        oldGate.open()
        await oldLoad.value

        XCTAssertEqual(viewModel.pages, postPages(postIDs(16 ... 25)), "古い順番の続き（post-110 〜）は足さない")
        XCTAssertEqual(viewModel.currentPage, .post("post-210"))
        XCTAssertTrue(viewModel.isLoadingMore, "新しい読み足しの印は消さない")
        XCTAssertNil(viewModel.pageDidSettle(.post("post-220")), "新しい読み足しはまだ走っているので重ねない")
        XCTAssertEqual(fake.calls.count, 4)

        newGate.open()
        await newLoad.value

        XCTAssertEqual(viewModel.pages, postPages(postIDs(16 ... 25) + postIDs(1 ... 10)))
        XCTAssertFalse(viewModel.isLoadingMore)
    }

    /// 古い順番の読み足しが後から失敗で戻っても捨てる。.loadFailed を足さず、新しい読み込みの印も消さない
    func testStartNewRound_古い読み込みの失敗は捨てて新しい読み込みの印も消さない() async throws {
        let fake = SkyGazeFakeFirestoreService(ids: postIDs(1 ... 25))
        fake.failingCallIndexes = [1] // 古い順番の読み足しは、止めた後に失敗する
        let oldGate = SkyGazeCallGate()
        let newGate = SkyGazeCallGate()
        fake.gatesByCallIndex[1] = oldGate
        fake.gatesByCallIndex[3] = newGate
        let (viewModel, _) = makeViewModel(fake, startIDs: ["post-000", "post-155"], pageSize: 10)
        await viewModel.loadIfNeeded(viewerId: nil)

        let oldLoad = try XCTUnwrap(viewModel.pageDidSettle(.post("post-060")))
        await waitForArrival(at: oldGate, before: oldLoad)

        await viewModel.startNewRound()
        let newLoad = try XCTUnwrap(viewModel.pageDidSettle(.post("post-210")))
        await waitForArrival(at: newGate, before: newLoad)

        // 古い読み足しを失敗で戻す
        oldGate.open()
        await oldLoad.value

        XCTAssertEqual(viewModel.pages, postPages(postIDs(16 ... 25)), "古い失敗で .loadFailed を足さない")
        XCTAssertEqual(phaseName(viewModel.phase), "ready")
        XCTAssertTrue(viewModel.isLoadingMore, "新しい読み足しの印は消さない")
        XCTAssertNil(viewModel.pageDidSettle(.post("post-220")), "新しい読み足しはまだ走っているので重ねない")
        XCTAssertEqual(fake.calls.count, 4)

        newGate.open()
        await newLoad.value

        XCTAssertEqual(viewModel.pages, postPages(postIDs(16 ... 25) + postIDs(1 ... 10)))
        XCTAssertFalse(viewModel.isLoadingMore)
    }

    // MARK: - ブロックの一覧（2.2）

    /// ブロックの一覧が読めなければ failed で、投稿は 1 枚も出さず、投稿の読み込みも始めない
    func testLoadIfNeeded_ブロックの一覧が読めなければfailedで投稿を読まない() async {
        let fake = SkyGazeFakeFirestoreService(ids: postIDs(1 ... 25))
        fake.failingBlockedListCallIndexes = [0]
        let (viewModel, _) = makeViewModel(fake, pageSize: 10)

        await viewModel.loadIfNeeded(viewerId: "user-viewer")

        guard case let .failed(error) = viewModel.phase else {
            return XCTFail("failed になるはず: \(phaseName(viewModel.phase))")
        }
        XCTAssertEqual(error as? SkyGazeFeedTestError, .injected)
        XCTAssertTrue(viewModel.pages.isEmpty)
        XCTAssertNil(viewModel.currentPage)
        XCTAssertFalse(viewModel.isLoadingMore)
        XCTAssertTrue(fake.calls.isEmpty, "投稿は読まない（空の一覧に落として進めない）")
        XCTAssertEqual(fake.blockedListRequests, ["user-viewer"])
    }

    /// ブロックの一覧の失敗から retry すると、一覧から読み直して投稿へ進む
    func testRetry_ブロックの一覧の失敗からは一覧から読み直す() async {
        let fake = SkyGazeFakeFirestoreService(ids: postIDs(1 ... 25))
        fake.failingBlockedListCallIndexes = [0]
        let (viewModel, _) = makeViewModel(fake, pageSize: 10)
        await viewModel.loadIfNeeded(viewerId: "user-viewer")

        await viewModel.retry()

        XCTAssertEqual(phaseName(viewModel.phase), "ready")
        XCTAssertEqual(viewModel.pages, postPages(postIDs(1 ... 10)))
        XCTAssertEqual(fake.blockedListRequests, ["user-viewer", "user-viewer"])
        XCTAssertEqual(fake.calls.count, 1)
    }

    /// 一覧が読めた後の投稿の失敗から retry すると、一覧は読み直さず投稿から読む
    func testRetry_一覧が読めた後の投稿の失敗からは投稿から読み直す() async {
        let fake = SkyGazeFakeFirestoreService(ids: postIDs(1 ... 25))
        fake.failingCallIndexes = [0]
        let (viewModel, _) = makeViewModel(fake, pageSize: 10)
        await viewModel.loadIfNeeded(viewerId: "user-viewer")
        XCTAssertEqual(phaseName(viewModel.phase), "failed", "前提")

        await viewModel.retry()

        XCTAssertEqual(phaseName(viewModel.phase), "ready")
        XCTAssertEqual(fake.blockedListRequests.count, 1, "一覧は読み直さない")
        XCTAssertEqual(fake.calls.count, 2)
    }

    /// 圏外で端末の古い写しが成功で返っても、それを一覧にしない。電波が戻った retry でサーバーから読み直した一覧で弾く
    func testRetry_圏外の古い一覧を使わず電波が戻ったら読み直した一覧で弾く() async {
        let fake = SkyGazeFakeFirestoreService(ids: postIDs(1 ... 25), authorByID: ["post-020": "user-x"])
        // 圏外: サーバーからの 1 回目は失敗する。端末の写し（古い口）は、ほかの端末で user-x をブロックする前の一覧で成功する
        fake.failingBlockedListCallIndexes = [0]
        fake.blockedUserIdsResult = ["user-x"]
        fake.staleBlockedUserIdsResult = []
        let (viewModel, _) = makeViewModel(fake, pageSize: 10)

        await viewModel.loadIfNeeded(viewerId: "user-viewer")

        XCTAssertEqual(phaseName(viewModel.phase), "failed", "古い写しを成功と取り違えない")
        XCTAssertTrue(viewModel.pages.isEmpty, "投稿は 0 枚")

        // 電波が戻った
        await viewModel.retry()

        XCTAssertEqual(phaseName(viewModel.phase), "ready", "読み直して並んだ（並びが空のまま緑にならないための確かめ）")
        XCTAssertEqual(
            viewModel.pages,
            postPages(postIDs(1 ... 10).filter { $0 != "post-020" }),
            "ほかの端末でブロックした人（user-x）の投稿は並ばない"
        )
        XCTAssertEqual(fake.blockedListRequests, ["user-viewer", "user-viewer"], "一覧はサーバーから 2 回読んだ")
    }

    /// ゲストはブロックの一覧を読まない
    func testLoadIfNeeded_ゲストはブロックの一覧を読まない() async {
        let fake = SkyGazeFakeFirestoreService(ids: postIDs(1 ... 25))
        let (viewModel, _) = makeViewModel(fake, pageSize: 10)

        await viewModel.loadIfNeeded(viewerId: nil)

        XCTAssertTrue(fake.blockedListRequests.isEmpty)
        XCTAssertEqual(phaseName(viewModel.phase), "ready")
        XCTAssertEqual(viewModel.pages, postPages(postIDs(1 ... 10)))
    }

    /// 一覧の人の投稿は出さない
    func testLoadIfNeeded_一覧の人の投稿は出さない() async {
        let fake = SkyGazeFakeFirestoreService(
            ids: postIDs(1 ... 25),
            authorByID: ["post-020": "user-blocked", "post-050": "user-blocked"]
        )
        fake.blockedUserIdsResult = ["user-blocked"]
        let (viewModel, _) = makeViewModel(fake, pageSize: 10)

        await viewModel.loadIfNeeded(viewerId: "user-viewer")

        XCTAssertEqual(
            viewModel.pages,
            postPages(["post-010", "post-030", "post-040", "post-060", "post-070", "post-080", "post-090", "post-100"])
        )
        XCTAssertEqual(viewModel.currentPage, .post("post-010"))
    }

    /// 一覧の読み込み中に知らせで受けた人も落とさず、新しい順番に替えても残す
    func testHandleUserBlocked_一覧の読み込み中に受けた人も落とさず新しい順番でも残す() async {
        let fake = SkyGazeFakeFirestoreService(ids: postIDs(1 ... 25), authorByID: ["post-030": "user-late"])
        let gate = SkyGazeCallGate()
        fake.blockedListGatesByCallIndex[0] = gate
        let (viewModel, _) = makeViewModel(fake, startIDs: ["post-000", "post-000"], pageSize: 10)

        let load = Task { await viewModel.loadIfNeeded(viewerId: "user-viewer") }
        await waitForArrival(at: gate, before: load)
        XCTAssertNil(viewModel.handleUserBlocked("user-late"), "まだ並びが無いので、抜くものも読むものも無い")
        gate.open()
        await load.value

        let withoutLate = postPages(postIDs(1 ... 10).filter { $0 != "post-030" })
        XCTAssertEqual(viewModel.pages, withoutLate, "読み終わった一覧（空）で、知らせの人を上書きしない")

        await viewModel.startNewRound()

        XCTAssertEqual(fake.blockedListRequests.count, 2, "新しい順番では一覧を読み直す")
        XCTAssertEqual(viewModel.pages, withoutLate, "知らせで受けた人は、新しい順番でも出さない")
    }

    /// 新しい順番では、ブロックの一覧を読み直し、新しい一覧で弾く
    func testStartNewRound_ブロックの一覧を読み直して新しい一覧で弾く() async {
        let fake = SkyGazeFakeFirestoreService(ids: postIDs(1 ... 25), authorByID: ["post-020": "user-x"])
        let (viewModel, _) = makeViewModel(fake, startIDs: ["post-000", "post-000"], pageSize: 10)
        await viewModel.loadIfNeeded(viewerId: "user-viewer")
        XCTAssertTrue(viewModel.pages.contains(.post("post-020")), "前提: 最初の一覧は空")

        // ほかの端末でブロックした
        fake.blockedUserIdsResult = ["user-x"]
        await viewModel.startNewRound()

        XCTAssertEqual(fake.blockedListRequests, ["user-viewer", "user-viewer"])
        XCTAssertFalse(viewModel.pages.contains(.post("post-020")))
    }

    /// 一覧の読み込み中に新しい順番に替わったら、古い一覧の読み込みが後から成功で戻っても捨てる（古い順番の投稿を読まない）
    func testStartNewRound_古い一覧の読み込みの成功は捨てる() async {
        let fake = SkyGazeFakeFirestoreService(ids: postIDs(1 ... 25))
        let gate = SkyGazeCallGate()
        fake.blockedListGatesByCallIndex[0] = gate
        let (viewModel, _) = makeViewModel(fake, startIDs: ["post-000", "post-155"], pageSize: 10)

        let oldLoad = Task { await viewModel.loadIfNeeded(viewerId: "user-viewer") }
        await waitForArrival(at: gate, before: oldLoad)
        await viewModel.startNewRound()
        XCTAssertEqual(viewModel.pages, postPages(postIDs(16 ... 25)), "前提: 新しい順番の最初のまとまり")

        gate.open()
        await oldLoad.value

        XCTAssertEqual(fake.calls.count, 1, "古い順番の投稿は読まない")
        XCTAssertEqual(viewModel.pages, postPages(postIDs(16 ... 25)))
        XCTAssertEqual(phaseName(viewModel.phase), "ready")
        XCTAssertFalse(viewModel.isLoadingMore)
    }

    /// 一覧の読み込み中に新しい順番に替わったら、古い一覧の読み込みが後から失敗で戻っても捨てる（failed にしない）
    func testStartNewRound_古い一覧の読み込みの失敗は捨てる() async {
        let fake = SkyGazeFakeFirestoreService(ids: postIDs(1 ... 25))
        let gate = SkyGazeCallGate()
        fake.blockedListGatesByCallIndex[0] = gate
        fake.failingBlockedListCallIndexes = [0]
        let (viewModel, _) = makeViewModel(fake, startIDs: ["post-000", "post-155"], pageSize: 10)

        let oldLoad = Task { await viewModel.loadIfNeeded(viewerId: "user-viewer") }
        await waitForArrival(at: gate, before: oldLoad)
        await viewModel.startNewRound()

        gate.open()
        await oldLoad.value

        XCTAssertEqual(phaseName(viewModel.phase), "ready", "古い失敗で failed にしない")
        XCTAssertEqual(viewModel.pages, postPages(postIDs(16 ... 25)))
        XCTAssertEqual(fake.calls.count, 1)
    }

    // MARK: - ブロックの知らせ（2.2）

    /// 注入した通知センターで .userBlocked を受けると、その人の投稿を抜く（知らせの配線）
    func testUserBlocked知らせ_注入した通知センターで受けてその人の投稿を抜く() async {
        let fake = SkyGazeFakeFirestoreService(ids: postIDs(1 ... 25), authorByID: ["post-050": "user-x"])
        let center = NotificationCenter()
        let (viewModel, _) = makeViewModel(fake, pageSize: 10, center: center)
        await viewModel.loadIfNeeded(viewerId: "user-viewer")
        XCTAssertTrue(viewModel.pages.contains(.post("post-050")), "前提")

        center.post(name: .userBlocked, object: nil, userInfo: [Notification.blockedUserIdKey: "user-x"])
        await waitForMainActorTasks { !viewModel.pages.contains(.post("post-050")) }

        XCTAssertFalse(viewModel.pages.contains(.post("post-050")))
        XCTAssertEqual(viewModel.pages.count, 9)
    }

    /// 今の投稿の人をブロックしたら、元の位置の次に残るページへ移る（その人の投稿は全部抜く）
    func testHandleUserBlocked_今の投稿の人をブロックしたら次の残るページへ移る() async {
        let fake = SkyGazeFakeFirestoreService(
            ids: postIDs(1 ... 25),
            authorByID: ["post-030": "user-x", "post-040": "user-x"]
        )
        let (viewModel, _) = makeViewModel(fake, pageSize: 10)
        await viewModel.loadIfNeeded(viewerId: nil)
        XCTAssertNil(viewModel.pageDidSettle(.post("post-030")), "前提: 後ろに 7 枚あるので読み足さない")

        XCTAssertNil(viewModel.handleUserBlocked("user-x"))

        XCTAssertEqual(viewModel.pages, postPages(["post-010", "post-020"] + postIDs(5 ... 10)))
        XCTAssertEqual(viewModel.currentPage, .post("post-050"), "post-040 も抜けたので、その次の post-050 へ")
        XCTAssertNil(viewModel.post(for: .post("post-030")))
        XCTAssertEqual(fake.calls.count, 1)
    }

    /// 今の投稿が並びの最後なら、前に残るページへ移る。読み込み中なら、抜いた後も読み込みを重ねない
    func testHandleUserBlocked_最後の投稿の人なら前へ移り読み込み中は重ねない() async throws {
        // 1 ページ 3 件。最初のまとまりは [010, 020, 030] で、まだ続きがある（満杯まで読めたので）
        let fake = SkyGazeFakeFirestoreService(ids: postIDs(1 ... 3), authorByID: ["post-030": "user-x"])
        let gate = SkyGazeCallGate()
        fake.gatesByCallIndex[1] = gate
        let (viewModel, _) = makeViewModel(fake, pageSize: 3)
        await viewModel.loadIfNeeded(viewerId: nil)

        let loading = try XCTUnwrap(viewModel.pageDidSettle(.post("post-030")))
        await waitForArrival(at: gate, before: loading)

        XCTAssertNil(viewModel.handleUserBlocked("user-x"), "読み込み中なので、後ろが無くなっても重ねない")
        XCTAssertEqual(viewModel.currentPage, .post("post-020"), "次に残るページが無いので前へ")
        XCTAssertEqual(viewModel.pages, postPages(["post-010", "post-020"]))
        XCTAssertEqual(fake.calls.count, 2)

        gate.open()
        await loading.value

        // 走っていた読み込みの戻り（前半の残りも後半も空＝1 巡の終わり）は、抜いた後の並びの末尾に足される
        XCTAssertEqual(viewModel.pages, postPages(["post-010", "post-020"]) + [.finished])
        XCTAssertEqual(viewModel.currentPage, .post("post-020"))
        XCTAssertEqual(fake.calls.count, 3)
    }

    /// 別の人をブロックしても、今のページが残るなら位置はそのまま（その人の投稿は抜く）
    func testHandleUserBlocked_別の人のブロックでは今のページはそのまま() async {
        let fake = SkyGazeFakeFirestoreService(ids: postIDs(1 ... 25), authorByID: ["post-080": "user-y"])
        let (viewModel, _) = makeViewModel(fake, pageSize: 10)
        await viewModel.loadIfNeeded(viewerId: nil)
        XCTAssertNil(viewModel.pageDidSettle(.post("post-030")), "前提")

        XCTAssertNil(viewModel.handleUserBlocked("user-y"))

        XCTAssertFalse(viewModel.pages.contains(.post("post-080")), "効いた証拠: その人の投稿は抜けた")
        XCTAssertEqual(viewModel.currentPage, .post("post-030"), "位置はそのまま")
    }

    /// 読み込みの途中で受けた人の投稿は、後から届いても出さない
    func testHandleUserBlocked_読み込みの途中で受けた人の投稿は届いても出さない() async throws {
        let fake = SkyGazeFakeFirestoreService(
            ids: postIDs(1 ... 25),
            authorByID: ["post-120": "user-z", "post-150": "user-z"]
        )
        let gate = SkyGazeCallGate()
        fake.gatesByCallIndex[1] = gate
        let (viewModel, _) = makeViewModel(fake, pageSize: 10)
        await viewModel.loadIfNeeded(viewerId: nil)

        let loading = try XCTUnwrap(viewModel.pageDidSettle(.post("post-060")))
        await waitForArrival(at: gate, before: loading)
        XCTAssertNil(viewModel.handleUserBlocked("user-z"), "まだ並びに無いので、抜くものは無い")
        gate.open()
        await loading.value

        XCTAssertEqual(
            viewModel.pages,
            postPages(postIDs(1 ... 11) + ["post-130", "post-140"] + postIDs(16 ... 20))
        )
    }

    // MARK: - 全部抜けたとき（2.2）

    /// 1 巡し終わっていて投稿が全部抜けたら empty（.finished も外す）。読まない
    func testHandleUserBlocked_全部抜けて1巡済みならempty() async {
        let fake = SkyGazeFakeFirestoreService(
            ids: postIDs(1 ... 2),
            authorByID: ["post-010": "user-x", "post-020": "user-x"]
        )
        let (viewModel, _) = makeViewModel(fake, startIDs: ["post-999"], pageSize: 3)
        await viewModel.loadIfNeeded(viewerId: nil)
        XCTAssertEqual(viewModel.pages.last, .finished, "前提")

        XCTAssertNil(viewModel.handleUserBlocked("user-x"))

        XCTAssertEqual(phaseName(viewModel.phase), "empty")
        XCTAssertTrue(viewModel.pages.isEmpty)
        XCTAssertNil(viewModel.currentPage)
        XCTAssertEqual(fake.calls.count, 2)
    }

    /// 続きがあって投稿が全部抜けたら、loading に戻して読み、読めた投稿を最初から並べ直す
    func testHandleUserBlocked_全部抜けて続きがあればloadingに戻して読む() async throws {
        let fake = SkyGazeFakeFirestoreService(
            ids: postIDs(1 ... 6),
            authorByID: ["post-010": "user-x", "post-020": "user-x"]
        )
        let (viewModel, _) = makeViewModel(fake, pageSize: 2)
        await viewModel.loadIfNeeded(viewerId: nil)
        XCTAssertEqual(viewModel.pages, postPages(["post-010", "post-020"]), "前提")

        let loading = try XCTUnwrap(viewModel.handleUserBlocked("user-x"))
        XCTAssertEqual(phaseName(viewModel.phase), "loading")
        XCTAssertTrue(viewModel.pages.isEmpty)
        XCTAssertNil(viewModel.currentPage)
        XCTAssertFalse(viewModel.isLoadingMore, "投稿 0 枚からの読み込みは、最初の読み込みと同じ見せ方")
        await loading.value

        XCTAssertEqual(phaseName(viewModel.phase), "ready")
        XCTAssertEqual(viewModel.pages, postPages(["post-030", "post-040"]))
        XCTAssertEqual(viewModel.currentPage, .post("post-030"))
        XCTAssertEqual(fake.calls.count, 2)
    }

    /// 全部抜けた後の読み込みが失敗したら failed で、retry で直る
    func testHandleUserBlocked_全部抜けた後の読み込みが失敗したらfailedでretryで直る() async throws {
        let fake = SkyGazeFakeFirestoreService(
            ids: postIDs(1 ... 6),
            authorByID: ["post-010": "user-x", "post-020": "user-x"]
        )
        fake.failingCallIndexes = [1]
        let (viewModel, _) = makeViewModel(fake, pageSize: 2)
        await viewModel.loadIfNeeded(viewerId: nil)

        let loading = try XCTUnwrap(viewModel.handleUserBlocked("user-x"))
        await loading.value

        guard case let .failed(error) = viewModel.phase else {
            return XCTFail("failed になるはず: \(phaseName(viewModel.phase))")
        }
        XCTAssertEqual(error as? SkyGazeFeedTestError, .injected)
        XCTAssertTrue(viewModel.pages.isEmpty)

        await viewModel.retry()

        XCTAssertEqual(phaseName(viewModel.phase), "ready")
        XCTAssertEqual(viewModel.pages, postPages(["post-030", "post-040"]))
        XCTAssertEqual(fake.calls[2], fake.calls[1], "失敗したページから読み直す")
    }

    /// 末尾が .loadFailed で投稿が全部抜けたら、投稿 0 枚の ready にせず、元のエラーで failed。自動では読まず、retry で続きから
    func testHandleUserBlocked_全部抜けて末尾がloadFailedなら元のエラーでfailed() async {
        let fake = SkyGazeFakeFirestoreService(
            ids: postIDs(1 ... 6),
            authorByID: ["post-010": "user-x", "post-020": "user-x"]
        )
        fake.failingCallIndexes = [1]
        let (viewModel, _) = makeViewModel(fake, pageSize: 2)
        await viewModel.loadIfNeeded(viewerId: nil)
        await settleAndWait(viewModel, .post("post-020"))
        XCTAssertEqual(viewModel.pages, postPages(["post-010", "post-020"]) + [.loadFailed], "前提")

        XCTAssertNil(viewModel.handleUserBlocked("user-x"), "自動では読まない")

        guard case let .failed(error) = viewModel.phase else {
            return XCTFail("failed になるはず: \(phaseName(viewModel.phase))")
        }
        XCTAssertEqual(error as? SkyGazeFeedTestError, .injected, "続きの失敗の元のエラー")
        XCTAssertTrue(viewModel.pages.isEmpty)
        XCTAssertNil(viewModel.currentPage)
        XCTAssertEqual(fake.calls.count, 2)

        await viewModel.retry()

        XCTAssertEqual(phaseName(viewModel.phase), "ready")
        XCTAssertEqual(viewModel.pages, postPages(["post-030", "post-040"]))
        XCTAssertEqual(fake.calls[2], fake.calls[1], "失敗したページから読み直す")
    }

    /// 続きの失敗がやり直しで直った後に投稿が全部抜けたら、前の失敗で failed にせず、loading に戻して読む
    func testHandleUserBlocked_やり直しで直った後に全部抜けたら前の失敗でfailedにしない() async throws {
        let fake = SkyGazeFakeFirestoreService(
            ids: postIDs(1 ... 6),
            authorByID: ["post-010": "user-x", "post-020": "user-x", "post-030": "user-x", "post-040": "user-x"]
        )
        fake.failingCallIndexes = [1]
        let (viewModel, _) = makeViewModel(fake, pageSize: 2)
        await viewModel.loadIfNeeded(viewerId: nil)
        await settleAndWait(viewModel, .post("post-020"))
        await viewModel.retryLoadMore()
        XCTAssertEqual(viewModel.pages, postPages(postIDs(1 ... 4)), "前提: .loadFailed は外れた")

        let loading = try XCTUnwrap(viewModel.handleUserBlocked("user-x"), "続きがあるので読む")
        XCTAssertEqual(phaseName(viewModel.phase), "loading")
        await loading.value

        XCTAssertEqual(phaseName(viewModel.phase), "ready")
        XCTAssertEqual(viewModel.pages, postPages(["post-050", "post-060"]))
        XCTAssertEqual(fake.calls.count, 4)
    }

    /// 続きの失敗の後に新しい順番へ替えてから投稿が全部抜けても、前の順番の失敗で failed にしない
    func testHandleUserBlocked_新しい順番の後に全部抜けたら前の順番の失敗でfailedにしない() async throws {
        let fake = SkyGazeFakeFirestoreService(
            ids: postIDs(1 ... 6),
            authorByID: ["post-010": "user-x", "post-020": "user-x"]
        )
        fake.failingCallIndexes = [1]
        let (viewModel, _) = makeViewModel(fake, startIDs: ["post-000", "post-000"], pageSize: 2)
        await viewModel.loadIfNeeded(viewerId: nil)
        await settleAndWait(viewModel, .post("post-020"))
        XCTAssertEqual(viewModel.pages.last, .loadFailed, "前提: 前の順番で続きが失敗した")
        await viewModel.startNewRound()
        XCTAssertEqual(viewModel.pages, postPages(["post-010", "post-020"]), "前提: 新しい順番の最初のまとまり")

        let loading = try XCTUnwrap(viewModel.handleUserBlocked("user-x"), "続きがあるので読む")
        XCTAssertEqual(phaseName(viewModel.phase), "loading")
        await loading.value

        XCTAssertEqual(phaseName(viewModel.phase), "ready")
        XCTAssertEqual(viewModel.pages, postPages(["post-030", "post-040"]))
    }

    /// 読み込み中に投稿が全部抜けたら、loading に戻して重ねずに待ち、戻ってきた投稿を最初から並べ直す
    func testHandleUserBlocked_読み込み中に全部抜けたらloadingに戻して結果に任せる() async throws {
        let fake = SkyGazeFakeFirestoreService(
            ids: postIDs(1 ... 6),
            authorByID: ["post-010": "user-x", "post-020": "user-x"]
        )
        let gate = SkyGazeCallGate()
        fake.gatesByCallIndex[1] = gate
        let (viewModel, _) = makeViewModel(fake, pageSize: 2)
        await viewModel.loadIfNeeded(viewerId: nil)

        let loading = try XCTUnwrap(viewModel.pageDidSettle(.post("post-020")))
        await waitForArrival(at: gate, before: loading)
        XCTAssertTrue(viewModel.isLoadingMore, "前提: 読み足しの途中")

        XCTAssertNil(viewModel.handleUserBlocked("user-x"), "読み込み中なので、新しく始めない")
        XCTAssertEqual(phaseName(viewModel.phase), "loading")
        XCTAssertTrue(viewModel.pages.isEmpty)
        XCTAssertNil(viewModel.currentPage)
        XCTAssertFalse(viewModel.isLoadingMore, "投稿 0 枚からの読み込みは、最初の読み込みと同じ見せ方")

        gate.open()
        await loading.value

        XCTAssertEqual(phaseName(viewModel.phase), "ready")
        XCTAssertEqual(viewModel.pages, postPages(["post-030", "post-040"]))
        XCTAssertEqual(viewModel.currentPage, .post("post-030"))
        XCTAssertEqual(fake.calls.count, 2)
    }

    // MARK: - 抜いた後の読み足し（2.2）

    /// 抜いた後、今のページの後ろに進めるページが無く、続きがあるなら読み足す
    func testHandleUserBlocked_抜けて後ろが無くなったら読み足す() async throws {
        let fake = SkyGazeFakeFirestoreService(ids: postIDs(1 ... 6), authorByID: ["post-020": "user-x"])
        let (viewModel, _) = makeViewModel(fake, pageSize: 2)
        await viewModel.loadIfNeeded(viewerId: nil)
        XCTAssertEqual(viewModel.currentPage, .post("post-010"), "前提: 後ろに post-020 の 1 枚")

        let loading = try XCTUnwrap(viewModel.handleUserBlocked("user-x"))
        XCTAssertEqual(viewModel.pages, [.post("post-010")])
        XCTAssertTrue(viewModel.isLoadingMore)
        await loading.value

        XCTAssertEqual(viewModel.pages, postPages(["post-010", "post-030", "post-040"]))
        XCTAssertEqual(viewModel.currentPage, .post("post-010"))
        XCTAssertEqual(fake.calls.count, 2)
    }

    /// 末尾が .loadFailed なら、抜いて今のページがそこへ移っても、自動では読まない
    func testHandleUserBlocked_末尾がloadFailedなら抜けても自動では読まない() async {
        let fake = SkyGazeFakeFirestoreService(ids: postIDs(1 ... 6), authorByID: ["post-020": "user-x"])
        fake.failingCallIndexes = [1]
        let (viewModel, _) = makeViewModel(fake, pageSize: 2)
        await viewModel.loadIfNeeded(viewerId: nil)
        await settleAndWait(viewModel, .post("post-020"))
        XCTAssertEqual(viewModel.pages, postPages(["post-010", "post-020"]) + [.loadFailed], "前提")

        XCTAssertNil(viewModel.handleUserBlocked("user-x"))

        XCTAssertEqual(viewModel.pages, [.post("post-010"), .loadFailed])
        XCTAssertEqual(viewModel.currentPage, .loadFailed, "次に残るページ（.loadFailed）へ")
        XCTAssertEqual(fake.calls.count, 2)
    }

    /// 1 巡し終わった後に一部だけ抜けて、今のページが .finished へ移っても、読み込みを始めない
    ///
    /// 通信の回数では確かめない（1 巡し終わった順番は読まずに「続きなし」を返すので、読み込みを始めても回数は増えない）。
    /// 確かめるのは、読み込みを始めなかったこと（戻りが nil）。
    func testHandleUserBlocked_1巡済みで一部だけ抜けても読み込みを始めない() async {
        // startID がどの ID より後ろ＝前半は空、後半で 2 件を読んで 1 巡が終わる
        let fake = SkyGazeFakeFirestoreService(ids: postIDs(1 ... 2), authorByID: ["post-020": "user-x"])
        let (viewModel, _) = makeViewModel(fake, startIDs: ["post-999"], pageSize: 3)
        await viewModel.loadIfNeeded(viewerId: nil)
        XCTAssertNil(viewModel.pageDidSettle(.post("post-020")), "前提: 1 巡した後は読まない")
        XCTAssertEqual(viewModel.pages, [.post("post-010"), .post("post-020"), .finished], "前提")
        XCTAssertEqual(viewModel.currentPage, .post("post-020"), "前提")

        XCTAssertNil(viewModel.handleUserBlocked("user-x"), "末尾が .finished なので、後ろが無くなっても読み込みを始めない")

        XCTAssertEqual(viewModel.pages, [.post("post-010"), .finished])
        XCTAssertEqual(viewModel.currentPage, .finished, "次に残るページ（.finished）へ")
    }

    // MARK: - 詳細画面を閉じた後の読み直し（2.2）

    /// 読めて公開のままなら、投稿を差し替える（並びと位置は変えない）
    func testRefreshPost_読めて公開のままなら差し替える() async {
        let (viewModel, fake) = await makeLoadedViewModelForRefresh()
        fake.fetchPostResults["post-050"] = .success(makePost(id: "post-050", caption: "新しいひとこと"))

        await viewModel.refreshPost(id: "post-050")

        XCTAssertEqual(viewModel.post(for: .post("post-050"))?.caption, "新しいひとこと")
        XCTAssertEqual(viewModel.pages, postPages(postIDs(1 ... 10)))
        XCTAssertEqual(viewModel.currentPage, .post("post-030"))
        XCTAssertEqual(fake.fetchPostRequests, ["post-050"], "読むのは 1 回")
    }

    /// 消えた投稿（見つからない）は抜く。今のページなら次へ移る
    func testRefreshPost_見つからなければ抜いて次へ移る() async {
        let (viewModel, fake) = await makeLoadedViewModelForRefresh()
        fake.fetchPostResults["post-030"] = .failure(FirestoreServiceError.notFound)

        await viewModel.refreshPost(id: "post-030")

        XCTAssertFalse(viewModel.pages.contains(.post("post-030")))
        XCTAssertEqual(viewModel.currentPage, .post("post-040"))
        XCTAssertNil(viewModel.post(for: .post("post-030")))
    }

    /// 読めない（権限がない）で返っても抜く（判断は PostAvailability に任せる）
    func testRefreshPost_権限がないで返っても抜く() async {
        let (viewModel, fake) = await makeLoadedViewModelForRefresh()
        let denied = NSError(domain: FirestoreErrorDomain, code: FirestoreErrorCode.permissionDenied.rawValue)
        fake.fetchPostResults["post-050"] = .failure(FirestoreServiceError.fetchFailed(denied))

        await viewModel.refreshPost(id: "post-050")

        XCTAssertFalse(viewModel.pages.contains(.post("post-050")))
        XCTAssertEqual(viewModel.currentPage, .post("post-030"), "今のページではないので位置はそのまま")
    }

    /// 公開でなくなっていたら抜く
    func testRefreshPost_公開でなくなっていたら抜く() async {
        let (viewModel, fake) = await makeLoadedViewModelForRefresh()
        fake.fetchPostResults["post-050"] = .success(makePost(id: "post-050", visibility: .followers))

        await viewModel.refreshPost(id: "post-050")

        XCTAssertFalse(viewModel.pages.contains(.post("post-050")))
        XCTAssertNil(viewModel.post(for: .post("post-050")))
    }

    /// 読めて公開のままでも、ブロックした人の投稿（canShow が false）なら抜く
    func testRefreshPost_ブロックした人の投稿なら抜く() async {
        // 一覧の user-x は、最初に並べた投稿（user-sky のもの）には関係しない。読み直した中身が user-x のものだった
        let (viewModel, fake) = await makeLoadedViewModelForRefresh(blockedUserIds: ["user-x"])
        XCTAssertTrue(viewModel.pages.contains(.post("post-050")), "前提")
        fake.fetchPostResults["post-050"] = .success(makePost(id: "post-050", userId: "user-x"))

        await viewModel.refreshPost(id: "post-050")

        XCTAssertFalse(viewModel.pages.contains(.post("post-050")))
        XCTAssertNil(viewModel.post(for: .post("post-050")))
        XCTAssertEqual(viewModel.currentPage, .post("post-030"))
    }

    /// 頼んだ ID と違う投稿が返ったら、壊れた投稿として抜く（差し替えない）
    func testRefreshPost_頼んだIDと違う投稿が返ったら抜く() async {
        let (viewModel, fake) = await makeLoadedViewModelForRefresh()
        fake.fetchPostResults["post-050"] = .success(makePost(id: "post-other", caption: "別の投稿"))

        await viewModel.refreshPost(id: "post-050")

        XCTAssertFalse(viewModel.pages.contains(.post("post-050")))
        XCTAssertNil(viewModel.post(for: .post("post-050")), "差し替えない")
        XCTAssertFalse(viewModel.pages.contains(.post("post-other")))
        XCTAssertEqual(viewModel.currentPage, .post("post-030"))
    }

    /// 待っている間に読み足しが走っても（順番は同じ）、差し替えは反映される
    func testRefreshPost_待つ間に読み足しが走っても差し替えは反映される() async throws {
        let (viewModel, fake) = await makeLoadedViewModelForRefresh()
        fake.fetchPostResults["post-050"] = .success(makePost(id: "post-050", caption: "新しいひとこと"))
        let gate = SkyGazeCallGate()
        fake.fetchPostGatesByCallIndex[0] = gate

        let refreshing = Task { await viewModel.refreshPost(id: "post-050") }
        await waitForArrival(at: gate, before: refreshing)
        // 待っている間に読み足しが始まって終わる（読み込みの世代は進むが、順番は同じ）
        let loading = try XCTUnwrap(viewModel.pageDidSettle(.post("post-060")))
        await loading.value
        XCTAssertEqual(viewModel.pages, postPages(postIDs(1 ... 20)), "前提: 読み足しが済んだ")
        gate.open()
        await refreshing.value

        XCTAssertEqual(viewModel.post(for: .post("post-050"))?.caption, "新しいひとこと")
        XCTAssertEqual(viewModel.pages, postPages(postIDs(1 ... 20)))
    }

    /// 電波などの失敗では、抜かずに残す（前の中身のまま）
    func testRefreshPost_電波の失敗では抜かずに残す() async {
        let (viewModel, fake) = await makeLoadedViewModelForRefresh()
        let offline = NSError(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet)
        fake.fetchPostResults["post-050"] = .failure(FirestoreServiceError.fetchFailed(offline))

        await viewModel.refreshPost(id: "post-050")

        XCTAssertEqual(viewModel.pages, postPages(postIDs(1 ... 10)))
        XCTAssertEqual(viewModel.post(for: .post("post-050"))?.id, "post-050")
        XCTAssertEqual(fake.fetchPostRequests, ["post-050"])
    }

    /// 並びに無い ID なら通信しない
    func testRefreshPost_並びに無いIDなら通信しない() async {
        let (viewModel, fake) = await makeLoadedViewModelForRefresh()

        await viewModel.refreshPost(id: "post-999")

        XCTAssertTrue(fake.fetchPostRequests.isEmpty)
    }

    /// 待っている間に抜けた投稿は、読めて戻ってきても足し直さない
    func testRefreshPost_待つ間に抜けた投稿は足し直さない() async {
        let (viewModel, fake) = await makeLoadedViewModelForRefresh(authorByID: ["post-050": "user-x"])
        fake.fetchPostResults["post-050"] = .success(makePost(id: "post-050", caption: "新しいひとこと"))
        let gate = SkyGazeCallGate()
        fake.fetchPostGatesByCallIndex[0] = gate

        let refreshing = Task { await viewModel.refreshPost(id: "post-050") }
        await waitForArrival(at: gate, before: refreshing)
        viewModel.handleUserBlocked("user-x")
        XCTAssertFalse(viewModel.pages.contains(.post("post-050")), "前提: 待つ間に抜けた")
        gate.open()
        await refreshing.value

        XCTAssertFalse(viewModel.pages.contains(.post("post-050")))
        XCTAssertNil(viewModel.post(for: .post("post-050")), "中身も足し直さない")
    }

    /// 待っている間に新しい順番に替わったら、結果を捨てる（新しい順番に同じ投稿があっても抜かない）
    func testRefreshPost_新しい順番に替わっていたら結果を捨てる() async {
        let fake = SkyGazeFakeFirestoreService(ids: postIDs(1 ... 25))
        let (viewModel, _) = makeViewModel(fake, startIDs: ["post-000", "post-045"], pageSize: 10)
        await viewModel.loadIfNeeded(viewerId: "user-viewer")
        fake.fetchPostResults["post-050"] = .failure(FirestoreServiceError.notFound)
        let gate = SkyGazeCallGate()
        fake.fetchPostGatesByCallIndex[0] = gate

        let refreshing = Task { await viewModel.refreshPost(id: "post-050") }
        await waitForArrival(at: gate, before: refreshing)
        await viewModel.startNewRound()
        XCTAssertEqual(viewModel.currentPage, .post("post-050"), "前提: 新しい順番にも同じ投稿がある")
        gate.open()
        await refreshing.value

        XCTAssertTrue(viewModel.pages.contains(.post("post-050")), "古い順番での読み直しの結果で抜かない")
        XCTAssertEqual(viewModel.currentPage, .post("post-050"))
    }

    // MARK: - 呼び手の取り消し

    /// loadIfNeeded を呼んだ側（画面の .task）が読み込みの途中で取り消されても、読み込みは取り消されずに続き、ready になる
    ///
    /// 偽物は取り消されても throw しないので、ready だけを見ると、取り消しが読み込みに伝わっていても緑になる。
    /// そこで、止め具から再開した時点の取り消しの印（偽物の記録）も見る。
    func testLoadIfNeeded_呼んだ側が取り消されても読み込みは続きreadyになる() async {
        let fake = SkyGazeFakeFirestoreService(ids: postIDs(1 ... 25))
        let gate = SkyGazeCallGate()
        fake.gatesByCallIndex[0] = gate
        let (viewModel, _) = makeViewModel(fake, pageSize: 10)

        let caller = Task { await viewModel.loadIfNeeded(viewerId: nil) }
        await waitForArrival(at: gate, before: caller)
        // 読み込みの途中で、別のタブへ移った（画面の .task が取り消された）
        caller.cancel()
        gate.open()
        await caller.value

        XCTAssertEqual(fake.wasCancelledOnResumeByCallIndex[0], false, "呼び手の取り消しは、読み込みに伝わらない")
        XCTAssertEqual(phaseName(viewModel.phase), "ready")
        XCTAssertEqual(viewModel.pages, postPages(postIDs(1 ... 10)))
    }

    /// retry を呼んだ側が読み込みの途中で取り消されても、やり直しの読み込みは取り消されずに続き、ready になる
    func testRetry_呼んだ側が取り消されても読み込みは続きreadyになる() async {
        let fake = SkyGazeFakeFirestoreService(ids: postIDs(1 ... 25))
        fake.failingCallIndexes = [0]
        let gate = SkyGazeCallGate()
        fake.gatesByCallIndex[1] = gate // やり直しの読み取りで止める
        let (viewModel, _) = makeViewModel(fake, pageSize: 10)
        await viewModel.loadIfNeeded(viewerId: nil)
        XCTAssertEqual(phaseName(viewModel.phase), "failed", "前提")

        let caller = Task { await viewModel.retry() }
        await waitForArrival(at: gate, before: caller)
        // やり直しの途中で、別のタブへ移った
        caller.cancel()
        gate.open()
        await caller.value

        XCTAssertEqual(fake.wasCancelledOnResumeByCallIndex[1], false, "呼び手の取り消しは、やり直しの読み込みに伝わらない")
        XCTAssertEqual(phaseName(viewModel.phase), "ready")
        XCTAssertEqual(viewModel.pages, postPages(postIDs(1 ... 10)))
    }

    // MARK: - 本番の既定値

    /// makeFeed を渡さない（本番の）VM では、新しい順番のたびに始まりの位置が変わる
    func testStartNewRound_本番の既定では順番ごとに始まりの位置が変わる() async throws {
        // 投稿は 1 ページ（20 件）に満たない数。始まりの位置がどこでも、1 回目の読み取りで後ろに進めるページができる
        let fake = SkyGazeFakeFirestoreService(ids: postIDs(1 ... 3))
        let viewModel = SkyGazeViewModel(firestoreService: fake, notificationCenter: NotificationCenter())

        await viewModel.loadIfNeeded(viewerId: nil)
        await viewModel.startNewRound()

        // 順番の始まり＝前半の最初のページ（始まりの位置があり、続きの起点が無い呼び出し）だけを比べる
        let roundStarts = fake.calls.filter { $0.from != nil && $0.after == nil }.compactMap(\.from)
        XCTAssertEqual(roundStarts.count, 2, "前提: 順番を 2 回始めた（空どうしの一致で緑にならないための確かめ）")
        let first = try XCTUnwrap(roundStarts.first)
        let second = try XCTUnwrap(roundStarts.last)
        XCTAssertNotEqual(first, second, "新しい順番では、始まりの位置を作り直す")
    }

    // MARK: - Helpers

    /// 見本の投稿 ID を作る（SkyGazeFeedTests と同じ作り方。`n` → "post-<n×10 の 3 桁>"）
    func postIDs(_ range: ClosedRange<Int>) -> [String] {
        range.map { String(format: "post-%03d", $0 * 10) }
    }

    /// 投稿 ID の並びを、投稿のページの並びにする
    func postPages(_ ids: [String]) -> [SkyGazePage] {
        ids.map { .post($0) }
    }

    /// 試験用の VM を作る
    /// - Parameters:
    ///   - fake: 偽物の Firestore（新しい順番でも同じ偽物を使う）
    ///   - startIDs: 順番を作るたびに先頭から 1 つずつ使う始まりの位置（最後の 1 つは使い回す）
    ///   - pageSize: 1 ページの件数
    ///   - center: `.userBlocked` を購読する通知センター（既定はケースごとに新しく作る＝ほかの試験の知らせを受けない）
    /// - Returns: VM と、順番を作った記録
    func makeViewModel(
        _ fake: SkyGazeFakeFirestoreService,
        startIDs: [String] = ["post-000"],
        pageSize: Int,
        center: NotificationCenter = NotificationCenter()
    ) -> (viewModel: SkyGazeViewModel, maker: SkyGazeFeedMaker) {
        let maker = SkyGazeFeedMaker(startIDs: startIDs, pageSize: pageSize)
        let viewModel = SkyGazeViewModel(
            firestoreService: fake,
            notificationCenter: center,
            makeFeed: { maker.make($0) }
        )
        return (viewModel, maker)
    }

    /// 読み直しの試験の出発点: ログイン中に最初のまとまり（post-010 〜 post-100）を読み、post-030 で止まっている
    private func makeLoadedViewModelForRefresh(
        authorByID: [String: String] = [:],
        blockedUserIds: [String] = []
    ) async -> (viewModel: SkyGazeViewModel, fake: SkyGazeFakeFirestoreService) {
        let fake = SkyGazeFakeFirestoreService(ids: postIDs(1 ... 25), authorByID: authorByID)
        fake.blockedUserIdsResult = blockedUserIds
        let (viewModel, _) = makeViewModel(fake, pageSize: 10)
        await viewModel.loadIfNeeded(viewerId: "user-viewer")
        XCTAssertNil(viewModel.pageDidSettle(.post("post-030")), "前提: 後ろに 7 枚あるので読み足さない")
        return (viewModel, fake)
    }

    /// 読み直し（fetchPost）で返す投稿を作る（偽物が並べる投稿と同じ中身。違いは引数で渡す）
    private func makePost(
        id: String,
        userId: String = "user-sky",
        caption: String? = nil,
        visibility: Visibility = .public
    ) -> Post {
        Post(
            id: id,
            userId: userId,
            images: [ImageInfo(url: "https://example.com/image.jpg", width: 1024, height: 768, order: 0)],
            caption: caption,
            visibility: visibility
        )
    }

    /// ページを止める。読み足しが始まったら、終わるまで待つ
    /// - Returns: 読み足しを始めたか
    @discardableResult
    func settleAndWait(_ viewModel: SkyGazeViewModel, _ page: SkyGazePage) async -> Bool {
        guard let load = viewModel.pageDidSettle(page) else { return false }
        await load.value
        return true
    }

    /// 偽物が止め具に着くまで待つ。読み込みが止め具に着かずに終わったら、待つのをやめて失敗にする
    ///
    /// 実装を壊したとき（わざと壊す確かめ）に、着かない止め具を待ち続けて試験が止まったままにならないため。
    /// - Parameters:
    ///   - gate: 待つ止め具
    ///   - load: その止め具に着くはずの読み込み
    private func waitForArrival(
        at gate: SkyGazeCallGate,
        before load: Task<Void, Never>,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        // 読み込みが終わったら、着いていなくても待つのをやめる（着いた後に終わったときは何も起きない）
        Task {
            await load.value
            gate.stopWaitingForArrival()
        }
        let arrived = await gate.waitForArrival()
        if !arrived {
            XCTFail("読み込みが止め具に着かずに終わった", file: file, line: line)
        }
    }

    /// 状態の名前（`SkyGazePhase` は Equatable でないので、名前で見比べる）
    func phaseName(_ phase: SkyGazePhase) -> String {
        switch phase {
        case .loading:
            "loading"
        case .ready:
            "ready"
        case .empty:
            "empty"
        case .failed:
            "failed"
        }
    }
}

// MARK: - 順番を作る係

/// 試験用の順番（SkyGazeFeed）を作る係。作るたびに始まりの位置を記録する
///
/// 並べ替えはしない（ID の順のまま）。並びの期待を ID の順でそのまま書けるようにするため。
@MainActor
final class SkyGazeFeedMaker {
    /// これから使う始まりの位置（先頭から 1 つずつ使い、最後の 1 つは使い回す）
    private var remainingStartIDs: [String]
    /// 1 ページの件数
    private let pageSize: Int
    /// 作った順番の始まりの位置（作った順）
    private(set) var madeStartIDs: [String] = []

    init(startIDs: [String], pageSize: Int) {
        precondition(!startIDs.isEmpty, "始まりの位置を 1 つ以上渡す")
        remainingStartIDs = startIDs
        self.pageSize = pageSize
    }

    /// 順番を 1 つ作る
    func make(_ service: FirestoreServiceProtocol) -> SkyGazeFeed {
        let startID = remainingStartIDs.count > 1 ? remainingStartIDs.removeFirst() : remainingStartIDs[0]
        madeStartIDs.append(startID)
        return SkyGazeFeed(firestoreService: service, startID: startID, shuffle: { $0 }, pageSize: pageSize)
    }
}
