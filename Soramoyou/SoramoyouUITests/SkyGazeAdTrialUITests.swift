//
//  SkyGazeAdTrialUITests.swift ⭐️☁️
//  SoramoyouUITests
//
//  「空を仰ぐ」の縦めくりにテスト広告を 1 枚載せて、押せるままかを SDK の知らせの数で確かめる（sky-gaze 10.2）。
//
//  見る物（ほかに、着いてすぐ押すと「押された」が来る、という基準の 1 本）:
//  1. 手前の空に止まっている間は「表示された」が 0 回。広告に着くと 1 回。描き直しても 1 回のまま
//  2. 広告 → 次の空 → 広告と戻った後に押すと「押された」が来る
//  3. 2 枚先まで進んで戻り、ビューが作り直された後でも「押された」が来る
//  4. 陽性対照: 作り直したビューに広告を渡さない版では、3 と同じ手順で「押された」が来ない
//
//  ⚠️ Google のテスト広告を読むので通信がいる。読めなかったら失敗でなくスキップにする（在庫や通信の都合で、作りの良し悪しではないため）。
//     スキップは「確かめた」ではない。
//

import XCTest

final class SkyGazeAdTrialUITests: XCTestCase {
    var app: XCUIApplication!

    // MARK: - 定数（SkyGazeAdTrialView.swift と同じ値）

    private static let currentID = "SkyGazeAdTrial.current"
    private static let loadStateID = "SkyGazeAdTrial.loadState"
    private static let impressionsID = "SkyGazeAdTrial.impressions"
    private static let clicksID = "SkyGazeAdTrial.clicks"
    private static let madeViewsID = "SkyGazeAdTrial.madeViews"
    private static let redrawsID = "SkyGazeAdTrial.redraws"
    private static let audioID = "SkyGazeAdTrial.audio"
    private static let redrawButtonID = "SkyGazeAdTrial.redrawButton"
    private static let appendButtonID = "SkyGazeAdTrial.appendButton"
    private static let callToActionID = "SkyGazeAdTrial.callToAction"

    // MARK: - Setup

    override func setUpWithError() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    override func tearDownWithError() throws {
        app = nil
    }

    // MARK: - 1. 「表示された」の数え方

    func testImpressionIsRecordedOnceAndOnlyWhenTheAdIsShown() throws {
        try launchTrial()
        try swipe(up: true, to: "sky-10")
        // 隣に広告があるだけの所で待つ（すぐ見ると、まだ来ていないだけでも緑になる）
        assertLabelStays(Self.impressionsID, "0", for: 5)

        try swipe(up: true, to: "ad")
        try waitForLabel(Self.impressionsID, "1")
        attachScreenshot(name: "広告に止まった所")

        for count in 1 ... 3 {
            app.buttons[Self.redrawButtonID].tap()
            try waitForLabel(Self.redrawsID, "\(count)")
        }
        app.buttons[Self.appendButtonID].tap()
        assertLabelStays(Self.impressionsID, "1", for: 5)
        XCTAssertEqual(element(Self.audioID).label, "same", "音声の窓口の設定が変わった")
    }

    // MARK: - 基準. 着いてすぐ押せる

    /// 2 と 3 が赤のとき、「めくったせい」か「座標で押しても SDK が数えない」かを分けるための基準
    func testAdIsTappableRightAfterArriving() throws {
        try launchTrial()
        try goToAd()
        try tapCallToAction()
        try waitForLabel(Self.clicksID, "1")
    }

    // MARK: - 2. 戻った後も押せる

    func testAdIsTappableAfterGoingOnePageForwardAndBack() throws {
        try launchTrial()
        try goToAd()
        try swipe(up: true, to: "sky-12")
        try swipe(up: false, to: "ad")
        try tapCallToAction()
        try waitForLabel(Self.clicksID, "1")
    }

    // MARK: - 3. ビューが作り直された後も押せる

    func testAdIsTappableAfterItsViewIsRebuilt() throws {
        try launchTrial()
        try goToAdWithRebuiltView()
        try tapCallToAction()
        try waitForLabel(Self.clicksID, "1")
    }

    // MARK: - 4. 陽性対照

