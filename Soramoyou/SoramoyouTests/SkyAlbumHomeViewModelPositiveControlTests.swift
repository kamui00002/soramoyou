//
//  SkyAlbumHomeViewModelPositiveControlTests.swift ⭐️
//  SoramoyouTests
//
//  空写真の自動アルバムの最初の画面の状態の陽性対照（Kiro sky-photo-auto-album タスク15.1 の後半・タスク15.2）
//
//  - 1 か所だけ壊した ViewModel（FlawedSkyAlbumHomeViewModel＝本物の写し）を、本物と同じ台本（SkyAlbumHomeViewModelTests の
//    N 場面）と許可の表（P 行・C 行）に流し、見つけた破れが壊した所の分とぴったり同じで、本物の確かめ（破れが空）が
//    XCTExpectFailure の中で赤になることを見る（SkyRuleTable.assertFlawCaught）。期待の破れ（赤のマス）は、書いた後・流す前に、
//    壊した流れを場面ごとにたどって手で決めた。どの壊し方も、N 場面と表の両方に流す（壊していない側の破れが空であることも見る）
//  - 番号は Z14〜Z22（タスク15.1 の後半）と Z24〜Z30（タスク15.2）。Z1〜Z13 は 15.1 の前半、Z23 は 15.1 の問7（係の陽性対照）
//  - 赤の無いマス（N の 112 マス中 64）：前提の 14 マス全部（ViewModel を作る前に整える前置きなので、ViewModel を壊しても変わらない）・
//    N1 の読みの途中・操作の後・名前・アルバムを読んだ回数・許可を求めた回数／N2 の読みの途中・名前・アルバムを読んだ回数／
//    N3 の読み終えた後・操作の後・許可を求めた回数／N4 の読み終えた後・操作の後・許可を求めた回数／
//    N5 の読みの途中・読み終えた後・許可を求めた回数／N6 の読みの途中・読み終えた後・操作の後・許可を求めた回数／
//    N7〜N9 の読みの途中・名前・アルバムを読んだ回数／N10〜N12 の読みの途中・名前・アルバムを読んだ回数・許可を求めた回数／
//    N13 の読みの途中・操作の後・名前・アルバムを読んだ回数・許可を求めた回数／N14 の読みの途中・名前・アルバムを読んだ回数
//  - 赤の無いマス（表の 17 マス中 9）：C1 の題・文／C2 の題・文・操作／C3 の題・操作／C4 の題・文。
//    C 行が種類を全部覆うかの確かめにも、陽性対照は無い
//  - 赤の無いマスは、ほかの場面・行で同じ決め事が赤になるか、ここを変える作りを置いていない所（陽性対照が無いので、検証済みとは言わない）。
//    このうち、読みを止めない場面（N1・N2・N5〜N14）の「読みの途中」と、操作の無い場面（N1・N3・N4・N6・N13）の「操作の後」は、
//    どちらも空どうしの比べ（nil と nil・[] と []）で、そもそも確かめになっていない。
//    N13 の名前・アルバムを読んだ回数（全写真でなければ開いたときにアルバムを読まない）は係の決め事で、ViewModel を壊しても変わらない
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
        /// Z20（要件4.1・4.3）：「オンにする」の後に、全写真の許可も求める（理由の画面を飛ばす）
        case requestsPermissionOnEnable
        /// Z21（問3）：「オフにする」の後、読み終わりの印を下ろして読み込み中に戻す
        case resetsLoadedOnDisable
        /// Z22（問3）：開いたときの読みが終わっても、読み込み中を外さない（読み終わりの印を立てない）
        case neverFinishesLoading
        /// Z24（要件4.1）：未決定でも理由の画面を出さず、仮の表示にする
        case rationaleAsProvisional
        /// Z25（要件4.6・4.9・4.10）：使えない画面の種類を取り違える（限定→拒否・拒否→制限・制限→限定の画面）
        case rotatesUnavailableKinds
        /// Z26（要件4.2）：「続ける」で係を呼ばない（許可を求めない）
        case continueDoesNothing
        /// Z27（安全側）：全写真の許可を、理由の画面にする
        case authorizedAsRationale
        /// Z28（要件4.10）：制限の画面に「設定アプリを開く」を出す
        case restrictedOffersSettings
        /// Z29（要件4.9）：拒否の画面に、限定の理由を出す
        case deniedShowsLimitedReason
        /// Z30（要件4.2）：理由の画面に「続ける」を出さない
        case rationaleWithoutContinue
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

    /// 壊した表示の決め方（許可の表に渡す）
    nonisolated static func tableDisplay(_ flaw: Flaw) -> SkyAlbumHomeDisplayDecider {
        { state, hasLoaded in
            FlawedSkyAlbumHomeViewModel.decideDisplay(flaw, state: state, hasLoaded: hasLoaded)
        }
    }

    /// 壊した中身の決め方（許可の表に渡す）
    nonisolated static func tableContent(_ flaw: Flaw) -> SkyAlbumHomeContentDecider {
        { kind in
            FlawedSkyAlbumHomeViewModel.permissionContent(flaw, kind)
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

    func continueToPermission() async {
        if flaw == .continueDoesNothing {
            // Z26 は係を呼ばない
            return
        }
        await coordinator.requestPermissionFromExplanation()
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

    /// 出すものの決め方（Z14・Z15 と、許可の写しの Z24・Z25・Z27 だけ壊す。ほかは本物の決め方と同じ形）
    private static func decideDisplay(
        _ flaw: Flaw, state: SkyAlbumFeatureState, hasLoaded: Bool
    ) -> SkyAlbumHomeViewModel.Display {
        if flaw == .alwaysWaitsForRead, !hasLoaded {
            // Z14 は、状態によらず読み終わりまで読み込み中
            return .loading
        }
        switch state {
        case .off:
            // Z15 は読み終わりを待たずに説明
            return hasLoaded || flaw == .neverWaits ? .intro : .loading
        case let .needsPermission(authorization):
            guard let kind = permissionDisplay(flaw, for: authorization) else {
                return .provisional
            }
            return .permission(kind)
        case .readyForInitialScan, .scanning, .idle, .albumMissing, .storeUnavailable:
            return .provisional
        }
    }

    /// 許可の画面の種類の決め方（Z24・Z25・Z27 だけ壊す。ほかは本物の決め方）
    private static func permissionDisplay(
        _ flaw: Flaw, for authorization: SkyLibraryAuthorization
    ) -> SkyAlbumHomeViewModel.PermissionDisplay? {
        switch (flaw, authorization) {
        case (.rationaleAsProvisional, .notDetermined):
            // Z24 は理由の画面を出さない
            nil
        case (.rotatesUnavailableKinds, .limited):
            // Z25 は使えない画面の種類を 1 つずつずらす
            .denied
        case (.rotatesUnavailableKinds, .denied):
            .restricted
        case (.rotatesUnavailableKinds, .restricted):
            .limited
        case (.authorizedAsRationale, .authorized):
            // Z27 は全写真でも理由の画面
            .rationale
        default:
            SkyAlbumHomeViewModel.permissionDisplay(for: authorization)
        }
    }

    /// 許可の画面の中身の決め方（Z28・Z29・Z30 だけ壊す。ほかは本物の決め方）
    private static func permissionContent(
        _ flaw: Flaw, _ kind: SkyAlbumHomeViewModel.PermissionDisplay
    ) -> SkyAlbumHomeViewModel.PermissionContent {
        let real = SkyAlbumHomeViewModel.permissionContent(kind)
        switch (flaw, kind) {
        case (.restrictedOffersSettings, .restricted):
            // Z28 は制限でも設定アプリの操作を出す
            return SkyAlbumHomeViewModel.PermissionContent(
                title: real.title, lines: real.lines, actions: [.openSettings, .disable]
            )
        case (.deniedShowsLimitedReason, .denied):
            // Z29 は拒否の画面に限定の理由を出す
            return SkyAlbumHomeViewModel.PermissionContent(
                title: real.title, lines: [.text(.limitedReason), .text(.settingsHowTo)], actions: real.actions
            )
        case (.rationaleWithoutContinue, .rationale):
            // Z30 は理由の画面に「続ける」を出さない
            return SkyAlbumHomeViewModel.PermissionContent(
                title: real.title, lines: real.lines, actions: [.disable]
            )
        default:
            return real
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
    private typealias ContentItem = SkyAlbumHomeContentItem
    private typealias Table = SkyAlbumHomePermissionTable

    // MARK: - 道具

    /// 壊した ViewModel を N 場面に流した破れと、壊した決め方を許可の表に流した破れ（この順につなぐ）
    private static func problems(_ flaw: FlawedSkyAlbumHomeViewModel.Flaw) async -> [String] {
        let script = await SkyAlbumHomeScript.problems(
            SkyAlbumHomeScript.allScenes, FlawedSkyAlbumHomeViewModel.maker(flaw)
        )
        let table = await Table.problems(
            display: FlawedSkyAlbumHomeViewModel.tableDisplay(flaw),
            content: FlawedSkyAlbumHomeViewModel.tableContent(flaw)
        )
        return script + table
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

    /// 許可の表の赤のマスを、流し手の破れの文の形にし、P 行・C 行の順・項目の順に並べる（表に無い番号は、その番号の文を足す）
    /// - Parameters:
    ///   - display: 赤になる P 行の番号
    ///   - content: 赤になる C 行の番号と項目
    private static func tableBroken(display: [String] = [], content: [(String, [ContentItem])] = []) -> [String] {
        var lines: [String] = []
        for row in Table.displayRows where display.contains(row.code) {
            lines.append(Table.displayLine(row))
        }
        for row in Table.contentRows {
            let items = content.filter { $0.0 == row.code }.flatMap(\.1)
            for item in ContentItem.allCases where items.contains(item) {
                lines.append(Table.contentLine(row, item))
            }
        }
        for code in display where !Table.displayRows.contains(where: { $0.code == code }) {
            lines.append("表に無い行：\(code)")
        }
        for (code, _) in content where !Table.contentRows.contains(where: { $0.code == code }) {
            lines.append("表に無い行：\(code)")
        }
        return lines
    }

    // MARK: - 読み込み中の出し方（問3）

    /// 陽性対照 Z14：係がもう off 以外でも読み終わりまで読み込み中にする作りでは赤になる（スキャン中に開いた N4 だけ。
    /// 許可の表は読み終えた後として流すので、本物と同じ）
    func testPositiveControlZ14AlwaysWaitsForReadFails() async {
        let problems = await Self.problems(.alwaysWaitsForRead)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("N4", [.atOpen, .midRead])),
            "off 以外でも読み終わりを待つ作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z15：開いたときの読みを待たず、off なら初めから説明を出す作りでは赤になる
    /// （作った直後の係は off なので、スキャン中に開いた N4 のほかは、開いた直後に説明が出る）
    func testPositiveControlZ15NeverWaitsFails() async {
        let problems = await Self.problems(.neverWaits)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("N1", [.atOpen]),
                ("N2", [.atOpen]),
                ("N3", [.atOpen, .midRead]),
                ("N5", [.atOpen]),
                ("N6", [.atOpen]),
                ("N7", [.atOpen]),
                ("N8", [.atOpen]),
                ("N9", [.atOpen]),
                ("N10", [.atOpen]),
                ("N11", [.atOpen]),
                ("N12", [.atOpen]),
                ("N13", [.atOpen]),
                ("N14", [.atOpen])
            ),
            "読みを待たない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z16：係の状態の変化を追わない作りでは赤になる（操作の後も表示が変わらない。操作のある場面だけ）
    func testPositiveControlZ16IgnoresStateChangesFails() async {
        let problems = await Self.problems(.ignoresStateChanges)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("N2", [.afterActions]),
                ("N5", [.afterActions]),
                ("N7", [.afterActions]),
                ("N8", [.afterActions]),
                ("N9", [.afterActions]),
                ("N10", [.afterActions]),
                ("N11", [.afterActions]),
                ("N12", [.afterActions]),
                ("N14", [.afterActions])
            ),
            "係の状態の変化を追わない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z21：「オフにする」の後に読み込み中へ戻す作りでは赤になる（オフにする N5・N14）
    func testPositiveControlZ21ResetsLoadedOnDisableFails() async {
        let problems = await Self.problems(.resetsLoadedOnDisable)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("N5", [.afterActions]), ("N14", [.afterActions])),
            "オフの後に読み込み中へ戻す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z22：開いたときの読みが終わっても読み込み中を外さない作りでは赤になる
    /// （off のまま読み終えた場面は読み込み中に残り、オフで off に戻る N5・N14 は読み込み中になる。
    /// off 以外になれば購読でその画面に変わるので、N3・N4・N6・N13 と、オンの後の表示は本物と同じ）
    func testPositiveControlZ22NeverFinishesLoadingFails() async {
        let problems = await Self.problems(.neverFinishesLoading)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("N1", [.afterLoad]),
                ("N2", [.afterLoad]),
                ("N5", [.afterActions]),
                ("N7", [.afterLoad]),
                ("N8", [.afterLoad]),
                ("N9", [.afterLoad]),
                ("N10", [.afterLoad]),
                ("N11", [.afterLoad]),
                ("N12", [.afterLoad]),
                ("N14", [.afterLoad, .afterActions])
            ),
            "読み込み中を外さない作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 開いたときの読み（タスク14.4 の申し送り）

    /// 陽性対照 Z17：開いたときに reloadState を呼ぶ作りでは赤になる（アルバムを読まないので、今の名前が入らない。
    /// N3 はアルバムの読みを待つ上限がたってから読むので、読みはもう終わっていて仮の表示になる。
    /// 記録の無い場面と、全写真でない N13 は、比べてもアルバムを読まないので本物と同じ）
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

    /// 陽性対照 Z19：名前をいつも設定の決まった名前にする作りでは赤になる（写真アプリで名前を変えたアルバムを読む場面。
    /// N13 はアルバムを読まないので本物と同じ）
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

    /// 陽性対照 Z20：「オンにする」の後に全写真の許可も求める作りでは赤になる
    /// （未決定でオンにする場面は、理由の画面を飛ばして答えの画面になる。N7〜N9 は「続ける」ではもう求めないので回数は同じ。
    /// 限定・拒否・制限の端末は、係が求めないので本物と同じ）
    func testPositiveControlZ20RequestsPermissionOnEnableFails() async {
        let problems = await Self.problems(.requestsPermissionOnEnable)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("N2", [.afterActions, .permissionRequests]),
                ("N7", [.afterActions]),
                ("N8", [.afterActions]),
                ("N9", [.afterActions]),
                ("N14", [.afterActions, .permissionRequests])
            ),
            "オンで許可も求める作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 許可の画面（タスク15.2）

    /// 陽性対照 Z24：未決定でも仮の表示にする作りでは赤になる（理由の画面が出るはずの所と、P1）
    func testPositiveControlZ24RationaleAsProvisionalFails() async {
        let problems = await Self.problems(.rationaleAsProvisional)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("N2", [.afterActions]),
                ("N7", [.afterActions]),
                ("N8", [.afterActions]),
                ("N9", [.afterActions]),
                ("N13", [.afterLoad]),
                ("N14", [.afterActions])
            ) + Self.tableBroken(display: ["P1"]),
            "理由の画面を出さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z25：使えない画面の種類を取り違える作りでは赤になる（限定・拒否・制限の画面が出る所と、P2〜P4）
    func testPositiveControlZ25RotatesUnavailableKindsFails() async {
        let problems = await Self.problems(.rotatesUnavailableKinds)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("N8", [.afterActions]),
                ("N9", [.afterActions]),
                ("N10", [.afterActions]),
                ("N11", [.afterActions]),
                ("N12", [.afterActions])
            ) + Self.tableBroken(display: ["P2", "P3", "P4"]),
            "使えない画面の種類を取り違える作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z26：「続ける」で係を呼ばない作りでは赤になる（「続ける」を押す N7〜N9。理由の画面のまま・求めた回数 0）
    func testPositiveControlZ26ContinueDoesNothingFails() async {
        let problems = await Self.problems(.continueDoesNothing)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("N7", [.afterActions, .permissionRequests]),
                ("N8", [.afterActions, .permissionRequests]),
                ("N9", [.afterActions, .permissionRequests])
            ),
            "続けるで許可を求めない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z27：全写真を理由の画面にする作りでは赤になる（係は全写真で needsPermission にしないので、P5 だけ）
    func testPositiveControlZ27AuthorizedAsRationaleFails() async {
        let problems = await Self.problems(.authorizedAsRationale)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.tableBroken(display: ["P5"]),
            "全写真で理由の画面を出す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z28：制限の画面に「設定アプリを開く」を出す作りでは赤になる（C4 の操作だけ。N 場面は表示の種類しか見ない）
    func testPositiveControlZ28RestrictedOffersSettingsFails() async {
        let problems = await Self.problems(.restrictedOffersSettings)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.tableBroken(content: [("C4", [.actions])]),
            "制限で設定アプリの操作を出す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z29：拒否の画面に限定の理由を出す作りでは赤になる（C3 の文だけ）
    func testPositiveControlZ29DeniedShowsLimitedReasonFails() async {
        let problems = await Self.problems(.deniedShowsLimitedReason)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.tableBroken(content: [("C3", [.lines])]),
            "拒否に限定の理由を出す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z30：理由の画面に「続ける」を出さない作りでは赤になる（C1 の操作だけ）
    func testPositiveControlZ30RationaleWithoutContinueFails() async {
        let problems = await Self.problems(.rationaleWithoutContinue)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.tableBroken(content: [("C1", [.actions])]),
            "理由の画面に続けるを出さない作りでは確かめが失敗するはず"
        )
    }
}
