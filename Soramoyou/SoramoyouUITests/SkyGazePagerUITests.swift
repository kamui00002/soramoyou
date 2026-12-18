//
//  SkyGazePagerUITests.swift ⭐️
//  SoramoyouUITests
//
//  「空を仰ぐ」の縦のページ送り（SkyGazePager）を、見本の色の画面で確かめる UI テスト（sky-gaze 4.1）。
//  起動の引数 -SkyGazePreview で ContentView の代わりに見本（SkyGazePagerSampleView）を出し、
//  左上の計測（識別子 SkyGazeSample.*）を読んで、払うたびに次を見る。
//  - 1 回の払いで動くのは最大 1 枚。払う前の様子から決めた枚数だけ動く（進まなかったのを「通った」に丸めない）
//  - onSettle の回数（b）の増え方が、動いた枚数と一致する
//  - 外の今のページ（a）と、真ん中に見えているページ（c）が一致する
//  - 止まり損ね（a と c の食い違い・ずれ > 0.5pt）が増えない
//  - 払うたびに判定（d）が増える（増えなければ「測れていない」）。試験の終わりに判定が 1 回以上ある
//  - ページ送りの見張りが didFinish を見失った回数が 0
//
//  失敗は 1 回ごとに止めず、試験の終わりにまとめて出す（どの払いで何枚動いたかを全部残すため）。
//  通っても落ちても、払いの記録を添付（「払いの記録」）とテストのログに残す（指揮が数字を読む）。
//
//  ⚠️ 再現できないこと: XCUITest は払うたびに、アプリが静まるのを待ってから次の操作に進む。
//     そのため、減速の途中に次の払いを重ねる「本当の連続の払い」は、ここでは再現できない
//     （willTransitionTo と didFinishAnimating が対にならない道は、ここでは通らない）。そこは指揮が別の道具と実機で見る。
//  ⚠️ Emulator は要らない（見本は通信しない）。それでも起動は、同じフォルダの XCUIApplication.swift の版を通す
//     （通さないと本番の Firebase につながる。scripts/check-uitests-launch-guard.sh が見張る）。
//  ⚠️ didFinish の見失いの数は、スクロールが静まってから約 1 秒後に増える。1 回ごとの読みでは次の払いの分に
//     数えられることがあるので、試験の終わりに 2 秒待ってから、もう一度読む。
//

import XCTest

final class SkyGazePagerUITests: XCTestCase {
    var app: XCUIApplication!

    // MARK: - 記録

    /// 払いの記録（通っても添付とログに残す）
    private var stepLog: [String] = []
    /// 見つかった問題（試験の終わりにまとめて失敗にする）
    private var problems: [String] = []

    // MARK: - 定数（SkyGazePagerSampleView.swift と同じ値）

    /// 計測の識別子の頭
    private static let identifierPrefix = "SkyGazeSample."
    /// 見本を出す起動の引数
    private static let previewArgument = "-SkyGazePreview"
    /// 読み足しを待つ秒数を変える起動の引数
    private static let loadDelayArgument = "-SkyGazeSampleLoadDelay"
    /// 判定が出た後、次の判定が出ないことを確かめる時間（秒）
    ///
    /// 払いの途中（抜いた直後など）にも判定が出ることがあるので、最後の判定の後に静まっていることまで待つ。
    private static let quietAfterJudgementSeconds: TimeInterval = 0.7

    // MARK: - Setup

    override func setUpWithError() throws {
        continueAfterFailure = false
        stepLog = []
        problems = []
    }

    override func tearDownWithError() throws {
        // 通っても落ちても、払いの記録を残す（指揮が数字を読むため）
        let text = stepLog.joined(separator: "\n")
        print("--- SkyGazePagerUITests \(name) の払いの記録 ---\n\(text)")
        let attachment = XCTAttachment(string: text)
        attachment.name = "払いの記録"
        attachment.lifetime = .keepAlways
        add(attachment)
        app = nil
    }

    // MARK: - Tests

    /// 速い払いの連続（上へ 20 回 → 下へ 10 回）で、1 回に 1 枚ずつ動く
    func testFastSwipesMoveOnePageEach() throws {
        try launch(loadDelay: "0.4")

        var upMoved = 0
        for count in 1 ... 20 {
            let result = try step("上へ \(count) 回目", expected: upMoves) {
                app.swipeUp(velocity: .fast)
            }
            upMoved += result.after.visibleIndex - result.before.visibleIndex
        }
        var downMoved = 0
        for count in 1 ... 10 {
            let result = try step("下へ \(count) 回目", expected: downMoves) {
                app.swipeDown(velocity: .fast)
            }
            downMoved += result.before.visibleIndex - result.after.visibleIndex
        }
        try finish("速い払いの連続: 上へ 20 回払って \(upMoved) 枚進み、下へ 10 回払って \(downMoved) 枚戻った")
    }

    /// 斜めの払い（縦寄り・45 度・横寄り）で、最大 1 枚・知らせと見え方が一致する
    ///
    /// 1 枚目と 2 枚目（どちらも横めくりでない）の間で、右上へ・左下へを交互に払う。
    /// 縦寄りは進む（戻る）はず。45 度と横寄りは、進んでも進まなくてもよい（どちらだったかを記録に残す）。
    func testDiagonalDrags() throws {
        try launch(loadDelay: "0.4")

        let angles: [(name: String, horizontal: CGFloat, vertical: CGFloat, mustMove: Bool)] = [
            ("縦寄り（縦から約 30 度）", 115, 200, true),
            ("45 度", 200, 200, false),
            ("横寄り（縦から約 60 度）", 200, 115, false),
        ]
        for angle in angles {
            try step("\(angle.name)・右上へ", expected: { before in
                angle.mustMove ? self.upMoves(before) : self.upMoves(before).union([0])
            }) {
                drag(dx: angle.horizontal, dy: -angle.vertical, velocity: .fast, hold: 0)
            }
            try step("\(angle.name)・左下へ", expected: { before in
                angle.mustMove ? self.downMoves(before) : self.downMoves(before).union([0])
            }) {
                drag(dx: -angle.horizontal, dy: angle.vertical, velocity: .fast, hold: 0)
            }
        }
        try finish("斜めの払い")
    }

