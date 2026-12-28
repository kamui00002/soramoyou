//
//  SkyAlbumCoordinatorDiffJudgeTests.swift ⭐️
//  SoramoyouTests
//
//  空写真の自動アルバムの係の、差分スキャンの「判定・背面の知らせ・利用者の操作に譲る動き・計測」のテスト
//  （Kiro sky-photo-auto-album タスク20.1 の段 3）
//
//  - 既定の場面：写真は新しい順に 5・4・3・2・1。1 は追加済み、2 は確認待ちの空、3 は除外、5 と 4 は記録の無い新しい写真。
//    差分スキャンは 5 → 4 の順に 1 枚ずつ判定し、最後に 1 回で保存する
//  - 「判定の途中」は、判定用の画像を取り出す直前の処理で作る。操作はそこで呼ぶだけにし、終わりは外で待つ
//    （差分の間の操作は、断られずに列で待つ。処理の中で終わりを待つと、差分と待ち合って固まるため）
//  - 止まれが届いたことは、取り出しの処理が取り消されたことで見る（スキャンは、止まれを受けたら判定中の写真の処理を取り消す）。
//    届かない作りでは、上限（1 秒）だけ待って進む＝判定が続いて赤になる
//  - 見る項目は、状態・記録・呼び出し・計測・最後の回・順（返った順）・受け取り（最後に残った背面の知らせの受け取りの数）
//  - 限り：
//    - スキャンは actor の実物なので包めない。次の作りの陽性対照は無い（本体を直す前の赤だけで見た）：譲らない作り・
//      差分あての止まれの配達を待たずに列を空ける作り・受け取りを早く外す作り・もう譲った差分を並べ直す作り
//    - 「自動追加が OFF でも加える作り」の陽性対照は、加える道ができる 21.3 で作る。ここでは、加える呼び出しが無いことだけを見る
//    - 本物の写真ライブラリ・端末の温度・本物の背面の知らせでは見ていない
//

import Combine
import Foundation
@testable import Soramoyou
import UIKit
import XCTest

// MARK: - 道具

/// 背面の知らせの受け取りの数を数える、知らせの係
final class SkyAlbumDiffCountingCenter: NotificationCenter, @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    /// 今付いている受け取りの数
    var activeCount: Int {
        lock.withLock { count }
    }

    override func addObserver(
        forName name: NSNotification.Name?, object obj: Any?, queue: OperationQueue?,
        using block: @escaping @Sendable (Notification) -> Void
    ) -> any NSObjectProtocol {
        lock.withLock { count += 1 }
        return super.addObserver(forName: name, object: obj, queue: queue, using: block)
    }

    override func removeObserver(_ observer: Any) {
        lock.withLock { count -= 1 }
        super.removeObserver(observer)
    }
}

/// 1 回目の問いにだけ本物の答えを返し、2 回目からは「低電力でない・高温でない」と答える端末の状態
private final class SkyAlbumDiffForgetfulConditions: SkyDeviceConditionsProviding, @unchecked Sendable {
    private let base: any SkyDeviceConditionsProviding
    private let lock = NSLock()
    private var thermalReads = 0
    private var lowPowerReads = 0

    init(base: any SkyDeviceConditionsProviding) {
        self.base = base
    }

    var thermal: SkyThermalLevel {
        let isFirst = lock.withLock { () -> Bool in
            thermalReads += 1
            return thermalReads == 1
        }
        return isFirst ? base.thermal : .normal
    }

    var isLowPowerMode: Bool {
        let isFirst = lock.withLock { () -> Bool in
            lowPowerReads += 1
            return lowPowerReads == 1
        }
        return isFirst ? base.isLowPowerMode : false
    }

    func events() -> AsyncStream<SkyDeviceConditionEvent> {
        base.events()
    }
}

// MARK: - 場面を流す台

/// 1 つの場面の部品と、場面の途中でする手（自動追加のテストも使う・タスク21.3）
@MainActor
final class SkyAlbumDiffStage {
    let library: FakeSkyLibrary
    let store: FakeSkyRecordStore
    let conditions: SkyScannerConditions
    let center: SkyAlbumDiffCountingCenter
    let log: SkyAlbumCoordinatorEventLog
    let coordinator: SkyAlbumCoordinator
    /// 返った順の覚え書き
    private(set) var notes: [String] = []
    /// 途中で呼んだ操作（場面の終わりに、全部の終わりを待つ）
    private var tasks: [Task<Void, Never>] = []

    init(
        library: FakeSkyLibrary, store: FakeSkyRecordStore, conditions: SkyScannerConditions, center: SkyAlbumDiffCountingCenter,
        log: SkyAlbumCoordinatorEventLog, coordinator: SkyAlbumCoordinator
    ) {
        self.library = library
        self.store = store
        self.conditions = conditions
        self.center = center
        self.log = log
        self.coordinator = coordinator
    }

    func note(_ text: String) {
        notes.append(text)
    }

    /// 終わりを後で待つ Task を覚える
    func keep(_ task: Task<Void, Never>) {
        tasks.append(task)
    }

    /// 操作を呼ぶだけにして、返ったら順に書く（ここでは終わりを待たない）
    func launch(_ name: String, _ operation: @escaping @MainActor (SkyAlbumCoordinator) async -> Void) {
        let coordinator = coordinator
        keep(Task { @MainActor in
            await operation(coordinator)
            self.note(name)
        })
    }

