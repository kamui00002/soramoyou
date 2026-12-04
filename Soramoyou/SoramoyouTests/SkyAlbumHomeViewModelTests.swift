//
//  SkyAlbumHomeViewModelTests.swift ⭐️
//  SoramoyouTests
//
//  空写真の自動アルバムの最初の画面の状態（SkyAlbumHomeViewModel）のテスト（Kiro sky-photo-auto-album タスク15.1 の後半・
//  タスク15.2・要件3.2・3.3・3.5・3.6・4.1・4.2・4.4・4.6・4.7・4.9・4.10・2026-12-04 の問2・問3・2026-12-05 の問1）
//
//  - 台本は N 場面（N1〜N14。N7〜N14 はタスク15.2 で足し、N2 の期待を理由の画面に直した）。偽物の写真ライブラリと記録で
//    組んだ本物の係に、ViewModel を載せて流し、場面ごとに決めた項目を見て、期待と違った項目の破れを「場面・項目：期待と違う」で
//    返す。本物では破れが空になることを見る（SkyRuleTable.holdProblems を通す）。期待は直に書く（本物と同じ計算で作らない）
//  - 許可の表（タスク15.2）：P 行（P1〜P5）は、係の needsPermission(許可の状態) をどの画面にするか。C 行（C1〜C4）は、
//    許可の画面の種類ごとの中身（題・文・操作）。N 場面は表示の種類だけを見るので、画面の中身（どの理由を出すか・
//    設定アプリの操作や「続ける」を出すか）はこの表でだけ確かめる。期待は直に書く
//  - 見るのは、表示（開いた直後・読みの途中・読み終えた後・操作の後）と名前・アルバムを読んだ回数・許可を求めた回数。
//    表示は ViewModel の持ち物（@Published）を読む。係の変化が購読で届かないと、操作の後の表示が変わらずに赤になる
//  - 「開いた直後」は open を呼んだ直後（主スレッドを手放す前）の表示。「読みの途中」は、開いたときの読みが終わっていないことを
//    偽物で保証してから読む表示（N3＝出口がアルバムを読むところで止める／N4＝開いたときの読みが、取り出しの前で止めた
//    スキャンの後ろに並ぶ）。どちらも、止めている間に主スレッドを手放してから読む
//  - 前提（N4）：スキャンを止めた後、係がスキャン中を写すまで待ってから ViewModel を作る（係の写しは流れの値より遅れて
//    主スレッドに乗るため。タスク14.3 のテストの揺れの直しと同じ考え）。写せなければ「前提」の項目が赤になる
//  - 陽性対照は SkyAlbumHomeViewModelPositiveControlTests（壊した ViewModel の写し）
//  - 限り：画面（SwiftUI の body）・説明の並び・設定画面の区画・「設定アプリを開く」で設定アプリが開くか・OS の許可の画面は、
//    このテストでは流れない（シミュレーターで見る）。
//    off 以外の状態のうち、場面で通すのは idle・needsPermission（未決定・限定・拒否・制限）・readyForInitialScan・scanning だけ
//    （albumMissing・storeUnavailable は、決め方の関数で readyForInitialScan などと同じ枝〔仮の表示〕だが、流していない）。
//    needsPermission(全写真) は係が出さないので、P5 の表だけで見る（場面では流れない）
//

import Foundation
@testable import Soramoyou
import XCTest

// MARK: - 画面の口

/// 最初の画面の状態の口（本物の ViewModel と、陽性対照の壊した ViewModel を、同じ台本に流す・タスク15.1）
@MainActor
protocol SkyAlbumHomeModelUnderTest: AnyObject {
    /// 今出すもの
    var display: SkyAlbumHomeViewModel.Display { get }
    /// 名前の文に渡すアルバムの名前
    var albumName: String { get }
    /// 画面を開いた
    @discardableResult
    func open() -> Task<Void, Never>
    /// 「オンにする」
    func enable() async
    /// 「続ける」（タスク15.2）
    func continueToPermission() async
    /// 「オフにする」
    func disable() async
}

extension SkyAlbumHomeViewModel: SkyAlbumHomeModelUnderTest {}

/// ViewModel を作る関数の形（係と、設定の決まった名前を受け取る）
typealias SkyAlbumHomeModelFactory = @MainActor (_ coordinator: SkyAlbumCoordinator, _ configuredAlbumTitle: String)
    -> any SkyAlbumHomeModelUnderTest

