//
//  SkyAlbumManageViewModelPositiveControlTests.swift ⭐️
//  SoramoyouTests
//
//  空写真の自動アルバムの、追加済みと除外の一覧の画面の状態の陽性対照（Kiro sky-photo-auto-album タスク15.8）
//
//  - 1 か所だけ壊した ViewModel（FlawedSkyAlbumManageViewModel＝本物の写し）を、本物と同じ台本（SkyAlbumManageViewModelTests の
//    M 場面）と決め方の表（T 行）に流し、見つけた破れが壊した所の分とぴったり同じで、本物の確かめ（破れが空）が XCTExpectFailure の中で
//    赤になることを見る（SkyRuleTable.assertFlawCaught）。期待の破れ（赤のマス）は、書いた後・流す前に、壊した流れを場面ごとに
//    たどり直して手で決めた（案の 6. の見込みと違った所は、各テストの注釈に書いた）。どの壊し方も、M 場面と T 行の全部に流す
//    （壊していない側の破れが空であることも見る）
//  - 番号は Z142〜Z150（タスク15.8。Z125〜Z135 は係の陽性対照・Z136〜Z141 は最初の画面の陽性対照）
//  - 壊し方は案の「書く前の決め」の 5.（Claudeが決めた。Z148〜Z150 は相談役の指摘で足した）
//  - 赤の無いマスは、宣言した赤のマスを機械で集めて数えた（タスク15.4 と同じやり方）
//  - 赤の無いマス（M の 104 マス中 68）：M1・M2 の前提・開いた直後・操作の後・窓・閉じる印・記録・外す口の呼び出しの数／
//    M3・M10 の前提・開いた直後・窓・閉じる印／M4 の前提・開いた直後・窓・閉じる印・外す口の呼び出しの数／M5 の前提・開いた直後・窓／
//    M6・M12・M13 の前提・開いた直後・読み終えた後・操作の後・窓・記録・外す口の呼び出しの数／M7 の前提・開いた直後・閉じる印・記録／
//    M8・M9 の前提・開いた直後・記録・外す口の呼び出しの数／M11 の前提・開いた直後・窓・記録・外す口の呼び出しの数
//  - 赤の無いマス（T の 17 マス中 13）：T1・T2（題）／T5・T6（窓の題）／T7〜T13（閉じるか）／T16・T17（読めないときの出すもの）。
//    表が種類と係の状態を全部覆うかの確かめにも、陽性対照は無い
//  - 赤の無いマスは、ほかの場面・行で同じ決め事が赤になるか、ここを変える作りを置いていない所（陽性対照が無いので、検証済みとは言わない）。
//    前提は ViewModel を作る前に整える前置きなので、ViewModel を壊しても変わらない。開いた直後は、どの作りも読み込み中から始める。
//    手の無い場面（M1・M2・M6・M12・M13）の操作の後・窓は空どうしの比べ（[] と []）で、そもそも確かめになっていない。
//    題・窓の題・閉じるか（closes(on:) そのもの）を壊す作りは置いていない（案の 5. に無い）
//

import Combine
import Foundation
@testable import Soramoyou
import XCTest

// MARK: - 壊した ViewModel

/// 1 か所だけ壊した一覧の画面の状態（SkyAlbumManageViewModel の写し。壊していない所は本物と同じ）
@MainActor
final class FlawedSkyAlbumManageViewModel: SkyAlbumManageModelUnderTest {
    private typealias Model = SkyAlbumManageViewModel

