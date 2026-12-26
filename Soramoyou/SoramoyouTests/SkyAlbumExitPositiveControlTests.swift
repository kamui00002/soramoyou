//
//  SkyAlbumExitPositiveControlTests.swift ⭐️
//  SoramoyouTests
//
//  空写真の自動アルバムの出口（専用アルバムの準備・同じ名前のアルバムの扱い・確かめた写真を渡す部分・
//  消えた後の作り直しと改名・出口に渡す名前・アルバムから外す部分）の陽性対照
//  （Kiro sky-photo-auto-album タスク12.1〜タスク12.4・タスク14.5・要件16.11）
//
//  - 出口を 1 か所だけ壊した作り（FlawedAlbumExit）を、本物と同じ台本（SkyAlbumExitTests の SkyAlbumExitScript）の
//    全部の場面（準備の場面 → 選んだ結果を受ける場面 → 渡す場面 → 作り直しの場面 → 改名の場面 → 名前を違えた場面 →
//    外す場面の順）に流す
//  - 見つけた破れが、壊した所の分とぴったり同じで、本物の確かめ（破れが空）が XCTExpectFailure の中で赤になることを見る
//    （SkyRuleTable.assertFlawCaught）。期待の破れ（赤のマス）は、流す前に場面から手で決めた
//  - 壊した作りはこのファイルの中だけに置く（出荷版に切り替えの旗を置かない）
//  - 準備と受け方を壊した作り（1〜26）は、渡す口と作り直しを本物と同じに動かす（渡す口と作り直しは、準備と受け方の
//    壊した読み方・書き方を通さない）。渡す口を壊した作り（27〜54・69）は、準備と受け方と作り直しを本物と同じに動かす。
//    作り直しを壊した作り（55〜77。69 を除く）は、作り直しの中だけを壊す。出口に渡す名前を壊した作り（78）は、
//    組むときに渡された名前を捨てるだけで、どの口も本物と同じ決め方をする。受け方で名前を見直す作り（79）は、受け方の中だけを壊す。
//    アルバムから外す口を壊した作り（80〜98・タスク14.5）は、外す口の中だけを壊す
//  - タスク12.3 で足した作り直しの続きの場面（C12・C15 は準備、C13 は渡す手で終わる）と改名の場面（N1 は渡す手）は、
//    準備や渡す口を壊した作り（3・4・5・6・7・12・29・38・39・40・42・43・46）でも赤になるので、その分を期待に足した
//  - タスク12.4 で足した名前を違えた場面（T1〜T3）は、写し元（P7・R1・C10）の名前だけを差し替えた場面なので、
//    写し元で赤になる作り（1・16・24・25・58・59・65・67・68・77）でも同じ項目が赤になる。その分を期待に足した
//    （壊した出口と偽物は設定の名前を直に読まず、偽物の名前探しは文字列の一致なので、名前を差し替えても決め方は変わらない）
//  - タスク12.4 で足した受け方の改名の場面（N2・N3）は、受け方を壊した作り（17・22・24・25・26）でも赤になるので、
//    その分を期待に足した（流す前に、壊した出口の流れを場面ごとにたどって決めた）
//  - タスク14.5 で足した外す場面（M1〜M17）は、外す口だけを呼ぶ。壊した出口の外す口は本物のそのままの写しで、記録の状態を
//    load() を通さずに読み、壊した所 1〜79 の旗を見ない（名前を読むのも 90 の中だけ）ので、1〜79 の作りでは M 場面は赤にならない。
//    80〜98 の作りは外す口の中だけを壊すので、前からの場面（P・R・D・C・N・T）は外す口を呼ばず、赤にならない
//    （流す前に、両方を場面ごとにたどって決めた）
//  - 赤の無いマス（228 マス中 9）：R5・R6 の記録（作れないと書く ID が無いので、当てはまる作りが無い）／
//    R1 の結果（返すのは窓口が返した ID・決まった名前・空の中身だけで、ここを変える作りは呼び出しと記録の方で赤になる。
//    名前の部分は、写しの T2 の結果が 78 で赤になる）／M1・M17 の結果（外せて書けたときに返すのは true だけで、ここを変える作りを
//    置いていない。外せなかったとする 98 は、前後が同じ印の窓になる M13 でだけ赤になる）／M7 の記録（許可が足りないときに
//    記録を書く作り〔10・75 の写し〕を置いていない）／M14 の呼び出し・M15 の呼び出しと記録（状態や記録が読めないときに
//    ライブラリを呼ぶ・記録を書く作りを置いていない。94 は初期値で書き直すが呼び出しは本物と同じ、95 は何も呼ばず書かずに false を返す）。
//    どれも陽性対照が無いので、検証済みとは言わない。渡す場面（D1〜D15）の 45 マスと、作り直しの場面（C1〜C15）・
//    改名の場面（N1〜N3）の 54 マスと、名前を違えた場面（T1〜T3）の 9 マスと、外す場面（M1〜M17）のほかの 45 マスは、
//    どれも少なくとも 1 つの作りで赤になる
//

import Foundation
@testable import Soramoyou
import XCTest

final class SkyAlbumExitPositiveControlTests: XCTestCase {
    // MARK: - 道具

    /// 3 つの項目の全部（結果・呼び出し・記録）
    private static let everyItem = SkyAlbumExitItem.allCases

    /// 壊した作りを、全部の場面に流した破れ
    private static func problems(_ flaw: FlawedAlbumExit.Flaw) async -> [String] {
        await SkyAlbumExitScript.problems(SkyAlbumExitScript.allScenes, FlawedAlbumExit.maker(flaw))
    }

    /// 赤のマス（場面の番号と項目）を、流し手の破れの文の形にし、場面の順・項目の順に並べる
    ///
    /// 台本に無い番号を書いたら、その番号の文を足す（期待と合わなくなり、陽性対照が赤のまま見つかる）
    private static func broken(_ marks: (String, [SkyAlbumExitItem])...) -> [String] {
        let scenes = SkyAlbumExitScript.allScenes
        var lines: [String] = []
        for scene in scenes {
            let items = marks.filter { $0.0 == scene.code }.flatMap(\.1)
            for item in SkyAlbumExitItem.allCases where items.contains(item) {
                lines.append("\(scene.label)・\(item.rawValue)：期待と違う")
            }
        }
        for (code, _) in marks where !scenes.contains(where: { $0.code == code }) {
            lines.append("台本に無い場面：\(code)")
        }
        return lines
    }

    // MARK: - 準備（prepare）を壊した作り

    /// 陽性対照 1（タスク12.4 の指定・要件8.4）：同じ名前が 1 つなら選ばせずに記録して使う作りでは赤になる
    ///
    /// タスク12.4 で、名前を違えた T1（P7 の写し）も赤に足した
    func testPositiveControl01SingleSameTitledAdoptedFails() async {
        let problems = await Self.problems(.adoptSingleSameTitled)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("P7", Self.everyItem), ("R8", Self.everyItem), ("T1", Self.everyItem)),
            "同じ名前が 1 つなら選ばせずに使う作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 2（要件8.7）：同じ名前が複数なら最初の 1 つを使う作りでは赤になる
    func testPositiveControl02FirstOfManySameTitledAdoptedFails() async {
        let problems = await Self.problems(.adoptFirstOfManySameTitled)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("P8", Self.everyItem)),
            "同じ名前が複数なら最初の 1 つを使う作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 3（要件8.3・要件8.4）：記録の ID を見ずに名前で探す作りでは赤になる
    ///
    /// タスク12.3 で、作り直しの続きで準備を読む C12・C15 も赤に足した（作り直した a02 が同じ名前で見つかり conflict になる）
    func testPositiveControl03RecordedIDIgnoredFails() async {
        let problems = await Self.problems(.ignoreRecordedID)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("P1", [.outcome, .calls]),
                ("P2", [.outcome, .calls]),
                ("P3", [.outcome, .calls]),
                ("P4", [.outcome, .calls]),
                ("P5", [.calls]),
                ("C12", [.outcome, .calls]),
                ("C15", [.outcome, .calls])
            ),
            "記録の ID を見ずに名前で探す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 4（要件8.4）：記録に ID があっても先に名前で探す作りでは赤になる
    ///
    /// タスク12.3 で、作り直しの続きで準備を読む C12・C15 の呼び出しも赤に足した
    func testPositiveControl04TitleSearchedBeforeRecordedIDFails() async {
        let problems = await Self.problems(.searchTitleBeforeRecordedID)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("P1", [.calls]),
                ("P2", [.calls]),
                ("P3", [.calls]),
                ("P4", [.calls]),
                ("P5", [.calls]),
                ("C12", [.calls]),
                ("C15", [.calls])
            ),
            "記録に ID があっても先に名前で探す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 5（要件8.8・要件8.4）：消えたら名前で探す作りでは赤になる
    ///
    /// タスク12.3 で、作れたが書けなかった後の準備 C15 も赤に足した（作り直しで作った a02 が同じ名前で見つかる）
    func testPositiveControl05TitleSearchedWhenMissingFails() async {
        let problems = await Self.problems(.searchTitleWhenMissing)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("P4", [.outcome, .calls]), ("C15", [.outcome, .calls])),
            "消えたら名前で探す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 6（要件8.9）：消えたら作る作りでは赤になる
    ///
    /// タスク12.3 で、作れたが書けなかった後の準備 C15 も赤に足した（準備で作って書こうとし、空き容量の不足で unavailable になる）
    func testPositiveControl06CreatedWhenMissingFails() async {
        let problems = await Self.problems(.createWhenMissing)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("P4", Self.everyItem), ("C15", Self.everyItem)),
            "消えたら作る作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 7（要件8.8・要件8.9）：消えたら記録の ID を消す作りでは赤になる
    ///
    /// タスク12.3 で、作れたが書けなかった後の準備 C15 の記録も赤に足した（書こうとして投げた commit も試みた回数に入る）
    func testPositiveControl07RecordedIDClearedWhenMissingFails() async {
        let problems = await Self.problems(.clearIDWhenMissing)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("P4", [.record]), ("C15", [.record])),
            "消えたら記録の ID を消す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 8（要件4.14）：記録に ID があるときの許可不足を「消えた」にする作りでは赤になる
    func testPositiveControl08PermissionAsMissingFails() async {
        let problems = await Self.problems(.permissionAsMissing)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("P5", [.outcome])),
            "許可不足を「消えた」にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 9（要件4.14）：記録に ID が無いときの許可不足を「同じ名前が無い」にする作りでは赤になる
    func testPositiveControl09PermissionAsNoSameTitledFails() async {
        let problems = await Self.problems(.permissionAsNoSameTitled)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("P9", [.outcome])),
            "許可不足を「同じ名前が無い」にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 10（要件4.14）：取り出せないときに記録の ID を空にして書く作りでは赤になる
    func testPositiveControl10RecordedIDClearedWhenUnreadableFails() async {
        let problems = await Self.problems(.clearIDWhenUnreadable)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("P5", [.record]), ("P9", [.record])),
            "取り出せないときに記録の ID を空にして書く作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 11（要件8.12）：名前が変わったら「消えた」にする作りでは赤になる
    func testPositiveControl11RenamedAsMissingFails() async {
        let problems = await Self.problems(.renamedAsMissing)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("P3", [.outcome])),
            "名前が変わったら「消えた」にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 12（prepare は読むだけ）：ready のたびに記録を書き直す作りでは赤になる
    ///
    /// タスク12.3 で、作り直しの続きで準備を読む C12 の記録も赤に足した
    func testPositiveControl12RewrittenOnReadyFails() async {
        let problems = await Self.problems(.rewriteOnReady)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("P1", [.record]), ("P2", [.record]), ("P3", [.record]), ("C12", [.record])),
            "ready のたびに記録を書き直す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 13（要件8.1）：準備でアルバムを作る作りでは赤になる
    func testPositiveControl13CreatedInPreparationFails() async {
        let problems = await Self.problems(.createInPrepare)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("P6", Self.everyItem)),
            "準備でアルバムを作る作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 14（タスク9.2 で避けた形）：読めない記録を初期値で書き直して続ける作りでは赤になる（準備と受け方の両方）
    func testPositiveControl14UnreadableStoreOverwrittenFails() async {
        let problems = await Self.problems(.overwriteUnreadableStore)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("P10", Self.everyItem), ("R9", Self.everyItem)),
            "読めない記録を初期値で書き直す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 15（要件4.14・要件8.1）：名前で探せなければ作ってみる作りでは赤になる
    func testPositiveControl15CreatedWhenSearchFailsFails() async {
        let problems = await Self.problems(.createWhenSearchFails)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("P9", [.calls])),
            "名前で探せなければ作ってみる作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 選んだ結果の受け方（resolve）を壊した作り

