//
//  SkyGazePhotoUITests.swift ⭐️
//  SoramoyouUITests
//
//  「空を仰ぐ」の 1 枚の中身（写真と余白）を、通信しない「描いた絵」の見本で確かめる UI テスト（sky-gaze 5.2）。
//  起動の引数 -SkyGazePhotoSample で ContentView の代わりに見本（SkyGazePhotoSampleView）を出す。
//  色の見本（-SkyGazePreview）とその UI テスト（SkyGazePagerUITests）とは別の画面で、あちらには触らない。
//
//  確かめること:
//  6. 横長・縦長・正方形・パノラマ（と、上下の端を確かめるための縦のパノラマ）のどれも切れない。写真の要素の枠が
//     ① 元の絵と同じ縦横比（誤差 1% まで） ② 安全領域の中に収まる ③ 幅か高さのどちらかが安全領域いっぱい
//     安全領域の枠は、見本の計測（SkyGazePhotoSample.safeArea）を物差しにする（写真の側の計算とは別の道で測った値）
//  7. 失敗のページ: 文とボタンが出る → そのまま縦に払って次へ進める → 戻って「やり直す」を押すと写真が出る
//  8. 遅いページ: 読み込みを止めている間にくるくるが出て、読めたら消える。
//     すぐ読める絵では、くるくるが一度も出ない（見本の計測が、くるくるが画面に出た回数をページごとに数えている）
//     0.5 秒そのものを時刻で測る試験は書かない（負荷で揺れるため）
//
//  ⚠️ Emulator は要らない（見本は通信しない）。それでも起動は、同じフォルダの XCUIApplication.swift の版を通す
//     （通さないと本番の Firebase につながる。scripts/check-uitests-launch-guard.sh が見張る）。
//

import XCTest

final class SkyGazePhotoUITests: XCTestCase {
    var app: XCUIApplication!

    // MARK: - 定数（SkyGazePhotoSampleView.swift・SkyGazeSlideView.swift と同じ値）

    /// 見本を出す起動の引数
    private static let sampleArgument = "-SkyGazePhotoSample"
    /// 最初に見せるページを変える起動の引数
    private static let startArgument = "-SkyGazePhotoSampleStart"
    /// 遅いページの待つ秒数を変える起動の引数
    private static let slowSecondsArgument = "-SkyGazePhotoSampleSlowSeconds"
    /// 計測の識別子の頭
    private static let hudPrefix = "SkyGazePhotoSample."

    /// 描いた絵（ページの名前・投稿の ID・ピクセルの大きさ）。並びの順
    private static let shapes: [(name: String, postID: String, width: CGFloat, height: CGFloat)] = [
        ("横長", "sample-landscape", 3000, 2000),
        ("縦長", "sample-portrait", 2000, 3000),
        ("正方形", "sample-square", 2000, 2000),
        ("パノラマ", "sample-panorama", 6000, 1200),
        // 縦のパノラマは、iPhone の縦向きで高さが決まる唯一の形（ほかは幅で決まり、安全領域の上下の端まで届かない）。
        // これが無いと、写真が安全領域の上下を無視しても ② が通ってしまう
        ("縦のパノラマ", "sample-vertical-panorama", 1200, 6000),
    ]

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

    // MARK: - 6. どの形も切れない

