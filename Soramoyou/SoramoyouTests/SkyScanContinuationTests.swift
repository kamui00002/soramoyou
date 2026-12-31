//
//  SkyScanContinuationTests.swift ⭐️
//  SoramoyouTests
//
//  続ける許可の状態と数え役のテストと陽性対照（Kiro sky-photo-auto-album タスク23.2・要件17.11〜17.13）
//
//  - 許可の口と許可は偽物。渡す・終わらせる時機はテストが決める（係のテストでも使うので、名前を共有する）
//  - 偽物の許可は、終わりを返された回数をそのまま数える（「2 回目は伝わらない」の守りを持たせない。持たせると、2 回返す作りが緑になる）
//

import Foundation
@testable import Soramoyou
import XCTest

// MARK: - 偽物（係のテストと共有）

/// 偽物の許可。来た知らせと終わりを、来た順に残す
final class FakeSkyScanGrant: SkyScanGrant, @unchecked Sendable {
    enum Event: Equatable {
        case report(done: Int, total: Int)
        case complete(success: Bool)
    }

    private let lock = NSLock()
    private var log: [Event] = []
    private var firstReportHook: (@Sendable () -> Void)?

    var events: [Event] {
        lock.withLock { log }
    }

    /// 最初の知らせが来たときに、1 回だけ呼ぶ処理を置く（タスク25.1）。
    /// 知らせは数え役の鍵の中で来るので、この処理から係を直に呼ばない（同じ鍵を 2 回取って固まる。Task に包んで後で動かす）
    func setFirstReportHook(_ hook: @escaping @Sendable () -> Void) {
        lock.withLock { firstReportHook = hook }
    }

    /// 返された終わりだけ
    var completions: [Bool] {
        events.compactMap { event in
            if case let .complete(success) = event {
                return success
            }
            return nil
        }
    }

    func report(done: Int, total: Int) {
        let hook = lock.withLock { () -> (@Sendable () -> Void)? in
            log.append(.report(done: done, total: total))
            defer { firstReportHook = nil }
            return firstReportHook
        }
        hook?()
    }

    func complete(success: Bool) {
        lock.withLock { log.append(.complete(success: success)) }
    }
}

/// 偽物の許可の口。頼みを覚え、テストが渡す・終わらせる（何もしなければ「断られた」と同じ）
@MainActor
final class FakeSkyScanContinuing: SkyScanContinuing {
    private(set) var requestCount = 0
    private(set) var cancelCount = 0
    /// 頼まれたその場で渡す許可（nil なら渡さない）
    var immediateGrant: FakeSkyScanGrant?
    private var onGranted: (@MainActor (any SkyScanGrant) -> Void)?
    private var onExpired: (@MainActor () -> Void)?

    func request(
        onGranted: @escaping @MainActor (any SkyScanGrant) -> Void,
        onExpired: @escaping @MainActor () -> Void
    ) -> @MainActor () -> Void {
        requestCount += 1
        self.onGranted = onGranted
        self.onExpired = onExpired
        if let immediateGrant {
            onGranted(immediateGrant)
        }
        return { self.cancelCount += 1 }
    }

    /// 最後の頼みに許可を渡す
    @discardableResult
    func grant(_ grant: FakeSkyScanGrant = FakeSkyScanGrant()) -> FakeSkyScanGrant {
        onGranted?(grant)
        return grant
    }

    /// 最後の頼みの許可を終わらせる
    func expire() {
        onExpired?()
    }
}

// MARK: - テスト

@MainActor
final class SkyScanContinuationTests: XCTestCase {
    // MARK: 状態の台本（本物と、壊した作りに同じものを流す）

    /// 台本に流す状態の口
    @MainActor
    private protocol Subject {
        func request(from continuing: FakeSkyScanContinuing)
        func finish(success: Bool)
    }

    private struct Real: Subject {
        let continuation = SkyScanContinuation()
        func request(from continuing: FakeSkyScanContinuing) {
            continuation.request(from: continuing, onGranted: {}, onExpired: {})
        }

        func finish(success: Bool) {
            continuation.finish(success: success)
        }
    }

    /// 壊した作り
    private final class Flawed: Subject {
        enum Flaw {
            /// 終わりを呼ばれるたびに返す
            case completesTwice
            /// 終わった後に渡された許可を放っておく
            case ignoresLateGrant
            /// 渡る前に終わっても、頼みを取り消さない
            case keepsRequest
        }

        private let flaw: Flaw
        private var grant: (any SkyScanGrant)?
        private var cancel: (@MainActor () -> Void)?
        private var result: Bool?

        init(_ flaw: Flaw) {
            self.flaw = flaw
        }

        func request(from continuing: FakeSkyScanContinuing) {
            cancel = continuing.request(onGranted: { grant in
                self.cancel = nil
                if let result = self.result {
                    if self.flaw != .ignoresLateGrant {
                        grant.complete(success: result)
                    }
                } else {
                    self.grant = grant
                }
            }, onExpired: {})
        }

        func finish(success: Bool) {
            guard result == nil || flaw == .completesTwice else { return }
            result = success
            grant?.complete(success: success)
            if grant == nil, flaw != .keepsRequest {
                cancel?()
                cancel = nil
            }
        }
    }

    private static let labels = ["終わりは 1 回だけ", "遅れて渡された許可に終わりを返す", "渡る前に終わったら取り消す"]

