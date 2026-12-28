//
//  SkyAlbumCoordinatorAutoAddTests.swift ⭐️
//  SoramoyouTests
//
//  空写真の自動アルバムの係の、自動追加の流れと設定のテスト（Kiro sky-photo-auto-album タスク21.3）
//
//  - 台と場面の型は、差分の判定のテスト（SkyAlbumCoordinatorDiffJudgeTests）の物を使う
//  - 既定の場面：写真は新しい順に 5・4・3・2・1。1 は手の追加済み、2 は前からある確認待ちの高信頼度の空、3 は除外。
//    5 と 4 は記録の無い新しい写真で、5 だけが高信頼度の空と判定される。だから、自動で入ってよいのは 5 だけ
//  - 入れない場面は、「A1 全部そろう」と条件を 1 つだけ違える（ほかの条件で止まって、空振りしないため）
//  - 係は出口を具体的な型で持つので、壊した出口を渡す陽性対照は作れない（出口の側は SkyAlbumAutoAddTests）
//  - 限り：
//    - 札を見ない作り（裏へ回った・OFF にした後も入れる）と、エラーで止まった回も入れる作りの陽性対照は無い。
//      許可が下がった場面は、止める所が 2 つ（止まり方・許可）重なっている
//    - 出口が渡し始めてから加えるまでの間に OFF にした場面は見ていない（その 1 回は入る）
//

import Combine
import Foundation
@testable import Soramoyou
import XCTest

// MARK: - 台本

@MainActor
private enum SkyAutoAddScript {
    typealias Judge = SkyAlbumDiffJudgeScript
    typealias Diff = SkyAlbumDiffScript
    typealias Apply = SkyAlbumCoordinatorApplyScript
    typealias Scan = SkyAlbumCoordinatorScanScript
    typealias OpenScript = SkyAlbumCoordinatorOpenScript
    typealias Script = SkyAlbumCoordinatorScript

    // MARK: 見本の値

    /// 高信頼度の空の記録
    static func high(
        _ number: Int, _ membership: SkyAlbumMembership = .none, at date: Date = SkyFixture.date()
    ) -> SkyPhotoRecord {
        SkyFixture.record(number, SkyFixture.judged(.sky, highConfidence: true), membership: membership, updatedAt: date)
    }

    /// はじめの記録
    static let records = [Apply.added(1), high(2), Apply.excluded(3)]
    /// 今回の差分で判定した、確認待ちの高信頼度の空
    static let judged5 = high(5, at: Script.clock)
    /// 自動で入った 5
    static let auto5 = high(5, .added(automatically: true), at: Script.openClock)
    static let scanned4 = OpenScript.scanned(4)
    static let interrupted4 = Scan.pending(4, .interrupted)

    /// 5 を入れた書き込みの窓と、それを足した状態の行
    static let window5 = Apply.window(1, 2, 5)
    static let withWindow = Diff.state(1, windows: [window5])

    /// 比較から、5 と 4 の判定まで
    static let judgeCalls = Judge.planned(1, 2, 3) + [Scan.fetch(5), Scan.fetch(4)]
    /// 5 を入れる呼び出し（係の準備の読みと、出口の読み・確かめ・加える）
    static let deliverCalls = [Apply.albumCall(1), Apply.albumCall(1), Apply.existingCall(5), Apply.addCall([5], to: 1)]

    /// 2 枚目の途中で止まった計測
    static let stoppedEvents = [
        Judge.started(2), Scan.finished(.diff, .stopped, sky: 1, pending: 1, ms: Scan.ms(200)),
    ]
    static let autoAdded1 = SkyAlbumEvent.autoAdded(addedCount: 1)

    /// 5 が確認待ちに残った件数・5 が入った件数
    static let heldCounts = Scan.counts(sky: 5, awaitingReview: 3, added: 1, excluded: 1)
    static let addedCounts = Scan.counts(sky: 5, awaitingReview: 2, added: 2, autoAdded: 1, excluded: 1)

    /// 5 も 4 も判定し終え、5 が入った結果
    static func added(calls: [FakeSkyLibraryCall] = []) -> SkyAlbumDiffOutcome {
        SkyAlbumDiffOutcome(
            state: .idle(addedCounts),
            record: Diff.trace([nil, withWindow], state: withWindow, records: records + [scanned4, auto5]),
            calls: judgeCalls + deliverCalls + calls, events: Judge.fullEvents + [autoAdded1]
        )
    }

