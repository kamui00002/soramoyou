//
//  SkyAlbumAssemblyTests.swift ⭐️
//  SoramoyouTests
//
//  空写真の自動アルバムの本番の組み立てと、判定を遅らせて組む作りのテスト（Kiro sky-photo-auto-album タスク15.1 の前半・
//  要件8.2・要件10.16）
//
//  - 台本は 3 組。どれも、場面ごとに決めた項目を見て、期待と違った項目の破れを「場面・項目：期待と違う」で返す。
//    本物では破れが空になることを見る（SkyRuleTable.holdProblems を通す）。期待は直に書く（本物と同じ計算で作らない）
//  - Y 場面（スキャンの段・Y1〜Y5）：判定を組む口の偽物（呼ばれた回数・主スレッドで呼ばれたかを覚える）でスキャンを組み、
//    版を聞く・始めるを流す。案の観点の A1（作るときに組まない）・A2（1 回だけ組む・対象を決める版と記録の版が同じ）・
//    A4（組めなかったら覚えず、次に組み直す）・始めるときの守り・A6（組むのは主スレッドの外）を見る
//  - B 場面（組み立ての段・B1〜B3）：本番の組み立ての口（SkyAlbumAssembly.coordinator＝shared と同じ口）に、
//    Vision の段の偽物と偽物の写真ライブラリ・記録を渡して流す。本物の判定の組み方（設定の makeClassifier）と
//    スキャンのエラーの写し方まで流れる。A1（読み直し・復帰・開いたとき・ON・OFF では Vision の一覧を読まない）・
//    A2（初めてのスキャンで 1 回だけ読む）・A5（出口は設定の名前で作る）と、どの場面も A6（主スレッドで読まない）を見る。
//    タスク15.5 で B4・B5 を足した（件数の画面の添え物を読むと、初回スキャン済みの端末でだけ 1 回読む・2026-12-08 の問1）
//  - J 場面（係の段・J1〜J2）：係と本物のスキャン（組む口は、設定の makeClassifier に Vision の段の偽物を渡したもの）で、
//    判定を組めなかった回を流す。A3（組めなかった回は記録に何も書かない・表示は storeUnavailable にしない・
//    止まった理由を最後の回に残す・送るのは sky_album_error だけ）・A4（もう一度始めると組み直してスキャンする）を見る。
//    J1 は「初回・印なし・印が読める」で組む（版を印の後で読む作りが、印を書いて赤になるように）
//  - 陽性対照：Y・B 場面は SkyAlbumAssemblyPositiveControlTests（壊したスキャンの包み・壊した組み立て）、
//    J 場面は SkyAlbumCoordinatorPositiveControlTests（壊した係はそのファイルの中だけに置く決まり）
//  - 限り：本物の PhotoKit・Core Data・Vision でのつなぎ（SkyAlbumAssemblyParts.live() と shared）は、このテストでは流れない
//    （タスク15.3・17.7 で確かめる）
//

import CoreImage
import Foundation
@testable import Soramoyou
import XCTest

// MARK: - Vision の段の偽物と、空の領域の部品の偽物

/// Vision の段の偽物（タスク15.1）。ラベルの一覧を読んだ回数と、主スレッドで読んだかを覚える。決めた回数だけ一覧の読みで投げる
///
/// - revision は 1 と 2 に対応する。一覧には空・雲と屋内・書類のラベルがあるので、組んだ判定は組み合わせ（revision 2）になる
/// - 分類はいつも空のラベル 0.9 だけを返す（屋内・書類の信頼度は 0）。空の領域の部品の偽物の面積も届くので、区分は空になる。
///   2026-12-16 の規則の見直し（D15）で、空には面積のほかにラベルも要るようになったので、何も返さない形から変えた
final class SkyAlbumAssemblyVision: SkyLabVisionClassifying, @unchecked Sendable {
    /// 偽物が投げるエラー（部品のエラー。スキャンが classifierUnavailable に直す）
    enum Failure: Error {
        case scripted
    }

    /// 一覧の全部（空・雲の語と屋内・書類の語に当たるもの）
    static let identifiers = ["sky", "cloud", "indoor", "document"]

    private let lock = NSLock()
    private var failuresLeft: Int
    private var reads = 0
    private var mainThreadReads = 0

    /// - Parameter failures: はじめの何回の一覧の読みで投げるか
    init(failures: Int = 0) {
        failuresLeft = failures
    }

    /// 一覧を読んだ回数（投げた回も数える）
    var listReadCount: Int {
        lock.withLock { reads }
    }

    /// 主スレッドで一覧を読んだことがあるか
    var readOnMainThread: Bool {
        lock.withLock { mainThreadReads > 0 }
    }

    func supportedRevisions() -> IndexSet {
        IndexSet([1, 2])
    }

