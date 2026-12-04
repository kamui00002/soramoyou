//
//  SkyAlbumCoordinatorScanTests.swift ⭐️
//  SoramoyouTests
//
//  空写真の自動アルバムの係のスキャンのテスト（Kiro sky-photo-auto-album タスク14.3 のスキャンの開始と、画面を離れたとき）
//
//  - 係の台本（S 場面）：偽物の写真ライブラリ（許可・読み取り・変更履歴の口を兼ねる）・偽物の記録・本物のスキャン（偽物の部品で組む）で
//    場面を組み、係に流す。見る項目は 6 つ：状態／記録／呼び出し／計測（14.1・14.2 の台本と同じ）／
//    途中（決めた取り出しの前の処理の中で読んだ係の state。写す場面だけ）／最後の回（場面の後の lastScan）
//  - 止める知らせの時機は、時間に頼らずに作る：始めてすぐ（startScan の直後に同期で呼ぶ）・取り出しの前の処理の中・
//    記録の当てる前の処理の中
//  - 1 秒の上限で放す形（E15・Q3 と同じ）：S17（復帰の確かめ直しがスキャンの後に回るか）と S24（返した Task を取り消しても
//    止まらないか）。本物は毎回 1 秒に当たるが、その間は何も読まず書かないので、結果は時間によらない
//  - 場面の後に、スキャンが走り終えるのを待つ（端末の状態の流れが全部外れるまで・上限 20 秒）。本物は係が流れが閉じるまで読むので
//    待たない。壊した作りで、係が手放した後のスキャンの保存が、記録を写し取った後に来ないようにするため
//  - 低電力の表（4 つの種類×オン・オフ）と、スキャンの版（判定から写した版か）も確かめる
//  - 陽性対照は SkyAlbumCoordinatorPositiveControlTests（壊した係は、そちらのファイルの中だけに置く）
//  - 期待は直に書く（係や規則と同じ計算で作らない）。経過の時計は呼ぶたびに 0.2 秒進むので、1 回の走りはいつも 200 ミリ秒。
//    ms_per_photo の期待は「1 枚あたりのミリ秒」を 1 枚の形で作る（ms(100) は 100 ミリ秒）
//  - 本物と陽性対照のファイルで共有するもの（場面・流し手・表）だけを internal にし、名前を SkyAlbumCoordinatorScan で始める
//

import Foundation
@testable import Soramoyou
import UIKit
import XCTest

// MARK: - 場面の型

/// S 場面で見る項目（破れの文に出す名前）
enum SkyAlbumCoordinatorScanItem: String, CaseIterable {
    case state = "状態"
    case record = "記録"
    case calls = "呼び出し"
    case events = "計測"
    case midway = "途中"
    case lastScan = "最後の回"
}

/// S 場面の 1 手
enum SkyAlbumCoordinatorScanStep: Equatable {
    /// 読み直す（reloadState）
    case reload
    /// 始めて、返った Task の終わりを待つ（上限 20 秒）
    case start(SkyScanKind)
    /// 始めてすぐ（並んでいる間に）OFF にする。OFF が返るのを待ってから、返った Task を待つ
    case startThenOff(SkyScanKind)
    /// 始めてすぐ中断する
    case startThenPause(SkyScanKind)
    /// 始めてすぐ、知らせの係に「背面に回った」を送る（係が自分で受けるつなぎの確かめ）
    case startThenBackgroundNotice(SkyScanKind)
    /// 2 回続けて始める（両方の Task を待つ）
    case startTwice(SkyScanKind)
    /// 始めて、返った Task をすぐ取り消す（取り消した Task の終わりを待つ・要件5.11）
    case startThenCancel(SkyScanKind)
    /// 係の外から始めたスキャン（p01・p02 の初回）の 1 枚目の取り出しの前の処理の中で、係から始める
    /// （係の Task の終わりを待ってから放し、外のスキャンが閉じるのを待つ）
    case startDuringExternalScan(SkyScanKind)
    /// 復帰の処理を呼び、返った確かめ直しの Task の終わりを待つ
    case becameActive
    /// ON・OFF にする（setEnabled）
    case setEnabled(Bool)
}

/// 1 枚目の取り出しの前の処理の中ですること
enum SkyAlbumCoordinatorScanFetchAction: Equatable {
    /// 中断する（返るまで待つ）
    case pause
    /// 背面に回った（返った止める知らせの Task を待つ）
    case background
    /// 許可をこの状態に下げる
    case lowerPermission(SkyLibraryAuthorization)
    /// 復帰の処理を呼び、確かめ直しの Task が終わるか 1 秒たつまで待ってから放す（確かめ直しの終わりは場面の後に待つ）
    case becameActive
    /// 係が返した Task が終わるか 1 秒たつまで待ってから放す（S24）
    case holdUntilReturnedTaskEnds
}

/// 記録の当てる前の処理の中ですること
enum SkyAlbumCoordinatorScanCommitAction: Equatable {
    /// 1 回目の commit の中で中断する（返るまで待つ）
    case pauseOnFirstCommit
    /// 初回スキャン済みを立てた状態の行の commit を、保存の失敗にする。
    /// 偽物の記録は当てる前の処理の後にエラーを読むので、ここでエラーを入れる（中身で見分ける。何回目かでは見分けない）
    case failInitialScanCompleted
}

/// S 場面の期待
struct SkyAlbumCoordinatorScanExpectation {
    let state: SkyAlbumFeatureState
    let record: SkyAlbumCoordinatorRecordTrace
    let calls: [FakeSkyLibraryCall]
    let events: [SkyAlbumEvent]
    /// 途中で写した state（写す場面だけ見る）
    var midway: SkyAlbumFeatureState?
    /// 場面の後の lastScan
    let lastScan: SkyScanProgress?
}

