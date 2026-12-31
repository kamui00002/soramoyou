//
//  SkyGazePostMenuUITests.swift ⭐️
//  SoramoyouUITests
//
//  「空を仰ぐ」の「…」のメニュー（詳しく見る・通報・ブロック）を確かめる UI テスト（sky-gaze 6.4・要件 6.9・10.3・11.1・11.2）。
//  起動の引数 -SkyGazePhotoSample -SkyGazePhotoSampleOverlay で出る見本を使う（「…」は重ね表示の右上に、引数なしでいつも出る）。
//  通報・ブロックを送るのは本物の PostDetailViewModel に、通信しない偽の Firestore と偽の認証を差した物。
//  ダイアログと詳細画面の付け方は、本番の SkyGazeView と同じ部品（SkyGazePostMenuPresenter）を通る。
//  見る人は -SkyGazePhotoSampleViewer guest|own、偽の保存の失敗は -SkyGazePhotoSampleMenuFail report|block で変える。
//
//  見本の計測の「メニュー」（SkyGazeSampleMenu.counts）:
//  "report=通報の数;block=ブロックの数;notices=受けた .userBlocked の uid;refresh=読み直しの口が呼ばれた投稿の ID"
//
//  確かめること:
//  1. 他の人の投稿で、メニューが開いて 3 つ出る
//  2. 自分の投稿では「詳しく見る」だけ
//  3. 通報 → 理由 → 「通報しました」（送った数 1）
//  4. 通報の失敗 → 「エラー」（送った数 1・「通報しました」は出ない）
//  5. ブロック → 確認 → 何も出ない・保存 1 回・.userBlocked の知らせが 1 回（中の uid が撮った人）
//     （見本には VM が無いので、投稿が抜けるところは見ない。抜けるのは VM の単体が見張る・つなぎ目は見張り無し）
//  6. ブロックの失敗 → 「エラー」・知らせは 0・投稿は残る
//  7. 空だけ表示の間は「…」が押せない（isHittable が false）。戻すと押せる
//  8. 詳しく見る → 詳細画面（見本の板）が出て、「閉じる」で閉じたら読み直しの口が 1 回（開いた投稿の ID で）
//  9. ゲストは、通報・ブロックを押しても理由の選択・確認が出ず、送った数が 0。代わりに「ログインが必要です」の案内（6.5）が出て、「OK」で消える
//  10. 「…」が 44pt 四方以上・安全領域の中・ドットとも重ね表示のほかのボタンとも重ならない（複数枚の投稿で見る）
//
//  ⚠️ Emulator は要らない（見本は通信しない）。それでも起動は、同じフォルダの XCUIApplication.swift の版を通す。
//  ⚠️ メニューの項目・ダイアログのボタンには識別子が無い（SwiftUI の Menu・confirmationDialog・alert）。文字で探す。
//

import XCTest

final class SkyGazePostMenuUITests: XCTestCase {
    var app: XCUIApplication!

    // MARK: - 定数（SkyGazePhotoSampleView.swift・SkyGazePostMenu.swift・SkyGazeOverlay.swift と同じ値）

    /// 見本を出す起動の引数
    private static let sampleArgument = "-SkyGazePhotoSample"
    /// 最初に見せるページを変える起動の引数
    private static let startArgument = "-SkyGazePhotoSampleStart"
    /// 重ね表示を重ねる起動の引数
    private static let overlayArgument = "-SkyGazePhotoSampleOverlay"
    /// 見る人を変える起動の引数
    private static let viewerArgument = "-SkyGazePhotoSampleViewer"
    /// 偽の保存を失敗させる起動の引数
    private static let menuFailArgument = "-SkyGazePhotoSampleMenuFail"
    /// 計測の識別子の頭
    private static let hudPrefix = "SkyGazePhotoSample."
    /// 計測の「メニュー」の識別子
    private static let menuCountsIdentifier = "SkyGazeSampleMenu.counts"
    /// 詳細画面の代わりの板の識別子
    private static let detailBoardIdentifier = "SkyGazeSampleDetail.board"
    /// 見本の投稿を撮った人の uid
    private static let sampleAuthorID = "sample"

