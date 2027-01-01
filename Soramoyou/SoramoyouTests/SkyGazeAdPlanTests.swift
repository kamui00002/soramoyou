//
//  SkyGazeAdPlanTests.swift ⭐️
//  SoramoyouTests
//
//  「空を仰ぐ」の広告カードの決まり（純関数）を確かめる（sky-gaze 10.3・要件 15 の 1〜16・18）。
//  画面・広告の SDK・PostHog・時計には触らない。
//

@testable import Soramoyou
import XCTest

final class SkyGazeAdPlanTests: XCTestCase {
    // MARK: - 補助

    private let spacing = SkyGazeAdSpacing.standard

    /// 投稿 p1〜pN
    private func posts(_ range: ClosedRange<Int>) -> [SkyGazePage] {
        range.map { .post("p\($0)") }
    }

    private func at(_ current: Int, furthest: Int? = nil) -> SkyGazeAdPlanner.Position {
        SkyGazeAdPlanner.Position(current: current, furthest: furthest ?? current)
    }

    private func placed(_ id: SkyGazeAdID, after post: String?, position: Int = 10, settled: Bool = false) -> SkyGazeAdPlacement {
        SkyGazeAdPlacement(adID: id, anchorPostID: post, position: position, hasSettled: settled)
    }

    private func insertion(
        _ pages: [SkyGazePage],
        _ position: SkyGazeAdPlanner.Position,
        _ placements: [SkyGazeAdPlacement] = [],
        spacing: SkyGazeAdSpacing = .standard
    ) -> Int? {
        SkyGazeAdPlanner.insertionIndex(in: pages, position: position, placements: placements, spacing: spacing)
    }

    private func removal(
        _ pages: [SkyGazePage],
        _ position: SkyGazeAdPlanner.Position,
        _ placements: [SkyGazeAdPlacement],
        stale: Set<SkyGazeAdID> = [],
        stopped: Bool = false,
        returning: Bool = false
    ) -> SkyGazeAdPlanner.Removal {
        SkyGazeAdPlanner.removal(
            in: pages, position: position, placements: placements, spacing: spacing,
            staleAdIDs: stale, isStopped: stopped, isReturning: returning
        )
    }

    // MARK: - 挟む場所

    /// 1 枚目は投稿 10 枚の後（11 ページ目）。後ろに投稿が無ければ、末尾になるので入れない
    func testFirstAdGoesAfterTenPosts() {
        XCTAssertNil(insertion(posts(1 ... 9), at(0)))
        XCTAssertNil(insertion(posts(1 ... 10), at(0)))
        XCTAssertEqual(insertion(posts(1 ... 11), at(0)), 10)
    }

    /// 2 枚目は、前の広告から投稿 14 枚の後（26 ページ目）
    func testSecondAdGoesAfterFourteenMorePosts() {
        let ad = SkyGazeAdID()
        let record = [placed(ad, after: "p10", settled: true)]
        XCTAssertNil(insertion(posts(1 ... 10) + [.ad(ad)] + posts(11 ... 24), at(11), record))
        XCTAssertEqual(insertion(posts(1 ... 10) + [.ad(ad)] + posts(11 ... 25), at(11), record), 25)
    }

    /// 前の広告が並びから外れた後も、次の広告は早まらない（記録から数える）
    func testNextAdDoesNotComeEarlierAfterThePreviousOneLeftTheList() {
        let record = [placed(SkyGazeAdID(), after: "p10", settled: true)]
        XCTAssertEqual(insertion(posts(1 ... 40), at(14), record), 24)
    }

    /// 遅れて読めたら、今のページの 2 つ以上先へずれる
    func testLateAdMovesToTheNearestAllowedPlace() {
        XCTAssertEqual(insertion(posts(1 ... 20), at(8)), 10)
        XCTAssertEqual(insertion(posts(1 ... 20), at(9)), 11)
        XCTAssertEqual(insertion(posts(1 ... 20), at(12)), 14)
    }

    /// 戻って見直している空の間には入れない（一番先まで見た所より後ろだけ）
    func testAdIsNotInsertedBetweenSkiesAlreadySeen() {
        XCTAssertEqual(insertion(posts(1 ... 30), at(5, furthest: 15)), 16)
    }

