//
//  GuestTabSkyGazeTests.swift
//  SoramoyouTests
//
//  ゲストのタブ（`GuestTabView`）に「空を仰ぐ」を入れた分の決まりの試験 ⭐️（sky-gaze 8.3・要件 7.1・10.1・10.4・12.1）
//
//  確かめること:
//  1. タブの並びと名前・絵
//  2. 計測の画面名（前からある 3 つは一字も変わっていない）
//  3. タブバーを隠すのは、「空を仰ぐ」のタブで空だけ表示のときだけ
//     （ほかのタブで隠すと、タブバーが消えたまま動けなくなる）
//  4. 画面が裏に残っている間は、写真の先読みを渡さない
//  5. 画面が裏に残っている間は、曲の失敗を読み上げない
//  6. 空だけ表示でタブバーが消えて、下の安全領域が減った分だけ、下を空ける（写真を動かさないため）
//
//  期待の値は、本体の値を読まずに、ここに直接書く（本体の値どうしを比べると、変わっても緑のままになるため）。
//  見ないもの: 画面への付け方（タブバーが本当に消えるか・いつ読み込みが始まるか・裏の画面へ変化が届くか）。副作用なしの関数だけを試す。
//  通信・Firebase には触らない。
//

@testable import Soramoyou
import XCTest

final class GuestTabSkyGazeTests: XCTestCase {
    // MARK: - 1. タブの並び

    func testTabTitlesAreInOrder() {
        XCTAssertEqual(
            GuestTabView.Tab.allCases.map(\.title),
            ["ホーム", "空を仰ぐ", "検索", "ログイン"]
        )
    }

    func testTabIconsAreInOrder() {
        XCTAssertEqual(
            GuestTabView.Tab.allCases.map(\.icon),
            ["house.fill", "sun.haze", "magnifyingglass", "person.crop.circle.badge.plus"]
        )
    }

    // MARK: - 2. 画面名

    func testScreenNamesAreFixedEnglishNames() {
        // 画面名は英語の固定名（一覧は docs/analytics-screen-names.md。旧: 「ゲスト: ホーム」などの日本語）
        XCTAssertEqual(GuestTabView.Tab.home.screen.rawValue, "guest_home")
        XCTAssertEqual(GuestTabView.Tab.search.screen.rawValue, "guest_search")
        XCTAssertEqual(GuestTabView.Tab.login.screen.rawValue, "guest_signup_prompt")
    }

    func testSkyGazeScreenNameIsForGuest() {
        // ログインした人の「空を仰ぐ」（sky_gaze）とは別の名前（要件 10.4）
        XCTAssertEqual(GuestTabView.Tab.skyGaze.screen.rawValue, "guest_sky_gaze")
        XCTAssertNotEqual(GuestTabView.Tab.skyGaze.screen, AppScreen.skyGaze)
    }

    // MARK: - 3. タブバーを隠すか

    func testTabBarIsHiddenOnSkyGazeWhenChromeIsHidden() {
        XCTAssertTrue(GuestTabView.isTabBarHidden(selectedTab: .skyGaze, isSkyGazeChromeHidden: true))
    }

    func testTabBarIsShownOnSkyGazeWhenChromeIsShown() {
        XCTAssertFalse(GuestTabView.isTabBarHidden(selectedTab: .skyGaze, isSkyGazeChromeHidden: false))
    }

    func testTabBarIsAlwaysShownOnOtherTabs() {
        let otherTabs: [GuestTabView.Tab] = [.home, .search, .login]
        for tab in otherTabs {
            for isChromeHidden in [true, false] {
                XCTAssertFalse(
                    GuestTabView.isTabBarHidden(selectedTab: tab, isSkyGazeChromeHidden: isChromeHidden),
                    "\(tab.title) のタブでは隠さない（空だけ表示=\(isChromeHidden)）"
                )
            }
        }
    }

    // MARK: - 4. 裏にいる間の先読み

    func testPrefetchTargetsArePassedThroughOnScreen() throws {
        let first = try XCTUnwrap(URL(string: "https://example.com/1.jpg"))
        let second = try XCTUnwrap(URL(string: "https://example.com/2.jpg"))
        // 近い順のまま渡る
        XCTAssertEqual(SkyGazePhotoPrefetchPlan.targets([first, second], isOnScreen: true), [first, second])
    }

    func testPrefetchTargetsAreEmptyOffScreen() throws {
        let url = try XCTUnwrap(URL(string: "https://example.com/1.jpg"))
        XCTAssertEqual(SkyGazePhotoPrefetchPlan.targets([url], isOnScreen: false), [])
    }

    // MARK: - 5. 裏にいる間の失敗の読み上げ

    func testFailureIsAnnouncedForCurrentTrackOnScreen() {
        XCTAssertTrue(shouldAnnounceFailure())
    }

    func testFailureIsNotAnnouncedOffScreen() {
        XCTAssertFalse(shouldAnnounceFailure(isVisible: false))
    }

    func testFailureIsNotAnnouncedWhileCovered() {
        XCTAssertFalse(shouldAnnounceFailure(isCovered: true))
    }

    func testFailureOfAnotherTrackIsNotAnnounced() {
        XCTAssertFalse(shouldAnnounceFailure(currentTrackId: "track-b"))
        // 曲の無いページ
        XCTAssertFalse(shouldAnnounceFailure(currentTrackId: nil))
    }

    // MARK: - 6. タブバーが消えて減った分