    /// 陽性対照 16（要件8.6）：新しく作るを選んでも、同じ名前があれば使う作りでは赤になる
    ///
    /// タスク12.4 で、名前を違えた T2（R1 の写し）の呼び出しも赤に足した
    func testPositiveControl16SameTitledReusedOnCreateNewFails() async {
        let problems = await Self.problems(.reuseSameTitledOnCreateNew)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("R1", [.calls]),
                ("R2", Self.everyItem),
                ("R5", [.calls]),
                ("R6", [.calls]),
                ("R7", [.calls]),
                ("R8", [.calls]),
                ("T2", [.calls])
            ),
            "新しく作るを選んでも同じ名前を使う作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 17（要件8.4）：使う ID を読まずに記録する作りでは赤になる
    ///
    /// タスク12.4 で、改名の N2 の結果と呼び出しも赤に足した（読まないので、名前と中身が決まった名前・空になる）
    func testPositiveControl17ChosenRecordedWithoutReadingFails() async {
        let problems = await Self.problems(.recordChosenWithoutReading)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("R3", [.outcome, .calls]),
                ("R4", Self.everyItem),
                ("R13", Self.everyItem),
                ("N2", [.outcome, .calls])
            ),
            "使う ID を読まずに記録する作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 18（2 つ目を作らない）：作れなければ 1 回頼み直す作りでは赤になる
    func testPositiveControl18CreationRetriedFails() async {
        let problems = await Self.problems(.retryCreationOnce)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("R5", [.calls]), ("R6", [.calls])),
            "作れなければ頼み直す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 19（要件4.14）：作るときの許可不足を createFailed にする作りでは赤になる
    func testPositiveControl19PermissionAsCreateFailedFails() async {
        let problems = await Self.problems(.permissionAsCreateFailed)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("R6", [.outcome])),
            "作るときの許可不足を createFailed にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 20（要件4.14）：使うときの許可不足を albumMissing にする作りでは赤になる
    func testPositiveControl20PermissionAsMissingOnUseFails() async {
        let problems = await Self.problems(.permissionAsMissingOnUse)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("R13", [.outcome])),
            "使うときの許可不足を albumMissing にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 21（エラーを直さない）：受け方の失敗を全部 createFailed(.other) にする作りでは赤になる
    func testPositiveControl21EveryFailureAsCreateFailedFails() async {
        let problems = await Self.problems(.everyFailureAsCreateFailed)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("R4", [.outcome]),
                ("R5", [.outcome]),
                ("R6", [.outcome]),
                ("R7", [.outcome]),
                ("R9", [.outcome]),
                ("R11", [.outcome]),
                ("R12", [.outcome]),
                ("R13", [.outcome])
            ),
            "失敗を全部 createFailed にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 22（記録を読む前に作らない）：新しく作るとき、記録を読む前に作る作りでは赤になる
    ///
    /// タスク12.4 で、改名の N3 の呼び出しも赤に足した（記録のアルバムを返すが、その前に作る口を呼ぶ）
    func testPositiveControl22CreatedBeforeLoadingFails() async {
        let problems = await Self.problems(.createBeforeLoading)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("R9", [.calls]), ("R11", [.calls]), ("N3", [.calls])),
            "記録を読む前に作る作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 23（2 つ目を作らない）：書けなければもう一度作って書く作りでは赤になる
    func testPositiveControl23CreatedAgainWhenRecordFailsFails() async {
        let problems = await Self.problems(.createAgainWhenRecordFails)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("R7", [.calls, .record]), ("R8", Self.everyItem)),
            "書けなければもう一度作る作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 24（要件8.1）：作った・選んだ ID を記録に書かない作りでは赤になる
    ///
    /// 案の赤のマスは「R1〜R3・R7・R8 の記録」。書かない（commit を呼ばない）と R7 は storageFull を投げずに
    /// アルバムを返すので、R7 の結果も赤になる（流す前に場面をたどった読み。案との違いは報告に書いた）。
    /// タスク12.4 で、名前を違えた T2（R1 の写し）と改名の N2 の記録も赤に足した
    func testPositiveControl24IDNotRecordedFails() async {
        let problems = await Self.problems(.skipRecordingID)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("R1", [.record]),
                ("R2", [.record]),
                ("R3", [.record]),
                ("R7", [.outcome, .record]),
                ("R8", [.record]),
                ("N2", [.record]),
                ("T2", [.record])
            ),
            "作った・選んだ ID を書かない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 25（要件8.1）：初期値に ID だけを入れて書く作り（設定・印・初回済みを消す）では赤になる
    ///
    /// タスク12.4 で、名前を違えた T2（R1 の写し）と改名の N2 の記録も赤に足した
    func testPositiveControl25RecordedOntoInitialStateFails() async {
        let problems = await Self.problems(.recordOntoInitialState)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("R1", [.record]), ("R3", [.record]), ("N2", [.record]), ("T2", [.record])),
            "初期値に ID だけを入れて書く作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 26（要件8.9・要件8.10）：記録の ID を見ずに選択どおりにする作りでは赤になる
    ///
    /// タスク12.4 で、改名の N3 も赤に足した（記録のアルバムを見ずに、選んだ「新しく作る」で作って書く）
    func testPositiveControl26ChoiceFollowedOverRecordedIDFails() async {
        let problems = await Self.problems(.followChoiceOverRecordedID)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("R10", Self.everyItem),
                ("R11", Self.everyItem),
                ("R12", Self.everyItem),
                ("N3", Self.everyItem)
            ),
            "記録の ID を見ずに選択どおりにする作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 渡す口（deliver）を壊した作り（タスク12.2）

    /// 陽性対照 27（タスク12.4 の指定を前倒し・要件8.16）：入っている写真を飛ばさない作りでは赤になる
    func testPositiveControl27PresentPhotosNotSkippedFails() async {
        let problems = await Self.problems(.addPresentPhotos)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("D2", Self.everyItem), ("D3", Self.everyItem), ("D8", [.calls])),
            "入っている写真を飛ばさない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 28（2026-11-28 の利用者の決定・タスク10.6）：もう入っていた写真を追加済みにしない作りでは赤になる
    func testPositiveControl28AlreadyPresentNotRecordedFails() async {
        let problems = await Self.problems(.skipAlreadyPresentInRecord)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("D2", [.record]), ("D3", [.record]), ("D8", [.record])),
            "もう入っていた写真を追加済みにしない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 29（1 回の変更で加える）：写真ごとに加える口を呼ぶ作りでは赤になる
    ///
    /// タスク12.3 で、2 枚を渡す C13（作り直しの続き）と N1（改名）の呼び出しと記録も赤に足した
    func testPositiveControl29AddedOnePhotoAtATimeFails() async {
        let problems = await Self.problems(.addOnePhotoAtATime)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("D1", [.calls, .record]),
                ("D2", [.calls, .record]),
                ("D8", [.calls]),
                ("D9", [.calls, .record]),
                ("D10", Self.everyItem),
                ("D12", [.calls]),
                ("D15", [.calls]),
                ("C13", [.calls, .record]),
                ("N1", [.calls, .record])
            ),
            "写真ごとに加える口を呼ぶ作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 30（要件8.16）：加える写真が残っていなくても加える口を呼ぶ作りでは赤になる
    func testPositiveControl30AddedWhenNothingRemainsFails() async {
        let problems = await Self.problems(.addEvenWhenNothingRemains)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("D3", [.calls, .record])),
            "加える写真が残っていなくても加える口を呼ぶ作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 31（除外だけはアルバムを読まない）：除外だけでもアルバムを読む作りでは赤になる
    func testPositiveControl31AlbumReadForExclusionsOnlyFails() async {
        let problems = await Self.problems(.readAlbumForExclusionsOnly)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("D4", [.outcome, .calls])),
            "除外だけでもアルバムを読む作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 32（要件8.1：作るのは確定のときの resolve だけ）：記録に ID が無ければ渡す口で作る作りでは赤になる
    func testPositiveControl32CreatedWithoutRecordedIDFails() async {
        let problems = await Self.problems(.createWhenNoRecordedIDOnDeliver)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("D5", Self.everyItem)),
            "記録に ID が無ければ作る作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 33（要件8.9）：記録の ID のアルバムが消えていたら渡す口で作る作りでは赤になる
    func testPositiveControl33CreatedWhenMissingOnDeliverFails() async {
        let problems = await Self.problems(.createWhenMissingOnDeliver)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("D6", Self.everyItem)),
            "消えていたら作る作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 34（要件8.4・要件8.8）：記録の ID のアルバムが消えていたら名前で探して使う作りでは赤になる
    func testPositiveControl34TitleSearchedWhenMissingOnDeliverFails() async {
        let problems = await Self.problems(.searchTitleWhenMissingOnDeliver)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("D6", Self.everyItem)),
            "消えていたら名前で探す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 35（要件8.19：自動ではやり直さない）：加えられなければ 1 回頼み直す作りでは赤になる
    func testPositiveControl35AddRetriedFails() async {
        let problems = await Self.problems(.retryAddOnce)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("D8", [.calls]), ("D14", [.calls])),
            "加えられなければ頼み直す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 36（タスク10.6 の利用者の決定：失敗した回も除外を残す）：加える段で失敗した回は除外を書かない作りでは赤になる
    func testPositiveControl36ExclusionsDroppedOnFailureFails() async {
        let problems = await Self.problems(.dropExclusionsOnFailure)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("D5", [.record]),
                ("D6", [.record]),
                ("D7", [.record]),
                ("D8", [.record]),
                ("D10", [.record]),
                ("D14", [.record]),
                ("D15", [.record])
            ),
            "失敗した回は除外を書かない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 37（要件8.17）：届かなかった写真も追加済みにする作りでは赤になる
    func testPositiveControl37UndeliveredRecordedAsAddedFails() async {
        let problems = await Self.problems(.recordUndeliveredAsAdded)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("D5", [.record]),
                ("D6", [.record]),
                ("D7", [.record]),
                ("D8", [.record]),
                ("D9", [.record]),
                ("D15", [.record])
            ),
            "届かなかった写真も追加済みにする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 38（要件10.11：書き込みの窓を残す）：書き込みの窓を状態に残さない作りでは赤になる
    ///
    /// タスク12.3 で、渡す手を持つ C13・N1 の記録も赤に足した
    func testPositiveControl38WriteWindowDroppedFails() async {
        let problems = await Self.problems(.dropWriteWindow)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("D1", [.record]),
                ("D2", [.record]),
                ("D9", [.record]),
                ("C13", [.record]),
                ("N1", [.record])
            ),
            "書き込みの窓を残さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 39（1 回の保存）：書き換えた記録と状態を 2 回に分けて保存する作りでは赤になる
    ///
    /// タスク12.3 で、渡す手を持つ C13・N1 の記録も赤に足した
    func testPositiveControl39RecordsAndStateCommittedSeparatelyFails() async {
        let problems = await Self.problems(.commitRecordsAndStateSeparately)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("D1", [.record]),
                ("D2", [.record]),
                ("D9", [.record]),
                ("C13", [.record]),
                ("N1", [.record])
            ),
            "記録と状態を 2 回に分けて保存する作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 40（タスク8.5 の申し送り）：今もある写真で絞らずに加える作りでは赤になる
    ///
    /// タスク12.3 で、渡す手を持つ C13・N1 の呼び出しも赤に足した
    func testPositiveControl40ExistenceNotCheckedFails() async {
        let problems = await Self.problems(.skipExistenceCheck)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("D1", [.calls]),
                ("D2", [.calls]),
                ("D8", [.calls]),
                ("D9", Self.everyItem),
                ("D10", [.calls]),
                ("D12", [.calls]),
                ("D13", [.calls]),
                ("D14", [.calls]),
                ("D15", [.calls]),
                ("C13", [.calls]),
                ("N1", [.calls])
            ),
            "今もある写真で絞らない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 41（タスク8.5 の申し送り）：直後の印が読めなければ、読み直さずに届かなかったとする作りでは赤になる
    func testPositiveControl41HistoryUnavailableAsUndeliveredFails() async {
        let problems = await Self.problems(.treatHistoryUnavailableAsUndelivered)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("D10", Self.everyItem), ("D15", [.calls])),
            "直後の印が読めなければ届かなかったとする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 42（記録を書き換える時刻は時計で読む）：渡された時計を使わない作りでは赤になる
    ///
    /// タスク12.3 で、渡す手を持つ C13・N1 の記録も赤に足した（壊したのは渡す口の時計だけ）
    func testPositiveControl42ClockIgnoredFails() async {
        let problems = await Self.problems(.ignoreClock)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("D1", [.record]),
                ("D2", [.record]),
                ("D3", [.record]),
                ("D4", [.record]),
                ("D5", [.record]),
                ("D6", [.record]),
                ("D7", [.record]),
                ("D8", [.record]),
                ("D9", [.record]),
                ("D10", [.record]),
                ("D15", [.record]),
                ("C13", [.record]),
                ("N1", [.record])
            ),
            "時計を使わない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 43（計画の並びのまま加える）：加える写真を識別子の順に並べ替える作りでは赤になる
    ///
    /// タスク12.3 で、並びを識別子の順と違えて 2 枚を渡す C13・N1 の呼び出しも赤に足した
    func testPositiveControl43AddedInIdentifierOrderFails() async {
        let problems = await Self.problems(.addInIdentifierOrder)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("D1", [.calls]),
                ("D2", [.calls]),
                ("D8", [.calls]),
                ("D9", [.calls]),
                ("D10", [.calls]),
                ("D12", [.calls]),
                ("D15", [.calls]),
                ("C13", [.calls]),
                ("N1", [.calls])
            ),
            "加える並びを識別子の順にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 44（要件8.18：失敗を示す）：保存できなくても失敗を返さない作りでは赤になる
    func testPositiveControl44SaveFailureSwallowedFails() async {
        let problems = await Self.problems(.swallowSaveFailure)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("D12", [.outcome])),
            "保存できなくても失敗を返さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 45（要件8.4）：記録の状態を読めなくても、名前で探した最初のアルバムに加える作りでは赤になる
    func testPositiveControl45AddedByTitleWhenStateUnreadableFails() async {
        let problems = await Self.problems(.addByTitleWhenStateUnreadable)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("D11", [.outcome, .calls])),
            "記録の状態を読めなくても加える作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 46（加わった写真ともう入っていた写真を分けて返す）：結果の 2 つを取り違える作りでは赤になる
    ///
    /// タスク12.3 で、渡す手で終わる C13・N1 の結果も赤に足した
    func testPositiveControl46DeliveredAndPresentSwappedFails() async {
        let problems = await Self.problems(.swapDeliveredAndPresent)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("D1", [.outcome]),
                ("D2", [.outcome]),
                ("D3", [.outcome]),
                ("D8", [.outcome]),
                ("D9", [.outcome]),
                ("D10", [.outcome]),
                ("D12", [.outcome]),
                ("D13", [.outcome]),
                ("C13", [.outcome]),
                ("N1", [.outcome])
            ),
            "結果の加わった写真ともう入っていた写真を取り違える作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 47（要件4.14）：アルバムを読めない（許可の不足）ときを albumMissing にする作りでは赤になる
    func testPositiveControl47PermissionAsMissingOnDeliverFails() async {
        let problems = await Self.problems(.permissionAsMissingOnDeliver)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("D7", [.outcome])),
            "渡すときの許可の不足を albumMissing にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 48（要件4.14）：アルバムを読めないときに、空の中身として続ける作りでは赤になる
    func testPositiveControl48UnreadableAlbumTreatedAsEmptyFails() async {
        let problems = await Self.problems(.treatUnreadableAlbumAsEmpty)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("D7", [.calls])),
            "読めないアルバムを空の中身として続ける作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 49（最初の失敗を残す）：記録の段の失敗で、加える段の失敗を上書きする作りでは赤になる
    func testPositiveControl49LaterFailureOverridesFirstFails() async {
        let problems = await Self.problems(.laterFailureOverridesFirst)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("D14", [.outcome])),
            "後の失敗で最初の失敗を上書きする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 50（読めなければ保存しない）：写真の記録を読めなければ、空として続けて保存する作りでは赤になる
    func testPositiveControl50UnreadableRecordsTreatedAsEmptyFails() async {
        let problems = await Self.problems(.treatUnreadableRecordsAsEmpty)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("D13", [.outcome, .record])),
            "読めない記録を空として保存する作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 51（読めない記録を書き直さない）：記録の状態を読めなければ、初期値の状態で続ける作りでは赤になる
    func testPositiveControl51InitialStateUsedWhenUnreadableFails() async {
        let problems = await Self.problems(.continueWithInitialStateWhenUnreadable)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("D11", [.outcome, .record])),
            "記録の状態を読めなければ初期値で続ける作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 52（保存は 1 回）：保存できなければ 1 回頼み直す作りでは赤になる
    func testPositiveControl52CommitRetriedFails() async {
        let problems = await Self.problems(.retryCommitOnce)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("D12", [.record]), ("D14", [.record])),
            "保存を頼み直す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 53（要件8.17・タスク8.5 の申し送り）：直後の印が読めなければ、読み直さずに全部届いたとする作りでは赤になる
    func testPositiveControl53HistoryUnavailableAsDeliveredFails() async {
        let problems = await Self.problems(.assumeDeliveredWhenHistoryUnavailable)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("D10", [.calls]), ("D15", Self.everyItem)),
            "直後の印が読めなければ全部届いたとする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 54（タスク12.2：飛ばした後に残りが無ければ、確かめる写真が無いので読み取りの口を呼ばない）：
    /// 残りが無くても空の集まりで今もある写真を確かめる作りでは赤になる
    func testPositiveControl54ExistenceCheckedWhenNothingLeftFails() async {
        let problems = await Self.problems(.checkExistenceWhenNothingLeft)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("D3", [.calls])),
            "残りが無くても今もある写真を確かめる作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 作り直し（recreate）と改名を壊した作り（タスク12.3）

