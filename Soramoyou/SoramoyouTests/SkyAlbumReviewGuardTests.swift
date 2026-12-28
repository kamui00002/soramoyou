//
//  SkyAlbumReviewGuardTests.swift ⭐️
//  SoramoyouTests
//
//  空写真の自動アルバムの、利用者が見て選んだとおりに入れるための守りの確かめ（Kiro sky-photo-auto-album・12/27 のレビュー）
//
//  - F2：「入れない」を書けなかったときに、それを待っていた確定が、外したはずの写真まで入れない
//  - F3：「入れない」を押した写真を、書き終わる前の差分スキャンが自動で入れない
//  - F4：オフ → オンと続けて押したら、最後に押したオンで終わる
//  - F10・F11：一覧を出していないときのアルバムの選択・成功した後の確定では、もう一度渡さない
//  - F18：選択を書いただけでは、記録の件数を数え直さない
//

@testable import Soramoyou
import XCTest

@MainActor
final class SkyAlbumReviewGuardTests: XCTestCase {
    private typealias Apply = SkyAlbumCoordinatorApplyScript
    private typealias Diff = SkyAlbumDiffScript
    private typealias Script = SkyAlbumCoordinatorScript
    private typealias Scan = SkyAlbumCoordinatorScanScript
    private typealias Review = SkyAlbumReviewScript

    // MARK: - 道具

    /// 本物の ViewModel と、その下の偽物
    private struct Stage {
        let library: FakeSkyLibrary
        let store: FakeSkyRecordStore
        let coordinator: SkyAlbumCoordinator
        let model: SkyAlbumReviewViewModel
    }

    /// 確認の画面を開き終えたところまで進める
    private func openedStage(
        records: [SkyPhotoRecord], photos: [SkyPhotoID], state: SkyAlbumStoreState = Apply.onState
    ) async -> Stage {
        let library = SkyAlbumShownScript.makeLibrary(photos: photos)
        let store = FakeSkyRecordStore(records: records, state: state)
        let coordinator = Review.coordinator(library: library, store: store)
        let model = SkyAlbumReviewViewModel(coordinator: coordinator, configuredAlbumTitle: Apply.decidedTitle)
        await wait(model.open())
        return Stage(library: library, store: store, coordinator: coordinator, model: model)
    }

    private func wait(_ task: Task<Void, Never>) async {
        await Scan.wait(task, upTo: Script.streamTimeoutSeconds)
    }

    /// 空の区画だけの一覧
    private func skyList(_ candidates: SkyAlbumReviewViewModel.Candidate...) -> SkyAlbumReviewViewModel.Display {
        .list(sky: candidates, hold: [])
    }

    // MARK: - F2 書けなかった選択を待っていた確定

    /// 「入れない」を書けなかったら、確定をやめて理由を出す。押し直せば、画面に出ているとおりに入る
    func testConfirmStopsWhenPendingDropFails() async throws {
        let stage = await openedStage(records: [Apply.plain(1), Apply.plain(2)], photos: Apply.photos(2, 1))
        // 1 回目の保存（「入れない」）だけを失敗させる
        let store = stage.store
        store.setCommitHook { [unowned store] _, attemptNumber in
            store.errors.commit = attemptNumber == 1 ? .saveFailed : nil
        }

        let dropping = stage.model.drop(SkyFixture.photo(1))
        let confirming = stage.model.confirm()
        await wait(dropping)
        await wait(confirming)

        XCTAssertEqual(SkyAlbumShownScript.added(stage.library), [], "「入れない」を書けなかったのに確定が渡している")
        XCTAssertEqual(stage.model.writeFailure, .saveFailed)
        XCTAssertFalse(stage.model.finished)
        XCTAssertFalse(stage.model.isConfirming)
        XCTAssertEqual(stage.model.display, skyList(Review.candidate(2), Review.candidate(1)))

        // 画面では p01 も入る見た目に戻っている。それを見て押し直した確定は渡す
        await wait(stage.model.confirm())
        XCTAssertEqual(SkyAlbumShownScript.added(stage.library), [Apply.photos(2, 1)])
        XCTAssertTrue(stage.model.finished)
    }

