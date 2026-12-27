//
//  SkyGazeGuestNoticeUITests.swift ⭐️
//  SoramoyouUITests
//
//  「空を仰ぐ」のゲストへの案内（「ログインが必要です」）を確かめる UI テスト（sky-gaze 6.5・要件 10.3・10.5）。
//  起動の引数 -SkyGazePhotoSample -SkyGazePhotoSampleOverlay で出る見本を、-SkyGazePhotoSampleViewer guest（ゲスト）で使う。
//  案内の付け方は、本番の SkyGazeView と同じ部品（SkyGazeGuestNoticePresenter）を通る。出すかどうかも本番と同じ決まり（SkyGazeGuestNotice.make）。
//
//  確かめること（5 つのボタンを 1 本ずつ）:
//  押す → 見出し「ログインが必要です」・押したボタンの本文・「OK」だけが出る → 書き込んでいない → OK で消え、後ろのボタンが押せる
//  - いいね: 読み上げの名前（件数）が変わらない・「選択済み」にならない
//  - お気に入り: 読み上げの名前が「お気に入りに追加」のまま
//  - コメント: シートが開かない・コメントを読んだ回数が 0 のまま（-SkyGazePhotoSampleComments を付けて、開く口がある形で見る）
//  - 通報: 理由の選択が出ない・送った数 0
//  - ブロック: 確認が出ない・保存の数 0
//  加えて 1 本: ログイン中の見本でいいね・お気に入りを押しても案内が出ず、表示が切り替わる（門がログイン中を止めていない）
//
//  ⚠️ Emulator は要らない（見本は通信しない）。それでも起動は、同じフォルダの XCUIApplication.swift の版を通す。
//  ⚠️ 案内のダイアログ・メニューの項目には識別子が無い（SwiftUI の alert・Menu）。文字で探す。
//

import XCTest

final class SkyGazeGuestNoticeUITests: XCTestCase {
    var app: XCUIApplication!

    // MARK: - 定数（SkyGazePhotoSampleView.swift・SkyGazeOverlay.swift・SkyGazeCommentSheet.swift と同じ値。文は利用者の決定）

    /// 見本を出す起動の引数
    private static let sampleArgument = "-SkyGazePhotoSample"
    /// 最初に見せるページを変える起動の引数
    private static let startArgument = "-SkyGazePhotoSampleStart"
    /// 重ね表示を重ねる起動の引数
    private static let overlayArgument = "-SkyGazePhotoSampleOverlay"
    /// コメントのシートを開く口を付ける起動の引数
    private static let commentsArgument = "-SkyGazePhotoSampleComments"
    /// 見る人を変える起動の引数
    private static let viewerArgument = "-SkyGazePhotoSampleViewer"
    /// 計測の識別子の頭
    private static let hudPrefix = "SkyGazePhotoSample."
    /// 計測の「メニュー」の識別子
    private static let menuCountsIdentifier = "SkyGazeSampleMenu.counts"
    /// 計測の「コメント読み」の識別子
    private static let commentFetchCountIdentifier = "SkyGazeSampleComments.fetchCount"
    /// コメントのシートの中のスクロールの識別子（開いたかを見る）
    private static let commentSheetIdentifier = "SkyGazeCommentSheet.scroll"

    /// ほぼ真っ白な雲の写真の投稿の ID
    private static let postID = "sample-white-cloud"
    /// 見本のいいねの件数（押していないとき）
    private static let sampleLikeCount = 128

    /// 案内の見出し
    private static let noticeTitle = "ログインが必要です"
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

    // MARK: - 1. いいね

    func testGuestLikeShowsNoticeAndDoesNotLike() throws {
        launchAsGuest()
        let like = element("SkyGazeOverlay.likeButton.\(Self.postID)")
        XCTAssertTrue(like.waitForExistence(timeout: 10), "いいねのボタンが出ない")
        XCTAssertEqual(like.label, "いいね、\(Self.sampleLikeCount) 件", "押す前の件数が見本の値でない")

        like.tap()
        try assertNoticeAndClose(message: "ログインすると、空にいいねできます。", screenshot: "ゲストのいいねの案内")

        // 書き込んでいない: 件数も「選択済み」も変わらない
        XCTAssertEqual(like.label, "いいね、\(Self.sampleLikeCount) 件", "ゲストなのに、いいねの件数が変わった")
        XCTAssertFalse(like.isSelected, "ゲストなのに、いいねが「選択済み」になった")
        try waitForHittable(like, name: "案内を閉じた後のいいね")
    }

    // MARK: - 2. お気に入り

