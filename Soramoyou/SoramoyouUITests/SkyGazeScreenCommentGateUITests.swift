//
//  SkyGazeScreenCommentGateUITests.swift ⭐️
//  SoramoyouUITests
//
//  「空を仰ぐ」の本物の画面（SkyGazeView）で、ゲストがコメントのボタンを押してもシートが開かないことを確かめる UI テスト
//  （sky-gaze 6.3・要件 10.3）。
//  決まり（`SkyGazeCommentTarget.make`）は単体の試験（SkyGazeCommentRuleTests）で固定してある。ここでは、本番の SkyGazeView が
//  その決まりに見る人の uid（`viewModel.viewerUserId`）を渡しているか（配線）を見る。写真の見本はログイン中に固定なので、ここだけが通る。
//  起動の引数 -SkyGazeScreen で出る持ち手（SkyGazeScreenSampleView）を使う。見る人はゲスト固定。
//  今ある SkyGazeScreenUITests・SkyGazeScreenChromeUITests には触らない（起動の形だけ、同じにする）。
//
//  「開いていない」は、シートの識別子が無いことだけでは見ない（6.2 の知見: 見えない要素も木に残ることがある）。動きで見る:
//  1. 押した後、しばらく待ってもシートの識別子が押せる形で出ていない
//     その間に「ログインが必要です」の案内（6.5）が出ているので、本文を確かめて「OK」で閉じる
//  2. 案内を閉じた後、後ろのコメントのボタンが押せる（isHittable が true。シートが開いていれば、後ろはシートの暗い幕に覆われる）
//  3. その直後に縦に払うと、次の空へ進める（シートが開いていれば、払いは後ろへ届かない）
//
//  ⚠️ 前提：Firebase Emulator（auth 9099・firestore 8080・storage 9199・プロジェクト demo-soramoyou-security）が起きていること。
//     アプリは必ず Emulator につながる（同じフォルダの XCUIApplication.swift の版を通す）。
//

import XCTest

final class SkyGazeScreenCommentGateUITests: XCTestCase {
    var app: XCUIApplication!
    /// 下ごしらえで置いた投稿
    private var seeded: UITestEmulatorSeeder.SkyGazeSeeded!

    // MARK: - 定数（SoramoyouApp.swift・SkyGazeScreenSampleView.swift・SkyGazeOverlay.swift・SkyGazeCommentSheet.swift と同じ値）

    /// 本物の画面の通しを出す起動の引数
    private static let screenArgument = "-SkyGazeScreen"
    /// 持ち手の計測・ボタンの識別子の頭
    private static let hudPrefix = "SkyGazeScreenSample."
    /// 「Emulator に繋がっていません」の識別子
    private static let notConnectedIdentifier = "SkyGazeScreenSample.notConnected"
    /// コメントのシートの中のスクロールの識別子
    private static let sheetIdentifier = "SkyGazeCommentSheet.scroll"

    // MARK: - Setup

    override func setUpWithError() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    override func tearDownWithError() throws {
        app = nil
    }

    // MARK: - ゲストは開かない

    func testGuestTappingCommentDoesNotOpenTheSheet() throws {
        try seedAndLaunch()
        let postID = try waitForFirstPostPhoto()

        let comment = element("SkyGazeOverlay.commentButton.\(postID)")
        XCTAssertTrue(comment.waitForExistence(timeout: 10), "コメントのボタンが出ない")
        comment.tap()

        // 1. しばらく待っても、シートが押せる形で出ていない
        let sheet = element(Self.sheetIdentifier)
        let opened = waitUntil(timeout: 3) { sheet.exists && sheet.isHittable }
        XCTAssertFalse(opened, "ゲストが押したのに、コメントのシートが開いた")

        // 案内（6.5）: 「ログインが必要です」と本文が出る → 「OK」で消える
        let notice = app.alerts["ログインが必要です"]
        XCTAssertTrue(notice.waitForExistence(timeout: 5), "ゲストが押したのに「ログインが必要です」が出ない")
        XCTAssertTrue(notice.staticTexts["ログインすると、コメントを読んだり書いたりできます。"].exists, "案内の本文が違う")
        notice.buttons["OK"].tap()
        XCTAssertTrue(waitUntil(timeout: 10) { !notice.exists }, "案内が消えない")

        // 2. 案内を閉じた後、後ろのコメントのボタンが押せる
        XCTAssertTrue(waitUntil(timeout: 5) { comment.isHittable }, "後ろのコメントのボタンが押せない（シートに覆われている見込み）")

        // 3. 縦に払うと次の空へ進める
        let current = hud("current")
        let before = current.label
        app.swipeUp()
        XCTAssertTrue(waitUntil(timeout: 15) { current.label != before }, "払っても次の空へ進まない（今: \(current.label)）")
    }

    // MARK: - 起動と読み取り

    /// Emulator を空にして 3 件の投稿を置き、持ち手を起動する（SkyGazeScreenChromeUITests の seedAndLaunch と同じ形）
    private func seedAndLaunch() throws {
        seeded = try UITestEmulatorSeeder.resetAndSeedSkyGaze(layouts: [[.landscape], [.portrait], [.square]])

        app = XCUIApplication()
        // 前のテストのログインを消してから始める（ゲストで見る。SkyGazeScreenUITests と同じ理由）
        app.launchArguments = ["UI_TESTING", "RESET_AUTH_STATE", Self.screenArgument]
        app.launch()

        let phase = hud("phase")
        let notConnected = element(Self.notConnectedIdentifier)
        let appeared = waitUntil(timeout: 30) { phase.exists || notConnected.exists }
        XCTAssertTrue(appeared, "持ち手の画面が出ない（\(Self.screenArgument) が効いていない）")
        XCTAssertFalse(notConnected.exists, "アプリが Emulator に繋がっていない（持ち手が読まずに止まった）")
    }

    /// 最初の投稿のページになり、その写真が読めるまで待つ
    /// - Returns: 今のページの投稿の ID
    private func waitForFirstPostPhoto() throws -> String {
        let phase = hud("phase")
        let current = hud("current")
        let ready = waitUntil(timeout: 30) {
            phase.label == "ready" && self.seeded.post(id: current.label) != nil
        }
        XCTAssertTrue(ready, "投稿のページにならない（状態: \(phase.label)・今: \(current.label)）")
        let post = try XCTUnwrap(seeded.post(id: current.label), "今のページが置いた投稿でない: \(current.label)")
        XCTAssertTrue(element("SkyGazeSlide.photo.\(post.id)").waitForExistence(timeout: 30), "\(post.id) の写真が出ない")
        return post.id
    }

    /// 識別子で要素を 1 つ探す（種類を問わない）
    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    /// 持ち手の計測・ボタンの要素
    private func hud(_ key: String) -> XCUIElement {
        element("\(Self.hudPrefix)\(key)")
    }

    /// 条件が満たされるまで待つ（SkyGazeScreenUITests と同じ形）
    private func waitUntil(timeout: TimeInterval, interval: TimeInterval = 0.25, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if condition() {
                return true
            }
            RunLoop.current.run(until: Date().addingTimeInterval(interval))
        } while Date() < deadline
        return condition()
    }
}
