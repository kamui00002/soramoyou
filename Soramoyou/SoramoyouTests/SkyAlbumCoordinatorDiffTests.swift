//
//  SkyAlbumCoordinatorDiffTests.swift ⭐️
//  SoramoyouTests
//
//  空写真の自動アルバムの係の、差分スキャンの「比較・計画・保存」のテスト（Kiro sky-photo-auto-album タスク20.1 の段 2）
//  段 3 で、保存の後の判定まで期待に入れた（偽物の判定は、どの写真も空と答える）。判定・背面・譲る動きは SkyAlbumCoordinatorDiffJudgeTests
//
//  - 偽物の写真ライブラリ・偽物の記録・本物の出口・本物の規則で場面を組み、係の startDiffScan を呼ぶ。
//    見る項目は 5 つ：状態／記録／呼び出し／計測／最後の回
//  - 何もしない場面（N）にも、素通りしたら書いてしまう未読の変更（写真 2 の編集など）を必ず仕込む。
//    同じ仕込みで止めない場面（W0・H2）が書くことを見て、仕込みが効いていることを確かめる
//  - 保存した印は、写真とアルバムを用意した後の印から取る。アルバムを 1 つ作ると印は t1、作って消すと t2、作らなければ t0
//  - 期待は手で書いた（係や規則と同じ計算で作らない）。係が書く時刻は止まった時計（2000 秒）、見本は 0 秒
//  - 陽性対照は、係に渡す部品（SkyAlbumCoordinatorParts）を 1 か所だけ壊して包み、同じ場面に流す。係の写しは作らない
//  - 限り：
//    - 部品を包んでは作れないので、陽性対照が無い場面がある：門で止まらない作り（N1〜N5・N13）・世代を見ない作り
//      （N8・N9・S1〜S3）・比較の失敗の後も続ける作り（N11・N12）・判定を組めないのに続ける作り（N14）・
//      今の印も読めないのに書く作り（H3）・重ねた呼び出しを捨てる作り（O4 の 2 回目）
//    - 偽物の changes は呼び出しの前の処理を呼ばないので、「changes の直前に許可が下がる」「changes の直前に背面」は見ていない
//    - アプリの引き金は、次の段から
//

import Foundation
@testable import Soramoyou
import UIKit
import XCTest

// MARK: - 場面の型

/// 見る項目（破れの文に出す名前）
enum SkyAlbumDiffItem: String {
    case state = "状態"
    case record = "記録"
    case calls = "呼び出し"
    case events = "計測"
    case lastScan = "最後の回"
    /// 返った順（判定のテストだけで見る・段 3）
    case notes = "順"
    /// 場面の後に残った、背面の知らせの受け取りの数（判定のテストだけで見る・段 3）
    case observers = "受け取り"
    /// 書いたログの行（自動追加の失敗の場面だけで見る・タスク21.3）
    case lines = "ログの行"
}

/// 場面の 1 手
enum SkyAlbumDiffStep {
    /// 写真アプリで編集した・撮った・消した・アルバムの名前を変えた（どれも印が 1 つ進む）
    case edit([Int])
    case insert([Int])
    case delete([Int])
    case renameAlbum
    /// 差分スキャンを呼び、終わりを待つ
    case diff
    /// 差分スキャンを、待たずに 2 回続けて呼び、両方の終わりを待つ
    case diffTwice
    /// 差分スキャンを呼んですぐ（列が動く前に）背面に回り、終わりを待つ
    case diffThenBackground
}

/// 呼び出しの種類（前に処理を挟める口だけ）
enum SkyAlbumDiffCallKind {
    case album, existing, currentToken, scanTargets

    func matches(_ call: FakeSkyLibraryCall) -> Bool {
        switch (self, call) {
        case (.album, .album), (.existing, .existingIDs), (.currentToken, .currentToken), (.scanTargets, .scanTargets):
            true
        default:
            false
        }
    }
}

/// 呼び出しの直前にすること
enum SkyAlbumDiffEffect {
    /// 背面に回る
    case background
    /// 許可を「限定」に下げる
    case lowerAuthorization
    /// 写真を消す・撮る
    case delete([Int])
    case insert([Int])
}

/// 決めた種類の、occurrence 回目の呼び出しの直前に、1 回だけすること
struct SkyAlbumDiffCallAction {
    let kind: SkyAlbumDiffCallKind
    var occurrence = 1
    let effect: SkyAlbumDiffEffect
}

/// 始めに保存してある印
enum SkyAlbumDiffSavedToken {
    /// 用意が済んだ後の、写真ライブラリの今の印
    case current
    /// 印なし
    case nothing
    /// 偽物が作っていない番号の印（履歴が使えない）
    case unknown(Int)
}

/// 場面の期待と、流した結果
struct SkyAlbumDiffOutcome {
    let state: SkyAlbumFeatureState
    let record: SkyAlbumCoordinatorRecordTrace
    let calls: [FakeSkyLibraryCall]
    var events: [SkyAlbumEvent] = []
    /// 最後の回（差分スキャンは触らない＝利用者のスキャンの無い場面では、いつも nil）
    var lastScan: SkyScanProgress?
    /// 書いたログの行（nil の場面では見ない・タスク21.3）
    var lines: [SkyAlbumCoordinatorLogLine]?
}

/// 場面
struct SkyAlbumDiffScene {
    let label: String
    var authorization: SkyLibraryAuthorization = .authorized
    /// はじめの状態の行（印と窓は、下の 2 つで入れる）
    var base: SkyAlbumStoreState = SkyAlbumDiffScript.on
    var saved: SkyAlbumDiffSavedToken = .current
    var windows: [SkySelfWriteWindow] = []
    var records: [SkyPhotoRecord] = SkyAlbumDiffScript.records
    /// 写真ライブラリの写真（新しい順）
    var photos: [Int] = [2, 1]
    /// 専用アルバムのはじめの様子（既定は、追加済みの写真 1 が入っている）
    var albums: [SkyAlbumCoordinatorApplyAlbum] = [SkyAlbumDiffScript.album(1)]
    var errors = FakeSkyRecordStore.Errors()
    var historyUnavailable = false
    var isLowPowerMode = false
    var thermal: SkyThermalLevel = .normal
    var classifierFails = false
    var action: SkyAlbumDiffCallAction?
    /// 既定は、写真 2 を編集してから差分スキャン（素通りすれば、写真 2 に印を立てて印を進める）
    var steps: [SkyAlbumDiffStep] = [.edit([2]), .diff]
    let expected: SkyAlbumDiffOutcome
}