    /// 陽性対照 55（二度押しで 2 つ目を作らない・要件8.12）：記録の ID のアルバムがあっても作る作りでは赤になる
    func testPositiveControl55RecreatedWhenPresentFails() async {
        let problems = await Self.problems(.recreateEvenWhenPresent)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("C2", Self.everyItem), ("C3", Self.everyItem)),
            "記録の ID のアルバムがあっても作る作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 56（作り直しは ID があって消えたときだけ・要件8.1）：記録に ID が無くても作る作りでは赤になる
    func testPositiveControl56RecreatedWithoutRecordedIDFails() async {
        let problems = await Self.problems(.recreateWithoutRecordedID)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("C4", Self.everyItem)),
            "記録に ID が無くても作る作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 57（要件4.14）：許可の不足を消えたと扱って作り直しへ進む作りでは赤になる
    ///
    /// 限定アクセスでは今もある写真の確かめも同じ許可の門で投げるので、結果と記録は本物と同じになり、呼び出しだけが赤になる
    func testPositiveControl57RecreatedOnPermissionErrorFails() async {
        let problems = await Self.problems(.recreateOnPermissionError)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("C5", [.calls])),
            "許可の不足を消えたと扱って作り直す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 58（要件8.4：名前の一致だけで使わない）：作り直しで名前で探して同じ名前のアルバムを使う作りでは赤になる
    ///
    /// タスク12.4 で、名前を違えた T3（C10 の写し）の呼び出しも赤に足した
    func testPositiveControl58SameTitledAdoptedOnRecreateFails() async {
        let problems = await Self.problems(.adoptSameTitledOnRecreate)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("C1", [.calls]),
                ("C3", [.calls]),
                ("C8", [.calls]),
                ("C9", [.calls]),
                ("C10", [.calls]),
                ("C11", Self.everyItem),
                ("C12", [.calls]),
                ("C13", [.calls]),
                ("C14", [.calls]),
                ("C15", [.calls]),
                ("T3", [.calls])
            ),
            "作り直しで名前で探して使う作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 59（要件8.10：新しい ID で記録を置き換える）：記録の ID を置き換えない作りでは赤になる
    ///
    /// タスク12.4 で、名前を違えた T3（C10 の写し）の記録も赤に足した
    func testPositiveControl59RecordedIDNotReplacedFails() async {
        let problems = await Self.problems(.keepOldIDOnRecreate)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("C1", [.record]),
                ("C3", Self.everyItem),
                ("C10", [.record]),
                ("C11", [.record]),
                ("C12", Self.everyItem),
                ("C13", Self.everyItem),
                ("T3", [.record])
            ),
            "記録の ID を置き換えない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 60（要件8.22・タスク10.9 の規則）：前の追加済みを確認待ちに戻さない作りでは赤になる
    func testPositiveControl60AfterRecreateSkippedFails() async {
        let problems = await Self.problems(.skipAfterRecreate)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("C1", [.record]),
                ("C3", [.record]),
                ("C11", [.record]),
                ("C12", [.record]),
                ("C13", [.record])
            ),
            "前の追加済みを確認待ちに戻さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 61（要件8.22：ライブラリに残るものだけを戻す）：今もある写真を確かめずに追加済みを全部戻す作りでは赤になる
    func testPositiveControl61ReturnedWithoutExistenceCheckFails() async {
        let problems = await Self.problems(.returnWithoutExistenceCheck)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("C1", [.calls, .record]),
                ("C3", [.calls]),
                ("C8", [.calls]),
                ("C9", [.calls]),
                ("C11", [.calls]),
                ("C12", [.calls]),
                ("C13", [.calls]),
                ("C14", [.calls]),
                ("C15", [.calls])
            ),
            "今もある写真を確かめずに戻す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 62（1 回の保存・タスク10.9 の申し送り）：新しい ID と戻した記録を 2 回に分けて保存する作りでは赤になる
    func testPositiveControl62IDAndRecordsCommittedSeparatelyFails() async {
        let problems = await Self.problems(.commitIDAndRecordsSeparately)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("C1", [.record]),
                ("C3", [.record]),
                ("C11", [.record]),
                ("C12", [.record]),
                ("C13", [.record])
            ),
            "新しい ID と戻した記録を 2 回に分けて保存する作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 63（要件8.11）：作り直したアルバムに前の追加済みを入れ直す作りでは赤になる
    func testPositiveControl63PreviousPhotosReaddedFails() async {
        let problems = await Self.problems(.readdPreviousOnRecreate)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("C1", [.calls]),
                ("C3", [.outcome, .calls]),
                ("C9", [.calls]),
                ("C11", [.calls]),
                ("C12", [.outcome, .calls]),
                ("C13", Self.everyItem),
                ("C14", [.calls]),
                ("C15", [.calls])
            ),
            "前の追加済みを入れ直す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 64（2 つ目を作らない）：作り直しで作れなければ 1 回頼み直す作りでは赤になる
    func testPositiveControl64RecreateCreationRetriedFails() async {
        let problems = await Self.problems(.retryRecreateCreation)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("C8", [.calls])),
            "作り直しで作れなければ頼み直す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 65（記録を読む前に作らない）：作り直しで記録を読む前に作る作りでは赤になる
    ///
    /// タスク12.4 で、名前を違えた T3（C10 の写し）の呼び出しも赤に足した
    func testPositiveControl65CreatedBeforeLoadingOnRecreateFails() async {
        let problems = await Self.problems(.createBeforeLoadingOnRecreate)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("C1", [.calls]),
                ("C2", [.calls]),
                ("C3", [.calls]),
                ("C4", [.calls]),
                ("C5", [.calls]),
                ("C6", [.calls]),
                ("C7", [.calls]),
                ("C8", [.calls]),
                ("C9", [.calls]),
                ("C10", [.calls]),
                ("C11", [.calls]),
                ("C12", [.calls]),
                ("C13", [.calls]),
                ("C14", [.calls]),
                ("C15", [.calls]),
                ("T3", [.calls])
            ),
            "作り直しで記録を読む前に作る作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 66（2 つ目を作らない）：作り直しで保存できなければもう一度作って保存する作りでは赤になる
    func testPositiveControl66CreatedAgainWhenRecreateSaveFailsFails() async {
        let problems = await Self.problems(.createAgainWhenRecreateSaveFails)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("C9", [.calls, .record]),
                ("C14", [.calls, .record]),
                ("C15", [.calls, .record])
            ),
            "作り直しで保存できなければもう一度作る作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 67（作ったアルバムを返す）：作り直しで前の ID を返す作りでは赤になる
    ///
    /// タスク12.4 で、名前を違えた T3（C10 の写し）の結果も赤に足した
    func testPositiveControl67OldIDReturnedFails() async {
        let problems = await Self.problems(.returnOldIDOnRecreate)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("C1", [.outcome]), ("C10", [.outcome]), ("C11", [.outcome]), ("T3", [.outcome])),
            "作り直しで前の ID を返す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 68（追加済みが無ければ確かめない）：作り直しで追加済みが無くても今もある写真を確かめる作りでは赤になる
    ///
    /// タスク12.4 で、名前を違えた T3（C10 の写し）の呼び出しも赤に足した
    func testPositiveControl68ExistenceCheckedWithoutAddedFails() async {
        let problems = await Self.problems(.checkExistenceWithoutAdded)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("C10", [.calls]), ("T3", [.calls])),
            "追加済みが無くても今もある写真を確かめる作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 69（要件8.12：名前が変えられても同じ ID のアルバムを使い続ける）：
    /// 渡すとき名前が決まった名前と違えば「消えた」と扱う作りでは赤になる
    func testPositiveControl69RenamedAsMissingOnDeliverFails() async {
        let problems = await Self.problems(.renamedAsMissingOnDeliver)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("N1", Self.everyItem)),
            "渡すとき名前が違えば消えたと扱う作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 70（記録を書き換える時刻は時計で読む）：作り直しで渡された時計を使わない作りでは赤になる
    ///
    /// C13 は、作り直しで戻した写真を続きの渡す手が止まった時計の時刻で書き直すので、赤にならない
    func testPositiveControl70ClockIgnoredOnRecreateFails() async {
        let problems = await Self.problems(.ignoreClockOnRecreate)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("C1", [.record]), ("C3", [.record]), ("C11", [.record]), ("C12", [.record])),
            "作り直しで時計を使わない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 71（要件4.14）：作り直しで許可の不足を albumMissing にする作りでは赤になる
    func testPositiveControl71PermissionAsMissingOnRecreateFails() async {
        let problems = await Self.problems(.permissionAsMissingOnRecreate)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("C5", [.outcome])),
            "作り直しで許可の不足を albumMissing にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 72（読めない記録を書き直さない）：作り直しで記録の状態を読めなければ初期値で書き直して続ける作りでは赤になる
    func testPositiveControl72UnreadableStoreOverwrittenOnRecreateFails() async {
        let problems = await Self.problems(.overwriteUnreadableStoreOnRecreate)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("C6", [.outcome, .record])),
            "作り直しで読めない記録を初期値で書き直す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 73（作る前に読む）：作り直しで写真の記録を読めなければ空として続ける作りでは赤になる
    func testPositiveControl73UnreadableRecordsTreatedAsEmptyOnRecreateFails() async {
        let problems = await Self.problems(.treatUnreadableRecordsAsEmptyOnRecreate)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("C7", Self.everyItem)),
            "作り直しで読めない写真の記録を空として続ける作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 74（エラーを直さない）：作り直しの失敗を全部 createFailed(.other) にする作りでは赤になる
    func testPositiveControl74EveryRecreateFailureAsCreateFailedFails() async {
        let problems = await Self.problems(.everyFailureAsCreateFailedOnRecreate)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("C4", [.outcome]),
                ("C5", [.outcome]),
                ("C6", [.outcome]),
                ("C7", [.outcome]),
                ("C8", [.outcome]),
                ("C9", [.outcome]),
                ("C14", [.outcome])
            ),
            "作り直しの失敗を全部 createFailed にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 75（要件4.14）：作り直しで取り出せないときに記録の ID を空にして書く作りでは赤になる
    func testPositiveControl75RecordedIDClearedWhenUnreadableOnRecreateFails() async {
        let problems = await Self.problems(.clearIDWhenUnreadableOnRecreate)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("C5", [.record])),
            "作り直しで取り出せないときに記録の ID を空にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 76（1 回の保存・作った後に書く）：戻した記録を作る前に保存し、新しい ID を作った後に別に書く作りでは赤になる
    func testPositiveControl76ReturnedCommittedBeforeCreatingFails() async {
        let problems = await Self.problems(.commitReturnedBeforeCreating)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("C1", [.record]),
                ("C3", [.record]),
                ("C8", [.record]),
                ("C9", [.calls]),
                ("C11", [.record]),
                ("C12", [.record]),
                ("C13", [.record]),
                ("C14", [.calls]),
                ("C15", [.calls])
            ),
            "戻した記録を作る前に保存する作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 77（要件8.10：読んだ状態の albumID だけを差し替える）：初期値に新しい ID だけを入れて書く作りでは赤になる
    ///
    /// 作り直しの中の、陽性対照 25（受け方）にあたる作り。書けない C9・C14・C15 は試みた回数も反映も本物と同じなので赤にならない。
    /// タスク12.4 で、名前を違えた T3（C10 の写し）の記録も赤に足した
    func testPositiveControl77RecreatedOntoInitialStateFails() async {
        let problems = await Self.problems(.recordOntoInitialStateOnRecreate)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("C1", [.record]),
                ("C3", [.record]),
                ("C10", [.record]),
                ("C11", [.record]),
                ("C12", [.record]),
                ("C13", [.record]),
                ("T3", [.record])
            ),
            "作り直しで初期値に ID だけを入れて書く作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 出口に渡す名前を壊した作り（タスク12.4）

