//
//  SkyGazeChromeUITests.swift ⭐️
//  SoramoyouUITests
//
//  「空を仰ぐ」の「空だけ表示」（写真・余白の 1 回押しで、重ね表示・上下の幕・ドットを消す）を確かめる UI テスト（sky-gaze 6.2）。
//  起動の引数 -SkyGazePhotoSample -SkyGazePhotoSampleOverlay で出る見本（通信しない描いた絵）を使う。
//  見本の計測の「空だけ」（SkyGazePhotoSample.chromeHidden。hidden／shown）が、本物のタブバーの代わりの目印。
//  重ね表示の見本の並びの最後には、写真の無いページ（1 巡した）が 1 枚ある（見本の計測の「今」は none になる）。
//
//  確かめること（要件 7.1〜7.3・tasks.md 6.2 の決定）:
//  1. 写真を押すと重ね表示のボタン（いいね）と撮った人の欄が押せなくなり（isHittable が false）、
//     前にボタンがあった所を押すと写真への 1 回押しになって戻る（件数は変わらない）。戻した後は押せる（isHittable が true）
//  2. 写真のまわりの余白を押しても切り替わる
//  3. いいね・コメント・お気に入り・撮った人の欄を押しても切り替わらない
//  4. 消したまま縦に払って次の投稿（夜）へ進んでも、消えたまま。夜のいいねは押せず、その枠の中に明るい画素が無い
//     （見えないことを画素で見る）。戻すと押せて、同じ所に明るい画素が在る（測りが効いている証拠）
//  5. 複数枚の投稿でドットも押せなくなる（isHittable が false）。消したまま横に払える。戻すとドットはまた押せる
//  6. ホームへ出て（バックグラウンド）戻ると、出ている
//  7. 写真の無いページ（1 巡した）に着くと出る。戻った後は出たまま
//  VoiceOver の間は消さない（要件 7.4）は、UI テストでは VoiceOver を動かせないので、単体の試験（SkyGazeChromeRuleTests）で見る。
//
//  「消えた」の測り方（2026-12-24 利用者の決定）: 消えた要素は木に残る（濃さ 0・指を受けない・読み上げから外す）ので、
//  「無い」ではなく「押せない」（isHittable）と「明るい画素が無い」で見る。ドットと上下の幕が見えないことは画素では見ず、
//  画面の写しを目で見た（pr3-logs/6-2-hidden-*.png）。
//
//  ⚠️ Emulator は要らない（見本は通信しない）。それでも起動は、同じフォルダの XCUIApplication.swift の版を通す。
//

// 画面の写しの画素を読むため（CGImage・CGContext）
import UIKit
import XCTest

final class SkyGazeChromeUITests: XCTestCase {
    var app: XCUIApplication!

    // MARK: - 定数（SkyGazePhotoSampleView.swift・SkyGazeOverlay.swift・SkyGazeSlideView.swift と同じ値）

    /// 見本を出す起動の引数
    private static let sampleArgument = "-SkyGazePhotoSample"
    /// 最初に見せるページを変える起動の引数
    private static let startArgument = "-SkyGazePhotoSampleStart"
    /// 重ね表示を重ねる起動の引数
    private static let overlayArgument = "-SkyGazePhotoSampleOverlay"
    /// 計測の識別子の頭
    private static let hudPrefix = "SkyGazePhotoSample."

    /// ほぼ真っ白な雲の写真の投稿の ID
    private static let whiteCloudPostID = "sample-white-cloud"
    /// ほぼ真っ黒な夜の写真の投稿の ID（投稿の並びの最後。この次が写真の無いページ）
    private static let nightPostID = "sample-night"
    /// 横長の写真の投稿の ID（写真の上下に余白がある）
    private static let landscapePostID = "sample-landscape"
    /// 3 枚の投稿の ID
    private static let threePhotoPostID = "sample-multi-3"
    /// 写真の無いページに居るときの計測の「今」
    private static let noPostLabel = "none"
    /// 「明るい画素」とみなす値（赤・緑・青のうち一番大きい値。0〜255）
    ///
    /// 先に実測して決めた（2026-12-24・F37CBCBC・夜の写真のいいねの枠 (346, 672, 44, 44)・3 回とも同じ）:
    /// 出ているとき 255（白いハート）・消したとき 15（夜の写真の地）。そのほぼ真ん中の 128 にした。
    private static let brightPixelThreshold = 128

