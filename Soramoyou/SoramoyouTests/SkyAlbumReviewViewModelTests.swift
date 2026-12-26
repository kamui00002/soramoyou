//
//  SkyAlbumReviewViewModelTests.swift ⭐️
//  SoramoyouTests
//
//  空写真の自動アルバムの候補の確認の画面の状態（SkyAlbumReviewViewModel）のテスト（Kiro sky-photo-auto-album タスク15.6・
//  要件7.1〜7.4・7.8・7.11・2026-12-06 の問1〜問3）
//
//  - 台本は G 場面（G1〜G6）。偽物の写真ライブラリと記録で組んだ本物の係に、ViewModel を載せて流し、場面ごとに 7 つの項目を見て、
//    期待と違った項目の破れを「場面・項目：期待と違う」で返す。本物では破れが空になることを見る（SkyRuleTable.holdProblems を通す）。
//    期待は直に書く（本物と同じ計算で作らない）
//  - 見る項目：開いた直後（open を呼んだ直後・主スレッドを手放す前）／読み終えた後／操作の後（操作ごと・書き終わりまで待つ）／
//    書けなかった理由／記録（場面の後の写真の記録。偽物の記録のエラーを外してから読む）／開き直した後／縮小画像（取り出せたか）
//  - 「開き直した後」は、同じ偽物の記録と写真ライブラリの上に、新しい係と新しい ViewModel を作って読んだ表示（同じ係のままだと、
//    係のメモリの値で緑になりうるため。相談役の指摘で決めた）。記録の全部を読むエラーは開き直しにも効く（G4）
//  - 6 マスの表（L1〜L6）：区画と選択から、見た目とボタンを決める関数（cell）を表で確かめる。見る項目は見た目・ボタン
//  - 陽性対照は SkyAlbumReviewViewModelPositiveControlTests（壊した ViewModel の写し）
//  - 限り：画面（SwiftUI の body）・縮小画像を見えている間だけ持つこと・NavigationLink で入るたびに ViewModel を作り直すこと・
//    書けなかったときに最初の画面へ戻されることは、このテストでは流れない（シミュレーターで見る）
//
//  タスク15.7 で足したこと：
//  - 確定の台本（K1〜K11）：偽物の写真ライブラリを P の流し手と同じ組み方（SkyAlbumCoordinatorApplyScript.makeLibrary）で組み、
//    本物の係に ViewModel を載せて流す。見る項目は 8 つ：押した直後の帯／手の後の表示・帯・失敗・同じ名前の一覧・閉じる印／
//    場面の後の記録／加える口の呼び出しの数。2 つ押す手は、返った Task を両方待ってから「手の後」を読む
//  - 帯と失敗の文の表（M1〜M14）：confirmBar と failureLines を表で確かめる
//  - 限り：帯・下から出る画面・自分で閉じる動き・シートの出し直し（T11）は SwiftUI の body なので流れない。前の書き込みを待ってから
//    確定すること・名前を作ったときに 1 回決めることには、陽性対照を置いていない（検証済みとは言わない）
//

import Foundation
@testable import Soramoyou
import UIKit
import XCTest

// MARK: - 画面の口

/// 候補の確認の画面の状態の口（本物の ViewModel と、陽性対照の壊した ViewModel を、同じ台本に流す・タスク15.6）
@MainActor
protocol SkyAlbumReviewModelUnderTest: AnyObject {
    /// 今出すもの
    var display: SkyAlbumReviewViewModel.Display { get }
    /// 書けなかった理由
    var writeFailure: SkyAlbumError? { get }
    /// 画面を開いた
    @discardableResult
    func open() -> Task<Void, Never>
    /// 空の「入れない」
    @discardableResult
    func drop(_ id: SkyPhotoID) -> Task<Void, Never>
    /// 保留の「入れる」
    @discardableResult
    func adopt(_ id: SkyPhotoID) -> Task<Void, Never>
    /// 「元に戻す」
    @discardableResult
    func undo(_ id: SkyPhotoID) -> Task<Void, Never>
    /// 縮小画像を取り出す
    func thumbnail(for id: SkyPhotoID, pixelSize: CGSize) async -> UIImage?
    /// 今の帯（タスク15.7）
    var confirmBar: SkyAlbumReviewViewModel.ConfirmBar? { get }
    /// 確定の失敗（タスク15.7）
    var applyFailure: SkyAlbumReviewViewModel.ApplyFailure? { get }
    /// 同じ名前のアルバムの一覧（タスク15.7）
    var albumChoices: [SkyAlbumSummary]? { get }
    /// 確定が成功したか（タスク15.7）
    var finished: Bool { get }
    /// 追加を確定する（タスク15.7）
    @discardableResult
    func confirm() -> Task<Void, Never>
    /// 同じ名前のアルバムから選んだ（タスク15.7）
    @discardableResult
    func chooseAlbum(_ choice: SkyAlbumChoice) -> Task<Void, Never>
    /// 同じ名前のアルバムを選ばずに閉じた（タスク15.7）
    func dismissAlbumChoice()
}

extension SkyAlbumReviewViewModel: SkyAlbumReviewModelUnderTest {}

/// 帯と失敗の文の決め方の形（M 行の入力から答え。決め方は ViewModel の静的関数なのでメインアクター・タスク15.7）
typealias SkyAlbumReviewBarDecider = @MainActor (_ input: SkyAlbumReviewBarInput) -> SkyAlbumReviewBarAnswer

/// ViewModel を作る関数の形（係を受け取る）
typealias SkyAlbumReviewModelFactory = @MainActor (_ coordinator: SkyAlbumCoordinator) -> any SkyAlbumReviewModelUnderTest

/// 6 マスの表の決め方の形（区画と選択から、見た目とボタン。決め方は ViewModel の静的関数なのでメインアクター）
typealias SkyAlbumReviewCellDecider = @MainActor (_ section: SkyAlbumReviewViewModel.Section, _ choice: SkyReviewChoice)
    -> SkyAlbumReviewViewModel.Cell

// MARK: - 場面の型

/// G 場面の操作（読み終えた後に、順に流す。どれも書き終わりまで待つ）
enum SkyAlbumReviewAction: Equatable {
    /// 空の「入れない」（写真の番号）
    case drop(Int)
    /// 保留の「入れる」
    case adopt(Int)
    /// 「元に戻す」
    case undo(Int)
    /// 「入れない」と「元に戻す」を、前の書き込みを待たずに続けて押し、両方の終わりを待つ
    case dropThenUndo(Int)
    /// 画面の外で、その写真の記録を除外にする（読んだ後に候補でなくなった形を作る。関係だけを書き換える）
    case excludeInStore(Int)
}

