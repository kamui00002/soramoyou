//
//  SkyGazeCommentSheetUITests.swift ⭐️
//  SoramoyouUITests
//
//  「空を仰ぐ」のコメントのシートを確かめる UI テスト（sky-gaze 6.3・要件 8）。
//  起動の引数 -SkyGazePhotoSample -SkyGazePhotoSampleOverlay -SkyGazePhotoSampleComments で出る見本を使う
//  （通信しない描いた絵・通信しないコメントの偽物。どの投稿にも見本のコメントが 3 件ある＝ボタンの件数の見本の値 3 と同じ）。
//  シートの付け方・書きかけ・開くかの決まりは、本番の SkyGazeView と同じ部品（SkyGazeCommentSheetPresenter）を通る。
//
//  確かめること:
//  1. ボタンを押すとシートが出て、一覧（見本のコメント）と入力欄がある。押す前はコメントを読んだ回数が 0、押した後は 1（要件 8.2・8.5）。
//     半分と全部の高さの画面の写しを残す
//  2. 送ると後ろのボタンの件数が +1、消すと −1（要件 8.3）
//  3. シートが開いている間は、縦に払っても次の投稿へ進まない（要件 8.4）。暗い所を押すとシートが閉じ、空だけ表示は切り替わらない
//  4. 閉じて同じ投稿でもう一度開くと書きかけが残る。別の投稿を開くと空。前の投稿へ戻って開いても空（tasks.md 6.3 の利用者の決定）
//  5. シートを閉じた後は、後ろが今までどおり動く（縦の払い・1 回押しの空だけ表示）
//
//  ⚠️ シートが開いている間は、後ろの要素（計測の文字・重ね表示のボタン）が読めない見込み（シートが画面の読み上げを独り占めするため・未確認）。
//     そこで、件数・読んだ回数・今のページは、シートを閉じてから読む。
//  ⚠️ 送るボタンと「…」のボタンには識別子が無い（CommentSection は変えない決まり）。どちらもアイコンだけのボタンなので、
//     自動で付く名前で探す（`sendButton()`・`moreButton()` の候補）。実物の名前は、合図の後の探りで確かめてから固定する（未確認）。
//  ⚠️ Emulator は要らない（見本は通信しない）。それでも起動は、同じフォルダの XCUIApplication.swift の版を通す。
//

import XCTest

final class SkyGazeCommentSheetUITests: XCTestCase {
    var app: XCUIApplication!

    // MARK: - 定数（SkyGazePhotoSampleView.swift・SkyGazeOverlay.swift・SkyGazeCommentSheet.swift・CommentSection.swift と同じ値）

    /// 見本を出す起動の引数
    private static let sampleArgument = "-SkyGazePhotoSample"
    /// 最初に見せるページを変える起動の引数
    private static let startArgument = "-SkyGazePhotoSampleStart"
    /// 重ね表示を重ねる起動の引数
    private static let overlayArgument = "-SkyGazePhotoSampleOverlay"
    /// コメントのボタンからシートを開く起動の引数
    private static let commentsArgument = "-SkyGazePhotoSampleComments"
    /// 計測の識別子の頭
    private static let hudPrefix = "SkyGazePhotoSample."
    /// 計測の「コメント読み」の識別子
    private static let fetchCountIdentifier = "SkyGazeSampleComments.fetchCount"
    /// シートの中のスクロールの識別子
    private static let sheetIdentifier = "SkyGazeCommentSheet.scroll"
    /// 入力欄の薄い字（CommentSection の TextField）
    private static let placeholder = "空の感想を書こう..."
    /// 見本のコメントの 1 件目
    private static let sampleComment = "見本のコメント 1"

    /// ほぼ真っ白な雲の写真の投稿の ID（この次が夜の写真）
    private static let whiteCloudPostID = "sample-white-cloud"
    /// ほぼ真っ黒な夜の写真の投稿の ID
    private static let nightPostID = "sample-night"

    // MARK: - Setup

    override func setUpWithError() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    override func tearDownWithError() throws {
        app = nil
    }

    // MARK: - 1. 押すとシートが出る・押すまで読まない

