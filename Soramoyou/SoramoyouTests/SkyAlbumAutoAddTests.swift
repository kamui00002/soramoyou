//
//  SkyAlbumAutoAddTests.swift ⭐️
//  SoramoyouTests
//
//  自動追加の「記録へ写す規則」と「出口の確認なしで渡す口」のテスト（Kiro sky-photo-auto-album タスク21.3）
//
//  - 規則（applyResult の automatically）と、出口（PhotosAlbumExit.deliverAutomatically）を、偽物の写真ライブラリと記録で確かめる。
//    係の流れは SkyAlbumCoordinatorAutoAddTests
//  - 期待は直に書く（規則や出口と同じ計算で作らない）。出口の時計は止まった時計（2000 秒）、見本の記録は 0 秒
//  - 規則の行を今ある表（SkyApplyResultTable）に足さないのは、足すと、その表を流す陽性対照の期待が全部動くため
//

import Foundation
@testable import Soramoyou
import XCTest

// MARK: - 出口の場面

/// 確認なしで渡す場面
private struct SkyAutoDeliveryScene {
    let label: String
    /// 専用アルバムのはじめの様子
    var albums: [SkyAlbumCoordinatorApplyAlbum] = [SkyAlbumDiffScript.album(1)]
    var state: SkyAlbumStoreState = SkyAlbumDiffScript.on
    /// ライブラリの写真（新しい順）
    var photos: [Int] = [5, 4, 1]
    var addFailure: SkyPhotoKitFailure?
    let result: SkyDeliveryResult
    let calls: [FakeSkyLibraryCall]
    let record: SkyAlbumExitRecordTrace
}

/// 出口の台本。どの場面も、高信頼度の空の 5 と 4 を、この順で渡す（1 は手の追加済み）
@MainActor
private enum SkyAutoDeliveryScript {
    typealias Apply = SkyAlbumCoordinatorApplyScript
    typealias Diff = SkyAlbumDiffScript
    /// 渡し方（本物は deliverAutomatically。陽性対照は 1 か所だけ違う渡し方）
    typealias Deliver = @MainActor (PhotosAlbumExit, [SkyPhotoID]) async -> SkyDeliveryResult

    static let real: Deliver = { exit, ids in await exit.deliverAutomatically(ids) }

    /// 確認待ちの、高信頼度の空
    static func waiting(_ number: Int) -> SkyPhotoRecord {
        SkyFixture.record(number, SkyFixture.judged(.sky, highConfidence: true))
    }

    /// 自動の追加済みになった、高信頼度の空（選択は未決のまま。もう入っていた写真は automatically を false にする）
    static func autoAdded(_ number: Int, automatically: Bool = true) -> SkyPhotoRecord {
        SkyFixture.record(
            number, SkyFixture.judged(.sky, highConfidence: true), membership: .added(automatically: automatically),
            updatedAt: SkyAlbumCoordinatorScript.openClock
        )
    }

    static func result(_ delivered: [Int], present: [Int] = [], failure: SkyAlbumError? = nil) -> SkyDeliveryResult {
        SkyDeliveryResult(
            delivered: Set(delivered.map(SkyFixture.photo)), alreadyPresent: Set(present.map(SkyFixture.photo)), failure: failure
        )
    }

    static func trace(
        _ states: [SkyAlbumStoreState?] = [], changes: Int = 0, records: [SkyPhotoRecord]
    ) -> SkyAlbumExitRecordTrace {
        SkyAlbumExitRecordTrace(
            writtenStates: states, photoRecordChanges: changes, commitAttempts: states.count, records: records
        )
    }

    static let untouched = trace(records: [Apply.added(1), waiting(4), waiting(5)])

    static let scenes: [SkyAutoDeliveryScene] = [
        // 1 回の変更で加え、自動の追加済みと書き込みの窓を 1 回で書く（11.3・10.11）
        SkyAutoDeliveryScene(
            label: "全部を加える", result: result([4, 5]),
            calls: [Apply.albumCall(1), Apply.existingCall(4, 5), Apply.addCall([5, 4], to: 1)],
            record: trace(
                [Diff.state(nil, windows: [Apply.window(1, 2, 4, 5)])], changes: 2,
                records: [Apply.added(1), autoAdded(4), autoAdded(5)]
            )
        ),
        // もう入っていた 4 は、自動で入れたのではないので「手」と記録する（2026-12-27 に利用者が承認した）
        SkyAutoDeliveryScene(
            label: "もう入っている写真", albums: [Diff.album(1, 4)], result: result([5], present: [4]),
            calls: [Apply.albumCall(1), Apply.existingCall(5), Apply.addCall([5], to: 1)],
            record: trace(
                [Diff.state(nil, windows: [Apply.window(1, 2, 5)])], changes: 2,
                records: [Apply.added(1), autoAdded(4, automatically: false), autoAdded(5)]
            )
        ),
        SkyAutoDeliveryScene(
            label: "ライブラリから消えた写真", photos: [5, 1], result: result([5]),
            calls: [Apply.albumCall(1), Apply.existingCall(4, 5), Apply.addCall([5], to: 1)],
            record: trace(
                [Diff.state(nil, windows: [Apply.window(1, 2, 5)])], changes: 1,
                records: [Apply.added(1), waiting(4), autoAdded(5)]
            )
        ),
        // 作らず、同じ名前のアルバムも探さない（11.7）
        SkyAutoDeliveryScene(
            label: "アルバムの ID なし", state: Diff.noAlbum, result: result([], failure: .albumMissing), calls: [], record: untouched
        ),
        SkyAutoDeliveryScene(
            label: "アルバムが消えた", albums: [.deleted], result: result([], failure: .albumMissing), calls: [Apply.albumCall(1)],
            record: untouched
        ),
        // 頼み直さず、記録も書かない（確認待ちに残る）
        SkyAutoDeliveryScene(
            label: "加えられない", addFailure: .other, result: result([], failure: .addFailed(.other)),
            calls: [Apply.albumCall(1), Apply.existingCall(4, 5), Apply.addCall([5, 4], to: 1)], record: untouched
        ),
    ]

