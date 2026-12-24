//
//  SkyGazeScreenChromeUITests.swift ⭐️
//  SoramoyouUITests
//
//  「空を仰ぐ」の本物の画面（SkyGazeView）で、「空だけ表示」の配線を確かめる UI テスト（sky-gaze 6.2）。
//  写真の見本の UI テスト（SkyGazeChromeUITests）は、見本が自前で持つ配線を通る。本番の SkyGazeView の配線
//  （1 回押し → SkyGazeChromeRule → Binding・必ず戻すきっかけ）は、ここだけが通る。
//  起動の引数 -SkyGazeScreen で出る持ち手（SkyGazeScreenSampleView）を使う。見る人はゲスト固定。
//  持ち手の計測の「空だけ」（SkyGazeScreenSample.chromeHidden。hidden／shown）が、本物のタブバーの代わりの目印。
//  今ある SkyGazeScreenUITests には触らない（起動の形だけ、同じにする）。
//
//  確かめること:
//  1. 写真を押すと目印が hidden になり、もう一度で shown に戻る
//  2. 消したまま投稿のページを進んでも hidden のまま。1 巡した印のページに着くと shown になる
//  3. 消してから「画面を外す」（画面が消える＝別のタブへ移ったのと同じ）と shown になる
//
//  ⚠️ 前提：Firebase Emulator（auth 9099・firestore 8080・storage 9199・プロジェクト demo-soramoyou-security）が起きていること。
//     アプリは必ず Emulator につながる（同じフォルダの XCUIApplication.swift の版を通す）。
//

import XCTest

final class SkyGazeScreenChromeUITests: XCTestCase {
    var app: XCUIApplication!
    /// 下ごしらえで置いた投稿
    private var seeded: UITestEmulatorSeeder.SkyGazeSeeded!

    // MARK: - 定数（SoramoyouApp.swift・SkyGazeScreenSampleView.swift と同じ値）

    /// 本物の画面の通しを出す起動の引数
    private static let screenArgument = "-SkyGazeScreen"
    /// 持ち手の計測・ボタンの識別子の頭
    private static let hudPrefix = "SkyGazeScreenSample."
    /// 「Emulator に繋がっていません」の識別子
    private static let notConnectedIdentifier = "SkyGazeScreenSample.notConnected"
    /// 計測の「今」に出る、1 巡した印のページの名前
    private static let finishedLabel = "finished"

    // MARK: - Setup

    override func setUpWithError() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    override func tearDownWithError() throws {
        app = nil
    }

    // MARK: - 1. 写真を押すと切り替わる

    func testTappingThePhotoTogglesTheMarker() throws {
        try seedAndLaunch()
        try waitForFirstPostPhoto()
        try waitForChrome("shown")

        tapScreenCenter()
        try waitForChrome("hidden")
        tapScreenCenter()
        try waitForChrome("shown")
    }

    // MARK: - 2. 消したまま進み、1 巡した印のページで戻る

    func testHiddenStaysOnPostsAndTheFinishedPageShowsItAgain() throws {
        try seedAndLaunch()
        try waitForFirstPostPhoto()
        try waitForChrome("shown")

        tapScreenCenter()
        try waitForChrome("hidden")

        // 1 巡した印まで払う（3 件なので 3 回で着く。上限は余裕を見て 6 回）。投稿のページの間は消えたまま
        let current = hud("current")
        var visited = [current.label]
        for _ in 0 ..< 6 where current.label != Self.finishedLabel {
            let before = current.label
            app.swipeUp()
            XCTAssertTrue(waitUntil(timeout: 15) { current.label != before }, "払っても次のページへ進まない（今: \(current.label)）")
            visited.append(current.label)
            if current.label != Self.finishedLabel {
                XCTAssertEqual(hud("chromeHidden").label, "hidden", "消したまま次の投稿へ進んだのに、出てしまった（見た順: \(visited)）")
            }
        }
        XCTAssertEqual(current.label, Self.finishedLabel, "6 回払っても 1 巡した印に着かない（見た順: \(visited)）")
        try waitForChrome("shown")
    }

    // MARK: - 3. 画面が消えると戻る

    func testRemovingTheScreenShowsItAgain() throws {
        try seedAndLaunch()
        try waitForFirstPostPhoto()
        try waitForChrome("shown")

        tapScreenCenter()
        try waitForChrome("hidden")

        // 画面を木から外す（別のタブへ移ったのと同じ＝onDisappear）
        let toggle = hud("screenToggleButton")
        toggle.tap()
        XCTAssertTrue(waitUntil(timeout: 10) { self.hud("screen").label == "detached" }, "画面が外れない")
        try waitForChrome("shown")

        // 戻しても出たまま
        toggle.tap()
        XCTAssertTrue(waitUntil(timeout: 10) { self.hud("screen").label == "attached" }, "画面が戻らない")
        try waitForChrome("shown")
    }

    // MARK: - 起動と読み取り

    /// Emulator を空にして 3 件の投稿を置き、持ち手を起動する（SkyGazeScreenUITests の seedAndLaunch と同じ形）
    private func seedAndLaunch() throws {
        seeded = try UITestEmulatorSeeder.resetAndSeedSkyGaze(layouts: [[.landscape], [.portrait], [.square]])

        app = XCUIApplication()
        // 前のテストのログインを消してから始める（SkyGazeScreenUITests と同じ理由）
        app.launchArguments = ["UI_TESTING", "RESET_AUTH_STATE", Self.screenArgument]
        app.launch()

        let phase = hud("phase")
        let notConnected = element(Self.notConnectedIdentifier)
        let appeared = waitUntil(timeout: 30) { phase.exists || notConnected.exists }
        XCTAssertTrue(appeared, "持ち手の画面が出ない（\(Self.screenArgument) が効いていない）")
        XCTAssertFalse(notConnected.exists, "アプリが Emulator に繋がっていない（持ち手が読まずに止まった）")
    }

    /// 最初の投稿のページになり、その写真が読めるまで待つ
    private func waitForFirstPostPhoto() throws {
        let phase = hud("phase")
        let current = hud("current")
        let ready = waitUntil(timeout: 30) {
            phase.label == "ready" && self.seeded.post(id: current.label) != nil
        }
        XCTAssertTrue(ready, "投稿のページにならない（状態: \(phase.label)・今: \(current.label)）")
        let post = try XCTUnwrap(seeded.post(id: current.label), "今のページが置いた投稿でない: \(current.label)")
        XCTAssertTrue(element("SkyGazeSlide.photo.\(post.id)").waitForExistence(timeout: 30), "\(post.id) の写真が出ない")
    }

    /// 識別子で要素を 1 つ探す（種類を問わない）
    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    /// 持ち手の計測・ボタンの要素
    private func hud(_ key: String) -> XCUIElement {
        element("\(Self.hudPrefix)\(key)")
    }

    /// 計測の「空だけ」が、渡した値（hidden／shown）になるまで待つ
    private func waitForChrome(_ value: String, timeout: TimeInterval = 10) throws {
        let marker = hud("chromeHidden")
        XCTAssertTrue(waitUntil(timeout: timeout) { marker.label == value }, "空だけ表示が「\(value)」にならない（今: \(marker.label)）")
    }

    /// 画面の真ん中（写真の上）を 1 回押す
    private func tapScreenCenter() {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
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