/// G 場面で見る項目（破れの文に出す名前）
enum SkyAlbumReviewItem: String, CaseIterable {
    case atOpen = "開いた直後"
    case afterLoad = "読み終えた後"
    case afterActions = "操作の後"
    case writeFailure = "書けなかった理由"
    case records = "記録"
    case reopened = "開き直した後"
    case thumbnails = "縮小画像"
}

/// G 場面の結果（と期待）
struct SkyAlbumReviewOutcome: Equatable {
    /// open を呼んだ直後の表示
    let atOpen: SkyAlbumReviewViewModel.Display
    /// 開いたときの読みが終わった後の表示
    let afterLoad: SkyAlbumReviewViewModel.Display
    /// 操作ごとの、終わった後の表示（操作の順）
    let afterActions: [SkyAlbumReviewViewModel.Display]
    /// 場面の後の書けなかった理由
    let writeFailure: SkyAlbumError?
    /// 場面の後の写真の記録（識別子の順。読めなければ nil）
    let records: [SkyPhotoRecord]?
    /// 新しい係と新しい ViewModel で開き直した後の表示
    let reopened: SkyAlbumReviewViewModel.Display
    /// 縮小画像を取り出せたか（場面に書いた写真の順。既定は無し）
    var thumbnails: [Bool] = []
}

/// G 場面の 1 つ
struct SkyAlbumReviewScene {
    let code: String
    let title: String
    /// はじめの写真の記録（状態の行は ON・全写真・初回スキャン済み）
    let records: [SkyPhotoRecord]
    /// 写真ライブラリの写真（新しい順）
    let photos: [SkyPhotoID]
    /// 記録の全部を読むときに偽物の記録が投げるエラー（はじめから・開き直しにも効く。既定は投げない）
    var recordsError: SkyAlbumError?
    /// 開いた後に、書くときに偽物の記録が投げるエラー（既定は投げない）
    var commitErrorAfterOpen: SkyAlbumError?
    /// 読み終えた後に流す操作
    let actions: [SkyAlbumReviewAction]
    /// 縮小画像を取り出す写真の番号（既定は無し）
    var thumbnailNumbers: [Int] = []
    let expected: SkyAlbumReviewOutcome

    /// 破れの文に出す名前
    var label: String {
        "\(code) \(title)"
    }
}

// MARK: - 台本

/// G 場面の台本（場面の表と流し手・タスク15.6）
enum SkyAlbumReviewScript {
    private typealias Script = SkyAlbumCoordinatorScript
    private typealias OpenScript = SkyAlbumCoordinatorOpenScript
    private typealias ScanScript = SkyAlbumCoordinatorScanScript
    private typealias Apply = SkyAlbumCoordinatorApplyScript
    typealias Display = SkyAlbumReviewViewModel.Display
    typealias Candidate = SkyAlbumReviewViewModel.Candidate

    /// 本物の ViewModel（設定の名前は台本の決まった名前・タスク15.7。G 場面は名前を見ない）
    static let real: SkyAlbumReviewModelFactory = { coordinator in
        SkyAlbumReviewViewModel(coordinator: coordinator, configuredAlbumTitle: Apply.decidedTitle)
    }

    /// 写真の識別子
    static func photo(_ number: Int) -> SkyPhotoID {
        SkyFixture.photo(number)
    }

    /// 写真の並び（書いた順）
    static func photos(_ numbers: Int...) -> [SkyPhotoID] {
        numbers.map(SkyFixture.photo)
    }

    /// 一覧の 1 枚（既定は未決）
    static func candidate(_ number: Int, _ choice: SkyReviewChoice = .undecided) -> Candidate {
        Candidate(id: SkyFixture.photo(number), choice: choice)
    }

    /// 画面の外で除外にした写真の記録（関係だけを書き換えた空。未決・見本の時刻）
    static func excludedOutside(_ number: Int) -> SkyPhotoRecord {
        SkyFixture.record(number, SkyFixture.judged(.sky), membership: .excluded)
    }

