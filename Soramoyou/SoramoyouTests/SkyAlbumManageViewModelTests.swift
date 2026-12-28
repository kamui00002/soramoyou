//
//  SkyAlbumManageViewModelTests.swift ⭐️
//  SoramoyouTests
//
//  空写真の自動アルバムの、追加済みと除外の一覧の画面の状態（SkyAlbumManageViewModel）のテスト（Kiro sky-photo-auto-album タスク15.8・
//  要件9.1〜9.3・9.11・9.12）
//
//  - 台本は M 場面（M1〜M13）。偽物の写真ライブラリ（確定の台本と同じ組み方＝SkyAlbumCoordinatorApplyScript.makeLibrary）と偽物の記録で
//    組んだ本物の係に、ViewModel を載せて流し、場面ごとに 8 つの項目を見て、期待と違った項目の破れを「場面・項目：期待と違う」で返す。
//    期待は直に書く（本物と同じ計算で作らない）
//  - 作りたての係は off（まだ何も読んでいない）なので、流し手は係の reloadState を待って状態を今に合わせてから ViewModel を作る
//    （ViewModel は作ったときの係の状態も受け、idle でなければすぐ閉じる印を立てるため。M13 だけは OFF の状態の行で同じく待ってから作る）。
//    待った後の係の状態を「前提」の項目で見る（前提が崩れていると、ほかの項目の緑・赤が読めなくなるため）
//  - 見る項目：前提（作る前の係の状態）／開いた直後（open を呼んだ直後・主スレッドを手放す前）／読み終えた後／
//    操作の後（手ごと・返った Task を全部待った後の表示）／窓（手ごとの操作の失敗）／閉じる印（作った直後・読み終えた後・手ごとの並び）／
//    記録（場面の後の写真の記録。偽物の記録のエラーを外してから読む）／外す口の呼び出しの数（場面の後の、偽物の写真ライブラリの外す呼び出しの数）
//  - 閉じる印を「作った直後」から並びで持つのは、係が同じ状態でも代入し直して流すため（OFF の読みで .off を流し直すので、最後に 1 回読む
//    だけだと、作ったときの状態を受けない作りでも印が立って見分けられない）
//  - 決め方の表（T1〜T17）：title(of:)・action(of:)・failureTitle(of:)・closes(on:)〔係の状態 7 種類〕・display(from:kind:) を、
//    入力と答えの表で確かめる。表の行が種類と係の状態を全部覆うかも見る（行の取りこぼしで緑にならないため）
//  - 場面と表は 1 つの確かめで流し、番号（M と T）が全体で重ならないことも見る（SkyRuleTable.holdProblems）
//  - 陽性対照は SkyAlbumManageViewModelPositiveControlTests（壊した ViewModel の写し）
//  - 限り：画面（SwiftUI の body）・外す確認の吹き出し・自分で閉じる動き・操作の間にボタンを押せないこと（isOperating）・縮小画像・
//    アルバムの名前（albumName）・窓を閉じる（dismissFailure）は、このテストでは流れない（シミュレーターで見る。陽性対照も無い）
//  - 案の M1〜M13 に無いので、場面を置いていない契約：open を 2 回呼んでも係を 1 回しか呼ばないこと／一覧に無い写真の operate は
//    何もしないこと（Z149 の作りの中では通るが、本物の流れでは通らない）／次の操作の始めに前の窓を下ろすこと（確かめていない）
//  - 決めた人：場面・項目・陽性対照の番号は、案の「書く前の決め」（12/06 夜・Claudeが決めた）。M10 を追加済み 3 枚にしたこと
//    （2 枚だと、二度押しの作りで読み直しが 0 枚になり、閉じる印まで巻き込んで見込みと違う形になるため・相談役の指摘）・
//    閉じる印を並びで持つこと・表の番号を T にしたこと（ほかのテストのファイルで使っていない頭文字）・場面と表を 1 つの確かめにしたことは、
//    この担当が書くときに Claudeが決めた
//

import Foundation
@testable import Soramoyou
import XCTest

// MARK: - 画面の口

/// 一覧の画面の状態の口（本物の ViewModel と、陽性対照の壊した ViewModel を、同じ台本に流す・タスク15.8）
@MainActor
protocol SkyAlbumManageModelUnderTest: AnyObject {
    /// 今出すもの
    var display: SkyAlbumManageViewModel.Display { get }
    /// 操作の失敗（nil なら窓を出さない）
    var failure: SkyAlbumManageViewModel.Failure? { get }
    /// 閉じる印
    var shouldClose: Bool { get }
    /// 画面を開いた（係の manageLists を 1 回だけ呼ぶ）
    @discardableResult
    func open() -> Task<Void, Never>
    /// 1 枚を操作する（種類で決まる操作＝追加済みは外す・除外は戻す）
    @discardableResult
    func operate(_ id: SkyPhotoID) -> Task<Void, Never>
}

