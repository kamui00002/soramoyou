//
//  SkyAlbumUITests.swift ⭐️
//  SoramoyouUITests
//
//  空写真の自動アルバムの画面を、本物のアプリで操作する UI テスト（Kiro sky-photo-auto-album）。
//  - オンにする → 写真の許可 → スキャン → 候補の確認 → アルバムに入れる → 外す → 候補に戻す
//  - オフにしても判定の記録は残り、またオンにすると件数の画面に戻る
//  - 記録を消すと、オンにする前の説明の画面に戻る
//  - 自動追加のスイッチは、はじめはオフで、切り替えられる
//
//  ⚠️ 前提：Firebase Emulator（auth 9099・firestore 8080・storage 9199・プロジェクト demo-soramoyou-security）が起きていること。
//     プロフィールの導線から開くので、ログインに使う。アプリは必ず Emulator につながる（XCUIApplication.swift）。
//  ⚠️ シミュレーター専用：本物の判定（Vision）はシミュレーターでは動かないので、起動の引数で偽の判定を使う
//     （SkyAlbumDebugScan.swift。空・保留・空ではないを、この順にくり返す）。判定が当たるかは、このテストでは分からない。
//  ⚠️ 写真ライブラリは本物を使い、専用アルバムを作る。シミュレーターに最初から入っている写真で足りる（空が 2 枚以上要る）。
//     作ったアルバムは残るので、使い捨てのシミュレーターで流す。
//  - 限り：高信頼度の写真は偽の判定では出ないので、「自動で入る」動きは見ない（スイッチの向きだけ）。
//    失敗の画面（もう一度）と、並びが変わる間にボタンを隠す動きも、ここでは見ない。
//

import XCTest

final class SkyAlbumUITests: XCTestCase {
    // MARK: - 画面の文（SkyAlbumCopy.swift と同じ。UI テストのターゲットからはアプリの型を読めないので写している）

    private enum Copy {
        static let featureName = "空の写真を写真アプリのアルバムへ"
        static let enable = "オンにする"
        static let continueToPermission = "続ける"
        static let scan = "写真をスキャン"
        static let newPhotos = "新しい写真を判定"
        static let review = "アルバムに入れる写真を確かめる"
        static let addedList = "アルバムに入れた写真"
        static let excludedList = "アルバムに入れない写真"
        static let disable = "オフにする"
        static let erase = "この端末の判定の記録を消す"
        static let eraseConfirm = "記録を消す"
        static let autoAdd = "空の写真を自動でアルバムに入れる"
        static let confirmAdd = "「写真」アプリのアルバムに入れる"
        static let useExistingAlbum = "今あるアルバムを使う"
        static let removeConfirm = "外す"
        // 1 枚ごとのボタンの読み上げの文（「空の写真、1枚目、入れない」の形）
        static let skyPhoto = "空の写真"
        static let holdPhoto = "保留の写真"
        static let drop = "入れない"
        static let adopt = "入れる"
        static let undo = "元に戻す"
        static let remove = "アルバムから外す"
        static let restore = "候補に戻す"
    }