    func testPhotosAreNotCroppedAndStayInsideTheSafeArea() throws {
        launch(start: "landscape")
        let safeArea = try readSafeArea()
        var log = ["安全領域 \(safeArea)"]

        for (index, shape) in Self.shapes.enumerated() {
            if index > 0 {
                // 次の形へ 1 枚進む
                app.swipeUp()
                try waitForCurrent(shape.postID)
            }
            let photo = element("SkyGazeSlide.photo.\(shape.postID)")
            XCTAssertTrue(photo.waitForExistence(timeout: 20), "\(shape.name): 写真が出ない")
            let frame = photo.frame
            log.append("\(shape.name): 写真の枠 \(frame)")

            // ① 元の絵と同じ縦横比（誤差 1% まで）
            let expectedAspect = shape.width / shape.height
            let actualAspect = frame.width / frame.height
            XCTAssertLessThanOrEqual(
                abs(actualAspect / expectedAspect - 1),
                Self.aspectTolerance,
                "\(shape.name): 縦横比が元の絵と違う（元 \(expectedAspect)・画面 \(actualAspect)・枠 \(frame)）"
            )

            // ② 安全領域の中に収まる
            XCTAssertGreaterThanOrEqual(frame.minX, safeArea.minX - Self.edgeTolerance, "\(shape.name): 左が安全領域の外（枠 \(frame)・安全領域 \(safeArea)）")
            XCTAssertLessThanOrEqual(frame.maxX, safeArea.maxX + Self.edgeTolerance, "\(shape.name): 右が安全領域の外（枠 \(frame)・安全領域 \(safeArea)）")
            XCTAssertGreaterThanOrEqual(frame.minY, safeArea.minY - Self.edgeTolerance, "\(shape.name): 上が安全領域の外（枠 \(frame)・安全領域 \(safeArea)）")
            XCTAssertLessThanOrEqual(frame.maxY, safeArea.maxY + Self.edgeTolerance, "\(shape.name): 下が安全領域の外（枠 \(frame)・安全領域 \(safeArea)）")

            // ③ 幅か高さのどちらかが安全領域いっぱい（小さく縮めすぎていない）
            let fillsWidth = abs(frame.width - safeArea.width) <= Self.edgeTolerance
            let fillsHeight = abs(frame.height - safeArea.height) <= Self.edgeTolerance
            XCTAssertTrue(fillsWidth || fillsHeight, "\(shape.name): 幅も高さも安全領域いっぱいでない（枠 \(frame)・安全領域 \(safeArea)）")
        }
        attach(log, name: "写真の枠")
    }

    // MARK: - 7. 失敗のページ

    func testFailedPhotoShowsRetryAndDoesNotBlockSwipes() throws {
        launch(start: "fail-once")
        let postID = "sample-fail-once"
        let text = element("SkyGazeSlide.failureText.\(postID)")
        let button = element("SkyGazeSlide.retryButton.\(postID)")
        let photo = element("SkyGazeSlide.photo.\(postID)")

        // 文とボタンが出る（文言も見る）
        XCTAssertTrue(text.waitForExistence(timeout: 20), "失敗の文が出ない")
        XCTAssertEqual(text.label, "写真を読み込めませんでした")
        XCTAssertTrue(button.waitForExistence(timeout: 5), "やり直すボタンが出ない")
        XCTAssertEqual(button.label, "やり直す")
        // 指で押しやすい大きさ（44pt 四方以上）
        XCTAssertGreaterThanOrEqual(button.frame.width, 44, "やり直すボタンの幅が 44pt 未満: \(button.frame)")
        XCTAssertGreaterThanOrEqual(button.frame.height, 44, "やり直すボタンの高さが 44pt 未満: \(button.frame)")
        XCTAssertFalse(photo.exists, "失敗なのに写真の要素がある: \(photo.debugDescription)")

        // そのまま縦に払って、次へ進める（失敗の表示が指を奪わない）
        app.swipeUp()
        try waitForCurrent("sample-slow")

        // 戻ると、また失敗している（ページを作り直しても、やり直す前は失敗する見本）
        app.swipeDown()
        try waitForCurrent(postID)
        XCTAssertTrue(button.waitForExistence(timeout: 20), "戻った後に、やり直すボタンが出ない")

        // 「やり直す」を押すと写真が出て、失敗の文とボタンが消える
        button.tap()
        XCTAssertTrue(photo.waitForExistence(timeout: 20), "やり直しても写真が出ない")
        XCTAssertTrue(text.waitForNonExistence(timeout: 5), "写真が出たのに失敗の文が残っている")
        XCTAssertFalse(button.exists, "写真が出たのにやり直すボタンが残っている")
    }

    // MARK: - 8. くるくる

