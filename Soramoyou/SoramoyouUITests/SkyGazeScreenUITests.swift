//
//  SkyGazeScreenUITests.swift ⭐️
//  SoramoyouUITests
//
//  「空を仰ぐ」の本物の画面（SkyGazeView）を、手元の Firebase Emulator に置いた投稿と写真で通しで動かす UI テスト（sky-gaze 5.4）。
//  起動の引数 -SkyGazeScreen で ContentView の代わりに出る持ち手（SkyGazeScreenSampleView）を使う。見る人はゲストに固定。
//  色の見本（-SkyGazePreview）・写真の見本（-SkyGazePhotoSample）と、その UI テストには触らない。
//
//  確かめること:
//  ① 開くと写真が出て、縦に払うと次の空へ 1 枚だけ進み、その写真が出る
//  ② 複数枚の投稿で 2 枚目を見る → 隣の空へ行って戻る → 1 枚目に戻っている（本物の画面で isCurrentPage が繋がっている）
//  ③ 先読みしている URL が「次の 2 ページの、投稿のページの 1 枚目」と合う（開いたとき・進んだ・戻った）。
//     「画面を外す」で 0 になる
//  ④ 100 回続けて払う。20・50・80・100 回目で「キャッシュを空に」を押し、落ち着いてからメモリを読む（画面の木はそのまま）。
//     4 点の「空にした後」の最大と最小の差が 10MB 以内（仮の数。利用者と決めた。向きは両方）。生の数（空にする前）と時刻もログに残す。
//     途中で落ちない・払うたびに 1 枚ずつ止まる
//     - 読む順を固定し（起動の引数 -SkyGazeScreenFixedOrder）、測る位置と前後 2 ページずつを横長 1 枚の投稿にそろえる（指揮の決定 (A)）。
//       画面の木に載る写真が 4 点で同じになるようにするため。そろっていたかは、持ち手の計測「前後」と、置いた表（見た順・計測の「次」）の
//       2 つで確かめ、違えばメモリより先に落とす（見張り役）
//     - 空にする前に、先読みが 2 件とも読み終わるのを待ち、さらに少し待つ（遅れて届く先読みが、空にした後のキャッシュへ入り直さないため）
//     - 最初（1 枚目が出た直後）と最後（100 回目の判定の値を読んだ後）に 1 回ずつ、画面を木から外して空にして測る
//       （記録だけ・判定には使わない。「画面の外に残り続ける分」の参考）。最初の 1 回の後は、画面を戻してから払い始める
//  ⑤ 少ない件数（3 件）で 1 巡 →「新しい順番で見る」が出る → 押すと写真が出る（先読みも付いてくる）
//
//  ①②③⑤は読む順を固定しない（本番と同じランダムな読み方。ID の並びのランダムな位置から読み、20 件の中で並べ替える）ので、
//  どの投稿が何番目に来るかには頼らない。今のページ・次の 2 ページ・ページの数・先読みは、持ち手の計測（SkyGazeScreenSample.*）で読み、
//  投稿の写真の数と URL は、下ごしらえ（UITestEmulatorSeeder.resetAndSeedSkyGaze）が返した表で引く。
//
//  ⚠️ 前提：Firebase Emulator（auth 9099・firestore 8080・storage 9199・プロジェクト demo-soramoyou-security）が起きていること。
//     起きていなければ、下ごしらえが throw して試験は落ちる（飛ばさない。FirstPostCardUITests と同じ扱い）。
//     アプリは必ず Emulator につながる（同じフォルダの XCUIApplication.swift の版を通す）。持ち手は Emulator に繋がっていなければ
//     読まずに止まり、「Emulator に繋がっていません」を出す。そのときは、ここで見つけて落とす。
//

import XCTest

final class SkyGazeScreenUITests: XCTestCase {
    var app: XCUIApplication!
    /// 下ごしらえで置いた投稿（ID で、写真の数と URL を引く）
    private var seeded: UITestEmulatorSeeder.SkyGazeSeeded!

    // MARK: - 定数（SoramoyouApp.swift・SkyGazeScreenSampleView.swift・SkyGazeView.swift・SkyGazeSlideView.swift と同じ値）

    /// 本物の画面の通しを出す起動の引数
    private static let screenArgument = "-SkyGazeScreen"
    /// 読む順を固定する起動の引数（④ だけ。ID の昇順＝置いた順に読む）
    private static let fixedOrderArgument = "-SkyGazeScreenFixedOrder"
    /// 持ち手の計測・ボタンの識別子の頭
    private static let hudPrefix = "SkyGazeScreenSample."
    /// 「Emulator に繋がっていません」の識別子
    private static let notConnectedIdentifier = "SkyGazeScreenSample.notConnected"
    /// 1 巡した後の「新しい順番で見る」の識別子
    private static let newRoundButtonIdentifier = "SkyGazeView.newRoundButton"
    /// 計測の「今」「次」に出る、1 巡した印のページの名前
    private static let finishedLabel = "finished"
    /// 計測の「次」「先読みの URL」が空のときの文字
    private static let noneLabel = "none"

