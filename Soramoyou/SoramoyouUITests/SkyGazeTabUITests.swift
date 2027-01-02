//
//  SkyGazeTabUITests.swift ⭐️
//  SoramoyouUITests
//
//  ログイン後の本物のタブで、「空を仰ぐ」のタブと、ギャラリーから開く検索を通しで動かす UI テスト（sky-gaze 8.1・8.2・8.5）。
//  持ち手（-SkyGazeScreen）を使う兄弟のテストは、本物のタブバーと広告を通らない。タブバー・広告との重なりは、ここだけが見る。
//
//  確かめること:
//  A. 「空を仰ぐ」のタブで開く。写真・重ね表示がタブバーに重ならない。空だけ表示でタブバーも押せなくなり、
//     消えたタブバーの場所を押すと、ホームへ移らずに戻る
//     A の広告. ホームの広告がタブバーに重ならない
//  B. ギャラリーの虫めがね → 検索 → 結果の写真 → 詳細 → いいね、で勝手に閉じない。詳細・検索の順に閉じられる
//  C. ホームをいちばん下まで送ると、終わりの文字がタブバーに隠れない
//     C の広告. 同じ所で、終わりの文字が広告に隠れない
//
//  ここでは見ていないこと:
//  - 空だけ表示にしたとき「写真の要素の枠が動かない」。要素の枠は端末と写真の形で変わるが、2026-12-27 に画素で測ると
//    写真の上下の端は動いていない（幅 375pt の正方形の写真で 104 と 479）。枠で比べると、動いていないのに赤になる
//  - 検索を閉じた後のギャラリーの位置（2026-12-27 に画像を目で見て確かめただけで、合否の検査は無い）
//
//  ⚠️ 前提：Firebase Emulator（auth 9099・firestore 8080・storage 9199・プロジェクト demo-soramoyou-security）が起きていること。
//     起きていなければ、下ごしらえが throw して落ちる（飛ばさない。FirstPostCardUITests と同じ扱い）。
//     アプリは必ず Emulator につながる（同じフォルダの XCUIApplication.swift の版を通す）。
//  ⚠️ 広告の位置を見る 2 本は、広告（テスト用）が出なければ XCTSkip で飛ばす。通信や在庫の都合で広告が出ない回を、
//     アプリの不具合の赤にも、「確かめた」の緑にもしないため。ほかの検査は、広告の有無に関係なく流れるよう、別の試験にしてある。
//  ⚠️ 広告は押さない。場所で押す・引っぱるときは、広告の枠を避ける。
//

import XCTest

final class SkyGazeTabUITests: XCTestCase {
    var app: XCUIApplication!

    // MARK: - 定数（画面の側の accessibilityIdentifier・文字と同じ値）

    /// ギャラリーの右上の虫めがね（読み上げ名は、検索の画面のボタンと同じ「検索」）
    private static let gallerySearchIdentifier = "Gallery.searchButton"
    /// 検索で当てるハッシュタグ
    private static let hashtag = "sora"
    /// 置く投稿の数（ギャラリーとホームがスクロールできる数）
    private static let postCount = 36
    /// ハッシュタグを足す投稿の数
    private static let taggedPostCount = 3
    /// 広告が出るのを待つ秒数。過ぎたら、広告の位置の試験を飛ばす
    private static let adTimeout: TimeInterval = 10

    // MARK: - Setup

    override func setUpWithError() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait

        // 縦長・横長・正方形を混ぜて置く（写真の形で、重なり方と結果のカードの高さが変わるため）
        let cycle: [UITestEmulatorSeeder.SkyGazePhotoShape] = [.portrait, .landscape, .square]
        let seeded = try UITestEmulatorSeeder.resetAndSeedSkyGaze(
            layouts: (0 ..< Self.postCount).map { [cycle[$0 % cycle.count]] }
        )
        // 下ごしらえの投稿にはハッシュタグが無く、検索で当てられないので、ここで足す
        for post in seeded.posts.prefix(Self.taggedPostCount) {
            try addHashtag(to: post.id)
        }

