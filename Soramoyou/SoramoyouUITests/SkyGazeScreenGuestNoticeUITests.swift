//
//  SkyGazeScreenGuestNoticeUITests.swift ⭐️
//  SoramoyouUITests
//
//  「空を仰ぐ」の本物の画面（SkyGazeView）で、ゲストのいいね・お気に入りの案内の配線を確かめる UI テスト（sky-gaze 6.5・要件 10.3）。
//  写真の見本の UI テスト（SkyGazeGuestNoticeUITests）は見本の配線を通る。本番の SkyGazeView の配線
//  （見る人の uid を案内の決まりに渡す・LikeManager・FavoriteManager を呼ばない）は、ここだけが通る。
//  起動の引数 -SkyGazeScreen で出る持ち手（SkyGazeScreenSampleView）を使う。見る人はゲスト固定。
//  今ある SkyGazeScreen*UITests には触らない（起動の形だけ、SkyGazeScreenPostMenuUITests と同じにする）。
//
//  確かめること（いいね・お気に入りを 1 本ずつ）:
//  押す → 「ログインが必要です」と本文と「OK」だけが出る → OK で消える → 件数と表示が変わらない → 縦に払うと次の空へ進む
//
//  ⚠️ 前提：Firebase Emulator（auth 9099・firestore 8080・storage 9199・プロジェクト demo-soramoyou-security）が起きていること。
//     アプリは必ず Emulator につながる（同じフォルダの XCUIApplication.swift の版を通す）。
//

import XCTest

final class SkyGazeScreenGuestNoticeUITests: XCTestCase {
    var app: XCUIApplication!
    /// 下ごしらえで置いた投稿
    private var seeded: UITestEmulatorSeeder.SkyGazeSeeded!

    // MARK: - 定数（SoramoyouApp.swift・SkyGazeScreenSampleView.swift・SkyGazeOverlay.swift と同じ値。文は利用者の決定）

    /// 本物の画面の通しを出す起動の引数
    private static let screenArgument = "-SkyGazeScreen"
    /// 持ち手の計測・ボタンの識別子の頭
    private static let hudPrefix = "SkyGazeScreenSample."
    /// 「Emulator に繋がっていません」の識別子
    private static let notConnectedIdentifier = "SkyGazeScreenSample.notConnected"
    /// 案内の見出し
    private static let noticeTitle = "ログインが必要です"

    // MARK: - Setup

    override func setUpWithError() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    override func tearDownWithError() throws {
        app = nil
    }

    // MARK: - 1. いいね

    func testGuestLikeShowsNoticeAndDoesNotChangeTheCount() throws {
        try seedAndLaunch()
        let postID = try waitForFirstPostPhoto()
        let like = element("SkyGazeOverlay.likeButton.\(postID)")
        XCTAssertTrue(like.waitForExistence(timeout: 10), "いいねのボタンが出ない")
        let before = like.label

        like.tap()
        try assertNoticeAndClose(message: "ログインすると、空にいいねできます。", screenshot: "本物の画面のゲストのいいねの案内")

        // 件数も「選択済み」も変わらない（少し待っても）
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(like.label, before, "ゲストなのに、いいねの件数が変わった")
        XCTAssertFalse(like.isSelected, "ゲストなのに、いいねが「選択済み」になった")

        try assertSwipeMovesToTheNextSky(from: postID)
    }

    // MARK: - 2. お気に入り

    func testGuestFavoriteShowsNoticeAndDoesNotSave() throws {
        try seedAndLaunch()
        let postID = try waitForFirstPostPhoto()
        let favorite = element("SkyGazeOverlay.favoriteButton.\(postID)")
        XCTAssertTrue(favorite.waitForExistence(timeout: 10), "お気に入りのボタンが出ない")
        XCTAssertEqual(favorite.label, "お気に入りに追加", "押す前のお気に入りの名前が違う")

        favorite.tap()
        try assertNoticeAndClose(message: "ログインすると、空をお気に入りに保存できます。", screenshot: "本物の画面のゲストのお気に入りの案内")

        // 表示が変わらない（少し待っても）
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(favorite.label, "お気に入りに追加", "ゲストなのに、お気に入りに入った")

        try assertSwipeMovesToTheNextSky(from: postID)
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
        XCTAssertTrue(waitUntil(timeout: 10) { !notice.exists }, "案内が消えない")
    }

    /// 縦に払うと、次の空へ進む（案内が上に残っていないことを動きで見る）
    private func assertSwipeMovesToTheNextSky(from postID: String) throws {
        let current = hud("current")
        XCTAssertEqual(current.label, postID, "案内の後に、今のページが変わっている")
        app.swipeUp()
        XCTAssertTrue(waitUntil(timeout: 15) { current.label != postID }, "払っても次の空へ進まない（今: \(current.label)）")
    }

    // MARK: - 起動と読み取り

    /// Emulator を空にして 3 件の投稿を置き、持ち手を起動する（SkyGazeScreenPostMenuUITests の seedAndLaunch と同じ形）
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

    /// 今の画面の画像を添付に残す
    private func attachScreenshot(name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
