//
//  FirstPostCardUITests.swift ⭐️
//  SoramoyouUITests
//
//  ホームの「最初の1枚」カード（まだ投稿していない人を投稿へ案内する）の UI テスト。
//  - ログイン済みで投稿 0 枚の人には、ホームにカードが出る
//  - ゲストには出ない
//  - ×で閉じると、アプリを起動し直しても同じ日は出ない
//  - 「写真から選ぶ」で投稿タブへ移る
//
//  ⚠️ 前提：Firebase Emulator（auth 9099・firestore 8080・storage 9199・プロジェクト demo-soramoyou-security）が起きていること。
//     アプリは必ず Emulator につながる（XCUIApplication.swift）。アカウントは UITestEmulatorSeeder が毎回置き直す。
//     種まきの tester は users に postsCount を持たない（＝ 0 枚）ので、カードが出る側の人として使う。
//  ⚠️ シミュレータには背面カメラが無いので「今の空を撮る」は出ない（実機で確かめる。PR の確認点）。
//

import XCTest

final class FirstPostCardUITests: XCTestCase {
    var app: XCUIApplication!

    // MARK: - 画面の目印（FirstPostCardView.swift の accessibilityIdentifier と同じ値）

    private let cardIdentifier = "FirstPostCard"
    private let dismissIdentifier = "FirstPostCardDismissButton"
    private let libraryIdentifier = "FirstPostCardLibraryButton"

    override func setUpWithError() throws {
        continueAfterFailure = false

        // Emulator を空にして、決まったアカウントと投稿を置く（uid が毎回変わるので、前の回の×の記録は効かない）
        _ = try UITestEmulatorSeeder.resetAndSeed()

        // 広告の追跡の許可（ATT）や通知の許可など、システムのダイアログが操作をふさいだら閉じる
        addUIInterruptionMonitor(withDescription: "システムのダイアログ") { alert in
            for label in ["Appにトラッキングしないように要求", "Ask App Not to Track", "許可しない", "Don’t Allow", "Don't Allow"] {
                let button = alert.buttons[label]
                if button.exists {
                    button.tap()
                    return true
                }
            }
            return false
        }

        app = XCUIApplication()
        app.launchArguments = [
            // 前のテストのログインを消し、毎回ウェルカム画面から始める（AppStoreReviewUITests と同じ）
            "UI_TESTING", "RESET_AUTH_STATE",
            // 初回のオンボーディングを飛ばす
            "-hasCompletedOnboarding", "YES",
        ]
        app.launch()
    }

    override func tearDownWithError() throws {
        app = nil
    }

    // MARK: - Tests

    /// ログイン済みで投稿 0 枚 → ホームの一番上にカードが出る
    func testCardShownForSignedInUserWithNoPosts() throws {
        performLogin(UITestEmulatorSeeder.tester)

        let card = element(cardIdentifier)
        XCTAssertTrue(card.waitForExistence(timeout: 10), "投稿 0 枚の人のホームに「最初の1枚」カードが出ない")
        XCTAssertTrue(element(libraryIdentifier).exists, "「写真から選ぶ」ボタンが無い")
        XCTAssertTrue(element(dismissIdentifier).exists, "×ボタンが無い")
    }

    /// ゲスト → カードは出ない
    func testCardHiddenForGuest() throws {
        let guestButton = buttonContaining("ゲストとして閲覧")
        XCTAssertTrue(guestButton.waitForExistence(timeout: 5), "ゲストとして閲覧のボタンが表示されない")
        guestButton.tap()
        XCTAssertTrue(app.buttons["ホーム"].firstMatch.waitForExistence(timeout: 10), "ゲストで入った後にホーム画面が表示されない")
        dismissWhatsNewIfShown()

        // 投稿カードが出るまで待ってから（＝ホームの読み込みが済んでから）、カードが無いことを見る
        XCTAssertTrue(app.otherElements["PostCard"].firstMatch.waitForExistence(timeout: 10), "ホームの投稿が表示されない")
        XCTAssertFalse(element(cardIdentifier).exists, "ゲストに「最初の1枚」カードが出ている")
    }

    /// ×で閉じる → 消える。起動し直しても同じ日は出ない
    func testDismissHidesCardForTheRestOfTheDay() throws {
        performLogin(UITestEmulatorSeeder.tester)

        let card = element(cardIdentifier)
        XCTAssertTrue(card.waitForExistence(timeout: 10), "カードが出ない")
        element(dismissIdentifier).tap()
        XCTAssertTrue(card.waitForNonExistence(timeout: 3), "×を押してもカードが消えない")

        // ログインを残したまま起動し直す（RESET_AUTH_STATE を外す）
        app.terminate()
        app.launchArguments = ["UI_TESTING", "-hasCompletedOnboarding", "YES"]
        app.launch()
        XCTAssertTrue(app.buttons["ホーム"].firstMatch.waitForExistence(timeout: 10), "起動し直した後にホーム画面が表示されない")
        dismissWhatsNewIfShown()

        // 投稿数を読みに行く時間を待ってから、出ていないことを見る（出るならこの間に出る）
        XCTAssertTrue(app.otherElements["PostCard"].firstMatch.waitForExistence(timeout: 10), "ホームの投稿が表示されない")
        XCTAssertFalse(element(cardIdentifier).waitForExistence(timeout: 3), "×で閉じた日に、起動し直したらカードがまた出た")
    }

