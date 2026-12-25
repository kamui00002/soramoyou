//
//  SkyAlbumDiffTriggerTests.swift ⭐️
//  SoramoyouTests
//
//  空写真の自動アルバムの差分スキャンを、アプリの起動と復帰から始める引き金（SkyAlbumDiffTrigger）のテスト
//  （Kiro sky-photo-auto-album タスク20.1 の段 4）
//
//  - 引き金に、偽物の部品で組んだ本物の係をつなぎ、アプリの出来事（前に出た・裏へ回った）を順に流す
//  - 待ちは偽物に差し替え、場面の手（finishWait）で終わらせる。偽物の待ちは取り消されても勝手に終わらない
//    （引き金が、待った後に取り消しを見直すことまで確かめるため）
//  - 既定の場面：写真は新しい順に 5・4・3・2・1。1 は追加済み、2 は確認待ちの空、3 は除外、5 と 4 は記録の無い新しい写真
//  - 見る項目：待ち（頼まれた秒数）・開始（手ごとの、始めた差分の数）・呼び出し・計測・状態・最後の回・置き場
//  - コントロールセンターを引いて戻る形は、「裏へ回った」が無いまま「前に出た」がもう 1 回来ること（App は前に出たときだけ引き金を呼ぶ）
//  - 陽性対照は、引き金の写し（FlawedSkyAlbumDiffTrigger）を 1 か所ずつ壊して同じ場面に流す
//  - 限り：App が引き金を呼ぶこと（SoramoyouApp の 1 行）・本物の scenePhase・本物の背面の知らせは、このテストでは流れない
//

import Foundation
@testable import Soramoyou
import UIKit
import XCTest

// MARK: - 引き金の形

/// 引き金の口（本物と、壊した写しを同じ場面に流すため）
@MainActor
protocol SkyAlbumDiffTriggerUnderTest: AnyObject {
    @discardableResult
    func handleBecameActive() -> Task<Void, Never>?
}

extension SkyAlbumDiffTrigger: SkyAlbumDiffTriggerUnderTest {}

/// 引き金を組む関数（知らせの係・待ち・始め方を受け取る）
typealias SkyAlbumDiffTriggerFactory = @MainActor (
    _ notificationCenter: NotificationCenter,
    _ sleep: @escaping @Sendable (TimeInterval) async throws -> Void,
    _ start: @escaping @MainActor () -> Task<Void, Never>
) -> any SkyAlbumDiffTriggerUnderTest

/// 引き金の写し（壊す所を 1 つずつ選ぶ。何も選ばなければ本物と同じ決め方）
@MainActor
private final class FlawedSkyAlbumDiffTrigger: SkyAlbumDiffTriggerUnderTest {
    /// 壊す所
    enum Flaw {
        /// 前に出るたびに始める（裏へ回ったかを見ない）
        case always
        /// 待たずに始める
        case noWait
        /// 裏へ回っても、待っている分を取り消さない
        case keepsWaiting
        /// 裏へ回っても、次に戻ったときの分を立て直さない
        case noRearm
    }

    private let flaw: Flaw
    private let sleep: @Sendable (TimeInterval) async throws -> Void
    private let start: @MainActor () -> Task<Void, Never>
    private var needsDiff = true
    private var waiting: Task<Void, Never>?

    init(
        flaw: Flaw, notificationCenter: NotificationCenter,
        sleep: @escaping @Sendable (TimeInterval) async throws -> Void,
        start: @escaping @MainActor () -> Task<Void, Never>
    ) {
        self.flaw = flaw
        self.sleep = sleep
        self.start = start
        _ = notificationCenter.addObserver(
            forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: nil
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.enteredBackground()
            }
        }
    }

    func handleBecameActive() -> Task<Void, Never>? {
        guard needsDiff || flaw == .always else {
            return nil
        }
        needsDiff = false
        let task = Task { [flaw, sleep, start] in
            if flaw != .noWait {
                try? await sleep(SkyAlbumDiffTrigger.delay)
            }
            guard !Task.isCancelled else {
                return
            }
            await start().value
        }
        waiting = task
        return task
    }

    private func enteredBackground() {
        if flaw != .noRearm {
            needsDiff = true
        }
        if flaw != .keepsWaiting {
            waiting?.cancel()
        }
    }
}

