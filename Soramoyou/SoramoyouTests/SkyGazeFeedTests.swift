//
//  SkyGazeFeedTests.swift
//  SoramoyouTests
//
//  「空を仰ぐ」の読み方（前半 → 後半 → 終わり）の試験 ⭐️
//
//  偽物の Firestore は「投稿の ID の一覧」を持ち、from・before・カーソルを本物と同じ意味で
//  解釈して返す。呼ばれた回数でページを返す形だと、カーソルの渡し忘れや before の付け忘れを
//  見つけられないため。
//

import FirebaseFirestore
import Foundation
@testable import Soramoyou
import XCTest

@MainActor
final class SkyGazeFeedTests: XCTestCase {
    /// 偽物に渡された 1 回分の指定
    private typealias Call = SkyGazeFakeFirestoreService.Call

    // MARK: - 偽物そのもの（ものさしが正しいか）

    /// 見分け用の DocumentSnapshot は、作って捨てても落ちない（他の試験の前提）
    func testMarker_作って捨てても落ちず1つずつ見分けられる() {
        var markers: [DocumentSnapshot] = (0 ..< 3).map { _ in SkyGazeFakeFirestoreService.makeMarker() }
        let identifiers = Set(markers.map { ObjectIdentifier($0) })
        XCTAssertEqual(identifiers.count, 3, "1 つずつ別の実体として見分けられる")

        // ここで解放される（dealloc が走る）。落ちなければよい
        markers.removeAll()
        XCTAssertTrue(markers.isEmpty)
    }

    /// 偽物は from 以上・before 未満・カーソルの次から、を本物と同じ意味で守る
    func testFake_from以上before未満カーソルの次からを守る() async throws {
        let fake = SkyGazeFakeFirestoreService(ids: postIDs(1 ... 5)) // post-010 〜 post-050

        // from は「以上」（ちょうど同じ ID を含む）
        let first = try await fake.fetchPublicPostsByID(from: "post-020", before: nil, limit: 2, lastDocument: nil)
        XCTAssertEqual(first.posts.map(\.id), ["post-020", "post-030"])
        XCTAssertFalse(first.isExhausted)

        // カーソルがあれば from は使わず、カーソルの次から読む
        let next = try await fake.fetchPublicPostsByID(
            from: "post-010",
            before: nil,
            limit: 2,
            lastDocument: first.lastDocument
        )
        XCTAssertEqual(next.posts.map(\.id), ["post-040", "post-050"])
        XCTAssertFalse(next.isExhausted, "満杯まで読めたので、まだ終わりとは言えない")

        // before は「未満」（ちょうど同じ ID を含まない）
        let head = try await fake.fetchPublicPostsByID(from: nil, before: "post-030", limit: 5, lastDocument: nil)
        XCTAssertEqual(head.posts.map(\.id), ["post-010", "post-020"])
        XCTAssertTrue(head.isExhausted)

        // カーソルがあっても before は効く
        let headFirst = try await fake.fetchPublicPostsByID(from: nil, before: "post-040", limit: 1, lastDocument: nil)
        let headNext = try await fake.fetchPublicPostsByID(
            from: nil,
            before: "post-040",
            limit: 5,
            lastDocument: headFirst.lastDocument
        )
        XCTAssertEqual(headNext.posts.map(\.id), ["post-020", "post-030"])
        XCTAssertTrue(headNext.isExhausted)

        XCTAssertEqual(fake.calls.map(\.after), [nil, "post-030", nil, nil, "post-010"])
    }

    // MARK: - 1. 前半 → 後半 → 終わりの順

    /// 前半（startID 以上）→ 後半（startID 未満）→ 終わりの順に読み、渡す範囲とカーソルも正しい
    func testLoadNextBatch_前半から後半へ順に読み終わりで止まる() async throws {
        let fake = SkyGazeFakeFirestoreService(ids: postIDs(1 ... 11)) // post-010 〜 post-110
        let feed = makeFeed(fake, startID: "post-045", pageSize: 3)

        let batches = try await readAll(feed)

        XCTAssertEqual(batches.map { $0.posts.map(\.id) }, [
            ["post-050", "post-060", "post-070"],
            ["post-080", "post-090", "post-100"],
            ["post-110"],
            ["post-010", "post-020", "post-030"],
            ["post-040"],
        ])
        XCTAssertEqual(batches.map(\.hasMore), [true, true, true, true, false], "前半が終わっただけなら続きあり")
        XCTAssertEqual(fake.calls, [
            // 前半: from は startID・before は無し
            Call(from: "post-045", before: nil, after: nil, limit: 3),
            Call(from: "post-045", before: nil, after: "post-070", limit: 3),
            Call(from: "post-045", before: nil, after: "post-100", limit: 3),
            // 後半: 最初のページは前半のカーソルを捨てる。before は続きのページでも必ず渡す
            Call(from: nil, before: "post-045", after: nil, limit: 3),
            Call(from: nil, before: "post-045", after: "post-030", limit: 3),
        ])

        // 1 巡した後にまた呼んでも、読まずに空と「続きなし」
        let afterEnd = try await feed.loadNextBatch { _ in true }
        XCTAssertTrue(afterEnd.posts.isEmpty)
        XCTAssertFalse(afterEnd.hasMore)
        XCTAssertEqual(fake.calls.count, 5, "終わった後は読まない")
    }

