//
//  SkyPhotoScannerPositiveControlTests.swift ⭐️
//  SoramoyouTests
//
//  空写真の自動アルバムのスキャンの陽性対照（Kiro sky-photo-auto-album タスク11.2・タスク11.3・タスク11.4・要件16.11）
//
//  - スキャンを 1 か所だけ壊した作り（FlawedPhotoScanner）を、本物と同じ台本（SkyScannerScript）に流す
//  - 見つけた破れが、壊した所の場面と項目の分とぴったり同じで、本物の確かめ（破れが空）が XCTExpectFailure の中で
//    赤になることを見る（SkyRuleTable.assertFlawCaught）。期待の破れは、流す前に場面のデータから 1 マスずつ読んで決めた
//  - 壊した作りは、本物と同じ流れの写し 1 本（actor と、走りごとの印）で、壊す所だけを Flaw で切り替える。このファイルの中だけに置く
//    （出荷版に切り替えの旗を置かない）。Flaw の番号は、承認された案の F1〜F27（タスク11.2）と、F28〜F40（タスク11.3）と、
//    F41〜F65（タスク11.4）。F23（取り出せない写真を未処理として書く）はタスク11.3 で、F32（許可の不足で止める）はタスク11.4 で
//    本物の振る舞いになったので消した（番号は詰めない）。
//    F28〜F36 はタスク11.3 の指示の一覧、F37・F38 は決め方を直に確かめるため、F39・F40 は赤の無かった決め事を赤にするために足した。
//    F41・F42 はタスク11.4 の指定、F43〜F45 は利用者の決定（①中断＝pausedByUser で閉じる・②気づいた 1 枚は permissionChanged）の裏、
//    F46〜F62 はタスク11.4 の決め事を 1 つずつ破ったもの。F63・F64 は、テストの後に足した場面31・32 の決め事
//    （走っていないときの pause()・stop() は何もしない・止める知らせは最初の 1 つだけ）を赤にするために足した。
//    F65 は、場面36 の決め事（先に知らせの流れを取ってから温度を読む）を赤にするために足した
//  - 場面5 の待ち（本物の作りで 1 回およそ 2 秒）が、陽性対照ごとに流れる。上限（1 秒）に当たる壊した作りと場面は、
//    F2・F6 の場面29・30（2 枚がそろわない）、F51 の場面30（取り消しを待つ。約 2 秒）、F58・F62 の場面27・34、
//    F47 の場面23・F48 の場面24・F53 の場面21・22・36・F46 の場面33（流れが閉じないので、最後の操作から 1 秒で打ち切る）。
//    合わせて約 16 秒。本物は当たらない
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

    /// 期待の破れを、場面の順・項目の順に並べる（台本が破れを集める順と同じ。流れが閉じない場面は、項目の後ろに足す）
    /// - Parameters:
    ///   - cells: 場面の番号ごとの、赤になる項目
    ///   - hangs: 上限の時間までに流れが閉じない場面の番号
    private static func red(_ cells: [Int: [SkyScannerItem]], hangs: Set<Int> = []) -> [String] {
        Set(cells.keys).union(hangs).sorted().flatMap { number -> [String] in
            let items = SkyScannerItem.allCases
                .filter { cells[number]?.contains($0) == true }
                .map { SkyScannerScript.problem(scene: number, $0) }
            return items + (hangs.contains(number) ? [SkyScannerScript.hangProblem(scene: number)] : [])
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
    /// 場面12・15 では、判定済みの記録のまま残す写真の窓は保存が無いが running は流れるので、流れの数が増える。
    /// 止める場面（タスク11.4）でも窓ごとに running が増える。場面26 は 1 枚目の窓の保存が先に通るので記録が残り、
    /// 場面27 は手放す前に 1 枚目の running が届く。場面29・30 は 2 枚がそろわないので、1 枚目の待ちが上限で進む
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
                17: [.commits, .progress],
                18: [.progress],
                19: [.commits, .progress],
                20: [.progress],
                21: [.commits, .progress],
                22: [.commits, .progress],
                23: [.commits, .progress],
                25: [.commits, .progress],
                26: [.records, .commits, .progress],
                27: [.commits, .progress],
                28: [.commits, .progress],
                29: [.records, .commits, .progress],
                30: [.records, .commits, .fetches, .progress],
                31: [.commits, .progress],
                32: [.commits, .progress],
                35: [.commits, .progress],
                36: [.commits, .progress],
            ]),
            "1 枚ごとに保存する作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F3）：窓に分けず、最後に 1 回だけ保存する作りでは赤になる（要件12.2）。
    /// 場面15 は、書くのが 2 つ目の窓の写真だけなので、保存のまとめ方は本物と同じになり、流れだけが赤になる。
    /// 止める・温度の場面では、止めた写真までを 1 回で保存する（温度で切った後の残りは 1 つの窓になる）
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
                17: [.commits, .progress],
                21: [.commits, .progress],
                25: [.commits, .progress],
                35: [.commits, .progress],
            ]),
            "最後に 1 回だけ保存する作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F4）：保存する枚数に足りない窓（余り）を保存も数えもしない作りでは赤になる。
    /// 場面16 は、はじめの記録と書く記録が等しいので、記録は本物と同じになる（保存と流れだけが赤）。
    /// 場面13 は、止まる窓（3・4）が足りているので本物と同じになる（タスク11.4 で赤でなくなった）。
    /// 場面26 は保存を試みずに中断で閉じるので流れだけ、場面27 は流れが届かないので記録と保存だけが赤になる。
    /// 場面31 は 1 回目に何も書かないので、2 回目に 3 枚とも取り出し直す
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
                14: [.records, .commits, .progress],
                16: [.commits, .progress],
                17: [.records, .commits, .progress],
                18: [.records, .commits, .progress],
                20: [.records, .commits, .progress],
                22: [.records, .commits, .progress],
                23: [.records, .commits, .progress],
                26: [.progress],
                27: [.records, .commits],
                28: [.records, .commits, .progress],
                29: [.records, .commits, .progress],
                30: [.records, .commits, .progress],
                31: [.records, .commits, .fetches, .progress],
                32: [.records, .commits, .progress],
                35: [.records, .commits, .progress],
                36: [.records, .commits, .progress],
            ]),
            "余りの窓を保存しない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F5）：同時に 2 枚以上のとき、上限を見ずに窓の全部を同時に判定する作りでは赤になる（要件12.2）。
    /// 場面29・30 は 4 枚とも始めた後で止まるので、4 枚とも途中で止まった（場面30 は p01 だけ許可が変わった）になる
    func testScannerPositiveControlConcurrencyLimitIgnoredFails() async {
        let problems = await Self.problems(.ignoresConcurrencyLimit)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([
                5: [.overlap],
                29: [.records, .commits, .fetches, .progress],
                30: [.records, .commits, .fetches, .progress],
            ]),
            "同時数の上限を見ない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F6）：いつも 1 枚ずつ判定する作りでは赤になる。
    /// 場面29 は 1 枚目が待ちの上限で進んで判定済みになり、場面30 は p01 だけで止まる（どちらも 2 枚がそろわない）
    func testScannerPositiveControlAlwaysOneAtATimeFails() async {
        let problems = await Self.problems(.alwaysOneAtATime)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([
                5: [.overlap],
                29: [.records, .progress],
                30: [.records, .commits, .fetches, .progress],
            ]),
            "いつも 1 枚ずつ判定する作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 記録の合わせ方・並び・時計・取り出しの引数

    /// 陽性対照（F7）：記録を読むが使わず、新しい記録を作る作りでは赤になる（タスク10.3・要件10.8）。
    /// 読んだ記録は、書くかどうかを決めるのにも使わないので、場面12・15 では判定済みの記録を新しい未処理の記録で上書きする。
    /// 場面18・20 では、途中で止まった写真の前の判定を、新しい「途中で止まった」の記録で上書きする
    func testScannerPositiveControlRecordsNotMergedFails() async {
        let problems = await Self.problems(.ignoresRecords)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([
                6: [.records],
                7: [.records],
                12: [.records, .commits],
                15: [.records, .commits],
                18: [.records, .commits],
                20: [.records, .commits],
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

    /// 陽性対照（F10）：渡した時計を使わず、今の時刻で記録を書く作りでは赤になる（記録を書く場面の全部）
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
                17: [.records],
                18: [.records],
                19: [.records],
                20: [.records],
                21: [.records],
                22: [.records],
                23: [.records],
                25: [.records],
                27: [.records],
                28: [.records],
                29: [.records],
                30: [.records],
                31: [.records],
                32: [.records],
                35: [.records],
                36: [.records],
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
    /// 何も取り出さずに終える（記録ははじめのままで、本物が書く記録と等しいので、記録は赤にならない）。
    /// 場面18 は古い版の p02 が落ち、2 枚目の取り出し（p03）の前に中断するので、p03 が途中で止まったになる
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
                18: [.records, .commits, .fetches, .progress],
            ]),
            "対象を選び直す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F14）：判定の前に、今もある写真かを確かめる（読み取りの口を余計に呼ぶ）作りでは赤になる（全部の場面）
    func testScannerPositiveControlExistenceCheckedFails() async {
        let problems = await Self.problems(.checksExistence)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red(Dictionary(uniqueKeysWithValues: (1 ... 36).map { ($0, [SkyScannerItem.fetches]) })),
            "今もある写真を確かめる作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 流れ

    /// 陽性対照（F15）：回し終えても completed を流さない作りでは赤になる（completed で閉じる場面の全部。
    /// 場面13 はタスク11.4 で止まる形になったので赤でなくなった。場面17・31 は 2 回目の completed）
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
                14: [.progress],
                15: [.progress],
                16: [.progress],
                17: [.progress],
                21: [.progress],
                22: [.progress],
                28: [.progress],
                31: [.progress],
                35: [.progress],
                36: [.progress],
            ]),
            "completed を流さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F16）：窓を終えるたびに、総数をその窓の枚数（切る前の枚数）で置き換える作りでは赤になる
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
                17: [.progress],
                19: [.progress],
                21: [.progress],
                25: [.progress],
                35: [.progress],
            ]),
            "総数を窓の枚数にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F17）：保存に失敗しても次の窓へ進む作り（最後に stopped を流す）では赤になる。
    /// 場面26 は、進んだ先で止める知らせを見て、保存の失敗を流さずに pausedByUser で閉じる
    func testScannerPositiveControlContinuesAfterSaveFailureFails() async {
        let problems = await Self.problems(.continuesAfterSaveFailure)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([10: [.fetches], 26: [.progress]]),
            "保存の失敗の後も進む作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F18）：保存に失敗したら completed で終える作りでは赤になる
    func testScannerPositiveControlCompletesAfterSaveFailureFails() async {
        let problems = await Self.problems(.completesAfterSaveFailure)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([10: [.progress], 26: [.progress]]),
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

    /// 陽性対照（F20）：進み具合の種類を初回に決め打ちする作りでは赤になる（初回でない場面の全部）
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
                18: [.progress],
                20: [.progress],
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
    /// （タスクの「失敗するとスキャンごと止める作り」。許可の不足も取り出せない写真に入る）。
    /// 場面13・30 は本物も許可の不足で止まるので、呼び出しは本物と同じになる（保存しないことと最後の段階が赤）
    func testScannerPositiveControlStopsOnUnfetchableFails() async {
        let problems = await Self.problems(.stopsOnUnfetchable)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([
                12: [.records, .commits, .fetches, .progress],
                13: [.records, .commits, .progress],
                14: [.records, .commits, .fetches, .progress],
                15: [.records, .commits, .fetches, .progress],
                30: [.records, .commits, .progress],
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

    /// 陽性対照（F26）：未処理の写真も、判定した数に数える作りでは赤になる（未処理の件数は本物と同じに数える）。
    /// 未処理が流れに出る場面の全部（途中で止まったも含む）
    func testScannerPositiveControlPendingCountedAsJudgedFails() async {
        let problems = await Self.problems(.countsPendingAsJudged)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([
                12: [.progress],
                13: [.progress],
                14: [.progress],
                15: [.progress],
                17: [.progress],
                18: [.progress],
                19: [.progress],
                20: [.progress],
                25: [.progress],
                29: [.progress],
                30: [.progress],
                31: [.progress],
                32: [.progress],
            ]),
            "未処理も判定した数に数える作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F27）：判定済みの記録に未処理が来ても、規則の返した記録（前の記録のまま）を保存に入れ直す作りでは赤になる
    /// （同じ記録を書き直さない・タスク11.2 からの申し送り③。記録の中身は変わらないので、保存のまとめ方だけが赤になる）。
    /// 場面18・20 は、途中で止まった写真の前の判定を書き直す
    func testScannerPositiveControlUnfetchableRecordsRewrittenFails() async {
        let problems = await Self.problems(.rewritesUnfetchableRecords)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([12: [.commits], 15: [.commits], 18: [.commits], 20: [.commits]]),
            "取り出せない写真の記録を書き直す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F28）：未処理を記録に書かない作り（タスク11.2 の作り。数えることと流れは本物と同じ）では赤になる。
    /// 場面17・31 は 2 回目で途中で止まった写真を判定し直すので、最後の記録は本物と同じになる（保存のまとめ方だけが赤）
    func testScannerPositiveControlPendingNotWrittenFails() async {
        let problems = await Self.problems(.skipsPendingWrites)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([
                12: [.records, .commits],
                13: [.records, .commits],
                14: [.records, .commits],
                17: [.commits],
                19: [.records, .commits],
                25: [.records, .commits],
                27: [.records, .commits],
                29: [.records, .commits],
                30: [.records, .commits],
                31: [.commits],
                32: [.records, .commits],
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

    /// 陽性対照（F30）：許可の不足を、取り出しの失敗にする作りでは赤になる（理由の取り違え。止めることは本物と同じ）
    func testScannerPositiveControlPermissionAsLoadFailedFails() async {
        let problems = await Self.problems(.permissionAsLoadFailed)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([13: [.records, .progress], 30: [.records, .progress]]),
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

    /// 陽性対照（F33）：未処理を数えない（未処理の件数の辞書を空のままにする）作りでは赤になる（要件5.4・6.4）
    func testScannerPositiveControlPendingNotCountedFails() async {
        let problems = await Self.problems(.omitsPendingCounts)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([
                12: [.progress],
                13: [.progress],
                14: [.progress],
                15: [.progress],
                17: [.progress],
                18: [.progress],
                19: [.progress],
                20: [.progress],
                25: [.progress],
                29: [.progress],
                30: [.progress],
                31: [.progress],
                32: [.progress],
            ]),
            "未処理を数えない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F34）：未処理を、この回の結果でなく、合わせた後の記録の方から数える作りでは赤になる
    /// （判定済みの記録のまま残った写真を数えない。タスク11.2 からの申し送り①。場面18・20 は途中で止まった写真）
    func testScannerPositiveControlPendingCountedFromRecordsFails() async {
        let problems = await Self.problems(.countsPendingFromRecords)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([12: [.progress], 15: [.progress], 18: [.progress], 20: [.progress]]),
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
    /// （場面27 は流れが届かないので赤にならない）
    func testScannerPositiveControlZeroReasonsListedFails() async {
        let problems = await Self.problems(.listsZeroReasons)
        let scenes = (1 ... 36).filter { $0 != 27 }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red(Dictionary(uniqueKeysWithValues: scenes.map { ($0, [SkyScannerItem.progress]) })),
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
    /// 読みと保存が通る窓では、数える時が違っても流れる値は同じなので、赤になるのは失敗のある場面10・11・26 だけ
    func testScannerPositiveControlCountedBeforeSaveFails() async {
        let problems = await Self.problems(.countsBeforeSave)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([10: [.progress], 11: [.progress], 26: [.progress]]),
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

    // MARK: - 止める（タスク11.4）

    /// 陽性対照（F41）：止まったときに、その窓のまだ保存していない判定（判定し終えた写真と途中で止まった写真）を捨てる作りでは赤になる
    /// （タスクの指定）。場面17・31 は 2 回目で判定し直すので、最後の記録は本物と同じになる。
    /// 場面26 は保存を試みずに中断で閉じ、場面27 は流れが届かない
    func testScannerPositiveControlUnsavedJudgementsDiscardedOnStopFails() async {
        let problems = await Self.problems(.discardsUnsavedOnStop)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([
                13: [.records, .commits, .progress],
                17: [.commits, .progress],
                18: [.records, .commits, .progress],
                19: [.records, .commits, .progress],
                20: [.records, .commits, .progress],
                25: [.records, .commits, .progress],
                26: [.progress],
                27: [.records, .commits],
                29: [.records, .commits, .progress],
                30: [.records, .commits, .progress],
                31: [.commits, .fetches, .progress],
                32: [.records, .commits, .progress],
            ]),
            "まだ保存していない判定を捨てる作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F43）：中断の最後を pausedByUser でなく stopped(nil) にする作りでは赤になる（2026-12-01 の利用者の決定①の裏）
    func testScannerPositiveControlPauseEndsStoppedFails() async {
        let problems = await Self.problems(.pauseEndsStopped)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([
                17: [.progress],
                18: [.progress],
                23: [.progress],
                29: [.progress],
                31: [.progress],
                32: [.progress],
            ]),
            "中断を stopped にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F44）：中断のとき、判定中の写真を途中で止まったにせず、待って判定済みで書く作りでは赤になる（利用者の決定①の裏）。
    /// 場面17・31 は 1 回目で判定中の写真（p03・p02）まで判定済みになるので、2 回目の対象からその写真が外れる。
    /// 場面23 は一時停止中の中断（判定中の写真が無い）、場面26 は保存が通らないので、本物と同じになる。
    /// 場面32 は保存する写真の集合が本物と同じなので、保存のまとめ方は赤にならない
    func testScannerPositiveControlPauseFinishesInFlightFails() async {
        let problems = await Self.problems(.pauseFinishesInFlight)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([
                17: [.commits, .fetches, .progress],
                18: [.records, .commits, .progress],
                29: [.records, .progress],
                31: [.commits, .fetches, .progress],
                32: [.records, .progress],
            ]),
            "中断で判定中の写真を判定済みにする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F45）：許可の低下に気づいた 1 枚も、途中で止まったにする作りでは赤になる（2026-12-01 の利用者の決定②の裏）
    func testScannerPositiveControlNoticedPhotoInterruptedFails() async {
        let problems = await Self.problems(.noticedPhotoInterrupted)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([13: [.records, .progress], 30: [.records, .progress]]),
            "気づいた 1 枚も途中で止まったにする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F46）：メモリの警告で止めない作りでは赤になる（要件12.3）。
    /// 場面33 は温度の一時停止のまま待ち続け、最後の操作から 1 秒で打ち切る（流れが閉じず、知らせの流れも残る）
    func testScannerPositiveControlMemoryWarningIgnoredFails() async {
        let problems = await Self.problems(.ignoresMemoryWarning)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red(
                [
                    19: [.records, .commits, .fetches, .progress],
                    20: [.records, .commits, .progress],
                    33: [.progress, .listening],
                ],
                hangs: [33]
            ),
            "メモリの警告で止めない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F47）：係の pause() を無視する作りでは赤になる（要件5.6）。
    /// 場面23 は温度の一時停止のまま待ち続け、最後の操作から 1 秒で打ち切る（流れが閉じず、知らせの流れも残る）。
    /// 場面26 は保存が通らないので、3 枚目まで取り出すことだけが本物と違う。
    /// 場面31 は 1 回目で最後まで判定するので、2 回目の対象が空になる。場面32 は後の stop() で止まり、stopped(nil) で閉じる
    func testScannerPositiveControlPauseIgnoredFails() async {
        let problems = await Self.problems(.ignoresPause)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red(
                [
                    17: [.commits, .fetches, .progress],
                    18: [.records, .commits, .fetches, .progress],
                    23: [.progress, .listening],
                    26: [.fetches],
                    29: [.records, .commits, .fetches, .progress],
                    31: [.commits, .fetches, .progress],
                    32: [.progress],
                ],
                hangs: [23]
            ),
            "中断を無視する作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F48）：係の stop() を無視する作りでは赤になる（背面に回ったとき・D11）。
    /// 場面24 は温度の一時停止のまま待ち続け、最後の操作から 1 秒で打ち切る
    func testScannerPositiveControlStopIgnoredFails() async {
        let problems = await Self.problems(.ignoresStop)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red(
                [24: [.progress, .listening], 25: [.records, .commits, .fetches, .progress]],
                hangs: [24]
            ),
            "係が止めるのを無視する作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F49）：止まったとき、その窓の始めていない写真も途中で止まったで書く作りでは赤になる（要件5.7「ほかは未判定のまま」）。
    /// 場面20 は窓の写真を全部始めていて、場面26 は保存が通らないので、本物と同じになる。
    /// 場面31 は 2 回目で判定し直すので、最後の記録は本物と同じになる
    func testScannerPositiveControlUnstartedWrittenAsInterruptedFails() async {
        let problems = await Self.problems(.writesUnstartedAsInterrupted)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([
                13: [.records, .commits, .progress],
                17: [.commits, .progress],
                18: [.records, .commits, .progress],
                19: [.records, .commits, .progress],
                25: [.records, .commits, .progress],
                27: [.records, .commits],
                29: [.records, .commits, .progress],
                30: [.records, .commits, .progress],
                31: [.commits, .progress],
                32: [.records, .commits, .progress],
            ]),
            "始めていない写真も途中で止まったにする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F50）：判定中の写真が前に判定済みでも、途中で止まったで上書きする作りでは赤になる（前の判定を残す・設計189行・R6）
    func testScannerPositiveControlJudgedOverwrittenWithInterruptedFails() async {
        let problems = await Self.problems(.overwritesJudgedWithInterrupted)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([18: [.records, .commits], 20: [.records, .commits]]),
            "前の判定を途中で止まったで上書きする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F51）：許可の低下で止めない作り（タスク11.3 の作り。許可が変わったの未処理にして続ける）では赤になる（要件4.12）。
    /// 場面30 は p02 以降が取り消されないので、待ちが上限で進む
    func testScannerPositiveControlPermissionChangeIgnoredFails() async {
        let problems = await Self.problems(.noStopOnPermission)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([
                13: [.records, .commits, .fetches, .progress],
                30: [.records, .commits, .fetches, .progress],
            ]),
            "許可の低下で止めない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F52）：許可の低下の最後を stopped(nil) にする（許可の状態を渡さない）作りでは赤になる
    func testScannerPositiveControlPermissionEndsStoppedNilFails() async {
        let problems = await Self.problems(.permissionEndsStopped)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([13: [.progress], 30: [.progress]]),
            "許可の低下を stopped(nil) にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F58）：流れを手放しても止めない作りでは赤になる（.cancelled で止める・利用者が承認した案）。
    /// 判定中の p02 の取り消しを待つ処理が上限で進み、最後まで判定して保存する（手放した後の流れは届かない）。
    /// 場面34 は温度の一時停止のまま待ち続けるので、知らせの受け取りだけが残る（外れるのを待つ処理が上限で進む）
    func testScannerPositiveControlReleaseIgnoredFails() async {
        let problems = await Self.problems(.ignoresRelease)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([27: [.records, .commits, .fetches], 34: [.listening]]),
            "流れを手放しても止めない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F59）：start を重ねると 2 つ目も走る作りでは赤になる（2 つ目はすぐ閉じる・利用者が承認した案）。
    /// 2 つの走りが同じ写真を判定して書くので、最後の記録は本物と同じになる
    func testScannerPositiveControlOverlappingStartRunsFails() async {
        let problems = await Self.problems(.allowsOverlappingStart)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([28: [.commits, .fetches, .progress]]),
            "start を重ねると 2 つ目も走る作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F61）：途中で止まった写真の記録を作らない（数えるのは本物と同じ）作りでは赤になる（要件5.7・6.2）。
    /// 場面17・31 は 2 回目で途中で止まった写真を判定し直すので、最後の記録は本物と同じになる
    func testScannerPositiveControlInterruptedRecordSkippedFails() async {
        let problems = await Self.problems(.skipsInterruptedRecord)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([
                17: [.commits],
                19: [.records, .commits],
                25: [.records, .commits],
                27: [.records, .commits],
                29: [.records, .commits],
                30: [.records, .commits],
                31: [.commits],
                32: [.records, .commits],
            ]),
            "途中で止まった写真の記録を作らない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F62）：走り終えても端末の状態の知らせの受け取りを外さない作りでは赤になる（全部の場面の ⑦）。
    /// 場面27・34 は、受け取りが外れるのを待つ処理が上限で進む
    func testScannerPositiveControlListeningKeptFails() async {
        let problems = await Self.problems(.keepsListening)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red(Dictionary(uniqueKeysWithValues: (1 ... 36).map { ($0, [SkyScannerItem.listening]) })),
            "知らせの受け取りを外さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F63）：走っていないときの pause()・stop() を覚えておき、次の start でその知らせ（最初の 1 つ）で止める作りでは赤になる
    /// （走っていないときは何もしない・Claudeが決めた）。場面31 は 2 回目を始めた所で pausedByUser で閉じ、何も取り出さない
    func testScannerPositiveControlIdleStopHeldFails() async {
        let problems = await Self.problems(.holdsIdleStop)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([31: [.records, .commits, .fetches, .progress]]),
            "走っていないときの止める知らせを次へ持ち越す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F64）：止める知らせが重なったら、後から来た知らせで理由を置き換える作りでは赤になる
    /// （最初の 1 つだけを使う・Claudeが決めた）。場面32 は中断の後の stop() で置き換わり、stopped(nil) で閉じる
    func testScannerPositiveControlLaterStopReplacesFirstFails() async {
        let problems = await Self.problems(.lastStopWins)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([32: [.progress]]),
            "後から来た止める知らせで理由を置き換える作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 温度・低電力（タスク11.4）

    /// 陽性対照（F42）：温度が高くても続ける作り（始めの温度も、高いの知らせも見ない）では赤になる（タスクの指定・要件12.4）
    func testScannerPositiveControlContinuesWhenHotFails() async {
        let problems = await Self.problems(.continuesWhenHot)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([
                21: [.commits, .progress],
                22: [.progress],
                23: [.records, .commits, .fetches, .progress],
                24: [.records, .commits, .fetches, .progress],
                33: [.records, .commits, .fetches, .progress],
                34: [.records, .commits, .fetches, .progress],
                36: [.progress],
            ]),
            "温度が高くても続ける作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F53）：温度が下がっても続けない作りでは赤になる。場面21・22・36 は一時停止のまま待ち続け、
    /// 最後の操作から 1 秒で打ち切る（その時点の記録・保存・呼び出し・流れで比べ、知らせの流れも残る）
    func testScannerPositiveControlNeverResumesFails() async {
        let problems = await Self.problems(.neverResumes)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red(
                [
                    21: [.records, .commits, .fetches, .progress, .listening],
                    22: [.records, .commits, .fetches, .progress, .listening],
                    36: [.records, .commits, .fetches, .progress, .listening],
                ],
                hangs: [21, 22, 36]
            ),
            "温度が下がっても続けない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F54）：温度が下がったら、最初からやり直す（数え直す）作りでは赤になる（残りから続ける・利用者が承認した案）。
    /// 判定し直した記録は同じ値になるので、最後の記録は本物と同じになる。場面22・36 は 1 枚も始める前の一時停止なので、本物と同じになる
    func testScannerPositiveControlRestartsAfterCoolingFails() async {
        let problems = await Self.problems(.restartsAfterCooling)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([21: [.commits, .fetches, .progress]]),
            "温度が下がったら最初からやり直す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F55）：温度の一時停止で、判定中の写真を途中で止まったにする作りでは赤になる
    /// （一時停止は「止まった」でないので、判定中の写真は待って判定済みにする・利用者が承認した案）
    func testScannerPositiveControlThermalInterruptsInFlightFails() async {
        let problems = await Self.problems(.thermalInterruptsInFlight)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([21: [.records, .progress], 23: [.records, .progress]]),
            "温度の一時停止で判定中の写真を途中で止まったにする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F56）：始めの温度を読まない作りでは赤になる（始めから高いときは 1 枚も取り出さずに待つ・Claudeが決めた）。
    /// 場面36 は流れを取ったときに高くなった温度も読まないので、一時停止を流さずに最後まで回す
    func testScannerPositiveControlInitialThermalIgnoredFails() async {
        let problems = await Self.problems(.ignoresInitialThermal)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([
                22: [.progress],
                24: [.records, .commits, .fetches, .progress],
                33: [.records, .commits, .fetches, .progress],
                34: [.records, .commits, .fetches, .progress],
                36: [.progress],
            ]),
            "始めの温度を読まない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F65）：先に今の温度を読み、その後で知らせの流れを取る（逆の順の）作りでは赤になる（タスク11.1・11.4）。
    /// 場面36 は、読んだ温度が「ふつう」のまま、流れを取ったときの「高い」は知らせで来ないので、一時停止を流さずに最後まで回す。
    /// ほかの場面は流れを取っても温度が変わらないので、読む順によらず本物と同じになる
    func testScannerPositiveControlThermalReadBeforeSubscribingFails() async {
        let problems = await Self.problems(.readsThermalBeforeSubscribing)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([36: [.progress]]),
            "先に温度を読んでから流れを取る作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F57）：温度で窓を切ったとき、その窓の判定を保存も数えもせずに捨てる作りでは赤になる
    /// （ここまでの写真を保存して数えてから pausedThermal を流す・利用者が承認した案）
    func testScannerPositiveControlThermalPauseSkipsSaveFails() async {
        let problems = await Self.problems(.skipsSaveOnThermalPause)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([21: [.records, .commits, .progress], 23: [.records, .commits, .progress]]),
            "温度の一時停止で保存しない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F60）：低電力の知らせで止める作りでは赤になる（低電力では何もしない・要件12.5・12.6 は係の持ち分）。
    /// 場面21 は温度の一時停止中に、場面35 は走っている途中（判定中の p02 は途中で止まったになる）に止まる
    func testScannerPositiveControlStopsOnLowPowerFails() async {
        let problems = await Self.problems(.stopsOnLowPower)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([
                21: [.records, .commits, .fetches, .progress],
                35: [.records, .commits, .fetches, .progress],
            ]),
            "低電力の知らせで止める作りでは確かめが失敗するはず"
        )
    }
}

// MARK: - 壊した作り

/// スキャンを 1 か所だけ壊した作り。本物（SkyPhotoScanner）と同じ流れの写しで、壊す所だけを flaw で切り替える
private actor FlawedPhotoScanner: SkyScannerUnderTest {
    /// 壊す所（番号は承認された案の F1〜F27・タスク11.3 の F28〜F40・タスク11.4 の F41〜F65。F23・F32 は消した）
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
        /// F16：窓を終えるたびに、総数をその窓の枚数（切る前の枚数）で置き換える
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
        /// F30：許可の不足を、取り出しの失敗の未処理にする（止めることは本物と同じ）
        case permissionAsLoadFailed
        /// F31：判定器が投げた写真を、端末に無いの未処理にする
        case classifierFailureAsICloud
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
        /// F41：止める知らせで止めた窓を、保存も数えもせずに捨てる（まだ保存していない判定を捨てる）
        case discardsUnsavedOnStop
        /// F42：温度が高くても続ける（始めの温度も、高いの知らせも見ない）
        case continuesWhenHot
        /// F43：中断の最後を pausedByUser でなく stopped(nil) にする
        case pauseEndsStopped
        /// F44：中断のとき、判定中の写真を途中で止まったにせず（取り消さず）、待って判定済みで書く
        case pauseFinishesInFlight
        /// F45：許可の低下に気づいた 1 枚も、途中で止まったにする
        case noticedPhotoInterrupted
        /// F46：メモリの警告で止めない
        case ignoresMemoryWarning
        /// F47：係の pause() を無視する
        case ignoresPause
        /// F48：係の stop() を無視する
        case ignoresStop
        /// F49：止める知らせで止めた窓の、始めていない写真も、途中で止まったにして書く
        case writesUnstartedAsInterrupted
        /// F50：途中で止まった写真は、前に判定済みでも「途中で止まった」で上書きする
        case overwritesJudgedWithInterrupted
        /// F51：許可の低下で止めない（タスク11.3 の作り。許可が変わったの未処理にして続ける）
        case noStopOnPermission
        /// F52：許可の低下の最後を stopped(nil) にする
        case permissionEndsStopped
        /// F53：温度が下がっても続けない（「ふつう」の知らせを見ない）
        case neverResumes
        /// F54：温度が下がったら、最初からやり直す（位置も数も始めに戻す）
        case restartsAfterCooling
        /// F55：温度が高くなったら、判定中の写真を途中で止まったにする（取り消す）
        case thermalInterruptsInFlight
        /// F56：始めの温度を読まない（知らせは見る）
        case ignoresInitialThermal
        /// F57：温度で切った窓を、保存も数えもせずに捨てる（位置は進める）
        case skipsSaveOnThermalPause
        /// F58：流れを手放しても止めない
        case ignoresRelease
        /// F59：start を重ねても、2 つ目も走らせる
        case allowsOverlappingStart
        /// F60：低電力の知らせで止める（stopped(nil)）
        case stopsOnLowPower
        /// F61：途中で止まった写真の記録を作らない（数えるのは本物と同じ）
        case skipsInterruptedRecord
        /// F62：走り終えても、端末の状態の知らせを読むのをやめない（受け取りを外さない）
        case keepsListening
        /// F63：走っていないときの pause()・stop() を覚えておき、次の start でその知らせ（最初の 1 つ）で止める
        case holdsIdleStop
        /// F64：止める知らせが重なったら、後から来た知らせで理由を置き換える（判定中の写真の印・取り消し・待ちの起こしは最初のまま）
        case lastStopWins
        /// F65：先に今の温度を読み、その後で知らせの流れを取る（逆の順。読んでから流れを取るまでの間の変化を落とす）
        case readsThermalBeforeSubscribing
    }

    private let ports: SkyScannerPorts
    private let flaw: Flaw
    /// 今走っている走りの印（本物と同じ。F59 は重ねて走らせる）
    private var control: FlawedScanControl?
    /// F63：走っていないときに来た止める知らせ（最初の 1 つ。次の start で使う）
    private var heldStop: FlawedScanControl.StopReason?

    init(ports: SkyScannerPorts, flaw: Flaw) {
        self.ports = ports
        self.flaw = flaw
    }

    func start(kind: SkyScanKind, targets: [SkyPhotoID]) -> AsyncStream<SkyScanProgress> {
        // F59：走っていても、2 つ目を走らせる
        if control != nil, flaw != .allowsOverlappingStart {
            return AsyncStream { continuation in
                continuation.finish()
            }
        }
        // 本物と同じく、先に流れを取り、その後で今の温度を読む（F42・F56 は始めの温度を見ない）
        let events: AsyncStream<SkyDeviceConditionEvent>
        let thermal: SkyThermalLevel
        if flaw == .readsThermalBeforeSubscribing {
            // F65：先に今の温度を読み、その後で知らせの流れを取る（逆の順）
            thermal = ports.conditions.thermal
            events = ports.conditions.events()
        } else {
            events = ports.conditions.events()
            thermal = ports.conditions.thermal
        }
        let readsThermal = flaw != .continuesWhenHot && flaw != .ignoresInitialThermal
        let control = FlawedScanControl(flaw: flaw, thermalHigh: readsThermal && thermal == .high)
        self.control = control
        // F63：走っていないときに来た止める知らせを、この走りで使う
        if let held = heldStop {
            heldStop = nil
            control.requestStop(held)
        }
        // 流れの手放しの処理へ渡す値を手元に写す（actor の外から呼ばれるため）
        let ignoresRelease = flaw == .ignoresRelease
        return AsyncStream { continuation in
            continuation.onTermination = { termination in
                // F58：流れを手放しても止めない
                if case .cancelled = termination, !ignoresRelease {
                    control.requestStop(.released)
                }
            }
            Task {
                await self.run(kind: kind, targets: targets, events: events, control: control, continuation: continuation)
            }
        }
    }

    func pause() {
        // F47：中断を無視する
        guard flaw != .ignoresPause else { return }
        requestStop(.pause)
    }

    func stop() {
        // F48：係が止めるのを無視する
        guard flaw != .ignoresStop else { return }
        requestStop(.stop)
    }

    /// 係の止める知らせを、今の走りの印へ渡す（走っていなければ何もしない。F63 は覚えておく）
    private func requestStop(_ reason: FlawedScanControl.StopReason) {
        guard let control else {
            if flaw == .holdsIdleStop, heldStop == nil {
                heldStop = reason
            }
            return
        }
        control.requestStop(reason)
    }

    // MARK: 中身

    /// 1 枚の取り出しと判定の結果（取り出しの結果をそのまま残し、未処理の理由への写し方は outcome(of:) で決める）
    private enum PhotoResult: Sendable {
        case judged(SkyJudgeOutcome)
        case inCloudOnly
        case fetchFailed(SkyAlbumError)
        case classifierFailed
    }

    /// 判定の子の処理の結果と、止める知らせの時点で判定中だったか
    private struct JudgedPhoto: Sendable {
        let result: PhotoResult
        let interrupted: Bool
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

    /// 1 回の走り（本物と同じ。F62 は知らせを読むのをやめない）
    private func run(
        kind: SkyScanKind,
        targets: [SkyPhotoID],
        events: AsyncStream<SkyDeviceConditionEvent>,
        control: FlawedScanControl,
        continuation: AsyncStream<SkyScanProgress>.Continuation
    ) async {
        let listener = Task {
            for await event in events {
                control.handle(event)
            }
        }
        await scan(kind: kind, targets: targets, control: control, continuation: continuation)
        if flaw != .keepsListening {
            listener.cancel()
            await listener.value
        }
        self.control = nil
        continuation.finish()
    }

    /// 本物と同じ流れ（新しい窓の前に止める知らせと温度を見て、窓ごとに「判定 → 記録を読む → 合わせる → 書く記録があれば 1 回保存
    /// → 数える → 窓の後に止める知らせと温度を見る → running」）に、壊す所を差し込んだもの
    private func scan(
        kind: SkyScanKind,
        targets given: [SkyPhotoID],
        control: FlawedScanControl,
        continuation: AsyncStream<SkyScanProgress>.Continuation
    ) async {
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
        default: max(1, ports.policy.commitEvery)
        }
        var deferredFailure: SkyAlbumError?
        var position = 0
        while true {
            if let reason = control.stopReason {
                continuation.yield(tally.progress(control.phase(for: reason)))
                return
            }
            guard position < targets.count else {
                break
            }
            if control.isThermalHigh {
                continuation.yield(tally.progress(.pausedThermal))
                await control.waitUntilResumable()
                // F54：温度が下がったら、最初からやり直す（位置も数も始めに戻す）
                if flaw == .restartsAfterCooling, control.stopReason == nil {
                    position = 0
                    tally = Tally(kind: reportedKind, total: targets.count, listsZeroReasons: listsZeroReasons)
                }
                continue
            }

            let window = Array(targets[position ..< min(position + size, targets.count)])
            let judging = await judge(window, startingAt: position, control: control)
            position += judging.started
            if judging.aborted {
                // F22・F24：その窓の判定を保存せずに終える
                continuation.yield(tally.progress(.stopped(nil)))
                return
            }
            if flaw == .dropsShortWindow, window.count < ports.policy.commitEvery {
                continue
            }
            // F41：止める知らせで止めた窓を、保存も数えもせずに捨てる
            if flaw == .discardsUnsavedOnStop, control.stopReason != nil {
                continue
            }
            // F57：温度で切った窓を、保存も数えもせずに捨てる
            if flaw == .skipsSaveOnThermalPause, judging.started < window.count, control.isThermalHigh {
                continue
            }

            // 窓の始めた写真の結果（判定済みか未処理）を、窓の並びのまま集める（判定中に止めた写真は途中で止まった）
            var sources: [Source] = []
            for (offset, id) in window.enumerated() {
                if let judged = judging.results[offset] {
                    let result: SkyJudgeOutcome = judged.interrupted ? .pending(.interrupted) : outcome(of: judged.result)
                    sources.append(Source(id: id, outcome: result))
                }
            }
            // F49：止める知らせで止めた窓の、始めていない写真も、途中で止まったにして書く
            if flaw == .writesUnstartedAsInterrupted, control.stopReason != nil {
                for id in window.dropFirst(judging.started) {
                    sources.append(Source(id: id, outcome: .pending(.interrupted)))
                }
            }
            guard !sources.isEmpty else {
                continue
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
                let current = known[source.id]
                // 台本の写真には編集日時が無い（タスク21.5）
                var merged = SkyAlbumRules.mergeJudgement(
                    source.outcome, modificationDate: nil, for: source.id, in: known, at: date
                )
                // F50：途中で止まった写真は、前に判定済みでも「途中で止まった」で上書きする
                if flaw == .overwritesJudgedWithInterrupted, source.outcome == .pending(.interrupted),
                   let current, case .judged = current.outcome
                {
                    merged.outcome = source.outcome
                    merged.updatedAt = date
                }
                if case let .pending(reason) = merged.outcome {
                    mergedPendingReasons.append(reason)
                }
                if skipsWrite(source.outcome, merged: merged, current: current) {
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
            // 窓を終えた後：止める知らせか、（残りがあって）温度が高ければ、running を流さずに頭へ（本物と同じ）
            if control.stopReason != nil || (control.isThermalHigh && position < targets.count) {
                continue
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

    /// 窓の写真の結果を数える（F21・F26・F33・F34 は数え方を壊す。F34 の記録からの数え上げは scan の中で別に足す）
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
    /// F37 は今の記録があれば書かない・F40 は合わせた記録が今の記録と等しければ書かない（結果が判定済みでも）・
    /// F50 は途中で止まった写真を書く・F61 は途中で止まった写真を書かない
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
        case .overwritesJudgedWithInterrupted where outcome == .pending(.interrupted):
            return false
        case .skipsInterruptedRecord where outcome == .pending(.interrupted):
            return true
        default:
            guard let current, case .judged = current.outcome else {
                return false
            }
            return true
        }
    }

    /// 窓の写真を、同時数の上限まで判定する（本物と同じく、印に「始めた」を付けてから始め、判定の子の処理を内側の Task にする）。
    /// F5・F6 は上限、F11 は取り出しの引数、F22・F24 は途中で窓を終えるかを変える
    private func judge(
        _ window: [SkyPhotoID],
        startingAt base: Int,
        control: FlawedScanControl
    ) async -> (results: [JudgedPhoto?], started: Int, aborted: Bool) {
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
        // 子の処理の結果を見るときの値を手元に写す
        let currentFlaw = flaw

        return await withTaskGroup(
            of: (Int, JudgedPhoto).self,
            returning: (results: [JudgedPhoto?], started: Int, aborted: Bool).self
        ) { group in
            var results = [JudgedPhoto?](repeating: nil, count: window.count)
            var next = 0
            var blocked = false
            var aborted = false
            while next < min(limit, window.count) {
                guard control.begin(base + next) else {
                    blocked = true
                    break
                }
                let offset = next
                let id = window[offset]
                group.addTask {
                    let judged = await Self.judgeOne(
                        id, key: base + offset, control: control,
                        library: library, classifier: classifier, longSide: longSide, acceptsDegraded: acceptsDegraded
                    )
                    return (offset, judged)
                }
                next += 1
            }
            while let finished = await group.next() {
                results[finished.0] = finished.1
                // F22・F24：この結果で、新しい写真を始めずに窓を終える
                if Self.aborts(finished.1.result, flaw: currentFlaw) {
                    aborted = true
                    blocked = true
                }
                guard !blocked, next < window.count else {
                    continue
                }
                guard control.begin(base + next) else {
                    blocked = true
                    continue
                }
                let offset = next
                let id = window[offset]
                group.addTask {
                    let judged = await Self.judgeOne(
                        id, key: base + offset, control: control,
                        library: library, classifier: classifier, longSide: longSide, acceptsDegraded: acceptsDegraded
                    )
                    return (offset, judged)
                }
                next += 1
            }
            return (results: results, started: next, aborted: aborted)
        }
    }

    /// 1 枚を、取り消せる子の処理で判定する（本物と同じ）
    private static func judgeOne(
        _ id: SkyPhotoID,
        key: Int,
        control: FlawedScanControl,
        library: FakeSkyLibrary,
        classifier: FakeSkyClassifier,
        longSide: Int,
        acceptsDegraded: Bool
    ) async -> JudgedPhoto {
        let work = Task {
            await Self.fetchAndJudge(
                id, library: library, classifier: classifier, longSide: longSide, acceptsDegraded: acceptsDegraded
            )
        }
        control.attach(to: key) {
            work.cancel()
        }
        let result = await work.value
        let interrupted = control.finish(key, lostPermission: lostPermission(of: result))
        return JudgedPhoto(result: result, interrupted: interrupted)
    }

    /// 許可の不足で取り出せなかったときの、そのときの許可の状態（それ以外は nil）
    private static func lostPermission(of result: PhotoResult) -> SkyLibraryAuthorization? {
        if case let .fetchFailed(.permissionInsufficient(state)) = result {
            return state
        }
        return nil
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

    /// F22・F24：この結果で窓の判定を止めるか
    private static func aborts(_ result: PhotoResult, flaw: Flaw) -> Bool {
        switch (flaw, result) {
        case (.stopsOnUnfetchable, .inCloudOnly),
             (.stopsOnUnfetchable, .fetchFailed(_)),
             (.stopsOnClassifierFailure, .classifierFailed):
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

    /// 記録の口のエラーを本機能のエラーにする（本物と同じ）
    private static func featureError(_ error: Error, otherwise fallback: SkyAlbumError) -> SkyAlbumError {
        (error as? SkyAlbumError) ?? fallback
    }
}

// MARK: - 壊した作りの印

/// 壊した作りの「止める・一時止める」の印。本物（SkyScanControl）と同じ決め事の写しで、壊す所だけを flaw で切り替える
private final class FlawedScanControl: @unchecked Sendable {
    /// 止める理由（本物と同じ）
    enum StopReason: Equatable {
        case pause
        case stop
        case memoryWarning
        case released
        case permission(SkyLibraryAuthorization)
    }

    private let flaw: FlawedPhotoScanner.Flaw
    private let lock = NSLock()
    private var stopValue: StopReason?
    private var thermalHigh: Bool
    private var inFlight: Set<Int> = []
    private var cancellers: [Int: @Sendable () -> Void] = [:]
    private var interrupted: Set<Int> = []
    private var resumeWaiter: CheckedContinuation<Void, Never>?

    init(flaw: FlawedPhotoScanner.Flaw, thermalHigh: Bool) {
        self.flaw = flaw
        self.thermalHigh = thermalHigh
    }

    var stopReason: StopReason? {
        lock.withLock { stopValue }
    }

    var isThermalHigh: Bool {
        lock.withLock { thermalHigh }
    }

    /// 最後に流す段階（F43 は中断を、F52 は許可の低下を stopped(nil) にする）
    func phase(for reason: StopReason) -> SkyScanPhase {
        switch reason {
        case .pause:
            flaw == .pauseEndsStopped ? .stopped(nil) : .pausedByUser
        case .stop, .memoryWarning, .released:
            .stopped(nil)
        case let .permission(state):
            flaw == .permissionEndsStopped ? .stopped(nil) : .stopped(.permissionInsufficient(state))
        }
    }

    func begin(_ key: Int) -> Bool {
        lock.withLock {
            guard stopValue == nil, !thermalHigh else {
                return false
            }
            inFlight.insert(key)
            return true
        }
    }

    func attach(to key: Int, cancel: @escaping @Sendable () -> Void) {
        let cancelsNow = lock.withLock { () -> Bool in
            guard !interrupted.contains(key) else {
                return true
            }
            cancellers[key] = cancel
            return false
        }
        if cancelsNow {
            cancel()
        }
    }

    /// 子の処理の結果を受け付ける（F45 は気づいた 1 枚も途中で止まったにし、F51 は許可の低下で止めない）
    func finish(_ key: Int, lostPermission: SkyLibraryAuthorization?) -> Bool {
        let (wasInterrupted, cancels) = lock.withLock { () -> (Bool, [@Sendable () -> Void]) in
            inFlight.remove(key)
            cancellers[key] = nil
            if interrupted.contains(key) {
                return (true, [])
            }
            guard let state = lostPermission, stopValue == nil, flaw != .noStopOnPermission else {
                return (false, [])
            }
            stopValue = .permission(state)
            return (flaw == .noticedPhotoInterrupted, markInFlightInterrupted())
        }
        for cancel in cancels {
            cancel()
        }
        return wasInterrupted
    }

    /// 止める知らせ（F44 は中断のとき、判定中の写真を途中で止まったにせず、取り消さない。F64 は後から来た知らせで理由を置き換える）
    func requestStop(_ reason: StopReason) {
        let (cancels, waiter) = lock.withLock { () -> ([@Sendable () -> Void], CheckedContinuation<Void, Never>?) in
            guard stopValue == nil else {
                // F64：後から来た知らせで理由を置き換える（判定中の写真の印・取り消し・待ちの起こしは最初の知らせのまま）
                if flaw == .lastStopWins {
                    stopValue = reason
                }
                return ([], nil)
            }
            stopValue = reason
            let taken = resumeWaiter
            resumeWaiter = nil
            let keepsInFlight = flaw == .pauseFinishesInFlight && reason == .pause
            return (keepsInFlight ? [] : markInFlightInterrupted(), taken)
        }
        for cancel in cancels {
            cancel()
        }
        waiter?.resume()
    }

    /// 端末の状態の知らせ（F42 は高いを、F53 はふつうを見ない。F55 は高いで判定中の写真を途中で止まったにする。
    /// F60 は低電力で止め、F46 はメモリの警告で止めない）
    func handle(_ event: SkyDeviceConditionEvent) {
        switch event {
        case .thermalChanged(.high):
            guard flaw != .continuesWhenHot else { return }
            let cancels = lock.withLock { () -> [@Sendable () -> Void] in
                thermalHigh = true
                return flaw == .thermalInterruptsInFlight ? markInFlightInterrupted() : []
            }
            for cancel in cancels {
                cancel()
            }
        case .thermalChanged(.normal):
            guard flaw != .neverResumes else { return }
            let waiter = lock.withLock { () -> CheckedContinuation<Void, Never>? in
                thermalHigh = false
                let taken = resumeWaiter
                resumeWaiter = nil
                return taken
            }
            waiter?.resume()
        case .lowPowerChanged:
            if flaw == .stopsOnLowPower {
                requestStop(.stop)
            }
        case .memoryWarning:
            if flaw != .ignoresMemoryWarning {
                requestStop(.memoryWarning)
            }
        }
    }

    func waitUntilResumable() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let resumesNow = lock.withLock { () -> Bool in
                guard stopValue == nil, thermalHigh else {
                    return true
                }
                resumeWaiter = continuation
                return false
            }
            if resumesNow {
                continuation.resume()
            }
        }
    }

    /// 判定中の写真の全部に「途中で止まった」の印を付け、その取り消しの口を返す（鍵の中で呼ぶ）
    private func markInFlightInterrupted() -> [@Sendable () -> Void] {
        interrupted.formUnion(inFlight)
        return inFlight.compactMap { cancellers[$0] }
    }
}
