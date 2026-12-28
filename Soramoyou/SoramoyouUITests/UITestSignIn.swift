//
//  UITestSignIn.swift ⭐️
//  SoramoyouUITests
//
//  ログインが要る画面を見る UI テストの、画面までの道
//  - アカウントは UITestEmulatorSeeder が Firebase Emulator の中にだけ置く（本番には作らない）
//  - 前提：Emulator（auth 9099・firestore 8080・storage 9199・プロジェクト demo-soramoyou-security）が起きていること。
//    起きていなければ、置く所で落ちる
//

import XCTest

extension XCUIApplication {
    /// Emulator にアカウントを置き、案内を飛ばして起動し直し、ログインしてホームまで進む
    ///
    /// ログインの直後は、見えない案内（パスワードの保存）がかぶさって押せないことがあるので、ログインを残したまま開き直す
    func signInAsTester() throws {
        _ = try UITestEmulatorSeeder.resetAndSeed()
        relaunchSkippingOnboarding()
        submitLogin(UITestEmulatorSeeder.tester)
        XCTAssertTrue(buttons["ホーム"].firstMatch.waitForExistence(timeout: 15), "前提：ログイン後にホーム画面が出ない")

        launchArguments.removeAll { $0 == "RESET_AUTH_STATE" }
        launch()
        XCTAssertTrue(buttons["ホーム"].firstMatch.waitForExistence(timeout: 15), "前提：開き直した後にホーム画面が出ない")
        dismissWhatsNewIfShown()
    }

    /// ウェルカム画面からログイン画面を開き、メールアドレスとパスワードを入れて送る
    func submitLogin(_ account: UITestEmulatorSeeder.Account) {
        let loginButton = buttons["ログイン"]
        XCTAssertTrue(loginButton.waitForExistence(timeout: 10), "前提：ウェルカム画面のログインボタンが出ない")
        loginButton.tap()

        let emailField = textFields["メールアドレス"]
        XCTAssertTrue(emailField.waitForExistence(timeout: 5), "前提：メールアドレスの欄が出ない")
        emailField.tap()
        emailField.typeText(account.email)

        let passwordField = secureTextFields["パスワード"]
        XCTAssertTrue(passwordField.waitForExistence(timeout: 5), "前提：パスワードの欄が出ない")
        passwordField.tap()
        // パスワードの欄は、改行でログインする（LoginView.swift）
        passwordField.typeText(account.password + "\n")
    }

    /// お知らせ（What's New）が出たら閉じる（出なければ何もしない）
    func dismissWhatsNewIfShown() {
        let closeButton = buttons["閉じる"]
        guard closeButton.waitForExistence(timeout: 4), closeButton.isHittable else { return }
        closeButton.tap()
    }

    /// iOS の「パスワードを保存しますか?」が出たら閉じる（出なければ何もしない）
    func dismissSavePasswordSheetIfShown() {
        let notNow = sheets.buttons.matching(NSPredicate(format: "label IN %@", ["今はしない", "Not Now"])).firstMatch
        guard notNow.waitForExistence(timeout: 3), notNow.isHittable else { return }
        notNow.tap()
    }
}