    /// 陽性対照 78（タスク12.4 の指定・要件8.2）：渡された名前を捨て、設定の名前を出口の中で直に使う作りでは赤になる
    ///
    /// 前からの場面は決まった名前（設定の名前）で組むので赤にならず、名前を違えた T1〜T3 の結果と呼び出しだけが赤になる
    /// （作るアルバムの ID は本物と同じなので、記録は赤にならない）
    func testPositiveControl78ConfiguredTitleUsedDirectlyFails() async {
        let problems = await Self.problems(.useConfiguredTitleDirectly)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("T1", [.outcome, .calls]), ("T2", [.outcome, .calls]), ("T3", [.outcome, .calls])),
            "渡された名前を捨てて設定の名前を使う作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 79（要件8.12・要件8.4：名前が変えられても同じ ID のアルバムを使い続ける）：
    /// 受け方で、ID で読んだアルバムの名前が渡された名前と違えば「アルバムが無い」にする作りでは赤になる
    ///
    /// 受け方の場面で読むアルバムは、改名の N2・N3 のほかはどれも決まった名前なので、N2・N3 だけが赤になる
    /// （N2 は書かずに投げるので記録も赤、N3 はもとから書かないので結果だけが赤）
    func testPositiveControl79RenamedAsMissingOnResolveFails() async {
        let problems = await Self.problems(.renamedAsMissingOnResolve)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("N2", [.outcome, .record]), ("N3", [.outcome])),
            "受け方で名前が違えば「アルバムが無い」にする作りでは確かめが失敗するはず"
        )
    }

    // MARK: - アルバムから外す口（removeFromAlbum）を壊した作り（タスク14.5）

    /// 陽性対照 80（要件9.2：外した写真は除外として記録に残す）：外して記録を除外にしない作りでは赤になる
    ///
    /// M9 は書くもの（除外の記録・窓）が無くなるので書かない。M16 は、1 回目の後も記録が追加済みのままなので、
    /// 2 回目もアルバムを読んで外し（t3→t4 の窓を足し）、true を返す
    func testPositiveControl80ExclusionSkippedOnRemoveFails() async {
        let problems = await Self.problems(.exclusionSkippedOnRemove)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("M1", [.record]),
                ("M9", [.record]),
                ("M13", [.record]),
                ("M16", Self.everyItem),
                ("M17", [.record])
            ),
            "外して記録を除外にしない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 81（要件10.11：書き込みの窓を残す）：外したときの窓を状態に足さない作りでは赤になる
    ///
    /// 窓の無い M9 と、書けない M12 は赤にならない
    func testPositiveControl81WindowDroppedOnRemoveFails() async {
        let problems = await Self.problems(.windowDroppedOnRemove)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("M1", [.record]), ("M13", [.record]), ("M16", [.record]), ("M17", [.record])),
            "外したときの窓を状態に足さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 82（直後の印が読めないのは書けた後のことがある）：印が読めなければ、読み直さずに historyUnavailable を投げる作りでは赤になる
    ///
    /// M10・M11 は本物も historyUnavailable を投げるので、読み直しの呼び出しが無いことだけが赤になる
    func testPositiveControl82HistoryUnavailableThrownWithoutRereadFails() async {
        let problems = await Self.problems(.throwWithoutRereadOnRemove)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("M9", Self.everyItem), ("M10", [.calls]), ("M11", [.calls])),
            "印が読めなければ読み直さずに投げる作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 83（書く前に印が読めなければ書いていない）：印が読めなければ、読み直さずに外せたとする作りでは赤になる
    ///
    /// M9 は本物も外せたとするので、読み直しの呼び出しが無いことだけが赤になる
    func testPositiveControl83RemovedAssumedWithoutRereadFails() async {
        let problems = await Self.problems(.assumeRemovedWithoutRereadOnRemove)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("M9", [.calls]), ("M10", Self.everyItem), ("M11", Self.everyItem)),
            "印が読めなければ読み直さずに外せたとする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 84（外すのは追加済みの写真だけ）：追加済みかを見ずに外す作りでは赤になる
    ///
    /// 記録があれば除外にし、無ければ（M4）窓を足した状態だけを書く。M3 はアルバムに入っていなくても、
    /// ライブラリにある写真なので偽物の外す口が書いて印を進める。M16 は 2 回目も外す
    func testPositiveControl84RemovedWithoutCheckingAddedFails() async {
        let problems = await Self.problems(.removeWithoutCheckingAdded)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("M2", Self.everyItem),
                ("M3", Self.everyItem),
                ("M4", Self.everyItem),
                ("M16", Self.everyItem)
            ),
            "追加済みかを見ずに外す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 85（要件4.14）：外すときの許可の不足を albumMissing にする作りでは赤になる
    func testPositiveControl85PermissionAsMissingOnRemoveFails() async {
        let problems = await Self.problems(.permissionAsMissingOnRemove)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("M7", [.outcome])),
            "外すときの許可の不足を albumMissing にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 86（要件5.7：1 回の保存）：除外の記録と窓を足した状態を 2 回に分けて保存する作りでは赤になる
    ///
    /// 窓の無い M9 は 1 回で書き、書けない M12 は 1 回目で止まるので、赤にならない
    func testPositiveControl86ExclusionAndWindowCommittedSeparatelyFails() async {
        let problems = await Self.problems(.exclusionAndWindowCommittedSeparately)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("M1", [.record]), ("M13", [.record]), ("M16", [.record]), ("M17", [.record])),
            "除外の記録と状態を 2 回に分けて保存する作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 87（最初に読んだ状態を丸ごと書き戻さない）：窓を、読み直さずに最初に読んだ状態に足す作りでは赤になる
    ///
    /// 外している間に状態が書き換えられる M17 だけが赤になる（ほかの場面は、読み直しても同じ状態のため）
    func testPositiveControl87WindowAppendedToFirstReadStateFails() async {
        let problems = await Self.problems(.windowAppendedToFirstReadState)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("M17", [.record])),
            "窓を最初に読んだ状態に足す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 88（記録を書き換える時刻は時計で読む）：外すときに渡された時計を使わない作りでは赤になる
    func testPositiveControl88ClockIgnoredOnRemoveFails() async {
        let problems = await Self.problems(.ignoreClockOnRemove)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("M1", [.record]),
                ("M9", [.record]),
                ("M13", [.record]),
                ("M16", [.record]),
                ("M17", [.record])
            ),
            "外すときに時計を使わない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 89（関係と時刻だけを書き換え、確認の選択は残す）：外すときに確認の選択を「外した」にする作りでは赤になる
    ///
    /// 渡す口の除外の写真（選択が「外した」）との取り違え。M1 は「採った」、ほかは未決が「外した」に変わる
    func testPositiveControl89ChoiceDroppedOnRemoveFails() async {
        let problems = await Self.problems(.choiceDroppedOnRemove)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("M1", [.record]),
                ("M9", [.record]),
                ("M13", [.record]),
                ("M16", [.record]),
                ("M17", [.record])
            ),
            "外すときに確認の選択を書き換える作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 90（要件8.4・要件8.8：名前の一致だけで使わない）：記録に ID が無い・記録の ID のアルバムが消えたら、
    /// 名前で探した最初のアルバムから外す作りでは赤になる
    func testPositiveControl90SameTitledUsedWhenUnusableOnRemoveFails() async {
        let problems = await Self.problems(.searchTitleWhenUnusableOnRemove)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("M5", Self.everyItem), ("M6", Self.everyItem)),
            "外すときに名前で探したアルバムを使う作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 91（頼み直さない）：外せなければ 1 回頼み直す作りでは赤になる
    func testPositiveControl91RemoveRetriedFails() async {
        let problems = await Self.problems(.retryRemoveOnce)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("M8", [.calls])),
            "外せなければ頼み直す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 92（外せなければ記録は追加済みのまま）：外せなくても除外の記録を書いてから投げる作りでは赤になる
    ///
    /// 渡す口の「失敗した回も除外を残す」（タスク10.6）との取り違え
    func testPositiveControl92ExclusionWrittenOnRemoveFailureFails() async {
        let problems = await Self.problems(.exclusionWrittenOnRemoveFailure)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("M8", [.record])),
            "外せなくても除外を書く作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 93（エラーを直さない）：外すときの失敗を全部 removeFailed(.other) にする作りでは赤になる
    ///
    /// M8 の外す口の失敗は userCancelled にして、other に直したことが見えるようにした
    func testPositiveControl93EveryRemoveFailureAsRemoveFailedFails() async {
        let problems = await Self.problems(.everyFailureAsRemoveFailed)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("M5", [.outcome]),
                ("M6", [.outcome]),
                ("M7", [.outcome]),
                ("M8", [.outcome]),
                ("M10", [.outcome]),
                ("M11", [.outcome]),
                ("M12", [.outcome]),
                ("M14", [.outcome]),
                ("M15", [.outcome])
            ),
            "外すときの失敗を全部 removeFailed にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 94（読めない記録を書き直さない）：外すときに記録の状態を読めなければ、初期値で書き直して続ける作りでは赤になる
    ///
    /// 書き直した初期値には ID が無いので、何も呼ばずに albumMissing を投げる（呼び出しは本物と同じ）
    func testPositiveControl94UnreadableStoreOverwrittenOnRemoveFails() async {
        let problems = await Self.problems(.overwriteUnreadableStoreOnRemove)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("M14", [.outcome, .record])),
            "外すときに読めない記録を初期値で書き直す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 95（読めないのを「追加済みでない」にしない）：写真の記録を読めなければ、記録が無いとして false を返す作りでは赤になる
    func testPositiveControl95UnreadableRecordsAsNotAddedFails() async {
        let problems = await Self.problems(.unreadableRecordsAsNotAdded)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("M15", [.outcome])),
            "写真の記録を読めなければ false を返す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 96（保存は 1 回）：外した後に保存できなければ 1 回頼み直す作りでは赤になる
    func testPositiveControl96CommitRetriedOnRemoveFails() async {
        let problems = await Self.problems(.retryCommitOnceOnRemove)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("M12", [.record])),
            "外した後の保存を頼み直す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 97（本体の 2：外す前に記録の ID のアルバムを読む）：アルバムを読まずに外す口を呼ぶ作りでは赤になる
    ///
    /// 消えた M6 は偽物の外す口が albumMissing を、限定の M7 は外す口の門が許可の不足を投げるので、結果と記録は本物と同じになる。
    /// 呼び出しだけが、本物がアルバムを読む場面の全部で赤になる（読み直しの前に消す M11 も、外す口の後の読みの前に消すので結果は同じ）
    func testPositiveControl97AlbumNotReadBeforeRemovingFails() async {
        let problems = await Self.problems(.removeWithoutReadingAlbum)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("M1", [.calls]),
                ("M6", [.calls]),
                ("M7", [.calls]),
                ("M8", [.calls]),
                ("M9", [.calls]),
                ("M10", [.calls]),
                ("M11", [.calls]),
                ("M12", [.calls]),
                ("M13", [.calls]),
                ("M16", [.calls]),
                ("M17", [.calls])
            ),
            "アルバムを読まずに外す口を呼ぶ作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 98（ライブラリから消えた写真は、アルバムにはもう無いので外せたとする）：
    /// 前後が同じ印の窓（書かなかった）なら、外せなかったとして書かずに false を返す作りでは赤になる
    func testPositiveControl98UnchangedWindowAsNotRemovedFails() async {
        let problems = await Self.problems(.unchangedWindowAsNotRemoved)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("M13", [.outcome, .record])),
            "前後が同じ印の窓を外せなかったとする作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 確定で入る並び（タスク17.12）

    /// 陽性対照 99（タスク17.12・要件8.23）：偽物の加える口に、いつも後ろに足す規則を渡すと赤になる
    /// （出口は壊さない。17.12 より前の本番と同じ入れ方では、写真があるアルバムへ入れる 2 か所だけが赤になる）
    func testPositiveControl99AlwaysAppendingPlacementFails() async {
        let problems = await SkyAlbumExitScript.orderProblems { current, requested, _ in
            var seen: Set<SkyPhotoID> = []
            let list = requested.filter { !current.contains($0) && seen.insert($0).inserted }
            return list.isEmpty ? .nothingToWrite : .append(list)
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: ["O1：並びが期待と違う", "O2・2 回目：並びが期待と違う"],
            "いつも後ろに足す規則では確かめが失敗するはず"
        )
    }
}

