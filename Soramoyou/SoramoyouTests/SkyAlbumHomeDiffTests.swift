//
//  SkyAlbumHomeDiffTests.swift ⭐️
//  SoramoyouTests
//
//  空写真の自動アルバムの最初の画面（SkyAlbumHomeViewModel）と、裏で走る差分スキャンをつないだテスト
//  （Kiro sky-photo-auto-album タスク20.1 の段 4）
//
//  - 本物の ViewModel・本物の係・本物の引き金を、偽物の部品につなぐ（台は SkyAlbumDiffTriggerRig）
//  - 場面は G1〜G6
//    - G1 差分の判定の途中で画面を開く：残りの判定を待たずに、件数の画面のボタンが出る
//    - G2 件数の画面を出したまま差分が走る：スキャン中の画面にならず、ボタンも消えず、件数だけが変わる
//    - G3 件数の画面を出したまま裏から戻る：比べ終えたらボタンが出て、3 秒の待ちの後に件数が変わる
//    - G4 差分の判定の途中で「新しい写真を判定」を押す：スキャン中になり、終わりまで進む
//    - G5 差分の比較で、専用アルバムが消えたと分かる：アルバムが消えた画面になる
//    - G6 保存に失敗した画面から差分で件数の画面に戻る・また失敗する：差分と添え物の読みが、呼び合って回り続けない
//  - 差分は、G1・G2・G4〜G6 では係の口を直に呼び、G3 だけ引き金から始める
//  - 陽性対照は、残る形では置いていない（係と ViewModel は包めないため）。手で壊して赤を確かめた結果は tasks.md の 20.1 に書く
//  - 限り：G4 は、押した後にスキャン中になる前、件数の画面が一度戻る（譲った差分が流す件数で、押した後の印が下りるため。
//    その間の 2 回目の押しは係が捨てる）。2026-12-26 に利用者が「今回は直さない」と決めたので、今の順をそのまま期待に書いた。
//    直すときは、この期待を変える
//

import Combine
import Foundation
@testable import Soramoyou
import XCTest

/// 最初の画面と、裏で走る差分スキャン（G1〜G6）
@MainActor
final class SkyAlbumHomeDiffTests: XCTestCase {
    private typealias Script = SkyAlbumDiffTriggerScript
    private typealias Scan = SkyAlbumCoordinatorScanScript

    /// 画面に出したものの種類（続けて同じなら 1 つにまとめる）
    private enum Shown: Equatable {
        case overview, starting, scanning, other
    }

    /// 画面の移り変わりの覚え書き
    @MainActor
    private final class Recorder {
        private(set) var shown: [Shown] = []
        /// 覚え始めてから、ボタンを隠したことがあるか
        private(set) var hidActions = false
        private var subscriptions: Set<AnyCancellable> = []

        init(_ model: SkyAlbumHomeViewModel) {
            model.$display.sink { [weak self] display in
                let next: Shown = switch display {
                case .overview: .overview
                case .starting: .starting
                case .scanning: .scanning
                default: .other
                }
                if self?.shown.last != next {
                    self?.shown.append(next)
                }
            }
            .store(in: &subscriptions)
            model.$actionsReady.sink { [weak self] ready in
                if !ready {
                    self?.hidActions = true
                }
            }
            .store(in: &subscriptions)
        }
    }

    /// 判定の途中の処理の中で入れ、外で読む値
    @MainActor
    private final class Box<Value> {
        var value: Value?
    }

    // MARK: - 場面

    /// G1：差分の判定の途中で開いても、残りの判定を待たずにボタンが出る
    func testOpenDuringDiffShowsActionsBeforeJudgingEnds() async throws {
        let rig = try makeRig(photos: [5, 4, 3, 2, 1])
        let model = makeModel(rig)
        let recorder = Recorder(model)
        let readyWhileJudging = Box<Bool>()
        let lastPhoto = SkyFixture.photo(4)
        // 1 枚目の途中で開く。最後の写真（4）は、並べ直した差分だけが取り出す
        rig.library.setImageFetchHook { @MainActor photo, fetchNumber in
            if fetchNumber == 1 {
                model.open()
                await rig.untilStopped()
            } else if photo == lastPhoto {
                await rig.until { model.actionsReady }
                readyWhileJudging.value = model.actionsReady
            }
        }
        await wait(rig.coordinator.startDiffScan())
        let settled = await rig.settle()
        rig.library.setImageFetchHook(nil)

        XCTAssertTrue(settled)
        XCTAssertEqual(readyWhileJudging.value, true, "判定の途中でボタンが出ていない")
        XCTAssertFalse(recorder.shown.contains(.scanning))
        XCTAssertEqual(model.display, .overview(Script.fullCounts, ending: nil))
        XCTAssertTrue(model.actionsReady)
    }

