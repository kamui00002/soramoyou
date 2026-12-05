//
//  SkyAlbumHomeViewModelPositiveControlTests.swift ⭐️
//  SoramoyouTests
//
//  空写真の自動アルバムの最初の画面の状態の陽性対照（Kiro sky-photo-auto-album タスク15.1 の後半・タスク15.2・タスク15.3）
//
//  - 1 か所だけ壊した ViewModel（FlawedSkyAlbumHomeViewModel＝本物の写し）を、本物と同じ台本（SkyAlbumHomeViewModelTests の
//    N 場面）と許可の表（P 行・C 行）と件数の表（D 行・H 行）に流し、見つけた破れが壊した所の分とぴったり同じで、
//    本物の確かめ（破れが空）が XCTExpectFailure の中で赤になることを見る（SkyRuleTable.assertFlawCaught）。期待の破れ（赤のマス）は、
//    書いた後・流す前に、壊した流れを場面ごとにたどって手で決めた。どの壊し方も、N 場面と 2 つの表の全部に流す
//    （壊していない側の破れが空であることも見る）
//  - 番号は Z14〜Z22（タスク15.1 の後半）と Z24〜Z30（タスク15.2）と Z31〜Z45（タスク15.3）。
//    Z1〜Z13 は 15.1 の前半、Z23 は 15.1 の問7（係の陽性対照）
//  - 写しも本物と同じく、状態と最後の回を作ったときに係から写し、あとは購読で流れてきた値と読み終わりの印だけから決める
//    （タスク15.3。読み終わりでも係を読み直さない。読み直すと、購読を壊しても読み終えた後の表示が本物と同じになるため）
//  - 赤の無いマス（N の 180 マス中 103）：前提の 20 マス全部（ViewModel を作る前に整える前置きなので、ViewModel を壊しても変わらない）・
//    N1 の読みの途中・操作の後・名前・アルバムを読んだ回数・許可を求めた回数・消去の失敗／
//    N2 の読みの途中・名前・アルバムを読んだ回数・消去の失敗／N3 の操作の後・許可を求めた回数・消去の失敗／
//    N4 の操作の後・許可を求めた回数・消去の失敗／N5 の読みの途中・許可を求めた回数・消去の失敗／
//    N6 の読みの途中・操作の後・許可を求めた回数・消去の失敗／N7〜N9 の読みの途中・名前・アルバムを読んだ回数・消去の失敗／
//    N10〜N12 の読みの途中・名前・アルバムを読んだ回数・許可を求めた回数・消去の失敗／
//    N13 の読みの途中・操作の後・名前・アルバムを読んだ回数・許可を求めた回数・消去の失敗／
//    N14 の読みの途中・名前・アルバムを読んだ回数・消去の失敗／
//    N15 の読みの途中・操作の後・名前・アルバムを読んだ回数・許可を求めた回数・消去の失敗／
//    N16 の読みの途中・名前・アルバムを読んだ回数・許可を求めた回数・消去の失敗／N17 の読みの途中・許可を求めた回数・消去の失敗／
//    N18 の読みの途中・許可を求めた回数・消去の失敗／N19 の読みの途中・許可を求めた回数／
//    N20 の読みの途中・操作の後・許可を求めた回数・消去の失敗
//  - 赤の無いマス（許可の表の 17 マス中 9）：C1 の題・文／C2 の題・文・操作／C3 の題・操作／C4 の題・文。
//    C 行が種類を全部覆うかの確かめにも、陽性対照は無い
//  - 赤の無いマス（件数の表の 28 マス中 14）：D3・D8・D9・D10 の表示／H1 の題・行／H2 の題・操作／H3 の操作／H4 の題・操作／
//    H5 の操作／H6 の題・操作
//  - 赤の無いマスは、ほかの場面・行で同じ決め事が赤になるか、ここを変える作りを置いていない所（陽性対照が無いので、検証済みとは言わない）。
//    このうち、読みを止めない場面（N1・N2・N5〜N20）の「読みの途中」と、操作の無い場面（N1・N3・N4・N6・N13・N15・N20）の「操作の後」と、
//    記録を消さない場面（N1〜N17・N20）の「消去の失敗」は、どれも空どうしの比べ（nil と nil・[] と []）で、そもそも確かめになっていない。
//    N13 の名前・アルバムを読んだ回数（全写真でなければ開いたときにアルバムを読まない）は係の決め事で、ViewModel を壊しても変わらない。
//    N18 の消去の失敗（消せたら nil）は空どうしではないが、壊し方を置いていない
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
        /// Z16：係の状態の変化を追わない（$state を購読しない。状態の写しは作ったときの値のまま）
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
        /// Z31（要件5.1）：初回の前を、初回の前の画面でなく仮の表示にする
        case readyAsProvisional
        /// Z32（要件5.1）：「写真をスキャン」で係を呼ばない
        case scanDoesNothing
        /// Z33（要件5.14）：「新しい写真を判定」で初回のスキャンを呼ぶ（係は種類が合わないので始めない）
        case newPhotosStartsInitial
        /// Z34（要件5.12）：件数の画面の終わった印を、いつも立てない
        case neverFinished
        /// Z35（要件5.12）：最後の回があれば、回し終えていなくても終わった印を立てる（中断・止まったでも立てる）
        case finishedWhenAnyLastScan
        /// Z36（要件5.12）：係の最後の回の変化を追わない（$lastScan を購読しない。最後の回の写しは作ったときの値のまま）
        case ignoresLastScanChanges
        /// Z37（要件6.4）：判定できなかった理由のうち、途中で止まった（interrupted）の行を出さない
        case dropsInterruptedReason
        /// Z38（要件6.4）：判定できなかった理由を、1 枚以上で絞らない（鍵があれば 0 枚でも出す）
        case showsReasonsWithoutCount
        /// Z39（要件6.3）：iCloud にだけある写真の注を、0 枚でも出す
        case alwaysShowsICloudNote
        /// Z40（要件3.8）：「記録を消す」で係を呼ばない
        case eraseDoesNothing
        /// Z41（要件3.9）：記録を消せなかった失敗を捨てる（持たない）
        case dropsEraseFailure
        /// Z42（要件5.12）：まだ確かめていない写真の文を、0 枚でも出す
        case alwaysShowsAwaitingReview
        /// Z43（要件5.12）：最後の回を回し終えても、件数の画面に「判定が終わりました」の題を出さない
        case neverShowsFinishedTitle
        /// Z44（タスク15.3 で Claudeが決めた）：初回の前の画面にも「記録を消す」を出す
        case readyOffersErase
        /// Z45（要件5.12）：作ったときに係の最後の回を写さない（開き直したときに終わった印が消える）
        case skipsLastScanAtInit
    }

    private(set) var display: SkyAlbumHomeViewModel.Display
    private(set) var albumName: String
    private(set) var eraseFailure: SkyAlbumError?

    private let flaw: Flaw
    private let coordinator: SkyAlbumCoordinator
    private let configuredAlbumTitle: String
    private var followedState: SkyAlbumFeatureState
    private var followedLastScan: SkyScanProgress?
    private var hasLoaded = false
    private var openTask: Task<Void, Never>?
    private var subscriptions: Set<AnyCancellable> = []

    init(flaw: Flaw, coordinator: SkyAlbumCoordinator, configuredAlbumTitle: String) {
        self.flaw = flaw
        self.coordinator = coordinator
        self.configuredAlbumTitle = configuredAlbumTitle
        followedState = coordinator.state
        // Z45 は作ったときに最後の回を写さない
        let firstLastScan = flaw == .skipsLastScanAtInit ? nil : coordinator.lastScan
        followedLastScan = firstLastScan
        display = Self.decideDisplay(flaw, state: coordinator.state, lastScan: firstLastScan, hasLoaded: false)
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
        // Z36 は最後の回の変化を購読しない
        if flaw != .ignoresLastScanChanges {
            coordinator.$lastScan
                .dropFirst()
                .sink { [weak self] lastScan in
                    MainActor.assumeIsolated {
                        self?.follow(lastScan: lastScan)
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

    /// 壊した表示の決め方（許可の表と件数の表に渡す）
    nonisolated static func tableDisplay(_ flaw: Flaw) -> SkyAlbumHomeDisplayDecider {
        { state, lastScan, hasLoaded in
            FlawedSkyAlbumHomeViewModel.decideDisplay(flaw, state: state, lastScan: lastScan, hasLoaded: hasLoaded)
        }
    }

    /// 壊した許可の画面の中身の決め方（許可の表に渡す）
    nonisolated static func tableContent(_ flaw: Flaw) -> SkyAlbumHomeContentDecider {
        { kind in
            FlawedSkyAlbumHomeViewModel.permissionContent(flaw, kind)
        }
    }

    /// 壊した初回の前の画面と件数の画面の中身の決め方（件数の表に渡す・タスク15.3）
    nonisolated static func tableScanContent(_ flaw: Flaw) -> SkyAlbumHomeScanContentDecider {
        { input in
            switch input {
            case .ready:
                FlawedSkyAlbumHomeViewModel.readyContent(flaw)
            case let .overview(counts, finished):
                FlawedSkyAlbumHomeViewModel.overviewContent(flaw, counts, finished: finished)
            }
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
            redecide()
        }
    }

    @discardableResult
    func startInitialScan() -> Task<Void, Never> {
        if flaw == .scanDoesNothing {
            // Z32 は係を呼ばない
            return Task {}
        }
        return coordinator.startScan(.initial)
    }

    @discardableResult
    func judgeNewPhotos() -> Task<Void, Never> {
        // Z33 は初回のスキャンを呼ぶ
        coordinator.startScan(flaw == .newPhotosStartsInitial ? .initial : .newPhotos)
    }

    func eraseRecords() async {
        eraseFailure = nil
        if flaw == .eraseDoesNothing {
            // Z40 は係を呼ばない
            return
        }
        let failure = await coordinator.eraseRecords()
        if flaw == .dropsEraseFailure {
            // Z41 は失敗を持たない
            return
        }
        eraseFailure = failure
    }

    private func follow(state: SkyAlbumFeatureState) {
        followedState = state
        redecide()
    }

    private func follow(lastScan: SkyScanProgress?) {
        followedLastScan = lastScan
        redecide()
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
        redecide()
    }

    private func redecide() {
        display = Self.decideDisplay(flaw, state: followedState, lastScan: followedLastScan, hasLoaded: hasLoaded)
    }

    /// 出すものの決め方（Z14・Z15 と、許可の写しの Z24・Z25・Z27 と、Z31・Z34・Z35 だけ壊す。ほかは本物の決め方と同じ形）
    private static func decideDisplay(
        _ flaw: Flaw, state: SkyAlbumFeatureState, lastScan: SkyScanProgress?, hasLoaded: Bool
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
        case .readyForInitialScan:
            // Z31 は初回の前を仮の表示にする
            return flaw == .readyAsProvisional ? .provisional : .readyToScan
        case let .idle(counts):
            return .overview(counts, finished: finished(flaw, lastScan))
        case .scanning, .albumMissing, .storeUnavailable:
            return .provisional
        }
    }

    /// 終わった印の決め方（Z34・Z35 だけ壊す。ほかは本物の決め方）
    private static func finished(_ flaw: Flaw, _ lastScan: SkyScanProgress?) -> Bool {
        switch flaw {
        case .neverFinished:
            // Z34 はいつも立てない
            false
        case .finishedWhenAnyLastScan:
            // Z35 は最後の回があれば立てる
            lastScan != nil
        default:
            lastScan?.phase == .completed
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

    /// 初回の前の画面の中身の決め方（Z44 だけ壊す。ほかは本物の決め方）
    private static func readyContent(_ flaw: Flaw) -> SkyAlbumHomeViewModel.ScanContent {
        let real = SkyAlbumHomeViewModel.readyContent()
        guard flaw == .readyOffersErase else {
            return real
        }
        // Z44 は初回の前にも「記録を消す」を出す
        return SkyAlbumHomeViewModel.ScanContent(title: real.title, lines: real.lines, actions: [.scan, .disable, .erase])
    }

    /// 件数の画面の中身の決め方（Z37・Z38・Z39・Z42・Z43 だけ壊す。ほかは本物の決め方と同じ形）
    private static func overviewContent(
        _ flaw: Flaw, _ counts: SkyRecordCounts, finished: Bool
    ) -> SkyAlbumHomeViewModel.ScanContent {
        let pendingTotal = counts.pending.values.reduce(0, +)
        var lines: [SkyAlbumHomeViewModel.ScanLine] = [
            .count(.skySectionTitle, counts.sky),
            .count(.holdSectionTitle, counts.hold),
            .count(.nonSkyLabel, counts.nonSky),
            .count(.pendingLabel, pendingTotal),
        ]
        for reason in SkyPendingReason.allCases {
            if flaw == .dropsInterruptedReason, reason == .interrupted {
                // Z37 は途中で止まった理由の行を出さない
                continue
            }
            guard let count = counts.pending[reason] else {
                continue
            }
            // Z38 は 1 枚以上で絞らない（鍵があれば出す）
            if flaw != .showsReasonsWithoutCount, count < 1 {
                continue
            }
            lines.append(.reasonCount(SkyAlbumCopy.pendingReasonKey(reason), count))
        }
        if pendingTotal >= 1 {
            lines.append(.text(.pendingNote))
        }
        // Z39 は iCloud の注をいつも出す
        if flaw == .alwaysShowsICloudNote || (counts.pending[.iCloudOnly] ?? 0) >= 1 {
            lines.append(.text(.iCloudOnlyNote))
        }
        // Z42 はまだ確かめていない写真の文をいつも出す
        if flaw == .alwaysShowsAwaitingReview || counts.awaitingReview >= 1 {
            lines.append(.countText(.awaitingReviewCount, counts.awaitingReview))
        }
        lines.append(.albumNameText(.disableNote))
        // Z43 は終わっても題を出さない
        let title: SkyAlbumCopy.Key? = finished && flaw != .neverShowsFinishedTitle ? .scanFinishedTitle : nil
        return SkyAlbumHomeViewModel.ScanContent(title: title, lines: lines, actions: [.newPhotos, .disable, .erase])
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
    private typealias OverviewTable = SkyAlbumHomeOverviewTable

    // MARK: - 道具

    /// 壊した ViewModel を N 場面に流した破れと、壊した決め方を許可の表・件数の表に流した破れ（この順につなぐ）
    private static func problems(_ flaw: FlawedSkyAlbumHomeViewModel.Flaw) async -> [String] {
        let script = await SkyAlbumHomeScript.problems(
            SkyAlbumHomeScript.allScenes, FlawedSkyAlbumHomeViewModel.maker(flaw)
        )
        let table = await Table.problems(
            display: FlawedSkyAlbumHomeViewModel.tableDisplay(flaw),
            content: FlawedSkyAlbumHomeViewModel.tableContent(flaw)
        )
        let overview = await OverviewTable.problems(
            display: FlawedSkyAlbumHomeViewModel.tableDisplay(flaw),
            content: FlawedSkyAlbumHomeViewModel.tableScanContent(flaw)
        )
        return script + table + overview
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

    /// 件数の表の赤のマスを、流し手の破れの文の形にし、D 行・H 行の順・項目の順に並べる（表に無い番号は、その番号の文を足す・タスク15.3）
    /// - Parameters:
    ///   - display: 赤になる D 行の番号
    ///   - content: 赤になる H 行の番号と項目
    private static func overviewBroken(display: [String] = [], content: [(String, [ContentItem])] = []) -> [String] {
        var lines: [String] = []
        for row in OverviewTable.displayRows where display.contains(row.code) {
            lines.append(OverviewTable.displayLine(row))
        }
        for row in OverviewTable.contentRows {
            let items = content.filter { $0.0 == row.code }.flatMap(\.1)
            for item in ContentItem.allCases where items.contains(item) {
                lines.append(OverviewTable.contentLine(row, item))
            }
        }
        for code in display where !OverviewTable.displayRows.contains(where: { $0.code == code }) {
            lines.append("表に無い行：\(code)")
        }
        for (code, _) in content where !OverviewTable.contentRows.contains(where: { $0.code == code }) {
            lines.append("表に無い行：\(code)")
        }
        return lines
    }

    // MARK: - 読み込み中の出し方（問3）

    /// 陽性対照 Z14：係がもう off 以外でも読み終わりまで読み込み中にする作りでは赤になる（スキャン中に開いた N4 と、
    /// 回し終えた後に開いた N20。2 つの表は読み終えた後として流すので、本物と同じ）
    func testPositiveControlZ14AlwaysWaitsForReadFails() async {
        let problems = await Self.problems(.alwaysWaitsForRead)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("N4", [.atOpen, .midRead]), ("N20", [.atOpen])),
            "off 以外でも読み終わりを待つ作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z15：開いたときの読みを待たず、off なら初めから説明を出す作りでは赤になる
    /// （作った直後の係は off なので、スキャン中に開いた N4 と回し終えた後に開いた N20 のほかは、開いた直後に説明が出る）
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
                ("N14", [.atOpen]),
                ("N15", [.atOpen]),
                ("N16", [.atOpen]),
                ("N17", [.atOpen]),
                ("N18", [.atOpen]),
                ("N19", [.atOpen])
            ),
            "読みを待たない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z16：係の状態の変化を追わない作りでは赤になる（状態の写しが作ったときの off のままなので、読み終えると説明になる。
    /// off 以外になるはずの場面は読み終えた後が、操作で状態が変わる場面は操作の後が赤。オフ・消去で説明に戻る N5・N18 の操作の後と、
    /// 作ったときにもう off 以外だった N4・N20 の開いた直後は本物と同じ）
    func testPositiveControlZ16IgnoresStateChangesFails() async {
        let problems = await Self.problems(.ignoresStateChanges)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("N2", [.afterActions]),
                ("N3", [.afterLoad]),
                ("N4", [.afterLoad]),
                ("N5", [.afterLoad]),
                ("N6", [.afterLoad]),
                ("N7", [.afterActions]),
                ("N8", [.afterActions]),
                ("N9", [.afterActions]),
                ("N10", [.afterActions]),
                ("N11", [.afterActions]),
                ("N12", [.afterActions]),
                ("N13", [.afterLoad]),
                ("N14", [.afterActions]),
                ("N15", [.afterLoad]),
                ("N16", [.afterLoad, .afterActions]),
                ("N17", [.afterLoad, .afterActions]),
                ("N18", [.afterLoad]),
                ("N19", [.afterLoad, .afterActions])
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
    /// （off のまま読み終えた場面は読み込み中に残り、オフ・消去で off に戻る N5・N14・N18 は読み込み中になる。
    /// off 以外になれば購読でその画面に変わるので、ほかの読み終えた後と、オンの後・スキャンの後・消去の失敗の後の表示は本物と同じ）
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
                ("N14", [.afterLoad, .afterActions]),
                ("N18", [.afterActions])
            ),
            "読み込み中を外さない作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 開いたときの読み（タスク14.4 の申し送り）

    /// 陽性対照 Z17：開いたときに reloadState を呼ぶ作りでは赤になる（アルバムを読まないので、今の名前が入らない。
    /// N3 はアルバムの読みを待つ上限がたってから読むので、読みはもう終わっていて件数の画面になる。
    /// N18 は消去で係が名前を消すので、名前は本物と同じ。記録の無い場面・初回の前の場面と、全写真でない N13 は、
    /// 比べてもアルバムを読まないので本物と同じ）
    func testPositiveControlZ17ReloadsInsteadOfComparingFails() async {
        let problems = await Self.problems(.reloadsInsteadOfComparing)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("N3", [.midRead, .albumName, .albumReads]),
                ("N4", [.albumName, .albumReads]),
                ("N5", [.albumName, .albumReads]),
                ("N6", [.albumName, .albumReads]),
                ("N17", [.albumName, .albumReads]),
                ("N18", [.albumReads]),
                ("N19", [.albumName, .albumReads]),
                ("N20", [.albumName, .albumReads])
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

    /// 陽性対照 Z19：名前をいつも設定の決まった名前にする作りでは赤になる（写真アプリで名前を変えたアルバムを読み、名前が残る場面。
    /// N13 はアルバムを読まず、N18 は消去で係が名前を消すので本物と同じ）
    func testPositiveControlZ19ConfiguredNameOnlyFails() async {
        let problems = await Self.problems(.configuredNameOnly)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("N3", [.albumName]),
                ("N4", [.albumName]),
                ("N5", [.albumName]),
                ("N6", [.albumName]),
                ("N17", [.albumName]),
                ("N19", [.albumName]),
                ("N20", [.albumName])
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

    // MARK: - 初回の前の画面・件数の画面（タスク15.3）

    /// 陽性対照 Z31：初回の前を仮の表示にする作りでは赤になる（「続ける」で全写真を許可した N7 の最後・初回の前の端末で開く N15・N16 の
    /// 読み終えた後と、D1・D2。N16 のスキャンの後は件数の画面なので本物と同じ）
    func testPositiveControlZ31ReadyAsProvisionalFails() async {
        let problems = await Self.problems(.readyAsProvisional)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("N7", [.afterActions]),
                ("N15", [.afterLoad]),
                ("N16", [.afterLoad])
            ) + Self.overviewBroken(display: ["D1", "D2"]),
            "初回の前を仮の表示にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z32：「写真をスキャン」で係を呼ばない作りでは赤になる（N16 の操作の後だけ。初回の前の画面のまま）
    func testPositiveControlZ32ScanDoesNothingFails() async {
        let problems = await Self.problems(.scanDoesNothing)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("N16", [.afterActions])),
            "写真をスキャンで係を呼ばない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z33：「新しい写真を判定」で初回のスキャンを呼ぶ作りでは赤になる（N17 の操作の後だけ。係は種類が合わないので始めず、
    /// 最後の回も変えないので、件数 0・終わった印なしの件数の画面のまま）
    func testPositiveControlZ33NewPhotosStartsInitialFails() async {
        let problems = await Self.problems(.newPhotosStartsInitial)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("N17", [.afterActions])),
            "新しい写真を判定で初回を呼ぶ作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z34：終わった印をいつも立てない作りでは赤になる（回し終えた後の件数の画面＝N4 の読み終えた後・N16・N17 の操作の後・
    /// N20 の開いた直後と読み終えた後と、D4）
    func testPositiveControlZ34NeverFinishedFails() async {
        let problems = await Self.problems(.neverFinished)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("N4", [.afterLoad]),
                ("N16", [.afterActions]),
                ("N17", [.afterActions]),
                ("N20", [.atOpen, .afterLoad])
            ) + Self.overviewBroken(display: ["D4"]),
            "終わった印をいつも立てない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z35：最後の回があれば終わった印を立てる作りでは赤になる（中断・止まった回の D5〜D7 だけ。
    /// N 場面の最後の回は、どれも回し終えた回か無しなので本物と同じ）
    func testPositiveControlZ35FinishedWhenAnyLastScanFails() async {
        let problems = await Self.problems(.finishedWhenAnyLastScan)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.overviewBroken(display: ["D5", "D6", "D7"]),
            "中断・止まった回でも終わった印を立てる作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z36：係の最後の回の変化を追わない作りでは赤になる（ViewModel を作った後に回し終えた N4 の読み終えた後・N16・N17 の
    /// 操作の後。回し終えた後に作った N20 は、作ったときに写すので本物と同じ）
    func testPositiveControlZ36IgnoresLastScanChangesFails() async {
        let problems = await Self.problems(.ignoresLastScanChanges)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("N4", [.afterLoad]),
                ("N16", [.afterActions]),
                ("N17", [.afterActions])
            ),
            "最後の回の変化を追わない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z37：途中で止まった理由の行を出さない作りでは赤になる（その理由がある H4・H5 の行だけ）
    func testPositiveControlZ37DropsInterruptedReasonFails() async {
        let problems = await Self.problems(.dropsInterruptedReason)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.overviewBroken(content: [("H4", [.lines]), ("H5", [.lines])]),
            "途中で止まった理由を落とす作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z38：理由を 1 枚以上で絞らない作りでは赤になる（値 0 の鍵がある H6 の行だけ）
    func testPositiveControlZ38ShowsReasonsWithoutCountFails() async {
        let problems = await Self.problems(.showsReasonsWithoutCount)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.overviewBroken(content: [("H6", [.lines])]),
            "0 枚の理由も出す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z39：iCloud にだけある写真の注をいつも出す作りでは赤になる（iCloud の理由が無い H2・H3・H5 の行だけ）
    func testPositiveControlZ39AlwaysShowsICloudNoteFails() async {
        let problems = await Self.problems(.alwaysShowsICloudNote)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.overviewBroken(content: [("H2", [.lines]), ("H3", [.lines]), ("H5", [.lines])]),
            "iCloud の注をいつも出す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z40：「記録を消す」で係を呼ばない作りでは赤になる（N18 は件数の画面のまま・名前も残る。
    /// N19 は件数の画面のまま・失敗なし）
    func testPositiveControlZ40EraseDoesNothingFails() async {
        let problems = await Self.problems(.eraseDoesNothing)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(
                ("N18", [.afterActions, .albumName]),
                ("N19", [.afterActions, .eraseFailure])
            ),
            "記録を消すで係を呼ばない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z41：記録を消せなかった失敗を捨てる作りでは赤になる（N19 の消去の失敗だけ。表示は係の状態で仮の表示になる）
    func testPositiveControlZ41DropsEraseFailureFails() async {
        let problems = await Self.problems(.dropsEraseFailure)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("N19", [.eraseFailure])),
            "消去の失敗を捨てる作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z42：まだ確かめていない写真の文をいつも出す作りでは赤になる（候補が 0 枚の H2・H4・H6 の行だけ）
    func testPositiveControlZ42AlwaysShowsAwaitingReviewFails() async {
        let problems = await Self.problems(.alwaysShowsAwaitingReview)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.overviewBroken(content: [("H2", [.lines]), ("H4", [.lines]), ("H6", [.lines])]),
            "候補 0 枚でも文を出す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z43：回し終えても「判定が終わりました」を出さない作りでは赤になる（終わった印の付いた H3・H5 の題だけ。
    /// N 場面は表示の値しか見ないので本物と同じ）
    func testPositiveControlZ43NeverShowsFinishedTitleFails() async {
        let problems = await Self.problems(.neverShowsFinishedTitle)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.overviewBroken(content: [("H3", [.title]), ("H5", [.title])]),
            "終わった題を出さない作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z44：初回の前の画面にも「記録を消す」を出す作りでは赤になる（H1 の操作だけ）
    func testPositiveControlZ44ReadyOffersEraseFails() async {
        let problems = await Self.problems(.readyOffersErase)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.overviewBroken(content: [("H1", [.actions])]),
            "初回の前にも記録を消すを出す作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照 Z45：作ったときに係の最後の回を写さない作りでは赤になる（回し終えた後に開いた N20 の開いた直後と読み終えた後だけ。
    /// ほかの場面は、作ったときの係の最後の回が無いので本物と同じ）
    func testPositiveControlZ45SkipsLastScanAtInitFails() async {
        let problems = await Self.problems(.skipsLastScanAtInit)
        SkyRuleTable.assertFlawCaught(
            problems,
            expected: Self.broken(("N20", [.atOpen, .afterLoad])),
            "作ったときに最後の回を写さない作りでは確かめが失敗するはず"
        )
    }
}