    /// 横めくりのあるページで左右に払ってから縦へ。横の払いで縦は動かず、縦と横が 1 回の払いで両方動かない
    func testInnerHorizontalPagesThenVertical() throws {
        try launch(loadDelay: "0.4")

        // 3 枚目（中が横めくり）まで進む
        for count in 1 ... 2 {
            try step("3 枚目へ \(count) 回目", expected: upMoves) {
                app.swipeUp(velocity: .fast)
            }
        }
        let onInner = try read()
        guard onInner.visible == "3", onInner.inner == "1" else {
            problems.append("3 枚目の横めくりの 1 枚目に着いていない: \(onInner.summary)")
            try finish("横めくりのページ")
            return
        }

        // 左へ 2 回（横の 1 → 2 → 3）・右へ 1 回（3 → 2）。縦は動かない
        let horizontalSteps: [(name: String, expectedInner: String, gesture: () -> Void)] = [
            ("左へ 1 回目", "2", { self.app.swipeLeft(velocity: .fast) }),
            ("左へ 2 回目", "3", { self.app.swipeLeft(velocity: .fast) }),
            ("右へ", "2", { self.app.swipeRight(velocity: .fast) }),
        ]
        for horizontal in horizontalSteps {
            let result = try step("3 枚目で\(horizontal.name)", expected: { _ in [0] }, gesture: horizontal.gesture)
            if result.after.inner != horizontal.expectedInner {
                problems.append("3 枚目で\(horizontal.name): 横めくりが \(horizontal.expectedInner) 枚目にならない（\(result.after.inner)）")
            }
        }

        // 横にめくった後に縦へ（4 枚目へ進み、3 枚目へ戻る）
        try step("横の後に上へ", expected: upMoves) {
            app.swipeUp(velocity: .fast)
        }
        let back = try step("3 枚目へ戻る", expected: downMoves) {
            app.swipeDown(velocity: .fast)
        }
        stepLog.append("3 枚目へ戻ったときの横の位置: \(back.after.inner)（めくっておいた位置は 2）")

        // 横めくりのページで斜めに払う（縦と横の取り合い）
        let diagonals: [(name: String, horizontal: CGFloat, vertical: CGFloat, mustMove: Bool)] = [
            ("横寄り（縦から約 60 度）・左上へ", -200, -115, false),
            ("縦寄り（縦から約 30 度）・左上へ", -115, -200, true),
        ]
        for diagonal in diagonals {
            let before = try read()
            guard before.visible == "3" else {
                problems.append("横めくりのページで\(diagonal.name): 3 枚目にいない（\(before.summary)）")
                break
            }
            let result = try step("横めくりのページで\(diagonal.name)", expected: { before in
                diagonal.mustMove ? self.upMoves(before) : self.upMoves(before).union([0])
            }) {
                drag(dx: diagonal.horizontal, dy: diagonal.vertical, velocity: .fast, hold: 0)
            }
            if result.after.visibleIndex == result.before.visibleIndex {
                stepLog.append("横めくりのページで\(diagonal.name): 縦は動かず、横は \(before.inner) → \(result.after.inner)")
                continue
            }
            // 縦に動いた。3 枚目へ戻って、横も一緒に動いていないかを見る
            let returned = try step("横めくりのページで\(diagonal.name)の後に戻る", expected: downMoves) {
                app.swipeDown(velocity: .fast)
            }
            stepLog.append("横めくりのページで\(diagonal.name): 縦に動いた。戻ったときの横は \(before.inner) → \(returned.after.inner)")
            if returned.after.visible == "3", returned.after.inner != before.inner {
                problems.append("横めくりのページで\(diagonal.name): 1 回の払いで縦と横の両方が動いた（横 \(before.inner) → \(returned.after.inner)）")
            }
        }
        try finish("横めくりのページ")
    }

    /// 【測るための試験・合否の試験ではない】斜めの払いの角度ごとに、縦へ進むかを測って表にする
    ///
    /// testInnerHorizontalPagesThenVertical で、3 枚目（横めくり）の横 3/3 から縦から約 30 度・左上へ払ったとき、
    /// 縦が 0 枚だった（iOS 27・iPhone 18 Pro のシミュレーター・1 回）。縦に進まなくなるのが
    /// (1) 横の位置（1/3・2/3・3/3）、(2) 向き（左上・右上）、(3) 縦からの角度、のどれで決まるかを切り分けるために測る。
    /// 横がもう動けない端だけで起きるのか（左上なら 3/3、右上なら 1/3 が端）、横めくりのページならどこでも起きるのかを見る。
    ///
    /// - 3 枚目で、横の位置 1・2・3 × 左上／右上 × 縦からの角度 0・10・20・30・40・50 度を 1 回ずつ払う
    ///   （0 度は向きが無いので、横の位置ごとに 1 回だけ払い、左上と右上の両方の行に同じ結果を出す）
    /// - 対照として、横めくりでない 2 枚目でも、左上／右上 × 同じ角度を払う
    /// - 払いの長さは全部同じ（赤になった払い dx -115・dy -200 と同じ約 231pt）。dx = 231·sinθ、dy = -231·cosθ
    /// - 各払いの前に、狙いのページと横の位置へまっすぐの払いで戻し、着いたことを計測で確かめる。
    ///   数回で戻せなければ、その回は「戻せず」と記録して払わない（推測の値を入れない）
    /// - 払いごとに「縦に動いた枚数・横の前後・判定が増えたか・見失いの増え方」を「測定 」で始まる行で記録に出す
    /// - 最後に、行 = ページと横の位置と向き・列 = 角度の表を「表: 」で始まる行で記録に出す（grep で拾える）
    ///
    /// 縦が進む・進まない（横だけ動いた・何も動かなかった）は合否にしない。次は今までどおり問題として、試験の終わりにまとめて落とす:
    /// 2 枚以上動いた・a≠c・ずれ超え・見失い・onSettle の数が動いた枚数と合わない・1 回の払いで縦と横の両方が動いた。
    /// 上へ払ったのに 1 枚戻った（-1）は、問題の一覧に無いので問題にせず、表（縦-1）と記録に残すだけにする。
    ///
    /// ⚠️ 各マスは 1 回きり。払いのゆらぎとは区別できない（気になるマスは、この試験をもう一度流して見比べる）。
    /// ⚠️ 斜めの払いの始点の横の位置は、向きで違う（drag の決まり: 左上は画面の右寄り 0.75・右上は左寄り 0.25・0 度は真ん中 0.5）。
    ///    向きの差には、始点の差も混ざる。
    /// ⚠️ 「横」の値は、横めくり（`SkyGazeHorizontalPager`）が止まったときに知らせた位置を見本が覚えたもの。別の道で測った値ではない。
    /// ⚠️ 払いは測る 44 回に、戻しの払いと待ちが加わるので、ほかの試験より長くかかる（何分かは流していないので分からない）。
    func testMeasureDiagonalAnglesOnInnerPages() throws {
        try launch(loadDelay: "0.4")
        let launched = try read()

        // 先に読み足しを済ませておく。4 枚目に初めて止まると読み足しが走り（後ろが 5 枚を切る）、
        // 並びが変わって dataSource が入れ直される。それが最初に縦へ進んだマスだけに混ざらないよう、測る前に 1 回通しておく
        guard try returnTo(page: 4, inner: nil, name: "読み足しを済ませるため 4 枚目へ") != nil else {
            problems.append("読み足しを済ませるための 4 枚目へ進めなかった（この試験の前提が崩れた）")
            try finish("斜めの角度を測る")
            return
        }
        _ = try waitForPageCount(greaterThan: launched.pageCount, step: "4 枚目で読み足しを待つ", timeout: 10)

        // 測る行のまとまり（ページと横の位置）。横めくりのページは 3 枚目、横めくりでない対照は 2 枚目
        let targets: [(page: Int, inner: Int?, title: String)] = [
            (3, 1, "3 枚目 横 1/3"),
            (3, 2, "3 枚目 横 2/3"),
            (3, 3, "3 枚目 横 3/3"),
            (2, nil, "2 枚目（横めくりでない・対照）"),
        ]
        // 向き。左上は指が左へ動く＝横の次へ向かう（横 3/3 では先が無い端）。右上は指が右へ動く＝横の前へ向かう（横 1/3 では先が無い端）
        let directions: [(name: String, sign: CGFloat, edgeInner: Int)] = [
            ("左上", -1, 3),
            ("右上", 1, 1),
        ]

        // 表の行（行 = ページと横の位置と向き、マス = 「角度°=結果」）。途中で throw しても、そこまでの行を出せるよう先に行を作って埋める
        var tableRows: [(title: String, cells: [String])] = []
        var tableWritten = false
        /// 表を記録に出す（途中で throw しても出るよう defer からも呼ぶ。2 回は出さない）
        ///
        /// finish より前に呼ぶ。finish は問題があると落ち、その後に足した行は残らないため。
        func writeTable() {
            guard !tableWritten else { return }
            tableWritten = true
            stepLog.append("表: 行 = ページと横の位置と向き・列 = 縦からの角度（払いの長さ \(Int(Self.measureDragLength))pt・速い払い・各 1 回）")
            stepLog.append(
                "表: 凡例 縦 = 縦に 1 枚進んだ（横は動かない）・横 = 横だけ動いた・なし = どちらも動かない・両方 = 縦と横の両方（問題）・"
                    + "縦-1 / 縦2 = 縦にその枚数・縦（横は読めず） = 戻れず横を読めなかった・戻せず = 払う前に戻せず測っていない・"
                    + "* = 払いの後に判定が出なかった（計測は払う前のまま）・（端） = 横の先が無い向き・0° は 1 回だけ払い、両方の向きの行に同じ結果を出す"
            )
            for row in tableRows {
                stepLog.append("表: \(row.title): " + row.cells.joined(separator: " "))
            }
        }
        defer { writeTable() }

        for target in targets {
            // この行のまとまりの、向きごとの行を先に作る
            let firstRow = tableRows.count
            for direction in directions {
                let edge = target.inner == direction.edgeInner ? "（端）" : ""
                tableRows.append((title: "\(target.title) \(direction.name)\(edge)", cells: []))
            }
            for angle in Self.measureAngles {
                if angle == 0 {
                    // 0 度は向きが無いので 1 回だけ払い、両方の向きの行に同じ結果を出す
                    let cell = try measureDiagonal(
                        page: target.page, inner: target.inner, horizontalSign: 0, angle: 0, name: "\(target.title) 0°"
                    )
                    for index in directions.indices {
                        tableRows[firstRow + index].cells.append("0°=\(cell)")
                    }
                    continue
                }
                for (index, direction) in directions.enumerated() {
                    let cell = try measureDiagonal(
                        page: target.page,
                        inner: target.inner,
                        horizontalSign: direction.sign,
                        angle: angle,
                        name: "\(target.title) \(direction.name) \(angle)°"
                    )
                    tableRows[firstRow + index].cells.append("\(angle)°=\(cell)")
                }
            }
        }
        writeTable()
        try finish("斜めの角度を測る（合否の試験ではない。縦が進むかは「表」の行で読む）")
    }