    func supportedIdentifiers(revision _: Int) throws -> [String] {
        let onMain = Thread.isMainThread
        let fails = lock.withLock { () -> Bool in
            reads += 1
            if onMain {
                mainThreadReads += 1
            }
            guard failuresLeft > 0 else {
                return false
            }
            failuresLeft -= 1
            return true
        }
        if fails {
            throw Failure.scripted
        }
        return Self.identifiers
    }

    func classify(_: SkyClassificationImage, revision _: Int) throws -> [SkyLabLabelScore] {
        [SkyLabLabelScore(identifier: "sky", confidence: 0.9)]
    }
}

/// 空の領域の部品の偽物。どの画像も空の面積 0.5（設定の空の面積の線 0.50 ちょうど＝届く）
final class SkyAlbumAssemblyCoverage: SkyMaskProviderProtocol {
    func makeSkyMask(for image: CIImage, quality _: SkyMaskQuality) async throws -> SkyMask {
        SkyMask(mask: CIImage(color: CIColor.white).cropped(to: image.extent), skyCoverage: 0.5, confidence: 0.5)
    }
}

// MARK: - 見本の値

/// 組み立てのテストの見本の値
enum SkyAlbumAssemblyFixture {
    /// 組み立てに渡す設定（iOS 17 以上の決めた値）。名前だけ、決まった名前（そらもよう｜空）と違う見本にする
    /// （出口が設定の名前で作られるかを見るため）
    static let configuration: SkyAlbumConfiguration = {
        var value = SkyAlbumConfiguration.decided(runsIOS17OrLater: true)
        value.albumTitle = "見本の名前"
        return value
    }()

    /// 組んだ判定の版（設定の revision 2・規則の版 4。偽物の Vision の一覧に屋内・書類のラベルがあるので組み合わせ）。
    /// 規則の版は、2026-12-23 に高信頼度の線を入れて 3 から 4 に上げた（D17・タスク 18.3）
    static let builtVersion = SkyClassifierVersion(method: .combined, visionRevision: 2, rulesVersion: 4)

    /// 偽物の写真ライブラリの写真（新しい順）
    static let photos = [SkyFixture.photo(1), SkyFixture.photo(2)]
}

// MARK: - Y 場面（スキャンの段）

/// 判定を遅らせて組むスキャンの口（本物と、陽性対照の壊した包みを、同じ台本に流す・タスク15.1）
protocol SkyLazyScannerUnderTest: Sendable {
    func classifierVersion() async throws -> SkyClassifierVersion
    func start(kind: SkyScanKind, targets: [SkyPhotoID]) async -> AsyncStream<SkyScanProgress>
}

/// 本物のスキャンも、この口で呼べるようにする（actor に隔離された口は、外から await で呼ぶ）
extension SkyPhotoScanner: SkyLazyScannerUnderTest {}

/// 判定を組む口の偽物（タスク15.1）。呼ばれた回数と主スレッドで呼ばれたかを覚え、台本の手の順に組む・投げる
///
/// 台本の手が尽きたら、最後の手を繰り返す。組んだ判定は偽物の判定（どの写真も空）で、手に書いた版を持つ
final class SkyLazyClassifierMaker: @unchecked Sendable {
    /// 台本の 1 手
    enum Step: Sendable, Equatable {
        /// 投げる
        case fail
        /// この版の判定を組む
        case build(SkyClassifierVersion)
    }

    /// 偽物が投げるエラー（部品のエラー。スキャンが classifierUnavailable に直す）
    enum Failure: Error {
        case scripted
    }

    private let lock = NSLock()
    private let library: FakeSkyLibrary
    private var steps: [Step]
    private var calls = 0
    private var mainThreadCalls = 0

    /// - Parameters:
    ///   - library: 判定の偽物が画像から写真を引き当てるライブラリ
    ///   - steps: 台本の手（呼ばれた順に使う）
    init(library: FakeSkyLibrary, steps: [Step]) {
        self.library = library
        self.steps = steps
    }

    /// 呼ばれた回数（投げた回も数える）
    var callCount: Int {
        lock.withLock { calls }
    }

    /// 主スレッドで呼ばれたことがあるか
    var calledOnMainThread: Bool {
        lock.withLock { mainThreadCalls > 0 }
    }

    /// 組む（台本の次の手を使う）
    func make() throws -> any SkyPhotoClassifying {
        let onMain = Thread.isMainThread
        let step = lock.withLock { () -> Step in
            calls += 1
            if onMain {
                mainThreadCalls += 1
            }
            if steps.count > 1 {
                return steps.removeFirst()
            }
            return steps.first ?? .fail
        }
        switch step {
        case .fail:
            throw Failure.scripted
        case let .build(version):
            let classifier = FakeSkyClassifier(library: library, version: version)
            classifier.fallback = SkyClassification(verdict: .sky, isHighConfidence: false)
            return classifier
        }
    }
}