extension SkyAlbumManageViewModel: SkyAlbumManageModelUnderTest {}

/// ViewModel を作る関数の形（係と一覧の種類を受け取る）
typealias SkyAlbumManageModelFactory = @MainActor (_ coordinator: SkyAlbumCoordinator, _ kind: SkyAlbumManageViewModel.Kind)
    -> any SkyAlbumManageModelUnderTest

/// 決め方の表の決め方の形（T 行の入力から答え。決め方は ViewModel の静的関数なのでメインアクター）
typealias SkyAlbumManageRuleDecider = @MainActor (_ input: SkyAlbumManageRuleInput) -> SkyAlbumManageRuleAnswer

// MARK: - 場面の型

/// M 場面の手（読み終えた後に、順に流す。どの手も、返った Task を全部待ってから「手の後」を読む）
enum SkyAlbumManageAction: Equatable {
    /// 一覧の 1 枚を操作する（写真の番号。追加済みの一覧なら外す・除外の一覧なら戻す）
    case operate(Int)
    /// 1 枚目を押し、その操作の間に（待たずに）2 枚目を押す。返った Task を両方待つ
    case operateThenOperate(Int, Int)
    /// 画面の外で OFF にする（設定の画面の切り替えの形。係の setEnabled(false) の終わりまで待つ）
    case disableOutside
}

/// M 場面で見る項目（破れの文に出す名前）
enum SkyAlbumManageItem: String, CaseIterable {
    case premise = "前提"
    case atOpen = "開いた直後"
    case afterLoad = "読み終えた後"
    case afterActions = "操作の後"
    case failures = "窓"
    case closeMarks = "閉じる印"
    case records = "記録"
    case removeCalls = "外す口の呼び出しの数"
}

/// M 場面の結果（と期待）
struct SkyAlbumManageOutcome: Equatable {
    /// ViewModel を作る前の係の状態（係の reloadState を待った後）
    let premise: SkyAlbumFeatureState
    /// open を呼んだ直後の表示
    let atOpen: SkyAlbumManageViewModel.Display
    /// 開いたときの読みが終わった後の表示
    let afterLoad: SkyAlbumManageViewModel.Display
    /// 手ごとの、終わった後の表示（手の順）
    let afterActions: [SkyAlbumManageViewModel.Display]
    /// 手ごとの、終わった後の操作の失敗（手の順。nil は窓なし）
    let failures: [SkyAlbumManageViewModel.Failure?]
    /// 閉じる印の並び（作った直後・読み終えた後・手ごとの手の後の順）
    let closeMarks: [Bool]
    /// 場面の後の写真の記録（識別子の順。読めなければ nil）
    let records: [SkyPhotoRecord]?
    /// 場面の後の、偽物の写真ライブラリの外す呼び出しの数（場面の始めからの数）
    let removeCalls: Int
}

/// M 場面の 1 つ
struct SkyAlbumManageScene {
    let code: String
    let title: String
    /// 一覧の種類
    let kind: SkyAlbumManageViewModel.Kind
    /// はじめの状態の行（既定は ON・全写真・初回スキャン済み・アルバムの ID は a01）
    var storeState: SkyAlbumStoreState = SkyAlbumCoordinatorApplyScript.onState
    /// はじめの写真の記録
    let records: [SkyPhotoRecord]
    /// 写真ライブラリの写真（新しい順）
    let photos: [SkyPhotoID]
    /// 写真ライブラリの非表示の写真（既定は無し。スキャンの対象に出ない）
    var hiddenPhotos: [SkyPhotoID] = []
    /// 専用アルバムのはじめの様子（並べた順に a01・a02。既定は無し）
    var albums: [SkyAlbumCoordinatorApplyAlbum] = []
    /// 外す口の失敗（nil なら断らない）
    var removeFailure: SkyPhotoKitFailure?
    /// 書くときに偽物の記録が投げるエラー（はじめから決める。開くまでは何も書かないので、開いた後に書く所だけに効く。既定は投げない）
    var commitError: SkyAlbumError?
    /// ViewModel を作った後の、最初のスキャンの範囲の読み（scanTargets）の前に、許可をこの状態に下げる（既定は下げない）
    var lowersBeforeListRead: SkyLibraryAuthorization?
    /// 読み終えた後に流す手
    let actions: [SkyAlbumManageAction]
    let expected: SkyAlbumManageOutcome