// MARK: - 台本

/// 差分スキャンの場面の表と流し手
@MainActor
enum SkyAlbumDiffScript {
    typealias Script = SkyAlbumCoordinatorScript
    typealias Apply = SkyAlbumCoordinatorApplyScript
    typealias OpenScript = SkyAlbumCoordinatorOpenScript
    /// 係に渡す部品を包む（本物はそのまま。陽性対照は 1 か所だけ壊す）
    typealias Wrap = @MainActor (SkyAlbumCoordinatorParts) -> SkyAlbumCoordinatorParts

    // MARK: 見本の値

    /// ON・全写真・初回スキャン済み・アルバムの ID は a01（窓なし）
    nonisolated static let on = withoutWindows(OpenScript.onState)
    nonisolated static let off = withoutWindows(OpenScript.offState)
    nonisolated static let noAlbum = withoutWindows(OpenScript.noAlbumState)
    nonisolated static let beforeInitial = withoutWindows(OpenScript.beforeInitialState)

    private nonisolated static func withoutWindows(_ state: SkyAlbumStoreState) -> SkyAlbumStoreState {
        var changed = state
        changed.pendingSelfWrites = []
        return changed
    }

    /// 既定の記録（追加済みの空 1 と、確認待ちの空 2）
    nonisolated static let records = [Apply.added(1), Apply.plain(2)]

    /// 決まった名前の専用アルバム（中身の写真の番号）
    nonisolated static func album(_ numbers: Int...) -> SkyAlbumCoordinatorApplyAlbum {
        .present(title: OpenScript.decidedTitle, members: Set(numbers.map(SkyFixture.photo)))
    }

    /// 印（番号。nil は印なし）と窓を入れた状態の行
    static func state(
        _ token: Int?, _ base: SkyAlbumStoreState = on, windows: [SkySelfWriteWindow] = []
    ) -> SkyAlbumStoreState {
        var state = base
        state.changeToken = token.map { Apply.token($0) }
        state.pendingSelfWrites = windows
        return state
    }

    /// 判定し直しの印を立てたまま、判定していない、確認待ちの空
    static func marked(_ number: Int) -> SkyPhotoRecord {
        SkyFixture.record(number, SkyFixture.judged(.sky), needsRejudge: true, updatedAt: Script.openClock)
    }

    /// 比較で除外にした後、判定し直した空（除外と選択は残り、印は外れ、時刻はスキャンの時計）
    private static func excludedAndRejudged(_ number: Int) -> SkyPhotoRecord {
        SkyFixture.record(
            number, SkyFixture.judged(.sky), membership: .excluded, reviewChoice: .adopted, updatedAt: Script.clock
        )
    }

    /// 判定を回し終えた計測（どの写真も空。1 回の走りは 200 ミリ秒）
    private static func judgedEvents(_ count: Int) -> [SkyAlbumEvent] {
        [
            .scanStarted(kind: .diff, totalCount: count),
            SkyAlbumCoordinatorScanScript.finished(
                .diff, .completed, sky: count, ms: SkyAlbumMsPerPhoto(elapsedMilliseconds: 200, judgedCount: count)
            ),
        ]
    }

    /// 判定用の画像の取り出しの呼び出し
    private static func fetch(_ number: Int) -> FakeSkyLibraryCall {
        SkyAlbumCoordinatorScanScript.fetch(number)
    }

    /// 消えたと分かった時刻を、差分スキャンが付けた除外
    private static func noticedNow(_ number: Int) -> SkyPhotoRecord {
        SkyFixture.record(
            number, SkyFixture.judged(.sky), membership: .excluded, reviewChoice: .dropped, updatedAt: Script.openClock,
            deletionNoticedAt: Script.openClock
        )
    }

    /// 消えたと分かってから、ちょうど 30 日たった除外
    private static func noticedThirtyDaysAgo(_ number: Int) -> SkyPhotoRecord {
        SkyFixture.record(
            number, SkyFixture.judged(.sky), membership: .excluded, reviewChoice: .dropped,
            deletionNoticedAt: Script.openClock.addingTimeInterval(-30 * 24 * 60 * 60)
        )
    }

    /// 既定の記録の件数の表示
    private static let baseCounts = OpenScript.counts(sky: 2, awaitingReview: 1, added: 1)
    /// 追加済みの 1 が除外になった後の件数の表示
    private static let excludedCounts = OpenScript.counts(sky: 2, awaitingReview: 1, excluded: 1)

    /// 記録の様子の期待
    static func trace(
        _ written: [SkyAlbumStoreState?] = [], attempts: Int? = nil, state: SkyAlbumStoreState,
        records: [SkyPhotoRecord] = records, exists: Bool = true
    ) -> SkyAlbumCoordinatorRecordTrace {
        Script.trace(written, attempts: attempts ?? written.count, state: state, records: records, exists: exists)
    }

    /// 比較の呼び出し（追加済みの 1 だけを見る場面）
    private static let compareCalls = [Apply.albumCall(1), Apply.existingCall(1)]

    static func changes(_ token: Int, _ windows: SkySelfWriteWindow...) -> FakeSkyLibraryCall {
        .changes(since: Apply.token(token), selfWrites: windows)
    }