    /// 壊し方
    enum Flaw {
        /// Z142（案 4.：操作の後に読み直す）：操作が返った後に読み直さない
        case skipsReload
        /// Z143（案 4.：失敗があれば窓）：操作の失敗の窓を出さない
        case skipsFailure
        /// Z144（案 4.：操作の間の 2 回目は走っている Task を返す）：操作の間に押されても、もう 1 つ係を呼ぶ
        case operatesTwice
        /// Z145（案 4.：係の状態が idle でなくなったら閉じる）：係の状態は作ったときの 1 つだけ受け、その後の変化では閉じない
        case ignoresStateChanges
        /// Z146（案 4.：操作の後の読み直しで 0 枚なら閉じる）：操作の後に 0 枚になっても閉じない
        case keepsOpenWhenEmptied
        /// Z147（案 4.：開いたときの読みの 0 枚では閉じない）：開いた直後の 0 枚でも閉じる
        case closesWhenEmptyOnOpen
        /// Z148（相談役の指摘で Claudeが決めた：今の値も受ける）：作ったときの係の状態を見ない（dropFirst）
        case skipsInitialState
        /// Z149（相談役の指摘で Claudeが決めた）：一覧の種類を取り違えて出す（display(from:kind:) が逆）
        case swapsLists
        /// Z150（相談役の指摘で Claudeが決めた）：操作を取り違える（action(of:) が逆）
        case swapsActions
    }

    private(set) var display: SkyAlbumManageViewModel.Display = .loading
    private(set) var failure: SkyAlbumManageViewModel.Failure?
    private(set) var isOperating = false
    private(set) var shouldClose = false
    let kind: SkyAlbumManageViewModel.Kind

    private let flaw: Flaw
    private let coordinator: SkyAlbumCoordinator
    private var openTask: Task<Void, Never>?
    private var operateTask: Task<Void, Never>?
    private var subscriptions: Set<AnyCancellable> = []

    init(flaw: Flaw, kind: SkyAlbumManageViewModel.Kind, coordinator: SkyAlbumCoordinator) {
        self.flaw = flaw
        self.kind = kind
        self.coordinator = coordinator

        // 本物と同じく係の状態を追う（receive(on:) を付けず、流れてきた値を使う）。
        // Z148 は作ったときの値を受けない（dropFirst）・Z145 は作ったときの値だけを受ける（prefix(1)）
        let states: AnyPublisher<SkyAlbumFeatureState, Never> = if flaw == .skipsInitialState {
            coordinator.$state.dropFirst().eraseToAnyPublisher()
        } else if flaw == .ignoresStateChanges {
            coordinator.$state.prefix(1).eraseToAnyPublisher()
        } else {
            coordinator.$state.eraseToAnyPublisher()
        }
        states
            .sink { [weak self] state in
                MainActor.assumeIsolated {
                    self?.follow(state: state)
                }
            }
            .store(in: &subscriptions)
    }

    /// 壊した ViewModel を作る関数
    static func maker(_ flaw: Flaw) -> SkyAlbumManageModelFactory {
        { coordinator, kind in
            FlawedSkyAlbumManageViewModel(flaw: flaw, kind: kind, coordinator: coordinator)
        }
    }

    /// 壊した決め方（Z149 は出すもの・Z150 は操作だけ壊す。題・窓の題・閉じるかは本物の決め方をそのまま使う）
    static func decider(_ flaw: Flaw) -> SkyAlbumManageRuleDecider {
        { input in
            switch input {
            case let .title(kind):
                .key(Model.title(of: kind))
            case let .action(kind):
                .action(decideAction(flaw, kind))
            case let .failureTitle(kind):
                .key(Model.failureTitle(of: kind))
            case let .closes(state):
                .closes(Model.closes(on: state))
            case let .display(outcome, kind):
                .display(decideDisplay(flaw, outcome, kind))
            }
        }
    }

    /// 本物と同じく 1 枚の操作を決める（Z150 は取り違える）
    static func decideAction(_ flaw: Flaw, _ kind: SkyAlbumManageViewModel.Kind) -> SkyAlbumManageViewModel.Action {
        let swaps = flaw == .swapsActions
        switch kind {
        case .added:
            // Z150：追加済みの一覧で「候補に戻す」にする
            return swaps ? .restore : .remove
        case .excluded:
            // Z150：除外の一覧で「アルバムから外す」にする
            return swaps ? .remove : .restore
        }
    }

