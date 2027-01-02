//
//  SkyAlbumAnalytics.swift ⭐️
//  Soramoyou
//
//  空写真の自動アルバムの計測を型で表す（Kiro sky-photo-auto-album タスク 13.1・要件 14.3・14.6・15.1〜15.4）
//
//  - イベント名・パラメータ名・値は requirements.md の要件 15 の表と 1 対 1 で対応する。表を変えるときは、
//    SkyAlbumAnalyticsTests の期待値と requirements.md の表も同時に変えること
//  - パラメータの値は、列挙の値・整数・真偽値だけ。イベントの型は、文字列・日時・写真やアルバムの識別子・名前を受け取らない（15.2・15.3）
//  - 値の文字列は rawValue から作らず、このファイルの switch で決める（既存の型の rawValue はキャメルケースのため）。
//    switch には default を書かない（種類が増えたら組めなくなるので、写し忘れに気づける）
//  - 送るのは既存の窓口 LoggingService.logEvent だけ（15.1。Firebase Analytics と PostHog の両方に届く）。
//    端末のログと Crashlytics の記録の行へは、エラーの種類と件数だけの決まった文を LoggingService.log で渡す（14.6）
//  - 段階 2 のイベント（sky_album_auto_added）と kind の diff も、型は先に作る。送るのはタスク 20.1・21.3
//

import Foundation

// MARK: - パラメータの値（列挙の値・整数・真偽値だけ）

/// 計測のパラメータの値
///
/// 文字列の値は、このファイルの `analyticsValue`（要件 15 の表の値）からしか作らない。
/// 送る口（`SkyAlbumAnalytics.log`）はイベントの型しか受け取らず、イベントの型は文字列を受け取らないので、
/// 自由な文字列は型の上でパラメータに入らない（15.2）
enum SkyAlbumAnalyticsValue: Equatable, Sendable {
    /// 列挙の値（要件 15 の表に書いた値だけ）
    case value(String)
    case int(Int)
    case bool(Bool)

    /// `LoggingService.logEvent` に渡す形（文字列・整数・真偽値のまま）
    var loggingValue: Any {
        switch self {
        case let .value(text): text
        case let .int(number): number
        case let .bool(flag): flag
        }
    }
}

// MARK: - 計測だけで使う列挙（要件 15 の表の値）

/// `sky_album_scan_finished` の `result`
enum SkyAlbumScanResult: Sendable, CaseIterable {
    /// 対象を最後まで判定した
    case completed
    /// 一時停止した（利用者の操作・端末の温度）。続きから再開できる
    case paused
    /// 止まった（メモリの警告・許可の低下・エラーなど）
    case stopped

    /// 計測の値
    var analyticsValue: String {
        switch self {
        case .completed: "completed"
        case .paused: "paused"
        case .stopped: "stopped"
        }
    }
}

/// `sky_album_removed` の `source`（除外が増えたきっかけ）
///
/// 除外の出どころは端末の記録に残さず、計測のこの値だけに出す（design.md の Logical Data Model・14.2）
enum SkyAlbumRemovalSource: Sendable, CaseIterable {
    /// 本機能の画面で「アルバムから外す」を押した
    case inApp
    /// iPhone の「写真」アプリで専用アルバムから外された（突き合わせで見つけた）
    case photosApp

    /// 計測の値
    var analyticsValue: String {
        switch self {
        case .inApp: "in_app"
        case .photosApp: "photos_app"
        }
    }
}

/// `sky_album_error` の `reason`
enum SkyAlbumErrorReason: Sendable, CaseIterable {
    case albumMissing, permissionChanged, storageFull, storeUnreadable, addFailed, unknown

    /// 本機能のエラーから理由を決める（2026-11-28 の利用者の決定）
    ///
    /// - 表にある 4 つ（アルバムが無い・許可・端末の記録の空き不足・記録が読めない）は名前どおり
    /// - 専用アルバムを作れなかった・追加できなかったは add_failed。写真の空き容量で追加できないときも add_failed
    ///   （storage_full は端末の記録の空き不足だけ）
    /// - 画像を取り出せない・外せない・記録に書けない・変更履歴が使えないは unknown
    /// - 判定を組めなかった（タスク15.1）も unknown（2026-12-04 の利用者の決定）
    /// - 利用者が止めた（cancelled）は失敗でないので nil＝送らない
    init?(_ error: SkyAlbumError) {
        switch error {
        case .albumMissing: self = .albumMissing
        case .permissionInsufficient: self = .permissionChanged
        case .storageFull: self = .storageFull
        case .storeUnreadable: self = .storeUnreadable
        case .addFailed, .createFailed: self = .addFailed
        case .loadFailed, .removeFailed, .saveFailed, .historyUnavailable, .classifierUnavailable: self = .unknown
        case .cancelled: return nil
        }
    }

