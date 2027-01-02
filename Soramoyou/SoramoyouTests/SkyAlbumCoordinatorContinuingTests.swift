//
//  SkyAlbumCoordinatorContinuingTests.swift ⭐️
//  SoramoyouTests
//
//  アプリを離れても続ける係の動きのテストと陽性対照（Kiro sky-photo-auto-album タスク23.3・23.4・23.6・23.7・25.1・
//  要件17.1〜17.10・17.12・17.15・17.17）
//
//  - 許可の口は偽物（FakeSkyScanContinuing）、背面と前面は知らせの係で起こす。操作は 1 枚目の画像の取り出しの直前にする
//  - 許可の有無だけが違う双子の場面にする。知らせが届いた証拠に、後ろに並べた差分が始まらないことも見る
//  - 限り：OS の本物の許可はシミュレーターで動かないので、ここでは見ていない（実機で確かめる・タスク25.2）
//

import Combine
import Foundation
@testable import Soramoyou
import UIKit
import XCTest

// MARK: - 壊した部品

/// 渡された許可を係に伝えない口（＝許可があるのに、無いと思って止める作り）
@MainActor
private struct DeafContinuing: SkyScanContinuing {
    let base: any SkyScanContinuing

    func request(
        onGranted _: @escaping @MainActor (any SkyScanGrant) -> Void, onExpired: @escaping @MainActor () -> Void
    ) -> @MainActor () -> Void {
        base.request(onGranted: { _ in }, onExpired: onExpired)
    }
}

/// 渡された許可を別の許可で包んで伝える口
@MainActor
private struct WrappingContinuing: SkyScanContinuing {
    let base: any SkyScanContinuing
    let wrap: @MainActor (any SkyScanGrant) -> any SkyScanGrant

    func request(
        onGranted: @escaping @MainActor (any SkyScanGrant) -> Void, onExpired: @escaping @MainActor () -> Void
    ) -> @MainActor () -> Void {
        base.request(onGranted: { onGranted(self.wrap($0)) }, onExpired: onExpired)
    }
}

/// 許可の終わりを、いつも背面での終わりとして伝える口（＝前面でも止める作り）
@MainActor
private struct AlwaysBackgroundContinuing: SkyScanContinuing {
    let base: any SkyScanContinuing
    let center: NotificationCenter

    func request(
        onGranted: @escaping @MainActor (any SkyScanGrant) -> Void, onExpired: @escaping @MainActor () -> Void
    ) -> @MainActor () -> Void {
        base.request(onGranted: onGranted, onExpired: {
            center.post(name: UIApplication.didEnterBackgroundNotification, object: nil)
            onExpired()
        })
    }
}

/// 許可の終わりを受けたその場で、保存を待たずに終わりを返す口
@MainActor
private final class HastyContinuing: SkyScanContinuing {
    private let base: any SkyScanContinuing
    private var grant: (any SkyScanGrant)?

    init(base: any SkyScanContinuing) {
        self.base = base
    }

    func request(
        onGranted: @escaping @MainActor (any SkyScanGrant) -> Void, onExpired: @escaping @MainActor () -> Void
    ) -> @MainActor () -> Void {
        base.request(onGranted: { grant in
            self.grant = grant
            onGranted(grant)
        }, onExpired: {
            self.grant?.complete(success: false)
            onExpired()
        })
    }
}

/// 最後の 1 枚を終えたら、保存を待たずに終わりを返す許可
private struct EarlyGrant: SkyScanGrant {
    let base: any SkyScanGrant

    func report(done: Int, total: Int) {
        base.report(done: done, total: total)
        if done == total {
            base.complete(success: true)
        }
    }

    func complete(success: Bool) {
        base.complete(success: success)
    }
}

/// 失敗の終わりを返し忘れる許可
private struct ForgetfulGrant: SkyScanGrant {
    let base: any SkyScanGrant

    func report(done: Int, total: Int) {
        base.report(done: done, total: total)
    }

    func complete(success: Bool) {
        if success {
            base.complete(success: success)
        }
    }
}

// MARK: - テスト

@MainActor
final class SkyAlbumCoordinatorContinuingTests: XCTestCase {
    private typealias Script = SkyAlbumCoordinatorScript
    private typealias Scan = SkyAlbumCoordinatorScanScript

    // MARK: 台

    /// 1 つの場面の部品
    @MainActor
    private final class Stage {
        let port = FakeSkyScanContinuing()
        let grant = FakeSkyScanGrant()
        let center = SkyAlbumDiffCountingCenter()
        let log = SkyAlbumCoordinatorEventLog()
        let library: FakeSkyLibrary
        let store: FakeSkyRecordStore
        let coordinator: SkyAlbumCoordinator

