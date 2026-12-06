//
//  SkyAlbumReviewViewModelPositiveControlTests.swift ⭐️
//  SoramoyouTests
//
//  空写真の自動アルバムの候補の確認の画面の状態の陽性対照（Kiro sky-photo-auto-album タスク15.6）
//
//  - 1 か所だけ壊した ViewModel（FlawedSkyAlbumReviewViewModel＝本物の写し）を、本物と同じ台本（SkyAlbumReviewViewModelTests の
//    G 場面）と 6 マスの表（L 行）に流し、見つけた破れが壊した所の分とぴったり同じで、本物の確かめ（破れが空）が XCTExpectFailure の中で
//    赤になることを見る（SkyRuleTable.assertFlawCaught）。期待の破れ（赤のマス）は、書いた後・流す前に、壊した流れを場面ごとにたどって
//    手で決めた。どの壊し方も、G 場面と L 行の全部に流す（壊していない側の破れが空であることも見る）
//  - 番号は Z84〜Z94（タスク15.6。Z64〜Z83 は係の陽性対照・Z95〜Z96 は最初の画面の陽性対照）
//  - Z84 は、タスク文の指定「閉じたときに選択を捨てる作り」：押しても係で書かず、選択をこの ViewModel のメモリにだけ持つ
//    （閉じると ViewModel ごと消える）。開き直した後と記録で赤になる
//  - 赤の無いマス（G の 42 マス中 25）：G1〜G6 の開いた直後／G1 の操作の後・書けなかった理由・記録／G2 の書けなかった理由・縮小画像／
//    G3 の記録・縮小画像／G4 の全部／G5 の書けなかった理由・記録・開き直した後・縮小画像／G6 の書けなかった理由・縮小画像
//  - 赤の無いマス（L の 12 マス中 8）：L1・L4 の見た目・ボタン／L2・L5 の見た目／L3・L6 のボタン。表が組を全部覆うかの確かめにも、
//    陽性対照は無い
//  - 赤の無いマスは、空どうしの比べ（操作の無い場面の操作の後・縮小画像を読まない場面の縮小画像）か、ここを変える作りを置いていない所
//    （陽性対照が無いので、検証済みとは言わない）。押した順に書くこと（G6）は、順を崩す作りが時間しだいで赤にならないので置いていない
//

import Foundation
@testable import Soramoyou
import UIKit
import XCTest

// MARK: - 壊した ViewModel

/// 1 か所だけ壊した候補の確認の画面の状態（SkyAlbumReviewViewModel の写し。壊していない所は本物と同じ）
@MainActor
final class FlawedSkyAlbumReviewViewModel: SkyAlbumReviewModelUnderTest {
    private typealias Display = SkyAlbumReviewViewModel.Display
    private typealias Candidate = SkyAlbumReviewViewModel.Candidate
    private typealias Cell = SkyAlbumReviewViewModel.Cell

    /// 壊し方
    enum Flaw {
        /// Z84（タスク文の指定・7.8）：押しても係で書かない（選択はこの ViewModel のメモリだけ＝閉じたら捨てる）
        case keepsChoicesInMemory
        /// Z85（要件7.4）：「元に戻す」で書かない（表示だけ未決にする）
        case undoDoesNotWrite
        /// Z86（相談役の指摘で決めた）：書けなかったときに、表示を記録の値に戻さない
        case keepsChoiceOnFailure
        /// Z87（相談役の指摘で決めた）：書けなかった理由を持たない
        case dropsWriteFailure
        /// Z88（相談役の指摘で決めた）：係が何もしなかったときに、表示を記録の値に戻さない
        case keepsChoiceOnSkip
        /// Z89（要件7.1）：空と保留の区画を取り違える（空の区画に保留を、保留の区画に空を出す）
        case swapsSections
        /// Z90（要件7.1）：縮小画像を読まない（いつも nil）
        case skipsThumbnail
        /// Z91（applyPlan と同じ決め方）：空の採った写真を「元に戻す」にする
        case skyAdoptedOffersUndo
        /// Z92（applyPlan と同じ決め方）：保留の外した写真を「元に戻す」にする
        case holdDroppedOffersUndo
        /// Z93（問3：外した写真は薄く）：外した空を薄くしない
        case droppedSkyNotDimmed
        /// Z94（問3：採った写真は印）：採った保留に印を付けない
        case adoptedHoldNotMarked
    }

