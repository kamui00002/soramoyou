//
//  SkyAlbumCoordinatorTests.swift ⭐️
//  SoramoyouTests
//
//  空写真の自動アルバムの係のテスト（Kiro sky-photo-auto-album タスク14.1 の状態と ON・OFF、
//  タスク14.2 の許可を求める流れと復帰・要件16.10）
//
//  - 決め方の表：状態の行の読みの結果と許可の状態（タスク14.4 から、消えたと分かったアルバムの ID も）から、
//    状態（か「件数を読む」）を決める関数を、表の形で確かめる
//  - 件数の表：記録の並びから件数を数える決まり（SkyRecordCounts(tallying:omitting:)）を、表の形で確かめる。
//    取れない除外を外す決まり（9.15・タスク18.2）は、別の表（omissionRows）で見る
//  - 係の台本：偽物の写真ライブラリ（許可の口と読み取りの口を兼ねる）・偽物の記録・本物のスキャン（偽物の部品で組む）で場面を組み、
//    係に流す。場面ごとに見る項目は 5 つ：状態（最後の state）／記録（反映した commit の状態の並び・commit を試みた回数・
//    場面の後の状態の行と写真の記録・場面の後に置き場があるか）／呼び出し（偽物のライブラリに来た呼び出しの全部）／
//    計測（送ったイベントの並び）／スキャン（スキャンを走らせた場面だけ・最後の段階）
//  - タスク14.5 で、E11・E12・E13・E16 の計測に sky_album_error を足した（ON・OFF の読めない・保存できないも送る）。
//    ログの行は、これらの場面では見ない（ログの行を見るのは 14.5 の P 場面だけ。SkyAlbumCoordinatorApplyTests）
//  - 場面は 3 組：E1〜E16（タスク14.1）・A1〜A10（復帰・タスク14.2）・Q1〜Q8（説明の「続ける」・タスク14.2）。
//    復帰の場面は、復帰の処理が返した Task の終わりを待つ（読み直しの口で待つと、表示を合わせたのが読み直しの側になるため）。
//    起動をまたぐ場面は、同じ記録・写真ライブラリ・計測の記録で係を作り直す
//  - 破れの文は「場面・項目：期待と違う」。本物では破れが空になることを見る（SkyRuleTable.holdProblems を通す）
//  - 陽性対照は SkyAlbumCoordinatorPositiveControlTests。壊した係・壊した決め方・壊した数え方は、そちらのファイルの中だけに置く
//  - 期待は直に書く（係や規則と同じ計算で作らない）。写真とアルバムの識別子は見本（p01・a01）
//  - スキャンを走らせる場面は、1 枚目の取り出しの前の処理の中で OFF にし、OFF が返るまで取り出しを待たせる
//    （時間に頼らずに「スキャンが走っている間の OFF」を作る。スキャンのテストの場面25 と同じ形）
//  - ON の保存を待たせる場面（E15）は、偽物の記録の当てる前に呼ぶ処理で 1 回目の保存を待たせ、OFF を呼び、
//    OFF が終わるか 1 秒たったら放す。本物は OFF が前の操作を待つので毎回 1 秒に当たるが、OFF は放すまで何も読まない・書かないので、
//    結果は時間によらない。操作を順に流さない作りは、OFF が待たずに終わるので、すぐ放される
//  - 本物と陽性対照のファイルで共有するもの（口・工場の型・場面・流し手・表）だけを internal にし、
//    名前を SkyAlbumCoordinator で始める（同じテストのモジュールに足すほかのファイルの名前とぶつけないため）
//

import Foundation
@testable import Soramoyou
import XCTest

// MARK: - テスト側の口

/// テストが係を呼ぶ口。本物の SkyAlbumCoordinator も、陽性対照の壊した係も、この口で同じ台本に流す
@MainActor
protocol SkyAlbumCoordinatorUnderTest: AnyObject, Sendable {
    var state: SkyAlbumFeatureState { get }
    func reloadState() async
    func setEnabled(_ enabled: Bool) async
    /// 復帰の処理（タスク14.2）。並べた確かめ直しの Task を返す（テストはこれで終わりを待つ）
    @discardableResult
    func handleBecameActive() -> Task<Void, Never>
    /// 説明の「続ける」（タスク14.2）
    func requestPermissionFromExplanation() async
    /// 最後に走り終えた回の最後の進み具合（タスク14.3）。判定を組めずに始められなかった回も入る（タスク15.1）
    var lastScan: SkyScanProgress? { get }
    /// スキャンを始める（タスク14.3）。列の操作を待つだけの Task を返す（テストはこれで終わりを待つ）
    @discardableResult
    func startScan(_ kind: SkyScanKind) -> Task<Void, Never>
    /// 利用者の中断（タスク14.3）
    func pauseScan() async
    /// 背面に回った（タスク14.3）。止める知らせを届ける Task を返す
    @discardableResult
    func handleEnteredBackground() -> Task<Void, Never>
    /// スキャンの前に低電力モードの知らせを出すか（タスク14.3）
    func needsLowPowerNotice(before kind: SkyScanKind) -> Bool
    /// 写真アプリでの専用アルバムの今の名前（タスク14.4）
    var albumTitle: String? { get }
    /// 画面を開いたときの比較（タスク14.4）。並べた比べる操作の Task を返す（テストはこれで終わりを待つ）
    @discardableResult
    func refreshOnOpen() -> Task<Void, Never>
    /// 消えた専用アルバムの作り直し（タスク14.4）。画面が失敗を出すためのエラーを返す
    func recreateAlbum() async -> SkyAlbumError?
    /// 追加の確定（タスク14.5）
    func apply(_ choices: [SkyPhotoID: SkyReviewChoice], albumChoice: SkyAlbumChoice?) async -> SkyApplyOutcome
    /// アルバムから外す（タスク14.5 の後半）。画面が失敗を出すためのエラーを返す
    func removeFromAlbum(_ id: SkyPhotoID) async -> SkyAlbumError?
    /// 除外の取り消し（タスク14.5 の後半）。画面が失敗を出すためのエラーを返す
    func restoreExclusion(_ id: SkyPhotoID) async -> SkyAlbumError?
    /// 記録の消去（タスク14.5 の後半）。画面が失敗を出すためのエラーを返す
    func eraseRecords() async -> SkyAlbumError?
    /// 候補の確認の画面に出す写真を読む（タスク15.6）
    func reviewCandidates() async -> SkyReviewReadOutcome
    /// 確認の画面で選んだ 1 枚の選択を書く（タスク15.6）
    func recordReviewChoice(_ choice: SkyReviewChoice, for id: SkyPhotoID) async -> SkyReviewChoiceOutcome
    /// 最後の確定でアルバムに入っている写真の数（タスク15.7）
    var lastApplied: Int? { get }
    /// 追加済みと除外の一覧の画面に出す写真を読む（タスク15.8）
    func manageLists() async -> SkyManageReadOutcome
    /// 件数の画面の添え物（記録の大きさと、ほかの版で判定した写真があるか）を読む（タスク15.5）
    func overviewDetails() async -> SkyOverviewDetails?
}

extension SkyAlbumCoordinator: SkyAlbumCoordinatorUnderTest {
    /// 見本の写真（p00〜p99）の全部を、確認の画面に出していたことにして確定する（今までの台本の口。タスク 20.1 の段 1）
    ///
    /// 本番の口は、出していた写真（shown）を必ず渡す。絞ることの確かめは SkyAlbumShownPhotosTests
    func apply(_ choices: [SkyPhotoID: SkyReviewChoice], albumChoice: SkyAlbumChoice? = nil) async -> SkyApplyOutcome {
        await apply(choices, shown: Set(SkyFixture.photos(0 ... 99)), shownAsHold: [], albumChoice: albumChoice)
    }
}

/// 係を組む部品の束（タスク14.3 で、部品が増えたので束にした。タスク14.4 で出口と時刻の時計を、タスク14.5 でログの行の口を足した）
struct SkyAlbumCoordinatorParts {
    let permission: any SkyLibraryPermissionProviding
    let store: any SkyAlbumRecordStoring
    let scanner: SkyPhotoScanner
    let reader: any SkyPhotoLibraryReading
    let history: any SkyPhotoChangeHistoryReading
    /// 本機能の設定の値（タスク21.3 で、範囲だけから広げた）
    let configuration: SkyAlbumConfiguration
    let conditions: any SkyDeviceConditionsProviding
    /// 専用アルバムの出口（偽物の写真ライブラリと記録で組んだ本物の出口・タスク14.4）
    let exit: PhotosAlbumExit
    let notificationCenter: NotificationCenter
    let uptime: () -> TimeInterval
    /// 時刻の時計（止まった時計・タスク14.4）
    let now: @Sendable () -> Date
    let logEvent: (SkyAlbumEvent) -> Void
    /// ログの行を書く口（記録するだけ・タスク14.5）
    let recordError: (SkyAlbumError, Int) -> Void

    /// スキャンの範囲（設定の値のうち）
    var scope: SkyScanScope {
        configuration.scanScope
    }
}

/// 係を組む関数の形（部品の束を受け取る）
typealias SkyAlbumCoordinatorFactory = @MainActor (SkyAlbumCoordinatorParts) -> any SkyAlbumCoordinatorUnderTest

// MARK: - 待ち合わせと記録の道具

/// ログの行の 1 行（エラーの種類と件数・タスク14.5）
struct SkyAlbumCoordinatorLogLine: Equatable {
    let error: SkyAlbumError
    let count: Int
}