        init(
            photos: [SkyPhotoID], records: [SkyPhotoRecord], state: SkyAlbumStoreState,
            albums: [SkyAlbumCoordinatorApplyAlbum], flaw: Flaw, highConfidence: Bool = false
        ) {
            library = SkyAlbumCoordinatorApplyScript.makeLibrary(photos: photos, albums: albums)
            var stored = state
            stored.changeToken = library.token
            store = FakeSkyRecordStore(records: records, state: stored)
            let classifier = FakeSkyClassifier(library: library)
            classifier.fallback = SkyClassification(verdict: .sky, isHighConfidence: highConfidence)
            let clock = Script.clock
            let scanner = SkyPhotoScanner(
                reader: library, classifier: classifier, store: store, conditions: SkyScannerConditions(),
                policy: Script.policy, now: { clock }
            )
            let parts = Script.parts(
                library: library, store: store, scanner: scanner, conditions: FakeSkyDeviceConditions(),
                notificationCenter: center, log: log
            )
            let continuing: any SkyScanContinuing = switch flaw {
            case .none, .hearsNoBackground:
                port
            case .ignoresGrant:
                DeafContinuing(base: port)
            case .completesBeforeSaving:
                WrappingContinuing(base: port) { EarlyGrant(base: $0) }
            case .forgetsFailure:
                WrappingContinuing(base: port) { ForgetfulGrant(base: $0) }
            case .stopsOnForegroundExpiry:
                AlwaysBackgroundContinuing(base: port, center: center)
            case .completesOnExpiry:
                HastyContinuing(base: port)
            }
            coordinator = SkyAlbumCoordinator(
                permission: parts.permission, store: parts.store, scanner: parts.scanner, reader: parts.reader,
                history: parts.history, configuration: parts.configuration, conditions: parts.conditions, exit: parts.exit,
                notificationCenter: flaw == .hearsNoBackground ? NotificationCenter() : center,
                uptime: parts.uptime, now: parts.now, logEvent: parts.logEvent, recordError: parts.recordError,
                continuing: continuing
            )
        }

        func leave() {
            center.post(name: UIApplication.didEnterBackgroundNotification, object: nil)
        }

        func comeBack() {
            center.post(name: UIApplication.willEnterForegroundNotification, object: nil)
        }

        /// 1 枚目の取り出しの直前に 1 手を入れて 1 回流し、終わりを待つ
        func scan(_ kind: SkyScanKind = .initial, _ act: @escaping @MainActor (Stage) async -> Void) async {
            library.setImageFetchHook { @MainActor [weak self] _, number in
                guard number == 1, let self else { return }
                await act(self)
                // 止める知らせが届けば、取り出しの処理が取り消されてすぐ返る。届かなければこの秒数で進む
                try? await Task.sleep(nanoseconds: 500_000_000)
            }
            await wait(coordinator.startScan(kind))
            library.setImageFetchHook(nil)
        }

        /// 決めた枚数目の取り出しの直前に 1 手ずつ入れて 1 回流し、終わりを待つ（計測の場面・タスク23.7）
        func scan(steps: [Int: @MainActor (Stage) async -> Void]) async {
            library.setImageFetchHook { @MainActor [weak self] _, number in
                guard let step = steps[number], let self else { return }
                await step(self)
                try? await Task.sleep(nanoseconds: 500_000_000)
            }
            await wait(coordinator.startScan(.initial))
            library.setImageFetchHook(nil)
        }

        func wait(_ task: Task<Void, Never>) async {
            await Scan.wait(task, upTo: Script.streamTimeoutSeconds)
        }
    }

    /// 壊し方（none は本物）
    private enum Flaw {
        case none
        /// 許可があるのに止める
        case ignoresGrant
        /// 許可が無いのに続ける
        case hearsNoBackground
        /// 保存の前に終わりを返す
        case completesBeforeSaving
        /// 始められなかった回・止まった回で返し忘れる
        case forgetsFailure
        /// 前面の許可の終わりで止める
        case stopsOnForegroundExpiry
        /// 許可が終わった瞬間に、保存を待たずに終わりを返す
        case completesOnExpiry
    }

    private func initialStage(
        _ flaw: Flaw = .none, state: SkyAlbumStoreState = SkyAlbumCoordinatorScanScript.tokenState
    ) -> Stage {
        Stage(photos: SkyFixture.photos(1 ... 3), records: [], state: state, albums: [], flaw: flaw)
    }

    // MARK: 場面の表

    /// 初回の 1 場面（写真は 3 枚。どれも空と判定する）
    private struct Scene {
        let label: String
        var state = SkyAlbumCoordinatorScanScript.tokenState
        /// 始める前にすること
        var before: @MainActor (Stage) -> Void = { _ in }
        /// 1 枚目の取り出しの直前にすること
        var act: @MainActor (Stage) async -> Void = { _ in }
        /// 判定できた枚数（始めなかった回は nil）
        let judged: Int?
        /// 初回スキャン済みが保存されたか
        let completed: Bool
        /// 許可に返した終わり
        let completions: [Bool]
        var cancels = 0
    }