    private(set) var display: SkyAlbumReviewViewModel.Display = .loading
    private(set) var writeFailure: SkyAlbumError?

    private let flaw: Flaw
    private let coordinator: SkyAlbumCoordinator
    private var openTask: Task<Void, Never>?
    private var lastWrite: Task<Void, Never>?
    private var confirmed: [SkyPhotoID: SkyReviewChoice] = [:]
    private var latestPress: [SkyPhotoID: Int] = [:]
    private var pressCount = 0

    init(flaw: Flaw, coordinator: SkyAlbumCoordinator) {
        self.flaw = flaw
        self.coordinator = coordinator
    }

    /// 壊した ViewModel を作る関数
    static func maker(_ flaw: Flaw) -> SkyAlbumReviewModelFactory {
        { coordinator in
            FlawedSkyAlbumReviewViewModel(flaw: flaw, coordinator: coordinator)
        }
    }

    /// 壊した 6 マスの決め方
    static func decider(_ flaw: Flaw) -> SkyAlbumReviewCellDecider {
        { section, choice in
            cell(flaw, section, choice)
        }
    }

    @discardableResult
    func open() -> Task<Void, Never> {
        if let openTask {
            return openTask
        }
        let coordinator = coordinator
        let task = Task { [weak self] in
            let outcome = await coordinator.reviewCandidates()
            self?.show(outcome)
        }
        openTask = task
        return task
    }

    @discardableResult
    func drop(_ id: SkyPhotoID) -> Task<Void, Never> {
        press(.dropped, for: id)
    }

    @discardableResult
    func adopt(_ id: SkyPhotoID) -> Task<Void, Never> {
        press(.adopted, for: id)
    }

    @discardableResult
    func undo(_ id: SkyPhotoID) -> Task<Void, Never> {
        press(.undecided, for: id)
    }

    func thumbnail(for id: SkyPhotoID, pixelSize: CGSize) async -> UIImage? {
        // Z90：縮小画像を読まない
        if flaw == .skipsThumbnail {
            return nil
        }
        return await coordinator.thumbnail(for: id, pixelSize: pixelSize)
    }

    /// 6 マスの決め方（Z91〜Z94 だけ壊す。ほかは本物の決め方と同じ形）
    static func cell(
        _ flaw: Flaw, _ section: SkyAlbumReviewViewModel.Section, _ choice: SkyReviewChoice
    ) -> SkyAlbumReviewViewModel.Cell {
        switch (section, choice) {
        case (.sky, .dropped):
            // Z93：外した空を薄くしない
            Cell(look: flaw == .droppedSkyNotDimmed ? .plain : .dimmed, action: .undo)
        case (.sky, .adopted) where flaw == .skyAdoptedOffersUndo:
            // Z91：空の採った写真を「元に戻す」にする
            Cell(look: .plain, action: .undo)
        case (.sky, .undecided), (.sky, .adopted):
            Cell(look: .plain, action: .drop)
        case (.hold, .adopted):
            // Z94：採った保留に印を付けない
            Cell(look: flaw == .adoptedHoldNotMarked ? .plain : .marked, action: .undo)
        case (.hold, .dropped) where flaw == .holdDroppedOffersUndo:
            // Z92：保留の外した写真を「元に戻す」にする
            Cell(look: .plain, action: .undo)
        case (.hold, .undecided), (.hold, .dropped):
            Cell(look: .plain, action: .adopt)
        }
    }

    // MARK: - Private Methods

    /// 本物と同じく出す（Z89 は区画を取り違える）
    private func show(_ outcome: SkyReviewReadOutcome) {
        switch outcome {
        case let .read(sky, hold):
            for candidate in sky + hold {
                confirmed[candidate.id] = candidate.choice
            }
            let skyList = sky.map { Candidate(id: $0.id, choice: $0.choice) }
            let holdList = hold.map { Candidate(id: $0.id, choice: $0.choice) }
            display = flaw == .swapsSections ? .list(sky: holdList, hold: skyList) : .list(sky: skyList, hold: holdList)
        case let .notRead(error):
            display = .unavailable(error)
        }
    }