    func testTappingCommentOpensTheSheetAndReadsOnlyThen() throws {
        launch(start: "white-cloud")
        let postID = Self.whiteCloudPostID
        try waitForPhoto(postID)

        // 押す前は 1 回も読まない（少し待っても 0 のまま）
        try waitForLabel(fetchCount(), "0")
        Thread.sleep(forTimeInterval: 2)
        XCTAssertEqual(fetchCount().label, "0", "コメントのボタンを押す前に読んだ")

        try openSheet(postID)
        // 一覧（見本のコメント）と入力欄がある
        XCTAssertTrue(app.staticTexts[Self.sampleComment].waitForExistence(timeout: 10), "見本のコメントが出ない")
        XCTAssertTrue(commentField().waitForExistence(timeout: 5), "入力欄が出ない")
        attachScreenshot(name: "コメントのシート（半分）")

        // つまみを上へ引いて全部の高さにする
        dragSheet(toNormalizedY: 0.08)
        Thread.sleep(forTimeInterval: 1)
        XCTAssertTrue(app.staticTexts[Self.sampleComment].exists, "全部の高さで見本のコメントが見えない")
        attachScreenshot(name: "コメントのシート（全部）")

        try closeSheet()
        // 開いた 1 回で、読んだのも 1 回
        try waitForLabel(fetchCount(), "1")
    }

    // MARK: - 2. 送ると +1・消すと −1

    func testSendingAndDeletingChangeTheCountBehind() throws {
        launch(start: "white-cloud")
        let postID = Self.whiteCloudPostID
        try waitForPhoto(postID)
        try waitForLabel(element(commentID(postID)), "コメント、3 件")

        // 送る
        try openSheet(postID)
        let field = commentField()
        XCTAssertTrue(field.waitForExistence(timeout: 10), "入力欄が出ない")
        field.tap()
        field.typeText("sky test")
        let send = sendButton()
        XCTAssertTrue(send.waitForExistence(timeout: 5), "送るボタンが見つからない（候補の名前を探りで確かめる）")
        send.tap()
        XCTAssertTrue(app.staticTexts["sky test"].waitForExistence(timeout: 10), "送ったコメントが一覧に出ない")
        try closeSheet()
        try waitForLabel(element(commentID(postID)), "コメント、4 件")

        // 消す（送ったコメントだけが自分の物＝「…」が 1 つだけ出る）
        try openSheet(postID)
        XCTAssertTrue(app.staticTexts["sky test"].waitForExistence(timeout: 10), "開き直したら送ったコメントが無い")
        let more = moreButton()
        XCTAssertTrue(more.waitForExistence(timeout: 5), "「…」のボタンが見つからない（候補の名前を探りで確かめる）")
        more.tap()
        let delete = app.buttons["削除"].firstMatch
        XCTAssertTrue(delete.waitForExistence(timeout: 5), "削除の確かめが出ない")
        delete.tap()
        try waitForGone(app.staticTexts["sky test"], name: "消したコメント")
        try closeSheet()
        try waitForLabel(element(commentID(postID)), "コメント、3 件")
    }

    // MARK: - 3. 開いている間は進まない

    func testSheetBlocksVerticalPagingWhileOpen() throws {
        launch(start: "white-cloud")
        let postID = Self.whiteCloudPostID
        try waitForPhoto(postID)
        try waitForLabel(hud("chromeHidden"), "shown")

        try openSheet(postID)
        // シートより上の暗い所から上へ払う（シートの上から払うと、シートの高さが変わるかスクロールするため）
        let sheetTop = sheet().frame.minY
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
            .withOffset(CGVector(dx: app.frame.midX, dy: sheetTop * 0.8))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
            .withOffset(CGVector(dx: app.frame.midX, dy: sheetTop * 0.1))
        start.press(forDuration: 0.05, thenDragTo: end)
        Thread.sleep(forTimeInterval: 1.5)
        // 払いで閉じたかを分けて記録する（閉じていても、後ろのページが進んでいなければ要件は満たす）
        let closedBySwipe = !sheet().exists
        let note = XCTAttachment(string: "払いの後にシートが閉じたか: \(closedBySwipe)")
        note.lifetime = .keepAlways
        add(note)

        if !closedBySwipe {
            // 暗い所を 1 回押すと閉じる。その押しは空だけ表示を切り替えない
            tapScreen(at: CGPoint(x: app.frame.midX, y: sheetTop * 0.5))
            try waitForGone(sheet(), name: "コメントのシート")
        }
        try waitForLabel(hud("current"), postID)
        try waitForLabel(hud("chromeHidden"), "shown")
    }

    // MARK: - 4. 書きかけ