    /// OS の「背面に回った」の知らせを送る（主スレッドから）
    func postBackground() {
        center.post(name: UIApplication.didEnterBackgroundNotification, object: nil)
    }

    /// 判定中の写真に止まれが届く（取り出しの処理が取り消される）まで待つ。届かなければ上限で進む
    func untilStopped() async {
        try? await Task.sleep(nanoseconds: UInt64(SkyAlbumCoordinatorScript.waitSeconds * 1_000_000_000))
    }

    /// 途中で呼んだ操作の全部が返るまで待つ（1 つにつき上限 seconds 秒）
    func waitForLaunched(upTo seconds: TimeInterval) async {
        for task in tasks {
            await SkyAlbumCoordinatorScanScript.wait(task, upTo: seconds)
        }
    }

    /// 列が空になるまで待つ（並べ直された差分も終わらせる。読み直しは譲らせず、写真ライブラリも呼ばない）
    func drain() async {
        await waitForLaunched(upTo: SkyAlbumCoordinatorScript.streamTimeoutSeconds)
        let coordinator = coordinator
        await SkyAlbumCoordinatorScanScript.wait(
            Task { await coordinator.reloadState() }, upTo: SkyAlbumCoordinatorScript.streamTimeoutSeconds
        )
    }

    /// 差分スキャンを呼び、終わりを待つ
    func diff() async {
        await wait(coordinator.startDiffScan())
    }

    func wait(_ task: Task<Void, Never>) async {
        await SkyAlbumCoordinatorScanScript.wait(task, upTo: SkyAlbumCoordinatorScript.streamTimeoutSeconds)
    }
}

/// 場面の 1 手（台を受け取って動かす）
typealias SkyAlbumDiffAct = @MainActor (SkyAlbumDiffStage) async -> Void

/// 判定の場面（自動追加のテストも使う・タスク21.3）
struct SkyAlbumDiffJudgeScene {
    let label: String
    var base: SkyAlbumStoreState = SkyAlbumDiffScript.on
    var photos: [Int] = [5, 4, 3, 2, 1]
    var records: [SkyPhotoRecord] = SkyAlbumDiffJudgeScript.records
    var verdicts: [Int: SkyVerdict] = [:]
    /// 高信頼度の空と判定する写真（既定は 1 枚も無い＝自動追加の対象が無い・タスク21.3）
    var highConfidence: Set<Int> = []
    /// 専用アルバムのはじめの様子
    var albums: [SkyAlbumCoordinatorApplyAlbum] = [SkyAlbumDiffScript.album(1)]
    /// 設定の値（自動追加の条件・タスク21.3）
    var configuration = SkyAlbumCoordinatorScript.configuration
    var imageOutcomes: [Int: FakeSkyImageOutcome] = [:]
    /// 何枚目かの画像の取り出しの直前にすること
    var onFetch: [Int: SkyAlbumDiffAct] = [:]
    /// 1 回目の保存の直前にすること
    var onFirstCommit: SkyAlbumDiffAct?
    /// 場面の手（既定は、差分スキャンを 1 回）
    var play: SkyAlbumDiffAct = { await $0.diff() }
    let expected: SkyAlbumDiffOutcome
    var notes: [String] = []
    /// 手が終わった直後の状態で比べる（既定は列が空になった後。列を空にする読み直しは、失敗の表示を件数に戻すため・タスク21.3）
    var comparesStateBeforeDrain = false
}

// MARK: - 台本

@MainActor
enum SkyAlbumDiffJudgeScript {
    typealias Script = SkyAlbumCoordinatorScript
    typealias Scan = SkyAlbumCoordinatorScanScript
    typealias Apply = SkyAlbumCoordinatorApplyScript
    typealias OpenScript = SkyAlbumCoordinatorOpenScript
    typealias Diff = SkyAlbumDiffScript

    // MARK: 見本の値

    nonisolated static let records = [Apply.added(1), Apply.plain(2), Apply.excluded(3)]

    /// 自動追加を OFF にした状態の行
    nonisolated static let withoutAutoAdd: SkyAlbumStoreState = {
        var state = SkyAlbumDiffScript.on
        state.settings.isAutoAddEnabled = false
        return state
    }()

    /// 途中で止まった 5（記録が無かったので、未処理の記録ができる）
    static let interrupted5 = Scan.pending(5, .interrupted)
    static let scanned4 = OpenScript.scanned(4)
    static let scanned5 = OpenScript.scanned(5)

    /// 画面を開いたときと同じ比較
    static let compareCalls = [Apply.albumCall(1), Apply.existingCall(1, 3)]

    /// 比較から計画までの呼び出し（known は、読んだときに記録のある写真）
    static func planned(_ known: Int...) -> [FakeSkyLibraryCall] {
        compareCalls + [Diff.changes(1), Apply.targetsCall, .existingIDs(Set(known.map(SkyFixture.photo)))]
    }

    /// 1 枚目の途中で止まった差分の呼び出し
    static let stoppedCalls = planned(1, 2, 3) + [Scan.fetch(5)]
    /// 並べ直した差分の呼び出し（5 は未処理の記録がある）
    static let resumedCalls = planned(1, 2, 3, 5) + [Scan.fetch(5), Scan.fetch(4)]

    static func started(_ total: Int) -> SkyAlbumEvent {
        .scanStarted(kind: .diff, totalCount: total)
    }