/// スキャンに渡す偽物の一式（Y 場面）
struct SkyLazyScannerPorts: Sendable {
    let library: FakeSkyLibrary
    let store: FakeSkyRecordStore
    let conditions: FakeSkyDeviceConditions
    let policy: SkyScanPolicy
    let now: @Sendable () -> Date
    /// 判定を組む口（偽物の組む口を包んだもの）
    let make: @Sendable () throws -> any SkyPhotoClassifying
}

/// スキャンを組む関数の形（主スレッドの上で組む＝組み立てが shared を作るのと同じ）
typealias SkyLazyScannerFactory = @MainActor (SkyLazyScannerPorts) -> any SkyLazyScannerUnderTest

/// Y 場面の手
enum SkyLazyStep: Equatable {
    /// 版を聞く
    case version
    /// 偽物の写真ライブラリの全部を対象に、初回の種類で始め、流れが閉じるまで読む
    case start
}

/// 版を聞いた結果
enum SkyLazyVersionResult: Equatable {
    case version(SkyClassifierVersion)
    case failed(SkyAlbumError?)
}

/// 進み具合の流れの終わり
enum SkyLazyStreamEnd: Equatable {
    /// 閉じた（中身は最後の段階。何も流さずに閉じたら nil）
    case closed(SkyScanPhase?)
    /// 上限の時間までに閉じなかった
    case stillOpen
}

/// Y 場面で見る項目（破れの文に出す名前）
enum SkyLazyItem: String, CaseIterable {
    case makeCount = "組んだ回数"
    case versions = "版"
    case streamEnds = "流れ"
    case recordVersions = "記録の版"
    case madeOnMainThread = "主スレッド"
}

/// Y 場面の結果（と期待）
struct SkyLazyOutcome: Equatable {
    /// 組む口が呼ばれた回数
    let makeCount: Int
    /// 版を聞いた結果（聞いた順）
    let versions: [SkyLazyVersionResult]
    /// 始めた流れの終わり（始めた順）
    let streamEnds: [SkyLazyStreamEnd]
    /// 場面の後の記録の版（識別子の順。未処理は nil）
    let recordVersions: [SkyClassifierVersion?]
    /// 組む口が主スレッドで呼ばれたことがあるか
    let madeOnMainThread: Bool
}

/// Y 場面の 1 つ
struct SkyLazyScene {
    let code: String
    let title: String
    /// 組む口の偽物の台本
    let makerSteps: [SkyLazyClassifierMaker.Step]
    /// スキャンに流す手（順に）
    let steps: [SkyLazyStep]
    let expected: SkyLazyOutcome

    /// 破れの文に出す名前
    var label: String {
        "\(code) \(title)"
    }
}

/// 進み具合を読む間の、最後の段階と閉じたかの覚え
private final class SkyLazyPhaseBox: @unchecked Sendable {
    private let lock = NSLock()
    private var lastPhase: SkyScanPhase?
    private var isClosed = false

    func record(_ phase: SkyScanPhase) {
        lock.withLock { lastPhase = phase }
    }

    func close() {
        lock.withLock { isClosed = true }
    }

    /// 流れの終わり
    var end: SkyLazyStreamEnd {
        lock.withLock { isClosed ? .closed(lastPhase) : .stillOpen }
    }
}

/// Y 場面の台本（場面の表と流し手）
enum SkyLazyScannerScript {
    /// 本物のスキャン（組む口を受け取る作り方）
    static let real: SkyLazyScannerFactory = { ports in
        SkyPhotoScanner(
            reader: ports.library, makeClassifier: ports.make, store: ports.store, conditions: ports.conditions,
            policy: ports.policy, now: ports.now
        )
    }

    /// 見本の今の版（組んだ判定の版）
    private static let current = SkyFixture.currentVersion

    /// 見本の古い版（2 回目に組むと、この版の判定になる。2 回組む作りで記録の版が変わるように）
    private static let older = SkyFixture.olderVersion