    /// 「すべて見終わりました」「やり直す」・末尾の隣には置かない
    func testAdIsNeverPlacedNextToTheEndPages() {
        XCTAssertNil(insertion(posts(1 ... 10) + [.finished], at(0)))
        XCTAssertNil(insertion(posts(1 ... 10) + [.loadFailed], at(0)))
        XCTAssertEqual(insertion(posts(1 ... 11) + [.finished], at(0)), 10)
    }

    /// 間隔は引数のとおり（29 なら 2 枚目は投稿 29 枚の後・1 枚目も変えられる）
    func testSpacingChangesThePlaces() {
        let wide = SkyGazeAdSpacing(payload: ["first_after": 12, "interval": 29])
        XCTAssertEqual(insertion(posts(1 ... 60), at(0), spacing: wide), 12)
        let record = [placed(SkyGazeAdID(), after: "p12", settled: true)]
        XCTAssertEqual(insertion(posts(1 ... 60), at(16), record, spacing: wide), 41)
    }

    // MARK: - 今頼むか

    private func shouldRequest(
        _ pages: [SkyGazePage],
        _ position: SkyGazeAdPlanner.Position,
        _ placements: [SkyGazeAdPlacement] = [],
        canGrow: Bool = true
    ) -> Bool {
        SkyGazeAdPlanner.shouldRequest(
            in: pages, position: position, placements: placements, spacing: spacing, canGrow: canGrow
        )
    }

    /// 次に挟む場所まで投稿が 5 枚以下になってから頼む（4 枚見ただけでは頼まない）
    func testRequestStartsFivePostsBeforeThePlace() {
        XCTAssertFalse(shouldRequest(posts(1 ... 20), at(0)))
        XCTAssertFalse(shouldRequest(posts(1 ... 20), at(3)))
        XCTAssertTrue(shouldRequest(posts(1 ... 20), at(4)))
        XCTAssertTrue(shouldRequest(posts(1 ... 20), at(15)))
    }

    /// 2 枚目も、同じ 5 枚手前から
    func testSecondRequestIsCountedFromTheLastPlacement() {
        let record = [placed(SkyGazeAdID(), after: "p10", settled: true)]
        XCTAssertFalse(shouldRequest(posts(1 ... 40), at(17), record))
        XCTAssertTrue(shouldRequest(posts(1 ... 40), at(18), record))
    }

    /// 並びがもう伸びず、置ける場所も無いなら頼まない
    func testRequestIsSkippedWhenNoPlaceIsLeft() {
        let short = posts(1 ... 10) + [.finished]
        XCTAssertFalse(shouldRequest(short, at(6), canGrow: false))
        XCTAssertTrue(shouldRequest(short, at(6), canGrow: true))
        XCTAssertTrue(shouldRequest(posts(1 ... 11) + [.finished], at(6), canGrow: false))
    }

    // MARK: - 外す広告

    /// 3 枚以上後ろになったら外す。記録は残す
    func testAdFarBehindIsRemovedButItsRecordStays() {
        let ad = SkyGazeAdID()
        let pages = posts(1 ... 10) + [.ad(ad)] + posts(11 ... 30)
        let record = [placed(ad, after: "p10", settled: true)]
        XCTAssertEqual(removal(pages, at(12), record).adIDs, [])
        XCTAssertEqual(removal(pages, at(13), record), .init(adIDs: [ad], placements: record))
    }

    /// 止まらずに通り過ぎた広告も同じ（次を早めない）
    func testSkippedAdFarBehindKeepsItsRecord() {
        let ad = SkyGazeAdID()
        let pages = posts(1 ... 10) + [.ad(ad)] + posts(11 ... 30)
        let record = [placed(ad, after: "p10")]
        XCTAssertEqual(removal(pages, at(14), record), .init(adIDs: [ad], placements: record))
    }

    /// 古い・止められた広告は、2 つ以上先なら外し、記録も置く前に戻す。隣と今のページは外さない
    func testUnwantedAdAheadIsRemovedOnlyFromASafeDistance() {
        let ad = SkyGazeAdID()
        let pages = posts(1 ... 10) + [.ad(ad)] + posts(11 ... 30)
        let record = [placed(ad, after: "p10")]
        for unwanted in [removal(pages, at(8), record, stale: [ad]), removal(pages, at(8), record, stopped: true)] {
            XCTAssertEqual(unwanted, .init(adIDs: [ad], placements: []))
        }
        XCTAssertEqual(removal(pages, at(9), record, stale: [ad]).adIDs, [])
        XCTAssertEqual(removal(pages, at(10), record, stale: [ad]).adIDs, [])
        XCTAssertEqual(removal(pages, at(11), record, stale: [ad]).adIDs, [])
    }