    private static let scenes: [Scene] = [
        Scene(
            label: "許可ありで離れる", act: { $0.port.grant($0.grant); $0.leave() },
            judged: 3, completed: true, completions: [true]
        ),
        Scene(label: "許可なしで離れる", act: { $0.leave() }, judged: 0, completed: false, completions: [], cancels: 1),
        Scene(
            label: "背面で許可が終わる", act: { $0.port.grant($0.grant); $0.leave(); $0.port.expire() },
            judged: 0, completed: false, completions: [false]
        ),
        Scene(
            label: "前面で許可が終わる", act: { $0.port.grant($0.grant); $0.port.expire() },
            judged: 3, completed: true, completions: [false]
        ),
        Scene(
            label: "前面で許可が終わってから離れる", act: { $0.port.grant($0.grant); $0.port.expire(); $0.leave() },
            judged: 0, completed: false, completions: [false]
        ),
        Scene(
            label: "離れて戻ってから許可が終わる",
            act: { $0.port.grant($0.grant); $0.leave(); $0.comeBack(); $0.port.expire() },
            judged: 3, completed: true, completions: [false]
        ),
        Scene(
            label: "始められなかった回（OFF）", state: Scan.disabled(Scan.tokenState), before: { $0.port.immediateGrant = $0.grant },
            judged: nil, completed: false, completions: [false]
        ),
        Scene(
            label: "許可ありで中断", act: { $0.port.grant($0.grant); await $0.coordinator.pauseScan() },
            judged: 0, completed: false, completions: [false]
        ),
        Scene(
            label: "中断の後に渡る", act: { await $0.coordinator.pauseScan(); $0.port.grant($0.grant) },
            judged: 0, completed: false, completions: [false]
        ),
    ]

    /// 場面を全部流し、期待と違った「場面・項目」を返す
    private func problems(_ flaw: Flaw = .none) async -> [String] {
        var found: [String] = []
        for scene in Self.scenes {
            let stage = initialStage(flaw, state: scene.state)
            scene.before(stage)
            await stage.scan(.initial, scene.act)
            let stored = try? await stage.store.loadState()
            if stage.coordinator.lastScan?.judged != scene.judged || stored?.initialScanCompleted != scene.completed {
                found.append("\(scene.label)・判定")
            }
            if stage.grant.completions != scene.completions || stage.port.cancelCount != scene.cancels {
                found.append("\(scene.label)・終わり")
            }
            // 背面で続けた回は前面に戻る知らせまで受け取りを残し、戻ったら全部外す
            stage.comeBack()
            if stage.center.activeCount != 0 {
                found.append("\(scene.label)・受け取り")
            }
        }
        return found
    }

    private func assertCaught(_ flaw: Flaw, _ expected: [String], line: UInt = #line) async {
        await SkyRuleTable.assertFlawCaught(problems(flaw), expected: expected, "壊した作りでは確かめが失敗するはず", line: line)
    }

    // MARK: 本物

    func testScenesHold() async {
        let problems = await problems()
        XCTAssertEqual(SkyRuleTable.holdProblems(labels: Self.scenes.map(\.label), problems: problems), [])
    }

    /// 終わりは、初回スキャン済みの保存の後、表示を今に合わせる前に返す（要件17.12）
    func testCompletesAfterSavingAndBeforeRefreshing() async {
        let seen = await completionsAroundSave(.none)
        XCTAssertEqual(seen.atSave, 0)
        XCTAssertEqual(seen.atRefresh, 1)
    }

    /// 背面で続けている間は、後ろに並んだ差分を始めない。離れない双子では始まる（要件17.5）
    func testQueuedDiffDoesNotStartInBackground() async {
        for leaves in [true, false] {
            let stage = Stage(
                photos: [5, 4, 3, 2, 1].map(SkyFixture.photo), records: SkyAlbumDiffJudgeScript.records,
                state: SkyAlbumDiffScript.on, albums: [SkyAlbumDiffScript.album(1)], flaw: .none
            )
            var diff: Task<Void, Never>?
            await stage.scan(.newPhotos) { stage in
                stage.port.grant(stage.grant)
                stage.library.insertPhotos([SkyFixture.photo(6)])
                diff = stage.coordinator.startDiffScan()
                if leaves {
                    stage.leave()
                }
            }
            if let diff {
                await stage.wait(diff)
            }
            let startedDiff = stage.log.events.contains {
                if case .scanStarted(kind: .diff, totalCount: _) = $0 { true } else { false }
            }
            XCTAssertEqual(startedDiff, !leaves, "離れる=\(leaves)")
            XCTAssertEqual(stage.coordinator.lastScan?.phase, .completed)
            XCTAssertEqual(stage.grant.completions, [true])
        }
    }