    /// 100 回の通しで、メモリを測る払いの回数（読む順を固定するので、並びの位置＝置いた順の番号と同じ）
    private static let memoryCheckpoints = [20, 50, 80, 100]
    /// 100 回の通しの、払う回数
    private static let swipeCountForMemory = 100
    /// 測る位置の前後に、同じ形（横長 1 枚）にそろえるページの数（前と後ろにそれぞれ 2。持ち手の計測の「前後」と同じ範囲）
    private static let uniformRadius = 2
    /// 測る位置での先読みの数（次の 2 ページがどちらも横長 1 枚の投稿なので、1 枚目が 2 件）
    private static let prefetchCountAtCheckpoint = 2
    /// 先読みが読み終わった後、「キャッシュを空に」を押すまでに待つ秒数（1 秒）
    ///
    /// 読み終えた知らせの後も、画面の写真（KFImage）が同じ写真をキャッシュから取り出して描き終えるまでに少し間がある見込み。
    /// その間に空にすると、取り出し直した写真がまた入り、数が 1 枚分動きうるので、短く待ってそろえる（秒数は見込みで、測っていない）。
    private static let preClearSettleSeconds: TimeInterval = 1
    /// 4 点（20・50・80・100 回目）の「キャッシュを空にした後」のメモリの、最大と最小の差の上限（MB。仮の数。利用者と決めた 10）
    private static let memoryDifferenceLimitMB: Double = 10

    /// 3 枚の投稿の写真の形（②③で使う）
    private static let threePhotoShapes: [UITestEmulatorSeeder.SkyGazePhotoShape] = [.landscape, .portrait, .square]

    // MARK: - Setup

