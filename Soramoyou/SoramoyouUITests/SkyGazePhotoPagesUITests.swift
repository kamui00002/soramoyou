//
//  SkyGazePhotoPagesUITests.swift ⭐️
//  SoramoyouUITests
//
//  「空を仰ぐ」の、写真が複数枚ある投稿の横めくりと、何枚目かのドット ●○○ を確かめる UI テスト（sky-gaze 5.3）。
//  起動の引数 -SkyGazePhotoSample で出る見本（SkyGazePhotoSampleView）の、3 枚の投稿（multi-3）と 10 枚の投稿（multi-10）を使う。
//  5.2 の UI テスト（SkyGazePhotoUITests）と色の見本の UI テスト（SkyGazePagerUITests）には触らない。
//
//  確かめること（要件 3 の 3・4 と、5.3 の利用者の決定）:
//  9.  横に払うと次の写真・前の写真になり、ドットの読み上げの文（「3 枚中 2 枚目」）が変わる。端では止まる。
//      写真は、枚目ごとの要素の枠で見る（元の絵と同じ縦横比・安全領域の中・幅か高さが安全領域いっぱい）
//  10. 1 枚の投稿には、ドットが無い
//  11. 10 枚の投稿のドットが、画面の幅（一番狭い iPhone の 375pt）と安全領域に収まる。
//      開いたときに読まない枚目（3 枚目より先）も、近づくと読まれて出る
//  12. 2 枚目を見てから縦に別の空へ行って戻ると、1 枚目に戻っている（枚目を覚えない）。1 つ隣でも、2 つ離れても同じ。
//      縦に少し引いて離し、同じページに戻っただけでは戻さない（2 枚目のまま）
//  13. 複数枚のページで縦に払うと、縦に進む（横めくりが縦の払いを食わない）
//  14. 複数枚のページで読めなかった写真の「やり直す」が押せる（上に重ねた幕とドットが、押すのを邪魔しない）
//
//  ドットの今の枚目は、要素のラベル（読み上げの文）で読む。値（value）は付けていない
//  （付けると VoiceOver がラベルの後に値も読み、「3 枚中 1 枚目と読むだけ」の決まりから外れるため）。
//
//  計測の文字は左下に出す（起動の引数 -SkyGazePhotoSampleHUDAtBottom。左上のままだと、添付の画像でドットに重なって見えないため）。
//
//  ⚠️ Emulator は要らない（見本は通信しない）。それでも起動は、同じフォルダの XCUIApplication.swift の版を通す
//     （通さないと本番の Firebase につながる。scripts/check-uitests-launch-guard.sh が見張る）。
//

import XCTest

final class SkyGazePhotoPagesUITests: XCTestCase {
    var app: XCUIApplication!

    // MARK: - 定数（SkyGazePhotoSampleView.swift・SkyGazeSlideView.swift と同じ値）

    /// 見本を出す起動の引数
    private static let sampleArgument = "-SkyGazePhotoSample"
    /// 最初に見せるページを変える起動の引数
    private static let startArgument = "-SkyGazePhotoSampleStart"
    /// 遅いページの待つ秒数を変える起動の引数
    private static let slowSecondsArgument = "-SkyGazePhotoSampleSlowSeconds"
    /// 計測の文字を左下に出す起動の引数
    private static let hudAtBottomArgument = "-SkyGazePhotoSampleHUDAtBottom"
    /// 計測の識別子の頭
    private static let hudPrefix = "SkyGazePhotoSample."

    /// 3 枚の投稿の ID
    private static let threePhotoPostID = "sample-multi-3"
    /// 10 枚の投稿の ID
    private static let tenPhotoPostID = "sample-multi-10"
    /// 2 枚目が最初の 1 回だけ失敗する、2 枚の投稿の ID（10 枚の投稿の次に並んでいる）
    private static let failingPhotoPostID = "sample-multi-fail"
    /// 1 枚の投稿（遅いページ。3 枚の投稿の 1 つ前に並んでいる）の ID
    private static let singlePhotoPostID = "sample-slow"

    /// 複数枚の投稿の絵のピクセルの大きさ（枚目の順に、この 3 つを繰り返す）
    private static let photoPixelSizes: [(width: CGFloat, height: CGFloat)] = [
        (1500, 1000),
        (1000, 2200),
        (1200, 1200),
    ]

