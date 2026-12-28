//
//  SkyAlbumScreenAwakeTests.swift ⭐️
//  SoramoyouTests
//
//  判定の間だけ画面を消さない部品（SkyAlbumScreenAwake）のテスト
//  - S1：画面を消さないのは、判定を続けている間だけ
//  - S2：起動しただけでは何も書かず、判定が始まったら消さない側・終わったら戻す。同じ向きを続けて書かない
//  - S3：止まり方（中断・背面で止まった・オフ・記録の失敗）のどれでも、消える側に戻す
//  - 限り：本当に画面が消えないことと、本番の係につながっていることは、このテストでは流れない（実機で見る）
//

import Combine
@testable import Soramoyou
import XCTest

@MainActor
final class SkyAlbumScreenAwakeTests: XCTestCase {
    /// スキャン中の状態を作る
    private func scanning(_ phase: SkyScanPhase, judged: Int = 0) -> SkyAlbumFeatureState {
        .scanning(SkyScanProgress(
            kind: .initial, total: 9, judged: judged, sky: 0, hold: 0, nonSky: 0, pending: [:], phase: phase
        ))
    }

    private var idle: SkyAlbumFeatureState {
        .idle(SkyRecordCounts(
            sky: 1, hold: 0, nonSky: 0, awaitingReview: 0, added: 0, autoAdded: 0, excluded: 0, pending: [:]
        ))
    }

    /// 状態を順に流し、書いた値を返す
    private func writes(for states: [SkyAlbumFeatureState]) -> [Bool] {
        var written: [Bool] = []
        let awake = SkyAlbumScreenAwake { written.append($0) }
        let subject = PassthroughSubject<SkyAlbumFeatureState, Never>()
        awake.follow(subject)
        states.forEach(subject.send)
        return written
    }

    /// S1
    func testKeepsAwakeOnlyWhileJudging() {
        XCTAssertTrue(SkyAlbumScreenAwake.keepsAwake(scanning(.running)))
        let others: [SkyAlbumFeatureState] = [
            scanning(.pausedThermal), scanning(.pausedByUser), scanning(.completed), scanning(.stopped(nil)),
            .off, .readyForInitialScan, .needsPermission(.denied), idle, .storeUnavailable(.storeUnreadable),
        ]
        for state in others {
            XCTAssertFalse(SkyAlbumScreenAwake.keepsAwake(state), "\(state)")
        }
    }

    /// S2
    func testWritesOnlyWhenJudgingStartsAndEnds() {
        XCTAssertEqual(writes(for: [.off, .readyForInitialScan, idle]), [], "判定していないのに書いている")
        XCTAssertEqual(
            writes(for: [
                .readyForInitialScan, scanning(.running), scanning(.running, judged: 3), scanning(.completed), idle,
                scanning(.running), idle,
            ]),
            [true, false, true, false]
        )
    }

    /// S3
    func testAllWaysToStopAllowSleepAgain() {
        let endings: [[SkyAlbumFeatureState]] = [
            [scanning(.pausedByUser), idle], [scanning(.stopped(nil)), .readyForInitialScan], [.off],
            [.storeUnavailable(.storageFull)], [.needsPermission(.limited)], [scanning(.pausedThermal)],
        ]
        for ending in endings {
            XCTAssertEqual(writes(for: [scanning(.running)] + ending), [true, false], "\(ending)")
        }
    }
}