    // MARK: - 2. 1 巡で全部が 1 回ずつ

    /// 複数ページにまたがる件数で、1 巡すると全部が 1 回ずつ出る（抜けも重なりもなし）
    func testLoadNextBatch_1巡で全部が1回ずつ出る() async throws {
        let all = postIDs(1 ... 23) // post-010 〜 post-230
        let fake = SkyGazeFakeFirestoreService(ids: all)
        let feed = makeFeed(fake, startID: "post-125", pageSize: 4, shuffle: { $0.reversed() })

        let returned = try await readAll(feed).flatMap { $0.posts.map(\.id) }

        XCTAssertEqual(returned.count, all.count, "抜けも重なりも無い")
        XCTAssertEqual(returned.sorted(), all)
        XCTAssertEqual(Set(returned).count, returned.count, "同じ投稿が二度出ない")
        XCTAssertGreaterThan(fake.calls.count, 4, "複数ページにまたがって読んでいる")
    }

    // MARK: - 3. 境目の ID

    /// startID とちょうど同じ ID の投稿が、抜けず・二度出ない（前半の先頭に 1 回だけ出る）
    func testLoadNextBatch_startIDと同じIDの投稿は抜けず二度出ない() async throws {
        let all = postIDs(1 ... 10) // post-010 〜 post-100
        let fake = SkyGazeFakeFirestoreService(ids: all)
        let feed = makeFeed(fake, startID: "post-050", pageSize: 3)

        let batches = try await readAll(feed)
        let returned = batches.flatMap { $0.posts.map(\.id) }

        XCTAssertEqual(returned.filter { $0 == "post-050" }.count, 1, "境目の投稿は 1 回だけ出る")
        XCTAssertEqual(batches.first?.posts.first?.id, "post-050", "前半（startID 以上）の先頭で出る")
        XCTAssertEqual(returned.sorted(), all)
        let secondHalfCalls = fake.calls.filter { $0.from == nil }
        XCTAssertFalse(secondHalfCalls.isEmpty)
        XCTAssertTrue(secondHalfCalls.allSatisfy { $0.before == "post-050" }, "後半は startID の手前で止める")
    }

    // MARK: - 4. startID の位置と 0 件

    /// startID がどの ID より後でも 1 巡できる（前半は空・後半で全部）
    func testLoadNextBatch_startIDが全IDより後でも1巡できる() async throws {
        let all = postIDs(1 ... 7) // post-010 〜 post-070
        let fake = SkyGazeFakeFirestoreService(ids: all)
        let feed = makeFeed(fake, startID: "post-999", pageSize: 3)

        let batches = try await readAll(feed)

        XCTAssertEqual(batches.flatMap { $0.posts.map(\.id) }, all)
        XCTAssertEqual(batches.first?.posts.map(\.id), ["post-010", "post-020", "post-030"], "空の前半から、同じ呼び出しで後半へ進む")
        XCTAssertEqual(Array(fake.calls.prefix(2)), [
            Call(from: "post-999", before: nil, after: nil, limit: 3),
            Call(from: nil, before: "post-999", after: nil, limit: 3),
        ])
        XCTAssertEqual(batches.last?.hasMore, false)
    }

    /// startID がどの ID より前でも 1 巡できる（前半で全部・後半は空）
    func testLoadNextBatch_startIDが全IDより前でも1巡できる() async throws {
        let all = postIDs(1 ... 7) // post-010 〜 post-070
        let fake = SkyGazeFakeFirestoreService(ids: all)
        let feed = makeFeed(fake, startID: "post-000", pageSize: 3)

        let batches = try await readAll(feed)

        XCTAssertEqual(batches.flatMap { $0.posts.map(\.id) }, all)
        XCTAssertEqual(batches.last?.hasMore, false)
        XCTAssertEqual(fake.calls.last, Call(from: nil, before: "post-000", after: nil, limit: 3), "最後は空の後半を読んで終わる")
    }

    /// 公開の投稿が 0 件なら、空で「続きなし」（既定の位置・既定の件数で）
    func testLoadNextBatch_0件なら空で続きなし() async throws {
        let fake = SkyGazeFakeFirestoreService(ids: [])
        // startID・並べ替え・件数は既定のまま
        let feed = SkyGazeFeed(firestoreService: fake)

        let batch = try await feed.loadNextBatch { _ in true }

        XCTAssertTrue(batch.posts.isEmpty)
        XCTAssertFalse(batch.hasMore)
        XCTAssertEqual(fake.calls.count, 2, "前半と後半を 1 回ずつ読んで終わる")
        let startID = try XCTUnwrap(fake.calls.first?.from, "前半は既定の位置から読む")
        XCTAssertEqual(fake.calls, [
            Call(from: startID, before: nil, after: nil, limit: 20),
            Call(from: nil, before: startID, after: nil, limit: 20),
        ], "前半と後半で同じ位置を使い、既定の件数は 20")
    }