    /// 全部の場面（Y1〜Y5）
    static let allScenes: [SkyLazyScene] = [
        // Y1（A1）作っただけ：組まない
        SkyLazyScene(
            code: "Y1", title: "作っただけ", makerSteps: [.build(current)], steps: [],
            expected: SkyLazyOutcome(makeCount: 0, versions: [], streamEnds: [], recordVersions: [], madeOnMainThread: false)
        ),
        // Y2（A2）版を聞いて始める、を 2 回：組むのは 1 回だけ。対象を決める版と記録の版が同じ
        SkyLazyScene(
            code: "Y2", title: "1 回だけ組む", makerSteps: [.build(current), .build(older)],
            steps: [.version, .start, .version, .start],
            expected: SkyLazyOutcome(
                makeCount: 1, versions: [.version(current), .version(current)],
                streamEnds: [.closed(.completed), .closed(.completed)], recordVersions: [current, current],
                madeOnMainThread: false
            )
        ),
        // Y3（A4）組めなかった後に聞き直す：覚えずに組み直す
        SkyLazyScene(
            code: "Y3", title: "組めなかった後に聞き直す", makerSteps: [.fail, .build(current)], steps: [.version, .version],
            expected: SkyLazyOutcome(
                makeCount: 2, versions: [.failed(.classifierUnavailable), .version(current)], streamEnds: [],
                recordVersions: [], madeOnMainThread: false
            )
        ),
        // Y4（始めるときの守り）版を聞かずに始めて組めない：止まったを 1 つ流して閉じる。次に始めたら組み直して回し終える
        SkyLazyScene(
            code: "Y4", title: "組めずに始める", makerSteps: [.fail, .build(current)], steps: [.start, .start],
            expected: SkyLazyOutcome(
                makeCount: 2, versions: [],
                streamEnds: [.closed(.stopped(.classifierUnavailable)), .closed(.completed)],
                recordVersions: [current, current], madeOnMainThread: false
            )
        ),
        // Y5（A6）主スレッドから版を聞く：組むのはスキャンの上（主スレッドの外）
        SkyLazyScene(
            code: "Y5", title: "主スレッドから版を聞く", makerSteps: [.build(current)], steps: [.version],
            expected: SkyLazyOutcome(
                makeCount: 1, versions: [.version(current)], streamEnds: [], recordVersions: [], madeOnMainThread: false
            )
        ),
    ]

    /// 場面を順に流し、期待と違った項目の破れを、場面の順・項目の順に返す（空なら守れている）
    @MainActor
    static func problems(_ scenes: [SkyLazyScene], _ make: SkyLazyScannerFactory) async -> [String] {
        var found: [String] = []
        for scene in scenes {
            let outcome = await run(scene, make)
            let expected = scene.expected
            for item in SkyLazyItem.allCases {
                let differs = switch item {
                case .makeCount: outcome.makeCount != expected.makeCount
                case .versions: outcome.versions != expected.versions
                case .streamEnds: outcome.streamEnds != expected.streamEnds
                case .recordVersions: outcome.recordVersions != expected.recordVersions
                case .madeOnMainThread: outcome.madeOnMainThread != expected.madeOnMainThread
                }
                if differs {
                    found.append(line(scene, item))
                }
            }
        }
        return found
    }

    /// 破れの文
    static func line(_ scene: SkyLazyScene, _ item: SkyLazyItem) -> String {
        "\(scene.label)・\(item.rawValue)：期待と違う"
    }

    /// 1 つの場面を組んで流す（主スレッドの上で組み、主スレッドから聞く・始める）
    @MainActor
    private static func run(_ scene: SkyLazyScene, _ make: SkyLazyScannerFactory) async -> SkyLazyOutcome {
        let library = FakeSkyLibrary(photos: SkyAlbumAssemblyFixture.photos)
        let store = FakeSkyRecordStore()
        let maker = SkyLazyClassifierMaker(library: library, steps: scene.makerSteps)
        let stoppedClock = SkyAlbumCoordinatorScript.clock
        let ports = SkyLazyScannerPorts(
            library: library, store: store, conditions: FakeSkyDeviceConditions(), policy: SkyAlbumCoordinatorScript.policy,
            now: { stoppedClock }, make: { try maker.make() }
        )
        let scanner = make(ports)
        var versions: [SkyLazyVersionResult] = []
        var ends: [SkyLazyStreamEnd] = []
        for step in scene.steps {
            switch step {
            case .version:
                do {
                    let version = try await scanner.classifierVersion()
                    versions.append(.version(version))
                } catch {
                    versions.append(.failed(error as? SkyAlbumError))
                }
            case .start:
                let stream = await scanner.start(kind: .initial, targets: SkyAlbumAssemblyFixture.photos)
                await ends.append(end(of: stream))
            }
        }
        let records = await (try? store.records(.all)) ?? []
        let recordVersions = records.map { record -> SkyClassifierVersion? in
            if case let .judged(_, version) = record.outcome {
                return version
            }
            return nil
        }
        return SkyLazyOutcome(
            makeCount: maker.callCount, versions: versions, streamEnds: ends, recordVersions: recordVersions,
            madeOnMainThread: maker.calledOnMainThread
        )
    }

    /// 流れを閉じるまで読み、終わりを返す（上限の時間までに閉じなければ手放して stillOpen）
    private static func end(of stream: AsyncStream<SkyScanProgress>) async -> SkyLazyStreamEnd {
        let box = SkyLazyPhaseBox()
        let closed = SkyAlbumCoordinatorSignal()
        let reader = Task {
            for await progress in stream {
                box.record(progress.phase)
            }
            box.close()
            closed.fire()
        }
        await closed.wait(upTo: SkyAlbumCoordinatorScript.streamTimeoutSeconds)
        let end = box.end
        if end == .stillOpen {
            reader.cancel()
        }
        return end
    }
}

