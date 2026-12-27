//
//  SkyGazeOverlayUITests.swift ⭐️
//  SoramoyouUITests
//
//  「空を仰ぐ」の重ね表示（撮った人・札・いいね・コメント・お気に入り）を確かめる UI テスト（sky-gaze 6.1）。
//  起動の引数 -SkyGazePhotoSample で出る見本（SkyGazePhotoSampleView）に、-SkyGazePhotoSampleOverlay を足して、
//  本番の重ね表示（SkyGazeOverlay）を 1 枚の中身の上に重ねる。見本は通信しない（描いた絵・見本の撮った人・見本の中だけのいいね）。
//  5.2・5.3 の UI テスト（SkyGazePhotoUITests・SkyGazePhotoPagesUITests）には触らない（あちらは重ね表示の引数を付けない）。
//
//  確かめること:
//  1. ほぼ真っ白な雲の写真と、ほぼ真っ黒な夜の写真の上に重ね表示を出し、画面の写しを添付に残す（利用者が目で読めるかを見る。要件 6.7）。
//     読み上げの名前（「いいね、128 件」など）・場所の札（都道府県と市区町村だけ。目印の名前は出ない）も見る
//  2. いいね・コメント・お気に入り・撮った人の欄が、44pt 四方以上で、安全領域の中にあり、互いに重ならない（要件 6.8・13.2）
//  3. 重ね表示が出ていても、重ね表示の上（何も描いていない所・札）から始めた縦の払いで次のページへ進める（指を奪わない）
//  4. 2 枚以上の投稿で、重ね表示の上（札・何も描いていない所）から始めた横の払いで、横めくりが次の写真へ進む（指を奪わない）
//
//  払いは、重ね表示の要素の枠の上から始める（`app.swipeUp()` は画面の真ん中から始まるので、重ね表示が指を奪っても緑のままになるため）。
//
//  ⚠️ Emulator は要らない（見本は通信しない）。それでも起動は、同じフォルダの XCUIApplication.swift の版を通す
//     （通さないと本番の Firebase につながる。scripts/check-uitests-launch-guard.sh が見張る）。
//

import XCTest

final class SkyGazeOverlayUITests: XCTestCase {
    var app: XCUIApplication!

    // MARK: - 定数（SkyGazePhotoSampleView.swift・SkyGazeOverlay.swift と同じ値）

    /// 見本を出す起動の引数
    private static let sampleArgument = "-SkyGazePhotoSample"
    /// 最初に見せるページを変える起動の引数
    private static let startArgument = "-SkyGazePhotoSampleStart"
    /// 重ね表示を重ねる起動の引数
    private static let overlayArgument = "-SkyGazePhotoSampleOverlay"
    /// 計測の識別子の頭
    private static let hudPrefix = "SkyGazePhotoSample."

    /// ほぼ真っ白な雲の写真の投稿の ID（並びの最後から 2 つ目）
    private static let whiteCloudPostID = "sample-white-cloud"
    /// ほぼ真っ黒な夜の写真の投稿の ID（並びの最後。白い雲の次）
    private static let nightPostID = "sample-night"
    /// 3 枚の投稿の ID
    private static let threePhotoPostID = "sample-multi-3"

    /// 見本の撮った人の欄の読み上げの名前
    private static let authorLabel = "投稿者 見本のユーザー のプロフィールを開く"
    /// 見本の場所に入れた目印の名前（画面のどこにも出てはいけない）
    private static let sampleLandmark = "見本の目印"

    /// 押せる範囲の最小（pt。要件 13.2）
    private static let minTapSize: CGFloat = 44
    /// 枠の位置の許す誤差（pt。画面の座標の丸めの分）
    private static let edgeTolerance: CGFloat = 1.0
    /// 重なりとみなさない、交わりの面積（pt²。枠の丸めで接しただけのものを重なりと数えない）
    private static let overlapAreaTolerance: CGFloat = 1.0

    // MARK: - Setup

    override func setUpWithError() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    override func tearDownWithError() throws {
        app = nil
    }

    // MARK: - 1. 白い雲と夜の写真の上で読めるか（画像で残す）