    func testDraftStaysForTheSamePostAndClearsForAnotherPost() throws {
        launch(start: "white-cloud")
        try waitForPhoto(Self.whiteCloudPostID)

        // 白い雲で書きかけて閉じる
        try openSheet(Self.whiteCloudPostID)
        let field = commentField()
        XCTAssertTrue(field.waitForExistence(timeout: 10), "入力欄が出ない")
        field.tap()
        field.typeText("draft one")
        // 打った直後だけ、2 回まで引く閉じ方（12/24 利用者の決定）。シミュレーターで typeText すると、
        // 入力欄に焦点が残ったまま画面のキーボードが引っ込み、1 回目の引き下ろしが焦点を外すだけになることがあるため
        try closeSheetAfterTyping()

        // 同じ投稿をもう一度開くと残っている
        try openSheet(Self.whiteCloudPostID)
        try waitForValue(draftField(), "draft one")
        attachScreenshot(name: "書きかけが残っている")
        try closeSheet()

        // 別の投稿（夜）を開くと空
        app.swipeUp()
        try waitForLabel(hud("current"), Self.nightPostID)
        try openSheet(Self.nightPostID)
        XCTAssertTrue(commentField().waitForExistence(timeout: 10), "夜の入力欄が出ない")
        assertFieldIsEmpty(commentField(), name: "別の投稿の入力欄")
        try closeSheet()

        // 白い雲へ戻って開いても空（別の投稿を開いた時点で消えた）
        app.swipeDown()
        try waitForLabel(hud("current"), Self.whiteCloudPostID)
        try openSheet(Self.whiteCloudPostID)
        XCTAssertTrue(commentField().waitForExistence(timeout: 10), "白い雲の入力欄が出ない")
        assertFieldIsEmpty(commentField(), name: "戻って開いた入力欄")
        try closeSheet()

        // 開くたびに 1 回読む（2 回目以降も）。4 回開いたので 4
        try waitForLabel(fetchCount(), "4")
    }

    // MARK: - 5. 閉じた後は今までどおり

    func testAfterClosingTheSheetPagingAndTapStillWork() throws {
        launch(start: "white-cloud")
        try waitForPhoto(Self.whiteCloudPostID)
        try openSheet(Self.whiteCloudPostID)
        try closeSheet()

        // 縦に払える
        app.swipeUp()
        try waitForLabel(hud("current"), Self.nightPostID)
        // 1 回押しで空だけ表示が切り替わる（写真の真ん中を押す）
        try waitForLabel(hud("chromeHidden"), "shown")
        tapScreen(at: CGPoint(x: app.frame.midX, y: app.frame.midY))
        try waitForLabel(hud("chromeHidden"), "hidden")
        tapScreen(at: CGPoint(x: app.frame.midX, y: app.frame.midY))
        try waitForLabel(hud("chromeHidden"), "shown")
    }

    // MARK: - 識別子（SkyGazeOverlay.swift と同じ形）

    private func commentID(_ postID: String) -> String {
        "SkyGazeOverlay.commentButton.\(postID)"
    }

    // MARK: - 起動と読み取り

