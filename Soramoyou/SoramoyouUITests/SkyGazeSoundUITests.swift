//
//  SkyGazeSoundUITests.swift ⭐️
//  SoramoyouUITests
//
//  「空を仰ぐ」の曲名と音のボタンを確かめる UI テスト（sky-gaze 7.3・要件 7.5・8.4・9）。音は出さず、通信もしない。
//
//  使う見本は 2 つ（どちらも SkyGazeSoundSampleView.swift の偽物を使う）:
//  - 曲の見本（-SkyGazeSoundSample）: 本物の SkyGazeView の配線を通る。並びは
//    曲 1 → 曲 2 → 曲なし → 取り下げ済み → 長い曲名の曲 3 → 1 巡した。写真は無い（どのページも「写真を読み込めませんでした」）
//  - 写真の見本の重ね表示（-SkyGazePhotoSampleSound silent）: コメントのシートと詳細の板を開ける。白い雲（曲 1）→ 夜（曲 2）
//
//  確かめること:
//  1. 曲つきは曲名と「音を出す」が出て、押すと「音を止める」になる
//  2. 曲なし・取り下げ済みは、曲名もボタンも出ない
//  3. 音オンで次の曲つきへ払うと、自動で「音を止める」になる
//  4. 止めて音オフにすると、次の曲つきでも「音を出す」のまま
//  5. 空だけ表示で消える（押せなくなる）。曲は鳴り続ける（要件 7.5）
//  6. ボタンが 44pt 四方以上で、長い曲名でも押し出されず、右の列と重ならない
//  7. 曲名の上から縦に払える
//  8. 画面を外すと止まり、戻しただけでは鳴らず、次へ払うと鳴る（要件 9.8・9.9）
//  9. コメントのシートを開いて閉じても、鳴り続けている（要件 8.4）
//  10. 詳細を全面で開くと止まり、閉じただけでは鳴らず、次へ払うと鳴る（要件 9.8・9.9）
//  11. 詳細を開いたまま後ろのページが移っても鳴らず、閉じても鳴らず、次に払うと鳴る（要件 9.8・9.9）
//  12. 詳細が閉じる動きの途中で後ろのページが移っても鳴らず、次に払うと鳴る（要件 9.9）
//
//  前後のページも木に載るので、識別子は投稿ごとに分かれている。
//  「変わらない」は、変わるのを待って時間切れになることで見る（鳴り出すまでの待ちは 0.3 秒なので、2 秒待つ）。
//
//  ⚠️ Emulator は要らない。それでも起動は、同じフォルダの XCUIApplication.swift の版を通す。
//

import XCTest

final class SkyGazeSoundUITests: XCTestCase {
    var app: XCUIApplication!

    // MARK: - 定数（SkyGazeSoundSampleView.swift・SkyGazePhotoSampleView.swift・SkyGazeSoundButton.swift と同じ値）

    /// 曲の見本の投稿の ID
    private static let firstPostID = "sound-first"
    private static let secondPostID = "sound-second"
    private static let nonePostID = "sound-none"
    private static let withdrawnPostID = "sound-withdrawn"
    private static let longTitlePostID = "sound-long-title"
    /// 写真の見本の投稿の ID（曲 1・曲 2 が付く）
    private static let whiteCloudPostID = "sample-white-cloud"
    private static let nightPostID = "sample-night"

    /// 曲の ID
    private static let firstTrackID = "sample-track-1"
    private static let secondTrackID = "sample-track-2"
    private static let withdrawnTrackID = "sample-track-withdrawn"

    /// 計測の識別子
    private static let soundCurrentID = "SkyGazeSoundSample.current"
    private static let photoCurrentID = "SkyGazePhotoSample.current"
    private static let chromeHiddenID = "SkyGazeSoundSample.chromeHidden"
    private static let screenToggleID = "SkyGazeSoundSample.screenToggleButton"
    private static let soundOnID = "SkyGazeSampleSound.isOn"
    private static let playerID = "SkyGazeSampleSound.player"
    private static let lookedUpID = "SkyGazeSampleSound.lookedUp"
    private static let audioRequestedID = "SkyGazeSampleSound.audioRequested"