/// 送った計測と書いたログの行を、来た順に覚える（係の計測を送る口と、ログの行を書く口に渡す）
final class SkyAlbumCoordinatorEventLog: @unchecked Sendable {
    private let lock = NSLock()
    private var values: [SkyAlbumEvent] = []
    private var lineValues: [SkyAlbumCoordinatorLogLine] = []

    func append(_ event: SkyAlbumEvent) {
        lock.withLock { values.append(event) }
    }

    /// ログの行を覚える（タスク14.5）
    func appendLine(_ error: SkyAlbumError, count: Int) {
        lock.withLock { lineValues.append(SkyAlbumCoordinatorLogLine(error: error, count: count)) }
    }

    /// 送った計測（来た順）
    var events: [SkyAlbumEvent] {
        lock.withLock { values }
    }

    /// 書いたログの行（来た順・タスク14.5）
    var lines: [SkyAlbumCoordinatorLogLine] {
        lock.withLock { lineValues }
    }
}

/// 呼ぶたびに 0.2 秒進む時計（係の経過時間の時計に渡す・タスク14.3）。100 秒から始める
///
/// 係は 1 回の走りで、始める前と閉じた後に 1 回ずつ読むので、経過はいつも 0.2 秒（200 ミリ秒）になる
final class SkyAlbumCoordinatorTicker: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    /// 今の値を返し、次の値へ進める
    func next() -> TimeInterval {
        lock.withLock { () -> TimeInterval in
            defer { count += 1 }
            return 100 + 0.2 * Double(count)
        }
    }
}

/// 1 回だけ鳴る合図（何度鳴らしても 1 回。待つ側は何人でもよい）
final class SkyAlbumCoordinatorSignal: @unchecked Sendable {
    private let lock = NSLock()
    private var fired = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    /// 鳴らす（2 回目からは何もしない）
    func fire() {
        let waiting = lock.withLock { () -> [CheckedContinuation<Void, Never>] in
            guard !fired else { return [] }
            fired = true
            defer { waiters = [] }
            return waiters
        }
        for waiter in waiting {
            waiter.resume()
        }
    }

    /// 鳴ったか
    var hasFired: Bool {
        lock.withLock { fired }
    }

    /// 鳴るまで待つ（もう鳴っていればすぐ戻る）
    func wait() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let resumesNow = lock.withLock { () -> Bool in
                guard !fired else { return true }
                waiters.append(continuation)
                return false
            }
            if resumesNow {
                continuation.resume()
            }
        }
    }

    /// 鳴るか、seconds たつまで待つ（たったら自分で鳴らす。上限の安全網）
    func wait(upTo seconds: TimeInterval) async {
        let timer = Task {
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            self.fire()
        }
        await wait()
        timer.cancel()
    }
}

/// 許可を求めたときの処理の中で並べた、復帰の確かめ直しの Task を覚える（求める操作が返った後に、その終わりを待つため）
private final class SkyAlbumCoordinatorTaskBox: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: Task<Void, Never>?

    func set(_ task: Task<Void, Never>) {
        lock.withLock { stored = task }
    }

    var task: Task<Void, Never>? {
        lock.withLock { stored }
    }
}

/// スキャンの流れの最後の段階を覚える
private final class SkyAlbumCoordinatorPhaseBox: @unchecked Sendable {
    private let lock = NSLock()
    private var last: SkyScanPhase?
    private var closed = false

    func record(_ phase: SkyScanPhase) {
        lock.withLock { last = phase }
    }

    func close() {
        lock.withLock { closed = true }
    }

    /// 流れが閉じていれば最後の段階、閉じていなければ nil
    var endPhase: SkyScanPhase? {
        lock.withLock { closed ? last : nil }
    }
}

// MARK: - 場面の型

/// 場面の 1 手
enum SkyAlbumCoordinatorStep: Equatable {
    /// 読み直す（reloadState）
    case reload
    /// ON・OFF にする（setEnabled）
    case setEnabled(Bool)
    /// スキャンを走らせ、1 枚目の取り出しの前の処理の中で OFF にする（取り出しは OFF が返るまで待つ）。
    /// failsSave なら、OFF の間だけ保存を saveFailed で失敗させる（OFF が返ったら外す＝スキャンが止めるときの保存は通る）
    case offDuringScan(failsSave: Bool)
    /// ON の保存（1 回目の commit）を待たせている間に OFF を呼び、OFF が終わるか上限がたったら放す
    case offWhileOnSaveHeld
    /// 復帰の処理を呼び、返った確かめ直しの Task の終わりを待つ（タスク14.2）
    case becameActive
    /// 説明の「続ける」を呼ぶ（タスク14.2）
    case requestPermission
    /// 「続ける」の求めが返る前に復帰する（タスク14.2）。許可を求めたときの処理（許可の状態を変えた後）の中で復帰の処理を呼び、
    /// その確かめ直しが終わるか上限がたったら放す。求める操作が返った後に、確かめ直しの終わりも待つ
    case becameActiveDuringRequest
    /// 利用者が設定アプリで許可の状態を変えた（偽物の写真ライブラリの許可を変える・タスク14.2）
    case setAuthorization(SkyLibraryAuthorization)
    /// 係を作り直す（アプリが終了させられ、起動し直したことを表す。記録・写真ライブラリ・計測の記録はそのまま・タスク14.2）
    case relaunch
}

/// 場面の後の記録の様子
///
/// 状態の行は、最後の値でなく書いた並びでも見る（同じ値を書き直しても、ここで分かるようにするため）
struct SkyAlbumCoordinatorRecordTrace: Equatable {
    /// 反映した commit の状態の並び（来た順。状態を渡さなかった commit は nil。投げた commit は入らない）
    let writtenStates: [SkyAlbumStoreState?]
    /// commit を試みた回数（投げたものも数える）
    let commitAttempts: Int
    /// 場面の後の状態の行（読めなければ nil）
    let state: SkyAlbumStoreState?
    /// 場面の後の写真の記録（識別子の順。読めなければ nil）
    let records: [SkyPhotoRecord]?
    /// 場面の後に置き場があるか（タスク14.2。読む・書くと置き場ができるので、係が置き場を開いたかがここで分かる）
    let storeExists: Bool

    /// 偽物の記録から写し取る
    ///
    /// 置き場があるかは、状態と記録を読む前に写し取る（このテストが読むと置き場ができるため）。
    /// 場面の後の状態と記録は、場面で決めたエラーを外してから読む（場面は終わっているので、外しても結果は変わらない）
    static func of(_ store: FakeSkyRecordStore) async -> SkyAlbumCoordinatorRecordTrace {
        let commits = store.commits
        let attempts = store.commitAttempts
        let exists = await store.storeExists()
        store.errors = FakeSkyRecordStore.Errors()
        let state = try? await store.loadState()
        let records = try? await store.records(.all)
        return SkyAlbumCoordinatorRecordTrace(
            writtenStates: commits.map(\.state), commitAttempts: attempts, state: state, records: records, storeExists: exists
        )
    }
}

/// 場面ごとに見る項目（破れの文に出す名前）
enum SkyAlbumCoordinatorItem: String, CaseIterable {
    case state = "状態"
    case record = "記録"
    case calls = "呼び出し"
    case events = "計測"
    case scan = "スキャン"
}

/// 場面の期待
struct SkyAlbumCoordinatorExpectation {
    let state: SkyAlbumFeatureState
    let record: SkyAlbumCoordinatorRecordTrace
    let calls: [FakeSkyLibraryCall]
    let events: [SkyAlbumEvent]
    /// スキャンの最後の段階（スキャンを走らせた場面だけ。ほかは nil で、項目を見ない）
    let scanEnd: SkyScanPhase?
}

/// 台本の 1 場面
struct SkyAlbumCoordinatorScene {
    /// 場面の番号（E1 など。陽性対照が赤のマスを書くときに使う）
    let code: String
    /// 場面の短い説明
    let title: String
    /// 全写真（読み書き）の許可のはじめの状態
    let authorization: SkyLibraryAuthorization
    /// はじめの状態の行
    let storeState: SkyAlbumStoreState
    /// はじめの写真の記録
    let records: [SkyPhotoRecord]
    /// 偽物の記録に決めておくエラー
    let errors: FakeSkyRecordStore.Errors
    /// はじめに置き場があるか（nil なら、状態の行が初期値でないか記録があれば「ある」・タスク14.2）
    var storeExists: Bool?
    /// 許可を求めたときの答え（まだ決めていないときだけ使う・タスク14.2）
    var requestResult: SkyLibraryAuthorization = .authorized
    /// 係に流す手（順に）
    let steps: [SkyAlbumCoordinatorStep]
    let expected: SkyAlbumCoordinatorExpectation

    /// 破れの文に出す名前
    var label: String {
        "\(code) \(title)"
    }

    /// スキャンを走らせる場面か
    var runsScan: Bool {
        steps.contains { step in
            if case .offDuringScan = step { return true }
            return false
        }
    }
}

/// 場面を流した結果
struct SkyAlbumCoordinatorOutcome {
    let state: SkyAlbumFeatureState
    let record: SkyAlbumCoordinatorRecordTrace
    let calls: [FakeSkyLibraryCall]
    let events: [SkyAlbumEvent]
    let scanEnd: SkyScanPhase?
}

// MARK: - 台本