    // MARK: - 5. ちょうど 1 ページの倍数

    /// 件数がちょうど 1 ページの倍数（最後のページが 0 件で返る）でも終われる
    func testLoadNextBatch_件数がページの倍数でも終われる() async throws {
        let all = postIDs(1 ... 8) // post-010 〜 post-080（前半 4 件・後半 4 件）
        let fake = SkyGazeFakeFirestoreService(ids: all)
        let feed = makeFeed(fake, startID: "post-045", pageSize: 2)

        let batches = try await readAll(feed)

        XCTAssertEqual(batches.map { $0.posts.map(\.id) }, [
            ["post-050", "post-060"],
            ["post-070", "post-080"],
            ["post-010", "post-020"], // 前半の 0 件のページから、同じ呼び出しで後半へ
            ["post-030", "post-040"],
            [],
        ])
        XCTAssertEqual(batches.map(\.hasMore), [true, true, true, true, false])
        XCTAssertEqual(fake.calls.count, 6, "前半・後半とも、0 件のページを読んで終わりを知る")
    }

    // MARK: - 6. 壊れた投稿

    /// 壊れた投稿で減ったページ・全部が壊れたページでも「続きあり」のまま読み進める
    func testLoadNextBatch_壊れた投稿のページでも続きありのまま読み進める() async throws {
        let all = postIDs(1 ... 12) // post-010 〜 post-120
        // 1 ページ目は 1 件だけ壊れている。2 ページ目（post-050 〜 post-080）は全部壊れている
        let broken: Set<String> = ["post-020", "post-050", "post-060", "post-070", "post-080"]
        let fake = SkyGazeFakeFirestoreService(ids: all, brokenIDs: broken)
        let feed = makeFeed(fake, startID: "post-000", pageSize: 4)

        let first = try await feed.loadNextBatch { _ in true }
        XCTAssertEqual(first.posts.map(\.id), ["post-010", "post-030", "post-040"])
        XCTAssertTrue(first.hasMore, "4 件読めているので、投稿が 3 件でも続きがある")

        let second = try await feed.loadNextBatch { _ in true }
        XCTAssertEqual(second.posts.map(\.id), ["post-090", "post-100", "post-110", "post-120"], "全部壊れたページを越えて読む")
        XCTAssertTrue(second.hasMore)
        XCTAssertEqual(fake.calls.count, 3)

        let rest = try await readAll(feed)
        XCTAssertEqual(rest.last?.hasMore, false)
        XCTAssertTrue(rest.flatMap(\.posts).isEmpty)
    }

    // MARK: - 7. 判定で全部弾かれるページが続く

    /// 判定で全部弾かれるページが続いたら 3 ページで止まって「続きあり」。次に呼ぶとその続きから読む
    func testLoadNextBatch_弾かれるページが続くと3ページで止まり次はその続きから() async throws {
        let all = postIDs(1 ... 10) // post-010 〜 post-100
        // post-010 〜 post-080（4 ページ分）はブロックした人の投稿
        let blocked = Dictionary(uniqueKeysWithValues: postIDs(1 ... 8).map { ($0, "user-blocked") })
        let fake = SkyGazeFakeFirestoreService(ids: all, authorByID: blocked)
        let feed = makeFeed(fake, startID: "post-000", pageSize: 2)
        let isIncluded: (Post) -> Bool = { $0.userId != "user-blocked" }

        let first = try await feed.loadNextBatch(isIncluded: isIncluded)
        XCTAssertTrue(first.posts.isEmpty)
        XCTAssertTrue(first.hasMore, "上限で止まっただけなので、続きがある")
        XCTAssertEqual(fake.calls.count, PaginatedPostsViewModel.maxPagesPerLoad, "1 回で読むのは 3 ページまで")

        let second = try await feed.loadNextBatch(isIncluded: isIncluded)
        XCTAssertEqual(second.posts.map(\.id), ["post-090", "post-100"])
        XCTAssertTrue(second.hasMore)
        XCTAssertEqual(fake.calls[3].after, "post-060", "3 ページ目の続きから読む")

        let rest = try await readAll(feed, isIncluded: isIncluded)
        XCTAssertEqual(rest.last?.hasMore, false)
        XCTAssertTrue(rest.flatMap(\.posts).isEmpty, "弾いた投稿は返さない")
    }

