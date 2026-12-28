//
//  SkyAlbumCoordinatorDetailsTests.swift ⭐️
//  SoramoyouTests
//
//  空写真の自動アルバムの係の、件数の画面の添え物を読む口のテスト（Kiro sky-photo-auto-album タスク15.5 の前半・
//  要件10.7・12.9・16.10）
//
//  - 係の台本（EX 場面＝添え物を読む）：偽物の写真ライブラリ・偽物の記録・判定を組む口の偽物（SkyLazyClassifierMaker）で組んだ
//    本物のスキャンで場面を組み、係に流す。見る項目は 8 つ：返り値（読んだ順）／状態／記録／呼び出し／計測／ログの行／最後の回／
//    判定を組んだ回数。どの場面も 8 つ全部を見る（書かない・送らない・状態も最後の回も変えない、をどの場面でも見る）
//  - 添え物を読むだけの場面の状態は、係を作った直後の off のまま（読む口が状態を流すと、件数の画面などに替わって赤になる）
//  - 記録の大きさは 0 でない決まった値（0 のままだと、大きさを返さない作りが緑に化ける）
//  - 「再スキャン中に読む」（EX13）は、1 枚目の取り出しの前の処理の中で読み、返るか 1 秒たったら放す（記録の消去の X6 と同じ形）。
//    本物はスキャンの後ろに並ぶので、毎回 1 秒に当たる。答えは放した後に決まるので、結果は時間によらない
//  - 期待は直に書く（係や規則と同じ計算で作らない）。場面の記号は EX（A〜Y の 1 文字は、ほかの台本で使っている）
//  - 陽性対照（Z155〜Z171）は SkyAlbumCoordinatorPositiveControlTests（壊した係は、そちらのファイルの中だけに置く）
//  - 限り：いつ読むか（開いたとき・スキャンの後など）は最初の画面が決めるので、ここでは見ない（タスク15.5 の後半）。
//    本物の Core Data の大きさの数え方は SkyAlbumRecordStoreTests、本物の組み方と主スレッドの外で組むことは SkyAlbumAssemblyTests で見る
//

import Foundation
@testable import Soramoyou
import XCTest

// MARK: - 場面の型

/// EX 場面で見る項目（破れの文に出す名前）
enum SkyOverviewDetailsItem: String, CaseIterable {
    case returned = "返り値"
    case state = "状態"
    case record = "記録"
    case calls = "呼び出し"
    case events = "計測"
    case lines = "ログの行"
    case lastScan = "最後の回"
    case makeCount = "判定を組んだ回数"
}

/// EX 場面の 1 手
enum SkyOverviewDetailsStep: Equatable {
    /// 添え物を読む（overviewDetails）。返り値を覚える
    case read
    /// 再スキャンを始め、走り終えるまで待つ
    case rescan
    /// 再スキャンを始め、1 枚目の取り出しの前の処理の中で添え物を読む（読みが返るか 1 秒たったら放す）。
    /// スキャンの終わりを待ってから、読みの終わりを待って返り値を覚える
    case readDuringRescan
}

/// EX 場面の結果（と期待）
struct SkyOverviewDetailsOutcome {
    /// 添え物を読んだ返り値（読んだ順）
    let returned: [SkyOverviewDetails?]
    let state: SkyAlbumFeatureState
    let record: SkyAlbumCoordinatorRecordTrace
    let calls: [FakeSkyLibraryCall]
    var events: [SkyAlbumEvent] = []
    var lines: [SkyAlbumCoordinatorLogLine] = []
    var lastScan: SkyScanProgress?
    /// 判定を組む口が呼ばれた回数（投げた回も数える）
    let makeCount: Int
}