/// 係の台本（場面の表と流し手）
enum SkyAlbumCoordinatorScript {
    /// 本物の係（SkyAlbumCoordinator）を組む
    static let real: SkyAlbumCoordinatorFactory = { parts in
        SkyAlbumCoordinator(
            permission: parts.permission, store: parts.store, scanner: parts.scanner, reader: parts.reader,
            history: parts.history, configuration: parts.configuration, conditions: parts.conditions, exit: parts.exit,
            notificationCenter: parts.notificationCenter, uptime: parts.uptime, now: parts.now, logEvent: parts.logEvent,
            recordError: parts.recordError
        )
    }

    /// スキャンの範囲（偽物のライブラリは範囲を呼び出しに残すだけで絞らない。タスク14.3）
    static let scope = SkyScanScope(
        includesLivePhotos: true, excludesScreenshots: true, createdOnOrAfter: nil, maximumCount: nil,
        includesHiddenPhotos: false, includesComputerSyncedPhotos: false, includesNonRepresentativeBurstPhotos: false
    )

    /// 設定の値（決めた値のまま、範囲だけを上の見本にしたもの・タスク21.3）
    static let configuration: SkyAlbumConfiguration = {
        var configuration = SkyAlbumConfiguration.decided(runsIOS17OrLater: true)
        configuration.scanScope = scope
        return configuration
    }()

    /// 部品の束を作る（知らせの係は場面ごとに新しく作り、時計は呼ぶたびに 0.2 秒進む・タスク14.3）。
    /// 出口は、同じ偽物の写真ライブラリと記録・決まった名前・止まった時刻の時計で組む（タスク14.4）
    static func parts(
        library: FakeSkyLibrary,
        store: FakeSkyRecordStore,
        scanner: SkyPhotoScanner,
        conditions: FakeSkyDeviceConditions,
        notificationCenter: NotificationCenter,
        log: SkyAlbumCoordinatorEventLog
    ) -> SkyAlbumCoordinatorParts {
        let ticks = SkyAlbumCoordinatorTicker()
        // 止まった時刻の時計。@Sendable の中では値を写して使う
        let stoppedNow = openClock
        let exit = PhotosAlbumExit(albums: library, reader: library, store: store, title: albumTitle, now: { stoppedNow })
        return SkyAlbumCoordinatorParts(
            permission: library, store: store, scanner: scanner, reader: library, history: library, configuration: configuration,
            conditions: conditions, exit: exit, notificationCenter: notificationCenter,
            uptime: { ticks.next() }, now: { stoppedNow }, logEvent: { log.append($0) },
            recordError: { log.appendLine($0, count: $1) }
        )
    }

    /// スキャンが記録を書き換える時刻（止まった時計。見本の記録の時刻 0 秒と違える）
    static let clock = SkyFixture.date(1000)

    /// 係と出口が記録を書き換える時刻（止まった時計・タスク14.4。スキャンの時刻 1000 秒・見本の時刻 0 秒と違える）
    static let openClock = SkyFixture.date(2000)

    /// 専用アルバムの決まった名前（設定の albumTitle・要件8.2。出口をこの名前で組む・タスク14.4）
    static let albumTitle = SkyAlbumConfiguration.decided(runsIOS17OrLater: true).albumTitle

    /// スキャンの対象（偽物のライブラリにあるのはこの 2 枚だけ。新しい順）
    static let scanPhotos = [SkyFixture.photo(1), SkyFixture.photo(2)]

    /// スキャンの進め方（1 枚ずつ・最後にまとめて保存・縮小版を許さない）
    static let policy = SkyScanPolicy(maxConcurrent: 1, commitEvery: 100, acceptsDegraded: false)

    /// 待ち合わせの上限（ON の保存が待ちに入るまで・OFF が終わるまで）。本物は E15 で OFF が終わるのを毎回この秒数だけ待つ
    static let waitSeconds: TimeInterval = 1

    /// スキャンの流れが閉じるのを待つ上限（壊した作りが流れを閉じ忘れても止まらないため）
    static let streamTimeoutSeconds: TimeInterval = 20

    // MARK: 見本の値

    /// 記録が無い端末の状態の行に、ON だけを立てたもの（基準はまだ無い）
    static let enabledInitial = SkyAlbumStoreState(
        settings: SkyAlbumSettings(isEnabled: true, isAutoAddEnabled: false),
        albumID: nil, changeToken: nil, pendingSelfWrites: [], initialScanCompleted: false
    )

    /// 記録が無い端末の状態の行に、ON と基準（最後に読んだ許可の状態）を立てたもの（タスク14.2）
    static func on(_ lastSeen: SkyLibraryAuthorization?) -> SkyAlbumStoreState {
        var state = enabledInitial
        state.lastSeenAuthorization = lastSeen
        return state
    }

    /// 記録が無い端末の状態の行（OFF）に、基準だけを立てたもの（タスク14.2。ON の後に OFF にした形）
    static func off(_ lastSeen: SkyLibraryAuthorization?) -> SkyAlbumStoreState {
        var state = SkyAlbumStoreState.initial
        state.lastSeenAuthorization = lastSeen
        return state
    }

    /// 初回スキャン済みで、アルバムの ID・変更履歴の印・書き込みの窓・自動追加の設定がそろった状態の行
    /// - Parameter lastSeen: 基準（最後に読んだ許可の状態・タスク14.2）。既定は無し
    static func full(enabled: Bool, lastSeen: SkyLibraryAuthorization? = nil) -> SkyAlbumStoreState {
        SkyAlbumStoreState(
            settings: SkyAlbumSettings(isEnabled: enabled, isAutoAddEnabled: true),
            albumID: SkyFixture.album(1),
            changeToken: SkyChangeToken(archived: Data("t1".utf8)),
            pendingSelfWrites: [
                SkySelfWriteWindow(
                    before: SkyChangeToken(archived: Data("t1".utf8)),
                    after: SkyChangeToken(archived: Data("t2".utf8)),
                    ids: [SkyFixture.photo(5)]
                ),
            ],
            initialScanCompleted: true,
            lastSeenAuthorization: lastSeen
        )
    }

    /// 初回スキャン済みの端末の写真の記録（p05〜p10。スキャンの対象 p01・p02 とは重ならない）
    static let fullRecords: [SkyPhotoRecord] = [
        SkyFixture.record(5, SkyFixture.judged(.sky), membership: .added(automatically: false), reviewChoice: .adopted),
        SkyFixture.record(6, SkyFixture.judged(.hold)),
        SkyFixture.record(7, SkyFixture.judged(.nonSky)),
        SkyFixture.record(8, SkyFixture.judged(.sky, highConfidence: true), membership: .added(automatically: true)),
        SkyFixture.record(9, SkyFixture.judged(.sky), membership: .excluded, reviewChoice: .dropped),
        SkyFixture.record(10, .pending(.iCloudOnly)),
    ]

    /// fullRecords の件数（手で数えた値）：空は p05・p08・p09、保留は p06、非該当は p07、確認待ちは p06 だけ、
    /// 追加済みは p05・p08（自動は p08）、除外は p09、未処理は p10（端末に無い）
    static let fullCounts = SkyRecordCounts(
        sky: 3, hold: 1, nonSky: 1, awaitingReview: 1, added: 2, autoAdded: 1, excluded: 1, pending: [.iCloudOnly: 1]
    )

    /// スキャンが「途中で止まった」で書く p01 の記録（関係なし・未決・印なし・止まった時計の時刻）
    static let interruptedP01 = SkyFixture.record(1, .pending(.interrupted), updatedAt: clock)

    /// p01 の判定用の画像の取り出しの呼び出し
    static let fetchP01 = FakeSkyLibraryCall.classificationImage(SkyFixture.photo(1), longSide: 768, acceptsDegraded: false)

    /// 記録の様子の期待を作る
    /// - Parameter exists: 場面の後に置き場があるか（既定はある。読む・書く場面は、どれも置き場ができる）
    static func trace(
        _ writtenStates: [SkyAlbumStoreState?], attempts: Int, state: SkyAlbumStoreState, records: [SkyPhotoRecord],
        exists: Bool = true
    ) -> SkyAlbumCoordinatorRecordTrace {
        SkyAlbumCoordinatorRecordTrace(
            writtenStates: writtenStates, commitAttempts: attempts, state: state, records: records, storeExists: exists
        )
    }

    /// 偽物の記録のエラーを作る
    static func errors(
        loadState: SkyAlbumError? = nil, commit: SkyAlbumError? = nil, counts: SkyAlbumError? = nil
    ) -> FakeSkyRecordStore.Errors {
        var errors = FakeSkyRecordStore.Errors()
        errors.loadState = loadState
        errors.commit = commit
        errors.counts = counts
        return errors
    }

    // MARK: 場面

    /// 読み直しの場面（E1）
    static let reloadScenes: [SkyAlbumCoordinatorScene] = [
        // E1 記録が無い端末で読む：状態の行は初期値（OFF）なので off。何も書かず、許可を求めず、計測も送らない（要件3.2）
        SkyAlbumCoordinatorScene(
            code: "E1", title: "記録が無い端末で読む",
            authorization: .authorized, storeState: .initial, records: [], errors: errors(),
            steps: [.reload],
            expected: SkyAlbumCoordinatorExpectation(
                state: .off, record: trace([], attempts: 0, state: .initial, records: []),
                calls: [], events: [], scanEnd: nil
            )
        ),
    ]

