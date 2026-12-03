//
//  SkyAlbumCoordinatorPositiveControlTests.swift ⭐️
//  SoramoyouTests
//
//  空写真の自動アルバムの係の陽性対照（Kiro sky-photo-auto-album タスク14.1 の状態と ON・OFF、
//  タスク14.2 の許可を求める流れと復帰・要件16.11）
//
//  - 係を 1 か所だけ壊した作り（FlawedCoordinator）を、本物と同じ台本（SkyAlbumCoordinatorTests の SkyAlbumCoordinatorScript）に流す。
//    タスク14.1 の壊した作り（1〜14）は E1〜E16 の場面だけに、タスク14.2 の壊した作り（G1〜G17）は全部の場面（E・A・Q）に流す
//  - 決め方と数え方は、1 か所だけ壊した関数を、本物と同じ表（SkyAlbumCoordinatorTables）に流す
//  - 見つけた破れが、壊した所の分とぴったり同じで、本物の確かめ（破れが空）が XCTExpectFailure の中で赤になることを見る
//    （SkyRuleTable.assertFlawCaught）。期待の破れ（赤のマス）は、流す前に、壊した係の流れを場面ごとにたどって手で決めた
//  - 壊した作りはこのファイルの中だけに置く（出荷版に切り替えの旗を置かない）。壊していない所は本物の係と同じ流れで、
//    決め方は本物の SkyAlbumStateStep.decide を使う（壊した作り 5・12 だけが、決める前に入力を変える）
//  - 赤の無いマス（E の 67 マス中 16）：E1 の記録・呼び出し・計測／E3 の呼び出し／E4 の呼び出し／E8 の呼び出し／
//    E10 の状態・呼び出し／E11 の状態・記録・呼び出し／E12 の状態／E13 の呼び出し／E14 の呼び出し／E15 の呼び出し／E16 の計測
//  - 赤の無いマス（A・Q の 72 マス中 23）：A1 の状態・呼び出し・計測／A2〜A3 の呼び出し／A4 の記録・呼び出し／A5 の呼び出し／
//    A6 の状態・呼び出し／A7 の状態・呼び出し・計測／A8 の呼び出し／A10 の呼び出し／Q4 の状態／Q5 の状態・記録／
//    Q6 の状態・記録・計測／Q8 の状態・記録
//  - 赤の無いマスは、どれも「書かない・呼ばない・送らない」か表示の確かめで、ここを変える作りを置いていない
//    （陽性対照が無いので、検証済みとは言わない）
//  - 決め方の表（15 行）と件数の表（12 行）は、どの行にも、赤になる壊した作りが 1 つ以上ある（D1〜D8・T1〜T9）。
//    ただし件数の表の「記録なし」と「1 件以上の理由だけを入れる」は、表の全部の行を赤にする作り（T8）でしか赤にならない
//  - タスク14.3 の壊した作り（S1〜S27）は S 場面（SkyAlbumCoordinatorScanTests の S1〜S26）だけに、L1〜L3 は低電力の表だけに流す
//    （場面をまたいだ赤のたどりはしない。14.1・14.2 の作りは S 場面に流さない）。壊していない所は本物と同じスキャンの流れ
//  - S 場面の赤の無いマス（132 マス中 18）：S1 の計測／S2 の計測／S3 の状態／S4 の状態・記録・計測・最後の回／
//    S5 の状態・記録・呼び出し・最後の回／S12 の状態・最後の回／S16 の状態／S21 の計測／S25 の状態／S26 の状態・計測
//    （どれも、ほかの場面で同じ決め事が赤になるか、表示を変える作りを置いていない所。陽性対照が無いので、検証済みとは言わない）
//  - 低電力の表（8 行）で赤になる行は 5 つ（L1〜L3）。「新しい写真・低電力でない」「差分・低電力」「差分・低電力でない」は赤にならない
//

import Foundation
@testable import Soramoyou
import UIKit
import XCTest

final class SkyAlbumCoordinatorPositiveControlTests: XCTestCase {
    // MARK: - 道具

    private typealias Item = SkyAlbumCoordinatorItem

    /// タスク14.1 の壊した係（1〜14）を、タスク14.1 の場面（E1〜E16）に流した破れ
    @MainActor
    private static func problems(_ flaw: FlawedCoordinator.Flaw) async -> [String] {
        await SkyAlbumCoordinatorScript.problems(SkyAlbumCoordinatorScript.taskOneScenes, FlawedCoordinator.maker(flaw))
    }

    /// タスク14.2 の壊した係（G1〜G16）を、全部の場面（E・A・Q）に流した破れ
    @MainActor
    private static func problemsOnAllScenes(_ flaw: FlawedCoordinator.Flaw) async -> [String] {
        await SkyAlbumCoordinatorScript.problems(SkyAlbumCoordinatorScript.allScenes, FlawedCoordinator.maker(flaw))
    }

    /// 赤のマス（場面の番号と項目）を、流し手の破れの文の形にし、場面の順・項目の順に並べる
    ///
    /// 台本に無い番号を書いたら、その番号の文を足す（期待と合わなくなり、陽性対照が赤のまま見つかる）
    private static func broken(_ marks: (String, [Item])...) -> [String] {
        let scenes = SkyAlbumCoordinatorScript.allScenes
        var lines: [String] = []
        for scene in scenes {
            let items = marks.filter { $0.0 == scene.code }.flatMap(\.1)
            for item in Item.allCases where items.contains(item) {
                lines.append(SkyAlbumCoordinatorScript.line(scene, item))
            }
        }
        for (code, _) in marks where !scenes.contains(where: { $0.code == code }) {
            lines.append("台本に無い場面：\(code)")
        }
        return lines
    }

    // MARK: - OFF とスキャン