    /// 記録の読みのエラー
    private static let unreadableRecords: FakeSkyRecordStore.Errors = {
        var errors = FakeSkyRecordStore.Errors()
        errors.records = .storeUnreadable
        return errors
    }()

    // MARK: 何もしない場面（比較だけで終わる作りでも緑）

    static let idleScenes: [SkyAlbumDiffScene] = [
        // 使ったことのない端末：置き場を開かない（素通りすると、状態の行を読んで置き場ができる）
        SkyAlbumDiffScene(
            label: "N1 置き場なし", base: .initial, saved: .nothing, records: [], albums: [],
            expected: SkyAlbumDiffOutcome(state: .off, record: trace(state: .initial, records: [], exists: false), calls: [])
        ),
        SkyAlbumDiffScene(
            label: "N2 置き場なしで並んですぐ背面", base: .initial, saved: .nothing, records: [], albums: [],
            steps: [.edit([2]), .diffThenBackground],
            expected: SkyAlbumDiffOutcome(state: .off, record: trace(state: .initial, records: [], exists: false), calls: [])
        ),
        SkyAlbumDiffScene(
            label: "N3 OFF", base: off,
            expected: SkyAlbumDiffOutcome(state: .off, record: trace(state: state(1, off)), calls: [])
        ),
        SkyAlbumDiffScene(
            label: "N4 限定の許可", authorization: .limited,
            expected: SkyAlbumDiffOutcome(state: .needsPermission(.limited), record: trace(state: state(1)), calls: [])
        ),
        SkyAlbumDiffScene(
            label: "N5 初回の前", base: beforeInitial,
            expected: SkyAlbumDiffOutcome(state: .readyForInitialScan, record: trace(state: state(1, beforeInitial)), calls: [])
        ),
        // 低電力・高温：比較だけは書く（写真アプリで外した 1 を除外にする）。履歴は読まず、印も進めない
        SkyAlbumDiffScene(
            label: "N6 低電力", albums: [album()], isLowPowerMode: true, expected: comparedOnly
        ),
        SkyAlbumDiffScene(
            label: "N7 高温", albums: [album()], thermal: .high, expected: comparedOnly
        ),
        // 列が動く前に背面：比較もしない
        SkyAlbumDiffScene(
            label: "N8 並んですぐ背面", albums: [album()], steps: [.edit([2]), .diffThenBackground],
            expected: SkyAlbumDiffOutcome(state: .idle(baseCounts), record: trace(state: state(1)), calls: [])
        ),
        // 比較の途中で背面：始めた比較は書き終え、差分へは進まない
        SkyAlbumDiffScene(
            label: "N9 比較の途中で背面", albums: [album()],
            action: SkyAlbumDiffCallAction(kind: .album, effect: .background), expected: comparedOnly
        ),
        // 比較の失敗の後は進まない
        SkyAlbumDiffScene(
            label: "N10 比較の途中で許可が下がる",
            action: SkyAlbumDiffCallAction(kind: .existing, effect: .lowerAuthorization),
            expected: SkyAlbumDiffOutcome(
                state: .needsPermission(.limited), record: trace(state: state(1)), calls: compareCalls
            )
        ),
        SkyAlbumDiffScene(
            label: "N11 比較の保存の失敗", albums: [album()], errors: Script.errors(commit: .saveFailed),
            expected: SkyAlbumDiffOutcome(
                state: .storeUnavailable(.saveFailed), record: trace(attempts: 1, state: state(1)), calls: compareCalls,
                events: [.error(.unknown)]
            )
        ),
        SkyAlbumDiffScene(
            label: "N12 比較で記録が読めない", errors: unreadableRecords,
            expected: SkyAlbumDiffOutcome(
                state: .storeUnavailable(.storeUnreadable), record: trace(state: state(1)), calls: [Apply.albumCall(1)]
            )
        ),
        SkyAlbumDiffScene(
            label: "N13 状態の行が読めない", errors: Script.errors(loadState: .storeUnreadable),
            expected: SkyAlbumDiffOutcome(state: .storeUnavailable(.storeUnreadable), record: trace(state: state(1)), calls: [])
        ),
        // 判定を組めない：履歴を読まず、書かず、送らず、記録の失敗にも見せない
        SkyAlbumDiffScene(
            label: "N14 判定を組めない", classifierFails: true,
            expected: SkyAlbumDiffOutcome(state: .idle(baseCounts), record: trace(state: state(1)), calls: compareCalls)
        ),
    ]

    /// 比較だけが書いた結果（写真アプリで外した 1 を除外にし、印は進まない）
    private static let comparedOnly = SkyAlbumDiffOutcome(
        state: .idle(excludedCounts),
        record: trace([nil], state: state(1), records: [OpenScript.newlyExcluded(1), Apply.plain(2)]),
        calls: compareCalls, events: [OpenScript.removed(1)]
    )

    // MARK: 差分で書く場面