    /// 計測の値
    var analyticsValue: String {
        switch self {
        case .albumMissing: "album_missing"
        case .permissionChanged: "permission_changed"
        case .storageFull: "storage_full"
        case .storeUnreadable: "store_unreadable"
        case .addFailed: "add_failed"
        case .unknown: "unknown"
        }
    }
}

/// 1 枚あたりの判定の時間の平均（`sky_album_scan_finished` の `ms_per_photo`。10 ミリ秒単位に丸めた値・15.2）
///
/// 丸める前の値を入れる口を作らないため、作れるのは経過時間と枚数からだけ。
/// 判定が 0 枚のときは平均が無いので作れない（nil）＝その回は ms_per_photo を付けない（2026-11-28 の利用者の決定）
struct SkyAlbumMsPerPhoto: Equatable, Sendable {
    /// 10 の倍数のミリ秒
    let milliseconds: Int

    /// - Parameters:
    ///   - elapsedMilliseconds: 判定にかかった時間（ミリ秒）
    ///   - judgedCount: 判定した枚数
    /// - Note: 枚数が 0 以下、または時間が負のときは nil
    init?(elapsedMilliseconds: Int, judgedCount: Int) {
        guard judgedCount > 0, elapsedMilliseconds >= 0 else { return nil }
        // 平均を整数で出し、10 ミリ秒単位に四捨五入する。
        // 浮動小数で割らない（Double の無限大・非数を Int に直すと、アプリごと落ちるため）。
        // 平均の小数部分は 1 未満なので、四捨五入の境目は「整数部分の 1 の位が 5 以上か」だけで決まる。
        // 例: 平均 14.9 → 10、15 → 20、994.9 → 990、995 → 1000
        let average = elapsedMilliseconds / judgedCount
        let tens = average / 10 + (average % 10 >= 5 ? 1 : 0)
        milliseconds = tens * 10
    }
}

// MARK: - 既存の型の計測の値（要件 15 の表。rawValue は使わない）

extension SkyLibraryAuthorization {
    /// `sky_album_permission_result` の `status`
    var analyticsValue: String {
        switch self {
        case .authorized: "authorized"
        case .limited: "limited"
        case .denied: "denied"
        case .restricted: "restricted"
        case .notDetermined: "not_determined"
        }
    }
}

extension SkyScanKind {
    /// `sky_album_scan_started`・`sky_album_scan_finished` の `kind`
    var analyticsValue: String {
        switch self {
        case .initial: "initial"
        case .newPhotos: "new_photos"
        case .diff: "diff"
        case .rescan: "rescan"
        }
    }
}

extension SkyAlbumAction {
    /// `sky_album_applied` の `album`
    var analyticsValue: String {
        switch self {
        case .created: "created"
        case .reused: "reused"
        }
    }
}

// MARK: - イベント（要件 15 の表の 8 つ）