    func testSlowPhotoShowsSpinnerUntilLoaded() throws {
        // 読み込みを 8 秒止める（くるくるは 0.5 秒後に出るので、止めている間に必ず出る）
        launch(start: "slow", slowSeconds: "8")
        let postID = "sample-slow"
        let spinner = element("SkyGazeSlide.spinner.\(postID)")
        let photo = element("SkyGazeSlide.photo.\(postID)")

        // 止めている間にくるくるが出る（写真はまだ無い）
        XCTAssertTrue(spinner.waitForExistence(timeout: 7), "読み込みを止めている間に、くるくるが出ない")
        XCTAssertFalse(photo.exists, "くるくるが出ているのに写真の要素がある: \(photo.debugDescription)")

        // 読めたら写真が出て、くるくるが消える
        XCTAssertTrue(photo.waitForExistence(timeout: 30), "遅い写真が出ない")
        XCTAssertTrue(spinner.waitForNonExistence(timeout: 5), "写真が出たのに、くるくるが残っている")

        // 計測の数でも、遅いページでくるくるが出たことを確かめる（下の「出ない」試験と同じ物差しが効いている見張り役）
        let counts = try readSpinnerCounts()
        XCTAssertGreaterThanOrEqual(counts[postID] ?? 0, 1, "計測の、遅いページのくるくるの数が 0（\(counts)）")
    }

    func testQuickPhotosNeverShowSpinner() throws {
        launch(start: "landscape")

        for (index, shape) in Self.shapes.enumerated() {
            if index > 0 {
                app.swipeUp()
                try waitForCurrent(shape.postID)
            }
            XCTAssertTrue(element("SkyGazeSlide.photo.\(shape.postID)").waitForExistence(timeout: 20), "\(shape.name): 写真が出ない")
        }

        // すぐ読める絵では、くるくるが一度も画面に出ていない（出た回数を、見本の計測で数で見る）
        let counts = try readSpinnerCounts()
        attach(["くるくるの数 \(counts)"], name: "くるくるの数")
        for shape in Self.shapes {
            XCTAssertEqual(counts[shape.postID], 0, "\(shape.name): すぐ読める絵なのに、くるくるが \(counts[shape.postID] ?? -1) 回出た")
        }
        XCTAssertFalse(element("SkyGazeSlide.spinner.sample-vertical-panorama").exists, "写真が出ているのに、くるくるが残っている")
    }

    // MARK: - VoiceOver の入れ物が無い（6.6）

    /// 引数なしの見本には、VoiceOver の入れ物（"SkyGazeVoiceOver.page." で始まる識別子）が 1 つも無い
    ///
    /// 6.6 の入れ物は重ね表示の見本にだけ付ける（引数なしの見本の木を変えない＝5.2・5.3 の UI テストの画面を変えない）。その見張り。
    /// 空振り（画面が出る前に数えて 0）にならないよう、先に今ある識別子（写真）で見本の画面が出たことを確かめてから数える。
    func testPlainSampleHasNoVoiceOverContainer() throws {
        launch(start: "landscape")
        try waitForCurrent("sample-landscape")
        XCTAssertTrue(
            element("SkyGazeSlide.photo.sample-landscape").waitForExistence(timeout: 20),
            "見本の写真が出ない（数える前に画面が出ていない）"
        )
        let containers = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", "SkyGazeVoiceOver.page."))
        XCTAssertEqual(containers.count, 0, "引数なしの見本に、VoiceOver の入れ物が付いている")
    }

    // MARK: - 起動と読み取り

    /// 見本を起動し、計測が出るまで待つ
    /// - Parameters:
    ///   - start: 最初に見せるページの名前
    ///   - slowSeconds: 遅いページの待つ秒数（nil なら見本の既定）
    private func launch(start: String, slowSeconds: String? = nil) {
        app = XCUIApplication()
        var arguments = ["UI_TESTING", Self.sampleArgument, Self.startArgument, start]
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

    /// 見本の計測から、ページごとのくるくるの数を読む（"名前:回数" のカンマ区切り）
    private func readSpinnerCounts() throws -> [String: Int] {
        let label = hud("spinnerCounts").label
        var counts: [String: Int] = [:]
        for pair in label.split(separator: ",") {
            let parts = pair.split(separator: ":")
            guard parts.count == 2, let count = Int(parts[1]) else {
                XCTFail("くるくるの数の計測が読めない: \(label)")
                return counts
            }
            counts[String(parts[0])] = count
        }
        return counts
    }

    /// 記録を添付とログに残す（通っても落ちても）
    private func attach(_ lines: [String], name: String) {
        let text = lines.joined(separator: "\n")
        print("--- SkyGazePhotoUITests \(self.name) の\(name) ---\n\(text)")
        let attachment = XCTAttachment(string: text)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