    func testCompensationRemainsUntilInsetFullyReturns() {
        // 一度も隠していない
        let neverHidden = makeMemory(after: [reading(83)])
        XCTAssertEqual(neverHidden.compensation, 0, accuracy: 0.001)
        // 戻すために押した直後（値がまだ小さい）。ここで 0 にすると、写真が 1 コマだけ下に飛ぶ
        let justShown = makeMemory(after: [reading(83), reading(34, isTabBarShown: false), reading(34)])
        XCTAssertEqual(justShown.compensation, 49, accuracy: 0.001)
        // 戻る途中（83 − 50）
        let onTheWay = justShown.updated(with: reading(50))
        XCTAssertEqual(onTheWay.compensation, 33, accuracy: 0.001)
        // 戻り切った（途中の値を通っても、いきなり戻っても）
        XCTAssertEqual(onTheWay.updated(with: reading(83)).compensation, 0, accuracy: 0.001)
        XCTAssertEqual(justShown.updated(with: reading(83)).compensation, 0, accuracy: 0.001)
    }

    func testCompensationIsTheDifferenceWhenTabBarIsHidden() {
        let memory = makeMemory(after: [reading(83), reading(34, isTabBarShown: false)])
        XCTAssertEqual(memory.compensation, 49, accuracy: 0.001)
    }

    func testCompensationIsZeroWhenInsetHasNotDecreased() {
        // 消し始めた直後（まだ減っていない）
        let same = makeMemory(after: [reading(83), reading(83, isTabBarShown: false)])
        XCTAssertEqual(same.compensation, 0, accuracy: 0.001)
        // 増えていても、負の量にはしない
        let larger = makeMemory(after: [reading(34), reading(83, isTabBarShown: false)])
        XCTAssertEqual(larger.compensation, 0, accuracy: 0.001)
    }

    func testCompensationIsZeroBeforeMeasuring() {
        XCTAssertEqual(makeMemory(after: []).compensation, 0, accuracy: 0.001)
        // 出ている間の値を、まだ一度も測っていない
        let hiddenOnly = makeMemory(after: [reading(34, isTabBarShown: false)])
        XCTAssertEqual(hiddenOnly.compensation, 0, accuracy: 0.001)
    }

    func testOldValueIsNotUsedAfterSizeChanges() {
        // 消えている間に横向きになった
        let rotated = makeMemory(after: [reading(83), reading(21, isTabBarShown: false, size: landscape)])
        XCTAssertEqual(rotated.compensation, 0, accuracy: 0.001)
    }

    func testValueIsRememberedAgainAfterSizeChanges() {
        // 横向きで出し直したら、前の向きより小さい値でも覚え直す（70 − 21）
        let memory = makeMemory(after: [
            reading(83),
            reading(21, isTabBarShown: false, size: landscape),
            reading(70, size: landscape),
            reading(21, isTabBarShown: false, size: landscape),
        ])
        XCTAssertEqual(memory.compensation, 49, accuracy: 0.001)
    }

    func testValuesOnTheWayAreNotRemembered() {
        // 消える途中（60）・戻る途中（34・50）の値を覚えず、途中でもう一度消しても 83 からの差になる
        let memory = makeMemory(after: [
            reading(83),
            reading(60, isTabBarShown: false),
            reading(34, isTabBarShown: false),
            reading(34),
            reading(50),
            reading(34, isTabBarShown: false),
        ])
        XCTAssertEqual(memory.compensation, 49, accuracy: 0.001)
    }

    func testTemporaryLargeValueIsReplacedWhileShown() {
        // キーボードなどの大きい値が紛れても、出ている間に元へ戻れば覚え直す（大きいまま残さない）
        let memory = makeMemory(after: [reading(83), reading(336), reading(83), reading(34, isTabBarShown: false)])
        XCTAssertEqual(memory.compensation, 49, accuracy: 0.001)
    }

    func testSameReadingDoesNotChangeMemory() {
        // 覚えが同じなら画面は書き込まない（描き直しを繰り返さない）ので、同じ値で覚えが変わらないこと
        let shown = makeMemory(after: [reading(83)])
        XCTAssertEqual(shown.updated(with: reading(83)), shown)
        let hidden = makeMemory(after: [reading(83), reading(34, isTabBarShown: false)])
        XCTAssertEqual(hidden.updated(with: reading(34, isTabBarShown: false)), hidden)
    }

    // MARK: - Private Methods

    /// 縦向き・横向きの画面全体の大きさ（見本の値）
    private let portrait = CGSize(width: 402, height: 874)
    private let landscape = CGSize(width: 874, height: 402)

    /// 下の安全領域を 1 回測った値（既定は、縦向きでタブバーが出ている）
    private func reading(
        _ bottomInset: CGFloat,
        isTabBarShown: Bool = true,
        size: CGSize? = nil
    ) -> GuestTabView.TabBarInsetReading {
        GuestTabView.TabBarInsetReading(
            containerSize: size ?? portrait,
            bottomInset: bottomInset,
            isTabBarShown: isTabBarShown
        )
    }

    /// 測った値を順に受け取った後の覚え
    private func makeMemory(after readings: [GuestTabView.TabBarInsetReading]) -> GuestTabView.TabBarInsetMemory {
        readings.reduce(GuestTabView.TabBarInsetMemory()) { $0.updated(with: $1) }
    }

    /// 曲 track-a が失敗したとき、読み上げるか（既定は、読み上げる条件が全部そろった状況。試験では 1 つだけ変える）
    private func shouldAnnounceFailure(
        currentTrackId: String? = "track-a",
        isVisible: Bool = true,
        isCovered: Bool = false
    ) -> Bool {
        SkyGazeSoundGate.shouldAnnounceFailure(
            failedTrackId: "track-a",
            currentTrackId: currentTrackId,
            isVisible: isVisible,
            isCovered: isCovered
        )
    }
}