    /// 5 も 4 も判定し終え、どちらも確認待ちに残った結果
    static func held(
        _ base: SkyAlbumStoreState = SkyAlbumDiffScript.on, display: SkyAlbumFeatureState? = nil,
        calls: [FakeSkyLibraryCall] = [], events: [SkyAlbumEvent] = [], attempts: Int? = nil,
        lines: [SkyAlbumCoordinatorLogLine]? = nil
    ) -> SkyAlbumDiffOutcome {
        SkyAlbumDiffOutcome(
            state: display ?? .idle(heldCounts),
            record: Diff.trace([nil], attempts: attempts, state: Diff.state(1, base), records: records + [scanned4, judged5]),
            calls: judgeCalls + calls, events: Judge.fullEvents + events, lines: lines
        )
    }

    /// 場面（既定の写真と記録。高信頼度は 5 だけ）
    static func scene(
        _ label: String, base: SkyAlbumStoreState = SkyAlbumDiffScript.on, onFetch: [Int: SkyAlbumDiffAct] = [:],
        play: @escaping SkyAlbumDiffAct = { await $0.diff() }, expected: SkyAlbumDiffOutcome, notes: [String] = [],
        comparesStateBeforeDrain: Bool = false
    ) -> SkyAlbumDiffJudgeScene {
        SkyAlbumDiffJudgeScene(
            label: label, base: base, records: records, highConfidence: [5], onFetch: onFetch, play: play, expected: expected,
            notes: notes, comparesStateBeforeDrain: comparesStateBeforeDrain
        )
    }

    // MARK: 入れる（A）

