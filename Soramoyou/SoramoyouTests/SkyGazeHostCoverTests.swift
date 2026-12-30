//
//  SkyGazeHostCoverTests.swift
//  SoramoyouTests
//
//  「空を仰ぐ」の画面の持ち主（タブの側）が重ねる全面の画面の状態（`SkyGazeHostCover`）の試験 ⭐️（sky-gaze 8.1・要件 9.8）
//
//  確かめること:
//  1. `.none` は、覆われていない・閉じ終わった回数 0
//  2. 画面自身と持ち主の、どちらかが覆われていれば覆われている（4 通り）
//  3. 閉じ終わった回数は、画面の側・持ち主の側のどちらが進んでも変わり、どちらも進まなければ同じ
//     （音の配線は、この数が変わったことで「閉じ終わった」を知る。片方を落とすと、閉じた後に払っても曲が鳴らなくなる）
//
//  期待の値は、ここに直接書く（入力から作った値どうしを比べると、何もしない実装でも緑になるため）。
//  通信・Firebase には触らない。
//

@testable import Soramoyou
import XCTest

final class SkyGazeHostCoverTests: XCTestCase {
    // MARK: - 1. 覆いなし

    func testNoneIsNotCoveredAndHasNoDismissals() {
        XCTAssertFalse(SkyGazeHostCover.none.isCovered)
        XCTAssertEqual(SkyGazeHostCover.none.dismissCount, 0)
    }

    // MARK: - 2. 覆われているか

    func testCoveredWhenOnlyTheScreenIsCovered() {
        XCTAssertTrue(merged(ownIsCovered: true, hostIsCovered: false).isCovered)
    }

    func testCoveredWhenOnlyTheHostIsCovered() {
        XCTAssertTrue(merged(ownIsCovered: false, hostIsCovered: true).isCovered)
    }

    func testCoveredWhenBothAreCovered() {
        XCTAssertTrue(merged(ownIsCovered: true, hostIsCovered: true).isCovered)
    }

    func testNotCoveredWhenNeitherIsCovered() {
        XCTAssertFalse(merged(ownIsCovered: false, hostIsCovered: false).isCovered)
    }

    // MARK: - 3. 閉じ終わった回数

    func testDismissCountChangesWhenOnlyTheScreenAdvances() {
        XCTAssertEqual(merged(ownDismissCount: 2, hostDismissCount: 5).dismissCount, 7)
        XCTAssertEqual(merged(ownDismissCount: 3, hostDismissCount: 5).dismissCount, 8)
    }

    func testDismissCountChangesWhenOnlyTheHostAdvances() {
        XCTAssertEqual(merged(ownDismissCount: 2, hostDismissCount: 5).dismissCount, 7)
        XCTAssertEqual(merged(ownDismissCount: 2, hostDismissCount: 6).dismissCount, 8)
    }

    func testDismissCountStaysWhenNeitherAdvances() {
        // 覆われているかだけが変わっても、回数は動かない（閉じ終わっていないのに「閉じ終わった」と伝えないため）
        XCTAssertEqual(merged(ownIsCovered: false, ownDismissCount: 2, hostIsCovered: false, hostDismissCount: 5).dismissCount, 7)
        XCTAssertEqual(merged(ownIsCovered: true, ownDismissCount: 2, hostIsCovered: true, hostDismissCount: 5).dismissCount, 7)
    }

    // MARK: - Private Methods

    /// 画面の側と持ち主の側を合わせた結果（試験で見ない値は、覆いなし・0 回にする）
    private func merged(
        ownIsCovered: Bool = false,
        ownDismissCount: Int = 0,
        hostIsCovered: Bool = false,
        hostDismissCount: Int = 0
    ) -> SkyGazeHostCover {
        SkyGazeHostCover.merged(
            ownIsCovered: ownIsCovered,
            ownDismissCount: ownDismissCount,
            host: SkyGazeHostCover(isCovered: hostIsCovered, dismissCount: hostDismissCount)
        )
    }
}