    /// 読み足しの境目をまたぐ払い（待ち 0 秒）
    func testSwipeAcrossLoadBoundaryWithoutWait() throws {
        try runLoadBoundary(loadDelay: "0")
    }

    /// 読み足しの境目をまたぐ払い（待ち 0.4 秒）
    func testSwipeAcrossLoadBoundaryWaiting400Milliseconds() throws {
        try runLoadBoundary(loadDelay: "0.4")
    }

    /// 読み足しの境目をまたぐ払い（待ち 2 秒）
    func testSwipeAcrossLoadBoundaryWaiting2Seconds() throws {
        try runLoadBoundary(loadDelay: "2")
    }

    /// 末尾で「次は無い」と覚えられても、読み足しの後には進める（dataSource の入れ直しが効いているか）
    ///
    /// 2 秒の試験では、読み足しより先に末尾へ着くかが払いの速さ次第になるので、ここでは待ちを 20 秒にして必ず末尾で待たせる。
    /// 4 枚目で止まったときに読み足しが始まり、20 秒は届かない。その間に末尾（8 枚目）まで進み、もう 1 回払う
    /// （次が無いので進まないのが正しい。ここで UIPageViewController が「次は無い」と覚える）。読み足しが届いたら払って進めること。
    func testEndIsForgottenAfterLoad() throws {
        try launch(loadDelay: "20")

        for count in 1 ... 7 {
            try step("末尾へ \(count) 回目", expected: upMoves) {
                app.swipeUp(velocity: .fast)
            }
        }
        let atEnd = try read()
        guard atEnd.visible == "8", !atEnd.hasNext, atEnd.isLoading else {
            problems.append("読み足しが届く前に末尾（8 枚目）へ着けなかった（この試験の前提が崩れた）: \(atEnd.summary)")
            try finish("末尾の「次は無い」")
            return
        }
        try step("末尾で払う（進まないのが正しい）", expected: { _ in [0] }) {
            app.swipeUp(velocity: .fast)
        }
        _ = try waitForPageCount(greaterThan: atEnd.pageCount, step: "末尾で読み足しを待つ", timeout: 30)
        try step("読み足しの後に払う（「次は無い」を覚えたままなら進めない）", expected: { _ in [1] }) {
            app.swipeUp(velocity: .fast)
        }
        try finish("末尾の「次は無い」を、読み足しの後に捨てられるか")
    }

    /// 弱い払いでは元のページに戻る（払いが途中で戻ったとき＝ completed が false のときも、知らせと見え方が一致する）
    func testWeakSwipesReturnToTheSamePage() throws {
        try launch(loadDelay: "0.4")

        try step("先に 2 枚目へ進む", expected: upMoves) {
            app.swipeUp(velocity: .fast)
        }
        try step("2 枚目で弱く上へ", expected: { _ in [0] }) {
            drag(dx: 0, dy: -60, velocity: .slow, hold: 0.3)
        }
        try step("2 枚目で弱く下へ", expected: { _ in [0] }) {
            drag(dx: 0, dy: 60, velocity: .slow, hold: 0.3)
        }
        try step("1 枚目へ戻る", expected: downMoves) {
            app.swipeDown(velocity: .fast)
        }
        try step("1 枚目で弱く下へ（前は無い）", expected: { _ in [0] }) {
            drag(dx: 0, dy: 60, velocity: .slow, hold: 0.3)
        }
        try finish("弱い払い")
    }

