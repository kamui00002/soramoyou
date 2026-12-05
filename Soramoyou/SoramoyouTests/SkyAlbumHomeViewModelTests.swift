//
//  SkyAlbumHomeViewModelTests.swift ⭐️
//  SoramoyouTests
//
//  空写真の自動アルバムの最初の画面の状態（SkyAlbumHomeViewModel）のテスト（Kiro sky-photo-auto-album タスク15.1 の後半・
//  タスク15.2・タスク15.3・要件3.2・3.3・3.5・3.6・3.8・3.9・4.1・4.2・4.4・4.5・4.6・4.7・4.9・4.10・5.1・5.12・5.14・6.4・
//  2026-12-04 の問2・問3・2026-12-05 の問1〜問3）
//
//  - 台本は N 場面（N1〜N20。N7〜N14 はタスク15.2 で足し、N2 の期待を理由の画面に直した。N15〜N20 はタスク15.3 で足し、
//    N3〜N7 の期待を初回の前の画面・件数の画面に直した）。偽物の写真ライブラリと記録で
//    組んだ本物の係に、ViewModel を載せて流し、場面ごとに決めた項目を見て、期待と違った項目の破れを「場面・項目：期待と違う」で
//    返す。本物では破れが空になることを見る（SkyRuleTable.holdProblems を通す）。期待は直に書く（本物と同じ計算で作らない）
//  - 許可の表（タスク15.2）：P 行（P1〜P5）は、係の needsPermission(許可の状態) をどの画面にするか。C 行（C1〜C4）は、
//    許可の画面の種類ごとの中身（題・文・操作）。N 場面は表示の種類だけを見るので、画面の中身（どの理由を出すか・
//    設定アプリの操作や「続ける」を出すか）はこの表でだけ確かめる。期待は直に書く
//  - 件数の表（タスク15.3）：D 行（D1〜D10）は、係の状態と最後の回をどの画面にするか（終わった印を立てるのは回し終えた回だけ）。
//    H 行（H1〜H6）は、初回の前の画面と件数の画面の中身（題・行・操作）。N 場面は件数を表示の値として見るが、
//    どの件数・理由・注を並べるかはこの表でだけ確かめる（未処理の 4 つの理由・0 件の理由・iCloud の注・候補 0 枚）。期待は直に書く
//  - 見るのは、表示（開いた直後・読みの途中・読み終えた後・操作の後）と名前・アルバムを読んだ回数・許可を求めた回数・消去の失敗。
//    表示は ViewModel の持ち物（@Published）を読む。係の変化が購読で届かないと、操作の後の表示が変わらずに赤になる
//  - 「開いた直後」は open を呼んだ直後（主スレッドを手放す前）の表示。「読みの途中」は、開いたときの読みが終わっていないことを
//    偽物で保証してから読む表示（N3＝出口がアルバムを読むところで止める／N4＝開いたときの読みが、取り出しの前で止めた
//    スキャンの後ろに並ぶ）。どちらも、止めている間に主スレッドを手放してから読む
//  - 前提（N4）：スキャンを止めた後、係がスキャン中を写すまで待ってから ViewModel を作る（係の写しは流れの値より遅れて
//    主スレッドに乗るため。タスク14.3 のテストの揺れの直しと同じ考え）。写せなければ「前提」の項目が赤になる
//  - 陽性対照は SkyAlbumHomeViewModelPositiveControlTests（壊した ViewModel の写し）
//  - 前提（N20）：新しい写真の判定を回し終えてから ViewModel を作る（最後の回が回し終えた形を、作ったときに写すかを見る）。
//    回し終えられなければ「前提」の項目が赤になる
//  - 限り：画面（SwiftUI の body）・説明の並び・設定画面の区画・「設定アプリを開く」で設定アプリが開くか・OS の許可の画面・
//    記録の消去の確定の確認の窓・消去の失敗の窓は、このテストでは流れない（シミュレーターで見る）。
//    off 以外の状態のうち、場面で通すのは idle・needsPermission（未決定・限定・拒否・制限）・readyForInitialScan・scanning・
//    storeUnavailable（N19＝記録を消せなかった）だけ（albumMissing は、決め方の関数で scanning と同じ枝〔仮の表示〕だが、
//    場面では流していない＝D9 の表だけ）。needsPermission(全写真) は係が出さないので、P5 の表だけで見る（場面では流れない）。
//    中断・止まった回（D5〜D7）と組めなかった回（D2）も、場面では流していない（表だけ）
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
    /// 記録の消去の失敗（タスク15.3）
    var eraseFailure: SkyAlbumError? { get }
    /// 画面を開いた
    @discardableResult
    func open() -> Task<Void, Never>
    /// 「オンにする」
    func enable() async
    /// 「続ける」（タスク15.2）
    func continueToPermission() async
    /// 「オフにする」
    func disable() async
    /// 「写真をスキャン」（タスク15.3）
    @discardableResult
    func startInitialScan() -> Task<Void, Never>
    /// 「新しい写真を判定」（タスク15.3）
    @discardableResult
    func judgeNewPhotos() -> Task<Void, Never>
    /// 確定の確認の後の「記録を消す」（タスク15.3）
    func eraseRecords() async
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
    /// 新しい写真の判定を始め、回し終えるまで待つ（係の最後の回が回し終えた形のまま、ViewModel を作る・タスク15.3）
    case scanFinished
}