// MARK: - 場面の型

/// N 場面の前置き（ViewModel を作る前に、係にさせておくこと）
enum SkyAlbumHomePreparation: Equatable {
    /// 何もしない（作った直後の係＝off・まだ何も読んでいない）
    case none
    /// 再スキャンを始め、1 枚目の取り出しの前で止め、係がスキャン中を写すまで待つ。
    /// 開いたときの読みは、このスキャンの後ろに並ぶ（「読みの途中」を読んでから放す）
    case scanHeld
}

/// N 場面の操作（読み終えた後に、順に流す）
enum SkyAlbumHomeAction: Equatable {
    /// 「オンにする」
    case enable
    /// 「続ける」（タスク15.2）
    case continuePermission
    /// 「オフにする」
    case disable
}

/// N 場面で見る項目（破れの文に出す名前）
enum SkyAlbumHomeItem: String, CaseIterable {
    case premise = "前提"
    case atOpen = "開いた直後"
    case midRead = "読みの途中"
    case afterLoad = "読み終えた後"
    case afterActions = "操作の後"
    case albumName = "名前"
    case albumReads = "アルバムを読んだ回数"
    case permissionRequests = "許可を求めた回数"
}

/// N 場面の結果（と期待）
struct SkyAlbumHomeOutcome: Equatable {
    /// 前置きが整ったか（scanHeld：係がスキャン中のときに ViewModel を作れた。none：いつも true）
    let premise: Bool
    /// open を呼んだ直後の表示
    let atOpen: SkyAlbumHomeViewModel.Display
    /// 開いたときの読みが終わっていない間の表示（読みを止めた場面だけ。ほかは nil）
    let midRead: SkyAlbumHomeViewModel.Display?
    /// 開いたときの読みが終わった後の表示
    let afterLoad: SkyAlbumHomeViewModel.Display
    /// 操作ごとの、終わった後の表示（操作の順）
    let afterActions: [SkyAlbumHomeViewModel.Display]
    /// 場面の後の名前
    let albumName: String
    /// 偽物の写真ライブラリがアルバムを読まれた回数（係の refreshOnOpen が出口の準備でアルバムを読む）
    let albumReads: Int
    /// 偽物の写真ライブラリが全写真の許可を求められた回数
    let permissionRequests: Int
}

/// N 場面の 1 つ
struct SkyAlbumHomeScene {
    let code: String
    let title: String
    /// 全写真の許可の状態
    let authorization: SkyLibraryAuthorization
    /// はじめの状態の行
    let storeState: SkyAlbumStoreState
    /// 写真アプリにある専用アルバム（a01）の名前。nil ならアルバムを作らない
    let albumTitle: String?
    /// 前置き
    let preparation: SkyAlbumHomePreparation
    /// 開いたときの読みのうち、出口がアルバムを読むところで止めるか（止めている間の表示を「読みの途中」で見る）
    let holdsAlbumRead: Bool
    /// open を呼ぶ回数（2 回目からは、1 回目の直後に続けて呼ぶ）
    let opens: Int
    /// 読み終えた後に流す操作
    let actions: [SkyAlbumHomeAction]
    /// 全写真の許可を求めたときの答え（未決定のときだけ使う。既定は偽物と同じ全写真・タスク15.2）
    var requestResult: SkyLibraryAuthorization = .authorized
    let expected: SkyAlbumHomeOutcome

    /// 破れの文に出す名前
    var label: String {
        "\(code) \(title)"
    }
}

// MARK: - 台本

/// N 場面の台本（場面の表と流し手・タスク15.1 の後半）
enum SkyAlbumHomeScript {
    private typealias Script = SkyAlbumCoordinatorScript
    private typealias OpenScript = SkyAlbumCoordinatorOpenScript

    /// 本物の ViewModel
    static let real: SkyAlbumHomeModelFactory = { coordinator, configuredAlbumTitle in
        SkyAlbumHomeViewModel(coordinator: coordinator, configuredAlbumTitle: configuredAlbumTitle)
    }

    /// 写真アプリで変えられた名前（決まった名前と違える）
    static let renamedTitle = OpenScript.renamedTitle

    /// 設定の決まった名前（ViewModel に渡す）
    static let decidedTitle = Script.albumTitle