    override func setUpWithError() throws {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    override func tearDownWithError() throws {
        app = nil
        seeded = nil
    }

    // MARK: - ① 開くと写真が出て、縦に払うと次の空へ進む

    func testOpeningShowsAPhotoAndSwipingUpMovesToTheNextSky() throws {
        // 1 枚の投稿（形違い）と 2 枚の投稿を混ぜる
        try seedAndLaunch([[.landscape], [.portrait], [.landscape, .square], [.panorama]])
        var log: [String] = []

        // 開くと、置いた投稿のどれかが今のページになり、その写真が画面に出る
        let first = try waitForCurrentPost()
        XCTAssertEqual(hud("index").label, "0", "開いたときの位置が先頭でない")
        try waitForPhotoOnScreen(of: first)
        log.append("開いたとき: \(describe(first))")
        attachScreenshot(name: "開いたとき")

        // 上へ払うと、次のページへ 1 枚だけ進み、その投稿の写真が画面に出る
        let nextLabel = try swipeUpToNextPage()
        XCTAssertNotEqual(nextLabel, first.id, "払っても同じ投稿のまま")
        let next = try XCTUnwrap(seeded.post(id: nextLabel), "次のページが、置いた投稿でない: \(nextLabel)")
        try waitForPhotoOnScreen(of: next)
        log.append("1 回払った後: \(describe(next))")
        attachScreenshot(name: "1 回払った後")
        attach(log, name: "見た空")
    }

    // MARK: - ② 複数枚の投稿で 2 枚目 → 隣の空 → 戻ると 1 枚目

    func testComingBackFromTheNextSkyShowsTheFirstPhotoAgain() throws {
        // 全部 3 枚の投稿にする（どれが最初に来ても、複数枚の投稿になる）
        try seedAndLaunch(Array(repeating: Self.threePhotoShapes, count: 3))

        let post = try waitForCurrentPost()
        // 見張り役: 置いた投稿の表で、本当に 3 枚の投稿を見ている
        XCTAssertEqual(post.photoCount, 3, "見張り: 今の投稿が 3 枚の投稿でない")
        let dots = element("SkyGazeSlide.photoDots.\(post.id)")
        XCTAssertTrue(dots.waitForExistence(timeout: 20), "3 枚の投稿にドットが出ない")
        XCTAssertTrue(waitForLabel(dots, "3 枚中 1 枚目"), "開いたときに 1 枚目でない（今: \(dots.label)）")
        try waitForPhotoOnScreen(of: post, number: 1)

        // 2 枚目を見る
        app.swipeLeft()
        XCTAssertTrue(waitForLabel(dots, "3 枚中 2 枚目"), "横に払っても 2 枚目にならない（今: \(dots.label)）")
        try waitForPhotoOnScreen(of: post, number: 2)
        attachScreenshot(name: "2 枚目")

        // 縦に、隣の空へ行って、戻る
        let neighbor = try swipeUpToNextPage()
        XCTAssertNotEqual(neighbor, post.id, "隣の空へ行けていない")
        try swipeDownToPreviousPage(expected: post.id)

        // 1 枚目に戻っている（ドットだけでなく、画面に出ている写真でも見る）
        XCTAssertTrue(waitForLabel(dots, "3 枚中 1 枚目"), "隣の空から戻ったのに 1 枚目に戻っていない（今: \(dots.label)）")
        try waitForPhotoOnScreen(of: post, number: 1)
        attachScreenshot(name: "戻った後（1 枚目）")
    }

    // MARK: - ③ 先読み

    func testPrefetchFollowsTheNextTwoPagesAndStopsWhenTheScreenIsRemoved() throws {
        // 全部 3 枚の投稿を 5 件（先読みは 1 枚目だけで、2・3 枚目は先読みしないことも見る）
        try seedAndLaunch(Array(repeating: Self.threePhotoShapes, count: 5))
        var log: [String] = []

        // 開いたとき（まだ 1 回も払っていない＝止まった知らせは 1 回も来ていない）。
        // 最初のまとまりの大きさ（読む位置がランダム）で、次の投稿は 1 件か 2 件
        let first = try waitForCurrentPost()
        try waitForPhotoOnScreen(of: first)
        try log.append(waitForPrefetchMatchingNextPages(step: "開いたとき"))
        XCTAssertGreaterThanOrEqual(try prefetchCount(), 1, "開いたときの先読みが 0（止まった知らせにだけ繋いでいる見込み）")

        // 1 つ進む。読み足しで並びがそろう（5 件と 1 巡した印＝6 ページ）のを待ってから比べる
        _ = try swipeUpToNextPage()
        XCTAssertTrue(waitForLabel(hud("pageCount"), "6", timeout: 20), "並びがそろわない（ページの数: \(hud("pageCount").label)）")
        try log.append(waitForPrefetchMatchingNextPages(step: "1 つ進んだ（位置 1）"))
        XCTAssertEqual(try prefetchCount(), 2, "次の 2 ページがどちらも投稿なのに、先読みが 2 でない")

        // 位置 2 → 次の 2 ページは投稿 → 2
        let thirdLabel = try swipeUpToNextPage()
        try log.append(waitForPrefetchMatchingNextPages(step: "位置 2"))
        XCTAssertEqual(try prefetchCount(), 2, "位置 2 で先読みが 2 でない")

        // 位置 3 → 次の 2 ページは「5 件目」と「1 巡した印」→ 1（印の先の写真を補わない）
        _ = try swipeUpToNextPage()
        try log.append(waitForPrefetchMatchingNextPages(step: "位置 3"))
        XCTAssertEqual(try prefetchCount(), 1, "次が投稿 1 件と 1 巡した印なのに、先読みが 1 でない")

        // 戻る → 位置 2 → また 2（戻っても付いてくる）
        try swipeDownToPreviousPage(expected: thirdLabel)
        try log.append(waitForPrefetchMatchingNextPages(step: "戻って位置 2"))
        XCTAssertEqual(try prefetchCount(), 2, "戻った位置 2 で先読みが 2 でない")
        let current = try XCTUnwrap(seeded.post(id: thirdLabel))
        try waitForPhotoOnScreen(of: current)

        // 「画面を外す」→ 先読みが全部止まって 0 になる
        setScreenAttached(false)
        XCTAssertTrue(waitForLabel(hud("prefetchCount"), "0"), "画面を外しても、先読みが 0 にならない（\(hud("prefetchCount").label)）")
        XCTAssertEqual(hud("prefetchURLs").label, Self.noneLabel, "画面を外しても、先読みの URL が残っている")
        // 見張り役: 画面が本当に木から外れた（今のページの写真が消えた）
        let photo = element(photoIdentifier(of: current, number: 1))
        XCTAssertTrue(photo.waitForNonExistence(timeout: 10), "「画面を外す」を押しても、画面が木に残っている")
        log.append("画面を外した後: 先読み 0 件")
        attach(log, name: "先読み")
    }

    // MARK: - ④ 100 回続けて払う

    func testHundredSwipesKeepMemoryFlatAndStopOnePageAtATime() throws {
        // 読む順を固定し、測る位置（払った回数＝並びの位置）と前後 2 ページずつを、横長 1 枚の投稿にそろえて置く
        try seedAndLaunch(
            UITestEmulatorSeeder.skyGazeStandardLayouts(
                landscapeOnlyAround: Self.memoryCheckpoints,
                radius: Self.uniformRadius
            ),
            fixedOrder: true
        )
        var log: [String] = []
        var pressNumber = 0

        let first = try waitForCurrentPost()
        // 見張り役: 読む順が固定されている（置いた順の先頭から読んでいる。固定が効いていなければ、ここでほぼ外れる）
        XCTAssertEqual(first.id, seeded.posts.first?.id, "読む順が固定されていない（置いた順の先頭から読んでいない）")
        try waitForPhotoOnScreen(of: first)

        // 最初（1 枚目が出た直後）: 画面を木から外して測る（記録だけ・判定には使わない）→ 戻してから払い始める
        pressNumber += 1
        try log.append(measureWithScreenDetached(step: "最初（1 枚目が出た直後）", pressNumber: pressNumber))
        setScreenAttached(true)
        try waitForPhotoOnScreen(of: first)

        // 見た順のページ（測る位置の前 2 ページの形を、置いた表で確かめるのと、ログに使う）
        var visited = [first.id]
        // 4 点の、空にした後のメモリ（MB。払った回数の順）
        var clearedMemory: [(swipe: Int, megabytes: Double)] = []

        for swipe in 1 ... Self.swipeCountForMemory {
            // 払うたびに、次のページへ 1 枚だけ進んだことを見る（1 枚に止まる。swipeUpToNextPage の中）
            let label = try swipeUpToNextPage()
            visited.append(label)
            guard Self.memoryCheckpoints.contains(swipe) else { continue }

            // 今のページの写真が出てから測る（読み込みの途中で測らない）
            let post = try XCTUnwrap(seeded.post(id: label), "\(swipe) 回目: 今のページが置いた投稿でない: \(label)")
            try waitForPhotoOnScreen(of: post)
            // 見張り役: 測る位置と前後 2 ページずつが、全部横長 1 枚の投稿（違えば木に載る写真の量が違うので、メモリより先にここで落とす）
            let around = assertUniformAround(swipe: swipe, visited: visited)
            // 遅れて届く先読みが、空にした後のキャッシュへ入り直さないよう、先読みが読み終わるのを待ってから空にする
            waitForPrefetchToSettle(swipe: swipe)

            pressNumber += 1
            let memory = try clearCacheAndReadMemory(pressNumber: pressNumber)
            clearedMemory.append((swipe: swipe, megabytes: memory.cleared))
            log.append(
                "\(swipe) 回目 \(timeText())（位置 \(hud("index").label)）: 空にする前 \(memory.raw)MB・空にした後 \(memory.cleared)MB"
                    + "・前後 \(around)・前 \(describe(label: visited[visited.count - 2]))・今 \(describe(post))・次 \(describeNext())"
            )
            // 途中で落ちていない
            XCTAssertEqual(app.state, .runningForeground, "\(swipe) 回目でアプリが前に出ていない（落ちた見込み）")
        }

        // 判定: 4 点の、空にした後のメモリの最大と最小の差（向きは両方）
        let values = clearedMemory.map(\.megabytes)
        XCTAssertEqual(values.count, Self.memoryCheckpoints.count, "4 点そろって測れていない")
        let spread = (values.max() ?? 0) - (values.min() ?? 0)
        let spreadText = String(format: "%.1f", spread)
        let valuesText = clearedMemory.map { point in "\(point.swipe) 回目 \(point.megabytes)MB" }.joined(separator: "・")
        log.append("4 点の空にした後の最大と最小の差: \(spreadText)MB（上限 \(Self.memoryDifferenceLimitMB)MB）")
        attach(log, name: "メモリ（4 点）")

        // 最後（100 回目の判定の値を読んだ後）: 画面を木から外して測る（記録だけ・判定には使わない。「画面の外に残り続ける分」の参考）
        pressNumber += 1
        try log.append(measureWithScreenDetached(step: "最後（100 回目を測った後）", pressNumber: pressNumber))
        attach(log, name: "メモリ（画面を外して測った分も含む）")

        XCTAssertLessThanOrEqual(
            spread,
            Self.memoryDifferenceLimitMB,
            "4 点（20・50・80・100 回目）の、キャッシュを空にした後のメモリの最大と最小の差が \(spreadText)MB（上限 \(Self.memoryDifferenceLimitMB)MB）。値: \(valuesText)"
        )
        XCTAssertEqual(app.state, .runningForeground, "100 回払った後に、アプリが前に出ていない")
    }

    // MARK: - ⑤ 1 巡 →「新しい順番で見る」

    func testFinishingARoundShowsTheNewRoundButtonAndItShowsPhotosAgain() throws {
        try seedAndLaunch([[.landscape], [.portrait], [.square]])

        let first = try waitForCurrentPost()
        try waitForPhotoOnScreen(of: first)
        var visited = [first.id]

        // 1 巡した印まで払う（3 件なので 3 回で着く。上限は余裕を見て 6 回）
        var label = first.id
        for _ in 0 ..< 6 where label != Self.finishedLabel {
            label = try swipeUpToNextPage()
            visited.append(label)
        }
        XCTAssertEqual(label, Self.finishedLabel, "6 回払っても 1 巡した印に着かない（見た順: \(visited)）")
        // 1 巡する前に同じ投稿は出ない・3 件とも 1 回ずつ見た
        XCTAssertEqual(visited.count, 4, "1 巡した印までのページの数が違う（見た順: \(visited)）")
        XCTAssertEqual(Set(visited.dropLast()), Set(seeded.posts.map(\.id)), "1 巡で 3 件とも 1 回ずつ見ていない（見た順: \(visited)）")
        XCTAssertEqual(hud("pageCount").label, "4", "並びが 3 件と 1 巡した印になっていない")

        let button = element(Self.newRoundButtonIdentifier)
        XCTAssertTrue(button.waitForExistence(timeout: 10), "1 巡した後に「新しい順番で見る」が出ない")
        XCTAssertEqual(button.label, "新しい順番で見る")
        attachScreenshot(name: "1 巡した後")

        // 押すと、新しい順番で最初から読み、写真が出る
        button.tap()
        let post = try waitForCurrentPost()
        XCTAssertEqual(hud("index").label, "0", "新しい順番の位置が先頭でない")
        try waitForPhotoOnScreen(of: post)
        XCTAssertTrue(button.waitForNonExistence(timeout: 5), "新しい順番になったのに「新しい順番で見る」が残っている")
        // 並びの置き換えは止まった知らせなしで届くが、先読みも付いてくる
        let line = try waitForPrefetchMatchingNextPages(step: "新しい順番")
        XCTAssertGreaterThanOrEqual(try prefetchCount(), 1, "新しい順番で、先読みが 0（並びの置き換えに付いてきていない）")
        attach(["見た順: \(visited)", line], name: "1 巡")
        attachScreenshot(name: "新しい順番")
    }

    // MARK: - VoiceOver の入れ物（6.6・要件 13.1）

    /// 本物の画面（SkyGazeView）でも、今のページに VoiceOver の「次の空」「前の空」の入れ物が付いている（取り付けの見張り）
    ///
    /// 読む順を固定し（置いた順＝ID の昇順の先頭から読む）、種の 1 枚目の投稿のページで、入れ物 "SkyGazeVoiceOver.page.<その ID>" を探す。
    /// 種と入口は今ある試験と同じ（新しい種は足さない）。操作の中身は単体の試験（SkyGazeVoiceOverPagingTests）が見る。
    func testCurrentPageHasTheVoiceOverContainer() throws {
        try seedAndLaunch([[.landscape], [.portrait], [.square]], fixedOrder: true)
        let firstSeeded = try XCTUnwrap(seeded.posts.first, "種が置けていない")
        let current = try waitForCurrentPost()
        XCTAssertEqual(current.id, firstSeeded.id, "読む順の固定が効いていない（今: \(current.id)・種の 1 枚目: \(firstSeeded.id)）")
        XCTAssertTrue(
            element("SkyGazeVoiceOver.page.\(firstSeeded.id)").waitForExistence(timeout: 10),
            "本物の画面の今のページに、VoiceOver の入れ物（SkyGazeVoiceOver.page.\(firstSeeded.id)）が無い"
        )
    }

    // MARK: - 起動

    /// Emulator を空にして投稿を置き、持ち手を起動する。持ち手の計測が出るまで待つ
    ///
    /// Emulator に届かなければ、下ごしらえが throw して落ちる（飛ばさない）。
    /// アプリが Emulator に繋がっていなければ、持ち手が「繋がっていません」を出すので、それを見つけて落とす。
    /// - Parameters:
    ///   - layouts: 投稿ごとの写真の形
    ///   - fixedOrder: 読む順を固定するか（④ だけ。ID の昇順＝置いた順に読む）。固定しなければ本番と同じランダムな読み方
    private func seedAndLaunch(_ layouts: [[UITestEmulatorSeeder.SkyGazePhotoShape]], fixedOrder: Bool = false) throws {
        seeded = try UITestEmulatorSeeder.resetAndSeedSkyGaze(layouts: layouts)

        app = XCUIApplication()
        var arguments = [
            // 前のテストのログインを消してから始める（FirstPostCardUITests と同じ）。持ち手はゲストとして読むが、
            // Firebase の部品は端末に残ったログインの印をそのまま使うため（残っていると Emulator の読みが失敗しうる）
            "UI_TESTING", "RESET_AUTH_STATE",
            Self.screenArgument,
        ]
        if fixedOrder {
            arguments.append(Self.fixedOrderArgument)
        }
        app.launchArguments = arguments
        app.launch()

        let phase = hud("phase")
        let notConnected = element(Self.notConnectedIdentifier)
        let appeared = waitUntil(timeout: 30) { phase.exists || notConnected.exists }
        XCTAssertTrue(appeared, "持ち手の画面が出ない（\(Self.screenArgument) が効いていない）")
        XCTAssertFalse(notConnected.exists, "アプリが Emulator に繋がっていない（持ち手が読まずに止まった）")
    }

    // MARK: - 払う

    /// 次のページがあるのを待ってから上へ 1 回払い、次のページへ 1 枚だけ進んだことを確かめる
    ///
    /// 「1 枚だけ」は、払う前の計測の「次」の 1 つ目に止まり、位置がちょうど 1 増えたことで見る（2 枚飛んだら、次の 1 つ目に止まらない）。
    /// - Returns: 進んだ先のページの名前（投稿の ID か finished・loadFailed）
    private func swipeUpToNextPage() throws -> String {
        let next = hud("next")
        XCTAssertTrue(
            waitUntil(timeout: 20) { next.label != Self.noneLabel && !next.label.isEmpty },
            "次のページが来ない（今: \(hud("current").label)・次: \(next.label)）"
        )
        let expected = try XCTUnwrap(next.label.split(separator: ",").first.map(String.init), "次のページが読めない: \(next.label)")
        let indexBefore = try XCTUnwrap(Int(hud("index").label), "位置が読めない: \(hud("index").label)")

        app.swipeUp()

        let current = hud("current")
        XCTAssertTrue(
            waitUntil(timeout: 15) { current.label == expected },
            "払った後に、次のページ（\(expected)）に止まらない（今: \(current.label)・位置: \(hud("index").label)）"
        )
        XCTAssertEqual(hud("index").label, "\(indexBefore + 1)", "1 回の払いで、1 枚だけ進んでいない")
        return expected
    }

    /// 下へ 1 回払い、前のページへ 1 枚だけ戻ったことを確かめる
    /// - Parameter expected: 戻る先のページの名前
    private func swipeDownToPreviousPage(expected: String) throws {
        let indexBefore = try XCTUnwrap(Int(hud("index").label), "位置が読めない: \(hud("index").label)")

        app.swipeDown()

        let current = hud("current")
        XCTAssertTrue(
            waitUntil(timeout: 15) { current.label == expected },
            "下へ払った後に、前のページ（\(expected)）に止まらない（今: \(current.label)・位置: \(hud("index").label)）"
        )
        XCTAssertEqual(hud("index").label, "\(indexBefore - 1)", "1 回の払いで、1 枚だけ戻っていない")
    }

    // MARK: - 読み取り

    /// 状態が ready で、今のページが置いた投稿のどれかになるまで待ち、その投稿を返す
    private func waitForCurrentPost(timeout: TimeInterval = 30) throws -> UITestEmulatorSeeder.SkyGazeSeededPost {
        let phase = hud("phase")
        let current = hud("current")
        let ready = waitUntil(timeout: timeout) {
            phase.label == "ready" && self.seeded.post(id: current.label) != nil
        }
        XCTAssertTrue(ready, "投稿のページにならない（状態: \(phase.label)・今: \(current.label)）")
        return try XCTUnwrap(seeded.post(id: current.label), "今のページが置いた投稿でない: \(current.label)")
    }

    /// 投稿の、渡した枚目の写真の識別子（1 枚の投稿は枚目の番号を付けない＝5.2 のまま）
    private func photoIdentifier(of post: UITestEmulatorSeeder.SkyGazeSeededPost, number: Int) -> String {
        post.photoCount > 1 ? "SkyGazeSlide.photo.\(post.id).\(number)" : "SkyGazeSlide.photo.\(post.id)"
    }

    /// 投稿の、渡した枚目の写真が読めて、画面の中に出ていることを確かめる
    ///
    /// 写真の識別子は、読めた後にだけ付く（SkyGazeSlideView）。だから「ある」は「Emulator から読めた」でもある。
    /// 縦のページ送りが持っている隣のページの写真（画面の外）を取り違えないよう、枠の真ん中が画面の中にあることも見る。
    private func waitForPhotoOnScreen(of post: UITestEmulatorSeeder.SkyGazeSeededPost, number: Int = 1) throws {
        let photo = element(photoIdentifier(of: post, number: number))
        XCTAssertTrue(photo.waitForExistence(timeout: 30), "\(post.id) の \(number) 枚目の写真が出ない（読めない・まだ読めていない）")
        let screen = app.windows.firstMatch.frame
        let frame = photo.frame
        XCTAssertTrue(
            screen.contains(CGPoint(x: frame.midX, y: frame.midY)),
            "\(post.id) の \(number) 枚目の写真が画面の外にある（枠 \(frame)・画面 \(screen)）"
        )
    }

    /// 計測の「次」から、先読みするはずの URL（投稿のページの 1 枚目だけ。今のページに近い順）を作る
    ///
    /// 1 巡した・続きを読めない、の印のページは写真が無いので飛ばす（その先から補わない）。
    /// 置いた投稿でも印でもない名前が来たら、何も確かめずに通さないよう、落とす。
    private func expectedPrefetchURLs(nextLabel: String) -> [String] {
        guard nextLabel != Self.noneLabel else { return [] }
        return nextLabel.split(separator: ",").compactMap { part in
            let name = String(part)
            if let post = seeded.post(id: name) {
                return post.photoURLs.first
            }
            XCTAssertTrue(name == Self.finishedLabel || name == "loadFailed", "計測の「次」に、置いていない投稿がある: \(name)")
            return nil
        }
    }

    /// 計測の先読みの URL を、並びのまま配列にする（無ければ空）
    private func prefetchedURLs() -> [String] {
        let label = hud("prefetchURLs").label
        guard label != Self.noneLabel else { return [] }
        return label.split(separator: " ").map(String.init)
    }

    /// 計測の先読みの数
    private func prefetchCount() throws -> Int {
        try XCTUnwrap(Int(hud("prefetchCount").label), "先読みの数が読めない: \(hud("prefetchCount").label)")
    }

    /// 先読みの URL が、計測の「次」から作った URL と、並びまで同じになるまで待つ
    ///
    /// 「次」と先読みは、読み足しや止まった後に少し遅れてそろうので、両方を何度も読み直して比べる。
    /// 呼ぶ場面はどこも「次」があるはずなので、「次」が無い（none）間は一致とみなさない
    /// （最初のまとまりが 1 件のとき、続きが届く前の一瞬「次も先読みも空」で一致してしまうため）。
    /// 数の確かめは呼び手が別に書く。
    /// - Parameter step: ログに残す、今の場面の名前
    /// - Returns: ログに残す 1 行
    private func waitForPrefetchMatchingNextPages(step: String, timeout: TimeInterval = 15) throws -> String {
        var nextLabel = ""
        var held: [String] = []
        let matched = waitUntil(timeout: timeout) {
            nextLabel = self.hud("next").label
            held = self.prefetchedURLs()
            return nextLabel != Self.noneLabel && held == self.expectedPrefetchURLs(nextLabel: nextLabel)
        }
        XCTAssertTrue(matched, "\(step): 先読みが、次の 2 ページの 1 枚目と合わない（次: \(nextLabel)・先読み: \(held)）")
        // 数の表示も一覧と同じ（数だけ別の値を出していない）
        XCTAssertEqual(try prefetchCount(), held.count, "\(step): 先読みの数と一覧の数が違う")
        return "\(step): 今 \(hud("current").label)・次 \(nextLabel)・先読み \(held.count) 件"
    }

    /// 「キャッシュを空に」を押し、押した回数の値になった計測から、空にする前と後のメモリ（MB）を読む
    ///
    /// 計測は "押した回数:MB" の形。回数が今回の押した回数になるまで待つので、前の回の古い値は読まない。
    /// - Parameter pressNumber: 今回で何回目に押すか（1 始まり）
    private func clearCacheAndReadMemory(pressNumber: Int) throws -> (raw: Double, cleared: Double) {
        element("\(Self.hudPrefix)clearCacheButton").tap()
        let cleared = hud("memoryCleared")
        XCTAssertTrue(
            waitUntil(timeout: 15) { cleared.label.hasPrefix("\(pressNumber):") },
            "キャッシュを空にした後のメモリが出ない（押した回数 \(pressNumber)・今: \(cleared.label)）"
        )
        return try (
            raw: readMemory(hud("memoryRaw").label, pressNumber: pressNumber),
            cleared: readMemory(cleared.label, pressNumber: pressNumber)
        )
    }

    /// "押した回数:MB" の形の計測から MB を読む（回数が違う・数でない、なら落とす）
    private func readMemory(_ label: String, pressNumber: Int) throws -> Double {
        let parts = label.split(separator: ":", maxSplits: 1).map(String.init)
        let value = parts.count == 2 && parts[0] == "\(pressNumber)" ? Double(parts[1]) : nil
        return try XCTUnwrap(value, "メモリの計測が読めない（押した回数 \(pressNumber)・値: \(label)）")
    }

    /// 画面を木から外して（先読みが 0 になったのを見てから）、キャッシュを空にしてメモリを測る（④ の記録だけの分）
    ///
    /// 外したままで返す（戻すのは呼び手）。
    /// - Parameters:
    ///   - step: ログに残す、今の場面の名前
    ///   - pressNumber: 今回で何回目に「キャッシュを空に」を押すか（1 始まり）
    /// - Returns: ログに残す 1 行
    private func measureWithScreenDetached(step: String, pressNumber: Int) throws -> String {
        setScreenAttached(false)
        // 見張り役: 画面が本当に外れた（先読みの部品が止まった）
        XCTAssertTrue(waitForLabel(hud("prefetchCount"), "0"), "\(step): 画面を外しても、先読みが 0 にならない（\(hud("prefetchCount").label)）")
        let memory = try clearCacheAndReadMemory(pressNumber: pressNumber)
        return "\(step) \(timeText())（画面を外して）: 空にする前 \(memory.raw)MB・空にした後 \(memory.cleared)MB"
    }

    /// 持ち手の「画面を外す／画面を戻す」で、画面を木に置くか外すかを切り替え、計測の「画面」がその状態になるまで待つ
    /// - Parameter attached: 木に置くなら true・外すなら false（もうその状態なら押さない）
    private func setScreenAttached(_ attached: Bool) {
        let screen = hud("screen")
        let target = attached ? "attached" : "detached"
        if screen.label != target {
            element("\(Self.hudPrefix)screenToggleButton").tap()
        }
        XCTAssertTrue(waitForLabel(screen, target), "画面を\(attached ? "戻せ" : "外せ")ない（計測の「画面」: \(screen.label)）")
    }

    /// 測る位置（N）と前後 2 ページずつ（N−2〜N+2）が、全部「横長 1 枚の投稿」であることを、2 つの道で確かめる
    ///
    /// ④ のメモリを比べる前の見張り役。形が違うと、画面の木に載る写真の量が違い、4 点を比べる意味が無いため、
    /// そろっていなければメモリの判定より先にここで落とす（＝読む順の固定か、種の並べ方が効いていないと分かる）。
    /// 1. アプリが読んだ投稿で: 計測の「前後」が "1:3000x2000" の 5 つになるまで待つ（読み足しが届く前は、後ろのページが none のことがあるため）
    /// 2. 置いた表で: 見た順の最後の 3 ページ（N−2・N−1・N）と、計測の「次」の 2 ページ（N+1・N+2）が、
    ///    どれも置いた表で横長 1 枚の投稿
    /// - Parameters:
    ///   - swipe: 払った回数（ログに使う）
    ///   - visited: ここまでに見た順のページ（最後が今のページ）
    /// - Returns: 計測の「前後」の文字
    private func assertUniformAround(swipe: Int, visited: [String]) -> String {
        let pageCount = Self.uniformRadius * 2 + 1

        // 1. アプリが読んだ投稿で（期待の文字は、種の横長の大きさから作る）
        let size = UITestEmulatorSeeder.SkyGazePhotoShape.landscape.pixelSize
        let onePhotoLandscape = "1:\(Int(size.width))x\(Int(size.height))"
        let expected = Array(repeating: onePhotoLandscape, count: pageCount).joined(separator: ",")
        let around = hud("around")
        XCTAssertTrue(
            waitUntil(timeout: 20) { around.label == expected },
            "\(swipe) 回目: 測る位置と前後 2 ページずつが、横長 1 枚の投稿にそろっていない（計測の前後: \(around.label)・期待: \(expected)）"
        )

        // 2. 置いた表で（見た順の前 2 ページと今のページ＋計測の「次」の 2 ページ）
        let nextLabels = hud("next").label.split(separator: ",").map(String.init)
        let window = Array(visited.suffix(Self.uniformRadius + 1)) + nextLabels
        XCTAssertEqual(window.count, pageCount, "\(swipe) 回目: 測る位置の前後のページがそろって読めない（\(window)）")
        let onePhotoLandscapeShapes: [UITestEmulatorSeeder.SkyGazePhotoShape] = [.landscape]
        let notUniform = window.filter { seeded.post(id: $0)?.shapes != onePhotoLandscapeShapes }
        XCTAssertTrue(
            notUniform.isEmpty,
            "\(swipe) 回目: 置いた表で、横長 1 枚でないページが前後にある（\(notUniform.map { describe(label: $0) })）"
        )
        return around.label
    }

    /// 先読みが 2 件とも読み終わるのを待ち、さらに少し待つ（④ で「キャッシュを空に」を押す直前に呼ぶ）
    ///
    /// 空にした後に、遅れて届いた先読みがメモリのキャッシュへ入り直すと、1 枚（縮めた後で約 18MB の見込み）ずつ数が動き、
    /// 4 点がそろわなくなる。先読みが読み終えた（キャッシュに入った）のを計測の「読み終えた先読み」で待ってから空にする。
    /// 次のページ（N+1）の写真の識別子は待たない（縦のページ送りが、払う前から次のページの入れ物を木に置くかは確かめていないので、
    /// 待つと出ないまま時間切れになりうる。次のページの 1 枚目は先読みの 2 件に入っているので、それが読み終われば、表示もキャッシュから出る）。
    /// - Parameter swipe: 払った回数（ログに使う）
    private func waitForPrefetchToSettle(swipe: Int) {
        let count = hud("prefetchCount")
        let finished = hud("prefetchFinished")
        let expected = "\(Self.prefetchCountAtCheckpoint)"
        XCTAssertTrue(
            waitUntil(timeout: 30) { count.label == expected && finished.label == expected },
            "\(swipe) 回目: 先読みが \(expected) 件とも読み終わらない（先読み \(count.label)・読み終えた \(finished.label)）"
        )
        // 読み終えた知らせの後に残る、表示（KFImage）の読み込みの名残を待つ
        RunLoop.current.run(until: Date().addingTimeInterval(Self.preClearSettleSeconds))
    }

    /// ログに残す、今の時刻（時:分:秒）
    private func timeText() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm:ss"
        return formatter.string(from: Date())
    }