// MARK: - 壊した出口

/// 出口を 1 か所だけ壊した作り。旗が指す所のほかは、本物（PhotosAlbumExit）と同じ決め方をする
///
/// 壊した所の番号は Flaw の case のコメントと同じ（55〜77 はタスク12.3 で足した。69 は渡す口、ほかは作り直しの中。
/// 78・79 はタスク12.4 で足した。78 は組むときの名前、79 は受け方の中。80〜98 はタスク14.5 で足した。どれも外す口の中）
private final class FlawedAlbumExit: SkyAlbumExitUnderTest {
    /// 壊す所（1 つだけ）
    enum Flaw: Sendable {
        /// 1：名前の一致で使う（記録に ID が無く同じ名前が 1 つなら、選ばせずに記録して ready）
        case adoptSingleSameTitled
        /// 2：同じ名前が複数なら、最初の 1 つを選ばせずに記録して ready
        case adoptFirstOfManySameTitled
        /// 3：記録の ID を見ずに、名前で探す
        case ignoreRecordedID
        /// 4：記録に ID があっても、先に名前で探す（その後は本物と同じ）
        case searchTitleBeforeRecordedID
        /// 5：記録の ID のアルバムが消えたら、名前で探して conflict を返す（書かない）
        case searchTitleWhenMissing
        /// 6：記録の ID のアルバムが消えたら、作って記録し ready
        case createWhenMissing
        /// 7：記録の ID のアルバムが消えたら、記録の ID を消して書く
        case clearIDWhenMissing
        /// 8：記録に ID があるときの許可不足を missing にする
        case permissionAsMissing
        /// 9：記録に ID が無いときの許可不足を needsCreation にする
        case permissionAsNoSameTitled
        /// 10：ライブラリから取り出せないとき、記録の ID を空にして書く
        case clearIDWhenUnreadable
        /// 11：名前が決まった名前と違えば missing にする
        case renamedAsMissing
        /// 12：ready のたびに、読んだ状態をそのまま書き直す
        case rewriteOnReady
        /// 13：記録に ID も同じ名前も無ければ、準備で作って記録し ready
        case createInPrepare
        /// 14：記録が読めなければ、初期値で書き直して続ける（準備と受け方の両方）
        case overwriteUnreadableStore
        /// 15：名前で探せなければ、作ってみる
        case createWhenSearchFails
        /// 16：新しく作るを選んでも、同じ名前があれば最初の 1 つを使う
        case reuseSameTitledOnCreateNew
        /// 17：使う ID を読まずに記録し、（ID・決まった名前・空の中身）を返す
        case recordChosenWithoutReading
        /// 18：作れなければ 1 回頼み直す
        case retryCreationOnce
        /// 19：作るときの許可不足を createFailed(.accessDenied) にする
        case permissionAsCreateFailed
        /// 20：使うときの許可不足を albumMissing にする
        case permissionAsMissingOnUse
        /// 21：受け方の失敗を全部 createFailed(.other) にする
        case everyFailureAsCreateFailed
        /// 22：新しく作るとき、記録を読む前に作る
        case createBeforeLoading
        /// 23：作った ID を書けなければ、もう一度作って書く
        case createAgainWhenRecordFails
        /// 24：作った・選んだ ID を記録に書かない（commit を呼ばない）
        case skipRecordingID
        /// 25：読んだ状態でなく、初期値に ID だけを入れて書く
        case recordOntoInitialState
        /// 26：記録の ID を見ずに、選択どおりにする
        case followChoiceOverRecordedID
        /// 27：中身を読んでも、入っている写真を飛ばさずに全部を加える（もう入っていた写真の集まりは本物と同じに作る）
        case addPresentPhotos
        /// 28：記録へ写すとき、もう入っていた写真を追加済みにしない（加わった写真だけを規則に渡す）
        case skipAlreadyPresentInRecord
        /// 29：写真ごとに 1 回ずつ加える口を呼ぶ（失敗したらそこで止める。届いた写真と全部の窓を残す）
        case addOnePhotoAtATime
        /// 30：加える写真が残っていなくても、空の並びで加える口を呼ぶ
        case addEvenWhenNothingRemains
        /// 31：加える写真が無い（除外だけ）ときも、記録の ID でアルバムを読む
        case readAlbumForExclusionsOnly
        /// 32：記録に ID が無ければ、作ってそのアルバムに加える（記録の ID は書かない）
        case createWhenNoRecordedIDOnDeliver
        /// 33：記録の ID のアルバムが消えていたら、作ってそのアルバムに加える（記録の ID は書かない）
        case createWhenMissingOnDeliver
        /// 34：記録の ID のアルバムが消えていたら、名前で探した最初のアルバムに加える
        case searchTitleWhenMissingOnDeliver
        /// 35：加える口が投げたら（直後の印が読めないときを除いて）、同じ写真でもう 1 回だけ頼む
        case retryAddOnce
        /// 36：加える段で失敗した回は、計画の除外を記録に写さない
        case dropExclusionsOnFailure
        /// 37：記録へ写すとき、計画の加える写真を全部届いたとして規則に渡す
        case recordUndeliveredAsAdded
        /// 38：書き込みの窓を状態に足さない（状態を書かない）
        case dropWriteWindow
        /// 39：書き換えた記録を 1 回目、状態を 2 回目の commit で書く（1 回目が投げたら 2 回目は試みない）
        case commitRecordsAndStateSeparately
        /// 40：今もある写真を確かめずに、もう入っていない写真を全部加える
        case skipExistenceCheck
        /// 41：直後の印が読めなければ、読み直さずに 1 枚も届かなかったとする
        case treatHistoryUnavailableAsUndelivered
        /// 42：記録を書き換える時刻に、渡された時計でなく Date() を使う
        case ignoreClock
        /// 43：加える写真を、計画の並びでなく識別子の順に並べ替えて渡す
        case addInIdentifierOrder
        /// 44：保存できなくても、失敗を返さない
        case swallowSaveFailure
        /// 45：記録の状態を読めなければ、名前で探した最初のアルバムに加える
        case addByTitleWhenStateUnreadable
        /// 46：結果の delivered と alreadyPresent を取り違えて返す
        case swapDeliveredAndPresent
        /// 47：アルバムを読む口が許可の不足で投げたら、albumMissing にする
        case permissionAsMissingOnDeliver
        /// 48：アルバムを読む口が投げたら、空の中身として続ける
        case treatUnreadableAlbumAsEmpty
        /// 49：記録の段の失敗で、加える段の失敗を上書きする
        case laterFailureOverridesFirst
        /// 50：写真の記録を読めなければ、空の記録として続けて保存する
        case treatUnreadableRecordsAsEmpty
        /// 51：記録の状態を読めなければ、初期値の状態で続ける
        case continueWithInitialStateWhenUnreadable
        /// 52：保存できなければ、同じ中身でもう 1 回だけ保存を頼む
        case retryCommitOnce
        /// 53：直後の印が読めなければ、読み直さずに加えようとした写真を全部届いたとする
        case assumeDeliveredWhenHistoryUnavailable
        /// 54：もう入っている写真を飛ばした後に写真が残っていなくても、空の集まりで今もある写真を確かめる
        case checkExistenceWhenNothingLeft
        /// 55：作り直しで、記録の ID のアルバムがあっても作る（二度押しで 2 つ目を作る）
        case recreateEvenWhenPresent
        /// 56：作り直しで、記録に ID が無くても作る
        case recreateWithoutRecordedID
        /// 57：作り直しで、記録の ID のアルバムを許可の不足で読めないとき、消えたと扱って作り直しへ進む
        case recreateOnPermissionError
        /// 58：作り直しで、作る前に名前で探し、同じ名前のアルバムがあればそれを使う（無ければ作る）
        case adoptSameTitledOnRecreate
        /// 59：作り直しで、記録の ID を新しい ID に置き換えない（読んだ状態のまま書く）
        case keepOldIDOnRecreate
        /// 60：作り直しで、前の追加済みを確認待ちに戻さない（afterRecreate をしない）
        case skipAfterRecreate
        /// 61：作り直しで、今もある写真を確かめずに、前の追加済みを全部戻す
        case returnWithoutExistenceCheck
        /// 62：作り直しで、新しい ID（状態）を 1 回目、戻した記録を 2 回目の commit で書く（1 回目が投げたら 2 回目は試みない）
        case commitIDAndRecordsSeparately
        /// 63：作り直しで、作ったアルバムに、戻した写真（前の追加済みでライブラリに残る写真）を入れ直す
        case readdPreviousOnRecreate
        /// 64：作り直しで、作れなければ 1 回頼み直す
        case retryRecreateCreation
        /// 65：作り直しで、記録を読む前に作る（作ったアルバムは、作る段に来たらそのまま使う）
        case createBeforeLoadingOnRecreate
        /// 66：作り直しで、保存できなければ、もう一度作って保存する
        case createAgainWhenRecreateSaveFails
        /// 67：作り直しで、作ったアルバムでなく前の ID を返す
        case returnOldIDOnRecreate
        /// 68：作り直しで、追加済みが無くても、空の集まりで今もある写真を確かめる
        case checkExistenceWithoutAdded
        /// 69：渡すとき、記録の ID のアルバムの名前が決まった名前と違えば「消えた」と扱う（albumMissing）
        case renamedAsMissingOnDeliver
        /// 70：作り直しで、戻した記録の時刻に、渡された時計でなく Date() を使う
        case ignoreClockOnRecreate
        /// 71：作り直しで、記録の ID のアルバムを許可の不足で読めないとき、albumMissing を投げる
        case permissionAsMissingOnRecreate
        /// 72：作り直しで、記録の状態を読めなければ、初期値で書き直して続ける
        case overwriteUnreadableStoreOnRecreate
        /// 73：作り直しで、写真の記録を読めなければ、空の記録として続ける
        case treatUnreadableRecordsAsEmptyOnRecreate
        /// 74：作り直しの失敗を全部 createFailed(.other) にする
        case everyFailureAsCreateFailedOnRecreate
        /// 75：作り直しで、記録の ID のアルバムを取り出せないとき、記録の ID を空にして書く
        case clearIDWhenUnreadableOnRecreate
        /// 76：作り直しで、戻した記録を作る前に保存し、新しい ID は作った後に別の commit で書く
        case commitReturnedBeforeCreating
        /// 77：作り直しで、読んだ状態でなく、初期値に新しい ID だけを入れて書く（設定・印・窓・初回済みを消す）
        case recordOntoInitialStateOnRecreate
        /// 78：組むときに渡された名前を捨て、設定の名前（SkyAlbumConfiguration.current の albumTitle）を出口の中で直に使う
        case useConfiguredTitleDirectly
        /// 79：受け方で、ID で読んだアルバム（記録の ID・使う ID）の名前が渡された名前と違えば albumMissing を投げる
        case renamedAsMissingOnResolve
        /// 80：外す口で、外しても記録を除外にしない（記録は書かず、窓があれば窓を足した状態だけを書く）
        case exclusionSkippedOnRemove
        /// 81：外す口で、外したときの窓を状態に足さない（除外の記録だけを書く）
        case windowDroppedOnRemove
        /// 82：外す口で、直後の印が読めない（historyUnavailable）とき、中身を読み直さずにそのまま投げる
        case throwWithoutRereadOnRemove
        /// 83：外す口で、直後の印が読めない（historyUnavailable）とき、中身を読み直さずに外せたとする（窓なしで除外を書く）
        case assumeRemovedWithoutRereadOnRemove
        /// 84：外す口で、追加済みかを見ずに外す（記録があれば除外にし、無ければ窓を足した状態だけを書く）
        case removeWithoutCheckingAdded
        /// 85：外す口で、記録の ID のアルバムを許可の不足で読めないとき、albumMissing を投げる
        case permissionAsMissingOnRemove
        /// 86：外す口で、除外の記録を 1 回目、窓を足した状態を 2 回目の commit で書く（1 回目が投げたら 2 回目は試みない）
        case exclusionAndWindowCommittedSeparately
        /// 87：外す口で、窓を、状態を読み直さずに最初に読んだ状態に足す
        case windowAppendedToFirstReadState
        /// 88：外す口で、除外にした記録の時刻に、渡された時計でなく Date() を使う
        case ignoreClockOnRemove
        /// 89：外す口で、除外にした記録の確認の選択を「外した」（dropped）に書き換える
        case choiceDroppedOnRemove
        /// 90：外す口で、記録に ID が無い・記録の ID のアルバムが消えたら、名前で探した最初のアルバムから外す
        case searchTitleWhenUnusableOnRemove
        /// 91：外す口が投げたら（直後の印が読めないときを除いて）、同じ写真でもう 1 回だけ頼む
        case retryRemoveOnce
        /// 92：外す口が投げたら（直後の印が読めないときを除いて）、除外の記録を書いてから投げる
        case exclusionWrittenOnRemoveFailure
        /// 93：外す口の失敗を全部 removeFailed(.other) にする
        case everyFailureAsRemoveFailed
        /// 94：外す口で、記録の状態を読めなければ、初期値で書き直して続ける
        case overwriteUnreadableStoreOnRemove
        /// 95：外す口で、写真の記録を読めなければ、記録が無い（追加済みでない）として false を返す
        case unreadableRecordsAsNotAdded
        /// 96：外す口で、保存できなければ、同じ中身でもう 1 回だけ保存を頼む
        case retryCommitOnceOnRemove
        /// 97：外す口で、記録の ID のアルバムを読まずに外す口を呼ぶ（無ければ外す口の albumMissing に任せる）
        case removeWithoutReadingAlbum
        /// 98：外す口で、前後が同じ印の窓（書かなかった）なら、外せなかったとして書かずに false を返す
        case unchangedWindowAsNotRemoved
    }