/// S 場面
struct SkyAlbumCoordinatorScanScene {
    /// 場面の番号（S1 など。陽性対照が赤のマスを書くときに使う）
    let code: String
    /// 場面の短い説明
    let title: String
    /// 全写真（読み書き）の許可の状態
    var authorization: SkyLibraryAuthorization = .authorized
    /// はじめの状態の行
    let storeState: SkyAlbumStoreState
    /// はじめの写真の記録
    var records: [SkyPhotoRecord] = []
    /// 偽物の記録に決めておくエラー
    var errors = FakeSkyRecordStore.Errors()
    /// 写真ライブラリの写真（新しい順。既定は p01・p02）
    var photos: [SkyPhotoID] = SkyAlbumCoordinatorScript.scanPhotos
    /// 写真ごとの判定の結果（決めていない写真は、高信頼度でない空）
    var verdicts: [SkyPhotoID: SkyVerdict] = [:]
    /// 写真ごとの判定用の画像の決め方（決めていない写真は、縮小版でない画像）
    var imageOutcomes: [SkyPhotoID: FakeSkyImageOutcome] = [:]
    /// 真なら変更履歴の印を読めない
    var historyUnavailable = false
    /// スキャンの進め方（既定は 1 枚ずつ・100 枚でまとめて保存）
    var policy = SkyAlbumCoordinatorScript.policy
    /// 何枚目の取り出しの前に係の state を写すか（nil なら写さず、途中の項目を見ない）
    var captureAt: Int?
    /// 1 枚目の取り出しの前にすること
    var fetchAction: SkyAlbumCoordinatorScanFetchAction?
    /// 記録の当てる前にすること
    var commitAction: SkyAlbumCoordinatorScanCommitAction?
    /// 係に流す手（順に）
    let steps: [SkyAlbumCoordinatorScanStep]
    let expected: SkyAlbumCoordinatorScanExpectation

    /// 破れの文に出す名前
    var label: String {
        "\(code) \(title)"
    }
}

/// S 場面を流した結果
struct SkyAlbumCoordinatorScanOutcome {
    let state: SkyAlbumFeatureState
    let record: SkyAlbumCoordinatorRecordTrace
    let calls: [FakeSkyLibraryCall]
    let events: [SkyAlbumEvent]
    let midway: SkyAlbumFeatureState?
    let lastScan: SkyScanProgress?
}

/// 途中で写した state を覚える
private final class SkyAlbumCoordinatorScanStateBox: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: SkyAlbumFeatureState?

    func set(_ state: SkyAlbumFeatureState) {
        lock.withLock { stored = state }
    }

    var value: SkyAlbumFeatureState? {
        lock.withLock { stored }
    }
}

/// 係が返した Task を覚える（取り出しの前の処理から読む）
private final class SkyAlbumCoordinatorScanTaskBox: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Task<Void, Never>?

    func set(_ task: Task<Void, Never>) {
        lock.withLock { stored = task }
    }

    var task: Task<Void, Never>? {
        lock.withLock { stored }
    }
}

// MARK: - 台本

/// 係のスキャンの台本（S 場面の表と流し手）
enum SkyAlbumCoordinatorScanScript {
    private typealias Script = SkyAlbumCoordinatorScript

    // MARK: 見本の値

    /// 偽物の写真ライブラリのはじめの印（ライブラリが変わるまで t0）
    static let token0 = SkyChangeToken(archived: Data("t0".utf8))

    /// 前のスキャンで書いた印（印あり の場面のはじめの値）
    static let presetToken = SkyChangeToken(archived: Data("t9".utf8))

    /// ON・基準は全写真・印なし・初回スキャンの前の状態の行
    static let onState = Script.on(.authorized)

    /// onState に、ライブラリのはじめの印（t0）を書いたもの
    static let tokenState = withToken(onState, token0)

    /// onState に、前の印（t9）があるもの（初回スキャンの途中で止めた後の形）
    static let presetState = withToken(onState, presetToken)

    /// ON・基準は全写真・初回スキャン済みの状態の行（アルバムの ID・印・窓・自動追加の設定あり）
    static let fullOn = Script.full(enabled: true, lastSeen: .authorized)

    /// 古い版で判定した保留の p11（関係なし・未決。新しい写真の規則では対象にせず、再スキャンの規則では対象にする）
    static let oldP11 = SkyFixture.record(11, SkyFixture.judged(.hold, version: SkyFixture.olderVersion))

    /// スキャンの範囲を読んだ呼び出し
    static let scanTargetsCall = FakeSkyLibraryCall.scanTargets(Script.scope)

    /// 状態の行に印を書いたもの
    static func withToken(_ state: SkyAlbumStoreState, _ token: SkyChangeToken) -> SkyAlbumStoreState {
        var changed = state
        changed.changeToken = token
        return changed
    }

    /// 状態の行に初回スキャン済みを立てたもの
    static func completed(_ state: SkyAlbumStoreState) -> SkyAlbumStoreState {
        var changed = state
        changed.initialScanCompleted = true
        return changed
    }

    /// 状態の行の ON を下ろしたもの（OFF の保存の形）
    static func disabled(_ state: SkyAlbumStoreState) -> SkyAlbumStoreState {
        var changed = state
        changed.settings.isEnabled = false
        return changed
    }

    /// 状態の行の基準を差し替えたもの
    static func seen(_ state: SkyAlbumStoreState, _ lastSeen: SkyLibraryAuthorization) -> SkyAlbumStoreState {
        var changed = state
        changed.lastSeenAuthorization = lastSeen
        return changed
    }

    /// スキャンが今の版で判定して書く記録（関係なし・未決・印なし・止まった時計の時刻）
    static func judged(_ number: Int, _ verdict: SkyVerdict) -> SkyPhotoRecord {
        SkyFixture.record(number, SkyFixture.judged(verdict), updatedAt: Script.clock)
    }

    /// スキャンが未処理で書く記録（関係なし・未決・印なし・止まった時計の時刻）
    static func pending(_ number: Int, _ reason: SkyPendingReason) -> SkyPhotoRecord {
        SkyFixture.record(number, .pending(reason), updatedAt: Script.clock)
    }

    /// 判定用の画像の取り出しの呼び出し
    static func fetch(_ number: Int) -> FakeSkyLibraryCall {
        .classificationImage(SkyFixture.photo(number), longSide: 768, acceptsDegraded: false)
    }

    /// 進み具合（書かない数は 0・未処理なし）
    static func progress(
        _ kind: SkyScanKind, total: Int, judged: Int = 0, sky: Int = 0, hold: Int = 0, nonSky: Int = 0,
        pending: [SkyPendingReason: Int] = [:], _ phase: SkyScanPhase
    ) -> SkyScanProgress {
        SkyScanProgress(kind: kind, total: total, judged: judged, sky: sky, hold: hold, nonSky: nonSky, pending: pending, phase: phase)
    }

    /// 1 枚あたりのミリ秒（10 の倍数を渡す。1 枚の形で作る）
    static func ms(_ milliseconds: Int) -> SkyAlbumMsPerPhoto? {
        SkyAlbumMsPerPhoto(elapsedMilliseconds: milliseconds, judgedCount: 1)
    }

    /// 終わった計測
    static func finished(
        _ kind: SkyScanKind, _ result: SkyAlbumScanResult, sky: Int = 0, hold: Int = 0, nonSky: Int = 0, pending: Int = 0,
        ms msPerPhoto: SkyAlbumMsPerPhoto? = nil
    ) -> SkyAlbumEvent {
        .scanFinished(
            kind: kind, result: result, skyCount: sky, holdCount: hold, nonSkyCount: nonSky, pendingCount: pending,
            msPerPhoto: msPerPhoto
        )
    }

