//
//  ATTPermissionUITests.swift
//  SoramoyouUITests
//
//  ATT（App Tracking Transparency）の動作テスト
//  - ATTダイアログの表示タイミング
//  - 「許可しない」でも「許可」でも、アプリをそのまま使えること
//  - 「答える前に広告の部品を始めない」順番は、画面から見えないので、ここでは確かめない
//    （前にあった testAdNotInitializedBeforeATTPermission は、アプリに無い目印を探していて、確かめになっていなかった）
//

import XCTest

final class ATTPermissionUITests: XCTestCase {
    var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["UI-TESTING"]

        // ATTの状態をリセット（テスト環境用）
        app.launchEnvironment["RESET_ATT_STATUS"] = "1"

        app.launch()
    }

    override func tearDownWithError() throws {
        app = nil
    }

    // MARK: - ATTダイアログ表示タイミングのテスト

    /// 案内の後に許可の窓が必ず出て、「許可しない」でもアプリをそのまま使えることを確認
    /// （窓は init() ではなく、ContentView.onAppear の後に出る）
    func testATTDialogAppearsAfterLaunch() throws {
        relaunchWithUndecidedPermission()

        // 窓の後ろに、ウェルカム画面が出ている
        let loginButton = app.buttons["ログイン"]
        XCTAssertTrue(loginButton.waitForExistence(timeout: 5), "ウェルカム画面のログインボタンが出ない")

        answerTrackingAlert(with: Self.denyButtonPredicate)

        // 断っても使える：ログインのボタンを押すと、ログイン画面が開く
        XCTAssertTrue(loginButton.isHittable, "許可しないを選んだ後に、ログインボタンが押せない")
        loginButton.tap()
        XCTAssertTrue(app.textFields["メールアドレス"].waitForExistence(timeout: 5), "ログイン画面が開かない")
    }

    /// ATTダイアログが init() では表示されないことを確認
    /// （iOS仕様：最初のビューが表示される前のATTリクエストは無視される）
    func testATTDialogNotShownDuringInit() throws {
        // アプリ起動直後（init()実行中）にATTダイアログが表示されないことを確認

        // 起動直後0.5秒以内にATTダイアログが表示されないことを確認
        let attAlert = springboard.alerts.firstMatch
        let dialogAppeared = attAlert.waitForExistence(timeout: 0.5)

        // init()中は表示されない（ビュー表示後に表示される）
        XCTAssertFalse(dialogAppeared, "ATTダイアログが init() 中に表示されてしまった")
    }

    /// 「許可」を選んだ後も、ゲストで入ってホームの投稿を見られることを確認
    ///
    /// 広告の部品が始まったかどうかは画面から見えないので、ここでは確かめない。
    /// 投稿は UITestEmulatorSeeder が Emulator の中にだけ置く（Emulator が起きていなければ、置く所で落ちる）
    func testAdInitializationAfterATTResponse() throws {
        _ = try UITestEmulatorSeeder.resetAndSeed()
        relaunchWithUndecidedPermission()

        // ボタンは絵と文字で 1 つなので、文字を含むもので探す（WelcomeView.swift）
        let guestButton = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "ゲストとして閲覧")).firstMatch
        XCTAssertTrue(guestButton.waitForExistence(timeout: 5), "ウェルカム画面のゲストのボタンが出ない")

        answerTrackingAlert(with: Self.allowButtonPredicate)

        guestButton.tap()
        XCTAssertTrue(app.buttons["ホーム"].firstMatch.waitForExistence(timeout: 5), "ゲストで入った後にホームが出ない")
        app.dismissWhatsNewIfShown()

        let firstPost = app.staticTexts[UITestEmulatorSeeder.captionsA[0]]
        XCTAssertTrue(firstPost.waitForExistence(timeout: 10), "ホームに投稿が出ない")
    }

    // MARK: - ヘルパーメソッド

    /// 許可の答えをまだ決めていない状態に戻し、ログインを外し、案内を飛ばして起動し直す
    ///
    /// 答えは端末に残るので、戻さないと 2 本目から窓が出ない
    private func relaunchWithUndecidedPermission() {
        app.terminate()
        app.resetAuthorizationStatus(for: .userTracking)
        // RESET_AUTH_STATE は UI_TESTING と一緒のときだけ効く（AuthViewModel.swift）
        app.launchArguments += ["UI_TESTING", "RESET_AUTH_STATE"]
        app.relaunchSkippingOnboarding()
    }

    /// 許可の窓が必ず出ることを確かめ、答えを選んで閉じる（出なければ落とす）
    /// - Parameter predicate: 押すボタンの探し方
    private func answerTrackingAlert(with predicate: NSPredicate) {
        // ほかの窓（通知の許可など）と取り違えないよう、「トラッキングしない」のボタンがある窓だけを見る
        let attAlert = springboard.alerts.containing(Self.denyButtonPredicate).firstMatch
        XCTAssertTrue(attAlert.waitForExistence(timeout: 3), "広告の許可の窓が出ない")

        let answerButton = attAlert.buttons.matching(predicate).firstMatch
        XCTAssertTrue(answerButton.exists, "許可の窓に、選ぶボタンが無い")
        // 窓が出る動きの途中だと空振りすることがあるので、残っていればもう一度押す（SkyAlbumUITests と同じ）
        for _ in 0 ..< 3 {
            if answerButton.exists { answerButton.tap() }
            if attAlert.waitForNonExistence(timeout: 5) { return }
        }
        XCTFail("広告の許可の窓が閉じない")
    }

    /// 「アプリにトラッキングしないように要求」のボタンの探し方（日本語と英語）
    private static let denyButtonPredicate = NSPredicate(
        format: "label CONTAINS %@ OR label CONTAINS %@", "トラッキングしない", "Not to Track"
    )

    /// 「許可」のボタンの探し方（日本語と英語）
    private static let allowButtonPredicate = NSPredicate(format: "label IN %@", ["許可", "Allow"])

    // MARK: - ヘルパープロパティ

    /// スプリングボード（システムアラートにアクセスするため）
    private var springboard: XCUIApplication {
        XCUIApplication(bundleIdentifier: "com.apple.springboard")
    }
}