    static let writeScenes: [SkyAlbumDiffScene] = [
        SkyAlbumDiffScene(
            label: "W0 編集",
            expected: SkyAlbumDiffOutcome(
                state: .idle(baseCounts),
                record: trace([state(2), nil], state: state(2), records: [Apply.added(1), OpenScript.scanned(2)]),
                calls: compareCalls + [changes(1), Apply.targetsCall, Apply.existingCall(1, 2), fetch(2)],
                events: judgedEvents(1)
            )
        ),
        // 本機能の書き込みの窓の中の 4 は判定し直さず、窓の外の 2 だけを判定し直す。印を進めたら窓は空にする
        SkyAlbumDiffScene(
            label: "W1 窓の中と外の編集", windows: [Apply.window(1, 2, 4)],
            records: [Apply.added(1), Apply.plain(2), Apply.plain(4)], photos: [4, 2, 1],
            steps: [.edit([4]), .edit([2]), .diff],
            expected: SkyAlbumDiffOutcome(
                state: .idle(OpenScript.counts(sky: 3, awaitingReview: 2, added: 1)),
                record: trace([state(3), nil], state: state(3), records: [Apply.added(1), OpenScript.scanned(2), Apply.plain(4)]),
                calls: compareCalls
                    + [changes(1, Apply.window(1, 2, 4)), Apply.targetsCall, Apply.existingCall(1, 2, 4), fetch(2)],
                events: judgedEvents(1)
            )
        ),
        // 消えた写真は取り除き、消えた除外は残して時刻を付ける（件数には出さない）
        SkyAlbumDiffScene(
            label: "W2 消えた写真と消えた除外", records: [Apply.added(1), Apply.plain(2), Apply.excluded(3)], photos: [3, 2, 1],
            steps: [.delete([2, 3]), .diff],
            expected: SkyAlbumDiffOutcome(
                state: .idle(OpenScript.counts(sky: 1, added: 1)),
                record: trace([state(2)], state: state(2), records: [Apply.added(1), noticedNow(3)]),
                calls: [
                    Apply.albumCall(1), Apply.existingCall(1, 3), changes(1), Apply.targetsCall, Apply.existingCall(1, 2, 3),
                ]
            )
        ),
        SkyAlbumDiffScene(
            label: "W3 印だけ進む", steps: [.renameAlbum, .diff],
            expected: SkyAlbumDiffOutcome(
                state: .idle(baseCounts), record: trace([state(2)], state: state(2)),
                calls: compareCalls + [changes(1), Apply.targetsCall, Apply.existingCall(1, 2)]
            )
        ),
        // 新しい写真は、判定して記録を作り、確認待ちに置く（印は判定より先に進む）
        SkyAlbumDiffScene(
            label: "W4 新しい写真", steps: [.insert([4]), .diff],
            expected: SkyAlbumDiffOutcome(
                state: .idle(OpenScript.counts(sky: 3, awaitingReview: 2, added: 1)),
                record: trace([state(2), nil], state: state(2), records: records + [OpenScript.scanned(4)]),
                calls: compareCalls + [changes(1), Apply.targetsCall, Apply.existingCall(1, 2), fetch(4)],
                events: judgedEvents(1)
            )
        ),
        // 書く物も新しい印も無ければ保存しない（窓も残る）
        SkyAlbumDiffScene(
            label: "W5 変更なし", windows: [Apply.window(1, 1, 2)], steps: [.diff],
            expected: SkyAlbumDiffOutcome(
                state: .idle(baseCounts), record: trace(state: state(1, windows: [Apply.window(1, 1, 2)])),
                calls: compareCalls + [changes(1, Apply.window(1, 1, 2)), Apply.targetsCall, Apply.existingCall(1, 2)]
            )
        ),
        // まだ確定していない端末：比べないが、差分は進める（写真は 2 だけ。1 も置くと、記録の無い新しい写真として判定される）
        SkyAlbumDiffScene(
            label: "W6 アルバムの ID なし", base: noAlbum, records: [Apply.plain(2)], photos: [2], albums: [],
            expected: SkyAlbumDiffOutcome(
                state: .idle(OpenScript.counts(sky: 1, awaitingReview: 1)),
                record: trace([state(1, noAlbum), nil], state: state(1, noAlbum), records: [OpenScript.scanned(2)]),
                calls: [changes(0), Apply.targetsCall, Apply.existingCall(2), fetch(2)], events: judgedEvents(1)
            )
        ),
        SkyAlbumDiffScene(
            label: "W7 アルバムが消えた", albums: [.deleted],
            expected: SkyAlbumDiffOutcome(
                state: .albumMissing(baseCounts),
                record: trace([state(3), nil], state: state(3), records: [Apply.added(1), OpenScript.scanned(2)]),
                calls: [Apply.albumCall(1), changes(2), Apply.targetsCall, Apply.existingCall(1, 2), fetch(2)],
                events: judgedEvents(1)
            )
        ),
        // 比較で書いた後の記録を読み直して計画する（前の記録で書くと、除外が追加済みに戻る）
        SkyAlbumDiffScene(
            label: "W8 外した写真の編集", albums: [album()], steps: [.edit([1]), .diff],
            expected: SkyAlbumDiffOutcome(
                state: .idle(excludedCounts),
                record: trace([nil, state(2), nil], state: state(2), records: [excludedAndRejudged(1), Apply.plain(2)]),
                calls: compareCalls + [changes(1), Apply.targetsCall, Apply.existingCall(1, 2), fetch(1)],
                events: [OpenScript.removed(1)] + judgedEvents(1)
            )
        ),
        // 印が変わらない回でも、30 日たった除外は取り除く（状態の行は書かない）
        SkyAlbumDiffScene(
            label: "W9 30 日たった除外", records: [Apply.added(1), Apply.plain(2), noticedThirtyDaysAgo(3)], steps: [.diff],
            expected: SkyAlbumDiffOutcome(
                state: .idle(baseCounts), record: trace([nil], state: state(1)),
                calls: [
                    Apply.albumCall(1), Apply.existingCall(1, 3), changes(1), Apply.targetsCall, Apply.existingCall(1, 2, 3),
                ]
            )
        ),
    ]

    // MARK: 履歴が使えない場面

