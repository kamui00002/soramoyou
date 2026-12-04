//
//  SkyAlbumHomeViewModelPositiveControlTests.swift ⭐️
//  SoramoyouTests
//
//  空写真の自動アルバムの最初の画面の状態の陽性対照（Kiro sky-photo-auto-album タスク15.1 の後半）
//
//  - 1 か所だけ壊した ViewModel（FlawedSkyAlbumHomeViewModel＝本物の写し）を、本物と同じ台本（SkyAlbumHomeViewModelTests の
//    N 場面）に流し、見つけた破れが壊した所の分とぴったり同じで、本物の確かめ（破れが空）が XCTExpectFailure の中で赤になることを
//    見る（SkyRuleTable.assertFlawCaught）。期待の破れ（赤のマス）は、書いた後・流す前に、壊した流れを場面ごとにたどって手で決めた
//  - 番号は Z14〜Z22（15.1 の前半の Z1〜Z13 の続き。どれも今のテストに無い番号）
//  - 赤の無いマス（N の 48 マス中 27）：前提の 6 マス全部（ViewModel を作る前に整える前置きなので、ViewModel を壊しても変わらない）・
//    N1 の読みの途中・操作の後・名前・アルバムを読んだ回数・許可を求めた回数／N2 の読みの途中・名前・アルバムを読んだ回数／
//    N3 の読み終えた後・操作の後・許可を求めた回数／N4 の読み終えた後・操作の後・許可を求めた回数／
//    N5 の読みの途中・読み終えた後・許可を求めた回数／N6 の読みの途中・読み終えた後・操作の後・許可を求めた回数
//  - 赤の無いマスは、ほかの場面で同じ決め事が赤になるか、ここを変える作りを置いていない所（陽性対照が無いので、検証済みとは言わない）。
//    このうち、読みを止めない場面（N1・N2・N5・N6）の「読みの途中」と、操作の無い場面（N1・N3・N4・N6）の「操作の後」は、
//    どちらも空どうしの比べ（nil と nil・[] と []）で、そもそも確かめになっていない
//

import Combine
import Foundation
@testable import Soramoyou
import XCTest

// MARK: - 壊した ViewModel

/// 1 か所だけ壊した最初の画面の状態（SkyAlbumHomeViewModel の写し。壊していない所は本物と同じ）
@MainActor
final class FlawedSkyAlbumHomeViewModel: SkyAlbumHomeModelUnderTest {
    /// 壊し方
    enum Flaw {
        /// Z14（問3）：係がもう off 以外でも、開いたときの読みの終わりまで読み込み中にする
        case alwaysWaitsForRead
        /// Z15（問3）：開いたときの読みを待たず、off なら初めから説明を出す
        case neverWaits
        /// Z16：係の状態の変化を追わない（$state を購読しない。作ったときと読み終わりにだけ決める）
        case ignoresStateChanges
        /// Z17（タスク14.4 の申し送り）：開いたときに refreshOnOpen でなく reloadState を呼ぶ
        case reloadsInsteadOfComparing
        /// Z18（タスク14.4 の申し送り）：開くたびに refreshOnOpen を呼ぶ（1 回だけにしない）
        case comparesOnEveryOpen
        /// Z19（設計の名前の宿題）：名前をいつも設定の決まった名前にする（係の今の名前を見ない）
        case configuredNameOnly
        /// Z20（要件4.1・タスク15.2）：「オンにする」の後に、全写真の許可も求める
        case requestsPermissionOnEnable
        /// Z21（問3）：「オフにする」の後、読み終わりの印を下ろして読み込み中に戻す
        case resetsLoadedOnDisable
        /// Z22（問3）：開いたときの読みが終わっても、読み込み中を外さない（読み終わりの印を立てない）
        case neverFinishesLoading
    }

    private(set) var display: SkyAlbumHomeViewModel.Display
    private(set) var albumName: String

    private let flaw: Flaw
    private let coordinator: SkyAlbumCoordinator
    private let configuredAlbumTitle: String
    private var hasLoaded = false
    private var openTask: Task<Void, Never>?
    private var subscriptions: Set<AnyCancellable> = []

    init(flaw: Flaw, coordinator: SkyAlbumCoordinator, configuredAlbumTitle: String) {
        self.flaw = flaw
        self.coordinator = coordinator
        self.configuredAlbumTitle = configuredAlbumTitle
        display = Self.decideDisplay(flaw, state: coordinator.state, hasLoaded: false)
        albumName = Self.decideAlbumName(flaw, current: coordinator.albumTitle, configured: configuredAlbumTitle)

        // Z16 は状態の変化を購読しない
        if flaw != .ignoresStateChanges {
            coordinator.$state
                .dropFirst()
                .sink { [weak self] state in
                    MainActor.assumeIsolated {
                        self?.follow(state: state)
                    }
                }
                .store(in: &subscriptions)
        }
        coordinator.$albumTitle
            .dropFirst()
            .sink { [weak self] title in
                MainActor.assumeIsolated {
                    self?.follow(albumTitle: title)
                }
            }
            .store(in: &subscriptions)
    }