    /// 全部の場面（N1〜N6）
    static let allScenes: [SkyAlbumHomeScene] = [
        // N1（問3）記録の無い端末で開く：読み終えるまで読み込み中、読み終えたら説明（既定は OFF・要件3.2・3.3）
        SkyAlbumHomeScene(
            code: "N1", title: "記録の無い端末で開く", authorization: .notDetermined, storeState: .initial, albumTitle: nil,
            preparation: .none, holdsAlbumRead: false, opens: 1, actions: [],
            expected: SkyAlbumHomeOutcome(
                premise: true, atOpen: .loading, midRead: nil, afterLoad: .intro, afterActions: [], albumName: decidedTitle,
                albumReads: 0, permissionRequests: 0
            )
        ),
        // N2（要件3.5・4.1・タスク15.2 で期待を直した）未決定の端末で、説明で「オンにする」：許可の理由の画面になる。
        // 許可はまだ求めない（求めるのは「続ける」だけ）
        SkyAlbumHomeScene(
            code: "N2", title: "説明でオンにする", authorization: .notDetermined, storeState: .initial, albumTitle: nil,
            preparation: .none, holdsAlbumRead: false, opens: 1, actions: [.enable],
            expected: SkyAlbumHomeOutcome(
                premise: true, atOpen: .loading, midRead: nil, afterLoad: .intro, afterActions: [.permission(.rationale)],
                albumName: decidedTitle, albumReads: 0, permissionRequests: 0
            )
        ),
        // N3（問3・名前）ON の端末で開き、アルバムを読むところで止める：止めている間も読み込み中（off のまま・まだ読んでいない）。
        // 読み終えたら仮の表示で、名前は写真アプリでの今の名前
        SkyAlbumHomeScene(
            code: "N3", title: "ON の端末で開いて読みを止める", authorization: .authorized, storeState: OpenScript.onState,
            albumTitle: renamedTitle, preparation: .none, holdsAlbumRead: true, opens: 1, actions: [],
            expected: SkyAlbumHomeOutcome(
                premise: true, atOpen: .loading, midRead: .loading, afterLoad: .provisional, afterActions: [],
                albumName: renamedTitle, albumReads: 1, permissionRequests: 0
            )
        ),
        // N4（問3）スキャン中に開く：係がもう off 以外なので、開いたときの読み（スキャンの後ろに並ぶ）を待たずに仮の表示
        SkyAlbumHomeScene(
            code: "N4", title: "スキャン中に開く", authorization: .authorized, storeState: OpenScript.onState,
            albumTitle: renamedTitle, preparation: .scanHeld, holdsAlbumRead: false, opens: 1, actions: [],
            expected: SkyAlbumHomeOutcome(
                premise: true, atOpen: .provisional, midRead: .provisional, afterLoad: .provisional, afterActions: [],
                albumName: renamedTitle, albumReads: 1, permissionRequests: 0
            )
        ),
        // N5（問2・問3・要件3.6）ON の端末で開いて「オフにする」：説明に戻る（読み込み中に戻らない）。名前は残る
        SkyAlbumHomeScene(
            code: "N5", title: "仮の表示でオフにする", authorization: .authorized, storeState: OpenScript.onState,
            albumTitle: renamedTitle, preparation: .none, holdsAlbumRead: false, opens: 1, actions: [.disable],
            expected: SkyAlbumHomeOutcome(
                premise: true, atOpen: .loading, midRead: nil, afterLoad: .provisional, afterActions: [.intro],
                albumName: renamedTitle, albumReads: 1, permissionRequests: 0
            )
        ),
        // N6（タスク14.4 の申し送り）続けて 2 回開く：係の refreshOnOpen は 1 回だけ（アルバムを読むのは 1 回）
        SkyAlbumHomeScene(
            code: "N6", title: "続けて 2 回開く", authorization: .authorized, storeState: OpenScript.onState,
            albumTitle: renamedTitle, preparation: .none, holdsAlbumRead: false, opens: 2, actions: [],
            expected: SkyAlbumHomeOutcome(
                premise: true, atOpen: .loading, midRead: nil, afterLoad: .provisional, afterActions: [],
                albumName: renamedTitle, albumReads: 1, permissionRequests: 0
            )
        ),
        // N7〜N14 はタスク15.2（許可の画面）。N13 のほかは記録の無い端末で始めるので、開いたときは置き場が無く、
        // off のまま説明になる（タスク15.1 の問7 の直しのまま）
        // N7（要件4.1・4.2）オン→理由の画面で「続ける」→全写真を許可：仮の表示（初回スキャンの前）。求めたのは 1 回
        SkyAlbumHomeScene(
            code: "N7", title: "続けるで全写真を許可", authorization: .notDetermined, storeState: .initial,
            albumTitle: nil, preparation: .none, holdsAlbumRead: false, opens: 1, actions: [.enable, .continuePermission],
            requestResult: .authorized,
            expected: SkyAlbumHomeOutcome(
                premise: true, atOpen: .loading, midRead: nil, afterLoad: .intro,
                afterActions: [.permission(.rationale), .provisional], albumName: decidedTitle, albumReads: 0,
                permissionRequests: 1
            )
        ),
        // N8（要件4.6・4.7）オン→「続ける」→限定を選ぶ：限定の画面。求めたのは 1 回
        SkyAlbumHomeScene(
            code: "N8", title: "続けるで限定を選ぶ", authorization: .notDetermined, storeState: .initial,
            albumTitle: nil, preparation: .none, holdsAlbumRead: false, opens: 1, actions: [.enable, .continuePermission],
            requestResult: .limited,
            expected: SkyAlbumHomeOutcome(
                premise: true, atOpen: .loading, midRead: nil, afterLoad: .intro,
                afterActions: [.permission(.rationale), .permission(.limited)], albumName: decidedTitle, albumReads: 0,
                permissionRequests: 1
            )
        ),
        // N9（要件4.9）オン→「続ける」→許可しない：拒否の画面。求めたのは 1 回
        SkyAlbumHomeScene(
            code: "N9", title: "続けるで許可しない", authorization: .notDetermined, storeState: .initial,
            albumTitle: nil, preparation: .none, holdsAlbumRead: false, opens: 1, actions: [.enable, .continuePermission],
            requestResult: .denied,
            expected: SkyAlbumHomeOutcome(
                premise: true, atOpen: .loading, midRead: nil, afterLoad: .intro,
                afterActions: [.permission(.rationale), .permission(.denied)], albumName: decidedTitle, albumReads: 0,
                permissionRequests: 1
            )
        ),
        // N10（要件4.6・4.7）限定の端末でオン：理由の画面を出さず限定の画面。求めない
        SkyAlbumHomeScene(
            code: "N10", title: "限定の端末でオンにする", authorization: .limited, storeState: .initial, albumTitle: nil,
            preparation: .none, holdsAlbumRead: false, opens: 1, actions: [.enable],
            expected: SkyAlbumHomeOutcome(
                premise: true, atOpen: .loading, midRead: nil, afterLoad: .intro, afterActions: [.permission(.limited)],
                albumName: decidedTitle, albumReads: 0, permissionRequests: 0
            )
        ),
        // N11（要件4.9）拒否の端末でオン：拒否の画面。求めない
        SkyAlbumHomeScene(
            code: "N11", title: "拒否の端末でオンにする", authorization: .denied, storeState: .initial, albumTitle: nil,
            preparation: .none, holdsAlbumRead: false, opens: 1, actions: [.enable],
            expected: SkyAlbumHomeOutcome(
                premise: true, atOpen: .loading, midRead: nil, afterLoad: .intro, afterActions: [.permission(.denied)],
                albumName: decidedTitle, albumReads: 0, permissionRequests: 0
            )
        ),
        // N12（要件4.10）制限の端末でオン：制限の画面。求めない
        SkyAlbumHomeScene(
            code: "N12", title: "制限の端末でオンにする", authorization: .restricted, storeState: .initial, albumTitle: nil,
            preparation: .none, holdsAlbumRead: false, opens: 1, actions: [.enable],
            expected: SkyAlbumHomeOutcome(
                premise: true, atOpen: .loading, midRead: nil, afterLoad: .intro, afterActions: [.permission(.restricted)],
                albumName: decidedTitle, albumReads: 0, permissionRequests: 0
            )
        ),
        // N13（要件4.4・設計の「ON・未決定」）ON・未決定の端末で開く（プライバシーのリセットの後など）：読み終えたら理由の画面。
        // 開いただけでは求めない。全写真でないので、開いたときにアルバムを読まない（名前は設定の決まった名前）
        SkyAlbumHomeScene(
            code: "N13", title: "ON・未決定の端末で開く", authorization: .notDetermined, storeState: OpenScript.onState,
            albumTitle: renamedTitle, preparation: .none, holdsAlbumRead: false, opens: 1, actions: [],
            expected: SkyAlbumHomeOutcome(
                premise: true, atOpen: .loading, midRead: nil, afterLoad: .permission(.rationale), afterActions: [],
                albumName: decidedTitle, albumReads: 0, permissionRequests: 0
            )
        ),
        // N14（要件3.6・2026-12-05 の問1）理由の画面で「オフにする」：説明に戻る。求めない
        SkyAlbumHomeScene(
            code: "N14", title: "理由の画面でオフにする", authorization: .notDetermined, storeState: .initial,
            albumTitle: nil, preparation: .none, holdsAlbumRead: false, opens: 1, actions: [.enable, .disable],
            expected: SkyAlbumHomeOutcome(
                premise: true, atOpen: .loading, midRead: nil, afterLoad: .intro,
                afterActions: [.permission(.rationale), .intro], albumName: decidedTitle, albumReads: 0,
                permissionRequests: 0
            )
        ),
    ]