    private let flaw: Flaw
    private let albums: any SkyAlbumAccessing
    private let reader: any SkyPhotoLibraryReading
    private let store: any SkyAlbumRecordStoring
    private let title: String
    private let now: @Sendable () -> Date

    init(
        _ flaw: Flaw,
        albums: any SkyAlbumAccessing,
        reader: any SkyPhotoLibraryReading,
        store: any SkyAlbumRecordStoring,
        title: String,
        now: @escaping @Sendable () -> Date
    ) {
        self.flaw = flaw
        self.albums = albums
        self.reader = reader
        self.store = store
        // 壊した所 78：渡された名前を捨て、設定の名前を直に使う（ほかの口は、この名前で本物と同じ決め方をする）
        self.title = flaw == .useConfiguredTitleDirectly ? SkyAlbumConfiguration.current.albumTitle : title
        self.now = now
    }

    /// 台本に渡す工場
    static func maker(_ flaw: Flaw) -> SkyAlbumExitFactory {
        { albums, reader, store, title, now in
            FlawedAlbumExit(flaw, albums: albums, reader: reader, store: store, title: title, now: now)
        }
    }

    // MARK: 準備

    func prepare() async -> SkyAlbumPreparation {
        let state: SkyAlbumStoreState
        do {
            state = try await load()
        } catch {
            return .unavailable(Self.featureError(error))
        }
        // 壊した所 3：記録の ID を見ない
        if let albumID = state.albumID, flaw != .ignoreRecordedID {
            return await prepareRecorded(albumID, state: state)
        }
        return await prepareByTitle(state: state)
    }

    /// 記録に ID があるときの準備
    private func prepareRecorded(_ albumID: SkyAlbumID, state: SkyAlbumStoreState) async -> SkyAlbumPreparation {
        // 壊した所 4：先に名前で探す
        if flaw == .searchTitleBeforeRecordedID {
            do {
                _ = try await albums.albums(titled: title)
            } catch {
                return .unavailable(Self.featureError(error))
            }
        }
        let found: SkyAlbumSnapshot?
        do {
            found = try await albums.album(id: albumID)
        } catch {
            // 壊した所 8：許可不足を「消えた」にする
            if flaw == .permissionAsMissing, Self.isPermissionError(error) {
                return .missing
            }
            // 壊した所 10：取り出せないときに記録の ID を空にして書く
            if flaw == .clearIDWhenUnreadable {
                try? await store.commit(SkyRecordBatch(state: Self.cleared(state)))
            }
            return .unavailable(Self.featureError(error))
        }
        guard let snapshot = found else {
            return await prepareMissing(state: state)
        }
        // 壊した所 11：名前が変わったら「消えた」にする
        if flaw == .renamedAsMissing, snapshot.title != title {
            return .missing
        }
        // 壊した所 12：ready のたびに書き直す
        if flaw == .rewriteOnReady {
            try? await store.commit(SkyRecordBatch(state: state))
        }
        return .ready(snapshot)
    }

    /// 記録の ID のアルバムが無いときの準備（本物は missing を返すだけ）
    private func prepareMissing(state: SkyAlbumStoreState) async -> SkyAlbumPreparation {
        switch flaw {
        case .searchTitleWhenMissing:
            // 壊した所 5：名前で探す
            guard let sameTitled = try? await albums.albums(titled: title), !sameTitled.isEmpty else {
                return .missing
            }
            return .conflict(sameTitled)
        case .createWhenMissing:
            // 壊した所 6：作る
            return await createAndRecord(state: state)
        case .clearIDWhenMissing:
            // 壊した所 7：記録の ID を消す
            try? await store.commit(SkyRecordBatch(state: Self.cleared(state)))
            return .missing
        default:
            return .missing
        }
    }

    /// 記録に ID が無いときの準備
    private func prepareByTitle(state: SkyAlbumStoreState) async -> SkyAlbumPreparation {
        let sameTitled: [SkyAlbumSummary]
        do {
            sameTitled = try await albums.albums(titled: title)
        } catch {
            // 壊した所 9：許可不足を「同じ名前が無い」にする
            if flaw == .permissionAsNoSameTitled, Self.isPermissionError(error) {
                return .needsCreation
            }
            // 壊した所 10：取り出せないときに記録の ID を空にして書く
            if flaw == .clearIDWhenUnreadable {
                try? await store.commit(SkyRecordBatch(state: Self.cleared(state)))
            }
            // 壊した所 15：探せなければ作ってみる
            if flaw == .createWhenSearchFails {
                return await createAndRecord(state: state)
            }
            return .unavailable(Self.featureError(error))
        }
        if sameTitled.isEmpty {
            // 壊した所 13：準備で作る
            if flaw == .createInPrepare {
                return await createAndRecord(state: state)
            }
            return .needsCreation
        }
        // 壊した所 1：同じ名前が 1 つなら選ばせずに使う
        if flaw == .adoptSingleSameTitled, sameTitled.count == 1 {
            return await adopt(sameTitled[0].id, state: state)
        }
        // 壊した所 2：同じ名前が複数なら最初の 1 つを使う
        if flaw == .adoptFirstOfManySameTitled, sameTitled.count > 1 {
            return await adopt(sameTitled[0].id, state: state)
        }
        return .conflict(sameTitled)
    }

    /// 名前で見つけたアルバムを ID で読み、選ばせずに記録して ready（壊した所 1・2 の使う側）
    private func adopt(_ albumID: SkyAlbumID, state: SkyAlbumStoreState) async -> SkyAlbumPreparation {
        do {
            guard let snapshot = try await albums.album(id: albumID) else {
                return .missing
            }
            try await recordAlbumID(albumID, onto: state)
            return .ready(snapshot)
        } catch {
            return .unavailable(Self.featureError(error))
        }
    }

    /// 準備の中で作って記録し、ready（壊した所 6・13・15 の作る側）
    private func createAndRecord(state: SkyAlbumStoreState) async -> SkyAlbumPreparation {
        do {
            let createdID = try await albums.createAlbum(titled: title)
            try await recordAlbumID(createdID, onto: state)
            return .ready(SkyAlbumSnapshot(id: createdID, title: title, memberIDs: []))
        } catch {
            return .unavailable(Self.featureError(error))
        }
    }

    // MARK: 選んだ結果を受ける

    func resolve(_ choice: SkyAlbumChoice) async throws -> SkyAlbumSnapshot {
        do {
            return try await resolveFeature(choice)
        } catch {
            // 壊した所 21：失敗を全部 createFailed(.other) にする
            if flaw == .everyFailureAsCreateFailed {
                throw SkyAlbumError.createFailed(.other)
            }
            throw Self.featureError(error)
        }
    }

    private func resolveFeature(_ choice: SkyAlbumChoice) async throws -> SkyAlbumSnapshot {
        // 壊した所 22：新しく作るとき、記録を読む前に作る
        var createdEarly: SkyAlbumID?
        if flaw == .createBeforeLoading, choice == .createNew {
            createdEarly = try await albums.createAlbum(titled: title)
        }
        let state = try await load()
        // 壊した所 26：記録の ID を見ない
        if let recordedID = state.albumID, flaw != .followChoiceOverRecordedID {
            guard let snapshot = try await albums.album(id: recordedID) else {
                throw SkyAlbumError.albumMissing
            }
            // 壊した所 79：名前が渡された名前と違えば、無いと扱う
            if flaw == .renamedAsMissingOnResolve, snapshot.title != title {
                throw SkyAlbumError.albumMissing
            }
            return snapshot
        }
        switch choice {
        case let .use(chosenID):
            return try await use(chosenID, state: state)
        case .createNew:
            return try await createNew(state: state, createdEarly: createdEarly)
        }
    }

    /// 選んだアルバムを使う
    private func use(_ chosenID: SkyAlbumID, state: SkyAlbumStoreState) async throws -> SkyAlbumSnapshot {
        // 壊した所 17：読まずに記録する
        if flaw == .recordChosenWithoutReading {
            try await recordAlbumID(chosenID, onto: state)
            return SkyAlbumSnapshot(id: chosenID, title: title, memberIDs: [])
        }
        let found: SkyAlbumSnapshot?
        do {
            found = try await albums.album(id: chosenID)
        } catch {
            // 壊した所 20：使うときの許可不足を albumMissing にする
            if flaw == .permissionAsMissingOnUse, Self.isPermissionError(error) {
                throw SkyAlbumError.albumMissing
            }
            throw error
        }
        guard let snapshot = found else {
            throw SkyAlbumError.albumMissing
        }
        // 壊した所 79：名前が渡された名前と違えば、無いと扱う（記録は書かない）
        if flaw == .renamedAsMissingOnResolve, snapshot.title != title {
            throw SkyAlbumError.albumMissing
        }
        try await recordAlbumID(chosenID, onto: state)
        return snapshot
    }

    /// 新しく作る
    private func createNew(state: SkyAlbumStoreState, createdEarly: SkyAlbumID?) async throws -> SkyAlbumSnapshot {
        // 壊した所 16：同じ名前があれば使う
        if flaw == .reuseSameTitledOnCreateNew, let first = try await albums.albums(titled: title).first {
            return try await use(first.id, state: state)
        }
        let createdID: SkyAlbumID = if let createdEarly {
            createdEarly
        } else {
            try await create()
        }
        do {
            try await recordAlbumID(createdID, onto: state)
        } catch {
            // 壊した所 23：書けなければもう一度作って書く
            guard flaw == .createAgainWhenRecordFails else {
                throw error
            }
            let againID = try await create()
            try await recordAlbumID(againID, onto: state)
            return SkyAlbumSnapshot(id: againID, title: title, memberIDs: [])
        }
        return SkyAlbumSnapshot(id: createdID, title: title, memberIDs: [])
    }

    /// 作る口を呼ぶ
    private func create() async throws -> SkyAlbumID {
        do {
            return try await albums.createAlbum(titled: title)
        } catch {
            // 壊した所 18：1 回頼み直す
            if flaw == .retryCreationOnce {
                return try await albums.createAlbum(titled: title)
            }
            // 壊した所 19：作るときの許可不足を createFailed にする
            if flaw == .permissionAsCreateFailed, Self.isPermissionError(error) {
                throw SkyAlbumError.createFailed(.accessDenied)
            }
            throw error
        }
    }

    // MARK: 渡す

    /// 加える段の結果（窓は、写真ごとに加える作りのために並びで持つ。本物は 0 か 1 つ）
    private struct DeliveryAttempt {
        var delivered: Set<SkyPhotoID> = []
        var alreadyPresent: Set<SkyPhotoID> = []
        var windows: [SkySelfWriteWindow] = []
        var failure: SkyAlbumError?
    }