    /// 場面を流し、期待と違った項目の破れを返す（空なら守れている）
    static func problems(_ deliver: Deliver) async -> [String] {
        var found: [String] = []
        for scene in scenes {
            let library = Apply.makeLibrary(
                photos: scene.photos.map(SkyFixture.photo), albums: scene.albums, addFailure: scene.addFailure
            )
            var state = scene.state
            state.changeToken = nil
            let store = FakeSkyRecordStore(records: [Apply.added(1), waiting(4), waiting(5)], state: state)
            // 止まった時計。@Sendable の中では値を写して使う
            let stoppedNow = SkyAlbumCoordinatorScript.openClock
            let exit = PhotosAlbumExit(
                albums: library, reader: library, store: store, title: SkyAlbumCoordinatorScript.albumTitle, now: { stoppedNow }
            )
            let result = await deliver(exit, [SkyFixture.photo(5), SkyFixture.photo(4)])
            if result != scene.result { found.append("\(scene.label)・結果") }
            if library.calls != scene.calls { found.append("\(scene.label)・呼び出し") }
            if await SkyAlbumExitRecordTrace.of(store) != scene.record { found.append("\(scene.label)・記録") }
        }
        return found
    }
}

// MARK: - 規則の表

/// 自動追加の結果を記録へ写す表
private enum SkyAutoApplyResultTable {
    typealias Row = SkyRuleRow<SkyApplyResultInput, SkyApplyResultOutput>

    static let date = SkyFixture.date(100)

    private static func sky(
        _ number: Int, _ membership: SkyAlbumMembership = .none, at date: Date = SkyFixture.date()
    ) -> SkyPhotoRecord {
        SkyFixture.record(number, SkyFixture.judged(.sky, highConfidence: true), membership: membership, updatedAt: date)
    }

    private static func row(_ label: String, delivered: [Int], expected: [SkyPhotoRecord]) -> Row {
        Row(
            label: label,
            input: SkyApplyResultInput(
                plan: SkyApplyPlan(toAdd: [SkyFixture.photo(2), SkyFixture.photo(1)], toExclude: []),
                delivered: Set(delivered.map(SkyFixture.photo)), automatically: true,
                records: SkyFixture.index([sky(1), sky(2)]), date: date
            ),
            expected: SkyApplyResultOutput(expected)
        )
    }

    static let rows: [Row] = [
        row("全部加わった", delivered: [1, 2], expected: [
            sky(1, .added(automatically: true), at: date), sky(2, .added(automatically: true), at: date),
        ]),
        row("一部だけ加わった", delivered: [2], expected: [sky(2, .added(automatically: true), at: date)]),
        row("1 枚も加わらなかった", delivered: [], expected: []),
    ]
}

// MARK: - テスト

@MainActor
final class SkyAlbumAutoAddTests: XCTestCase {
    /// 自動追加で加わった写真だけを、自動の追加済みにする（11.3）
    func testApplyResultRecordsAutomaticAdds() {
        SkyRuleTable.assertHolds(SkyAutoApplyResultTable.rows, SkyApplyResultTable.rule)
    }

    /// 確認なしで渡す口は、自動の追加済みと窓を書き、アルバムを作らない（11.3・11.7・10.11）
    func testDeliverAutomaticallyHolds() async {
        let problems = await SkyAutoDeliveryScript.problems(SkyAutoDeliveryScript.real)
        XCTAssertEqual(SkyRuleTable.holdProblems(labels: SkyAutoDeliveryScript.scenes.map(\.label), problems: problems), [])
    }

    // MARK: 陽性対照

    /// 手の追加済みと記録する規則
    func testApplyResultPositiveControlRecordedAsManualFails() {
        let problems = SkyRuleTable.problems(SkyAutoApplyResultTable.rows) { input in
            var manual = input
            manual.automatically = false
            return SkyApplyResultTable.rule(manual)
        }
        SkyRuleTable.assertFlawCaught(
            problems, expected: ["全部加わった：期待と違う", "一部だけ加わった：期待と違う"], "手の追加済みと記録する規則では確かめが失敗するはず"
        )
    }

    /// 手の追加済みと記録する出口（確定の口で渡す）
    func testDeliverAutomaticallyPositiveControlRecordedAsManualFails() async {
        let problems = await SkyAutoDeliveryScript.problems { exit, ids in
            await exit.deliver(SkyApplyPlan(toAdd: ids, toExclude: []))
        }
        SkyRuleTable.assertFlawCaught(
            problems, expected: ["全部を加える・記録", "もう入っている写真・記録", "ライブラリから消えた写真・記録"],
            "手の追加済みと記録する出口では確かめが失敗するはず"
        )
    }

    /// アルバムが無いと分かったら、作って渡し直す出口（消えた場面では作れないが、作ろうとして読む回数が増える）
    func testDeliverAutomaticallyPositiveControlAlbumCreatedFails() async {
        let problems = await SkyAutoDeliveryScript.problems { exit, ids in
            let first = await exit.deliverAutomatically(ids)
            guard first.failure == .albumMissing else {
                return first
            }
            _ = try? await exit.resolve(.createNew)
            return await exit.deliverAutomatically(ids)
        }
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: ["アルバムの ID なし・結果", "アルバムの ID なし・呼び出し", "アルバムの ID なし・記録", "アルバムが消えた・呼び出し"],
            "アルバムを作る出口では確かめが失敗するはず"
        )
    }
}