    /// 見本を重ね表示とコメントつきで起動し、計測が出るまで待つ
    private func launch(start: String) {
        app = XCUIApplication()
        app.launchArguments = [
            "UI_TESTING",
            Self.sampleArgument,
            Self.startArgument,
            start,
            Self.overlayArgument,
            Self.commentsArgument,
        ]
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

    /// 計測の「コメント読み」
    private func fetchCount() -> XCUIElement {
        element(Self.fetchCountIdentifier)
    }

    /// シート（中のスクロール）
    private func sheet() -> XCUIElement {
        element(Self.sheetIdentifier)
    }

    /// 書きかけが入った入力欄（シートの中の入力欄。探りでは 1 つだけ）
    ///
    /// 文字が入っている間は、木に薄い字（placeholderValue）が出ない。だから `commentField()` では見つからない。
    /// 書きかけが残っているかを見る 1 か所だけで使う（12/24 利用者の決定）。
    private func draftField() -> XCUIElement {
        sheet().textFields.firstMatch
    }

    /// 入力欄（薄い字で探す。縦に伸びる TextField は、種類が textField か textView か未確認なので種類を問わない）
    private func commentField() -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "placeholderValue == %@", Self.placeholder))
            .firstMatch
    }

    /// 送るボタン（紙飛行機のアイコンだけのボタン。名前の候補で探す・未確認）
    private func sendButton() -> XCUIElement {
        sheet().buttons
            .matching(NSPredicate(
                format: "identifier == %@ OR label CONTAINS[c] %@ OR label == %@ OR label == %@",
                "paperplane.fill", "paperplane", "送信", "Send"
            ))
            .firstMatch
    }

    /// 「…」のボタン（自分のコメントの横。名前の候補で探す・未確認）
    private func moreButton() -> XCUIElement {
        sheet().buttons
            .matching(NSPredicate(
                format: "identifier == %@ OR label CONTAINS[c] %@ OR label == %@ OR label == %@",
                "ellipsis", "ellipsis", "その他", "More"
            ))
            .firstMatch
    }

    /// 写真（1 枚の投稿の識別子）が出るまで待つ
    private func waitForPhoto(_ postID: String) throws {
        XCTAssertTrue(element("SkyGazeSlide.photo.\(postID)").waitForExistence(timeout: 20), "\(postID) の写真が出ない")
    }

    /// コメントのボタンを押して、シートが出るまで待つ
    private func openSheet(_ postID: String) throws {
        let button = element(commentID(postID))
        XCTAssertTrue(button.waitForExistence(timeout: 10), "コメントのボタンが出ない")
        button.tap()
        XCTAssertTrue(sheet().waitForExistence(timeout: 10), "コメントのシートが出ない")
    }

    /// シートを閉じる（つまみの所から画面の下の端まで引き下ろす）。閉じるまで待つ
    private func closeSheet() throws {
        let frame = sheet().frame
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
            .withOffset(CGVector(dx: frame.midX, dy: frame.minY + 4))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
            .withOffset(CGVector(dx: frame.midX, dy: app.frame.maxY - 2))
        start.press(forDuration: 0.05, thenDragTo: end)
        try waitForGone(sheet(), name: "コメントのシート")
    }

    /// 文字を打った直後にシートを閉じる（打った直後の 1 か所だけで使う。12/24 利用者の決定）
    ///
    /// つまみの所から 1 回引き下ろし、2 秒待ってもシートが在れば、そのときの枠でもう 1 回引き下ろす（合わせて 2 回まで）。
    /// その後は `closeSheet` と同じく、消えるまで待つ。何回引いて閉じたか（1 か 2）を添付の文に残す。
    private func closeSheetAfterTyping() throws {
        var pulls = 0
        for _ in 0 ..< 2 {
            let frame = sheet().frame
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
                .withOffset(CGVector(dx: frame.midX, dy: frame.minY + 4))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
                .withOffset(CGVector(dx: frame.midX, dy: app.frame.maxY - 2))
            start.press(forDuration: 0.05, thenDragTo: end)
            pulls += 1
            // 2 秒待っても在れば、もう 1 回引く
            let gone = XCTWaiter().wait(
                for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: sheet())],
                timeout: 2
            )
            if gone == .completed {
                break
            }
        }
        let note = XCTAttachment(string: "打った直後の閉じ方: \(pulls) 回引いた")
        note.name = "閉じるまでに引いた回数"
        note.lifetime = .keepAlways
        add(note)
        try waitForGone(sheet(), name: "コメントのシート")
    }

    /// シートのつまみの所を、画面の高さの割合の位置まで引く（全部の高さにするとき）
    private func dragSheet(toNormalizedY y: CGFloat) {
        let frame = sheet().frame
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
            .withOffset(CGVector(dx: frame.midX, dy: frame.minY + 4))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: y))
        start.press(forDuration: 0.05, thenDragTo: end)
    }

    /// 要素が無くなるまで待つ
    private func waitForGone(_ element: XCUIElement, name: String, timeout: TimeInterval = 10) throws {
        let predicate = NSPredicate(format: "exists == false")
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
        let result = XCTWaiter().wait(for: [expectation], timeout: timeout)
        XCTAssertEqual(result, .completed, "\(name)が消えない")
    }

    /// 要素のラベルが、渡した文になるまで待つ
    private func waitForLabel(_ element: XCUIElement, _ label: String, timeout: TimeInterval = 10) throws {
        let predicate = NSPredicate(format: "label == %@", label)
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
        let result = XCTWaiter().wait(for: [expectation], timeout: timeout)
        XCTAssertEqual(result, .completed, "ラベルが「\(label)」にならない（今: \(element.label)）")
    }

    /// 入力欄の値が、渡した文になるまで待つ
    private func waitForValue(_ element: XCUIElement, _ value: String, timeout: TimeInterval = 10) throws {
        let predicate = NSPredicate(format: "value == %@", value)
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
        let result = XCTWaiter().wait(for: [expectation], timeout: timeout)
        XCTAssertEqual(result, .completed, "入力欄が「\(value)」にならない（今: \(String(describing: element.value))）")
    }

    /// 入力欄が空（値が空か、薄い字だけ）であることを確かめる
    ///
    /// 空の入力欄の値は、薄い字が返ることがある（種類と iOS の版による・未確認）ので、どちらも「空」とみなす。
    private func assertFieldIsEmpty(_ element: XCUIElement, name: String) {
        let value = (element.value as? String) ?? ""
        XCTAssertTrue(value.isEmpty || value == Self.placeholder, "\(name)が空でない（今: \(value)）")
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
