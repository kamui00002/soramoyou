//
//  SkyGazeAnalyticsTests.swift
//  SoramoyouTests
//
//  「空を仰ぐ」の計測の決まり（1 回の区切りと数え方・送るイベントの名前と項目）の試験 ⭐️（sky-gaze 8.4・要件 14.1〜14.3）
//
//  確かめること:
//  1. 数え方（`SkyGazeSession`）: 違う投稿の数・音オン・空だけ表示・1 巡
//  2. 区切り（`SkyGazeSession`）: 離れた・裏へ回った、で 1 回だけ終わる。一時的な inactive では終わらない。画面に出ていない間は何もしない
//  3. 送るイベントの名前と項目（`SkyGazeAnalytics`）
//
//  曲と音のボタンのイベントを「いつ送るか」は `SkyGazeSoundControllerTests` が見る。
//  期待の値は、本体の値を読まずに、ここに直接書く（本体の値どうしを比べると、変わっても緑のままになるため）。
//  見ないもの: 画面への付け方（`SkyGazeSessionWiring` が呼ばれる時機・`SkyGazeView` から送る行）。
//  通信・Firebase には触らない。
//

@testable import Soramoyou
import SwiftUI
import XCTest

final class SkyGazeAnalyticsTests: XCTestCase {
    // MARK: - Helpers

    private typealias Snapshot = SkyGazeSession.Snapshot
    private typealias Summary = SkyGazeSession.Summary

    /// 画面の様子を作る（省いた分は、投稿 a を音オフ・文字ありで見ている、ふつうの様子）
    private func snapshot(
        _ page: SkyGazePage? = .post("a"),
        sound: Bool = false,
        clean: Bool = false,
        phase: ScenePhase = .active
    ) -> Snapshot {
        Snapshot(page: page, isSoundOn: sound, isChromeHidden: clean, scenePhase: phase)
    }

    /// 画面に出た 1 回を作る
    private func appearedSession(_ first: Snapshot) -> SkyGazeSession {
        var session = SkyGazeSession()
        session.screenAppeared(first)
        return session
    }

    // MARK: - 1. 数え方

    /// 最初のページは「止まった」の知らせなしで届く。出たときに見ている 1 枚を数えること
    func testFirstPageIsCountedWithoutAnyChange() {
        var session = appearedSession(snapshot(.post("a")))
        XCTAssertEqual(
            session.screenDisappeared(),
            Summary(slidesViewed: 1, usedSound: false, usedCleanView: false, finishedRound: false)
        )
    }

    /// 読み込みの後から届いた最初のページも数えること
    func testFirstPageArrivingAfterLoadingIsCounted() {
        var session = appearedSession(snapshot(nil))
        XCTAssertNil(session.changed(to: snapshot(.post("a"))))
        XCTAssertEqual(session.screenDisappeared()?.slidesViewed, 1)
    }

    /// 戻って見直した投稿は、もう一度は数えないこと
    func testSamePostIsCountedOnce() {
        var session = appearedSession(snapshot(.post("a")))
        for id in ["b", "a", "b", "c"] {
            XCTAssertNil(session.changed(to: snapshot(.post(id))))
        }
        XCTAssertEqual(session.screenDisappeared()?.slidesViewed, 3)
    }

    /// 投稿でないページは投稿の数に入れず、1 巡したページに着いたら finished_round になること
    func testFinishedPageMarksTheRoundWithoutCountingAsSlide() {
        var session = appearedSession(snapshot(.post("a")))
        XCTAssertNil(session.changed(to: snapshot(.finished)))
        // 新しい順番で見始めても、1 巡した事実は残る
        XCTAssertNil(session.changed(to: snapshot(.post("b"))))
        XCTAssertEqual(
            session.screenDisappeared(),
            Summary(slidesViewed: 2, usedSound: false, usedCleanView: false, finishedRound: true)
        )
    }

    /// 続きを読めないページは、投稿にも 1 巡にも数えないこと
    func testLoadFailedPageIsNeitherSlideNorFinished() {
        var session = appearedSession(snapshot(.post("a")))
        XCTAssertNil(session.changed(to: snapshot(.loadFailed)))
        XCTAssertEqual(
            session.screenDisappeared(),
            Summary(slidesViewed: 1, usedSound: false, usedCleanView: false, finishedRound: false)
        )
    }

    /// 前の回から音オンのままで入り、何も変えずに出ても、音を使った回になること
    func testSoundLeftOnFromBeforeCounts() {
        var session = appearedSession(snapshot(sound: true))
        XCTAssertEqual(
            session.screenDisappeared(),
            Summary(slidesViewed: 1, usedSound: true, usedCleanView: false, finishedRound: false)
        )
    }

