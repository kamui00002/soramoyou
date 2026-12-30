//
//  SkyAlbumFakesTests.swift ⭐️
//  SoramoyouTests
//
//  空写真の自動アルバムのテストの偽物と、表のテスト・陽性対照の土台のテスト（Kiro sky-photo-auto-album タスク 10.1）
//
//  - 表の道具（SkyRuleTable）は、見本の規則（絶対値）で確かめる。規則の本物はまだ無い（タスク 10.2 から）
//  - 偽物の記録は、同じ台本を本物の記録（一時フォルダの SQLite）にも流し、どちらも破れが空になることを見る。
//    本物の置き場は、確かめの後に外してからフォルダを消す（開いたまま消すと、SQLite が「開いたまま消された」と記録する）
//  - 偽物の写真ライブラリ・判定・端末の状態は、本物と並べて比べられない（本物は PhotoKit と OS を呼ぶ）ので、
//    口のコメントに書いた約束と照らして確かめる
//  - どの確かめにも「わざと壊した作りで赤になる」陽性対照を同じファイルに置く。名前に PositiveControl が付くテストが陽性対照。
//    陽性対照は、見つけた破れの一覧が壊した所の分とぴったり同じであることも見る。壊した作り（Flawed…）は、このファイルの中だけにある
//  - タスク14.1 で、偽物の記録の件数（15 節）と、commit の当てる前に呼ぶ処理（16 節）の確かめを足した
//  - タスク14.2 で、偽物の記録の置き場の有無（17 節・本物にも流す）と、許可を求めたときに呼ぶ処理（18 節）の確かめを足した
//  - タスク15.7 で、偽物の写真ライブラリの非表示の写真（20 節）の確かめを足した。アルバムに加えられることには陽性対照を置いていない
//    （本物の窓口の引き方〔非表示を含む条件〕に合わせた約束。PhotoKit が実際に加えるかは実機で流していない）
//

import Foundation
@testable import Soramoyou
import XCTest

final class SkyAlbumFakesTests: XCTestCase {
    // MARK: - 1. 表の流し方（SkyRuleTable.problems）

    /// 表を規則に流して破れを返す関数の形（本物は SkyRuleTable.problems）
    private typealias Runner = ([SkyRuleRow<Int, Int>], (Int) -> Int) -> [String]

    /// 見本の表（絶対値）
    private static let toyRows: [SkyRuleRow<Int, Int>] = [
        SkyRuleRow(label: "正の数", input: 3, expected: 3),
        SkyRuleRow(label: "0", input: 0, expected: 0),
        SkyRuleRow(label: "負の数", input: -2, expected: 2),
    ]

    /// 見本の規則（絶対値）
    private static let toyRule: (Int) -> Int = { abs($0) }

    /// 1 か所だけ壊した見本の規則（負の数をそのまま返す）
    private static let flawedToyRule: (Int) -> Int = { $0 }

    /// 正しい規則で破れが空・壊した行だけが出る・全部壊すと全部の行が表の順に出る
    private func runnerProblems(_ run: Runner) -> [String] {
        var problems: [String] = []
        if run(Self.toyRows, Self.toyRule) != [] {
            problems.append("正しい規則で破れが出る")
        }
        if run(Self.toyRows, Self.flawedToyRule) != ["負の数：期待と違う"] {
            problems.append("壊した行だけが出ない")
        }
        if run(Self.toyRows, { _ in 1 }) != ["正の数：期待と違う", "0：期待と違う", "負の数：期待と違う"] {
            problems.append("全部の行が表の順に出ない")
        }
        return problems
    }

    func testRunnerListsBrokenRowsInTableOrder() {
        XCTAssertEqual(runnerProblems { SkyRuleTable.problems($0, $1) }, [])
    }

    /// 陽性対照：破れを出さない流し方では赤になる
    func testRunnerPositiveControlAlwaysEmptyFails() {
        SkyRuleTable.assertFlawCaught(
            runnerProblems { _, _ in [] },
            expected: ["壊した行だけが出ない", "全部の行が表の順に出ない"],
            "破れを出さない流し方では確かめが失敗するはず"
        )
    }

    /// 陽性対照：破れを表と逆の順に出す流し方では赤になる
    func testRunnerPositiveControlReversedOrderFails() {
        SkyRuleTable.assertFlawCaught(
            runnerProblems { Array(SkyRuleTable.problems($0, $1).reversed()) },
            expected: ["全部の行が表の順に出ない"],
            "破れを逆の順に出す流し方では確かめが失敗するはず"
        )
    }

    // MARK: - 2. 本物の確かめの破れ（SkyRuleTable.holdProblems）

    /// 行の名前と破れから、本物の確かめの破れを作る関数の形
    private typealias HoldCheck = (_ labels: [String], _ problems: [String]) -> [String]

    /// 空の表と名前の重なりを破れにし、行の破れはそのまま返し、守れた表では空
    private func holdCheckProblems(_ hold: HoldCheck) -> [String] {
        var problems: [String] = []
        if hold([], []) != ["表が空"] {
            problems.append("空の表を破れにしない")
        }
        if hold(["a", "a"], []) != ["表の行の名前が重なる"] {
            problems.append("名前の重なりを破れにしない")
        }
        if hold(["a", "b"], ["b：期待と違う"]) != ["b：期待と違う"] {
            problems.append("行の破れをそのまま返さない")
        }
        if hold(["a", "b"], []) != [] {
            problems.append("守れた表で破れが出る")
        }
        return problems
    }

    func testHoldProblemsRejectEmptyAndDuplicatedTables() {
        XCTAssertEqual(holdCheckProblems { SkyRuleTable.holdProblems(labels: $0, problems: $1) }, [])
    }