    /// 全部の場面（G1〜G6）
    static let allScenes: [SkyAlbumReviewScene] = [
        // G1（要件7.1・問2）8 種の記録で開く：読み込み中の後に、空は p07（外した）・p01、保留は p08（採った）・p02 の順の一覧。
        //   非該当・追加済み・除外・未処理は出ない。縮小画像は取り出せる。開き直しても同じ
        SkyAlbumReviewScene(
            code: "G1", title: "候補を開く", records: Apply.reviewMix, photos: photos(8, 7, 6, 5, 4, 3, 2, 1), actions: [],
            thumbnailNumbers: [7],
            expected: SkyAlbumReviewOutcome(
                atOpen: .loading,
                afterLoad: .list(sky: [candidate(7, .dropped), candidate(1)], hold: [candidate(8, .adopted), candidate(2)]),
                afterActions: [], writeFailure: nil, records: Apply.reviewMix,
                reopened: .list(sky: [candidate(7, .dropped), candidate(1)], hold: [candidate(8, .adopted), candidate(2)]),
                thumbnails: [true]
            )
        ),
        // G2（要件7.2〜7.4・7.8）空を外す→元に戻す→保留を採る：押すたびに表示が変わり、記録に書かれ、開き直しても出る
        SkyAlbumReviewScene(
            code: "G2", title: "外す・元に戻す・採る", records: [Apply.plain(1), Apply.hold(2)], photos: photos(2, 1),
            actions: [.drop(1), .undo(1), .adopt(2)],
            expected: SkyAlbumReviewOutcome(
                atOpen: .loading,
                afterLoad: .list(sky: [candidate(1)], hold: [candidate(2)]),
                afterActions: [
                    .list(sky: [candidate(1, .dropped)], hold: [candidate(2)]),
                    .list(sky: [candidate(1)], hold: [candidate(2)]),
                    .list(sky: [candidate(1)], hold: [candidate(2, .adopted)]),
                ],
                writeFailure: nil,
                records: [Apply.chosen(1, .sky, .undecided), Apply.chosen(2, .hold, .adopted)],
                reopened: .list(sky: [candidate(1)], hold: [candidate(2, .adopted)])
            )
        ),
        // G3（相談役の指摘で決めた）開いた後に書けなくなる：外すと、表示は記録の値（未決）に戻り、理由（保存の失敗）を持つ。記録は変わらない
        SkyAlbumReviewScene(
            code: "G3", title: "書けない", records: [Apply.plain(1)], photos: photos(1), commitErrorAfterOpen: .saveFailed,
            actions: [.drop(1)],
            expected: SkyAlbumReviewOutcome(
                atOpen: .loading, afterLoad: .list(sky: [candidate(1)], hold: []),
                afterActions: [.list(sky: [candidate(1)], hold: [])],
                writeFailure: .saveFailed, records: [Apply.plain(1)], reopened: .list(sky: [candidate(1)], hold: [])
            )
        ),
        // G4（P9）記録が読めない：読めない（理由つき）を出す。押しても一覧に無いので書かない。開き直しても読めない
        SkyAlbumReviewScene(
            code: "G4", title: "読めない", records: [Apply.plain(1)], photos: photos(1), recordsError: .storeUnreadable,
            actions: [.drop(1)],
            expected: SkyAlbumReviewOutcome(
                atOpen: .loading, afterLoad: .unavailable(.storeUnreadable), afterActions: [.unavailable(.storeUnreadable)],
                writeFailure: nil, records: [Apply.plain(1)], reopened: .unavailable(.storeUnreadable)
            )
        ),
        // G5（相談役の指摘で決めた）読んだ後に候補でなくなった（画面の外で除外になった）写真を外す：係は何もせず、表示は記録の値に戻る。
        //   開き直すと出ない
        SkyAlbumReviewScene(
            code: "G5", title: "何もしなかったら戻す", records: [Apply.plain(1)], photos: photos(1),
            actions: [.excludeInStore(1), .drop(1)],
            expected: SkyAlbumReviewOutcome(
                atOpen: .loading, afterLoad: .list(sky: [candidate(1)], hold: []),
                afterActions: [.list(sky: [candidate(1)], hold: []), .list(sky: [candidate(1)], hold: [])],
                writeFailure: nil, records: [excludedOutside(1)], reopened: .list(sky: [], hold: [])
            )
        ),
        // G6（Claudeが決めた：押した順に書く）「入れない」と「元に戻す」を続けて押す：最後の手（未決）が表示にも記録にも残る
        SkyAlbumReviewScene(
            code: "G6", title: "続けて押す", records: [Apply.plain(1)], photos: photos(1), actions: [.dropThenUndo(1)],
            expected: SkyAlbumReviewOutcome(
                atOpen: .loading, afterLoad: .list(sky: [candidate(1)], hold: []),
                afterActions: [.list(sky: [candidate(1)], hold: [])],
                writeFailure: nil, records: [Apply.chosen(1, .sky, .undecided)], reopened: .list(sky: [candidate(1)], hold: [])
            )
        ),
    ]

    /// 場面を順に流し、期待と違った項目の破れを、場面の順・項目の順に返す（空なら守れている）
    @MainActor
    static func problems(_ scenes: [SkyAlbumReviewScene], _ make: SkyAlbumReviewModelFactory) async -> [String] {
        var found: [String] = []
        for scene in scenes {
            let outcome = await run(scene, make)
            let expected = scene.expected
            for item in SkyAlbumReviewItem.allCases {
                let differs = switch item {
                case .atOpen: outcome.atOpen != expected.atOpen
                case .afterLoad: outcome.afterLoad != expected.afterLoad
                case .afterActions: outcome.afterActions != expected.afterActions
                case .writeFailure: outcome.writeFailure != expected.writeFailure
                case .records: outcome.records != expected.records
                case .reopened: outcome.reopened != expected.reopened
                case .thumbnails: outcome.thumbnails != expected.thumbnails
                }
                if differs {
                    found.append(line(scene, item))
                }
            }
        }
        return found
    }

    /// 破れの文
    static func line(_ scene: SkyAlbumReviewScene, _ item: SkyAlbumReviewItem) -> String {
        "\(scene.label)・\(item.rawValue)：期待と違う"
    }

    /// 1 つの場面を組んで流す（係も ViewModel も主スレッドの上で作り、主スレッドから呼ぶ）
    @MainActor
    private static func run(_ scene: SkyAlbumReviewScene, _ make: SkyAlbumReviewModelFactory) async -> SkyAlbumReviewOutcome {
        let library = FakeSkyLibrary(photos: scene.photos)
        let store = FakeSkyRecordStore(records: scene.records, state: OpenScript.onState)
        store.errors.records = scene.recordsError

        let model = make(coordinator(library: library, store: store))
        let opening = model.open()
        // 開いた直後（主スレッドを手放す前）
        let atOpen = model.display
        await ScanScript.wait(opening, upTo: Script.streamTimeoutSeconds)
        let afterLoad = model.display

        if let error = scene.commitErrorAfterOpen {
            store.errors.commit = error
        }
        var afterActions: [Display] = []
        for action in scene.actions {
            switch action {
            case let .drop(number):
                await ScanScript.wait(model.drop(photo(number)), upTo: Script.streamTimeoutSeconds)
            case let .adopt(number):
                await ScanScript.wait(model.adopt(photo(number)), upTo: Script.streamTimeoutSeconds)
            case let .undo(number):
                await ScanScript.wait(model.undo(photo(number)), upTo: Script.streamTimeoutSeconds)
            case let .dropThenUndo(number):
                // 前の書き込みを待たずに続けて押す（2 つ目は 1 つ目の書き込みの前に押される）
                let first = model.drop(photo(number))
                let second = model.undo(photo(number))
                await ScanScript.wait(first, upTo: Script.streamTimeoutSeconds)
                await ScanScript.wait(second, upTo: Script.streamTimeoutSeconds)
            case let .excludeInStore(number):
                // 画面の外で除外にする（関係だけを書き換える。テストの準備なので、偽物の記録へ直に書く）
                if var record = try? await store.records(.ids([photo(number)])).first {
                    record.membership = .excluded
                    try? await store.commit(SkyRecordBatch(upserts: [record]))
                }
            }
            afterActions.append(model.display)
        }

        var thumbnails: [Bool] = []
        for number in scene.thumbnailNumbers {
            let image = await model.thumbnail(for: photo(number), pixelSize: CGSize(width: 90, height: 90))
            thumbnails.append(image != nil)
        }
        let writeFailure = model.writeFailure

        // 開き直す：同じ偽物の記録と写真ライブラリの上に、新しい係と新しい ViewModel を作って読む
        let reopenedModel = make(coordinator(library: library, store: store))
        await ScanScript.wait(reopenedModel.open(), upTo: Script.streamTimeoutSeconds)
        let reopened = reopenedModel.display

        // 場面の後の記録（決めたエラーを外してから読む。場面は終わっているので、外しても結果は変わらない）
        store.errors = FakeSkyRecordStore.Errors()
        let records = try? await store.records(.all)
        return SkyAlbumReviewOutcome(
            atOpen: atOpen, afterLoad: afterLoad, afterActions: afterActions, writeFailure: writeFailure, records: records,
            reopened: reopened, thumbnails: thumbnails
        )
    }