/// N 場面の操作（読み終えた後に、順に流す）
enum SkyAlbumHomeAction: Equatable {
    /// 「オンにする」
    case enable
    /// 「続ける」（タスク15.2）
    case continuePermission
    /// 「オフにする」
    case disable
    /// 「写真をスキャン」（タスク15.3。返った Task の終わりまで待つ）
    case scan
    /// 「新しい写真を判定」（タスク15.3。返った Task の終わりまで待つ）
    case newPhotos
    /// 確定の確認の後の「記録を消す」（タスク15.3）
    case erase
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
    case eraseFailure = "消去の失敗"
}

/// N 場面の結果（と期待）
struct SkyAlbumHomeOutcome: Equatable {
    /// 前置きが整ったか（scanHeld：係がスキャン中のときに ViewModel を作れた。scanFinished：係の最後の回が回し終えた形のときに
    /// ViewModel を作れた。none：いつも true）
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
    /// 場面の後の記録の消去の失敗（タスク15.3。既定は無し）
    var eraseFailure: SkyAlbumError?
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
    /// 記録を消すときに偽物の記録が投げるエラー（既定は投げない・タスク15.3）
    var eraseError: SkyAlbumError?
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

    /// 偽物の写真ライブラリの 2 枚（p01・p02）を空と判定した後の件数（記録が無い端末から判定したとき。確認待ちは 2 枚・タスク15.3）
    static let scannedCounts = SkyAlbumCoordinatorTables.counts(sky: 2, awaitingReview: 2)

