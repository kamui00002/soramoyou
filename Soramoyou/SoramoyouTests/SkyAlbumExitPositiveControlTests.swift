//
//  SkyAlbumExitPositiveControlTests.swift ⭐️
//  SoramoyouTests
//
//  空写真の自動アルバムの出口（専用アルバムの準備と、同じ名前のアルバムの扱い）の陽性対照（Kiro sky-photo-auto-album タスク12.1・要件16.11）
//
//  - 出口を 1 か所だけ壊した作り（FlawedAlbumExit）を、本物と同じ台本（SkyAlbumExitTests の SkyAlbumExitScript）の
//    全部の場面（準備の場面 → 選んだ結果を受ける場面の順）に流す
//  - 見つけた破れが、壊した所の分とぴったり同じで、本物の確かめ（破れが空）が XCTExpectFailure の中で赤になることを見る
//    （SkyRuleTable.assertFlawCaught）。期待の破れ（赤のマス）は、流す前に場面から手で決めた
//  - 壊した作りはこのファイルの中だけに置く（出荷版に切り替えの旗を置かない）
//  - 赤の無いマス（69 マス中 3）：R5・R6 の記録（作れないと書く ID が無いので、当てはまる作りが無い）／
//    R1 の結果（返すのは窓口が返した ID・決まった名前・空の中身だけで、ここを変える作りは呼び出しと記録の方で赤になる）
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
    }

    private let flaw: Flaw
    private let albums: any SkyAlbumAccessing
    private let store: any SkyAlbumRecordStoring
    private let title: String

    init(_ flaw: Flaw, albums: any SkyAlbumAccessing, store: any SkyAlbumRecordStoring, title: String) {
        self.flaw = flaw
        self.albums = albums
        self.store = store
        self.title = title
    }

    /// 台本に渡す工場
    static func maker(_ flaw: Flaw) -> SkyAlbumExitFactory {
        { albums, store, title in
            FlawedAlbumExit(flaw, albums: albums, store: store, title: title)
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