    /// 今のページを抜く（ブロックの代わり）と、onSettle なしで隣へ移る。抜いた直後に払っても 1 枚だけ動く
    func testSwipeRightAfterRemovingCurrentPage() throws {
        try launch(loadDelay: "0.4")

        try step("2 枚目へ", expected: upMoves) {
            app.swipeUp(velocity: .fast)
        }
        let removeButton = app.buttons["\(Self.identifierPrefix)removeButton"]
        XCTAssertTrue(removeButton.waitForExistence(timeout: 5), "「今のページを抜く」ボタンが無い")

        // 2 枚目を抜く: 外の今のページは隣（3）へ移り、見えるページも 3。onSettle は呼ばれない
        let beforeFirst = try read()
        removeButton.tap()
        let afterFirst = try waitForJudgement(after: beforeFirst.judgeCount, step: "2 枚目を抜く")
        stepLog.append("2 枚目を抜く: \(afterFirst.summary)")
        if afterFirst.settleCount != beforeFirst.settleCount {
            problems.append("2 枚目を抜く: 抜いただけなのに onSettle が \(afterFirst.settleCount - beforeFirst.settleCount) 回呼ばれた")
        }
        if afterFirst.current != "3" || afterFirst.visible != "3" {
            problems.append("2 枚目を抜く: 3 枚目へ移っていない（\(afterFirst.summary)）")
        }
        if afterFirst.pageCount != beforeFirst.pageCount - 1 {
            problems.append("2 枚目を抜く: 並びが 1 枚減っていない（\(beforeFirst.pageCount) → \(afterFirst.pageCount)）")
        }
        checkConsistency("2 枚目を抜く", before: beforeFirst, after: afterFirst)

        // 3 枚目を抜き、静まるのを待たずに上へ払う: 抜いて 4 枚目へ移り、払って 5 枚目へ。onSettle は払いの 1 回だけ
        let beforeSecond = try read()
        removeButton.tap()
        app.swipeUp(velocity: .fast)
        let afterSecond = try waitForJudgement(after: beforeSecond.judgeCount, step: "3 枚目を抜いた直後に上へ")
        stepLog.append("3 枚目を抜いた直後に上へ: \(afterSecond.summary)")
        if afterSecond.visible != "5" {
            problems.append("3 枚目を抜いた直後に上へ: 5 枚目のはずが \(afterSecond.visible)（\(afterSecond.summary)）")
        }
        if afterSecond.settleCount - beforeSecond.settleCount != 1 {
            problems.append("3 枚目を抜いた直後に上へ: onSettle が \(afterSecond.settleCount - beforeSecond.settleCount) 回（払いの 1 回だけのはず）")
        }
        checkConsistency("3 枚目を抜いた直後に上へ", before: beforeSecond, after: afterSecond)

        // 下へ 2 回: 5 → 4 → 1（2・3 枚目は抜いたので飛ばす）
        let down1 = try step("下へ（4 枚目へ）", expected: downMoves) {
            app.swipeDown(velocity: .fast)
        }
        if down1.after.visible != "4" {
            problems.append("下へ（4 枚目へ）: 4 枚目のはずが \(down1.after.visible)")
        }
        let down2 = try step("下へ（抜いたページを飛ばして 1 枚目へ）", expected: downMoves) {
            app.swipeDown(velocity: .fast)
        }
        if down2.after.visible != "1" {
            problems.append("下へ（抜いたページを飛ばして 1 枚目へ）: 1 枚目のはずが \(down2.after.visible)")
        }
        try finish("今のページを抜いた直後の払い")
    }

    /// 外から今のページを次・前へ変えても（VoiceOver の「次の空」「前の空」の代わり）、見えているページが外の今のページに付いてくる
    ///
    /// 「今のページを抜く」と違い、古いページが並びに残ったまま、外が今のページを変える道を通る。
    /// 見ているのは、外からの移動が正しく当たること（a と c が同じ・onSettle が増えない）と、その後に今のページが同じまま届く update
    /// （読み足しの到着＝4 枚目と 12 枚目へ移ってから約 0.4 秒後）や (d) の払いの後の見回りで、古いページへ合わせ直さないこと（合わせ直しの数）。
    /// ⚠️ 「アニメーションなしの置き直しの直後に、古いページがまだ真ん中で測れるか」は、この試験では見られない。
    ///    外からの移動は、ページ送りの `receive` の中で「外の変更が待っている印」が立ったまま置き直して終わり、
    ///    見えているページを読み直すのは次の `receive` か見回りだけなので、押した直後には読まれないため。
    /// - (a) 「外から次へ」を 12 回、1 回ごとに静まってから読む（横めくりのページ 3・6・9・12 枚目と、読み足しの境目を通る）
    /// - (b) 「外から次へ」を、静まるのを待たずに続けて 5 回押してから読む（最後に 5 枚進む）
    /// - (c) 「外から前へ」を 3 回、1 回ごとに静まってから読む
    /// - (a)〜(c) は 1 回ごとに、動いた枚数・onSettle が増えていない・a と c が同じ・止まり損ねと見失いが増えていない・合わせ直しが増えていない、を見る
    /// - (d) その後に普通の払いを 1 回（1 枚進み、onSettle が 1 増える。step が見る）
    /// - (e) 全体を通して、合わせ直しが 0（止まり損ね・見失いの合計は finish が見る）
    ///
    /// ⚠️ 合わせ直しの数（quietCorrectionCount）は、既存の読み（Reading）には入れず、計測の写しから直に読む。
    /// ⚠️ 「静まるのを待たずに」は、押す間に判定を待たないだけ。XCUITest は押すたびにアプリが静まるのを待つので、本当の連打ではない。
    func testMoveFromOutsideKeepsTargetPage() throws {
        try launch(loadDelay: "0.4")
        let launched = try read()

        let nextButton = app.buttons["\(Self.identifierPrefix)nextButton"]
        let previousButton = app.buttons["\(Self.identifierPrefix)previousButton"]
        XCTAssertTrue(nextButton.waitForExistence(timeout: 5), "「外から次へ」ボタンが無い")
        XCTAssertTrue(previousButton.waitForExistence(timeout: 5), "「外から前へ」ボタンが無い")

        /// 見回りが見えているページへ合わせ直した回数を、計測の写しから読む
        func readQuietCorrections() throws -> Int {
            let raw = try XCTUnwrap(hudValues()["quietCorrectionCount"], "計測 quietCorrectionCount が画面に無い")
            return try XCTUnwrap(Int(raw), "計測 quietCorrectionCount が数字でない: \(raw)")
        }
        // 前に読んだときの合わせ直しの数（1 回ごとの増えを出すため）
        var corrections = try readQuietCorrections()
        stepLog.append("起動の直後の合わせ直し: \(corrections) 回")

        /// 外から動かした後の読みを確かめる（動いた枚数・onSettle が増えていない・合わせ直しが増えていない・a と c・止まり損ね・見失い）
        func checkOutsideMove(_ name: String, before: Reading, after: Reading, expectedMove: Int) throws {
            let moved = after.visibleIndex - before.visibleIndex
            let settled = after.settleCount - before.settleCount
            let nowCorrections = try readQuietCorrections()
            stepLog.append(
                "\(name): 動いた \(moved) 枚（はず \(expectedMove)）・onSettle +\(settled)・合わせ直し +\(nowCorrections - corrections)・\(after.summary)"
            )
            if moved != expectedMove {
                problems.append("\(name): \(expectedMove) 枚のはずが \(moved) 枚（前 \(before.summary)）")
            }
            if settled != 0 {
                problems.append("\(name): 外から動かしただけなのに onSettle が \(settled) 回呼ばれた")
            }
            if nowCorrections != corrections {
                problems.append("\(name): 見回りの合わせ直しが \(nowCorrections - corrections) 回起きた（古いページへ戻した疑い）")
            }
            corrections = nowCorrections
            checkConsistency(name, before: before, after: after)
        }

        /// ボタンを 1 回押し、判定が出て静まるまで待って確かめる（次へ押す前に次が無く読み足し中なら、届くまで待つ）
        func tapAndCheck(_ button: XCUIElement, _ name: String, expectedMove: Int) throws {
            var before = try read()
            if expectedMove > 0, !before.hasNext, before.isLoading {
                before = try waitForPageCount(greaterThan: before.pageCount, step: "\(name) の前の読み足し", timeout: 10)
            }
            guard button.isEnabled else {
                problems.append("\(name): ボタンが押せない（\(before.summary)）")
                return
            }
            button.tap()
            let after = try waitForJudgement(after: before.judgeCount, step: name)
            try checkOutsideMove(name, before: before, after: after, expectedMove: expectedMove)
        }

        // (a) 1 回ごとに静まってから、次へ 12 回（1 → 13 枚目。3・6・9・12 枚目は横めくり。4 枚目と 12 枚目で読み足しが走る）
        for count in 1 ... 12 {
            try tapAndCheck(nextButton, "(a) 外から次へ \(count) 回目", expectedMove: 1)
        }
        let afterA = try read()
        stepLog.append("(a) の後: 並び \(launched.pageCount) → \(afterA.pageCount) 枚")
        if afterA.pageCount <= launched.pageCount {
            problems.append("(a): 読み足しが一度も届いていない（並び \(launched.pageCount) → \(afterA.pageCount)。読み足しの境目を通る前提が崩れた）")
        }

        // (b) 静まるのを待たずに、次へを続けて 5 回
        var beforeB = try read()
        if beforeB.pageCount - beforeB.visibleIndex - 1 < 5, beforeB.isLoading {
            beforeB = try waitForPageCount(greaterThan: beforeB.pageCount, step: "(b) の前の読み足し", timeout: 10)
        }
        guard beforeB.pageCount - beforeB.visibleIndex - 1 >= 5 else {
            problems.append("(b) の前に、次のページが 5 枚ない（この試験の前提が崩れた）: \(beforeB.summary)")
            try finish("外から今のページを変える")
            return
        }
        for _ in 1 ... 5 {
            nextButton.tap()
        }
        let afterB = try waitForJudgement(after: beforeB.judgeCount, step: "(b) 外から次へを続けて 5 回")
        try checkOutsideMove("(b) 外から次へを続けて 5 回", before: beforeB, after: afterB, expectedMove: 5)

        // (c) 1 回ごとに静まってから、前へ 3 回
        for count in 1 ... 3 {
            try tapAndCheck(previousButton, "(c) 外から前へ \(count) 回目", expectedMove: -1)
        }

        // (d) 外から動かした後に、普通の払い 1 回。次のページがあれば、step は 1 枚進み onSettle が 1 増えることを見る
        let beforeD = try read()
        if !beforeD.hasNext {
            problems.append("(d) の前に次のページが無い（1 枚進むかを確かめられない）: \(beforeD.summary)")
        }
        try step("(d) 外から動かした後に上へ払う", expected: upMoves) {
            app.swipeUp(velocity: .fast)
        }

        // (e) 合わせ直しは、見失いと同じく静まってから約 1 秒後にも起きうるので、待ってから合計を読む
        Thread.sleep(forTimeInterval: 2)
        let totalCorrections = try readQuietCorrections()
        stepLog.append("合わせ直しの合計: \(totalCorrections) 回")
        if totalCorrections != 0 {
            problems.append("全体で、見回りの合わせ直しが \(totalCorrections) 回起きた（0 のはず）")
        }
        try finish("外から今のページを変える: 次へ 12 回・続けて次へ 5 回・前へ 3 回・払い 1 回")
    }