    /// 戻ってきたときは、隣でも外してよい。見ている最中の広告は外さない
    func testReturningAllowsRemovingTheNeighborButNotTheCurrentAd() {
        let ad = SkyGazeAdID()
        let pages = posts(1 ... 10) + [.ad(ad)] + posts(11 ... 30)
        let record = [placed(ad, after: "p10")]
        XCTAssertEqual(removal(pages, at(9), record, stale: [ad], returning: true), .init(adIDs: [ad], placements: []))
        XCTAssertEqual(removal(pages, at(10), record, stale: [ad], returning: true).adIDs, [])
        // 古くなければ、戻ってきただけでは外さない
        XCTAssertEqual(removal(pages, at(9), record, returning: true).adIDs, [])
    }

    /// もう止まった広告は、古くなっても近くにある間は外さない（戻ると同じ広告がある）
    func testSeenAdStaysWhileItIsNear() {
        let ad = SkyGazeAdID()
        let pages = posts(1 ... 10) + [.ad(ad)] + posts(11 ... 30)
        let record = [placed(ad, after: "p10", settled: true)]
        XCTAssertEqual(removal(pages, at(5, furthest: 12), record, stale: [ad], stopped: true).adIDs, [])
    }

    /// 投稿が抜けて間が詰まった・前後が投稿でなくなった広告は外す
    func testAdIsRemovedWhenItsPlaceBecomesInvalid() {
        let ad = SkyGazeAdID()
        let record = [placed(ad, after: "p10")]
        let tooClose = posts(2 ... 10) + [.ad(ad)] + posts(11 ... 30)
        XCTAssertEqual(removal(tooClose, at(3), record), .init(adIDs: [ad], placements: []))
        let nextToEnd = posts(1 ... 10) + [.ad(ad), .finished]
        XCTAssertEqual(removal(nextToEnd, at(3), record), .init(adIDs: [ad], placements: []))
    }

    // MARK: - 記録の「すぐ前の投稿」

    func testAnchorMovesToThePreviousRemainingPost() {
        let ad = SkyGazeAdID()
        let pages = posts(1 ... 10) + [.ad(ad)] + posts(11 ... 20)
        let record = [placed(ad, after: "p10")]
        func anchor(removing ids: Set<String>) -> String? {
            SkyGazeAdPlanner.placements(record, in: pages, removing: ids)[0].anchorPostID
        }
        XCTAssertEqual(anchor(removing: ["p3"]), "p10")
        XCTAssertEqual(anchor(removing: ["p10"]), "p9")
        XCTAssertEqual(anchor(removing: ["p10", "p9"]), "p8")
        XCTAssertNil(anchor(removing: Set((1 ... 10).map { "p\($0)" })))
    }

    /// 前の投稿が全部抜けても、次の広告は 14 枚の後（10 枚の後に早まらない）
    func testRecordAtTheStartStillUsesTheInterval() {
        XCTAssertEqual(insertion(posts(1 ... 30), at(0), [placed(SkyGazeAdID(), after: nil, settled: true)]), 14)
    }

    // MARK: - 間隔

    private func spacing(json: String) throws -> SkyGazeAdSpacing {
        try SkyGazeAdSpacing(payload: JSONSerialization.jsonObject(with: Data(json.utf8), options: .fragmentsAllowed))
    }