    /// 5 と 4 を判定し終えた計測
    static let fullEvents = [started(2), Scan.finished(.diff, .completed, sky: 2, ms: Scan.ms(100))]
    /// 1 枚目の途中で止まった計測
    static let stoppedEvents = [started(2), Scan.finished(.diff, .stopped, pending: 1)]

    /// 判定する前の件数
    static let baseCounts = Scan.counts(sky: 3, awaitingReview: 1, added: 1, excluded: 1)
    /// 5 と 4 を判定し終えた件数
    static let fullCounts = Scan.counts(sky: 5, awaitingReview: 3, added: 1, excluded: 1)
    /// 1 枚目の途中で止まった件数
    static let stoppedCounts = Scan.counts(sky: 3, awaitingReview: 1, added: 1, excluded: 1, pending: [.interrupted: 1])

    /// 5 と 4 を判定し終えた結果（写真ライブラリの印は変わらないので、書くのは判定の保存だけ）。events を省くと fullEvents
    static func full(
        calls: [FakeSkyLibraryCall], events: [SkyAlbumEvent]? = nil, saves: Int = 1, lastScan: SkyScanProgress? = nil
    ) -> SkyAlbumDiffOutcome {
        SkyAlbumDiffOutcome(
            state: .idle(fullCounts),
            record: Diff.trace(
                Array(repeating: nil, count: saves), state: Diff.state(1), records: records + [scanned4, scanned5]
            ),
            calls: calls, events: events ?? fullEvents, lastScan: lastScan
        )
    }

    /// 1 枚目の途中で止まり、並べ直されなかった結果
    static func stopped(after calls: [FakeSkyLibraryCall] = []) -> SkyAlbumDiffOutcome {
        SkyAlbumDiffOutcome(
            state: .idle(stoppedCounts),
            record: Diff.trace([nil], state: Diff.state(1), records: records + [interrupted5]),
            calls: stoppedCalls + calls, events: stoppedEvents
        )
    }

    /// 印を保存した後、判定の前に止まった結果（2 の判定し直しの印が残り、計測は無い）
    static let markedOnly = SkyAlbumDiffOutcome(
        state: .idle(baseCounts),
        record: Diff.trace([Diff.state(2)], state: Diff.state(2), records: [Apply.added(1), Diff.marked(2), Apply.excluded(3)]),
        calls: planned(1, 2, 3)
    )

    /// 利用者の「新しい写真を判定」の計測と進み具合
    static let manualStarted = SkyAlbumEvent.scanStarted(kind: .newPhotos, totalCount: 2)
    static let manualFull = [manualStarted, Scan.finished(.newPhotos, .completed, sky: 2, ms: Scan.ms(100))]
    static let manualFullScan = Scan.progress(.newPhotos, total: 2, judged: 2, sky: 2, .completed)

    /// 写真 2 を編集してから差分スキャン
    static let editThenDiff: SkyAlbumDiffAct = { stage in
        stage.library.editPhotos([SkyFixture.photo(2)])
        await stage.diff()
    }

    /// 1 枚目の途中で操作を呼び、止まれが届くまで待つ
    static func operating(
        _ name: String, _ operation: @escaping @MainActor (SkyAlbumCoordinator) async -> Void
    ) -> [Int: SkyAlbumDiffAct] {
        [1: { stage in
            stage.launch(name, operation)
            await stage.untilStopped()
        }]
    }

    /// 並べ直した差分の 1 枚目で、途中で呼んだ操作がもう返っているかを順に残す
    static let noteSecondJudging: SkyAlbumDiffAct = { stage in
        await stage.waitForLaunched(upTo: SkyAlbumCoordinatorScript.waitSeconds)
        stage.note("判定の続き")
    }

    // MARK: 判定（J）