    /// 偽の判定が 1 枚ごとに待つ秒（短くして、スキャンをすぐ終わらせる）
    private static let secondsPerPhoto = "0.1"
    /// スキャンの終わりを待つ上限（秒）
    private static let scanTimeout: TimeInterval = 60

    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        _ = try UITestEmulatorSeeder.resetAndSeed()
        app = XCUIApplication()
        // 写真の許可を「まだ聞いていない」に戻す。前のテストが許可の窓を待ち切れずに終わると、OS は「許可しない」と覚え、
        // 後のテストが全部その巻き添えで落ちるため
        app.resetAuthorizationStatus(for: .photos)
        // トラッキングの許可も戻す。答えは端末に残るので、戻さないと、入れたばかりの端末でだけ窓が出る
        app.resetAuthorizationStatus(for: .userTracking)
    }

    override func tearDownWithError() throws {
        app = nil
    }

    // MARK: - Tests

    /// スキャン → 確認 → 入れる → 外す → 候補に戻す、を通しで行う
    func testScanConfirmRemoveAndRestore() {
        openFeature()
        startFromScratch()
        scan()

        // 候補の確認：空は「入れない」、保留は「入れる」が付いている
        tapWhenReady(app.buttons[Copy.review])
        let firstSky = photoButton(Copy.skyPhoto, 1, Copy.drop)
        XCTAssertTrue(firstSky.waitForExistence(timeout: 10), "確認の画面に空の写真が出ない")
        let skyCount = photoButtons(Copy.drop, in: Copy.skyPhoto).count
        XCTAssertGreaterThanOrEqual(skyCount, 2, "前提：空の写真が 2 枚以上要る")
        let firstHold = photoButton(Copy.holdPhoto, 1, Copy.adopt)
        XCTAssertTrue(firstHold.exists, "前提：保留の写真が 1 枚以上要る")

        // 空の 1 枚目を外し、元に戻し、もう一度外す
        tapWhenReady(firstSky)
        tapWhenReady(photoButton(Copy.skyPhoto, 1, Copy.undo))
        XCTAssertTrue(firstSky.waitForExistence(timeout: 5), "「元に戻す」で、空の 1 枚目が入れる側に戻らない")
        tapWhenReady(firstSky)
        XCTAssertTrue(photoButton(Copy.skyPhoto, 1, Copy.undo).waitForExistence(timeout: 5), "「入れない」が画面に出ない")
        // 保留の 1 枚目を入れる
        tapWhenReady(firstHold)
        XCTAssertTrue(photoButton(Copy.holdPhoto, 1, Copy.undo).waitForExistence(timeout: 5), "保留の「入れる」が画面に出ない")

        confirmAdding()

        // 入れた写真：外した空の代わりに保留が 1 枚入るので、枚数は空の枚数と同じ
        tapWhenReady(app.buttons[Copy.addedList])
        let removeButtons = photoButtons(Copy.remove)
        XCTAssertTrue(removeButtons.firstMatch.waitForExistence(timeout: 10), "入れた写真の一覧が出ない")
        XCTAssertEqual(removeButtons.count, skyCount, "アルバムに入れた枚数が、選んだ枚数と違う")

        // 1 枚をアルバムから外す
        tapWhenReady(removeButtons.firstMatch)
        tapWhenReady(app.buttons[Copy.removeConfirm])
        XCTAssertTrue(waitForCount(of: removeButtons, toBe: skyCount - 1), "外した写真が、入れた写真の一覧から消えない")
        goBack()

        // 入れない写真：確認で外した 1 枚と、アルバムから外した 1 枚
        tapWhenReady(app.buttons[Copy.excludedList])
        let restoreButtons = photoButtons(Copy.restore)
        XCTAssertTrue(restoreButtons.firstMatch.waitForExistence(timeout: 10), "入れない写真の一覧が出ない")
        XCTAssertEqual(restoreButtons.count, 2, "入れない写真が、外した 2 枚と違う")

        // 1 枚を候補に戻すと、確かめる写真ができる
        tapWhenReady(restoreButtons.firstMatch)
        XCTAssertTrue(waitForCount(of: restoreButtons, toBe: 1), "候補に戻した写真が、入れない写真の一覧から消えない")
        goBack()
        XCTAssertTrue(app.buttons[Copy.review].waitForExistence(timeout: 10), "候補に戻した後に、確認への入口が出ない")
    }

    /// オフにして、またオンにすると、スキャンし直さずに件数の画面へ戻る
    func testTurningOffKeepsRecords() {
        openFeature()
        startFromScratch()
        scan()

        tapWhenReady(app.buttons[Copy.disable])
        let enableButton = app.buttons[Copy.enable]
        XCTAssertTrue(enableButton.waitForExistence(timeout: 10), "オフにしても、説明の画面に戻らない")
        tapWhenReady(enableButton)

        XCTAssertTrue(app.buttons[Copy.review].waitForExistence(timeout: 10), "またオンにしたとき、前の判定の記録が残っていない")
        XCTAssertFalse(app.buttons[Copy.scan].exists, "またオンにしたとき、最初のスキャンからになっている")
    }

    /// 記録を消すと、説明の画面に戻り、次は最初のスキャンからになる
    func testErasingRecordsStartsOver() {
        openFeature()
        startFromScratch()
        scan()

        eraseRecords()
        XCTAssertTrue(app.buttons[Copy.enable].waitForExistence(timeout: 10), "記録を消しても、説明の画面に戻らない")
        tapWhenReady(app.buttons[Copy.enable])
        XCTAssertTrue(app.buttons[Copy.scan].waitForExistence(timeout: 10), "記録を消したのに、最初のスキャンからになっていない")
    }

    /// 自動追加のスイッチは、はじめはオフ。オンにして、またオフにできる
    func testAutoAddSwitch() {
        openFeature()
        startFromScratch()
        scan()

        let toggle = app.switches[Copy.autoAdd]
        XCTAssertTrue(toggle.waitForExistence(timeout: 10), "自動追加のスイッチが出ない")
        scrollUntilHittable(toggle)
        XCTAssertEqual(toggle.value as? String, "0", "自動追加が、はじめからオンになっている")
        tapSwitch(toggle)
        XCTAssertTrue(waitForValue(of: toggle, toBe: "1"), "自動追加をオンにできない")
        tapSwitch(toggle)
        XCTAssertTrue(waitForValue(of: toggle, toBe: "0"), "自動追加をオフに戻せない")
    }

    // MARK: - 画面までの道

    /// ログインし、プロフィールの導線から本機能の画面を開く
    private func openFeature() {
        let arguments = [
            "UI_TESTING", "-hasCompletedOnboarding", "YES",
            // Debug のシミュレーターだけで効く、偽の判定
            "-SkyAlbumDebugFakeClassifier", Self.secondsPerPhoto,
        ]
        app.launchArguments = arguments + ["RESET_AUTH_STATE"]
        app.launch()
        login()

        // ログインの直後は、見えない案内がかぶさって押せないことがあるので、ログインを残したまま開き直す
        app.launchArguments = arguments
        app.launch()
        XCTAssertTrue(app.buttons["ホーム"].firstMatch.waitForExistence(timeout: 15), "開き直した後にホーム画面が出ない")
        dismissWhatsNewIfShown()

        // タブの帯そのもののボタンなので、帯より上へ送る tapWhenReady は使わない
        app.buttons["プロフィール"].firstMatch.tap()
        let entry = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", Copy.featureName)).firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 10), "プロフィールに本機能への導線が無い")
        tapWhenReady(entry)
    }

    /// Emulator に置いたアカウントでログインする
    private func login() {
        denyTracking()
        tapWhenReady(app.buttons["ログイン"])
        let emailField = app.textFields["メールアドレス"]
        tapWhenReady(emailField)
        emailField.typeText(UITestEmulatorSeeder.tester.email)
        let passwordField = app.secureTextFields["パスワード"]
        tapWhenReady(passwordField)
        // パスワードの欄は、改行でログインする（LoginView.swift）
        passwordField.typeText(UITestEmulatorSeeder.tester.password + "\n")
        XCTAssertTrue(app.buttons["ホーム"].firstMatch.waitForExistence(timeout: 15), "ログイン後にホーム画面が出ない")
    }

    /// OS のトラッキングの許可の窓に、「しないように要求」で答える
    ///
    /// 窓はウェルカム画面のすぐ後に出る。答えないまま「ログイン」を押すと空振りする（2027-01-01 の実走）。
    /// setUp で「まだ聞いていない」に戻しているので、必ず出る
    private func denyTracking() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        // 窓は、ボタンでなく題名で探す。答えた後、ボタンが消えても窓の枠だけが 2 秒以上残り、
        // その間に下の画面を押しても空振りするため（2027-01-01 の実走）
        let alert = springboard.alerts
            .matching(NSPredicate(format: "label CONTAINS %@ OR label CONTAINS %@", "トラッキング", "track")).firstMatch
        let denyButton = alert.buttons
            .matching(NSPredicate(format: "label CONTAINS %@ OR label CONTAINS %@", "トラッキングしない", "Not to Track")).firstMatch
        XCTAssertTrue(denyButton.waitForExistence(timeout: 30), "トラッキングの許可の窓が出ない")
        close(alert, with: denyButton, orFail: "トラッキングの許可の窓が閉じない")
    }

    /// お知らせが出たら、閉じ切るまで待って閉じる（出なければ何もしない）
    ///
    /// お知らせは、ホームが出た 1.5 秒後に全画面で出る（MainTabView.swift）。Mac が重いと遅れるので、長めに待つ
    private func dismissWhatsNewIfShown() {
        let closeButton = app.buttons["閉じる"]
        guard closeButton.waitForExistence(timeout: 8) else { return }
        close(closeButton, with: closeButton, orFail: "お知らせが閉じない")
    }

    /// かぶさっている物をボタンで閉じ、消え切るまで待つ
    ///
    /// 出る動きの途中だと空振りすることがあるので、残っていればもう一度押す（allowFullPhotoAccess と同じ）。
    /// 閉じる動きの途中で次へ進むと、下の画面を押す手が空振りする（2027-01-01 の実走）
    private func close(_ cover: XCUIElement, with button: XCUIElement, orFail message: String) {
        for _ in 0 ..< 3 {
            if button.exists { button.tap() }
            if cover.waitForNonExistence(timeout: 5) { return }
        }
        XCTFail(message)
    }

    /// どの状態から開いても、「写真をスキャン」の画面（記録が無く、オンで、許可もある）にそろえる
    ///
    /// 記録と許可はアプリに残るので、前のテストの続きの状態で始まることがある
    private func startFromScratch() {
        let scanButton = app.buttons[Copy.scan]
        for _ in 0 ..< 6 where !scanButton.waitForExistence(timeout: 3) {
            if app.buttons[Copy.enable].exists {
                tapWhenReady(app.buttons[Copy.enable])
            } else if app.buttons[Copy.continueToPermission].exists {
                tapWhenReady(app.buttons[Copy.continueToPermission])
                allowFullPhotoAccess()
            } else if app.buttons[Copy.erase].exists {
                eraseRecords()
            }
        }
        XCTAssertTrue(scanButton.exists, "「写真をスキャン」の画面にそろえられない")
    }

    /// OS の写真の許可の窓で、全部の写真を許可する
    private func allowFullPhotoAccess() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let labels = ["フルアクセスを許可", "Allow Full Access"]
        let allowButton = springboard.buttons.matching(NSPredicate(format: "label IN %@", labels)).firstMatch
        // Mac が重いと 10 秒では出ないことがある（2026-12-28 の実走）
        XCTAssertTrue(allowButton.waitForExistence(timeout: 30), "写真の許可の窓が出ない")
        // 窓が出る動きの途中だと空振りすることがある。閉じるまで見て、残っていればもう一度押す
        // （残したまま下の画面を押すと、XCTest が窓を「許可しない」で閉じてしまう。2026-12-28 の実走）
        for _ in 0 ..< 3 {
            if allowButton.exists { allowButton.tap() }
            if allowButton.waitForNonExistence(timeout: 5) { return }
        }
        XCTFail("写真の許可の窓が閉じない")
    }

    /// 最初のスキャンをし、件数の画面に確認への入口が出るまで待つ
    private func scan() {
        tapWhenReady(app.buttons[Copy.scan])
        XCTAssertTrue(app.buttons[Copy.review].waitForExistence(timeout: Self.scanTimeout), "スキャンが終わらないか、候補が出ない")
        XCTAssertTrue(app.buttons[Copy.newPhotos].exists, "件数の画面になっていない")
    }

    /// 確認の画面で確定し、件数の画面へ戻るまで待つ
    private func confirmAdding() {
        let confirmButton = app.buttons[Copy.confirmAdd]
        tapWhenReady(confirmButton)
        // 前のテストが作った同じ名前のアルバムがあれば、それを使う
        let useExisting = app.buttons[Copy.useExistingAlbum].firstMatch
        if useExisting.waitForExistence(timeout: 3) {
            useExisting.tap()
        }
        XCTAssertTrue(confirmButton.waitForNonExistence(timeout: 20), "確定しても、確認の画面が閉じない")
        waitForOverviewToSettle()
    }

    /// 記録を消す（確認の窓で「記録を消す」を押す）
    private func eraseRecords() {
        tapWhenReady(app.buttons[Copy.erase])
        tapWhenReady(app.buttons[Copy.eraseConfirm])
    }

    /// 件数の画面へ戻る
    private func goBack() {
        tapWhenReady(app.navigationBars.buttons.element(boundBy: 0))
        waitForOverviewToSettle()
    }

    /// 件数の画面に戻った後、並びが落ち着くまで待つ
    ///
    /// 離れている間に中身が変わると、画面は先頭へ送り直し、並びが変わる間（0.6 秒）はボタンを隠して押せなくする
    /// （SkyAlbumOverviewView.swift）。その間に押すと何も起きないので、ボタンの位置が続けて同じになるのを見てから進む
    private func waitForOverviewToSettle() {
        let anchor = app.buttons[Copy.newPhotos]
        XCTAssertTrue(anchor.waitForExistence(timeout: 10), "件数の画面に戻らない")
        var last = anchor.frame
        var sameCount = 0
        for _ in 0 ..< 20 where sameCount < 3 {
            Thread.sleep(forTimeInterval: 0.5)
            // 隠している間は無くなることがある。その間は落ち着いていないとみなす
            let now = anchor.exists ? anchor.frame : .zero
            sameCount = now == last && now != .zero ? sameCount + 1 : 0
            last = now
        }
        XCTAssertEqual(sameCount, 3, "件数の画面の並びが落ち着かない")
    }

    // MARK: - 部品

    /// 1 枚の写真のボタン（読み上げの文で探す）
    private func photoButton(_ group: String, _ number: Int, _ action: String) -> XCUIElement {
        app.buttons["\(group)、\(number)枚目、\(action)"]
    }

    /// ある操作が付いた写真のボタン全部
    /// - Parameters:
    ///   - action: ボタンの操作
    ///   - group: 区画の写真の呼び名。nil なら区画を問わない（空の文字を BEGINSWITH に渡すと、何にも当たらない）
    private func photoButtons(_ action: String, in group: String? = nil) -> XCUIElementQuery {
        let buttons = app.buttons.matching(NSPredicate(format: "label ENDSWITH %@", "枚目、\(action)"))
        guard let group else { return buttons }
        return buttons.matching(NSPredicate(format: "label BEGINSWITH %@", group))
    }

    /// 出て、押せる位置に来るのを待ってから押す
    private func tapWhenReady(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(element.waitForExistence(timeout: 10), "押す部品が出ない: \(element)", file: file, line: line)
        scrollUntilHittable(element)
        XCTAssertTrue(element.isHittable, "押す部品が押せる位置に無い: \(element)", file: file, line: line)
        element.tap()
    }

    /// 押せる位置（タブの帯より上）に来るまで、下へ送る
    private func scrollUntilHittable(_ element: XCUIElement) {
        // 件数の画面は、並びが変わった直後の 0.6 秒はボタンを隠すので、先に少し待つ
        let hittable = expectation(for: NSPredicate(format: "isHittable == true"), evaluatedWith: element)
        _ = XCTWaiter.wait(for: [hittable], timeout: 2)
        for _ in 0 ..< 5 where !element.isHittable || isBehindTabBar(element) {
            app.swipeUp(velocity: .slow)
        }
    }

    /// アプリのタブの帯の裏に入っているか
    ///
    /// 帯は画面に重ねて描いているので、裏のボタンも端が少し見えていれば isHittable は true になる。
    /// そのまま押すと空振りする（2026-12-28 の実走で「アルバムに入れない写真」が開かなかった）
    private func isBehindTabBar(_ element: XCUIElement) -> Bool {
        let homeTab = app.buttons["ホーム"].firstMatch
        return homeTab.exists && element.frame.maxY > homeTab.frame.minY
    }

    /// スイッチのつまみを押す（行全体の真ん中を押しても切り替わらないため、右の端を押す）
    private func tapSwitch(_ toggle: XCUIElement) {
        toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
    }

    /// 部品の数が決まった数になるのを待つ
    private func waitForCount(of query: XCUIElementQuery, toBe count: Int) -> Bool {
        let reached = expectation(for: NSPredicate(format: "count == %d", count), evaluatedWith: query)
        return XCTWaiter.wait(for: [reached], timeout: 10) == .completed
    }

    /// スイッチの向きが変わるのを待つ
    private func waitForValue(of element: XCUIElement, toBe value: String) -> Bool {
        let reached = expectation(for: NSPredicate(format: "value == %@", value), evaluatedWith: element)
        return XCTWaiter.wait(for: [reached], timeout: 5) == .completed
    }
}
