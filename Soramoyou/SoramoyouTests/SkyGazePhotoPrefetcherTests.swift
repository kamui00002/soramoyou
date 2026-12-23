//
//  SkyGazePhotoPrefetcherTests.swift
//  SoramoyouTests
//
//  「空を仰ぐ」の写真の先読みの試験 ⭐️（sky-gaze 5.2）
//
//  確かめること（design.md「写真と余白」「写真の読み方の細かい決め」・要件 12 の 1）:
//  4. 何を先読みするかを決める純関数（`SkyGazePhotoPrefetchPlan.urls`）
//     - 今のページの次の 2 ページだけ
//     - `.finished`・`.loadFailed`（と、URL で読まない写真）を飛ばし、3 ページ目から補わない
//     - 今のページが末尾・nil・並びに無いときは空
//     - 1 枚目だけ（2 枚目以降は読まない）
//     - `.remote` だけ（Storage のパスで読む写真・読み方が決まらない写真は読まない）
//     - 1 枚目が同じ URL の投稿が 2 つ並んでも、1 回だけ
//  5. 先読みを回す部品（`SkyGazePhotoPrefetcher`）: 進んだら要らないものだけ止め、まだ要るものは止めない
//     （通信の代わりで返事を止めておき、取り消された回数と届いた回数を数える）
//     - 同じ URL を 2 回渡しても、先読みする URL は 1 つ
//     - 止めてすぐ戻した URL は、止めた古い先読みの遅れた知らせで「読み終えた」にならない
//
//  期待の URL は、ここに直接書く（入力から作った値どうしを比べると、何もしない実装でも緑になるため）。
//  純関数には、試験用の URL の決まり（policy）を直に渡す（既定の決まりは Firebase の接続情報頼みで、試験では何も通らないことがあるため）。
//

import Kingfisher
@testable import Soramoyou
import XCTest

@MainActor
final class SkyGazePhotoPrefetcherTests: XCTestCase {
    // MARK: - 通す URL の決まり（下の URL に合わせた試験用）

    private let policy = StorageImageURL.Policy(
        scheme: "https",
        host: "firebasestorage.googleapis.com",
        ports: [nil, 443],
        bucket: "demo-bucket.appspot.com"
    )

    // MARK: - 見本の投稿

    /// 公開の本体の URL（`.remote` になる）
    private static func publicURL(_ name: String) -> String {
        "https://firebasestorage.googleapis.com/v0/b/demo-bucket.appspot.com/o/posts%2Fu1%2Fpublic%2F\(name).jpg?alt=media&token=t"
    }

    /// 公開の投稿（写真は渡した名前の順。1 枚目が先頭）
    private static func publicPost(_ id: String, imageNames: [String]) -> Post {
        Post(
            id: id,
            userId: "u1",
            images: imageNames.enumerated().map { index, name in
                ImageInfo(url: publicURL(name), width: 3000, height: 2000, order: index, storagePath: "posts/u1/public/\(name).jpg")
            }
        )
    }

    /// フォロワー限定の投稿（Storage のパスで読む＝`.storage`）
    private static func followersPost(_ id: String) -> Post {
        Post(
            id: id,
            userId: "u1",
            images: [
                ImageInfo(
                    url: "https://firebasestorage.googleapis.com/v0/b/demo-bucket.appspot.com/o/posts%2Fu1%2Ffollowers%2F\(id).jpg?alt=media&token=t",
                    width: 3000,
                    height: 2000,
                    order: 0,
                    storagePath: "posts/u1/followers/\(id).jpg"
                ),
            ],
            visibility: .followers
        )
    }

    /// 読み方が決まらない投稿（決まりに合わない URL・パス無し＝`.unavailable`）
    private static func unavailablePost(_ id: String) -> Post {
        Post(id: id, userId: "u1", images: [ImageInfo(url: "https://example.com/\(id).jpg", width: 10, height: 10, order: 0)])
    }

    /// 写真の無い投稿
    private static func emptyPost(_ id: String) -> Post {
        Post(id: id, userId: "u1", images: [])
    }