    func testOverlayOnWhiteCloudAndNightPhotosIsCapturedForReading() throws {
        launch(start: "white-cloud")

        // 白い雲の写真
        try waitForPhoto(Self.whiteCloudPostID)
        try checkOverlayTexts(postID: Self.whiteCloudPostID, place: "東京都 渋谷区", timeOfDay: "昼", skyType: "曇り")
        attachScreenshot(name: "白い雲の写真の上の重ね表示")

        // 次の空（夜の写真）へ
        app.swipeUp()
        try waitForCurrent(Self.nightPostID)
        try waitForPhoto(Self.nightPostID)
        try checkOverlayTexts(postID: Self.nightPostID, place: "北海道 札幌市", timeOfDay: "夜", skyType: "晴れ")
        attachScreenshot(name: "夜の写真の上の重ね表示")

        // 目印の名前は、画面のどこにも出ていない（要件 6.6）
        let landmark = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", Self.sampleLandmark))
        XCTAssertEqual(landmark.count, 0, "目印の名前が画面に出ている")
    }

    // MARK: - 2. 44pt 四方以上・安全領域の中・重ならない

    func testOverlayControlsAreLargeEnoughInsideTheSafeAreaAndDoNotOverlap() throws {
        launch(start: "white-cloud")
        let postID = Self.whiteCloudPostID
        try waitForPhoto(postID)
        let safeArea = try readSafeArea()
        var log = ["安全領域 \(safeArea)"]

        let controls: [(name: String, element: XCUIElement)] = [
            ("いいね", element(likeID(postID))),
            ("コメント", element(commentID(postID))),
            ("お気に入り", element(favoriteID(postID))),
            ("撮った人", element(authorID(postID))),
        ]
        var frames: [(name: String, frame: CGRect)] = []
        for control in controls {
            XCTAssertTrue(control.element.waitForExistence(timeout: 10), "\(control.name) が出ない")
            let frame = control.element.frame
            log.append("\(control.name): 枠 \(frame)")
            frames.append((control.name, frame))

            // 44pt 四方以上
            XCTAssertGreaterThanOrEqual(frame.width, Self.minTapSize, "\(control.name) の幅が 44pt 未満: \(frame)")
            XCTAssertGreaterThanOrEqual(frame.height, Self.minTapSize, "\(control.name) の高さが 44pt 未満: \(frame)")

            // 安全領域の中（タブバー・ノッチ・ホームバーに重ねない）
            assertInside(frame, safeArea, name: control.name)
        }

        // 札も安全領域の中
        for kind in ["timeOfDay", "skyType", "place"] {
            let tag = element(tagID(postID, kind: kind))
            XCTAssertTrue(tag.waitForExistence(timeout: 5), "札 \(kind) が出ない")
            log.append("札 \(kind): 枠 \(tag.frame)")
            assertInside(tag.frame, safeArea, name: "札 \(kind)")
            frames.append(("札 \(kind)", tag.frame))
        }

        // 互いに重ならない（札どうしは横に並ぶので比べない。ボタン・撮った人の欄と札は比べる）
        for i in frames.indices {
            for j in frames.indices where j > i {
                let a = frames[i]
                let b = frames[j]
                if a.name.hasPrefix("札"), b.name.hasPrefix("札") { continue }
                let intersection = a.frame.intersection(b.frame)
                let area = intersection.isNull ? 0 : intersection.width * intersection.height
                XCTAssertLessThanOrEqual(area, Self.overlapAreaTolerance, "\(a.name) と \(b.name) が重なっている（\(a.frame)・\(b.frame)）")
            }
        }
        attach(log, name: "重ね表示の枠")
        attachScreenshot(name: "重ね表示の置き場所")

        // いいねを押すと、出ているページのボタンが描き直される（見本の中の状態が変わる → ページ送りの更新で作り直す）。
        // 名前は件数だけが変わり、付いているときだけ「選択済み」の印が付く
        let like = element(likeID(postID))
        XCTAssertFalse(like.isSelected, "付けていないのに、いいねが選択済みになっている")
        like.tap()
        try waitForLabel(like, "いいね、129 件")
        XCTAssertTrue(like.isSelected, "いいねを付けたのに、選択済みの印が無い")
    }

    // MARK: - 3. 重ね表示の上から縦に払える

