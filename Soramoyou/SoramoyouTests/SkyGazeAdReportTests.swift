//
//  SkyGazeAdReportTests.swift ⭐️
//  SoramoyouTests
//
//  「空を仰ぐ」の広告カードの計測と、フラグが並びへ届く道を確かめる（sky-gaze 10.7・要件 15 の 19・35〜37）。
//  広告は偽物で通信せず、送り先も偽物。SDK が本当に「表示された」「押された」を知らせるかは、テスト広告の画面と実機で見る。
//  フラグの読み方そのものは SkyGazeAdFlagsTests。
//

import Combine
import GoogleMobileAds
@testable import Soramoyou
import SwiftUI
import XCTest

@MainActor
final class SkyGazeAdReportTests: XCTestCase {
    // MARK: - 1 回のまとめ

    private func snapshot(_ page: SkyGazePage?, phase: ScenePhase = .active) -> SkyGazeSession.Snapshot {
        SkyGazeSession.Snapshot(page: page, isSoundOn: false, isChromeHidden: false, scenePhase: phase)
    }

    /// 広告は別々の物だけを数え、見た投稿の数には足さない。最後が投稿なら ended_on_ad は false
    func testAdsAreCountedApartFromSlides() {
        let first = SkyGazeAdID()
        let second = SkyGazeAdID()
        var session = SkyGazeSession()
        session.screenAppeared(snapshot(.post("a")))
        for page: SkyGazePage in [.ad(first), .post("b"), .ad(first), .post("b"), .ad(second), .post("c")] {
            XCTAssertNil(session.changed(to: snapshot(page)))
        }
        let summary = session.screenDisappeared()
        XCTAssertEqual(summary?.slidesViewed, 3)
        XCTAssertEqual(summary?.adsViewed, 2)
        XCTAssertEqual(summary?.endedOnAd, false)
        XCTAssertEqual(summary?.adTapped, false)
    }

    /// 広告で離れた・広告を見たまま裏へ回った、のどちらも ended_on_ad になり、次の回へ持ち越さない
    func testEndingOnAnAd() {
        let ad = SkyGazePage.ad(SkyGazeAdID())
        var session = SkyGazeSession()
        session.screenAppeared(snapshot(.post("a")))
        XCTAssertNil(session.changed(to: snapshot(ad)))
        XCTAssertEqual(session.changed(to: snapshot(ad, phase: .background))?.endedOnAd, true)

        XCTAssertNil(session.changed(to: snapshot(ad)))
        XCTAssertNil(session.changed(to: snapshot(.post("b"))))
        XCTAssertEqual(session.screenDisappeared()?.endedOnAd, false)

        session.screenAppeared(snapshot(ad))
        XCTAssertEqual(session.screenDisappeared()?.endedOnAd, true)
    }

    /// 押す → 裏へ回る: まとめに付く。次の回には持ち越さない
    func testTapBeforeBackgroundIsInTheSummary() {
        let ad = SkyGazePage.ad(SkyGazeAdID())
        var session = SkyGazeSession()
        session.screenAppeared(snapshot(ad))
        session.adTapped()
        XCTAssertEqual(session.changed(to: snapshot(ad, phase: .background))?.adTapped, true)

        XCTAssertNil(session.changed(to: snapshot(ad)))
        XCTAssertEqual(session.screenDisappeared()?.adTapped, false)
    }

    /// 裏へ回る → 押した知らせ: 終わった 1 回にも、次の 1 回にも付けない
    func testTapAfterTheSessionEndedIsNotCarriedOver() {
        let ad = SkyGazePage.ad(SkyGazeAdID())
        var session = SkyGazeSession()
        session.screenAppeared(snapshot(ad))
        XCTAssertEqual(session.changed(to: snapshot(ad, phase: .background))?.adTapped, false)
        session.adTapped()
        XCTAssertNil(session.changed(to: snapshot(ad)))
        XCTAssertEqual(session.screenDisappeared()?.adTapped, false)
    }

    // MARK: - 送るイベント