    static let judgeScenes: [SkyAlbumDiffJudgeScene] = [
        // 空と保留は確認待ちに置く。自動追加が OFF なので、アルバムへ加える呼び出しは無い（10.3・10.4）
        SkyAlbumDiffJudgeScene(
            label: "J1 空・保留・非該当", base: withoutAutoAdd, photos: [6, 5, 4, 3, 2, 1], verdicts: [4: .hold, 6: .nonSky],
            expected: SkyAlbumDiffOutcome(
                state: .idle(Scan.counts(sky: 4, hold: 1, nonSky: 1, awaitingReview: 3, added: 1, excluded: 1)),
                record: Diff.trace(
                    [nil], state: Diff.state(1, withoutAutoAdd),
                    records: records + [Scan.judged(4, .hold), scanned5, Scan.judged(6, .nonSky)]
                ),
                calls: planned(1, 2, 3) + [Scan.fetch(6), Scan.fetch(5), Scan.fetch(4)],
                events: [started(3), Scan.finished(.diff, .completed, sky: 1, hold: 1, nonSky: 1, ms: Scan.ms(70))]
            )
        ),
        // 計画で書く物が無くても、未処理の写真は判定する。端末に無いままなら未処理のまま
        SkyAlbumDiffJudgeScene(
            label: "J2 変更なしで未処理だけ", photos: [4, 3, 2, 1], records: records + [SkyFixture.record(4, .pending(.iCloudOnly))],
            imageOutcomes: [4: .inCloudOnly],
            expected: SkyAlbumDiffOutcome(
                state: .idle(Scan.counts(sky: 3, awaitingReview: 1, added: 1, excluded: 1, pending: [.iCloudOnly: 1])),
                record: Diff.trace([nil], state: Diff.state(1), records: records + [Scan.pending(4, .iCloudOnly)]),
                calls: planned(1, 2, 3, 4) + [Scan.fetch(4)],
                events: [started(1), Scan.finished(.diff, .completed, pending: 1)]
            )
        ),
        SkyAlbumDiffJudgeScene(
            label: "J4 判定の途中で許可が下がる", onFetch: [2: { $0.library.authorization = .limited }],
            expected: SkyAlbumDiffOutcome(
                state: .needsPermission(.limited),
                record: Diff.trace(
                    [nil], state: Diff.state(1), records: records + [Scan.pending(4, .permissionChanged), scanned5]
                ),
                calls: planned(1, 2, 3) + [Scan.fetch(5), Scan.fetch(4)],
                events: [
                    started(2), Scan.finished(.diff, .stopped, sky: 1, pending: 1, ms: Scan.ms(200)), .error(.permissionChanged),
                ]
            )
        ),
        // 判定の保存の失敗：送るが、記録は読めるので件数の画面のまま（利用者のスキャンと同じ）
        SkyAlbumDiffJudgeScene(
            label: "J5 判定の保存の失敗", onFetch: [1: { $0.store.errors.commit = .saveFailed }],
            expected: SkyAlbumDiffOutcome(
                state: .idle(baseCounts), record: Diff.trace(attempts: 1, state: Diff.state(1), records: records),
                calls: planned(1, 2, 3) + [Scan.fetch(5), Scan.fetch(4)],
                events: [started(2), Scan.finished(.diff, .stopped), .error(.unknown)]
            )
        ),
        SkyAlbumDiffJudgeScene(
            label: "J6 印の保存の間に低電力", onFirstCommit: { await $0.conditions.send(.lowPowerChanged(true)) },
            play: editThenDiff, expected: markedOnly
        ),
        SkyAlbumDiffJudgeScene(
            label: "J6 印の保存の間に高温", onFirstCommit: { await $0.conditions.send(.thermalChanged(.high)) },
            play: editThenDiff, expected: markedOnly
        ),
        // 判定中の 5 は終わらせて保存し、4 は始めない。冷めるのを待たずに終わる（待つと列がふさがる）
        SkyAlbumDiffJudgeScene(
            label: "J7 判定の途中で高温", onFetch: [1: { await $0.conditions.send(.thermalChanged(.high)) }],
            expected: SkyAlbumDiffOutcome(
                state: .idle(Scan.counts(sky: 4, awaitingReview: 2, added: 1, excluded: 1)),
                record: Diff.trace([nil], state: Diff.state(1), records: records + [scanned5]),
                calls: stoppedCalls,
                events: [started(2), Scan.finished(.diff, .stopped, sky: 1, ms: Scan.ms(200))]
            )
        ),
    ]

    // MARK: 背面（B）

    static let backgroundScenes: [SkyAlbumDiffJudgeScene] = [
        SkyAlbumDiffJudgeScene(
            label: "B1 判定の途中で背面の知らせ",
            onFetch: [1: { stage in
                stage.postBackground()
                await stage.untilStopped()
            }],
            expected: stopped()
        ),
        SkyAlbumDiffJudgeScene(
            label: "B2 並んですぐ背面の知らせ",
            play: { stage in
                let task = stage.coordinator.startDiffScan()
                stage.postBackground()
                await stage.wait(task)
            },
            expected: SkyAlbumDiffOutcome(
                state: .idle(baseCounts), record: Diff.trace(state: Diff.state(1), records: records), calls: []
            )
        ),
        // 利用者のスキャンが終わっても、後ろの差分の分の受け取りは残る。端末に無かった 4 を、差分が判定し直す途中で背面
        SkyAlbumDiffJudgeScene(
            label: "B3 利用者のスキャンの後ろの差分に背面の知らせ", imageOutcomes: [4: .inCloudOnly],
            onFetch: [
                1: { $0.keep($0.coordinator.startDiffScan()) },
                3: { stage in
                    stage.postBackground()
                    await stage.untilStopped()
                },
            ],
            play: { await $0.wait($0.coordinator.startScan(.newPhotos)) },
            expected: SkyAlbumDiffOutcome(
                state: .idle(Scan.counts(sky: 4, awaitingReview: 2, added: 1, excluded: 1, pending: [.interrupted: 1])),
                record: Diff.trace(
                    [nil, nil], state: Diff.state(1), records: records + [Scan.pending(4, .interrupted), scanned5]
                ),
                calls: [Apply.targetsCall, Scan.fetch(5), Scan.fetch(4)] + planned(1, 2, 3, 4, 5) + [Scan.fetch(4)],
                events: [
                    manualStarted, Scan.finished(.newPhotos, .completed, sky: 1, pending: 1, ms: Scan.ms(200)),
                    started(1), Scan.finished(.diff, .stopped, pending: 1),
                ],
                lastScan: Scan.progress(.newPhotos, total: 2, judged: 1, sky: 1, pending: [.iCloudOnly: 1], .completed)
            )
        ),
        SkyAlbumDiffJudgeScene(
            label: "B4 印の保存の間に背面の知らせ", onFirstCommit: { $0.postBackground() }, play: editThenDiff, expected: markedOnly
        ),
    ]

    // MARK: 操作に譲る（Y1〜Y8・Y14・Y17・Y18）