/// EX 場面
struct SkyOverviewDetailsScene {
    /// 場面の番号（EX1 など。陽性対照が赤のマスを書くときに使う）
    let code: String
    /// 場面の短い説明
    let title: String
    /// 全写真（読み書き）の許可のはじめの状態
    var authorization: SkyLibraryAuthorization = .authorized
    /// はじめの状態の行（既定は ON・初回スキャン済み・アルバムの ID は a01）
    var storeState: SkyAlbumStoreState = SkyAlbumCoordinatorOpenScript.onState
    /// はじめの写真の記録
    var records: [SkyPhotoRecord] = []
    /// 偽物の記録に決めておくエラー
    var errors = FakeSkyRecordStore.Errors()
    /// 写真ライブラリの写真（新しい順）
    var photos: [SkyPhotoID] = []
    /// 写真ライブラリの非表示の写真（スキャンの対象に出ない）
    var hiddenPhotos: [SkyPhotoID] = []
    /// iCloud にしか無い写真（判定用の画像を取り出せない）
    var inCloudOnly: [SkyPhotoID] = []
    /// 真なら、判定を組めない（組む口が投げ続ける）
    var classifierFails = false
    /// 最初のスキャンの範囲の読みの前に、許可をこの状態に下げる（nil なら下げない）
    var lowersBeforeScanTargets: SkyLibraryAuthorization?
    /// 係に流す手（順に）
    let steps: [SkyOverviewDetailsStep]
    let expected: SkyOverviewDetailsOutcome

    /// 破れの文に出す名前
    var label: String {
        "\(code) \(title)"
    }
}

/// スキャン中の読みの Task と、その返り値を覚える（取り出しの前の処理から書く）
private final class SkyOverviewDetailsTaskBox: @unchecked Sendable {
    private let lock = NSLock()
    private var storedTask: Task<Void, Never>?
    /// 返り値（外側の nil は「まだ返っていない」、内側の nil は「読まなかった」）
    private var storedValue: SkyOverviewDetails??

    func set(_ task: Task<Void, Never>) {
        lock.withLock { storedTask = task }
    }

    var task: Task<Void, Never>? {
        lock.withLock { storedTask }
    }

    func setValue(_ value: SkyOverviewDetails?) {
        lock.withLock { storedValue = .some(value) }
    }

    var value: SkyOverviewDetails?? {
        lock.withLock { storedValue }
    }
}

// MARK: - 台本

/// 係の添え物を読む口の台本（EX 場面の表と流し手）
enum SkyOverviewDetailsScript {
    private typealias Script = SkyAlbumCoordinatorScript
    private typealias OpenScript = SkyAlbumCoordinatorOpenScript
    private typealias ScanScript = SkyAlbumCoordinatorScanScript

    // MARK: 見本の値

    /// 偽物の記録の大きさ（0 でない決まった値。値に意味は無い）
    static let storageBytes: Int64 = 12345

    /// ほかの版の写真がある、の添え物
    private static let found = SkyOverviewDetails(storageBytes: storageBytes, hasOtherVersion: true, offersAutoAdd: true)

    /// ほかの版の写真が無い（か、記録や写真の並びが読めなくて分からない）、の添え物
    private static let notFound = SkyOverviewDetails(storageBytes: storageBytes, hasOtherVersion: false, offersAutoAdd: true)

    /// 判定を組めなかったときの添え物（ほかの版の写真があるかも、自動追加を使えるかも分からない・タスク21.3）
    private static let notBuilt = SkyOverviewDetails(storageBytes: storageBytes, hasOtherVersion: false, offersAutoAdd: false)

    /// ほかの版で判定した空（関係なし・未決・見本の時刻）
    private static func older(_ number: Int) -> SkyPhotoRecord {
        SkyFixture.record(number, SkyFixture.judged(.sky, version: SkyFixture.olderVersion))
    }

    /// 今の版で判定した空（関係なし・未決・見本の時刻）
    private static func current(_ number: Int) -> SkyPhotoRecord {
        SkyFixture.record(number, SkyFixture.judged(.sky))
    }

    /// 写真の並び（書いた順）
    private static func photos(_ numbers: Int...) -> [SkyPhotoID] {
        numbers.map(SkyFixture.photo)
    }

    /// スキャンの範囲の写真の並びを読む呼び出し
    private static let targets = ScanScript.scanTargetsCall

    /// 何も書いていない記録の様子
    private static func untouched(
        _ records: [SkyPhotoRecord], state: SkyAlbumStoreState = OpenScript.onState, exists: Bool = true
    ) -> SkyAlbumCoordinatorRecordTrace {
        Script.trace([], attempts: 0, state: state, records: records, exists: exists)
    }

