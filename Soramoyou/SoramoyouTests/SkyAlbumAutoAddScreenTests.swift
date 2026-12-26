//
//  SkyAlbumAutoAddScreenTests.swift ⭐️
//  SoramoyouTests
//
//  空写真の自動アルバムの、自動追加のスイッチと、自動で入れた写真の表示のテスト（Kiro sky-photo-auto-album タスク21.4・
//  要件3.8・11.1・11.2・11.8〜11.12）
//
//  - 見る物は 3 つ：件数の画面の中身（スイッチと件数の行）・スイッチを押したときの最初の画面の状態・追加済みの一覧の見出し分け
//  - 台は、差分の判定のテスト（SkyAlbumDiffJudgeScript.makeStage）の物を使う。本物の係に、本物の ViewModel を載せる
//  - 台の設定と判定の版は、スイッチを出す形。押す場面では、押す前にスイッチが出ていることを前提として見る（出ていなければ空振り）
//  - 陽性対照は、残る形では置いていない（手で壊して赤を確かめた結果は tasks.md の 21.4 に書く）
//  - 限り：
//    - 画面の部品そのもの（見た目・読み上げ・ずれ・保存の間にスイッチを押せないこと）は、このテストでは流れない
//    - 初回の前・判定中・記録が読めない・アルバムが消えた画面にスイッチが無いことは、今ある件数の表（H 行）の操作の期待が見ている
//

import Combine
import Foundation
@testable import Soramoyou
import XCTest

@MainActor
final class SkyAlbumAutoAddScreenTests: XCTestCase {
    private typealias Home = SkyAlbumHomeViewModel
    private typealias Manage = SkyAlbumManageViewModel
    private typealias Table = SkyAlbumHomeOverviewTable
    private typealias Script = SkyAlbumCoordinatorScript
    private typealias Scan = SkyAlbumCoordinatorScanScript
    private typealias Apply = SkyAlbumCoordinatorApplyScript
    private typealias Diff = SkyAlbumDiffScript
    private typealias Judge = SkyAlbumDiffJudgeScript

    // MARK: - 件数の画面の中身

    /// スイッチは一覧の入口の後ろ・「オフにする」の前。アルバムの名前が読めなくても（まだ作っていなくても）出す（3.8・11.1）
    func testSwitchSitsBetweenListsAndDisable() {
        XCTAssertEqual(
            content(Scan.counts(sky: 3, awaitingReview: 1, added: 1, excluded: 1), offersRescan: true).actions,
            [.review, .newPhotos, .rescan, .addedList, .excludedList, .autoAdd, .disable, .erase]
        )
        XCTAssertEqual(content(.zero, albumTitle: nil).actions, [.newPhotos, .autoAdd, .disable, .erase])
    }

    /// 中断した・止まった・判定を組めなかった回の件数の画面でも出す
    func testSwitchShownAfterEveryEnding() {
        let paused = Table.roundProgress(.newPhotos, total: 2, .pausedByUser)
        let stopped = Table.roundProgress(.newPhotos, total: 2, .stopped(nil))
        XCTAssertEqual(content(.zero, ending: .finished).actions, [.newPhotos, .autoAdd, .disable, .erase])
        XCTAssertEqual(content(.zero, ending: .paused(paused)).actions, [.resume(.newPhotos), .autoAdd, .disable, .erase])
        XCTAssertEqual(content(.zero, ending: .stopped(stopped)).actions, [.resume(.newPhotos), .autoAdd, .disable, .erase])
        XCTAssertEqual(content(.zero, ending: .classifierUnavailable).actions, [.newPhotos, .autoAdd, .disable, .erase])
    }

    /// 使えない端末・添え物をまだ読めていない間は出さない（11.2・11.11・11.12）
    func testSwitchHiddenUnlessOffered() {
        XCTAssertEqual(content(.zero, offers: false).actions, [.newPhotos, .disable, .erase])
        func offered(_ details: SkyOverviewDetails?) -> Bool {
            Home.decideExtras(details: details, lastScan: nil, lowPower: false, albumTitle: nil).offersAutoAdd
        }
        XCTAssertFalse(offered(nil))
        XCTAssertFalse(offered(SkyOverviewDetails(storageBytes: 1, hasOtherVersion: false, offersAutoAdd: false)))
        XCTAssertTrue(offered(SkyOverviewDetails(storageBytes: 1, hasOtherVersion: false, offersAutoAdd: true)))
    }

