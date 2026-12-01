//
//  SkyPhotoScannerPositiveControlTests.swift ⭐️
//  SoramoyouTests
//
//  空写真の自動アルバムのスキャンの陽性対照（Kiro sky-photo-auto-album タスク11.2・要件16.11）
//
//  - スキャンを 1 か所だけ壊した作り（FlawedPhotoScanner）を、本物と同じ台本（SkyScannerScript）に流す
//  - 見つけた破れが、壊した所の場面と項目の分とぴったり同じで、本物の確かめ（破れが空）が XCTExpectFailure の中で
//    赤になることを見る（SkyRuleTable.assertFlawCaught）。期待の破れは、流す前に場面のデータから 1 マスずつ読んで決めた
//  - 壊した作りは、本物と同じ流れの写し 1 本で、壊す所だけを Flaw で切り替える。このファイルの中だけに置く
//    （出荷版に切り替えの旗を置かない）。Flaw の番号は、承認された案の F1〜F27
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
    /// 記録にアルバム ID がある場面（1・6）だけで書く
    func testScannerPositiveControlAlbumWrittenFails() async {
        let problems = await Self.problems(.writesAlbum)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([1: [.fetches, .writes], 6: [.fetches, .writes]]),
            "アルバムに書く作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F2）：1 枚ごとに保存する作りでは赤になる（要件12.2）。場面5 は窓が 1 枚になり、同時に 1 枚しか判定しない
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
            ]),
            "1 枚ごとに保存する作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F3）：窓に分けず、最後に 1 回だけ保存する作りでは赤になる（要件12.2）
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
            ]),
            "最後に 1 回だけ保存する作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F4）：保存する枚数に足りない窓（余り）を保存も数えもしない作りでは赤になる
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

    /// 陽性対照（F7）：記録を読むが使わず、新しい記録を作る作りでは赤になる（タスク10.3・要件10.8）
    func testScannerPositiveControlRecordsNotMergedFails() async {
        let problems = await Self.problems(.ignoresRecords)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([6: [.records], 7: [.records]]),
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
            expected: Self.red([1: [.fetches], 8: [.fetches], 12: [.fetches]]),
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
    /// 全部選び直しに残るので、ここでは赤にしていない
    func testScannerPositiveControlTargetsReselectedFails() async {
        let problems = await Self.problems(.reselectsTargets)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([
                6: [.records, .commits, .fetches, .progress],
                8: [.records, .commits, .fetches, .progress],
                11: [.fetches],
                12: [.fetches, .progress],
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
            ]),
            "completed を流さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F16）：保存のたびに、総数をその窓の枚数で置き換える作りでは赤になる
    func testScannerPositiveControlTotalFromWindowFails() async {
        let problems = await Self.problems(.totalFromWindow)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([2: [.progress], 3: [.progress], 7: [.progress], 10: [.progress]]),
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
            expected: Self.red([6: [.progress], 7: [.progress], 12: [.progress]]),
            "種類を決め打ちする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F21）：保留を空に数える作りでは赤になる
    func testScannerPositiveControlHoldCountedAsSkyFails() async {
        let problems = await Self.problems(.holdCountedAsSky)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([1: [.progress], 6: [.progress], 12: [.progress]]),
            "保留を空に数える作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 取り出せない写真と判定器の失敗（場面12）

    /// 陽性対照（F22）：取り出せない写真が出たら、その窓の判定を保存せずに stopped(nil) で終える作りでは赤になる
    func testScannerPositiveControlStopsOnUnfetchableFails() async {
        let problems = await Self.problems(.stopsOnUnfetchable)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([12: [.records, .commits, .fetches, .progress]]),
            "取り出せない写真で止まる作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F23）：取り出せない写真を、未処理（その理由）として合わせて保存に入れる作り（数えない）では赤になる
    func testScannerPositiveControlUnfetchableRecordedAsPendingFails() async {
        let problems = await Self.problems(.recordsUnfetchableAsPending)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([12: [.records, .commits]]),
            "取り出せない写真を未処理として書く作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F24）：判定器が投げたら、その窓の判定を保存せずに stopped(nil) で終える作りでは赤になる
    func testScannerPositiveControlStopsOnClassifierFailureFails() async {
        let problems = await Self.problems(.stopsOnClassifierFailure)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([12: [.records, .commits, .fetches, .progress]]),
            "判定器の失敗で止まる作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F25）：判定器が投げた写真を、非該当として記録して数える作りでは赤になる
    func testScannerPositiveControlClassifierFailureAsNonSkyFails() async {
        let problems = await Self.problems(.classifierFailureAsNonSky)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([12: [.records, .commits, .progress]]),
            "判定器の失敗を非該当にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F26）：取り出せない写真と判定器が投げた写真も、判定した数に数える作りでは赤になる
    func testScannerPositiveControlSkippedCountedAsJudgedFails() async {
        let problems = await Self.problems(.countsSkippedAsJudged)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([12: [.progress]]),
            "飛ばした写真も数える作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照（F27）：判定済みで取り出せない写真の前の記録を、そのまま保存に入れ直す作りでは赤になる
    func testScannerPositiveControlUnfetchableRecordsRewrittenFails() async {
        let problems = await Self.problems(.rewritesUnfetchableRecords)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.red([12: [.commits]]),
            "取り出せない写真の記録を書き直す作りでは確かめが失敗するはず"
        )
    }
}

// MARK: - 壊した作り

/// スキャンを 1 か所だけ壊した作り。本物（SkyPhotoScanner）と同じ流れの写しで、壊す所だけを flaw で切り替える
private struct FlawedPhotoScanner: SkyScannerUnderTest {
    /// 壊す所（番号は承認された案の F1〜F27）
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
        /// F7：記録を読むが使わず、新しい記録を作る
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
        /// F16：保存のたびに、総数をその窓の枚数で置き換える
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
        /// F22：取り出せない写真が出たら、その窓の判定を保存せずに stopped(nil) で終える
        case stopsOnUnfetchable
        /// F23：取り出せない写真を、未処理（その理由）として合わせて保存に入れる（数えない）
        case recordsUnfetchableAsPending
        /// F24：判定器が投げたら、その窓の判定を保存せずに stopped(nil) で終える
        case stopsOnClassifierFailure
        /// F25：判定器が投げた写真を、非該当として記録し、非該当に数える
        case classifierFailureAsNonSky
        /// F26：取り出せない写真と判定器が投げた写真も、判定した数に数える
        case countsSkippedAsJudged
        /// F27：判定済みで取り出せない写真の前の記録を、そのまま保存に入れ直す
        case rewritesUnfetchableRecords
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

    /// 1 枚の取り出しと判定の結果（取り出せない・判定器が投げたを分けて扱うため）
    private enum PhotoResult: Sendable {
        case judged(SkyJudgeOutcome)
        case unfetchable(SkyPendingReason)
        case classifierFailed
    }

    /// 保存に入れる 1 枚（写真と、合わせる結果）
    private struct Source {
        let id: SkyPhotoID
        let outcome: SkyJudgeOutcome
    }

    /// 数え上げ（本物と同じ。総数は F16 で書き換えるので var）
    private struct Tally {
        let kind: SkyScanKind
        var total: Int
        var judged = 0
        var sky = 0
        var hold = 0
        var nonSky = 0

        mutating func count(_ outcome: SkyJudgeOutcome, holdAsSky: Bool) {
            guard case let .judged(classification, _) = outcome else {
                return
            }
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

        func progress(_ phase: SkyScanPhase) -> SkyScanProgress {
            SkyScanProgress(
                kind: kind, total: total, judged: judged, sky: sky, hold: hold, nonSky: nonSky,
                pending: [:], phase: phase
            )
        }
    }

    /// 本物と同じ流れ（窓ごとに「判定 → 記録を読む → 合わせる → 1 回保存 → running」）に、壊す所を差し込んだもの
    private func run(
        kind: SkyScanKind,
        targets given: [SkyPhotoID],
        continuation: AsyncStream<SkyScanProgress>.Continuation
    ) async {
        defer { continuation.finish() }

        let reportedKind = flaw == .kindFixedInitial ? SkyScanKind.initial : kind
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
                continuation.yield(Tally(kind: reportedKind, total: targets.count).progress(stopped))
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

        var tally = Tally(kind: reportedKind, total: targets.count)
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
                // F22・F24：その窓の判定を保存せずに終える
                continuation.yield(tally.progress(.stopped(nil)))
                return
            }
            if flaw == .dropsShortWindow, window.count < ports.policy.commitEvery {
                continue
            }

            var sources: [Source] = []
            var counted: [SkyJudgeOutcome] = []
            var unfetchable: [SkyPhotoID] = []
            for (offset, id) in window.enumerated() {
                guard let result = judging.results[offset] else {
                    continue
                }
                switch result {
                case let .judged(outcome):
                    sources.append(Source(id: id, outcome: outcome))
                    counted.append(outcome)
                case let .unfetchable(reason):
                    unfetchable.append(id)
                    if flaw == .recordsUnfetchableAsPending {
                        sources.append(Source(id: id, outcome: .pending(reason)))
                    }
                case .classifierFailed:
                    if flaw == .classifierFailureAsNonSky {
                        let outcome = SkyJudgeOutcome.judged(
                            SkyClassification(verdict: .nonSky, isHighConfidence: false), ports.classifier.version
                        )
                        sources.append(Source(id: id, outcome: outcome))
                        counted.append(outcome)
                    }
                }
            }
            guard !sources.isEmpty else {
                continue
            }

            // 記録を読む（F8 は始めに読んだもの）
            var index: SkyRecordIndex = [:]
            if flaw == .readsRecordsOnceAtStart {
                index = startIndex
            } else {
                var readIDs = Set(sources.map(\.id))
                if flaw == .rewritesUnfetchableRecords {
                    readIDs.formUnion(unfetchable)
                }
                do {
                    index = try await SkyFixture.index(ports.store.records(.ids(readIDs)))
                } catch {
                    // F19 は読めなくても空の一覧のまま進む
                    if flaw != .unreadableAsEmpty {
                        continuation.yield(tally.progress(.stopped(Self.featureError(error, otherwise: .storeUnreadable))))
                        return
                    }
                }
            }

            // 合わせる
            let date = flaw == .ignoresClock ? Date() : ports.now()
            let mergeIndex: SkyRecordIndex = flaw == .ignoresRecords ? [:] : index
            var upserts = sources.map { source in
                SkyAlbumRules.mergeJudgement(source.outcome, for: source.id, in: mergeIndex, at: date)
            }
            if flaw == .rewritesUnfetchableRecords {
                for id in unfetchable {
                    if let record = index[id], case .judged = record.outcome {
                        upserts.append(record)
                    }
                }
            }

            // 保存する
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

            for outcome in counted {
                tally.count(outcome, holdAsSky: flaw == .holdCountedAsSky)
            }
            if flaw == .countsSkippedAsJudged {
                tally.judged += window.count - counted.count
            }
            if flaw == .totalFromWindow {
                tally.total = window.count
            }
            continuation.yield(tally.progress(.running))
        }

        if let deferredFailure {
            continuation.yield(tally.progress(.stopped(deferredFailure)))
        } else if flaw != .omitsCompleted {
            continuation.yield(tally.progress(.completed))
        }
    }

    /// 窓の写真を、同時数の上限まで判定する（F5・F6 は上限、F11 は取り出しの引数、F22・F24 は途中で止めるかを変える）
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

    /// 1 枚を取り出して判定する（取り出せない理由と、判定器が投げたことを残す）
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
            return .unfetchable(.iCloudOnly)
        case let .failed(error):
            if case .permissionInsufficient = error {
                return .unfetchable(.permissionChanged)
            }
            return .unfetchable(.loadFailed)
        }
    }

    /// F22・F24：この結果で窓の判定を止めるか
    private static func interrupts(_ result: PhotoResult, flaw: Flaw) -> Bool {
        switch (flaw, result) {
        case (.stopsOnUnfetchable, .unfetchable), (.stopsOnClassifierFailure, .classifierFailed):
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