// MARK: - 偽物の待ち

/// 頼まれた秒数を覚え、放すまで終わらない待ち（取り消されても終わらない）
final class SkyAlbumDiffSleeper: @unchecked Sendable {
    private let lock = NSLock()
    private var asked: [TimeInterval] = []
    private var holds: [SkyAlbumCoordinatorSignal] = []

    /// 頼まれた秒数（来た順）
    var requests: [TimeInterval] {
        lock.withLock { asked }
    }

    func sleep(_ seconds: TimeInterval) async {
        let hold = SkyAlbumCoordinatorSignal()
        lock.withLock {
            asked.append(seconds)
            holds.append(hold)
        }
        await hold.wait(upTo: SkyAlbumCoordinatorScript.streamTimeoutSeconds)
    }

    /// 今までの待ちを全部終わらせる
    func releaseAll() {
        let waiting = lock.withLock { () -> [SkyAlbumCoordinatorSignal] in
            defer { holds = [] }
            return holds
        }
        waiting.forEach { $0.fire() }
    }
}

// MARK: - 台（画面のテストでも使う）

/// 引き金・本物の係・偽物の部品をつないだ台
@MainActor
final class SkyAlbumDiffTriggerRig {
    let library: FakeSkyLibrary
    let store: FakeSkyRecordStore
    let conditions = FakeSkyDeviceConditions()
    let center = NotificationCenter()
    let log = SkyAlbumCoordinatorEventLog()
    let sleeper = SkyAlbumDiffSleeper()
    let coordinator: SkyAlbumCoordinator
    /// 引き金が始めた差分の数
    private(set) var starts = 0
    /// 引き金（組み終えた後に入れる）
    private var trigger: (any SkyAlbumDiffTriggerUnderTest)?
    /// 引き金が返した、差分の終わりを待つ Task
    private var triggered: [Task<Void, Never>] = []

    init?(
        photos: [Int], records: [SkyPhotoRecord], base: SkyAlbumStoreState = SkyAlbumDiffScript.on, hasAlbum: Bool = true,
        makeTrigger: SkyAlbumDiffTriggerFactory? = nil
    ) {
        library = SkyAlbumCoordinatorApplyScript.makeLibrary(
            photos: photos.map(SkyFixture.photo), albums: hasAlbum ? [SkyAlbumDiffScript.album(1)] : []
        )
        var stored = base
        if hasAlbum {
            stored.changeToken = library.token
        }
        store = FakeSkyRecordStore(records: records, state: stored)
        // 記録の大きさ（0 バイトは既定の値と見分けられないので使わない）
        store.storageBytesValue = 1000
        let classifier = FakeSkyClassifier(library: library)
        classifier.fallback = SkyClassification(verdict: .sky, isHighConfidence: false)
        // 止まった時計。@Sendable の中では値を写して使う
        let stoppedClock = SkyAlbumCoordinatorScript.clock
        let scanner = SkyPhotoScanner(
            reader: library, classifier: classifier, store: store, conditions: conditions,
            policy: SkyAlbumCoordinatorScript.policy, now: { stoppedClock }
        )
        let parts = SkyAlbumCoordinatorScript.parts(
            library: library, store: store, scanner: scanner, conditions: conditions, notificationCenter: center, log: log
        )
        guard let made = SkyAlbumCoordinatorScript.real(parts) as? SkyAlbumCoordinator else {
            return nil
        }
        coordinator = made
        let sleeper = sleeper
        // 渡さなければ本物の引き金
        let make = makeTrigger ?? SkyAlbumDiffTriggerScript.real
        trigger = make(center, { await sleeper.sleep($0) }, { [weak self] in
            self?.starts += 1
            return made.startDiffScan()
        })
    }

    /// アプリが前に出た。始めるなら、待ちに入る（待たない作りでは差分が始まる）まで進める
    func becomeActive() async {
        let asked = sleeper.requests.count
        let started = starts
        guard let task = trigger?.handleBecameActive() else {
            return
        }
        triggered.append(task)
        await until { self.sleeper.requests.count > asked || self.starts > started }
    }

    /// OS の「裏へ回った」の知らせを送る（係と引き金の両方に届く）
    func enterBackground() {
        center.post(name: UIApplication.didEnterBackgroundNotification, object: nil)
    }