        app = XCUIApplication()
        app.launchArguments = [
            // 前のテストのログインを消し、毎回ウェルカム画面から始める（FirstPostCardUITests と同じ）
            "UI_TESTING", "RESET_AUTH_STATE",
            // 初回のオンボーディングを飛ばす
            "-hasCompletedOnboarding", "YES",
        ]
        // トラッキングの許可を「まだ聞いていない」に戻す。答えは端末に残るので、戻さないと、入れたばかりの端末でだけ窓が出る
        app.resetAuthorizationStatus(for: .userTracking)
        app.launch()
    }

    override func tearDownWithError() throws {
        app = nil
    }

    // MARK: - A. 「空を仰ぐ」のタブ

    /// タブで開く → 重ならない → 空だけ表示でタブバーも消える → 消えた場所を押すと戻る
    func testSkyGazeTabStaysAboveTheTabBarAndHidesIt() throws {
        performLogin(UITestEmulatorSeeder.posterA)

        let skyGazeTab = tabButton("空を仰ぐ")
        // 要素の tap() だと、ほかの物と重なったときに「押せる場所が無い」と判定される。指と同じく、タブの真ん中を場所で押す
        tapPoint(skyGazeTab.frame.midX, skyGazeTab.frame.midY)
        let like = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'SkyGazeOverlay.likeButton.'")).firstMatch
        XCTAssertTrue(like.waitForExistence(timeout: 20), "重ね表示が出ない")
        // 写真の識別子は、読めた後にだけ付く。読み込みと、出てくる動きが終わるのを待つ
        sleep(3)

        let photo = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'SkyGazeSlide.photo.'")).firstMatch
        XCTAssertTrue(photo.exists, "写真が出ていない")
        // 消えた後に押す場所にも使うので、出ているうちに枠を取っておく
        let homeTabFrame = tabButton("ホーム").frame
        XCTAssertLessThanOrEqual(
            photo.frame.maxY, homeTabFrame.minY,
            "写真がタブバーに潜っている（写真 \(photo.frame)・タブ \(homeTabFrame)）"
        )
        XCTAssertLessThanOrEqual(
            like.frame.maxY, homeTabFrame.minY,
            "重ね表示がタブバーに潜っている（いいね \(like.frame)・タブ \(homeTabFrame)）"
        )
        // 右の列でいちばん下にあるのは、お気に入りのボタン。
        // 前後のページのボタンも木に載るので、上のいいねと同じ投稿の ID で引く（画面の外の物と取り違えないため）
        let postID = like.identifier.replacingOccurrences(of: "SkyGazeOverlay.likeButton.", with: "")
        let favorite = app.buttons["SkyGazeOverlay.favoriteButton.\(postID)"]
        XCTAssertTrue(favorite.exists, "お気に入りのボタンが無い（投稿 \(postID)）")
        XCTAssertLessThanOrEqual(
            favorite.frame.maxY, homeTabFrame.minY,
            "重ね表示がタブバーに潜っている（お気に入り \(favorite.frame)・タブ \(homeTabFrame)）"
        )

        // 写真を押す → 空だけ表示。
        // 要素は木に残す決め（SkyGazeChromeUITests と同じ見方）なので、「消えた」は押せないことで見る。
        // もともと押せない判定だっただけ、の緑は、この後の「押せるように戻る」が赤になるので見分けられる
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.4)).tap()
        sleep(1)
        XCTAssertFalse(tabButton("ホーム").isHittable, "空だけ表示なのにタブバーが押せる")

        // 消えたタブバー（ホームのタブ）の場所を押す → 指は下の写真に届いて、重ね表示が戻る（ホームへは移らない）
        tapPoint(homeTabFrame.midX, homeTabFrame.midY)
        let isBack = expectation(for: NSPredicate(format: "isHittable == true"), evaluatedWith: tabButton("ホーム"))
        XCTAssertEqual(XCTWaiter.wait(for: [isBack], timeout: 5), .completed, "消えたタブバーの場所を押しても戻らない")
        XCTAssertTrue(like.waitForExistence(timeout: 3), "空を仰ぐのままでない")
    }

    /// ホームの広告が、タブバーより上にある（広告が出なければ飛ばす）
    ///
    /// タブバーは浮いていて安全領域を狭めないので、下を空ける量が効かなくなると、広告がタブバーの裏に潜る。
    func testAdStaysAboveTheTabBar() throws {
        performLogin(UITestEmulatorSeeder.posterA)

        let ad = app.webViews.firstMatch
        try skipUnlessAdAppears(ad)
        let skyGazeTabFrame = tabButton("空を仰ぐ").frame
        XCTAssertLessThanOrEqual(
            ad.frame.maxY, skyGazeTabFrame.minY,
            "広告がタブバーに重なっている（広告 \(ad.frame)・タブ \(skyGazeTabFrame)）"
        )
    }

    // MARK: - B. ギャラリーから開く検索

    /// 虫めがね → 検索 → 結果の写真 → 詳細 → いいね → 詳細を閉じる → 検索を閉じる
    ///
    /// いいねを挟むのは、いいねの状態が変わってギャラリーの側が描き直されたときに、上に重ねた検索や詳細が勝手に閉じないかを見るため。
    func testSearchOpensFromGalleryAndSurvivesALike() throws {
        performLogin(UITestEmulatorSeeder.posterA)

        // A と同じ理由で、タブの真ん中を場所で押す
        let galleryTab = tabButton("ギャラリー")
        tapPoint(galleryTab.frame.midX, galleryTab.frame.midY)
        let search = app.buttons[Self.gallerySearchIdentifier]
        XCTAssertTrue(search.waitForExistence(timeout: 10), "虫めがねが無い")

        // 先頭でなく、送った途中から開く（並びが届く前に払っても進まないので、先に待つ）
        sleep(4)
        app.swipeUp()
        sleep(3)
        search.tap()

        // 検索の題は自作の部品で navigationBars["検索"] では見つからないので、検索が開いているかは「閉じる」で見る。
        // 検索の欄を消す × も読み上げ名が「閉じる」なので、それは外す
        let close = app.buttons
            .matching(NSPredicate(format: "label == '閉じる' AND identifier != 'xmark.circle.fill'")).firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 5), "検索が開かない／閉じるが無い")
        sleep(1)

        // 検索する。後ろのギャラリーの虫めがねも同じ読み上げ名で木に残るので、それは外す
        let field = app.textFields.firstMatch
        field.tap()
        field.typeText(Self.hashtag + "\n")
        let run = app.buttons
            .matching(NSPredicate(format: "label == '検索' AND identifier != %@", Self.gallerySearchIdentifier)).firstMatch
        if run.waitForExistence(timeout: 3) {
            run.tap()
        }
        let card = app.otherElements["PostCard"].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10), "検索の結果が出ない")
        sleep(2)

        // 結果の写真を押す → 投稿の詳細（詳細にだけある「…」で見る）
        tapVisiblePhoto(in: card)
        let menu = app.buttons["PostMenuButton"]
        XCTAssertTrue(menu.waitForExistence(timeout: 8), "検索から投稿の詳細が開かない")

        // 縦長の写真だと、いいねは画面の下に隠れている。上へ送ってから探す
        app.swipeUp()
        sleep(1)
        // 詳細のいいねは、読み上げ名が「いいね」の物か、ハートの絵のどちらか。
        // 後ろの画面のいいねも木に残るので、押せる物のうち最後（いちばん手前の見込み）を選ぶ
        let like = try XCTUnwrap(
            app.buttons.matching(NSPredicate(format: "label CONTAINS 'いいね'")).allElementsBoundByIndex.last(where: { $0.isHittable })
                ?? app.images.matching(identifier: "heart").allElementsBoundByIndex.last(where: { $0.isHittable }),
            "いいねのボタンが見つからない"
        )
        // いいね済みの絵（塗りつぶしのハート）の数。後ろの画面の物も木に残るので、有無でなく、押す前より増えたかで見る。
        // 絵の名前はボタンの側に付くこともあるので、種類を絞らずに数える
        let filledHearts = app.descendants(matching: .any).matching(identifier: "heart.fill")
        let filledHeartCount = filledHearts.count
        like.tap()
        // いいねが付いたのを見てから進む（押しても付いていないのに、下の「閉じていない」が緑になるのを防ぐ）
        let isLiked = expectation(for: NSPredicate(format: "count > %d", filledHeartCount), evaluatedWith: filledHearts)
        XCTAssertEqual(XCTWaiter.wait(for: [isLiked], timeout: 10), .completed, "いいねを押しても、いいね済みの絵が増えない")
        // 勝手に閉じるなら、いいねが保存されて画面が描き直された後なので、少し待ってから見る
        sleep(3)
        XCTAssertTrue(menu.exists, "いいねの後に詳細が閉じた")

        // 詳細のシートを下へ払って閉じる → 検索は開いたまま
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1))
            .press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.95)))
        XCTAssertTrue(menu.waitForNonExistence(timeout: 5), "詳細が閉じない")
        XCTAssertTrue(close.exists, "詳細を閉じたら検索も閉じた")

        close.tap()
        XCTAssertTrue(close.waitForNonExistence(timeout: 5), "検索が閉じない")
    }

    // MARK: - C. ホームの最後

    /// ホームをいちばん下まで送ると、終わりの文字がタブバーより上に見える
    func testHomeEndTextIsNotHiddenByTheTabBar() throws {
        performLogin(UITestEmulatorSeeder.posterA)

        let endText = scrollHomeToTheEnd()
        let homeTabFrame = tabButton("ホーム").frame
        XCTAssertLessThanOrEqual(
            endText.frame.maxY, homeTabFrame.minY,
            "終わりの文字がタブバーに隠れている（文字 \(endText.frame)・タブ \(homeTabFrame)）"
        )
    }

    /// ホームをいちばん下まで送ると、終わりの文字が広告より上に見える（広告が出なければ飛ばす）
    func testHomeEndTextIsNotHiddenByTheAd() throws {
        performLogin(UITestEmulatorSeeder.posterA)

        let endText = scrollHomeToTheEnd()
        try skipUnlessAdAppears(app.webViews.firstMatch)
        guard let adFrame = lowestAdFrame() else {
            throw XCTSkip("広告が画面の中に出なかったので、広告との位置は確かめていない")
        }
        XCTAssertLessThanOrEqual(
            endText.frame.maxY, adFrame.minY,
            "終わりの文字が広告に隠れている（文字 \(endText.frame)・広告 \(adFrame)）"
        )
    }

    /// ホームをいちばん下まで送り、終わりの文字の要素を返す（見つからなければ落とす）
    private func scrollHomeToTheEnd() -> XCUIElement {
        // 投稿が届く前に払っても進まないので、先に待つ（届かなければ、下の「終わりの文字」が見つからずに落ちる）
        _ = app.otherElements["PostCard"].firstMatch.waitForExistence(timeout: 15)
        let endText = app.staticTexts["すべての投稿を表示しました"].firstMatch
        // 終わりの文字は、画面のはるか下にあるうちから木に出る（カードの LazyVStack の外にあるため）。
        // 「木にあるか」で止めると途中で終わるので、「枠が画面の中に入ったか」で止める
        let screenBottom = app.windows.firstMatch.frame.maxY
        var swipes = 0
        while !(endText.exists && endText.frame.maxY <= screenBottom), swipes < 40 {
            app.swipeUp(velocity: .fast)
            swipes += 1
        }
        // 画面に入っただけでは、タブバーや広告の裏にあることがあるので、いちばん下まで送り切る
        for _ in 0 ..< 2 {
            app.swipeUp(velocity: .fast)
        }
        sleep(2)
        XCTAssertTrue(endText.exists, "終わりの文字が見つからない（払った回数 \(swipes)）")
        return endText
    }

    // MARK: - 下ごしらえ

    /// Emulator の投稿に、検索で当たるハッシュタグを足す
    ///
    /// 宛先は UITestEmulatorSeeder の定数から作る。直前に呼ぶ下ごしらえが、同じ定数を「127.0.0.1・demo- のプロジェクト」の門に
    /// 通していて、外れていれば先に throw するので、本番へは届かない。
    /// - Parameter id: 投稿の文書の ID
    private func addHashtag(to id: String) throws {
        let base = "http://\(UITestEmulatorSeeder.host):\(UITestEmulatorSeeder.firestorePort)"
            + "/v1/projects/\(UITestEmulatorSeeder.projectID)/databases/(default)/documents/posts/\(id)"
        // updateMask を付けないと、文書がハッシュタグだけの中身に置き換わる
        var request = try URLRequest(url: XCTUnwrap(URL(string: base + "?updateMask.fieldPaths=hashtags")))
        request.httpMethod = "PATCH"
        // Emulator の管理者の口（rules を通さない）
        request.setValue("Bearer owner", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "fields": ["hashtags": ["arrayValue": ["values": [["stringValue": Self.hashtag]]]]],
        ])
        let done = expectation(description: "ハッシュタグを足す")
        var status = 0
        URLSession.shared.dataTask(with: request) { _, response, _ in
            status = (response as? HTTPURLResponse)?.statusCode ?? 0
            done.fulfill()
        }.resume()
        wait(for: [done], timeout: 10)
        XCTAssertEqual(status, 200, "ハッシュタグを足せない（\(id)）")
    }

    // MARK: - ログイン

    /// ログインし、ログインを残したままアプリを開き直す（アカウントは UITestEmulatorSeeder が置いたもの）
    ///
    /// 開き直すのは、ログインの直後に、どのボタンも押せない判定になることがあるため
    /// （写らない形で残ったパスワード保存の案内が、画面全体の指を受けている見込み）。
    private func performLogin(_ account: UITestEmulatorSeeder.Account) {
        app.denyTracking()
        let loginButton = app.buttons["ログイン"]
        XCTAssertTrue(loginButton.waitForExistence(timeout: 15), "ウェルカム画面のログインボタンが表示されない")
        loginButton.tap()

        let emailField = app.textFields["メールアドレス"]
        XCTAssertTrue(emailField.waitForExistence(timeout: 5), "メールアドレスの欄が表示されない")
        emailField.tap()
        // キーボードが出なければ、もう一度だけタップしてから打つ（AppStoreReviewUITests と同じ理由）
        if !app.keyboards.firstMatch.waitForExistence(timeout: 3) {
            emailField.tap()
        }
        emailField.typeText(account.email)

        // 起動直後の重いときは 1 回では入力の印が移らないことがあるので、移るまで 3 回まで押す
        let passwordField = app.secureTextFields["パスワード"]
        for _ in 0 ..< 3 {
            passwordField.tap()
            sleep(1)
            if (passwordField.value(forKey: "hasKeyboardFocus") as? Bool) == true {
                break
            }
        }
        // パスワード欄は改行でログインする
        passwordField.typeText(account.password + "\n")
        XCTAssertTrue(tabButton("ホーム").waitForExistence(timeout: 20), "ログイン後にホーム画面が表示されない")
        // お知らせは、ここでは閉じない（上の理由で押せないことがある）。閉じなければ、開き直した後にもう一度出る。
        // パスワードの保存の案内は遅れて出ることもあるので、2 回見る
        dismissSystemSheets()
        dismissSystemSheets()
        sleep(2)

        // ログインを残したまま開き直す（RESET_AUTH_STATE を外す）
        app.terminate()
        app.launchArguments = ["UI_TESTING", "-hasCompletedOnboarding", "YES"]
        app.launch()
        XCTAssertTrue(tabButton("ホーム").waitForExistence(timeout: 30), "開き直した後にホーム画面が表示されない")
        dismissSystemSheets()
        app.dismissWhatsNewIfShown()
        sleep(2)
    }

    /// パスワードの保存・広告の追跡・通知の許可など、システムの案内が出ていれば、断るほうを押して閉じる
    private func dismissSystemSheets() {
        // パスワードの保存のシートは、アプリの画面の木の中に出ることがある（AppStoreReviewUITests と同じ）
        let notNow = NSPredicate(format: "label IN %@", ["今はしない", "Not Now"])
        let inApp = app.sheets.buttons.matching(notNow).firstMatch
        if inApp.waitForExistence(timeout: 3) {
            inApp.tap()
        }
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for label in ["今はしない", "Not Now", "Appにトラッキングしないように要求", "Ask App Not to Track", "許可しない", "Don’t Allow"] {
            let button = springboard.buttons[label]
            if button.exists {
                button.tap()
            }
        }
    }

    // MARK: - 部品

    /// 画面の下のタブのボタン（タブバーは自作で `app.tabBars` に入らないので、名前で探す。AppStoreReviewUITests と同じ）
    private func tabButton(_ title: String) -> XCUIElement {
        app.buttons[title].firstMatch
    }

    /// 画面の場所（pt）を押す
    private func tapPoint(_ x: CGFloat, _ y: CGFloat) {
        app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y)).tap()
    }

    /// 広告が決めた秒数のうちに出なければ、試験を飛ばす（緑にも赤にもしない）
    private func skipUnlessAdAppears(_ ad: XCUIElement) throws {
        guard ad.waitForExistence(timeout: Self.adTimeout) else {
            throw XCTSkip("広告が出なかったので確かめていない（\(Int(Self.adTimeout)) 秒待った）")
        }
    }

    /// 画面の中にある広告のうち、上の端がいちばん下の物の枠（無ければ nil）
    ///
    /// 全面の画面の後ろに残っている広告も木に出るので、並び順でなく場所で選ぶ。
    /// - Parameter top: これより上から始まる広告は、後ろの画面の物として外す
    private func lowestAdFrame(below top: CGFloat = 0) -> CGRect? {
        app.webViews.allElementsBoundByIndex.map(\.frame)
            .filter { $0.height > 0 && $0.minY >= top && $0.minY < app.frame.height }
            .max { $0.minY < $1.minY }
    }

    /// 検索の結果のカードの写真を、広告に当たらない所で押す
    ///
    /// 小さい画面では結果の見える範囲が狭く、写真がほとんど見えない。結果の並びを少しずつ上へ送り、写真が見えてから押す。
    /// - Parameter card: 結果の先頭のカード
    private func tapVisiblePhoto(in card: XCUIElement) {
        // 結果の並びの上の端＝検索の条件の下の線（「検索条件をクリア」の下の余白 12pt と線 1pt の下）。
        // ボタンが無ければ、まだ送っていないカードの上の端で代える
        let clear = app.buttons["検索条件をクリア"].firstMatch
        let listTop = clear.exists ? clear.frame.maxY + 13 : card.frame.minY
        // 下の端＝広告の上。広告が木に無い回も、後から出た広告を押さないよう、広告の高さ 50pt と安全領域の分（合わせて 90pt）を避ける
        let bottom = lowestAdFrame(below: listTop)?.minY ?? (app.frame.maxY - 90)
        let listHeight = bottom - listTop
        guard listHeight >= 30 else {
            XCTFail("結果の並びが見えていない（\(listTop)〜\(bottom)）")
            return
        }
        for _ in 0 ..< 8 {
            // 投稿者のアイコンなどの小さい絵を、写真と取り違えない
            guard let photo = card.images.allElementsBoundByIndex.first(where: { $0.frame.height > 100 }) else { break }
            // 見えている範囲＝写真と、結果の並びの見える範囲の重なり
            let visibleTop = max(photo.frame.minY, listTop)
            let visibleBottom = min(photo.frame.maxY, bottom)
            if visibleBottom - visibleTop >= 24 {
                tapPoint(photo.frame.midX, min(visibleTop + 60, (visibleTop + visibleBottom) / 2))
                return
            }
            // 引っぱり始めも終わりも、結果の並びの中に収める（上の検索のボタンの所は、引っぱっても並びが動かない）。
            // 送る量は見える高さの半分まで。最後に指を止め、勢いで写真を通り越さないようにする
            let from = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: photo.frame.midX, dy: bottom - 10))
            let to = from.withOffset(CGVector(dx: 0, dy: -min(40, listHeight / 2)))
            from.press(forDuration: 0.05, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.3)
            sleep(1)
        }
        XCTFail("カードの写真が見える所に来ない")
    }
}