    /// 「入れない」が何もしなかった（もう候補でない）ときも、確定をやめて一覧を読み直す
    func testConfirmStopsAndReloadsWhenPendingDropIsSkipped() async throws {
        let stage = await openedStage(records: [Apply.plain(1), Apply.plain(2)], photos: Apply.photos(2, 1))
        // 画面の外で p01 が除外になった形
        try await stage.store.commit(SkyRecordBatch(upserts: [Review.excludedOutside(1)]))

        let dropping = stage.model.drop(SkyFixture.photo(1))
        let confirming = stage.model.confirm()
        await wait(dropping)
        await wait(confirming)

        XCTAssertEqual(SkyAlbumShownScript.added(stage.library), [])
        XCTAssertNil(stage.model.writeFailure)
        XCTAssertFalse(stage.model.finished)
        XCTAssertFalse(stage.model.isConfirming)
        XCTAssertEqual(stage.model.display, skyList(Review.candidate(2)))
    }

    /// 書けたときは、待っていた確定がそのまま進む（止めすぎの見張り）
    func testConfirmProceedsWhenPendingDropIsSaved() async throws {
        let stage = await openedStage(records: [Apply.plain(1), Apply.plain(2)], photos: Apply.photos(2, 1))
        let dropping = stage.model.drop(SkyFixture.photo(1))
        let confirming = stage.model.confirm()
        await wait(dropping)
        await wait(confirming)

        XCTAssertEqual(SkyAlbumShownScript.added(stage.library), [Apply.photos(2)])
        XCTAssertTrue(stage.model.finished)
        let records = try await stage.store.records(.all)
        XCTAssertEqual(records, [Apply.excludedNow(1), Apply.addedNow(2)])
    }

    // MARK: - F3 書き終わる前の自動追加

    /// 開いた後に作る ViewModel を、差分スキャンの途中の手から呼ぶための箱
    private final class ModelBox {
        var model: SkyAlbumReviewViewModel?
    }

    /// 高信頼度の空の p02 と、判定し直しの印がある p05（どちらも確認の画面に出ている）
    private static let droppingRecords: [SkyPhotoRecord] = [
        Apply.added(1), SkyFixture.record(2, SkyFixture.judged(.sky, highConfidence: true)), Apply.excluded(3),
        SkyFixture.record(5, SkyFixture.judged(.sky, highConfidence: true), needsRejudge: true),
    ]

    /// 差分が p05 を判定し終え、p04 を判定している間に act を流す台
    private func diffStage(_ act: @escaping SkyAlbumDiffAct) throws -> SkyAlbumDiffStage {
        // 期待は使わない（この場面は、結果を直に見る）
        let unused = SkyAlbumDiffOutcome(state: .off, record: Diff.trace(state: Diff.state(1), records: []), calls: [])
        return try XCTUnwrap(SkyAlbumDiffJudgeScript.makeStage(SkyAlbumDiffJudgeScene(
            label: "F3", records: Self.droppingRecords, highConfidence: [5], onFetch: [2: act], expected: unused
        )))
    }

    /// 2 枚続けて「入れない」を押したら、まだ書き始めてもいない 2 枚目も、自動では入らない
    func testAutoAddSkipsPhotosBeingDropped() async throws {
        let box = ModelBox()
        let stage = try diffStage { stage in
            guard let model = box.model else {
                return
            }
            stage.keep(model.drop(SkyFixture.photo(2)))
            stage.keep(model.drop(SkyFixture.photo(5)))
            await stage.untilStopped()
        }
        let model = SkyAlbumReviewViewModel(coordinator: stage.coordinator, configuredAlbumTitle: Apply.decidedTitle)
        box.model = model
        await wait(model.open())

        await stage.diff()
        await stage.drain()

        XCTAssertEqual(SkyAlbumShownScript.added(stage.library), [], "「入れない」を押した写真が自動で入っている")
        let records = try await stage.store.records(.ids([SkyFixture.photo(2), SkyFixture.photo(5)]))
        XCTAssertEqual(records.map(\.membership), [.none, .none])
        XCTAssertEqual(records.map(\.reviewChoice), [.dropped, .dropped])
    }