/// 空写真の自動アルバムの計測イベント
///
/// 関連値は、列挙・整数・真偽値・丸めた時間（SkyAlbumMsPerPhoto）だけ。
/// 文字列・日時・写真やアルバムの識別子・アルバムの名前・画像・位置情報を受け取らない（14.3・15.2・15.3）
enum SkyAlbumEvent: Equatable, Sendable {
    /// 本機能を ON・OFF にした
    case enabledChanged(enabled: Bool)
    /// 許可を求めた後と、復帰のときに許可の状態が変わったとき（`requested` は今回求めたか）
    case permissionResult(status: SkyLibraryAuthorization, requested: Bool)
    /// スキャンを始めた（`totalCount` は今回判定する写真の枚数）
    case scanStarted(kind: SkyScanKind, totalCount: Int)
    /// スキャンが終わった・一時停止した・止まった
    /// - `pendingCount`: まだ判定できていない写真の枚数（理由ごとの数を合わせたもの）
    /// - `msPerPhoto`: 判定が 0 枚の回は nil（ms_per_photo を付けない）
    /// - `ranInBackground`: アプリを離れて続けている間に、1 枚以上終えたか（要件17.17・タスク23.7）
    /// - `stoppedByOS`: 離れている間に続ける許可が終わって止まったか（回し終えていれば false）
    ///
    /// 下の 2 つは利用者が始めた回だけに付け、差分には付けない
    case scanFinished(
        kind: SkyScanKind,
        result: SkyAlbumScanResult,
        skyCount: Int,
        holdCount: Int,
        nonSkyCount: Int,
        pendingCount: Int,
        msPerPhoto: SkyAlbumMsPerPhoto?,
        ranInBackground: Bool = false,
        stoppedByOS: Bool = false
    )
    /// 確認の後に追加を確定した
    /// - `excludedCount`: その確定で、確認の画面でチェックを外した「空」と、採らなかった「保留」の合計（要件 15 の補足）
    case applied(addedCount: Int, excludedCount: Int, adoptedHoldCount: Int, album: SkyAlbumAction)
    /// 自動で追加した（段階 2。送るのはタスク 20.1）
    case autoAdded(addedCount: Int)
    /// 除外が増えた
    case removed(count: Int, source: SkyAlbumRemovalSource)
    /// スキャン・保存・追加で失敗した（理由は `SkyAlbumErrorReason(_:)` で決める）
    case error(SkyAlbumErrorReason)

    /// イベント名（英小文字のスネークケース・`sky_album_` で始める・15.4）
    var name: String {
        switch self {
        case .enabledChanged: "sky_album_enabled_changed"
        case .permissionResult: "sky_album_permission_result"
        case .scanStarted: "sky_album_scan_started"
        case .scanFinished: "sky_album_scan_finished"
        case .applied: "sky_album_applied"
        case .autoAdded: "sky_album_auto_added"
        case .removed: "sky_album_removed"
        case .error: "sky_album_error"
        }
    }

    /// パラメータ（パラメータ名は英小文字のスネークケース・15.4）
    var parameters: [String: SkyAlbumAnalyticsValue] {
        switch self {
        case let .enabledChanged(enabled):
            ["enabled": .bool(enabled)]
        case let .permissionResult(status, requested):
            ["status": .value(status.analyticsValue), "requested": .bool(requested)]
        case let .scanStarted(kind, totalCount):
            ["kind": .value(kind.analyticsValue), "total_count": .int(totalCount)]
        case let .scanFinished(
            kind, result, skyCount, holdCount, nonSkyCount, pendingCount, msPerPhoto, ranInBackground, stoppedByOS
        ):
            Self.scanFinishedParameters(
                kind: kind,
                result: result,
                counts: (sky: skyCount, hold: holdCount, nonSky: nonSkyCount, pending: pendingCount),
                msPerPhoto: msPerPhoto,
                leaving: (ranInBackground: ranInBackground, stoppedByOS: stoppedByOS)
            )
        case let .applied(addedCount, excludedCount, adoptedHoldCount, album):
            [
                "added_count": .int(addedCount),
                "excluded_count": .int(excludedCount),
                "adopted_hold_count": .int(adoptedHoldCount),
                "album": .value(album.analyticsValue),
            ]
        case let .autoAdded(addedCount):
            ["added_count": .int(addedCount)]
        case let .removed(count, source):
            ["count": .int(count), "source": .value(source.analyticsValue)]
        case let .error(reason):
            ["reason": .value(reason.analyticsValue)]
        }
    }

    /// `sky_album_scan_finished` のパラメータ。判定が 0 枚の回（msPerPhoto が nil）は ms_per_photo を付けない。
    /// アプリを離れたときの 2 つの値は、差分には付けない（差分は離れると必ず止まるので、混ぜると割合が読めなくなるため・要件17.17）
    private static func scanFinishedParameters(
        kind: SkyScanKind,
        result: SkyAlbumScanResult,
        counts: (sky: Int, hold: Int, nonSky: Int, pending: Int),
        msPerPhoto: SkyAlbumMsPerPhoto?,
        leaving: (ranInBackground: Bool, stoppedByOS: Bool)
    ) -> [String: SkyAlbumAnalyticsValue] {
        var parameters: [String: SkyAlbumAnalyticsValue] = [
            "kind": .value(kind.analyticsValue),
            "result": .value(result.analyticsValue),
            "sky_count": .int(counts.sky),
            "hold_count": .int(counts.hold),
            "non_sky_count": .int(counts.nonSky),
            "pending_count": .int(counts.pending),
        ]
        if let msPerPhoto {
            parameters["ms_per_photo"] = .int(msPerPhoto.milliseconds)
        }
        if kind != .diff {
            parameters["ran_in_background"] = .bool(leaving.ranInBackground)
            parameters["stopped_by_os"] = .bool(leaving.stoppedByOS)
        }
        return parameters
    }
}