    /// 偽物の写真ライブラリと記録で、本物の係を組む（最初の画面の台本と同じ組み方。確定の台本〔K 場面〕でも使う・タスク15.7）
    @MainActor
    static func coordinator(library: FakeSkyLibrary, store: FakeSkyRecordStore) -> SkyAlbumCoordinator {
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
        return SkyAlbumCoordinator(
            permission: parts.permission, store: parts.store, scanner: parts.scanner, reader: parts.reader,
            history: parts.history, configuration: parts.configuration, conditions: parts.conditions, exit: parts.exit,
            notificationCenter: parts.notificationCenter, uptime: parts.uptime, now: parts.now, logEvent: parts.logEvent,
            recordError: parts.recordError
        )
    }
}

// MARK: - 確定の台本（タスク15.7）

/// K 場面の手（読み終えた後に、順に流す。どの手も、返った Task を全部待ってから「手の後」を読む）
enum SkyAlbumReviewConfirmAction: Equatable {
    /// 空の「入れない」（写真の番号）
    case drop(Int)
    /// 保留の「入れる」
    case adopt(Int)
    /// 下の帯の確定
    case confirm
    /// 確定を、待たずに 2 回押す（2 つの Task を両方待つ）
    case confirmTwice
    /// 確定を押した直後に、待たずに「入れない」を押す（2 つの Task を両方待つ）
    case confirmThenDrop(Int)
    /// 同じ名前のアルバムから選ぶ
    case choose(SkyAlbumChoice)
    /// 同じ名前のアルバムを選ばずに閉じる
    case dismissChoice
    /// 画面の外で、その写真の記録を除外にする（関係だけを書き換える。G 場面と同じ）
    case excludeInStore(Int)
}

/// K 場面で見る項目（破れの文に出す名前）
enum SkyAlbumReviewConfirmItem: String, CaseIterable {
    case pressedBars = "押した直後の帯"
    case displays = "手の後の表示"
    case bars = "手の後の帯"
    case failures = "手の後の失敗"
    case choices = "手の後の同じ名前の一覧"
    case finished = "手の後の閉じる印"
    case records = "場面の後の記録"
    case addCalls = "加える口の呼び出しの数"
}

/// K 場面の結果（と期待）。どれも手の順
struct SkyAlbumReviewConfirmOutcome: Equatable {
    /// 押した直後の帯（その手の同期の呼び出しを全部終えた直後・主スレッドを手放す前。画面の外の手は、書く前）
    let pressedBars: [SkyAlbumReviewViewModel.ConfirmBar?]
    /// 手の後の表示
    let displays: [SkyAlbumReviewViewModel.Display]
    /// 手の後の帯
    let bars: [SkyAlbumReviewViewModel.ConfirmBar?]
    /// 手の後の確定の失敗
    let failures: [SkyAlbumReviewViewModel.ApplyFailure?]
    /// 手の後の同じ名前のアルバムの一覧
    let choices: [[SkyAlbumSummary]?]
    /// 手の後の閉じる印
    let finished: [Bool]
    /// 場面の後の写真の記録（識別子の順。読めなければ nil）
    let records: [SkyPhotoRecord]?
    /// 手の後の、偽物の写真ライブラリの加える口の呼び出しの数（場面の始めからの足し上げ）
    let addCalls: [Int]
}

/// K 場面の 1 つ
struct SkyAlbumReviewConfirmScene {
    let code: String
    let title: String
    /// はじめの状態の行（既定は ON・全写真・初回スキャン済み・アルバムの ID は a01）
    var storeState: SkyAlbumStoreState = SkyAlbumCoordinatorOpenScript.onState
    /// はじめの写真の記録
    let records: [SkyPhotoRecord]
    /// 写真ライブラリの写真（新しい順）
    let photos: [SkyPhotoID]
    /// 専用アルバムのはじめの様子（並べた順に a01・a02）
    var albums: [SkyAlbumCoordinatorApplyAlbum] = []
    /// 真なら、アルバムを作る口が createFailed(.other) で断る
    var createFails = false
    /// 加える口の失敗（nil なら断らない）
    var addFailure: SkyPhotoKitFailure?
    let actions: [SkyAlbumReviewConfirmAction]
    let expected: SkyAlbumReviewConfirmOutcome

    /// 破れの文に出す名前
    var label: String {
        "\(code) \(title)"
    }
}

/// K 場面の台本（場面の表と流し手・タスク15.7）。偽物の写真ライブラリは P の流し手と同じ組み方（makeLibrary）で組み、
/// 本物の係に ViewModel を載せて流す。期待は直に書く
enum SkyAlbumReviewConfirmScript {
    private typealias Script = SkyAlbumCoordinatorScript
    private typealias ScanScript = SkyAlbumCoordinatorScanScript
    private typealias Apply = SkyAlbumCoordinatorApplyScript
    private typealias Review = SkyAlbumReviewScript
    typealias Display = SkyAlbumReviewViewModel.Display
    typealias Bar = SkyAlbumReviewViewModel.ConfirmBar

    /// 写真の識別子
    static func photo(_ number: Int) -> SkyPhotoID {
        SkyFixture.photo(number)
    }

    /// 一覧の 1 枚（既定は未決）
    private static func c(_ number: Int, _ choice: SkyReviewChoice = .undecided) -> SkyAlbumReviewViewModel.Candidate {
        Review.candidate(number, choice)
    }

    /// 帯（既定は確定のボタン・押せる）
    private static func bar(_ count: Int, retry: Bool = false, enabled: Bool = true) -> Bar? {
        Bar(count: count, button: retry ? .retryAddButton : .confirmAddButton, enabled: enabled)
    }

    /// 確定の失敗
    private static func failure(_ count: Int, _ reason: SkyAlbumError) -> SkyAlbumReviewViewModel.ApplyFailure? {
        SkyAlbumReviewViewModel.ApplyFailure(count: count, reason: reason)
    }

    /// 決まった名前で空のアルバム
    private static let emptyAlbum = SkyAlbumCoordinatorApplyAlbum.present(title: Apply.decidedTitle, members: [])

    /// 同じ名前の一覧（a01・a02 とも空）
    private static let twoSummaries = [Apply.summary(1, count: 0), Apply.summary(2, count: 0)]

    /// 空 p01 だけの一覧
    private static let onlyP01: Display = .list(sky: [c(1)], hold: [])

