//
//  SkyGazeAdStoreTests.swift ⭐️
//  SoramoyouTests
//
//  「空を仰ぐ」の広告を持つ部品を確かめる（sky-gaze 10.5・要件 15 の 13〜16）。
//  読む部品と時計は偽物で、通信しない。本物の広告が読めることは、テスト広告の画面で見る。
//

@testable import Soramoyou
import XCTest

@MainActor
final class SkyGazeAdStoreTests: XCTestCase {
    private var loader: FakeLoader!
    private var clock: Date!
    private var store: SkyGazeAdStore!

    override func setUp() async throws {
        loader = FakeLoader()
        clock = Date(timeIntervalSince1970: 1_000_000)
        store = SkyGazeAdStore(loader: loader, now: { [unowned self] in self.clock })
    }

    /// 知らせが来たときには、読み込み中でなくなり、広告も足し終わっている（知らせの中で並びを直すため）
    func testStateIsReadyWhenCompletionIsCalled() throws {
        var results: [Bool] = []
        store.requestAd { [unowned self] isLoaded in
            results.append(isLoaded)
            XCTAssertFalse(self.store.isLoading)
            XCTAssertEqual(self.store.loadedAdIDs.count, 1)
        }
        XCTAssertTrue(store.isLoading)
        XCTAssertEqual(store.loadedAdIDs, [])
        XCTAssertEqual(results, [])

        let content = try loader.deliver()

        XCTAssertEqual(results, [true])
        let id = try XCTUnwrap(store.loadedAdIDs.first)
        XCTAssertTrue(store.content(for: id) === content)
    }

    /// 読めなければ false を知らせ、また頼める
    func testFailureIsReportedAndTheNextRequestWorks() throws {
        var results: [Bool] = []
        store.requestAd { results.append($0) }
        try loader.fail()
        XCTAssertEqual(results, [false])
        XCTAssertFalse(store.isLoading)
        XCTAssertEqual(store.loadedAdIDs, [])

        store.requestAd { results.append($0) }
        _ = try loader.deliver()
        XCTAssertEqual(results, [false, true])
    }

    /// 読んでいる途中は重ねて読まない。頼んでいない分を「読めなかった」とも知らせない
    func testSecondRequestWhileLoadingIsIgnored() throws {
        store.requestAd { _ in }
        store.requestAd { _ in XCTFail("頼んでいない分の知らせが来た") }
        XCTAssertEqual(loader.loadCount, 1)
        _ = try loader.deliver()
        XCTAssertEqual(store.loadedAdIDs.count, 1)
    }

    /// 2 枚持っていたら読まない。1 枚手放せば、また読む
    func testNeverHoldsMoreThanTwo() throws {
        let first = try loadAd()
        let second = try loadAd()
        XCTAssertEqual(store.loadedAdIDs, [first, second], "読めた順")
        store.requestAd { _ in XCTFail("頼んでいない分の知らせが来た") }
        XCTAssertEqual(loader.loadCount, 2)
        XCTAssertFalse(store.isLoading)

        store.releaseAds([first])

        XCTAssertEqual(store.loadedAdIDs, [second])
        let third = try loadAd()
        XCTAssertEqual(store.loadedAdIDs, [second, third])
    }

    /// 手放したら持っている数からすぐ外れる。中身は、入れ物が使っている間だけ引ける
    func testReleasedContentLivesOnlyWhileTheScreenUsesIt() throws {
        let id = try loadAd()
        var usedByScreen = store.content(for: id)
        XCTAssertNotNil(usedByScreen, "前提")

        store.releaseAds([id])

        XCTAssertEqual(store.loadedAdIDs, [])
        XCTAssertTrue(store.content(for: id) === usedByScreen, "入れ物が映している間は、描き直しても空白にしない")
        usedByScreen = nil
        XCTAssertNil(store.content(for: id), "入れ物が消えたら、広告も残さない")
    }

    /// 後からほかの広告を手放しても、まだ映している広告の中身は引ける
    func testReleasingAnotherAdKeepsTheOneOnScreen() throws {
        let first = try loadAd()
        let second = try loadAd()
        let usedByScreen = store.content(for: first)
        store.releaseAds([first])
        store.releaseAds([second])
        XCTAssertNotNil(usedByScreen)
        XCTAssertTrue(store.content(for: first) === usedByScreen)
        XCTAssertNil(store.content(for: second))
    }

    /// 50 分たった広告だけが古い。数え始めは、頼んだときでなく届いたとき
    func testAdBecomesStaleFiftyMinutesAfterItArrived() throws {
        store.requestAd { _ in }
        clock.addTimeInterval(10 * 60)
        _ = try loader.deliver()
        let first = try XCTUnwrap(store.loadedAdIDs.first)
        clock.addTimeInterval(49 * 60)
        let second = try loadAd()
        XCTAssertEqual(store.staleAdIDs, [])
        clock.addTimeInterval(60)
        XCTAssertEqual(store.staleAdIDs, [first])
        XCTAssertEqual(store.loadedAdIDs, [first, second], "古くなっただけでは手放さない（外すのは並びの側）")
        store.releaseAds([first])
        XCTAssertEqual(store.staleAdIDs, [])
    }

    // MARK: - Private Methods

    /// 1 枚読んで、その ID を返す
    private func loadAd() throws -> SkyGazeAdID {
        store.requestAd { _ in }
        _ = try loader.deliver()
        return try XCTUnwrap(store.loadedAdIDs.last)
    }
}

/// 偽物の読む部品（届く・読めないは試験から起こす）
@MainActor
private final class FakeLoader: SkyGazeAdLoading {
    private(set) var loadCount = 0
    private var completion: (@MainActor (Result<SkyGazeAdContent, Error>) -> Void)?

    func load(completion: @escaping @MainActor (Result<SkyGazeAdContent, Error>) -> Void) {
        loadCount += 1
        self.completion = completion
    }

    @discardableResult
    func deliver() throws -> SkyGazeAdContent {
        let completion = try take()
        let content = SkyGazeAdContent(nativeAd: nil)
        completion(.success(content))
        return content
    }

    func fail() throws {
        try take()(.failure(URLError(.notConnectedToInternet)))
    }

    private func take() throws -> @MainActor (Result<SkyGazeAdContent, Error>) -> Void {
        let taken = try XCTUnwrap(completion, "頼まれていない")
        completion = nil
        return taken
    }
}
