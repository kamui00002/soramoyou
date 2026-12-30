//
//  SkyAlbumModificationDateFlowTests.swift ⭐️
//  SoramoyouTests
//
//  判定し直しを写真の編集日時で絞ることを、係の差分スキャンの流れで確かめる
//  （Kiro sky-photo-auto-album タスク21.5・要件 10.9・10.11）
//
//  - 台は、差分の判定のテスト（SkyAlbumCoordinatorDiffJudgeTests）の物を使う。係・スキャン・出口・規則は本物で、
//    写真ライブラリ・記録・判定器・端末の状態だけが偽物
//  - iPad で見た形（1 枚の出し入れで、アルバムの中身ぜんぶに「更新」が付く）を、偽物の memberUpdates で作る。
//    出る所は、窓の中と、直後の印の後の 2 通りとも流す
//  - 記録を手で置かず、はじめの差分で判定させる（日時を記録に書く道も、同じ流れで通すため）
//

import Foundation
@testable import Soramoyou
import UIKit
import XCTest

@MainActor
final class SkyAlbumModificationDateFlowTests: XCTestCase {
    private typealias Judge = SkyAlbumDiffJudgeScript
    private typealias Diff = SkyAlbumDiffScript

    // MARK: 流れ

    /// 自動で入れた後・1 枚外した後の差分は 1 枚も判定し直さず、編集した写真だけを判定し直す
    func testAlbumWritesDoNotRejudgeOtherMembers() async throws {
        for updates in [FakeSkyMemberUpdates.allMembersInsideWindow, .allMembersAfterWindow] {
            let stage = try makeStage(updates)

            // はじめの 4 枚を判定し、4 枚とも空のアルバムへ自動で入れる
            let first = await judged(stage)
            XCTAssertEqual(first, [1, 2, 3, 4], "\(updates)：はじめの判定")
            XCTAssertEqual(members(stage), [1, 2, 3, 4], "\(updates)：4 枚とも入る（空振りしないための前提）")
            let afterFirst = await judged(stage)
            XCTAssertEqual(afterFirst, [], "\(updates)：4 枚を入れた後")

            // 新しい 1 枚を自動で入れる：ほかの 4 枚にも更新が付く
            insert(5, into: stage)
            let second = await judged(stage)
            XCTAssertEqual(second, [5], "\(updates)：新しい 1 枚の判定")
            XCTAssertEqual(members(stage), [1, 2, 3, 4, 5], "\(updates)：5 枚目も入る")
            let afterAdding = await judged(stage)
            XCTAssertEqual(afterAdding, [], "\(updates)：1 枚を入れた後")

            // そらもようで 1 枚外す：残りの 4 枚にも更新が付く
            let failure = await stage.coordinator.removeFromAlbum(SkyFixture.photo(1))
            XCTAssertNil(failure, "\(updates)：外せる")
            XCTAssertEqual(members(stage), [2, 3, 4, 5], "\(updates)：1 枚だけ外れる")
            let afterRemoving = await judged(stage)
            XCTAssertEqual(afterRemoving, [], "\(updates)：1 枚を外した後")

            // 守る側：写真アプリで編集した写真（日時が変わる）は、今までどおり 1 回だけ判定し直す
            stage.library.editPhotos([SkyFixture.photo(3)])
            let afterEditing = await judged(stage)
            XCTAssertEqual(afterEditing, [3], "\(updates)：編集した 1 枚だけ")
            let settled = await judged(stage)
            XCTAssertEqual(settled, [], "\(updates)：編集の次の回")

            // 判定し直した写真の日時も新しくなっている：もう 1 枚外しても、編集した 3 を判定し直さない
            // （判定し直しても日時を書かない作りは、ここで赤になる）
            let secondFailure = await stage.coordinator.removeFromAlbum(SkyFixture.photo(2))
            XCTAssertNil(secondFailure, "\(updates)：もう 1 枚外せる")
            XCTAssertEqual(members(stage), [3, 4, 5], "\(updates)：もう 1 枚だけ外れる")
            let afterSecondRemoving = await judged(stage)
            XCTAssertEqual(afterSecondRemoving, [], "\(updates)：編集の後にもう 1 枚外した後")
        }
    }

    // MARK: 編集日時を読めないとき

    /// 編集日時の直前に許可が下がったら、何も書かずに終わる。許可が戻れば、編集した写真を次の回で判定し直す
    func testUnreadableDatesWriteNothing() async throws {
        let problems = try await interruptedProblems { stage in stage.library.authorization = .limited }
        XCTAssertEqual(problems, [])
    }

    /// 編集日時の直前に背面へ回っても同じ
    func testBackgroundBeforeDatesWritesNothing() async throws {
        let problems = try await interruptedProblems { stage in stage.coordinator.handleEnteredBackground() }
        XCTAssertEqual(problems, [])
    }

    /// 陽性対照：許可の不足を空の日時に直す作りでは、印を立てて変更履歴の印も進めてしまう
    func testUnreadableDatesPositiveControlEmptyDates() async throws {
        let problems = try await interruptedProblems(wrap: { parts in
            parts.replacing(reader: EmptyDatesReader(base: parts.reader))
        }, effect: { stage in stage.library.authorization = .limited })
        XCTExpectFailure("読めない日時を空にする作りでは「破れなし」の確かめが失敗するはず") {
            XCTAssertEqual(problems, [])
        }
        XCTAssertTrue(problems.contains("何か書いた"), "見つけた破れ：\(problems)")
    }