    /// 3 ページの上限は前半・後半の合計で数える（切り替えで数え直さない）
    func testLoadNextBatch_3ページの上限は前半と後半の合計で数える() async throws {
        let all = postIDs(1 ... 7) // post-010 〜 post-070
        // 前半は post-070 の 1 件だけ。後半の最初の 2 ページ（post-010 〜 post-040）も弾かれる
        let blockedIDs = ["post-070", "post-010", "post-020", "post-030", "post-040"]
        let blocked = Dictionary(uniqueKeysWithValues: blockedIDs.map { ($0, "user-blocked") })
        let fake = SkyGazeFakeFirestoreService(ids: all, authorByID: blocked)
        let feed = makeFeed(fake, startID: "post-065", pageSize: 2)
        let isIncluded: (Post) -> Bool = { $0.userId != "user-blocked" }

        let first = try await feed.loadNextBatch(isIncluded: isIncluded)
        XCTAssertTrue(first.posts.isEmpty)
        XCTAssertTrue(first.hasMore)
        XCTAssertEqual(fake.calls, [
            Call(from: "post-065", before: nil, after: nil, limit: 2),
            Call(from: nil, before: "post-065", after: nil, limit: 2),
            Call(from: nil, before: "post-065", after: "post-020", limit: 2),
        ], "前半 1 ページ＋後半 2 ページの合計 3 ページで止まる")

        let second = try await feed.loadNextBatch(isIncluded: isIncluded)
        XCTAssertEqual(second.posts.map(\.id), ["post-050", "post-060"])
        XCTAssertEqual(fake.calls.last, Call(from: nil, before: "post-065", after: "post-040", limit: 2))
    }

    // MARK: - 8. 途中の失敗

    /// 前半の続きのページで失敗したら throw し、もう一度呼ぶと同じページから続けられる（抜けが出ない）
    func testLoadNextBatch_続きのページで失敗してももう一度呼ぶと同じページから読む() async throws {
        XCTAssertFalse(SkyGazeFeedTestError.injected.isRetryable, "前提: 再試行されない（待ち時間が出ない）エラーを使う")
        let all = postIDs(1 ... 7) // post-010 〜 post-070
        let fake = SkyGazeFakeFirestoreService(ids: all)
        fake.failingCallIndexes = [1]
        let feed = makeFeed(fake, startID: "post-000", pageSize: 3)

        let first = try await feed.loadNextBatch { _ in true }
        XCTAssertEqual(first.posts.map(\.id), ["post-010", "post-020", "post-030"])

        await assertThrowsInjectedError(feed)

        let rest = try await readAll(feed)
        XCTAssertEqual(fake.calls[2], fake.calls[1], "失敗したページを同じ指定で読み直す")
        XCTAssertEqual(fake.calls[1].after, "post-030")
        let returned = first.posts.map(\.id) + rest.flatMap { $0.posts.map(\.id) }
        XCTAssertEqual(returned, all, "抜けも重なりも無い")
        XCTAssertEqual(rest.last?.hasMore, false)
    }

    /// 後半の最初のページで失敗しても、もう一度呼ぶと後半の最初のページから読む
    func testLoadNextBatch_後半の最初のページで失敗してももう一度呼ぶと後半の最初から読む() async throws {
        let all = postIDs(1 ... 4) // post-010 〜 post-040
        let fake = SkyGazeFakeFirestoreService(ids: all)
        // 0: 前半 1 ページ目、1: 前半の 0 件のページ（終わり）、2: 後半の最初のページ ← ここで失敗
        fake.failingCallIndexes = [2]
        let feed = makeFeed(fake, startID: "post-025", pageSize: 2)

        let first = try await feed.loadNextBatch { _ in true }
        XCTAssertEqual(first.posts.map(\.id), ["post-030", "post-040"])

        await assertThrowsInjectedError(feed)

        let rest = try await readAll(feed)
        XCTAssertEqual(fake.calls[2], Call(from: nil, before: "post-025", after: nil, limit: 2))
        XCTAssertEqual(fake.calls[3], fake.calls[2], "後半の最初のページを、カーソル無しで読み直す")
        XCTAssertEqual(rest.flatMap { $0.posts.map(\.id) }, ["post-010", "post-020"])
        XCTAssertEqual(rest.last?.hasMore, false)
    }

    // MARK: - 9. 並べ替え

    /// 並べ替えは 1 ページの中だけに掛かる
    func testLoadNextBatch_並べ替えは1ページの中だけに掛かる() async throws {
        let fake = SkyGazeFakeFirestoreService(ids: postIDs(1 ... 7)) // post-010 〜 post-070
        var shuffleInputs: [[String]] = []
        let feed = makeFeed(fake, startID: "post-000", pageSize: 3, shuffle: { posts in
            shuffleInputs.append(posts.map(\.id))
            return posts.reversed()
        })

        let batches = try await readAll(feed)

        XCTAssertEqual(shuffleInputs, [
            ["post-010", "post-020", "post-030"],
            ["post-040", "post-050", "post-060"],
            ["post-070"],
        ], "並べ替えに渡るのは 1 ページ分ずつ")
        XCTAssertEqual(batches.map { $0.posts.map(\.id) }, [
            ["post-030", "post-020", "post-010"],
            ["post-060", "post-050", "post-040"],
            ["post-070"],
            [],
        ])
    }

    // MARK: - 10. 1 度返した ID

    /// 同じ ID が二度読まれても（ページをまたいでも・同じページの中でも）、二度は返さない
    func testLoadNextBatch_同じIDが二度届いても二度は返さない() async throws {
        // 本物では起きないが、念のための集合の働きを確かめるため、同じ ID を重ねて並べる。
        // 1 ページ目 [010, 010]・2 ページ目 [020, 020] は同じページの中の重なり、
        // 3 ページ目 [020, 030] の 020 はページをまたいだ重なり
        let fake = SkyGazeFakeFirestoreService(
            ids: ["post-010", "post-010", "post-020", "post-020", "post-020", "post-030"]
        )
        let feed = makeFeed(fake, startID: "post-000", pageSize: 2)

        let batches = try await readAll(feed)
        let returned = batches.flatMap { $0.posts.map(\.id) }

        XCTAssertEqual(returned, ["post-010", "post-020", "post-030"])
        XCTAssertEqual(batches.last?.hasMore, false)
    }