    /// OFF から ON にする場面（E2〜E7）。ON の保存では、今の許可の状態を基準として一緒に書く（タスク14.2）
    static let enableScenes: [SkyAlbumCoordinatorScene] = [
        // E2 未決定：ON と基準（未決定）を書き、計測を送る。許可は求めない（要件3.5・4.4）
        SkyAlbumCoordinatorScene(
            code: "E2", title: "OFF から ON・未決定",
            authorization: .notDetermined, storeState: .initial, records: [], errors: errors(),
            steps: [.setEnabled(true)],
            expected: SkyAlbumCoordinatorExpectation(
                state: .needsPermission(.notDetermined),
                record: trace([on(.notDetermined)], attempts: 1, state: on(.notDetermined), records: []),
                calls: [], events: [.enabledChanged(enabled: true)], scanEnd: nil
            )
        ),
        // E3 全写真・初回スキャンの前：初回スキャンの案内（要件10.14）
        SkyAlbumCoordinatorScene(
            code: "E3", title: "OFF から ON・全写真・初回スキャンの前",
            authorization: .authorized, storeState: .initial, records: [], errors: errors(),
            steps: [.setEnabled(true)],
            expected: SkyAlbumCoordinatorExpectation(
                state: .readyForInitialScan,
                record: trace([on(.authorized)], attempts: 1, state: on(.authorized), records: []),
                calls: [], events: [.enabledChanged(enabled: true)], scanEnd: nil
            )
        ),
        // E4 全写真・初回スキャン済み：件数を出す。状態の行は isEnabled と基準だけが変わり、ほかはそのまま（要件3.7 の戻り）
        SkyAlbumCoordinatorScene(
            code: "E4", title: "OFF から ON・全写真・初回スキャン済み",
            authorization: .authorized, storeState: full(enabled: false), records: fullRecords, errors: errors(),
            steps: [.setEnabled(true)],
            expected: SkyAlbumCoordinatorExpectation(
                state: .idle(fullCounts),
                record: trace(
                    [full(enabled: true, lastSeen: .authorized)], attempts: 1,
                    state: full(enabled: true, lastSeen: .authorized), records: fullRecords
                ),
                calls: [], events: [.enabledChanged(enabled: true)], scanEnd: nil
            )
        ),
        // E5 限定：使えない理由を出す。許可は求めない
        SkyAlbumCoordinatorScene(
            code: "E5", title: "OFF から ON・限定",
            authorization: .limited, storeState: .initial, records: [], errors: errors(),
            steps: [.setEnabled(true)],
            expected: SkyAlbumCoordinatorExpectation(
                state: .needsPermission(.limited),
                record: trace([on(.limited)], attempts: 1, state: on(.limited), records: []),
                calls: [], events: [.enabledChanged(enabled: true)], scanEnd: nil
            )
        ),
        // E6 拒否：使えないことを出す。許可は求めない
        SkyAlbumCoordinatorScene(
            code: "E6", title: "OFF から ON・拒否",
            authorization: .denied, storeState: .initial, records: [], errors: errors(),
            steps: [.setEnabled(true)],
            expected: SkyAlbumCoordinatorExpectation(
                state: .needsPermission(.denied),
                record: trace([on(.denied)], attempts: 1, state: on(.denied), records: []),
                calls: [], events: [.enabledChanged(enabled: true)], scanEnd: nil
            )
        ),
        // E7 制限：端末の設定で制限されていると出す。許可は求めない（要件4.10）
        SkyAlbumCoordinatorScene(
            code: "E7", title: "OFF から ON・制限",
            authorization: .restricted, storeState: .initial, records: [], errors: errors(),
            steps: [.setEnabled(true)],
            expected: SkyAlbumCoordinatorExpectation(
                state: .needsPermission(.restricted),
                record: trace([on(.restricted)], attempts: 1, state: on(.restricted), records: []),
                calls: [], events: [.enabledChanged(enabled: true)], scanEnd: nil
            )
        ),
    ]

    /// ON から OFF にする場面（E8・E9・E16）。どれも先に読み直して、OFF の前の表示を off でない状態にしておく
    static let disableScenes: [SkyAlbumCoordinatorScene] = [
        // E8 記録あり：isEnabled だけを false に書く。写真の記録・アルバムの ID・印・窓・初回スキャン済みはそのまま。
        //   記録の消去もアルバムの口も呼ばない（要件3.7）
        SkyAlbumCoordinatorScene(
            code: "E8", title: "ON から OFF・記録あり",
            authorization: .authorized, storeState: full(enabled: true), records: fullRecords, errors: errors(),
            steps: [.reload, .setEnabled(false)],
            expected: SkyAlbumCoordinatorExpectation(
                state: .off,
                record: trace([full(enabled: false)], attempts: 1, state: full(enabled: false), records: fullRecords),
                calls: [], events: [.enabledChanged(enabled: false)], scanEnd: nil
            )
        ),
        // E9 スキャンが走っている：OFF でスキャンを止める（要件3.6）。p01 の取り出しの前に OFF にするので、
        //   判定中の p01 は「途中で止まった」で書かれ、p02 は始めない。スキャンは stopped(nil) で閉じる。
        //   OFF の状態の commit が先、スキャンの止めるときの commit が後
        SkyAlbumCoordinatorScene(
            code: "E9", title: "ON から OFF・スキャンが走っている",
            authorization: .authorized, storeState: full(enabled: true), records: fullRecords, errors: errors(),
            steps: [.reload, .offDuringScan(failsSave: false)],
            expected: SkyAlbumCoordinatorExpectation(
                state: .off,
                record: trace(
                    [full(enabled: false), nil], attempts: 2, state: full(enabled: false), records: [interruptedP01] + fullRecords
                ),
                calls: [fetchP01], events: [.enabledChanged(enabled: false)], scanEnd: .stopped(nil)
            )
        ),
        // E16 記録が読めない・スキャンが走っている：OFF は書かずに storeUnavailable。スキャンは止める
        //   （止めるのは列に並ぶ前・読めなくても止める）。sky_album_enabled_changed は送らず、
        //   OFF の読めないで sky_album_error（store_unreadable）を 1 回だけ送る（タスク14.5）。
        //   1 回なのは、スキャンを係の外から始めているので係がスキャンの計測を送らず、先の読み直しは受け身の読みで送らないため
        SkyAlbumCoordinatorScene(
            code: "E16", title: "OFF・記録が読めない・スキャンが走っている",
            authorization: .authorized, storeState: full(enabled: true), records: fullRecords,
            errors: errors(loadState: .storeUnreadable),
            steps: [.reload, .offDuringScan(failsSave: false)],
            expected: SkyAlbumCoordinatorExpectation(
                state: .storeUnavailable(.storeUnreadable),
                record: trace([nil], attempts: 1, state: full(enabled: true), records: [interruptedP01] + fullRecords),
                calls: [fetchP01], events: [.error(.storeUnreadable)], scanEnd: .stopped(nil)
            )
        ),
    ]

    /// 同じ値と失敗の場面（E10〜E14）
    static let sameValueAndFailureScenes: [SkyAlbumCoordinatorScene] = [
        // E10 ON のまま ON：書かず、計測も送らない（利用者の決定）。表示は今に合わせる
        SkyAlbumCoordinatorScene(
            code: "E10", title: "ON のまま ON",
            authorization: .authorized, storeState: full(enabled: true), records: fullRecords, errors: errors(),
            steps: [.setEnabled(true)],
            expected: SkyAlbumCoordinatorExpectation(
                state: .idle(fullCounts),
                record: trace([], attempts: 0, state: full(enabled: true), records: fullRecords),
                calls: [], events: [], scanEnd: nil
            )
        ),
        // E11 ON の保存に失敗：記録は OFF のまま。表示は storeUnavailable(保存の失敗)。
        //   sky_album_enabled_changed は送らず、sky_album_error（保存の失敗＝unknown）を送る（タスク14.5）
        SkyAlbumCoordinatorScene(
            code: "E11", title: "ON の保存に失敗",
            authorization: .authorized, storeState: .initial, records: [], errors: errors(commit: .saveFailed),
            steps: [.setEnabled(true)],
            expected: SkyAlbumCoordinatorExpectation(
                state: .storeUnavailable(.saveFailed),
                record: trace([], attempts: 1, state: .initial, records: []),
                calls: [], events: [.error(.unknown)], scanEnd: nil
            )
        ),
        // E12 OFF の保存に失敗・スキャンが走っている：スキャンは止める（保存の成否によらない）。記録は ON のまま。
        //   OFF の保存だけが失敗し、スキャンが止めるときの保存は通る。sky_album_error（unknown）を 1 回送る（タスク14.5）
        SkyAlbumCoordinatorScene(
            code: "E12", title: "OFF の保存に失敗・スキャンが走っている",
            authorization: .authorized, storeState: full(enabled: true), records: fullRecords, errors: errors(),
            steps: [.reload, .offDuringScan(failsSave: true)],
            expected: SkyAlbumCoordinatorExpectation(
                state: .storeUnavailable(.saveFailed),
                record: trace([nil], attempts: 2, state: full(enabled: true), records: [interruptedP01] + fullRecords),
                calls: [fetchP01], events: [.error(.unknown)], scanEnd: .stopped(nil)
            )
        ),
        // E13 記録が読めない端末で ON：読めない記録を初期値として上書きしない（P9）。書かず、
        //   sky_album_enabled_changed は送らず、sky_album_error（store_unreadable）を送る（タスク14.5）
        SkyAlbumCoordinatorScene(
            code: "E13", title: "記録が読めない端末で ON",
            authorization: .authorized, storeState: .initial, records: [], errors: errors(loadState: .storeUnreadable),
            steps: [.setEnabled(true)],
            expected: SkyAlbumCoordinatorExpectation(
                state: .storeUnavailable(.storeUnreadable),
                record: trace([], attempts: 0, state: .initial, records: []),
                calls: [], events: [.error(.storeUnreadable)], scanEnd: nil
            )
        ),
        // E14 初回スキャン済みで件数が読めない：ON は書けたので計測を送り、表示は storeUnavailable
        SkyAlbumCoordinatorScene(
            code: "E14", title: "ON・初回スキャン済みで件数が読めない",
            authorization: .authorized, storeState: full(enabled: false), records: fullRecords,
            errors: errors(counts: .storeUnreadable),
            steps: [.setEnabled(true)],
            expected: SkyAlbumCoordinatorExpectation(
                state: .storeUnavailable(.storeUnreadable),
                record: trace(
                    [full(enabled: true, lastSeen: .authorized)], attempts: 1,
                    state: full(enabled: true, lastSeen: .authorized), records: fullRecords
                ),
                calls: [], events: [.enabledChanged(enabled: true)], scanEnd: nil
            )
        ),
    ]