    /// 破れの文に出す名前
    var label: String {
        "\(code) \(title)"
    }
}

// MARK: - 台本

/// M 場面の台本（場面の表と流し手・タスク15.8）。偽物の写真ライブラリは確定の台本と同じ組み方（makeLibrary）で組み、
/// 本物の係（確認の画面の台本と同じ組み方）に ViewModel を載せて流す。期待は直に書く
enum SkyAlbumManageScript {
    private typealias Script = SkyAlbumCoordinatorScript
    private typealias ScanScript = SkyAlbumCoordinatorScanScript
    private typealias Apply = SkyAlbumCoordinatorApplyScript
    typealias Display = SkyAlbumManageViewModel.Display
    typealias Failure = SkyAlbumManageViewModel.Failure

    /// 本物の ViewModel（設定の名前は台本の決まった名前。M 場面は名前を見ない）
    static let real: SkyAlbumManageModelFactory = { coordinator, kind in
        SkyAlbumManageViewModel(kind: kind, coordinator: coordinator, configuredAlbumTitle: Apply.decidedTitle)
    }

    /// 写真の識別子
    static func photo(_ number: Int) -> SkyPhotoID {
        SkyFixture.photo(number)
    }

    /// 一覧の表示（書いた順＝新しい順。番号が無ければ空の一覧）
    private static func listed(_ numbers: Int...) -> Display {
        .list(numbers.map(SkyFixture.photo))
    }

    /// 決まった名前の専用アルバム a01（中身はこの写真）
    private static func albumWith(_ numbers: Int...) -> [SkyAlbumCoordinatorApplyAlbum] {
        [.present(title: Apply.decidedTitle, members: Set(numbers.map(SkyFixture.photo)))]
    }

    /// 外す口の other で外せなかった窓（追加済みの窓の題）
    private static let removeFailedWindow = Failure(title: .removeFailedTitle, reason: .removeFailed(.other))

