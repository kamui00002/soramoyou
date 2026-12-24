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
//  sky-gaze 4.2（並びの変更に強いページ送り）で足した試験は「Tests（sky-gaze 4.2 …）」の節と、ステータスバーの試験。
//  見本の起動の引数（-SkyGazeSampleTotal・-SkyGazeSampleFailLoads・-SkyGazeSampleChangeButtons）を足して起動する。
//  4.1 の試験は、引数を足さずに起動するので、見本は 4.1 のまま動く。
//  「払いの途中」は、見本の仕掛けが、縦のページ送りの中のスクロールが動いていると確かめてから当てる（時刻に頼らない）。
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
    /// 全部の枚数を変える起動の引数（sky-gaze 4.2）
    private static let totalArgument = "-SkyGazeSampleTotal"
    /// 続きの読み込みを、最初からこの回数だけ失敗させる起動の引数（sky-gaze 4.2）
    private static let failLoadsArgument = "-SkyGazeSampleFailLoads"
    /// 左下に、並びを変える試験用のボタンを出す起動の引数（sky-gaze 4.2）
    private static let changeButtonsArgument = "-SkyGazeSampleChangeButtons"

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
    /// ⏭️ ふだんは飛ばす（2026-12-19・利用者の決定。合否の試験ではなく、長くかかるため）。試験の中身・払い・期待は 4.1 のまま。
    ///    流すときだけ、試験の側に環境変数 `SKYGAZE_MEASURE_ANGLES=1` を渡す。xcodebuild からは、頭に `TEST_RUNNER_` を付けて渡す
    ///    （`TEST_RUNNER_` を付けた変数は、頭を外した名前で試験の側に届く）。例:
    ///    `TEST_RUNNER_SKYGAZE_MEASURE_ANGLES=1 xcodebuild test -project Soramoyou/Soramoyou.xcodeproj -scheme Soramoyou`
    ///    `-destination 'id=<シミュレーター>' -parallel-testing-enabled NO`
    ///    `-only-testing:SoramoyouUITests/SkyGazePagerUITests/testMeasureDiagonalAnglesOnInnerPages`
    ///    Xcode から流すときは、スキームの Test の Arguments の Environment Variables に `SKYGAZE_MEASURE_ANGLES` = `1` を足す。
    func testMeasureDiagonalAnglesOnInnerPages() throws {
        // 環境変数が無いときは飛ばす（上の ⏭️）。ここより下は 4.1 のまま
        try XCTSkipUnless(
            ProcessInfo.processInfo.environment["SKYGAZE_MEASURE_ANGLES"] == "1",
            "測るための試験なので、ふだんは飛ばす。流すときは環境変数 SKYGAZE_MEASURE_ANGLES=1（xcodebuild からは TEST_RUNNER_SKYGAZE_MEASURE_ANGLES=1）"
        )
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

    /// ステータスバーをタップしても、縦のページが動かず、onSettle も増えない（sky-gaze 4.2・scrollsToTop の陽性対照）
    ///
    /// 横めくりの無いページでは、`scrollsToTop` が true のスクロールが、縦のページ送り（UIPageViewController）の中の 1 つだけになりうる。
    /// そのままだと、ステータスバーのタップで UIKit がそのスクロールを先頭へ動かし、`didFinishAnimating` なしでページが変わるおそれがある
    /// （指揮の見立て。未確認）。縦のページ送りと横めくりの中のスクロールの `scrollsToTop` を false にして防ぐ。
    ///
    /// - タップする場所: 3 枚目（横めくり）を抜いて 4 枚目へ移る。隣は 2 枚目と 5 枚目で、どちらも横めくりでない
    ///   （隣に横めくりのスクロールがあると、true の候補が 2 つ以上になって、直す前でも動かないかもしれないため）。
    ///   1 枚目は前のページが無く、先頭へ動かされても変化が見えないので使わない
    /// - ステータスバーは、左の時計のあたりを座標でタップする（iPhone 18 Pro は真ん中が Dynamic Island のため）
    /// - 動きで見るもの: タップの後に、外の今のページ（a）と見えているページ（c）が 4 枚目のまま・onSettle が増えない・
    ///   見回りの合わせ直しが増えない・止まり損ねと見失いが増えない
    /// - 状態で見るもの: 縦のページ送りの中のスクロールの `scrollsToTop` が false（"0"）。
    ///   横めくりのページ（6 枚目）で、その下のスクロールが 1 つ以上あり、true が 0 個
    ///
    /// ⚠️ 直す前に流しても動かなかったときは、「タップが届いていない」か「もともと先頭へ動かされない」かを、動きだけでは区別できない。
    ///    `scrollsToTop` の値と数を記録に残すので、そこから読む。
    /// ⚠️ 合わせ直しの数・scrollsToTop の値は、既存の読み（Reading）には入れず、計測の写しから直に読む。
    /// 📝 直す前に 1 回流した結果（2026-12-19・iOS 27・iPhone 18 Pro のシミュレーター）:
    ///    縦のページ送りの中のスクロールは、直す前から `scrollsToTop` が false だった（UIPageViewController 自身が切っているとみられる）。
    ///    4 枚目では窓の中に true のスクロールが 0 個で、タップしても何も動かなかった（タップが届いたかは分からない）。
    ///    落ちたのは、6 枚目で横めくりの中のスクロールが true（全部/true = 1/1）だった 1 点だけ。
    ///    つまり、この試験の「動き」の側は直しの証拠にならない（直す前でも通る）。証拠になるのは「状態」の側（横めくりの中が false）だけ。
    func testStatusBarTapDoesNotMovePage() throws {
        try launch(loadDelay: "0.4")

        /// scrollsToTop の 3 つの値を、記録用の 1 行にする
        func scrollsToTopSummary() throws -> String {
            try "縦の scrollsToTop=\(hudText("pagerScrollsToTop"))・中のスクロール 全部/true=\(hudText("innerScrollViews"))"
                + "・窓の中で true \(hudText("scrollsToTopCount")) 個"
        }

        // 3 枚目へ進み、抜いて 4 枚目へ（隣は 2 と 5）
        for count in 1 ... 2 {
            try step("3 枚目へ \(count) 回目", expected: upMoves) {
                app.swipeUp(velocity: .fast)
            }
        }
        let removeButton = app.buttons["\(Self.identifierPrefix)removeButton"]
        XCTAssertTrue(removeButton.waitForExistence(timeout: 5), "「今のページを抜く」ボタンが無い")
        let beforeRemove = try read()
        removeButton.tap()
        let atFour = try waitForJudgement(after: beforeRemove.judgeCount, step: "3 枚目を抜いて 4 枚目へ")
        stepLog.append("3 枚目を抜いて 4 枚目へ: \(atFour.summary)")
        guard atFour.current == "4", atFour.visible == "4" else {
            problems.append("3 枚目を抜いても 4 枚目へ移っていない（この試験の前提が崩れた）: \(atFour.summary)")
            try finish("ステータスバーのタップ")
            return
        }
        // 4 枚目では後ろが 4 枚なので読み足しが走る。届いてから、タップの前の様子を読む（読み足しをタップの結果と取り違えないため）。
        // 並びが足されても見えているページは変わらないので判定は出ない。届いた後、ページ送りが並びを当て終わるよう 1 秒だけ待つ
        if atFour.isLoading {
            _ = try waitForPageCount(greaterThan: atFour.pageCount, step: "4 枚目で読み足しを待つ", timeout: 10)
            Thread.sleep(forTimeInterval: 1)
        }

        // ステータスバーをタップする
        let tapBefore = try read()
        let correctionsBefore = try hudNumber("quietCorrectionCount")
        try stepLog.append("ステータスバーをタップする前: \(tapBefore.summary)・\(scrollsToTopSummary())")
        let statusBar = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0)).withOffset(CGVector(dx: 60, dy: 22))
        statusBar.tap()
        // 何かが動けば判定が出る。動かなければ判定は出ない（それを問題にしない版で待つ）
        let waited = try waitForJudgementIfAny(after: tapBefore.judgeCount, timeout: 3)
        // 合わせ直し・見失いは、静まってから約 1 秒後にも数えられるので、待ってから読み直す
        Thread.sleep(forTimeInterval: 2)
        let tapAfter = try read()
        let correctionsAfter = try hudNumber("quietCorrectionCount")
        try stepLog.append(
            "ステータスバーをタップした後: 判定 +\(tapAfter.judgeCount - tapBefore.judgeCount)"
                + (waited.judged ? "（何かが動いた）" : "（何も動かなかった）")
                + "・onSettle +\(tapAfter.settleCount - tapBefore.settleCount)・合わせ直し +\(correctionsAfter - correctionsBefore)"
                + "・\(tapAfter.summary)・\(scrollsToTopSummary())"
        )
        if tapAfter.current != "4" || tapAfter.visible != "4" {
            problems.append("ステータスバーのタップでページが動いた（4 枚目のはずが a=\(tapAfter.current) c=\(tapAfter.visible)）")
        }
        if tapAfter.settleCount != tapBefore.settleCount {
            problems.append("ステータスバーのタップで onSettle が \(tapAfter.settleCount - tapBefore.settleCount) 回呼ばれた")
        }
        if correctionsAfter != correctionsBefore {
            problems.append("ステータスバーのタップの後、見回りの合わせ直しが \(correctionsAfter - correctionsBefore) 回起きた")
        }
        checkConsistency("ステータスバーをタップ", before: tapBefore, after: tapAfter)
        let pagerScrollsToTop = try hudText("pagerScrollsToTop")
        if pagerScrollsToTop != "0" {
            problems.append("縦のページ送りの中のスクロールの scrollsToTop が false でない（\(pagerScrollsToTop)）")
        }

        // 横めくりのページ（6 枚目）へ進み、横めくりの中のスクロールの scrollsToTop も false かを見る
        for count in 1 ... 2 {
            try step("6 枚目へ \(count) 回目", expected: upMoves) {
                app.swipeUp(velocity: .fast)
            }
        }
        let atSix = try read()
        try stepLog.append("6 枚目（横めくり）: \(atSix.summary)・\(scrollsToTopSummary())")
        if atSix.visible != "6" {
            problems.append("6 枚目（横めくり）に着いていない: \(atSix.summary)")
        } else {
            let inner = try hudText("innerScrollViews").split(separator: "/").map { Int($0) }
            if inner.count != 2 || (inner[0] ?? 0) < 1 {
                try problems.append("6 枚目（横めくり）で、縦のページ送りの下にスクロールが見つからない（\(hudText("innerScrollViews"))。空で通らないよう問題にする）")
            } else if inner[1] != 0 {
                try problems.append("6 枚目（横めくり）で、横めくりの中のスクロールの scrollsToTop が false でない（全部/true = \(hudText("innerScrollViews"))）")
            }
        }
        try finish("ステータスバーのタップ")
    }

    // MARK: - Tests（sky-gaze 4.2: 並びの変更に強いページ送り）

    /// 続きの失敗（`.loadFailed`）: 読み足しが失敗すると末尾に 1 枚付き、そこへ払って止まれる。やり直しが失敗しても 1 枚のまま、
    /// 成功すると新しい投稿に置き換わり、今のページもそこへ移る（`SkyGazeViewModel.retryLoadMore` と同じ変え方）
    ///
    /// - 起動の引数で、続きの読み込みを最初の 2 回だけ失敗させる（4 枚目で始まる読み足し＝1 回目・やり直し 1 回目＝2 回目）
    /// - 末尾が `.loadFailed` の間は、止まっても自動では読み足さない（読み込み中が立たず、並びも増えない）
    /// - やり直しの成功で今のページが移るのは外が決めた移動なので、onSettle は増えない
    func testLoadFailedPageAndRetry() throws {
        try launch(loadDelay: "0.4", extraArguments: [Self.failLoadsArgument, "2"])

        for count in 1 ... 3 {
            try step("4 枚目へ \(count) 回目", expected: upMoves) {
                app.swipeUp(velocity: .fast)
            }
        }
        // 4 枚目で始まった読み足し（1 回目）は失敗し、末尾に .loadFailed が 1 枚付く（8 → 9 枚）
        let failed = try waitForPageCount(greaterThan: 8, step: "4 枚目の読み足しが失敗するのを待つ", timeout: 10)
        if failed.pageCount != 9 || failed.isLoading {
            problems.append("読み足しの失敗の後: 並び 9 枚・読み込み中でない、のはずが \(failed.summary)")
        }
        // 5〜8 枚目を通って .loadFailed へ
        for count in 1 ... 5 {
            let result = try step("末尾の .loadFailed へ \(count) 回目", expected: upMoves) {
                app.swipeUp(velocity: .fast)
            }
            if result.after.isLoading || result.after.pageCount != 9 {
                problems.append("末尾の .loadFailed へ \(count) 回目: 末尾が .loadFailed なのに読み足しが走った（\(result.after.summary)）")
            }
        }
        let onFailed = try read()
        guard onFailed.current == "loadFailed", onFailed.visible == "loadFailed" else {
            problems.append(".loadFailed のページに止まれていない（この試験の前提が崩れた）: \(onFailed.summary)")
            try finish("続きの失敗とやり直し")
            return
        }
        try step(".loadFailed で上へ（次は無いので進まない）", expected: { _ in [0] }) {
            app.swipeUp(velocity: .fast)
        }

        // やり直し 1 回目（失敗させる 2 回目）: .loadFailed は 1 枚のまま、今のページも .loadFailed のまま
        let beforeFirstRetry = try read()
        guard tapButton("retryButton", name: "やり直し 1 回目") else {
            try finish("続きの失敗とやり直し")
            return
        }
        let afterFirstRetry = try waitForLoadingToEnd(step: "やり直し 1 回目")
        stepLog.append("やり直し 1 回目（失敗させる）: \(afterFirstRetry.summary)")
        if afterFirstRetry.pageCount != beforeFirstRetry.pageCount {
            problems.append("やり直し 1 回目（失敗）: 並びが \(beforeFirstRetry.pageCount) → \(afterFirstRetry.pageCount) 枚（.loadFailed は 1 枚のままのはず）")
        }
        if afterFirstRetry.current != "loadFailed" || afterFirstRetry.visible != "loadFailed" {
            problems.append("やり直し 1 回目（失敗）: .loadFailed のページのままでない（\(afterFirstRetry.summary)）")
        }
        if afterFirstRetry.settleCount != beforeFirstRetry.settleCount {
            problems.append("やり直し 1 回目（失敗）: onSettle が \(afterFirstRetry.settleCount - beforeFirstRetry.settleCount) 回呼ばれた")
        }
        checkConsistency("やり直し 1 回目（失敗）", before: beforeFirstRetry, after: afterFirstRetry)

        // やり直し 2 回目（成功）: .loadFailed が 9〜16 枚目に置き換わり、今のページは 9 枚目へ移る（onSettle は増えない）
        let beforeSecondRetry = try read()
        guard tapButton("retryButton", name: "やり直し 2 回目") else {
            try finish("続きの失敗とやり直し")
            return
        }
        let afterSecondRetry = try waitForJudgement(after: beforeSecondRetry.judgeCount, step: "やり直し 2 回目")
        stepLog.append("やり直し 2 回目（成功）: \(afterSecondRetry.summary)")
        if afterSecondRetry.current != "9" || afterSecondRetry.visible != "9" {
            problems.append("やり直し 2 回目（成功）: 9 枚目へ移っていない（\(afterSecondRetry.summary)）")
        }
        if afterSecondRetry.pageCount != 16 {
            problems.append("やり直し 2 回目（成功）: 並びが \(afterSecondRetry.pageCount) 枚（.loadFailed が 8 枚に置き換わって 16 枚のはず）")
        }
        if afterSecondRetry.settleCount != beforeSecondRetry.settleCount {
            problems.append("やり直し 2 回目（成功）: 外が決めた移動なのに onSettle が \(afterSecondRetry.settleCount - beforeSecondRetry.settleCount) 回呼ばれた")
        }
        if app.buttons["\(Self.identifierPrefix)retryButton"].exists {
            problems.append("やり直し 2 回目（成功）: .loadFailed が消えたのに「やり直す」が残っている")
        }
        checkConsistency("やり直し 2 回目（成功）", before: beforeSecondRetry, after: afterSecondRetry)

        // 払って進める。戻ると .loadFailed は無く、8 枚目に戻る
        let up = try step("やり直しの後に上へ", expected: upMoves) {
            app.swipeUp(velocity: .fast)
        }
        if up.after.visible != "10" {
            problems.append("やり直しの後に上へ: 10 枚目のはずが \(up.after.visible)")
        }
        let downToNine = try step("下へ（9 枚目へ）", expected: downMoves) {
            app.swipeDown(velocity: .fast)
        }
        if downToNine.after.visible != "9" {
            problems.append("下へ（9 枚目へ）: 9 枚目のはずが \(downToNine.after.visible)")
        }
        let downToEight = try step("下へ（.loadFailed は無いので 8 枚目へ）", expected: downMoves) {
            app.swipeDown(velocity: .fast)
        }
        if downToEight.after.visible != "8" {
            problems.append("下へ（.loadFailed は無いので 8 枚目へ）: 8 枚目のはずが \(downToEight.after.visible)")
        }
        try finish("続きの失敗とやり直し: 失敗 → .loadFailed に止まる → やり直しの失敗 → やり直しの成功 → 払って進む")
    }

    /// 続きの失敗の後、`.loadFailed` の手前の投稿にいるままやり直して成功すると、今のページはそのまま、次へ払うと新しい投稿へ進む
    ///
    /// `.loadFailed` は、UIPageViewController が「次」として覚えているかもしれないページ。やり直す前に弱く上へ払って戻し、
    /// 一度「次」の入れ物を作らせる。やり直しで並びが変わったら、覚えた前後を捨てて（dataSource の入れ直し）、次は新しい 9 枚目になることを見る。
    func testRetryFromEarlierPageReplacesLoadFailed() throws {
        try launch(loadDelay: "0.4", extraArguments: [Self.failLoadsArgument, "1"])

        for count in 1 ... 3 {
            try step("4 枚目へ \(count) 回目", expected: upMoves) {
                app.swipeUp(velocity: .fast)
            }
        }
        _ = try waitForPageCount(greaterThan: 8, step: "4 枚目の読み足しが失敗するのを待つ", timeout: 10)
        for count in 1 ... 4 {
            try step("8 枚目へ \(count) 回目", expected: upMoves) {
                app.swipeUp(velocity: .fast)
            }
        }
        let atEight = try read()
        guard atEight.visible == "8", atEight.hasNext else {
            problems.append("8 枚目（次が .loadFailed）にいない（この試験の前提が崩れた）: \(atEight.summary)")
            try finish("手前の投稿からのやり直し")
            return
        }
        try step("8 枚目で弱く上へ（次の .loadFailed を一度出して戻る）", expected: { _ in [0] }) {
            drag(dx: 0, dy: -60, velocity: .slow, hold: 0.3)
        }

        // やり直し（成功）: 今のページは 8 枚目のまま、.loadFailed が 9〜16 枚目に置き換わる
        let beforeRetry = try read()
        guard tapButton("retryButton", name: "8 枚目からやり直す") else {
            try finish("手前の投稿からのやり直し")
            return
        }
        let afterRetry = try waitForLoadingToEnd(step: "8 枚目からやり直す")
        stepLog.append("8 枚目からやり直す（成功）: \(afterRetry.summary)")
        if afterRetry.current != "8" || afterRetry.visible != "8" {
            problems.append("8 枚目からやり直す: 今のページが 8 枚目のままでない（\(afterRetry.summary)）")
        }
        if afterRetry.pageCount != 16 {
            problems.append("8 枚目からやり直す: 並びが \(afterRetry.pageCount) 枚（16 枚のはず）")
        }
        if afterRetry.settleCount != beforeRetry.settleCount {
            problems.append("8 枚目からやり直す: onSettle が \(afterRetry.settleCount - beforeRetry.settleCount) 回呼ばれた")
        }
        checkConsistency("8 枚目からやり直す", before: beforeRetry, after: afterRetry)

        let up = try step("やり直しの後に上へ（.loadFailed でなく 9 枚目へ）", expected: { _ in [1] }) {
            app.swipeUp(velocity: .fast)
        }
        if up.after.visible != "9" {
            problems.append("やり直しの後に上へ: 9 枚目のはずが \(up.after.visible)")
        }
        try finish("手前の投稿からのやり直し")
    }

    /// 1 巡（`.finished`）と新しい順番: 最後の投稿の次の `.finished` に止まれ、その先へは進まない。
    /// 新しい順番では、並びと今のページがいったん空になり（空の画面）、同じ投稿が別の順番で届いて、先頭から払って進める
    /// （`SkyGazeViewModel.startNewRound` と同じ変え方）
    ///
    /// - 全部の枚数を 10 枚にする（最初の 8 枚 → 4 枚目で始まる読み足しで 9・10 枚目と `.finished`）
    /// - `.finished` の手前の最後の投稿（10 枚目）を抜くと、次に残る `.finished` へ移る（`SkyGazeViewModel.removePostPages` の決まり）
    /// - 新しい順番の 1 回目は 6 枚目から始まる（6, 7, 8, 9, 10, 1, 2, 3。見本の `makeOrder`）。同じ投稿の ID が別の順番で戻る
    /// - 読み足しを待つ秒数は 20 秒（空の画面のうちに、読む・払う・判定を待つをするため。6 秒では負荷が少し上がると足りなくなる見込みで、
    ///   時刻に頼る試験にしないよう、testEndIsForgottenAfterLoad と同じ 20 秒の余裕を取る）
    /// - 空の画面のとき、計測は外の今のページ（a）も見えているページ（c）も "none" と読む（2026-12-19 指揮の決定「案 1」）
    func testFinishedPageAndNewRound() throws {
        try launch(loadDelay: "20", extraArguments: [Self.totalArgument, "10"])

        // 8 枚目まで（4 枚目で読み足しが始まる）
        for count in 1 ... 7 {
            try step("8 枚目へ \(count) 回目", expected: upMoves) {
                app.swipeUp(velocity: .fast)
            }
        }
        var atEight = try read()
        if !atEight.hasNext, atEight.isLoading {
            atEight = try waitForPageCount(greaterThan: atEight.pageCount, step: "8 枚目で読み足しを待つ", timeout: 30)
        }
        if atEight.pageCount != 11 {
            problems.append("読み足しの後: 並び 11 枚（10 枚と .finished）のはずが \(atEight.summary)")
        }
        // 9・10 枚目を通って .finished へ
        for count in 1 ... 3 {
            try step(".finished へ \(count) 回目", expected: upMoves) {
                app.swipeUp(velocity: .fast)
            }
        }
        let onFinished = try read()
        guard onFinished.current == "finished", onFinished.visible == "finished" else {
            problems.append(".finished のページに止まれていない（この試験の前提が崩れた）: \(onFinished.summary)")
            try finish("1 巡と新しい順番")
            return
        }
        try step(".finished で上へ（その先は無いので進まない）", expected: { _ in [0] }) {
            app.swipeUp(velocity: .fast)
        }
        let backToTen = try step("10 枚目へ戻る", expected: downMoves) {
            app.swipeDown(velocity: .fast)
        }
        if backToTen.after.visible != "10" {
            problems.append("10 枚目へ戻る: 10 枚目のはずが \(backToTen.after.visible)")
        }

        // 最後の投稿（10 枚目）を抜く: 次に残る .finished へ移る（onSettle は増えない）
        let beforeRemove = try read()
        guard tapButton("removeButton", name: "10 枚目を抜く") else {
            try finish("1 巡と新しい順番")
            return
        }
        let afterRemove = try waitForJudgement(after: beforeRemove.judgeCount, step: "10 枚目を抜く")
        stepLog.append("10 枚目（最後の投稿）を抜く: \(afterRemove.summary)")
        if afterRemove.current != "finished" || afterRemove.visible != "finished" {
            problems.append("10 枚目を抜く: 次に残る .finished へ移っていない（\(afterRemove.summary)）")
        }
        if afterRemove.pageCount != beforeRemove.pageCount - 1 {
            problems.append("10 枚目を抜く: 並びが 1 枚減っていない（\(beforeRemove.pageCount) → \(afterRemove.pageCount)）")
        }
        if afterRemove.settleCount != beforeRemove.settleCount {
            problems.append("10 枚目を抜く: onSettle が \(afterRemove.settleCount - beforeRemove.settleCount) 回呼ばれた")
        }
        checkConsistency("10 枚目を抜く", before: beforeRemove, after: afterRemove)

        // 新しい順番: 並びと今のページがいったん空になる（空の画面）
        let beforeRound = try read()
        guard tapButton("newRoundButton", name: "新しい順番") else {
            try finish("1 巡と新しい順番")
            return
        }
        let empty = try waitForJudgement(after: beforeRound.judgeCount, step: "新しい順番（空の画面）")
        stepLog.append("新しい順番（空の画面）: \(empty.summary)")
        if empty.pageCount != 0 || empty.current != "none" || empty.visible != "none" {
            problems.append("新しい順番: 並び 0 枚・a と c が none（空の画面）のはずが \(empty.summary)")
        }
        if empty.settleCount != beforeRound.settleCount {
            problems.append("新しい順番（空の画面）: onSettle が \(empty.settleCount - beforeRound.settleCount) 回呼ばれた")
        }
        checkConsistency("新しい順番（空の画面）", before: beforeRound, after: empty)

        // 空の画面のうちに上へ払っても、何も起きない（落ちない・onSettle は増えない）
        let beforeEmptySwipe = try read()
        app.swipeUp(velocity: .fast)
        let afterEmptySwipe = try waitForJudgementIfAny(after: beforeEmptySwipe.judgeCount, timeout: 1.5).reading
        stepLog.append("空の画面で上へ: \(afterEmptySwipe.summary)")
        if afterEmptySwipe.pageCount == 0 {
            if afterEmptySwipe.visible != "none" || afterEmptySwipe.settleCount != beforeEmptySwipe.settleCount {
                problems.append("空の画面で上へ: 空の画面のまま・onSettle が増えない、のはずが \(afterEmptySwipe.summary)")
            }
            checkConsistency("空の画面で上へ", before: beforeEmptySwipe, after: afterEmptySwipe)
        } else {
            // 空の画面のうちに確かめられなかった（待つ秒数が足りない）。黙って通さない
            problems.append("空の画面で上へ: 読む前に新しい順番が届いていて、空の画面での払いを確かめられなかった（\(afterEmptySwipe.summary)）")
        }

        // 新しい順番が届く: 6 枚目から（横めくりの位置は 1 枚目から）。
        // 先に並びが届いたことを待ってから判定を待つ（空の画面での払いの判定が遅れて出ると、それを届いた後の判定と取り違えるため）
        _ = try waitForPageCount(greaterThan: 0, step: "新しい順番が届くのを待つ", timeout: 30)
        let first = try waitForJudgement(after: afterEmptySwipe.judgeCount, step: "新しい順番が届く", timeout: 15)
        stepLog.append("新しい順番が届いた: \(first.summary)")
        if first.current != "6" || first.visible != "6" || first.pageCount != 8 || first.inner != "1" {
            problems.append("新しい順番が届いた: 6 枚目（横 1）・並び 8 枚のはずが \(first.summary)")
        }
        if first.settleCount != beforeRound.settleCount {
            problems.append("新しい順番が届いた: onSettle が \(first.settleCount - beforeRound.settleCount) 回呼ばれた")
        }
        checkConsistency("新しい順番が届いた", before: afterEmptySwipe, after: first)

        // 届いた後に払って進める・戻れる（先頭の 6 枚目より前は無い）
        let expectedVisibles: [(name: String, up: Bool, visible: String)] = [
            ("新しい順番で上へ 1 回目", true, "7"),
            ("新しい順番で上へ 2 回目", true, "8"),
            ("新しい順番で下へ 1 回目", false, "7"),
            ("新しい順番で下へ 2 回目", false, "6"),
            ("新しい順番の先頭で下へ（前は無い）", false, "6"),
        ]
        for move in expectedVisibles {
            let result = try step(move.name, expected: move.up ? upMoves : downMoves) {
                if move.up {
                    app.swipeUp(velocity: .fast)
                } else {
                    app.swipeDown(velocity: .fast)
                }
            }
            if result.after.visible != move.visible {
                problems.append("\(move.name): \(move.visible) 枚目のはずが \(result.after.visible)")
            }
        }
        try finish("1 巡と新しい順番: .finished に止まる → 最後の投稿を抜く → 空の画面 → 新しい順番が届く → 払って進む")
    }

    /// 最後の投稿（後ろにページが無い）を見ているときに、そのページを抜くと、前のページへ移る
    /// （`SkyGazeViewModel.removePostPages`: 次に残るページが無いので前へ）。読み足しが届いた後は、抜いたページを飛ばして進める
    ///
    /// 末尾が投稿のときだけ起きる場面なので、読み足しを待つ秒数を 20 秒にして、読み足しが届く前の 8 枚目（末尾）で抜く。
    /// 末尾が `.finished` のときに最後の投稿を抜く場面（次の `.finished` へ移る）は、testFinishedPageAndNewRound で見る。
    func testRemovingLastPostMovesToPrevious() throws {
        try launch(loadDelay: "20")

        for count in 1 ... 7 {
            try step("末尾へ \(count) 回目", expected: upMoves) {
                app.swipeUp(velocity: .fast)
            }
        }
        let atEnd = try read()
        guard atEnd.visible == "8", !atEnd.hasNext, atEnd.isLoading else {
            problems.append("読み足しが届く前に末尾（8 枚目）へ着けなかった（この試験の前提が崩れた）: \(atEnd.summary)")
            try finish("最後の投稿を抜く")
            return
        }
        guard tapButton("removeButton", name: "末尾の 8 枚目を抜く") else {
            try finish("最後の投稿を抜く")
            return
        }
        let afterRemove = try waitForJudgement(after: atEnd.judgeCount, step: "末尾の 8 枚目を抜く")
        stepLog.append("末尾の 8 枚目を抜く: \(afterRemove.summary)")
        if afterRemove.current != "7" || afterRemove.visible != "7" {
            problems.append("末尾の 8 枚目を抜く: 前の 7 枚目へ移っていない（\(afterRemove.summary)）")
        }
        if afterRemove.pageCount != atEnd.pageCount - 1 {
            problems.append("末尾の 8 枚目を抜く: 並びが 1 枚減っていない（\(atEnd.pageCount) → \(afterRemove.pageCount)）")
        }
        if afterRemove.settleCount != atEnd.settleCount {
            problems.append("末尾の 8 枚目を抜く: onSettle が \(afterRemove.settleCount - atEnd.settleCount) 回呼ばれた")
        }
        checkConsistency("末尾の 8 枚目を抜く", before: atEnd, after: afterRemove)

        _ = try waitForPageCount(greaterThan: afterRemove.pageCount, step: "抜いた後に読み足しを待つ", timeout: 30)
        let up = try step("読み足しの後に上へ（抜いた 8 枚目を飛ばして 9 枚目へ）", expected: { _ in [1] }) {
            app.swipeUp(velocity: .fast)
        }
        if up.after.visible != "9" {
            problems.append("読み足しの後に上へ: 9 枚目のはずが \(up.after.visible)")
        }
        let down = try step("下へ（8 枚目は無いので 7 枚目へ）", expected: downMoves) {
            app.swipeDown(velocity: .fast)
        }
        if down.after.visible != "7" {
            problems.append("下へ（8 枚目は無いので 7 枚目へ）: 7 枚目のはずが \(down.after.visible)")
        }
        try finish("最後の投稿を抜く: 前へ移る → 読み足しの後に、抜いたページを飛ばして進む")
    }

    /// 止まっているときに、今のページ以外（UIPageViewController が覚えている隣）を抜くと、次の払いは抜いたページを飛ばして 1 枚で止まり、
    /// onSettle は 1 回だけ
    ///
    /// 隣を覚えさせるため、抜く前に、その向きへ弱く払って戻す（UIPageViewController が隣の入れ物を一度作る）。
    /// - 3 枚目で次（4 枚目）を抜く → 上へ払うと 5 枚目
    /// - 5 枚目から 3 枚目へ戻り、前（2 枚目）を抜く → 下へ払うと 1 枚目
    func testRemovingNeighborWhileIdle() throws {
        try launch(loadDelay: "0.4", extraArguments: [Self.changeButtonsArgument])

        for count in 1 ... 2 {
            try step("3 枚目へ \(count) 回目", expected: upMoves) {
                app.swipeUp(velocity: .fast)
            }
        }
        try step("3 枚目で弱く上へ（次の 4 枚目を一度出して戻る）", expected: { _ in [0] }) {
            drag(dx: 0, dy: -60, velocity: .slow, hold: 0.3)
        }
        try removeNeighborAndCheck("removeNextButton", name: "3 枚目で次（4 枚目）を抜く")
        let up = try step("上へ（抜いた 4 枚目を飛ばして 5 枚目へ）", expected: upMoves) {
            app.swipeUp(velocity: .fast)
        }
        if up.after.visible != "5" {
            problems.append("上へ（抜いた 4 枚目を飛ばして 5 枚目へ）: 5 枚目のはずが \(up.after.visible)")
        }
        let back = try step("下へ（3 枚目へ）", expected: downMoves) {
            app.swipeDown(velocity: .fast)
        }
        if back.after.visible != "3" {
            problems.append("下へ（3 枚目へ）: 3 枚目のはずが \(back.after.visible)")
        }
        try step("3 枚目で弱く下へ（前の 2 枚目を一度出して戻る）", expected: { _ in [0] }) {
            drag(dx: 0, dy: 60, velocity: .slow, hold: 0.3)
        }
        try removeNeighborAndCheck("removePreviousButton", name: "3 枚目で前（2 枚目）を抜く")
        let down = try step("下へ（抜いた 2 枚目を飛ばして 1 枚目へ）", expected: downMoves) {
            app.swipeDown(velocity: .fast)
        }
        if down.after.visible != "1" {
            problems.append("下へ（抜いた 2 枚目を飛ばして 1 枚目へ）: 1 枚目のはずが \(down.after.visible)")
        }
        try finish("止まっているときに隣を抜く")
    }

    /// 払っている途中に、行き先（今のページの次）が並びから抜ける: 行き先に止まったことは知らせず、外の今のページ（払う前のページ）へ戻る
    ///
    /// SkyGazePager の決まり（didFinishAnimating で止まったページが、待っている間に並びから抜けていたら知らせず、
    /// 見回りで外の今のページへ合わせ直す）を、そのまま確かめる。次の払いは、抜いたページを飛ばして 1 枚で止まる。
    /// 払いの途中に並びを変えるのは、見本の仕掛け（「途中で次を抜く」）。スクロールが動いていると確かめてから当てるので、時刻に頼らない。
    func testRemovingNextPageInTheMiddleOfASwipe() throws {
        try launch(loadDelay: "0.4", extraArguments: [Self.changeButtonsArgument])

        try step("2 枚目へ", expected: upMoves) {
            app.swipeUp(velocity: .fast)
        }
        guard let result = try midSwipeStep("上へ払う途中で行き先（3 枚目）を抜く", arm: "removeNext", gesture: {
            app.swipeUp(velocity: .fast)
        }) else {
            try finish("払いの途中で行き先を抜く")
            return
        }
        if result.after.current != "2" || result.after.visible != "2" {
            problems.append("払いの途中で行き先を抜く: 払う前の 2 枚目へ戻っていない（\(result.after.summary)）")
        }
        if result.after.settleCount != result.before.settleCount {
            problems.append("払いの途中で行き先を抜く: 抜けたページに止まったのに onSettle が \(result.after.settleCount - result.before.settleCount) 回呼ばれた")
        }
        if result.after.pageCount != result.before.pageCount - 1 {
            problems.append("払いの途中で行き先を抜く: 並びが 1 枚減っていない（\(result.before.pageCount) → \(result.after.pageCount)）")
        }
        let up = try step("上へ（抜いた 3 枚目を飛ばして 4 枚目へ）", expected: upMoves) {
            app.swipeUp(velocity: .fast)
        }
        if up.after.visible != "4" {
            problems.append("上へ（抜いた 3 枚目を飛ばして 4 枚目へ）: 4 枚目のはずが \(up.after.visible)")
        }
        let down = try step("下へ（2 枚目へ）", expected: downMoves) {
            app.swipeDown(velocity: .fast)
        }
        if down.after.visible != "2" {
            problems.append("下へ（2 枚目へ）: 2 枚目のはずが \(down.after.visible)")
        }
        try finish("払いの途中で行き先を抜く")
    }

    /// 払っている途中に、今のページより前のページが並びから抜ける（並びの番号が 1 つずれる）: 行き先に 1 枚で止まり、onSettle は 1 回だけ
    ///
    /// ページを番号でなく値で持っているので、途中で番号がずれても、行き先を取り違えないことを見る（design.md「守ること」1）。
    func testRemovingPreviousPageInTheMiddleOfASwipe() throws {
        try launch(loadDelay: "0.4", extraArguments: [Self.changeButtonsArgument])

        try step("2 枚目へ", expected: upMoves) {
            app.swipeUp(velocity: .fast)
        }
        guard let result = try midSwipeStep("上へ払う途中で前（1 枚目）を抜く", arm: "removePrevious", gesture: {
            app.swipeUp(velocity: .fast)
        }) else {
            try finish("払いの途中で前を抜く")
            return
        }
        if result.after.current != "3" || result.after.visible != "3" {
            problems.append("払いの途中で前を抜く: 行き先の 3 枚目に止まっていない（\(result.after.summary)）")
        }
        if result.after.settleCount - result.before.settleCount != 1 {
            problems.append("払いの途中で前を抜く: onSettle が \(result.after.settleCount - result.before.settleCount) 回（1 回のはず）")
        }
        if result.after.pageCount != result.before.pageCount - 1 || result.after.visibleIndex != 1 {
            problems.append("払いの途中で前を抜く: 並びが 1 枚減り、3 枚目が 2 番目（位置 1）になるはずが \(result.after.summary)")
        }
        let down = try step("下へ（2 枚目へ）", expected: downMoves) {
            app.swipeDown(velocity: .fast)
        }
        if down.after.visible != "2" {
            problems.append("下へ（2 枚目へ）: 2 枚目のはずが \(down.after.visible)")
        }
        let atHead = try step("下へ（1 枚目は抜いたので、2 枚目が先頭。進まない）", expected: downMoves) {
            app.swipeDown(velocity: .fast)
        }
        if atHead.after.visible != "2" {
            problems.append("下へ（先頭の 2 枚目）: 2 枚目のままのはずが \(atHead.after.visible)")
        }
        try finish("払いの途中で前を抜く")
    }

    /// 払っている途中に読み足しが届く: 行き先に 1 枚で止まり、onSettle は 1 回だけ。届いた後は、前の末尾を越えて進める
    ///
    /// 読み足しを待つ秒数を 60 秒にして、4 枚目で始まる読み足しを待たせておき、仕掛け（「途中で読み足し」）で 4 → 5 枚目の払いの途中に届ける。
    func testLoadArrivingInTheMiddleOfASwipe() throws {
        try launch(loadDelay: "60", extraArguments: [Self.changeButtonsArgument])

        for count in 1 ... 3 {
            try step("4 枚目へ \(count) 回目", expected: upMoves) {
                app.swipeUp(velocity: .fast)
            }
        }
        let atFour = try read()
        guard atFour.visible == "4", atFour.isLoading, atFour.pageCount == 8 else {
            problems.append("4 枚目で読み足しを待っている状態になっていない（この試験の前提が崩れた）: \(atFour.summary)")
            try finish("払いの途中で読み足しが届く")
            return
        }
        guard let result = try midSwipeStep("4 枚目から上へ払う途中で読み足しを届ける", arm: "deliverLoad", gesture: {
            app.swipeUp(velocity: .fast)
        }) else {
            try finish("払いの途中で読み足しが届く")
            return
        }
        if result.after.current != "5" || result.after.visible != "5" {
            problems.append("払いの途中で読み足しが届く: 行き先の 5 枚目に止まっていない（\(result.after.summary)）")
        }
        if result.after.settleCount - result.before.settleCount != 1 {
            problems.append("払いの途中で読み足しが届く: onSettle が \(result.after.settleCount - result.before.settleCount) 回（1 回のはず）")
        }
        if result.after.pageCount != 16 || result.after.isLoading {
            problems.append("払いの途中で読み足しが届く: 並び 16 枚・読み込み中でない、のはずが \(result.after.summary)")
        }
        // 前の末尾（8 枚目）を越えて 9 枚目まで進める
        var last = result.after
        for count in 1 ... 4 {
            last = try step("届いた後に上へ \(count) 回目", expected: upMoves) {
                app.swipeUp(velocity: .fast)
            }.after
        }
        if last.visible != "9" {
            problems.append("届いた後に上へ 4 回: 9 枚目のはずが \(last.visible)")
        }
        try finish("払いの途中で読み足しが届く")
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

    // MARK: - 4.2 の場面（共通）

    /// 識別子でボタンを探し、在って押せることを確かめてから押す（無い・押せないなら問題に入れて false）
    /// - Parameters:
    ///   - key: 識別子の頭（SkyGazeSample.）を除いた名前
    ///   - name: 記録と失敗の文に出す名前
    /// - Returns: 押したら true
    private func tapButton(_ key: String, name: String) -> Bool {
        let button = app.buttons["\(Self.identifierPrefix)\(key)"]
        guard button.waitForExistence(timeout: 5) else {
            problems.append("\(name): ボタン \(key) が無い")
            return false
        }
        guard button.isEnabled else {
            problems.append("\(name): ボタン \(key) が押せない")
            return false
        }
        button.tap()
        return true
    }

    /// 読み込み中が下りるまで待ってから読む
    ///
    /// 見えているページが変わらない変更（やり直しの失敗・手前のページでのやり直しの成功）では判定（d）が出ないので、判定でなくこれで待つ。
    /// 下りた後、ページ送りが並びを当て終わるよう 1 秒待ってから読み直す。
    private func waitForLoadingToEnd(step name: String, timeout: TimeInterval = 10) throws -> Reading {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            let reading = try read()
            if !reading.isLoading {
                Thread.sleep(forTimeInterval: 1)
                return try read()
            }
            Thread.sleep(forTimeInterval: 0.2)
        }
        problems.append("\(name): \(Int(timeout)) 秒待っても読み込み中が下りない")
        return try read()
    }

    /// 止まっているときに、並びを変える試験用のボタン（次を抜く・前を抜く）を押し、今のページが変わらず並びが 1 枚減ったことを確かめる
    ///
    /// 見えているページは変わらないので判定は出ない。ページ送りが並びを当て終わるよう 1 秒待ってから読む。
    private func removeNeighborAndCheck(_ key: String, name: String) throws {
        let before = try read()
        guard tapButton(key, name: name) else { return }
        Thread.sleep(forTimeInterval: 1)
        let after = try read()
        stepLog.append("\(name): \(after.summary)")
        if after.pageCount != before.pageCount - 1 {
            problems.append("\(name): 並びが 1 枚減っていない（\(before.pageCount) → \(after.pageCount)）")
        }
        if after.current != before.current || after.visible != before.visible {
            problems.append("\(name): 今のページが変わった（\(before.summary) → \(after.summary)）")
        }
        if after.settleCount != before.settleCount {
            problems.append("\(name): onSettle が \(after.settleCount - before.settleCount) 回呼ばれた")
        }
        checkConsistency(name, before: before, after: after)
    }

    /// 払いの途中で並びを変える仕掛けを仕込み、払い、途中で当たったことを前提として確かめてから、払う前と後の読みを返す
    ///
    /// - 仕込んだら、計測の「仕込み」に出たことを確かめてから払う
    /// - 払った後は、判定が出て静まるまで待ち（何も動かなくても問題にしない版）、見失い・合わせ直しが数えられるよう 2 秒待って読み直す
    /// - 当てた回数（midSwipeFiredCount）が 1 以上増えたことを、試験の前提としてアサートする（途中で当たらなかった試験を通さないため。
    ///   2026-12-19 指揮の決定）。見本は動いている間にしか当てないので、増えていれば当てた時点は払いの途中
    /// - 合わせ直しの数は記録に残すだけ（問題にはしない。どの道で止まったかを読むため）
    /// - 動いた枚数・onSettle の数の期待は場面ごとに違う（並びの番号がずれる場面もある）ので、呼び手が確かめる。a と c・止まり損ね・見失いはここで見る
    /// - Parameters:
    ///   - name: 記録と失敗の文に出す名前
    ///   - key: 仕込む変更（見本の `SkyGazePagerSampleMidSwipeChange` の名前）
    ///   - gesture: 払う
    /// - Returns: 払う前と後の読み。仕込めなかったら nil
    private func midSwipeStep(_ name: String, arm key: String, gesture: () -> Void) throws -> (before: Reading, after: Reading)? {
        guard tapButton("arm.\(key)", name: "\(name) を仕込む") else { return nil }
        let armed = try hudText("armedMidSwipe")
        guard armed == key else {
            problems.append("\(name): 仕込みが \(armed)（\(key) のはず）")
            return nil
        }
        let before = try read()
        let firedBefore = try hudNumber("midSwipeFiredCount")
        let correctionsBefore = try hudNumber("quietCorrectionCount")
        gesture()
        _ = try waitForJudgementIfAny(after: before.judgeCount, timeout: 5)
        Thread.sleep(forTimeInterval: 2)
        let after = try read()
        let fired = try hudNumber("midSwipeFiredCount") - firedBefore
        let corrections = try hudNumber("quietCorrectionCount") - correctionsBefore
        try stepLog.append(
            "\(name): 途中で当てた +\(fired)（\(hudText("lastMidSwipeFired"))）・onSettle +\(after.settleCount - before.settleCount)"
                + "・合わせ直し +\(corrections)・仕込み \(hudText("armedMidSwipe"))・\(after.summary)"
        )
        // 前提: 払いの途中で並びを変えられた（0 のまま通らない）
        XCTAssertGreaterThanOrEqual(fired, 1, "\(name): 払いの途中で並びを変えられなかった（この試験の前提が崩れた。記録は添付「払いの記録」）")
        checkConsistency(name, before: before, after: after)
        return (before, after)
    }

    // MARK: - 起動と終わり

    /// 見本を起動し、最初の判定が出るまで待つ
    /// - Parameters:
    ///   - loadDelay: 読み足しを待つ秒数（起動の引数で渡す）
    ///   - extraArguments: 足す起動の引数（sky-gaze 4.2 の仕掛け。既定は無し＝4.1 と同じ起動）
    private func launch(loadDelay: String, extraArguments: [String] = []) throws {
        app = XCUIApplication()
        app.launchArguments = ["UI_TESTING", Self.previewArgument, Self.loadDelayArgument, loadDelay] + extraArguments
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

    /// 計測の写しから、文字の値を 1 つ読む（無ければ失敗。既存の読み（Reading）に入れない値を読むため。sky-gaze 4.2）
    private func hudText(_ key: String) throws -> String {
        try XCTUnwrap(hudValues()[key], "計測 \(key) が画面に無い")
    }

    /// 計測の写しから、数の値を 1 つ読む（数でなければ失敗。sky-gaze 4.2）
    private func hudNumber(_ key: String) throws -> Int {
        let raw = try hudText(key)
        return try XCTUnwrap(Int(raw), "計測 \(key) が数字でない: \(raw)")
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