    /// 場面を順に流し、期待と違った項目の破れを、場面の順・項目の順に返す（空なら守れている）
    @MainActor
    static func problems(_ scenes: [SkyAlbumHomeScene], _ make: SkyAlbumHomeModelFactory) async -> [String] {
        var found: [String] = []
        for scene in scenes {
            let outcome = await run(scene, make)
            let expected = scene.expected
            for item in SkyAlbumHomeItem.allCases {
                let differs = switch item {
                case .premise: outcome.premise != expected.premise
                case .atOpen: outcome.atOpen != expected.atOpen
                case .midRead: outcome.midRead != expected.midRead
                case .afterLoad: outcome.afterLoad != expected.afterLoad
                case .afterActions: outcome.afterActions != expected.afterActions
                case .albumName: outcome.albumName != expected.albumName
                case .albumReads: outcome.albumReads != expected.albumReads
                case .permissionRequests: outcome.permissionRequests != expected.permissionRequests
                }
                if differs {
                    found.append(line(scene, item))
                }
            }
        }
        return found
    }

    /// 破れの文
    static func line(_ scene: SkyAlbumHomeScene, _ item: SkyAlbumHomeItem) -> String {
        "\(scene.label)・\(item.rawValue)：期待と違う"
    }

    /// 1 つの場面を組んで流す（係も ViewModel も主スレッドの上で作り、主スレッドから呼ぶ）
    @MainActor
    private static func run(_ scene: SkyAlbumHomeScene, _ make: SkyAlbumHomeModelFactory) async -> SkyAlbumHomeOutcome {
        let library = FakeSkyLibrary(photos: Script.scanPhotos, authorization: scene.authorization)
        library.requestResult = scene.requestResult
        if let title = scene.albumTitle {
            // 最初に作るアルバムは a01（見本の状態の行のアルバムの ID と同じ）
            library.makeAlbum(titled: title)
        }
        let store = FakeSkyRecordStore(state: scene.storeState)
        let classifier = FakeSkyClassifier(library: library)
        classifier.fallback = SkyClassification(verdict: .sky, isHighConfidence: false)
        let conditions = FakeSkyDeviceConditions()
        // 止まった時計（スキャンが書き換える時刻）。@Sendable の中では値を写して使う
        let stoppedClock = Script.clock
        let scanner = SkyPhotoScanner(
            reader: library, classifier: classifier, store: store, conditions: conditions, policy: Script.policy,
            now: { stoppedClock }
        )
        let parts = Script.parts(
            library: library, store: store, scanner: scanner, conditions: conditions, notificationCenter: NotificationCenter(),
            log: SkyAlbumCoordinatorEventLog()
        )
        let coordinator = SkyAlbumCoordinator(
            permission: parts.permission, store: parts.store, scanner: parts.scanner, reader: parts.reader,
            history: parts.history, scope: parts.scope, conditions: parts.conditions, exit: parts.exit,
            notificationCenter: parts.notificationCenter, uptime: parts.uptime, now: parts.now, logEvent: parts.logEvent,
            recordError: parts.recordError
        )

        // 前置き：スキャンを取り出しの前で止め、係がスキャン中を写すまで待つ
        var premise = true
        let scanRelease = SkyAlbumCoordinatorSignal()
        var scanTask: Task<Void, Never>?
        if scene.preparation == .scanHeld {
            let reached = SkyAlbumCoordinatorSignal()
            library.setImageFetchHook { _, fetchNumber in
                guard fetchNumber == 1 else {
                    return
                }
                reached.fire()
                await scanRelease.wait(upTo: Script.streamTimeoutSeconds)
            }
            scanTask = coordinator.startScan(.rescan)
            await reached.wait(upTo: Script.waitSeconds)
            premise = await waitUntilScanning(coordinator, upTo: Script.waitSeconds)
        }

        // 開いたときの読みのうち、出口がアルバムを読むところで止める
        let albumReached = SkyAlbumCoordinatorSignal()
        let albumRelease = SkyAlbumCoordinatorSignal()
        if scene.holdsAlbumRead {
            library.setCallHook { call in
                guard case .album = call else {
                    return
                }
                albumReached.fire()
                await albumRelease.wait(upTo: Script.streamTimeoutSeconds)
            }
        }

        let model = make(coordinator, decidedTitle)
        var openTasks = [model.open()]
        // 開いた直後（主スレッドを手放す前）
        let atOpen = model.display
        for _ in 0 ..< max(scene.opens - 1, 0) {
            openTasks.append(model.open())
        }

        // 読みの途中（止めている間に主スレッドを手放してから読み、読んだら放す）
        var midRead: SkyAlbumHomeViewModel.Display?
        if scene.holdsAlbumRead {
            await albumReached.wait(upTo: Script.waitSeconds)
            midRead = model.display
            albumRelease.fire()
        } else if scene.preparation == .scanHeld {
            await Task.yield()
            midRead = model.display
            scanRelease.fire()
        }

        // 読み終えた後（開いたときの読みと、止めたスキャンの終わりを待つ）
        for task in openTasks {
            await SkyAlbumCoordinatorScanScript.wait(task, upTo: Script.streamTimeoutSeconds)
        }
        if let scanTask {
            await SkyAlbumCoordinatorScanScript.wait(scanTask, upTo: Script.streamTimeoutSeconds)
        }
        let afterLoad = model.display

        // 操作の後
        var afterActions: [SkyAlbumHomeViewModel.Display] = []
        for action in scene.actions {
            switch action {
            case .enable:
                await model.enable()
            case .continuePermission:
                await model.continueToPermission()
            case .disable:
                await model.disable()
            }
            afterActions.append(model.display)
        }

        library.setCallHook(nil)
        library.setImageFetchHook(nil)
        let calls = library.calls
        return SkyAlbumHomeOutcome(
            premise: premise,
            atOpen: atOpen,
            midRead: midRead,
            afterLoad: afterLoad,
            afterActions: afterActions,
            albumName: model.albumName,
            albumReads: calls.filter { call in
                if case .album = call { return true }
                return false
            }.count,
            permissionRequests: calls.filter { $0 == .requestFullAccess }.count
        )
    }

