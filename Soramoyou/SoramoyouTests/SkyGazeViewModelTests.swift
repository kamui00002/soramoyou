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

    // MARK: - Helpers

    /// 見本の投稿 ID を作る（SkyGazeFeedTests と同じ作り方。`n` → "post-<n×10 の 3 桁>"）
    private func postIDs(_ range: ClosedRange<Int>) -> [String] {
        range.map { String(format: "post-%03d", $0 * 10) }
    }

    /// 投稿 ID の並びを、投稿のページの並びにする
    private func postPages(_ ids: [String]) -> [SkyGazePage] {
        ids.map { .post($0) }
    }

    /// 試験用の VM を作る
    /// - Parameters:
    ///   - fake: 偽物の Firestore（新しい順番でも同じ偽物を使う）
    ///   - startIDs: 順番を作るたびに先頭から 1 つずつ使う始まりの位置（最後の 1 つは使い回す）
    ///   - pageSize: 1 ページの件数
    /// - Returns: VM と、順番を作った記録
    private func makeViewModel(
        _ fake: SkyGazeFakeFirestoreService,
        startIDs: [String] = ["post-000"],
        pageSize: Int
    ) -> (viewModel: SkyGazeViewModel, maker: SkyGazeFeedMaker) {
        let maker = SkyGazeFeedMaker(startIDs: startIDs, pageSize: pageSize)
        let viewModel = SkyGazeViewModel(firestoreService: fake, makeFeed: { maker.make($0) })
        return (viewModel, maker)
    }

    /// ページを止める。読み足しが始まったら、終わるまで待つ
    /// - Returns: 読み足しを始めたか
    @discardableResult
    private func settleAndWait(_ viewModel: SkyGazeViewModel, _ page: SkyGazePage) async -> Bool {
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
    private func phaseName(_ phase: SkyGazePhase) -> String {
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
private final class SkyGazeFeedMaker {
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
