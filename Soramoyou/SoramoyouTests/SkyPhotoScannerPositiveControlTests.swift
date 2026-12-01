//
//  SkyPhotoScannerPositiveControlTests.swift ⭐️
//  SoramoyouTests
//
//  空写真の自動アルバムのスキャンの陽性対照（Kiro sky-photo-auto-album タスク11.2・タスク11.3・要件16.11）
//
//  - スキャンを 1 か所だけ壊した作り（FlawedPhotoScanner）を、本物と同じ台本（SkyScannerScript）に流す
//  - 見つけた破れが、壊した所の場面と項目の分とぴったり同じで、本物の確かめ（破れが空）が XCTExpectFailure の中で
//    赤になることを見る（SkyRuleTable.assertFlawCaught）。期待の破れは、流す前に場面のデータから 1 マスずつ読んで決めた
//  - 壊した作りは、本物と同じ流れの写し 1 本で、壊す所だけを Flaw で切り替える。このファイルの中だけに置く
//    （出荷版に切り替えの旗を置かない）。Flaw の番号は、承認された案の F1〜F27（タスク11.2）と、F28〜F40（タスク11.3）。
//    F23（取り出せない写真を未処理として書く）は、タスク11.3 で本物の振る舞いになったので消した（番号は詰めない）。
//    F28〜F36 はタスク11.3 の指示の一覧、F37・F38 は決め方（未処理を書かない条件は「今の記録が判定済み」・
//    途中で止まったはタスク11.3 では出さない）を直に確かめるために足した。F39・F40 は、赤の無かった決め事
//    （失敗した窓は数えない・書かない条件を記録の等しさで決めない）を赤にするために足した（F40 のために場面16 を足した）
//  - 場面5 の待ち（本物の作りで 1 回およそ 2 秒）が、陽性対照ごとに流れる
//

import Foundation
@testable import Soramoyou
import XCTest

final class SkyPhotoScannerPositiveControlTests: XCTestCase {
    // MARK: - 道具

    /// 壊した作りを台本に流した破れ
    private static func problems(_ flaw: FlawedPhotoScanner.Flaw) async -> [String] {
        await SkyScannerScript.problems { ports in
            FlawedPhotoScanner(ports: ports, flaw: flaw)
        }
    }

    /// 期待の破れを、場面の順・項目の順に並べる（台本が破れを集める順と同じ）
    /// - Parameter cells: 場面の番号ごとの、赤になる項目
    private static func red(_ cells: [Int: [SkyScannerItem]]) -> [String] {
        cells.keys.sorted().flatMap { number in
            SkyScannerItem.allCases
                .filter { cells[number]?.contains($0) == true }
                .map { SkyScannerScript.problem(scene: number, $0) }
        }
    }

    // MARK: - 書かない・まとめ方・同時数