    /// 記録のエラー（状態の行・記録の全部）
    private static func errors(loadState: SkyAlbumError? = nil, records: SkyAlbumError? = nil) -> FakeSkyRecordStore.Errors {
        var errors = FakeSkyRecordStore.Errors()
        errors.loadState = loadState
        errors.records = records
        return errors
    }

    /// 1 枚を空と判定して回し終えた再スキャンの計測（EX13・EX14）
    private static let rescannedOne: [SkyAlbumEvent] = [
        .scanStarted(kind: .rescan, totalCount: 1),
        ScanScript.finished(.rescan, .completed, sky: 1, ms: ScanScript.ms(200)),
    ]

    /// 1 枚を空と判定して回し終えた再スキャンの最後の回（EX13・EX14）
    private static let completedOne = ScanScript.progress(.rescan, total: 1, judged: 1, sky: 1, .completed)

    // MARK: 場面

    /// 読める場面（EX1〜EX5）
    private static let readScenes: [SkyOverviewDetailsScene] = [
        // EX1 ほかの版の p01 がライブラリにある：写真の並びを読んで確かめ、「ある」と大きさを返す。状態は流さない（作った直後の off のまま）
        SkyOverviewDetailsScene(
            code: "EX1", title: "ほかの版の写真がある",
            records: [older(1), current(2)], photos: photos(2, 1), steps: [.read],
            expected: SkyOverviewDetailsOutcome(
                returned: [found], state: .off, record: untouched([older(1), current(2)]), calls: [targets], makeCount: 1
            )
        ),
        // EX2 ほかの版の記録が 1 件も無い（ふだんの形）：写真の並びを読まずに終える。新しい p04・未処理の p02・編集された p03 は、
        //   再スキャンの対象には入るが、版が変わったのではない（案の罠1）
        SkyOverviewDetailsScene(
            code: "EX2", title: "どの写真も今の版",
            records: [
                current(1), SkyFixture.record(2, .pending(.loadFailed)),
                SkyFixture.record(3, SkyFixture.judged(.sky), needsRejudge: true),
            ],
            photos: photos(4, 3, 2, 1), steps: [.read],
            expected: SkyOverviewDetailsOutcome(
                returned: [notFound], state: .off,
                record: untouched([
                    current(1), SkyFixture.record(2, .pending(.loadFailed)),
                    SkyFixture.record(3, SkyFixture.judged(.sky), needsRejudge: true),
                ]),
                calls: [], makeCount: 1
            )
        ),
        // EX3 ほかの版の記録は、消した p01 と非表示の p02 だけ：再スキャンでは直せないので「無い」（案の罠2）
        SkyOverviewDetailsScene(
            code: "EX3", title: "消した写真と非表示の写真だけがほかの版",
            records: [older(1), older(2), current(3)], photos: photos(3), hiddenPhotos: photos(2), steps: [.read],
            expected: SkyOverviewDetailsOutcome(
                returned: [notFound], state: .off, record: untouched([older(1), older(2), current(3)]), calls: [targets],
                makeCount: 1
            )
        ),
        // EX4 まだ 1 回も確定していない（アルバムの ID が無い）端末でも読む（案の罠4。開いたときの比較は、この端末では途中で戻る）
        SkyOverviewDetailsScene(
            code: "EX4", title: "アルバムの ID がまだ無い",
            storeState: OpenScript.noAlbumState, records: [older(1)], photos: photos(1), steps: [.read],
            expected: SkyOverviewDetailsOutcome(
                returned: [found], state: .off, record: untouched([older(1)], state: OpenScript.noAlbumState), calls: [targets],
                makeCount: 1
            )
        ),
        // EX5 判定を組めない：版が分からないので「無い」にし、大きさは返す。スキャンを始められなかった回と違い、送らず・最後の回に残さない
        SkyOverviewDetailsScene(
            code: "EX5", title: "判定を組めない",
            records: [older(1)], photos: photos(1), classifierFails: true, steps: [.read],
            expected: SkyOverviewDetailsOutcome(
                returned: [notBuilt], state: .off, record: untouched([older(1)]), calls: [], makeCount: 1
            )
        ),
    ]