    // MARK: - 11. 本番の既定値（毎回違う位置・並べ替え）

    /// 既定の始まりの位置は、作るたびに違い、投稿の ID と同じ大文字の UUID の形
    ///
    /// 大文字の形を確かめるのは、投稿の ID が `UUID().uuidString`（大文字）だから。
    /// 小文字にすると、文字の順が投稿の ID と揃わない（a〜f は数字にも A〜F にも後ろに並ぶ）。
    /// たとえば a〜f で始まる位置はどの投稿の ID より後ろになり、前半が空＝いつも先頭から読む。位置が偏り、ランダムでなくなる。
    func testInit_既定の始まりの位置は作るたびに違う大文字のUUID() async throws {
        let firstFake = SkyGazeFakeFirestoreService(ids: [])
        let secondFake = SkyGazeFakeFirestoreService(ids: [])
        // 始まりの位置・並べ替え・件数は既定のまま
        _ = try await SkyGazeFeed(firestoreService: firstFake).loadNextBatch { _ in true }
        _ = try await SkyGazeFeed(firestoreService: secondFake).loadNextBatch { _ in true }

        let firstFrom = try XCTUnwrap(firstFake.calls.first?.from, "前半は既定の位置から読む")
        let secondFrom = try XCTUnwrap(secondFake.calls.first?.from, "前半は既定の位置から読む")
        XCTAssertNotEqual(firstFrom, secondFrom, "作るたびに違う位置")
        XCTAssertEqual(UUID(uuidString: firstFrom)?.uuidString, firstFrom, "大文字の UUID の形")
        XCTAssertEqual(UUID(uuidString: secondFrom)?.uuidString, secondFrom, "大文字の UUID の形")
    }

    /// 既定の並べ替えは、1 ページの中身を変えずに、順番を読んだ順から変える
    func testLoadNextBatch_既定の並べ替えは中身を変えずに順番を変える() async throws {
        let read = postIDs(1 ... 20) // post-010 〜 post-200（ちょうど既定の 1 ページ分）
        let fake = SkyGazeFakeFirestoreService(ids: read)
        // 並べ替えと件数は既定のまま（始まりの位置だけ固定）
        let feed = SkyGazeFeed(firestoreService: fake, startID: "post-000")

        let batch = try await feed.loadNextBatch { _ in true }
        let returned = batch.posts.map(\.id)

        XCTAssertEqual(fake.calls.count, 1, "前提: 1 ページで読めた")
        XCTAssertEqual(returned.sorted(), read, "中身は同じ（抜けも重なりも無い）")
        XCTAssertNotEqual(returned, read, "順番は読んだ順と違う（偶然一致するのは 20! 分の 1）")
    }

    // MARK: - Helpers

    /// 見本の投稿 ID を作る（`n` → "post-<n×10 の 3 桁>"。例: 1...3 → post-010, post-020, post-030）
    ///
    /// 0 埋めにするのは、文字の順と数の順をそろえるため（"post-10" は "post-2" より前に並ぶ）。
    /// 間を空けるのは、"post-045" のように既存の ID の間に startID を置けるようにするため。
    private func postIDs(_ range: ClosedRange<Int>) -> [String] {
        range.map { String(format: "post-%03d", $0 * 10) }
    }

    /// 試験用の SkyGazeFeed を作る（並べ替えは既定で「並べ替えない」）
    private func makeFeed(
        _ fake: SkyGazeFakeFirestoreService,
        startID: String,
        pageSize: Int,
        shuffle: @escaping ([Post]) -> [Post] = { $0 }
    ) -> SkyGazeFeed {
        SkyGazeFeed(firestoreService: fake, startID: startID, shuffle: shuffle, pageSize: pageSize)
    }

    /// 「続きなし」が返るまで読み続ける（終わらないときは 100 回で打ち切って失敗にする）
    private func readAll(
        _ feed: SkyGazeFeed,
        isIncluded: (Post) -> Bool = { _ in true },
        file: StaticString = #filePath,
        line: UInt = #line
    ) async throws -> [SkyGazeFeed.Batch] {
        var batches: [SkyGazeFeed.Batch] = []
        for _ in 0 ..< 100 {
            let batch = try await feed.loadNextBatch(isIncluded: isIncluded)
            batches.append(batch)
            if !batch.hasMore {
                return batches
            }
        }
        XCTFail("100 回読んでも終わらない", file: file, line: line)
        return batches
    }

    /// 次の読み込みが、偽物が仕込んだエラーで throw することを確かめる
    private func assertThrowsInjectedError(
        _ feed: SkyGazeFeed,
        file: StaticString = #filePath,
        line: UInt = #line
    ) async {
        do {
            _ = try await feed.loadNextBatch { _ in true }
            XCTFail("読み取りの失敗を throw するはず", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? SkyGazeFeedTestError, .injected, file: file, line: line)
        }
    }
}