    /// 件数（書かない数は 0）
    static func counts(
        sky: Int = 0, hold: Int = 0, nonSky: Int = 0, awaitingReview: Int = 0,
        added: Int = 0, autoAdded: Int = 0, excluded: Int = 0, pending: [SkyPendingReason: Int] = [:]
    ) -> SkyRecordCounts {
        SkyAlbumCoordinatorTables.counts(
            sky: sky, hold: hold, nonSky: nonSky, awaitingReview: awaitingReview,
            added: added, autoAdded: autoAdded, excluded: excluded, pending: pending
        )
    }

    /// 「始めずに表示を今に合わせる」場面の期待（書かない・呼ばない・送らない・最後の回なし）
    static func untouched(_ state: SkyAlbumFeatureState, _ stored: SkyAlbumStoreState, records: [SkyPhotoRecord] = []) -> SkyAlbumCoordinatorScanExpectation {
        SkyAlbumCoordinatorScanExpectation(
            state: state, record: Script.trace([], attempts: 0, state: stored, records: records),
            calls: [], events: [], lastScan: nil
        )
    }

    /// p01・p02 を空と判定して回し終えた、初回の期待（印ありで始めた形。S15 以外の印あり の場面で使う）
    static let presetCompleted = SkyAlbumCoordinatorScanExpectation(
        state: .idle(counts(sky: 2, awaitingReview: 2)),
        record: Script.trace(
            [nil, completed(presetState)], attempts: 2, state: completed(presetState), records: [judged(1, .sky), judged(2, .sky)]
        ),
        calls: [scanTargetsCall, fetch(1), fetch(2)],
        events: [.scanStarted(kind: .initial, totalCount: 2), finished(.initial, .completed, sky: 2, ms: ms(100))],
        lastScan: progress(.initial, total: 2, judged: 2, sky: 2, .completed)
    )

    /// p11 を再スキャンで空と判定し直した期待（S8・S15）
    static let rescanCompleted = SkyAlbumCoordinatorScanExpectation(
        state: .idle(counts(
            sky: 4, hold: 1, nonSky: 1, awaitingReview: 2, added: 2, autoAdded: 1, excluded: 1, pending: [.iCloudOnly: 1]
        )),
        record: Script.trace([nil], attempts: 1, state: fullOn, records: Script.fullRecords + [judged(11, .sky)]),
        calls: [scanTargetsCall, fetch(11)],
        events: [.scanStarted(kind: .rescan, totalCount: 1), finished(.rescan, .completed, sky: 1, ms: ms(200))],
        lastScan: progress(.rescan, total: 1, judged: 1, sky: 1, .completed)
    )

    // MARK: 場面

    /// 始める場面（S1〜S8・S25）
    static let startScenes: [SkyAlbumCoordinatorScanScene] = [
        // S1 ON・全写真・記録なし・印なしで初回：印を読んで書く → 並び → 記録 → p01 は空・p02 は非該当 → 初回済みを書いて idle。
        //   1 枚目の取り出しの前は、総数入り・0 件の scanning（最初の窓が終わるまでスキャンは何も流さないので係が出す）
        SkyAlbumCoordinatorScanScene(
            code: "S1", title: "初回スキャン・印なし",
            storeState: onState, verdicts: [SkyFixture.photo(2): .nonSky], captureAt: 1,
            steps: [.start(.initial)],
            expected: SkyAlbumCoordinatorScanExpectation(
                state: .idle(counts(sky: 1, nonSky: 1, awaitingReview: 1)),
                record: Script.trace(
                    [tokenState, nil, completed(tokenState)], attempts: 3, state: completed(tokenState),
                    records: [judged(1, .sky), judged(2, .nonSky)]
                ),
                calls: [.currentToken, scanTargetsCall, fetch(1), fetch(2)],
                events: [
                    .scanStarted(kind: .initial, totalCount: 2),
                    finished(.initial, .completed, sky: 1, nonSky: 1, ms: ms(100)),
                ],
                midway: .scanning(progress(.initial, total: 2, .running)),
                lastScan: progress(.initial, total: 2, judged: 2, sky: 1, nonSky: 1, .completed)
            )
        ),
        // S2 初回の再開（印あり・p01 は判定済み）：印を読まない・書き直さない。対象は p02 だけ
        SkyAlbumCoordinatorScanScene(
            code: "S2", title: "初回の再開",
            storeState: presetState, records: [SkyFixture.record(1, SkyFixture.judged(.sky))],
            steps: [.start(.initial)],
            expected: SkyAlbumCoordinatorScanExpectation(
                state: .idle(counts(sky: 2, awaitingReview: 2)),
                record: Script.trace(
                    [nil, completed(presetState)], attempts: 2, state: completed(presetState),
                    records: [SkyFixture.record(1, SkyFixture.judged(.sky)), judged(2, .sky)]
                ),
                calls: [scanTargetsCall, fetch(2)],
                events: [.scanStarted(kind: .initial, totalCount: 1), finished(.initial, .completed, sky: 1, ms: ms(200))],
                lastScan: progress(.initial, total: 1, judged: 1, sky: 1, .completed)
            )
        ),
        // S3 OFF で始める：何も読まない・呼ばない・送らない（表示は off）
        SkyAlbumCoordinatorScanScene(
            code: "S3", title: "OFF で始める",
            storeState: Script.off(.authorized), steps: [.start(.initial)],
            expected: untouched(.off, Script.off(.authorized))
        ),
        // S4 ON・限定で始める：始めない（表示は許可を求める形）
        SkyAlbumCoordinatorScanScene(
            code: "S4", title: "ON・限定で始める",
            authorization: .limited, storeState: Script.on(.limited), steps: [.start(.initial)],
            expected: untouched(.needsPermission(.limited), Script.on(.limited))
        ),
        // S5 状態の行が読めない：始めない。storeUnavailable と sky_album_error（読めない）
        SkyAlbumCoordinatorScanScene(
            code: "S5", title: "状態の行が読めない",
            storeState: onState, errors: Script.errors(loadState: .storeUnreadable), steps: [.start(.initial)],
            expected: SkyAlbumCoordinatorScanExpectation(
                state: .storeUnavailable(.storeUnreadable),
                record: Script.trace([], attempts: 0, state: onState, records: []),
                calls: [], events: [.error(.storeUnreadable)], lastScan: nil
            )
        ),
        // S6 初回済みで、初回と差分を始める：どちらも始めない（初回は済んだ後は始めない・差分は段階1 では始めない）
        SkyAlbumCoordinatorScanScene(
            code: "S6", title: "初回済みで初回と差分",
            storeState: fullOn, records: Script.fullRecords, steps: [.start(.initial), .start(.diff)],
            expected: untouched(.idle(Script.fullCounts), fullOn, records: Script.fullRecords)
        ),
        // S7 新しい写真（初回済み）：印を読まない・状態の行を書かない。対象は新しい p01 と未処理の p10（古い版の p11 は入れない）。
        //   p01 は空・p10 は端末に無いまま（未処理の理由と時刻を書き直す）。確認待ちが 1 増える（要件5.15 の後半）
        SkyAlbumCoordinatorScanScene(
            code: "S7", title: "新しい写真",
            storeState: fullOn, records: Script.fullRecords + [oldP11],
            photos: [SkyFixture.photo(1), SkyFixture.photo(5), SkyFixture.photo(10), SkyFixture.photo(11)],
            imageOutcomes: [SkyFixture.photo(10): .inCloudOnly],
            steps: [.start(.newPhotos)],
            expected: SkyAlbumCoordinatorScanExpectation(
                state: .idle(counts(
                    sky: 4, hold: 2, nonSky: 1, awaitingReview: 3, added: 2, autoAdded: 1, excluded: 1, pending: [.iCloudOnly: 1]
                )),
                record: Script.trace(
                    [nil], attempts: 1, state: fullOn,
                    records: [judged(1, .sky)] + Script.fullRecords.dropLast() + [pending(10, .iCloudOnly), oldP11]
                ),
                calls: [scanTargetsCall, fetch(1), fetch(10)],
                events: [
                    .scanStarted(kind: .newPhotos, totalCount: 2),
                    finished(.newPhotos, .completed, sky: 1, pending: 1, ms: ms(200)),
                ],
                lastScan: progress(.newPhotos, total: 2, judged: 1, sky: 1, pending: [.iCloudOnly: 1], .completed)
            )
        ),
        // S8 再スキャン（初回済み・古い版の p11 あり）：対象は p11 だけ（今の版の p05 は入れない）
        SkyAlbumCoordinatorScanScene(
            code: "S8", title: "再スキャン",
            storeState: fullOn, records: Script.fullRecords + [oldP11],
            photos: [SkyFixture.photo(5), SkyFixture.photo(11)],
            steps: [.start(.rescan)],
            expected: rescanCompleted
        ),
        // S25 初回の前に、新しい写真・再スキャン・差分を始める：どれも始めない（初回スキャンの前は初回だけ）
        SkyAlbumCoordinatorScanScene(
            code: "S25", title: "初回の前に新しい写真・再スキャン・差分",
            storeState: onState, steps: [.start(.newPhotos), .start(.rescan), .start(.diff)],
            expected: untouched(.readyForInitialScan, onState)
        ),
    ]