    static let historyScenes: [SkyAlbumDiffScene] = [
        // 1 回目は全件の突き合わせ（消えていた 9 を取り除く。編集は分からない）。今の印を保存し、2 回目は差分に戻る
        SkyAlbumDiffScene(
            label: "H1 使えない印から差分へ戻る", saved: .unknown(99), windows: [Apply.window(1, 2, 2)],
            records: records + [Apply.plain(9)], steps: [.edit([2]), .diff, .edit([2]), .diff],
            expected: SkyAlbumDiffOutcome(
                state: .idle(baseCounts),
                record: trace([state(2), state(3), nil], state: state(3), records: [Apply.added(1), OpenScript.scanned(2)]),
                calls: compareCalls
                    + [changes(99, Apply.window(1, 2, 2)), .currentToken, Apply.targetsCall, Apply.existingCall(1, 2, 9)]
                    + compareCalls + [changes(2), Apply.targetsCall, Apply.existingCall(1, 2), fetch(2)],
                events: judgedEvents(1)
            )
        ),
        SkyAlbumDiffScene(
            label: "H2 印なし", saved: .nothing,
            expected: SkyAlbumDiffOutcome(
                state: .idle(baseCounts), record: trace([state(2)], state: state(2)),
                calls: compareCalls + [.currentToken, Apply.targetsCall, Apply.existingCall(1, 2)]
            )
        ),
        SkyAlbumDiffScene(
            label: "H3 今の印も読めない", historyUnavailable: true,
            expected: SkyAlbumDiffOutcome(
                state: .idle(baseCounts), record: trace(state: state(1)), calls: compareCalls + [changes(1), .currentToken]
            )
        ),
    ]

    // MARK: 途中の失敗

    static let failureScenes: [SkyAlbumDiffScene] = [
        SkyAlbumDiffScene(
            label: "F1 写真の並びの直前に許可が下がる",
            action: SkyAlbumDiffCallAction(kind: .scanTargets, effect: .lowerAuthorization),
            expected: SkyAlbumDiffOutcome(
                state: .needsPermission(.limited), record: trace(state: state(1)),
                calls: compareCalls + [changes(1), Apply.targetsCall]
            )
        ),
        SkyAlbumDiffScene(
            label: "F2 今もある写真の直前に許可が下がる",
            action: SkyAlbumDiffCallAction(kind: .existing, occurrence: 2, effect: .lowerAuthorization),
            expected: SkyAlbumDiffOutcome(
                state: .needsPermission(.limited), record: trace(state: state(1)),
                calls: compareCalls + [changes(1), Apply.targetsCall, Apply.existingCall(1, 2)]
            )
        ),
        SkyAlbumDiffScene(
            label: "F3 今の印の直前に許可が下がる", saved: .nothing,
            action: SkyAlbumDiffCallAction(kind: .currentToken, effect: .lowerAuthorization),
            expected: SkyAlbumDiffOutcome(
                state: .needsPermission(.limited), record: trace(state: state(nil)), calls: compareCalls + [.currentToken]
            )
        ),
        // ID が無い場面で作る（ID があると、比較で先に止まる）。受け身の読みなので送らない
        SkyAlbumDiffScene(
            label: "F4 記録が読めない", base: noAlbum, records: [Apply.plain(2)], albums: [], errors: unreadableRecords,
            expected: SkyAlbumDiffOutcome(
                state: .storeUnavailable(.storeUnreadable), record: trace(state: state(0, noAlbum), records: [Apply.plain(2)]),
                calls: [changes(0), Apply.targetsCall]
            )
        ),
        SkyAlbumDiffScene(
            label: "F5 保存の失敗", errors: Script.errors(commit: .saveFailed),
            expected: SkyAlbumDiffOutcome(
                state: .storeUnavailable(.saveFailed), record: trace(attempts: 1, state: state(1)),
                calls: compareCalls + [changes(1), Apply.targetsCall, Apply.existingCall(1, 2)], events: [.error(.unknown)]
            )
        ),
    ]

    // MARK: 途中で背面に回る

    static let stopScenes: [SkyAlbumDiffScene] = [
        SkyAlbumDiffScene(
            label: "S1 今の印の直前に背面", saved: .nothing,
            action: SkyAlbumDiffCallAction(kind: .currentToken, effect: .background),
            expected: SkyAlbumDiffOutcome(
                state: .idle(baseCounts), record: trace(state: state(nil)), calls: compareCalls + [.currentToken]
            )
        ),
        SkyAlbumDiffScene(
            label: "S2 写真の並びの直前に背面", action: SkyAlbumDiffCallAction(kind: .scanTargets, effect: .background),
            expected: SkyAlbumDiffOutcome(
                state: .idle(baseCounts), record: trace(state: state(1)), calls: compareCalls + [changes(1), Apply.targetsCall]
            )
        ),
        SkyAlbumDiffScene(
            label: "S3 今もある写真の直前に背面",
            action: SkyAlbumDiffCallAction(kind: .existing, occurrence: 2, effect: .background),
            expected: SkyAlbumDiffOutcome(
                state: .idle(baseCounts), record: trace(state: state(1)),
                calls: compareCalls + [changes(1), Apply.targetsCall, Apply.existingCall(1, 2)]
            )
        ),
    ]

    // MARK: 読む順と、重ねた呼び出し