    /// 「写真から選ぶ」→ 投稿タブへ移る（写真の選択のシートが開く）
    func testLibraryButtonMovesToPostTab() throws {
        performLogin(UITestEmulatorSeeder.tester)

        let card = element(cardIdentifier)
        XCTAssertTrue(card.waitForExistence(timeout: 10), "カードが出ない")
        element(libraryIdentifier).tap()

        // ホームから離れた（カードが無くなった）こと
        XCTAssertTrue(card.waitForNonExistence(timeout: 5), "「写真から選ぶ」を押してもホームのまま")
        // 投稿タブの「写真を選択」ボタンがある（写真の選択のシートの下にある）こと
        let selectButton = buttonContaining("写真を選択")
        XCTAssertTrue(selectButton.waitForExistence(timeout: 5), "投稿タブに移っていない")
        // ⚠️ 写真の選択（PHPicker）は別のプロセスが描くので、ここでは開いたことまでは見ない（Mac の目視で確かめる）
    }

    // MARK: - Helpers（AppStoreReviewUITests の同名の手順と同じ。あちらは private なので写している）

    /// 識別子で要素を探す（カードは中のボタンを束ねた要素なので、種類を問わず探す）
    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    /// 文字を含むボタン（アイコンと文字で 1 つになっているボタン用）
    private func buttonContaining(_ text: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", text)).firstMatch
    }

    /// ログイン（アカウントは UITestEmulatorSeeder が置いたもの）
    private func performLogin(_ account: UITestEmulatorSeeder.Account) {
        let loginButton = app.buttons["ログイン"]
        XCTAssertTrue(loginButton.waitForExistence(timeout: 5), "ウェルカム画面のログインボタンが表示されない")
        loginButton.tap()

        let emailField = app.textFields["メールアドレス"]
        XCTAssertTrue(emailField.waitForExistence(timeout: 5), "メールアドレスの欄が表示されない")
        emailField.tap()
        // キーボードが出るまで待ち、出なければもう一度だけタップしてから打つ（AppStoreReviewUITests と同じ理由）
        let keyboard = app.keyboards.firstMatch
        if !keyboard.waitForExistence(timeout: 3) {
            emailField.tap()
            XCTAssertTrue(keyboard.waitForExistence(timeout: 5), "メールアドレスの欄をタップしてもキーボードが出ない")
        }
        emailField.typeText(account.email)

        // パスワード欄は改行でログインする
        let passwordField = app.secureTextFields["パスワード"]
        XCTAssertTrue(passwordField.waitForExistence(timeout: 3), "パスワードの欄が表示されない")
        passwordField.tap()
        passwordField.typeText(account.password + "\n")

        XCTAssertTrue(app.buttons["ホーム"].firstMatch.waitForExistence(timeout: 10), "ログイン後にホーム画面が表示されない")
        dismissSavePasswordSheetIfShown(timeout: 3)
        dismissWhatsNewIfShown()
        dismissSavePasswordSheetIfShown(timeout: 1)
    }

    /// iOS の「パスワードを保存しますか?」が出ていたら「今はしない」を押して閉じる
    private func dismissSavePasswordSheetIfShown(timeout: TimeInterval) {
        let notNow = NSPredicate(format: "label IN %@", ["今はしない", "Not Now"])
        var button = app.sheets.buttons.matching(notNow).firstMatch
        if !button.waitForExistence(timeout: timeout) {
            let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
            button = springboard.buttons.matching(notNow).firstMatch
            guard button.exists else { return }
        }
        guard button.exists, button.isHittable else { return }
        button.tap()
        XCTAssertTrue(button.waitForNonExistence(timeout: 3), "パスワードの保存のシートが閉じない")
    }

    /// What's New が出ていたら閉じる（カードの×は読み上げ名が違うので、ここでは押されない）
    private func dismissWhatsNewIfShown() {
        let closeButton = app.buttons["閉じる"]
        guard closeButton.waitForExistence(timeout: 4) else { return }
        guard closeButton.exists, closeButton.isHittable else { return }
        closeButton.tap()
        XCTAssertTrue(closeButton.waitForNonExistence(timeout: 3), "What's New が閉じない")
    }
}