    /// 陽性対照：押したことを先に知らせず、書き込みだけを順に呼ぶ作り（直す前と同じ）では、2 枚目の p05 が自動で入る
    func testAutoAddSkipsPhotosBeingDroppedPositiveControlWithoutNotice() async throws {
        let stage = try diffStage { stage in
            stage.launch("外す") { coordinator in
                _ = await coordinator.recordReviewChoice(.dropped, for: SkyFixture.photo(2))
                _ = await coordinator.recordReviewChoice(.dropped, for: SkyFixture.photo(5))
            }
            await stage.untilStopped()
        }
        await stage.diff()
        await stage.drain()

        XCTAssertEqual(SkyAlbumShownScript.added(stage.library), [Apply.photos(5)], "知らせない作りでは入るはず（場面が効いていない）")
    }

    /// 「入れない」を書き終えたら、覚えは残らない（元に戻した写真は、次の差分で自動で入る）
    func testAutoAddResumesAfterDropIsUndone() async throws {
        let stage = try diffStage { _ in }
        let model = SkyAlbumReviewViewModel(coordinator: stage.coordinator, configuredAlbumTitle: Apply.decidedTitle)
        await wait(model.open())
        await wait(model.drop(SkyFixture.photo(5)))
        await wait(model.undo(SkyFixture.photo(5)))

        await stage.diff()
        await stage.drain()

        XCTAssertEqual(SkyAlbumShownScript.added(stage.library), [Apply.photos(5)])
    }

    // MARK: - F4 オフとオンの順

    /// オフのすぐ後にオンを押したら、オンで終わる
    func testEnablingRightAfterDisablingEndsEnabled() async throws {
        let stage = await openedStage(records: [Apply.plain(1)], photos: Apply.photos(1))
        let coordinator = stage.coordinator
        // 主スレッドの Task は作った順に始まる。オフが止める知らせを待つ間に、オンが来る形
        let disabling = Task { await coordinator.setEnabled(false) }
        let enabling = Task { await coordinator.setEnabled(true) }
        await wait(disabling)
        await wait(enabling)

        let state = try await stage.store.loadState()
        XCTAssertTrue(state.settings.isEnabled, "後に押したオンが、先に押したオフに負けている")
    }

    // MARK: - F10・F11 もう一度渡さない

    /// 同じ名前の一覧を出していないときの選択は、何も呼ばない
    func testChooseAlbumWithoutChoicesDoesNothing() async {
        let stage = await openedStage(records: [Apply.plain(1)], photos: Apply.photos(1), state: Apply.noAlbumState)
        let calls = stage.library.calls
        await wait(stage.model.chooseAlbum(.createNew))

        XCTAssertEqual(stage.library.calls, calls)
        XCTAssertFalse(stage.model.finished)
        XCTAssertFalse(stage.model.isConfirming)
    }

    /// 成功した後の確定は、何も呼ばない
    func testConfirmAfterFinishedDoesNothing() async {
        let stage = await openedStage(records: [Apply.plain(1)], photos: Apply.photos(1))
        await wait(stage.model.confirm())
        XCTAssertTrue(stage.model.finished)
        let calls = stage.library.calls
        await wait(stage.model.confirm())

        XCTAssertEqual(stage.library.calls, calls)
        XCTAssertFalse(stage.model.isConfirming)
    }

    // MARK: - F18 数え直さない

    /// 選択を書いても件数を読まない（読むと失敗するようにしておき、表示が変わらないことで見る）
    func testRecordingChoiceDoesNotRecount() async {
        let stage = await openedStage(records: [Apply.plain(1)], photos: Apply.photos(1))
        let before = stage.coordinator.state
        stage.store.errors.counts = .storeUnreadable
        await wait(stage.model.drop(SkyFixture.photo(1)))

        XCTAssertEqual(stage.coordinator.state, before)
        XCTAssertEqual(stage.model.display, skyList(Review.candidate(1, .dropped)))
        // 陽性対照：件数を読む口は、本当に失敗して表示を変える
        await stage.coordinator.reloadState()
        XCTAssertEqual(stage.coordinator.state, .storeUnavailable(.storeUnreadable))
    }
}