    /// 投稿の表（ページから引く口に渡す）
    private static let posts: [String: Post] = [
        "p1": publicPost("p1", imageNames: ["p1a"]),
        "p2": publicPost("p2", imageNames: ["p2a", "p2b"]),
        "p3": publicPost("p3", imageNames: ["p3a"]),
        "p4": publicPost("p4", imageNames: ["p4a"]),
        "f1": followersPost("f1"),
        "u1": unavailablePost("u1"),
        "e1": emptyPost("e1"),
        // 1 枚目が同じ URL の投稿 2 つ（同じ URL を 1 回だけ読むことを見る）
        "d1": publicPost("d1", imageNames: ["dup"]),
        "d2": publicPost("d2", imageNames: ["dup"]),
    ]

    /// 純関数を呼ぶ（ページから投稿を引く口は、上の表を引く）
    private func plan(_ pages: [SkyGazePage], current: SkyGazePage?) -> [String] {
        SkyGazePhotoPrefetchPlan.urls(
            pages: pages,
            currentPage: current,
            post: { page in
                guard case let .post(id) = page else { return nil }
                return Self.posts[id]
            },
            policy: policy
        ).map(\.absoluteString)
    }

    // MARK: - 4. 何を先読みするか（純関数）

    func testPlanReadsOnlyTheNextTwoPages() {
        // p1 にいる → p2・p3 の 1 枚目だけ（p4 は 3 ページ先なので読まない）
        let urls = plan([.post("p1"), .post("p2"), .post("p3"), .post("p4")], current: .post("p1"))
        XCTAssertEqual(urls, [Self.publicURL("p2a"), Self.publicURL("p3a")])
    }

    func testPlanReadsOnlyTheFirstImage() {
        // p2 は 2 枚あるが、1 枚目（p2a）だけ
        let urls = plan([.post("p1"), .post("p2")], current: .post("p1"))
        XCTAssertEqual(urls, [Self.publicURL("p2a")])
    }

    func testPlanSkipsFinishedAndLoadFailedWithoutFillingFromTheThirdPage() {
        // 次が .loadFailed・その次が p3 → p3 だけ（p4 で補わない）
        let afterLoadFailed = plan([.post("p1"), .loadFailed, .post("p3"), .post("p4")], current: .post("p1"))
        XCTAssertEqual(afterLoadFailed, [Self.publicURL("p3a")])

        // 次が p2・その次が .finished → p2 だけ（.finished の後ろの p4 で補わない）
        let beforeFinished = plan([.post("p1"), .post("p2"), .finished, .post("p4")], current: .post("p1"))
        XCTAssertEqual(beforeFinished, [Self.publicURL("p2a")])

        // 次の 2 ページが両方とも投稿でない → 空（3 ページ目の p4 で補わない）
        let bothSkipped = plan([.post("p1"), .finished, .loadFailed, .post("p4")], current: .post("p1"))
        XCTAssertEqual(bothSkipped, [])
    }

    func testPlanReadsOnlyRemotePhotos() {
        // 次がフォロワー限定（.storage）・その次が公開 → 公開だけ。4 ページ目で補わない
        let afterStorage = plan([.post("p1"), .post("f1"), .post("p3"), .post("p4")], current: .post("p1"))
        XCTAssertEqual(afterStorage, [Self.publicURL("p3a")])

        // 読み方が決まらない・写真が無い → 飛ばす（4 ページ目で補わない）
        let unavailableAndEmpty = plan([.post("p1"), .post("u1"), .post("e1"), .post("p4")], current: .post("p1"))
        XCTAssertEqual(unavailableAndEmpty, [])

        // 引けない投稿（表に無い ID）も飛ばす
        let unknown = plan([.post("p1"), .post("missing"), .post("p3"), .post("p4")], current: .post("p1"))
        XCTAssertEqual(unknown, [Self.publicURL("p3a")])
    }

    func testPlanAtTheEndOrWithoutCurrentPageIsEmpty() {
        let pages: [SkyGazePage] = [.post("p1"), .post("p2"), .post("p3")]

        // 末尾から 1 つ手前 → 末尾の 1 ページだけ
        XCTAssertEqual(plan(pages, current: .post("p2")), [Self.publicURL("p3a")])
        // 末尾 → 空
        XCTAssertEqual(plan(pages, current: .post("p3")), [])
        // nil → 空
        XCTAssertEqual(plan(pages, current: nil), [])
        // 並びに無い → 空
        XCTAssertEqual(plan(pages, current: .post("p4")), [])
        // 並びが空 → 空
        XCTAssertEqual(plan([], current: .post("p1")), [])
    }