    /// 一番狭い iPhone の画面の幅（pt。10 個のドットがこの幅に収まること）
    private static let narrowestScreenWidth: CGFloat = 375
    /// 縦横比の許す誤差（1%）
    private static let aspectTolerance: CGFloat = 0.01
    /// 枠の位置の許す誤差（pt。画面の座標の丸めの分）
    private static let edgeTolerance: CGFloat = 1.0

    // MARK: - Setup

    override func setUpWithError() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    override func tearDownWithError() throws {
        app = nil
    }

    // MARK: - 9. 横に払うと次の写真・前の写真になる

    func testSwipingSidewaysShowsEachPhotoAndMovesTheDots() throws {
        launch(start: "multi-3")
        let postID = Self.threePhotoPostID
        let safeArea = try readSafeArea()
        var log = ["安全領域 \(safeArea)"]
        let dots = dotsElement(postID)

        // 開いたときは 1 枚目
        XCTAssertTrue(dots.waitForExistence(timeout: 20), "3 枚の投稿にドットが出ない")
        XCTAssertEqual(dots.label, "3 枚中 1 枚目")
        try log.append(checkPhoto(postID: postID, number: 1, safeArea: safeArea))
        attachScreenshot(name: "3 枚の 1 枚目")

        // 左へ払う → 2 枚目
        app.swipeLeft()
        try waitForLabel(dots, "3 枚中 2 枚目")
        try log.append(checkPhoto(postID: postID, number: 2, safeArea: safeArea))
        attachScreenshot(name: "3 枚の 2 枚目（明るい絵の上のドット）")

        // 左へ払う → 3 枚目
        app.swipeLeft()
        try waitForLabel(dots, "3 枚中 3 枚目")
        try log.append(checkPhoto(postID: postID, number: 3, safeArea: safeArea))

        // 端: もう 1 回左へ払っても 3 枚目のまま
        app.swipeLeft()
        assertLabelStays(dots, "3 枚中 3 枚目")
        try log.append(checkPhoto(postID: postID, number: 3, safeArea: safeArea))

        // 右へ払う → 2 枚目へ戻る
        app.swipeRight()
        try waitForLabel(dots, "3 枚中 2 枚目")
        try log.append(checkPhoto(postID: postID, number: 2, safeArea: safeArea))

        // 横の払いで、縦のページは動いていない
        XCTAssertEqual(hud("current").label, postID, "横に払ったのに、縦のページが動いた")
        attach(log, name: "写真の枠")
    }

    // MARK: - 10. 1 枚の投稿にはドットが無い

    func testSinglePhotoPostHasNoDots() throws {
        // 遅いページを待たせない（ただの 1 枚の投稿として使う）
        launch(start: "multi-3", slowSeconds: "0")

        // 見張り役: 複数枚の投稿では、同じ決まりの識別子でドットが見つかる（識別子を取り違えて「無い」と言っていない）
        XCTAssertTrue(dotsElement(Self.threePhotoPostID).waitForExistence(timeout: 20), "3 枚の投稿にドットが出ない")

        // 1 つ前の、1 枚の投稿へ
        app.swipeDown()
        try waitForCurrent(Self.singlePhotoPostID)

        // 1 枚の投稿にはドットが無い（少し待っても出てこない）
        let dots = dotsElement(Self.singlePhotoPostID)
        XCTAssertFalse(dots.waitForExistence(timeout: 3), "1 枚の投稿なのにドットがある: \(dots.debugDescription)")
        // 写真は、5.2 のままの識別子（枚目の番号が付かない形）で出ている
        XCTAssertTrue(
            element("SkyGazeSlide.photo.\(Self.singlePhotoPostID)").waitForExistence(timeout: 20),
            "1 枚の投稿の写真が出ない"
        )
        XCTAssertFalse(dots.exists, "1 枚の投稿なのにドットがある: \(dots.debugDescription)")
        attachScreenshot(name: "1 枚の投稿（ドット無し）")
    }

    // MARK: - 11. 10 個のドットが収まる・近づいた写真が読まれる