    static let yieldScenes: [SkyAlbumDiffJudgeScene] = [
        // 差分あての止まれは、後から始まった利用者のスキャンを止めない
        SkyAlbumDiffJudgeScene(
            label: "Y1 新しい写真の判定",
            onFetch: [1: { stage in
                stage.keep(stage.coordinator.startScan(.newPhotos))
                await stage.untilStopped()
            }],
            expected: full(
                calls: stoppedCalls + [Apply.targetsCall, Scan.fetch(5), Scan.fetch(4)], events: stoppedEvents + manualFull,
                saves: 2, lastScan: manualFullScan
            )
        ),
        SkyAlbumDiffJudgeScene(
            label: "Y2 確定", onFetch: operating("確定") { _ = await $0.apply([:]) },
            expected: SkyAlbumDiffOutcome(
                state: .idle(Scan.counts(sky: 3, added: 2, excluded: 1, pending: [.interrupted: 1])),
                record: Diff.trace(
                    [nil, Diff.state(1, windows: [Apply.window(1, 2, 2)])], state: Diff.state(1, windows: [Apply.window(1, 2, 2)]),
                    records: [Apply.added(1), Apply.addedNow(2), Apply.excluded(3), interrupted5]
                ),
                calls: stoppedCalls + [
                    Apply.targetsCall, Apply.albumCall(1), Apply.albumCall(1), Apply.existingCall(2), Apply.addCall([2], to: 1),
                ],
                events: stoppedEvents + [Apply.applied(1, 0, 0, .reused)]
            ),
            notes: ["確定"]
        ),
        SkyAlbumDiffJudgeScene(
            label: "Y3 アルバムから外す", onFetch: operating("外す") { _ = await $0.removeFromAlbum(SkyFixture.photo(1)) },
            expected: SkyAlbumDiffOutcome(
                state: .idle(Scan.counts(sky: 3, awaitingReview: 1, excluded: 2, pending: [.interrupted: 1])),
                record: Diff.trace(
                    [nil, Diff.state(1, windows: [Apply.window(1, 2, 1)])], state: Diff.state(1, windows: [Apply.window(1, 2, 1)]),
                    records: [Apply.removedNow(1), Apply.plain(2), Apply.excluded(3), interrupted5]
                ),
                calls: stoppedCalls + [Apply.albumCall(1), Apply.removeCall([1], from: 1)],
                events: stoppedEvents + [.removed(count: 1, source: .inApp)]
            ),
            notes: ["外す"]
        ),
        SkyAlbumDiffJudgeScene(
            label: "Y4 除外の取り消し", onFetch: operating("取り消し") { _ = await $0.restoreExclusion(SkyFixture.photo(3)) },
            expected: SkyAlbumDiffOutcome(
                state: .idle(Scan.counts(sky: 3, awaitingReview: 2, added: 1, pending: [.interrupted: 1])),
                record: Diff.trace(
                    [nil, nil], state: Diff.state(1), records: [Apply.added(1), Apply.plain(2), Apply.restoredNow(3), interrupted5]
                ),
                calls: stoppedCalls, events: stoppedEvents
            ),
            notes: ["取り消し"]
        ),
        SkyAlbumDiffJudgeScene(
            label: "Y5 作り直し", onFetch: operating("作り直し") { _ = await $0.recreateAlbum() },
            expected: stopped(after: [Apply.albumCall(1)]), notes: ["作り直し"]
        ),
        SkyAlbumDiffJudgeScene(
            label: "Y6 候補を読む", onFetch: operating("候補") { _ = await $0.reviewCandidates() },
            expected: stopped(after: [Apply.targetsCall]), notes: ["候補"]
        ),
        SkyAlbumDiffJudgeScene(
            label: "Y7 選択を書く", onFetch: operating("選択") { _ = await $0.recordReviewChoice(.adopted, for: SkyFixture.photo(2)) },
            expected: SkyAlbumDiffOutcome(
                state: .idle(stoppedCounts),
                record: Diff.trace(
                    [nil, nil], state: Diff.state(1),
                    records: [Apply.added(1), Apply.chosen(2, .sky, .adopted), Apply.excluded(3), interrupted5]
                ),
                calls: stoppedCalls, events: stoppedEvents
            ),
            notes: ["選択"]
        ),
        SkyAlbumDiffJudgeScene(
            label: "Y8 一覧を読む", onFetch: operating("一覧") { _ = await $0.manageLists() },
            expected: stopped(after: [Apply.targetsCall]), notes: ["一覧"]
        ),
        // 始まる前に譲ったら、比較もしない（一覧の読みだけが写真の並びを読む）
        SkyAlbumDiffJudgeScene(
            label: "Y14 始まる前に譲る",
            play: { stage in
                let task = stage.coordinator.startDiffScan()
                _ = await stage.coordinator.manageLists()
                await stage.wait(task)
            },
            expected: SkyAlbumDiffOutcome(
                state: .idle(baseCounts), record: Diff.trace(state: Diff.state(1), records: records), calls: [Apply.targetsCall]
            )
        ),
        SkyAlbumDiffJudgeScene(
            label: "Y17 判定の途中でオフ", onFetch: operating("オフ") { await $0.setEnabled(false) },
            expected: SkyAlbumDiffOutcome(
                state: .off,
                record: Diff.trace(
                    [nil, Diff.state(1, Diff.off)], state: Diff.state(1, Diff.off), records: records + [interrupted5]
                ),
                calls: stoppedCalls, events: stoppedEvents + [.enabledChanged(enabled: false)]
            ),
            notes: ["オフ"]
        ),
        // 差分が終わっても、後ろの利用者のスキャンの分の受け取りは残る（B3 の逆向き・D11）
        SkyAlbumDiffJudgeScene(
            label: "Y18 譲った後の利用者のスキャンに背面の知らせ",
            onFetch: [
                1: { stage in
                    stage.keep(stage.coordinator.startScan(.newPhotos))
                    await stage.untilStopped()
                },
                2: { stage in
                    stage.postBackground()
                    await stage.untilStopped()
                },
            ],
            expected: SkyAlbumDiffOutcome(
                state: .idle(stoppedCounts),
                record: Diff.trace([nil, nil], state: Diff.state(1), records: records + [interrupted5]),
                calls: stoppedCalls + [Apply.targetsCall, Scan.fetch(5)],
                events: stoppedEvents + [manualStarted, Scan.finished(.newPhotos, .stopped, pending: 1)],
                lastScan: Scan.progress(.newPhotos, total: 2, pending: [.interrupted: 1], .stopped(nil))
            )
        ),
    ]