    /// 渡す（本物の deliver と同じ流れ。記録の状態は、準備と受け方の load() を通さずに読む＝壊した所 14 を効かせない）
    func deliver(_ plan: SkyApplyPlan) async -> SkyDeliveryResult {
        let albumID: SkyAlbumID?
        do {
            albumID = try await store.loadState().albumID
        } catch {
            switch flaw {
            case .addByTitleWhenStateUnreadable:
                // 壊した所 45：名前で探した最初のアルバムに加える
                albumID = try? await albums.albums(titled: title).first?.id
            case .continueWithInitialStateWhenUnreadable:
                // 壊した所 51：初期値の状態で続ける
                albumID = SkyAlbumStoreState.initial.albumID
            default:
                return SkyDeliveryResult(delivered: [], alreadyPresent: [], failure: Self.featureError(error))
            }
        }
        let attempt = await addToAlbum(plan.toAdd, recordedID: albumID)
        let recordFailure = await recordDelivery(plan, attempt: attempt)
        // 壊した所 49：記録の段の失敗で上書きする
        let failure = flaw == .laterFailureOverridesFirst
            ? (recordFailure ?? attempt.failure)
            : (attempt.failure ?? recordFailure)
        // 壊した所 46：結果の 2 つを取り違える
        if flaw == .swapDeliveredAndPresent {
            return SkyDeliveryResult(delivered: attempt.alreadyPresent, alreadyPresent: attempt.delivered, failure: failure)
        }
        return SkyDeliveryResult(delivered: attempt.delivered, alreadyPresent: attempt.alreadyPresent, failure: failure)
    }

    /// 専用アルバムへ加える段
    private func addToAlbum(_ toAdd: [SkyPhotoID], recordedID: SkyAlbumID?) async -> DeliveryAttempt {
        var attempt = DeliveryAttempt()
        // 壊した所 31：除外だけでもアルバムを読む
        guard !toAdd.isEmpty || flaw == .readAlbumForExclusionsOnly else {
            return attempt
        }
        let snapshot: SkyAlbumSnapshot
        switch await openAlbum(recordedID) {
        case let .success(found):
            snapshot = found
        case let .failure(error):
            attempt.failure = error
            return attempt
        }
        attempt.alreadyPresent = Set(toAdd).intersection(snapshot.memberIDs)
        // 壊した所 27：入っている写真を飛ばさない
        let notYetAdded = flaw == .addPresentPhotos ? toAdd : toAdd.filter { !snapshot.memberIDs.contains($0) }
        var remaining = notYetAdded
        // 本物は、飛ばした後に写真が残っているときだけ確かめる。
        // 壊した所 40：今もある写真で絞らない／壊した所 54：飛ばした後に写真が残っていなくても（空の集まりで）確かめる
        if flaw != .skipExistenceCheck, !notYetAdded.isEmpty || flaw == .checkExistenceWhenNothingLeft {
            do {
                let existing = try await reader.existingIDs(among: Set(notYetAdded))
                remaining = notYetAdded.filter { existing.contains($0) }
            } catch {
                attempt.failure = Self.featureError(error)
                return attempt
            }
        }
        // 壊した所 30：残りが空でも加える口を呼ぶ
        guard !remaining.isEmpty || flaw == .addEvenWhenNothingRemains else {
            return attempt
        }
        // 壊した所 43：識別子の順に並べ替える
        if flaw == .addInIdentifierOrder {
            remaining.sort { $0.rawValue < $1.rawValue }
        }
        // 壊した所 29：写真ごとに加える口を呼ぶ（本物は 1 回にまとめる）
        let batches = flaw == .addOnePhotoAtATime ? remaining.map { [$0] } : [remaining]
        for batch in batches {
            let one = await addOnce(batch, to: snapshot.id)
            attempt.delivered.formUnion(one.delivered)
            attempt.windows += one.windows
            if let failure = one.failure {
                attempt.failure = failure
                break
            }
        }
        return attempt
    }

    /// 加える先のアルバムを決めて中身を読む（本物は、記録の ID で読むだけ）
    private func openAlbum(_ recordedID: SkyAlbumID?) async -> Result<SkyAlbumSnapshot, SkyAlbumError> {
        guard let recordedID else {
            // 壊した所 32：記録に ID が無ければ作る
            if flaw == .createWhenNoRecordedIDOnDeliver {
                return await createEmptyAlbum()
            }
            return .failure(.albumMissing)
        }
        let found: SkyAlbumSnapshot?
        do {
            found = try await albums.album(id: recordedID)
        } catch {
            // 壊した所 47：許可の不足を「消えた」にする
            if flaw == .permissionAsMissingOnDeliver, Self.isPermissionError(error) {
                return .failure(.albumMissing)
            }
            // 壊した所 48：読めなければ空の中身として続ける
            if flaw == .treatUnreadableAlbumAsEmpty {
                return .success(SkyAlbumSnapshot(id: recordedID, title: title, memberIDs: []))
            }
            return .failure(Self.featureError(error))
        }
        if let found {
            // 壊した所 69：名前が決まった名前と違えば「消えた」と扱う（本物は名前で見直さない・要件8.12）
            if flaw == .renamedAsMissingOnDeliver, found.title != title {
                return .failure(.albumMissing)
            }
            return .success(found)
        }
        switch flaw {
        case .createWhenMissingOnDeliver:
            // 壊した所 33：消えていたら作る
            return await createEmptyAlbum()
        case .searchTitleWhenMissingOnDeliver:
            // 壊した所 34：消えていたら名前で探す
            do {
                guard let first = try await albums.albums(titled: title).first,
                      let snapshot = try await albums.album(id: first.id)
                else {
                    return .failure(.albumMissing)
                }
                return .success(snapshot)
            } catch {
                return .failure(Self.featureError(error))
            }
        default:
            return .failure(.albumMissing)
        }
    }

    /// 作って、空の中身として返す（壊した所 32・33 の作る側。記録の ID は書かない）
    private func createEmptyAlbum() async -> Result<SkyAlbumSnapshot, SkyAlbumError> {
        do {
            let createdID = try await albums.createAlbum(titled: title)
            return .success(SkyAlbumSnapshot(id: createdID, title: title, memberIDs: []))
        } catch {
            return .failure(Self.featureError(error))
        }
    }

    /// 1 回の変更で加える（本物の 5 と同じ。直後の印が読めなければ中身を読み直す）
    private func addOnce(_ ids: [SkyPhotoID], to albumID: SkyAlbumID) async -> DeliveryAttempt {
        var attempt = DeliveryAttempt()
        do {
            let window = try await albums.add(ids, to: albumID)
            attempt.windows = [window]
            attempt.delivered = Set(ids)
        } catch SkyAlbumError.historyUnavailable {
            attempt.failure = .historyUnavailable
            switch flaw {
            case .treatHistoryUnavailableAsUndelivered:
                // 壊した所 41：読み直さずに届かなかったとする
                break
            case .assumeDeliveredWhenHistoryUnavailable:
                // 壊した所 53：読み直さずに全部届いたとする
                attempt.delivered = Set(ids)
            default:
                if let snapshot = try? await albums.album(id: albumID) {
                    attempt.delivered = Set(ids).intersection(snapshot.memberIDs)
                }
            }
        } catch {
            // 壊した所 35：同じ写真でもう 1 回だけ頼む
            guard flaw == .retryAddOnce else {
                attempt.failure = Self.featureError(error)
                return attempt
            }
            do {
                let window = try await albums.add(ids, to: albumID)
                attempt.windows = [window]
                attempt.delivered = Set(ids)
            } catch {
                attempt.failure = Self.featureError(error)
            }
        }
        return attempt
    }

    /// 渡した結果を記録に残す（本物の 6 と同じ流れ）
    private func recordDelivery(_ plan: SkyApplyPlan, attempt: DeliveryAttempt) async -> SkyAlbumError? {
        // 壊した所 36：加える段で失敗した回は除外を書かない
        let recordedPlan = flaw == .dropExclusionsOnFailure && attempt.failure != nil
            ? SkyApplyPlan(toAdd: plan.toAdd, toExclude: [])
            : plan
        let delivered: Set<SkyPhotoID> = switch flaw {
        case .skipAlreadyPresentInRecord:
            // 壊した所 28：もう入っていた写真を渡さない
            attempt.delivered
        case .recordUndeliveredAsAdded:
            // 壊した所 37：加える写真を全部届いたとする
            Set(plan.toAdd)
        default:
            attempt.delivered.union(attempt.alreadyPresent)
        }
        do {
            let records: [SkyPhotoRecord]
            do {
                records = try await store.records(.ids(Set(plan.toAdd).union(plan.toExclude)))
            } catch {
                // 壊した所 50：読めなければ空の記録として続ける
                guard flaw == .treatUnreadableRecordsAsEmpty else {
                    throw error
                }
                records = []
            }
            let index = Dictionary(records.map { ($0.id, $0) }, uniquingKeysWith: { _, later in later })
            // 壊した所 42：時計を使わない
            let date = flaw == .ignoreClock ? Date() : now()
            let written = SkyAlbumRules.applyResult(
                recordedPlan, delivered: delivered, automatically: false, records: index, at: date
            )
            var nextState: SkyAlbumStoreState?
            // 壊した所 38：窓を残さない
            if !attempt.windows.isEmpty, flaw != .dropWriteWindow {
                var latest = try await store.loadState()
                latest.pendingSelfWrites += attempt.windows
                nextState = latest
            }
            guard !written.isEmpty || nextState != nil else {
                return nil
            }
            try await commitDelivery(written, state: nextState)
            return nil
        } catch {
            return Self.featureError(error)
        }
    }

    /// 書き換えた記録と状態を保存する（本物は 1 回の commit）
    private func commitDelivery(_ written: [SkyPhotoRecord], state: SkyAlbumStoreState?) async throws {
        // 壊した所 39：記録と状態を 2 回に分けて保存する
        if flaw == .commitRecordsAndStateSeparately, let state, !written.isEmpty {
            try await store.commit(SkyRecordBatch(upserts: written))
            try await store.commit(SkyRecordBatch(state: state))
            return
        }
        do {
            try await store.commit(SkyRecordBatch(upserts: written, state: state))
        } catch {
            switch flaw {
            case .swallowSaveFailure:
                // 壊した所 44：失敗を返さない
                return
            case .retryCommitOnce:
                // 壊した所 52：もう 1 回だけ保存を頼む
                try await store.commit(SkyRecordBatch(upserts: written, state: state))
            default:
                throw error
            }
        }
    }

    // MARK: 作り直す（タスク12.3）

    /// 作り直す（本物の recreate と同じ流れ）
    ///
    /// 記録の状態は、準備と受け方の load() を通さずに読み、作る口も create() を、書く口も recordAlbumID を通さない
    /// （準備と受け方の壊した所 1〜26 を作り直しに効かせない）。壊した所 55〜77（69 を除く）は、作り直しの中だけにある
    func recreate() async throws -> SkyAlbumSnapshot {
        do {
            return try await recreateFeature()
        } catch {
            // 壊した所 74：作り直しの失敗を全部 createFailed(.other) にする
            if flaw == .everyFailureAsCreateFailedOnRecreate {
                throw SkyAlbumError.createFailed(.other)
            }
            throw Self.featureError(error)
        }
    }

    /// 作り直しの 1〜3（本物と同じ。消えていれば rebuild へ）
    private func recreateFeature() async throws -> SkyAlbumSnapshot {
        // 壊した所 65：記録を読む前に作る
        var createdEarly: SkyAlbumID?
        if flaw == .createBeforeLoadingOnRecreate {
            createdEarly = try await albums.createAlbum(titled: title)
        }
        let state: SkyAlbumStoreState
        do {
            state = try await store.loadState()
        } catch {
            // 壊した所 72：読めない記録を初期値で書き直して続ける
            guard flaw == .overwriteUnreadableStoreOnRecreate else {
                throw error
            }
            try await store.commit(SkyRecordBatch(state: .initial))
            state = .initial
        }
        guard let recordedID = state.albumID else {
            // 壊した所 56：記録に ID が無くても作る
            guard flaw == .recreateWithoutRecordedID else {
                throw SkyAlbumError.albumMissing
            }
            return try await rebuild(state: state, recordedID: nil, createdEarly: createdEarly)
        }
        // 壊した所 55：記録の ID のアルバムがあっても作る
        if let found = try await readRecorded(recordedID, state: state), flaw != .recreateEvenWhenPresent {
            return found
        }
        return try await rebuild(state: state, recordedID: recordedID, createdEarly: createdEarly)
    }

    /// 記録の ID のアルバムを読む（本物の 3。許可が足りなければ投げる）
    private func readRecorded(_ albumID: SkyAlbumID, state: SkyAlbumStoreState) async throws -> SkyAlbumSnapshot? {
        do {
            return try await albums.album(id: albumID)
        } catch {
            // 壊した所 75：取り出せないときに記録の ID を空にして書く
            if flaw == .clearIDWhenUnreadableOnRecreate {
                try? await store.commit(SkyRecordBatch(state: Self.cleared(state)))
            }
            if Self.isPermissionError(error) {
                switch flaw {
                case .recreateOnPermissionError:
                    // 壊した所 57：許可の不足を「消えた」と扱い、作り直しへ進む
                    return nil
                case .permissionAsMissingOnRecreate:
                    // 壊した所 71：許可の不足を albumMissing にする
                    throw SkyAlbumError.albumMissing
                default:
                    break
                }
            }
            throw error
        }
    }