    // MARK: - Setup

    override func setUpWithError() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    override func tearDownWithError() throws {
        app = nil
    }

    // MARK: - 1. 写真を押すと消えて押せなくなり、もう一度で戻る

    func testTappingThePhotoHidesTheOverlayAndItCannotBeTapped() throws {
        launch(start: "white-cloud")
        let postID = Self.whiteCloudPostID
        try waitForPhoto(postID)
        let like = element(likeID(postID))
        XCTAssertTrue(like.waitForExistence(timeout: 10), "いいねのボタンが出ない")
        try waitForChrome("shown")
        let likeFrame = like.frame

        // 写真の真ん中を押す → 消える
        tapScreen(at: screenCenter())
        try waitForChrome("hidden")
        let author = element(authorID(postID))
        try waitForHittable(like, false, name: "いいねのボタン")
        try waitForHittable(author, false, name: "撮った人の欄")
        attachScreenshot(name: "空だけ表示（白い雲）")

        // 前にいいねのボタンがあった所を押す → ボタンは押されず、写真への 1 回押しになって戻る
        tapScreen(at: CGPoint(x: likeFrame.midX, y: likeFrame.midY))
        try waitForChrome("shown")
        try waitForHittable(like, true, name: "いいねのボタン")
        try waitForHittable(author, true, name: "撮った人の欄")
        XCTAssertEqual(like.label, "いいね、128 件", "空だけ表示の間に、見えないいいねのボタンが押された")
    }

    // MARK: - 2. 余白を押しても切り替わる

    func testTappingTheMarginAroundThePhotoToggles() throws {
        launch(start: "landscape")
        let postID = Self.landscapePostID
        try waitForPhoto(postID)
        let photoFrame = element("SkyGazeSlide.photo.\(postID)").frame
        try waitForChrome("shown")

        // 写真の下の余白（重ね表示のボタンと撮った人の欄より上）を押す
        let margin = CGPoint(x: photoFrame.midX, y: photoFrame.maxY + 40)
        tapScreen(at: margin)
        try waitForChrome("hidden")
        tapScreen(at: margin)
        try waitForChrome("shown")
    }

    // MARK: - 3. ボタンと撮った人の欄は切り替えない

    func testTappingOverlayControlsDoesNotToggle() throws {
        launch(start: "white-cloud")
        let postID = Self.whiteCloudPostID
        try waitForPhoto(postID)
        try waitForChrome("shown")

        let like = element(likeID(postID))
        XCTAssertTrue(like.waitForExistence(timeout: 10), "いいねのボタンが出ない")
        like.tap()
        try waitForLabel(like, "いいね、129 件")
        assertChromeStays("shown", after: "いいね")

        element(commentID(postID)).tap()
        assertChromeStays("shown", after: "コメント")

        let favorite = element(favoriteID(postID))
        favorite.tap()
        try waitForLabel(favorite, "お気に入りから外す")
        assertChromeStays("shown", after: "お気に入り")

        element(authorID(postID)).tap()
        assertChromeStays("shown", after: "撮った人の欄")
    }

    // MARK: - 4. 消したまま次の投稿へ

    func testStaysHiddenWhenSwipingToTheNextSky() throws {
        launch(start: "white-cloud")
        try waitForPhoto(Self.whiteCloudPostID)
        try waitForChrome("shown")

        tapScreen(at: screenCenter())
        try waitForChrome("hidden")

        app.swipeUp()
        try waitForCurrent(Self.nightPostID)
        try waitForPhoto(Self.nightPostID)
        // 次の投稿でも消えたまま（目印も、重ね表示の要素も）
        assertChromeStays("hidden", after: "次の投稿へ進んだ")
        let nightLike = element(likeID(Self.nightPostID))
        try waitForHittable(nightLike, false, name: "夜のいいねのボタン")
        // 見えないことを画素で見る: 夜の写真の上の、いいねの枠の中に明るい画素が無い
        let hiddenBrightness = try brightestValue(in: nightLike.frame)
        XCTAssertLessThan(
            hiddenBrightness,
            Self.brightPixelThreshold,
            "次の投稿で、重ね表示が見えている（いいねの枠の中の一番明るい画素 \(hiddenBrightness)）"
        )
        attachScreenshot(name: "空だけ表示のまま次の投稿（夜）")

        // 戻すと押せて、同じ所に明るい画素が在る（上の測りが、見えているものを見分けられる証拠）
        tapScreen(at: screenCenter())
        try waitForChrome("shown")
        try waitForHittable(nightLike, true, name: "夜のいいねのボタン")
        let shownBrightness = try brightestValue(in: nightLike.frame)
        XCTAssertGreaterThanOrEqual(
            shownBrightness,
            Self.brightPixelThreshold,
            "戻したのに、いいねの枠の中に明るい画素が無い（一番明るい画素 \(shownBrightness)）"
        )
    }