// MARK: - B 場面（組み立ての段）

/// 組み立ての口の形（本物は SkyAlbumAssembly.coordinator。陽性対照は壊した組み立て）
typealias SkyAssemblyFactory = @MainActor (SkyAlbumConfiguration, SkyAlbumAssemblyParts) -> SkyAlbumCoordinator

/// B 場面の手
enum SkyAssemblyStep: Equatable {
    case reload
    case becameActive
    case open
    case setEnabled(Bool)
    case scan(SkyScanKind)
    /// 選択なしで確定する（空の写真を渡す）
    case apply
    /// 件数の画面の添え物を読む（タスク15.5。返り値は係の台本 EX 場面で見る）
    case readDetails
}

/// B 場面で見る項目（破れの文に出す名前）
enum SkyAssemblyItem: String, CaseIterable {
    case listReads = "一覧を読んだ回数"
    case readOnMainThread = "主スレッド"
    case recordVersions = "記録の版"
    case titleCalls = "名前の呼び出し"
    case albumTitle = "アルバムの名前"
}

/// B 場面の結果（と期待）
struct SkyAssemblyOutcome: Equatable {
    /// Vision のラベルの一覧を読んだ回数
    let listReads: Int
    /// 主スレッドで一覧を読んだことがあるか
    let readOnMainThread: Bool
    /// 場面の後の記録の版（識別子の順。未処理は nil）
    let recordVersions: [SkyClassifierVersion?]
    /// 偽物の写真ライブラリに来た、名前で探す・作るの呼び出し（来た順）
    let titleCalls: [FakeSkyLibraryCall]
    /// 係の albumTitle（写真アプリでの今の名前）
    let albumTitle: String?
}

/// B 場面の 1 つ
struct SkyAssemblyScene {
    let code: String
    let title: String
    /// はじめの状態の行（既定は、本機能を使ったことのない端末・タスク15.5）
    var storeState: SkyAlbumStoreState = .initial
    /// はじめの写真の記録（既定は無し・タスク15.5）
    var records: [SkyPhotoRecord] = []
    let steps: [SkyAssemblyStep]
    let expected: SkyAssemblyOutcome

    /// 破れの文に出す名前
    var label: String {
        "\(code) \(title)"
    }
}

/// B 場面の台本（場面の表と流し手）
enum SkyAssemblyScript {
    /// 本物の組み立ての口（shared と同じ口）
    static let real: SkyAssemblyFactory = { configuration, parts in
        SkyAlbumAssembly.coordinator(configuration: configuration, parts: parts)
    }

    private static let built = SkyAlbumAssemblyFixture.builtVersion

    /// 全部の場面（B1〜B3。B4・B5 はタスク15.5 で足した）
    static let allScenes: [SkyAssemblyScene] = [
        // B1（A1）作って、読み直し・復帰・開いたとき・ON・OFF：Vision の一覧を読まない
        SkyAssemblyScene(
            code: "B1", title: "作っただけでは読まない",
            steps: [.reload, .becameActive, .open, .setEnabled(true), .open, .setEnabled(false)],
            expected: SkyAssemblyOutcome(listReads: 0, readOnMainThread: false, recordVersions: [], titleCalls: [], albumTitle: nil)
        ),
        // B2（A2）ON・初回スキャン・新しい写真のスキャン：一覧を読むのは 1 回だけ。記録の版は組んだ判定の版
        SkyAssemblyScene(
            code: "B2", title: "初めてのスキャンで 1 回だけ読む",
            steps: [.setEnabled(true), .scan(.initial), .scan(.newPhotos)],
            expected: SkyAssemblyOutcome(
                listReads: 1, readOnMainThread: false, recordVersions: [built, built], titleCalls: [], albumTitle: nil
            )
        ),
        // B3（A5）ON・初回スキャン・確定：設定の名前で探して作る
        SkyAssemblyScene(
            code: "B3", title: "出口は設定の名前で作る",
            steps: [.setEnabled(true), .scan(.initial), .apply],
            expected: SkyAssemblyOutcome(
                listReads: 1, readOnMainThread: false, recordVersions: [built, built],
                titleCalls: [.albums(titled: "見本の名前"), .createAlbum(titled: "見本の名前")], albumTitle: "見本の名前"
            )
        ),
        // B4（15.5 の問1）起動し直した、初回スキャン済みの端末で添え物を 2 回読む：スキャンをしなくても一覧を 1 回だけ、
        //   主スレッドの外で読む（版を知るために判定を組む）。記録は書き換えない
        SkyAssemblyScene(
            code: "B4", title: "初回スキャン済みで添え物を読む",
            storeState: SkyAlbumCoordinatorOpenScript.onState, records: [SkyFixture.record(1, SkyFixture.judged(.sky))],
            steps: [.readDetails, .readDetails],
            expected: SkyAssemblyOutcome(
                listReads: 1, readOnMainThread: false, recordVersions: [SkyFixture.currentVersion], titleCalls: [], albumTitle: nil
            )
        ),
        // B5（A1・15.5 の問1 の裏）使ったことのない端末・初回スキャンの前・OFF で添え物を読む：一覧を読まない
        SkyAssemblyScene(
            code: "B5", title: "初回スキャンの前は添え物でも読まない",
            steps: [.readDetails, .setEnabled(true), .readDetails, .setEnabled(false), .readDetails],
            expected: SkyAssemblyOutcome(listReads: 0, readOnMainThread: false, recordVersions: [], titleCalls: [], albumTitle: nil)
        ),
    ]