    /// 全部の場面（M1〜M13）
    static let allScenes: [SkyAlbumManageScene] = [
        // M1（要件9.1）追加済みの一覧：一覧の 9 種の記録（係の B1 と同じ）から、追加済みだけを新しい順で出す。手の追加済み p08・p02 も、
        //   自動の追加済み p04 も入る。除外・空・保留・非該当・未処理は出ない。開いた直後は読み込み中。閉じない
        SkyAlbumManageScene(
            code: "M1", title: "追加済みの一覧", kind: .added, records: Apply.listMix, photos: Apply.photos(9, 8, 7, 6, 5, 4, 3, 2, 1),
            actions: [],
            expected: SkyAlbumManageOutcome(
                premise: .idle(Apply.listMixCounts), atOpen: .loading, afterLoad: listed(8, 4, 2), afterActions: [], failures: [],
                closeMarks: [false, false], records: Apply.listMix, removeCalls: 0
            )
        ),
        // M2（要件9.11）除外の一覧：同じ記録から、除外だけを新しい順（p09・p03）で出す
        SkyAlbumManageScene(
            code: "M2", title: "除外の一覧", kind: .excluded, records: Apply.listMix, photos: Apply.photos(9, 8, 7, 6, 5, 4, 3, 2, 1),
            actions: [],
            expected: SkyAlbumManageOutcome(
                premise: .idle(Apply.listMixCounts), atOpen: .loading, afterLoad: listed(9, 3), afterActions: [], failures: [],
                closeMarks: [false, false], records: Apply.listMix, removeCalls: 0
            )
        ),
        // M3（要件9.2・9.3）追加済みの p01 を外す：係が外して除外に書き（係の R1 と同じ道）、読み直した一覧から p01 が消える。
        //   p02 は残るので閉じない。窓は無い
        SkyAlbumManageScene(
            code: "M3", title: "外すと一覧から消える", kind: .added, records: [Apply.added(1), Apply.added(2)], photos: Apply.photos(2, 1),
            albums: albumWith(1, 2), actions: [.operate(1)],
            expected: SkyAlbumManageOutcome(
                premise: .idle(Apply.counts(sky: 2, added: 2)), atOpen: .loading, afterLoad: listed(2, 1), afterActions: [listed(2)],
                failures: [nil], closeMarks: [false, false, false], records: [Apply.removedNow(1), Apply.added(2)], removeCalls: 1
            )
        ),
        // M4（要件9.12）除外の p01 を候補に戻す：係が関係なし・未決に戻して書き（係の U1 と同じ道）、読み直した一覧から p01 が消える。
        //   アルバムには触れない（外す口は呼ばない）
        SkyAlbumManageScene(
            code: "M4", title: "戻すと一覧から消える", kind: .excluded, records: [Apply.excluded(1), Apply.excluded(2)],
            photos: Apply.photos(2, 1), actions: [.operate(1)],
            expected: SkyAlbumManageOutcome(
                premise: .idle(Apply.counts(sky: 2, excluded: 2)), atOpen: .loading, afterLoad: listed(2, 1), afterActions: [listed(2)],
                failures: [nil], closeMarks: [false, false, false], records: [Apply.restoredNow(1), Apply.excluded(2)], removeCalls: 0
            )
        ),
        // M5（案 4.：操作の後の読み直しで 0 枚なら閉じる）最後の 1 枚 p01 を外す：読み直した一覧が空になり、閉じる印を立てる
        SkyAlbumManageScene(
            code: "M5", title: "最後の 1 枚を外すと閉じる", kind: .added, records: [Apply.added(1)], photos: Apply.photos(1),
            albums: albumWith(1), actions: [.operate(1)],
            expected: SkyAlbumManageOutcome(
                premise: .idle(Apply.counts(sky: 1, added: 1)), atOpen: .loading, afterLoad: listed(1), afterActions: [listed()],
                failures: [nil], closeMarks: [false, false, true], records: [Apply.removedNow(1)], removeCalls: 1
            )
        ),
        // M6（案 4.：開いたときの読みの 0 枚では閉じない）追加済みは非表示の p01 だけ：件数の画面には入口が出る（件数は記録から数える）が、
        //   一覧はライブラリに無い写真を出さない（案で利用者が承認した読み方）ので空。入ってすぐ閉じない
        SkyAlbumManageScene(
            code: "M6", title: "開いたときの 0 枚では閉じない", kind: .added, records: [Apply.added(1)], photos: [],
            hiddenPhotos: Apply.photos(1), actions: [],
            expected: SkyAlbumManageOutcome(
                premise: .idle(Apply.counts(sky: 1, added: 1)), atOpen: .loading, afterLoad: listed(), afterActions: [], failures: [],
                closeMarks: [false, false], records: [Apply.added(1)], removeCalls: 0
            )
        ),
        // M7（案 4.：失敗があれば窓・読み直す）外す口が断る（写真の側の失敗・係の R4 と同じ道）：窓（removeFailedTitle・外す口の other）を出し、
        //   読み直す（p01 は追加済みのまま一覧に残る）。係の表示は idle のままなので閉じない
        SkyAlbumManageScene(
            code: "M7", title: "外せないと窓を出して読み直す", kind: .added, records: [Apply.added(1)], photos: Apply.photos(1),
            albums: albumWith(1), removeFailure: .other, actions: [.operate(1)],
            expected: SkyAlbumManageOutcome(
                premise: .idle(Apply.counts(sky: 1, added: 1)), atOpen: .loading, afterLoad: listed(1), afterActions: [listed(1)],
                failures: [removeFailedWindow], closeMarks: [false, false, false], records: [Apply.added(1)], removeCalls: 1
            )
        ),
        // M8（案 4.：閉じる印が立っていれば窓も読み直しも無し）記録のアルバム a01 が消えていた（係の R3 と同じ道。reloadState はアルバムを
        //   比べないので、作る前は idle）：外す途中で係が albumMissing になり、閉じる印が立つ。窓は出さず、読み直さない（表示は押す前のまま）
        SkyAlbumManageScene(
            code: "M8", title: "外す途中でアルバムが消えたら閉じる", kind: .added, records: [Apply.added(1)], photos: Apply.photos(1),
            albums: [.deleted], actions: [.operate(1)],
            expected: SkyAlbumManageOutcome(
                premise: .idle(Apply.counts(sky: 1, added: 1)), atOpen: .loading, afterLoad: listed(1), afterActions: [listed(1)],
                failures: [nil], closeMarks: [false, false, true], records: [Apply.added(1)], removeCalls: 0
            )
        ),
        // M9（案 4.：戻すの失敗は全部記録の失敗）除外の p01 を戻すときに記録が書けない（係の U4 と同じ道）：係が storeUnavailable になり、
        //   閉じる印が立つ。窓は出さず、読み直さない。記録は除外のまま
        SkyAlbumManageScene(
            code: "M9", title: "戻すときに記録が書けないと閉じる", kind: .excluded, records: [Apply.excluded(1)], photos: Apply.photos(1),
            commitError: .saveFailed, actions: [.operate(1)],
            expected: SkyAlbumManageOutcome(
                premise: .idle(Apply.counts(sky: 1, excluded: 1)), atOpen: .loading, afterLoad: listed(1), afterActions: [listed(1)],
                failures: [nil], closeMarks: [false, false, true], records: [Apply.excluded(1)], removeCalls: 0
            )
        ),
        // M10（案 4.：操作の間の 2 回目は走っている Task を返す）p01 を外す間に p02 を押す：外す口は 1 回（p01 だけ）。p02 は追加済みのまま
        //   一覧に残る。追加済みを 3 枚にして、読み直しても 0 枚にならないようにした（閉じる印をこの場面の確かめから外す）
        SkyAlbumManageScene(
            code: "M10", title: "外す間に別の写真を押しても外さない", kind: .added,
            records: [Apply.added(1), Apply.added(2), Apply.added(3)], photos: Apply.photos(3, 2, 1), albums: albumWith(1, 2, 3),
            actions: [.operateThenOperate(1, 2)],
            expected: SkyAlbumManageOutcome(
                premise: .idle(Apply.counts(sky: 3, added: 3)), atOpen: .loading, afterLoad: listed(3, 2, 1),
                afterActions: [listed(3, 2)], failures: [nil], closeMarks: [false, false, false],
                records: [Apply.removedNow(1), Apply.added(2), Apply.added(3)], removeCalls: 1
            )
        ),
        // M11（案 4.：係の状態が idle でなくなったら閉じる）開いた後に、画面の外で OFF にされる：係が off になり、閉じる印が立つ。
        //   一覧は読み直さない（表示は開いたときのまま）
        SkyAlbumManageScene(
            code: "M11", title: "開いた後に OFF にされると閉じる", kind: .added, records: [Apply.added(1)], photos: Apply.photos(1),
            actions: [.disableOutside],
            expected: SkyAlbumManageOutcome(
                premise: .idle(Apply.counts(sky: 1, added: 1)), atOpen: .loading, afterLoad: listed(1), afterActions: [listed(1)],
                failures: [nil], closeMarks: [false, false, true], records: [Apply.added(1)], removeCalls: 0
            )
        ),
        // M12（R5・係の B8 と同じ道）開いたときの読みで、写真の並びを読む直前に許可が限定へ下がる：読めない（許可の不足）を出し、
        //   係が needsPermission になって閉じる印が立つ
        SkyAlbumManageScene(
            code: "M12", title: "読む途中で許可が下がると閉じる", kind: .added, records: [Apply.added(1)], photos: Apply.photos(1),
            lowersBeforeListRead: .limited, actions: [],
            expected: SkyAlbumManageOutcome(
                premise: .idle(Apply.counts(sky: 1, added: 1)), atOpen: .loading,
                afterLoad: .unavailable(.permissionInsufficient(.limited)), afterActions: [], failures: [],
                closeMarks: [false, true], records: [Apply.added(1)], removeCalls: 0
            )
        ),
        // M13（案 4.：今の値も受ける＝dropFirst しない）作ったときに係が OFF：作った直後に閉じる印が立つ。開いた読みは何もしない（nil）
        SkyAlbumManageScene(
            code: "M13", title: "作ったときに OFF なら閉じる", kind: .added, storeState: Apply.offState, records: [Apply.added(1)],
            photos: Apply.photos(1), actions: [],
            expected: SkyAlbumManageOutcome(
                premise: .off, atOpen: .loading, afterLoad: .unavailable(nil), afterActions: [], failures: [],
                closeMarks: [true, true], records: [Apply.added(1)], removeCalls: 0
            )
        ),
    ]