    /// 背面で走り終えても、前面に戻るまで受け取りを残す（残さないと印が下りない）
    func testKeepsObservingUntilForeground() async {
        let stage = initialStage()
        await stage.scan { $0.port.grant($0.grant); $0.leave() }
        XCTAssertEqual(stage.center.activeCount, 2)
        stage.comeBack()
        XCTAssertEqual(stage.center.activeCount, 0)
    }

    /// 二度押しで捨てる回では、許可を頼まない。頼むのは列に並べる前（要件17.1・17.2）
    func testRequestsOncePerAcceptedStart() async {
        let stage = initialStage()
        let first = stage.coordinator.startScan(.initial)
        XCTAssertEqual(stage.port.requestCount, 1)
        let second = stage.coordinator.startScan(.initial)
        XCTAssertEqual(stage.port.requestCount, 1)
        await stage.wait(first)
        await stage.wait(second)
    }

    // MARK: 背面で始めないもの（タスク23.4・要件17.5）

    /// 初回スキャン済みで、アルバムに 1 枚入れてある端末（自動追加は ON・写真 5 と 4 がまだ判定していない）
    private func laterStage(_ flaw: Flaw = .none, highConfidence: Bool = false) -> Stage {
        Stage(
            photos: [5, 4, 3, 2, 1].map(SkyFixture.photo), records: SkyAlbumDiffJudgeScript.records,
            state: SkyAlbumDiffScript.on, albums: [SkyAlbumDiffScript.album(1)], flaw: flaw, highConfidence: highConfidence
        )
    }

    private func diffStarts(_ stage: Stage) -> Int {
        stage.log.events.filter {
            if case .scanStarted(kind: .diff, totalCount: _) = $0 { true } else { false }
        }.count
    }

    /// 戻る → 差分が並ぶ → また離れる、でも差分は始まらない。次に戻ると、差分が残りを拾う
    func testDiffQueuedBetweenLeavesWaitsForNextReturn() async {
        let stage = laterStage()
        var diff: Task<Void, Never>?
        await stage.scan(.newPhotos) { stage in
            stage.port.grant(stage.grant)
            stage.library.insertPhotos([SkyFixture.photo(6)])
            stage.leave()
            stage.comeBack()
            diff = stage.coordinator.startDiffScan()
            stage.leave()
        }
        if let diff {
            await stage.wait(diff)
        }
        XCTAssertEqual(diffStarts(stage), 0)
        XCTAssertEqual(stage.coordinator.lastScan?.phase, .completed)

        stage.comeBack()
        await stage.wait(stage.coordinator.startDiffScan())
        XCTAssertEqual(diffStarts(stage), 1)
        XCTAssertEqual(stage.center.activeCount, 0)
    }

    /// 画面を開いたときの比較が後ろに並んでいても、背面では比べない。離れない双子では比べる
    private func comparesAfterScan(leaves: Bool, _ flaw: Flaw = .none) async -> Bool {
        let stage = laterStage(flaw)
        var comparison: Task<Void, Never>?
        await stage.scan(.newPhotos) { stage in
            stage.port.grant(stage.grant)
            comparison = stage.coordinator.refreshOnOpen()
            if leaves {
                stage.leave()
            }
        }
        if let comparison {
            await stage.wait(comparison)
        }
        XCTAssertEqual(stage.coordinator.lastScan?.phase, .completed, "前提：判定は最後まで続く")
        return stage.library.calls.contains(SkyAlbumDiffJudgeScript.compareCalls[0])
    }

    func testQueuedComparisonDoesNotRunInBackground() async {
        let inBackground = await comparesAfterScan(leaves: true)
        let inForeground = await comparesAfterScan(leaves: false)
        XCTAssertFalse(inBackground)
        XCTAssertTrue(inForeground)
    }

    /// 差分の途中でボタンを押し、すぐ離れる。譲る前の自動追加は、背面では入れない。離れない双子では入れる
    private func autoAddsWhileYielding(leaves: Bool, _ flaw: Flaw = .none) async -> Bool {
        await stageAfterYielding(leaves: leaves, flaw).log.events.contains {
            if case .autoAdded = $0 { true } else { false }
        }
    }