    /// 場面を順に流し、期待と違った項目の破れを、場面の順・項目の順に返す（空なら守れている）
    @MainActor
    static func problems(_ scenes: [SkyAssemblyScene], _ make: SkyAssemblyFactory) async -> [String] {
        var found: [String] = []
        for scene in scenes {
            let outcome = await run(scene, make)
            let expected = scene.expected
            for item in SkyAssemblyItem.allCases {
                let differs = switch item {
                case .listReads: outcome.listReads != expected.listReads
                case .readOnMainThread: outcome.readOnMainThread != expected.readOnMainThread
                case .recordVersions: outcome.recordVersions != expected.recordVersions
                case .titleCalls: outcome.titleCalls != expected.titleCalls
                case .albumTitle: outcome.albumTitle != expected.albumTitle
                }
                if differs {
                    found.append(line(scene, item))
                }
            }
        }
        return found
    }

    /// 破れの文
    static func line(_ scene: SkyAssemblyScene, _ item: SkyAssemblyItem) -> String {
        "\(scene.label)・\(item.rawValue)：期待と違う"
    }

    /// 1 つの場面を組んで流す（組み立ては主スレッドの上＝shared と同じ）
    @MainActor
    private static func run(_ scene: SkyAssemblyScene, _ make: SkyAssemblyFactory) async -> SkyAssemblyOutcome {
        let library = FakeSkyLibrary(photos: SkyAlbumAssemblyFixture.photos)
        let store = FakeSkyRecordStore(records: scene.records, state: scene.storeState)
        let vision = SkyAlbumAssemblyVision()
        let log = SkyAlbumCoordinatorEventLog()
        let parts = SkyAlbumAssemblyParts(
            permission: library, store: store, reader: library, albums: library, history: library,
            conditions: FakeSkyDeviceConditions(), vision: vision, makeCoverageProvider: { SkyAlbumAssemblyCoverage() },
            notificationCenter: NotificationCenter(), logEvent: { log.append($0) }, recordError: { log.appendLine($0, count: $1) }
        )
        let coordinator = make(SkyAlbumAssemblyFixture.configuration, parts)
        for step in scene.steps {
            switch step {
            case .reload:
                await coordinator.reloadState()
            case .becameActive:
                await coordinator.handleBecameActive().value
            case .open:
                await coordinator.refreshOnOpen().value
            case let .setEnabled(enabled):
                await coordinator.setEnabled(enabled)
            case let .scan(kind):
                await coordinator.startScan(kind).value
            case .apply:
                _ = await coordinator.apply([:], albumChoice: nil)
            case .readDetails:
                _ = await coordinator.overviewDetails()
            }
        }
        let records = await (try? store.records(.all)) ?? []
        let recordVersions = records.map { record -> SkyClassifierVersion? in
            if case let .judged(_, version) = record.outcome {
                return version
            }
            return nil
        }
        let titleCalls = library.calls.filter { call in
            switch call {
            case .albums, .createAlbum:
                true
            default:
                false
            }
        }
        return SkyAssemblyOutcome(
            listReads: vision.listReadCount, readOnMainThread: vision.readOnMainThread, recordVersions: recordVersions,
            titleCalls: titleCalls, albumTitle: coordinator.albumTitle
        )
    }
}

// MARK: - J 場面（係の段）

/// J 場面で見る項目（破れの文に出す名前）
enum SkyClassifierFailureItem: String, CaseIterable {
    case state = "状態"
    case record = "記録"
    case calls = "呼び出し"
    case events = "計測"
    case lines = "ログの行"
    case lastScan = "最後の回"
    case listReads = "一覧を読んだ回数"
}

/// J 場面の結果（と期待）
struct SkyClassifierFailureOutcome {
    let state: SkyAlbumFeatureState
    let record: SkyAlbumCoordinatorRecordTrace
    let calls: [FakeSkyLibraryCall]
    let events: [SkyAlbumEvent]
    let lines: [SkyAlbumCoordinatorLogLine]
    let lastScan: SkyScanProgress?
    let listReads: Int
}