    /// 係がスキャン中を写すまで待つ（上限つき。写せたら true）
    ///
    /// スキャンは取り出しの前で止まっているので、待つ間に新しい値は流れない。待つ間に表示を変えうるのは、
    /// もう流れた値を係が写すことだけ（タスク14.3 のテストの揺れの直しと同じ考え）
    @MainActor
    private static func waitUntilScanning(_ coordinator: SkyAlbumCoordinator, upTo seconds: TimeInterval) async -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while true {
            if case .scanning = coordinator.state {
                return true
            }
            if Date() >= deadline {
                return false
            }
            // 待つ間は主スレッドを手放す（係が流れの値を写せるように）
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
    }
}

// MARK: - 許可の表（タスク15.2）

/// 表示の決め方の形（係の状態と、開いたときの読みが終わったかを受け取る）
typealias SkyAlbumHomeDisplayDecider = @MainActor (_ state: SkyAlbumFeatureState, _ hasLoaded: Bool)
    -> SkyAlbumHomeViewModel.Display

/// 許可の画面の中身の決め方の形
typealias SkyAlbumHomeContentDecider = @MainActor (_ kind: SkyAlbumHomeViewModel.PermissionDisplay)
    -> SkyAlbumHomeViewModel.PermissionContent

/// P 行：係の needsPermission(許可の状態) を、どの画面にするか
struct SkyAlbumHomePermissionDisplayRow {
    let code: String
    let title: String
    let authorization: SkyLibraryAuthorization
    let expected: SkyAlbumHomeViewModel.Display

