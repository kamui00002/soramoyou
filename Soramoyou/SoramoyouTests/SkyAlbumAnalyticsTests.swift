//
//  SkyAlbumAnalyticsTests.swift ⭐️
//  SoramoyouTests
//
//  空写真の自動アルバムの計測の型のテスト（Kiro sky-photo-auto-album タスク 13.1・要件 14.3・14.6・15.1〜15.4）
//
//  - 期待値は requirements.md の要件 15 の表を写したもの（実装の rawValue や analyticsValue から作らない）。
//    表を変えたら、ここも同時に変えること
//  - 本物の送る口（LoggingService）は呼ばない。記録するだけの口を渡す（テストを載せたアプリからも本当に送られてしまうため）
//  - どの確かめにも「わざと壊した作りで赤になる」陽性対照を同じファイルに置く。名前に PositiveControl が付くテストが陽性対照。
//    確かめは 1 つずつ別の関数にし、陽性対照は「出た破れが、壊した所の分とぴったり同じ」かも見る
//    （キーを 1 つ変えると表との突き合わせも必ず赤になるので、まとめて XCTExpectFailure に入れると、
//    ほかの確かめが効いていなくても通ってしまうため）
//  - 本番の計測に届くかは、ここでは確かめない（審査の前にテスト用の端末で見る＝15.5・タスク 17.9）
//

import Foundation
@testable import Soramoyou
import XCTest

final class SkyAlbumAnalyticsTests: XCTestCase {
    /// イベントを名前とパラメータに直す作り（本物か、壊した作りか）
    private typealias Render = (SkyAlbumEvent) -> (name: String, parameters: [String: SkyAlbumAnalyticsValue])

    private static let real: Render = { ($0.name, $0.parameters) }

    // MARK: - 例と期待（要件 15 の表を写したもの）

    private struct Row {
        let label: String
        let event: SkyAlbumEvent
        let name: String
        let parameters: [String: SkyAlbumAnalyticsValue]
    }

    /// 8 つのイベントの例。値は、rawValue と表の値が違うもの（new_photos・not_determined・photos_app など）を入れる
    private static let rows: [Row] = [
        Row(label: "ON", event: .enabledChanged(enabled: true), name: "sky_album_enabled_changed", parameters: ["enabled": .bool(true)]),
        Row(label: "OFF", event: .enabledChanged(enabled: false), name: "sky_album_enabled_changed", parameters: ["enabled": .bool(false)]),
        Row(
            label: "許可・求めた",
            event: .permissionResult(status: .notDetermined, requested: true),
            name: "sky_album_permission_result",
            parameters: ["status": .value("not_determined"), "requested": .bool(true)]
        ),
        Row(
            label: "許可・復帰",
            event: .permissionResult(status: .limited, requested: false),
            name: "sky_album_permission_result",
            parameters: ["status": .value("limited"), "requested": .bool(false)]
        ),
        Row(
            label: "開始・新しい写真",
            event: .scanStarted(kind: .newPhotos, totalCount: 42),
            name: "sky_album_scan_started",
            parameters: ["kind": .value("new_photos"), "total_count": .int(42)]
        ),
        Row(
            label: "終わり・時間あり",
            event: .scanFinished(
                kind: .initial, result: .completed, skyCount: 30, holdCount: 5, nonSkyCount: 60, pendingCount: 5,
                // 平均 123.4 ミリ秒 → 120
                msPerPhoto: SkyAlbumMsPerPhoto(elapsedMilliseconds: 12340, judgedCount: 100)
            ),
            name: "sky_album_scan_finished",
            parameters: [
                "kind": .value("initial"), "result": .value("completed"), "sky_count": .int(30), "hold_count": .int(5),
                "non_sky_count": .int(60), "pending_count": .int(5), "ms_per_photo": .int(120),
                "ran_in_background": .bool(false), "stopped_by_os": .bool(false),
            ]
        ),
        Row(
            label: "終わり・差分・一時停止",
            event: .scanFinished(
                kind: .diff, result: .paused, skyCount: 1, holdCount: 0, nonSkyCount: 2, pendingCount: 0,
                // 平均 15 ミリ秒 → 20（ちょうど半分は切り上げ）
                msPerPhoto: SkyAlbumMsPerPhoto(elapsedMilliseconds: 45, judgedCount: 3)
            ),
            name: "sky_album_scan_finished",
            parameters: [
                "kind": .value("diff"), "result": .value("paused"), "sky_count": .int(1), "hold_count": .int(0),
                "non_sky_count": .int(2), "pending_count": .int(0), "ms_per_photo": .int(20),
            ]
        ),
        Row(
            label: "終わり・0 枚",
            event: .scanFinished(
                kind: .rescan, result: .stopped, skyCount: 0, holdCount: 0, nonSkyCount: 0, pendingCount: 3,
                // 判定が 0 枚＝作れない＝ms_per_photo を付けない（2026-11-28 の利用者の決定）
                msPerPhoto: SkyAlbumMsPerPhoto(elapsedMilliseconds: 500, judgedCount: 0)
            ),
            name: "sky_album_scan_finished",
            parameters: [
                "kind": .value("rescan"), "result": .value("stopped"), "sky_count": .int(0), "hold_count": .int(0),
                "non_sky_count": .int(0), "pending_count": .int(3),
                "ran_in_background": .bool(false), "stopped_by_os": .bool(false),
            ]
        ),
        Row(
            label: "確定・作った",
            event: .applied(addedCount: 12, excludedCount: 3, adoptedHoldCount: 2, album: .created),
            name: "sky_album_applied",
            parameters: [
                "added_count": .int(12), "excluded_count": .int(3), "adopted_hold_count": .int(2), "album": .value("created"),
            ]
        ),
        Row(
            label: "確定・使い回した",
            event: .applied(addedCount: 1, excludedCount: 0, adoptedHoldCount: 0, album: .reused),
            name: "sky_album_applied",
            parameters: [
                "added_count": .int(1), "excluded_count": .int(0), "adopted_hold_count": .int(0), "album": .value("reused"),
            ]
        ),
        Row(label: "自動追加", event: .autoAdded(addedCount: 4), name: "sky_album_auto_added", parameters: ["added_count": .int(4)]),
        Row(
            label: "除外・写真アプリ",
            event: .removed(count: 2, source: .photosApp),
            name: "sky_album_removed",
            parameters: ["count": .int(2), "source": .value("photos_app")]
        ),
        Row(
            label: "除外・本機能の画面",
            event: .removed(count: 1, source: .inApp),
            name: "sky_album_removed",
            parameters: ["count": .int(1), "source": .value("in_app")]
        ),
        Row(
            label: "エラー・記録が読めない",
            event: .error(.storeUnreadable),
            name: "sky_album_error",
            parameters: ["reason": .value("store_unreadable")]
        ),
    ]