    /// 止める場面（S9〜S14・S23・S26）
    static let stopScenes: [SkyAlbumCoordinatorScanScene] = [
        // S9 1 枚目の取り出しの前に中断：判定中の p01 は「途中で止まった」で書かれ、p02 は始めない。
        //   paused で送る（判定 0 枚なので ms は付かない）。初回済みは書かない
        SkyAlbumCoordinatorScanScene(
            code: "S9", title: "1 枚目の前に中断",
            storeState: onState, fetchAction: .pause, steps: [.start(.initial)],
            expected: SkyAlbumCoordinatorScanExpectation(
                state: .readyForInitialScan,
                record: Script.trace([tokenState, nil], attempts: 2, state: tokenState, records: [Script.interruptedP01]),
                calls: [.currentToken, scanTargetsCall, fetch(1)],
                events: [.scanStarted(kind: .initial, totalCount: 2), finished(.initial, .paused, pending: 1)],
                lastScan: progress(.initial, total: 2, pending: [.interrupted: 1], .pausedByUser)
            )
        ),
        // S10 1 枚目の取り出しの前に背面：stopped で送る。理由が無いので sky_album_error は送らない
        SkyAlbumCoordinatorScanScene(
            code: "S10", title: "1 枚目の前に背面",
            storeState: onState, fetchAction: .background, steps: [.start(.initial)],
            expected: stoppedByBackground
        ),
        // S11 S10 の後に復帰（利用者の決定）：自動で始め直さない（取り出しが増えない・最後の回は止まったまま）
        SkyAlbumCoordinatorScanScene(
            code: "S11", title: "背面の後に復帰",
            storeState: onState, fetchAction: .background, steps: [.start(.initial), .becameActive],
            expected: stoppedByBackground
        ),
        // S12 始めてすぐ OFF（並んでいる間）：スキャンを始めない（取り出しも started も無い）。OFF は書いて送る
        SkyAlbumCoordinatorScanScene(
            code: "S12", title: "始めてすぐ OFF",
            storeState: onState, steps: [.startThenOff(.initial)],
            expected: SkyAlbumCoordinatorScanExpectation(
                state: .off,
                record: Script.trace([Script.off(.authorized)], attempts: 1, state: Script.off(.authorized), records: []),
                calls: [], events: [.enabledChanged(enabled: false)], lastScan: nil
            )
        ),
        // S13 始めてすぐ背面の知らせ（知らせの係に送る）：スキャンを始めない
        SkyAlbumCoordinatorScanScene(
            code: "S13", title: "始めてすぐ背面の知らせ",
            storeState: onState, steps: [.startThenBackgroundNotice(.initial)],
            expected: untouched(.readyForInitialScan, onState)
        ),
        // S14 始めてすぐ中断：スキャンを始めない
        SkyAlbumCoordinatorScanScene(
            code: "S14", title: "始めてすぐ中断",
            storeState: onState, steps: [.startThenPause(.initial)],
            expected: untouched(.readyForInitialScan, onState)
        ),
        // S23 印を書く保存の当てる前の処理の中で中断（準備の途中）：印は書かれる。取り出しも started も無い。表示は今に合わせる
        SkyAlbumCoordinatorScanScene(
            code: "S23", title: "印を書く保存の中で中断",
            storeState: onState, commitAction: .pauseOnFirstCommit, steps: [.start(.initial)],
            expected: SkyAlbumCoordinatorScanExpectation(
                state: .readyForInitialScan,
                record: Script.trace([tokenState], attempts: 1, state: tokenState, records: []),
                calls: [.currentToken], events: [], lastScan: nil
            )
        ),
        // S26 回し終えた後に OFF：OFF を保存できたら最後の回を消す。OFF は isEnabled だけを書く（初回済み・印はそのまま）
        SkyAlbumCoordinatorScanScene(
            code: "S26", title: "回し終えた後に OFF",
            storeState: presetState, steps: [.start(.initial), .setEnabled(false)],
            expected: SkyAlbumCoordinatorScanExpectation(
                state: .off,
                record: Script.trace(
                    [nil, completed(presetState), disabled(completed(presetState))], attempts: 3,
                    state: disabled(completed(presetState)), records: [judged(1, .sky), judged(2, .sky)]
                ),
                calls: [scanTargetsCall, fetch(1), fetch(2)],
                events: [
                    .scanStarted(kind: .initial, totalCount: 2),
                    finished(.initial, .completed, sky: 2, ms: ms(100)),
                    .enabledChanged(enabled: false),
                ],
                lastScan: nil
            )
        ),
    ]