    /// 操作の順の場面（E15）
    static let orderScenes: [SkyAlbumCoordinatorScene] = [
        // E15 ON の保存を待たせている間に OFF：操作は呼ばれた順に 1 つずつ流れるので、最後は OFF。
        //   ON（基準つき）と OFF の両方を書き、計測は [ON, OFF] の順。OFF は基準に触れないので、最後の行に基準が残る
        SkyAlbumCoordinatorScene(
            code: "E15", title: "ON の保存を待たせている間に OFF",
            authorization: .authorized, storeState: .initial, records: [], errors: errors(),
            steps: [.offWhileOnSaveHeld],
            expected: SkyAlbumCoordinatorExpectation(
                state: .off,
                record: trace([on(.authorized), off(.authorized)], attempts: 2, state: off(.authorized), records: []),
                calls: [], events: [.enabledChanged(enabled: true), .enabledChanged(enabled: false)], scanEnd: nil
            )
        ),
    ]

    /// 復帰の場面（A1〜A10・タスク14.2）。復帰の処理が返した Task の終わりを待つ（読み直しの口で待たない）
    static let becameActiveScenes: [SkyAlbumCoordinatorScene] = [
        // A1 置き場が無い端末で復帰：置き場を開かず off。何も書かず、送らない（利用者の決定）
        SkyAlbumCoordinatorScene(
            code: "A1", title: "置き場が無い端末で復帰",
            authorization: .authorized, storeState: .initial, records: [], errors: errors(),
            steps: [.becameActive],
            expected: SkyAlbumCoordinatorExpectation(
                state: .off, record: trace([], attempts: 0, state: .initial, records: [], exists: false),
                calls: [], events: [], scanEnd: nil
            )
        ),
        // A2 ON・基準なし：基準を今の値に書くだけで送らない（Claudeが決めた）
        SkyAlbumCoordinatorScene(
            code: "A2", title: "ON・基準なし・全写真で復帰",
            authorization: .authorized, storeState: on(nil), records: [], errors: errors(),
            steps: [.becameActive],
            expected: SkyAlbumCoordinatorExpectation(
                state: .readyForInitialScan,
                record: trace([on(.authorized)], attempts: 1, state: on(.authorized), records: []),
                calls: [], events: [], scanEnd: nil
            )
        ),
        // A3 ON・基準は限定・今は全写真（前の起動で限定を読み、設定アプリで全写真に変えて起動し直した形）：
        //   基準を書き、requested=false で送る。表示は readyForInitialScan に変わる。許可は求めない（要件4.4・4.11）
        SkyAlbumCoordinatorScene(
            code: "A3", title: "ON・基準は限定・今は全写真で復帰",
            authorization: .authorized, storeState: on(.limited), records: [], errors: errors(),
            steps: [.becameActive],
            expected: SkyAlbumCoordinatorExpectation(
                state: .readyForInitialScan,
                record: trace([on(.authorized)], attempts: 1, state: on(.authorized), records: []),
                calls: [], events: [.permissionResult(status: .authorized, requested: false)], scanEnd: nil
            )
        ),
        // A4 ON・基準と今が同じ：書かず、送らない
        SkyAlbumCoordinatorScene(
            code: "A4", title: "ON・基準と今が同じ全写真で復帰",
            authorization: .authorized, storeState: on(.authorized), records: [], errors: errors(),
            steps: [.becameActive],
            expected: SkyAlbumCoordinatorExpectation(
                state: .readyForInitialScan,
                record: trace([], attempts: 0, state: on(.authorized), records: []),
                calls: [], events: [], scanEnd: nil
            )
        ),
        // A5 ON・基準は全写真・今は拒否：基準を書き、送る。表示は needsPermission(拒否)
        SkyAlbumCoordinatorScene(
            code: "A5", title: "ON・基準は全写真・今は拒否で復帰",
            authorization: .denied, storeState: on(.authorized), records: [], errors: errors(),
            steps: [.becameActive],
            expected: SkyAlbumCoordinatorExpectation(
                state: .needsPermission(.denied),
                record: trace([on(.denied)], attempts: 1, state: on(.denied), records: []),
                calls: [], events: [.permissionResult(status: .denied, requested: false)], scanEnd: nil
            )
        ),
        // A6 OFF・基準は限定・今は全写真：OFF の間は比べず・書かず・送らない（利用者の決定）
        SkyAlbumCoordinatorScene(
            code: "A6", title: "OFF・基準は限定・今は全写真で復帰",
            authorization: .authorized, storeState: off(.limited), records: [], errors: errors(),
            steps: [.becameActive],
            expected: SkyAlbumCoordinatorExpectation(
                state: .off, record: trace([], attempts: 0, state: off(.limited), records: []),
                calls: [], events: [], scanEnd: nil
            )
        ),
        // A7 記録が読めない端末で復帰：比べず・書かず・送らない（P9）。表示は storeUnavailable
        SkyAlbumCoordinatorScene(
            code: "A7", title: "記録が読めない端末で復帰",
            authorization: .authorized, storeState: on(.limited), records: [], errors: errors(loadState: .storeUnreadable),
            steps: [.becameActive],
            expected: SkyAlbumCoordinatorExpectation(
                state: .storeUnavailable(.storeUnreadable),
                record: trace([], attempts: 0, state: on(.limited), records: []),
                calls: [], events: [], scanEnd: nil
            )
        ),
        // A8 基準の保存に失敗：送らない。表示は今の許可に合わせる（storeUnavailable にしない・Claudeが決めた）。基準は限定のまま
        SkyAlbumCoordinatorScene(
            code: "A8", title: "基準の保存に失敗",
            authorization: .authorized, storeState: on(.limited), records: [], errors: errors(commit: .saveFailed),
            steps: [.becameActive],
            expected: SkyAlbumCoordinatorExpectation(
                state: .readyForInitialScan,
                record: trace([], attempts: 1, state: on(.limited), records: []),
                calls: [], events: [], scanEnd: nil
            )
        ),
        // A9 ON・未決定で復帰：許可を求めない（要件4.4・タスクの指定）。基準も未決定なので書かず、送らない
        SkyAlbumCoordinatorScene(
            code: "A9", title: "ON・未決定で復帰",
            authorization: .notDetermined, storeState: on(.notDetermined), records: [], errors: errors(),
            steps: [.becameActive],
            expected: SkyAlbumCoordinatorExpectation(
                state: .needsPermission(.notDetermined),
                record: trace([], attempts: 0, state: on(.notDetermined), records: []),
                calls: [], events: [], scanEnd: nil
            )
        ),
        // A10 主な流れ：限定で ON → 設定アプリで全写真に変える → アプリが終了させられて起動し直す → 復帰。
        //   ON の保存で書いた基準（限定）と比べて、requested=false で送る（起動をまたいで比べる・利用者の決定）
        SkyAlbumCoordinatorScene(
            code: "A10", title: "限定で ON・全写真に変えて起動し直す",
            authorization: .limited, storeState: .initial, records: [], errors: errors(),
            steps: [.setEnabled(true), .setAuthorization(.authorized), .relaunch, .becameActive],
            expected: SkyAlbumCoordinatorExpectation(
                state: .readyForInitialScan,
                record: trace([on(.limited), on(.authorized)], attempts: 2, state: on(.authorized), records: []),
                calls: [],
                events: [.enabledChanged(enabled: true), .permissionResult(status: .authorized, requested: false)],
                scanEnd: nil
            )
        ),
    ]