    /// 破れの文に出す名前
    var label: String {
        "\(code) \(title)"
    }
}

/// C 行：許可の画面の種類ごとの中身
struct SkyAlbumHomePermissionContentRow {
    let code: String
    let title: String
    let kind: SkyAlbumHomeViewModel.PermissionDisplay
    let expected: SkyAlbumHomeViewModel.PermissionContent

    /// 破れの文に出す名前
    var label: String {
        "\(code) \(title)"
    }
}

/// C 行で見る項目（破れの文に出す名前）
enum SkyAlbumHomeContentItem: String, CaseIterable {
    case title = "題"
    case lines = "文"
    case actions = "操作"
}

/// 許可の表（P 行・C 行と流し手・タスク15.2）
enum SkyAlbumHomePermissionTable {
    /// 本物の表示の決め方
    static let realDisplay: SkyAlbumHomeDisplayDecider = { state, hasLoaded in
        SkyAlbumHomeViewModel.decideDisplay(state: state, hasLoaded: hasLoaded)
    }

    /// 本物の中身の決め方
    static let realContent: SkyAlbumHomeContentDecider = { kind in
        SkyAlbumHomeViewModel.permissionContent(kind)
    }

    /// P 行（P1〜P5）。全写真（P5）は、係が needsPermission にしないので場面では流れない（来たら仮の表示）
    static let displayRows: [SkyAlbumHomePermissionDisplayRow] = [
        // P1（要件4.1）未決定 → 理由の画面
        SkyAlbumHomePermissionDisplayRow(
            code: "P1", title: "未決定", authorization: .notDetermined, expected: .permission(.rationale)
        ),
        // P2（要件4.6）限定 → 限定の画面
        SkyAlbumHomePermissionDisplayRow(
            code: "P2", title: "限定", authorization: .limited, expected: .permission(.limited)
        ),
        // P3（要件4.9）拒否 → 拒否の画面
        SkyAlbumHomePermissionDisplayRow(
            code: "P3", title: "拒否", authorization: .denied, expected: .permission(.denied)
        ),
        // P4（要件4.10）制限 → 制限の画面
        SkyAlbumHomePermissionDisplayRow(
            code: "P4", title: "制限", authorization: .restricted, expected: .permission(.restricted)
        ),
        // P5（安全側）全写真 → 仮の表示（許可の画面を出さない）
        SkyAlbumHomePermissionDisplayRow(
            code: "P5", title: "全写真", authorization: .authorized, expected: .provisional
        ),
    ]