    /// 壊した作りを作る関数（台本に渡す。作る関数そのものは主アクターの上で呼ばれるので、ここは主アクターに縛らない）
    nonisolated static func maker(_ flaw: Flaw) -> SkyAlbumHomeModelFactory {
        { coordinator, configuredAlbumTitle in
            FlawedSkyAlbumHomeViewModel(flaw: flaw, coordinator: coordinator, configuredAlbumTitle: configuredAlbumTitle)
        }
    }

    @discardableResult
    func open() -> Task<Void, Never> {
        // Z18 は 2 回目も係を呼ぶ
        if flaw != .comparesOnEveryOpen, let openTask {
            return openTask
        }
        let task: Task<Void, Never>
        if flaw == .reloadsInsteadOfComparing {
            // Z17 は開いたときの比較でなく、読み直しを呼ぶ
            let coordinator = coordinator
            task = Task { [weak self] in
                await coordinator.reloadState()
                self?.finishLoading()
            }
        } else {
            let comparing = coordinator.refreshOnOpen()
            task = Task { [weak self] in
                await comparing.value
                self?.finishLoading()
            }
        }
        openTask = task
        return task
    }

    func enable() async {
        await coordinator.setEnabled(true)
        if flaw == .requestsPermissionOnEnable {
            // Z20 はオンにした後に許可も求める
            await coordinator.requestPermissionFromExplanation()
        }
    }

    func disable() async {
        await coordinator.setEnabled(false)
        if flaw == .resetsLoadedOnDisable {
            // Z21 は読み終わりの印を下ろして決め直す
            hasLoaded = false
            display = Self.decideDisplay(flaw, state: coordinator.state, hasLoaded: false)
        }
    }

    private func follow(state: SkyAlbumFeatureState) {
        display = Self.decideDisplay(flaw, state: state, hasLoaded: hasLoaded)
    }

    private func follow(albumTitle: String?) {
        albumName = Self.decideAlbumName(flaw, current: albumTitle, configured: configuredAlbumTitle)
    }

    private func finishLoading() {
        if flaw == .neverFinishesLoading {
            // Z22 は読み終わりの印を立てない
            return
        }
        hasLoaded = true
        display = Self.decideDisplay(flaw, state: coordinator.state, hasLoaded: true)
    }

    /// 出すものの決め方（Z14・Z15 だけ壊す。ほかは本物の決め方）
    private static func decideDisplay(
        _ flaw: Flaw, state: SkyAlbumFeatureState, hasLoaded: Bool
    ) -> SkyAlbumHomeViewModel.Display {
        switch flaw {
        case .alwaysWaitsForRead:
            guard hasLoaded else {
                return .loading
            }
            return state == .off ? .intro : .provisional
        case .neverWaits:
            return state == .off ? .intro : .provisional
        case .ignoresStateChanges, .reloadsInsteadOfComparing, .comparesOnEveryOpen, .configuredNameOnly,
             .requestsPermissionOnEnable, .resetsLoadedOnDisable, .neverFinishesLoading:
            return SkyAlbumHomeViewModel.decideDisplay(state: state, hasLoaded: hasLoaded)
        }
    }

    /// 名前の決め方（Z19 だけ壊す。ほかは本物の決め方）
    private static func decideAlbumName(_ flaw: Flaw, current: String?, configured: String) -> String {
        if flaw == .configuredNameOnly {
            return configured
        }
        return SkyAlbumHomeViewModel.decideAlbumName(current: current, configured: configured)
    }
}

// MARK: - 陽性対照

final class SkyAlbumHomeViewModelPositiveControlTests: XCTestCase {
    private typealias Item = SkyAlbumHomeItem

    // MARK: - 道具

    /// 壊した ViewModel を N 場面に流した破れ
    private static func problems(_ flaw: FlawedSkyAlbumHomeViewModel.Flaw) async -> [String] {
        await SkyAlbumHomeScript.problems(SkyAlbumHomeScript.allScenes, FlawedSkyAlbumHomeViewModel.maker(flaw))
    }