    /// 場面の番号と表の番号の全部（重なりの確かめに渡す。場面 → 表の順）
    static var allCodes: [String] {
        allScenes.map(\.code) + SkyAlbumManageRuleTable.rows.map(\.code)
    }

    /// 場面を順に流し、期待と違った項目の破れを、場面の順・項目の順に返す（空なら守れている）
    @MainActor
    static func problems(_ scenes: [SkyAlbumManageScene], _ make: SkyAlbumManageModelFactory) async -> [String] {
        var found: [String] = []
        for scene in scenes {
            let outcome = await run(scene, make)
            let expected = scene.expected
            for item in SkyAlbumManageItem.allCases {
                let differs = switch item {
                case .premise: outcome.premise != expected.premise
                case .atOpen: outcome.atOpen != expected.atOpen
                case .afterLoad: outcome.afterLoad != expected.afterLoad
                case .afterActions: outcome.afterActions != expected.afterActions
                case .failures: outcome.failures != expected.failures
                case .closeMarks: outcome.closeMarks != expected.closeMarks
                case .records: outcome.records != expected.records
                case .removeCalls: outcome.removeCalls != expected.removeCalls
                }
                if differs {
                    found.append(line(scene, item))
                }
            }
        }
        return found
    }

    /// 破れの文
    static func line(_ scene: SkyAlbumManageScene, _ item: SkyAlbumManageItem) -> String {
        "\(scene.label)・\(item.rawValue)：期待と違う"
    }