    /// 背面で止まった初回の期待（S10・S11）
    static let stoppedByBackground = SkyAlbumCoordinatorScanExpectation(
        state: .readyForInitialScan,
        record: Script.trace([tokenState, nil], attempts: 2, state: tokenState, records: [Script.interruptedP01]),
        calls: [.currentToken, scanTargetsCall, fetch(1)],
        events: [.scanStarted(kind: .initial, totalCount: 2), finished(.initial, .stopped, pending: 1)],
        lastScan: progress(.initial, total: 2, pending: [.interrupted: 1], .stopped(nil))
    )

    /// 順の場面（S15・S17・S22・S24）
    static let orderScenes: [SkyAlbumCoordinatorScanScene] = [
        // S15 2 回続けて始める（再スキャン）：2 回目は並べずに捨てるので、1 回だけ走る
        SkyAlbumCoordinatorScanScene(
            code: "S15", title: "2 回続けて始める",
            storeState: fullOn, records: Script.fullRecords + [oldP11],
            photos: [SkyFixture.photo(5), SkyFixture.photo(11)],
            steps: [.startTwice(.rescan)],
            expected: rescanCompleted
        ),
        // S17 1 枚目の取り出しの前に復帰を呼ぶ（基準は限定・今は全写真）：確かめ直しはスキャンの後に回る。
        //   計測は started → finished → permission_result、記録は印 → 写真 → 初回済み → 基準の順
        SkyAlbumCoordinatorScanScene(
            code: "S17", title: "スキャン中の復帰",
            storeState: Script.on(.limited), fetchAction: .becameActive, steps: [.start(.initial)],
            expected: SkyAlbumCoordinatorScanExpectation(
                state: .idle(counts(sky: 2, awaitingReview: 2)),
                record: Script.trace(
                    [
                        withToken(Script.on(.limited), token0), nil, completed(withToken(Script.on(.limited), token0)),
                        seen(completed(withToken(Script.on(.limited), token0)), .authorized),
                    ],
                    attempts: 4, state: seen(completed(withToken(Script.on(.limited), token0)), .authorized),
                    records: [judged(1, .sky), judged(2, .sky)]
                ),
                calls: [.currentToken, scanTargetsCall, fetch(1), fetch(2)],
                events: [
                    .scanStarted(kind: .initial, totalCount: 2),
                    finished(.initial, .completed, sky: 2, ms: ms(100)),
                    .permissionResult(status: .authorized, requested: false),
                ],
                lastScan: progress(.initial, total: 2, judged: 2, sky: 2, .completed)
            )
        ),
        // S22 係の外から始めたスキャンが走っている間に始める：スキャンは何も流さずに閉じるので、stopped として組で送る。
        //   外のスキャンが p01・p02 を書く（係は初回済みを書かない）
        SkyAlbumCoordinatorScanScene(
            code: "S22", title: "外のスキャンが走っている間に始める",
            storeState: presetState, steps: [.startDuringExternalScan(.initial)],
            expected: SkyAlbumCoordinatorScanExpectation(
                state: .readyForInitialScan,
                record: Script.trace([nil], attempts: 1, state: presetState, records: [judged(1, .sky), judged(2, .sky)]),
                calls: [fetch(1), scanTargetsCall, fetch(2)],
                events: [.scanStarted(kind: .initial, totalCount: 2), finished(.initial, .stopped)],
                lastScan: progress(.initial, total: 2, .stopped(nil))
            )
        ),
        // S24 始めて、返った Task をすぐ取り消す（要件5.11）：取り消しても回し終える
        SkyAlbumCoordinatorScanScene(
            code: "S24", title: "返った Task を取り消す",
            storeState: presetState, fetchAction: .holdUntilReturnedTaskEnds, steps: [.startThenCancel(.initial)],
            expected: presetCompleted
        ),
    ]

