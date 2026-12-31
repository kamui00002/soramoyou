//
//  SkyGazeAdCardUITests.swift ⭐️☁️
//  SoramoyouUITests
//
//  「空を仰ぐ」の広告カードを、見本（-SkyGazeAdSample）で確かめる（sky-gaze 10.6・要件 15 の 21〜32）。
//
//  並び: 投稿 1〜10 → 広告 → 投稿 11〜。10 枚目の投稿だけに偽の曲が付く。最後の 2 本のほかは通信しない。
//
//  ⚠️ 最後の 2 本は Google のテスト広告を読む。読めなかったらスキップにする。スキップは「確かめた」ではない。
//

import XCTest

final class SkyGazeAdCardUITests: XCTestCase {
    var app: XCUIApplication!

    // MARK: - 定数（SkyGazeAdSampleView.swift・SkyGazeAdCardView.swift と同じ値）

    private static let currentID = "SkyGazeAdSample.current"
    private static let chromeHiddenID = "SkyGazeAdSample.chromeHidden"
    private static let soundID = "SkyGazeAdSample.sound"
    private static let addedViewsID = "SkyGazeAdSample.addedViews"
    private static let tapsID = "SkyGazeAdSample.taps"
    private static let shownID = "SkyGazeAdSample.shown"
    private static let adViewsID = "SkyGazeAdSample.adViews"
    private static let returnsID = "SkyGazeAdSample.returns"
    private static let sessionAdTappedID = "SkyGazeAdSample.sessionAdTapped"
    private static let tabBarID = "SkyGazeAdSample.tabBar"
    private static let badgeID = "SkyGazeAdCard.badge"
    private static let headlineID = "SkyGazeAdCard.headline"
    private static let callToActionID = "SkyGazeAdCard.callToAction"
    private static let nextButtonID = "SkyGazeAdCard.nextButton"
    /// 公式の検査（Native Validator）の窓の文。合格と、問題あり（「1 implementation issue found」など）
    private static let validatorPassed = "No implementation issues found"
    private static let validatorIssuePattern = "^[0-9]+ implementation issues? found.*"
    private static let largestText = ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL"]

    // MARK: - Setup

    override func setUpWithError() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    override func tearDownWithError() throws {
        XCUIDevice.shared.orientation = .portrait
        app = nil
    }

    // MARK: - 進む・戻る

    func testNextButtonAndSwipesMoveAcrossTheAd() throws {
        try launchAndGoToAd()
        app.buttons[Self.nextButtonID].tap()
        try waitForLabel(Self.currentID, "ad-sample-11")
        app.swipeDown()
        try waitForLabel(Self.currentID, "ad")
        XCTAssertTrue(element(Self.callToActionID).isHittable, "戻ったら、行動ボタンが見えない")
        app.swipeDown()
        try waitForLabel(Self.currentID, "ad-sample-10")
    }

    // MARK: - 空だけ表示

    func testCleanViewIsKeptAcrossTheAdAndMarginsDoNothing() throws {
        try launchAndGoToAd()
        // 出ているとき: 余白を押しても変わらない
        tapMargin()
        assertLabelStays(Self.chromeHiddenID, "shown", for: 2)
        assertLabelStays(Self.currentID, "ad", for: 1)

        app.swipeDown()
        try waitForLabel(Self.currentID, "ad-sample-10")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).tap()
        try waitForLabel(Self.chromeHiddenID, "hidden")