    /// 1 つの場面を組んで流す（係も ViewModel も主スレッドの上で作り、主スレッドから呼ぶ）
    @MainActor
    private static func run(_ scene: SkyAlbumManageScene, _ make: SkyAlbumManageModelFactory) async -> SkyAlbumManageOutcome {
        let library = Apply.makeLibrary(
            photos: scene.photos, hiddenPhotos: scene.hiddenPhotos, albums: scene.albums, removeFailure: scene.removeFailure
        )
        let store = FakeSkyRecordStore(records: scene.records, state: scene.storeState)
        store.errors.commit = scene.commitError
        let coordinator = SkyAlbumReviewScript.coordinator(library: library, store: store)

        // 作りたての係は off（まだ何も読んでいない）。状態を今に合わせてから ViewModel を作る（何も書かず・送らない口）
        await coordinator.reloadState()
        let premise = coordinator.state

        // 許可を下げる場面は、作る前の読み（reloadState）が終わってから仕掛ける（下げるのは ViewModel の開いたときの読みだけ）。
        // reloadState は写真の並びを読まないので、仕掛けた後の最初のスキャンの範囲の読みは open のものになる
        if let lowered = scene.lowersBeforeListRead {
            library.setCallHook { call in
                if case .scanTargets = call {
                    library.authorization = lowered
                }
            }
        }

        let model = make(coordinator, scene.kind)
        // 作った直後の閉じる印（購読した瞬間に流れる今の値を受けたか）
        var closeMarks = [model.shouldClose]
        let opening = model.open()
        // 開いた直後（主スレッドを手放す前）
        let atOpen = model.display
        await ScanScript.wait(opening, upTo: Script.streamTimeoutSeconds)
        let afterLoad = model.display
        closeMarks.append(model.shouldClose)

        var afterActions: [Display] = []
        var failures: [Failure?] = []
        for action in scene.actions {
            var tasks: [Task<Void, Never>] = []
            switch action {
            case let .operate(number):
                tasks = [model.operate(photo(number))]
            case let .operateThenOperate(first, second):
                // 2 つ目は 1 つ目の操作の間に押される（1 つ目の Task が走り出す前に、同期で続けて呼ぶ）
                tasks = [model.operate(photo(first)), model.operate(photo(second))]
            case .disableOutside:
                // 画面の外の操作（係の口を直に呼び、終わりまで待つ）
                await coordinator.setEnabled(false)
            }
            // 返った Task を全部待つ（片方しか待たないと、手の後の表示・窓・閉じる印が時間しだいになる）
            for task in tasks {
                await ScanScript.wait(task, upTo: Script.streamTimeoutSeconds)
            }
            afterActions.append(model.display)
            failures.append(model.failure)
            closeMarks.append(model.shouldClose)
        }
        library.setCallHook(nil)

        // 場面の後の外す呼び出しの数（場面の始めから。門で止めたものも含む）
        let removeCalls = library.calls.filter { call in
            if case .remove = call {
                return true
            }
            return false
        }.count
        // 場面の後の記録（決めたエラーを外してから読む。場面は終わっているので、外しても結果は変わらない）
        store.errors = FakeSkyRecordStore.Errors()
        let records = try? await store.records(.all)
        return SkyAlbumManageOutcome(
            premise: premise, atOpen: atOpen, afterLoad: afterLoad, afterActions: afterActions, failures: failures,
            closeMarks: closeMarks, records: records, removeCalls: removeCalls
        )
    }
}

// MARK: - 決め方の表

/// T 行の入力（どの決め方に、何を渡すか）
enum SkyAlbumManageRuleInput: Equatable {
    /// 一覧の画面の題を決める
    case title(SkyAlbumManageViewModel.Kind)
    /// 1 枚の操作を決める
    case action(SkyAlbumManageViewModel.Kind)
    /// 操作の失敗の窓の題を決める
    case failureTitle(SkyAlbumManageViewModel.Kind)
    /// 係の状態で、一覧の画面を閉じるかを決める
    case closes(SkyAlbumFeatureState)
    /// 係の読みの結果から、出すものを決める
    case display(SkyManageReadOutcome, SkyAlbumManageViewModel.Kind)
}