    /// 本物と同じく出すものを決める（Z149 は種類の並びを取り違える）
    static func decideDisplay(
        _ flaw: Flaw, _ outcome: SkyManageReadOutcome, _ kind: SkyAlbumManageViewModel.Kind
    ) -> SkyAlbumManageViewModel.Display {
        switch outcome {
        case let .read(added, _, excluded):
            let swaps = flaw == .swapsLists
            switch kind {
            case .added:
                // Z149：追加済みの一覧に除外を出す
                return .list(swaps ? excluded : added)
            case .excluded:
                // Z149：除外の一覧に追加済みを出す
                return .list(swaps ? added : excluded)
            }
        case let .notRead(error):
            return .unavailable(error)
        }
    }

    @discardableResult
    func open() -> Task<Void, Never> {
        if let openTask {
            return openTask
        }
        let coordinator = coordinator
        // Z147：開いたときの読みの 0 枚でも閉じる
        let closesWhenEmpty = flaw == .closesWhenEmptyOnOpen
        let task = Task { [weak self] in
            let outcome = await coordinator.manageLists()
            self?.show(outcome, closesWhenEmpty: closesWhenEmpty)
        }
        openTask = task
        return task
    }

    @discardableResult
    func operate(_ id: SkyPhotoID) -> Task<Void, Never> {
        // Z144：操作の間でも、走っている Task を返さずにもう 1 つ始める
        if let operateTask, flaw != .operatesTwice {
            return operateTask
        }
        guard case let .list(ids) = display, ids.contains(id) else {
            return Task {}
        }
        isOperating = true
        failure = nil
        let action = Self.decideAction(flaw, kind)
        let coordinator = coordinator
        let task = Task { [weak self] in
            let error: SkyAlbumError? = switch action {
            case .remove:
                await coordinator.removeFromAlbum(id)
            case .restore:
                await coordinator.restoreExclusion(id)
            }
            await self?.finishOperate(error)
        }
        operateTask = task
        return task
    }

    // MARK: - Private Methods

    /// 本物と同じく、係の状態が idle でなければ閉じる印を立てる（下ろさない）
    private func follow(state: SkyAlbumFeatureState) {
        if Model.closes(on: state) {
            shouldClose = true
        }
    }

    /// 本物と同じく操作の後を写す（Z143 は窓を出さない・Z142 は読み直さない・Z146 は 0 枚でも閉じない）
    private func finishOperate(_ error: SkyAlbumError?) async {
        isOperating = false
        operateTask = nil
        guard !shouldClose else {
            return
        }
        // Z143：窓を出さない
        if let error, flaw != .skipsFailure {
            failure = SkyAlbumManageViewModel.Failure(title: Model.failureTitle(of: kind), reason: error)
        }
        // Z142：読み直さない
        guard flaw != .skipsReload else {
            return
        }
        let outcome = await coordinator.manageLists()
        // Z146：操作の後の読み直しで 0 枚でも閉じない
        show(outcome, closesWhenEmpty: flaw != .keepsOpenWhenEmptied)
    }

    /// 本物と同じく読んだ結果を出す（出すものは decideDisplay で決める＝Z149 だけ取り違える）
    private func show(_ outcome: SkyManageReadOutcome, closesWhenEmpty: Bool) {
        let next = Self.decideDisplay(flaw, outcome, kind)
        display = next
        if closesWhenEmpty, case let .list(ids) = next, ids.isEmpty {
            shouldClose = true
        }
    }
}

// MARK: - 陽性対照

final class SkyAlbumManageViewModelPositiveControlTests: XCTestCase {
    private typealias Item = SkyAlbumManageItem