    func testTenDotsFitInsideTheScreenAndFarPhotosLoadWhenTheyComeNear() throws {
        launch(start: "multi-10")
        let postID = Self.tenPhotoPostID
        let safeArea = try readSafeArea()
        let dots = dotsElement(postID)

        XCTAssertTrue(dots.waitForExistence(timeout: 20), "10 枚の投稿にドットが出ない")
        XCTAssertEqual(dots.label, "10 枚中 1 枚目")
        let frame = dots.frame
        var log = ["安全領域 \(safeArea)", "ドットの枠 \(frame)"]

        // ドットの枠が、安全領域の中に収まる
        XCTAssertGreaterThan(frame.width, 0, "ドットの幅が 0: \(frame)")
        XCTAssertGreaterThan(frame.height, 0, "ドットの高さが 0: \(frame)")
        XCTAssertGreaterThanOrEqual(frame.minX, safeArea.minX - Self.edgeTolerance, "ドットの左が安全領域の外（枠 \(frame)・安全領域 \(safeArea)）")
        XCTAssertLessThanOrEqual(frame.maxX, safeArea.maxX + Self.edgeTolerance, "ドットの右が安全領域の外（枠 \(frame)・安全領域 \(safeArea)）")
        XCTAssertGreaterThanOrEqual(frame.minY, safeArea.minY - Self.edgeTolerance, "ドットの上が安全領域の外（枠 \(frame)・安全領域 \(safeArea)）")
        XCTAssertLessThanOrEqual(frame.maxY, safeArea.maxY + Self.edgeTolerance, "ドットの下が安全領域の外（枠 \(frame)・安全領域 \(safeArea)）")
        // 一番狭い iPhone の幅（375pt）にも収まる（今の端末の幅に依らない物差し）
        XCTAssertLessThanOrEqual(frame.width, Self.narrowestScreenWidth, "10 個のドットの幅 \(frame.width)pt が、375pt を越えた")
        // 横は中央・画面の上の段
        XCTAssertEqual(frame.midX, safeArea.midX, accuracy: Self.edgeTolerance, "ドットが横の中央にない（枠 \(frame)・安全領域 \(safeArea)）")
        XCTAssertLessThan(frame.maxY, safeArea.midY, "ドットが画面の上の段にない（枠 \(frame)・安全領域 \(safeArea)）")
        attachScreenshot(name: "10 枚の 1 枚目")

        // 最後の 10 枚目まで払う。開いたときに読むのは 1・2 枚目だけなので、3 枚目より先は「近づいてから読まれた」写真
        try log.append(checkPhoto(postID: postID, number: 1, safeArea: safeArea))
        for number in 2 ... 10 {
            app.swipeLeft()
            try waitForLabel(dots, "10 枚中 \(number) 枚目")
            try log.append(checkPhoto(postID: postID, number: number, safeArea: safeArea))
        }
        attachScreenshot(name: "10 枚の 10 枚目")
        attach(log, name: "ドットと写真の枠")
    }

    // MARK: - 12. 縦に離れて戻ると 1 枚目

    func testComingBackFromAnotherSkyShowsTheFirstPhotoAgain() throws {
        launch(start: "multi-3")
        let postID = Self.threePhotoPostID
        let safeArea = try readSafeArea()
        let dots = dotsElement(postID)
        XCTAssertTrue(dots.waitForExistence(timeout: 20), "3 枚の投稿にドットが出ない")

        // 2 枚目を見る
        app.swipeLeft()
        try waitForLabel(dots, "3 枚中 2 枚目")
        var log = try [checkPhoto(postID: postID, number: 2, safeArea: safeArea)]

        // 縦に、次の空（10 枚の投稿）へ行って、戻る
        app.swipeUp()
        try waitForCurrent(Self.tenPhotoPostID)
        app.swipeDown()
        try waitForCurrent(postID)

        // 1 枚目に戻っている（ドットだけでなく、画面に出ている写真でも見る）
        try waitForLabel(dots, "3 枚中 1 枚目")
        try log.append(checkPhoto(postID: postID, number: 1, safeArea: safeArea))
        attach(log, name: "写真の枠")
    }

