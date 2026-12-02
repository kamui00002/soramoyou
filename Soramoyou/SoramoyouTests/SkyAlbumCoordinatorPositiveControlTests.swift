//
//  SkyAlbumCoordinatorPositiveControlTests.swift ⭐️
//  SoramoyouTests
//
//  空写真の自動アルバムの係（本機能の状態と ON・OFF）の陽性対照（Kiro sky-photo-auto-album タスク14.1・要件16.11）
//
//  - 係を 1 か所だけ壊した作り（FlawedCoordinator）を、本物と同じ台本（SkyAlbumCoordinatorTests の SkyAlbumCoordinatorScript）の
//    全部の場面（E1〜E16 の番号の順）に流す
//  - 決め方と数え方は、1 か所だけ壊した関数を、本物と同じ表（SkyAlbumCoordinatorTables）に流す
//  - 見つけた破れが、壊した所の分とぴったり同じで、本物の確かめ（破れが空）が XCTExpectFailure の中で赤になることを見る
//    （SkyRuleTable.assertFlawCaught）。期待の破れ（赤のマス）は、流す前に、壊した係の流れを場面ごとにたどって手で決めた
//  - 壊した作りはこのファイルの中だけに置く（出荷版に切り替えの旗を置かない）。壊していない所は本物の係と同じ流れで、
//    決め方は本物の SkyAlbumStateStep.decide を使う（壊した作り 5・12 だけが、決める前に入力を変える）
//  - 赤の無いマス（67 マス中 21）：E1 の記録・呼び出し・計測／E2 の記録／E3 の記録・呼び出し／E4 の呼び出し／
//    E5〜E7 の記録／E8 の呼び出し／E10 の状態・呼び出し／E11 の状態・記録・呼び出し／E12 の状態／E13 の呼び出し／
//    E14 の呼び出し／E15 の呼び出し／E16 の計測。どれも「書かない・呼ばない・送らない」か、決め方の表の行と同じ値の確かめで、
//    ここを変える作りを置いていない（この 21 マスは陽性対照が無いので、検証済みとは言わない）
//  - 決め方の表（15 行）と件数の表（12 行）は、どの行にも、赤になる壊した作りが 1 つ以上ある（D1〜D8・T1〜T9）。
//    ただし件数の表の「記録なし」と「1 件以上の理由だけを入れる」は、表の全部の行を赤にする作り（T8）でしか赤にならない
//

import Foundation
@testable import Soramoyou
import XCTest

final class SkyAlbumCoordinatorPositiveControlTests: XCTestCase {
    // MARK: - 道具

    private typealias Item = SkyAlbumCoordinatorItem

    /// 壊した係を、全部の場面に流した破れ
    @MainActor
    private static func problems(_ flaw: FlawedCoordinator.Flaw) async -> [String] {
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
    func testPositiveControl02ErasesOnOffFails() async {
        let problems = await Self.problems(.erasesOnOff)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("E8", [.record]), ("E9", [.record])),
            "OFF で記録を消す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 3（要件3.7）：OFF で状態の行を初期値に戻して書く作り（アルバムの ID・印・窓・初回スキャン済みが消える）では赤になる
    func testPositiveControl03WritesInitialOnOffFails() async {
        let problems = await Self.problems(.writesInitialOnOff)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("E8", [.record]), ("E9", [.record])),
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
    }

    private(set) var state: SkyAlbumFeatureState = .off

    private let flaw: Flaw
    private let permission: any SkyLibraryPermissionProviding
    private let store: any SkyAlbumRecordStoring
    private let scanner: SkyPhotoScanner
    private let logEvent: (SkyAlbumEvent) -> Void
    private var lastOperation: Task<Void, Never>?

    init(
        flaw: Flaw,
        permission: any SkyLibraryPermissionProviding,
        store: any SkyAlbumRecordStoring,
        scanner: SkyPhotoScanner,
        logEvent: @escaping (SkyAlbumEvent) -> Void
    ) {
        self.flaw = flaw
        self.permission = permission
        self.store = store
        self.scanner = scanner
        self.logEvent = logEvent
    }

    /// 壊した係を組む関数
    static func maker(_ flaw: Flaw) -> SkyAlbumCoordinatorFactory {
        { permission, store, scanner, logEvent in
            FlawedCoordinator(flaw: flaw, permission: permission, store: store, scanner: scanner, logEvent: logEvent)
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
        if !enabled, flaw != .keepsScanningOnOff, flaw != .stopsScanOnlyAfterSave {
            await scanner.stop()
        }
        await enqueue {
            await self.applyEnabled(enabled)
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
        if flaw != .neverLogs {
            logEvent(.enabledChanged(enabled: enabled))
        }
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
        let previous = lastOperation
        let task = Task { @MainActor in
            await previous?.value
            await operation()
        }
        lastOperation = task
        await task.value
    }
}
