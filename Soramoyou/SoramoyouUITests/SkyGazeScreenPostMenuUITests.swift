//
//  SkyGazeScreenPostMenuUITests.swift ⭐️
//  SoramoyouUITests
//
//  「空を仰ぐ」の本物の画面（SkyGazeView）で、「…」のメニューの配線を確かめる UI テスト（sky-gaze 6.4・要件 6.9・10.3）。
//  写真の見本の UI テスト（SkyGazePostMenuUITests）は見本の配線を通る。本番の SkyGazeView の配線
//  （見る人の uid をメニューの決まりに渡す・詳細画面を閉じたら VM の refreshPost を呼ぶ）は、ここだけが通る。
//  起動の引数 -SkyGazeScreen で出る持ち手（SkyGazeScreenSampleView）を使う。見る人はゲスト固定。
//  今ある SkyGazeScreen*UITests には触らない（起動の形だけ、同じにする）。
//
//  確かめること:
//  1. ゲストが「この投稿を通報」「このユーザーをブロック」を押しても、理由の選択・確認は出ない。
//     代わりに「ログインが必要です」の案内（6.5）が出て、「OK」で消える。
//     その直後に縦に払うと次の空へ進む（開いていないことを動きで見る。6.3 のゲストの門の試験と同じ考え）
//  2. 「詳しく見る」で本物の詳細画面（見出し「投稿詳細」）が出る。開いている間に Emulator でその投稿の文書を消す。
//     「閉じる」で閉じると、VM がその投稿を読み直して「無い」と分かり、そのページが抜けて次の空が出る
//
//  ⚠️ 前提：Firebase Emulator（auth 9099・firestore 8080・storage 9199・プロジェクト demo-soramoyou-security）が起きていること。
//     アプリは必ず Emulator につながる（同じフォルダの XCUIApplication.swift の版を通す）。
//     投稿を消すのは UITestEmulatorSeeder の口（宛先は 127.0.0.1 と demo- だけ）。
//

import XCTest

final class SkyGazeScreenPostMenuUITests: XCTestCase {
    var app: XCUIApplication!
    /// 下ごしらえで置いた投稿
    private var seeded: UITestEmulatorSeeder.SkyGazeSeeded!

    // MARK: - 定数（SoramoyouApp.swift・SkyGazeScreenSampleView.swift・SkyGazeOverlay.swift・SkyGazePostMenu.swift と同じ値）

    /// 本物の画面の通しを出す起動の引数
    private static let screenArgument = "-SkyGazeScreen"
    /// 持ち手の計測・ボタンの識別子の頭
    private static let hudPrefix = "SkyGazeScreenSample."
    /// 「Emulator に繋がっていません」の識別子
    private static let notConnectedIdentifier = "SkyGazeScreenSample.notConnected"
    /// 通報の理由（ReportReason の表示名の 1 つ）
    private static let reportReason = "スパム・迷惑行為"
    /// 詳細画面の見出し（PostDetailView の navigationTitle）
    private static let detailTitle = "投稿詳細"

    // MARK: - Setup

    override func setUpWithError() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    override func tearDownWithError() throws {
        app = nil
    }

    // MARK: - 1. ゲストは通報・ブロックへ進まない

    func testGuestReportAndBlockDoNotOpenAnything() throws {
        try seedAndLaunch()
        let postID = try waitForFirstPostPhoto()

        // 通報: 理由の選択は出ず、「ログインが必要です」の案内（6.5）が出る → 「OK」で消える
        try chooseMenuItem("この投稿を通報", postID: postID)
        XCTAssertFalse(app.buttons[Self.reportReason].waitForExistence(timeout: 2), "ゲストなのに通報の理由が出た")
        assertGuestNoticeAndClose(after: "ゲストの通報")

        // ブロック: 確認は出ず、同じ案内が出る → 「OK」で消える
        try chooseMenuItem("このユーザーをブロック", postID: postID)
        XCTAssertFalse(app.alerts["ユーザーをブロック"].waitForExistence(timeout: 2), "ゲストなのにブロックの確認が出た")
        assertGuestNoticeAndClose(after: "ゲストのブロック")

        // 「…」は押せるまま（何も上に被さっていない）
        let menu = element(menuID(postID))
        XCTAssertTrue(waitUntil(timeout: 5) { menu.isHittable }, "「…」が押せない（何かが上に被さっている見込み）")

        // その直後に縦に払うと、次の空へ進む
        let current = hud("current")
        let before = current.label
        app.swipeUp()
        XCTAssertTrue(waitUntil(timeout: 15) { current.label != before }, "払っても次の空へ進まない（今: \(current.label)）")
    }

    // MARK: - 2. 詳しく見る → 開いている間に消える → 閉じたら抜けて次の空

    func testShowDetailThenPostDeletedWhileOpenIsRemovedAfterClosing() throws {
        try seedAndLaunch()
        let postID = try waitForFirstPostPhoto()

        // 本物の詳細画面が出る
        try chooseMenuItem("詳しく見る", postID: postID)
        let detailBar = app.navigationBars[Self.detailTitle]
        XCTAssertTrue(detailBar.waitForExistence(timeout: 15), "本物の詳細画面（「\(Self.detailTitle)」）が出ない")
        attachScreenshot(name: "本物の詳細画面（ゲスト）")

        // 開いている間に、その投稿の文書を Emulator で消す
        try UITestEmulatorSeeder.deletePostDocument(id: postID)

        // 「閉じる」で閉じる
        let close = detailBar.buttons["閉じる"]
        XCTAssertTrue(close.waitForExistence(timeout: 5), "詳細画面の「閉じる」が無い")
        close.tap()
        XCTAssertTrue(waitUntil(timeout: 10) { !detailBar.exists }, "詳細画面が閉じない")

        // 読み直しで「無い」と分かり、そのページが抜けて次の空になる
        let current = hud("current")
        XCTAssertTrue(
            waitUntil(timeout: 20) { current.label != postID && !current.label.isEmpty },
            "閉じた後も、消した投稿のページのまま（今: \(current.label)）"
        )
        XCTAssertNotEqual(current.label, postID)
        attachScreenshot(name: "閉じた後（消した投稿が抜けた）")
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

    /// 「…」の識別子（SkyGazePostMenuButton と同じ形）
    private func menuID(_ postID: String) -> String {
        "SkyGazeOverlay.menuButton.\(postID)"
    }

    /// 「…」を押して、項目を 1 つ選ぶ
    private func chooseMenuItem(_ title: String, postID: String) throws {
        let menu = element(menuID(postID))
        XCTAssertTrue(menu.waitForExistence(timeout: 10), "「…」が出ない")
        menu.tap()
        let item = app.buttons[title]
        XCTAssertTrue(item.waitForExistence(timeout: 5), "メニューに「\(title)」が無い")
        item.tap()
    }

    /// 「ログインが必要です」の案内と通報・ブロックの本文が出ていることを確かめ、「OK」で閉じて消えるまで待つ（6.5）
    private func assertGuestNoticeAndClose(after action: String) {
        let notice = app.alerts["ログインが必要です"]
        XCTAssertTrue(notice.waitForExistence(timeout: 5), "\(action)の後に「ログインが必要です」が出ない")
        XCTAssertTrue(notice.staticTexts["ログインすると、投稿の通報とユーザーのブロックができます。"].exists, "\(action)の案内の本文が違う")
        notice.buttons["OK"].tap()
        XCTAssertTrue(waitUntil(timeout: 10) { !notice.exists }, "\(action)の案内が消えない")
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

    /// 今の画面の画像を添付に残す
    private func attachScreenshot(name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