    /// 全部の場面（N1〜N20）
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
        // 読み終えたら件数の画面（記録が無いので全部 0・まだ回していないので終わった印なし・タスク15.3 で期待を直した）で、
        // 名前は写真アプリでの今の名前
        SkyAlbumHomeScene(
            code: "N3", title: "ON の端末で開いて読みを止める", authorization: .authorized, storeState: OpenScript.onState,
            albumTitle: renamedTitle, preparation: .none, holdsAlbumRead: true, opens: 1, actions: [],
            expected: SkyAlbumHomeOutcome(
                premise: true, atOpen: .loading, midRead: .loading, afterLoad: .overview(.zero, finished: false),
                afterActions: [], albumName: renamedTitle, albumReads: 1, permissionRequests: 0
            )
        ),
        // N4（問3）スキャン中に開く：係がもう off 以外なので、開いたときの読み（スキャンの後ろに並ぶ）を待たずに仮の表示。
        // 放したスキャンを回し終えたら、件数の画面に終わった印つきで出る（タスク15.3 で期待を直した。最後の回は購読で写す）
        SkyAlbumHomeScene(
            code: "N4", title: "スキャン中に開く", authorization: .authorized, storeState: OpenScript.onState,
            albumTitle: renamedTitle, preparation: .scanHeld, holdsAlbumRead: false, opens: 1, actions: [],
            expected: SkyAlbumHomeOutcome(
                premise: true, atOpen: .provisional, midRead: .provisional,
                afterLoad: .overview(scannedCounts, finished: true), afterActions: [], albumName: renamedTitle,
                albumReads: 1, permissionRequests: 0
            )
        ),
        // N5（問2・問3・要件3.6）ON の端末で開いて件数の画面で「オフにする」：説明に戻る（読み込み中に戻らない）。名前は残る
        SkyAlbumHomeScene(
            code: "N5", title: "件数の画面でオフにする", authorization: .authorized, storeState: OpenScript.onState,
            albumTitle: renamedTitle, preparation: .none, holdsAlbumRead: false, opens: 1, actions: [.disable],
            expected: SkyAlbumHomeOutcome(
                premise: true, atOpen: .loading, midRead: nil, afterLoad: .overview(.zero, finished: false),
                afterActions: [.intro], albumName: renamedTitle, albumReads: 1, permissionRequests: 0
            )
        ),
        // N6（タスク14.4 の申し送り）続けて 2 回開く：係の refreshOnOpen は 1 回だけ（アルバムを読むのは 1 回）
        SkyAlbumHomeScene(
            code: "N6", title: "続けて 2 回開く", authorization: .authorized, storeState: OpenScript.onState,
            albumTitle: renamedTitle, preparation: .none, holdsAlbumRead: false, opens: 2, actions: [],
            expected: SkyAlbumHomeOutcome(
                premise: true, atOpen: .loading, midRead: nil, afterLoad: .overview(.zero, finished: false),
                afterActions: [], albumName: renamedTitle, albumReads: 1, permissionRequests: 0
            )
        ),
        // N7〜N14 はタスク15.2（許可の画面）。N13 のほかは記録の無い端末で始めるので、開いたときは置き場が無く、
        // off のまま説明になる（タスク15.1 の問7 の直しのまま）
        // N7（要件4.1・4.2）オン→理由の画面で「続ける」→全写真を許可：初回の前の画面（タスク15.3 で期待を直した）。求めたのは 1 回
        SkyAlbumHomeScene(
            code: "N7", title: "続けるで全写真を許可", authorization: .notDetermined, storeState: .initial,
            albumTitle: nil, preparation: .none, holdsAlbumRead: false, opens: 1, actions: [.enable, .continuePermission],
            requestResult: .authorized,
            expected: SkyAlbumHomeOutcome(
                premise: true, atOpen: .loading, midRead: nil, afterLoad: .intro,
                afterActions: [.permission(.rationale), .readyToScan], albumName: decidedTitle, albumReads: 0,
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
        // N15〜N20 はタスク15.3（初回の前の画面・件数の画面）
        // N15（要件5.1）ON・全写真・初回の前の端末で開く：読み終えたら初回の前の画面。アルバムがまだ無いので読まない
        // （名前は設定の決まった名前）
        SkyAlbumHomeScene(
            code: "N15", title: "初回の前の端末で開く", authorization: .authorized, storeState: Script.on(.authorized),
            albumTitle: nil, preparation: .none, holdsAlbumRead: false, opens: 1, actions: [],
            expected: SkyAlbumHomeOutcome(
                premise: true, atOpen: .loading, midRead: nil, afterLoad: .readyToScan, afterActions: [],
                albumName: decidedTitle, albumReads: 0, permissionRequests: 0
            )
        ),
        // N16（要件5.1・5.12）初回の前の画面で「写真をスキャン」：回し終えたら件数の画面に終わった印つきで出る
        SkyAlbumHomeScene(
            code: "N16", title: "初回の前の画面で写真をスキャン", authorization: .authorized,
            storeState: Script.on(.authorized), albumTitle: nil, preparation: .none, holdsAlbumRead: false, opens: 1,
            actions: [.scan],
            expected: SkyAlbumHomeOutcome(
                premise: true, atOpen: .loading, midRead: nil, afterLoad: .readyToScan,
                afterActions: [.overview(scannedCounts, finished: true)], albumName: decidedTitle, albumReads: 0,
                permissionRequests: 0
            )
        ),
        // N17（要件5.14・5.12）件数の画面で「新しい写真を判定」：回し終えたら件数の画面に終わった印つきで出る（件数は記録の今の件数）
        SkyAlbumHomeScene(
            code: "N17", title: "件数の画面で新しい写真を判定", authorization: .authorized, storeState: OpenScript.onState,
            albumTitle: renamedTitle, preparation: .none, holdsAlbumRead: false, opens: 1, actions: [.newPhotos],
            expected: SkyAlbumHomeOutcome(
                premise: true, atOpen: .loading, midRead: nil, afterLoad: .overview(.zero, finished: false),
                afterActions: [.overview(scannedCounts, finished: true)], albumName: renamedTitle, albumReads: 1,
                permissionRequests: 0
            )
        ),
        // N18（要件3.8・3.9・2026-12-05 の問2）件数の画面で記録を消す：説明に戻る（消去の後は OFF に戻す＝タスク14.5 の決定）。
        // 係が今の名前を消すので、名前は設定の決まった名前。失敗なし
        SkyAlbumHomeScene(
            code: "N18", title: "件数の画面で記録を消す", authorization: .authorized, storeState: OpenScript.onState,
            albumTitle: renamedTitle, preparation: .none, holdsAlbumRead: false, opens: 1, actions: [.erase],
            expected: SkyAlbumHomeOutcome(
                premise: true, atOpen: .loading, midRead: nil, afterLoad: .overview(.zero, finished: false),
                afterActions: [.intro], albumName: decidedTitle, albumReads: 1, permissionRequests: 0,
                eraseFailure: nil
            )
        ),
        // N19（要件3.9）記録を消せない端末で記録を消す：係は storeUnavailable になって仮の表示。失敗を持つ（窓は最初の画面が出す）。
        // 記録も覚えも前のままなので、名前は写真アプリでの今の名前
        SkyAlbumHomeScene(
            code: "N19", title: "記録を消せない端末で記録を消す", authorization: .authorized, storeState: OpenScript.onState,
            albumTitle: renamedTitle, preparation: .none, holdsAlbumRead: false, opens: 1, actions: [.erase],
            eraseError: .saveFailed,
            expected: SkyAlbumHomeOutcome(
                premise: true, atOpen: .loading, midRead: nil, afterLoad: .overview(.zero, finished: false),
                afterActions: [.provisional], albumName: renamedTitle, albumReads: 1, permissionRequests: 0,
                eraseFailure: .saveFailed
            )
        ),
        // N20（要件5.12）新しい写真の判定を回し終えた後に開く（開き直しの形）：作ったときに最後の回を写すので、開いた直後から
        // 終わった印つきの件数の画面（係はもう idle なので読み込み中にしない）。読み終えた後もそのまま
        SkyAlbumHomeScene(
            code: "N20", title: "判定を回し終えた後に開く", authorization: .authorized, storeState: OpenScript.onState,
            albumTitle: renamedTitle, preparation: .scanFinished, holdsAlbumRead: false, opens: 1, actions: [],
            expected: SkyAlbumHomeOutcome(
                premise: true, atOpen: .overview(scannedCounts, finished: true), midRead: nil,
                afterLoad: .overview(scannedCounts, finished: true), afterActions: [], albumName: renamedTitle,
                albumReads: 1, permissionRequests: 0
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
                case .eraseFailure: outcome.eraseFailure != expected.eraseFailure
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
        // 記録を消すときに投げるエラー（タスク15.3。開く・スキャンには効かない）
        store.errors.eraseAll = scene.eraseError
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
        } else if scene.preparation == .scanFinished {
            // 前置き：新しい写真の判定を回し終えるまで待つ（係の最後の回が回し終えた形のときに ViewModel を作る）
            let finished = coordinator.startScan(.newPhotos)
            await SkyAlbumCoordinatorScanScript.wait(finished, upTo: Script.streamTimeoutSeconds)
            premise = coordinator.lastScan?.phase == .completed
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
            case .scan:
                await SkyAlbumCoordinatorScanScript.wait(model.startInitialScan(), upTo: Script.streamTimeoutSeconds)
            case .newPhotos:
                await SkyAlbumCoordinatorScanScript.wait(model.judgeNewPhotos(), upTo: Script.streamTimeoutSeconds)
            case .erase:
                await model.eraseRecords()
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
            permissionRequests: calls.filter { $0 == .requestFullAccess }.count,
            eraseFailure: model.eraseFailure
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

/// 表示の決め方の形（係の状態と最後の回と、開いたときの読みが終わったかを受け取る。最後の回はタスク15.3 で足した）
typealias SkyAlbumHomeDisplayDecider = @MainActor (
    _ state: SkyAlbumFeatureState, _ lastScan: SkyScanProgress?, _ hasLoaded: Bool
) -> SkyAlbumHomeViewModel.Display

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
    static let realDisplay: SkyAlbumHomeDisplayDecider = { state, lastScan, hasLoaded in
        SkyAlbumHomeViewModel.decideDisplay(state: state, lastScan: lastScan, hasLoaded: hasLoaded)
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
    ///   - display: 表示の決め方（needsPermission を、最後の回なし・読み終えた後として渡す。off 以外は読み終わりに左右されない）
    ///   - content: 中身の決め方
    @MainActor
    static func problems(display: SkyAlbumHomeDisplayDecider, content: SkyAlbumHomeContentDecider) -> [String] {
        var found: [String] = []
        // C 行が種類を全部覆うか（種類を足して行を足し忘れると、足した種類の中身を確かめないまま緑になるため）
        if Set(contentRows.map(\.kind)) != Set(SkyAlbumHomeViewModel.PermissionDisplay.allCases) {
            found.append(uncoveredLine)
        }
        for row in displayRows where display(.needsPermission(row.authorization), nil, true) != row.expected {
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

// MARK: - 件数の表（タスク15.3）

/// 初回の前の画面と件数の画面の中身の決め方に渡すもの
enum SkyAlbumHomeScanInput: Equatable {
    /// 初回の前の画面（readyContent）
    case ready
    /// 件数の画面（overviewContent に件数と終わった印を渡す）
    case overview(SkyRecordCounts, finished: Bool)
}

/// 初回の前の画面と件数の画面の中身の決め方の形
typealias SkyAlbumHomeScanContentDecider = @MainActor (_ input: SkyAlbumHomeScanInput)
    -> SkyAlbumHomeViewModel.ScanContent

/// D 行：係の状態と最後の回を、どの画面にするか（読み終えた後として渡す）
struct SkyAlbumHomeOverviewDisplayRow {
    let code: String
    let title: String
    let state: SkyAlbumFeatureState
    let lastScan: SkyScanProgress?
    let expected: SkyAlbumHomeViewModel.Display

    /// 破れの文に出す名前
    var label: String {
        "\(code) \(title)"
    }
}

/// H 行：初回の前の画面と件数の画面の中身
struct SkyAlbumHomeOverviewContentRow {
    let code: String
    let title: String
    let input: SkyAlbumHomeScanInput
    let expected: SkyAlbumHomeViewModel.ScanContent

    /// 破れの文に出す名前
    var label: String {
        "\(code) \(title)"
    }
}

/// 件数の表（D 行・H 行と流し手・タスク15.3）
enum SkyAlbumHomeOverviewTable {
    private typealias Tables = SkyAlbumCoordinatorTables

    /// 本物の表示の決め方（許可の表と同じ）
    static let realDisplay: SkyAlbumHomeDisplayDecider = SkyAlbumHomePermissionTable.realDisplay

    /// 本物の中身の決め方
    static let realContent: SkyAlbumHomeScanContentDecider = { input in
        switch input {
        case .ready:
            SkyAlbumHomeViewModel.readyContent()
        case let .overview(counts, finished):
            SkyAlbumHomeViewModel.overviewContent(counts, finished: finished)
        }
    }

    /// 最後の回の見本（種類と段階だけを変える。件数は表示を決めるのに使わないので 0）
    static func lastScan(_ kind: SkyScanKind, _ phase: SkyScanPhase) -> SkyScanProgress {
        SkyScanProgress(kind: kind, total: 0, judged: 0, sky: 0, hold: 0, nonSky: 0, pending: [:], phase: phase)
    }

    /// D 行で渡す件数（0 でない区分を混ぜる。表示の値として、そのまま渡るかを見る）
    static let someCounts = Tables.counts(
        sky: 3, hold: 1, nonSky: 2, awaitingReview: 4, added: 1, pending: [.loadFailed: 1]
    )

    /// D 行（D1〜D10）。終わった印を立てるのは、最後の回の段階が completed のときだけ（要件5.12）
    static let displayRows: [SkyAlbumHomeOverviewDisplayRow] = [
        // D1（要件5.1）初回の前・最後の回なし → 初回の前の画面
        SkyAlbumHomeOverviewDisplayRow(
            code: "D1", title: "初回の前・最後の回なし", state: .readyForInitialScan, lastScan: nil, expected: .readyToScan
        ),
        // D2（タスク15.1 の申し送り）初回の前・判定を組めずに始められなかった回 → 初回の前の画面のまま（文を出すのは 15.4）
        SkyAlbumHomeOverviewDisplayRow(
            code: "D2", title: "初回の前・組めずに止まった回", state: .readyForInitialScan,
            lastScan: lastScan(.initial, .stopped(.classifierUnavailable)), expected: .readyToScan
        ),
        // D3（要件4.5）初回済み・最後の回なし（アプリを開き直した後など）→ 件数の画面・終わった印なし
        SkyAlbumHomeOverviewDisplayRow(
            code: "D3", title: "初回済み・最後の回なし", state: .idle(someCounts), lastScan: nil,
            expected: .overview(someCounts, finished: false)
        ),
        // D4（要件5.12）回し終えた → 件数の画面・終わった印あり
        SkyAlbumHomeOverviewDisplayRow(
            code: "D4", title: "回し終えた", state: .idle(someCounts), lastScan: lastScan(.newPhotos, .completed),
            expected: .overview(someCounts, finished: true)
        ),
        // D5（要件5.6）利用者が中断した → 終わった印なし（中断の題と文は 15.4）
        SkyAlbumHomeOverviewDisplayRow(
            code: "D5", title: "中断した", state: .idle(someCounts), lastScan: lastScan(.newPhotos, .pausedByUser),
            expected: .overview(someCounts, finished: false)
        ),
        // D6 止まった（理由なし＝背面・OFF・メモリ）→ 終わった印なし
        SkyAlbumHomeOverviewDisplayRow(
            code: "D6", title: "止まった（理由なし）", state: .idle(someCounts), lastScan: lastScan(.newPhotos, .stopped(nil)),
            expected: .overview(someCounts, finished: false)
        ),
        // D7（要件12.7）止まった（理由あり＝空き容量の不足）→ 終わった印なし
        SkyAlbumHomeOverviewDisplayRow(
            code: "D7", title: "止まった（理由あり）", state: .idle(someCounts),
            lastScan: lastScan(.newPhotos, .stopped(.storageFull)), expected: .overview(someCounts, finished: false)
        ),
        // D8（タスク15.4 で置き換える）スキャン中 → 仮の表示
        SkyAlbumHomeOverviewDisplayRow(
            code: "D8", title: "スキャン中", state: .scanning(lastScan(.newPhotos, .running)), lastScan: nil,
            expected: .provisional
        ),
        // D9（タスク15.8 で置き換える）アルバムが消えた（最後の回は回し終えた）→ 仮の表示（終わった印で件数の画面にしない）
        SkyAlbumHomeOverviewDisplayRow(
            code: "D9", title: "アルバムが消えた・回し終えた", state: .albumMissing(someCounts),
            lastScan: lastScan(.newPhotos, .completed), expected: .provisional
        ),
        // D10（タスク15.4 で置き換える）記録が読めない → 仮の表示
        SkyAlbumHomeOverviewDisplayRow(
            code: "D10", title: "記録が読めない", state: .storeUnavailable(.storeUnreadable), lastScan: nil,
            expected: .provisional
        ),
    ]

    /// H 行（H1〜H6）。件数の画面の 4 つの区分（空・保留・空ではない・判定できなかった）は 0 枚でも出し、
    /// 理由ごとの件数は 1 枚以上の理由だけを iCloud・読み込み・許可・途中の順に出す。
    /// 操作は、初回の前が「写真をスキャン」・「オフにする」、件数の画面が「新しい写真を判定」・「オフにする」・「記録を消す」
    static let contentRows: [SkyAlbumHomeOverviewContentRow] = [
        // H1（要件5.1）初回の前の画面：題なし・案内・写真をスキャンとオフにする（記録を消す操作は置かない）
        SkyAlbumHomeOverviewContentRow(
            code: "H1", title: "初回の前", input: .ready,
            expected: SkyAlbumHomeViewModel.ScanContent(
                title: nil, lines: [.text(.initialScanHint)], actions: [.scan, .disable]
            )
        ),
        // H2（要件4.5）全部 0・終わっていない：題なし・4 つの区分は 0 枚・注も候補も出さない・オフにしても残る文
        SkyAlbumHomeOverviewContentRow(
            code: "H2", title: "全部 0・終わっていない", input: .overview(.zero, finished: false),
            expected: SkyAlbumHomeViewModel.ScanContent(
                title: nil,
                lines: [
                    .count(.skySectionTitle, 0), .count(.holdSectionTitle, 0), .count(.nonSkyLabel, 0),
                    .count(.pendingLabel, 0), .albumNameText(.disableNote),
                ],
                actions: [.newPhotos, .disable, .erase]
            )
        ),
        // H3（要件5.12）終わった直後・候補あり・未処理なし：「判定が終わりました」・まだ確かめていない写真の文
        SkyAlbumHomeOverviewContentRow(
            code: "H3", title: "終わった直後・候補あり・未処理なし",
            input: .overview(Tables.counts(sky: 2, hold: 1, nonSky: 3, awaitingReview: 3), finished: true),
            expected: SkyAlbumHomeViewModel.ScanContent(
                title: .scanFinishedTitle,
                lines: [
                    .count(.skySectionTitle, 2), .count(.holdSectionTitle, 1), .count(.nonSkyLabel, 3),
                    .count(.pendingLabel, 0), .countText(.awaitingReviewCount, 3), .albumNameText(.disableNote),
                ],
                actions: [.newPhotos, .disable, .erase]
            )
        ),
        // H4（要件6.4）理由 4 つとも 1 枚以上・候補 0：合計と 4 つの理由をこの順に・次に試す文・iCloud の注
        SkyAlbumHomeOverviewContentRow(
            code: "H4", title: "理由 4 つとも 1 枚以上・候補 0",
            input: .overview(
                Tables.counts(
                    sky: 1, pending: [.interrupted: 4, .permissionChanged: 3, .loadFailed: 2, .iCloudOnly: 1]
                ),
                finished: false
            ),
            expected: SkyAlbumHomeViewModel.ScanContent(
                title: nil,
                lines: [
                    .count(.skySectionTitle, 1), .count(.holdSectionTitle, 0), .count(.nonSkyLabel, 0),
                    .count(.pendingLabel, 10),
                    .reasonCount(.pendingICloudOnly, 1), .reasonCount(.pendingLoadFailed, 2),
                    .reasonCount(.pendingPermissionChanged, 3), .reasonCount(.pendingInterrupted, 4),
                    .text(.pendingNote), .text(.iCloudOnlyNote), .albumNameText(.disableNote),
                ],
                actions: [.newPhotos, .disable, .erase]
            )
        ),
        // H5（要件5.12・6.4）読み込みと途中だけ・候補 1・終わった：iCloud の注は出さない
        SkyAlbumHomeOverviewContentRow(
            code: "H5", title: "読み込みと途中だけ・候補 1・終わった",
            input: .overview(
                Tables.counts(hold: 1, awaitingReview: 1, pending: [.interrupted: 1, .loadFailed: 2]), finished: true
            ),
            expected: SkyAlbumHomeViewModel.ScanContent(
                title: .scanFinishedTitle,
                lines: [
                    .count(.skySectionTitle, 0), .count(.holdSectionTitle, 1), .count(.nonSkyLabel, 0),
                    .count(.pendingLabel, 3),
                    .reasonCount(.pendingLoadFailed, 2), .reasonCount(.pendingInterrupted, 1),
                    .text(.pendingNote), .countText(.awaitingReviewCount, 1), .albumNameText(.disableNote),
                ],
                actions: [.newPhotos, .disable, .erase]
            )
        ),
        // H6（要件6.4）iCloud だけ・許可の鍵が値 0（件数の決め事では入らないが、来ても出さない）・候補 0
        SkyAlbumHomeOverviewContentRow(
            code: "H6", title: "iCloud だけ・値 0 の鍵・候補 0",
            input: .overview(
                Tables.counts(nonSky: 5, pending: [.permissionChanged: 0, .iCloudOnly: 2]), finished: false
            ),
            expected: SkyAlbumHomeViewModel.ScanContent(
                title: nil,
                lines: [
                    .count(.skySectionTitle, 0), .count(.holdSectionTitle, 0), .count(.nonSkyLabel, 5),
                    .count(.pendingLabel, 2), .reasonCount(.pendingICloudOnly, 2),
                    .text(.pendingNote), .text(.iCloudOnlyNote), .albumNameText(.disableNote),
                ],
                actions: [.newPhotos, .disable, .erase]
            )
        ),
    ]

    /// 表の行の名前（holdProblems に渡す）
    static var labels: [String] {
        displayRows.map(\.code) + contentRows.map(\.code)
    }

    /// 表を流し、期待と違った行・項目の破れを、D 行・H 行の順・項目の順に返す（空なら守れている）
    /// - Parameters:
    ///   - display: 表示の決め方（読み終えた後として渡す）
    ///   - content: 中身の決め方
    @MainActor
    static func problems(display: SkyAlbumHomeDisplayDecider, content: SkyAlbumHomeScanContentDecider) -> [String] {
        var found: [String] = []
        for row in displayRows where display(row.state, row.lastScan, true) != row.expected {
            found.append(displayLine(row))
        }
        for row in contentRows {
            let actual = content(row.input)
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

    /// D 行の破れの文
    static func displayLine(_ row: SkyAlbumHomeOverviewDisplayRow) -> String {
        "\(row.label)・表示：期待と違う"
    }

    /// H 行の破れの文
    static func contentLine(_ row: SkyAlbumHomeOverviewContentRow, _ item: SkyAlbumHomeContentItem) -> String {
        "\(row.label)・\(item.rawValue)：期待と違う"
    }
}

// MARK: - 本物の確かめ

final class SkyAlbumHomeViewModelTests: XCTestCase {
    /// N1〜N20：係が off で開いたときの読みを終えるまでは読み込み中、読み終えて off なら説明、off 以外なら待たずに出す。
    /// 未決定でオンにすると理由の画面（許可はまだ求めない）、「続ける」で 1 回だけ求め、答えの画面になる（全写真は初回の前の画面・
    /// 限定・拒否はそれぞれの画面）。限定・拒否・制限の端末でオンにすると、それぞれの画面（求めない）。ON・未決定の端末で開くと
    /// 理由の画面（求めない）。オフにすると説明（読み込み中に戻らない）。開いたときの読みは 1 回だけ。
    /// 初回の前は初回の前の画面、初回済みは件数の画面（記録の今の件数）。「写真をスキャン」・「新しい写真を判定」を回し終えると
    /// 終わった印つきの件数の画面（回し終えた後に開いても）。記録を消すと説明に戻り、消せなければ仮の表示で失敗を持つ。
    /// 名前は写真アプリでの今の名前、無ければ設定の決まった名前（2026-12-04 の問2・問3・タスク15.2・タスク15.3）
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

    /// D1〜D10・H1〜H6（タスク15.3）：係の状態と最後の回ごとの画面（終わった印は回し終えた回だけ。スキャン中・アルバムが消えた・
    /// 記録が読めないは仮の表示）と、初回の前の画面・件数の画面の題・行・操作（4 つの区分は 0 枚でも出す・理由は 1 枚以上だけを
    /// 決まった順に・注と候補は 1 枚以上のときだけ・記録を消す操作は件数の画面だけ）
    func testOverviewTableHolds() async {
        let problems = await SkyAlbumHomeOverviewTable.problems(
            display: SkyAlbumHomeOverviewTable.realDisplay,
            content: SkyAlbumHomeOverviewTable.realContent
        )
        XCTAssertEqual(
            SkyRuleTable.holdProblems(labels: SkyAlbumHomeOverviewTable.labels, problems: problems), []
        )
    }
}