    /// C 行（C1〜C4）。4 つとも、最後に「オフにする」（2026-12-05 の問1）
    static let contentRows: [SkyAlbumHomePermissionContentRow] = [
        // C1（要件4.1・4.2・4.15）理由の画面：全写真が要る理由・「続ける」で許可の画面が出ること・ほかの機能は使えること。「続ける」
        SkyAlbumHomePermissionContentRow(
            code: "C1", title: "理由の画面", kind: .rationale,
            expected: SkyAlbumHomeViewModel.PermissionContent(
                title: .permissionRationaleTitle,
                lines: [.explanation(.explainFullAccess), .text(.permissionNextHint), .text(.permissionOptionalNote)],
                actions: [.continueToPermission, .disable]
            )
        ),
        // C2（要件4.6・4.7）限定：使えない理由・設定アプリでの変え方。「設定アプリを開く」
        SkyAlbumHomePermissionContentRow(
            code: "C2", title: "限定の画面", kind: .limited,
            expected: SkyAlbumHomeViewModel.PermissionContent(
                title: .unavailableTitle,
                lines: [.text(.limitedReason), .text(.settingsHowTo)],
                actions: [.openSettings, .disable]
            )
        ),
        // C3（要件4.9）拒否：使えない理由・設定アプリでの変え方。「設定アプリを開く」
        SkyAlbumHomePermissionContentRow(
            code: "C3", title: "拒否の画面", kind: .denied,
            expected: SkyAlbumHomeViewModel.PermissionContent(
                title: .unavailableTitle,
                lines: [.text(.deniedReason), .text(.settingsHowTo)],
                actions: [.openSettings, .disable]
            )
        ),
        // C4（要件4.10）制限：制限されていることだけ。設定アプリの操作も「続ける」も出さない
        SkyAlbumHomePermissionContentRow(
            code: "C4", title: "制限の画面", kind: .restricted,
            expected: SkyAlbumHomeViewModel.PermissionContent(
                title: .unavailableTitle,
                lines: [.text(.restrictedReason)],
                actions: [.disable]
            )
        ),
    ]

