//
//  SkyGazeAdFlagsTests.swift ⭐️
//  SoramoyouTests
//
//  「空を仰ぐ」の広告カードの 2 つのフラグの読み方を確かめる（sky-gaze 10.7・要件 15 の 9〜12・19）。
//  フラグは偽物で、PostHog には触らない。「無効にしたフラグは届かない」という偽物の形は、
//  PostHog の公開ソース（サーバーの handler/flags.rs・SDK 3.59.3）を読んで決めた。本物のフラグでは確かめていない。
//

import Combine
@testable import Soramoyou
import XCTest

@MainActor
final class SkyGazeAdFlagsTests: XCTestCase {
    private static let didLoad = Notification.Name("SkyGazeAdFlagsTests.didLoad")

    private var suiteName: String!
    private var defaults: UserDefaults!
    private var center: NotificationCenter!
    private var clock: Date!
    /// 届いているフラグ（無いキーは「届いていない」）
    private var served: [String: FeatureFlagValue] = [:]
    private var reloadCount = 0

    override func setUp() async throws {
        suiteName = "SkyGazeAdFlagsTests.\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        center = NotificationCenter()
        clock = Date(timeIntervalSince1970: 1_000_000)
        served = [:]
        reloadCount = 0
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suiteName)
    }

    // MARK: - Helpers

    private func makeFlags() -> SkyGazeAdFlags {
        SkyGazeAdFlags(
            read: { [unowned self] in self.served[$0] },
            reload: { [unowned self] in self.reloadCount += 1 },
            didLoad: Self.didLoad,
            notificationCenter: center,
            defaults: defaults,
            now: { [unowned self] in self.clock }
        )
    }

    private func serve(stop: Bool? = nil, config: Any? = nil, isConfigServed: Bool = true) {
        served = [:]
        if let stop {
            served["sky-gaze-ads-off"] = FeatureFlagValue(isEnabled: stop, payload: nil)
        }
        if isConfigServed {
            served["sky-gaze-ads-config"] = FeatureFlagValue(isEnabled: true, payload: config)
        }
    }

    private func finishLoading() {
        center.post(name: Self.didLoad, object: nil)
    }

    private func assertSpacing(_ flags: SkyGazeAdFlags, _ firstAfter: Int, _ interval: Int, line: UInt = #line) {
        XCTAssertEqual(flags.spacing.firstAfter, firstAfter, "firstAfter", line: line)
        XCTAssertEqual(flags.spacing.interval, interval, "interval", line: line)
    }

    // MARK: - 読めないとき

    func testNothingReadMeansNotStoppedAndStandardSpacing() {
        let flags = makeFlags()
        finishLoading()
        XCTAssertFalse(flags.isStopped)
        assertSpacing(flags, 10, 14)
    }

    /// ログアウトで SDK のフラグが消えても、アプリを起動し直しても、前に読めた値のまま
    func testLastReadValuesSurviveLosingFlagsAndRelaunch() {
        serve(stop: true, config: ["first_after": 20, "interval": 29])
        let flags = makeFlags()
        XCTAssertTrue(flags.isStopped, "作る前に届いていた分を拾う")
        assertSpacing(flags, 20, 29)

        served = [:]
        finishLoading()
        XCTAssertTrue(flags.isStopped)
        assertSpacing(flags, 20, 29)

        let relaunched = makeFlags()
        XCTAssertTrue(relaunched.isStopped)
        assertSpacing(relaunched, 20, 29)
    }

    // MARK: - 止める・解く

    func testStopAndReleaseAreReportedOnceEach() {
        serve(stop: false)
        let flags = makeFlags()
        var reported: [Bool] = []
        // 知らせの中で読んでも、変わった後の値であること
        let cancellable = flags.stopChanges.sink { reported.append(flags.isStopped) }

        serve(stop: true)
        finishLoading()
        finishLoading()
        XCTAssertEqual(reported, [true])

        serve(stop: false)
        finishLoading()
        XCTAssertEqual(reported, [true, false])
        cancellable.cancel()
    }

    /// 無効にした止めるフラグは「無い」で届く。間隔のフラグが届いていれば、読めた上で無いので、解ける
    func testDisabledStopFlagReleasesWhenTheOtherFlagIsServed() {
        serve(stop: true)
        let flags = makeFlags()
        XCTAssertTrue(flags.isStopped)

        serve(stop: nil)
        finishLoading()
        XCTAssertFalse(flags.isStopped)
        XCTAssertFalse(makeFlags().isStopped, "解いたことも覚える")
    }

    /// 間隔のフラグを無効にしたら、間隔は既定に戻る
    func testDisabledConfigFlagReturnsToStandardSpacing() {
        serve(stop: false, config: ["first_after": 20, "interval": 29])
        let flags = makeFlags()
        assertSpacing(flags, 20, 29)

        serve(stop: false, isConfigServed: false)
        finishLoading()
        assertSpacing(flags, 10, 14)
        assertSpacing(makeFlags(), 10, 14)
    }

    // MARK: - 読み直す

    func testReloadsOnlyAfterAnHour() {
        let flags = makeFlags()
        flags.reloadIfNeeded()
        clock += 3599
        flags.reloadIfNeeded()
        XCTAssertEqual(reloadCount, 0)

        clock += 1
        flags.reloadIfNeeded()
        flags.reloadIfNeeded()
        XCTAssertEqual(reloadCount, 1, "読めたかに関わらず、次は 1 時間後")

        clock += 3600
        flags.reloadIfNeeded()
        XCTAssertEqual(reloadCount, 2)
    }

    func testReloadsWhenTheClockWentBack() {
        let flags = makeFlags()
        clock -= 60
        flags.reloadIfNeeded()
        XCTAssertEqual(reloadCount, 1)
    }
}