/// T 行の答え
enum SkyAlbumManageRuleAnswer: Equatable {
    /// 文の鍵（題・窓の題）
    case key(SkyAlbumCopy.Key)
    /// 1 枚の操作
    case action(SkyAlbumManageViewModel.Action)
    /// 閉じるか
    case closes(Bool)
    /// 出すもの
    case display(SkyAlbumManageViewModel.Display)
}

/// T 行：入力から答え
struct SkyAlbumManageRuleRow {
    let code: String
    let title: String
    let input: SkyAlbumManageRuleInput
    let expected: SkyAlbumManageRuleAnswer

    /// 破れの文に出す名前
    var label: String {
        "\(code) \(title)"
    }
}

/// 決め方の表（T 行と流し手・タスク15.8）
enum SkyAlbumManageRuleTable {
    private typealias Apply = SkyAlbumCoordinatorApplyScript

    /// 本物の決め方
    static let real: SkyAlbumManageRuleDecider = { input in
        switch input {
        case let .title(kind):
            .key(SkyAlbumManageViewModel.title(of: kind))
        case let .action(kind):
            .action(SkyAlbumManageViewModel.action(of: kind))
        case let .failureTitle(kind):
            .key(SkyAlbumManageViewModel.failureTitle(of: kind))
        case let .closes(state):
            .closes(SkyAlbumManageViewModel.closes(on: state))
        case let .display(outcome, kind):
            .display(SkyAlbumManageViewModel.display(from: outcome, kind: kind))
        }
    }

    /// 読めた結果の見本（追加済みは p01、除外は p02。種類を取り違えると答えが変わるように、2 つの並びを違えておく）
    private static let readOne = SkyManageReadOutcome.read(
        added: [SkyFixture.photo(1)], autoAdded: [], excluded: [SkyFixture.photo(2)]
    )

    /// T 行（T1〜T17）
    static let rows: [SkyAlbumManageRuleRow] = [
        // 題（案 3.：ナビの題は title(of: kind)）
        SkyAlbumManageRuleRow(code: "T1", title: "追加済みの題", input: .title(.added), expected: .key(.addedListTitle)),
        SkyAlbumManageRuleRow(code: "T2", title: "除外の題", input: .title(.excluded), expected: .key(.excludedListTitle)),
        // 操作（要件9.2：追加済みは外す・要件9.12：除外は戻す）
        SkyAlbumManageRuleRow(code: "T3", title: "追加済みの操作", input: .action(.added), expected: .action(.remove)),
        SkyAlbumManageRuleRow(code: "T4", title: "除外の操作", input: .action(.excluded), expected: .action(.restore)),
        // 窓の題（案 4.：removeFailedTitle／restoreFailedTitle）
        SkyAlbumManageRuleRow(code: "T5", title: "追加済みの窓の題", input: .failureTitle(.added), expected: .key(.removeFailedTitle)),
        SkyAlbumManageRuleRow(code: "T6", title: "除外の窓の題", input: .failureTitle(.excluded), expected: .key(.restoreFailedTitle)),
        // 閉じるか（案 4.：idle 以外で閉じる。係の状態 7 種類）
        SkyAlbumManageRuleRow(
            code: "T7", title: "件数の画面では閉じない", input: .closes(.idle(Apply.counts(sky: 1, added: 1))), expected: .closes(false)
        ),
        SkyAlbumManageRuleRow(code: "T8", title: "OFF で閉じる", input: .closes(.off), expected: .closes(true)),
        SkyAlbumManageRuleRow(
            code: "T9", title: "許可が足りないと閉じる", input: .closes(.needsPermission(.limited)), expected: .closes(true)
        ),
        SkyAlbumManageRuleRow(
            code: "T10", title: "初回スキャンの前で閉じる", input: .closes(.readyForInitialScan), expected: .closes(true)
        ),
        SkyAlbumManageRuleRow(
            code: "T11", title: "スキャン中で閉じる",
            input: .closes(.scanning(SkyAlbumCoordinatorScanScript.progress(.newPhotos, total: 1, .running))), expected: .closes(true)
        ),
        SkyAlbumManageRuleRow(
            code: "T12", title: "アルバムが消えたら閉じる", input: .closes(.albumMissing(Apply.counts(sky: 1, added: 1))),
            expected: .closes(true)
        ),
        SkyAlbumManageRuleRow(
            code: "T13", title: "記録が読めないと閉じる", input: .closes(.storeUnavailable(.storeUnreadable)), expected: .closes(true)
        ),
        // 出すもの（読めたら種類の並び・読めなければその理由）
        SkyAlbumManageRuleRow(
            code: "T14", title: "読めた・追加済み", input: .display(readOne, .added), expected: .display(.list([SkyFixture.photo(1)]))
        ),
        SkyAlbumManageRuleRow(
            code: "T15", title: "読めた・除外", input: .display(readOne, .excluded), expected: .display(.list([SkyFixture.photo(2)]))
        ),
        SkyAlbumManageRuleRow(
            code: "T16", title: "何もしなかった", input: .display(.notRead(nil), .added), expected: .display(.unavailable(nil))
        ),
        SkyAlbumManageRuleRow(
            code: "T17", title: "読めなかった", input: .display(.notRead(.storeUnreadable), .excluded),
            expected: .display(.unavailable(.storeUnreadable))
        ),
    ]