    /// 壊した ViewModel を、台本（M 場面）と決め方の表（T 行）の全部に流した破れ（台本 → 表の順）
    @MainActor
    private static func problems(_ flaw: FlawedSkyAlbumManageViewModel.Flaw) async -> [String] {
        let script = await SkyAlbumManageScript.problems(SkyAlbumManageScript.allScenes, FlawedSkyAlbumManageViewModel.maker(flaw))
        return script + SkyAlbumManageRuleTable.problems(FlawedSkyAlbumManageViewModel.decider(flaw))
    }

    /// 赤のマスを、流し手の破れの文の形にし、台本は場面の順・項目の順、表は行の順に並べる（無い番号は、その番号の文を足す）
    private static func broken(scenes marks: [(String, [Item])] = [], rows codes: [String] = []) -> [String] {
        var lines: [String] = []
        let scenes = SkyAlbumManageScript.allScenes
        for scene in scenes {
            let items = marks.filter { $0.0 == scene.code }.flatMap(\.1)
            for item in Item.allCases where items.contains(item) {
                lines.append(SkyAlbumManageScript.line(scene, item))
            }
        }
        for (code, _) in marks where !scenes.contains(where: { $0.code == code }) {
            lines.append("台本に無い場面：\(code)")
        }
        let rows = SkyAlbumManageRuleTable.rows
        lines += rows.filter { codes.contains($0.code) }.map(SkyAlbumManageRuleTable.line)
        for code in codes where !rows.contains(where: { $0.code == code }) {
            lines.append("表に無い行：\(code)")
        }
        return lines
    }