    /// 待ちを終わらせ、始まった差分の終わりまで待つ
    func finishWait() async {
        sleeper.releaseAll()
        for task in triggered {
            await SkyAlbumCoordinatorScanScript.wait(task, upTo: SkyAlbumCoordinatorScript.streamTimeoutSeconds)
        }
    }

    /// 並べ直された差分も終わり、呼び出し・計測・保存が 0.5 秒変わらなくなるまで待つ
    /// - Returns: 上限までに落ち着いたか（回り続ける作りでは false）
    func settle() async -> Bool {
        let deadline = Date().addingTimeInterval(SkyAlbumCoordinatorScript.streamTimeoutSeconds)
        var last = [-1]
        while Date() < deadline {
            let now = [library.calls.count, log.events.count, store.commitAttempts]
            if now == last {
                return true
            }
            last = now
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
        return false
    }

    /// 判定中の写真に止める知らせが届く（取り出しの処理が取り消される）まで待つ。届かなければ上限の 1 秒で進む
    func untilStopped() async {
        try? await Task.sleep(nanoseconds: UInt64(SkyAlbumCoordinatorScript.waitSeconds * 1_000_000_000))
    }

    /// condition が真になるまで待つ（上限 1 秒）
    func until(_ condition: @MainActor () -> Bool) async {
        let deadline = Date().addingTimeInterval(SkyAlbumCoordinatorScript.waitSeconds)
        while !condition(), Date() < deadline {
            try? await Task.sleep(nanoseconds: 1_000_000)
        }
    }
}

// MARK: - 場面

/// 場面の 1 手
private enum SkyAlbumDiffTriggerStep {
    /// アプリが前に出た
    case active
    /// アプリが裏へ回った
    case background
    /// 待ちが終わった
    case finishWait
    /// 本機能をオフにした
    case off
    /// 新しい写真を撮った
    case insert([Int])
    /// 「新しい写真を判定」を始め、1 枚目の途中で裏へ回る・中断する。スキャンの終わりまで待つ
    case scanUntilBackground
    case scanUntilPause
}

/// 見る項目
private enum SkyAlbumDiffTriggerItem: String, CaseIterable {
    case waits = "待ち"
    case starts = "開始"
    case calls = "呼び出し"
    case events = "計測"
    case state = "状態"
    case lastScan = "最後の回"
    case storeExists = "置き場"
}

/// 場面の結果
private struct SkyAlbumDiffTriggerOutcome {
    /// 待ちに入った回数（秒数は、どれも 3 秒のはず）
    let waits: Int
    /// 手が終わるごとの、始めた差分の数
    let starts: [Int]
    let calls: [FakeSkyLibraryCall]
    let events: [SkyAlbumEvent]
    let state: SkyAlbumFeatureState
    var lastScan: SkyScanProgress?
    var storeExists = true
}

private struct SkyAlbumDiffTriggerScene {
    let label: String
    /// 使ったことのない端末か（置き場も記録もアルバムも無い）
    var isUnused = false
    let steps: [SkyAlbumDiffTriggerStep]
    let expected: SkyAlbumDiffTriggerOutcome
}

/// 引き金の場面の表と流し手
@MainActor
enum SkyAlbumDiffTriggerScript {
    typealias Script = SkyAlbumCoordinatorScript
    typealias Scan = SkyAlbumCoordinatorScanScript
    typealias Apply = SkyAlbumCoordinatorApplyScript
    typealias Diff = SkyAlbumDiffScript

    /// 本物の引き金を組む
    static let real: SkyAlbumDiffTriggerFactory = { center, sleep, start in
        SkyAlbumDiffTrigger(notificationCenter: center, sleep: sleep, start: start)
    }

    // MARK: 見本の値（画面のテストでも使う）

    /// 追加済みの 1・確認待ちの空 2・除外の 3
    static let records = [Apply.added(1), Apply.plain(2), Apply.excluded(3)]
    /// 判定する前の件数
    static let baseCounts = Scan.counts(sky: 3, awaitingReview: 1, added: 1, excluded: 1)
    /// 5 と 4 を判定し終えた件数
    static let fullCounts = Scan.counts(sky: 5, awaitingReview: 3, added: 1, excluded: 1)