    /// 読まない場面と、途中で読めない場面（EX6〜EX12）。どれも、ほかの版の p01 がライブラリにある（読めば「ある」になる形。EX9 だけは記録なし）
    private static let closedScenes: [SkyOverviewDetailsScene] = [
        // EX6 OFF：読まない。判定も組まない
        SkyOverviewDetailsScene(
            code: "EX6", title: "OFF",
            storeState: OpenScript.offState, records: [older(1)], photos: photos(1), steps: [.read],
            expected: SkyOverviewDetailsOutcome(
                returned: [nil], state: .off, record: untouched([older(1)], state: OpenScript.offState), calls: [], makeCount: 0
            )
        ),
        // EX7 限定：読まない。判定も組まず、写真の並びも読まない
        SkyOverviewDetailsScene(
            code: "EX7", title: "限定",
            authorization: .limited, records: [older(1)], photos: photos(1), steps: [.read],
            expected: SkyOverviewDetailsOutcome(
                returned: [nil], state: .off, record: untouched([older(1)]), calls: [], makeCount: 0
            )
        ),
        // EX8 初回スキャンの前（途中で止めた後の記録がある形）：読まない。判定も組まない（要件10.16・15.5 の問1 は初回スキャン済みだけ）
        SkyOverviewDetailsScene(
            code: "EX8", title: "初回スキャンの前",
            storeState: Script.on(.authorized), records: [older(1)], photos: photos(1), steps: [.read],
            expected: SkyOverviewDetailsOutcome(
                returned: [nil], state: .off, record: untouched([older(1)], state: Script.on(.authorized)), calls: [], makeCount: 0
            )
        ),
        // EX9 置き場が無い（本機能を使ったことのない端末）：開かない（読んだ後も置き場ができない）
        SkyOverviewDetailsScene(
            code: "EX9", title: "置き場が無い",
            storeState: .initial, photos: photos(1), steps: [.read],
            expected: SkyOverviewDetailsOutcome(
                returned: [nil], state: .off, record: untouched([], state: .initial, exists: false), calls: [], makeCount: 0
            )
        ),
        // EX10 状態の行が読めない：読まない。受け身の読みなので、storeUnavailable にもせず送らない（表示は、開いたときの比較が決める）
        SkyOverviewDetailsScene(
            code: "EX10", title: "状態の行が読めない",
            records: [older(1)], errors: errors(loadState: .storeUnreadable), photos: photos(1), steps: [.read],
            expected: SkyOverviewDetailsOutcome(
                returned: [nil], state: .off, record: untouched([older(1)]), calls: [], makeCount: 0
            )
        ),
        // EX11 記録の全部が読めない：「無い」にし、大きさは返す。storeUnavailable にもせず送らない
        SkyOverviewDetailsScene(
            code: "EX11", title: "記録の全部が読めない",
            records: [older(1)], errors: errors(records: .storeUnreadable), photos: photos(1), steps: [.read],
            expected: SkyOverviewDetailsOutcome(
                returned: [notFound], state: .off, record: untouched([older(1)]), calls: [], makeCount: 1
            )
        ),
        // EX12 写真の並びを読む直前に許可が限定へ下がる：門で止まった呼び出しが残り、「無い」にして大きさは返す（送らない・状態も変えない）
        SkyOverviewDetailsScene(
            code: "EX12", title: "写真の並びを読む途中で許可が下がる",
            records: [older(1)], photos: photos(1), lowersBeforeScanTargets: .limited, steps: [.read],
            expected: SkyOverviewDetailsOutcome(
                returned: [notFound], state: .off, record: untouched([older(1)]), calls: [targets], makeCount: 1
            )
        ),
    ]