    /// 陽性対照 Z142（案 4.：操作の後に読み直す）：読み直さない作りでは、外した・戻した写真が一覧に残って赤になる。
    /// M5 は 0 枚にならないので閉じる印も赤。M7 は読み直しても一覧が同じ（外せなかった）なので赤にならない。
    /// M8・M9 は閉じる印が先に立って読み直さないので赤にならない
    func testPositiveControlZ142SkipsReloadFails() async {
        let problems = await Self.problems(.skipsReload)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                scenes: [
                    ("M3", [.afterActions]), ("M4", [.afterActions]), ("M5", [.afterActions, .closeMarks]), ("M10", [.afterActions]),
                ]
            ),
            "操作の後に読み直さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z143（案 4.：失敗があれば窓）：窓を出さない作りでは、M7 の窓が赤になる（M8・M9 は閉じるので本物も窓を出さない）
    func testPositiveControlZ143SkipsFailureFails() async {
        let problems = await Self.problems(.skipsFailure)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.broken(scenes: [("M7", [.failures])]), "窓を出さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z144（案 4.：操作の間の 2 回目は走っている Task を返す）：二度押しで 2 回呼ぶ作りでは、M10 の p02 も外れて赤になる。
    /// 2 つの読み直しは、どちらも 2 つの外すの後ろに並ぶので、表示は p03 だけ（追加済みを 3 枚にしたので 0 枚にならず、閉じる印は赤にならない）
    func testPositiveControlZ144OperatesTwiceFails() async {
        let problems = await Self.problems(.operatesTwice)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.broken(scenes: [("M10", [.afterActions, .records, .removeCalls])]),
            "二度押しで 2 回呼ぶ作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z145（案 4.：係の状態が idle でなくなったら閉じる）：作った後の変化で閉じない作りでは、閉じる印が赤になる。
    /// M8・M9 は閉じないので窓も出る（題は種類で決まる・理由は係の返り値）が、読み直しても一覧は同じなので操作の後は赤にならない
    /// （案の 6. の「M8・M9 の操作の後も変わるかはたどり直し」の答え）。M13 は作ったときの値を受けるので赤にならない
    func testPositiveControlZ145IgnoresStateChangesFails() async {
        let problems = await Self.problems(.ignoresStateChanges)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                scenes: [
                    ("M8", [.failures, .closeMarks]), ("M9", [.failures, .closeMarks]), ("M11", [.closeMarks]), ("M12", [.closeMarks]),
                ]
            ),
            "係の状態が変わっても閉じない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z146（案 4.：操作の後の読み直しで 0 枚なら閉じる）：0 枚でも閉じない作りでは、M5 の閉じる印が赤になる
    func testPositiveControlZ146KeepsOpenWhenEmptiedFails() async {
        let problems = await Self.problems(.keepsOpenWhenEmptied)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.broken(scenes: [("M5", [.closeMarks])]), "操作の後に 0 枚でも閉じない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z147（案 4.：開いたときの読みの 0 枚では閉じない）：開いた直後の 0 枚でも閉じる作りでは、M6 の閉じる印が赤になる
    func testPositiveControlZ147ClosesWhenEmptyOnOpenFails() async {
        let problems = await Self.problems(.closesWhenEmptyOnOpen)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.broken(scenes: [("M6", [.closeMarks])]), "開いた直後の 0 枚でも閉じる作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z148（相談役の指摘で Claudeが決めた：今の値も受ける）：作ったときの係の状態を見ない作りでは、M13 の作った直後の閉じる印が
    /// 赤になる（開いた読みで係が .off を流し直すので、読み終えた後には本物と同じく立つ。閉じる印を並びで持つ理由）
    func testPositiveControlZ148SkipsInitialStateFails() async {
        let problems = await Self.problems(.skipsInitialState)
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.broken(scenes: [("M13", [.closeMarks])]), "作ったときの係の状態を見ない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z149（相談役の指摘で Claudeが決めた）：一覧の種類を取り違える作りでは、読み終えた後と、表の読めた行が赤になる。
    /// 取り違えた一覧に押した写真が無いので、操作は何もしない（記録・外す口の呼び出しの数・窓・閉じる印にも出る）。
    /// M5 は取り違えた一覧も空のままなので操作の後は赤にならない。M6（どちらも空）・M12・M13（読めない）は赤にならない
    func testPositiveControlZ149SwapsListsFails() async {
        let problems = await Self.problems(.swapsLists)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                scenes: [
                    ("M1", [.afterLoad]), ("M2", [.afterLoad]), ("M3", [.afterLoad, .afterActions, .records, .removeCalls]),
                    ("M4", [.afterLoad, .afterActions, .records]), ("M5", [.afterLoad, .closeMarks, .records, .removeCalls]),
                    ("M7", [.afterLoad, .afterActions, .failures, .removeCalls]), ("M8", [.afterLoad, .afterActions, .closeMarks]),
                    ("M9", [.afterLoad, .afterActions, .closeMarks]), ("M10", [.afterLoad, .afterActions, .records, .removeCalls]),
                    ("M11", [.afterLoad, .afterActions]),
                ],
                rows: ["T14", "T15"]
            ),
            "一覧の種類を取り違える作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z150（相談役の指摘で Claudeが決めた）：操作を取り違える作りでは、表の操作の行と、操作する場面が赤になる。
    /// 追加済みを「戻す」と、係は除外でないので何もしない。除外を「外す」と、出口は追加済みでないのでアルバムを呼ばずに何もしない
    /// （M4 の外す口の呼び出しの数は 0 どうし）。M7 は窓が出ず、M8・M9 は係が idle のままなので閉じない
    func testPositiveControlZ150SwapsActionsFails() async {
        let problems = await Self.problems(.swapsActions)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                scenes: [
                    ("M3", [.afterActions, .records, .removeCalls]), ("M4", [.afterActions, .records]),
                    ("M5", [.afterActions, .closeMarks, .records, .removeCalls]), ("M7", [.failures, .removeCalls]),
                    ("M8", [.closeMarks]), ("M9", [.closeMarks]), ("M10", [.afterActions, .records, .removeCalls]),
                ],
                rows: ["T3", "T4"]
            ),
            "操作を取り違える作りでは確かめが失敗するはず"
        )
    }
}