    static let orderScenes: [SkyAlbumDiffScene] = [
        // 印を読んだ後に消えた 2 は、その回の履歴に出ないので残す（保存する印も、消える前の t2）
        SkyAlbumDiffScene(
            label: "O1 印の後に消えた（1 回目）", action: SkyAlbumDiffCallAction(kind: .scanTargets, effect: .delete([2])),
            steps: [.insert([4]), .diff],
            expected: SkyAlbumDiffOutcome(
                state: .idle(OpenScript.counts(sky: 3, awaitingReview: 2, added: 1)),
                record: trace([state(2), nil], state: state(2), records: records + [OpenScript.scanned(4)]),
                calls: compareCalls + [changes(1), Apply.targetsCall, Apply.existingCall(1, 2), fetch(4)],
                events: judgedEvents(1)
            )
        ),
        SkyAlbumDiffScene(
            label: "O2 印の後に消えた（2 回目）", action: SkyAlbumDiffCallAction(kind: .scanTargets, effect: .delete([2])),
            steps: [.insert([4]), .diff, .diff],
            expected: SkyAlbumDiffOutcome(
                state: .idle(baseCounts),
                record: trace(
                    [state(2), nil, state(3)], state: state(3), records: [Apply.added(1), OpenScript.scanned(4)]
                ),
                calls: compareCalls + [changes(1), Apply.targetsCall, Apply.existingCall(1, 2), fetch(4)]
                    + compareCalls + [changes(2), Apply.targetsCall, Apply.existingCall(1, 2, 4)],
                events: judgedEvents(1)
            )
        ),
        // 印を読んだ後に撮った 6 は、並びに出るのでその回で判定する。次の回の履歴にも出る（1 回目の印が t2 で止まる）が、
        // 記録があるので判定し直さない
        SkyAlbumDiffScene(
            label: "O3 印の後に撮った", action: SkyAlbumDiffCallAction(kind: .scanTargets, effect: .insert([6])),
            steps: [.insert([4]), .diff, .diff],
            expected: SkyAlbumDiffOutcome(
                state: .idle(OpenScript.counts(sky: 4, awaitingReview: 3, added: 1)),
                record: trace(
                    [state(2), nil, state(3)], state: state(3), records: records + [OpenScript.scanned(4), OpenScript.scanned(6)]
                ),
                calls: compareCalls + [changes(1), Apply.targetsCall, Apply.existingCall(1, 2), fetch(6), fetch(4)]
                    + compareCalls + [changes(2), Apply.targetsCall, Apply.existingCall(1, 2, 4, 6)],
                events: judgedEvents(2)
            )
        ),
        // 重ねて呼んでも捨てない（2 回目も読む。書く物は無い）
        SkyAlbumDiffScene(
            label: "O4 続けて 2 回", steps: [.edit([2]), .diffTwice],
            expected: SkyAlbumDiffOutcome(
                state: .idle(baseCounts),
                record: trace([state(2), nil], state: state(2), records: [Apply.added(1), OpenScript.scanned(2)]),
                calls: compareCalls + [changes(1), Apply.targetsCall, Apply.existingCall(1, 2), fetch(2)]
                    + compareCalls + [changes(2), Apply.targetsCall, Apply.existingCall(1, 2)],
                events: judgedEvents(1)
            )
        ),
    ]

    static var allScenes: [SkyAlbumDiffScene] {
        idleScenes + writeScenes + historyScenes + failureScenes + stopScenes + orderScenes
    }

    // MARK: 流す

    /// 破れの文
    static func line(_ label: String, _ item: SkyAlbumDiffItem) -> String {
        "\(label)・\(item.rawValue)"
    }

    /// 場面を順に流し、期待と違った項目の破れを返す（空なら守れている）
    static func problems(_ scenes: [SkyAlbumDiffScene], wrap: Wrap = { $0 }) async -> [String] {
        var found: [String] = []
        for scene in scenes {
            guard let actual = await run(scene, wrap: wrap) else {
                found.append("\(scene.label)・係を組めない")
                continue
            }
            if actual.state != scene.expected.state { found.append(line(scene.label, .state)) }
            if actual.record != scene.expected.record { found.append(line(scene.label, .record)) }
            if actual.calls != scene.expected.calls { found.append(line(scene.label, .calls)) }
            if actual.events != scene.expected.events { found.append(line(scene.label, .events)) }
            if actual.lastScan != scene.expected.lastScan { found.append(line(scene.label, .lastScan)) }
        }
        return found
    }

    private static func run(_ scene: SkyAlbumDiffScene, wrap: Wrap) async -> SkyAlbumDiffOutcome? {
        let library = Apply.makeLibrary(
            photos: scene.photos.map(SkyFixture.photo), authorization: scene.authorization, albums: scene.albums,
            historyUnavailable: scene.historyUnavailable
        )
        var stored = scene.base
        switch scene.saved {
        case .current:
            stored.changeToken = library.token
        case .nothing:
            stored.changeToken = nil
        case let .unknown(number):
            stored.changeToken = Apply.token(number)
        }
        stored.pendingSelfWrites = scene.windows
        let store = FakeSkyRecordStore(records: scene.records, state: stored)
        store.errors = scene.errors
        let conditions = FakeSkyDeviceConditions(thermal: scene.thermal, isLowPowerMode: scene.isLowPowerMode)
        let classifier = FakeSkyClassifier(library: library)
        classifier.fallback = SkyClassification(verdict: .sky, isHighConfidence: false)
        let fails = scene.classifierFails
        // 止まった時計。@Sendable の中では値を写して使う
        let stoppedClock = Script.clock
        let scanner = SkyPhotoScanner(
            reader: library,
            makeClassifier: {
                if fails { throw SkyAlbumError.classifierUnavailable }
                return classifier
            },
            store: store, conditions: conditions, policy: Script.policy, now: { stoppedClock }
        )
        let log = SkyAlbumCoordinatorEventLog()
        let parts = Script.parts(
            library: library, store: store, scanner: scanner, conditions: conditions,
            notificationCenter: NotificationCenter(), log: log
        )
        guard let coordinator = Script.real(wrap(parts)) as? SkyAlbumCoordinator else {
            return nil
        }
        if let action = scene.action {
            install(action, library: library, coordinator: coordinator)
        }
        for step in scene.steps {
            await perform(step, library: library, coordinator: coordinator)
        }
        library.setCallHook(nil)
        return await SkyAlbumDiffOutcome(
            state: coordinator.state, record: .of(store), calls: library.calls, events: log.events,
            lastScan: coordinator.lastScan
        )
    }

    private static func perform(_ step: SkyAlbumDiffStep, library: FakeSkyLibrary, coordinator: SkyAlbumCoordinator) async {
        let limit = Script.streamTimeoutSeconds
        switch step {
        case let .edit(numbers):
            library.editPhotos(Set(numbers.map(SkyFixture.photo)))
        case let .insert(numbers):
            library.insertPhotos(numbers.map(SkyFixture.photo))
        case let .delete(numbers):
            library.deletePhotos(Set(numbers.map(SkyFixture.photo)))
        case .renameAlbum:
            library.renameAlbum(SkyFixture.album(1), to: OpenScript.renamedTitle)
        case .diff:
            await SkyAlbumCoordinatorScanScript.wait(coordinator.startDiffScan(), upTo: limit)
        case .diffTwice:
            let first = coordinator.startDiffScan()
            let second = coordinator.startDiffScan()
            await SkyAlbumCoordinatorScanScript.wait(first, upTo: limit)
            await SkyAlbumCoordinatorScanScript.wait(second, upTo: limit)
        case .diffThenBackground:
            let task = coordinator.startDiffScan()
            coordinator.handleEnteredBackground()
            await SkyAlbumCoordinatorScanScript.wait(task, upTo: limit)
        }
    }