    /// G2：件数の画面を出したまま差分が走っても、スキャン中にならず、ボタンも消えず、件数だけが変わる
    func testDiffUnderOverviewChangesOnlyCounts() async throws {
        let rig = try makeRig(photos: [3, 2, 1])
        let model = try await openedModel(rig)
        rig.library.insertPhotos([5, 4].map(SkyFixture.photo))
        let recorder = Recorder(model)

        await wait(rig.coordinator.startDiffScan())
        let settled = await rig.settle()

        XCTAssertTrue(settled)
        XCTAssertEqual(rig.log.events, Script.judgedEvents(2), "前提：差分が 2 枚を判定していない")
        XCTAssertEqual(recorder.shown, [.overview])
        XCTAssertFalse(recorder.hidActions, "添え物を読み直して、ボタンを隠した")
        XCTAssertEqual(model.display, .overview(Script.fullCounts, ending: nil))
    }

    /// G3：件数の画面を出したまま裏から戻ると、比べ終えたらボタンが出て、待ちの後の差分で件数が変わる
    func testReturnUnderOverviewComparesThenJudges() async throws {
        let rig = try makeRig(photos: [3, 2, 1])
        // 起動の分の差分を先に済ませる
        await rig.becomeActive()
        await rig.finishWait()
        let model = try await openedModel(rig)

        rig.enterBackground()
        rig.library.insertPhotos([5, 4].map(SkyFixture.photo))
        // App の引き金と、画面の比べ直しが、続けて呼ばれる形
        await rig.becomeActive()
        let comparing = try XCTUnwrap(model.refreshAfterReturn())
        await wait(comparing)
        XCTAssertTrue(model.actionsReady, "比べ終えたのに、ボタンが出ていない")
        XCTAssertEqual(model.display, .overview(Script.baseCounts, ending: nil), "待つ間に件数が変わった")

        await rig.finishWait()
        let settled = await rig.settle()
        XCTAssertTrue(settled)
        XCTAssertEqual(rig.starts, 2)
        XCTAssertEqual(model.display, .overview(Script.fullCounts, ending: nil))
        XCTAssertTrue(model.actionsReady)
    }

    /// G4：差分の判定の途中で「新しい写真を判定」を押すと、スキャン中になり、終わりまで進む
    func testJudgeNewPhotosDuringDiff() async throws {
        let rig = try makeRig(photos: [3, 2, 1])
        let model = try await openedModel(rig)
        rig.library.insertPhotos([5, 4].map(SkyFixture.photo))
        let recorder = Recorder(model)
        let judging = Box<Task<Void, Never>>()
        rig.library.setImageFetchHook { @MainActor _, fetchNumber in
            guard fetchNumber == 1 else {
                return
            }
            judging.value = model.judgeNewPhotos()
            await rig.untilStopped()
        }
        await wait(rig.coordinator.startDiffScan())
        try await wait(XCTUnwrap(judging.value))
        let settled = await rig.settle()
        rig.library.setImageFetchHook(nil)

        XCTAssertTrue(settled)
        // 3 つ目の件数の画面が、頭の「限り」に書いた、一度戻る表示
        XCTAssertEqual(recorder.shown, [.overview, .starting, .overview, .scanning, .overview])
        XCTAssertEqual(rig.coordinator.lastScan, Scan.progress(.newPhotos, total: 2, judged: 2, sky: 2, .completed))
        XCTAssertEqual(model.display, .overview(Script.fullCounts, ending: .finished))
        XCTAssertTrue(model.actionsReady)
    }