    /// 写真 3 を編集し、編集日時を読む直前に effect を起こした回の、決まりを破った点を集める
    private func interruptedProblems(
        wrap: SkyAlbumDiffScript.Wrap = { $0 }, effect: @escaping @MainActor (SkyAlbumDiffStage) async -> Void
    ) async throws -> [String] {
        let stage = try makeStage(.writtenOnly, wrap: wrap)
        _ = await judged(stage)
        _ = await judged(stage)
        stage.library.editPhotos([SkyFixture.photo(3)])
        let before = await SkyAlbumCoordinatorRecordTrace.of(stage.store)
        let reads = stage.library.modificationDateReads.count
        stage.library.setModificationDatesHook { @MainActor [weak stage] in
            guard let stage else {
                return
            }
            await effect(stage)
        }
        var problems: [String] = []
        let interrupted = await judged(stage)
        if !interrupted.isEmpty { problems.append("判定した") }
        // 日時を読むのは、更新が出た写真 3 だけ（この行が無いと、読む前に止まっていても緑になる）
        if Array(stage.library.modificationDateReads.dropFirst(reads)) != [[SkyFixture.photo(3)]] {
            problems.append("日時を読む写真が違う")
        }
        let after = await SkyAlbumCoordinatorRecordTrace.of(stage.store)
        if after != before { problems.append("何か書いた") }

        stage.library.setModificationDatesHook(nil)
        stage.library.authorization = .authorized
        let resumed = await judged(stage)
        if resumed != [3] { problems.append("次の回で編集した写真を判定し直さない") }
        return problems
    }

    // MARK: 道具

    /// 記録の無い写真 1〜4 と、空の専用アルバム。どの写真も高信頼度の空と判定され、端数のある編集日時を持つ
    private func makeStage(
        _ updates: FakeSkyMemberUpdates, wrap: SkyAlbumDiffScript.Wrap = { $0 }
    ) throws -> SkyAlbumDiffStage {
        let scene = SkyAlbumDiffJudgeScene(
            label: "編集日時", photos: [4, 3, 2, 1], records: [], highConfidence: Set(1 ... 5), albums: [Diff.album()],
            // 期待は使わない（回ごとに判定した写真を、このファイルで見る）
            expected: SkyAlbumDiffOutcome(state: .off, record: Diff.trace(state: Diff.state(1), records: []), calls: [])
        )
        let stage = try XCTUnwrap(Judge.makeStage(scene, wrap: wrap))
        stage.library.memberUpdates = updates
        for number in 1 ... 4 {
            stage.library.setModificationDates([SkyFixture.photo(number): editedAt(number)])
        }
        return stage
    }

    /// 写真の編集日時の見本（写真ごとに違う・端数あり）
    private func editedAt(_ number: Int) -> Date {
        SkyFixture.date(TimeInterval(number) * 10 + 0.123)
    }

    /// 新しい写真を撮る（編集日時つき）
    private func insert(_ number: Int, into stage: SkyAlbumDiffStage) {
        stage.library.setModificationDates([SkyFixture.photo(number): editedAt(number)])
        stage.library.insertPhotos([SkyFixture.photo(number)])
    }

    /// 差分スキャンを 1 回流し、その回に判定用の画像を取り出した写真の番号を返す（番号の順）
    private func judged(_ stage: SkyAlbumDiffStage) async -> [Int] {
        let before = stage.library.calls.count
        await stage.diff()
        return stage.library.calls.dropFirst(before).compactMap { call in
            guard case let .classificationImage(id, _, _) = call else {
                return nil
            }
            return number(of: id)
        }.sorted()
    }

    /// 専用アルバムの今の中身の番号
    private func members(_ stage: SkyAlbumDiffStage) -> [Int]? {
        stage.library.members(of: SkyFixture.album(1))?.compactMap(number(of:)).sorted()
    }

    /// 見本の写真の番号（1〜9。ほかの写真は無い）
    private func number(of id: SkyPhotoID) -> Int? {
        (1 ... 9).first { SkyFixture.photo($0) == id }
    }
}

// MARK: - 陽性対照の部品

/// 編集日時を読めなかったとき、投げずに空を返す
private struct EmptyDatesReader: SkyPhotoLibraryReading {
    let base: any SkyPhotoLibraryReading

    func scanTargets(scope: SkyScanScope) async throws -> [SkyPhotoID] {
        try await base.scanTargets(scope: scope)
    }

    func existingIDs(among ids: Set<SkyPhotoID>) async throws -> Set<SkyPhotoID> {
        try await base.existingIDs(among: ids)
    }

    func modificationDates(of ids: Set<SkyPhotoID>) async throws -> [SkyPhotoID: Date] {
        await (try? base.modificationDates(of: ids)) ?? [:]
    }

    func classificationImage(for id: SkyPhotoID, longSide: Int, acceptsDegraded: Bool) async -> SkyImageFetchOutcome {
        await base.classificationImage(for: id, longSide: longSide, acceptsDegraded: acceptsDegraded)
    }

    func thumbnail(for id: SkyPhotoID, pixelSize: CGSize) async -> UIImage? {
        await base.thumbnail(for: id, pixelSize: pixelSize)
    }
}