    /// 本物と同じく押す（Z84・Z85 は係で書かない）
    private func press(_ choice: SkyReviewChoice, for id: SkyPhotoID) -> Task<Void, Never> {
        guard contains(id) else {
            return Task {}
        }
        writeFailure = nil
        pressCount += 1
        let number = pressCount
        latestPress[id] = number
        set(choice, for: id)
        // Z84：どの選択も書かない／Z85：「元に戻す」だけ書かない（表示を変えただけで返す）
        if flaw == .keepsChoicesInMemory || (flaw == .undoDoesNotWrite && choice == .undecided) {
            return Task {}
        }
        let previous = lastWrite
        let coordinator = coordinator
        let task = Task { [weak self] in
            await previous?.value
            let outcome = await coordinator.recordReviewChoice(choice, for: id)
            self?.settle(outcome, choice: choice, for: id, press: number)
        }
        lastWrite = task
        return task
    }

    /// 本物と同じく写す（Z86・Z88 は戻さない・Z87 は理由を持たない）
    private func settle(_ outcome: SkyReviewChoiceOutcome, choice: SkyReviewChoice, for id: SkyPhotoID, press: Int) {
        switch outcome {
        case .recorded:
            confirmed[id] = choice
        case .skipped:
            if flaw == .keepsChoiceOnSkip {
                return
            }
        case let .failed(error):
            if flaw != .dropsWriteFailure {
                writeFailure = error
            }
            if flaw == .keepsChoiceOnFailure {
                return
            }
        }
        guard latestPress[id] == press, let value = confirmed[id] else {
            return
        }
        set(value, for: id)
    }

    private func set(_ choice: SkyReviewChoice, for id: SkyPhotoID) {
        guard case let .list(sky, hold) = display else {
            return
        }
        display = .list(sky: Self.replacing(choice, for: id, in: sky), hold: Self.replacing(choice, for: id, in: hold))
    }

    private func contains(_ id: SkyPhotoID) -> Bool {
        guard case let .list(sky, hold) = display else {
            return false
        }
        return (sky + hold).contains { $0.id == id }
    }

    private static func replacing(_ choice: SkyReviewChoice, for id: SkyPhotoID, in list: [Candidate]) -> [Candidate] {
        list.map { $0.id == id ? Candidate(id: $0.id, choice: choice) : $0 }
    }
}

// MARK: - 陽性対照

final class SkyAlbumReviewViewModelPositiveControlTests: XCTestCase {
    private typealias Item = SkyAlbumReviewItem
    private typealias CellItem = SkyAlbumReviewCellItem

    /// 壊した ViewModel を、台本（G 場面）と 6 マスの表（L 行）の全部に流した破れ（台本 → 表の順）
    @MainActor
    private static func problems(_ flaw: FlawedSkyAlbumReviewViewModel.Flaw) async -> [String] {
        let script = await SkyAlbumReviewScript.problems(SkyAlbumReviewScript.allScenes, FlawedSkyAlbumReviewViewModel.maker(flaw))
        return script + SkyAlbumReviewCellTable.problems(FlawedSkyAlbumReviewViewModel.decider(flaw))
    }

    /// 赤のマスを、流し手の破れの文の形にし、台本は場面の順・項目の順、表は行の順・項目の順に並べる（無い番号は、その番号の文を足す）
    private static func broken(scenes marks: [(String, [Item])] = [], cells: [(String, [CellItem])] = []) -> [String] {
        var lines: [String] = []
        let scenes = SkyAlbumReviewScript.allScenes
        for scene in scenes {
            let items = marks.filter { $0.0 == scene.code }.flatMap(\.1)
            for item in Item.allCases where items.contains(item) {
                lines.append(SkyAlbumReviewScript.line(scene, item))
            }
        }
        for (code, _) in marks where !scenes.contains(where: { $0.code == code }) {
            lines.append("台本に無い場面：\(code)")
        }
        let rows = SkyAlbumReviewCellTable.rows
        for row in rows {
            let items = cells.filter { $0.0 == row.code }.flatMap(\.1)
            for item in CellItem.allCases where items.contains(item) {
                lines.append("\(row.label)・\(item.rawValue)：期待と違う")
            }
        }
        for (code, _) in cells where !rows.contains(where: { $0.code == code }) {
            lines.append("表に無い行：\(code)")
        }
        return lines
    }