    /// 差分の途中でボタンを押した場面を、利用者の判定が終わるまで流す
    private func stageAfterYielding(leaves: Bool, _ flaw: Flaw = .none) async -> Stage {
        let stage = laterStage(flaw, highConfidence: true)
        stage.port.immediateGrant = stage.grant
        var scan: Task<Void, Never>?
        // 差分の 2 枚目の取り出しの直前（1 枚目は、もう高信頼度の空と判定している）
        stage.library.setImageFetchHook { @MainActor _, number in
            guard number == 2 else { return }
            scan = stage.coordinator.startScan(.newPhotos)
            if leaves {
                stage.leave()
            }
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
        await stage.wait(stage.coordinator.startDiffScan())
        XCTAssertNotNil(scan, "前提：差分が 2 枚目まで進む")
        if let scan {
            await stage.wait(scan)
        }
        stage.library.setImageFetchHook(nil)
        XCTAssertEqual(stage.coordinator.lastScan?.phase, .completed, "前提：利用者の判定は最後まで続く")
        return stage
    }

    func testYieldingDiffDoesNotAutoAddInBackground() async {
        let inBackground = await autoAddsWhileYielding(leaves: true)
        let inForeground = await autoAddsWhileYielding(leaves: false)
        XCTAssertFalse(inBackground)
        XCTAssertTrue(inForeground)
    }

    // MARK: 許可が終わった回の、終わりを返す順（タスク25.1・要件17.6・17.12）

    /// 許可を持って新しい写真の判定を 1 回流し、表示を今に合わせるたびに、もう返っていた終わりの数を控える
    private func completionsAtRefresh(_ stage: Stage) async -> [Int] {
        let grant = stage.grant
        stage.port.immediateGrant = grant
        var seen: [Int] = []
        let follower = stage.coordinator.$state.dropFirst().sink { _ in
            seen.append(grant.completions.count)
        }
        await stage.wait(stage.coordinator.startScan(.newPhotos))
        follower.cancel()
        XCTAssertEqual(stage.log.events.map(\.name), [], "前提：判定を始めていない")
        return seen
    }

    /// 写真の並びを読む間に、背面で許可が終わる。件数の読み直しは写真が多いと長いので、先に終わりを返す
    func testExpiryWhileReadingLibraryCompletesBeforeRefreshing() async {
        let stage = laterStage()
        stage.library.setCallHook { @MainActor call in
            guard case .scanTargets = call else { return }
            stage.leave()
            stage.port.expire()
        }
        let seen = await completionsAtRefresh(stage)
        stage.library.setCallHook(nil)
        XCTAssertEqual(seen, [1])
        // 進み具合の知らせが無い＝対象の枚数が決まる前に止まった（下の試験とは別の道）
        XCTAssertEqual(stage.grant.events, [.complete(success: false)])
    }

    /// スキャンを始めるのを待つ間に、背面で許可が終わる（始まったスキャンの流れを読み捨てる道）
    func testExpiryWhileStartingScannerCompletesBeforeRefreshing() async {
        let stage = laterStage()
        // 最初の知らせは、対象の枚数が決まったとき（スキャンを始める直前）に来る
        stage.grant.setFirstReportHook {
            Task { @MainActor in
                stage.leave()
                stage.port.expire()
            }
        }
        let seen = await completionsAtRefresh(stage)
        XCTAssertEqual(seen, [1])
        XCTAssertEqual(stage.grant.events.first, .report(done: 0, total: 2), "前提：対象の枚数が決まった後に止まった")
        XCTAssertEqual(stage.grant.completions, [false])
    }

    /// 離れて 1 枚終えてから許可が終わる場面を流し、写真の記録を保存するたびに、もう返っていた終わりの数を控える
    private func completionsAtPhotoSaves(_ flaw: Flaw = .none) async -> (atSave: [Int], stage: Stage) {
        let stage = initialStage(flaw)
        let grant = stage.grant
        var atSave: [Int] = []
        stage.store.setCommitHook { @MainActor batch, _ in
            if !batch.upserts.isEmpty {
                atSave.append(grant.completions.count)
            }
        }
        await stage.scan(steps: [1: { $0.port.grant($0.grant); $0.leave() }, 2: { $0.port.expire() }])
        stage.store.setCommitHook(nil)
        return (atSave, stage)
    }

    /// 背面で許可が終わっても、終えた 1 枚は記録に残り、終わりはその保存の後に返す
    func testExpiryInBackgroundCompletesAfterSavingPhotos() async throws {
        let (atSave, stage) = await completionsAtPhotoSaves()
        XCTAssertEqual(atSave, [0])
        XCTAssertEqual(stage.grant.completions, [false])
        let judged = try await stage.store.records(.all).filter {
            if case .judged = $0.outcome { true } else { false }
        }
        XCTAssertEqual(judged.map(\.id), [SkyFixture.photo(1)])
    }

    func testPositiveControlCompletesOnExpiryFails() async {
        let (atSave, _) = await completionsAtPhotoSaves(.completesOnExpiry)
        XCTAssertEqual(atSave, [1], "許可が終わった瞬間に返す作りでは、保存の時点でもう返っているはず")
    }

    // MARK: 対象が 0 枚の回（タスク25.1・要件17.12）

    /// 許可を持って、判定する写真が 1 枚も無い回を流し、返った終わりを見る
    private func completionsWithoutTargets(_ kind: SkyScanKind, _ flaw: Flaw = .none) async -> [Bool] {
        let stage = if kind == .initial {
            Stage(photos: [], records: [], state: Scan.tokenState, albums: [], flaw: flaw)
        } else {
            // 写真 3 枚は、どれも判定済み
            Stage(
                photos: [3, 2, 1].map(SkyFixture.photo), records: SkyAlbumDiffJudgeScript.records,
                state: SkyAlbumDiffScript.on, albums: [SkyAlbumDiffScript.album(1)], flaw: flaw
            )
        }
        stage.port.immediateGrant = stage.grant
        await stage.wait(stage.coordinator.startScan(kind))
        XCTAssertEqual(stage.coordinator.lastScan?.total, 0, "前提：対象が 0 枚")
        XCTAssertEqual(stage.coordinator.lastScan?.phase, .completed, "前提：回し終えた")
        return stage.grant.completions
    }

    /// 1 枚も判定しない回でも、成功の終わりを 1 回返す（返し忘れると、OS の進み具合の表示が残る）
    func testNoTargetsCompletesWithSuccess() async {
        for kind in [SkyScanKind.initial, .newPhotos] {
            let completions = await completionsWithoutTargets(kind)
            XCTAssertEqual(completions, [true], "\(kind)")
        }
    }

    func testPositiveControlNoTargetsIgnoresGrantFails() async {
        for kind in [SkyScanKind.initial, .newPhotos] {
            let completions = await completionsWithoutTargets(kind, .ignoresGrant)
            XCTAssertEqual(completions, [], "許可を係に伝えない作りでは、終わりが返らないはず（\(kind)）")
        }
    }

    // MARK: 画面の文（タスク23.6・要件17.15・17.16）

    private typealias NoteDecider = @MainActor (SkyScanProgress, Bool) -> SkyAlbumHomeViewModel.ScanContent

    /// スキャン中の画面に出ている、離れたときの案内（どちらか 1 つだけ出るはず）
    private func notes(_ content: SkyAlbumHomeViewModel.ScanContent) -> [SkyAlbumCopy.Key] {
        [SkyAlbumCopy.Key.scanningNote, .scanningNoteContinuing].filter { content.lines.contains(.text($0)) }
    }

    /// 許可の頼みの返事ごとに、判定の途中で出ている案内を控える（画面の係を通して見る）
    private func notesDuringScan(_ decide: @escaping NoteDecider) async -> [String: [SkyAlbumCopy.Key]] {
        var seen: [String: [SkyAlbumCopy.Key]] = [:]
        let stage = initialStage()
        let model = SkyAlbumHomeViewModel(
            coordinator: stage.coordinator, configuredAlbumTitle: "空", conditions: FakeSkyDeviceConditions()
        )
        let round = SkyAlbumHomeOverviewTable.roundProgress(.initial, total: 3, judged: 1, sky: 1, .running)
        await stage.scan { stage in
            seen["渡る前"] = self.notes(decide(round, model.continuesAfterLeaving))
            stage.port.grant(stage.grant)
            seen["渡った後"] = self.notes(decide(round, model.continuesAfterLeaving))
            stage.port.expire()
            seen["終わった後"] = self.notes(decide(round, model.continuesAfterLeaving))
        }
        return seen
    }

    func testNoteFollowsGrantDuringScan() async {
        let seen = await notesDuringScan { SkyAlbumHomeViewModel.scanningContent($0, continues: $1) }
        XCTAssertEqual(seen, [
            "渡る前": [.scanningNote], "渡った後": [.scanningNoteContinuing], "終わった後": [.scanningNote],
        ])
    }

    /// 走り終えたら下ろす（次の回が、許可の無いまま「しばらく続きます」と出さないため）。止まる途中で渡った許可では立てない
    func testContinuesFlagFallsWhenScanEnds() async {
        let finished = initialStage()
        await finished.scan { $0.port.grant($0.grant) }
        XCTAssertFalse(finished.coordinator.continuesAfterLeaving)

        let late = initialStage()
        var afterPause: Bool?
        await late.scan { stage in
            await stage.coordinator.pauseScan()
            stage.port.grant(stage.grant)
            afterPause = stage.coordinator.continuesAfterLeaving
        }
        XCTAssertEqual(afterPause, false)
    }

    func testPositiveControlAlwaysPromisesFails() async {
        let seen = await notesDuringScan { round, _ in SkyAlbumHomeViewModel.scanningContent(round, continues: true) }
        XCTAssertEqual(seen["渡る前"], [.scanningNoteContinuing], "許可が無いのに「しばらく続きます」を出す作りを見分けられる")
        XCTAssertEqual(seen["終わった後"], [.scanningNoteContinuing])
    }

    // MARK: 計測の 2 つの値（タスク23.7・要件17.17）

    /// 離れ方の 1 場面（初回・写真は 3 枚。1 枚ずつ判定する）
    private struct LeavingScene {
        let label: String
        /// 何枚目かの取り出しの直前にすること
        let steps: [Int: @MainActor (Stage) async -> Void]
        /// 回し終えた進み具合が出た瞬間（計測を送る前）にすること
        var onCompleted: @MainActor (Stage) -> Void = { _ in }
        let ranInBackground: Bool
        let stoppedByOS: Bool
    }

    private static let leavingScenes: [LeavingScene] = [
        LeavingScene(label: "離れない", steps: [1: { $0.port.grant($0.grant) }], ranInBackground: false, stoppedByOS: false),
        LeavingScene(
            label: "離れたまま回し終える", steps: [1: { $0.port.grant($0.grant); $0.leave() }],
            ranInBackground: true, stoppedByOS: false
        ),
        LeavingScene(
            label: "離れて、1 枚も終えずに戻る", steps: [1: { $0.port.grant($0.grant); $0.leave(); $0.comeBack() }],
            ranInBackground: false, stoppedByOS: false
        ),
        // 判定中だった 1 枚目は途中で捨てられて返るので、背面で判定した分に入れない
        LeavingScene(
            label: "離れて、1 枚も終えずに許可が終わる", steps: [1: { $0.port.grant($0.grant); $0.leave(); $0.port.expire() }],
            ranInBackground: false, stoppedByOS: true
        ),
        LeavingScene(
            label: "離れて、1 枚終えてから許可が終わる",
            steps: [1: { $0.port.grant($0.grant); $0.leave() }, 2: { $0.port.expire() }],
            ranInBackground: true, stoppedByOS: true
        ),
        LeavingScene(
            label: "離れて 1 枚終え、戻ってから許可が終わる",
            steps: [1: { $0.port.grant($0.grant); $0.leave() }, 2: { $0.comeBack(); $0.port.expire() }],
            ranInBackground: true, stoppedByOS: false
        ),
        LeavingScene(
            label: "離れて回し終えた後に許可が終わる", steps: [1: { $0.port.grant($0.grant); $0.leave() }],
            onCompleted: { $0.port.expire() }, ranInBackground: true, stoppedByOS: false
        ),
        LeavingScene(label: "許可なしで離れる", steps: [1: { $0.leave() }], ranInBackground: false, stoppedByOS: false),
        LeavingScene(
            label: "前面で許可が終わってから離れる", steps: [1: { $0.port.grant($0.grant); $0.port.expire(); $0.leave() }],
            ranInBackground: false, stoppedByOS: false
        ),
        LeavingScene(
            label: "中断してすぐ離れる", steps: [1: { $0.port.grant($0.grant); await $0.coordinator.pauseScan(); $0.leave() }],
            ranInBackground: false, stoppedByOS: false
        ),
    ]

    private typealias Parameters = [String: SkyAlbumAnalyticsValue]

    /// 送った「終わり」のパラメータ（来た順）
    private func finishedParameters(_ stage: Stage) -> [Parameters] {
        stage.log.events.filter { $0.name == "sky_album_scan_finished" }.map(\.parameters)
    }

    /// 場面を全部流し、2 つの値が期待と違った場面を返す
    /// - Parameter render: 送ったパラメータの読み替え（陽性対照が、決め方を壊すのに使う）
    private func leavingProblems(_ flaw: Flaw = .none, _ render: (Parameters) -> Parameters = { $0 }) async -> [String] {
        var found: [String] = []
        for scene in Self.leavingScenes {
            let stage = initialStage(flaw)
            var hasCompleted = false
            let follower = stage.coordinator.$state.sink { state in
                if case let .scanning(progress) = state, progress.phase == .completed, !hasCompleted {
                    hasCompleted = true
                    scene.onCompleted(stage)
                }
            }
            await stage.scan(steps: scene.steps)
            follower.cancel()
            let values = finishedParameters(stage).map(render).map { [$0["ran_in_background"], $0["stopped_by_os"]] }
            if values != [[.bool(scene.ranInBackground), .bool(scene.stoppedByOS)]] {
                found.append(scene.label)
            }
        }
        return found
    }

    func testLeavingValuesFollowHowTheScanWasLeft() async {
        let problems = await leavingProblems()
        XCTAssertEqual(problems, [])
    }

    /// 差分には付けない。後ろに並んだ利用者の判定が、許可つきで背面に回っていても同じ
    func testDiffCarriesNoLeavingValues() async {
        let finished = await finishedParameters(stageAfterYielding(leaves: true))
        XCTAssertEqual(finished.map { $0["kind"] }, [.value("diff"), .value("new_photos")])
        XCTAssertEqual(finished.map { $0["ran_in_background"] }, [nil, .bool(true)])
        XCTAssertEqual(finished.map { $0["stopped_by_os"] }, [nil, .bool(false)])
    }

    /// 背面に回ったことを数え役に伝えない作り
    func testPositiveControlLeavingValuesUnawareOfBackgroundFail() async {
        await SkyRuleTable.assertFlawCaught(leavingProblems(.hearsNoBackground), expected: [
            "離れたまま回し終える", "離れて、1 枚も終えずに許可が終わる", "離れて、1 枚終えてから許可が終わる",
            "離れて 1 枚終え、戻ってから許可が終わる", "離れて回し終えた後に許可が終わる",
        ], "背面を知らない作りでは確かめが失敗するはず")
    }

    /// 前面での許可の終わりも、OS に止められたと数える作り
    func testPositiveControlForegroundExpiryCountedAsStoppedFails() async {
        await SkyRuleTable.assertFlawCaught(leavingProblems(.stopsOnForegroundExpiry), expected: [
            "離れて 1 枚終え、戻ってから許可が終わる", "前面で許可が終わってから離れる",
        ], "前面の許可の終わりを数える作りでは確かめが失敗するはず")
    }

    /// 止まった回は、どれも OS に止められたと数える作り
    func testPositiveControlEveryStopCountedAsOSFails() async {
        let problems = await leavingProblems { parameters in
            var flawed = parameters
            flawed["stopped_by_os"] = .bool(parameters["result"] == .value("stopped"))
            return flawed
        }
        SkyRuleTable.assertFlawCaught(
            problems, expected: ["許可なしで離れる", "前面で許可が終わってから離れる"], "止まった理由を見ない作りでは確かめが失敗するはず"
        )
    }

    // MARK: 陽性対照

    /// 背面に回ったことを知らない作りでは、比較も自動追加も始まってしまう（上の 2 つの確かめが、始まったことを見分けられる証拠）
    func testPositiveControlUnawareOfBackgroundStartsOtherWork() async {
        let compares = await comparesAfterScan(leaves: true, .hearsNoBackground)
        let autoAdds = await autoAddsWhileYielding(leaves: true, .hearsNoBackground)
        XCTAssertTrue(compares)
        XCTAssertTrue(autoAdds)
    }

    func testPositiveControlIgnoresGrantFails() async {
        await assertCaught(.ignoresGrant, [
            "許可ありで離れる・判定", "許可ありで離れる・終わり", "背面で許可が終わる・終わり", "前面で許可が終わる・終わり",
            "前面で許可が終わってから離れる・終わり", "離れて戻ってから許可が終わる・判定", "離れて戻ってから許可が終わる・終わり",
            "始められなかった回（OFF）・終わり", "許可ありで中断・終わり", "中断の後に渡る・終わり",
        ])
    }

    func testPositiveControlHearsNoBackgroundFails() async {
        await assertCaught(.hearsNoBackground, [
            "許可なしで離れる・判定", "背面で許可が終わる・判定", "前面で許可が終わってから離れる・判定",
        ])
    }

    func testPositiveControlForgetsFailureFails() async {
        await assertCaught(.forgetsFailure, [
            "背面で許可が終わる・終わり", "前面で許可が終わる・終わり", "前面で許可が終わってから離れる・終わり",
            "離れて戻ってから許可が終わる・終わり", "始められなかった回（OFF）・終わり", "許可ありで中断・終わり", "中断の後に渡る・終わり",
        ])
    }

    func testPositiveControlStopsOnForegroundExpiryFails() async {
        await assertCaught(.stopsOnForegroundExpiry, ["前面で許可が終わる・判定", "離れて戻ってから許可が終わる・判定"])
    }

    func testPositiveControlCompletesBeforeSavingFails() async {
        let seen = await completionsAroundSave(.completesBeforeSaving)
        XCTAssertEqual(seen.atSave, 1, "保存の前に返す作りでは、保存の時点でもう返っているはず")
    }

    // MARK: 道具

    /// 初回スキャン済みの保存の直前と、表示がスキャン中を抜けた瞬間に、返っていた終わりの数
    private func completionsAroundSave(_ flaw: Flaw) async -> (atSave: Int?, atRefresh: Int?) {
        let stage = initialStage(flaw)
        let grant = stage.grant
        var atSave: Int?
        var atRefresh: Int?
        stage.store.setCommitHook { @MainActor batch, _ in
            if batch.state?.initialScanCompleted == true {
                atSave = grant.completions.count
            }
        }
        var wasScanning = false
        let follower = stage.coordinator.$state.sink { state in
            if case .scanning = state {
                wasScanning = true
            } else if wasScanning, atRefresh == nil {
                atRefresh = grant.completions.count
            }
        }
        await stage.scan { $0.port.grant($0.grant); $0.leave() }
        follower.cancel()
        stage.store.setCommitHook(nil)
        return (atSave, atRefresh)
    }
}
