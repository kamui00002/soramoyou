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
        relaunchDenyingTracking()
        submitLogin(UITestEmulatorSeeder.tester)
        XCTAssertTrue(buttons["ホーム"].firstMatch.waitForExistence(timeout: 15), "前提：ログイン後にホーム画面が出ない")

        launchArguments.removeAll { $0 == "RESET_AUTH_STATE" }
        launch()
        XCTAssertTrue(buttons["ホーム"].firstMatch.waitForExistence(timeout: 15), "前提：開き直した後にホーム画面が出ない")
        dismissWhatsNewIfShown()
    }

    /// 案内を飛ばして起動し直し、トラッキングの許可の窓に先に答えて、ウェルカム画面を押せる状態にする
    ///
    /// 答えは端末に残るので、「まだ聞いていない」に戻してから起動する。戻さないと、入れたばかりの端末でだけ窓が出る
    func relaunchDenyingTracking() {
        terminate()
        resetAuthorizationStatus(for: .userTracking)
        relaunchSkippingOnboarding()
        denyTracking()
    }

    /// OS のトラッキングの許可の窓に、「しないように要求」で答える（出なければ落とす）
    ///
    /// 窓はウェルカム画面のすぐ後に出る。答えないまま「ログイン」を押すと空振りすることがある（SkyAlbumUITests の 2027-01-01 の実走）。
    /// 起動の前に、許可を「まだ聞いていない」に戻しておくこと
    func denyTracking() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        // 窓は、ボタンでなく題名で探す。答えた後、ボタンが消えても窓の枠だけが 2 秒以上残り、
        // その間に下の画面を押しても空振りするため（同じ実走）
        let alert = springboard.alerts
            .matching(NSPredicate(format: "label CONTAINS %@ OR label CONTAINS %@", "トラッキング", "track")).firstMatch
        let denyButton = alert.buttons
            .matching(NSPredicate(format: "label CONTAINS %@ OR label CONTAINS %@", "トラッキングしない", "Not to Track")).firstMatch
        XCTAssertTrue(denyButton.waitForExistence(timeout: 30), "前提：トラッキングの許可の窓が出ない")
        close(alert, with: denyButton, orFail: "前提：トラッキングの許可の窓が閉じない")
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

    /// お知らせ（What's New）が出たら、閉じ切るまで待って閉じる（出なければ何もしない）
    ///
    /// お知らせは、ホームが出た 1.5 秒後に全画面で出る（MainTabView.swift）。Mac が重いと遅れるので、長めに待つ
    func dismissWhatsNewIfShown() {
        let closeButton = buttons["閉じる"]
        guard closeButton.waitForExistence(timeout: 8) else { return }
        close(closeButton, with: closeButton, orFail: "前提：お知らせが閉じない")
    }

    /// かぶさっている物をボタンで閉じ、消え切るまで待つ
    ///
    /// 出る動きの途中だと空振りすることがあるので、残っていればもう一度押す。
    /// 閉じる動きの途中で次へ進むと、下の画面を押す手が空振りする（SkyAlbumUITests の同じ名前の処理と同じ）
    private func close(_ cover: XCUIElement, with button: XCUIElement, orFail message: String) {
        for _ in 0 ..< 3 {
            if button.exists { button.tap() }
            if cover.waitForNonExistence(timeout: 5) { return }
        }
        XCTFail(message)
    }

    /// iOS の「パスワードを保存しますか?」が出たら閉じる（出なければ何もしない）
    func dismissSavePasswordSheetIfShown() {
        let notNow = sheets.buttons.matching(NSPredicate(format: "label IN %@", ["今はしない", "Not Now"])).firstMatch
        guard notNow.waitForExistence(timeout: 3), notNow.isHittable else { return }
        notNow.tap()
    }
}