    /// 表の行の名前（holdProblems に渡す）
    static var labels: [String] {
        displayRows.map(\.code) + contentRows.map(\.code)
    }

    /// C 行が許可の画面の種類を全部覆わないときの破れの文
    static let uncoveredLine = "C 行が許可の画面の種類を全部覆わない"

    /// 表を流し、期待と違った行・項目の破れを、P 行・C 行の順・項目の順に返す（空なら守れている）
    /// - Parameters:
    ///   - display: 表示の決め方（needsPermission を、読み終えた後として渡す。off 以外は読み終わりに左右されない）
    ///   - content: 中身の決め方
    @MainActor
    static func problems(display: SkyAlbumHomeDisplayDecider, content: SkyAlbumHomeContentDecider) -> [String] {
        var found: [String] = []
        // C 行が種類を全部覆うか（種類を足して行を足し忘れると、足した種類の中身を確かめないまま緑になるため）
        if Set(contentRows.map(\.kind)) != Set(SkyAlbumHomeViewModel.PermissionDisplay.allCases) {
            found.append(uncoveredLine)
        }
        for row in displayRows where display(.needsPermission(row.authorization), true) != row.expected {
            found.append(displayLine(row))
        }
        for row in contentRows {
            let actual = content(row.kind)
            for item in SkyAlbumHomeContentItem.allCases {
                let differs = switch item {
                case .title: actual.title != row.expected.title
                case .lines: actual.lines != row.expected.lines
                case .actions: actual.actions != row.expected.actions
                }
                if differs {
                    found.append(contentLine(row, item))
                }
            }
        }
        return found
    }

    /// P 行の破れの文
    static func displayLine(_ row: SkyAlbumHomePermissionDisplayRow) -> String {
        "\(row.label)・表示：期待と違う"
    }

    /// C 行の破れの文
    static func contentLine(_ row: SkyAlbumHomePermissionContentRow, _ item: SkyAlbumHomeContentItem) -> String {
        "\(row.label)・\(item.rawValue)：期待と違う"
    }
}

// MARK: - 本物の確かめ

final class SkyAlbumHomeViewModelTests: XCTestCase {
    /// N1〜N14：係が off で開いたときの読みを終えるまでは読み込み中、読み終えて off なら説明、off 以外なら待たずに出す。
    /// 未決定でオンにすると理由の画面（許可はまだ求めない）、「続ける」で 1 回だけ求め、答えの画面になる（全写真は仮の表示・
    /// 限定・拒否はそれぞれの画面）。限定・拒否・制限の端末でオンにすると、それぞれの画面（求めない）。ON・未決定の端末で開くと
    /// 理由の画面（求めない）。オフにすると説明（読み込み中に戻らない）。開いたときの読みは 1 回だけ。
    /// 名前は写真アプリでの今の名前、無ければ設定の決まった名前（2026-12-04 の問2・問3・タスク15.2）
    func testHomeScriptHolds() async {
        let scenes = SkyAlbumHomeScript.allScenes
        let problems = await SkyAlbumHomeScript.problems(scenes, SkyAlbumHomeScript.real)
        XCTAssertEqual(SkyRuleTable.holdProblems(labels: scenes.map(\.code), problems: problems), [])
    }

    /// P1〜P5・C1〜C4（タスク15.2）：needsPermission の許可の状態ごとの画面（全写真は仮の表示）と、
    /// 許可の画面の種類ごとの題・文・操作（制限は設定アプリの操作も「続ける」も出さない）
    func testPermissionTableHolds() async {
        let problems = await SkyAlbumHomePermissionTable.problems(
            display: SkyAlbumHomePermissionTable.realDisplay,
            content: SkyAlbumHomePermissionTable.realContent
        )
        XCTAssertEqual(
            SkyRuleTable.holdProblems(labels: SkyAlbumHomePermissionTable.labels, problems: problems), []
        )
    }
}
