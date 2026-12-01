//
//  SkyAlbumExitPositiveControlTests.swift ⭐️
//  SoramoyouTests
//
//  空写真の自動アルバムの出口（専用アルバムの準備・同じ名前のアルバムの扱い・確かめた写真を渡す部分）の陽性対照
//  （Kiro sky-photo-auto-album タスク12.1・タスク12.2・要件16.11）
//
//  - 出口を 1 か所だけ壊した作り（FlawedAlbumExit）を、本物と同じ台本（SkyAlbumExitTests の SkyAlbumExitScript）の
//    全部の場面（準備の場面 → 選んだ結果を受ける場面 → 渡す場面の順）に流す
//  - 見つけた破れが、壊した所の分とぴったり同じで、本物の確かめ（破れが空）が XCTExpectFailure の中で赤になることを見る
//    （SkyRuleTable.assertFlawCaught）。期待の破れ（赤のマス）は、流す前に場面から手で決めた
//  - 壊した作りはこのファイルの中だけに置く（出荷版に切り替えの旗を置かない）
//  - 準備と受け方を壊した作り（1〜26）は、渡す口を本物と同じに動かす（渡す口は、準備と受け方の壊した読み方・書き方を通さない）。
//    渡す口を壊した作り（27〜54）は、準備と受け方を本物と同じに動かす
//  - 赤の無いマス（114 マス中 3）：R5・R6 の記録（作れないと書く ID が無いので、当てはまる作りが無い）／
//    R1 の結果（返すのは窓口が返した ID・決まった名前・空の中身だけで、ここを変える作りは呼び出しと記録の方で赤になる）。
//    渡す場面（D1〜D15）の 45 マスは、どれも少なくとも 1 つの作りで赤になる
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
    func testPositiveControl01SingleSameTitledAdoptedFails() async {
        let problems = await Self.problems(.adoptSingleSameTitled)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("P7", Self.everyItem), ("R8", Self.everyItem)),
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
    func testPositiveControl03RecordedIDIgnoredFails() async {
        let problems = await Self.problems(.ignoreRecordedID)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("P1", [.outcome, .calls]),
                ("P2", [.outcome, .calls]),
                ("P3", [.outcome, .calls]),
                ("P4", [.outcome, .calls]),
                ("P5", [.calls])
            ),
            "記録の ID を見ずに名前で探す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 4（要件8.4）：記録に ID があっても先に名前で探す作りでは赤になる
    func testPositiveControl04TitleSearchedBeforeRecordedIDFails() async {
        let problems = await Self.problems(.searchTitleBeforeRecordedID)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("P1", [.calls]), ("P2", [.calls]), ("P3", [.calls]), ("P4", [.calls]), ("P5", [.calls])),
            "記録に ID があっても先に名前で探す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 5（要件8.8・要件8.4）：消えたら名前で探す作りでは赤になる
    func testPositiveControl05TitleSearchedWhenMissingFails() async {
        let problems = await Self.problems(.searchTitleWhenMissing)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("P4", [.outcome, .calls])),
            "消えたら名前で探す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 6（要件8.9）：消えたら作る作りでは赤になる
    func testPositiveControl06CreatedWhenMissingFails() async {
        let problems = await Self.problems(.createWhenMissing)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("P4", Self.everyItem)),
            "消えたら作る作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 7（要件8.8・要件8.9）：消えたら記録の ID を消す作りでは赤になる
    func testPositiveControl07RecordedIDClearedWhenMissingFails() async {
        let problems = await Self.problems(.clearIDWhenMissing)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("P4", [.record])),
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
    func testPositiveControl12RewrittenOnReadyFails() async {
        let problems = await Self.problems(.rewriteOnReady)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("P1", [.record]), ("P2", [.record]), ("P3", [.record])),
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
                ("R8", [.calls])
            ),
            "新しく作るを選んでも同じ名前を使う作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 17（要件8.4）：使う ID を読まずに記録する作りでは赤になる
    func testPositiveControl17ChosenRecordedWithoutReadingFails() async {
        let problems = await Self.problems(.recordChosenWithoutReading)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("R3", [.outcome, .calls]), ("R4", Self.everyItem), ("R13", Self.everyItem)),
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
    func testPositiveControl22CreatedBeforeLoadingFails() async {
        let problems = await Self.problems(.createBeforeLoading)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("R9", [.calls]), ("R11", [.calls])),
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
    /// アルバムを返すので、R7 の結果も赤になる（流す前に場面をたどった読み。案との違いは報告に書いた）
    func testPositiveControl24IDNotRecordedFails() async {
        let problems = await Self.problems(.skipRecordingID)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("R1", [.record]),
                ("R2", [.record]),
                ("R3", [.record]),
                ("R7", [.outcome, .record]),
                ("R8", [.record])
            ),
            "作った・選んだ ID を書かない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 25（要件8.1）：初期値に ID だけを入れて書く作り（設定・印・初回済みを消す）では赤になる
    func testPositiveControl25RecordedOntoInitialStateFails() async {
        let problems = await Self.problems(.recordOntoInitialState)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("R1", [.record]), ("R3", [.record])),
            "初期値に ID だけを入れて書く作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 26（要件8.9・要件8.10）：記録の ID を見ずに選択どおりにする作りでは赤になる
    func testPositiveControl26ChoiceFollowedOverRecordedIDFails() async {
        let problems = await Self.problems(.followChoiceOverRecordedID)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("R10", Self.everyItem), ("R11", Self.everyItem), ("R12", Self.everyItem)),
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
                ("D15", [.calls])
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
    func testPositiveControl38WriteWindowDroppedFails() async {
        let problems = await Self.problems(.dropWriteWindow)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("D1", [.record]), ("D2", [.record]), ("D9", [.record])),
            "書き込みの窓を残さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 39（1 回の保存）：書き換えた記録と状態を 2 回に分けて保存する作りでは赤になる
    func testPositiveControl39RecordsAndStateCommittedSeparatelyFails() async {
        let problems = await Self.problems(.commitRecordsAndStateSeparately)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("D1", [.record]), ("D2", [.record]), ("D9", [.record])),
            "記録と状態を 2 回に分けて保存する作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 40（タスク8.5 の申し送り）：今もある写真で絞らずに加える作りでは赤になる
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
                ("D15", [.calls])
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
                ("D15", [.record])
            ),
            "時計を使わない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 43（計画の並びのまま加える）：加える写真を識別子の順に並べ替える作りでは赤になる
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
                ("D15", [.calls])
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
                ("D13", [.outcome])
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
}

// MARK: - 壊した出口

/// 出口を 1 か所だけ壊した作り。旗が指す所のほかは、本物（PhotosAlbumExit）と同じ決め方をする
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
        self.title = title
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
            let written = SkyAlbumRules.applyResult(recordedPlan, delivered: delivered, records: index, at: date)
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