    /// 陽性対照 Z84（タスク文の指定・要件7.8）：閉じたときに選択を捨てる作り（押しても書かず、メモリだけに持つ）では赤になる
    func testPositiveControlZ84KeepsChoicesInMemoryFails() async {
        let problems = await Self.problems(.keepsChoicesInMemory)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                scenes: [
                    ("G2", [.records, .reopened]), ("G3", [.afterActions, .writeFailure]), ("G5", [.afterActions]),
                    ("G6", [.records]),
                ]
            ),
            "閉じたときに選択を捨てる作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z85（要件7.4）：「元に戻す」で書かない作りでは赤になる
    func testPositiveControlZ85UndoDoesNotWriteFails() async {
        let problems = await Self.problems(.undoDoesNotWrite)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.broken(scenes: [("G2", [.records, .reopened]), ("G6", [.records, .reopened])]),
            "元に戻すで書かない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z86（相談役の指摘で決めた）：書けなかったときに表示を戻さない作りでは赤になる
    func testPositiveControlZ86KeepsChoiceOnFailureFails() async {
        let problems = await Self.problems(.keepsChoiceOnFailure)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.broken(scenes: [("G3", [.afterActions])]), "書けなかったときに戻さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z87（相談役の指摘で決めた）：書けなかった理由を持たない作りでは赤になる
    func testPositiveControlZ87DropsWriteFailureFails() async {
        let problems = await Self.problems(.dropsWriteFailure)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.broken(scenes: [("G3", [.writeFailure])]), "書けなかった理由を持たない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z88（相談役の指摘で決めた）：係が何もしなかったときに表示を戻さない作りでは赤になる
    func testPositiveControlZ88KeepsChoiceOnSkipFails() async {
        let problems = await Self.problems(.keepsChoiceOnSkip)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.broken(scenes: [("G5", [.afterActions])]), "何もしなかったときに戻さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z89（要件7.1）：空と保留の区画を取り違える作りでは赤になる（一覧が空どうしの G5 の開き直した後と、読めない G4 は赤にならない）
    func testPositiveControlZ89SwapsSectionsFails() async {
        let problems = await Self.problems(.swapsSections)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                scenes: [
                    ("G1", [.afterLoad, .reopened]), ("G2", [.afterLoad, .afterActions, .reopened]),
                    ("G3", [.afterLoad, .afterActions, .reopened]), ("G5", [.afterLoad, .afterActions]),
                    ("G6", [.afterLoad, .afterActions, .reopened]),
                ]
            ),
            "空と保留を取り違える作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z90（要件7.1）：縮小画像を読まない作りでは赤になる
    func testPositiveControlZ90SkipsThumbnailFails() async {
        let problems = await Self.problems(.skipsThumbnail)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.broken(scenes: [("G1", [.thumbnails])]), "縮小画像を読まない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z91（applyPlan と同じ決め方）：空の採った写真を「元に戻す」にする作りでは赤になる
    func testPositiveControlZ91SkyAdoptedOffersUndoFails() async {
        let problems = await Self.problems(.skyAdoptedOffersUndo)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.broken(cells: [("L2", [.action])]), "空の採った写真を元に戻すにする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z92（applyPlan と同じ決め方）：保留の外した写真を「元に戻す」にする作りでは赤になる
    func testPositiveControlZ92HoldDroppedOffersUndoFails() async {
        let problems = await Self.problems(.holdDroppedOffersUndo)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.broken(cells: [("L5", [.action])]), "保留の外した写真を元に戻すにする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z93（問3：外した写真は薄く）：外した空を薄くしない作りでは赤になる
    func testPositiveControlZ93DroppedSkyNotDimmedFails() async {
        let problems = await Self.problems(.droppedSkyNotDimmed)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.broken(cells: [("L3", [.look])]), "外した空を薄くしない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z94（問3：採った写真は印）：採った保留に印を付けない作りでは赤になる
    func testPositiveControlZ94AdoptedHoldNotMarkedFails() async {
        let problems = await Self.problems(.adoptedHoldNotMarked)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.broken(cells: [("L6", [.look])]), "採った保留に印を付けない作りでは確かめが失敗するはず"
        )
    }
}