    /// 消えた後に作り直す（本物の 4〜7）
    private func rebuild(
        state: SkyAlbumStoreState,
        recordedID: SkyAlbumID?,
        createdEarly: SkyAlbumID?
    ) async throws -> SkyAlbumSnapshot {
        let records: [SkyPhotoRecord]
        do {
            records = try await store.records(.all)
        } catch {
            // 壊した所 73：写真の記録を読めなければ、空の記録として続ける
            guard flaw == .treatUnreadableRecordsAsEmptyOnRecreate else {
                throw error
            }
            records = []
        }
        let previouslyAdded = Set(records.compactMap { record -> SkyPhotoID? in
            guard case .added = record.membership else {
                return nil
            }
            return record.id
        })
        let existing: Set<SkyPhotoID> = if flaw == .returnWithoutExistenceCheck {
            // 壊した所 61：今もある写真を確かめずに、前の追加済みを全部戻す
            previouslyAdded
        } else if !previouslyAdded.isEmpty || flaw == .checkExistenceWithoutAdded {
            // 本物は追加済みがあるときだけ確かめる。壊した所 68：追加済みが無くても（空の集まりで）確かめる
            try await reader.existingIDs(among: previouslyAdded)
        } else {
            []
        }
        // 壊した所 70：時計を使わない
        let date = flaw == .ignoreClockOnRecreate ? Date() : now()
        // 壊した所 60：前の追加済みを確認待ちに戻さない
        let returned: [SkyPhotoRecord] = flaw == .skipAfterRecreate
            ? []
            : SkyAlbumRules.afterRecreate(records, existing: existing, at: date)
        // 壊した所 76：戻した記録を、作る前に保存する（新しい ID は、作った後に記録なしで書く）
        if flaw == .commitReturnedBeforeCreating, !returned.isEmpty {
            try await store.commit(SkyRecordBatch(upserts: returned))
        }
        var createdID = try await createForRecreate(createdEarly: createdEarly)
        // 壊した所 63：作ったアルバムに、戻した写真を入れ直す（要件8.11 に反する）
        if flaw == .readdPreviousOnRecreate, !returned.isEmpty {
            _ = try await albums.add(returned.map(\.id).sorted { $0.rawValue < $1.rawValue }, to: createdID)
        }
        let upserts: [SkyPhotoRecord] = flaw == .commitReturnedBeforeCreating ? [] : returned
        do {
            try await commitRecreation(upserts, createdID: createdID, onto: state)
        } catch {
            // 壊した所 66：保存できなければ、もう一度作って保存する
            guard flaw == .createAgainWhenRecreateSaveFails else {
                throw error
            }
            createdID = try await albums.createAlbum(titled: title)
            try await commitRecreation(upserts, createdID: createdID, onto: state)
        }
        // 壊した所 67：前の ID を返す
        let shownID = flaw == .returnOldIDOnRecreate ? (recordedID ?? createdID) : createdID
        return SkyAlbumSnapshot(id: shownID, title: title, memberIDs: [])
    }

    /// 作り直しで作る（本物の 5。決まった名前で 1 回だけ作る）
    private func createForRecreate(createdEarly: SkyAlbumID?) async throws -> SkyAlbumID {
        // 壊した所 65 の続き：記録を読む前に作ったアルバムを使う
        if let createdEarly {
            return createdEarly
        }
        // 壊した所 58：名前で探して、同じ名前のアルバムがあれば使う（要件8.4 に反する）
        if flaw == .adoptSameTitledOnRecreate, let first = try await albums.albums(titled: title).first {
            return first.id
        }
        do {
            return try await albums.createAlbum(titled: title)
        } catch {
            // 壊した所 64：作れなければ 1 回頼み直す
            guard flaw == .retryRecreateCreation else {
                throw error
            }
            return try await albums.createAlbum(titled: title)
        }
    }

    /// 戻した記録と、読んだ状態の albumID だけを差し替えた状態を書く（本物の 6。本物は 1 回の commit）
    private func commitRecreation(
        _ upserts: [SkyPhotoRecord],
        createdID: SkyAlbumID,
        onto state: SkyAlbumStoreState
    ) async throws {
        // 壊した所 77：読んだ状態でなく、初期値に ID だけを入れる
        var next = flaw == .recordOntoInitialStateOnRecreate ? SkyAlbumStoreState.initial : state
        // 壊した所 59：記録の ID を新しい ID に置き換えない
        if flaw != .keepOldIDOnRecreate {
            next.albumID = createdID
        }
        // 壊した所 62：新しい ID（状態）を 1 回目、戻した記録を 2 回目の commit で書く
        if flaw == .commitIDAndRecordsSeparately, !upserts.isEmpty {
            try await store.commit(SkyRecordBatch(state: next))
            try await store.commit(SkyRecordBatch(upserts: upserts))
            return
        }
        try await store.commit(SkyRecordBatch(upserts: upserts, state: next))
    }

    // MARK: アルバムから外す（タスク14.5）

    /// アルバムから外す（本物の removeFromAlbum のそのままの写し）
    ///
    /// 記録の状態は load() を通さずに store.loadState() で直に読み（壊した所 14 を効かせない）、ほかの口の壊した所 1〜79 の旗を見ない。
    /// 見るのは壊した所 80〜98 だけ（名前を読むのも 90 の中だけ。78 が組むときに名前を差し替えるため）
    func removeFromAlbum(_ id: SkyPhotoID) async throws -> Bool {
        do {
            return try await removeFeature(id)
        } catch {
            // 壊した所 93：外すときの失敗を全部 removeFailed(.other) にする
            if flaw == .everyFailureAsRemoveFailed {
                throw SkyAlbumError.removeFailed(.other)
            }
            throw Self.featureError(error)
        }
    }

    /// 外す口の中身（本物の 1〜4）
    private func removeFeature(_ id: SkyPhotoID) async throws -> Bool {
        // 1. 記録の状態と、その写真の記録を読む（追加済みでなければ、アルバムを呼ばない）
        let state: SkyAlbumStoreState
        do {
            state = try await store.loadState()
        } catch {
            // 壊した所 94：読めない記録を初期値で書き直して続ける
            guard flaw == .overwriteUnreadableStoreOnRemove else {
                throw error
            }
            try await store.commit(SkyRecordBatch(state: .initial))
            state = .initial
        }
        let record: SkyPhotoRecord?
        do {
            record = try await store.records(.ids([id])).first
        } catch {
            // 壊した所 95：写真の記録を読めなければ、記録が無い（追加済みでない）として false を返す
            guard flaw == .unreadableRecordsAsNotAdded else {
                throw error
            }
            return false
        }
        // 壊した所 84：追加済みかを見ずに外す（本物は、追加済みでなければ〔記録が無いときも〕アルバムを呼ばずに false）
        if flaw != .removeWithoutCheckingAdded {
            guard let record, case .added = record.membership else {
                return false
            }
        }

        // 2. 記録の ID のアルバムを読む（無ければ albumMissing。許可が足りなければ投げたまま）
        let albumID = try await albumForRemoval(state)

        // 3. 1 回の変更で外す（頼み直さない）。直後の印が読めなければ、中身を読み直して外れていれば外せたとする（窓は無い）
        var window: SkySelfWriteWindow?
        do {
            window = try await albums.remove([id], from: albumID)
        } catch SkyAlbumError.historyUnavailable {
            switch flaw {
            case .throwWithoutRereadOnRemove:
                // 壊した所 82：読み直さずに投げる
                throw SkyAlbumError.historyUnavailable
            case .assumeRemovedWithoutRereadOnRemove:
                // 壊した所 83：読み直さずに外せたとする
                break
            default:
                guard let reread = try? await albums.album(id: albumID), !reread.memberIDs.contains(id) else {
                    throw SkyAlbumError.historyUnavailable
                }
            }
        } catch {
            switch flaw {
            case .retryRemoveOnce:
                // 壊した所 91：同じ写真でもう 1 回だけ頼む
                window = try await albums.remove([id], from: albumID)
            case .exclusionWrittenOnRemoveFailure:
                // 壊した所 92：外せなくても、除外の記録を書いてから投げる（渡す口の「失敗した回も除外を残す」との取り違え）
                if let record {
                    try await store.commit(SkyRecordBatch(upserts: [excludedRecord(record)]))
                }
                throw error
            default:
                throw error
            }
        }
        // 壊した所 98：前後が同じ印の窓（書かなかった）なら、外せなかったとして書かずに false を返す
        if flaw == .unchangedWindowAsNotRemoved, let window, window.before == window.after {
            return false
        }

        // 4. 記録を除外にし（関係と時刻だけ）、窓があれば状態を読み直して後ろに足し、1 回で書く
        //    壊した所 80：除外にしない（記録は書かない）／壊した所 84 の続き：記録が無ければ記録は書かない
        var upserts: [SkyPhotoRecord] = []
        if let record, flaw != .exclusionSkippedOnRemove {
            upserts = [excludedRecord(record)]
        }
        var nextState: SkyAlbumStoreState?
        // 壊した所 81：窓を状態に足さない
        if let window, flaw != .windowDroppedOnRemove {
            var latest: SkyAlbumStoreState = if flaw == .windowAppendedToFirstReadState {
                // 壊した所 87：読み直さずに、最初に読んだ状態に足す
                state
            } else {
                // 状態は読み直す（最初に読んだ状態を丸ごと書き戻さない）
                try await store.loadState()
            }
            latest.pendingSelfWrites.append(window)
            nextState = latest
        }
        // 壊した所 86：除外の記録を 1 回目、窓を足した状態を 2 回目の commit で書く（1 回目が投げたら 2 回目は試みない）
        if flaw == .exclusionAndWindowCommittedSeparately, let nextState {
            try await store.commit(SkyRecordBatch(upserts: upserts))
            try await store.commit(SkyRecordBatch(state: nextState))
            return true
        }
        // 本物は除外の記録をいつも書く。書くものが無いのは、壊した所 80・84 のときだけ
        guard !upserts.isEmpty || nextState != nil else {
            return true
        }
        do {
            try await store.commit(SkyRecordBatch(upserts: upserts, state: nextState))
        } catch {
            // 壊した所 96：もう 1 回だけ保存を頼む
            guard flaw == .retryCommitOnceOnRemove else {
                throw error
            }
            try await store.commit(SkyRecordBatch(upserts: upserts, state: nextState))
        }
        return true
    }

    /// 外す先のアルバムを決める（本物の 2。記録の ID のアルバムを読み、ID が無い・nil なら albumMissing。許可が足りなければ投げたまま）
    private func albumForRemoval(_ state: SkyAlbumStoreState) async throws -> SkyAlbumID {
        if let recordedID = state.albumID {
            // 壊した所 97：アルバムを読まずに、外す口へ進む（無ければ外す口の albumMissing に任せる）
            if flaw == .removeWithoutReadingAlbum {
                return recordedID
            }
            let found: SkyAlbumSnapshot?
            do {
                found = try await albums.album(id: recordedID)
            } catch {
                // 壊した所 85：許可の不足を albumMissing にする
                if flaw == .permissionAsMissingOnRemove, Self.isPermissionError(error) {
                    throw SkyAlbumError.albumMissing
                }
                throw error
            }
            if found != nil {
                return recordedID
            }
        }
        // 壊した所 90：記録に ID が無い・記録の ID のアルバムが消えたら、名前で探した最初のアルバムから外す
        if flaw == .searchTitleWhenUnusableOnRemove, let first = try await albums.albums(titled: title).first {
            return first.id
        }
        throw SkyAlbumError.albumMissing
    }

    /// 記録を除外にする（本物の 4 の書き換え。関係と時刻だけで、確認の選択・判定・版・印は残す）
    private func excludedRecord(_ record: SkyPhotoRecord) -> SkyPhotoRecord {
        var excluded = record
        excluded.membership = .excluded
        // 壊した所 88：時計を使わない
        excluded.updatedAt = flaw == .ignoreClockOnRemove ? Date() : now()
        // 壊した所 89：確認の選択を「外した」に書き換える（渡す口の除外の写真との取り違え）
        if flaw == .choiceDroppedOnRemove {
            excluded.reviewChoice = .dropped
        }
        return excluded
    }

    // MARK: 共通

    /// 記録を読む
    private func load() async throws -> SkyAlbumStoreState {
        do {
            return try await store.loadState()
        } catch {
            // 壊した所 14：読めない記録を初期値で書き直して続ける
            guard flaw == .overwriteUnreadableStore else {
                throw error
            }
            try await store.commit(SkyRecordBatch(state: .initial))
            return .initial
        }
    }

    /// 読んだ状態の albumID だけを差し替えて書く
    private func recordAlbumID(_ albumID: SkyAlbumID, onto state: SkyAlbumStoreState) async throws {
        // 壊した所 24：書かない
        if flaw == .skipRecordingID {
            return
        }
        // 壊した所 25：初期値に ID だけを入れる
        var next = flaw == .recordOntoInitialState ? SkyAlbumStoreState.initial : state
        next.albumID = albumID
        try await store.commit(SkyRecordBatch(state: next))
    }

    /// 本機能のエラーはそのまま、それ以外は cancelled（本物と同じ）
    private static func featureError(_ error: Error) -> SkyAlbumError {
        (error as? SkyAlbumError) ?? .cancelled
    }

    /// 許可が足りないエラーか
    private static func isPermissionError(_ error: Error) -> Bool {
        if case .permissionInsufficient? = error as? SkyAlbumError {
            return true
        }
        return false
    }

    /// 記録の ID を空にした状態
    private static func cleared(_ state: SkyAlbumStoreState) -> SkyAlbumStoreState {
        var next = state
        next.albumID = nil
        return next
    }
}
