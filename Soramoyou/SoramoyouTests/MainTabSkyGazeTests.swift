//
//  MainTabSkyGazeTests.swift
//  SoramoyouTests
//
//  ログイン後のタブ（`MainTabView`）に「空を仰ぐ」を入れた分の決まりの試験 ⭐️（sky-gaze 8.1・要件 1.1・6.8・7.1・7.2・9.8）
//
//  確かめること:
//  1. タブの並びと名前・「空を仰ぐ」のアイコン
//  2. タブバーを隠すのは、「空を仰ぐ」のタブで空だけ表示のときだけ
//     （ほかのタブで隠すと、タブバーが消えたまま動けなくなる）
//  3. そらとも・お知らせのどちらかが出ていれば覆われている扱いで、閉じ終わった回数はそのまま渡る
//  4. 「空を仰ぐ」の下に空ける量は、タブバーの高さに、投稿ボタンが上へ出る 10pt を足した量
//
//  期待の値は、本体の定数を読まずに、ここに直接書く（定数どうしを比べると、定数が変わっても緑のままになるため）。
//  見ないもの: 画面への付け方（どの引数を渡すか・`onDismiss` で回数が進むか・空きがページの中まで届くか）。副作用なしの関数だけを試す。
//  通信・Firebase には触らない。
//

@testable import Soramoyou
import XCTest

final class MainTabSkyGazeTests: XCTestCase {
    // MARK: - 1. タブの並び

    func testTabTitlesAreInOrder() {
        XCTAssertEqual(
            MainTabView.Tab.allCases.map(\.title),
            ["ホーム", "ギャラリー", "投稿", "空を仰ぐ", "プロフィール"]
        )
    }

    func testTabRawValuesAreZeroToFourInOrder() {
        XCTAssertEqual(MainTabView.Tab.allCases.map(\.rawValue), [0, 1, 2, 3, 4])
    }

    func testSkyGazeTabIcons() {
        XCTAssertEqual(MainTabView.Tab.skyGaze.icon, "sun.haze")
        XCTAssertEqual(MainTabView.Tab.skyGaze.selectedIcon, "sun.haze.fill")
    }

    // MARK: - 2. タブバーを隠すか

    func testTabBarIsHiddenOnSkyGazeWhenChromeIsHidden() {
        XCTAssertTrue(MainTabView.isTabBarHidden(selectedTab: .skyGaze, isSkyGazeChromeHidden: true))
    }

    func testTabBarIsShownOnSkyGazeWhenChromeIsShown() {
        XCTAssertFalse(MainTabView.isTabBarHidden(selectedTab: .skyGaze, isSkyGazeChromeHidden: false))
    }

    func testTabBarIsShownOnOtherTabsEvenWhenChromeIsHidden() {
        let otherTabs: [MainTabView.Tab] = [.home, .gallery, .post, .profile]
        for tab in otherTabs {
            XCTAssertFalse(
                MainTabView.isTabBarHidden(selectedTab: tab, isSkyGazeChromeHidden: true),
                "\(tab.title) のタブでは隠さない"
            )
        }
    }

    func testTabBarIsShownOnOtherTabsWhenChromeIsShown() {
        let otherTabs: [MainTabView.Tab] = [.home, .gallery, .post, .profile]
        for tab in otherTabs {
            XCTAssertFalse(
                MainTabView.isTabBarHidden(selectedTab: tab, isSkyGazeChromeHidden: false),
                "\(tab.title) のタブでは隠さない"
            )
        }
    }

    // MARK: - 3. 持ち主の覆い

    func testHostIsNotCoveredWhenNothingIsPresented() {
        XCTAssertFalse(hostCover(isSoratomoPresented: false, isWhatsNewPresented: false).isCovered)
    }

    func testHostIsCoveredWhenOnlySoratomoIsPresented() {
        XCTAssertTrue(hostCover(isSoratomoPresented: true, isWhatsNewPresented: false).isCovered)
    }

    func testHostIsCoveredWhenOnlyWhatsNewIsPresented() {
        XCTAssertTrue(hostCover(isSoratomoPresented: false, isWhatsNewPresented: true).isCovered)
    }

    func testHostIsCoveredWhenBothArePresented() {
        XCTAssertTrue(hostCover(isSoratomoPresented: true, isWhatsNewPresented: true).isCovered)
    }

    func testHostDismissCountIsPassedThrough() {
        // 出ているかどうかに関わらず、数えた回数がそのまま入る（足したり 0 に戻したりしない）
        XCTAssertEqual(hostCover(isSoratomoPresented: false, isWhatsNewPresented: false, dismissCount: 3).dismissCount, 3)
        XCTAssertEqual(hostCover(isSoratomoPresented: true, isWhatsNewPresented: false, dismissCount: 4).dismissCount, 4)
        XCTAssertEqual(hostCover(isSoratomoPresented: false, isWhatsNewPresented: true, dismissCount: 5).dismissCount, 5)
    }

    // MARK: - 4. 下に空ける量

    func testBottomInsetAddsPostButtonLiftToTabBarHeight() {
        XCTAssertEqual(MainTabView.skyGazeBottomInset(tabBarHeight: 94), 104, accuracy: 0.001)
    }

    func testBottomInsetIsPostButtonLiftWhenHeightIsZero() {
        // まだ高さを測れていないときも、投稿ボタンが出る分は空ける
        XCTAssertEqual(MainTabView.skyGazeBottomInset(tabBarHeight: 0), 10, accuracy: 0.001)
    }

    // MARK: - Private Methods

    /// 持ち主の覆い（回数を見ない試験では 0 回にする）
    private func hostCover(
        isSoratomoPresented: Bool,
        isWhatsNewPresented: Bool,
        dismissCount: Int = 0
    ) -> SkyGazeHostCover {
        MainTabView.skyGazeHostCover(
            isSoratomoPresented: isSoratomoPresented,
            isWhatsNewPresented: isWhatsNewPresented,
            dismissCount: dismissCount
        )
    }
}