    func testComingBackFromTwoSkiesAwayShowsTheFirstPhotoAgain() throws {
        launch(start: "multi-3")
        let postID = Self.threePhotoPostID
        let safeArea = try readSafeArea()
        let dots = dotsElement(postID)
        XCTAssertTrue(dots.waitForExistence(timeout: 20), "3 枚の投稿にドットが出ない")

        // 2 枚目を見る
        app.swipeLeft()
        try waitForLabel(dots, "3 枚中 2 枚目")

        // 縦に 2 つ先の空まで行って、2 つ戻る
        app.swipeUp()
        try waitForCurrent(Self.tenPhotoPostID)
        app.swipeUp()
        try waitForCurrent(Self.failingPhotoPostID)
        app.swipeDown()
        try waitForCurrent(Self.tenPhotoPostID)
        app.swipeDown()
        try waitForCurrent(postID)

        // 1 枚目に戻っている（ドットだけでなく、画面に出ている写真でも見る）
        try waitForLabel(dots, "3 枚中 1 枚目")
        let line = try checkPhoto(postID: postID, number: 1, safeArea: safeArea)
        attach([line], name: "写真の枠")
    }

    func testWeakVerticalDragThatReturnsKeepsTheSecondPhoto() throws {
        launch(start: "multi-3")
        let postID = Self.threePhotoPostID
        let safeArea = try readSafeArea()
        let dots = dotsElement(postID)
        XCTAssertTrue(dots.waitForExistence(timeout: 20), "3 枚の投稿にドットが出ない")

        // 2 枚目を見る
        app.swipeLeft()
        try waitForLabel(dots, "3 枚中 2 枚目")

        // 縦に少し引いて、止めてから離す（勢いが無いので、同じページへ戻る）。上へも下へも
        weakVerticalDrag(dy: -60)
        assertLabelStays(dots, "3 枚中 2 枚目")
        XCTAssertEqual(hud("current").label, postID, "弱く引いただけなのに、縦のページが変わった")
        weakVerticalDrag(dy: 60)
        assertLabelStays(dots, "3 枚中 2 枚目")
        XCTAssertEqual(hud("current").label, postID, "弱く引いただけなのに、縦のページが変わった")

        // 同じページに戻っただけなので、2 枚目のまま（画面に出ている写真でも見る）
        let line = try checkPhoto(postID: postID, number: 2, safeArea: safeArea)
        attach([line], name: "写真の枠")
    }

    // MARK: - 13. 複数枚のページで縦に払うと縦に進む

    func testVerticalSwipesOnMultiPhotoPagesMoveBetweenSkies() throws {
        launch(start: "multi-3", slowSeconds: "0")
        let threeDots = dotsElement(Self.threePhotoPostID)
        XCTAssertTrue(threeDots.waitForExistence(timeout: 20), "3 枚の投稿にドットが出ない")
        XCTAssertEqual(threeDots.label, "3 枚中 1 枚目")

        // 上へ払う → 次の空（10 枚の投稿）へ進む。横は動いていない
        app.swipeUp()
        try waitForCurrent(Self.tenPhotoPostID)
        let tenDots = dotsElement(Self.tenPhotoPostID)
        XCTAssertTrue(tenDots.waitForExistence(timeout: 20), "10 枚の投稿にドットが出ない")
        XCTAssertEqual(tenDots.label, "10 枚中 1 枚目", "縦に進んだ先の 10 枚の投稿が 1 枚目で出ていない")

        // 下へ払う → 3 枚の投稿へ戻る。もう 1 回下へ → 1 つ前の空（1 枚の投稿）へ
        app.swipeDown()
        try waitForCurrent(Self.threePhotoPostID)
        app.swipeDown()
        try waitForCurrent(Self.singlePhotoPostID)

        // 上へ払う → 3 枚の投稿へ進む
        app.swipeUp()
        try waitForCurrent(Self.threePhotoPostID)
    }

    // MARK: - 14. 複数枚のページの「やり直す」