    func testControlAdIsNotTappableWhenTheRebuiltViewIsNotBound() throws {
        try launchTrial(extraArguments: ["-SkyGazeAdTrialSkipRebind"])
        try goToAdWithRebuiltView()
        try tapCallToAction()
        assertLabelStays(Self.clicksID, "0", for: 5)
    }

    // MARK: - Private Methods（手順）

    /// 試しの画面を起こし、広告が読めるまで待つ（読めなければスキップ）
    private func launchTrial(extraArguments: [String] = []) throws {
        app = XCUIApplication()
        app.launchArguments = ["UI_TESTING", "-SkyGazeAdTrial"] + extraArguments
        app.launch()
        let state = element(Self.loadStateID)
        XCTAssertTrue(state.waitForExistence(timeout: 20), "試しの画面が出ない")
        let done = expectation(for: NSPredicate(format: "label != %@", "waiting"), evaluatedWith: state)
        let result = XCTWaiter().wait(for: [done], timeout: 60)
        try XCTSkipIf(result != .completed || state.label != "loaded", "テスト広告を読めなかった: \(state.label)")
        try waitForLabel(Self.currentID, "sky-9")
    }

    private func goToAd() throws {
        try swipe(up: true, to: "sky-10")
        try swipe(up: true, to: "ad")
        try waitForLabel(Self.impressionsID, "1")
    }

    /// 広告を見た後、2 枚先まで進んで戻る（ページ送りが広告の入れ物を手放し、作り直す）
    private func goToAdWithRebuiltView() throws {
        try goToAd()
        let madeBefore = try XCTUnwrap(Int(element(Self.madeViewsID).label))
        try swipe(up: true, to: "sky-12")
        try swipe(up: true, to: "sky-13")
        try swipe(up: false, to: "sky-12")
        try swipe(up: false, to: "ad")
        // 作り直されていなければ、この試験は何も確かめていない
        let madeAfter = try XCTUnwrap(Int(element(Self.madeViewsID).label))
        XCTAssertGreaterThan(madeAfter, madeBefore, "広告のビューが作り直されていない（前提が崩れている）")
    }

    /// 行動ボタンを押し、アプリの外へ出ていたら戻す
    private func tapCallToAction() throws {
        let button = element(Self.callToActionID)
        XCTAssertTrue(button.waitForExistence(timeout: 10), "行動ボタンが無い")
        attachScreenshot(name: "押す直前")
        // 広告の上から払っただけで数えられていないか（要件 15 の 27）。
        // ここが 0 でないと、押せていなくても後の「1 になる」が緑になってしまう
        XCTAssertEqual(element(Self.clicksID).label, "0", "押す前に「押された」が数えられている")
        // 部品の側は押すのを受けない設定なので、座標で押す
        button.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        // 広告の先は Safari で開くことがある。待ってから戻す
        if app.wait(for: .runningBackground, timeout: 8) {
            attachScreenshot(name: "広告の先")
            app.activate()
        } else {
            attachScreenshot(name: "押した後（アプリの中）")
        }
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15))
    }

    /// 1 枚めくり、決めたページに止まるまで待つ
    private func swipe(up: Bool, to page: String) throws {
        if up {
            app.swipeUp()
        } else {
            app.swipeDown()
        }
        try waitForLabel(Self.currentID, page)
    }

    // MARK: - Private Methods（読む）

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier]
    }

    private func waitForLabel(_ identifier: String, _ label: String, timeout: TimeInterval = 15) throws {
        let target = element(identifier)
        let done = expectation(for: NSPredicate(format: "label == %@", label), evaluatedWith: target)
        guard XCTWaiter().wait(for: [done], timeout: timeout) == .completed else {
            attachScreenshot(name: "待ちきれなかった所")
            XCTFail("\(identifier) が \(label) にならない（今: \(target.exists ? target.label : "見つからない")）")
            return
        }
    }

    /// 決めた秒数、値が変わらないことを見る
    private func assertLabelStays(_ identifier: String, _ label: String, for seconds: TimeInterval) {
        let target = element(identifier)
        XCTAssertEqual(target.label, label)
        let changed = expectation(for: NSPredicate(format: "label != %@", label), evaluatedWith: target)
        XCTAssertEqual(XCTWaiter().wait(for: [changed], timeout: seconds), .timedOut, "\(identifier) が \(label) から変わった（今: \(target.label)）")
    }

    private func attachScreenshot(name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
