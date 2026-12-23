//
//  SkyGazeChromeRuleTests.swift
//  SoramoyouTests
//
//  「空を仰ぐ」の「空だけ表示」の決まり（純関数 `SkyGazeChromeRule`・`SkyGazeChromePageKind`）の試験 ⭐️（sky-gaze 6.2）
//
//  確かめること（要件 7.1〜7.4・tasks.md 6.2 の利用者・指揮の決定）:
//  1. 投稿のページで押すと反転する（出ている → 消す・消えている → 戻す）
//  2. VoiceOver が動いている間は、押しても消さない
//  3. 投稿のページでないページでは、押しても変えない
//  4. 必ず戻すきっかけ 1 つずつ: 画面が消えた／バックグラウンド（.inactive・.active では戻さない）／VoiceOver が入った／
//     投稿でないページに止まった（1 巡した・続きを読めない・余白だけ）／画面の全体が読み込み中・0 件・失敗になった
//  5. 消したまま次の投稿のページに止まっても、消したまま。投稿を出せる状態が続く間も、消したまま
//  6. ページの種類（`SkyGazeChromePageKind.make`）: 投稿の 1 枚の中身だけが投稿のページ
//
//  期待の値は、ここに直接書く（入力から作った値どうしを比べると、何もしない実装でも緑になるため）。
//  通信・Firebase には触らない。
//

@testable import Soramoyou
import SwiftUI
import XCTest

final class SkyGazeChromeRuleTests: XCTestCase {
    // MARK: - 1. 押すと反転する

    func testTapOnAPostPageHidesTheChrome() {
        XCTAssertTrue(SkyGazeChromeRule.isHidden(after: .tap(pageKind: .post, isVoiceOverRunning: false), wasHidden: false))
    }

    func testTapOnAPostPageWhileHiddenShowsTheChromeAgain() {
        XCTAssertFalse(SkyGazeChromeRule.isHidden(after: .tap(pageKind: .post, isVoiceOverRunning: false), wasHidden: true))
    }

    // MARK: - 2. VoiceOver 中は消さない

    func testTapWhileVoiceOverIsRunningDoesNotHide() {
        XCTAssertFalse(SkyGazeChromeRule.isHidden(after: .tap(pageKind: .post, isVoiceOverRunning: true), wasHidden: false))
    }

    func testTapWhileVoiceOverIsRunningShowsIfHidden() {
        // 消えていたら、戻す側にだけ倒す（VoiceOver 中に消えたままにしない）
        XCTAssertFalse(SkyGazeChromeRule.isHidden(after: .tap(pageKind: .post, isVoiceOverRunning: true), wasHidden: true))
    }

    // MARK: - 3. 投稿のページでないページでは変えない

    func testTapOnANonPostPageKeepsTheChromeShown() {
        XCTAssertFalse(SkyGazeChromeRule.isHidden(after: .tap(pageKind: .other, isVoiceOverRunning: false), wasHidden: false))
    }

    func testTapOnANonPostPageKeepsTheChromeHidden() {
        XCTAssertTrue(SkyGazeChromeRule.isHidden(after: .tap(pageKind: .other, isVoiceOverRunning: false), wasHidden: true))
    }

    // MARK: - 4. 必ず戻すきっかけ

    func testDisappearingShowsTheChrome() {
        XCTAssertFalse(SkyGazeChromeRule.isHidden(after: .disappeared, wasHidden: true))
    }

    func testEnteringTheBackgroundShowsTheChrome() {
        XCTAssertFalse(SkyGazeChromeRule.isHidden(after: .scenePhaseChanged(.background), wasHidden: true))
    }

    func testInactiveDoesNotShowTheChrome() {
        // 通知センターやアプリの切り替えを覗いただけ（.inactive）では戻さない
        XCTAssertTrue(SkyGazeChromeRule.isHidden(after: .scenePhaseChanged(.inactive), wasHidden: true))
    }

    func testBecomingActiveKeepsTheChromeHidden() {
        XCTAssertTrue(SkyGazeChromeRule.isHidden(after: .scenePhaseChanged(.active), wasHidden: true))
    }

    func testVoiceOverStartingShowsTheChrome() {
        XCTAssertFalse(SkyGazeChromeRule.isHidden(after: .voiceOverChanged(isRunning: true), wasHidden: true))
    }

    func testVoiceOverStoppingKeepsTheState() {
        XCTAssertTrue(SkyGazeChromeRule.isHidden(after: .voiceOverChanged(isRunning: false), wasHidden: true))
        XCTAssertFalse(SkyGazeChromeRule.isHidden(after: .voiceOverChanged(isRunning: false), wasHidden: false))
    }

    func testSettlingOnANonPostPageShowsTheChrome() {
        XCTAssertFalse(SkyGazeChromeRule.isHidden(after: .pageChanged(.other), wasHidden: true))
    }

    func testLoadingScreenShowsTheChrome() {
        XCTAssertFalse(SkyGazeChromeRule.isHidden(after: .screenChanged(.loading), wasHidden: true))
    }

    func testEmptyScreenShowsTheChrome() {
        XCTAssertFalse(SkyGazeChromeRule.isHidden(after: .screenChanged(.empty), wasHidden: true))
    }

    func testFailedScreenShowsTheChrome() {
        XCTAssertFalse(SkyGazeChromeRule.isHidden(after: .screenChanged(.failed), wasHidden: true))
    }

    // MARK: - 5. 消したまま

    func testSettlingOnTheNextPostPageKeepsTheChromeHidden() {
        XCTAssertTrue(SkyGazeChromeRule.isHidden(after: .pageChanged(.post), wasHidden: true))
    }

    func testSettlingOnAPostPageDoesNotHideByItself() {
        XCTAssertFalse(SkyGazeChromeRule.isHidden(after: .pageChanged(.post), wasHidden: false))
    }

    func testShowingPagesKeepsTheChromeHidden() {
        XCTAssertTrue(SkyGazeChromeRule.isHidden(after: .screenChanged(.pages), wasHidden: true))
    }

    // MARK: - 6. ページの種類

    func testOnlyASlideIsAPostPage() {
        let post = Post(id: "post-1", userId: "author-1", images: [])
        XCTAssertEqual(SkyGazeChromePageKind.make(.slide(post)), .post)
        XCTAssertEqual(SkyGazeChromePageKind.make(.blank), .other)
        XCTAssertEqual(SkyGazeChromePageKind.make(.finished), .other)
        XCTAssertEqual(SkyGazeChromePageKind.make(.loadFailed), .other)
        XCTAssertEqual(SkyGazeChromePageKind.make(nil), .other)
    }

    // MARK: - 出し入れの時間

    func testFadeTakesTwoTenthsOfASecond() {
        XCTAssertEqual(SkyGazeChromeRule.fadeDuration, 0.2)
    }
}