    func testGuestFavoriteShowsNoticeAndDoesNotSave() throws {
        launchAsGuest()
        let favorite = element("SkyGazeOverlay.favoriteButton.\(Self.postID)")
        XCTAssertTrue(favorite.waitForExistence(timeout: 10), "お気に入りのボタンが出ない")
        XCTAssertEqual(favorite.label, "お気に入りに追加", "押す前のお気に入りの名前が違う")

        favorite.tap()
        try assertNoticeAndClose(message: "ログインすると、空をお気に入りに保存できます。", screenshot: "ゲストのお気に入りの案内")

        // 書き込んでいない: 「お気に入りに追加」のまま
        XCTAssertEqual(favorite.label, "お気に入りに追加", "ゲストなのに、お気に入りに入った")
        try waitForHittable(favorite, name: "案内を閉じた後のお気に入り")
    }

    // MARK: - 3. コメント

    func testGuestCommentShowsNoticeAndDoesNotOpenTheSheet() throws {
        // シートを開く口がある形（-SkyGazePhotoSampleComments）で、それでも開かないことを見る
        launchAsGuest(extra: [Self.commentsArgument])
        let comment = element("SkyGazeOverlay.commentButton.\(Self.postID)")
        XCTAssertTrue(comment.waitForExistence(timeout: 10), "コメントのボタンが出ない")
        XCTAssertEqual(element(Self.commentFetchCountIdentifier).label, "0", "押す前にコメントを読んでいる")

        comment.tap()
        try assertNoticeAndClose(message: "ログインすると、コメントを読んだり書いたりできます。", screenshot: "ゲストのコメントの案内")

        // 書き込んでいない・読んでいない: シートは開かず、コメントを読んだ回数も 0 のまま
        XCTAssertFalse(element(Self.commentSheetIdentifier).waitForExistence(timeout: 2), "ゲストなのに、コメントのシートが開いた")
        XCTAssertEqual(element(Self.commentFetchCountIdentifier).label, "0", "ゲストなのに、コメントを読んだ")
        try waitForHittable(comment, name: "案内を閉じた後のコメント")
    }

    // MARK: - 4. 通報

    func testGuestReportShowsNoticeAndDoesNotReport() throws {
        launchAsGuest()
        try chooseMenuItem("この投稿を通報")
        // 理由の選択は出ない（案内の後ろにも出ていない）
        let notice = app.alerts[Self.noticeTitle]
        XCTAssertTrue(notice.waitForExistence(timeout: 5), "「\(Self.noticeTitle)」が出ない")
        XCTAssertFalse(app.buttons[Self.reportReason].exists, "ゲストなのに通報の理由が出た")
        try assertNoticeAndClose(message: "ログインすると、投稿の通報とユーザーのブロックができます。", screenshot: "ゲストの通報の案内")

        // 閉じた後も理由の選択は出ない・送った数 0
        XCTAssertFalse(app.buttons[Self.reportReason].waitForExistence(timeout: 2), "案内を閉じた後に通報の理由が出た")
        try waitForMenuCounts("report=0;block=0;notices=;refresh=")
        try waitForHittable(element(menuID()), name: "案内を閉じた後の「…」")
    }

    // MARK: - 5. ブロック

    func testGuestBlockShowsNoticeAndDoesNotBlock() throws {
        launchAsGuest()
        try chooseMenuItem("このユーザーをブロック")
        let notice = app.alerts[Self.noticeTitle]
        XCTAssertTrue(notice.waitForExistence(timeout: 5), "「\(Self.noticeTitle)」が出ない")
        XCTAssertFalse(app.alerts["ユーザーをブロック"].exists, "ゲストなのにブロックの確認が出た")
        try assertNoticeAndClose(message: "ログインすると、投稿の通報とユーザーのブロックができます。", screenshot: "ゲストのブロックの案内")

        // 閉じた後も確認は出ない・保存の数 0・知らせ 0
        XCTAssertFalse(app.alerts["ユーザーをブロック"].waitForExistence(timeout: 2), "案内を閉じた後にブロックの確認が出た")
        try waitForMenuCounts("report=0;block=0;notices=;refresh=")
        try waitForHittable(element(menuID()), name: "案内を閉じた後の「…」")
    }

    // MARK: - 6. ログイン中は案内が出ない