    static let addScenes: [SkyAlbumDiffJudgeScene] = [
        // 保留の 7・高信頼度でない空の 4・前からの確認待ちの 2 は入れない（11.4）
        SkyAlbumDiffJudgeScene(
            label: "A1 全部そろう", photos: [7, 6, 5, 4, 3, 2, 1], records: records, verdicts: [7: .hold], highConfidence: [6, 5],
            expected: SkyAlbumDiffOutcome(
                state: .idle(Scan.counts(sky: 6, hold: 1, awaitingReview: 3, added: 3, autoAdded: 2, excluded: 1)),
                record: Diff.trace(
                    [nil, Diff.state(1, windows: [Apply.window(1, 2, 5, 6)])],
                    state: Diff.state(1, windows: [Apply.window(1, 2, 5, 6)]),
                    records: records + [
                        scanned4, auto5, high(6, .added(automatically: true), at: Script.openClock), Scan.judged(7, .hold),
                    ]
                ),
                calls: Judge.planned(1, 2, 3) + [Scan.fetch(7), Scan.fetch(6), Scan.fetch(5), Scan.fetch(4)]
                    + [Apply.albumCall(1), Apply.albumCall(1), Apply.existingCall(5, 6), Apply.addCall([6, 5], to: 1)],
                events: [
                    Judge.started(4), Scan.finished(.diff, .completed, sky: 3, hold: 1, ms: Scan.ms(50)),
                    .autoAdded(addedCount: 2),
                ]
            )
        ),
        scene("A2 5 だけ", expected: added()),
        // 止まった「新しい写真を判定」の残り（未処理の 4）を差分が判定した分も入れる（2026-12-26 の利用者の決定）
        SkyAlbumDiffJudgeScene(
            label: "A3 未処理の残り", photos: [4, 3, 2, 1], records: records + [SkyFixture.record(4, .pending(.interrupted))],
            highConfidence: [4],
            expected: SkyAlbumDiffOutcome(
                state: .idle(Scan.counts(sky: 4, awaitingReview: 1, added: 2, autoAdded: 1, excluded: 1)),
                record: Diff.trace(
                    [nil, Diff.state(1, windows: [Apply.window(1, 2, 4)])], state: Diff.state(1, windows: [Apply.window(1, 2, 4)]),
                    records: records + [high(4, .added(automatically: true), at: Script.openClock)]
                ),
                calls: Judge.planned(1, 2, 3, 4) + [Scan.fetch(4)]
                    + [Apply.albumCall(1), Apply.albumCall(1), Apply.existingCall(4), Apply.addCall([4], to: 1)],
                events: [Judge.started(1), Scan.finished(.diff, .completed, sky: 1, ms: Scan.ms(200)), autoAdded1]
            )
        ),
        // もう入っている写真は、記録だけを「手」に直し、加わった数にも自動の数にも入れない（2026-12-27 に利用者が承認した）
        SkyAlbumDiffJudgeScene(
            label: "A4 もう入っている", records: records, highConfidence: [5], albums: [Diff.album(1, 5)],
            expected: SkyAlbumDiffOutcome(
                state: .idle(Scan.counts(sky: 5, awaitingReview: 2, added: 2, excluded: 1)),
                record: Diff.trace(
                    [nil, nil], state: Diff.state(1),
                    records: records + [scanned4, high(5, .added(automatically: false), at: Script.openClock)]
                ),
                calls: judgeCalls + [Apply.albumCall(1), Apply.albumCall(1)], events: Judge.fullEvents
            )
        ),
        // 自分で入れた変更は、次の差分で新しい変更と数えない（10.11）
        scene(
            "A5 次の差分",
            play: { stage in
                await stage.diff()
                await stage.diff()
            },
            expected: SkyAlbumDiffOutcome(
                state: .idle(addedCounts),
                record: Diff.trace(
                    [nil, withWindow, Diff.state(2)], state: Diff.state(2), records: records + [scanned4, auto5]
                ),
                calls: judgeCalls + deliverCalls + [
                    Apply.albumCall(1), Apply.existingCall(1, 3, 5), Diff.changes(1, window5), Apply.targetsCall,
                    Apply.existingCall(1, 2, 3, 4, 5),
                ],
                events: Judge.fullEvents + [autoAdded1]
            )
        ),
        // 確認の画面を開いている間に 5 が入り、画面で 5 を外して確定しても、自動の追加済みのまま（出していた 2 だけが入る）
        scene(
            "A6 確認の画面を開いたまま",
            play: { stage in
                await stage.diff()
                _ = await stage.coordinator.apply(
                    Apply.choices((5, .dropped)), shown: [SkyFixture.photo(2), SkyFixture.photo(5)], shownAsHold: [],
                    albumChoice: nil
                )
            },
            expected: SkyAlbumDiffOutcome(
                state: .idle(Scan.counts(sky: 5, awaitingReview: 1, added: 3, autoAdded: 1, excluded: 1)),
                record: Diff.trace(
                    [nil, withWindow, Diff.state(1, windows: [window5, Apply.window(2, 3, 2)])],
                    state: Diff.state(1, windows: [window5, Apply.window(2, 3, 2)]),
                    records: [
                        Apply.added(1), high(2, .added(automatically: false), at: Script.openClock), Apply.excluded(3), scanned4,
                        auto5,
                    ]
                ),
                calls: judgeCalls + deliverCalls + [
                    Apply.targetsCall, Apply.albumCall(1), Apply.albumCall(1), Apply.existingCall(2), Apply.addCall([2], to: 1),
                ],
                events: Judge.fullEvents + [autoAdded1, Apply.applied(1, 0, 0, .reused)]
            )
        ),
    ]

    // MARK: 条件が 1 つ欠ける（G）