    /// 縦のページ送りの pan は、ページの入れ物の先祖のスクロールにある。重ね表示が SwiftUI の文字で指を取っても縦は進む見込みなので、
    /// この試験が守るのは主に「重ね表示の中に縦のスクロール（文字が最大のときの左下の欄）を置いても、払いを食わない」こと。
    /// 払いは上向きだけにする（下の端の近くから下へ払うと、終点が画面の外へ出るため）。
    func testVerticalSwipesStartingOnTheOverlayMoveBetweenSkies() throws {
        launch(start: "white-cloud")
        try waitForPhoto(Self.whiteCloudPostID)

        // 1. 撮った人の欄の少し上（重ね表示の中の、何も描いていない所）から上へ払う → 次の空（夜）
        let author = element(authorID(Self.whiteCloudPostID))
        XCTAssertTrue(author.waitForExistence(timeout: 10), "白い雲の写真の撮った人の欄が出ない")
        let aboveAuthor = CGPoint(x: author.frame.midX, y: author.frame.minY - 40)
        drag(from: aboveAuthor, by: upwardOffset(from: aboveAuthor))
        try waitForCurrent(Self.nightPostID)

        // 白い雲へ戻る（画面の真ん中から。ここは重ね表示を通らない払い）
        app.swipeDown()
        try waitForCurrent(Self.whiteCloudPostID)

        // 2. 札（指を受けない）の上から上へ払う → 次の空（夜）
        let placeTag = element(tagID(Self.whiteCloudPostID, kind: "place"))
        XCTAssertTrue(placeTag.waitForExistence(timeout: 10), "場所の札が出ない")
        let onTag = center(of: placeTag.frame)
        drag(from: onTag, by: upwardOffset(from: onTag))
        try waitForCurrent(Self.nightPostID)
    }

    // MARK: - 4. 2 枚以上の投稿で、重ね表示の上から横に払える

    func testHorizontalSwipeStartingOnTheOverlayTurnsThePhoto() throws {
        launch(start: "multi-3")
        let postID = Self.threePhotoPostID
        let dots = element("SkyGazeSlide.photoDots.\(postID)")
        XCTAssertTrue(dots.waitForExistence(timeout: 20), "3 枚の投稿にドットが出ない")
        XCTAssertEqual(dots.label, "3 枚中 1 枚目")

        // 1. 場所の札（指を受けない）の上から左へ払う → 2 枚目
        let placeTag = element(tagID(postID, kind: "place"))
        XCTAssertTrue(placeTag.waitForExistence(timeout: 10), "3 枚の投稿の場所の札が出ない")
        let onTag = center(of: placeTag.frame)
        drag(from: onTag, by: leftwardOffset(from: onTag))
        try waitForLabel(dots, "3 枚中 2 枚目")

        // 2. 重ね表示の中の、何も描いていない所（撮った人の欄の上・右の列の少し左）から左へ払う → 3 枚目
        //    （ここは allowsHitTesting を明示していない所。空いている所に contentShape や下地を敷くと、横めくりへ届かなくなる見込み）
        let author = element(authorID(postID))
        let like = element(likeID(postID))
        XCTAssertTrue(author.waitForExistence(timeout: 10), "3 枚の投稿の撮った人の欄が出ない")
        XCTAssertTrue(like.waitForExistence(timeout: 10), "3 枚の投稿のいいねのボタンが出ない")
        let emptySpot = CGPoint(x: like.frame.minX - 30, y: author.frame.minY - 40)
        drag(from: emptySpot, by: leftwardOffset(from: emptySpot))
        try waitForLabel(dots, "3 枚中 3 枚目")

        // 横の払いで、縦のページは動いていない
        XCTAssertEqual(hud("current").label, postID, "横に払ったのに、縦のページが動いた")
        attachScreenshot(name: "3 枚の投稿の 3 枚目と重ね表示")
    }

    // MARK: - 確かめ