    /// 比較から計画までの呼び出し（known は、読んだときに記録のある写真）
    static func planned(_ known: Int...) -> [FakeSkyLibraryCall] {
        [
            Apply.albumCall(1), Apply.existingCall(1, 3), Diff.changes(1), Apply.targetsCall,
            .existingIDs(Set(known.map(SkyFixture.photo))),
        ]
    }

    /// 差分が photos 枚を判定し終えた計測（どれも空。1 回の走りは 200 ミリ秒）
    static func judgedEvents(_ photos: Int) -> [SkyAlbumEvent] {
        [
            .scanStarted(kind: .diff, totalCount: photos),
            Scan.finished(.diff, .completed, sky: photos, ms: Scan.ms(200 / photos)),
        ]
    }

    /// 5 と 4 を判定する差分の呼び出し
    static let judgeCalls = planned(1, 2, 3) + [Scan.fetch(5), Scan.fetch(4)]

    // MARK: 場面

    /// 5 と 4 を 1 回だけ判定した結果
    private static func judgedOnce(waits: Int, starts: [Int]) -> SkyAlbumDiffTriggerOutcome {
        SkyAlbumDiffTriggerOutcome(
            waits: waits, starts: starts, calls: judgeCalls, events: judgedEvents(2), state: .idle(fullCounts)
        )
    }

    /// 「新しい写真を判定」が 1 枚目の途中で止まり、戻った後の差分が残りを判定した結果。最後の回は、止まったまま残る
    /// （2026-12-26 に利用者が決めた。初回スキャンは、差分が始まらないので続かない）
    private static func resumedByDiff(_ result: SkyAlbumScanResult, _ phase: SkyScanPhase) -> SkyAlbumDiffTriggerOutcome {
        SkyAlbumDiffTriggerOutcome(
            waits: 1, starts: [0, 0, 1],
            calls: [Apply.targetsCall, Scan.fetch(5)] + planned(1, 2, 3, 5) + [Scan.fetch(5), Scan.fetch(4)],
            events: [.scanStarted(kind: .newPhotos, totalCount: 2), Scan.finished(.newPhotos, result, pending: 1)] + judgedEvents(2),
            state: .idle(fullCounts),
            lastScan: Scan.progress(.newPhotos, total: 2, pending: [.interrupted: 1], phase)
        )
    }

    private static let launch = SkyAlbumDiffTriggerScene(
        label: "T1 起動", steps: [.active, .finishWait], expected: judgedOnce(waits: 1, starts: [0, 1])
    )
    private static let pulledDown = SkyAlbumDiffTriggerScene(
        label: "T2 裏へ回らずに戻る", steps: [.active, .finishWait, .active, .finishWait],
        expected: judgedOnce(waits: 1, starts: [0, 1, 1, 1])
    )
    private static let returned = SkyAlbumDiffTriggerScene(
        label: "T3 裏から戻る", steps: [.active, .finishWait, .background, .insert([6]), .active, .finishWait],
        expected: SkyAlbumDiffTriggerOutcome(
            waits: 2, starts: [0, 1, 1, 1, 1, 2], calls: judgeCalls + planned(1, 2, 3, 4, 5) + [Scan.fetch(6)],
            events: judgedEvents(2) + judgedEvents(1),
            state: .idle(Scan.counts(sky: 6, awaitingReview: 4, added: 1, excluded: 1))
        )
    )
    private static let backgroundWhileWaiting = SkyAlbumDiffTriggerScene(
        label: "T4 待つ間に裏へ回って戻る", steps: [.active, .background, .finishWait, .active, .finishWait],
        expected: judgedOnce(waits: 2, starts: [0, 0, 0, 0, 1])
    )
    private static let pulledDownWhileWaiting = SkyAlbumDiffTriggerScene(
        label: "T6 待つ間に、裏へ回らずに戻る", steps: [.active, .active, .finishWait],
        expected: judgedOnce(waits: 1, starts: [0, 0, 1])
    )