    /// 失敗と進み具合の場面（S16・S18〜S21）
    static let failureScenes: [SkyAlbumCoordinatorScanScene] = [
        // S16 1 枚目の取り出しの前に許可を限定に下げる：stopped（許可の不足）・sky_album_error（許可の変化）・表示は許可を求める形
        SkyAlbumCoordinatorScanScene(
            code: "S16", title: "スキャン中に許可が下がる",
            storeState: presetState, fetchAction: .lowerPermission(.limited), steps: [.start(.initial)],
            expected: SkyAlbumCoordinatorScanExpectation(
                state: .needsPermission(.limited),
                record: Script.trace([nil], attempts: 1, state: presetState, records: [pending(1, .permissionChanged)]),
                calls: [scanTargetsCall, fetch(1)],
                events: [
                    .scanStarted(kind: .initial, totalCount: 2),
                    finished(.initial, .stopped, pending: 1),
                    .error(.permissionChanged),
                ],
                lastScan: progress(.initial, total: 2, pending: [.permissionChanged: 1], .stopped(.permissionInsufficient(.limited)))
            )
        ),
        // S18 スキャンの保存に失敗（記録の空き不足）：stopped（空き不足）・sky_album_error（空き不足）。表示は今に合わせる
        SkyAlbumCoordinatorScanScene(
            code: "S18", title: "スキャンの保存に失敗",
            storeState: presetState, errors: Script.errors(commit: .storageFull), steps: [.start(.initial)],
            expected: SkyAlbumCoordinatorScanExpectation(
                state: .readyForInitialScan,
                record: Script.trace([], attempts: 1, state: presetState, records: []),
                calls: [scanTargetsCall, fetch(1), fetch(2)],
                events: [
                    .scanStarted(kind: .initial, totalCount: 2),
                    finished(.initial, .stopped),
                    .error(.storageFull),
                ],
                lastScan: progress(.initial, total: 2, .stopped(.storageFull))
            )
        ),
        // S19 印が読めない：印なしで始めて回し終える。初回済みは書く。sky_album_error は送らない
        SkyAlbumCoordinatorScanScene(
            code: "S19", title: "印が読めない",
            storeState: onState, historyUnavailable: true, steps: [.start(.initial)],
            expected: SkyAlbumCoordinatorScanExpectation(
                state: .idle(counts(sky: 2, awaitingReview: 2)),
                record: Script.trace(
                    [nil, completed(onState)], attempts: 2, state: completed(onState), records: [judged(1, .sky), judged(2, .sky)]
                ),
                calls: [.currentToken, scanTargetsCall, fetch(1), fetch(2)],
                events: [.scanStarted(kind: .initial, totalCount: 2), finished(.initial, .completed, sky: 2, ms: ms(100))],
                lastScan: progress(.initial, total: 2, judged: 2, sky: 2, .completed)
            )
        ),
        // S20 初回済みを書けない：completed で送ってから sky_album_error（その他）。表示は storeUnavailable（保存の失敗）
        SkyAlbumCoordinatorScanScene(
            code: "S20", title: "初回済みを書けない",
            storeState: presetState, commitAction: .failInitialScanCompleted, steps: [.start(.initial)],
            expected: SkyAlbumCoordinatorScanExpectation(
                state: .storeUnavailable(.saveFailed),
                record: Script.trace([nil], attempts: 2, state: presetState, records: [judged(1, .sky), judged(2, .sky)]),
                calls: [scanTargetsCall, fetch(1), fetch(2)],
                events: [
                    .scanStarted(kind: .initial, totalCount: 2),
                    finished(.initial, .completed, sky: 2, ms: ms(100)),
                    .error(.unknown),
                ],
                lastScan: progress(.initial, total: 2, judged: 2, sky: 2, .completed)
            )
        ),
        // S21 窓を 1 枚にして、2 枚目の取り出しの前に state を写す：途中は 1 枚判定した scanning（流れの値を写す）
        SkyAlbumCoordinatorScanScene(
            code: "S21", title: "流れの値を表示に写す",
            storeState: presetState, policy: SkyScanPolicy(maxConcurrent: 1, commitEvery: 1, acceptsDegraded: false),
            captureAt: 2, steps: [.start(.initial)],
            expected: SkyAlbumCoordinatorScanExpectation(
                state: .idle(counts(sky: 2, awaitingReview: 2)),
                record: Script.trace(
                    [nil, nil, completed(presetState)], attempts: 3, state: completed(presetState),
                    records: [judged(1, .sky), judged(2, .sky)]
                ),
                calls: [scanTargetsCall, fetch(1), fetch(2)],
                events: [.scanStarted(kind: .initial, totalCount: 2), finished(.initial, .completed, sky: 2, ms: ms(100))],
                midway: .scanning(progress(.initial, total: 2, judged: 1, sky: 1, .running)),
                lastScan: progress(.initial, total: 2, judged: 2, sky: 2, .completed)
            )
        ),
    ]

    /// 全部の S 場面（番号の順）
    static var allScenes: [SkyAlbumCoordinatorScanScene] {
        (startScenes + stopScenes + orderScenes + failureScenes).sorted { number($0.code) < number($1.code) }
    }

    /// 場面の番号の数の部分（S12 → 12）
    private static func number(_ code: String) -> Int {
        Int(code.dropFirst()) ?? 0
    }

    // MARK: 流し手

    /// 場面を順に係へ流し、期待と違った項目の破れを、場面の順・項目の順に返す（空なら守れている）
    @MainActor
    static func problems(_ scenes: [SkyAlbumCoordinatorScanScene], _ make: SkyAlbumCoordinatorFactory) async -> [String] {
        var found: [String] = []
        for scene in scenes {
            let outcome = await run(scene, make)
            let expected = scene.expected
            if outcome.state != expected.state {
                found.append(line(scene, .state))
            }
            if outcome.record != expected.record {
                found.append(line(scene, .record))
            }
            if outcome.calls != expected.calls {
                found.append(line(scene, .calls))
            }
            if outcome.events != expected.events {
                found.append(line(scene, .events))
            }
            if scene.captureAt != nil, outcome.midway != expected.midway {
                found.append(line(scene, .midway))
            }
            if outcome.lastScan != expected.lastScan {
                found.append(line(scene, .lastScan))
            }
        }
        return found
    }

    /// 破れの文
    static func line(_ scene: SkyAlbumCoordinatorScanScene, _ item: SkyAlbumCoordinatorScanItem) -> String {
        "\(scene.label)・\(item.rawValue)：期待と違う"
    }

    /// 1 つの場面を組んで流す
    @MainActor
    private static func run(_ scene: SkyAlbumCoordinatorScanScene, _ make: SkyAlbumCoordinatorFactory) async -> SkyAlbumCoordinatorScanOutcome {
        let library = FakeSkyLibrary(photos: scene.photos, authorization: scene.authorization)
        if scene.historyUnavailable {
            var failures = library.failures
            failures.historyUnavailable = true
            library.failures = failures
        }
        for (photo, outcome) in scene.imageOutcomes {
            library.setImageOutcome(outcome, for: photo)
        }
        let store = FakeSkyRecordStore(records: scene.records, state: scene.storeState)
        store.errors = scene.errors
        let classifier = FakeSkyClassifier(library: library)
        classifier.fallback = SkyClassification(verdict: .sky, isHighConfidence: false)
        for (photo, verdict) in scene.verdicts {
            classifier.setResult(SkyClassification(verdict: verdict, isHighConfidence: false), for: photo)
        }
        let conditions = FakeSkyDeviceConditions()
        // 止まった時計（スキャンが書き換える時刻）。@Sendable の中では値を写して使う
        let stoppedClock = Script.clock
        let scanner = SkyPhotoScanner(
            reader: library, classifier: classifier, store: store, conditions: conditions,
            policy: scene.policy, now: { stoppedClock }
        )
        let log = SkyAlbumCoordinatorEventLog()
        let center = NotificationCenter()
        let coordinator = make(
            Script.parts(library: library, store: store, scanner: scanner, conditions: conditions, notificationCenter: center, log: log)
        )
        let midway = SkyAlbumCoordinatorScanStateBox()
        let returned = SkyAlbumCoordinatorScanTaskBox()
        let recheck = SkyAlbumCoordinatorScanTaskBox()
        installFetchHook(scene, coordinator: coordinator, library: library, midway: midway, returned: returned, recheck: recheck)
        installCommitHook(scene, coordinator: coordinator, store: store)

        for step in scene.steps {
            switch step {
            case .reload:
                await coordinator.reloadState()
            case let .start(kind):
                await wait(coordinator.startScan(kind), upTo: Script.streamTimeoutSeconds)
            case let .startThenOff(kind):
                let task = coordinator.startScan(kind)
                await coordinator.setEnabled(false)
                await wait(task, upTo: Script.streamTimeoutSeconds)
            case let .startThenPause(kind):
                let task = coordinator.startScan(kind)
                await coordinator.pauseScan()
                await wait(task, upTo: Script.streamTimeoutSeconds)
            case let .startThenBackgroundNotice(kind):
                let task = coordinator.startScan(kind)
                // 主スレッド（係の中）から送る。係の受け取りは送ったスレッドのまま同期で呼ばれる
                center.post(name: UIApplication.didEnterBackgroundNotification, object: nil)
                await wait(task, upTo: Script.streamTimeoutSeconds)
            case let .startTwice(kind):
                let first = coordinator.startScan(kind)
                let second = coordinator.startScan(kind)
                await wait(first, upTo: Script.streamTimeoutSeconds)
                await wait(second, upTo: Script.streamTimeoutSeconds)
            case let .startThenCancel(kind):
                let task = coordinator.startScan(kind)
                returned.set(task)
                task.cancel()
                await wait(task, upTo: Script.streamTimeoutSeconds)
            case let .startDuringExternalScan(kind):
                await startDuringExternalScan(kind, coordinator: coordinator, library: library, scanner: scanner)
            case .becameActive:
                await wait(coordinator.handleBecameActive(), upTo: Script.streamTimeoutSeconds)
            case let .setEnabled(enabled):
                await coordinator.setEnabled(enabled)
            }
        }
        // 取り出しの前の処理の中で呼んだ復帰の確かめ直しの終わりを待つ
        if let task = recheck.task {
            await wait(task, upTo: Script.streamTimeoutSeconds)
        }
        await settle(conditions)
        library.setImageFetchHook(nil)
        store.setCommitHook(nil)
        return await SkyAlbumCoordinatorScanOutcome(
            state: coordinator.state,
            record: .of(store),
            calls: library.calls,
            events: log.events,
            midway: midway.value,
            lastScan: coordinator.lastScan
        )
    }