    /// 再スキャンと並ぶ場面（EX13〜EX15）
    private static let rescanScenes: [SkyOverviewDetailsScene] = [
        // EX13 再スキャン中に読む：断らずに列に並び、スキャンの後の記録で答える（p01 は今の版になったので「無い」。案の罠6）
        SkyOverviewDetailsScene(
            code: "EX13", title: "再スキャン中に読む",
            records: [older(1), current(2)], photos: photos(2, 1), steps: [.readDuringRescan],
            expected: SkyOverviewDetailsOutcome(
                returned: [notFound], state: .idle(ScanScript.counts(sky: 2, awaitingReview: 2)),
                record: Script.trace([nil], attempts: 1, state: OpenScript.onState, records: [ScanScript.judged(1, .sky), current(2)]),
                calls: [targets, ScanScript.fetch(1)], events: rescannedOne, lastScan: completedOne, makeCount: 1
            )
        ),
        // EX14 再スキャンの前は「ある」、回し終えた後は「無い」（消した p02 の古い記録は残るが、数えない）。判定を組むのは 1 回だけ。
        //   後の読みは、状態も最後の回も変えない
        SkyOverviewDetailsScene(
            code: "EX14", title: "再スキャンの前と後",
            records: [older(1), older(2)], photos: photos(1), steps: [.read, .rescan, .read],
            expected: SkyOverviewDetailsOutcome(
                returned: [found, notFound], state: .idle(ScanScript.counts(sky: 2, awaitingReview: 2)),
                record: Script.trace([nil], attempts: 1, state: OpenScript.onState, records: [ScanScript.judged(1, .sky), older(2)]),
                calls: [targets, targets, ScanScript.fetch(1), targets], events: rescannedOne, lastScan: completedOne, makeCount: 1
            )
        ),
        // EX15 再スキャンで取り出せなかった p01（iCloud にだけある）は、前の判定（ほかの版）のまま残る：回し終えても「ある」
        //   （案の罠3。案で利用者が承認した制限。回し終えた直後に知らせを出さないのは、最初の画面の側）
        SkyOverviewDetailsScene(
            code: "EX15", title: "判定し直せない写真が残る",
            records: [older(1)], photos: photos(1), inCloudOnly: photos(1), steps: [.rescan, .read],
            expected: SkyOverviewDetailsOutcome(
                returned: [found], state: .idle(ScanScript.counts(sky: 1, awaitingReview: 1)), record: untouched([older(1)]),
                calls: [targets, ScanScript.fetch(1), targets],
                events: [.scanStarted(kind: .rescan, totalCount: 1), ScanScript.finished(.rescan, .completed, pending: 1)],
                lastScan: ScanScript.progress(.rescan, total: 1, pending: [.iCloudOnly: 1], .completed), makeCount: 1
            )
        ),
    ]

    /// 全部の場面（EX1〜EX15）
    static let allScenes = readScenes + closedScenes + rescanScenes

    // MARK: 流し手

    /// 場面を順に係へ流し、期待と違った項目の破れを、場面の順・項目の順に返す（空なら守れている）
    @MainActor
    static func problems(_ scenes: [SkyOverviewDetailsScene], _ make: SkyAlbumCoordinatorFactory) async -> [String] {
        var found: [String] = []
        for scene in scenes {
            let outcome = await run(scene, make)
            let expected = scene.expected
            for item in SkyOverviewDetailsItem.allCases {
                let differs = switch item {
                case .returned: outcome.returned != expected.returned
                case .state: outcome.state != expected.state
                case .record: outcome.record != expected.record
                case .calls: outcome.calls != expected.calls
                case .events: outcome.events != expected.events
                case .lines: outcome.lines != expected.lines
                case .lastScan: outcome.lastScan != expected.lastScan
                case .makeCount: outcome.makeCount != expected.makeCount
                }
                if differs {
                    found.append(line(scene, item))
                }
            }
        }
        return found
    }

    /// 破れの文
    static func line(_ scene: SkyOverviewDetailsScene, _ item: SkyOverviewDetailsItem) -> String {
        "\(scene.label)・\(item.rawValue)：期待と違う"
    }