    // MARK: - 読み足しの境目（共通）

    /// 8 枚目・16 枚目の境目をまたぐまで上へ払う
    ///
    /// 末尾で読み足しを待っている間の払いで進まなかったら、読み足しが届いてから払い直し、必ず進むことを見る
    /// （「次は無い」の覚えを、読み足しの後に捨てられたか）。末尾に着くかは払いの速さ次第なので、着いた回数を記録に残す。
    private func runLoadBoundary(loadDelay: String) throws {
        try launch(loadDelay: loadDelay)

        var swipes = 0
        var moved = 0
        var waitedAtEnd = 0
        for count in 1 ... 20 {
            let result = try step("上へ \(count) 回目", expected: upMoves) {
                app.swipeUp(velocity: .fast)
            }
            swipes += 1
            moved += result.after.visibleIndex - result.before.visibleIndex
            guard !result.before.hasNext, result.after.visibleIndex == result.before.visibleIndex else { continue }
            waitedAtEnd += 1
            _ = try waitForPageCount(greaterThan: result.before.pageCount, step: "上へ \(count) 回目の後の読み足し", timeout: 10)
            let retry = try step("読み足しの後の払い（上へ \(count) 回目の後）", expected: { _ in [1] }) {
                app.swipeUp(velocity: .fast)
            }
            swipes += 1
            moved += retry.after.visibleIndex - retry.before.visibleIndex
        }
        try finish("読み足しの境目をまたぐ払い（待ち \(loadDelay) 秒）: \(swipes) 回払って \(moved) 枚進んだ・末尾で読み足しを待った \(waitedAtEnd) 回")
    }

    // MARK: - 斜めの角度を測る（testMeasureDiagonalAnglesOnInnerPages 用）

    /// 測る払いの長さ（pt）
    ///
    /// 赤になった払い（dx -115・dy -200。長さ約 230.7pt・縦から約 29.9 度）と同じ長さにそろえ、角度だけを変える。
    private static let measureDragLength: CGFloat = 231
    /// 測る縦からの角度（度。0 は真上）
    private static let measureAngles = [0, 10, 20, 30, 40, 50]
    /// 狙いへ戻すときに払う回数の上限（これで着かなければ、その回は「戻せず」）
    ///
    /// 戻すのに要るのは多くて 3 回（縦 1 回＋横 2 回）。払いが 1〜2 回効かなくても戻れるよう、少し余らせる。
    private static let returnSwipeLimit = 5
    /// 測る払い・戻しの払いの後に、判定（d）が増えるのを待つ秒数
    ///
    /// 払いが何も動かさない（例: 横めくりの端で、中の横が払いを全部取った）と、見本の計測は起こされず、判定は増えない。
    /// それは「測れていない」のでなく、この試験で知りたい結果そのものなので、長く待たずに「判定なし」と記録して進む。
    /// 動いたときの判定は、静まってから 0.3 秒で出る（見本の stillSecondsBeforeJudge）ので、3 秒で足りる見込み。
    private static let measureJudgementTimeoutSeconds: TimeInterval = 3
    /// 見失いの数が表示に出るまで待つ秒数（finish と同じ 2 秒）
    ///
    /// ページ送りの見張りは、静まってから約 1 秒後に見失いを数える（冒頭の ⚠️）。測る払いの見失いを、その払いの分として数えるため、
    /// 測る払いの後と、戻しの払いで狙いに着いた後に、これだけ待ってから読む。
    private static let lostFinishPublishSeconds: TimeInterval = 2