    /// 「続ける」の場面（Q1〜Q8・タスク14.2）。ON の場面の基準は、ON の保存で書かれる未決定から始める
    static let requestScenes: [SkyAlbumCoordinatorScene] = [
        // Q1 ON・未決定で「続ける」→ 全写真：1 回求め、基準を全写真に書き、requested=true で送る（要件4.2・4.3）
        SkyAlbumCoordinatorScene(
            code: "Q1", title: "ON・未決定で続ける・全写真",
            authorization: .notDetermined, storeState: on(.notDetermined), records: [], errors: errors(),
            steps: [.requestPermission],
            expected: SkyAlbumCoordinatorExpectation(
                state: .readyForInitialScan,
                record: trace([on(.authorized)], attempts: 1, state: on(.authorized), records: []),
                calls: [.requestFullAccess], events: [.permissionResult(status: .authorized, requested: true)], scanEnd: nil
            )
        ),
        // Q2 ON・未決定で「続ける」→ 限定：限定を書き、送る。表示は needsPermission(限定)
        SkyAlbumCoordinatorScene(
            code: "Q2", title: "ON・未決定で続ける・限定",
            authorization: .notDetermined, storeState: on(.notDetermined), records: [], errors: errors(),
            requestResult: .limited,
            steps: [.requestPermission],
            expected: SkyAlbumCoordinatorExpectation(
                state: .needsPermission(.limited),
                record: trace([on(.limited)], attempts: 1, state: on(.limited), records: []),
                calls: [.requestFullAccess], events: [.permissionResult(status: .limited, requested: true)], scanEnd: nil
            )
        ),
        // Q3 「続ける」の求めが返る前に復帰：復帰は求める操作の後に流れ、同じ変化を 2 回送らない
        //   （計測は requested=true の 1 つだけ・Claudeが決めた）
        SkyAlbumCoordinatorScene(
            code: "Q3", title: "続けるの求めが返る前に復帰",
            authorization: .notDetermined, storeState: on(.notDetermined), records: [], errors: errors(),
            steps: [.becameActiveDuringRequest],
            expected: SkyAlbumCoordinatorExpectation(
                state: .readyForInitialScan,
                record: trace([on(.authorized)], attempts: 1, state: on(.authorized), records: []),
                calls: [.requestFullAccess], events: [.permissionResult(status: .authorized, requested: true)], scanEnd: nil
            )
        ),
        // Q4 OFF で「続ける」：求めない・書かない・送らない
        SkyAlbumCoordinatorScene(
            code: "Q4", title: "OFF で続ける",
            authorization: .notDetermined, storeState: .initial, records: [], errors: errors(),
            steps: [.requestPermission],
            expected: SkyAlbumCoordinatorExpectation(
                state: .off, record: trace([], attempts: 0, state: .initial, records: []),
                calls: [], events: [], scanEnd: nil
            )
        ),
        // Q5 ON・限定で「続ける」：決めた後は求めない（要件4.6 は設定アプリへ案内する。画面はタスク15.2）
        SkyAlbumCoordinatorScene(
            code: "Q5", title: "ON・限定で続ける",
            authorization: .limited, storeState: on(.limited), records: [], errors: errors(),
            steps: [.requestPermission],
            expected: SkyAlbumCoordinatorExpectation(
                state: .needsPermission(.limited), record: trace([], attempts: 0, state: on(.limited), records: []),
                calls: [], events: [], scanEnd: nil
            )
        ),
        // Q6 記録が読めない端末で「続ける」：求めない（P9）。表示は storeUnavailable
        SkyAlbumCoordinatorScene(
            code: "Q6", title: "記録が読めない端末で続ける",
            authorization: .notDetermined, storeState: on(.notDetermined), records: [],
            errors: errors(loadState: .storeUnreadable),
            steps: [.requestPermission],
            expected: SkyAlbumCoordinatorExpectation(
                state: .storeUnavailable(.storeUnreadable),
                record: trace([], attempts: 0, state: on(.notDetermined), records: []),
                calls: [], events: [], scanEnd: nil
            )
        ),
        // Q7 Q1 の後に係を作り直して復帰：基準はもう全写真なので、追加で送らない
        SkyAlbumCoordinatorScene(
            code: "Q7", title: "続けるの後に起動し直して復帰",
            authorization: .notDetermined, storeState: on(.notDetermined), records: [], errors: errors(),
            steps: [.requestPermission, .relaunch, .becameActive],
            expected: SkyAlbumCoordinatorExpectation(
                state: .readyForInitialScan,
                record: trace([on(.authorized)], attempts: 1, state: on(.authorized), records: []),
                calls: [.requestFullAccess], events: [.permissionResult(status: .authorized, requested: true)], scanEnd: nil
            )
        ),
        // Q8 ON・制限で「続ける」：求めない（要件4.10）
        SkyAlbumCoordinatorScene(
            code: "Q8", title: "ON・制限で続ける",
            authorization: .restricted, storeState: on(.restricted), records: [], errors: errors(),
            steps: [.requestPermission],
            expected: SkyAlbumCoordinatorExpectation(
                state: .needsPermission(.restricted), record: trace([], attempts: 0, state: on(.restricted), records: []),
                calls: [], events: [], scanEnd: nil
            )
        ),
    ]

    /// タスク14.1 の場面（E1〜E16・番号の順）
    static var taskOneScenes: [SkyAlbumCoordinatorScene] {
        let scenes = reloadScenes + enableScenes + disableScenes + sameValueAndFailureScenes + orderScenes
        return scenes.sorted { order($0.code) < order($1.code) }
    }

    /// 全部の場面（E・A・Q の順に、番号の順）
    static var allScenes: [SkyAlbumCoordinatorScene] {
        let scenes = taskOneScenes + becameActiveScenes + requestScenes
        return scenes.sorted { order($0.code) < order($1.code) }
    }

    /// 場面の並びの鍵（頭の文字〔E・A・Q の順〕と、番号の数の部分。E16 → (0, 16)）
    private static func order(_ code: String) -> (Int, Int) {
        let group = ["E", "A", "Q"].firstIndex(of: String(code.prefix(1))) ?? 3
        return (group, Int(code.dropFirst()) ?? 0)
    }

    // MARK: 流し手

    /// 場面を順に係へ流し、期待と違った項目の破れを、場面の順・項目の順に返す（空なら守れている）
    @MainActor
    static func problems(_ scenes: [SkyAlbumCoordinatorScene], _ make: SkyAlbumCoordinatorFactory) async -> [String] {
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
            if scene.runsScan, outcome.scanEnd != expected.scanEnd {
                found.append(line(scene, .scan))
            }
        }
        return found
    }

    /// 破れの文
    static func line(_ scene: SkyAlbumCoordinatorScene, _ item: SkyAlbumCoordinatorItem) -> String {
        "\(scene.label)・\(item.rawValue)：期待と違う"
    }

    /// 1 つの場面を組んで流す
    @MainActor
    private static func run(_ scene: SkyAlbumCoordinatorScene, _ make: SkyAlbumCoordinatorFactory) async -> SkyAlbumCoordinatorOutcome {
        let library = FakeSkyLibrary(photos: scanPhotos, authorization: scene.authorization)
        library.requestResult = scene.requestResult
        let store = FakeSkyRecordStore(records: scene.records, state: scene.storeState, storeExists: scene.storeExists)
        store.errors = scene.errors
        let classifier = FakeSkyClassifier(library: library)
        classifier.fallback = SkyClassification(verdict: .sky, isHighConfidence: false)
        // 止まった時計（スキャンが書き換える時刻）。@Sendable の中では値を写して使う
        let stoppedClock = clock
        let scanner = SkyPhotoScanner(
            reader: library, classifier: classifier, store: store, conditions: FakeSkyDeviceConditions(),
            policy: policy, now: { stoppedClock }
        )
        let log = SkyAlbumCoordinatorEventLog()
        let bundle = parts(
            library: library, store: store, scanner: scanner, conditions: FakeSkyDeviceConditions(),
            notificationCenter: NotificationCenter(), log: log
        )
        var coordinator = make(bundle)
        var scanEnd: SkyScanPhase?
        for step in scene.steps {
            switch step {
            case .reload:
                await coordinator.reloadState()
            case let .setEnabled(enabled):
                await coordinator.setEnabled(enabled)
            case let .offDuringScan(failsSave):
                scanEnd = await offDuringScan(failsSave: failsSave, coordinator: coordinator, library: library, store: store, scanner: scanner)
            case .offWhileOnSaveHeld:
                await offWhileOnSaveHeld(coordinator: coordinator, store: store)
            case .becameActive:
                await coordinator.handleBecameActive().value
            case .requestPermission:
                await coordinator.requestPermissionFromExplanation()
            case .becameActiveDuringRequest:
                await becameActiveDuringRequest(coordinator: coordinator, library: library)
            case let .setAuthorization(authorization):
                library.authorization = authorization
            case .relaunch:
                // 前の係は手放し、同じ記録・写真ライブラリ・計測の記録で作り直す（前の係は何も覚えていない）
                coordinator = make(bundle)
            }
        }
        return await SkyAlbumCoordinatorOutcome(
            state: coordinator.state,
            record: .of(store),
            calls: library.calls,
            events: log.events,
            scanEnd: scanEnd
        )
    }

    /// スキャンを走らせ、1 枚目の取り出しの前の処理の中で OFF にする。流れが閉じたら最後の段階を返す（閉じなければ nil）
    @MainActor
    private static func offDuringScan(
        failsSave: Bool,
        coordinator: any SkyAlbumCoordinatorUnderTest,
        library: FakeSkyLibrary,
        store: FakeSkyRecordStore,
        scanner: SkyPhotoScanner
    ) async -> SkyScanPhase? {
        library.setImageFetchHook { _, fetchNumber in
            guard fetchNumber == 1 else { return }
            // OFF の保存だけを失敗させる（OFF が返ったら外すので、スキャンが止めるときの保存は通る）
            if failsSave {
                store.errors.commit = .saveFailed
            }
            await coordinator.setEnabled(false)
            if failsSave {
                store.errors.commit = nil
            }
        }
        let stream = await scanner.start(kind: .initial, targets: scanPhotos)
        let box = SkyAlbumCoordinatorPhaseBox()
        let closed = SkyAlbumCoordinatorSignal()
        let reader = Task {
            for await progress in stream {
                box.record(progress.phase)
            }
            box.close()
            closed.fire()
        }
        await closed.wait(upTo: streamTimeoutSeconds)
        let end = box.endPhase
        if end == nil {
            // 閉じなかった流れは手放す（スキャンが止まる）
            reader.cancel()
        }
        library.setImageFetchHook(nil)
        return end
    }

    /// ON の保存（1 回目の commit）を待たせている間に OFF を呼ぶ。OFF が終わるか上限がたったら放し、両方の終わりを待つ
    @MainActor
    private static func offWhileOnSaveHeld(coordinator: any SkyAlbumCoordinatorUnderTest, store: FakeSkyRecordStore) async {
        let reached = SkyAlbumCoordinatorSignal()
        let release = SkyAlbumCoordinatorSignal()
        store.setCommitHook { _, attemptNumber in
            guard attemptNumber == 1 else { return }
            reached.fire()
            await release.wait()
        }
        let enabling = Task { @MainActor in
            await coordinator.setEnabled(true)
        }
        // ON の保存が待ちに入るまで待つ（入らない作りでも止まらないよう、上限つき）
        await reached.wait(upTo: waitSeconds)
        let offFinished = SkyAlbumCoordinatorSignal()
        let disabling = Task { @MainActor in
            await coordinator.setEnabled(false)
            offFinished.fire()
        }
        // OFF が終わるか、上限がたったら放す（本物は OFF が ON を待つので、上限に当たる）
        await offFinished.wait(upTo: waitSeconds)
        release.fire()
        await enabling.value
        await disabling.value
        store.setCommitHook(nil)
    }

    /// 「続ける」を呼び、許可を求めたときの処理（許可の状態を変えた後・答えを返す前）の中で復帰の処理を呼ぶ。
    /// 復帰の確かめ直しが終わるか上限がたったら放し、求める操作と確かめ直しの両方の終わりを待つ
    ///
    /// 本物は確かめ直しが求める操作を列で待つので、毎回上限（1 秒）に当たる。確かめ直しは放すまで何も読まない・書かないので、
    /// 結果は時間によらない。求める操作を列に通さない作りは、確かめ直しが待たずに終わるので、すぐ放される（E15 と同じ形）
    @MainActor
    private static func becameActiveDuringRequest(coordinator: any SkyAlbumCoordinatorUnderTest, library: FakeSkyLibrary) async {
        let box = SkyAlbumCoordinatorTaskBox()
        library.setRequestHook {
            let recheck = await coordinator.handleBecameActive()
            box.set(recheck)
            let finished = SkyAlbumCoordinatorSignal()
            let watcher = Task {
                await recheck.value
                finished.fire()
            }
            await finished.wait(upTo: waitSeconds)
            watcher.cancel()
        }
        await coordinator.requestPermissionFromExplanation()
        await box.task?.value
        library.setRequestHook(nil)
    }
}