    /// 空 p02・p01 の一覧（新しい順）
    private static let p02p01: Display = .list(sky: [c(2), c(1)], hold: [])

    /// 全部の場面（K1〜K11）
    static let allScenes: [SkyAlbumReviewConfirmScene] = [
        // K1（要件7.7・8.20・問3）選ぶたびに枚数が変わり、入れたら閉じる（T19）：p02 を外し、保留 p03 を採る（帯 1→2）。確定の直後は押せない帯。
        //   成功で閉じる印を立て、一覧は読み直さない。p01・p03 が追加済み、p02 が除外
        SkyAlbumReviewConfirmScene(
            code: "K1", title: "選ぶたびに枚数が変わり入れたら閉じる",
            records: [Apply.plain(1), Apply.plain(2), Apply.hold(3)], photos: Review.photos(3, 2, 1), albums: [emptyAlbum],
            actions: [.drop(2), .adopt(3), .confirm],
            expected: SkyAlbumReviewConfirmOutcome(
                pressedBars: [bar(1), bar(2), bar(2, enabled: false)],
                displays: [
                    .list(sky: [c(2, .dropped), c(1)], hold: [c(3)]),
                    .list(sky: [c(2, .dropped), c(1)], hold: [c(3, .adopted)]),
                    .list(sky: [c(2, .dropped), c(1)], hold: [c(3, .adopted)]),
                ],
                bars: [bar(1), bar(2), bar(2)], failures: [nil, nil, nil], choices: [nil, nil, nil], finished: [false, false, true],
                records: [Apply.addedNow(1), Apply.excludedNow(2), Apply.addedNow(3, .hold, choice: .adopted)],
                addCalls: [0, 0, 1]
            )
        ),
        // K2（要件8.6・問2）同じ名前を選んで入れる（T10）：一覧［a01・a02］を持ち、a02 を選ぶと一覧が下りて渡り、閉じる印
        SkyAlbumReviewConfirmScene(
            code: "K2", title: "同じ名前を選んで入れる",
            storeState: Apply.noAlbumState, records: [Apply.plain(1)], photos: Review.photos(1), albums: [emptyAlbum, emptyAlbum],
            actions: [.confirm, .choose(.use(SkyFixture.album(2)))],
            expected: SkyAlbumReviewConfirmOutcome(
                pressedBars: [bar(1, enabled: false), bar(1, enabled: false)], displays: [onlyP01, onlyP01],
                bars: [bar(1), bar(1)], failures: [nil, nil], choices: [twoSummaries, nil], finished: [false, true],
                records: [Apply.addedNow(1)], addCalls: [0, 1]
            )
        ),
        // K3（要件8.7）選んだ ID が一覧に無い（T11）：係は読み直した一覧を返すので、新しい一覧で出し直す。閉じない
        SkyAlbumReviewConfirmScene(
            code: "K3", title: "選んだ ID が無い",
            storeState: Apply.noAlbumState, records: [Apply.plain(1)], photos: Review.photos(1), albums: [emptyAlbum, emptyAlbum],
            actions: [.confirm, .choose(.use(SkyFixture.album(9)))],
            expected: SkyAlbumReviewConfirmOutcome(
                pressedBars: [bar(1, enabled: false), bar(1, enabled: false)], displays: [onlyP01, onlyP01],
                bars: [bar(1), bar(1)], failures: [nil, nil], choices: [twoSummaries, twoSummaries], finished: [false, false],
                records: [Apply.plain(1)], addCalls: [0, 0]
            )
        ),
        // K4（問2）選ばずに閉じる：一覧が下りるだけ。何も渡さない
        SkyAlbumReviewConfirmScene(
            code: "K4", title: "選ばずに閉じる",
            storeState: Apply.noAlbumState, records: [Apply.plain(1)], photos: Review.photos(1), albums: [emptyAlbum, emptyAlbum],
            actions: [.confirm, .dismissChoice],
            expected: SkyAlbumReviewConfirmOutcome(
                pressedBars: [bar(1, enabled: false), bar(1)], displays: [onlyP01, onlyP01],
                bars: [bar(1), bar(1)], failures: [nil, nil], choices: [twoSummaries, nil], finished: [false, false],
                records: [Apply.plain(1)], addCalls: [0, 0]
            )
        ),
        // K5（要件8.18・P32 の形）もう入っていた p01 があって加える口が断る（T20）：失敗（入らなかった 1 枚・加える口の other）。
        //   一覧を読み直して p01（追加済みになった）が消え、帯は「もう一度」で 1 枚。閉じない
        SkyAlbumReviewConfirmScene(
            code: "K5", title: "もう入っていた写真があって加える口が断る",
            records: [Apply.plain(1), Apply.plain(2)], photos: Review.photos(2, 1),
            albums: [.present(title: Apply.decidedTitle, members: Apply.members(1))], addFailure: .other,
            actions: [.confirm],
            expected: SkyAlbumReviewConfirmOutcome(
                pressedBars: [bar(2, enabled: false)], displays: [.list(sky: [c(2)], hold: [])], bars: [bar(1, retry: true)],
                failures: [failure(1, .addFailed(.other))], choices: [nil], finished: [false],
                records: [Apply.addedNow(1), Apply.plain(2)], addCalls: [1]
            )
        ),
        // K6（要件8.19）断られても自動でやり直さない：1 回目の確定は断られて失敗。加える口は 1 回だけ。2 回目は利用者の「もう一度」
        //   （押した直後は失敗を下ろすので確定のボタンの文で押せない帯）
        SkyAlbumReviewConfirmScene(
            code: "K6", title: "断られても自動でやり直さない",
            records: [Apply.plain(1)], photos: Review.photos(1), albums: [emptyAlbum], addFailure: .userCancelled,
            actions: [.confirm, .confirm],
            expected: SkyAlbumReviewConfirmOutcome(
                pressedBars: [bar(1, enabled: false), bar(1, enabled: false)], displays: [onlyP01, onlyP01],
                bars: [bar(1, retry: true), bar(1, retry: true)],
                failures: [failure(1, .addFailed(.userCancelled)), failure(1, .addFailed(.userCancelled))], choices: [nil, nil],
                finished: [false, false], records: [Apply.plain(1)], addCalls: [1, 2]
            )
        ),
        // K7（要件8.18）アルバムを作れない（T13）：計画の前で止まったので、失敗の枚数は押したときの画面の枚数（1）。帯は「もう一度」
        SkyAlbumReviewConfirmScene(
            code: "K7", title: "アルバムを作れない",
            storeState: Apply.noAlbumState, records: [Apply.plain(1)], photos: Review.photos(1), createFails: true,
            actions: [.confirm],
            expected: SkyAlbumReviewConfirmOutcome(
                pressedBars: [bar(1, enabled: false)], displays: [onlyP01], bars: [bar(1, retry: true)],
                failures: [failure(1, .createFailed(.other))], choices: [nil], finished: [false], records: [Apply.plain(1)],
                addCalls: [0]
            )
        ),
        // K8（T7）何もしなかったら読み直す：開いた後に画面の外で p01・p02 が除外になり、確定は何もしない（notApplied(nil)）。
        //   一覧を読み直して空になり、帯が消える。失敗は無い
        SkyAlbumReviewConfirmScene(
            code: "K8", title: "何もしなかったら読み直す",
            records: [Apply.plain(1), Apply.plain(2)], photos: Review.photos(2, 1), albums: [emptyAlbum],
            actions: [.excludeInStore(1), .excludeInStore(2), .confirm],
            expected: SkyAlbumReviewConfirmOutcome(
                pressedBars: [bar(2), bar(2), bar(2, enabled: false)], displays: [p02p01, p02p01, .list(sky: [], hold: [])],
                bars: [bar(2), bar(2), nil], failures: [nil, nil, nil], choices: [nil, nil, nil], finished: [false, false, false],
                records: [Review.excludedOutside(1), Review.excludedOutside(2)], addCalls: [0, 0, 0]
            )
        ),
        // K9（Claudeが決めた：二度押しで 2 回渡さない）確定を待たずに 2 回押す：1 回だけ渡して閉じる印。成功では読み直さないので、
        //   表示は押す前のまま
        SkyAlbumReviewConfirmScene(
            code: "K9", title: "二度押しで 1 回だけ渡す",
            records: [Apply.plain(1)], photos: Review.photos(1), albums: [emptyAlbum],
            actions: [.confirmTwice],
            expected: SkyAlbumReviewConfirmOutcome(
                pressedBars: [bar(1, enabled: false)], displays: [onlyP01], bars: [bar(1)], failures: [nil], choices: [nil],
                finished: [true], records: [Apply.addedNow(1)], addCalls: [1]
            )
        ),
        // K10（Claudeが決めた：確定の間は選択を受けない）確定を押した直後に p02 の「入れない」を押す：受けないので表示は変わらず、
        //   p01・p02 とも追加済み
        SkyAlbumReviewConfirmScene(
            code: "K10", title: "確定の間の選択を受けない",
            records: [Apply.plain(1), Apply.plain(2)], photos: Review.photos(2, 1), albums: [emptyAlbum],
            actions: [.confirmThenDrop(2)],
            expected: SkyAlbumReviewConfirmOutcome(
                pressedBars: [bar(2, enabled: false)], displays: [p02p01], bars: [bar(2)], failures: [nil], choices: [nil],
                finished: [true], records: [Apply.addedNow(1), Apply.addedNow(2)], addCalls: [1]
            )
        ),
        // K11（問1 で利用者が決めた）入れる写真が 0 枚（外した空だけ）：帯は無く、押しても渡さない（外した p01 は除外にならない）
        SkyAlbumReviewConfirmScene(
            code: "K11", title: "0 枚では渡さない",
            records: [Apply.droppedSky(1)], photos: Review.photos(1), albums: [emptyAlbum],
            actions: [.confirm],
            expected: SkyAlbumReviewConfirmOutcome(
                pressedBars: [nil], displays: [.list(sky: [c(1, .dropped)], hold: [])], bars: [nil], failures: [nil], choices: [nil],
                finished: [false], records: [Apply.droppedSky(1)], addCalls: [0]
            )
        ),
    ]