// MARK: - Fake

/// 試験で使うエラー
enum SkyGazeFeedTestError: Error {
    /// 偽物が仕込んだ読み取りの失敗（`ErrorHandler.isRetryable` は false ＝ 再試行の待ち時間が出ない）
    case injected
    /// 偽物が渡していないカーソルを受け取った
    case unknownCursor
}

/// 投稿の ID の一覧を持ち、本物と同じ意味で範囲とカーソルを解釈する Firestore の偽物 ⭐️
///
/// `fetchPublicPostsByID` の約束（`FirestoreService` と同じ）:
/// - 開始: カーソルがあればその次から（`from` は使わない）。無ければ `from` 以上から（nil なら先頭から）
/// - 終わり: `before` 未満まで（カーソルがあっても必ず効く）
/// - 「続きがあるか」とカーソルは、壊れた投稿も含めて実際に読んだ ID で決める
final class SkyGazeFakeFirestoreService: FirestoreServiceProtocol {
    /// 1 回の読み取りで渡された指定
    struct Call: Equatable {
        let from: String?
        let before: String?
        /// 渡されたカーソルが指す ID（nil ならカーソル無し）
        let after: String?
        let limit: Int
    }

    /// 公開の投稿の ID（ID の昇順）
    private let ids: [String]
    /// 壊れた投稿の ID（読んだ数には入るが、投稿としては返さない）
    private let brokenIDs: Set<String>
    /// 投稿者（指定が無い ID は "user-sky"）
    private let authorByID: [String: String]
    /// ID の位置ごとの見分け用カーソル（強参照で持ち続け、番地の再利用を防ぐ）
    private let markers: [DocumentSnapshot]
    /// カーソルの実体 → ID の位置
    private let indexByMarker: [ObjectIdentifier: Int]

    /// 失敗させる呼び出しの番号（0 始まり）。その番号の呼び出しは、記録した後に throw する
    var failingCallIndexes: Set<Int> = []
    /// 途中で止める呼び出しの番号（0 始まり）→ 止め具。その番号の呼び出しは、記録した後、止め具が開くまで返らない
    ///
    /// 止めるのは失敗の判定より前なので、`failingCallIndexes` と同じ番号にすれば「止めた読み取りを後から失敗させる」も作れる。
    var gatesByCallIndex: [Int: SkyGazeCallGate] = [:]
    /// 呼ばれた順の指定
    private(set) var calls: [Call] = []

    // MARK: ブロックの一覧（fetchBlockedUserIdsFromServer。番号は calls と別に、この読み取りだけで数える）

    /// `fetchBlockedUserIdsFromServer` が返す一覧（読み取りごとに同じものを返す。試験の途中で替えてよい）
    var blockedUserIdsResult: [String] = []
    /// 失敗させるブロックの一覧の読み取りの番号（0 始まり）。記録した後に throw する
    var failingBlockedListCallIndexes: Set<Int> = []
    /// 途中で止めるブロックの一覧の読み取りの番号（0 始まり）→ 止め具（記録の後・失敗の判定の前で止める）
    var blockedListGatesByCallIndex: [Int: SkyGazeCallGate] = [:]
    /// ブロックの一覧を読んだ人の uid（呼ばれた順）
    private(set) var blockedListRequests: [String] = []
    /// 取得元を指定しない古い口（`fetchBlockedUserIds`）が返す一覧（試験の途中で替えてよい）
    ///
    /// 圏外で端末の古い写しが成功として返る形をまねる。番号・失敗・止め具は効かず、いつもこの一覧で成功する。
    /// VM が古い口に戻ると、新しい口に仕込んだ失敗も一覧も効かなくなるので、回帰の試験が赤になる。
    var staleBlockedUserIdsResult: [String] = []

    // MARK: 取り消しの記録（呼び手の取り消しが、読み込みに伝わっていないかを見る）

    /// 止め具から再開した時点で、その読み取りを走らせている Task が取り消されていたか（呼び出しの番号 → 取り消されていたら true）
    ///
    /// `fetchPublicPostsByID` の止め具（`gatesByCallIndex`）を通った呼び出しだけを記録する。
    /// 偽物は取り消されても throw しないので、画面の状態だけでは「取り消しが伝わった」を見分けられない。そのための記録。
    private(set) var wasCancelledOnResumeByCallIndex: [Int: Bool] = [:]

    // MARK: 1 件の読み直し（fetchPost。番号は calls と別に、この読み取りだけで数える）

    /// `fetchPost` の結果（投稿の ID ごと）。決めていない ID を読まれたら試験の失敗にする
    var fetchPostResults: [String: Result<Post, Error>] = [:]
    /// 途中で止める `fetchPost` の番号（0 始まり）→ 止め具（記録の後で止める）
    var fetchPostGatesByCallIndex: [Int: SkyGazeCallGate] = [:]
    /// `fetchPost` で読んだ投稿の ID（呼ばれた順）
    private(set) var fetchPostRequests: [String] = []