    // MARK: - 5. 複数枚の投稿ではドットも消え、消したまま横に払える

    func testDotsHideOnMultiPhotoPostsAndSidewaysSwipesStillWork() throws {
        launch(start: "multi-3")
        let postID = Self.threePhotoPostID
        let dots = element("SkyGazeSlide.photoDots.\(postID)")
        XCTAssertTrue(dots.waitForExistence(timeout: 20), "3 枚の投稿にドットが出ない")
        XCTAssertEqual(dots.label, "3 枚中 1 枚目")
        try waitForChrome("shown")

        tapScreen(at: screenCenter())
        try waitForChrome("hidden")
        try waitForHittable(dots, false, name: "ドット")

        // 消したまま横に払う → 2 枚目の写真が画面に出る（縦のページは動かない）
        app.swipeLeft()
        let second = element("SkyGazeSlide.photo.\(postID).2")
        XCTAssertTrue(second.waitForExistence(timeout: 20), "2 枚目の写真が出ない")
        try waitForOnScreen(second, name: "2 枚目の写真")
        XCTAssertEqual(hud("current").label, postID, "横に払ったのに、縦のページが動いた")
        assertChromeStays("hidden", after: "横に払った")

        // 戻すと、ドットは 2 枚目を指している
        tapScreen(at: screenCenter())
        try waitForChrome("shown")
        try waitForHittable(dots, true, name: "ドット")
        try waitForLabel(dots, "3 枚中 2 枚目")
    }

    // MARK: - 6. ホームへ出て戻ると出ている