    /// ほぼ真っ白な雲の写真の投稿の ID
    private static let whiteCloudPostID = "sample-white-cloud"
    /// 3 枚の投稿の ID（ドットが出る）
    private static let threePhotoPostID = "sample-multi-3"

    /// 押せる範囲の最小（pt）
    private static let minTapSize: CGFloat = 44
    /// 枠の位置の許す誤差（pt）
    private static let edgeTolerance: CGFloat = 1.0
    /// 重なりとみなさない、交わりの面積（pt²）
    private static let overlapAreaTolerance: CGFloat = 1.0

    /// 通報の理由（ReportReason の表示名の 1 つ）
    private static let reportReason = "スパム・迷惑行為"

    // MARK: - Setup

    override func setUpWithError() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    override func tearDownWithError() throws {
        app = nil
    }

    // MARK: - 1. 他の人の投稿は 3 つ

    func testMenuShowsThreeItemsForAnotherPersonsPost() throws {
        launch(start: "white-cloud")
        try waitForPhoto(Self.whiteCloudPostID)

        try openMenu(Self.whiteCloudPostID)
        XCTAssertTrue(app.buttons["詳しく見る"].waitForExistence(timeout: 5), "「詳しく見る」が無い")
        XCTAssertTrue(app.buttons["この投稿を通報"].exists, "「この投稿を通報」が無い")
        XCTAssertTrue(app.buttons["このユーザーをブロック"].exists, "「このユーザーをブロック」が無い")
        attachScreenshot(name: "他の人の投稿のメニュー")
    }

    // MARK: - 2. 自分の投稿は詳しく見るだけ

    func testOwnPostShowsOnlyShowDetail() throws {
        launch(start: "white-cloud", extra: [Self.viewerArgument, "own"])
        try waitForPhoto(Self.whiteCloudPostID)

        try openMenu(Self.whiteCloudPostID)
        XCTAssertTrue(app.buttons["詳しく見る"].waitForExistence(timeout: 5), "「詳しく見る」が無い")
        XCTAssertFalse(app.buttons["この投稿を通報"].exists, "自分の投稿に「この投稿を通報」が出た")
        XCTAssertFalse(app.buttons["このユーザーをブロック"].exists, "自分の投稿に「このユーザーをブロック」が出た")
        attachScreenshot(name: "自分の投稿のメニュー")
    }

    // MARK: - 3. 通報 → 理由 → 通報しました

    func testReportSendsAndShowsThanks() throws {
        launch(start: "white-cloud")
        try waitForPhoto(Self.whiteCloudPostID)

        try chooseMenuItem("この投稿を通報", postID: Self.whiteCloudPostID)
        let reason = app.buttons[Self.reportReason]
        XCTAssertTrue(reason.waitForExistence(timeout: 5), "通報の理由が出ない")
        reason.tap()

        let sent = app.alerts["通報しました"]
        XCTAssertTrue(sent.waitForExistence(timeout: 10), "「通報しました」が出ない")
        XCTAssertTrue(sent.staticTexts["ご報告ありがとうございます。内容を確認いたします。"].exists, "「通報しました」の本文が違う")
        sent.buttons["OK"].tap()
        try waitForMenuCounts(report: 1, block: 0, notices: "", refresh: "")
    }

    // MARK: - 4. 通報の失敗 → エラー