    static let gateScenes: [SkyAlbumDiffJudgeScene] = [
        scene("G1 自動追加が OFF", base: Judge.withoutAutoAdd, expected: held(Judge.withoutAutoAdd)),
        SkyAlbumDiffJudgeScene(
            label: "G2 設定の値がトグルを出さない", records: records, highConfidence: [5], configuration: undecided, expected: held()
        ),
        // 作らず、同じ名前のアルバムも探さない（11.7）
        SkyAlbumDiffJudgeScene(
            label: "G3 アルバムの ID なし", base: Diff.noAlbum, photos: [5, 4, 2], records: [high(2)], highConfidence: [5],
            albums: [Diff.album()],
            expected: SkyAlbumDiffOutcome(
                state: .idle(Scan.counts(sky: 3, awaitingReview: 3)),
                record: Diff.trace([nil], state: Diff.state(1, Diff.noAlbum), records: [high(2), scanned4, judged5]),
                calls: [Diff.changes(1), Apply.targetsCall, Apply.existingCall(2), Scan.fetch(5), Scan.fetch(4)],
                events: Judge.fullEvents
            )
        ),
        // 比較で消えたと分かっているので、もう一度は読まない
        SkyAlbumDiffJudgeScene(
            label: "G4 アルバムが消えていた", records: records, highConfidence: [5], albums: [.deleted],
            expected: SkyAlbumDiffOutcome(
                state: .albumMissing(heldCounts),
                record: Diff.trace([nil], state: Diff.state(2), records: records + [scanned4, judged5]),
                calls: [
                    Apply.albumCall(1), Apply.existingCall(3), Diff.changes(2), Apply.targetsCall, Apply.existingCall(1, 2, 3),
                    Scan.fetch(5), Scan.fetch(4),
                ],
                events: Judge.fullEvents
            )
        ),
        // 消えたことでは送らない（開いたときの比較と同じ）
        scene(
            "G5 判定の途中でアルバムが消えた", onFetch: [1: { $0.library.deleteAlbum(SkyFixture.album(1)) }],
            expected: held(display: .albumMissing(heldCounts), calls: [Apply.albumCall(1)])
        ),
    ]

    /// 追加のたびに OS の確認が出るか、まだ分からない設定
    static let undecided: SkyAlbumConfiguration = {
        var configuration = Script.configuration
        configuration.addShowsSystemConfirmation = nil
        return configuration
    }()

    // MARK: 差分の終わり方（E）

    /// 2 枚目の途中で止まり、5 が確認待ちに残った結果
    static func stoppedHeld(
        _ state: SkyAlbumFeatureState, states: [SkyAlbumStoreState?] = [nil], stored: SkyAlbumStoreState? = nil,
        pending: SkyPendingReason = .interrupted, events: [SkyAlbumEvent] = []
    ) -> SkyAlbumDiffOutcome {
        SkyAlbumDiffOutcome(
            state: state,
            record: Diff.trace(states, state: stored ?? Diff.state(1), records: records + [Scan.pending(4, pending), judged5]),
            calls: judgeCalls, events: stoppedEvents + events
        )
    }

    /// 2 枚目の途中で操作を呼び、止まれが届くまで待つ
    static func operating(
        _ name: String, _ operation: @escaping @MainActor (SkyAlbumCoordinator) async -> Void
    ) -> [Int: SkyAlbumDiffAct] {
        [2: { stage in
            stage.launch(name, operation)
            await stage.untilStopped()
        }]
    }

    static let endingScenes: [SkyAlbumDiffJudgeScene] = [
        // 操作に譲るときは、入れてから譲る（2026-12-26 の利用者の決定）。操作の読みは、その後
        scene(
            "E1 操作に譲る", onFetch: operating("候補") { _ = await $0.reviewCandidates() },
            expected: SkyAlbumDiffOutcome(
                state: .idle(
                    Scan.counts(sky: 4, awaitingReview: 1, added: 2, autoAdded: 1, excluded: 1, pending: [.interrupted: 1])
                ),
                record: Diff.trace([nil, withWindow], state: withWindow, records: records + [interrupted4, auto5]),
                calls: judgeCalls + deliverCalls + [Apply.targetsCall], events: stoppedEvents + [autoAdded1]
            ),
            notes: ["候補"]
        ),
        scene(
            "E2 裏へ回った",
            onFetch: [2: { stage in
                stage.postBackground()
                await stage.untilStopped()
            }],
            expected: stoppedHeld(.idle(stoppedHeldCounts))
        ),
        scene(
            "E3 途中で高温", onFetch: [1: { await $0.conditions.send(.thermalChanged(.high)) }],
            expected: SkyAlbumDiffOutcome(
                state: .idle(Scan.counts(sky: 4, awaitingReview: 1, added: 2, autoAdded: 1, excluded: 1)),
                record: Diff.trace([nil, withWindow], state: withWindow, records: records + [auto5]),
                calls: Judge.stoppedCalls + deliverCalls,
                events: [Judge.started(2), Scan.finished(.diff, .stopped, sky: 1, ms: Scan.ms(200)), autoAdded1]
            )
        ),
        scene(
            "E4 途中で許可が下がる", onFetch: [2: { $0.library.authorization = .limited }],
            expected: stoppedHeld(.needsPermission(.limited), pending: .permissionChanged, events: [.error(.permissionChanged)])
        ),
        scene(
            "E5 途中で本機能をオフ", onFetch: operating("オフ") { await $0.setEnabled(false) },
            expected: stoppedHeld(
                .off, states: [nil, Diff.state(1, Diff.off)], stored: Diff.state(1, Diff.off),
                events: [.enabledChanged(enabled: false)]
            ),
            notes: ["オフ"]
        ),
    ]