    /// 斜めの払いを 1 回測り、表の 1 マスの文字を返す
    ///
    /// 1. 狙いのページと横の位置へ戻し、着いたことを計測で確かめる（戻せなければ払わずに「戻せず」）。その読みを「払う前」に使う
    /// 2. 縦から `angle` 度・長さ `measureDragLength` の、上向きの速い払いを 1 回（横の向きは `horizontalSign`）
    /// 3. 縦に動かなければ、横の前後をその場の読みで比べる。縦に動いたら、狙いのページへ戻って横を読む
    ///    （testInnerHorizontalPagesThenVertical と同じやり方。横の位置は見本が覚えているので、横が動いていなければ払う前の位置のまま）
    /// - Parameters:
    ///   - page: 測るページの番号（3 が横めくり・2 が横めくりでない対照）
    ///   - inner: 測る横の位置（1 始まり。横めくりでないページは nil）
    ///   - horizontalSign: 横の向き（-1 が左上・+1 が右上・0 度は 0）
    ///   - angle: 縦からの角度（度）
    ///   - name: 記録の名前
    /// - Returns: 表の 1 マス（縦・横・なし・両方・戻せず など。判定が出なかったら末尾に *）
    private func measureDiagonal(page: Int, inner: Int?, horizontalSign: CGFloat, angle: Int, name: String) throws -> String {
        guard let before = try returnTo(page: page, inner: inner, name: "測定 \(name) の前に戻す") else {
            stepLog.append("測定 \(name): 戻せなかったので払わない（この回は測っていない）")
            return "戻せず"
        }
        // dx = 長さ·sinθ（向きの符号つき）、dy = -長さ·cosθ（上へ）
        let radians = Double(angle) * Double.pi / 180
        let dx = horizontalSign * Self.measureDragLength * CGFloat(sin(radians))
        let dy = -Self.measureDragLength * CGFloat(cos(radians))
        let gestureText = String(format: "dx=%.1f dy=%.1f", Double(dx), Double(dy))
        let result = try measureStep("測定 \(name) の払い（\(gestureText)）", before: before, waitsForLostFinish: true) {
            drag(dx: dx, dy: dy, velocity: .fast, hold: 0)
        }
        let after = result.after
        let moved = after.visibleIndex - before.visibleIndex

        // 横の前後と、表のマス
        var horizontalText = "-"
        var cell: String
        if moved == 0 {
            if inner == nil {
                cell = "なし"
            } else {
                horizontalText = "\(before.inner) → \(after.inner)"
                cell = after.inner == before.inner ? "なし" : "横"
            }
        } else {
            let vertical = moved == 1 ? "縦" : "縦\(moved)"
            if inner == nil {
                // 横めくりでないページには横が無い
                cell = vertical
            } else if let back = try returnTo(page: page, inner: nil, name: "測定 \(name) の後に横を読むため \(page) 枚目へ戻す") {
                // 縦に動いた。狙いのページへ戻って、横も一緒に動いていないかを見る
                horizontalText = "\(before.inner) → \(back.inner)（\(page) 枚目へ戻って読んだ）"
                if back.inner == before.inner {
                    cell = vertical
                } else {
                    cell = "両方"
                    problems.append("測定 \(name): 1 回の払いで縦と横の両方が動いた（縦 \(moved) 枚・横 \(before.inner) → \(back.inner)）")
                }
            } else {
                horizontalText = "読めず（\(page) 枚目へ戻せなかった）"
                cell = "\(vertical)（横は読めず）"
            }
        }
        // 印 * は、見失いの待ちの後に読み直した数で決める（判定の待ちに間に合わず、その後に出た判定も「出た」に数える）
        let judged = after.judgeCount > before.judgeCount
        if !judged {
            cell += "*"
        }
        let judgedText = if !judged {
            "（判定なし）"
        } else if !result.judged {
            "（判定の待ち \(Int(Self.measureJudgementTimeoutSeconds)) 秒の間には静まらず、その後の読み直しまでに出た）"
        } else {
            ""
        }
        stepLog.append(
            "測定 \(name): 縦 \(moved) 枚・横 \(horizontalText)・判定 +\(after.judgeCount - before.judgeCount)\(judgedText)"
                + "・見失い +\(after.lostFinishCount - before.lostFinishCount) → \(cell)"
        )
        return cell
    }

    /// 狙いのページ（と横の位置）へ、まっすぐの払い（swipeUp / swipeDown / swipeLeft / swipeRight）で戻す
    ///
    /// 読むたびに、見えているページ（c）と横の位置を狙いと比べ、違えば 1 回だけ払って読み直す（縦が先・横は縦が合ってから）。
    /// 横は、左へ払うと次へ・右へ払うと前へ動く（testInnerHorizontalPagesThenVertical と同じ向き）。
    /// `returnSwipeLimit` 回払っても着かなければ nil を返す（着いたことにしない）。
    /// 払って着いたときは、見失いの数が表示に出るまで待って読み直し、まだ狙いにいることを確かめてから返す
    /// （戻しの払いの見失いが、次の測る払いの分に混ざらないように）。
    /// 戻しの払いで動かなかったことは問題にしない（数回で戻せなければ「戻せず」になるだけ）。
    /// - Parameters:
    ///   - page: 狙いのページの番号（この試験では並びから抜かないので、c の文字がページの番号になる）
    ///   - inner: 狙いの横の位置（1 始まり）。nil なら横は見ない（縦だけ合わせる）
    ///   - name: 記録の名前
    /// - Returns: 狙いにいることを確かめた読み。戻せなければ nil
    private func returnTo(page: Int, inner: Int?, name: String) throws -> Reading? {
        var reading = try read()
        var swipes = 0
        while true {
            guard let visible = Int(reading.visible) else {
                stepLog.append("\(name): 見えているページが番号でないので戻せない（\(reading.summary)）")
                return nil
            }
            let innerNow = Int(reading.inner)
            if visible == page, inner == nil || innerNow == inner {
                guard swipes > 0 else { return reading }
                // 払って着いた。見失いの数が出るまで待ってから、まだ狙いにいるかを読み直す
                Thread.sleep(forTimeInterval: Self.lostFinishPublishSeconds)
                let settled = try read()
                // 待つ間に増えた見失い・止まり損ねを、この戻しの分として出す（finish の合計だけでは、どの払いの分か分からないため）
                checkConsistency("\(name)（着いた後に待って読み直した）", before: reading, after: settled)
                guard settled.visible == reading.visible, settled.inner == reading.inner else {
                    stepLog.append("\(name): 着いた後に動いた（\(reading.summary) → \(settled.summary)）")
                    return nil
                }
                return settled
            }
            guard swipes < Self.returnSwipeLimit else {
                let innerText = inner.map { String($0) } ?? "見ない"
                stepLog.append("\(name): \(swipes) 回払っても狙い（\(page) 枚目・横 \(innerText)）に着かなかった（\(reading.summary)）")
                return nil
            }
            swipes += 1
            let label = "\(name) \(swipes) 回目"
            if visible != page {
                let goesUp = visible < page
                reading = try measureStep("\(label)（\(goesUp ? "上へ" : "下へ")）", before: reading, waitsForLostFinish: false) {
                    if goesUp {
                        app.swipeUp(velocity: .fast)
                    } else {
                        app.swipeDown(velocity: .fast)
                    }
                }.after
            } else if let target = inner, let now = innerNow {
                let goesNext = now < target
                let result = try measureStep("\(label)（\(goesNext ? "左へ" : "右へ")）", before: reading, waitsForLostFinish: false) {
                    if goesNext {
                        app.swipeLeft(velocity: .fast)
                    } else {
                        app.swipeRight(velocity: .fast)
                    }
                }
                if result.after.visibleIndex != reading.visibleIndex {
                    stepLog.append("\(label): 横へ払ったのに縦が動いた（\(reading.visible) → \(result.after.visible)）")
                }
                reading = result.after
            } else {
                stepLog.append("\(name): 横の位置が読めないので戻せない（\(reading.summary)）")
                return nil
            }
        }
    }