    /// 音のボタンの読み上げの名前
    private static let playLabel = "音を出す"
    private static let stopLabel = "音を止める"
    /// 押せる範囲の最小（pt）
    private static let minTapSize: CGFloat = 44
    /// 枠の位置の許す誤差（pt）
    private static let edgeTolerance: CGFloat = 1.0

    // MARK: - Setup

    override func setUpWithError() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    override func tearDownWithError() throws {
        app = nil
    }

    // MARK: - 1. 曲名と音のボタンが出て、押すと切り替わる

    func testPostWithMusicShowsTheTitleAndTheButtonToggles() throws {
        launchSoundSample()
        let title = titleElement(Self.firstPostID)
        XCTAssertTrue(title.waitForExistence(timeout: 10), "曲名が出ない")
        XCTAssertEqual(title.label, "曲 見本のあさやけ")
        let button = buttonElement(Self.firstPostID)
        try waitForLabel(button, Self.playLabel)
        // 開いただけでは鳴らず、音声も読まない（要件 9.1・12.2）
        XCTAssertEqual(element(Self.soundOnID).label, "off")
        XCTAssertEqual(element(Self.audioRequestedID).label, "none", "音オフなのに音声を読んだ")

        button.tap()
        try waitForLabel(button, Self.stopLabel)
        try waitForLabel(element(Self.playerID), "playing:\(Self.firstTrackID)")
        attachScreenshot(name: "曲名と音のボタン（鳴っている）")

        button.tap()
        try waitForLabel(button, Self.playLabel)
        try waitForLabel(element(Self.playerID), "idle")
        XCTAssertEqual(element(Self.soundOnID).label, "off")
        attachScreenshot(name: "曲名と音のボタン（止まっている）")
    }

    // MARK: - 2. 曲なし・取り下げ済みは出ない

    func testPostsWithoutMusicShowNothing() throws {
        launchSoundSample()
        XCTAssertTrue(buttonElement(Self.firstPostID).waitForExistence(timeout: 10), "前提: 曲つきの投稿にはボタンが出る")

        app.swipeUp()
        try waitForLabel(element(Self.soundCurrentID), Self.secondPostID)
        app.swipeUp()
        try waitForLabel(element(Self.soundCurrentID), Self.nonePostID)
        assertNoSound(Self.nonePostID, name: "曲なしの投稿")

        app.swipeUp()
        try waitForLabel(element(Self.soundCurrentID), Self.withdrawnPostID)
        // 引き終える前に見ると、まだ出ていないだけでも緑になるので、引いたことを先に待つ
        try waitForLabelContaining(element(Self.lookedUpID), Self.withdrawnTrackID)
        assertNoSound(Self.withdrawnPostID, name: "取り下げ済みの曲の投稿")

        // 陽性対照: 同じ見方で、次の曲つきの投稿には出る
        app.swipeUp()
        try waitForLabel(element(Self.soundCurrentID), Self.longTitlePostID)
        XCTAssertTrue(titleElement(Self.longTitlePostID).waitForExistence(timeout: 10), "次の曲つきの投稿に曲名が出ない")
        XCTAssertTrue(buttonElement(Self.longTitlePostID).waitForExistence(timeout: 5), "次の曲つきの投稿にボタンが出ない")
    }

    // MARK: - 3. 音オンで払うと自動で鳴る

    func testSwipingWithSoundOnPlaysTheNextTrack() throws {
        launchSoundSample()
        try turnOnFirstTrack(postID: Self.firstPostID)
        XCTAssertEqual(element(Self.audioRequestedID).label, Self.firstTrackID, "まだ進んでいないのに次の音声を読んだ")

        app.swipeUp()
        try waitForLabel(element(Self.soundCurrentID), Self.secondPostID)
        try waitForLabel(buttonElement(Self.secondPostID), Self.stopLabel)
        try waitForLabel(element(Self.playerID), "playing:\(Self.secondTrackID)")
        XCTAssertEqual(element(Self.audioRequestedID).label, "\(Self.firstTrackID),\(Self.secondTrackID)")
    }