    private static let stoppedHeldCounts = Scan.counts(
        sky: 4, awaitingReview: 2, added: 1, excluded: 1, pending: [.interrupted: 1]
    )

    // MARK: 自動追加の設定を変える（T）

    /// 並べ直した差分が、残りの 4 だけを判定した結果（5 は確認待ちのまま）
    static func resumedHeld(_ states: [SkyAlbumStoreState?], stored: SkyAlbumStoreState) -> SkyAlbumDiffOutcome {
        SkyAlbumDiffOutcome(
            state: .idle(heldCounts),
            record: Diff.trace(states, state: stored, records: records + [scanned4, judged5]),
            calls: judgeCalls + Judge.planned(1, 2, 3, 4, 5) + [Scan.fetch(4)],
            events: stoppedEvents + [Judge.started(1), Scan.finished(.diff, .completed, sky: 1, ms: Scan.ms(200))]
        )
    }

    static let toggleScenes: [SkyAlbumDiffJudgeScene] = [
        // OFF は、譲る前に入れる決まりより先に効く。差分は、保存のすぐ後ろで続きを判定する（11.10）
        scene(
            "T1 判定の途中で自動追加を OFF", onFetch: operating("自動オフ") { await $0.setAutoAddEnabled(false).value },
            expected: resumedHeld(
                [nil, Diff.state(1, Judge.withoutAutoAdd), nil], stored: Diff.state(1, Judge.withoutAutoAdd)
            ),
            notes: ["自動オフ"]
        ),
        // OFF のすぐ後に ON にしても、OFF の前から走っていた差分は入れない
        scene(
            "T2 途中で OFF にしてすぐ ON",
            onFetch: operating("自動オンオフ") {
                let turnedOff = $0.setAutoAddEnabled(false)
                await $0.setAutoAddEnabled(true).value
                await turnedOff.value
            },
            expected: resumedHeld([nil, Diff.state(1, Judge.withoutAutoAdd), Diff.state(1), nil], stored: Diff.state(1)),
            notes: ["自動オンオフ"]
        ),
        // ON にしたら、並べ直した差分が判定した分から入れる
        scene(
            "T3 途中で自動追加を ON", base: Judge.withoutAutoAdd,
            onFetch: [1: { stage in
                stage.launch("自動オン") { await $0.setAutoAddEnabled(true).value }
                await stage.untilStopped()
            }],
            expected: SkyAlbumDiffOutcome(
                state: .idle(addedCounts),
                record: Diff.trace([nil, Diff.state(1), nil, withWindow], state: withWindow, records: records + [scanned4, auto5]),
                calls: Judge.stoppedCalls + Judge.resumedCalls + deliverCalls,
                events: Judge.stoppedEvents + Judge.fullEvents + [autoAdded1]
            ),
            notes: ["自動オン"]
        ),
    ]

    // MARK: 失敗（F）