    func testReportFailureShowsError() throws {
        launch(start: "white-cloud", extra: [Self.menuFailArgument, "report"])
        try waitForPhoto(Self.whiteCloudPostID)

        try chooseMenuItem("この投稿を通報", postID: Self.whiteCloudPostID)
        let reason = app.buttons[Self.reportReason]
        XCTAssertTrue(reason.waitForExistence(timeout: 5), "通報の理由が出ない")
        reason.tap()

        let error = app.alerts["エラー"]
        XCTAssertTrue(error.waitForExistence(timeout: 10), "「エラー」が出ない")
        XCTAssertFalse(app.alerts["通報しました"].exists, "失敗したのに「通報しました」が出た")
        attachScreenshot(name: "通報の失敗")
        error.buttons["OK"].tap()
        try waitForMenuCounts(report: 1, block: 0, notices: "", refresh: "")
    }

    // MARK: - 5. ブロック → 確認 → 何も出ない・知らせが 1 回

    func testBlockSavesAndShowsNothing() throws {
        launch(start: "white-cloud")
        try waitForPhoto(Self.whiteCloudPostID)

        try chooseMenuItem("このユーザーをブロック", postID: Self.whiteCloudPostID)
        let confirmation = app.alerts["ユーザーをブロック"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 5), "ブロックの確認が出ない")
        XCTAssertTrue(
            confirmation.staticTexts["この人の投稿が、ホーム・ギャラリー・そらともに表示されなくなります。お互いのフォローも外れます。ブロックしたことは相手に知らされません"].exists,
            "ブロックの確認の本文が違う"
        )
        confirmation.buttons["ブロック"].tap()