    /// 陽性対照 1（タスク14.1 の指定・要件3.6）：OFF にしてもスキャンを止めない作りでは赤になる
    func testPositiveControl01KeepsScanningOnOffFails() async {
        let problems = await Self.problems(.keepsScanningOnOff)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("E9", [.record, .calls, .scan]), ("E12", [.record, .calls, .scan]), ("E16", [.record, .calls, .scan])
            ),
            "OFF でもスキャンを続ける作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 9（要件3.6）：OFF の保存に成功したときだけスキャンを止める作りでは赤になる
    func testPositiveControl09StopsScanOnlyAfterSaveFails() async {
        let problems = await Self.problems(.stopsScanOnlyAfterSave)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("E12", [.record, .calls, .scan]), ("E16", [.record, .calls, .scan])),
            "保存できたときだけ止める作りでは確かめが失敗するはず"
        )
    }

    // MARK: - OFF で消さない（要件3.7）

    /// 陽性対照 2（要件3.7）：OFF の後に記録を消す作りでは赤になる
    /// （E15 は、タスク14.2 で OFF の後の行に基準が残るようになったので赤になる）
    func testPositiveControl02ErasesOnOffFails() async {
        let problems = await Self.problems(.erasesOnOff)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("E8", [.record]), ("E9", [.record]), ("E15", [.record])),
            "OFF で記録を消す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 3（要件3.7）：OFF で状態の行を初期値に戻して書く作り（アルバムの ID・印・窓・初回スキャン済み・基準が消える）では赤になる
    /// （E15 は、タスク14.2 で OFF の後の行に基準が残るようになったので赤になる）
    func testPositiveControl03WritesInitialOnOffFails() async {
        let problems = await Self.problems(.writesInitialOnOff)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("E8", [.record]), ("E9", [.record]), ("E15", [.record])),
            "OFF で初期値に戻して書く作りでは確かめが失敗するはず"
        )
    }

    // MARK: - ON（要件3.5・4.4・10.14）

    /// 陽性対照 4（要件3.5・4.4）：ON にしたら、全写真でなければ許可を求める作りでは赤になる
    func testPositiveControl04RequestsPermissionOnEnableFails() async {
        let problems = await Self.problems(.requestsPermissionOnEnable)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("E2", [.state, .calls]), ("E5", [.calls]), ("E6", [.calls]), ("E7", [.calls])),
            "ON で許可を求める作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 5（要件10.14）：初回スキャン済みの印を見ずに件数を読む作りでは赤になる
    func testPositiveControl05IgnoresInitialScanFails() async {
        let problems = await Self.problems(.ignoresInitialScan)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("E3", [.state])),
            "初回スキャン済みの印を見ない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 11（要件3.7 の戻り）：ON で状態の行を初期値に ON だけ立てて書く作りでは赤になる
    func testPositiveControl11WritesInitialOnEnableFails() async {
        let problems = await Self.problems(.writesInitialOnEnable)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("E4", [.state, .record]), ("E14", [.state, .record])),
            "ON で初期値に ON だけ立てて書く作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 計測（sky_album_enabled_changed）

    /// 陽性対照 6（利用者の決定）：保存に失敗しても計測を送る作りでは赤になる
    func testPositiveControl06LogsOnSaveFailureFails() async {
        let problems = await Self.problems(.logsOnSaveFailure)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("E11", [.events]), ("E12", [.events])),
            "保存に失敗しても計測を送る作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 7（利用者の決定）：同じ値でも保存して計測を送る作りでは赤になる
    func testPositiveControl07SavesSameValueFails() async {
        let problems = await Self.problems(.savesSameValue)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("E10", [.record, .events])),
            "同じ値でも保存して送る作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 13（タスク14.1 の指定）：計測を送らない作りでは赤になる
    func testPositiveControl13NeverLogsFails() async {
        let problems = await Self.problems(.neverLogs)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("E2", [.events]), ("E3", [.events]), ("E4", [.events]), ("E5", [.events]), ("E6", [.events]),
                ("E7", [.events]), ("E8", [.events]), ("E9", [.events]), ("E14", [.events]), ("E15", [.events])
            ),
            "計測を送らない作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 操作の順・読めない記録・既定・表示

    /// 陽性対照 8（Claudeが決めた）：操作を順に流さない作りでは赤になる
    func testPositiveControl08RunsOperationsConcurrentlyFails() async {
        let problems = await Self.problems(.runsOperationsConcurrently)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("E15", [.state, .record, .events])),
            "操作を順に流さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 10（P9）：読めない記録を初期値として扱う作りでは赤になる（ON では読めない記録を上書きする）
    func testPositiveControl10TreatsUnreadableAsInitialFails() async {
        let problems = await Self.problems(.treatsUnreadableAsInitial)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("E13", [.state, .record, .events]), ("E16", [.state])),
            "読めない記録を初期値として扱う作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 12（要件3.2）：読み直しで、記録が無い端末を ON として扱う作りでは赤になる
    func testPositiveControl12ReloadTreatsInitialAsOnFails() async {
        let problems = await Self.problems(.reloadTreatsInitialAsOn)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("E1", [.state])),
            "記録が無い端末を ON として扱う作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 14：保存できた後に表示を決め直さない作りでは赤になる
    func testPositiveControl14KeepsStateAfterSaveFails() async {
        let problems = await Self.problems(.keepsStateAfterSave)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("E2", [.state]), ("E3", [.state]), ("E4", [.state]), ("E5", [.state]), ("E6", [.state]),
                ("E7", [.state]), ("E8", [.state]), ("E9", [.state]), ("E14", [.state])
            ),
            "保存の後に表示を決め直さない作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 復帰（タスク14.2・要件4.4・4.11）

    /// 陽性対照 G1（タスク14.2 の指定・要件4.4）：復帰で許可を求める作りでは赤になる
    func testPositiveControlG01RequestsOnBecameActiveFails() async {
        let problems = await Self.problemsOnAllScenes(.requestsOnBecameActive)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("A9", [.state, .record, .calls, .events])),
            "復帰で許可を求める作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 G2（利用者の決定：起動をまたいで比べる）：係が覚えた値と比べて送るかを決める作りでは赤になる
    func testPositiveControlG02ComparesWithMemoryFails() async {
        let problems = await Self.problemsOnAllScenes(.comparesWithMemory)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("A3", [.events]), ("A5", [.events]), ("A10", [.events])),
            "係が覚えた値と比べる作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 G3：基準と今が同じでも送る作りでは赤になる
    func testPositiveControlG03LogsWithoutChangeFails() async {
        let problems = await Self.problemsOnAllScenes(.logsWithoutChange)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("A4", [.events]), ("A9", [.events]), ("Q3", [.events]), ("Q7", [.events])),
            "変わらなくても送る作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 G4（利用者の決定：ON の間だけ比べる）：OFF の間も比べて書いて送る作りでは赤になる
    func testPositiveControlG04ComparesWhileOffFails() async {
        let problems = await Self.problemsOnAllScenes(.comparesWhileOff)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("A6", [.record, .events])),
            "OFF の間も比べる作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 G5（P9）：復帰で、読めない記録を初期値と基準で上書きする作りでは赤になる
    func testPositiveControlG05WritesOverUnreadableFails() async {
        let problems = await Self.problemsOnAllScenes(.writesOverUnreadable)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("A7", [.record])),
            "読めない記録を上書きする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 G6（Claudeが決めた：基準が無ければ書くだけ）：基準が無くても送る作りでは赤になる
    func testPositiveControlG06LogsWithoutBaselineFails() async {
        let problems = await Self.problemsOnAllScenes(.logsWithoutBaseline)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("A2", [.events])),
            "基準が無くても送る作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 G10（要件4.11）：復帰で表示を今に合わせない作りでは赤になる
    func testPositiveControlG10KeepsStateOnBecameActiveFails() async {
        let problems = await Self.problemsOnAllScenes(.keepsStateOnBecameActive)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("A2", [.state]), ("A3", [.state]), ("A4", [.state]), ("A5", [.state]), ("A8", [.state]),
                ("A9", [.state]), ("A10", [.state]), ("Q7", [.state])
            ),
            "復帰で表示を合わせない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 G11（利用者の決定：置き場が無ければ開かない）：置き場が無くても開く作りでは赤になる
    func testPositiveControlG11OpensWithoutStoreFails() async {
        let problems = await Self.problemsOnAllScenes(.opensWithoutStore)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("A1", [.record])),
            "置き場が無くても開く作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 G12（Claudeが決めた：保存できたときだけ送る）：基準の保存に失敗しても送る作りでは赤になる
    func testPositiveControlG12LogsOnBaselineSaveFailureFails() async {
        let problems = await Self.problemsOnAllScenes(.logsOnBaselineSaveFailure)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("A8", [.events])),
            "保存に失敗しても送る作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 G14（Claudeが決めた：基準の保存の失敗では表示を今の許可に合わせる）：storeUnavailable にする作りでは赤になる
    func testPositiveControlG14UnavailableOnBaselineSaveFailureFails() async {
        let problems = await Self.problemsOnAllScenes(.unavailableOnBaselineSaveFailure)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("A8", [.state])),
            "基準の保存の失敗で storeUnavailable にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 G16：復帰で基準を書かない作りでは赤になる
    func testPositiveControlG16SkipsBaselineOnBecameActiveFails() async {
        let problems = await Self.problemsOnAllScenes(.skipsBaselineOnBecameActive)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("A2", [.record]), ("A3", [.record]), ("A5", [.record]), ("A8", [.record, .events]), ("A10", [.record])
            ),
            "復帰で基準を書かない作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 説明の「続ける」と ON の基準（タスク14.2・要件4.1〜4.3・4.10）

    /// 陽性対照 G7（Claudeが決めた：求める操作も同じ列に通す）：「続ける」を列に並べない作りでは赤になる
    func testPositiveControlG07RequestBypassesQueueFails() async {
        let problems = await Self.problemsOnAllScenes(.requestBypassesQueue)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("Q3", [.record, .events])),
            "求める操作を列に並べない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 G8（要件4.1〜4.3・4.10）：ON・未決定かを見ずに求める作りでは赤になる
    func testPositiveControlG08RequestsRegardlessFails() async {
        let problems = await Self.problemsOnAllScenes(.requestsRegardless)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("Q4", [.record, .calls, .events]), ("Q5", [.calls, .events]), ("Q8", [.calls, .events])),
            "ON・未決定かを見ずに求める作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 G9（利用者が選んだ「ON の間だけ」の説明：ON にした保存で基準を今の値に合わせる）：ON の保存で基準を書かない作りでは赤になる
    func testPositiveControlG09SkipsBaselineOnEnableFails() async {
        let problems = await Self.problemsOnAllScenes(.skipsBaselineOnEnable)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("E2", [.record]), ("E3", [.record]), ("E4", [.record]), ("E5", [.record]), ("E6", [.record]),
                ("E7", [.record]), ("E14", [.record]), ("E15", [.record]), ("A10", [.record, .events])
            ),
            "ON の保存で基準を書かない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 G13（Claudeが決めた：求めた後は基準を書く）：求めた後に基準を書かない作りでは赤になる
    func testPositiveControlG13SkipsBaselineAfterRequestFails() async {
        let problems = await Self.problemsOnAllScenes(.skipsBaselineAfterRequest)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("Q1", [.record]), ("Q2", [.record]), ("Q3", [.events]), ("Q7", [.events])),
            "求めた後に基準を書かない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 G17（要件4.2・4.3）：「続ける」で求めない作りでは赤になる
    func testPositiveControlG17NeverRequestsFails() async {
        let problems = await Self.problemsOnAllScenes(.neverRequests)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("Q1", [.state, .record, .calls, .events]), ("Q2", [.state, .record, .calls, .events]),
                ("Q3", [.state, .record, .calls, .events]), ("Q7", [.state, .record, .calls, .events])
            ),
            "続けるで求めない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 G15（P9）：記録が読めなくても求める作りでは赤になる
    func testPositiveControlG15RequestsWhenUnreadableFails() async {
        let problems = await Self.problemsOnAllScenes(.requestsWhenUnreadable)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("Q6", [.calls])),
            "読めない記録でも求める作りでは確かめが失敗するはず"
        )
    }

    // MARK: - スキャン（タスク14.3。S 場面だけに流す）

    private typealias ScanItem = SkyAlbumCoordinatorScanItem

    /// タスク14.3 の壊した係（S1〜S27）を、S 場面に流した破れ
    @MainActor
    private static func scanProblems(_ flaw: FlawedCoordinator.Flaw) async -> [String] {
        await SkyAlbumCoordinatorScanScript.problems(SkyAlbumCoordinatorScanScript.allScenes, FlawedCoordinator.maker(flaw))
    }

    /// S 場面の赤のマスを、流し手の破れの文の形にし、場面の順・項目の順に並べる（台本に無い番号は、その番号の文を足す）
    private static func brokenScan(_ marks: (String, [ScanItem])...) -> [String] {
        let scenes = SkyAlbumCoordinatorScanScript.allScenes
        var lines: [String] = []
        for scene in scenes {
            let items = marks.filter { $0.0 == scene.code }.flatMap(\.1)
            for item in ScanItem.allCases where items.contains(item) {
                lines.append(SkyAlbumCoordinatorScanScript.line(scene, item))
            }
        }
        for (code, _) in marks where !scenes.contains(where: { $0.code == code }) {
            lines.append("台本に無い場面：\(code)")
        }
        return lines
    }

    /// 状態・記録・呼び出し・計測・最後の回の 5 つ（途中を写さない場面で、全部が赤になるとき）
    private static let allButMidway: [ScanItem] = [.state, .record, .calls, .events, .lastScan]

    /// 陽性対照 S1（要件3.2・5.1）：OFF の間も始める作りでは赤になる
    func testPositiveControlS01StartsWhileOffFails() async {
        let problems = await Self.scanProblems(.startsWhileOff)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenScan(("S3", [.record, .calls, .events, .lastScan])),
            "OFF の間も始める作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 S2：初回の前に印を書かない作りでは赤になる
    func testPositiveControlS02SkipsTokenBeforeInitialFails() async {
        let problems = await Self.scanProblems(.skipsTokenBeforeInitial)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenScan(
                ("S1", [.record, .calls]), ("S9", [.record, .calls]), ("S10", [.record, .calls]), ("S11", [.record, .calls]),
                ("S17", [.record, .calls]), ("S19", [.calls]), ("S23", [.record, .calls, .events, .lastScan])
            ),
            "初回の前に印を書かない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 S3：印を毎回読んで書き直す作りでは赤になる
    func testPositiveControlS03RewritesTokenEveryScanFails() async {
        let problems = await Self.scanProblems(.rewritesTokenEveryScan)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenScan(
                ("S2", [.record, .calls]), ("S7", [.record, .calls]), ("S8", [.record, .calls]), ("S15", [.record, .calls]),
                ("S16", [.record, .calls]), ("S18", [.state, .calls, .events, .lastScan]), ("S20", [.record, .calls]),
                ("S21", [.record, .calls]), ("S22", [.record, .calls]), ("S24", [.record, .calls]), ("S26", [.record, .calls])
            ),
            "印を毎回書き直す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 S4：初回の印を写真の並びの後に読む作りでは赤になる
    func testPositiveControlS04ReadsTokenAfterLibraryFails() async {
        let problems = await Self.scanProblems(.readsTokenAfterLibrary)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenScan(
                ("S1", [.calls]), ("S9", [.calls]), ("S10", [.calls]), ("S11", [.calls]), ("S17", [.calls]), ("S19", [.calls]),
                ("S23", [.calls])
            ),
            "印を並びの後に読む作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 S5（設計の Error Handling）：印が読めなければ始めない作りでは赤になる
    func testPositiveControlS05StopsWhenTokenUnreadableFails() async {
        let problems = await Self.scanProblems(.stopsWhenTokenUnreadable)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenScan(("S19", Self.allButMidway)),
            "印が読めなければ始めない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 S6（要件10.14）：回し終えても初回スキャン済みを書かない作りでは赤になる
    func testPositiveControlS06NeverWritesInitialCompletedFails() async {
        let problems = await Self.scanProblems(.neverWritesInitialCompleted)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenScan(
                ("S1", [.state, .record]), ("S2", [.state, .record]), ("S17", [.state, .record]), ("S19", [.state, .record]),
                ("S20", [.state, .record, .events]), ("S21", [.state, .record]), ("S24", [.state, .record]), ("S26", [.record])
            ),
            "初回スキャン済みを書かない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 S7（要件5.7）：中断・止まったでも初回スキャン済みを書く作りでは赤になる
    func testPositiveControlS07WritesInitialCompletedWhenStoppedFails() async {
        let problems = await Self.scanProblems(.writesInitialCompletedWhenStopped)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenScan(
                ("S9", [.state, .record]), ("S10", [.state, .record]), ("S11", [.state, .record]), ("S16", [.record]),
                ("S18", [.state, .record, .events]), ("S22", [.state, .record])
            ),
            "止まっても初回スキャン済みを書く作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 S8（要件5.15・10.2）：新しい写真に再スキャンの規則を使う作りでは赤になる
    func testPositiveControlS08NewPhotosUseRescanRuleFails() async {
        let problems = await Self.scanProblems(.newPhotosUseRescanRule)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenScan(("S7", Self.allButMidway)),
            "新しい写真に再スキャンの規則を使う作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 S9（D11）：背面に回っても止めない作りでは赤になる
    func testPositiveControlS09IgnoresBackgroundFails() async {
        let problems = await Self.scanProblems(.ignoresBackground)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenScan(("S10", Self.allButMidway), ("S11", Self.allButMidway), ("S13", Self.allButMidway)),
            "背面で止めない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 S10（利用者の決定）：背面で止めたスキャンを復帰で始め直す作りでは赤になる
    func testPositiveControlS10RestartsAfterBackgroundFails() async {
        let problems = await Self.scanProblems(.restartsAfterBackground)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenScan(("S11", Self.allButMidway)),
            "復帰で自動で始め直す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 S11：始める前の止める知らせを見ない（世代なし）作りでは赤になる
    func testPositiveControlS11IgnoresGenerationFails() async {
        let problems = await Self.scanProblems(.ignoresGeneration)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenScan(
                ("S12", [.record, .calls, .events]), ("S13", Self.allButMidway), ("S14", Self.allButMidway),
                ("S23", Self.allButMidway)
            ),
            "世代を見ない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 S12：2 回目の startScan も並べる作りでは赤になる
    func testPositiveControlS12QueuesSecondStartFails() async {
        let problems = await Self.scanProblems(.queuesSecondStart)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenScan(("S15", [.calls, .events, .lastScan])),
            "2 回目も並べる作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 S13：始めたときに scanning を出さない作りでは赤になる
    func testPositiveControlS13SkipsInitialScanningFails() async {
        let problems = await Self.scanProblems(.skipsInitialScanning)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenScan(("S1", [.midway])),
            "始めたときに scanning を出さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 S14（要件5.3）：流れの値を表示に写さない作りでは赤になる
    func testPositiveControlS14IgnoresStreamValuesFails() async {
        let problems = await Self.scanProblems(.ignoresStreamValues)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenScan(("S21", [.midway])),
            "流れの値を写さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 S15：スキャンを列に通さない作りでは赤になる（復帰の確かめ直しがスキャンの途中に割り込む）
    func testPositiveControlS15BypassesQueueFails() async {
        let problems = await Self.scanProblems(.bypassesQueue)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenScan(("S17", [.record, .events])),
            "スキャンを列に通さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 S16（要件15）：ms_per_photo を判定と未処理の合計で割る作りでは赤になる
    func testPositiveControlS16DividesByAllPhotosFails() async {
        let problems = await Self.scanProblems(.dividesByAllPhotos)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenScan(
                ("S7", [.events]), ("S9", [.events]), ("S10", [.events]), ("S11", [.events]), ("S16", [.events])
            ),
            "未処理も入れて割る作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 S17（要件15）：止まったのに completed で送る作りでは赤になる
    func testPositiveControlS17ReportsStopAsCompletedFails() async {
        let problems = await Self.scanProblems(.reportsStopAsCompleted)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenScan(
                ("S9", [.events]), ("S10", [.events]), ("S11", [.events]), ("S16", [.events]), ("S18", [.events]),
                ("S22", [.events])
            ),
            "止まっても completed で送る作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 S18（利用者の決定・要件15）：本機能のエラーで止まっても sky_album_error を送らない作りでは赤になる
    func testPositiveControlS18NeverSendsScanErrorFails() async {
        let problems = await Self.scanProblems(.neverSendsScanError)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenScan(("S16", [.events]), ("S18", [.events])),
            "止まったエラーを送らない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 S19（要件10.14・10.2・10.3）：種類を見ない作りでは赤になる
    func testPositiveControlS19IgnoresKindFails() async {
        let problems = await Self.scanProblems(.ignoresKind)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenScan(("S6", Self.allButMidway), ("S25", [.record, .calls, .events, .lastScan])),
            "種類を見ない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 S20：走り終えた回を最後の回に残さない作りでは赤になる
    func testPositiveControlS20ClearsLastScanFails() async {
        let problems = await Self.scanProblems(.clearsLastScan)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenScan(
                ("S1", [.lastScan]), ("S2", [.lastScan]), ("S7", [.lastScan]), ("S8", [.lastScan]), ("S9", [.lastScan]),
                ("S10", [.lastScan]), ("S11", [.lastScan]), ("S15", [.lastScan]), ("S16", [.lastScan]), ("S17", [.lastScan]),
                ("S18", [.lastScan]), ("S19", [.lastScan]), ("S20", [.lastScan]), ("S21", [.lastScan]), ("S22", [.lastScan]),
                ("S24", [.lastScan])
            ),
            "最後の回を残さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 S21（要件10.6）：再スキャンに初回の規則を使う作りでは赤になる
    func testPositiveControlS21RescanUsesInitialRuleFails() async {
        let problems = await Self.scanProblems(.rescanUsesInitialRule)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenScan(("S8", Self.allButMidway), ("S15", Self.allButMidway)),
            "再スキャンに初回の規則を使う作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 S22：世代を列の頭でしか見ない作りでは赤になる（準備の途中の止める知らせを拾わない）
    func testPositiveControlS22ChecksGenerationOnlyAtHeadFails() async {
        let problems = await Self.scanProblems(.checksGenerationOnlyAtHead)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenScan(("S23", Self.allButMidway)),
            "世代を頭でしか見ない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 S23（要件5.11）：列の操作の Task をそのまま返す作りでは赤になる（取り消しでスキャンが止まる）
    func testPositiveControlS23ReturnsQueueTaskFails() async {
        let problems = await Self.scanProblems(.returnsQueueTask)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenScan(("S24", Self.allButMidway)),
            "列の操作の Task を返す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 S24（要件15）：何も流さずに閉じたら終わったを送らない作りでは赤になる
    func testPositiveControlS24SkipsFinishedOnEmptyStreamFails() async {
        let problems = await Self.scanProblems(.skipsFinishedOnEmptyStream)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenScan(("S22", [.events])),
            "空の流れで終わったを送らない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 S25（要件4.5〜4.10）：全写真の許可かを見ずに始める作りでは赤になる
    func testPositiveControlS25IgnoresPermissionFails() async {
        let problems = await Self.scanProblems(.ignoresPermission)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenScan(("S4", [.calls])),
            "許可を見ずに始める作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 S26（要件15）：記録の失敗で sky_album_error を送らない作りでは赤になる
    func testPositiveControlS26SkipsStoreFailureErrorFails() async {
        let problems = await Self.scanProblems(.skipsStoreFailureError)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenScan(("S5", [.events]), ("S20", [.events])),
            "記録の失敗を送らない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 S27：OFF を保存しても最後の回を消さない作りでは赤になる
    func testPositiveControlS27KeepsLastScanOnOffFails() async {
        let problems = await Self.scanProblems(.keepsLastScanOnOff)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenScan(("S26", [.lastScan])),
            "OFF で最後の回を消さない作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 低電力の表（タスク14.3・要件12.5）

    /// 低電力の表に壊した係を流した破れ
    @MainActor
    private static func lowPowerProblems(_ flaw: FlawedCoordinator.Flaw) -> [String] {
        SkyAlbumCoordinatorLowPowerTable.problems(FlawedCoordinator.maker(flaw))
    }

    /// 陽性対照 L1：新しい写真の前にも知らせを出す作りでは赤になる
    @MainActor
    func testPositiveControlL1LowPowerNoticeForNewPhotosFails() async {
        SkyRuleTable.assertFlawCaught(
            Self.lowPowerProblems(.lowPowerNoticeForNewPhotos), expected: ["新しい写真・低電力：期待と違う"],
            "新しい写真にも知らせを出す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 L2：低電力モードかを見ない作りでは赤になる
    @MainActor
    func testPositiveControlL2IgnoresLowPowerModeFails() async {
        SkyRuleTable.assertFlawCaught(
            Self.lowPowerProblems(.ignoresLowPowerMode),
            expected: ["初回・低電力でない：期待と違う", "再スキャン・低電力でない：期待と違う"],
            "低電力モードを見ない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 L3：知らせを出さない作りでは赤になる
    @MainActor
    func testPositiveControlL3NeverNoticesLowPowerFails() async {
        SkyRuleTable.assertFlawCaught(
            Self.lowPowerProblems(.neverNoticesLowPower),
            expected: ["初回・低電力：期待と違う", "再スキャン・低電力：期待と違う"],
            "知らせを出さない作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 決め方の表

    /// 陽性対照 D1（要件4.10）：ON・制限を off にする決め方では赤になる
    func testPositiveControlD1RestrictedAsOffFails() {
        SkyRuleTable.assertFlawCaught(
            SkyRuleTable.problems(SkyAlbumCoordinatorTables.stateRows) { FlawedRules.decide($0, restrictedAsOff: true) },
            expected: ["ON・制限：期待と違う"],
            "制限を off にする決め方では確かめが失敗するはず"
        )
    }

    /// 陽性対照 D2（P9）：読めない記録を off にする決め方（空として扱う）では赤になる
    func testPositiveControlD2UnreadableAsOffFails() {
        SkyRuleTable.assertFlawCaught(
            SkyRuleTable.problems(SkyAlbumCoordinatorTables.stateRows) { FlawedRules.decide($0, unreadableAsOff: true) },
            expected: ["読めない記録・全写真：期待と違う", "開くときの空き容量の不足・未決定：期待と違う"],
            "読めない記録を off にする決め方では確かめが失敗するはず"
        )
    }

    /// 陽性対照 D3（要件3.2）：OFF の旗を見ず、許可と初回スキャン済みの印で決める決め方では赤になる
    func testPositiveControlD3IgnoresEnabledFails() {
        SkyRuleTable.assertFlawCaught(
            SkyRuleTable.problems(SkyAlbumCoordinatorTables.stateRows) { FlawedRules.decide($0, ignoresEnabled: true) },
            expected: [
                "OFF・未決定：期待と違う", "OFF・全写真・初回スキャンの前：期待と違う", "OFF・全写真・初回スキャン済み：期待と違う",
                "OFF・限定：期待と違う", "OFF・拒否：期待と違う", "OFF・制限：期待と違う",
            ],
            "OFF の旗を見ない決め方では確かめが失敗するはず"
        )
    }

    /// 陽性対照 D4（要件4.5〜4.10）：needsPermission に今の許可の状態を載せず、どれも未決定を載せる決め方では赤になる
    func testPositiveControlD4ConstantPermissionFails() {
        SkyRuleTable.assertFlawCaught(
            SkyRuleTable.problems(SkyAlbumCoordinatorTables.stateRows) { FlawedRules.decide($0, constantPermission: true) },
            expected: ["ON・限定・初回スキャン済み：期待と違う", "ON・拒否：期待と違う", "ON・制限：期待と違う"],
            "許可の状態を載せない決め方では確かめが失敗するはず"
        )
    }

    /// 陽性対照 D5（要件4.1・4.5）：未決定を全写真として扱う決め方では赤になる
    func testPositiveControlD5NotDeterminedAsAuthorizedFails() {
        SkyRuleTable.assertFlawCaught(
            SkyRuleTable.problems(SkyAlbumCoordinatorTables.stateRows) { FlawedRules.decide($0, notDeterminedAsAuthorized: true) },
            expected: ["ON・未決定：期待と違う"],
            "未決定を全写真として扱う決め方では確かめが失敗するはず"
        )
    }

    /// 陽性対照 D6（要件10.14）：初回スキャン済みの印を見ずに件数を読む決め方では赤になる
    func testPositiveControlD6IgnoresInitialScanFails() {
        SkyRuleTable.assertFlawCaught(
            SkyRuleTable.problems(SkyAlbumCoordinatorTables.stateRows) { FlawedRules.decide($0, ignoresInitialScan: true) },
            expected: ["ON・全写真・初回スキャンの前：期待と違う", "ON・全写真・初回スキャンの前でアルバムの ID あり：期待と違う"],
            "初回スキャン済みの印を見ない決め方では確かめが失敗するはず"
        )
    }

    /// 陽性対照 D7（要件10.14）：アルバムの ID があれば初回スキャン済みとして扱う決め方では赤になる
    func testPositiveControlD7AlbumIDAsScannedFails() {
        SkyRuleTable.assertFlawCaught(
            SkyRuleTable.problems(SkyAlbumCoordinatorTables.stateRows) { FlawedRules.decide($0, albumIDAsScanned: true) },
            expected: ["ON・全写真・初回スキャンの前でアルバムの ID あり：期待と違う"],
            "アルバムの ID で決める決め方では確かめが失敗するはず"
        )
    }

    /// 陽性対照 D8（要件4.5）：初回スキャン済みでも件数を読まず、0 件で idle にする決め方では赤になる
    func testPositiveControlD8IdleWithoutCountsFails() {
        SkyRuleTable.assertFlawCaught(
            SkyRuleTable.problems(SkyAlbumCoordinatorTables.stateRows) { FlawedRules.decide($0, idleWithoutCounts: true) },
            expected: ["ON・全写真・初回スキャン済み：期待と違う"],
            "件数を読まない決め方では確かめが失敗するはず"
        )
    }

    // MARK: - 件数の表

    /// 陽性対照 T1：自動で加えた写真を追加済みに数えない数え方では赤になる
    func testPositiveControlT1AutoNotCountedAsAddedFails() {
        SkyRuleTable.assertFlawCaught(
            SkyRuleTable.problems(SkyAlbumCoordinatorTables.countRows) { FlawedRules.tally($0, autoCountsAsAdded: false) },
            expected: ["自動で加えた空：期待と違う", "手と自動の追加：期待と違う", "未処理で加えた写真：期待と違う"],
            "自動を追加済みに数えない数え方では確かめが失敗するはず"
        )
    }

    /// 陽性対照 T2（R1）：除外の空と保留を確認待ちに数える数え方では赤になる
    func testPositiveControlT2ExcludedCountedAsAwaitingFails() {
        SkyRuleTable.assertFlawCaught(
            SkyRuleTable.problems(SkyAlbumCoordinatorTables.countRows) { FlawedRules.tally($0, excludedAwaitsReview: true) },
            expected: ["除外の空と保留：期待と違う"],
            "除外を確認待ちに数える数え方では確かめが失敗するはず"
        )
    }

    /// 陽性対照 T3（R1）：関係なしの非該当も確認待ちに数える数え方では赤になる
    func testPositiveControlT3NonSkyCountedAsAwaitingFails() {
        SkyRuleTable.assertFlawCaught(
            SkyRuleTable.problems(SkyAlbumCoordinatorTables.countRows) { FlawedRules.tally($0, nonSkyAwaitsReview: true) },
            expected: ["関係なしの空・保留・非該当：期待と違う"],
            "非該当を確認待ちに数える数え方では確かめが失敗するはず"
        )
    }

    /// 陽性対照 T4：手で加えた写真を追加済みに数えない数え方では赤になる
    func testPositiveControlT4ManualNotCountedAsAddedFails() {
        SkyRuleTable.assertFlawCaught(
            SkyRuleTable.problems(SkyAlbumCoordinatorTables.countRows) { FlawedRules.tally($0, manualCountsAsAdded: false) },
            expected: ["手で加えた空：期待と違う", "手と自動の追加：期待と違う"],
            "手で加えた写真を追加済みに数えない数え方では確かめが失敗するはず"
        )
    }

    /// 陽性対照 T5（R1）：外した空を確認待ちに数えない数え方では赤になる
    func testPositiveControlT5DroppedNotAwaitingFails() {
        SkyRuleTable.assertFlawCaught(
            SkyRuleTable.problems(SkyAlbumCoordinatorTables.countRows) { FlawedRules.tally($0, droppedNotAwaiting: true) },
            expected: ["外した空も確認待ち：期待と違う"],
            "外した空を確認待ちに数えない数え方では確かめが失敗するはず"
        )
    }

    /// 陽性対照 T6（R1）：判定し直しの印がある写真を確認待ちに数えない数え方では赤になる
    func testPositiveControlT6RejudgeNotAwaitingFails() {
        SkyRuleTable.assertFlawCaught(
            SkyRuleTable.problems(SkyAlbumCoordinatorTables.countRows) { FlawedRules.tally($0, rejudgeNotAwaiting: true) },
            expected: ["古い版と判定し直しの印も数える：期待と違う"],
            "判定し直しの印がある写真を確認待ちに数えない数え方では確かめが失敗するはず"
        )
    }

    /// 陽性対照 T7：未処理を理由ごとに 1 件として数える数え方では赤になる
    func testPositiveControlT7PendingCountedOnceFails() {
        SkyRuleTable.assertFlawCaught(
            SkyRuleTable.problems(SkyAlbumCoordinatorTables.countRows) { FlawedRules.tally($0, pendingCountsOnce: true) },
            expected: ["未処理の理由ごと：期待と違う"],
            "未処理を理由ごとに 1 件として数える数え方では確かめが失敗するはず"
        )
    }

    /// 陽性対照 T8：0 件の理由も鍵に入れる数え方では、表の全部の行が赤になる（どの行の期待も 4 つの理由を全部は持たない）
    func testPositiveControlT8ZeroReasonsIncludedFails() {
        SkyRuleTable.assertFlawCaught(
            SkyRuleTable.problems(SkyAlbumCoordinatorTables.countRows) { FlawedRules.tally($0, includesZeroReasons: true) },
            expected: [
                "記録なし：期待と違う", "関係なしの空・保留・非該当：期待と違う", "手で加えた空：期待と違う", "自動で加えた空：期待と違う",
                "手と自動の追加：期待と違う", "除外の空と保留：期待と違う", "外した空も確認待ち：期待と違う",
                "古い版と判定し直しの印も数える：期待と違う", "未処理の理由ごと：期待と違う", "1 件以上の理由だけを入れる：期待と違う",
                "未処理で加えた写真：期待と違う", "除外の非該当：期待と違う",
            ],
            "0 件の理由も鍵に入れる数え方では確かめが失敗するはず"
        )
    }

    /// 陽性対照 T9：除外の写真を判定の区分に数えない数え方では赤になる（区分はアルバムとの関係によらない）
    func testPositiveControlT9ExcludedSkipsVerdictFails() {
        SkyRuleTable.assertFlawCaught(
            SkyRuleTable.problems(SkyAlbumCoordinatorTables.countRows) { FlawedRules.tally($0, excludedSkipsVerdict: true) },
            expected: ["除外の空と保留：期待と違う", "除外の非該当：期待と違う"],
            "除外を区分に数えない数え方では確かめが失敗するはず"
        )
    }
}

// MARK: - わざと壊した決め方と数え方（陽性対照用・このファイルの中だけ）

private enum FlawedRules {
    /// 本物の決め方の写しに、壊す所の旗を付けたもの（旗が無ければ本物と同じ）
    ///
    /// - restrictedAsOff：ON・制限を off にする（D1）
    /// - unreadableAsOff：読めない記録を off にする（D2）
    /// - ignoresEnabled：OFF の旗を見ず、許可と初回スキャン済みの印で決める（D3）
    /// - constantPermission：needsPermission に今の許可の状態を載せず、どれも未決定を載せる（D4）
    /// - notDeterminedAsAuthorized：未決定を全写真として扱う（D5）
    /// - ignoresInitialScan：初回スキャン済みの印を見ずに件数を読む（D6）
    /// - albumIDAsScanned：アルバムの ID があれば初回スキャン済みとして扱う（D7）
    /// - idleWithoutCounts：初回スキャン済みでも件数を読まず、0 件で idle にする（D8）
    static func decide(
        _ input: SkyAlbumStateInput,
        restrictedAsOff: Bool = false,
        unreadableAsOff: Bool = false,
        ignoresEnabled: Bool = false,
        constantPermission: Bool = false,
        notDeterminedAsAuthorized: Bool = false,
        ignoresInitialScan: Bool = false,
        albumIDAsScanned: Bool = false,
        idleWithoutCounts: Bool = false
    ) -> SkyAlbumStateStep {
        let state: SkyAlbumStoreState
        switch input.stored {
        case let .success(value):
            state = value
        case let .failure(error):
            return unreadableAsOff ? .decided(.off) : .decided(.storeUnavailable(error))
        }
        guard state.settings.isEnabled || ignoresEnabled else {
            return .decided(.off)
        }
        let authorization: SkyLibraryAuthorization =
            notDeterminedAsAuthorized && input.authorization == .notDetermined ? .authorized : input.authorization
        guard authorization == .authorized else {
            if restrictedAsOff, authorization == .restricted {
                return .decided(.off)
            }
            return .decided(.needsPermission(constantPermission ? .notDetermined : authorization))
        }
        let scanned = state.initialScanCompleted || (albumIDAsScanned && state.albumID != nil)
        guard scanned || ignoresInitialScan else {
            return .decided(.readyForInitialScan)
        }
        return idleWithoutCounts ? .decided(.idle(.zero)) : .readCounts
    }

    /// 本物の数え方の写しに、壊す所の旗を付けたもの（旗が既定なら本物と同じ）
    ///
    /// - autoCountsAsAdded が偽：自動で加えた写真を追加済みに数えない（T1）
    /// - excludedAwaitsReview：除外の空と保留を確認待ちに数える（T2）
    /// - nonSkyAwaitsReview：関係なしの非該当も確認待ちに数える（T3）
    /// - manualCountsAsAdded が偽：手で加えた写真を追加済みに数えない（T4）
    /// - droppedNotAwaiting：外した空を確認待ちに数えない（T5）
    /// - rejudgeNotAwaiting：判定し直しの印がある写真を確認待ちに数えない（T6）
    /// - pendingCountsOnce：未処理を理由ごとに 1 件として数える（T7）
    /// - includesZeroReasons：0 件の理由も鍵に入れる（T8）
    /// - excludedSkipsVerdict：除外の写真を判定の区分に数えない（T9）
    static func tally(
        _ records: [SkyPhotoRecord],
        autoCountsAsAdded: Bool = true,
        excludedAwaitsReview: Bool = false,
        nonSkyAwaitsReview: Bool = false,
        manualCountsAsAdded: Bool = true,
        droppedNotAwaiting: Bool = false,
        rejudgeNotAwaiting: Bool = false,
        pendingCountsOnce: Bool = false,
        includesZeroReasons: Bool = false,
        excludedSkipsVerdict: Bool = false
    ) -> SkyRecordCounts {
        var counts = SkyRecordCounts.zero
        var excludedJudged = 0
        var unrelatedNonSky = 0
        for record in records {
            var isSkyOrHold = false
            switch record.outcome {
            case let .judged(classification, _):
                let countsVerdict = !(excludedSkipsVerdict && record.membership == .excluded)
                switch classification.verdict {
                case .sky:
                    if countsVerdict { counts.sky += 1 }
                    isSkyOrHold = true
                case .hold:
                    if countsVerdict { counts.hold += 1 }
                    isSkyOrHold = true
                case .nonSky:
                    if countsVerdict { counts.nonSky += 1 }
                    if record.membership == .none { unrelatedNonSky += 1 }
                }
            case let .pending(reason):
                if pendingCountsOnce {
                    counts.pending[reason] = 1
                } else {
                    counts.pending[reason, default: 0] += 1
                }
            }
            switch record.membership {
            case .none:
                break
            case let .added(automatically):
                if automatically {
                    counts.autoAdded += 1
                    if autoCountsAsAdded { counts.added += 1 }
                } else if manualCountsAsAdded {
                    counts.added += 1
                }
            case .excluded:
                counts.excluded += 1
                if isSkyOrHold { excludedJudged += 1 }
            }
        }
        if includesZeroReasons {
            for reason in SkyPendingReason.allCases where counts.pending[reason] == nil {
                counts.pending[reason] = 0
            }
        }
        let review = SkyAlbumRules.reviewList(records)
        // 確認の一覧から、壊した作りが外す写真を引く（外した空・判定し直しの印がある写真）
        let notAwaiting = (review.sky + review.hold).filter { record in
            (droppedNotAwaiting && record.reviewChoice == .dropped) || (rejudgeNotAwaiting && record.needsRejudge)
        }.count
        counts.awaitingReview = review.sky.count + review.hold.count - notAwaiting
            + (excludedAwaitsReview ? excludedJudged : 0) + (nonSkyAwaitsReview ? unrelatedNonSky : 0)
        return counts
    }
}

// MARK: - わざと壊した係（陽性対照用・このファイルの中だけ）

/// 1 か所だけ壊した係。壊していない所は本物の SkyAlbumCoordinator と同じ流れ（列・読み方・書き方・計測・表示の決め方）
@MainActor
private final class FlawedCoordinator: SkyAlbumCoordinatorUnderTest {
    enum Flaw: Sendable {
        /// 1：OFF にしてもスキャンを止めない
        case keepsScanningOnOff
        /// 2：OFF を保存できた後に、記録を消す
        case erasesOnOff
        /// 3：OFF で、状態の行を初期値（OFF）に戻して書く
        case writesInitialOnOff
        /// 4：ON を保存できた後に、全写真でなければ許可を求める
        case requestsPermissionOnEnable
        /// 5：ON・全写真なら、初回スキャン済みの印を見ずに件数を読む
        case ignoresInitialScan
        /// 6：保存に失敗しても計測を送る
        case logsOnSaveFailure
        /// 7：同じ値でも保存して計測を送る
        case savesSameValue
        /// 8：操作を列に並べず、呼ばれたらすぐ流す
        case runsOperationsConcurrently
        /// 9：OFF を保存できたときだけスキャンを止める（列に並ぶ前に止めない）
        case stopsScanOnlyAfterSave
        /// 10：状態の行が読めなければ初期値として扱う（読み直し・ON・OFF のどれでも）
        case treatsUnreadableAsInitial
        /// 11：ON で、状態の行を初期値に ON だけ立てて書く
        case writesInitialOnEnable
        /// 12：読み直しで、状態の行が初期値なら ON として扱う
        case reloadTreatsInitialAsOn
        /// 13：計測を送らない
        case neverLogs
        /// 14：保存できた後に表示を決め直さない
        case keepsStateAfterSave
        /// G1（タスク14.2 の指定）：復帰で、ON・未決定なら許可を求める（求めた後の許可の状態を今の値として比べる）
        case requestsOnBecameActive
        /// G2：復帰で、送るかを、記録の基準でなく係が覚えた値と比べて決める（作り直すと忘れる。記録の基準は本物と同じく書く）
        case comparesWithMemory
        /// G3：復帰で、基準と今が同じでも送る（基準があるとき・書かない）
        case logsWithoutChange
        /// G4：OFF の間も比べ、変わっていれば書いて送る
        case comparesWhileOff
        /// G5：復帰で記録が読めなければ、初期値の行に今の許可を基準として書く（表示は storeUnavailable のまま・送らない）
        case writesOverUnreadable
        /// G6：復帰で、基準が無くても送る（書くのは本物と同じ）
        case logsWithoutBaseline
        /// G7：「続ける」を列に並べず、呼ばれたらすぐ流す
        case requestBypassesQueue
        /// G8：「続ける」で、ON・未決定かを見ずに求める（読めない記録では求めないのは本物と同じ）
        case requestsRegardless
        /// G9：ON の保存で基準を書かない（isEnabled だけを書く）
        case skipsBaselineOnEnable
        /// G10：復帰で、表示を今に合わせない（置き場が無いときの off と、読めないときの storeUnavailable は本物と同じく出す）
        case keepsStateOnBecameActive
        /// G11：復帰で、置き場が無くても開く（読む）
        case opensWithoutStore
        /// G12：復帰で、基準の保存に失敗しても送る
        case logsOnBaselineSaveFailure
        /// G13：「続ける」で求めた後に、基準を書かない（送るのは本物と同じ）
        case skipsBaselineAfterRequest
        /// G14：復帰で、基準の保存に失敗したら storeUnavailable(保存の失敗) にする
        case unavailableOnBaselineSaveFailure
        /// G15：「続ける」で記録が読めなくても、未決定なら許可を求める（表示は storeUnavailable・書かない・送らない）
        case requestsWhenUnreadable
        /// G16：復帰で、基準を書かない（送るかは本物と同じく、前の基準があって変わっていれば送る）
        case skipsBaselineOnBecameActive
        /// G17：「続ける」で求めず、今の許可の状態を答えとして扱う（書くか・送るかは本物と同じ決め方）
        case neverRequests
        // ここからタスク14.3（S 場面と低電力の表だけに流す）
        /// S1：OFF の間も始める（ON かを見ない）
        case startsWhileOff
        /// S2：初回の前に変更履歴の印を書かない
        case skipsTokenBeforeInitial
        /// S3：どの種類でも、印があっても、毎回印を読んで書き直す
        case rewritesTokenEveryScan
        /// S4：初回の印を、写真の並びを読んだ後に読んで書く
        case readsTokenAfterLibrary
        /// S5：印が読めなければ始めない（表示は今に合わせる）
        case stopsWhenTokenUnreadable
        /// S6：初回を回し終えても、初回スキャン済みを書かない
        case neverWritesInitialCompleted
        /// S7：初回が中断・止まったで閉じても、初回スキャン済みを書く
        case writesInitialCompletedWhenStopped
        /// S8：新しい写真に再スキャンの規則を使う
        case newPhotosUseRescanRule
        /// S9：背面に回っても何もしない（世代も進めず、止めない）
        case ignoresBackground
        /// S10：背面で止めたスキャンを、復帰で同じ種類で始め直す（復帰が返す Task の中で、始め直した回の終わりも待つ）
        case restartsAfterBackground
        /// S11：世代を見ない（始める前の止める知らせを拾わない・始めた直後の出し直しもしない）
        case ignoresGeneration
        /// S12：2 回目の startScan も列に並べる
        case queuesSecondStart
        /// S13：始めたときに scanning を出さない（流れの値だけを写す）
        case skipsInitialScanning
        /// S14：流れの値を表示に写さない（始めたときの scanning のまま）
        case ignoresStreamValues
        /// S15：スキャンを列に通さない（ほかの操作を待たずに、すぐ流す）
        case bypassesQueue
        /// S16：ms_per_photo を、判定した数と未処理の合計で割る
        case dividesByAllPhotos
        /// S17：中断・止まったで閉じても、completed で送る
        case reportsStopAsCompleted
        /// S18：本機能のエラーで止まっても、sky_album_error を送らない
        case neverSendsScanError
        /// S19：種類を見ない（初回済みでも初回を、初回の前でも新しい写真・再スキャン・差分を始める）
        case ignoresKind
        /// S20：走り終えた回を最後の回に残さない（閉じたら消す）
        case clearsLastScan
        /// S21：再スキャンに初回の規則（scanTargets）を使う
        case rescanUsesInitialRule
        /// S22：世代を列の頭でしか見ない（await の後と、始めた直後には見ない）
        case checksGenerationOnlyAtHead
        /// S23：列の操作の Task をそのまま返す（取り消しが進み具合の流れの手放しになる）
        case returnsQueueTask
        /// S24：スキャンが何も流さずに閉じたら、終わったの計測を送らない
        case skipsFinishedOnEmptyStream
        /// S25：全写真の許可かを見ずに始める（窓口が止めるところまで進む）
        case ignoresPermission
        /// S26：記録の失敗（スキャンの外）で sky_album_error を送らない
        case skipsStoreFailureError
        /// S27：OFF を保存しても最後の回を消さない
        case keepsLastScanOnOff
        /// L1：新しい写真の前にも低電力の知らせを出す
        case lowPowerNoticeForNewPhotos
        /// L2：低電力モードかを見ずに、初回と再スキャンの前は知らせを出す
        case ignoresLowPowerMode
        /// L3：低電力の知らせを出さない
        case neverNoticesLowPower
    }

    private(set) var state: SkyAlbumFeatureState = .off
    private(set) var lastScan: SkyScanProgress?

    private let flaw: Flaw
    private let permission: any SkyLibraryPermissionProviding
    private let store: any SkyAlbumRecordStoring
    private let scanner: SkyPhotoScanner
    private let reader: any SkyPhotoLibraryReading
    private let history: any SkyPhotoChangeHistoryReading
    private let scope: SkyScanScope
    private let conditions: any SkyDeviceConditionsProviding
    private let notificationCenter: NotificationCenter
    private let uptime: () -> TimeInterval
    private let logEvent: (SkyAlbumEvent) -> Void
    private var lastOperation: Task<Void, Never>?
    /// 係が覚えた許可の状態（G2 だけが比べるのに使う。ON・復帰・求めた後に書く）
    private var memoryBaseline: SkyLibraryAuthorization?
    /// 止める知らせの番号（本物と同じ）
    private var stopGeneration = 0
    /// 最後に来た止める知らせが中断か（本物と同じく、始めた直後の出し直しに使う）
    private var lastStopIsPause = false
    /// 並べてから走り終えるまで立てる印と、その種類
    private var scanInFlight = false
    private var scanKindInFlight: SkyScanKind?
    /// 背面の知らせの受け取り（本物と同じく、startScan から走り終わりまで）
    private var backgroundObserver: NSObjectProtocol?
    /// 背面で止めたスキャンの種類（S10 だけが使う）
    private var stoppedByBackground: SkyScanKind?

    init(flaw: Flaw, parts: SkyAlbumCoordinatorParts) {
        self.flaw = flaw
        permission = parts.permission
        store = parts.store
        scanner = parts.scanner
        reader = parts.reader
        history = parts.history
        scope = parts.scope
        conditions = parts.conditions
        notificationCenter = parts.notificationCenter
        uptime = parts.uptime
        logEvent = parts.logEvent
    }

    /// 壊した係を組む関数
    static func maker(_ flaw: Flaw) -> SkyAlbumCoordinatorFactory {
        { parts in
            FlawedCoordinator(flaw: flaw, parts: parts)
        }
    }

    func reloadState() async {
        await enqueue {
            var stored = await self.readState()
            if self.flaw == .reloadTreatsInitialAsOn, case let .success(value) = stored, value == .initial {
                var enabled = value
                enabled.settings.isEnabled = true
                stored = .success(enabled)
            }
            await self.refresh(stored: stored)
        }
    }

    func setEnabled(_ enabled: Bool) async {
        if !enabled {
            // 本物と同じく、最初の await の前に世代を進める
            requestStop(isPause: false)
        }
        if !enabled, flaw != .keepsScanningOnOff, flaw != .stopsScanOnlyAfterSave {
            await scanner.stop()
        }
        await enqueue {
            await self.applyEnabled(enabled)
        }
    }

    @discardableResult
    func handleBecameActive() -> Task<Void, Never> {
        let recheck = schedule {
            await self.recheckAfterBecomingActive()
        }
        // S10：背面で止めたスキャンを始め直し、確かめ直しと始め直した回の両方を待つ Task を返す
        guard flaw == .restartsAfterBackground, let kind = stoppedByBackground else {
            return recheck
        }
        stoppedByBackground = nil
        let restart = startScan(kind)
        return Task {
            await recheck.value
            await restart.value
        }
    }

    // MARK: スキャン（タスク14.3。壊していない所は本物と同じ流れ）

    @discardableResult
    func startScan(_ kind: SkyScanKind) -> Task<Void, Never> {
        if flaw != .queuesSecondStart {
            guard !scanInFlight else {
                return Task {}
            }
        }
        scanInFlight = true
        scanKindInFlight = kind
        let generation = stopGeneration
        observeBackground()
        if flaw == .bypassesQueue {
            let operation = Task { @MainActor in
                await self.runScan(kind, generation: generation)
            }
            return Task {
                await operation.value
            }
        }
        let operation = schedule {
            await self.runScan(kind, generation: generation)
        }
        if flaw == .returnsQueueTask {
            return operation
        }
        return Task {
            await operation.value
        }
    }

    func pauseScan() async {
        requestStop(isPause: true)
        await scanner.pause()
    }

    @discardableResult
    func handleEnteredBackground() -> Task<Void, Never> {
        if flaw == .ignoresBackground {
            return Task {}
        }
        if flaw == .restartsAfterBackground, scanInFlight {
            stoppedByBackground = scanKindInFlight
        }
        requestStop(isPause: false)
        let scanner = scanner
        return Task {
            await scanner.stop()
        }
    }

    func needsLowPowerNotice(before kind: SkyScanKind) -> Bool {
        let lowPower = flaw == .ignoresLowPowerMode || conditions.isLowPowerMode
        guard lowPower, flaw != .neverNoticesLowPower else {
            return false
        }
        switch kind {
        case .initial, .rescan:
            return true
        case .newPhotos:
            return flaw == .lowPowerNoticeForNewPhotos
        case .diff:
            return false
        }
    }

    private func runScan(_ kind: SkyScanKind, generation: Int) async {
        defer {
            endScanAttempt()
        }
        if await abandonIfStopped(since: generation, atHead: true) {
            return
        }
        let loaded = await readState()
        if await abandonIfStopped(since: generation) {
            return
        }
        var stored: SkyAlbumStoreState
        switch loaded {
        case let .success(value):
            stored = value
        case let .failure(error):
            fail(error)
            return
        }
        let enabledAllowed = stored.settings.isEnabled || flaw == .startsWhileOff
        let kindAllowed = flaw == .ignoresKind || Self.canStart(kind, after: stored)
        let permissionAllowed = permission.currentStatus() == .authorized || flaw == .ignoresPermission
        guard enabledAllowed, permissionAllowed, kindAllowed else {
            await refresh(stored: .success(stored))
            return
        }
        let writesTokenBeforeLibrary: Bool = switch flaw {
        case .skipsTokenBeforeInitial, .readsTokenAfterLibrary:
            false
        case .rewritesTokenEveryScan:
            true
        default:
            kind == .initial && stored.changeToken == nil
        }
        if writesTokenBeforeLibrary {
            guard await writeToken(&stored, generation: generation) else {
                return
            }
        }
        let libraryRead = await Self.attempt { try await self.reader.scanTargets(scope: self.scope) }
        if await abandonIfStopped(since: generation) {
            return
        }
        guard case let .success(library) = libraryRead else {
            await refresh(stored: .success(stored))
            return
        }
        if flaw == .readsTokenAfterLibrary, kind == .initial, stored.changeToken == nil {
            guard await writeToken(&stored, generation: generation) else {
                return
            }
        }
        let recordsRead = await Self.attempt { try await self.store.records(.all) }
        if await abandonIfStopped(since: generation) {
            return
        }
        let records: [SkyPhotoRecord]
        switch recordsRead {
        case let .success(value):
            records = value
        case let .failure(error):
            fail((error as? SkyAlbumError) ?? .storeUnreadable)
            return
        }
        let index = Dictionary(records.map { ($0.id, $0) }, uniquingKeysWith: { _, later in later })
        let version = scanner.classifierVersion
        let usesRescanRule = (kind == .rescan && flaw != .rescanUsesInitialRule)
            || (kind == .newPhotos && flaw == .newPhotosUseRescanRule)
        let targets: [SkyPhotoID] = if usesRescanRule {
            SkyAlbumRules.rescanTargets(library: library, records: index, version: version)
        } else {
            SkyAlbumRules.scanTargets(library: library, records: index, version: version)
        }

        let startedAt = uptime()
        let stream = await scanner.start(kind: kind, targets: targets)
        if flaw != .ignoresGeneration, flaw != .checksGenerationOnlyAtHead, stopGeneration != generation {
            if lastStopIsPause {
                await scanner.pause()
            } else {
                await scanner.stop()
            }
            for await _ in stream {}
            await refresh(stored: readState())
            return
        }
        sendEvent(.scanStarted(kind: kind, totalCount: targets.count))
        lastScan = nil
        let first = SkyScanProgress(
            kind: kind, total: targets.count, judged: 0, sky: 0, hold: 0, nonSky: 0, pending: [:], phase: .running
        )
        if flaw != .skipsInitialScanning {
            state = .scanning(first)
        }
        var last: SkyScanProgress?
        for await progress in stream {
            last = progress
            if flaw != .ignoresStreamValues {
                state = .scanning(progress)
            }
        }
        let elapsed = uptime() - startedAt
        var final = last ?? first
        if last == nil {
            final.phase = .stopped(nil)
        }
        if last == nil, flaw == .skipsFinishedOnEmptyStream {
            lastScan = final
        } else {
            finishScan(final, elapsed: elapsed)
        }

        let writesCompleted = kind == .initial && flaw != .neverWritesInitialCompleted
            && (final.phase == .completed || flaw == .writesInitialCompletedWhenStopped)
        guard writesCompleted else {
            await refresh(stored: .success(stored))
            return
        }
        switch await readState() {
        case let .success(value):
            var completed = value
            completed.initialScanCompleted = true
            do {
                try await store.commit(SkyRecordBatch(state: completed))
            } catch {
                fail((error as? SkyAlbumError) ?? .saveFailed)
                return
            }
            await refresh(stored: .success(completed))
        case let .failure(error):
            fail(error)
        }
    }

    /// 印を読んで書く。続けてよければ true（止める知らせ・許可の不足・保存の失敗のときは、表示を決めて false）
    private func writeToken(_ stored: inout SkyAlbumStoreState, generation: Int) async -> Bool {
        let tokenRead = await Self.attempt { try await self.history.currentToken() }
        if await abandonIfStopped(since: generation) {
            return false
        }
        switch tokenRead {
        case let .success(token):
            var changed = stored
            changed.changeToken = token
            let saved = await Self.attempt { try await self.store.commit(SkyRecordBatch(state: changed)) }
            if await abandonIfStopped(since: generation) {
                return false
            }
            if case let .failure(error) = saved {
                fail((error as? SkyAlbumError) ?? .saveFailed)
                return false
            }
            stored = changed
            return true
        case let .failure(error):
            let lostPermission = if let featureError = error as? SkyAlbumError, case .permissionInsufficient = featureError {
                true
            } else {
                false
            }
            if lostPermission || flaw == .stopsWhenTokenUnreadable {
                await refresh(stored: .success(stored))
                return false
            }
            return true
        }
    }

    private func finishScan(_ final: SkyScanProgress, elapsed: TimeInterval) {
        let result: SkyAlbumScanResult = switch final.phase {
        case .completed:
            .completed
        case .pausedByUser:
            flaw == .reportsStopAsCompleted ? .completed : .paused
        case .stopped, .running, .pausedThermal:
            flaw == .reportsStopAsCompleted ? .completed : .stopped
        }
        let pendingCount = final.pending.values.reduce(0, +)
        let divisor = flaw == .dividesByAllPhotos ? final.judged + pendingCount : final.judged
        let milliseconds = Int((elapsed * 1000).rounded())
        sendEvent(
            .scanFinished(
                kind: final.kind, result: result, skyCount: final.sky, holdCount: final.hold, nonSkyCount: final.nonSky,
                pendingCount: pendingCount,
                msPerPhoto: SkyAlbumMsPerPhoto(elapsedMilliseconds: milliseconds, judgedCount: divisor)
            )
        )
        if case let .stopped(error?) = final.phase, flaw != .neverSendsScanError, let reason = SkyAlbumErrorReason(error) {
            sendEvent(.error(reason))
        }
        lastScan = flaw == .clearsLastScan ? nil : final
    }

    /// 世代が変わっていたら表示を今に合わせて true（S11 は見ない・S22 は列の頭だけ見る）
    private func abandonIfStopped(since generation: Int, atHead: Bool = false) async -> Bool {
        if flaw == .ignoresGeneration || (flaw == .checksGenerationOnlyAtHead && !atHead) {
            return false
        }
        guard stopGeneration != generation else {
            return false
        }
        await refresh(stored: readState())
        return true
    }

    private func requestStop(isPause: Bool) {
        stopGeneration += 1
        lastStopIsPause = isPause
    }

    private func fail(_ error: SkyAlbumError) {
        state = .storeUnavailable(error)
        if flaw != .skipsStoreFailureError, let reason = SkyAlbumErrorReason(error) {
            sendEvent(.error(reason))
        }
    }

    private func observeBackground() {
        guard backgroundObserver == nil else {
            return
        }
        backgroundObserver = notificationCenter.addObserver(
            forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: nil
        ) { [weak self] _ in
            guard let self else {
                return
            }
            MainActor.assumeIsolated {
                _ = self.handleEnteredBackground()
            }
        }
    }

    private func endScanAttempt() {
        scanInFlight = false
        scanKindInFlight = nil
        if let observer = backgroundObserver {
            notificationCenter.removeObserver(observer)
            backgroundObserver = nil
        }
    }

    private static func canStart(_ kind: SkyScanKind, after stored: SkyAlbumStoreState) -> Bool {
        switch kind {
        case .initial:
            !stored.initialScanCompleted
        case .newPhotos, .rescan:
            stored.initialScanCompleted
        case .diff:
            false
        }
    }

    private static func attempt<T>(_ body: () async throws -> T) async -> Result<T, Error> {
        do {
            return try await .success(body())
        } catch {
            return .failure(error)
        }
    }

    func requestPermissionFromExplanation() async {
        if flaw == .requestBypassesQueue {
            await requestPermissionIfAllowed()
            return
        }
        await enqueue {
            await self.requestPermissionIfAllowed()
        }
    }

    private func recheckAfterBecomingActive() async {
        if flaw != .opensWithoutStore {
            guard await store.storeExists() else {
                state = .off
                return
            }
        }
        let stored: SkyAlbumStoreState
        switch await readState() {
        case let .success(value):
            stored = value
        case let .failure(error):
            if flaw == .writesOverUnreadable {
                var overwritten = SkyAlbumStoreState.initial
                overwritten.lastSeenAuthorization = permission.currentStatus()
                _ = await save(overwritten)
            }
            state = .storeUnavailable(error)
            return
        }
        if stored.settings.isEnabled || flaw == .comparesWhileOff {
            if flaw == .requestsOnBecameActive, permission.currentStatus() == .notDetermined {
                _ = await permission.requestFullAccess()
            }
            let current = permission.currentStatus()
            let previous = flaw == .comparesWithMemory ? memoryBaseline : stored.lastSeenAuthorization
            let changedFromPrevious = (previous != nil && previous != current)
                || (flaw == .logsWithoutBaseline && previous == nil)
            if stored.lastSeenAuthorization != current {
                var changed = stored
                changed.lastSeenAuthorization = current
                let saved: Bool = if flaw == .skipsBaselineOnBecameActive {
                    // 書かずに、送るかだけを本物と同じ条件で決める
                    true
                } else {
                    await save(changed)
                }
                if !saved, flaw == .unavailableOnBaselineSaveFailure {
                    state = .storeUnavailable(.saveFailed)
                    return
                }
                if saved || flaw == .logsOnBaselineSaveFailure, changedFromPrevious {
                    sendEvent(.permissionResult(status: current, requested: false))
                }
            } else if flaw == .logsWithoutChange, previous != nil {
                sendEvent(.permissionResult(status: current, requested: false))
            }
            memoryBaseline = current
        }
        if flaw == .keepsStateOnBecameActive {
            return
        }
        await refresh(stored: .success(stored))
    }

    private func requestPermissionIfAllowed() async {
        let stored: SkyAlbumStoreState
        switch await readState() {
        case let .success(value):
            stored = value
        case let .failure(error):
            if flaw == .requestsWhenUnreadable, permission.currentStatus() == .notDetermined {
                _ = await permission.requestFullAccess()
            }
            state = .storeUnavailable(error)
            return
        }
        let allowed = stored.settings.isEnabled && permission.currentStatus() == .notDetermined
        guard allowed || flaw == .requestsRegardless else {
            await refresh(stored: .success(stored))
            return
        }
        let result: SkyLibraryAuthorization = if flaw == .neverRequests {
            permission.currentStatus()
        } else {
            await permission.requestFullAccess()
        }
        var changed = stored
        changed.lastSeenAuthorization = result
        if changed == stored || flaw == .skipsBaselineAfterRequest {
            sendEvent(.permissionResult(status: result, requested: true))
        } else if await save(changed) {
            sendEvent(.permissionResult(status: result, requested: true))
        }
        memoryBaseline = result
        await refresh(stored: .success(stored))
    }

    private func save(_ changed: SkyAlbumStoreState) async -> Bool {
        do {
            try await store.commit(SkyRecordBatch(state: changed))
            return true
        } catch {
            return false
        }
    }

    /// 計測を送る（壊した作り 13 は、どの計測も送らない）
    private func sendEvent(_ event: SkyAlbumEvent) {
        if flaw != .neverLogs {
            logEvent(event)
        }
    }

    private func applyEnabled(_ enabled: Bool) async {
        let stored: SkyAlbumStoreState
        switch await readState() {
        case let .success(value):
            stored = value
        case let .failure(error):
            state = .storeUnavailable(error)
            return
        }
        guard stored.settings.isEnabled != enabled || flaw == .savesSameValue else {
            await refresh(stored: .success(stored))
            return
        }
        var changed = stored
        if (flaw == .writesInitialOnOff && !enabled) || (flaw == .writesInitialOnEnable && enabled) {
            changed = .initial
        }
        changed.settings.isEnabled = enabled
        if enabled {
            memoryBaseline = permission.currentStatus()
            if flaw != .skipsBaselineOnEnable {
                changed.lastSeenAuthorization = permission.currentStatus()
            }
        }
        do {
            try await store.commit(SkyRecordBatch(state: changed))
        } catch {
            if flaw == .logsOnSaveFailure {
                logEvent(.enabledChanged(enabled: enabled))
            }
            state = .storeUnavailable((error as? SkyAlbumError) ?? .saveFailed)
            return
        }
        if flaw == .stopsScanOnlyAfterSave, !enabled {
            await scanner.stop()
        }
        if flaw == .erasesOnOff, !enabled {
            try? await store.eraseAll()
        }
        if flaw == .requestsPermissionOnEnable, enabled, permission.currentStatus() != .authorized {
            _ = await permission.requestFullAccess()
        }
        if !enabled, flaw != .keepsLastScanOnOff {
            // 本物と同じく、OFF を保存できたら最後の回を消す（タスク14.3。S27 は消さない）
            lastScan = nil
        }
        sendEvent(.enabledChanged(enabled: enabled))
        if flaw == .keepsStateAfterSave {
            return
        }
        await refresh(stored: .success(changed))
    }

    private func readState() async -> Result<SkyAlbumStoreState, SkyAlbumError> {
        do {
            return try await .success(store.loadState())
        } catch {
            if flaw == .treatsUnreadableAsInitial {
                return .success(.initial)
            }
            return .failure((error as? SkyAlbumError) ?? .storeUnreadable)
        }
    }

    private func refresh(stored: Result<SkyAlbumStoreState, SkyAlbumError>) async {
        let authorization = permission.currentStatus()
        var step = SkyAlbumStateStep.decide(stored: stored, authorization: authorization)
        if flaw == .ignoresInitialScan, case let .success(value) = stored, value.settings.isEnabled, authorization == .authorized {
            step = .readCounts
        }
        switch step {
        case let .decided(decided):
            state = decided
        case .readCounts:
            do {
                state = try await .idle(store.counts())
            } catch {
                state = .storeUnavailable((error as? SkyAlbumError) ?? .storeUnreadable)
            }
        }
    }

    private func enqueue(_ operation: @escaping @MainActor () async -> Void) async {
        guard flaw != .runsOperationsConcurrently else {
            await operation()
            return
        }
        await schedule(operation).value
    }

    /// 本物と同じ並べ方（壊した作り 8 は、前の操作を待たずに流す）
    private func schedule(_ operation: @escaping @MainActor () async -> Void) -> Task<Void, Never> {
        guard flaw != .runsOperationsConcurrently else {
            return Task { @MainActor in
                await operation()
            }
        }
        let previous = lastOperation
        let task = Task { @MainActor in
            await previous?.value
            await operation()
        }
        lastOperation = task
        return task
    }
}