    /// 1 つの場面を組んで流す。スキャンには判定を組む口を渡す（組んだ回数を数えるため）
    @MainActor
    private static func run(_ scene: SkyOverviewDetailsScene, _ make: SkyAlbumCoordinatorFactory) async -> SkyOverviewDetailsOutcome {
        let library = FakeSkyLibrary(photos: scene.photos, hiddenPhotos: scene.hiddenPhotos, authorization: scene.authorization)
        for photo in scene.inCloudOnly {
            library.setImageOutcome(.inCloudOnly, for: photo)
        }
        let store = FakeSkyRecordStore(records: scene.records, state: scene.storeState, storageBytes: storageBytes)
        store.errors = scene.errors
        let maker = SkyLazyClassifierMaker(
            library: library, steps: [scene.classifierFails ? .fail : .build(SkyFixture.currentVersion)]
        )
        let conditions = FakeSkyDeviceConditions()
        // 止まった時計（スキャンが書き換える時刻）。@Sendable の中では値を写して使う
        let stoppedClock = Script.clock
        let scanner = SkyPhotoScanner(
            reader: library, makeClassifier: { try maker.make() }, store: store, conditions: conditions,
            policy: Script.policy, now: { stoppedClock }
        )
        let log = SkyAlbumCoordinatorEventLog()
        let coordinator = make(
            Script.parts(
                library: library, store: store, scanner: scanner, conditions: conditions,
                notificationCenter: NotificationCenter(), log: log
            )
        )
        if let lowered = scene.lowersBeforeScanTargets {
            library.setCallHook { call in
                if case .scanTargets = call {
                    library.authorization = lowered
                }
            }
        }
        var returned: [SkyOverviewDetails?] = []
        for step in scene.steps {
            switch step {
            case .read:
                await returned.append(coordinator.overviewDetails())
            case .rescan:
                await ScanScript.wait(coordinator.startScan(.rescan), upTo: Script.streamTimeoutSeconds)
            case .readDuringRescan:
                if let details = await readDuringRescan(coordinator: coordinator, library: library) {
                    returned.append(details)
                }
            }
        }
        await settle(conditions)
        library.setCallHook(nil)
        library.setImageFetchHook(nil)
        return await SkyOverviewDetailsOutcome(
            returned: returned,
            state: coordinator.state,
            record: .of(store),
            calls: library.calls,
            events: log.events,
            lines: log.lines,
            lastScan: coordinator.lastScan,
            makeCount: maker.callCount
        )
    }

    /// 再スキャンを始め、1 枚目の取り出しの前の処理の中で添え物を読む。読みが返るか 1 秒たったら放す。
    /// スキャンの終わりを待ってから、読みの終わりを待って返り値を返す（終わらなければ外側の nil）
    @MainActor
    private static func readDuringRescan(
        coordinator: any SkyAlbumCoordinatorUnderTest, library: FakeSkyLibrary
    ) async -> SkyOverviewDetails?? {
        let box = SkyOverviewDetailsTaskBox()
        library.setImageFetchHook { _, fetchNumber in
            guard fetchNumber == 1 else {
                return
            }
            let task = Task { @MainActor in
                await box.setValue(coordinator.overviewDetails())
            }
            box.set(task)
            await ScanScript.wait(task, upTo: Script.waitSeconds)
        }
        await ScanScript.wait(coordinator.startScan(.rescan), upTo: Script.streamTimeoutSeconds)
        guard let task = box.task else {
            return nil
        }
        await ScanScript.wait(task, upTo: Script.streamTimeoutSeconds)
        return box.value
    }

    /// スキャンが走り終えるまで待つ（端末の状態の流れが全部外れるまで・上限 20 秒）。スキャンを走らせない場面はすぐ戻る
    private static func settle(_ conditions: FakeSkyDeviceConditions) async {
        let deadline = Date().addingTimeInterval(Script.streamTimeoutSeconds)
        while conditions.activeStreamCount > 0, Date() < deadline {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
    }
}

// MARK: - 本物のテスト

/// 係の、件数の画面の添え物を読む口のテスト（タスク15.5 の前半）
///
/// 本物の係を台本に流し、どの場面のどの項目も期待どおりかを見る。場面の番号の重なりと空の表も破れにする
final class SkyAlbumCoordinatorDetailsTests: XCTestCase {
    /// EX1〜EX15：初回スキャン済みの端末でだけ、記録の大きさと、スキャンの範囲にほかの版の写真があるかを返す。
    /// 書かない・送らない・状態も最後の回も変えない。再スキャン中は断らずに後ろに並ぶ
    @MainActor
    func testOverviewDetailsScriptHolds() async {
        let scenes = SkyOverviewDetailsScript.allScenes
        let problems = await SkyOverviewDetailsScript.problems(scenes, SkyAlbumCoordinatorScript.real)
        XCTAssertEqual(SkyRuleTable.holdProblems(labels: scenes.map(\.code), problems: problems), [])
    }
}