    /// 取り出しの前の処理を置く（写す枚目で state を写し、1 枚目で決めたことをする）
    @MainActor
    private static func installFetchHook(
        _ scene: SkyAlbumCoordinatorScanScene,
        coordinator: any SkyAlbumCoordinatorUnderTest,
        library: FakeSkyLibrary,
        midway: SkyAlbumCoordinatorScanStateBox,
        returned: SkyAlbumCoordinatorScanTaskBox,
        recheck: SkyAlbumCoordinatorScanTaskBox
    ) {
        let captureAt = scene.captureAt
        let expectedMidway = scene.expected.midway
        let action = scene.fetchAction
        guard captureAt != nil || action != nil else {
            return
        }
        library.setImageFetchHook { _, fetchNumber in
            if fetchNumber == captureAt {
                let state = await midwayState(of: coordinator, toBe: expectedMidway, upTo: Script.waitSeconds)
                midway.set(state)
            }
            guard fetchNumber == 1, let action else {
                return
            }
            switch action {
            case .pause:
                await coordinator.pauseScan()
            case .background:
                await coordinator.handleEnteredBackground().value
            case let .lowerPermission(authorization):
                library.authorization = authorization
            case .becameActive:
                let task = await coordinator.handleBecameActive()
                recheck.set(task)
                await wait(task, upTo: Script.waitSeconds)
            case .holdUntilReturnedTaskEnds:
                if let task = returned.task {
                    await wait(task, upTo: Script.waitSeconds)
                }
            }
        }
    }