    /// 自動で入れた件数は、スイッチを出す端末なら 0 枚でも、出さない端末なら 1 枚以上で出す。場所はまだ確かめていない写真の次（11.8・11.10）
    func testAutoAddedCountLine() {
        func lines(_ autoAdded: Int, offers: Bool) -> [Home.ScanLine] {
            // 追加済みは自動より多くして、取り違えると数が変わるようにする
            content(Scan.counts(sky: 2, awaitingReview: 1, added: autoAdded + 5, autoAdded: autoAdded), offers: offers).lines
        }
        func expected(_ autoAdded: Int?) -> [Home.ScanLine] {
            var lines: [Home.ScanLine] = [
                .count(.skySectionTitle, 2), .count(.holdSectionTitle, 0), .count(.nonSkyLabel, 0), .count(.pendingLabel, 0),
                .countText(.awaitingReviewCount, 1),
            ]
            if let autoAdded {
                lines.append(.count(.autoAddedCountLabel, autoAdded))
            }
            lines.append(.labeledValue(.albumNameLabel, "わたしの空"))
            lines.append(.albumNameText(.disableNote))
            return lines
        }
        for count in [0, 1, 1234] {
            XCTAssertEqual(lines(count, offers: true), expected(count), "出す端末・\(count) 枚")
        }
        XCTAssertEqual(lines(0, offers: false), expected(nil), "出さない端末・0 枚")
        for count in [1, 1234] {
            XCTAssertEqual(lines(count, offers: false), expected(count), "出さない端末・\(count) 枚")
        }
    }

    // MARK: - スイッチの向き

    /// 最初はオフ。オンにした記録の端末では、開いた画面にも、係が読んだ後に作った画面にも、オンで出る（11.1）
    func testSwitchShowsStoredSetting() async throws {
        let off = try await opened(base: Judge.withoutAutoAdd)
        XCTAssertFalse(off.model.isAutoAddEnabled)

        let stage = try makeStage(base: Diff.on)
        let model = makeModel(stage)
        XCTAssertFalse(model.isAutoAddEnabled, "まだ何も読んでいない")
        await open(model, stage)
        XCTAssertTrue(model.isAutoAddEnabled)
        XCTAssertTrue(makeModel(stage).isAutoAddEnabled, "係が読んだ後に作った画面")
    }

    /// 押したらすぐその向きに見せ、押した向きを 1 回だけ保存する。切り替えの間、ボタンを隠さず、添え物も読み直さない（11.1・11.10）
    func testPressSavesPressedDirection() async throws {
        let (stage, model) = try await opened(base: Judge.withoutAutoAdd)
        let detailsBefore = stage.store.storageBytesReads
        var hidActions = false
        let follower = model.$actionsReady.sink { ready in
            if !ready { hidActions = true }
        }
        for (index, enabled) in [true, false].enumerated() {
            let saving = model.setAutoAdd(enabled)
            XCTAssertEqual(model.isAutoAddEnabled, enabled, "押した直後")
            XCTAssertTrue(model.isSavingAutoAdd, "押した直後")
            await stage.wait(saving)
            XCTAssertEqual(model.isAutoAddEnabled, enabled, "保存の後")
            XCTAssertFalse(model.isSavingAutoAdd, "保存の後")
            let stored = try await stage.store.loadState()
            XCTAssertEqual(stored.settings.isAutoAddEnabled, enabled, "記録")
            XCTAssertEqual(stage.store.commitAttempts, index + 1)
        }
        follower.cancel()
        XCTAssertFalse(hidActions)
        XCTAssertEqual(stage.store.storageBytesReads, detailsBefore)
    }

    /// 切り替えの間に逆の向きを押しても、係を 2 回呼ばない（同じ向きだと、係が同じ値を書かないので見分けられない）
    func testSecondPressWhileSavingIsIgnored() async throws {
        let (stage, model) = try await opened(base: Judge.withoutAutoAdd)
        let first = model.setAutoAdd(true)
        let second = model.setAutoAdd(false)
        XCTAssertTrue(model.isAutoAddEnabled, "2 回目を押した直後")
        await stage.wait(first)
        await stage.wait(second)
        await stage.drain()
        XCTAssertTrue(model.isAutoAddEnabled)
        let stored = try await stage.store.loadState()
        XCTAssertTrue(stored.settings.isAutoAddEnabled)
        XCTAssertEqual(stage.store.commitAttempts, 1)
    }

    /// 保存に失敗したら、記録に書けない画面になり、押した向きは残らない
    func testSaveFailureRestoresDirection() async throws {
        let (stage, model) = try await opened(base: Judge.withoutAutoAdd)
        stage.store.errors.commit = .saveFailed
        await stage.wait(model.setAutoAdd(true))
        XCTAssertEqual(stage.store.commitAttempts, 1)
        XCTAssertEqual(model.display, .storeUnavailable(.saveFailed))
        XCTAssertFalse(model.isAutoAddEnabled)
        XCTAssertFalse(model.isSavingAutoAdd)
    }