    /// 陽性対照（F1）：保存のたびに、その窓の空の写真を専用アルバムへ加える作りでは赤になる（要件5.10）。
    /// 記録にアルバム ID がある場面（1・6・15）だけで書く。場面15 は 2 つ目の窓（保存のある窓）の空の写真を加える
    func testScannerPositiveControlAlbumWrittenFails() async {
        let problems = await Self.problems(.writesAlbum)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([1: [.fetches, .writes], 6: [.fetches, .writes], 15: [.fetches, .writes]]),
            "アルバムに書く作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F2）：1 枚ごとに保存する作りでは赤になる（要件12.2）。場面5 は窓が 1 枚になり、同時に 1 枚しか判定しない。
    /// 場面12・15 では、判定済みの記録のまま残す写真の窓は保存が無いが running は流れるので、流れの数が増える
    func testScannerPositiveControlEachPhotoCommittedFails() async {
        let problems = await Self.problems(.commitsEachPhoto)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([
                1: [.commits, .progress],
                2: [.commits, .progress],
                3: [.commits, .progress],
                5: [.commits, .overlap, .progress],
                6: [.commits, .progress],
                7: [.commits, .progress],
                8: [.commits, .progress],
                9: [.commits, .progress],
                10: [.commits, .fetches, .progress],
                11: [.fetches],
                12: [.commits, .progress],
                13: [.commits, .progress],
                14: [.commits, .progress],
                15: [.commits, .progress],
            ]),
            "1 枚ごとに保存する作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F3）：窓に分けず、最後に 1 回だけ保存する作りでは赤になる（要件12.2）。
    /// 場面15 は、書くのが 2 つ目の窓の写真だけなので、保存のまとめ方は本物と同じになり、流れだけが赤になる
    func testScannerPositiveControlSingleCommitAtEndFails() async {
        let problems = await Self.problems(.commitsOnceAtEnd)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([
                2: [.commits, .progress],
                3: [.commits, .progress],
                7: [.commits, .progress],
                10: [.records, .commits, .fetches, .progress],
                11: [.fetches],
                13: [.commits, .progress],
                15: [.progress],
            ]),
            "最後に 1 回だけ保存する作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F4）：保存する枚数に足りない窓（余り）を保存も数えもしない作りでは赤になる。
    /// 場面16 は、はじめの記録と書く記録が等しいので、記録は本物と同じになる（保存と流れだけが赤）
    func testScannerPositiveControlShortWindowDroppedFails() async {
        let problems = await Self.problems(.dropsShortWindow)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([
                1: [.records, .commits, .progress],
                2: [.records, .commits, .progress],
                5: [.records, .commits, .progress],
                6: [.records, .commits, .progress],
                8: [.records, .commits, .progress],
                9: [.records, .commits, .progress],
                12: [.records, .commits, .progress],
                13: [.records, .commits, .progress],
                14: [.records, .commits, .progress],
                16: [.commits, .progress],
            ]),
            "余りの窓を保存しない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F5）：同時に 2 枚以上のとき、上限を見ずに窓の全部を同時に判定する作りでは赤になる（要件12.2）
    func testScannerPositiveControlConcurrencyLimitIgnoredFails() async {
        let problems = await Self.problems(.ignoresConcurrencyLimit)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([5: [.overlap]]),
            "同時数の上限を見ない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F6）：いつも 1 枚ずつ判定する作りでは赤になる
    func testScannerPositiveControlAlwaysOneAtATimeFails() async {
        let problems = await Self.problems(.alwaysOneAtATime)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([5: [.overlap]]),
            "いつも 1 枚ずつ判定する作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 記録の合わせ方・並び・時計・取り出しの引数

    /// 陽性対照（F7）：記録を読むが使わず、新しい記録を作る作りでは赤になる（タスク10.3・要件10.8）。
    /// 読んだ記録は、書くかどうかを決めるのにも使わないので、場面12・15 では判定済みの記録を新しい未処理の記録で上書きする
    func testScannerPositiveControlRecordsNotMergedFails() async {
        let problems = await Self.problems(.ignoresRecords)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([
                6: [.records],
                7: [.records],
                12: [.records, .commits],
                15: [.records, .commits],
            ]),
            "記録と合わせない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F8）：始めに 1 回だけ全部の記録を読み、それで合わせる作りでは赤になる
    /// （途中で書かれた除外を古い値で戻す・読めないと何も取り出さずに止まる）
    func testScannerPositiveControlRecordsReadOnceAtStartFails() async {
        let problems = await Self.problems(.readsRecordsOnceAtStart)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([7: [.records], 11: [.fetches]]),
            "始めに 1 回だけ読んだ記録で合わせる作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F9）：対象を識別子の順に並べ替える作りでは赤になる（要件5.13 の新しい順を崩す）
    func testScannerPositiveControlSortedByIdentifierFails() async {
        let problems = await Self.problems(.sortsByIdentifier)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([1: [.fetches], 8: [.fetches], 12: [.fetches], 14: [.fetches]]),
            "識別子の順に並べ替える作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F10）：渡した時計を使わず、今の時刻で記録を書く作りでは赤になる
    func testScannerPositiveControlClockIgnoredFails() async {
        let problems = await Self.problems(.ignoresClock)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([
                1: [.records],
                2: [.records],
                3: [.records],
                5: [.records],
                6: [.records],
                7: [.records],
                8: [.records],
                9: [.records],
                10: [.records],
                12: [.records],
                13: [.records],
                14: [.records],
                15: [.records],
                16: [.records],
            ]),
            "渡した時計を使わない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F11）：取り出しの引数を決めた値（長辺 768・縮小版を許す）にする作りでは赤になる
    func testScannerPositiveControlFixedFetchArgumentsFails() async {
        let problems = await Self.problems(.fixedFetchArguments)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([9: [.fetches]]),
            "取り出しの引数を決め打ちする作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 対象の扱い

    /// 陽性対照（F12）：対象が空でも、空の保存を 1 回して running を流す作りでは赤になる
    func testScannerPositiveControlEmptyTargetsCommittedFails() async {
        let problems = await Self.problems(.commitsWhenEmpty)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([4: [.commits, .progress]]),
            "対象が空でも保存する作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F13）：始めに全部の記録を読み、規則の scanTargets で対象を選び直す作りでは赤になる
    /// （選び直した並びを対象として回す。合わせるのは本物と同じく窓ごとに読んだ記録）。
    /// 案の表では場面7 も赤だった。1 か所だけ壊すと、場面7 の対象（記録なし 3 枚と、今の版で編集の印つきの 1 枚）は
    /// 全部選び直しに残るので、ここでは赤にしていない。場面12・15 は古い版で判定済みの写真が対象から落ちる
    /// （書かない写真なので、記録と保存のまとめ方は本物と同じになる）。場面16 は今の版で判定済み・印なしの写真が落ち、
    /// 何も取り出さずに終える（記録ははじめのままで、本物が書く記録と等しいので、記録は赤にならない）
    func testScannerPositiveControlTargetsReselectedFails() async {
        let problems = await Self.problems(.reselectsTargets)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([
                6: [.records, .commits, .fetches, .progress],
                8: [.records, .commits, .fetches, .progress],
                11: [.fetches],
                12: [.fetches, .progress],
                15: [.fetches, .progress],
                16: [.commits, .fetches, .progress],
            ]),
            "対象を選び直す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F14）：判定の前に、今もある写真かを確かめる（読み取りの口を余計に呼ぶ）作りでは赤になる
    func testScannerPositiveControlExistenceCheckedFails() async {
        let problems = await Self.problems(.checksExistence)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([
                1: [.fetches],
                2: [.fetches],
                3: [.fetches],
                4: [.fetches],
                5: [.fetches],
                6: [.fetches],
                7: [.fetches],
                8: [.fetches],
                9: [.fetches],
                10: [.fetches],
                11: [.fetches],
                12: [.fetches],
                13: [.fetches],
                14: [.fetches],
                15: [.fetches],
                16: [.fetches],
            ]),
            "今もある写真を確かめる作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 流れ

    /// 陽性対照（F15）：回し終えても completed を流さない作りでは赤になる
    func testScannerPositiveControlCompletedOmittedFails() async {
        let problems = await Self.problems(.omitsCompleted)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([
                1: [.progress],
                2: [.progress],
                3: [.progress],
                4: [.progress],
                5: [.progress],
                6: [.progress],
                7: [.progress],
                8: [.progress],
                9: [.progress],
                12: [.progress],
                13: [.progress],
                14: [.progress],
                15: [.progress],
                16: [.progress],
            ]),
            "completed を流さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F16）：窓を終えるたびに、総数をその窓の枚数で置き換える作りでは赤になる
    func testScannerPositiveControlTotalFromWindowFails() async {
        let problems = await Self.problems(.totalFromWindow)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([
                2: [.progress],
                3: [.progress],
                7: [.progress],
                10: [.progress],
                13: [.progress],
                15: [.progress],
            ]),
            "総数を窓の枚数にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F17）：保存に失敗しても次の窓へ進む作り（最後に stopped を流す）では赤になる
    func testScannerPositiveControlContinuesAfterSaveFailureFails() async {
        let problems = await Self.problems(.continuesAfterSaveFailure)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([10: [.fetches]]),
            "保存の失敗の後も進む作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F18）：保存に失敗したら completed で終える作りでは赤になる
    func testScannerPositiveControlCompletesAfterSaveFailureFails() async {
        let problems = await Self.problems(.completesAfterSaveFailure)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([10: [.progress]]),
            "保存の失敗を completed にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F19）：読めない記録を空の一覧として合わせて進む作りでは赤になる（除外が消える）
    func testScannerPositiveControlUnreadableRecordsAsEmptyFails() async {
        let problems = await Self.problems(.unreadableAsEmpty)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([11: [.records, .commits, .fetches, .progress]]),
            "読めない記録を空として合わせる作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F20）：進み具合の種類を初回に決め打ちする作りでは赤になる
    func testScannerPositiveControlKindFixedInitialFails() async {
        let problems = await Self.problems(.kindFixedInitial)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([
                6: [.progress],
                7: [.progress],
                12: [.progress],
                14: [.progress],
                15: [.progress],
            ]),
            "種類を決め打ちする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F21）：保留を空に数える作りでは赤になる
    func testScannerPositiveControlHoldCountedAsSkyFails() async {
        let problems = await Self.problems(.holdCountedAsSky)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([1: [.progress], 6: [.progress], 12: [.progress], 15: [.progress]]),
            "保留を空に数える作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 未処理（場面12〜15・タスク11.3）

    /// 陽性対照（F22）：取り出せない写真が出たら、その窓の判定を保存せずに stopped(nil) で終える作りでは赤になる
    /// （タスクの「失敗するとスキャンごと止める作り」。許可の不足も取り出せない写真に入る）
    func testScannerPositiveControlStopsOnUnfetchableFails() async {
        let problems = await Self.problems(.stopsOnUnfetchable)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([
                12: [.records, .commits, .fetches, .progress],
                13: [.records, .commits, .fetches, .progress],
                14: [.records, .commits, .fetches, .progress],
                15: [.records, .commits, .fetches, .progress],
            ]),
            "取り出せない写真で止まる作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F24）：判定器が投げたら、その窓の判定を保存せずに stopped(nil) で終える作りでは赤になる
    /// （タスクの「失敗するとスキャンごと止める作り」）
    func testScannerPositiveControlStopsOnClassifierFailureFails() async {
        let problems = await Self.problems(.stopsOnClassifierFailure)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([12: [.records, .commits, .fetches, .progress]]),
            "判定器の失敗で止まる作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F25）：判定器が投げた写真を、非該当として記録して数える作りでは赤になる。
    /// 本物も p03 を（未処理として）書くので、保存のまとめ方は本物と同じになる
    func testScannerPositiveControlClassifierFailureAsNonSkyFails() async {
        let problems = await Self.problems(.classifierFailureAsNonSky)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([12: [.records, .progress]]),
            "判定器の失敗を非該当にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F26）：未処理の写真も、判定した数に数える作りでは赤になる（未処理の件数は本物と同じに数える）
    func testScannerPositiveControlPendingCountedAsJudgedFails() async {
        let problems = await Self.problems(.countsPendingAsJudged)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([12: [.progress], 13: [.progress], 14: [.progress], 15: [.progress]]),
            "未処理も判定した数に数える作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F27）：判定済みの記録に未処理が来ても、規則の返した記録（前の記録のまま）を保存に入れ直す作りでは赤になる
    /// （同じ記録を書き直さない・タスク11.2 からの申し送り③。記録の中身は変わらないので、保存のまとめ方だけが赤になる）
    func testScannerPositiveControlUnfetchableRecordsRewrittenFails() async {
        let problems = await Self.problems(.rewritesUnfetchableRecords)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([12: [.commits], 15: [.commits]]),
            "取り出せない写真の記録を書き直す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F28）：未処理を記録に書かない作り（タスク11.2 の作り。数えることと流れは本物と同じ）では赤になる
    func testScannerPositiveControlPendingNotWrittenFails() async {
        let problems = await Self.problems(.skipsPendingWrites)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([
                12: [.records, .commits],
                13: [.records, .commits],
                14: [.records, .commits],
            ]),
            "未処理を記録に書かない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F29）：端末に無い（iCloud にしか無い）写真を、取り出しの失敗にする作りでは赤になる（理由の取り違え）
    func testScannerPositiveControlICloudAsLoadFailedFails() async {
        let problems = await Self.problems(.iCloudAsLoadFailed)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([12: [.records, .progress], 15: [.progress]]),
            "端末に無いを取り出しの失敗にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F30）：許可の不足を、取り出しの失敗にする作りでは赤になる（理由の取り違え）
    func testScannerPositiveControlPermissionAsLoadFailedFails() async {
        let problems = await Self.problems(.permissionAsLoadFailed)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([13: [.records, .progress]]),
            "許可の不足を取り出しの失敗にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F31）：判定器が投げた写真を、端末に無いにする作りでは赤になる（理由の取り違え）
    func testScannerPositiveControlClassifierFailureAsICloudFails() async {
        let problems = await Self.problems(.classifierFailureAsICloud)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([12: [.records, .progress]]),
            "判定器の失敗を端末に無いにする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F32）：許可の不足が出たら、その窓の判定を保存せずに stopped(nil) で終える作りでは赤になる
    /// （タスク11.4 の「許可の低下で止める」の先取り。止め方は F22 と同じで、許可の不足だけに効かせる。
    /// 途中の 1 枚を「途中で止まった」にする・それまでの判定を保つ、という 11.4 の止め方の細部は写していない）
    func testScannerPositiveControlStopsOnPermissionChangeFails() async {
        let problems = await Self.problems(.stopsOnPermissionChange)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([13: [.records, .commits, .fetches, .progress]]),
            "許可の不足で止まる作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F33）：未処理を数えない（未処理の件数の辞書を空のままにする）作りでは赤になる（要件5.4・6.4）
    func testScannerPositiveControlPendingNotCountedFails() async {
        let problems = await Self.problems(.omitsPendingCounts)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([12: [.progress], 13: [.progress], 14: [.progress], 15: [.progress]]),
            "未処理を数えない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F34）：未処理を、この回の結果でなく、合わせた後の記録の方から数える作りでは赤になる
    /// （判定済みの記録のまま残った写真を数えない。タスク11.2 からの申し送り①）
    func testScannerPositiveControlPendingCountedFromRecordsFails() async {
        let problems = await Self.problems(.countsPendingFromRecords)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([12: [.progress], 15: [.progress]]),
            "未処理を記録の方から数える作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F35）：書く記録の無い窓では、進み具合を流さない作り（数えることは本物と同じ）では赤になる
    func testScannerPositiveControlProgressSkippedWithoutWritesFails() async {
        let problems = await Self.problems(.skipsProgressWithoutWrites)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([15: [.progress]]),
            "書く記録の無い窓で流さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F36）：0 件の理由も未処理の件数の辞書に入れる作りでは赤になる。流れが出る全部の場面で赤になる
    func testScannerPositiveControlZeroReasonsListedFails() async {
        let problems = await Self.problems(.listsZeroReasons)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([
                1: [.progress],
                2: [.progress],
                3: [.progress],
                4: [.progress],
                5: [.progress],
                6: [.progress],
                7: [.progress],
                8: [.progress],
                9: [.progress],
                10: [.progress],
                11: [.progress],
                12: [.progress],
                13: [.progress],
                14: [.progress],
                15: [.progress],
                16: [.progress],
            ]),
            "0 件の理由も入れる作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F37）：未処理を書かない条件を「今の記録が判定済み」でなく「今の記録がある」で決める作りでは赤になる
    /// （未処理→未処理の理由と時刻を書き換えない）
    func testScannerPositiveControlPendingSkippedOnAnyRecordFails() async {
        let problems = await Self.problems(.skipsPendingOnAnyRecord)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([14: [.records, .commits]]),
            "記録があれば未処理を書かない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F38）：取り出しの失敗のうち PhotoKit の中断の種類を、「途中で止まった」の未処理にする作りでは赤になる
    /// （途中で止まったはタスク11.4 の止め方だけが使う）
    func testScannerPositiveControlOperationInterruptedAsInterruptedFails() async {
        let problems = await Self.problems(.operationInterruptedAsInterrupted)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([14: [.records, .progress]]),
            "PhotoKit の中断を途中で止まったにする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F39）：窓を、記録を読む前・保存の前に数える作りでは赤になる
    /// （読めない・保存できない窓まで数えてしまう。その窓は数えない決め事・タスク11.3）。
    /// 読みと保存が通る窓では、数える時が違っても流れる値は同じなので、赤になるのは失敗のある場面10・11 だけ
    func testScannerPositiveControlCountedBeforeSaveFails() async {
        let problems = await Self.problems(.countsBeforeSave)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([10: [.progress], 11: [.progress]]),
            "保存の前に数える作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F40）：合わせた記録が今の記録と等しければ書かない（書かない条件を記録の等しさで決める）作りでは赤になる。
    /// 判定済みの記録に未処理が来たときも、規則が記録をそのまま返すので等しくなり、本物と同じく書かない。
    /// 違いが出るのは、判定し直して同じ結果になった記録（場面16）だけ。記録の中身は変わらないので、保存のまとめ方だけが赤になる
    func testScannerPositiveControlEqualRecordSkippedFails() async {
        let problems = await Self.problems(.skipsEqualRecords)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([16: [.commits]]),
            "記録が等しければ書かない作りでは確かめが失敗するはず"
        )
    }
}

// MARK: - 壊した作り

/// スキャンを 1 か所だけ壊した作り。本物（SkyPhotoScanner）と同じ流れの写しで、壊す所だけを flaw で切り替える
private struct FlawedPhotoScanner: SkyScannerUnderTest {
    /// 壊す所（番号は承認された案の F1〜F27・タスク11.3 の F28〜F40。F23 は消した）
    enum Flaw: Sendable {
        /// F1：保存のたびに、その窓の空の写真を、記録のアルバム ID のアルバムへ加える（ID が無ければ書かない）
        case writesAlbum
        /// F2：1 枚ごとに保存する
        case commitsEachPhoto
        /// F3：窓に分けず、最後に 1 回だけ保存する
        case commitsOnceAtEnd
        /// F4：保存する枚数に足りない窓（余り）を、保存も数えもしない
        case dropsShortWindow
        /// F5：同時に 2 枚以上のとき、上限を見ずに窓の全部を同時に判定する
        case ignoresConcurrencyLimit
        /// F6：いつも 1 枚ずつ判定する
        case alwaysOneAtATime
        /// F7：記録を読むが使わず（合わせるのにも、書くかどうかを決めるのにも）、新しい記録を作る
        case ignoresRecords
        /// F8：始めに 1 回だけ全部の記録を読み、それで合わせる（窓ごとには読まない）
        case readsRecordsOnceAtStart
        /// F9：対象を識別子の順に並べ替える
        case sortsByIdentifier
        /// F10：渡した時計を使わず、今の時刻で書く
        case ignoresClock
        /// F11：取り出しの引数を決めた値（長辺 768・縮小版を許す）にする
        case fixedFetchArguments
        /// F12：対象が空でも、空の保存を 1 回して running を流す
        case commitsWhenEmpty
        /// F13：始めに全部の記録を読み、規則の scanTargets で対象を選び直す（選び直した並びを対象として回す）
        case reselectsTargets
        /// F14：判定の前に、今もある写真かを読み取りの口で確かめ、無い写真を飛ばす
        case checksExistence
        /// F15：回し終えても completed を流さない（流れは閉じる）
        case omitsCompleted
        /// F16：窓を終えるたびに、総数をその窓の枚数で置き換える
        case totalFromWindow
        /// F17：保存に失敗しても次の窓へ進み、最後に stopped(最初の失敗) を流す
        case continuesAfterSaveFailure
        /// F18：保存に失敗したら、completed を流して終える
        case completesAfterSaveFailure
        /// F19：記録を読めなければ、空の一覧として合わせて進む
        case unreadableAsEmpty
        /// F20：進み具合の種類を、いつも初回にする
        case kindFixedInitial
        /// F21：保留を空に数える
        case holdCountedAsSky
        /// F22：取り出せない写真（端末に無い・取り出しの失敗・許可の不足）が出たら、その窓の判定を保存せずに stopped(nil) で終える
        case stopsOnUnfetchable
        /// F24：判定器が投げたら、その窓の判定を保存せずに stopped(nil) で終える
        case stopsOnClassifierFailure
        /// F25：判定器が投げた写真を、非該当として記録し、非該当に数える
        case classifierFailureAsNonSky
        /// F26：未処理の写真も、判定した数に数える（未処理の件数は本物と同じに数える）
        case countsPendingAsJudged
        /// F27：判定済みの記録に未処理が来ても、規則の返した記録（前の記録のまま）を保存に入れる
        case rewritesUnfetchableRecords
        /// F28：未処理を記録に書かない（タスク11.2 の作り。数えることと流れは本物と同じ）
        case skipsPendingWrites
        /// F29：端末に無い写真を、取り出しの失敗の未処理にする
        case iCloudAsLoadFailed
        /// F30：許可の不足を、取り出しの失敗の未処理にする
        case permissionAsLoadFailed
        /// F31：判定器が投げた写真を、端末に無いの未処理にする
        case classifierFailureAsICloud
        /// F32：許可の不足が出たら、その窓の判定を保存せずに stopped(nil) で終える（タスク11.4 の先取り）
        case stopsOnPermissionChange
        /// F33：未処理を数えない（未処理の件数の辞書を空のままにする）
        case omitsPendingCounts
        /// F34：未処理を、合わせた後の記録の方から数える（判定済みの記録のまま残った写真を数えない）
        case countsPendingFromRecords
        /// F35：書く記録の無い窓では、進み具合を流さない（数えることは本物と同じ）
        case skipsProgressWithoutWrites
        /// F36：0 件の理由も、未処理の件数の辞書に入れる
        case listsZeroReasons
        /// F37：未処理を書かない条件を、「今の記録が判定済み」でなく「今の記録がある」で決める
        case skipsPendingOnAnyRecord
        /// F38：取り出しの失敗のうち PhotoKit の中断の種類を、「途中で止まった」の未処理にする
        case operationInterruptedAsInterrupted
        /// F39：窓を数えるのを、記録を読む前・保存の前に移す（読めない・保存できない窓も数える）
        case countsBeforeSave
        /// F40：合わせた記録が今の記録と等しければ書かない（書かない条件を記録の等しさで決める）
        case skipsEqualRecords
    }

    let ports: SkyScannerPorts
    let flaw: Flaw

    func start(kind: SkyScanKind, targets: [SkyPhotoID]) async -> AsyncStream<SkyScanProgress> {
        AsyncStream { continuation in
            Task {
                await run(kind: kind, targets: targets, continuation: continuation)
            }
        }
    }

    // MARK: 中身

    /// 1 枚の取り出しと判定の結果（取り出しの結果をそのまま残し、未処理の理由への写し方は outcome(of:) で決める）
    private enum PhotoResult: Sendable {
        case judged(SkyJudgeOutcome)
        case inCloudOnly
        case fetchFailed(SkyAlbumError)
        case classifierFailed
    }

    /// 窓の 1 枚（写真と、合わせる結果）
    private struct Source {
        let id: SkyPhotoID
        let outcome: SkyJudgeOutcome
    }

    /// 数え上げ（本物と同じ。総数は F16 で書き換えるので var。F36 は 0 件の理由も入れる）
    private struct Tally {
        let kind: SkyScanKind
        var total: Int
        let listsZeroReasons: Bool
        var judged = 0
        var sky = 0
        var hold = 0
        var nonSky = 0
        var pending: [SkyPendingReason: Int] = [:]

        /// 判定済みを数える（F21 は保留を空に数える）
        mutating func countJudged(_ classification: SkyClassification, holdAsSky: Bool) {
            judged += 1
            switch classification.verdict {
            case .sky:
                sky += 1
            case .hold:
                if holdAsSky {
                    sky += 1
                } else {
                    hold += 1
                }
            case .nonSky:
                nonSky += 1
            }
        }

        /// 未処理を理由ごとに数える
        mutating func countPending(_ reason: SkyPendingReason) {
            pending[reason, default: 0] += 1
        }

        func progress(_ phase: SkyScanPhase) -> SkyScanProgress {
            var reasons = pending
            if listsZeroReasons {
                for reason in SkyPendingReason.allCases where reasons[reason] == nil {
                    reasons[reason] = 0
                }
            }
            return SkyScanProgress(
                kind: kind, total: total, judged: judged, sky: sky, hold: hold, nonSky: nonSky,
                pending: reasons, phase: phase
            )
        }
    }

    /// 本物と同じ流れ（窓ごとに「判定 → 記録を読む → 合わせる → 書く記録があれば 1 回保存 → 数える → running」）に、
    /// 壊す所を差し込んだもの
    private func run(
        kind: SkyScanKind,
        targets given: [SkyPhotoID],
        continuation: AsyncStream<SkyScanProgress>.Continuation
    ) async {
        defer { continuation.finish() }

        let reportedKind = flaw == .kindFixedInitial ? SkyScanKind.initial : kind
        let listsZeroReasons = flaw == .listsZeroReasons
        var targets = given
        if flaw == .sortsByIdentifier {
            targets.sort { $0.rawValue < $1.rawValue }
        }

        // F8・F13：始めに全部の記録を 1 回読む（読めなければ、何も取り出さずに止まる）
        var startIndex: SkyRecordIndex = [:]
        if flaw == .readsRecordsOnceAtStart || flaw == .reselectsTargets {
            do {
                startIndex = try await SkyFixture.index(ports.store.records(.all))
            } catch {
                let stopped = SkyScanPhase.stopped(Self.featureError(error, otherwise: .storeUnreadable))
                let empty = Tally(kind: reportedKind, total: targets.count, listsZeroReasons: listsZeroReasons)
                continuation.yield(empty.progress(stopped))
                return
            }
        }
        if flaw == .reselectsTargets {
            targets = SkyAlbumRules.scanTargets(library: targets, records: startIndex, version: ports.classifier.version)
        }
        if flaw == .checksExistence {
            let existing = await (try? ports.library.existingIDs(among: Set(targets))) ?? Set(targets)
            targets = targets.filter { existing.contains($0) }
        }

        var tally = Tally(kind: reportedKind, total: targets.count, listsZeroReasons: listsZeroReasons)
        if flaw == .commitsWhenEmpty, targets.isEmpty {
            try? await ports.store.commit(SkyRecordBatch())
            continuation.yield(tally.progress(.running))
        }

        let size: Int = switch flaw {
        case .commitsEachPhoto: 1
        case .commitsOnceAtEnd: max(1, targets.count)
        default: ports.policy.commitEvery
        }
        var deferredFailure: SkyAlbumError?
        for window in Self.windows(of: targets, size: size) {
            let judging = await judge(window)
            if judging.interrupted {
                // F22・F24・F32：その窓の判定を保存せずに終える
                continuation.yield(tally.progress(.stopped(nil)))
                return
            }
            if flaw == .dropsShortWindow, window.count < ports.policy.commitEvery {
                continue
            }

            // 窓の全部の写真の結果（判定済みか未処理）を、窓の並びのまま集める
            var sources: [Source] = []
            for (offset, id) in window.enumerated() {
                if let result = judging.results[offset] {
                    sources.append(Source(id: id, outcome: outcome(of: result)))
                }
            }

            // F39：記録を読む前・保存の前に数える
            if flaw == .countsBeforeSave {
                count(sources, into: &tally)
            }

            // 窓の全部の写真の記録を読む（F8 は始めに読んだもの）
            var index: SkyRecordIndex = [:]
            if flaw == .readsRecordsOnceAtStart {
                index = startIndex
            } else {
                do {
                    index = try await SkyFixture.index(ports.store.records(.ids(Set(sources.map(\.id)))))
                } catch {
                    // F19 は読めなくても空の一覧のまま進む
                    if flaw != .unreadableAsEmpty {
                        continuation.yield(tally.progress(.stopped(Self.featureError(error, otherwise: .storeUnreadable))))
                        return
                    }
                }
            }

            // 合わせる（F7 は読んだ記録を、合わせるのにも、書くかどうかを決めるのにも使わない）
            let date = flaw == .ignoresClock ? Date() : ports.now()
            let known: SkyRecordIndex = flaw == .ignoresRecords ? [:] : index
            var upserts: [SkyPhotoRecord] = []
            // F34：合わせた後の記録の未処理の理由
            var mergedPendingReasons: [SkyPendingReason] = []
            for source in sources {
                let merged = SkyAlbumRules.mergeJudgement(source.outcome, for: source.id, in: known, at: date)
                if case let .pending(reason) = merged.outcome {
                    mergedPendingReasons.append(reason)
                }
                if skipsWrite(source.outcome, merged: merged, current: known[source.id]) {
                    continue
                }
                upserts.append(merged)
            }

            // 書く記録がある窓だけ保存する
            if !upserts.isEmpty {
                do {
                    try await ports.store.commit(SkyRecordBatch(upserts: upserts))
                } catch {
                    let failure = Self.featureError(error, otherwise: .saveFailed)
                    switch flaw {
                    case .continuesAfterSaveFailure:
                        if deferredFailure == nil {
                            deferredFailure = failure
                        }
                        continue
                    case .completesAfterSaveFailure:
                        continuation.yield(tally.progress(.completed))
                        return
                    default:
                        continuation.yield(tally.progress(.stopped(failure)))
                        return
                    }
                }

                // F1：記録にアルバム ID があれば、その窓の空の写真をアルバムへ加える
                if flaw == .writesAlbum, let albumID = try? await ports.store.loadState().albumID {
                    let skyIDs = sources.filter { Self.isSky($0.outcome) }.map(\.id)
                    _ = try? await ports.library.add(skyIDs, to: albumID)
                }
            }

            // 数える（読めて、要るなら保存できた後。F39 は上で数え済み）
            if flaw != .countsBeforeSave {
                count(sources, into: &tally)
            }
            if flaw == .countsPendingFromRecords {
                for reason in mergedPendingReasons {
                    tally.countPending(reason)
                }
            }
            if flaw == .totalFromWindow {
                tally.total = window.count
            }
            // F35：書く記録の無い窓では流さない
            if flaw == .skipsProgressWithoutWrites, upserts.isEmpty {
                continue
            }
            continuation.yield(tally.progress(.running))
        }

        if let deferredFailure {
            continuation.yield(tally.progress(.stopped(deferredFailure)))
        } else if flaw != .omitsCompleted {
            continuation.yield(tally.progress(.completed))
        }
    }

    /// 1 枚の結果を、合わせる結果にする
    ///
    /// 本物の写し方：端末に無い → iCloudOnly ／ 許可の不足 → permissionChanged ／ そのほかの取り出しの失敗 → loadFailed ／
    /// 判定器が投げた → loadFailed。F25・F29〜F31・F38 は写し方を壊す
    private func outcome(of result: PhotoResult) -> SkyJudgeOutcome {
        switch result {
        case let .judged(outcome):
            return outcome
        case .inCloudOnly:
            return .pending(flaw == .iCloudAsLoadFailed ? .loadFailed : .iCloudOnly)
        case let .fetchFailed(error):
            if case .permissionInsufficient = error {
                return .pending(flaw == .permissionAsLoadFailed ? .loadFailed : .permissionChanged)
            }
            if flaw == .operationInterruptedAsInterrupted, error == .loadFailed(.operationInterrupted) {
                return .pending(.interrupted)
            }
            return .pending(.loadFailed)
        case .classifierFailed:
            switch flaw {
            case .classifierFailureAsNonSky:
                return .judged(SkyClassification(verdict: .nonSky, isHighConfidence: false), ports.classifier.version)
            case .classifierFailureAsICloud:
                return .pending(.iCloudOnly)
            default:
                return .pending(.loadFailed)
            }
        }
    }

    /// 窓の写真の結果を数える（F21・F26・F33・F34 は数え方を壊す。F34 の記録からの数え上げは run の中で別に足す）
    private func count(_ sources: [Source], into tally: inout Tally) {
        for source in sources {
            switch source.outcome {
            case let .judged(classification, _):
                tally.countJudged(classification, holdAsSky: flaw == .holdCountedAsSky)
            case let .pending(reason):
                if flaw == .countsPendingAsJudged {
                    tally.judged += 1
                }
                if flaw != .omitsPendingCounts, flaw != .countsPendingFromRecords {
                    tally.countPending(reason)
                }
            }
        }
    }

    /// 書かずに今の記録を残すか
    ///
    /// 本物：結果が未処理で、今の記録が判定済みなら書かない。F27 はいつも書く・F28 は未処理をいつも書かない・
    /// F37 は今の記録があれば書かない・F40 は合わせた記録が今の記録と等しければ書かない（結果が判定済みでも）
    private func skipsWrite(_ outcome: SkyJudgeOutcome, merged: SkyPhotoRecord, current: SkyPhotoRecord?) -> Bool {
        // F40：記録の等しさで決める
        if flaw == .skipsEqualRecords {
            return merged == current
        }
        guard case .pending = outcome else {
            return false
        }
        switch flaw {
        case .rewritesUnfetchableRecords:
            return false
        case .skipsPendingWrites:
            return true
        case .skipsPendingOnAnyRecord:
            return current != nil
        default:
            guard let current, case .judged = current.outcome else {
                return false
            }
            return true
        }
    }

    /// 窓の写真を、同時数の上限まで判定する（F5・F6 は上限、F11 は取り出しの引数、F22・F24・F32 は途中で止めるかを変える）
    private func judge(_ window: [SkyPhotoID]) async -> (results: [PhotoResult?], interrupted: Bool) {
        let policyLimit = max(1, ports.policy.maxConcurrent)
        let limit: Int = switch flaw {
        case .alwaysOneAtATime: 1
        case .ignoresConcurrencyLimit: ports.policy.maxConcurrent >= 2 ? max(1, window.count) : policyLimit
        default: policyLimit
        }
        let longSide = flaw == .fixedFetchArguments ? 768 : ports.classifier.inputLongSide
        let acceptsDegraded = flaw == .fixedFetchArguments ? true : ports.policy.acceptsDegraded
        let library = ports.library
        let classifier = ports.classifier
        let flaw = self.flaw

        return await withTaskGroup(
            of: (Int, PhotoResult).self,
            returning: (results: [PhotoResult?], interrupted: Bool).self
        ) { group in
            var results = [PhotoResult?](repeating: nil, count: window.count)
            var next = 0
            var interrupted = false
            while next < min(limit, window.count) {
                let offset = next
                let id = window[offset]
                group.addTask {
                    let result = await Self.fetchAndJudge(
                        id, library: library, classifier: classifier, longSide: longSide, acceptsDegraded: acceptsDegraded
                    )
                    return (offset, result)
                }
                next += 1
            }
            while let finished = await group.next() {
                results[finished.0] = finished.1
                if Self.interrupts(finished.1, flaw: flaw) {
                    interrupted = true
                }
                if !interrupted, next < window.count {
                    let offset = next
                    let id = window[offset]
                    group.addTask {
                        let result = await Self.fetchAndJudge(
                            id, library: library, classifier: classifier, longSide: longSide, acceptsDegraded: acceptsDegraded
                        )
                        return (offset, result)
                    }
                    next += 1
                }
            }
            return (results: results, interrupted: interrupted)
        }
    }

    /// 1 枚を取り出して判定する（取り出しの結果と、判定器が投げたことをそのまま残す）
    private static func fetchAndJudge(
        _ id: SkyPhotoID,
        library: FakeSkyLibrary,
        classifier: FakeSkyClassifier,
        longSide: Int,
        acceptsDegraded: Bool
    ) async -> PhotoResult {
        switch await library.classificationImage(for: id, longSide: longSide, acceptsDegraded: acceptsDegraded) {
        case let .image(image):
            do {
                let outcome = try await classifier.judge(image)
                return .judged(outcome)
            } catch {
                return .classifierFailed
            }
        case .inCloudOnly:
            return .inCloudOnly
        case let .failed(error):
            return .fetchFailed(error)
        }
    }

    /// F22・F24・F32：この結果で窓の判定を止めるか
    private static func interrupts(_ result: PhotoResult, flaw: Flaw) -> Bool {
        switch (flaw, result) {
        case (.stopsOnUnfetchable, .inCloudOnly),
             (.stopsOnUnfetchable, .fetchFailed(_)),
             (.stopsOnClassifierFailure, .classifierFailed),
             (.stopsOnPermissionChange, .fetchFailed(.permissionInsufficient(_))):
            true
        default:
            false
        }
    }

    /// 判定が空か
    private static func isSky(_ outcome: SkyJudgeOutcome) -> Bool {
        if case let .judged(classification, _) = outcome {
            return classification.verdict == .sky
        }
        return false
    }

    /// 対象を size 枚ずつの窓に分ける（本物と同じ）
    private static func windows(of targets: [SkyPhotoID], size: Int) -> [[SkyPhotoID]] {
        let step = max(1, size)
        return stride(from: 0, to: targets.count, by: step).map { start in
            Array(targets[start ..< min(start + step, targets.count)])
        }
    }

    /// 記録の口のエラーを本機能のエラーにする（本物と同じ）
    private static func featureError(_ error: Error, otherwise fallback: SkyAlbumError) -> SkyAlbumError {
        (error as? SkyAlbumError) ?? fallback
    }
}