    // MARK: 画面を開いたときの並べ直し（Y9〜Y12）

    static let reopenScenes: [SkyAlbumDiffJudgeScene] = [
        // 開いたときの Task は、並べ直した差分の判定より先に終わる（待たせると、最初の画面のボタンが出ない）
        SkyAlbumDiffJudgeScene(
            label: "Y9 開く",
            onFetch: operating("開いた") { await $0.refreshOnOpen().value }.merging([2: noteSecondJudging]) { $1 },
            expected: full(calls: stoppedCalls + compareCalls + resumedCalls, events: stoppedEvents + fullEvents, saves: 2),
            notes: ["開いた", "判定の続き"]
        ),
        SkyAlbumDiffJudgeScene(
            label: "Y10 添え物を読む",
            onFetch: operating("添え物") { _ = await $0.overviewDetails() }.merging([2: noteSecondJudging]) { $1 },
            expected: full(calls: stoppedCalls + resumedCalls, events: stoppedEvents + fullEvents, saves: 2),
            notes: ["添え物", "判定の続き"]
        ),
        // 開いた分の並べ直しは、始まる前に添え物に譲り、添え物の後ろにもう一度並ぶ（判定の続きは 1 回だけ）
        SkyAlbumDiffJudgeScene(
            label: "Y11 開いてすぐ添え物を読む",
            onFetch: operating("開いて添え物") {
                let opened = $0.refreshOnOpen()
                _ = await $0.overviewDetails()
                await opened.value
            }.merging([2: noteSecondJudging]) { $1 },
            expected: full(calls: stoppedCalls + compareCalls + resumedCalls, events: stoppedEvents + fullEvents, saves: 2),
            notes: ["開いて添え物", "判定の続き"]
        ),
        SkyAlbumDiffJudgeScene(
            label: "Y12 差分が無いときに開く", play: { await $0.wait($0.coordinator.refreshOnOpen()) },
            expected: SkyAlbumDiffOutcome(
                state: .idle(baseCounts), record: Diff.trace(state: Diff.state(1), records: records), calls: compareCalls
            )
        ),
        SkyAlbumDiffJudgeScene(
            label: "Y12 差分が終わった後に開く",
            play: { stage in
                await stage.diff()
                await stage.wait(stage.coordinator.refreshOnOpen())
            },
            expected: full(calls: planned(1, 2, 3) + [Scan.fetch(5), Scan.fetch(4)] + compareCalls)
        ),
        // もう譲った差分・背面で止まった差分は、開いても並べ直さない（残りは次の復帰）
        SkyAlbumDiffJudgeScene(
            label: "Y12 候補に譲った後に開く",
            onFetch: [1: { stage in
                stage.launch("候補") { _ = await $0.reviewCandidates() }
                await stage.untilStopped()
                stage.keep(stage.coordinator.refreshOnOpen())
            }],
            expected: stopped(after: [Apply.targetsCall] + compareCalls), notes: ["候補"]
        ),
        SkyAlbumDiffJudgeScene(
            label: "Y12 背面で止まった後に開く",
            onFetch: [1: { stage in
                stage.postBackground()
                await stage.untilStopped()
                stage.keep(stage.coordinator.refreshOnOpen())
            }],
            expected: stopped(after: compareCalls)
        ),
        SkyAlbumDiffJudgeScene(
            label: "Y12 始まる前に開く",
            play: { stage in
                let task = stage.coordinator.startDiffScan()
                await stage.wait(stage.coordinator.refreshOnOpen())
                await stage.wait(task)
            },
            expected: full(calls: compareCalls + planned(1, 2, 3) + [Scan.fetch(5), Scan.fetch(4)])
        ),
    ]

    // MARK: 譲らない（Y15・Y16）