    // MARK: - 4. 音オフにすると次でも鳴らない

    func testSwipingAfterTurningSoundOffStaysSilent() throws {
        launchSoundSample()
        let first = buttonElement(Self.firstPostID)
        try turnOnFirstTrack(postID: Self.firstPostID)
        first.tap()
        try waitForLabel(first, Self.playLabel)
        try waitForLabel(element(Self.soundOnID), "off")

        app.swipeUp()
        try waitForLabel(element(Self.soundCurrentID), Self.secondPostID)
        let second = buttonElement(Self.secondPostID)
        try waitForLabel(second, Self.playLabel)
        assertLabelStays(second, Self.playLabel, after: "音オフで次へ払った")
        XCTAssertEqual(element(Self.audioRequestedID).label, Self.firstTrackID, "音オフなのに次の音声を読んだ")
    }

    // MARK: - 5. 空だけ表示で消える・曲は鳴り続ける

    func testCleanViewHidesTheSoundRowAndKeepsPlaying() throws {
        launchSoundSample()
        try turnOnFirstTrack(postID: Self.firstPostID)
        let button = buttonElement(Self.firstPostID)
        try waitForHittable(button, true, name: "音のボタン")

        // 余白を押す（真ん中には「やり直す」の板、左上には計測があるので、右寄りの上のほう）
        let margin = app.coordinate(withNormalizedOffset: CGVector(dx: 0.75, dy: 0.3))
        margin.tap()
        try waitForLabel(element(Self.chromeHiddenID), "hidden")
        try waitForHittable(button, false, name: "音のボタン")
        assertLabelStays(element(Self.playerID), "playing:\(Self.firstTrackID)", after: "空だけ表示にした")

        margin.tap()
        try waitForLabel(element(Self.chromeHiddenID), "shown")
        try waitForHittable(button, true, name: "音のボタン")
        XCTAssertEqual(element(Self.audioRequestedID).label, Self.firstTrackID, "空だけ表示の出し入れで鳴らし直した")
    }

    // MARK: - 6. 大きさと置き場所

    func testButtonIsLargeEnoughAndALongTitleDoesNotPushItOut() throws {
        launchSoundSample()
        let first = buttonElement(Self.firstPostID)
        XCTAssertTrue(first.waitForExistence(timeout: 10), "音のボタンが出ない")
        assertLargeEnough(first.frame, name: "止まっているボタン")

        // 長い曲名の投稿（並びの 5 つ目）まで進む
        for postID in [Self.secondPostID, Self.nonePostID, Self.withdrawnPostID, Self.longTitlePostID] {
            app.swipeUp()
            try waitForLabel(element(Self.soundCurrentID), postID)
        }
        let title = titleElement(Self.longTitlePostID)
        let button = buttonElement(Self.longTitlePostID)
        let like = element("SkyGazeOverlay.likeButton.\(Self.longTitlePostID)")
        XCTAssertTrue(title.waitForExistence(timeout: 10), "長い曲名が出ない")
        XCTAssertTrue(button.waitForExistence(timeout: 5), "長い曲名の投稿の音のボタンが出ない")
        XCTAssertTrue(like.waitForExistence(timeout: 5), "いいねのボタンが出ない")
        attachScreenshot(name: "長い曲名")

        assertLargeEnough(button.frame, name: "長い曲名の横のボタン")
        XCTAssertGreaterThanOrEqual(title.frame.minX, app.frame.minX, "曲名が画面の左に出ている（\(title.frame)）")
        XCTAssertLessThanOrEqual(
            title.frame.maxX,
            button.frame.minX + Self.edgeTolerance,
            "曲名とボタンが重なっている（\(title.frame)・\(button.frame)）"
        )
        XCTAssertLessThanOrEqual(
            button.frame.maxX,
            like.frame.minX + Self.edgeTolerance,
            "音のボタンが右の列まで押し出されている（\(button.frame)・\(like.frame)）"
        )
    }