    private func assertEvent(
        _ event: SkyGazeAnalytics.Event?, _ name: String, _ parameters: [String: Any], line: UInt = #line
    ) {
        XCTAssertEqual(event?.name, name, line: line)
        // 項目の過不足（広告の中身などが混ざっていないか）も見るため、辞書ごと比べる
        XCTAssertEqual(event.map { $0.parameters as NSDictionary }, parameters as NSDictionary, line: line)
    }

    /// 新しい 3 項目の取り違えが分かるよう、1 つずつ立てて見る
    func testSessionEndedEventCarriesTheThreeAdItems() {
        typealias Summary = SkyGazeSession.Summary
        func parameters(_ summary: Summary) -> [String: Any] {
            SkyGazeAnalytics.sessionEnded(summary).parameters
        }
        let base = Summary(slidesViewed: 9, usedSound: false, usedCleanView: false, finishedRound: false)
        var counted = base
        counted.adsViewed = 2
        XCTAssertEqual(parameters(counted)["ads_viewed"] as? Int, 2)
        XCTAssertEqual(parameters(counted)["slides_viewed"] as? Int, 9)
        var ended = base
        ended.endedOnAd = true
        XCTAssertEqual(parameters(ended)["ended_on_ad"] as? Bool, true)
        XCTAssertEqual(parameters(ended)["ad_tapped"] as? Bool, false)
        var tapped = base
        tapped.adTapped = true
        XCTAssertEqual(parameters(tapped)["ended_on_ad"] as? Bool, false)
        XCTAssertEqual(parameters(tapped)["ad_tapped"] as? Bool, true)
    }

    // MARK: - 読めなかった理由

    func testFailureReasons() {
        func reason(_ code: Int) -> String {
            SkyGazeAdLoadFailure(error: NSError(domain: GADErrorDomain, code: code)).rawValue
        }
        // 番号は AdMob の公式の一覧（GADErrorCode）
        XCTAssertEqual(reason(1), "no_fill")
        XCTAssertEqual(reason(2), "network")
        XCTAssertEqual(reason(5), "network", "時間切れ")
        XCTAssertEqual(reason(0), "other", "頼み方の誤り")
        XCTAssertEqual(reason(11), "other", "SDK の中の誤り")
        XCTAssertEqual(SkyGazeAdLoadFailure(error: URLError(.notConnectedToInternet)).rawValue, "network")
        // 同じ番号でも、AdMob のエラーでなければ「在庫なし」にしない
        XCTAssertEqual(SkyGazeAdLoadFailure(error: NSError(domain: "ほか", code: 1)).rawValue, "other")
    }

    // MARK: - 並びを通した計測

    /// 表示された・押されたに `position` が付き、押したことは画面の側へもその場で届く
    func testShownAndTappedAreReportedWithPosition() async throws {
        let env = await Env()
        try await env.placeAd()
        let content = try XCTUnwrap(env.loader.lastContent)
        var taps = 0
        let cancellable = env.viewModel.adTaps.sink { taps += 1 }

        content.onImpression?()
        XCTAssertEqual(env.reported.count, 1)
        assertEvent(env.reported.last, "ad_shown", ["type": "native", "placement": "sky_gaze", "position": 10])
        XCTAssertEqual(taps, 0, "表示されただけで、押したことにしない")

        content.onClick?()
        XCTAssertEqual(env.reported.count, 2)
        assertEvent(env.reported.last, "sky_gaze_ad_tapped", ["position": 10])
        XCTAssertEqual(taps, 1)
        cancellable.cancel()
    }

    /// 記録の無い広告（新しい順番になった後に届いた分）は、`position` を省いて送る
    func testPositionIsOmittedWhenThePlacementIsGone() async throws {
        let env = await Env()
        try await env.placeAd()
        let content = try XCTUnwrap(env.loader.lastContent)
        await env.viewModel.startNewRound()

        content.onImpression?()
        assertEvent(env.reported.last, "ad_shown", ["type": "native", "placement": "sky_gaze"])
        content.onClick?()
        assertEvent(env.reported.last, "sky_gaze_ad_tapped", [:])
    }

    /// 読めなかったら、1 回の頼みにつき 1 回だけ、理由を付けて送る
    func testLoadFailureIsReportedOnce() async throws {
        let env = await Env()
        await env.walk(1 ... 5)
        try env.loader.finish(.failure(URLError(.timedOut)))
        XCTAssertEqual(env.reported.count, 1)
        assertEvent(env.reported.last, "sky_gaze_ad_load_failed", ["reason": "network"])
    }