    /// 台本を流し、破れた決め事の名前を返す
    private static func problems(_ make: () -> any Subject) -> [String] {
        var found: [String] = []

        // 渡された後に 2 回終わらせる
        let first = make()
        let firstPort = FakeSkyScanContinuing()
        first.request(from: firstPort)
        let firstGrant = firstPort.grant()
        first.finish(success: true)
        first.finish(success: false)
        if firstGrant.completions != [true] || firstPort.cancelCount != 0 {
            found.append(labels[0])
        }

        // 終わった後に渡される
        let late = make()
        let latePort = FakeSkyScanContinuing()
        late.request(from: latePort)
        late.finish(success: true)
        if latePort.grant().completions != [true] {
            found.append(labels[1])
        }

        // 渡る前に終わる
        let early = make()
        let earlyPort = FakeSkyScanContinuing()
        early.request(from: earlyPort)
        early.finish(success: false)
        if earlyPort.cancelCount != 1 {
            found.append(labels[2])
        }
        return found
    }

    func testStateScriptHolds() {
        XCTAssertEqual(SkyRuleTable.holdProblems(labels: Self.labels, problems: Self.problems { Real() }), [])
    }

    func testPositiveControlCompletesTwiceFails() {
        SkyRuleTable.assertFlawCaught(
            Self.problems { Flawed(.completesTwice) }, expected: [Self.labels[0]], "終わりを 2 回返す作りでは失敗するはず"
        )
    }

    func testPositiveControlIgnoresLateGrantFails() {
        SkyRuleTable.assertFlawCaught(
            Self.problems { Flawed(.ignoresLateGrant) }, expected: [Self.labels[1]], "遅れた許可を放っておく作りでは失敗するはず"
        )
    }

    func testPositiveControlKeepsRequestFails() {
        SkyRuleTable.assertFlawCaught(
            Self.problems { Flawed(.keepsRequest) }, expected: [Self.labels[2]], "頼みを取り消さない作りでは失敗するはず"
        )
    }

    // MARK: 許可の有無

    /// 許可があるのは、渡されてから、OS が終わらせるか回が終わるまで。知らせは 1 回ずつ
    func testGrantedOnlyBetweenGrantAndEnd() {
        let continuation = SkyScanContinuation()
        let port = FakeSkyScanContinuing()
        var log: [String] = []
        continuation.request(from: port, onGranted: { log.append("渡った") }, onExpired: { log.append("終わった") })
        XCTAssertFalse(continuation.isGranted)

        let grant = port.grant()
        XCTAssertTrue(continuation.isGranted)

        port.expire()
        port.expire()
        XCTAssertFalse(continuation.isGranted)
        // OS が終わらせても、終わりは係が保存した後に返す（ここではまだ返さない・要件17.6）
        XCTAssertEqual(grant.completions, [])

        continuation.finish(success: false)
        XCTAssertEqual(grant.completions, [false])
        XCTAssertEqual(log, ["渡った", "終わった"])
    }

    /// 終わった回には、渡った・終わらせたの知らせを届けない
    func testNoCallbacksAfterFinish() {
        let continuation = SkyScanContinuation()
        let port = FakeSkyScanContinuing()
        var called = 0
        continuation.request(from: port, onGranted: { called += 1 }, onExpired: { called += 1 })
        continuation.finish(success: false)
        port.grant()
        port.expire()
        XCTAssertEqual(called, 0)
        XCTAssertFalse(continuation.isGranted)
    }

    /// 頼んだその場で渡されても、取り違えない（終わりを返し、取り消しは呼ばない）
    func testGrantedDuringRequest() {
        let continuation = SkyScanContinuation()
        let port = FakeSkyScanContinuing()
        let grant = FakeSkyScanGrant()
        port.immediateGrant = grant
        continuation.request(from: port, onGranted: {}, onExpired: {})
        XCTAssertTrue(continuation.isGranted)
        continuation.finish(success: true)
        XCTAssertEqual(grant.completions, [true])
        XCTAssertEqual(port.cancelCount, 0)
    }

    /// 何もしない口では、許可が渡らないまま終われる
    func testNoContinuingNeverGrants() {
        let continuation = SkyScanContinuation()
        var called = 0
        continuation.request(from: SkyScanNoContinuing(), onGranted: { called += 1 }, onExpired: { called += 1 })
        XCTAssertFalse(continuation.isGranted)
        continuation.finish(success: true)
        XCTAssertEqual(called, 0)
    }

    // MARK: 進み具合

    /// 対象の枚数が決まるまで知らせず、決まったら渡る前に済んだ分も入れて知らせ、終わった後は知らせない
    func testReportsOnlyAfterTotalAndUntilFinish() {
        let continuation = SkyScanContinuation()
        let port = FakeSkyScanContinuing()
        continuation.request(from: port, onGranted: {}, onExpired: {})
        let grant = port.grant()
        XCTAssertEqual(grant.events, [])

        continuation.counter.setTotal(3)
        continuation.counter.photoFinished()
        continuation.counter.photoFinished()
        continuation.finish(success: false)
        continuation.counter.photoFinished()
        XCTAssertEqual(
            grant.events,
            [
                .report(done: 0, total: 3), .report(done: 1, total: 3), .report(done: 2, total: 3),
                .complete(success: false),
            ]
        )
    }

    /// 判定の途中で渡されたら、それまでに済んだ枚数から知らせる
    func testLateGrantStartsFromCurrentCount() {
        let continuation = SkyScanContinuation()
        let port = FakeSkyScanContinuing()
        continuation.request(from: port, onGranted: {}, onExpired: {})
        continuation.counter.setTotal(5)
        continuation.counter.photoFinished()
        continuation.counter.photoFinished()
        XCTAssertEqual(port.grant().events, [.report(done: 2, total: 5)])
    }
}