    /// 表の行が、種類と係の状態を全部覆うか（覆わなければ破れにする。行の取りこぼしで緑にならないため）
    static let uncoveredLine = "T 行が種類と係の状態を全部覆わない"

    /// 破れの文
    static func line(_ row: SkyAlbumManageRuleRow) -> String {
        "\(row.label)・答え：期待と違う"
    }

    /// 表を流し、期待と違った行の破れを、行の順に返す（空なら守れている）。最後に、表が全部を覆うかを見る
    @MainActor
    static func problems(_ decide: SkyAlbumManageRuleDecider) -> [String] {
        var found = rows.compactMap { row in
            decide(row.input) == row.expected ? nil : line(row)
        }
        if Set(rows.map { coverage($0.input) }) != allCoverage {
            found.append(uncoveredLine)
        }
        return found
    }

    // MARK: 覆うかの確かめ

    /// 係の状態の種類の名前（default を書かない＝状態の種類が増えたら、ここが組めなくなり、表に行を足す合図になる）
    private static func stateName(_ state: SkyAlbumFeatureState) -> String {
        switch state {
        case .off: "off"
        case .readyForInitialScan: "readyForInitialScan"
        case .needsPermission: "needsPermission"
        case .scanning: "scanning"
        case .idle: "idle"
        case .albumMissing: "albumMissing"
        case .storeUnavailable: "storeUnavailable"
        }
    }

    /// 係の状態の種類の名前の全部（7 種類。stateName と同じ名前）
    private static let allStateNames = [
        "off", "readyForInitialScan", "needsPermission", "scanning", "idle", "albumMissing", "storeUnavailable",
    ]

    /// 1 行が覆う組（決め方・種類か状態の種類）
    private static func coverage(_ input: SkyAlbumManageRuleInput) -> String {
        switch input {
        case let .title(kind): "題・\(kind)"
        case let .action(kind): "操作・\(kind)"
        case let .failureTitle(kind): "窓の題・\(kind)"
        case let .closes(state): "閉じるか・\(stateName(state))"
        case let .display(.read(_, _, _), kind): "出すもの・読めた・\(kind)"
        case .display(.notRead(_), _): "出すもの・読めない"
        }
    }

    /// 覆うべき組の全部（種類ごとの題・操作・窓の題・読めた出すもの、状態の種類ごとの閉じるか、読めない出すもの）
    @MainActor
    private static var allCoverage: Set<String> {
        var all: Set<String> = ["出すもの・読めない"]
        for kind in SkyAlbumManageViewModel.Kind.allCases {
            all.formUnion(["題・\(kind)", "操作・\(kind)", "窓の題・\(kind)", "出すもの・読めた・\(kind)"])
        }
        for name in allStateNames {
            all.insert("閉じるか・\(name)")
        }
        return all
    }
}

// MARK: - 本物の確かめ

final class SkyAlbumManageViewModelTests: XCTestCase {
    /// 台本（M1〜M13）と決め方の表（T1〜T17）：本物の ViewModel と決め方では、どの場面・行のどの項目も期待どおりで、
    /// 番号が全体で重ならず、表が種類と係の状態を全部覆う
    @MainActor
    func testManageScriptAndRulesHold() async {
        let script = await SkyAlbumManageScript.problems(SkyAlbumManageScript.allScenes, SkyAlbumManageScript.real)
        let rules = SkyAlbumManageRuleTable.problems(SkyAlbumManageRuleTable.real)
        XCTAssertEqual(SkyRuleTable.holdProblems(labels: SkyAlbumManageScript.allCodes, problems: script + rules), [])
    }
}