// MARK: - 端末のログと Crashlytics の記録の行に出す名前（14.6）

extension SkyAlbumError {
    /// ログに出す種類の名前（決まった文字列だけ）
    ///
    /// この型は写真やアルバムの識別子・アルバムの名前・PhotoKit の詳しい情報を持たないので、それらは入らない（14.3・14.6）
    var logName: String {
        switch self {
        case let .permissionInsufficient(status): "permission_insufficient(\(status.analyticsValue))"
        case .albumMissing: "album_missing"
        case .storageFull: "storage_full"
        case .storeUnreadable: "store_unreadable"
        case .historyUnavailable: "history_unavailable"
        case let .addFailed(failure): "add_failed(\(failure.logName))"
        case .cancelled: "cancelled"
        case let .loadFailed(failure): "load_failed(\(failure.logName))"
        case let .createFailed(failure): "create_failed(\(failure.logName))"
        case let .removeFailed(failure): "remove_failed(\(failure.logName))"
        case .saveFailed: "save_failed"
        case .classifierUnavailable: "classifier_unavailable"
        }
    }
}

extension SkyPhotoKitFailure {
    /// ログに出す種類の名前（決まった文字列だけ）
    var logName: String {
        switch self {
        case .accessDenied: "access_denied"
        case .notEnoughSpace: "not_enough_space"
        case .userCancelled: "user_cancelled"
        case .operationInterrupted: "operation_interrupted"
        case .other: "other"
        }
    }
}

// MARK: - 送信の窓口

/// 空写真の自動アルバムの計測の窓口
///
/// 既存の計測の窓口（`LoggingService`）から送るので、Firebase Analytics と PostHog の両方に届く（15.1）。
/// 送る口は引数で差し替えられる。テストは記録するだけの口を渡し、本物へは送らない
/// （本番の計測に届くかは、審査の前にテスト用の端末で確かめる＝15.5・タスク 17.9）。
/// - Note: アプリは Debug ビルドでも送る（そらともの計測と同じ）
enum SkyAlbumAnalytics {
    /// イベントを送る口の形（`LoggingService.logEvent` と同じ）
    typealias EventSender = (_ name: String, _ parameters: [String: Any]?) -> Void
    /// ログの文を渡す口の形（`LoggingService.log` と同じ）
    typealias LogWriter = (_ message: String, _ level: LogLevel) -> Void

    /// イベントを記録する
    /// - Parameters:
    ///   - event: 記録するイベント
    ///   - send: 送る口（既定は既存の `LoggingService.logEvent`）
    static func log(
        _ event: SkyAlbumEvent,
        send: EventSender = { LoggingService.shared.logEvent($0, parameters: $1) }
    ) {
        send(event.name, event.parameters.mapValues(\.loggingValue))
    }

    /// エラーの種類と件数だけを、端末のログと Crashlytics の記録の行へ渡す（14.6）
    ///
    /// 警告で渡す（`LoggingService.log` は、警告とエラーのときだけ Crashlytics の記録の行にも書く）。
    /// Crashlytics に非致命のエラーとしては記録しない（2026-11-28 の利用者の決定）
    /// - Parameters:
    ///   - error: 本機能のエラー
    ///   - count: 件数（たとえば、追加できなかった写真の枚数）
    ///   - write: ログの文を渡す口（既定は既存の `LoggingService.log`）
    static func record(
        _ error: SkyAlbumError,
        count: Int,
        write: LogWriter = { LoggingService.shared.log($0, level: $1) }
    ) {
        write(errorLogMessage(error, count: count), .warning)
    }

    /// ログに渡す決まった文（エラーの種類の名前と件数だけ）
    static func errorLogMessage(_ error: SkyAlbumError, count: Int) -> String {
        "sky_album error=\(error.logName) count=\(count)"
    }
}