        // 保存 1 回・知らせ 1 回（中の uid は撮った人）
        try waitForMenuCounts(report: 0, block: 1, notices: Self.sampleAuthorID, refresh: "")
        // 何も出ない（少し待っても、知らせのダイアログが出ない）
        assertNoAlert(for: 2, after: "ブロックの成功")
    }

    // MARK: - 6. ブロックの失敗 → エラー・投稿は残る

    func testBlockFailureShowsErrorAndKeepsThePost() throws {
        launch(start: "white-cloud", extra: [Self.menuFailArgument, "block"])
        try waitForPhoto(Self.whiteCloudPostID)

        try chooseMenuItem("このユーザーをブロック", postID: Self.whiteCloudPostID)
        let confirmation = app.alerts["ユーザーをブロック"]
        XCTAssertTrue(confirmation.waitForExistence(timeout: 5), "ブロックの確認が出ない")
        confirmation.buttons["ブロック"].tap()

        let error = app.alerts["エラー"]
        XCTAssertTrue(error.waitForExistence(timeout: 10), "「エラー」が出ない")
        attachScreenshot(name: "ブロックの失敗")
        error.buttons["OK"].tap()
        // 保存は 1 回呼ばれたが、知らせは出ない。投稿（今のページ）は残る
        try waitForMenuCounts(report: 0, block: 1, notices: "", refresh: "")
        try waitForLabel(hud("current"), Self.whiteCloudPostID)
        XCTAssertTrue(element("SkyGazeSlide.photo.\(Self.whiteCloudPostID)").exists, "ブロックに失敗したのに投稿の写真が無い")
    }

    // MARK: - 7. 空だけ表示の間は押せない

    func testMenuButtonCannotBeTappedWhileChromeIsHidden() throws {
        launch(start: "white-cloud")
        try waitForPhoto(Self.whiteCloudPostID)
        let menu = element(menuID(Self.whiteCloudPostID))
        XCTAssertTrue(menu.waitForExistence(timeout: 10), "「…」が出ない")
        try waitForHittable(menu, true, name: "「…」")

        // 写真の真ん中を押して空だけ表示にする
        tapScreen(at: CGPoint(x: app.frame.midX, y: app.frame.midY))
        try waitForLabel(hud("chromeHidden"), "hidden")
        try waitForHittable(menu, false, name: "空だけ表示の間の「…」")

        // 戻すと押せる
        tapScreen(at: CGPoint(x: app.frame.midX, y: app.frame.midY))
        try waitForLabel(hud("chromeHidden"), "shown")
        try waitForHittable(menu, true, name: "戻した後の「…」")
    }

    // MARK: - 8. 詳しく見る → 閉じたら読み直しが 1 回

    func testShowDetailOpensAndRefreshesOnceAfterClosing() throws {
        launch(start: "white-cloud")
        try waitForPhoto(Self.whiteCloudPostID)

        try chooseMenuItem("詳しく見る", postID: Self.whiteCloudPostID)
        let board = element(Self.detailBoardIdentifier)
        XCTAssertTrue(board.waitForExistence(timeout: 10), "詳細画面（見本の板）が出ない")
        attachScreenshot(name: "詳細画面（見本の板）")

        // 「閉じる」で閉じる（全画面は下へ引いても閉じないので、閉じ方はこの 1 つ）
        let close = app.buttons["閉じる"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 5), "「閉じる」が無い")
        close.tap()
        try waitForGone(board, name: "詳細画面（見本の板）")

        // 読み直しの口が 1 回（開いた投稿の ID で）
        try waitForMenuCounts(report: 0, block: 0, notices: "", refresh: Self.whiteCloudPostID)
        // 少し待っても増えない
        Thread.sleep(forTimeInterval: 2)
        XCTAssertEqual(menuCounts(), "report=0;block=0;notices=;refresh=\(Self.whiteCloudPostID)", "読み直しが 1 回より多い")
    }

    // MARK: - 9. ゲストは通報・ブロックへ進まない

    func testGuestReportAndBlockDoNothing() throws {
        launch(start: "white-cloud", extra: [Self.viewerArgument, "guest"])
        try waitForPhoto(Self.whiteCloudPostID)

        // ゲストにも 3 つ出る
        try openMenu(Self.whiteCloudPostID)
        XCTAssertTrue(app.buttons["この投稿を通報"].waitForExistence(timeout: 5), "ゲストに「この投稿を通報」が無い")
        app.buttons["この投稿を通報"].tap()
        // 理由の選択は出ず、「ログインが必要です」の案内（6.5）が出る → 「OK」で消える
        XCTAssertFalse(app.buttons[Self.reportReason].waitForExistence(timeout: 2), "ゲストなのに通報の理由が出た")
        try assertGuestNoticeAndClose(after: "ゲストの通報")

        try openMenu(Self.whiteCloudPostID)
        XCTAssertTrue(app.buttons["このユーザーをブロック"].waitForExistence(timeout: 5), "ゲストに「このユーザーをブロック」が無い")
        app.buttons["このユーザーをブロック"].tap()
        XCTAssertFalse(app.alerts["ユーザーをブロック"].waitForExistence(timeout: 2), "ゲストなのにブロックの確認が出た")
        try assertGuestNoticeAndClose(after: "ゲストのブロック")

        // 何も送っていない
        try waitForMenuCounts(report: 0, block: 0, notices: "", refresh: "")
    }

    // MARK: - 10. 置き場所と大きさ

    func testMenuButtonSizeAndPlacement() throws {
        launch(start: "multi-3")
        let postID = Self.threePhotoPostID
        let menu = element(menuID(postID))
        XCTAssertTrue(menu.waitForExistence(timeout: 20), "「…」が出ない")
        try waitForOnScreen(menu, name: "「…」")
        let safeArea = try readSafeArea()
        let frame = menu.frame

        // 44pt 四方以上
        XCTAssertGreaterThanOrEqual(frame.width, Self.minTapSize - Self.edgeTolerance, "「…」の幅が 44pt 未満（\(frame)）")
        XCTAssertGreaterThanOrEqual(frame.height, Self.minTapSize - Self.edgeTolerance, "「…」の高さが 44pt 未満（\(frame)）")
        // 安全領域の中
        XCTAssertGreaterThanOrEqual(frame.minX, safeArea.minX - Self.edgeTolerance, "「…」の左が安全領域の外（\(frame)・\(safeArea)）")
        XCTAssertLessThanOrEqual(frame.maxX, safeArea.maxX + Self.edgeTolerance, "「…」の右が安全領域の外（\(frame)・\(safeArea)）")
        XCTAssertGreaterThanOrEqual(frame.minY, safeArea.minY - Self.edgeTolerance, "「…」の上が安全領域の外（\(frame)・\(safeArea)）")
        XCTAssertLessThanOrEqual(frame.maxY, safeArea.maxY + Self.edgeTolerance, "「…」の下が安全領域の外（\(frame)・\(safeArea)）")
        // ドットとも、重ね表示のほかのボタンとも重ならない
        let others: [(String, XCUIElement)] = [
            ("ドット", element("SkyGazeSlide.photoDots.\(postID)")),
            ("いいね", element("SkyGazeOverlay.likeButton.\(postID)")),
            ("コメント", element("SkyGazeOverlay.commentButton.\(postID)")),
            ("お気に入り", element("SkyGazeOverlay.favoriteButton.\(postID)")),
            ("撮った人", element("SkyGazeOverlay.author.\(postID)")),
        ]
        for (name, other) in others {
            XCTAssertTrue(other.waitForExistence(timeout: 10), "\(name)が無い（重なりを比べられない）")
            let overlap = frame.intersection(other.frame)
            let area = overlap.isNull ? 0 : overlap.width * overlap.height
            XCTAssertLessThanOrEqual(area, Self.overlapAreaTolerance, "「…」と\(name)が重なる（\(frame)・\(other.frame)）")
        }
        attachScreenshot(name: "「…」の置き場所（3 枚の投稿）")
    }

    // MARK: - 識別子

    private func menuID(_ postID: String) -> String {
        "SkyGazeOverlay.menuButton.\(postID)"
    }

    // MARK: - 起動と読み取り

    /// 見本を重ね表示つきで起動し、計測が出るまで待つ
    private func launch(start: String, extra: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["UI_TESTING", Self.sampleArgument, Self.startArgument, start, Self.overlayArgument] + extra
        app.launch()
        XCTAssertTrue(hud("current").waitForExistence(timeout: 30), "見本の画面が出ない（\(Self.sampleArgument) が効いていない）")
    }

    /// 識別子で要素を 1 つ探す（種類を問わない）
    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    /// 見本の計測の値の要素
    private func hud(_ key: String) -> XCUIElement {
        element("\(Self.hudPrefix)\(key)")
    }

    /// 計測の「メニュー」の文字
    private func menuCounts() -> String {
        element(Self.menuCountsIdentifier).label
    }

    /// 写真（1 枚の投稿の識別子）が出るまで待つ
    private func waitForPhoto(_ postID: String) throws {
        XCTAssertTrue(element("SkyGazeSlide.photo.\(postID)").waitForExistence(timeout: 20), "\(postID) の写真が出ない")
    }

    /// 「…」を押してメニューを開く
    private func openMenu(_ postID: String) throws {
        let menu = element(menuID(postID))
        XCTAssertTrue(menu.waitForExistence(timeout: 10), "「…」が出ない")
        menu.tap()
    }

    /// 「…」を押して、項目を 1 つ選ぶ
    private func chooseMenuItem(_ title: String, postID: String) throws {
        try openMenu(postID)
        let item = app.buttons[title]
        XCTAssertTrue(item.waitForExistence(timeout: 5), "メニューに「\(title)」が無い")
        item.tap()
    }

    /// 計測の「メニュー」が、渡した数になるまで待つ
    private func waitForMenuCounts(report: Int, block: Int, notices: String, refresh: String, timeout: TimeInterval = 10) throws {
        try waitForLabel(
            element(Self.menuCountsIdentifier),
            "report=\(report);block=\(block);notices=\(notices);refresh=\(refresh)",
            timeout: timeout
        )
    }

    /// しばらく待っても、知らせ（alert）が 1 つも出ないことを確かめる
    private func assertNoAlert(for seconds: TimeInterval, after action: String) {
        let anyAlert = app.alerts.firstMatch
        XCTAssertFalse(anyAlert.waitForExistence(timeout: seconds), "\(action)の後に知らせが出た（\(anyAlert.label)）")
    }

    /// 「ログインが必要です」の案内と通報・ブロックの本文が出ていることを確かめ、「OK」で閉じて消えるまで待つ（6.5）
    private func assertGuestNoticeAndClose(after action: String) throws {
        let notice = app.alerts["ログインが必要です"]
        XCTAssertTrue(notice.waitForExistence(timeout: 5), "\(action)の後に「ログインが必要です」が出ない")
        XCTAssertTrue(notice.staticTexts["ログインすると、投稿の通報とユーザーのブロックができます。"].exists, "\(action)の案内の本文が違う")
        notice.buttons["OK"].tap()
        try waitForGone(notice, name: "\(action)の案内")
    }

    /// 要素のラベルが、渡した文になるまで待つ
    private func waitForLabel(_ element: XCUIElement, _ label: String, timeout: TimeInterval = 10) throws {
        let predicate = NSPredicate(format: "label == %@", label)
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
        let result = XCTWaiter().wait(for: [expectation], timeout: timeout)
        XCTAssertEqual(result, .completed, "ラベルが「\(label)」にならない（今: \(element.label)）")
    }

    /// 要素が押せる・押せない（isHittable）になるまで待つ
    private func waitForHittable(_ element: XCUIElement, _ expected: Bool, name: String, timeout: TimeInterval = 10) throws {
        let predicate = NSPredicate(format: "hittable == %@", NSNumber(value: expected))
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
        let result = XCTWaiter().wait(for: [expectation], timeout: timeout)
        XCTAssertEqual(
            result,
            .completed,
            "\(name)の isHittable が \(expected) にならない（今: exists=\(element.exists)・isHittable=\(element.isHittable)）"
        )
    }

    /// 要素が無くなるまで待つ
    private func waitForGone(_ element: XCUIElement, name: String, timeout: TimeInterval = 10) throws {
        let predicate = NSPredicate(format: "exists == false")
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
        let result = XCTWaiter().wait(for: [expectation], timeout: timeout)
        XCTAssertEqual(result, .completed, "\(name)が消えない")
    }

    /// 要素の枠の真ん中が、画面の中に入るまで待つ（縦のページ送りの隣のページは、画面の外に要素が残るため）
    private func waitForOnScreen(_ element: XCUIElement, name: String, timeout: TimeInterval = 10) throws {
        let screen = app.frame
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if screen.contains(CGPoint(x: element.frame.midX, y: element.frame.midY)) {
                return
            }
            Thread.sleep(forTimeInterval: 0.2)
        }
        XCTFail("\(name)が画面に出ない（枠 \(element.frame)・画面 \(screen)）")
    }

    /// 見本の計測から、安全領域の枠を読む（"x,y,幅,高さ"）
    private func readSafeArea() throws -> CGRect {
        let label = hud("safeArea").label
        let parsed = label.split(separator: ",").compactMap { Double($0) }
        // 4 つの数で読めなければ、試験を落とす（読めないまま比べると、何も確かめずに通ってしまうため）
        let numbers = try XCTUnwrap(parsed.count == 4 ? parsed : nil, "安全領域の計測が読めない: \(label)")
        return CGRect(x: numbers[0], y: numbers[1], width: numbers[2], height: numbers[3])
    }

    /// 画面の座標の点を 1 回押す
    private func tapScreen(at point: CGPoint) {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
            .withOffset(CGVector(dx: point.x, dy: point.y))
            .tap()
    }

    /// 今の画面の画像を添付に残す
    private func attachScreenshot(name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