    // MARK: - 部品

    /// 識別子で要素を 1 つ探す（種類を問わない）
    private func element(_ identifier: String) -> XCUIElement {
        app.descendants(matching: .any)[identifier].firstMatch
    }

    /// 持ち手の計測の値の要素
    private func hud(_ key: String) -> XCUIElement {
        element("\(Self.hudPrefix)\(key)")
    }

    /// 条件が満たされるまで、少しずつ待ちながら確かめる
    /// - Returns: 時間内に満たされたら true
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

    /// 要素のラベルが、渡した文になるまで待つ
    /// - Returns: 時間内になったら true
    private func waitForLabel(_ element: XCUIElement, _ label: String, timeout: TimeInterval = 10) -> Bool {
        waitUntil(timeout: timeout) { element.label == label }
    }

    /// ログに残す、投稿の形（例: 0A-skygaze-005（landscape+portrait））
    private func describe(_ post: UITestEmulatorSeeder.SkyGazeSeededPost) -> String {
        "\(post.id)（\(post.shapes.map(\.rawValue).joined(separator: "+"))）"
    }

    /// ログに残す、ページの名前の形（印のページは名前のまま）
    private func describe(label: String) -> String {
        guard let post = seeded.post(id: label) else { return label }
        return describe(post)
    }

    /// ログに残す、計測の「次」の 2 ページの形
    private func describeNext() -> String {
        let label = hud("next").label
        guard label != Self.noneLabel else { return Self.noneLabel }
        return label.split(separator: ",").map { describe(label: String($0)) }.joined(separator: "・")
    }

    /// 記録を添付とログに残す（通っても落ちても）
    private func attach(_ lines: [String], name: String) {
        let text = lines.joined(separator: "\n")
        print("--- SkyGazeScreenUITests \(self.name) の\(name) ---\n\(text)")
        let attachment = XCTAttachment(string: text)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// 今の画面の画像を添付に残す（後で目で確かめるため）
    private func attachScreenshot(name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