    /// N 場面の赤のマスを、流し手の破れの文の形にし、場面の順・項目の順に並べる（台本に無い番号は、その番号の文を足す）
    private static func broken(_ marks: (String, [Item])...) -> [String] {
        let scenes = SkyAlbumHomeScript.allScenes
        var lines: [String] = []
        for scene in scenes {
            let items = marks.filter { $0.0 == scene.code }.flatMap(\.1)
            for item in Item.allCases where items.contains(item) {
                lines.append(SkyAlbumHomeScript.line(scene, item))
            }
        }
        for (code, _) in marks where !scenes.contains(where: { $0.code == code }) {
            lines.append("台本に無い場面：\(code)")
        }
        return lines
    }

    // MARK: - 読み込み中の出し方（問3）

    /// 陽性対照 Z14：係がもう off 以外でも読み終わりまで読み込み中にする作りでは赤になる（スキャン中に開いた N4 だけ）
    func testPositiveControlZ14AlwaysWaitsForReadFails() async {
        let problems = await Self.problems(.alwaysWaitsForRead)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("N4", [.atOpen, .midRead])),
            "off 以外でも読み終わりを待つ作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z15：開いたときの読みを待たず、off なら初めから説明を出す作りでは赤になる
    /// （作った直後の係は off なので、ON の端末でも開いた直後に説明が出る）
    func testPositiveControlZ15NeverWaitsFails() async {
        let problems = await Self.problems(.neverWaits)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("N1", [.atOpen]),
                ("N2", [.atOpen]),
                ("N3", [.atOpen, .midRead]),
                ("N5", [.atOpen]),
                ("N6", [.atOpen])
            ),
            "読みを待たない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z16：係の状態の変化を追わない作りでは赤になる（オン・オフの後も表示が変わらない）
    func testPositiveControlZ16IgnoresStateChangesFails() async {
        let problems = await Self.problems(.ignoresStateChanges)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("N2", [.afterActions]), ("N5", [.afterActions])),
            "係の状態の変化を追わない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z21：「オフにする」の後に読み込み中へ戻す作りでは赤になる
    func testPositiveControlZ21ResetsLoadedOnDisableFails() async {
        let problems = await Self.problems(.resetsLoadedOnDisable)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("N5", [.afterActions])),
            "オフの後に読み込み中へ戻す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z22：開いたときの読みが終わっても読み込み中を外さない作りでは赤になる
    /// （off のまま読み終えた N1・N2 は読み込み中に残り、N5 はオフで off に戻ると読み込み中になる。
    /// off 以外になれば購読で仮の表示に変わるので、N3・N4・N6 は本物と同じ）
    func testPositiveControlZ22NeverFinishesLoadingFails() async {
        let problems = await Self.problems(.neverFinishesLoading)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("N1", [.afterLoad]),
                ("N2", [.afterLoad]),
                ("N5", [.afterActions])
            ),
            "読み込み中を外さない作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 開いたときの読み（タスク14.4 の申し送り）

    /// 陽性対照 Z17：開いたときに reloadState を呼ぶ作りでは赤になる（アルバムを読まないので、今の名前が入らない。
    /// N3 はアルバムの読みを待つ上限がたってから読むので、読みはもう終わっていて仮の表示になる）
    func testPositiveControlZ17ReloadsInsteadOfComparingFails() async {
        let problems = await Self.problems(.reloadsInsteadOfComparing)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("N3", [.midRead, .albumName, .albumReads]),
                ("N4", [.albumName, .albumReads]),
                ("N5", [.albumName, .albumReads]),
                ("N6", [.albumName, .albumReads])
            ),
            "開いたときに読み直しを呼ぶ作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z18：開くたびに refreshOnOpen を呼ぶ作りでは赤になる（続けて 2 回開いた N6 だけ）
    func testPositiveControlZ18ComparesOnEveryOpenFails() async {
        let problems = await Self.problems(.comparesOnEveryOpen)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("N6", [.albumReads])),
            "開くたびに比べる作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 名前と許可

    /// 陽性対照 Z19：名前をいつも設定の決まった名前にする作りでは赤になる（写真アプリで名前を変えたアルバムがある場面）
    func testPositiveControlZ19ConfiguredNameOnlyFails() async {
        let problems = await Self.problems(.configuredNameOnly)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("N3", [.albumName]),
                ("N4", [.albumName]),
                ("N5", [.albumName]),
                ("N6", [.albumName])
            ),
            "名前をいつも決まった名前にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z20：「オンにする」の後に全写真の許可も求める作りでは赤になる（表示は仮の表示のままなので、許可の回数だけ）
    func testPositiveControlZ20RequestsPermissionOnEnableFails() async {
        let problems = await Self.problems(.requestsPermissionOnEnable)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("N2", [.permissionRequests])),
            "オンで許可も求める作りでは確かめが失敗するはず"
        )
    }
}