    // MARK: - 1. 名前とパラメータが表のとおり（15.1・15.2）

    private static func tableProblems(_ rows: [Row], _ render: Render) -> [String] {
        var problems: [String] = []
        for row in rows {
            let rendered = render(row.event)
            if rendered.name != row.name {
                problems.append("\(row.label)：名前が表と違う")
            }
            if rendered.parameters != row.parameters {
                problems.append("\(row.label)：パラメータが表と違う")
            }
        }
        return problems
    }

    func testEventsMatchRequirementTable() {
        XCTAssertEqual(Self.rows.count, 14)
        XCTAssertEqual(Self.tableProblems(Self.rows, Self.real), [])
    }

    /// 陽性対照：パラメータ名を 1 つ変えた作り（ms_per_photo → ms_per_image）では赤になる（タスク 13.1 の陽性対照）
    func testTablePositiveControlRenamedKeyFails() {
        assertFlawCaught(
            Self.tableProblems(Self.rows, Self.renamingKey("ms_per_photo", to: "ms_per_image")),
            ["終わり・時間あり：パラメータが表と違う", "終わり・差分・一時停止：パラメータが表と違う"],
            "パラメータ名を 1 つ変えた作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：イベント名を 1 つ変えた作りでは赤になる
    func testTablePositiveControlRenamedEventFails() {
        assertFlawCaught(
            Self.tableProblems(Self.rows, Self.renamingEvent("sky_album_error", to: "sky_album_failed")),
            ["エラー・記録が読めない：名前が表と違う"],
            "イベント名を 1 つ変えた作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 1 の続き. アプリを離れたときの 2 つの値（要件17.17・タスク23.7）

    /// 利用者が始めた回には 2 つの値がそのまま付き、差分には付かないか。破れは「種類・キー」で返す
    private static func leavingValueProblems(_ render: Render) -> [String] {
        var problems: [String] = []
        for kind in SkyScanKind.allCases {
            // 片方だけ true の 2 通り（2 つを取り違えた作りも見分けるため）
            for (ranInBackground, stoppedByOS) in [(true, false), (false, true)] {
                let parameters = render(.scanFinished(
                    kind: kind, result: .stopped, skyCount: 1, holdCount: 0, nonSkyCount: 0, pendingCount: 0, msPerPhoto: nil,
                    ranInBackground: ranInBackground, stoppedByOS: stoppedByOS
                )).parameters
                let isDiff = kind == .diff
                if parameters["ran_in_background"] != (isDiff ? nil : .bool(ranInBackground)) {
                    problems.append("\(kind)・\(ranInBackground)・ran_in_background")
                }
                if parameters["stopped_by_os"] != (isDiff ? nil : .bool(stoppedByOS)) {
                    problems.append("\(kind)・\(stoppedByOS)・stopped_by_os")
                }
            }
        }
        return problems
    }

    func testLeavingValuesOnlyOnUserScans() {
        XCTAssertEqual(Self.leavingValueProblems(Self.real), [])
    }

    /// 陽性対照：差分にも 2 つの値を付ける作りでは、差分の分だけ赤になる
    func testLeavingValuesPositiveControlOnDiffFails() {
        let render: Render = { event in
            var parameters = event.parameters
            if parameters["kind"] == .value("diff") {
                parameters["ran_in_background"] = .bool(false)
                parameters["stopped_by_os"] = .bool(false)
            }
            return (event.name, parameters)
        }
        assertFlawCaught(
            Self.leavingValueProblems(render),
            [
                "diff・true・ran_in_background", "diff・false・stopped_by_os",
                "diff・false・ran_in_background", "diff・true・stopped_by_os",
            ],
            "差分にも付ける作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 2. 例が 8 つのイベントを覆う

    /// イベントの種類の名前（種類が増えたら、ここが組めなくなる＝例と期待を書き足す合図）
    private static func caseName(_ event: SkyAlbumEvent) -> String {
        switch event {
        case .enabledChanged: "enabledChanged"
        case .permissionResult: "permissionResult"
        case .scanStarted: "scanStarted"
        case .scanFinished: "scanFinished"
        case .applied: "applied"
        case .autoAdded: "autoAdded"
        case .removed: "removed"
        case .error: "error"
        }
    }

    private static let allEventCaseNames = [
        "enabledChanged", "permissionResult", "scanStarted", "scanFinished", "applied", "autoAdded", "removed", "error",
    ]

    private static func coverageProblems(_ rows: [Row]) -> [String] {
        let covered = Set(rows.map { caseName($0.event) })
        return allEventCaseNames.filter { !covered.contains($0) }.map { "\($0) の例が無い" }
    }

    func testExamplesCoverAllEightEvents() {
        XCTAssertEqual(Self.allEventCaseNames.count, 8)
        XCTAssertEqual(Self.coverageProblems(Self.rows), [])
    }

    /// 陽性対照：自動追加の例を抜いた一覧では赤になる
    func testCoveragePositiveControlMissingEventFails() {
        assertFlawCaught(
            Self.coverageProblems(Self.rows.filter { Self.caseName($0.event) != "autoAdded" }),
            ["autoAdded の例が無い"],
            "例が抜けた一覧では確かめが失敗するはず"
        )
    }

    // MARK: - 3. 名前とパラメータ名は英小文字のスネークケース（15.4）

    private static let snakeCase = try! NSRegularExpression(pattern: "^[a-z]+(_[a-z]+)*$")

    private static func isSnakeCase(_ text: String) -> Bool {
        snakeCase.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    private static func snakeCaseProblems(_ rows: [Row], _ render: Render) -> [String] {
        var problems: [String] = []
        for row in rows {
            let rendered = render(row.event)
            if !rendered.name.hasPrefix("sky_album_") || !isSnakeCase(rendered.name) {
                problems.append("\(row.label)：名前 \(rendered.name)")
            }
            for key in rendered.parameters.keys.sorted() where !isSnakeCase(key) {
                problems.append("\(row.label)：パラメータ名 \(key)")
            }
        }
        return problems
    }

    func testNamesAndKeysAreLowerSnakeCaseWithPrefix() {
        XCTAssertEqual(Self.snakeCaseProblems(Self.rows, Self.real), [])
    }

    /// 陽性対照：パラメータ名をキャメルケースにした作り（total_count → totalCount）では赤になる
    func testSnakeCasePositiveControlCamelCaseKeyFails() {
        assertFlawCaught(
            Self.snakeCaseProblems(Self.rows, Self.renamingKey("total_count", to: "totalCount")),
            ["開始・新しい写真：パラメータ名 totalCount"],
            "キャメルケースのパラメータ名では確かめが失敗するはず"
        )
    }

    /// 陽性対照：sky_album_ で始まらない名前（album_applied）では赤になる
    func testSnakeCasePositiveControlMissingPrefixFails() {
        assertFlawCaught(
            Self.snakeCaseProblems(Self.rows, Self.renamingEvent("sky_album_applied", to: "album_applied")),
            ["確定・作った：名前 album_applied", "確定・使い回した：名前 album_applied"],
            "sky_album_ で始まらない名前では確かめが失敗するはず"
        )
    }

    // MARK: - 4. キーに禁じた語を含まない（P6：LoggingService はこれらを含むキーの値を伏せ字にする）

    /// LoggingService の sanitizeParameters と同じく、小文字にして部分一致で見る
    private static let forbiddenWords = ["auth", "token", "secret", "password", "api_key"]

    private static func forbiddenWordProblems(_ rows: [Row], _ render: Render) -> [String] {
        var problems: [String] = []
        for row in rows {
            for key in render(row.event).parameters.keys.sorted() {
                for word in forbiddenWords where key.lowercased().contains(word) {
                    problems.append("\(row.label)：キー \(key) に \(word)")
                }
            }
        }
        return problems
    }

    func testKeysHaveNoForbiddenWords() {
        XCTAssertEqual(Self.forbiddenWordProblems(Self.rows, Self.real), [])
    }

    /// 陽性対照：5 つの語を 1 つずつ含むキーを足した作りでは、5 つとも赤になる
    func testForbiddenWordsPositiveControlFiveKeysFail() {
        let render = Self.addingKeys(
            ["auth_status", "push_token", "client_secret", "password_hint", "api_key_kind"],
            toEvent: "sky_album_error"
        )
        assertFlawCaught(
            Self.forbiddenWordProblems(Self.rows, render),
            [
                "エラー・記録が読めない：キー api_key_kind に api_key",
                "エラー・記録が読めない：キー auth_status に auth",
                "エラー・記録が読めない：キー client_secret に secret",
                "エラー・記録が読めない：キー password_hint に password",
                "エラー・記録が読めない：キー push_token に token",
            ],
            "禁じた語を含むキーでは確かめが失敗するはず"
        )
    }

    // MARK: - 5. 値は表の値（rawValue ではない）

    private static func mappingProblems<T: Hashable>(
        _ title: String,
        all: [T],
        expected: [T: String],
        _ map: (T) -> String
    ) -> [String] {
        var problems: [String] = []
        for item in all {
            guard let want = expected[item] else {
                problems.append("\(title)：\(item) の期待が無い")
                continue
            }
            let got = map(item)
            if got != want {
                problems.append("\(title)：\(item) が \(got)（期待 \(want)）")
            }
        }
        return problems
    }

    /// 許可の状態の全種類（SkyLibraryAuthorization は CaseIterable でないので手で並べる）
    private static let authorizations: [SkyLibraryAuthorization] = [.notDetermined, .restricted, .denied, .limited, .authorized]

    /// 許可の状態の種類が増えたら、ここが組めなくなる（上の一覧に書き足す合図）
    private static func authorizationListGuard(_ status: SkyLibraryAuthorization) {
        switch status {
        case .notDetermined, .restricted, .denied, .limited, .authorized: break
        }
    }

    private static let expectedStatus: [SkyLibraryAuthorization: String] = [
        .authorized: "authorized", .limited: "limited", .denied: "denied", .restricted: "restricted",
        .notDetermined: "not_determined",
    ]

    private static let expectedKind: [SkyScanKind: String] = [
        .initial: "initial", .newPhotos: "new_photos", .diff: "diff", .rescan: "rescan",
    ]

    func testValuesMatchRequirementTable() {
        // 一覧の 5 つは互いに違う（型に 5 種類しか無いことは authorizationListGuard が組めることで分かる）
        XCTAssertEqual(Set(Self.authorizations).count, 5)
        var problems: [String] = []
        problems += Self.mappingProblems(
            "許可の状態", all: Self.authorizations, expected: Self.expectedStatus
        ) { $0.analyticsValue }
        problems += Self.mappingProblems(
            "スキャンの種類", all: SkyScanKind.allCases, expected: Self.expectedKind
        ) { $0.analyticsValue }
        problems += Self.mappingProblems(
            "スキャンの結果", all: SkyAlbumScanResult.allCases,
            expected: [.completed: "completed", .paused: "paused", .stopped: "stopped"]
        ) { $0.analyticsValue }
        problems += Self.mappingProblems(
            "アルバムの扱い", all: SkyAlbumAction.allCases, expected: [.created: "created", .reused: "reused"]
        ) { $0.analyticsValue }
        problems += Self.mappingProblems(
            "除外のきっかけ", all: SkyAlbumRemovalSource.allCases, expected: [.inApp: "in_app", .photosApp: "photos_app"]
        ) { $0.analyticsValue }
        problems += Self.mappingProblems(
            "エラーの理由", all: SkyAlbumErrorReason.allCases,
            expected: [
                .albumMissing: "album_missing", .permissionChanged: "permission_changed", .storageFull: "storage_full",
                .storeUnreadable: "store_unreadable", .addFailed: "add_failed", .unknown: "unknown",
            ]
        ) { $0.analyticsValue }
        XCTAssertEqual(problems, [])
    }

    /// 陽性対照：スキャンの種類を rawValue で送る作り（newPhotos のまま）では赤になる
    func testValuesPositiveControlScanKindRawValueFails() {
        assertFlawCaught(
            Self.mappingProblems("スキャンの種類", all: SkyScanKind.allCases, expected: Self.expectedKind) { $0.rawValue },
            ["スキャンの種類：newPhotos が newPhotos（期待 new_photos）"],
            "rawValue で送る作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：許可の状態を rawValue で送る作り（notDetermined のまま）では赤になる
    func testValuesPositiveControlAuthorizationRawValueFails() {
        assertFlawCaught(
            Self.mappingProblems("許可の状態", all: Self.authorizations, expected: Self.expectedStatus) { $0.rawValue },
            ["許可の状態：notDetermined が notDetermined（期待 not_determined）"],
            "rawValue で送る作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：期待の表から 1 つ抜けると赤になる（種類が増えて期待を書き足し忘れたとき）
    func testValuesPositiveControlMissingExpectationFails() {
        var expected = Self.expectedKind
        expected[.rescan] = nil
        assertFlawCaught(
            Self.mappingProblems("スキャンの種類", all: SkyScanKind.allCases, expected: expected) { $0.analyticsValue },
            ["スキャンの種類：rescan の期待が無い"],
            "期待が抜けた表では確かめが失敗するはず"
        )
    }

    // MARK: - 6. エラーから理由への写し（2026-11-28 の利用者の決定）

    /// PhotoKit のエラーの種類の全部（CaseIterable でないので手で並べる）
    private static let failures: [SkyPhotoKitFailure] = [.accessDenied, .notEnoughSpace, .userCancelled, .operationInterrupted, .other]

    /// PhotoKit のエラーの種類が増えたら、ここが組めなくなる（上の一覧に書き足す合図）
    private static func failureListGuard(_ failure: SkyPhotoKitFailure) {
        switch failure {
        case .accessDenied, .notEnoughSpace, .userCancelled, .operationInterrupted, .other: break
        }
    }

    /// 本機能のエラーの全種類（関連値のあるものは、関連値も全部）＝32 個（タスク15.1 で classifierUnavailable を足した）
    private static let allErrors: [SkyAlbumError] =
        authorizations.map { .permissionInsufficient($0) }
            + [.albumMissing, .storageFull, .storeUnreadable, .historyUnavailable, .cancelled, .saveFailed, .classifierUnavailable]
            + failures.map { .addFailed($0) }
            + failures.map { .loadFailed($0) }
            + failures.map { .createFailed($0) }
            + failures.map { .removeFailed($0) }

    /// テストで出すエラーの名前（種類が増えたら、ここが組めなくなる）
    private static func label(_ error: SkyAlbumError) -> String {
        switch error {
        case let .permissionInsufficient(status): "permissionInsufficient(\(status))"
        case .albumMissing: "albumMissing"
        case .storageFull: "storageFull"
        case .storeUnreadable: "storeUnreadable"
        case .historyUnavailable: "historyUnavailable"
        case let .addFailed(failure): "addFailed(\(failure))"
        case .cancelled: "cancelled"
        case let .loadFailed(failure): "loadFailed(\(failure))"
        case let .createFailed(failure): "createFailed(\(failure))"
        case let .removeFailed(failure): "removeFailed(\(failure))"
        case .saveFailed: "saveFailed"
        case .classifierUnavailable: "classifierUnavailable"
        }
    }

    private static let allErrorCaseNames = [
        "permissionInsufficient", "albumMissing", "storageFull", "storeUnreadable", "historyUnavailable", "addFailed",
        "cancelled", "loadFailed", "createFailed", "removeFailed", "saveFailed", "classifierUnavailable",
    ]

    /// 期待する理由（nil は送らない）
    private static func expectedReason(_ error: SkyAlbumError) -> SkyAlbumErrorReason? {
        switch error {
        case .albumMissing: .albumMissing
        case .permissionInsufficient: .permissionChanged
        case .storageFull: .storageFull
        case .storeUnreadable: .storeUnreadable
        // 写真の空き容量で追加できないときも add_failed（storage_full は端末の記録の空き不足だけ）
        case .addFailed, .createFailed: .addFailed
        case .loadFailed, .removeFailed, .saveFailed, .historyUnavailable: .unknown
        // 判定を組めなかった（タスク15.1）も unknown（2026-12-04 の利用者の決定）
        case .classifierUnavailable: .unknown
        // 利用者が止めたのは失敗でない
        case .cancelled: nil
        }
    }

    private static func describe(_ reason: SkyAlbumErrorReason?) -> String {
        reason.map { "\($0)" } ?? "送らない"
    }

    private static func reasonProblems(_ errors: [SkyAlbumError], _ map: (SkyAlbumError) -> SkyAlbumErrorReason?) -> [String] {
        var problems: [String] = []
        let covered = Set(errors.map { String(label($0).prefix { $0 != "(" }) })
        for name in allErrorCaseNames where !covered.contains(name) {
            problems.append("\(name) の例が無い")
        }
        for error in errors {
            let got = map(error)
            let want = expectedReason(error)
            if got != want {
                problems.append("\(label(error)) が \(describe(got))（期待 \(describe(want))）")
            }
        }
        return problems
    }

    func testErrorReasonMapping() {
        XCTAssertEqual(Set(Self.failures).count, 5)
        XCTAssertEqual(Self.allErrors.count, 32)
        XCTAssertEqual(Self.allErrorCaseNames.count, 12)
        XCTAssertEqual(Self.reasonProblems(Self.allErrors) { SkyAlbumErrorReason($0) }, [])
    }

    /// 陽性対照：利用者が止めた（cancelled）も unknown として送る作りでは赤になる
    func testErrorReasonPositiveControlCancelledSentFails() {
        assertFlawCaught(
            Self.reasonProblems(Self.allErrors) { SkyAlbumErrorReason($0) ?? .unknown },
            ["cancelled が unknown（期待 送らない）"],
            "止めたのも送る作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：写真の空き容量で追加できないのを storage_full にする作りでは赤になる
    func testErrorReasonPositiveControlNotEnoughSpaceAsStorageFullFails() {
        let problems = Self.reasonProblems(Self.allErrors) { error in
            if case .addFailed(.notEnoughSpace) = error {
                return .storageFull
            }
            return SkyAlbumErrorReason(error)
        }
        assertFlawCaught(
            problems,
            ["addFailed(notEnoughSpace) が storageFull（期待 addFailed）"],
            "写真の空き容量を storage_full にする作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：例の一覧から 1 種類抜けると赤になる
    func testErrorReasonPositiveControlMissingCaseFails() {
        assertFlawCaught(
            Self.reasonProblems(Self.allErrors.filter { $0 != .cancelled }) { SkyAlbumErrorReason($0) },
            ["cancelled の例が無い"],
            "例が抜けた一覧では確かめが失敗するはず"
        )
    }

    // MARK: - 7. ms_per_photo は 10 ミリ秒単位に四捨五入・0 枚は作れない（15.2・2026-11-28 の利用者の決定）

    private typealias MakeMs = (_ elapsedMilliseconds: Int, _ judgedCount: Int) -> Int?

    private static let realMs: MakeMs = { SkyAlbumMsPerPhoto(elapsedMilliseconds: $0, judgedCount: $1)?.milliseconds }

    private static let msTable: [(elapsed: Int, count: Int, expected: Int?)] = [
        (149, 10, 10), // 平均 14.9 → 10
        (150, 10, 20), // 平均 15 → 20（ちょうど半分は切り上げ）
        (9949, 10, 990), // 平均 994.9 → 990
        (9950, 10, 1000), // 平均 995 → 1000
        (12340, 100, 120), // 平均 123.4 → 120
        (4, 1, 0), // 平均 4 → 0
        (5, 1, 10), // 平均 5 → 10
        (0, 3, 0), // 時間 0 → 0
        (500, 0, nil), // 判定が 0 枚＝作れない
        (-10, 2, nil), // 時間が負＝作れない
        (100, -1, nil), // 枚数が負＝作れない
    ]

    private static func msProblems(_ make: MakeMs) -> [String] {
        func text(_ value: Int?) -> String {
            value.map { "\($0)" } ?? "無し"
        }
        var problems: [String] = []
        for row in msTable {
            let got = make(row.elapsed, row.count)
            if got != row.expected {
                problems.append("\(row.elapsed)/\(row.count) が \(text(got))（期待 \(text(row.expected))）")
            }
        }
        return problems
    }

    func testMsPerPhotoRoundsToTenMilliseconds() {
        XCTAssertEqual(Self.msTable.count, 11)
        XCTAssertEqual(Self.msProblems(Self.realMs), [])
    }

    /// 陽性対照：切り捨てる作りでは、ちょうど半分より上の行が赤になる
    func testMsPerPhotoPositiveControlFloorFails() {
        let floor: MakeMs = { elapsed, count in
            guard count > 0, elapsed >= 0 else { return nil }
            return elapsed / count / 10 * 10
        }
        assertFlawCaught(
            Self.msProblems(floor),
            ["150/10 が 10（期待 20）", "9950/10 が 990（期待 1000）", "5/1 が 0（期待 10）"],
            "切り捨てる作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：判定が 0 枚の回に 0 を返す作りでは赤になる
    func testMsPerPhotoPositiveControlZeroCountAsZeroFails() {
        let zeroAsZero: MakeMs = { elapsed, count in count == 0 ? 0 : Self.realMs(elapsed, count) }
        assertFlawCaught(
            Self.msProblems(zeroAsZero),
            ["500/0 が 0（期待 無し）"],
            "0 枚で 0 を返す作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 8. 送る口へは 1 回だけ、表のとおりの中身で渡す（15.1）

    private typealias Log = (_ event: SkyAlbumEvent, _ send: SkyAlbumAnalytics.EventSender) -> Void

    private static let realLog: Log = { SkyAlbumAnalytics.log($0, send: $1) }

    /// 送る口に渡った値を、比べられる形に戻す（文字列・真偽値・整数のほかの型が混じったら nil）
    private static func normalize(_ parameters: [String: Any]?) -> [String: SkyAlbumAnalyticsValue]? {
        guard let parameters else { return nil }
        var result: [String: SkyAlbumAnalyticsValue] = [:]
        for (key, value) in parameters {
            if let text = value as? String {
                result[key] = .value(text)
            } else if type(of: value) == Bool.self, let flag = value as? Bool {
                result[key] = .bool(flag)
            } else if type(of: value) == Int.self, let number = value as? Int {
                result[key] = .int(number)
            } else {
                return nil
            }
        }
        return result
    }

    private static func sendProblems(_ rows: [Row], _ log: Log) -> [String] {
        var problems: [String] = []
        for row in rows {
            var calls: [(name: String, parameters: [String: Any]?)] = []
            log(row.event) { name, parameters in calls.append((name, parameters)) }
            guard calls.count == 1, let call = calls.first else {
                problems.append("\(row.label)：\(calls.count) 回送った")
                continue
            }
            if call.name != row.name || normalize(call.parameters) != row.parameters {
                problems.append("\(row.label)：送った中身が表と違う")
            }
        }
        return problems
    }

    func testLogSendsOnceThroughSender() {
        XCTAssertEqual(Self.sendProblems(Self.rows, Self.realLog), [])
    }

    /// 陽性対照：2 回送る作りでは、どのイベントも赤になる
    func testLogPositiveControlSendsTwiceFails() {
        let twice: Log = { event, send in
            SkyAlbumAnalytics.log(event, send: send)
            SkyAlbumAnalytics.log(event, send: send)
        }
        assertFlawCaught(
            Self.sendProblems(Self.rows, twice),
            Self.rows.map { "\($0.label)：2 回送った" },
            "2 回送る作りでは確かめが失敗するはず"
        )
    }

    /// 陽性対照：パラメータを落として送る作りでは、どのイベントも赤になる
    func testLogPositiveControlDropsParametersFails() {
        let dropping: Log = { event, send in send(event.name, nil) }
        assertFlawCaught(
            Self.sendProblems(Self.rows, dropping),
            Self.rows.map { "\($0.label)：送った中身が表と違う" },
            "パラメータを落とす作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 9. ログと Crashlytics の記録の行へは、エラーの種類と件数だけの決まった文（14.6）

    private static let failureLiterals: [SkyPhotoKitFailure: String] = [
        .accessDenied: "access_denied", .notEnoughSpace: "not_enough_space", .userCancelled: "user_cancelled",
        .operationInterrupted: "operation_interrupted", .other: "other",
    ]

    /// 期待するエラーの種類の名前（種類が増えたら、ここが組めなくなる）
    private static func expectedLogName(_ error: SkyAlbumError) -> String {
        func failure(_ value: SkyPhotoKitFailure) -> String {
            failureLiterals[value] ?? "?"
        }
        return switch error {
        case let .permissionInsufficient(status): "permission_insufficient(\(expectedStatus[status] ?? "?"))"
        case .albumMissing: "album_missing"
        case .storageFull: "storage_full"
        case .storeUnreadable: "store_unreadable"
        case .historyUnavailable: "history_unavailable"
        case let .addFailed(value): "add_failed(\(failure(value)))"
        case .cancelled: "cancelled"
        case let .loadFailed(value): "load_failed(\(failure(value)))"
        case let .createFailed(value): "create_failed(\(failure(value)))"
        case let .removeFailed(value): "remove_failed(\(failure(value)))"
        case .saveFailed: "save_failed"
        case .classifierUnavailable: "classifier_unavailable"
        }
    }

    private static func messageProblems(_ build: (SkyAlbumError, Int) -> String) -> [String] {
        var problems: [String] = []
        for (index, error) in allErrors.enumerated() {
            // 件数はエラーごとに変える（件数の取り違えも見えるように）
            let count = index + 1
            if build(error, count) != "sky_album error=\(expectedLogName(error)) count=\(count)" {
                problems.append("\(label(error)) の文が違う")
            }
        }
        return problems
    }

    func testErrorLogMessageHasOnlyKindAndCount() {
        XCTAssertEqual(Self.messageProblems { SkyAlbumAnalytics.errorLogMessage($0, count: $1) }, [])
    }

    /// 陽性対照：エラーをそのまま文字列にする作り（"\(error)"）では、名前の違う 31 個が赤になる（タスク15.1 で 30→31）
    /// （cancelled だけは、そのまま文字列にしても同じ "cancelled" になるので赤にならない）
    func testErrorLogMessagePositiveControlDescribingFails() {
        assertFlawCaught(
            Self.messageProblems { "sky_album error=\($0) count=\($1)" },
            Self.allErrors.filter { $0 != .cancelled }.map { "\(Self.label($0)) の文が違う" },
            "エラーをそのまま文字列にする作りでは確かめが失敗するはず"
        )
    }

    private typealias Record = (_ error: SkyAlbumError, _ count: Int, _ write: SkyAlbumAnalytics.LogWriter) -> Void

    private static func recordProblems(_ record: Record) -> [String] {
        var calls: [(message: String, level: LogLevel)] = []
        record(.addFailed(.other), 3) { message, level in calls.append((message, level)) }
        guard calls.count == 1, let call = calls.first else {
            return ["\(calls.count) 回渡した"]
        }
        var problems: [String] = []
        if call.level != .warning {
            problems.append("level が \(call.level)（期待 warning）")
        }
        if call.message != "sky_album error=add_failed(other) count=3" {
            problems.append("文が違う")
        }
        return problems
    }

    func testRecordWritesOneWarning() {
        XCTAssertEqual(Self.recordProblems { SkyAlbumAnalytics.record($0, count: $1, write: $2) }, [])
    }

    /// 陽性対照：info で渡す作り（LoggingService は info を Crashlytics の記録の行に書かない）では赤になる
    func testRecordPositiveControlInfoLevelFails() {
        assertFlawCaught(
            Self.recordProblems { error, count, write in write(SkyAlbumAnalytics.errorLogMessage(error, count: count), .info) },
            ["level が info（期待 warning）"],
            "info で渡す作りでは確かめが失敗するはず"
        )
    }

    // MARK: - 10. イベントの関連値に、文字列・日時・写真やアルバムの識別子が無い（14.3・15.2・15.3）

    /// 値の中身を、列挙の関連値・組・Optional・構造体の中まで取り出す
    ///
    /// Optional の包みそのものは数えず、中身だけを見る（包みのままでも `is Date` などに当たるので、
    /// 包みと中身で同じ値を 2 回数えてしまうため。1 回目の回で、陽性対照の「ぴったり同じ」の確かめが見つけた）
    private static func descendants(of value: Any) -> [Any] {
        Mirror(reflecting: value).children.flatMap { child -> [Any] in
            let mirror = Mirror(reflecting: child.value)
            if mirror.displayStyle == .optional {
                return mirror.children.flatMap { [$0.value] + descendants(of: $0.value) }
            }
            return [child.value] + descendants(of: child.value)
        }
    }

    private static func payloadProblems(_ samples: [(label: String, event: Any)]) -> [String] {
        var problems: [String] = []
        for sample in samples {
            for value in descendants(of: sample.event) {
                switch value {
                case is String: problems.append("\(sample.label)：文字列")
                case is Date: problems.append("\(sample.label)：日時")
                case is SkyPhotoID: problems.append("\(sample.label)：写真の識別子")
                case is SkyAlbumID: problems.append("\(sample.label)：アルバムの識別子")
                default: break
                }
            }
        }
        return problems
    }

    func testEventsCarryNoStringsDatesOrIdentifiers() {
        XCTAssertEqual(Self.payloadProblems(Self.rows.map { ($0.label, $0.event) }), [])
    }

    /// 陽性対照：写真の識別子・アルバムの名前・日時・アルバムの識別子を抱えるイベントでは、4 つとも赤になる
    func testPayloadPositiveControlIdentifiersFail() {
        let samples: [(label: String, event: Any)] = [
            ("除外", FlawedSkyAlbumEvent.removed(count: 1, photo: SkyPhotoID(rawValue: "test-photo-1"))),
            ("確定", FlawedSkyAlbumEvent.applied(addedCount: 1, albumName: "テストのアルバム")),
            ("終わり", FlawedSkyAlbumEvent.scanFinished(skyCount: 1, takenAt: Date(timeIntervalSince1970: 0))),
            ("エラー", FlawedSkyAlbumEvent.error(album: SkyAlbumID(rawValue: "test-album-1"))),
        ]
        assertFlawCaught(
            Self.payloadProblems(samples),
            ["除外：写真の識別子", "確定：文字列", "終わり：日時", "エラー：アルバムの識別子"],
            "識別子・名前・日時を抱えるイベントでは確かめが失敗するはず"
        )
    }

    // MARK: - 壊した作り（陽性対照用）

    /// 1 つのキーの名前を変えた作り（そのキーがあるイベントすべてで変える）
    private static func renamingKey(_ from: String, to: String) -> Render {
        { event in
            var parameters = event.parameters
            if let value = parameters.removeValue(forKey: from) {
                parameters[to] = value
            }
            return (event.name, parameters)
        }
    }

    /// 1 つのイベント名を変えた作り
    private static func renamingEvent(_ from: String, to: String) -> Render {
        { event in (event.name == from ? to : event.name, event.parameters) }
    }

    /// 1 つのイベントに、キーを足した作り
    private static func addingKeys(_ keys: [String], toEvent name: String) -> Render {
        { event in
            var parameters = event.parameters
            if event.name == name {
                for key in keys {
                    parameters[key] = .int(0)
                }
            }
            return (event.name, parameters)
        }
    }

    /// 陽性対照：壊した作りの破れが、壊した所の分とぴったり同じで、本物の確かめ（破れが空であること）は赤になる
    private func assertFlawCaught(
        _ problems: [String],
        _ expected: [String],
        _ reason: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertFalse(expected.isEmpty, "期待の破れが空（陽性対照にならない）", file: file, line: line)
        XCTAssertEqual(problems, expected, "破れが壊した所の分と違う", file: file, line: line)
        XCTExpectFailure(reason) {
            XCTAssertEqual(problems, [], file: file, line: line)
        }
    }
}

// MARK: - わざと壊した計測のイベント（陽性対照用・このファイルの中だけ）

/// 写真の識別子・アルバムの名前・日時・アルバムの識別子を抱える、作ってはいけない形のイベント
private enum FlawedSkyAlbumEvent {
    case removed(count: Int, photo: SkyPhotoID)
    case applied(addedCount: Int, albumName: String)
    case scanFinished(skyCount: Int, takenAt: Date?)
    case error(album: SkyAlbumID)
}