    /// 本機能をオフ→オンにしても前の向きのまま。記録を消すとオフに戻る
    func testDirectionAfterDisableAndErase() async throws {
        let (stage, model) = try await opened(base: Diff.on)
        XCTAssertTrue(model.isAutoAddEnabled, "開いた後")
        await model.disable()
        XCTAssertEqual(model.display, .intro)
        await model.enable()
        try await stage.wait(XCTUnwrap(model.detailsTask))
        XCTAssertTrue(model.overviewExtras.offersAutoAdd)
        XCTAssertTrue(model.isAutoAddEnabled, "オフ→オンの後")
        await model.eraseRecords()
        XCTAssertEqual(model.display, .intro)
        XCTAssertFalse(model.isAutoAddEnabled, "消した後")
    }

    /// 件数の画面を出したまま差分が 1 枚入れると、数だけが変わり、行もボタンも増えない。外すと数が戻る（11.8・11.9）
    func testDiffUnderOverviewChangesOnlyNumber() async throws {
        let (stage, model) = try await opened(base: Diff.on, photos: [3, 2, 1], highConfidence: [5])
        let before = try shownContent(model)
        XCTAssertTrue(before.lines.contains(.count(.autoAddedCountLabel, 0)))
        var hidActions = false
        let follower = model.$actionsReady.sink { ready in
            if !ready { hidActions = true }
        }
        stage.library.insertPhotos([5, 4].map(SkyFixture.photo))
        await stage.diff()
        await stage.drain()

        XCTAssertEqual(
            model.display,
            .overview(Scan.counts(sky: 5, awaitingReview: 2, added: 2, autoAdded: 1, excluded: 1), ending: nil)
        )
        let after = try shownContent(model)
        XCTAssertTrue(after.lines.contains(.count(.autoAddedCountLabel, 1)))
        XCTAssertEqual(after.lines.count, before.lines.count)
        XCTAssertEqual(after.actions, before.actions)
        XCTAssertFalse(hidActions)
        follower.cancel()

        let failure = await stage.coordinator.removeFromAlbum(SkyFixture.photo(5))
        XCTAssertNil(failure)
        XCTAssertTrue(try shownContent(model).lines.contains(.count(.autoAddedCountLabel, 0)))
    }

    // MARK: - 追加済みの一覧の見出し分け

    /// 自動が上、確かめた分が下で、どちらも新しい順。自動が無ければ見出しなし。除外の一覧は分けない（11.9）
    func testSectionsOfList() {
        func sections(_ ids: [Int], auto: Set<Int>, _ kind: Manage.Kind = .added) -> [Manage.Section] {
            Manage.sections(of: ids.map(SkyFixture.photo), autoAdded: Set(auto.map(SkyFixture.photo)), kind: kind)
        }
        func section(_ title: SkyAlbumCopy.Key?, _ ids: Int...) -> Manage.Section {
            Manage.Section(title: title, ids: ids.map(SkyFixture.photo))
        }
        XCTAssertEqual(
            sections([9, 8, 4, 2], auto: [2, 8]), [section(.autoAddedSectionTitle, 8, 2), section(.confirmedSectionTitle, 9, 4)]
        )
        XCTAssertEqual(sections([8, 4], auto: [4, 8]), [section(.autoAddedSectionTitle, 8, 4)], "自動だけ")
        XCTAssertEqual(sections([8, 4], auto: []), [section(nil, 8, 4)], "手だけ")
        XCTAssertEqual(sections([8, 4], auto: [5]), [section(nil, 8, 4)], "一覧に無い自動の写真")
        XCTAssertEqual(sections([8, 4], auto: [4], .excluded), [section(nil, 8, 4)], "除外の一覧")
        XCTAssertEqual(sections([], auto: []), [section(nil)], "0 枚")
    }

    /// 幅 320 だけ 2 列（3 列だと「アルバムから外す」が切れる）。幅 375 以上は、確認の画面と同じ 3 列のまま
    func testColumnCountOfList() {
        XCTAssertEqual([320, 375, 402, 440, 1024].map { SkyAlbumManageView.columnCount(width: $0) }, [2, 3, 3, 3, 3])
    }