// MARK: - 表

/// 決め方の表の入力（状態の行の読みの結果と、許可の状態と、消えたと分かったアルバムの ID〔タスク14.4〕）
struct SkyAlbumStateInput {
    let stored: Result<SkyAlbumStoreState, SkyAlbumError>
    let authorization: SkyLibraryAuthorization
    let missingAlbumID: SkyAlbumID?
}

/// 決め方の表と件数の表（本物と陽性対照で同じ表を流す）
enum SkyAlbumCoordinatorTables {
    private typealias Script = SkyAlbumCoordinatorScript

    /// 初回スキャンの前だが、アルバムの ID はある状態の行（初回スキャン済みの印だけで決めることを見る）
    private static let enabledWithAlbumBeforeInitialScan = SkyAlbumStoreState(
        settings: SkyAlbumSettings(isEnabled: true, isAutoAddEnabled: false),
        albumID: SkyFixture.album(1), changeToken: nil, pendingSelfWrites: [], initialScanCompleted: false
    )

    /// 表の 1 行（消えた ID は既定で無し。タスク14.4 の 4 行だけが渡す）
    private static func row(
        _ label: String, _ stored: Result<SkyAlbumStoreState, SkyAlbumError>, _ authorization: SkyLibraryAuthorization,
        missing: SkyAlbumID? = nil, _ expected: SkyAlbumStateStep
    ) -> SkyRuleRow<SkyAlbumStateInput, SkyAlbumStateStep> {
        SkyRuleRow(
            label: label,
            input: SkyAlbumStateInput(stored: stored, authorization: authorization, missingAlbumID: missing),
            expected: expected
        )
    }

    /// 決め方の表（設計の「許可の状態と本機能の表示」の表）
    static let stateRows: [SkyRuleRow<SkyAlbumStateInput, SkyAlbumStateStep>] = [
        row("読めない記録・全写真", .failure(.storeUnreadable), .authorized, .decided(.storeUnavailable(.storeUnreadable))),
        row("開くときの空き容量の不足・未決定", .failure(.storageFull), .notDetermined, .decided(.storeUnavailable(.storageFull))),
        row("OFF・未決定", .success(.initial), .notDetermined, .decided(.off)),
        row("OFF・全写真・初回スキャンの前", .success(.initial), .authorized, .decided(.off)),
        row("OFF・全写真・初回スキャン済み", .success(Script.full(enabled: false)), .authorized, .decided(.off)),
        row("OFF・限定", .success(.initial), .limited, .decided(.off)),
        row("OFF・拒否", .success(.initial), .denied, .decided(.off)),
        row("OFF・制限", .success(.initial), .restricted, .decided(.off)),
        row("ON・未決定", .success(Script.enabledInitial), .notDetermined, .decided(.needsPermission(.notDetermined))),
        row("ON・限定・初回スキャン済み", .success(Script.full(enabled: true)), .limited, .decided(.needsPermission(.limited))),
        row("ON・拒否", .success(Script.enabledInitial), .denied, .decided(.needsPermission(.denied))),
        row("ON・制限", .success(Script.enabledInitial), .restricted, .decided(.needsPermission(.restricted))),
        row("ON・全写真・初回スキャンの前", .success(Script.enabledInitial), .authorized, .decided(.readyForInitialScan)),
        row("ON・全写真・初回スキャンの前でアルバムの ID あり", .success(enabledWithAlbumBeforeInitialScan), .authorized, .decided(.readyForInitialScan)),
        row("ON・全写真・初回スキャン済み", .success(Script.full(enabled: true)), .authorized, .readCounts),
        // タスク14.4：消えたと分かったアルバムの ID（状態の行の ID は a01）
        row("ON・全写真・初回スキャン済み・消えた ID が同じ", .success(Script.full(enabled: true)), .authorized,
            missing: SkyFixture.album(1), .readCountsAlbumMissing),
        row("ON・全写真・初回スキャン済み・消えた ID が違う", .success(Script.full(enabled: true)), .authorized,
            missing: SkyFixture.album(2), .readCounts),
        row("OFF・全写真・初回スキャン済み・消えた ID が同じ", .success(Script.full(enabled: false)), .authorized,
            missing: SkyFixture.album(1), .decided(.off)),
        row("ON・限定・初回スキャン済み・消えた ID が同じ", .success(Script.full(enabled: true)), .limited,
            missing: SkyFixture.album(1), .decided(.needsPermission(.limited))),
    ]

    /// 本物の決め方（表に流す形）
    static let realDecide: (SkyAlbumStateInput) -> SkyAlbumStateStep = { input in
        SkyAlbumStateStep.decide(stored: input.stored, authorization: input.authorization, missingAlbumID: input.missingAlbumID)
    }

    /// 件数の期待を作る（書かない数は 0・未処理の鍵なし）
    static func counts(
        sky: Int = 0, hold: Int = 0, nonSky: Int = 0, awaitingReview: Int = 0,
        added: Int = 0, autoAdded: Int = 0, excluded: Int = 0, pending: [SkyPendingReason: Int] = [:]
    ) -> SkyRecordCounts {
        SkyRecordCounts(
            sky: sky, hold: hold, nonSky: nonSky, awaitingReview: awaitingReview,
            added: added, autoAdded: autoAdded, excluded: excluded, pending: pending
        )
    }

