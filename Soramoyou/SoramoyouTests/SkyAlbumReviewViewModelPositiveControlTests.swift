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
//  タスク15.7 で足したこと：
//  - 壊した ViewModel に確定（confirm・chooseAlbum・dismissAlbumChoice・帯・失敗の文）を本物と同じ形で写し、Z112〜Z122 を置いた。
//    新しい作りは G・L・K・M の全部に流す（G・L は赤にならない＝壊していない側の破れが空であることを見る）。
//    今の作り（Z84〜Z94）は G・L のままにして K・M には流さない（流すと 8 項目のたどり直しになり、確定の確かめに役立たない）
//  - 前の書き込みを待ってから確定すること・名前を作ったときに 1 回決めることには、作りを置いていない（待たない作りでも、係の列が押した順に
//    並び、確定は画面の選択を重ねて書くので、記録・表示・呼び出しに違いが出ない見込み。検証済みとは言わない）
//  - K 場面の赤の無いマス・M 行の赤の無い行（M1・M2・M5・M6・M8〜M11・M13・M14）は、ここを変える作りを置いていない
//    （陽性対照が無いので、検証済みとは言わない）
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
        // ここからタスク15.7（G・L・K・M の全部に流す）
        /// Z112（要件8.19）：失敗したら、自動でもう 1 回渡す
        case retriesOnFailure
        /// Z113（12.2 の申し送り）：失敗の件数を、いつも押したときの画面の枚数で出す
        case failureCountsScreen
        /// Z114（問1）：一覧なら 0 枚でも帯を出し、押すと渡す
        case showsBarForZero
        /// Z115（Claudeが決めた）：二度押しで 2 回渡す
        case confirmsTwice
        /// Z116（Claudeが決めた）：確定の間の選択を受ける
        case acceptsChoiceWhileConfirming
        /// Z117（要件8.6・問2）：同じ名前の一覧を出さず、読み直すだけ
        case skipsAlbumChoices
        /// Z118（要件8.6）：選んだアルバムを渡さない（選択を付けずに呼ぶ）
        case dropsChosenAlbum
        /// Z119（問3）：成功しても閉じる印を立てない
        case skipsFinished
        /// Z120（案で利用者が承認：失敗したら一覧を読み直す）：失敗の後に一覧を読み直さない
        case skipsReloadOnFailure
        /// Z121（Claudeが決めた）：作れないときの題を出さない
        case skipsCreateTitle
        /// Z122（案で利用者が承認：失敗の後は「もう一度アルバムに入れる」）：失敗の後も帯のボタンを替えない
        case keepsConfirmButtonAfterFailure
    }

    private(set) var display: SkyAlbumReviewViewModel.Display = .loading
    private(set) var writeFailure: SkyAlbumError?
    private(set) var applyFailure: SkyAlbumReviewViewModel.ApplyFailure?
    private(set) var albumChoices: [SkyAlbumSummary]?
    private(set) var isConfirming = false
    private(set) var finished = false

    private let flaw: Flaw
    private let coordinator: SkyAlbumCoordinator
    private var confirmTask: Task<Void, Never>?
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

    /// 壊した帯と失敗の文の決め方（タスク15.7。Z114・Z121・Z122 だけ壊す）
    static func barDecider(_ flaw: Flaw) -> SkyAlbumReviewBarDecider {
        { input in
            switch input {
            case let .bar(display, failed, confirming):
                .bar(confirmBar(flaw, display, failed: failed, confirming: confirming))
            case let .failure(failure):
                .lines(failureLines(flaw, failure))
            }
        }
    }

    /// 本物と同じく帯を決める（Z114 は 0 枚でも出す・Z122 は失敗の後もボタンを替えない）
    static func confirmBar(
        _ flaw: Flaw, _ display: SkyAlbumReviewViewModel.Display, failed: Bool, confirming: Bool
    ) -> SkyAlbumReviewViewModel.ConfirmBar? {
        guard case let .list(sky, hold) = display else {
            return nil
        }
        let count = SkyAlbumReviewViewModel.addCount(sky: sky, hold: hold)
        guard count >= 1 || flaw == .showsBarForZero else {
            return nil
        }
        let retry = failed && flaw != .keepsConfirmButtonAfterFailure
        return SkyAlbumReviewViewModel.ConfirmBar(
            count: count, button: retry ? .retryAddButton : .confirmAddButton, enabled: !confirming
        )
    }

    /// 本物と同じく失敗の文を決める（Z121 は作れないときの題を出さない）
    static func failureLines(
        _ flaw: Flaw, _ failure: SkyAlbumReviewViewModel.ApplyFailure
    ) -> [SkyAlbumReviewViewModel.FailureLine] {
        var lines: [SkyAlbumReviewViewModel.FailureLine] = []
        if case .createFailed = failure.reason, flaw != .skipsCreateTitle {
            lines.append(.text(.createFailedTitle))
        }
        lines.append(.countText(.addFailedCount, failure.count))
        if let key = SkyAlbumCopy.errorKey(failure.reason) {
            lines.append(.text(key))
        }
        return lines
    }

    var confirmBar: SkyAlbumReviewViewModel.ConfirmBar? {
        Self.confirmBar(flaw, display, failed: applyFailure != nil, confirming: isConfirming)
    }

    @discardableResult
    func confirm() -> Task<Void, Never> {
        startConfirm(albumChoice: nil)
    }

    @discardableResult
    func chooseAlbum(_ choice: SkyAlbumChoice) -> Task<Void, Never> {
        if let confirmTask {
            return confirmTask
        }
        albumChoices = nil
        // Z118：選んだアルバムを渡さない
        return startConfirm(albumChoice: flaw == .dropsChosenAlbum ? nil : choice)
    }

    func dismissAlbumChoice() {
        albumChoices = nil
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

    /// 本物と同じく確定を始める（Z115 は確定の間でももう 1 つ渡す・Z114 は 0 枚でも渡す）
    private func startConfirm(albumChoice: SkyAlbumChoice?) -> Task<Void, Never> {
        if let confirmTask, flaw != .confirmsTwice {
            return confirmTask
        }
        guard case let .list(sky, hold) = display,
              SkyAlbumReviewViewModel.addCount(sky: sky, hold: hold) >= 1 || flaw == .showsBarForZero
        else {
            return Task {}
        }
        isConfirming = true
        applyFailure = nil
        writeFailure = nil
        let previous = lastWrite
        let task = Task { [self] in
            await previous?.value
            await deliver(albumChoice: albumChoice)
        }
        confirmTask = task
        return task
    }

    /// 本物と同じく渡して写す（Z112 は失敗したらもう 1 回渡す・Z114 は 0 枚でも渡す）
    private func deliver(albumChoice: SkyAlbumChoice?) async {
        guard case let .list(sky, hold) = display else {
            endConfirming()
            return
        }
        let count = SkyAlbumReviewViewModel.addCount(sky: sky, hold: hold)
        guard count >= 1 || flaw == .showsBarForZero else {
            endConfirming()
            return
        }
        var choices: [SkyPhotoID: SkyReviewChoice] = [:]
        for candidate in sky + hold {
            choices[candidate.id] = candidate.choice
        }
        var outcome = await coordinator.apply(choices, albumChoice: albumChoice)
        if flaw == .retriesOnFailure, Self.isFailure(outcome) {
            // Z112：利用者が押していないのに、もう 1 回渡す
            outcome = await coordinator.apply(choices, albumChoice: albumChoice)
        }
        endConfirming()
        await receive(outcome, count: count)
    }

    private func endConfirming() {
        isConfirming = false
        confirmTask = nil
    }

    /// 確定の失敗か（渡して入らなかった写真がある・計画の前で止まった）
    private static func isFailure(_ outcome: SkyApplyOutcome) -> Bool {
        switch outcome {
        case let .applied(result, attempted):
            if case .failed = SkyApplyVerdict.of(result, attempted: attempted) {
                return true
            }
            return false
        case .notApplied(.some):
            return true
        case .needsAlbumChoice, .notApplied(.none):
            return false
        }
    }

    /// 本物と同じく結果を写す（Z113・Z117・Z119・Z120 だけ変える）
    private func receive(_ outcome: SkyApplyOutcome, count: Int) async {
        switch outcome {
        case let .needsAlbumChoice(list):
            if flaw == .skipsAlbumChoices {
                // Z117：一覧を出さず、読み直すだけ
                await reload()
            } else {
                albumChoices = list
            }
        case let .applied(result, attempted):
            switch SkyApplyVerdict.of(result, attempted: attempted) {
            case .added:
                // Z119：閉じる印を立てない
                if flaw != .skipsFinished {
                    finished = true
                }
            case let .failed(notAdded, reason):
                // Z113：入らなかった枚数でなく、押したときの画面の枚数
                await fail(count: flaw == .failureCountsScreen ? count : notAdded, reason: reason)
            case .nothing:
                await reload()
            }
        case .notApplied(nil):
            await reload()
        case let .notApplied(error?):
            await fail(count: count, reason: error)
        }
    }

    /// 失敗を持って読み直す（Z120 は読み直さない）
    private func fail(count: Int, reason: SkyAlbumError) async {
        applyFailure = SkyAlbumReviewViewModel.ApplyFailure(count: count, reason: reason)
        if flaw != .skipsReloadOnFailure {
            await reload()
        }
    }

    private func reload() async {
        await show(coordinator.reviewCandidates())
    }

    /// 本物と同じく押す（Z84・Z85 は係で書かない・Z116 は確定の間も受ける）
    private func press(_ choice: SkyReviewChoice, for id: SkyPhotoID) -> Task<Void, Never> {
        guard !isConfirming || flaw == .acceptsChoiceWhileConfirming, contains(id) else {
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

    // MARK: - 確定（タスク15.7。G・L・K・M の全部に流す）

    private typealias ConfirmItem = SkyAlbumReviewConfirmItem

    /// タスク15.7 の壊した ViewModel を、台本（G・K）と表（L・M）の全部に流した破れ（G → L → K → M の順）
    @MainActor
    private static func confirmProblems(_ flaw: FlawedSkyAlbumReviewViewModel.Flaw) async -> [String] {
        let maker = FlawedSkyAlbumReviewViewModel.maker(flaw)
        let review = await SkyAlbumReviewScript.problems(SkyAlbumReviewScript.allScenes, maker)
        let cells = SkyAlbumReviewCellTable.problems(FlawedSkyAlbumReviewViewModel.decider(flaw))
        let confirm = await SkyAlbumReviewConfirmScript.problems(SkyAlbumReviewConfirmScript.allScenes, maker)
        let bars = SkyAlbumReviewBarTable.problems(FlawedSkyAlbumReviewViewModel.barDecider(flaw))
        return review + cells + confirm + bars
    }

    /// K・M の赤のマスを、流し手の破れの文の形にし、場面の順・項目の順、行の順に並べる（G・L には赤を置かない＝空であることを見る。
    /// 無い番号は、その番号の文を足す）
    private static func brokenConfirm(confirm marks: [(String, [ConfirmItem])] = [], bars codes: [String] = []) -> [String] {
        var lines: [String] = []
        let scenes = SkyAlbumReviewConfirmScript.allScenes
        for scene in scenes {
            let items = marks.filter { $0.0 == scene.code }.flatMap(\.1)
            for item in ConfirmItem.allCases where items.contains(item) {
                lines.append(SkyAlbumReviewConfirmScript.line(scene, item))
            }
        }
        for (code, _) in marks where !scenes.contains(where: { $0.code == code }) {
            lines.append("台本に無い場面：\(code)")
        }
        let rows = SkyAlbumReviewBarTable.rows
        lines += rows.filter { codes.contains($0.code) }.map(SkyAlbumReviewBarTable.line)
        for code in codes where !rows.contains(where: { $0.code == code }) {
            lines.append("表に無い行：\(code)")
        }
        return lines
    }

    /// 陽性対照 Z112（要件8.19：確認の表示を断られた写真は自動でやり直さない）：失敗したら自動でもう 1 回渡す作りでは赤になる
    func testPositiveControlZ112RetriesOnFailureFails() async {
        let problems = await Self.confirmProblems(.retriesOnFailure)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenConfirm(confirm: [("K5", [.addCalls]), ("K6", [.addCalls])]),
            "失敗したら自動でやり直す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z113（12.2 の申し送り：失敗の件数は入らなかった写真の数）：いつも画面の枚数で出す作りでは赤になる
    func testPositiveControlZ113FailureCountsScreenFails() async {
        let problems = await Self.confirmProblems(.failureCountsScreen)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenConfirm(confirm: [("K5", [.failures])]), "失敗の件数を画面の枚数で出す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z114（問1：入れる写真が 0 枚なら帯を出さない）：0 枚でも帯を出して渡す作りでは赤になる
    func testPositiveControlZ114ShowsBarForZeroFails() async {
        let problems = await Self.confirmProblems(.showsBarForZero)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenConfirm(
                confirm: [("K8", [.bars]), ("K11", [.pressedBars, .displays, .bars, .records])], bars: ["M3", "M4"]
            ),
            "0 枚でも帯を出す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z115（Claudeが決めた：二度押しで 2 回渡さない）：2 回渡す作りでは、2 回目が何もせず読み直して赤になる
    func testPositiveControlZ115ConfirmsTwiceFails() async {
        let problems = await Self.confirmProblems(.confirmsTwice)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenConfirm(confirm: [("K9", [.displays, .bars])]), "二度押しで 2 回渡す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z116（Claudeが決めた：確定の間は選択を受けない）：受ける作りでは、押した直後の帯と記録が赤になる
    /// （「入れない」の書き込みは確定の後ろに並び、除外になった写真では何もせず表示を戻すので、手の後の表示と帯は本物と同じ）
    func testPositiveControlZ116AcceptsChoiceWhileConfirmingFails() async {
        let problems = await Self.confirmProblems(.acceptsChoiceWhileConfirming)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenConfirm(confirm: [("K10", [.pressedBars, .records])]),
            "確定の間の選択を受ける作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z117（要件8.6・問2）：同じ名前の一覧を出さない作りでは赤になる
    func testPositiveControlZ117SkipsAlbumChoicesFails() async {
        let problems = await Self.confirmProblems(.skipsAlbumChoices)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenConfirm(confirm: [("K2", [.choices]), ("K3", [.choices]), ("K4", [.choices])]),
            "同じ名前の一覧を出さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z118（要件8.6）：選んだアルバムを渡さない作りでは、また一覧が返って赤になる
    func testPositiveControlZ118DropsChosenAlbumFails() async {
        let problems = await Self.confirmProblems(.dropsChosenAlbum)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenConfirm(confirm: [("K2", [.choices, .finished, .records, .addCalls])]),
            "選んだアルバムを渡さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z119（問3：成功したら自分で閉じる）：閉じる印を立てない作りでは赤になる
    func testPositiveControlZ119SkipsFinishedFails() async {
        let problems = await Self.confirmProblems(.skipsFinished)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.brokenConfirm(
                confirm: [("K1", [.finished]), ("K2", [.finished]), ("K9", [.finished]), ("K10", [.finished])]
            ),
            "閉じる印を立てない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z120（案で利用者が承認：失敗したら一覧を読み直す）：読み直さない作りでは、入った写真が一覧に残って赤になる
    func testPositiveControlZ120SkipsReloadOnFailureFails() async {
        let problems = await Self.confirmProblems(.skipsReloadOnFailure)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenConfirm(confirm: [("K5", [.displays, .bars])]), "失敗の後に読み直さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z121（Claudeが決めた：作れないときは題を出す）：題を出さない作りでは赤になる
    func testPositiveControlZ121SkipsCreateTitleFails() async {
        let problems = await Self.confirmProblems(.skipsCreateTitle)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenConfirm(bars: ["M12"]), "作れないときの題を出さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z122（案で利用者が承認：失敗の後は「もう一度アルバムに入れる」）：ボタンを替えない作りでは赤になる
    func testPositiveControlZ122KeepsConfirmButtonAfterFailureFails() async {
        let problems = await Self.confirmProblems(.keepsConfirmButtonAfterFailure)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.brokenConfirm(confirm: [("K5", [.bars]), ("K6", [.bars]), ("K7", [.bars])], bars: ["M7"]),
            "失敗の後もボタンを替えない作りでは確かめが失敗するはず"
        )
    }
}