    static let keepScenes: [SkyAlbumDiffJudgeScene] = [
        SkyAlbumDiffJudgeScene(
            label: "Y15 判定の途中で前面に戻る",
            onFetch: [1: { stage in
                stage.keep(stage.coordinator.handleBecameActive())
                await stage.untilStopped()
            }],
            expected: full(calls: planned(1, 2, 3) + [Scan.fetch(5), Scan.fetch(4)])
        ),
        // スキャン中に断った確定は、後ろに並んでいる差分を消さない
        SkyAlbumDiffJudgeScene(
            label: "Y16 スキャン中に断った確定",
            onFetch: [1: { stage in
                stage.keep(stage.coordinator.startDiffScan())
                let outcome = await stage.coordinator.apply([:])
                stage.note(outcome == .notApplied(nil) ? "断った" : "断らない")
            }],
            play: { await $0.wait($0.coordinator.startScan(.newPhotos)) },
            expected: full(
                calls: [Apply.targetsCall, Scan.fetch(5), Scan.fetch(4)] + planned(1, 2, 3, 4, 5), events: manualFull,
                lastScan: manualFullScan
            ),
            notes: ["断った"]
        ),
    ]

    // MARK: 流す

    /// 場面を順に流し、期待と違った項目の破れを返す（空なら守れている）
    static func problems(_ scenes: [SkyAlbumDiffJudgeScene], wrap: SkyAlbumDiffScript.Wrap = { $0 }) async -> [String] {
        var found: [String] = []
        for scene in scenes {
            guard let stage = makeStage(scene, wrap: wrap) else {
                found.append("\(scene.label)・係を組めない")
                continue
            }
            await scene.play(stage)
            let playedState = stage.coordinator.state
            await stage.drain()
            stage.library.setImageFetchHook(nil)
            stage.store.setCommitHook(nil)
            let expected = scene.expected
            let record = await SkyAlbumCoordinatorRecordTrace.of(stage.store)
            let state = scene.comparesStateBeforeDrain ? playedState : stage.coordinator.state
            if state != expected.state { found.append(Diff.line(scene.label, .state)) }
            if record != expected.record { found.append(Diff.line(scene.label, .record)) }
            if stage.library.calls != expected.calls { found.append(Diff.line(scene.label, .calls)) }
            if stage.log.events != expected.events { found.append(Diff.line(scene.label, .events)) }
            if stage.coordinator.lastScan != expected.lastScan { found.append(Diff.line(scene.label, .lastScan)) }
            if stage.notes != scene.notes { found.append(Diff.line(scene.label, .notes)) }
            if stage.center.activeCount != 0 { found.append(Diff.line(scene.label, .observers)) }
            if let lines = expected.lines, stage.log.lines != lines { found.append(Diff.line(scene.label, .lines)) }
        }
        return found
    }

    /// 場面の部品と係を組む
    static func makeStage(_ scene: SkyAlbumDiffJudgeScene, wrap: SkyAlbumDiffScript.Wrap = { $0 }) -> SkyAlbumDiffStage? {
        let library = Apply.makeLibrary(photos: scene.photos.map(SkyFixture.photo), albums: scene.albums)
        for (number, outcome) in scene.imageOutcomes {
            library.setImageOutcome(outcome, for: SkyFixture.photo(number))
        }
        var stored = scene.base
        stored.changeToken = library.token
        let store = FakeSkyRecordStore(records: scene.records, state: stored)
        let classifier = FakeSkyClassifier(library: library)
        classifier.fallback = SkyClassification(verdict: .sky, isHighConfidence: false)
        for (number, verdict) in scene.verdicts {
            classifier.setResult(SkyClassification(verdict: verdict, isHighConfidence: false), for: SkyFixture.photo(number))
        }
        for number in scene.highConfidence {
            classifier.setResult(SkyClassification(verdict: .sky, isHighConfidence: true), for: SkyFixture.photo(number))
        }
        // 知らせをスキャンが受け付けるまで send が待つ偽物（温度と、判定が終わる順を、時間に頼らずに決めるため）
        let conditions = SkyScannerConditions()
        // 止まった時計。@Sendable の中では値を写して使う
        let stoppedClock = Script.clock
        let scanner = SkyPhotoScanner(
            reader: library, classifier: classifier, store: store, conditions: conditions, policy: Script.policy,
            now: { stoppedClock }
        )
        let log = SkyAlbumCoordinatorEventLog()
        let center = SkyAlbumDiffCountingCenter()
        let parts = Script.parts(
            library: library, store: store, scanner: scanner, conditions: FakeSkyDeviceConditions(), notificationCenter: center,
            log: log
        ).replacing(conditions: conditions, configuration: scene.configuration)
        guard let coordinator = Script.real(wrap(parts)) as? SkyAlbumCoordinator else {
            return nil
        }
        let stage = SkyAlbumDiffStage(
            library: library, store: store, conditions: conditions, center: center, log: log, coordinator: coordinator
        )
        if !scene.onFetch.isEmpty {
            let acts = scene.onFetch
            library.setImageFetchHook { @MainActor [weak stage] _, fetchNumber in
                guard let stage, let act = acts[fetchNumber] else {
                    return
                }
                await act(stage)
            }
        }
        if let act = scene.onFirstCommit {
            store.setCommitHook { @MainActor [weak stage] _, attemptNumber in
                guard let stage, attemptNumber == 1 else {
                    return
                }
                await act(stage)
            }
        }
        return stage
    }
}

// MARK: - テスト

@MainActor
final class SkyAlbumCoordinatorDiffJudgeTests: XCTestCase {
    private typealias Script = SkyAlbumDiffJudgeScript

    // MARK: 本物

    /// 見つけた写真を判定して確認待ちに置き、失敗・低電力・高温では止まる
    func testDiffScanJudgesPhotos() async {
        await assertHolds(Script.judgeScenes)
    }