    /// 途中でオンにしてオフに戻しても、使った回のままなこと（音と空だけ表示を取り違えないこと）
    func testUsingSoundThenTurningOffStillCounts() {
        var session = appearedSession(snapshot())
        XCTAssertNil(session.changed(to: snapshot(sound: true)))
        XCTAssertNil(session.changed(to: snapshot()))
        XCTAssertEqual(
            session.screenDisappeared(),
            Summary(slidesViewed: 1, usedSound: true, usedCleanView: false, finishedRound: false)
        )
    }

    func testUsingCleanViewThenRevealingStillCounts() {
        var session = appearedSession(snapshot())
        XCTAssertNil(session.changed(to: snapshot(clean: true)))
        XCTAssertNil(session.changed(to: snapshot()))
        XCTAssertEqual(
            session.screenDisappeared(),
            Summary(slidesViewed: 1, usedSound: false, usedCleanView: true, finishedRound: false)
        )
    }

    /// 1 枚も出ないうちに離れた回も、0 枚の 1 回として終わること
    func testLeavingBeforeAnythingLoadsEndsWithZeroSlides() {
        var session = appearedSession(snapshot(nil))
        XCTAssertEqual(
            session.screenDisappeared(),
            Summary(slidesViewed: 0, usedSound: false, usedCleanView: false, finishedRound: false)
        )
    }

    // MARK: - 2. 区切り

    /// 離れた後にアプリが裏へ回っても、同じ 1 回を 2 度終わらせないこと
    func testLeavingThenBackgroundEndsOnce() {
        var session = appearedSession(snapshot())
        XCTAssertNotNil(session.screenDisappeared())
        XCTAssertNil(session.changed(to: snapshot(phase: .background)))
        XCTAssertNil(session.screenDisappeared())
    }

    /// 裏へ回った後に画面が消えても、同じ 1 回を 2 度終わらせないこと
    func testBackgroundThenLeavingEndsOnce() {
        var session = appearedSession(snapshot())
        XCTAssertNil(session.changed(to: snapshot(phase: .inactive)))
        XCTAssertEqual(session.changed(to: snapshot(phase: .background))?.slidesViewed, 1)
        // 裏へ回ると空だけ表示が戻るなど、裏でも様子は変わる
        XCTAssertNil(session.changed(to: snapshot(.post("b"), phase: .background)))
        XCTAssertNil(session.screenDisappeared())
    }

    /// コントロールセンターなどの一時的な inactive では区切らず、前後の投稿を 1 回にまとめて数えること
    func testTemporaryInactiveDoesNotSplit() {
        var session = appearedSession(snapshot(.post("a")))
        XCTAssertNil(session.changed(to: snapshot(.post("a"), phase: .inactive)))
        XCTAssertNil(session.changed(to: snapshot(.post("a"))))
        XCTAssertNil(session.changed(to: snapshot(.post("b"))))
        XCTAssertEqual(session.screenDisappeared()?.slidesViewed, 2)
    }

    /// 裏から戻ったら新しい 1 回になり、前の回の数や印を持ち越さないこと
    func testReturningFromBackgroundStartsFresh() {
        var session = appearedSession(snapshot(.post("a"), sound: true, clean: true))
        XCTAssertNil(session.changed(to: snapshot(.finished, sound: true)))
        XCTAssertNil(session.changed(to: snapshot(.post("b"), sound: true)))
        XCTAssertEqual(
            session.changed(to: snapshot(.post("b"), sound: true, phase: .background)),
            Summary(slidesViewed: 2, usedSound: true, usedCleanView: true, finishedRound: true)
        )

        XCTAssertNil(session.changed(to: snapshot(.post("b"), phase: .inactive)))
        XCTAssertNil(session.changed(to: snapshot(.post("b"))))
        XCTAssertEqual(
            session.screenDisappeared(),
            Summary(slidesViewed: 1, usedSound: false, usedCleanView: false, finishedRound: false)
        )
    }

    /// 裏から inactive まで来ただけで、前に戻らずまた裏へ回ったときは、新しい 1 回と数えないこと
    func testInactiveOnTheWayBackDoesNotStart() {
        var session = appearedSession(snapshot())
        XCTAssertNotNil(session.changed(to: snapshot(phase: .background)))
        XCTAssertNil(session.changed(to: snapshot(phase: .inactive)))
        XCTAssertNil(session.changed(to: snapshot(phase: .background)))
    }