    /// 決めた呼び出しの直前の処理を置く。偽物は処理の後で呼び出しを残すので、今までの同じ種類の数から何回目かが分かる
    private static func install(_ action: SkyAlbumDiffCallAction, library: FakeSkyLibrary, coordinator: SkyAlbumCoordinator) {
        library.setCallHook { [unowned library] call in
            guard action.kind.matches(call),
                  library.calls.filter({ action.kind.matches($0) }).count == action.occurrence - 1
            else {
                return
            }
            switch action.effect {
            case .background:
                await coordinator.handleEnteredBackground()
            case .lowerAuthorization:
                library.authorization = .limited
            case let .delete(numbers):
                library.deletePhotos(Set(numbers.map(SkyFixture.photo)))
            case let .insert(numbers):
                library.insertPhotos(numbers.map(SkyFixture.photo))
            }
        }
    }
}

// MARK: - 陽性対照の部品（1 か所だけ壊して包む）

/// 端末の状態を、いつも同じ答えにする
private struct SkyAlbumDiffLyingConditions: SkyDeviceConditionsProviding {
    let base: any SkyDeviceConditionsProviding
    var hidesLowPower = false
    var hidesHeat = false

    var thermal: SkyThermalLevel {
        hidesHeat ? .normal : base.thermal
    }

    var isLowPowerMode: Bool {
        hidesLowPower ? false : base.isLowPowerMode
    }

    func events() -> AsyncStream<SkyDeviceConditionEvent> {
        base.events()
    }
}

/// 状態の行を書く保存（差分の保存）だけ、中身を書き換える。状態の行を渡さない保存（比較）はそのまま
struct SkyAlbumDiffFlawedStore: SkyAlbumRecordStoring {
    let base: any SkyAlbumRecordStoring
    /// 書く中身と、書く前の状態の行を受け取り、書き換える
    let change: @Sendable (inout SkyRecordBatch, SkyAlbumStoreState) -> Void

    func loadState() async throws -> SkyAlbumStoreState {
        try await base.loadState()
    }

    func records(_ filter: SkyRecordFilter) async throws -> [SkyPhotoRecord] {
        try await base.records(filter)
    }

    func counts(omitting unreachable: Set<SkyPhotoID>) async throws -> SkyRecordCounts {
        try await base.counts(omitting: unreachable)
    }