    func testPlanWithoutPolicyReadsNothing() {
        // 見張り役: 決まりが無い（接続情報が無い）と URL を通さないので、何も先読みしない
        let urls = SkyGazePhotoPrefetchPlan.urls(
            pages: [.post("p1"), .post("p2")],
            currentPage: .post("p1"),
            post: { page in
                guard case let .post(id) = page else { return nil }
                return Self.posts[id]
            },
            policy: nil
        )
        XCTAssertEqual(urls, [])
    }

    func testPlanReadsTheSameFirstPhotoOnlyOnce() {
        // d1・d2 の 1 枚目は同じ URL → 1 回だけ（近い方の d1 の分）
        let urls = plan([.post("p1"), .post("d1"), .post("d2")], current: .post("p1"))
        XCTAssertEqual(urls, [Self.publicURL("dup")])
    }

    // MARK: - 5. 先読みを回す部品

    func testAdvancingStopsOnlyTheUnneededPrefetch() async throws {
        let cache = SkyGazeImageTestKit.makeCache()
        let downloader = SkyGazeImageTestKit.makeDownloader()
        let ledger = SkyGazeImageURLProtocol.ledger
        let urlA = SkyGazeImageTestKit.makeURL("a")
        let urlB = SkyGazeImageTestKit.makeURL("b")
        let urlC = SkyGazeImageTestKit.makeURL("c")
        let data = try SkyGazeImageTestKit.jpeg(width: 300, height: 200)
        // 返事を止めておき、全部「読んでいる途中」にする
        for url in [urlA, urlB, urlC] {
            ledger.register(url, data: data, holdUntilReleased: true)
        }
        let prefetcher = SkyGazePhotoPrefetcher(loading: .current, cache: cache, downloader: downloader)

        // 今のページの次が A・B
        prefetcher.update(targets: [urlA, urlB])
        try await SkyGazeImageTestKit.waitUntil("A・B の先読みが届かない") {
            ledger.startCount(urlA) == 1 && ledger.startCount(urlB) == 1
        }

        // 1 ページ進んで、次が B・C になった → A だけ止め、B は止めない・始め直さない、C を始める
        prefetcher.update(targets: [urlB, urlC])
        try await SkyGazeImageTestKit.waitUntil("A が止まらない・C が始まらない") {
            ledger.cancelCount(urlA) == 1 && ledger.startCount(urlC) == 1
        }
        // 止めた知らせが遅れて届く分を待つ（B が誤って止められていれば、ここまでに数が増える）
        try await Task.sleep(nanoseconds: 300_000_000)

        XCTAssertEqual(ledger.cancelCount(urlB), 0, "まだ要る B の先読みを止めた")
        XCTAssertEqual(ledger.startCount(urlB), 1, "まだ要る B の先読みを始め直した")
        XCTAssertEqual(ledger.cancelCount(urlC), 0)
        XCTAssertEqual(ledger.startCount(urlA), 1, "要らなくなった A をもう一度読んだ")
        XCTAssertEqual(prefetcher.targets, [urlB, urlC])

        // B・C の返事を放すと、両方とも読み終わる（途中で止められていない）
        ledger.release(urlB)
        ledger.release(urlC)
        try await SkyGazeImageTestKit.waitUntil("B・C の先読みが終わらない") {
            prefetcher.hasFinished(urlB) && prefetcher.hasFinished(urlC)
        }
        let processorIdentifier = SkyGazePhotoLoading.current.processor.identifier
        XCTAssertTrue(cache.imageCachedType(forKey: urlB.absoluteString, processorIdentifier: processorIdentifier).cached, "B が表示と同じ鍵でキャッシュに入っていない")
        XCTAssertTrue(cache.imageCachedType(forKey: urlC.absoluteString, processorIdentifier: processorIdentifier).cached, "C が表示と同じ鍵でキャッシュに入っていない")
        XCTAssertFalse(cache.imageCachedType(forKey: urlA.absoluteString, processorIdentifier: processorIdentifier).cached, "止めた A がキャッシュに入った")

        // 読み終えた B がまだ要る間は、同じ URL がまた届いても始め直さない
        prefetcher.update(targets: [urlB, urlC])
        // 読み終えた印が消えていない（始め直すと、新しい先読みに置き換わって、終わりの知らせが届くまで false になる）。待たずにすぐ見る
        XCTAssertTrue(prefetcher.hasFinished(urlB), "読み終えた B を、同じ URL がまた届いたときに始め直した")
        try await Task.sleep(nanoseconds: 200_000_000)
        XCTAssertEqual(ledger.startCount(urlB), 1)
        XCTAssertEqual(ledger.startCount(urlC), 1)

        prefetcher.stopAll()
        XCTAssertEqual(prefetcher.targets, [])
        ledger.release(urlA)
        cache.clearMemoryCache()
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            cache.clearDiskCache { continuation.resume() }
        }
    }

    func testUpdateWithTheSameURLTwiceKeepsOneTarget() async throws {
        let cache = SkyGazeImageTestKit.makeCache()
        let downloader = SkyGazeImageTestKit.makeDownloader()
        let ledger = SkyGazeImageURLProtocol.ledger
        let urlX = SkyGazeImageTestKit.makeURL("x")
        let data = try SkyGazeImageTestKit.jpeg(width: 300, height: 200)
        // 返事を止めておく
        ledger.register(urlX, data: data, holdUntilReleased: true)
        let prefetcher = SkyGazePhotoPrefetcher(loading: .current, cache: cache, downloader: downloader)

        // 同じ URL を 2 回渡す → 先読みする URL は 1 つだけ（近い方の 1 回）
        prefetcher.update(targets: [urlX, urlX])
        // 見張りはこの 1 行（重なりを除かないと、targets に X が 2 回並ぶ）
        XCTAssertEqual(prefetcher.targets, [urlX])
        // 通信も 1 回だけ（ただし、これは重なりを除かなくても、まだ持っていない URL だけを始める決まりで 1 回になる。見張りは上の 1 行）
        try await SkyGazeImageTestKit.waitUntil("X の先読みが届かない") { ledger.startCount(urlX) == 1 }

        // 後片付け
        prefetcher.stopAll()
        ledger.release(urlX)
        cache.clearMemoryCache()
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            cache.clearDiskCache { continuation.resume() }
        }
    }

    func testLateReportFromAStoppedPrefetchDoesNotFinishTheRestartedOne() async throws {
        let cache = SkyGazeImageTestKit.makeCache()
        let downloader = SkyGazeImageTestKit.makeDownloader()
        let ledger = SkyGazeImageURLProtocol.ledger
        let urlA = SkyGazeImageTestKit.makeURL("a")
        let urlB = SkyGazeImageTestKit.makeURL("b")
        let data = try SkyGazeImageTestKit.jpeg(width: 300, height: 200)
        // A・B とも返事を止めておく
        for url in [urlA, urlB] {
            ledger.register(url, data: data, holdUntilReleased: true)
        }
        let prefetcher = SkyGazePhotoPrefetcher(loading: .current, cache: cache, downloader: downloader)

        prefetcher.update(targets: [urlA])
        try await SkyGazeImageTestKit.waitUntil("A の先読みが届かない") { ledger.startCount(urlA) == 1 }
        // A を止めて、待たずにすぐ戻す。間に await を置かない（置くと、古い A の終わりの知らせが「A を忘れている間」に届いて、番号の比べを通らない）
        prefetcher.update(targets: [urlB])
        prefetcher.update(targets: [urlA])
        // 止めた古い A の終わりの知らせが遅れて届く分を待つ。
        // 通信の回数（startCount・cancelCount）は待ちの条件にも期待にも使わない（止めた通信に新しい先読みが相乗りするか、
        // 別の通信になるかは Kingfisher の中の順番しだいで、どちらもありうるため）
        try await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertFalse(prefetcher.hasFinished(urlA), "止めた古い先読みの知らせで、始め直した A が読み終えたことになった")

        // 新しい A の返事を放すと、読み終わる
        ledger.release(urlA)
        try await SkyGazeImageTestKit.waitUntil("始め直した A の先読みが終わらない") { prefetcher.hasFinished(urlA) }

        // 後片付け
        prefetcher.stopAll()
        ledger.release(urlB)
        cache.clearMemoryCache()
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            cache.clearDiskCache { continuation.resume() }
        }
    }
}