    func testRetryOnMultiPhotoPageCanBeTapped() throws {
        launch(start: "multi-fail")
        let postID = Self.failingPhotoPostID
        let safeArea = try readSafeArea()
        let dots = dotsElement(postID)
        XCTAssertTrue(dots.waitForExistence(timeout: 20), "2 枚の投稿にドットが出ない")
        XCTAssertEqual(dots.label, "2 枚中 1 枚目")
        var log = try [checkPhoto(postID: postID, number: 1, safeArea: safeArea)]

        // 2 枚目へ。2 枚目は最初の 1 回だけ失敗する
        app.swipeLeft()
        try waitForLabel(dots, "2 枚中 2 枚目")
        let text = element("SkyGazeSlide.failureText.\(postID).2")
        let button = element("SkyGazeSlide.retryButton.\(postID).2")
        let photo = element("SkyGazeSlide.photo.\(postID).2")
        XCTAssertTrue(text.waitForExistence(timeout: 20), "2 枚目の失敗の文が出ない")
        XCTAssertEqual(text.label, "写真を読み込めませんでした")
        XCTAssertTrue(button.waitForExistence(timeout: 5), "2 枚目のやり直すボタンが出ない")
        XCTAssertFalse(photo.exists, "失敗なのに写真の要素がある: \(photo.debugDescription)")
        attachScreenshot(name: "2 枚の 2 枚目（読めなかった）")

        // 「やり直す」を押すと写真が出て、失敗の文とボタンが消える（幕とドットが押すのを邪魔していない）
        button.tap()
        try log.append(checkPhoto(postID: postID, number: 2, safeArea: safeArea))
        XCTAssertTrue(text.waitForNonExistence(timeout: 5), "写真が出たのに失敗の文が残っている")
        XCTAssertFalse(button.exists, "写真が出たのにやり直すボタンが残っている")
        // やり直しても、枚目は 2 枚目のまま
        XCTAssertEqual(dots.label, "2 枚中 2 枚目")
        attach(log, name: "写真の枠")
    }

    // MARK: - 写真の確かめ

    /// 複数枚の投稿の、渡した枚目の写真が画面に出ていて、切れていないことを確かめる
    ///
    /// ① 元の絵と同じ縦横比（誤差 1% まで） ② 安全領域の中に収まる ③ 幅か高さのどちらかが安全領域いっぱい。
    /// 画面の外のページ（横めくりが隠している）の写真は要素が無く、あっても ② で落ちるので、「その枚目が画面に出ている」も見ている。
    /// - Returns: 記録に残す 1 行
    private func checkPhoto(postID: String, number: Int, safeArea: CGRect) throws -> String {
        let name = "\(number) 枚目"
        let photo = element("SkyGazeSlide.photo.\(postID).\(number)")
        XCTAssertTrue(photo.waitForExistence(timeout: 20), "\(name): 写真が出ない")
        let frame = photo.frame
        let pixel = Self.photoPixelSizes[(number - 1) % Self.photoPixelSizes.count]

        // ① 元の絵と同じ縦横比
        let expectedAspect = pixel.width / pixel.height
        let actualAspect = frame.width / frame.height
        XCTAssertLessThanOrEqual(
            abs(actualAspect / expectedAspect - 1),
            Self.aspectTolerance,
            "\(name): 縦横比が元の絵と違う（元 \(expectedAspect)・画面 \(actualAspect)・枠 \(frame)）"
        )

        // ② 安全領域の中に収まる
        XCTAssertGreaterThanOrEqual(frame.minX, safeArea.minX - Self.edgeTolerance, "\(name): 左が安全領域の外（枠 \(frame)・安全領域 \(safeArea)）")
        XCTAssertLessThanOrEqual(frame.maxX, safeArea.maxX + Self.edgeTolerance, "\(name): 右が安全領域の外（枠 \(frame)・安全領域 \(safeArea)）")
        XCTAssertGreaterThanOrEqual(frame.minY, safeArea.minY - Self.edgeTolerance, "\(name): 上が安全領域の外（枠 \(frame)・安全領域 \(safeArea)）")
        XCTAssertLessThanOrEqual(frame.maxY, safeArea.maxY + Self.edgeTolerance, "\(name): 下が安全領域の外（枠 \(frame)・安全領域 \(safeArea)）")

        // ③ 幅か高さのどちらかが安全領域いっぱい（小さく縮めすぎていない）
        let fillsWidth = abs(frame.width - safeArea.width) <= Self.edgeTolerance
        let fillsHeight = abs(frame.height - safeArea.height) <= Self.edgeTolerance
        XCTAssertTrue(fillsWidth || fillsHeight, "\(name): 幅も高さも安全領域いっぱいでない（枠 \(frame)・安全領域 \(safeArea)）")
        return "\(postID) の \(name): 写真の枠 \(frame)"
    }

    // MARK: - 起動と読み取り

