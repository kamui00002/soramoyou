//
//  SkyAlbumShownPhotosTests.swift ⭐️
//  SoramoyouTests
//
//  空写真の自動アルバムの確定で、確認の画面に出していた写真だけを加えることの確かめ（Kiro sky-photo-auto-album タスク 20.1 の段 1）
//
//  - 確定は記録を読み直し、外していない「空」を全部加える。差分スキャン（20.1）は確認の画面を開いている間にも走りうるので、
//    その間に「空」と判定された写真が、見せないまま専用アルバムに入る（要件10.3 に反する）。だから、出していた写真で絞る
//  - H1・H2 は係の口（apply の shown）を直に呼ぶ。H3 は本物の ViewModel を通し、画面が出していた写真を渡すことまで見る
//  - 差分スキャンの代わりに、画面を開いた後で偽物の記録へ判定の結果を直に書く（差分はまだ無い）
//  - 陽性対照は、出していた写真で絞らない作り（写真の全部を「出していた」として渡す）を H1・H2 に流す。
//    H3 の陽性対照は置いていない（渡し忘れる作りは組めない。H3 の赤は、仮の本体の回でだけ見る）
//

import Foundation
@testable import Soramoyou
import XCTest

// MARK: - 場面

/// 確定の 1 場面（係の口を直に呼ぶ）
struct SkyAlbumShownScene {
    /// 破れの文に出す名前
    let label: String
    let records: [SkyPhotoRecord]
    let photos: [SkyPhotoID]
    /// 確認の画面に出していた写真
    let shown: Set<SkyPhotoID>
    let choices: [SkyPhotoID: SkyReviewChoice]
    let expected: SkyAlbumShownOutcome
}

/// 場面の後に見るもの
struct SkyAlbumShownOutcome: Equatable {
    /// 写真の記録（識別子の順）
    let records: [SkyPhotoRecord]
    /// 加える口に渡した写真（呼び出しごと）
    let added: [[SkyPhotoID]]
    let events: [SkyAlbumEvent]
}

/// 場面の表と流し手
@MainActor
enum SkyAlbumShownScript {
    typealias Script = SkyAlbumCoordinatorScript
    typealias Apply = SkyAlbumCoordinatorApplyScript
    /// 確定のしかた（本物は shown で絞る口・陽性対照は絞らない口）
    typealias Confirm = @MainActor (SkyAlbumCoordinator, SkyAlbumShownScene) async -> Void

    /// 本物：出していた写真を渡す
    static let real: Confirm = { coordinator, scene in
        _ = await coordinator.apply(scene.choices, shown: scene.shown, albumChoice: nil)
    }

    /// 壊した作り：写真の全部を、出していたことにする（20.1 の前と同じ振る舞い）
    static let ignoringShown: Confirm = { coordinator, scene in
        _ = await coordinator.apply(scene.choices, shown: Set(scene.photos), albumChoice: nil)
    }

    static let scenes: [SkyAlbumShownScene] = [
        // 出していたのは空 p01 と保留 p02。出していない空 p03 は加えず、保留 p04 は選択が来ても書かず、
        // 外した空 p05 は除外にしない。計測の「除外の数」も、出していた保留 p02 の 1 枚だけを数える
        SkyAlbumShownScene(
            label: "H1 出していない写真が混ざる",
            records: [Apply.plain(1), Apply.hold(2), Apply.plain(3), Apply.hold(4), Apply.droppedSky(5)],
            photos: Apply.photos(1, 2, 3, 4, 5), shown: Apply.members(1, 2), choices: Apply.choices((4, .adopted)),
            expected: SkyAlbumShownOutcome(
                records: [Apply.addedNow(1), Apply.hold(2), Apply.plain(3), Apply.hold(4), Apply.droppedSky(5)],
                added: [Apply.photos(1)],
                events: [.applied(addedCount: 1, excludedCount: 1, adoptedHoldCount: 0, album: .reused)]
            )
        ),
        // 何も出していなければ、空があっても何もしない
        SkyAlbumShownScene(
            label: "H2 何も出していない",
            records: [Apply.plain(1)], photos: Apply.photos(1), shown: [], choices: [:],
            expected: SkyAlbumShownOutcome(records: [Apply.plain(1)], added: [], events: [])
        ),
    ]