    /// 重ね表示の読み上げの名前と札の文字を確かめる
    private func checkOverlayTexts(postID: String, place: String, timeOfDay: String, skyType: String) throws {
        let like = element(likeID(postID))
        XCTAssertTrue(like.waitForExistence(timeout: 10), "いいねのボタンが出ない")
        XCTAssertEqual(like.label, "いいね、128 件")
        XCTAssertEqual(element(commentID(postID)).label, "コメント、3 件")
        XCTAssertEqual(element(favoriteID(postID)).label, "お気に入りに追加")
        XCTAssertEqual(element(authorID(postID)).label, Self.authorLabel)
        XCTAssertEqual(element(tagID(postID, kind: "timeOfDay")).label, timeOfDay)
        XCTAssertEqual(element(tagID(postID, kind: "skyType")).label, skyType)
        XCTAssertEqual(element(tagID(postID, kind: "place")).label, place)
    }

    /// 枠が安全領域の中に収まることを確かめる
    private func assertInside(_ frame: CGRect, _ safeArea: CGRect, name: String) {
        XCTAssertGreaterThanOrEqual(frame.minX, safeArea.minX - Self.edgeTolerance, "\(name): 左が安全領域の外（枠 \(frame)・安全領域 \(safeArea)）")
        XCTAssertLessThanOrEqual(frame.maxX, safeArea.maxX + Self.edgeTolerance, "\(name): 右が安全領域の外（枠 \(frame)・安全領域 \(safeArea)）")
        XCTAssertGreaterThanOrEqual(frame.minY, safeArea.minY - Self.edgeTolerance, "\(name): 上が安全領域の外（枠 \(frame)・安全領域 \(safeArea)）")
        XCTAssertLessThanOrEqual(frame.maxY, safeArea.maxY + Self.edgeTolerance, "\(name): 下が安全領域の外（枠 \(frame)・安全領域 \(safeArea)）")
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

    private func tagID(_ postID: String, kind: String) -> String {
        "SkyGazeOverlay.tag.\(kind).\(postID)"
    }

    // MARK: - VoiceOver の入れ物（6.6・要件 13.1）

    /// 重ね表示の見本では、開いた直後の今のページに、VoiceOver の「次の空」「前の空」の入れ物が付いている（取り付けの見張り）
    ///
    /// 入れ物の識別子は "SkyGazeVoiceOver.page.<投稿の ID>"（SkyGazeVoiceOver.swift と同じ値）。要素の種類は決めつけない。
    /// 操作の中身（名前・選んだときの動き）は単体の試験（SkyGazeVoiceOverPagingTests）が見る。
    func testCurrentPageHasTheVoiceOverContainer() throws {
        launch(start: "landscape")
        try waitForPhoto("sample-landscape")
        XCTAssertTrue(
            element("SkyGazeVoiceOver.page.sample-landscape").waitForExistence(timeout: 10),
            "重ね表示の見本の今のページに、VoiceOver の入れ物（SkyGazeVoiceOver.page.sample-landscape）が無い"
        )
    }

    // MARK: - 起動と読み取り

    /// 見本を重ね表示つきで起動し、計測が出るまで待つ（計測の文字は左上のまま。左下は重ね表示が使うため）
    /// - Parameter start: 最初に見せるページの名前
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

    /// 枠の真ん中の点（画面の座標）
    private func center(of frame: CGRect) -> CGPoint {
        CGPoint(x: frame.midX, y: frame.midY)
    }

    /// 上へ払う量（最大 400pt。画面の上の端より 10pt 内側で止める）
    private func upwardOffset(from point: CGPoint) -> CGVector {
        CGVector(dx: 0, dy: -min(400, point.y - 10))
    }

    /// 左へ払う量（最大 200pt。画面の左の端より 10pt 内側で止める）
    private func leftwardOffset(from point: CGPoint) -> CGVector {
        CGVector(dx: -min(200, point.x - 10), dy: 0)
    }

    /// 画面の座標の点から、速く払う（指を置いてすぐ動かし、止めずに離す）
    /// - Parameters:
    ///   - point: 払い始める点（画面の座標）
    ///   - offset: 払う向きと長さ（pt）
    private func drag(from point: CGPoint, by offset: CGVector) {
        let origin = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
        let start = origin.withOffset(CGVector(dx: point.x, dy: point.y))
        let end = start.withOffset(offset)
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .fast, thenHoldForDuration: 0)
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
        print("--- SkyGazeOverlayUITests \(self.name) の\(name) ---\n\(text)")
        let attachment = XCTAttachment(string: text)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// 今の画面の画像を添付に残す（文字が読めるかを、後で目で確かめるため）
    private func attachScreenshot(name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