    // MARK: 撮った人（fetchPublicProfile。MainActor の上だけで動く）

    /// 読めなかったことにする人の uid（試験の途中で替えてよい）。ここに無い人は読める
    var failingProfileUserIds: Set<String> = []
    /// 途中で止める人の uid → 止め具（その人を読むたびに、記録した後で止める）
    ///
    /// VM は人ごとに並列に読むので、呼ばれる順番は決まらない。番号ではなく人で止める。
    var profileGatesByUserId: [String: SkyGazeCallGate] = [:]
    /// `fetchPublicProfile` で読んだ人の uid（呼ばれた順。順番は決まらないので、人ごとの回数で比べる）
    private(set) var profileRequests: [String] = []

    init(ids: [String], brokenIDs: Set<String> = [], authorByID: [String: String] = [:]) {
        self.ids = ids.sorted()
        self.brokenIDs = brokenIDs
        self.authorByID = authorByID
        let markers = ids.map { _ in SkyGazeFakeFirestoreService.makeMarker() }
        self.markers = markers
        var indexByMarker: [ObjectIdentifier: Int] = [:]
        for (index, marker) in markers.enumerated() {
            indexByMarker[ObjectIdentifier(marker)] = index
        }
        self.indexByMarker = indexByMarker
    }

    func fetchPublicPostsByID(
        from: String?,
        before: String?,
        limit: Int,
        lastDocument: DocumentSnapshot?
    ) async throws -> PostPage {
        let callIndex = calls.count

        // 開始位置: カーソルがあればその次から（from は使わない）、無ければ from 以上から
        let start: Int
        var afterID: String?
        if let lastDocument {
            guard let index = indexByMarker[ObjectIdentifier(lastDocument)] else {
                XCTFail("偽物が渡していないカーソルを受け取った")
                throw SkyGazeFeedTestError.unknownCursor
            }
            start = index + 1
            afterID = ids[index]
        } else if let from {
            start = ids.firstIndex { $0 >= from } ?? ids.count
        } else {
            start = 0
        }
        calls.append(Call(from: from, before: before, after: afterID, limit: limit))

        // 止め具があれば、試験が開けるまでここで待つ（記録の後・失敗の判定の前）
        if let gate = gatesByCallIndex[callIndex] {
            await gate.arriveAndWait()
            // 再開した時点の取り消しを記録する（止め具の前で記録すると、止めている間の取り消しを見落とす）
            wasCancelledOnResumeByCallIndex[callIndex] = Task.isCancelled
        }

        if failingCallIndexes.contains(callIndex) {
            throw SkyGazeFeedTestError.injected
        }

        // 終わりの位置: before 未満まで（カーソルがあっても必ず効かせる）
        let end = before.map { bound in ids.firstIndex { $0 >= bound } ?? ids.count } ?? ids.count
        let upper = min(end, start + limit)
        let readIndices = start < upper ? Array(start ..< upper) : []

        let posts = readIndices
            .map { ids[$0] }
            .filter { !brokenIDs.contains($0) }
            .map { makePost(id: $0) }
        return PostPage(
            posts: posts,
            lastDocument: readIndices.last.map { markers[$0] },
            isExhausted: readIndices.count < limit
        )
    }

    func fetchBlockedUserIdsFromServer(userId: String) async throws -> [String] {
        let callIndex = blockedListRequests.count
        blockedListRequests.append(userId)

        // 止め具があれば、試験が開けるまでここで待つ（記録の後・失敗の判定の前）
        if let gate = blockedListGatesByCallIndex[callIndex] {
            await gate.arriveAndWait()
        }
        if failingBlockedListCallIndexes.contains(callIndex) {
            throw SkyGazeFeedTestError.injected
        }
        return blockedUserIdsResult
    }

    /// 取得元を指定しない古い口。圏外で端末の古い写しが成功として返る形をまねて、`staleBlockedUserIdsResult` を返すだけ
    func fetchBlockedUserIds(userId _: String) async throws -> [String] {
        staleBlockedUserIdsResult
    }

    func fetchPost(postId: String) async throws -> Post {
        let callIndex = fetchPostRequests.count
        fetchPostRequests.append(postId)

        // 止め具があれば、試験が開けるまでここで待つ（記録の後）
        if let gate = fetchPostGatesByCallIndex[callIndex] {
            await gate.arriveAndWait()
        }
        guard let result = fetchPostResults[postId] else {
            XCTFail("fetchPost の結果を決めていない ID を読んだ: \(postId)")
            throw SkyGazeFeedTestError.injected
        }
        return try result.get()
    }