    /// 画面に出ていない間（標準の TabView の裏）の変化では、始めも終わりもせず、戻った回にも混ぜないこと
    func testChangesOffScreenAreIgnored() {
        var session = SkyGazeSession()
        XCTAssertNil(session.changed(to: snapshot(.post("a"), sound: true)))
        XCTAssertNil(session.changed(to: snapshot(.post("a"), sound: true, phase: .background)))
        XCTAssertNil(session.screenDisappeared(), "一度も出ていないのに終わった")

        session.screenAppeared(snapshot(.post("b")))
        XCTAssertNotNil(session.screenDisappeared())
        XCTAssertNil(session.changed(to: snapshot(.post("c"), sound: true)))

        session.screenAppeared(snapshot(.post("d")))
        XCTAssertEqual(
            session.screenDisappeared(),
            Summary(slidesViewed: 1, usedSound: false, usedCleanView: false, finishedRound: false)
        )
    }

    /// 「出た」が続けて 2 回来ても、数え直しにならないこと（SwiftUI の onAppear は重なることがある）
    func testRepeatedAppearKeepsTheSameSession() {
        var session = appearedSession(snapshot(.post("a"), sound: true))
        session.screenAppeared(snapshot(.post("b")))
        XCTAssertEqual(
            session.screenDisappeared(),
            Summary(slidesViewed: 2, usedSound: true, usedCleanView: false, finishedRound: false)
        )
    }

    // MARK: - 3. 送るイベント

    private func assertEvent(
        _ event: SkyGazeAnalytics.Event?,
        name: String,
        parameters: [String: Any],
        line: UInt = #line
    ) {
        XCTAssertEqual(event?.name, name, line: line)
        // 項目の過不足も見るため、辞書ごと比べる
        XCTAssertEqual(event.map { $0.parameters as NSDictionary }, parameters as NSDictionary, line: line)
    }

    func testSessionEndedEvent() {
        // 4 つの項目の取り違えが分かるよう、2 通りの組で見る
        assertEvent(
            SkyGazeAnalytics.sessionEnded(Summary(slidesViewed: 7, usedSound: true, usedCleanView: false, finishedRound: false)),
            name: "sky_gaze_session_ended",
            parameters: ["slides_viewed": 7, "used_sound": true, "used_clean_view": false, "finished_round": false,
                         "ads_viewed": 0, "ended_on_ad": false, "ad_tapped": false]
        )
        assertEvent(
            SkyGazeAnalytics.sessionEnded(Summary(slidesViewed: 3, usedSound: false, usedCleanView: true, finishedRound: false)),
            name: "sky_gaze_session_ended",
            parameters: ["slides_viewed": 3, "used_sound": false, "used_clean_view": true, "finished_round": false,
                         "ads_viewed": 0, "ended_on_ad": false, "ad_tapped": false]
        )
    }

    func testSoundToggledEvent() {
        assertEvent(SkyGazeAnalytics.soundToggled(isOn: true), name: "sky_gaze_sound_toggled", parameters: ["is_on": true])
        assertEvent(SkyGazeAnalytics.soundToggled(isOn: false), name: "sky_gaze_sound_toggled", parameters: ["is_on": false])
    }

    func testCleanViewToggledEventIsSentOnlyWhenItChanged() {
        assertEvent(
            SkyGazeAnalytics.cleanViewToggled(from: false, to: true),
            name: "sky_gaze_clean_view_toggled",
            parameters: ["is_hidden": true]
        )
        assertEvent(
            SkyGazeAnalytics.cleanViewToggled(from: true, to: false),
            name: "sky_gaze_clean_view_toggled",
            parameters: ["is_hidden": false]
        )
        // VoiceOver が動いている間は、押しても変わらない
        XCTAssertNil(SkyGazeAnalytics.cleanViewToggled(from: false, to: false))
    }

    func testCommentAddedEventIsSentOnlyForAdding() {
        assertEvent(
            SkyGazeAnalytics.commentAdded(delta: 1, isOwnPost: true),
            name: "sky_gaze_comment_added",
            parameters: ["is_own_post": true]
        )
        assertEvent(
            SkyGazeAnalytics.commentAdded(delta: 1, isOwnPost: false),
            name: "sky_gaze_comment_added",
            parameters: ["is_own_post": false]
        )
        XCTAssertNil(SkyGazeAnalytics.commentAdded(delta: -1, isOwnPost: true), "消したときに送った")
    }

    func testIsOwnPost() {
        let post = Post(id: "sky-1", userId: "author-1", images: [])
        XCTAssertTrue(SkyGazeAnalytics.isOwnPost(post, viewerUserId: "author-1"))
        XCTAssertFalse(SkyGazeAnalytics.isOwnPost(post, viewerUserId: "someone-else"))
        XCTAssertFalse(SkyGazeAnalytics.isOwnPost(post, viewerUserId: nil))
        // 投稿が引けず、見る人もゲスト: 「無い」どうしを同じ人と取り違えない
        XCTAssertFalse(SkyGazeAnalytics.isOwnPost(nil, viewerUserId: nil))
    }
}