    /// 1 回払って、判定が出て静まるまで待って読む（測る払いと戻しの払い用。進む・進まないは合否にしない）
    ///
    /// `step` との違い:
    /// - 許す動きを決めない（動いた枚数は記録に残すだけ。上へ払って進まなかった・戻った、も問題にしない）
    /// - 判定（d）が増えなくても問題にしない（何も動かなかったときは判定が出ないため。増えて静まったかを返し、記録に残す）
    ///
    /// `step` と同じく問題に入れるもの: 2 枚以上動いた・onSettle の数が動いた枚数と合わない・a≠c・ずれ超え・見失い。
    /// - Parameters:
    ///   - name: 記録と失敗の文に出す名前
    ///   - before: 払う前の読み（呼ぶ側が狙いどおりと確かめた読みを、そのまま「前」に使う）
    ///   - waitsForLostFinish: 判定の後、見失いの数が表示に出るまで待ってから読み直すか（測る払いだけ true）
    ///   - gesture: 払う
    /// - Returns: 払った後の読みと、判定が増えて静まったか
    private func measureStep(
        _ name: String,
        before: Reading,
        waitsForLostFinish: Bool,
        gesture: () -> Void
    ) throws -> (after: Reading, judged: Bool) {
        gesture()
        let waited = try waitForJudgementIfAny(after: before.judgeCount, timeout: Self.measureJudgementTimeoutSeconds)
        var after = waited.reading
        if waitsForLostFinish {
            Thread.sleep(forTimeInterval: Self.lostFinishPublishSeconds)
            after = try read()
        }

        let moved = after.visibleIndex - before.visibleIndex
        let settled = after.settleCount - before.settleCount
        let judgedText = waited.judged ? "" : "（判定の待ちの間には、増えて静まらなかった）"
        stepLog.append(
            "\(name): 動いた \(moved) 枚・onSettle +\(settled)・判定 +\(after.judgeCount - before.judgeCount)\(judgedText)・\(after.summary)"
        )
        if abs(moved) > 1 {
            problems.append("\(name): 1 回の払いで \(moved) 枚動いた")
        }
        if settled != abs(moved) {
            problems.append("\(name): onSettle が \(settled) 回増えたのに、動いたのは \(moved) 枚")
        }
        checkConsistency(name, before: before, after: after)
        return (after, waited.judged)
    }