    /// 撮った人の公開プロフィールを返す（何も決めなければ読める。表示名は "名前 <uid>"）
    ///
    /// ⭐️ MainActor に縛る（`MusicPlayerTests` の `ManualMusicCatalog` と同じ考え方）。
    /// VM は人ごとの Task（MainActor）から呼ぶので、記録も止め具も main の上だけで済み、ロックが要らない見込み。
    /// そうなら試験は、決まった回数だけ main に順番を回せば、読み取りが走り終わったことを確かめられる。
    /// ⚠️ プロトコル越しの呼び出しが main の外を経由しないかは、流して確かめるまで見込み。
    ///    外れたら（撮った人の試験が負荷しだいで赤くなったら）、記録をロックで守り、待ちを上限つきに替える。
    @MainActor
    func fetchPublicProfile(userId: String) async throws -> PublicProfile {
        profileRequests.append(userId)

        // 止め具があれば、試験が開けるまでここで待つ（記録の後・失敗の判定の前）
        if let gate = profileGatesByUserId[userId] {
            await gate.arriveAndWait()
        }
        if failingProfileUserIds.contains(userId) {
            throw SkyGazeFeedTestError.injected
        }
        return PublicProfile(id: userId, displayName: "名前 \(userId)")
    }

    /// 中身の無い DocumentSnapshot を作る（カーソルの見分け用）⭐️
    ///
    /// DocumentSnapshot は init が使えず、普通の方法では作れない。そこで `class_createInstance`
    /// （＝ `+alloc` だけして init を呼ばないのと同じ）で器だけを作る。
    /// Firebase 12.6.0 の `Firestore/Source/API/FIRDocumentSnapshot.mm` を読んで、次を確かめた:
    /// - 独自の `dealloc` が無い。後始末は ivar の破棄だけで、中身は C++ の `api::DocumentSnapshot`
    ///   （`shared_ptr`・`DocumentKey`・`optional`・bool 2 つ）、`unique_ptr<Serializer>`、ObjC の参照 1 つ。
    ///   どれも空（既定の構築、または 0 埋め）のまま壊しても安全
    /// - ⚠️ `isEqual:`・`hash`・`documentID` などは中身（空の `firestore_` など）を読むので、落ちうる。
    ///   だから**同一性（`ObjectIdentifier`）だけで見分け**、`==`・`Set`・辞書のキーには入れない
    static func makeMarker() -> DocumentSnapshot {
        guard let marker = class_createInstance(DocumentSnapshot.self, 0) as? DocumentSnapshot else {
            fatalError("見分け用の DocumentSnapshot を作れませんでした")
        }
        return marker
    }

    /// 試験用の公開の投稿を作る
    private func makePost(id: String) -> Post {
        Post(
            id: id,
            userId: authorByID[id] ?? "user-sky",
            images: [ImageInfo(url: "https://example.com/image.jpg", width: 1024, height: 768, order: 0)],
            caption: nil,
            visibility: .public
        )
    }
}

/// 偽物の読み取りを途中で止めておく止め具 ⭐️
///
/// 「読み込み中に重ねない」「古い読み込みが後から戻る」を、時間待ち（sleep）なしで作るためのもの。
/// 試験は `waitForArrival()` で偽物が着くのを待ち、確かめたいことを確かめてから `open()` で進める。
/// 読み込みが止め具に着かずに終わったときは、試験の側が `stopWaitingForArrival()` で待つのをやめる
/// （実装を壊したときに、着かない止め具を待ち続けて試験が止まったままにならないため）。
///
/// 偽物の読み取りは MainActor の外で走る（偽物の型もプロトコルも無印のため）。
/// そこで止め具の状態は MainActor の上だけで触り、偽物の側からは await で乗り移ってくる（取り合いを起こさない）。
@MainActor
final class SkyGazeCallGate {
    /// 偽物が止め具に着いたか
    private var hasArrived = false
    /// 試験の側が、着くのを待つのをやめたか
    private var hasStoppedWaiting = false
    /// 開いたか
    private var isOpen = false
    /// 着くのを待っている試験の側（着いたら true、待つのをやめたら false で戻す）
    private var arrivalWaiters: [CheckedContinuation<Bool, Never>] = []
    /// 開くのを待っている偽物の側
    private var openWaiters: [CheckedContinuation<Void, Never>] = []

    /// 偽物の側: 着いたことを知らせて、開くまで待つ
    func arriveAndWait() async {
        hasArrived = true
        resumeArrivalWaiters(with: true)

        guard !isOpen else { return }
        await withCheckedContinuation { continuation in
            openWaiters.append(continuation)
        }
    }

    /// 試験の側: 偽物が止め具に着くまで待つ
    /// - Returns: 着いたら true。着く前に `stopWaitingForArrival()` されたら false
    func waitForArrival() async -> Bool {
        if hasArrived { return true }
        if hasStoppedWaiting { return false }
        return await withCheckedContinuation { continuation in
            arrivalWaiters.append(continuation)
        }
    }

    /// 試験の側: 着くのを待つのをやめる（読み込みが止め具に着かずに終わったとき）
    func stopWaitingForArrival() {
        hasStoppedWaiting = true
        resumeArrivalWaiters(with: hasArrived)
    }

    /// 着くのを待っている試験の側を、全部戻す
    private func resumeArrivalWaiters(with arrived: Bool) {
        let waiters = arrivalWaiters
        arrivalWaiters = []
        waiters.forEach { $0.resume(returning: arrived) }
    }

    /// 試験の側: 開けて、止めていた読み取りを進める
    func open() {
        isOpen = true
        let waiters = openWaiters
        openWaiters = []
        waiters.forEach { $0.resume() }
    }
}