    /// 場面を順に流し、期待と違った項目の破れを、場面の順・項目の順に返す（空なら守れている）
    @MainActor
    static func problems(_ scenes: [SkyAlbumReviewConfirmScene], _ make: SkyAlbumReviewModelFactory) async -> [String] {
        var found: [String] = []
        for scene in scenes {
            let outcome = await run(scene, make)
            let expected = scene.expected
            for item in SkyAlbumReviewConfirmItem.allCases {
                let differs = switch item {
                case .pressedBars: outcome.pressedBars != expected.pressedBars
                case .displays: outcome.displays != expected.displays
                case .bars: outcome.bars != expected.bars
                case .failures: outcome.failures != expected.failures
                case .choices: outcome.choices != expected.choices
                case .finished: outcome.finished != expected.finished
                case .records: outcome.records != expected.records
                case .addCalls: outcome.addCalls != expected.addCalls
                }
                if differs {
                    found.append(line(scene, item))
                }
            }
        }
        return found
    }

    /// 破れの文
    static func line(_ scene: SkyAlbumReviewConfirmScene, _ item: SkyAlbumReviewConfirmItem) -> String {
        "\(scene.label)・\(item.rawValue)：期待と違う"
    }

    /// 1 つの場面を組んで流す（係も ViewModel も主スレッドの上で作り、主スレッドから呼ぶ）
    @MainActor
    private static func run(_ scene: SkyAlbumReviewConfirmScene, _ make: SkyAlbumReviewModelFactory) async -> SkyAlbumReviewConfirmOutcome {
        let library = Apply.makeLibrary(
            photos: scene.photos, albums: scene.albums, createFails: scene.createFails, addFailure: scene.addFailure
        )
        let store = FakeSkyRecordStore(records: scene.records, state: scene.storeState)
        let model = make(Review.coordinator(library: library, store: store))
        await ScanScript.wait(model.open(), upTo: Script.streamTimeoutSeconds)

        var pressedBars: [Bar?] = []
        var displays: [Display] = []
        var bars: [Bar?] = []
        var failures: [SkyAlbumReviewViewModel.ApplyFailure?] = []
        var choices: [[SkyAlbumSummary]?] = []
        var finished: [Bool] = []
        var addCalls: [Int] = []
        for action in scene.actions {
            // その手の同期の呼び出しを全部終えてから、押した直後の帯を読む（主スレッドを手放す前）
            var tasks: [Task<Void, Never>] = []
            switch action {
            case let .drop(number):
                tasks = [model.drop(photo(number))]
            case let .adopt(number):
                tasks = [model.adopt(photo(number))]
            case .confirm:
                tasks = [model.confirm()]
            case .confirmTwice:
                tasks = [model.confirm(), model.confirm()]
            case let .confirmThenDrop(number):
                tasks = [model.confirm(), model.drop(photo(number))]
            case let .choose(choice):
                tasks = [model.chooseAlbum(choice)]
            case .dismissChoice:
                model.dismissAlbumChoice()
            case .excludeInStore:
                break
            }
            pressedBars.append(model.confirmBar)
            if case let .excludeInStore(number) = action {
                // 画面の外で除外にする（関係だけを書き換える。テストの準備なので、偽物の記録へ直に書く）
                if var record = try? await store.records(.ids([photo(number)])).first {
                    record.membership = .excluded
                    try? await store.commit(SkyRecordBatch(upserts: [record]))
                }
            }
            // 返った Task を全部待つ（片方しか待たないと、手の後の表示・帯が時間しだいになる）
            for task in tasks {
                await ScanScript.wait(task, upTo: Script.streamTimeoutSeconds)
            }
            displays.append(model.display)
            bars.append(model.confirmBar)
            failures.append(model.applyFailure)
            choices.append(model.albumChoices)
            finished.append(model.finished)
            addCalls.append(library.calls.filter { call in
                if case .add = call {
                    return true
                }
                return false
            }.count)
        }

        // 場面の後の記録（偽物の記録のエラーは決めていないが、G 場面と同じく外してから読む）
        store.errors = FakeSkyRecordStore.Errors()
        let records = try? await store.records(.all)
        return SkyAlbumReviewConfirmOutcome(
            pressedBars: pressedBars, displays: displays, bars: bars, failures: failures, choices: choices, finished: finished,
            records: records, addCalls: addCalls
        )
    }
}