    func testSignedInLikeAndFavoriteShowNoNotice() throws {
        // 見る人の引数なし＝今までの「他の人」（ログイン中）
        launch(extra: [])
        let like = element("SkyGazeOverlay.likeButton.\(Self.postID)")
        XCTAssertTrue(like.waitForExistence(timeout: 10), "いいねのボタンが出ない")
        like.tap()
        XCTAssertFalse(app.alerts[Self.noticeTitle].waitForExistence(timeout: 2), "ログイン中なのに、いいねで案内が出た")
        try waitForLabel(like, "いいね、\(Self.sampleLikeCount + 1) 件")

        let favorite = element("SkyGazeOverlay.favoriteButton.\(Self.postID)")
        XCTAssertTrue(favorite.waitForExistence(timeout: 10), "お気に入りのボタンが出ない")
        favorite.tap()
        XCTAssertFalse(app.alerts[Self.noticeTitle].waitForExistence(timeout: 2), "ログイン中なのに、お気に入りで案内が出た")
        try waitForLabel(favorite, "お気に入りから外す")
    }

    // MARK: - 案内

    /// 案内（見出し・本文・「OK」だけ）が出ていることを確かめ、「OK」で閉じて消えるまで待つ
    private func assertNoticeAndClose(message: String, screenshot: String) throws {
        let notice = app.alerts[Self.noticeTitle]
        XCTAssertTrue(notice.waitForExistence(timeout: 5), "「\(Self.noticeTitle)」が出ない")
        XCTAssertTrue(notice.staticTexts[message].exists, "案内の本文が「\(message)」でない")
        XCTAssertEqual(notice.buttons.count, 1, "案内のボタンが「OK」だけでない")
        let ok = notice.buttons["OK"]
        XCTAssertTrue(ok.exists, "案内に「OK」が無い")
        attachScreenshot(name: screenshot)
        ok.tap()
        try waitForGone(notice, name: "案内")
    }

    // MARK: - 起動と読み取り

    /// ゲストで見本を重ね表示つきで起動する
    private func launchAsGuest(extra: [String] = []) {
        launch(extra: [Self.viewerArgument, "guest"] + extra)
    }

    /// 見本を重ね表示つきで起動し、写真が出るまで待つ
    private func launch(extra: [String]) {
        app = XCUIApplication()
        app.launchArguments = ["UI_TESTING", Self.sampleArgument, Self.startArgument, "white-cloud", Self.overlayArgument] + extra
        app.launch()
        XCTAssertTrue(element("\(Self.hudPrefix)current").waitForExistence(timeout: 30), "見本の画面が出ない（\(Self.sampleArgument) が効いていない）")
        XCTAssertTrue(element("SkyGazeSlide.photo.\(Self.postID)").waitForExistence(timeout: 20), "\(Self.postID) の写真が出ない")
    }

    /// 「…」の識別子（SkyGazePostMenuButton と同じ形）
    private func menuID() -> String {
        "SkyGazeOverlay.menuButton.\(Self.postID)"
    }

    /// 「…」を押して、項目を 1 つ選ぶ
    private func chooseMenuItem(_ title: String) throws {
        let menu = element(menuID())
        XCTAssertTrue(menu.waitForExistence(timeout: 10), "「…」が出ない")
        menu.tap()
        let item = app.buttons[title]
        XCTAssertTrue(item.waitForExistence(timeout: 5), "メニューに「\(title)」が無い")
        item.tap()
    }

    /// 識別子で要素を 1 つ探す（種類を問わない）
    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    /// 計測の「メニュー」が、渡した文になるまで待つ
    private func waitForMenuCounts(_ label: String) throws {
        try waitForLabel(element(Self.menuCountsIdentifier), label)
    }

    /// 要素のラベルが、渡した文になるまで待つ
    private func waitForLabel(_ element: XCUIElement, _ label: String, timeout: TimeInterval = 10) throws {
        let predicate = NSPredicate(format: "label == %@", label)
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
        let result = XCTWaiter().wait(for: [expectation], timeout: timeout)
        XCTAssertEqual(result, .completed, "ラベルが「\(label)」にならない（今: \(element.label)）")
    }

    /// 要素が押せる（isHittable）になるまで待つ（案内が閉じきり、後ろのボタンに指が届くか）
    private func waitForHittable(_ element: XCUIElement, name: String, timeout: TimeInterval = 10) throws {
        let predicate = NSPredicate(format: "hittable == true")
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
        let result = XCTWaiter().wait(for: [expectation], timeout: timeout)
        XCTAssertEqual(result, .completed, "\(name)が押せない（今: exists=\(element.exists)・isHittable=\(element.isHittable)）")
    }

    /// 要素が無くなるまで待つ
    private func waitForGone(_ element: XCUIElement, name: String, timeout: TimeInterval = 10) throws {
        let predicate = NSPredicate(format: "exists == false")
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
        let result = XCTWaiter().wait(for: [expectation], timeout: timeout)
        XCTAssertEqual(result, .completed, "\(name)が消えない")
    }

    /// 今の画面の画像を添付に残す
    private func attachScreenshot(name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