    /// 場面を順に流し、期待と違った項目の破れを返す（空なら守れている）
    static func problems(_ confirm: Confirm) async -> [String] {
        var found: [String] = []
        for scene in scenes {
            let library = makeLibrary(photos: scene.photos)
            let store = FakeSkyRecordStore(records: scene.records, state: Apply.onState)
            let log = SkyAlbumCoordinatorEventLog()
            guard let coordinator = makeCoordinator(library: library, store: store, log: log) else {
                found.append("\(scene.label)・係を組めない")
                continue
            }
            await confirm(coordinator, scene)
            let records = await (try? store.records(.all)) ?? []
            if records != scene.expected.records { found.append("\(scene.label)・記録") }
            if added(library) != scene.expected.added { found.append("\(scene.label)・加えた写真") }
            if log.events != scene.expected.events { found.append("\(scene.label)・計測") }
        }
        return found
    }

    /// 写真と、空の専用アルバム（a01）のある偽物の写真ライブラリ
    static func makeLibrary(photos: [SkyPhotoID]) -> FakeSkyLibrary {
        Apply.makeLibrary(photos: photos, albums: [.present(title: Apply.decidedTitle, members: [])])
    }

    /// 加える口に渡した写真（呼び出しごと）
    static func added(_ library: FakeSkyLibrary) -> [[SkyPhotoID]] {
        library.calls.compactMap { call in
            if case let .add(ids, _) = call { return ids }
            return nil
        }
    }

    /// 偽物の部品で、本物の係を組む
    private static func makeCoordinator(
        library: FakeSkyLibrary, store: FakeSkyRecordStore, log: SkyAlbumCoordinatorEventLog
    ) -> SkyAlbumCoordinator? {
        let conditions = FakeSkyDeviceConditions()
        // 止まった時計。@Sendable の中では値を写して使う
        let stoppedClock = Script.clock
        let scanner = SkyPhotoScanner(
            reader: library, classifier: FakeSkyClassifier(library: library), store: store, conditions: conditions,
            policy: Script.policy, now: { stoppedClock }
        )
        let parts = Script.parts(
            library: library, store: store, scanner: scanner, conditions: conditions,
            notificationCenter: NotificationCenter(), log: log
        )
        return Script.real(parts) as? SkyAlbumCoordinator
    }
}

// MARK: - テスト

/// 確定で、出していた写真だけを加えることの確かめ
@MainActor
final class SkyAlbumShownPhotosTests: XCTestCase {
    private typealias Apply = SkyAlbumCoordinatorApplyScript

    /// H1・H2：係は、出していた写真だけを加え・除外にし・数える（要件10.3）
    func testApplyTouchesOnlyShownPhotos() async {
        let problems = await SkyAlbumShownScript.problems(SkyAlbumShownScript.real)
        XCTAssertEqual(SkyRuleTable.holdProblems(labels: SkyAlbumShownScript.scenes.map(\.label), problems: problems), [])
    }

    /// 陽性対照：出していた写真で絞らない作りでは、H1・H2 のどの項目も赤になる
    func testApplyTouchesOnlyShownPhotosPositiveControlShownIgnoredFails() async {
        let problems = await SkyAlbumShownScript.problems(SkyAlbumShownScript.ignoringShown)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: SkyAlbumShownScript.scenes.flatMap { scene in
                ["\(scene.label)・記録", "\(scene.label)・加えた写真", "\(scene.label)・計測"]
            },
            "出していた写真で絞らない作りでは確かめが失敗するはず"
        )
    }

    /// H3：確認の画面を開いた後に「空」と判定された p03 は、画面で確定しても加わらず、確認待ちのまま残る
    func testReviewConfirmLeavesPhotosJudgedAfterOpening() async throws {
        let library = SkyAlbumShownScript.makeLibrary(photos: Apply.photos(3, 1, 2))
        let store = FakeSkyRecordStore(records: [Apply.plain(1), Apply.hold(2)], state: Apply.onState)
        let model = SkyAlbumReviewScript.real(SkyAlbumReviewScript.coordinator(library: library, store: store))
        let limit = SkyAlbumCoordinatorScript.streamTimeoutSeconds
        await SkyAlbumCoordinatorScanScript.wait(model.open(), upTo: limit)
        // 画面を開いている間に、差分スキャンが p03 を「空」と判定した形
        try await store.commit(SkyRecordBatch(upserts: [Apply.plain(3)]))
        await SkyAlbumCoordinatorScanScript.wait(model.confirm(), upTo: limit)

        XCTAssertTrue(model.finished, "出していた p01 は加わるので、確定は成功で終わるはず")
        XCTAssertEqual(SkyAlbumShownScript.added(library), [Apply.photos(1)], "見せていない写真を加えている")
        let records = try await store.records(.all)
        XCTAssertEqual(records, [Apply.addedNow(1), Apply.hold(2), Apply.plain(3)], "見せていない写真の記録が変わっている")
    }
}