// MARK: - 帯と失敗の文の表（タスク15.7）

/// M 行の入力
enum SkyAlbumReviewBarInput: Equatable {
    /// 帯を決める（今出すもの・失敗を持っているか・確定の間か）
    case bar(SkyAlbumReviewViewModel.Display, failed: Bool, confirming: Bool)
    /// 失敗の文を決める
    case failure(SkyAlbumReviewViewModel.ApplyFailure)
}

/// M 行の答え
enum SkyAlbumReviewBarAnswer: Equatable {
    /// 帯（出さないなら nil）
    case bar(SkyAlbumReviewViewModel.ConfirmBar?)
    /// 失敗の文の行
    case lines([SkyAlbumReviewViewModel.FailureLine])
}

/// M 行：入力から、帯か失敗の文
struct SkyAlbumReviewBarRow {
    let code: String
    let title: String
    let input: SkyAlbumReviewBarInput
    let expected: SkyAlbumReviewBarAnswer

    /// 破れの文に出す名前
    var label: String {
        "\(code) \(title)"
    }
}

/// 帯と失敗の文の表（M 行と流し手・タスク15.7）
enum SkyAlbumReviewBarTable {
    typealias Bar = SkyAlbumReviewViewModel.ConfirmBar
    typealias Line = SkyAlbumReviewViewModel.FailureLine

    /// 本物の決め方
    static let real: SkyAlbumReviewBarDecider = { input in
        switch input {
        case let .bar(display, failed, confirming):
            .bar(SkyAlbumReviewViewModel.confirmBar(display, failed: failed, confirming: confirming))
        case let .failure(failure):
            .lines(SkyAlbumReviewViewModel.failureLines(failure))
        }
    }

    /// 一覧の 1 枚（既定は未決）
    private static func c(_ number: Int, _ choice: SkyReviewChoice = .undecided) -> SkyAlbumReviewViewModel.Candidate {
        SkyAlbumReviewScript.candidate(number, choice)
    }

    /// 帯の入力（既定は失敗なし・確定の間でない）
    private static func barInput(
        _ display: SkyAlbumReviewViewModel.Display, failed: Bool = false, confirming: Bool = false
    ) -> SkyAlbumReviewBarInput {
        .bar(display, failed: failed, confirming: confirming)
    }

    /// 帯の答え（既定は確定のボタン・押せる）
    private static func shown(_ count: Int, retry: Bool = false, enabled: Bool = true) -> SkyAlbumReviewBarAnswer {
        .bar(Bar(count: count, button: retry ? .retryAddButton : .confirmAddButton, enabled: enabled))
    }

    /// 失敗の文の入力（1 枚・理由）
    private static func failureInput(_ reason: SkyAlbumError) -> SkyAlbumReviewBarInput {
        .failure(SkyAlbumReviewViewModel.ApplyFailure(count: 1, reason: reason))
    }

    /// 1 枚の件数の文
    private static let oneNotAdded = Line.countText(.addFailedCount, 1)

    /// M 行（M1〜M14）
    static let rows: [SkyAlbumReviewBarRow] = [
        SkyAlbumReviewBarRow(code: "M1", title: "空 1 枚・未決", input: barInput(.list(sky: [c(1)], hold: [])), expected: shown(1)),
        SkyAlbumReviewBarRow(
            code: "M2", title: "空を外し保留を採る", input: barInput(.list(sky: [c(1, .dropped)], hold: [c(2, .adopted)])),
            expected: shown(1)
        ),
        // 問1：入れる写真が 0 枚なら帯を出さない
        SkyAlbumReviewBarRow(
            code: "M3", title: "空を全部外し保留は未決", input: barInput(.list(sky: [c(1, .dropped)], hold: [c(2)])),
            expected: .bar(nil)
        ),
        SkyAlbumReviewBarRow(code: "M4", title: "一覧が空", input: barInput(.list(sky: [], hold: [])), expected: .bar(nil)),
        SkyAlbumReviewBarRow(code: "M5", title: "読み込み中", input: barInput(.loading), expected: .bar(nil)),
        SkyAlbumReviewBarRow(code: "M6", title: "読めない", input: barInput(.unavailable(.storeUnreadable)), expected: .bar(nil)),
        SkyAlbumReviewBarRow(
            code: "M7", title: "失敗の後", input: barInput(.list(sky: [c(1)], hold: []), failed: true), expected: shown(1, retry: true)
        ),
        SkyAlbumReviewBarRow(
            code: "M8", title: "確定の間", input: barInput(.list(sky: [c(1)], hold: []), confirming: true),
            expected: shown(1, enabled: false)
        ),
        // R6：空の採ったは入り、保留の外したは入らない
        SkyAlbumReviewBarRow(
            code: "M9", title: "空の採った・保留の外した", input: barInput(.list(sky: [c(1, .adopted)], hold: [c(2, .dropped)])),
            expected: shown(1)
        ),
        SkyAlbumReviewBarRow(
            code: "M10", title: "加える口の other", input: failureInput(.addFailed(.other)),
            expected: .lines([oneNotAdded, .text(.errorTryAgain)])
        ),
        SkyAlbumReviewBarRow(
            code: "M11", title: "断られた", input: failureInput(.addFailed(.userCancelled)),
            expected: .lines([oneNotAdded, .text(.errorDeclined)])
        ),
        SkyAlbumReviewBarRow(
            code: "M12", title: "作れない", input: failureInput(.createFailed(.other)),
            expected: .lines([.text(.createFailedTitle), oneNotAdded, .text(.errorTryAgain)])
        ),
        SkyAlbumReviewBarRow(code: "M13", title: "取り消し", input: failureInput(.cancelled), expected: .lines([oneNotAdded])),
        SkyAlbumReviewBarRow(
            code: "M14", title: "選んだアルバムが消えた", input: failureInput(.albumMissing),
            expected: .lines([oneNotAdded, .text(.albumMissingTitle)])
        ),
    ]