    /// G5：差分の比較で専用アルバムが消えたと分かると、アルバムが消えた画面になる
    func testDiffFindsDeletedAlbum() async throws {
        let rig = try makeRig(photos: [3, 2, 1])
        let model = try await openedModel(rig)
        rig.library.deleteAlbum(SkyFixture.album(1))

        await wait(rig.coordinator.startDiffScan())
        let settled = await rig.settle()

        XCTAssertTrue(settled)
        XCTAssertEqual(model.display, .albumMissing)
    }

    /// G6：保存に失敗した画面から差分で件数の画面に戻っても、差分と添え物の読みが呼び合って回り続けない
    func testRecoveryByDiffSettles() async throws {
        try await assertRecovery(failsAgain: false)
    }

    /// G6：戻った後の保存がまた失敗しても、回り続けない
    func testRepeatedFailureByDiffSettles() async throws {
        try await assertRecovery(failsAgain: true)
    }

    private func assertRecovery(failsAgain: Bool, file: StaticString = #filePath, line: UInt = #line) async throws {
        let rig = try makeRig(photos: [3, 2, 1])
        let model = try await openedModel(rig)
        rig.library.editPhotos([SkyFixture.photo(2)])
        rig.store.errors.commit = .saveFailed
        await wait(rig.coordinator.startDiffScan())
        XCTAssertEqual(model.display, .storeUnavailable(.saveFailed), "前提：保存の失敗の画面になっていない", file: file, line: line)

        if !failsAgain {
            rig.store.errors.commit = nil
        }
        let before = albumReads(rig)
        let detailsBefore = rig.store.storageBytesReads
        await wait(rig.coordinator.startDiffScan())
        let settled = await rig.settle()

        XCTAssertTrue(settled, "落ち着かない", file: file, line: line)
        // 差分 1 回と、件数の画面に戻って読む添え物に譲った後の並べ直し 1 回まで
        XCTAssertLessThanOrEqual(albumReads(rig) - before, 2, file: file, line: line)
        // 添え物は、件数の画面に戻った所で読む 1 回まで（記録を読むだけなので、上の回数にも、落ち着くまでの待ちにも出ない）
        let detailsReads = rig.store.storageBytesReads - detailsBefore
        XCTAssertLessThanOrEqual(detailsReads, 1, "添え物の読みが回り続けている", file: file, line: line)
        if failsAgain {
            XCTAssertEqual(model.display, .storeUnavailable(.saveFailed), file: file, line: line)
        } else {
            XCTAssertEqual(model.display, .overview(Script.baseCounts, ending: nil), file: file, line: line)
            XCTAssertTrue(model.actionsReady, file: file, line: line)
        }
    }

    // MARK: - 道具

    private func makeRig(photos: [Int]) throws -> SkyAlbumDiffTriggerRig {
        try XCTUnwrap(SkyAlbumDiffTriggerRig(photos: photos, records: Script.records))
    }

    private func makeModel(_ rig: SkyAlbumDiffTriggerRig) -> SkyAlbumHomeViewModel {
        SkyAlbumHomeViewModel(
            coordinator: rig.coordinator, configuredAlbumTitle: SkyAlbumCoordinatorScript.albumTitle, conditions: rig.conditions
        )
    }

    /// 画面を開き、添え物まで読み終えた ViewModel（件数の画面で、ボタンが出ている）
    private func openedModel(_ rig: SkyAlbumDiffTriggerRig) async throws -> SkyAlbumHomeViewModel {
        let model = makeModel(rig)
        await wait(model.open())
        try await wait(XCTUnwrap(model.detailsTask))
        XCTAssertEqual(model.display, .overview(Script.baseCounts, ending: nil), "前提：件数の画面から始まっていない")
        XCTAssertTrue(model.actionsReady, "前提：ボタンが出ていない")
        return model
    }

    private func wait(_ task: Task<Void, Never>) async {
        await Scan.wait(task, upTo: SkyAlbumCoordinatorScript.streamTimeoutSeconds)
    }

    /// 専用アルバムを読んだ回数（比較 1 回につき 1 回）
    private func albumReads(_ rig: SkyAlbumDiffTriggerRig) -> Int {
        rig.library.calls.filter { call in
            if case .album = call { true } else { false }
        }.count
    }
}