/// J 場面の 1 つ
struct SkyClassifierFailureScene {
    let code: String
    let title: String
    /// 偽物の Vision が、はじめの何回の一覧の読みで投げるか
    let visionFailures: Int
    /// 係に流すスキャンの種類（順に。どれも終わりまで待つ）
    let scans: [SkyScanKind]
    let expected: SkyClassifierFailureOutcome

    /// 破れの文に出す名前
    var label: String {
        "\(code) \(title)"
    }
}

/// J 場面の台本（場面の表と流し手）。係は本物（SkyAlbumCoordinatorScript.real）か、陽性対照の壊した係
enum SkyClassifierFailureScript {
    private typealias Script = SkyAlbumCoordinatorScript

    /// ON・基準は全写真・印なし・初回スキャンの前の状態の行
    private static let onState = Script.on(.authorized)

    /// 偽物の写真ライブラリのはじめの印（ライブラリが変わるまで t0）
    private static let token0 = SkyChangeToken(archived: Data("t0".utf8))

    /// onState に、はじめの印を書いたもの
    private static let tokenState: SkyAlbumStoreState = {
        var value = onState
        value.changeToken = token0
        return value
    }()

    /// tokenState に、初回スキャン済みを立てたもの
    private static let completedState: SkyAlbumStoreState = {
        var value = tokenState
        value.initialScanCompleted = true
        return value
    }()

    /// スキャンが書いた記録（空・高信頼度でない・組んだ判定の版・スキャンの時計の時刻）
    private static func scanned(_ number: Int) -> SkyPhotoRecord {
        SkyFixture.record(
            number,
            .judged(SkyClassification(verdict: .sky, isHighConfidence: false), SkyAlbumAssemblyFixture.builtVersion),
            updatedAt: Script.clock
        )
    }

    /// 判定用の画像の取り出しの呼び出し（長辺は設定の 768・縮小版は係の台本の進め方で許さない）
    private static func fetch(_ number: Int) -> FakeSkyLibraryCall {
        .classificationImage(SkyFixture.photo(number), longSide: 768, acceptsDegraded: false)
    }

    /// 全部の場面（J1〜J2）
    static let allScenes: [SkyClassifierFailureScene] = [
        // J1（A3）初回・印なし・印が読める・組めない：記録に何も書かず、印も読まない。表示は初回スキャンの前のまま。
        // 止まった理由を最後の回に残し、送るのは sky_album_error（unknown）とログの行（件数 0）だけ
        SkyClassifierFailureScene(
            code: "J1", title: "初回で判定を組めない", visionFailures: 1, scans: [.initial],
            expected: SkyClassifierFailureOutcome(
                state: .readyForInitialScan,
                record: Script.trace([], attempts: 0, state: onState, records: []),
                calls: [], events: [.error(.unknown)],
                lines: [SkyAlbumCoordinatorLogLine(error: .classifierUnavailable, count: 0)],
                lastScan: SkyScanProgress(
                    kind: .initial, total: 0, judged: 0, sky: 0, hold: 0, nonSky: 0, pending: [:],
                    phase: .stopped(.classifierUnavailable)
                ),
                listReads: 1
            )
        ),
        // J2（A4）1 回目は組めない、2 回目は組める：2 回目は組み直して、印を書いてから回し終える
        SkyClassifierFailureScene(
            code: "J2", title: "組めなかった後にもう一度始める", visionFailures: 1, scans: [.initial, .initial],
            expected: SkyClassifierFailureOutcome(
                state: .idle(
                    SkyRecordCounts(
                        sky: 2, hold: 0, nonSky: 0, awaitingReview: 2, added: 0, autoAdded: 0, excluded: 0, pending: [:]
                    )
                ),
                record: Script.trace(
                    [tokenState, nil, completedState], attempts: 3, state: completedState, records: [scanned(1), scanned(2)]
                ),
                calls: [.currentToken, .scanTargets(Script.scope), fetch(1), fetch(2)],
                events: [
                    .error(.unknown),
                    .scanStarted(kind: .initial, totalCount: 2),
                    .scanFinished(
                        kind: .initial, result: .completed, skyCount: 2, holdCount: 0, nonSkyCount: 0, pendingCount: 0,
                        msPerPhoto: SkyAlbumMsPerPhoto(elapsedMilliseconds: 200, judgedCount: 2)
                    ),
                ],
                lines: [SkyAlbumCoordinatorLogLine(error: .classifierUnavailable, count: 0)],
                lastScan: SkyScanProgress(
                    kind: .initial, total: 2, judged: 2, sky: 2, hold: 0, nonSky: 0, pending: [:], phase: .completed
                ),
                listReads: 2
            )
        ),
    ]