    private static let scenes: [SkyAlbumDiffTriggerScene] = [
        launch, pulledDown, returned, backgroundWhileWaiting,
        // オフは引き金では見ない。差分が門で止まり、写真ライブラリを読まず、判定の計測も送らない
        SkyAlbumDiffTriggerScene(
            label: "T5 待つ間にオフ", steps: [.active, .off, .finishWait],
            expected: SkyAlbumDiffTriggerOutcome(
                waits: 1, starts: [0, 0, 1], calls: [], events: [.enabledChanged(enabled: false)], state: .off
            )
        ),
        pulledDownWhileWaiting,
        SkyAlbumDiffTriggerScene(
            label: "T8 使ったことのない端末", isUnused: true, steps: [.active, .finishWait],
            expected: SkyAlbumDiffTriggerOutcome(
                waits: 1, starts: [0, 1], calls: [], events: [], state: .off, storeExists: false
            )
        ),
        SkyAlbumDiffTriggerScene(
            label: "T9 裏で止まった「新しい写真」の後に戻る", steps: [.scanUntilBackground, .active, .finishWait],
            expected: resumedByDiff(.stopped, .stopped(nil))
        ),
        SkyAlbumDiffTriggerScene(
            label: "T10 中断した「新しい写真」の後に戻る", steps: [.scanUntilPause, .active, .finishWait],
            expected: resumedByDiff(.paused, .pausedByUser)
        ),
    ]

    // MARK: 流す

    /// 本物の引き金に全部の場面を流し、破れを返す（空なら守れている）
    static func realProblems() async -> (labels: [String], problems: [String]) {
        await (scenes.map(\.label), problems(scenes, real))
    }

    /// 壊した引き金に場面を流す。返すのは、見つけた破れと、書き出した破れ
    fileprivate static func flawed(_ flaw: FlawedSkyAlbumDiffTrigger.Flaw) async -> (found: [String], expected: [String]) {
        let chosen: [(scene: SkyAlbumDiffTriggerScene, items: [SkyAlbumDiffTriggerItem])] = switch flaw {
        case .always:
            // 2 回目の差分は、比較と計画だけして、判定する写真が無い（計測と状態は変わらない）
            [(pulledDown, [.waits, .starts, .calls]), (pulledDownWhileWaiting, [.waits, .starts, .calls])]
        case .noWait:
            [(launch, [.waits, .starts])]
        case .keepsWaiting:
            [(backgroundWhileWaiting, [.starts, .calls])]
        case .noRearm:
            // T4 は 1 回も始まらないので、係は何も読まず、状態は作った直後の off のまま
            [
                (returned, [.waits, .starts, .calls, .events, .state]),
                (backgroundWhileWaiting, [.waits, .starts, .calls, .events, .state]),
            ]
        }
        let found = await problems(chosen.map(\.scene)) { center, sleep, start in
            FlawedSkyAlbumDiffTrigger(flaw: flaw, notificationCenter: center, sleep: sleep, start: start)
        }
        return (found, chosen.flatMap { pair in pair.items.map { line(pair.scene, $0) } })
    }

    private static func line(_ scene: SkyAlbumDiffTriggerScene, _ item: SkyAlbumDiffTriggerItem) -> String {
        "\(scene.label)・\(item.rawValue)：期待と違う"
    }

    private static func problems(
        _ scenes: [SkyAlbumDiffTriggerScene], _ makeTrigger: @escaping SkyAlbumDiffTriggerFactory
    ) async -> [String] {
        var found: [String] = []
        for scene in scenes {
            let rig = scene.isUnused
                ? SkyAlbumDiffTriggerRig(photos: [2, 1], records: [], base: .initial, hasAlbum: false, makeTrigger: makeTrigger)
                : SkyAlbumDiffTriggerRig(photos: [5, 4, 3, 2, 1], records: records, makeTrigger: makeTrigger)
            guard let rig else {
                found.append("\(scene.label)・係を組めない")
                continue
            }
            var starts: [Int] = []
            for step in scene.steps {
                await play(step, on: rig)
                starts.append(rig.starts)
            }
            if await !rig.settle() {
                found.append("\(scene.label)・落ち着かない")
            }
            let expected = scene.expected
            let storeExists = await rig.store.storeExists()
            for item in SkyAlbumDiffTriggerItem.allCases {
                let holds = switch item {
                case .waits: rig.sleeper.requests == Array(repeating: 3, count: expected.waits)
                case .starts: starts == expected.starts
                case .calls: rig.library.calls == expected.calls
                case .events: rig.log.events == expected.events
                case .state: rig.coordinator.state == expected.state
                case .lastScan: rig.coordinator.lastScan == expected.lastScan
                case .storeExists: storeExists == expected.storeExists
                }
                if !holds {
                    found.append(line(scene, item))
                }
            }
        }
        return found
    }