    /// 「途中」の state を読む（タスク14.3 のテストの揺れの直し・利用者が決めた）。
    ///
    /// スキャンはこの取り出しの前の処理の中で止まっているので、待つ間に新しい値は流れない。待つ間に表示を変えうるのは、
    /// もう流れた値を係が写すことだけ。係の写しとこの読みのどちらが先に主スレッドに乗るかは決まっていないので、
    /// 場面の期待の「途中」になるまで、上限つきで読み直してから返す。期待に届かなければ、上限のときの state を返す
    /// （間違った作りは、上限まで待ってから赤になる）。
    /// この理屈は、「途中」を読む場面（S1・S21）の手が `.start` だけのときに成り立つ。並行する手のある場面に
    /// captureAt を付けると、待つ間に手が表示を変えうるので崩れる
    @MainActor
    private static func midwayState(
        of coordinator: any SkyAlbumCoordinatorUnderTest,
        toBe expected: SkyAlbumFeatureState?,
        upTo seconds: TimeInterval
    ) async -> SkyAlbumFeatureState {
        let deadline = Date().addingTimeInterval(seconds)
        while true {
            let state = coordinator.state
            if state == expected || Date() >= deadline {
                return state
            }
            // 待つ間は主スレッドを手放す（係が流れの値を写せるように）
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
    }

    /// 記録の当てる前の処理を置く
    @MainActor
    private static func installCommitHook(
        _ scene: SkyAlbumCoordinatorScanScene,
        coordinator: any SkyAlbumCoordinatorUnderTest,
        store: FakeSkyRecordStore
    ) {
        guard let action = scene.commitAction else {
            return
        }
        store.setCommitHook { batch, attemptNumber in
            switch action {
            case .pauseOnFirstCommit:
                if attemptNumber == 1 {
                    await coordinator.pauseScan()
                }
            case .failInitialScanCompleted:
                if batch.state?.initialScanCompleted == true {
                    store.errors.commit = .saveFailed
                }
            }
        }
    }

    /// 係の外からスキャン（p01・p02 の初回）を始め、1 枚目の取り出しの前の処理の中で係から始める。
    /// 係の Task が終わってから放し、外のスキャンの流れが閉じるのを待つ（閉じなければ手放す）
    @MainActor
    private static func startDuringExternalScan(
        _ kind: SkyScanKind,
        coordinator: any SkyAlbumCoordinatorUnderTest,
        library: FakeSkyLibrary,
        scanner: SkyPhotoScanner
    ) async {
        library.setImageFetchHook { _, fetchNumber in
            guard fetchNumber == 1 else {
                return
            }
            let task = await coordinator.startScan(kind)
            await wait(task, upTo: Script.streamTimeoutSeconds)
        }
        let stream = await scanner.start(kind: .initial, targets: Script.scanPhotos)
        let closed = SkyAlbumCoordinatorSignal()
        let reader = Task {
            for await _ in stream {}
            closed.fire()
        }
        await closed.wait(upTo: Script.streamTimeoutSeconds)
        // 閉じなかった流れは手放す（スキャンが止まる）。閉じていれば何もしない
        reader.cancel()
        library.setImageFetchHook(nil)
    }

    /// Task が終わるか、seconds たつまで待つ
    static func wait(_ task: Task<Void, Never>, upTo seconds: TimeInterval) async {
        let finished = SkyAlbumCoordinatorSignal()
        let watcher = Task {
            await task.value
            finished.fire()
        }
        await finished.wait(upTo: seconds)
        watcher.cancel()
    }

    /// スキャンが走り終えるまで待つ（端末の状態の流れが全部外れるまで・上限 20 秒）。
    /// スキャンは保存を終えてから流れを外すので、外れたら記録はもう変わらない
    private static func settle(_ conditions: FakeSkyDeviceConditions) async {
        let deadline = Date().addingTimeInterval(Script.streamTimeoutSeconds)
        while conditions.activeStreamCount > 0, Date() < deadline {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
    }
}

// MARK: - 低電力の表

/// 低電力の表の入力（スキャンの種類と、低電力モードか）
struct SkyAlbumLowPowerInput {
    let kind: SkyScanKind
    let isLowPowerMode: Bool
}

/// 低電力の知らせの表（要件12.5：初回と再スキャンの前だけ）
enum SkyAlbumCoordinatorLowPowerTable {
    private static func row(_ label: String, _ kind: SkyScanKind, _ lowPower: Bool, _ expected: Bool) -> SkyRuleRow<SkyAlbumLowPowerInput, Bool> {
        SkyRuleRow(label: label, input: SkyAlbumLowPowerInput(kind: kind, isLowPowerMode: lowPower), expected: expected)
    }

    static let rows: [SkyRuleRow<SkyAlbumLowPowerInput, Bool>] = [
        row("初回・低電力", .initial, true, true),
        row("初回・低電力でない", .initial, false, false),
        row("再スキャン・低電力", .rescan, true, true),
        row("再スキャン・低電力でない", .rescan, false, false),
        row("新しい写真・低電力", .newPhotos, true, false),
        row("新しい写真・低電力でない", .newPhotos, false, false),
        row("差分・低電力", .diff, true, false),
        row("差分・低電力でない", .diff, false, false),
    ]

    /// 表の行ごとに係を組み、期待と違った行の破れを表の順に返す（空なら守れている）
    @MainActor
    static func problems(_ make: SkyAlbumCoordinatorFactory) -> [String] {
        rows.compactMap { row in
            let library = FakeSkyLibrary()
            let store = FakeSkyRecordStore()
            let conditions = FakeSkyDeviceConditions(isLowPowerMode: row.input.isLowPowerMode)
            let scanner = SkyPhotoScanner(
                reader: library, classifier: FakeSkyClassifier(library: library), store: store, conditions: conditions,
                policy: SkyAlbumCoordinatorScript.policy
            )
            let coordinator = make(
                SkyAlbumCoordinatorScript.parts(
                    library: library, store: store, scanner: scanner, conditions: conditions,
                    notificationCenter: NotificationCenter(), log: SkyAlbumCoordinatorEventLog()
                )
            )
            return coordinator.needsLowPowerNotice(before: row.input.kind) == row.expected ? nil : "\(row.label)：期待と違う"
        }
    }
}

// MARK: - 本物のテスト

/// 係のスキャンの開始と、画面を離れたときのテスト（タスク14.3）
///
/// 本物の係を台本に流し、どの場面のどの項目も期待どおりかを見る。場面の番号の重なりと空の表も破れにする
final class SkyAlbumCoordinatorScanTests: XCTestCase {
    /// 始める台本（S1〜S8・S25）
    @MainActor
    func testStartScanScriptHolds() async {
        let scenes = SkyAlbumCoordinatorScanScript.startScenes
        let problems = await SkyAlbumCoordinatorScanScript.problems(scenes, SkyAlbumCoordinatorScript.real)
        XCTAssertEqual(SkyRuleTable.holdProblems(labels: scenes.map(\.code), problems: problems), [])
    }

    /// 止める台本（S9〜S14・S23・S26）
    @MainActor
    func testStopScanScriptHolds() async {
        let scenes = SkyAlbumCoordinatorScanScript.stopScenes
        let problems = await SkyAlbumCoordinatorScanScript.problems(scenes, SkyAlbumCoordinatorScript.real)
        XCTAssertEqual(SkyRuleTable.holdProblems(labels: scenes.map(\.code), problems: problems), [])
    }

    /// 順の台本（S15・S17・S22・S24）
    @MainActor
    func testScanOrderScriptHolds() async {
        let scenes = SkyAlbumCoordinatorScanScript.orderScenes
        let problems = await SkyAlbumCoordinatorScanScript.problems(scenes, SkyAlbumCoordinatorScript.real)
        XCTAssertEqual(SkyRuleTable.holdProblems(labels: scenes.map(\.code), problems: problems), [])
    }

    /// 失敗と進み具合の台本（S16・S18〜S21）
    @MainActor
    func testScanFailureScriptHolds() async {
        let scenes = SkyAlbumCoordinatorScanScript.failureScenes
        let problems = await SkyAlbumCoordinatorScanScript.problems(scenes, SkyAlbumCoordinatorScript.real)
        XCTAssertEqual(SkyRuleTable.holdProblems(labels: scenes.map(\.code), problems: problems), [])
    }

    /// 全部の S 場面の番号が重ならない（陽性対照の赤のマスが場面を見分けられるように）
    func testScanSceneCodesAreUnique() {
        let codes = SkyAlbumCoordinatorScanScript.allScenes.map(\.code)
        XCTAssertEqual(Set(codes).count, codes.count)
    }

    /// 低電力の知らせの表（要件12.5）
    @MainActor
    func testLowPowerNoticeTableHolds() async {
        let rows = SkyAlbumCoordinatorLowPowerTable.rows
        let problems = SkyAlbumCoordinatorLowPowerTable.problems(SkyAlbumCoordinatorScript.real)
        XCTAssertEqual(SkyRuleTable.holdProblems(labels: rows.map(\.label), problems: problems), [])
    }

    /// スキャンの版は、判定から写した版（既定と違う古い版の判定で組んで見る）。
    /// タスク15.1 で、版は actor の中で聞く形（classifierVersion()）になった
    func testScannerVersionComesFromClassifier() async throws {
        let library = FakeSkyLibrary()
        let scanner = SkyPhotoScanner(
            reader: library, classifier: FakeSkyClassifier(library: library, version: SkyFixture.olderVersion),
            store: FakeSkyRecordStore(), conditions: FakeSkyDeviceConditions(), policy: SkyAlbumCoordinatorScript.policy
        )
        let version = try await scanner.classifierVersion()
        XCTAssertEqual(version, SkyFixture.olderVersion)
    }
}