    // MARK: - フラグが並びへ届く道

    /// 止める知らせで離れた広告が外れ、解く知らせで次を頼む
    func testStopAndReleaseReachThePages() async throws {
        let env = await Env()
        try await env.placeAd()
        XCTAssertTrue(env.hasAd, "前提")
        let loads = env.loader.loadCount

        env.isAllowed = false
        env.stopChanges.send()
        XCTAssertFalse(env.hasAd)
        XCTAssertEqual(env.loader.loadCount, loads)

        env.isAllowed = true
        env.stopChanges.send()
        XCTAssertEqual(env.loader.loadCount, loads + 1)
    }

    /// 戻ったときだけ読み直しを頼む。投稿がまだ 1 枚も無くても頼む
    func testFlagsAreReloadedOnlyWhenReturning() async {
        let env = await Env(loads: false)
        env.viewModel.refreshAds(isReturning: false)
        XCTAssertEqual(env.reloadCount, 0)
        env.viewModel.refreshAds(isReturning: true)
        XCTAssertEqual(env.reloadCount, 1)
    }

    // MARK: - 試験の一式

    /// 本物の「広告を持つ部品」（SkyGazeAdStore）を通す並び
    @MainActor
    private final class Env {
        let loader = Loader()
        let stopChanges = PassthroughSubject<Void, Never>()
        var isAllowed = true
        private(set) var reported: [SkyGazeAnalytics.Event] = []
        private(set) var reloadCount = 0
        private(set) var viewModel: SkyGazeViewModel!

        init(loads: Bool = true) async {
            let store = SkyGazeAdStore(loader: loader)
            let maker = SkyGazeFeedMaker(startIDs: ["post-000", "post-000"], pageSize: 20)
            viewModel = SkyGazeViewModel(
                firestoreService: SkyGazeFakeFirestoreService(
                    ids: (1 ... 50).map(Self.postID), brokenIDs: [], authorByID: [:]
                ),
                notificationCenter: NotificationCenter(),
                ads: SkyGazeAdSupply(
                    source: store,
                    allowsAds: { [unowned self] in self.isAllowed },
                    spacing: { .standard },
                    events: store.events.eraseToAnyPublisher(),
                    stopChanges: stopChanges.eraseToAnyPublisher(),
                    reloadFlagsIfNeeded: { [unowned self] in self.reloadCount += 1 },
                    report: { [unowned self] in self.reported.append($0) }
                ),
                makeFeed: { maker.make($0) }
            )
            if loads {
                await viewModel.loadIfNeeded(viewerId: nil)
            }
        }

        nonisolated static func postID(_ number: Int) -> String {
            String(format: "post-%03d", number * 10)
        }

        var hasAd: Bool {
            viewModel.pages.contains { !SkyGazeAdPlanner.isPost($0) && $0 != .finished && $0 != .loadFailed }
        }

        func walk(_ range: ClosedRange<Int>) async {
            for number in range {
                await viewModel.pageDidSettle(.post(Self.postID(number)))?.value
            }
        }

        /// 5 枚目まで進み、頼んだ広告が届いて、10 枚目の後に入った所まで進める
        func placeAd() async throws {
            await walk(1 ... 5)
            try loader.finish(.success(SkyGazeAdContent(nativeAd: nil)))
            XCTAssertEqual(viewModel.adPlacements.map(\.position), [10], "前提: 10 枚目の後に入る")
        }
    }

    /// 偽物の読む部品
    @MainActor
    private final class Loader: SkyGazeAdLoading {
        private(set) var loadCount = 0
        private(set) var lastContent: SkyGazeAdContent?
        private var completion: (@MainActor (Result<SkyGazeAdContent, Error>) -> Void)?

        func load(completion: @escaping @MainActor (Result<SkyGazeAdContent, Error>) -> Void) {
            loadCount += 1
            self.completion = completion
        }

        func finish(_ result: Result<SkyGazeAdContent, Error>) throws {
            let taken = try XCTUnwrap(completion, "頼まれていない")
            completion = nil
            lastContent = try? result.get()
            taken(result)
        }
    }
}