    /// 場面を順に係へ流し、期待と違った項目の破れを、場面の順・項目の順に返す（空なら守れている）
    @MainActor
    static func problems(_ scenes: [SkyClassifierFailureScene], _ make: SkyAlbumCoordinatorFactory) async -> [String] {
        var found: [String] = []
        for scene in scenes {
            let outcome = await run(scene, make)
            let expected = scene.expected
            for item in SkyClassifierFailureItem.allCases {
                let differs = switch item {
                case .state: outcome.state != expected.state
                case .record: outcome.record != expected.record
                case .calls: outcome.calls != expected.calls
                case .events: outcome.events != expected.events
                case .lines: outcome.lines != expected.lines
                case .lastScan: outcome.lastScan != expected.lastScan
                case .listReads: outcome.listReads != expected.listReads
                }
                if differs {
                    found.append(line(scene, item))
                }
            }
        }
        return found
    }

    /// 破れの文
    static func line(_ scene: SkyClassifierFailureScene, _ item: SkyClassifierFailureItem) -> String {
        "\(scene.label)・\(item.rawValue)：期待と違う"
    }

    /// 1 つの場面を組んで流す。スキャンの組む口は、設定の makeClassifier に Vision の段の偽物を渡したもの
    @MainActor
    private static func run(_ scene: SkyClassifierFailureScene, _ make: SkyAlbumCoordinatorFactory) async -> SkyClassifierFailureOutcome {
        let library = FakeSkyLibrary(photos: Script.scanPhotos)
        let store = FakeSkyRecordStore(state: onState)
        let vision = SkyAlbumAssemblyVision(failures: scene.visionFailures)
        let settings = SkyAlbumAssemblyFixture.configuration.classifier
        let stoppedClock = Script.clock
        let scanner = SkyPhotoScanner(
            reader: library,
            makeClassifier: { try settings.makeClassifier(vision: vision, coverageProvider: SkyAlbumAssemblyCoverage()) },
            store: store, conditions: FakeSkyDeviceConditions(), policy: Script.policy, now: { stoppedClock }
        )
        let log = SkyAlbumCoordinatorEventLog()
        let parts = Script.parts(
            library: library, store: store, scanner: scanner, conditions: FakeSkyDeviceConditions(),
            notificationCenter: NotificationCenter(), log: log
        )
        let coordinator = make(parts)
        for kind in scene.scans {
            await coordinator.startScan(kind).value
        }
        return await SkyClassifierFailureOutcome(
            state: coordinator.state,
            record: .of(store),
            calls: library.calls,
            events: log.events,
            lines: log.lines,
            lastScan: coordinator.lastScan,
            listReads: vision.listReadCount
        )
    }
}

// MARK: - 本物の確かめ

final class SkyAlbumAssemblyTests: XCTestCase {
    /// Y1〜Y5：判定は初めて要るときに 1 回だけ、主スレッドの外で組み、組めなかったら覚えない。
    /// 始めるときに組めなければ、止まったを 1 つ流して閉じ、次に始めたら組み直す（要件10.16）
    func testLazyScannerScriptHolds() async {
        let scenes = SkyLazyScannerScript.allScenes
        let problems = await SkyLazyScannerScript.problems(scenes, SkyLazyScannerScript.real)
        XCTAssertEqual(SkyRuleTable.holdProblems(labels: scenes.map(\.code), problems: problems), [])
    }

    /// B1〜B3：本番の組み立ての口は、作るときも読み直し・復帰・開いたとき・ON・OFF でも Vision の一覧を読まず、
    /// 初めてのスキャンで 1 回だけ主スレッドの外で読む。出口は設定の名前で作る（要件8.2・要件10.16）。
    /// B4・B5（タスク15.5）：件数の画面の添え物を読むときは、初回スキャン済みの端末でだけ、主スレッドの外で 1 回だけ読む
    func testAssemblyScriptHolds() async {
        let scenes = SkyAssemblyScript.allScenes
        let problems = await SkyAssemblyScript.problems(scenes, SkyAssemblyScript.real)
        XCTAssertEqual(SkyRuleTable.holdProblems(labels: scenes.map(\.code), problems: problems), [])
    }

    /// J1〜J2：判定を組めなかった回は、記録に何も書かず、表示を storeUnavailable にせず、止まった理由を最後の回に残し、
    /// sky_album_error（unknown）とログの行だけを送る。もう一度始めると組み直してスキャンする（2026-12-04 の利用者の決定）
    func testClassifierFailureScriptHolds() async {
        let scenes = SkyClassifierFailureScript.allScenes
        let problems = await SkyClassifierFailureScript.problems(scenes, SkyAlbumCoordinatorScript.real)
        XCTAssertEqual(SkyRuleTable.holdProblems(labels: scenes.map(\.code), problems: problems), [])
    }
}