    /// 判定（d）が `previous` より増え、その後しばらく次の判定が出なくなるまで待ってから読む（増えなくても問題にしない）
    ///
    /// 待ち方は `waitForJudgement` と同じ。違うのは、時間内に増えて静まらなかったときに問題へ入れず、
    /// そのときの値と「増えて静まった判定が無かった」ことを返すところ（`measureStep` の説明）。
    /// - Returns: 読みと、判定が増えて静まったか
    private func waitForJudgementIfAny(after previous: Int, timeout: TimeInterval) throws -> (reading: Reading, judged: Bool) {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            let reading = try read()
            guard reading.judgeCount > previous else {
                Thread.sleep(forTimeInterval: 0.1)
                continue
            }
            Thread.sleep(forTimeInterval: Self.quietAfterJudgementSeconds)
            let confirmed = try read()
            if confirmed.judgeCount == reading.judgeCount {
                return (confirmed, true)
            }
        }
        return try (read(), false)
    }

    // MARK: - 起動と終わり

    /// 見本を起動し、最初の判定が出るまで待つ
    /// - Parameter loadDelay: 読み足しを待つ秒数（起動の引数で渡す）
    private func launch(loadDelay: String) throws {
        app = XCUIApplication()
        app.launchArguments = ["UI_TESTING", Self.previewArgument, Self.loadDelayArgument, loadDelay]
        app.launch()

        let judge = app.descendants(matching: .any)["\(Self.identifierPrefix)judgeCount"].firstMatch
        XCTAssertTrue(judge.waitForExistence(timeout: 20), "見本の画面が出ない（\(Self.previewArgument) が効いていない）")
        let first = try waitForJudgement(after: 0, step: "起動")
        stepLog.append("起動（読み足しの待ち \(loadDelay) 秒）: \(first.summary)")
        if first.current != "1" || first.visible != "1" {
            problems.append("起動の直後に 1 枚目が出ていない: \(first.summary)")
        }
    }

    /// 試験の終わりに、全体の数を読んでまとめて確かめる
    /// - Parameter title: 失敗の文の頭（払った回数と進んだ枚数を入れる）
    private func finish(_ title: String) throws {
        // ページ送りの見張り（静まってから 1 秒）が印を下ろした数が、見本の表示に出るまで待つ
        Thread.sleep(forTimeInterval: 2)
        let last = try read()
        stepLog.append("終わり: \(last.summary)")
        if last.judgeCount < 1 {
            problems.append("判定した回数が 0（測れていない）")
        }
        if last.pageMismatchCount > 0 || last.offsetMissCount > 0 {
            problems.append("止まり損ね: 判定 \(last.judgeCount) 回のうち a≠c \(last.pageMismatchCount) 回・ずれ > 0.5pt \(last.offsetMissCount) 回")
        }
        if last.lostFinishCount > 0 {
            problems.append("ページ送りの見張りが didFinish を見失った: \(last.lostFinishCount) 回")
        }
        stepLog.append(title)
        XCTAssertTrue(problems.isEmpty, "\(title)\n" + problems.joined(separator: "\n"))
    }

    // MARK: - 1 回の払い

    /// 払う前に読み、払い、判定が出て静まるまで待って読み、動いた枚数を確かめる
    /// - Parameters:
    ///   - name: 記録と失敗の文に出す名前
    ///   - expected: 払う前の様子から、許す動き（+1 が上へ 1 枚）を決める
    ///   - gesture: 払う
    /// - Returns: 払う前と後の読み
    @discardableResult
    private func step(
        _ name: String,
        expected: (Reading) -> Set<Int>,
        gesture: () -> Void
    ) throws -> (before: Reading, after: Reading) {
        let before = try read()
        let allowed = expected(before)
        gesture()
        let after = try waitForJudgement(after: before.judgeCount, step: name)

        let moved = after.visibleIndex - before.visibleIndex
        let settled = after.settleCount - before.settleCount
        stepLog.append("\(name): 動いた \(moved) 枚（許す \(allowed.sorted())）・onSettle +\(settled)・\(after.summary)")
        if abs(moved) > 1 {
            problems.append("\(name): 1 回の払いで \(moved) 枚動いた")
        }
        if !allowed.contains(moved) {
            problems.append("\(name): \(allowed.sorted()) 枚のはずが \(moved) 枚（払う前 \(before.summary)）")
        }
        if settled != abs(moved) {
            problems.append("\(name): onSettle が \(settled) 回増えたのに、動いたのは \(moved) 枚")
        }
        checkConsistency(name, before: before, after: after)
        return (before, after)
    }

    /// 払いの後の読みで、知らせと見え方が一致しているか・止まり損ねが増えていないかを見る
    private func checkConsistency(_ name: String, before: Reading, after: Reading) {
        if after.current != after.visible {
            problems.append("\(name): 外の今のページ（a）\(after.current) と、真ん中に見えるページ（c）\(after.visible) が違う")
        }
        if after.pageMismatchCount > before.pageMismatchCount {
            problems.append("\(name): 止まり損ね（a≠c）が \(after.pageMismatchCount - before.pageMismatchCount) 回増えた")
        }
        if after.offsetMissCount > before.offsetMissCount {
            problems.append("\(name): 止まり損ね（ずれ > 0.5pt）が \(after.offsetMissCount - before.offsetMissCount) 回増えた（ずれ \(after.visibleOffset)pt）")
        }
        if after.lostFinishCount > before.lostFinishCount {
            problems.append("\(name): ページ送りの見張りが didFinish を見失った（+\(after.lostFinishCount - before.lostFinishCount)。前の払いの分のこともある）")
        }
    }

    /// 上へ払ったときに許す動き（払う前の様子から決める）
    ///
    /// 次のページがあれば 1 枚。末尾で読み足しを待っている間は、払う直前に届いたかどうかで 0 も 1 もありうる。
    private func upMoves(_ before: Reading) -> Set<Int> {
        if before.hasNext {
            return [1]
        }
        return before.isLoading ? [0, 1] : [0]
    }

    /// 下へ払ったときに許す動き（前のページがあれば 1 枚戻る）
    private func downMoves(_ before: Reading) -> Set<Int> {
        before.visibleIndex > 0 ? [-1] : [0]
    }

    /// 座標を指定して引く（斜めの払い・弱い払い）
    ///
    /// 引く向きの逆側から始める（画面の外へはみ出さないように）。左上の計測と右上のボタンには掛からない高さから始める。
    /// - Parameters:
    ///   - dx: 横に引く量（pt。右が +）
    ///   - dy: 縦に引く量（pt。下が +）
    ///   - velocity: 引く速さ
    ///   - hold: 引き終わってから指を離すまでの時間（秒。止めてから離すと勢いが 0 になる）
    private func drag(dx: CGFloat, dy: CGFloat, velocity: XCUIGestureVelocity, hold: TimeInterval) {
        let startX: CGFloat = dx > 0 ? 0.25 : (dx < 0 ? 0.75 : 0.5)
        let startY: CGFloat = dy < 0 ? 0.68 : 0.35
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: startX, dy: startY))
        let end = start.withOffset(CGVector(dx: dx, dy: dy))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: velocity, thenHoldForDuration: hold)
    }

    // MARK: - 待つ

    /// 判定（d）が `previous` より増え、その後しばらく次の判定が出なくなるまで待ってから読む
    ///
    /// 払いの途中（抜いた直後など）の判定で止まらないよう、最後の判定の後に静まっていることまで待つ。
    /// 増えなければ「測れていない」を問題に記録して、そのときの値を返す。
    private func waitForJudgement(after previous: Int, step name: String, timeout: TimeInterval = 10) throws -> Reading {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            let reading = try read()
            guard reading.judgeCount > previous else {
                Thread.sleep(forTimeInterval: 0.1)
                continue
            }
            Thread.sleep(forTimeInterval: Self.quietAfterJudgementSeconds)
            let confirmed = try read()
            if confirmed.judgeCount == reading.judgeCount {
                return confirmed
            }
        }
        problems.append("\(name): \(Int(timeout)) 秒待っても、判定（d）が増えて静まらない（測れていない）")
        return try read()
    }

    /// 並びの枚数が増える（読み足しが届く）まで待つ
    private func waitForPageCount(greaterThan count: Int, step name: String, timeout: TimeInterval) throws -> Reading {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            let reading = try read()
            if reading.pageCount > count {
                stepLog.append("\(name): 並びが \(count) → \(reading.pageCount) 枚")
                return reading
            }
            Thread.sleep(forTimeInterval: 0.2)
        }
        problems.append("\(name): \(Int(timeout)) 秒待っても読み足しが届かない（並び \(count) 枚のまま）")
        return try read()
    }

    // MARK: - 計測を読む

    /// 左上の計測を 1 回読んだもの（識別子は SkyGazePagerSampleView.swift の SkyGazeSample.* と同じ）
    private struct Reading {
        /// a: 外から見た今のページ
        let current: String
        /// 最後に onSettle で受けたページ
        let lastSettled: String
        /// b: onSettle の回数
        let settleCount: Int
        /// c: 真ん中に見えているページ
        let visible: String
        /// c: ずれ（pt の文字）
        let visibleOffset: String
        /// a の並びの中の位置
        let currentIndex: Int
        /// c の並びの中の位置
        let visibleIndex: Int
        /// d: 判定した回数
        let judgeCount: Int
        /// d: a≠c の回数
        let pageMismatchCount: Int
        /// d: ずれ > 0.5pt の回数
        let offsetMissCount: Int
        /// 横めくりの何枚目か（1 始まり。横めくりでなければ "-"）
        let inner: String
        /// 並びの枚数
        let pageCount: Int
        /// 読み足しを待っているか
        let isLoading: Bool
        /// ページ送りの見張りが didFinish を見失った回数
        let lostFinishCount: Int

        /// 見えているページの後ろに、まだページがあるか
        var hasNext: Bool {
            visibleIndex >= 0 && visibleIndex < pageCount - 1
        }

        /// 記録用の 1 行
        var summary: String {
            "a=\(current) c=\(visible) ずれ=\(visibleOffset) 位置=\(visibleIndex)/\(pageCount) b=\(settleCount) "
                + "最後のonSettle=\(lastSettled) 判定=\(judgeCount) a≠c=\(pageMismatchCount) ずれ超え=\(offsetMissCount) "
                + "横=\(inner) 読み足し中=\(isLoading ? 1 : 0) 見失い=\(lostFinishCount)"
        }
    }

    /// 計測を 1 回で全部読む（画面の写しを 1 回だけ取り、その中から識別子で拾う）
    ///
    /// 値ごとに要素を問い合わせると 1 回の読みが遅くなり、値と値の間で画面が変わることもあるため、写しから読む。
    private func read() throws -> Reading {
        let values = try hudValues()
        func text(_ key: String) throws -> String {
            try XCTUnwrap(values[key], "計測 \(key) が画面に無い")
        }
        func number(_ key: String) throws -> Int {
            let raw = try text(key)
            return try XCTUnwrap(Int(raw), "計測 \(key) が数字でない: \(raw)")
        }
        return try Reading(
            current: text("current"),
            lastSettled: text("lastSettled"),
            settleCount: number("settleCount"),
            visible: text("visible"),
            visibleOffset: text("visibleOffset"),
            currentIndex: number("currentIndex"),
            visibleIndex: number("visibleIndex"),
            judgeCount: number("judgeCount"),
            pageMismatchCount: number("pageMismatchCount"),
            offsetMissCount: number("offsetMissCount"),
            inner: text("inner"),
            pageCount: number("pageCount"),
            isLoading: text("isLoading") == "1",
            lostFinishCount: number("lostFinishCount")
        )
    }

    /// 画面の写しから、計測の識別子とその文字を拾う（キーは識別子の頭を除いたもの）
    private func hudValues() throws -> [String: String] {
        let root = try app.snapshot()
        var values: [String: String] = [:]
        var stack: [XCUIElementSnapshot] = [root]
        while let node = stack.popLast() {
            if node.identifier.hasPrefix(Self.identifierPrefix) {
                values[String(node.identifier.dropFirst(Self.identifierPrefix.count))] = node.label
            }
            stack.append(contentsOf: node.children)
        }
        return values
    }
}