    /// 背面の知らせを、差分の間も受け取って止まる
    func testDiffScanStopsOnBackgroundNotice() async {
        await assertHolds(Script.backgroundScenes)
    }

    /// 利用者の操作が来たら判定を止めて、操作を先に通す（残りは並べ直さない）
    func testDiffScanYieldsToOperations() async {
        await assertHolds(Script.yieldScenes)
    }

    /// 画面を開いたときと添え物の読みだけは、譲った後で差分を並べ直す
    func testDiffScanResumesAfterOpening() async {
        await assertHolds(Script.reopenScenes)
    }

    /// 前面に戻っただけの確かめ直しと、断った操作では、譲らない
    func testDiffScanKeepsRunningForPassiveCalls() async {
        await assertHolds(Script.keepScenes)
    }

    /// 前の回と確定の結果の覚えが残り、表示は一度もスキャン中にならない（J8）
    func testDiffScanLeavesLastResultsAndDisplay() async throws {
        let scene = SkyAlbumDiffJudgeScene(label: "J8", expected: Script.markedOnly)
        let stage = try XCTUnwrap(Script.makeStage(scene))
        let coordinator = stage.coordinator
        await stage.wait(coordinator.startScan(.newPhotos))
        _ = await coordinator.apply([:])
        let lastScan = try XCTUnwrap(coordinator.lastScan)
        let lastApplied = try XCTUnwrap(coordinator.lastApplied)
        let sent = stage.log.events.count
        var states: [SkyAlbumFeatureState] = []
        let follower = coordinator.$state.sink { states.append($0) }

        stage.library.insertPhotos([SkyFixture.photo(6)])
        await stage.diff()

        follower.cancel()
        XCTAssertEqual(
            Array(stage.log.events.dropFirst(sent)),
            [Script.started(1), SkyAlbumCoordinatorScanScript.finished(.diff, .completed, sky: 1, ms: SkyAlbumCoordinatorScanScript.ms(200))]
        )
        XCTAssertEqual(coordinator.lastScan, lastScan)
        XCTAssertEqual(coordinator.lastApplied, lastApplied)
        XCTAssertFalse(states.contains { if case .scanning = $0 { true } else { false } })
    }

    // MARK: 陽性対照

    /// 背面の知らせを受け取らない作り（係にだけ、知らせの来ない別の知らせの係を渡す）
    func testDiffScanPositiveControlBackgroundUnheardFails() async {
        await assertCaught(Script.backgroundScenes, [
            ("B1 判定の途中で背面の知らせ", [.state, .record, .calls, .events]),
            ("B2 並んですぐ背面の知らせ", [.state, .record, .calls, .events]),
            ("B3 利用者のスキャンの後ろの差分に背面の知らせ", [.state, .record, .events]),
            ("B4 印の保存の間に背面の知らせ", [.state, .record, .calls, .events]),
        ], "背面の知らせを受け取らない作りでは確かめが失敗するはず") {
            $0.replacing(notificationCenter: NotificationCenter())
        }
    }

    /// 判定の前に、低電力と高温を見直さない作り（高温では、スキャンが本物の温度を見て 1 枚も取り出さず、係が止める）
    func testDiffScanPositiveControlConditionsNotRecheckedFails() async {
        await assertCaught(Script.judgeScenes, [
            ("J6 印の保存の間に低電力", [.state, .record, .calls, .events]), ("J6 印の保存の間に高温", [.events]),
        ], "低電力と高温を見直さない作りでは確かめが失敗するはず") {
            $0.replacing(conditions: SkyAlbumDiffForgetfulConditions(base: $0.conditions))
        }
    }

    /// 判定し直しの印を落として、変更履歴の印だけを進める作り（判定の前に止まると、判定し直す写真を取りこぼす）
    func testDiffScanPositiveControlMarksDroppedFails() async {
        await assertCaught(Script.judgeScenes + Script.backgroundScenes, [
            ("J6 印の保存の間に低電力", [.record]), ("J6 印の保存の間に高温", [.record]),
            ("B4 印の保存の間に背面の知らせ", [.record]),
        ], "判定し直しの印を落とす作りでは確かめが失敗するはず") {
            $0.replacing(store: SkyAlbumDiffFlawedStore(base: $0.store) { batch, _ in batch.upserts = [] })
        }
    }

    // MARK: 道具

    private func assertHolds(_ scenes: [SkyAlbumDiffJudgeScene], file: StaticString = #filePath, line: UInt = #line) async {
        let problems = await Script.problems(scenes)
        XCTAssertEqual(SkyRuleTable.holdProblems(labels: scenes.map(\.label), problems: problems), [], file: file, line: line)
    }

    /// 壊した部品で場面を流し、破れが壊した所の分とぴったり同じことを見る
    private func assertCaught(
        _ scenes: [SkyAlbumDiffJudgeScene], _ expected: [(String, [SkyAlbumDiffItem])], _ reason: String,
        file: StaticString = #filePath, line: UInt = #line, wrap: @escaping SkyAlbumDiffScript.Wrap
    ) async {
        let problems = await Script.problems(scenes, wrap: wrap)
        SkyRuleTable.assertFlawCaught(
            problems, expected: expected.flatMap { label, items in items.map { SkyAlbumDiffScript.line(label, $0) } }, reason,
            file: file, line: line
        )
    }
}