    static let failureScenes: [SkyAlbumDiffJudgeScene] = [
        // 頼み直さず、確認待ちに残す。記録は無事なので、件数の画面のまま
        scene(
            "F1 加えられない",
            play: { stage in
                stage.library.failures.add = .other
                await stage.diff()
            },
            expected: held(calls: deliverCalls, events: [.error(.addFailed)], lines: [Apply.line(.addFailed(.other), 1)])
        ),
        scene(
            "F2 準備の後にアルバムが消えた",
            play: { stage in
                let library = stage.library
                library.setCallHook { [unowned library] call in
                    // 比較・準備の次＝出口の読みの直前に消す
                    let reads = library.calls.filter { $0 == .album(SkyFixture.album(1)) }.count
                    if call == .album(SkyFixture.album(1)), reads == 2 {
                        library.deleteAlbum(SkyFixture.album(1))
                    }
                }
                await stage.diff()
                library.setCallHook(nil)
            },
            expected: held(
                display: .albumMissing(heldCounts), calls: [Apply.albumCall(1), Apply.albumCall(1)], events: [.error(.albumMissing)],
                lines: [Apply.line(.albumMissing, 1)]
            )
        ),
        // 入ったが、記録に書けなかった：加わった数と失敗の両方を送る
        scene(
            "F3 入った後に記録へ書けない",
            play: { stage in
                let store = stage.store
                store.setCommitHook { [unowned store] _, attemptNumber in
                    if attemptNumber == 2 {
                        store.errors.commit = .saveFailed
                    }
                }
                await stage.diff()
            },
            expected: held(
                display: .storeUnavailable(.saveFailed), calls: deliverCalls, events: [autoAdded1, .error(.unknown)], attempts: 2,
                lines: [Apply.line(.saveFailed, 0)]
            ),
            comparesStateBeforeDrain: true
        ),
        // 受け身の読みなので送らない（P9）
        scene(
            "F4 判定の後に記録が読めない",
            play: { stage in
                let store = stage.store
                store.setCommitHook { [unowned store] _, _ in
                    store.errors.records = .storeUnreadable
                }
                await stage.diff()
            },
            expected: held(display: .storeUnavailable(.storeUnreadable), lines: []),
            comparesStateBeforeDrain: true
        ),
    ]

    static var allScenes: [SkyAlbumDiffJudgeScene] {
        addScenes + gateScenes + endingScenes + toggleScenes + failureScenes
    }
}

// MARK: - 陽性対照の部品

/// 状態の行を読むと、いつも「自動追加は ON」と答える記録
private struct SkyAutoAddAlwaysOnStore: SkyAlbumRecordStoring {
    let base: any SkyAlbumRecordStoring

    func loadState() async throws -> SkyAlbumStoreState {
        var state = try await base.loadState()
        state.settings.isAutoAddEnabled = true
        return state
    }

    func records(_ filter: SkyRecordFilter) async throws -> [SkyPhotoRecord] {
        try await base.records(filter)
    }

    func counts(omitting unreachable: Set<SkyPhotoID>) async throws -> SkyRecordCounts {
        try await base.counts(omitting: unreachable)
    }

    func commit(_ batch: SkyRecordBatch) async throws {
        try await base.commit(batch)
    }

    func eraseAll() async throws {
        try await base.eraseAll()
    }

    func storageBytes() async -> Int64 {
        await base.storageBytes()
    }

    func storeExists() async -> Bool {
        await base.storeExists()
    }
}

// MARK: - テスト

@MainActor
final class SkyAlbumCoordinatorAutoAddTests: XCTestCase {
    private typealias Script = SkyAutoAddScript

    // MARK: 流れ

    /// 差分で見つけた高信頼度の空だけを入れ、自動で追加したと記録し、計測を 1 回送る（11.3・11.4・10.11）
    func testAutoAddDeliversHighConfidenceSky() async {
        await assertHolds(Script.addScenes)
    }

    /// 条件が 1 つでも欠けたら入れず、アルバムも作らない（11.2・11.7・11.10）
    func testAutoAddStopsWhenConditionMissing() async {
        await assertHolds(Script.gateScenes)
    }

    /// 譲るとき・高温では入れ、裏へ回った・許可が下がった・本機能をオフにしたら入れない（3.6）
    func testAutoAddFollowsHowDiffEnded() async {
        await assertHolds(Script.endingScenes)
    }

    /// 自動追加の設定を変えると、走っている差分にすぐ効き、続きを判定し直す（11.10）
    func testAutoAddToggleTakesEffectDuringDiff() async {
        await assertHolds(Script.toggleScenes)
    }

    /// 失敗したら確認待ちに残し、頼み直さず、失敗を送る（15.1）
    func testAutoAddReportsFailures() async {
        await assertHolds(Script.failureScenes)
    }

    // MARK: 設定