    func testSpacingFollowsAValidPayload() throws {
        let spacing = try spacing(json: #"{"first_after": 20, "interval": 29}"#)
        XCTAssertEqual(spacing.firstAfter, 20)
        XCTAssertEqual(spacing.interval, 29)
    }

    /// 壊れた値・小さい値・無い値は、その項目だけ 10・14 になる
    func testBrokenOrSmallValuesFallBackOneByOne() throws {
        let cases: [(json: String, first: Int, interval: Int)] = [
            (#"{"first_after": 3, "interval": 3}"#, 10, 14),
            (#"{"first_after": -1, "interval": 0}"#, 10, 14),
            (#"{"first_after": "20", "interval": 29}"#, 10, 29),
            (#"{"first_after": 20, "interval": 29.5}"#, 20, 14),
            (#"{"first_after": true, "interval": null}"#, 10, 14),
            (#"{"interval": 29}"#, 10, 29),
            (#"{"first_after": 1e300, "interval": 29}"#, 10, 29),
            ("{}", 10, 14),
            ("[20, 29]", 10, 14),
            ("29", 10, 14),
        ]
        for item in cases {
            let spacing = try spacing(json: item.json)
            XCTAssertEqual(spacing.firstAfter, item.first, item.json)
            XCTAssertEqual(spacing.interval, item.interval, item.json)
        }
        XCTAssertEqual(SkyGazeAdSpacing(payload: nil), .standard)
        // Swift の整数のまま届いても読める
        XCTAssertEqual(SkyGazeAdSpacing(payload: ["interval": 29]).interval, 29)
    }

    // MARK: - 失敗の数

    func testRetryWaitsForFivePostsAndStopsAfterThreeFailures() {
        var state = SkyGazeAdRetryState()
        XCTAssertTrue(state.canRequest)
        for _ in 1 ... 2 {
            state.recordFailure()
            XCTAssertFalse(state.canRequest)
            state.recordAdvance(posts: 4)
            XCTAssertFalse(state.canRequest)
            state.recordAdvance(posts: 1)
            XCTAssertTrue(state.canRequest)
        }
        state.recordFailure()
        state.recordAdvance(posts: 100)
        XCTAssertFalse(state.canRequest, "3 回続けて読めなかったのに、同じ巡でまた頼む")
    }

    func testSuccessClearsTheFailures() {
        var state = SkyGazeAdRetryState()
        state.recordFailure()
        state.recordSuccess()
        XCTAssertEqual(state, SkyGazeAdRetryState())
    }

    // MARK: - 期限

    func testAdIsStaleFromFiftyMinutes() {
        let loadedAt = Date(timeIntervalSince1970: 1_000_000)
        func isStale(minutes: Double) -> Bool {
            SkyGazeAdFreshness.isStale(loadedAt: loadedAt, now: loadedAt.addingTimeInterval(minutes * 60))
        }
        XCTAssertFalse(isStale(minutes: 0))
        XCTAssertFalse(isStale(minutes: 49))
        XCTAssertTrue(isStale(minutes: 50))
        XCTAssertTrue(isStale(minutes: 60))
        XCTAssertTrue(isStale(minutes: -1), "時計が戻されたら、いつ読んだか分からないので古いとみなす")
    }

    // MARK: - 出してよいか

    private func gate(
        enabled: Bool = true, unit: String? = "unit", uiTesting: Bool = false, stopped: Bool = false, adFree: Bool = false
    ) -> Bool {
        SkyGazeAdGate(
            isAdsEnabled: enabled, adUnitID: unit, isUITesting: uiTesting, isStoppedRemotely: stopped, isAdFreeUser: adFree
        ).allowsAds
    }

    /// 5 つの条件を 1 つずつ外すと、どれでも出さない
    func testGateNeedsEveryCondition() {
        XCTAssertTrue(gate())
        XCTAssertFalse(gate(enabled: false))
        XCTAssertFalse(gate(unit: nil))
        XCTAssertFalse(gate(uiTesting: true))
        XCTAssertFalse(gate(stopped: true))
        XCTAssertFalse(gate(adFree: true))
    }

    // MARK: - 広告ユニット ID

    /// Release は、本番の ID が空のときに頼まない（テスト用へ落ちない）
    func testReleaseNeverFallsBackToTheTestUnit() {
        XCTAssertEqual(SkyGazeAdUnit.id(isDebugBuild: true, productionID: ""), SkyGazeAdUnit.testID)
        XCTAssertEqual(SkyGazeAdUnit.id(isDebugBuild: true, productionID: "real"), SkyGazeAdUnit.testID)
        XCTAssertNil(SkyGazeAdUnit.id(isDebugBuild: false, productionID: ""))
        XCTAssertEqual(SkyGazeAdUnit.id(isDebugBuild: false, productionID: "real"), "real")
    }
}