    /// 陽性対照：空の表を見ない作りでは赤になる
    func testHoldProblemsPositiveControlIgnoresEmptyTableFails() {
        SkyRuleTable.assertFlawCaught(
            holdCheckProblems { labels, problems in
                (Set(labels).count != labels.count ? ["表の行の名前が重なる"] : []) + problems
            },
            expected: ["空の表を破れにしない"],
            "空の表を見ない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：名前の重なりを見ない作りでは赤になる
    func testHoldProblemsPositiveControlIgnoresDuplicatesFails() {
        SkyRuleTable.assertFlawCaught(
            holdCheckProblems { labels, problems in
                (labels.isEmpty ? ["表が空"] : []) + problems
            },
            expected: ["名前の重なりを破れにしない"],
            "名前の重なりを見ない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：assertHolds は空の表を赤にする（assertHolds が破れの作り方を通していることの確かめ）
    func testAssertHoldsPositiveControlEmptyTableFails() {
        XCTExpectFailure("空の表では本物の確かめが失敗するはず") {
            SkyRuleTable.assertHolds([SkyRuleRow<Int, Int>](), Self.toyRule)
        }
    }

    // MARK: - 3. 陽性対照の前提の破れ（SkyRuleTable.flawProblems）

    /// 見つけた破れと期待の破れから、陽性対照の前提の破れを作る関数の形
    private typealias FlawCheck = (_ problems: [String], _ expected: [String]) -> [String]

    /// 空の期待・足りない破れ・順の違いを破れにし、ぴったり同じなら空
    private func flawCheckProblems(_ check: FlawCheck) -> [String] {
        var problems: [String] = []
        if check([], []) != ["期待の破れが空（陽性対照にならない）"] {
            problems.append("空の期待を破れにしない")
        }
        if check(["a"], ["a"]) != [] {
            problems.append("ぴったり同じで破れが出る")
        }
        if check(["a"], ["a", "b"]) != ["破れが壊した所の分と違う"] {
            problems.append("足りない破れを破れにしない")
        }
        if check(["b", "a"], ["a", "b"]) != ["破れが壊した所の分と違う"] {
            problems.append("順の違いを破れにしない")
        }
        return problems
    }

    func testFlawProblemsRequireExactExpectedList() {
        XCTAssertEqual(flawCheckProblems { SkyRuleTable.flawProblems(problems: $0, expected: $1) }, [])
    }

    /// 陽性対照：空の期待を見ない作りでは赤になる
    func testFlawProblemsPositiveControlIgnoresEmptyExpectedFails() {
        SkyRuleTable.assertFlawCaught(
            flawCheckProblems { problems, expected in
                problems == expected ? [] : ["破れが壊した所の分と違う"]
            },
            expected: ["空の期待を破れにしない"],
            "空の期待を見ない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：順を見ずに比べる作りでは赤になる
    func testFlawProblemsPositiveControlIgnoresOrderFails() {
        SkyRuleTable.assertFlawCaught(
            flawCheckProblems { problems, expected in
                (expected.isEmpty ? ["期待の破れが空（陽性対照にならない）"] : [])
                    + (Set(problems) == Set(expected) ? [] : ["破れが壊した所の分と違う"])
            },
            expected: ["順の違いを破れにしない"],
            "順を見ずに比べる作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：assertFlawCaught は空の期待を赤にする（assertFlawCaught が前提の破れを通していることの確かめ）
    func testAssertFlawCaughtPositiveControlEmptyExpectedFails() {
        XCTExpectFailure("空の期待では陽性対照の確かめが失敗するはず") {
            SkyRuleTable.assertFlawCaught(["x"], expected: [], "破れのある一覧では本物の確かめが失敗するはず")
        }
    }

    // MARK: - 4. 規則のテストの形（タスク 10.2 からはこの形で書く）

    /// 本物の確かめの形：表を規則に流し、表が空でなく、どの行も期待どおり
    func testTableShapeHoldsForRule() {
        SkyRuleTable.assertHolds(Self.toyRows, Self.toyRule)
    }

    /// 陽性対照の形：規則を 1 か所だけ壊した関数を同じ表に流し、破れが壊した行の分だけになる
    func testTableShapePositiveControlFlawedRuleFails() {
        SkyRuleTable.assertFlawCaught(
            SkyRuleTable.problems(Self.toyRows, Self.flawedToyRule),
            expected: ["負の数：期待と違う"],
            "負の数をそのまま返す規則では確かめが失敗するはず"
        )
    }

    // MARK: - 5. 偽物の記録の決め事（本物と同じ台本）

    private static let r1 = SkyFixture.record(
        1, SkyFixture.judged(.sky, highConfidence: true),
        membership: .added(automatically: false), reviewChoice: .adopted, updatedAt: SkyFixture.date(10)
    )
    private static let r3Earlier = SkyFixture.record(3, SkyFixture.judged(.hold), updatedAt: SkyFixture.date(20))
    private static let r3Later = SkyFixture.record(
        3, .pending(.iCloudOnly),
        membership: .excluded, reviewChoice: .dropped, needsRejudge: true, updatedAt: SkyFixture.date(30)
    )
    private static let r2 = SkyFixture.record(
        2, SkyFixture.judged(.nonSky, version: SkyFixture.olderVersion),
        membership: .added(automatically: true), updatedAt: SkyFixture.date(40)
    )
    private static let r1Changed = SkyFixture.record(1, SkyFixture.judged(.hold), updatedAt: SkyFixture.date(50))
    private static let r4 = SkyFixture.record(4, .pending(.interrupted), updatedAt: SkyFixture.date(60))
    private static let state1 = SkyAlbumStoreState(
        settings: SkyAlbumSettings(isEnabled: true, isAutoAddEnabled: true),
        albumID: SkyFixture.album(1),
        changeToken: SkyChangeToken(archived: Data("t1".utf8)),
        pendingSelfWrites: [
            SkySelfWriteWindow(
                before: SkyChangeToken(archived: Data("t1".utf8)),
                after: SkyChangeToken(archived: Data("t2".utf8)),
                ids: [SkyFixture.photo(1)]
            ),
        ],
        initialScanCompleted: true
    )

    /// 同じ台本を流し、本物の記録の決め事と違う所を集める（空なら同じ）
    ///
    /// 重なった書き換えは後ろのもの・識別子の順・取り除く写真は書き換えより優先・状態を渡さなければ変えない・
    /// 識別子の絞り込み・消去で記録と状態が空に戻る・消した後も書ける
    private func recordScriptProblems(_ store: any SkyAlbumRecordStoring) async -> [String] {
        let p1 = SkyFixture.photo(1)
        let p2 = SkyFixture.photo(2)
        let p3 = SkyFixture.photo(3)
        let p9 = SkyFixture.photo(9)
        var problems: [String] = []
        do {
            if try await store.loadState() != .initial {
                problems.append("はじめの状態が既定でない")
            }
            let initialRecords = try await store.records(.all)
            if !initialRecords.isEmpty {
                problems.append("はじめの記録が空でない")
            }

            try await store.commit(SkyRecordBatch(upserts: [Self.r3Earlier, Self.r1, Self.r3Later], state: Self.state1))
            let written = try await store.records(.all)
            if Set(written.map(\.id)) != [p1, p3] {
                problems.append("書いた記録がそろわない")
            } else if written.map(\.id) != [p1, p3] {
                problems.append("識別子の順に並ばない")
            }
            if written.first(where: { $0.id == p3 }) != Self.r3Later {
                problems.append("重なった書き換えで後ろのものが残らない")
            }
            if written.first(where: { $0.id == p1 }) != Self.r1 {
                problems.append("書いた記録の中身が変わる")
            }
            if try await store.loadState() != Self.state1 {
                problems.append("渡した状態が書けない")
            }

            try await store.commit(SkyRecordBatch(upserts: [Self.r2, Self.r1Changed], removals: [p1, p9]))
            let afterRemoval = try await store.records(.all)
            if afterRemoval.contains(where: { $0.id == p1 }) {
                problems.append("取り除く写真が書き換えに負ける")
            }
            if afterRemoval.first(where: { $0.id == p2 }) != Self.r2 {
                problems.append("取り除きと一緒の書き換えが書けない")
            }
            if try await store.loadState() != Self.state1 {
                problems.append("状態を渡さない commit で状態が変わる")
            }

            if try await store.records(.ids([p2, p9])) != [Self.r2] {
                problems.append("識別子の絞り込みが違う")
            }

            try await store.eraseAll()
            let erased = try await store.records(.all)
            if !erased.isEmpty {
                problems.append("消した後に記録が残る")
            }
            if try await store.loadState() != .initial {
                problems.append("消した後に状態が残る")
            }

            try await store.commit(SkyRecordBatch(upserts: [Self.r4]))
            if try await store.records(.all) != [Self.r4] {
                problems.append("消した後に書けない")
            }
        } catch {
            problems.append("途中で失敗した：\(error)")
        }
        return problems
    }

    func testRecordScriptHoldsOnFakeStore() async {
        let problems = await recordScriptProblems(FakeSkyRecordStore())
        XCTAssertEqual(problems, [])
    }

    /// 本物の記録にも同じ台本を流す（偽物の決め事が本物と同じことの突き合わせ）
    func testRecordScriptHoldsOnRealStore() async {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SkyAlbumFakesTests-\(UUID().uuidString)", isDirectory: true)
        let store = CoreDataSkyAlbumRecordStore(directory: directory)
        let problems = await recordScriptProblems(store)
        // 置き場を外してからフォルダを消す（開いたまま消すと、SQLite が「開いたまま消された」と記録する）
        await store.close()
        try? FileManager.default.removeItem(at: directory)
        XCTAssertEqual(problems, [])
    }

    /// 陽性対照：重なった書き換えで前のものを残す作りでは赤になる
    func testRecordScriptPositiveControlEarlierUpsertWinsFails() async {
        let problems = await recordScriptProblems(FlawedRecordStore(.earlierUpsertWins))
        SkyRuleTable.assertFlawCaught(
            problems, expected: ["重なった書き換えで後ろのものが残らない"], "前の書き換えを残す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：書き換えを取り除きより優先する作りでは赤になる
    func testRecordScriptPositiveControlUpsertBeatsRemovalFails() async {
        let problems = await recordScriptProblems(FlawedRecordStore(.upsertBeatsRemoval))
        SkyRuleTable.assertFlawCaught(
            problems, expected: ["取り除く写真が書き換えに負ける"], "書き換えを優先する作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：状態を渡さない commit で状態を既定に戻す作りでは赤になる
    func testRecordScriptPositiveControlNilStateResetsFails() async {
        let problems = await recordScriptProblems(FlawedRecordStore(.nilStateResets))
        SkyRuleTable.assertFlawCaught(
            problems, expected: ["状態を渡さない commit で状態が変わる"], "状態を既定に戻す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：識別子の順に並べない作りでは赤になる
    func testRecordScriptPositiveControlUnsortedFails() async {
        let problems = await recordScriptProblems(FlawedRecordStore(.unsortedRecords))
        SkyRuleTable.assertFlawCaught(
            problems, expected: ["識別子の順に並ばない"], "逆の順に並べる作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：消去で状態を残す作りでは赤になる
    func testRecordScriptPositiveControlEraseKeepsStateFails() async {
        let problems = await recordScriptProblems(FlawedRecordStore(.eraseKeepsState))
        SkyRuleTable.assertFlawCaught(
            problems, expected: ["消した後に状態が残る"], "消去で状態を残す作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 6. 偽物の記録の失敗（全部か無しか）

    /// commit に決めたエラーを投げさせ、何も反映されないこと（記録・状態・反映した中身）を見る
    private func commitFailureProblems(_ store: any SkyAlbumRecordStoring, base: FakeSkyRecordStore) async -> [String] {
        var problems: [String] = []
        base.errors.commit = .storageFull
        do {
            try await store.commit(SkyRecordBatch(upserts: [Self.r1], state: Self.state1))
            problems.append("決めたエラーで commit が投げない")
        } catch let error as SkyAlbumError {
            if error != .storageFull {
                problems.append("決めたエラーと違うエラーを投げる")
            }
        } catch {
            problems.append("本機能のエラーでないものを投げる")
        }
        base.errors.commit = nil
        do {
            let records = try await store.records(.all)
            if !records.isEmpty {
                problems.append("投げた commit の記録が残る")
            }
            if try await store.loadState() != .initial {
                problems.append("投げた commit の状態が残る")
            }
        } catch {
            problems.append("途中で失敗した：\(error)")
        }
        if base.commitAttempts != 1 {
            problems.append("投げた commit を回数に数えない")
        }
        if !base.commits.isEmpty {
            problems.append("投げた commit を反映した中身に数える")
        }
        return problems
    }

    func testFakeStoreCommitFailureAppliesNothing() async {
        let base = FakeSkyRecordStore()
        let problems = await commitFailureProblems(base, base: base)
        XCTAssertEqual(problems, [])
    }

    /// 陽性対照：当ててから投げる作りでは赤になる
    func testFakeStoreCommitFailurePositiveControlAppliesBeforeThrowingFails() async {
        let flawed = FlawedRecordStore(.appliesBeforeThrowing)
        let problems = await commitFailureProblems(flawed, base: flawed.base)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: ["投げた commit の記録が残る", "投げた commit の状態が残る", "投げた commit を反映した中身に数える"],
            "当ててから投げる作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 7. 偽物の写真ライブラリ：許可が足りないとき

    /// 偽物の写真ライブラリの作り方（本物の偽物か、1 か所だけ壊したものか）
    private typealias MakeLibrary = (FakeSkyLibrary) -> LibraryUnderTest

    private static let realLibrary: MakeLibrary = { base in
        LibraryUnderTest(ports: base, installHook: { base.setImageFetchHook($0) })
    }

    private static func flawedLibrary(_ flaw: FlawedLibrary.Flaw) -> MakeLibrary {
        { base in
            let flawed = FlawedLibrary(flaw: flaw, base: base)
            return LibraryUnderTest(ports: flawed, installHook: { flawed.installHook($0) })
        }
    }

    /// 見本のスキャンの範囲（偽物は範囲で絞らない）
    private static let scope = SkyScanScope(
        includesLivePhotos: true, excludesScreenshots: true, createdOnOrAfter: nil, maximumCount: nil,
        includesHiddenPhotos: false, includesComputerSyncedPhotos: false, includesNonRepresentativeBurstPhotos: false
    )

    /// 渡した処理が、決めたエラーを投げるか
    private static func throwsError(_ expected: SkyAlbumError, _ body: () async throws -> Void) async -> Bool {
        do {
            try await body()
            return false
        } catch let error as SkyAlbumError {
            return error == expected
        } catch {
            return false
        }
    }

    /// 全写真でないとき、どの口も許可の状態つきで止め（空の値・nil に直さない）、何も変えない
    private func permissionProblems(_ make: MakeLibrary) async -> [String] {
        let p1 = SkyFixture.photo(1)
        let p2 = SkyFixture.photo(2)
        let base = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 3))
        let album = base.makeAlbum(titled: "見本", members: [p1])
        let ports = make(base).ports
        base.authorization = .limited
        let refused = SkyAlbumError.permissionInsufficient(.limited)
        var problems: [String] = []

        if await !Self.throwsError(refused, { _ = try await ports.scanTargets(scope: Self.scope) }) {
            problems.append("スキャンの対象が止まらない")
        }
        if await !Self.throwsError(refused, { _ = try await ports.existingIDs(among: [p1, p2]) }) {
            problems.append("今もある写真が止まらない")
        }
        let image = await ports.classificationImage(for: p1, longSide: 768, acceptsDegraded: true)
        if SkyImageOutcomeShape(image) != .failed(refused) {
            problems.append("判定用の画像が許可の状態つきの失敗にならない")
        }
        if await ports.thumbnail(for: p1, pixelSize: CGSize(width: 10, height: 10)) != nil {
            problems.append("縮小画像が出る")
        }
        if await !Self.throwsError(refused, { _ = try await ports.currentToken() }) {
            problems.append("印が止まらない")
        }
        if await !Self.throwsError(refused, { _ = try await ports.album(id: album) }) {
            problems.append("アルバムが止まらない")
        }
        if await !Self.throwsError(refused, { _ = try await ports.albums(titled: "見本") }) {
            problems.append("名前で探すのが止まらない")
        }
        if await !Self.throwsError(refused, { _ = try await ports.createAlbum(titled: "新しい") }) {
            problems.append("作るのが止まらない")
        }
        if await !Self.throwsError(refused, { _ = try await ports.add([p2], to: album) }) {
            problems.append("加えるが止まらない")
        }
        if await !Self.throwsError(refused, { _ = try await ports.remove([p1], from: album) }) {
            problems.append("外すが止まらない")
        }
        if base.members(of: album) != [p1] {
            problems.append("止めた書き込みで中身が変わる")
        }
        if base.members(of: SkyFixture.album(2)) != nil {
            problems.append("止めた作成でアルバムが増える")
        }
        base.authorization = .denied
        if await !Self.throwsError(.permissionInsufficient(.denied), { _ = try await ports.scanTargets(scope: Self.scope) }) {
            problems.append("許可の状態がそのまま付かない")
        }
        return problems
    }

    func testFakeLibraryRefusesWithoutFullAccess() async {
        let problems = await permissionProblems(Self.realLibrary)
        XCTAssertEqual(problems, [])
    }

    /// 陽性対照：許可のエラーを空の集合・nil に直す作りでは赤になる
    func testFakeLibraryPermissionPositiveControlSoftensFails() async {
        let problems = await permissionProblems(Self.flawedLibrary(.softensPermission))
        SkyRuleTable.assertFlawCaught(
            problems, expected: ["今もある写真が止まらない", "アルバムが止まらない"], "許可のエラーを空に直す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：許可が足りなくても加える作りでは赤になる
    func testFakeLibraryPermissionPositiveControlWritesWithoutPermissionFails() async {
        let problems = await permissionProblems(Self.flawedLibrary(.writesWithoutPermission))
        SkyRuleTable.assertFlawCaught(
            problems, expected: ["加えるが止まらない", "止めた書き込みで中身が変わる"], "許可が足りなくても加える作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 8. 偽物の写真ライブラリ：加える・外す

    /// 加えるのは全部か無しか・書くものが無ければ書かない・外すとき無い写真はもう外れている・エラーの種類と順
    private func writeProblems(_ make: MakeLibrary) async -> [String] {
        let p1 = SkyFixture.photo(1)
        let p2 = SkyFixture.photo(2)
        let p3 = SkyFixture.photo(3)
        let p4 = SkyFixture.photo(4)
        let p9 = SkyFixture.photo(9)
        let base = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 4))
        let ports = make(base).ports
        var problems: [String] = []
        do {
            let album = try await ports.createAlbum(titled: "見本")
            if base.members(of: album) != [] {
                problems.append("作ったアルバムが空でない")
            }

            let added = try await ports.add([p1, p2], to: album)
            if base.members(of: album) != [p1, p2] {
                problems.append("加えた写真が入らない")
            }
            if added.before == added.after {
                problems.append("書いた前後で印が進まない")
            }
            if added.ids != [p1, p2] {
                problems.append("窓の写真が頼んだ写真でない")
            }

            if await !Self.throwsError(.addFailed(.other), { _ = try await ports.add([p3, p9], to: album) }) {
                problems.append("無い写真を含む加えるが addFailed(other) にならない")
            }
            if base.members(of: album)?.contains(p3) != false {
                problems.append("一部だけ加わる")
            }

            let tokenBeforeEmpty = base.token
            let empty = try await ports.add([], to: album)
            if empty.before != empty.after || base.token != tokenBeforeEmpty {
                problems.append("空の加えるで印が進む")
            }

            do {
                _ = try await ports.remove([p2, p9], from: album)
            } catch {
                problems.append("無い写真を含む外すが失敗する")
            }
            if base.members(of: album)?.contains(p2) != false {
                problems.append("ある写真が外れない")
            }

            do {
                let nothing = try await ports.remove([p9], from: album)
                if nothing.before != nothing.after {
                    problems.append("書くものが無い外すで印が進む")
                }
            } catch {
                problems.append("書くものが無い外すが失敗する")
            }

            if await !Self.throwsError(.albumMissing, { _ = try await ports.add([p3], to: SkyFixture.album(99)) }) {
                problems.append("無いアルバムが albumMissing にならない")
            }

            base.failures.add = .notEnoughSpace
            if await !Self.throwsError(.addFailed(.notEnoughSpace), { _ = try await ports.add([p4], to: album) }) {
                problems.append("PhotoKit のエラーの種類が付かない")
            }
            base.failures.add = nil

            base.failures.historyUnavailable = true
            if await !Self.throwsError(.historyUnavailable, { _ = try await ports.add([p4], to: album) }) {
                problems.append("印を読めないときに historyUnavailable にならない")
            }
            base.failures.historyUnavailable = false
            if base.members(of: album)?.contains(p4) != false {
                problems.append("失敗した加えるで中身が変わる")
            }
        } catch {
            problems.append("途中で失敗した：\(error)")
        }
        return problems
    }

    func testFakeLibraryWritesFollowContract() async {
        let problems = await writeProblems(Self.realLibrary)
        XCTAssertEqual(problems, [])
    }

    /// 陽性対照：無い写真を含むとき、ある写真だけ加える作りでは赤になる
    func testFakeLibraryWritePositiveControlPartialAddFails() async {
        let problems = await writeProblems(Self.flawedLibrary(.partialAdd))
        SkyRuleTable.assertFlawCaught(problems, expected: ["一部だけ加わる"], "一部だけ加える作りでは確かめが失敗するはず")
    }

    /// 陽性対照：空の加えるでも書く作りでは赤になる
    func testFakeLibraryWritePositiveControlWritesOnEmptyAddFails() async {
        let problems = await writeProblems(Self.flawedLibrary(.writesOnEmptyAdd))
        SkyRuleTable.assertFlawCaught(problems, expected: ["空の加えるで印が進む"], "空の加えるでも書く作りでは確かめが失敗するはず")
    }

    /// 陽性対照：無い写真を含む外すを失敗にする作りでは赤になる
    func testFakeLibraryWritePositiveControlRefusesMissingRemovalFails() async {
        let problems = await writeProblems(Self.flawedLibrary(.refusesMissingRemoval))
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: ["無い写真を含む外すが失敗する", "ある写真が外れない", "書くものが無い外すが失敗する"],
            "無い写真を含む外すを失敗にする作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 9. 偽物の写真ライブラリ：消えた写真がどの口からも同じに見える

    /// 写真を消すと、今もある写真・アルバムの中身・スキャンの対象・画像・印のどれにも同じに表れる
    private func deletionProblems(_ make: MakeLibrary) async -> [String] {
        let p1 = SkyFixture.photo(1)
        let p2 = SkyFixture.photo(2)
        let p3 = SkyFixture.photo(3)
        let base = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 3))
        let album = base.makeAlbum(titled: "見本", members: [p1, p2])
        let ports = make(base).ports
        var problems: [String] = []
        do {
            if try await ports.album(id: album)?.memberIDs != [p1, p2] {
                problems.append("はじめのアルバムが違う")
            }
            let tokenBefore = try await ports.currentToken()
            base.deletePhotos([p2])
            if try await ports.existingIDs(among: [p1, p2, p3]) != [p1, p3] {
                problems.append("消した写真が今もある写真に残る")
            }
            if try await ports.album(id: album)?.memberIDs != [p1] {
                problems.append("消した写真がアルバムに残る")
            }
            if try await ports.scanTargets(scope: Self.scope) != [p1, p3] {
                problems.append("消した写真がスキャンの対象に残る")
            }
            let image = await ports.classificationImage(for: p2, longSide: 768, acceptsDegraded: true)
            if SkyImageOutcomeShape(image) != .failed(.loadFailed(.other)) {
                problems.append("消した写真の画像が取り出せる")
            }
            if try await ports.currentToken() == tokenBefore {
                problems.append("消しても印が進まない")
            }
        } catch {
            problems.append("途中で失敗した：\(error)")
        }
        return problems
    }

    func testFakeLibraryDeletionShowsThroughEveryPort() async {
        let problems = await deletionProblems(Self.realLibrary)
        XCTAssertEqual(problems, [])
    }

    /// 陽性対照：作ったときの並びで「今もある」を答える作りでは赤になる
    func testFakeLibraryDeletionPositiveControlStaleExistingFails() async {
        let problems = await deletionProblems(Self.flawedLibrary(.staleExistingIDs))
        SkyRuleTable.assertFlawCaught(
            problems, expected: ["消した写真が今もある写真に残る"], "古い並びで答える作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：最初に読んだアルバムの中身を返す作りでは赤になる
    func testFakeLibraryDeletionPositiveControlStaleAlbumFails() async {
        let problems = await deletionProblems(Self.flawedLibrary(.staleAlbum))
        SkyRuleTable.assertFlawCaught(
            problems, expected: ["消した写真がアルバムに残る"], "古いアルバムを返す作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 10. 偽物の写真ライブラリ：判定用の画像と縮小画像

    /// 写真ごとの画像の決め方のとおりに返し、同じ写真には同じ画像、別の写真には別の画像を返す
    private func imageProblems(_ make: MakeLibrary) async -> [String] {
        let p1 = SkyFixture.photo(1)
        let p2 = SkyFixture.photo(2)
        let p3 = SkyFixture.photo(3)
        let p4 = SkyFixture.photo(4)
        let base = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 4))
        base.setImageOutcome(.image(isDegraded: true), for: p2)
        base.setImageOutcome(.inCloudOnly, for: p3)
        base.setImageOutcome(.failed(.loadFailed(.operationInterrupted)), for: p4)
        let ports = make(base).ports
        var problems: [String] = []

        let first = await SkyImageOutcomeShape(ports.classificationImage(for: p1, longSide: 768, acceptsDegraded: true))
        let again = await SkyImageOutcomeShape(ports.classificationImage(for: p1, longSide: 768, acceptsDegraded: true))
        let degraded = await SkyImageOutcomeShape(ports.classificationImage(for: p2, longSide: 768, acceptsDegraded: true))
        let refused = await SkyImageOutcomeShape(ports.classificationImage(for: p2, longSide: 768, acceptsDegraded: false))
        let cloud = await SkyImageOutcomeShape(ports.classificationImage(for: p3, longSide: 768, acceptsDegraded: true))
        let failed = await SkyImageOutcomeShape(ports.classificationImage(for: p4, longSide: 768, acceptsDegraded: true))

        guard case let .image(firstImage, _, firstDegraded) = first else {
            return ["縮小版でない写真が画像にならない"]
        }
        if firstDegraded {
            problems.append("縮小版でない写真が画像にならない")
        }
        if again != first {
            problems.append("同じ写真で画像が変わる")
        }
        if case let .image(degradedImage, _, isDegraded) = degraded {
            if !isDegraded {
                problems.append("縮小版しか無い写真が縮小版の画像にならない")
            }
            if degradedImage == firstImage {
                problems.append("写真ごとに画像が違わない")
            }
        } else {
            problems.append("縮小版しか無い写真が縮小版の画像にならない")
        }
        if refused != .inCloudOnly {
            problems.append("縮小版を許さないのに縮小版が出る")
        }
        if cloud != .inCloudOnly {
            problems.append("iCloud にしか無い写真が inCloudOnly にならない")
        }
        if failed != .failed(.loadFailed(.operationInterrupted)) {
            problems.append("取り出せない写真が決めた失敗にならない")
        }
        if await ports.thumbnail(for: p1, pixelSize: CGSize(width: 10, height: 10)) == nil {
            problems.append("縮小画像が出ない")
        }
        return problems
    }

    func testFakeLibraryImagesFollowOutcomes() async {
        let problems = await imageProblems(Self.realLibrary)
        XCTAssertEqual(problems, [])
    }

    /// 陽性対照：縮小版を許さなくても縮小版を返す作りでは赤になる
    func testFakeLibraryImagePositiveControlServesDegradedWhenRefusedFails() async {
        let problems = await imageProblems(Self.flawedLibrary(.servesDegradedWhenRefused))
        SkyRuleTable.assertFlawCaught(
            problems, expected: ["縮小版を許さないのに縮小版が出る"], "縮小版を許さなくても返す作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 11. 偽物の写真ライブラリ：取り出しの前の処理

    /// 取り出しの前の処理が、1 から数えた何枚目かと写真を受け取り、そこで下げた許可がその 1 枚から効く
    private func hookProblems(_ make: MakeLibrary) async -> [String] {
        let photos = SkyFixture.photos(1 ... 3)
        let base = FakeSkyLibrary(photos: photos)
        let target = make(base)
        let seen = LockedList<String>()
        target.installHook { photo, number in
            seen.append("\(photo.rawValue):\(number)")
            if number == 2 {
                base.authorization = .denied
            }
        }
        var outcomes: [SkyImageOutcomeShape] = []
        for photo in photos {
            let outcome = await target.ports.classificationImage(for: photo, longSide: 768, acceptsDegraded: true)
            outcomes.append(SkyImageOutcomeShape(outcome))
        }
        var problems: [String] = []
        if let firstOutcome = outcomes.first, case .image = firstOutcome {} else {
            problems.append("1 枚目が画像にならない")
        }
        let denied = SkyImageOutcomeShape.failed(.permissionInsufficient(.denied))
        if Array(outcomes.dropFirst()) != [denied, denied] {
            problems.append("下げた許可がその 1 枚から効かない")
        }
        if seen.values != ["p01:1", "p02:2", "p03:3"] {
            problems.append("何枚目かが 1 から順に届かない")
        }
        return problems
    }

    func testFakeLibraryHookRunsBeforeEachFetch() async {
        let problems = await hookProblems(Self.realLibrary)
        XCTAssertEqual(problems, [])
    }

    /// 陽性対照：取り出した後で処理を呼ぶ作りでは赤になる
    func testFakeLibraryHookPositiveControlAfterFetchFails() async {
        let problems = await hookProblems(Self.flawedLibrary(.hookAfterFetch))
        SkyRuleTable.assertFlawCaught(
            problems, expected: ["下げた許可がその 1 枚から効かない"], "取り出した後で呼ぶ作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 12. 偽物の判定

    /// 判定の作り方（ライブラリ・写真ごとの結果・決めていない写真の結果から作る）
    private typealias MakeClassifier = (FakeSkyLibrary, [SkyPhotoID: SkyClassification], SkyClassification?) -> any SkyPhotoClassifying

    private static let realClassifier: MakeClassifier = { library, results, fallback in
        let classifier = FakeSkyClassifier(library: library)
        for (photo, result) in results {
            classifier.setResult(result, for: photo)
        }
        classifier.fallback = fallback
        return classifier
    }

    /// 画像から写真を引き当てて結果を返し（呼ばれた順に頼らない）、決めていない写真と、ライブラリの画像でないものを止める
    private func classifierProblems(_ make: MakeClassifier) async -> [String] {
        let p1 = SkyFixture.photo(1)
        let p2 = SkyFixture.photo(2)
        let p3 = SkyFixture.photo(3)
        let library = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 3))
        let sky = SkyClassification(verdict: .sky, isHighConfidence: true)
        let hold = SkyClassification(verdict: .hold, isHighConfidence: false)
        let nonSky = SkyClassification(verdict: .nonSky, isHighConfidence: false)
        var images: [SkyPhotoID: SkyClassificationImage] = [:]
        for photo in [p1, p2, p3] {
            if case let .image(image) = await library.classificationImage(for: photo, longSide: 768, acceptsDegraded: true) {
                images[photo] = image
            }
        }
        guard let image1 = images[p1], let image2 = images[p2], let image3 = images[p3] else {
            return ["見本の画像が取り出せない"]
        }
        var problems: [String] = []

        // 写真 2 → 写真 1 の順で呼ぶ（結果を決めた順と逆）
        let scripted = make(library, [p1: sky, p2: hold], nil)
        let second = try? await scripted.classify(image2)
        let first = try? await scripted.classify(image1)
        if second != hold || first != sky {
            problems.append("画像で写真を引き当てない")
        }
        do {
            _ = try await scripted.classify(image3)
            problems.append("決めていない写真で投げない")
        } catch {
            if (error as? FakeSkyClassifier.Failure) != .unscripted {
                problems.append("決めていない写真で unscripted を投げない")
            }
        }
        do {
            _ = try await scripted.classify(SkyClassificationImage(cgImage: SkyTestImages.makeCGImage(), orientation: .up, isDegraded: false))
            problems.append("ライブラリの画像でないものを受け付ける")
        } catch {
            if (error as? FakeSkyClassifier.Failure) != .foreignImage {
                problems.append("ライブラリの画像でないもので foreignImage を投げない")
            }
        }

        let withFallback = make(library, [p1: sky], nonSky)
        let fallbackResult = try? await withFallback.classify(image3)
        if fallbackResult != nonSky {
            problems.append("決めていない写真に fallback を返さない")
        }
        return problems
    }

    func testFakeClassifierMatchesImagesToPhotos() async {
        let problems = await classifierProblems(Self.realClassifier)
        XCTAssertEqual(problems, [])
    }

    /// 陽性対照：呼ばれた順に結果を返す作り（写真の識別子の順に決めた結果を並べて返す）では赤になる
    func testFakeClassifierPositiveControlAnswersInCallOrderFails() async {
        let problems = await classifierProblems { library, results, fallback in
            FlawedClassifier(base: Self.realClassifier(library, results, fallback), results: results)
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: ["画像で写真を引き当てない", "決めていない写真に fallback を返さない"],
            "呼ばれた順に答える作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 13. 偽物の端末の状態：知らせの届き方

    /// 流れを読み、count 件そろうか、安全網の 1 秒で打ち切るまで集める（流れは読む Task だけが持つ）
    private static func startReading(
        _ stream: AsyncStream<SkyDeviceConditionEvent>,
        count: Int
    ) -> Task<[SkyDeviceConditionEvent], Never> {
        let reader = Task {
            var received: [SkyDeviceConditionEvent] = []
            for await event in stream {
                received.append(event)
                if received.count == count {
                    break
                }
            }
            return received
        }
        Task {
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            reader.cancel()
        }
        return reader
    }

    /// 条件がそろうまで待つ（安全網の 1 秒で諦める）
    private static func waitUntil(_ condition: () -> Bool) async -> Bool {
        for _ in 0 ..< 100 {
            if condition() {
                return true
            }
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        return condition()
    }

    /// 2 つの流れの両方に、送った順で届き、温度と低電力の今の値が知らせの中身にそろう
    private func deliveryProblems(_ conditions: any ConditionsUnderTest) async -> [String] {
        let first = Self.startReading(conditions.events(), count: 3)
        let second = Self.startReading(conditions.events(), count: 3)
        let sent: [SkyDeviceConditionEvent] = [.thermalChanged(.high), .memoryWarning, .lowPowerChanged(true)]
        for event in sent {
            conditions.send(event)
        }
        var problems: [String] = []
        if await first.value != sent {
            problems.append("1 つ目の流れに届かない")
        }
        if await second.value != sent {
            problems.append("2 つ目の流れに届かない")
        }
        if conditions.thermal != .high {
            problems.append("温度が知らせの中身にそろわない")
        }
        if !conditions.isLowPowerMode {
            problems.append("低電力が知らせの中身にそろわない")
        }
        return problems
    }

    func testFakeConditionsDeliverToEveryStream() async {
        let problems = await deliveryProblems(FakeSkyDeviceConditions())
        XCTAssertEqual(problems, [])
    }

    /// 陽性対照：今の値を知らせの中身にそろえない作りでは赤になる
    func testFakeConditionsDeliveryPositiveControlValuesNotSyncedFails() async {
        let problems = await deliveryProblems(FlawedConditions(.valuesNotSynced))
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: ["温度が知らせの中身にそろわない", "低電力が知らせの中身にそろわない"],
            "今の値をそろえない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：2 つ目からの流れに流さない作りでは赤になる
    func testFakeConditionsDeliveryPositiveControlSecondStreamSilentFails() async {
        let problems = await deliveryProblems(FlawedConditions(.secondStreamSilent))
        SkyRuleTable.assertFlawCaught(
            problems, expected: ["2 つ目の流れに届かない"], "2 つ目に流さない作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 14. 偽物の端末の状態：読むのをやめた流れ

    /// 読む Task を止めた流れは外れ、残った流れには届く
    ///
    /// 残す流れは先に作り（流れが 2 つになるのを見るため）、読み始めるのは止めた流れが外れるのを待った後にする。
    /// 先に読み始めると、外れない作りでは待ちが 1 秒を使い切り、読む側の安全網（1 秒）が先に切れて、
    /// 壊した所と関係なく「残った流れに届かない」も出てしまうため
    private func terminationProblems(_ conditions: any ConditionsUnderTest) async -> [String] {
        let keptStream = conditions.events()
        let stopped = Self.startReading(conditions.events(), count: 100)
        var problems: [String] = []
        if conditions.activeStreamCount != 2 {
            problems.append("流れが 2 つにならない")
        }
        stopped.cancel()
        _ = await stopped.value
        if await !Self.waitUntil({ conditions.activeStreamCount == 1 }) {
            problems.append("止めた流れが外れない")
        }
        let kept = Self.startReading(keptStream, count: 1)
        conditions.send(.memoryWarning)
        if await kept.value != [.memoryWarning] {
            problems.append("残った流れに届かない")
        }
        return problems
    }

    func testFakeConditionsDropStoppedStreams() async {
        let problems = await terminationProblems(FakeSkyDeviceConditions())
        XCTAssertEqual(problems, [])
    }

    /// 陽性対照：止めた流れも数え続ける作りでは赤になる
    func testFakeConditionsTerminationPositiveControlKeepsStoppedStreamsFails() async {
        let problems = await terminationProblems(FlawedConditions(.keepsStoppedStreams))
        SkyRuleTable.assertFlawCaught(
            problems, expected: ["止めた流れが外れない"], "止めた流れも数える作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 15. 偽物の記録の件数（本物と同じ台本）

    /// 同じ台本を流し、件数の決め事と違う所を集める（空なら同じ）
    ///
    /// はじめは 0・書いた記録を判定の区分・確認待ち・アルバムとの関係・未処理の理由ごとに数える・
    /// 書き換えと取り除きの後に数え直す・消した後は 0。期待の数は手で数えた値（数え方の関数で作らない）
    private func countsScriptProblems(_ store: any SkyAlbumRecordStoring) async -> [String] {
        var problems: [String] = []
        do {
            if try await store.counts(omitting: []) != .zero {
                problems.append("はじめの件数が 0 でない")
            }

            try await store.commit(SkyRecordBatch(upserts: [
                SkyFixture.record(1, SkyFixture.judged(.sky)),
                SkyFixture.record(2, SkyFixture.judged(.hold)),
                SkyFixture.record(3, SkyFixture.judged(.nonSky)),
                SkyFixture.record(4, SkyFixture.judged(.sky), membership: .added(automatically: false)),
                SkyFixture.record(5, SkyFixture.judged(.sky), membership: .added(automatically: true)),
                SkyFixture.record(6, SkyFixture.judged(.hold), membership: .excluded),
                SkyFixture.record(7, .pending(.iCloudOnly)),
                SkyFixture.record(8, .pending(.iCloudOnly)),
                SkyFixture.record(9, .pending(.interrupted)),
            ]))
            // 確認待ちは p01（空）と p02（保留）。p04・p05 は追加済み、p06 は除外なので数えない
            let written = SkyRecordCounts(
                sky: 3, hold: 2, nonSky: 1, awaitingReview: 2, added: 2, autoAdded: 1, excluded: 1,
                pending: [.iCloudOnly: 2, .interrupted: 1]
            )
            if try await store.counts(omitting: []) != written {
                problems.append("書いた後の件数が違う")
            }

            try await store.commit(SkyRecordBatch(
                upserts: [SkyFixture.record(1, SkyFixture.judged(.sky), membership: .excluded)],
                removals: [SkyFixture.photo(5), SkyFixture.photo(7)]
            ))
            // p01 が除外になり、確認待ちは p02 だけ。p05（自動で追加済み）と p07（iCloudOnly）が減る
            let rewritten = SkyRecordCounts(
                sky: 2, hold: 2, nonSky: 1, awaitingReview: 1, added: 1, autoAdded: 0, excluded: 2,
                pending: [.iCloudOnly: 1, .interrupted: 1]
            )
            if try await store.counts(omitting: []) != rewritten {
                problems.append("書き換えと取り除きの後の件数が違う")
            }

            try await store.eraseAll()
            if try await store.counts(omitting: []) != .zero {
                problems.append("消した後の件数が 0 でない")
            }
        } catch {
            problems.append("途中で失敗した：\(error)")
        }
        return problems
    }

    func testCountsScriptHoldsOnFakeStore() async {
        let problems = await countsScriptProblems(FakeSkyRecordStore())
        XCTAssertEqual(problems, [])
    }

    /// 本物の記録にも同じ台本を流す（偽物の件数が本物と同じことの突き合わせ）
    func testCountsScriptHoldsOnRealStore() async {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SkyAlbumFakesTests-\(UUID().uuidString)", isDirectory: true)
        let store = CoreDataSkyAlbumRecordStore(directory: directory)
        let problems = await countsScriptProblems(store)
        // 置き場を外してからフォルダを消す（開いたまま消すと、SQLite が「開いたまま消された」と記録する）
        await store.close()
        try? FileManager.default.removeItem(at: directory)
        XCTAssertEqual(problems, [])
    }

    /// 陽性対照：最初に読んだ件数を使い回す作りでは赤になる
    func testCountsScriptPositiveControlStaleCountsFails() async {
        let problems = await countsScriptProblems(FlawedRecordStore(.staleCounts))
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: ["書いた後の件数が違う", "書き換えと取り除きの後の件数が違う"],
            "件数を使い回す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：0 件の理由も鍵に入れて件数を返す作りでは、4 つの確かめが全部赤になる
    func testCountsScriptPositiveControlZeroReasonKeysFails() async {
        let problems = await countsScriptProblems(FlawedRecordStore(.zeroReasonKeys))
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: ["はじめの件数が 0 でない", "書いた後の件数が違う", "書き換えと取り除きの後の件数が違う", "消した後の件数が 0 でない"],
            "0 件の理由も鍵に入れる作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：消去で状態の行だけ初期値に戻し、写真の記録を残す作りでは赤になる
    func testCountsScriptPositiveControlEraseKeepsRecordsFails() async {
        let problems = await countsScriptProblems(FlawedRecordStore(.eraseKeepsRecords))
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: ["消した後の件数が 0 でない"],
            "消去で写真の記録を残す作りでは確かめが失敗するはず"
        )
    }

    /// 取れない除外を渡して件数を読む台本（本物にも流す・9.15・タスク18.2）。決め事と違う所を集める（空なら同じ）
    ///
    /// 渡した写真のうち、除外の p01（空）と p02（未処理）だけが件数のどの数からも外れる。渡していない除外の p03 と、
    /// 渡したが除外でない p04 は数える。空を渡せば全部数える。期待の数は手で数えた値。
    /// どの記録がどう数わるかの細かい決まりは、件数の表（SkyAlbumCoordinatorTables.omissionRows）で見る
    private func omissionScriptProblems(_ store: any SkyAlbumRecordStoring) async -> [String] {
        var problems: [String] = []
        do {
            try await store.commit(SkyRecordBatch(upserts: [
                SkyFixture.record(1, SkyFixture.judged(.sky), membership: .excluded),
                SkyFixture.record(2, .pending(.iCloudOnly), membership: .excluded),
                SkyFixture.record(3, SkyFixture.judged(.hold), membership: .excluded),
                SkyFixture.record(4, SkyFixture.judged(.sky)),
            ]))
            let omitted = SkyRecordCounts(
                sky: 1, hold: 1, nonSky: 0, awaitingReview: 1, added: 0, autoAdded: 0, excluded: 1, pending: [:]
            )
            if try await store.counts(omitting: [SkyFixture.photo(1), SkyFixture.photo(2), SkyFixture.photo(4)]) != omitted {
                problems.append("取れない除外を渡した件数が違う")
            }
            let all = SkyRecordCounts(
                sky: 2, hold: 1, nonSky: 0, awaitingReview: 1, added: 0, autoAdded: 0, excluded: 3, pending: [.iCloudOnly: 1]
            )
            if try await store.counts(omitting: []) != all {
                problems.append("空を渡した件数が違う")
            }
        } catch {
            problems.append("途中で失敗した：\(error)")
        }
        return problems
    }

    func testOmissionScriptHoldsOnFakeStore() async {
        let problems = await omissionScriptProblems(FakeSkyRecordStore())
        XCTAssertEqual(problems, [])
    }

    /// 本物の記録にも同じ台本を流す
    func testOmissionScriptHoldsOnRealStore() async {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SkyAlbumFakesTests-\(UUID().uuidString)", isDirectory: true)
        let store = CoreDataSkyAlbumRecordStore(directory: directory)
        let problems = await omissionScriptProblems(store)
        await store.close()
        try? FileManager.default.removeItem(at: directory)
        XCTAssertEqual(problems, [])
    }

    /// 陽性対照：渡した写真を数え方へ渡さない作りでは赤になる
    func testOmissionScriptPositiveControlDropsArgumentFails() async {
        let problems = await omissionScriptProblems(FlawedRecordStore(.countsDropOmission))
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: ["取れない除外を渡した件数が違う"],
            "渡した写真を数え方へ渡さない作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 16. 偽物の記録：commit の当てる前に呼ぶ処理

    /// 当てる前に呼ぶ処理の付け方（偽物の記録の setCommitHook か、壊した作りの同じ口）
    private typealias InstallCommitHook = (FakeSkyRecordStore.CommitHook?) -> Void

    /// 2 つの commit の中身が同じか（SkyRecordBatch は比べる口を持たないので、項目ごとに比べる）
    private static func sameBatch(_ lhs: SkyRecordBatch, _ rhs: SkyRecordBatch) -> Bool {
        lhs.upserts == rhs.upserts && lhs.removals == rhs.removals && lhs.state == rhs.state
    }

    /// commit のたびに処理が 1 回、渡した中身と何回目か（1 から・投げた commit も数える）を受け取り、
    /// 処理の中ではその commit の中身がまだ入っておらず、処理が返った後には入っている
    ///
    /// commit は 3 回（1 回目と 3 回目は通り、2 回目は決めたエラーで投げる）。処理の中では全部の記録を読み、
    /// commit の直前に読んだ記録と比べる
    private func commitHookProblems(
        _ store: any SkyAlbumRecordStoring,
        base: FakeSkyRecordStore,
        installHook: InstallCommitHook
    ) async -> [String] {
        let first = SkyRecordBatch(upserts: [SkyFixture.record(1, SkyFixture.judged(.sky))])
        let failing = SkyRecordBatch(upserts: [SkyFixture.record(2, SkyFixture.judged(.hold))])
        let third = SkyRecordBatch(upserts: [SkyFixture.record(3, SkyFixture.judged(.nonSky))], removals: [SkyFixture.photo(1)])
        let calls = LockedList<CommitHookCall>()
        installHook { batch, number in
            let inside = try? await store.records(.all)
            calls.append(CommitHookCall(attemptNumber: number, batch: batch, recordsInside: inside))
        }
        var problems: [String] = []
        do {
            let beforeFirst = try await store.records(.all)
            try await store.commit(first)
            let afterFirst = try await store.records(.all)

            let beforeFailing = try await store.records(.all)
            base.errors.commit = .storageFull
            if await !Self.throwsError(.storageFull, { try await store.commit(failing) }) {
                problems.append("決めたエラーで commit が投げない")
            }
            base.errors.commit = nil

            let beforeThird = try await store.records(.all)
            try await store.commit(third)
            let afterThird = try await store.records(.all)

            let sent = [first, failing, third]
            let seen = calls.values
            let calledOncePerCommit = seen.count == sent.count
                && zip(seen, sent).enumerated().allSatisfy { index, pair in
                    pair.0.attemptNumber == index + 1 && Self.sameBatch(pair.0.batch, pair.1)
                }
            if !calledOncePerCommit {
                problems.append("処理が commit ごとに 1 回、中身と回数つきで呼ばれない")
            }
            if seen.map(\.recordsInside) != [beforeFirst, beforeFailing, beforeThird] {
                problems.append("処理の中で、その commit の中身がもう入っている")
            }
            // 投げた commit は何も当てないので、通った 1 回目と 3 回目だけを見る
            if afterFirst != first.upserts || afterThird != third.upserts {
                problems.append("処理が返った後に、その commit の中身が入っていない")
            }
        } catch {
            problems.append("途中で失敗した：\(error)")
        }
        return problems
    }

    func testFakeStoreCommitHookRunsBeforeApplying() async {
        let base = FakeSkyRecordStore()
        let problems = await commitHookProblems(base, base: base, installHook: { base.setCommitHook($0) })
        XCTAssertEqual(problems, [])
    }

    /// 陽性対照：当てた後で処理を呼ぶ作りでは赤になる
    func testFakeStoreCommitHookPositiveControlAfterApplyingFails() async {
        let flawed = FlawedRecordStore(.hookAfterApplying)
        let problems = await commitHookProblems(flawed, base: flawed.base, installHook: { flawed.setCommitHook($0) })
        SkyRuleTable.assertFlawCaught(
            problems, expected: ["処理の中で、その commit の中身がもう入っている"], "当てた後で呼ぶ作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：何回目かを、投げた commit を数えずに渡す作りでは赤になる
    func testFakeStoreCommitHookPositiveControlNumbersOnlyAppliedFails() async {
        let flawed = FlawedRecordStore(.numbersOnlyApplied)
        let problems = await commitHookProblems(flawed, base: flawed.base, installHook: { flawed.setCommitHook($0) })
        SkyRuleTable.assertFlawCaught(
            problems, expected: ["処理が commit ごとに 1 回、中身と回数つきで呼ばれない"], "投げた commit を数えない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：処理を呼んだ後、通る commit を当てずに返る作りでは赤になる
    func testFakeStoreCommitHookPositiveControlSkipsApplyingFails() async {
        let flawed = FlawedRecordStore(.skipsApplyingAfterHook)
        let problems = await commitHookProblems(flawed, base: flawed.base, installHook: { flawed.setCommitHook($0) })
        SkyRuleTable.assertFlawCaught(
            problems, expected: ["処理が返った後に、その commit の中身が入っていない"], "当てずに返る作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：決めたエラーを投げずに返る作りでは赤になる
    func testFakeStoreCommitHookPositiveControlSwallowsErrorFails() async {
        let flawed = FlawedRecordStore(.swallowsCommitError)
        let problems = await commitHookProblems(flawed, base: flawed.base, installHook: { flawed.setCommitHook($0) })
        SkyRuleTable.assertFlawCaught(
            problems, expected: ["決めたエラーで commit が投げない"], "エラーを投げずに返る作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 17. 偽物の記録：置き場があるか（本物と同じ台本・タスク14.2）

    /// 同じ台本を流し、置き場の有無の決め事と違う所を集める（空なら同じ）
    ///
    /// はじめは無い・状態の行／件数／記録を読む、または書くと「ある」に変わる・消すと「無い」に戻る。
    /// 読む・書くの 1 つごとに消して、次の 1 つを「無い」から始める
    private func storeExistsScriptProblems(_ store: any SkyAlbumRecordStoring) async -> [String] {
        var problems: [String] = []
        if await store.storeExists() {
            problems.append("はじめに置き場がある")
        }
        let steps: [(String, () async throws -> Void)] = [
            ("状態の行を読んだ", { _ = try await store.loadState() }),
            ("件数を読んだ", { _ = try await store.counts(omitting: []) }),
            ("記録を読んだ", { _ = try await store.records(.all) }),
            ("書いた", { try await store.commit(SkyRecordBatch(upserts: [SkyFixture.record(1, SkyFixture.judged(.sky))])) }),
        ]
        for (label, step) in steps {
            do {
                try await step()
                if await !store.storeExists() {
                    problems.append("\(label)後に置き場が無い")
                }
                try await store.eraseAll()
                if await store.storeExists() {
                    problems.append("\(label)後に消しても置き場が残る")
                }
            } catch {
                problems.append("\(label)ところで途中で失敗した：\(error)")
            }
        }
        return problems
    }

    func testStoreExistsScriptHoldsOnFakeStore() async {
        let problems = await storeExistsScriptProblems(FakeSkyRecordStore())
        XCTAssertEqual(problems, [])
    }

    /// 本物の記録にも同じ台本を流す（偽物の置き場の有無が本物と同じことの突き合わせ。本物が開かずに見ることも、
    /// はじめの 1 行で見る）
    func testStoreExistsScriptHoldsOnRealStore() async {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SkyAlbumFakesTests-\(UUID().uuidString)", isDirectory: true)
        let store = CoreDataSkyAlbumRecordStore(directory: directory)
        let problems = await storeExistsScriptProblems(store)
        // 置き場を外してからフォルダを消す（開いたまま消すと、SQLite が「開いたまま消された」と記録する）
        await store.close()
        try? FileManager.default.removeItem(at: directory)
        XCTAssertEqual(problems, [])
    }

    /// 陽性対照：書いたときだけ置き場ができ、読んでもできない作りでは、読む 3 つが赤になる
    func testStoreExistsScriptPositiveControlReadsDoNotCreateStoreFails() async {
        let problems = await storeExistsScriptProblems(FlawedRecordStore(.readsDoNotCreateStore))
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: ["状態の行を読んだ後に置き場が無い", "件数を読んだ後に置き場が無い", "記録を読んだ後に置き場が無い"],
            "読んでも置き場ができない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：消しても置き場が残る作りでは、消した後の 4 つが赤になる
    func testStoreExistsScriptPositiveControlEraseKeepsStoreFails() async {
        let problems = await storeExistsScriptProblems(FlawedRecordStore(.eraseKeepsStore))
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: [
                "状態の行を読んだ後に消しても置き場が残る", "件数を読んだ後に消しても置き場が残る",
                "記録を読んだ後に消しても置き場が残る", "書いた後に消しても置き場が残る",
            ],
            "消しても置き場が残る作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：あるかを見るときに置き場を開く作りでは、はじめと消した後の 5 つが赤になる
    func testStoreExistsScriptPositiveControlCheckOpensFails() async {
        let problems = await storeExistsScriptProblems(FlawedRecordStore(.existsCheckOpens))
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: [
                "はじめに置き場がある",
                "状態の行を読んだ後に消しても置き場が残る", "件数を読んだ後に消しても置き場が残る",
                "記録を読んだ後に消しても置き場が残る", "書いた後に消しても置き場が残る",
            ],
            "あるかを見るときに開く作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 18. 偽物の写真ライブラリ：許可を求めたときの処理（タスク14.2）

    /// 本物の偽物の写真ライブラリで確かめる形
    private static let realPermission: (FakeSkyLibrary) -> PermissionUnderTest = { base in
        PermissionUnderTest(port: base, installHook: { base.setRequestHook($0) })
    }

    /// 壊した許可の口で確かめる形
    private static func flawedPermission(_ flaw: FlawedPermission.Flaw) -> (FakeSkyLibrary) -> PermissionUnderTest {
        { base in
            let flawed = FlawedPermission(base: base, flaw: flaw)
            return PermissionUnderTest(port: flawed, installHook: { flawed.setRequestHook($0) })
        }
    }

    /// 未決定で許可を求めると、処理が 1 回呼ばれ、処理の中では許可の状態がもう答え（限定）に変わっている
    private func requestHookProblems(_ make: (FakeSkyLibrary) -> PermissionUnderTest) async -> [String] {
        let base = FakeSkyLibrary(authorization: .notDetermined)
        base.requestResult = .limited
        let target = make(base)
        let seen = LockedList<SkyLibraryAuthorization>()
        target.installHook {
            seen.append(base.currentStatus())
        }
        _ = await target.port.requestFullAccess()
        var problems: [String] = []
        if seen.values.count != 1 {
            problems.append("処理が 1 回だけ呼ばれない")
        } else if seen.values != [.limited] {
            problems.append("処理の中で許可の状態がまだ変わっていない")
        }
        return problems
    }

    func testFakeLibraryRequestHookRunsAfterChange() async {
        let problems = await requestHookProblems(Self.realPermission)
        XCTAssertEqual(problems, [])
    }

    /// 陽性対照：許可の状態を変える前に処理を呼ぶ作りでは赤になる
    func testFakeLibraryRequestHookPositiveControlBeforeChangeFails() async {
        let problems = await requestHookProblems(Self.flawedPermission(.hookBeforeChange))
        SkyRuleTable.assertFlawCaught(
            problems, expected: ["処理の中で許可の状態がまだ変わっていない"], "変える前に呼ぶ作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：処理を呼ばない作りでは赤になる
    func testFakeLibraryRequestHookPositiveControlSkipsHookFails() async {
        let problems = await requestHookProblems(Self.flawedPermission(.skipsHook))
        SkyRuleTable.assertFlawCaught(
            problems, expected: ["処理が 1 回だけ呼ばれない"], "処理を呼ばない作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 19. 偽物の写真ライブラリ：門のある口の呼び出しの前に呼ぶ処理（タスク14.4）

    /// 本物の偽物の写真ライブラリで確かめる形
    private static let realCallHook: (FakeSkyLibrary) -> CallHookUnderTest = { base in
        CallHookUnderTest(ports: base, installHook: { base.setCallHook($0) })
    }

    /// 壊した写真ライブラリで確かめる形
    private static func flawedCallHook(_ flaw: FlawedCallHookLibrary.Flaw) -> (FakeSkyLibrary) -> CallHookUnderTest {
        { base in
            let flawed = FlawedCallHookLibrary(flaw: flaw, base: base)
            return CallHookUnderTest(ports: flawed, installHook: { flawed.installHook($0) })
        }
    }

    /// 門のある 8 つの口のどれでも、処理が呼び出しを受け取り、処理の中で消した写真・下げた許可が、その呼び出しから効く
    ///
    /// 今もある写真の読みの前に p02 を消し、アルバムを ID で読む前に許可を限定に下げる。ほかの 6 つの口は、下げた後に呼ぶ
    /// （門で止まっても、処理は呼ばれる）
    private func callHookProblems(_ make: (FakeSkyLibrary) -> CallHookUnderTest) async -> [String] {
        let p1 = SkyFixture.photo(1)
        let p2 = SkyFixture.photo(2)
        let base = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 3))
        let album = base.makeAlbum(titled: "見本", members: [p1])
        let target = make(base)
        let seen = LockedList<FakeSkyLibraryCall>()
        target.installHook { call in
            seen.append(call)
            switch call {
            case .existingIDs:
                base.deletePhotos([p2])
            case .album:
                base.authorization = .limited
            default:
                break
            }
        }
        var problems: [String] = []
        let existing = try? await target.ports.existingIDs(among: [p1, p2])
        if existing != [p1] {
            problems.append("消した写真がその呼び出しから効かない")
        }
        if await !Self.throwsError(.permissionInsufficient(.limited), { _ = try await target.ports.album(id: album) }) {
            problems.append("下げた許可がその呼び出しから効かない")
        }
        // 残りの 6 つの口（どれも門で止まる。処理が呼ばれるかだけを見る）
        _ = try? await target.ports.scanTargets(scope: Self.scope)
        _ = try? await target.ports.currentToken()
        _ = try? await target.ports.albums(titled: "見本")
        _ = try? await target.ports.createAlbum(titled: "新しい")
        _ = try? await target.ports.add([p1], to: album)
        _ = try? await target.ports.remove([p1], from: album)
        let expectedCalls: [FakeSkyLibraryCall] = [
            .existingIDs([p1, p2]), .album(album), .scanTargets(Self.scope), .currentToken, .albums(titled: "見本"),
            .createAlbum(titled: "新しい"), .add([p1], to: album), .remove([p1], from: album),
        ]
        if seen.values != expectedCalls {
            problems.append("8 つの口の呼び出しが順に届かない")
        }
        return problems
    }

    func testFakeLibraryCallHookRunsBeforeGate() async {
        let problems = await callHookProblems(Self.realCallHook)
        XCTAssertEqual(problems, [])
    }

    /// 陽性対照：処理を呼ばない作りでは赤になる
    func testFakeLibraryCallHookPositiveControlSkipsHookFails() async {
        let problems = await callHookProblems(Self.flawedCallHook(.skipsHook))
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: ["消した写真がその呼び出しから効かない", "下げた許可がその呼び出しから効かない", "8 つの口の呼び出しが順に届かない"],
            "処理を呼ばない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：呼び出しの後で処理を呼ぶ作りでは赤になる（処理が呼ばれる順は同じ）
    func testFakeLibraryCallHookPositiveControlAfterCallFails() async {
        let problems = await callHookProblems(Self.flawedCallHook(.hookAfterCall))
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: ["消した写真がその呼び出しから効かない", "下げた許可がその呼び出しから効かない"],
            "呼び出しの後で処理を呼ぶ作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 20. 偽物の写真ライブラリ：非表示の写真（タスク15.7）

    /// 非表示の写真は、スキャンの範囲に出ず、今もある写真には入り、アルバムに加えられる
    /// （本物の窓口は、スキャンの範囲だけを範囲の設定で引き、今もある写真・加える写真・アルバムの中身は非表示を含む条件で引く）
    private func hiddenProblems(_ make: MakeLibrary) async -> [String] {
        let p1 = SkyFixture.photo(1)
        let p2 = SkyFixture.photo(2)
        let p3 = SkyFixture.photo(3)
        let base = FakeSkyLibrary(photos: [p1], hiddenPhotos: [p2])
        let album = base.makeAlbum(titled: "見本")
        let ports = make(base).ports
        var problems: [String] = []
        do {
            if try await ports.scanTargets(scope: Self.scope) != [p1] {
                problems.append("非表示の写真がスキャンの範囲に出る")
            }
            if try await ports.existingIDs(among: [p1, p2, p3]) != [p1, p2] {
                problems.append("非表示の写真が今もある写真に無い")
            }
            _ = try await ports.add([p2], to: album)
            if try await ports.album(id: album)?.memberIDs != [p2] {
                problems.append("非表示の写真をアルバムに加えられない")
            }
        } catch {
            problems.append("途中で失敗した：\(error)")
        }
        return problems
    }

    func testFakeLibraryHiddenPhotosFollowContract() async {
        let problems = await hiddenProblems(Self.realLibrary)
        XCTAssertEqual(problems, [])
    }

    /// 陽性対照：非表示の写真を今もある写真から落とす作りでは赤になる（確定がライブラリで絞らなくても、出口が黙って外して見えなくなる）
    func testFakeLibraryHiddenPositiveControlDropsFromExistingFails() async {
        let problems = await hiddenProblems(Self.flawedLibrary(.dropsHiddenFromExisting))
        SkyRuleTable.assertFlawCaught(
            problems, expected: ["非表示の写真が今もある写真に無い"], "非表示を今もある写真から落とす作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：スキャンの範囲に非表示の写真を出す作りでは赤になる
    func testFakeLibraryHiddenPositiveControlScansHiddenFails() async {
        let problems = await hiddenProblems(Self.flawedLibrary(.scansHidden))
        SkyRuleTable.assertFlawCaught(
            problems, expected: ["非表示の写真がスキャンの範囲に出る"], "非表示をスキャンの範囲に出す作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 21. 偽物の写真ライブラリ：アルバムの並び（タスク17.12）

    /// テストが手で作る・入れるときはライブラリの並びで後ろに足し、加える口は規則の入れ方で書く。
    /// 全部もう入っていれば書かず、印も進めない。外した写真と消した写真は、並びからも抜ける
    /// - 加える並びは識別子の順と違える。外す・消すの確かめは直前の並びから見る（前の行の破れを持ち越さないため）
    private func orderProblems(_ placement: @escaping FakeSkyLibrary.PlacementRule) async -> [String] {
        let p = SkyFixture.photos(1 ... 6) // ライブラリの並び（新しい順）は p01 → p06
        let base = FakeSkyLibrary(photos: p, placement: placement)
        var problems: [String] = []
        let album = base.makeAlbum(titled: "見本", members: [p[3], p[1]])
        if base.order(of: album) != [p[1], p[3]] {
            problems.append("作ったアルバムの並びがライブラリの並びでない")
        }
        base.putPhotos([p[4], p[0], p[1]], into: album)
        if base.order(of: album) != [p[1], p[3], p[0], p[4]] {
            problems.append("手で入れた写真が、ライブラリの並びで後ろに付かない")
        }
        do {
            _ = try await base.add([p[5], p[2], p[3]], to: album)
            if base.order(of: album) != [p[5], p[2], p[1], p[3], p[0], p[4]] {
                problems.append("写真があるアルバムで、頼んだ並びのまま先頭に入らない")
            }
            let tokenBefore = base.token
            let nothing = try await base.add([p[3], p[5]], to: album)
            if nothing.before != nothing.after || base.token != tokenBefore {
                problems.append("全部もう入っている加えるで印が進む")
            }
            let beforeRemoval = base.order(of: album)
            _ = try await base.remove([p[2]], from: album)
            if base.order(of: album) != beforeRemoval?.filter({ $0 != p[2] }) {
                problems.append("外した写真が並びから抜けない")
            }
            let beforeDeletion = base.order(of: album)
            base.deletePhotos([p[1]])
            if base.order(of: album) != beforeDeletion?.filter({ $0 != p[1] }) {
                problems.append("消した写真が並びから抜けない")
            }
            let empty = try await base.createAlbum(titled: "空")
            _ = try await base.add([p[4], p[0]], to: empty)
            if base.order(of: empty) != [p[4], p[0]] {
                problems.append("空のアルバムで、頼んだ並びのまま入らない")
            }
        } catch {
            problems.append("途中で失敗した：\(error)")
        }
        return problems
    }

    func testFakeLibraryAlbumOrderFollowsContract() async {
        let problems = await orderProblems { SkyAlbumWriteRules.placement(current: $0, requested: $1, canRearrange: $2) }
        XCTAssertEqual(problems, [])
    }

    /// 陽性対照：いつも後ろに足す規則を渡すと赤になる（偽物が渡された規則で並びを決めているか）
    func testFakeLibraryAlbumOrderPositiveControlAlwaysAppendsFails() async {
        let problems = await orderProblems { current, requested, _ in
            var seen: Set<SkyPhotoID> = []
            let list = requested.filter { !current.contains($0) && seen.insert($0).inserted }
            return list.isEmpty ? .nothingToWrite : .append(list)
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: ["写真があるアルバムで、頼んだ並びのまま先頭に入らない"],
            "いつも後ろに足す規則では確かめが失敗するはず"
        )
    }

    /// 陽性対照：もう入っている写真も外さない規則を渡すと赤になる（全部もう入っていても書いて、印が進む）
    func testFakeLibraryAlbumOrderPositiveControlKeepsPresentFails() async {
        let problems = await orderProblems { current, requested, _ in
            var seen: Set<SkyPhotoID> = []
            let list = requested.filter { seen.insert($0).inserted }
            if list.isEmpty { return .nothingToWrite }
            return current.isEmpty ? .append(list) : .insertAtFront(list)
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: ["写真があるアルバムで、頼んだ並びのまま先頭に入らない", "全部もう入っている加えるで印が進む"],
            "もう入っている写真も外さない規則では確かめが失敗するはず"
        )
    }

    // MARK: - 22. 偽物の写真ライブラリ：印から後の変更（タスク 19.1）

    /// 期待の差分（指定しない集合は空）
    private static func libraryChanges(
        inserted: Set<SkyPhotoID> = [],
        updated: Set<SkyPhotoID> = [],
        deleted: Set<SkyPhotoID> = [],
        albums: Set<SkyAlbumID> = [],
        inside: Set<SkyPhotoID> = [],
        latest: SkyChangeToken
    ) -> SkyLibraryChanges {
        SkyLibraryChanges(
            inserted: inserted, updated: updated, deleted: deleted, changedAlbums: albums,
            updatedInsideSelfWrites: inside, latestToken: latest
        )
    }

    /// 印が進む操作ごとに、その印から読んだ差分がその操作の変更になる。本機能の書き込みは、窓を渡せば窓の中の更新に、
    /// 渡さなければ更新に出る。まとめて読んだ最後の印は今の印。知らない印・まだ来ていない印・読めない設定は
    /// historyUnavailable。許可が足りなければ止める。呼び出しが残る
    private func historyProblems(_ make: MakeLibrary) async -> [String] {
        let p1 = SkyFixture.photo(1)
        let p2 = SkyFixture.photo(2)
        let p3 = SkyFixture.photo(3)
        let p4 = SkyFixture.photo(4)
        let p5 = SkyFixture.photo(5)
        let p9 = SkyFixture.photo(9)
        let base = FakeSkyLibrary(photos: SkyFixture.photos(1 ... 4))
        let ports = make(base).ports
        var problems: [String] = []
        do {
            let start = try await ports.currentToken()

            var since = base.token
            base.insertPhotos([p5])
            if try await ports.changes(since: since, selfWrites: []) != Self.libraryChanges(inserted: [p5], latest: base.token) {
                problems.append("撮った写真が足されたに出ない")
            }

            since = base.token
            base.editPhotos([p1, p9])
            if try await ports.changes(since: since, selfWrites: []) != Self.libraryChanges(updated: [p1], latest: base.token) {
                problems.append("編集した写真が更新に出ない")
            }
            if base.calls.last != .changes(since: since, selfWrites: []) {
                problems.append("呼び出しが残らない")
            }

            since = base.token
            base.deletePhotos([p2, p9])
            if try await ports.changes(since: since, selfWrites: []) != Self.libraryChanges(deleted: [p2], latest: base.token) {
                problems.append("消した写真が消えたに出ない")
            }

            since = base.token
            let album = base.makeAlbum(titled: "見本", members: [p3])
            if try await ports.changes(since: since, selfWrites: [])
                != Self.libraryChanges(updated: [p3], albums: [album], latest: base.token)
            {
                problems.append("作ったアルバムと入れた写真が出ない")
            }

            since = base.token
            base.putPhotos([p4], into: album)
            if try await ports.changes(since: since, selfWrites: [])
                != Self.libraryChanges(updated: [p4], albums: [album], latest: base.token)
            {
                problems.append("入れた写真とアルバムが更新に出ない")
            }

            since = base.token
            base.renameAlbum(album, to: "新しい名前")
            if try await ports.changes(since: since, selfWrites: []) != Self.libraryChanges(albums: [album], latest: base.token) {
                problems.append("名前を変えたアルバムが出ない")
            }

            since = base.token
            let window = try await ports.add([p1], to: album)
            if try await ports.changes(since: since, selfWrites: [window])
                != Self.libraryChanges(albums: [album], inside: [p1], latest: base.token)
            {
                problems.append("本機能の書き込みが窓の中の更新に出ない")
            }
            if try await ports.changes(since: since, selfWrites: [])
                != Self.libraryChanges(updated: [p1], albums: [album], latest: base.token)
            {
                problems.append("窓を渡さないと、本機能の書き込みが更新に出ない")
            }

            since = base.token
            base.deleteAlbum(album)
            if try await ports.changes(since: since, selfWrites: []) != Self.libraryChanges(albums: [album], latest: base.token) {
                problems.append("消したアルバムが出ない")
            }

            if try await ports.changes(since: start, selfWrites: [window]).latestToken != base.token {
                problems.append("まとめて読んだ最後の印が今の印でない")
            }

            let unknown = SkyChangeToken(archived: Data("見本".utf8))
            if await !Self.throwsError(.historyUnavailable, { _ = try await ports.changes(since: unknown, selfWrites: []) }) {
                problems.append("知らない印が historyUnavailable にならない")
            }
            let future = SkyChangeToken(archived: Data("t999".utf8))
            if await !Self.throwsError(.historyUnavailable, { _ = try await ports.changes(since: future, selfWrites: []) }) {
                problems.append("まだ来ていない印が historyUnavailable にならない")
            }

            base.failures.historyUnavailable = true
            if await !Self.throwsError(.historyUnavailable, { _ = try await ports.changes(since: start, selfWrites: []) }) {
                problems.append("読めないときに historyUnavailable にならない")
            }
            base.failures.historyUnavailable = false

            base.authorization = .limited
            if await !Self.throwsError(.permissionInsufficient(.limited), {
                _ = try await ports.changes(since: start, selfWrites: [])
            }) {
                problems.append("許可が足りないときに止まらない")
            }
        } catch {
            problems.append("途中で失敗した：\(error)")
        }
        return problems
    }

    func testFakeLibraryHistoryFollowsContract() async {
        let problems = await historyProblems(Self.realLibrary)
        XCTAssertEqual(problems, [])
    }

    /// 陽性対照：書き込みの窓を畳む規則に渡さない作りでは赤になる
    func testFakeLibraryHistoryPositiveControlIgnoresSelfWritesFails() async {
        let problems = await historyProblems(Self.flawedLibrary(.historyIgnoresSelfWrites))
        SkyRuleTable.assertFlawCaught(
            problems, expected: ["本機能の書き込みが窓の中の更新に出ない"], "窓を渡さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：消えた写真を差分から落とす作りでは赤になる
    func testFakeLibraryHistoryPositiveControlDropsDeletedFails() async {
        let problems = await historyProblems(Self.flawedLibrary(.historyDropsDeleted))
        SkyRuleTable.assertFlawCaught(
            problems, expected: ["消した写真が消えたに出ない"], "消えた写真を落とす作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：知らない印・まだ来ていない印でも、空の差分を返す作りでは赤になる
    func testFakeLibraryHistoryPositiveControlToleratesUnknownTokenFails() async {
        let problems = await historyProblems(Self.flawedLibrary(.historyToleratesUnknownToken))
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: ["知らない印が historyUnavailable にならない", "まだ来ていない印が historyUnavailable にならない"],
            "知らない印でも空の差分を返す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：許可のエラーを空の差分に直す作りでは赤になる
    func testFakeLibraryHistoryPositiveControlSoftensPermissionFails() async {
        let problems = await historyProblems(Self.flawedLibrary(.historySoftensPermission))
        SkyRuleTable.assertFlawCaught(
            problems, expected: ["許可が足りないときに止まらない"], "許可のエラーを空の差分に直す作りでは確かめが失敗するはず"
        )
    }
}

// MARK: - 確かめの道具（このファイルの中だけ）

/// 偽物の写真ライブラリの口のうち、使う側が持つ 3 つ（許可の口は門の中で読まれるだけ）
private typealias LibraryPorts = SkyAlbumAccessing & SkyPhotoChangeHistoryReading & SkyPhotoLibraryReading

/// 確かめる写真ライブラリ（口と、取り出しの前の処理の付け方）
private struct LibraryUnderTest {
    let ports: any LibraryPorts
    let installHook: (FakeSkyLibrary.ImageFetchHook?) -> Void
}

/// 確かめる端末の状態（偽物は知らせを送れて、読まれている流れの数を見せる）
private protocol ConditionsUnderTest: SkyDeviceConditionsProviding {
    var activeStreamCount: Int { get }
    func send(_ event: SkyDeviceConditionEvent)
}

extension FakeSkyDeviceConditions: ConditionsUnderTest {}

/// 鍵つきの並び（取り出しの前の処理から書くため）
private final class LockedList<Element: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [Element] = []

    var values: [Element] {
        lock.withLock { items }
    }

    func append(_ item: Element) {
        lock.withLock { items.append(item) }
    }
}

/// 確かめる許可の口（口と、求めたときに呼ぶ処理の付け方・タスク14.2）
private struct PermissionUnderTest {
    let port: any SkyLibraryPermissionProviding
    let installHook: (FakeSkyLibrary.RequestHook?) -> Void
}

/// 確かめる写真ライブラリ（口と、門のある口の呼び出しの前に呼ぶ処理の付け方・タスク14.4）
private struct CallHookUnderTest {
    let ports: any LibraryPorts
    let installHook: (FakeSkyLibrary.CallHook?) -> Void
}

/// 呼び出しの前に呼ぶ処理を 1 か所だけ壊した写真ライブラリ（タスク14.4）。処理のほかは偽物の写真ライブラリ（base）へそのまま渡す
private final class FlawedCallHookLibrary: SkyAlbumAccessing, SkyPhotoChangeHistoryReading, SkyPhotoLibraryReading,
    @unchecked Sendable
{
    enum Flaw {
        /// 処理を呼ばない
        case skipsHook
        /// 呼び出しの後で処理を呼ぶ（門で止まった呼び出しでも呼ぶ）
        case hookAfterCall
    }

    private let flaw: Flaw
    private let base: FakeSkyLibrary
    private let lock = NSLock()
    private var hook: FakeSkyLibrary.CallHook?

    init(flaw: Flaw, base: FakeSkyLibrary) {
        self.flaw = flaw
        self.base = base
    }

    /// 処理を自分で持つ（base には付けない）
    func installHook(_ hook: FakeSkyLibrary.CallHook?) {
        lock.withLock { self.hook = hook }
    }

    /// base の口を呼び、壊し方に合わせて処理を呼ぶ（後で呼ぶ作りは、投げた呼び出しでも呼んでから投げ直す）
    private func passThrough<T>(_ call: FakeSkyLibraryCall, _ body: () async throws -> T) async throws -> T {
        let result: Result<T, Error>
        do {
            result = try await .success(body())
        } catch {
            result = .failure(error)
        }
        if flaw == .hookAfterCall, let hook = lock.withLock({ self.hook }) {
            await hook(call)
        }
        return try result.get()
    }

    func scanTargets(scope: SkyScanScope) async throws -> [SkyPhotoID] {
        try await passThrough(.scanTargets(scope)) { try await base.scanTargets(scope: scope) }
    }

    func existingIDs(among ids: Set<SkyPhotoID>) async throws -> Set<SkyPhotoID> {
        try await passThrough(.existingIDs(ids)) { try await base.existingIDs(among: ids) }
    }

    /// 編集日時は、呼び出しの前に呼ぶ処理（setCallHook）の対象でないので、base へそのまま渡す（タスク21.5）
    func modificationDates(of ids: Set<SkyPhotoID>) async throws -> [SkyPhotoID: Date] {
        try await base.modificationDates(of: ids)
    }

    func classificationImage(for id: SkyPhotoID, longSide: Int, acceptsDegraded: Bool) async -> SkyImageFetchOutcome {
        await base.classificationImage(for: id, longSide: longSide, acceptsDegraded: acceptsDegraded)
    }

    func thumbnail(for id: SkyPhotoID, pixelSize: CGSize) async -> UIImage? {
        await base.thumbnail(for: id, pixelSize: pixelSize)
    }

    func currentToken() async throws -> SkyChangeToken {
        try await passThrough(.currentToken) { try await base.currentToken() }
    }

    /// 印から後の変更は、呼び出しの前に呼ぶ処理の対象でない（偽物の説明の口の一覧に無い）ので、base へそのまま渡す（タスク 19.1）
    func changes(since token: SkyChangeToken, selfWrites: [SkySelfWriteWindow]) async throws -> SkyLibraryChanges {
        try await base.changes(since: token, selfWrites: selfWrites)
    }

    func album(id: SkyAlbumID) async throws -> SkyAlbumSnapshot? {
        try await passThrough(.album(id)) { try await base.album(id: id) }
    }

    func albums(titled title: String) async throws -> [SkyAlbumSummary] {
        try await passThrough(.albums(titled: title)) { try await base.albums(titled: title) }
    }

    func createAlbum(titled title: String) async throws -> SkyAlbumID {
        try await passThrough(.createAlbum(titled: title)) { try await base.createAlbum(titled: title) }
    }

    func add(_ ids: [SkyPhotoID], to album: SkyAlbumID) async throws -> SkySelfWriteWindow {
        try await passThrough(.add(ids, to: album)) { try await base.add(ids, to: album) }
    }

    func remove(_ ids: [SkyPhotoID], from album: SkyAlbumID) async throws -> SkySelfWriteWindow {
        try await passThrough(.remove(ids, from: album)) { try await base.remove(ids, from: album) }
    }
}

/// commit の当てる前に呼ぶ処理に来た 1 回分（何回目か・渡された中身・処理の中で読んだ全部の記録〔読めなければ nil〕）
private struct CommitHookCall: Sendable {
    let attemptNumber: Int
    let batch: SkyRecordBatch
    let recordsInside: [SkyPhotoRecord]?
}

// MARK: - わざと壊した作り（陽性対照用・このファイルの中だけ）

/// 1 か所だけ壊した記録。壊していない所は偽物の記録（base）へそのまま渡す
private final class FlawedRecordStore: SkyAlbumRecordStoring, @unchecked Sendable {
    enum Flaw {
        /// 重なった書き換えで、前のものを残す
        case earlierUpsertWins
        /// 書き換えと取り除きが重なれば、書き換えを残す
        case upsertBeatsRemoval
        /// 状態を渡さない commit で、状態を既定に戻す
        case nilStateResets
        /// 記録を識別子の逆の順に返す
        case unsortedRecords
        /// 消去で記録だけ消し、状態を残す
        case eraseKeepsState
        /// 決めたエラーのとき、当ててから投げる
        case appliesBeforeThrowing
        /// 最初に呼ばれたときの件数を覚え、その後もずっとそれを返す
        case staleCounts
        /// commit の当てる前に呼ぶ処理を、base の commit で当てた後に呼ぶ
        case hookAfterApplying
        /// 件数に、0 件の未処理の理由も鍵として入れて返す
        case zeroReasonKeys
        /// 消去で状態の行だけ初期値に戻し、写真の記録を残す
        case eraseKeepsRecords
        /// commit の当てる前に呼ぶ処理に、何回目かを、当てた commit の数＋1 で渡す（投げた commit を数えない）
        case numbersOnlyApplied
        /// commit の当てる前に呼ぶ処理を呼んだ後、決めたエラーなら投げるが、通るときに当てずに返る
        case skipsApplyingAfterHook
        /// 決めたエラーを投げずに返る（何も当てない）
        case swallowsCommitError
        /// 置き場の有無を自分で持ち、書いたときだけ「ある」にする（読んでも置き場ができない・タスク14.2）
        case readsDoNotCreateStore
        /// 置き場の有無を自分で持ち、消しても「無い」に戻さない（タスク14.2）
        case eraseKeepsStore
        /// 置き場があるかを見るときに、先に状態の行を読む（置き場を開いてしまう・タスク14.2）
        case existsCheckOpens
        /// 件数を読むとき、渡された「取れない除外」を捨てて全部数える（タスク18.2）
        case countsDropOmission
    }

    let base = FakeSkyRecordStore()
    private let flaw: Flaw
    private let lock = NSLock()
    /// 置き場の有無を自分で持つ壊し方のときの、置き場があるか
    private var ownExists = false
    /// 当てた後で呼ぶ・当てずに返る壊し方のときの、当てる前に呼ぶはずの処理
    private var commitHook: FakeSkyRecordStore.CommitHook?
    /// 当てずに返る壊し方のときの、commit が呼ばれた回数（投げたものも数える）
    private var ownAttempts = 0
    /// 件数を使い回す壊し方のときの、最初に読んだ件数
    private var rememberedCounts: SkyRecordCounts?

    init(_ flaw: Flaw) {
        self.flaw = flaw
    }

    /// commit の当てる前に呼ぶ処理を置く（当てた後で呼ぶ・当てずに返る壊し方のときは自分で持ち、
    /// 投げた commit を数えない壊し方のときは、回数を差し替える処理で包んで base に置く）
    func setCommitHook(_ hook: FakeSkyRecordStore.CommitHook?) {
        switch flaw {
        case .hookAfterApplying, .skipsApplyingAfterHook:
            lock.withLock { commitHook = hook }
        case .numbersOnlyApplied:
            guard let hook else {
                base.setCommitHook(nil)
                return
            }
            let store = base
            store.setCommitHook { batch, _ in
                await hook(batch, store.commits.count + 1)
            }
        default:
            base.setCommitHook(hook)
        }
    }

    /// 置き場の有無を自分で持つ壊し方のときに、読んだ・書いたことを残す（読んでもできない壊し方では、読みを残さない）
    private func noteOpened(byReading: Bool) {
        guard !(byReading && flaw == .readsDoNotCreateStore) else { return }
        lock.withLock { ownExists = true }
    }

    func loadState() async throws -> SkyAlbumStoreState {
        noteOpened(byReading: true)
        return try await base.loadState()
    }

    func records(_ filter: SkyRecordFilter) async throws -> [SkyPhotoRecord] {
        noteOpened(byReading: true)
        let records = try await base.records(filter)
        return flaw == .unsortedRecords ? Array(records.reversed()) : records
    }

    func counts(omitting unreachable: Set<SkyPhotoID>) async throws -> SkyRecordCounts {
        noteOpened(byReading: true)
        if flaw == .countsDropOmission {
            return try await base.counts(omitting: [])
        }
        if flaw == .zeroReasonKeys {
            var counts = try await base.counts(omitting: unreachable)
            for reason in SkyPendingReason.allCases where counts.pending[reason] == nil {
                counts.pending[reason] = 0
            }
            return counts
        }
        guard flaw == .staleCounts else {
            return try await base.counts(omitting: unreachable)
        }
        if let remembered = lock.withLock({ rememberedCounts }) {
            return remembered
        }
        let counts = try await base.counts(omitting: unreachable)
        lock.withLock { rememberedCounts = counts }
        return counts
    }

    func commit(_ batch: SkyRecordBatch) async throws {
        noteOpened(byReading: false)
        switch flaw {
        case .earlierUpsertWins:
            try await base.commit(SkyRecordBatch(upserts: batch.upserts.reversed(), removals: batch.removals, state: batch.state))
        case .upsertBeatsRemoval:
            let removals = batch.removals.subtracting(batch.upserts.map(\.id))
            try await base.commit(SkyRecordBatch(upserts: batch.upserts, removals: removals, state: batch.state))
        case .nilStateResets:
            try await base.commit(SkyRecordBatch(upserts: batch.upserts, removals: batch.removals, state: batch.state ?? .initial))
        case .appliesBeforeThrowing:
            guard let error = base.errors.commit else {
                try await base.commit(batch)
                return
            }
            base.errors.commit = nil
            try await base.commit(batch)
            base.errors.commit = error
            throw error
        case .hookAfterApplying:
            // base の commit で当ててから（投げたときも）処理を呼ぶ。何回目かは base が数えた回数を使う
            let outcome: Result<Void, any Error>
            do {
                try await base.commit(batch)
                outcome = .success(())
            } catch {
                outcome = .failure(error)
            }
            if let hook = lock.withLock({ commitHook }) {
                await hook(batch, base.commitAttempts)
            }
            try outcome.get()
        case .skipsApplyingAfterHook:
            // 回数を自分で数えて処理を呼び、決めたエラーなら投げる。通るときは当てずに返る
            let (attemptNumber, hook) = lock.withLock { () -> (Int, FakeSkyRecordStore.CommitHook?) in
                ownAttempts += 1
                return (ownAttempts, commitHook)
            }
            if let hook {
                await hook(batch, attemptNumber)
            }
            if let error = base.errors.commit {
                throw error
            }
        case .swallowsCommitError:
            do {
                try await base.commit(batch)
            } catch {
                // 決めたエラーを投げずに返る（base は投げるときに何も当てていない）
            }
        case .unsortedRecords, .eraseKeepsState, .staleCounts, .zeroReasonKeys, .eraseKeepsRecords, .numbersOnlyApplied,
             .readsDoNotCreateStore, .eraseKeepsStore, .existsCheckOpens, .countsDropOmission:
            try await base.commit(batch)
        }
    }

    func eraseAll() async throws {
        if flaw == .eraseKeepsRecords {
            // 状態の行だけ初期値に戻し、写真の記録は残す
            try await base.commit(SkyRecordBatch(state: .initial))
            return
        }
        guard flaw == .eraseKeepsState else {
            try await base.eraseAll()
            // 置き場の有無を自分で持つ壊し方のとき（消しても残す壊し方では戻さない）
            if flaw != .eraseKeepsStore {
                lock.withLock { ownExists = false }
            }
            return
        }
        let ids = try await base.records(.all).map(\.id)
        try await base.commit(SkyRecordBatch(removals: Set(ids)))
    }

    func storageBytes() async -> Int64 {
        await base.storageBytes()
    }

    func storeExists() async -> Bool {
        switch flaw {
        case .readsDoNotCreateStore, .eraseKeepsStore:
            return lock.withLock { ownExists }
        case .existsCheckOpens:
            // 見る前に読んでしまう（読みが置き場を作る）
            _ = try? await base.loadState()
            return await base.storeExists()
        default:
            return await base.storeExists()
        }
    }
}

/// 1 か所だけ壊した許可の口（タスク14.2）。許可を求めたときに呼ぶ処理を自分で持ち、許可の状態は偽物の写真ライブラリ（base）で変える
private final class FlawedPermission: SkyLibraryPermissionProviding, @unchecked Sendable {
    enum Flaw {
        /// 許可の状態を変える前に処理を呼ぶ
        case hookBeforeChange
        /// 処理を呼ばない
        case skipsHook
    }

    private let base: FakeSkyLibrary
    private let flaw: Flaw
    private let lock = NSLock()
    private var hook: FakeSkyLibrary.RequestHook?

    init(base: FakeSkyLibrary, flaw: Flaw) {
        self.base = base
        self.flaw = flaw
    }

    func setRequestHook(_ hook: FakeSkyLibrary.RequestHook?) {
        lock.withLock { self.hook = hook }
    }

    func currentStatus() -> SkyLibraryAuthorization {
        base.currentStatus()
    }

    func requestFullAccess() async -> SkyLibraryAuthorization {
        switch flaw {
        case .hookBeforeChange:
            let installed = lock.withLock { self.hook }
            if let installed {
                await installed()
            }
            return await base.requestFullAccess()
        case .skipsHook:
            return await base.requestFullAccess()
        }
    }
}

/// 1 か所だけ壊した写真ライブラリ。壊していない所は偽物の写真ライブラリ（base）へそのまま渡す
private final class FlawedLibrary: SkyAlbumAccessing, SkyPhotoChangeHistoryReading, SkyPhotoLibraryReading, @unchecked Sendable {
    enum Flaw {
        /// 今もある写真とアルバムの読みで、許可のエラーを空の集合・nil に直す
        case softensPermission
        /// 許可が足りなくても加える
        case writesWithoutPermission
        /// 無い写真を含むとき、ある写真だけを加えてから失敗を返す
        case partialAdd
        /// 空の加えるでも書いて印を進める
        case writesOnEmptyAdd
        /// 無い写真を含む外すを失敗にする
        case refusesMissingRemoval
        /// 作ったときの写真の並びで「今もある」を答える
        case staleExistingIDs
        /// 最初に読んだアルバムの中身を覚えて返す
        case staleAlbum
        /// 縮小版を許さなくても縮小版を返す
        case servesDegradedWhenRefused
        /// 取り出した後で、取り出しの前の処理を呼ぶ
        case hookAfterFetch
        /// 非表示の写真を、今もある写真から落とす（タスク15.7）
        case dropsHiddenFromExisting
        /// スキャンの範囲に、非表示の写真も出す（タスク15.7）
        case scansHidden
        /// 印から後の変更で、書き込みの窓を渡さない（タスク 19.1）
        case historyIgnoresSelfWrites
        /// 印から後の変更から、消えた写真を落とす（タスク 19.1）
        case historyDropsDeleted
        /// 知らない印・まだ来ていない印でも、空の差分を返す（読めない設定のときは投げる・タスク 19.1）
        case historyToleratesUnknownToken
        /// 印から後の変更で、許可のエラーを空の差分に直す（タスク 19.1）
        case historySoftensPermission
    }

    private let flaw: Flaw
    private let base: FakeSkyLibrary
    private let initialPhotos: Set<SkyPhotoID>
    private let lock = NSLock()
    private var cachedAlbums: [SkyAlbumID: SkyAlbumSnapshot] = [:]
    private var hook: FakeSkyLibrary.ImageFetchHook?
    private var fetchCount = 0

    init(flaw: Flaw, base: FakeSkyLibrary) {
        self.flaw = flaw
        self.base = base
        initialPhotos = Set(base.photos)
    }

    /// 取り出しの前の処理を付ける（取り出した後で呼ぶ壊し方のときだけ、自分で持つ）
    func installHook(_ hook: FakeSkyLibrary.ImageFetchHook?) {
        if flaw == .hookAfterFetch {
            lock.withLock { self.hook = hook }
        } else {
            base.setImageFetchHook(hook)
        }
    }

    func scanTargets(scope: SkyScanScope) async throws -> [SkyPhotoID] {
        let targets = try await base.scanTargets(scope: scope)
        guard flaw == .scansHidden else {
            return targets
        }
        // 非表示の写真を後ろに足す（識別子の順にして、並びを決める）
        return targets + base.hiddenPhotos.sorted { $0.rawValue < $1.rawValue }
    }

    func existingIDs(among ids: Set<SkyPhotoID>) async throws -> Set<SkyPhotoID> {
        switch flaw {
        case .dropsHiddenFromExisting:
            return try await base.existingIDs(among: ids).intersection(base.photos)
        case .softensPermission:
            do {
                return try await base.existingIDs(among: ids)
            } catch SkyAlbumError.permissionInsufficient {
                return []
            }
        case .staleExistingIDs:
            _ = try await base.existingIDs(among: ids)
            return ids.intersection(initialPhotos)
        default:
            return try await base.existingIDs(among: ids)
        }
    }

    /// 編集日時は壊さず、そのまま渡す（タスク21.5）
    func modificationDates(of ids: Set<SkyPhotoID>) async throws -> [SkyPhotoID: Date] {
        try await base.modificationDates(of: ids)
    }

    func classificationImage(for id: SkyPhotoID, longSide: Int, acceptsDegraded: Bool) async -> SkyImageFetchOutcome {
        switch flaw {
        case .servesDegradedWhenRefused:
            return await base.classificationImage(for: id, longSide: longSide, acceptsDegraded: true)
        case .hookAfterFetch:
            let outcome = await base.classificationImage(for: id, longSide: longSide, acceptsDegraded: acceptsDegraded)
            let (number, hook) = lock.withLock { () -> (Int, FakeSkyLibrary.ImageFetchHook?) in
                fetchCount += 1
                return (fetchCount, self.hook)
            }
            if let hook {
                await hook(id, number)
            }
            return outcome
        default:
            return await base.classificationImage(for: id, longSide: longSide, acceptsDegraded: acceptsDegraded)
        }
    }

    func thumbnail(for id: SkyPhotoID, pixelSize: CGSize) async -> UIImage? {
        await base.thumbnail(for: id, pixelSize: pixelSize)
    }

    func currentToken() async throws -> SkyChangeToken {
        try await base.currentToken()
    }

    func changes(since token: SkyChangeToken, selfWrites: [SkySelfWriteWindow]) async throws -> SkyLibraryChanges {
        // 何も変わっていない差分（空の差分を返す壊し方で使う）
        let empty = SkyLibraryChanges(
            inserted: [], updated: [], deleted: [], changedAlbums: [], updatedInsideSelfWrites: [], latestToken: token
        )
        switch flaw {
        case .historyIgnoresSelfWrites:
            return try await base.changes(since: token, selfWrites: [])
        case .historyDropsDeleted:
            let read = try await base.changes(since: token, selfWrites: selfWrites)
            return SkyLibraryChanges(
                inserted: read.inserted, updated: read.updated, deleted: [], changedAlbums: read.changedAlbums,
                updatedInsideSelfWrites: read.updatedInsideSelfWrites, latestToken: read.latestToken
            )
        case .historyToleratesUnknownToken:
            do {
                return try await base.changes(since: token, selfWrites: selfWrites)
            } catch SkyAlbumError.historyUnavailable where !base.failures.historyUnavailable {
                return empty
            }
        case .historySoftensPermission:
            do {
                return try await base.changes(since: token, selfWrites: selfWrites)
            } catch SkyAlbumError.permissionInsufficient {
                return empty
            }
        default:
            return try await base.changes(since: token, selfWrites: selfWrites)
        }
    }

    func album(id: SkyAlbumID) async throws -> SkyAlbumSnapshot? {
        switch flaw {
        case .softensPermission:
            do {
                return try await base.album(id: id)
            } catch SkyAlbumError.permissionInsufficient {
                return nil
            }
        case .staleAlbum:
            if let cached = lock.withLock({ cachedAlbums[id] }) {
                return cached
            }
            let snapshot = try await base.album(id: id)
            if let snapshot {
                lock.withLock { cachedAlbums[id] = snapshot }
            }
            return snapshot
        default:
            return try await base.album(id: id)
        }
    }

    func albums(titled title: String) async throws -> [SkyAlbumSummary] {
        try await base.albums(titled: title)
    }

    func createAlbum(titled title: String) async throws -> SkyAlbumID {
        try await base.createAlbum(titled: title)
    }

    func add(_ ids: [SkyPhotoID], to album: SkyAlbumID) async throws -> SkySelfWriteWindow {
        switch flaw {
        case .writesWithoutPermission:
            do {
                return try await base.add(ids, to: album)
            } catch SkyAlbumError.permissionInsufficient {
                let saved = base.authorization
                base.authorization = .authorized
                defer { base.authorization = saved }
                return try await base.add(ids, to: album)
            }
        case .partialAdd:
            do {
                return try await base.add(ids, to: album)
            } catch SkyAlbumError.addFailed(.other) {
                let existing = try await base.existingIDs(among: Set(ids))
                _ = try await base.add(ids.filter { existing.contains($0) }, to: album)
                throw SkyAlbumError.addFailed(.other)
            }
        case .writesOnEmptyAdd where ids.isEmpty:
            let before = base.token
            // 中身は変えずに印だけ進める（書いたことにする）
            base.putPhotos([], into: album)
            return SkySelfWriteWindow(before: before, after: base.token, ids: [])
        default:
            return try await base.add(ids, to: album)
        }
    }

    func remove(_ ids: [SkyPhotoID], from album: SkyAlbumID) async throws -> SkySelfWriteWindow {
        if flaw == .refusesMissingRemoval {
            let existing = try await base.existingIDs(among: Set(ids))
            guard existing.count == Set(ids).count else {
                throw SkyAlbumError.removeFailed(.other)
            }
        }
        return try await base.remove(ids, from: album)
    }
}

/// 呼ばれた順に結果を返す判定（写真の識別子の順に並べた結果を、1 回目から順に返す。尽きたら base に任せる）
private final class FlawedClassifier: SkyPhotoClassifying, @unchecked Sendable {
    private let base: any SkyPhotoClassifying
    private let answers: [SkyClassification]
    private let lock = NSLock()
    private var calls = 0

    init(base: any SkyPhotoClassifying, results: [SkyPhotoID: SkyClassification]) {
        self.base = base
        answers = results.sorted { $0.key.rawValue < $1.key.rawValue }.map(\.value)
    }

    var version: SkyClassifierVersion {
        base.version
    }

    var inputLongSide: Int {
        base.inputLongSide
    }

    func classify(_ image: SkyClassificationImage) async throws -> SkyClassification {
        let index = lock.withLock { () -> Int in
            calls += 1
            return calls - 1
        }
        if index < answers.count {
            return answers[index]
        }
        return try await base.classify(image)
    }
}

/// 1 か所だけ壊した端末の状態。壊していない所は偽物の端末の状態（base）へそのまま渡す
private final class FlawedConditions: ConditionsUnderTest, @unchecked Sendable {
    enum Flaw {
        /// 知らせを流しても、温度と低電力の今の値を変えない
        case valuesNotSynced
        /// 2 つ目からの流れには何も流さない
        case secondStreamSilent
        /// 止めた流れも、読まれている流れに数え続ける
        case keepsStoppedStreams
    }

    private let flaw: Flaw
    private let base = FakeSkyDeviceConditions()
    private let lock = NSLock()
    private var calls = 0
    /// 何も流さない流れの続きの口（持っておく＝流れが終わらない）
    private var silentContinuations: [AsyncStream<SkyDeviceConditionEvent>.Continuation] = []

    init(_ flaw: Flaw) {
        self.flaw = flaw
    }

    var thermal: SkyThermalLevel {
        flaw == .valuesNotSynced ? .normal : base.thermal
    }

    var isLowPowerMode: Bool {
        flaw == .valuesNotSynced ? false : base.isLowPowerMode
    }

    var activeStreamCount: Int {
        flaw == .keepsStoppedStreams ? base.streamsMade : base.activeStreamCount
    }

    func events() -> AsyncStream<SkyDeviceConditionEvent> {
        let number = lock.withLock { () -> Int in
            calls += 1
            return calls
        }
        guard flaw == .secondStreamSilent, number >= 2 else {
            return base.events()
        }
        return AsyncStream { continuation in
            self.lock.withLock { self.silentContinuations.append(continuation) }
        }
    }

    func send(_ event: SkyDeviceConditionEvent) {
        base.send(event)
    }
}