    /// 作った直後は OFF。読んだら記録の値になり、state より先に入る。変えると保存し、消したら OFF に戻る（11.1）
    func testAutoAddSettingIsPublishedAndSaved() async throws {
        let stage = try makeStage(base: SkyAlbumDiffJudgeScript.withoutAutoAdd)
        let coordinator = stage.coordinator
        XCTAssertFalse(coordinator.isAutoAddEnabled)

        await coordinator.reloadState()
        await coordinator.setAutoAddEnabled(true).value
        XCTAssertTrue(coordinator.isAutoAddEnabled)
        let saved = try await stage.store.loadState()
        XCTAssertEqual(saved, SkyAlbumDiffScript.state(1))
        XCTAssertEqual(stage.log.events, [])

        // 同じ値なら書かない
        await coordinator.setAutoAddEnabled(true).value
        XCTAssertEqual(stage.store.commitAttempts, 1)

        _ = await coordinator.eraseRecords()
        XCTAssertFalse(coordinator.isAutoAddEnabled)
    }

    /// 件数の画面が届くときには、設定の値がもう入っている
    func testAutoAddSettingArrivesBeforeState() async throws {
        let stage = try makeStage()
        let coordinator = stage.coordinator
        var seen: [Bool] = []
        let follower = coordinator.$state.sink { state in
            if case .idle = state { seen.append(coordinator.isAutoAddEnabled) }
        }
        await coordinator.reloadState()
        follower.cancel()
        XCTAssertEqual(seen, [true])
    }

    /// 保存できなければ、設定は前のままで、失敗の画面にして送る
    func testAutoAddSettingSaveFailure() async throws {
        let stage = try makeStage()
        let coordinator = stage.coordinator
        await coordinator.reloadState()
        stage.store.errors.commit = .saveFailed
        await coordinator.setAutoAddEnabled(false).value
        XCTAssertTrue(coordinator.isAutoAddEnabled)
        XCTAssertEqual(coordinator.state, .storeUnavailable(.saveFailed))
        XCTAssertEqual(stage.log.events, [.error(.unknown)])
    }

    /// 本機能が OFF の間は、設定を変えない（トグルを出していない）
    func testAutoAddSettingIgnoredWhileFeatureOff() async throws {
        let stage = try makeStage(base: SkyAlbumDiffScript.off)
        await stage.coordinator.setAutoAddEnabled(false).value
        XCTAssertEqual(stage.store.commitAttempts, 0)
        XCTAssertTrue(stage.coordinator.isAutoAddEnabled)
        XCTAssertEqual(stage.coordinator.state, .off)
    }

    // MARK: 陽性対照

    /// 自動追加が OFF でも加える作り（20.2 から移した）
    func testAutoAddPositiveControlToggleIgnoredFails() async {
        let problems = await SkyAlbumDiffJudgeScript.problems(Script.addScenes + Script.gateScenes) {
            $0.replacing(store: SkyAutoAddAlwaysOnStore(base: $0.store))
        }
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.lines("G1 自動追加が OFF", [.state, .record, .calls, .events]),
            "自動追加が OFF でも加える作りでは確かめが失敗するはず"
        )
    }

    /// 設定の値を見ない作り
    func testAutoAddPositiveControlConfigurationIgnoredFails() async {
        let problems = await SkyAlbumDiffJudgeScript.problems(Script.addScenes + Script.gateScenes) {
            $0.replacing(configuration: SkyAlbumCoordinatorScript.configuration)
        }
        SkyRuleTable.assertFlawCaught(
            problems, expected: Self.lines("G2 設定の値がトグルを出さない", [.state, .record, .calls, .events]),
            "設定の値を見ない作りでは確かめが失敗するはず"
        )
    }

    // MARK: 道具

    private static func lines(_ label: String, _ items: [SkyAlbumDiffItem]) -> [String] {
        items.map { SkyAlbumDiffScript.line(label, $0) }
    }

    private func makeStage(base: SkyAlbumStoreState = SkyAlbumDiffScript.on) throws -> SkyAlbumDiffStage {
        try XCTUnwrap(SkyAlbumDiffJudgeScript.makeStage(Script.scene("設定", base: base, expected: Script.held())))
    }

    private func assertHolds(_ scenes: [SkyAlbumDiffJudgeScene], file: StaticString = #filePath, line: UInt = #line) async {
        let problems = await SkyAlbumDiffJudgeScript.problems(scenes)
        XCTAssertEqual(SkyRuleTable.holdProblems(labels: scenes.map(\.label), problems: problems), [], file: file, line: line)
    }
}