        // 消したまま広告へ。カードは出ていて、余白を押しても戻らない
        app.swipeUp()
        try waitForLabel(Self.currentID, "ad")
        XCTAssertTrue(app.buttons[Self.nextButtonID].isHittable, "空だけ表示で「次の空へ」が消えた")
        XCTAssertTrue(element(Self.headlineID).isHittable, "空だけ表示で広告が消えた")
        tapMargin()
        assertLabelStays(Self.chromeHiddenID, "hidden", for: 2)
        app.swipeUp()
        try waitForLabel(Self.currentID, "ad-sample-11")
        assertLabelStays(Self.chromeHiddenID, "hidden", for: 2)
    }

    // MARK: - 曲

    func testMusicStopsAtTheAdAndSoundStaysOn() throws {
        try launchAndGoToAd()
        app.swipeDown()
        try waitForLabel(Self.currentID, "ad-sample-10")
        let button = element("skyGazeSoundButton.ad-sample-10")
        XCTAssertTrue(button.waitForExistence(timeout: 10), "前提: 10 枚目に音のボタンが出る")
        button.tap()
        try waitForLabel(Self.soundID, "on/playing")
        app.swipeUp()
        try waitForLabel(Self.currentID, "ad")
        try waitForLabel(Self.soundID, "on/silent")
        app.swipeDown()
        try waitForLabel(Self.soundID, "on/playing")
    }

    // MARK: - 見た目

    func testPartsDoNotOverlap() throws {
        for (name, arguments) in [("標準", []), ("最大・一番長い文", Self.largestText + ["-SkyGazeAdSampleLong"])] {
            try launchAndGoToAd(arguments + ["-SkyGazeAdSampleTabBar"])
            try assertPartsAreApart("\(name)・縦")
            XCUIDevice.shared.orientation = .landscapeLeft
            // 回り終えるのを待つ
            let turned = expectation(for: NSPredicate { [app] _, _ in
                guard let frame = app?.frame else { return false }
                return frame.width > frame.height
            }, evaluatedWith: nil)
            wait(for: [turned], timeout: 10)
            try waitForLabel(Self.currentID, "ad")
            sleep(1)
            try assertPartsAreApart("\(name)・横")
            XCUIDevice.shared.orientation = .portrait
        }
    }

    // MARK: - 戻ってきたとき

    /// ほかのアプリから戻ると、広告の見直しとフラグの読み直しの口が呼ばれる（要件 15 の 6・15・19 の配線）
    func testComingBackToTheAppChecksTheAds() throws {
        launch()
        try waitForLabel(Self.currentID, "ad-sample-01")
        // 起動のときは「画面に出た」と「アプリが前に来た」の両方が届くことがあり、回数は決まらない。
        // その分を下の「増えた」と取り違えないように、数が動かなくなったことを見てから始める
        sleep(3)
        let before = try XCTUnwrap(Int(element(Self.returnsID).label))
        XCTAssertGreaterThan(before, 0, "前提: 画面に出たときに 1 回は見直す")
        assertLabelStays(Self.returnsID, "\(before)", for: 3)
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 10))
        app.activate()
        try waitForLabel(Self.returnsID, "\(before + 1)")
    }

    // MARK: - 本物のテスト広告

    func testRealTestAdPassesTheOfficialValidator() throws {
        launch(["-SkyGazeAdSampleLive"])
        // 読めるまでの時間で場所がずれるので、着くまで払う
        for _ in 0 ..< 18 where element(Self.currentID).label != "ad" {
            app.swipeUp()
            sleep(1)
        }
        try XCTSkipIf(element(Self.currentID).label != "ad", "テスト広告を読めなかった")
        // 検査の窓は、合格でも同じ題名で出て、しばらくすると消える。合格の文が出たことまで見る
        let passed = app.staticTexts[Self.validatorPassed].firstMatch.waitForExistence(timeout: 15)
        attachScreenshot(name: "本物のテスト広告")
        XCTAssertTrue(passed, "公式の検査の合格の文が出ない")
        let added = element(Self.addedViewsID).label
        let addedNote = XCTAttachment(string: "SDK が足したビュー: \(added)")
        // 成功しても残す（既定では、成功すると消える）
        addedNote.lifetime = .keepAlways
        add(addedNote)
        // 右上の印（AdChoices）の入れ物。印の大きさは広告しだいで、テスト広告では 0 のことがある（見え方は本番の広告で確かめる）
        XCTAssertTrue(added.contains("AttributionView"), "SDK が AdChoices の入れ物を足していない: \(added)")

        app.swipeUp()
        sleep(2)
        app.swipeDown()
        try waitForLabel(Self.currentID, "ad")
        XCTAssertTrue(element(Self.callToActionID).isHittable, "戻ったら、行動ボタンが見えない")
        // 戻った後は、検査の窓がもう出ないことがある。問題を告げる文が出ないことだけを見る
        let issue = app.staticTexts.matching(NSPredicate(format: "label MATCHES %@", Self.validatorIssuePattern)).firstMatch
        let hasIssue = issue.waitForExistence(timeout: 5)
        attachScreenshot(name: "本物のテスト広告（戻った後）")
        XCTAssertFalse(hasIssue, "戻った後に、公式の検査の警告が出た")
    }

    /// 広告を越えて戻った後も押せて、「押された」が画面の計測の口まで 1 回だけ届く（要件 15 の 27・28・35）
    func testRealTestAdIsTappableAfterComingBack() throws {
        launch(["-SkyGazeAdSampleLive"])
        XCTAssertEqual(element(Self.shownID).label, "0", "前提: まだ広告は出ていない")
        for _ in 0 ..< 18 where element(Self.currentID).label != "ad" {
            app.swipeUp()
            sleep(1)
        }
        try XCTSkipIf(element(Self.currentID).label != "ad", "テスト広告を読めなかった")
        // SDK の「表示された」が、計測へ送る口まで届く（要件 15 の 35）
        try waitForLabel(Self.shownID, "1")
        // 検査の窓が行動ボタンに重なることがあるので、消えるまで待つ
        let passed = app.staticTexts[Self.validatorPassed].firstMatch
        if passed.waitForExistence(timeout: 15) {
            _ = passed.waitForNonExistence(timeout: 20)
        }
        // 2 枚先まで進むと、広告の部品は捨てられ、戻ったときに作り直される（3 枚だと、広告が並びから外れる）
        let madeBefore = try XCTUnwrap(Int(element(Self.adViewsID).label))
        app.swipeUp()
        sleep(2)
        let firstAfterAd = element(Self.currentID).label
        XCTAssertNotEqual(firstAfterAd, "ad", "前提: 1 枚先へ進んだ")
        app.swipeUp()
        sleep(2)
        XCTAssertFalse(["ad", firstAfterAd].contains(element(Self.currentID).label), "前提: 2 枚先へ進んだ")
        app.swipeDown()
        try waitForLabel(Self.currentID, firstAfterAd)
        sleep(1)
        app.swipeDown()
        try waitForLabel(Self.currentID, "ad")
        sleep(2)
        let madeAfter = try XCTUnwrap(Int(element(Self.adViewsID).label))
        XCTAssertGreaterThan(madeAfter, madeBefore, "前提: 広告の部品が作り直された")
        attachScreenshot(name: "押す直前")
        // 払っただけで数えられていたら、押せていなくても下の「1 になる」が緑になってしまう
        XCTAssertEqual(element(Self.tapsID).label, "0", "押す前に「押された」が数えられている")
        element(Self.callToActionID).coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        // 広告の先は Safari で開くことがある。待ってから戻す
        if !app.wait(for: .runningBackground, timeout: 8) {
            // アプリの中で開いたときも、まとめを終わらせるために裏へ回す
            XCUIDevice.shared.press(.home)
            XCTAssertTrue(app.wait(for: .runningBackground, timeout: 10))
        }
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 15))
        try waitForLabel(Self.tapsID, "1")
        // 裏へ回ったときに終わったまとめに、「押した」が入っている（要件 15 の 36）
        try waitForLabel(Self.sessionAdTappedID, "true")
        XCTAssertEqual(element(Self.shownID).label, "1", "戻って見直した分も「表示された」に数えた")
    }

    // MARK: - Private Methods（手順）

    private func launch(_ arguments: [String] = []) {
        app = XCUIApplication()
        // -SkyGazeSwipeTrace: 払いの記録係。見るだけで、合否には使わない（待ちきれなかったときに添付する）
        app.launchArguments = ["UI_TESTING", "-SkyGazeAdSample", "-SkyGazeSwipeTrace"] + arguments
        app.launch()
        XCTAssertTrue(element(Self.currentID).waitForExistence(timeout: 20), "見本が出ない")
    }

    private func launchAndGoToAd(_ arguments: [String] = []) throws {
        launch(arguments)
        try waitForLabel(Self.currentID, "ad-sample-01")
        for number in 2 ... 10 {
            app.swipeUp()
            try waitForLabel(Self.currentID, String(format: "ad-sample-%02d", number))
        }
        app.swipeUp()
        try waitForLabel(Self.currentID, "ad")
        XCTAssertTrue(element(Self.headlineID).waitForExistence(timeout: 5), "広告カードの中身が出ない")
    }

    /// 広告の部品でも「次の空へ」でもない所（左の端）を押す
    private func tapMargin() {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.01, dy: 0.5)).tap()
    }

    /// 必ず出す物と「次の空へ」・タブバーが、互いに重ならず、画面の中にある
    private func assertPartsAreApart(_ name: String) throws {
        attachScreenshot(name: name)
        let parts = [Self.badgeID, Self.headlineID, Self.callToActionID, Self.nextButtonID, Self.tabBarID]
        for (index, identifier) in parts.enumerated() {
            let part = element(identifier)
            XCTAssertTrue(part.exists, "\(name): \(identifier) が無い")
            let frame = part.frame
            XCTAssertTrue(app.frame.insetBy(dx: -1, dy: -1).contains(frame), "\(name): \(identifier) が画面の外 \(frame)")
            for other in parts[(index + 1)...] {
                XCTAssertFalse(
                    frame.insetBy(dx: 0.5, dy: 0.5).intersects(element(other).frame), "\(name): \(identifier) と \(other) が重なった"
                )
            }
        }
        let next = element(Self.nextButtonID).frame
        XCTAssertGreaterThanOrEqual(min(next.width, next.height), 43.9, "\(name): 「次の空へ」が小さい")
    }

    // MARK: - Private Methods（読む）

    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    private func waitForLabel(_ identifier: String, _ label: String, timeout: TimeInterval = 15) throws {
        let target = element(identifier)
        let done = expectation(for: NSPredicate(format: "label == %@", label), evaluatedWith: target)
        guard XCTWaiter().wait(for: [done], timeout: timeout) == .completed else {
            attachScreenshot(name: "待ちきれなかった所")
            attachSwipeTrace()
            XCTFail("\(identifier) が \(label) にならない（今: \(target.exists ? target.label : "見つからない")）")
            return
        }
    }

    /// 決めた秒数、値が変わらないことを見る
    private func assertLabelStays(_ identifier: String, _ label: String, for seconds: TimeInterval) {
        let target = element(identifier)
        XCTAssertEqual(target.label, label)
        let changed = expectation(for: NSPredicate(format: "label != %@", label), evaluatedWith: target)
        XCTAssertEqual(XCTWaiter().wait(for: [changed], timeout: seconds), .timedOut, "\(identifier) が \(label) から変わった")
    }

    /// 払いがどこまで届いたかの記録を残す。ときどき「払ってもページが替わらない」赤が出るので、その場の手がかりにする。
    /// touch が無い＝指が届いていない／pan が無い＝スクロールが始まっていない／両方ある＝ページ送りの側
    private func attachSwipeTrace() {
        let log = element("SkyGazeSwipeTrace.log")
        let text = log.exists ? log.label : "記録なし"
        print("SWIPETRACE \(text)")
        let attachment = XCTAttachment(string: text)
        attachment.name = "払いの記録"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func attachScreenshot(name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