    private static func play(_ step: SkyAlbumDiffTriggerStep, on rig: SkyAlbumDiffTriggerRig) async {
        switch step {
        case .active:
            await rig.becomeActive()
        case .background:
            rig.enterBackground()
        case .finishWait:
            await rig.finishWait()
        case .off:
            await rig.coordinator.setEnabled(false)
        case let .insert(numbers):
            rig.library.insertPhotos(numbers.map(SkyFixture.photo))
        case .scanUntilBackground:
            await scan(on: rig) { rig in
                rig.enterBackground()
                await rig.untilStopped()
            }
        case .scanUntilPause:
            await scan(on: rig) { await $0.coordinator.pauseScan() }
        }
    }

    /// 「新しい写真を判定」を始め、1 枚目の取り出しの直前に act をして、終わりまで待つ
    private static func scan(
        on rig: SkyAlbumDiffTriggerRig, act: @escaping @MainActor (SkyAlbumDiffTriggerRig) async -> Void
    ) async {
        rig.library.setImageFetchHook { @MainActor [weak rig] _, fetchNumber in
            guard let rig, fetchNumber == 1 else {
                return
            }
            await act(rig)
        }
        await Scan.wait(rig.coordinator.startScan(.newPhotos), upTo: Script.streamTimeoutSeconds)
        rig.library.setImageFetchHook(nil)
    }
}

// MARK: - テスト

@MainActor
final class SkyAlbumDiffTriggerTests: XCTestCase {
    // MARK: 本物

    /// 起動と、裏から戻ったときだけ、3 秒待ってから差分を始める（T1〜T6・T8〜T10）
    func testTriggerStartsDiffOnLaunchAndReturn() async {
        let (labels, problems) = await SkyAlbumDiffTriggerScript.realProblems()
        XCTAssertEqual(SkyRuleTable.holdProblems(labels: labels, problems: problems), [])
    }

    /// 待ちを差し替えない本物の引き金が、本当に 3 秒待つ（T7。遅い分には見ない＝重い Mac でも揺れない）
    func testDefaultWaitTakesThreeSeconds() async throws {
        var startedAt: Date?
        let trigger = SkyAlbumDiffTrigger(notificationCenter: NotificationCenter(), start: {
            startedAt = Date()
            return Task {}
        })
        let calledAt = Date()
        let task = try XCTUnwrap(trigger.handleBecameActive())
        await task.value
        let elapsed = try XCTUnwrap(startedAt).timeIntervalSince(calledAt)
        // 時計のずれの分だけ、少しゆるめる
        XCTAssertGreaterThanOrEqual(elapsed, 2.9)
    }

    // MARK: 陽性対照

    /// 前に出るたびに始める作り
    func testPositiveControlAlwaysStartsFails() async {
        await assertCaught(.always, "前に出るたびに始める作りでは確かめが失敗するはず")
    }

    /// 待たずに始める作り
    func testPositiveControlNoWaitFails() async {
        await assertCaught(.noWait, "待たずに始める作りでは確かめが失敗するはず")
    }

    /// 裏へ回っても、待っている分を取り消さない作り
    func testPositiveControlKeepsWaitingFails() async {
        await assertCaught(.keepsWaiting, "裏へ回っても取り消さない作りでは確かめが失敗するはず")
    }

    /// 裏へ回っても、次に戻ったときの分を立て直さない作り
    func testPositiveControlNoRearmFails() async {
        await assertCaught(.noRearm, "次の分を立て直さない作りでは確かめが失敗するはず")
    }

    private func assertCaught(
        _ flaw: FlawedSkyAlbumDiffTrigger.Flaw, _ reason: String, file: StaticString = #filePath, line: UInt = #line
    ) async {
        let result = await SkyAlbumDiffTriggerScript.flawed(flaw)
        SkyRuleTable.assertFlawCaught(result.found, expected: result.expected, reason, file: file, line: line)
    }
}