    /// 破れの文
    static func line(_ row: SkyAlbumReviewBarRow) -> String {
        "\(row.label)・答え：期待と違う"
    }

    /// 表を流し、期待と違った行の破れを、行の順に返す（空なら守れている）
    @MainActor
    static func problems(_ decide: SkyAlbumReviewBarDecider) -> [String] {
        rows.compactMap { row in
            decide(row.input) == row.expected ? nil : line(row)
        }
    }
}

// MARK: - 6 マスの表

/// L 行：区画と選択から、見た目とボタン
struct SkyAlbumReviewCellRow {
    let code: String
    let title: String
    let section: SkyAlbumReviewViewModel.Section
    let choice: SkyReviewChoice
    let expected: SkyAlbumReviewViewModel.Cell

    /// 破れの文に出す名前
    var label: String {
        "\(code) \(title)"
    }
}

/// L 行で見る項目（破れの文に出す名前）
enum SkyAlbumReviewCellItem: String, CaseIterable {
    case look = "見た目"
    case action = "ボタン"
}

/// 6 マスの表（L 行と流し手・タスク15.6）
enum SkyAlbumReviewCellTable {
    /// 本物の決め方
    static let real: SkyAlbumReviewCellDecider = { section, choice in
        SkyAlbumReviewViewModel.cell(section, choice)
    }

    /// L 行（L1〜L6）。規則の applyPlan と同じ決め方：空は外したときだけ薄く「元に戻す」、保留は採ったときだけ印つきで「元に戻す」
    static let rows: [SkyAlbumReviewCellRow] = [
        SkyAlbumReviewCellRow(code: "L1", title: "空・未決", section: .sky, choice: .undecided, expected: .init(look: .plain, action: .drop)),
        SkyAlbumReviewCellRow(code: "L2", title: "空・採った", section: .sky, choice: .adopted, expected: .init(look: .plain, action: .drop)),
        SkyAlbumReviewCellRow(
            code: "L3", title: "空・外した", section: .sky, choice: .dropped, expected: .init(look: .dimmed, action: .undo)
        ),
        SkyAlbumReviewCellRow(
            code: "L4", title: "保留・未決", section: .hold, choice: .undecided, expected: .init(look: .plain, action: .adopt)
        ),
        SkyAlbumReviewCellRow(
            code: "L5", title: "保留・外した", section: .hold, choice: .dropped, expected: .init(look: .plain, action: .adopt)
        ),
        SkyAlbumReviewCellRow(
            code: "L6", title: "保留・採った", section: .hold, choice: .adopted, expected: .init(look: .marked, action: .undo)
        ),
    ]

    /// 表の行が、区画と選択の組を全部覆うか（覆わなければ破れにする。行の取りこぼしで緑にならないため）
    static let uncoveredLine = "L 行が区画と選択の組を全部覆わない"

    /// 表を流し、期待と違った行・項目の破れを、行の順・項目の順に返す（空なら守れている）
    @MainActor
    static func problems(_ decide: SkyAlbumReviewCellDecider) -> [String] {
        var found: [String] = []
        for row in rows {
            let actual = decide(row.section, row.choice)
            for item in SkyAlbumReviewCellItem.allCases {
                let differs = switch item {
                case .look: actual.look != row.expected.look
                case .action: actual.action != row.expected.action
                }
                if differs {
                    found.append("\(row.label)・\(item.rawValue)：期待と違う")
                }
            }
        }
        let covered = Set(rows.map { "\($0.section)・\($0.choice)" })
        let all = Set(SkyAlbumReviewViewModel.Section.allCases.flatMap { section in
            [SkyReviewChoice.undecided, .dropped, .adopted].map { "\(section)・\($0)" }
        })
        if covered != all {
            found.append(uncoveredLine)
        }
        return found
    }
}

// MARK: - 本物の確かめ

final class SkyAlbumReviewViewModelTests: XCTestCase {
    /// 台本（G1〜G6）：本物の ViewModel では、どの場面のどの項目も期待どおり
    @MainActor
    func testReviewScriptHolds() async {
        let scenes = SkyAlbumReviewScript.allScenes
        let problems = await SkyAlbumReviewScript.problems(scenes, SkyAlbumReviewScript.real)
        XCTAssertEqual(SkyRuleTable.holdProblems(labels: scenes.map(\.code), problems: problems), [])
    }

    /// 6 マスの表（L1〜L6）：本物の決め方では、どの行のどの項目も期待どおりで、区画と選択の組を全部覆う
    @MainActor
    func testCellTableHolds() {
        let rows = SkyAlbumReviewCellTable.rows
        let problems = SkyAlbumReviewCellTable.problems(SkyAlbumReviewCellTable.real)
        XCTAssertEqual(SkyRuleTable.holdProblems(labels: rows.map(\.code), problems: problems), [])
    }

    /// 確定の台本（K1〜K11・タスク15.7）：本物の ViewModel では、どの場面のどの項目も期待どおり
    @MainActor
    func testConfirmScriptHolds() async {
        let scenes = SkyAlbumReviewConfirmScript.allScenes
        let problems = await SkyAlbumReviewConfirmScript.problems(scenes, SkyAlbumReviewScript.real)
        XCTAssertEqual(SkyRuleTable.holdProblems(labels: scenes.map(\.code), problems: problems), [])
    }

    /// 帯と失敗の文の表（M1〜M14・タスク15.7）：本物の決め方では、どの行も期待どおり
    @MainActor
    func testBarTableHolds() {
        let rows = SkyAlbumReviewBarTable.rows
        let problems = SkyAlbumReviewBarTable.problems(SkyAlbumReviewBarTable.real)
        XCTAssertEqual(SkyRuleTable.holdProblems(labels: rows.map(\.code), problems: problems), [])
    }
}