    /// 見本を起動し、計測が出るまで待つ（計測の文字は左下に出す）
    /// - Parameters:
    ///   - start: 最初に見せるページの名前
    ///   - slowSeconds: 遅いページの待つ秒数（nil なら見本の既定）
    private func launch(start: String, slowSeconds: String? = nil) {
        app = XCUIApplication()
        var arguments = ["UI_TESTING", Self.sampleArgument, Self.startArgument, start, Self.hudAtBottomArgument]
        if let slowSeconds {
            arguments += [Self.slowSecondsArgument, slowSeconds]
        }
        app.launchArguments = arguments
        app.launch()
        XCTAssertTrue(hud("current").waitForExistence(timeout: 30), "見本の画面が出ない（\(Self.sampleArgument) が効いていない）")
    }

    /// 識別子で要素を 1 つ探す（種類を問わない）
    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    /// 何枚目かのドットの要素
    private func dotsElement(_ postID: String) -> XCUIElement {
        element("SkyGazeSlide.photoDots.\(postID)")
    }

    /// 見本の計測の値の要素
    private func hud(_ key: String) -> XCUIElement {
        element("\(Self.hudPrefix)\(key)")
    }

    /// 今のページが、渡した投稿になるまで待つ
    private func waitForCurrent(_ postID: String, timeout: TimeInterval = 15) throws {
        let current = hud("current")
        let predicate = NSPredicate(format: "label == %@", postID)
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: current)
        let result = XCTWaiter().wait(for: [expectation], timeout: timeout)
        XCTAssertEqual(result, .completed, "今のページが \(postID) にならない（今: \(current.label)）")
    }

    /// 要素のラベルが、渡した文になるまで待つ
    private func waitForLabel(_ element: XCUIElement, _ label: String, timeout: TimeInterval = 10) throws {
        let predicate = NSPredicate(format: "label == %@", label)
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
        let result = XCTWaiter().wait(for: [expectation], timeout: timeout)
        XCTAssertEqual(result, .completed, "ラベルが「\(label)」にならない（今: \(element.label)）")
    }

    /// 要素のラベルが、しばらく待っても渡した文のまま変わらないことを確かめる（端で払っても動かない、を見る）
    private func assertLabelStays(_ element: XCUIElement, _ label: String, for seconds: TimeInterval = 2) {
        let predicate = NSPredicate(format: "label != %@", label)
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
        let result = XCTWaiter().wait(for: [expectation], timeout: seconds)
        // 「変わった」が満たされずに時間切れになるのが期待
        XCTAssertEqual(result, .timedOut, "ラベルが「\(label)」から変わった（今: \(element.label)）")
        XCTAssertEqual(element.label, label)
    }

    /// 縦に少し引いて、止めてから離す（止めてから離すと勢いが 0 になり、縦のページ送りは同じページへ戻る）
    ///
    /// 色の見本の UI テスト（SkyGazePagerUITests の「弱い払い」）と同じ引き方。引く向きの逆側から始める。
    /// - Parameter dy: 縦に引く量（pt。下が +）
    private func weakVerticalDrag(dy: CGFloat) {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: dy < 0 ? 0.68 : 0.35))
        let end = start.withOffset(CGVector(dx: 0, dy: dy))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.3)
    }

    /// 見本の計測から、安全領域の枠を読む（"x,y,幅,高さ"）
    private func readSafeArea() throws -> CGRect {
        let label = hud("safeArea").label
        let parsed = label.split(separator: ",").compactMap { Double($0) }
        // 4 つの数で読めなければ、試験を落とす（読めないまま比べると、何も確かめずに通ってしまうため）
        let numbers = try XCTUnwrap(parsed.count == 4 ? parsed : nil, "安全領域の計測が読めない: \(label)")
        let rect = CGRect(x: numbers[0], y: numbers[1], width: numbers[2], height: numbers[3])
        XCTAssertGreaterThan(rect.width, 0, "安全領域の幅が 0: \(label)")
        XCTAssertGreaterThan(rect.height, 0, "安全領域の高さが 0: \(label)")
        return rect
    }

    /// 記録を添付とログに残す（通っても落ちても）
    private func attach(_ lines: [String], name: String) {
        let text = lines.joined(separator: "\n")
        print("--- SkyGazePhotoPagesUITests \(self.name) の\(name) ---\n\(text)")
        let attachment = XCTAttachment(string: text)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// 今の画面の画像を添付に残す（ドットの見え方を、後で目で確かめるため）
    private func attachScreenshot(name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