    // MARK: - 7. 曲名の上から縦に払える

    func testVerticalSwipeStartingOnTheTitleMovesToTheNextSky() throws {
        launchSoundSample()
        let title = titleElement(Self.firstPostID)
        XCTAssertTrue(title.waitForExistence(timeout: 10), "曲名が出ない")

        let point = CGPoint(x: title.frame.midX, y: title.frame.midY)
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
            .withOffset(CGVector(dx: point.x, dy: point.y))
        let end = start.withOffset(CGVector(dx: 0, dy: -min(400, point.y - 10)))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 0)

        try waitForLabel(element(Self.soundCurrentID), Self.secondPostID)
    }

    // MARK: - 8. 画面を外すと止まり、戻しただけでは鳴らない

    func testLeavingTheScreenStopsAndComingBackStaysSilentUntilTheNextSky() throws {
        launchSoundSample()
        try turnOnFirstTrack(postID: Self.firstPostID)

        let toggle = element(Self.screenToggleID)
        toggle.tap()
        try waitForLabel(element(Self.playerID), "idle")
        XCTAssertEqual(element(Self.soundOnID).label, "on", "離れただけで音オフになった")

        toggle.tap()
        let button = buttonElement(Self.firstPostID)
        XCTAssertTrue(button.waitForExistence(timeout: 10), "戻したのに音のボタンが出ない")
        assertLabelStays(element(Self.playerID), "idle", after: "画面に戻った")
        XCTAssertEqual(button.label, Self.playLabel)

        // 音オンは保っているので、次へ払えば鳴る
        app.swipeUp()
        try waitForLabel(element(Self.soundCurrentID), Self.secondPostID)
        try waitForLabel(element(Self.playerID), "playing:\(Self.secondTrackID)")
        // 頼んだ音声の一覧は足されるだけなので、外す・戻すの間に一度でも鳴らそうとしていれば、曲 1 がもう 1 つ残っている
        XCTAssertEqual(element(Self.audioRequestedID).label, "\(Self.firstTrackID),\(Self.secondTrackID)")
    }

    // MARK: - 9. コメントのシートでは止まらない

    func testOpeningCommentsKeepsTheTrackPlaying() throws {
        try launchPhotoSample()
        try turnOnFirstTrack(postID: Self.whiteCloudPostID)

        element("SkyGazeOverlay.commentButton.\(Self.whiteCloudPostID)").tap()
        let sheet = element("SkyGazeCommentSheet.scroll")
        XCTAssertTrue(sheet.waitForExistence(timeout: 10), "コメントのシートが出ない")

        // つまみの所から画面の下の端まで引き下ろして閉じる（開いている間は、後ろの計測が読めない見込みのため）
        let frame = sheet.frame
        let origin = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
        origin.withOffset(CGVector(dx: frame.midX, dy: frame.minY + 4))
            .press(forDuration: 0.05, thenDragTo: origin.withOffset(CGVector(dx: frame.midX, dy: app.frame.maxY - 2)))
        try waitForGone(sheet, name: "コメントのシート")

        // 鳴り続けていて、止めて鳴らし直してもいない（音声の用意は最初の 1 回だけ）
        try waitForLabel(element(Self.playerID), "playing:\(Self.firstTrackID)")
        XCTAssertEqual(element(Self.audioRequestedID).label, Self.firstTrackID, "コメントの開け閉めで鳴らし直した")
    }

    // MARK: - 10. 全面の画面では止まり、閉じただけでは鳴らない

    func testOpeningTheDetailStopsAndClosingItStaysSilentUntilTheNextSky() throws {
        try launchPhotoSample()
        try turnOnFirstTrack(postID: Self.whiteCloudPostID)

        element("SkyGazeOverlay.menuButton.\(Self.whiteCloudPostID)").tap()
        let detail = app.buttons["詳しく見る"]
        XCTAssertTrue(detail.waitForExistence(timeout: 5), "「詳しく見る」が無い")
        detail.tap()
        let board = element("SkyGazeSampleDetail.board")
        XCTAssertTrue(board.waitForExistence(timeout: 10), "詳細の板が出ない")
        app.buttons["閉じる"].tap()
        try waitForGone(board, name: "詳細の板")

        try waitForLabel(element(Self.playerID), "idle")
        assertLabelStays(element(Self.playerID), "idle", after: "詳細を閉じた")
        XCTAssertEqual(element(Self.soundOnID).label, "on", "全面の画面を開いただけで音オフになった")

        app.swipeUp()
        try waitForLabel(element(Self.photoCurrentID), Self.nightPostID)
        try waitForLabel(element(Self.playerID), "playing:\(Self.secondTrackID)")
        // 詳細の開け閉めの間に一度でも鳴らそうとしていれば、曲 1 がもう 1 つ残っている（8 本目と同じ見方）
        XCTAssertEqual(element(Self.audioRequestedID).label, "\(Self.firstTrackID),\(Self.secondTrackID)")
    }

    // MARK: - 11. 全面の画面の後ろでページが移っても鳴らない

    func testPageMovedBehindTheDetailStaysSilentUntilTheNextMove() throws {
        try launchPhotoSample()
        try turnOnFirstTrack(postID: Self.whiteCloudPostID)

        element("SkyGazeOverlay.menuButton.\(Self.whiteCloudPostID)").tap()
        let detail = app.buttons["詳しく見る"]
        XCTAssertTrue(detail.waitForExistence(timeout: 5), "「詳しく見る」が無い")
        detail.tap()
        let board = element("SkyGazeSampleDetail.board")
        XCTAssertTrue(board.waitForExistence(timeout: 10), "詳細の板が出ない")

        // 板を開いたまま、後ろの今のページを次（夜・曲 2）へ移す（詳細の中でブロックしたときと同じ道）
        let advance = element("SkyGazeSampleDetail.advanceButton")
        XCTAssertTrue(advance.waitForExistence(timeout: 5), "「後ろを次の空へ」が無い")
        advance.tap()
        // 覆われたまま、鳴り出すまでの待ち（0.3 秒）より十分長く置く。すぐ閉じると「覆われている間」を試したことにならないため。
        // 後ろの計測は読めない見込みなので、板が出たままであることを見ながら待つ
        assertLabelStays(board, "見本の詳細: \(Self.whiteCloudPostID)", after: "後ろのページを移した")

        app.buttons["閉じる"].tap()
        try waitForGone(board, name: "詳細の板")

        // 前提: ページは本当に移っている（移っていなければ、鳴らないのは当たり前）
        try waitForLabel(element(Self.photoCurrentID), Self.nightPostID)
        // 頼んだ音声の一覧は足されるだけなので、覆われている間に一度でも鳴らそうとしていれば、曲 2 が残っている
        XCTAssertEqual(element(Self.audioRequestedID).label, Self.firstTrackID, "詳細の後ろで次の曲の音声を頼んだ")
        // 閉じた後も鳴り出さない
        assertLabelStays(element(Self.playerID), "idle", after: "後ろでページが移った詳細を閉じた")
        XCTAssertEqual(element(Self.audioRequestedID).label, Self.firstTrackID, "詳細を閉じただけで次の曲の音声を頼んだ")
        try waitForLabel(buttonElement(Self.nightPostID), Self.playLabel)
        XCTAssertEqual(element(Self.soundOnID).label, "on", "詳細を開いただけで音オフになった")

        // 音オンは保っているので、払えば鳴る。夜の次は写真の無いページ（曲なし）なので、前の白い雲（曲 1）へ払う
        app.swipeDown()
        try waitForLabel(element(Self.photoCurrentID), Self.whiteCloudPostID)
        try waitForLabel(buttonElement(Self.whiteCloudPostID), Self.stopLabel)
        try waitForLabel(element(Self.playerID), "playing:\(Self.firstTrackID)")
        XCTAssertEqual(element(Self.audioRequestedID).label, "\(Self.firstTrackID),\(Self.firstTrackID)")
    }

    // MARK: - 12. 全面の画面が閉じる動きの途中でページが移っても鳴らない

    func testPageMovedWhileTheDetailIsClosingStaysSilentUntilTheNextMove() throws {
        try launchPhotoSample()
        try turnOnFirstTrack(postID: Self.whiteCloudPostID)

        element("SkyGazeOverlay.menuButton.\(Self.whiteCloudPostID)").tap()
        let detail = app.buttons["詳しく見る"]
        XCTAssertTrue(detail.waitForExistence(timeout: 5), "「詳しく見る」が無い")
        detail.tap()
        let board = element("SkyGazeSampleDetail.board")
        XCTAssertTrue(board.waitForExistence(timeout: 10), "詳細の板が出ない")

        // 板を閉じ始め、約 0.1 秒後（閉じる動きの途中）に、後ろの今のページを次（夜・曲 2）へ移す。
        // 詳細の中でブロックすると、閉じ始めた後にページが移るのと同じ順（待ちは見本のボタンの側にある）
        let dismissThenAdvance = element("SkyGazeSampleDetail.dismissThenAdvanceButton")
        XCTAssertTrue(dismissThenAdvance.waitForExistence(timeout: 5), "「閉じて、少し後に後ろを次の空へ」が無い")
        dismissThenAdvance.tap()
        try waitForGone(board, name: "詳細の板")

        // 前提: ページは本当に移っている（移っていなければ、鳴らないのは当たり前）
        try waitForLabel(element(Self.photoCurrentID), Self.nightPostID)
        // 開いたときに止まったまま、鳴り出すまでの待ち（0.3 秒）より十分長く置いても鳴り出さない
        assertLabelStays(element(Self.playerID), "idle", after: "閉じる動きの途中でページが移った")
        // 頼んだ音声の一覧は足されるだけなので、一度でも鳴らそうとしていれば、曲 2 が残っている
        XCTAssertEqual(element(Self.audioRequestedID).label, Self.firstTrackID, "詳細を閉じただけで次の曲の音声を頼んだ")
        try waitForLabel(buttonElement(Self.nightPostID), Self.playLabel)
        XCTAssertEqual(element(Self.soundOnID).label, "on", "詳細を開いただけで音オフになった")

        // 閉じ終わったら覆われた扱いは終わるので、払えば鳴る。夜の次は写真の無いページ（曲なし）なので、前の白い雲（曲 1）へ払う
        app.swipeDown()
        try waitForLabel(element(Self.photoCurrentID), Self.whiteCloudPostID)
        try waitForLabel(buttonElement(Self.whiteCloudPostID), Self.stopLabel)
        try waitForLabel(element(Self.playerID), "playing:\(Self.firstTrackID)")
        XCTAssertEqual(element(Self.audioRequestedID).label, "\(Self.firstTrackID),\(Self.firstTrackID)")
    }

    // MARK: - 起動

    /// 曲の見本（本物の SkyGazeView）を起動し、最初の投稿が今のページになるまで待つ
    private func launchSoundSample() {
        app = XCUIApplication()
        app.launchArguments = ["UI_TESTING", "-SkyGazeSoundSample"]
        app.launch()
        let current = element(Self.soundCurrentID)
        XCTAssertTrue(current.waitForExistence(timeout: 30), "曲の見本の画面が出ない")
        let isReady = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", Self.firstPostID), object: current)
        XCTAssertEqual(XCTWaiter().wait(for: [isReady], timeout: 15), .completed, "最初の投稿が出ない（今: \(current.label)）")
    }

    /// 写真の見本を、重ね表示・コメント・音を出さない曲つきで起動する（白い雲の写真から）
    private func launchPhotoSample() throws {
        app = XCUIApplication()
        app.launchArguments = [
            "UI_TESTING",
            "-SkyGazePhotoSample",
            "-SkyGazePhotoSampleStart", "white-cloud",
            "-SkyGazePhotoSampleOverlay",
            "-SkyGazePhotoSampleComments",
            "-SkyGazePhotoSampleSound", "silent",
        ]
        app.launch()
        XCTAssertTrue(element(Self.photoCurrentID).waitForExistence(timeout: 30), "写真の見本の画面が出ない")
        XCTAssertTrue(
            element("SkyGazeSlide.photo.\(Self.whiteCloudPostID)").waitForExistence(timeout: 20),
            "白い雲の写真が出ない"
        )
    }

    /// 音のボタンを押して、曲 1 が鳴るまで待つ
    private func turnOnFirstTrack(postID: String) throws {
        let button = buttonElement(postID)
        XCTAssertTrue(button.waitForExistence(timeout: 10), "音のボタンが出ない")
        button.tap()
        try waitForLabel(button, Self.stopLabel)
        try waitForLabel(element(Self.playerID), "playing:\(Self.firstTrackID)")
        XCTAssertEqual(element(Self.soundOnID).label, "on")
    }

    // MARK: - 読み取りと確かめ

    /// 識別子で要素を 1 つ探す（種類を問わない）
    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    private func titleElement(_ postID: String) -> XCUIElement {
        element("skyGazeSoundTitle.\(postID)")
    }

    private func buttonElement(_ postID: String) -> XCUIElement {
        element("skyGazeSoundButton.\(postID)")
    }

    /// 曲名もボタンも、しばらく待っても出ないことを確かめる
    private func assertNoSound(_ postID: String, name: String) {
        XCTAssertFalse(buttonElement(postID).waitForExistence(timeout: 2), "\(name)に音のボタンが出た")
        XCTAssertFalse(titleElement(postID).exists, "\(name)に曲名が出た")
    }

    private func assertLargeEnough(_ frame: CGRect, name: String) {
        XCTAssertGreaterThanOrEqual(frame.width, Self.minTapSize, "\(name)の幅が 44pt 未満: \(frame)")
        XCTAssertGreaterThanOrEqual(frame.height, Self.minTapSize, "\(name)の高さが 44pt 未満: \(frame)")
    }

    /// 要素のラベルが、渡した文になるまで待つ
    private func waitForLabel(_ element: XCUIElement, _ label: String, timeout: TimeInterval = 15) throws {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", label), object: element)
        let result = XCTWaiter().wait(for: [expectation], timeout: timeout)
        XCTAssertEqual(result, .completed, "ラベルが「\(label)」にならない（今: \(element.exists ? element.label : "要素が無い")）")
    }

    /// 要素のラベルに、渡した文が入るまで待つ
    private func waitForLabelContaining(_ element: XCUIElement, _ text: String, timeout: TimeInterval = 15) throws {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label CONTAINS %@", text), object: element)
        let result = XCTWaiter().wait(for: [expectation], timeout: timeout)
        XCTAssertEqual(result, .completed, "ラベルに「\(text)」が入らない（今: \(element.exists ? element.label : "要素が無い")）")
    }

    /// 要素のラベルが、しばらく待っても渡した文のまま変わらないことを確かめる
    private func assertLabelStays(_ element: XCUIElement, _ label: String, after action: String, for seconds: TimeInterval = 2) {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label != %@", label), object: element)
        let result = XCTWaiter().wait(for: [expectation], timeout: seconds)
        // 「変わった」が満たされずに時間切れになるのが期待
        XCTAssertEqual(result, .timedOut, "\(action)の後に「\(label)」から変わった（今: \(element.label)）")
        XCTAssertEqual(element.label, label, "\(action)の後のラベル")
    }

    /// 要素が押せる・押せない（isHittable）になるまで待つ（空だけ表示で消えても、木には残る）
    private func waitForHittable(_ element: XCUIElement, _ expected: Bool, name: String, timeout: TimeInterval = 10) throws {
        let predicate = NSPredicate(format: "hittable == %@", NSNumber(value: expected))
        let result = XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: predicate, object: element)], timeout: timeout)
        XCTAssertEqual(result, .completed, "\(name)の isHittable が \(expected) にならない")
    }

    /// 要素が無くなるまで待つ
    private func waitForGone(_ element: XCUIElement, name: String, timeout: TimeInterval = 10) throws {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: element)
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