    func testGoingHomeAndComingBackShowsTheOverlayAgain() throws {
        launch(start: "white-cloud")
        try waitForPhoto(Self.whiteCloudPostID)
        try waitForChrome("shown")

        tapScreen(at: screenCenter())
        try waitForChrome("hidden")

        // ホームへ出る（バックグラウンド）→ 戻る
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(app.wait(for: .runningBackground, timeout: 10), "アプリがバックグラウンドへ入らない")
        app.activate()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10), "アプリが前に戻らない")

        try waitForChrome("shown")
        XCTAssertTrue(element(likeID(Self.whiteCloudPostID)).waitForExistence(timeout: 5), "戻ったのに、いいねのボタンが出ない")
    }

    // MARK: - 7. 写真の無いページに着くと出る

    func testArrivingAtAPageWithoutAPhotoShowsTheOverlayAgain() throws {
        launch(start: "night")
        try waitForPhoto(Self.nightPostID)
        try waitForChrome("shown")

        tapScreen(at: screenCenter())
        try waitForChrome("hidden")

        // 次は写真の無いページ（1 巡した）→ 出る
        app.swipeUp()
        try waitForCurrent(Self.noPostLabel)
        try waitForChrome("shown")

        // 夜の投稿へ戻っても、出たまま（自分から消えない）
        app.swipeDown()
        try waitForCurrent(Self.nightPostID)
        assertChromeStays("shown", after: "写真の無いページから戻った")
        XCTAssertTrue(element(likeID(Self.nightPostID)).waitForExistence(timeout: 5), "戻ったのに、いいねのボタンが出ない")
    }

    // MARK: - 識別子（SkyGazeOverlay.swift と同じ形）

    private func likeID(_ postID: String) -> String {
        "SkyGazeOverlay.likeButton.\(postID)"
    }

    private func commentID(_ postID: String) -> String {
        "SkyGazeOverlay.commentButton.\(postID)"
    }

    private func favoriteID(_ postID: String) -> String {
        "SkyGazeOverlay.favoriteButton.\(postID)"
    }

    private func authorID(_ postID: String) -> String {
        "SkyGazeOverlay.author.\(postID)"
    }

    // MARK: - 起動と読み取り

    /// 見本を重ね表示つきで起動し、計測が出るまで待つ（計測の文字は左上のまま。左下は重ね表示が使うため）
    private func launch(start: String) {
        app = XCUIApplication()
        app.launchArguments = ["UI_TESTING", Self.sampleArgument, Self.startArgument, start, Self.overlayArgument]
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

    /// 写真（1 枚の投稿の識別子）が出るまで待つ
    private func waitForPhoto(_ postID: String) throws {
        XCTAssertTrue(element("SkyGazeSlide.photo.\(postID)").waitForExistence(timeout: 20), "\(postID) の写真が出ない")
    }

    /// 計測の「空だけ」が、渡した値（hidden／shown）になるまで待つ
    private func waitForChrome(_ value: String, timeout: TimeInterval = 10) throws {
        try waitForLabel(hud("chromeHidden"), value, timeout: timeout)
    }

    /// 計測の「空だけ」が、しばらく待っても渡した値のまま変わらないことを確かめる
    private func assertChromeStays(_ value: String, after action: String, for seconds: TimeInterval = 2) {
        let marker = hud("chromeHidden")
        let predicate = NSPredicate(format: "label != %@", value)
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: marker)
        let result = XCTWaiter().wait(for: [expectation], timeout: seconds)
        // 「変わった」が満たされずに時間切れになるのが期待
        XCTAssertEqual(result, .timedOut, "\(action)の後に、空だけ表示が「\(value)」から変わった（今: \(marker.label)）")
        XCTAssertEqual(marker.label, value, "\(action)の後の空だけ表示")
    }

    /// 今のページが、渡した値（投稿の ID か none）になるまで待つ
    private func waitForCurrent(_ label: String, timeout: TimeInterval = 15) throws {
        try waitForLabel(hud("current"), label, timeout: timeout)
    }

    /// 要素のラベルが、渡した文になるまで待つ
    private func waitForLabel(_ element: XCUIElement, _ label: String, timeout: TimeInterval = 10) throws {
        let predicate = NSPredicate(format: "label == %@", label)
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
        let result = XCTWaiter().wait(for: [expectation], timeout: timeout)
        XCTAssertEqual(result, .completed, "ラベルが「\(label)」にならない（今: \(element.label)）")
    }

    /// 要素の枠の真ん中が、画面の中に入るまで待つ（横めくりの隣のページは、画面の外に要素が残ることがあるため）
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

    /// 要素が押せる・押せない（isHittable）になるまで待つ
    /// - Parameters:
    ///   - element: 見る要素（空だけ表示で消えても、木には残る）
    ///   - expected: 待つ値（消えている間は false・出ている間は true）
    ///   - name: 落ちたときの文に入れる名前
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

    /// 今の画面の写しの、渡した枠（点）の中の一番明るい画素の値（赤・緑・青のうち一番大きい値。0〜255）
    ///
    /// 写しは画素なので、点の枠に倍率（写しの幅 ÷ 画面の幅）を掛けて切り出す。
    private func brightestValue(in rect: CGRect) throws -> Int {
        let image = try XCTUnwrap(XCUIScreen.main.screenshot().image.cgImage, "画面の写しが取れない")
        let scale = CGFloat(image.width) / app.frame.width
        let pixelRect = CGRect(
            x: rect.minX * scale,
            y: rect.minY * scale,
            width: rect.width * scale,
            height: rect.height * scale
        ).integral
        let cropped = try XCTUnwrap(image.cropping(to: pixelRect), "画面の写しを枠 \(rect) で切り出せない")
        let width = cropped.width
        let height = cropped.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let context = try XCTUnwrap(
            CGContext(
                data: &pixels,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ),
            "画素を読む入れ物が作れない"
        )
        context.draw(cropped, in: CGRect(x: 0, y: 0, width: width, height: height))
        var brightest = 0
        for index in stride(from: 0, to: pixels.count, by: 4) {
            brightest = max(brightest, Int(pixels[index]), Int(pixels[index + 1]), Int(pixels[index + 2]))
        }
        return brightest
    }

    /// 画面の真ん中（写真の上。重ね表示のボタンと撮った人の欄は下の端の近くにある）
    private func screenCenter() -> CGPoint {
        CGPoint(x: app.frame.midX, y: app.frame.midY)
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
