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
}

extension SkyAlbumReviewViewModel: SkyAlbumReviewModelUnderTest {}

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

    /// 本物の ViewModel
    static let real: SkyAlbumReviewModelFactory = { coordinator in
        SkyAlbumReviewViewModel(coordinator: coordinator)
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

    /// 偽物の写真ライブラリと記録で、本物の係を組む（最初の画面の台本と同じ組み方）
    @MainActor
    private static func coordinator(library: FakeSkyLibrary, store: FakeSkyRecordStore) -> SkyAlbumCoordinator {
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
            history: parts.history, scope: parts.scope, conditions: parts.conditions, exit: parts.exit,
            notificationCenter: parts.notificationCenter, uptime: parts.uptime, now: parts.now, logEvent: parts.logEvent,
            recordError: parts.recordError
        )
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
}