    /// 件数の表（期待は手で数えた値）
    static let countRows: [SkyRuleRow<[SkyPhotoRecord], SkyRecordCounts>] = [
        SkyRuleRow(label: "記録なし", input: [], expected: counts()),
        SkyRuleRow(
            label: "関係なしの空・保留・非該当",
            input: [
                SkyFixture.record(1, SkyFixture.judged(.sky)),
                SkyFixture.record(2, SkyFixture.judged(.hold)),
                SkyFixture.record(3, SkyFixture.judged(.nonSky)),
            ],
            expected: counts(sky: 1, hold: 1, nonSky: 1, awaitingReview: 2)
        ),
        SkyRuleRow(
            label: "手で加えた空",
            input: [SkyFixture.record(1, SkyFixture.judged(.sky), membership: .added(automatically: false))],
            expected: counts(sky: 1, added: 1)
        ),
        SkyRuleRow(
            label: "自動で加えた空",
            input: [SkyFixture.record(1, SkyFixture.judged(.sky, highConfidence: true), membership: .added(automatically: true))],
            expected: counts(sky: 1, added: 1, autoAdded: 1)
        ),
        SkyRuleRow(
            label: "手と自動の追加",
            input: [
                SkyFixture.record(1, SkyFixture.judged(.sky), membership: .added(automatically: false)),
                SkyFixture.record(2, SkyFixture.judged(.hold), membership: .added(automatically: true)),
            ],
            expected: counts(sky: 1, hold: 1, added: 2, autoAdded: 1)
        ),
        SkyRuleRow(
            label: "除外の空と保留",
            input: [
                SkyFixture.record(1, SkyFixture.judged(.sky), membership: .excluded, reviewChoice: .dropped),
                SkyFixture.record(2, SkyFixture.judged(.hold), membership: .excluded),
            ],
            expected: counts(sky: 1, hold: 1, excluded: 2)
        ),
        SkyRuleRow(
            label: "外した空も確認待ち",
            input: [SkyFixture.record(1, SkyFixture.judged(.sky), reviewChoice: .dropped)],
            expected: counts(sky: 1, awaitingReview: 1)
        ),
        SkyRuleRow(
            label: "古い版と判定し直しの印も数える",
            input: [SkyFixture.record(1, SkyFixture.judged(.hold, version: SkyFixture.olderVersion), needsRejudge: true)],
            expected: counts(hold: 1, awaitingReview: 1)
        ),
        SkyRuleRow(
            label: "未処理の理由ごと",
            input: [
                SkyFixture.record(1, .pending(.iCloudOnly)),
                SkyFixture.record(2, .pending(.iCloudOnly)),
                SkyFixture.record(3, .pending(.interrupted)),
            ],
            expected: counts(pending: [.iCloudOnly: 2, .interrupted: 1])
        ),
        SkyRuleRow(
            label: "1 件以上の理由だけを入れる",
            input: [SkyFixture.record(1, .pending(.loadFailed))],
            expected: counts(pending: [.loadFailed: 1])
        ),
        SkyRuleRow(
            label: "未処理で加えた写真",
            input: [SkyFixture.record(1, .pending(.permissionChanged), membership: .added(automatically: true))],
            expected: counts(added: 1, autoAdded: 1, pending: [.permissionChanged: 1])
        ),
        SkyRuleRow(
            label: "除外の非該当",
            input: [SkyFixture.record(1, SkyFixture.judged(.nonSky), membership: .excluded)],
            expected: counts(nonSky: 1, excluded: 1)
        ),
    ]

    /// 本物の数え方（表に流す形。取れない除外は無し）
    static let realTally: ([SkyPhotoRecord]) -> SkyRecordCounts = { records in
        SkyRecordCounts(tallying: records, omitting: [])
    }

    /// 取れない除外を外す件数の表（9.15・タスク18.2。期待は手で数えた値。渡すのは、どの行も p01 だけ）
    static let omissionRows: [SkyRuleRow<SkyAlbumOmissionInput, SkyRecordCounts>] = [
        omissionRow(
            "取れない除外の空", [
                SkyFixture.record(1, SkyFixture.judged(.sky), membership: .excluded),
                SkyFixture.record(2, SkyFixture.judged(.sky), membership: .excluded),
            ],
            counts(sky: 1, excluded: 1)
        ),
        omissionRow("取れない除外の保留", [SkyFixture.record(1, SkyFixture.judged(.hold), membership: .excluded)], counts()),
        omissionRow("取れない除外の非該当", [SkyFixture.record(1, SkyFixture.judged(.nonSky), membership: .excluded)], counts()),
        omissionRow("取れない除外の未処理", [SkyFixture.record(1, .pending(.iCloudOnly), membership: .excluded)], counts()),
        // 除外の取り消しの後など、覚えに残っていても、除外でない記録は数える
        omissionRow("覚えにあるが関係なし", [SkyFixture.record(1, SkyFixture.judged(.sky))], counts(sky: 1, awaitingReview: 1)),
        omissionRow(
            "覚えにあるが追加済み", [SkyFixture.record(1, SkyFixture.judged(.sky), membership: .added(automatically: false))],
            counts(sky: 1, added: 1)
        ),
        omissionRow("覚えにあるが記録が無い", [SkyFixture.record(2, SkyFixture.judged(.sky))], counts(sky: 1, awaitingReview: 1)),
    ]

    /// 取れない除外を外す件数の表の 1 行（p01 を渡す）
    private static func omissionRow(
        _ label: String, _ records: [SkyPhotoRecord], _ expected: SkyRecordCounts
    ) -> SkyRuleRow<SkyAlbumOmissionInput, SkyRecordCounts> {
        SkyRuleRow(
            label: label, input: SkyAlbumOmissionInput(records: records, unreachable: [SkyFixture.photo(1)]), expected: expected
        )
    }

    /// 本物の、取れない除外を外す数え方（表に流す形）
    static let realOmission: (SkyAlbumOmissionInput) -> SkyRecordCounts = { input in
        SkyRecordCounts(tallying: input.records, omitting: input.unreachable)
    }
}

/// 取れない除外を外す件数の表の入力（端末の記録の全部と、今は取れない除外の写真）
struct SkyAlbumOmissionInput {
    let records: [SkyPhotoRecord]
    let unreachable: Set<SkyPhotoID>
}

// MARK: - 本物のテスト

/// 係の状態の決め方と ON・OFF のテスト（タスク14.1）
///
/// 本物の係を台本に流し、どの場面のどの項目も期待どおりかを見る。
/// 場面の番号の重なりと空の表も破れにする（番号が重ならなければ、破れの文に出す名前も重ならない）
final class SkyAlbumCoordinatorTests: XCTestCase {
    /// 決め方の表（状態の行の読みの結果と許可 → 状態か「件数を読む」）
    func testStateDecisionTableHolds() {
        SkyRuleTable.assertHolds(SkyAlbumCoordinatorTables.stateRows, SkyAlbumCoordinatorTables.realDecide)
    }

    /// 件数の表（記録の並び → 件数。確認待ちは確認の画面と同じ規則）
    func testCountTableHolds() {
        SkyRuleTable.assertHolds(SkyAlbumCoordinatorTables.countRows, SkyAlbumCoordinatorTables.realTally)
    }

    /// 取れない除外を外す件数の表（9.15・タスク18.2。除外の記録だけを、どの数からも外す）
    func testOmissionTableHolds() {
        SkyRuleTable.assertHolds(SkyAlbumCoordinatorTables.omissionRows, SkyAlbumCoordinatorTables.realOmission)
    }

    /// 読み直しの台本（E1）
    func testReloadScriptHolds() async {
        let scenes = SkyAlbumCoordinatorScript.reloadScenes
        let problems = await SkyAlbumCoordinatorScript.problems(scenes, SkyAlbumCoordinatorScript.real)
        XCTAssertEqual(SkyRuleTable.holdProblems(labels: scenes.map(\.code), problems: problems), [])
    }

    /// OFF から ON にする台本（E2〜E7）
    func testEnableScriptHolds() async {
        let scenes = SkyAlbumCoordinatorScript.enableScenes
        let problems = await SkyAlbumCoordinatorScript.problems(scenes, SkyAlbumCoordinatorScript.real)
        XCTAssertEqual(SkyRuleTable.holdProblems(labels: scenes.map(\.code), problems: problems), [])
    }

    /// ON から OFF にする台本（E8・E9・E16）
    func testDisableScriptHolds() async {
        let scenes = SkyAlbumCoordinatorScript.disableScenes
        let problems = await SkyAlbumCoordinatorScript.problems(scenes, SkyAlbumCoordinatorScript.real)
        XCTAssertEqual(SkyRuleTable.holdProblems(labels: scenes.map(\.code), problems: problems), [])
    }

    /// 同じ値と失敗の台本（E10〜E14）
    func testSameValueAndFailureScriptHolds() async {
        let scenes = SkyAlbumCoordinatorScript.sameValueAndFailureScenes
        let problems = await SkyAlbumCoordinatorScript.problems(scenes, SkyAlbumCoordinatorScript.real)
        XCTAssertEqual(SkyRuleTable.holdProblems(labels: scenes.map(\.code), problems: problems), [])
    }

    /// 操作の順の台本（E15）
    func testOrderScriptHolds() async {
        let scenes = SkyAlbumCoordinatorScript.orderScenes
        let problems = await SkyAlbumCoordinatorScript.problems(scenes, SkyAlbumCoordinatorScript.real)
        XCTAssertEqual(SkyRuleTable.holdProblems(labels: scenes.map(\.code), problems: problems), [])
    }

    /// 復帰の台本（A1〜A10・タスク14.2）
    func testBecameActiveScriptHolds() async {
        let scenes = SkyAlbumCoordinatorScript.becameActiveScenes
        let problems = await SkyAlbumCoordinatorScript.problems(scenes, SkyAlbumCoordinatorScript.real)
        XCTAssertEqual(SkyRuleTable.holdProblems(labels: scenes.map(\.code), problems: problems), [])
    }

    /// 「続ける」の台本（Q1〜Q8・タスク14.2）
    func testRequestPermissionScriptHolds() async {
        let scenes = SkyAlbumCoordinatorScript.requestScenes
        let problems = await SkyAlbumCoordinatorScript.problems(scenes, SkyAlbumCoordinatorScript.real)
        XCTAssertEqual(SkyRuleTable.holdProblems(labels: scenes.map(\.code), problems: problems), [])
    }
}