    /// 自動の写真を外すと見出しの中から消え、自動の最後の 1 枚を外しても、確かめた分が残れば閉じない（9.2・11.9）
    func testRemovingAutoAddedPhotos() async throws {
        let stage = try makeStage(
            base: Diff.on, photos: [4, 3, 2, 1], records: [Apply.added(1), Apply.autoAdded(2), Apply.added(3), Apply.autoAdded(4)],
            albums: [Diff.album(1, 2, 3, 4)]
        )
        await stage.coordinator.reloadState()
        let model = Manage(kind: .added, coordinator: stage.coordinator, configuredAlbumTitle: Script.albumTitle)
        await stage.wait(model.open())
        XCTAssertEqual(try shownSections(model), [[4, 2], [3, 1]].map { $0.map(SkyFixture.photo) })

        await stage.wait(model.operate(SkyFixture.photo(4)))
        XCTAssertEqual(try shownSections(model), [[2], [3, 1]].map { $0.map(SkyFixture.photo) })
        await stage.wait(model.operate(SkyFixture.photo(2)))
        XCTAssertEqual(try shownSections(model), [[3, 1].map(SkyFixture.photo)])
        XCTAssertFalse(model.shouldClose)
        XCTAssertNil(model.failure)
    }

    // MARK: - 道具

    /// 見たい画面が出ていない（飛ばさずに失敗させる）
    private struct UnexpectedDisplay: Error {
        let name: String
    }

    /// 件数の画面の中身（既定は、スイッチを出す端末・名前が読めている）
    private func content(
        _ counts: SkyRecordCounts, ending: Home.ScanEnding? = nil, offersRescan: Bool = false, albumTitle: String? = "わたしの空",
        offers: Bool = true
    ) -> Home.ScanContent {
        Home.overviewContent(
            counts, ending: ending, applied: nil,
            extras: Table.extras(offersRescan: offersRescan, albumTitle: albumTitle, offersAutoAdd: offers)
        )
    }

    /// 今の画面に出している中身
    private func shownContent(_ model: Home) throws -> Home.ScanContent {
        guard case let .overview(counts, ending) = model.display else {
            throw UnexpectedDisplay(name: "\(model.display)")
        }
        return Home.overviewContent(counts, ending: ending, applied: model.lastApplied, extras: model.overviewExtras)
    }

    /// 今の一覧の区画ごとの写真
    private func shownSections(_ model: Manage) throws -> [[SkyPhotoID]] {
        guard case let .list(ids) = model.display else {
            throw UnexpectedDisplay(name: "\(model.display)")
        }
        return Manage.sections(of: ids, autoAdded: model.autoAdded, kind: model.kind).map(\.ids)
    }

    private func makeStage(
        base: SkyAlbumStoreState, photos: [Int] = [3, 2, 1], records: [SkyPhotoRecord] = SkyAlbumDiffJudgeScript.records,
        highConfidence: Set<Int> = [], albums: [SkyAlbumCoordinatorApplyAlbum] = [SkyAlbumDiffScript.album(1)]
    ) throws -> SkyAlbumDiffStage {
        // expected は場面の型が求めるだけで、ここでは比べない
        try XCTUnwrap(
            Judge.makeStage(
                SkyAlbumDiffJudgeScene(
                    label: "自動追加の画面", base: base, photos: photos, records: records, highConfidence: highConfidence,
                    albums: albums, expected: Judge.markedOnly
                )
            )
        )
    }

    private func makeModel(_ stage: SkyAlbumDiffStage) -> Home {
        Home(coordinator: stage.coordinator, configuredAlbumTitle: Script.albumTitle, conditions: FakeSkyDeviceConditions())
    }

    /// 画面を開き、添え物まで読み終える
    private func open(_ model: Home, _ stage: SkyAlbumDiffStage) async {
        await stage.wait(model.open())
        if let details = model.detailsTask {
            await stage.wait(details)
        }
    }

    /// 開き終えた画面（前提：件数の画面で、ボタンとスイッチが出ていて、まだ何も保存していない）
    private func opened(
        base: SkyAlbumStoreState, photos: [Int] = [3, 2, 1], highConfidence: Set<Int> = []
    ) async throws -> (stage: SkyAlbumDiffStage, model: Home) {
        let stage = try makeStage(base: base, photos: photos, highConfidence: highConfidence)
        let model = makeModel(stage)
        await open(model, stage)
        XCTAssertEqual(model.display, .overview(Judge.baseCounts, ending: nil), "前提：件数の画面でない")
        XCTAssertTrue(model.actionsReady, "前提：ボタンが出ていない")
        XCTAssertTrue(model.overviewExtras.offersAutoAdd, "前提：スイッチが出ていない")
        XCTAssertEqual(stage.store.commitAttempts, 0, "前提：もう保存している")
        return (stage, model)
    }
}