    func commit(_ batch: SkyRecordBatch) async throws {
        var changed = batch
        if batch.state != nil {
            try await change(&changed, base.loadState())
        }
        try await base.commit(changed)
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

/// 読めなかったとき（許可の不足）に、投げずに空を返す
private struct SkyAlbumDiffEmptyOnFailureReader: SkyPhotoLibraryReading {
    let base: any SkyPhotoLibraryReading

    func scanTargets(scope: SkyScanScope) async throws -> [SkyPhotoID] {
        await (try? base.scanTargets(scope: scope)) ?? []
    }

    func existingIDs(among ids: Set<SkyPhotoID>) async throws -> Set<SkyPhotoID> {
        await (try? base.existingIDs(among: ids)) ?? []
    }

    /// ほかの読みと同じく、読めなければ空を返す（タスク21.5）
    func modificationDates(of ids: Set<SkyPhotoID>) async throws -> [SkyPhotoID: Date] {
        await (try? base.modificationDates(of: ids)) ?? [:]
    }

    func classificationImage(for id: SkyPhotoID, longSide: Int, acceptsDegraded: Bool) async -> SkyImageFetchOutcome {
        await base.classificationImage(for: id, longSide: longSide, acceptsDegraded: acceptsDegraded)
    }

    func thumbnail(for id: SkyPhotoID, pixelSize: CGSize) async -> UIImage? {
        await base.thumbnail(for: id, pixelSize: pixelSize)
    }
}

extension SkyAlbumCoordinatorParts {
    /// 渡した部品だけを差し替えた束（判定のテストも使う）
    func replacing(
        store: (any SkyAlbumRecordStoring)? = nil, reader: (any SkyPhotoLibraryReading)? = nil,
        conditions: (any SkyDeviceConditionsProviding)? = nil, notificationCenter: NotificationCenter? = nil,
        configuration: SkyAlbumConfiguration? = nil
    ) -> SkyAlbumCoordinatorParts {
        SkyAlbumCoordinatorParts(
            permission: permission, store: store ?? self.store, scanner: scanner, reader: reader ?? self.reader,
            history: history, configuration: configuration ?? self.configuration, conditions: conditions ?? self.conditions, exit: exit,
            notificationCenter: notificationCenter ?? self.notificationCenter, uptime: uptime, now: now, logEvent: logEvent,
            recordError: recordError
        )
    }
}

// MARK: - テスト

@MainActor
final class SkyAlbumCoordinatorDiffTests: XCTestCase {
    private typealias Script = SkyAlbumDiffScript

    // MARK: 本物

    /// 門・低電力・高温・比較の失敗・判定を組めない：差分へ進まない
    func testDiffScanStaysIdle() async {
        await assertHolds(Script.idleScenes)
    }

    /// 差分の計画を、印と一緒に 1 回で書く
    func testDiffScanWritesPlan() async {
        await assertHolds(Script.writeScenes)
    }

    /// 履歴が使えなければ全件の突き合わせに回り、次の回は差分に戻る
    func testDiffScanFallsBackToFullResync() async {
        await assertHolds(Script.historyScenes)
    }

    /// 途中で失敗したら、何も書かない
    func testDiffScanWritesNothingOnFailure() async {
        await assertHolds(Script.failureScenes)
    }

    /// 途中で背面に回ったら、何も書かない
    func testDiffScanStopsInBackground() async {
        await assertHolds(Script.stopScenes)
    }

    /// 印を先に読むので後の変更を取りこぼさず、重ねた呼び出しも捨てない
    func testDiffScanReadsTokenFirstAndQueues() async {
        await assertHolds(Script.orderScenes)
    }

    // MARK: 陽性対照

    /// 低電力を見ない作り（判定まで進む）
    func testDiffScanPositiveControlLowPowerIgnoredFails() async {
        await assertCaught([("N6 低電力", [.record, .calls, .events])], "低電力を見ない作りでは確かめが失敗するはず") {
            $0.replacing(conditions: SkyAlbumDiffLyingConditions(base: $0.conditions, hidesLowPower: true))
        }
    }

    /// 高温を見ない作り（判定を始めるが、スキャンは本物の温度を見て 1 枚も取り出さず、係が止める）
    func testDiffScanPositiveControlHeatIgnoredFails() async {
        await assertCaught([("N7 高温", [.record, .calls, .events])], "高温を見ない作りでは確かめが失敗するはず") {
            $0.replacing(conditions: SkyAlbumDiffLyingConditions(base: $0.conditions, hidesHeat: true))
        }
    }

    /// 印を進めない作り（状態の行を書く場面の全部。2 回流す場面は、2 回目の読み始めの印も違う）
    func testDiffScanPositiveControlTokenKeptFails() async {
        await assertCaught([
            ("W0 編集", [.record]), ("W1 窓の中と外の編集", [.record]), ("W2 消えた写真と消えた除外", [.record]),
            ("W3 印だけ進む", [.record]), ("W4 新しい写真", [.record]), ("W6 アルバムの ID なし", [.record]),
            ("W7 アルバムが消えた", [.record]), ("W8 外した写真の編集", [.record]),
            ("H1 使えない印から差分へ戻る", [.record, .calls, .events]), ("H2 印なし", [.record]),
            ("O1 印の後に消えた（1 回目）", [.record]), ("O2 印の後に消えた（2 回目）", [.record, .calls]),
            ("O3 印の後に撮った", [.record, .calls]), ("O4 続けて 2 回", [.record, .calls, .events]),
        ], "印を進めない作りでは確かめが失敗するはず") {
            $0.replacing(store: SkyAlbumDiffFlawedStore(base: $0.store) { $0.state?.changeToken = $1.changeToken })
        }
    }

    /// 印を進めても窓を空にしない作り
    func testDiffScanPositiveControlWindowsKeptFails() async {
        await assertCaught([
            ("W1 窓の中と外の編集", [.record]), ("H1 使えない印から差分へ戻る", [.record, .calls]),
        ], "窓を空にしない作りでは確かめが失敗するはず") {
            $0.replacing(store: SkyAlbumDiffFlawedStore(base: $0.store) { $0.state?.pendingSelfWrites = $1.pendingSelfWrites })
        }
    }

    /// 書き換え（判定し直しの印・消えた時刻）を落として、印だけを進める作り。
    /// 判定し直しの印は、すぐ判定する場面では落としても結果が同じになる。印を立てて判定の前に止まる場面は、
    /// SkyAlbumCoordinatorDiffJudgeTests の同じ名前の陽性対照で見る
    func testDiffScanPositiveControlMarksDroppedFails() async {
        await assertCaught([("W2 消えた写真と消えた除外", [.record])], "書き換えを落とす作りでは確かめが失敗するはず") {
            $0.replacing(store: SkyAlbumDiffFlawedStore(base: $0.store) { batch, _ in batch.upserts = [] })
        }
    }

    /// 取り除きを落として、印だけを進める作り
    func testDiffScanPositiveControlRemovalsDroppedFails() async {
        await assertCaught([
            ("W2 消えた写真と消えた除外", [.state, .record]),
            ("H1 使えない印から差分へ戻る", [.state, .record, .calls]),
            ("O2 印の後に消えた（2 回目）", [.state, .record]),
        ], "取り除きを落とす作りでは確かめが失敗するはず") {
            $0.replacing(store: SkyAlbumDiffFlawedStore(base: $0.store) { batch, _ in batch.removals = [] })
        }
    }

    /// 写真ライブラリが読めないときに、空と読む作り
    func testDiffScanPositiveControlUnreadableTreatedAsEmptyFails() async {
        await assertCaught([
            ("N10 比較の途中で許可が下がる", [.calls]),
            ("F1 写真の並びの直前に許可が下がる", [.record, .calls]),
            ("F2 今もある写真の直前に許可が下がる", [.record, .calls, .events]),
        ], "読めないときに空と読む作りでは確かめが失敗するはず") {
            $0.replacing(reader: SkyAlbumDiffEmptyOnFailureReader(base: $0.reader))
        }
    }

    // MARK: 道具

    private func assertHolds(_ scenes: [SkyAlbumDiffScene], file: StaticString = #filePath, line: UInt = #line) async {
        let problems = await Script.problems(scenes)
        XCTAssertEqual(SkyRuleTable.holdProblems(labels: scenes.map(\.label), problems: problems), [], file: file, line: line)
    }

    /// 壊した部品で全部の場面を流し、破れが壊した所の分とぴったり同じことを見る
    private func assertCaught(
        _ expected: [(String, [SkyAlbumDiffItem])], _ reason: String, file: StaticString = #filePath, line: UInt = #line,
        wrap: @escaping Script.Wrap
    ) async {
        let problems = await Script.problems(Script.allScenes, wrap: wrap)
        SkyRuleTable.assertFlawCaught(
            problems, expected: expected.flatMap { label, items in items.map { Script.line(label, $0) } }, reason,
            file: file, line: line
        )
    }
}
